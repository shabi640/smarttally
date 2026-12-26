//
//  STKeeperBubble.swift —— kit.js `sk(text, { paper })` / kit.css `.sk`
//
//  .sk { margin-top: 12px; display: flex; gap: 10px; align-items: flex-start }
//  .sk .av { 40×40; background: --black; color: --lime; font: 400 17px/1 Anton; border: 2px solid --lime }   「掌」/ 英文「K」
//  .sk .bx { flex: 1; background: --black; color: --white; padding: 10px 12px; font: 500 13px/1.55; border: 2px solid --black }
//  .sk .bx b { color: --lime; font-weight: 900 }
//  .sk .bx::before { left: -9px; top: 12px; border: 7px solid transparent; border-right-color: --black; border-left: 0 }  ← 左三角
//  .sk.paper .bx { background: --white; color: --black; border-color: --black }   .paper .bx b { color: --black }
//  白天：.sk .bx { background: #FFFFFF; color: --black; border-color: --black }；.bx b → --lime-text；.sk.paper .bx { background: #F1EFE8 }
//

import SwiftUI

struct STKeeperBubble: View {
    var text: STStripPart
    var paper: Bool = false

    @Environment(\.stEnglish) private var en
    @Environment(\.colorScheme) private var scheme

    init(text: STStripPart, paper: Bool = false) { self.text = text; self.paper = paper }
    init(_ text: String, bold: [String] = [], paper: Bool = false) { self.text = STStripPart(text, bold: bold); self.paper = paper }

    var body: some View {
        let light = scheme == .light
        let bg: Color = paper ? (light ? ST.Color.hex(0xF1EFE8) : ST.Color.white) : (light ? ST.Color.pureWhite : ST.Color.black)
        let fg: Color = (paper || light) ? ST.Color.black : ST.Color.white
        // 白天的纸白气泡加粗也是 --lime-text：kit.css `[data-theme="light"] .sk .bx b`（402 行）与 `.sk.paper .bx b`（240 行）权重相同、前者写在后面，所以前者赢。
        // （A3 交付时指出，总控 11-11 改；原来白天纸白一律黑。影响 90 的空状态与 07 / 18 掌柜带路页的白天版。）
        let boldColor: Color = light ? ST.Color.limeText : (paper ? ST.Color.black : ST.Color.lime)
        HStack(alignment: .top, spacing: 10) {
            STKeeperAvatar(side: 40, size: 17)
            STKeeperBubbleText(text: text, boldColor: boldColor)
                .foregroundStyle(fg)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 12)
                .padding(.horizontal, 14)
                .background(bg)
                .stBorder(2, ST.Color.black)
                .overlay(alignment: .topLeading) {
                    STLeftTriangle().fill(ST.Color.black).frame(width: 7, height: 14).offset(x: -7, y: 14)
                }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .stDefaultMargin(top: 12)
    }
}

/// 气泡里的字（500 13 / 1.55，加粗段 900 + 亮色）：402 及更宽 = 原来的 `STRich.text`；窄屏一行放不下时末行不留孤字（W2：一个汉字 / ≤ 6 个字母的词 / 一个金额，把前面那个词带下去，
/// 设计 DA §3 第一类，compact-switch 设计 D / I：07 英「…check and」/「pay.」、72 英「…never」/「do.」）。
/// `STFoldText` + `STFoldRich`：折得合规还是原来那个 `Text`，一块一块摆时每块带着自己那段的字重 / 颜色；读屏标签 = 原句。
/// `hyphen: .whenSplit`：72 英句里有「built-in」，系统折得合规时（SE 上）要留原视图，只有系统真在连字符处断了才接管。
struct STKeeperBubbleText: View {
    let text: STStripPart
    let boldColor: Color

    private var style: STType { .sans(.medium, 13, lh: 1.55) }
    private var boldStyle: STType { .sans(.black, 13, lh: 1.55) }

    private func original() -> some View {
        STRich.text(STRich.runs(text.text, bold: text.bold), boldFont: boldStyle.font, boldColor: boldColor).stType(style)
    }

    var body: some View {
        // `boldStyle`：判系统折得合不合规时按亮段分段量每块的宽（子视图量的宽每块向上取整，72 英九行的句子里加起来出 2、3 点，判错）。
        // `splitOnDots: false`：气泡里是整句的话，句子中间夹的「 · 」（06 英 / 中「吃饭铺本月 £388 · 12 次，…」）不是 W1 的小字分段，不按「只在 · 处断」一律接管（接管会多出一行、整屏往下挪）。
        STFoldText(text.text, style: style, avoidOrphan: true, hyphen: .whenSplit,
                   rich: text.bold.isEmpty ? nil : STFoldRich(text.text, bold: text.bold, color: boldColor, font: boldStyle.font, boldStyle: boldStyle),
                   splitOnDots: false, wideJudged: true, original: original())
    }
}

/// 掌柜头像（.sk .av / .aibar .av 的方块版）：黑底荧光黄「掌」/「K」+ 2px 荧光黄边。
struct STKeeperAvatar: View {
    var side: CGFloat = 40
    var size: CGFloat = 17
    var border: CGFloat = 2
    @Environment(\.stEnglish) private var en
    var body: some View {
        Text(verbatim: en ? "K" : "掌")
            .stType(.display(size, lh: 1))
            .foregroundStyle(ST.Color.lime)
            .frame(width: side, height: side)
            .background(ST.Color.black)
            .stBorder(border, ST.Color.lime)
    }
}

/// 朝左的实心三角（CSS border 三角：左 0、右 7、上下各 7 透明）。
struct STLeftTriangle: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.midY))
        p.closeSubpath()
        return p
    }
}
