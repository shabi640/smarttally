//
//  STStatementCard.swift —— kit.js `stmt({ m, sub, total, note, full, held })` / kit.css `.stmt` `.stmts`（架上的月结单）
//
//  .stmts { margin-top: 10px; display: grid; gap: 10px }                                    ⇒ STStatementShelf
//  .stmt { background: --white; color: --black; border: 3px solid --black; padding: 10px 12px 12px; display: grid;
//          grid-template-columns: 1fr auto; gap: 10px; align-items: center;
//          mask: linear-gradient(#000 0 0) top/100% calc(100% - 7px) no-repeat,
//                conic-gradient(from -45deg at bottom, #0000, #000 1deg 89deg, #0000 90deg) bottom/12px 7px repeat-x }  ⇒ STZigzagBottom
//  ⚠️ 下面这些 grid 的写法是 1.0 / 稿图的老排法（左右两列）；**小屏这一轮起（所有者 501–508 题 503 A）所有宽都改成两层**，见本段末尾。
//  .stmt .l b { display: block; font: 900 15px/1.2; letter-spacing: .08em }
//  .stmt .l span, .stmt .r span { display: block; font: 400 9px/1.5 mono; color: #555; letter-spacing: .02em; margin-top: 3px }
//  .stmt .r { text-align: right; padding-right: 40px }   .stmt.held .r { padding-right: 82px }
//  .stmt .r b { font: 400 22px/1 Anton }   ← inline，不是 block：它和 .r 自己的支柱（Noto 17px / 1.4，来自 .phone）同一行，
//      行盒 = 支柱与 Anton 22/1 按基线对齐后的并集：顶由 Anton 定（基线离顶 20.32），底由支柱定（基线下 4.49，Anton 自己只到 1.68）
//      ⇒ 这一行高 24.81 而不是 22：数字下面多 2.81（Noto A/D 1.16/0.288、Anton 1.1763/0.3291 实算）。
//  .stmt .seal2 { position: absolute; right: 10px; top: 50%; margin-top: -16px; width: 32px; height: 32px; place-items: center;
//                 border: 3px solid #999; color: #999; font: 900 14px/1; transform: rotate(-10deg) }   「结」/ 英文 DONE
//  .stmt .seal2.full { border-color: #6F8A00; color: #6F8A00 }
//  .stmt .seal3 { position: absolute; right: 50px; ...同尺寸; background: --lime; border: 3px solid #6F8A00; color: #3A4A00;
//                 font: 900 14px/1; transform: rotate(8deg) }   「守」/ 英文 HELD（只有 held 才有；DOM 在 seal2 前 ⇒ 压在下面）
//  [data-theme="light"] .stmt { box-shadow: inset 0 0 0 2px --black; background: #FFFFFF; border: 0; padding: 12px 14px 14px }
//  英文：.stmt .l b { letter-spacing: .02em; font-size: 14px }（稿图的英文 HELD / DONE 比 32 宽、居中溢出两边 —— 稿图的 CSS 副作用，1.0 里也这样；**小屏这一轮起 App 里不照抄**：字缩到框里，见下）
//  1fr auto：auto 列先长到 max-content，1fr 列拿剩下的（不低于自己的 min-content）⇒ 10 屏「10 月」被挤成两行 ⇒ 这就是下面改两层的原因（左列一两个字宽、「·」在行首、孤字「满」）。
//  章的位置相对内边距盒：夜街边 3 ⇒ 离外右边 13 / 53；白天没边 ⇒ 10 / 50。
//  下一版 · 小屏（所有者 501–508 题 503 A；设计 DA §3 M1 + §4 #11、题 503）：**所有宽都是两层**（同一个架子上的卡一律两层）：
//   · 上层（高 36）：月份靠左、一行不折；金额靠右，右缘离卡右边仍是「内边距 + 82（有「守」章）/ + 40（没有）」（原来 `.r` 的 `padding-right`）；月份和金额竖直居中对齐。
//     两枚章的左右位置一点不变（白天离右 10 / 50，夜里 13 / 53），竖直对上层居中（原来是对整张卡）。上层高按 36 算（章转角后的外框 ≈ 37 不碰下层）。
//   · 下层：原左列那串小字（`sub`）一行、原金额下面那句（`note`）再一行，都从卡左内边起、占整行宽、靠左；两行之间隔 3，上下两层之间也隔 3；字号颜色照旧（mono 9 / 1.5、#555、字距 .02em）。
//     放不下一行时两行都只在「 · 」处折（`STFoldText`，靠左；一段自己比一行宽就段内折）。卡变矮，下面整页往上挪。`.stmt` 的锯齿底、边、内边距不动。
//   · 两枚小章（一枚「守」/ HELD、一枚「结」/ DONE）两种语言都两枚间距 ≥ 2（M1，`STSealFit`）：英文 HELD 38.2 / DONE 40.7 比框（32）宽，稿图里字压出框；App 里两枚用同一个字号，
//     让 DONE 的字宽 ≤ 23（框 32 − 两条 3 的边 − 左右各 1.5 的空，字号 ≈ 7.9），框的大小、位置、角度、颜色不变；两枚本来就不再压上，缩 0.85 那一档不触发；中文「守」「结」14 号、一个像素不变。
//

import SwiftUI

struct STStatementCard: View {
    var month: String
    var sub: String
    var total: String
    var note: String
    /// 收摊满月：「结」章是深荧光绿（否则灰）
    var full: Bool = true
    /// 电力守住了：多一个「守」章
    var held: Bool = false
    var action: (() -> Void)?

    @Environment(\.stEnglish) private var en
    @Environment(\.colorScheme) private var scheme
    /// 卡自己的宽（`onGeometryChange` 量；第一帧还没量到 = 0 = 原样排）。
    @State private var cardWidth: CGFloat = 0

    init(month: String, sub: String, total: String, note: String, full: Bool = true, held: Bool = false,
         action: (() -> Void)? = nil) {
        self.month = month; self.sub = sub; self.total = total; self.note = note
        self.full = full; self.held = held; self.action = action
    }

    var body: some View {
        // 量「给卡的宽」而不是卡自己的宽：金额放不下时卡的内容（不折的字）会把卡撑得比给它的宽还宽，量卡自己就会以为放得下。
        // `STClampedWidth` 里第二个子视图（`Color.clear`）由它明确给「给的宽」，量到的就是真宽。
        STClampedWidth {
            if let action {
                Button(action: action) { card }.buttonStyle(STPressStyle())
            } else {
                card
            }
            Color.clear
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { cardWidth = $0 }
        }
    }

    /// 上层的高（月份 + 金额 + 两枚章的那一层）：章转角后的外框 ≈ 37，按 36 算（所有者 503 A）。
    static let upperHeight: CGFloat = 36
    /// 上下两层之间、下层两行之间的空。
    static let layerGap: CGFloat = 3

    private var card: some View {
        let light = scheme == .light
        let mType = STType.sans(.black, en ? 14 : 15, lh: 1.2, em: en ? 0.02 : 0.08)
        let sType = STType.mono(9, lh: 1.5, em: 0.02)
        let tType = STType.display(22, lh: 1)
        let sealPad: CGFloat = held ? 82 : 40
        let insets = light ? EdgeInsets(top: 12, leading: 14, bottom: 14, trailing: 14)
                           : EdgeInsets(top: 13, leading: 15, bottom: 15, trailing: 15)
        // 位数多时（宽二）：金额先缩（不小于 0.7 倍）、还不够两枚章挪到下层右边（见 `STStatementFit`）
        let plan = STStatementFit.plan(innerWidth: cardWidth - insets.leading - insets.trailing,
                                       monthWidth: STMeasure.width(month, mType), sealPad: sealPad,
                                       totalWidth: { (size: CGFloat) -> CGFloat in STMeasure.width(total, .display(size, lh: 1)) })
        let padR: CGFloat = plan.sealsBelow ? 0 : sealPad
        let grey = ST.Color.hex(0x555555)
        return VStack(alignment: .leading, spacing: Self.layerGap) {
            // 上层：月份靠左一行不折、金额靠右（右缘离卡右边 = 内边距 + padR）、竖直居中对齐
            HStack(alignment: .center, spacing: 10) {
                STRich.plain(month).stType(mType).lineLimit(1).fixedSize()
                Spacer(minLength: 0)
                Text(verbatim: total).stType(plan.totalSize == STStatementFit.fullSize ? tType : .display(plan.totalSize, lh: 1)).lineLimit(1).fixedSize()
                    .padding(.bottom, 2.81)
            }
            .padding(.trailing, padR)
            .frame(height: Self.upperHeight)
            // 下层：两行小字各占整行宽、靠左；放不下只在「 · 」处折
            Group {
                smallLine(sub, type: sType).foregroundStyle(grey)
                smallLine(note, type: sType).foregroundStyle(grey)
            }
            .padding(.trailing, plan.sealsBelow ? sealPad : 0)
        }
        .foregroundStyle(ST.Color.black)
        .padding(insets)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack {
                light ? ST.Color.pureWhite : ST.Color.white
                Rectangle().strokeBorder(ST.Color.black, lineWidth: light ? 2 : 3)
            }
        }
        // 两枚章：左右位置照旧（离卡右边 10 / 50、夜里 13 / 53），竖直对上层居中（章框 32、上层中心离卡顶 = 上内边距 + 18）
        .overlay(alignment: .topTrailing) {
            if held {
                seal(en ? "HELD" : "守", ink: ST.Color.hex(0x3A4A00), edge: ST.Color.hex(0x6F8A00), fill: ST.Color.lime, angle: 8, scale: sealScale)
                    .offset(x: -(light ? 50 : 53), y: sealY(plan, insets))
            }
        }
        .overlay(alignment: .topTrailing) {
            let c = full ? ST.Color.hex(0x6F8A00) : ST.Color.hex(0x999999)
            seal(en ? "DONE" : "结", ink: c, edge: c, fill: nil, angle: -10, scale: sealScale)
                .offset(x: -(light ? 10 : 13), y: sealY(plan, insets))
        }
        .compositingGroup()
        .clipShape(STZigzagBottom())
    }

    /// 章框顶离卡顶多远：上层居中；挪到下面时对下层两行（≈ 30 高）居中。
    private func sealY(_ plan: STStatementFit.Plan, _ insets: EdgeInsets) -> CGFloat {
        let center = plan.sealsBelow ? Self.upperHeight + Self.layerGap + STStatementFit.lowerBandHeight / 2 : Self.upperHeight / 2
        return insets.top + center - STSealFit.box / 2
    }

    /// 下层的一行小字：一行放得下 = 原来那个 `Text`；放不下只在「 · 」处折、靠左（`STFoldText`，读屏标签 = 原句）。
    @ViewBuilder private func smallLine(_ text: String, type: STType) -> some View {
        if text.isEmpty {
            STRich.plain(text).stType(type)
        } else {
            STFoldText(text, style: type, hyphen: .whenSplit, judgeDots: true, original: STRich.plain(text).stType(type))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// 章里字的字号：中文 14；英文 HELD / DONE 缩到 DONE 的字宽 ≤ 23（`STSealFit.englishSize`），两枚同一个字号。
    private var sealFontSize: CGFloat { en ? STSealFit.englishSize : STSealFit.chineseSize }

    /// 两枚章一起缩多少（1 = 不缩；见 `STSealFit`）。只有 `held`（两枚都在）才可能压上；字缩进框之后两种语言都是 1。
    private var sealScale: CGFloat {
        guard held else { return 1 }
        return STSealFit.scale(heldText: STSealFit.textWidth(en ? "HELD" : "守", size: sealFontSize),
                               doneText: STSealFit.textWidth(en ? "DONE" : "结", size: sealFontSize),
                               distance: STSealFit.distance)
    }

    private func seal(_ t: String, ink: Color, edge: Color, fill: Color?, angle: Double, scale: CGFloat = 1) -> some View {
        Text(verbatim: t)
            .stType(.sans(.black, sealFontSize, lh: 1))
            .foregroundStyle(ink)
            .lineLimit(1)
            .fixedSize()
            .frame(width: 32, height: 32)
            .background {
                ZStack {
                    if let fill { fill }
                    Rectangle().strokeBorder(edge, lineWidth: 3)
                }
            }
            .scaleEffect(scale)
            .rotationEffect(.degrees(angle))
            .allowsHitTesting(false)
    }
}

/// 月结单上两枚章（「守」/ HELD 压在「结」/ DONE 左边，框 32 × 32 + 3px 边，转 8° / −10°）之间的距离规矩（M1：两枚之间至少 2）。纯函数，单测钉。
/// 字比框宽时溢出两边（稿图的英文 14 号 HELD / DONE）：算外框时按字宽算；App 里英文字缩到框里（`englishSize`，字宽 ≤ 23），两枚都在框内，不再压上，不缩那一档就够。
enum STSealFit {
    /// 两枚之间至少留的空。
    static let minBetween: CGFloat = 2
    /// 框的边长；两枚章的中心相距（夜街 53 − 13、白天 50 − 10 都是 40）。
    static let box: CGFloat = 32
    static let distance: CGFloat = 40
    static let heldAngle: Double = 8
    static let doneAngle: Double = -10
    /// 缩放的两档：不缩，压上了缩到 0.85（设计 DA §3 M1 给的；字距本来就是 0，没有可收的）。
    /// 本机实测（CoreText 量字宽）：英文 HELD 38.2 / DONE 40.7 宽，不缩时两枚之间 −1.2（压着），0.85 时 5.0；中文「守」「结」14，不缩就有 3.4。
    static let scales: [CGFloat] = [1, 0.85]

    /// 中文「守」「结」的字号（稿图 14；不变）。
    static let chineseSize: CGFloat = 14
    /// 字最宽能到多少：框 32 − 两条 3 的边 − 左右各 1.5 的空（所有者 503 A，总控定）。
    static let maxTextWidth: CGFloat = 23
    /// 英文 HELD / DONE 的字号：两枚用同一个，取 14 往下按 0.1 缩到「两枚里最宽的那个字」≤ 23 的第一个（本机量：DONE 在 14 号 40.7、HELD 38.2，结果约 7.9）。
    static let englishSize: CGFloat = {
        var size = chineseSize
        while size > 4, max(textWidth("HELD", size: size), textWidth("DONE", size: size)) > maxTextWidth { size = (size * 10).rounded() / 10 - 0.1 }
        return size
    }()

    /// 章里那个字（黑体 900、不加字距，默认 14 号）的宽。
    static func textWidth(_ t: String, size: CGFloat = 14) -> CGFloat { STMeasure.width(t, .sans(.black, size, lh: 1)) }

    /// 章转 `degrees` 度之后外框的半宽：框和字（高 14）取宽的那个。
    static func halfExtent(text: CGFloat, degrees: Double, scale: CGFloat) -> CGFloat {
        let t = abs(degrees) * .pi / 180
        let c = CGFloat(cos(t)), s = CGFloat(sin(t))
        let boxHalf = (box * c + box * s) / 2
        let textHalf = (text * c + 14 * s) / 2
        return max(boxHalf, textHalf) * scale
    }

    /// 两枚章之间的空（负 = 压着）。
    static func gap(heldText: CGFloat, doneText: CGFloat, distance: CGFloat, scale: CGFloat) -> CGFloat {
        distance - halfExtent(text: heldText, degrees: heldAngle, scale: scale) - halfExtent(text: doneText, degrees: doneAngle, scale: scale)
    }

    /// 第一个让两枚之间 ≥ 2 的比例（都不够取最小的那档）。
    static func scale(heldText: CGFloat, doneText: CGFloat, distance: CGFloat) -> CGFloat {
        for s in scales where gap(heldText: heldText, doneText: doneText, distance: distance, scale: s) >= minBetween { return s }
        return scales.last ?? 1
    }
}

/// 宽永远等于给它的宽（里面的内容再宽也不撑大自己；只量不撑）：第一个子视图是内容，第二个是只用来量宽的 `Color.clear`，摆的时候明确给它「给的宽」。
/// 给 `onGeometryChange` 量「给的宽」用：位数多时里面不折的字会把容器撑宽，量容器自己（或同一个 `VStack` 里的兄弟）量到的是被撑宽的数，
/// 判「放得下」就永远放得下了（实拍 63：第一张带「守」章的卡比别的卡宽 8 点）。
struct STClampedWidth: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let sv = subviews.first else { return .zero }
        let w = proposal.width ?? sv.sizeThatFits(.unspecified).width
        return CGSize(width: w, height: sv.sizeThatFits(ProposedViewSize(width: w, height: nil)).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: nil))
        if subviews.count > 1 {
            subviews[1].place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: 0))
        }
    }
}

/// 月结单上层（月份 + 金额 + 两枚章）放不下时的排法（宽二）：① 放得下 = 原样（22 号、章在上层右边）；② 金额从 22 往下缩（每档 1，不小于 0.7 倍 = 15.4）；
/// ③ 缩到最小还放不下 = 两枚章挪到下层右边（下面两行小字右边让出章的宽），金额占上层整行（右边不再留章位）、再按 ② 缩到放得下。纯函数，单测钉。
enum STStatementFit {
    static let fullSize: CGFloat = 22
    static let minScale: CGFloat = 0.7
    /// 月份和金额之间至少留的空：`HStack(spacing: 10)` 里月份、`Spacer`、金额三块，两处间距各 10，Spacer 一点宽也占着这两个 10。
    static let gap: CGFloat = 20
    /// 章挪到下层以后，对下层两行（13.5 + 3 + 13.5）居中用的高。
    static let lowerBandHeight: CGFloat = 30

    struct Plan: Equatable {
        var totalSize: CGFloat
        var sealsBelow: Bool
    }

    static func sizes() -> [CGFloat] {
        var out: [CGFloat] = []
        var s = fullSize
        let floorSize = fullSize * minScale
        while s > floorSize { out.append(s); s -= 1 }
        out.append(floorSize)
        return out
    }

    /// `innerWidth` = 卡去掉左右内边距的宽（0 = 还没量到 = 原样）；`sealPad` = 章在上层右边占的宽（82 守 + 结 / 40 只有结）。
    static func plan(innerWidth: CGFloat, monthWidth: CGFloat, sealPad: CGFloat, totalWidth: (CGFloat) -> CGFloat) -> Plan {
        guard innerWidth > 1 else { return Plan(totalSize: fullSize, sealsBelow: false) }
        let eps: CGFloat = 0.01
        func firstFit(_ avail: CGFloat) -> CGFloat? { sizes().first { totalWidth($0) <= avail + eps } }
        if let s = firstFit(innerWidth - sealPad - monthWidth - gap) { return Plan(totalSize: s, sealsBelow: false) }
        let s = firstFit(innerWidth - monthWidth - gap) ?? fullSize * minScale
        return Plan(totalSize: s, sealsBelow: true)
    }
}

/// .stmts { margin-top: 10px; display: grid; gap: 10px } —— 月结单一张张竖着码。
struct STStatementShelf<Content: View>: View {
    var content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }
    var body: some View {
        VStack(spacing: 10) { content }
            .frame(maxWidth: .infinity)
            .stDefaultMargin(top: 10)
    }
}
