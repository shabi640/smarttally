//
//  SettingsScreensTests.swift
//  financeTests · v7 屏幕组 U7（设置）
//
//  简报「单测」：设置页小字拼接（中英，对稿图 16 / 16b 的原句）、关于页诊断文本、电力芯片生成（含掌柜算的）、结账日单子行数；
//  另钉：数字键盘输入、币种表、改结账日后电力带到新的一期（E1-NOTES ⑤-10）、开关 / 主币种改完发 settingsChanged。
//  全部挂 `.v7Serial`（StreetClock / StreetSettings / StreetEvents 是进程级全局）。稿图那一刻：2026-11-24 09:41、结账日 1 号、GBP。
//

import Testing
import Foundation
import SwiftData
@testable import finance

// MARK: - 世界

@MainActor
final class U7World {
    let container: ModelContainer
    let ctx: ModelContext

    private let savedNow: () -> Date
    private let savedBillingDay: Int
    private let savedHome: String
    private let savedFirstOpen: Date?
    private let savedRenew: Date?
    private let savedToggles: [SettingsToggle: Bool]

    init(fixture: Bool = true, lang: String = "zh-Hans", power: Bool = true) throws {
        container = try SharedModelContainer.makeInMemoryContainer()
        ctx = ModelContext(container)
        savedNow = StreetClock.now
        savedBillingDay = StreetSettings.billingDay
        savedHome = StreetSettings.homeCurrency
        savedFirstOpen = StreetSettings.firstOpenAt
        savedRenew = PowerEngine.lastRenewCheckAt
        savedToggles = SettingsToggle.snapshot()
        let pinned = MockupFixture.now
        StreetClock.now = { pinned }
        StreetSettings.billingDay = 1
        StreetSettings.homeCurrency = "GBP"
        StreetSettings.firstOpenAt = MockupFixture.firstOpenAt
        PowerEngine.lastRenewCheckAt = nil
        StreetEvents.reset()
        if fixture {
            try MockupFixture.seed(into: ctx, lang: lang)
            if power { try MockupFixture.seedPowerPlan(context: ctx) }
        }
    }

    func tearDown() {
        StreetClock.now = savedNow
        StreetSettings.billingDay = savedBillingDay
        StreetSettings.homeCurrency = savedHome
        StreetSettings.firstOpenAt = savedFirstOpen
        PowerEngine.lastRenewCheckAt = savedRenew
        StreetSettings.closeReminderOn = savedToggles[.closeReminder] ?? true
        StreetSettings.boardWeeklyRefreshOn = savedToggles[.boardWeekly] ?? true
        StreetSettings.soundOn = savedToggles[.sound] ?? true
        StreetSettings.locationOnReceipts = savedToggles[.location] ?? true
        StreetSettings.lateEntryStamps = savedToggles[.lateStamps] ?? true
        StreetEvents.reset()
    }

    static let about = AboutInfo(version: "1.0", build: "7", minimumOS: "27", builtYear: 2026, builtMonth: 11)
}

/// 收事件的盒子。
@MainActor
final class U7EventLog {
    var keys: [String] = []
    var powerChanged = 0
}

@Suite(.v7Serial)
struct SettingsScreensTests {

    // MARK: - 16 / 16b 小字（稿图原句）

    @Test @MainActor
    func settingsSummaryMatchesMockupZh() throws {
        let w = try U7World(lang: "zh-Hans")
        defer { w.tearDown() }
        let s = SettingsSummary.make(SettingsFacts.collect(context: w.ctx, lang: "zh-Hans", bundle: U7World.about), lang: "zh-Hans")
        #expect(s.itemsSmall == "6 个位置 · 有了 11 / 32 · 换着挂")
        #expect(s.powerSmall == "£1,200 · 不含房租和订阅 · 不设就只看花了多少")
        #expect(s.powerValue == "£1,200")
        #expect(s.limitsSmall == "2 家定了 · 咖啡 £120 · 买买 £150 · 其他没定，一样记")
        #expect(s.limitsValue == "2 / 10")
        #expect(s.limitTargetShopID != nil)
        // 稿图原句「电费 62」：夹具那条账单现在就叫「电费」（用户 11-09：原型里的真公司名不能当设计）
        #expect(s.billsSmall == "房租 1,200 · 6 号 / Netflix 15.99 · 6 号 / 电费 62 · 24 号 先问我 / Spotify 停了")
        #expect(s.billsValue == "3 条")
        #expect(s.periodSmall == "现在 1 号 · 自然月 · 发薪日 20 号的人改成 20 号，电力也从那天算")
        #expect(s.periodValue == "1 号")
        #expect(s.shopsLabel == "店 · 9 家 + 1 家自己开的")
        #expect(s.shopsValue == "10 家")
        #expect(s.currencyLabel == "主币种 · 英镑街")
        #expect(s.currencySmall == "别的币种各自一条街，永远不相加 · 日元街 1 条")
        #expect(s.currencyValue == "GBP")
        #expect(s.bankSmall == "工资 20 号自动进 · 金库 £2,150 · 5 张欠条；都不算花掉、不进电力")
        #expect(s.bankValue == "3 个柜台")
        #expect(s.rulesSmall == "星巴克 → 咖啡铺这类 · 掌柜学的 17 条 · 你定的 6 条")
        #expect(s.rulesValue == "23 条")
        #expect(s.historyValue == "20 条")
        #expect(s.guideValue == "4 步")
        #expect(s.widgetsValue == "6 种")   // 加了本月已花
        #expect(s.aboutSmall == "版本 1.0 (7) · 隐私政策 · 条款 · 评分 · 反馈 · 开源许可")
        #expect(s.aboutValue == "1.0")
    }

    @Test @MainActor
    func settingsSummaryMatchesMockupEn() throws {
        let w = try U7World(lang: "en")
        defer { w.tearDown() }
        let s = SettingsSummary.make(SettingsFacts.collect(context: w.ctx, lang: "en", bundle: U7World.about), lang: "en")
        #expect(s.itemsSmall == "6 spots · own 11 / 32 · swap any time")
        #expect(s.powerSmall == "£1,200 · excludes rent and subs · unset = just watch")
        #expect(s.limitsSmall == "2 set · Coffee £120 · Shopping £150 · others unset, logged the same")
        #expect(s.billsSmall == "Rent 1,200 · 6th / Netflix 15.99 · 6th / Electricity 62 · 24th ask me / Spotify paused")
        #expect(s.billsValue == "3")
        #expect(s.periodSmall == "Now the 1st · calendar month · paid on the 20th? Switch to the 20th and power restarts that day")
        #expect(s.periodValue == "1st")
        #expect(s.shopsLabel == "Shops · 9 + 1 of your own")
        #expect(s.shopsValue == "10 shops")
        #expect(s.currencyLabel == "Main currency · £ street")
        #expect(s.currencySmall == "Each currency is its own street, never summed · 1 yen street")
        #expect(s.bankSmall == "Salary in on the 20th · vault £2,150 · 5 IOUs; none count as spending or power")
        #expect(s.bankValue == "3 counters")
        #expect(s.rulesSmall == "e.g. Starbucks → Coffee · 17 learned · 6 set by you")
        #expect(s.rulesValue == "23")
        #expect(s.historyValue == "20")
        #expect(s.guideValue == "4 steps")
        #expect(s.widgetsValue == "6 kinds")
        #expect(s.aboutSmall == "Version 1.0 (7) · privacy · terms · rate · feedback · licences")
    }

    @Test
    func settingsCopyVariants() {
        // 看看派
        #expect(SettingsCopy.powerSmall(amount: nil, currency: "GBP", lang: "zh-Hans") == "没设 · 不含房租和订阅 · 不设就只看花了多少")
        #expect(SettingsCopy.powerValue(amount: nil, currency: "GBP", lang: "zh-Hans") == "没设")
        #expect(SettingsCopy.powerValue(amount: nil, currency: "GBP", lang: "en") == "Off")
        // 额度：一家没定 / 全定了 / 超过三家
        #expect(SettingsCopy.limitsSmall([], openShops: 10, lang: "zh-Hans") == "还没定 · 进店页就能定，不定一样记")
        let one = SettingsFacts.Limit(shopID: UUID(), name: "咖啡", amount: 120, currency: "GBP")
        #expect(SettingsCopy.limitsSmall([one], openShops: 1, lang: "zh-Hans") == "1 家定了 · 咖啡 £120")
        let four = (0..<4).map { (i: Int) -> SettingsFacts.Limit in
            SettingsFacts.Limit(shopID: UUID(), name: "S\(i)", amount: 100, currency: "GBP")
        }
        #expect(SettingsCopy.limitsSmall(four, openShops: 9, lang: "en") == "4 set · S0 £100 · S1 £100 · S2 £100 · … · others unset, logged the same")
        // 固定账单：没有 / 超过四条 / 外币带符号 / 月底
        #expect(SettingsCopy.billsSmall([], home: "GBP", lang: "zh-Hans") == "还没有 · 房租、订阅这类每月固定的放这儿")
        let five = (1...5).map { (i: Int) -> SettingsFacts.Bill in
            SettingsFacts.Bill(name: "B\(i)", amount: 10, currency: "GBP", day: i, askFirst: false, isActive: true)
        }
        #expect(SettingsCopy.billsSmall(five, home: "GBP", lang: "zh-Hans") == "B1 10 · 1 号 / B2 10 · 2 号 / B3 10 · 3 号 / B4 10 · 4 号 / …")
        let yen = SettingsFacts.Bill(name: "NHK", amount: 1100, currency: "JPY", day: 31, askFirst: false, isActive: true)
        #expect(SettingsCopy.billsSmall([yen], home: "GBP", lang: "en") == "NHK ¥1,100 · month end")
        // 结账日：发薪日那天 / 月底 / 没有发薪日 / 自己选
        #expect(SettingsCopy.periodSmall(billingDay: 20, payday: 20, lang: "zh-Hans") == "现在 20 号 · 发薪日 · 电力从那天重新满")
        #expect(SettingsCopy.periodSmall(billingDay: 31, payday: 20, lang: "zh-Hans") == "现在月底 · 每月最后一天起 · 电力从那天重新满")
        #expect(SettingsCopy.periodSmall(billingDay: 1, payday: nil, lang: "en") == "Now the 1st · calendar month · switch to payday and power restarts that day")
        #expect(SettingsCopy.periodSmall(billingDay: 15, payday: 20, lang: "en") == "Now the 15th · power refills that day")
        #expect(SettingsCopy.dayValue(31, lang: "zh-Hans") == "月底")
        #expect(SettingsCopy.dayValue(22, lang: "en") == "22nd")
        // 店、街、钱庄、规则
        #expect(SettingsCopy.shopsLabel(defaults: 9, own: 0, lang: "zh-Hans") == "店 · 9 家")
        #expect(SettingsCopy.shopsValue(1, lang: "en") == "1 shop")
        #expect(SettingsCopy.currencySmall(others: [], lang: "zh-Hans") == "别的币种各自一条街，永远不相加")
        #expect(SettingsCopy.currencySmall(others: ["JPY", "USD"], lang: "zh-Hans") == "别的币种各自一条街，永远不相加 · 日元街、美元街 2 条")
        #expect(SettingsCopy.currencySmall(others: ["JPY", "USD"], lang: "en") == "Each currency is its own street, never summed · 2 streets: yen, dollar")
        #expect(SettingsCopy.bankSmall(salaryDay: nil, salaryAskFirst: false, vault: 0, currency: "GBP", iouCount: 0, lang: "zh-Hans")
                == "金库 £0 · 没有欠条；都不算花掉、不进电力")
        #expect(SettingsCopy.bankSmall(salaryDay: nil, salaryAskFirst: false, vault: 0, currency: "GBP", iouCount: 1, lang: "en")
                == "Vault £0 · 1 IOU; none count as spending or power")
        #expect(SettingsCopy.rulesSmall(example: nil, learned: 0, mine: 0, lang: "zh-Hans") == "还没有 · 记几笔掌柜就学会")
        // 一律没有百分比
        let all = [SettingsCopy.powerSmall(amount: 1200, currency: "GBP", lang: "zh-Hans"),
                   SettingsCopy.limitsSmall(four, openShops: 9, lang: "zh-Hans"),
                   SettingsCopy.bankSmall(salaryDay: 20, salaryAskFirst: false, vault: 2150, currency: "GBP", iouCount: 5, lang: "zh-Hans")]
        #expect(all.allSatisfy { !$0.contains("%") })
    }

    // MARK: - 61 电力芯片

    @Test
    func powerChipsWithCurrentAndSuggestion() {
        let zh = PowerChips.make(current: 1200, suggestion: 1540, currency: "GBP", lang: "zh-Hans")
        #expect(zh.map(\.title) == ["£1,000", "£1,200 · 现在", "£1,500", "£1,540 · 掌柜算的", "不要电力"])
        #expect(zh.map(\.kind) == [.preset, .current, .preset, .suggested, .off])
        let en = PowerChips.make(current: 1200, suggestion: 1540, currency: "GBP", lang: "en")
        #expect(en.map(\.title) == ["£1,000", "£1,200 · now", "£1,500", "£1,540 · Keeper's maths", "No power"])
        // 掌柜算的和档位撞数：并进那一枚
        let merged = PowerChips.make(current: 1200, suggestion: 1500, currency: "GBP", lang: "zh-Hans")
        #expect(merged.map(\.title) == ["£1,000", "£1,200 · 现在", "£1,500 · 掌柜算的", "不要电力"])
        // 掌柜算的 = 现在：不重复
        let same = PowerChips.make(current: 1540, suggestion: 1540, currency: "GBP", lang: "zh-Hans")
        #expect(same.map(\.title) == ["£1,500", "£1,540 · 现在", "£2,000", "不要电力"])
        // 看看派：没有「不要电力」，中间那枚是掌柜算的
        let watching = PowerChips.make(current: nil, suggestion: 1540, currency: "GBP", lang: "zh-Hans")
        #expect(watching.map(\.title) == ["£1,500", "£1,540 · 掌柜算的", "£2,000"])
        // 什么都没有：不给凭空的数
        #expect(PowerChips.make(current: nil, suggestion: nil, currency: "GBP", lang: "zh-Hans").isEmpty)
        // 档距
        #expect(PowerChips.step(for: 1200) == 500)
        #expect(PowerChips.step(for: 800) == 100)
        #expect(PowerChips.step(for: 6000) == 1000)
        #expect(PowerChips.step(for: 150_000) == 50_000)
    }

    @Test @MainActor
    func powerSheetCopyFromFixture() throws {
        let w = try U7World(lang: "zh-Hans")
        defer { w.tearDown() }
        let s = try #require(PowerEngine.suggestionBreakdown(context: w.ctx))
        #expect(s.amount == 1540)
        let lines = PowerCopy.lines(s, lang: "zh-Hans")
        #expect(lines.count == 3)
        #expect(lines[0].0 == "掌柜算的")
        // 稿图 61 原句：工资优先（10 月的利息 £4 不进算式）、不带余地；3,200 − 1,277.99 − 300 = 1,622.01 → £1,622
        #expect(lines[0].1 == "工资 3,200 − 固定账单 1,278 − 存 300 = £1,622")
        #expect(PowerCopy.lines(s, lang: "en")[0].1 == "salary 3,200 − fixed bills 1,278 − savings 300 = £1,622")
        #expect(abs(s.plainAmount - 1622.01) < 0.005)
        #expect(lines[1].1 == "月结单盖「守」章 · 街上什么都不变")
        #expect(lines[2].1 == "什么都不扣 · 街只是暗一下")
        #expect(PowerCopy.sub(current: 1200, example: 1540, currency: "GBP", lang: "zh-Hans")
                == "现在 £1,200 · 不含房租订阅 · 按店额度不受影响 · 跟掌柜说「这个月电力 1200」是同一件事")
        #expect(PowerCopy.sub(current: 1200, example: nil, currency: "GBP", lang: "en")
                == "Now £1,200 · excludes rent and subs · shop limits unaffected · same as telling the Keeper \"power 1200 this month\"")
        #expect(PowerCopy.confirm(amount: 1200, off: false, currency: "GBP", lang: "zh-Hans") == "就 £1,200 · 通电")
        #expect(PowerCopy.confirm(amount: 1200, off: false, currency: "GBP", lang: "en") == "£1,200 · power on")
        #expect(PowerCopy.confirm(amount: nil, off: true, currency: "GBP", lang: "zh-Hans") == "撤掉电力")
        #expect(PowerCopy.boxCurrency("GBP", lang: "zh-Hans") == "£ GBP / 月")
        #expect(PowerCopy.lines(nil, lang: "en")[0].1 == "no income last period yet · log your pay and I'll work it out")
    }

    @Test
    func amountInputBehavesLikeTheKeypad() {
        var a = PowerAmountInput(fractionDigits: 2)
        #expect(a.display == nil)
        for d in [1, 2, 0, 0] { a.apply(.digit(d)) }
        #expect(a.display == "1,200")
        #expect(a.value == 1200)
        a.apply(.dot); a.apply(.digit(5)); a.apply(.digit(0)); a.apply(.digit(9))
        #expect(a.display == "1,200.50")
        a.apply(.dot)
        #expect(a.display == "1,200.50")
        a.apply(.delete); a.apply(.delete)
        #expect(a.display == "1,200.")
        #expect(a.value == 1200)
        // 前导 0
        var z = PowerAmountInput(fractionDigits: 2)
        z.apply(.digit(0)); z.apply(.digit(5))
        #expect(z.display == "5")
        var d = PowerAmountInput(fractionDigits: 2)
        d.apply(.dot); d.apply(.digit(5))
        #expect(d.display == "0.5")
        // 日元没有小数点
        var y = PowerAmountInput(fractionDigits: 0)
        y.apply(.digit(9)); y.apply(.dot); y.apply(.digit(8))
        #expect(y.display == "98")
        // 整数位上限
        var big = PowerAmountInput(fractionDigits: 2)
        for _ in 0..<12 { big.apply(.digit(9)) }
        #expect(big.display == "999,999,999")
        // 从金额开始
        #expect(PowerAmountInput(amount: 1200, fractionDigits: 2).display == "1,200")
        #expect(PowerAmountInput(amount: 15.99, fractionDigits: 2).display == "15.99")
        #expect(PowerAmountInput(amount: 0.5, fractionDigits: 2).display == "0.5")
        #expect(PowerAmountInput(fractionDigits: 2).value == nil)
    }

    // MARK: - 62 结账日

    @Test @MainActor
    func periodSheetListHasSixRows() throws {
        let w = try U7World(lang: "zh-Hans")
        defer { w.tearDown() }
        let rows = PeriodEngine.affectedRows(byChangingBillingDayTo: 20, lang: "zh-Hans", context: w.ctx)
        #expect(rows.count == 6)
        #expect(rows.map(\.key) == ["这期", "月结单", "电力", "账本", "不跟着变的", "改了"])
        #expect(rows[0].value == "11.20 → 12.19 · 今天第 5 天")
        #expect(rows[2].value == "发薪日那天重新满 · 本期剩 £995")
        let payday = PeriodEngine.paydayAnchorDay(context: w.ctx)
        #expect(payday == 20)
        #expect(PeriodCopy.initialSelection(current: 1, payday: payday) == 20)
        #expect(PeriodCopy.initialSelection(current: 15, payday: payday) == 15)
        #expect(PeriodCopy.chips(payday: payday, lang: "zh-Hans").map(\.title) == ["1 号 · 自然月", "20 号 · 发薪日", "月底", "自己选 ↓"])
        #expect(PeriodCopy.chips(payday: payday, lang: "en").map(\.title) == ["1st · calendar", "20th · payday", "Month end", "pick ↓"])
        #expect(PeriodCopy.chips(payday: nil, lang: "zh-Hans").count == 3)
        #expect(PeriodCopy.sub(current: 1, payday: 20, lang: "zh-Hans") == "现在 1 号 · 自然月 · 发薪日 20 号的人常改成 20 号")
        #expect(PeriodCopy.sub(current: 1, payday: 20, lang: "en") == "Now the 1st · calendar month · people paid on the 20th often pick the 20th")
        #expect(PeriodCopy.confirm(selection: 20, payday: 20, lang: "zh-Hans") == "就 20 号 · 发薪日")
        #expect(PeriodCopy.confirm(selection: 20, payday: 20, lang: "en") == "The 20th · payday")
        #expect(PeriodCopy.confirm(selection: 31, payday: 20, lang: "zh-Hans") == "就月底")
        #expect(PeriodCopy.confirm(selection: 1, payday: 20, lang: "zh-Hans") == "就 1 号 · 自然月")
        #expect(PeriodCopy.selectedChip(selection: 20, payday: 20, custom: false) == PeriodCopy.paydayID)
        #expect(PeriodCopy.selectedChip(selection: 31, payday: 20, custom: false) == PeriodCopy.monthEndID)
        #expect(PeriodCopy.selectedChip(selection: 15, payday: 20, custom: false) == PeriodCopy.customID)
        #expect(PeriodCopy.selectedChip(selection: 1, payday: 20, custom: true) == PeriodCopy.customID)
    }

    @Test @MainActor
    func changingBillingDayCarriesPowerToTheNewPeriod() throws {
        let w = try U7World(lang: "zh-Hans")
        defer { w.tearDown() }
        let log = U7EventLog()
        StreetEvents.on { e, _ in if case .powerChanged = e { log.powerChanged += 1 } }
        let before = try #require(PowerEngine.currentPlan(context: w.ctx).map(PowerEngine.CarriedPlan.init))
        #expect(before.amount == 1200)
        let record = try #require(try PeriodEngine.setBillingDay(20, context: w.ctx))
        #expect(StreetSettings.billingDay == 20)
        // 换了期键：不带的话街上掉回看看派
        #expect(PowerEngine.currentPlan(context: w.ctx) == nil)
        let carried = try #require(PowerEngine.carryOverAfterBillingDayChange(from: before, context: w.ctx))
        #expect(carried.periodKey == "2026-11-20")
        #expect(carried.amount == 1200)
        #expect(log.powerChanged == 1)
        let status = try #require(PowerEngine.status(context: w.ctx))
        #expect(Int(status.left.rounded()) == 995)
        // 再调一次不重复写
        _ = PowerEngine.carryOverAfterBillingDayChange(from: before, context: w.ctx)
        #expect(PowerEngine.plans(periodKey: "2026-11-20", context: w.ctx).count == 1)
        #expect(log.powerChanged == 1)
        // 撤销改结账日：回到 1 号，原来那条还在
        try HistoryEngine.undo(record, context: w.ctx)
        #expect(StreetSettings.billingDay == 1)
        #expect(PowerEngine.currentPlan(context: w.ctx)?.periodKey == "2026-11")
        // 看看派什么都不带
        #expect(PowerEngine.carryOverAfterBillingDayChange(from: nil, context: w.ctx) == nil)
    }

    // MARK: - 35 改日期

    @Test
    func billDayCopy() {
        var comps = DateComponents()
        comps.year = 2026; comps.month = 12; comps.day = 6; comps.hour = 6
        let next = StreetClock.calendar.date(from: comps)!
        #expect(BillDayCopy.title(name: "房租", lang: "zh-Hans") == "房租 · 每月几号")
        #expect(BillDayCopy.title(name: "Rent", lang: "en") == "Rent · which day of the month")
        #expect(BillDayCopy.sub(day: 6, nextDue: next, lang: "zh-Hans") == "现在 6 号 · 下一张 12.06 · 改了下个月生效")
        #expect(BillDayCopy.sub(day: 6, nextDue: next, lang: "en") == "Now the 6th · next 12.06 · applies next month")
        #expect(BillDayCopy.sub(day: 31, nextDue: nil, lang: "zh-Hans") == "现在月底 · 停着 · 改了再开时生效")
        #expect(BillDayCopy.confirm(day: 6, lang: "zh-Hans") == "就 6 号")
        #expect(BillDayCopy.confirm(day: 6, lang: "en") == "The 6th")
        #expect(BillDayCopy.confirm(day: 31, lang: "zh-Hans") == "就月底")
        #expect(BillDayCopy.confirm(day: 31, lang: "en") == "Month end")
    }

    // MARK: - 72 关于

    @Test
    func aboutDiagnosticsTextHasNoAmounts() throws {
        let d = AboutDiagnostics(version: "1.0", build: "7", device: "iPhone18,1", system: "iOS 27.2", language: "zh-Hans",
                                 homeCurrency: "GBP", billingDay: 1,
                                 counts: [.init(zh: "小票", en: "receipts", n: 312), .init(zh: "店", en: "shops", n: 11)],
                                 store: .ok)
        let zh = d.text(lang: "zh-Hans")
        #expect(zh == "Smart Tally 1.0 (7)\n设备 iPhone18,1 · iOS 27.2\n语言 zh-Hans · 主币种 GBP · 结账日 1 号\n各表行数（不含账目）\n小票 312 · 店 11\n库 正常")
        let en = d.text(lang: "en")
        #expect(en == "Smart Tally 1.0 (7)\nDevice iPhone18,1 · iOS 27.2\nLanguage zh-Hans · main currency GBP · month starts 1st\nRecord counts (no amounts)\nreceipts 312 · shops 11\nStore ok")
        let url = try #require(d.mailURL(lang: "zh-Hans"))
        let comps = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(comps.scheme == "mailto")
        #expect(comps.path == "limingzhou53@gmail.com")
        let subject = comps.queryItems?.first { $0.name == "subject" }?.value
        #expect(subject == "Smart Tally 反馈 · 1.0 (7)")
        let body = comps.queryItems?.first { $0.name == "body" }?.value ?? ""
        #expect(body.contains("小票 312 · 店 11"))
        #expect(AboutInfo.privacyDisplay == "smarttally.bid/privacy")
        #expect(AboutInfo.termsDisplay == "smarttally.bid/terms")
        #expect(AboutInfo.privacyURL.absoluteString == "https://smarttally.bid/privacy")
        #expect(AboutInfo.termsURL.absoluteString == "https://smarttally.bid/terms")
    }

    @Test @MainActor
    func aboutDiagnosticsFromFixtureCountsRowsOnly() throws {
        let w = try U7World(lang: "zh-Hans")
        defer { w.tearDown() }
        let d = AboutDiagnostics.collect(context: w.ctx, info: U7World.about)
        #expect(d.counts.count == 13)
        #expect(d.counts.first { $0.en == "rules" }?.n == 23)
        #expect(d.counts.first { $0.en == "history" }?.n == 20)
        #expect((d.counts.first { $0.en == "receipts" }?.n ?? 0) > 0)
        let text = d.text(lang: "zh-Hans")
        // 不含账目：没有金额、商家名
        #expect(!text.contains("£"))
        #expect(!text.contains("星巴克"))
        #expect(!text.contains("Tesco"))
    }

    @Test
    func bundleInfoAndLicences() {
        let info = AboutInfo.read(Bundle.main)
        #expect(info.version == "1.0")
        #expect(info.minimumOS == "27")
        #expect((Int(info.build) ?? 0) >= 7)
        #expect(info.builtStamp.count == 7)
        // bundle 里那份 OFL.txt：三款字体
        let sections = OpenSourceLicenses.load()
        #expect(sections.map(\.title) == ["Anton-Regular.ttf", "SpaceMono-Regular.ttf / SpaceMono-Bold.ttf", "NotoSansSC[wght].ttf"])
        #expect(sections.allSatisfy { $0.body.contains("SIL OPEN FONT LICENSE Version 1.1") })
        // 切节的规则
        let parsed = OpenSourceLicenses.parse("A.ttf\n=====\nCopyright A\n\nB.ttf\n===\nCopyright B\n")
        #expect(parsed == [.init(title: "A.ttf", body: "Copyright A"), .init(title: "B.ttf", body: "Copyright B")])
        #expect(OpenSourceLicenses.parse("just text") == [.init(title: "OFL", body: "just text")])
        #expect(OpenSourceLicenses.parse("").isEmpty)
    }

    // MARK: - 主币种 / 开关

    @Test
    func currencyCatalogOrderAndNames() {
        let codes = CurrencyCatalog.ordered(home: "GBP", streets: ["GBP", "JPY"], all: ["AUD", "GBP", "USD", "XXX", "ZAR"])
        #expect(Array(codes.prefix(6)) == ["GBP", "JPY", "EUR", "USD", "CNY", "HKD"])
        #expect(codes.contains("AUD"))
        #expect(codes.contains("ZAR"))
        #expect(!codes.contains("XXX"))
        #expect(Set(codes).count == codes.count)
        #expect(CurrencyCatalog.streetZh("GBP") == "英镑街")
        #expect(CurrencyCatalog.streetZh("JPY") == "日元街")
        #expect(CurrencyCatalog.symbolStreetEn("GBP") == "£ street")
        #expect(CurrencyCatalog.shortNameEn("JPY") == "yen")
        #expect(CurrencyCatalog.title("GBP") == "£ GBP")
        #expect(CurrencyCatalog.title("CHF") == "CHF")
        #expect(CurrencyCatalog.matches("JPY", query: "日元"))
        #expect(CurrencyCatalog.matches("USD", query: "dollar"))
        #expect(CurrencyCatalog.matches("GBP", query: " gbp "))
        #expect(!CurrencyCatalog.matches("GBP", query: "yen"))
        #expect(CurrencyCatalog.matches("EUR", query: ""))
    }

    @Test @MainActor
    func togglesAndHomeCurrencyPostSettingsChanged() throws {
        let w = try U7World(fixture: false)
        defer { w.tearDown() }
        let log = U7EventLog()
        StreetEvents.on { e, _ in if case .settingsChanged(let key) = e { log.keys.append(key) } }
        StreetSettings.closeReminderOn = true
        #expect(SettingsToggle.closeReminder.set(false, context: w.ctx))
        #expect(StreetSettings.closeReminderOn == false)
        #expect(log.keys == [StreetSettings.Key.closeReminderOn])
        // 值没变：不写、不发
        #expect(!SettingsToggle.closeReminder.set(false, context: w.ctx))
        #expect(log.keys.count == 1)
        StreetSettings.soundOn = true
        SettingsToggle.sound.set(false, context: w.ctx)
        StreetSettings.lateEntryStamps = true
        SettingsToggle.lateStamps.set(false, context: w.ctx)
        #expect(StreetSettings.soundOn == false)
        #expect(StreetSettings.lateEntryStamps == false)
        #expect(log.keys == [StreetSettings.Key.closeReminderOn, StreetSettings.Key.soundOn, StreetSettings.Key.lateEntryStamps])
        // 五个开关的键全不一样，都是 StreetSettings.Key 里的
        #expect(Set(SettingsToggle.allCases.map(\.storageKey)).count == 5)
        #expect(SettingsToggle.allCases.allSatisfy { StreetSettings.Key.all.contains($0.storageKey) })
        // 主币种
        #expect(SettingsActions.setHomeCurrency("jpy", context: w.ctx))
        #expect(StreetSettings.homeCurrency == "JPY")
        #expect(log.keys.last == "homeCurrency")
        #expect(!SettingsActions.setHomeCurrency("JPY", context: w.ctx))
        #expect(!SettingsActions.setHomeCurrency("ABC", context: w.ctx))
        #expect(StreetSettings.homeCurrency == "JPY")
    }

    // MARK: - 导出 / 备份

    @Test @MainActor
    func exportSheetMakesBothFiles() throws {
        let w = try U7World(lang: "zh-Hans")
        defer { w.tearDown() }
        #expect(ExportCopy.sub(receipts: 312, lang: "zh-Hans") == "312 张小票 · 文件由你自己分享出去，不上传")
        #expect(ExportCopy.sub(receipts: 1, lang: "en") == "1 receipt · you share the file yourself; nothing is uploaded")
        let csv = try ExportFiles.make(.csv, context: w.ctx)
        #expect(csv.pathExtension == "csv")
        #expect(((try? Data(contentsOf: csv)) ?? Data()).count > 100)
        let json = try ExportFiles.make(.json, context: w.ctx)
        #expect(json.pathExtension == "json")
        let backup = try ExportEngine.decodeBackup(try Data(contentsOf: json))
        #expect(backup.format == ExportEngine.backupFormat)
        try? FileManager.default.removeItem(at: csv)
        try? FileManager.default.removeItem(at: json)
    }
}
