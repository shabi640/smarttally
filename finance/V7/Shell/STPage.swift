//
//  STPage.swift
//  finance · v7 导航壳（P1-N）—— kit.css `.page` / `.page.full`
//
//  .page { position: absolute; inset: 0; padding: 0 62px 0 16px; overflow: hidden }   频道根页：右边让出 46 的竖栏 + 16
//  .page.full { padding-right: 16px }                                                 带返回头的子页：左右都是 16
//  页面贴屏幕顶放（`STChannelHeader` / `STBackHeader` 的 padding-top 60 是从屏幕顶量的，含 54 的状态栏），所以忽略顶部安全区。
//  根页底下有 104 的 .foot + 掌柜条盖着：内容底部留出 foot 的高度（ST.M.footHeight），滚到底最后一行刚好露在 foot 上面；
//  子页没有 foot，底部照系统安全区（home 条）留。
//  组件的外边距（stDefaultMargin）靠 STFlow 折叠，所以内容放进 STFlow。
//  屏幕组可以直接用 `STPage(full:)`，也可以自己搭 ScrollView 再套 `.stPagePadding(full:)`。
//

import SwiftUI

struct STPage<Content: View>: View {
    var full: Bool
    var content: Content

    init(full: Bool = false, @ViewBuilder content: () -> Content) {
        self.full = full
        self.content = content()
    }

    var body: some View {
        ScrollView(.vertical) {
            STFlow { content }
                .stPagePadding(full: full)
                .padding(.bottom, full ? 0 : ST.M.footHeight)
        }
        .scrollIndicators(.hidden)
        .ignoresSafeArea(.container, edges: full ? .top : .vertical)
        .background(ST.Color.page.ignoresSafeArea())
    }
}

extension View {
    /// `.page` / `.page.full` 的左右边距：左 16；右 62（根页，让出竖栏）或 16（子页）。
    func stPagePadding(full: Bool) -> some View {
        padding(.leading, ST.M.pageLeading)
            .padding(.trailing, full ? ST.M.pageTrailing : ST.M.pageTrailingWithSpine)
    }
}
