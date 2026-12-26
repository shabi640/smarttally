//
//  STNote.swift —— kit.css `.note`
//
//  .note { margin-top: 12px; font: 400 10px/1.6 mono; color: --ink-3; letter-spacing: .04em }
//  （弹层底下的 foot 也是它，居中：style="text-align:center"）
//

import SwiftUI

struct STNote: View {
    let text: Text
    var center: Bool = false
    var color: Color = ST.Color.ink3

    init(_ text: String, center: Bool = false, color: Color = ST.Color.ink3) {
        self.text = Text(verbatim: text); self.center = center; self.color = color
    }
    init(text: Text, center: Bool = false, color: Color = ST.Color.ink3) {
        self.text = text; self.center = center; self.color = color
    }

    var body: some View {
        text
            .stType(.mono(10, lh: 1.6, em: 0.04))
            .foregroundStyle(color)
            .multilineTextAlignment(center ? .center : .leading)
            .frame(maxWidth: .infinity, alignment: center ? .center : .leading)
            .stDefaultMargin(top: 12)
    }
}
