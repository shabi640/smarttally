//
//  TaxTagged.swift
//  finance
//
//  ⚠️ 纯搬运（P0-A，2026-11-09）：搬自已删除的 `finance/TaxTaggedView.swift` 的 §1 口径
//  `TaxTagged`（纯函数，零 SwiftUI、零 fetch），代码一个字节没改；§2 以后的页面与行随 1.0 UI 删除。
//  调用方：`LedgerExport`（按税年导出 CSV）、能力 shim（`taxYears`）、`AssistantDeltaExtractor`。
//  v7 的鞋盒（税年）由 E6 的 StickerEngine 接手，可以直接复用这里的判据。
//

import Foundation

// MARK: - 1. 口径（纯函数，零 SwiftUI、零 fetch）

/// 「哪些账是税务相关的、它们按年按币种怎么摊开」的**全部算术**。
///
/// ⚠️ 住在视图文件里而不是 `Services/`：与 `IOULedger`（`IOUView.swift`）/
/// `RelationsLedger`（`RelationsView.swift`）同一条 —— 一页专用、只被这一页消费的口径
/// 就长在这一页旁边。⛔ 但它仍然是**纯函数**（零 SwiftUI、零 fetch），单测直接吃它。
enum TaxTagged {

    // MARK: 1.1 判据

    /// 「这一行标过税务吗」。**全 App 只有这一个判据**：非 nil 即标过。
    ///
    /// ⚠️ 空串在库里不可能出现 —— 写入路径把空白折成 nil（`TransactionManager.save`
    /// 那条归一，钉在 `SplitTaxWarrantyTests` 上），所以这里⛔不需要再 trim 一次。
    static func isTagged(_ rawTag: String?) -> Bool { rawTag != nil }

    /// 全部税务标记行，**日期倒序**（与账单页同一个方向）。
    ///
    /// ⚠️ 调用方已经用 `@Query` 谓词筛过一遍，这里**再筛一次**是刻意的：
    /// 两处各筛一半迟早有一处忘了（同 `ExpenseClaimLedger.outstanding` 那条约定）。
    static func rows(_ rows: [Transaction]) -> [Transaction] {
        rows.filter { isTagged($0.taxTag) }.sorted { $0.date > $1.date }
    }

    // MARK: 1.2 年度切分

    /// 这批行分布在哪些**税年**，降序（最近的一年在最前）。
    ///
    /// ⚠️ 折年走 `LedgerExport.taxYear(of:)`（全 App 唯一一处），⛔ 别在这里
    /// 自己写 `calendar.component(.year, …)` —— 那就是第二套口径，而它的另一个读者
    /// 是那份导出的 CSV（文件头②③的裁定就钉在那个函数上）。
    static func years(_ rows: [Transaction], calendar: Calendar = .current) -> [Int] {
        Set(TaxTagged.rows(rows).map { LedgerExport.taxYear(of: $0.date, calendar: calendar) })
            .sorted(by: >)
    }

    /// 此刻真正该显示哪一年。
    ///
    /// ⭐ **为什么不能直接用 `@State` 里那个值**：这一页的数据是活的（`@Query`）——
    /// 用户在本页点进某一笔、在详情页把标记取消掉再退回来，选中的那一年可能
    /// 整年清空、从年份表里消失。那时候屏幕上会是一页「什么都没有」而年份菜单
    /// 还印着那一年 —— 看起来就是账丢了。⇒ 选中的年份一旦不在表里，**落回最近的一年**。
    static func activeYear(_ selected: Int?, in years: [Int]) -> Int? {
        if let selected, years.contains(selected) { return selected }
        return years.first
    }

    /// ⭐⭐ **「这一行算不算这一年的税务导出」—— 全 App 唯一那份判据**
    /// （2026-09-02 收账批抽出来的）。
    ///
    /// ⚠️ 抽它的理由：屏幕上那一页拿的是 `[Transaction]`，而
    /// `LedgerExport.writeTaxCSVFile` 拿的是 `[LedgerSnapshot.Entry]`（导出快照的行型）——
    /// **两种行型**让「转调同一个函数」在类型上走不通，于是那边一直是**就地重写**的
    /// 一段同义 filter。谓词与这里逐字相同、答案也相同，但
    /// `CapabilityRegistry.exportTaxYear` 确认卡上那句「笔数与那份文件同源」
    /// 因此只是注释在说 —— 任何一次对这条判据的改动（比如将来排除某一档 `entryKind`）
    /// 都只会改到卡上那个数，而文件照旧，落成「卡上说 12 行、文件里 9 行」。
    /// ⇒ 判据下沉成**两格入参**（标记 + 日期），两种行型各自喂进来。
    static func belongsToTaxYear(taxTag: String?, date: Date, year: Int,
                                 calendar: Calendar = .current) -> Bool {
        isTagged(taxTag) && LedgerExport.taxYear(of: date, calendar: calendar) == year
    }

    /// 某一年的那批行（日期倒序）。
    static func rows(_ rows: [Transaction], year: Int,
                     calendar: Calendar = .current) -> [Transaction] {
        TaxTagged.rows(rows).filter {
            belongsToTaxYear(taxTag: $0.taxTag, date: $0.date, year: year, calendar: calendar)
        }
    }

    // MARK: 1.3 页头合计（⛔ 永不跨币种求和）

    /// 一个币种一桶。⛔ 桶与桶之间**不相加**（宪章⑨）——
    /// 页头把它们纵向堆叠成一行一个币种（`StatBlock`）。
    struct Bucket: Identifiable {
        let currency: String
        /// 这一桶的净额（退款为负直接求和，与全 App 的段头小计同口径）。
        let total: Double
        let count: Int

        var id: String { currency }
    }

    /// 把一批账折成「币种 × 一桶」，**按币种码升序**。
    ///
    /// ⚠️ 顺序必须确定（⛔ 别让字典遍历顺序说了算）：同一本账每次重绘时
    /// `StatBlock` 里那几行的上下顺序都得一样，否则读起来像数字在跳
    /// （同 `ExpenseClaimLedger.buckets` 那条）。
    static func buckets(_ rows: [Transaction]) -> [Bucket] {
        var grouped: [String: [Transaction]] = [:]
        for row in TaxTagged.rows(rows) {
            grouped[normalizedCode(row.currencyCode), default: []].append(row)
        }
        return grouped.map { code, items in
            // spending-basis: 这一页问的是「我标过报税要用的是哪些账」——
            // 判据是 `taxTag`（上面的 `isTagged`），⛔ 不是「算不算进花了多少」。
            // 接那道判据会让一笔标过税的充值/垫付**在页头凭空消失**，而它就印在下面的行里，
            // 更要命的是它**在导出的 CSV 里仍然在**（`writeTaxCSVFile` 只按 `taxTag` 筛）——
            // 那就是屏幕与文件两个答案。⛔ 别把这一条当先例去给别的金额聚合开口子。
            let total = MoneyRounding.displaySum(items.map(\.amount), times: 1, to: code)
            return Bucket(currency: code, total: total, count: items.count)
        }
        .sorted { $0.currency < $1.currency }
    }

    /// 币种码归一（trim + 大写）—— 与 `ExpenseClaimLedger` / `RelationsLedger` 同一条。
    private static func normalizedCode(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    // MARK: 1.4 按日分节

    /// 按**天**分组，日期倒序（同账单页 `dailyGroups`）。
    static func days(_ rows: [Transaction],
                     calendar: Calendar = .current) -> [(day: Date, items: [Transaction])] {
        Dictionary(grouping: TaxTagged.rows(rows)) { calendar.startOfDay(for: $0.date) }
            .map { (day: $0.key, items: $0.value.sorted { $0.date > $1.date }) }
            .sorted { $0.day > $1.day }
    }

    // ⚠️ 原来这里还有「1.5 量词」一支 `entryCountEN`（「3 entries / 1 entry」），唯一的读者是
    //    页头数字下面那行「N 笔」。2026-09-23 小字收口批把那行删了（规格 R1「计数一律删」），
    //    它随之成了死代码，一并删掉 ——「五份手抄实现逐字相等」那一族从此少了这一份
    //    （`HiddenCountCopyParityTests.entryCountCopiesAgree` 里点名它的那一格已随之删掉）。
}

