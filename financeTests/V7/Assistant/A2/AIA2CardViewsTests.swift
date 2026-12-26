//
//  AIA2CardViewsTests.swift
//  financeTests · v7 AI 接口批 · 单元 A2：块的那几张上的字与切法
//
//  答案卡 / 某一天的卡的 3 / 20 行切法与卡底那颗钮的字、小票行怎么写（店名什么时候印、标签）、月结单卡 / 趋势卡 / 某一天的卡上的字、
//  电力条与街区首页同一份。纯函数直接喂数；要库的用夹具（`AIA2World`，见 AIA2CardDataTests.swift）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIA2CardViewsTests {

    // MARK: - 3 / 20 行与卡底

    @Test func answerCardCutsThreeThenTwenty() {
        let ids = (0..<25).map { _ in UUID() }
        let card = KeeperAnswerCardModel(k: "2026 · TESCO", big: "£1", text: KeeperSay("25 张"), receiptIDs: ids, total: 41)
        #expect(card.receiptIDs == Array(ids.prefix(20)))
        #expect(card.total == 41)
        #expect(KeeperCardFold.visible(card.receiptIDs, expanded: false) == Array(ids.prefix(3)))
        #expect(KeeperCardFold.visible(card.receiptIDs, expanded: true).count == 20)
        #expect(KeeperCardFold.visible(Array(ids.prefix(2)), expanded: false).count == 2)
    }

    @Test func footLeftButtonCopy() {
        // 不到 4 行：没有可展开的
        #expect(KeeperCardFootCopy.left(listed: 3, total: 3, expanded: false, lang: "zh-Hans") == nil)
        // 稿图 15 / 83 / 84：「展开 · 还有 N 张」
        #expect(KeeperCardFootCopy.left(listed: 10, total: 10, expanded: false, lang: "zh-Hans") == "展开 · 还有 7 张")
        #expect(KeeperCardFootCopy.left(listed: 4, total: 4, expanded: false, lang: "en") == "Expand · 1 more")
        // 稿图 79：超过 20 张「展开到 20 张」
        #expect(KeeperCardFootCopy.left(listed: 20, total: 41, expanded: false, lang: "zh-Hans") == "展开到 20 张")
        #expect(KeeperCardFootCopy.left(listed: 20, total: 41, expanded: false, lang: "en") == "Expand to 20")
        // 稿图 80：摊开之后「收起 · 只留 3 行」
        #expect(KeeperCardFootCopy.left(listed: 7, total: 7, expanded: true, lang: "zh-Hans") == "收起 · 只留 3 行")
        #expect(KeeperCardFootCopy.left(listed: 7, total: 7, expanded: true, lang: "en") == "Collapse · keep 3")
        // 卡底右边那颗：79 的「看全部 41 张 ›」
        #expect(KeeperChatCopy.seeAll(41, "zh-Hans") == "看全部 41 张 ›")
        #expect(KeeperChatCopy.seeAll(41, "en") == "See all 41 ›")
    }

    // MARK: - 小票行

    @Test func rowsShowTheShopUnlessTheyAllShareOne() throws {
        let w = try AIA2World()
        defer { w.tearDown() }
        let I = MockupFixture.IDs.self
        // 23 号三张（吃饭 · 买买 · 买买退款）：写「店 · 备注」；Nando's 贴了税、Zara 退款绿「+」
        let mixed = KeeperCardRows.rows(ids: [I.yesterdayNandos, I.yesterdayAmazon, I.yesterdayZara], clock: .date,
                                        context: w.ctx, lang: "zh-Hans")
        #expect(mixed.map(\.n) == ["Nando's", "Amazon", "Zara"])
        #expect(mixed.map(\.tm) == ["11.23", "11.23", "11.23"])
        #expect(mixed[0].s == "吃饭 · 和同事")
        #expect(mixed[0].tag == "税")
        #expect(mixed[1].s == "买买")
        #expect(mixed[2].kind == .income && mixed[2].amount == "35.00")
        // 只有买买两张：同一家店不再印店名（稿图 15）
        let same = KeeperCardRows.rows(ids: [I.yesterdayAmazon, I.yesterdayZara], clock: .date, context: w.ctx, lang: "zh-Hans")
        #expect(same.map(\.s) == [nil, nil])
        // 某一天的卡：时刻，店名照印（账本展开那天的写法）
        let day = KeeperCardRows.rows(ids: [I.todayStarbucks, I.todayTesco], clock: .time, showShop: true, context: w.ctx, lang: "zh-Hans")
        #expect(day.map(\.tm) == ["08:12", "12:40"])
        #expect(day.map(\.s) == ["咖啡 · 早上的拿铁", "日用 · 牛奶和水果"])
        // 一行小票卡：今天写时刻、更早写日期
        let auto = KeeperCardRows.rows(ids: [I.todayTfL, I.yesterdayAmazon], clock: .auto(now: w.now), showShop: true,
                                       context: w.ctx, lang: "zh-Hans")
        #expect(auto.map(\.tm) == ["13:30", "11.23"])
        // 给的顺序不变；取不到的跳过
        let order = KeeperCardRows.rows(ids: [I.yesterdayZara, UUID(), I.yesterdayNandos], clock: .date, context: w.ctx, lang: "en")
        #expect(order.map(\.n) == ["Zara", "Nando's"])
    }

    @Test func rowsTagFixedBillsAndUseTheBankWayForIOUs() throws {
        let w = try AIA2World()
        defer { w.tearDown() }
        let start = try #require(StreetClock.date(fromDayKey: "2026-11-06"))
        let rent = try #require(PeriodEngine.spendingReceipts(from: start, to: DayCloseEngine.nextDay(after: start), context: w.ctx)
            .first { $0.category == "Home" })
        let row = KeeperCardRows.row(rent, clock: .date, showShop: true, context: w.ctx, lang: "zh-Hans")
        #expect(row.tag == "固定")
        #expect(row.amount == "1,200.00")
        // 欠条（V2A 改写）：原来断言聊天卡的行与 `KeeperAnswerRows.row` 逐格相等（n / tag / s / amount）—— 那两边其实是同一个函数。
        // 现在直接对钱庄页那一行（20 屏 `BankIOUsModel.openRow`）：名字、标签、钱、日子相等；小字是聊天卡的短写（稿图 84）——
        // 借出 / AA 去掉只是把标签再说一遍的那一段，报销印「垫付那家 + 备注 · 等打款」。钱庄页自己照旧印整条。
        let I = MockupFixture.IDs.self
        let ids = [I.iouLi, I.claimUber, I.iouMing]
        let rows = KeeperCardRows.rows(ids: ids, clock: .date, context: w.ctx, lang: "zh-Hans")
        let owed = IOUEngine.owedToMe(context: w.ctx)
        let page = ids.compactMap { id in owed.first { $0.id == id }.map { BankIOUsModel.openRow($0, lang: "zh-Hans").0 } }
        #expect(rows.count == 3 && page.count == 3)
        #expect(rows.map(\.tm) == ["11.20", "11.19", "11.22"])
        #expect(rows.map(\.tm) == page.map(\.tm))
        #expect(rows.map(\.tag) == page.map(\.tag))
        #expect(rows.map(\.amount) == page.map(\.amount))
        #expect(rows.map(\.n) == ["小李", "公司", "阿明"])
        #expect(rows[0].n == page[0].n && rows[2].n == page[2].n)       // 报销那一行的「公司」钱庄页走 App 语言（`IOUEngine.who`），不拿来对
        #expect(page.map(\.s) == ["借给小李的 · 说月底还", "Uber 出差 · 已提交，等打款 · 点开：到账了", "Nando's 晚饭 · 四人平分"])
        #expect(rows.map(\.s) == ["说月底还", "Uber 出差 · 等打款", "Nando's 晚饭"])
    }

    /// 同上，英文（稿图 84 英文：Li〔LENT〕"back by month end" · Work〔CLAIM〕"Uber work trip · awaiting payment" · Ming〔AA〕"Nando's dinner"）。
    /// M3：稿图 0a10f38d 起 84 那一行不带 ", he says"（F7-31），夹具备注「Lent to Li · back by month end」去掉「Lent to Li」那一段。
    @Test func iouRowsInTheChatAreShortEnglish() throws {
        let w = try AIA2World(lang: "en")
        defer { w.tearDown() }
        let I = MockupFixture.IDs.self
        let rows = KeeperCardRows.rows(ids: [I.iouLi, I.claimUber, I.iouMing], clock: .date, context: w.ctx, lang: "en")
        #expect(rows.map(\.n) == ["Li", "Work", "Ming"])
        #expect(rows.map(\.tag) == ["LENT", "CLAIM", "AA"])
        #expect(rows.map(\.s) == ["back by month end", "Uber work trip · awaiting payment", "Nando's dinner"])
    }

    // MARK: - 月结单卡

    @Test func statementCardCopy() throws {
        let w = try AIA2World()
        defer { w.tearDown() }
        let zh = try #require(KeeperCardDataBuilder.statement(period: "last_period", currency: nil, context: w.ctx, now: w.now, lang: "zh-Hans"))
        #expect(KeeperStatementCardCopy.head(zh, lang: "zh-Hans") == "STATEMENT · 10 月")
        #expect(KeeperStatementCardCopy.headRight(zh, lang: "zh-Hans") == "31 天 · 86 张")
        let rows = KeeperStatementCardCopy.rows(zh, lang: "zh-Hans")
        #expect(rows.map(\.tm) == ["2 张", "28 张", "12 张"])
        #expect(rows.map(\.amount) == ["1,228.00", "388.00", "226.00"])
        let total = KeeperStatementCardCopy.total(zh, lang: "zh-Hans")
        #expect(total.amount == "£2,140" && total.stamp == "已 结" && total.stamp2 == "守 住")
        let meta = KeeperStatementCardCopy.meta(zh, previousLabel: "9 月", lang: "zh-Hans")
        #expect(meta.0 == "比 9 月 −£350 · 收摊 31 / 31")
        #expect(meta.1 == "只印前 3 家")

        let en = try #require(KeeperCardDataBuilder.statement(period: "last_period", currency: nil, context: w.ctx, now: w.now, lang: "en"))
        #expect(KeeperStatementCardCopy.head(en, lang: "en") == "STATEMENT · Oct")
        #expect(KeeperStatementCardCopy.headRight(en, lang: "en") == "31 days · 86 receipts")
        #expect(KeeperStatementCardCopy.rows(en, lang: "en").map(\.tm) == ["×2", "×28", "×12"])
        #expect(en.lines.map(\.sub).first == "fixed · not in power")
        #expect(KeeperStatementCardCopy.total(en, lang: "en").stamp == "CLOSED")
        let enMeta = KeeperStatementCardCopy.meta(en, previousLabel: "Sep", lang: "en")
        #expect(enMeta.0 == "−£350 vs Sep · closed 31 / 31")
        #expect(enMeta.1 == "top 3 only")

        // 进行中的一期：不盖章、不比上一期
        let live = try #require(KeeperCardDataBuilder.statement(period: nil, currency: nil, context: w.ctx, now: w.now, lang: "zh-Hans"))
        let liveTotal = KeeperStatementCardCopy.total(live, lang: "zh-Hans")
        #expect(liveTotal.stamp == nil && liveTotal.stamp2 == nil)
        #expect(KeeperStatementCardCopy.headRight(live, lang: "zh-Hans").hasPrefix("到今天 · "))
        #expect(KeeperStatementCardCopy.meta(live, previousLabel: nil, lang: "zh-Hans").0.hasPrefix("收摊 "))
    }

    /// 月结单卡的三行点了都去卡底「打开月结单 ›」那一个地方（那一期的 C2，账本频道里推出来）；TOTAL、底下的小字、第 4 行以后的没有去处
    /// （所有者 2026-12-05 题 305 A 顺带补漏，UI-SPEC §3.13 第 81 行）。
    @Test func everyRowOfTheStatementCardOpensTheSameStatementAsTheFootLink() throws {
        let w = try AIA2World()
        defer { w.tearDown() }
        for lang in ["zh-Hans", "en"] {
            let d = try #require(KeeperCardDataBuilder.statement(period: "last_period", currency: nil, context: w.ctx, now: w.now, lang: lang))
            let open = KeeperStatementCardCopy.openTarget(d)
            #expect(open == .route(.statement(periodKey: "2026-10", currency: "GBP"), channel: .ledger))
            let rows = KeeperStatementCardCopy.rows(d, lang: lang)
            #expect(rows.count == 3)
            for row in rows {
                #expect(KeeperStatementCardCopy.rowTarget(d, rowID: row.id) == open)
            }
            #expect(KeeperStatementCardCopy.rowTarget(d, rowID: "TOTAL") == nil)
            #expect(KeeperStatementCardCopy.rowTarget(d, rowID: "meta") == nil)
            #expect(KeeperStatementCardCopy.rowTarget(d, rowID: "line-3") == nil)
        }
        // 进行中的一期（活月结单）：行照样去那一期，账期键是进行中的那一期
        let live = try #require(KeeperCardDataBuilder.statement(period: nil, currency: nil, context: w.ctx, now: w.now, lang: "zh-Hans"))
        let liveOpen = KeeperStatementCardCopy.openTarget(live)
        #expect(liveOpen == .route(.statement(periodKey: live.periodKey, currency: live.currency), channel: .ledger))
        for row in KeeperStatementCardCopy.rows(live, lang: "zh-Hans") {
            #expect(KeeperStatementCardCopy.rowTarget(live, rowID: row.id) == liveOpen)
        }
    }

    // MARK: - 趋势卡

    @Test func trendCardCopyHasNoPercentages() throws {
        let w = try AIA2World()
        defer { w.tearDown() }
        let d = try #require(KeeperCardDataBuilder.trend(currency: nil, share: .full, excludeFixed: false, context: w.ctx, now: w.now, lang: "zh-Hans"))
        #expect(KeeperTrendCardCopy.head(d, lang: "zh-Hans") == "近 12 期 · £")
        #expect(KeeperTrendCardCopy.head(d, lang: "en") == "Last 12 · £")
        #expect(KeeperTrendCardCopy.headRight(lang: "zh-Hans") == "斜纹 = 这个月还没过完")
        let bars = KeeperTrendCardCopy.bars(d, lang: "zh-Hans")
        #expect(bars.map(\.month) == ["12", "1", "2", "3", "4", "5", "6", "7", "8", "9", "10", "11"])
        #expect(bars.map(\.label) == Array(repeating: nil, count: 12))              // 小柱不写数
        #expect(bars.last?.on == true && bars.last?.part == true)
        #expect(bars.dropLast().allSatisfy { !$0.on && !$0.part })
        #expect(KeeperTrendCardCopy.label("2026-10-20") == "10.20")
        // 卡上印的字里没有百分号
        let printed = d.top.map { "\($0.name) \(STMoney.whole($0.total, d.currency))" }
        #expect(printed.allSatisfy { !$0.contains("%") })
    }

    // MARK: - 某一天的卡

    @Test func dayCardCopy() throws {
        let w = try AIA2World()
        defer { w.tearDown() }
        let d = try #require(KeeperCardDataBuilder.day(dayKey: "2026-11-08", context: w.ctx, now: w.now, lang: "zh-Hans"))
        #expect(KeeperDayCardCopy.key(d, lang: "zh-Hans") == "DAY · 11.08 · 已收摊")
        #expect(KeeperDayCardCopy.key(d, lang: "en") == "DAY · 11.08 · CLOSED")
        #expect(KeeperDayCardCopy.big(d) == "£45.00")
        #expect(KeeperDayCardCopy.line(d, lang: "zh-Hans") == "2 张 · 去了吃饭、出行")
        let en = try #require(KeeperCardDataBuilder.day(dayKey: "2026-11-08", context: w.ctx, now: w.now, lang: "en"))
        #expect(KeeperDayCardCopy.line(en, lang: "en") == "2 receipts · Food, Travel")
        let open = try #require(KeeperCardDataBuilder.day(dayKey: "2026-11-23", context: w.ctx, now: w.now, lang: "zh-Hans"))
        #expect(KeeperDayCardCopy.status(open, lang: "zh-Hans") == "未收摊")
        let empty = try #require(KeeperCardDataBuilder.day(dayKey: "2026-11-09", context: w.ctx, now: w.now, lang: "zh-Hans"))
        #expect(KeeperDayCardCopy.big(empty) == "—")
        #expect(KeeperDayCardCopy.line(empty, lang: "zh-Hans") == "这天没有小票")
        #expect(KeeperDayCardCopy.status(empty, lang: "en") == "NO ENTRY")
        // 两个币种：大数只放第一个，别的接在后面，⛔ 不相加
        var two = d
        two.totals = [AssistantMoneyTotal(cur: "GBP", total: 45), AssistantMoneyTotal(cur: "JPY", total: 1180)]
        #expect(KeeperDayCardCopy.big(two) == "£45.00")
        #expect(KeeperDayCardCopy.line(two, lang: "zh-Hans") == "2 张 · 去了吃饭、出行 · ¥1,180")
    }

    // MARK: - 电力条

    @Test func powerBlockIsTheStreetPowerBar() throws {
        let w = try AIA2World(pinClock: true)                                      // 电力条现读 `PowerEngine.status`（读全局时钟）
        defer { w.tearDown() }
        try MockupFixture.seedPowerPlan(context: w.ctx)
        let street = StreetHomeModel.load(currency: nil, context: w.ctx, lang: "zh-Hans")
        let mine = KeeperPowerBlockData.make(currency: "GBP", context: w.ctx, lang: "zh-Hans")
        #expect(mine != nil)
        #expect(mine == street.power)
        #expect(KeeperPowerBlockData.make(currency: "JPY", context: w.ctx, lang: "zh-Hans") == nil)   // 电力是英镑的
    }

    /// 聊天里的电力条点了开「本月电力」弹层（E2，`.power`）；没设电力（画不出条）= 没有去处，那行小字不是按钮（所有者 2026-12-05 题 305 A）。
    @Test func powerBlockTapOpensThePowerSheetOnlyWhenThereIsABar() throws {
        let w = try AIA2World(pinClock: true)
        defer { w.tearDown() }
        try MockupFixture.seedPowerPlan(context: w.ctx)
        let bar = KeeperPowerBlockData.make(currency: "GBP", context: w.ctx, lang: "zh-Hans")
        #expect(bar != nil)
        #expect(KeeperPowerBlockData.tapTarget(bar) == .sheet(.power))
        let noBar = KeeperPowerBlockData.make(currency: "JPY", context: w.ctx, lang: "zh-Hans")
        #expect(noBar == nil)
        #expect(KeeperPowerBlockData.tapTarget(noBar) == nil)
    }
}
