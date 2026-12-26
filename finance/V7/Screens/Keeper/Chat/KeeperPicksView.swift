//
//  KeeperPicksView.swift
//  finance · v7 AI 接口批 · 贴纸与去处条（单元 A2；契约 docs/v7/ai/AI-CONTRACTS.md §3）
//
//  追问贴纸（稿图 85 / 86 / 88，kit.js `picks`）：一排 2–4 颗纸白方块贴纸（带荧光黄影子），点一颗 → `KeeperChatActions.shared.perform(chip.target)`
//  （默认是把字当下一句话发出去）。「看完整说明 ›」、「再试一次」也是它。卡后面那排斜贴的 `stk` 贴纸是卡自己的（`KeeperCardStickers`）。
//    .picks { flex; wrap; gap: 8px; margin-top: 8px }
//    .pk { background: --white; color: --black; border: 3px solid --black; padding: 9px 12px 8px; font: 900 13px/1; box-shadow: 3px 3px 0 --lime }
//    白天 .pk { #FFFFFF; 阴影黑 }   英文 .pk { 12px }
//  `lime` 的那颗（会改东西的）照 `.stk.lime` 的意思用荧光黄底（稿图的 `.pk` 没有这一档；85 / 86 / 88 都是纸白）。
//  去处条（稿图 86 / 87，kit.js `gostrip`）：黑条荧光黄边，荧光黄方块里一个图标、去了哪儿、一行小字，点一下再去一次。
//    .gostrip { margin-top: 8px; grid auto 1fr auto; gap: 10px; center; background: --black; color: --white; border: 3px solid --lime; padding: 8px 10px }
//    .ar { 26×26; --lime 底; 黑图标 15、线宽 2.6 }  .n { 900 14/1.25 }  .n small { block; mono 9/1.5 #BDBDB5 字距 .04em }  .cv { 荧光黄 chevR 16、线宽 2.6 }
//    白天：#FFFFFF 底、黑字、黑边；small #6A6A70；.cv 黑
//

import SwiftUI

struct KeeperPicksView: View {
    let model: KeeperPicksModel

    var body: some View {
        STFlexWrap(spacing: 8, lineSpacing: 8, alignment: .top) {
            ForEach(Array(model.items.enumerated()), id: \.offset) { _, chip in
                Button { model.tap(chip, actions: KeeperChatActions.shared) } label: {
                    KeeperPickLabel(title: chip.title, lime: chip.lime, look: look(chip))
                }
                .buttonStyle(STPressStyle())
                .disabled(model.isPast)
                .stTouchTarget()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .stDefaultMargin(top: 8)
    }

    /// 第四轮 W7（稿图 172）：问题过去之后整排灰掉；答过了的那一颗留实线边 + 勾。
    private func look(_ chip: KeeperChip) -> KeeperPickLabel.Look {
        guard model.isPast else { return .live }
        return model.took == chip.title ? .took : .off
    }
}

/// `.pk` 一颗。
/// 第四轮 W7（稿图 172，kit.css「第四轮」那一节）：`.picks.old .pk { box-shadow: none }`；
/// `.pk.off { background: transparent; color: --ink-3; border: 2px dashed --ink-3; padding: 10px 13px 9px }`（边薄 1、内边距多 1 ⇒ 外框和字的位置不变）；
/// `.pk.took { inline-flex; gap: 5px }`，勾 13×13、线宽 3.4，边照旧 3px 实线。--ink-3 = `ST.Color.ink3`（夜 #6A6A70、昼 #8B8A85）。
struct KeeperPickLabel: View {
    let title: String
    let lime: Bool
    var look: Look = .live

    enum Look: Equatable {
        /// 还能点（纸白 / 荧光黄、3px 黑边、硬影子）。
        case live
        /// 问题过去了：虚线边、灰字、没有影子。
        case off
        /// 问题过去了，当时点的就是这一颗：实线边 + 勾、没有影子。
        case took
    }

    @Environment(\.stEnglish) private var en
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let light = scheme == .light
        let off = look == .off
        HStack(spacing: 5) {
            if look == .took {
                STIcon("check", size: 13, strokeWidth: 3.4)
                    .foregroundStyle(ST.Color.black)
            }
            Text(verbatim: title)
                .stType(.sans(.black, en ? 12 : 13, lh: 1))
                .foregroundStyle(off ? ST.Color.ink3 : ST.Color.black)
                .lineLimit(1)
                .fixedSize()
        }
        .padding(EdgeInsets(top: 12, leading: 15, bottom: 11, trailing: 15))     // 9 12 8 + 3px 边（灰的：10 13 9 + 2px 虚线边）
        .background(off ? Color.clear : (lime ? ST.Color.lime : (light ? ST.Color.pureWhite : ST.Color.white)))
        .stBorder(3, off ? Color.clear : ST.Color.black)
        .stDashedBorder(2, off ? ST.Color.ink3 : Color.clear)
        .stHardShadow(look == .live ? (light ? ST.Color.black : ST.Color.lime) : Color.clear, 3)
        .accessibilityValue(look == .took ? Text(verbatim: L("选了这一颗", "chosen", en ? "en" : "zh-Hans")) : Text(verbatim: ""))
    }
}

struct KeeperGoStripView: View {
    let model: KeeperGoStripModel

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let light = scheme == .light
        // 再点一次这条去处条：带去页面办的那种先把预填放回去（预填取一次即清；第四轮 W3 · 清单 D8 ②，也让合并页第二次打开时仍预选说的那家）。
        // 不是带去页面办的、已经了结的、只开页没填格子的去处条，`rearm` 什么都不做。
        Button { AssistantPageHandoff.rearm(model); KeeperChatActions.shared.perform(model.target) } label: {
            HStack(alignment: .center, spacing: 10) {
                STIcon(model.icon, size: 15, strokeWidth: 2.6)
                    .foregroundStyle(ST.Color.black)
                    .frame(width: 26, height: 26)
                    .background(ST.Color.lime)
                KeeperGoStripText(title: model.title, sub: model.sub, light: light)
                    .frame(maxWidth: .infinity, alignment: .leading)
                STIcon("chevR", size: 16, strokeWidth: 2.6)
                    .foregroundStyle(light ? ST.Color.black : ST.Color.lime)
            }
            .padding(EdgeInsets(top: 11, leading: 13, bottom: 11, trailing: 13))    // 8 10 + 3px 边
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(light ? ST.Color.pureWhite : ST.Color.black)
            .stBorder(3, light ? ST.Color.black : ST.Color.lime)
            .contentShape(Rectangle())
        }
        .buttonStyle(STPressStyle())
        .stDefaultMargin(top: 8)
    }
}

struct KeeperGoStripText: View {
    let title: String
    let sub: String?
    let light: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            KeeperGoStripTitle(text: title)
                .foregroundStyle(light ? ST.Color.black : ST.Color.white)
            if let sub {
                KeeperGoStripSub(text: sub)
                    .foregroundStyle(light ? ST.Color.hex(0x6A6A70) : ST.Color.hex(0xBDBDB5))
            }
        }
    }
}

/// 去处条的标题（sans 900 14）：不带「 · 」「 › 」的 = 原来的 `Text`；带「 · 」的一行放不下（所有宽都接，`wideJudged: true`：402 及更宽系统折得合规 / 判不准留原视图），只在「 · 」后折、「·」留在上一行行尾，每一段一整块不拆
/// （W1 / W3，设计 D/answers.md 2.5：112 英「Subscription ·」/「Smart Tally Monthly」，产品名不拆）；带「 › 」的路径「›」不出现在行首。
/// `STFoldText(judgeDots: true)`：系统自己折得合规的，还是原来那个 `Text`，一个像素不挪；读屏标签 = 原句。
/// 卯：402 上系统自己的防孤字折法总把 112 英折成「Subscription · Smart」/「Tally Monthly」（产品名被拆），`STFoldText` 判不准就留了原样。
/// 带「 · 」的标题，`original:` 那个 `Text` 用的字把**最后一段**里的空格换成不断开的空格（U+00A0，写法同 `STDebtCap.glueCounts`；读屏标签仍是原句），
/// 系统就只能折在「·」后；最后一段自己比一行还宽时不换（`glued`，量到这一行多宽再定；还没量到当放得下）。
struct KeeperGoStripTitle: View {
    let text: String

    private static let style = STType.sans(.black, 14, lh: 1.25)

    /// 这一行（标题可用的宽）多宽；没量到 = 无穷大（先按放得下的排）。
    @State private var lineWidth: CGFloat = .infinity

    /// 带「 · 」的串：最后一段（最后一个「 · 」之后）里的空格换成不断开的空格 U+00A0；最后一段自己比 `lineWidth` 还宽、或没有空格、或没有「 · 」⇒ 原样。纯函数，单测直接测。
    static func glued(_ text: String, lineWidth: CGFloat) -> String {
        guard let r = text.range(of: " · ", options: .backwards) else { return text }
        let last = String(text[r.upperBound...])
        guard last.contains(" ") else { return text }
        let gluedLast = last.replacingOccurrences(of: " ", with: "\u{00A0}")
        guard STMeasure.width(gluedLast, style) <= lineWidth else { return text }
        return String(text[..<r.upperBound]) + gluedLast
    }

    var body: some View {
        if text.contains(" · ") {
            STFoldText(text, style: Self.style, judgeDots: true, glueArrows: true, wideJudged: true,
                       original: Text(verbatim: Self.glued(text, lineWidth: lineWidth)).stType(Self.style)
                           .accessibilityLabel(Text(verbatim: text)))   // 画的字里有 U+00A0；一行放得下走原视图，读屏标签要是原句
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { lineWidth = $0 }
        } else if text.contains(" › ") {
            STFoldText(text, style: Self.style, judgeDots: true, glueArrows: true, wideJudged: true, original: Text(verbatim: text).stType(Self.style))
        } else {
            Text(verbatim: text).stType(Self.style)
        }
    }
}

/// 去处条的小字（mono 9）：一行放不下只在「 · 」后折（所有宽都接，`wideJudged: true`）（W1：「·」留在上一行行尾、一段之内不断；没有「 · 」的整句末行不留孤字，
/// `STFoldText`：折得合规还是原来那个 `Text`；读屏标签 = 原句）。
struct KeeperGoStripSub: View {
    let text: String

    private static let style = STType.mono(9, lh: 1.5, em: 0.04)

    var body: some View {
        STFoldText(text, style: Self.style, avoidOrphan: !text.contains(" · "), naturalWrap: !text.contains(" · "),
                   wideJudged: true, original: STRich.plain(text).stType(Self.style))
    }
}
