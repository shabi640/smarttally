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
//  iPhone Duo 适配（D4，契约 docs/v7/duo/CONTRACT.md §2.2）：两个壳二选一 —— 手机族（`layout.family == .phone`）走 `StreetShell`，Duo 族走 `DuoShell`。
//  族在进程里粘住（只会 phone → duo 一次，发生在启动那一下），所以开合、转向、分屏都不翻这个 `if`；根上只读 `layout.family`
//  （`STLayoutModel` 只在值变了才赋值，手机上 family 恒为 phone ⇒ 根不会因为读数重画）。
//  手机这一支为什么一个像素不变（G3-1）：`StreetShell(` 那一段逐字搬进 `PhoneRoot`（一个字符没改），壳的类型和构造语句都和以前一样；
//  手机路径上 SwiftUI 的树比改前只多 `RootShellSwitch` 的 `if`（族粘住，手机恒走 else）、两支各一个无过渡的标记（`.transition(.identity)`，原因见 `RootShellSwitch`）和 `PhoneRoot` 一层。
//  姿态探针（`STPostureProbe`）**不在这棵树里**：它装在树外一个看不见的独立窗口里（`STPostureProbeWindow`，`financeApp.init` 装）。
//  原来挂在这里的 `.background { 探针 }` 被第 4 轮量具（`DuoShellPhonePixelTests`）量到：描边图标的边缘像素对树形敏感，根上多一层背景就可能翻 1，所以挪走了。
//

import SwiftUI
import SwiftData

struct RootComposition: View {

    /// 判族 / 判样子的模型（`financeApp` 持有；探针往里写读数，Duo 的壳读）。
    let layout: STLayoutModel

    var body: some View {
        RootShellSwitch(duo: layout.family == .duo, layout: layout)
        // 窄屏判据（窗口宽 < 402，`\.stNarrow`）和这一格的度量表（`\.stPane`；这一批总开关 `STPhoneTier.enabled` 关着 = 恒是手机常数）全 App 只在这一处量、这一处写，
        // 往壳里的一切（频道栈、弹层、覆盖层、引导、订阅页）传下去；402 及更宽上 `\.stNarrow` 是 false，视图一个像素不变。各管什么见 `STNarrow.swift` 文件头。
        // 套在 `RootShellSwitch` 外面（手机上里面就是原来的 `StreetShell`）。折叠屏族（`layout.family` 从 phone 变成 duo 一次后粘住，普通 iPhone 恒 phone）：
        // 根上的 `\.stPane` 恒给手机常数（各格由壳自己写各格的，总开关开了也不落进 SE 那一份）；窄屏判据 `\.stNarrow` 不分族，折叠屏上根上量到的窗口都 ≥ 402，各格读到 false。
        .stNarrowRoot(duo: layout.family == .duo)
    }

    /// 首次显示：没完成引导、也不是 `-v7Screen` 实拍 → 引导第一步（53 开街）；否则 nil（街区）。
    static func initialOnboarding(completedAt: Date?, screen: String?) -> OnboardingStep? {
        completedAt == nil && screen == nil ? .start : nil
    }

    /// App 启动时接线（financeApp.init 调一次）：路由碰库的两件事、掌柜引擎与听写、掌柜 / 通知的同步写入口、通知点开的深链。
    /// 契约 §4；E7 的注入点见 `finance/V7/Keeper/KeeperActions.swift` 文件头与 docs/v7/E7-NOTES.md。
    @MainActor
    static func wire(router: AppRouter, keeper: KeeperBridge, context: ModelContext) {
        // 下一版 · 中国内地：先开始读 App Store 店面（后台任务，不等结果；只在店面是内地时才存一个键，非内地存储里什么都不多）。
        KeeperRegionStore.start()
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
        #if DEBUG
        // 界面测试：`-STDebugOnDeviceModel ready`（夹具模式下）⇒ 端侧模型换成规则层替身 `RulesOnlyKeeperModel`，不跑真模型；别的情况是 nil = 照旧 `LiveKeeperModel`。
        // Release 构建里没有这一段（见 `OnDeviceModelGate`）。
        let conversation = KeeperConversation(transport: transport, deviceModel: OnDeviceModelGate.debugDeviceModel)
        #else
        let conversation = KeeperConversation(transport: transport)
        #endif
        conversation.install(router: router, context: context)
        conversation.listenForConsentChanges()       // 设置页改了联网答复（F1 发 settingsChanged）→ 工具循环新开一段
        // 下一版 · 截图记账：同意卡的版本（1.0 点过头的人是版本 1，美国那张卡点「好，可以」记 2）；版本 < 2、订着的人下次说话时再摆一次卡。
        // 会话编排里这几个读写默认是 nil（单测 / 无界面入口用假的同意读写，不碰用户的卡版本），App 里在这里接上真的那一份。
        conversation.useLiveCardRevision()
        conversation.listenForSubscriptionChanges()  // 订阅中途没了（到期 / 退款 / 过了宽限期）→ 照「撤回联网」那一套当场停（S1）
        keeper.conversation = conversation
    }
}

/// 手机那一支：原来 `RootComposition.body` 的内容，一个字符没改地搬到这里（`StreetShell` 的类型与构造语句和以前逐字相同）。
private struct PhoneRoot: View {

    var body: some View {
        StreetShell(
            street: { StreetHome() },                              // U1（总控 11-09 接）
            board: { BoardHome() },                                // U3（总控 11-09 接）
            ledger: { LedgerHome() },                              // U4（总控 11-09 接）
            keeper: { KeeperHome() },                              // U6（总控 11-09 接）
            onboarding: { step in OnboardingFlow(step: step) }     // U11（总控 11-09 接）
        )
    }
}

/// Duo 那一支（同样五个槽 + 路由的目的页 `DuoRouteView`）。非泛型的具名结构体：`RootShellSwitch` 的类型只剩 `_ConditionalContent<DuoRoot, PhoneRoot>`，
/// 手机上解这个类型时不用把 `DuoShell` 的六个泛型整个解一遍（类型深度，真机栈 1 MB）。
private struct DuoRoot: View {
    let layout: STLayoutModel

    var body: some View {
        DuoShell(layout: layout,
                 street: { StreetHome() },
                 board: { BoardHome() },
                 ledger: { LedgerHome() },
                 keeper: { KeeperHome() },
                 onboarding: { step in OnboardingFlow(step: step) },
                 destination: { DuoRouteView(route: $0) })
    }
}

/// 两个壳二选一（契约 §2.2）：Duo 族走 `DuoRoot`（`DuoShell`），其余走 `PhoneRoot`（`StreetShell`）。
/// 只在族变的那一下（启动时 phone → duo，一次）翻；族粘住，之后开合、转向、分屏都在同一支里。
private struct RootShellSwitch: View {
    let duo: Bool
    let layout: STLayoutModel

    var body: some View {
        // ⚠️ 两支都带 `.transition(.identity)`，别拿掉：`RootShellSwitch` 是条件分支，合并折叠屏支线之后手机冷启动时街区首页挂了两份
        // （第一份 onAppear 之后第二份紧跟着又 onAppear、又读一遍库，随后拆掉一份；2026-12-09 实测，iPhone 17 Pro 模拟器、不传 `-v7Screen`：
        // `StreetHome` 的 onAppear 两次 + onDisappear 一次，改前一次 + 零次）。被拆掉那一份的 `onDisappear` 调 `clearHint()`，两份读出来的占位字是同一句，
        // 「只清自己设的那一句」的判据（字相等）分不出是谁，把活着那一份设的 `KeeperBridge.placeholderOverride` 一起清了：隔了三天以上没记账的人冷启动，
        // 街区上掌柜条本该写「N 天没开门了，今天记一张？」，变回平常的「跟掌柜说一句：星巴克 32」。
        // 原因没追到 SwiftUI 里面，只量到：去掉条件分支（直接 `PhoneRoot()`）就只挂一次；条件分支外面再包 `ZStack` / `Group`、换成 `AnyView` 都照样挂两次；
        // 两支标上无过渡（这一行）就只挂一次（加上之后连着三趟冷启动都是 onAppear 一次、onDisappear 零次）。折叠屏那一翻（启动时 phone → duo，一次）也不要过渡，不受影响。
        // 同一个条件分支还带来另一件事：壳的第一次 `onAppear` 比 `financeApp` 里 `.task { startUp }` 晚一拍，那一件在 `StreetShell.visited` 那边兜。
        if duo {
            DuoRoot(layout: layout).transition(.identity)
        } else {
            PhoneRoot().transition(.identity)
        }
    }
}
