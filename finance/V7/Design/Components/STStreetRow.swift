//
//  STStreetRow.swift —— kit.js `street(items, { lamps, lampStyle, bench, benchAt, post, postAt, sky, plaque, win, offset })` / kit.css `.street`
//
//  .street { margin-top: 26px; position: relative }
//  .street .row { display: flex; gap: 9px; overflow: hidden; align-items: flex-end; padding: 0 2px }
//  结构：[天上 sky] → 一排（店 + 插进去的路灯 / 长椅 / 邮筒）→ 人行道 curb → [街口的牌子 plaque]
//  插入规则（kit.js）：第 i 家店前面 —— lamps 含 i 就先放一盏路灯；bench 且 i == benchAt 放长椅；post 且 i == postAt 放邮筒；
//  每家店的橱窗都摆 win 那一样。offset = 整排左移（margin-left: −offset，49 屏把房子铺挪进视野）。
//  .row 的 overflow: hidden 把最高那家店顶上的遮阳棚 / 招牌 / 霓虹裁掉一截 —— 稿图就是这样（01 屏咖啡铺的霓虹只剩一道边），
//  这里同样按「一排的高 = 最高那一项」裁。App 里这一排横向可滚（ScrollView 也按自身边界裁）。
//

import SwiftUI

struct STStreetDecorations: Hashable, Sendable {
    var lamps: [Int] = []
    var lampStyle: STLamp.Style = .classic
    var lampsLit: Bool = true
    var bench: Bool = false
    var benchAt: Int = 2
    var post: Bool = false
    var postAt: Int = 3
    var sky: Sky?
    var plaque: [String]?
    /// 每家店橱窗里摆的那一样（STIcon 名）
    var window: String?
    var offset: CGFloat = 0

    struct Sky: Hashable, Sendable { var lit: Int; var of: Int = 4; var label: String }

    init(lamps: [Int] = [], lampStyle: STLamp.Style = .classic, lampsLit: Bool = true, bench: Bool = false, benchAt: Int = 2,
         post: Bool = false, postAt: Int = 3, sky: Sky? = nil, plaque: [String]? = nil, window: String? = nil, offset: CGFloat = 0) {
        self.lamps = lamps; self.lampStyle = lampStyle; self.lampsLit = lampsLit; self.bench = bench; self.benchAt = benchAt
        self.post = post; self.postAt = postAt; self.sky = sky; self.plaque = plaque; self.window = window; self.offset = offset
    }
}

struct STStreetRow: View {
    var shops: [STShopFrontModel]
    var decorations: STStreetDecorations
    /// false = 不放 ScrollView（画廊 / ImageRenderer 渲染自检用：ScrollView 渲不出来）
    var scrollable: Bool = true
    var onTapShop: (STShopFrontModel) -> Void

    init(shops: [STShopFrontModel], decorations: STStreetDecorations = STStreetDecorations(), scrollable: Bool = true,
         onTapShop: @escaping (STShopFrontModel) -> Void = { _ in }) {
        self.shops = shops; self.decorations = decorations; self.scrollable = scrollable; self.onTapShop = onTapShop
    }

    var body: some View {
        let d = decorations
        VStack(spacing: 0) {
            if let sky = d.sky {
                STSkyLights(lit: sky.lit, of: sky.of, label: sky.label)
                    .padding(.bottom, 36)
            }
            Group {
                if scrollable {
                    ScrollView(.horizontal, showsIndicators: false) { row.padding(.leading, -d.offset) }
                        .scrollClipDisabled(false)
                } else {
                    row
                        .offset(x: -d.offset)
                        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                        .clipped()
                }
            }
            STCurb()
            if let pl = d.plaque {
                STPlaque(parts: pl).padding(.top, 6)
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
            }
        }
        .padding(.horizontal, 2)
        .fixedSize()
    }
}
