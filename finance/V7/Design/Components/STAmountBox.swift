//
//  STAmountBox.swift —— kit.css `.amt2`（大金额框：进店页、弹层；永远纸白）
//
//  .amt2 { margin-top: 12px; background: --white; color: --black; border: 3px solid --black; padding: 8px 14px;
//          display: flex; align-items: baseline; justify-content: space-between; box-shadow: var(--shadow-pop) }
//  .amt2 small { font: 400 11px/1 mono; letter-spacing: .24em }      「£ GBP」
//  .amt2 b { font: 400 56px/1 Anton; letter-spacing: .01em }   b.ph { color: #AAA }（还没输入：「0」）
//  .sheet .amt2 { margin-top: 12px; box-shadow: 4px 4px 0 --lime }（弹层里两种主题都是 4px 荧光黄）
//

import SwiftUI

struct STAmountBox: View {
    /// 「£ GBP」
    var currency: String
    /// nil / 空 = 占位「0」（灰）
    var amount: String?

    @Environment(\.stInSheet) private var inSheet

    init(currency: String, amount: String?) { self.currency = currency; self.amount = amount }

    var body: some View {
        let ph = (amount ?? "").isEmpty
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(verbatim: currency)
                .stType(.mono(11, lh: 1, em: 0.24))
                .fixedSize()
            Spacer(minLength: 8)
            Text(verbatim: ph ? "0" : amount!)
                .stType(.display(56, lh: 1, em: 0.01))
                .foregroundStyle(ph ? ST.Color.hex(0xAAAAAA) : ST.Color.black)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
        .foregroundStyle(ST.Color.black)
        .padding(.vertical, 11)
        .padding(.horizontal, 17)
        .frame(maxWidth: .infinity)
        .background(ST.Color.white)
        .stBorder(3, ST.Color.black)
        .modifier(STAmountShadow(inSheet: inSheet))
        .stDefaultMargin(top: 12)
    }
}

private struct STAmountShadow: ViewModifier {
    var inSheet: Bool
    func body(content: Content) -> some View {
        if inSheet { content.stHardShadow(ST.Color.lime, 4) } else { content.stPopShadow() }
    }
}
