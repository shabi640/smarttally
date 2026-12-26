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
//  · 要碰库的三件（小组件收摊钮的收今天、22:00 收摊通知钮的收那一天、`mock/<id>` 跑屏幕的 prepare）走可注入的 `effects`，壳在启动时注入 `.live(context:)`，
//    单测注入假的 —— 路由本身不持有 ModelContext。
//    ⛔ 深链本身不写库（AI 接口批 fix10）：`paylog://close` 只回街区根页；`mock/<id>` 只在夹具 / DEBUG 下跑（`MockupScreenRegistry.isAllowed`）。
//
//  两格语义（iPhone Duo · 单元 D2，契约 `docs/v7/duo/CONTRACT.md` §3）：
//  · `arrangement` 默认 `.single`（普通 iPhone、Duo 的外屏 / 分屏 / 兜底），只有 Duo 的壳在内屏摆成两格时调 `setArrangement(.dual)`。
//    ⛔ `.single` 下每个方法、每个状态都与 D2 之前逐字相同（RULINGS G3-1）：新状态一格时只多记 `mainChannel` / `sheetPane` 两样（没人读）。
//  · 两格时 `channel` 读出来永远是「App 格此刻显示的那一栈」：掌柜层显示着（`paths[.keeper]` 非空）或这一拍预约了掌柜栈 ⇒ `.keeper`，否则 `mainChannel`。
//    所以页面里现有的 `router.channel` / `router.path` 全都自然指 App 格。
//  · 新类型（`STArrangement` / `STPaneRole` / `STSheet.preferredPane`）与「掌柜格里有没付的草稿卡」判据在 `AppRouterDuo.swift`；
//    姿态类型（`STLayoutModel` 等）归 D1 的文件。
//  · 存储属性与碰它们的方法都留在这个文件（`@Observable` 的存储属性只能在类体里，`private` 的又不能给别的文件的 extension 用）。
//  · 引导里请掌柜到左格（2026-11-24 选择题 124 = A）：`onboardingKeeperPeek` 只在两格 + 引导开着时写（`showKeeperChat()`、往掌柜格开弹层），一格恒 false。
//


import Foundation
import Observation
import SwiftData

@Observable @MainActor
final class AppRouter {

    // MARK: - 状态（契约 §3）

    /// 一格时的频道（D2 之前的 `channel` 存储，改名；两格时不读它）。读 `channel`。
    private var singleChannel: STChannel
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

    // MARK: - 两格（iPhone Duo · D2；`arrangement == .single` 时除 `mainChannel` / `sheetPane` 外一概不写，见文件头）

    /// 现在是一格还是两格。只有 `setArrangement(_:)` 改。
    private(set) var arrangement: STArrangement = .single
    /// App 格的频道，永远不是 `.keeper`。**一格时也记**（存储的频道每次被设成非掌柜频道就跟着更新）：合 → 开时右格回到上一次的频道。
    private(set) var mainChannel: STChannel
    /// 两格时最后碰的是哪一格（只在两格时写；只给「两格 → 一格」换算用）。
    private(set) var lastTouched: STPaneRole = .main
    /// 现在这张（或排着队的那张）弹层开在哪一格。`dismissSheet` 不改它（弹层滑下去那 0.22 秒壳还要知道它在哪一格画）。
    private(set) var sheetPane: STPaneRole = .main
    /// 壳看见就让掌柜条拿焦点并自己清成 nil（同 `keeperRequest`）。两格时条上点「掌柜」写它。
    var keeperFocusRequest: UUID?
    /// 两格时 `go(.keeper)` 设的「这一拍里接下来的 push / path 写进掌柜栈」。这一拍结束（`reserveKeeperStack` 起的任务）自己清。
    /// 要被观察（别加 `@ObservationIgnored`）：`channel` 读它。只有路由自己写；`private(set)` 是让单测读得到号、好构造「旧的到期在新的之后才跑」的时序。
    private(set) var keeperStackReservation: UUID?
    /// 「先关再开」里排着队那张弹层要开在哪一格（`commitPendingSheet` 开出来时写进 `sheetPane`）。
    @ObservationIgnored private var pendingSheetPane: STPaneRole = .main
    /// 两格 + 新手引导开着：引导里掌柜说了问句（答案要看）、或掌柜开了确认小票，掌柜对话被「请」到左格露出来（所有者 2026-11-24 选择题 124 = A，照手机：
    /// 手机上答案把人带去掌柜页、点「街区」回到引导）。壳看它：引导页不撑满、掌柜对话露在左格、掌柜条回到掌柜格底下（`DuoShellPlan.peeksKeeper`）。
    /// ⛔ **只在两格时写**（一格恒 false，手机逐字不变）。写：`showKeeperChat()`、往掌柜格开弹层（`present(_:in:)` 落到 `.keeper`）。
    /// 清：两格时 `go` / 深链换到非掌柜频道（掌柜格开着弹层时不清，见 `endOnboardingKeeperPeekOnChannelSwitch`）、引导换步 / 走完 / 跳过 / 重新开始、`setArrangement(.single)`、壳里点亮着的「街区」（`endOnboardingKeeperPeek()`）。
    private(set) var onboardingKeeperPeek: Bool = false

    /// 引导第 2 步的两只气泡在放大显示的 320 上一只一只出（题 619 A · 岔路 2）：第一只点掉了没有。平时的屏两只一起出，不读它。
    /// 清：引导换步 / 走完 / 跳过 / 重新开始。
    private(set) var onboardingSayFirstDone = false

    /// 点了第一只气泡：收起它，出第二只。
    func dismissFirstSayBubble() { onboardingSayFirstDone = true }

    /// 碰库的三件事（小组件收摊钮的收今天 / 通知收摊钮的收那一天 / 跑 mock 屏）。壳启动时注入 `.live(context:)`。
    @ObservationIgnored var effects: AppRouterEffects = .none
    /// 「先关再开」中间等多久：弹层滑动动画的时长（STSheetHost 的 easeOut 0.22s）。单测可改。
    @ObservationIgnored var sheetSwapDelay: Duration = .milliseconds(220)
    @ObservationIgnored private var sheetSwapTask: Task<Void, Never>?

    init(channel: STChannel = .street, onboarding: OnboardingStep? = nil) {
        self.singleChannel = channel
        self.mainChannel = channel == .keeper ? .street : channel
        self.onboarding = onboarding
    }

    // MARK: - 频道与栈

    /// 当前频道（契约 §3）。一格 = 存储的那个频道；两格 = App 格此刻显示的那一栈所属的频道（掌柜层显示着 / 这一拍预约了掌柜栈 ⇒ `.keeper`，否则 `mainChannel`）。
    /// ⚠️ 一格那一支只读 `arrangement` 和 `singleChannel`（别在这里多读别的状态：一格时多一条观察依赖就是多刷新）。
    var channel: STChannel {
        switch arrangement {
        case .single:
            return singleChannel
        case .dual:
            return (keeperStackReservation != nil || keeperLayerShown) ? .keeper : mainChannel
        }
    }

    /// 当前频道的 push 栈（契约 §3 的 `path`）。两格时 = App 格显示的那一栈（预约了掌柜栈时是掌柜栈）。
    var path: [STRoute] {
        get { paths[channel] ?? [] }
        set { paths[channel] = newValue }
    }

    func path(for channel: STChannel) -> [STRoute] { paths[channel] ?? [] }

    /// 给 `NavigationStack(path:)` 的写回（系统的返回手势会走这里）。一格两格都照旧只写指定的那一栈。
    func setPath(_ routes: [STRoute], for channel: STChannel) {
        paths[channel] = routes
    }

    /// 掌柜层（两格时压在 App 格上显示的掌柜带去的页）显示着没有。派生的：两格时掌柜栈非空 ⇔ 层显示着
    /// （两格时点别的频道会清掉掌柜栈 —— 用户裁定 Q1 = A —— 所以「层收起了、栈里还藏着页」这一种不会出现，两者永远一致）。一格恒 false。
    var keeperLayerShown: Bool {
        arrangement == .dual && !path(for: .keeper).isEmpty
    }

    /// 掌柜的对话（`KeeperHome` 的会话流）现在看得见没有。一格 = 在掌柜频道的根页（逐字是 `KeeperHome` 里原来那个判据）；两格恒 true（对话常驻掌柜格）。
    var keeperChatVisible: Bool {
        switch arrangement {
        case .single: return channel == .keeper && path(for: .keeper).isEmpty
        case .dual: return true
        }
    }

    /// 用户眼前是不是正摆着掌柜频道（一格 = `channel == .keeper`，不管栈空不空；两格恒 true）。
    /// 比 `keeperChatVisible` 宽一档：`KeeperBridge.apply` 原来的判据是 `channel != .keeper`，一格时掌柜栈上压着页也算「在掌柜频道」，不能换成 `!keeperChatVisible`。
    var keeperChannelInFront: Bool {
        switch arrangement {
        case .single: return channel == .keeper
        case .dual: return true
        }
    }

    /// 换频道；各频道的栈原样保留。
    /// 两格：`go(.keeper)` 只预约「这一拍里接下来的 push / path 写进掌柜栈」，右格什么都不挪；`go(别的)` 换 App 格的频道、关掉掌柜带去的页（Q1 = A）。
    func go(_ channel: STChannel) {
        switch arrangement {
        case .single:
            self.singleChannel = channel
            if channel != .keeper { mainChannel = channel }
        case .dual:
            if channel == .keeper {
                reserveKeeperStack()
                lastTouched = .keeper
            } else {
                mainChannel = channel
                paths[.keeper] = []
                clearKeeperReservation()
                lastTouched = .main
                endOnboardingKeeperPeekOnChannelSwitch()
            }
        }
    }

    /// 两格：设一个新的预约，并安排「这一拍结束」清掉它（清之前比对号，只清自己设的那一个，旧的到期不会把新的清掉）。
    private func reserveKeeperStack() {
        let token = UUID()
        keeperStackReservation = token
        Task { @MainActor [weak self] in
            self?.expireKeeperReservation(token)
        }
    }

    /// 某一个预约到期：只清自己设的那一个（现在挂着的号不是它 = 已经被清过或被新的换掉了，什么都不做）。「这一拍结束」的任务调它；单测直接调来构造时序。
    func expireKeeperReservation(_ token: UUID) {
        guard keeperStackReservation == token else { return }
        keeperStackReservation = nil
    }

    private func clearKeeperReservation() {
        if keeperStackReservation != nil { keeperStackReservation = nil }
    }

    /// 回到掌柜的对话。一格 = `go(.keeper); popToRoot()`（逐字是 D2 之前各处手写的那两行）；
    /// 两格 = 只记最后碰的是掌柜格，右格不动（对话本来就在左格；右格开着掌柜带去的页时也不动 —— Q2 = A）。
    func showKeeperChat() {
        switch arrangement {
        case .single:
            go(.keeper)
            popToRoot()
        case .dual:
            lastTouched = .keeper
            beginOnboardingKeeperPeek()         // 引导里：把掌柜对话请到左格看答案（选择题 124 = A；不在引导里什么都不做）
        }
    }

    /// 两格 + 引导开着时，把掌柜对话请到左格（`onboardingKeeperPeek` 置真）。一格 / 不在引导里什么都不做。
    private func beginOnboardingKeeperPeek() {
        guard arrangement == .dual, onboarding != nil, !onboardingKeeperPeek else { return }
        onboardingKeeperPeek = true
    }

    /// 清掉「引导里掌柜对话被请到左格」（回到引导的左右两半）。壳里点亮着的「街区」也调它。一格什么都不做（一格时它恒为 false）。
    func endOnboardingKeeperPeek() {
        guard arrangement == .dual, onboardingKeeperPeek else { return }
        onboardingKeeperPeek = false
    }

    /// 两格里换到非掌柜频道（`go` / `reset(to:)`）时清「请来看答案」，**除非此刻掌柜格开着弹层、或排着一张要开在掌柜格的弹层**：
    /// 这时左格要留着掌柜对话和那张确认小票（右格照常换频道），不然小票会开在已经收起的左格上（只剩暗幕和面板）。
    /// 哪一格：有 `sheet` 看 `sheetPane`，只有排队那张看 `pendingSheetPane`（排队时 `sheetPane` 还是上一张的；两者不会同时非 nil）。
    /// 别的清法（换步、走完 / 跳过、重新开始、换到一格、点「街区」）照旧，不看弹层。一格 helper 本来就什么都不做。
    private func endOnboardingKeeperPeekOnChannelSwitch() {
        let pane: STPaneRole? = sheet != nil ? sheetPane : (pendingSheet != nil ? pendingSheetPane : nil)
        if pane == .keeper { return }
        endOnboardingKeeperPeek()
    }

    /// 掌柜（对话那一边）带你去的页。一格 = `push(r)`；两格 = 压进掌柜栈、显示掌柜层（开在 App 格，RULINGS G1-3）。
    /// 新手引导里（`onboarding != nil`）= `push(r)`：引导期间掌柜还没出场，右格就是外屏那一格的排法（G3-10）。两格时 `lastTouched` 不动。
    func pushCarried(_ r: STRoute) {
        switch arrangement {
        case .single:
            push(r)
        case .dual:
            if onboarding != nil {
                push(r)
            } else {
                paths[.keeper, default: []].append(r)
            }
        }
    }

    /// 壳的「按下」探测 / 掌柜条拿到焦点时调：最后碰的是哪一格。一格什么都不做。
    func noteTouched(_ pane: STPaneRole) {
        guard arrangement == .dual else { return }
        lastTouched = pane
    }

    /// 两格时条上点「掌柜」：让掌柜条拿焦点。一格什么都不做（一格时点「掌柜」= `go(.keeper)`，壳自己调）。
    func requestKeeperFocus() {
        guard arrangement == .dual else { return }
        keeperFocusRequest = UUID()
        lastTouched = .keeper
    }

    /// Duo 的壳换排法时调（§2.5 去抖之后才调）；同一个值什么都不做。换算见契约 §3.3，所有栈原样（`keeperText` 也不动）。
    func setArrangement(_ a: STArrangement) {
        guard a != arrangement else { return }
        switch a {
        case .dual:
            // 一格 → 两格
            let c = singleChannel
            if c == .keeper {
                // 在对话：对话去掌柜格；掌柜栈有页：外屏那一页去 App 格（掌柜层显示着，栈原样）。
                // 后一种的 `lastTouched = .main`：契约没写；人刚才摸的就是那一页、它去了右格（掌柜层显示着时「两格 → 一格」第 ③ 条压过它）。
                lastTouched = path(for: .keeper).isEmpty ? .keeper : .main
            } else {
                mainChannel = c
                paths[.keeper] = []             // 掌柜栈上藏着的页就此关掉（Q1 = A）
                lastTouched = .main
            }
            arrangement = .dual
            clearKeeperReservation()
        case .single:
            // 两格 → 一格：先算要露哪一格（契约 §3.3 的先后；`arrangement` 还是 `.dual` 时算，`keeperLayerShown` 才读得对）。
            let exposeMain: STChannel = keeperLayerShown ? .keeper : mainChannel
            let target: STChannel
            if overlay != nil {
                target = exposeMain                                              // ① 覆盖层永远在 App 格
            } else if sheet != nil || pendingSheet != nil {
                // ② 弹层在哪一格露哪一格。只有排着队的那张（旧的已关、新的还等 0.22 秒才开）时，合上之后马上开出来的是它 ⇒ 用它的格，
                //    不用 `sheetPane`（那时它还是上一张的）；有 `sheet` 时照旧用 `sheetPane`。
                let pane = sheet != nil ? sheetPane : pendingSheetPane
                target = pane == .keeper ? .keeper : exposeMain
            } else if keeperLayerShown {
                target = .keeper                                                 // ③ 露那一页，返回回到对话（G1-4，不看最后碰的是哪一格）
            } else if lastTouched == .keeper || effects.keeperHasUnpaidDraft() {
                target = .keeper                                                 // ④ 在打字 / 草稿卡没付 ⇒ 露掌柜对话
            } else {
                target = mainChannel                                             // ⑤ 露 App 格
            }
            singleChannel = target
            endOnboardingKeeperPeek()                                            // 一格时它恒为 false（`arrangement` 此刻还是 .dual，helper 才会清）
            arrangement = .single
            clearKeeperReservation()
        }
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

    /// 开弹层。开在哪一格（两格时）照 `s.preferredPane`：只有 `.keeperConfirm` 开在掌柜格，其余都在 App 格。
    func present(_ s: STSheet) {
        present(s, in: s.preferredPane)
    }

    /// 同 `present(_:)`，另外指定这张弹层开在哪一格（两格时壳看 `sheetPane` 画；一格时记下来、没人读）。
    /// ⛔ 这是个重载、不是给 `present(_:)` 加的默认参数 —— 那样 `router.present` 当函数值传的地方类型会变。
    func present(_ s: STSheet, in pane: STPaneRole) {
        overlay = nil
        if pane == .keeper { beginOnboardingKeeperPeek() }   // 引导里往掌柜格开弹层：把掌柜对话请到左格，免得小票开在看不见的格里（一格 / 不在引导里什么都不做）
        if let current = sheet {
            guard current != s else { pendingSheet = nil; return }   // 同一张再开：什么都不变（`sheetPane` 也不改）
            sheet = nil                     // 先关：旧的滑下去
            queue(s, in: pane)
        } else if pendingSheet != nil {
            queue(s, in: pane)              // 上一张还在滑下去：换成最新要开的这张
        } else {
            sheet = s
            sheetPane = pane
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
        sheetPane = pendingSheetPane        // 排着队的那张到这一刻才有「开在哪一格」（旧的滑下去期间 `sheetPane` 还是旧的）
        sheet = next
    }

    private func queue(_ s: STSheet, in pane: STPaneRole) {
        pendingSheet = s
        pendingSheetPane = pane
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
        onboardingSayFirstDone = false
        onboardingReturnChannel = returnChannel
        switch arrangement {
        case .single:
            singleChannel = .street
            mainChannel = .street
            paths[.street] = []
        case .dual:
            // 同一格那几件，再加：掌柜层收起（掌柜栈清空）、没有预约、最后碰的是 App 格。
            mainChannel = .street
            paths[.street] = []
            paths[.keeper] = []
            clearKeeperReservation()
            lastTouched = .main
            endOnboardingKeeperPeek()
        }
    }

    /// 下一步；最后一步之后 = 完成。
    func advanceOnboarding() {
        guard let step = onboarding else { return }
        if let next = step.next {
            onboarding = next
            onboardingSayFirstDone = false
            endOnboardingKeeperPeek()           // 换步：回到引导的左右两半（两格才有；一格什么都不做）
        } else {
            finishOnboarding()
        }
    }

    /// 完成 / 跳过：记下 `onboardingCompletedAt`（已有就不改，「再看一遍」不刷新它），回到街区。
    /// 设置里「再看一遍」开的那一趟（`onboardingReturnChannel`，F10-75）回到设置：换回那个频道（栈没动过，设置还在顶上）；
    /// 设置原来在街区频道的栈上的（进引导时那一栈清掉了）就再推一页设置。
    func finishOnboarding(now: Date = StreetClock.now()) {
        if StreetSettings.onboardingCompletedAt == nil { StreetSettings.onboardingCompletedAt = now }
        if case .coach = overlay { overlay = nil }
        onboarding = nil
        onboardingSayFirstDone = false
        endOnboardingKeeperPeek()               // 走完 / 跳过：引导没了，请来的那一眼也清掉（两格才有；一格什么都不做）
        guard let back = onboardingReturnChannel else { return }
        onboardingReturnChannel = nil
        switch arrangement {
        case .single:
            singleChannel = back
            if back != .keeper { mainChannel = back }
            if paths[back, default: []].last != .settings { paths[back, default: []].append(.settings) }
        case .dual:
            // 两格：设置在掌柜栈上 ⇒ 掌柜层显示设置；在 App 格那几栈上 ⇒ 换回那个频道、掌柜层收起。进引导时掌柜栈清空了，设置要再压一页。
            if back != .keeper {
                mainChannel = back
                paths[.keeper] = []
            }
            if paths[back, default: []].last != .settings { paths[back, default: []].append(.settings) }
        }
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
            // 两格：不 reset，只记最后碰的是掌柜格（右格和各栈都不动，同 Q2 的意思）；一格照旧回掌柜页根。
            if arrangement == .dual { lastTouched = .keeper } else { reset(to: .keeper) }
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
            if power { sheet = .power; sheetPane = STSheet.power.preferredPane }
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

    /// 22:00 收摊通知上的「☾ 收摊 · 打日结单」钮（钮带 `.foreground`，`NotificationEngine.handle` → `NotificationCloseSignal`
    /// → `ShellHandoff.drainNotificationClose`）：整条路照 `closeTodayFromWidget`（收弹层 / 覆盖层、回街区根页 A1、收、摆日结单 04 / A16），
    /// 唯一不同是收哪一天：由那条通知定（`dayKey`，F1-3），不看钟、不看「昨天」的判据 —— 过了 0 点才按 = 收通知那一天（补收），隔了几天才按也一样。
    /// 那天已经收过：不再收（不给封、不震），只把那天的日结单再摆一次；收不了（还没到的日子 / 写库失败）：停在 A1，不摆日结单。
    /// 页面自己托的小弹层（比如 E5）不在这里：`dismissSheet` 收的是壳的那一张。
    func closeDayFromNotification(dayKey: String) {
        dismissSheet()
        overlay = nil
        reset(to: .street)
        if let shown = effects.closeDay(dayKey) { overlay = .dayClosed(dayKey: shown) }
    }

    private func reset(to ch: STChannel) {
        switch arrangement {
        case .single:
            singleChannel = ch
            if ch != .keeper { mainChannel = ch }
            paths[ch] = []
        case .dual:
            if ch == .keeper {
                paths[.keeper] = []
                reserveKeeperStack()            // 好让紧跟着的 `push(.settings)` 落进掌柜栈（掌柜层显示设置）
                lastTouched = .keeper
            } else {
                mainChannel = ch
                paths[ch] = []
                paths[.keeper] = []
                clearKeeperReservation()
                lastTouched = .main
                endOnboardingKeeperPeekOnChannelSwitch()
            }
        }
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

/// 路由要碰库的三件事（可注入：壳注入 `.live(context:)`，单测注入假的）。
struct AppRouterEffects {
    /// 收今天（日历日）。返回该给哪一天的日结单看；收不了、也没收过 ⇒ nil。
    var closeToday: @MainActor () -> String?
    /// `mock/<id>`：跑那一屏的 prepare。注册表里没有 ⇒ false。
    var runMockScreen: @MainActor (String, AppRouter) -> Bool
    /// 收指定的一天（22:00 通知上的「☾ 收摊 · 打日结单」钮：那条通知所属的日历日）。返回该给哪一天的日结单看；收不了 ⇒ nil；
    /// 那天早收过 ⇒ 照样返回那天（只把日结单再摆一次）。
    var closeDay: @MainActor (String) -> String? = { _ in nil }
    /// 掌柜格里有没有还没付的草稿卡（iPhone Duo · D2）。只在「两格 → 一格」那一下问（`setArrangement(.single)` 第 ④ 条）；一格时永远不调。
    var keeperHasUnpaidDraft: @MainActor () -> Bool = { false }

    static let none = AppRouterEffects(closeToday: { nil }, runMockScreen: { _, _ in false })

    /// 真的那一份：收摊走 `DayCloseEngine`，mock 屏走 `MockupScreenRegistry`。
    static func live(context: ModelContext) -> AppRouterEffects {
        AppRouterEffects(
            closeToday: {
                // 小组件收摊钮（App Intent 交接，fix10 起不再是深链 paylog://close）：走街区组的收摊动作（同一天收过就只给看日结单、不震）——U1 提供，总控 11-09 接
                StreetActions.closeTodayForDeepLink(context: context)
            },
            runMockScreen: { id, router in
                MockupScreenRegistry.run(id: id, router: router, context: context)
            },
            closeDay: { dayKey in
                // 22:00 收摊通知上的钮：同一套收摊动作，收的是那条通知所属的那一天（新收的那一下震一下）。
                StreetActions.closeDayForNotification(dayKey: dayKey, context: context)
            },
            keeperHasUnpaidDraft: {
                AppRouterEffects.hasUnpaidDraft(in: KeeperChat.shared)
            })
    }
}
