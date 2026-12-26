//
//  STStatementCard.swift —— kit.js `stmt({ m, sub, total, note, full, held })` / kit.css `.stmt` `.stmts`（架上的月结单）
//
//  .stmts { margin-top: 10px; display: grid; gap: 10px }                                    ⇒ STStatementShelf
//  .stmt { background: --white; color: --black; border: 3px solid --black; padding: 10px 12px 12px; display: grid;
//          grid-template-columns: 1fr auto; gap: 10px; align-items: center;
//          mask: linear-gradient(#000 0 0) top/100% calc(100% - 7px) no-repeat,
//                conic-gradient(from -45deg at bottom, #0000, #000 1deg 89deg, #0000 90deg) bottom/12px 7px repeat-x }  ⇒ STZigzagBottom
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
//  英文：.stmt .l b { letter-spacing: .02em; font-size: 14px }（英文的 HELD / DONE 比 32 宽，居中溢出两边 —— 稿图就是这样）
//  1fr auto：auto 列先长到 max-content，1fr 列拿剩下的（不低于自己的 min-content）⇒ 10 屏「10 月」被挤成两行，照抄。
//  章的位置相对内边距盒：夜街边 3 ⇒ 离外右边 13 / 53；白天没边 ⇒ 10 / 50；竖直居中。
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

    init(month: String, sub: String, total: String, note: String, full: Bool = true, held: Bool = false,
         action: (() -> Void)? = nil) {
        self.month = month; self.sub = sub; self.total = total; self.note = note
        self.full = full; self.held = held; self.action = action
    }

    var body: some View {
        if let action {
            Button(action: action) { card }.buttonStyle(STPressStyle())
        } else {
            card
        }
    }

    private var card: some View {
        let light = scheme == .light
        let mType = STType.sans(.black, en ? 14 : 15, lh: 1.2, em: en ? 0.02 : 0.08)
        let sType = STType.mono(9, lh: 1.5, em: 0.02)
        let tType = STType.display(22, lh: 1)
        let padR: CGFloat = held ? 82 : 40
        let leftMin = max(STMeasure.minContent(month, mType), STMeasure.minContent(sub, sType))
        let rightMin = max(STMeasure.minContent(total, tType), STMeasure.minContent(note, sType)) + padR
        return STStatementGrid(gap: 10, leftMin: leftMin, rightMin: rightMin) {
            VStack(alignment: .leading, spacing: 0) {
                STRich.plain(month).stType(mType).fixedSize(horizontal: false, vertical: true)
                STRich.plain(sub).stType(sType).foregroundStyle(ST.Color.hex(0x555555))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 3)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .trailing, spacing: 0) {
                Text(verbatim: total).stType(tType).lineLimit(1).fixedSize()
                    .padding(.bottom, 2.81)
                STRich.plain(note).stType(sType).foregroundStyle(ST.Color.hex(0x555555))
                    .multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 3)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.trailing, padR)
        }
        .foregroundStyle(ST.Color.black)
        .padding(light ? EdgeInsets(top: 12, leading: 14, bottom: 14, trailing: 14)
                       : EdgeInsets(top: 13, leading: 15, bottom: 15, trailing: 15))
        .frame(maxWidth: .infinity)
        .background {
            ZStack {
                light ? ST.Color.pureWhite : ST.Color.white
                Rectangle().strokeBorder(ST.Color.black, lineWidth: light ? 2 : 3)
            }
        }
        .overlay(alignment: .trailing) {
            if held {
                seal(en ? "HELD" : "守", ink: ST.Color.hex(0x3A4A00), edge: ST.Color.hex(0x6F8A00), fill: ST.Color.lime, angle: 8)
                    .offset(x: -(light ? 50 : 53))
            }
        }
        .overlay(alignment: .trailing) {
            let c = full ? ST.Color.hex(0x6F8A00) : ST.Color.hex(0x999999)
            seal(en ? "DONE" : "结", ink: c, edge: c, fill: nil, angle: -10)
                .offset(x: -(light ? 10 : 13))
        }
        .compositingGroup()
        .clipShape(STZigzagBottom())
    }

    private func seal(_ t: String, ink: Color, edge: Color, fill: Color?, angle: Double) -> some View {
        Text(verbatim: t)
            .stType(.sans(.black, 14, lh: 1))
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
            .rotationEffect(.degrees(angle))
            .allowsHitTesting(false)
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

/// `grid-template-columns: 1fr auto; gap; align-items: center`，正好两个子视图（左 1fr、右 auto）。
/// 轨道算法（CSS Grid §12）：两列底 = 各自 min-content；auto 列长到 max-content 为止（不挤掉左列的 min-content）；
/// 剩下的都给 1fr 列。
struct STStatementGrid: Layout {
    var gap: CGFloat
    var leftMin: CGFloat
    var rightMin: CGFloat

    private func columns(_ W: CGFloat?, _ subviews: Subviews) -> (CGFloat, CGFloat) {
        let rightMax = subviews[1].sizeThatFits(.unspecified).width
        guard let W else { return (subviews[0].sizeThatFits(.unspecified).width, rightMax) }
        let avail = W - gap
        let right = min(rightMax, max(min(rightMin, rightMax), avail - leftMin))
        return (max(leftMin, avail - right), right)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count == 2 else { return .zero }
        let (l, r) = columns(proposal.width, subviews)
        let hl = subviews[0].sizeThatFits(ProposedViewSize(width: l, height: nil)).height
        let hr = subviews[1].sizeThatFits(ProposedViewSize(width: r, height: nil)).height
        return CGSize(width: proposal.width ?? (l + gap + r), height: max(hl, hr))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else { return }
        let (l, r) = columns(bounds.width, subviews)
        let pl = ProposedViewSize(width: l, height: nil), pr = ProposedViewSize(width: r, height: nil)
        let hl = subviews[0].sizeThatFits(pl).height, hr = subviews[1].sizeThatFits(pr).height
        subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.midY - hl / 2), anchor: .topLeading, proposal: pl)
        subviews[1].place(at: CGPoint(x: bounds.minX + l + gap, y: bounds.midY - hr / 2), anchor: .topLeading, proposal: pr)
    }
}
