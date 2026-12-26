//
//  STFormat.swift
//  v7 设计层 · 金额与日期的写法（契约 §6 的 `STMoney` / `STDates`，D2 补；一份真相）
//
//  为什么要一份：P0-B 没交这两样，屏幕组各写了各的（E7 `KeeperMoney`、U1 `StreetMoney` / `StreetDates`、U2 `ReceiptFormat`、
//  U4 `LedgerFormat`、U5 `ShopMoney`、U8 `BankMoney` / `BankDates`、U9 `BillFormat`、U10 `StickerFormat`、W `StreetWidgetMoney`），
//  符号表、取整、整数判定各有出入。这里定一份：
//  · 金额：E7 `KeeperMoney` 的写法（它和 U1 / U2 / U4 / U5 / U7 / U8 / U9 / U10 的替身现在全是一行转调这里；K2 + 11-10 两批，
//    `STFormatParityTests` 钉着「转调前后夹具上一个字不变」）。11-10 统一口径时定的三条：码两头的空格先去掉再查表（U8 的做法）、
//    印出来全是 0 的数不带正负号（U1 / U4 的做法：「£0」，不是「−£0」「+£0」）、KRW / INR 进符号表（₩ / ₹，1.0 `CurrencyMarks` 认的符号）。
//    数字一律 en_US_POSIX：分组「,」、小数「.」、四舍五入（halfUp），不跟设备地区（fr_FR 上 MoneyFormatter 会印「49,50 £」）；
//    位数跟币种（`MoneyRounding.minorUnits`：GBP 2、JPY 0）；负号是真减号「−」（11 屏「比 9 月 −£350」）。
//  · 日期：稿图中英两套的「11.24」「TUE」「08:12」「23 Nov」「6th」—— 与 U1 `StreetDates`、U2 `ReceiptFormat` 逐字相同（测试钉着）；
//    契约 §6 另外两种（「11 月 24 日 星期二」/「Tuesday 24 November」、「6 号」/「6th」）补在这里。日历一律 `StreetClock.calendar`。
//  ⚠️ 这里是实现本身，⛔ 不要转调回 `KeeperMoney`（各组的替身以后改成转调这里，反过来会无限递归）。
//  各组的替身已全部转调这一份（D2-NOTES / K2-NOTES ③）；小组件那边的 `StreetWidgetMoney` 不在同一个 target、抄的是同一张表（改口径两边一起改）。
//

import Foundation

// MARK: - 金额

enum STMoney {

    /// 币种符号（稿里出现过的几种 + 常见几种；其余印三字母码加一个空格：「CHF 12.00」）。码两头的空格先去掉再查表（模板里存的码可能带空格）。
    static func symbol(_ code: String) -> String {
        switch code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() {
        case "GBP": return "£"
        case "USD": return "$"
        case "EUR": return "€"
        case "JPY", "CNY": return "¥"
        case "HKD": return "HK$"
        case "AUD": return "A$"
        case "CAD": return "C$"
        case "KRW": return "₩"
        case "INR": return "₹"
        case let c: return c + " "
        }
    }

    /// 印出来全是 0 的数（「0」「0.00」）不带正负号：−0.3 取整印「£0」不印「−£0」，差额 0 印「£0」不印「+£0」。
    private static func isZero(_ body: String) -> Bool { body.contains("0") && !body.contains { $0 >= "1" && $0 <= "9" } }

    /// `exact(49.5, "GBP") → "£49.50"`；`exact(1180, "JPY") → "¥1,180"`；负数「−£35.00」；(−½ 分, 0) 之间「£0.00」。
    static func exact(_ value: Double, _ code: String) -> String {
        let body = number(abs(value), fractionDigits: MoneyRounding.minorUnits(code))
        return (value < 0 && !isZero(body) ? "−" : "") + symbol(code) + body
    }

    /// `whole(2097.79, "GBP") → "£2,098"`（店面、月总额、电力用整数）；负数「−£40」；(−½, 0) 之间「£0」。
    static func whole(_ value: Double, _ code: String) -> String {
        let body = number(abs(value).rounded(), fractionDigits: 0)
        return (value < 0 && !isZero(body) ? "−" : "") + symbol(code) + body
    }

    /// `signed(86, "GBP") → "+£86"`；负数「−£6」；零「£0」不带号；`whole: false` 印到分「+£24.50」。
    static func signed(_ value: Double, _ code: String, whole useWhole: Bool = true) -> String {
        let body = useWhole ? whole(abs(value), code) : exact(abs(value), code)
        return isZero(body) ? body : (value < 0 ? "−" : "+") + body
    }

    /// 带正负号、整数不带小数（43 屏「+£32」、有零头「+£31.50」）；零「£0」。
    static func signedCompact(_ value: Double, _ code: String) -> String {
        let body = compact(abs(value), code)
        return isZero(body) ? body : (value < 0 ? "−" : "+") + body
    }

    /// 整数就不带小数、有零头就印到分（49 纸条「上回 £62」、13 屏「£73.80」、18 屏「一共 £96」）；日元一律整数。
    /// 先按币种位数取整再判（24.999 英镑 = £25）。
    static func compact(_ value: Double, _ code: String) -> String {
        let r = MoneyRounding.round(value, to: code)
        return (MoneyRounding.minorUnits(code) == 0 || r == r.rounded()) ? whole(r, code) : exact(r, code)
    }

    /// 不带符号、不带正负的数（小票行右边那格「24.50」「1,180」）：位数跟币种。
    static func bare(_ value: Double, _ code: String) -> String {
        bare(value, digits: MoneyRounding.minorUnits(code))
    }

    /// 同上、指定位数（天上那串的「1,200」用 0 位；输入框里的数先按这个印再去掉「,」）。
    static func bare(_ value: Double, digits: Int) -> String {
        number(abs(value), fractionDigits: digits)
    }

    /// 「≈ 只是参考」的折算（25 屏「≈ £310」「≈ £2.6」）：≥ 100 取整，否则一位小数、去掉「.0」。
    static func approx(_ value: Double, _ code: String) -> String {
        let a = abs(value)
        if a >= 100 { return "≈ " + whole(value, code) }
        let one = (a * 10).rounded() / 10
        let body = number(one, fractionDigits: one == one.rounded() ? 0 : 1)
        return "≈ " + (value < 0 && !isZero(body) ? "−" : "") + symbol(code) + body
    }

    /// 千分位整数：1,318（章、张数）。
    static func grouped(_ n: Int) -> String {
        number(Double(n), fractionDigits: 0)
    }

    private static func number(_ value: Double, fractionDigits: Int) -> String {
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
}

// MARK: - 日期

enum STDates {

    static let weekdays3 = ["SUN", "MON", "TUE", "WED", "THU", "FRI", "SAT"]
    static let weekdaysLongEN = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
    static let weekdaysZH = ["星期日", "星期一", "星期二", "星期三", "星期四", "星期五", "星期六"]
    static let monthsShortEN = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    static let monthsLongEN = ["January", "February", "March", "April", "May", "June", "July", "August", "September",
                               "October", "November", "December"]

    private static func parts(_ d: Date, _ cal: Calendar) -> DateComponents {
        cal.dateComponents([.year, .month, .day, .hour, .minute, .weekday], from: d)
    }

    private static func weekdayIndex(_ c: DateComponents) -> Int { max(0, min(6, (c.weekday ?? 1) - 1)) }
    private static func monthIndex(_ c: DateComponents) -> Int { max(0, min(11, (c.month ?? 1) - 1)) }

    /// 「11.24」「08.01」：两位月.两位日（小票头、SINCE、日期格；中英一样）。
    static func md(_ d: Date, calendar: Calendar = StreetClock.calendar) -> String {
        let c = parts(d, calendar)
        return String(format: "%02d.%02d", c.month ?? 0, c.day ?? 0)
    }

    /// 「TUE」：英文星期缩写、大写（中英稿一样）。
    static func weekday3(_ d: Date, calendar: Calendar = StreetClock.calendar) -> String {
        weekdays3[weekdayIndex(parts(d, calendar))]
    }

    /// 「11.24 TUE」
    static func mdWeekday(_ d: Date, calendar: Calendar = StreetClock.calendar) -> String {
        "\(md(d, calendar: calendar)) \(weekday3(d, calendar: calendar))"
    }

    /// 「11.24 TUE · 第 24 天」/「11.24 TUE · Day 24」（契约 §6；第几天由调用方算好传进来）。
    static func mdWeekdayDay(_ d: Date, day: Int, lang: String = AppLanguage.current,
                             calendar: Calendar = StreetClock.calendar) -> String {
        "\(mdWeekday(d, calendar: calendar)) · " + (lang.hasPrefix("zh") ? "第 \(day) 天" : "Day \(day)")
    }

    /// 「08:12」
    static func hm(_ d: Date, calendar: Calendar = StreetClock.calendar) -> String {
        let c = parts(d, calendar)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    /// 「11 月 23 日」/「23 Nov」（UI-SPEC §12.2）。
    static func monthDay(_ d: Date, lang: String = AppLanguage.current, calendar: Calendar = StreetClock.calendar) -> String {
        let c = parts(d, calendar)
        return lang.hasPrefix("zh") ? "\(monthIndex(c) + 1) 月 \(c.day ?? 0) 日" : "\(c.day ?? 0) \(monthsShortEN[monthIndex(c)])"
    }

    /// 「11 月 23 日 12:30」/「23 Nov · 12:30」（14 屏 TIME；英文照词典 `# 月 # 日 #`）。
    static func monthDayTime(_ d: Date, lang: String = AppLanguage.current, calendar: Calendar = StreetClock.calendar) -> String {
        let md = monthDay(d, lang: lang, calendar: calendar)
        return lang.hasPrefix("zh") ? "\(md) \(hm(d, calendar: calendar))" : "\(md) · \(hm(d, calendar: calendar))"
    }

    /// 「11 月 24 日 星期二」/「Tuesday 24 November」（契约 §6）。
    static func longDay(_ d: Date, lang: String = AppLanguage.current, calendar: Calendar = StreetClock.calendar) -> String {
        let c = parts(d, calendar)
        let w = weekdayIndex(c)
        if lang.hasPrefix("zh") { return "\(monthIndex(c) + 1) 月 \(c.day ?? 0) 日 \(weekdaysZH[w])" }
        return "\(weekdaysLongEN[w]) \(c.day ?? 0) \(monthsLongEN[monthIndex(c)])"
    }

    /// 月份：「11 月」/「Nov」（契约 §6「Oct / Nov」）。
    static func month(_ month: Int, lang: String = AppLanguage.current) -> String {
        let i = max(0, min(11, month - 1))
        return lang.hasPrefix("zh") ? "\(i + 1) 月" : monthsShortEN[i]
    }

    /// 每月几号：「6 号」/「6th」（契约 §6；固定账单、结账日）。
    static func dayOfMonth(_ n: Int, lang: String = AppLanguage.current) -> String {
        lang.hasPrefix("zh") ? "\(n) 号" : ordinal(n)
    }

    /// 英文序数：1st 2nd 3rd 4th … 11th 12th 13th … 21st 22nd 23rd（词典 `O()`）。
    static func ordinal(_ n: Int) -> String {
        let v = n % 100
        if (11...13).contains(v) { return "\(n)th" }
        switch n % 10 {
        case 1: return "\(n)st"
        case 2: return "\(n)nd"
        case 3: return "\(n)rd"
        default: return "\(n)th"
        }
    }
}
