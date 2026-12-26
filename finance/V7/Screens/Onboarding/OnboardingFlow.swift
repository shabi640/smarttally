//
//  OnboardingFlow.swift
//  finance · v7 屏幕组 U11 —— 新手引导四步的根视图（`RootComposition` 的 onboarding 槽位：`onboarding: { step in OnboardingFlow(step: step) }`）
//
//  引导不是另一棵树（N-NOTES ②）：它是「街区」频道的根页（`router.onboarding != nil` 时壳在街区栈底摆它），所以
//  54 点招牌能真的 `push(.shopPay)`、56 能 `present(.power)`、54 的气泡（`STOverlay.coach(.say)` → `CoachOverlay`）盖在真的掌柜条上。
//  53 / 56 是整页（`.ob`，壳不摆竖栏和掌柜条）；54 / 55 是「真的街区」（`.page`，壳摆竖栏 + 掌柜条）。
//  这里管三件事：按步摆页面；出现时登记路由与 `receiptWritten` 监听（`OnboardingProgress.attach`）；
//  54 的气泡跟着壳的状态摆 / 收（推进店页、开弹层、换频道就收，回来再摆 —— `OnboardingRules.coachAction`）。
//

import SwiftUI
import SwiftData

struct OnboardingFlow: View {
    let step: OnboardingStep

    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @Environment(\.stPane) private var pane

    var body: some View {
        page
            .onAppear {
                OnboardingProgress.attach(router: router, context: context)
                OnboardingProgress.enter(step, router: router)
                syncCoach()
            }
            .onChange(of: step) { old, new in
                OnboardingProgress.leave(old, to: new, router: router, context: context)
                OnboardingProgress.enter(new, router: router)
                syncCoach()
            }
            .onChange(of: coachState) { _, _ in syncCoach() }
    }

    /// 路由的事实 + 这一页读到的格：撑满两格（`stPane.kind == .span`）时 54 的浮动气泡不开（左半那两条说明就是它们，稿图 176）；
    /// Duo 一格带条（外屏 / 分屏，`OnboardingRules.sayBubblesInFlow`）时也不开（两个气泡改成页面里的内容，跟在街下面，`OnboardingSayPage`）；
    /// 竖着拿、掌柜被请到下格看答案时（`router.onboardingKeeperPeek`，稿图 232）上格也是。
    /// 手机和竖着撑满整块屏的那一格读到的两样都是 false，和原来一样。
    private var coachState: OnboardingRules.CoachState {
        var s = OnboardingRules.CoachState(router: router)
        s.spanned = pane.kind == .span
        s.flowBubbles = OnboardingRules.sayBubblesInFlow(pane, keeperPeek: router.onboardingKeeperPeek)
        return s
    }

    @ViewBuilder private var page: some View {
        switch step {
        case .start: OnboardingStartPage()
        case .say: OnboardingSayPage()
        case .close: OnboardingClosePage()
        case .power: OnboardingPowerPage()
        }
    }

    private func syncCoach() {
        switch OnboardingRules.coachAction(coachState) {
        case .show(let s): router.show(.coach(s))
        case .hide: router.hideOverlay()
        case .none: break
        }
    }
}

/// 53 / 56 的整页（kit.css `.ob { position: absolute; inset: 0; padding: 0 16px }` + `.dock { left 16; right 16; bottom 30 }`）：
/// 内容从屏幕顶排（引导条 margin-top 64 从屏幕顶量），能滚；底部大钮钉在离屏幕底 30（稿图坐标，不从 home 条上面量），
/// 内容最后留出钮的位置（30 + 54 + 16），滚到底最后一行露在钮上面。
/// 53 多一块钉在大钮正上方的东西（`pinned`：贴住的价钱行 + 底托，小屏 144 ①，见 `OnboardingStartPage`）：画在滚动内容之上、大钮之下，
/// 竖着排在大钮上面（大钮的位置一点不动）；56 不给（`Pinned == EmptyView`，下面那个 init），页面和原来逐像素一样。
struct OnboardingObPage<Content: View, Dock: View, Pinned: View>: View {
    private let content: Content
    private let dock: Dock
    private let pinned: Pinned
    /// 大钮底托上沿 18 点渐隐能不能画（G4）：56 能画（页面还能往下滑时）；53 不画 —— 它在钮正上方有自己的价钱行底托（144 ①），钮的渐隐会盖到价钱行上。
    private let dockFades: Bool

    /// 页面（ScrollView）还能不能往下滑（大钮底托要不要画上沿渐隐，`STDock(fades:)`）。
    @State private var scrollsDown = false

    init(@ViewBuilder content: () -> Content, @ViewBuilder dock: () -> Dock, @ViewBuilder pinned: () -> Pinned) {
        self.content = content()
        self.dock = dock()
        self.pinned = pinned()
        dockFades = false
    }

    fileprivate init(fadingContent content: () -> Content, dock: () -> Dock, pinned: () -> Pinned) {
        self.content = content()
        self.dock = dock()
        self.pinned = pinned()
        dockFades = true
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            ScrollView(.vertical) {
                STFlow {
                    content
                    Color.clear.frame(height: 30 + 54 + 16)
                }
                .padding(.leading, ST.M.pageLeading)
                .padding(.trailing, ST.M.pageTrailing)
            }
            .scrollIndicators(.hidden)
            .ignoresSafeArea(.container, edges: .top)
            .stScrollsDown($scrollsDown)
            VStack(spacing: 0) {
                pinned
                STDock(fades: dockFades && scrollsDown) { dock }
            }
            .ignoresSafeArea(.container, edges: .bottom)
        }
        .background(ST.Color.page.ignoresSafeArea())
    }
}

extension OnboardingObPage where Pinned == EmptyView {
    init(@ViewBuilder content: () -> Content, @ViewBuilder dock: () -> Dock) {
        self.init(fadingContent: content, dock: dock, pinned: { EmptyView() })
    }
}
