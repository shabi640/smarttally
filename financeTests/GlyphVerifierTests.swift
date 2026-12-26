//
//  GlyphVerifierTests.swift
//  financeTests
//
//  §0.10 三期（路线①）：货币符号字形分类器的接线验收。v2（E1 裁定，模型 s20260902）
//  在原四个层面上扩了三面触发（改写方向表 / ¥ 捞回 / 幻影否决）：
//    ① 模型能从 app bundle 加载并推理（.mlmodelc 真的进了包 —— 不是「文件在仓库里」）；
//    ② 真实裁剪 fixture 的档位落位（GlyphFixtures/ 下 18 张来自 glyphlab 真实 eval 集、
//       人工逐张目视打标的裁剪：决定性 €-误读、E、OTHER 对照、·/*-误读 ¥、星标/bullet、
//       ⓘ→€ 幻影、真 € 对照 —— 档位期望值全部先用 predlist 在 Mac 上按 s20260902
//       CoreML 路径逐张实测过，见 scratchpad glyphlab/v2/e1/s20260902-set*.csv）；
//    ③ 等分裁剪估算器的纯几何（逐参数照抄 glyphlab evalcrop.swift）；
//    ④ 字形 pass 的文本层行为（假分类器注入：方向表改写、捞回、否决、三档投票）
//       与议会第五家族 glyph 的接线（改写→铁证恢复、候选→投票/单票疑点、合票弹劾、
//       真 € 护城河、零符号升级、捞回→¥ 类内裁决链、否决→假冲突消失链）。
//

import Testing
import Foundation
import CoreGraphics
import ImageIO
@testable import finance

/// Bundle(for:) 需要一个类作锚点（Swift Testing 的 struct 不行）。
private final class GlyphFixtureLocator {}

/// GlyphFixtures/ 下的真实裁剪（financeTests 是 FileSystemSynchronizedRootGroup，
/// PNG 自动进测试包资源；不同 Xcode 版本对子目录的保留行为不一，两种路径都试）。
private func fixtureImage(_ name: String) throws -> CGImage {
    let bundle = Bundle(for: GlyphFixtureLocator.self)
    let url = try #require(
        bundle.url(forResource: name, withExtension: "png", subdirectory: "GlyphFixtures")
            ?? bundle.url(forResource: name, withExtension: "png"),
        "测试包里找不到 fixture \(name).png")
    let data = try Data(contentsOf: url)
    let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
    return try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
}

/// 把一张真实裁剪接到 applyGlyphTiers 的分类闭包上：只有 offset 命中才送分类器，
/// 其余格弃权 —— 与真实现「逐格裁剪」的差别仅在裁剪来源，动作层完全同路。
private func fixtureClassifier(_ verifier: GlyphVerifier, crop: CGImage, at offset: Int)
    -> (Int) -> (label: String, confidence: Double)? {
    { i in i == offset ? verifier.verify(symbolCrop: crop) : nil }
}

// MARK: - ① 模型入包 + ② 真实裁剪档位落位

struct GlyphVerifierModelTests {

    @Test("模型从 app bundle 加载成功并能推理 —— .mlmodelc 入包的实证")
    func bundleModelLoadsAndClassifies() throws {
        let verifier = try #require(GlyphVerifier.shared,
                                    "GlyphClassifier.mlmodelc 不在 app bundle 里或加载失败")
        let crop = try fixtureImage("july-amazon-4228-o7-c9-gbp")
        let result = try #require(verifier.verify(symbolCrop: crop))
        #expect(["GBP", "EUR", "USD", "YEN", "KRW", "E", "OTHER"].contains(result.label))
        #expect(result.confidence > 0 && result.confidence <= 1)
    }

    @Test("决定性 €-误读样本（Vision conf=1.00 读成 €，真身是 £）→ GBP 高置信，落改写档")
    func decisiveEuroMisreadsHitRewriteBand() throws {
        let verifier = try #require(GlyphVerifier.shared)
        // amazon-basket 的 Subtotal €50°0 / €25°0、amazon-round3 的 Subtotal €50°°
        // —— 真实 eval 集里 Vision 误读现场的原像素（s20260902 Mac 实测 1.00/0.999/0.987）。
        for name in ["amazon-basket-o5-c9-eur", "amazon-basket-o12-c0-eur",
                     "amazon-round3-o7-c9-eur"] {
            let result = try #require(verifier.verify(symbolCrop: try fixtureImage(name)))
            #expect(result.label == "GBP", "\(name) 判成了 \(result.label)")
            #expect(result.confidence >= GlyphVerifier.rewriteThreshold,
                    "\(name) 置信度 \(result.confidence) 未达改写线")
        }
    }

    @Test("E 样本（47 字符长行等分格裁掉 £ 左缘）→ GBP 改写档 —— E1 裁定事实：decisive8 全升改写（v1 0.785 候选档，s20260902 实测 0.973）")
    func eCropRisesToRewriteBand() throws {
        let verifier = try #require(GlyphVerifier.shared)
        let result = try #require(verifier.verify(symbolCrop: try fixtureImage("amazon-basket-o25-c6-E")))
        #expect(result.label == "GBP")
        #expect(result.confidence >= GlyphVerifier.rewriteThreshold,
                "E 样本置信度 \(result.confidence) 应达改写线（E1 裁定 decisive8 零档位退步、全在改写档）")
    }

    @Test("Vision 读对的 £（对照组）→ GBP 高置信：改写档对正确文本是幂等的（£→£ 无事发生）")
    func correctlyReadPoundConfirms() throws {
        let verifier = try #require(GlyphVerifier.shared)
        let result = try #require(verifier.verify(symbolCrop: try fixtureImage("july-amazon-4228-o7-c9-gbp")))
        #expect(result.label == "GBP")
        #expect(result.confidence >= GlyphVerifier.rewriteThreshold)
    }

    @Test("OTHER 对照（字母 G/P、数字 0 的格）→ top-1 = OTHER，三档全不介入")
    func otherCropsStayOut() throws {
        let verifier = try #require(GlyphVerifier.shared)
        for name in ["amazon-basket-o24-c0-G", "amazon-basket-o24-c8-0", "image-unknown-o12-c0-P"] {
            let result = try #require(verifier.verify(symbolCrop: try fixtureImage(name)))
            #expect(result.label == "OTHER", "\(name) 判成了 \(result.label)")
        }
    }

    @Test("¥ 捞回 fixture（Vision 把小字号 ¥ 读成 ·/* 的真实裁剪）→ YEN ≥0.95，接上触发面即改写成 ¥")
    func yenSalvageCropsRewriteToYen() throws {
        let verifier = try #require(GlyphVerifier.shared)
        // E1 裁定 2 的 18/18 捞回集里取 4 张：3 张 ·（amazon.co.jp ×2 + uniqlo）+ 1 张 *
        // （s20260902 Mac 实测 1.00/1.00/1.00/0.990）。token 形态按真实 OCR 输出构造。
        let cases: [(name: String, token: String)] = [
            ("jp-search1-o28-c0-x", "·1,980"),
            ("jp-search2-o19-c0-x", "·1,980"),
            ("uq-product1-o7-c0-x", "·2,990"),
            ("jp-search5-o18-c0-x", "*1,980"),
        ]
        for c in cases {
            let crop = try fixtureImage(c.name)
            let direct = try #require(verifier.verify(symbolCrop: crop))
            #expect(direct.label == "YEN", "\(c.name) 判成了 \(direct.label)")
            #expect(direct.confidence >= GlyphVerifier.rewriteThreshold,
                    "\(c.name) 置信度 \(direct.confidence) 未达捞回线")
            let outcome = ReceiptOCR.applyGlyphTiers(
                to: c.token, classify: fixtureClassifier(verifier, crop: crop, at: 0))
            #expect(outcome.text == "¥" + c.token.dropFirst(), "\(c.name) 捞回后文本 \(outcome.text)")
            #expect(outcome.rewrites == 1 && outcome.vetoes == 0)
        }
    }

    @Test("星标 fixture（真星形图标的裁剪）→ OTHER 高置信：捞回触发面上零误改")
    func starIconCropsDoNotSalvage() throws {
        let verifier = try #require(GlyphVerifier.shared)
        // E1 误触面 12 张零误改；取 2 张真星标（otto 商品星级、amazon.de 星标图标，
        // s20260902 Mac 实测 OTHER 1.00/0.999）。
        for name in ["otto-search2-o16-c0-x", "de-search1b-o23-c7-x"] {
            let crop = try fixtureImage(name)
            let direct = try #require(verifier.verify(symbolCrop: crop))
            #expect(direct.label == "OTHER", "\(name) 判成了 \(direct.label)")
            // 就算它落在捞回触发面（* 后随数字），YEN 条件不成立 → 文本纹丝不动。
            let outcome = ReceiptOCR.applyGlyphTiers(
                to: "*1,980", classify: fixtureClassifier(verifier, crop: crop, at: 0))
            #expect(outcome.text == "*1,980" && outcome.rewrites == 0 && outcome.vetoes == 0,
                    "\(name) 不该被捞回改写")
        }
    }

    @Test("ⓘ→€ 幻影 fixture（info 图标被 Vision 读成 €）→ P(OTHER)≥0.95，裸符号面否决、不再入币种证据")
    func phantomEuroCropsAreVetoed() throws {
        let verifier = try #require(GlyphVerifier.shared)
        // E1 裁定 3 的 9 张幻影里取 2 张（amazon.de / amazon.co.uk，
        // s20260902 Mac 实测 P(OTHER)=1.00/1.00）。形态按真实 OCR 输出：`Sponsored €`。
        for name in ["de-search3-o22-c10-eur", "uk-search1-o28-c10-eur"] {
            let crop = try fixtureImage(name)
            let direct = try #require(verifier.verify(symbolCrop: crop))
            #expect(direct.label == "OTHER", "\(name) 判成了 \(direct.label)")
            #expect(direct.confidence >= GlyphVerifier.rewriteThreshold,
                    "\(name) P(OTHER)=\(direct.confidence) 未达否决线")
            let outcome = ReceiptOCR.applyGlyphTiers(
                to: "Sponsored €", classify: fixtureClassifier(verifier, crop: crop, at: 10))
            #expect(outcome.vetoes == 1 && outcome.rewrites == 0, "\(name) 该被否决")
            #expect(DraftAudit.currencyFromSymbols(in: outcome.text).isEmpty,
                    "\(name) 否决后不该再有币种证据：\(outcome.text)")
            #expect(!DraftAudit.lineLooksMonetary(outcome.text))
        }
    }

    @Test("⚠️ 真 € fixture 不被否决（false-veto 对称面）：EUR 高置信，证据原样保留")
    func genuineEuroCropsSurviveVeto() throws {
        let verifier = try #require(GlyphVerifier.shared)
        // E1 对称检查：真符号 142 张 P(OTHER) 最大 0.4565，θ=0.95 零误否决。
        // 取 2 张真 €（amazon.de 商品价，s20260902 Mac 实测 EUR 1.00/1.00），
        // 各走一个否决面：价格 token 面 + 裸符号面。
        let priceCrop = try fixtureImage("de-product1b-o11-c0-eur")
        let priced = ReceiptOCR.applyGlyphTiers(
            to: "€19,99", classify: fixtureClassifier(verifier, crop: priceCrop, at: 0))
        #expect(priced.text == "€19,99" && priced.vetoes == 0 && priced.rewrites == 0)
        #expect(DraftAudit.currencyFromSymbols(in: priced.text) == ["EUR"])

        let bareCrop = try fixtureImage("de-search1b-o24-c0-eur")
        let direct = try #require(verifier.verify(symbolCrop: bareCrop))
        #expect(direct.label == "EUR" && direct.confidence >= GlyphVerifier.rewriteThreshold)
        let bare = ReceiptOCR.applyGlyphTiers(
            to: "Preis in €", classify: fixtureClassifier(verifier, crop: bareCrop, at: 9))
        #expect(bare.text == "Preis in €" && bare.vetoes == 0)
        #expect(DraftAudit.currencyFromSymbols(in: bare.text) == ["EUR"])
    }
}

// MARK: - ③ 等分裁剪估算器纯几何（evalcrop.swift 逐参数对照）

struct GlyphCropEstimatorTests {

    @Test("符号格 = 词框 ÷ Character 数等分：位置、宽高与 evalcrop 逐参数一致")
    func cellRectMatchesEvalcrop() {
        // 47 字符行、词框 (100, 200, 470×20) → 格宽 10，第 6 格从 x=160 起、占满全高。
        let box = CGRect(x: 100, y: 200, width: 470, height: 20)
        let cell = ReceiptOCR.symbolCellRect(wordBox: box, charCount: 47, offset: 6)
        #expect(cell == CGRect(x: 160, y: 200, width: 10, height: 20))
        // 首格 / 末格。
        #expect(ReceiptOCR.symbolCellRect(wordBox: box, charCount: 47, offset: 0)?.minX == 100)
        #expect(ReceiptOCR.symbolCellRect(wordBox: box, charCount: 47, offset: 46)?.maxX == 570)
    }

    @Test("几何门槛与 evalcrop 相同：词框高 <8 或格宽 <3 → 不裁（分类器对糊格无发言权）")
    func cellRectGuards() {
        let shortBox = CGRect(x: 0, y: 0, width: 470, height: 7.9)
        #expect(ReceiptOCR.symbolCellRect(wordBox: shortBox, charCount: 47, offset: 0) == nil)
        let narrowBox = CGRect(x: 0, y: 0, width: 100, height: 20)   // 40 字符 → 格宽 2.5
        #expect(ReceiptOCR.symbolCellRect(wordBox: narrowBox, charCount: 40, offset: 0) == nil)
        // 越界 offset 防御。
        #expect(ReceiptOCR.symbolCellRect(wordBox: narrowBox, charCount: 0, offset: 0) == nil)
        #expect(ReceiptOCR.symbolCellRect(wordBox: narrowBox, charCount: 10, offset: 10) == nil)
    }

    @Test("pad2 外扩 + 图幅钳制 + 取整：cropPx 的矩形运算逐参数一致")
    func paddedCropRectMatchesCropPx() {
        // 图内：四周各扩 2。
        #expect(ReceiptOCR.paddedCropRect(CGRect(x: 10, y: 10, width: 10, height: 20),
                                          imageWidth: 100, imageHeight: 100)
                == CGRect(x: 8, y: 8, width: 14, height: 24))
        // 贴左上角：钳到 0，宽高按 evalcrop 的 min(图幅-起点, 原宽+4) 公式收缩。
        #expect(ReceiptOCR.paddedCropRect(CGRect(x: 0.5, y: 1, width: 10, height: 20),
                                          imageWidth: 100, imageHeight: 100)
                == CGRect(x: 0, y: 0, width: 14, height: 24))
        // 贴右下角：宽高被图幅截断。
        #expect(ReceiptOCR.paddedCropRect(CGRect(x: 95, y: 90, width: 10, height: 20),
                                          imageWidth: 100, imageHeight: 100)
                == CGRect(x: 93, y: 88, width: 7, height: 12))
    }
}

// MARK: - ④ 字形 pass 的文本层行为（假分类器注入）

struct GlyphTierTests {

    /// 记录假分类器被问过哪些 offset（触发面判定的观测口）。
    private final class Recorder {
        var asked: [Int] = []
    }

    /// 假分类器：按「该 offset 的字符」查表返回结果，并记录被问过的 offset。
    private static func classifier(_ table: [Character: (String, Double)],
                                   for string: String,
                                   recorder: Recorder? = nil)
        -> (Int) -> (label: String, confidence: Double)? {
        let chars = Array(string)
        return { offset in
            recorder?.asked.append(offset)
            return table[chars[offset]].map { (label: $0.0, confidence: $0.1) }
        }
    }

    @Test("改写档方向表（E1 裁定 2）：≥0.95 时 →£/→€/→$/→¥ 四方向都改字；KRW 表外只记诊断；同类幂等")
    func rewriteFollowsDirectionTable() {
        // €→£（三期原方向）：改写、不投票。
        let toPound = ReceiptOCR.applyGlyphTiers(to: "Subtotal €50°0",
                                                 classify: Self.classifier(["€": ("GBP", 0.99)],
                                                                           for: "Subtotal €50°0"))
        #expect(toPound.text == "Subtotal £50°0")
        #expect(toPound.rewrites == 1 && toPound.votes.isEmpty)
        // £→€（E1 新增方向：v1 这里只降级成一张 EUR 票，s20260902 EUR ≥0.95 档 32/32 后放行）。
        let toEuro = ReceiptOCR.applyGlyphTiers(to: "Subtotal £50.00",
                                                classify: Self.classifier(["£": ("EUR", 1.0)],
                                                                          for: "Subtotal £50.00"))
        #expect(toEuro.text == "Subtotal €50.00")
        #expect(toEuro.rewrites == 1 && toEuro.votes.isEmpty)
        // €→$（E1 新增方向）：字符级改写家族安全 —— ISO 归属仍由 $ 类内裁决定。
        // 接续 ° 还原：改写在前、还原零改动地吃到修正后的符号。
        let toDollar = ReceiptOCR.applyGlyphTiers(to: "€50°0",
                                                  classify: Self.classifier(["€": ("USD", 0.99)],
                                                                            for: "€50°0"))
        #expect(toDollar.text == "$50°0" && toDollar.rewrites == 1)
        let (restored, changed) = DraftAudit.normalizeSuperscriptPrices(toDollar.text)
        #expect(changed && restored == "$50.00")
        #expect(DraftAudit.currencyFromSymbols(in: restored) == ["USD"])
        // €→¥（E1 新增方向）：¥ 的 CNY/JPY 归属交给类内裁决，这里只还原字形。
        let toYen = ReceiptOCR.applyGlyphTiers(to: "€1,980",
                                               classify: Self.classifier(["€": ("YEN", 0.99)],
                                                                         for: "€1,980"))
        #expect(toYen.text == "¥1,980" && toYen.rewrites == 1)
        // KRW：真实集零样本、无背书 → 表外。不改写、不投票，只计 krwHits 诊断。
        let krw = ReceiptOCR.applyGlyphTiers(to: "€5,000",
                                             classify: Self.classifier(["€": ("KRW", 0.99)],
                                                                       for: "€5,000"))
        #expect(krw.text == "€5,000" && krw.rewrites == 0 && krw.votes.isEmpty)
        #expect(krw.krwHits == 1)
        // 同类幂等：£ 判 GBP 哪怕 1.0 也无事发生（expected == label 不改）。
        let idem = ReceiptOCR.applyGlyphTiers(to: "£50.00",
                                              classify: Self.classifier(["£": ("GBP", 1.0)],
                                                                        for: "£50.00"))
        #expect(idem.text == "£50.00" && idem.rewrites == 0)
    }

    @Test("改写在 ° 还原之前：€50°0 → £50°0 → 既有逻辑还原成 £50.00，铁证自然恢复")
    func rewriteThenDegreeRestoreRecoversIronProof() {
        // 全页 £→€ 统一误读帧（amazon-basket 的真实形态），逐行过字形 pass。
        let misread = ["amazon.co.uk", "Subtotal €50°0", "€25°0", "Proceed to checkout (2 items)"]
        let rewritten = misread.map { line in
            ReceiptOCR.applyGlyphTiers(to: line,
                                       classify: Self.classifier(["€": ("GBP", 1.0)], for: line)).text
        }.joined(separator: "\n")
        #expect(rewritten.contains("Subtotal £50°0"))

        // ° 还原接续在改写之后（调用方先拿到改写后的文本再 normalize）。
        let (restored, changed) = DraftAudit.normalizeSuperscriptPrices(rewritten)
        #expect(changed)
        #expect(restored.contains("Subtotal £50.00"))
        #expect(restored.contains("£25.00"))

        // 铁证恢复端到端：符号集重新只剩 GBP，decideCurrency 零改动地拿回铁证 ——
        // 二期在这一帧只能靠 TLD 消歧（certain=false）或弹劾，三期直接是铁证。
        #expect(DraftAudit.currencyFromSymbols(in: restored) == ["GBP"])
        let decided = DraftAudit.decideCurrency(ocrText: restored, aiCurrency: "EUR",
                                                homeCurrency: "EUR")
        #expect(decided.code == "GBP")
        #expect(decided.certain)
    }

    @Test("候选档（0.70~0.95）不改字只投票，且只收 GBP/EUR（E1：家族理由维持）；<0.70 完全不介入")
    func candidateBandVotesAndLowBandAbstains() {
        // E→£ 0.785（B1 实测决定性样本）：文本原样，投 GBP 票。
        let line = "extra E10 Amazon Gift Card"
        let e = ReceiptOCR.applyGlyphTiers(to: line,
                                           classify: Self.classifier(["E": ("GBP", 0.785)], for: line))
        #expect(e.text == line)
        #expect(e.rewrites == 0)
        #expect(e.votes == ["GBP"])
        // <0.70：桶实测精度不可用，一票都不投。
        let low = ReceiptOCR.applyGlyphTiers(to: line,
                                             classify: Self.classifier(["E": ("GBP", 0.69)], for: line))
        #expect(low.votes.isEmpty && low.rewrites == 0)
        // 候选档的家族类（USD/YEN/KRW 字形指不到国别）与 E/OTHER：不投 ——
        // 乱投会搅浑 ¥/$ 类内裁决；改写档才是它们的介入方式（≥0.95 + 方向表）。
        let usdVoteBand = ReceiptOCR.applyGlyphTiers(to: "€25°0",
                                                     classify: Self.classifier(["€": ("USD", 0.80)], for: "€25°0"))
        #expect(usdVoteBand.votes.isEmpty && usdVoteBand.rewrites == 0)
        #expect(usdVoteBand.text == "€25°0")
        // OTHER 0.99 在证据符号上不再是「不介入」而是幻影否决（E1 裁定 3）——
        // 与 v1 的差异是刻意的：符号置空格、不入币种证据。
        let other = ReceiptOCR.applyGlyphTiers(to: "€25°0",
                                               classify: Self.classifier(["€": ("OTHER", 0.99)], for: "€25°0"))
        #expect(other.votes.isEmpty && other.rewrites == 0)
        #expect(other.vetoes == 1 && other.text == " 25°0")
    }

    @Test("幻影否决触发面：裸符号与价格 token 两个面都反杀；θ=0.95 之下不否决；否决面外（E/₩）不动")
    func phantomVetoTiers() {
        // 裸符号面（`Sponsored €`：ⓘ 幻影的真实形态 —— currencyFromSymbols 对
        // 裸符号照样计证据，这正是查证出的幻影进入路径）。
        let bare = "Sponsored €"
        let vetoed = ReceiptOCR.applyGlyphTiers(to: bare,
                                                classify: Self.classifier(["€": ("OTHER", 0.99)], for: bare))
        #expect(vetoed.vetoes == 1 && vetoed.rewrites == 0 && vetoed.votes.isEmpty)
        #expect(vetoed.text == "Sponsored  ")
        #expect(DraftAudit.currencyFromSymbols(in: vetoed.text).isEmpty)
        // 价格 token 面（删线 7 被 Vision 判成 $ 的形态，E1「Vision 判成货币的 OTHER」）：
        // 符号证据消失，真数字留下 —— 金额链路不受伤。
        let priced = ReceiptOCR.applyGlyphTiers(to: "$7.99",
                                                classify: Self.classifier(["$": ("OTHER", 0.99)], for: "$7.99"))
        #expect(priced.text == " 7.99" && priced.vetoes == 1)
        #expect(DraftAudit.currencyFromSymbols(in: priced.text).isEmpty)
        // θ 之下不否决（E1：真符号 P(OTHER) 最大 0.4565，0.95 裕度近半个概率轴；
        // 0.94 已在裕度带里，宁可放过）。
        let under = ReceiptOCR.applyGlyphTiers(to: bare,
                                               classify: Self.classifier(["€": ("OTHER", 0.94)], for: bare))
        #expect(under.text == bare && under.vetoes == 0)
        // 否决面外：E 不是币种证据（currencyFromSymbols 看不见它），OTHER 高分也不动。
        let notEvidence = ReceiptOCR.applyGlyphTiers(to: "E10 off",
                                                     classify: Self.classifier(["E": ("OTHER", 0.99)], for: "E10 off"))
        #expect(notEvidence.text == "E10 off" && notEvidence.vetoes == 0)
    }

    @Test("¥ 捞回触发面：token 含 ≥2 位数字且 ·/* 后随数字才裁；YEN≥0.95 才改；数字格不裁")
    func yenSalvageGating() {
        // 正面：·1,980 → 只裁 offset 0，YEN 0.99 → 改写成 ¥。
        let recorder = Recorder()
        let hit = ReceiptOCR.applyGlyphTiers(to: "·1,980",
                                             classify: Self.classifier(["·": ("YEN", 0.99)],
                                                                       for: "·1,980", recorder: recorder))
        #expect(hit.text == "¥1,980" && hit.rewrites == 1)
        #expect(recorder.asked == [0], "数字格不该被裁（E1 实测零收益）：\(recorder.asked)")
        // 星号后随空格：不是价格形态，触发面外。
        let spaced = Recorder()
        _ = ReceiptOCR.applyGlyphTiers(to: "* 4.5",
                                       classify: Self.classifier([:], for: "* 4.5", recorder: spaced))
        #expect(spaced.asked.isEmpty)
        // token 只有 1 位数字：触发面外（¥ 价至少两位数的 E1 门槛）。
        let single = Recorder()
        _ = ReceiptOCR.applyGlyphTiers(to: "·5",
                                       classify: Self.classifier([:], for: "·5", recorder: single))
        #expect(single.asked.isEmpty)
        // 触发了但分类器说 OTHER：不改写（星标零误触的机制保证），也不走否决 ——
        // ·/* 不是币种证据，无证据可否。
        let star = ReceiptOCR.applyGlyphTiers(to: "*12",
                                              classify: Self.classifier(["*": ("OTHER", 0.99)], for: "*12"))
        #expect(star.text == "*12" && star.rewrites == 0 && star.vetoes == 0)
        // 触发了但 top-1 是别的币种类：捞回只认 YEN（方向表不适用于非符号格）。
        let notYen = ReceiptOCR.applyGlyphTiers(to: "·1,980",
                                                classify: Self.classifier(["·": ("GBP", 0.99)], for: "·1,980"))
        #expect(notYen.text == "·1,980" && notYen.rewrites == 0)
    }

    @Test("触发面判定：符号+数字是价格 token；E 另须前邻非字母；裸证据符号也送鉴定（只走否决）")
    func triggerSurfaceGating() {
        // E10 的 E（offset 7）走价格 token 面；`£ 40` 的 £（offset 11，后随空格）
        // v2 起走裸证据符号面（幻影否决的查证结论：裸符号也被 currencyFromSymbols
        // 计证据，所以也要送鉴定）；SAVE20 的 E（前邻字母）仍在面外。
        let recorder = Recorder()
        let line = "SAVE20 E10 £ 40"
        _ = ReceiptOCR.applyGlyphTiers(to: line, classify: Self.classifier([:], for: line,
                                                                           recorder: recorder))
        #expect(recorder.asked == [7, 11])
        // 行尾裸符号（后面没有字符）：送鉴定不越界；非 OTHER 结果在裸符号面上
        // 无动作（裸符号改写无 E1 背书 —— 只有否决一个出口）。
        let tail = ReceiptOCR.applyGlyphTiers(to: "Total €",
                                              classify: Self.classifier(["€": ("GBP", 1.0)], for: "Total €"))
        #expect(tail.text == "Total €" && tail.rewrites == 0 && tail.votes.isEmpty && tail.vetoes == 0)
    }

    @Test("捞回→家族链端到端：· 改写成 ¥ 后 ISO 仍由 ¥ 类内裁决定（假名页→JPY 非铁证）；幻影否决让假冲突消失")
    func salvageAndVetoChainIntoCurrencyCouncil() {
        // 日文购物页：Vision 把 ¥1,980 读成 ·1,980（E1 裁定 2 的 18 张真实形态）。
        let pageLines = ["アマゾンジャパン", "レシート", "·1,980"]
        let salvaged = pageLines.map { line in
            ReceiptOCR.applyGlyphTiers(to: line,
                                       classify: Self.classifier(["·": ("YEN", 1.0)], for: line)).text
        }.joined(separator: "\n")
        #expect(salvaged.contains("¥1,980"))
        // 捞回只还原字形：手工表对 ¥ 硬默认 CNY（家族默认，不是国别判断）……
        #expect(DraftAudit.currencyFromSymbols(in: salvaged) == ["CNY"])
        // ……ISO 由既有 ¥ 类内裁决定：假名 ≥2 → script 票 → JPY，certain=false
        //（推断非铁证，audit 会亮 0.6 疑点 + CNY 一键候选 —— 二期链路零改动接续）。
        let decided = DraftAudit.decideCurrency(ocrText: salvaged, aiCurrency: "EUR",
                                                homeCurrency: "EUR")
        #expect(decided.code == "JPY")
        #expect(!decided.certain)

        // 幻影反面：同一页尾部混进 ⓘ→€ 幻影行。不否决的话符号集变 [CNY, EUR]，
        // 铁证失效滑进分支②、被 AI 的 EUR 抢走 —— E1 前的真实病灶。
        let phantomLine = "Sponsored €"
        let unvetoed = salvaged + "\n" + phantomLine
        #expect(Set(DraftAudit.currencyFromSymbols(in: unvetoed)) == ["CNY", "EUR"])
        let polluted = DraftAudit.decideCurrency(ocrText: unvetoed, aiCurrency: "EUR",
                                                 homeCurrency: "EUR")
        #expect(polluted.code == "EUR")   // 病灶确认：幻影抢走了币种
        // 否决后（P(OTHER)=1.0 的真实幻影像素见 phantomEuroCropsAreVetoed）：
        // 假冲突消失，¥ 类内裁决原样拿回 JPY。
        let vetoedLine = ReceiptOCR.applyGlyphTiers(
            to: phantomLine,
            classify: Self.classifier(["€": ("OTHER", 1.0)], for: phantomLine)).text
        let cleaned = salvaged + "\n" + vetoedLine
        #expect(DraftAudit.currencyFromSymbols(in: cleaned) == ["CNY"])
        let recovered = DraftAudit.decideCurrency(ocrText: cleaned, aiCurrency: "EUR",
                                                  homeCurrency: "EUR")
        #expect(recovered.code == "JPY")
        #expect(!recovered.certain)
    }
}

// MARK: - ④ 议会第五家族 glyph 的接线

struct GlyphCouncilTests {

    /// 全页 £→€ 统一误读 + 域名，无商户历史 —— 二期在这帧只能维持 € 铁证（票力 1.5）。
    private static let uniformEuroWithTLD = """
    amazon.co.uk
    Subtotal €50.00
    €25.00
    amazon.co.uk
    """

    /// £ 丢成字母 E 的帧（符号集为空）+ 域名，无历史 —— 二期零符号升级差一票（1.5 < 2.0）。
    private static let allEWithTLD = """
    amazon.co.uk
    Subtotal E50.00
    E25.00
    """

    @Test("glyphVote 进票箱：on-image 强票，1.0；只认 GBP/EUR，其他码一律弃权")
    func glyphVoteEntersCouncil() {
        let votes = DraftAudit.currencyCouncilVotes(ocrText: "hello", historyCurrency: nil,
                                                    glyphVote: "GBP")
        let glyph = votes.first { $0.family == .glyph }
        #expect(glyph == DraftAudit.CurrencyCouncilVote(family: .glyph, code: "GBP",
                                                        weight: DraftAudit.councilStrongVote,
                                                        onImage: true))
        // 防御：¥/$/₩ 家族类、非币种类不可能从 ReceiptOCR 传出来，传了也不进票箱
        //（E1 维持：KRW 接入不干净 → 议会端键集继续挡它）。
        for bogus in ["USD", "JPY", "KRW", "OTHER", "E"] {
            let v = DraftAudit.currencyCouncilVotes(ocrText: "hello", historyCurrency: nil,
                                                    glyphVote: bogus)
            #expect(!v.contains { $0.family == .glyph }, "\(bogus) 不该进票箱")
        }
        // 老调用点（不传）零票，行为与二期逐字节一致。
        #expect(!DraftAudit.currencyCouncilVotes(ocrText: "hello", historyCurrency: nil)
            .contains { $0.family == .glyph })
    }

    @Test("glyph + TLD 合票弹劾：全页€误读帧无历史也能翻成 GBP（二期差的那一票由字形补上）")
    func glyphPlusTLDImpeaches() {
        // 二期基线：无历史 → 票力 1.5 < 2.0，维持 € 铁证。
        let without = DraftAudit.decideCurrency(ocrText: Self.uniformEuroWithTLD,
                                                aiCurrency: "EUR", homeCurrency: "EUR")
        #expect(without.code == "EUR" && without.certain)
        // 三期：候选档字形票（on-image 1.0）+ TLD（1.0）[+ 点小数 0.5] ≥ 2.0，
        // € 铁证零支持 → 三道门全过，默认翻成 GBP，绝非新铁证。
        let with = DraftAudit.decideCurrency(ocrText: Self.uniformEuroWithTLD,
                                             aiCurrency: "EUR", homeCurrency: "EUR",
                                             glyphVote: "GBP")
        #expect(with.code == "GBP")
        #expect(!with.certain)

        // audit 认同一签名：0.8 疑点列明依据（域名+字形都是强票家族），€ 一键可回。
        let audit = DraftAudit.audit(
            draft: TransactionDraft(amount: 50.00, currency: "GBP",
                                    merchant: "Amazon", categoryName: "购物"),
            ocrText: Self.uniformEuroWithTLD,
            glyphVote: "GBP")
        let sus = audit.suspicion(.currency)
        #expect(sus?.score == 0.8)
        #expect(sus?.reasonZH.contains("页面域名") == true)
        #expect(sus?.reasonZH.contains("符号字形") == true)
        let cands = audit.candidates(.currency)
        #expect(cands.first?.value == "GBP")
        #expect(cands.count >= 2 && cands[1].value == "EUR" && cands[1].evidenceZH == "原文符号")
    }

    @Test("单票疑点（账本反对同款）：字形 0.70~0.95 档反对唯一铁证 → 值不动 + 疑点 + 一键候选")
    func singleGlyphDissentLightsSuspicionOnly() {
        // 无域名、无历史的纯 € 页 + 字形票 GBP：单家族 1.0 < 2.0，弹劾不成立。
        let plainEuro = "COFFEE HOUSE\nSubtotal €50.00\n€25.00"
        let decided = DraftAudit.decideCurrency(ocrText: plainEuro, aiCurrency: "EUR",
                                                homeCurrency: "EUR", glyphVote: "GBP")
        #expect(decided.code == "EUR")
        #expect(decided.certain)   // 铁证纹丝不动

        let audit = DraftAudit.audit(
            draft: TransactionDraft(amount: 50.00, currency: "EUR",
                                    merchant: "Coffee House", categoryName: "餐饮"),
            ocrText: plainEuro,
            glyphVote: "GBP")
        let currencySuspicions = audit.suspicions.filter { $0.field == .currency }
        #expect(currencySuspicions.count == 1)
        #expect(currencySuspicions.first?.score == 0.7)
        #expect(currencySuspicions.first?.reasonZH.contains("字形更像 £") == true)
        let cands = audit.candidates(.currency)
        #expect(cands.first?.value == "EUR")   // 当前值（铁证）永远第一
        #expect(cands.count >= 2 && cands[1].value == "GBP")
        #expect(cands[1].evidenceZH == "符号字形")
    }

    @Test("⚠️ A4 反事实的三期加固：glyph 对真 € 投 EUR 反而是护城河 —— 弹劾门槛三多一道闸")
    func glyphConfirmationIsAMoatForGenuineEuro() {
        // 真 € 页配点小数 + GBP 历史 + .co.uk：二期这里 GBP 票力 2.5（TLD+history+decimal）、
        // € 零支持 → 弹劾会翻（构造出的最坏情形）。
        let dotEuroOnUK = """
        amazon.co.uk
        Gift wrap\t€2.50
        TOTAL\t€14.99
        """
        let phase2 = DraftAudit.decideCurrency(ocrText: dotEuroOnUK, aiCurrency: "EUR",
                                               homeCurrency: "EUR", historyCurrency: "GBP")
        #expect(phase2.code == "GBP")   // 前提确认：没有字形票时弹劾确实成立
        // 三期：分类器看过真 € 的像素、候选档投出 EUR —— 门槛三（铁证零票力）挡下弹劾。
        // 「印在图上的证据优先」由此第一次有了像素级的执行者。
        let phase3 = DraftAudit.decideCurrency(ocrText: dotEuroOnUK, aiCurrency: "EUR",
                                               homeCurrency: "EUR", historyCurrency: "GBP",
                                               glyphVote: "EUR")
        #expect(phase3.code == "EUR")
        #expect(phase3.certain)
    }

    @Test("零符号升级：全 E 帧无历史时 glyph + TLD 两强一致 → 兜底让位 GBP + 疑点说明依据")
    func zeroSymbolGlyphPlusTLDUpgrades() {
        // 二期基线：TLD 单票 1.0 < 2.0 → 维持 EUR 兜底（H4c 疑点姿势）。
        let without = DraftAudit.decideCurrency(ocrText: Self.allEWithTLD,
                                                aiCurrency: "EUR", homeCurrency: "EUR")
        #expect(without.code == "EUR")
        // 三期：E 格的字形票 GBP（0.70~0.95 档）+ TLD ≥ 2.0，无强反对 → 升级。
        let with = DraftAudit.decideCurrency(ocrText: Self.allEWithTLD,
                                             aiCurrency: "EUR", homeCurrency: "EUR",
                                             glyphVote: "GBP")
        #expect(with.code == "GBP")
        #expect(!with.certain)

        let audit = DraftAudit.audit(
            draft: TransactionDraft(amount: 50.00, currency: "GBP",
                                    merchant: "Amazon", categoryName: "购物"),
            ocrText: Self.allEWithTLD,
            aiCurrency: "EUR",
            glyphVote: "GBP")
        let sus = audit.suspicion(.currency)
        #expect(sus?.score == 0.7)
        #expect(sus?.reasonZH.contains("没认出货币符号") == true)
        #expect(sus?.reasonZH.contains("页面域名") == true)
        #expect(sus?.reasonZH.contains("符号字形") == true)

        // 单 glyph 票（无 TLD）不够格：升级纪律与 H4c 一致，单家族永不拍板。
        let noTLD = "COFFEE HOUSE\nSubtotal E50.00\nE25.00"
        let single = DraftAudit.decideCurrency(ocrText: noTLD, aiCurrency: "EUR",
                                               homeCurrency: "EUR", glyphVote: "GBP")
        #expect(single.code == "EUR")
    }
}
