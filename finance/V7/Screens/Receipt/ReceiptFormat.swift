//
//  ReceiptFormat.swift
//  finance · v7 屏幕组 U2（进店与小票）
//
//  U2 这一组的金额 / 日期写法（契约 §6 的口径：没有百分比、不跨币种求和、店面整数、小票两位小数）。
//  K2 起转调设计层的 `STMoney` / `STDates`（`finance/V7/Design/STFormat.swift`）：exact / whole / plain / symbol 与
//  dot / hm / weekday3 / monthDay / monthDayTime 是一行转调，输出逐字不变（`STFormatParityTests` 钉着）。
//  `trimmed` 11-10 也转了（= `STMoney.compact`；(−½ 分, 0) 之间按设计层印「£0」）。`editable` 是输入框的写法、`relative*` 是日期的句子，留在这里。
//  日期一律 `StreetClock.calendar`；英文月份缩写钉死（不跟系统地区漂，同 E1 / E6 的做法）。
//

import Foundation

enum ReceiptFormat {

    // MARK: - 金额

    /// 「£49.50」（负数「−£35.00」）。
    static func exact(_ value: Double, _ code: String) -> String { STMoney.exact(value, code) }

    /// 「£2,098」（店面、月总额、电力用整数）。
    static func whole(_ value: Double, _ code: String) -> String { STMoney.whole(value, code) }

    /// 整数就不带小数（18 屏「付款 £96 → 吃饭 £24」、掌柜那句「一共 £96」），否则同 `exact` = `STMoney.compact`。
    static func trimmed(_ value: Double, _ code: String) -> String { STMoney.compact(value, code) }

    /// 小票行里的数（不带币种符号、不带正负号）：「24.50」「1,180」（日元没有小数）。
    static func plain(_ value: Double, _ code: String) -> String { STMoney.bare(value, code) }

    /// 输入框里的数（不分组）：「24.50」「32」—— 预填草稿 / 改金额弹层用。整数不带小数点。
    static func editable(_ value: Double, _ code: String) -> String {
        let minor = MoneyRounding.minorUnits(code)
        let units = MoneyRounding.toMinorUnits(abs(value), code: code).rounded()
        let rounded = MoneyRounding.fromMinorUnits(units, code: code)
        if minor == 0 || rounded == rounded.rounded() { return String(Int(rounded)) }
        return String(format: "%.\(minor)f", rounded)
    }

    /// 币种符号（去掉 `STMoney.symbol` 给三字母码补的空格）。
    static func symbol(_ code: String) -> String { STMoney.symbol(code).trimmingCharacters(in: .whitespaces) }

    /// 金额框左下那行：「£ GBP」；没有符号的币种只印三字母码。
    static func boxCurrency(_ code: String) -> String {
        let c = code.uppercased()
        let s = symbol(c)
        return s == c ? c : "\(s) \(c)"
    }

    // MARK: - 日期

    static let weekdaysENShort = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
    static let weekdaysZH = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]

    private static func parts(_ d: Date) -> DateComponents {
        StreetClock.calendar.dateComponents([.year, .month, .day, .hour, .minute, .weekday], from: d)
    }

    /// 「11.24」（小票头、改时间的确认钮）。
    static func dot(_ d: Date) -> String { STDates.md(d) }

    /// 「14:03」。
    static func hm(_ d: Date) -> String { STDates.hm(d) }

    /// 「TUE」（稿里中英两版的日期格都印英文三个字母：40 屏「18 WED」）。
    static func weekday3(_ d: Date) -> String { STDates.weekday3(d) }

    /// 「11 月 23 日」/「23 Nov」。
    static func monthDay(_ d: Date, lang: String = AppLanguage.current) -> String { STDates.monthDay(d, lang: lang) }

    /// 「11 月 23 日 12:30」/「23 Nov · 12:30」（14 屏 TIME；英文照词典 `# 月 # 日 #`）。
    static func monthDayTime(_ d: Date, lang: String = AppLanguage.current) -> String { STDates.monthDayTime(d, lang: lang) }

    /// 「今天 14:03」/「昨天 12:30」/「11.22 周日 19:40」（06 / 07 / 18 的 TIME；英文「Today 14:03」「11.22 Sun 19:40」）。
    static func relative(_ d: Date, now: Date, lang: String = AppLanguage.current) -> String {
        let cal = StreetClock.calendar
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: d), to: cal.startOfDay(for: now)).day ?? 99
        let zh = lang.hasPrefix("zh")
        switch days {
        case 0: return (zh ? "今天 " : "Today ") + hm(d)
        case 1: return (zh ? "昨天 " : "Yesterday ") + hm(d)
        default:
            let w = max(0, min(6, (parts(d).weekday ?? 1) - 1))
            return "\(dot(d)) \(zh ? weekdaysZH[w] : weekdaysENShort[w]) \(hm(d))"
        }
    }

    /// 「今天 / 昨天 / 前天 / 11.20」（掌柜那句「上次是昨天 Nando’s」）。
    static func relativeDay(_ d: Date, now: Date, lang: String = AppLanguage.current) -> String {
        let cal = StreetClock.calendar
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: d), to: cal.startOfDay(for: now)).day ?? 99
        switch days {
        case 0: return L("今天", "today", lang)
        case 1: return L("昨天", "yesterday", lang)
        case 2: return L("前天", "two days ago", lang)
        default: return lang.hasPrefix("zh") ? dot(d) : monthDay(d, lang: lang)
        }
    }

    /// 小票头：「RECEIPT · 11.24」。
    static func receiptHead(_ d: Date) -> String { "RECEIPT · \(dot(d))" }

    /// 小票号：「No.0412」（FIXTURE §8-14：小票号不入库、UI 现算 —— 见 `ReceiptRules.receiptNumber`）。
    static func receiptNo(_ n: Int) -> String { String(format: "No.%04d", max(0, n)) }
}
