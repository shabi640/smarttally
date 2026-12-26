//
//  STFormatParityTests.swift
//  financeTests · v7 设计层 · K2 对拍：各组的金额 / 日期写法换成一行转调 `STMoney` / `STDates` 之前「输出一个字不能变」
//
//  「旧」= K2 之前各组自己的实现，逐字抄在下面的 `Legacy` 里（K2 把转调了的那些原实现删了，这份就是唯一的参照，以后也钉着）；
//  「新」= 现在 App 里的函数（转调了的走设计层，没转的还是各组自己的）。
//  比的范围：
//  · 夹具：种中文稿 + 四个变体（电力 / 记了星巴克 32 / 账单到日子 / 结账日 20 号），7 张表里出现过的每个金额（小票、月结单的总额 /
//    电力 / 每店一行、电力、金库目标与自动存、保修价钱、固定账单、店的额度）连同它们的相反数、每天 / 每月按币种的合计，
//    × 夹具里出现过的币种（GBP / JPY）；夹具里的每个日子（小票的时间与记账时间、月结单起止与生成、目标期限、保修三个日子、账单下一张）。
//  · 边角：半分、(−½ 个最小单位, 0)、x.5、百万 × 全部可选的币种码（`OnboardingCurrencyChoice.allCodes()`）+ 小写 + 两头带空格；
//    2025-01-01 … 2027-12-31 每天四个时刻（含夏令时切换那两天的 01:30）。
//  K2 转了的：两个范围都必须逐字相同。K2 没转、11-10 总控统一口径后也转了的（`StreetMoney` / `LedgerFormat.whole·signedWhole` /
//  `ReceiptFormat.trimmed` / `BankMoney` / `StreetDates.monthLabel`）：夹具上必须逐字相同（只许「零不带号」这一条差别，因为设计层
//  同时改成了 U1 / U4 的写法）；边角上的差别只记数进报告，口径本身钉在 `designLayerEdgeRules`（K2-NOTES ③ 那张表的收口）。
//  想看各对的差别计数：`TEST_RUNNER_K2_PARITY_REPORT=/tmp/v7-k2/parity.txt bash scripts/v7/test.sh financeTests/STFormatParityTests`。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial)
struct STFormatParityTests {

    // MARK: - 范围

    /// 夹具里的金额（带币种）与日子。
    struct FixtureSample {
        var money: [(Double, String)] = []
        var dates: [Date] = []
    }

    static func fixtureSample() throws -> FixtureSample {
        let container = try SharedModelContainer.makeInMemoryContainer()
        let ctx = ModelContext(container)
        try MockupFixture.seed(into: ctx, lang: "zh-Hans")
        try MockupFixture.seedPowerPlan(context: ctx)
        try MockupFixture.seedAfterKeeperEntry(context: ctx, lang: "zh-Hans")
        try MockupFixture.makeBillDue(context: ctx)
        var sample = FixtureSample()
        func add(_ v: Double?, _ code: String?) {
            guard let v, let code else { return }
            sample.money.append((v, code)); sample.money.append((-v, code))
        }
        let txs = try ctx.fetch(FetchDescriptor<Transaction>())
        var byDay: [String: Double] = [:], byMonth: [String: Double] = [:], byMonthShop: [String: Double] = [:]
        let cal = StreetClock.calendar
        for t in txs {
            add(t.amount, t.currencyCode)
            sample.dates.append(t.date)
            sample.dates.append(t.createdAt)
            let c = cal.dateComponents([.year, .month, .day], from: t.date)
            byDay["\(t.currencyCode)|\(c.year!)-\(c.month!)-\(c.day!)", default: 0] += t.amount
            byMonth["\(t.currencyCode)|\(c.year!)-\(c.month!)", default: 0] += t.amount
            byMonthShop["\(t.currencyCode)|\(c.year!)-\(c.month!)|\(t.category)", default: 0] += t.amount
        }
        for (k, v) in byDay { add(v, String(k.split(separator: "|")[0])) }
        for (k, v) in byMonth { add(v, String(k.split(separator: "|")[0])) }
        for (k, v) in byMonthShop { add(v, String(k.split(separator: "|")[0])) }
        for s in try ctx.fetch(FetchDescriptor<MonthStatement>()) {
            add(s.total, s.currencyCode); add(s.powerAmount, s.currencyCode)
            for line in s.lines { add(line.total, s.currencyCode) }
            sample.dates += [s.periodStart, s.periodEnd, s.generatedAt]
        }
        for p in try ctx.fetch(FetchDescriptor<PowerPlan>()) { add(p.amount, p.currencyCode); sample.dates.append(p.setAt) }
        for g in try ctx.fetch(FetchDescriptor<VaultGoal>()) {
            add(g.target, g.currencyCode); add(g.autoSaveAmount, g.currencyCode)
            sample.dates.append(g.createdAt)
            if let d = g.deadline { sample.dates.append(d) }
        }
        for w in try ctx.fetch(FetchDescriptor<WarrantyItem>()) {
            add(w.price, w.currencyCode)
            sample.dates += [w.boughtOn, w.until, w.createdAt]
            if let r = w.remindAt { sample.dates.append(r) }
        }
        for r in try ctx.fetch(FetchDescriptor<RecurringTemplate>()) { add(r.amount, r.currency); sample.dates.append(r.nextDueDate) }
        for c in try ctx.fetch(FetchDescriptor<TransactionCategory>()) { add(c.monthlyLimit, MockupFixture.currency) }
        return sample
    }

    static let edgeAmounts: [Double] = [0, 0.004, -0.004, 0.005, -0.005, 0.3, -0.3, 0.49, -0.49, 0.5, -0.5, 0.995, 1.005, 2.675,
                                        24.995, 24.999, 49.995, 1180.5, -1180.5, 999.995, 1_000_000.5, -10_000_000, 1_234_567.891,
                                        99.95, 100.4, -100.5, 12.125, 0.125, 2.5, -2.5]

    static var allCodes: [String] {
        OnboardingCurrencyChoice.allCodes() + ["gbp", "jpy", "usd", "eur", "chf", "krw"] + [" GBP", "gbp ", " jpy ", "CHF ", " krw"]
    }

    /// 2025-01-01 … 2027-12-31 每天 00:00 / 01:30 / 08:05 / 23:59。
    static var dateGrid: [Date] {
        let cal = StreetClock.calendar
        var out: [Date] = []
        var d = cal.date(from: DateComponents(year: 2025, month: 1, day: 1))!
        let end = cal.date(from: DateComponents(year: 2028, month: 1, day: 1))!
        while d < end {
            for (h, m) in [(0, 0), (1, 30), (8, 5), (23, 59)] {
                if let t = cal.date(bySettingHour: h, minute: m, second: 0, of: d) { out.append(t) }
            }
            d = cal.date(byAdding: .day, value: 1, to: d)!
        }
        return out
    }

    // MARK: - 比

    struct Pair {
        let name: String
        let old: (Double, String) -> String
        let new: (Double, String) -> String
    }

    struct DatePair {
        let name: String
        let old: (Date) -> String
        let new: (Date) -> String
    }

    /// 转了的那些：旧（Legacy）vs 现在 App 里的函数。
    static var forwardedMoney: [Pair] {
        [
            Pair(name: "ReceiptFormat.exact", old: Legacy.keeperExact, new: ReceiptFormat.exact),
            Pair(name: "ReceiptFormat.whole", old: Legacy.keeperWhole, new: ReceiptFormat.whole),
            Pair(name: "ReceiptFormat.symbol", old: { _, c in Legacy.keeperSymbol(c).trimmingCharacters(in: .whitespaces) },
                 new: { _, c in ReceiptFormat.symbol(c) }),
            Pair(name: "ReceiptFormat.plain", old: Legacy.posixBare, new: ReceiptFormat.plain),
            Pair(name: "ShopMoney.exact", old: Legacy.keeperExact, new: ShopMoney.exact),
            Pair(name: "ShopMoney.whole", old: Legacy.keeperWhole, new: ShopMoney.whole),
            Pair(name: "ShopMoney.symbol", old: { _, c in Legacy.keeperSymbol(c) }, new: { _, c in ShopMoney.symbol(c) }),
            Pair(name: "ShopMoney.trimmed", old: Legacy.roundedThenCompact, new: ShopMoney.trimmed),
            Pair(name: "ShopMoney.number", old: Legacy.shopNumber, new: ShopMoney.number),
            Pair(name: "BillFormat.exact", old: Legacy.keeperExact, new: BillFormat.exact),
            Pair(name: "BillFormat.whole", old: Legacy.keeperWhole, new: BillFormat.whole),
            Pair(name: "BillFormat.compact", old: Legacy.roundedThenCompact, new: BillFormat.compact),
            Pair(name: "BillFormat.plain", old: Legacy.posixBare, new: BillFormat.plain),
            Pair(name: "BillFormat.boxCurrency", old: { _, c in Legacy.billBoxCurrency(c) }, new: { _, c in BillFormat.boxCurrency(c) }),
            Pair(name: "StickerFormat.exact", old: Legacy.keeperExact, new: StickerFormat.exact),
            Pair(name: "StickerFormat.whole", old: Legacy.keeperWhole, new: StickerFormat.whole),
            Pair(name: "StickerFormat.plain", old: Legacy.posixBare, new: StickerFormat.plain),
            Pair(name: "LedgerFormat.symbol", old: { _, c in Legacy.keeperSymbol(c) }, new: { _, c in LedgerFormat.symbol(c) }),
            Pair(name: "LedgerFormat.exact", old: Legacy.keeperExact, new: LedgerFormat.exact),
            Pair(name: "LedgerFormat.plain", old: Legacy.posixBare, new: LedgerFormat.plain),
            Pair(name: "BankMoney.bare", old: Legacy.posixBare, new: BankMoney.bare),
            Pair(name: "U7Money.whole", old: Legacy.keeperWhole, new: U7Money.whole),
            Pair(name: "U7Money.exact", old: Legacy.keeperExact, new: U7Money.exact),
            Pair(name: "U7Money.plain(home GBP)", old: { v, c in Legacy.u7Plain(v, c, home: "GBP") }, new: { v, c in U7Money.plain(v, c, home: "GBP") }),
            Pair(name: "CurrencyCatalog.symbol", old: { _, c in Legacy.keeperSymbol(CurrencyCatalog.normalized(c)).trimmingCharacters(in: .whitespaces) },
                 new: { _, c in CurrencyCatalog.symbol(c) }),
        ]
    }

    /// 11-10 转的那些：旧（Legacy，K2 之前 / 之后一直没动的原实现）vs 现在的转调。
    static var laterForwardedMoney: [Pair] {
        [
            Pair(name: "StreetMoney.symbol", old: { _, c in Legacy.streetSymbol(c) }, new: { _, c in StreetMoney.symbol(c) }),
            Pair(name: "StreetMoney.bare", old: { v, c in Legacy.streetBare(v, c) }, new: { v, c in StreetMoney.bare(v, c) }),
            Pair(name: "StreetMoney.bare(decimals: 0)", old: { v, c in Legacy.streetBare(v, c, decimals: 0) },
                 new: { v, c in StreetMoney.bare(v, c, decimals: 0) }),
            Pair(name: "StreetMoney.exact", old: Legacy.streetExact, new: StreetMoney.exact),
            Pair(name: "StreetMoney.whole", old: Legacy.streetWhole, new: StreetMoney.whole),
            Pair(name: "StreetMoney.compact", old: Legacy.streetCompact, new: StreetMoney.compact),
            Pair(name: "StreetMoney.signedWhole", old: Legacy.streetSignedWhole, new: StreetMoney.signedWhole),
            Pair(name: "StreetMoney.approx", old: Legacy.streetApprox, new: StreetMoney.approx),
            Pair(name: "LedgerFormat.whole", old: Legacy.ledgerWhole, new: LedgerFormat.whole),
            Pair(name: "LedgerFormat.signedWhole", old: Legacy.ledgerSignedWhole, new: LedgerFormat.signedWhole),
            Pair(name: "ReceiptFormat.trimmed", old: Legacy.receiptTrimmed, new: ReceiptFormat.trimmed),
            Pair(name: "BankMoney.symbol", old: { _, c in Legacy.bankSymbol(c) }, new: { _, c in BankMoney.symbol(c) }),
            Pair(name: "BankMoney.exact", old: Legacy.bankExact, new: BankMoney.exact),
            Pair(name: "BankMoney.whole", old: Legacy.bankWhole, new: BankMoney.whole),
            Pair(name: "BankMoney.compact", old: Legacy.bankCompact, new: BankMoney.compact),
            Pair(name: "BankMoney.signedExact", old: Legacy.bankSignedExact, new: BankMoney.signedExact),
            Pair(name: "BankMoney.signedCompact", old: Legacy.bankSignedCompact, new: BankMoney.signedCompact),
            Pair(name: "BankMoney.number(2)", old: { v, _ in Legacy.posixNumber(abs(v), fractionDigits: 2) },
                 new: { v, _ in BankMoney.number(v, fractionDigits: 2) }),
        ]
    }

    /// 11-10 的口径里唯一许可的夹具差别：旧「+£0.00」/「−£0」、新「£0.00」/「£0」（印出来全是 0 的数不带号）。
    static func onlyZeroSign(_ old: String, _ new: String) -> Bool {
        new.contains("0") && !new.contains { $0 >= "1" && $0 <= "9" } && (old == "+" + new || old == "−" + new)
    }

    static func forwardedDates(lang: String) -> [DatePair] {
        [
            DatePair(name: "ReceiptFormat.dot", old: Legacy.md, new: ReceiptFormat.dot),
            DatePair(name: "ReceiptFormat.hm", old: Legacy.hm, new: ReceiptFormat.hm),
            DatePair(name: "ReceiptFormat.weekday3", old: Legacy.weekday3, new: ReceiptFormat.weekday3),
            DatePair(name: "ReceiptFormat.monthDay \(lang)", old: { Legacy.monthDay($0, lang: lang) }, new: { ReceiptFormat.monthDay($0, lang: lang) }),
            DatePair(name: "ReceiptFormat.monthDayTime \(lang)", old: { Legacy.monthDayTime($0, lang: lang) },
                     new: { ReceiptFormat.monthDayTime($0, lang: lang) }),
            DatePair(name: "BillFormat.dot", old: Legacy.md, new: BillFormat.dot),
            DatePair(name: "BillFormat.month \(lang)", old: { Legacy.billMonth($0, lang: lang) }, new: { BillFormat.month($0, lang: lang) }),
            DatePair(name: "StickerFormat.monthDay", old: Legacy.md, new: StickerFormat.monthDay),
            DatePair(name: "StreetDates.md", old: Legacy.md, new: { StreetDates.md($0) }),
            DatePair(name: "StreetDates.weekday", old: Legacy.weekday3, new: { StreetDates.weekday($0) }),
            DatePair(name: "StreetDates.mdWeekday", old: { "\(Legacy.md($0)) \(Legacy.weekday3($0))" }, new: { StreetDates.mdWeekday($0) }),
            DatePair(name: "StreetDates.hm", old: Legacy.hm, new: { StreetDates.hm($0) }),
            DatePair(name: "StreetDates.dayMonthEN", old: { Legacy.monthDay($0, lang: "en") }, new: { StreetDates.dayMonthEN($0) }),
            DatePair(name: "BankDates.md", old: Legacy.md, new: BankDates.md),
            DatePair(name: "BankDates.longDay \(lang)", old: { Legacy.bankLongDay($0, lang: lang) }, new: { BankDates.longDay($0, lang: lang) }),
            DatePair(name: "BankDates.weekdayShort", old: Legacy.weekday3, new: BankDates.weekdayShort),
        ]
    }

    private static func diffs(_ p: Pair, _ cases: [(Double, String)], tolerating ok: ((String, String, String) -> Bool)? = nil) -> [String] {
        var out: [String] = []
        for (v, c) in cases {
            let a = p.old(v, c), b = p.new(v, c)
            if a != b, !(ok?(a, b, c) ?? false) { out.append("(\(v), \"\(c)\") 旧「\(a)」新「\(b)」") }
        }
        return out
    }

    /// 11-10 统一口径时**有意**改的三条，对拍时放行（其余一个字都不许变）：
    /// ① 码两头带空格：先去掉再查表（旧的印「 GBP 4.60」）；② KRW / INR 进了符号表（₩ / ₹）；
    /// ③ 印出来全是 0 的数不带正负号（旧「−£0.00」「+£0」；U7 去掉本币符号后只剩「0」的也算）。
    static func intentional(_ old: String, _ new: String, _ code: String) -> Bool {
        let c = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if c != code.uppercased() { return true }
        if c == "KRW" || c == "INR" { return true }
        let zeroish = new.contains("0") && !new.contains { $0 >= "1" && $0 <= "9" }
        guard zeroish else { return false }
        let unsigned = old.replacingOccurrences(of: "−", with: "").replacingOccurrences(of: "+", with: "")
        return unsigned == new || unsigned == STMoney.symbol(code) + new
    }

    private static func report(_ lines: [String]) {
        guard let path = ProcessInfo.processInfo.environment["K2_PARITY_REPORT"], !path.isEmpty else { return }
        let text = lines.joined(separator: "\n") + "\n"
        if let h = FileHandle(forWritingAtPath: path) {
            h.seekToEndOfFile(); h.write(Data(text.utf8)); try? h.close()
        } else {
            try? text.write(toFile: path, atomically: true, encoding: .utf8)
        }
    }

    // MARK: - 测试

    /// K2 转的：旧（Legacy）vs 新，三个范围逐字相同 —— 只放行 11-10 有意改的三条（`intentional`）。
    @Test func forwardedMoneyIsByteForByteOnFixtureAndEdges() throws {
        let fx = try Self.fixtureSample()
        let codes = Self.allCodes
        let edges = codes.flatMap { c in Self.edgeAmounts.map { ($0, c) } }
        let fixtureCodes = Set(fx.money.map(\.1))
        // 夹具的每个数 × 夹具币种的小写 / 两头带空格（模板里存的码可能这样，BillFormat.code 的注释）
        let fixtureVariants = fx.money.flatMap { v, c in [(v, c.lowercased()), (v, " \(c) ")] }
        var lines = ["# 转了的（旧 = K2 之前的实现，新 = 现在的转调）：夹具 \(fx.money.count) 个（数, 币种）· 币种 \(fixtureCodes.sorted()) · 边角 \(edges.count) 个"]
        var bad: [String] = []
        for p in Self.forwardedMoney {
            let f = Self.diffs(p, fx.money, tolerating: Self.intentional), e = Self.diffs(p, edges, tolerating: Self.intentional)
            let v = Self.diffs(p, fixtureVariants, tolerating: Self.intentional)
            lines.append("\(p.name)：夹具 \(f.count) 处不同 · 边角 \(e.count) · 小写 / 带空格 \(v.count)")
            bad += (f + e + v).prefix(3).map { "\(p.name) \($0)" }
        }
        Self.report(lines)
        #expect(bad.isEmpty, "转调后有字变了：\(bad.joined(separator: "; "))")
    }

    @Test func forwardedDatesAreByteForByte() throws {
        let fx = try Self.fixtureSample()
        let dates = fx.dates + Self.dateGrid
        var lines = ["# 日期：夹具 \(fx.dates.count) 个日子 + 网格 \(Self.dateGrid.count) 个时刻"]
        var bad: [String] = []
        for lang in ["zh-Hans", "en"] {
            for p in Self.forwardedDates(lang: lang) {
                var n = 0
                for d in dates where p.old(d) != p.new(d) {
                    n += 1
                    if bad.count < 20 { bad.append("\(p.name) \(d) 旧「\(p.old(d))」新「\(p.new(d))」") }
                }
                lines.append("\(p.name)：\(n) 处不同")
            }
        }
        var ordinal = 0
        for n in -5...400 {
            let old = Legacy.ordinal(n)
            if StreetDates.ordinal(n) != old || BillFormat.ordinal(n) != old || BankDates.ordinal(n) != old { ordinal += 1 }
            for lang in ["zh-Hans", "en"] where BillFormat.day(n, lang: lang) != Legacy.billDay(n, lang: lang) {
                bad.append("BillFormat.day \(n) \(lang)")
            }
        }
        if ordinal > 0 { bad.append("ordinal 有 \(ordinal) 处不同") }
        var grouped = 0
        for n in [0, 1, 999, 1000, 1318, 1323, 12_345, 999_999, 1_000_000, -5, -1234] where StreetMoney.grouped(n) != Legacy.streetGrouped(n) {
            grouped += 1
        }
        if grouped > 0 { bad.append("StreetMoney.grouped 有 \(grouped) 处不同") }
        lines.append("ordinal（−5…400）\(ordinal) 处不同 · StreetMoney.grouped \(grouped) 处不同")
        Self.report(lines)
        #expect(bad.isEmpty, "转调后有字变了：\(bad.joined(separator: "; "))")
    }

    /// 11-10 转的：夹具上逐字相同（只许「零不带号」），边角只记数进报告。
    @Test func laterForwardedMoneyIsByteForByteOnFixture() throws {
        let fx = try Self.fixtureSample()
        let edges = Self.allCodes.flatMap { c in Self.edgeAmounts.map { ($0, c) } }
        var lines = ["# 11-10 转了的（旧 = 原实现，新 = 转调）：夹具 \(fx.money.count) 个（数, 币种）· 边角 \(edges.count) 个"]
        var bad: [String] = []
        for p in Self.laterForwardedMoney {
            var f: [String] = [], zeroSign = 0
            for (v, c) in fx.money {
                let a = p.old(v, c), b = p.new(v, c)
                if a == b { continue }
                if Self.onlyZeroSign(a, b) || Self.intentional(a, b, c) { zeroSign += 1; continue }
                f.append("(\(v), \"\(c)\") 旧「\(a)」新「\(b)」")
            }
            let e = Self.diffs(p, edges)
            lines.append("\(p.name)：夹具 \(f.count) 处不同（另 \(zeroSign) 处只差零的正负号）· 边角 \(e.count)"
                         + (e.isEmpty ? "" : "（例：\(e.prefix(2).joined(separator: "；"))）"))
            bad += f.prefix(3).map { "\(p.name) \($0)" }
        }
        Self.report(lines)
        #expect(bad.isEmpty, "转调后夹具上有字变了：\(bad.joined(separator: "; "))")
        #expect(StreetDates.monthLabel(11, lang: "zh-Hans") == "11 月" && StreetDates.monthLabel(11, lang: "en") == "Nov")
    }

    /// 11-10 统一口径时定下的边角写法（K2-NOTES ③ 那张「换过去会变的字」表的收口），一条一条钉住；各组的替身与设计层同一个答案。
    @Test func designLayerEdgeRules() {
        // 符号表：₩ / ₹ 进表，其余表外币种三字母码加空格（不再取 en_GB 的「CA$」「SEK」）
        #expect(STMoney.exact(1, "KRW") == "₩1")
        #expect(STMoney.exact(1, "INR") == "₹1.00")
        #expect(STMoney.exact(1, "CAD") == "C$1.00")
        #expect(STMoney.exact(1, "SEK") == "SEK 1.00")
        #expect(StreetMoney.exact(1, "SEK") == "SEK 1.00")
        // 码两头的空格先去掉再查表
        #expect(STMoney.exact(4.6, " GBP") == "£4.60")
        #expect(STMoney.symbol(" gbp ") == "£")
        #expect(LedgerFormat.whole(2098, " gbp ") == "£2,098")
        // 取整照 halfUp（十进制），不先过 MoneyRounding
        #expect(STMoney.exact(1.005, "GBP") == "£1.01")
        #expect(StreetMoney.exact(1.005, "GBP") == "£1.01")
        // (−½ 个最小单位, 0)：不带负号
        #expect(STMoney.whole(-0.3, "GBP") == "£0")
        #expect(STMoney.exact(-0.004, "GBP") == "£0.00")
        #expect(STMoney.compact(-0.004, "GBP") == "£0")
        #expect(STMoney.approx(-0.04, "GBP") == "≈ £0")
        #expect(ReceiptFormat.trimmed(-0.004, "GBP") == "£0")
        #expect(BankMoney.compact(-0.004, "GBP") == "£0")
        // 零不带正负号
        #expect(STMoney.signed(0, "GBP") == "£0")
        #expect(STMoney.signed(-0.3, "GBP") == "£0")
        #expect(STMoney.signed(0, "GBP", whole: false) == "£0.00")
        #expect(STMoney.signedCompact(0, "GBP") == "£0")
        #expect(STMoney.signedCompact(31.5, "GBP") == "+£31.50")
        #expect(STMoney.signedCompact(-32, "GBP") == "−£32")
        #expect(StreetMoney.signedWhole(0, "GBP") == "£0")
        #expect(LedgerFormat.signedWhole(0, "GBP") == "£0")
        #expect(BankMoney.signedExact(0, "GBP") == "£0.00")
        #expect(BankMoney.signedExact(-150, "GBP") == "−£150.00")
        // 负数照旧带真减号
        #expect(STMoney.whole(-350, "GBP") == "−£350")
        #expect(STMoney.signed(-6, "GBP") == "−£6")
        // 月份越界夹到 1…12
        #expect(StreetDates.monthLabel(13, lang: "zh-Hans") == "12 月")
        #expect(StreetDates.monthLabel(0, lang: "en") == "Jan")
    }
}

// MARK: - K2 之前的实现（逐字抄，别改）

/// K2 之前各组自己的写法。K2 把这些换成了一行转调 `STMoney` / `STDates`，原实现删了 —— 这里是唯一的参照。
private enum Legacy {

    // E7 KeeperMoney（U2 / U5 / U9 / U10 / U7 原来转调的就是它；U4 / U8 抄的也是这张表）
    static func keeperSymbol(_ code: String) -> String {
        switch code.uppercased() {
        case "GBP": return "£"
        case "USD": return "$"
        case "EUR": return "€"
        case "JPY", "CNY": return "¥"
        case "HKD": return "HK$"
        case "AUD": return "A$"
        case "CAD": return "C$"
        default: return code.uppercased() + " "
        }
    }

    static func posixNumber(_ value: Double, fractionDigits: Int) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.numberStyle = .decimal
        f.usesGroupingSeparator = true
        f.groupingSeparator = ","
        f.groupingSize = 3
        f.decimalSeparator = "."
        f.minimumFractionDigits = fractionDigits
        f.maximumFractionDigits = fractionDigits
        f.roundingMode = .halfUp
        return f.string(from: NSNumber(value: value)) ?? String(value)
    }

    static func keeperExact(_ value: Double, _ code: String) -> String {
        let sign = value < 0 ? "−" : ""
        return sign + keeperSymbol(code) + posixNumber(abs(value), fractionDigits: MoneyRounding.minorUnits(code))
    }

    static func keeperWhole(_ value: Double, _ code: String) -> String {
        let sign = value < 0 ? "−" : ""
        return sign + keeperSymbol(code) + posixNumber(abs(value).rounded(), fractionDigits: 0)
    }

    /// U2 ReceiptFormat.plain / U9 BillFormat.plain / U10 StickerFormat.plain / U4 LedgerFormat.plain / U8 BankMoney.bare
    static func posixBare(_ value: Double, _ code: String) -> String {
        posixNumber(abs(value), fractionDigits: MoneyRounding.minorUnits(code))
    }

    /// U5 ShopMoney.trimmed / U9 BillFormat.compact
    static func roundedThenCompact(_ value: Double, _ code: String) -> String {
        let r = MoneyRounding.round(value, to: code)
        return r == r.rounded() ? keeperWhole(r, code) : keeperExact(r, code)
    }

    /// U5 ShopMoney.number
    static func shopNumber(_ value: Double, _ code: String) -> String {
        String(keeperExact(abs(value), code).drop(while: { !$0.isNumber }))
    }

    /// U9 BillFormat.boxCurrency
    static func billBoxCurrency(_ code: String) -> String {
        let c = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let symbol = keeperSymbol(c).trimmingCharacters(in: .whitespaces)
        return symbol == c ? c : "\(symbol) \(c)"
    }

    /// U7 U7Money.plain
    static func u7Plain(_ value: Double, _ code: String, home: String) -> String {
        let c = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let isWhole = (value * 100).rounded() == (value.rounded() * 100)
        let body = isWhole ? keeperWhole(value, c) : keeperExact(value, c)
        guard c == home.uppercased() else { return body }
        let symbol = keeperSymbol(c)
        return body.hasPrefix(symbol) ? String(body.dropFirst(symbol.count)) : body
    }

    // MARK: 11-10 总控转调的几支（K2 没转、等口径的那些）—— 原实现逐字抄

    /// U1 StreetMoney.symbol（表外币种取 en_GB 的符号、不加空格）
    static func streetSymbol(_ code: String) -> String {
        let c = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        switch c {
        case "GBP": return "£"
        case "EUR": return "€"
        case "USD": return "$"
        case "JPY", "CNY": return "¥"
        case "KRW": return "₩"
        case "INR": return "₹"
        case "CHF": return "CHF "
        default:
            let f = NumberFormatter()
            f.numberStyle = .currency
            f.locale = Locale(identifier: "en_GB")
            f.currencyCode = c
            let s = f.currencySymbol ?? c
            return s.isEmpty ? c : s
        }
    }

    /// U1 StreetMoney.number（en_GB 的数）
    static func streetNumber(_ value: Double, digits: Int) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_GB")
        f.numberStyle = .decimal
        f.usesGroupingSeparator = true
        f.groupingSeparator = ","
        f.decimalSeparator = "."
        f.minimumFractionDigits = digits
        f.maximumFractionDigits = digits
        f.roundingMode = .halfUp
        return f.string(from: NSNumber(value: value)) ?? String(format: "%.\(digits)f", value)
    }

    static func streetBare(_ value: Double, _ code: String, decimals: Int? = nil) -> String {
        let digits = decimals ?? MoneyRounding.minorUnits(code)
        let rounded = MoneyRounding.round(abs(value), decimals: digits)
        return streetNumber(rounded, digits: digits)
    }

    static func streetExact(_ value: Double, _ code: String) -> String {
        let v = MoneyRounding.round(value, to: code)
        return (v < 0 ? "−" : "") + streetSymbol(code) + streetBare(v, code)
    }

    static func streetWhole(_ value: Double, _ code: String) -> String {
        let v = MoneyRounding.round(value, decimals: 0)
        return (v < 0 ? "−" : "") + streetSymbol(code) + streetBare(v, code, decimals: 0)
    }

    static func streetCompact(_ value: Double, _ code: String) -> String {
        let v = MoneyRounding.round(value, to: code)
        return v == v.rounded() ? streetWhole(v, code) : streetExact(v, code)
    }

    static func streetSignedWhole(_ value: Double, _ code: String) -> String {
        let v = MoneyRounding.round(value, decimals: 0)
        if v == 0 { return streetSymbol(code) + "0" }
        return (v > 0 ? "+" : "−") + streetSymbol(code) + streetBare(v, code, decimals: 0)
    }

    static func streetApprox(_ value: Double, _ code: String) -> String {
        let a = abs(value)
        if a >= 100 { return "≈ " + streetWhole(value, code) }
        let one = (a * 10).rounded() / 10
        let text = one == one.rounded() ? streetNumber(one, digits: 0) : streetNumber(one, digits: 1)
        return "≈ " + (value < 0 ? "−" : "") + streetSymbol(code) + text
    }

    /// U4 LedgerFormat.whole / signedWhole（符号同 KeeperMoney，数是 posix）
    static func ledgerWhole(_ value: Double, _ code: String) -> String {
        let body = posixNumber(abs(value), fractionDigits: 0)
        return (value < 0 && body != "0" ? "−" : "") + keeperSymbol(code) + body
    }

    static func ledgerSignedWhole(_ value: Double, _ code: String) -> String {
        let body = posixNumber(abs(value), fractionDigits: 0)
        if body == "0" { return keeperSymbol(code) + body }
        return (value < 0 ? "−" : "+") + keeperSymbol(code) + body
    }

    /// U2 ReceiptFormat.trimmed
    static func receiptTrimmed(_ value: Double, _ code: String) -> String {
        let minor = MoneyRounding.minorUnits(code)
        let rounded = MoneyRounding.fromMinorUnits(MoneyRounding.toMinorUnits(abs(value), code: code).rounded(), code: code)
        if minor == 0 || rounded == rounded.rounded() { return keeperWhole(value, code) }
        return keeperExact(value, code)
    }

    /// U8 BankMoney（符号表同 KeeperMoney，只多一步去空格）
    static func bankSymbol(_ code: String) -> String {
        switch code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() {
        case "GBP": return "£"
        case "USD": return "$"
        case "EUR": return "€"
        case "JPY", "CNY": return "¥"
        case "HKD": return "HK$"
        case "AUD": return "A$"
        case "CAD": return "C$"
        default: return code.uppercased() + " "
        }
    }

    static func bankExact(_ v: Double, _ code: String) -> String {
        (v < 0 ? "−" : "") + bankSymbol(code) + posixNumber(abs(v), fractionDigits: MoneyRounding.minorUnits(code))
    }

    static func bankWhole(_ v: Double, _ code: String) -> String {
        (v < 0 ? "−" : "") + bankSymbol(code) + posixNumber(abs(v).rounded(), fractionDigits: 0)
    }

    static func bankIsWhole(_ v: Double, _ code: String) -> Bool {
        let minor = MoneyRounding.toMinorUnits(abs(v), code: code)
        let scale = pow(10.0, Double(MoneyRounding.minorUnits(code)))
        return minor.truncatingRemainder(dividingBy: scale) == 0
    }

    static func bankCompact(_ v: Double, _ code: String) -> String {
        bankIsWhole(v, code) ? bankWhole(v, code) : bankExact(v, code)
    }

    static func bankSignedExact(_ v: Double, _ code: String) -> String {
        (v < 0 ? "−" : "+") + bankSymbol(code) + posixNumber(abs(v), fractionDigits: MoneyRounding.minorUnits(code))
    }

    static func bankSignedCompact(_ v: Double, _ code: String) -> String {
        (v < 0 ? "−" : "+") + bankCompact(abs(v), code)
    }

    /// U1 StreetMoney.grouped（en_GB 的数）
    static func streetGrouped(_ n: Int) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_GB")
        f.numberStyle = .decimal
        f.usesGroupingSeparator = true
        f.groupingSeparator = ","
        f.decimalSeparator = "."
        f.minimumFractionDigits = 0
        f.maximumFractionDigits = 0
        f.roundingMode = .halfUp
        return f.string(from: NSNumber(value: Double(n))) ?? String(format: "%.0f", Double(n))
    }

    // 日期（U1 StreetDates / U2 ReceiptFormat / U8 BankDates / U9 BillFormat / U10 StickerFormat 各写了一份，写法相同）

    static let monthsEN = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    static let weekdaysEN3 = ["SUN", "MON", "TUE", "WED", "THU", "FRI", "SAT"]

    private static func parts(_ d: Date) -> DateComponents {
        StreetClock.calendar.dateComponents([.year, .month, .day, .hour, .minute, .weekday], from: d)
    }

    static func md(_ d: Date) -> String {
        let c = parts(d)
        return String(format: "%02d.%02d", c.month ?? 0, c.day ?? 0)
    }

    static func hm(_ d: Date) -> String {
        let c = parts(d)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    static func weekday3(_ d: Date) -> String {
        weekdaysEN3[max(0, min(6, (parts(d).weekday ?? 1) - 1))]
    }

    static func monthDay(_ d: Date, lang: String) -> String {
        let c = parts(d)
        let m = max(1, min(12, c.month ?? 1))
        return lang.hasPrefix("zh") ? "\(m) 月 \(c.day ?? 0) 日" : "\(c.day ?? 0) \(monthsEN[m - 1])"
    }

    static func monthDayTime(_ d: Date, lang: String) -> String {
        lang.hasPrefix("zh") ? "\(monthDay(d, lang: lang)) \(hm(d))" : "\(monthDay(d, lang: lang)) · \(hm(d))"
    }

    /// U9 BillFormat.month
    static func billMonth(_ d: Date, lang: String) -> String {
        let m = max(1, min(12, StreetClock.calendar.component(.month, from: d)))
        return L("\(m) 月", monthsEN[m - 1], lang)
    }

    /// U8 BankDates.longDay
    static func bankLongDay(_ d: Date, lang: String) -> String {
        let p = StreetClock.calendar.dateComponents([.month, .day], from: d)
        let m = p.month ?? 1, day = p.day ?? 1
        return L("\(m) 月 \(day) 日", "\(day) \(PeriodEngine.englishMonths[max(1, min(12, m))])", lang)
    }

    /// E3 BankKit.ordinal（U8 / U9 转调它）与 U1 StreetDates.ordinal 写法不同、结果相同
    static func ordinal(_ n: Int) -> String {
        let suffix: String
        switch n % 100 {
        case 11, 12, 13: suffix = "th"
        default:
            switch n % 10 {
            case 1: suffix = "st"
            case 2: suffix = "nd"
            case 3: suffix = "rd"
            default: suffix = "th"
            }
        }
        return "\(n)\(suffix)"
    }

    /// U9 BillFormat.day
    static func billDay(_ n: Int, lang: String) -> String {
        L("\(n) 号", ordinal(n), lang)
    }
}
