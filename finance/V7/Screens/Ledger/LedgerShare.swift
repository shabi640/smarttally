//
//  LedgerShare.swift
//  finance · v7 屏幕组 U4（11 屏「存成图片」/ 页眉分享钮、51 屏分享钮）
//
//  `ImageRenderer` 把一张纸（小票 / 图表）渲成图 → 系统分享（`UIActivityViewController`，存相册 / 发消息 / AirDrop 都在里面）。
//  · ImageRenderer 不继承环境：深浅色、`\.stEnglish` 显式传进去；底色铺一层页底色（夜街黑 / 白天纸色），四周留 16 的边。
//  · ImageRenderer 渲不出 ScrollView / TextField（设计层 DESIGN-NOTES ④-9）—— 只给它小票 / 图表这种纯展示的东西。
//  · 分享面板挂在最上面那个 presented 的控制器上（壳的弹层是自绘的，不占 UIKit 的 present 链）。
//

import SwiftUI
import UIKit

@MainActor
enum LedgerShare {

    /// 渲成图（@3x）；渲不出来 nil。
    static func image<Content: View>(_ content: Content, width: CGFloat, scheme: ColorScheme, english: Bool) -> UIImage? {
        let page = content
            .frame(width: width)
            .padding(16)
            .background(ST.Color.page)
            .environment(\.colorScheme, scheme)
            .environment(\.stEnglish, english)
        let renderer = ImageRenderer(content: page)
        renderer.scale = 3
        return renderer.uiImage
    }

    /// 系统分享面板。`source` = 点它的那颗钮在全局坐标里的框（Duo 内屏 popover 指着它；nil = 照旧，见 `STShareSource`）。
    static func present(_ items: [Any], source: CGRect? = nil) {
        guard !items.isEmpty, let top = topController() else { return }
        let vc = UIActivityViewController(activityItems: items, applicationActivities: nil)
        vc.popoverPresentationController?.sourceView = top.view
        STShareSource.apply(source, to: vc, presenter: top)
        top.present(vc, animated: true)
    }

    /// 渲图 + 分享，一步。
    static func share<Content: View>(_ content: Content, width: CGFloat, scheme: ColorScheme, english: Bool, source: CGRect? = nil) {
        guard let img = image(content, width: width, scheme: scheme, english: english) else { return }
        present([img], source: source)
    }

    private static func topController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        guard var top = scene?.keyWindow?.rootViewController ?? scene?.windows.first?.rootViewController else { return nil }
        while let next = top.presentedViewController { top = next }
        return top
    }
}
