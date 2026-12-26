//
//  KeeperConsentDock.swift
//  finance · v7 · 掌柜页 · 同意卡的两颗钮一直露出来（D13，题 544 A，所有者 2026-12-15 看图点了头；答复在 1.1-材料/同意卡/答复.md，稿图 88 / 88b / 88c / 238 的 `.cdock`）
//
//  同意卡比可见区高（英文、小屏、大字号）时，卡底那两颗钮看不见，得滑到卡底才点得到。改成：卡底那两颗钮不在可见区里时，
//  同一张纸、同样两颗钮钉在掌柜条上面；钉的位置 = 卡滚到底时卡底停的地方（离屏幕底 `KeeperHome.bottomSpacerHeight` 去掉键盘 = 116），
//  所以滚到卡底时卡上的钮正好盖在钉着的钮上，直接换过去：同一帧把钉着的拿掉、不加动画，不跳，也不会两份同时在。
//  没有新字、没有新零件：钮用 `KeeperConsentFoot.buttonsRow`，纸用 `KeeperConfirmPaperStyle`（多一个「没有上边」），点了走同一个 `answerConsent`。
//
//  条件（`KeeperConsentDock.plan`，纯函数，三样都要满足）：最后一轮里有一张没答的同意卡；卡底 > 钉线；卡顶 < 钉住那条的上沿。
//  另有两样不钉：键盘起着（先收起、收下去后 0.15 秒淡入）；纸（加上渐隐）超过可见区的 1/3（SE 加辅助功能大字号）——这时退回原来的做法，滑到卡底点钮。
//  渐隐高 = 18 × clamp((卡底 − 钉线) / 18, 0, 1)：卡底离钉线不到 18 时跟着变矮，到 0 正好交接，上沿那 18 的渐隐不会在交接那一刻突然没了。
//  往上翻旧记录、卡顶落到条下面：这条 0.15 秒淡出，回来时淡入（减少动态时直接出现 / 消失）；点了任何一颗：卡底变灰字（212），这条同一帧消失。
//  读屏：整条 `accessibilityHidden`（读屏顺序照卡本身：卡上的内容 → 卡底两颗钮 → 输入条；条出现 / 消失都不移动焦点）。
//  「隐私政策」那一行不跟着钉，还留在卡里。
//
//  折叠屏（折叠屏第 ④ 轮）：同一套，只是读这一格的数——底下那块的高读 `\.stPane`（`KeeperHome.footReserve`：Duo 掌柜那一格 104，钉线离格底 108，滚到底时卡底也停在那儿）；
//  顶部安全区只扣盖住这块滚动区的那一截（`KeeperConsentFit.topInset`：竖着掌柜在下格 ⇒ 0）；左右 = 这一格的页边距（同会话流的 `stPagePadding(full: false)`），
//  条那一列由壳在这一格右边让出的安全区让开（钉着的这一层和会话流在同一块安全区里）。手机上这三样的数一个不变。
//
//  类型深度：这一个文件里的视图各只有一层条件（`KeeperConsentDockView` 一个 `if let`、`KeeperConsentDockLayer` 一个 `if plan.buildsLayer`），KeeperHome 的 body 只多一个 `.overlay`。
//

import SwiftUI

/// 什么时候钉、渐隐多高：纯函数，单测直接测（`KeeperConsentDockTests`）。坐标一律是全局坐标（屏幕上的位置）。
enum KeeperConsentDock {
    /// 纸上沿的渐隐高（稿图 `.cdock::before { height: 18px }`）。
    static let fadeHeight: CGFloat = 18
    /// 纸的内边距：上 8（= 卡上钮上面的空 `KeeperConsentType.buttonsTop`）、下 12（= 卡底留白 `KeeperConsentType.paperBottom`），所以钮的位置和卡上的钮一模一样。
    static let paperTop: CGFloat = KeeperConsentType.buttonsTop
    static let paperBottom: CGFloat = KeeperConsentType.paperBottom
    /// 横排时纸的高：上 8 + 钮 42 + 下 12 = 62（还没量到时先用它）。
    static let defaultPaperHeight: CGFloat = paperTop + 42 + paperBottom
    /// 钉着的纸（加渐隐）最高占可见区的多少（1/3）。
    static let maxShareOfVisible: CGFloat = 1.0 / 3.0
    /// 卡底和钉线差这么多以内当作已经到了（浮点余量）。
    static let tolerance: CGFloat = 0.5
    /// 淡入淡出（卡顶落到条下面 / 键盘起落）的时长。
    static let fadeDuration: Double = 0.15

    enum Plan: Equatable {
        /// 不摆：没有没答的卡 / 量不到 / 纸太高（超过可见区的 1/3）/ 卡底已经在钉线上面（交接给卡上的钮）。变成它时同一帧消失、不加动画。
        case hidden
        /// 条件都满足，但卡顶落到条下面、或键盘起着：不画（淡出 / 淡入 0.15 秒）。
        case dimmed
        /// 摆着；`fade` = 上沿渐隐现在多高（0…18）。
        case pinned(fade: CGFloat)

        var isPinned: Bool { if case .pinned = self { return true } else { return false } }
        /// 这一层要不要建出来：只有 `.pinned`。`.hidden`（交接）同一帧拿掉；`.dimmed`（卡顶落到条下面 / 键盘起着）靠 `.transition(.opacity)` 淡出 0.15 秒后也拿掉。
        /// 戊 3b（2026-12-16）：原来 `.hidden` / `.dimmed` 也建、只是透明度 0 + 不接触摸，它的钮照样在无障碍树里、整层盖在卡上自己那两颗钮的位置上，
        /// XCUITest / 读屏摸着找钮时点不到（`isHittable == false`，pm-e11 拍图卡在这里）；S3 里 `button(containing:)` 还会先找到它、不去滚卡。
        var buildsLayer: Bool { isPinned }
        var fade: CGFloat { if case .pinned(let fade) = self { return fade } else { return 0 } }
    }

    /// - cardMinY / cardMaxY：卡现在的上沿 / 下沿（全局坐标；量不到 = nil）；containerMinY / containerHeight：会话流滚动区的位置和高（它忽略了上下安全区，手机上 = 整屏）；
    /// - topInset：顶部安全区（可见区要扣）；keyboard：键盘盖住屏幕底多高；dockReserve：去处条出着时多留的那一截（`RestoreDock.reserve`，同意那条往上让它）；
    /// - paperHeight：纸现在多高（横排 62、上下叠 112，视图量的）；
    /// - pane：这一格的度量（不给 = 手机）：底下那块的高照它算（`KeeperHome.footReserve`），折叠屏那一格和会话流底下那一格读的是同一个数，钉线 = 滚到底时卡底停的地方。
    static func plan(cardMinY: CGFloat?, cardMaxY: CGFloat?, containerMinY: CGFloat?, containerHeight: CGFloat?,
                     topInset: CGFloat, keyboard: CGFloat, dockReserve: CGFloat, paperHeight: CGFloat,
                     pane: STPaneMetrics = .phone) -> Plan {
        guard let cardMinY, let cardMaxY, let containerMinY, let containerHeight,
              cardMinY.isFinite, cardMaxY.isFinite, containerMinY.isFinite, containerHeight.isFinite, containerHeight > 0 else { return .hidden }
        let total = paperHeight + fadeHeight
        // 可见区同 `KeeperConsentFit.plan`：滚动区的高 − 顶部安全区 − 底下那块（foot + 条抬高 + 去处条）；键盘不算（键盘起着本来就不钉）。
        let visible = containerHeight - topInset - KeeperHome.consentBottomReserve(keyboard: 0, dockReserve: dockReserve, pane: pane)
        guard visible > 0, total <= visible * maxShareOfVisible + tolerance else { return .hidden }
        // 钉线（离滚动区上沿多远）= 滚到底时卡底停的地方。
        let line = containerHeight - KeeperHome.bottomSpacerHeight(keyboard: 0, dockReserve: dockReserve, pane: pane)
        let cardTop = cardMinY - containerMinY, cardBottom = cardMaxY - containerMinY
        guard cardBottom > line + tolerance else { return .hidden }          // 卡底到了钉线：卡上自己的钮就在那儿，交接
        guard cardTop < line - total || keyboard > 0 else { return .dimmed } // 卡顶落到条下面
        guard keyboard <= 0 else { return .dimmed }                          // 键盘起着：收起
        return .pinned(fade: fadeHeight * min(max((cardBottom - line) / fadeHeight, 0), 1))
    }
}

/// 掌柜页盖在会话流上的那一层（`KeeperHome` 的 `.overlay(alignment: .bottom)`）：最后一轮里有没答的同意卡才摆。唯一的一个条件分支在这里。
struct KeeperConsentDockView: View {
    let chat: KeeperChat

    var body: some View {
        if let model = KeeperHomeScroll.pendingConsentCard(chat) {
            KeeperConsentDockLayer(model: model)
        }
    }
}

/// 钉着的那一层：量卡的位置、算 `KeeperConsentDock.plan`、画纸。`body` 里没有分支。
struct KeeperConsentDockLayer: View {
    let model: KeeperConsentCardModel

    @Environment(\.stDockReserve) private var dockReserve
    @Environment(\.stEnglish) private var en
    @Environment(\.colorScheme) private var scheme
    @Environment(\.stPane) private var pane
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var paperHeight = KeeperConsentDock.defaultPaperHeight

    var body: some View {
        let probe = KeeperConsentFitProbe.shared
        let edges = probe.edges(of: model.id)
        let plan = KeeperConsentDock.plan(cardMinY: edges?.minY, cardMaxY: edges?.maxY,
                                          containerMinY: probe.containerMinY, containerHeight: probe.containerHeight,
                                          topInset: KeeperConsentFit.topInset(containerMinY: probe.containerMinY), keyboard: STKeyboard.shared.height,
                                          dockReserve: dockReserve, paperHeight: paperHeight, pane: pane)
        let pinInset = KeeperHome.bottomSpacerHeight(keyboard: 0, dockReserve: dockReserve, pane: pane)
        // 只在 `.pinned` 时建（`Plan.buildsLayer`）；`.dimmed` 的 0.15 秒淡入淡出靠 `.transition(.opacity)`：层插入 / 拿掉时跟着 `plan == .dimmed` 的变化动，
        // `.hidden`（交接）时 `plan == .dimmed` 没变 ⇒ 同一帧拿掉、不动画。透明度 0 的层也不留着（它的钮会进无障碍树、盖在卡上自己的钮上，S3 / 3b）。
        ZStack {
            if plan.buildsLayer { layer(plan, pinInset: pinInset).transition(.opacity) }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: KeeperConsentDock.fadeDuration), value: plan == .dimmed)
    }

    /// 钉着的那一层（`.hidden` / `.dimmed` 时不走到这里，见 `Plan.buildsLayer`）。
    private func layer(_ plan: KeeperConsentDock.Plan, pinInset: CGFloat) -> some View {
        ZStack(alignment: .bottom) {
            // 钉着的时候条下面那块页面底色从 104 加高到 116（同 `.foot.ai.hascd`）：卡从条后面滑过去时不从条和掌柜条之间露出来。
            ST.Color.page.frame(height: pinInset)
            VStack(spacing: 0) {
                fade(plan.fade)
                paper
            }
            .padding(.bottom, pinInset)
        }
        .padding(.leading, pane.pageLeading)
        .padding(.trailing, pane.pageTrailingWithSpine)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .ignoresSafeArea(edges: .vertical)
        .accessibilityHidden(true)
    }

    /// 上沿渐隐：从纸色透明渐到纸色不透明，左右各让 2（卡的黑边不被淡掉）。
    private func fade(_ height: CGFloat) -> some View {
        let paper = scheme == .light ? ST.Color.pureWhite : ST.Color.white
        return LinearGradient(colors: [paper.opacity(0), paper], startPoint: .top, endPoint: .bottom)
            .frame(height: height)
            .padding(.horizontal, 2)
    }

    /// 纸 + 两颗钮：上 8 / 左右 14 / 下 12，浅色左右下 2pt 黑边、没有上边，底边锯齿（锯齿缝里露出页面底色）。
    private var paper: some View {
        KeeperConsentFoot.buttonsRow(model: model, lang: en ? "en" : "zh-Hans", top: 0)
            .modifier(KeeperConfirmPaperStyle(bottom: KeeperConsentDock.paperBottom, top: KeeperConsentDock.paperTop, drawsTopBorder: false))
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { paperHeight = $0 }
            .background(alignment: .bottom) { ST.Color.page.frame(height: 7) }
    }
}
