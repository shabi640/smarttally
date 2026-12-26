//
//  CoachOverlay.swift
//  finance · v7 屏幕组 U11 —— `STOverlay.coach(step)` 的覆盖层视图（`OverlayDestinations`：`case .coach(let step): CoachOverlay(step: step)`）
//
//  只有 54 有覆盖层气泡（screens.html `54-ob-say` 两个绝对定位的 `coach`）：
//    ① x 24 · y 528 · w 262 · 箭头朝上 · 编号 1：「点一块招牌进店，自己填金额。…」—— 指着街；
//    ② x 24 · y 672 · w 300 · 箭头朝下 · 编号 2：「或者在这儿跟掌柜说一句「星巴克 4.6」…」—— 指着掌柜条。
//  55 的气泡 ③ 是文档流（`coach({ flow: true })`，夹在今天块和日结单中间），画在 55 那一页里，不走覆盖层；
//  所以 `.close` / `.start` / `.power` 在这里什么都不画（`OnboardingFlow` 也不会给这几步开覆盖层）。
//  ⚠️ 只画气泡，不铺底（OverlayDestinations 文件头：54 用户要点到底下真的招牌）—— 空白处的点按穿过这一层落到街上。
//  位置：① 跟着街走（54 页把街的底边、那一排招牌的顶、今天块的顶报到 `OnboardingCoachAnchors`）—— 不高于稿图的 528，也不贴着牌子（至少隔 34，箭头伸出框外那一截不碰牌子；
//  英文稿今天块两句各折一行、牌子底到 494，528 − 494 = 34）；② 跟着掌柜条走（屏幕底往上量：稿 672 + 两行 65 = 737，离条顶 786 是 49）。
//  点任何一只气泡 = 下一步（UI-SPEC §3.13「招牌 / 掌柜条 / 气泡 → 55」）。
//  小屏 143（设计 DA §1 143 + D1 Q3；所有者已点头）：两只在稿图的位置上放不下时（掌柜条顶 − 14 −（街底 + 34）< ① 高 + 24 + ② 高）不再让 ② 压到输入条上，改成
//  ① 翻到招牌那一排上面（箭头朝下，底 = 招牌排顶 − 14，x 24，顶不高过今天块顶 + 30）、② 留在掌柜条上面（底 = 条顶 − 14，宽 min(300, 屏宽 − 40)）；
//  ① 翻上去之后的宽（题 471 A，所有者 2026-12-08 19:44 UTC「都按推荐」；设计 D2 第 2 条）和 ② 同一条规矩 min(300, 屏宽 − 40)（原答复写的是 262，中文那一行小字最后一个字会从气泡右边露出约 12 点）；
//  没翻 = 稿图的 262，一个像素不变（402 放得下，不翻）。判翻不翻用 ① 在 262 宽上量到的高（`Measures.shopHeightStandard`）：翻上去变宽之后高可能少一行，拿翻上去之后的高再判会翻回来、来回闪。
//  ② 连同左上角的编号方块（比气泡框高出 13）在「街底 + 7」到「条顶 − 14」之间放不下就不画 ②（掌柜条里已经预填着那一句）。放得下照稿图，一个像素不变。
//  怎么判、怎么摆是纯函数 `SayCoachPlan`（单测钉住）；气泡框的高、街底 / 招牌排顶 / 今天块顶都是实际量出来的，条顶按壳的数算（条高钉死 58、离底 `ST.M.keeperBarBottom`）。
//  Duo：撑满两格（175–178 的 176）和一格带条（外屏 / 分屏）时这两个气泡不走覆盖层 —— 前者是左半的两条说明、后者是页面里跟在街下面的两个气泡（`OnboardingSayPage`），见 `body`。
//  键盘起来（点了掌柜条要改那句）时不画：掌柜条浮到键盘上面，正好升到气泡 ① 那一截，覆盖层在它上面会把条挡住（`KeyboardInset`，同目录 `OnboardingKeyboardInset.swift`）。
//

import SwiftUI
import SwiftData

/// 54 页量了写进来、气泡读的几样屏幕坐标（全局 y）。nil = 还没量到（用稿图的位置）。
@MainActor @Observable
final class OnboardingCoachAnchors {
    static let shared = OnboardingCoachAnchors()
    /// 街（连牌子）的底边。
    var streetBottom: CGFloat?
    /// 那一排招牌（放店面的 `ScrollView`）的顶。
    var shopRowTop: CGFloat?
    /// 今天块的顶。
    var todayTop: CGFloat?
}

/// 54 两只气泡的摆法（纯函数；坐标都是从屏幕顶量的 y，宽高都是点）。
enum SayCoachPlan {
    /// 稿 54 `coach({ x: 24, y: 528 })`。
    static let shopTop: CGFloat = 528
    /// 气泡 ① 顶离街底至少多少（箭头伸出框外那一截不碰牌子）。
    static let shopGap: CGFloat = 34
    /// 两只之间至少留多少。
    static let minBetween: CGFloat = 24
    /// 气泡 ② 框底离屏幕底（稿图位置）：掌柜条底 30 + 条高 58 + 49。
    static let keeperBottom: CGFloat = keeperBottom(barBottom: ST.M.keeperBarBottom)
    /// 同上，条离底按这一格的（`pane.keeperBar.bottom`：SE 没有横条 = 14）。
    static func keeperBottom(barBottom: CGFloat) -> CGFloat { barBottom + ST.M.keeperBarHeight + 49 }
    /// 稿 54 两只的 x。
    static let left: CGFloat = 24
    /// ① 的宽。
    static let shopWidth: CGFloat = 262
    /// ② 的宽（稿 300；屏窄到放不下时 = 屏宽 − 24 − 16）。
    static func keeperWidth(screenWidth: CGFloat) -> CGFloat { min(300, screenWidth - 40) }
    /// 放大显示的 320 上只出 ② 时（题 619 A · 岔路 2）：框底离屏幕底 = 条顶上面 14（箭头那一截）。
    static func tightKeeperInset(barBottom: CGFloat) -> CGFloat { barBottom + ST.M.keeperBarHeight + arrowRoom }
    /// ① 的宽：没翻 = 稿图的 262；翻到招牌排上面（`Layout.isFolded`）= 和 ② 同一条规矩 min(300, 屏宽 − 40)（题 471 A）。
    static func shopBubbleWidth(folded: Bool, screenWidth: CGFloat) -> CGFloat {
        folded ? keeperWidth(screenWidth: screenWidth) : shopWidth
    }
    /// 箭头伸出框外 7 + 留 7。
    static let arrowRoom: CGFloat = 14
    /// 编号方块比气泡框顶高出多少（`STCoachBubble` 的 `.offset(y: -13)`）。
    static let badgeOverhang: CGFloat = 13
    /// ② 顶（连编号方块）离街底至少多少：箭头那 14 里的「留 7」（② 顶边没有箭头，只留 7）。
    static let belowStreet: CGFloat = 7
    /// ① 顶不高过今天块顶 + 多少（别盖住「TODAY」和右上的标）。
    static let belowToday: CGFloat = 30

    struct Measures: Equatable {
        var screenHeight: CGFloat
        /// 顶上位移（`pane.topShift`：SE −34、iPad 兼容窗口 +16、手机 0）：稿图的 528 跟着挪。
        var topShift: CGFloat = 0
        /// 掌柜条离屏幕底（`pane.keeperBar.bottom`：手机 30、SE 14）：② 的框底和条顶都从它算。
        var barBottom: CGFloat = ST.M.keeperBarBottom
        /// 没量到 = 0（照旧只看稿图的 528）。
        var streetBottom: CGFloat
        var shopRowTop: CGFloat?
        var todayTop: CGFloat?
        /// 两只气泡框的高（实际量的）；没量到之前判不了，照稿图摆。
        var shopHeight: CGFloat?
        var keeperHeight: CGFloat?
        /// ① 在稿图宽（262）上量到的高：判翻不翻用它（翻上去变宽，高可能少一行，拿那个高再判会翻回来、来回闪）；nil = 用 `shopHeight`。
        var shopHeightStandard: CGFloat?
    }

    struct Layout: Equatable {
        /// ① 框顶。
        var shopTop: CGFloat
        var shopDirection: STCoachBubble.Direction
        /// ② 画不画。
        var showsKeeper: Bool
        /// ② 框底离屏幕底。
        var keeperInset: CGFloat
        /// 是不是翻过的那一种（单测看）。
        var isFolded: Bool
    }

    static func layout(_ m: Measures) -> Layout {
        let normal = Layout(shopTop: max(shopTop + m.topShift, m.streetBottom + shopGap), shopDirection: .up, showsKeeper: true,
                            keeperInset: keeperBottom(barBottom: m.barBottom), isFolded: false)
        guard let rowTop = m.shopRowTop, let todayTop = m.todayTop, let h1 = m.shopHeight, let h2 = m.keeperHeight else { return normal }
        // 掌柜条顶（条高钉死 58、离屏幕底 `barBottom`：手机 30、SE 14）。
        let barTop = m.screenHeight - m.barBottom - ST.M.keeperBarHeight
        let room = barTop - arrowRoom - (m.streetBottom + shopGap)
        guard room < (m.shopHeightStandard ?? h1) + minBetween + h2 else { return normal }
        // ② 底 = 条顶 − 14；连编号方块放不下就不画。
        let keeperBottomY = barTop - arrowRoom
        let showsKeeper = keeperBottomY - h2 - badgeOverhang >= m.streetBottom + belowStreet
        // ① 底 = 招牌排顶 − 14，顶不高过今天块顶 + 30。
        let top = max(rowTop - arrowRoom - h1, todayTop + belowToday)
        return Layout(shopTop: top, shopDirection: .down, showsKeeper: showsKeeper,
                      keeperInset: m.screenHeight - keeperBottomY, isFolded: true)
    }
}

struct CoachOverlay: View {
    let step: OnboardingStep

    @Environment(\.stPane) private var pane
    @Environment(AppRouter.self) private var router

    var body: some View {
        // 撑满两格（Duo 内屏横着）时这两个浮动气泡是左半的两条说明（稿图 176）：`OnboardingFlow.syncCoach` 不会开它；
        // 一格带条（外屏 / 分屏）时两个气泡是页面里的内容、跟在街下面（`OnboardingSayPage`），同样不开。
        // 竖着拿、掌柜被请到下格看答案时（`router.onboardingKeeperPeek`，稿图 232）上格的两个气泡也是页面里的内容，同样不画。
        // 万一开着（开合那一拍、先开后收）也不画。手机和竖着撑满整块屏的那一格两样都不是，照旧画。
        if step == .say, pane.kind != .span, !OnboardingRules.sayBubblesInFlow(pane, keeperPeek: router.onboardingKeeperPeek) {
            SayCoachBubbles()
        }
    }
}

private struct SayCoachBubbles: View {
    /// 放大显示的 320（题 619 A · 岔路 2）：两只一只一只出 —— ① 在页面里（`OnboardingSayPage`），点掉以后这一层只画 ②。
    @Environment(\.stTight) private var tight
    @Environment(\.stPane) private var pane
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context

    @State private var keyboard = KeyboardInset()
    /// 两只气泡框的高（`onGeometryChange` 量；量到之前按稿图摆，量到之后立刻按算出来的摆）。
    @State private var shopHeight: CGFloat?
    @State private var keeperHeight: CGFloat?
    /// ① 在稿图宽（262）上量到的高（只在没翻的时候更新；翻上去变宽之后不碰它，免得判据来回翻）。
    @State private var shopHeightStandard: CGFloat?

    var body: some View {
        if keyboard.height == 0 {
            if tight {
                if router.onboardingSayFirstDone {
                    SayCoachKeeperOnly { OnboardingProgress.next(router: router, context: context) }
                }
            } else {
                bubbles
            }
        }
    }

    private var bubbles: some View {
        GeometryReader { geo in
            let originY = geo.frame(in: .global).minY
            let anchors = OnboardingCoachAnchors.shared
            let plan = SayCoachPlan.layout(SayCoachPlan.Measures(
                screenHeight: geo.size.height, topShift: pane.topShift, barBottom: pane.keeperBar.bottom,
                streetBottom: anchors.streetBottom.map { $0 - originY } ?? 0,
                shopRowTop: anchors.shopRowTop.map { $0 - originY },
                todayTop: anchors.todayTop.map { $0 - originY },
                shopHeight: shopHeight, keeperHeight: keeperHeight, shopHeightStandard: shopHeightStandard))
            SayCoachColumn(plan: plan, size: geo.size, shopHeight: $shopHeight, keeperHeight: $keeperHeight,
                           shopHeightStandard: $shopHeightStandard) {
                OnboardingProgress.next(router: router, context: context)
            }
        }
        .ignoresSafeArea()
    }
}

/// 两只气泡竖着摆成一列（算好的位置 `SayCoachPlan.Layout` 照着摆）；拆成单独的视图：类型深度别全压在 `SayCoachBubbles` 的 body 上。
private struct SayCoachColumn: View {
    let plan: SayCoachPlan.Layout
    let size: CGSize
    @Binding var shopHeight: CGFloat?
    @Binding var keeperHeight: CGFloat?
    @Binding var shopHeightStandard: CGFloat?
    /// 点任何一只气泡 = 下一步。
    let onTap: () -> Void

    var body: some View {
        let shop = OnboardingCopy.sayBubbleShop()
        let keeper = OnboardingCopy.sayBubbleKeeper()
        VStack(alignment: .leading, spacing: 0) {
            Color.clear
                .frame(height: plan.shopTop)
                .allowsHitTesting(false)
            bubble(STCoachBubble(shop.text, bold: shop.bold, direction: plan.shopDirection, number: 1,
                                 width: SayCoachPlan.shopBubbleWidth(folded: plan.isFolded, screenWidth: size.width)),
                   height: $shopHeight, standard: plan.isFolded ? nil : $shopHeightStandard)
            if plan.showsKeeper {
                Spacer(minLength: SayCoachPlan.minBetween)
                bubble(STCoachBubble(keeper.text, bold: keeper.bold, direction: .down, number: 2,
                                     width: SayCoachPlan.keeperWidth(screenWidth: size.width)),
                       height: $keeperHeight)
            }
        }
        .padding(.leading, SayCoachPlan.left)
        .padding(.bottom, plan.keeperInset)
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    private func bubble(_ b: STCoachBubble, height: Binding<CGFloat?>, standard: Binding<CGFloat?>? = nil) -> some View {
        Button(action: onTap) {
            b.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { h in
                height.wrappedValue = h
                standard?.wrappedValue = h
            }
        }
        .buttonStyle(STPressStyle())
    }
}

/// 放大显示的 320 上的第二只气泡：宽 280，箭头朝下，贴在掌柜条上面 14。点它 = 下一步。
private struct SayCoachKeeperOnly: View {
    let onTap: () -> Void

    @Environment(\.stPane) private var pane

    var body: some View {
        let keeper = OnboardingCopy.sayBubbleKeeper()
        GeometryReader { geo in
            Button(action: onTap) {
                STCoachBubble(keeper.text, bold: keeper.bold, direction: .down, number: 2,
                              width: SayCoachPlan.keeperWidth(screenWidth: geo.size.width))
            }
            .buttonStyle(STPressStyle())
            .padding(.leading, SayCoachPlan.left)
            .padding(.bottom, SayCoachPlan.tightKeeperInset(barBottom: pane.keeperBar.bottom))
            .frame(width: geo.size.width, height: geo.size.height, alignment: .bottomLeading)
        }
        .ignoresSafeArea()
    }
}
