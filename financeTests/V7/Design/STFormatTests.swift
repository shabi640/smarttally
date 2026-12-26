//
//  STFormatTests.swift
//  v7 设计层 · 契约 §6 的 `STMoney` / `STDates` 与英文直引号（D2）
//
//  ① 契约 §6 的例子逐字；② 和现在各组在用的写法逐字相同（E7 `KeeperMoney`、U1 `StreetDates`、U2 `ReceiptFormat`）——
//     「一份真相」先保证换过去不改屏幕上的任何一个字；③ `ST.t` 的英文换直引号、中文不动。
//  日期用 `StreetClock.calendar`（test.sh 钉 TZ Europe/London），两边同一个日历，不改全局状态。
//

import Testing
import Foundation
@testable import finance

@Suite(.v7Serial)
struct STFormatTests {

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 9, _ min: Int = 41) -> Date {
        StreetClock.calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    // MARK: 金额

    @Test func moneyContractExamples() {
        #expect(STMoney.exact(49.5, "GBP") == "£49.50")
        #expect(STMoney.whole(2098, "GBP") == "£2,098")
        #expect(STMoney.whole(2097.79, "GBP") == "£2,098")
        #expect(STMoney.signed(86, "GBP") == "+£86")
        #expect(STMoney.signed(-6, "GBP") == "−£6")
        #expect(STMoney.signed(24.5, "GBP", whole: false) == "+£24.50")
        #expect(STMoney.exact(1180, "JPY") == "¥1,180")
        #expect(STMoney.exact(-35, "GBP") == "−£35.00")
        #expect(STMoney.whole(12480, "JPY") == "¥12,480")
        #expect(STMoney.compact(62, "GBP") == "£62")
        #expect(STMoney.compact(73.8, "GBP") == "£73.80")
        #expect(STMoney.compact(24.999, "GBP") == "£25")
        #expect(STMoney.compact(1180.4, "JPY") == "¥1,180")
        #expect(STMoney.bare(24.5, "GBP") == "24.50")
        #expect(STMoney.bare(-1180, "JPY") == "1,180")
        #expect(STMoney.approx(310.2, "GBP") == "≈ £310")
        #expect(STMoney.approx(2.62, "GBP") == "≈ £2.6")
        #expect(STMoney.approx(20.01, "GBP") == "≈ £20")
        #expect(STMoney.grouped(1318) == "1,318")
        #expect(STMoney.symbol("chf") == "CHF ")
        #expect(STMoney.exact(12, "CHF") == "CHF 12.00")
    }

    @Test func compactAndBareMatchReceiptFormat() {
        var diffs: [String] = []
        for c in ["GBP", "JPY", "USD"] {
            for v in [0, 4.6, 24.5, 62, 96, 1180, 2097.79, -35.5] as [Double] {
                if STMoney.compact(v, c) != ReceiptFormat.trimmed(v, c) { diffs.append("compact \(v) \(c)") }
                if STMoney.bare(v, c) != ReceiptFormat.plain(v, c) { diffs.append("bare \(v) \(c)") }
            }
        }
        #expect(diffs.isEmpty, "和 ReceiptFormat 不一样：\(diffs.joined(separator: "; "))")
    }

    // MARK: 日期

    @Test func datesContractExamples() {
        let d = date(2026, 11, 24)          // 星期二
        #expect(STDates.md(d) == "11.24")
        #expect(STDates.weekday3(d) == "TUE")
        #expect(STDates.mdWeekday(d) == "11.24 TUE")
        #expect(STDates.mdWeekdayDay(d, day: 24, lang: "zh-Hans") == "11.24 TUE · 第 24 天")
        #expect(STDates.mdWeekdayDay(d, day: 24, lang: "en") == "11.24 TUE · Day 24")
        #expect(STDates.hm(d) == "09:41")
        #expect(STDates.monthDay(d, lang: "zh-Hans") == "11 月 24 日")
        #expect(STDates.monthDay(d, lang: "en") == "24 Nov")
        #expect(STDates.monthDayTime(d, lang: "zh-Hans") == "11 月 24 日 09:41")
        #expect(STDates.monthDayTime(d, lang: "en") == "24 Nov · 09:41")
        #expect(STDates.longDay(d, lang: "zh-Hans") == "11 月 24 日 星期二")
        #expect(STDates.longDay(d, lang: "en") == "Tuesday 24 November")
        #expect(STDates.md(date(2026, 8, 1)) == "08.01")
        #expect(STDates.dayOfMonth(6, lang: "zh-Hans") == "6 号")
        #expect(STDates.dayOfMonth(6, lang: "en") == "6th")
        #expect(STDates.month(10, lang: "en") == "Oct")
        #expect(STDates.month(11, lang: "zh-Hans") == "11 月")
        let ords = [1, 2, 3, 4, 11, 12, 13, 21, 22, 23, 101, 111].map(STDates.ordinal)
        #expect(ords == ["1st", "2nd", "3rd", "4th", "11th", "12th", "13th", "21st", "22nd", "23rd", "101st", "111th"])
    }

    @Test func datesMatchStreetDatesAndReceiptFormat() {
        let dates = [date(2026, 11, 24), date(2026, 1, 1, 0, 0), date(2026, 12, 31, 23, 59), date(2027, 2, 28, 12, 30),
                     date(2026, 8, 1, 8, 12), date(2026, 10, 25, 1, 30)]
        var diffs: [String] = []
        for d in dates {
            if STDates.md(d) != StreetDates.md(d) || STDates.md(d) != ReceiptFormat.dot(d) { diffs.append("md \(d)") }
            if STDates.weekday3(d) != StreetDates.weekday(d) || STDates.weekday3(d) != ReceiptFormat.weekday3(d) { diffs.append("weekday \(d)") }
            if STDates.mdWeekday(d) != StreetDates.mdWeekday(d) { diffs.append("mdWeekday \(d)") }
            if STDates.hm(d) != StreetDates.hm(d) || STDates.hm(d) != ReceiptFormat.hm(d) { diffs.append("hm \(d)") }
            if STDates.monthDay(d, lang: "en") != StreetDates.dayMonthEN(d) { diffs.append("dayMonthEN \(d)") }
            for lang in ["zh-Hans", "en"] {
                if STDates.monthDay(d, lang: lang) != ReceiptFormat.monthDay(d, lang: lang) { diffs.append("monthDay \(lang) \(d)") }
                if STDates.monthDayTime(d, lang: lang) != ReceiptFormat.monthDayTime(d, lang: lang) { diffs.append("monthDayTime \(lang) \(d)") }
            }
        }
        for n in 1...40 where STDates.ordinal(n) != StreetDates.ordinal(n) { diffs.append("ordinal \(n)") }
        for m in 1...12 {
            for lang in ["zh-Hans", "en"] where STDates.month(m, lang: lang) != StreetDates.monthLabel(m, lang: lang) {
                diffs.append("month \(m) \(lang)")
            }
        }
        #expect(diffs.isEmpty, "和现有写法不一样：\(diffs.joined(separator: "; "))")
    }

    // MARK: 英文直引号

    @Test func englishGetsStraightQuotesChineseUntouched() {
        #expect(ST.straightQuotes("Nando’s “32” ‘x’") == "Nando's \"32\" 'x'")
        #expect(ST.straightQuotes("no quotes · £4.60") == "no quotes · £4.60")
        #expect(ST.t("「中」“好”", "I’ll print “it”", true) == "I'll print \"it\"")
        #expect(ST.t("「中」“好”", "I’ll print “it”", false) == "「中」“好”")
    }
}
