//
//  FMErrorMapping.swift
//  finance
//
//  端侧模型报错 → 用户能看懂、能行动的 `LedgerIntentError`。**全 App 唯一一份判据。**
//
//  为什么单独成文件（2026-08-17 轮 R-C）：这两个函数原来是 `TransactionAIAnalyzer` 的
//  private static（`:436` / `:463`），而 R-C 起有**三个**调用方要用同一份判据
//  （旧的 `analyze()` 链路 / `AssistantRouter` / `AssistantDeltaExtractor`）。
//  再抄一份就是「一个判据两个副本」—— 那类分家从来不会当场出事，只会在某天
//  一条链路认得 `assetsUnavailable`、另一条不认得的时候，以「同一台设备上两条 AI 路
//  给出两种解释」的形状显形。
//
//  ⚠️⚠️ **抽取是纯搬移：逐字节照抄，一个分支都没改、一个字面量都没动。**
//  旧链路的行为必须一个字不变（碑文纪律）——`TransactionAIAnalyzer` 里那两个 private
//  已删除，两处调用点改成 `FMErrorMapping.…`，除此之外那个文件一个字符没动。
//
//  ⭐⭐ **2026-09-22 · iOS 27 / AFM 3 适配：两代错误族并存（这个文件的第二段历史）。**
//  iOS 27 把 `LanguageModelSession.GenerationError` 整族标了 `deprecated: 27.0`（iOS 27.0 SDK 的
//  `FoundationModels.swiftinterface` 实读：9 个 case 一个没增没减，每个都写着 "Use … instead"），
//  而 **SDK 27 链接的二进制在 27 运行时抛的是替代族**：`LanguageModelError`（9 支）/
//  `LanguageModelSession.Error`（2 支）/ `SystemLanguageModel.Error.assetsUnavailable` /
//  `GeneratedContent.ParsingError`。同一份探针源码在 macOS 27.0 (26A428) 上编成三种二进制逐句实测
//  （`scratchpad/afm3-2026-09-22/adapt/E-probe/out/` 的 `probe26.txt` / `probe27.txt` / `probe26sdk26.txt`）：
//  linked SDK 27.0 的两份（target 26.0 与 27.0）对护栏句 / 拒答句 / 30033 字超限句都拿到
//  `LanguageModelError`，`as? GenerationError` = nil；同一份二进制用 vtool 改成 sdk 26.0 就拿回
//  `GenerationError`，且 `as? LanguageModelError` = nil。⇒ **两族互斥，由链接的 SDK 决定，⛔ 不由
//  宿主 OS 决定**（已装在手机上的 Xcode 26 构建升到 27 仍走旧族）。本机 `xcodebuild -showsdks`
//  只剩 iOS 27.0 一个 SDK ⇒ 不加下面那道分支，App 的每一次新构建在 27 上都会把护栏 / 超限 /
//  语言不支持全部塌成「AI 识别失败：原因不明」（`SmartSettingsView.message(for:)` 专写的那两句
//  永远走不到）。
//
//  **两代怎么并存**（用户 2026-09-22 拍板：针对 AFM 3 优化，保留对 AFM 2 的调教）：
//  · `mapGenerationError` 与 `map` 的第一步（`as? GenerationError`）**一个字不动** ——
//    iOS 26 运行时、以及 27 上跑的 SDK 26 构建，走的仍是这条；
//  · 27 那一族只在 `map` 里多一道 `if #available(iOS 27.0, macOS 27.0, *)` 分支（`mapIOS27Family`），
//    iOS 26 运行时这道门为假、整段跳过 ⇒ 26 上落到的判据与改前逐分支相同；
//  · ⚠️ 本机已跑不了 AFM 2（宿主模型换代），「26 / AFM 2 上没变」的依据是**代码路径不变** +
//    评测台 golden（`scripts/ailab/golden-afm2-2026-09/`，AFM 2 的记录）归档，⛔ 不是在 AFM 2 上实测过。
//  ⚠️ 两族的 `String(describing:)` 在 27 上都只剩 debugDescription（同一句护栏两族都印
//  "May contain unsafe content"，探针实测），**光看文本分不出类型** —— 判据必须是 `as?`，
//  ⛔ 别改成嗅字符串。回归网：`financeTests/FMErrorMappingTests.swift`（改前这文件零测试）。
//

import Foundation
import FoundationModels

/// 端侧模型错误的统一翻译层。⛔ 别在调用点各写一份 switch。
enum FMErrorMapping {

    /// 把端侧模型的 GenerationError 翻译成用户能看懂、能行动的错误。
    static func mapGenerationError(_ error: LanguageModelSession.GenerationError) -> LedgerIntentError {
        switch error {
        case .exceededContextWindowSize:
            return .aiContextTooLong
        case .guardrailViolation, .refusal:
            return .aiGuardrail
        case .assetsUnavailable:
            return .modelAssetsMissing
        // ⛔ 下面这几支的关联值**必须**走 `LedgerIntentError.AIFailureReason`
        //    （碑文在那个枚举上）：原来三支写的是**裸中文字面量**，于是英文界面上
        //    会印出「Recognition failed: AI 正忙，请稍后再试.」这种半中半英的句子，
        //    而 `check-translations.py` 结构上看不见字面量关联值。
        case .rateLimited, .concurrentRequests:
            return .aiFailed(LedgerIntentError.AIFailureReason.busy.text)
        // ⭐⭐ **2026-08-19 轮 R-Q：这一支从 `aiFailed` 里独立出来。**
        //    ⚠️ 它是这张表里**唯一一支「重试没有用」**的失败：Apple Intelligence
        //    支持哪些语言跟随**系统设置**，App 侧改不了 —— 套在 `aiFailed` 的宿主句
        //    （「…可以稍后重试」）里等于指错出路。碑与文案在 `aiLanguageUnsupported`。
        //    旧 unsupportedLocale 半句无生产构造点，已退役；这里继续用独立系统设置出路。
        case .unsupportedLanguageOrLocale:
            return .aiLanguageUnsupported
        case .decodingFailure, .unsupportedGuide:
            return .aiFailed(LedgerIntentError.AIFailureReason.badOutputFormat.text)
        @unknown default:
            if looksLikeMissingModelAssets(error) { return .modelAssetsMissing }
            // §7-51：系统那句话跟系统语言走、翻译表也查不到 —— 它进面包屑，不上屏。
            LedgerDiagnostics.step("AI 生成失败（SDK 新增分支）：\(error)")
            return .aiFailed(LedgerIntentError.AIFailureReason.unknown.text)
        }
    }

    /// 从错误描述里嗅探「模型资源缺失」的特征（modelcatalog / no underlying assets）。
    static func looksLikeMissingModelAssets(_ error: Error) -> Bool {
        let text = String(describing: error).lowercased()
        return text.contains("modelcatalog")
            || text.contains("underlying assets")
            || text.contains("unifiedassetframework")
    }

    /// 任意 `respond()` 抛出物 → `LedgerIntentError`。**全 App 的模型错误都从这一口进**：
    /// 新链路（R-C 的两跳）从 R-C 起就走它；2026-09-22 起旧链路（`TransactionAIAnalyzer.analyze`
    /// 那段 do/catch）也只走它 —— 原来那两支 catch 与这里的 ①③ 逐分支相同（对照写在那处 catch 上）。
    ///
    /// 三步（iOS 26 运行时只有 ①③，与改前逐分支相同）：
    /// ① 旧族 `GenerationError` → `mapGenerationError`（一个字没动）；
    /// ② **iOS 27 起**：替代族 → `mapIOS27Family`（`#available` 门，26 上整段跳过）；
    /// ③ 嗅模型资源缺失 → `.modelAssetsMissing`；否则面包屑 + 一句走 `L()` 的实话。
    /// ⚠️ ①② 谁先谁后不影响结果（两族互斥，见文件头），① 在前只是让旧代码原地不动。
    static func map(_ error: Error) -> LedgerIntentError {
        if let generation = error as? LanguageModelSession.GenerationError {
            return mapGenerationError(generation)
        }
        if #available(iOS 27.0, macOS 27.0, *), let mapped = mapIOS27Family(error) {
            return mapped
        }
        if looksLikeMissingModelAssets(error) {
            return .modelAssetsMissing
        }
        // §7-51：底层那句话跟**系统**语言走、不跟 App 语言走，翻译表也查不到它 ——
        // 它进面包屑（诊断要的就是原文），屏幕上给一句走 `L()` 的实话。
        // ⚠️ 措辞两代皆真：走到这里的既不是旧族、也不是 27 族（改前那句「非 GenerationError」
        //    在 27 上会读成「只认旧族」），所以把真实类型名一起印进去 —— 只进诊断，不上屏。
        LedgerDiagnostics.step("AI 生成失败（不属于任何已知的模型错误族 · \(type(of: error))）：\(error)")
        return .aiFailed(LedgerIntentError.AIFailureReason.unknown.text)
    }

    // MARK: - iOS 27 / AFM 3 起的替代族（门在 `map`；iOS 26 运行时到不了这里）

    /// 27 的四个替代类型 → `LedgerIntentError`；不属于这四个 ⇒ nil（`map` 接着走嗅探那一步，
    /// 与旧族 `@unknown default` 的待遇相同）。每一支的落点都对齐旧族同名 case 的落点 ——
    /// 同一台设备上 26 与 27 两种运行时对同一种失败给的必须是同一句话。
    @available(iOS 27.0, macOS 27.0, *)
    static func mapIOS27Family(_ error: Error) -> LedgerIntentError? {
        if let model = error as? LanguageModelError {
            return mapLanguageModelError(model)
        }
        if let session = error as? LanguageModelSession.Error {
            switch session {
            // `.concurrentRequests` = 旧族同名 case（→ busy）。`.transcriptMutationWhileResponding`
            // 同档：两支都是「session 正在答、这一刻又被碰了」（第二次 respond / 答到一半改 transcript），
            // 探针实测 debugDescription 自称 "This is a programmer error" —— 对用户而言等这一轮
            // 答完再试就好，与 busy 的出路（宿主句「可以稍后重试」）一致；⛔ 不落 unknown：
            // 那是「没认出来」的兜底，这两支是认出来了。
            case .concurrentRequests, .transcriptMutationWhileResponding:
                return .aiFailed(LedgerIntentError.AIFailureReason.busy.text)
            @unknown default:
                return nil
            }
        }
        if let system = error as? SystemLanguageModel.Error {
            switch system {
            case .assetsUnavailable:
                return .modelAssetsMissing
            @unknown default:
                return nil
            }
        }
        // 旧族 `.decodingFailure` 的替身：`content.value(_:forProperty:)` 解不出结构时抛它
        // （探针实测：读不存在的属性 / 读错类型都是它，而且**与链接的 SDK 无关** ——
        // vtool 改成 sdk 26.0 的二进制也拿到它，所以这一支不靠旧族兜）。
        if error is GeneratedContent.ParsingError {
            return .aiFailed(LedgerIntentError.AIFailureReason.badOutputFormat.text)
        }
        return nil
    }

    /// `LanguageModelError` 9 支 → `LedgerIntentError`。旧 → 新的对照照 SDK 27 接口里每个旧 case
    /// 的 "Use … instead" 抄：exceededContextWindowSize → contextSizeExceeded；guardrailViolation /
    /// refusal / rateLimited / unsupportedLanguageOrLocale 同名；unsupportedGuide →
    /// unsupportedGenerationGuide（assetsUnavailable / concurrentRequests / decodingFailure 三支
    /// 不在这个枚举里，见 `mapIOS27Family`）。另有三支旧族没有的 case：`unsupportedCapability` /
    /// `unsupportedTranscriptContent` / `timeout` —— 探针没触发到它们，落点只凭接口语义定，理由就地写。
    @available(iOS 27.0, macOS 27.0, *)
    static func mapLanguageModelError(_ error: LanguageModelError) -> LedgerIntentError {
        switch error {
        case .contextSizeExceeded:
            return .aiContextTooLong
        case .guardrailViolation, .refusal:
            return .aiGuardrail
        // 关联值走 `AIFailureReason`，碑在那个枚举上（裸中文字面量会印出半中半英的句子）。
        // `.timeout` 归 busy：请求超时是暂态，宿主句的「可以稍后重试」是真出路。
        case .rateLimited, .timeout:
            return .aiFailed(LedgerIntentError.AIFailureReason.busy.text)
        // 独立成一句、⛔ 不进 `aiFailed`：重试没有用（R-Q 的碑在 `aiLanguageUnsupported`）。
        case .unsupportedLanguageOrLocale:
            return .aiLanguageUnsupported
        // 三支同一档：都是 **App 这边的请求形状**模型吃不下 —— schema 里的 guide / 要求的能力
        // （guidedGeneration / toolCalling …）/ transcript 里塞了它不认的条目。旧族里同性质的
        // `unsupportedGuide` 落的就是 badOutputFormat，这里照它；⛔ 不落 unknown（那是「没认出来」
        // 的兜底，这三支是认出来了）。⚠️ 「输出格式没解析出来」对后两支说得不够准（根本没到
        // 输出那一步），但上屏的宿主句（「…可以稍后重试，或打开 App 手动记一笔」）三支同样适用，
        // 而加一条新半句要动四语表 —— 本批不开这个口。
        case .unsupportedGenerationGuide, .unsupportedCapability, .unsupportedTranscriptContent:
            return .aiFailed(LedgerIntentError.AIFailureReason.badOutputFormat.text)
        @unknown default:
            if looksLikeMissingModelAssets(error) { return .modelAssetsMissing }
            // §7-51 同上：系统那句话进面包屑，不上屏。
            LedgerDiagnostics.step("AI 生成失败（SDK 新增分支）：\(error)")
            return .aiFailed(LedgerIntentError.AIFailureReason.unknown.text)
        }
    }
}
