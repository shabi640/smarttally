//
//  LogSentenceIntent.swift
//  finance
//
//  「用一句话记账」的**系统通道**：快捷指令 / Siri / 聚焦都能触发。
//
//  为什么要有第二个入口（本仓铁律：**每个能力的手动入口一个不许撤，AI 永远是第二条路**，
//  而这一条反过来也成立 —— 一个只能在设置页深处点开的能力等于没有）：
//  记账助手页那条路要「打开 App → 账单页右上角 → 打字」（2026-08-19 R-P 之前是
//  「设置 → 智能设置」，主入口已经搬到账单页工具栏），而这条路是
//  「嘿 Siri，在 Smart Tally 记一笔」。同一份判据（`LedgerSentenceRules`）、
//  同一份 schema（`LedgerSentenceSchema`），只是确认与回执换成快捷指令环境的范式。
//
//  ⭐⭐ **确认不可省**（FoundationModels AUR 把 finance 列为 high-risk domain）：
//     这里走 `requestConfirmation(actionName:dialog:)` —— 与 `SmartLedgerImageIntent`
//     的 `.text` 档逐字同一姿势。⛔ 刻意**不**做 `.list` 档那套 `requestChoice` 纠错菜单：
//     那张菜单的每一行都来自 `DraftAudit` 从小票上捞到的**候选值**（「金额改为 711.50（總計）」），
//     而一句话里根本没有第二个候选 —— 硬摆出来只能是凭空编的选项，
//     那正是本仓反复禁止的形状。用户要改就改那句话再说一遍，或者进 App 用表单。
//
//  ⛔ **与 `LogWalletTransactionIntent` 的边界不许混**：那一条是**刷卡自动化**专用、
//     静默入库、不确认、有文档的边界（TutorialView.swift:418）。那一条保存时不碰 AI，
//     保存之后只在规则没命中时问 AI 给商家定一家店、悄悄挪过去（2026-11-18，`WalletShopPicker`）。这一条是**用户主动说的一句话**，
//     所以它有 AI、有确认。两条路的参数签名各自独立，⛔ 别去动那一条。
//
//  ⚠️ 元数据纪律与另外两个 intent 同一条：title / description / @Parameter title 一律英文、
//  ⛔ 不走 `L()` —— 系统在 App 启动前抽取它们，那时读不到语言设置。运行时 dialog 才走 `L()`。
//
//  ⚠️⚠️ **@Parameter 一旦发布就是身份。** 用户会把这个动作拖进自己的快捷指令里，
//  改参数签名 = 他配好的快捷指令当场变「需要修复」。`scripts/check-appintents-metadata.py`
//  的 CONTRACT 里钉着这一条（parameter_count = 1）。
//

import AppIntents
import Foundation
import os

/// 这条路的面包屑走 `Logger`，**不走 `LedgerDiagnostics`** —— 理由与
/// `LogWalletTransactionIntent` 逐字相同（照抄那段碑的要点，别在这里重新推一遍）：
/// `LedgerDiagnostics.begin()` 会把 `ledgerFlowEverRan` 置真，而那个 key 是首页
/// 「还没开启极速记账」指路牌的**不可逆**判据；而那块诊断面板的主语写死了是
/// **截图记账链路**，这条路写进去既冒名顶替、又会把上一次真的截图记账记录冲掉。
///
/// ⚠️ 同一条隐私纪律：只记结构，不记金额、不记商户名。
private let sentenceLogger = Logger(subsystem: "personal.finance", category: "log-sentence")

struct LogSentenceIntent: AppIntent {
    static var title: LocalizedStringResource = "Log by Sentence"
    static var description = IntentDescription(
        "Reads one sentence such as \"Starbucks 4.50\" and logs it, after showing you what it read.",
        searchKeywords: ["Smart Tally", "log", "expense", "sentence", "spend", "记账"])
    /// ⚠️ 必须 false：这个动作在快捷指令/Siri 里跑完就该回到用户手上，
    /// 改成 true 等于每记一笔都把 App 顶到脸上。`check-appintents-metadata.py` 钉着这一条。
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Sentence",
               description: "What you spent, in your own words — for example \"Starbucks 4.50\" or \"Tesco 12.40 yesterday\".",
               requestValueDialog: "What did you spend?")
    var sentence: String

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$sentence) in Smart Tally")
    }

    /// 返回形态只有 `ProvidesDialog`（编译产物 outputFlags == 4，与
    /// `LogWalletTransactionIntent` 同款、`check-appintents-metadata.py` 按整值钉着）。
    /// 产品选择保留纯 dialog 回执；`ShowsSnippetIntent` 会改变 outputFlags 契约。
    /// 确认 snippet 的限制见 `DraftEditSession.ConfirmStyle`，不泛指整个宿主。
    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let utterance = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !utterance.isEmpty else {
            return .result(dialog: Self.dialog(
                L("你没说要记什么。", "You didn’t say what to log.", AppLanguage.current)))
        }

        if Self.requiresAssistant(utterance) {
            return .result(dialog: Self.dialog(Self.assistantOnlyText(AppLanguage.current)))
        }

        // ① 代码侧拒绝边界先跑（零模型调用、确定性）。
        //    ⚠️ 拒绝**不是错误**：快捷指令里抛错会给一条红色横幅，而「请在记账表单中选择「退款」。」
        //    是一句正常的答复。⛔ 别改成 throw（同 `.list` 档「用户取消不该是红条」那条碑）。
        if let refusal = LedgerSentenceRules.refusal(for: utterance) {
            sentenceLogger.info("✍️ refused by wording gate (\(refusal.rawValue, privacy: .public))")
            return .result(dialog: Self.dialog(Self.refusalText(refusal)))
        }

        // ② 抽取（唯一一次模型调用）。⚠️ 它只给商户与分类 —— 金额/币种/日期在代码侧。
        let manager = TransactionManager(context: SharedModelContainer.shared.container.mainContext)
        let draft = try await LedgerSentenceExtractor.extract(utterance: utterance,
                                                              manager: manager,
                                                              homeCurrency: HomeCurrency.current)
        sentenceLogger.info("""
            ✍️ parsed (amount candidates \(draft.amountCandidateCount, privacy: .public), \
            merchant \(draft.merchant == nil ? "missing" : "present", privacy: .public), \
            day \(draft.day.token, privacy: .public))
            """)

        // ③ 参数落定后的能力边界。
        if let refusal = LedgerSentenceRules.unsupported(draft) {
            return .result(dialog: Self.dialog(Self.refusalText(refusal)))
        }
        // 缺金额：没有确认框可弹，这句话就是全部回答 ⇒ 必须给出下一步（带上数字再说一句）。
        // ⭐ 2026-09-28 UI 简化第三轮：与助手页草稿卡缺金额那一行（`SmartSettingsView.missingFieldText`）
        //   逐字同一句、同一条 key。原来那句「没读到金额，这一笔我不敢猜。…」删了（规格：⛔ 不自我辩解、不拟人）。
        // ⭐ AW3 ⑯（2026-10-31，NF-v29-6）：金额是被进账那两道网收走的 ⇒ ⛔ 不请用户补金额（补个数就成了一张支出卡），
        //   改说「像是钱进来、这一笔没记」（判据与话术在 `notConfirmableText`）。
        guard draft.canConfirm else {
            return .result(dialog: Self.dialog(Self.notConfirmableText(utterance: utterance)))
        }

        // ④ 确认（⛔ 不可省）。取消时 `requestConfirmation` 自己抛，什么都不保存。
        let transactionDraft = draft.transactionDraft(today: Date())
        do {
            try await requestConfirmation(
                actionName: .add,
                dialog: IntentDialog(LocalizedStringResource(stringLiteral:
                    Self.summaryText(draft, lang: AppLanguage.current))))
        } catch {
            sentenceLogger.info("✍️ confirmation dismissed — nothing saved")
            throw error
        }

        // ⑤ 落库。⚠️ `isAutoRecord: false` —— 用户在确认框上逐格看过，
        //    ⛔ 不该被打上「AI自动记账」的标签。
        //    ⚠️ `rule: .none` —— ⛔ AI 猜的分类不许变成一条从此管着这家店的规则
        //    （与对话页那条路同一条纪律，那边靠「没有 DraftEditStore 会话」达成）。
        //    ⚠️ 档位（R-M4）显式传：它在 ④ 的确认框上印过一行（`summaryText`），
        //    确认框说的必须就是落进去的 —— 不传等于确认「存入」、落库「普通」。
        //    ⚠️ 次数（W1-B/W4）同上：它在 ④ 印过一行，不传等于确认「1 次」、落库「没有次数」。
        //    ⭐ **单位由代码给**（`Transaction.sessionUnit`），⛔ 不是模型也不是用户打的字；
        //      两格**同进同出**（一个没有 `quantity` 的 `unit` 是库里一格没有主语的串）——
        //      与 `StoredValueBalance.sessionEdit` 的返回二元组是同一条纪律。
        //    ⚠️ 符号已经跟着金额定好（草稿那一格恒为正，方向由 `saveAndFinish` 收到的
        //      金额本身表达；一句话记账拒绝退款，所以这条路上金额恒为正）。
        //    ⭐ 波 3 的四格（B3-01…B3-04）同一条纪律：**每一格都在 ④ 的确认框上印过**
        //      （`summaryText`），所以每一格都必须显式传 —— 印了不传就是
        //      「确认了备注、库里一个字都没有」（同档位/次数那两条碑）。
        //      ⚠️ 备注走的是 `saveAndFinish` 那个**独立实参**（⛔ 它不从 draft 里自己摸）。
        // 模型猜到分类不代表用户点名；重复确认不得凭 AI 猜测改写已存分类。
        let categoryIsExplicit = AssistantThreadRules.categoryIsExplicit(
            draft.category, in: utterance, categories: manager.getAllCategoryNames(), merchant: draft.merchant)
        let outcome = try TransactionSharedLogic.saveAndFinish(
            draft: transactionDraft,
            rule: .none,
            isAutoRecord: false,
            categoryIsExplicit: categoryIsExplicit,
            note: transactionDraft.note,
            entryKind: transactionDraft.entryKind,
            accountName: transactionDraft.accountName,
            quantity: transactionDraft.quantity,
            unit: transactionDraft.quantity == nil ? nil : Transaction.sessionUnit,
            splitTag: transactionDraft.splitTag,
            taxTag: transactionDraft.taxTag)

        // 当场取值（`SmartLedgerImageIntent.SavedSummary` 同款卫生习惯）：dialog 在
        // perform 返回之后才渲染，`@Model` 的字段不留到那之后再读。
        let tx = outcome.transaction
        let txMerchant = tx.merchant
        let txCurrency = tx.currencyCode
        let txAmount = tx.amount
        let txCategory = tx.category
        let txDate = tx.date
        let txCreatedAt = tx.createdAt
        let lang = AppLanguage.current

        // 洞察 suffix —— 逐字照 `LogWalletTransactionIntent` 的七行契约：
        // milestoneFact ?? (rolls ? saveInsightFact : nil)，只挂真保存分支；
        // 幂等命中分支挂指路句，不挂洞察。
        let suffix: String?
        if outcome.wasDuplicate {
            suffix = L("如果你真的又买了一笔，请在 App 里手动记。",
                       "If you really made another purchase, log it manually in the app.", lang)
        } else if let fact = manager.milestoneFact(afterSaving: tx)
                    ?? (SaveInsight.rolls(seed: SaveInsight.seed(for: txCreatedAt))
                        ? manager.saveInsightFact(for: tx)
                        : nil) {
            // money-blur: 豁免（**Siri/快捷指令的回执**，不是 App 内的一屏）。
            // 那句话由系统对话框渲染/朗读，App 的 @AppStorage 管不到它；
            // 而它本身就是「刚替你记了这一笔」的确认（判据见 `DraftConfirmCard`）。
            suffix = SaveInsight.text(fact, txDate: txDate, lang: lang,
                                      now: Date(), calendar: .current)
        } else {
            suffix = nil
        }

        sentenceLogger.info("✍️ saved (duplicate=\(outcome.wasDuplicate, privacy: .public))")

        var lines = [LogWalletTransactionIntent.receiptPrefix(wasDuplicate: outcome.wasDuplicate,
                                                              txDate: txDate),
                     LogWalletTransactionIntent.receiptBody(merchant: txMerchant,
                                                            currency: txCurrency,
                                                            amount: txAmount,
                                                            category: txCategory,
                                                            date: txDate)]
        if let suffix { lines.append("\n" + suffix) }
        return .result(dialog: Self.dialog(lines.joined(separator: "\n")))
    }

    // MARK: - 文案（纯静态，单测入口）

    private static func dialog(_ text: String) -> IntentDialog {
        IntentDialog(LocalizedStringResource(stringLiteral: text))
    }

    /// 确认框上摆的那份摘要。⭐ **缺的那几格必须写出来**（同对话页草稿卡的纪律①）——
    /// 一张只印「星巴克 · £4.50」的摘要读起来像「全都对了」。
    /// ⚠️ 金额格式跟**设备地区**（⛔ 不套 `appLocale`，全仓硬约定）；
    /// 日期格式跟 **App 语言**（这是同一条约定的另一半）。
    /// money-blur: 豁免（确认面 —— 这份摘要就是「读出来是这样，确认后保存」）。
    static func summaryText(_ draft: LedgerSentenceDraft,
                            lang: String = AppLanguage.current,
                            now: Date = Date(),
                            calendar: Calendar = .current,
                            using money: (Double, String) -> String = { MoneyFormatter.string($0, code: $1) }) -> String {
        let amountText = money(draft.amount ?? 0, draft.currency)
        let merchant = draft.merchant ?? L("未知商户", "Unknown merchant", lang)
        let date = LedgerSentenceRules.date(for: draft.day, today: now, calendar: calendar)
        let dayText = date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted)
            .locale(appLocale(lang)))
        var lines = [
            L("读出来是这样，确认后保存:", "Here’s what I read — confirm to save:", lang),
            "🏠 \(merchant)",
            "💰 \(amountText)",
            "🏷️ \(draft.category.map { ShopNaming.displayName(canonical: $0, lang: lang) } ?? L("按你的规则归类", "Filed by your rules", lang))",
            "📅 \(dayText)",
        ]
        // 档位（R-M4）：读出来了就必须印 —— 这一格决定这笔进不进合计，
        // 确认框上看不见它等于替用户改口径。
        // ⭐ **2026-09-01 P1：印的是去向短语**（`DestinationLabel.phrase`，与记账表单
        //   那一行、详情页那一行**同一份词** —— 宪章⑨同一数据两处同口径；
        //   五个 rawValue ⛔ 不上屏，「充值 / 存入」这两个词也从这张卡上消失）。
        // ⭐⭐ **2026-09-02 波 3 · B3-04/B3-05：卡名不再传 nil。**
        //   原话是「一句话记账那条路只填档位、不填账户」——那一句今天不成立了：
        //   `LedgerSentenceRules.accountPrior` 拿**活名单 × 原话**读得出卡名。
        //   ⇒ 这一行现在说得出「充进健身卡」与「用健身卡付」两句真话
        //   （`DestinationLabel.kindText` 那张十格全表本来就答得出它们）。
        //   ⚠️ **档位为 nil 而卡名非 nil 时这一行也要印**（B3-05 那一支：「用它付」
        //   落库恒 `entryKind = nil` + 卡名）—— 只判 `draft.kind` 会让
        //   「用健身卡付了一节课 80」的去向在确认框上整行消失，而它跟着落库。
        if draft.kind != nil || draft.accountName != nil {
            let phrase = DestinationLabel.phrase(kind: draft.kind ?? .plain,
                                                accountName: draft.accountName,
                                                lang: lang)
            lines.append("⇄ \(phrase)")
        }
        // ⭐ 波 3 的三格（B3-01/02/03）：与档位那一行**逐字同构** —— 读出来了就必须印，
        //   而且每一格都跟着落库（下面 ⑤ 显式传）。⛔ 没读出来一个字都不印（宪章①）。
        if let note = draft.note {
            lines.append("📝 \(note)")
        }
        if draft.shared {
            lines.append("👥 \(L("共享", "Shared", lang))")
        }
        if draft.taxRelevant {
            lines.append("🧾 \(L("报税时要用", "Tax-relevant", lang))")
        }
        // 次数（W1-B 读出来、W4 印上来）：与档位那一行同一条理由 —— 读出来了就必须印。
        // 这一格会跟着落库（下面 ⑤ 显式传 `quantity:`），确认框上看不见它就等于
        // 让用户确认了一件他没被告知的事。
        // ⚠️ 渲染走 `StoredValueBalance.countText`（全 App 唯一那份），⛔ 不套币种 ——
        // 一节课不是一英镑（碑在 `Transaction.quantity`）。
        // ⚠️ 后缀「次」与表单那一行的固定后缀同一句：单位由代码钉死（`Transaction.sessionUnit`）。
        if let count = draft.sessionCount {
            lines.append("🔢 \(StoredValueBalance.countText(count)) \(L("次", "sessions", lang))")
        }
        if !draft.daySaid {
            lines.append(L("（你没说日期，按今天记）", "(you didn’t say a date, so today)", lang))
        }
        if draft.merchant == nil {
            lines.append(L("（没读到商户，保存后可以在 App 里补）",
                           "(no merchant found — you can add one in the app afterwards)", lang))
        }
        return lines.joined(separator: "\n")
    }

    static func requiresAssistant(_ utterance: String) -> Bool {
        if let prior = AssistantRouterRules.prior(utterance), prior.verb != .log { return true }
        // ⭐ 2026-10-14 assistant-fixes-r5（自查落点）：清目标被**否决**的存钱目标句（「别把 3000 的存钱目标删了」「存钱目标 3000 别删了」）——
        //   清目标的标记被否决压掉（或本来就没命中）之后，先验只剩金额形状那一票 `log/<amount>`，这条通道就会把它读成一笔 3000 的新支出递去确认；
        //   它说的是存钱目标这件设置 ⇒ 交给助手（06066c5b 上先验落 configure 的那几句本来就在这里交出去；判据碑在
        //   `AssistantRouterRules.vetoedClearLanding`）。
        if AssistantRouterRules.namesSavingsGoal(utterance), AssistantRouterRules.savingsGoalClearIsVetoed(utterance) { return true }
        if EntryEditRules.pointsAtOneEntry(utterance) { return true }
        if AssistantAmountCorrectionRules.heads.contains(where: {
            !LedgerSentenceRules.wordRanges(of: $0, in: utterance, caseInsensitive: true).isEmpty
        }) { return true }
        let bareCorrection = #"(?i)^\s*(?:(?:不对|错了)[，,:：\s]*(?:是)?\s*|(?:wrong|incorrect)[,;:.\s]+(?:(?:it's|it is|it was|should be)\s+)?)[£€$]?\s*\d"#
        if utterance.icuRange(of: bareCorrection, options: .regularExpression) != nil { return true }
        return EntryEditRules.correctedAmount(utterance) != nil
    }

    /// 草稿没有可确认的金额时那一句（纯静态，单测入口）。
    /// · 金额是被**进账那两道网**收走的（`LedgerSentenceRules.amountHeldAsMoneyIn`）⇒ 说「像是钱进来、这一笔没记」，再指一条真走得通的说法：
    ///   六语「我付了…… / I paid … / J’ai payé … / Ich habe … bezahlt / Pagué… / Paguei…」零模型实测都落一张可确认的支出草稿
    ///   （`AW3MoneyInSiriLineTests` 钉着；中文必须带「我」——「付了小费 20」照旧读不出方向，所以话术里写的是「我付了」）。
    /// · 其余缺金额（真没说数）照旧那一句（与助手页草稿卡 `SmartSettingsView.missingFieldText` 逐字同一句、同一条 key）。
    static func notConfirmableText(utterance: String, lang: String = AppLanguage.current) -> String {
        if LedgerSentenceRules.amountHeldAsMoneyIn(utterance) {
            return L("看起来是钱进来了，这一笔没有记。如果是你付出去的，请说「我付了……」再记一次。",
                     "This looks like money coming in, so nothing was logged. If you paid it, say “I paid …” and try again.",
                     lang)
        }
        return L("请补充金额，例如「星巴克 32」。",
                 "Add an amount, for example “Starbucks 4.50”.",
                 lang)
    }

    static func assistantOnlyText(_ lang: String) -> String {
        L("这条快捷指令用来新记一笔。查询或修改账，请在 App 里打开记账助手。",
          "This shortcut logs a new entry. To query or change entries, open the assistant in the app.", lang)
    }

    /// 域内拒绝的话术。⭐ **每一条 = 限制事实 + 下一步**（点名做不到的是哪一件事、这件事在哪儿做；
    /// 收入那一档没有一条路可指，只说限制）。
    /// ⚠️ 与 `SmartSettingsView.logRefusalText` 是**同一族措辞的两个渲染点**：
    /// 判据只有一份（`LedgerSentenceRefusal`），而这两处的落地环境不同
    /// （一处能摆 chips、一处只能说一句话）。改措辞时两处一起改。
    /// ⭐ 2026-09-28 UI 简化第三轮：五档**逐字**照搬助手页那一份（同一组 key，四语译文共用）。
    ///   原来这里那五句带「我只记…」「我不敢挑一个记」「记错方向比记不上更糟」这类自我辩解 ——
    ///   助手页 09-24 已缩短，这一处当时没跟上，同一件事在 Siri 与助手页上是两种说法。
    static func refusalText(_ refusal: LedgerSentenceRefusal,
                            lang: String = AppLanguage.current) -> String {
        switch refusal {
        case .futureDate:
            return L("不能记录未来的支出。请到「周期账」安排。",
                     "Future spending can’t be logged here. Plan it in Recurring.",
                     lang)
        case .unsupportedDate:
            return L("请在记账表单中选择这个日期。", "Choose this date in the entry form.", lang)
        case .multipleAmounts:
            return L("确认这一笔要记的金额后，请连同币种重新输入。",
                     "Confirm the amount for this entry, then enter it with its currency.",
                     lang)
        case .refund:
            return L("请在记账表单中选择「退款」。",
                     "Select “Refund” in the entry form.",
                     lang)
        case .recurringEntry:
            return L("重复的账请到「周期账」添加。",
                     "Add recurring items in Recurring.",
                     lang)
        case .income:
            // ⭐ 2026-09-06（碑在 `LedgerSentenceRefusal.income`）：一次性收入没有地方记 ⇒ 只说限制，⛔ 不指
            //   一条不存在的路；10-13（B098）去掉「暂 / yet」。措辞与 `SmartSettingsView.logRefusalText` 逐字同一句。
            return L("不支持记录收入。",
                     "Income entries aren’t supported.",
                     lang)
        }
    }
}
