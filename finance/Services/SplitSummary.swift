//
//  SplitSummary.swift
//  finance
//
//  分摊结算小结的全部算术（R-AB 2026-08-19，用户拍板「分摊结算小结做」）。
//  ⚠️ 纯函数、零 SwiftUI、零 fetch —— 视图里一次求和都没有（老规矩）。
//
//  ## 口径（三条，⛔ 别在视图里另判一遍）
//  · 什么算「共享」：`splitTag != nil`（值不看 —— 带着未来分组名的行一样算）。
//  · 什么算「花掉」：接 `countsTowardSpending` —— **充值 / 存入**行
//    就算被打了共享标，也不进「这个月共享支出多少」（那不是支出。「扣款」口径含全部档位、
//    「花掉」口径接判据 —— R-R 那条通则的又一次应用）。
//    ⚠️⚠️ **这份名单被用户分两批砍掉了两截，⛔ 别照旧句子读**：最早写的是
//    「充值/借出行就算被打了共享标，也不进」，随后是「充值 / 存入 / 等报销的垫付」——
//    而 **2026-09-09 借出/回款、2026-09-12 等报销的垫付**先后翻成计入
//    （收付实现制：钱出了手就是支出，整段裁定在 `LedgerEntryKind` 文件头）。
//    ⇒ 一笔打了共享标的 AA 垫付、或一笔打了共享标的公司垫付**都会**进这个小结，
//    而那正是它们该有的样子：我替三个人垫的钱本来就是这顿饭的共享支出。
//    ⛔ 别为了让旧句子成立而在这里加档位闸 —— 那就是把唯一判据抄成第二份。
//  · 永不跨币种求和：一币种一行（宪章⑨）。
//
//  ## ⛔ 边界（aaSplit 的碑逐字继承，omni-map §2.2）
//  不存人名、不存欠款状态、不做双边账、不做催收。「按几人分」在小结卡上现场可调、
//  ⛔ 不落库 —— 两个月不同人数的共享账让「每人该出」在跨期合并时数学上无解
//  （rm-spec §3.2 名义单价那条否决的同族），一期一个 N 由用户当场说了算。
//

import Foundation

enum SplitSummary {

    /// 一个币种的共享小结行。
    struct Line: Equatable, Sendable {
        let currency: String
        /// 共享支出合计（显示基准 Σ round(aᵢ)，只含计入合计的行；退款按负数轧进来）。
        let total: Double
        let count: Int
    }

    /// 区间内的共享行 → 按币种分列的小结。空数组 = 这期没有共享支出（整段不渲染）。
    /// ⚠️ 吃 `ReviewRow`（回顾页的行投影）—— 它带着 `splitTag` 与 `countsTowardSpending`，
    /// 而这一段的宿主就是回顾页；⛔ 别为它再开一条独立 fetch。
    static func lines(in rows: [ReviewRow]) -> [Line] {
        let shared = rows.filter { $0.splitTag != nil && $0.countsTowardSpending }
        guard !shared.isEmpty else { return [] }
        return Dictionary(grouping: shared) {
            $0.currencyCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        }
        .map { code, txns in
            Line(currency: code,
                 // 显示基准（§7-42）：这个数会印在小结卡上。
                 total: MoneyRounding.displaySum(txns.map(\.amount), times: 1, to: code),
                 count: txns.count)
        }
        // 币种码升序 —— 行序必须确定（与 IOU 页头两格同一条）。
        .sorted { $0.currency < $1.currency }
    }

    /// 每人 ≈ 多少。⚠️ 它是**推导值**，上屏必须与两个操作数同处一行/一卡
    /// （「共享 £120 · ÷ 3 人 · 每人 ≈ £40」—— R-T 那条「推导值上屏的合法写法
    /// 只有一种」的三元组纪律）。除不尽的零头按显示基准收口，所以带 ≈。
    static func perPerson(total: Double, people: Int, code: String) -> Double {
        guard people > 0 else { return total }
        // spending-basis: 不是在把账行加起来 —— 单元素 displaySum 只为把除法零头收口到该币种最小单位；入参 total 来自 lines(in:)，那边已接 countsTowardSpending。
        return MoneyRounding.displaySum([total / Double(people)], times: 1, to: code)
    }
}
