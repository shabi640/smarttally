//
//  STNumPad.swift —— kit.js `pad()` / kit.css `.pad`（数字键盘：1–9、. 、0、退格）
//
//  .pad { display: grid; grid-template-columns: repeat(3, 1fr); gap: 6px; margin-top: 10px }
//  .pad span { height: 52px; background: --black; color: --white; border: 2px solid #333; font: 400 24px/1 Anton }
//  .pad span.alt { background: --panel-2; color: --ink-2; font: 700 13px/1; border-color: --line }   「.」和退格
//  .pad span svg { 22×22 }（del 图标）
//  白天：.pad span { background: #FFFFFF; color: --black; border-color: --black }；.alt { background: #F1EFE8; color: #4F4E4A; border-color: #B9B6AD }
//  弹层里：.alt 用 --panel-2 / --ink-2 / --line；白天弹层：数字键 --black 底 --white 字 --black 边，.alt #E5E3DA / #4F4E4A / #E5E3DA
//

import SwiftUI

struct STNumPad: View {
    enum Key: Hashable { case digit(Int), dot, delete }
    var onKey: (Key) -> Void

    @Environment(\.stInSheet) private var inSheet
    @Environment(\.colorScheme) private var scheme

    init(onKey: @escaping (Key) -> Void = { _ in }) { self.onKey = onKey }

    var body: some View {
        let keys: [Key] = [.digit(1), .digit(2), .digit(3), .digit(4), .digit(5), .digit(6), .digit(7), .digit(8), .digit(9), .dot, .digit(0), .delete]
        Grid(horizontalSpacing: 6, verticalSpacing: 6) {
            ForEach(0..<4, id: \.self) { r in
                GridRow {
                    ForEach(0..<3, id: \.self) { c in key(keys[r * 3 + c]) }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .stDefaultMargin(top: 10)
    }

    private func key(_ k: Key) -> some View {
        let light = scheme == .light
        let alt: Bool = { if case .digit = k { return false } else { return true } }()
        let bg: Color, fg: Color, border: Color
        if alt {
            if inSheet && light { bg = ST.Color.hex(0xE5E3DA); fg = ST.Color.hex(0x4F4E4A); border = ST.Color.hex(0xE5E3DA) }
            else if inSheet { bg = ST.Color.panel2; fg = ST.Color.ink2; border = ST.Color.line }
            else if light { bg = ST.Color.hex(0xF1EFE8); fg = ST.Color.hex(0x4F4E4A); border = ST.Color.hex(0xB9B6AD) }
            else { bg = ST.Color.panel2; fg = ST.Color.ink2; border = ST.Color.line }
        } else {
            if inSheet && light { bg = ST.Color.black; fg = ST.Color.white; border = ST.Color.black }
            else if light { bg = ST.Color.pureWhite; fg = ST.Color.black; border = ST.Color.black }
            else { bg = ST.Color.black; fg = ST.Color.white; border = ST.Color.hex(0x333333) }
        }
        return Button { onKey(k) } label: {
            Group {
                switch k {
                case .digit(let d): Text(verbatim: "\(d)").stType(.display(24, lh: 1))
                case .dot: Text(verbatim: ".").stType(.sans(.bold, 13, lh: 1))
                case .delete: STIcon("del", size: 22)
                }
            }
            .foregroundStyle(fg)
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background(bg)
            .stBorder(2, border)
            .contentShape(Rectangle())
        }
        .buttonStyle(STPressStyle())
    }
}
