//
//  STShopSign.swift —— kit.js `shopsign(cat, small)` / kit.css `.shopsign`（店招：进店页、店页）
//
//  .shopsign { background: --black; color: --lime; border: 3px solid --lime; padding: 6px 12px 6px 8px; display: inline-flex;
//              align-items: center; gap: 10px; font: 900 18px/1; letter-spacing: .12em }       英文 15px / .06em
//  .shopsign .ic { 32×32; background: --lime; color: --black }   .ic svg { 19×19; stroke-width: 2.4 }
//  .shopsign small { font: 400 9px/1 mono; letter-spacing: .2em; color: #A9A8A1; display: block; margin-bottom: 4px }  英文 .12em
//  白天：.shopsign { background: #FFFFFF; color: --black; border-color: --black }；small → #6A6A70
//

import SwiftUI

struct STShopSign: View {
    var icon: String
    var name: String
    /// 店名上面那行小字（「SHOP · 进店」）
    var small: String?

    @Environment(\.stEnglish) private var en
    @Environment(\.colorScheme) private var scheme

    init(icon: String, name: String, small: String? = nil) { self.icon = icon; self.name = name; self.small = small }
    /// 契约写法：`STShopSign(category:, small:)` —— category 用稿图那套店（真实数据用 icon + name 版）。
    init(category: STShopCat, small: String? = nil) {
        self.icon = category.icon; self.name = category.name(english: ST.isEnglish); self.small = small
    }

    var body: some View {
        let light = scheme == .light
        HStack(alignment: .center, spacing: 10) {
            STIcon(icon, size: 19, strokeWidth: 2.4)
                .foregroundStyle(ST.Color.black)
                .frame(width: 32, height: 32)
                .background(ST.Color.lime)
            VStack(alignment: .leading, spacing: 0) {
                if let small {
                    Text(verbatim: small)
                        .stType(.mono(9, lh: 1, em: en ? 0.12 : 0.2))
                        .foregroundStyle(light ? ST.Color.hex(0x6A6A70) : ST.Color.hex(0xA9A8A1))
                        .fixedSize()
                        .padding(.bottom, 4)
                }
                Text(verbatim: name)
                    .stType(.sans(.black, en ? 15 : 18, lh: 1, em: en ? 0.06 : 0.12))
                    .foregroundStyle(light ? ST.Color.black : ST.Color.lime)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .padding(.top, 9)
        .padding(.bottom, 9)
        .padding(.leading, 11)
        .padding(.trailing, 15)
        .background(light ? ST.Color.pureWhite : ST.Color.black)
        .stBorder(3, light ? ST.Color.black : ST.Color.lime)
    }
}
