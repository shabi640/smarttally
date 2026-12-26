//
//  RootComposition.swift
//  finance · v7 App 入口（P1-N 建骨架）
//
//  ⚠️ **这份由总控维护**：屏幕组合流后把占位换成真的根页 —— 四个频道各一个、新手引导一个（闭包槽位）；
//     启动接线（掌柜引擎 / 听写 / 掌柜与通知的同步写入口）在 `wire` 里。屏幕组⛔ 不直接改这份。
//
//  显示什么：没完成新手引导（`StreetSettings.onboardingCompletedAt == nil`）且不是 `-v7Screen` 实拍 → 引导第一步；
//  否则街区。引导不是另一棵树：它是「街区」频道的根页（`router.onboarding != nil` 时），这样 54 屏点招牌能真的
//  push `.shopPay`、56 屏能开 `.power` 弹层、54 / 55 的气泡（`STOverlay.coach`）盖在真的掌柜条上 —— 都靠壳的栈和弹层宿主。
//

import SwiftUI
import SwiftData

struct RootComposition: View {

    var body: some View {
        StreetShell(
            street: { StreetHome() },                              // U1（总控 11-09 接）
            board: { BoardHome() },                                // U3（总控 11-09 接）
            ledger: { LedgerHome() },                              // U4（总控 11-09 接）
            keeper: { KeeperHome() },                              // U6（总控 11-09 接）
            onboarding: { step in OnboardingFlow(step: step) }     // U11（总控 11-09 接）
        )
    }

    /// 首次显示：没完成引导、也不是 `-v7Screen` 实拍 → 引导第一步（53 开街）；否则 nil（街区）。
    static func initialOnboarding(completedAt: Date?, screen: String?) -> OnboardingStep? {
        completedAt == nil && screen == nil ? .start : nil
    }

    /// App 启动时接线（financeApp.init 调一次）：路由碰库的两件事、掌柜引擎与听写、掌柜 / 通知的同步写入口、通知点开的深链。
    /// 契约 §4；E7 的注入点见 `finance/V7/Keeper/KeeperActions.swift` 文件头与 docs/v7/E7-NOTES.md。
    @MainActor
    static func wire(router: AppRouter, keeper: KeeperBridge, context: ModelContext) {
        router.effects = .live(context: context)
        // ⚠️ 先设 sharedActions 再碰 `KeeperEngine.shared`：引擎建出来的那一刻就把 sharedActions 抄进自己的 `actions` 了。
        KeeperEngine.sharedActions = ShellKeeperActions()
        keeper.engine = KeeperEngine.shared
        keeper.dictation = SpeechDictation()
        NotificationEngine.actions = ShellNotificationActions()
        NotificationEngine.deepLinkHandler = { [weak router] url in router?.open(url: url) }
        // E6 → E7：保修件加 / 改 / 归档 / 删之后立刻重排保修提醒（不等下次维护任务）。
        StickerEngine.warrantiesChanged = { context in NotificationEngine.scheduleWarranties(context: context) }
        // AI 接口批（B1 · 契约 §2.18）：展示出口要拿到路由才能跳页面；没有路由时 show_page / show_export / show_help 回 unavailable。
        AssistantServices.shared.presenter.router = router
        // AI 接口批（F5 · 契约 §2.18）：会话编排 —— 掌柜条整句转过去（新手引导第二步除外）；云端走转发服务（F2）。
        // 与 KeeperChatActions 的接线一起、赶在第一句话之前（桥只在没有会话编排时把会话流的钮接到老路）。
        // ⚠️ 必须在上面 `KeeperEngine.sharedActions = ShellKeeperActions()` 之后：会话编排的两只引擎建出来那一刻就把它抄走了。
        // FX-A（R1-1 / R3-01）：传输这一层每一发之前现读联网同意（握手、抽取、工具循环的下一轮、401 之后 / 上游坏输出的重发都算）；
        // 不是「同意」⇒ 一个字节不发、回 `consentWithdrawn`。会话编排那一层另在同意改掉时当场停下正在办的那一句。
        // 第三轮 S1（RULINGS F8-32 / 35）：闸多一半 —— 同意了联网 **且** 订阅着才许出设备（这个闭包不在主线程，订阅那一半读 `SubscriptionGate`）。
        let allowed: @Sendable () -> Bool = { AssistantConsentStore.current == .granted && SubscriptionGate.cloudEntitled }
        #if DEBUG
        // SMOKE2：夹具模式（`-v7Fixture mockup`）下启动环境带了 `ST_DEBUG_ASSISTANT_SCRIPT` ⇒ 换成脚本化的假上游（界面冒烟用）；
        // 否则原样是真的 `RelayTransport`。同意闸照旧。Release 构建里没有这一段（见 AssistantDebugScript.swift）。
        let transport = AssistantDebugScript.transport(or: RelayTransport(allowed: allowed), allowed: allowed)
        #else
        let transport: any AssistantTransport = RelayTransport(allowed: allowed)
        #endif
        // 第三轮 S0 / S1（契约 docs/v7/ai/SUB-CONTRACT.md）：订阅 —— 建好 App 里那一份（生产 = `StoreKitSubscriptionService`；夹具 / 单测 =
        // 假实现的「订阅中」），`SubscriptionGate` 从这一刻起有值；再取一遍。快照之后每变一次：重排快到期的那条通知、把真的扣了的月费记进订阅铺；
        // 回前台再取一遍（`SubscriptionRuntime`，S1）。
        SubscriptionCenter.shared.start()
        SubscriptionRuntime.wire(context: context)
        // 第三轮 S2a：「该出订阅页了」（S1 在同意之后经 `requestPaywall` 发）→ 把订阅页（99 / 111）推到当前频道的栈上；
        // 订阅页收起时它自己调 `finishPaywall()` 了结那一次（`PaywallRouting.close` / `pageDisappeared`）。
        PaywallRouting.install(router: router)
        // 第三轮 S4（合线）：快到日子那条通知上的「管理订阅」→ 设置 › 订阅（S2b 的去处；没接时 S1 退到 `paylog://settings`）。
        NotificationEngine.openSubscription = { [weak router] in
            guard let router else { return }
            SubscriptionNav.openFromNotification(router)
        }
        let conversation = KeeperConversation(transport: transport)
        conversation.install(router: router, context: context)
        conversation.listenForConsentChanges()       // 设置页改了联网答复（F1 发 settingsChanged）→ 工具循环新开一段
        conversation.listenForSubscriptionChanges()  // 订阅中途没了（到期 / 退款 / 过了宽限期）→ 照「撤回联网」那一套当场停（S1）
        keeper.conversation = conversation
    }
}
