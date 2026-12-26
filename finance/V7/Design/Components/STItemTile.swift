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
//  下一版 · 小屏（设计 DA §3 W1 / 点名表 22 摆件，所有者已点头；窄屏 = 窗口宽 < 402 才生效，402 及更宽原来那一个 `STRich.plain` 一个像素不变）：
//  小格下面那行小字（`how`）一行放不下时只在「 · 」后折（「Aug · fully lit」→「Aug ·」/「fully lit」，「fully lit」一起下去），
//  「2 / 4」这种「数 / 数」是一段、不拆（「Lights 2 /」/「4」→「Lights」/「2 / 4」）；放得下 = 原来的 `Text`，系统自己折出来的样子合规也还是它（`STFoldText`；
//  带「 · 」的串一行放不下一律按规矩排）。名字里有「 · 」（「Ground · left」）同样只在「 · 」后折。读屏标签 = 原句。
//  题 619 A · T6（只在 `\.stTight`，放大显示的 320）：名字里最长的那个词一行放不下（「Snowflakes」断成「Snowflak / es」）⇒ 整组少排几列：
//  挂着的 6 列 → 3 列两排，目录 4 列 → 3 列（`STItemTileFit`）。中文名哪里都能折、不算「词」，所以中文不变。
//  402 及更宽（题 472 A，所有者 2026-12-08 19:44 UTC「都按推荐」，22 英「Up now」六格「Lights 2 /」/「4」）：只认「小字里有『数 / 数』一段、没有「 · 」」这一种真坏了，
//  一行放得下 = 原来的 `Text`（`STFoldText` 的第一支），放不下且系统折法拆了「2 / 4」才接管成「Lights」/「2 / 4」；别的小字（带「 · 」的、没有「数 / 数」的）402 上一个像素不变。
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
            STItemTileName(name: name, slot: slot)
                .foregroundStyle(state == .lock ? ST.Color.ink2 : ST.Color.ink)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if !how.isEmpty {
                STItemTileHow(how: how, bold: state == .on, slot: slot)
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

/// 小格的名字（`.tile b`）：402 及更宽 = 原来的 `STRich.plain(name)`；窄屏上名字里有「 · 」（「Ground · left」）一行放不下 = 只在「 · 」后折（W1：「·」留在上一行行尾，
/// 不再留在第二行开头）；没有「 · 」的名字一律原样。
struct STItemTileName: View {
    var name: String
    var slot: Bool

    var body: some View {
        let style = STType.sans(.black, slot ? 9 : 10, lh: 1.2, em: 0.04)
        if name.contains(" · ") {
            STFoldText(name, style: style, naturalWrap: false, wideJudged: true, original: STRich.plain(name).stType(style))
        } else {
            STRich.plain(name).stType(style)
        }
    }
}

/// 小格下面那行小字（`.tile small`）：窄屏一行放不下 = 只在「 · 」后折、「数 / 数」不拆（W1，`STFoldText`）；
/// 402 及更宽 = 原来的 `STRich.plain(how)`，只有「有『数 / 数』一段、没有「 · 」」的（`foldsOnWide`）也走 `STFoldText`（一行放得下还是原视图，系统折法拆了「2 / 4」才接管）。
struct STItemTileHow: View {
    var how: String
    var bold: Bool
    var slot: Bool

    /// 「2 / 4」「31 / 31」「£318 / 1,200」这种「数 / 数」是一段，里面不断（W1 / W3）。
    static func blocks(_ s: String) -> [String] {
        guard s.contains(" / ") else { return [] }
        let amount = "[£$€¥]?[0-9][0-9,.]*"
        guard let re = try? NSRegularExpression(pattern: "\(amount) / \(amount)") else { return [] }
        return re.matches(in: s, range: NSRange(s.startIndex..., in: s)).compactMap { m in
            Range(m.range, in: s).map { String(s[$0]) }
        }
    }

    var body: some View {
        let style = STType.mono(slot ? 7 : 7.5, bold: bold, lh: 1.3, em: 0.02)
        STFoldText(how, style: style, blocks: Self.blocks(how), naturalWrap: !how.contains(" · "), wideJudged: true, original: STRich.plain(how).stType(style))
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
    /// 320 上几组网格要一起判列数时，把所有组的名字都给进来；nil = 只看这一组。
    var judgeNames: [String]?

    @Environment(\.stTight) private var tight

    init(items: [STItemTileModel], wide: Bool = false, judgeNames: [String]? = nil, onTap: ((Int) -> Void)? = nil) {
        self.items = items; self.wide = wide; self.judgeNames = judgeNames; self.onTap = onTap
    }

    var body: some View {
        grid
            .stDefaultMargin(top: wide ? 0 : 8)
    }

    @ViewBuilder private var grid: some View {
        if tight && !wide {
            STTightTileGrid(items: items, names: judgeNames ?? items.map(\.name), columns: 4, gap: 8, size: .normal, onTap: onTap)
        } else {
            STItemTileGrid(items: items, columns: wide ? 7 : 4, gap: wide ? 10 : 8,
                           fixedWidth: wide ? 96 : nil, size: wide ? .wide : .normal, onTap: onTap)
        }
    }
}

/// .slots（6 列 1fr、gap 6、margin-top 12；格子用小一号的 .slots .tile）—— 「挂着的」6 个位置。
struct STSlots: View {
    var items: [STItemTileModel]
    var onTap: ((Int) -> Void)?

    @Environment(\.stTight) private var tight

    init(items: [STItemTileModel], onTap: ((Int) -> Void)? = nil) {
        self.items = items; self.onTap = onTap
    }

    var body: some View {
        grid
            .stDefaultMargin(top: 12)
    }

    @ViewBuilder private var grid: some View {
        if tight {
            STTightTileGrid(items: items, names: items.map(\.name), columns: 6, gap: 6, size: .slot, onTap: onTap)
        } else {
            STItemTileGrid(items: items, columns: 6, gap: 6, fixedWidth: nil, size: .slot, onTap: onTap)
        }
    }
}

/// 320 上网格几列的判据（题 619 A · T6，纯函数，单测钉）。
enum STItemTileFit {
    static let tightColumns = 3

    /// 名字里不能从中间断的那些词（按空格分；带汉字 / 假名的哪里都能折，不算）。
    static func words(_ names: [String]) -> [String] {
        names.flatMap { $0.split(separator: " ").map(String.init) }
            .filter { w in w.count > 1 && !w.unicodeScalars.contains { $0.value >= 0x2E80 } }
    }

    /// 原来的列数要多宽才能让最长的词一行放下：格子等宽 = 词宽 + 左右内边距。没有要看的词 = 0（一律放得下）。
    static func needed(names: [String], columns: Int, gap: CGFloat, padding: CGFloat, width: (String) -> CGFloat) -> CGFloat {
        guard let widest = words(names).map(width).max() else { return 0 }
        return (widest + padding) * CGFloat(columns) + gap * CGFloat(columns - 1)
    }
}

private struct STTightTileGrid: View {
    var items: [STItemTileModel]
    var names: [String]
    var columns: Int
    var gap: CGFloat
    var size: STItemTile.Size
    var onTap: ((Int) -> Void)?

    var body: some View {
        let slot = size == .slot
        let style = STType.sans(.black, slot ? 9 : 10, lh: 1.2, em: 0.04)
        let need = STItemTileFit.needed(names: names, columns: columns, gap: gap, padding: slot ? 8 : 12) { STMeasure.width($0, style) }
        ViewThatFits(in: .horizontal) {
            STIdealWidthShell(fixed: need) { grid(columns) }
            grid(STItemTileFit.tightColumns)
        }
    }

    private func grid(_ n: Int) -> some View {
        STItemTileGrid(items: items, columns: n, gap: gap, fixedWidth: nil, size: size, onTap: onTap)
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
