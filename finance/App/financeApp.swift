//
//  financeApp.swift
//  finance · v7 App 入口（P1-N，简报 N-shell 1）
//
//  · 容器：`SharedModelContainer.shared.container`（唯一入口；`-v7Fixture mockup` 时它自己是内存库 + 稿图数据）。
//  · 根视图：`RootComposition`（四个频道 + 新手引导的槽位，总控维护）；`AppRouter` / `KeeperBridge` / `SubscriptionCenter` 从环境里拿。
//  · 启动参数：`-v7Theme dark|light` → `.preferredColorScheme`；`-v7Lang` 已由 `AppLanguage.launchOverride` 处理；
//    `-v7Screen <id>` → 壳出现后查 `MockupScreenRegistry` 执行 prepare（找不到就停在街区）；`-v7Now` 在 `StreetClock` 里；
//    `-v7DuoWaitPosture 1`（只给 iPhone Duo 的实拍）→ prepare 之前先等样子定了、壳把排法交给了路由（最多 1 秒，`DuoLaunchWait`）。
//  · 首帧之后才干重活（用户决策 17「打开的瞬间别卡」）：`.task` 里先等 300ms，再 `EngineRegistry.installAll()` +
//    `StreetMaintenance.runIfNeeded`；回到前台再跑维护（隔 ≥ 60 秒）。
//  · 深链：`.onOpenURL` → `router.open(url:)`（契约 §3）。
//  · 极速记账的交接槽（`DraftHandoffRouter`）：回前台、深链、intent 举旗、弹层收起时各取一次（`ShellHandoff.drain`）。
//  · 两颗「按一下就收摊」的钮（小组件的「收摊」/ 22:00 通知上的「☾ 收摊 · 打日结单」）：都等启动那一趟跑完再收、收完摆日结单；
//    通知钮带 `.foreground`，冷启动时 `NotificationEngine.handle` 先把「要收哪一天」记在 `NotificationCloseSignal` 里，
//    启动那一趟末尾的 `drainHandoff()` 取到。
//

import SwiftUI
import SwiftData

@main
struct financeApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase

    /// 唯一容器入口（名字不变，intent 与保留服务都在用）。
    var sharedModelContainer: ModelContainer = SharedModelContainer.shared.container

    @State private var router: AppRouter
    @State private var keeper: KeeperBridge
    /// 判族 / 判样子（iPhone Duo 适配 D4）：探针往里写读数，`RootComposition` 只读 `family` 选壳；手机上恒为 phone。
    @State private var layout: STLayoutModel

    init() {
        // 夹具启动（`-v7Fixture mockup`）一律从「没问过联网」开始：联网同意存在 App Group 的偏好里、跨启动留着，
        // 上一趟实拍 / 单测留下的「同意」会让下一屏的掌柜直接走云端那条路（实拍与界面冒烟就不是同一个起点了）。
        // 要别的状态的稿图屏在自己的 prepare 里设（72-about-online 等，prepare 在壳出现之后才跑，晚于这里）。
        // 「在设置里自己关掉的」那个记号（`SettingsConsentToggle.switchedOffKey`）也在同一份偏好里、也跨启动留着：界面测试的钟是钉死的，
        // 上一趟在设置里拨过关，这一趟点「先不用」记下的答复时刻就和它相等，被当成「自己关掉的」、不再摆同意卡（第四轮 W1a 查到的：
        // 先跑云端那一类冒烟再跑聊天那一类，S3 就红）。一起清。
        if V7LaunchOptions.isMockupFixture {
            AssistantConsentStore.reset()
            SettingsConsentToggle.reset()
        }
        #if DEBUG
        // 界面测试用 `-v7Consent granted`：夹具启动之后直接是「点过同意」（只在调试构建里认，Release 里没有这一段）。订阅页 / 设置 › 订阅上点「开始订阅」「兑换」
        // 要先过同意的闸（POST-1.0 1.8，`SubscribeConsentGate`）；测订阅页上纸条的那几条不想每次先走一遍同意卡。不给 = 照旧从「没问过」开始。
        if V7LaunchOptions.isMockupFixture, V7LaunchOptions.consent == "granted" {
            AssistantConsentStore.set(.granted, now: StreetClock.now())
            // 这个夹具代表「在 1.1 里点过新卡的人」：卡版本也种成最新，免得对掌柜说话时冒出「再摆」那张卡（下一版 · 截图记账）。
            AssistantConsentStore.setCardRev(AssistantConsentStore.latestCardRev)
        }
        #endif
        let router = AppRouter(onboarding: RootComposition.initialOnboarding(
            completedAt: StreetSettings.onboardingCompletedAt, screen: V7LaunchOptions.screen))
        let keeper = KeeperBridge(presentsAsAvailable: V7LaunchOptions.isMockupFixture)
        RootComposition.wire(router: router, keeper: keeper, context: SharedModelContainer.shared.container.mainContext)
        _router = State(initialValue: router)
        _keeper = State(initialValue: keeper)
        // 姿态探针装在树外一个看不见的窗口里（不挂在 SwiftUI 的树上：手机的树要和改前字面一样，见 `STPostureProbeWindow` 文件头）。
        // 这里只建安装器、开始听场景通知；装不装由场景连上后的闸定（`STPostureGate`）：普通 iPhone 上不建窗口、不跑探针，`layout` 一直是手机。
        let layout = STLayoutModel()
        STPostureProbeWindow.install(model: layout)
        _layout = State(initialValue: layout)
    }

    var body: some Scene {
        WindowGroup {
            RootComposition(layout: layout)
                .environment(router)
                .environment(keeper)
                .environment(SubscriptionCenter.shared)          // 第三轮 S0：订阅（视图读快照、发动作；契约 SUB-CONTRACT.md §5）
                .preferredColorScheme(Self.launchColorScheme)
                .onOpenURL { url in
                    router.open(url: url)
                    drainHandoff()
                }
                .task { await startUp() }
                .onChange(of: scenePhase) { _, phase in
                    // 退到后台写一次自动备份（POST-1.0 4.1，RULINGS H5-150 / 题 107，领班按建议先做、等所有者答）：v7 自己的回执 / 规则 / 贴纸那几条写入路径
                    // 不调 `LedgerAutoBackup.write`（`finance/V7/` 下只有 `TransactionManager+Keeper.swift` 一处调它），备份要是只在那些写入点上更新，
                    // 就会落后好几笔；这一次兜住。降级时 `write` 自己第一条守卫就不写（⛔ 不能拿空的内存库覆盖磁盘上最后一份好备份）；夹具的内存库
                    // （`-v7Fixture mockup`）不是用户的账，也不写。只 `write`、不 `flush`：写盘在后台队列上、原子替换，挂起时没写完也只是备份不够新、旧文件完好。
                    if phase == .background {
                        if !SharedModelContainer.shared.isMockupFixture { LedgerAutoBackup.write(context: context) }
                        return
                    }
                    guard phase == .active else { return }
                    keeper.refreshAvailability()
                    drainHandoff()
                    guard StreetMaintenance.hasCompletedFirstRun else { return }
                    Task { await StreetMaintenance.runIfNeeded(context: context) }
                }
                // intent 在同一个进程里举旗（App 已经在前台时）：
                .onChange(of: DraftHandoffRouter.shared.pending) { drainHandoff() }
                .onChange(of: DraftHandoffRouter.shared.pendingQuickAddAt) { drainHandoff() }
                .onChange(of: DraftHandoffRouter.shared.pendingEditAt) { drainHandoff() }
                .onChange(of: WidgetCloseSignal.shared.requestedAt) { drainHandoff() }   // 小组件收摊钮（fix10）
                .onChange(of: NotificationCloseSignal.shared.requestCount) { drainHandoff() }   // 22:00 通知上的「☾ 收摊 · 打日结单」钮（App 已经在跑时）
                .onChange(of: ShortcutsGuideSignal.shared.requestedAt) { drainHandoff() }   // 快捷指令磁贴「Set Up Wallet Logging」
                // 闸门放开（弹层 / 覆盖层收起）时把排着的交接取出来：
                .onChange(of: ShellHandoff.isBusy(router)) { _, busy in if !busy { drainHandoff() } }
        }
        .modelContainer(sharedModelContainer)
    }

    private var context: ModelContext { sharedModelContainer.mainContext }

    /// `-v7Theme dark|light`；没给 = 跟系统（用户决策 7）。
    private static var launchColorScheme: ColorScheme? {
        V7LaunchOptions.prefersDark.map { $0 ? .dark : .light }
    }

    private func startUp() async {
        if let screen = V7LaunchOptions.screen {
            // 实拍 / 调试：引擎先装上（prepare 可能靠事件发章），然后开到那一屏。
            EngineRegistry.installAll()
            // iPhone Duo 的实拍（`-v7DuoWaitPosture 1`）：等样子定了、壳也把排法交给了路由（最多 1 秒）再跑 prepare（契约 §2.2）。手机的实拍不给这个参数。
            if DuoLaunchWait.requested { _ = await DuoLaunchWait.untilSettled(layout: layout, router: router) }
            MockupScreenRegistry.run(id: screen, router: router, context: context)
        }
        #if DEBUG
        // 调试：`-v7OpenURL paylog://…` 启动后走一次深链 —— `simctl openurl` 会先弹系统的「在“Smart Tally”中打开？」，
        // 实拍脚本点不到它。启动参数进 UserDefaults 的参数域，直接按键名读。
        if let raw = UserDefaults.standard.string(forKey: "v7OpenURL"), let url = URL(string: raw) {
            if !router.open(url: url) { print("⚠️ -v7OpenURL 不认识：\(raw)") }
        }
        #endif
        try? await Task.sleep(for: .milliseconds(300))
        EngineRegistry.installAll()
        await StreetMaintenance.runIfNeeded(context: context, force: true)
        drainHandoff()
        #if DEBUG
        // 调试：`-v7DebugCloseNoticeIn <秒>`（夹具模式下才认）= 页面地图 H7（通知）拍图用：让 App 自己排一条真的 22:00 收摊通知、这么多秒后响（会弹通知权限框，
        // 界面测试配方 `pm-h7-close-notice` 点「Allow」）。放在启动维护跑完之后、再等 1.5 秒：维护里的 `schedule22` 和「写了小票」触发的 `scheduleSoon`（去抖 0.3 秒）
        // 都会撤光排着的 `paylog.close.` 开头的通知、还会往同一个标识上排一条日历触发的，排早了就被顶掉。Release 里没有这一段。
        if V7LaunchOptions.isMockupFixture, let seconds = V7LaunchOptions.debugCloseNoticeSeconds {
            try? await Task.sleep(for: .seconds(1.5))
            await NotificationEngine.scheduleDebugCloseNotice(context: context, after: seconds)
        }
        #endif
    }

    private func drainHandoff() {
        // 小组件收摊钮（fix10）：等启动那一趟（`installAll` + 维护）跑完再收，免得收摊事件发出去时发章的处理器还没装上；
        // 冷启动时启动那一趟末尾的 drain 会取到它。先收摊（摆 04），草稿交接见闸门忙会等它收起。
        if StreetMaintenance.hasCompletedFirstRun { ShellHandoff.drainWidgetClose(router: router) }
        // 22:00 通知上的「☾ 收摊 · 打日结单」钮：同一道闸（启动那一趟跑完才取）；冷启动时通知回调先记下「要收哪一天」，启动那一趟末尾的 drain 会取到。
        ShellHandoff.drainNotificationClose(router: router, startupDone: StreetMaintenance.hasCompletedFirstRun)
        ShellHandoff.drain(router: router, bridge: keeper, context: context)
        // 快捷指令磁贴「Set Up Wallet Logging」：在草稿交接之后取；闸门忙（含刚开出来的进店页）或在新手引导里就不取，槽留着等闸门放开
        ShellHandoff.drainShortcutsGuide(router: router)
    }
}
