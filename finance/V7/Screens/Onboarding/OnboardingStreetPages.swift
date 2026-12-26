//
//  OnboardingStreetPages.swift
//  finance · v7 屏幕组 U11 —— 54 记第一笔（2 / 4）· 55 收摊（3 / 4）：「真的街区」那两步（`.page`，壳摆竖栏 + 掌柜条）
//
//  54（screens.html `54-ob-say`）：GUIDE · 2 / 4 · 记第一笔 · 跳过 → 今天块（第一天：£0 · 还没有小票 · 0 个章 · 还没开张 ·
//      记一张小票，那家店的灯就亮 · 不用设任何东西）→ 真的街（U1 的 `StreetHomeModel` + `STStreetScroller`：八家虚线店 + 钱庄 + 牌子）。
//      两个气泡不在这一页上：`STOverlay.coach(.say)` → `CoachOverlay`（盖在真的掌柜条那一层上面，`OnboardingFlow` 跟着状态摆 / 收）；
//      这一页只把街的底边报给气泡（`OnboardingCoachAnchors`）。点招牌 = 真的进店（`.shopPay`）；付完 `receiptWritten` ⇒ 第 3 步。
//  55（screens.html `55-ob-close`）：GUIDE · 3 / 4 · 晚上收摊 · 跳过 → 今天块（真数据：£4.60 · 1 张小票 · 1 个章 · 营业中 ·
//      大钮「收摊 · 打日结单」· 第一张 · 咖啡铺亮了 · 22:00–24:00 这儿多一个大钮）→ 气泡 ③（文档流，指着大钮）→ 示例日结单 →
//      开关「22:00 收摊提醒」→（简报）「下一步」。
//      · 大钮：引导里允许白天收（简报）—— 真的收今天（`StreetActions.closeDay`：写日结单 + 封、打出 04），再进第 4 步；今天收过了就不给钮。
//      · 气泡 / 下一步 → 第 4 步（UI-SPEC §3.13「「收摊」/ 气泡 → 56」）。
//      · 开关：`OnboardingProgress.setReminder`（写设置 + `settingsChanged`；打开时要通知权限）。
//

import SwiftUI
import Combine
import SwiftData

// MARK: - 54 记第一笔

struct OnboardingSayPage: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context

    @State private var model: OnboardingSayModel?

    var body: some View {
        STPage {
            STGuideBar(step: OnboardingStep.say.rawValue, total: OnboardingStep.allCases.count,
                       title: OnboardingCopy.guideTitle(.say),
                       onSkip: { OnboardingProgress.leaveGuide(router: router, context: context) })
            if let model { street(model) }
        }
        .onAppear { reload() }
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave).receive(on: RunLoop.main)) { _ in reload() }
    }

    @ViewBuilder
    private func street(_ m: OnboardingSayModel) -> some View {
        let t = m.today
        STTodayBlock(big: t.big, bigPlaceholder: t.placeholder, n: t.n, stampsLine: t.stampsLine, stamps: t.stamps,
                     capL: t.capL, capR: t.capR) {
            STTag(t.tag.text(), style: OnboardingTodayTag.style(t.tag))
        }
        STStreetScroller(shops: m.shops, decorations: m.decorations, focusShopID: m.focusShopID,
                         onTapShop: { tapShop($0) },
                         onTapSky: { router.push(.items) },
                         onTapPlaque: { router.push(.items) })
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { bottom in
                OnboardingCoachAnchors.shared.streetBottom = bottom
            }
            .stMargin(top: 26)      // STStreetScroller 自带的 .street 外边距（包了一层之后显式写一遍）
    }

    /// 点招牌 = 真的进店（同街区：钱庄 → 20 借还，其余 → 06 进店）。
    private func tapShop(_ shop: STShopFrontModel) {
        if shop.id == StreetHomeModel.bankShopID {
            router.push(.bank(.ious))
        } else if let id = UUID(uuidString: shop.id) {
            router.push(.shopPay(shopID: id, draft: nil))
        }
    }

    private func reload() {
        let fresh = OnboardingSayModel.load(context: context)
        if fresh != model { model = fresh }
    }
}

// MARK: - 55 收摊

struct OnboardingClosePage: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context

    @State private var model: OnboardingCloseModel?

    var body: some View {
        STPage {
            STGuideBar(step: OnboardingStep.close.rawValue, total: OnboardingStep.allCases.count,
                       title: OnboardingCopy.guideTitle(.close),
                       onSkip: { OnboardingProgress.leaveGuide(router: router, context: context) })
            if let model { content(model) }
        }
        .onAppear { reload() }
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave).receive(on: RunLoop.main)) { _ in reload() }
    }

    @ViewBuilder
    private func content(_ m: OnboardingCloseModel) -> some View {
        let t = m.today
        let bubble = OnboardingCopy.closeBubble()
        let row = OnboardingCopy.reminderRow()
        STTodayBlock(big: t.big, bigPlaceholder: t.placeholder, n: t.n, stampsLine: t.stampsLine, stamps: t.stamps,
                     capL: STStripPart(t.capL), capR: STStripPart(t.capR), button: t.button, buttonIcon: "moon",
                     onButton: closeToday) {
            STTag(t.tag.text(), style: OnboardingTodayTag.style(t.tag))
        }
        STCoachBubble(bubble.text, bold: bubble.bold, direction: .up, number: 3, flow: true)
            .contentShape(Rectangle())
            .onTapGesture { next() }
            .accessibilityAddTraits(.isButton)
            .stMargin(top: 22)      // .coach.flow { margin: 22px 6px 0 0 }（包了点按之后显式写一遍；右 6 在组件里）
        OnboardingSampleSlip(sample: m.sample)
        STList {
            STListRow(label: row.label, small: row.small, toggle: reminderBinding)
        }
        STButton(OnboardingCopy.next(), style: .lime, expand: true) { next() }
            .stMargin(top: 16)
    }

    private var reminderBinding: Binding<Bool> {
        Binding(get: { model?.reminderOn ?? StreetSettings.closeReminderOn },
                set: { on in
                    model?.reminderOn = on
                    Task { await OnboardingProgress.setReminder(on, context: context) }
                })
    }

    /// 大钮：真的收今天（引导里允许白天收），打出日结单（04 盖在上面），再进第 4 步。收不了（写库失败）就留在这一步。
    private func closeToday() {
        guard let m = model else { return }
        let outcome = StreetActions.closeDay(dayKey: m.todayKey, router: router, context: context)
        guard outcome.hasSlip else { return }
        next()
    }

    private func next() {
        OnboardingProgress.next(router: router, context: context)
    }

    private func reload() {
        let fresh = OnboardingCloseModel.load(context: context)
        if fresh != model { model = fresh }
    }
}

/// 55 的示例日结单（`STReceipt`）：还没收 = 今晚收了的样子（底下那行灰字「第 1 封 · SAMPLE」，简报「灰字 SAMPLE」）；今天收过了 = 那一张。
private struct OnboardingSampleSlip: View {
    let sample: OnboardingCloseModel.Sample

    var body: some View {
        STReceipt(head: sample.head, headR: sample.headR, lines: sample.lines.map { ($0.k, $0.v) },
                  total: (sample.totalLabel, sample.totalValue), stamp: sample.stamp, stampLime: true,
                  meta: [(sample.metaL, sample.metaR)])
    }
}

/// 今天块右上标签的颜色（同街区 `StreetHome.tagStyle`）。
enum OnboardingTodayTag {
    static func style(_ tag: StreetCopy.TodayTag) -> STTag.Style {
        switch tag {
        case .open: return .lime
        case .notClosed: return .orange
        case .closed, .notOpenYet: return .paper
        }
    }
}
