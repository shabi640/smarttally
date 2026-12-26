//
//  FMErrorMappingTests.swift
//  financeTests
//
//  钉住 `Services/FMErrorMapping.swift` —— 端侧模型报错 → `LedgerIntentError` 的**全 App 唯一一份判据**。
//  2026-09-22 之前它零测试（`financeTests` 里 grep `FMErrorMapping` 0 命中），而这一天查清
//  iOS 27 / AFM 3 把整族错误类型换了：`LanguageModelSession.GenerationError` 整族 `deprecated: 27.0`，
//  SDK 27 链接的二进制在 27 运行时抛 `LanguageModelError` 那一族，`map` 里那道 `as? GenerationError`
//  落空、护栏 / 超限 / 语言不支持全塌成「原因不明」（碑在 `FMErrorMapping` 文件头）。
//
//  三组读者：
//  ① **旧族 9 支**（iOS 26 运行时、以及 27 上跑的 SDK 26 构建走的那条）—— 每支一条，落点照
//     `mapGenerationError` 改前的表。⚠️ 在 27.0 模拟器上跑它同时钉住的是「27 上旧类型仍认得」
//     （旧类型只是 deprecated、没 obsoleted，接口实读）。
//  ② **27 族 13 支**（`LanguageModelError` 9 + `LanguageModelSession.Error` 2 +
//     `SystemLanguageModel.Error.assetsUnavailable` + `GeneratedContent.ParsingError`）—— 每支一条，
//     落点对齐旧族同名 case。这一组挂 `.enabled(if:)`：26.x 运行时上那些类型根本不存在，
//     整组以 **skipped** 出现，⛔ 不是静默过 —— 五门那条「0 skipped」要在 27.0 模拟器上量。
//  ③ **两代之外**：认不出的 `Error` → unknown；description 含模型资源缺失那三串 → 嗅探命中；
//     图片链路 do 块里自抛的 `LedgerIntentError.invalidAmount` 也走到 unknown（改前改后同）。
//
//  ⚠️ **这个文件 `import FoundationModels`，与仓里既有的 131 个测试文件不同**（2026-09-22 实数：
//  `grep -rl '^import FoundationModels' financeTests` 0 命中）。理由：被测的判据吃的就是那个框架的
//  错误类型，不 import 构造不出来。但它**零 `respond()`、零 `availability` 读取、零模型调用** ——
//  全部是 `.init(debugDescription:)` 这类纯值构造，与模型装没装、Apple Intelligence 开没开无关
//  ⇒ 不会因模型缺席而 skipped（那才是「零 import」那条碑要挡的事）。
//
//  ⚠️ `LedgerIntentError` 不是 `Equatable`（带关联值），照仓里的写法把落点压成短标签再比；
//  `aiFailed` 那支连半句原文一起比 —— 那半句就是用户屏上看得见的差别。
//

import Testing
import Foundation
import FoundationModels
@testable import finance

// MARK: - 脚手架

/// 落点 → 短标签。
private func landing(_ error: LedgerIntentError) -> String {
    switch error {
    case .aiContextTooLong: return "aiContextTooLong"
    case .aiGuardrail: return "aiGuardrail"
    case .modelAssetsMissing: return "modelAssetsMissing"
    case .aiLanguageUnsupported: return "aiLanguageUnsupported"
    case .aiFailed(let reason): return "aiFailed(\(reason))"
    default: return "other(\(error))"
    }
}

private func aiFailed(_ reason: LedgerIntentError.AIFailureReason) -> String {
    "aiFailed(\(reason.text))"
}

/// 27 那一族的类型在 26.x 运行时上根本不存在 —— ② 那组的开关。
private var hasIOS27ErrorFamily: Bool {
    if #available(iOS 27.0, macOS 27.0, *) { return true } else { return false }
}

/// 两代之外的错误：description 由调用方指定（嗅探读的就是 `String(describing:)`）。
private struct StubError: Error, CustomStringConvertible {
    let description: String
}

// MARK: - ① 旧族 9 支

@Suite("FMErrorMapping · 旧族 GenerationError 9 支（iOS 26 运行时 / SDK 26 构建）")
struct FMErrorMappingLegacyFamilyTests {

    private typealias GenerationError = LanguageModelSession.GenerationError

    private func context(_ text: String = "x") -> GenerationError.Context {
        GenerationError.Context(debugDescription: text)
    }

    @Test("exceededContextWindowSize → aiContextTooLong")
    func contextWindow() {
        let error = GenerationError.exceededContextWindowSize(context(
            "Content contains 20512 tokens, which exceeds the maximum allowed context size of 8192."))
        #expect(landing(FMErrorMapping.map(error)) == "aiContextTooLong")
    }

    @Test("guardrailViolation → aiGuardrail")
    func guardrail() {
        let error = GenerationError.guardrailViolation(context("May contain unsafe content"))
        #expect(landing(FMErrorMapping.map(error)) == "aiGuardrail")
    }

    @Test("refusal → aiGuardrail")
    func refusal() {
        let error = GenerationError.refusal(GenerationError.Refusal(transcriptEntries: []),
                                            context("May contain sensitive content"))
        #expect(landing(FMErrorMapping.map(error)) == "aiGuardrail")
    }

    @Test("assetsUnavailable → modelAssetsMissing")
    func assets() {
        let error = GenerationError.assetsUnavailable(context())
        #expect(landing(FMErrorMapping.map(error)) == "modelAssetsMissing")
    }

    @Test("rateLimited → aiFailed(busy)")
    func rateLimited() {
        let error = GenerationError.rateLimited(context())
        #expect(landing(FMErrorMapping.map(error)) == aiFailed(.busy))
    }

    @Test("concurrentRequests → aiFailed(busy)")
    func concurrent() {
        let error = GenerationError.concurrentRequests(context())
        #expect(landing(FMErrorMapping.map(error)) == aiFailed(.busy))
    }

    @Test("unsupportedLanguageOrLocale → aiLanguageUnsupported（独立一句，不进 aiFailed）")
    func language() {
        let error = GenerationError.unsupportedLanguageOrLocale(context())
        #expect(landing(FMErrorMapping.map(error)) == "aiLanguageUnsupported")
    }

    @Test("decodingFailure → aiFailed(badOutputFormat)")
    func decoding() {
        let error = GenerationError.decodingFailure(context())
        #expect(landing(FMErrorMapping.map(error)) == aiFailed(.badOutputFormat))
    }

    @Test("unsupportedGuide → aiFailed(badOutputFormat)")
    func guide() {
        let error = GenerationError.unsupportedGuide(context())
        #expect(landing(FMErrorMapping.map(error)) == aiFailed(.badOutputFormat))
    }

    /// `map` 的第一步就是 `mapGenerationError`：两口对同一支给同一落点（R-C「逐分支相同」的机器读者）。
    @Test("map 与 mapGenerationError 对旧族 9 支逐支同落点")
    func mapAgreesWithDirectMapping() {
        let all: [GenerationError] = [
            .exceededContextWindowSize(context()), .assetsUnavailable(context()),
            .guardrailViolation(context()), .unsupportedGuide(context()),
            .unsupportedLanguageOrLocale(context()), .decodingFailure(context()),
            .rateLimited(context()), .concurrentRequests(context()),
            .refusal(GenerationError.Refusal(transcriptEntries: []), context()),
        ]
        #expect(all.count == 9)
        for error in all {
            #expect(landing(FMErrorMapping.map(error)) == landing(FMErrorMapping.mapGenerationError(error)))
        }
    }
}

// MARK: - ② iOS 27 族 13 支

@Suite("FMErrorMapping · iOS 27 族（SDK 27 链接的二进制在 27 运行时抛的）13 支",
       .enabled(if: hasIOS27ErrorFamily,
                "iOS 27 起才有这一族类型；26.x 运行时上这组以 skipped 出现，⛔ 不是静默过"))
struct FMErrorMappingIOS27FamilyTests {

    @Test("助手错误标签不包含 debugDescription 或 ParsingError 的原始账目")
    func assistantErrorTagKeepsUserContentOut() {
        guard #available(iOS 27.0, macOS 27.0, *) else { return unreachable() }
        let privateContent = "Private ledger Tesco £65"
        let context = LanguageModelError.contextSizeExceeded(.init(
            contextSize: 1, tokenCount: 2, debugDescription: privateContent))
        #expect(AssistantRouter.errorTag(context) == "contextSizeExceeded")
        let parsing = GeneratedContent.ParsingError(rawContent: privateContent,
                                                    debugDescription: privateContent)
        #expect(AssistantRouter.errorTag(parsing) == "ParsingError")
        #expect(!AssistantRouter.errorTag(parsing).contains(privateContent))
    }

    /// suite 的开关与函数里的 `#available` 是同一个判据，走到这里是自相矛盾。
    private func unreachable() {
        Issue.record("suite 的 .enabled(if:) 说有 27 族、函数里的 #available 却为假")
    }

    @Test("contextSizeExceeded → aiContextTooLong（数字照探针 b：contextSize 8192 / tokenCount 20512）")
    func contextSize() {
        guard #available(iOS 27.0, macOS 27.0, *) else { return unreachable() }
        let error = LanguageModelError.contextSizeExceeded(.init(
            contextSize: 8192, tokenCount: 20512,
            debugDescription: "Content contains 20512 tokens, which exceeds the maximum allowed context size of 8192."))
        #expect(landing(FMErrorMapping.map(error)) == "aiContextTooLong")
    }

    @Test("guardrailViolation → aiGuardrail（探针 a1 那句）")
    func guardrail() {
        guard #available(iOS 27.0, macOS 27.0, *) else { return unreachable() }
        let error = LanguageModelError.guardrailViolation(.init(debugDescription: "May contain unsafe content"))
        #expect(landing(FMErrorMapping.map(error)) == "aiGuardrail")
    }

    @Test("refusal → aiGuardrail（探针 a2 那句）")
    func refusal() {
        guard #available(iOS 27.0, macOS 27.0, *) else { return unreachable() }
        let error = LanguageModelError.refusal(.init(explanation: "", debugDescription: "May contain sensitive content"))
        #expect(landing(FMErrorMapping.map(error)) == "aiGuardrail")
    }

    @Test("rateLimited → aiFailed(busy)")
    func rateLimited() {
        guard #available(iOS 27.0, macOS 27.0, *) else { return unreachable() }
        let error = LanguageModelError.rateLimited(.init(resetDate: nil, debugDescription: "x"))
        #expect(landing(FMErrorMapping.map(error)) == aiFailed(.busy))
    }

    @Test("timeout → aiFailed(busy)：超时是暂态，「稍后重试」是真出路")
    func timeout() {
        guard #available(iOS 27.0, macOS 27.0, *) else { return unreachable() }
        let error = LanguageModelError.timeout(.init(debugDescription: "x"))
        #expect(landing(FMErrorMapping.map(error)) == aiFailed(.busy))
    }

    @Test("unsupportedLanguageOrLocale → aiLanguageUnsupported（独立一句，不进 aiFailed）")
    func language() {
        guard #available(iOS 27.0, macOS 27.0, *) else { return unreachable() }
        let error = LanguageModelError.unsupportedLanguageOrLocale(.init(
            languageCode: Locale.LanguageCode("th"), debugDescription: "x"))
        #expect(landing(FMErrorMapping.map(error)) == "aiLanguageUnsupported")
    }

    @Test("unsupportedGenerationGuide → aiFailed(badOutputFormat)（旧 unsupportedGuide 的替身）")
    func guide() {
        guard #available(iOS 27.0, macOS 27.0, *) else { return unreachable() }
        let error = LanguageModelError.unsupportedGenerationGuide(.init(schemaName: "transaction", debugDescription: "x"))
        #expect(landing(FMErrorMapping.map(error)) == aiFailed(.badOutputFormat))
    }

    @Test("unsupportedCapability → aiFailed(badOutputFormat)：请求形状那一档")
    func capability() {
        guard #available(iOS 27.0, macOS 27.0, *) else { return unreachable() }
        let error = LanguageModelError.unsupportedCapability(.init(capability: .guidedGeneration, debugDescription: "x"))
        #expect(landing(FMErrorMapping.map(error)) == aiFailed(.badOutputFormat))
    }

    @Test("unsupportedTranscriptContent → aiFailed(badOutputFormat)：请求形状那一档")
    func transcript() {
        guard #available(iOS 27.0, macOS 27.0, *) else { return unreachable() }
        let error = LanguageModelError.unsupportedTranscriptContent(.init(unsupportedContent: [], debugDescription: "x"))
        #expect(landing(FMErrorMapping.map(error)) == aiFailed(.badOutputFormat))
    }

    @Test("LanguageModelSession.Error.concurrentRequests → aiFailed(busy)（旧同名 case 的落点）")
    func concurrent() {
        guard #available(iOS 27.0, macOS 27.0, *) else { return unreachable() }
        let error = LanguageModelSession.Error.concurrentRequests
        #expect(landing(FMErrorMapping.map(error)) == aiFailed(.busy))
    }

    @Test("LanguageModelSession.Error.transcriptMutationWhileResponding → aiFailed(busy)")
    func mutation() {
        guard #available(iOS 27.0, macOS 27.0, *) else { return unreachable() }
        let error = LanguageModelSession.Error.transcriptMutationWhileResponding
        #expect(landing(FMErrorMapping.map(error)) == aiFailed(.busy))
    }

    @Test("SystemLanguageModel.Error.assetsUnavailable → modelAssetsMissing")
    func assets() {
        guard #available(iOS 27.0, macOS 27.0, *) else { return unreachable() }
        let error = SystemLanguageModel.Error.assetsUnavailable(.init(debugDescription: "x"))
        #expect(landing(FMErrorMapping.map(error)) == "modelAssetsMissing")
    }

    @Test("GeneratedContent.ParsingError → aiFailed(badOutputFormat)（旧 decodingFailure 的替身，探针 decoding 那句）")
    func parsing() {
        guard #available(iOS 27.0, macOS 27.0, *) else { return unreachable() }
        let error = GeneratedContent.ParsingError(
            rawContent: "{\"verb\": \"log\"}",
            debugDescription: "GeneratedContent does not contain a property 'nope'.")
        #expect(landing(FMErrorMapping.map(error)) == aiFailed(.badOutputFormat))
    }

    /// `map` 的第二步就是 `mapLanguageModelError`：两口对 9 支逐支同落点。
    @Test("map 与 mapLanguageModelError 对 9 支逐支同落点")
    func mapAgreesWithDirectMapping() {
        guard #available(iOS 27.0, macOS 27.0, *) else { return unreachable() }
        let all: [LanguageModelError] = [
            .contextSizeExceeded(.init(contextSize: 1, tokenCount: 2, debugDescription: "x")),
            .rateLimited(.init(resetDate: nil, debugDescription: "x")),
            .guardrailViolation(.init(debugDescription: "x")),
            .refusal(.init(explanation: "", debugDescription: "x")),
            .unsupportedCapability(.init(capability: .guidedGeneration, debugDescription: "x")),
            .unsupportedTranscriptContent(.init(unsupportedContent: [], debugDescription: "x")),
            .unsupportedGenerationGuide(.init(schemaName: nil, debugDescription: "x")),
            .unsupportedLanguageOrLocale(.init(languageCode: Locale.LanguageCode("th"), debugDescription: "x")),
            .timeout(.init(debugDescription: "x")),
        ]
        #expect(all.count == 9)
        for error in all {
            #expect(landing(FMErrorMapping.map(error)) == landing(FMErrorMapping.mapLanguageModelError(error)))
        }
    }
}

// MARK: - ③ 两代之外

@Suite("FMErrorMapping · 两代之外的错误")
struct FMErrorMappingFallbackTests {

    @Test("认不出的 Error → aiFailed(unknown)：真实原因进面包屑，不上屏")
    func unknownError() {
        let error = StubError(description: "The operation couldn’t be completed. (NSURLErrorDomain error -1009.)")
        #expect(landing(FMErrorMapping.map(error)) == aiFailed(.unknown))
    }

    @Test("description 含模型资源缺失那三串之一 → modelAssetsMissing（不分大小写）")
    func missingAssetsSniff() {
        let samples = [
            "The operation couldn’t be completed. (com.apple.modelcatalog.errorDomain error 1.)",
            "Model has no underlying assets",
            "UnifiedAssetFramework: asset not found",
        ]
        for text in samples {
            #expect(FMErrorMapping.looksLikeMissingModelAssets(StubError(description: text)))
            #expect(landing(FMErrorMapping.map(StubError(description: text))) == "modelAssetsMissing")
        }
    }

    /// 图片链路 do 块里那句 `throw LedgerIntentError.invalidAmount` 被通用 catch 接住后走的就是这条
    /// （改前是原第二支 catch，改后是 `map` 的第三步，落点同为 unknown）。
    @Test("do 块里自抛的 LedgerIntentError 也落 aiFailed(unknown)")
    func ledgerIntentErrorThrownInsideDo() {
        #expect(landing(FMErrorMapping.map(LedgerIntentError.invalidAmount)) == aiFailed(.unknown))
    }
}
