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
//  位置：① 跟着街走（54 页把街的底边报到 `OnboardingCoachAnchors`）—— 不高于稿图的 528，也不贴着牌子（至少隔 34，箭头伸出框外那一截不碰牌子；
//  英文稿今天块两句各折一行、牌子底到 494，528 − 494 = 34）；② 跟着掌柜条走（屏幕底往上量：稿 672 + 两行 65 = 737，离条顶 786 是 49）。
//  个子矮的机器两只放不下时 ② 往下让（中间至少留 24）。点任何一只气泡 = 下一步（UI-SPEC §3.13「招牌 / 掌柜条 / 气泡 → 55」）。
//  键盘起来（点了掌柜条要改那句）时不画：掌柜条浮到键盘上面，正好升到气泡 ① 那一截，覆盖层在它上面会把条挡住（`KeyboardInset`，同目录 `OnboardingKeyboardInset.swift`）。
//

import SwiftUI
import SwiftData

/// 54 的街在屏幕上的底边（全局坐标），54 页量了写进来、气泡读。
@MainActor @Observable
final class OnboardingCoachAnchors {
    static let shared = OnboardingCoachAnchors()
    /// nil = 还没量到（用稿图的位置）。
    var streetBottom: CGFloat?
}

struct CoachOverlay: View {
    let step: OnboardingStep

    var body: some View {
        if step == .say {
            SayCoachBubbles()
        }
    }
}

private struct SayCoachBubbles: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context

    @State private var keyboard = KeyboardInset()

    /// 稿 54 `coach({ x: 24, y: 528 })`。
    static let shopTop: CGFloat = 528
    /// 气泡 ① 顶离街底至少多少（见文件头）。
    static let shopGap: CGFloat = 34
    /// 气泡 ② 底边离屏幕底：掌柜条底 30 + 条高 58 + 49（见文件头）。
    static let keeperBottom: CGFloat = ST.M.keeperBarBottom + ST.M.keeperBarHeight + 49
    /// 稿 54 两只的 x。
    static let left: CGFloat = 24

    var body: some View {
        let shop = OnboardingCopy.sayBubbleShop()
        let keeper = OnboardingCopy.sayBubbleKeeper()
        if keyboard.height == 0 {
            bubbles(shop: shop, keeper: keeper)
        }
    }

    private func bubbles(shop: (text: String, bold: [String]), keeper: (text: String, bold: [String])) -> some View {
        GeometryReader { geo in
            let originY = geo.frame(in: .global).minY
            let streetBottom = OnboardingCoachAnchors.shared.streetBottom.map { $0 - originY } ?? 0
            VStack(alignment: .leading, spacing: 0) {
                Color.clear
                    .frame(height: max(Self.shopTop, streetBottom + Self.shopGap))
                    .allowsHitTesting(false)
                bubble(STCoachBubble(shop.text, bold: shop.bold, direction: .up, number: 1, width: 262))
                Spacer(minLength: 24)
                bubble(STCoachBubble(keeper.text, bold: keeper.bold, direction: .down, number: 2, width: 300))
            }
            .padding(.leading, Self.left)
            .padding(.bottom, Self.keeperBottom)
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
        }
        .ignoresSafeArea()
    }

    private func bubble(_ b: STCoachBubble) -> some View {
        Button { OnboardingProgress.next(router: router, context: context) } label: { b }
            .buttonStyle(STPressStyle())
    }
}
