//
//  STNumPad.swift —— kit.js `pad()` / kit.css `.pad`（数字键盘：1–9、. 、0、退格）
//
//  .pad { display: grid; grid-template-columns: repeat(3, 1fr); gap: 6px; margin-top: 10px }
//  .pad span { height: 52px; background: --black; color: --white; border: 2px solid #333; font: 400 24px/1 Anton }
//  .pad span.alt { background: --panel-2; color: --ink-2; font: 700 13px/1; border-color: --line }   「.」和退格
//  .pad span svg { 22×22 }（del 图标）
//  白天：.pad span { background: #FFFFFF; color: --black; border-color: --black }；.alt { background: #F1EFE8; color: #4F4E4A; border-color: #B9B6AD }
//  弹层里：.alt 用 --panel-2 / --ink-2 / --line；白天弹层：数字键 --black 底 --white 字 --black 边，.alt #E5E3DA / #4F4E4A / #E5E3DA
//  矮屏（环境值 `\.stPane` 的 `compactHeight`，契约 §6.3、RULINGS G2-6；折叠屏支线 5612c654 搬来的读表）：4 列 3 排（kit.css 1208–1211 `.duo .pad`：
//    第 12 个（退格）到第 4 列第 1 排、第 10 个（.）到第 4 列第 2 排、第 11 个（0）到第 4 列第 3 排 ⇒ 1 2 3 ⌫ / 4 5 6 . / 7 8 9 0），
//    键高 50、距上 8（kit.css 1231–1232 `.duo .dpane .pad`）。手机仍是 3 列 4 排、键高 52、距上 10。
//    「字段收紧」（`compactFields`，题 140 第 2 条）：只把距上收成 8，排法和键高仍只认 `compactHeight`（键盘还是 3 列 4 排、键 52）。
//    支线的判据是 `pane.kind != .phone && pane.compactHeight`；主线上手机那一格（SE）也要能进矮屏档，所以去掉 `kind` 那一半
//    （表 5.4）。现在 `STPhoneTier.enabled == true`：窗口高 < 700 的手机（今天只有 SE，667）根上给的环境值 `compactHeight` 为真 ⇒ 走矮屏这一支；402、393、440 这类（窗口高 ≥ 700）仍是 `.phone` ⇒ 走原来 3 列 4 排；折叠屏各格自己写各格的 `\.stPane`（`STPhoneTier` 对折叠屏族恒给 `.phone`）。
//  放不下时键高 44（题 606 A，所有者 2026-12-20「都按建议」）：矮屏排法下，钉着底钮的整页（进店页）里，键高 50 时键盘最下一排的底会低过「再往下就得滑」的那条线
//    （= 底钮上沿往上留 8，`STDockBase.clearance`；低过它页面就能往下滑、钮上方就画渐隐，渐隐 + 6 点页面色盖住最下一排：英文进店页带「LEARN」行，SE、折叠屏右格），
//    键高从 50 收到 44（三排共省 18 点），字、键序、列数一个不动；还差 ≤ 2 点再把两道行距各收 1（6 → 5）；再差就不动（原样 50，见 `STNumPadFit`）。
//    判据由页面量好交下来（环境值 `\.stNumPadLimit` + 命名坐标系，`stNumPadFitHost`），没人交 = nil = 键高恒 50（弹层里的键盘、别的页一个像素不变）。
//  再差就钉住（题 608 A，所有者 2026-12-21「都按建议」）：只在手机那一格（`pane.kind == .phone && pane.compactHeight`，今天只有 SE）上，差 > 20.5 时键高 44、行距 6，
//    键盘不再是能滑那段的最后一块 —— 弹层：挪到能滑那段和钮行之间（`STBottomSheet(pad:)`，键盘和钮永远整排看得见，截的是上面的说明小票）；
//    进店页：键盘钉进底托、付钱钮上面 8（页面里原来的位置留一块同高的空，`STNumPadHidden`）。折叠屏各格（kind 不是 .phone）差 > 20.5 仍是原样 50（`Layout.normal`），
//    402 / 393 这类不是矮屏档的手机根本不进这一套。钉键盘这一步单独成一笔提交（所有者要是改主意，退回上一笔即可）。
//

import SwiftUI

struct STNumPad: View {
    enum Key: Hashable { case digit(Int), dot, delete }
    var onKey: (Key) -> Void

    @Environment(\.stInSheet) private var inSheet
    @Environment(\.colorScheme) private var scheme
    @Environment(\.stPane) private var pane
    @Environment(\.stNumPadLimit) private var limit
    @Environment(\.stNumPadForced) private var forced
    @Environment(\.stNumPadLock) private var lock
    @Environment(\.stNumPadDocks) private var docks
    /// 本块上沿在页面内容坐标系里的 y（弹层里没有那个坐标系，量到的数没人读）。不随键高变，所以键高变了不会再量出别的数。
    @State private var top: CGFloat?

    init(onKey: @escaping (Key) -> Void = { _ in }) { self.onKey = onKey }

    /// 键的顺序（行优先）：手机 3 列 `1…9 . 0 ⌫`；矮屏 4 列 `1 2 3 ⌫ / 4 5 6 . / 7 8 9 0`（kit.css 1209–1211）。
    static func keys(compact: Bool) -> [Key] {
        if compact {
            return [.digit(1), .digit(2), .digit(3), .delete,
                    .digit(4), .digit(5), .digit(6), .dot,
                    .digit(7), .digit(8), .digit(9), .digit(0)]
        }
        return [.digit(1), .digit(2), .digit(3), .digit(4), .digit(5), .digit(6), .digit(7), .digit(8), .digit(9), .dot, .digit(0), .delete]
    }

    /// 列数：手机 3、矮屏 4（kit.css 1208 `.duo .pad { grid-template-columns: repeat(4, 1fr) }`）。
    static func columns(compact: Bool) -> Int { compact ? 4 : 3 }

    var body: some View {
        let compact = pane.compactHeight
        let keys = Self.keys(compact: compact)
        let cols = Self.columns(compact: compact)
        let rows = keys.count / cols
        let fit = resolvedFit(compact: compact)
        // 钉住时页面里这一份只占位（同高的空），真的键盘在底托里。要不要让位只看页面给的 `docks`（= 底托这会儿画不画键盘，同一个开关）：
        // 各读各的话（这里读量到的 `fit.pinned`、底托读晚一拍的偏好值），键盘动画里会同时出现两份。
        let hidden = docks && forced == nil
        Grid(horizontalSpacing: 6, verticalSpacing: fit.rowGap) {
            ForEach(0..<rows, id: \.self) { r in
                GridRow {
                    ForEach(0..<cols, id: \.self) { c in key(keys[r * cols + c], height: compact ? fit.keyHeight : 52) }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .modifier(STNumPadTopReader(active: compact && forced == nil, top: $top, pinned: fit.pinned))
        .modifier(STNumPadHidden(hidden: hidden, active: pane.kind == .phone && compact && forced == nil))
        .stDefaultMargin(top: (compact || pane.compactFields) ? 8 : 10)
    }

    /// 键高 / 行距：弹层强给的（`forced`，`STBottomSheet` 的键盘槽）> 矮屏档按量到的差选 > 原样。
    private func resolvedFit(compact: Bool) -> STNumPadFit.Layout {
        if let forced { return forced }
        guard compact else { return .normal }
        return STNumPadFit.layout(overflow: STNumPadFit.overflow(padTop: top, limit: limit), phone: pane.kind == .phone)
    }

    private func key(_ k: Key, height: CGFloat) -> some View {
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
        return Button {
            lock?.pressed = true        // 弹层键盘槽：按过键以后（放大显示的 320 上）键高不再改
            onKey(k)
        } label: {
            Group {
                switch k {
                case .digit(let d): Text(verbatim: "\(d)").stType(.display(24, lh: 1))
                case .dot: Text(verbatim: ".").stType(.sans(.bold, 13, lh: 1))
                case .delete: STIcon("del", size: 22)
                }
            }
            .foregroundStyle(fg)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background(bg)
            .stBorder(2, border)
            .contentShape(Rectangle())
        }
        .buttonStyle(STPressStyle())
    }
}

// MARK: - 放不下时键高 44（题 606 A）

/// 矮屏排法的键盘放不下时的键高 / 行距，和判「放不下」用的几个数（纯函数，单测直接钉）。
/// 「放不下」= 键高 50 时最下一排的底低过「页面不用往下滑」的那条线（`limit`）：线 = 底钮上沿往上 `STDockBase.clearance`（8，`STDockTail` 给内容末尾留的空就是照它算的）。
/// 低过这条线页面就能往下滑，`STDock(fades:)` 在钮上方画 6 点页面色 + 18 点渐隐，盖住最下一排；不低过（含落在渐隐那 24 点里、但页面滑不动的）一个像素不动。
/// 键高收到 44 后三排矮 18，若因此不用滑了，渐隐跟着没了、最下一排整排露出来（SE、折叠屏右格实拍）。
enum STNumPadFit {
    struct Layout: Equatable {
        var keyHeight: CGFloat
        var rowGap: CGFloat
        /// 差得太多（> 20.5）、手机那一格：键盘钉住（题 608 A）。折叠屏各格、没量到、放得下都是 false。
        var pinned: Bool = false
        /// 放得下 / 不知道（没人交判据）：原来的 50、行距 6。
        static let normal = Layout(keyHeight: tallKey, rowGap: gap)
        /// 整块高。
        var height: CGFloat { CGFloat(STNumPadFit.rows) * keyHeight + CGFloat(STNumPadFit.rows - 1) * rowGap }
    }

    /// 矮屏排法原来的键高（kit.css 1231 `.duo .dpane .pad`）。
    static let tallKey: CGFloat = 50
    /// 放不下时的键高：44 点仍是手指好按的大小。
    static let shortKey: CGFloat = 44
    /// 排与排的缝。
    static let gap: CGFloat = 6
    /// 键高 44 还差一点时每道缝最多再收 1。
    static let tightGap: CGFloat = 5
    static let rows = 3
    /// 键高 50 时三排的整块高 = 162。
    static var tallHeight: CGFloat { CGFloat(rows) * tallKey + CGFloat(rows - 1) * gap }
    /// 44 一档省的高 = 18；再收缝（两道各 1）= 20。
    static var shortSaving: CGFloat { CGFloat(rows) * (tallKey - shortKey) }
    static var tightSaving: CGFloat { shortSaving + CGFloat(rows - 1) * (gap - tightGap) }

    /// 那条线在页面内容坐标系里的 y（页面往上没滑过的样子）：滚动区高 `containerHeight + insetBottom`（量到的 `containerSize` 已扣掉 `contentInsets`，
    /// 见 `STDockBase.scrollsDown(scrollGeometryOffset:…)` 的说明；顶上 inset 与内容顶互相抵掉）减去底钮离底 `dockBottom`、钮高 54、留空 8。
    static func limit(containerHeight: CGFloat, insetBottom: CGFloat, dockBottom: CGFloat) -> CGFloat {
        containerHeight + insetBottom - dockBottom - STDockBase.buttonHeight - STDockBase.clearance
    }

    /// 量到的一次线：线在哪（`y`）和那一刻滚动区底边让着多少（`bottomInset`）。
    struct Line: Equatable {
        var y: CGFloat
        var bottomInset: CGFloat
    }

    /// 量到新的线之后记哪个。手机那一格（钉住只在这儿）只认「底边让得最少」时量到的数，其中只往大记。
    /// 系统键盘收起的动画里（`STKeyboard` 一开始就报 0 了）滚动区是一点点长回来的、给底钮让的那一截一点点撤：两个数不同一拍到，
    /// 线会忽小忽大（SE 实测 589 ↔ 595.3）。小的记下了「钉不钉」中途翻来翻去；大的记下了就回不来、键盘不再钉住。这些半路的数底边都还让着，不认。
    /// 让得比记着的那次还少 = 记着的是半路的数（键盘正收着才进来的页面），换成新的。折叠屏各格窗口会变大变小，照新的记。
    static func keptLine(old: Line?, new: Line, phone: Bool) -> Line {
        guard phone, let old, new.bottomInset >= old.bottomInset else { return new }
        if new.bottomInset > old.bottomInset { return old }
        return new.y > old.y ? new : old
    }

    /// 页面要不要量那条线：只有矮屏排法（`compactHeight`）才量；不量 = nil（页面不写状态，和改 606 之前一样）。
    static func limitIfMeasuring(_ measures: Bool, containerHeight: CGFloat, insetBottom: CGFloat, dockBottom: CGFloat) -> CGFloat? {
        measures ? limit(containerHeight: containerHeight, insetBottom: insetBottom, dockBottom: dockBottom) : nil
    }

    /// 键高 50 时最下一排的底比那条线低多少点（> 0 = 放不下）。任何一头没量到 = nil。
    static func overflow(padTop: CGFloat?, limit: CGFloat?) -> CGFloat? {
        guard let padTop, let limit else { return nil }
        return padTop + tallHeight - limit
    }

    /// 放得下（≤ 0）或不知道 ⇒ 50 / 6；差 ≤ 18 ⇒ 44 / 6；再差 ≤ 20 ⇒ 44 / 5；再差：`phone`（手机那一格，`pane.kind == .phone`）⇒ 44 / 6 且钉住（题 608 A），
    /// 其余（折叠屏各格）⇒ 原样 50 / 6（题 606 那一步照旧，钉住只给手机那一格）。
    /// 差一点点（浮点）当作放得下 / 收得下，同 `STSheetScrollFade.tolerance`。
    static func layout(overflow: CGFloat?, phone: Bool = false) -> Layout {
        guard let overflow, overflow > STSheetScrollFade.tolerance else { return .normal }
        if overflow <= shortSaving + STSheetScrollFade.tolerance { return Layout(keyHeight: shortKey, rowGap: gap) }
        if overflow <= tightSaving + STSheetScrollFade.tolerance { return Layout(keyHeight: shortKey, rowGap: tightGap) }
        return phone ? Layout(keyHeight: shortKey, rowGap: gap, pinned: true) : .normal
    }

    // MARK: 弹层里的键盘槽（题 608 A）

    /// 弹层要不要把键盘放进钉在钮上面的槽里：调用的人给了 `pad:`、又是手机那一格的矮屏档。其余（402 / 393 / 折叠屏 / 没给 `pad:` 的弹层）键盘留在中段里，视图树和原来一样。
    /// `only` = `.tightOnly`（打这张 / 本月电力，题 619 A · T2）：还要是窄屏里的窄屏（`tight`，放大显示的 320），SE 上这两张的键盘照旧在中段里。
    static func slotsPadInSheet(hasPad: Bool, pane: STPaneMetrics, only: STPadSlot = .compact, tight: Bool = false) -> Bool {
        hasPad && pane.kind == .phone && pane.compactHeight && (only == .compact || tight)
    }

    /// 槽里的键盘离上面那块（能滑的中段）的距 = 键盘自己的上边距（矮屏档 8）。
    static let sheetPadTop: CGFloat = 8

    /// 弹层里「中段被截掉 `cut` 点」时键盘该是哪一档（只往下走：键高 50 → 44，不再回 50）。
    /// 判据按键高 50 时的理想高度算（避免「矮了就放得下 ⇒ 判据没了 ⇒ 弹回 50 ⇒ 又放不下」来回跳）：差 = 被截的量 + 现在比 50 时矮的量。
    /// 没截（≤ 0.5）= 放得下，不知道有多宽裕 ⇒ 不动。
    /// `locked`（题 619 A · 补修二）：放大显示的 320 上按过第一颗键以后一律不动 —— 打字时键盘不许上下挪；中段长高了放不下就在中段里滚。
    static func sheetStep(current: Layout, cut: CGFloat, locked: Bool = false) -> Layout {
        guard !locked, cut > STSheetScrollFade.tolerance else { return current }
        var want = layout(overflow: cut + tallHeight - current.height, phone: true)
        want.pinned = false        // 弹层里键盘永远在槽里，没有「钉不钉」；只记键高 / 行距
        return want.height < current.height ? want : current
    }

    /// 页面内容的命名坐标系。
    static let space = "stNumPadContent"
}

/// 弹层的键盘槽给哪些屏开：`compact` = 手机矮屏档（题 608 A，默认：SE 和放大显示）；`tightOnly` = 只给放大显示的 320（题 619 A · T2）。
enum STPadSlot { case compact, tightOnly }

struct STNumPadLimitKey: EnvironmentKey {
    static let defaultValue: CGFloat? = nil
}

extension EnvironmentValues {
    /// 页面交给键盘的「页面不用往下滑的那条线在内容坐标系里的 y」；nil = 没人交（弹层、别的页）⇒ 键盘不挑键高。
    var stNumPadLimit: CGFloat? {
        get { self[STNumPadLimitKey.self] }
        set { self[STNumPadLimitKey.self] = newValue }
    }
}

struct STNumPadForcedKey: EnvironmentKey {
    static let defaultValue: STNumPadFit.Layout? = nil
}

struct STNumPadDocksKey: EnvironmentKey {
    static let defaultValue = false
}

/// 弹层键盘槽记「按过键没有」：`STNumPad` 按任意一颗键（数字、「.」、退格）时置上，弹层关掉跟着丢掉。放在引用里：置它不该引起重画。
@MainActor
final class STPadLock {
    var pressed = false
}

struct STNumPadLockKey: EnvironmentKey {
    static let defaultValue: STPadLock? = nil
}

/// 键盘钉住时「页面里这一份只占位」的开关，和钉在底托里那一份的键高。
struct STNumPadPinnedKey: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

extension EnvironmentValues {
    /// 有人强给键高 / 行距（弹层的键盘槽按弹层放不放得下选好交下来；进店页底托里钉住的那一份固定 44 / 6）；nil = 键盘自己按量到的差选。
    var stNumPadForced: STNumPadFit.Layout? {
        get { self[STNumPadForcedKey.self] }
        set { self[STNumPadForcedKey.self] = newValue }
    }
    /// 弹层的键盘槽交给键盘的那一格（`STPadLock`）；别处 nil。
    var stNumPadLock: STPadLock? {
        get { self[STNumPadLockKey.self] }
        set { self[STNumPadLockKey.self] = newValue }
    }
    /// 底托这会儿画不画那份钉住的键盘（进店页：量出来要钉、且没有系统键盘、没开就地面板）；页面里那一份据此让位；默认 false。
    var stNumPadDocks: Bool {
        get { self[STNumPadDocksKey.self] }
        set { self[STNumPadDocksKey.self] = newValue }
    }
}

/// 钉着底钮的整页（进店页）套在滚动区内容上：开命名坐标系 + 把那条线交给里面的 `STNumPad`。
struct STNumPadFitHost: ViewModifier {
    var limit: CGFloat?
    var docks = false
    func body(content: Content) -> some View {
        content
            .coordinateSpace(name: STNumPadFit.space)
            .environment(\.stNumPadLimit, limit)
            .environment(\.stNumPadDocks, docks)
    }
}

extension View {
    func stNumPadFitHost(limit: CGFloat?, docks: Bool = false) -> some View { modifier(STNumPadFitHost(limit: limit, docks: docks)) }
}

/// 量键盘块的上沿（内容坐标系）。只有矮屏排法（`active == compact`）才挂量的那一层；手机普通档（402、393 这类）一层都不挂、不写状态，和改 606 之前一样。
/// `active` 在这里一直是「排法」本身（同一份读表，不是晚来的开关）：排法变了，键盘本来就整个换（3 列 4 排 ↔ 4 列 3 排），键盘里没有别的状态要保，换支无妨。
/// 弹层里的矮屏键盘也会量，但没有这个命名坐标系，量到的数没人读（`limit` 是 nil ⇒ `overflow` 是 nil ⇒ 键高 50）。
/// （几何回调的 transform 闭包只在几何变时重算，开关要是晚来就量不到：所以不用「有没有人交判据」当开关。）
/// 同时把「现在是不是钉住」（`pinned`）用偏好值往上报（进店页读它决定底托里画不画键盘）；不在矮屏档的键盘一层都不挂、不报。
private struct STNumPadTopReader: ViewModifier {
    var active: Bool
    @Binding var top: CGFloat?
    var pinned: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if active {
            content.onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(STNumPadFit.space)).minY } action: { new in
                if top != new { top = new }
            }
            .preference(key: STNumPadPinnedKey.self, value: pinned)
        } else {
            content
        }
    }
}

/// 钉住时页面里这一份只占位（同高的空：看不见、点不到、读屏跳过），真的键盘在底托里；只有手机矮屏档（`active`）套这层，402 / 393 / 折叠屏不进。
/// 不分两支写（分支一换就是旧的退场、新的进场，系统键盘的动画里两份会同时在）：视图一直是这一个，只改透明度，而且不带动画、一帧换完。
private struct STNumPadHidden: ViewModifier {
    var hidden: Bool
    var active: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if active {
            content
                .opacity(hidden ? 0 : 1)
                .allowsHitTesting(!hidden)
                .accessibilityHidden(hidden)
                .transaction(value: hidden) { $0.animation = nil }
        } else {
            content
        }
    }
}
