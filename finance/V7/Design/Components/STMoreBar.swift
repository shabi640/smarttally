//
//  STMoreBar.swift —— kit.css `.more`（长页底部「往下还有」那一条）
//
//  .more { position: absolute; left: 16px; right: 16px; bottom: 30px; background: --black; color: --lime;
//          padding: 9px 12px; font: 700 10px/1 mono; letter-spacing: .1em; text-align: center;
//          border: 3px solid --black; white-space: nowrap; overflow: hidden }
//  白天：background #FFFFFF; color --black
//

import SwiftUI

struct STMoreBar: View {
    let text: String
    var action: (() -> Void)?

    @Environment(\.colorScheme) private var scheme

    init(_ text: String, action: (() -> Void)? = nil) {
        self.text = text; self.action = action
    }

    var body: some View {
        let light = scheme == .light
        let bar = Text(verbatim: text)
            .stType(.mono(10, bold: true, lh: 1, em: 0.1))
            .foregroundStyle(light ? ST.Color.black : ST.Color.lime)
            .stClipLine(alignment: .center)
            .padding(.vertical, 12)          // padding 9 12 + 3px 边
            .padding(.horizontal, 15)
            .background(light ? ST.Color.pureWhite : ST.Color.black)
            .stBorder(3, ST.Color.black)
        if let action {
            Button(action: action) { bar }.buttonStyle(STPressStyle())
        } else {
            bar
        }
    }
}
