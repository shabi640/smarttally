//
//  STGoalCard.swift —— kit.js `goal({ name, by, have, want, on, left, pace, done })` / kit.css `.goal`（金库里的一个存钱目标）
//
//  .goal { margin-top: 10px; background: --white; color: --black; border: 3px solid --black; padding: 10px 12px 12px }
//  .goal .h { display: flex; justify-content: space-between; align-items: center; font: 900 14px/1.2 }
//  .goal .h span { font: 400 9px/1 mono; color: #666; letter-spacing: .1em }
//  .goal .n { font: 400 28px/1 Anton; margin-top: 8px }   内容「£800 <small>/ £1,200</small>」
//  .goal .n small { font-size: 14px; color: #666 }       （同一行、按基线对齐；行高由 28 的支柱定）
//  .goal .segs { margin-top: 8px; height: 10px }   .goal .segs i { background: #E5E3DA }   .goal .segs i.on { background: --lime }
//      （[light] .segs i #E3E1D9 与 .goal .segs i 同权重、goal 那条在后 ⇒ 白天也是 #E5E3DA）
//  .goal .cap { display: flex; justify-content: space-between; font: 400 9px/1.5 mono; color: #555; margin-top: 6px; letter-spacing: .02em }
//  .goal.done { border-color: #6F8A00 }   .goal.done .segs i.on { background: #6F8A00 }
//  [data-theme="light"] .goal { box-shadow: inset 0 0 0 0 transparent }（等于没有，两种主题一样）
//  段条用 STSegments（20 格，gap 3）。
//  下一版 · 小屏（设计 DA §3 R2，所有者已点头；窄屏 = 窗口宽 < 402 才生效，402 及更宽不变）：底下那一行两段之间至少留 12，并排放不下就上下两行、都靠左（`STMetaRow`）；
//  叠开后某一段自己还比一行长，那一段只在「 · 」后折（W1）；放得下 = 原来的 `STFlexRow`，逐点同。
//

import SwiftUI

struct STGoalCard: View {
    var name: String
    /// 到哪天（「12.15 前」「不急」）
    var by: String
    var have: String
    var want: String
    /// 20 格里亮几格
    var on: Int
    /// 还差多少（「还差 £400」）
    var left: String
    /// 按现在的速度（「按每月 £300 · 2 个月到」）
    var pace: String
    var done: Bool = false

    init(name: String, by: String, have: String, want: String, on: Int, left: String, pace: String, done: Bool = false) {
        self.name = name; self.by = by; self.have = have; self.want = want; self.on = on
        self.left = left; self.pace = pace; self.done = done
    }

    var body: some View {
        let byType = STType.mono(9, lh: 1, em: 0.1)
        let capType = STType.mono(9, lh: 1.5, em: 0.02)
        let grey = ST.Color.hex(0x666666)
        VStack(alignment: .leading, spacing: 0) {
            STFlexRow(center: true) {
                STRich.plain(name).stType(.sans(.black, 14, lh: 1.2))
                    .stMinContentWidth(STMeasure.minContent(name, .sans(.black, 14, lh: 1.2)))
                STRich.plain(by).stType(byType).foregroundStyle(grey)
                    .stMinContentWidth(STMeasure.minContent(by, byType))
            }

            Text(numberLine).stType(.display(28, lh: 1))
                .lineLimit(1)
                .fixedSize()
                .padding(.top, 8)

            STSegments(on: on, total: 20, height: 10, gap: 3,
                       onColor: done ? ST.Color.hex(0x6F8A00) : ST.Color.lime,
                       offColor: ST.Color.hex(0xE5E3DA))
                .padding(.top, 8)

            STGoalCardCap(left: left, pace: pace, type: capType)
                .foregroundStyle(ST.Color.hex(0x555555))
                .padding(.top, 6)
        }
        .foregroundStyle(ST.Color.black)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(EdgeInsets(top: 13, leading: 15, bottom: 15, trailing: 15))
        .background(ST.Color.white)
        .stBorder(3, done ? ST.Color.hex(0x6F8A00) : ST.Color.black)
        .stDefaultMargin(top: 10)
    }

    /// 「£800 」+ 小一号灰的「/ £1,200」，一个 Text（两种字号同一基线）。
    private var numberLine: AttributedString {
        var a = AttributedString(have + " ")
        var b = AttributedString("/ " + want)
        b.font = STType.display(14).font
        b.foregroundColor = ST.Color.hex(0x666666)
        a += b
        return a
    }
}

/// 目标卡底下那一行（`.goal .cap`）：402 及更宽 = 原来的 `STFlexRow`；窄屏 = `STMetaRow(gap: 12)`，叠开后一段还放不下只在「 · 」后折（W1）。
struct STGoalCardCap: View {
    var left: String
    var pace: String
    var type: STType

    @Environment(\.stNarrow) private var narrow

    var body: some View {
        if narrow {
            STMetaRow(gap: STMetaRow.minGap) {
                segment(left)
                segment(pace)
            }
        } else {
            // 402 及更宽：两段一行放得下 = 原来的 `STFlexRow`（`STMetaRow` 放得下时就是它）；位数多、两段加起来比一行长（宽三：越南盾「VND 14,000,000 to go」被挤成「VND / 14,000,000 to / go」）
            // 就上下两行、都靠左（同窄屏）。gap 0：只在两段本身加起来放不下时才叠，放得下的一个像素不变。
            STMetaRow(gap: 0) {
                plain(left)
                plain(pace)
            }
        }
    }

    private func plain(_ s: String) -> some View {
        STRich.plain(s).stType(type).stMinContentWidth(STMeasure.minContent(s, type))
    }

    @ViewBuilder private func segment(_ s: String) -> some View {
        if s.isEmpty {
            plain(s)
        } else {
            STFoldText(s, style: type, original: STRich.plain(s).stType(type))
                .stMinContentWidth(STMeasure.minContent(s, type))
        }
    }
}
