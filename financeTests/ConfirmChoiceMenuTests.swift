//
//  ConfirmChoiceMenuTests.swift
//  financeTests
//
//  「用户在确认列表上点的那一行，到底被当成了什么动作」—— 这条映射的回归测试。
//
//  为什么它值得单独一个文件：2026-08-11 有一次真实事故报告说「点了『改为 ×××』，
//  它却直接保存了」。取证把「按标题比较导致错位」这条**证伪**了（`IntentChoiceOption`
//  的身份只有 `(title, style)`，同标题必等、异标题必不等，macOS 26.5 与 iOS 26.5 运行时
//  逐条相同），真凶是另一条：那次运行里对话上**根本没有「改为 ×××」这一行** ——
//  金额被标可疑（上标便士还原档），可候选表按 `formatAmount` 去重之后只剩「当前值」
//  一条，出题闸门把它滤掉 → 一个可点的修正项都摆不出来，而对话首行还在警告这个金额。
//  **警告与可选动作互相矛盾，用户只能点「仍然保存」。**
//
//  这个文件钉四件事：
//    ① 那个死胡同必须有出路（上标还原档的**反向候选**），且保存不再排第一行；
//    ② 「点第 k 行 = 执行第 k 行的动作」—— 用真的 `DraftEditStore` 跑一遍判定链；
//    ③ 「没认出来」必须与「用户取消」分成两条路（旧代码是 fall-through，
//       把不知道伪装成一句斩钉截铁的假话，而诊断面板正是我们让用户去看的地方）；
//    ④ Tier 0 那条「2 次点击存完」的路**逐字节不变**。
//
//  ⛔⛔ **这一套只覆盖「选项 → 动作」的映射，不覆盖交接是否真的送达。**
//     2026-08-11 的事故里，本文件那条 `.editInApp → .handedOff`（`:179` / `:404`）
//     和 `DraftAuditTests:837-847` 的「已交接的会话不许被关掉」**两条都是绿的，
//     而『在 App 里改』这个功能 100% 不可用** —— 用户点完，快捷指令报成功，
//     进 App 一个字都没有。三个真凶各自活在这一层够不到的地方：
//       A 返回类型漏声明 `OpensIntent` → 只活在编译产物元数据里
//         （挡它的是 `scripts/check-appintents-metadata.py`）
//       B `OpenURLIntent` 不放行自订 scheme → 只活在系统 LinkServices 里（挡它的是 E2E）
//       C sheet 内容拿不到 `SheetGate` 环境 → 一进就崩
//         （挡它的是 `financeUITests/DeepLinkSmokeTests`）
//       另加「交接槽本身」那一层：`financeTests/DraftHandoffTests`。
//     绿灯范围写在这里，是因为下一个人**还会**被这两条绿灯骗一次。
//
//  ⚠️ 纯 Foundation + AppIntents 的值类型，不碰 SwiftData / FoundationModels / Vision。
//  ⚠️ `DraftEditStore` 同时最多留 3 份会话（超了挤掉最老的）——
//     这些测试一律「开一份、用完就关」，别在一个数组字面量里一次开四份。
//

import Testing
import Foundation
import AppIntents
@testable import finance

// MARK: - 语料

private enum MenuFixtures {

    /// 取证里那一次运行的**真实形态**（版式 A：单件、页面上每一处价格都是同一个数）。
    ///
    /// 电商页把便士印成上标 `£16⁰⁶`，Vision 全部读成 `£1606`；
    /// `normalizeSuperscriptPrices` 把它们**全部**还原成同一个 16.06 →
    /// `amountCandidates` 按 `formatAmount` 去重 → 候选表只剩当前值 → `amountStuck` → Tier 2。
    static let amazonSuperscriptRaw = """
    Amazon.co.uk
    Item subtotal\t£1606
    Order total\t£1606
    """

    /// 香港明星海鮮酒家：AI 抓了一道菜的 168.00，「總計」那行是 711.5。
    /// 这是「修正项**真的摆得出来**」那一档，用来钉「点第 k 行 = 第 k 行的动作」。
    static let hongKong = """
    明星海鮮酒家（北角）\tTel: 2570 1234
    清蒸魚\t168.00
    白灼蝦\t88.00
    合共\t647.0
    服務費\t64.5
    總計\t711.5
    """

    /// 全诱饵页：AI 报的 77.02 在原文里根本不存在 → `.amountNotGrounded`（涂红那一档）。
    static let allDecoy = """
    SUPERFOOD PLAZA
    Change\t2.98
    Cash\t10.00
    """

    /// 取证那一笔：GBP 16.06 / Amazon.co.uk / Shopping / 规则与 AI 一致 / 页面无日期。
    /// 参数逐条照抄面包屑（`appleCurrencyVotes: ["GBP"]`、`historyCurrency: "GBP"`、
    /// `aiDateRaw: "none"`、`ruleSuggestion: "Shopping"`）。
    @MainActor
    static func amazon() -> String {
        let (text, _) = DraftAudit.normalizeSuperscriptPrices(amazonSuperscriptRaw)
        let draft = TransactionDraft(amount: 16.06, currency: "GBP",
                                     merchant: "Amazon.co.uk", categoryName: "Shopping")
        let audit = DraftAudit.audit(draft: draft, ocrText: text,
                                     knownCategories: ["Shopping"],
                                     ruleSuggestion: "Shopping", aiCategory: "Shopping",
                                     aiDateRaw: "none", superscriptRestored: true,
                                     homeCurrency: "GBP", appleCurrencyVotes: ["GBP"],
                                     aiCurrency: "GBP", historyCurrency: "GBP")
        return DraftEditStore.shared.open(draft: draft, audit: audit)
    }

    /// 那一页的反向候选（「不，它真的是 £1606」）。来自**还原之前**的原文 —— audit 没见过。
    @MainActor
    static func amazonReverse() -> [DraftCandidate] {
        SmartLedgerImageIntent.unrestoredPenceCandidates(amount: 16.06,
                                                         rawOCRText: amazonSuperscriptRaw)
    }

    @MainActor
    static func hongKongSession() -> String {
        let draft = TransactionDraft(amount: 168.0, currency: "HKD",
                                     merchant: "明星海鮮酒家", categoryName: "餐饮")
        let audit = DraftAudit.audit(draft: draft, ocrText: hongKong,
                                     knownCategories: ["餐饮"], ruleSuggestion: "餐饮",
                                     aiCategory: "餐饮", aiDateRaw: "none", homeCurrency: "HKD")
        return DraftEditStore.shared.open(draft: draft, audit: audit)
    }

    /// Tier 0：一格疑点都没有。全绿草稿 = 「2 次点击存完」的那条路。
    @MainActor
    static func tierZeroSession() -> String {
        let text = """
        Tesco Express
        Total\t£4.50
        """
        let draft = TransactionDraft(amount: 4.50, currency: "GBP",
                                     merchant: "Tesco Express", categoryName: "日用")
        let audit = DraftAudit.audit(draft: draft, ocrText: text,
                                     knownCategories: ["日用"], ruleSuggestion: "日用",
                                     aiCategory: "日用", aiDateRaw: "none",
                                     homeCurrency: "GBP", appleCurrencyVotes: ["GBP"],
                                     aiCurrency: "GBP")
        return DraftEditStore.shared.open(draft: draft, audit: audit)
    }

    @MainActor
    static func ungroundedSession() -> String {
        let draft = TransactionDraft(amount: 77.02, currency: "EUR",
                                     merchant: "PLAZA", categoryName: "餐饮")
        let audit = DraftAudit.audit(draft: draft, ocrText: allDecoy,
                                     knownCategories: ["餐饮"], ruleSuggestion: "餐饮",
                                     aiCategory: "餐饮", aiDateRaw: "none", homeCurrency: "GBP")
        return DraftEditStore.shared.open(draft: draft, audit: audit)
    }

    /// 今天所有会出现的菜单形态。**返回工厂**而不是已开好的会话 ——
    /// store 只留 3 份，一次开五份会把前面的挤掉（然后 `session(token)!` 当场崩）。
    @MainActor
    static func allShapes() -> [(name: String, open: @MainActor () -> String, extra: [DraftCandidate])] {
        [("死胡同（无反向候选）", amazon, []),
         ("死胡同 + 反向候选", amazon, amazonReverse()),
         ("A2 更像总额的更大值", hongKongSession, []),
         ("涂红档：原文里找不到这个数", ungroundedSession, []),
         ("Tier 0 全绿", tierZeroSession, [])]
    }
}

// MARK: - 复刻 perform() 里那段循环

/// 一次确认过程最终走到了哪儿。
private enum LoopOutcome: Equatable {
    case saved
    case handedOff
    case cancelled
    /// 「没认出你选的是哪一项」—— ⛔ 必须与 `.cancelled` 分开，这正是旧代码合并掉的那条。
    case unrecognised
    case expired
}

/// 把 `SmartLedgerImageIntent.perform()` 里 `.list` 那段循环的**判定链**复刻一份
/// （去掉 `requestChoice` 与 SwiftData）。「用户点了哪一行」由 `pick` 给出。
///
/// ⚠️ 能这么复刻，正是因为「构建选项 + 解读选择」已经收敛进 `ConfirmChoiceMenu`：
/// driver 只负责喂选择、读动作，判定链本身一行都不重写。
@MainActor
private func runConfirmLoop(token: String,
                            extraAmountFixes: [DraftCandidate] = [],
                            maxRounds: Int = 4,
                            pick: (ConfirmChoiceMenu, Int) -> IntentChoiceOption)
    -> (outcome: LoopOutcome, trail: [String], rounds: Int) {

    var rounds = 0
    var trail: [String] = []
    var excluded: Set<ConfirmAction> = []

    while true {
        rounds += 1
        guard let s = DraftEditStore.shared.session(token) else {
            return (.expired, trail, rounds)
        }
        let menu = ConfirmChoiceMenu.build(s, round: rounds, maxRounds: maxRounds,
                                           extraAmountFixes: extraAmountFixes,
                                           excluded: excluded)
        let action = menu.action(for: pick(menu, rounds))
        trail.append(ConfirmChoiceMenu.describe(action))

        switch action {
        case .save:      return (.saved, trail, rounds)
        case .editInApp: return (.handedOff, trail, rounds)
        case .cancel:    return (.cancelled, trail, rounds)
        case nil:        return (.unrecognised, trail, rounds)
        case .applyCandidate(let field, let value):
            excluded.insert(.applyCandidate(field: field, value: value))
            _ = DraftEditStore.shared.apply(token, field: field, rawValue: value)
            // 防呆：真打转的话别把测试跑成死循环，让断言去报告轮数。
            if rounds > 12 { return (.expired, trail, rounds) }
            continue
        }
    }
}

private extension ConfirmChoiceMenu {
    func row(_ action: ConfirmAction) -> IntentChoiceOption {
        rows.first { $0.action == action }!.option
    }
}

// MARK: - ① 取证那一次：死胡同必须有出路

@Suite("确认列表：取证那次运行的死胡同")
@MainActor
struct ConfirmMenuDeadEndTests {

    @Test("前提复现：Tier 2 + 上标还原 + 候选表只剩当前值 → 一格都问不出来")
    func forensicPreconditionsStillHold() {
        let token = MenuFixtures.amazon()
        defer { DraftEditStore.shared.close(token) }
        let s = DraftEditStore.shared.session(token)!

        #expect(s.audit.tier == .two, "面包屑记的就是「分层=two」")
        #expect(s.audit.suspicion(.amount)?.kind == .amountRestored, "前提：这一页真的触发了上标还原")
        #expect(s.audit.candidates(.amount).map(\.value) == ["16.06"],
                "整页每一处价格都还原成同一个数 → 去重后只剩当前值")
        #expect(SmartLedgerImageIntent.fieldToOffer(s) == nil, "没有反向候选时一格都问不出来")
        // 反向候选是这次修复的根因入口：它来自**还原之前**的原文，audit 从来没见过。
        #expect(MenuFixtures.amazonReverse().map(\.value) == ["1606.00"])
    }

    @Test("没有反向候选时：一个修正项都摆不出来，但『在 App 里改』必须排在保存前面")
    func deadEndPutsEditBeforeSave() {
        let token = MenuFixtures.amazon()
        defer { DraftEditStore.shared.close(token) }
        let s = DraftEditStore.shared.session(token)!

        let menu = ConfirmChoiceMenu.build(s, round: 1, maxRounds: 4, lang: "en")
        #expect(menu.fixRows.isEmpty)
        #expect(menu.isDeadEnd, "金额亮着灯，却一个就地修正项都摆不出来")
        // 事故那一屏：唯一的非取消可点项是「保存」，而且排第一。现在保存不许排第一。
        #expect(menu.rows.map(\.action) == [.editInApp, .save, .cancel])
        // ⚠️ 颜色仍然只留给 `.amountNotGrounded` —— 顺序与颜色是两个独立的杠杆。
        let save = menu.row(.save)
        #expect(save.style != .destructive)
        // ⭐ 2026-08-17：那句「便士是还原出来的」不再挂在按钮的括号里（六种语言里五种半
        //   放不下，见 `ConfirmChoiceMenu.optionWidthBudget`），按钮只剩「仍然保存 …」。
        #expect(String(localized: save.title) == "Save \(MoneyFormatter.string(16.06, code: "GBP")) anyway")
        // 但警告一个字都不许少：这一屏的对话首行本来就在说金额，所以不必再补一行。
        #expect(menu.amountNote == nil, "首行说的就是金额那条，补一行等于说两遍")
        let dialog = SmartLedgerImageIntent.dialogPrefix(s, roundsExhausted: false,
                                                         amountNote: menu.amountNote, lang: "en")
        #expect(dialog?.contains("reconstructed") == true, "警告必须还在这一屏上")
    }

    @Test("有反向候选时：首行就是「金额改为 1606.00」，点它 = 改金额，不是保存")
    func reverseCandidateIsTheWayOut() {
        let token = MenuFixtures.amazon()
        defer { DraftEditStore.shared.close(token) }
        let reverse = MenuFixtures.amazonReverse()
        let s = DraftEditStore.shared.session(token)!

        let menu = ConfirmChoiceMenu.build(s, round: 1, maxRounds: 4,
                                           extraAmountFixes: reverse, lang: "en")
        #expect(!menu.isDeadEnd)
        #expect(menu.offeredField == .amount)
        #expect(menu.rows.map(\.action) == [.applyCandidate(field: .amount, value: "1606.00"),
                                            .save, .editInApp, .cancel])
        let first = menu.rows[0]
        // ⭐ 2026-08-17：带证据从句的整句实测 526.2pt，而一行只放得下 ≈347pt（预算 330）——
        //   系统会从**中间**截一刀，把「1606.00」这个值本身吃掉。所以证据从句退场，
        //   值留在标题里（「为什么」由对话首行的 ⚠️ 那句负责）。
        #expect(String(localized: first.option.title) == "Change amount to 1606.00")
        #expect(ConfirmChoiceMenu.estimatedWidth(String(localized: first.option.title))
                    <= ConfirmChoiceMenu.optionWidthBudget)
        // 事故的核心断言：**点第 1 行拿到的是第 1 行的动作**，不是 `.save`。
        #expect(menu.action(for: first.option) == .applyCandidate(field: .amount, value: "1606.00"))
        #expect(menu.action(for: first.option) != .save)

        // 端到端：点第 1 行 → 金额真的变成 1606.00 → 第 2 轮点保存。
        let result = runConfirmLoop(token: token, extraAmountFixes: reverse) { menu, round in
            round == 1 ? menu.rows[0].option : menu.row(.save)
        }
        #expect(result.outcome == .saved)
        #expect(result.trail == ["改金额", "保存"])
        let after = DraftEditStore.shared.session(token)!
        #expect(after.draft.amount == 1606.00)
        #expect(after.touched.contains(.amount))
    }

    @Test("反向候选的判据是接地不是算术：° 分支（上标铁证）不给凭空的 100 倍候选")
    func reverseCandidateNeedsTheRawDigitsOnThePage() {
        // ° 形态：`€50°0` → 50.00。原文里没有 `€5000`，所以不该给候选。
        let degRaw = "Amazon\nOrder total\t€50°0"
        let (degText, degRestored) = DraftAudit.normalizeSuperscriptPrices(degRaw)
        #expect(degRestored && degText.contains("€50.00"))
        #expect(SmartLedgerImageIntent.unrestoredPenceCandidates(amount: 50.00,
                                                                rawOCRText: degRaw).isEmpty)
        // 整数位还原分支：原文里真的印着 `£4228` → 给。
        #expect(SmartLedgerImageIntent.unrestoredPenceCandidates(
            amount: 42.28, rawOCRText: "Tesco\nOrder Total\t£4228").map(\.value) == ["4228.00"])
        // 数字挨着别的数字不算命中（`£14228` 里的 4228 前面还有个 1）。
        #expect(SmartLedgerImageIntent.unrestoredPenceCandidates(
            amount: 42.28, rawOCRText: "Total\t£14228").isEmpty)
        // 裸数字（没有货币符号）从来不走上标还原，也就没有反向可言。
        #expect(SmartLedgerImageIntent.unrestoredPenceCandidates(
            amount: 42.28, rawOCRText: "Total\t4228").isEmpty)
        // 1~2 位便士凑不出 3 位整数串：与 `normalizeSuperscriptPrices` 同一道闸门。
        #expect(SmartLedgerImageIntent.unrestoredPenceCandidates(
            amount: 0.42, rawOCRText: "Total\t£42").isEmpty)
    }
}

// MARK: - ② 点第 k 行 = 第 k 行的动作

@Suite("确认列表：行序 ↔ 动作的往返")
@MainActor
struct ConfirmMenuRoundTripTests {

    @Test("每一行都能被查回它自己的动作（中英各一遍，五种菜单形态）")
    func everyRowMapsBackToItself() {
        for lang in ["zh-Hans", "en"] {
            for shape in MenuFixtures.allShapes() {
                let token = shape.open()
                defer { DraftEditStore.shared.close(token) }
                let s = DraftEditStore.shared.session(token)!
                let menu = ConfirmChoiceMenu.build(s, round: 1, maxRounds: 4,
                                                   extraAmountFixes: shape.extra, lang: lang)
                #expect(!menu.rows.isEmpty)
                for k in menu.rows.indices {
                    #expect(menu.action(for: menu.rows[k].option) == menu.rows[k].action,
                            "\(lang) / \(shape.name) 第 \(k) 行")
                }
            }
        }
    }

    @Test("跨进程重建之后仍然对得上（Apple 哪天改 == 的实现，这条会先响）")
    func rebuiltOptionsStillMapCorrectly() {
        for shape in MenuFixtures.allShapes() {
            let token = shape.open()
            defer { DraftEditStore.shared.close(token) }
            let s = DraftEditStore.shared.session(token)!
            let menu = ConfirmChoiceMenu.build(s, round: 1, maxRounds: 4,
                                               extraAmountFixes: shape.extra, lang: "en")
            for k in menu.rows.indices where menu.rows[k].action != .cancel {
                // 模拟 XPC 那一跳：标题被拆成字符串再拼回来。
                let rebuilt = IntentChoiceOption(
                    title: LocalizedStringResource(
                        stringLiteral: String(localized: menu.rows[k].option.title)),
                    style: menu.rows[k].option.style)
                #expect(menu.action(for: rebuilt) == menu.rows[k].action, "\(shape.name) 第 \(k) 行")
            }
        }
    }

    /// ⚠️ 这条是上一条测试**当场挖出来的现场事实**，不是设计假设：
    /// `IntentChoiceOption.cancel` 的标题是**系统**给的 `LocalizedStringResource`
    /// （系统 bundle / table），把它拆成字符串再拼回去就**不再 `==` 原值**。
    /// 我们自己拼的那几行全都往返无损，唯独取消这一行不行 —— 所以它额外认 `style`。
    @Test("取消那一行的身份是系统给的：字符串重建对不上，但 style 必须认得出来")
    func theCancelRowIsIdentifiedByItsStyle() {
        let token = MenuFixtures.hongKongSession()
        defer { DraftEditStore.shared.close(token) }
        let s = DraftEditStore.shared.session(token)!
        let menu = ConfirmChoiceMenu.build(s, round: 1, maxRounds: 4, lang: "en")

        let systemCancel = menu.rows.last!.option
        #expect(menu.rows.last!.action == .cancel)
        let rebuilt = IntentChoiceOption(
            title: LocalizedStringResource(stringLiteral: String(localized: systemCancel.title)),
            style: systemCancel.style)
        #expect(rebuilt != systemCancel, "现场事实：系统标题重建之后不再相等")
        // 但它仍然必须被认成「取消」，而不是掉进「没认出来」。
        #expect(menu.action(for: rebuilt) == .cancel)
        #expect(menu.action(for: .cancel) == .cancel)
        // ⛔ 而且这一支只认 `.cancel` style —— 不是「认不出来就当取消」。
        let foreignDefault = IntentChoiceOption(title: LocalizedStringResource(stringLiteral: "???"))
        #expect(foreignDefault.style != .cancel)
        #expect(menu.action(for: foreignDefault) == nil)
    }

    @Test("标题两两不同 —— 拿 == 当键是安全的这件事必须被钉住，不能靠假设")
    func titlesAreInjective() {
        for lang in ["zh-Hans", "en"] {
            for shape in MenuFixtures.allShapes() {
                let token = shape.open()
                defer { DraftEditStore.shared.close(token) }
                let s = DraftEditStore.shared.session(token)!
                let menu = ConfirmChoiceMenu.build(s, round: 1, maxRounds: 4,
                                                   extraAmountFixes: shape.extra, lang: lang)
                let titles = menu.rows.map { String(localized: $0.option.title) }
                #expect(Set(titles).count == titles.count, "\(lang) / \(shape.name)：\(titles)")
            }
        }
    }

    /// ⭐ 这条是「一行放不下」那类缺陷的**会变红的读者**（2026-08-17 真机报的 #3）。
    ///
    /// 现场事实（实测，不是估的）：快捷指令把每个选项画成一颗通栏单行 pill，
    /// 可用文字宽 ≈347pt，**而且是从句子中间截断** —— 也就是说超长的那一行不是
    /// 「尾巴看不见」，是「改成什么」那个值被整个吃掉，选项当场失去身份。
    /// 所以判据只能是「每一行都必须放得进预算」，而不是「首要信息前置」。
    ///
    /// ⛔ 六种语言全要跑：中文那一档最短（196–266pt），只测中英会漏掉
    /// fr/pt「Changer Commerçant en …」「Mudar Comerciante para …」那圈 219–222pt 的壳。
    @Test("每一行选项都放得进系统对话框的一行（六语言 × 全部菜单形态）")
    func everyOptionFitsOneLine() {
        for lang in ["zh-Hans", "en", "fr", "de", "es", "pt"] {
            for shape in MenuFixtures.allShapes() {
                let token = shape.open()
                defer { DraftEditStore.shared.close(token) }
                let s = DraftEditStore.shared.session(token)!
                for round in 1...2 {
                    let menu = ConfirmChoiceMenu.build(s, round: round, maxRounds: 4,
                                                       extraAmountFixes: shape.extra, lang: lang)
                    for row in menu.rows where row.action != .cancel {
                        // ⛔ 取消那一行的标题是系统给的，不归我们管。
                        let title = String(localized: row.option.title)
                        let w = ConfirmChoiceMenu.estimatedWidth(title)
                        #expect(w <= ConfirmChoiceMenu.optionWidthBudget,
                                "\(lang) / \(shape.name) / 第 \(round) 轮：\(Int(w))pt「\(title)」")
                    }
                }
            }
        }
    }

    /// 上面那条走的是今天真的摆得出来的五种形态；这一条走**无界输入**：
    /// 商户候选最长 40 字（`DraftAudit.merchantCandidates` 的闸门）、分类名是用户自己起的。
    /// 这两格才是把一行撑爆的真凶（fr「Changer Commerçant en …」那圈壳就占 221.7pt）。
    @Test("无界输入也放得下：40 字商户 / 长分类名 × 六语言 × 五格")
    func unboundedValuesAreCutToFit() {
        let monsters = [
            "MEISTER SEAFOOD RESTAURANT NORTH POINT 42",   // 40 字，实测最长的商户候选
            "日用百货与家居清洁用品以及厨房杂货",              // 全角，用户自己起的分类名
            "1234567.89",
        ]
        for lang in ["zh-Hans", "en", "fr", "de", "es", "pt"] {
            for field in DraftField.allCases {
                for value in monsters {
                    let title = ConfirmChoiceMenu.fittedCandidateTitle(
                        field: field, display: value,
                        evidence: L("（原文）", " (from text)", lang), lang: lang)
                    let w = ConfirmChoiceMenu.estimatedWidth(title)
                    #expect(w <= ConfirmChoiceMenu.optionWidthBudget,
                            "\(lang) / \(field.rawValue)：\(Int(w))pt「\(title)」")
                    // 裁的是**值的尾巴**，不是整句：开头那段（识别得出是哪家店）必须还在。
                    #expect(title.contains(String(value.prefix(4))),
                            "\(lang) / \(field.rawValue)：值的开头被裁掉了「\(title)」")
                }
            }
        }
    }

    /// 估宽尺本身的钉子：桶宽（大写 12.3 / 小写 9.9 / 空格 4.6 / 标点 9.3 / 全角 17.6）
    /// 是拿 CoreText 在 SF Pro 19pt medium 下逐字符量出来的均值 —— 改动它等于改动预算，
    /// 所以留三个实拍串在这里，数一变就红。
    ///
    /// 三个数来自 `dlg-ruler-large.png` 的像素墨迹：Cancel 56.7pt、Edit in the app… 138.3pt、
    /// Save EUR 62.40 anyway 211.3pt（估宽器分别给 56.7 / 144.3 / 210.6，误差 ≤6pt）。
    @Test("估宽尺对得上实拍：三条真串误差 ≤7pt")
    func widthEstimatorMatchesTheScreenshots() {
        let measured: [(String, Double)] = [
            ("Cancel", 56.67),
            ("Edit in the app…", 138.33),
            ("Save EUR 62.40 anyway", 211.33),
        ]
        for (text, real) in measured {
            let guess = ConfirmChoiceMenu.estimatedWidth(text)
            #expect(abs(guess - real) <= 7.0, "「\(text)」估 \(guess)pt / 实拍 \(real)pt")
        }
        // 预算必须**小于**实测可用宽（347pt），留给估宽尺的误差带。
        #expect(ConfirmChoiceMenu.optionWidthBudget < 347)
    }

    @Test("认不出来的选项返回 nil —— ⛔ 不许掉进「用户取消」")
    func foreignOptionIsNotCancel() {
        let token = MenuFixtures.hongKongSession()
        defer { DraftEditStore.shared.close(token) }
        let s = DraftEditStore.shared.session(token)!
        let menu = ConfirmChoiceMenu.build(s, round: 1, maxRounds: 4, lang: "en")

        let foreign = IntentChoiceOption(title: LocalizedStringResource(stringLiteral: "こんにちは"))
        #expect(menu.action(for: foreign) == nil)
        #expect(ConfirmChoiceMenu.describe(nil) == "认不出来的选项")

        // 而 intent 那一支必须走**另一条**收场路径：不是「用户取消」。
        let result = runConfirmLoop(token: token) { _, _ in foreign }
        #expect(result.outcome == .unrecognised)
        #expect(result.outcome != .cancelled)
    }

    @Test("四条分支各走一遍：保存 / 在 App 里改 / 取消 / 继续追问")
    func allFourBranchesDoWhatTheySay() {
        // 保存
        let t1 = MenuFixtures.hongKongSession()
        let r1 = runConfirmLoop(token: t1) { m, _ in m.row(.save) }
        #expect(r1.outcome == .saved)
        #expect(r1.trail == ["保存"])
        #expect(DraftEditStore.shared.session(t1)!.touched.isEmpty, "只按保存 = 一格都没改")
        DraftEditStore.shared.close(t1)

        // 在 App 里改
        let t2 = MenuFixtures.hongKongSession()
        let r2 = runConfirmLoop(token: t2) { m, _ in m.row(.editInApp) }
        #expect(r2.outcome == .handedOff)
        #expect(r2.trail == ["在 App 里改"])
        DraftEditStore.shared.close(t2)

        // 取消
        let t3 = MenuFixtures.hongKongSession()
        let r3 = runConfirmLoop(token: t3) { m, _ in m.row(.cancel) }
        #expect(r3.outcome == .cancelled)
        #expect(r3.trail == ["取消"])
        DraftEditStore.shared.close(t3)

        // 继续追问：点候选 → 再问一轮 → 保存。金额必须真的改成 711.50。
        let t4 = MenuFixtures.hongKongSession()
        let r4 = runConfirmLoop(token: t4) { m, round in
            round == 1 ? m.rows[0].option : m.row(.save)
        }
        #expect(r4.outcome == .saved)
        #expect(r4.rounds == 2, "点了候选就得再问一轮")
        #expect(r4.trail == ["改金额", "保存"])
        let s4 = DraftEditStore.shared.session(t4)!
        #expect(s4.draft.amount == 711.50)
        #expect(s4.touched == [.amount])
        DraftEditStore.shared.close(t4)
    }

    @Test("香港那一屏：第 1 行确实是「金额改为 711.50（總計）」，保存不许排第一")
    func hongKongFirstRowIsTheTotalFix() {
        let token = MenuFixtures.hongKongSession()
        defer { DraftEditStore.shared.close(token) }
        let s = DraftEditStore.shared.session(token)!
        let menu = ConfirmChoiceMenu.build(s, round: 1, maxRounds: 4, lang: "zh-Hans")

        #expect(menu.offeredField == .amount)
        #expect(menu.rows[0].action == .applyCandidate(field: .amount, value: "711.50"))
        #expect(String(localized: menu.rows[0].option.title) == "金额改为 711.50（總計）")
        #expect(menu.rows[0].action != .save)
    }
}

// MARK: - ③ 顺序即语义

@Suite("确认列表：顺序与颜色")
@MainActor
struct ConfirmMenuOrderTests {

    @Test("Tier 0 顺序不变：保存第一、在 App 里改第二、取消最后，共 3 行")
    func tierZeroKeepsTheTwoTapPromise() {
        let token = MenuFixtures.tierZeroSession()
        defer { DraftEditStore.shared.close(token) }
        let s = DraftEditStore.shared.session(token)!
        #expect(s.audit.tier == .zero, "前提：这必须是一份全绿草稿")

        for lang in ["zh-Hans", "en"] {
            let menu = ConfirmChoiceMenu.build(s, round: 1, maxRounds: 4, lang: lang)
            #expect(menu.offeredField == nil)
            #expect(!menu.isDeadEnd)
            #expect(menu.rows.map(\.action) == [.save, .editInApp, .cancel])
            #expect(menu.rows[0].option.style != .destructive)
            // 措辞也不许变：Tier 0 是「保存 …」，不是「仍然保存 …」。
            let amount = MoneyFormatter.string(4.5, code: "GBP")
            #expect(String(localized: menu.rows[0].option.title)
                        == L("保存 \(amount)", "Save \(amount)", lang))
            #expect(menu.action(for: menu.rows[0].option) == .save)
        }
    }

    @Test("涂红只留给「原文里找不到这个数」那一档，且它把在 App 里改顶到保存前")
    func destructiveIsReservedForUngroundedAmounts() {
        let token = MenuFixtures.ungroundedSession()
        defer { DraftEditStore.shared.close(token) }
        let s = DraftEditStore.shared.session(token)!
        #expect(s.audit.suspicion(.amount)?.kind == .amountNotGrounded)

        let menu = ConfirmChoiceMenu.build(s, round: 1, maxRounds: 4, lang: "en")
        #expect(menu.rows.map(\.action) == [.editInApp, .save, .cancel])
        #expect(menu.row(.save).style == .destructive)
    }

    @Test("`.cancel` 永远是最后一行，且永远只有一行")
    func cancelIsAlwaysLast() {
        for shape in MenuFixtures.allShapes() {
            let token = shape.open()
            defer { DraftEditStore.shared.close(token) }
            let s = DraftEditStore.shared.session(token)!
            let menu = ConfirmChoiceMenu.build(s, round: 1, maxRounds: 4,
                                               extraAmountFixes: shape.extra, lang: "en")
            #expect(menu.rows.last?.action == .cancel, "\(shape.name)")
            #expect(menu.rows.filter { $0.action == .cancel }.count == 1, "\(shape.name)")
        }
    }

    @Test("万一将来真出现标题碰撞，赢的绝不能是「写一笔账」")
    func aTitleCollisionMustNeverResolveToSave() {
        // 人为造一次碰撞：保存行与修正行同名。今天的模板不可能撞名（单射性有测试钉着），
        // 这条是给未来改模板的人留的哨兵 —— 少记一笔可以补记，记错数额要翻小票。
        let same = IntentChoiceOption(title: LocalizedStringResource(stringLiteral: "collide"))
        let menu = ConfirmChoiceMenu(
            rows: [.init(option: same, action: .save),
                   .init(option: same, action: .applyCandidate(field: .amount, value: "9.99")),
                   .init(option: .cancel, action: .cancel)],
            offeredField: .amount, isDeadEnd: false, roundsExhausted: false, amountNote: nil)
        #expect(menu.action(for: same) == .applyCandidate(field: .amount, value: "9.99"))
    }
}

// MARK: - ④ 追问的两条闸门

@Suite("确认列表：追问不许无限、也不许无声消失")
@MainActor
struct ConfirmMenuRoundLimitTests {

    @Test("apply 写不进去的候选不再摆第二次 —— 否则同一格被重问到修正项全部消失")
    func aCandidateThatCannotBeAppliedIsNeverOfferedTwice() {
        let token = MenuFixtures.hongKongSession()
        defer { DraftEditStore.shared.close(token) }
        let s = DraftEditStore.shared.session(token)!

        let fix = ConfirmAction.applyCandidate(field: .amount, value: "711.50")
        #expect(ConfirmChoiceMenu.build(s, round: 1, maxRounds: 4, lang: "en")
                    .rows.map(\.action).contains(fix))
        // 剔除之后这一行必须消失。
        #expect(!ConfirmChoiceMenu.build(s, round: 1, maxRounds: 4, excluded: [fix], lang: "en")
                    .rows.map(\.action).contains(fix))

        // 闸门（`fieldToOffer`）与循环必须共用同一口径：金额那格的候选被剔光之后，
        // 出题权不许还留在金额上 —— 漂移的后果就是「闸门说有候选、循环一个都摆不出来」。
        let all = Set(s.audit.candidates(.amount)
            .map { ConfirmAction.applyCandidate(field: .amount, value: $0.value) })
        #expect(SmartLedgerImageIntent.fieldToOffer(s, excluded: all) != .amount)
        #expect(ConfirmChoiceMenu.build(s, round: 1, maxRounds: 4, excluded: all, lang: "en")
                    .fixRows.isEmpty)
    }

    @Test("用户一直点候选也会收敛：修正项摆完就没了，循环有终点")
    func offeringCandidatesTerminates() {
        let token = MenuFixtures.hongKongSession()
        defer { DraftEditStore.shared.close(token) }
        // 「永远点第一行」——只要还有修正项就点它，没有了就点保存。
        let result = runConfirmLoop(token: token, maxRounds: 4) { m, _ in
            m.fixRows.first?.option ?? m.row(.save)
        }
        #expect(result.outcome == .saved)
        #expect(result.rounds <= 5, "不许打转：实际走了 \(result.rounds) 轮 —— \(result.trail)")
    }

    @Test("撞上追问上限时必须说一句，不能让修正项无声消失")
    func exhaustedRoundsSaySomething() {
        let token = MenuFixtures.hongKongSession()
        defer { DraftEditStore.shared.close(token) }
        let s = DraftEditStore.shared.session(token)!

        let live = ConfirmChoiceMenu.build(s, round: 1, maxRounds: 4, lang: "en")
        #expect(!live.roundsExhausted)
        #expect(!live.fixRows.isEmpty)

        let capped = ConfirmChoiceMenu.build(s, round: 5, maxRounds: 4, lang: "en")
        #expect(capped.fixRows.isEmpty, "撞顶之后不再出题")
        #expect(capped.roundsExhausted, "而且必须自报「是撞顶了」，不是「没得改了」")

        let en = SmartLedgerImageIntent.dialogPrefix(s, roundsExhausted: true, lang: "en")
        #expect(en?.contains("make any further changes in the app") == true)
        let zh = SmartLedgerImageIntent.dialogPrefix(s, roundsExhausted: true, lang: "zh-Hans")
        #expect(zh?.contains("剩下的请在 App 里改") == true)
        // 没撞顶时那句话不许出现；而原来那句疑点警告一个字都不许少。
        let normal = SmartLedgerImageIntent.dialogPrefix(s, roundsExhausted: false, lang: "zh-Hans")
        #expect(normal?.contains("剩下的请在 App 里改") != true)
        #expect(normal == SmartLedgerImageIntent.suspicionLine(s, lang: "zh-Hans"))
    }

    @Test("本来就没得问的，不算「撞顶」—— 那句话不该出现在 Tier 0 上")
    func tierZeroNeverReportsExhaustion() {
        let token = MenuFixtures.tierZeroSession()
        defer { DraftEditStore.shared.close(token) }
        let s = DraftEditStore.shared.session(token)!
        #expect(!ConfirmChoiceMenu.build(s, round: 9, maxRounds: 4, lang: "en").roundsExhausted)
        // Tier 0 的首行本来就是那句朴素的「识别结果:」—— 别给它凭空加一句。
        #expect(SmartLedgerImageIntent.dialogPrefix(s, roundsExhausted: false, lang: "en")
                    == "Scanned result:")
    }
}
