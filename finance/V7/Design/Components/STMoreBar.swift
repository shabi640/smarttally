//
//  STMoreBar.swift —— kit.css `.more`（长页底部「往下还有」那一条）
//
//  .more { position: absolute; left: 16px; right: 16px; bottom: 30px; background: --black; color: --lime;
//          padding: 9px 12px; font: 700 10px/1 mono; letter-spacing: .1em; text-align: center;
//          border: 3px solid --black; white-space: nowrap; overflow: hidden }
//  白天：background #FFFFFF; color --black
//  下一版 · 小屏（设计 DA §3 T4、§4 #8，所有者已点头；D1 Q6）：一行写不下（原来两头被裁：「往」/「›」没了、英文「…r more」/「guid」）时，
//  在「 · 」处折成两行（W1：「·」留在上一行行尾、一段之内不断），照旧居中，10 号字、行高 1.5 = 15，条跟着长高；两头都不许切。
//  一行放得下（留 0.5 的浮点余量）= 原来那一个 `Text`（行高 1 = 10），位置一个像素不变；判据只看「一行放不放得下」，不按屏宽 ⇒ 402 英文也折（点名会变的 16 / 16b 英），
//  402 中文写得全，一点不动。读屏标签 = 原句。离屏底 30 → 16 那半归 G2，这一轮不做。
//

import SwiftUI

struct STMoreBar: View {
    let text: String
    var action: (() -> Void)?

    @Environment(\.colorScheme) private var scheme

    init(_ text: String, action: (() -> Void)? = nil) {
        self.text = text; self.action = action
    }

    var body: some View {
        let light = scheme == .light
        let bar = STMoreBarText(text: text)
            .foregroundStyle(light ? ST.Color.black : ST.Color.lime)
            .padding(.vertical, 12)          // padding 9 12 + 3px 边
            .padding(.horizontal, 15)
            .background(light ? ST.Color.pureWhite : ST.Color.black)
            .stBorder(3, ST.Color.black)
        if let action {
            // 读屏：钮自己的读屏子树去掉（它会把里面屏外探针的框并进来，钮的框从屏外 5 万点开始），读屏元素放在叠层上、框 = 条真占的地方；点按照旧。
            Button(action: action) { bar }.buttonStyle(STPressStyle())
                .stOneReadout(text, activate: action)
        } else {
            bar.stOneReadout(text)
        }
    }
}

/// 条上的字：一行放得下 = 原来的整串（`Text` 不折行 + `.frame(minWidth: 0, maxWidth: .infinity, alignment: .center).clipped()`：在条里居中、超出裁掉，一个像素不变）；
/// 放不下 = 只在「 · 」处折（行高 15，每行居中）。用 `STFitGate` 二选一（不用 `ViewThatFits` + `STFoldText(slack:)`：后者按「少报零点几的理想宽」排，一行那一支会比原来偏 0.7 点）。
struct STMoreBarText: View {
    var text: String

    static let oneLine = STType.mono(10, bold: true, lh: 1, em: 0.1)
    static let folded = STType.mono(10, bold: true, lh: 1.5, em: 0.1)

    var body: some View {
        STFitGate(slack: 0.5) {
            Text(verbatim: text).stType(Self.oneLine).stClipLine(alignment: .center)
            // 折好的每行居中；⚠️ `.multilineTextAlignment(.center)` 只能套在这一支上：套在一行那一支上，单行字会按「去掉行尾字距」居中，整条偏 0.5 点（402 中文差一个像素）
            STFoldLines(atoms: STFold.atoms(text), style: Self.folded, label: text, avoidOrphan: false, readout: false).multilineTextAlignment(.center)
            Text(verbatim: text).stType(Self.oneLine).fixedSize()
        }
    }
}

/// 二选一的排版：子视图 0 = 放得下时摆的（原来的整串）、子视图 1 = 放不下时摆的（折好的）、子视图 2 = 只量一行理想宽用的探针（`fixedSize` 的一行字，不显示）。
/// 给了有限的宽 `w`：探针的理想宽 ≤ `w` + `slack` = 摆子视图 0（按 `w` 给它宽，尺寸 / 位置全由它自己的链决定，和没套这层一模一样）；否则摆子视图 1（宽 `w`）。
/// 没选中的和探针摆到屏外。没给宽 = 子视图 0 的理想尺寸。
struct STFitGate: Layout {
    var slack: CGFloat = 0

    private static let offscreen: CGFloat = 50_000

    private func fits(_ w: CGFloat, _ subviews: Subviews) -> Bool {
        subviews[2].sizeThatFits(.unspecified).width <= w + slack
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count == 3 else { return subviews.first?.sizeThatFits(proposal) ?? .zero }
        guard let w = proposal.width, w.isFinite else { return subviews[0].sizeThatFits(.unspecified) }
        if fits(w, subviews) { return subviews[0].sizeThatFits(proposal) }
        return CGSize(width: w, height: subviews[1].sizeThatFits(ProposedViewSize(width: w, height: nil)).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 3 else {
            subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: proposal)
            return
        }
        let w = bounds.width
        let away = CGPoint(x: bounds.minX - Self.offscreen, y: bounds.minY)
        if fits(w, subviews) {
            subviews[0].place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(width: w, height: bounds.height))
            subviews[1].place(at: away, anchor: .topLeading, proposal: ProposedViewSize(width: w, height: nil))
        } else {
            subviews[1].place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(width: w, height: nil))
            subviews[0].place(at: away, anchor: .topLeading, proposal: ProposedViewSize(width: w, height: bounds.height))
        }
        subviews[2].place(at: away, anchor: .topLeading, proposal: .unspecified)
    }
}
