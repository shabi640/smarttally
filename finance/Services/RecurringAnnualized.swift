//
//  RecurringAnnualized.swift
//  finance
//
//  「这些固定支出一年下来是多少」—— **纯函数**，零 SwiftUI、零 fetch、零模型
//  （2026-08-18 轮 R-G，模块「固定支出年化」的算术半边）。
//
//  ## 范围裁定（kickoff 订正⑲ / §9-Q3，本轮拍板）
//
//  ⭐ **覆盖全部启用中的模板，⛔ 不按「订阅」分类过滤。**
//  理由是一个会静默出错的洞：`RecurringTemplate.categoryName` **可以是 nil**
//  （nil = 到期时按规则表推断分类），而按分类过滤会把这些模板**一条不剩地漏掉**，
//  屏幕上那个数于是小于真实值 —— 而「小了」这件事没有任何东西会提醒用户。
//  「房租/水电/保险」本来也不叫「订阅」，把它们排除在「一年花多少」之外更不像话。
//
//  ## ⭐⭐ 口径第四条（V6 / R-R，2026-08-19）：**接判据，筛掉不计入合计的档位**
//
//  这一格问的是「一年在这些**支出**上花多少」，而它存在的**行动理由**是让用户看着那个数
//  去退订。所以一条「每月自动存 £200 进存钱目标」的模板混进来会算出「一年的固定支出
//  £13,200」，而其中 £2,400 是**存给自己的钱** —— 那个数把用户推向**退掉自己的存钱计划**，
//  这是所有失败方向里最坏的一个。
//
//  ⇒ 判据转调 `LedgerEntryKind.counts(_:)`（全 App 唯一入口，⛔ 别在这里写
//    `entryKind == "topUp"` 那种字符串比较）。
//
//  ⚠️ **这与「待付」（`upcomingRecurringTotal`）给的是相反答案，那不是自相矛盾**：
//  那一格的副文案写着「本月尚未**扣款**」—— 它问的是「还有多少钱要从账户里出去」，
//  而存进存钱账户的钱确确实实会被划走。**扣款口径含全部档位，花掉口径接判据**，
//  两者本来就是两个问题（整段裁定在 `TransactionManager.upcomingRecurringTotal` 的碑上）。
//
//  ⚠️ **它不会重开「按分类过滤」那个洞**（下面那段）：`entryKind` 的空值（nil）
//  **一律计入**，而 nil 正是全部存量模板与绝大多数新模板的真值 —— 也就是说
//  「漏判」在这里结构上不可能发生，只可能「多算」，与 `categoryName` 那一格正好相反。
//
//  ⚠️ 2026-08-18 落地时本文件在 `scripts/check-spending-basis.py` 的 `EXEMPT_FILES` 里，
//  理由写的是「模板表没有 entryKind 这一列」。**V6 之后那句话是假的，豁免已撤销** ——
//  ⛔ 别再把它加回去。
//
//  ## 口径三条（每条都对应一次真会出错的地方）
//
//  ① **一年发生几次是常数，不是日历算出来的**：monthly ×12 / weekly ×52 / yearly ×1。
//     ⚠️ weekly 刻意取 **52 而不是 365÷7 ≈ 52.18**：年化是一个**量级答案**，
//     用一个带小数的周数去乘会得到「£520.71/年」这种精确到分、却随年份变动的假精度
//     （闰年还会变）。52 是所有人心算「一周一次 = 一年五十几次」时用的那个数。
//     ⛔ 别改成 52.1775 —— 那不是更准，那是把估算伪装成结算。
//  ② **只算启用中的**（`isActive`）：暂停的模板这一年不会扣钱。⚠️ 但它们仍然算进
//     模块的 footprint（暂停不是删除），两个数各有各的问题要回答。
//  ③ **永不跨币种求和**（宪章⑨）：按币种分列，一个币种一行。账本里同时有 GBP 和 EUR 时
//     「一年花多少」没有单一答案 —— 没有确切汇率就分开列，`StatBlock` 负责纵向堆叠。
//
//  ## 求和基准
//
//  走 `MoneyRounding.displaySum(…, times: 1, to: code)`（**全 App 唯一合法的金额聚合
//  口径**，§7-22 那块碑）：先把每个模板的年化额取整到该币种的最小单位，再把这些
//  「屏幕上真会印出来的数」加起来。⛔ 别裸 `reduce(0, +)` —— 那会让这一格和别处
//  按同一批模板算出来的数差一分钱，而「同一数据两处显示必须同口径」是硬不变量。
//

import Foundation

enum RecurringAnnualized {

    /// 一年发生几次。⚠️ 未知周期一律按 monthly（与 `RecurringTemplatesView.periodLabel`
    /// 的 default 支同一条线：合法值由写入口校验，这里的 default 只是防御）。
    static func occurrencesPerYear(_ period: String) -> Int {
        switch period {
        case RecurringTemplate.periodWeekly: return 52
        case RecurringTemplate.periodYearly: return 1
        default:                             return 12
        }
    }

    /// 一个模板一年的金额（带符号：负数 = 周期性**入账**，例如按月退的税）。
    static func annualAmount(of template: RecurringTemplate) -> Double {
        template.amount * Double(occurrencesPerYear(template.period))
    }

    /// 按币种分列的年化合计。**排序与 `TransactionManager.sortedByAmounts` 同款**
    /// （净额降序，并列按币种码升序）—— 这一页上下两格的币种顺序必须一致，
    /// 不然同一屏里两个堆叠块的行序不同，读起来像两组不相干的数。
    ///
    /// 一条模板算不算进「一年的固定支出」。⭐ **判据只有这一处**，`totals` 与
    /// 视图计数都调它 —— 那条「两处判据必须逐字相同」的不变量因此不再靠人记。
    ///
    /// 四条，缺一不可：启用中 / 币种非空（没有可印的单位）/ 年化额有限 /
    /// **`entryKind` 计入合计**（V6，理由见文件头第四条口径）。
    static func isCounted(_ template: RecurringTemplate) -> Bool {
        template.isActive
            && !template.currency.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && annualAmount(of: template).isFinite
            && LedgerEntryKind.counts(template.entryKind)
    }

    /// - Parameter templates: 全部模板（**这里自己筛 `isActive`**，调用方不要先筛 ——
    ///   两处各筛一次迟早会有一处忘了）。
    static func totals(_ templates: [RecurringTemplate]) -> [(currency: String, total: Double)] {
        var buckets: [String: [Double]] = [:]
        // 判据（含「算不算进合计」那一条）全在 `isCounted` 里 —— 币种归一照
        // `upcomingRecurringAmounts` 那条线（trim + 大写）。
        for template in templates where isCounted(template) {
            let code = template.currency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            buckets[code, default: []].append(annualAmount(of: template))
        }
        // spending-basis: 判据（含「算不算进合计」）全在上面那道 `isCounted` 闸里，
        // 到这一步 buckets 里已经只剩计入合计的模板。会红的读者是
        // `RecurringAnnualizedTests` 里那条「存入档不进年化」。
        return buckets
            .map { (currency: $0.key, total: MoneyRounding.displaySum($0.value, times: 1, to: $0.key)) }
            .sorted { $0.total != $1.total ? $0.total > $1.total : $0.currency < $1.currency }
    }

}
