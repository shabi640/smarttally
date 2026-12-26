//
//  STSectionHeader.swift —— kit.js `sec(h, r)` / kit.css `.sec`
//
//  .sec { display: flex; justify-content: space-between; align-items: baseline; margin: 20px 0 8px }
//  .sec h3 { font: 900 15px/1; letter-spacing: .14em; padding-left: 10px; border-left: 4px solid --lime }
//  .sec span { font: 400 10px/1 mono; letter-spacing: .2em; color: --ink-2 }
//  英文：h3 13px / .06em；span .08em。
//
//  D2：
//  · 标题字离荧光黄竖条左缘 14（border-left 4 + padding-left 10；原来只让了 10，字比稿图偏左 4 ——
//    20 屏稿图竖条 16–20pt、标题字起 30.5pt，U8 实拍 26.5pt）。
//  · 会折行（收编 U8 的 `STSectionHeaderWrap`；钱庄页 6 处调用点 K2 改回本名，过渡用的同名 typealias 删了）：两边都是 flex 项（`STFlexRow`：放不下按 flex-shrink 收窄、不低于 min-content），
//    首行基线对齐；右边那段折行时各行靠左（CSS 默认 text-align: start —— 英文 42 稿「3 · the Bank lights up on / payday」）。
//    放得下时（中文稿全部）和原来一样：标题靠左、右边贴右。CSS 没有 gap ⇒ 这里也是 0（原来 Spacer(minLength: 8) 硬留 8：
//    英文 42 两边一起收窄时右段因此比稿图右移 4pt —— macOS 预览台量的 163 对稿图 159，改 0 后对上）。
//
//  下一版 · 小屏（设计 DA §3 第三类 S1 + §4 #9 + §5 的 22 中，D1 Q7）：「标题和它后面的计数（天上 2 / 6）不许被压缩，两者之间至少留 8；右边那句提示放不下 →
//  掉到标题下面一行，靠左、和标题的字对齐，自己可以再折」。右段在**第一个「 · 」**处分成「计数 ·」和「提示」（「·」留在第一行行尾，跟着计数），第一行是
//  「标题 · 8 · 计数 ·」，第二行提示（照 W2，自己可再折）；右段里没有「 · 」的整段当一块：放得下照旧贴右，放不下整块掉到标题下面一行。
//  拆成两段只是排版：显示的字一个没改，读屏照原来那一整串（计数那一段的标签 = 原来整串，提示那一段对读屏隐藏）；右段是个按钮（`onTapRight`）的不拆、整块走。
//  · 窄屏（`\.stNarrow`，窗口宽 < 402）：标题 + 8 + 右段一行放不下（含：原来被 `STFlexRow` 压成「天 / 上」、右段折成两行的）⇒ 上面这套；
//  · 402 及更宽（D1 Q6，§4 点名的 22 英「Sky」和「2 / 6」贴着）：只认「一行放得下、但标题和右段之间不到 8」这一种真坏了（右段带「 · 」的），照上面这套；
//    别的（含 42 英：标题压成两行、右段也折两行，§4 没点名）一个像素不变。22 中在 402 上标题和计数之间也只有 4.7（22 英 3.7，布局量的），照这条规矩它也会变 ——
//    所有者定了（题 470 A，2026-12-08 19:44 UTC「都按推荐」）：22 中英在 402 上都改；别的屏照旧只认这一条真坏了的判法。
//  判法用 ViewThatFits 的理想宽：原来那一行（`STFlexRow`）的理想宽 + 8 放得下 ⇒ 原样；放不下 ⇒ 换成上面那套（窄屏）/ 理想宽（不加）还放得下才换（402：只换「贴着」那一段宽）。
//

import SwiftUI

struct STSectionHeader: View {
    let title: String
    var right: String?
    var onTapRight: (() -> Void)?

    @Environment(\.stEnglish) private var en
    @Environment(\.stNarrow) private var narrow

    init(_ title: String, right: String? = nil, onTapRight: (() -> Void)? = nil) {
        self.title = title; self.right = right; self.onTapRight = onTapRight
    }

    var body: some View {
        STSectionRow(title: title, right: right, onTapRight: onTapRight, en: en, narrow: narrow)
            .frame(maxWidth: .infinity)
            .stDefaultMargin(top: 20, bottom: 8)
    }
}

// MARK: - 纯函数

enum STSectionSplit {
    /// 右段的第一个「 · 」处分成「计数 ·」和「提示」：「2 / 6 · 一个月一件…」→ ("2 / 6 ·", "一个月一件…")。没有「 · 」（或提示是空的）= nil（整段当一块）。
    static func split(_ right: String) -> (count: String, hint: String)? {
        let sep = " · "
        guard let r = right.range(of: sep) else { return nil }
        let count = String(right[..<r.lowerBound])
        let hint = String(right[r.upperBound...])
        guard !count.isEmpty, !hint.isEmpty else { return nil }
        return (count + " ·", hint)
    }

    /// 标题和右段之间至少留的空（设计 S1）。
    static let minGap: CGFloat = 8

    /// 窄屏：一行（标题 + 8 + 右段）放不下就换成「标题 + 计数 / 提示」那套。
    static func stacksNarrow(title: CGFloat, right: CGFloat, width: CGFloat) -> Bool {
        title + minGap + right > width
    }

    /// 402 及更宽：只在「一行放得下、但标题和右段之间不到 8」（贴着）时换。
    static func stacksWide(title: CGFloat, right: CGFloat, width: CGFloat) -> Bool {
        let need = title + right
        return need <= width && need + minGap > width
    }
}

// MARK: - 一行

private struct STSectionRow: View {
    let title: String
    let right: String?
    let onTapRight: (() -> Void)?
    let en: Bool
    let narrow: Bool

    private var h3: STType { .sans(.black, en ? 13 : 15, lh: 1, em: en ? 0.06 : 0.14) }
    private var r: STType { .mono(10, lh: 1, em: en ? 0.08 : 0.2) }

    /// 换排法的资格：窄屏任何右段；402 及更宽只有「带点、不是按钮」的右段（22 英那种）。
    private var mayStack: Bool {
        guard let right, !right.isEmpty else { return false }
        return narrow || (STSectionSplit.split(right) != nil && onTapRight == nil)
    }

    var body: some View {
        if mayStack, let right {
            if narrow { narrowCandidates(right) } else { wideCandidates(right) }
        } else {
            original
        }
    }

    /// 原来的一行：两边都是 flex 项，放得下标题靠左、右边贴右，放不下按 flex-shrink 收窄。
    private var original: some View {
        STFlexRow(baseline: true) {
            STSectionTitle(title: title, en: en)
                .stMinContentWidth(STMeasure.minContent(title, h3) + 4 + 10)
            if let right {
                rightLabel(right, r)
                    .stMinContentWidth(STMeasure.minContent(right, r))
            }
        }
    }

    @ViewBuilder private func rightLabel(_ text: String, _ r: STType) -> some View {
        let label = STRich.plain(text).stType(r).foregroundStyle(ST.Color.ink2)
        if let onTapRight {
            Button(action: onTapRight) { label }.buttonStyle(.plain).stTouchTarget()
        } else {
            label
        }
    }

    /// 窄屏：[原样（理想宽 + 8 放得下）, 换排法]。
    private func narrowCandidates(_ right: String) -> some View {
        ViewThatFits(in: .horizontal) {
            STIdealWidthShell(extra: STSectionSplit.minGap) { original }
            STSectionStack(title: title, right: right, onTapRight: onTapRight, en: en)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// 402 及更宽：[原样（理想宽 + 8 放得下）, 换排法（理想宽放得下 = 一行放得下但贴着）, 原样（照旧，含收窄）]。
    private func wideCandidates(_ right: String) -> some View {
        let ideal = STMeasure.width(title, h3) + 4 + 10 + STMeasure.width(right, r)
        return ViewThatFits(in: .horizontal) {
            STIdealWidthShell(extra: STSectionSplit.minGap) { original }
            STIdealWidthShell(fixed: ideal) {
                STSectionStack(title: title, right: right, onTapRight: onTapRight, en: en)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            original
        }
    }
}

/// 标题（左边 4 宽的荧光黄竖条 + 14 的左内边距）。
private struct STSectionTitle: View {
    let title: String
    let en: Bool

    var body: some View {
        let h3 = STType.sans(.black, en ? 13 : 15, lh: 1, em: en ? 0.06 : 0.14)
        STRich.plain(title)
            .stType(h3)
            .foregroundStyle(ST.Color.ink)
            .padding(.leading, 4 + 10)
            .background(alignment: .leading) { Rectangle().fill(ST.Color.lime).frame(width: 4) }
    }
}

/// 换排法：标题 + 计数一行、提示掉到下面一行（和标题的字对齐）；右段整块的（没有「 · 」、或是按钮）整块掉到标题下面一行。
private struct STSectionStack: View {
    let title: String
    let right: String
    let onTapRight: (() -> Void)?
    let en: Bool

    private var r: STType { .mono(10, lh: 1, em: en ? 0.08 : 0.2) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let parts = STSectionSplit.split(right), onTapRight == nil {
                HStack(alignment: .firstTextBaseline, spacing: STSectionSplit.minGap) {
                    STSectionTitle(title: title, en: en)
                    // 读屏：计数那一段的标签 = 原来整串，提示那一段对读屏隐藏（原来右段是一个元素）
                    STRich.plain(parts.count).stType(r).foregroundStyle(ST.Color.ink2)
                        .accessibilityLabel(Text(verbatim: right))
                }
                STFoldText(parts.hint, style: r, avoidOrphan: !parts.hint.contains(" · "),
                           original: STRich.plain(parts.hint).stType(r))
                    .foregroundStyle(ST.Color.ink2)
                    .padding(.leading, 4 + 10)
                    .accessibilityHidden(true)
            } else {
                STSectionTitle(title: title, en: en)
                tail
            }
        }
    }

    /// 整块的右段（是按钮的也走这里，还是一个按钮）。
    @ViewBuilder private var tail: some View {
        let label = STFoldText(right, style: r, avoidOrphan: !right.contains(" · "), original: STRich.plain(right).stType(r))
            .foregroundStyle(ST.Color.ink2)
        if let onTapRight {
            Button(action: onTapRight) { label }.buttonStyle(.plain).stTouchTarget()
                .padding(.leading, 4 + 10)
        } else {
            label.padding(.leading, 4 + 10)
        }
    }
}
