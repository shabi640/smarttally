//
//  STAmountBox.swift —— kit.css `.amt2`（大金额框：进店页、弹层；永远纸白）
//
//  .amt2 { margin-top: 12px; background: --white; color: --black; border: 3px solid --black; padding: 8px 14px;
//          display: flex; align-items: baseline; justify-content: space-between; box-shadow: var(--shadow-pop) }
//  .amt2 small { font: 400 11px/1 mono; letter-spacing: .24em }      「£ GBP」
//  .amt2 b { font: 400 56px/1 Anton; letter-spacing: .01em }   b.ph { color: #AAA }（还没输入：「0」）
//  .sheet .amt2 { margin-top: 12px; box-shadow: 4px 4px 0 --lime }（弹层里两种主题都是 4px 荧光黄）
//  弹层中段放不下、正在能滑时（`\.stSheetRevealEnd` 非 nil）点它 = 把中段滚到底，让数字键盘全露（下一版小屏 N2，设计答复 151 末尾那条）；
//  放得下的弹层、页面上的（进店页）环境值是 nil：不加手势、不加读屏特征，什么都不发生，和改之前一样。
//
//  下一版 · 小屏（设计 DA §5 44 英，A1）：窄屏（`\.stNarrow`，窗口宽 < 402）上左边那串小字（「£ GBP · from current account」）和大数放不下一行时，
//  「大数优先：大数不缩、不让；左边小字放不下就在「 · 」处折成两行（「£ GBP ·」/「from current account」），和大数底对齐。只有大数自己就比框宽时才缩大数（下限 0.5，现在就有）」。
//  放得下 = 原来那一行（`ViewThatFits` 的第一支，一个像素不变）；放不下 = 左边折行（`STFoldText`）+ 底对齐 + 大数 `layoutPriority(1)`（先拿宽，自己比框宽才缩）。
//  402 及更宽：左边小字带「 · 」的（44 英，设计 A1 对所有宽）也走这一套（原来大数缩到约 76%）；不带「 · 」的永远是原来的 HStack（大数 `minimumScaleFactor(0.5)`）。DA §6 第 3 条（9 位数把整页撑宽）不在这一轮。
//
//  矮屏 / 字段收紧（环境值 `\.stPane` 的 `compactHeight` / `compactFields`，契约 §6.3、题 140 第 2 条；折叠屏支线 5612c654 搬来的读表）：
//  kit.css 1226–1227 `.duo .dpane .amt2 { padding: 5px 14px; margin-top: 10px }` `… .amt2 b { font-size: 46px }`：大数 46、竖向内边距 5 + 3（3 是边框，手机的 11 = 8 + 3）、距上 10；
//  横向 17、其余不动；弹层里也一样。两个开关里有一个开着就收（`compactHeight || compactFields`）；支线的判据是 `pane.kind != .phone && pane.compactHeight`，
//  主线上手机那一格（SE）也要能进，所以去掉 `kind` 那一半（表 5.4）。大数那一行在主线拆成了两个私有行结构（窄屏折行那一批），字号 `size` 当参数传进两个结构。
//  根上没人把这两个开关打开（`STPhoneTier.enabled == false`，环境值恒 `.phone`）⇒ 恒是 56 / 11 / 12，和改之前一个像素不差。
//

import SwiftUI

struct STAmountBox: View {
    /// 「£ GBP」
    var currency: String
    /// nil / 空 = 占位「0」（灰）
    var amount: String?

    @Environment(\.stInSheet) private var inSheet
    @Environment(\.stNarrow) private var narrow
    @Environment(\.stPane) private var pane

    init(currency: String, amount: String?) { self.currency = currency; self.amount = amount }

    var body: some View {
        let compact = pane.compactHeight || pane.compactFields
        let ph = (amount ?? "").isEmpty
        row(ph: ph, size: compact ? 46 : 56)
        .foregroundStyle(ST.Color.black)
        .padding(.vertical, compact ? 5 + 3 : 11)
        .padding(.horizontal, 17)
        .frame(maxWidth: .infinity)
        .background(ST.Color.white)
        .stBorder(3, ST.Color.black)
        .modifier(STAmountShadow(inSheet: inSheet))
        .modifier(STAmountRevealTap())
        .stDefaultMargin(top: compact ? 10 : 12)
    }
}

extension STAmountBox {
    /// 窄屏、或左边那串带「 · 」（44 英「£ GBP · from current account」，所有宽）：[原来那一行, 左边折行的那一行]；402 及更宽、左边不带「 · 」：原来那一行。`size` = 大数的字号（手机 56、矮屏 / 字段收紧 46）。
    @ViewBuilder fileprivate func row(ph: Bool, size: CGFloat) -> some View {
        let text = ph ? "0" : amount!
        if narrow || currency.contains(" · ") {
            ViewThatFits(in: .horizontal) {
                STAmountPlainRow(currency: currency, text: text, ph: ph, size: size)
                STAmountFoldedRow(currency: currency, text: text, ph: ph, size: size)
            }
        } else {
            STAmountPlainRow(currency: currency, text: text, ph: ph, size: size)
        }
    }
}

private let amountSmallType = STType.mono(11, lh: 1, em: 0.24)

/// 原来的一行：左边小字（理想宽）、至少 8 的空、右边大数（放不下缩，下限 0.5）。
private struct STAmountPlainRow: View {
    let currency: String
    let text: String
    let ph: Bool
    let size: CGFloat

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(verbatim: currency)
                .stType(amountSmallType)
                .fixedSize()
            Spacer(minLength: 8)
            Text(verbatim: text)
                .stType(.display(size, lh: 1, em: 0.01))
                .foregroundStyle(ph ? ST.Color.hex(0xAAAAAA) : ST.Color.black)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
    }
}

/// 放不下的一行：大数先拿宽（`layoutPriority(1)`，自己比框宽才缩），左边小字在「 · 」处折行，最后一行和大数的基线对齐。
private struct STAmountFoldedRow: View {
    let currency: String
    let text: String
    let ph: Bool
    let size: CGFloat

    var body: some View {
        HStack(alignment: .lastTextBaseline, spacing: 0) {
            STFoldText(currency, style: amountSmallType, original: Text(verbatim: currency).stType(amountSmallType))
            Spacer(minLength: 8)
            Text(verbatim: text)
                .stType(.display(size, lh: 1, em: 0.01))
                .foregroundStyle(ph ? ST.Color.hex(0xAAAAAA) : ST.Color.black)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .layoutPriority(1)
        }
    }
}

/// 弹层中段能滑时点大金额框 = 滚到底（环境值 `\.stSheetRevealEnd` 非 nil）；nil 时原样返回，不加手势、不加读屏特征。
/// 单个数框永远算「亮着」，点了做什么只认 `STSheetAmountTap.outcome`（亮着 + 能滚 ⇒ 滚；其余照旧 = 什么都不发生）。
/// 用 `simultaneousGesture` 不用 `onTapGesture`：记一张欠条 / 记一笔收入 / 报销到账那三张弹层把数框包在 `Button { showPad.toggle() }` 里（点框 = 展开 / 收起键盘），
/// 子视图的 `onTapGesture` 会把外面那个钮的点按吃掉；同时识别两边都照常走。
private struct STAmountRevealTap: ViewModifier {
    @Environment(\.stSheetRevealEnd) private var revealEnd

    func body(content: Content) -> some View {
        let outcome = STSheetAmountTap.outcome(lit: true, canReveal: revealEnd != nil)
        if outcome == .reveal, let revealEnd {
            content
                .contentShape(Rectangle())
                .simultaneousGesture(TapGesture().onEnded { revealEnd() })
        } else {
            content
        }
    }
}

private struct STAmountShadow: ViewModifier {
    var inSheet: Bool
    func body(content: Content) -> some View {
        if inSheet { content.stHardShadow(ST.Color.lime, 4) } else { content.stPopShadow() }
    }
}
