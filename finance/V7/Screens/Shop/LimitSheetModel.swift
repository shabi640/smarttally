//
//  LimitSheetModel.swift
//  finance · v7 U5 店 —— 41 定额度那一层的纯逻辑（单测直接测）
//
//  · `LimitSheetPurpose`：同一层弹层的三种用法（UI-SPEC §3.12「店页的额度行、开新店的 LIMIT、账单的金额都是它」）。
//  · `LimitChips`：常用数芯片（稿图 41：现在 £120 ⇒ £100 / £120 · 现在 / £150 / £200）。
//  · `LimitDraft`：数字键盘改金额框里的字。
//

import Foundation

/// 金额框左边那串：「£ GBP / 月」。符号就是三字母代码的币种（越南盾 VND）只印一次：「VND / 月」；有专门符号的币种照旧「符号 + 空格 + 代码」。
enum LimitBoxLabel {
    static func text(_ currency: String, lang: String = AppLanguage.current) -> String {
        let symbol = ShopMoney.symbol(currency).trimmingCharacters(in: .whitespaces)
        let head = symbol == currency ? currency : "\(symbol) \(currency)"
        return L("\(head) / 月", "\(head) / month", lang)
    }
}

/// 41 这一层是给谁用的。
enum LimitSheetPurpose: Hashable {
    /// 12 / 13 店页的额度行（`STSheet.limit(shopID:)`）：确认 → `ShopsEngine.setLimit`（可撤销），关弹层。
    case shopLimit(shopID: UUID)
    /// 24 开新店的 LIMIT：店还没开，⛔ 不写库，只把数交回去（`onCommit`；nil = 不要额度）。
    case newShopLimit(shopName: String, current: Double?)
    /// 28 固定账单的 AMOUNT（U9 复用）：⛔ 不写库，只把数交回去（`onCommit` 收到的永远不是 nil）。
    /// title / sub 给了就用给的（账单页自己最清楚那一行该说什么），nil = 用这里的默认句。
    case billAmount(billName: String, current: Double?, title: String? = nil, sub: String? = nil)

    /// 有没有「不要额度」那颗橙色芯片：只有「现在有额度」的时候才有得「不要」；账单的金额永远要有。
    func allowsNone(hasCurrent: Bool) -> Bool {
        switch self {
        case .shopLimit, .newShopLimit: return hasCurrent
        case .billAmount: return false
        }
    }
}

/// 常用数芯片。
enum LimitChips {

    /// 「好记的数」一个十进位里的几档：1 1.2 1.5 2 2.5 3 4 5 6 8（× 10ⁿ）—— 120 的邻居是 100 和 150、200，
    /// 和稿图 41 那四颗一样。
    static let steps: [Double] = [1, 1.2, 1.5, 2, 2.5, 3, 4, 5, 6, 8]

    /// 四颗芯片的金额（升序）：现在的额度（没有就用「建议的起点」）+ 它下面一档 + 上面两档；
    /// 已经是最小的那档时改成它 + 上面三档。
    /// - Parameters:
    ///   - current: 现在的额度（没定 = nil）。
    ///   - hint: 没定额度时的参考（店页给本月花了多少）：取不小于它的那个好记的数。
    ///   - fallback: 两样都没有时的起点（24 开新店的占位写「比如 60 / 月」⇒ 60）。
    static func amounts(current: Double?, hint: Double? = nil, fallback: Double = 100) -> [Double] {
        let anchor: Double
        if let current, current > 0 {
            anchor = current
        } else if let hint, hint > 0 {
            anchor = niceCeil(hint)
        } else {
            anchor = fallback
        }
        let down = below(anchor)
        var out: [Double] = []
        if let down { out.append(down) }
        out.append(anchor)
        var x = anchor
        while out.count < 4 {
            x = above(x)
            out.append(x)
        }
        return out
    }

    /// 不小于 `x` 的最小好记的数（388 → 400；120 → 120）。
    static func niceCeil(_ x: Double) -> Double {
        guard x > 0 else { return steps[0] }
        var e = floor(log10(x))
        while true {
            let p = pow(10, e)
            for s in steps {
                let v = round6(s * p)
                if v >= round6(x) { return v }
            }
            e += 1
        }
    }

    /// 比 `x` 大的最小好记的数（120 → 150；135 → 150）。
    static func above(_ x: Double) -> Double {
        var e = floor(log10(max(x, 1e-9)))
        while true {
            let p = pow(10, e)
            for s in steps {
                let v = round6(s * p)
                if v > round6(x) { return v }
            }
            e += 1
        }
    }

    /// 比 `x` 小的最大好记的数（120 → 100；135 → 120）；`x` 已经 ≤ 1 时没有（nil）。
    static func below(_ x: Double) -> Double? {
        guard x > 1 else { return nil }
        var e = floor(log10(x))
        while e >= 0 {
            let p = pow(10, e)
            for s in steps.reversed() {
                let v = round6(s * p)
                if v < round6(x) { return v }
            }
            e -= 1
        }
        return nil
    }

    /// 芯片上的字：「£100」「£120 · 现在」。
    static func label(_ amount: Double, current: Double?, currency: String, lang: String = AppLanguage.current) -> String {
        let text = ShopMoney.trimmed(amount, currency)
        guard let current, abs(current - amount) < 0.005 else { return text }
        return L("\(text) · 现在", "\(text) · now", lang)
    }

    private static func round6(_ v: Double) -> Double { (v * 1_000_000).rounded() / 1_000_000 }
}

/// 金额框里的字（数字键盘一下一下改）。
enum LimitDraft {

    /// 整数部分最多几位（「9,999,999」够任何一家店的月额度）。
    static let maxIntegerDigits = 7

    /// 按一个键。`minorUnits` = 币种的小数位（英镑 2、日元 0）。
    static func apply(_ key: STNumPad.Key, to draft: String, minorUnits: Int) -> String {
        switch key {
        case .delete:
            return String(draft.dropLast())
        case .dot:
            guard minorUnits > 0, !draft.contains(".") else { return draft }
            return draft.isEmpty ? "0." : draft + "."
        case .digit(let d):
            if draft == "0" { return d == 0 ? draft : String(d) }
            if let dot = draft.firstIndex(of: ".") {
                let decimals = draft.distance(from: draft.index(after: dot), to: draft.endIndex)
                return decimals >= minorUnits ? draft : draft + String(d)
            }
            return draft.count >= maxIntegerDigits ? draft : draft + String(d)
        }
    }

    /// 字 → 金额；空、0、只有小数点 ⇒ nil。
    static func value(_ draft: String) -> Double? {
        guard let v = Double(draft), v > 0, v.isFinite else { return nil }
        return v
    }

    /// 金额框里怎么印：整数部分三位一逗（「1,200」），小数照打的；空 ⇒ nil（框里印灰的「0」）。
    static func display(_ draft: String) -> String? {
        guard !draft.isEmpty else { return nil }
        let parts = draft.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
        let intPart = String(parts.first ?? "")
        var grouped = ""
        for (i, ch) in intPart.reversed().enumerated() {
            if i > 0 && i % 3 == 0 { grouped.append(",") }
            grouped.append(ch)
        }
        let head = String(grouped.reversed())
        return parts.count > 1 ? head + "." + parts[1] : head
    }

    /// 金额 → 框里的初始字（120 → 「120」；46.5 → 「46.5」；46.25 → 「46.25」）。
    static func text(for amount: Double, minorUnits: Int) -> String {
        let r = MoneyRounding.round(amount, decimals: minorUnits)
        if r == r.rounded() { return String(Int(r)) }
        var s = String(format: "%.\(minorUnits)f", r)
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
        return s
    }
}
