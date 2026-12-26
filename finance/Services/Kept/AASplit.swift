//
//  AASplit.swift
//  finance
//
//  ⚠️ 纯搬运（P0-A，2026-11-09）：搬自已删除的 `finance/AASplitSheet.swift` 的 §1 / §1.5 / §1.6
//  —— AA 的算术 `AASplit`、「把每个人的份记成欠账」的写入委托 `AASplitIOUBridge`、外部预填
//  `AASplitPrefill`，都是零 SwiftUI 的纯函数 / 写入委托（写入走 `TransactionManager.save`）。
//  代码一个字节没改；§2 以后的 sheet 与三张 alert 随 1.0 UI 删除。
//  保留理由：v7 的 AA（18 AA / 19 AA 小票）与欠条（20 / 37）要的正是这份「N−1 份 loanOut 欠账」的口径，
//  E3（IOUEngine）/ U2 可以直接包着用。
//  ⚠️ 桥里取「借还款」种子分类走 `ModuleRegistry.seededCategoryNames(.iouLedger, in:)` —— v7 没有
//  模块播种，shim 恒给空表（见 ModuleShim.swift），欠账行的分类因此走 `save` 的既有规则链。
//

import Foundation
import SwiftData

// MARK: - 1. 算术（纯函数，零 SwiftUI）

/// AA 分账的**全部算术**。⚠️ 纯 Foundation 层的口径：视图里一次除法都没有。
enum AASplit {

    /// 人数上限。**50** 不是随手定的：它是这张 sheet 的 Stepper 上界，也是
    /// 「一桌人吃饭」这个场景的物理上界。⛔ 别放宽到几百 —— 那已经不是垫钱分账，
    /// 是收款，而这个 App 不做收款。
    static let maxPeople = 50

    /// **我的那份**（垫钱的那个人）。除不尽的零头全归他，理由见文件头。
    ///
    /// - Parameters:
    ///   - total: 账单总额。⚠️ 非有限 / ≤0 一律回 0（「算不出来」），
    ///     ⛔ 不返回一个负数或 NaN 去污染金额框。
    ///   - n: 一共几个人（**含我自己**）。`n < 1` 回 0；`n == 1` 就是全额。
    ///   - code: 币种码 —— 决定最小单位是几位（JPY 0 / GBP 2 / KWD 3）。
    static func share(total: Double, n: Int, code: String) -> Double {
        guard n >= 1, total.isFinite, total > 0 else { return 0 }
        let totalMinor = MoneyRounding.toMinorUnits(total, code: code)
        guard totalMinor > 0 else { return 0 }
        let base = (totalMinor / Double(n)).rounded(.down)
        // 0 ≤ remainder < n（整数除法的余数）。全部加给我。
        let remainder = totalMinor - base * Double(n)
        return MoneyRounding.fromMinorUnits(base + remainder, code: code)
    }

    /// **其他每个人的那份**（= 向下取整那一档）。
    ///
    /// 它上屏只有一个用途：分不匀的时候让用户**验得出**这几个数加起来正好是总额
    /// （宪章⑨「屏幕上的合计必须等于它可见组成部分之和」）。分得匀时它与
    /// `share` 相等，那一行就不必出现（宪章①：能删的字删）。
    static func othersShare(total: Double, n: Int, code: String) -> Double {
        guard n >= 2, total.isFinite, total > 0 else { return 0 }
        let totalMinor = MoneyRounding.toMinorUnits(total, code: code)
        guard totalMinor > 0 else { return 0 }
        return MoneyRounding.fromMinorUnits((totalMinor / Double(n)).rounded(.down), code: code)
    }

    /// 分得匀吗（余数为 0）。⚠️ 判据必须与上面两个函数**同一份**取整，
    /// ⛔ 别在视图里写 `share == othersShare` 之外的第三种判法。
    static func isEven(total: Double, n: Int, code: String) -> Bool {
        guard n >= 2 else { return true }
        return share(total: total, n: n, code: code) == othersShare(total: total, n: n, code: code)
    }

    /// **进金额框的那个数**，按「谁垫的钱」两档取（2026-08-31 用户拍板，理由见文件头）。
    ///
    /// 我垫 = `share`（基数 + 零头）；别人垫 = `othersShare`（整除基数，零头归垫付者）。
    /// ⛔ 刻意**不另写第三份除法** —— 两态只是从「加起来逐分等于总额」那个等式里
    /// 拿走不同的一项，`share` / `othersShare` 已经是那两项的唯一实现。
    /// ⚠️ 「别人垫 + n == 1」是矛盾配置（垫付者不在桌上？）：`othersShare` 的
    /// `n >= 2` guard 让它回 0，sheet 的 `canUse` 随之把按钮按灰 —— 算不出来就不给数。
    static func myShare(total: Double, n: Int, code: String, payerIsMe: Bool) -> Double {
        payerIsMe ? share(total: total, n: n, code: code)
                  : othersShare(total: total, n: n, code: code)
    }

    /// **只垫钱、自己不算一份**那一档（组织者）我实际掏出去、收不回来的那一点钱 = **零头**
    /// （2026-09-21，用户拍板「三档都要」）。
    ///
    /// - Parameter n: 分给**几个人**。⚠️ 这一档 **n 里不含我** —— 我不在这 n 个人里，
    ///   所以 `share(total:n:code:)` 那块「n = 一共几个人（含我自己）」的碑在这一档
    ///   **不被调用**（它没有被推翻，只是这一档用不到它）。
    /// ⚠️ 两条不变量在最小货币单位上**结构性**成立（`base` = 最小单位上的整除基数 ⌊total / n⌋）：
    ///   ① `payerOnlyRemainder + n × base ≡ total`（整数除法的定义）；
    ///      ⚠️ ⛔ 别写成 `n × othersShare`：`othersShare` 的 `n >= 2` 守卫在 n = 1 时回 0，
    ///      那一格上等式不成立（名单只有一个人时，那一个人欠的是全额 = `share(total:n:1)`）；
    ///   ② 恒 ≥ 0（余数恒在 [0, n)）。⭐ 除得尽时它就是 **0**，那是**正确答案**，
    ///      ⛔ 不是「算不出来」—— 放行闸别拿它当判据（见 sheet 的 `canCommit`）。
    /// ⛔ **别写成 `share(...) - othersShare(...)`**：那是一次 Double 减法，与本文件头
    ///   「算术全部在最小货币单位上做」正面冲突（同一块碑记着 `Double(k) * othersShare`
    ///   把 £100 ÷ 6 落库成 49.980000000000004 的实栽）。
    static func payerOnlyRemainder(total: Double, n: Int, code: String) -> Double {
        guard n >= 1, total.isFinite, total > 0 else { return 0 }
        let totalMinor = MoneyRounding.toMinorUnits(total, code: code)
        guard totalMinor > 0 else { return 0 }
        let base = (totalMinor / Double(n)).rounded(.down)
        return MoneyRounding.fromMinorUnits(totalMinor - base * Double(n), code: code)
    }
}

// MARK: - 1.5 欠账桥（写入委托，零 SwiftUI —— 2026-08-31 用户拍板）

/// 「我垫付」档那步可选项的落库半场：**N−1 份每一份都记成「他欠我份额」的账。**
/// （「我只垫钱、不算一份」那一档是 **N** 份 —— 行数一律由调用方经 `rows:` 说清，见 `shares`。）
///
/// ## 口径（实读 `IOUView.swift` / `LedgerEntryKind` / `ModuleRegistry.iouLedger` 后钉的）
///
/// · **落「借出借入」模块的形状，⛔ 不是「人情往来」**：欠账要的三件事 ——
///   余额按人净额（部分还款自动轧）、`settledAt` 归档、⭐ **我垫出去的这几份
///   算进我这个月的支出**（2026-09-09 用户改判：钱出了手就是支出，回款把它抵回去）
///   —— 全部由 `entryKind == .loanOut` 这一档承载（`countsTowardSpending`
///   今天为 **true**；余额 = Σ amount，回款负数自动净掉，见 `IOULedger` 文件头）。
///   ⚠️ 碑保留历史：改前这里写的是「⭐ **别人欠的钱绝不算进我的支出**（宪章⑨）……
///   `countsTowardSpending` 恒 false」——那是 D-H 权责发生制下的话；
///   2026-09-09 D-H 翻半边（借出本金 / AA 垫付计入、回款抵扣；⚠️「报销维持不计入」只是**那一天**的实况 —— 2026-09-12 用户把报销也翻成计入了）之后
///   它是**假话**，⛔ 别照旧句子以为这一档还在合计外面。
///   人情往来（gift）没有档位、没有结清，account 的是往来不是债。
/// · **人名写 `merchant` 格** —— 铁律的第二个有意例外（碑在 `IOUView.swift` 文件头）；
///   桥这条路走 `TransactionManager.save`，它**不学规则**（规则学习在 AI/交接那条路），
///   所以「张三 → 借还款」不会被学成永久规则，与 `avoidsMerchantRules` 的守卫不冲突。
/// · **金额在最小货币单位上算**（正数）：借出方向「钱出去了」= 正（`IOULedger`
///   勘定⑧：两档都用金额符号表达方向，`signedPrincipal` 就是 `tx.amount`）。
///   具名行 = 每份基数（与 `AASplit.othersShare` **同一份 base**），
///   合成行 = `fromMinorUnits(k × base)`。⛔ **别写 `Double(k) * othersShare`** ——
///   £100 分给 6 个人、k = 3 时那条浮点算式落库的是 `49.980000000000004`。
/// · **分类 = 「借还款」种子在这本账里此刻的名字**（`ModuleRegistry.seededCategoryNames`，
///   改名跟得住）。种子被删时**不复活它**（删了就是不要）——传 nil 走 `save` 的默认链。
///   ⚠️ 那条链的**第一步是商户规则**（`TransactionManager.suggestCategory` 的三级匹配），
///   一条都不命中才落哨兵「Uncategorized」。人名进 merchant 格正是这条路的既定形态，
///   所以用户手写的「张三 → 餐饮」规则**会**让这行落进「餐饮」——⛔ 别照旧句子以为
///   它恒等于哨兵。落到哪个分类都不影响认账：余额口径按 `entryKind` 筛，与分类无关。
/// · **日期 = 这一笔的日期**（2026-09-22 用户拍板，裁定 308）：确切说是按下「用这个数 / 只记欠账」
///   那一刻表单日期那一格的快照（`AASplitSheet.date`，必填）；回表单把日期改到另一天时，表单问一句
///   「刚记下的欠账也改到这一天吗？」（`AddTransactionFormView.owedRowsNeedMove` → `TransactionManager.followSplitSource`；
///   2026-10-01 裁定 316 起改币种同样问。旧 `moveDate` 已于 S-11 清理，四读者迁到真实来源链）。
///   整段理由在 `AASplitSheet.date` 那块碑上。`logOwedShares` 的 `date` 因此也**没有默认值**（见它的碑）。
///   ⚠️ 2026-10-01 改口（PROJECT.md §7-118 ①）：这里原来写的是「日期 = 记账那一刻……两者刻意不绑」——
///   那是 `b802daa`（2026-08-31）时的实况（调用点不传日期）；`f12ef6b` 改成这一笔的日期、`d311a8f`
///   加了改日期跟随，这两行一直没跟上。⛔ 别照旧句子把调用点的 `date: date` 当成多余的实参删掉。
///
/// ## 边界
///
/// · **同名去重只折大小写与首尾空白**（`key(_:)`）：一次提交里「Tom」「tom」「Tom␣」
///   是同一次重复输入。⛔ **刻意不用 `TransactionManager.normalizeMerchant`** ——
///   那份商户归一比「同一个人的不同拼写」宽得多（`[#*]` 起头的整段、3 位以上的裸数字
///   一律删掉，变音符折叠），于是「Tom #1」「Tom #2」、「Ana」「Aná」会被折成同一个键，
///   两个**真的不同的人**只落一行，欠账总额直接砍半。⭐ 宁可桶名糊，不可金额少：
///   展示层的合并本来就归 `merchantBuckets`（IOU 页把这两行并进一个桶，那个桶里的
///   £20 是对的；去重之后的 £10 是错的）。
/// · 份额为 0（£0.05 ÷ 10 → 每份基数 0）= 没有欠款，零写入 ——
///   ⛔ 不能让 0 走到 `save` 的金额闸门上去换一个 `invalidAmount`。
/// · **留空的那几格⛔ 不再跳过**（2026-09-09 改判）：它们合成**一行**「其他人」。
///   ⛔ **不是 k 行**：k 行同名同额会互相撞上 60 秒幂等守卫，用 `allowDuplicate`
///   绕开又会在「落库失败后重试」那条路上把已写的行再写一遍。
/// · **发射顺序钉死：具名行先、合成行最后**（`shares(names:…)` 的返回序，
///   `logOwedShares` 原样发射）。于是「合成行已写入」⟹「这一趟具名行**全部处理过**」
///   （写进去了，或者撞了守卫）—— ⛔ **但那一趟并不保证 dismiss**：撞守卫的那条
///   若不是这张 sheet 自己刚写的（= 库里本来就有的第二笔真欠账），`logOwed` 会
///   `return false`，sheet 停在 contested 弹窗上、合成行却已经写下去了。
///   ⇒ 兜底（`AASplitIOUBridge.SheetMemory` + 判据 `unnamedDrift`）管的正是这一档，
///   ⛔ 别删它去迁就旧句子。
/// · 抛错时**部分已写入的行留着**（它们各自是真账）；重试靠 `save` 的 60 秒幂等守卫
///   天然免重（同名同额同币同日 → `wasDuplicate`，不再多记）。
///   ⚠️⚠️ 免重只是半个答案 —— 撞守卫的那几行**还得不被判成争议**。于是抛错那一趟
///   已经写下去的那几条的**键必须跟着错一起交回调用方**（`PartialLogFailure`）：
///   2026-09-11 之前它们随 `throw` 一起丢了，重试那一趟 `contested` 把这张 sheet
///   自己刚写的行当成「库里本来就有的第二笔真欠账」问出去，用户答一声
///   「确实要记两笔」就把它真记成两笔（整段理由在 `PartialLogFailure` 那块碑上）。
/// · ⚠️⚠️ 守卫的**另一种命中是「第二笔真欠账」**（同一桌两轮同价的酒钱、菜钱酒钱分两笔
///   且总额相同），它在 `save` 眼里与「重试」长得一模一样。⛔ 别把 `wasDuplicate` 咽掉
///   （碑在 `TransactionManager.SaveOutcome`）—— 两种命中怎么分开、分开之后谁上屏，
///   见 `contested(hitGuard:alreadyLoggedKeys:code:)` 与 `AASplitSheet.logOwed`。
/// · **这张 sheet 今天删得掉自己刚写的那一行合成行**（2026-09-10，§7-96 结清）：
///   停在 contested 弹窗上的那一趟里用户把最后一格空名字补上（k 归零）时，账本里
///   那行「其他人」就作废了 —— 屏上举一张 alert 逐字点名它（占位名 + 金额），
///   「换成这几个人」走 `TransactionManager.delete`（唯一删除入口）把它删掉再写具名行，
///   「都留着」一行不删。⛔ 这**不是**给桥开了一条自由删除权：射程只有这一次呈现里
///   它自己写下的那一行，且必须先问过用户。判据在 `unnamedDrift`。
///   ⚠️ 「这一趟一条计划都算不出来」（人数调回 1 / 每份基数为 0）**不算 k 归零**：
///   那一档**一条要落库的行都算不出来** ⇒ 没有任何东西替得上去，「换成这几个人」
///   真做的是**只删不换** ⇒ 判据给 `.planGone`，不问、不删、不写（2026-09-11 订正）。
///   ⛔ 这条理由**不能写成「屏上没有人名」**：两条空路里只有「人数调回 1」那条屏上
///   没有人名格（老路那一档 `owedSection` 的闸门是 `people >= 2`；外部递了名单时这一节不看人数）；「每份基数为 0」那条
///   people ≥ 2、整节照渲染、人名格还在、还可能填着字（£0.02 ÷ 3 人、第一格写着
///   「张三」就是一趟）—— 消失的只有那行只读合成行。
/// · SheetMemory 只记一次呈现的重试；跨呈现替换由 splitSourceID 关联和 commitUse 负责。
///   没有关联的旧账不猜配，60 秒幂等守卫仍只拦同值重写，不承担历史连带删除。
enum AASplitIOUBridge {

    /// **一条要落库的欠账**。⚠️ 带金额 —— 合成行的金额是 `k ×` 每份，
    /// 与具名行不同，光靠人名说不清「重试时该补哪一笔」。
    struct OwedShare: Equatable {
        /// 商户格里那个名字（trim 后的原样拼写；合成行是占位名）。
        let name: String
        /// 这一条的金额（正数 = 钱出去了）。
        let amount: Double
        /// 这一条是不是**留空那几格合成的**那一行。一趟里最多一条，且**恒在最后**。
        let isUnnamed: Bool

        init(name: String, amount: Double, isUnnamed: Bool = false) {
            self.name = name
            self.amount = amount
            self.isUnnamed = isUnnamed
        }
    }

    /// 一趟落库的结果。⚠️ 交出去的不只是笔数：**撞守卫的那几条必须回到调用方手里** ——
    /// 那是 `SaveOutcome.wasDuplicate` 那条碑在这条路上的形状。
    struct OwedLog {
        /// 真正新记下的笔数（撞幂等守卫的不算 —— 那笔已经在了）。
        let logged: Int
        /// 撞了 60 秒幂等守卫、这一趟没新建的那几条（要上屏点名 + 确认后只重记它们）。
        let hitGuard: [OwedShare]
        /// 这一趟**真写进去**的那几条的归一键（**带金额**，见 `loggedKey`）。
        /// ⚠️ 由桥算好交出去 —— 归一全仓只有 `key(_:)` 这一份实现，⛔ 调用方别自己再算一遍。
        let loggedKeys: Set<String>
        /// 这一趟**真写下去**的那一行合成行**本身**（nil = 这一趟没写合成行）。
        ///
        /// ⭐ 2026-09-10 补的一格：sheet 的兜底从「记住一个金额」升成「记住那一行」——
        ///    「换成这几个人」那颗按钮要把它交给 `TransactionManager.delete`，光有金额删不动。
        ///    ⚠️ **撞守卫那一趟这里恒为 nil**：那一行不是这一趟写的，交出去就等于
        ///    让 sheet 去删用户别处记的账。
        ///    ⚠️ 2026-09-11 起它是**唯一一格**：旁边原来还并着一格 `unnamedMinor`
        ///    （同一件事的**金额投影**）。⛔ 别把删它的理由读成「它没有生产读者」——
        ///    在这一批之前它恰恰是 B-2 兜底的**唯一**生产输入：sheet 把它收进自己的
        ///    `loggedUnnamedMinor`，整条判据就架在那个数上。真正的理由是**这一批**
        ///    把记忆从「一个数」升成「那一行本身」，升完之后同一件事在 `OwedLog` 上
        ///    有了两份真相 —— 而记忆只许有一份（两格能对不上，对不上时谁说了算
        ///    没有答案）。⇒ 「这一趟写没写合成行」全仓只剩这一份答案
        ///    （要金额就 `unnamedRow?.amount`）。
        let unnamedRow: Transaction?
        /// 这一趟**真写进去**的每一行的 `id`（发射序；含合成的「其他人」那一行）。
        ///
        /// ⭐ 2026-09-22 补的一格（用户拍板「改日期时问一句要不要一起改」）：表单那一侧要知道
        ///    **这张表单刚记下的是哪几行**，改日期时才问得出、改得动 —— 读者是
        ///    `AddTransactionFormView.bridgedRowIDs` / `linkedRowIDs` → `TransactionManager.followSplitSource`
        ///    （2026-10-01 裁定 316 起；原来是 `moveDate(of:to:)`）。
        /// ⚠️ **撞守卫的那几条⛔ 不在这里**（与 `unnamedRow` 同一条理由）：撞守卫时
        ///    `outcome.transaction` 是库里**本来就有**的那一行 —— 交出去，表单改日期时就会把
        ///    用户别处记的账一起挪走。⇒ 它与 `logged` 恒等长（`logged == loggedIDs.count`）。
        /// ⚠️ `SheetMemory` **不读它**（sheet 的防重记忆认的是带金额的键 + 合成行本身，⛔ 不是 id），
        ///    `absorb` 一个字没动。
        let loggedIDs: [UUID]
    }

    /// 一趟落库**中途抛错**时交回调用方的东西：抛错之前**已经写下去**的那半份战果
    /// + 真正的那个错。
    ///
    /// ⭐ 为什么它非有不可（2026-09-11 结清的一笔行为债）：`logOwedShares` 逐条走
    /// `TransactionManager.save`，而 `save` **每一条各自提交**（`saveOrRollback` 只撤
    /// 这一次没提交成的改动）—— 于是「先写成了 Tom、写 Ann 时抛错」这一趟结束时
    /// **Tom 那一行留在库里**。旧写法把整个 `OwedLog` 连同它的 `loggedKeys` 随
    /// `throw` 一起丢掉，丢掉的后果不是少一条记录：用户按「好」再按一次「用这个数」时
    /// Tom 必然撞 60 秒幂等守卫，而 `contested` 的判据是「撞守卫的那几条**是不是
    /// 这张 sheet 自己刚写的**」—— 键丢了 ⇒ 判成争议 ⇒ 屏上问「账本里已经有这几条
    /// 欠账：Tom」，用户答「确实要记两笔」就把 Tom **真的记成两笔**，那一桌的桥 Σ
    /// 超过 `rows` × base（老路即 (N−1) × base）。⇒ 键必须跟着错一起回去。
    /// ⚠️ 调用方的形状恒是「先 `absorb(partial)`、再拿 `underlying` 上屏」：屏上那句话
    ///    按**真正的那个错**分档（`LedgerIntentError` 有自己的文案），⛔ 别把裹在外面
    ///    的这一层交给文案分档那一步。
    struct PartialLogFailure: Error {
        /// 抛错**之前**那几条的战果（`logged` / `hitGuard` / `loggedKeys` / `unnamedRow`）。
        let partial: OwedLog
        /// 真正的那个错（`manager.save` 抛出来的原样那一个）。
        let underlying: Error
    }

    /// **要不要把其他人的份记成欠账** —— 「用这个数」按下去那一刻的那道门。
    ///
    /// ⭐ 抽成纯函数只为一件事：**让这条判据有机器读者**（同本仓
    /// `AddTransactionFormView.shouldRememberRule` / `relationsRevocation` 那条
    /// 「抽出来才钉得住」的先例 —— `@State` 在单测里驱动不了，判据留在
    /// `AASplitSheet.commitUse` 的 `if` 里就只能靠人眼守着）。
    /// 2026-09-12 用户改判把这道门从两条收成一条（「我垫 **且** 模块开着」→ 只剩「我垫」），
    /// 而**改判那一版一个机器读者都没有**（终验发现 `aa-gate-change-has-no-machine-reader`）：
    /// 桥这一族的端到端断言从来不读模块开关 ⇒ 改判前后逐字同样绿；
    /// 两条 UI 用例又同批被拨到「别人垫」那一档 ⇒ 结构上一次都不进这一支。
    /// ⇒ 判据今天住在这里，两个答案由 `AASplitIOUBridgeTests.bridgeGateIsOnlyThePayer` 钉。
    ///
    /// ⚠️ **入参只有一个，那就是判据的全部** —— ⛔ 别加第二个参数，尤其⛔ 别把
    ///    「借出借入」那颗开关加回来（模块关着时那几行照记，整段理由与代价在文件头
    ///    「2026-09-12」那一段）。那条测试用 `(Bool) -> Bool` 这个显式类型去**引用**它，
    ///    而 Swift 的未应用函数引用**不认默认值**（本机实测：给它加一个带默认值的第二参，
    ///    那一行当场「no member `shouldLog(payerIsMe:)`」）⇒ 加参数这件事本身编译不过。
    /// ⚠️ 它只答「要不要走桥」，⛔ 不答「这一趟写不写得出行」：行数 < 1（老路即人数 < 2）与每份基数为 0
    ///    两档由 `shares(names:…)` 回空数组、`logOwedShares` 对空数组早退。
    static func shouldLog(payerIsMe: Bool) -> Bool { payerIsMe }

    /// 占位名的**六语候选**（同一个 `L()` key 在六种界面语言下的取值，去重）。
    ///
    /// ⚠️ 它必须与「只读合成行左格」逐字同一个 key —— 屏上写着什么就落库什么。
    /// ⚠️ 候选**必须满足 `normalizeMerchant` 后非空且 ≥3 字符**：IOU 页分桶
    /// （`merchantBuckets`）对桶代表有一道 `count >= 3` 守卫，短于它的占位名
    /// 会在那一页上按拼写裂成好几行。会红的读者在 `AASplitTests`。
    static var othersNameCandidates: [String] {
        var seen = Set<String>()
        return AppLanguage.all.map { L("其他人", "Others", $0) }
            .filter { seen.insert($0).inserted }
    }

    /// **占位名按数据冻结**（⛔ 不是每次按当前界面语言取值）。
    ///
    /// 病灶：换过语言的账本会长出最多六个互不合桶的「其他人 / Others / Autres …」，
    /// IOU 页上就是同一堆钱裂成六行、六个余额。
    /// ⇒ 写库前先在**既有借贷行**里按六语候选找一次现成拼写（多种时取**最近**那一笔的），
    ///   找到就沿用；找不到才用当前界面语言那一个。
    /// ⚠️ 代价如实记（裁定 272）：占位名是一个 ≥3 字符的桶代表，会吸附「其他人 老张」
    ///   这类拼写；门 A 归档的越界由既有 `reachesBeyondBucket` 那句披露兜住。
    static func othersName(preferring appLanguage: String, manager: TransactionManager) -> String {
        manager.existingLoanMerchant(amongst: othersNameCandidates)
            ?? L("其他人", "Others", appLanguage)
    }

    /// 去重 / 记忆用的归一键：**只折首尾空白与大小写**。
    /// ⛔ 别扩宽成 `normalizeMerchant`，理由见文件头「边界」第一条。
    private static func key(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).localizedLowercase
    }

    /// 「这一条我刚写过吗」的记忆键：**人名归一键 + 最小单位金额**。
    ///
    /// ⚠️ 金额那一半是 2026-09-09 补的：合成行与具名行同名不同额时（用户手打了
    /// 占位名、或改了人数），光按人名记忆会把「一笔没写的」误判成「自己刚写的」。
    /// ⚠️ 用**最小单位整数**而不是 Double 的字面串：`3.33` 的十进制写法在浮点上
    /// 不唯一，键就会时对时错。
    static func loggedKey(_ share: OwedShare, code: String) -> String {
        key(share.name) + "\u{1F}"
            + String(Int(MoneyRounding.toMinorUnits(share.amount, code: code)))
    }

    /// **要不要为这一趟停下来问用户**。判据只有一条：撞守卫的那几条里，
    /// 不是这张 sheet 自己刚写进去的那些。
    /// · 落库失败后重试（碑在文件头「边界」段）→ 撞的全是自己刚写的 → 空 → ⛔ 不问；
    ///   ⚠️ 这一条**带前提**：抛错那一趟已经写下去的那几条的键真的进了
    ///   `alreadyLoggedKeys`（桥用 `PartialLogFailure` 交回、sheet 在 catch 里 `absorb`）。
    ///   键丢了这里就反过来说话 —— 把 sheet 自己刚写的行判成争议。
    /// · 库里本来就有的同名同额欠账（第二笔真欠账）→ 不在名单里 → 问。
    static func contested(hitGuard: [OwedShare],
                          alreadyLoggedKeys: Set<String>,
                          code: String) -> [OwedShare] {
        hitGuard.filter { !alreadyLoggedKeys.contains(loggedKey($0, code: code)) }
    }

    /// 「一次呈现里那行**已经写下去**的合成行，跟这一趟的计划对不对得上」的四种答案。
    ///
    /// 为什么需要它（2026-09-10）：这张 sheet 一次呈现里可以**真写下去**一行合成行
    /// 却仍然停在原地 —— 某条具名行撞上库里本来就有的第二笔真欠账时 `logOwed`
    /// `return false`，sheet 停在 contested 弹窗上而合成行已经落库。用户于是回表上继续改，
    /// 而改法有三种，**屏上要问的不是同一个问题**：
    /// · 改人数 ⇒ 这一趟仍算得出一行合成行、金额不同（`.amountChanged`）——
    ///   问「这一桌到底要不要出现第二行『其他人』」；
    /// · 把最后一格空名字补上（k 归零、具名行还在）⇒ 这一趟**一行合成行都没有**
    ///   （`.replacedByNames`）—— 问「账本里那行『其他人』已经作废了，换成这几个人吗」；
    /// · 整桌缩到**一条计划都不剩**（`.planGone`）—— 什么都不问，理由见那一格。
    /// ⛔ 别把这几支并成一句话：`.replacedByNames` 那支上「确实要记两笔」会拿到一份
    ///    **空名单**（这一趟没有合成行可重记）—— 屏上说了会做，实际什么都不做。
    enum UnnamedDrift: Equatable {
        /// 没写过合成行，或写过、这一趟算出来的还是同一笔 ⇒ 照常写下去，⛔ 别拦用户。
        ///
        /// ⚠️ **刻意不叫 `none`**（2026-09-11 订正）：本仓已经为这件事立过一条裁定
        ///    （`TransactionManager.RuleConflict` 那块碑）—— 这种值一旦被谁装进
        ///    `Optional`，`Optional.none` 与它在 `if case` 里长得一模一样。
        ///    今天它没进过 Optional，但下一个把它塞进 `@State` 的人会踩。
        case unchanged
        /// 写过，这一趟仍有合成行、**金额不同**。带回这一趟那一条（弹窗要点名 + 重记它）。
        case amountChanged(OwedShare)
        /// 写过，这一趟**有具名行、没有合成行**：留空的那几份被具名了（k 归零）。
        case replacedByNames
        /// 写过，而这一趟的计划**整个是空的** —— 一条要落库的行都算不出来。
        ///
        /// ⭐ 2026-09-11 从上面那一支里拆出来的：拆之前空计划也落 `.replacedByNames`，
        ///    屏上于是举起一张说「现在名字补上了，要把那一行换成这几个人吗」的 alert，
        ///    而这一趟**一条要落库的行都算不出来**（四条空路见 `unnamedDrift` 函数体里
        ///    那段）⇒ 没有任何东西替得上去，那颗按钮真做的是**只删不换**。
        /// ⚠️ **它不是「k 归零」**：k 归零是「那几份改由具名行承担」，空计划是
        ///    「这一趟谁的份都不记」。
        /// ⛔ 理由**不能写成「屏上一个人名格都没有」**（2026-09-11 订正的订正）：
        ///    那句话只在「人数拨回 1」那条路上成立（老路那一档 `owedSection` 的闸门是 `people >= 2`；外部递了名单时这一节不看人数）。
        ///    「每份基数为 0」那条路上 people ≥ 2、整节照渲染、人名格还在、还可能
        ///    填着字 —— £0.02 ÷ 3 人、第一格写着「张三」，`base = floor(2/3) = 0`
        ///    ⇒ 计划为空，而屏上两个人名格一个没少。
        case planGone
    }

    /// 上面那张表的判据（纯函数，零写入、零 fetch）。
    ///
    /// - Parameter written: 这一次呈现里已写下去的那一行合成行的**最小单位**金额；
    ///   nil = 没写过 ⇒ 恒 `.unchanged`。
    /// - Parameter planned: 这一趟的计划（`shares(names:…)` 的返回序）。
    ///   **空数组 ⇒ `.planGone`**（⛔ 不是 `.replacedByNames`，理由在函数体那段）。
    /// ⚠️ 比较在**最小单位整数**上做，⛔ 不在 Double 上比：`3.33` 的十进制写法在浮点上
    ///   不唯一，按 Double 比会时对时错（同 `loggedKey` 那条碑）。
    static func unnamedDrift(written: Double?,
                             planned: [OwedShare],
                             code: String) -> UnnamedDrift {
        guard let written else { return .unchanged }
        // ⚠️⚠️ **空计划必须先单列**（2026-09-11 订正）：`shares(names:…)` 有四条路返回
        //    空数组（行数 < 1 —— 老路即人数 < 2、总额非有限或 ≤ 0、总额的最小单位数 ≤ 0、每份基数为 0），
        //    而 `first(where:)` 对空数组给的同样是 nil —— 拆之前这几档一律落进
        //    `.replacedByNames`，于是屏上举起那张「名字补上了，要把那一行换成这几个人吗」，
        //    可这一趟**一条要落库的行都算不出来**：「这几个人」没有一个记得下去，
        //    那颗按钮真做的是**只删不换**（空计划在 `logOwedShares` 第一道 guard 上早退）。
        //    ⛔ 别把理由写成「屏上没有人名」—— 只有老路「人数 < 2」那条路屏上没有人名格（外部递了名单时名字格一直在），
        //    「每份基数为 0」那条 people ≥ 2、人名格还在、还可能填着字。
        guard !planned.isEmpty else { return .planGone }
        guard let again = planned.first(where: \.isUnnamed) else { return .replacedByNames }
        return MoneyRounding.toMinorUnits(again.amount, code: code) == written
            ? .unchanged
            : .amountChanged(again)
    }

    /// ⭐ **屏上那几格人名 → 这一趟要落库的条目**（纯函数，零写入、零 fetch；老路是 N−1 格）。
    ///
    /// 算术（全部在**最小货币单位**上做，理由同 `AASplit` 文件头）：
    /// · `base = floor(总额最小单位 / N)` —— 与 `AASplit.othersShare` **同一份 base**；
    /// · `named` = 去重后非空、且归一键 ≠ 占位名归一键的那些人名，各一行 `base`；
    /// · `k = max(0, rows − |named|)`（老路 `rows = N−1`）—— 重复打的同一个名字只算一个人、用户**手打**的
    ///   「其他人」不单独落行（它的份已经在 k 里），多出来的份全归合成行；
    /// · 合成行（k ≥ 1 时）= `fromMinorUnits(k × base)`，**排在最后**。
    ///
    /// ⇒ 不变量（2026-09-21 起**按 `rows` 陈述**）：这一趟的金额之和 ≡ `rows` × base
    ///   （逐个最小单位），因为 `|named| × base + k × base = (rows − k) × base + k × base`。
    ///   · 老路 / 名单里有我（那一行不落库）/ 我不在名单里但算一份：`rows == N − 1` ——
    ///     旧碑那句「Σ ≡ (N−1) × base」逐字就是这一档，⛔ 没有被推翻；
    ///   · 我只垫钱、不算一份：`rows == N` —— 我不在这 N 个人里，N 份全是欠账。
    ///   ⛔ `named.count > rows` 结构上不许发生：名单与行数都由 `AASplitPrefill.plannedNames` /
    ///     `plannedRowCount` 同一份判据算出来。万一发生，`guard k > 0` 那一支会把多出来的
    ///     名字原样落库 —— 那正是「粘完名单再拨人数会静默多记钱」那一族。
    /// ⚠️ 「加上表单那份 ≡ 总额」是**带前提**的（用户真把表单那笔存下去时），
    ///   ⛔ 别写成这个函数的不变量。
    ///
    /// - Parameters:
    ///   - rows: 这一趟**一共落几行欠账**（具名 + 合成）。⛔ **刻意不给默认值**：这一格的
    ///     全部价值就是逼调用方说清这一趟有几个欠我钱的人 —— 漏掉的调用点当场编译红，
    ///     而不是静默走旧口径。今天的 `k = (N−1) − |named|` 把「行数 = N−1」写死在公式里，
    ///     「我只垫钱、不算一份」那一档满格时 k 看似为 0，但名单里只要有一个重名（去重后
    ///     `|named| = N−1`）就 k = 0 ⇒ 只落 N−1 行、Σ 少一份，而且**没有「其他人」那一行把它显出来**。
    ///   - othersName: 占位名（走 `othersName(preferring:manager:)` 冻结过的那个）。
    static func shares(names: [String],
                       total: Double,
                       people n: Int,
                       rows: Int,
                       code: String,
                       othersName: String) -> [OwedShare] {
        // ⚠️ 闸门从 `n >= 2` 换成 `n >= 1 && rows >= 1`：老路 `rows == n − 1`，两者逐字等价；
        //   「我只垫钱、不算一份」那一档 n = 1（名单里只有一个人）是合法的一行欠账。
        guard n >= 1, rows >= 1, total.isFinite, total > 0 else { return [] }
        let totalMinor = MoneyRounding.toMinorUnits(total, code: code)
        guard totalMinor > 0 else { return [] }
        let base = (totalMinor / Double(n)).rounded(.down)
        // 份额为 0 这条路返回空数组 ⇒ `hitGuard` 恒空 —— 于是「一行都没写」结构上
        // 弹不出那句「这几笔欠账已经记过了」（屏幕不许说假话）。
        guard base > 0 else { return [] }

        let placeholderKey = key(othersName)
        let each = MoneyRounding.fromMinorUnits(base, code: code)
        var seen = Set<String>()
        var named: [OwedShare] = []
        for raw in names {
            let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            let normalized = key(name)
            // 用户手打的名字归一后 == 占位名 ⇒ 并入合成行（份数已经在 k 里）。
            guard normalized != placeholderKey else { continue }
            guard seen.insert(normalized).inserted else { continue }
            named.append(OwedShare(name: name, amount: each))
        }
        let k = max(0, rows - named.count)
        guard k > 0 else { return named }
        return named + [OwedShare(name: othersName,
                                  amount: MoneyRounding.fromMinorUnits(Double(k) * base, code: code),
                                  isUnnamed: true)]
    }

    /// 逐条落库。**入参就是 `shares(names:…)` 排好的那一串**（具名行先、合成行最后）。
    ///
    /// ⛔ **刻意没有 `@discardableResult`**：正是那颗属性让「咽掉返回值」连一条编译警告
    /// 都不产生（本仓 2026-08-31 实栽的那次）。
    ///
    /// ⚠️⚠️ **中途抛错时抛的恒是 `PartialLogFailure`**（⛔ 不是 `save` 那个裸错）：
    /// 抛错之前已经落库的那几条**留在库里**，它们的键必须跟着错回到调用方 ——
    /// 调用方的形状恒是「先 `absorb(partial)`、再拿 `underlying` 上屏」，整段理由
    /// 在 `PartialLogFailure` 那块碑上。
    ///
    /// - Parameter date: 每一行欠账落的日期 = **这一笔的日期**（裁定 308；生产里唯一的调用点是
    ///   `AASplitSheet.logOwed`，递的是 sheet 那一格必填的 `date`）。
    ///   ⚠️ **必填、无默认值**（2026-10-01，PROJECT.md §7-118 ①）：改前这里挂着 `= Date()`，
    ///   于是调用点漏传、或有人照旧碑把 `date: date` 当多余实参删掉，照样编得过 —— 欠账就静默退回
    ///   「按按钮那一天」，正是 `f12ef6b` ⑨ 修掉的那个缺陷。去掉默认值之后漏传当场编译红（同 sheet 的 init、
    ///   同 `shares(names:…)` 的 `rows:` 那两条先例）；测试调用也必须显式给日期，固定或相对日期取决于各自要验证的行为。
    /// - Parameter allowDuplicate: 用户答过「确实要记两笔」才为 true。
    ///   ⛔ 别为了省事写成无条件 true —— 那会把「落库失败后重试」这条路上的免重能力拆掉。
    static func logOwedShares(_ shares: [OwedShare],
                              code: String,
                              date: Date,
                              allowDuplicate: Bool = false,
                              splitSource: UUID?,
                              manager: TransactionManager) throws -> OwedLog {
        guard !shares.isEmpty else {
            return OwedLog(logged: 0, hitGuard: [], loggedKeys: [], unnamedRow: nil, loggedIDs: [])
        }
        let category = ModuleRegistry.seededCategoryNames(.iouLedger, in: manager).first
        var logged = 0
        var hitGuard: [OwedShare] = []
        var loggedKeys = Set<String>()
        var unnamedRow: Transaction?
        var loggedIDs: [UUID] = []
        for share in shares {
            // 0 元的条目⛔ 不许走到 `save` 的金额闸门上去换一个 `invalidAmount`
            //（`shares(names:…)` 结构上不产生它；这一句挡的是别处手拼的入参）。
            guard share.amount > 0 else { continue }
            let outcome: TransactionManager.SaveOutcome
            do {
                outcome = try manager.save(amount: share.amount,
                                           currency: code,
                                           merchant: share.name,
                                           date: date,
                                           // ⚠️ 实参序照 `save` 的声明序：category 在
                                           // allowDuplicate 前面。
                                           category: category,
                                           allowDuplicate: allowDuplicate,
                                           entryKind: LedgerEntryKind.loanOut.rawValue,
                                           splitSourceID: splitSource)
            } catch {
                // ⛔ **不许裸抛**：裸抛把这一趟已经落库的那几条的键一起丢掉，而那几行
                //    留在库里（各条 `save` 各自提交）—— 重试那一趟它们会被 `contested`
                //    判成争议。整段理由在 `PartialLogFailure` 那块碑上。
                throw PartialLogFailure(
                    partial: OwedLog(logged: logged, hitGuard: hitGuard,
                                     loggedKeys: loggedKeys, unnamedRow: unnamedRow,
                                     loggedIDs: loggedIDs),
                    underlying: error)
            }
            if outcome.wasDuplicate {
                hitGuard.append(share)
            } else {
                logged += 1
                loggedKeys.insert(loggedKey(share, code: code))
                // ⚠️ 与 `unnamedRow` 同住**没撞守卫**这一支（理由见 `OwedLog.loggedIDs`）。
                loggedIDs.append(outcome.transaction.id)
                if share.isUnnamed {
                    // ⚠️ 只住在**没撞守卫**这一支里：撞守卫时 `outcome.transaction` 是
                    //    库里本来就有的那一行，交出去 sheet 会去删用户别处记的账。
                    unnamedRow = outcome.transaction
                }
            }
        }
        return OwedLog(logged: logged, hitGuard: hitGuard, loggedKeys: loggedKeys,
                       unnamedRow: unnamedRow, loggedIDs: loggedIDs)
    }

    /// ⭐ **这张 sheet 一次呈现里攒下的三格记忆**（值类型；判据与迁移全在这里）。
    ///
    /// 为什么收成一格（2026-09-11）：三格各自躺在 `@State` 上的时候，「按下某颗按钮
    /// 之后记忆该变成什么」写在按钮闭包里 —— 那几行**一条测试都够不着**（SwiftUI 的
    /// 视图状态不进单测），而其中每一行都能把一条兜底静默关掉：
    /// · 合并时把 `unnamedRow` 无条件赋值（nil 也写）⇒ 撞守卫那一趟清空记忆 ⇒ §7-96 原样复发；
    /// · 「都留着」清掉整格记忆 ⇒ 连 `.amountChanged` 那一支一起关掉；
    /// · 「换成这几个人」漏掉移键 ⇒ 一把指向已删行的键留在集合里，下一条**真**欠账
    ///   撞守卫时会被 `contested` 误判成「自己刚写的」而不问用户。
    /// ⇒ 收进值类型之后这三件事是纯函数，`AASplitTests` 逐条钉得到。
    ///
    /// SheetMemory 只活一趟；跨呈现替换由持久关联负责，旧的无关联账仍不猜配。
    /// ⚠️ 它装着一个 SwiftData 引用类型（`Transaction`）：值类型里放引用没问题 ——
    ///    复制的是那一行的**指针**，两份记忆指着账本里同一行。
    struct SheetMemory {
        /// 这张 sheet **自己刚写进去**的那几条的归一键（**带金额**，见 `loggedKey`）。
        /// 唯一用途：让「落库失败后重试」那条路上撞守卫的行 ⛔ 不去打扰用户。
        /// ⚠️ 「自己刚写进去」**含抛错那一趟已经写下去的那几条** —— 那正是这句话里
        ///    「失败」二字指的东西（`logOwed` 的 catch 先 `absorb(partial)` 再上屏，
        ///    碑在 `AASplitIOUBridge.PartialLogFailure`）。
        private(set) var loggedKeys: Set<String> = []
        /// 这一次呈现里**已经写下去**的那一行合成行本身（nil = 还没写过）。
        private(set) var unnamedRow: Transaction?
        /// 用户在「那一行已经记过了」那张 alert 上按过「都留着」。
        ///
        /// ⭐ 它**只关掉 `.replacedByNames` 那一支的问话**（2026-09-11 订正）：
        ///    上一版（2026-09-10 落地的那一版）那颗按钮是把 `unnamedRow`
        ///    清成 nil 来放行的，而那一格是
        ///    `.amountChanged` 判据的**唯一**输入 —— 清掉之后同一次呈现里再改人数，
        ///    「同名不同额静默多写一行合成行」那条老兜底也跟着关了。
        private(set) var keepBothAnswered = false

        init() {}

        /// 那一行（nil = 记忆里没有它 / 它正被标记删除）。
        ///
        /// ⚠️⚠️ **`isDeleted` 买到的比旧碑上写的少**（2026-09-11 本机实测，探针跑了
        ///    内存库与磁盘库两种）：`context.delete(row)` 之后它确实是 true，但一次
        ///    **成功的 `save()` 之后它又回到 false**（那一行从库里没了、`modelContext`
        ///    变 nil，而字段还读得出快照值）。而 `TransactionManager.delete` 是
        ///    delete + save 一口气做完的 ⇒ 「换成这几个人」删完之后这个 guard **不会**
        ///    为真。⇒ ⛔ 别把它当成「这一行还在不在库里」的判据。
        /// ⭐ 真正把兜底解除的是**换上的那份记忆**（`replacingUnnamed` 交回来的 `next`
        ///    把 `unnamedRow` 清成 nil）；这个 guard 只挡「标记了删除、save 还没成功」
        ///    那一瞬（rollback 之后它又变回 false，兜底跟着回来 —— 正合口径）。
        ///    会红的读者在 `AASplitTests`（那一条把实测到的 `isDeleted == false` 钉住了）。
        var liveUnnamedRow: Transaction? {
            guard let row = unnamedRow, !row.isDeleted else { return nil }
            return row
        }

        /// `.replacedByNames` 那一支要不要**停下来问一句**。
        /// 答过「都留着」之后 ⇒ 放行（⛔ 别每按一次「用这个数」都把同一张弹窗再举一次，
        /// 那样用户出不去这张 sheet）。
        var shouldAskBeforeReplacing: Bool { !keepBothAnswered }

        /// 那一行的**最小单位**金额 —— `unnamedDrift` 的 `written:` 实参。
        /// ⚠️ 读的是**库里那一行自己的金额**，⛔ 不是拿这一趟的计划重算一遍：
        ///    判据要问的正是「已经躺在账本里的那个数」。
        func writtenUnnamedMinor(code: String) -> Double? {
            liveUnnamedRow.map { MoneyRounding.toMinorUnits($0.amount, code: code) }
        }

        /// 一趟落库的结果并进记忆。
        ///
        /// ⚠️ 入参也可能是**抛错那一趟的半份战果**（`PartialLogFailure.partial`）：
        ///    抛错之前落库的那几行是真账，它们的键照收 —— 不收就等于让重试那一趟
        ///    去问用户「你自己刚写的这几条要不要再记一遍」。
        /// ⚠️⚠️ `unnamedRow` **只在这一趟真写了合成行时覆盖 —— nil ⛔ 不清空**：
        ///    后面那趟没写合成行（撞了守卫、或者 k 归零）不代表前面那一行没写过，
        ///    清掉它就等于把兜底关掉，而那正是 §7-96 那笔债的形状。
        mutating func absorb(_ log: OwedLog) {
            loggedKeys.formUnion(log.loggedKeys)
            if let row = log.unnamedRow { unnamedRow = row }
        }

        /// 「都留着」那颗按钮**对记忆做的全部事情**：只记下「问过了」。
        /// ⛔ 不清 `unnamedRow`（理由逐字在 `keepBothAnswered` 那块碑上）。
        mutating func keepBoth() { keepBothAnswered = true }

        /// 「换成这几个人」那颗按钮的**前半步**：交出要删的那一行，外加**删成功之后**
        /// 该换上的那份记忆。nil = 记忆里没有那一行（没写过 / 已经换掉过）⇒ 那颗按钮无事可做。
        ///
        /// ⚠️ **刻意不是 `mutating`**：删除会抛错，而抛错那一趟记忆必须**原封不动**
        ///    （`saveOrRollback` 回滚之后那一行还在库里，兜底还要再举一次那张 alert）。
        ///    ⇒ 调用方的形状恒是「拿到 → 删 → 删成功了才 `memory = next`」。
        /// ⚠️ 归一键在**删之前**算：删掉之后那一行已经不在库里了 —— 本机实测它的字段
        ///    还读得出快照值，但那是偶然不是契约，⛔ 别把键算在一行已经没了的账上。
        ///    归一全仓只有 `loggedKey` 这一份，⛔ 别自己拼串。
        /// ⭐ 移键这一步有真后果：键留着的话，同一次呈现里再算出一条同名同额的
        ///    **真**欠账时，`contested` 会把它误判成「自己刚写的」而不问用户。
        func replacingUnnamed(code: String) -> (row: Transaction, next: SheetMemory)? {
            guard let row = liveUnnamedRow else { return nil }
            let staleKey = loggedKey(OwedShare(name: row.merchant,
                                               amount: row.amount,
                                               isUnnamed: true),
                                     code: code)
            var next = self
            next.loggedKeys.remove(staleKey)
            next.unnamedRow = nil
            return (row, next)
        }
    }
}

// MARK: - 1.6 外部预填（纯函数，零 SwiftUI —— 2026-09-21 用户拍板）

/// **外部递进来一份名单时，这张 sheet 该怎么摆、怎么算、什么时候放行。**
///
/// 场景：用户在「记账助手」里说「我垫了 110 镑，AA」，助手问「这笔分给谁？」，
/// 用户粘进一份名单（`LedgerSentenceRules.splitNames` 切出来的 K 个名字）——
/// 名单跟着草稿交接进记账表单，表单开这张 sheet 时把它递进来。
///
/// ⭐ 抽成纯函数只为一件事：**让这几条判据有机器读者**（同 `AASplitIOUBridge.shouldLog(payerIsMe:)`
/// 那块碑 —— @State 在单测里驱动不了）。这一批新增的三条不变式全钉在这里：
///   ① 一个名字都不会消失（`plannedNames.count ≤ plannedRowCount`，差额进可见的「其他人」）；
///   ② 归属没裁定 ⇒ **结构上**没有计划（`plannedRowCount(.undecided) == 0`）；
///   ③ 屏上开着的格数恒 ≤ `owedNames` 的槽数（越界就是真机崩）。
///
/// ⭐⭐ **用户的三条口径（⛔ 不许改判）**：
///   · 粘进来的名单**默认含我在内**：K 个名字 ⇒ `people = K`；
///   · ⛔ 代码里**不许有「名单长度 + 1」的默认** —— 用户原话「不用在代码里默认多加一个『我』」；
///   · 名单里**没有我**的两档必须都表达得了（我算一份 / 我只垫钱不算一份）。
enum AASplitPrefill {

    /// 「我」与这份名单的关系。
    ///
    /// ⛔⛔ **不是 `Int?`**：`Int?` 只说得了「点了第几行 / 还没点」，名单里**没有我**的两档
    /// 无处落脚 ⇒ 放行闸若判「点过某一行」，那两档结构上永远到不了「用这个数」
    /// （用户亲手点出的那个卡死）。闸判的是**归属已裁定**（`isSettled`）。
    enum MeAttribution: Equatable {
        /// 老路：用户手拨人数、手填名字，「我」隐含在第 N 个。⭐ 恒 settled ——
        /// 老路那一档在闸上零变化（外部没递名单时屏上一个像素都不该多）。
        case notSeeded
        /// 外部给了 K 个名字，用户还没说哪个是他 / 他在不在名单里。
        /// ⛔ **起手恒是这一档**：App 不许替用户猜谁是他自己。猜错 = 给某个队友凭空记一笔债，
        /// 而屏幕上看着一切正常（用户 2026-09-20 明令，⛔ 下一轮别「优化」成默认选最后一个）。
        case undecided
        /// 名单含我：第 i 行是我（那一行不落库 ——「我不欠我自己」靠 `plannedNames` 把它摘掉）。
        case row(Int)
        /// 我不在名单里，但算我一份（我也打了，只是没写进名单）。
        /// ⚠️ **全仓唯一一处 `+1`**（`people = K + 1`），输入是用户在屏上**亲手选的这一档**，
        /// ⛔ 不是从名单长度推出来的默认。
        case notInListSharing
        /// 我不在名单里，也不算一份（只垫钱的组织者）：K 个人各一份、全是欠账，我只剩零头。
        case notInListAbstain
    }

    /// 屏上那排人名格一共几格 —— ⚠️ 与 sheet 里 `owedNames` 的长度**同源**
    /// （`AASplit.maxPeople - 1` = 49）。⛔ 别各写一个字面量：两边漂开就是越界崩。
    static let slots = AASplit.maxPeople - 1

    /// 名单长度上限 = **49**（= `slots`），⛔ 不是 50。
    /// 理由是「我不在名单里但算一份」那一档：K = 50 会让人数顶到 51 —— 越 Stepper 的 1…50
    /// 值域，而 `prefix` 不报错、只静默少给一个名字 ⇒ 一个有名有姓的真人被并进「其他人」。
    /// ⭐ 三档共用这一个上限，否则「粘 50 个名字」会让那一档无从解释地消失。
    /// 切段器那一侧的常数必须等于它（跨模块等式测试在 financeTests）。
    static let maxSeedNames = slots

    /// 外部递进来的名单 → 这张 sheet 的起手状态。
    ///
    /// ⛔ 返回里**没有「我是哪一个」**；⛔ 一处 `+1` 都没有（`people` 逐字就是 K）。
    /// ⚠️ 只 trim + 去空、⛔ **不去重** —— 去重会改 K ⇒ 改每份金额，那是一次用户看不见的
    ///   算术改动；重名由桥那行可见的「其他人」接住。
    /// ⚠️ 下限是 **1 个名字**：「这笔分给谁」答一个名字（我 + 他两个人的 AA）是合法答案，
    ///   走「我不在名单里但算我一份」那一档就是 people = 2、落 1 行。
    /// ⚠️ 名单不合格（空 / 超上限）⇒ 整份作废、退回老路（`.notSeeded`），⛔ 不截断。
    static func seed(names: [String], fallbackPeople: Int?)
        -> (people: Int, fields: [String], nameCount: Int, attribution: MeAttribution) {
        let blank = Array(repeating: "", count: slots)
        let cleaned = names
            .map { (s: String) -> String in s.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard cleaned.count >= 1, cleaned.count <= maxSeedNames else {
            // 起手 2 个人：AA 的最小有意义人数（同 sheet 的 init 那块碑）。
            return (min(max(fallbackPeople ?? 2, 1), AASplit.maxPeople), blank, 0, .notSeeded)
        }
        var fields = blank
        for (i, name) in cleaned.enumerated() { fields[i] = name }
        return (cleaned.count, fields, cleaned.count, .undecided)
    }

    /// 屏上开着几格人名。
    /// · 老路 / 我不在名单里但算一份：`people - 1`（我不占格）；
    /// · 未裁定 / 名单含我 / 我只垫钱：`people` 本身（名单里的每个人都占一格，
    ///   「名单含我」那一档其中一格是我）。
    /// ⚠️ 恒夹到 `slots` 以内 —— 越界就是 `$owedNames[index]` 真机崩。
    static func visibleRowCount(people: Int, attribution: MeAttribution, slots: Int) -> Int {
        let raw: Int
        switch attribution {
        case .notSeeded, .notInListSharing: raw = people - 1
        case .undecided, .row, .notInListAbstain: raw = people
        }
        return max(0, min(raw, slots))
    }

    /// 这一趟一共落几行欠账（具名 + 合成）—— 喂给 `AASplitIOUBridge.shares` 的 `rows`。
    /// ⚠️ 未裁定 ⇒ **0**：没说哪个是我之前，结构上没有计划（⛔ 不靠按钮灰着）。
    static func plannedRowCount(people: Int, attribution: MeAttribution) -> Int {
        switch attribution {
        case .undecided: return 0
        case .notInListAbstain: return max(0, people)
        case .notSeeded, .row, .notInListSharing: return max(0, people - 1)
        }
    }

    /// 这一趟进计划的那几个名字（屏上开着的格子，摘掉「我」那一格）。
    /// ⭐ 老路那一档逐字等于旧写法 `Array(owedNames.prefix(max(0, people - 1)))`。
    static func plannedNames(fields: [String], people: Int,
                             attribution: MeAttribution, slots: Int) -> [String] {
        let shown = Array(fields.prefix(visibleRowCount(people: people,
                                                        attribution: attribution, slots: slots)))
        switch attribution {
        case .undecided: return []
        case .notSeeded, .notInListSharing, .notInListAbstain: return shown
        case .row(let i):
            guard shown.indices.contains(i) else { return [] }
            var out = shown
            out.remove(at: i)
            return out
        }
    }

    /// 选了某一档之后人数该是几。nil ⇒ 这一档在这份名单下不成立（顶破 `AASplit.maxPeople`），
    /// 调用方**什么都不做**，⛔ 不静默把人数夹到上限（夹一下就有一个真人被并进「其他人」）。
    static func peopleValue(nameCount k: Int, attribution: MeAttribution) -> Int? {
        guard k >= 1, k <= maxSeedNames else { return nil }
        switch attribution {
        case .notSeeded, .undecided: return nil
        // ⚠️ 唯一一处 +1 —— 输入是用户亲手选的这一档（见 `MeAttribution.notInListSharing`）。
        case .notInListSharing: return k + 1 <= AASplit.maxPeople ? k + 1 : nil
        case .row, .notInListAbstain: return k
        }
    }

    /// 人数被拨小之后 `.row(i)` 越界 ⇒ 一律回 `.undecided`（闸重新关上）。
    /// ⛔ 不静默夹到最后一行、⛔ 也不静默退回「我不在名单里」：两种静默都会让屏上那几行
    /// 与落库那几行对不上。⚠️ 刻意只做**派生**不做写回 —— 拨回去原样回来，同 `owedNames`
    /// 被调小之后字仍留在数组里那条既有行为。
    static func normalized(_ attribution: MeAttribution, people: Int, slots: Int) -> MeAttribution {
        guard case .row(let i) = attribution else { return attribution }
        let rows = visibleRowCount(people: people, attribution: attribution, slots: slots)
        return (0..<rows).contains(i) ? attribution : .undecided
    }

    /// 归属已裁定吗。⚠️ 只有 `.undecided` 是 false —— `.notSeeded`（老路）恒 true。
    static func isSettled(_ attribution: MeAttribution) -> Bool {
        if case .undecided = attribution { return false }
        return true
    }

    /// 这张 sheet **起手**是不是满屏（`.large`）。判据只认 `seed` 给出的那一档，⛔ 别另判 `initialNames`
    /// （名单不合格时 `seed` 已经整份退回老路，这里跟着它走）。
    /// · 老路（`.notSeeded`）⇒ false，起手半屏（`.medium`）—— 与改前不带 `selection:` 时系统给的起手档
    ///   是同一档，老路一个像素不变（用户口径「手点 AA 那条老路不许变」）。
    /// · 带名单（起手恒是 `.undecided`）⇒ true。⭐ 病灶（2026-09-30 合并后第一次运行时实拍，
    ///   iPhone 18 Pro 402pt / iPhone 18 Pro Max 440pt、iOS 27.0 模拟器、默认字号、浅 / 深两档都是）：
    ///   半屏起手时屏上只有总额 / 几个人 / 谁垫的钱 /「我的那份」，必须先点的那一格
    ///   （每行「这是我」+ 两行「我不在名单里…」，在第四节）整节在折线以下，右上「用这个数」灰着、
    ///   屏上看不出为什么 —— 而草稿卡底那句（裁定 304）正是让用户来这里「核对名单」。
    ///   改后同一套探针实拍（2026-10-01，iOS 27.0 模拟器、默认字号、浅色）：带名单起手 Sheet Grabber 是
    ///   「Expanded」；iPhone 18 Pro（402pt）三颗「这是我」与「但算我一份」第一屏就在、「也不算一份」只露上沿，
    ///   iPhone 18 Pro Max（440pt）五个选项全在第一屏；往下拖回「Half screen」照样拖得动。
    /// ⚠️ 老路「半屏起手」指的是总额已经有数的那一档（表单里先打了金额再点 AA）：iPhone 18 Pro 上改前改后
    ///   都是「Half screen」，AX 树逐行相同。总额空着时 `onAppear` 让总额格聚焦、键盘把 sheet 顶成满屏 ——
    ///   这一档改前改后同样如此（系统行为，⛔ 不是这支判据给的）。
    /// ⛔ 别改成 onAppear 滚到名单：会把总额和「我的那份」滚出视口，Form 外还得多包一层 ScrollViewReader。
    /// ⛔ 也别为此把未裁定时的「我的那份」改印占位：按 people = K 预览是用户口径「名单默认含我」，
    ///   写回已由 `canCommit` 闸住（`showsResultValue` 的碑）。
    static func opensFullHeight(_ attribution: MeAttribution) -> Bool {
        attribution != .notSeeded
    }

    /// 结果行有没有数可印。
    /// · 「我只垫钱、不算一份」那一档：判据是「**总额读得出来**」—— 我的那份就是零头，
    ///   除得尽时恒为 0；照旧用 `canUse` 会在总额明明填着的屏幕上印占位「—」（读起来是「算不出」，宪章⑨）。
    /// · **其余每一档（含老路）逐字照旧用 `canUse`**。⚠️ 2026-09-21 审查修复：第一版把判据整个换成
    ///   「总额读得出来」，于是老路「别人垫 + 就我一个」从占位变成印 £0.00 ——
    ///   用户定的是「手点 AA 那条老路一个像素不许变」，那个口径不由实施者拿宪章⑨ 去翻。
    ///   （占位分叉时是「先填总额」，主干 2026-09-28 改成组件默认的「—」，碑在 `resultRow`；2026-09-30 合并时改口。）
    static func showsResultValue(total: Double, canUse: Bool, attribution: MeAttribution) -> Bool {
        if case .notInListAbstain = attribution { return total.isFinite && total > 0 }
        return canUse
    }

    /// 选了某一档之后人数该是几 —— **只改「我和名单的关系」，不增删屏上的名字格**。
    ///
    /// ⚠️ 2026-09-21 审查修复：第一版直接取 `peopleValue`（K / K + 1），于是用户先把人数拨大、
    ///   在名单外的格子里手填了人，再点「这是我」，人数被顶回 K，那几个手填的人从屏上与计划里消失。
    /// ⇒ 从**此刻屏上的格数**推：只往上保留手拨出来的格子（拨小的照旧回到名单长度）；
    ///   唯一的 `+1` 仍只来自「算我一份」这一档（`offset`），⛔ 不从名单长度推默认。
    /// nil ⇒ 这一档不成立（名单不合格，或顶破 `AASplit.maxPeople`），调用方什么都不做、⛔ 不夹。
    static func peopleAfterPick(people: Int, from current: MeAttribution,
                                to choice: MeAttribution, nameCount k: Int) -> Int? {
        guard peopleValue(nameCount: k, attribution: choice) != nil else { return nil }
        func offset(_ a: MeAttribution) -> Int { a == .notInListSharing ? 1 : 0 }
        let rowsNow = people - offset(current)
        let n = max(k, rowsNow) + offset(choice)
        return n <= AASplit.maxPeople ? n : nil
    }
}

