//
//  STPage.swift
//  finance · v7 导航壳（P1-N）—— kit.css `.page` / `.page.full`
//
//  .page { position: absolute; inset: 0; padding: 0 62px 0 16px; overflow: hidden }   频道根页：右边让出 46 的竖栏 + 16
//  .page.full { padding-right: 16px }                                                 带返回头的子页：左右都是 16
//  页面贴屏幕顶放（`STChannelHeader` / `STBackHeader` 的 padding-top 60 是从屏幕顶量的，含 54 的状态栏），所以忽略顶部安全区。
//  根页底下有 104 的 .foot + 掌柜条盖着：内容底部留出 foot 的高度（ST.M.footHeight），滚到底最后一行刚好露在 foot 上面；
//  账本没打开时 foot 上面还钉着一条去处条（`RestoreDock`），这时再多留它的高 + 8（环境值 `stDockReserve`，壳写；平常 = 0，布局不变）；
//  子页没有 foot，底部照系统安全区（home 条）留。
//  组件的外边距（stDefaultMargin）靠 STFlow 折叠，所以内容放进 STFlow。
//  屏幕组可以直接用 `STPage(full:)`，也可以自己搭 ScrollView 再套 `.stPagePadding(full:)`。
//  读表（`\.stPane`，小屏兼容档 开关进主线 ③；手机上读到的就是上面这些常数）：左边距 `pageLeading`（16）、右边距 `pageTrailing`（16）/ `pageTrailingWithSpine`（62）、
//  根页底下留的 foot 高 `footHeight`（104，仍加上 `dockReserve`）。`stPagePadding` 的本体是具名修饰符 `STPagePadding`（环境值只有视图 / 修饰符能读）。
//

import SwiftUI

struct STPage<Content: View>: View {
    var full: Bool
    var content: Content

    /// 钉在掌柜条上面的去处条出着时，根页内容底下多留的高（`RestoreDock.reserve`）；没出 = 0。
    @Environment(\.stDockReserve) private var dockReserve
    @Environment(\.stPane) private var pane

    init(full: Bool = false, @ViewBuilder content: () -> Content) {
        self.full = full
        self.content = content()
    }

    /// 内容底下留多少：子页 0；根页 = foot 的高（+ 去处条出着时多留的那一截）。
    private var bottomRoom: CGFloat { full ? 0 : pane.footHeight + dockReserve }

    var body: some View {
        ScrollView(.vertical) {
            STFlow { content }
                .stPagePadding(full: full)
                .padding(.bottom, bottomRoom)
        }
        .scrollIndicators(.hidden)
        .ignoresSafeArea(.container, edges: full ? .top : .vertical)
        .background(ST.Color.page.ignoresSafeArea())
    }
}

/// `stPagePadding(full:)` 的修饰符本体：读 `\.stPane` 的左右边距（具名 struct = 类型边界，类型深度纪律）。
struct STPagePadding: ViewModifier {
    var full: Bool

    @Environment(\.stPane) private var pane

    func body(content: Content) -> some View {
        content
            .padding(.leading, pane.pageLeading)
            .padding(.trailing, full ? pane.pageTrailing : pane.pageTrailingWithSpine)
    }
}

extension View {
    /// `.page` / `.page.full` 的左右边距：左 16；右 62（根页，让出竖栏）或 16（子页）。读 `\.stPane`。
    func stPagePadding(full: Bool) -> ModifiedContent<Self, STPagePadding> {
        modifier(STPagePadding(full: full))
    }
}
