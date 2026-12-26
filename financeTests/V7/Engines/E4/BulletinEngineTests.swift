//
//  BulletinEngineTests.swift
//  financeTests · v7 引擎 E4：告示
//
//  数字与文案来源：screens.html `09-board`、i18n-en-1.js「09 告示」、UI-SPEC §3.5 / §3.10、FIXTURE.md §4。
//  日历：2026-11-23 周一 … 11-29 周日 = W48；11-30 周一 … 12-06 周日 = W49；05-25 … 05-31 周日 = W22。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial)
struct BulletinEngineTests {

    private let nov24 = MockupFixture.now   // 2026-11-24 周二 09:41（W48）

    // MARK: - 题库与文案

    @Test func templatesAndBoardCopy() {
        let keys = BulletinEngine.templates.map(\.key)
        #expect(keys == ["todayLog", "todayClose", "holdPower", "closeAllWeek", "noteReceipts", "logDays", "placeless"])
        let close = BulletinEngine.template("closeAllWeek")!
        #expect(close.goal == 7)
        #expect(close.role == .fixedWeekly)
        #expect(close.titleZh == "七天都收摊")
        #expect(close.titleEn == "Close up all seven days")
        #expect(BulletinEngine.template("noteReceipts")!.goal == 10)
        #expect(BulletinEngine.templates.filter { $0.role == .rotating }.map(\.key) == ["noteReceipts", "logDays"])
        // 板底那一段：09 屏源码原句（中）/ 词典（英，# = 6）
        #expect(BulletinEngine.boardNote(lang: "zh-Hans")
                == "告示只关于记账，和你自己定的电力。奖品就两种：这个月的装饰亮一段（周题），和目录里的东西（章、封、满月攒到数）。街上只有 6 个位置，东西换着挂，不会越堆越多。不想做的撕掉就行，不扣章。")
        #expect(BulletinEngine.boardNote(lang: "en").hasPrefix("The board is only about logging, plus the power you set yourself."))
        #expect(BulletinEngine.boardNote(lang: "en").hasSuffix("Tear off any task you don't want, no stamps lost."))
        let copy = BulletinEngine.placelessCopy(3)
        #expect(copy.titleZh == "补上没写店名的 3 张")
        #expect(copy.titleEn == "Add the place to 3 receipts")
        #expect(BulletinEngine.placelessCopy(1).detailEn == "last week 1 receipt had only an amount, hence this one")
    }

    @Test func weekHelpers() {
        let w48 = BulletinEngine.weekRange(weekKey: "2026-W48")
        #expect(w48?.lowerBound == E4Test.date(2026, 11, 23, 0))
        #expect(w48?.upperBound == E4Test.date(2026, 11, 30, 0))
        #expect(BulletinEngine.weekRange(containing: nov24) == w48)
        #expect(BulletinEngine.weekRange(weekKey: "garbage") == nil)
        #expect(BulletinEngine.sundayMonthKey(weekKey: "2026-W48") == "2026-11")
        #expect(BulletinEngine.sundayMonthKey(weekKey: "2026-W49") == "2026-12")   // 11.30 – 12.06
        #expect(BulletinEngine.sundayMonthKey(weekKey: "2026-W22") == "2026-05")   // 05.25 – 05.31
        #expect(BulletinEngine.sundayMonthKey(weekKey: "2026-W53") == "2027-01")   // 12.28 – 01.03
        #expect(BulletinEngine.rewardItemID(weekKey: "2026-W48") == "lights")
        #expect(BulletinEngine.rewardItemID(weekKey: "2026-W49") == "snow")
        #expect(BulletinEngine.daysLeftThisWeek(now: nov24) == 5)
        #expect(BulletinEngine.daysLeftThisWeek(now: E4Test.date(2026, 11, 29, 20)) == 0)
        #expect(BulletinEngine.daysLeftThisWeek(now: E4Test.date(2026, 11, 23, 8)) == 6)
        #expect(BulletinEngine.headerSubtitle(now: nov24, lang: "zh-Hans") == "本周还剩 5 天 · 周一换新一批")
        #expect(BulletinEngine.headerSubtitle(now: nov24, lang: "en") == "5 days left this week · new batch Monday")
        #expect(BulletinEngine.rotatingTemplate(weekKey: "2026-W48").key == "noteReceipts")
        #expect(BulletinEngine.rotatingTemplate(weekKey: "2026-W49").key == "logDays")
    }

    // MARK: - 周一刷新

    @Test func mondayRefreshMakesANewBatchOnce() throws {
        let (container, ctx) = try E4Test.store()
        _ = container
        let keys = E4Test.Keys()
        let mon = E4Test.date(2026, 11, 30, 9)   // W49
        #expect(try BulletinEngine.refreshIfNeeded(context: ctx, env: E4Test.env(now: mon, keys: keys)))
        var tasks = BulletinEngine.tasks(context: ctx, env: E4Test.env(now: mon, keys: keys))
        #expect(tasks.map(\.templateKey) == ["closeAllWeek", "logDays"])
        #expect(tasks.allSatisfy { $0.weekKey == "2026-W49" && !$0.isAI && $0.doneAt == nil })
        #expect(tasks.first?.rewardItemID == "snow")
        #expect(tasks.first?.goal == 7)
        #expect(keys.lastWeek == "2026-W49")
        // 同一周再刷：不出新的
        let tue = E4Test.date(2026, 12, 1, 9)
        #expect(try BulletinEngine.refreshIfNeeded(context: ctx, env: E4Test.env(now: tue, keys: keys)) == false)
        #expect(E4Test.tasks(ctx).count == 2)
        // 顺手跑了月初那一步：12 月 1 日天上换成雪花灯
        #expect(E4Test.states(ctx)["snow"]?.slot == "sky")
        // 下周一：新的一批（W50 轮到「给 10 张小票写一句」）；上一周的行还在库里
        let nextMon = E4Test.date(2026, 12, 7, 9)
        #expect(try BulletinEngine.refreshIfNeeded(context: ctx, env: E4Test.env(now: nextMon, keys: keys)))
        tasks = BulletinEngine.tasks(context: ctx, env: E4Test.env(now: nextMon, keys: keys))
        #expect(tasks.map(\.templateKey) == ["closeAllWeek", "noteReceipts"])
        #expect(tasks.allSatisfy { $0.weekKey == "2026-W50" })
        #expect(tasks.first(where: { $0.templateKey == "noteReceipts" })?.titleZh == "给 10 张小票写一句")
        #expect(E4Test.tasks(ctx).count == 4)
        #expect(keys.lastWeek == "2026-W50")
    }

    @Test func tornTasksStayTornAndCostNoStamps() throws {
        let (container, ctx) = try E4Test.store()
        _ = container
        let keys = E4Test.Keys()
        let mon = E4Test.date(2026, 11, 30, 9)
        E4Test.awards(ctx, .stamp, 12, at: mon)
        E4Test.awards(ctx, .seal, 3, at: mon)
        try ctx.save()
        let env = E4Test.env(now: mon, keys: keys)
        try BulletinEngine.refreshIfNeeded(context: ctx, env: env)
        let before = ItemsEngine.counts(context: ctx)
        let rotating = try #require(BulletinEngine.tasks(context: ctx, env: env).last)
        try BulletinEngine.tear(taskID: rotating.id, context: ctx)
        #expect(BulletinEngine.tasks(context: ctx, env: env).map(\.templateKey) == ["closeAllWeek"])
        #expect(ItemsEngine.counts(context: ctx) == before)          // 不扣章、不扣封
        #expect(BulletinEngine.posters(context: ctx, env: env).contains { $0.templateKey == "logDays" } == false)
        // 同一周再刷：撕掉的不回来；全撕了也不补
        try BulletinEngine.refreshIfNeeded(context: ctx, env: E4Test.env(now: E4Test.date(2026, 12, 2), keys: keys))
        #expect(E4Test.tasks(ctx).count == 1)
        try BulletinEngine.tear(taskID: try #require(E4Test.tasks(ctx).first).id, context: ctx)
        #expect(try BulletinEngine.refreshIfNeeded(context: ctx, env: E4Test.env(now: E4Test.date(2026, 12, 3), keys: keys)) == false)
        #expect(E4Test.tasks(ctx).isEmpty)
        // 撕不存在的 = 什么都不做
        try BulletinEngine.tear(taskID: UUID(), context: ctx)
        // 下周一照常出
        #expect(try BulletinEngine.refreshIfNeeded(context: ctx, env: E4Test.env(now: E4Test.date(2026, 12, 7, 9), keys: keys)))
        #expect(E4Test.tasks(ctx).count == 2)
    }

    @Test func switchOffKeepsTheSameTasksWeekToWeek() throws {
        let (container, ctx) = try E4Test.store()
        _ = container
        let keys = E4Test.Keys()
        // 从来没出过：开关关着也出第一批
        let mon = E4Test.date(2026, 11, 30, 9)
        #expect(try BulletinEngine.refreshIfNeeded(context: ctx, env: E4Test.env(now: mon, keys: keys, weeklyRefreshOn: false)))
        #expect(E4Test.tasks(ctx).map(\.templateKey).sorted() == ["closeAllWeek", "logDays"])
        // 下周一：不换新（W50 本该轮到「写一句」），原样抄到这一周，进度从这一周的数据算
        let nextMon = E4Test.date(2026, 12, 7, 9)
        E4Test.close(ctx, "2026-12-07")
        try ctx.save()
        let off = E4Test.env(now: nextMon, keys: keys, weeklyRefreshOn: false)
        #expect(try BulletinEngine.refreshIfNeeded(context: ctx, env: off))
        let tasks = BulletinEngine.tasks(context: ctx, env: off)
        #expect(tasks.map(\.templateKey) == ["closeAllWeek", "logDays"])
        #expect(tasks.allSatisfy { $0.weekKey == "2026-W50" && $0.doneAt == nil })
        #expect(tasks.first?.progress == 1)
        #expect(tasks.first?.rewardItemID == "snow")
        #expect(E4Test.tasks(ctx).count == 4)
    }

    // MARK: - 进度按数据重算

    @Test func progressFollowsTheDataUpAndDown() throws {
        let (container, ctx) = try E4Test.store()
        _ = container
        let keys = E4Test.Keys()
        let mon = E4Test.date(2026, 11, 23, 9)   // W48：轮到「给 10 张小票写一句」
        try BulletinEngine.refreshIfNeeded(context: ctx, env: E4Test.env(now: mon, keys: keys))
        let a = E4Test.receipt(ctx, E4Test.date(2026, 11, 23, 12), note: "和同事")
        E4Test.receipt(ctx, E4Test.date(2026, 11, 24, 8), merchant: "星巴克", note: "早上的拿铁")
        E4Test.receipt(ctx, E4Test.date(2026, 11, 24, 13), merchant: "TfL", note: "  ")          // 空白不算一句
        E4Test.receipt(ctx, E4Test.date(2026, 11, 25, 19), merchant: "阿明", note: "AA",
                       kind: .loanOut, source: ReceiptSource.keeper, splitSourceID: UUID())     // AA 欠条伴行不算一张
        E4Test.receipt(ctx, E4Test.date(2026, 11, 22, 12), note: "上周的")                       // 上一周
        E4Test.close(ctx, "2026-11-22")                                                          // 上一周
        E4Test.close(ctx, "2026-11-23")
        E4Test.close(ctx, "2026-11-24", at: E4Test.date(2026, 11, 25, 9), late: true)            // 补收的也算
        try ctx.save()
        let env = E4Test.env(now: E4Test.date(2026, 11, 25, 10), keys: keys)
        try BulletinEngine.recomputeProgress(context: ctx, env: env)
        var tasks = BulletinEngine.tasks(context: ctx, env: env)
        #expect(tasks.map(\.templateKey) == ["closeAllWeek", "noteReceipts"])
        #expect(tasks.map(\.progress) == [2, 2])
        // 删掉一张写了一句的 → 进度掉下来（按数据重算，不只增不减）
        ctx.delete(a)
        try ctx.save()
        try BulletinEngine.recomputeProgress(context: ctx, env: env)
        tasks = BulletinEngine.tasks(context: ctx, env: env)
        #expect(tasks.map(\.progress) == [2, 1])
        // 「这周记满 5 天」：有小票的天数
        let w49 = E4Test.date(2026, 11, 30, 9)
        try BulletinEngine.refreshIfNeeded(context: ctx, env: E4Test.env(now: w49, keys: keys))
        for d in [30] { E4Test.receipt(ctx, E4Test.date(2026, 11, d, 12)) }
        for d in [1, 1, 3] { E4Test.receipt(ctx, E4Test.date(2026, 12, d, 12)) }
        try ctx.save()
        let env49 = E4Test.env(now: E4Test.date(2026, 12, 3, 20), keys: keys)
        try BulletinEngine.recomputeProgress(context: ctx, env: env49)
        #expect(BulletinEngine.tasks(context: ctx, env: env49).first { $0.templateKey == "logDays" }?.progress == 3)
    }

    @Test func sevenClosesLightTheMonthsItemExactlyOnce() throws {
        let (container, ctx) = try E4Test.store()
        _ = container
        let keys = E4Test.Keys()
        try BulletinEngine.refreshIfNeeded(context: ctx, env: E4Test.env(now: E4Test.date(2026, 11, 30, 9), keys: keys))
        for d in ["2026-11-30", "2026-12-01", "2026-12-02", "2026-12-03", "2026-12-04", "2026-12-05"] { E4Test.close(ctx, d) }
        try ctx.save()
        let sat = E4Test.env(now: E4Test.date(2026, 12, 5, 23), keys: keys)
        try BulletinEngine.recomputeProgress(context: ctx, env: sat)
        #expect(BulletinEngine.tasks(context: ctx, env: sat).first?.progress == 6)
        #expect((E4Test.states(ctx)["snow"]?.litSegments ?? 0) == 0)

        let sunday = E4Test.close(ctx, "2026-12-06")
        try ctx.save()
        let sun = E4Test.env(now: E4Test.date(2026, 12, 6, 22, 10), keys: keys)
        BulletinEngine.handle(.dayClosed(sunday), context: ctx, env: sun)
        let close = try #require(BulletinEngine.tasks(context: ctx, env: sun).first)
        #expect(close.progress == 7)
        #expect(close.doneAt == sun.now)
        #expect(E4Test.states(ctx)["snow"]?.litSegments == 1)
        #expect(E4Test.records(ctx).last?.titleZh == "雪花灯亮了第 1 段")
        // 再重算 / 再来事件：不多亮
        try BulletinEngine.recomputeProgress(context: ctx, env: sun)
        BulletinEngine.handle(.awardsChanged, context: ctx, env: sun)
        BulletinEngine.handle(.dayClosed(sunday), context: ctx, env: sun)
        #expect(E4Test.states(ctx)["snow"]?.litSegments == 1)
        // 撤掉一天的收摊：进度跟着掉，奖励不收回、DONE 不撤
        ctx.delete(sunday)
        try ctx.save()
        BulletinEngine.handle(.dayReopened(dayKey: "2026-12-06"), context: ctx, env: sun)
        #expect(BulletinEngine.tasks(context: ctx, env: sun).first?.progress == 6)
        #expect(BulletinEngine.tasks(context: ctx, env: sun).first?.doneAt != nil)
        #expect(E4Test.states(ctx)["snow"]?.litSegments == 1)
    }

    @Test func lateSundayCloseOnMondayLightsLastMonthsItem() throws {
        let (container, ctx) = try E4Test.store()
        _ = container
        let keys = E4Test.Keys()
        // W22：5.25（周一）– 5.31（周日）；周日那天忘了收，6.1 周一补收
        try BulletinEngine.refreshIfNeeded(context: ctx, env: E4Test.env(now: E4Test.date(2026, 5, 25, 9), keys: keys))
        for d in 25...30 { E4Test.close(ctx, String(format: "2026-05-%02d", d)) }
        try ctx.save()
        let jun1 = E4Test.env(now: E4Test.date(2026, 6, 1, 9), keys: keys)
        try BulletinEngine.refreshIfNeeded(context: ctx, env: jun1)          // 新的一周 W23、六月那件（咖啡桌）上天
        let late = E4Test.close(ctx, "2026-05-31", at: jun1.now, late: true)
        try ctx.save()
        BulletinEngine.handle(.dayClosed(late), context: ctx, env: jun1)
        let w22 = E4Test.tasks(ctx).first { $0.weekKey == "2026-W22" && $0.templateKey == "closeAllWeek" }
        #expect(w22?.progress == 7)
        #expect(w22?.doneAt != nil)
        let umbrellas = E4Test.states(ctx)["umbrellas"]
        #expect(umbrellas?.monthKey == "2026-05")
        #expect(umbrellas?.litSegments == 1)
        #expect(E4Test.states(ctx)["table"]?.litSegments == 0)
        #expect(E4Test.states(ctx)["table"]?.slot == "sky")
    }

    // MARK: - 整块板（09 屏）

    @Test func postersMatchScreen09WithPower() throws {
        let (container, ctx) = try E4Test.seeded()
        _ = container
        try MockupFixture.seedPowerPlan(context: ctx)
        let env = E4Test.env(now: nov24, keys: E4Test.Keys(lastWeek: "2026-W48"))
        let posters = BulletinEngine.posters(context: ctx, env: env)
        #expect(posters.map(\.templateKey) == ["todayLog", "todayClose", "holdPower", "closeAllWeek", "noteReceipts", "ai"])
        #expect(posters.map { $0.whenLabel(lang: "zh-Hans") } == ["今日", "今日", "本月", "本周", "本周", "本周"])
        #expect(posters.map { $0.whenLabel(lang: "en") } == ["TODAY", "TODAY", "MONTH", "WEEK", "WEEK", "WEEK"])
        #expect(posters.map { $0.statusLabel(lang: "zh-Hans") } == ["DONE", "OPEN", "OPEN", "OPEN", "OPEN", "掌柜出题"])
        #expect(posters.last?.statusLabel(lang: "en") == "KEEPER'S PICK")
        #expect(posters.map(\.canTear) == [false, false, false, true, true, true])

        // 每张：题目 / 说明 / 奖励 / 右下角，中英逐字
        let rows: [(String, String, String, String, String, String, String, String)] = [
            ("记今天的小票", "Log today's receipts", "3 张 · 记了就算，花多少不管", "3 so far · logging counts, spending doesn't",
             "+3 章 · 已盖", "+3 stamps · done", "", ""),
            ("收摊", "Close up", "22:00–24:00 打日结单 · 没花钱也收", "22:00–24:00: day close · even on a no-spend day",
             "+1 封", "+1 seal", "到 24:00", "until 24:00"),
            ("守住本月电力", "Hold this month's power", "剩 £318 · 11.30 结算 · 设了电力才有这题",
             "£318 left · settles 11.30 · only if you set power", "奖：月结单盖「守」章", "Prize: HELD seal",
             "只在月结单上", "on the statement"),
            ("七天都收摊", "Close up all seven days", "5 / 7 · 补收的也算 · 周日结算", "5 / 7 · late closes count · settles Sunday",
             "奖：灯串亮第 3 段", "Prize: lights, part 3", "11 月 · 2 / 4", "Nov · 2 / 4"),
            ("给 10 张小票写一句", "Add a note to 10 receipts", "6 / 10 · 写了一句的小票以后好找",
             "6 / 10 · receipts with notes are easier to find", "每张 +1 章", "+1 stamp each",
             "1,600 章 → 唱片", "1,600 stamps → Records"),
            ("补上没写店名的 3 张", "Add the place to 3 receipts", "1 / 3 · 上周有 3 张小票只有金额，所以出这题",
             "1 / 3 · last week 3 receipts had only an amount, hence this one",
             "写清楚了 · 不扣不加", "Books clear · nothing added or taken",   // 补店名不盖章，奖励句改成事实（总控 11-09）
             "还差 282 章", "282 stamps to go"),
        ]
        for (p, r) in zip(posters, rows) {
            let got = [p.title(lang: "zh-Hans"), p.title(lang: "en"), p.detail(lang: "zh-Hans"), p.detail(lang: "en"),
                       p.reward(lang: "zh-Hans"), p.reward(lang: "en"), p.prize(lang: "zh-Hans"), p.prize(lang: "en")]
            let want = [r.0, r.1, r.2, r.3, r.4, r.5, r.6, r.7]
            if got != want { Issue.record("poster \(p.templateKey): \(got)") }
        }
        // 进度条：100 / 无 / 80（第 24 天 / 30 天）/ 71 / 60 / 33（稿图 pct）
        #expect(posters[0].fraction == 1)
        #expect(posters[1].fraction == nil)
        #expect(posters[2].fraction == 0.8)
        #expect(posters.dropFirst(3).map { Int(($0.fraction ?? 0) * 100) } == [71, 60, 33])
        #expect(posters[0].isDone)
    }

    @Test func powerTaskOnlyWithPower() throws {
        let (container, ctx) = try E4Test.seeded()
        _ = container
        let env = E4Test.env(now: nov24, keys: E4Test.Keys(lastWeek: "2026-W48"))
        // 01 看看派：没有电力那张
        var posters = BulletinEngine.posters(context: ctx, env: env)
        #expect(posters.count == 5)
        #expect(posters.contains { $0.templateKey == "holdPower" } == false)
        // 设了：有；撤了：没了
        try MockupFixture.seedPowerPlan(context: ctx)
        #expect(BulletinEngine.posters(context: ctx, env: env).contains { $0.templateKey == "holdPower" })
        let plan = try #require((try ctx.fetch(FetchDescriptor<PowerPlan>())).first { $0.periodKey == "2026-11" })
        plan.removedAt = nov24
        try ctx.save()
        #expect(BulletinEngine.posters(context: ctx, env: env).contains { $0.templateKey == "holdPower" } == false)
        // 用完了：写「多出」，不写「超支」
        plan.removedAt = nil
        plan.amount = 800
        try ctx.save()
        posters = BulletinEngine.posters(context: ctx, env: env)
        let power = try #require(posters.first { $0.templateKey == "holdPower" })
        #expect(power.detail(lang: "zh-Hans") == "多出 £82 · 11.30 结算 · 设了电力才有这题")
        #expect(power.detail(lang: "en") == "£82 over · settles 11.30 · only if you set power")
        // 结账日 20 号：按本期（11.20 起）找计划
        let env20 = E4Test.env(now: nov24, keys: E4Test.Keys(lastWeek: "2026-W48"), billingDay: 20)
        #expect(BulletinEngine.currentPeriod(env: env20).key == "2026-11-20")
        #expect(BulletinEngine.posters(context: ctx, env: env20).contains { $0.templateKey == "holdPower" } == false)
        ctx.insert(PowerPlan(periodKey: "2026-11-20", currencyCode: "GBP", amount: 1200, setAt: nov24))
        try ctx.save()
        let p20 = try #require(BulletinEngine.posters(context: ctx, env: env20).first { $0.templateKey == "holdPower" })
        #expect(p20.detail(lang: "zh-Hans") == "剩 £995 · 12.19 结算 · 设了电力才有这题")
    }

    @Test func fixtureRefreshKeepsTheStoredBatch() throws {
        let (container, ctx) = try E4Test.seeded()
        _ = container
        let keys = E4Test.Keys(lastWeek: "2026-W48")
        #expect(try BulletinEngine.refreshIfNeeded(context: ctx, env: E4Test.env(now: nov24, keys: keys)) == false)
        let tasks = BulletinEngine.tasks(context: ctx, env: E4Test.env(now: nov24, keys: keys))
        #expect(tasks.map(\.templateKey) == ["closeAllWeek", "noteReceipts", "ai"])
        #expect(tasks.map(\.progress) == [5, 6, 1])   // 稿图的数原样留着（refresh 不重算已有批次）
    }

    @Test func recomputeOnTheFixtureFollowsItsData() throws {
        let (container, ctx) = try E4Test.seeded()
        _ = container
        let env = E4Test.env(now: nov24, keys: E4Test.Keys(lastWeek: "2026-W48"))
        try BulletinEngine.recomputeProgress(context: ctx, env: env)
        let tasks = BulletinEngine.tasks(context: ctx, env: env)
        // W48 到今天：11.23 没收摊、11.24 还没收 → 0 / 7；写了一句的店里 / 钱庄小票按数据数；上周没有只有金额的 → AI 题 3 / 3
        let week = try #require(BulletinEngine.weekRange(weekKey: "2026-W48"))
        let noted = BulletinEngine.receipts(in: week, context: ctx).filter { TransactionManager.normalizedNote($0.note) != nil }.count
        #expect(tasks.map(\.progress) == [0, noted, 3])
        #expect(noted == 5)   // 11.24 三张 + 11.23 Nando's「和同事」+ 11.23 Sam「转账收到了」（钱庄的行也盖章）
        #expect(tasks.last?.doneAt == nov24)
    }

    // MARK: - AI 题

    @Test func aiTaskNeedsTheModelAndLastWeeksData() async throws {
        let (container, ctx) = try E4Test.store()
        _ = container
        let keys = E4Test.Keys()
        let wed = E4Test.date(2026, 11, 25, 10)   // W48；上一周 W47 = 11.16 – 11.22
        try BulletinEngine.refreshIfNeeded(context: ctx, env: E4Test.env(now: wed, keys: keys))
        let blank1 = E4Test.receipt(ctx, E4Test.date(2026, 11, 17, 12), merchant: "")
        E4Test.receipt(ctx, E4Test.date(2026, 11, 19, 12), merchant: "  ")
        E4Test.receipt(ctx, E4Test.date(2026, 11, 20, 12), merchant: "Pret")
        E4Test.receipt(ctx, E4Test.date(2026, 11, 21, 12), merchant: "", kind: .income)   // 钱庄的行不算
        try ctx.save()

        // 模型不可用 → nil，不入表，不问模型
        let off = E4Test.env(now: wed, keys: keys, model: false, phrase: "x")
        #expect(await BulletinEngine.aiTask(context: ctx, env: off) == nil)
        #expect(keys.phraseCalls == 0)
        #expect(E4Test.tasks(ctx).filter(\.isAI).isEmpty)

        // 可用 → 出「补上没写店名的 2 张」，理由用模型那句（中文），英文落原句
        let on = E4Test.env(now: wed, keys: keys, model: true, phrase: "「上周两张只写了金额，补个店名吧」")
        let task = try #require(await BulletinEngine.aiTask(context: ctx, env: on))
        #expect(task.isAI)
        #expect(task.templateKey == "ai")
        #expect(task.weekKey == "2026-W48")
        #expect(task.goal == 2)
        #expect(task.progress == 0)
        #expect(task.titleZh == "补上没写店名的 2 张")
        #expect(task.titleEn == "Add the place to 2 receipts")
        #expect(task.detailZh == "上周两张只写了金额，补个店名吧")
        #expect(task.detailEn == "last week 2 receipts had only an amount, hence this one")
        #expect(keys.aiWeek == "2026-W48")
        // 再调：返回同一行，不问模型、不重复出
        #expect(await BulletinEngine.aiTask(context: ctx, env: on)?.id == task.id)
        #expect(keys.phraseCalls == 1)
        #expect(BulletinEngine.tasks(context: ctx, env: on).map(\.templateKey) == ["closeAllWeek", "noteReceipts", "ai"])
        // 补上一张的店名 → 1 / 2
        blank1.merchant = "Costa"
        try ctx.save()
        BulletinEngine.handle(.receiptPatched(blank1), context: ctx, env: on)
        #expect(E4Test.tasks(ctx).first { $0.isAI }?.progress == 1)
        // 撕掉：这一周不再出
        try BulletinEngine.tear(taskID: task.id, context: ctx)
        #expect(await BulletinEngine.aiTask(context: ctx, env: on) == nil)
        #expect(E4Test.tasks(ctx).filter(\.isAI).isEmpty)
    }

    @Test func aiPhraseIsCheckedBeforeUse() async throws {
        #expect(BulletinAI.validated("  “补个店名就齐了”  ", lang: "zh-Hans") == "补个店名就齐了")
        #expect(BulletinAI.validated("你又忘了写店名", lang: "zh-Hans") == nil)               // 禁用词「又」
        #expect(BulletinAI.validated("上周超支了", lang: "zh-Hans") == nil)
        #expect(BulletinAI.validated("花了 £30 没写店名", lang: "zh-Hans") == nil)            // 不谈钱
        #expect(BulletinAI.validated(String(repeating: "写", count: 31), lang: "zh-Hans") == nil)
        #expect(BulletinAI.validated("two lines\nhere", lang: "en") == nil)
        #expect(BulletinAI.validated("Stay on budget", lang: "en") == nil)
        #expect(BulletinAI.validated(nil, lang: "en") == nil)
        #expect(BulletinAI.validated("Three receipts lost their names.", lang: "en") == "Three receipts lost their names.")

        // 模型那句不合格 → 落模板原句
        let (container, ctx) = try E4Test.store()
        _ = container
        let keys = E4Test.Keys()
        let wed = E4Test.date(2026, 11, 25, 10)
        E4Test.receipt(ctx, E4Test.date(2026, 11, 18, 12), merchant: "")
        try ctx.save()
        let env = E4Test.env(now: wed, keys: keys, model: true, phrase: "你又忘了")
        let task = try #require(await BulletinEngine.aiTask(context: ctx, env: env))
        #expect(task.detailZh == "上周有 1 张小票只有金额，所以出这题")
        #expect(task.titleEn == "Add the place to 1 receipt")
        // 上周没有只有金额的小票 → 不出
        let (c2, ctx2) = try E4Test.store()
        _ = c2
        #expect(await BulletinEngine.aiTask(context: ctx2, env: E4Test.env(now: wed, keys: E4Test.Keys(), model: true)) == nil)
    }

    // MARK: - 事件

    @Test func handleRecomputesOnLedgerEventsOnly() throws {
        let (container, ctx) = try E4Test.store()
        _ = container
        let keys = E4Test.Keys()
        let mon = E4Test.date(2026, 11, 23, 9)
        try BulletinEngine.refreshIfNeeded(context: ctx, env: E4Test.env(now: mon, keys: keys))
        let dc = E4Test.close(ctx, "2026-11-23")
        let tx = E4Test.receipt(ctx, E4Test.date(2026, 11, 23, 12), note: "写了一句")
        try ctx.save()
        let env = E4Test.env(now: E4Test.date(2026, 11, 23, 22, 30), keys: keys)
        BulletinEngine.handle(.powerChanged, context: ctx, env: env)
        #expect(BulletinEngine.tasks(context: ctx, env: env).map(\.progress) == [0, 0])
        BulletinEngine.handle(.dayClosed(dc), context: ctx, env: env)
        #expect(BulletinEngine.tasks(context: ctx, env: env).map(\.progress) == [1, 1])
        ctx.delete(tx)
        try ctx.save()
        BulletinEngine.handle(.receiptDeleted(id: UUID()), context: ctx, env: env)
        #expect(BulletinEngine.tasks(context: ctx, env: env).map(\.progress) == [1, 0])
    }
}
