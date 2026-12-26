//
//  STStreetScroller+Street.swift
//  finance · v7 屏幕组 U1（街区）—— 设计层 `STStreetRow` 的「能滚到某一家」版（补的组件，写进 U1-NOTES ⑤ 让总控考虑收编）
//
//  为什么要补：49 屏「街滚到街尾」—— kit.js 用 `offset`（margin-left: −612）把房子铺挪进视野；`STStreetRow` 在可滚模式下
//  把 offset 做成负的 leading padding，ScrollView 的内容尺寸跟着缩，前面那 612pt 就再也滚不回去了（真 App 里不能这样）。
//  这里同样的结构（天上 → 一排 → 人行道 → 牌子，插入规则照 STStreetRow / kit.js），一排放进 ScrollViewReader，
//  进页面时把 `focusShopID` 那家滚到中间；另外给天上 / 牌子接点击（UI-SPEC §3.13「牌子 / 天上 → 22」）。
//  长按店面（所有者 2026-12-05 题 301 B）：`onHoldShop` 不是 nil 才挂（街区首页的主街传、别的币种的街和引导里的街不传），
//  去哪由调用方定（`StreetShopRoutes.hold`）；`canHoldShop` 挑哪些店面挂（钱庄不挂）。做法见 `StreetShopHold`。
//  ⚠️ 一排的上沿照样被 ScrollView 的边界裁（STStreetRow 文件头：稿图 01 屏咖啡铺的霓虹只剩一道边，就是这么裁的）。
//

import SwiftUI

struct STStreetScroller: View {
    var shops: [STShopFrontModel]
    var decorations: STStreetDecorations
    /// 进页面时滚到哪家（nil = 从头）。
    var focusShopID: String?
    var onTapShop: (STShopFrontModel) -> Void
    var onTapSky: () -> Void = {}
    var onTapPlaque: () -> Void = {}
    /// 长按一块店面（nil = 这条街不挂长按）。按满长按时长就当场调，不等松手。
    var onHoldShop: ((STShopFrontModel) -> Void)?
    /// 哪些店面挂长按（默认都挂；只在 `onHoldShop` 不是 nil 时有用）。
    var canHoldShop: (STShopFrontModel) -> Bool = { _ in true }
    /// 那一排店面（`ScrollView` 框）的顶在屏幕上的 y（全局坐标），量到 / 变了就调。引导第 2 步的气泡 ① 翻到招牌上面时要它（`OnboardingCoachAnchors.shopRowTop`，小屏 143）；别处不传。
    var onRowTop: ((CGFloat) -> Void)?

    /// 刚被长按推走了店页的那一块（松手那一下不再当成点一下）；回到这一页时清掉。
    @State private var heldShopID: String?

    var body: some View {
        let d = decorations
        VStack(spacing: 0) {
            if let sky = d.sky {
                Button(action: onTapSky) {
                    STSkyLights(lit: sky.lit, of: sky.of, label: sky.label)
                        .contentShape(Rectangle())
                }
                .buttonStyle(STPressStyle())
                .padding(.bottom, 36)
            }
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) { row }
                    .task(id: focusShopID) {
                        guard let id = focusShopID else { return }
                        // 等一帧排好版再滚（首帧里 scrollTo 有时找不到行）
                        try? await Task.sleep(for: .milliseconds(60))
                        proxy.scrollTo(id, anchor: .center)
                    }
            }
            .modifier(STShopFitModifier(shopCount: shops.count, decorations: decorations))
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { onRowTop?($0) }
            STCurb()
            if let pl = d.plaque {
                Button(action: onTapPlaque) {
                    STPlaque(parts: pl).contentShape(Rectangle())
                }
                .buttonStyle(STPressStyle())
                .padding(.top, 6)
            }
        }
        .frame(maxWidth: .infinity)
        .stDefaultMargin(top: 26)
        .onAppear { heldShopID = nil }
    }

    private var row: some View {
        let d = decorations
        return STShopRowStack {
            ForEach(Array(shops.enumerated()), id: \.element.id) { i, shop in
                if d.lamps.contains(i) { STLamp(lit: d.lampsLit, style: d.lampStyle) }
                if d.bench && i == d.benchAt { STBench() }
                if d.post && i == d.postAt { STPostbox() }
                Button {
                    // 长按已经把店页推出去了：手指松开这一下不再进店
                    if heldShopID == shop.id { heldShopID = nil; return }
                    onTapShop(shop)
                } label: {
                    STShopFront(model: { var m = shop; if m.window == nil { m.window = d.window }; return m }())
                }
                .buttonStyle(STPressStyle())
                .id(shop.id)
                .accessibilityLabel(Text(verbatim: "\(shop.name) \(shop.amount) \(shop.times)"))
                .modifier(StreetShopHold(enabled: onHoldShop != nil && canHoldShop(shop),
                                         onHold: { Haptics.tap(); heldShopID = shop.id; onHoldShop?(shop) },
                                         onAction: { onHoldShop?(shop) }))
            }
        }
        .padding(.horizontal, 2)
        .fixedSize()
    }
}

/// 店面上的长按（所有者 2026-12-05 题 301 B）：按满系统默认的长按时长（`LongPressGesture` 不写时长就是 0.5 秒）轻震一下、
/// 当场调 `onHold`（调用方去店页），不等松手。叠在店面那颗 `Button` 上、和它同时认（`simultaneousGesture`）：
/// 按上去的 0.8 透明还是 `STPressStyle` 的，不加放大或抬起的动画；手指一挪过 10pt（`LongPressGesture` 的默认距离）长按就取消、
/// 交给外面那排的左右滑；松手那一下进不进店由 `STStreetScroller.heldShopID` 拦。
/// 读屏：自定义操作「看店页」（照 `BoardHome` 的 `BoardTearMenu`），双击照旧是点一下；不加提示语。`enabled == false`（钱庄等）原样不动。
private struct StreetShopHold: ViewModifier {
    let enabled: Bool
    /// 手指按满时调（震、记下「别再当点一下」、去店页）。
    let onHold: () -> Void
    /// 读屏的自定义操作调（没有手指，不震、不用拦）。
    let onAction: () -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content
                .simultaneousGesture(LongPressGesture().onEnded { _ in onHold() })
                .accessibilityAction(named: Text(verbatim: L("看店页", "View shop page")), onAction)
        } else {
            content
        }
    }
}
