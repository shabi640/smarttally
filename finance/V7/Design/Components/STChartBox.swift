//
//  STChartBox.swift —— kit.js `chartbox(h, r, body)` / kit.css `.chartbox`（图表印在一张纸上）
//
//  .chartbox { margin-top: 10px; background: --white; color: --black; border: 3px solid --black; padding: 10px 14px 12px }
//  .chartbox .h { display: flex; justify-content: space-between; font: 700 9px/1 mono; letter-spacing: .18em; color: #666;
//                 text-transform: uppercase; margin-bottom: 10px }
//  没有白天覆盖（纸白两种主题一样）。英文标题长，两段放不下时按 flex-shrink 收窄、段内折行（51 屏英文稿就是两行）。
//  下一版 · 小屏（设计 DA §5 51 英 + §4 #12 / §3 R2，设计所有者已点头）：「两段各自不折行；之间至少留 12。并排放不下（左 + 12 + 右 > 行宽）→ 上下两行，都靠左，
//  左段在上」—— 判法和小票底那一行（R2-2）是同一个 `STMetaRow`（两段之间的空做成参数 `gap`）：放得下 = 原来的 `STFlexRow` 一个像素不变，放不下才叠；
//  每一段在叠开后自己比一行还宽时只在「 · 」处折（W1，`STFoldText`：一行放得下 = 原来那个 Text；段内不断，读屏标签 = 原句）。
//  窄屏（`\.stNarrow`，窗口宽 < 402）按设计的 12；402 及更宽只认「真坏了」那一种（D1 Q6）：两段加起来连一行都放不下（原来的 `STFlexRow` 要把它们压窄、各折一半，51 英就是这样）⇒ gap = 0。
//  所以 402 上只有 51 英会变；51 中图例两段之间原来只隔一点点（< 12），402 上照旧一行，窄屏才叠。
//

import SwiftUI

/// 图表框头两段之间至少留的空（D1 Q6：402 只认「真坏了」，所以和窄屏不一样）。
enum STChartBoxGap {
    /// 两段之间至少留的空：窄屏 12；402 及更宽照旧只认「真坏了」（0），**唯独**左段以数字结尾、右段以数字开头时也要 12（两个数贴在一起读成一个数：「¥486,900」+「7 SHOPS」→「¥486,9007」）。
    static func minimum(title: String, right: String?, narrow: Bool) -> CGFloat {
        if narrow { return 12 }
        if let l = title.last, l.isNumber, let r = right?.first, r.isNumber { return 12 }
        return 0
    }
}

struct STChartBox<Content: View>: View {
    var title: String
    var right: String?
    var content: Content

    @Environment(\.stNarrow) private var narrow

    init(title: String, right: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title; self.right = right; self.content = content()
    }

    var body: some View {
        let h = STType.mono(9, bold: true, lh: 1, em: 0.18, upper: true)
        VStack(alignment: .leading, spacing: 0) {
            STMetaRow(gap: STChartBoxGap.minimum(title: title, right: right, narrow: narrow)) {   // 宽四：数字挨数字时 402 也要留 12（日元 402 英 51）
                STChartBoxHead(text: title, style: h).stMinContentWidth(STMeasure.minContent(title, h))
                if let right, !right.isEmpty {
                    STChartBoxHead(text: right, style: h).stMinContentWidth(STMeasure.minContent(right, h))
                }
            }
            .foregroundStyle(ST.Color.hex(0x666666))
            .padding(.bottom, 10)
            content
        }
        .foregroundStyle(ST.Color.black)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(EdgeInsets(top: 13, leading: 17, bottom: 15, trailing: 17))
        .background(ST.Color.white)
        .stBorder(3, ST.Color.black)
        .stDefaultMargin(top: 10)
    }
}

/// 图表框头上的一段字：一行放得下 = 原来的 `STRich.plain(字).stType(h)`；叠开后一行放不下 = 只在「 · 」处折（W1）。
struct STChartBoxHead: View {
    var text: String
    var style: STType

    var body: some View {
        STFoldText(text, style: style, original: STRich.plain(text).stType(style))
    }
}
