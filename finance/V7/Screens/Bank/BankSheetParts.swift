//
//  BankSheetParts.swift
//  finance · v7 屏幕组 U8 钱庄 —— 弹层里共用的两样：底下那行可点的小字、金额层（41 同款：金额框 + 常用数 + 数字键盘）
//

import SwiftUI

// MARK: - 弹层底下那行小字（可点）

/// 37「收了一部分 · 改金额 · 删掉这张欠条」、48「还没打款 · 催一下 · 不报了 · £38 全记回出行铺」。
/// 字样同 `.note`（mono 400 10px/1.6、--ink-3、居中、margin-top 12）；危险的那一段橙色（稿里 `style="color:var(--orange)"`）。
/// 设计层的 `STBottomSheet(foot:)` 只收一串字、不能点，所以这一行自己画；放不下时按段折行、每行居中。
struct BankFootItem {
    var title: String
    var danger: Bool = false
    var action: () -> Void
}

struct BankFoot: View {
    let items: [BankFootItem]

    var body: some View {
        BankCenteredWrap {
            ForEach(items.indices, id: \.self) { i in
                Button(action: items[i].action) {
                    Text(verbatim: items[i].title)
                        .stType(.mono(10, lh: 1.6, em: 0.04))
                        .foregroundStyle(items[i].danger ? ST.Color.orange : ST.Color.ink3)
                        .fixedSize()
                        .stTouchTarget()
                }
                .buttonStyle(STPressStyle())
                if i < items.count - 1 {
                    Text(verbatim: " · ")
                        .stType(.mono(10, lh: 1.6, em: 0.04))
                        .foregroundStyle(ST.Color.ink3)
                        .fixedSize()
                }
            }
        }
        .frame(maxWidth: .infinity)
        .stDefaultMargin(top: 12)
    }
}

/// 一段一段从左往右排，放不下换行；每一行在宽度里居中（`text-align: center` 的样子）。
struct BankCenteredWrap: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .infinity
        let lines = lines(maxW, subviews.map { $0.sizeThatFits(.unspecified) })
        let h = lines.reduce(0) { $0 + $1.height }
        return CGSize(width: proposal.width ?? (lines.map(\.width).max() ?? 0), height: h)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        var y = bounds.minY
        for line in lines(bounds.width, sizes) {
            var x = bounds.minX + max(0, (bounds.width - line.width) / 2)
            for i in line.indices {
                subviews[i].place(at: CGPoint(x: x, y: y + (line.height - sizes[i].height) / 2), anchor: .topLeading,
                                  proposal: ProposedViewSize(sizes[i]))
                x += sizes[i].width
            }
            y += line.height
        }
    }

    private struct Line { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func lines(_ maxW: CGFloat, _ sizes: [CGSize]) -> [Line] {
        var out: [Line] = []
        var cur = Line()
        for (i, s) in sizes.enumerated() {
            if !cur.indices.isEmpty && cur.width + s.width > maxW + 0.001 {
                out.append(cur)
                cur = Line()
            }
            cur.indices.append(i)
            cur.width += s.width
            cur.height = max(cur.height, s.height)
        }
        if !cur.indices.isEmpty { out.append(cur) }
        return out
    }
}

// MARK: - 金额层（41 同款）

/// 一张只管「多少钱」的弹层：金额框 + 常用数（STFilters）+ 数字键盘 + 「取消 / 就 £X」。
/// 用在 46 新目标的「要多少」「自动存多少」、37 的「收了一部分」「改金额」。
struct BankAmountLayer: View {
    struct Chip { var id: String; var title: String; var value: Double }

    let title: String
    var sub: String?
    /// 金额框左下那串（「£ GBP · 实收」）。
    let label: String
    var chips: [Chip] = []
    @Binding var amount: BankAmountText
    var error: String?
    /// 右边那颗钮的字（拿现在的数拼）。
    let confirmTitle: (Double?) -> String
    var isValid: (Double) -> Bool = { $0 > 0 }
    var onCancel: () -> Void
    var onConfirm: (Double) -> Void

    var body: some View {
        STBottomSheet(title: title, sub: sub) {
            STAmountBox(currency: label, amount: amount.display)
            if !chips.isEmpty {
                STFilters(items: chips.map { STFilterItem.chip($0.title, id: $0.id) }, selected: selectedChip) { item in
                    if let c = chips.first(where: { $0.id == item.id }) {
                        amount = BankAmountText(value: c.value, currency: amount.currency)
                    }
                }
            }
            STNumPad { amount.apply($0) }
            if let error { STNote(error, color: ST.Color.orange) }
        } buttons: {
            STButton(L("取消", "Cancel"), style: .paper, small: true, expand: true, action: onCancel)
            STButton(confirmTitle(amount.value), icon: "check", style: valid ? .lime : .dim, small: true, expand: true) {
                if let v = amount.value, isValid(v) { onConfirm(v) }
            }
        }
    }

    private var valid: Bool { amount.value.map(isValid) ?? false }

    private var selectedChip: Set<String> {
        guard let v = amount.value else { return [] }
        let c = amount.currency
        return Set(chips.filter { BankKit.minor($0.value, c) == BankKit.minor(v, c) }.map(\.id))
    }
}

extension BankCopy {
    /// 金额框左下那串的币种部分：「£ GBP」（符号就是代码的币种只印一次）。
    static func currencyLabel(_ code: String) -> String {
        let c = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let s = BankMoney.symbol(c).trimmingCharacters(in: .whitespaces)
        return s == c ? c : "\(s) \(c)"
    }
}
