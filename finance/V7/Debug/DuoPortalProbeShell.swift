//
//  DuoPortalProbeShell.swift
//  finance · 弹层「转交给壳」探针 · 迷你壳（D3a 第二段，⛔ 只在调试构建里；入口与问题见 DuoPortalProbe.swift 文件头）
//
//  读几何 → 判样子 → 摆格子 / 条 / 壳的弹层槽。判样子是契约 §2.3 的简化版（探针私有，D1 的 `STPostureRules` 另写）：
//    有一条竖贯全高、左右两边都 ≥ 320 的 division（且宽 > 高）⇒ dual；有一条横贯全宽、上下两边都 ≥ 320 的 division（且高 > 宽）⇒ stacked；
//    有竖条边 ⇒ strip(边)；都没有 ⇒ phone。
//  矩形（契约 §2.4）：dual 掌柜格 = [0, division.minX)、App 格 = [division.maxX, 条的内边)，条在最外侧（leading 时左右对调，没实测过）；
//    stacked App 格 = 上、掌柜格 = 下、没有条；strip = 场景去掉条那一列；phone = 整块。条宽 = 那一边的安全区（是 0 就用 `STRailSpec.fallbackWidth`）。
//    `expand` + stacked + 有页面弹层开着 ⇒ App 格 = 整块场景、掌柜格透明（不拆）。
//  一棵固定的树（契约 §5）：App 格那一棵 NavigationStack、掌柜格、条、壳的弹层槽在所有样子下都一直在，只改 frame / offset / 透明度 / 能不能点；
//    ⛔ 没有 `if 样子 { A } else { B }` 换容器、没有 `.id(样子)`。
//  条上的方钮：在栈外（根 ZStack 上）用 `overlayPreferenceValue(STRailToolsKey.self)` 收，画成 `STRailToolColumn`；底下 `STRailTabs`。
//  壳的弹层槽：`pref` 在栈外用 `overlayPreferenceValue(DuoPortalPanelKey.self)` 收；`prefInner` / `env` 从登记处读；`dual` ⇒ 槽 = App 格，其余 ⇒ 槽 = 整块场景。
//

#if DEBUG
import SwiftUI

private enum DuoPortalPosture: Equatable {
    case phone, strip(HorizontalEdge), dual, stacked

    var name: String {
        switch self {
        case .phone: return "phone"
        case .strip(let e): return e == .leading ? "strip(leading)" : "strip(trailing)"
        case .dual: return "dual"
        case .stacked: return "stacked"
        }
    }
}

private struct DuoPortalOcclusion: Equatable {
    var frame: CGRect
}

private struct DuoPortalLayout: Equatable {
    var posture: DuoPortalPosture
    var size: CGSize
    var safe: EdgeInsets
    var divisions: [CGRect]
    var barEdge: HorizontalEdge?
    var scene: CGRect
    var appPane: CGRect
    var keeperPane: CGRect          // .zero = 这个样子没有掌柜格
    var rail: CGRect?               // nil = 这个样子没有条
    var railEdge: HorizontalEdge?
    var toolsTop: CGFloat
    var slot: CGRect

    static func make(size: CGSize, safe: EdgeInsets, barEdge: HorizontalEdge?, divisions: [CGRect],
                     occlusions: [DuoPortalOcclusion]) -> DuoPortalLayout {
        let scene = CGRect(origin: .zero, size: size)
        let minPane: CGFloat = 320                       // 契约 §2.3 取值
        var posture = DuoPortalPosture.phone
        var division = CGRect.zero
        if let d = divisions.first(where: { $0.height >= size.height - 1 && size.width > size.height
                                            && min($0.minX, size.width - $0.maxX) >= minPane }) {
            posture = .dual; division = d
        } else if let d = divisions.first(where: { $0.width >= size.width - 1 && size.height > size.width
                                                   && min($0.minY, size.height - $0.maxY) >= minPane }) {
            posture = .stacked; division = d
        } else if let e = barEdge {
            posture = .strip(e)
        }

        var railEdge: HorizontalEdge?
        switch posture {
        case .dual: railEdge = barEdge ?? .trailing
        case .strip(let e): railEdge = e
        case .phone, .stacked: railEdge = nil
        }
        var rail: CGRect?
        if let e = railEdge {
            let inset = e == .trailing ? safe.trailing : safe.leading
            let w = inset > 0 ? inset : STRailSpec.fallbackWidth
            rail = e == .trailing ? CGRect(x: size.width - w, y: 0, width: w, height: size.height)
                                  : CGRect(x: 0, y: 0, width: w, height: size.height)
        }

        var app = scene, keeper = CGRect.zero
        switch posture {
        case .phone:
            break
        case .strip:
            if let r = rail {
                app = railEdge == .trailing ? CGRect(x: 0, y: 0, width: r.minX, height: size.height)
                                            : CGRect(x: r.maxX, y: 0, width: size.width - r.maxX, height: size.height)
            }
        case .dual:
            if let r = rail {
                if railEdge == .trailing {
                    keeper = CGRect(x: 0, y: 0, width: division.minX, height: size.height)
                    app = CGRect(x: division.maxX, y: 0, width: r.minX - division.maxX, height: size.height)
                } else {
                    keeper = CGRect(x: division.maxX, y: 0, width: size.width - division.maxX, height: size.height)
                    app = CGRect(x: r.maxX, y: 0, width: division.minX - r.maxX, height: size.height)
                }
            }
        case .stacked:
            app = CGRect(x: 0, y: 0, width: size.width, height: division.minY)
            keeper = CGRect(x: 0, y: division.maxY, width: size.width, height: size.height - division.maxY)
        }

        // 条上方钮从哪儿开始：条那一列里 active occlusion 的最低点（没有就用上安全区）+ 设计层的间距
        var toolsTop = safe.top
        if let r = rail {
            let hits = occlusions.map(\.frame).filter { $0.intersects(r) }.map(\.maxY)
            toolsTop = hits.max() ?? safe.top
        }
        toolsTop += STRailSpec.toolsSpacing

        let slot = posture == .dual ? app : scene
        return DuoPortalLayout(posture: posture, size: size, safe: safe, divisions: divisions, barEdge: barEdge, scene: scene,
                               appPane: app, keeperPane: keeper, rail: rail, railEdge: railEdge, toolsTop: toolsTop, slot: slot)
    }

    /// 给 App 格的度量：贴着条 ⇒ Duo 一格（kind .main、topBar 0、有条、矮屏）；stacked 上格 ⇒ 顶上有横状态栏（上安全区）；手机 ⇒ 默认。
    var pane: STPaneMetrics {
        if let r = rail, let e = railEdge {
            return .duo(kind: .main, topBar: 0, rail: STRailSpec(edge: e, width: r.width, toolsTop: toolsTop), compactHeight: true)
        }
        if posture == .stacked { return .duo(kind: .main, topBar: safe.top, rail: nil, compactHeight: true) }
        return .phone
    }
}

/// 27.1 才有的一样：toolbarVerticalEdge（环境值）。读到的写进 @State（照 DuoProbeEnv271）。
@available(iOS 27.1, *)
private struct DuoPortalEdgeReader: View {
    @Binding var edge: HorizontalEdge?
    @Environment(\.toolbarVerticalEdge) private var barEdge

    var body: some View {
        Color.clear
            .frame(width: 1, height: 1)
            .allowsHitTesting(false)
            .onChange(of: barEdge, initial: true) { _, v in edge = v }
    }
}

struct DuoPortalProbeShell: View {
    let mode: DuoPortalMode

    @State private var registry = DuoPortalRegistry()
    @State private var path: [Int] = []
    @State private var barEdge: HorizontalEdge?

    var body: some View {
        // 外面这层不忽略安全区，只为取 safeAreaInsets：里面那层 `.ignoresSafeArea()` 的 proxy 报的安全区是 0（Duo 内屏竖着实测）。
        GeometryReader { safeProxy in
            sceneReader(safe: safeProxy.safeAreaInsets)
        }
        .environment(registry)
    }

    /// 里面这层忽略安全区：拿到的 size / reservedRegions 是场景坐标（整块场景，含安全区那一圈）。
    private func sceneReader(safe: EdgeInsets) -> some View {
        GeometryReader { proxy in
            let layout = Self.read(proxy, safe: safe, barEdge: barEdge)
            let expanded = mode == .expand && layout.posture == .stacked && registry.anyPageSheetOpen
            let appRect = expanded ? layout.scene : layout.appPane
            let snapshot = Self.snapshot(mode: mode, layout: layout, expanded: expanded, appRect: appRect)
            ZStack(alignment: .topLeading) {
                ST.Color.page
                keeperPane(layout.keeperPane, hidden: expanded)
                appPane(layout: layout, rect: appRect)
                if #available(iOS 27.1, *) {
                    DuoPortalEdgeReader(edge: $barEdge)
                }
            }
            .frame(width: layout.size.width, height: layout.size.height, alignment: .topLeading)
            // 条（栈外）：页面发的方钮 + 条底四格
            .overlayPreferenceValue(STRailToolsKey.self, alignment: .topLeading) { tools in
                let _ = DuoPortalLog.shared.set("outer.railTools", .arr(tools.map { .str($0.label) }))
                railView(tools: tools, layout: layout)
            }
            // 壳的弹层槽：pref 从栈外的偏好收，其余从登记处读
            .overlayPreferenceValue(DuoPortalPanelKey.self, alignment: .topLeading) { panels in
                let _ = DuoPortalLog.shared.set("outer.panelIDs", .arr(panels.map { .str($0.id) }))
                slotView(panel: mode == .pref ? panels.first : registry.panel, layout: layout)
            }
            .onChange(of: snapshot, initial: true) { _, v in
                DuoPortalLog.shared.set("shell", v)
                registry.posturePhone = layout.posture == .phone
            }
            .task { await autoOpen() }
        }
        .ignoresSafeArea()
    }

    // MARK: 掌柜格

    private func keeperPane(_ r: CGRect, hidden: Bool) -> some View {
        ZStack(alignment: .topLeading) {
            ST.Color.page
            DuoPortalReadoutView()
                .padding(8)
        }
        .frame(width: r.width, height: r.height, alignment: .topLeading)
        .clipped()
        .offset(x: r.minX, y: r.minY)
        .opacity(hidden ? 0 : 1)
        .allowsHitTesting(false)
    }

    // MARK: App 格（一棵固定的 NavigationStack）

    private func appPane(layout: DuoPortalLayout, rect: CGRect) -> some View {
        NavigationStack(path: $path) {
            page(level: 0)
                .modifier(STRoutePageChrome())
                .modifier(DuoPortalInnerCatch(mode: mode))
                .navigationDestination(for: Int.self) { level in
                    page(level: level)
                        .modifier(STRoutePageChrome())
                        .modifier(DuoPortalInnerCatch(mode: mode))
                }
        }
        .environment(\.stPane, layout.pane)
        .frame(width: rect.width, height: rect.height, alignment: .topLeading)
        .clipped()
        .offset(x: rect.minX, y: rect.minY)
    }

    private func page(level: Int) -> some View {
        DuoPortalProbePage(level: level, mode: mode,
                           onPush: { path.append(level + 1) },
                           onPop: { if path.isEmpty == false { path.removeLast() } })
    }

    // MARK: 条

    private func railView(tools: [STRailTool], layout: DuoPortalLayout) -> some View {
        let r = layout.rail ?? .zero
        return VStack(spacing: 0) {
            STRailToolColumn(tools: tools.stRailOrdered)
                .padding(.top, max(0, layout.toolsTop))
            Spacer(minLength: 0)
            STRailTabs(active: .street, keeperLit: layout.posture == .dual)
                .padding(.bottom, layout.safe.bottom)
        }
        .frame(width: r.width, height: r.height, alignment: .top)
        .background(ST.Color.page)
        .clipped()
        .offset(x: r.minX, y: r.minY)
        .opacity(layout.rail == nil ? 0 : 1)
        .allowsHitTesting(layout.rail != nil)
    }

    // MARK: 壳的弹层槽

    private func slotView(panel: DuoPortalPanel?, layout: DuoPortalLayout) -> some View {
        let r = layout.slot
        return STSheetHost(isPresented: Binding(get: { panel != nil }, set: { if $0 == false { panel?.dismiss() } })) {
            if let panel { panel.view }
        }
        .frame(width: r.width, height: r.height, alignment: .bottom)
        .clipped()
        .offset(x: r.minX, y: r.minY)
        .allowsHitTesting(panel != nil)
    }

    // MARK: 几何、读数、自动开

    private static func read(_ proxy: GeometryProxy, safe: EdgeInsets, barEdge: HorizontalEdge?) -> DuoPortalLayout {
        var divisions: [CGRect] = []
        var occlusions: [DuoPortalOcclusion] = []
        if #available(iOS 27.1, *) {
            divisions = proxy.reservedRegions(kind: .division, options: .includeInactive).map(\.frame)
            occlusions = proxy.reservedRegions(kind: .occlusion, options: .includeInactive)
                .filter(\.isActive).map { DuoPortalOcclusion(frame: $0.frame) }
        }
        return .make(size: proxy.size, safe: safe, barEdge: barEdge, divisions: divisions, occlusions: occlusions)
    }

    private static func snapshot(mode: DuoPortalMode, layout: DuoPortalLayout, expanded: Bool, appRect: CGRect) -> DuoJSON {
        let edge: String = layout.barEdge.map { $0 == .leading ? "leading" : "trailing" } ?? "nil"
        let divisions: [DuoJSON] = layout.divisions.map { DuoJSON.rect($0) }
        let rail: DuoJSON = layout.rail.map { DuoJSON.rect($0) } ?? DuoJSON.null
        var pairs: [(String, DuoJSON)] = []
        pairs.append(("mode", DuoJSON.str(mode.rawValue)))
        pairs.append(("posture", DuoJSON.str(layout.posture.name)))
        pairs.append(("scene", DuoJSON.size(layout.size)))
        pairs.append(("safe", DuoJSON.insets(layout.safe)))
        pairs.append(("barEdge", DuoJSON.str(edge)))
        pairs.append(("divisions", DuoJSON.arr(divisions)))
        pairs.append(("appPane", DuoJSON.rect(appRect)))
        pairs.append(("keeperPane", DuoJSON.rect(layout.keeperPane)))
        pairs.append(("slot", DuoJSON.rect(layout.slot)))
        pairs.append(("rail", rail))
        pairs.append(("toolsTop", DuoJSON.num(layout.toolsTop)))
        pairs.append(("expanded", DuoJSON.bool(expanded)))
        return DuoJSON.object(pairs)
    }

    @MainActor
    private func autoOpen() async {
        guard let level = DuoPortalProbe.autoOpenLevel else { return }
        try? await Task.sleep(for: .seconds(1.5))
        if level == 1 {
            path.append(1)
            try? await Task.sleep(for: .seconds(0.8))
        }
        registry.requestOpen = level
    }
}

/// `prefInner`：在栈里面收。根页和目的页各自外面挂一份 onPreferenceChange（`DuoPortalPanel` 的 `==` 只比 token ⇒ 每次都转）。
/// 别的方式也挂着，但什么都不做，免得影响对照。
private struct DuoPortalInnerCatch: ViewModifier {
    let mode: DuoPortalMode
    @Environment(DuoPortalRegistry.self) private var registry

    func body(content: Content) -> some View {
        content.onPreferenceChange(DuoPortalPanelKey.self) { panels in
            guard mode == .prefInner else { return }
            registry.panel = panels.first
        }
    }
}
#endif
