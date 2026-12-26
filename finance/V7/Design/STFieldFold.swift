//
//  STFieldFold.swift —— 字段行（`STField` / TAGS 那一行）的值放不下时怎么折（下一版 · 小屏，设计 DA §3 F1 + §5 的 07 / 14 / 18 / 64 / 115 / 138 / 139）
//
//  F1：字段行 `.fld` 的值被右边那件（贴纸 / 小钮 / 开关）硬切成半个字，设计要它「折成两行（只在「 · 」「 → 」前、空格处断，照 W1 / W3），行跟着长高，
//  值的字号 15 不变；右边那件竖直居中，和值之间至少留 8；灰色占位字同样可以折」。
//
//  这里是纯函数（不用模拟器就能钉，单测 `SmallFieldFoldTests`）：
//   · `blocks(_:)`   值里有「 → 」（没有「 · 」）时哪几块是整块：箭头前断、箭头跟着后面那一块走（W3）。交给共用折行件 `STFold.atoms(_:blocks:)`；
//   · `flowLines`    TAGS 一行（几块「字 / 贴纸 / 备注」）放不下时怎么分行：一块一块按顺序放，放不下就换行；一块自己比一行还宽就自己占一行。
//
//  只在「值放不下」时才折：一行放得下就还是原来那个视图（`STFoldText` 的第一支），所以 402 上只有现在就被硬切的那几屏（14 英 TAGS、64 英 TAX YEAR）会变（D1 Q6）。
//

import SwiftUI

enum STFieldFold {

    /// 「放得下」的余量：值比它那一格宽出不到 ¼ 个字（15 号字 = 3.75）不算被切、不折。
    /// 一行字的理想宽把最后一个字的右字边也算进去，排到格子边上时多出这么一点，字形本身还在格子里、离右边那件还有 8 以上（设计 F1 要的「至少留 8」）：
    /// 实测 07 中「以后「星巴克」都记到咖啡铺」多 2.0、14 英 PHOTO「none yet · snap or pick one」多 3.3（17 Pro 上量的）、18 英 NOTE「with colleagues · Ming Zhou Sam」多 1.0，
    /// 现在一个字没切，设计没点名，不该变。真被切的（「in persor」「I p」「Tax c」）都切掉一个字以上，远大于它。
    static let hairline: CGFloat = 3.75

    /// 值里有「 → 」且没有「 · 」时的整块：「Starbucks → Coffee, always」→ ["Starbucks", "→ Coffee, always"]（W3：箭头跟着后面那一块走，断在箭头前）。
    /// 有「 · 」的串整串按 W1 切（每一段是一块），不在这里处理；没有「 → 」的返回空。
    static func blocks(_ text: String) -> [String] {
        let arrow = " → "
        guard text.contains(arrow), !text.contains(" · ") else { return [] }
        let parts = text.components(separatedBy: arrow)
        var out: [String] = []
        for (i, p) in parts.enumerated() where !p.isEmpty {
            out.append(i == 0 ? p : "→ " + p)
        }
        return out
    }

    /// 这个值要不要在放不下时折（没有输入光标、没有跟在后面的白贴纸）。有光标 / 白贴纸的那两种（画廊里的 `cursor`、`tag2`）这一轮没有地方用，不动。
    static func folds(cursor: Bool, tag2: String?) -> Bool { !cursor && tag2 == nil }

    /// TAGS 一行：几块（每块的理想宽 `widths`）按顺序放进宽 `maxWidth` 的行里，块与块之间 `gap`。
    /// 一块放不下当前这一行就换行；一块自己比一行还宽（长备注）也自己占一行（由调用方给它这一行的宽、让它自己折）。返回每一行占哪几块。
    static func flowLines(widths: [CGFloat], gap: CGFloat, maxWidth: CGFloat) -> [Range<Int>] {
        guard !widths.isEmpty else { return [] }
        var out: [Range<Int>] = []
        var start = 0
        var lineW: CGFloat = 0
        for i in widths.indices {
            if i == start { lineW = widths[i]; continue }
            if lineW + gap + widths[i] > maxWidth + STFold.tolerance {
                out.append(start..<i)
                start = i
                lineW = widths[i]
            } else {
                lineW += gap + widths[i]
            }
        }
        out.append(start..<widths.count)
        return out
    }
}

/// TAGS 一行放不下时的排版：几块按 `STFieldFold.flowLines` 分行，每行高 = 这一行里最高的一块，块在行里竖直居中，行与行紧挨着、靠左。
/// 一块自己比一行还宽（长备注）= 这一行只放它、宽给满，它自己折。只有一行（没给宽 / 放得下）时报一行的宽。
struct STFieldFlowLayout: Layout {
    var gap: CGFloat

    private func natural(_ subviews: Subviews) -> [CGFloat] {
        subviews.map { $0.sizeThatFits(.unspecified).width }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ws = natural(subviews)
        guard !ws.isEmpty else { return .zero }
        guard let W = proposal.width, W.isFinite else {
            return CGSize(width: ws.reduce(0, +) + gap * CGFloat(ws.count - 1),
                          height: subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0)
        }
        var maxW: CGFloat = 0, h: CGFloat = 0
        for r in STFieldFold.flowLines(widths: ws, gap: gap, maxWidth: W) {
            var lineW: CGFloat = 0, lineH: CGFloat = 0
            for i in r {
                let size = subviews[i].sizeThatFits(ProposedViewSize(width: min(ws[i], W), height: nil))
                lineW += size.width + (i > r.lowerBound ? gap : 0)
                lineH = max(lineH, size.height)
            }
            maxW = max(maxW, lineW)
            h += lineH
        }
        return CGSize(width: maxW, height: h)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let ws = natural(subviews)
        guard !ws.isEmpty else { return }
        var y = bounds.minY
        for r in STFieldFold.flowLines(widths: ws, gap: gap, maxWidth: bounds.width) {
            let sizes = r.map { subviews[$0].sizeThatFits(ProposedViewSize(width: min(ws[$0], bounds.width), height: nil)) }
            let lineH = sizes.map(\.height).max() ?? 0
            var x = bounds.minX
            for (k, i) in r.enumerated() {
                subviews[i].place(at: CGPoint(x: x, y: y + (lineH - sizes[k].height) / 2), anchor: .topLeading,
                                  proposal: ProposedViewSize(width: min(ws[i], bounds.width), height: nil))
                x += sizes[k].width + gap
            }
            y += lineH
        }
    }
}
