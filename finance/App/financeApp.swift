//
//  financeApp.swift
//  finance · v7 App 入口（P1-N，简报 N-shell 1）
//
//  · 容器：`SharedModelContainer.shared.container`（唯一入口；`-v7Fixture mockup` 时它自己是内存库 + 稿图数据）。
//  · 根视图：`RootComposition`（四个频道 + 新手引导的槽位，总控维护）；`AppRouter` / `KeeperBridge` / `SubscriptionCenter` 从环境里拿。
//  · 启动参数：`-v7Theme dark|light` → `.preferredColorScheme`；`-v7Lang` 已由 `AppLanguage.launchOverride` 处理；
//    `-v7Screen <id>` → 壳出现后查 `MockupScreenRegistry` 执行 prepare（找不到就停在街区）；`-v7Now` 在 `StreetClock` 里。
//  · 首帧之后才干重活（用户决策 17「打开的瞬间别卡」）：`.task` 里先等 300ms，再 `EngineRegistry.installAll()` +
//    `StreetMaintenance.runIfNeeded`；回到前台再跑维护（隔 ≥ 60 秒）。
//  · 深链：`.onOpenURL` → `router.open(url:)`（契约 §3）。
//  · 极速记账的交接槽（`DraftHandoffRouter`）：回前台、深链、intent 举旗、弹层收起时各取一次（`ShellHandoff.drain`）。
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
        let router = AppRouter(onboarding: RootComposition.initialOnboarding(
            completedAt: StreetSettings.onboardingCompletedAt, screen: V7LaunchOptions.screen))
        let keeper = KeeperBridge(presentsAsAvailable: V7LaunchOptions.isMockupFixture)
        RootComposition.wire(router: router, keeper: keeper, context: SharedModelContainer.shared.container.mainContext)
        _router = State(initialValue: router)
        _keeper = State(initialValue: keeper)
    }

    var body: some Scene {
        WindowGroup {
            RootComposition()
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
    }

    private func drainHandoff() {
        // 小组件收摊钮（fix10）：等启动那一趟（`installAll` + 维护）跑完再收，免得收摊事件发出去时发章的处理器还没装上；
        // 冷启动时启动那一趟末尾的 drain 会取到它。先收摊（摆 04），草稿交接见闸门忙会等它收起。
        if StreetMaintenance.hasCompletedFirstRun { ShellHandoff.drainWidgetClose(router: router) }
        ShellHandoff.drain(router: router, bridge: keeper, context: context)
        // 快捷指令磁贴「Set Up Wallet Logging」：在草稿交接之后取；闸门忙（含刚开出来的进店页）或在新手引导里就不取，槽留着等闸门放开
        ShellHandoff.drainShortcutsGuide(router: router)
    }
}
