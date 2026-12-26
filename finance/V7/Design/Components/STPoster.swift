//
//  STPoster.swift —— kit.js `poster({ when, t, s, pct, reward, done, ai, prize })` / kit.css `.poster`
//
//  .poster { background: --white; color: --black; border: 2px solid --black; padding: 12px 12px 10px; box-shadow: 4px 4px 0 --black }
//  .poster .tape { position: absolute; top: -9px; left: 50%; width: 72px; height: 16px; margin-left: -36px;
//                  background: rgba(216,255,42,.9); transform: rotate(-2deg) }
//  .poster .hd { display: flex; justify-content: space-between; align-items: center; font: 400 10px/1 mono; letter-spacing: .2em; color: #555 }
//              右边：done ? 「DONE」 : ai ? 「掌柜出题」 : 「OPEN」（英文 KEEPER'S PICK）
//  .poster .t  { margin-top: 8px; font: 900 16px/1.3; display: flex; align-items: center; gap: 8px; flex-wrap: wrap }   ai ⇒ 后面一个 tg('AI', 'lime')
//  .poster .s  { margin-top: 4px; font: 400 10px/1.6 mono; color: #555 }
//  .poster .pr { margin-top: 8px; height: 8px; background: #E5E3DA }   .pr i { height: 100%; background: #000; width: pct% }   （pct 没给就没有这条）
//  .poster .rw { margin-top: 8px; display: flex; justify-content: space-between; align-items: center; font: 700 11px/1 mono; letter-spacing: .06em }
//  .poster.done { background: --lime }   .done .hd, .done .s { color: #3A4A00 }   .done .pr { background: rgba(0,0,0,.15) }
//  英文：.t 15px；.rw { gap: 8px; font-size: 10px }，.rw 最后一段 text-align: right。
//  504（下一版 · 小屏，所有者 501–508 题）：.s 说明行放不下时只在「 · 」处折（`STFoldText`），不再段里断 / 孤词 / 拆「no-spend」。
//  没有白天覆盖（海报是纸，两种主题一样）。歪多少由 STCorkBoard 按序号定。
//

import SwiftUI

struct STPoster: View {
    var when: String
    var title: String
    var sub: String
    /// 进度 0…100；nil = 没有进度条
    var pct: Double?
    var reward: String
    var done: Bool = false
    var ai: Bool = false
    var prize: String?

    @Environment(\.stEnglish) private var en

    init(when: String, title: String, sub: String, pct: Double? = nil, reward: String,
         done: Bool = false, ai: Bool = false, prize: String? = nil) {
        self.when = when; self.title = title; self.sub = sub; self.pct = pct; self.reward = reward
        self.done = done; self.ai = ai; self.prize = prize
    }

    var body: some View {
        let dim = done ? ST.Color.hex(0x3A4A00) : ST.Color.hex(0x555555)
        let hd = STType.mono(10, lh: 1, em: 0.2)
        let rw = STType.mono(en ? 10 : 11, bold: true, lh: 1, em: 0.06)
        let state = done ? "DONE" : ai ? (en ? "KEEPER'S PICK" : "掌柜出题") : "OPEN"
        VStack(alignment: .leading, spacing: 0) {
            STFlexRow(center: true) {
                Text(verbatim: when).stType(hd).stMinContentWidth(STMeasure.minContent(when, hd))
                Text(verbatim: state).stType(hd).stMinContentWidth(STMeasure.minContent(state, hd))
            }
            .foregroundStyle(dim)

            titleRow.padding(.top, 8)

            // 504：说明行放不下一行时只在「 · 」处折、一段之内不拆（「no-spend」不拆）；一行放得下 / 系统折得合规 = 原来那个 `STRich.plain(sub)`
            let subType = STType.mono(10, lh: 1.6)
            STFoldText(sub, style: subType, hyphen: .whenSplit, judgeDots: true, wideJudged: true,
                       original: STRich.plain(sub).stType(subType).fixedSize(horizontal: false, vertical: true))
                .foregroundStyle(dim)
                .padding(.top, 4)

            if let pct {
                Rectangle()
                    .fill(done ? ST.Color.hex(0x000000, 0.15) : ST.Color.hex(0xE5E3DA))
                    .frame(height: 8)
                    .overlay(alignment: .leading) {
                        GeometryReader { g in
                            Rectangle().fill(ST.Color.hex(0x000000))
                                .frame(width: g.size.width * min(max(pct, 0), 100) / 100)
                        }
                    }
                    .padding(.top, 8)
            }

            STFlexRow(gap: en ? 8 : 0, center: true) {
                STRich.plain(reward).stType(rw).stMinContentWidth(STMeasure.minContent(reward, rw))
                if let prize, !prize.isEmpty {
                    STRich.plain(prize)
                        .stType(rw)
                        .multilineTextAlignment(en ? .trailing : .leading)
                        .frame(maxWidth: .infinity, alignment: en ? .trailing : .leading)
                        .stMinContentWidth(STMeasure.minContent(prize, rw))
                }
            }
            .padding(.top, 8)
        }
        .foregroundStyle(ST.Color.black)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(EdgeInsets(top: 14, leading: 14, bottom: 12, trailing: 14))
        .background(done ? ST.Color.lime : ST.Color.white)
        .stBorder(2, ST.Color.black)
        .stHardShadow(ST.Color.black, 4)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(ST.Color.hex(0xD8FF2A, 0.9))
                .frame(width: 72, height: 16)
                .rotationEffect(.degrees(-2))
                .offset(y: -7)
                .allowsHitTesting(false)
        }
    }

    /// .t：标题 + AI 标；一行放不下时 flex-wrap 把标签挤到下一行（行距 = gap 8）。
    private var titleRow: some View {
        let t = STRich.plain(title).stType(.sans(.black, en ? 15 : 16, lh: 1.3))
        return Group {
            if ai {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: 8) {
                        t.fixedSize()
                        STTag("AI", style: .lime)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        t.fixedSize(horizontal: false, vertical: true)
                        STTag("AI", style: .lime)
                    }
                }
            } else {
                t.fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
