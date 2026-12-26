//
//  AIR5ACardPartsTests.swift
//  financeTests · v7 AI 接口批 · 第五轮新稿 R5A：答案卡上别的币种那几样（稿图 187 / 188 / 190；UI-SPEC §3.24「钱庄答案卡上别的币种的欠条」1–5）
//
//  这一份要新接口（`KeeperAnswerOthers`、`KeeperAnswerCurrencyCopy`、`KeeperAnswerSections`、`KeeperAnswerSplit.Column.also`）才编得过：
//  改之前编不过（红在编译）。只用旧接口、在没改的代码上跑出红的那几条在 `AIR5AAnswerCardTests.swift`。
//  世界：稿图数据集（2026-11-24 周二 09:41）+ 稿图 187 的 Lucas €40、188 的阿明 ¥5,000。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIR5ACardPartsTests {

    typealias IDs = MockupFixture.IDs

    private enum Missing: Error { case card, row(String) }

    private func lucas(_ context: ModelContext, _ direction: IOURow.Direction = .owedToMe, amount: Double = 40) throws -> UUID {
        let record = try IOUEngine.addIOU(direction, who: "Lucas", amount: amount, currency: "EUR",
                                          date: MockupFixture.date(2026, 11, 21, 12, 0), note: "巴黎那顿饭",
                                          context: context, now: MockupFixture.now)
        return try #require(record.entityIDs.first)
    }

    private func euroOthers(_ unit: KeeperAnswerUnit = .ious) -> KeeperAnswerOthers {
        KeeperAnswerOthers(main: "GBP", items: [.init(code: "EUR", total: 40, count: 1)], unit: unit)
    }

    // MARK: - 字（中文照稿图 187 / 188，英文照 i18n-en-9.js）

    /// 187：大数下面那一行「另有 €40 · 1 张 · 不和英镑相加」/ "plus €40 · 1 IOU · kept apart from pounds"。
    @Test func alsoLineMatchesMockup187() {
        #expect(KeeperAnswerCurrencyCopy.alsoLine(euroOthers(), "zh-Hans") == "另有 €40 · 1 张 · 不和英镑相加")
        #expect(KeeperAnswerCurrencyCopy.alsoLine(euroOthers(), "en") == "plus €40 · 1 IOU · kept apart from pounds")
        #expect(KeeperAnswerCurrencyCopy.alsoLine(nil, "zh-Hans") == nil)
        // 几个币种（稿图没画）：一个币种一截，「、」/ ", " 隔开，末尾说一次。
        let two = KeeperAnswerOthers(main: "GBP", items: [.init(code: "EUR", total: 40, count: 1), .init(code: "JPY", total: 5000, count: 2)],
                                     unit: .receipts)
        #expect(KeeperAnswerCurrencyCopy.alsoLine(two, "zh-Hans") == "另有 €40 · 1 张、¥5,000 · 2 张 · 不和英镑相加")
        #expect(KeeperAnswerCurrencyCopy.alsoLine(two, "en") == "plus €40 · 1 receipt, ¥5,000 · 2 receipts · kept apart from pounds")
    }

    /// 187 / 188：小票里那道小标题。
    @Test func currencyHeadsMatchMockups() {
        let euro = KeeperAnswerOthers.Item(code: "EUR", total: 40, count: 1)
        #expect(KeeperAnswerCurrencyCopy.head(euro, unit: .ious, "zh-Hans") == ("EUR · 欧元 · 另算", "1 张欠条 · €40"))
        #expect(KeeperAnswerCurrencyCopy.head(euro, unit: .ious, "en") == ("EUR · EUROS · KEPT APART", "1 IOU · €40"))
        let yen = KeeperAnswerOthers.Item(code: "JPY", total: 5000, count: 1)
        #expect(KeeperAnswerCurrencyCopy.head(yen, unit: .payments, "zh-Hans") == ("JPY · 日元 · 另算", "1 笔 · ¥5,000"))
        #expect(KeeperAnswerCurrencyCopy.head(yen, unit: .payments, "en") == ("JPY · YEN · KEPT APART", "1 payment · ¥5,000"))
        // 一个币种里钱的方向不止一个：不印合计，只印张数（不相加也不相抵）。
        let mixed = KeeperAnswerOthers.Item(code: "JPY", total: nil, count: 2)
        #expect(KeeperAnswerCurrencyCopy.head(mixed, unit: .entries, "zh-Hans").right == "2 笔")
        #expect(KeeperAnswerCurrencyCopy.head(mixed, unit: .entries, "en").right == "2 entries")
    }

    /// 188：栏下另起的那一行。
    @Test func columnAlsoMatchesMockup188() {
        #expect(KeeperAnswerCurrencyCopy.columnAlso("¥5,000", count: 1, unit: .payments, "zh-Hans") == "另有 ¥5,000 · 1 笔")
        #expect(KeeperAnswerCurrencyCopy.columnAlso("¥5,000", count: 1, unit: .payments, "en") == "plus ¥5,000 · 1 payment")
    }

    /// 187 第 5 条：说名字，不说代号。
    @Test func keptApartSaysTheName() {
        #expect(KeeperAnswerCurrencyCopy.keptApart("GBP", "zh-Hans") == "不和英镑相加")
        #expect(KeeperAnswerCurrencyCopy.keptApart("GBP", "en") == "kept apart from pounds")
        #expect(KeeperAnswerCurrencyCopy.keptApart("jpy", "zh-Hans") == "不和日元相加")
        #expect(KeeperAnswerCurrencyCopy.keptApart("HKD", "zh-Hans") == "不和港币相加")
        #expect(KeeperAnswerCurrencyCopy.keptApart("EUR", "en") == "kept apart from euros")
    }

    // MARK: - 187 钱庄的卡（规则那条路 / `get_bank(show: true)` 同一张）

    /// 「谁还欠我钱」：卡上别的币种是 Lucas 那一张（€40 · 1 张）；行主币种的四张在前，Lucas 排在后面、前面一道小标题、金额带 €；
    /// 收起时先印的 3 行全是英镑的（「另有…」那一行一直在）。
    @Test func bankCardPutsTheEuroIOUAfterAHead() async throws {
        let w = try KeeperWorld()
        let euro = try lucas(w.context)
        let a = try #require(await w.say("谁还欠我钱").answer)
        #expect(a.others == euroOthers())
        let card = KeeperChatMapper.answerParts(a, lang: "zh-Hans").card
        #expect(card.others == euroOthers())
        #expect(card.big == "£286.00")
        #expect(KeeperAnswerCurrencyCopy.alsoLine(card.others, "zh-Hans") == "另有 €40 · 1 张 · 不和英镑相加")
        let s = KeeperAnswerSections.make(card, context: w.context, lang: "zh-Hans")
        #expect(s.rows.map(\.id) == [IDs.iouMing, IDs.iouZhou, IDs.iouLi, IDs.claimUber, euro].map(\.uuidString))
        #expect(s.heads == [euro.uuidString: KeeperSlipCurHeadModel(left: "EUR · 欧元 · 另算", right: "1 张欠条 · €40")])
        #expect(s.rows.last?.amount == "€40.00")
        #expect(s.rows.first { $0.id == IDs.iouLi.uuidString }?.amount == "200.00")       // 主币种的行照旧不带符号
        let collapsed = KeeperCardFold.visible(s.rows, expanded: false)
        #expect(collapsed.map(\.id) == [IDs.iouMing, IDs.iouZhou, IDs.iouLi].map(\.uuidString))
    }

    /// 「我还欠谁钱」那张卡（94，一张欠条一行）：Lucas €15 那张也上卡、排在后面、前面一道小标题；大数下面「另有 €15 · 1 张 · 不和英镑相加」。
    @Test func iOweCardPutsTheEuroIOUAfterAHead() throws {
        let w = try KeeperWorld()
        let euro = try lucas(w.context, .iOwe, amount: 15)
        let card = try #require(KeeperIOUOweCard.card(context: w.context, now: MockupFixture.now, lang: "zh-Hans", home: "GBP"))
        #expect(KeeperAnswerCurrencyCopy.alsoLine(card.others, "zh-Hans") == "另有 €15 · 1 张 · 不和英镑相加")
        let s = KeeperAnswerSections.make(card, context: w.context, lang: "zh-Hans")
        #expect(s.rows.map(\.id) == [IDs.iouWangBorrowed, euro].map(\.uuidString))
        #expect(s.heads[euro.uuidString] == KeeperSlipCurHeadModel(left: "EUR · 欧元 · 另算", right: "1 张欠条 · €15"))
        #expect(s.rows.last?.amount == "€15.00")
        #expect(s.rows.first?.amount == "300.00")
    }

    /// 「我还欠谁钱」那张卡配的那一句（规则那条路换成这张卡时用它，稿图 94）：卡上现在列着 Lucas，那一句也点他、说「英镑」
    /// （⚠️ 这一条是改完之后补的：改之前这一句只有主币种的名单，读代码可知；没在没改的代码上跑过红）。
    @Test func iOweSayNamesTheEuroIOU() throws {
        let w = try KeeperWorld()
        _ = try lucas(w.context, .iOwe, amount: 15)
        #expect(KeeperIOUOweCard.say(context: w.context, lang: "zh-Hans", home: "GBP")
                == "你欠着 1 张，一共 £300：小王 £300。另有 Lucas €15.00，不和英镑相加。")
        let en = try KeeperWorld(lang: "en")
        _ = try lucas(en.context, .iOwe, amount: 15)
        #expect(KeeperIOUOweCard.say(context: en.context, lang: "en", home: "GBP")
                == "You owe on 1 IOU, £300 in total: Wang £300. Plus Lucas €15.00, kept apart from pounds.")
    }

    /// 只有一个币种：没有 `others`、行原样、没有小标题（84 / 94 的夹具）。
    @Test func singleCurrencyCardsAreUnchanged() async throws {
        let w = try KeeperWorld()
        let a = try #require(await w.say("谁还欠我钱").answer)
        #expect(a.others == nil)
        let card = KeeperChatMapper.answerParts(a, lang: "zh-Hans").card
        let s = KeeperAnswerSections.make(card, context: w.context, lang: "zh-Hans")
        #expect(s.heads.isEmpty)
        #expect(s.rows.map(\.id) == a.receiptIDs.map(\.uuidString))
        #expect(s.rows.allSatisfy { $0.dir == nil })                     // 84：只有一个方向，欠条行不带方向标
    }

    // MARK: - 188 分栏的卡

    /// 「这个月的还款」+ 阿明 ¥5,000：收回来那一栏下面另起一行「另有 ¥5,000 · 1 笔」；行里日元那一张排在后面、前面一道小标题「JPY · 日元 · 另算 ｜ 1 笔 · ¥5,000」。
    @Test func repaymentsWithYenMatchMockup188() async throws {
        for lang in ["zh-Hans", "en"] {
            let w = try B1World(lang: lang)
            w.presenter.source = .live
            let iou = try IOUEngine.addIOU(.owedToMe, who: "阿明", amount: 5000, currency: "JPY",
                                           date: MockupFixture.date(2026, 10, 7, 20, 0), note: "京都那顿饭",
                                           context: w.context, now: MockupFixture.now)
            let paid = try IOUEngine.settle(try #require(iou.entityIDs.first), amount: 5000, note: "现金收到了", context: w.context,
                                            now: MockupFixture.date(2026, 11, 21, 20, 0))
            let yenRepay = try #require(paid.entityIDs.first)
            _ = try #require(await w.call(.showReceipts, ["kinds": ["repayment"], "period": "this_period"]).b1OK)
            guard case .answer(let card)? = w.blocks.last else { throw Missing.card }
            let columns = try #require(card.split?.columns)
            #expect(columns.map(\.also) == [[], [L("另有 ¥5,000 · 1 笔", "plus ¥5,000 · 1 payment", lang)]], "\(columns.map(\.also))")
            #expect(columns.map(\.count) == [1, 1])
            #expect(card.others == KeeperAnswerOthers(main: "GBP", items: [.init(code: "JPY", total: 5000, count: 1, unit: .payments)],
                                                      unit: .entries))
            let s = KeeperAnswerSections.make(card, context: w.context, lang: lang)
            #expect(s.rows.map(\.id) == [IDs.iouSamRepaid, IDs.iouWangRepaid, yenRepay].map(\.uuidString))
            #expect(s.heads[yenRepay.uuidString] == KeeperSlipCurHeadModel(
                left: L("JPY · 日元 · 另算", "JPY · YEN · KEPT APART", lang), right: L("1 笔 · ¥5,000", "1 payment · ¥5,000", lang)))
            #expect(s.rows.last?.amount == "¥5,000")                       // 绿「+」由行自己画（kind = income）
            #expect(s.rows.last?.kind == .income)
            // 分栏的卡不印大数下面那一行（别的币种写在栏下）；评测报告照卡上的字出栏下那一行。
            #expect(card.split != nil)
            let report = KeeperHeadlessCards.json(.answer(card), context: w.context, lang: lang)
            #expect(report["also"] == nil)
            #expect(report["split"]?.arrayValue?.last?["also"]?.arrayValue?.first?.stringValue
                    == L("另有 ¥5,000 · 1 笔", "plus ¥5,000 · 1 payment", lang))
        }
    }

    /// 评测报告（`KeeperHeadlessCards`，W9）照卡上印的字出大数下面那一行（`also`）。
    @Test func headlessReportCarriesTheAlsoLine() async throws {
        let w = try KeeperWorld()
        _ = try lucas(w.context)
        let a = try #require(await w.say("谁还欠我钱").answer)
        let card = KeeperChatMapper.answerParts(a, lang: "zh-Hans").card
        let report = KeeperHeadlessCards.json(.answer(card), context: w.context, lang: "zh-Hans")
        #expect(report["also"]?.stringValue == "另有 €40 · 1 张 · 不和英镑相加")
    }

    /// 190：欠条那两栏的卡下面，欠条本身那几行也带方向标（两个方向都有时每一行都带）。
    @Test func iouRowsCarryDirectionTagsOnSplitCards() async throws {
        let w = try B1World()
        let rows = try [IDs.iouLi, IDs.iouMing, IDs.iouZhou, IDs.iouWangBorrowed].map { id in
            try #require(B1World.allReceipts(w.context).first { $0.id == id })
        }
        w.presenter.source = B1World.fakeSource(rows: { rows })
        _ = try #require(await w.call(.showReceipts, [:]).b1OK)
        guard case .answer(let card)? = w.blocks.last else { throw Missing.card }
        #expect(card.split?.isIOUs == true)
        let s = KeeperAnswerSections.make(card, context: w.context, lang: "zh-Hans")
        let dirs = Dictionary(uniqueKeysWithValues: s.rows.map { ($0.id, $0.dir) })
        #expect(dirs[IDs.iouLi.uuidString] == .owedToMe)
        #expect(dirs[IDs.iouMing.uuidString] == .owedToMe)
        #expect(dirs[IDs.iouWangBorrowed.uuidString] == .iOwe)
    }

    /// 189：三栏以上的卡没有大数下面那一行；一个币种里两个方向的（日元一出一进）小标题只印张数。
    @Test func mixedDirectionsInOneCurrencyPrintNoTotal() throws {
        let day = MockupFixture.date(2026, 10, 7, 12, 0)
        let out = Transaction(amount: 1000, currencyCode: "JPY", merchant: "A", date: day, category: "Food")
        let back = Transaction(amount: -300, currencyCode: "JPY", merchant: "A", date: day, category: "Food")
        let gbp = Transaction(amount: 10, currencyCode: "GBP", merchant: "B", date: day, category: "Food")
        let others = try #require(AssistantAnswerCurrencies.others(of: [gbp, out, back], main: "GBP", unit: .entries))
        #expect(others.items == [.init(code: "JPY", total: nil, count: 2)])
        let single = try #require(AssistantAnswerCurrencies.others(of: [gbp, out], main: "GBP", unit: .receipts))
        #expect(single.items == [.init(code: "JPY", total: 1000, count: 1)])
        #expect(AssistantAnswerCurrencies.others(of: [gbp], main: "GBP", unit: .receipts) == nil)
    }

    // MARK: - 别的几张答案卡（187 第 1 条：对所有答案卡都一样）

    /// `show_receipts` 不分栏：别的币种在大数下面单起一行（论「张」，同那一句的「N 张」）。
    @Test func showReceiptsCardHasTheAlsoLine() async throws {
        let w = try B1World()
        let all = B1World.allReceipts(w.context)
        let gbp = all.filter { $0.currencyCode == "GBP" && $0.entryKind == nil && $0.amount > 0 }
        let a = try #require(gbp.first), b = try #require(gbp.dropFirst().first)
        let yen = try #require(all.first { $0.currencyCode == "JPY" && $0.entryKind == nil && $0.amount > 0 })
        w.presenter.source = B1World.fakeSource(rows: { [a, yen, b] })
        _ = try #require(await w.call(.showReceipts, [:]).b1OK)
        guard case .answer(let card)? = w.blocks.last else { throw Missing.card }
        #expect(card.split == nil)
        #expect(KeeperAnswerCurrencyCopy.alsoLine(card.others, "zh-Hans") == "另有 \(STMoney.compact(yen.amount, "JPY")) · 1 张 · 不和英镑相加")
        let s = KeeperAnswerSections.make(card, context: w.context, lang: "zh-Hans")
        #expect(s.heads[yen.id.uuidString]?.left == "JPY · 日元 · 另算")
        #expect(s.rows.last?.amount == STMoney.symbol("JPY") + STMoney.bare(yen.amount, "JPY"))
    }

    /// `get_spending(show: true)`：10 月有日元街 —— 别的币种是一行「另有 ¥58,900 · 23 张 · 不和英镑相加」（数 = 返回里那一格的合计和张数）。
    @Test func spendingCardHasTheAlsoLine() async throws {
        let w = try B3World()
        defer { w.tearDown() }
        let value = try #require(await w.call(.getSpending, ["period": "last_period", "show": true]).b3Value)
        let card = try #require(w.presenter.answers.first?.card)
        let yen = try #require(value["totals"]?.arrayValue?.first { $0["cur"]?.stringValue == "JPY" })
        let total = try #require(yen["total"]?.b3Number), count = try #require(yen["count"]?.intValue)
        #expect(card.others == KeeperAnswerOthers(main: "GBP", items: [.init(code: "JPY", total: total, count: count)], unit: .receipts))
        #expect(KeeperAnswerCurrencyCopy.alsoLine(card.others, "zh-Hans")
                == "另有 \(STMoney.compact(total, "JPY")) · \(count) 张 · 不和英镑相加")
    }

    /// 掌柜引擎那条路（没联网的规则）：「上个月呢」那张卡同样有大数下面那一行。
    @Test func engineSpendingCardHasTheAlsoLine() async throws {
        let w = try KeeperWorld()
        try MockupFixture.seedAfterKeeperEntry(context: w.context, lang: w.lang)
        _ = await w.say("这个月咖啡多少")
        let a = try #require(await w.say("上个月呢").answer)
        let others = try #require(a.others)
        #expect(others.main == "GBP")
        #expect(others.items.map(\.code) == ["JPY"])
        #expect(others.items.first?.total == 1840)
        let card = KeeperChatMapper.answerParts(a, lang: "zh-Hans").card
        let line = try #require(KeeperAnswerCurrencyCopy.alsoLine(card.others, "zh-Hans"))
        #expect(line.hasPrefix("另有 ¥1,840 · ") && line.hasSuffix(" 张 · 不和英镑相加"), "\(line)")
    }
}
