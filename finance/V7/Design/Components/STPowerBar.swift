//
//  STPowerBar.swift —— kit.js `power({ left, of, days, perDay, pace, on, state, capL, capR })` / kit.css `.pwr`
//
//  .pwr { margin-top: 12px; background: --black; color: --white; border: 3px solid --black; padding: 9px 12px 10px;
//         box-shadow: 4px 4px 0 --lime }
//  .pwr .k { flex; space-between; center; font: 400 10px/1 mono; letter-spacing: .24em; color: --lime }   「POWER · 本月电力」+ 节奏标签
//  .pwr .segs { margin-top: 8px; height: 10px }（20 格）
//  .pwr .cap { margin-top: 7px; flex; space-between; font: 400 10px/1.5 mono; color: #BDBDB5; letter-spacing: .04em }  .cap b { color: --white }
//  .pwr.low .segs i.on { background: --orange }   节奏标签：low → orange、out → paper、其余 lime（kit.js）
//  .pwr.out { background: repeating-linear-gradient(135deg, #111 0 7px, #1B1B1F 7px 14px); box-shadow: 4px 4px 0 #333 }  .out .k { color: #999 }
//  白天：.pwr { background: #FFFFFF; color: --black; border-color: --black }；.k → --lime-text；.cap → #4F4E4A；.cap b → --black；
//        .segs i → #E3E1D9；.pwr.out { background: repeating-linear-gradient(135deg, #F1EFE8 0 7px, #FFFFFF 7px 14px) }
//  英文：.pwr .k letter-spacing .14em
//  没有百分比：段 = 剩多少占多少，字全是钱数。
//  引导预览（D2，U11 提的，`obPreview: true`）：56 屏的预览条套在 `.ob` 里，kit.css `.ob .k { margin-top: 20px }`（本意是「PREVIEW · …」
//  那行小标题）同时选中了条里的 `.pwr .k` ⇒ 稿图里条内「POWER · 本月电力」那行往下多 20（条顶两边都在 575pt、条底稿图低 19.5）。
//  照稿就给这一行 20 的上外边距（条的 padding 3 + 9 不和它折叠）；默认 false = 街上那条。
//

import SwiftUI

struct STPowerBar: View {
    enum State: Hashable { case normal, low, out }

    /// 「POWER · 本月电力」
    var title: String?
    var pace: String?
    var on: Int
    var state: State = .normal
    var capL: STStripPart
    var capR: STStripPart
    /// 新手引导 56 屏的预览条（见文件头）。
    var obPreview: Bool = false

    @Environment(\.stEnglish) private var en
    @Environment(\.colorScheme) private var scheme

    /// 契约写法：left / of / days / perDay 直接拼成稿里那两句（中文「剩 £318 / 1,200」「还有 6 天 · 每天还能 £53」）。
    init(left: String, of: String, days: Int, perDay: String, pace: String? = nil, on: Int, state: State = .normal,
         capL: STStripPart? = nil, capR: STStripPart? = nil, title: String? = nil, obPreview: Bool = false) {
        let en = ST.isEnglish
        self.title = title; self.pace = pace; self.on = on; self.state = state; self.obPreview = obPreview
        self.capL = capL ?? STStripPart(en ? "\(left) left / \(of)" : "剩 \(left) / \(of)", bold: [left])
        self.capR = capR ?? STStripPart(en ? "\(days) days to go · per day \(perDay)" : "还有 \(days) 天 · 每天还能 \(perDay)", bold: [perDay])
    }

    /// 两句说明自己给。
    init(on: Int, pace: String? = nil, state: State = .normal, capL: STStripPart, capR: STStripPart, title: String? = nil,
         obPreview: Bool = false) {
        self.title = title; self.pace = pace; self.on = on; self.state = state; self.capL = capL; self.capR = capR
        self.obPreview = obPreview
    }

    var body: some View {
        let light = scheme == .light
        let capColor = light ? ST.Color.hex(0x4F4E4A) : ST.Color.hex(0xBDBDB5)
        let capBold = light ? ST.Color.black : ST.Color.white
        let kColor: Color = state == .out ? ST.Color.hex(0x999999) : (light ? ST.Color.limeText : ST.Color.lime)
        STFlow {
            HStack(alignment: .center, spacing: 0) {
                Text(verbatim: title ?? (en ? "POWER · THIS MONTH" : "POWER · 本月电力"))
                    .stType(.mono(10, lh: 1, em: en ? 0.14 : 0.24))
                    .foregroundStyle(kColor)
                    .lineLimit(1)
                    .fixedSize()
                Spacer(minLength: 8)
                if let pace {
                    STTag(pace, style: state == .low ? .orange : state == .out ? .paper : .lime)
                }
            }
            .padding(.top, obPreview ? 20 : 0)     // `.ob .k { margin-top: 20px }` 漏进条里（见文件头）
            STSegments(on: on, height: 10, onColor: state == .low ? ST.Color.orange : nil)
                .stMargin(top: 8)          // .pwr .segs { margin-top: 8px }（覆盖 STSegments 自带的 10：用覆盖键，默认键是内层赢）
            STFlexRow(gap: 0) {
                cap(capL, capColor, capBold)
                cap(capR, capColor, capBold)
            }
            .stDefaultMargin(top: 7)
        }
        .padding(.top, 12)
        .padding(.bottom, 13)
        .padding(.horizontal, 15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if state == .out {
                STStripes(a: light ? ST.Color.hex(0xF1EFE8) : ST.Color.hex(0x111111),
                          b: light ? ST.Color.pureWhite : ST.Color.hex(0x1B1B1F), width: 7)
            } else {
                light ? ST.Color.pureWhite : ST.Color.black
            }
        }
        .stBorder(3, ST.Color.black)
        .stHardShadow(state == .out ? ST.Color.hex(0x333333) : ST.Color.lime, 4)
        .stDefaultMargin(top: 12)
    }

    private func cap(_ p: STStripPart, _ c: Color, _ b: Color) -> some View {
        let t = STType.mono(10, lh: 1.5, em: 0.04)
        return STRich.text(STRich.runs(p.text, bold: p.bold), boldColor: b)
            .stType(t)
            .foregroundStyle(c)
            .stMinContentWidth(STMeasure.minContent(p.text, t))
    }
}
