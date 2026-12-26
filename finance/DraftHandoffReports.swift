//
//  DraftHandoffReports.swift
//  finance
//
//  「去确认」的**回程** —— 记账助手把草稿交给确认表单之后，表单按同一个交接 token
//  报回自己的结局：存下了哪一行 / 里面的 AA 计算器记没记欠账 / 这张表单还在不在。
//
//  ## ⭐⭐ 为什么要有它（2026-09-21，PROJECT.md §7-103 ⑥⑦ + 终态误判面）
//
//  回执和终态要回答的问题只有一个：「**这一次**交接出去的那张表单干了什么」。
//  改动前助手页答不出来，于是拿账本的**最新一行**去猜，外加四条形状判据
//  （交接之后 / TTL 之内 / 不是自动记账的卡名 / 草稿不是借贷档时跳过借贷行）。
//  账本这条流是**所有写入方共用的**：这张表单、表单里的 AA 桥、别的表单、
//  后台 intent、钱包自动化 —— 任何按形状猜的判据都会被别的写入方骗过，
//  每补一条只是把洞挪个地方（第四条「跳过借贷行」本身就开出了 ⑥ 和终态误判面）。
//
//  ⇒ 结构上的答案：**身份由写入方自己报**。跨过交接边界、又不给表单加参数，
//    唯一现成的通道就是去程本来就带着的那个 token（表单的 `draftToken`）。
//
//  ## 三条碑
//
//  ① ⛔ **不给 `AddTransactionFormView` 加回调参数**（2026-08-18 R-F 的裁定）：
//     那张表单是 `ContentView` 那张 sheet 弹出来的，闭包过不去交接槽；而它的公开
//     `init` 是全仓最脆的挂点（§7-⑳：类型检查两次逼到超时）。表单读的是一个**单例**，
//     公开 `init` 零改动。
//  ② **同时只等一个 token**（`expect` 后写覆盖先写），照交接槽本身的语义 ——
//     那个槽也是「每种槽同时只有一个」。
//     ⚠️ ⛔ 别据此以为「旧 token 再也报不回来」：**已经弹出去的那张表单仍攥着旧 token**
//     （在 sheet 调暗层盖住按钮之前那两三帧里连点两下「去确认」就能造出来 —— 同一张卡点两下，
//     或者两张卡各点一下）。所以助手页那一侧有一道闸（`blocksNewHandoff`，
//     `SmartSettingsView.handOffToForm` 按下那一刻问它）：**手上那一次交接还在路上**
//     （正在等的就是它、而且还没有结局）时，**不论哪一轮**都不再 `expect` 第二个 token。
//     ⛔ 别把它退回「只挡同一轮」—— 那正是 §7-108：跨卡第二下覆盖了回程，第一张表单的
//     「存下了 / 桥记了欠账」全部落空，卡上留着总额与「去确认」（AA「只记欠账」那一支再按一下
//     就是同一笔钱记两遍）。
//  ③ **只收登记过的 token**：OCR / 快捷指令「在 App 里改」/ 编辑 / 手动记一笔这几条路
//     要么 token 没登记、要么 token 是 nil ⇒ 零写入、零观察通知，共用那条交接路径的
//     行为一个字节没变。
//
//  ⚠️ **只活在内存里**：读它的那一方（`pendingLog` / `turns`）本来就是那一页的 `@State`，
//    冷启动之后一张卡都不在了，落盘只会留下一格永远对不上的陈旧状态。
//    ⛔ 别给它加 `UserDefaults`。零账本内容（只有一个 `UUID`），也就没有隐私口径要写。
//  ⛔ **别把它塞进 `DraftHandoffRouter.swift`**：那个文件在 pbxproj 里被 widget 扩展的
//    `membershipExceptions` 点名，**同时编进 widget 扩展**；这个文件经同步组只进 App
//    target，pbxproj 零改动。
//
//  ## 五步运行时核对（真实 iOS 27 UI 已跑，不代替真机验收）
//
//  ①–④ 已由 AssistantDraftAAUITests 的保存、仅欠账、放弃与取消读者覆盖；
//  ⑤ 2026-10-02 U83 通过：普通账 + 借出在其他表单保存后，对话卡逐字不变。
//  同批通过「稍等」后同卡接名单，以及挂起时实际关闭 AA 后按普通草稿听。
//  证据：docs/validation/aa-boundaries-l-2026-10-02。
//
//  ① AA「用这个数」→ 保存 ⇒ 先收终态、再出回执（卡上印那一笔的真值）；
//  ② 「只记欠账」⇒ 收终态、卡上没有「去确认」；
//  ③ 用了 AA 后放弃并删除未结清欠账 ⇒ 恢复原名单草稿；保留事实时仍是终态；
//  ④ 不开 AA 直接 ✕ / 下划 ⇒ 卡原样、还能再按一次「去确认」；
//  ⑤ 之后在别处手记一笔普通账、再手记一笔借出 ⇒ 那张卡一个字不变。
//  ⚠️ 「嵌套 sheet 盖住表单时发不发 `onDisappear`」这一格**不承重**（见
//    `recordDisappeared(token:splitSheetShown:)` 的碑），所以不必先把它测出来。
//

import Foundation
import Observation

/// 一张交接出去的表单报回来的**累积**结局。
///
/// ⚠️ **只增不减**：回报字段各自只被设置一次，⛔ 没有任何一条路把它们关回去。
/// 理由是观察通知会把「桥记了欠账」和「表单收场了」并成一次送到助手页 ——
/// 累积值下无论合并成几次、按什么顺序到，读出来的结论都一样。
struct DraftHandoffReport: Equatable, Sendable {

    /// 这张表单**新建**的那一行。⚠️ 只认第一次（一张表单一辈子只新建一行，
    /// 第二次报到说明接线错了 —— 那时该留的是第一个答案）。
    fileprivate(set) var savedEntryID: UUID?

    /// 表单里的 AA 计算器**真记下了欠账**（或用户认下了「账本里已有这几条」）。
    fileprivate(set) var debtsLogged = false
    fileprivate(set) var debtsWithdrawn = false

    /// 这张表单没了（保存 / 取消 / 下划 / 被系统顶掉）。
    fileprivate(set) var closed = false

    /// ⚠️ 回报字段的 setter 是 `fileprivate` —— 写入口**只有** `DraftHandoffReports` 的
    /// 四个 `record…`（它们各自先判再写，守住「只增不减」）。这支 `init` 是给
    /// `verdict` 真值表的单测用的：读者要能就地摆出任意一种组合，⛔ 但不能去改一份
    /// 已经在跑的回报。
    init(savedEntryID: UUID? = nil, debtsLogged: Bool = false, closed: Bool = false) {
        self.savedEntryID = savedEntryID
        self.debtsLogged = debtsLogged
        self.closed = closed
    }

    /// 由累积字段计算的三格；debtsWithdrawn 可使欠账终态退回草稿。⭐ **纯函数**，判据从此测得到（`DraftHandoffVerdictTests`）。
    ///
    /// ⚠️ 三格**一起给、⛔ 不按优先级只挑一档**：按 id 取不到行时（回报并成一次送到、
    /// 或那一行已被删掉）卡也得停在终态，⛔ 不能落回一张带**总额**、还能再按一次
    /// 「去确认」的草稿卡 —— 那正是「点两下把 110 记成 110 支出 + 110 欠账」的形状。
    struct Verdict: Equatable, Sendable {
        /// 收成终态「这几笔欠账已经记过了」。
        let settlesSplitDebts: Bool
        /// 认领成回执的那一行（nil = 这一轮还没有回执）。
        let claims: UUID?
        /// 这一轮已经有结局了 ⇒ 挂起当场作废。
        let isFinished: Bool
    }

    var verdict: Verdict {
        Verdict(settlesSplitDebts: debtsLogged && !debtsWithdrawn,
                claims: savedEntryID,
                isFinished: savedEntryID != nil || closed)
    }

    /// 表单那一侧的判据：这一次保存**值不值得报**（`nil` = 不报）。
    ///
    /// ⭐ 抽成纯函数是为了让它测得到（`DraftHandoffClaimScenarioTests` 拿真的
    /// `TransactionManager.save` 钉住）：`wasDuplicate` = 撞上 60 秒幂等守卫，
    /// 交回来的是**已经存在**的那一笔，账本里并没有多出一行。
    /// 那一刻表单会弹窗问用户「要么就这样、要么真的记两笔」，助手页该做的是
    /// **什么都不做**（卡原样留着，用户再按一次「去确认」照旧交得出去）。
    /// ⚠️ 守卫还回来的那一行**可能是别处记的**，认领它就是给一笔别的账挂上撤销按钮。
    static func reportableEntryID(_ outcome: TransactionManager.SaveOutcome) -> UUID? {
        outcome.wasDuplicate ? nil : outcome.transaction.id
    }
}

/// 回程那一格。⭐ 全 App 唯一一份，`@Observable` ⇒ 助手页在 `body` 里读它就建立了依赖。
@MainActor
@Observable
final class DraftHandoffReports {

    static let shared = DraftHandoffReports()

    /// 正在等谁、等到了什么。⭐ **整格当一个值**交给 `.onChange` 比（见
    /// `SmartSettingsView.handoffBoard`）—— ⛔ 别在 modifier 里直接读 `.shared`，
    /// 那样观察依赖就建在 modifier 上而不是那一页的 `body` 上。
    struct State: Equatable, Sendable {
        var token: String?
        var report = DraftHandoffReport()
    }

    private(set) var state = State()

    /// ⚠️ 生产里**只有 `shared` 一份**（助手页与表单必须读同一格，否则回程根本接不上）。
    /// 这支 `init` 不设 `private` 只为一件事：单测各起一台干净的、互不干扰的
    /// —— 同 `DraftHandoffRouter(defaults:)` 那条碑。⛔ 别在 App 代码里 `new` 第二份。
    init() {}

    /// 登记：接下来要等这个 token 的回报。⚠️ 后写覆盖先写（碑②）。
    /// ⚠️ 生产里**先问 `blocksNewHandoff`** 再调它：手上那一次交接还在路上时，助手页跨轮也不再
    ///   `expect` 第二个 token（§7-108）—— 覆盖只剩「上一次已经有结局」这一种情形。
    func expect(_ token: String) {
        state = State(token: token)
    }

    /// 这个 token 是不是正在等的那个。
    func isAwaited(_ token: String?) -> Bool {
        guard let token else { return false }
        return state.token == token
    }

    /// 取这个 token 的回报（不是正在等的那个 ⇒ nil）。
    func report(for token: String) -> DraftHandoffReport? {
        state.token == token ? state.report : nil
    }

    /// 助手页「去确认」按下那一刻的闸（§7-108）：手上那一次交接**还在路上**吗。
    ///
    /// - Parameter pendingToken: 那一页手上攥着的那一次交接（`pendingLog?.token`；没有就是 nil）。
    /// - Returns: true = 这一下⛔ 不交 —— 正在等的就是它，而且它还没有结局
    ///   （没存下、也没收场）。**不看是哪一轮**：同一张卡点两下、两张卡各点一下，同一道闸。
    ///
    /// ⚠️ 放行的三种情形：手上没有交接（nil）；那一次已经有结局（`isFinished`）；
    ///   正在等的已经不是它（那一页的 `pendingLog` 是旧页面留下的 —— 新页面的 `@State` 本来就是空的）。
    /// ⚠️ 代价（如实记）：万一某个 token **永远收不到结局**，失效的是这一页**所有**卡的「去确认」，
    ///   直到离开这一页（`pendingLog` 与页面同寿命）；改前只坏那一张卡。读码看到的两种来路都没找到
    ///   真走得到的路径：① 表单在自己的 AA 计算器盖着时被顶掉（`recordDisappeared` 那块碑说的
    ///   「惰性挂着」那一格）；② 草稿在弹出之前就过期（`ContentView.drainHandoff` 的 `.expired`
    ///   那一支 —— 助手页交出去的草稿当场就被放行，要在路上等满交接槽的 TTL 才会走到它）；
    ///   ③（2026-10-13 审查补）`DraftHandoffRouter.handOff` 无条件覆盖 pending 与落盘槽，别的生产方
    ///   （`DraftEditIntents` / `DraftHandoffIntent` / `SmartLedgerImageIntent` / `financeApp` 的两处）若在
    ///   drain 之前抢写，助手那张草稿就丢了、token 成孤儿 —— 窗口极窄，读码没找到自然触发，记在这里不假装没有。
    ///   ⛔ 比「跨卡第二下把第一张表单的回报覆盖掉、同一笔钱记两遍」便宜得多。
    func blocksNewHandoff(pendingToken: String?) -> Bool {
        guard let pendingToken, let report = report(for: pendingToken) else { return false }
        return !report.verdict.isFinished
    }

    /// 表单存下了新的一行。⚠️ 只认第一次。
    func recordSaved(token: String?, entryID: UUID) {
        guard isAwaited(token), state.report.savedEntryID == nil else { return }
        state.report.savedEntryID = entryID
    }

    /// 表单里的 AA 计算器记下了欠账（或用户认下了「账本里已有这几条」）。
    func recordDebtsLogged(token: String?) {
        guard isAwaited(token), !state.report.debtsLogged else { return }
        state.report.debtsLogged = true
    }

    /// 表单放弃时把它自己的 AA 桥写下的未结清欠账**整组撤掉了**（`AddTransactionFormView.cancel`）
    /// ⇒ 欠账终态退回交接前的名单草稿（`verdict.settlesSplitDebts` 随之为假）。
    func recordDebtsWithdrawn(token: String?) {
        guard isAwaited(token) else { return }
        state.report.debtsWithdrawn = true
    }

    /// 表单收场了。
    ///
    /// ## ⭐⭐ `splitSheetShown` 是一道**承重**判据，⛔ 别删
    ///
    /// 「嵌套 sheet 盖住表单时到底发不发 `onDisappear`」这一格本仓**没有实测过**。
    /// 让它承重的代价是单向的：万一真发，用户点开 AA 计算器的**那一刻**挂起就被作废，
    /// 随后桥记的欠账收不成终态 ⇒ 卡上又出现「去确认」和**总额** —— 那正是
    /// 2026-09-21 刚修掉的 P1（点两下，把一顿 110 记成 110 支出 + 110 欠账）。
    /// ⇒ 表单自己的 AA 计算器开着时，这一声**不算收场**。
    ///
    /// ⭐ 表单真收场的每条路上这一格都已经是 `false`：「只记欠账」那一档是
    /// AA sheet **先**收场，`onDismiss` 里才关表单（`splitSheetDidDismiss`）。
    /// ⚠️ 万一真漏报一次，那一格就惰性地挂着：它攥着的 token 只有那张已经
    /// 没了的表单报得出来，⛔ 认领不到任何别的东西（身份精确之后没有冒领面）；
    /// 代价是这一页的「去确认」全部不响应、直到离开这一页（`blocksNewHandoff` 那条碑）。
    func recordDisappeared(token: String?, splitSheetShown: Bool) {
        guard isAwaited(token), !splitSheetShown, !state.report.closed else { return }
        state.report.closed = true
    }
}
