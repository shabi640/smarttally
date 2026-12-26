//
//  AppRouter.swift
//  finance · v7 导航壳（P1-N，契约 §3）
//
//  壳的全部导航状态：在哪个频道、每个频道各自的 push 栈、底部弹层、覆盖层、掌柜条里的字、新手引导走到第几步。
//  屏幕组拿它：`@Environment(AppRouter.self) private var router`，然后 `router.push(.shop(id))` / `router.present(.limit(shopID:))`
//  / `router.show(.printed(receiptID:))` / `router.pop()`。
//
//  规则（契约 §3 + 简报 N-shell 3）：
//  · `path` 是**当前频道**的栈；切频道（`go`）各自保留，切回来还在原处。
//  · 弹层同一时刻只有一张：`present` 时已有别的弹层 ⇒ 先关（`sheet = nil`，旧的滑下去）、等 `sheetSwapDelay`（= 滑动动画的
//    220ms，简报「底部滑入动画 220ms」）再开新的。同一张再 present 一次什么都不变。
//  · 弹层和覆盖层（打印小票 / 日结单 / 引导气泡）同一时刻只出现一层：`show` 会收掉弹层，`present` 会收掉覆盖层。
//  · 深链 `open(url:)`：先解析（`STDeepLink`），不认识返回 false 且什么都不动；认识的先收掉弹层 / 覆盖层再导航。
//  · 要碰库的两件（小组件收摊钮的收今天、`mock/<id>` 跑屏幕的 prepare）走可注入的 `effects`，壳在启动时注入 `.live(context:)`，
//    单测注入假的 —— 路由本身不持有 ModelContext。
//    ⛔ 深链本身不写库（AI 接口批 fix10）：`paylog://close` 只回街区根页；`mock/<id>` 只在夹具 / DEBUG 下跑（`MockupScreenRegistry.isAllowed`）。
//

import Foundation
import Observation
import SwiftData

@Observable @MainActor
final class AppRouter {

    // MARK: - 状态（契约 §3）

    /// 当前频道。
    private(set) var channel: STChannel
    /// 四个频道各自的 push 栈（切频道时各自保留）。
    private(set) var paths: [STChannel: [STRoute]] = [:]
    /// 现在显示的弹层。改它请用 `present` / `dismissSheet`（要走「先关再开」）。
    private(set) var sheet: STSheet?
    /// 「先关再开」里排着队、等旧弹层滑下去的那一张。
    private(set) var pendingSheet: STSheet?
    /// 现在显示的覆盖层。
    private(set) var overlay: STOverlay?
    /// 掌柜条里的字。
    var keeperText: String = ""

    /// 新手引导走到第几步；nil = 不在引导里（频道「街区」显示街区根页）。见 `startOnboarding` / `finishOnboarding`。
    private(set) var onboarding: OnboardingStep?
    /// 这一趟引导是在设置里「再看一遍」开的：走完 / 跳过之后回到哪个频道（设置在那个频道的栈上；RULINGS F10-75）。
    /// nil = 别的来路（第一次打开、掌柜 / 帮助页里开的）—— 走完照旧回街区。56 的大钮看它写不写「看完了」。
    private(set) var onboardingReturnChannel: STChannel?
    /// 深链 `keeper?…&mic=1` 交给壳的「到掌柜页就开麦」（壳看见就开麦并清掉）。⛔ 深链带的字不在这里（只填 `keeperText`、不自动发，FX-A · R3-08）。
    var keeperRequest: KeeperRequest?
    /// 33 选一家店的结果（`deliverShopPick` 写、打开它的那一页读完 `consumeShopPick`）。
    private(set) var shopPick: STShopPick?

    /// 碰库的两件事（小组件收摊钮的收今天 / 跑 mock 屏）。壳启动时注入 `.live(context:)`。
    @ObservationIgnored var effects: AppRouterEffects = .none
    /// 「先关再开」中间等多久：弹层滑动动画的时长（STSheetHost 的 easeOut 0.22s）。单测可改。
    @ObservationIgnored var sheetSwapDelay: Duration = .milliseconds(220)
    @ObservationIgnored private var sheetSwapTask: Task<Void, Never>?

    init(channel: STChannel = .street, onboarding: OnboardingStep? = nil) {
        self.channel = channel
        self.onboarding = onboarding
    }

    // MARK: - 频道与栈

    /// 当前频道的 push 栈（契约 §3 的 `path`）。
    var path: [STRoute] {
        get { paths[channel] ?? [] }
        set { paths[channel] = newValue }
    }

    func path(for channel: STChannel) -> [STRoute] { paths[channel] ?? [] }

    /// 给 `NavigationStack(path:)` 的写回（系统的返回手势会走这里）。
    func setPath(_ routes: [STRoute], for channel: STChannel) {
        paths[channel] = routes
    }

    /// 换频道；各频道的栈原样保留。
    func go(_ channel: STChannel) {
        self.channel = channel
    }

    func push(_ r: STRoute) {
        path.append(r)
    }

    func pop() {
        guard !path.isEmpty else { return }
        path.removeLast()
    }

    func popToRoot() {
        guard !path.isEmpty else { return }
        path.removeAll()
    }

    /// 现在该不该摆竖栏 + 掌柜条：频道根页（`.page`）摆，带返回头的子页（`.page.full`）不摆；
    /// 25 另一条街虽然是 push 进来的，长相是根页（`STRoute.showsChannelChrome`）；
    /// 街区频道在引导里时按那一步定（54 / 55 摆，53 / 56 整页）。
    var showsChannelChrome: Bool {
        guard let top = path.last else {
            if channel == .street, let step = onboarding { return step.showsShellChrome }
            return true
        }
        return top.showsChannelChrome
    }

    // MARK: - 弹层（同一时刻一张；先关再开）

    func present(_ s: STSheet) {
        overlay = nil
        if let current = sheet {
            guard current != s else { pendingSheet = nil; return }
            sheet = nil                     // 先关：旧的滑下去
            queue(s)
        } else if pendingSheet != nil {
            queue(s)                        // 上一张还在滑下去：换成最新要开的这张
        } else {
            sheet = s
        }
    }

    func dismissSheet() {
        sheetSwapTask?.cancel()
        sheetSwapTask = nil
        pendingSheet = nil
        sheet = nil
    }

    /// 「先关再开」的后半截：旧弹层滑完了，把排队的那张开出来。计时器到点调它；单测直接调。
    func commitPendingSheet() {
        sheetSwapTask?.cancel()
        sheetSwapTask = nil
        guard let next = pendingSheet else { return }
        pendingSheet = nil
        sheet = next
    }

    private func queue(_ s: STSheet) {
        pendingSheet = s
        sheetSwapTask?.cancel()
        let delay = sheetSwapDelay
        sheetSwapTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.commitPendingSheet()
        }
    }

    // MARK: - 覆盖层

    /// 打印小票 / 日结单 / 引导气泡。会收掉弹层（例：50 打这张 → 打出小票，弹层那一步已经做完）。
    func show(_ o: STOverlay) {
        dismissSheet()
        overlay = o
    }

    func hideOverlay() {
        overlay = nil
    }

    // MARK: - 33 选一家店的结果

    /// 弹层「就这家」：把选中的店交回给打开它的那一页，并关掉弹层。
    func deliverShopPick(_ shopID: UUID, for purpose: STShopPickPurpose) {
        shopPick = STShopPick(purpose: purpose, shopID: shopID)
        dismissSheet()
    }

    /// 那一页取走结果（只取自己那一档的；取走即清）。
    func consumeShopPick(for purpose: STShopPickPurpose) -> UUID? {
        guard let pick = shopPick, pick.purpose == purpose else { return nil }
        shopPick = nil
        return pick.shopID
    }

    // MARK: - 新手引导

    /// 进引导（首次打开由 RootComposition 定；16b「新手引导 · 再看一遍」；53–56 的 mock prepare）。回到街区根页。
    /// - Parameter returnChannel: 设置里「再看一遍」开的就传设置所在的频道（F10-75：走完 / 跳过回设置）；别的来路不传。
    func startOnboarding(at step: OnboardingStep = .start, returningTo returnChannel: STChannel? = nil) {
        dismissSheet()
        overlay = nil
        onboarding = step
        onboardingReturnChannel = returnChannel
        channel = .street
        paths[.street] = []
    }

    /// 下一步；最后一步之后 = 完成。
    func advanceOnboarding() {
        guard let step = onboarding else { return }
        if let next = step.next { onboarding = next } else { finishOnboarding() }
    }

    /// 完成 / 跳过：记下 `onboardingCompletedAt`（已有就不改，「再看一遍」不刷新它），回到街区。
    /// 设置里「再看一遍」开的那一趟（`onboardingReturnChannel`，F10-75）回到设置：换回那个频道（栈没动过，设置还在顶上）；
    /// 设置原来在街区频道的栈上的（进引导时那一栈清掉了）就再推一页设置。
    func finishOnboarding(now: Date = StreetClock.now()) {
        if StreetSettings.onboardingCompletedAt == nil { StreetSettings.onboardingCompletedAt = now }
        if case .coach = overlay { overlay = nil }
        onboarding = nil
        guard let back = onboardingReturnChannel else { return }
        onboardingReturnChannel = nil
        channel = back
        if paths[back, default: []].last != .settings { paths[back, default: []].append(.settings) }
    }

    // MARK: - 深链

    /// `paylog://…`（契约 §3 的深链表，解析在 `STDeepLink`）。不认识的返回 false、状态一点不动。
    @discardableResult
    func open(url: URL) -> Bool {
        guard let link = STDeepLink.parse(url) else { return false }
        return open(link)
    }

    @discardableResult
    func open(_ link: STDeepLink) -> Bool {
        if case .mock(let id) = link {
            // mock 屏的 prepare 自己决定开到哪（push / present / show），这里不先收弹层。
            return effects.runMockScreen(id, self)
        }
        dismissSheet()
        overlay = nil
        switch link {
        case .channel(let ch):
            reset(to: ch)
        case .keeper(let say, let mic):
            reset(to: .keeper)
            // ⛔ 深链带来的字只放进掌柜条的输入框，等用户自己按发送（AI 接口批 FX-A · R3-08）：URL 没有来源校验，
            //    网页 / 别的 App 都能打开它；自动发出去 = 替用户说一句话，同意联网时还会连同上下文头出设备。
            //    `mic=1`（小组件「说一句」）照旧开麦 —— 那是用户自己按的小组件，开麦之后说什么由他自己定。
            if let say { keeperText = say }
            if mic { keeperRequest = KeeperRequest(text: "", mic: true) }
        case .shop(let id):
            reset(to: .street)
            push(.shop(id))
        case .pay(let shopID):
            reset(to: .street)
            push(.shopPay(shopID: shopID, draft: nil))
        case .closeToday:
            // ⛔ 不收（AI 接口批 fix10 · 规格 §10 第 2 条）：URL 没有来源校验，任何能打开链接的东西都能触发。
            // 只把人带回街区根页 —— 今天块的「收摊 · 打日结单」在那儿，按不按由他自己。小组件的收摊钮改走 App Intent（`closeTodayFromWidget`）。
            reset(to: .street)
        case .receipt(let id):
            reset(to: .street)
            push(.receipt(id))
        case .bank(let counter):
            reset(to: .street)
            push(.bank(counter))
        case .settings(let power):
            reset(to: .keeper)              // 设置的正门是掌柜页右上的齿轮（UI-SPEC §2）
            push(.settings)
            if power { sheet = .power }
        case .mock:
            break
        }
        return true
    }

    /// 快捷指令 App 里的磁贴「Set Up Wallet Logging」（`OpenShortcutsGuideIntent` → `ShellHandoff.drainShortcutsGuide`）：
    /// 开到 设置 › 快捷指令。设置的正门在掌柜频道（同深链 `.settings` 那一支）⇒ 掌柜频道的栈换成 [设置, 快捷指令]，再切过去；
    /// `focus == .wallet` 时那一页一出现就滚到「刷卡记账」节头。弹层 / 覆盖层 / 新手引导的闸门在 `drainShortcutsGuide` 里看，这里不看。
    func openShortcutsGuide(_ focus: ShortcutsGuideFocus) {
        reset(to: .keeper)
        push(.settings)
        push(.shortcutsGuide(focus))
    }

    /// 小组件「收摊」钮（`CloseTodayFromWidgetIntent` → `ShellHandoff.drainWidgetClose`）：收今天 + 打出 04 日结单
    /// （过了 0 点才按：昨天没收就补收昨天、收过了什么都不做 —— `StreetActions.widgetCloseDayKey`）。
    /// 就是改之前 `paylog://close` 那一套（收弹层 / 覆盖层、回街区根页、收、摆日结单）；那是用户自己在主屏上按的，所以直接收。
    func closeTodayFromWidget() {
        dismissSheet()
        overlay = nil
        reset(to: .street)
        if let dayKey = effects.closeToday() { overlay = .dayClosed(dayKey: dayKey) }
    }

    private func reset(to ch: STChannel) {
        channel = ch
        paths[ch] = []
    }
}

// MARK: - 附属类型

/// 深链 `keeper?mic=1` 带来的一次开麦（每次一个新 id，连着来两次也算两次）。
/// FX-A · R3-08 起深链不再替用户提交：`text` 恒为空（字只进 `keeperText`），这一格留着是为了壳那边的老写法编得过。
struct KeeperRequest: Equatable {
    let id = UUID()
    let text: String
    /// 深链 `mic=1`（小组件「说一句」）：到掌柜页就开麦。
    var mic: Bool = false
}

/// 33 选一家店选中的结果。
struct STShopPick: Equatable {
    let purpose: STShopPickPurpose
    let shopID: UUID
}

/// 路由要碰库的两件事（可注入：壳注入 `.live(context:)`，单测注入假的）。
struct AppRouterEffects {
    /// 收今天（日历日）。返回该给哪一天的日结单看；收不了、也没收过 ⇒ nil。
    var closeToday: @MainActor () -> String?
    /// `mock/<id>`：跑那一屏的 prepare。注册表里没有 ⇒ false。
    var runMockScreen: @MainActor (String, AppRouter) -> Bool

    static let none = AppRouterEffects(closeToday: { nil }, runMockScreen: { _, _ in false })

    /// 真的那一份：收摊走 `DayCloseEngine`，mock 屏走 `MockupScreenRegistry`。
    static func live(context: ModelContext) -> AppRouterEffects {
        AppRouterEffects(
            closeToday: {
                // 小组件收摊钮（App Intent 交接，fix10 起不再是深链 paylog://close）：走街区组的收摊动作（同一天收过就只给看日结单；后台收不响不震）——U1 提供，总控 11-09 接
                StreetActions.closeTodayForDeepLink(context: context)
            },
            runMockScreen: { id, router in
                MockupScreenRegistry.run(id: id, router: router, context: context)
            })
    }
}
