//
//  ExpenseClaimLedger.swift
//  finance
//
//  模块「报销账」的**口径**与**写入路径**（S1 ①，2026-08-18 轮 R-M1）。
//  一句话：**「我先垫的钱，哪些还没回来。」**
//
//  ## 边界（写下来免得被重提）
//
//  ⛔ 不做：审批流 / 单据附件 / 多张单据合并成一张报销单 / 公司抬头与税号 / 提交给谁。
//  ✅ 做：垫付标记（**计入**当月支出，2026-09-12 起）→ 待回清单（逐确认 + 撤销）
//     → 回款确认（记一行回款把它抵回去）。
//  ⛔ **零种子分类**：`entryKind == .reimbursable` 已经表达了「这是垫付」，
//     再播一个「报销」分类就是同一件事两处表示，而种子是**单向门**。
//
//  ## ⭐⭐ 回款走 **C 案：记一行回款**（2026-09-12 用户改判，⛔ 别改回 A / B）
//
//  ### 今天的形状
//
//  垫付那一刻 `+70` **就是这个月的支出**（`LedgerEntryKind.reimbursable.countsTowardSpending`
//  2026-09-12 起为 `true`，整段裁定与用户原话在那个文件头）。确认回款时
//  **记一行回款**把它抵回去：`amount = −实收`、**档位仍是 `reimbursable`**、
//  `settledAt` 与垫付行同一个时刻、`date` = **回款那一刻**、商户/分类沿用原垫付行、
//  `note` 写死一句「报销回款」。
//  · 全额回来 ⇒ 回款 `−70`。⚠️ **「净贡献 0」只在同一个自然月内成立**：
//    8 月 3 日垫 +70、9 月 5 日回款 −70 ⇒ **8 月多了 70、9 月少了 70**，
//    两个月的屏幕数字都变了（收付实现制的必然形状，同借贷门 A）。
//    ⛔ 别把这次改判读成「对全额回款是屏幕中性的」—— 跨月回款正是这个模块的常态。
//  · 实收 88 / 垫付 100 ⇒ 回款 `−88`，少回来的 12 **原样留在支出里**（⛔ 不再补第二行）；
//  · 实收 0 ⇒ **一行都不记**（`.markOnly`），那 100 全额留在支出里。
//
//  ⭐ **为什么日期是「回款那一刻」而不是原垫付日**：钱是那天回来的（逐字照借贷门 A
//  写还款行那条）。B 案旧差额行用原垫付日的理由是「那笔钱是**那天花的**」——
//  那句话在**回款**行上不成立，⛔ 别把它搬过来。
//
//  ⭐ **为什么不开一个 `claimRepay` 新档位**：rawValue 会进数据库列 / 导出 JSON / CSV /
//  AI anyOf 词表，加一档就是改契约；而方向由**金额符号**说已经够了 ——
//  与借贷那两档「都用符号表方向」逐字同一条约定。
//
//  ### 🕰 历史：A 案与 B 案（⛔ 别删 —— 存量账本里还留着 B 案写下的行）
//
//  **主案 A**（出局）是「加一格 `reimbursedAmount`（实收），合计贡献 = 垫付 − 实收」。
//  它出局的理由是**结构性**的：R-L 已经把「这一行算不算进花了多少」钉成**布尔**
//  （`LedgerEntryKind.counts(_:) -> Bool`），而那个布尔是穷举 switch 的推导值、
//  被一批求和语句 + 一道机检（`scripts/check-spending-basis.py`）钉着。
//  **布尔档表达不了「这一行贡献 40%」** —— 换成 Double 等于重跑整个 sweep。
//  ⭐ 这条理由**今天照旧成立**：C 案也没有动那个布尔，它把差额表达成**另一行账**。
//
//  **B 案**（2026-08-18 → 2026-09-12 在岗）：垫付行**永远 0 贡献**；确认回款时
//  实收 < 垫付 → **补记一笔普通支出行**（`amount = 垫付 − 实收`、`date` = 原垫付日、
//  分类/商户沿用原行、`note` 写死「报销差额」）。它随 2026-09-12 那次改判作废 ——
//  垫付一旦计入，「0 贡献 + 补差额」整条算术就重复计钱了。
//  ⚠️⚠️ **存量账本里那些旧差额行⛔ 不迁移、不改写**：它们落库时就是**普通消费行**
//  （`entryKind == nil`），今天照旧是普通消费行、照旧计入 —— 一次迁移改的是用户
//  三个月前已经看过的数字，代价远大于「那一行的备注写着一个今天不再产生的词」。
//
//  ## 四条硬边界（各一条会红的读者，见 `financeTests/ExpenseClaimTests.swift`）
//
//  ① **超额回款拒绝**（实收 > 垫付）：那是**收入**，这本账不记收入 ——
//     C 案下它还会更糟：回款行比垫付行还大 = 那个月凭空多出一笔**负支出**。
//  ② **负实收拒绝**：「收到 −50」不是一句有意义的话。
//  ③ **跨币种回款 v1 拒绝**：实收与垫付**同币种**，UI 上根本不给币种选择器。
//     跨币种回款要冻结一个汇率，那是「旅行账每笔冻结汇率」那笔独立投资。
//  ④ **实收 = 0 ≠ 不报了**：前者是「报了但一分没给」（仍是垫付、已结案、全额自付，
//     ⛔ **一行回款都不记**）；后者是**撤销垫付标记**（`entryKind` 回 nil，
//     这一行变回普通消费）。**两条路、两个动作、两句回执** —— ⛔ 别合并。
//     ⚠️ 两条路对「这个月花了多少」的**净效果相同**（都是那笔钱原样留在支出里），
//        但账本形状不同，而账本形状正是用户三个月后唯一能读到的东西。
//     ⚠️ 这一条的**理由随 C 案换了一半**：B 案下「净效果相同」靠的是
//        「垫付 0 贡献 + 补记一整笔」，今天靠的是「垫付本来就计入 + 不记回款行」。
//
//  ## ⚠️ 结清那一格：`settledAt`，⛔ 不是 `reimbursedAt`
//
//  库里**没有** `reimbursedAt` 这个字段。`Transaction.settledAt` 一格覆盖
//  **报销回款**与**借贷结清**（碑在那一列上：那是「同一件事的两个名字」）。
//  ⇒ 本模块与借贷模块的「待办 / 已归档」分段判据是**同一条**：`settledAt == nil`。
//
//  ## ⚠️ 判据一律转调 `LedgerKindBridge`，⛔ 不写字符串比较
//
//  `entryKind == "reimbursable"` 这种写法会同时漏掉两条裁定
//  （「一档对两档」与「不认识的档位串谁都不是」）。本文件里唯一的判据入口是
//  `LedgerQueryKind.reimbursable.matches(stored:)` / `LedgerQuerySettleState.matches(settledAt:)`。
//

import Foundation
import SwiftData

// MARK: - 1. 口径（纯函数，零 SwiftUI、零 fetch）

/// 「垫的钱有多少还没回来」的**全部算术**。⚠️ 页面里一次求和都没有。
enum ExpenseClaimLedger {

    // MARK: 1.1 判据（三条，全部转调 `LedgerKindBridge`）

    /// 「这一行是垫付吗」。**本处零逻辑** —— 判据在 `LedgerKindBridge`。
    static func isClaim(_ rawKind: String?) -> Bool {
        LedgerQueryKind.reimbursable.matches(stored: rawKind)
    }

    /// 待回款的行（垫付 且 还没结清），**日期倒序**。
    ///
    /// ⚠️ 调用方已经用 `@Query` 谓词按档位筛过一遍，这里**再筛一次**是刻意的：
    /// 两处各筛一半迟早有一处忘了（同 `RelationsLedger.buckets` 那条约定）。
    static func outstanding(_ rows: [Transaction]) -> [Transaction] {
        rows.filter {
            isClaim($0.entryKind)
                && LedgerQuerySettleState.outstanding.matches(settledAt: $0.settledAt)
        }
        .sorted { $0.date != $1.date ? $0.date > $1.date : $0.createdAt > $1.createdAt }
    }

    /// 「这一行是 C 案写下的**回款行**吗」（2026-09-12）。
    ///
    /// 判据三格：本档 + **负数** + 已填结清时刻。回款行与垫付行**同一档**
    /// （方向只由金额符号说，碑在 `LedgerEntryKind.reimbursable`），所以
    /// 「哪一行是回款」只能靠符号分。
    ///
    /// ⚠️⚠️ **它分不开一种边角，如实记**：一笔**退款被标成垫付**（负数垫付行）
    /// 在归档之后，这三格里没有一格能把它与真正的回款行分开。
    /// ⚠️⚠️ **2026-09-12 终验订正了这句碑的代价**：上一版写的是「代价只落在笔数上，
    /// 金额一格不差」—— 那句话**不全**。当时 `settled(_:)` 接的就是这条判据，
    /// 而页内归档段与钱包那一行的门都读 `settled(_:)` ⇒ 整本账里只有一行负数垫付行时，
    /// 那一段**整段不渲染**、钱包副行整条不印，那一笔在这个模块里彻底失联
    /// （金额确实在 `archive` 里，但没有任何入口能走到它）。
    /// ⇒ 今天两处门都读 `archive(_:)`（收全部已结清本档行），而「垫过几次」那个数
    /// 由 `settled(_:)` 与 `archive(_:)` 里的 **`amount > 0`** 直接答
    /// （⭐ 别让一次全额回款把「已回款 · N 笔」从 1 顶成 2 —— 那件事今天不是这个函数干的）。
    /// ⚠️⚠️ **这个函数在生产代码里已经没有调用点**（2026-09-12 终验那一刀把两处门与笔数
    /// 都换成了符号判据）。留着它只是给测试当**那条符号判据的命名读者**：
    /// 三格里少任何一格会怎样，靠它说得出口。
    /// ⛔ 想删它先把 `ExpenseClaimTests` ⑧b 组里那两条断言改成直接问 `amount` 与 `settledAt`。
    /// ⛔ 别为此再加一列「这是回款行」：两列真相不同步的那一天，
    /// 「哪一列说了算」没有答案（同 `LedgerEntryKind` 文件头那条「⛔ 不要裸 Bool」）。
    static func isRepayment(_ row: Transaction) -> Bool {
        isClaim(row.entryKind)
            && row.amount < 0
            && LedgerQuerySettleState.settled.matches(settledAt: row.settledAt)
    }

    /// 已回款的**垫付行**（垫付 且 已结清 且 **金额为正**），日期倒序。
    ///
    /// ⚠️ **2026-09-12 起多了一道「金额为正」**：C 案让同一档里多出一族负数行，
    /// 而钱包那一行与页内历史出口印的都是「已回款 · **N 笔**」—— 那个 N 数的是
    /// **垫付笔数**（用户垫过几次），⛔ 不是账本里的行数。少了这道，一次全额回款
    /// 会把那个数从 1 顶成 2。
    /// ⚠️ 判据写成**符号**而不是 `!isRepayment(_:)`（终验那一刀改的）：两者在回款行上
    /// 答案相同，但符号这一条问的是「这一行是不是一次**垫出去**」—— 它不必再借
    /// 「是不是回款行」绕一圈，而那一圈正是负数垫付行被误伤的地方。
    /// ⚠️⚠️ **这个函数⛔ 不许再当「有没有归档内容」的门用**：负数垫付行归档之后
    /// 它是空的，而那一桶里明明有行 —— 门走 `archive(_:)`，笔数走 `historyCount(...)`。
    static func settled(_ rows: [Transaction]) -> [Transaction] {
        rows.filter {
            isClaim($0.entryKind)
                && LedgerQuerySettleState.settled.matches(settledAt: $0.settledAt)
                && $0.amount > 0
        }
        .sorted { $0.date != $1.date ? $0.date > $1.date : $0.createdAt > $1.createdAt }
    }

    // MARK: 1.2 按币种分桶（⭐ 永不跨币种求和，宪章⑨）

    /// 一个币种的一桶。⭐ **可点单元是「币种」而不是「全部」** ——
    /// 钻取页（`AnalysisDrillDownView`）的页头合计是**单币种**的，喂它一批混币种的账
    /// 就是一次跨币种求和。单币种账本上这一条不可见（一桶就是一行）。
    struct Bucket: Identifiable {
        let currency: String
        /// 这一桶的净额（退款为负直接求和，与全 App 的段头小计同口径）。
        let total: Double
        let count: Int
        /// 这一桶里的全部账（钻取页直接吃它，⛔ 不再查一遍库）。
        let items: [Transaction]

        var id: String { currency }
    }

    /// 把一批账折成「币种 × 一桶」，**按币种码升序**。
    ///
    /// ⚠️ 顺序必须确定（⛔ 别让字典遍历顺序说了算）：同一本账每次重绘时
    /// `StatBlock` 里那几行的上下顺序都得一样，否则读起来像数字在跳。
    static func buckets(_ rows: [Transaction]) -> [Bucket] {
        grouped(rows) { _ in true }
    }

    /// **归档那一桶**（2026-09-12 C 案新增）：`items` = 全部**已结清的本档行**
    /// —— 垫付行与回款行**两种符号都在**（钻取页直接吃它，页头于是印
    /// 「支出 X · 回款 / 借入 Y · 净 Z」，那一支在 `AnalysisMonthPage.negativeSplit`）。
    ///
    /// ⭐ 三个数**刻意不同源**，⛔ 别「顺手统一」：
    /// · `items` = 两族全收（钻取页要看得见钱是怎么回来的）；
    /// · `count` = **只数垫付笔数**（屏上那句「已回款 · N 笔」问的是「垫过几次」）；
    /// · `total` = **净额**（垫付 − 回款；全额回来的那些桶因此趋近 0，那是实话）。
    ///
    /// ⚠️⚠️ **这一份才是「有没有归档内容」的唯一判据**（2026-09-12 终验改的）：
    /// 页内那一段的门与钱包那一行的门都读它，⛔ 不是读 `settled(_:)` ——
    /// 后者只数垫付笔数，一本「只有一行负数垫付行」的账在它眼里是空的。
    /// ⚠️ `count` 可以是 0 而 `items` 非空（就是上面那一档）；屏上那个数走
    /// `historyCount(claimCount:rowCount:)` 兜底，⛔ 别让「已回款 · 0 笔」上屏。
    static func archive(_ rows: [Transaction]) -> [Bucket] {
        let archived = rows.filter {
            isClaim($0.entryKind)
                && LedgerQuerySettleState.settled.matches(settledAt: $0.settledAt)
        }
        // 与 `settled(_:)` 逐字同一条判据（「这一行是不是一次垫出去」），⛔ 别让两处分家。
        return grouped(archived) { $0.amount > 0 }
    }

    /// 屏上那句「已回款 · **N 笔**」里的 N：先数**垫过几次**，一笔都数不出来时退回**行数**。
    ///
    /// ⚠️ 这道兜底挡的是一本真实的账：整本账里只有一行**负数垫付行**（一笔退款被用户
    /// 标成了垫付）且已归档 —— 它不是一次「垫出去」，`claimCount` 于是是 0，
    /// 而那一行确确实实躺在归档那一桶里。印「0 笔」是屏幕上的一句假话
    /// （点进去有东西），整段不印则那一笔在这个模块里彻底失联。
    /// ⚠️ 它**只影响那个数怎么念**，⛔ 不影响任何金额：金额永远是 `Bucket.total`。
    static func historyCount(claimCount: Int, rowCount: Int) -> Int {
        claimCount > 0 ? claimCount : rowCount
    }

    /// 两个分桶口共用的那一趟（⛔ 别复制成第二份：币种归一、排序、求和三件事一处）。
    ///
    /// - Parameter counting: 哪几行算进 `count`（`buckets` 全收，`archive` 只数垫付行）。
    private static func grouped(_ rows: [Transaction],
                                counting: (Transaction) -> Bool) -> [Bucket] {
        var groups: [String: [Transaction]] = [:]
        for row in rows {
            groups[normalizedCode(row.currencyCode), default: []].append(row)
        }
        return groups.map { code, items in
            // spending-basis: 这一页问的是「垫的钱有多少还没回来」与「归档那一桶净剩多少」，
            // ⇒ **刻意含全部本档行**（垫付 + 回款、两种符号），判据在上面的 `isClaim`。
            // ⚠️ 2026-09-12 之前这里写的是「垫付行的定义就是不计入合计，接那道判据会让整页
            // 恒为 0」—— 那句话今天是**假的**（`reimbursable` 已经计入）；不接判据的
            // 真正理由换成了上面这一句：这两个数回答的**不是**「花了多少」。
            // ⛔ 别把这一条当先例去给别的金额聚合开口子（同 `RelationsLedger` 那块碑）。
            let total = MoneyRounding.displaySum(items.map(\.amount), times: 1, to: code)
            return Bucket(currency: code, total: total,
                          count: items.filter(counting).count, items: items)
        }
        .sorted { $0.currency < $1.currency }
    }

    /// 币种码归一（trim + 大写）—— 与 `RelationsLedger` / `TallyCounter` 同一条。
    private static func normalizedCode(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    /// 「3 entries / 1 entry」。⚠️ 英文的名词与单复数是**英文自己的事**，
    /// 中文侧传裸整数（同 `IOULedger.entryCountEN` / `TallyCounter.timesCountEN`）。
    /// ⚠️ 2026-09-28 起 App 里**没有调用点**了（唯一的读者是钱包孤儿链接那句「待补卡名 · N 笔」，
    ///   同一轮改成「没写卡名的充值」、不再印笔数）。留着是因为 `HiddenCountCopyParityTests` 拿它当
    ///   entries 那一族的参照（`IOULedger` 那份仍在屏幕上），以及那条链接要回退时它是现成的英文单复数。
    static func entryCountEN(_ count: Int) -> String {
        count == 1 ? "1 entry" : "\(count) entries"
    }

    // MARK: 1.3 回款（C 案的**全部**算术）

    /// 一次回款确认的结果。⭐ **纯函数的产物** —— 写入路径只负责执行它。
    enum Settlement: Equatable {
        /// 要记**一行回款**：`amount` 是**正数**（= 实收，已按币种最小单位取整），
        /// 写库那一刻取负号。`received == nil`（没展开实收框）时它就是垫付额本身。
        case repay(Double)
        /// **只写结清时刻，⛔ 一行都不记**。**三种**情形落在这里：
        /// · 实收 = 0（「报了但一分没给」—— 那笔钱原样留在支出里，硬边界④）；
        /// · 垫付行本身 ≤ 0 或不是有限数（一笔退款被标成了垫付）——「回来了多少」
        ///   在那一行上没有意义，只给「整笔确认」= 只归档；
        /// · **垫付额不足一个最小单位**（`0.004 GBP` / `JPY 0.4`，取整后是 0）——
        ///   2026-09-12 终验补的那一格：那一趟要记的是一行「−0.00」，
        ///   而用户按下去的是一次**合法**的「已回款」。
        ///   ⚠️ 这一格**只在「全额」与「实收 ≤ 垫付」两条路上**落 `.markOnly`：
        ///   同一行上「实收 30」仍是 `.refused(.overpaid)`、「实收 −50」仍是
        ///   `.refused(.negativeReceipt)`（⛔ 别让一次该点名拒绝的输入被它吞成「只归档」）。
        /// ⛔ **不写 0 元行**：`TransactionManager.save` 的 `amount != 0` 守卫会当场抛，
        ///   而用户按下去的是一次合法的「已回款」。
        case markOnly
        /// 这次确认立不住，理由见 `Refusal`。
        case refused(Refusal)
    }

    /// 为什么这次回款确认不能落库。⚠️ 每一条都在 UI 上有一句**点名**的话，
    /// ⛔ 不是一句「保存失败」。
    ///
    /// ⚠️ **2026-09-12 少了一条**：`notApplicableToRefund`（负数垫付行）随 C 案并进了
    /// `.markOnly` —— 那一行本来就**归档得了**，把它报成一次「失败」是假话
    /// （旧 UI 上它只会在程序化调用时出现：实收框在负数行上根本不渲染）。
    /// ⛔ 别留着那个死档：`ExpenseClaimTests` 那条「N 条话术互不相同」按 `allCases` 数，
    /// 一条永不产生的拒绝会让它一直替一句没人看得见的话占位（今天那个 N 是 **4**）。
    /// ⚠️ AI 那条路上「对着负数垫付行说『只报回来 30』」照旧点名拒 —— 拒的是
    /// `EntryEditRefusal.receivedNotApplicable`，闸在 `SingleEntryEdit` 的 `.markOnly` 分支上。
    enum Refusal: String, CaseIterable, Equatable, Sendable {
        /// 这一行根本不是垫付（档位被别处改过了）。
        case notAClaim
        /// 已经结清过了（幂等：⛔ 不许把结清时刻冲成「刚才」）。
        case alreadySettled
        /// 实收 > 垫付。**那是收入，这本账不记收入**（硬边界①）。
        case overpaid
        /// 实收是负数（硬边界②）。
        case negativeReceipt
    }

    /// ⭐⭐ **C 案的唯一一处算术**。
    ///
    /// - Parameters:
    ///   - claimed: 原垫付行的金额（**原样**，可能是负数 —— 那一档落 `.markOnly`）。
    ///   - received: 实收金额；`nil` = 用户没展开那个框 = **全额回款**。
    ///   - currency: 原垫付行的币种。⚠️ 实收与垫付**同币种**（硬边界③，UI 上不给选择器）。
    /// - Returns: 见 `Settlement`。
    ///
    /// ⚠️ 比较与取整全在**最小单位整数**上做（`MoneyRounding.toMinorUnits`），⛔ 不比 Double：
    /// `100.0 - 99.995` 这种浮点尾巴会让「全额」被判成「差 0.005」，
    /// 于是账本里凭空多一行 0.01 的回款。
    static func settlement(claimed: Double,
                           received: Double?,
                           currency: String) -> Settlement {
        let code = normalizedCode(currency)
        // 负数 / 非有限数的垫付行：算不出「回来了多少」，只给「整笔确认」。
        guard claimed.isFinite, claimed > 0 else { return .markOnly }
        let claimedMinor = MoneyRounding.toMinorUnits(claimed, code: code)

        // 没展开那个框 = 全额回款 ⇒ 回款额就是垫付额本身（⛔ 别原样回传 `claimed`：
        // 那会把一个没取过整的 Double 写进账本，而屏幕上那一行是取整后的）。
        guard let received else {
            // 垫付额取整之后不足一个最小单位（`0.004 GBP` ⇒ 0）：**与实收 0 同一条理由** ——
            // 记下去的会是一行 `−0.00`，而 `save` 的 `amount != 0` 守卫会当场抛
            // （上面那道 `claimed > 0` 拦不住它：0.004 是正数）。
            // ⚠️⚠️ 这道 guard 要挡的**只是 `received == nil` 这条路**（它不经过下面那道
            //    `receivedMinor > 0`），所以它就收在这一支里。⛔ 别把它提到函数开头：
            //    2026-09-12 终验曾经那么放过一次，于是同一行上「实收 30」（超额）与
            //    「实收 −50」（负实收）两条硬边界结构上再也触发不了 —— 一次该被点名拒绝的
            //    输入被当成「只归档」静默吞掉。
            guard claimedMinor > 0 else { return .markOnly }
            return .repay(MoneyRounding.fromMinorUnits(claimedMinor, code: code))
        }
        guard received.isFinite, received >= 0 else { return .refused(.negativeReceipt) }

        let receivedMinor = MoneyRounding.toMinorUnits(received, code: code)
        // 硬边界①：实收 > 垫付。⚠️ 垫付取整为 0 的那一行上这一条照样把门
        //（`0.004` 的垫付 + 实收 30 ⇒ 超额拒，⛔ 不是「只归档」）。
        if receivedMinor > claimedMinor { return .refused(.overpaid) }
        // 实收 = 0（或小到不足一个最小单位；垫付也不足一个最小单位时同样落这里）：
        // ⛔ 一行都不记（硬边界④）。
        guard receivedMinor > 0 else { return .markOnly }
        return .repay(MoneyRounding.fromMinorUnits(receivedMinor, code: code))
    }

    /// 这个模块里那几处日期的**唯一**写法（待回行的副文本 / 回款确认卡那句话）。
    ///
    /// ⚠️ 跟 **App 语言**走（`appLocale`），⛔ 不跟系统语言走 —— 这个 App 有自己的
    /// 语言开关，而 `Date.formatted()` 不带 locale 时跟的是系统那一个。
    static func dayText(_ date: Date, _ lang: String) -> String {
        date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(appLocale(lang)))
    }

    /// 回款那一行的备注。⭐ **它是账本里唯一解释那一行来历的东西**，⛔ 不许省。
    ///
    /// ⚠️ 语言按**写下的那一刻**的界面语言冻结（同种子分类那条单向门）：
    /// 备注是用户数据，改语言不该去改写已经存进去的字。
    /// ⚠️ **2026-09-12 换了串**（旧 B 案那条是「报销差额 / Claim shortfall」）：
    /// 存量账本里带旧串的那些行**原样留着**（它们是普通消费行，见文件头「历史」）。
    static func repaymentNote(_ lang: String) -> String {
        L("报销回款", "Claim repayment", lang)
    }

    /// ⭐ 回款确认卡上那句话的**唯一一份** —— 手动那条路的 alert message 与
    /// AI 那张单笔确认卡**逐字同一句**。
    ///
    /// ⚠️⚠️ **2026-09-12 终验抽出来的**：两条路原来各写了一句，而 AI 那句
    /// **无条件**印「少回来的那一段留在支出里」—— 实收 == 垫付那一趟一分钱都没留下，
    /// 屏幕上于是多一句假话（手动那条路早就是按「真的少回来了」把门的）。
    /// ⇒ 判据与句子一起收进这一处：同一件事⛔ 不许有两个说法（宪章⑨）。
    ///
    /// ⚠️ `gap` 在**最小单位整数**上判正负（⛔ 不比 Double）：浮点尾巴会让一次全额
    /// 回款印出「少回来的 £0.00」。
    /// ⚠️ 一句话里两条口径各管各的，⛔ 别顺手统一：金额走 `SignedAmountText.string`
    /// （跟**设备地区**），日期走 `dayText`（跟 **App 语言**）。
    /// ⚠️ 这一句会进系统 alert 的 message，那里挂 `.moneyBlur()` 不生效 ——
    /// 它本来也在豁免里（「用户正在核对的那个数」），整段理由在调用点。
    ///
    /// - Parameters:
    ///   - money: 会记下去的回款额（**正数**）。
    ///   - gap: 留在支出里的那一段（垫付 − 实收；`<= 0` = 全额回来了）。
    ///   - day: 回款那一行的日期（= 今天；⛔ 不是原垫付日）。
    static func repayPreviewLine(money: Double, gap: Double, day: Date,
                                 merchant: String, currency: String, lang: String) -> String {
        let moneyText = SignedAmountText.string(money, code: currency)
        let dayString = dayText(day, lang)
        guard MoneyRounding.toMinorUnits(gap, code: normalizedCode(currency)) > 0 else {
            return L("会记一行回款 \(moneyText)（\(dayString) · \(merchant)），这一笔全额回来了。",
                     "A repayment of \(moneyText) will be logged (\(dayString) · \(merchant)) — the full amount came back.",
                     lang)
        }
        let gapText = SignedAmountText.string(gap, code: currency)
        return L("会记一行回款 \(moneyText)（\(dayString) · \(merchant)），少回来的 \(gapText) 留在这个月的支出里。",
                 "A repayment of \(moneyText) will be logged (\(dayString) · \(merchant)); the \(gapText) not returned stays in this month’s spending.",
                 lang)
    }

    // MARK: 1.4 撤销凭据（判据抽成纯函数，好让单测钉住）

    /// 「确认回款」那一下的撤销还作不作数：判据只有一条 ——
    /// **那一下写进 `settledAt` 的时刻，现在还原封不动**。
    ///
    /// 为什么判据是「值没被动过」而不是「还是同一行账」：撤销做的事是把 `settledAt`
    /// 写回 nil，而在确认与撤销之间**任何**写入（别处又结清了一次、导入了一份备份、
    /// 将来新增的任何动作）都会让那次写回变成时光倒流。按值比较则谁动过谁就让凭据
    /// 自己失效 —— ⛔ 不必每新增一个动作都记得回来清一次凭据
    /// （照 `RecurringDueSheet.undoCredentialIsValid` 那条，理由逐字相同）。
    static func settleCredentialIsValid(currentSettledAt: Date?, wroteAt: Date) -> Bool {
        currentSettledAt == wroteAt
    }

    /// 「不报了」那一下的撤销还作不作数：那一下写进去的是**空档位**（普通消费），
    /// 所以判据是「现在还是普通消费」。
    ///
    /// ⚠️ 走 `LedgerQueryKind.plain.matches(stored:)` 而不是 `== nil`：
    /// **不认识的档位串⛔ 不算普通消费**（`LedgerKindBridge` 文件头②）——
    /// 一份来自更新版本的备份把这一行改成了未来的某一档时，撤销必须自己失效。
    static func dropCredentialIsValid(currentKind: String?) -> Bool {
        LedgerQueryKind.plain.matches(stored: currentKind)
    }

    /// 回款那一行还是**我们刚写下的那一行**吗（撤销时要把它一起删掉）。
    ///
    /// ⚠️ **六格全对才算数**：档位 / 结清时刻 / 商户 / 日期 / 币种 / 金额 ——
    /// 逐字照 `IOUSettleLedger.repaymentIsPristine`（门 A 那一行的同款判据），
    /// 理由一模一样：`updateTransaction` 恰好会写商户 / 日期 / 币种三格且
    /// **明确不碰 `settledAt`**，少了它们，用户「把这一行改嫁给另一笔账」之后
    /// 金额与时刻两条仍然成立，撤销会把他刚改过的那笔钱**静默删掉**。
    /// 用户在这中间手动改过它 = 那是他后来的明确表态，⛔ 撤销不许把它删掉
    /// （同 `BulkLedgerEdit.restoreMatches` 里那条 `stillLanded`）。
    ///
    /// ⚠️ 档位那一格走 `LedgerQueryKind.reimbursable.matches(stored:)`（⛔ 不写字符串比较：
    /// 那会漏掉「不认识的档位串谁都不是」那条裁定）。
    /// ⚠️ 金额比的是 **−expected**：回执里记的是回款额（正数），库里那一行是负数。
    ///
    /// ⚠️⚠️ **日期那一格比的是 `==`，⛔ 不留 1 秒容差**（2026-09-12 终验删掉的）：
    /// 上一版照 `BulkLedgerEdit.restoreDateTolerance` 抄了一条容差，理由写的是
    /// 「凭据经流水存进 `UserDefaults` 时 ISO8601 会截掉亚秒」——**那条理由在这里不成立**：
    /// 亚秒被截掉的凭据在**上面两行**就被 `settledAt == stampedAt`（精确比）挡住了，
    /// 根本走不到日期这一格。⇒ 那条容差一天也没生效过，却让碑上多一句假话。
    /// ⭐ `restoreMatches` 那边的容差**是真的在干活**：它拿存下来的日期直接去库里捞行，
    /// 前面没有任何一道精确比的闸 —— ⛔ 别照这里的结论去删它。
    /// ⚠️ `IOUSettleLedger.repaymentIsPristine` 同批同改（两处形状必须逐字一致）。
    ///
    /// - Parameters:
    ///   - merchant / date / currency: **库里此刻那一行**的三格（可能已被改过）。
    ///   - expectedMerchant / expectedCurrency: 写下去那一刻**落库后**的回款行那两格
    ///     （回执 `ClaimSettleReceipt` 记着）。⛔ 别拿 `row.merchant` 去跟自己比 ——
    ///     那是一道永远绿的门。
    ///     ⚠️⚠️ **2026-09-12 终验起⛔ 也别从原垫付行现取**：上一版传的是
    ///     `claim.merchant` / `claim.currencyCode`，那两格**在这中间同样可以被改**
    ///     （`updateTransaction` 恰好会写商户与币种）—— 用户把垫付行改嫁到另一个商户
    ///     名下之后，回款行与它比不上，撤销会被拒；反过来把**回款行**改嫁出去、
    ///     再顺手把垫付行改成同一个名字，这道门又会放行。两头都错，改成取回执。
    ///     形状逐字照 `IOUSettleLedger.repaymentIsPristine`（门 A 早就是回执那一份）。
    ///   - stampedAt: 那一下写进 `settledAt` 的时刻（回款行的 `date` 也是它）。
    static func repaymentIsPristine(amount: Double,
                                    rawKind: String?,
                                    settledAt: Date?,
                                    merchant: String,
                                    date: Date,
                                    currency: String,
                                    expected: Double,
                                    expectedMerchant: String,
                                    expectedCurrency: String,
                                    stampedAt: Date) -> Bool {
        guard LedgerQueryKind.reimbursable.matches(stored: rawKind) else { return false }
        guard settledAt == stampedAt else { return false }
        guard merchant == expectedMerchant else { return false }
        guard date == stampedAt else { return false }
        let code = normalizedCode(expectedCurrency)
        guard normalizedCode(currency) == code else { return false }
        return MoneyRounding.toMinorUnits(amount, code: code)
            == MoneyRounding.toMinorUnits(-expected, code: code)
    }
}

// MARK: - 2. 写入路径（全部 **throwing**，⛔ 没有一条 `try?`）

/// ⭐⭐ **为什么这四个函数长在这里、而不是在 `TransactionManager.swift` 里**
/// （2026-08-18 R-M1 的裁定，理由写全免得下一个人以为是随手放的）：
///
/// ① `finance/TransactionManager.swift` 是 168K 的巨型文件，而 R-M1/M2/M3 三轮**并行** ——
///    每人往那里塞一段写入 = 三份必然冲突的补丁。`BulkLedgerEdit.swift` 已经立了
///    「写入路径按主题分文件、以 `extension TransactionManager` 落地」的先例。
/// ② 「⛔ 别在 `TransactionManager` 里另开一个 `settledAt` 写入函数」那条派工纪律的
///    **本意**是「⛔ 别让结清有两套语义」。所以下面这条路**逐字复用**改动词
///    `.settle` 的三条语义：**一次动作一个时刻** / **已结清的不再动** /
///    **只碰它自己那一格**（⛔ 不碰 `createdAt` —— 60 秒幂等守卫锚在它上面）。
///
/// ⚠️⚠️ **为什么逐笔确认不能直接调 `applyBulkEdit(.settle)`**（这是本轮最要紧的一条裁定）：
/// `LedgerEditRequest` 的选取器只有「时段 × 商户**子串** × 分类 × 档位 × 账户」——
/// 它**表达不出「就这一笔」**。同一家店有两笔未回款时，一次逐笔确认会**结清两笔**，
/// 而确认卡上只说了一笔 —— 那正是「说改 N 笔 = 真改 N 笔」这条纪律的反面。
/// ⇒ 逐笔那条路必须能点名一行。撤销仍然走**同一套凭据语义**
/// （值没被动过才作数），⛔ 不另造一套还原逻辑。
extension TransactionManager {

    /// 一次回款确认的回执。**如实说发生了什么** —— 撤销条与收工那句话都读它。
    ///
    /// ⚠️ `Equatable` 是给 `ExpenseClaimView.ClaimUndo.Kind` 用的（那个枚举要求它）。
    struct ClaimSettleReceipt: Equatable {
        /// 写进 `settledAt` 的那个时刻（撤销凭据的一半）。
        let settledAt: Date
        /// 记下的那一行回款（`nil` = `.markOnly`，账本形状一个字节没变）。
        let repayment: Transaction?
        /// 回款金额（**正数**；`nil` = `.markOnly`）。⚠️ 与 `repayment` 同生同灭。
        let repaymentAmount: Double?
        /// 那一行**落库之后**的商户与币种（撤销凭据的另外两格）。
        ///
        /// ⚠️⚠️ **⛔ 别在撤销时从垫付行现取这两格**（2026-09-12 终验补的，逐字照
        /// `IOUSettleReceipt` 那两格）：`save()` 会 trim/大写币种码，而垫付行的商户
        /// 在这中间也可能被用户改掉 —— 凭据必须是**写下去那一刻的快照**。
        let repaymentMerchant: String?
        let repaymentCurrency: String?
    }

    /// ⭐ **确认回款**（C 案，2026-09-12）。
    ///
    /// - Parameters:
    ///   - claim: 那一笔垫付行。
    ///   - received: 实收金额；`nil` = 全额回款。
    ///   - now: 结清时刻（⚠️ 由调用方传，测试要钉得死）——
    ///     ⭐ 它同时是**回款行的日期**：钱是那天回来的（照借贷门 A）。
    ///   - lang: 回款那一行 `note` 的语言（写下即冻结，见 `repaymentNote`）。
    /// - Returns: 回执。
    /// - Throws: `LedgerIntentError.databaseUnavailable` / `.invalidAmount` /
    ///   `ExpenseClaimLedger.Refusal`（点名的那四条）。
    @discardableResult
    func settleClaim(_ claim: Transaction,
                     received: Double?,
                     now: Date = Date(),
                     lang: String) throws -> ClaimSettleReceipt {
        // 降级容器：改掉的东西一退出就没了，而这一步是当着一句「已回款」说给用户听的。
        guard !SharedModelContainer.shared.isDegraded else {
            throw LedgerIntentError.databaseUnavailable
        }
        guard ExpenseClaimLedger.isClaim(claim.entryKind) else {
            throw ExpenseClaimLedger.Refusal.notAClaim
        }
        // 幂等：**已结清的不再动**（⛔ 别把结清时刻冲成「刚才」——
        // 与 `bulkCandidates` 里 `.settle` 那一支逐字同判据）。
        guard claim.settledAt == nil else {
            throw ExpenseClaimLedger.Refusal.alreadySettled
        }

        let outcome = ExpenseClaimLedger.settlement(claimed: claim.amount,
                                                    received: received,
                                                    currency: claim.currencyCode)
        switch outcome {
        case .refused(let why):
            throw why

        case .markOnly:
            claim.settledAt = now
            try saveClaimEdit()
            return ClaimSettleReceipt(settledAt: now, repayment: nil, repaymentAmount: nil,
                                      repaymentMerchant: nil, repaymentCurrency: nil)

        case .repay(let amount):
            // ⚠️ 顺序：先在内存里写结清时刻，再让 `save(...)` 把**两件事一起**落库 ——
            //    同一个 `ModelContext` 的一次 `context.save()`。分两次存的下场是
            //    「结清了但回款那一行没写进去」这种半截状态：那个月的支出会永久多出那一笔。
            claim.settledAt = now
            do {
                // ⭐ 回款行的六格（⛔ 一格都不许省，每一格都有它挡的那件事）：
                //   · `amount = −回款额` —— 负数 = 钱回来了（全仓退款语义，方向只由符号说）；
                //   · `entryKind = reimbursable` —— **与垫付行同一档**，⛔ 不开新档位
                //     （rawValue 是契约，整段理由在 `LedgerEntryKind.reimbursable`）；
                //   · `date = now` —— **钱是那天回来的**（照借贷门 A）；⛔ 不是原垫付日
                //     （B 案差额行用原垫付日的理由「那笔钱是那天花的」在回款行上不成立）；
                //   · `settledAt = now` —— 与垫付行同一个时刻，撤销凭据靠它认人；
                //   · 商户 / 分类沿用原垫付行 —— 一次回款与它抵的那笔垫付要落在同一格里；
                //   · `note` 写死「报销回款」—— 账本里唯一解释这一行来历的东西。
                // ⚠️ `allowDuplicate: true`：同商户同额同日（全额回款 + 当天垫付）会撞上
                //    60 秒幂等守卫 —— 而用户此刻是**明确要求**记这一笔。
                // ⚠️⚠️ `consultsMerchantRules: false`（⛔ 别摘）：`save` 的默认链第一步是
                //    商户规则表，而这一行的商户是从垫付行抄来的 —— 一条用户手写的
                //    「差旅垫付 → 交通」规则会把**显式传进去的分类**顶掉（那道判据把
                //    哨兵与 nil 看成同一件事，逐字同 `IOUSettleLedger.repaymentCategory` 那块碑）。
                let row = try save(amount: -amount,
                                   currency: claim.currencyCode,
                                   merchant: claim.merchant,
                                   date: now,
                                   category: claim.category,
                                   allowDuplicate: true,
                                   note: ExpenseClaimLedger.repaymentNote(lang),
                                   entryKind: LedgerEntryKind.reimbursable.rawValue,
                                   settledAt: now,
                                   consultsMerchantRules: false).transaction
                return ClaimSettleReceipt(settledAt: now, repayment: row, repaymentAmount: amount,
                                          repaymentMerchant: row.merchant,
                                          repaymentCurrency: row.currencyCode)
            } catch {
                // `save()` 自己不回滚，而内存里那一格 `settledAt` 已经改了 ——
                // 下一次任何成功的 save 都会把它冲进库（同 `applyBulkEdit` 那块碑）。
                context.rollback()
                throw error
            }
        }
    }

    /// **撤销**刚才那一下回款确认：结清时刻写回 nil，并把回款那一行删掉。
    ///
    /// ⚠️⚠️ **回款那一行必须一起删**：留着它 = 账重新回到待办段、而那笔回款
    /// 还在把这个月的支出往下压，用户再确认一次就是**双抵**。
    /// ⚠️ 凭据无效（那一行被用户改过 / 结清时刻被别处动过）时**什么都不做**并抛错 ——
    /// ⛔ 不许「删一半」。
    ///
    /// - Parameters:
    ///   - wroteAt: 那一下写进 `settledAt` 的时刻。
    ///   - repayment / repaymentAmount: 回执里那一行与它的金额（`nil` = `.markOnly`，没行可删）。
    ///   - repaymentMerchant / repaymentCurrency: 回执里那一行**落库后**的商户与币种 ——
    ///     它们是凭据的两格，⛔ 不许从垫付行现取（整段理由在 `repaymentIsPristine` 上）。
    ///     ⚠️⚠️ **有行可删却缺这两格 ⇒ 整个撤销拒绝**（一格都不动）。这一档今天只有
    ///     一个真实来源：**升级前**由旧 B 案写下、还留在 `AssistantActionLog` 里的那条
    ///     `.claimShortfall` 流水 —— 它的伴随行是一行**普通消费差额行**，
    ///     按今天这套凭据本来也必被拒（碑在 `SingleEntryPayload` 上）。
    /// - Throws: ⭐ round2 · aa-remnants 对抗审查修补（2026-10-21，NF-6）：凭据都成立、但这一行**此刻**是借出档、
    ///   链着的 AA 支出此刻不在 ⇒ `BulkLedgerRefusal.splitClaimSourceDeleted`（一格不动，回款行也⛔ 不删）——
    ///   结清那一刻它是垫付，撤销会写出一行「未结清欠账、支出已删」，用户 10-01 那句「支出没了欠账不能留」
    ///   不许从这扇门绕回来（判据单点 `claimUndoRevivesDeletedSplitSource`）。
    func unsettleClaim(_ claim: Transaction,
                       wroteAt: Date,
                       repayment: Transaction?,
                       repaymentAmount: Double?,
                       repaymentMerchant: String?,
                       repaymentCurrency: String?) throws {
        guard !SharedModelContainer.shared.isDegraded else {
            throw LedgerIntentError.databaseUnavailable
        }
        guard ExpenseClaimLedger.settleCredentialIsValid(currentSettledAt: claim.settledAt,
                                                         wroteAt: wroteAt) else {
            throw ExpenseClaimLedger.Refusal.alreadySettled
        }
        if let repayment, let repaymentAmount {
            // ⚠️ 期望的商户 / 币种取**回执**那两格（写下去那一刻的快照）——
            //    ⛔ 别拿回款行自己跟自己比（永远绿的门），也⛔ 别从垫付行现取
            //    （那两格在这中间同样会被改，整段理由在 `repaymentIsPristine` 上）。
            guard let repaymentMerchant, let repaymentCurrency,
                  ExpenseClaimLedger.repaymentIsPristine(amount: repayment.amount,
                                                         rawKind: repayment.entryKind,
                                                         settledAt: repayment.settledAt,
                                                         merchant: repayment.merchant,
                                                         date: repayment.date,
                                                         currency: repayment.currencyCode,
                                                         expected: repaymentAmount,
                                                         expectedMerchant: repaymentMerchant,
                                                         expectedCurrency: repaymentCurrency,
                                                         stampedAt: wroteAt) else {
                throw ExpenseClaimLedger.Refusal.alreadySettled
            }
        }
        // ⭐ NF-6（审查修补）：先判、再写 ⇒ 拒绝 = 一格都不动（回款行也不删）。排在两道凭据之后：凭据不成立时照旧是那一档的话，
        //   ⛔ 别抢着说「支出删了」（助手页出卡前那一问同样只在凭据成立时才算，碑在 `singleRestoreRevivesDeletedSplitSource`）。
        if try claimUndoRevivesDeletedSplitSource(claim) {
            throw BulkLedgerRefusal.splitClaimSourceDeleted
        }
        if let repayment, repaymentAmount != nil {
            context.delete(repayment)
        }
        claim.settledAt = nil
        try saveClaimEdit()
    }

    /// **标成垫付**（Set）。⚠️ 与「不报了」是成对的两个动作，命名照 Set / Clear ——
    /// ⛔ 不用 `On` / `Off`（R-K 评测台实测：共享词干 + On/Off 后缀让方向读不出来）。
    func setClaimMark(_ txn: Transaction) throws {
        try writeClaimKind(txn, to: .reimbursable)
    }

    /// **不报了**（Clear）：把垫付标记撤掉，这一行变回**普通消费**。
    ///
    /// ⚠️⚠️ **2026-09-12 起这一下⛔ 不再改变任何合计**（旧碑写的是「重新进合计」——
    /// 那句话今天是假的）：垫付行本来就计入，改成普通消费之后照旧计入，同一个数。
    /// 它改的是**账本形状**：这一行退出报销那一页、去向短语从「等报销」变回「花掉」。
    /// ⚠️ 它与「实收 = 0」是两件事（硬边界④）：那一条说的是「报了但一分没给」
    /// （仍是垫付、已结案、⛔ 不记回款行），这一条说的是「这笔本来就不该算垫付」。
    func clearClaimMark(_ txn: Transaction) throws {
        try writeClaimKind(txn, to: .plain)
    }

    /// 两个动作共用的那一格写入。⛔ **只碰 `entryKind` 一格** ——
    /// `createdAt` 是记账时刻、60 秒幂等守卫锚在它上面（同 `applyBulkEdit` 那块碑）。
    /// ⚠️ 翻译走 `LedgerKindBridge`（`.plain` → nil），⛔ 不在这里写字符串。
    private func writeClaimKind(_ txn: Transaction, to kind: LedgerQueryKind) throws {
        guard !SharedModelContainer.shared.isDegraded else {
            throw LedgerIntentError.databaseUnavailable
        }
        txn.entryKind = kind.storedWriteValue
        try saveClaimEdit()
    }

    /// 存 + 自动备份，失败就回滚。⚠️ SwiftData 的 `save()` 失败**不自己回滚**，
    /// 而 @Query 驱动的列表已经显示新状态 —— 下一次任何成功的 save 都会把它冲进库。
    private func saveClaimEdit() throws {
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
        LedgerAutoBackup.write(context: context)
    }
}

// MARK: - 3. 拒绝话术（点名做不到的是哪一件）

extension ExpenseClaimLedger.Refusal: LocalizedError {

    /// ⚠️ 这一族**不走 `L()`**：`LocalizedError.errorDescription` 拿不到 `appLanguage`
    /// （它是 `@AppStorage`，只在视图层有）。⇒ 页面上一律走
    /// `text(_:lang:)`，这一格只服务 `print` / 面包屑那一档。
    /// ⛔ 别在 UI 上印它 —— 那会跟着**系统**语言走，而这个 App 有自己的语言开关。
    var errorDescription: String? { "expense-claim refusal: \(rawValue)" }

    /// 屏幕上那句话。**点名做不到的是哪一件**，⛔ 不是一句「保存失败」。
    static func text(_ refusal: ExpenseClaimLedger.Refusal, lang: String) -> String {
        switch refusal {
        case .notAClaim:
            return L("这一笔已经不是垫付了。", "This entry isn’t marked as a claim any more.", lang)
        case .alreadySettled:
            return L("这一笔已经确认过了。", "This one has already been confirmed.", lang)
        case .overpaid:
            return L("实收比垫付多，这本账不记收入。",
                     "You received more than you paid out — this ledger doesn’t track income.", lang)
        case .negativeReceipt:
            return L("实收填一个不小于 0 的数。", "Enter an amount of 0 or more.", lang)
        }
    }
}
