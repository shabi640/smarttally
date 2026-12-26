//
//  STCorkBoard.swift —— kit.css `.cboard`（告示板：一块半调点底的板，海报一张张钉在上面）
//
//  .cboard { margin-top: 14px; background: --panel-2; border: 3px solid --black; padding: 14px 12px 12px; display: grid; gap: 14px;
//            background-image: radial-gradient(rgba(0,0,0,.55) .9px, transparent 1.1px); background-size: 7px 7px }
//  [data-theme="light"] .cboard { background-image: radial-gradient(rgba(0,0,0,.18) .9px, transparent 1.1px) }   （第 272 行）
//  [data-theme="light"] .cboard { background: #FFFFFF }                                                         （第 443 行）
//      ⇒ 443 行是 background 简写，同权重、在后，连 background-image 一起重置：白天没有点（09 屏白天稿实测纯 #FFFFFF）。
//  .poster:nth-child(odd) { transform: rotate(-1.2deg) }   .poster:nth-child(even) { transform: rotate(1deg) }
//      ⇒ 第 1、3、5… 张歪 −1.2°，第 2、4、6… 张歪 +1°（绕自己中心转，不占位）。
//  点阵从内边距盒左上角起铺（background-origin: padding-box）：第一颗点心在边内 3.5、3.5。
//

import SwiftUI

struct STCorkBoard<Content: View>: View {
    var content: Content

    @Environment(\.colorScheme) private var scheme

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        let light = scheme == .light
        Group(subviews: content) { subviews in
            VStack(spacing: 14) {
                ForEach(Array(subviews.enumerated()), id: \.offset) { i, sv in
                    sv.rotationEffect(.degrees(i % 2 == 0 ? -1.2 : 1))
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(EdgeInsets(top: 17, leading: 15, bottom: 15, trailing: 15))
        .background {
            if light {
                ST.Color.pureWhite
            } else {
                ZStack {
                    ST.Color.panel2
                    STHalftone(color: ST.Color.hex(0x000000, 0.55), spacing: 7, radius: 1.0)
                        .padding(3)
                        .clipped()
                }
            }
        }
        .stBorder(3, ST.Color.black)
        .stDefaultMargin(top: 14)
    }
}
