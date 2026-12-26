//
//  Layout.swift
//  v7 设计层 · 版式工具
//
//  ① STFlow：照 CSS 块级流排的竖排容器 —— 组件用 `.stDefaultMargin(top:bottom:)` 自带 kit.css 的外边距
//     （例：.sec 20 / 8、.rc 10、.blk 14），调用方要改就在外面套 `.stMargin(top:bottom:)`（覆盖优先）。
//     相邻两块之间取「外边距折叠」后的值（都正取大、都负取小、一正一负相加），和稿图（Chrome）一致。
//     放进普通 VStack 时外边距不起作用（LayoutValueKey 只有 STFlow 读）。
//  ② STRotated90：把子视图转 90°（竖栏、竖排文字用），尺寸跟着对调。
//

import SwiftUI

struct STMargins: Equatable, Sendable {
    var top: CGFloat
    var bottom: CGFloat
}

/// 组件自带的 kit.css 默认外边距（组件内部用 `.stDefaultMargin`）。
struct STMarginKey: LayoutValueKey {
    static let defaultValue = STMargins(top: 0, bottom: 0)
}

/// 调用方的覆盖（`.stMargin`）。⚠️ LayoutValueKey 嵌套时是「离子视图最近的那层」生效，
/// 所以默认值和覆盖分两个键：STFlow 先看覆盖、没有再用默认 —— 两层怎么套都对。
struct STMarginOverrideKey: LayoutValueKey {
    static let defaultValue: STMargins? = nil
}

extension View {
    /// 组件内部声明 kit.css 的默认外边距（只有 STFlow 读）。
    func stDefaultMargin(top: CGFloat = 0, bottom: CGFloat = 0) -> some View {
        layoutValue(key: STMarginKey.self, value: STMargins(top: top, bottom: bottom))
    }

    /// 调用方覆盖外边距（例：稿里的 style="margin-top:-4px"）。只有 STFlow 读。
    func stMargin(top: CGFloat = 0, bottom: CGFloat = 0) -> some View {
        layoutValue(key: STMarginOverrideKey.self, value: STMargins(top: top, bottom: bottom))
    }
}

extension LayoutSubview {
    /// STFlow 用的最终外边距：覆盖优先。
    var stMargins: STMargins { self[STMarginOverrideKey.self] ?? self[STMarginKey.self] }
}

/// CSS 块级流：子视图按提议宽度铺满，竖向间距按外边距折叠。
struct STFlow: Layout {
    var alignment: HorizontalAlignment = .leading

    static func collapse(_ a: CGFloat, _ b: CGFloat) -> CGFloat {
        if a >= 0 && b >= 0 { return max(a, b) }
        if a < 0 && b < 0 { return min(a, b) }
        return a + b
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        var y: CGFloat = 0, maxW: CGFloat = 0
        var prevBottom: CGFloat? = nil
        for sv in subviews {
            let m = sv.stMargins
            y += prevBottom.map { Self.collapse($0, m.top) } ?? m.top
            let s = sv.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
            y += s.height
            maxW = max(maxW, s.width)
            prevBottom = m.bottom
        }
        y += prevBottom ?? 0
        return CGSize(width: proposal.width ?? maxW, height: y)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        var prevBottom: CGFloat? = nil
        for sv in subviews {
            let m = sv.stMargins
            y += prevBottom.map { Self.collapse($0, m.top) } ?? m.top
            let s = sv.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            let x: CGFloat
            switch alignment {
            case .center: x = bounds.midX - s.width / 2
            case .trailing: x = bounds.maxX - s.width
            default: x = bounds.minX
            }
            sv.place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: s.height))
            y += s.height
            prevBottom = m.bottom
        }
    }
}

/// 子视图转 90°（顺时针为正），布局尺寸宽高对调。
struct STRotated90: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let s = subviews.first?.sizeThatFits(.unspecified) else { return .zero }
        return CGSize(width: s.height, height: s.width)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center, proposal: .unspecified)
    }
}

/// 竖排文字（writing-mode: vertical-rl 的样子）：汉字逐字直立往下排，拉丁字整段顺时针转 90°。
/// letter-spacing 在竖排里加在每个字的下方（含最后一个），汉字的竖向步进 = 1em + 字距。
struct STVerticalText: View {
    let text: String
    let type: STType

    init(_ text: String, _ type: STType) { self.text = text; self.type = type }

    var body: some View {
        let runs = STVerticalText.runs(text)
        VStack(spacing: 0) {
            ForEach(Array(runs.enumerated()), id: \.offset) { _, run in
                if run.upright {
                    ForEach(Array(run.text.enumerated()), id: \.offset) { _, ch in
                        Text(verbatim: String(ch))
                            .font(type.font)
                            .fixedSize()
                            .frame(width: type.lineBox, height: type.size + type.trackingPoints, alignment: .top)
                            .offset(y: uprightShift)
                    }
                } else {
                    STRotated90 {
                        Text(verbatim: run.text).stType(type).fixedSize().rotationEffect(.degrees(90))
                    }
                }
            }
        }
    }

    /// 直立汉字在 1em 竖格里的位置：字的表意字框（Noto Sans SC 的 typo 上沿 = 基线上 0.88em）顶住竖格顶。
    /// Text 的框顶在基线上 ascent 处 ⇒ 往上挪 ascent − 0.88em。
    private var uprightShift: CGFloat {
        -(CTFontGetAscent(type.ctFont) - 0.88 * type.size)
    }

    struct Run { var text: String; var upright: Bool }
    /// 按「汉字 / 全角」与「其他」切段。
    static func runs(_ s: String) -> [Run] {
        var out: [Run] = []
        for ch in s {
            let up = ch.unicodeScalars.contains { isUpright($0) }
            if let last = out.last, last.upright == up { out[out.count - 1].text.append(ch) }
            else { out.append(Run(text: String(ch), upright: up)) }
        }
        return out
    }
    static func isUpright(_ u: Unicode.Scalar) -> Bool {
        switch u.value {
        case 0x3000...0x303F, 0x3040...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0xFF00...0xFFEF: return true
        default: return false
        }
    }
}
