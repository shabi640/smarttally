//
//  STSticker.swift —— kit.js `stk(t, cls)` / kit.css `.stk`
//
//  .stk { transform: rotate(-5deg); background: --white; color: --black; border: 2px solid --black;
//         font: 700 10px/1 mono; letter-spacing: .08em; padding: 4px 7px; box-shadow: 3px 3px 0 --black }
//  .stk.lime { background: --lime }；英文 letter-spacing .04em。
//

import SwiftUI

struct STSticker: View {
    let text: String
    var lime: Bool = false

    @Environment(\.stEnglish) private var en

    init(_ text: String, lime: Bool = false) {
        self.text = text; self.lime = lime
    }

    var body: some View {
        Text(verbatim: text)
            .stType(.mono(10, bold: true, lh: 1, em: en ? 0.04 : 0.08))
            .foregroundStyle(ST.Color.black)
            .fixedSize()
            .padding(EdgeInsets(top: 6, leading: 9, bottom: 6, trailing: 9))   // padding 4 7 + 2px 边（border-box）
            .background(lime ? ST.Color.lime : ST.Color.white)
            .stBorder(2, ST.Color.black)
            .stHardShadow(ST.Color.black, 3)
            .rotationEffect(.degrees(-5))
    }
}
