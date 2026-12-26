//
//  OnboardingStreetPages.swift
//  finance · v7 屏幕组 U11 —— 54 记第一笔（2 / 4）· 55 收摊（3 / 4）：「真的街区」那两步（`.page`，壳摆竖栏 + 掌柜条）
//
//  54（screens.html `54-ob-say`）：GUIDE · 2 / 4 · 记第一笔 · 跳过 → 今天块（第一天：£0 · 还没有小票 · 0 个章 · 还没开张 ·
//      记一张小票，那家店的灯就亮 · 不用设任何东西）→ 真的街（U1 的 `StreetHomeModel` + `STStreetScroller`：八家虚线店 + 钱庄 + 牌子）。
//      两个气泡不在这一页上：`STOverlay.coach(.say)` → `CoachOverlay`（盖在真的掌柜条那一层上面，`OnboardingFlow` 跟着状态摆 / 收）；
//      这一页只把街的底边、那一排招牌的顶、今天块的顶报给气泡（`OnboardingCoachAnchors`）。点招牌 = 真的进店（`.shopPay`）；付完 `receiptWritten` ⇒ 第 3 步。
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
    @Environment(\.stPane) private var pane
    /// 放大显示的 320（题 619 A · 岔路 2）。
    @Environment(\.stTight) private var tight

    @State private var model: OnboardingSayModel?
    /// 撑满两格时右半的页眉和街（稿图 176）；只在撑满时读（手机和一格用不到，不多读一遍库）。
    @State private var spanStreet: OnboardingSpanStreet?

    var body: some View {
        content
            .onAppear { reload() }
            .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave).receive(on: RunLoop.main)) { _ in reload() }
            .onChange(of: pane.kind) { _, _ in reload() }
    }

    /// 撑满两格（Duo 内屏横着，`stPane.kind == .span`）走稿图 176 的两半排法，别的是原来的整页（手机、Duo 一格、内屏竖着）。
    /// 状态（`model`、`spanStreet`）在这个结构体身上两支共用；开合换样子时丢的是整页 ScrollView 的滚动位置和街的横向滚动位置
    /// （街重新出现时 `STStreetScroller` 自己按 `focusShopID` 滚回亮着的那家，所以只是回到「亮着的那家在中间」）。
    /// 外屏 ↔ 大屏（一格带条 ↔ 撑满两格）同这一条：丢的只有滚动位置，两个气泡跟着格走（页面里的 ↔ 左半的两条说明）。
    @ViewBuilder private var content: some View {
        if pane.kind == .span {
            spanPage
        } else {
            STPage {
                STGuideBar(step: OnboardingStep.say.rawValue, total: OnboardingStep.allCases.count,
                           title: OnboardingCopy.guideTitle(.say),
                           onSkip: { OnboardingProgress.leaveGuide(router: router, context: context) })
                if let model { street(model) }
                if model != nil { flowBubbles }
            }
        }
    }

    // MARK: 一格带条（外屏 / 分屏）：两个气泡在页面里

    /// 手机上这两个气泡是覆盖层（`STOverlay.coach(.say)` → `CoachOverlay`，浮在固定位置）；外屏比手机矮，两个会叠在一起或压住街，
    /// 所以一格带条时（`OnboardingRules.sayBubblesInFlow`；选择题 123，先按建议 A）改成页面里的内容、跟在街的下面：① 尖角朝上指街，② 尖角朝下指掌柜条
    /// （引导里掌柜被请到左格看答案时条回到左格底下，② 不带尖角，稿图 231 / 232，`OnboardingSayFlowBubble.showsNib`）。
    /// 手机、撑满两格、竖着撑满整块屏时 `bubbles(for:keeperPeek:)` 是空的，这里什么都不摆（手机照旧用覆盖层）；竖着拿、掌柜被请到下格时上格也摆（稿图 232）。
    /// 底部留白：`STPage` 已经 `.padding(.bottom, pane.footHeight)`（读 `stPane`，一格带条的格是壳给的 `STPaneMetrics.Duo.footHeight`），滚到底最后一个气泡的框落在 foot 上面（掌柜条上面）；
    /// ② 朝下的尖角和硬影子伸出框外、foot 是不透明的，所以 ② 的下外边距另留 `OnboardingSpanMetrics.flowKeeperClear`。
    @ViewBuilder private var flowBubbles: some View {
        ForEach(OnboardingSayFlowBubble.bubbles(for: pane, keeperPeek: router.onboardingKeeperPeek), id: \.self) { b in
            let copy = b.copy()
            Button { OnboardingProgress.next(router: router, context: context) } label: {
                STCoachBubble(copy.text, bold: copy.bold, direction: b.direction, number: b.number, flow: true,
                              nib: b.showsNib(keeperPeek: router.onboardingKeeperPeek))
            }
            .buttonStyle(STPressStyle())
            .stMargin(top: b.topMargin, bottom: b.bottomMargin)
        }
    }

    // MARK: 稿图 176（撑满两格）

    /// 左半：顶条 + 两条说明条（点了 = 下一步）+ 小字；右半：「CH·01 街区」页眉 + 今天块 + 真的街。
    /// 手机 54 的两个浮动气泡在这里变成左半这两条（`OnboardingFlow.syncCoach` 撑满时不开 `.coach` 覆盖层）；掌柜条由壳摆在右半底下。
    @ViewBuilder private var spanPage: some View {
        let shop = OnboardingCopy.sayBubbleShopSpan()
        let keeper = OnboardingCopy.sayBubbleKeeperSpan()
        OnboardingSpanScaffold(bottom: .foot) {
            STGuideBar(step: OnboardingStep.say.rawValue, total: OnboardingStep.allCases.count,
                       title: OnboardingCopy.guideTitle(.say),
                       onSkip: { OnboardingProgress.leaveGuide(router: router, context: context) })
            OnboardingSpanBubble(text: shop.text, bold: shop.bold, number: 1,
                                 action: { OnboardingProgress.next(router: router, context: context) })
            OnboardingSpanBubble(text: keeper.text, bold: keeper.bold, number: 2,
                                 action: { OnboardingProgress.next(router: router, context: context) })
            STNote(OnboardingCopy.sayNoteSpan())
                .stMargin(top: OnboardingSpanMetrics.noteTop)
        } right: {
            if let model, let spanStreet { spanRight(model, spanStreet) }
        }
    }

    @ViewBuilder
    private func spanRight(_ m: OnboardingSayModel, _ s: OnboardingSpanStreet) -> some View {
        let t = m.today
        OnboardingSpanHeader(street: s)
        STTodayBlock(big: t.big, bigPlaceholder: t.placeholder, n: t.n, stampsLine: t.stampsLine, stamps: t.stamps,
                     capL: t.capL, capR: t.capR) {
            STTag(t.tag.text(), style: OnboardingTodayTag.style(t.tag))
        }
        OnboardingSpanStreetScroller(street: s)
    }

    @ViewBuilder
    private func street(_ m: OnboardingSayModel) -> some View {
        let t = m.today
        STTodayBlock(big: t.big, bigPlaceholder: t.placeholder, n: t.n, stampsLine: t.stampsLine, stamps: t.stamps,
                     capL: t.capL, capR: t.capR) {
            STTag(t.tag.text(), style: OnboardingTodayTag.style(t.tag))
        }
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { top in
            OnboardingCoachAnchors.shared.todayTop = top
        }
        .stMargin(top: 14)          // STBlackBlock 自带的 .blk 外边距（包了一层之后显式写一遍）
        if showsTightBubble {
            OnboardingSayTightBubble { router.dismissFirstSayBubble() }
        }
        STStreetScroller(shops: m.shops, decorations: m.decorations, focusShopID: m.focusShopID,
                         onTapShop: { tapShop($0) },
                         onTapSky: { router.push(.items) },
                         onTapPlaque: { router.push(.items) },
                         onRowTop: { OnboardingCoachAnchors.shared.shopRowTop = $0 })
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { bottom in
                OnboardingCoachAnchors.shared.streetBottom = bottom
            }
            .stMargin(top: showsTightBubble ? OnboardingSayTightBubble.streetGap : 26)      // STStreetScroller 自带的 .street 外边距（包了一层之后显式写一遍）
    }

    /// 放大显示的 320 上两只气泡一只一只出（题 619 A · 岔路 2）：第一只放进页面里、夹在今天块和招牌之间，招牌往下让。
    private var showsTightBubble: Bool { tight && !router.onboardingSayFirstDone }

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
        guard pane.kind == .span else { return }
        let street = OnboardingSpanStreet.load(context: context)
        if street != spanStreet { spanStreet = street }
    }
}

/// 放大显示的 320 上第 2 步的第一只气泡（文档流，同 55 那只 ③ 的写法）：离今天块 18、离招牌 16、宽 = 栏宽 − 6，箭头朝下指招牌。
private struct OnboardingSayTightBubble: View {
    static let topGap: CGFloat = 18
    static let streetGap: CGFloat = 16

    let onTap: () -> Void

    var body: some View {
        let shop = OnboardingCopy.sayBubbleShop()
        Button(action: onTap) {
            STCoachBubble(shop.text, bold: shop.bold, direction: .down, number: 1, flow: true)
        }
        .buttonStyle(STPressStyle())
        .stMargin(top: Self.topGap)
    }
}

// MARK: - 55 收摊

struct OnboardingClosePage: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @Environment(\.stPane) private var pane

    @State private var model: OnboardingCloseModel?
    /// 撑满两格时右半的页眉和街（稿图 177）；只在撑满时读。
    @State private var spanStreet: OnboardingSpanStreet?

    var body: some View {
        page
            .onAppear { reload() }
            .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave).receive(on: RunLoop.main)) { _ in reload() }
            .onChange(of: pane.kind) { _, _ in reload() }
    }

    /// 撑满两格走稿图 177 的两半排法，别的是原来的整页。状态在这个结构体身上两支共用；
    /// 开合换样子时丢的是整页 ScrollView 的滚动位置和街的横向滚动位置（街回到亮着的那家在中间），这一步内容不长，可以接受。
    @ViewBuilder private var page: some View {
        if pane.kind == .span {
            spanPage
        } else {
            STPage {
                STGuideBar(step: OnboardingStep.close.rawValue, total: OnboardingStep.allCases.count,
                           title: OnboardingCopy.guideTitle(.close),
                           onSkip: { OnboardingProgress.leaveGuide(router: router, context: context) })
                if let model { content(model) }
            }
        }
    }

    // MARK: 稿图 177（撑满两格）

    /// 左半：顶条 + 说明条 ③（点了 = 下一步）+ 示例日结单 + 22:00 开关，「下一步」钮钉在左半最底下；右半：「CH·01 街区」页眉 + 今天块（带「收摊 · 打日结单」）+ 真的街。
    /// 「下一步」钮：手机 55 有这颗钮，所有者选择题 125 = A「177 左半最底下放」（G1-14），同一个动作（`OnboardingProgress.next`）。
    /// 第 ⑤ 轮：原来跟在开关那一行底下（底下空 90–110 点），改钉在左半底下，离底和 175 / 178 的钉底大钮一样（`dockBottom`）；读屏顺序变成左半、右半、钮。
    @ViewBuilder private var spanPage: some View {
        let bubble = OnboardingCopy.closeBubble()
        let row = OnboardingCopy.reminderRow()
        OnboardingSpanScaffold(bottom: .foot, dockHalf: .left) {
            STGuideBar(step: OnboardingStep.close.rawValue, total: OnboardingStep.allCases.count,
                       title: OnboardingCopy.guideTitle(.close),
                       onSkip: { OnboardingProgress.leaveGuide(router: router, context: context) })
            OnboardingSpanBubble(text: bubble.text, bold: bubble.bold, number: 3, action: { next() })
            if let model {
                OnboardingSampleSlip(sample: model.sample)
                    .stMargin(top: OnboardingSpanMetrics.slipTop)
            }
            STList {
                STListRow(label: row.label, small: row.small, toggle: reminderBinding)
            }
        } right: {
            if let model, let spanStreet { spanRight(model, spanStreet) }
        } dock: {
            STButton(OnboardingCopy.next(), style: .lime, expand: true) { next() }
        }
    }

    @ViewBuilder
    private func spanRight(_ m: OnboardingCloseModel, _ s: OnboardingSpanStreet) -> some View {
        let t = m.today
        OnboardingSpanHeader(street: s)
        STTodayBlock(big: t.big, bigPlaceholder: t.placeholder, n: t.n, stampsLine: t.stampsLine, stamps: t.stamps,
                     capL: STStripPart(t.capL), capR: STStripPart(t.capR), button: t.button, buttonIcon: "moon",
                     onButton: closeToday) {
            STTag(t.tag.text(), style: OnboardingTodayTag.style(t.tag))
        }
        OnboardingSpanStreetScroller(street: s)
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
        guard pane.kind == .span else { return }
        let street = OnboardingSpanStreet.load(context: context)
        if street != spanStreet { spanStreet = street }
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
