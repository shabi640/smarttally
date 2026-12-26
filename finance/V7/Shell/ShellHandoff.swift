//
//  ShellHandoff.swift
//  finance · v7 导航壳（P1-N，简报 N-shell 9 与「补充（P0-A 交接后）」；P0-A-REPORT ④）
//
//  极速记账的三个交接槽（`DraftHandoffRouter`，App Group defaults，10 分钟过期）→ 壳的路由：
//  · 草稿（截图 / 一句话「在 App 里改」，`OpenDraftHandoffIntent`）→ 07 掌柜带路：`push(.shopPay(shopID:, draft: ReceiptDraft(legacy:)))`，
//    推出来那一刻 `consume(token)`（1.0 的口径「present 即消费」，同一个 token 只放行一次）；
//    草稿已经取不到（过期 / 会话被挤掉）→ `consume` 后掌柜在条上说一句，⛔ 不静默给一张空的（1.0 `.expired` 的碑）。
//  · 手记一笔（`OpenQuickAddIntent`）→ 06 进店：`push(.shopPay(shopID: nil, draft: nil))` 后 `consumeQuickAdd()`。
//  · 改刚存的那一笔（`OpenSavedTransactionIntent`）→ 14：`push(.receipt(id))` 后 `consumeEditTransaction()`。
//  都开在 CH·01 街区（先回根页再 push：14 / 06 的「‹」回 01，UI-SPEC §3.13）。
//  判定用 1.0 的纯函数 `DraftHandoffRouter.routeToSurface`：弹层 / 覆盖层开着、或正在进店页上记一笔 = 闸门忙（`.wait`，原样留着下次再取）；
//  App 锁在 v7 已砍（locked 恒 false）。一趟只处理一件（优先级：草稿 → 手记 → 改一笔），其余的等下一次触发。
//  触发点（financeApp）：回到前台、`onOpenURL`、`DraftHandoffRouter.shared` 的三个举旗变化、弹层 / 覆盖层收起。
//  另有两件「按一下就收摊」的交接：小组件的「收摊」钮（App Group 槽，`drainWidgetClose`）、22:00 收摊通知上的「☾ 收摊 · 打日结单」钮
//  （进程内的 `NotificationCloseSignal`，`drainNotificationClose`）；两件都不看闸门、都等启动那一趟跑完再收，收完摆日结单（04）。
//

import Foundation
import SwiftData

@MainActor
enum ShellHandoff {

    /// 这一趟 drain 决定做的事。
    enum Action: Equatable {
        case none
        /// 弹层 / 覆盖层开着：先不动（槽原样留着）。
        case wait
        case presentDraft(token: String)
        case expiredDraft(token: String)
        case quickAdd
        /// 手记一笔到的时候用户已经在一张进店页上了：意思到了，清掉槽、不再叠一张。
        case quickAddAlreadyOpen
        case editReceipt(UUID)
        /// 编辑槽里的 id 解不出来：清掉就好。
        case dropEdit
    }

    /// 纯函数：草稿判定（1.0 `routeToSurface` 的结果）+ 另两个槽 → 这一趟做什么。
    /// `busy` = 闸门忙（含正在进店页上记一笔）；`enteringReceipt` = 当前页就是进店页。
    static func plan(draftDecision: DraftHandoffDecision, hasQuickAdd: Bool, editTransactionID: String?,
                     busy: Bool, enteringReceipt: Bool = false) -> Action {
        switch draftDecision {
        case .present(let token): return .presentDraft(token: token)
        case .expired(let token): return .expiredDraft(token: token)
        case .wait: return .wait
        case .idle: break
        }
        guard hasQuickAdd || editTransactionID != nil else { return .none }
        if hasQuickAdd && enteringReceipt { return .quickAddAlreadyOpen }
        if busy { return .wait }
        if hasQuickAdd { return .quickAdd }
        if let raw = editTransactionID {
            guard let id = UUID(uuidString: raw) else { return .dropEdit }
            return .editReceipt(id)
        }
        return .none
    }

    /// 闸门：弹层或覆盖层开着，或者当前页是进店页（用户手上正记着一笔 —— 1.0 的 `gateBusy`「有带用户输入的表单开着」）。
    /// ⚠️ 这时候直接开会 `popToRoot` 把他填了一半的那页丢掉 ⇒ 等他记完 / 退出（闸门放开时 financeApp 会再取一次）。
    static func isBusy(_ router: AppRouter) -> Bool {
        // 引导的气泡（.coach）不算忙：第 2 步正等用户记第一笔，快捷指令交接来的草稿该直接进店（U11 发现，总控 11-09 改）
        let overlayBusy: Bool = { if case .coach? = router.overlay { return false }; return router.overlay != nil }()
        return router.sheet != nil || router.pendingSheet != nil || overlayBusy || isEnteringReceipt(router)
    }

    /// 当前频道最上面那页是不是进店页（06 / 07 / 18）。
    static func isEnteringReceipt(_ router: AppRouter) -> Bool {
        if case .shopPay? = router.path.last { return true }
        return false
    }

    /// 取一次槽，按判定开页面、消费槽。返回做了什么（排查 / 单测用）。
    @discardableResult
    static func drain(router: AppRouter, bridge: KeeperBridge, context: ModelContext,
                      handoff: DraftHandoffRouter? = nil, store: DraftEditStore? = nil,
                      now: Date = Date()) -> Action {
        // 默认参数表达式在非隔离上下文里求值，碰不了 @MainActor 的 `.shared` ⇒ 在函数体里补。
        let handoff = handoff ?? .shared
        let store = store ?? .shared
        let busy = isBusy(router)
        let slot = handoff.slot
        let decision = DraftHandoffRouter.routeToSurface(pending: handoff.pending,
                                                         slot: slot,
                                                         liveHandedOffTokens: store.handedOffTokens(),
                                                         gateBusy: false,
                                                         hasRoute: busy,
                                                         locked: false,
                                                         now: now)
        let action = plan(draftDecision: decision, hasQuickAdd: handoff.hasPendingQuickAdd,
                          editTransactionID: handoff.editTransactionSlot?.transactionID, busy: busy,
                          enteringReceipt: isEnteringReceipt(router))
        switch action {
        case .none, .wait:
            break
        case .presentDraft(let token):
            let legacy = store.session(token)?.handoffDraft
                ?? slot.flatMap { $0.token == token ? TransactionDraft.fromJson($0.draftJSON) : nil }
            handoff.consume(token)
            openStreet(router)
            if let legacy {
                let draft = ReceiptDraft(legacy: legacy, context: context)
                router.push(.shopPay(shopID: draft.shopID, draft: draft))
            } else {
                bridge.say(expiredLine)
            }
        case .expiredDraft(let token):
            handoff.consume(token)
            openStreet(router)
            bridge.say(expiredLine)
        case .quickAdd:
            handoff.consumeQuickAdd()
            openStreet(router)
            router.push(.shopPay(shopID: nil, draft: nil))
        case .quickAddAlreadyOpen:
            handoff.consumeQuickAdd()
        case .editReceipt(let id):
            handoff.consumeEditTransaction()
            openStreet(router)
            router.push(.receipt(id))
        case .dropEdit:
            handoff.consumeEditTransaction()
        }
        return action
    }

    /// 小组件「收摊」钮（`CloseTodayFromWidgetIntent`，fix10）：槽里有一次没过期的按下 ⇒ 取走、收今天并摆 04。返回收没收。
    /// ⚠️ 不看闸门：原来走 `paylog://close` 时就是先收弹层再收摊（表现照旧）。financeApp 在 `drain` 之前调它 ——
    /// 收完摆着 04，草稿交接看见闸门忙会等 04 收起再开，不会被这一下清栈清掉。
    @discardableResult
    static func drainWidgetClose(router: AppRouter, defaults: UserDefaults? = nil, now: Date = Date()) -> Bool {
        guard WidgetCloseHandoff.take(now: now, defaults: defaults ?? WidgetCloseHandoff.sharedDefaults) else { return false }
        router.closeTodayFromWidget()
        return true
    }

    /// 22:00 收摊通知上的「☾ 收摊 · 打日结单」钮（钮带 `.foreground`，`NotificationEngine.handle` → `NotificationCloseSignal`）：
    /// 照 `drainWidgetClose` 的形状 —— 启动那一趟（`installAll` + 维护）没跑完（`startupDone == false`）**不取**，信号留着，
    /// 冷启动时启动那一趟末尾的 drain 会取到；跑完了就取走（取过一次就清空），收掉弹层 / 覆盖层 → 回街区 A1 → 收那条通知所属的那一天
    /// → 摆那一天的日结单（`AppRouter.closeDayFromNotification`）。返回取没取到。
    /// ⚠️ 不看闸门（同小组件；弹层开着就先收掉）；新手引导进行中也照收（同小组件，引导没有挡它）。
    /// `startupDone` 由调用方传 `StreetMaintenance.hasCompletedFirstRun`（做成参数是为了单测能钉这道闸）。
    @discardableResult
    static func drainNotificationClose(router: AppRouter, startupDone: Bool, signal: NotificationCloseSignal? = nil) -> Bool {
        guard startupDone else { return false }
        let signal = signal ?? .shared
        guard let dayKey = signal.take() else { return false }
        router.closeDayFromNotification(dayKey: dayKey)
        return true
    }

    /// 快捷指令 App 里的磁贴「Set Up Wallet Logging」（`OpenShortcutsGuideIntent`）：槽里有一次没过期的点击 ⇒ 取走、开到 设置 › 快捷指令 › 刷卡记账。返回开没开。
    /// 闸门：弹层 / 覆盖层开着、正在进店页上记一笔（`isBusy`），或在新手引导里（`router.onboarding != nil`）⇒ **不取槽**、返回 false，
    /// 槽留着等下一次触发（financeApp 在闸门放开时会再 drain 一次；槽 10 分钟过期）—— 开页会清栈，不能把他手上的东西丢掉。
    /// financeApp 在 `drain` 之后调它：草稿交接要是刚开了进店页，这里见闸门忙就等。
    @discardableResult
    static func drainShortcutsGuide(router: AppRouter, defaults: UserDefaults? = nil, now: Date = Date()) -> Bool {
        guard !isBusy(router), router.onboarding == nil else { return false }
        guard ShortcutsGuideHandoff.take(now: now, defaults: defaults ?? ShortcutsGuideHandoff.sharedDefaults) else { return false }
        router.openShortcutsGuide(.wallet)
        return true
    }

    /// 交接的草稿没带过来时掌柜那一句（1.0：「必须说一句再退回空表单」）。
    static var expiredLine: String {
        L("刚才那一笔没带过来，点店面手记一下", "That entry didn't come through, tap a shop to log it")
    }

    private static func openStreet(_ router: AppRouter) {
        router.go(.street)
        router.popToRoot()
    }
}
