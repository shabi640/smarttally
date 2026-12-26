//
//  LedgerIntentError.swift
//  finance
//
//  快捷指令链路的统一错误类型。
//
//  ⚠️ 这里必须遵循 CustomLocalizedStringResourceConvertible，不能只用
//  LocalizedError 或裸 NSError —— AppIntents **只**显示遵循这个协议的错误文案。
//  之前 AnalyzerError 里那几条精心写的中文（「请在系统设置中启用 Apple
//  Intelligence」等）用户一个字都看不到，只会看到系统的「操作无法完成」。
//
//  这条很要紧：主流程失败时用户不知道为什么，就会再轻点一次背面重试，
//  而保存链路没有任何幂等检查 —— 沉默的失败直接制造重复记账。
//

import Foundation
import AppIntents

enum LedgerIntentError: Error, CustomLocalizedStringResourceConvertible {
    /// 传进来的文本/图片里没有可识别内容
    case emptyInput
    /// 图片解码失败
    case unreadableImage
    /// OCR 没认出任何文字
    case noTextRecognized
    /// 设备不支持 Apple Intelligence
    case deviceNotSupported
    /// 下一版 · 中国内地（所有者 2026-11-24：内地掌柜只走千问）：App Store 账户在中国内地时，快捷指令这两条路（一句话记账 / 截图记账）不调手机上的 Apple 模型。
    /// 一句话记账 `LogSentenceIntent` 在抽取之前抛它；截图记账 `SmartLedgerImageIntent` 在「2. AI 提取」那一步抛它，被 `catch let error as LedgerIntentError`
    /// 接住 ⇒ 降级到现成的启发式草稿，确认框第一行印这一句（`localizedMessage`）。
    case onDeviceAIOffInRegion
    /// 用户没开 Apple Intelligence
    case appleIntelligenceNotEnabled
    /// 模型还在下载/准备
    case modelNotReady
    /// 其他模型不可用原因
    case modelUnavailable(String)
    /// 金额不合法（NaN、零、超出量级 —— 负数是退款/收入，合法）
    case invalidAmount
    /// 周期账模板的周期不合法（只认 monthly / weekly / yearly）
    case invalidPeriod
    /// 选中的图不是付款页（拒绝闸门：控制中心/系统界面这类污染截图）。
    /// ⚠️ 两条管线共用同一句话：照片入口在 `PhotoBackfillPipeline.run` 里返回它，
    /// 快捷指令入口的 `SmartLedgerImageIntent.swift:121-122` 目前还抄着自己的一份
    /// （它要在这句后面接一句 `requestChoice` 的追问）—— 下次动那段时换成
    /// `LedgerIntentError.notAPaymentPage.localizedMessage + 追问句`，别再手抄第二份。
    case notAPaymentPage
    /// 识别内容太长，超出端侧模型上下文
    case aiContextTooLong
    /// 内容被 AI 安全策略拦截（护栏 / 拒绝回答）
    case aiGuardrail
    /// 端侧模型资源没装到设备上（com.apple.modelcatalog 无资源）
    case modelAssetsMissing
    /// ⭐ **端侧模型说它不支持这台设备当前的语言/地区**（iOS 26 运行时是 `GenerationError
    /// .unsupportedLanguageOrLocale`、iOS 27 起是 `LanguageModelError.unsupportedLanguageOrLocale`，
    /// 两代都由 `FMErrorMapping` 认；2026-08-19 轮 R-Q 从 `aiFailed` 里独立出来）。
    ///
    /// ⚠️⚠️ **为什么它值一条自己的文案**：这一支与其余 AI 失败**根本不同** ——
    /// 别的失败「稍后重试」是真出路，而这一支重试一万次也是同一个结果
    /// （Apple Intelligence 的可用语言跟随**系统设置**，App 侧改不了）。
    /// 套在 `aiFailed` 的宿主句里，用户读到的是「AI 识别失败：当前语言或地区暂不支持。
    /// 稍后再试」—— 一句**指错出路**的话。
    ///
    /// ⭐ 这一支要说的是两件事：① 不是你说错了；② 出路在**系统设置**里
    /// （Apple 智能与 Siri → 语言）。原来还有第三件「③ 手动那条路一直在」，
    /// 2026-09-28 UI 简化第三轮删了（理由在 `localizedMessage` 这一支上：两个降级上屏面上是假出路）。
    /// ⚠️ 判据在**代码侧**（这个枚举），⛔ 不在 prompt 里 —— 同 R-Q 其余闸门。
    case aiLanguageUnsupported
    /// AI 生成失败的其他情况（带原始描述，便于诊断）
    case aiFailed(String)
    /// 数据库处于降级状态（内存容器），这时候保存等于假装记上了
    case databaseUnavailable
    /// ⭐⭐ **全表删除没有带确认凭据**（2026-09-01 波 1 · B1-01 收尾修）。
    ///
    /// ⚠️ 它是一条**给写代码的人**的闸，不是给用户的：`BulkEditPlan.isWholeLedger`
    /// 那道护栏此前只活在 `SmartSettingsView` 的一颗按钮上，落库函数自己不看它 ——
    /// 于是护栏的强度等于「以后没人再加第二个 `.delete` 调用点」这条口头约定。
    /// 现在 `applyBulkEdit(_:…, wholeLedgerConfirmed:)` 默认 `false`，全表档当场抛这一条。
    /// ⇒ 正常用户**永远读不到它**（那条路上有一张打字确认 alert）；读到了就说明
    /// 有人新加了一个绕过打字确认的调用点，而那正是这句话要吼出来的事。
    case wholeLedgerNotConfirmed
    /// 确认卡片放太久了，草稿会话已过期
    case draftSessionExpired
    /// 钱包自动化传来的金额文本解析不出有效数值（含空串 ——
    /// Shortcuts 侧字段映射错位 / 绑定偶发坏值的已知形态，Apple DTS thread 797233 未解）。
    /// 关联值 = 原始文本，回显给用户看映射错在哪。
    /// ⚠️ 原文只进这条对用户显示的 dialog，不进 LedgerDiagnostics 面包屑
    /// （面包屑进 UserDefaults、UserDefaults 进备份）。
    case amountUnparseable(String)
    /// 钱包自动化传来的金额读出来是 0。
    /// ⚠️ **与 amountUnparseable 分开是有意的**：0 不代表映射错了 ——
    /// 加油站/充电桩的预授权本来就是 0 元，映射完全正确。共用那句「请检查金额字段的
    /// 映射」等于指着用户去改一个没坏的东西，重配一遍下次刷卡照样是 0。
    /// （另一个已知来源是 DTS thread 797233 的绑定偶发 0.0 —— 那种确实是坏值，
    /// 但两种都不该被诊断成「映射错了」。）
    case amountIsZero(String)

    /// `aiFailed` / `modelUnavailable` 的**关联值是一句要上屏的半句话**
    /// —— 它被拼进 `localizedMessage` 里那句已经 `L()` 过的话中间，
    /// 所以它自己也必须走 `L()`。这个枚举就是那半句话的**全部合法取值**。
    ///
    /// ⛔ **两种写法都别再出现**（2026-08-15 轮 19 VF4 从 `TransactionAIAnalyzer` 收编）：
    /// · `error.localizedDescription` —— 跟**系统**语言走、不跟 App 语言走（§7-51）；
    /// · **裸中文字面量** —— 更糟：英文界面上会印出「Recognition failed: AI 正忙，
    ///   请稍后再试.」这种半中半英的句子，而 `check-translations.py` **结构上看不见它**
    ///   （那个脚本只体检 `L()` 的调用点，字面量关联值不在它的取样面里，§7-39 同族）。
    ///   现形处：`mapGenerationError` 的 `.rateLimited` / `.unsupportedLanguageOrLocale` /
    ///   `.decodingFailure` 三支，从轮 1 起就这么写着。
    ///
    /// ⚠️ 措辞是**名词性半句**，不带句号、不带「请稍后重试」——
    /// 那句出路已经在宿主句子里了（「稍后再试，或打开 App 手动记一笔。」），
    /// 关联值再说一遍就是同一件事说两遍（宪章①）。
    enum AIFailureReason {
        /// 模型忙 / 并发被限流。
        case busy
        /// 模型输出解不出结构（decodingFailure / unsupportedGuide）。
        case badOutputFormat
        /// 兜底：SDK 新增的分支、或没有被翻译成上面任何一条的底层错误。
        /// ⚠️ 真正的原因进 `LedgerDiagnostics` 面包屑，**不上屏**。
        case unknown

        var text: String {
            switch self {
            case .busy:
                return L("AI 正忙", "the model is busy")
            case .badOutputFormat:
                return L("输出格式没解析出来", "the model’s output couldn’t be read")
            case .unknown:
                return L("原因不明", "reason unknown")
            }
        }
    }

    /// ⚠️ 全部走 `L()`（中文在前）。这些是 AppIntents **唯一**会展示给用户的错误文案，
    /// 而目标用户是英国 / 德国 / 瑞士等欧洲用户 —— 裸中文等于「出错了但看不懂」。
    /// `LocalizedStringResource(stringLiteral:)` 是必须的：`L()` 返回的是运行时 String。
    var localizedStringResource: LocalizedStringResource {
        LocalizedStringResource(stringLiteral: localizedMessage)
    }

    /// 已经按当前语言选好的那句话。想拿纯 String 的调用点直接读它，
    /// 别再绕 `String(localized:)` ——那是把刚选好的文案又丢回 bundle 查一次表。
    var localizedMessage: String {
        switch self {
        case .emptyInput:
            return L("没有检测到文本。请确认屏幕上有账单内容后重试。",
                     "No text was detected. Make sure the payment details are on screen, then try again.")
        // ⚠️ 下面这两句必须**介质中立**（不许写死「截图」或「纸质小票」）：
        // 它们同时服务快捷指令（输入按设计是截图）和相册补账（全 App 唯一天然吃
        // 纸质小票实拍的入口）。以前写死「重新截图」，于是刚拍完一张纸质小票的用户
        // 被劝去「换一张更清晰的截图」—— 指错介质比说得笼统更糟。
        case .unreadableImage:
            return L("这张图读不出来，换一张再试试。",
                     "This image couldn’t be read. Try a different one.")
        case .noTextRecognized:
            return L("这张图里没有识别到文字。试着让画面更清晰、更端正一些，或者直接手动记一笔。",
                     "No text was recognised in this image. Try a sharper, straighter shot — or just log it by hand.")
        case .deviceNotSupported:
            // ⚠️ 这句（连同下一条）今天有**三个上屏面**，措辞必须三面皆真
            //    （2026-08-30 修，缘起过审审计的对抗核实）：
            //    ① 快捷指令确认框首行（`SmartLedgerImageIntent.reasonLine` 的 aiFailure 支）
            //    ② 相册补账表单的降级横幅副行（`AddTransactionFormView.aiFailureBanner`）
            //    ③ 设置助手的失败句（`SmartSettingsView.message(for:)` 的 default 支）。
            //    ①② 是**降级中**：提取结果就在同一屏、马上能存 —— 原句「所以用不了
            //    极速记账…手动记账、周期账、从相册补记」是当着可保存的结果劝人绕路；
            //    ③ 是真中止 —— 所以也 ⛔ 不许写「本笔已读出、可直接保存」。
            //    唯一三面皆真的形态是**只陈述事实**（不支持，这次没用上 AI）；
            //    可保存性由 ①② 的宿主面自己说（横幅标题 / 确认框下方的摘要与保存项）。
            // ⚠️ 2026-09-28 订正（UI 简化第三轮 · 记账表单单元）：② 对**这一档**已不成立 ——
            //    相册补账横幅从此只在出路在系统侧的四档（没开 Apple 智能 / 模型下载中 / 模型资源缺失 /
            //    语言不支持）印副行，设备不支持这一档只印标题（判据在 `AddTransactionFormView.aiFailureBanner`
            //    的 `failureReasonHasFix`）。⇒ 这一句今天只剩 ① ③ 两个上屏面；下一条
            //    `.appleIntelligenceNotEnabled` 仍是三面。「三面皆真」的措辞纪律照旧。
            return L("这台设备不支持 Apple Intelligence，这次没用上 AI。",
                     "This device doesn’t support Apple Intelligence, so AI wasn’t used this time.")
        case .appleIntelligenceNotEnabled:
            // 同上一条：三个上屏面、三面皆真。指路保留 —— 这一支的出路真的在系统设置里；
            // ⛔ 原句「在那之前，可以在 App 里手动记账」删去：在两个降级面上是假出路
            //    （屏上就是读好的这一笔，不需要也不该去手动重记）。
            return L("Apple Intelligence 没开，这次没用上 AI。在「设置 → Apple 智能与 Siri」里打开。",
                     "Apple Intelligence is off, so AI wasn’t used this time. Turn it on in Settings → Apple Intelligence & Siri.")
        case .onDeviceAIOffInRegion:
            // 下一版 · 中国内地。这句今天有**两个上屏面**，措辞必须两面皆真（同 `.deviceNotSupported` 那条「几个上屏面都要真」的写法：只陈述事实、不劝人绕路）：
            //    ① 快捷指令「截图记账」确认框首行（`SmartLedgerImageIntent.reasonLine` 的 aiFailure 支）：降级到启发式草稿，读好的这一笔就在同一屏、马上能存；
            //    ② 快捷指令「一句话记账」（`LogSentenceIntent`）的错误横幅：真中止，这次没读这句话。
            //    所以只说「内地账户不用手机上的 AI，这次没用上 AI」，⛔ 不写「可以手动记」（①上是假出路），也不指去系统设置（这不是设置能改的）。
            return L("App Store 账户在中国内地时，Smart Tally 不用手机上的 AI，这次没用上 AI。",
                     "With an App Store account in mainland China, Smart Tally doesn't use the phone's AI, so AI wasn't used this time.")
        case .modelNotReady:
            return L("AI 模型正在下载或准备中，请稍后再试。",
                     "The AI model is still downloading or getting ready. Try again shortly.")
        case .modelAssetsMissing:
            // ⭐ 2026-09-28 UI 简化第三轮（错误文案 = 限制事实 + 下一步）：删了两截。
            //   · 括号里的模拟器说明（「Mac 的系统设置里开启、且在模拟器的『设置』里也开启」）——
            //     那是写代码的人的环境知识，用户手里没有模拟器；
            //   · 句尾「也可以先用 App 内的手动记账」—— 与 `.appleIntelligenceNotEnabled` 删掉的那半句
            //     同一个病：这句话的上屏面里有两个是**降级中**（快捷指令确认框 / 相册补账表单的横幅），
            //     读好的这一笔就在同一屏、能直接存，劝人去手动重记是假出路；
            //     助手那一面用户本来就在 App 里。
            //   留下的出路两面皆真：出路在系统设置里（开着 Apple 智能、等模型下完）。
            return L("AI 模型还没装到这台设备上。在「设置 → Apple 智能与 Siri」里确认 Apple 智能已打开，连着 Wi-Fi 等模型下完。",
                     "The AI model isn’t on this device yet. Make sure Apple Intelligence is on in Settings → Apple Intelligence & Siri, then let the model download over Wi-Fi.")
        case .modelUnavailable(let reason):
            return L("AI 模型不可用：\(reason)",
                     "The AI model is unavailable: \(reason)")
        case .invalidAmount:
            return L("识别出的金额不合法，这一笔没有保存。请打开 App 手动记录。",
                     "The recognised amount isn’t valid, so nothing was saved. Open the app and log it by hand.")
        case .invalidPeriod:
            return L("周期账的重复周期无效，只支持每周、每月、每年。",
                     "That repeat interval isn’t valid — recurring entries support weekly, monthly and yearly only.")
        case .notAPaymentPage:
            return L("这张图里没有付款信息。请回到付款页再截一次。",
                     "No payment info in this image. Go back to the payment page and capture it again.")
        case .aiContextTooLong:
            return L("识别的内容太多了。试着只截「付款金额那一块」，或把截图裁小一点再试。",
                     "There’s too much text to process. Capture just the part with the payment total, or crop the screenshot smaller and retry.")
        case .aiGuardrail:
            return L("这张图的内容被 AI 安全策略拦下了，没能识别。打开 App 手动记一笔。",
                     "The AI safety policy blocked this image, so it wasn’t processed. Log it by hand in the app.")
        case .aiFailed(let reason):
            return L("AI 识别失败：\(reason)。稍后再试，或打开 App 手动记一笔。",
                     "Recognition failed: \(reason). Try again later, or log this entry by hand in the app.")
        case .aiLanguageUnsupported:
            // ⛔ **不许出现「稍后重试」**：这一支重试永远是同一个结果（碑在枚举那一条）。
            // ⭐ 2026-09-28 UI 简化第三轮：句尾「或者打开 App 手动记一笔」删了 —— 理由同上面
            //   `.modelAssetsMissing`（两个降级上屏面上读好的这一笔就在眼前；助手那一面本来就在 App 里）；
            //   「端侧」「现在」两个词也删了（前者是术语，后者不改变下一步）。
            //   `AssistantLanguageUnlockTests` 钉的两条照旧成立：无「稍后重试」、出路里有「Apple 智能」。
            return L("AI 读不了这台设备当前的语言。在「设置 → Apple 智能与 Siri」里换成它支持的语言。",
                     "The AI can’t read this device’s current language. Switch to a language it supports in Settings → Apple Intelligence & Siri.")
        case .databaseUnavailable:
            return L("账本数据库打不开，这一笔没有保存。请打开 Smart Tally 查看原因。",
                     "The ledger database couldn’t be opened, so nothing was saved. Open Smart Tally to see why.")
        case .draftSessionExpired:
            // The token may have belonged to an already saved receipt before process loss.
            return DraftSnippetFallbackText.message()
        // ⚠️ 措辞如实说「这一次没删」+ 指回那条正路，⛔ 不写「内部错误」这类不给出路的话。
        case .wholeLedgerNotConfirmed:
            return L("这一次要删的是一整段账，得先在确认框里把笔数打出来。什么都没有删掉。",
                     "This would wipe a whole stretch of the ledger, so it needs the count typed into the confirmation box first. Nothing was deleted.")
        case .amountUnparseable(let raw):
            // 空串单独一句：「没能从「」读出金额」是句看不懂的话，
            // 而空值恰恰是这批字段最常见的坏形态，值得直说。
            let shown = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            return shown.isEmpty
                ? L("自动化传来的金额是空的，这一笔没有保存。请检查钱包自动化里「金额」字段的映射，或打开 App 手动记一笔。",
                    "The amount passed by the automation was empty, so nothing was saved. Check the Amount field mapping in your Wallet automation, or log it by hand in the app.")
                : L("没能从「\(shown)」读出有效金额，这一笔没有保存。请检查钱包自动化里「金额」字段的映射，或打开 App 手动记一笔。",
                    "Couldn’t read a valid amount from “\(shown)”, so nothing was saved. Check the Amount field mapping in your Wallet automation, or log it by hand in the app.")
        case .amountIsZero:
            // ⚠️ 这句**不许**出现「检查映射」——0 元最常见的来源（加油站/充电桩预授权）
            // 映射是对的。只陈述发生了什么 + 一条真的走得通的出路。
            // 也不许写「实际扣款出来后会自动再记一次」：钱包触发器会不会为后续的
            // 实际扣款再跑一次，没有核实过，不许教一个可能不存在的行为。
            return L("这笔的金额是 0，没有保存（加油站、充电桩的预授权常常是 0）。真的扣款金额出来后，打开 App 手动记一笔。",
                     "This one came through as zero, so nothing was saved (pre-authorisations at fuel pumps and chargers are often zero). Once the real amount is charged, log it by hand in the app.")
        }
    }
}
