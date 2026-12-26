//
//  PowerSheetModel.swift
//  finance · v7 屏幕组 U7（61 设本月电力）
//
//  61 屏的纯逻辑（单测钉着）：
//  · `PowerAmountInput`：数字键盘的输入串（1–9 . 0 退格），显示带千分位「1,200」；小数位数跟币种（GBP 2 位、JPY 0 位）。
//  · `PowerChips.make`：芯片 = 往下一档整数 / 现在（或掌柜算的）/ 往上一档整数 / 掌柜算的 / 橙色「不要电力」。
//    稿图 61：「£1,000 / £1,200 · 现在 / £1,500 / £1,622 · 掌柜算的 / 不要电力」。档距按量级：首位 < 5 用半个量级（1,200 → 500），
//    否则一个量级（800 → 100）；正好落在档上就再挪一档。「掌柜算的」用 `PowerEngine.Suggestion.plainAmount`（工资 − 固定账单 − 存，
//    不带余地；夹具 £1,622 = 稿图），掌柜发工资那句的建议（带余地、£1,540）是另一个数 —— 稿图里这两处本来就不同，总控 11-09 订。
//    和别的芯片撞数就并进那一枚（字后面加「· 掌柜算的」）。
//  · `PowerCopy`：副标题、小单三行、确认钮的字。
//

import Foundation

// MARK: - 键盘输入

struct PowerAmountInput: Equatable {
    /// 只有数字和至多一个「.」
    private(set) var raw: String = ""
    /// 小数最多几位（币种的最小单位：GBP 2、JPY 0）
    let fractionDigits: Int
    /// 整数部分最多几位（9 位 = 亿，够个人记账用）
    static let maxIntegerDigits = 9

    init(fractionDigits: Int, raw: String = "") {
        self.fractionDigits = max(0, fractionDigits)
        self.raw = raw
    }

    /// 从一个金额开始（芯片 / 现在的电力）：整数不带小数点，有零头按币种位数。
    init(amount: Double, fractionDigits: Int) {
        self.fractionDigits = max(0, fractionDigits)
        let isWhole = abs(amount - amount.rounded()) < 0.000_001
        if isWhole || fractionDigits == 0 {
            raw = String(Int(amount.rounded()))
        } else {
            var s = String(format: "%.\(fractionDigits)f", amount)
            while s.hasSuffix("0") { s.removeLast() }
            if s.hasSuffix(".") { s.removeLast() }
            raw = s
        }
    }

    var isEmpty: Bool { raw.isEmpty }

    /// 输入的数（> 0 才算数）。
    var value: Double? {
        guard let v = Double(raw), v.isFinite, v > 0 else { return nil }
        return v
    }

    /// 大金额框里的字：「1,200」「1,200.5」「0.」；空 = nil（框里画灰「0」）。
    var display: String? {
        guard !raw.isEmpty else { return nil }
        let parts = raw.split(separator: ".", omittingEmptySubsequences: false)
        let intPart = String(parts[0])
        let grouped = Self.group(intPart.isEmpty ? "0" : intPart)
        if parts.count > 1 { return grouped + "." + parts[1] }
        return grouped
    }

    private static func group(_ digits: String) -> String {
        var out = ""
        for (i, ch) in digits.reversed().enumerated() {
            if i > 0 && i % 3 == 0 { out.append(",") }
            out.append(ch)
        }
        return String(out.reversed())
    }

    mutating func apply(_ key: STNumPad.Key) {
        switch key {
        case .delete:
            if !raw.isEmpty { raw.removeLast() }
        case .dot:
            guard fractionDigits > 0, !raw.contains(".") else { return }
            raw = raw.isEmpty ? "0." : raw + "."
        case .digit(let d):
            guard (0...9).contains(d) else { return }
            if let dot = raw.firstIndex(of: ".") {
                guard raw[raw.index(after: dot)...].count < fractionDigits else { return }
                raw.append(String(d))
            } else if raw == "0" {
                raw = String(d)                         // 不留前导 0
            } else {
                guard raw.count < Self.maxIntegerDigits else { return }
                if raw.isEmpty && d == 0 { raw = "0"; return }
                raw.append(String(d))
            }
        }
    }

    mutating func set(amount: Double) {
        self = PowerAmountInput(amount: amount, fractionDigits: fractionDigits)
    }

    mutating func clear() { raw = "" }
}

// MARK: - 芯片

struct PowerChip: Equatable, Identifiable {
    enum Kind: Equatable { case preset, current, suggested, off }
    var kind: Kind
    /// 芯片上的数（「不要电力」没有）
    var amount: Double?
    var title: String
    var id: String { kind == .off ? "off" : "amount:\(amount ?? 0)" }
}

enum PowerChips {

    /// 档距：量级 m = 10^⌊log10 x⌋；首位 < 5 用 m / 2，否则 m（1,200 → 500；800 → 100；3,000 → 500；6,000 → 1,000）。
    static func step(for base: Double) -> Double {
        guard base.isFinite, base > 0 else { return 0 }
        let m = pow(10, floor(log10(base)))
        return base / m < 5 ? m / 2 : m
    }

    /// 芯片一排。`current` = 这一期在用的电力；`suggestion` = 掌柜算的；都没有 = 只有空的键盘（不给凭空的数）。
    static func make(current: Double?, suggestion: Double?, currency: String, lang: String) -> [PowerChip] {
        let base = current ?? suggestion
        var chips: [PowerChip] = []
        if let base, base > 0 {
            let st = step(for: base)
            var lower = (base / st).rounded(.down) * st
            if abs(lower - base) < 0.005 { lower -= st }
            var upper = (base / st).rounded(.up) * st
            if abs(upper - base) < 0.005 { upper += st }
            if lower > 0 { chips.append(PowerChip(kind: .preset, amount: lower, title: "")) }
            chips.append(PowerChip(kind: current != nil ? .current : .suggested, amount: base, title: ""))
            chips.append(PowerChip(kind: .preset, amount: upper, title: ""))
        }
        if current != nil, let s = suggestion, s > 0 {
            if let i = chips.firstIndex(where: { $0.amount.map { abs($0 - s) < 0.005 } ?? false }) {
                if chips[i].kind == .preset { chips[i].kind = .suggested }
            } else {
                chips.append(PowerChip(kind: .suggested, amount: s, title: ""))
            }
        }
        if current != nil { chips.append(PowerChip(kind: .off, amount: nil, title: "")) }
        return chips.map { chip in
            var c = chip
            c.title = title(c, currency: currency, current: current, lang: lang)
            return c
        }
    }

    private static func title(_ chip: PowerChip, currency: String, current: Double?, lang: String) -> String {
        guard let amount = chip.amount else { return L("不要电力", "No power", lang) }
        let money = U7Money.whole(amount, currency)
        let isCurrent = current.map { abs($0 - amount) < 0.005 } ?? false
        switch chip.kind {
        case .current: return L("\(money) · 现在", "\(money) · now", lang)
        case .suggested:
            return isCurrent ? L("\(money) · 现在", "\(money) · now", lang)
                             : L("\(money) · 掌柜算的", "\(money) · Keeper's maths", lang)
        case .preset, .off: return money
        }
    }
}

// MARK: - 文案

enum PowerCopy {

    static func title(lang: String) -> String { L("本月电力 · 总额度", "Monthly power · total", lang) }

    /// 「现在 £1,200 · 不含房租订阅 · 按店额度不受影响 · 跟掌柜说「这个月电力 1200」是同一件事」
    static func sub(current: Double?, example: Double?, currency: String, lang: String) -> String {
        let head = current.map { L("现在 \(U7Money.whole($0, currency))", "Now \(U7Money.whole($0, currency))", lang) }
            ?? L("现在没设 · 只看花了多少", "Not set · just watching", lang)
        var zhText = "\(head) · 不含房租订阅 · 按店额度不受影响"
        var enText = "\(head) · excludes rent and subs · shop limits unaffected"
        if let ex = current ?? example {
            // 掌柜那句话里的数照稿不带千分位（「这个月电力 1200」）
            let n = String(Int(ex.rounded()))
            zhText += " · 跟掌柜说「这个月电力 \(n)」是同一件事"
            enText += " · same as telling the Keeper \"power \(n) this month\""
        }
        return L(zh: zhText, en: enText, lang)
    }

    /// 金额框左边：「£ GBP / 月」
    static func boxCurrency(_ code: String, lang: String) -> String {
        let c = CurrencyCatalog.normalized(code)
        let s = CurrencyCatalog.symbol(c)
        let head = s == c ? c : "\(s) \(c)"
        return L("\(head) / 月", "\(head) / month", lang)
    }

    /// 小单三行：掌柜算的 / 守住了 / 没守住。
    static func lines(_ s: PowerEngine.Suggestion?, lang: String) -> [(String, String)] {
        let maths: String
        if let s {
            let cur = s.currencyCode
            // 稿图 61：「工资 3,200 − 固定账单 1,278 − 存 300 = £1,622」一行；没有工资行才写「进账」
            var zhTerms = [s.pay > 0 ? "工资 \(U7Money.grouped(s.basis))" : "进账 \(U7Money.grouped(s.basis))"]
            var enTerms = [s.pay > 0 ? "salary \(U7Money.grouped(s.basis))" : "income \(U7Money.grouped(s.basis))"]
            if s.fixedBills > 0 {
                zhTerms.append("固定账单 \(U7Money.grouped(s.fixedBills))")
                enTerms.append("fixed bills \(U7Money.grouped(s.fixedBills))")
            }
            if s.autoSave > 0 {
                zhTerms.append("存 \(U7Money.grouped(s.autoSave))")
                enTerms.append("savings \(U7Money.grouped(s.autoSave))")
            }
            let result = U7Money.whole(s.plainAmount, cur)
            maths = L(zh: zhTerms.joined(separator: " − ") + " = \(result)",
                      en: enTerms.joined(separator: " − ") + " = \(result)", lang)
        } else {
            maths = L("上一期还没有进账，算不出来 · 记一笔工资就有了",
                      "no income last period yet · log your pay and I'll work it out", lang)
        }
        return [
            (L("掌柜算的", "Keeper's maths", lang), maths),
            (L("守住了", "Held it", lang), L("月结单盖「守」章 · 街上什么都不变", "HELD seal on the statement · nothing changes on the street", lang)),
            (L("没守住", "Missed it", lang), L("什么都不扣 · 街只是暗一下", "nothing taken · the street just dims", lang)),
        ]
    }

    /// 确认钮：「就 £1,200 · 通电」/ "£1,200 · power on"；没输入 →「通电」（灰）；选了「不要电力」→「撤掉电力」。
    static func confirm(amount: Double?, off: Bool, currency: String, lang: String) -> String {
        if off { return L("撤掉电力", "Turn power off", lang) }
        guard let amount else { return L("通电", "Power on", lang) }
        let money = U7Money.exactIfNeeded(amount, currency)
        return L("就 \(money) · 通电", "\(money) · power on", lang)
    }
}

extension U7Money {
    /// 整数印整数（£1,200），有零头印到最小单位（£1,200.50）—— 确认钮上要和键盘里输的一样。
    static func exactIfNeeded(_ value: Double, _ code: String) -> String {
        abs(value - value.rounded()) < 0.000_001 ? whole(value, code) : exact(value, code)
    }
}
