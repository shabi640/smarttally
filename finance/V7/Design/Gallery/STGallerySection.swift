//
//  STGallerySection.swift
//  v7 设计层 · 组件画廊的节（debug）
//
//  画廊 = 一个长滚动页，每个组件用稿图里的示例数据各放一份；
//  自检测试（financeTests/V7/Design/STRenderProbeTests）按节渲染成 PNG 和稿图比对。
//  各组的节写在 STGallery+<组>.swift 的 extension 里，STComponentGallery.sections 汇总。
//

import SwiftUI

/// 画廊的一节：一个组件（或一组同族组件）。
struct STGallerySection: Identifiable {
    let id: String
    let title: String
    /// true = 这一节自己管整台手机宽（402）的版式（竖栏、掌柜条、弹层、覆盖层）；
    /// false = 套页面左右各 16 的边距，内容放进 STFlow（CSS 块级流、外边距折叠）
    var bare: Bool = false
    /// true = 带竖栏的页（.page：右边留 62），宽度和稿图一致，方便逐点比对
    var spine: Bool = false
    /// 顶上留白；0 = 从「屏幕顶」开始（页头自带 60 的那种节，和稿图同一坐标）
    var top: CGFloat = 12
    let content: @MainActor () -> AnyView

    init(id: String, title: String, bare: Bool = false, spine: Bool = false, top: CGFloat = 12,
         content: @escaping @MainActor () -> AnyView) {
        self.id = id; self.title = title; self.bare = bare; self.spine = spine; self.top = top; self.content = content
    }

    @MainActor func render() -> AnyView {
        if bare { return content() }
        return AnyView(
            STFlow { content() }
                .padding(.leading, ST.M.pageLeading)
                .padding(.trailing, spine ? ST.M.pageTrailingWithSpine : ST.M.pageTrailing)
                .padding(.top, top)
                .padding(.bottom, 12)
        )
    }
}

enum STComponentGallery {}
