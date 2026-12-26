//
//  WidgetMoneyParityTests.swift
//  financeTests · v7 K3 · 小组件的金额写法（`StreetWidgetMoney`）和设计层 `STMoney`（契约 §6 的一份真相）逐字对拍
//
//  为什么是对拍、不是转调：`STFormat.swift` 的日期那半用 App 侧的 `StreetClock`，整个文件编不进小组件 target
//  （总控 11-09 实测编不过、撤回了 pbxproj 那一行），所以小组件保留自己那份 `StreetWidgetMoney`；这里在 App target 里两边都有，
//  把小组件印金额的每一处、两种语言，和「换成 STMoney 会印什么」逐字比。
//  映射（函数对函数）：symbol / exact / whole / signed → STMoney 同名（signed 用默认的整数档）；
//    bare(v) → `(v < 0 ? "+" : "") + STMoney.bare(v)`（STMoney.bare 不带正负，退款的「+」是小组件自己加的，契约 §6）；
//    plain(v) → `STMoney.grouped(Int(abs(v).rounded()))`（STMoney 没有 plain；grouped 收 Int）。
//  对不上的（以及上面两条映射的边界）写在 docs/v7/K3-NOTES.md「对拍」那一节，总控定。
//

import Testing
import Foundation
@testable import finance

@Suite(.v7Serial)
struct WidgetMoneyParityTests {

    let cal = StreetWidgetClock.calendar

    private typealias W = StreetWidgetMoney

    /// `plain` 在 STMoney 里的对应写法（有限、Int 放得下的数；NaN / ±∞ / 超界时 `Int(_:)` 会崩，见 `plainEdges`）。
    private static func grouped(_ v: Double) -> String { STMoney.grouped(Int(abs(v).rounded())) }

    /// `bare` 在 STMoney 里的对应写法：退款前缀「+」由调用方加。
    private static func bare(_ v: Double, _ code: String) -> String { (v < 0 ? "+" : "") + STMoney.bare(v, code) }

    // MARK: ① 函数对函数：一组数 × 一组币种

    /// 稿图上的数（FIXTURE §1 / §5）+ 取整边界（半分、.5、负的零头）+ 大数。
    static let values: [Double] = [
        0, -0.0, 0.004, 0.0049, 0.005, 0.0051, 0.4, 0.495, 0.5, 0.995, 1, 4.6, 6.7, 12.125, 32, 38.2, 41.8, 46.2, 47.7,
        49.495, 49.5, 53.03, 63.64, 73.8, 78.2, 81.5, 86, 88, 99.995, 118, 120, 138, 226, 286, 286.2, 300, 318.2, 388,
        800, 999.5, 1180, 1200, 1200.5, 1318, 1320, 2097.79, 2129.79, 2150, 3404.2, 9999.995, 12345.678, 1_000_000.5,
        123_456_789.125,
        -0.004, -0.4, -0.5, -0.6, -4.6, -6, -35, -40, -62, -86, -350, -1200.5, -2097.79, -1_000_000.5,
    ]

    /// 稿里出现过的几种 + 小写 + 零位 / 三位小数的币种 + 表外 + 空串。
    static let codes = ["GBP", "gbp", "USD", "EUR", "JPY", "CNY", "HKD", "AUD", "CAD", "CHF", "KWD", "ISK", "XYZ", ""]

    @Test func symbolExactWholeSignedAreIdentical() {
        var diffs: [String] = []
        for c in Self.codes {
            if W.symbol(c) != STMoney.symbol(c) { diffs.append("symbol(\(c)) \(W.symbol(c)) ≠ \(STMoney.symbol(c))") }
            for v in Self.values {
                if W.exact(v, c) != STMoney.exact(v, c) { diffs.append("exact(\(v), \(c)) \(W.exact(v, c)) ≠ \(STMoney.exact(v, c))") }
                if W.whole(v, c) != STMoney.whole(v, c) { diffs.append("whole(\(v), \(c)) \(W.whole(v, c)) ≠ \(STMoney.whole(v, c))") }
                if W.signed(v, c) != STMoney.signed(v, c) { diffs.append("signed(\(v), \(c)) \(W.signed(v, c)) ≠ \(STMoney.signed(v, c))") }
            }
        }
        if !diffs.isEmpty { Issue.record("对不上 \(diffs.count) 处：\(diffs.prefix(20))") }
    }

    @Test func bareIsSTMoneyBarePlusTheRefundSign() {
        var diffs: [String] = []
        for c in Self.codes {
            for v in Self.values where W.bare(v, c) != Self.bare(v, c) {
                diffs.append("bare(\(v), \(c)) \(W.bare(v, c)) ≠ \(Self.bare(v, c))")
            }
        }
        if !diffs.isEmpty { Issue.record("对不上 \(diffs.count) 处：\(diffs.prefix(20))") }
        // 直接换成 STMoney.bare 会丢掉退款的「+」（70 屏小票行、契约 §6「退款前缀 +」）——这一条是有意的差别
        #expect(W.bare(-35, "GBP") == "+35.00")
        #expect(STMoney.bare(-35, "GBP") == "35.00")
        #expect(W.bare(4.6, "GBP") == STMoney.bare(4.6, "GBP"))
    }

    @Test func plainIsSTMoneyGroupedOfTheRoundedMagnitude() {
        var diffs: [String] = []
        for v in Self.values where W.plain(v) != Self.grouped(v) {
            diffs.append("plain(\(v)) \(W.plain(v)) ≠ \(Self.grouped(v))")
        }
        if !diffs.isEmpty { Issue.record("对不上 \(diffs.count) 处：\(diffs.prefix(20))") }
        #expect(W.plain(1200) == "1,200")
        #expect(W.plain(1318) == STMoney.grouped(1318))
    }

    /// `grouped` 收 Int：NaN / ±∞ / 超出 Int 的数没法换过去（`Int(_:)` 会崩），小组件这份照印 NumberFormatter 的写法。
    /// 快照是 JSON（编不出 NaN / ∞），这几种数进不了小组件；记在这里只为说明映射的边界。
    @Test func plainEdges() {
        // > Int.max；从表里算出来（写成常量 1e19 编译器当场判溢出、编不过）
        let tooBig = (Self.values.map(abs).max() ?? 0) * 1e12
        #expect(Int(exactly: Double.nan) == nil)
        #expect(Int(exactly: Double.infinity) == nil)
        #expect(Int(exactly: tooBig) == nil)
        #expect(!W.plain(.nan).isEmpty)
        #expect(W.plain(1e15) == STMoney.grouped(1_000_000_000_000_000))
    }

    // MARK: ② 小组件每一处印金额的地方（69 / 70 / 71 两份快照 × 中英 × 几个时刻 + 边界快照）

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0, month: Int = 11) -> Date {
        var c = DateComponents()
        c.year = 2026; c.month = month; c.day = day; c.hour = hour; c.minute = minute
        return cal.date(from: c)!
    }

    /// 一处：叫什么、小组件印的、换成 STMoney 印的。
    private struct Site { let name: String; let widget: String; let st: String }

    /// 小组件里每一处 `StreetWidgetMoney` 的调用（StreetWidgetCopy / StreetWidgetViews / StreetWidgetParts），按快照的数逐处算两遍。
    private func sites(_ s: StreetWidgetSnapshot) -> [Site] {
        var out: [Site] = []
        func add(_ name: String, _ widget: String, _ st: String) { out.append(Site(name: name, widget: widget, st: st)) }
        let t = s.today, m = s.month, b = s.bank
        // 今天的大数（今天 / 街 / 大号 / 锁屏一行）：一张都没有印整数 £0，否则两位
        if t.count == 0 && t.total == 0 {
            add("todayAmount·0", W.whole(0, t.currency), STMoney.whole(0, t.currency))
        } else {
            add("todayAmount", W.exact(t.total, t.currency), STMoney.exact(t.total, t.currency))
        }
        // 本月 / 本期（街的左栏、本月已花、锁屏长条 / 圆 / 一行）
        add("monthTotal", W.whole(m.total, m.currency), STMoney.whole(m.total, m.currency))
        if let d = m.deltaVsLast { add("deltaVsLast", W.signed(d, m.currency), STMoney.signed(d, m.currency)) }
        // 小招牌：固定账单那家印不带符号的整数，其余 £ 整数（币种是今天的，同 WGShopRow 的调用）
        for shop in s.shops + s.frequentShops {
            if shop.isFixed {
                add("shop·fixed", W.plain(shop.monthTotal), Self.grouped(shop.monthTotal))
            } else {
                add("shop", W.whole(shop.monthTotal, t.currency), STMoney.whole(shop.monthTotal, t.currency))
            }
        }
        // 电力：街（中）的 WGPowerMini 用今天的币种，本月已花 / 长条用本期的币种
        if let p = s.power {
            for cur in [t.currency, m.currency] {
                add("power.left", W.whole(max(0, p.left), cur), STMoney.whole(max(0, p.left), cur))
                add("power.over", W.whole(max(0, -p.left), cur), STMoney.whole(max(0, -p.left), cur))
                add("power.perDay", W.whole(p.perDay, cur), STMoney.whole(p.perDay, cur))
            }
            add("power.of", W.plain(p.of), Self.grouped(p.of))
            let over = (-p.left).rounded()
            if over >= 1 { add("power.overRounded", W.whole(over, m.currency), STMoney.whole(over, m.currency)) }
        }
        // 大号页眉「1,318 章」
        add("totalStamps", W.plain(Double(s.totalStamps)), STMoney.grouped(s.totalStamps))
        // 钱庄三个柜台 + 小字
        add("bank.income", W.whole(b.income, b.currency), STMoney.whole(b.income, b.currency))
        add("bank.owed", W.whole(b.owed, b.currency), STMoney.whole(b.owed, b.currency))
        add("bank.vault", W.whole(b.vault, b.currency), STMoney.whole(b.vault, b.currency))
        if b.iOwe > 0 { add("bank.iOwe", W.whole(b.iOwe, b.currency), STMoney.whole(b.iOwe, b.currency)) }
        if let have = b.goalHave, let target = b.goalTarget {
            add("bank.goalHave", W.whole(have, b.currency), STMoney.whole(have, b.currency))
            add("bank.goalTarget", W.plain(target), Self.grouped(target))
        }
        // 小票行右边那列（不带符号；退款前缀 +）
        for r in s.receipts { add("receipt", W.bare(r.amount, r.currency), Self.bare(r.amount, r.currency)) }
        return out
    }

    /// 印出来的句子里确实是这些写法（两种语言的句子都查）：换成 STMoney 之后整句一个字不变。
    private func sentencesCarrySTMoney(_ s: StreetWidgetSnapshot) -> [String] {
        var bad: [String] = []
        func check(_ ok: Bool, _ what: String) { if !ok { bad.append("\(s.lang) · \(what)") } }
        let t = s.today, m = s.month, b = s.bank
        let today = t.count == 0 && t.total == 0 ? STMoney.whole(0, t.currency) : STMoney.exact(t.total, t.currency)
        let month = STMoney.whole(m.total, m.currency)
        check(StreetWidgetCopy.todayAmount(s) == today, "todayAmount")
        check(StreetWidgetCopy.lockInline(s).hasPrefix(today + " · "), "lockInline")
        check(StreetWidgetCopy.monthAmount(s) == month, "monthAmount")
        check(StreetWidgetCopy.streetMonthLine(s).hasSuffix(" " + month), "streetMonthLine")
        if let d = m.deltaVsLast {
            let delta = STMoney.signed(d, m.currency)
            check(StreetWidgetCopy.streetDeltaLine(s)?.contains(delta) == true, "streetDeltaLine")
            check(StreetWidgetCopy.monthSub(s).contains(delta), "monthSub")
            check(StreetWidgetCopy.lockRectLine(s).contains(delta), "lockRectLine·delta")
        }
        if let p = s.power {
            let left = STMoney.whole(max(0, p.left), t.currency)
            check(StreetWidgetCopy.powerLeft(p, currency: t.currency, lang: s.lang).text.hasSuffix(left + " / " + Self.grouped(p.of)),
                  "powerLeft")
            let right = StreetWidgetCopy.powerRight(p, currency: t.currency, lang: s.lang).text
            if p.state == "out" {
                if p.left < 0 { check(right.contains(STMoney.whole(max(0, -p.left), t.currency)), "powerRight·over") }
            } else {
                check(right.contains(STMoney.whole(p.perDay, t.currency)), "powerRight·perDay")
            }
            let over = (-p.left).rounded()
            let monthLeft = over >= 1 ? STMoney.whole(over, m.currency) : STMoney.whole(max(0, p.left), m.currency)
            check(StreetWidgetCopy.monthPowerLeft(p, currency: m.currency, lang: s.lang).text.contains(monthLeft), "monthPowerLeft")
            check(StreetWidgetCopy.lockRectLine(s).contains(monthLeft), "lockRectLine·power")
        }
        check(StreetWidgetCopy.totalStamps(s).hasPrefix(STMoney.grouped(s.totalStamps)), "totalStamps")
        if b.iOwe > 0 {
            check(StreetWidgetCopy.iouLines(s).first?.first?.contains(STMoney.whole(b.iOwe, b.currency)) == true, "iouLines")
        }
        if let have = b.goalHave, let target = b.goalTarget {
            let nums = STMoney.whole(have, b.currency) + " / " + Self.grouped(target)
            check(StreetWidgetCopy.vaultLines(s).first?.first?.hasSuffix(nums) == true, "vaultLines")
        }
        for shop in s.shops {
            let want = shop.isFixed ? Self.grouped(shop.monthTotal) : STMoney.whole(shop.monthTotal, t.currency)
            check(StreetWidgetCopy.shopAmount(shop, currency: t.currency) == want, "shopAmount·\(shop.name)")
        }
        // K3 补的本月已花三处（锁屏圆 / 锁屏一行 / 中号）：数也是 monthAmount
        check(StreetWidgetCopy.monthInlineCandidates(s).allSatisfy { $0.hasPrefix(month) }, "monthInline")
        return bad
    }

    /// 边界快照：电力用完 / 差一点用完、比上期少、两样都没有、日元街、大数、退款小票、固定账单那家、今天一张都没有、结账日 20 号。
    private func variants(_ lang: String) -> [StreetWidgetSnapshot] {
        let base = StreetWidgetSample.screen69(lang: lang)
        var out: [StreetWidgetSnapshot] = [base, StreetWidgetSample.screen71(lang: lang)]

        var over = base
        over.power = .init(left: -62, of: 1200, daysLeft: 6, perDay: 0, segmentsOn: 0, state: "out")
        out.append(over)
        var nearly = base
        nearly.power = .init(left: -0.4, of: 1200, daysLeft: 6, perDay: 0, segmentsOn: 0, state: "out")
        out.append(nearly)
        var less = base
        less.month.deltaVsLast = -40.5
        less.power?.perDay = 63.645
        out.append(less)
        var bare = base
        bare.month.deltaVsLast = nil
        bare.power = nil
        bare.bank.iOwe = 0
        bare.bank.goalHave = nil
        out.append(bare)

        var yen = base
        yen.today.currency = "JPY"; yen.today.total = 1180
        yen.month.currency = "JPY"; yen.month.total = 23_456.4; yen.month.deltaVsLast = -350
        yen.power = .init(left: 12_000.5, of: 50_000, daysLeft: 6, perDay: 2_000.08, segmentsOn: 5, state: "normal")
        yen.bank.currency = "JPY"; yen.bank.income = 250_000; yen.bank.owed = 3_000; yen.bank.iOwe = 1_500.5
        yen.bank.vault = 80_000; yen.bank.goalHave = 40_000; yen.bank.goalTarget = 120_000
        yen.receipts = yen.receipts.map { var r = $0; r.currency = "JPY"; r.amount = 1180; return r }
        out.append(yen)

        var big = base
        big.today.total = 12_345.675
        big.month.total = 1_234_567.891; big.month.deltaVsLast = 98_765.5
        big.power = .init(left: 123_456.5, of: 1_500_000, daysLeft: 6, perDay: 20_576.083, segmentsOn: 2, state: "low")
        big.bank.income = 99_999.5; big.bank.vault = 1_000_000.5; big.totalStamps = 12_345
        big.shops = big.shops.map { var m = $0; m.monthTotal *= 1000.5; return m }
        out.append(big)

        var refund = base
        refund.receipts[0].amount = -35
        refund.receipts[1].amount = -0.005
        refund.shops[6].isFixed = true
        refund.shops[6].monthTotal = 1200
        refund.today.total = -35
        out.append(refund)

        var zero = base
        zero.today.total = 0; zero.today.count = 0; zero.today.stamps = 0
        zero.receipts = []
        out.append(zero)

        var period = base
        period.month.billingDay = 20
        period.today.dayIndex = 5
        out.append(period)
        return out
    }

    @Test func everyAmountTheWidgetsPrintMatchesSTMoneyInBothLanguages() {
        var diffs: [String] = []
        var sentenceIssues: [String] = []
        var compared = 0
        for lang in ["zh-Hans", "en"] {
            for v in variants(lang) {
                // 现在、22:00、次日 00:00、04:00、换期那一刻（11.30 → 12.01 00:00）
                var monthEnd = v
                monthEnd.today.dayKey = "2026-11-30"; monthEnd.today.dayLabel = "11.30 MON"; monthEnd.today.dayIndex = 30
                monthEnd.generatedAt = at(30, 20)
                let moments = [at(24, 9, 41), at(24, 22), at(25, 0), at(25, 4)].map { StreetWidgetTimeline.project(v, to: $0, calendar: cal) }
                    + [StreetWidgetTimeline.project(monthEnd, to: at(1, 0, month: 12), calendar: cal)]
                for s in moments {
                    for site in sites(s) {
                        compared += 1
                        if site.widget != site.st { diffs.append("\(lang) \(site.name): \(site.widget) ≠ \(site.st)") }
                    }
                    sentenceIssues += sentencesCarrySTMoney(s)
                }
            }
        }
        // 空态（没有快照）：按系统地区的币种印 0
        for c in ["GBP", "EUR", "USD", "JPY", "CHF"] {
            compared += 1
            if W.whole(0, c) != STMoney.whole(0, c) { diffs.append("empty \(c)") }
        }
        if !diffs.isEmpty { Issue.record("对不上 \(diffs.count) 处：\(diffs.prefix(20))") }
        if !sentenceIssues.isEmpty { Issue.record("句子里不是 STMoney 的写法：\(sentenceIssues.prefix(20))") }
        #expect(compared > 1_000)
    }
}
