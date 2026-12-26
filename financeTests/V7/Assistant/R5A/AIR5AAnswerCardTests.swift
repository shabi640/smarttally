//
//  AIR5AAnswerCardTests.swift
//  financeTests · v7 AI 接口批 · 第五轮新稿 R5A：答案卡与钱庄的数（稿图 174 · 187 · 188 · 189 · 190 · 191 · 70；UI-SPEC §3.24；RULINGS H5-116）
//
//  先红后绿：这一份只用改之前就有的接口，在没改的代码（合流头 f88c5ecc）上编得过、跑得出红（红测那一趟见 docs/v7/ai/R5A-NOTES.md）。
//  要新接口才写得出的（卡上「另有…」那一行、小票里的币种小标题、栏下另起的那一行）在 `AIR5ACardPartsTests.swift`。
//  世界：稿图数据集（2026-11-24 周二 09:41）；钱庄的欠条照 W10 跟进的写法在这里加一张欧元 / 日元的（稿图 187 的 Lucas €40、188 的阿明 ¥5,000）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIR5AAnswerCardTests {

    typealias IDs = MockupFixture.IDs

    private enum Missing: Error { case card, row(String) }

    private func answer(_ out: KeeperOutcome) throws -> KeeperAnswer {
        guard let a = out.answer else { throw Missing.row("不是答案：\(out.shape)") }
        return a
    }

    /// 稿图 187 的 Lucas：11.21 借给他 €40（比小李 11.20、公司 11.19 那两张新 —— 照日期混着排时他会插到中间）。
    @discardableResult
    private func lucas(_ context: ModelContext, _ direction: IOURow.Direction = .owedToMe, amount: Double = 40) throws -> UUID {
        let record = try IOUEngine.addIOU(direction, who: "Lucas", amount: amount, currency: "EUR",
                                          date: MockupFixture.date(2026, 11, 21, 12, 0), note: "巴黎那顿饭",
                                          context: context, now: MockupFixture.now)
        return try #require(record.entityIDs.first)
    }

    // MARK: - 187 · 钱庄答案卡上别的币种（第 5 条：掌柜那一句说币种的名字；第 2、4 条：行分两截、主币种的先印）

    /// 「谁还欠我钱」：句末「另有 Lucas €40.00，不和英镑相加。」—— 说「英镑」，不说代号 GBP（改之前：「不和 GBP 相加」）。
    @Test func whoOwesMeSaysPoundsNotGBP() async throws {
        let w = try KeeperWorld()
        try lucas(w.context)
        let a = try answer(await w.say("谁还欠我钱"))
        #expect(a.text.hasSuffix("本月收回 £24.00。另有 Lucas €40.00，不和英镑相加。"), "\(a.text)")
        #expect(!a.text.contains("GBP"))

        let en = try KeeperWorld(lang: "en")
        try lucas(en.context)
        let b = try answer(await en.say("Who owes me money?"))
        #expect(b.text.hasSuffix("Got back £24.00 this month. Plus Lucas €40.00, kept apart from pounds."), "\(b.text)")
    }

    /// 卡上的行：主币种的四张在前（照旧新的在上），Lucas 那张排在最后（改之前照日期混着排：11.21 的他插在 11.20 小李前面）。
    @Test func whoOwesMeRowsKeepTheMainCurrencyFirst() async throws {
        let w = try KeeperWorld()
        let euro = try lucas(w.context)
        let a = try answer(await w.say("谁还欠我钱"))
        #expect(a.receiptIDs == [IDs.iouMing, IDs.iouZhou, IDs.iouLi, IDs.claimUber, euro], "\(a.receiptIDs)")
    }

    /// 「我欠谁」：同上，说「英镑」；Lucas 那张（€15）排在小王那张（和它的还款）后面。
    @Test func whoDoIOweSaysPoundsAndListsTheEuroLast() async throws {
        let w = try KeeperWorld()
        let euro = try lucas(w.context, .iOwe, amount: 15)
        let a = try answer(await w.say("我欠谁"))
        #expect(a.text == "1 张欠条：小王 £300.00。本月还了 £200.00。另有 Lucas €15.00，不和英镑相加。", "\(a.text)")
        #expect(a.receiptIDs.last == euro, "\(a.receiptIDs)")
        #expect(a.receiptIDs.first == IDs.iouWangRepaid)
    }

    /// 「我还欠谁钱」那张卡（稿图 94，`KeeperIOUOweCard`；`get_bank(show: true, dir: i_owe)` 与规则那条路都摆它）：
    /// 别的币种的欠条也上卡、排在主币种后面（改之前这张卡只列主币种的，€15 那张在卡上哪儿都看不见）。
    @Test func iOweCardListsTheEuroIOUAfterTheMainOnes() throws {
        let w = try KeeperWorld()
        let euro = try lucas(w.context, .iOwe, amount: 15)
        let card = try #require(KeeperIOUOweCard.card(context: w.context, now: MockupFixture.now, lang: "zh-Hans", home: "GBP"))
        #expect(card.receiptIDs == [IDs.iouWangBorrowed, euro], "\(card.receiptIDs)")
        #expect(card.big == "£300")                                   // 大数只算主币种
        #expect(card.text.text.hasPrefix("1 张欠条"))                  // 张数也是
    }

    // MARK: - 187 第 1 条（对所有答案卡都一样）：`show_receipts` 那张

    /// 命中的有英镑也有日元：卡上那一句的张数只数英镑的（「2 张 · 全在这儿」），日元不再接在这一句后面（挪到大数下面单起的一行）；
    /// 行主币种在前（改之前：张数 3、句子里「另有 ¥…」、行照给的先后）。
    @Test func showReceiptsCountsTheMainCurrencyOnly() async throws {
        let w = try B1World()
        let all = B1World.allReceipts(w.context)
        let gbp = all.filter { $0.currencyCode == "GBP" && $0.entryKind == nil && $0.amount > 0 }
        let a = try #require(gbp.first), b = try #require(gbp.dropFirst().first)
        let yen = try #require(all.first { $0.currencyCode == "JPY" && $0.entryKind == nil && $0.amount > 0 })
        w.presenter.source = B1World.fakeSource(rows: { [a, yen, b] })
        _ = try #require(await w.call(.showReceipts, [:]).b1OK)
        guard case .answer(let card)? = w.blocks.last else { throw Missing.card }
        #expect(card.text.text == "2 张 · 全在这儿", "\(card.text.text)")
        #expect(card.big == STMoney.exact(MoneyRounding.displaySum([a.amount, b.amount], times: 1, to: "GBP"), "GBP"))
        #expect(card.receiptIDs == [a.id, b.id, yen.id])
    }

    /// 英文同一张：「2 receipts · all here」。
    @Test func showReceiptsCountsTheMainCurrencyOnlyEnglish() async throws {
        let w = try B1World(lang: "en")
        let all = B1World.allReceipts(w.context)
        let gbp = all.filter { $0.currencyCode == "GBP" && $0.entryKind == nil && $0.amount > 0 }
        let a = try #require(gbp.first), b = try #require(gbp.dropFirst().first)
        let yen = try #require(all.first { $0.currencyCode == "JPY" && $0.entryKind == nil && $0.amount > 0 })
        w.presenter.source = B1World.fakeSource(rows: { [yen, a, b] })
        _ = try #require(await w.call(.showReceipts, [:]).b1OK)
        guard case .answer(let card)? = w.blocks.last else { throw Missing.card }
        #expect(card.text.text == "2 receipts · all here", "\(card.text.text)")
    }

    // MARK: - 188 · 一个方向上有几个币种（笔数各算各的；下面的行照 187 分两截）

    /// 「这个月的还款」+ 阿明 11.21 现金还我 ¥5,000：收回来那一栏的大数是 £24、栏下「1 笔 · 欠我的」（改之前「2 笔 · 欠我的 · 另有 ¥5,000」，
    /// 读起来像 £24 是两笔）；下面的行英镑的两张在前、日元那张在后（改之前照日期：11.21 的日元插在 11.15 小王前面）。
    @Test func repaymentsCountEachCurrencyApart() async throws {
        let w = try B1World()
        w.presenter.source = .live
        let iou = try IOUEngine.addIOU(.owedToMe, who: "阿明", amount: 5000, currency: "JPY",
                                       date: MockupFixture.date(2026, 10, 7, 20, 0), note: "京都那顿饭",
                                       context: w.context, now: MockupFixture.now)
        let iouID = try #require(iou.entityIDs.first)
        let paid = try IOUEngine.settle(iouID, amount: 5000, note: "现金收到了", context: w.context,
                                        now: MockupFixture.date(2026, 11, 21, 20, 0))
        let yenRepay = try #require(paid.entityIDs.first)
        let value = try #require(await w.call(.showReceipts, ["kinds": ["repayment"], "period": "this_period"]).b1OK)
        guard case .answer(let card)? = w.blocks.last else { throw Missing.card }
        let subs = (card.split?.columns ?? []).map(\.sub)
        #expect(subs == ["1 笔 · 我欠的", "1 笔 · 欠我的"], "\(subs)")
        #expect(card.receiptIDs == [IDs.iouSamRepaid, IDs.iouWangRepaid, yenRepay], "\(card.receiptIDs)")
        #expect(value["by_dir"]?["JPY"]?["in"]?.doubleValue == 5000)          // 返回给模型的那一份照旧
    }

    // MARK: - 189 · 三个、四个方向（张数怎么说照稿图：小票「张」、进账 / 金库「笔」/ entry）

    private func row(_ w: B1World, _ kind: SearchEngine.Kind, _ dir: AssistantDir, skip: Int = 0) throws -> Transaction {
        let all = B1World.allReceipts(w.context).filter { SearchEngine.kind(of: $0) == kind && AssistantDir.flow(of: $0) == dir }
        guard all.count > skip else { throw Missing.row("\(kind) \(dir)") }
        return all[skip]
    }

    /// 「20 号那天的全部」那种（稿图 189）：花出去「3 张」｜进账「1 笔」｜存进金库「1 笔」（改之前花出去也写「笔」）。
    @Test func threeDirectionsCountReceiptsInZhang() async throws {
        let w = try B1World()
        let s1 = try row(w, .spend, .out), s2 = try row(w, .spend, .out, skip: 1), s3 = try row(w, .spend, .out, skip: 2)
        let income = try row(w, .income, .in), into = try row(w, .vault, .toVault)
        w.presenter.source = B1World.fakeSource(rows: { [s1, s2, s3, income, into] })
        _ = try #require(await w.call(.showReceipts, [:]).b1OK)
        guard case .answer(let card)? = w.blocks.last else { throw Missing.card }
        #expect(card.split?.columns.map(\.title) == ["花出去", "进账", "存进金库"])
        #expect(card.split?.columns.map(\.sub) == ["3 张", "1 笔", "1 笔"], "\(card.split?.columns.map(\.sub) ?? [])")
        #expect(card.split?.note == "几个方向各算各的，不相加也不相抵")
    }

    /// 英文（i18n-en-9.js）：Spent「3 receipts」｜Income「1 entry」｜Into the Vault / From the Vault「1 entry」（改之前 payment / deposit / withdrawal）。
    @Test func fourDirectionsInEnglishSayEntry() async throws {
        let w = try B1World(lang: "en")
        let s1 = try row(w, .spend, .out), s2 = try row(w, .spend, .out, skip: 1), s3 = try row(w, .spend, .out, skip: 2)
        let income = try row(w, .income, .in), into = try row(w, .vault, .toVault), out = try row(w, .vault, .fromVault)
        w.presenter.source = B1World.fakeSource(rows: { [s1, s2, s3, income, into, out] })
        _ = try #require(await w.call(.showReceipts, [:]).b1OK)
        guard case .answer(let card)? = w.blocks.last else { throw Missing.card }
        #expect(card.split?.columns.map(\.title) == ["Spent", "Income", "Into the Vault", "From the Vault"])
        #expect(card.split?.columns.map(\.sub) == ["3 receipts", "1 entry", "1 entry", "1 entry"],
                "\(card.split?.columns.map(\.sub) ?? [])")
        #expect(card.split?.note == "Kept apart · never added, never netted")
    }

    // MARK: - 190 · 问欠条时两栏叫什么（RULINGS H5-116：照设计的建议）

    /// 借出 1 + AA 2 ｜ 借入 1：栏名「欠我的｜我欠的」，栏下写是哪几类（改之前「借出去 · 3 笔 · 欠我的｜借进来 · 1 笔 · 我欠的」）。
    @Test func iouColumnsUseTheDirectionWords() async throws {
        let w = try B1World()
        let rows = try [IDs.iouLi, IDs.iouMing, IDs.iouZhou, IDs.iouWangBorrowed].map { id in
            try #require(B1World.allReceipts(w.context).first { $0.id == id })
        }
        w.presenter.source = B1World.fakeSource(rows: { rows })
        _ = try #require(await w.call(.showReceipts, [:]).b1OK)
        guard case .answer(let card)? = w.blocks.last else { throw Missing.card }
        let columns = (card.split?.columns ?? []).map { "\($0.title)｜\($0.big)｜\($0.sub)" }
        #expect(columns == ["欠我的｜£248｜3 张 · 借出 1 · AA 2", "我欠的｜£500｜1 张 · 借入"], "\(columns)")

        let en = try B1World(lang: "en")
        let enRows = try [IDs.iouLi, IDs.iouMing, IDs.iouZhou, IDs.iouWangBorrowed].map { id in
            try #require(B1World.allReceipts(en.context).first { $0.id == id })
        }
        en.presenter.source = B1World.fakeSource(rows: { enRows })
        _ = try #require(await en.call(.showReceipts, [:]).b1OK)
        guard case .answer(let enCard)? = en.blocks.last else { throw Missing.card }
        let enColumns = (enCard.split?.columns ?? []).map { "\($0.title)｜\($0.big)｜\($0.sub)" }
        #expect(enColumns == ["Owed to me｜£248｜3 IOUs · 1 lent · 2 split", "I owe｜£500｜1 IOU · borrowed"], "\(enColumns)")
    }

    /// 「这个月的欠条」（真查询）：卡的小标题「IOU · 11 月新挂的」/ "IOUs · NEW IN NOV"；返回给模型的 `title` 照旧是筛选摘要（只改卡上的字）。
    @Test func iouCardTitleSaysNewThisMonth() async throws {
        let w = try B1World()
        w.presenter.source = .live
        let value = try #require(await w.call(.showReceipts, ["kinds": ["lent", "borrowed"], "period": "this_period"]).b1OK)
        guard case .answer(let card)? = w.blocks.last else { throw Missing.card }
        #expect(card.k == "IOU · 11 月新挂的", "\(card.k)")
        #expect(value["title"]?.stringValue?.contains("新挂") == false)

        let en = try B1World(lang: "en")
        en.presenter.source = .live
        _ = try #require(await en.call(.showReceipts, ["kinds": ["lent", "borrowed"], "period": "this_period"]).b1OK)
        guard case .answer(let enCard)? = en.blocks.last else { throw Missing.card }
        #expect(enCard.k == "IOUs · NEW IN NOV", "\(enCard.k)")
    }

    /// 正常用法照过：还款那两栏的叫法与小字不变（稿图 174：还出去 · 1 笔 · 我欠的 ｜ 收回来 · 1 笔 · 欠我的）；小标题照旧是筛选摘要。
    @Test func repaymentColumnsAreUnchanged() async throws {
        let w = try B1World()
        w.presenter.source = .live
        _ = try #require(await w.call(.showReceipts, ["kinds": ["repayment"], "period": "this_period"]).b1OK)
        guard case .answer(let card)? = w.blocks.last else { throw Missing.card }
        let columns = (card.split?.columns ?? []).map { "\($0.title)｜\($0.big)｜\($0.sub)" }
        #expect(columns == ["还出去｜£200｜1 笔 · 我欠的", "收回来｜£24｜1 笔 · 欠我的"])
        #expect(!card.k.contains("新挂"))
        #expect(card.receiptIDs == [IDs.iouSamRepaid, IDs.iouWangRepaid])     // 174：新的在上
    }

    // MARK: - 187 第 1 条：`get_spending(show: true)` 与掌柜引擎那张

    /// 10 月有日元街：卡上的口径小字只剩口径那一句（「另有 ¥…」挪到大数下面单起的一行）。
    @Test func spendingCardNoteIsOnlyTheBasis() async throws {
        let w = try B3World()
        defer { w.tearDown() }
        _ = try #require(await w.call(.getSpending, ["period": "last_period", "show": true]).b3Value)
        let card = try #require(w.presenter.answers.first?.card)
        #expect(card.note == KeeperCopy.spendNote("zh-Hans"), "\(card.note ?? "nil")")
    }

    /// 掌柜引擎那条路（没联网的规则）：「上个月呢」那一句说「不和英镑相加」；卡上的行在英镑的那几张后面接上日元的咖啡
    /// （改之前卡上只有英镑的行，日元的只在那一句里）。
    @Test func engineSpendingAnswerNamesThePound() async throws {
        let w = try KeeperWorld()
        try MockupFixture.seedAfterKeeperEntry(context: w.context, lang: w.lang)
        _ = await w.say("这个月咖啡多少")
        let a = try answer(await w.say("上个月呢"))
        #expect(a.say == "上个月咖啡 £96.00，19 次。另有 ¥1,840，不和英镑相加。", "\(a.say ?? "nil")")
        let yen = Set((try? w.context.fetch(FetchDescriptor<Transaction>()))?.filter { $0.currencyCode == "JPY" }.map(\.id) ?? [])
        let firstYen = try #require(a.receiptIDs.firstIndex { yen.contains($0) }, "卡上没有日元的行：\(a.receiptIDs.count) 张")
        #expect(a.receiptIDs[..<firstYen].allSatisfy { !yen.contains($0) })
        #expect(a.receiptIDs[firstYen...].allSatisfy { yen.contains($0) }, "日元的要排在英镑的后面")

        let en = try KeeperWorld(lang: "en")
        try MockupFixture.seedAfterKeeperEntry(context: en.context, lang: en.lang)
        _ = await en.say("how much coffee this month")
        let b = try answer(await en.say("and last month?"))
        #expect(b.say == "Coffee last month was £96.00, 19 visits. Plus ¥1,840, kept apart from pounds.", "\(b.say ?? "nil")")
    }

    // MARK: - 70 / 191 · 小组件钱庄那一格

    /// 191 那张对照表逐格核（设计照 App 现在的做法定的四种，这一条在改之前的代码上也是绿的 —— 钉住现状、不是红测）：
    /// 招牌左下：有人欠我「欠我 £286」（我欠的不减不印）/ 只有我欠「我欠 £300」/ 两样都没有「没有欠条」（招牌亮着）/ 什么都没有（暗的、左下不再印）；
    /// 小组件中间那一格：「欠我 · £286 · 4 张欠条 · 我欠 £300」、我不欠别人时只有「4 张欠条」/「我欠 · £300 · 1 张欠条」/「欠我 · £0 · 没有欠条」。
    @Test func bankNumbersMatchMockup191() {
        func bank(_ owed: Double, _ owedN: Int, _ owe: Double, _ oweN: Int, vault: Double = 2150, income: Double = 3404) -> StreetEngine.BankSummary {
            StreetEngine.BankSummary(currencyCode: "GBP", income: income, incomeCount: 3, vault: vault, owedToMe: owed, owedToMeCount: owedN,
                                     iOwe: owe, iOweCount: oweN)
        }
        let owedOnly = StreetHomeModel.bankModel(bank(286, 4, 0, 0), currency: "GBP", lang: "zh-Hans")
        #expect(owedOnly.left == "欠我 £286")
        #expect(owedOnly.amount == "£2,150")
        #expect(owedOnly.times == "金库 · 进账 £3,404")
        #expect(StreetHomeModel.bankModel(bank(286, 4, 300, 1), currency: "GBP", lang: "zh-Hans").left == "欠我 £286")
        #expect(StreetHomeModel.bankModel(bank(0, 0, 300, 1), currency: "GBP", lang: "zh-Hans").left == "我欠 £300")
        #expect(StreetHomeModel.bankModel(bank(0, 0, 0, 0), currency: "GBP", lang: "zh-Hans").left == "没有欠条")
        let dark = StreetHomeModel.bankModel(bank(0, 0, 0, 0, vault: 0, income: 0), currency: "GBP", lang: "zh-Hans")
        #expect(dark.amount == "£0")
        #expect(dark.times == "没有欠条")
        #expect(dark.left == nil)

        var s = StreetWidgetSample.screen69()
        var c = StreetWidgetCopy.iouCounter(s)
        #expect(c.label == "欠我" && c.amount == "£286" && c.lines.first == ["4 张欠条 · 我欠 £300"])
        s.bank.iOwe = 0
        s.bank.iouCount = s.bank.owedCount
        c = StreetWidgetCopy.iouCounter(s)
        #expect(c.label == "欠我" && c.amount == "£286" && c.lines == [["4 张欠条"]])
        var en = StreetWidgetSample.screen69(lang: "en")
        c = StreetWidgetCopy.iouCounter(en)
        #expect(c.label == "OWED TO ME" && c.lines.first == ["4 IOUs · I owe £300"])
        en.bank.owed = 0
        en.bank.owedCount = 0
        en.bank.iouCount = 1
        c = StreetWidgetCopy.iouCounter(en)
        #expect(c.label == "I OWE" && c.amount == "£300" && c.lines == [["1 IOU"]])
    }

    /// 70 屏英文的进账来源：「pay · transfer · interest」（稿图英文词典改的，只改小组件这一处；改之前是 salary）。
    @Test func widgetIncomeSourceSaysPay() {
        #expect(StreetWidgetCopy.incomeSourceName("salary", "en") == "pay")
        #expect(StreetWidgetCopy.incomeSourceName("salary", "zh-Hans") == "工资")
        #expect(StreetWidgetCopy.incomeSourceName("transfer", "en") == "transfer")
    }
}
