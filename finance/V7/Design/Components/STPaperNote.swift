//
//  STPaperNote.swift —— kit.js `pnote(text, { btn, btnCls = 'paper' })` / kit.css `.pnote`
//
//  .pnote { margin-top: 10px; background: --white; color: --black; border: 3px solid --black; padding: 10px 12px;
//           display: flex; gap: 12px; align-items: center; justify-content: space-between }
//  .pnote .tx { font: 500 12px/1.55; flex: 1 }   .tx b { font-weight: 900 }
//  .pnote .tx small { display: block; font: 400 9px/1.4 mono; letter-spacing: .18em; color: #666; margin-bottom: 4px }  英文 .1em
//  .pnote .bt { flex: none }（kit.js：`bt ${btnCls} sm`，默认 paper）
//  .pnote ul { margin: 6px 0 0; padding-left: 16px; font: 500 12px/1.6 }   英文 11px/1.5
//  纸条两种主题一样（纸白）。
//

import SwiftUI

struct STPaperNote: View {
    /// <small> 那一行（「11.23 · 昨天没收摊」）
    var small: String?
    var text: STStripPart?
    /// <ul><li>…（「HOW · 怎么玩」那种）
    var items: [String] = []
    var button: String?
    var buttonIcon: String?
    var buttonStyle: STButton.Style = .paper
    var onButton: () -> Void

    @Environment(\.stEnglish) private var en

    init(small: String? = nil, text: STStripPart? = nil, items: [String] = [], button: String? = nil, buttonIcon: String? = nil,
         buttonStyle: STButton.Style = .paper, onButton: @escaping () -> Void = {}) {
        self.small = small; self.text = text; self.items = items; self.button = button; self.buttonIcon = buttonIcon
        self.buttonStyle = buttonStyle; self.onButton = onButton
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                if let small {
                    Text(verbatim: small)
                        .stType(.mono(9, lh: 1.4, em: en ? 0.1 : 0.18))
                        .foregroundStyle(ST.Color.hex(0x666666))
                        .padding(.bottom, 4)
                }
                if let text {
                    STRich.text(STRich.runs(text.text, bold: text.bold), boldFont: STType.sans(.black, 12, lh: 1.55).font)
                        .stType(.sans(.medium, 12, lh: 1.55))
                }
                if !items.isEmpty {
                    let li = en ? STType.sans(.medium, 11, lh: 1.5) : STType.sans(.medium, 12, lh: 1.6)
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                            HStack(alignment: .firstTextBaseline, spacing: 0) {
                                // list-style disc：圆点在 padding-left 16 的区里（Chrome 的 disc ≈ 0.33em 直径，离字 ~0.5em）
                                Circle().fill(ST.Color.black).frame(width: li.size * 0.36, height: li.size * 0.36)
                                    .frame(width: 16, alignment: .center)
                                    .alignmentGuide(.firstTextBaseline) { d in d[.bottom] + li.size * 0.08 }
                                STRich.plain(item).stType(li)
                            }
                        }
                    }
                    .padding(.top, 6)
                }
            }
            .foregroundStyle(ST.Color.black)
            .frame(maxWidth: .infinity, alignment: .leading)
            if let button {
                STButton(button, icon: buttonIcon, style: buttonStyle, small: true, action: onButton)
                    .fixedSize()
            }
        }
        .padding(.vertical, 13)
        .padding(.horizontal, 15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ST.Color.white)
        .stBorder(3, ST.Color.black)
        .stDefaultMargin(top: 10)
    }
}
