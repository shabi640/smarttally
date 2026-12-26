//
//  STReceiptRow.swift —— kit.js `rrow({ tm, n, s, amt, kind, tag, go, cls })` / kit.css `.rc .row`
//
//  .rc .row { display: grid; grid-template-columns: 40px 1fr auto; gap: 8px; align-items: center; padding: 5px 0;
//             border-bottom: 1px dotted #999 }      .row:last-of-type { border-bottom: 0 }（小票里最后一个 div 才去掉，见 STReceipt）
//  .row .tm { font: 400 10px/1.3 mono; color: #666; letter-spacing: .02em }
//  .row .n { font: 700 14px/1.3 }   .n small { display: block; font: 400 10px/1.4 mono; color: #666 }
//  .row .a { font: 400 19px/1 Anton; letter-spacing: .01em; text-align: right }
//  .a.big { color: --orange }   .a.in { color: --green }（前面加「+」）   .a.out { color: --black }
//  .row.undone .n / .tm / .n small { text-decoration: line-through; color: #999 }（回执里撤销掉的）
//  名字后面的标签：tg(tag, 'ghost')（「补记」）；.rc .row .n .tg.tax { 黑底荧光黄 }（「税」）
//

import SwiftUI

struct STReceiptRowModel: Hashable, Identifiable, Sendable {
    enum Kind: Hashable, Sendable { case normal, big, income, out }
    var id: String
    var tm: String
    var n: String
    var s: String?
    var amount: String
    var kind: Kind = .normal
    var tag: String?
    var tagStyle: STTag.Style = .ghost
    var undone: Bool = false
    /// 种类标后面再带的一颗方向标（稿图 94 答案卡「我欠」的那几行，N5）；nil = 没有。
    var dir: STDebtDirection? = nil

    init(id: String? = nil, tm: String, n: String, s: String? = nil, amount: String, kind: Kind = .normal,
         tag: String? = nil, tagStyle: STTag.Style = .ghost, undone: Bool = false, dir: STDebtDirection? = nil) {
        self.id = id ?? "\(tm)|\(n)|\(amount)"
        self.tm = tm; self.n = n; self.s = s; self.amount = amount; self.kind = kind; self.tag = tag; self.tagStyle = tagStyle; self.undone = undone
        self.dir = dir
    }
}

struct STReceiptRow: View {
    var model: STReceiptRowModel
    /// 下面的点线（小票里最后一个 div 没有）
    var divider: Bool = true

    init(model: STReceiptRowModel, divider: Bool = true) { self.model = model; self.divider = divider }

    var body: some View {
        let m = model
        let grey = ST.Color.hex(0x999999)
        HStack(alignment: .center, spacing: 8) {
            Text(verbatim: m.tm)
                .stType(.mono(10, lh: 1.3, em: 0.02))
                .foregroundStyle(m.undone ? grey : ST.Color.hex(0x666666))
                .strikethrough(m.undone, color: grey)
                .frame(width: 40, alignment: .leading)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text(verbatim: m.n)
                        .stType(.sans(.bold, 14, lh: 1.3))
                        .foregroundStyle(m.undone ? grey : ST.Color.black)
                        .strikethrough(m.undone, color: grey)
                    if let tag = m.tag {
                        // 名字后面一个空格再接标签（kit.js `${n} ${tg(tag)}`；Noto 的空格 0.224em）；
                        // .tg { vertical-align: middle } ⇒ 标签中线在基线上半个 x-height，行盒被撑高（稿图：这一行高 1.7pt）
                        STTag(tag, style: m.tagStyle)
                            .stInlineMiddle(14)
                            .padding(.leading, 14 * 0.224)
                    }
                    if let dir = m.dir {
                        // 稿图 113 / 119 欠条那一行：`${n} ${tg(tag)} ${dirTag(dir)}`，同样一个空格隔开（kit.js `rrow`）。
                        STDirTag(dir: dir)
                            .stInlineMiddle(14)
                            .padding(.leading, 14 * 0.224)
                    }
                }
                if let s = m.s {
                    Text(verbatim: s)
                        .stType(.mono(10, lh: 1.4))
                        .foregroundStyle(m.undone ? grey : ST.Color.hex(0x666666))
                        .strikethrough(m.undone, color: grey)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: (m.kind == .income ? "+" : "") + m.amount)
                .stType(.display(19, lh: 1, em: 0.01))
                .foregroundStyle(amountColor)
                .fixedSize()
        }
        .padding(.vertical, 5)
        .padding(.bottom, divider ? 1 : 0)
        .overlay(alignment: .bottom) {
            if divider { STDashLine(color: grey, width: 1, dotted: true) }
        }
        .frame(maxWidth: .infinity)
    }

    private var amountColor: Color {
        switch model.kind {
        case .big: return ST.Color.orange
        case .income: return ST.Color.green
        case .out, .normal: return ST.Color.black
        }
    }
}
