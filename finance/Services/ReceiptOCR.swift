//
//  ReceiptOCR.swift
//  finance
//
//  版面感知的收据 OCR。
//
//  为什么需要它：快捷指令的「从图像中提取文本」返回的是**扁平字符串**，
//  行列关系全丢了。实测荷兰超市小票里，`TOTAAL Incl:` 和它的金额 `14,21`
//  中间隔了 11 行；意大利小票里 `TOTALE COMPLESSIVO` 和 `11.85` 隔了 8 行。
//  模型看不到「标签 → 金额」的对应关系，就只能猜。
//
//  这里把 Vision 的坐标信息用起来，重建成「标签 <TAB> 金额」的表格文本。
//
//  §0.10 三期（路线①）：返回文本之前多跑一个**字形 pass** —— 对每个价格 token
//  的符号字符裁出原始像素，交给 GlyphClassifier 二次鉴定（Vision 会把小字号 £
//  以 conf=1.00 误读成 €，文本层无解，只有像素层能救）。
//  v2（E1 裁定，模型 s20260902）把 pass 扩成三面：①价格 token 三档决策
//  （改写方向表 →£/€/$/¥）、② ·/* → ¥ 捞回、③ 幻影符号否决（P(OTHER)≥0.95
//  的「证据符号」置空格）。触发面与动作详见 applyGlyphTiers。
//

import Foundation
import Vision
import CoreGraphics
import CoreImage
import ImageIO

struct ReceiptOCR {

    /// Vision 文字高度下限（占图高的比例）。**必须显式设置**，理由见 `recognize` 里的长注释。
    /// 评测台可通过 `recognize(minTextHeightFraction:)` 覆盖它做 A/B。
    static let defaultMinTextHeightFraction: Float = 0.01

    /// 识别结果：版面重建文本 + 字形 pass 的议会票。
    ///
    /// 为什么票要随文本一起传出：分类在这里的 async 上下文完成，
    /// `DraftAudit` 保持纯同步 —— 票以参数传进 `decideCurrency` / `audit`
    /// （与 §0.10 一期 Apple 票、二期商户历史完全同款的数据流）。
    /// 幻影否决（v2）同理走文本：被否决的符号在这里已替换成空格，
    /// `currencyFromSymbols` 自然看不见它 —— DraftAudit 零改动。
    struct Result {
        /// 版面重建文本（字形改写档已应用：`€50°0` 在这里已是 `£50°0`，
        /// `·1980` 已是 `¥1980`；被否决的幻影符号已是空格）。
        let text: String
        /// 候选档字形票（议会第五家族 glyph 的 code，GBP/EUR）；nil = 弃权。
        let glyphVote: String?
        /// 改写档命中的字符数（含 ¥ 捞回；诊断与测试用；0 = 没改过一个字）。
        let glyphRewrites: Int
        /// 幻影符号否决数（P(OTHER)≥0.95 的证据符号被置换为空格）。
        let glyphVetoes: Int
        /// 符号格**真的裁出来并被分类器判过**的次数（诊断与测试用）。
        ///
        /// ⭐ 它是「字形 pass 到底跑没跑」唯一会变红的读者：上面三个字段都要分类器给出
        /// 特定判词才非零，全 0 分不清「跑了但没话说」和「整条 pass 静默停用」——
        /// 而 §7-46 那条 bug（非 `.up` 时整条 pass 被闸门跳过）的相就是后者。
        /// 0 有三种含义：模型没加载 / 这张图上没有落进触发面的符号格 / pass 被跳过。
        let glyphChecks: Int
    }

    /// 从图片数据识别，自动读取 EXIF 方向。
    ///
    /// ⚠️ 方向必须处理。手机竖着拍出来的 HEIC/JPEG，像素其实是横躺的，
    /// 靠 EXIF 里的 orientation 标记来纠正。不传给 Vision 的话：
    /// ① 识别本身会变差；② 更隐蔽的是 `aspect` 会用横躺的宽高算出来，
    /// 导致下面 0.04 的分列阈值整个失效，列会粘连或被切碎。
    static func recognize(data: Data,
                          glyphVerifier: GlyphVerifier? = GlyphVerifier.shared,
                          minTextHeightFraction: Float? = nil) async throws -> Result {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw LedgerIntentError.unreadableImage
        }

        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let raw = properties?[kCGImagePropertyOrientation] as? UInt32
        let orientation = raw.flatMap(CGImagePropertyOrientation.init(rawValue:)) ?? .up

        return try await recognize(cgImage: cgImage, orientation: orientation,
                                   glyphVerifier: glyphVerifier,
                                   minTextHeightFraction: minTextHeightFraction)
    }

    /// 识别收据图片，返回版面重建后的文本（字形 pass 已应用）。
    /// - Parameters:
    ///   - cgImage: 截图或照片
    ///   - orientation: EXIF 方向。截图恒为 `.up`；照片按 EXIF 传进来，
    ///     本函数**第一件事就是把像素真的转正**（见 `upright`），之后全程只有 `.up` 一种坐标系。
    ///   - glyphVerifier: 字形分类器。nil（模型加载失败）= 整个字形 pass 静默停用，
    ///     链路与三期之前逐字节一致 —— 模型是增强不是依赖。
    /// - Returns: 每行一条记录，列与列之间用 `\t` 分隔，附字形票
    static func recognize(cgImage: CGImage,
                          orientation: CGImagePropertyOrientation = .up,
                          glyphVerifier: GlyphVerifier? = GlyphVerifier.shared,
                          minTextHeightFraction: Float? = nil) async throws -> Result {
        // ⭐ **归一化到 `.up`（2026-08-25，原 §7-46）** —— 相册补账那条路的像素级救援从这里开始。
        //
        // 之前这里直接把 (原像素, EXIF 方向) 交给 Vision：Vision 自己会转，识别文本没问题，
        // 但**归一化坐标是相对旋转后的图、cgImage 的像素却没转**，于是字形 pass 的裁剪
        // 会落在错位的像素上 —— 老代码因此用 `orientation == .up` 把整条 pass 关掉。
        // 现在改成先真旋转一次像素，闸门自然消失：竖拍的实拍小票也吃得到字形改写/捞回/否决。
        //
        // ⚠️ 「直接放开闸门」为什么不行，本机实测有数（macOS 26.5 / Xcode 26.6，合成两栏小票
        //    600×430 打 EXIF 6 存成 430×600）：错位裁剪把真 `£` 的格裁成一块空白，分类器
        //    判 **OTHER 1.000** → 触发幻影否决，`£5.54` 被改写成 ` 5.54`，**币种证据当场消失**。
        //    转正之后同一格判 GBP 0.997（`.up` 原图上是 0.998），同档、无动作。
        // ⚠️ 代价（本机 3024×4032 = 12MP 实拍尺寸，四档各 6 次实测）：一次重绘 **24.8~36.0ms**
        //    （180° 那档最便宜 24.8ms，转 90°/转置三档 31.7~36.0ms），常驻内存 **+47MB**
        //    （理论位图 46MB）。只有非 `.up` 才付：截图主链路走 `upright` 的直通分支，
        //    返回同一个对象、零拷贝零像素改动（同尺寸计时器量不出，0.00µs）。
        //    而付这笔的那条路（`PhotoBackfill`）本来就要跑更贵的 `deepRead`（自己的注释：约 +0.7s）。
        // ⛔ 转正失败（`CGContext` 建不出来）时不抛错也不硬撑：退回原像素 + 原 EXIF，
        //    行为逐字节等于今天（字形 pass 自己会因为 `exif != .up` 停用）。
        let uprighted = upright(cgImage, orientation: orientation)
        let image = uprighted ?? cgImage
        let exif: CGImagePropertyOrientation = uprighted == nil ? orientation : .up

        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true

        // ⚠️ **必须显式设置，默认值会在实拍照片上大规模丢行。**
        //
        // `RecognizeTextRequest.minimumTextHeightFraction` 的运行时默认是 **0.03125（1/32）**
        // ——注意这**不是**老 ObjC API 的默认值：`VNRecognizeTextRequest.minimumTextHeight`
        // 头文件写的是 0.0。Apple 在 Swift 新 API 上换了默认值，任何从旧 API 迁过来的代码
        // 都在不知情的情况下多了一道 1/32 的裁刀。它不是硬过滤器，是**降采样提示**：
        // 值越大 Vision 越敢把图缩小了再认，小字于是糊掉。
        //
        // 实测（Zenodo PT 190 张手持实拍纸质小票，2026-08-10，评测台见 OPTIMIZATION.md §0.12）：
        //   默认 1/32 → 0.01：金额 Recall 95.3% → 98.4%，候选 Top-3 85.3% → 91.6%
        //   单张最极端的一例：票只占画面 1/3 时，默认档只认出 2 行 11 个字符，
        //   0.01 档认出 10 行 95 个字符。
        // 甜点是 0.01 不是 0：0.0 让 Vision 完全不降采样，实测 Recall 反而略低（97.9%）。
        //
        // ⚠️ **这里原来写着「干净截图上 0.01 与默认档输出逐字节相同 —— 截图主链路无感」，
        //    那句话被 2026-08-15 VF3 实测证伪，已删。** 真实情况分两档：
        //    · **合成**的干净两栏小票：两档确实逐字节相同（原断言的取证大概来自这类图）；
        //    · **真 iOS 截图**（1206×2622 无损 PNG）：两档**不同**，而且 0.01 档在关键处更对 ——
        //      0.01 档读出 `购物 GBPE93,01`（£ 被读成 E）、1/32 档读出 `购物 GBP£93,01`（正确）；
        //      0.01 档还多出 `CACH` / `G\t*` 两行噪音、并把 `11:40` 那行的行伴弄丢。
        //    ⭐ 所以本行的取值理由**只剩纸质小票那组 Recall 数字**（那是真实收益，仍然成立），
        //      ⛔ 别再拿「截图上无感」当理由 —— 它是**有感**的，只是没人量过哪一档更好。
        //      要动这个默认值先重建评测台（方法在 OPTIMIZATION §0.12），别凭这条注释拍。
        request.minimumTextHeightFraction = minTextHeightFraction ?? defaultMinTextHeightFraction

        // ⚠️ 不要写死 recognitionLanguages = [zh-Hans, en-US]。
        // 实测：固定带上 zh-Hans 去识别**拉丁文字纸质小票**，会把字符往中文纠偏 ——
        // `BISKUVI`→`BISKUMIIKG`、`Omschrijving`→`Omschrjuing`，
        // 甚至把小数点改掉：`8,27`→`8.27`（荷兰小票 4 个关键词全错）。
        // 交给自动判断则全对，且中文毫无损失 —— 香港小票能同时读出
        // `總計：711.5` 和英文的 `Tel:`/`Fax:`，混排不会只挑一种语言。
        //
        // 但别高估：**英文截图上三种配置几乎没差别**（98.6% vs 97.9%）。
        // 语言先验只在图像模糊时才介入。这行是便宜的保险，不是提准主力。
        // 顺带一提，系统支持的标识符里没有 `zh-Hans`，只有 `zh` / `zh-TW`。
        request.automaticallyDetectsLanguage = true

        let observations = try await request.perform(on: image, orientation: exif)
        guard !observations.isEmpty else { throw LedgerIntentError.noTextRecognized }

        // §0.10 三期：字形 pass。改写发生在版面重建**之前** —— 返回文本里 `€50°0`
        // 已是 `£50°0`，下游的 ° 还原（normalizeSuperscriptPrices）、
        // currencyFromSymbols 铁证、decideCurrency 全部零改动地吃到修正后的符号。
        //
        // ⚠️ `exif == .up` 这道闸**今天只剩兜底**：上面的 `upright` 已经把像素转正，
        // 正常路径恒为 `.up`；只有转正失败那一支会带着原方向走到这里，此时裁剪坐标系
        // 确实会错位（错位的实测后果见 `recognize` 开头那段），所以照旧整条 pass 停用。
        // ⛔ 别把这行删成「反正恒真」—— 它是转正失败时唯一的安全网。
        //
        // ⚠️ 仍然成立的那半条**已知盲区**：裁剪估算器的词框纵向模型是从屏幕截图反推的
        // （B1 风险清单第 3 条），实拍纸质小票上的裁剪质量至今零评测样本。
        // 转正只保证「裁的是对的那块像素」，不保证「等分估算器在实拍版面上同样准」。
        var texts: [String?] = []   // nil = 该 observation 没有候选（与从前的 continue 同义）
        var votes: Set<String> = []
        var rewrites = 0
        var vetoes = 0
        var krwHits = 0
        var checks = 0
        for o in observations {
            guard let s = o.topCandidates(1).first?.string else {
                texts.append(nil)
                continue
            }
            if let verifier = glyphVerifier, exif == .up, !s.isEmpty {
                let wordBox = o.boundingBox.toImageCoordinates(
                    CGSize(width: image.width, height: image.height), origin: .upperLeft)
                let outcome = applyGlyphTiers(to: s) { offset in
                    guard let crop = symbolCrop(from: image, wordBox: wordBox,
                                                charCount: s.count, offset: offset) else { return nil }
                    let verdict = verifier.verify(symbolCrop: crop)
                    if verdict != nil { checks += 1 }
                    return verdict
                }
                texts.append(outcome.text)
                votes.formUnion(outcome.votes)
                rewrites += outcome.rewrites
                vetoes += outcome.vetoes
                krwHits += outcome.krwHits
            } else {
                texts.append(s)
            }
        }
        // 票的聚合与 TLD 家族同款纪律：多 token 意见一致才投，自相矛盾 → 弃权。
        let glyphVote = votes.count == 1 ? votes.first : nil
        if rewrites > 0 {
            LedgerDiagnostics.step("②a 字形改写 ×\(rewrites)（≥0.95 档，方向表 →£/€/$/¥ 含 ·* 捞回）")
        }
        if vetoes > 0 {
            LedgerDiagnostics.step("②a 幻影符号否决 ×\(vetoes)（P(OTHER)≥0.95，置空格、不入币种证据）")
        }
        if krwHits > 0 {
            LedgerDiagnostics.step("②a KRW≥0.95 ×\(krwHits)（无真实背书：不改写不投票，仅记档）")
        }
        if let glyphVote {
            LedgerDiagnostics.step("②a 字形票：\(glyphVote)（0.70~0.95 档，入议会）")
        }

        // Vision 返回的归一化坐标是相对**旋转之后**的图像的，
        // 所以 aspect 也必须用旋转后的宽高，否则分列阈值会算错。
        // ⚠️ 转正成功时 `exif` 恒为 `.up`、`image` 本身就是转好的，这段落到 `rotated = false`
        //    的分支；留着它是为了**转正失败**那一支（此时 exif 仍是原方向，口径与从前一致）。
        let rotated: Bool
        switch exif {
        case .left, .leftMirrored, .right, .rightMirrored: rotated = true
        default: rotated = false
        }
        let w = Double(rotated ? image.height : image.width)
        let h = Double(rotated ? image.width : image.height)
        let aspect = w / h

        // 1. 估计整张图的文字倾角。
        //    手机拍的小票经常是斜的，而且 JPEG 里往往没有 EXIF 方向标记
        //    （实测一张 1280×720 的小票照片实际倾斜了 -50°）。
        //    取所有文字行基线角度的中位数，对个别歪掉的行不敏感。
        var angles: [Double] = []
        for o in observations {
            let bl = o.bottomLeft, br = o.bottomRight
            let dx = (br.x - bl.x) * aspect
            let dy = br.y - bl.y
            if abs(dx) + abs(dy) > 1e-6 { angles.append(atan2(dy, dx)) }
        }
        angles.sort()
        let theta = angles.isEmpty ? 0 : angles[angles.count / 2]

        // 2. 把所有坐标旋转回「文字坐标系」：u 沿着文字方向，v 垂直于文字方向。
        let cosT = cos(-theta), sinT = sin(-theta)
        var fragments: [LayoutFragment] = []

        for (index, o) in observations.enumerated() {
            guard let text = texts[index] else { continue }
            let bl = o.bottomLeft, tl = o.topLeft

            let x = bl.x * aspect, y = bl.y
            let u = x * cosT - y * sinT
            let v = x * sinT + y * cosT

            let hx = (tl.x - bl.x) * aspect, hy = tl.y - bl.y
            let height = max(abs(hx * sinT + hy * cosT), 1e-4)

            fragments.append(LayoutFragment(text: text,
                                            u: u,
                                            v: v + height / 2,
                                            height: height))
        }

        // 3./4. 聚行 + 插 TAB。⭐ 抽成纯函数是**为了能被机检**：
        //       §7 记着一条结构性缺口 —— 全仓没有任何代码消费这里产出的 `\t`
        //       （唯一的读者是 prompt 里那句英文，执行者是语言模型），
        //       于是版面重建出错时没有任何断言会变红。`rebuildLines` 是那道缺口上的第一块砖。
        let lines = Self.rebuildLines(from: fragments)

        return Result(text: lines.joined(separator: "\n"),
                      glyphVote: glyphVote,
                      glyphRewrites: rewrites,
                      glyphVetoes: vetoes,
                      glyphChecks: checks)
    }

    // MARK: - EXIF 方向归一化（§7-46）

    /// 把像素**真的**按 EXIF 方向转正，返回一张方向恒为 `.up` 的新图。
    /// 已经是 `.up` 的原样返回同一个对象（截图主链路零开销、零像素改动）。
    /// 返回 nil = 位图上下文建不出来，调用方按「没转」继续。
    ///
    /// ⭐ **变换表是搜出来的，不是推出来的**：八档各合成一张带该 EXIF 标签的图，
    /// 逐像素比对 ImageIO 自己的转正实现（`kCGImageSourceCreateThumbnailWithTransform`），
    /// 八档**各只有一个**二面体变换命中，得到下面这张表（配套单测 `ReceiptOrientationTests`）。
    /// ⚠️ 这张表上栽过两次，两次都实测过：
    /// ① 手写逐档 CTM 那一版把 `5 leftMirrored` / `7 rightMirrored` **写反**了；
    /// ② 而「自己转过去再转回来」**不是充分判据** —— 把 `6 right` / `8 left` 在造图侧与
    ///    转正侧**一起**对调（互逆地错），自洽往返**八档全过**，只有对着 ImageIO 才看得出
    ///    6/8 两档全错。⇒ 判据必须锚在**第三方实现**上，平移量由包围盒算、不逐档手写。
    /// ⚠️ 镜像四档（2/4/5/7）与旋转四档一样要对：前置摄像头与部分扫描件真的会打镜像标签。
    static func upright(_ image: CGImage,
                        orientation: CGImagePropertyOrientation) -> CGImage? {
        guard orientation != .up else { return image }
        // turns = 逆时针 90° 的圈数；mirrored = 先做一次水平镜像。
        let turns: Int
        let mirrored: Bool
        switch orientation {
        case .up:            turns = 0; mirrored = false
        case .upMirrored:    turns = 0; mirrored = true
        case .down:          turns = 2; mirrored = false
        case .downMirrored:  turns = 2; mirrored = true
        case .leftMirrored:  turns = 1; mirrored = true
        case .right:         turns = 3; mirrored = false
        case .rightMirrored: turns = 3; mirrored = true
        case .left:          turns = 1; mirrored = false
        @unknown default:    return nil   // 未知档不猜：调用方退回「没转」
        }
        // 旋转矩阵写**精确整数**，不写 `rotationAngle(.pi / 2)` —— 后者的 cos 是
        // 6.123233995736766e-17 而不是 0，CTM 于是成了「几乎是 90°」的一般仿射。
        // ⚠️ 两种写法本机实测输出**逐像素相同**、12MP 上耗时也一样（约 36ms），
        //    所以这不是修 bug 是掐火苗：整数矩阵让「不重采样」成为定义而不是运气。
        let quarterTurns: [(a: CGFloat, b: CGFloat, c: CGFloat, d: CGFloat)] =
            [(1, 0, 0, 1), (0, 1, -1, 0), (-1, 0, 0, -1), (0, -1, 1, 0)]
        let r = quarterTurns[turns]
        var t = CGAffineTransform(a: r.a, b: r.b, c: r.c, d: r.d, tx: 0, ty: 0)
        if mirrored { t = CGAffineTransform(scaleX: -1, y: 1).concatenating(t) }
        let w = CGFloat(image.width), h = CGFloat(image.height)
        let box = CGRect(x: 0, y: 0, width: w, height: h).applying(t)
        t = t.concatenating(CGAffineTransform(translationX: -box.minX, y: -box.minY))
        // 色彩空间跟随源图（RGB 档原样留着，灰度/CMYK 落到 sRGB）；8bpc 是 Vision 与
        // 分类器的共同口径（`MLFeatureValue(cgImage:)` 自己转灰度，见 GlyphVerifier）。
        guard let space = (image.colorSpace?.model == .rgb ? image.colorSpace : nil)
                ?? CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil,
                                  width: Int(box.width.rounded()),
                                  height: Int(box.height.rounded()),
                                  bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.concatenate(t)
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }

    // MARK: - 版面重建（纯函数，可离线单测）

    /// 旋转回「文字坐标系」之后的一个文字片段。
    /// `v` 是**垂直中心**（不是基线），`height` 是这一段自己的文字高度。
    struct LayoutFragment {
        let text: String
        /// 行内水平位置（沿文字方向）。单位见 `recognize` 里 `u = bl.x * aspect`。
        let u: Double
        /// 行间垂直位置（越大越靠上），已是**中心**。
        let v: Double
        let height: Double

        init(text: String, u: Double, v: Double, height: Double) {
            self.text = text
            self.u = u
            self.v = v
            self.height = height
        }
    }

    /// 聚行 + 插 TAB —— 版面重建的判据本体。
    ///
    /// **聚行判据 = 两段的垂直跨度重叠得够多**，⛔ 不是「中心距离小于一个行高」。
    ///
    /// ⭐ 为什么换（2026-08-15 VF3，🔴 P1）：原判据是
    /// `abs(f.v - first.v) < max(first.height, f.height) * 0.6` ——
    /// **容差由「两者中较高的那个」决定，于是大字行的吸附半径就是它自己高度的 0.6 倍**。
    /// 屏幕上大字金额与它上下相邻的小字行的间距通常远小于此，于是**大字金额行把下一行的
    /// 标签吸了上来**，而那一行自己的金额掉到下一行 —— 标签→金额的配对整个搞反。
    /// 真机截图几何（1179×2556 付款页）实测：`99,90`（v=0.6286, h=0.0683）吸走了
    /// v=0.5894 的 `Taxa de servico`（|Δv|=0.0392 < 0.0410），而它真正的行伴 `12,00`
    /// 以 0.0411 对 0.0410 **差 0.0001** 落到下一行 —— 第四位小数决定谁跟谁一行。
    /// 下游后果：`99,90` 被贴上 `Taxa de servico` 标签判成 decoy，
    /// 真实付款额于是被 `DraftAudit` 的候选闸门挡在候选之外（静默）。
    ///
    /// ⭐ **新判据在「两段等高」时与旧判据逐字节等价**（等高时 overlap = h − |Δv|，
    /// `overlap > 0.4h ⟺ |Δv| < 0.6h`）—— 而 OCR 的行绝大多数是等高的。
    /// 也就是说：**它只在高度差得多的地方改变行为，那正是旧判据出错的唯一场合。**
    /// ⛔ **别改成 `min(height)` 配中心距离**：那会把「基线对齐的大字总额 + 小字标签」
    ///    这类**真的同一行**判开（中心差 (h大−h小)/2 就已经超过 0.6·h小）。
    ///    重叠判据对这一档给出 100% 重叠，正确合并。
    /// ⚠️ **本函数没动 TAB 那一半**（`previousEnd` 赋的是上一段的起点、阈值 0.04 的单位是
    ///    图高）—— 那两条互相补偿，动一条会让竖版两栏小票的 TAB 整片消失，
    ///    要动必须两条一起动并重新标定 0.04。见 §7 的挂账条目。
    static func rebuildLines(from fragments: [LayoutFragment]) -> [String] {
        // Vision 原点在左下角，所以 v 越大越靠上，降序即阅读顺序。
        let sorted = fragments.sorted { $0.v > $1.v }
        var rows: [[LayoutFragment]] = []
        for f in sorted {
            if let first = rows.last?.first, sameRow(first, f) {
                rows[rows.count - 1].append(f)
            } else {
                rows.append([f])
            }
        }

        // 行内按 u 排序；横向间隔明显的地方插 TAB，还原成列。
        var lines: [String] = []
        for row in rows {
            let ordered = row.sorted { $0.u < $1.u }
            var line = ""
            var previousEnd: Double?
            for f in ordered {
                if let p = previousEnd, f.u - p > 0.04 {
                    line += "\t"
                } else if !line.isEmpty {
                    line += " "
                }
                line += f.text
                previousEnd = f.u
            }
            lines.append(line)
        }
        return lines
    }

    /// 两段文字算不算同一行。判据见 `rebuildLines` 的长注释。
    static func sameRow(_ a: LayoutFragment, _ b: LayoutFragment) -> Bool {
        let overlap = min(a.v + a.height / 2, b.v + b.height / 2)
                    - max(a.v - a.height / 2, b.v - b.height / 2)
        return overlap > min(a.height, b.height) * 0.4
    }

    // MARK: - 补读通道（§0.13：救「主读把数字读错/读丢」的天花板）

    /// 对同一张图做两次**多样化重读**，返回逐行文本（未版面重建）：
    ///   ① 1.25× 双三次上采样后再跑一遍 `RecognizeTextRequest` ——
    ///      实测把 Vision 在原尺度上的数字误读读对（8 张硬核失败救回 4 张）；
    ///   ② 同一张放大图跑 `RecognizeDocumentsRequest` —— 它对**数字**的错误和
    ///      RecognizeTextRequest 是不相关的（币种符号两者错得一样、数字不一样，
    ///      §0.13 实测它独家救回 1 张），是免费的第二意见。
    ///
    /// 产出**只用于**补 `DraftAudit` 的金额池（isAuxiliary 两级制），不进 AI 的正文、
    /// 不参与版面重建、不跑字形 pass —— 它是金额的备胎，不是第二条识别链路。
    ///
    /// 补读产物：多样化重读文本 + 财政 QR 解出的含税总额。
    struct DeepReadResult {
        let texts: [String]
        /// 葡萄牙财政 QR（2022 起法定强制印在每张认证小票上）的 `O:` 字段 = 含税总额。
        /// **解码成功即字节级正确**（QR 有 Reed-Solomon 纠错，失败模式是读不出、不是读错）
        /// —— 190 张实拍语料实测：解出 16 张、16/16 与 GT 完全一致、零错配。
        /// 这是全链路唯一不经过 OCR 的金额来源，证据等级最高。
        let fiscalQRTotal: Double?
    }

    /// 从财政 QR 载荷里解含税总额。葡萄牙格式：`A:...*B:...*O:61.00*...`
    /// （`*` 分隔，`O` = GrossTotal，恒为点号小数）。纯字符串解析，可单测。
    static func fiscalQRGrossTotal(payload: String) -> Double? {
        guard payload.contains("*O:") || payload.hasPrefix("O:") else { return nil }
        for field in payload.components(separatedBy: "*") where field.hasPrefix("O:") {
            // 财政格式恒为点号小数，用 Double 直接解析 —— 刻意不用 parseMoney
            //（它的千分位启发式是为 OCR 文本设计的，机器值不需要也不应该过那套规则）。
            //
            // ⚠️ **但 `Double(String)` 的接受面远超这句注释声称的「点号小数」**
            //    （2026-08-15 VF3 命令行实测）：`1e3` → 1000.0、`0x10` → **16.0**
            //    （Swift 认十六进制浮点字面量）、`0x1p4` → 16.0、`inf` → **inf**，
            //    三者都能过下面那道 `v > 0`。而这个值是**全链路唯一的铁证**
            //    （`isIronclad`，`totalLikelihood` +10，压过一切），
            //    并且 `deepRead` 会遍历图上**所有** QR 取第一个解得出的 ——
            //    真实小票上常有 2 个以上 QR（会员码 / 营销码 / 财政码）。
            // ⛔ 所以这里必须**先按财政格式收窄再解析**，而不是「先解析再事后判断」：
            //    判据只认「一串数字，最多带一个点号小数部分」。
            //    这是**收紧**（宁窄勿宽）—— 合法载荷 `61.00` / `1234` 逐字节照旧，
            //    失败方向是「解不出」（回落到 OCR 金额池），不是「解错」。
            // ⚠️ 别改成 `Decimal`/`NumberFormatter` 顺手放宽：财政格式没有千分位、
            //    没有正负号、没有指数，任何多出来的接受面都只服务于伪造载荷。
            let raw = String(field.dropFirst(2))
            guard Self.isFiscalDecimal(raw), let v = Double(raw), v > 0 else { continue }
            return v
        }
        return nil
    }

    /// 财政 QR `O:` 字段的合法字面形态：`123` / `123.` 不收、`123.45` 收。
    /// 纯 ASCII 数字 + 至多一个点号，且点号两侧都要有数字。
    static func isFiscalDecimal(_ s: String) -> Bool {
        guard !s.isEmpty, s.count <= 20 else { return false }
        var seenDot = false
        var digitsBefore = 0
        var digitsAfter = 0
        for c in s {
            if c == "." {
                if seenDot { return false }
                seenDot = true
            } else if c.isASCII && c.isNumber {
                if seenDot { digitsAfter += 1 } else { digitsBefore += 1 }
            } else {
                return false
            }
        }
        return digitsBefore > 0 && (!seenDot || digitsAfter > 0)
    }

    /// ⚠️ 只给**照片入口**用（PhotoBackfill）。旧截图样本 21/21 相同不代表截图全称 no-op，VF3 已有反例。
    /// Mac 历史两次约 +0.7s；iPhone 耗时未量，不把 Mac 数字当手机结论。
    static func deepRead(data: Data) async -> DeepReadResult {
        let texts = await deepReadTexts(data: data)

        // 财政 QR：在**原图**上解（放大反而可能破坏 QR 的模块网格）。
        var qrTotal: Double? = nil
        if let source = CGImageSourceCreateWithData(data as CFData, nil),
           let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) {
            var req = DetectBarcodesRequest()
            req.symbologies = [.qr]
            if let obs = try? await req.perform(on: cgImage) {
                for o in obs {
                    if let payload = o.payloadString,
                       let total = fiscalQRGrossTotal(payload: payload) {
                        qrTotal = total
                        break
                    }
                }
            }
        }
        if qrTotal != nil { LedgerDiagnostics.step("①b 财政 QR 命中（金额铁证）") }
        return DeepReadResult(texts: texts, fiscalQRTotal: qrTotal)
    }

    static func deepReadTexts(data: Data) async -> [String] {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return [] }

        // EXIF 方向要转正 —— CIImage 不会自动读 EXIF，横躺的像素直接放大等于白读。
        let raw = (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])?[
            kCGImagePropertyOrientation] as? UInt32
        let orientation = raw.flatMap(CGImagePropertyOrientation.init(rawValue:)) ?? .up

        var ci = CIImage(cgImage: cgImage).oriented(orientation)
        ci = ci.transformed(by: .init(scaleX: 1.25, y: 1.25))
        ci = ci.composited(over: CIImage(color: .white).cropped(to: ci.extent))
        let ctx = CIContext()
        guard let up = ctx.createCGImage(ci, from: ci.extent.integral) else { return [] }

        var out: [String] = []
        var r = RecognizeTextRequest()
        r.recognitionLevel = .accurate
        r.usesLanguageCorrection = true
        r.automaticallyDetectsLanguage = true
        r.minimumTextHeightFraction = defaultMinTextHeightFraction
        if let obs = try? await r.perform(on: up) {
            out.append(obs.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n"))
        }
        var d = RecognizeDocumentsRequest()
        d.textRecognitionOptions.useLanguageCorrection = true
        if let dobs = try? await d.perform(on: up) {
            out.append(dobs.map { $0.document.text.transcript }.joined(separator: "\n"))
        }
        return out
    }

    // MARK: - 字形 pass（§0.10 三期；v2 接线按 E1 裁定扩为三面：改写 / 捞回 / 否决）

    /// OCR 字符 → 分类器七类标签的对应（用来判断「分类结果与 OCR 字符是否一致」）。
    static let glyphClassOfChar: [Character: String] = [
        "£": "GBP", "€": "EUR", "$": "USD", "¥": "YEN", "₩": "KRW", "E": "E",
    ]

    /// 方向 gating 表（E1 裁定 2）：≥0.95 改写档允许的「top-1 标签 → 改写目标字符」。
    /// v2 起四个方向都有真实背书（E1 裁定 1，s20260902 在该档 GBP 33/33、EUR 32/32、
    /// USD 38/38、YEN 23/23 零判错）。字符级改写是**家族安全**的：改成 ¥/$ 之后
    /// ISO 归属仍由既有 ¥/$ 家族类内裁决定（councilYenRuling / councilDollarRuling），
    /// 改写只还原字形、不越权定国别。
    /// KRW 刻意不在表内：真实集零 KRW 样本、无背书不改写 —— 命中只计 `krwHits` 诊断。
    static let rewriteTargetOfLabel: [String: Character] = [
        "GBP": "£", "EUR": "€", "USD": "$", "YEN": "¥",
    ]

    /// 幻影否决的适用面：会被 `currencyFromSymbols` 当作币种证据、且分类器有
    /// false-veto 实证背书的单字符符号。E1 裁定 3：θ=0.95 下真符号 142 张
    /// P(OTHER) 最大 0.4565 → 零误否决；该对称检查只覆盖 £/€/$/¥ 四族的真实像素，
    /// ₩/₽ 无真实样本、刻意不入面（宁可漏否决、不可误杀真符号）。
    static let vetoEligibleGlyphs: Set<Character> = ["£", "€", "$", "¥"]

    /// ¥ 捞回的触发字符（E1 裁定 2：Vision 把小字号 ¥ 读成 `·` 或 `*`，18/18 捞回；
    /// OTHER 集里星标/bullet 的同形态格 12 张全判 OTHER ≥0.94，零误改）。
    static let yenSalvageTriggerChars: Set<Character> = ["·", "*"]

    /// `applyGlyphTiers` 的产物。计数随文本返回，函数保持纯函数（诊断日志在调用方打）。
    struct GlyphPassOutcome: Equatable {
        /// 处理后的字符串（改写 / 捞回 / 否决已应用，Character 数与输入恒等）。
        var text: String
        /// 改写档命中的字符数（方向表改写 + ¥ 捞回）。
        var rewrites = 0
        /// 候选档议会票（只可能是 GBP/EUR）。
        var votes: Set<String> = []
        /// 幻影否决数（P(OTHER)≥0.95 的证据符号被置换为空格）。
        var vetoes = 0
        /// KRW ≥0.95 的诊断计数（无真实背书：不改写、不投票，只记档）。
        var krwHits = 0
    }

    /// 对一条 observation 字符串跑字形决策。**纯文本层**，分类以闭包注入
    /// （真实现是「等分裁剪 → CoreML」，测试注入假分类器即可钉住全部行为）。
    ///
    /// 三个触发面（阈值 = B1 校准后常量，E1 裁定沿用，见 GlyphVerifier）：
    ///
    /// ① **价格 token 符号格**：字符 ∈ £€$¥₩E 且**后随数字**；E 另须**前邻非字母**
    ///    （`SAVE20` 的 E 是单词结尾，不是被吃的符号 —— 与 `hasLetterGluedAmount`
    ///    同一条约束的理由）。三档动作：
    ///    · conf ≥ 0.95 且 top-1 = OTHER 且字符 ∈ 否决面 → **否决**（置空格，
    ///      `currencyFromSymbols`/`lineLooksMonetary` 自然失明 —— E1 的「Vision 把
    ///      括号/删线7/冒号判成货币」三张全在此反杀）；
    ///    · conf ≥ 0.95 且 top-1 ∈ 方向表且与 OCR 字符不一致 → **改写**成表内目标字符
    ///      （v2 起 →£/→€/→$/→¥ 四方向，E1 裁定 1）；top-1 = KRW 只计诊断（表外，无背书）；
    ///    · conf ∈ [0.70, 0.95) 且 top-1 ∈ {GBP, EUR} → 不改字，投一张议会 glyph 票。
    ///      覆盖两种情形：与铁证唱反调（E→£ 实测样本）**和**给真符号背书
    ///      （真 € 判 EUR —— 弹劾门槛三的护城河）。投票档**维持只收 GBP/EUR**
    ///      （E1 裁定：B2 的家族理由仍成立 —— ¥/$ 是家族类、字形指不到国别，
    ///      乱投会搅浑类内裁决的 on-image 一致性；KRW 票在议会端也进不了
    ///      `glyphConfusionAlternate` 键集、且会触发合票纪律的自相矛盾弃权，
    ///      接入不干净 → 不投）；<0.70 完全不介入。
    ///
    /// ② **¥ 捞回格**（E1 裁定 2 新增）：token 含 ≥2 位数字、字符 ∈ {·, *} 且后随数字
    ///    → 裁该格送分类器，YEN ≥ 0.95 → 该字符改写为 ¥（18/18 捞回实证；
    ///    星标/bullet 全判 OTHER，零误触）。数字格不裁（E1 实测零收益）。
    ///
    /// ③ **裸证据符号格**（E1 裁定 3 新增）：字符 ∈ 否决面但**不后随数字**
    ///    （`Sponsored €` 的幻影形态 —— `currencyFromSymbols` 对裸符号照样计证据，
    ///    机制在 `DraftAudit.currencyFromSymbols` → `CurrencyMarks.scan`）→ 只做否决判定：
    ///    P(OTHER) ≥ 0.95 → 置空格；其余结果**不改写不投票**（裸符号改写无 E1 背书）。
    ///    ⚠️ 原注释写的是「见 DraftAudit.swift:1132」—— **行号是错的且已漂**（2026-08-15 VF3 核实）：
    ///    `currencyFromSymbols` 在 `:1711`，而且 `ad592f8` 起已委托给 `CurrencyMarks.scan`；
    ///    `:1132` 落在毫不相干的「只差首字符的金额修补」段里。**跨文件引用一律写符号名别写行号。**
    ///
    /// ⚠️ **已知盲区，别读成「三档覆盖了所有价格写法」**（2026-08-15 VF3 命令行实测）：
    ///    分档闸门是 `followedByDigit`，于是**只有「符号紧贴数字」的前置式** `€12,50` 落进 ①。
    ///    欧陆两种主流写法 —— 后置式 `12,50 €` / `12,50€` 与带空格前置式 `€ 12,50` ——
    ///    **全部落进 ③（只否决、不改写不投票）**，而字形 pass 存在的理由正是救 £/€ 混淆。
    ///    注入 (GBP, 0.99) 实测：`€12,50` → `£12,50`（rewrites=1）；其余三种写法 → **0**。
    ///    ⛔ **别顺手把 ① 的触发面扩到「前后任一侧挨着数字」**：改写是强动作，
    ///    而 E1 裁定 3 明写「裸符号改写无背书」，全量评测台今天是失效的（§0.12 有重建法）。
    ///    方向上这是**漏改写**（不会误改），所以宁可留着 —— 但要修先建台，见 §7 的挂账条目。
    static func applyGlyphTiers(to string: String,
                                classify: (Int) -> (label: String, confidence: Double)?)
        -> GlyphPassOutcome {
        var chars = Array(string)
        var outcome = GlyphPassOutcome(text: string)
        let digitCount = chars.filter(\.isNumber).count
        for (i, c) in Array(chars).enumerated() {
            let followedByDigit = i + 1 < chars.count && chars[i + 1].isNumber
            if let expected = glyphClassOfChar[c] {
                if followedByDigit {
                    // ① 价格 token 符号格
                    if c == "E", i > 0, chars[i - 1].isLetter { continue }
                    guard let (label, confidence) = classify(i) else { continue }
                    if confidence >= GlyphVerifier.rewriteThreshold {
                        if label == "OTHER" {
                            if vetoEligibleGlyphs.contains(c) {
                                chars[i] = " "
                                outcome.vetoes += 1
                            }
                        } else if label == "KRW" {
                            if expected != "KRW" { outcome.krwHits += 1 }
                        } else if let target = rewriteTargetOfLabel[label], expected != label {
                            chars[i] = target
                            outcome.rewrites += 1
                        }
                    } else if confidence >= GlyphVerifier.voteThreshold,
                              label == "GBP" || label == "EUR" {
                        outcome.votes.insert(label)
                    }
                } else if vetoEligibleGlyphs.contains(c) {
                    // ③ 裸证据符号格：只走否决判定
                    guard let (label, confidence) = classify(i) else { continue }
                    if label == "OTHER", confidence >= GlyphVerifier.rewriteThreshold {
                        chars[i] = " "
                        outcome.vetoes += 1
                    }
                }
            } else if yenSalvageTriggerChars.contains(c), followedByDigit, digitCount >= 2 {
                // ② ¥ 捞回格
                guard let (label, confidence) = classify(i) else { continue }
                if label == "YEN", confidence >= GlyphVerifier.rewriteThreshold {
                    chars[i] = "¥"
                    outcome.rewrites += 1
                }
            }
        }
        outcome.text = String(chars)
        return outcome
    }

    /// 「整串等分估算器」的符号格矩形 —— glyphlab evalcrop.swift 的逐参数照抄
    /// （它就是 B1 训练/真实 eval 全程用的裁剪闭环，改任何一个数都会造成
    /// train/serve 分布错位）。返回 nil = 该 observation 不满足几何门槛。
    ///
    ///   词框高 ≥ 8px；格宽 = 词框宽 ÷ Character 数，须 ≥ 3px；
    ///   符号格 = 从词框左缘起第 offset 格，占满词框全高。
    static func symbolCellRect(wordBox: CGRect, charCount: Int, offset: Int) -> CGRect? {
        guard wordBox.height >= 8, charCount > 0, offset >= 0, offset < charCount else { return nil }
        let cw = wordBox.width / CGFloat(charCount)
        guard cw >= 3 else { return nil }
        return CGRect(x: wordBox.minX + cw * CGFloat(offset), y: wordBox.minY,
                      width: cw, height: wordBox.height)
    }

    /// evalcrop `cropPx` 的矩形部分：四周外扩 pad（默认 2px）、按图幅钳制、取整。
    static func paddedCropRect(_ rect: CGRect, imageWidth: Int, imageHeight: Int,
                               pad: CGFloat = 2) -> CGRect {
        CGRect(x: max(0, rect.minX - pad),
               y: max(0, rect.minY - pad),
               width: min(CGFloat(imageWidth) - max(0, rect.minX - pad), rect.width + pad * 2),
               height: min(CGFloat(imageHeight) - max(0, rect.minY - pad), rect.height + pad * 2))
            .integral
    }

    /// 等分估算 + 裁剪的组合：返回可送进分类器的符号区 CGImage。
    /// 裁出后再验尺寸（宽 ≥ 4、高 ≥ 8，同 evalcrop），太小的格不送 —— 分类器
    /// 对糊成几个像素的输入没有发言权。
    private static func symbolCrop(from cgImage: CGImage, wordBox: CGRect,
                                   charCount: Int, offset: Int) -> CGImage? {
        guard let cell = symbolCellRect(wordBox: wordBox, charCount: charCount, offset: offset),
              let crop = cgImage.cropping(to: paddedCropRect(cell, imageWidth: cgImage.width,
                                                             imageHeight: cgImage.height)),
              crop.width >= 4, crop.height >= 8 else { return nil }
        return crop
    }
}
