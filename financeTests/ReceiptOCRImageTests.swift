//
//  ReceiptOCRImageTests.swift
//  financeTests
//
//  `ReceiptOCR` 的**图像那一端**：合成位图 → 真 Vision → 版面重建 → 文本。
//
//  ⭐ 与 `LayoutRebuildTests` 的分工：那个文件钉的是「几何 → 文本」这一跳
//  （`rebuildLines` 纯函数，构造 `LayoutFragment` 喂进去），刻意不含 Vision；
//  本文件把 **Vision 这一层也包进来**，填的是「OCR 真图 → 文本 → `\t`」这条端到端
//  长期零断言的缺口 —— 那句「每行一条记录，列与列之间用 `\t` 分隔」的契约，
//  在全仓的唯一读者是 prompt、执行者是语言模型，出错时没有任何断言会变红。
//
//  ⚠️ **本文件依赖真 Vision，判据刻意写成稳健形态**（「至少几行含 `\t`」「右列能解析成
//     金额」），⛔ 不逐字断言 OCR 出来的字串 —— 图是合成的、字号大、对比度拉满，
//     本机（macOS 26.5 / Xcode 26.6）连跑 45 次逐字节相同，但换一个 Vision 版本
//     或换一台机器，个别字母读岔不该让这条测试变红。
//  ⚠️ **边界如实写在这里**：如果哪天它在某个目标上抛 `noTextRecognized`，那说的是
//     「这个目标上 Vision 根本没读出字」（不是版面重建坏了）—— 那时该做的是把这条降级成
//     「合成位图 → OCR 跑得通」的最小断言，⛔ 别把它静默跳过（跳过 = 又一个不会变红的读者）。
//

import Testing
import Foundation
import CoreGraphics
import CoreText
import ImageIO
import UniformTypeIdentifiers
@testable import finance

// MARK: - 合成小票与 EXIF 夹具

private enum ReceiptFixture {

    /// 一行小票：左品名、右金额。
    struct Row {
        let label: String
        let amount: String
    }

    static let rows = [
        Row(label: "MERCADO CENTRAL", amount: ""),
        Row(label: "Bread", amount: "1.20"),
        Row(label: "Milk", amount: "0.89"),
        Row(label: "Coffee", amount: "3.45"),
        Row(label: "TOTAL", amount: "£5.54"),
    ]

    /// 两栏合成小票：黑字白底、34pt、行距 62px、左栏 x=40 右栏右缘 x=560。
    /// 字号与行距**刻意往稳妥里调**（Vision 对这种版面几乎不会读错），
    /// 两栏之间隔着大半张图 —— 真实 80mm 小票的品名/金额列就是这个相。
    /// ⚠️ `£5.54` 里的 `£` 是**故意的**：它是全图唯一落进字形 pass 触发面的符号格
    ///（符号后随数字 = 价格 token 面），`ReceiptOrientationTests` 的 `glyphChecks` 靠它非零。
    static func twoColumn() -> CGImage {
        let width = 600
        let fontSize: CGFloat = 34
        let lineGap: CGFloat = 62
        let topMargin: CGFloat = 60
        let height = Int(topMargin * 2 + lineGap * CGFloat(rows.count))
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let font = CTFontCreateWithName("Helvetica" as CFString, fontSize, nil)
        let attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String):
                CGColor(red: 0, green: 0, blue: 0, alpha: 1),
        ]
        for (i, row) in rows.enumerated() {
            // CG 原点在左下：第 0 行画在最上面。
            let baseline = CGFloat(height) - topMargin - lineGap * CGFloat(i)
            let label = CTLineCreateWithAttributedString(
                NSAttributedString(string: row.label, attributes: attrs))
            ctx.textPosition = CGPoint(x: 40, y: baseline)
            CTLineDraw(label, ctx)
            guard !row.amount.isEmpty else { continue }
            let amount = CTLineCreateWithAttributedString(
                NSAttributedString(string: row.amount, attributes: attrs))
            let w = CTLineGetTypographicBounds(amount, nil, nil, nil)
            ctx.textPosition = CGPoint(x: 560 - CGFloat(w), y: baseline)
            CTLineDraw(amount, ctx)
        }
        return ctx.makeImage()!
    }

    /// 八档 EXIF。⚠️ 镜像四档（2/4/5/7）一个都不能少 —— 前置摄像头与部分扫描件真的会打
    /// 镜像标签，而手写变换表时最容易写反的正是它们（本次实测就栽在 5/7 两档上）。
    /// ⚠️ 另一族陷阱在 6/8：它俩互为逆，**一起写反时自洽检查全过**，只有第三方实现看得出来。
    static let allOrientations: [CGImagePropertyOrientation] = [
        .up, .upMirrored, .down, .downMirrored, .leftMirrored, .right, .rightMirrored, .left,
    ]

    /// o 的逆档：八档里六档是对合（自己是自己的逆），只有 `.right` / `.left` 互为逆。
    static func inverse(_ o: CGImagePropertyOrientation) -> CGImagePropertyOrientation {
        switch o {
        case .right: return .left
        case .left: return .right
        default: return o
        }
    }

    /// 造「打了 o 标签、**显示出来正立**」的存储像素 —— 也就是对正立图施加 o 的逆变换。
    /// 复用 `ReceiptOCR.upright` 的逆档，不在测试里另写一张变换表；
    /// 表本身错没错由 `uprightMatchesImageIO` 拿 ImageIO 当锚独立验（那条会因此变红）。
    static func stored(displaying image: CGImage,
                       as o: CGImagePropertyOrientation) -> CGImage? {
        ReceiptOCR.upright(image, orientation: inverse(o))
    }

    /// 写成带 `kCGImagePropertyOrientation` 的 TIFF。
    /// ⚠️ 选 TIFF 有两个理由，都不是随手挑的：**无损**（`uprightMatchesImageIO` 要拿解码出来的
    /// 像素跟原始位图逐像素比，JPEG 那种有损格式过不了这一条）+ **方向是 TIFF 的原生标签**
    /// （PNG 靠的是 2017 年才进标准的 eXIf 块；本机 jpeg/png/tiff/heic 四种都实测能读回，
    /// 但 TIFF 这条路最老最稳）。代价是体积：同一张夹具 TIFF 756KB / PNG 22KB / JPEG 23KB，
    /// 但它全程只在内存里、每档用完即弃，换的是「方向读不回来」这类环境风险归零。
    static func encode(_ image: CGImage, orientation: CGImagePropertyOrientation) -> Data? {
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            out, UTType.tiff.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(
            dest, image, [kCGImagePropertyOrientation: orientation.rawValue] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return out as Data
    }

    /// 从图片数据读回 EXIF 方向（`ReceiptOCR.recognize(data:)` 走的是同一条读法）。
    static func readOrientation(_ data: Data) -> CGImagePropertyOrientation? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let raw = props[kCGImagePropertyOrientation] as? UInt32 else { return nil }
        return CGImagePropertyOrientation(rawValue: raw)
    }

    static func decode(_ data: Data) -> CGImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }

    /// **独立的锚**：ImageIO 自己按 EXIF 转正的实现。
    /// 判据锚在第三方实现上，才抓得到「两档互逆地写反」这种自洽的错。
    static func imageIOUpright(_ data: Data, maxPixel: Int) -> CGImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(src, 0, [
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ] as CFDictionary)
    }

    /// 逐像素比较：两张图各自画进同一种 RGBA8/sRGB 画布再比字节
    /// （两张图的位图布局可能不同，比的是像素值不是内存表示）。
    static func pixelsEqual(_ a: CGImage, _ b: CGImage) -> Bool {
        guard a.width == b.width, a.height == b.height else { return false }
        return canonicalBytes(a) == canonicalBytes(b)
    }

    static func canonicalBytes(_ image: CGImage) -> [UInt8] {
        let w = image.width, h = image.height
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        buf.withUnsafeMutableBytes { raw in
            let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                bytesPerRow: w * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return buf
    }

    /// 黑白票的独立色彩空间夹具。CMYK 用 provider 直接组像素，
    /// 不依赖 iOS 不保证支持的 CMYK bitmap context。
    static func nonRGB(_ image: CGImage, cmyk: Bool) -> CGImage? {
        let rgba = canonicalBytes(image)
        let pixels = image.width * image.height
        if !cmyk {
            var gray = [UInt8](repeating: 0, count: pixels)
            for index in 0..<pixels { gray[index] = rgba[index * 4] }
            guard let provider = CGDataProvider(data: Data(gray) as CFData) else { return nil }
            return CGImage(width: image.width, height: image.height, bitsPerComponent: 8,
                           bitsPerPixel: 8, bytesPerRow: image.width,
                           space: CGColorSpaceCreateDeviceGray(), bitmapInfo: [],
                           provider: provider, decode: nil, shouldInterpolate: false,
                           intent: .defaultIntent)
        }
        var ink = [UInt8](repeating: 0, count: pixels * 4)
        for index in 0..<pixels { ink[index * 4 + 3] = 255 - rgba[index * 4] }
        guard let provider = CGDataProvider(data: Data(ink) as CFData) else { return nil }
        return CGImage(width: image.width, height: image.height, bitsPerComponent: 8,
                       bitsPerPixel: 32, bytesPerRow: image.width * 4,
                       space: CGColorSpaceCreateDeviceCMYK(), bitmapInfo: [],
                       provider: provider, decode: nil, shouldInterpolate: false,
                       intent: .defaultIntent)
    }

    /// 把一列文本解析成金额；解析不出来返回 nil。
    /// 刻意只认「可选货币符号 + 数字 + 点号小数」这一种形态 —— 这是**列序**的判据，
    /// 不是金额解析器（真解析器是 `DraftAudit.moneyMentions`，那一层有自己的测试）。
    static func money(_ column: String) -> Double? {
        let s = column.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: "£", with: "")
            .replacingOccurrences(of: "€", with: "")
            .replacingOccurrences(of: "$", with: "")
            .replacingOccurrences(of: ",", with: "")
        guard !s.isEmpty, s.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }) else {
            return nil
        }
        return Double(s)
    }
}

// MARK: - §7-45：「OCR 真图 → 文本 → \t」端到端

@Suite("版面重建：合成小票走真 Vision 的端到端")
struct ReceiptLayoutEndToEndTests {

    /// 这条测试的价值全在**它会变红**：`\t` 契约此前唯一的读者是 prompt 里那句英文，
    /// 版面重建把标签和金额配错、或者干脆不插 `\t`，全仓一个断言都不会动。
    ///
    /// 判据三条，都不依赖 OCR 逐字读对：
    ///   ① 至少 3 行含 `\t`（本机实测 4 行：Bread / Milk / Coffee / TOTAL）；
    ///   ② **列序**：金额永远不在左列（版面反了这条立刻红）；
    ///   ③ 右列真的能解析成金额，且总额 5.54 在里头。
    @Test("两栏合成小票 → 真 OCR → 「品名 ⇥ 金额」，金额一律在右列")
    func twoColumnReceiptRebuildsTabsAndColumnOrder() async throws {
        let image = ReceiptFixture.twoColumn()
        // glyphVerifier 传 nil：这条钉的是几何 → 文本，与字形分类器无关
        //（字形 pass 的接线由 GlyphVerifierTests / ReceiptOrientationTests 各自钉）。
        let result = try await ReceiptOCR.recognize(cgImage: image, glyphVerifier: nil)

        let lines = result.text.split(separator: "\n").map(String.init)
        #expect(lines.count >= 4, "只重建出 \(lines.count) 行：\(lines)")

        let tabbed = lines.filter { $0.contains("\t") }
        #expect(tabbed.count >= 3,
                "含 TAB 的行只有 \(tabbed.count) 行（本机实测 4）——「列与列之间用 \\t 分隔」这条契约没兑现：\(lines)")

        for line in tabbed {
            let columns = line.components(separatedBy: "\t")
            #expect(ReceiptFixture.money(columns[0]) == nil,
                    "金额跑到左列去了（标签→金额配对反了）：\(line)")
        }

        let amounts = tabbed.compactMap { line -> Double? in
            ReceiptFixture.money(line.components(separatedBy: "\t").last ?? "")
        }
        #expect(amounts.count >= 3, "右列能解析成金额的只有 \(amounts.count) 行：\(tabbed)")
        #expect(amounts.contains(5.54),
                "总额没落在右列（本机实测这一行是 `TOTAL⇥£5.54`）：\(tabbed)")
    }
}

struct ReceiptNonRGBTests {
    @Test("灰度与 CMYK 源图转正为 RGB，尺寸互换且保住黑字白底", arguments: [false, true])
    func nonRGBUpright(cmyk: Bool) throws {
        let source = try #require(ReceiptFixture.nonRGB(ReceiptFixture.twoColumn(), cmyk: cmyk))
        #expect(source.colorSpace?.model == (cmyk ? .cmyk : .monochrome))
        let output = try #require(ReceiptOCR.upright(source, orientation: .right))
        #expect(output.width == source.height)
        #expect(output.height == source.width)
        #expect(output.colorSpace?.model == .rgb)
        let pixels = ReceiptFixture.canonicalBytes(output)
        let red = stride(from: 0, to: pixels.count, by: 4).map { pixels[$0] }
        #expect(red.contains { $0 < 32 })
        #expect(red.contains { $0 > 240 })
    }

    @Test("灰度与 CMYK 旋转票走真 OCR，逐行等于同次 RGB 对照", arguments: [false, true])
    func nonRGBRecognitionMatchesRGB(cmyk: Bool) async throws {
        let display = ReceiptFixture.twoColumn()
        let storedRGB = try #require(ReceiptFixture.stored(displaying: display, as: .right))
        let stored = try #require(ReceiptFixture.nonRGB(storedRGB, cmyk: cmyk))
        #expect(stored.colorSpace?.model == (cmyk ? .cmyk : .monochrome))
        let baseline = try await ReceiptOCR.recognize(cgImage: display, glyphVerifier: nil)
        let result = try await ReceiptOCR.recognize(cgImage: stored, orientation: .right,
                                                   glyphVerifier: nil)
        #expect(result.text.split(separator: "\n") == baseline.text.split(separator: "\n"))
        #expect(result.text.contains("5.54"))
    }
}

// MARK: - §7-46：EXIF 方向归一化

@Suite("EXIF 方向：像素先转正，相册补账不再整条跳过字形 pass")
struct ReceiptOrientationTests {

    /// 前提命题（其余断言都建在它上面）：合成图打上的 EXIF 标签**真的**被 CGImageSource 读得出来。
    /// ⚠️ 这条不是仪式：`recognize(data:)` 的方向就是这么取的，读不出 = 全表退化成 `.up`，
    ///    下面那些「非 .up 档」的测试会全部变成假绿。
    @Test("合成图的 EXIF 方向真的写得进也读得出", arguments: ReceiptFixture.allOrientations)
    func syntheticExifRoundTrips(orientation: CGImagePropertyOrientation) throws {
        let display = ReceiptFixture.twoColumn()
        let stored = try #require(ReceiptFixture.stored(displaying: display, as: orientation))
        let data = try #require(ReceiptFixture.encode(stored, orientation: orientation))
        #expect(ReceiptFixture.readOrientation(data) == orientation)
        // 旋转四档换过宽高，镜像/翻转四档不换 —— 顺带把「存储像素真的转过」钉住。
        let swaps = [.left, .leftMirrored, .right, .rightMirrored].contains(orientation)
        #expect(stored.width == (swaps ? display.height : display.width))
        #expect(stored.height == (swaps ? display.width : display.height))
    }

    /// ⭐ 判据锚在 **ImageIO 自己的转正实现**上，不锚在「自己转过去再转回来」。
    /// 理由是实测出来的：把 `6 right` / `8 left` 在造图侧与转正侧**一起**对调（互逆地错），
    /// 「转过去再转回来」**八档全过**，只有第三方实现看得出 6/8 两档全错。
    /// 第二条断言（ImageIO 转正 == 正立原图）同时把夹具自己造的存储像素钉住 ——
    /// 夹具复用的是 `ReceiptOCR.upright` 的逆档，表要是整体错位，这一条会先红。
    @Test("upright 八档逐像素等于 ImageIO 的转正（镜像四档同验）",
          arguments: ReceiptFixture.allOrientations)
    func uprightMatchesImageIO(orientation: CGImagePropertyOrientation) throws {
        let display = ReceiptFixture.twoColumn()
        let stored = try #require(ReceiptFixture.stored(displaying: display, as: orientation))
        let data = try #require(ReceiptFixture.encode(stored, orientation: orientation))
        let decoded = try #require(ReceiptFixture.decode(data))
        let reference = try #require(
            ReceiptFixture.imageIOUpright(data, maxPixel: max(display.width, display.height)))
        let mine = try #require(ReceiptOCR.upright(decoded, orientation: orientation))

        #expect(ReceiptFixture.pixelsEqual(reference, display),
                "夹具造的存储像素不对：ImageIO 按 \(orientation.rawValue) 转正之后不等于正立原图")
        #expect(ReceiptFixture.pixelsEqual(mine, reference),
                "ReceiptOCR.upright 与 ImageIO 在 \(orientation.rawValue) 档结果不同")
    }

    /// 截图主链路的护栏：`.up` 直通返回**同一个对象**，一次重绘都不做、一个像素都不改。
    /// （非 `.up` 才付那次重绘，本机 12MP 实测 24.8~36.0ms / 常驻 +47MB。）
    @Test(".up 直通：不重绘、原样返回同一张图")
    func uprightIsIdentityForUp() {
        let image = ReceiptFixture.twoColumn()
        #expect(ReceiptOCR.upright(image, orientation: .up) === image)
    }

    /// ⭐ **这条就是 §7-46 本身**：相册补账走 `recognize(data:)`，方向从 EXIF 取；
    /// 修之前，非 `.up` 的每一档都被 `orientation == .up` 那道闸门整条跳过字形 pass。
    /// 本机在 HEAD 那份代码上实测过修前的数：`.up` 档 `glyphChecks = 1`，
    /// **其余七档全是 0** —— 而「手机竖拍的实拍小票」正是最需要像素级救援的那一类。
    ///
    /// 判据是「与 `.up` 基线逐字段相同」而不是「大于零」：
    /// 只断言非零的话，**裁剪错位**那种修法也能过 —— 实测直接放开闸门（不转正像素）时，
    /// 错位裁剪把真 `£` 的格裁成空白、分类器判 OTHER 1.000、`£5.54` 被否决成 ` 5.54`，
    /// 那时 `glyphChecks` 照样是 1，但**币种证据当场消失**。`glyphVetoes` 与 `text` 两条
    /// 一起看才既证明「pass 跑了」又证明「裁的是对的那块像素」。
    @Test("八档 EXIF 的识别结果与 .up 基线逐字段相同（修前非 .up 档 glyphChecks 恒为 0）")
    func glyphPassRunsForEveryExifOrientation() async throws {
        let verifier = try #require(GlyphVerifier.shared,
                                    "GlyphClassifier.mlmodelc 不在 app bundle 里或加载失败")
        let display = ReceiptFixture.twoColumn()
        let baseline = try await ReceiptOCR.recognize(cgImage: display, orientation: .up,
                                                      glyphVerifier: verifier)
        // 非空前提：基线上至少有一个符号格真的进了分类器（本机实测 1，来自 `£5.54` 的 `£`）。
        // 它要是 0，下面 8 条就成了 0 == 0 的假绿。
        #expect(baseline.glyphChecks >= 1,
                "基线上没有任何符号格进分类器 —— 夹具里的 `£` 没被 Vision 读出来？")

        for orientation in ReceiptFixture.allOrientations {
            let stored = try #require(ReceiptFixture.stored(displaying: display, as: orientation))
            let data = try #require(ReceiptFixture.encode(stored, orientation: orientation))
            let result = try await ReceiptOCR.recognize(data: data, glyphVerifier: verifier)
            let tag = "EXIF \(orientation.rawValue)"
            #expect(result.glyphChecks == baseline.glyphChecks,
                    "\(tag)：字形 pass 没跑到分类器（\(result.glyphChecks) vs 基线 \(baseline.glyphChecks)）")
            #expect(result.glyphVetoes == baseline.glyphVetoes,
                    "\(tag)：出现了基线没有的幻影否决 —— 裁剪落在错位像素上的相")
            #expect(result.glyphRewrites == baseline.glyphRewrites,
                    "\(tag)：出现了基线没有的字形改写")
            #expect(result.text == baseline.text,
                    "\(tag)：识别文本与 .up 基线不同\n\(result.text)")
        }
    }
}
