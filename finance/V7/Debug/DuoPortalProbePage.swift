//
//  DuoPortalProbePage.swift
//  finance · 弹层「转交给壳」探针 · 探针页、面板、五种转交方式在页面这一侧的写法（D3a 第二段，⛔ 只在调试构建里；入口与问题见 DuoPortalProbe.swift 文件头）
//
//  页面：一个 STShopHead（贴着条时 ✕ 搬到条上 —— 这同时量「方钮的 PreferenceKey 穿不穿得出栈」）+ 三行读数（页面自己的 @State 真值）+ 钮。
//  面板：一张 STBottomSheet，五行读数（按值 / 绑定 / 模型 / 环境 / 环境(带过去)）+ 一个普通 TextField + STNumPad + 关掉。
//  面板「看到的」与页面「真值」各记进日志（键 panel.L<n> / page.L<n>），逐条对。
//

#if DEBUG
import SwiftUI

// MARK: - 登记处、环境键、偏好键、面板值

/// 探针私有的环境键：页面那一层设成 "page-L<层>"，面板在壳里读得到读到什么就是什么，默认 "default"。
struct DuoPortalMarkerKey: EnvironmentKey {
    static let defaultValue = "default"
}

extension EnvironmentValues {
    var duoPortalMarker: String {
        get { self[DuoPortalMarkerKey.self] }
        set { self[DuoPortalMarkerKey.self] = newValue }
    }
}

/// 页面转交给壳的一张面板。`==` 只比 token（每次构造都是新的 UUID ⇒ 每次都算「变了」）。
struct DuoPortalPanel: Equatable {
    var id: String
    var token: UUID
    var view: AnyView
    var dismiss: () -> Void

    static func == (a: DuoPortalPanel, b: DuoPortalPanel) -> Bool { a.token == b.token }
}

/// 面板的偏好键。Value 用数组承载：reduce 追加，壳取第一个、同时把收到的所有 id 记进日志
/// （看根页和 push 页是不是都传上来了）。页面关着时发 []。
struct DuoPortalPanelKey: PreferenceKey {
    static let defaultValue: [DuoPortalPanel] = []
    static func reduce(value: inout [DuoPortalPanel], nextValue: () -> [DuoPortalPanel]) {
        value.append(contentsOf: nextValue())
    }
}

/// 壳在根上 `.environment(registry)` 注入，NavigationStack 的目的页也读得到。
@Observable @MainActor
final class DuoPortalRegistry {
    /// `prefInner` / `env` 两种方式里壳要画的那一张。
    var panel: DuoPortalPanel?
    /// `expand`：哪几层的页面弹层开着。
    private(set) var openPageSheets: Set<Int> = []
    /// 现在是不是手机样子（页面里放读数用）。
    var posturePhone = true
    /// 自动开弹层的请求（层号）；页面看见等于自己的层就开。
    var requestOpen: Int?

    var anyPageSheetOpen: Bool { openPageSheets.isEmpty == false }

    func setPageSheet(_ level: Int, open: Bool) {
        if open { openPageSheets.insert(level) } else { openPageSheets.remove(level) }
    }
}

/// 面板里「模型」那一行读的东西（@Observable）。
@Observable @MainActor
final class DuoPortalProbeCounter {
    var taps = 0
}

// MARK: - 探针页

struct DuoPortalProbePage: View {
    let level: Int
    let mode: DuoPortalMode
    var onPush: () -> Void = {}
    var onPop: () -> Void = {}

    var body: some View {
        // 环境值设在外面一层、`@Environment(\.self)` 在里面一层读 ⇒ 带过去的整份环境里有这个 marker。
        DuoPortalProbePageBody(level: level, mode: mode, onPush: onPush, onPop: onPop)
            .environment(\.duoPortalMarker, "page-L\(level)")
    }
}

private struct DuoPortalProbePageBody: View {
    let level: Int
    let mode: DuoPortalMode
    let onPush: () -> Void
    let onPop: () -> Void

    @Environment(\.self) private var pageEnv
    @Environment(\.stPane) private var pane
    @Environment(DuoPortalRegistry.self) private var registry
    @State private var amount = ""
    @State private var note = ""
    @State private var counter = DuoPortalProbeCounter()
    @State private var showSheet = false

    var body: some View {
        let _ = DuoPortalLog.shared.set("page", level: level, truth)
        ZStack {
            content
            // local / expand：页面自己带宿主（今天的写法）
            if mode == .local || mode == .expand {
                STSheetHost(isPresented: $showSheet) { panelView }
                    .ignoresSafeArea()
            }
        }
        // pref / prefInner：发出去（关着发 []）；env / local / expand 也发 []，不占位
        .preference(key: DuoPortalPanelKey.self, value: portalValue)
        .onChange(of: showSheet, initial: true) { _, open in sheetChanged(open) }
        .onChange(of: registry.requestOpen, initial: true) { _, request in
            guard request == level else { return }
            showSheet = true
            registry.requestOpen = nil
        }
    }

    // MARK: 页面内容

    private var content: some View {
        VStack(alignment: .leading, spacing: 8) {
            STShopHead(closeLabel: "关 · 第 \(level) 层", onClose: onPop) {
                STShopSign(icon: "store", name: "探针 L\(level)", small: "SHOP · D3A")
            }
            readout("amount=\(amount)", id: "d3a.page.amount.L\(level)")
            readout("note=\(note)", id: "d3a.page.note.L\(level)")
            readout("taps=\(counter.taps)", id: "d3a.page.taps.L\(level)")
            HStack(spacing: 10) {
                STButton("开弹层", style: .lime, small: true) { showSheet = true }
                    .accessibilityIdentifier("d3a.open.L\(level)")
                if level == 0 {
                    STButton("进下一层", style: .paper, small: true, action: onPush)
                        .accessibilityIdentifier("d3a.push")
                }
            }
            .padding(.top, 4)
            DuoPortalReadoutView(onlyOnPhone: true)
            Spacer(minLength: 0)
        }
        .padding(.leading, pane.pageLeading)
        .padding(.trailing, pane.pageTrailing)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // 照 STPage：顶上忽略容器安全区（`pane.shopHeadTop` 是从格顶量的，手机 60 / 竖着的上格 88 都已经算进了状态栏）
        .ignoresSafeArea(.container, edges: .top)
    }

    private func readout(_ text: String, id: String) -> some View {
        Text(verbatim: text)
            .font(.system(size: 13, weight: .bold, design: .monospaced))
            .foregroundStyle(ST.Color.ink)
            .accessibilityIdentifier(id)
    }

    // MARK: 面板与转交

    private var panelView: DuoPortalProbePanel {
        DuoPortalProbePanel(mode: mode, level: level, amountValue: amount, amount: $amount, note: $note,
                            counter: counter, pageEnv: pageEnv, onClose: { showSheet = false })
    }

    private func makePortal() -> DuoPortalPanel {
        DuoPortalPanel(id: "L\(level)", token: UUID(), view: AnyView(panelView), dismiss: { showSheet = false })
    }

    private var portalValue: [DuoPortalPanel] {
        (mode == .pref || mode == .prefInner) && showSheet ? [makePortal()] : []
    }

    private func sheetChanged(_ open: Bool) {
        switch mode {
        case .expand:
            registry.setPageSheet(level, open: open)
        case .env:
            // 只登记一次：开 ⇒ 放进去，之后不再更新；关 ⇒ 是自己那一份才清掉
            if open { registry.panel = makePortal() }
            else if registry.panel?.id == "L\(level)" { registry.panel = nil }
        case .local, .pref, .prefInner:
            break
        }
    }

    /// 页面自己的真值（日志键 page.L<层>，和面板看到的 panel.L<层> 逐条对）。
    private var truth: DuoJSON {
        .object([("amount", .str(amount)), ("note", .str(note)), ("taps", .int(counter.taps)), ("showSheet", .bool(showSheet))])
    }
}

// MARK: - 面板

struct DuoPortalProbePanel: View {
    let mode: DuoPortalMode
    let level: Int
    /// 构造面板那一刻按值传进来的 amount。
    let amountValue: String
    @Binding var amount: String
    @Binding var note: String
    let counter: DuoPortalProbeCounter
    let pageEnv: EnvironmentValues
    let onClose: () -> Void

    var body: some View {
        let _ = DuoPortalLog.shared.panel(level: level, field: "value", value: amountValue)
        STBottomSheet(title: "传送门探针 · \(mode.rawValue) · L\(level)", sub: "D3A 调试 · 不是正式界面") {
            VStack(alignment: .leading, spacing: 2) {
                DuoPortalRow(id: "d3a.panel.value", text: "按值 \(amountValue)")
                DuoPortalBindingRow(level: level, amount: $amount)
                DuoPortalObservableRow(level: level, counter: counter)
                DuoPortalEnvRow(level: level, field: "env", label: "环境", id: "d3a.panel.env")
                DuoPortalEnvRow(level: level, field: "envCopied", label: "环境(带过去)", id: "d3a.panel.envCopied")
                    .environment(\.self, pageEnv)
                TextField("打字", text: $note)
                    .font(.system(size: 15, design: .monospaced))
                    .foregroundStyle(ST.Color.ink)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .overlay(Rectangle().strokeBorder(ST.Color.ink2, lineWidth: 2))
                    .accessibilityIdentifier("d3a.panel.field")
                    .padding(.top, 8)
                STNumPad { key in
                    switch key {
                    case .digit(let d): amount += String(d)
                    case .dot: amount += "."
                    case .delete: if amount.isEmpty == false { amount.removeLast() }
                    }
                    counter.taps += 1
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("d3a.panel.pad")
                .padding(.top, 10)
            }
        } buttons: {
            STButton("关掉", style: .paper, small: true, expand: true, action: onClose)
                .accessibilityIdentifier("d3a.panel.close")
        }
        .background {
            GeometryReader { g in
                Color.clear.onChange(of: DuoJSON.object([("frameGlobal", .rect(g.frame(in: .global))),
                                                         ("keyboard", .num(STKeyboard.shared.height))]), initial: true) { _, v in
                    DuoPortalLog.shared.set("panel.frame", level: level, v)
                }
            }
        }
    }
}

/// 一行等宽小字读数。
private struct DuoPortalRow: View {
    let id: String
    let text: String
    var body: some View {
        Text(verbatim: text)
            .font(.system(size: 10, design: .monospaced))
            .foregroundStyle(ST.Color.ink2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier(id)
    }
}

/// 「绑定」：带 @Binding 的小子视图自己读。
private struct DuoPortalBindingRow: View {
    let level: Int
    @Binding var amount: String
    var body: some View {
        let _ = DuoPortalLog.shared.panel(level: level, field: "binding", value: amount)
        DuoPortalRow(id: "d3a.panel.binding", text: "绑定 \(amount)")
    }
}

/// 「模型」：拿着 counter 的小子视图读 counter.taps。
private struct DuoPortalObservableRow: View {
    let level: Int
    let counter: DuoPortalProbeCounter
    var body: some View {
        let _ = DuoPortalLog.shared.panel(level: level, field: "observable", value: String(counter.taps))
        DuoPortalRow(id: "d3a.panel.observable", text: "模型 \(counter.taps)")
    }
}

/// 「环境」：读 `\.duoPortalMarker`。放两份：一份就地读，一份外面套 `.environment(\.self, 页面的 pageEnv)`。
private struct DuoPortalEnvRow: View {
    let level: Int
    let field: String
    let label: String
    let id: String
    @Environment(\.duoPortalMarker) private var marker
    var body: some View {
        let _ = DuoPortalLog.shared.panel(level: level, field: field, value: marker)
        DuoPortalRow(id: id, text: "\(label) \(marker)")
    }
}

// MARK: - 屏上读数（壳的读数：掌柜格里放；手机样子放页面里）

struct DuoPortalReadoutView: View {
    /// true = 只在手机样子时显示（页面里放的那份）。
    var onlyOnPhone = false
    @Environment(DuoPortalRegistry.self) private var registry

    var body: some View {
        let visible = onlyOnPhone == false || registry.posturePhone
        Text(verbatim: DuoPortalLog.shared.readout.joined(separator: "\n"))
            .font(.system(size: 8, design: .monospaced))
            .foregroundStyle(ST.Color.ink3)
            .frame(maxWidth: .infinity, maxHeight: visible ? .infinity : 0, alignment: .topLeading)
            .clipped()
            .opacity(visible ? 1 : 0)
            .accessibilityIdentifier(visible ? "d3a.readout" : "d3a.readout.hidden")
    }
}
#endif
