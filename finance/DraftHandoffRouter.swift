//
//  DraftHandoffRouter.swift
//  finance
//
//  「在 App 里改」的交接槽 —— intent 那边把草稿放进来，App 起来之后自己来取。
//
//  ⚠️⚠️ 这个文件**会往磁盘写账本内容**，所以先把存了什么、什么时候删说清楚。
//  （`LedgerDiagnostics` 那条「只记结构、不记金额」的约定是给**诊断面板**定的 ——
//   面包屑会进 iCloud 备份且永远留着。这里是功能性交接槽：不存草稿本身就没法在
//   进程死掉之后把它救回来，所以照存，但把生命周期钉死到分钟级。）
//
//    · 存哪儿：App Group `group.personal.finance` 的 `UserDefaults` suite（`WidgetSnapshotStore.appGroupID`；
//              建不出来才退回 `.standard`，碑在 `init(defaults:)` —— 这里原来写的「App 容器的
//              `UserDefaults`」已过期，2026-10-18 订正），三个 key：`draftHandoffSlot`、`quickAddHandoffAt`、
//              `editTransactionHandoffSlot`（2026-08-30 新增，成功卡片「修改」按钮）。
//              **每种槽同时只有一个**（后写的覆盖先写的 —— 同一时刻只可能有一笔在交接）。
//    · 存什么：`draftHandoffSlot` = token(UUID) + 草稿 JSON（金额/币种/商户/分类/日期，
//              就是表单要预填的那几格）+ 落槽时刻；
//              `quickAddHandoffAt` = 一个时间戳，**不含任何账本内容**；
//              `editTransactionHandoffSlot` = 已入库那笔交易的 id(UUID) + 落槽时刻，
//              **同样零账本内容**（见 `EditHandoffSlot` 的注释）。
//    · 何时删：① App 把它 present 成表单的那一刻（消费即删）；
//              ② 超过 `ttl`（10 分钟）被读到时当场删；
//              ③ 写入新槽时覆盖旧槽。
//              三条都做成幂等 —— 删两次、消费两次都不会有第二个后果。
//
//  **为什么必须落盘**（这条是实证，不是防御性编程）：intent 跑在**后台被拉起的 App
//  进程**里，那个进程随时会死。取证时当场撞到：intent 在 PID 24874 里跑完，0.05 秒后
//  该进程退出，用户再点图标起来的是 PID 25982 —— 纯内存的 `DraftEditStore.shared`
//  是空的，草稿**无痕消失**，用户点过的「在 App 里改」等于把这一笔弄丢了。
//  所以交接必须写进「可持久待取的槽」，不能靠一次性事件（`NotificationCenter.post`
//  也试过：intent 发出去的时候 SwiftUI 场景还没连上，`ContentView` 根本不存在，
//  通知发进了虚空）。
//

import Foundation

/// 落盘的那一份交接槽。
///
/// 草稿存 JSON 而不是 `TransactionDraft` 本身：`Codable` 的字段将来会变，
/// 存字符串至少解不出来时是干净的 nil，而不是一个半新半旧的结构体。
struct DraftHandoffSlot: Codable, Equatable {
    let token: String
    let draftJSON: String
    let savedAt: Date
}

/// 「打开已入库的那一笔」的交接槽（成功卡片上的「修改」按钮，2026-08-30 新增）。
///
/// 与草稿槽是**两种对象**：草稿槽里是一笔还没落库的草稿（消费后弹预填表单），
/// 这里只有一笔**已经保存**的交易的 id（消费后弹详情页）。⛔ 别合并成一个槽 ——
/// 合并的代价是消费侧要靠猜来分辨「这是要新建还是要编辑」，猜错就是重复账。
///
/// 隐私口径与 quickAdd 槽同档：**盘上只有一个 UUID + 落槽时刻，零账本内容**
/// （商户/金额都已在数据库里，不需要也不允许再进 UserDefaults）。
struct EditHandoffSlot: Codable, Equatable {
    let transactionID: String
    let savedAt: Date
}

/// `routeToSurface` 的判定结果。
///
/// 刻意不直接返回 `ContentView.Route`：那个类型是私有的，而且带着
/// `TransactionDraft` / `Transaction` 这些不可比较的东西，写不出真值表。
enum DraftHandoffDecision: Equatable {
    /// 没有待取的东西。
    case idle
    /// 有待取，但此刻不能弹（闸门 busy 或已经有 sheet 开着）—— 原样留着，下次再 drain。
    case wait
    /// 可以弹了。
    case present(token: String)
    /// 有待取但草稿已经取不到了（TTL 过期 / 会话被挤掉）——
    /// 必须**说一句**再退回空表单，不能静默给一张空的。
    case expired(token: String)
}

@MainActor
@Observable
final class DraftHandoffRouter {

    static let shared = DraftHandoffRouter()

    /// 交接槽的存活时间。与 `DraftEditStore.ttl` 同为 10 分钟：
    /// 两个 TTL 描述的是同一件事的两半（会话在内存里活多久 / 草稿在盘上留多久），
    /// 分叉了就会出现「盘上还在、会话没了」的中间态，谁也说不清该弹什么。
    /// `nonisolated`：它要当 `routeToSurface` 的默认参数用，而默认参数表达式是在
    /// 非隔离上下文里求值的（不加就是 Swift 6 语言模式下的编译错误）。
    /// 一个不可变的 `TimeInterval` 常量，跨隔离读没有任何风险。
    nonisolated static let ttl: TimeInterval = 10 * 60

    private static let slotKey = "draftHandoffSlot"
    private static let quickAddKey = "quickAddHandoffAt"
    private static let editKey = "editTransactionHandoffSlot"

    /// intent 刚放下的待取 token。同进程还活着时这是最快的一条路
    /// （`@Observable`，`ContentView` 的 `.onChange` 直接看得见）。
    var pending: String?

    /// 编辑交接（`handOffEditTransaction`）的同进程快路，与 `pending` 同一条存在理由：
    /// 槽本身只写磁盘、对 SwiftUI 观察完全不可见 —— 而 intent 的 `perform()` 与场景激活
    /// 同排 MainActor 队列，先后无保证（同款 app-target intent 实测过「⑥ 早于 ⑦」，
    /// 碑在 `consumedTokens` 那段）。激活 drain 抢在 `perform()` 之前跑掉时，本次前台化
    /// 内不再有任何触发点去读槽 —— 这一格让还活着的进程立刻再 drain 一次。
    /// ⚠️ 必须是**时间戳**、不能是 transaction id：编辑槽刻意没有消费终局性
    /// （见 `handOffEditTransaction` 的注释），用户对同一笔隔一会儿再按一次「修改」时
    /// id 不变、`.onChange` 不触发，缺口会在恰恰该设防的场景重新张开；`Date()` 每次必变。
    var pendingEditAt: Date?

    /// 手动记账也可能晚于场景激活。先落盘，再通知活着的界面重新取槽；
    /// 否则快捷指令已执行且 App 已前台，却要等下一次切回才弹表单。
    var pendingQuickAddAt: Date?

    /// 已经被 App 接手过的 token。**消费是终局的：同一个 token 只放行一次。**
    ///
    /// ⚠️⚠️ 这个集合是 E2E 实测抓出来的（第一版没有它，现象很难看）：
    /// 「在 App 里改」→ App 前台化 → `ContentView` 抢在 `OpenDraftHandoffIntent.perform()`
    /// 之前就把槽消费掉并弹出了表单（面包屑顺序实测是 ⑥ 早于 ⑦）→ 随后 perform() 又
    /// 把同一个 token **重新装填**回槽里 → 用户保存、表单关掉的那一刻 `drain()` 再跑一次，
    /// **同一张预填表单又弹出来一遍**（截图 `e2e-05-saved-ledger.png`：账本里已经有那一笔，
    /// 屏幕上却还摆着一张一模一样的表单）。那是一步之遥的重复记账。
    ///
    /// 为什么只放在内存里就够（不落盘）：`consume` 会把盘上的槽一起删掉，所以跨进程时
    /// **槽本身就是那条终局记录**；能重新装填的只有 `handOff`，而它需要一个活着的
    /// `DraftEditStore` 会话 —— 那必然是同一个进程。这个集合要挡的正是同进程内的时序竞争。
    private var consumedTokens: Set<String> = []

    private let defaults: UserDefaults

    /// 默认走 **App Group suite**（不再是 `.standard`）：控制中心控件的 intent 可能在
    /// **扩展进程**执行，写 `.standard` 会落进扩展自己的 defaults domain，App 的
    /// `drainHandoff` 永远读不到 —— 这正是旧 PROJECT.md §7-11 尾段预警的「加 extension 会打断
    /// 两处跨进程假设」里 `UserDefaults.standard` 那一处的具体化（原文归档在
    /// `docs/archive/project-s7-history-2026-10-18.md`；App Group 这一格今天的纪律在 CLAUDE.md
    /// 「名字纪律」App Group 那一行）。换 group suite 后无论 intent 跑在
    /// 哪个进程都正确（App 自己读写 group defaults 同样没问题）。
    /// 代价：升级瞬间 `.standard` 里未消费的旧交接槽（TTL 10 分钟）作废 ——
    /// 最多丢一笔正在交接中的草稿，可接受。
    /// suite 建不出来（理论上只有 entitlements 缺失）才退回 `.standard`。
    /// 参数是给单测用的（各自建一套 suite，互不干扰）。
    init(defaults: UserDefaults = UserDefaults(suiteName: WidgetSnapshotStore.appGroupID) ?? .standard) {
        self.defaults = defaults
    }

    // MARK: - 写入（intent 侧）

    /// 用户点了「在 App 里改」。**内存 + 磁盘一起写** —— 内存那份让还活着的进程立刻
    /// 反应，磁盘那份让死掉重开的进程还能把草稿捞回来。
    ///
    /// 这是 intent 侧**唯一**的写入口，消费终局性的守卫就只写在这里一处
    /// （多一个入口就多一次「忘了加守卫」的机会）。
    ///
    /// - Parameter draft: 拿不到草稿时传 nil —— 那说明会话已经不在这个进程里了，
    ///   此时只举手（`pending`），草稿由盘上那份负责，**绝不能**把槽覆盖成空。
    func handOff(token: String, draft: TransactionDraft?) {
        guard !consumedTokens.contains(token) else { return }
        pending = token
        guard let draft, let json = draft.toJson() else { return }
        let slot = DraftHandoffSlot(token: token, draftJSON: json, savedAt: Date())
        guard let data = try? JSONEncoder().encode(slot) else { return }
        defaults.set(data, forKey: Self.slotKey)
    }

    /// 已经放行过的 token。给 `ContentView` 从兜底扫描里减掉它们用 ——
    /// 三个来源（pending / 落盘槽 / 扫描）都必须服从同一条终局性，
    /// 否则「关掉表单」这一下就会把同一份草稿再弹一次。
    var consumed: Set<String> { consumedTokens }

    /// 「打开 App 手动记一笔」（控制中心控件 / OCR 死胡同）。没有草稿，只有一个「他刚点过」。
    ///
    /// 也落盘的理由和上面一样（后台进程随时会死），但**只写一个时间戳**、不含任何账本内容。
    func handOffQuickAdd() {
        let requestedAt = Date()
        defaults.set(requestedAt, forKey: Self.quickAddKey)
        pendingQuickAddAt = requestedAt
    }

    /// 成功卡片上的「修改」：打开 App 到**已入库的那一笔**的详情页（`OpenSavedTransactionIntent`）。
    ///
    /// ⚠️ 刻意**没有**草稿槽那条「消费是终局的」守卫：重开详情页是幂等的浏览动作，
    /// 用户过一会儿再按一次「修改」就该再弹一次 —— 那不是重复账风险（草稿槽的终局性
    /// 挡的是「同一份未落库草稿弹两张表单 = 存两笔」，这里的对象早就只有一笔）。
    func handOffEditTransaction(id: String) {
        let slot = EditHandoffSlot(transactionID: id, savedAt: Date())
        guard let data = try? JSONEncoder().encode(slot) else { return }
        defaults.set(data, forKey: Self.editKey)
        // 槽先落盘、旗后举：`.onChange` 触发的 drain 读的是盘上那份，
        // 反过来举旗就是自己跟自己赛跑（drain 跑到时槽还没写上）。
        pendingEditAt = Date()
    }

    // MARK: - 读取（App 侧）

    /// 盘上那份草稿槽。**过期即删**（读的时候顺手清掉，不留垃圾）。
    var slot: DraftHandoffSlot? {
        guard let data = defaults.data(forKey: Self.slotKey),
              let slot = try? JSONDecoder().decode(DraftHandoffSlot.self, from: data) else {
            return nil
        }
        guard Date().timeIntervalSince(slot.savedAt) < Self.ttl else {
            defaults.removeObject(forKey: Self.slotKey)
            return nil
        }
        return slot
    }

    /// 盘上有没有一次「手动记一笔」在等着。同样过期即删。
    var hasPendingQuickAdd: Bool {
        guard let at = defaults.object(forKey: Self.quickAddKey) as? Date else { return false }
        guard Date().timeIntervalSince(at) < Self.ttl else {
            defaults.removeObject(forKey: Self.quickAddKey)
            return false
        }
        return true
    }

    /// 盘上那份「打开已入库那一笔」的槽。与草稿槽同一个姿势：**过期即删**。
    var editTransactionSlot: EditHandoffSlot? {
        guard let data = defaults.data(forKey: Self.editKey),
              let slot = try? JSONDecoder().decode(EditHandoffSlot.self, from: data) else {
            return nil
        }
        guard Date().timeIntervalSince(slot.savedAt) < Self.ttl else {
            defaults.removeObject(forKey: Self.editKey)
            return nil
        }
        return slot
    }

    // MARK: - 消费（幂等）

    /// 这个 token 已经被 App 接手了（弹出来了，或者确认过期了）。
    ///
    /// 幂等：再调一次不会有第二个后果 —— `pending` 已经是 nil、槽已经不在了。
    /// 这条很重要：`drainHandoff` 会被 `.task` / `scenePhase` / `.onChange` 三处各触发一次，
    /// 少一次幂等就是同一份草稿弹两张表单 = 两笔重复账。
    func consume(_ token: String) {
        consumedTokens.insert(token)
        if pending == token { pending = nil }
        if let current = try? JSONDecoder().decode(
            DraftHandoffSlot.self,
            from: defaults.data(forKey: Self.slotKey) ?? Data()),
           current.token == token {
            defaults.removeObject(forKey: Self.slotKey)
        }
    }

    func consumeQuickAdd() {
        defaults.removeObject(forKey: Self.quickAddKey)
    }

    /// 幂等：删两次不会有第二个后果（`drainHandoff` 会被多个触发点各调一次）。
    func consumeEditTransaction() {
        defaults.removeObject(forKey: Self.editKey)
    }

    // MARK: - 判定（纯函数）

    /// 「现在该不该把交接过来的草稿弹出来」。
    ///
    /// 抽成 `static` 纯函数是为了能写真值表单测 —— 这条路的三个 bug 里有两个
    /// （交接没送到 / 送到了没人接）是**没有任何一层测试碰得到**的，
    /// 判定逻辑留在 View 里就还是碰不到。
    ///
    /// - Parameters:
    ///   - pending: intent 刚放下的 token（内存，同进程才有）。
    ///   - slot: 盘上那份（跨进程兜底）。调用方传进来之前应已过 TTL 过滤。
    ///   - liveHandedOffTokens: `DraftEditStore` 里 `handedOff == true` 且没过期的会话。
    ///   - gateBusy: 有带用户输入的表单开着（`SheetGate`）。
    ///   - hasRoute: 已经有一张 sheet 开着。
    ///   - locked: App 锁正锁着（`AppLock.isLocked`）。**与 `gateBusy` 同一档语义**，
    ///     见下面那段警告。默认 false 是给「这台设备没开 App 锁」那条常态路径省事的，
    ///     生产侧唯一的调用点（`ContentView.drainHandoff`）**必须显式传**。
    ///   - now: 注入时间，好测 TTL。
    static func routeToSurface(pending: String?,
                               slot: DraftHandoffSlot?,
                               liveHandedOffTokens: Set<String>,
                               gateBusy: Bool,
                               hasRoute: Bool,
                               locked: Bool = false,
                               now: Date = Date(),
                               ttl: TimeInterval = DraftHandoffRouter.ttl) -> DraftHandoffDecision {
        // 候选 token 的优先级：intent 刚放下的 → 盘上那份 → 兜底扫 store。
        // 第三条是给「深链/交接都丢了、但会话还在同一个进程里活着」兜底的
        // ——`sorted()` 只是为了让多份会话时的选择是确定的（正常只会有一份）。
        let candidate = pending ?? slot?.token ?? liveHandedOffTokens.sorted().first
        guard let token = candidate else { return .idle }

        // ⚠️ 闸门判定必须排在「草稿还在不在」**之前**：busy 时什么都不动，
        // 尤其不能把它判成过期然后把槽清掉 —— 用户只是手上还开着一张表单。
        //
        // ⚠️⚠️ **`locked` 必须并进这一档，不能只靠调用点提前 return。**
        // 锁屏期间到达的交接（点了「在 App 里改」→ App 起来是锁着的）如果落到下面那两条
        // 「草稿还在不在」的判定上，会走 `.expired` —— 而 `.expired` 的收场是
        // `router.consume(token)`，**当场把盘上的槽删掉**。用户解锁之后看到的是
        // 一句「刚才那一笔没能带过来」和一张空表单，那一笔无痕消失。
        // 锁着 ≠ 过期：它和「手上开着一张表单」是同一件事 —— 现在不方便弹，原样留着。
        if gateBusy || hasRoute || locked { return .wait }

        // 会话还活着（用户可能在确认列表上又改过几格）→ 以内存里那份为准。
        if liveHandedOffTokens.contains(token) { return .present(token: token) }
        // 会话没了但盘上那份还没过期 → 就是它。
        if let slot, slot.token == token, now.timeIntervalSince(slot.savedAt) < ttl {
            return .present(token: token)
        }
        return .expired(token: token)
    }
}
