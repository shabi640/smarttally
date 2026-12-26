//
//  STReceiptKV.swift —— kit.js `kv([k, v])` / kit.css `.rc .kv`（日结单那种「左粗字 · 右等宽」一行）
//
//  .rc .kv { display: flex; justify-content: space-between; align-items: baseline; padding: 4px 0;
//            border-bottom: 1px dotted #999; font: 400 11px/1.6 mono }      .kv:last-of-type { border-bottom: 0 }
//  .rc .kv b { font: 700 12px/1.6 }
//  kit.css 末尾（设计提交 6507fdb6 补的「单子的行」三条，kit.css 1005–1008）：
//  .rc .kv { gap: 12px }   .rc .kv b { flex: none; white-space: nowrap }   .rc .kv span { text-align: right }
//
//  V2B（11-11）照这三条排（`STFlexRow(gap: 12)`，同聊天卡的 `KeeperCardKV`）：
//  · 键：不收窄、不折行（`.lineLimit(1).fixedSize()`，不报 min-content ⇒ STFlexRow 不给它收窄）。
//  · 值：拿键和 12 之后剩下的全部宽，放不下就在这个宽里折行（不低于自己的 min-content：汉字一个字、英文一个词），每行靠右；
//    值那格 `.frame(maxWidth: .infinity, alignment: .trailing)` —— `STFlexRow` 把子视图按左上角放进 flex 宽里，SwiftUI 的
//    多行 Text 只报最长那行的宽，不撑满的话折了行的值整块贴在键后面、右边空一截。
//  这三条推翻了 D2 那一版（键也按 flex-shrink 收窄、就地折行，值靠左，间隙 0）—— 那一版是对着旧稿图量的：旧 66 稿「一行一 / 张」、
//  旧 38 英文稿「Changed your / mind?」（键折两行）。新稿图同一处：38 英文「Changed your mind?」一行不折、值「undo from the last
//  20 history / items」靠右折两行；61 中文「掌柜算的」一行、值「工资 3,200 − 固定账单 1,278 − 存 300 = / £1,622」靠右折两行。
//  键不再收窄 ⇒ 11-10 那一处「62 英文键 Statement 被收到 CoreText 量的 min-content、句尾 greedyTail 折到第二行」在这里不会再发生
//  （`STFlexRow.minSlack` 留着，给值那格和别的 STFlexRow 用）。
//
//  行高：稿图 PNG 里 kv 行一律 29.5（相邻点线的间距 29 / 30 交替）、值折两行的行 47.0（= 29.5 + 一行值 17.5）。
//  V2B 在新稿图上重量了一遍（`dots.py` 逐行找 #999 点线，@2x）：中文 62 五行点线 621.25 → 739.25（29 / 30 交替）；
//  英文 62 单行 30.0、值两行 47.0 ×3；英文 34 单行 30.0、值两行 47.0 ×2；中文 61 第一行（值两行）从小票顶 415 + 内边距 12
//  到第一条点线的底 474.0 = 47.0。和旧稿图一样，三条规矩没改行高。改完实拍（@3x，同一把尺）：英文 62 点线间距 47.33 / 29.33 /
//  47.33 / 47.00，中文 62 29.67 / 29.33 交替，英文 34 29.33 / 47.33 / 47.00 —— 都落在稿图数的 1/3pt 之内，`pngValueDrop` 不用动。
//  这里不加 `pngValueDrop` 时是 28.52（@3x 实拍 28.33 / 28.67 交替，K2 量的）；字在行里的位置两边一样（04「最大一张」行：键的墨迹顶
//  离上一条点线 9.5，稿图也是 9.5），差的那 1pt 全在字下面。
//  ⚠️ 本机 Chrome 1208（playwright 那份，Google Fonts 与打包字体各跑一次）照同一份 kit.css 排出来是 28.195（4 + 19.195 + 4 + 1，
//  键的行盒把值整个包住）—— 稿图是另一台机器出的（云端分支），出图的 Chrome 把等宽值那格的行盒排得比字低约 1pt，
//  CSS 推不出这 1pt。这里照稿图：值那格底下多撑 1（字不动，只撑行盒；值折行时同样多 1 —— 和稿图引擎「值的行盒低一截」同一个结果）。
//  想按本机 Chrome 的 28.2 走就把 `pngValueDrop` 改成 0 并把上下内边距按 Chrome 的取整重算（K2-NOTES ⑨）。
//  探针 `STReceiptKVProbeTests` 钉着：单行 29.5、值两行 47.0、长键（Changed your mind?）不折、只折值也是 47.0。
//
//  下一版 · 小屏（设计 DA §3 W1 / W2，所有者已点头；窄屏 = 窗口宽 < 402 才生效，402 及更宽一个像素不变）：值放不下折行时，有「 · 」的先只在「 · 」后断（「·」留在上一行行尾），
//  没有「 · 」的末行不留孤字（一个汉字 / ≤ 6 个字母的词 / 一个金额：把前面一个词带下去）；每行仍靠右。折出来的样子本来就合规的（系统自己折的）还是原来那个 `Text`
//  （`STFoldText`：原视图合规就留着，违规才一段一段摆）；读屏标签 = 原句。带 `**粗体**` 记号的值也接（所有宽，小屏这一轮：402 先接、窄屏随后接；读屏标签 = 去掉记号后的原句）。
//

import SwiftUI

struct STReceiptKV: View {
    var k: String
    var v: String
    var divider: Bool = true

    /// 值那格的行盒比字多往下撑多少（稿图 kv 行 29.5 − 这里不撑时 28.52 ≈ 1，见文件头「行高」）。
    static let pngValueDrop: CGFloat = 1
    /// `.rc .kv { gap: 12px }`（kit.css 末尾）。
    static let gap: CGFloat = 12

    init(k: String, v: String, divider: Bool = true) { self.k = k; self.v = v; self.divider = divider }

    /// 值里用 `**…**` 夹起来的段画成粗体（稿图 `.rc .kv b`：值里的 `<b>` 也是 sans 700 12px，116–121 单子上「→ **我欠小王 £24**」那几段）。
    /// 没有这个记号的值走原来的 `STRich.plain`，一个像素不变。
    static let boldMark = "**"

    static func plain(_ v: String) -> String { v.replacingOccurrences(of: boldMark, with: "") }

    var body: some View {
        let kt = STType.sans(.bold, 12, lh: 1.6)
        let vt = STType.mono(11, lh: 1.6)
        STFlexRow(gap: Self.gap, baseline: true) {
            // `.rc .kv b { flex: none; white-space: nowrap }`：不报 min-content = STFlexRow 不收窄它。
            STRich.plain(k)
                .stType(kt)
                .lineLimit(1)
                .fixedSize()
            // `.rc .kv span { text-align: right }`：占满 flex 给的宽、每行贴右。
            STReceiptKVValue(v: v, boldType: kt, valueType: vt)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.bottom, Self.pngValueDrop)
                .stMinContentWidth(STMeasure.minContent(Self.plain(v), vt))
        }
        .foregroundStyle(ST.Color.black)
        .padding(.vertical, 4)
        .padding(.bottom, divider ? 1 : 0)
        .overlay(alignment: .bottom) {
            if divider { STDashLine(color: ST.Color.hex(0x999999), width: 1, dotted: true) }
        }
        .frame(maxWidth: .infinity)
    }
}

/// 值那一格的字：带 `**…**` 的画成粗体，一行放不下时也接 `STFoldText`（所有宽，见下）；没有记号的：所有宽都是 `STFoldText`（见文件头）。
private struct STReceiptKVValue: View {
    var v: String
    var boldType: STType
    var valueType: STType

    private var marked: Bool { v.contains(STReceiptKV.boldMark) }

    private var markedRuns: [STRich.Run] {
        let pieces = v.components(separatedBy: STReceiptKV.boldMark)
        return pieces.enumerated().compactMap { i, t in t.isEmpty ? nil : STRich.Run(text: t, bold: i % 2 == 1) }
    }

    private func markedText() -> Text { STRich.text(markedRuns, boldFont: boldType.font) }

    var body: some View {
        if marked {
            // 带 `**` 记号的值（121 / 128 英「£24 → **£32** · ledger 11.22 & power too」）：所有宽都接折行件（去掉记号后的串当原句，粗体段用 `STFoldRich` 带着）；
            // 窄屏（393 / SE）原来是原样 `Text`、末行只剩「too」，小屏这一轮起也接（`wideJudged: true` 对窄屏不起作用，窄屏一行放不下就按规矩排）；402 一个像素不变。
            let plain = STReceiptKV.plain(v)
            if plain.isEmpty {
                markedText().stType(valueType)
            } else {
                STFoldText(plain, style: valueType, avoidOrphan: !plain.contains(" · "),
                           rich: STFoldRich(runs: markedRuns, font: boldType.font, boldStyle: boldType),
                           wideJudged: true, original: markedText().stType(valueType))
            }
        } else if !v.isEmpty {
            STFoldText(v, style: valueType, avoidOrphan: !v.contains(" · "), wideJudged: true, original: STRich.plain(v).stType(valueType))
        } else {
            STRich.plain(v).stType(valueType)
        }
    }
}
