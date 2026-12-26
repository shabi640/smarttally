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
            .onChange(of: OnboardingRules.CoachState(router: router)) { _, _ in syncCoach() }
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
        switch OnboardingRules.coachAction(OnboardingRules.CoachState(router: router)) {
        case .show(let s): router.show(.coach(s))
        case .hide: router.hideOverlay()
        case .none: break
        }
    }
}

/// 53 / 56 的整页（kit.css `.ob { position: absolute; inset: 0; padding: 0 16px }` + `.dock { left 16; right 16; bottom 30 }`）：
/// 内容从屏幕顶排（引导条 margin-top 64 从屏幕顶量），能滚；底部大钮钉在离屏幕底 30（稿图坐标，不从 home 条上面量），
/// 内容最后留出钮的位置（30 + 54 + 16），滚到底最后一行露在钮上面。
struct OnboardingObPage<Content: View, Dock: View>: View {
    private let content: Content
    private let dock: Dock

    init(@ViewBuilder content: () -> Content, @ViewBuilder dock: () -> Dock) {
        self.content = content()
        self.dock = dock()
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
            STDock { dock }
                .ignoresSafeArea(.container, edges: .bottom)
        }
        .background(ST.Color.page.ignoresSafeArea())
    }
}
