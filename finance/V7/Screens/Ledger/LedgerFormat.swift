//
//  LedgerFormat.swift
//  finance · v7 屏幕组 U4（账本频道）
//
//  账本几屏的金额写法。K2 对拍（`STFormatParityTests`）后 `symbol` / `exact` / `plain` 转调设计层 `STMoney`；`whole` / `signedWhole`
//  11-10 跟上（设计层也改成 (−½, 0) 之间「£0」、零「£0」，两边一样了）；只有 `cell` 是这一组自己的取整（half-down，见下）。
//  · 符号：同 `STMoney.symbol`（稿里出现过的 £ ¥ $ € 等；其余印三字母码加空格）。
//  · 数字：固定 en_US_POSIX 的千分位「,」与小数点「.」（稿图写法；不随设备地区漂），小数位 = 币种最小单位
//    （GBP 2 位、JPY 0 位，`MoneyRounding.minorUnits`）。
//  · 负数前缀真减号「−」（U+2212，稿图「比 9 月 −£350」）。
//
//  ⚠️ 格子的取整（FIXTURE §8-4「交给 U4 定」）：10 屏格子 23 号 £48.50 印「£48」、24 号 £49.50 印「£49」、6 号 £1,245.79 印「£1,246」
//     —— 只有「四舍五入、正好 .5 时往零的方向」（half-down）三格同时对得上（截断给 £1,245，普通四舍五入给 £49 / £50）。
//     所以 `cell` 用 half-down；整数总额（strip、月结单、电力）用普通四舍五入（`whole`）。
//

import Foundation

enum LedgerFormat {

    /// 币种符号（`STMoney.symbol`）。
    static func symbol(_ code: String) -> String { STMoney.symbol(code) }

    /// 只给 `cell` 用（half-down）；其余写法都走 `STMoney`。
    private static func number(_ value: Double, fractionDigits: Int, rounding: NumberFormatter.RoundingMode) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.numberStyle = .decimal
        f.usesGroupingSeparator = true
        f.groupingSeparator = ","
        f.groupingSize = 3
        f.decimalSeparator = "."
        f.minimumFractionDigits = fractionDigits
        f.maximumFractionDigits = fractionDigits
        f.roundingMode = rounding
        return f.string(from: NSNumber(value: value)) ?? String(value)
    }


    /// 整数金额「£2,098」（strip、月结单总额、电力、抽屉里的平均）。负数「−£350」= `STMoney.whole`。
    static func whole(_ value: Double, _ code: String) -> String { STMoney.whole(value, code) }

    /// 账本格子里的整数「£48」：half-down（见文件头）。
    static func cell(_ value: Double, _ code: String) -> String {
        let body = number(abs(value), fractionDigits: 0, rounding: .halfDown)
        return (value < 0 && body != "0" ? "−" : "") + symbol(code) + body
    }

    /// 精确金额「£41.80」/「¥12,480」。
    static func exact(_ value: Double, _ code: String) -> String { STMoney.exact(value, code) }

    /// 小票行右边那一列：不带符号「388.00」「1,228.00」「12,480」（11 / 31 屏的长小票）。负数不带「−」，由行的 kind 上色加「+」。
    static func plain(_ value: Double, _ code: String) -> String { STMoney.bare(value, code) }

    /// 带正负号的整数「+£86」「−£350」；0 =「£0」= `STMoney.signed`。
    static func signedWhole(_ value: Double, _ code: String) -> String { STMoney.signed(value, code) }

    /// 一串按币种的合计 →「£41.80 · ¥12,480」（精确金额；⛔ 不跨币种相加）。
    static func exactList(_ totals: [CurrencyTotal]) -> String {
        totals.map { exact($0.total, $0.currency) }.joined(separator: " · ")
    }
}
