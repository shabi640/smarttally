//
//  GlyphVerifier.swift
//  finance
//
//  货币符号字形分类器（§0.10 三期·路线①）—— 对 Vision 误读的**像素级二次鉴定**。
//
//  为什么需要它：Vision 会以 conf=1.00 的自信把小字号 £ 读成 €（Amazon 购物车实测，
//  topCandidates(5) 里一个 £ 都没有），文本层永远救不回来。这里把符号区的原始像素
//  重新裁出来，交给一个专门只认「£ € $ ¥ ₩ E 其他」七类字形的小 CNN 重判。
//
//  模型：Resources/GlyphClassifier.mlmodel（glyphlab v2 产物 s20260902，4.9MB fp32，
//  版本元数据 2.0-s20260902，md5 bb2861956143a732a73620ea1f887402）。
//  E1 五候选盲评当选（scratchpad glyphlab/v2/e1/analysis-output.txt）：预声明四门全过，
//  真实集 ≥0.95 档四方向（GBP 33/33、EUR 32/32、USD 38/38、YEN 23/23）零判错。
//  · 输入 48×48 灰度，scaleFill 拉伸（与训练端 PIL BILINEAR 拉伸一致，
//    B1 用 predict.swift 对 115 张真实裁剪逐张验证过 CoreML↔PyTorch 全一致，
//    v2 用 predlist 对 E1 A+B 集 320 张复验同一加载/推理路径）；
//  · 输出概率已烤入温度校准（v2 T=0.930），阈值沿用 B1 常量（E1 裁定阈值不动）：
//      改写 ≥ 0.95（真实集该档精度 98.5%，错的 2 张是 ⓘ→€ 幻影 —— 由否决面反杀）
//      候选 0.70~0.95（真实集该档精度 ~89%，当默认不够格、当议会票绰绰有余）
//      < 0.70 不介入（该桶不可用）。
//
//  ⚠️ 模型是**增强不是依赖**：加载失败（bundle 里没有 / 编译坏了）→ shared 为 nil，
//  ReceiptOCR 的字形 pass 整个静默停用，识别链路与三期之前逐字节一致。
//

import Foundation
import CoreML
import CoreGraphics

final class GlyphVerifier: @unchecked Sendable {   // model/constraint 初始化后只读，MLModel 预测线程安全

    // MARK: 三档阈值（B1 验收钉死、E1 裁定沿用的常量，测试逐一引用）

    /// 改写档下限：≥ 0.95 且 top-1 落在方向 gating 表（GBP/EUR/USD/YEN，
    /// `ReceiptOCR.rewriteTargetOfLabel`）且与 OCR 字符不一致才改写 —— v2 起四个方向
    /// 都有真实样本背书（E1 裁定 1，该档零判错）。同一条线还是 ¥ 捞回（YEN ≥ 0.95）
    /// 与幻影符号否决（P(OTHER) ≥ 0.95，真符号 P(OTHER) 最大 0.4565，裕度近半轴）的门槛。
    static let rewriteThreshold = 0.95
    /// 候选档下限：0.70~0.95 不改写，只作议会第五家族（glyph, on-image 强票）投票。
    static let voteThreshold = 0.70

    private let model: MLModel
    private let constraint: MLImageConstraint
    private let inputName: String
    private let labelName: String
    private let probsName: String

    /// App 内的唯一入口：从本 target 的 bundle 加载 Xcode 编译好的 .mlmodelc。
    /// nil = 特性静默停用（模型是增强不是依赖）。
    static let shared: GlyphVerifier? = {
        guard let url = Bundle(for: GlyphVerifier.self)
            .url(forResource: "GlyphClassifier", withExtension: "mlmodelc") else { return nil }
        return GlyphVerifier(modelURL: url)
    }()

    /// - Parameter modelURL: `.mlmodelc`（已编译）或 `.mlmodel`（未编译，供 Mac 评测台，
    ///   运行时现场编译）。任何一步失败都返回 nil，不抛错 —— 调用方按「无此特性」继续。
    init?(modelURL: URL) {
        let compiledURL: URL
        if modelURL.pathExtension == "mlmodel" {
            guard let compiled = try? MLModel.compileModel(at: modelURL) else { return nil }
            compiledURL = compiled
        } else {
            compiledURL = modelURL
        }
        let config = MLModelConfiguration()
        config.computeUnits = .all   // 与 B1 验收测速同配置（warm P50 0.17ms）
        guard let m = try? MLModel(contentsOf: compiledURL, configuration: config),
              let inputPair = m.modelDescription.inputDescriptionsByName.first,
              let imageConstraint = inputPair.value.imageConstraint else { return nil }
        model = m
        constraint = imageConstraint
        inputName = inputPair.key
        labelName = m.modelDescription.predictedFeatureName ?? "classLabel"
        probsName = m.modelDescription.predictedProbabilitiesName ?? "classLabelProbs"
    }

    /// 对一个符号区裁剪做分类。
    /// - Returns: (七类标签 GBP/EUR/USD/YEN/KRW/E/OTHER, 校准后概率)；推理失败返回 nil。
    ///
    /// 预处理与 B1 验证工具 predict.swift **逐参数一致**：`MLFeatureValue(cgImage:constraint:
    /// options: [:])` 的默认缩放即 scaleFill 拉伸（115 张真实裁剪与 PyTorch 逐张对齐验证），
    /// 灰度转换由 CoreML 的 GRAYSCALE 图像输入自行完成 —— 不要在这里手写归一化。
    func verify(symbolCrop: CGImage) -> (label: String, confidence: Double)? {
        guard let fv = try? MLFeatureValue(cgImage: symbolCrop, constraint: constraint, options: [:]),
              let input = try? MLDictionaryFeatureProvider(dictionary: [inputName: fv]),
              let out = try? model.prediction(from: input),
              let label = out.featureValue(for: labelName)?.stringValue,
              let probs = out.featureValue(for: probsName)?.dictionaryValue,
              let confidence = probs[label]?.doubleValue else { return nil }
        return (label, confidence)
    }
}
