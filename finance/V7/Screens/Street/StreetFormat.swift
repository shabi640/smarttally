//
//  StreetFormat.swift
//  finance · v7 屏幕组 U1（街区）—— 金额 / 日期的写法
//
//  为什么不直接用 `MoneyFormatter`：它跟设备地区走（同一笔钱在 fr_FR 上印「49,50 £」），而稿图（中 / 英两套）一律是
//  「£49.50」「£2,098」「¥12,480」这种写法（CONTRACTS §6 的 `STMoney` 口径；设计层没有出 STMoney，这里先补一份，
//  见 U1-NOTES ⑤）。分组「,」、小数「.」、负号用真减号「−」（11 屏「比 9 月 −£350」）。
//  位数跟币种（`MoneyRounding.minorUnits`：GBP 2、JPY 0），取整同 App 唯一的舍入口径（`MoneyRounding.round`）。
//
//  日期：稿图的「11.24 TUE」「SINCE 08.01」「RECEIPT · 11.24」都是两位月.两位日 + 英文星期缩写大写（中英同一种），
//  时刻「08:12」；英文的「22 Nov」照 UI-SPEC §12.2。
//
//  K2 对拍（`STFormatParityTests`）后 `grouped` 与 `StreetDates` 的 md / weekday / mdWeekday / hm / dayMonthEN / ordinal 转调设计层；
//  `StreetMoney` 其余几个 11-10 总控统一口径时也转了（夹具上一个字不变；边角按设计层：表外币种印三字母码加空格「SEK 1.00」、
//  ₩ / ₹ 进了设计层的表、取整照 halfUp、(−½, 0) 之间和零都不带正负号）。这个文件现在只剩转调和 `normalized` / `plural` 两个自己的。
//

import Foundation

enum StreetMoney {

    /// 币种符号 = `STMoney.symbol`（£ ¥ $ € HK$ A$ C$ ₩ ₹；其余三字母码加空格）。
    static func symbol(_ code: String) -> String { STMoney.symbol(code) }

    static func normalized(_ code: String) -> String {
        code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    /// 不带符号的数（小票行：「4.60」「1,280」；固定账单店面：「1,200」）。负数也只印绝对值 —— 正负由调用处的颜色 / 「+」表达。
    /// `decimals` 指定位数（天上那串的整数「1,200」用 0）。
    static func bare(_ value: Double, _ code: String, decimals: Int? = nil) -> String {
        STMoney.bare(value, digits: decimals ?? MoneyRounding.minorUnits(code))
    }

    /// 精确金额「£49.50」「¥12,480」；负数「−£35.00」。
    static func exact(_ value: Double, _ code: String) -> String { STMoney.exact(value, code) }

    /// 整数金额「£2,098」（店面、月总额、电力 —— 契约 §6）；负数「−£40」。
    static func whole(_ value: Double, _ code: String) -> String { STMoney.whole(value, code) }

    /// 整数就不带小数，否则精确（49 纸条「上回 £62」；£61.37 照印）。
    static func compact(_ value: Double, _ code: String) -> String { STMoney.compact(value, code) }

    /// 带符号的整数差「+£86」「−£40」「£0」（比上月同期）。
    static func signedWhole(_ value: Double, _ code: String) -> String { STMoney.signed(value, code) }

    /// 「≈ 只是参考」的折算（25 屏「≈ £310」「≈ £2.6」「≈ £20」）：≥ 100 取整，否则一位小数、去掉「.0」。
    static func approx(_ value: Double, _ code: String) -> String { STMoney.approx(value, code) }

    /// 千分位：1,318（章、张数）。
    static func grouped(_ n: Int) -> String { STMoney.grouped(n) }
}

enum StreetDates {

    /// 「11.24」「08.01」：两位月.两位日。
    static func md(_ d: Date, calendar: Calendar = StreetClock.calendar) -> String { STDates.md(d, calendar: calendar) }

    /// 「TUE」：英文星期缩写，大写（中英稿一样）。
    static func weekday(_ d: Date, calendar: Calendar = StreetClock.calendar) -> String { STDates.weekday3(d, calendar: calendar) }

    /// 「11.24 TUE」
    static func mdWeekday(_ d: Date, calendar: Calendar = StreetClock.calendar) -> String { STDates.mdWeekday(d, calendar: calendar) }

    /// 「08:12」
    static func hm(_ d: Date, calendar: Calendar = StreetClock.calendar) -> String { STDates.hm(d, calendar: calendar) }

    /// 英文「23 Nov」（UI-SPEC §12.2）。
    static func dayMonthEN(_ d: Date, calendar: Calendar = StreetClock.calendar) -> String {
        STDates.monthDay(d, lang: "en", calendar: calendar)
    }

    /// 月份：「11 月」/「Nov」（天上那串的标签）= `STDates.month`（越界的月份夹到 1…12）。
    static func monthLabel(_ month: Int, lang: String = AppLanguage.current) -> String { STDates.month(month, lang: lang) }

    /// 英文序数：1st 2nd 3rd 4th … 11th 12th 13th … 21st 22nd 23rd（词典 `O()`）。
    static func ordinal(_ n: Int) -> String { STDates.ordinal(n) }

    /// 英文复数：1 receipt / 3 receipts（词典 `P()`）。
    static func plural(_ n: Int, _ word: String, _ pluralWord: String? = nil) -> String {
        "\(StreetMoney.grouped(n)) \(n == 1 ? word : (pluralWord ?? word + "s"))"
    }
}
