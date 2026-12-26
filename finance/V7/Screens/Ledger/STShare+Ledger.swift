//
//  STShare+Ledger.swift
//  finance · v7 屏幕组 U4（51 屏「按店占比」：分段高柱 + 按大小排的行，颜色按店固定）
//
//  设计层的 `STSegBar` / `STRanked` / `STShare` 按序号上色（kit.js SHARE_C[i]）—— 第一名永远黑、第二名永远荧光黄。
//  简报要「颜色按店固定：房子 / 订阅黑、吃饭荧光黄、日用橙、其余灰阶」「换月不换色」：点「不算房子订阅」之后吃饭排第一，
//  按序号上色它就变黑了。所以这里照抄那三个组件的版式（kit.css `.share` `.segbar` `.ranked` `.rk`，数字一个没改），
//  只把颜色换成每份自己带的下标（`TrendData.Share.colorIndex` → `ST.Color.shareFill / shareText`）。
//  ⚠️ 建议设计层收编：给 `STSharePart` 加一个可选的 `colorIndex`（nil = 按序号），这个文件就可以删（写进 U4-NOTES ⑤）。
//

import SwiftUI

struct LedgerShareChart: View {
    var shares: [TrendData.Share]
    var currency: String

    @Environment(\.stEnglish) private var en

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            segBar
                .frame(maxHeight: .infinity)
            ranked
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
    }

    private static func fill(_ i: Int) -> Color {
        ST.Color.shareFill[min(max(i, 0), ST.Color.shareFill.count - 1)]
    }

    private static func ink(_ i: Int) -> Color {
        ST.Color.shareText[min(max(i, 0), ST.Color.shareText.count - 1)]
    }

    // MARK: 分段高柱（同 STSegBar）

    private var segBar: some View {
        STSegBarLayout(pcts: shares.map { CGFloat(max(0, $0.pct)) }) {
            ForEach(Array(shares.enumerated()), id: \.offset) { i, s in
                segment(s, last: i == shares.count - 1)
            }
        }
        .padding(2)
        .frame(width: 118)
        .stBorder(2, ST.Color.black)
    }

    private func segment(_ s: TrendData.Share, last: Bool) -> some View {
        VStack(spacing: 0) {
            ZStack {
                Self.fill(s.colorIndex)
                if s.pct >= 10 {
                    VStack(spacing: 0) {
                        STRich.plain(s.name)
                            .stType(.sans(.black, 11, lh: 1.2, em: 0.1))
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                        STRich.plain("\(LedgerFormat.whole(s.total, currency)) · \(s.pct)%")
                            .stType(.mono(8, lh: 1.4))
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .foregroundStyle(Self.ink(s.colorIndex))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            if !last {
                ST.Color.white.frame(height: 2)
            }
        }
    }

    // MARK: 按大小排的行（同 STRanked）

    private var ranked: some View {
        VStack(spacing: 0) {
            ForEach(Array(shares.enumerated()), id: \.offset) { i, s in
                if i > 0 { Spacer(minLength: 4) }
                row(s)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func row(_ s: TrendData.Share) -> some View {
        let fill = Self.fill(s.colorIndex)
        let mono = STType.mono(10, lh: 1)
        return HStack(alignment: .center, spacing: 6) {
            fill.frame(width: 10, height: 10).stBorder(1, ST.Color.black)
            Text(verbatim: s.name)
                .stType(.sans(.bold, 11, lh: 1))
                .stClipLine()
                .frame(width: en ? 74 : 62)
            ST.Color.hex(0xE8E6DF)
                .frame(height: 8)
                .overlay(alignment: .leading) {
                    GeometryReader { g in
                        fill.frame(width: g.size.width * CGFloat(min(max(s.pct, 0), 100)) / 100)
                    }
                }
                .frame(maxWidth: .infinity)
            Text(verbatim: LedgerFormat.whole(s.total, currency))
                .stType(mono)
                .lineLimit(1)
                .fixedSize()
                .frame(width: 44, alignment: .trailing)
            Text(verbatim: "\(s.pct)%")
                .stType(mono)
                .foregroundStyle(ST.Color.hex(0x666666))
                .lineLimit(1)
                .fixedSize()
                .frame(width: 26, alignment: .trailing)
        }
        .foregroundStyle(ST.Color.black)
    }
}
