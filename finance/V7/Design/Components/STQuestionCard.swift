//
//  STQuestionCard.swift —— kit.css `.q`（你问掌柜的那一句，15 屏）
//
//  .q { margin-top: 14px; background: --white; color: --black; border: 3px solid --black; padding: 10px 14px 12px; font: 700 15px/1.4 }
//  .q small { display: block; font: 400 9px/1 mono; letter-spacing: .24em; color: #666; margin-bottom: 6px }   「YOU · 14:06」
//

import SwiftUI

struct STQuestionCard: View {
    var small: String
    var text: String

    init(small: String, text: String) { self.small = small; self.text = text }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: small)
                .stType(.mono(9, lh: 1, em: 0.24))
                .foregroundStyle(ST.Color.hex(0x666666))
                .padding(.bottom, 6)
            STRich.plain(text)
                .stType(.sans(.bold, 15, lh: 1.4))
                .foregroundStyle(ST.Color.black)
        }
        .padding(.top, 13)
        .padding(.bottom, 15)
        .padding(.horizontal, 17)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ST.Color.white)
        .stBorder(3, ST.Color.black)
        .stDefaultMargin(top: 14)
    }
}
