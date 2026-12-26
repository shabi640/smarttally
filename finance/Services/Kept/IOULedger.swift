//
//  IOULedger.swift
//  finance
//
//  ⚠️ 纯搬运（P0-A，2026-11-09）：搬自已删除的 `finance/IOUView.swift`：
//    · §1 口径 `IOULedger`（纯函数，零 SwiftUI、零 fetch），代码一个字节没改；
//    · 页面上的两个静态函数 `IOUView.settleRequest(for:)` / `settleRequest(bucketKey:)`，
//      原样放进同名的 `enum IOUView` 命名空间（`SingleEntryEdit` 的调用点一个字不用改；
//      它已经不是视图了 —— 欠条页随 1.0 UI 删除，v7 的欠条屏由 U8 按稿图重做）。
//

import Foundation
import SwiftData

// MARK: - 1. 口径（纯函数，零 SwiftUI、零 fetch）

/// 「跟每个人还差多少」的**全部算术**。⚠️ 视图里一次求和都没有。
enum IOULedger {

    /// ⭐⭐ **kind → 余额的唯一一处翻译**（spec 点名要求「全模块只有这一个函数认识 kind 的形状」）。
    ///
    /// 两档都是 `tx.amount`：`loanOut` 与 `loanRepay` **都用金额符号表达方向**
    /// （碑在 `LedgerEntryKind.loanRepay` 的注释里）。
    /// ⛔ **别改成 `kind == .loanOut ? +amount : -amount`** —— 回款行的金额本身已经是负数，
    /// 再取一次负会把「钱回来了」翻成「钱又出去了」，而余额会**恰好差两倍**。
    static func signedPrincipal(_ txn: Transaction) -> Double { txn.amount }

    /// 「这一行是借贷吗」。判据转调 `LedgerKindBridge`（一档对两档 + 不认识的串谁都不是），
    /// ⛔ 别在任何调用点写 `entryKind == "loanOut"`。
    static func isLoanRow(_ txn: Transaction) -> Bool {
        LedgerQueryKind.loan.matches(stored: txn.entryKind)
    }

    /// 一个对象 × 一种币种的账。
    struct Bucket: Identifiable {
        /// 归一化桶键（`merchantBuckets` 的产物）。同一个人的不同拼写共用它。
        ///
        /// ⚠️⚠️ **它是桶代表 = 桶里最短的那个归一化名**，⛔ 不是「最近那一笔的归一名」
        /// （2026-09-01 修：原来在 `bucket(from:)` 里拿 `rows.first` 二次推导，
        /// 而 `rows` 按日期倒序 —— 那是**最近那一笔**）。
        /// ⭐ 必须是最短那一个，词边界判据（`rowNorm == needle` / `rowNorm.hasPrefix(needle + " ")`）
        /// 才对桶里**每一种**拼写按构造成立 —— `settleRequest` 拿它当 needle。
        /// ⛔ 别再从 `rows.first` 推导。
        let bucketKey: String
        /// 上屏的名字 = 桶里**最常出现的那个拼写**，并列取最近的
        /// （与 `RelationsLedger.bucket(from:)` / `ReviewDigest.topMerchants` 同一条规则）。
        let display: String
        let currency: String
        /// 余额：**正 = 对方欠我，负 = 我欠对方，0 = 两清**。⚠️ 由算术得出，`settledAt` 不参与。
        let balance: Double
        let count: Int
        /// 这个桶里最近一笔的日期 —— 列表的排序键。
        let lastDate: Date
        /// **全部行都带了结清标记**才算归档。⚠️ 它与 `balance` **互不影响**（铁律②）。
        let isSettled: Bool
        /// 这个桶里的全部账（钻取页直接吃它，⛔ 不再查一遍库）。
        let items: [Transaction]

        /// ⚠️ 币种进 id：一个人在两种币里是**两行**（永不跨币种求和，宪章⑨）。
        var id: String { bucketKey + "\u{1F}" + currency }
    }

    /// 一个币种的一格合计（页头两个 `StatBlock` 吃它）。
    ///
    /// ⚠️ 这是个**纯值**，刻意不是 `StatBlock.Value` —— 那个类型住在 SwiftUI 层，
    /// 而这个 enum 要能被单测直接吃（同 `RelationsLedger` / `TallyCounter` 的分层）。
    struct CurrencyTotal: Identifiable, Equatable {
        let currency: String
        let amount: Double
        var id: String { currency }
    }

    /// 把一批账折成桶。
    ///
    /// - Parameter rows: 账行。**这里自己再筛一次借贷档**是刻意的冗余：
    ///   两处各筛一次迟早有一处忘了（同 `RelationsLedger.buckets` 那条约定）。
    /// - Returns: 桶，**按最近一笔日期倒序**（同分按名字升序 —— 要一个**确定**的序，
    ///   否则字典序遍历会让同分的两行每次重绘换位置）。
    static func buckets(_ rows: [Transaction]) -> [Bucket] {
        let scoped = rows.filter(isLoanRow)
        guard !scoped.isEmpty else { return [] }

        // 分桶判据走全 App 唯一那一份（词边界前缀合并）。
        let bucketOf = TransactionManager.merchantBuckets(scoped.map(\.merchant))

        // ⚠️⚠️ **值里带上 `key`**（2026-09-01 修）：桶键**只有这里算得出** ——
        //    它是 `merchantBuckets` 选出的桶代表 = 桶里**最短**的那个归一化名。
        //    ⛔ 别让 `bucket(from:)` 拿 `rows.first.merchant` 再归一一次：`rows` 按
        //    日期倒序，`first` 是**最近那一笔**的拼写，桶里有 ≥3 种拼写时它盖不住
        //    兄弟拼写（整段失败链写在 `settleRequest` 的碑上）。
        var grouped: [String: (key: String, rows: [Transaction])] = [:]
        for row in scoped {
            // ⚠️ `?? row.merchant` 那个兜底不是可有可无的防御：`normalizeMerchant`
            //    会把纯数字/纯标点的名字整段抹掉，那种行在 `bucketOf` 里查无此人 ——
            //    少了兜底它们会被**整条丢掉**（碑在 `RelationsLedger.buckets`）。
            let key = bucketOf[row.merchant] ?? row.merchant
            grouped[key + "\u{1F}" + normalizedCode(row.currencyCode),
                    default: (key: key, rows: [])].rows.append(row)
        }

        return grouped.values.compactMap { bucket(key: $0.key, from: $0.rows) }
            .sorted {
                $0.lastDate != $1.lastDate ? $0.lastDate > $1.lastDate : $0.display < $1.display
            }
    }

    /// 币种码归一（trim + 大写）—— 与 `RelationsLedger` / `TallyCounter` 同一条。
    private static func normalizedCode(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    /// 一组同人同币的账 → 一个桶。空组返回 nil。
    ///
    /// - Parameter key: **调用方给的桶键**（`merchantBuckets` 选出的桶代表）。
    ///   ⛔ 别在这里拿 `rows.first.merchant` 再归一一次：那是「最近那一笔的拼写」，
    ///   而桶代表是桶里**最短**的归一化名 —— 两者只在最近那一笔恰好最短时相等，
    ///   而词边界判据只对**最短**那一个覆盖得住整桶。
    private static func bucket(key: String, from rows: [Transaction]) -> Bucket? {
        guard let first = rows.first else { return nil }
        let currency = normalizedCode(first.currencyCode)

        // 显示名 = 最常拼写；并列取**最近**那一笔用的写法。
        var counts: [String: Int] = [:]
        var newest: [String: Date] = [:]
        for row in rows {
            counts[row.merchant, default: 0] += 1
            newest[row.merchant] = max(newest[row.merchant] ?? .distantPast, row.date)
        }
        let display = counts.keys.sorted {
            let (a, b) = (counts[$0] ?? 0, counts[$1] ?? 0)
            if a != b { return a > b }
            let (da, db) = (newest[$0] ?? .distantPast, newest[$1] ?? .distantPast)
            return da != db ? da > db : $0 < $1
        }.first ?? first.merchant

        // 求和走显示基准（全 App 唯一合法的金额聚合口径），⛔ 不裸 `reduce(0,+)`。
        // spending-basis: 这一页算的是**余额**（Σ 该桶 amount），与「花了多少」是两个问题 ——
        // 所以这一处结构上不接判据，⛔ 不是漏了。
        // ⚠️⚠️ **2026-09-09 订正（⛔ 别照旧句子读）**：原文写的是「借贷档本来就是『不计入合计』
        // 的那五档之一」—— 那半句**今天是假的**（用户改判，借贷两档已计入，碑在 `LedgerEntryKind`
        // 文件头）。⭐ 而这一处的理由**一个字没变**：它当初就不是靠「借贷档不计入」成立的，
        // 靠的是「余额 ≠ 支出」。⇒ 改判之后这里仍然不接判据。
        let balance = MoneyRounding.displaySum(rows.map(signedPrincipal), times: 1, to: currency)
        let lastDate = rows.map(\.date).max() ?? first.date
        return Bucket(bucketKey: key, display: display, currency: currency,
                      balance: balance, count: rows.count, lastDate: lastDate,
                      // ⚠️ 判据是「**全部**行都带标记」而不是「有任意一行带」：
                      //    结清是对**一段关系**的归档，剩一笔没标就说明这段关系还没归完。
                      isSettled: rows.allSatisfy { $0.settledAt != nil },
                      items: rows)
    }

    // MARK: 页头两格

    /// 「别人欠你」（2026-09-29 之前屏幕上写「别人欠我」）= Σ 正余额，按币种分开。
    ///
    /// ⭐⭐ **两格永不合成一个净额**（宪章⑨的直接应用）：
    /// 「A 欠我 100、我欠 B 100」合成一个 0 是**撒谎** —— 那是两笔互不相干的债，
    /// A 不还钱这件事不会因为我欠了 B 而消失。
    static func owedToMe(_ buckets: [Bucket]) -> [CurrencyTotal] {
        totals(buckets) { $0 > 0 }
    }

    /// 「你欠别人」（2026-09-29 之前屏幕上写「我欠别人」）= Σ 负余额的**绝对值**，按币种分开。
    ///
    /// ⚠️ **这里的 `abs()` 是有意的，⛔ 别按 `StatBlock.Value` 那条「原样传」改回负数**：
    /// 那条约定挡的是「退款/入账的符号本身是信息，别在调用点抹掉」，而这里方向已经由
    /// **标签**（「你欠别人」）说清楚了 —— 再带一个负号是双重否定，屏幕上读成
    /// 「你欠别人 −£200」（= 别人欠你？）。同理⛔ 不给它 `DS.Palette.refund`：
    /// 那个颜色的语义是「钱回来了」，而「你欠别人」是钱要出去。
    static func owedByMe(_ buckets: [Bucket]) -> [CurrencyTotal] {
        totals(buckets) { $0 < 0 }.map { CurrencyTotal(currency: $0.currency, amount: abs($0.amount)) }
    }

    /// 两格共用的分币种求和。⚠️ 按币种码升序 —— 多币种账本里两个 `StatBlock` 的行序必须一致。
    private static func totals(_ buckets: [Bucket],
                               where keep: (Double) -> Bool) -> [CurrencyTotal] {
        var byCurrency: [String: [Double]] = [:]
        for bucket in buckets where keep(bucket.balance) {
            byCurrency[bucket.currency, default: []].append(bucket.balance)
        }
        return byCurrency.keys.sorted().compactMap { code in
            guard let values = byCurrency[code] else { return nil }
            // spending-basis: 加的是**余额**（已经由 `bucket(from:)` 按借贷档算好的），不是「花了多少」——
            // 这一层只把同币种的几个余额并起来，口径整段在文件头。
            let sum = MoneyRounding.displaySum(values, times: 1, to: code)
            // 四舍五入之后正好抵成 0 的桶不上屏：一行「£0.00」在「别人欠你」下面没有信息。
            guard sum != 0 else { return nil }
            return CurrencyTotal(currency: code, amount: sum)
        }
    }

    // MARK: 文案（口径的一部分 —— 判据在这里，措辞在调用点）

    /// 「3 entries / 1 entry」。⚠️ 英文的名词与单复数是**英文自己的事**，
    /// 中文侧传裸整数（同 `ExpenseClaimLedger.entryCountEN`；`RelationsLedger` 那份 2026-09-28 删了）。
    /// （App 里只剩确认卡一个读者（`IOUAlertRoute.head`）：行上与钻取页页头的「N 笔」2026-09-23 删了，
    /// 撤销条句尾那个 2026-09-28 删了；本模块单测与 `HiddenCountCopyParityTests` 仍直接调它。）
    static func entryCountEN(_ count: Int) -> String {
        count == 1 ? "1 entry" : "\(count) entries"
    }
    // ⚠️ 原来这里还有一支 `peopleCountEN`（「1 person / 3 people」），它唯一的读者是
    //    「已结清 · N 位」那个人数 —— 2026-09-23 小字收口批把人数删了（规格 R1「计数一律删」），
    //    它随之成了死代码，一并删掉。
}


/// 见文件头：只剩 1.0 欠条页的两个静态函数（原样）。
enum IOUView {
    static func settleRequest(for bucket: IOULedger.Bucket) -> LedgerEditRequest {
        settleRequest(bucketKey: bucket.bucketKey)
    }

    /// ⭐ 上面那一条的**逐格形态**（2026-09-02 波 4 抬出来的）。
    ///
    /// ⚠️ 抬它的理由与 `undoIOUSettle` 那一对**逐字同一个**：AI 那条路（B4-06 门 A）
    /// 手上拿的是一个**值快照**（`RepaymentBucket`，为了让判据能在零 SwiftData 的
    /// 情况下穷举测试），而这个函数真正读的只有 `bucketKey` 一格。
    /// ⛔ 别让调用方各写一份 `LedgerEditRequest(action: .settle, …)` ——
    /// 那四个参数（全时段 / 商户 = 桶代表 / `kind: .loan`）每一个都有理由，
    /// 而理由写在上面那块碑上，抄一份就是把碑留在原地、把代码搬走。
    static func settleRequest(bucketKey: String) -> LedgerEditRequest {
        LedgerEditRequest(action: .settle, period: .allTime,
                          merchant: bucketKey, kind: .loan)
    }
}
