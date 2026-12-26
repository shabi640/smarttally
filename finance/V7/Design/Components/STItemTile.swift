//
//  STItemTile.swift —— kit.js `tile({ ic, name, st, how })` / `tiles(items, cls)` / kit.css `.tile` `.tiles` `.slots`
//  （街上的东西：目录里的一件。on 挂着 / have 有了 / lock 还没有）
//
//  .tiles { display: grid; grid-template-columns: repeat(4, 1fr); gap: 8px; margin-top: 8px }
//  .tile { background: --panel; border: 2px solid --line; padding: 10px 4px 8px; display: flex; flex-direction: column;
//          align-items: center; gap: 5px; text-align: center; min-height: 92px }        （一行里的格子被拉成一样高：grid stretch）
//  .tile .ic { width: 34px; height: 34px; place-items: center; background: --panel-2; color: --ink }   .tile .ic svg { 22×22; stroke-width: 1.8 }
//  .tile b { font: 900 10px/1.2; letter-spacing: .04em }
//  .tile small { font: 400 7.5px/1.3 mono; color: --ink-3; letter-spacing: .02em }
//  .tile.on { border-color: --lime }   .on .ic { background: --lime; color: --black }   .on small { color: --lime-text; font-weight: 700 }
//  .tile.have { border-color: --ink-2 }   .have .ic { background: --white; color: --black }
//  .tile.lock { border-style: dashed }   .lock .ic { color: --ink-3 }   .lock b { color: --ink-2 }
//  .tiles.wide { grid-template-columns: repeat(7, 96px); gap: 10px; margin-top: 0 }   .tiles.wide .tile { min-height: 100px }
//  .slots { display: grid; grid-template-columns: repeat(6, 1fr); gap: 6px; margin-top: 12px }   （tiles(HUNG, 'slots') ⇒ class="tiles slots"，.slots 在后胜出）
//  .slots .tile { min-height: 74px; padding: 7px 2px 6px; gap: 4px }   .slots .tile .ic { 28×28 }   svg 18×18   b 9px   small 7px
//  白天：.tile { background: #FFFFFF; border-color: #D6D4CC }   .tile .ic { background: #F1EFE8 }
//        .tile.have { border-color: --black }   .tile.have .ic { background: --black; color: #FFFFFF }   .tile.on { border-color: --black }
//      （[light] .tile .ic 与 .tile.on .ic 同权重、白天那条在后 ⇒ 白天「挂着」的图标底是 #F1EFE8 不是荧光黄 —— 22 屏白天稿实测如此）
//

import SwiftUI

struct STItemTile: View {
    enum State: Hashable, Sendable { case on, have, lock }
    /// 放在哪种格子里（.tiles / .tiles.wide / .slots 改尺寸）
    enum Size: Hashable, Sendable { case normal, wide, slot }

    var icon: String
    var name: String
    var state: State = .lock
    var how: String = ""
    var size: Size = .normal
    var action: (() -> Void)?

    @Environment(\.colorScheme) private var scheme

    init(icon: String, name: String, state: State = .lock, how: String = "", size: Size = .normal,
         action: (() -> Void)? = nil) {
        self.icon = icon; self.name = name; self.state = state; self.how = how; self.size = size; self.action = action
    }

    var body: some View {
        if let action {
            Button(action: action) { tile }.buttonStyle(STPressStyle())
        } else {
            tile
        }
    }

    private var tile: some View {
        let light = scheme == .light
        let slot = size == .slot
        let icBox: CGFloat = slot ? 28 : 34
        let minH: CGFloat = slot ? 74 : (size == .wide ? 100 : 92)
        return VStack(spacing: slot ? 4 : 5) {
            STIcon(icon, size: slot ? 18 : 22, strokeWidth: 1.8)
                .foregroundStyle(iconInk(light))
                .frame(width: icBox, height: icBox)
                .background(iconFill(light))
            STRich.plain(name)
                .stType(.sans(.black, slot ? 9 : 10, lh: 1.2, em: 0.04))
                .foregroundStyle(state == .lock ? ST.Color.ink2 : ST.Color.ink)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if !how.isEmpty {
                STRich.plain(how)
                    .stType(.mono(slot ? 7 : 7.5, bold: state == .on, lh: 1.3, em: 0.02))
                    .foregroundStyle(state == .on ? ST.Color.limeText : ST.Color.ink3)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(slot ? EdgeInsets(top: 9, leading: 4, bottom: 8, trailing: 4)
                      : EdgeInsets(top: 12, leading: 6, bottom: 10, trailing: 6))
        .frame(maxWidth: .infinity, minHeight: minH, maxHeight: .infinity, alignment: .top)
        .background(light ? ST.Color.pureWhite : ST.Color.panel)
        .overlay { border(light) }
    }

    @ViewBuilder private func border(_ light: Bool) -> some View {
        if state == .lock {
            Color.clear.stDashedBorder(2, light ? ST.Color.hex(0xD6D4CC) : ST.Color.line)
        } else {
            Rectangle().strokeBorder(borderColor(light), lineWidth: 2)
        }
    }

    private func borderColor(_ light: Bool) -> Color {
        switch state {
        case .on: return light ? ST.Color.black : ST.Color.lime
        case .have: return light ? ST.Color.black : ST.Color.ink2
        case .lock: return light ? ST.Color.hex(0xD6D4CC) : ST.Color.line
        }
    }

    private func iconFill(_ light: Bool) -> Color {
        switch state {
        case .on: return light ? ST.Color.hex(0xF1EFE8) : ST.Color.lime
        case .have: return light ? ST.Color.black : ST.Color.white
        case .lock: return light ? ST.Color.hex(0xF1EFE8) : ST.Color.panel2
        }
    }

    private func iconInk(_ light: Bool) -> Color {
        switch state {
        case .on: return ST.Color.black
        case .have: return light ? ST.Color.pureWhite : ST.Color.black
        case .lock: return ST.Color.ink3
        }
    }
}

/// 目录里的一件（kit.js tile 的参数）。
struct STItemTileModel: Hashable, Sendable {
    var icon: String
    var name: String
    var state: STItemTile.State = .lock
    var how: String = ""
    /// 这一格能不能点（D2，U3 提的）：网格的 `onTap` 是整格网一起给的，这里按格关掉（22 目录里还没有的那几格不给点）。
    var tappable: Bool = true

    init(icon: String, name: String, state: STItemTile.State = .lock, how: String = "", tappable: Bool = true) {
        self.icon = icon; self.name = name; self.state = state; self.how = how; self.tappable = tappable
    }
}

/// .tiles（4 列 1fr、gap 8、margin-top 8）/ .tiles.wide（7 × 96、gap 10、margin-top 0）。一行里的格子一样高。
struct STItemTiles: View {
    var items: [STItemTileModel]
    var wide: Bool = false
    var onTap: ((Int) -> Void)?

    init(items: [STItemTileModel], wide: Bool = false, onTap: ((Int) -> Void)? = nil) {
        self.items = items; self.wide = wide; self.onTap = onTap
    }

    var body: some View {
        STItemTileGrid(items: items, columns: wide ? 7 : 4, gap: wide ? 10 : 8,
                       fixedWidth: wide ? 96 : nil, size: wide ? .wide : .normal, onTap: onTap)
            .stDefaultMargin(top: wide ? 0 : 8)
    }
}

/// .slots（6 列 1fr、gap 6、margin-top 12；格子用小一号的 .slots .tile）—— 「挂着的」6 个位置。
struct STSlots: View {
    var items: [STItemTileModel]
    var onTap: ((Int) -> Void)?

    init(items: [STItemTileModel], onTap: ((Int) -> Void)? = nil) {
        self.items = items; self.onTap = onTap
    }

    var body: some View {
        STItemTileGrid(items: items, columns: 6, gap: 6, fixedWidth: nil, size: .slot, onTap: onTap)
            .stDefaultMargin(top: 12)
    }
}

/// 网格本体：按行切，行内 HStack（fixedSize 竖向 + 格子 maxHeight: .infinity = grid 的 stretch）。
struct STItemTileGrid: View {
    var items: [STItemTileModel]
    var columns: Int
    var gap: CGFloat
    var fixedWidth: CGFloat?
    var size: STItemTile.Size
    var onTap: ((Int) -> Void)?

    var body: some View {
        let rows = stride(from: 0, to: items.count, by: columns).map { Array($0..<min($0 + columns, items.count)) }
        VStack(alignment: .leading, spacing: gap) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(alignment: .top, spacing: gap) {
                    ForEach(0..<columns, id: \.self) { c in
                        if c < row.count {
                            let i = row[c]
                            let it = items[i]
                            STItemTile(icon: it.icon, name: it.name, state: it.state, how: it.how, size: size,
                                       action: it.tappable ? onTap.map { f in { f(i) } } : nil)
                                .frame(width: fixedWidth)
                                .frame(maxWidth: fixedWidth == nil ? .infinity : nil, maxHeight: .infinity)
                        } else if fixedWidth == nil {
                            Color.clear.frame(maxWidth: .infinity, maxHeight: 0)
                        }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: fixedWidth == nil ? .infinity : nil, alignment: .leading)
    }
}
