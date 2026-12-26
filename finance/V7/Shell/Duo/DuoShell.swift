//
//  DuoShell.swift
//  finance · V7 / Shell / Duo（iPhone Duo 适配 D4 · Duo 的壳，契约 docs/v7/duo/CONTRACT.md §2.4、§3、§4、§5、§6）
//
//  Duo 族（`RootComposition` 里 `layout.family == .duo`）走这个壳，手机族走 `StreetShell`（一字不改）。两个壳在 `RootComposition` 里二选一，
//  族在进程里粘住（§2.2），所以开合、转向、分屏都在同一棵树里。
//
//  一棵固定的树（契约 §5）：下面这些孩子永远在（App 的三个频道栈只增不减：去过才建、建了不拆），样子只改它们的矩形、透明度、能不能点、读屏隐藏
//  和往下传的 `\.stPane`。**摆法全部读 `DuoShellPlan`**（上一轮的纯函数）：这个文件里没有任何「哪一层摆哪、露不露」的判断。
//  孩子的顺序 = 从下往上叠（z 值照 `StreetShell` 的先后：页 < 折痕线 < 去处条 < 竖栏 < foot < 掌柜条 < 条底四格 < 暗幕 < 弹层 < 覆盖层）：
//   ① App 三栈（街区 / 告示 / 账本，各一个 `NavigationStack`）② 掌柜对话（`KeeperHome`）③ 掌柜层（掌柜栈的 `NavigationStack`，透明根）
//   ④ 折痕线 ④′ 账本打不开时钉在掌柜条上面的去处条（`DuoRestoreDockSlot`，2026-12 加，同手机 `StreetShell.chrome` 里 `RestoreDockView` 排在最前；摆不摆全读 `plan.restoreDock`）
//   ⑤ 竖栏（plain / 竖着的上格才画）⑥ foot ⑦ 掌柜条（只有一份，换格是矩形变化）⑦′ 条正下方的小字「内容由 AI 生成」（`DuoAILabel`，2026-11-24 加，
//   摆不摆全读 `plan.aiLabel`，不是新的状态）⑧ 条底四格 ⑨ 条那一列的暗幕（竖条在左的两格才用）⑨′ 左半的暗幕（横着撑满两格时，壳的弹层和覆盖层只盖右半，
//   左半靠它压暗；2026-11-24 选择题 122 = A，摆不摆全读 `plan.spanScrim`）⑩ 壳的弹层宿主 ⑪ 覆盖层。
//  每一层都是具名结构体（类型边界）+ `.duoPane(…)`（这一格的 `\.stPane` + 题 530 起这一格的 `\.stNarrow`，原来是 `.environment(\.stPane, …)`）+ `.duoPlace(plan.<那一层>)`；⛔ 任何一层都不放进 `if`、不用 `.id`、不用 `AnyView`。
//  唯一的 `if` 是 `DuoChannelRoot` / `DuoRailToolsColumn` 里和样子无关的两处（街区频道在引导里 = 引导那一页，同 `StreetShell.root`；条上没有方钮 = 不画）。
//
//  安全区（第 0 轮实测的 B 法）：画布 `.ignoresSafeArea()`（四边、所有区域，键盘也忽略），每一层按「这一层的框贴不贴场景的上 / 下边、和键盘重不重叠」
//  由 `DuoPlace` 用 `.safeAreaPadding` 补回（含键盘那一截，见 `DuoShellPlan.insets`）。壳自己要的「不含键盘的上 / 下安全区」由一个不忽略安全区、
//  但 `.ignoresSafeArea(.keyboard)` 的 `GeometryReader` 读（`DuoSafeReader`）。
//
//  ⚠️ **只有不在导航栈里的层**（掌柜对话、掌柜条、foot、竖栏、条底四格、弹层、覆盖层……）吃得到 `DuoPlace` 补的。**导航栈里的页**（App 三栈、掌柜层）背后是
//  UIKit 的导航控制器：上下、左右、键盘它们拿的都是 UIKit 的**真**安全区 / 键盘区，`DuoPlace` 的 `safeAreaPadding` 进不去
//  （`DuoShellHostTests.restInsetOfEachPageIsMeasured`：补回 0 / 82、量到都是 62 = 本机窗口真顶；真 Duo 上框贴窗口上 / 下边的地方两者相等，所以不用另外处理）。
//  由此两处要照导航栈的脾气写：
//   · 条宽：`STDuoPageChrome` 扣掉 UIKit 已经给的那一份再补，所以真安全区（`\.duoRealInsets`）**只放给导航栈里的层**（`DuoAppStack`、`DuoKeeperLayer`），
//     掌柜对话（不在导航栈里）拿默认的全 0、照旧补满条宽（`DuoShellHostTests.railInsetIsYieldedOnlyOnceInsideNavigationPages`）；
//   · 键盘：`DuoAppStack` 的根页和 `StreetShell.channelStack` 逐字一样写 `.ignoresSafeArea(.keyboard, edges: .bottom)`（导航栈里的页拿的是 UIKit 的真键盘区，
//     `.container` 挡不住；不写右格根页会被键盘压扁）。`DuoKeeperPane`（不在导航栈里）吃的是 `DuoPlace` 补的那一截 `.container`，所以写 `.container`。
//  `safeAreaForTesting`：只给单测。给了就用它、不读 `DuoSafeReader`（单测的窗口根上 `.ignoresSafeArea()`，读不到真的安全区）；生产里恒为 nil。
//
//  类型深度（真机栈 1 MB，模拟器测不出）：
//   · 孩子都是具名结构体，body 里只有 5 个顶层元素（`ForEach`、掌柜对话、掌柜层、两个 `Group`）；
//   · 所有 `onChange` / `task` 拆进三个具名 `ViewModifier`（`DuoArrangementReactions` / `DuoTrackingReactions` / `DuoEventReactions`，每个 body 里不超过 3 个），
//     在 body 上用 `.modifier(A).modifier(B).modifier(C)` 串（`.modifier` 是具体的 `ModifiedContent`，不加 opaque 层）；
//   · `duoPlace(_:)` 的返回类型逐字写（`ModifiedContent<Self, DuoPlace>`）。
//  条底四格 / 竖栏点了：`select(_:)`（四格和竖栏共用）：「掌柜」且两格 ⇒ 让掌柜条拿焦点；点亮着的那一格 ⇒ 回根页；否则 `go`（一格时逐字同 `StreetShell.selectChannel`）。
//

import SwiftUI
import SwiftData
import UIKit

struct DuoShell<Street: View, Board: View, Ledger: View, Keeper: View, Onboarding: View, Destination: View>: View {

    private let layout: STLayoutModel
    private let safeAreaForTesting: EdgeInsets?
    private let street: () -> Street
    private let board: () -> Board
    private let ledger: () -> Ledger
    private let keeper: () -> Keeper
    private let onboarding: (OnboardingStep) -> Onboarding
    private let destination: (STRoute) -> Destination

    @Environment(AppRouter.self) private var router
    @Environment(\.stEnglish) private var en

    /// 去过的 App 频道（它们的栈保持活着，只增不减；只放街区 / 告示 / 账本）。
    @State private var visited: Set<STChannel> = []
    /// 最近一张弹层：关的时候 `router.sheet` 已经是 nil，滑下去那 220ms 还得画它。
    @State private var lastSheet: STSheet?
    /// App 那几个栈上面放的那一个登记处（页面自带的弹层宿主开 / 关往它报，契约 §4）。壳自己的弹层宿主不放进它的环境。
    @State private var openSheets = STOpenSheets()
    /// 每个栈 / 掌柜对话里页面往条上发了几颗方钮（只存个数，四格放不放得下用；不存工具，见 `DuoPageChrome`）。
    @State private var toolCounts: [STChannel: Int] = [:]
    /// 不含键盘的上 / 下安全区（`DuoSafeReader` 读）。
    @State private var safe = EdgeInsets()
    /// 撑满结束时左格滑进来用的横向偏移（契约 §6.5），平时 0。
    @State private var slide: CGFloat = 0
    @FocusState private var barFocused: Bool

    init(layout: STLayoutModel,
         safeAreaForTesting: EdgeInsets? = nil,
         @ViewBuilder street: @escaping () -> Street,
         @ViewBuilder board: @escaping () -> Board,
         @ViewBuilder ledger: @escaping () -> Ledger,
         @ViewBuilder keeper: @escaping () -> Keeper,
         onboarding: @escaping (OnboardingStep) -> Onboarding,
         @ViewBuilder destination: @escaping (STRoute) -> Destination) {
        self.layout = layout
        self.safeAreaForTesting = safeAreaForTesting
        self.street = street
        self.board = board
        self.ledger = ledger
        self.keeper = keeper
        self.onboarding = onboarding
        self.destination = destination
    }

    var body: some View {
        let safeNow = safeAreaForTesting ?? safe
        let plan = makePlan(safeNow)
        let select = selection(plan)
        ZStack {
            DuoSafeReader(safe: $safe)
            DuoCanvas {
                ForEach(visitedApps, id: \.self) { ch in
                    DuoAppStack(channel: ch, street: street, board: board, ledger: ledger, onboarding: onboarding,
                                destination: destination, openSheets: openSheets, realInsets: safeNow,
                                dockReserve: plan.dockReserveApp, onToolCount: { toolCounts[ch] = $0 })
                        .duoPane(plan.appMetrics, narrow: plan.appNarrow, span: plan.spanNarrow)
                        .duoPlace(plan.appStacks[ch] ?? .hidden)
                }
                DuoKeeperPane(keeper: keeper, slide: slide, dockReserve: plan.dockReserveKeeper, onToolCount: { toolCounts[.keeper] = $0 })
                    .duoPane(plan.keeperMetrics, narrow: plan.keeperNarrow)
                    .duoPlace(plan.keeperHome)
                DuoKeeperLayer(destination: destination, openSheets: openSheets, realInsets: safeNow)
                    .duoPane(plan.appMetrics, narrow: plan.appNarrow, span: plan.spanNarrow)
                    .duoPlace(plan.keeperLayer)
                Group {
                    DuoCreaseLine()
                        .duoPlace(plan.crease)
                    // 账本打不开时钉在掌柜条上面的去处条：页面之上、竖栏 / foot / 条之下（同手机 `StreetShell.chrome` 里它排在最前）。
                    DuoRestoreDockSlot(slide: barSlide(plan))
                        .duoPlace(plan.restoreDock)
                    DuoSpineSlot(active: plan.tabsActive, keeperLit: plan.keeperLit, tightEnglish: plan.spineTightEnglish, onSelect: select)
                        .duoPane(plan.appMetrics, narrow: plan.appNarrow)
                        .duoPlace(plan.spine)
                    DuoFootSlot(slide: barSlide(plan))
                        .duoPane(plan.barMetrics, narrow: plan.barNarrow)
                        .duoPlace(plan.foot)
                    DuoKeeperBarSlot(focus: $barFocused, slide: barSlide(plan))
                        .duoPane(plan.barMetrics, narrow: plan.barNarrow)
                        .duoPlace(plan.keeperBar)
                    // 条正下方那行「内容由 AI 生成」：放在条后面（读屏先念条、再念这行字），摆不摆 / 摆哪全读 `plan.aiLabel`。
                    DuoAILabel(lang: AppLanguage.current, slide: barSlide(plan))
                        .duoPlace(plan.aiLabel)
                    DuoRailTabsSlot(active: plan.tabsActive, keeperLit: plan.keeperLit, onSelect: select)
                        .duoPlace(plan.railTabs)
                }
                Group {
                    DuoRailScrim(visible: plan.railScrim.visible)
                        .duoPlace(scrimLayer(plan))
                    // 横着撑满两格时左半另铺的暗幕（壳的弹层 / 覆盖层这时只盖右半）：同样自己带淡入淡出；点它见 `spanScrimTap()`。
                    DuoSpanScrim(visible: plan.spanScrim.visible, onTap: spanScrimTap())
                        .duoPlace(spanScrimLayer(plan))
                    DuoSheetSlot(lastSheet: lastSheet)
                        .duoPane(plan.sheetMetrics, narrow: plan.sheetNarrow)
                        .duoPlace(plan.sheet)
                    DuoOverlaySlot()
                        .duoPane(plan.overlayMetrics, narrow: plan.overlayNarrow)
                        .duoPlace(plan.overlay)
                }
            }
            .ignoresSafeArea()
        }
        .background(ST.Color.page.ignoresSafeArea())
        .modifier(DuoArrangementReactions(layout: layout, barVisible: plan.keeperBar.visible, focus: $barFocused))
        .modifier(DuoTrackingReactions(appChannel: appChannel, focus: $barFocused, visited: $visited, lastSheet: $lastSheet))
        .modifier(DuoEventReactions(keeperWithdrawn: plan.keeperWithdrawn, keeperMaxX: plan.keeperHome.frame.maxX, slide: $slide))
    }

    // MARK: - 算摆法

    /// 摆法表（唯一的摆法来源）。每次 body 重算：路由、键盘、读数、登记处变了都会走到这里。
    private func makePlan(_ safeNow: EdgeInsets) -> DuoShellPlan {
        let facts = DuoRouterFacts.read(router)
        // 条底四格放不放得下用的方钮个数：一格 = 当前频道那一栈（掌柜频道 = 掌柜对话），两格 = App 格的频道（掌柜层显示着时四格本来就不露）。
        let tools = facts.arrangement == .single
            ? (facts.channel == .keeper ? toolCounts[.keeper] : toolCounts[facts.channel])
            : toolCounts[facts.mainChannel]
        return DuoShellPlan.make(DuoShellPlanInputs(
            posture: layout.posture, readings: layout.inputs,
            safeTop: safeNow.top, bottomSafe: safeNow.bottom,
            keyboardTop: STKeyboard.shared.top,
            barKeyboard: DuoBarKeyboard(top: DuoKeyboardFollower.shared.top),
            router: facts, pageSheetsOpen: openSheets.anyOpen, english: en,
            appToolCount: tools ?? 0, degraded: LedgerStoreHealth.isDegraded))
    }

    private var visitedApps: [STChannel] {
        [STChannel.street, .board, .ledger].filter { visited.contains($0) }
    }

    /// App 格此刻显示的频道（一格 = `router.channel`，是 `.keeper` 就不记；两格 = `mainChannel`，⛔ 不读 `router.channel`：契约 §3.2）。
    private var appChannel: STChannel {
        router.arrangement == .single ? router.channel : router.mainChannel
    }

    /// 掌柜条和 foot 在「格 = 掌柜格」时跟着滑进来的偏移（挨着 App 格的条 / 一格时不滑）。
    private func barSlide(_ plan: DuoShellPlan) -> CGFloat {
        plan.barMetrics.kind == .keeper ? slide : 0
    }

    /// 条那一列的暗幕自己带淡入淡出（`DuoRailScrim` 里按 `visible` 动 opacity），所以交给 `duoPlace` 的这一份恒 visible（不然 opacity 一落就 0、淡出被截掉）。
    private func scrimLayer(_ plan: DuoShellPlan) -> DuoLayer {
        var layer = plan.railScrim
        layer.visible = true
        return layer
    }

    /// 左半暗幕同理：淡入淡出由 `DuoSpanScrim` 自己按 `visible` 动，交给 `duoPlace` 的这一份恒 visible；能不能点、读屏藏不藏仍照摆法表（不暗时不接点击）。
    private func spanScrimLayer(_ plan: DuoShellPlan) -> DuoLayer {
        var layer = plan.spanScrim
        layer.visible = true
        return layer
    }

    /// 点左半暗幕：弹层开着 = 和点弹层宿主自己的暗幕一样（`STSheetHost`：`dismissOnScrim` 默认 true ⇒ 关弹层，壳的宿主绑的就是 `router.dismissSheet()`）；
    /// 只有覆盖层时 = 只挡住底下的点按、什么都不做（出票 / 日结单的暗幕本来也不接点击）。
    private func spanScrimTap() -> () -> Void {
        return { [router] in
            if router.sheet != nil { router.dismissSheet() }
        }
    }

    /// 条底四格 / 竖栏点了：「掌柜」且两格 ⇒ 光标落到掌柜条；点亮着的那一格 ⇒ 回根页（两格时掌柜层开着就是退掌柜栈 = 关掉掌柜层）；否则切过去。
    /// 引导里掌柜对话被请到左格看答案时（`onboardingKeeperPeek`，选择题 124 = A），一般亮着的就是「街区」：点它 = 清掉这一眼（回到引导的左右两半），
    /// 再回根页（右格要是压着页，一并退回引导那一页）。人先点去了告示 / 账本再说话时亮着的是那个频道：点它只回根页、答案仍露着，点「街区」才走 `go(.street)` 清掉。
    /// 不在这个状态时 `endOnboardingKeeperPeek()` 什么都不做，行为同原来。
    private func selection(_ plan: DuoShellPlan) -> (STChannel) -> Void {
        let focuses = plan.keeperTabFocuses
        let active = plan.tabsActive
        return { [router] ch in
            if ch == .keeper && focuses {
                router.requestKeeperFocus()
            } else if ch == active {
                if ch == .street { router.endOnboardingKeeperPeek() }
                router.popToRoot()
            } else {
                router.go(ch)
            }
        }
    }
}

// MARK: - 读安全区

/// 不忽略安全区、但 `.ignoresSafeArea(.keyboard)` 的 `GeometryReader`：读不含键盘的上 / 下安全区（契约 §2.1 订正：忽略安全区的 reader 报的恒为 0）。
/// 放在画布外面、和画布同一个框。自己不画东西、不接点击、读屏藏掉。
private struct DuoSafeReader: View {
    @Binding var safe: EdgeInsets

    var body: some View {
        GeometryReader { proxy in
            Color.clear.onChange(of: proxy.safeAreaInsets, initial: true) { _, new in safe = new }
        }
        .ignoresSafeArea(.keyboard)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - 副作用都收在这里

/// 壳的 `onChange` / `task` 拆成三个具名 `ViewModifier`（每个 body 里不超过 3 个：每链一个就多一层 opaque，一条长链的类型深度压不住）。
/// A：排法交给路由 + 掌柜条焦点的请求 / 藏起来放焦点。
private struct DuoArrangementReactions: ViewModifier {
    let layout: STLayoutModel
    let barVisible: Bool
    let focus: FocusState<Bool>.Binding

    @Environment(AppRouter.self) private var router

    func body(content: Content) -> some View {
        content
            // 契约 §3.1：排法只在这一处跟着样子改（`STLayoutModel.arrangement` 在样子换定那一刻才变）。
            .onChange(of: layout.arrangement, initial: true) { _, arrangement in router.setArrangement(arrangement) }
            // 条上点「掌柜」（两格）：掌柜条露着才拿焦点；不论露不露都把请求清回 nil。
            .onChange(of: router.keeperFocusRequest) { _, request in
                guard request != nil else { return }
                if barVisible { focus.wrappedValue = true }
                router.keeperFocusRequest = nil
            }
            // 契约 §5 第 4 条：掌柜条藏起来之前先放掉焦点（条在树里一直在，不放掉的话键盘会对着一个看不见的输入框）。
            .onChange(of: barVisible) { _, visible in
                if !visible { focus.wrappedValue = false }
            }
    }
}

/// B：掌柜条拿到焦点 ⇒ 最后碰的是掌柜格；访问过的频道；最近一张弹层。
private struct DuoTrackingReactions: ViewModifier {
    let appChannel: STChannel
    let focus: FocusState<Bool>.Binding
    @Binding var visited: Set<STChannel>
    @Binding var lastSheet: STSheet?

    @Environment(AppRouter.self) private var router

    func body(content: Content) -> some View {
        content
            .onChange(of: focus.wrappedValue) { _, focused in
                if focused { router.noteTouched(.keeper) }
            }
            // 访问过的频道（只增不减）。
            .onChange(of: appChannel, initial: true) { _, ch in
                if ch != .keeper { visited.insert(ch) }
            }
            .onChange(of: router.sheet) { _, s in if let s { lastSheet = s } }
    }
}

/// C：深链开麦 + 掌柜回来时左格滑进来（撑满结束 / 引导走完）。
private struct DuoEventReactions: ViewModifier {
    /// 横着两格时掌柜对话收起了（`DuoShellPlan.keeperWithdrawn`：撑满两格，或新手引导开着且掌柜没被请来看答案）。
    /// 原来看 `spanned`；引导里压进来的页不再撑满（2026-11-24），但掌柜对话仍收到引导走完，所以改看这一个。
    /// 引导里掌柜被请来看答案（选择题 124 = A）时它变 false ⇒ 左格也从左边滑进来；点回「街区」再变 true 是收起，不滑。
    let keeperWithdrawn: Bool
    let keeperMaxX: CGFloat
    @Binding var slide: CGFloat

    @Environment(AppRouter.self) private var router
    @Environment(KeeperBridge.self) private var bridge
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            // 深链 `keeper?mic=1`（小组件「说一句」）：开麦。⛔ 深链带的字不提交（FX-A · R3-08）：路由只把它放进掌柜条的输入框，等用户自己按发送。（逐字同 `StreetShell`）
            .task(id: router.keeperRequest?.id) {
                guard let request = router.keeperRequest else { return }
                router.keeperRequest = nil
                if request.mic { bridge.toggleListening(router: router) }
            }
            // 掌柜回来了（订阅页关掉 / 引导走完）：左格从左边滑进来变成掌柜（契约 §6.5，200 ms，Reduce Motion 下不滑）。
            .onChange(of: keeperWithdrawn) { old, new in
                guard old, !new, !reduceMotion else { return }
                withTransaction(\.animation, nil) { slide = -keeperMaxX }
                Task { @MainActor in
                    withAnimation(.easeOut(duration: 0.2)) { slide = 0 }
                }
            }
    }
}

// MARK: - 条那几层读的键盘顶（RULINGS G8-7）

/// 壳自己听的键盘顶：交给摆法表、只给条那几层用（`DuoShellPlanInputs.barKeyboard`；两格和一格——外屏、分屏——都给）。
/// 和 `STKeyboard.top` 的两处不同（`STKeyboard` 是手机和弹层用的，一字不动）：
///  ① 同步听（`queue: nil`）：UIKit 发键盘通知、键盘动画起步的同一拍里就改值；`STKeyboard` 听的是 `queue: .main`，排到下一轮主队列才改，条比键盘晚 20–30 ms 起步；
///  ② 改值时按 `DuoShellPlan.keyboardFollowSpring` 走（临界阻尼弹簧），不是 `STKeyboard` 那一份 easeOut（通知给的时长，约 0.4 s）——
///     原来升起时被键盘追上，条整条盖在键盘底下（内屏竖 0.22–0.30 s、横 0.26–0.27 s、外屏 0.27–0.29 s），手机上没有。
/// 顶边的算法逐字同 `STKeyboard`（`keyboardFrameEnd.minY`；键盘高 0 / 收起 = nil），所以静止时两份相等、条停的地方不变。
/// 全 App 一份，第一次读 `shared` 时开始听（只有 `DuoShell` 读，手机族永远不建）。
@Observable @MainActor
final class DuoKeyboardFollower {
    static let shared = DuoKeyboardFollower()

    /// 键盘顶边在那块屏的坐标里的 y；没有键盘 = nil。
    private(set) var top: CGFloat?

    @ObservationIgnored nonisolated(unsafe) private var tokens: [NSObjectProtocol] = []

    private init() {
        top = STKeyboard.shared.top
        let center = NotificationCenter.default
        tokens.append(center.addObserver(forName: UIResponder.keyboardWillChangeFrameNotification, object: nil,
                                         queue: nil) { [weak self] note in
            let end = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue ?? .zero
            let top = Self.top(end: end, screenHeight: (note.object as? UIScreen)?.bounds.height)
            Self.onMain { self?.set(top) }
        })
        tokens.append(center.addObserver(forName: UIResponder.keyboardWillHideNotification, object: nil,
                                         queue: nil) { [weak self] _ in
            Self.onMain { self?.set(nil) }
        })
    }

    /// 同 `STKeyboard`：通知的 object 是键盘所在的那块屏；拿不到就当键盘贴着屏幕底（屏高 = `end.maxY`）。键盘盖住屏幕底 0（实体键盘、收起）= nil。
    nonisolated static func top(end: CGRect, screenHeight: CGFloat?) -> CGFloat? {
        let height = max(0, (screenHeight ?? end.maxY) - end.minY)
        return height > 0 ? end.minY : nil
    }

    /// 键盘通知都在主线程发：就在这一拍里改（不排队）；万一不在主线程，退回排到主队列。
    nonisolated private static func onMain(_ work: @escaping @MainActor () -> Void) {
        if Thread.isMainThread {
            MainActor.assumeIsolated { work() }
        } else {
            DispatchQueue.main.async { work() }
        }
    }

    private func set(_ new: CGFloat?) {
        guard new != top else { return }
        withAnimation(.spring(DuoShellPlan.keyboardFollowSpring)) { top = new }
    }
}

// MARK: - App 三栈

/// 一个 App 频道一个栈（栈在 `AppRouter.paths` 里，切频道各自保留）。同 `StreetShell.channelStack`，页的外框换成 `STDuoPageChrome`。
private struct DuoAppStack<Street: View, Board: View, Ledger: View, Onboarding: View, Destination: View>: View {
    let channel: STChannel
    let street: () -> Street
    let board: () -> Board
    let ledger: () -> Ledger
    let onboarding: (OnboardingStep) -> Onboarding
    let destination: (STRoute) -> Destination
    let openSheets: STOpenSheets
    /// 壳读到的窗口真安全区：导航栈里的页（UIKit 导航控制器）自己已经拿着这一份，`STDuoPageChrome` 让条宽时扣掉它。只放给导航栈里的层。
    let realInsets: EdgeInsets
    /// 去处条出着时根页内容底下多留的高（`plan.dockReserveApp`；平常 0）：只套在根页上（推进去的页拿不到，同 `StreetShell.channelStack` 里的 `RestoreDockReserve`）。
    let dockReserve: CGFloat
    let onToolCount: (Int) -> Void

    @Environment(AppRouter.self) private var router

    var body: some View {
        NavigationStack(path: Binding(get: { router.path(for: channel) },
                                      set: { router.setPath($0, for: channel) })) {
            DuoChannelRoot(channel: channel, street: street, board: board, ledger: ledger, onboarding: onboarding)
                .environment(\.stDockReserve, dockReserve)
                // 根页底下的掌柜条能打字：键盘起来时根页别跟着缩（条自己浮在键盘上）。子页照常避让键盘。
                // 同 `StreetShell.channelStack`，逐字一样：导航栈里的页拿的是 UIKit 的真键盘区（`.keyboard`），不是 `DuoPlace` 补的那一截 `.container`，
                // 所以要写 `.keyboard`（写 `.container` 挡不住，掌柜条打字时右格根页会被压扁）。
                .ignoresSafeArea(.keyboard, edges: .bottom)
                .modifier(STDuoPageChrome())
                .navigationDestination(for: STRoute.self) { route in
                    destination(route)
                        .modifier(STDuoPageChrome())
                }
        }
        .environment(\.duoRealInsets, realInsets)
        .environment(\.stOpenSheets, openSheets)                     // 契约 §4：App 那几个栈上面放的那一个登记处
        .onPreferenceChange(STRailToolsKey.self) { onToolCount($0.count) }   // 只存个数；栈里底下的页也在发（D3a），四格只在根页露，那时栈里只有根页
        .modifier(DuoTouchDown(pane: .main) { router.noteTouched($0) })
    }
}

/// 频道的根页（同 `StreetShell.root`）：街区在引导里 = 引导那一页，否则街区；告示、账本各自的首页。
private struct DuoChannelRoot<Street: View, Board: View, Ledger: View, Onboarding: View>: View {
    let channel: STChannel
    let street: () -> Street
    let board: () -> Board
    let ledger: () -> Ledger
    let onboarding: (OnboardingStep) -> Onboarding

    @Environment(AppRouter.self) private var router

    var body: some View {
        switch channel {
        case .street:
            if let step = router.onboarding { onboarding(step) } else { street() }
        case .board:
            board()
        case .ledger:
            ledger()
        case .keeper:
            Color.clear                       // 掌柜不在 App 三栈里（对话是 `DuoKeeperPane`，栈是 `DuoKeeperLayer`），走不到
        }
    }
}

// MARK: - 掌柜对话 / 掌柜层

/// 掌柜对话（`KeeperHome`）：只有一份，两格时在掌柜格，一格时在 App 列（上面压着掌柜层）。不放进 `NavigationStack`。
private struct DuoKeeperPane<Keeper: View>: View {
    let keeper: () -> Keeper
    let slide: CGFloat
    /// 去处条出着时会话流底下多留的高（`plan.dockReserveKeeper`；平常 0）。
    let dockReserve: CGFloat
    let onToolCount: (Int) -> Void

    @Environment(AppRouter.self) private var router

    var body: some View {
        keeper()
            .environment(\.stDockReserve, dockReserve)
            // 不在导航栈里：吃的是 `DuoPlace` 补的那一截 `.container`（下安全区 + 键盘），根页底边距读 `footHeight`，所以忽略 `.container` 的下边。
            .ignoresSafeArea(.container, edges: .bottom)
            .modifier(STDuoPageChrome())
            .onPreferenceChange(STRailToolsKey.self) { onToolCount($0.count) }
            .modifier(DuoTouchDown(pane: .keeper) { router.noteTouched($0) })
            .offset(x: slide)
    }
}

/// 掌柜栈（两格时压在 App 格上的掌柜带去的页；一格时掌柜频道里压的页）：透明根的 `NavigationStack`（第 0 轮 (ii)：
/// `Color.clear` + 隐藏导航栏 + `.containerBackground(.clear, for: .navigation)`，空路径时看穿下面）。
private struct DuoKeeperLayer<Destination: View>: View {
    let destination: (STRoute) -> Destination
    let openSheets: STOpenSheets
    /// 同 `DuoAppStack.realInsets`（掌柜栈也是导航栈）。
    let realInsets: EdgeInsets

    @Environment(AppRouter.self) private var router

    var body: some View {
        NavigationStack(path: Binding(get: { router.path(for: .keeper) },
                                      set: { router.setPath($0, for: .keeper) })) {
            Color.clear
                .toolbar(.hidden, for: .navigationBar)
                .containerBackground(.clear, for: .navigation)
                .navigationDestination(for: STRoute.self) { route in
                    destination(route)
                        .modifier(STDuoPageChrome())
                }
        }
        .environment(\.duoRealInsets, realInsets)
        .environment(\.stOpenSheets, openSheets)
        .modifier(DuoTouchDown(pane: .main) { router.noteTouched($0) })
    }
}

// MARK: - 折痕线 / 竖栏 / foot / 掌柜条 / 条底四格 / 暗幕

/// 折痕正中那条 2pt 的线（`ST.Color.line`；框由 `plan.crease` 给）。
private struct DuoCreaseLine: View {
    var body: some View {
        Rectangle().fill(ST.Color.line)
    }
}

/// 格里自己画的竖栏（plain、竖着的上格）。同 `StreetShell.chrome` 里竖栏那几行：`.clipped()`（条在安全区里，底色默认往安全区铺）。
private struct DuoSpineSlot: View {
    let active: STChannel
    let keeperLit: Bool
    let tightEnglish: Bool
    let onSelect: (STChannel) -> Void

    var body: some View {
        STSpine(active: active, keeperLit: keeperLit, tightEnglish: tightEnglish, onSelect: onSelect)
            .clipped()
    }
}

/// 账本打不开时钉在掌柜条上面的那一条去处条（同手机 `RestoreDockView`：现成的 `KeeperGoStripView` + `RestoreBackupStrip.model()`，点了到恢复页）。
/// 位置全由框给（`plan.restoreDock`：掌柜条所在那一格的「格顶到去处条下沿」，去处条贴着框的底边，英文折成两行就往上长、下沿不动）；
/// 不摆（没降级、引导里、键盘起来、子页……）时框是 `.hidden`（不露、不接点击、读屏藏掉）。跟着条一起滑（`slide`）。
private struct DuoRestoreDockSlot: View {
    let slide: CGFloat

    var body: some View {
        KeeperGoStripView(model: RestoreBackupStrip.model())
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .accessibilityIdentifier(RestoreDock.identifier)
            .offset(x: slide)
    }
}

/// 掌柜条底下那块页底色（同 `StreetShell.chrome` 里 `STKeeperFoot`；高正好 = `footHeight`）。
private struct DuoFootSlot: View {
    let slide: CGFloat

    var body: some View {
        STKeeperFoot()
            .offset(x: slide)
    }
}

/// 掌柜条（只有一份：从一格的底下挪到掌柜格底下是矩形变化，焦点和字不丢；要藏起来之前先放掉焦点，见 `DuoArrangementReactions`）。
/// 同 `StreetShell.keeperBar` + `StreetShell.chrome` 里条的那几行；位置全由框给（条高由 `stPane.keeperBar.height` 定，和框一样高）。
private struct DuoKeeperBarSlot: View {
    let focus: FocusState<Bool>.Binding
    let slide: CGFloat

    @Environment(AppRouter.self) private var router
    @Environment(KeeperBridge.self) private var bridge
    @Environment(\.modelContext) private var modelContext

    var body: some View {
        let available = bridge.showsAvailable
        STKeeperBar(text: Binding(get: { router.keeperText },
                                  set: { router.keeperText = $0; bridge.userIsTyping() }),
                    placeholder: bridge.placeholder,
                    isListening: bridge.isListening,
                    isEditable: available,
                    isBusy: bridge.isThinking,
                    onSend: send,
                    onMic: { bridge.toggleListening(router: router) },
                    onStop: { bridge.stop() },
                    placeholderWraps: bridge.placeholderWraps,      // 降级那一句允许折行（最多三行），同 `StreetShell.keeperBar`
                    isWarning: bridge.placeholderIsWarning)         // 降级那一句换警示档（黑字，稿图 208 / 233），同 `StreetShell.keeperBar`
            // 掌柜不在：整条不能点（置灰的透明度在下面连影子一起套，稿里没有这个态，壳定 0.5）。
            .disabled(!available)
            .accessibilityHint(available ? "" : KeeperBridge.outLine)
            .focused(focus)                           // 第 0 轮 (a)：壳在条外面套 `.focused`，双向都通
            .clipShape(Rectangle())
            // 掌柜在想时影子从荧光黄换成灰（W7b · 稿图 167，kit.css `.aibar.busy`）；账本没打开（降级那一句）换成橙（题 184-A · 稿图 208 / 233 `.aibar.warn`）。
            // 逐字同 `StreetShell.chrome`：影子颜色走 `STKeeperBar.shadowColor`（在想最优先）。
            .stHardShadow(STKeeperBar.shadowColor(isBusy: bridge.isThinking, isWarning: bridge.placeholderIsWarning), 5)
            .opacity(bridge.showsAvailable ? 1 : 0.5)
            .modifier(DuoTouchDown(pane: .keeper) { router.noteTouched($0) })
            .offset(x: slide)
    }

    private func send() {
        let text = router.keeperText
        Task { await bridge.submit(text, router: router, context: modelContext) }
    }
}

/// 条底四格（亮的是 App 格的频道；两格时「掌柜」也亮）。
private struct DuoRailTabsSlot: View {
    let active: STChannel
    let keeperLit: Bool
    let onSelect: (STChannel) -> Void

    var body: some View {
        STRailTabs(active: active, keeperLit: keeperLit, onSelect: onSelect)
    }
}

/// 竖条在左的两格里，条那一列另铺的暗幕（暗幕盖不到条，条不挨 App 格，契约 §4 dual 一行）。不接点击、读屏藏掉（plan 已给）。
/// 淡入淡出自己带（0.22 秒，Reduce Motion 下不动）：交给 `duoPlace` 的 layer 恒 visible，opacity 在这里按 `visible` 动。
private struct DuoRailScrim: View {
    let visible: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Rectangle()
            .fill(ST.Color.scrim)
            .opacity(visible ? 1 : 0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: visible)
    }
}

/// 横着撑满两格时左半另铺的暗幕（选择题 122 = A）：撑满时壳的弹层宿主和覆盖层只盖右半（折痕右缘到屏右），左半（屏幕左边到折痕右缘）靠它压暗。
/// 颜色 = 弹层宿主 `STSheetHost` 的暗幕和出票 / 日结单 `STPrintedOverlay` 的底（都是 `ST.Color.scrim`，Tokens.swift：rgba(12,12,14,.9) 夜 / .82 昼），
/// 淡入淡出同它们（0.22 秒 easeOut，Reduce Motion 下不动）。点它的意思由壳给（`onTap`）。不暗时 plan 把它设成不接点击、读屏藏掉。
private struct DuoSpanScrim: View {
    let visible: Bool
    let onTap: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Rectangle()
            .fill(ST.Color.scrim)
            .opacity(visible ? 1 : 0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: visible)
            .contentShape(Rectangle())
            .onTapGesture(perform: onTap)
    }
}

// MARK: - 弹层 / 覆盖层

/// 壳的弹层宿主（同 `StreetShell.sheetLayer`）。⛔ 不放进登记处的环境：壳的弹层由 `sheetActive` 管（契约 §4）。
private struct DuoSheetSlot: View {
    let lastSheet: STSheet?

    @Environment(AppRouter.self) private var router

    var body: some View {
        STSheetHost(isPresented: Binding(get: { router.sheet != nil },
                                         set: { if !$0 { router.dismissSheet() } })) {
            if let s = router.sheet ?? lastSheet {
                SheetDestinations.view(for: s)
            }
        }
        .modifier(DuoTouchDown(pane: router.sheetPane) { router.noteTouched($0) })
    }
}

/// 覆盖层（出票 / 日结单 / 订上了 / 引导气泡；同 `StreetShell.overlayLayer`，淡入淡出同 220ms）。
private struct DuoOverlaySlot: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let o = router.overlay {
                OverlayDestinations.view(for: o)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: router.overlay)
    }
}
