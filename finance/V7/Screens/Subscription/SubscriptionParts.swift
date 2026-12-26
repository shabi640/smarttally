//
//  SubscriptionParts.swift
//  finance · v7 第三轮 · 订阅这一族用到、设计层还没有的小件（S2b 写；S4 合线时把 S2a 订阅页里逐像素一样的两样收进来）
//
//  稿图这一轮在 kit.css「订阅（99–112）」一节新加的样式，设计层（`finance/V7/Design/`）还没有对应的组件，在这里各写一个只给这一族用的：
//  · `.rc .row` + `.rc .row.soft .n, .rc .row.soft .a { color: #8A8880 }`         ⇒ `SubReceiptLine`（订阅页 99 / 111 与设置 › 订阅共用；
//    S4 合线：原来 S2a 的 `PaywallReceiptRow` 与 S2b 的灰行各写一份，版式逐像素一样，只差上下内边距 4 / 5 —— 收成一份、内边距做成参数）
//  · `.dcap { text-align: center; font: 400 10px/1.5 mono; color: --ink-2; letter-spacing: .04em }` `.dcap b { --ink; 700 }`
//                                                                                 ⇒ `SubDockCaption`（同上，原来 S2a 的 `PaywallCaption` 与 S2b `SubDock` 里那一段）
//  · `.pnote.warn { border-left: 8px solid var(--orange) }`                       ⇒ `SubWarnNote`（设置 › 订阅那一页的）
//    ⚠️ 订阅页钮上面那张纸条（S2a 的 `PaywallNoticeView`，`.dock .pnote` 上下内边距 7、橙条平盖住左边的黑边）和这张**不是逐像素一样**
//    （这张上下 10、橙边两头按 CSS 斜切），没硬并 —— 见 S4-NOTES 第 2 节。
//  · `.dock.col { flex-direction: column; gap: 8px }`                             ⇒ `SubDock`（多铺一层页底色、离顶 12；订阅页那一栏是 `STDock` + 离顶 8，
//    也不一样，各留各的）
//  别的全用现成的：`STBlackBlock` `STReceipt` `STReceiptRow` `STKeeperBubble` `STList` `STListRow` `STNote` `STButton`。
//

import SwiftUI

// MARK: - 橙边纸条

/// `.pnote.warn`：纸条（`STPaperNote` 的版式：纸白、3px 黑边、padding 10 12）左边换成 8px 的橙边。
/// CSS 的边在拐角按斜线对接 ⇒ 橙边上下两头是斜的（稿图 107 左上角那个小斜口）。
struct SubWarnNote: View {
    let small: String
    let text: String
    var bold: [String] = []

    @Environment(\.stEnglish) private var en

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: small)
                .stType(.mono(9, lh: 1.4, em: en ? 0.1 : 0.18))
                .foregroundStyle(ST.Color.hex(0x666666))
                .padding(.bottom, 4)
            STRich.text(STRich.runs(text, bold: bold), boldFont: STType.sans(.black, 12, lh: 1.55).font)
                .stType(.sans(.medium, 12, lh: 1.55))
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(ST.Color.black)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 13)
        .padding(.trailing, 15)
        .padding(.leading, 8 + 12)
        .background(ST.Color.white)
        .overlay { SubWarnBorder().fill(ST.Color.black, style: FillStyle(eoFill: true)) }
        .overlay(alignment: .leading) { SubWarnEdge().fill(ST.Color.orange).frame(width: 8) }
        .stDefaultMargin(top: 10)
    }
}

/// 上、右、下三道 3px 的黑边（左边那道归橙边）。
private struct SubWarnBorder: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.addRect(r)
        p.addRect(CGRect(x: r.minX, y: r.minY + 3, width: r.width - 3, height: r.height - 6))
        return p
    }
}

/// 左边 8px 的橙边：上下两头按 CSS 边的对接斜切（上边、下边各 3px 厚）。
private struct SubWarnEdge: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + 3))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - 3))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

// MARK: - 小票的一行

/// 扣款记录的一行。已经扣了的 / 没扣成的 / 退了的 / 退回来的用设计层的 `STReceiptRow`（`kind: .big` 橙、`undone` 划掉、`.income` 绿「+」）；
/// 还没发生的（`.soft`）用这一族的 `SubReceiptLine`（灰的那一种，设计层没有）。
struct SubReceiptRow: View {
    let row: SubscriptionManageModel.Row
    let divider: Bool

    var body: some View {
        if row.style == .soft {
            SubReceiptLine(tm: row.tm, name: row.n, sub: row.s, amount: row.amount, soft: true, padV: 5, divider: divider)
        } else {
            STReceiptRow(model: STReceiptRowModel(id: row.id, tm: row.tm, n: row.n, s: row.s, amount: row.amount,
                                                  kind: row.style == .alert ? .big : (row.style == .refund ? .income : .normal),
                                                  undone: row.style == .refunded),
                         divider: divider)
        }
    }
}

/// 订阅这一族小票里的一行，照设计层 `STReceiptRow`（kit.css `.rc .row`：40 / 1fr / auto，gap 8，下面 1px 点线）画；
/// 和设计层不同的两处：灰的那一种（`soft`：名字与金额 #8A8880，时间与小字照旧 #666）、上下内边距（订阅页 `.ob.pw .rc .row { padding: 4px 0 }`
/// 传 4，设置 › 订阅同设计层传 5）。订阅页（S2a）与设置 › 订阅（S2b）共用这一份（S4 合线）。
struct SubReceiptLine: View {
    let tm: String
    let name: String
    var sub: String?
    let amount: String
    var soft = false
    var padV: CGFloat = 5
    var divider = true

    var body: some View {
        let grey = ST.Color.hex(0x666666)
        let main = soft ? ST.Color.hex(0x8A8880) : ST.Color.black
        HStack(alignment: .center, spacing: 8) {
            Text(verbatim: tm)
                .stType(.mono(10, lh: 1.3, em: 0.02))
                .foregroundStyle(grey)
                .frame(width: 40, alignment: .leading)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: name)
                    .stType(.sans(.bold, 14, lh: 1.3))
                    .foregroundStyle(main)
                if let sub {
                    Text(verbatim: sub)
                        .stType(.mono(10, lh: 1.4))
                        .foregroundStyle(grey)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: amount)
                .stType(.display(19, lh: 1, em: 0.01))
                .foregroundStyle(main)
                .fixedSize()
        }
        .padding(.vertical, padV)
        .padding(.bottom, divider ? 1 : 0)
        .overlay(alignment: .bottom) {
            if divider { STDashLine(color: ST.Color.hex(0x999999), width: 1, dotted: true) }
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - 底部：一行小字 + 一颗大钮

/// `.dcap`：钮上面那一行小字，钱数加粗、换成 --ink、居中。订阅页（S2a）与设置 › 订阅（S2b）共用这一份（S4 合线）。
struct SubDockCaption: View {
    let text: String
    var bold: [String] = []

    var body: some View {
        STRich.text(STRich.runs(text, bold: bold),
                    boldFont: STType.mono(10, bold: true, lh: 1.5, em: 0.04).font, boldColor: ST.Color.ink)
            .stType(.mono(10, lh: 1.5, em: 0.04))
            .foregroundStyle(ST.Color.ink2)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, alignment: .center)
    }
}

/// `.dock.col`：小字（`.dcap`）在上、荧光黄大钮在下，缝 8。放进页面的 `.overlay(alignment: .bottom)`。
struct SubDock: View {
    let dock: SubscriptionManageModel.Dock
    var action: () -> Void

    var body: some View {
        // 版式 = `STDock`（左右 16、离底 30）；多铺一层页底色：这一页比一屏长的时候（扣款记录多了几行），滚到下面的字不从小字底下透出来。
        VStack(spacing: 8) {
            SubDockCaption(text: dock.caption, bold: dock.captionBold)
            STButton(dock.title, style: .lime, expand: true, action: action)
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 30)
        .frame(maxWidth: .infinity)
        .background(ST.Color.page)
    }

    /// 页面底部要给这一块让出多高（小字一行 15 + 缝 8 + 钮 54 + 离底 30 + 上面留 12，再减去页面已经让过的 home 条 34）。
    /// 15 = 10px × 行高 1.5；别的数是 kit.css `.dock` / `.bt` / `.dock.col` 里写的。
    static let reservedHeight: CGFloat = 15 + 8 + 54 + 30 + 12 - 34
}
