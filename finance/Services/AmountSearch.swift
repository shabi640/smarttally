//
//  AmountSearch.swift
//  finance
//
//  搜索框「直接输金额」的匹配核（纯 Foundation，零 SwiftUI / 零 SwiftData）。
//
//  为什么存在：轮 3 之后账单行显示的是**按主币种折算后的数**（大号加粗那个），
//  原币金额降级成小字「原价」。而金额搜索的谓词一直只匹配**存储的原币金额** ——
//  用户照着屏幕上的 ≈€18,78 输「18」，谓词在找 amount ∈ [18,19) 的存储值，
//  那笔账存的是 16.06(GBP)，于是「没有匹配的账单」，空态还在教他「直接输金额」。
//  （2026-08-12 用户上报「账单页输金额不好使」，模拟器复现即此。）
//
//  匹配口径（与屏幕一致，这是唯一标准）：
//  · 原币段：|存储金额| ∈ [lo, hi) —— 「原价」小字也是屏幕上的数，输它必须能中；
//  · 折算段：|MoneyRounding.round(存储金额 × rate(原币→主币种), 主币种)| ∈ [lo, hi)
//    —— 与行上 `displayValue` 的算法**逐分相同**（同一个 MoneyRounding、同一张表）。
//    表里查不到汇率的币种只走原币段（行上也如实显示原币，两边一致）。
//  · 区间宽度沿用既有规则：输「12」= [12,13)（只记得整数部分），
//    输「12.5」= [12.5,12.6)，小数位数决定精度；退款按绝对值（两段对称区间）。
//
//  #Predicate 里做不了乘法折算，所以分两层：
//  `fetchLo/fetchHi` 给谓词一个**并集宽区间**（原币段 ∪ 各候选币种的回算段，
//  回算段各加一个最小单位的取整补偿）——宽一点无妨，精确判定在内存里由
//  `matches` 收口（搜索命中集本来就小）。
//
//  候选币种从哪来：调用方传（现状 = `recentCurrencies(limit: 8)`，最近 200 笔窗口）。
//  ⚠️ 已知边界：窗口外的古老币种不参与折算匹配 —— 那些行输「原价」仍能找到，
//  输折算值找不到。要收口得做全表 distinct 币种，成本不值（见 §8 性能轮判据）。
//

import Foundation

struct AmountSearch {
    /// 查询区间 [lo, hi)，作用在「屏幕上的数」的绝对值上。
    let lo: Double
    let hi: Double
    /// 参与折算匹配的币种 → 到主币种的汇率（只收 table 里真查得到的）。
    private let rates: [String: Double]
    private let home: String
    /// 谓词用的并集宽区间（正半边；负半边由调用方镜像）。
    let fetchLo: Double
    let fetchHi: Double

    /// `normalizedQuery`：已去空白、逗号折点号的输入（与既有搜索归一化同源）。
    /// 解析不出正数就返回 nil = 这不是金额查询。
    init?(normalizedQuery: String,
          home: String,
          candidateCurrencies: [String],
          table: ExchangeRateTable?) {
        guard let value = Double(normalizedQuery), value >= 0, value.isFinite else { return nil }

        // 区间宽度：小数位数决定精度（与旧谓词逐字同规则，单一来源挪到这里）。
        let upper: Double = {
            if let dot = normalizedQuery.firstIndex(of: ".") {
                let decimals = normalizedQuery.distance(from: normalizedQuery.index(after: dot),
                                                        to: normalizedQuery.endIndex)
                return value + pow(0.1, Double(max(decimals, 1)))
            }
            return value + 1        // 整数：12 → [12, 13)
        }()
        self.lo = value
        self.hi = upper
        self.home = home

        var collected: [String: Double] = [:]
        if let table {
            for code in candidateCurrencies where code != home {
                if let rate = table.rate(from: code, to: home), rate > 0 {
                    collected[code] = rate
                }
            }
        }
        self.rates = collected

        // 并集宽区间：原币段 ∪ 每个币种的回算段。
        // 回算段 = [lo/r, hi/r)，两端各放宽一个「主币种最小单位」的折算量（1/r 保守
        // 放大到整单位）—— 补偿显示值取整：存储 16.064 × r 取整后可能落回查询区间，
        // 而 16.064 本身在裸回算区间外。宽区间只多捞几行，精确判定在 matches。
        var unionLo = value
        var unionHi = upper
        for rate in collected.values {
            unionLo = min(unionLo, lo / rate - 1 / rate)
            unionHi = max(unionHi, hi / rate + 1 / rate)
        }
        self.fetchLo = max(0, unionLo)
        self.fetchHi = unionHi
    }

    /// 这一行该不该出现在结果里（金额维度）。与屏幕显示逐分一致：
    /// 原币中 或 折算显示值中。退款（负数）按绝对值。
    func matches(storedAmount: Double, currency: String) -> Bool {
        let original = abs(storedAmount)
        if original >= lo && original < hi { return true }
        guard let rate = rates[currency] else { return false }
        let shown = abs(MoneyRounding.round(storedAmount * rate, to: home))
        return shown >= lo && shown < hi
    }
}
