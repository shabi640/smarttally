//
//  StatementPage.swift
//  finance · v7 屏幕组 U4 —— 11 月结单（`STRoute.statement(periodKey:currency:)`）
//
//  screens.html 11-month 的组装顺序：
//    hdrBack（‹ 账本 · 月结单 · 分享）→ blk（CLOSE · 10 月 · 右上「31 封 · 满」「煤气灯 ✓」· £2,140 · 两行小字 · 电力 / 比上月）
//    → rc（按店 · 10 月 · 8 家：几张、店名、一句、金额 · TOTAL ·「已 结」+「守 住」）→ sk（掌柜一句）
//    → btrow（存成图片 · ‹ 9 月的月结单）。
//  · 黑块右上两个标签在 kit.css `.blk .k`（flex、space-between）里是三个兄弟：k 在左、第一个标签居中、第二个靠右 ——
//    这里用两段等宽的弹性空白复现（稿图实测两段空白都是 ~37pt）。
//  · 按店一行 → 12 / 13（UI-SPEC §3.13）；「9 月的月结单」换掉栈顶这一页（‹ 仍回账本）；分享钮与「存成图片」同一件事：
//    `ImageRenderer` 渲长小票 → 系统分享。
//  · 本期进行中的「活」月结单（51 屏点了现在那根柱）：`StatementEngine.preview`，不盖「已结」。
//

import SwiftUI
import SwiftData

struct StatementPage: View {
    let periodKey: String
    let currency: String

    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @Environment(\.colorScheme) private var scheme
    @Environment(\.stEnglish) private var en
    @State private var dataVersion = 0

    init(periodKey: String, currency: String) {
        self.periodKey = periodKey
        self.currency = currency
    }

    var body: some View {
        let _ = dataVersion
        let m = StatementPageModel.load(periodKey: periodKey, currency: currency, context: context)
        STPage(full: true) {
            STBackHeader(back: L("账本", "Ledger"), title: L("月结单", "Statement"), tool: "export",
                         onBack: { router.pop() }, onTool: { share(m) })
            STBlackBlock(k: m.blockKey, big: m.big, side: m.side,
                         capL: m.capL.map { STStripPart($0) }, capR: m.capR.map { STStripPart($0) }) {
                StatementBlockTags(sealTag: m.sealTag, itemTag: m.itemTag)
            }
            StatementReceipt(model: m) { shop in
                if let id = LedgerData.shopID(named: shop, context: context) { router.push(.shop(id)) }
            }
            STKeeperBubble(m.keeper)
            STButtonRow {
                STButton(L("存成图片", "Save as image"), icon: "export", style: .paper, small: true, expand: true) { share(m) }
                if let prev = m.previous {
                    STButton(L("\(prev.label)的月结单", "\(prev.label) statement"), icon: "chevL", style: .lime,
                             small: true, expand: true) { open(prev.key) }
                }
            }
        }
        .onLedgerDataChange { dataVersion &+= 1 }
    }

    private func share(_ m: StatementPageModel) {
        LedgerShare.share(StatementReceipt(model: m, onShop: nil), width: 370, scheme: scheme, english: en)
    }

    /// 「9 月的月结单」：换掉栈顶这一页（‹ 仍回账本）；栈顶不是月结单就 push。
    private func open(_ key: String) {
        let next = STRoute.statement(periodKey: key, currency: currency)
        var path = router.path
        if let last = path.last, case .statement = last {
            path[path.count - 1] = next
            router.path = path
        } else {
            router.push(next)
        }
    }
}

/// 黑块右上：荧光黄「31 封 · 满」+ 纸白「煤气灯 ✓」（kit.css `.k` 的 space-between：两个标签之间和 k 之后一样宽的空白）。
struct StatementBlockTags: View {
    var sealTag: String
    var itemTag: String?

    var body: some View {
        if let itemTag {
            StatementTagsLayout {
                STTag(sealTag, style: .lime)
                STTag(itemTag, style: .paper)
            }
        } else {
            STTag(sealTag, style: .lime)
        }
    }
}

/// `.blk .k` 里 k / 标签一 / 标签二 三个 flex 兄弟 space-between 的复现。
/// `STBlackBlock` 的那一行是 [k][Spacer(minLength: 8)][right]：right 里只要有弹性就会把剩下的宽度全吃掉，外面那段 Spacer 只剩 8 ——
/// 所以这里自己摆：报出整段可用宽 W，标签二贴右，标签一放在「k 之后的空白 = 两个标签之间的空白」的位置：
/// 两段空白各 = (W + 8 − w1 − w2) / 2，标签一在 W 里的横坐标 = 那段空白 − 8（外面那段 Spacer 的 8 已经算在里面）。
struct StatementTagsLayout: Layout {
    /// `STBlackBlock` 里 k 和 right 之间那段 `Spacer(minLength: 8)`。
    var outerSpacer: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let natural = sizes.reduce(0) { $0 + $1.width } + outerSpacer * CGFloat(max(sizes.count - 1, 0))
        let h = sizes.map(\.height).max() ?? 0
        return CGSize(width: max(proposal.width ?? natural, natural), height: h)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else {
            for sv in subviews { sv.place(at: CGPoint(x: bounds.maxX, y: bounds.midY), anchor: .trailing, proposal: .unspecified) }
            return
        }
        let s1 = subviews[0].sizeThatFits(.unspecified), s2 = subviews[1].sizeThatFits(.unspecified)
        let gap = max(outerSpacer, (bounds.width + outerSpacer - s1.width - s2.width) / 2)
        let x1 = min(bounds.minX + gap - outerSpacer, bounds.maxX - s2.width - outerSpacer - s1.width)
        subviews[0].place(at: CGPoint(x: max(bounds.minX, x1), y: bounds.midY), anchor: .leading, proposal: .unspecified)
        subviews[1].place(at: CGPoint(x: bounds.maxX, y: bounds.midY), anchor: .trailing, proposal: .unspecified)
    }
}

/// 按店的长小票（页面上 + 存成图片同一份）。
struct StatementReceipt: View {
    var model: StatementPageModel
    /// 点一行（店名）；nil = 只画（渲图用）
    var onShop: ((String) -> Void)?

    init(model: StatementPageModel, onShop: ((String) -> Void)?) {
        self.model = model
        self.onShop = onShop
    }

    var body: some View {
        STReceipt(head: model.receiptHead, headR: model.receiptHeadR, rows: model.rows,
                  total: ("TOTAL", model.total), stamp: model.stamp, stampLime: true, stamp2: model.stamp2,
                  onTapRow: { r in if let shop = model.rowShops[r.id] { onShop?(shop) } })
    }
}
