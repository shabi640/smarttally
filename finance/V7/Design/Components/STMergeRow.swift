//
//  STMergeRow.swift —— kit.css `.merge` `.merge .arrow`（30 合并：招牌 → 招牌 + 「换一家」）
//
//  .merge { display: flex; align-items: center; gap: 10px; margin-top: 14px; flex-wrap: wrap }
//  .merge .arrow { font: 400 28px/1 var(--font-disp); color: var(--lime-text) }
//  ⚠️「→」：稿图用的是 Google Fonts 按 unicode-range 切的 Anton（latin 子集没有 U+2192）⇒ Chrome 回落到 Noto Sans SC 400 的细箭头
//     （30-merge 实测：细线箭头、宽 1em）。打包的 Anton 是全字库、有一个粗箭头 ⇒ 这里直接用 Noto Sans SC 400 28px 画，才和稿图一样。
//  30 屏：`<div class="merge">${shopsign(…)}<span class="arrow">→</span>${shopsign(…)}<span data-go="33-pick">${tg('换一家', 'ghost')}</span></div>`
//  下一版 · 小屏（设计 DA §3 点名表 30 合并，所有者已点头）：「A → B」是一组，箭头跟着 B 走：一行放不下 A 和「→ B」时上下排，第一行 A，第二行「→ B」，
//  「换一家」小钮跟在 B 右边（放得下就在同一行，放不下才再换一行）。原来是 A / 箭头 / B / 钮各自流式折行，B 掉到下一行时箭头孤零零指着空处。
//  实现：箭头（`STMergeArrow`）带一个「和后一个绑在一起」的排版标记，`STMergeFlow` 把「箭头 + 后一个」当一个单位断行。
//  绑上之后 A + 「→ B」放得下时断行和原来的逐个流式折行一模一样，只有「A 和箭头放得下一行、B 放不下」这一种真坏了（箭头孤零零留在行尾）才变 ——
//  所以不分屏宽，一律绑（题 472 A，所有者 2026-12-08 19:44 UTC「都按推荐」：402 中文那一屏「咖啡 →」/「吃饭 换一家」也照同一条规矩改；
//  这一轮之前只在窄屏绑，402 中文照旧留着箭头）。402 英文 A + 「→ B」同一行放得下，一个像素不变。
//

import SwiftUI

/// `.merge`：横排、竖向居中、放不下折行（gap 10）。
struct STMergeRow<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        STMergeFlow(spacing: 10, lineSpacing: 10, glue: true) {
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .stDefaultMargin(top: 14)
    }
}

/// `.merge .arrow`：28 的「→」（字形按稿图取 Noto Sans SC 400，见文件头），--lime-text。
struct STMergeArrow: View {
    var body: some View {
        Text(verbatim: "→")
            .stType(.sans(.regular, 28, lh: 1))
            .foregroundStyle(ST.Color.limeText)
            .fixedSize()
            .layoutValue(key: STMergeGlueKey.self, value: true)
    }
}

/// 排版标记：这一个和它后面那一个绑在一起（断行时不拆开）。
struct STMergeGlueKey: LayoutValueKey {
    static let defaultValue = false
}

/// `STFlexWrap(alignment: .center)` 的复制，多一条：带 `STMergeGlueKey` 的和后一个绑成一个单位断行（单位放不下当前这一行就整个换行；
/// 单位自己比一行宽才拆开）。没有绑定的就是原来的逐个流式折行。
struct STMergeFlow: Layout {
    var spacing: CGFloat
    var lineSpacing: CGFloat
    /// false = 不绑（就是原来的 `STFlexWrap(alignment: .center)`；单测拿它当「改前」对照）。`STMergeRow` 一律绑（题 472 A：402 中文那一屏箭头留在第一行末尾也改）。
    var glue: Bool = true

    /// 每一行占哪几个（下标）。`glued[i]` = 第 i 个和第 i + 1 个绑在一起。
    static func lines(widths: [CGFloat], glued: [Bool], spacing: CGFloat, maxWidth: CGFloat) -> [[Int]] {
        var units: [[Int]] = []
        var cur: [Int] = []
        for i in widths.indices {
            cur.append(i)
            if !(i < glued.count && glued[i]) || i == widths.count - 1 { units.append(cur); cur = [] }
        }
        var out: [[Int]] = []
        var line: [Int] = []
        var lineW: CGFloat = 0
        func width(_ idx: [Int]) -> CGFloat {
            idx.reduce(0) { $0 + min(widths[$1], maxWidth) } + spacing * CGFloat(max(idx.count - 1, 0))
        }
        func place(_ idx: [Int]) {
            let w = width(idx)
            let add = line.isEmpty ? w : lineW + spacing + w
            if !line.isEmpty && add > maxWidth + 0.001 {
                out.append(line)
                line = idx; lineW = w
            } else {
                line += idx; lineW = add
            }
        }
        for u in units {
            if u.count > 1, width(u) > maxWidth + 0.001 {
                for i in u { place([i]) }                     // 单位自己比一行宽：拆开，各走各的
            } else {
                place(u)
            }
        }
        if !line.isEmpty { out.append(line) }
        return out
    }

    private func rows(_ maxWidth: CGFloat, _ subviews: Subviews, _ sizes: [CGSize]) -> [[Int]] {
        Self.lines(widths: sizes.map(\.width), glued: subviews.map { glue && $0[STMergeGlueKey.self] }, spacing: spacing, maxWidth: maxWidth)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let maxW = proposal.width ?? .infinity
        let rs = rows(maxW, subviews, sizes)
        var h: CGFloat = 0
        var widest: CGFloat = 0
        for r in rs {
            var rowH: CGFloat = 0
            var rowW: CGFloat = 0
            for i in r {
                rowH = max(rowH, sizes[i].height)
                rowW += sizes[i].width
            }
            rowW += spacing * CGFloat(max(r.count - 1, 0))
            h += rowH
            widest = max(widest, rowW)
        }
        h += lineSpacing * CGFloat(max(rs.count - 1, 0))
        return CGSize(width: proposal.width ?? widest, height: h)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        var y = bounds.minY
        for r in rows(bounds.width, subviews, sizes) {
            var lineH: CGFloat = 0
            for i in r { lineH = max(lineH, sizes[i].height) }
            var x = bounds.minX
            for i in r {
                let s = sizes[i]
                let w = min(s.width, bounds.width)
                subviews[i].place(at: CGPoint(x: x, y: y + (lineH - s.height) / 2), anchor: .topLeading,
                                  proposal: ProposedViewSize(width: w, height: s.height))
                x += w + spacing
            }
            y += lineH + lineSpacing
        }
    }
}
