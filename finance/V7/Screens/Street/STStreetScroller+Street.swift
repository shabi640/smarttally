//
//  STStreetScroller+Street.swift
//  finance · v7 屏幕组 U1（街区）—— 设计层 `STStreetRow` 的「能滚到某一家」版（补的组件，写进 U1-NOTES ⑤ 让总控考虑收编）
//
//  为什么要补：49 屏「街滚到街尾」—— kit.js 用 `offset`（margin-left: −612）把房子铺挪进视野；`STStreetRow` 在可滚模式下
//  把 offset 做成负的 leading padding，ScrollView 的内容尺寸跟着缩，前面那 612pt 就再也滚不回去了（真 App 里不能这样）。
//  这里同样的结构（天上 → 一排 → 人行道 → 牌子，插入规则照 STStreetRow / kit.js），一排放进 ScrollViewReader，
//  进页面时把 `focusShopID` 那家滚到中间；另外给天上 / 牌子接点击（UI-SPEC §3.13「牌子 / 天上 → 22」）。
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
    }

    private var row: some View {
        let d = decorations
        return HStack(alignment: .bottom, spacing: ST.M.shopGap) {
            ForEach(Array(shops.enumerated()), id: \.element.id) { i, shop in
                if d.lamps.contains(i) { STLamp(lit: d.lampsLit, style: d.lampStyle) }
                if d.bench && i == d.benchAt { STBench() }
                if d.post && i == d.postAt { STPostbox() }
                Button { onTapShop(shop) } label: {
                    STShopFront(model: { var m = shop; if m.window == nil { m.window = d.window }; return m }())
                }
                .buttonStyle(STPressStyle())
                .id(shop.id)
                .accessibilityLabel(Text(verbatim: "\(shop.name) \(shop.amount) \(shop.times)"))
            }
        }
        .padding(.horizontal, 2)
        .fixedSize()
    }
}
