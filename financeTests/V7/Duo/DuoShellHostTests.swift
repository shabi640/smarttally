//
//  DuoShellHostTests.swift
//  financeTests · iPhone Duo 适配 D4（壳）· 把真的 `DuoShell` 挂进窗口，量实数
//
//  五个槽和 destination 全用测试里的探针视图（`HostProbe`：一种纯色 + 一个 `@State` 的随机 id + 一个 `TextField` + 一个很长的 `ScrollView`，
//  把框、字、滚动偏移、id 报进一个 `@Observable` 记录盒）。环境给真的 `AppRouter`、`KeeperBridge(presentsAsAvailable: true)`（私有会话流）、内存的 `ModelContainer`。
//  `STLayoutModel` 直接 `receive(…)` D1 夹具里的读数；`safeAreaForTesting` 给夹具那一姿态的数（内屏横 / 外屏 上 0 下 34，内屏竖 上 82 下 34）。
//  期望一律是「和 `DuoShellPlan.make` 对同一组输入算出来的」，再加几处自己量的（条里字段的框、方钮画在哪、第一个亮像素）。
//
//  ⚠️ 窗口只能是 iPhone 17 Pro 的 402 × 874：Duo 的内容框（951 × 669 等）超出窗口的部分照样排版、量全局坐标；要看像素的几条把整个壳 `scaleEffect` 缩进窗口再 `drawHierarchy`。
//  ⚠️ 这里只证壳在 iPhone 上能证的那一半（契约 §5：开合不丢状态、固定的树；§4 / §6 各层的框）；Duo 上的实拍、真机栈深度不在这里。
//
//   1 各层的框 · 1b 每一格读到的窄屏判据（题 530，折叠屏第 ④ 轮）· 2 透明的掌柜层 · 3 换样子不丢东西 · 4 等保留区域只铺页底色 · 5 方钮上条 · 6 焦点 · 7 竖着撑满 · 另有 `DuoLaunchWait` 两条。
//

import Testing
import Foundation
import SwiftUI
import SwiftData
import UIKit
@testable import finance

// MARK: - 记录盒与探针

@MainActor @Observable
private final class HostRecord {
    var ids: [String: UUID] = [:]
    /// 探针铺满的那一层的全局框（忽略安全区 ⇒ = plan 里那一层的框）。
    var frames: [String: CGRect] = [:]
    /// 探针里 `TextField` 那一行的全局框（只看左右：页面内容让没让条）。
    var rows: [String: CGRect] = [:]
    var texts: [String: String] = [:]
    var offsets: [String: CGFloat] = [:]
    /// 探针读到的 `\.stNarrow`（题 530：壳按格往下传的）。
    var narrow: [String: Bool] = [:]
    @ObservationIgnored var setText: [String: (String) -> Void] = [:]
    @ObservationIgnored var scrollTo: [String: (CGFloat) -> Void] = [:]
}

private struct HostProbe: View {
    let name: String
    let color: Color
    var tools: [STRailTool] = []
    let record: HostRecord

    @State private var id = UUID()
    @State private var text = ""
    @State private var position = ScrollPosition(y: 0)
    @Environment(\.stNarrow) private var narrow

    var body: some View {
        ZStack(alignment: .top) {
            // 量在 `.ignoresSafeArea` 里面（拿到的是扩开之后的框，第 0 轮量过）。
            color
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { record.frames[name] = $0 }
                .ignoresSafeArea()
            ScrollView {
                VStack(spacing: 0) {
                    TextField("", text: $text)
                        .accessibilityIdentifier("probe-\(name)")
                        .frame(height: 40)
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { record.rows[name] = $0 }
                    Color.clear.frame(height: 3000)
                }
            }
            .scrollPosition($position)
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { _, y in record.offsets[name] = y }
        }
        .stRailTools(tools)
        .onAppear {
            record.ids[name] = id
            record.texts[name] = text
            let setter = $text
            record.setText[name] = { setter.wrappedValue = $0 }
            let scroller = $position
            record.scrollTo[name] = { scroller.wrappedValue.scrollTo(y: $0) }
        }
        .onChange(of: text) { _, t in record.texts[name] = t }
        .onChange(of: narrow, initial: true) { _, v in record.narrow[name] = v }
    }
}

@MainActor @Observable
private final class HostModel {
    /// 内容框（Duo 一格 / 两格的场景大小，读数的 size）。
    var size: CGSize
    var safe: EdgeInsets
    var scale: CGFloat = 1
    var tools: [STRailTool] = []
    /// 窗口大小（iPhone 17 Pro 的场景 402 × 874）：内容框超出窗口的部分照样排版，左上角对齐。
    let window: CGSize
    init(size: CGSize, safe: EdgeInsets, window: CGSize) { self.size = size; self.safe = safe; self.window = window }
}

private struct HostRoot: View {
    let host: HostModel
    let layout: STLayoutModel
    let router: AppRouter
    let bridge: KeeperBridge
    let container: ModelContainer
    let record: HostRecord

    var body: some View {
        DuoShell(layout: layout, safeAreaForTesting: host.safe,
                 street: { HostProbe(name: "street", color: Color(red: 1, green: 0, blue: 0), tools: host.tools, record: record) },
                 board: { HostProbe(name: "board", color: Color(red: 1, green: 0.5, blue: 0), record: record) },
                 ledger: { HostProbe(name: "ledger", color: Color(red: 0.6, green: 0, blue: 1), record: record) },
                 keeper: { HostProbe(name: "keeper", color: Color(red: 0, green: 1, blue: 0), record: record) },
                 onboarding: { _ in HostProbe(name: "onboarding", color: Color(red: 0.5, green: 0.5, blue: 0.5), record: record) },
                 destination: { _ in HostProbe(name: "dest", color: Color(red: 0, green: 0, blue: 1), record: record) })
            .environment(router)
            .environment(bridge)
            .environment(SubscriptionCenter.shared)
            .modelContainer(container)
            .frame(width: host.size.width, height: host.size.height)
            .scaleEffect(host.scale, anchor: .topLeading)
            // 固定大小的窗口框 + 左上角对齐：内容框比窗口大时往右下溢出（`frame(maxWidth: .infinity)` 会跟着内容撑大再被居中，D3bHost 的挂法只适合 ≤ 窗口的框）。
            .frame(width: host.window.width, height: host.window.height, alignment: .topLeading)
            .ignoresSafeArea()
    }
}

// MARK: - 窗口与取数

/// 一趟测试的全套：窗口、路由、掌柜桥、姿态模型、记录盒。`feed` 一条读数 = 探针来了一条读数（窗口里的内容框跟着读数的大小）。
@MainActor
private final class Harness {
    let record = HostRecord()
    let router = AppRouter()
    let bridge = KeeperBridge(presentsAsAvailable: true, chat: KeeperChat())
    let layout: STLayoutModel
    let host: HostModel
    let window: UIWindow
    private let container: ModelContainer

    /// `railInset`：给窗口根的视图控制器加一份右边的额外安全区，模拟 Duo 上 UIKit 给的真安全区（条那 84，FACTS §6）——
    /// iPhone 窗口左右安全区是 0，不加就量不出「导航栈里的页会不会拿到两份条宽」。
    /// `railInsetLeft`：同上、加在左边：模拟分屏左导航栈里的页从外面收到的左边 84（第 5 轮多窗口变体实测；那时壳读到的左边是 0）。
    init(first: STPostureInputs, safe: EdgeInsets, firstWait: TimeInterval = STPostureTracker.defaultFirstWait,
         key: Bool = false, scale: CGFloat = 1, railInset: CGFloat = 0, railInsetLeft: CGFloat = 0) throws {
        layout = STLayoutModel(firstWait: firstWait)
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = try #require(scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first)
        host = HostModel(size: first.size, safe: safe, window: scene.screen.bounds.size)
        host.scale = scale
        container = try SharedModelContainer.makeInMemoryContainer()
        window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: scene.screen.bounds.size)
        window.overrideUserInterfaceStyle = .dark
        let vc = UIHostingController(rootView: HostRoot(host: host, layout: layout, router: router, bridge: bridge,
                                                         container: container, record: record))
        vc.view.backgroundColor = .clear
        vc.additionalSafeAreaInsets = UIEdgeInsets(top: 0, left: railInsetLeft, bottom: 0, right: railInset)
        window.rootViewController = vc
        if key { window.makeKeyAndVisible() } else { window.isHidden = false }
        window.layoutIfNeeded()
        layout.receive(first)
    }

    func feed(_ r: STPostureInputs, safe: EdgeInsets) {
        host.size = r.size
        host.safe = safe
        layout.receive(r)
    }

    func close() {
        window.endEditing(true)
        window.isHidden = true
        window.rootViewController = nil
    }

    /// 和壳对同一组输入算出来的摆法表。
    func plan(safe: EdgeInsets, keyboardTop: CGFloat? = nil, toolCount: Int = 0) -> DuoShellPlan {
        DuoShellPlan.make(DuoShellPlanInputs(
            posture: layout.posture, readings: layout.inputs, safeTop: safe.top, bottomSafe: safe.bottom,
            keyboardTop: keyboardTop, router: DuoRouterFacts.read(router), pageSheetsOpen: false,
            english: ST.isEnglish, appToolCount: toolCount))
    }
}

private enum Safe {
    static let landscape = EdgeInsets(top: 0, leading: 0, bottom: 34, trailing: 0)     // 外屏 / 内屏横
    static let portrait = EdgeInsets(top: 82, leading: 0, bottom: 34, trailing: 0)     // 内屏竖
}

@MainActor
private func waitUntil(_ seconds: Double = 2, _ condition: @MainActor () -> Bool) async -> Bool {
    await D3bHost.waitUntil(seconds, condition)
}

@MainActor
private func textFields(in root: UIView) -> [UITextField] {
    var out: [UITextField] = []
    func walk(_ v: UIView) {
        if let tf = v as? UITextField { out.append(tf) }
        for s in v.subviews { walk(s) }
    }
    walk(root)
    return out
}

/// 探针里的 `UITextField`：落在记录盒里量到的那一行（全局框）里的第一个。
/// ⚠️ 不能按 `accessibilityIdentifier` 找：SwiftUI 把标识落在读屏元素上、不落在底下的 `UITextField` 上（量过，找不到）。
/// 整个壳被缩放（`scaleEffect`）时行的框是缩放前的、对不上，那几条测试不用它。
/// 看不见的探针（`opacity 0`）SwiftUI 不一定给它建 UIKit 视图：找不到 = 没有（和「不透明度 0」一样不可见），所以「该露的」才要求找得到。
@MainActor
private func probeField(_ name: String, record: HostRecord, in window: UIWindow) -> UITextField? {
    guard let row = record.rows[name] else { return nil }
    return textFields(in: window).first { tf in
        let f = tf.convert(tf.bounds, to: nil)
        return row.insetBy(dx: -1, dy: -1).contains(CGPoint(x: f.midX, y: f.midY))
    }
}

/// 掌柜条里的那个 `UITextField`：落在 `frame`（plan 里掌柜条的框）里的第一个（探针的字段都在页面顶上一行，不会落进条的框）。
@MainActor
private func barField(in window: UIWindow, within frame: CGRect) -> UITextField? {
    textFields(in: window).first { tf in
        let f = tf.convert(tf.bounds, to: nil)
        return frame.contains(CGPoint(x: f.midX, y: f.midY))
    }
}

/// 一个视图沿着图层往上的不透明度连乘（SwiftUI 的 `.opacity` 落在显示列表的图层上）。
@MainActor
private func effectiveOpacity(_ v: UIView) -> Float {
    var o: Float = 1
    var layer: CALayer? = v.layer
    while let l = layer { o *= l.opacity; layer = l.superlayer }
    return o
}

/// 屏幕是 3 倍（1/3 pt 一格）：SwiftUI 摆视图时会把原点吸到像素格，半个点（如 495.5）量出来是 495.667、宽差 0.17，所以比框用 0.34 的容差（一个像素 + 浮点余量）。
private let pixelTolerance: CGFloat = 0.34

private func near(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) <= pixelTolerance }

private func near(_ got: CGRect?, _ want: CGRect) -> Bool {
    guard let got else { return false }
    return near(got.minX, want.minX) && near(got.minY, want.minY) && near(got.width, want.width) && near(got.height, want.height)
}

private func fmt(_ r: CGRect?) -> String {
    guard let r else { return "nil" }
    return "(\(r.minX), \(r.minY), \(r.width), \(r.height))"
}

private func colorDistance(_ p: (r: Int, g: Int, b: Int, a: Int)?, _ c: (Int, Int, Int)) -> Int {
    guard let p else { return Int.max }
    return abs(p.r - c.0) + abs(p.g - c.1) + abs(p.b - c.2)
}

@MainActor
@Suite("D4 · DuoShell 挂进窗口", .serialized, .v7Serial)
struct DuoShellHostTests {

    private func fixture(_ name: String, seq: Int, scene: String? = nil) throws -> STPostureInputs {
        let rs = try DuoFixtures.load(name)
        return try DuoFixtures.at(rs, seq: seq, scene: scene).inputs
    }

    /// 等一个探针的框落到期望上（最多 2 秒），没等到就把最后量到的记成问题。
    private func expectFrame(_ h: Harness, _ name: String, _ want: CGRect, _ label: String) async {
        let ok = await waitUntil { near(h.record.frames[name], want) }
        if !ok {
            let last = h.record.frames[name]
            Issue.record("\(label)：2 秒内没等到期望的框。得到 \(fmt(last))，期望 \(fmt(want))")
        }
    }

    // MARK: - 1 各层的框

    private func checkFrames(_ readings: STPostureInputs, safe: EdgeInsets, label: String) async throws {
        let h = try Harness(first: readings, safe: safe)
        defer { h.close() }
        let p = h.plan(safe: safe)
        #expect(!p.waiting, "\(label)")
        // 街区根页探针 = plan 里街区栈那一层的框；掌柜对话探针 = plan 里掌柜对话那一层的框
        await expectFrame(h, "street", p.appStacks[.street]?.frame ?? .zero, "\(label)·街区根页探针")
        await expectFrame(h, "keeper", p.keeperHome.frame, "\(label)·掌柜对话探针")
        // 页面内容让条：`TextField` 那一行的左右 = 栈那一层的框去掉条那一边的条宽
        let stack = p.appStacks[.street]?.frame ?? .zero
        let left = p.appMetrics.sheetRailInset(.leading), right = p.appMetrics.sheetRailInset(.trailing)
        let wantRow = CGRect(x: stack.minX + left, y: 0, width: stack.width - left - right, height: 0)
        let rowOK = await waitUntil {
            guard let row = h.record.rows["street"] else { return false }
            return near(row.minX, wantRow.minX) && near(row.width, wantRow.width)
        }
        if !rowOK {
            Issue.record("\(label)·页面内容让条：行的 x / 宽 得到 \(fmt(h.record.rows["street"]))，期望 x \(wantRow.minX) 宽 \(wantRow.width)")
        }
        // 掌柜条：条里的 `UITextField` 落在 plan 的框里、竖直居中
        let barFrame = p.keeperBar.frame
        let found = await waitUntil { barField(in: h.window, within: barFrame) != nil }
        #expect(found, "\(label)·掌柜条里的字段应落在 plan 的框 \(fmt(barFrame)) 里")
        if let field = barField(in: h.window, within: barFrame) {
            let f = field.convert(field.bounds, to: nil)
            #expect(barFrame.insetBy(dx: -0.5, dy: -0.5).contains(f), "\(label)·字段框 \(fmt(f)) 应整个在条的框 \(fmt(barFrame)) 里")
            #expect(abs(f.midY - barFrame.midY) < 1, "\(label)·字段竖直居中：字段 midY \(f.midY)，条 midY \(barFrame.midY)")
            #expect(effectiveOpacity(field) > 0.5, "\(label)·掌柜条应是露着的")
        }
        // 露的层看得见、不露的层没人看见：掌柜对话探针在一格时（频道不是掌柜）是不露的
        let keeperField = probeField("keeper", record: h.record, in: h.window)
        if p.keeperHome.visible {
            if let kf = keeperField {
                #expect(effectiveOpacity(kf) > 0.5, "\(label)·掌柜对话探针该是露着的，不透明度 \(effectiveOpacity(kf))")
            } else {
                Issue.record("\(label)·掌柜对话该露着，却找不到探针的字段（行框 \(fmt(h.record.rows["keeper"]))）")
            }
        } else if let kf = keeperField {
            #expect(effectiveOpacity(kf) == 0, "\(label)·掌柜对话探针该是不露的，不透明度 \(effectiveOpacity(kf))")
        }
    }

    @Test func layersLandOnThePlanFramesInnerLandscape() async throws {
        try await checkFrames(try fixture("duo-1113-in-land", seq: 3), safe: Safe.landscape, label: "内屏横")
    }

    @Test func layersLandOnThePlanFramesOuterScreen() async throws {
        try await checkFrames(try fixture("duo-1113-out-kb", seq: 3), safe: Safe.landscape, label: "外屏")
    }

    @Test func layersLandOnThePlanFramesInnerPortrait() async throws {
        try await checkFrames(try fixture("duo-1113-in-port", seq: 3), safe: Safe.portrait, label: "内屏竖")
    }

    // MARK: - 1b 每一格读到的窄屏判据（题 530 = A，折叠屏第 ④ 轮）

    /// 真壳里街区根页探针、掌柜对话探针读到的 `\.stNarrow` = 摆法表给那一层的（= 那一格的宽 < 402）。
    private func checkNarrow(_ readings: STPostureInputs, safe: EdgeInsets, street: Bool, keeper: Bool, label: String) async throws {
        let h = try Harness(first: readings, safe: safe)
        defer { h.close() }
        let p = h.plan(safe: safe)
        #expect(p.appNarrow == street, "\(label)·摆法表 appNarrow")
        #expect(p.keeperNarrow == keeper, "\(label)·摆法表 keeperNarrow")
        let ok = await waitUntil { h.record.narrow["street"] == street && h.record.narrow["keeper"] == keeper }
        if !ok {
            Issue.record("\(label)：街区根页读到 \(String(describing: h.record.narrow["street"]))（期望 \(street)），掌柜对话读到 \(String(describing: h.record.narrow["keeper"]))（期望 \(keeper)）")
        }
    }

    @Test func eachPaneReadsItsOwnNarrowOuterScreen() async throws {
        // 外屏一格 382 宽：街区、掌柜都窄
        try await checkNarrow(try fixture("duo-1113-out-kb", seq: 3), safe: Safe.landscape, street: true, keeper: true, label: "外屏")
    }

    @Test func eachPaneReadsItsOwnNarrowInnerLandscape() async throws {
        // 内屏横：右格 371.5 窄、左格（掌柜）455.5 不窄
        try await checkNarrow(try fixture("duo-1113-in-land", seq: 3), safe: Safe.landscape, street: true, keeper: false, label: "内屏横")
    }

    @Test func eachPaneReadsItsOwnNarrowInnerPortrait() async throws {
        // 内屏竖：上下两格都 669 宽，都不窄
        try await checkNarrow(try fixture("duo-1113-in-port", seq: 3), safe: Safe.portrait, street: false, keeper: false, label: "内屏竖")
    }

    // MARK: - 2 透明的掌柜层

    @Test func keeperLayerPageFillsTheAppColumn() async throws {
        let land = try fixture("duo-1113-in-land", seq: 3)
        let h = try Harness(first: land, safe: Safe.landscape)
        defer { h.close() }
        await expectFrame(h, "street", h.plan(safe: Safe.landscape).appStacks[.street]?.frame ?? .zero, "街区根页探针")
        h.router.pushCarried(.history)                                  // 两格：压进掌柜栈、显示掌柜层（开在 App 格）
        let p = h.plan(safe: Safe.landscape)
        #expect(p.keeperLayer.visible)
        await expectFrame(h, "dest", p.keeperLayer.frame, "掌柜层里压进来的页")
        rectIs(p.keeperLayer.frame, 495.5, 0, 455.5, 669, "掌柜层的框 = App 列")
        // 底下的街区根页还在（栈各自保留），只是不能点了
        #expect(h.record.ids["street"] != nil)
        #expect(!(p.appStacks[.street]?.interactive ?? true))
    }

    @Test func emptyKeeperLayerLetsTheKeeperHomeShowThrough() async throws {
        // 一格（外屏）掌柜频道、栈空：掌柜层是透明根，下面的掌柜对话看得见。整个壳缩进窗口（402 / 466）再取画面。
        let out = try fixture("duo-1113-out-kb", seq: 3)
        let h = try Harness(first: out, safe: Safe.landscape, scale: 0.8)
        defer { h.close() }
        h.router.go(.keeper)
        let shown = await waitUntil { h.record.frames["keeper"] != nil && h.router.channel == .keeper }
        #expect(shown)
        try await Task.sleep(for: .milliseconds(500))
        let p = h.plan(safe: Safe.landscape)
        #expect(p.keeperHome.visible)
        #expect(p.keeperLayer.visible)
        #expect(!p.keeperLayer.interactive)             // 栈空：层不接点击
        guard let image = D3bHost.snapshot(h.window) else {
            Issue.record("取窗口画面失败")
            return
        }
        // 缩 0.8：街区探针（红）已退到后面，掌柜对话探针是纯绿；取内容区中间一点
        let pixel = D3bHost.pixel(image, x: 120, y: 300)
        let d = colorDistance(pixel, (0, 255, 0))
        #expect(d < 60, "掌柜层透明：(120, 300) 应是掌柜对话探针的绿，量到 \(String(describing: pixel))")
    }

    private func rectIs(_ got: CGRect, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ label: String) {
        if let d = DuoCompare.rect(got, CGRect(x: x, y: y, width: w, height: h), label) { Issue.record("\(d)") }
    }

    // MARK: - 3 换样子不丢东西

    @Test func reshapingKeepsIdentityTextScrollAndPaths() async throws {
        let land = try fixture("duo-1113-in-land", seq: 3)
        let out = try fixture("duo-1113-out-kb", seq: 3)
        let port = try fixture("duo-1113-in-port", seq: 3)
        let h = try Harness(first: land, safe: Safe.landscape)
        defer { h.close() }
        let ready = await waitUntil { h.record.ids["street"] != nil && h.record.ids["keeper"] != nil && h.router.arrangement == .dual }
        #expect(ready, "两格下街区与掌柜两个探针都该出来、排法该交给路由变成 .dual")

        // 街区根页：打字、滚到 300；压一页再在它的输入框打字、滚到 200；掌柜对话：打字、滚到 150
        h.record.setText["street"]?("abc")
        h.record.scrollTo["street"]?(300)
        h.record.setText["keeper"]?("kk")
        h.record.scrollTo["keeper"]?(150)
        h.router.push(.history)
        let pushed = await waitUntil { h.record.ids["dest"] != nil }
        #expect(pushed, "街区栈压的页该出来")
        h.record.setText["dest"]?("xyz")
        h.record.scrollTo["dest"]?(200)
        // 滚动偏移：`scrollTo(y:)` 的 y 从内容顶量，`contentOffset` 还要减掉 UIKit 给导航栈里的页加的真安全区（窗口顶 62），所以不拿「300」比，
        // 先等它滚起来（> 100）、再取一次当基线，之后每一步和基线比 ±1。
        let scrolled = await waitUntil {
            h.record.texts["street"] == "abc" && h.record.texts["keeper"] == "kk" && h.record.texts["dest"] == "xyz"
                && (h.record.offsets["street"] ?? 0) > 100 && (h.record.offsets["dest"] ?? 0) > 100
                && abs((h.record.offsets["keeper"] ?? -99) - 150) <= 1
        }
        #expect(scrolled, "打字和滚动该先落地：texts \(h.record.texts)，offsets \(h.record.offsets)")
        try await Task.sleep(for: .milliseconds(300))
        let ids = h.record.ids
        let base = h.record.offsets
        let path = h.router.paths[.street]
        #expect(path == [.history])
        func check(_ step: String) {
            #expect(h.record.ids == ids, "\(step)：探针的随机 id 变了（视图被重建）：之前 \(ids)，现在 \(h.record.ids)")
            #expect(h.record.texts["street"] == "abc", "\(step)：街区字没了：\(String(describing: h.record.texts["street"]))")
            #expect(h.record.texts["keeper"] == "kk", "\(step)：掌柜字没了：\(String(describing: h.record.texts["keeper"]))")
            #expect(h.record.texts["dest"] == "xyz", "\(step)：压进来的页的字没了：\(String(describing: h.record.texts["dest"]))")
            for name in ["street", "keeper", "dest"] {
                let now = h.record.offsets[name] ?? -99, was = base[name] ?? -98
                #expect(abs(now - was) <= 1, "\(step)：\(name) 滚动偏移 \(now)，基线 \(was)")
            }
            #expect(h.router.paths[.street] == [.history], "\(step)：街区栈变了：\(String(describing: h.router.paths[.street]))")
        }

        // 内屏横 → 外屏
        h.feed(out, safe: Safe.landscape)
        let single = await waitUntil { h.router.arrangement == .single }
        #expect(single, "外屏：排法该交给路由变成 .single")
        try await Task.sleep(for: .milliseconds(400))
        check("外屏")
        // 外屏 → 内屏竖
        h.feed(port, safe: Safe.portrait)
        let dualPort = await waitUntil { h.router.arrangement == .dual }
        #expect(dualPort, "内屏竖：排法该变成 .dual")
        try await Task.sleep(for: .milliseconds(400))
        check("内屏竖")
        // 内屏竖 → 内屏横
        h.feed(land, safe: Safe.landscape)
        try await Task.sleep(for: .milliseconds(400))
        #expect(h.router.arrangement == .dual)
        check("内屏横（回来）")
        // 回来之后各层又在 plan 的框里（街区栈压着一页：看压进来的那一页；底下的根页被 UIKit 导航控制器摘出了视图树，量不到有意义的框）
        let backPlan = h.plan(safe: Safe.landscape)
        await expectFrame(h, "dest", backPlan.appStacks[.street]?.frame ?? .zero, "回来后街区栈里压的页")
        await expectFrame(h, "keeper", backPlan.keeperHome.frame, "回来后掌柜对话探针")
    }

    // MARK: - 补回的上安全区到了页面里没有（量具：UIKit 的真安全区会不会叠上去）

    /// 把页面的 `ScrollView` 滚回内容顶（`scrollTo(y: 0)`），这时 `contentOffset.y` = −（页面上方的内容边距）：量出每一页拿到的上边距，
    /// 和 plan 给的补回值比。导航栈里的页（街区栈）背后是 UIKit 的导航控制器，拿的是窗口的真安全区（本机 iPhone 窗口顶 62、底 34），
    /// SwiftUI 这边 `DuoPlace` 补的 `safeAreaPadding` 进不去（2026-11-17 UTC 量：内屏横 plan 补 0、内屏竖补 82，导航栈里的页量到的都是 62 = 窗口真顶）；
    /// 掌柜对话（不在导航栈里）拿的就是 plan 补的那一份。真 Duo 上框贴窗口上 / 下边的地方，UIKit 给的真安全区 = 壳读到的 `safeTop` / `bottomSafe`，所以两者一致（没在 Duo 上验）。
    /// 每一页量到的数写进附件 `shell-rest-insets.txt`；掌柜对话的那条是硬断言。
    @Test func restInsetOfEachPageIsMeasured() async throws {
        var lines: [String] = []
        for (name, readings, safe) in [("内屏横", try fixture("duo-1113-in-land", seq: 3), Safe.landscape),
                                       ("内屏竖", try fixture("duo-1113-in-port", seq: 3), Safe.portrait)] {
            let h = try Harness(first: readings, safe: safe)
            defer { h.close() }
            let ready = await waitUntil { h.record.ids["street"] != nil && h.record.ids["keeper"] != nil && h.router.arrangement == .dual }
            #expect(ready, "\(name)")
            let p = h.plan(safe: safe)
            h.record.scrollTo["street"]?(0)
            h.record.scrollTo["keeper"]?(0)
            try await Task.sleep(for: .milliseconds(600))
            let street = h.record.offsets["street"], keeper = h.record.offsets["keeper"]
            let wantStreet = p.appStacks[.street]?.insets.top ?? -1
            let wantKeeper = p.keeperHome.insets.top
            let win = h.window.safeAreaInsets
            lines.append("\(name)：窗口真安全区 上 \(win.top) / 下 \(win.bottom)；plan 补回 街区栈 上 \(wantStreet)、掌柜对话 上 \(wantKeeper)；"
                         + "量到 街区栈页的内容顶边距 \(-(street ?? 0))、掌柜对话 \(-(keeper ?? 0))")
            #expect(abs(-(keeper ?? 99) - wantKeeper) <= 1, "\(name)：掌柜对话（不在导航栈里）的上边距该 = plan 补回的 \(wantKeeper)，量到 \(-(keeper ?? 0))")
        }
        let text = lines.joined(separator: "\n") + "\n"
        print(text)
        Attachment.record(text, named: "shell-rest-insets.txt")
    }

    /// 导航栈里的页会不会拿到两份条宽：UIKit 在 Duo 上给导航控制器的真安全区里有条那 84（右边），`STDuoPageChrome` 又让了一份。
    /// 用窗口根上 `additionalSafeAreaInsets.right = 84` 模拟那 84，量街区栈根页那一行的左右：该只让一份（宽 = 栈 − 84）。
    /// 修之前（`STDuoPageChrome` 不扣真安全区）量到 298 = 466 − 84 − 84，让了两份（2026-11-17 UTC，xcresult `v7-ai-w2-090029`）。
    @Test func railInsetIsYieldedOnlyOnceInsideNavigationPages() async throws {
        let out = try fixture("duo-1113-out-kb", seq: 3)
        let safe = EdgeInsets(top: 0, leading: 0, bottom: 34, trailing: 84)        // 壳读到的真安全区（外屏：条 84 在右边）
        let h = try Harness(first: out, safe: safe, railInset: 84)
        defer { h.close() }
        let p = h.plan(safe: safe)
        let stack = p.appStacks[.street]?.frame ?? .zero
        let ready = await waitUntil { h.record.rows["street"] != nil && h.record.rows["keeper"] != nil }
        #expect(ready)
        try await Task.sleep(for: .milliseconds(500))
        let street = h.record.rows["street"], keeper = h.record.rows["keeper"]
        let lines = "外屏 + 模拟 UIKit 真安全区右 84：栈框 \(fmt(stack))；街区根页（导航栈里）行 \(fmt(street))；掌柜对话（不在导航栈里）行 \(fmt(keeper))\n"
        print(lines)
        Attachment.record(lines, named: "shell-rail-inset-once.txt")
        #expect(near(street?.width ?? -1, stack.width - 84), "导航栈里的页该只让一份条宽 84：宽该是 \(stack.width - 84)，量到 \(String(describing: street?.width))")
        // 掌柜对话不在导航栈里，UIKit 不给它那 84：`STDuoPageChrome` 拿默认的全 0 真安全区、补满条宽（外屏在掌柜频道时它的内容不能压在条那一列上）。
        // 修之前（真安全区放在整个画布上）量到 466，被扣成了不让条（第 2 轮 `shell-rail-inset-once.txt`）。
        let keeperStackFrame = p.keeperHome.frame
        #expect(near(keeper?.width ?? -1, keeperStackFrame.width - 84), "掌柜对话该让满条宽 84：宽该是 \(keeperStackFrame.width - 84)，量到 \(String(describing: keeper?.width))")
    }

    /// 分屏左：竖条在左，那一边壳读到的真安全区是 0（条宽用兜底 84），可导航栈里的页从外面收到左边 84 ——
    /// 第 5 轮多窗口变体实测（Duo 模拟器 27.2：窗口安全区左 0、街区根页从外面收到的左边 84，`1.1-材料/折叠屏/第5轮/分屏翻转-分析.md`）。
    /// 用窗口根上 `additionalSafeAreaInsets.left = 84` 模拟外面给的那 84、壳读到的左边给 0：该只让一份（宽 = 栈 − 84、左边 = 栈左 + 84）。
    /// 修之前（`STDuoPageChrome` 不忽略外面给的那一边）让了两份：宽 = 栈 − 168（实拍稿图 163 / 236 的内容左边 180，契约 96）。
    @Test func leftSplitRailIsYieldedOnceWhenTheShellReadsZeroOnThatSide() async throws {
        let left = try fixture("duo-1113-split-prom", seq: 10, scene: "0E7DBEB0")   // 469 × 669、竖条在左、安全区 0 / 0 / 34 / 0
        let safe = EdgeInsets(top: 0, leading: 0, bottom: 34, trailing: 0)
        let h = try Harness(first: left, safe: safe, railInsetLeft: 84)
        defer { h.close() }
        #expect(h.layout.posture == .strip(edge: .leading))
        let p = h.plan(safe: safe)
        let stack = p.appStacks[.street]?.frame ?? .zero
        let ready = await waitUntil { h.record.rows["street"] != nil && h.record.rows["keeper"] != nil }
        #expect(ready)
        try await Task.sleep(for: .milliseconds(500))
        let street = h.record.rows["street"], keeper = h.record.rows["keeper"]
        let lines = "分屏左 + 模拟外面给的左边 84（壳读到 0）：栈框 \(fmt(stack))；街区根页（导航栈里）行 \(fmt(street))；掌柜对话（不在导航栈里）行 \(fmt(keeper))\n"
        print(lines)
        Attachment.record(lines, named: "shell-left-split-rail-once.txt")
        #expect(near(street?.width ?? -1, stack.width - 84), "分屏左导航栈里的页该只让一份条宽 84：宽该是 \(stack.width - 84)，量到 \(String(describing: street?.width))")
        #expect(near(street?.minX ?? -1, stack.minX + 84), "分屏左导航栈里的页左边该在栈左 + 84 = \(stack.minX + 84)，量到 \(String(describing: street?.minX))")
        // 掌柜对话不在导航栈里：外面给它的左边本来就是 0，补满条宽（和改前一样）。
        let keeperStackFrame = p.keeperHome.frame
        #expect(near(keeper?.width ?? -1, keeperStackFrame.width - 84), "分屏左掌柜对话该让满条宽 84：宽该是 \(keeperStackFrame.width - 84)，量到 \(String(describing: keeper?.width))")
    }

    /// `STDuoPageChrome.droppedEdges`：只有「条在这一边、壳读到这一边的真安全区是 0」才忽略外面给的这一边；外屏、横着两格、分屏右（那一边真安全区 84）一个都不忽略。
    @Test func pageChromeDropsOnlyTheRailSideTheShellReadsAsZero() {
        func pane(_ edge: HorizontalEdge?) -> STPaneMetrics {
            STPaneMetrics.duo(kind: .main, topBar: 0, rail: edge.map { STRailSpec(edge: $0, width: 84, toolsTop: 14) }, compactHeight: true)
        }
        let zero = EdgeInsets(top: 0, leading: 0, bottom: 34, trailing: 0)
        let bar84 = EdgeInsets(top: 0, leading: 0, bottom: 34, trailing: 84)
        #expect(STDuoPageChrome.droppedEdges(pane: pane(.leading), real: zero) == .leading)        // 分屏左
        #expect(STDuoPageChrome.droppedEdges(pane: pane(.trailing), real: bar84).isEmpty)          // 外屏 / 横着两格的 App 格 / 分屏右
        #expect(STDuoPageChrome.droppedEdges(pane: pane(nil), real: zero).isEmpty)                 // 没有条（竖着的上格、两格里不挨条的格）
        #expect(STDuoPageChrome.droppedEdges(pane: .phone, real: zero).isEmpty)                    // 手机的度量（Duo 族里不用，手机走 STRoutePageChrome）
        #expect(STDuoPageChrome.droppedEdges(pane: pane(.trailing), real: zero) == .trailing)      // 掌柜对话（不在导航栈里、真安全区默认全 0）：外面给它的本来就是 0
    }

    // MARK: - 4 等保留区域

    @Test func waitingShowsOnlyThePageColor() async throws {
        let first = try fixture("duo-1113-out-kb", seq: 1)          // 只有竖条、没有保留区域
        let h = try Harness(first: first, safe: Safe.landscape, firstWait: 3600, scale: 0.8)
        defer { h.close() }
        try await Task.sleep(for: .milliseconds(600))
        #expect(h.layout.family == .duo)
        #expect(h.layout.posture == nil)
        let p = h.plan(safe: Safe.landscape)
        #expect(p.waiting)
        guard let image = D3bHost.snapshot(h.window) else {
            Issue.record("取窗口画面失败")
            return
        }
        // 页底色（`ST.Color.page`，窗口钉成夜间）
        let page = UIColor(ST.Color.page).resolvedColor(with: h.window.traitCollection)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        page.getRed(&r, green: &g, blue: &b, alpha: &a)
        let want = (Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded()))
        for point in [(60, 100), (200, 300), (300, 500)] {
            let px = D3bHost.pixel(image, x: point.0, y: point.1)
            let d = colorDistance(px, want)
            #expect(d <= 6, "等保留区域：\(point) 该是页底色 \(want)，量到 \(String(describing: px))")
        }
        // 各探针都不可见：没有一个探针的字段是露着的
        for name in ["street", "keeper", "board", "ledger"] {
            #expect(h.record.frames[name] == nil || (h.record.frames[name]?.isEmpty ?? true),
                    "等保留区域：\(name) 探针不该有面积，量到 \(fmt(h.record.frames[name]))")
        }
    }

    // MARK: - 5 方钮上条

    /// 缩进窗口取一张画面，在条那一列里往下找第一个亮（白）像素的行；返回换算回场景坐标的「钮顶」（扣掉 3pt 黑边）和亮像素所在的 x 范围。
    private func railButtonTop(_ h: Harness, scale: CGFloat, column: CGFloat, rail: CGRect) async throws -> (top: CGFloat, minX: CGFloat, maxX: CGFloat)? {
        try await Task.sleep(for: .milliseconds(600))
        guard let image = D3bHost.snapshot(h.window) else { return nil }
        let x = Int((column * scale).rounded())
        var firstRow: Int?
        for y in 40..<Int(rail.height * scale) {
            if let px = D3bHost.pixel(image, x: x, y: y), px.r > 200, px.g > 200, px.b > 200 { firstRow = y; break }
        }
        guard let row = firstRow else { return nil }
        var minX = Int.max, maxX = Int.min
        for xx in Int(rail.minX * scale) - 4...min(Int(rail.maxX * scale) + 4, Int(image.size.width) - 1) {
            if let px = D3bHost.pixel(image, x: xx, y: row + 3), px.r > 200, px.g > 200, px.b > 200 { minX = min(minX, xx); maxX = max(maxX, xx) }
        }
        return (CGFloat(row) / scale - 3, CGFloat(minX) / scale, CGFloat(maxX + 1) / scale)
    }

    @Test func railToolLandsInTheRailColumnOnOuterScreen() async throws {
        let out = try fixture("duo-1113-out-kb", seq: 3)
        let scale: CGFloat = 0.8                                   // 466 × 0.8 = 372.8，放得进 402
        let h = try Harness(first: out, safe: Safe.landscape, scale: scale)
        defer { h.close() }
        h.host.tools = [STRailTool(id: "x", icon: "x", label: "关", role: .close, action: {})]
        let p0 = h.plan(safe: Safe.landscape, toolCount: 1)
        let rail = try #require(p0.railFrame)
        let spec = try #require(p0.appMetrics.rail)
        let found = try await railButtonTop(h, scale: scale, column: rail.midX - 14, rail: rail)
        let got = try #require(found, "条那一列里没找到亮的方钮")
        #expect(abs(got.top - spec.toolsTop) <= 3, "外屏：方钮顶该是 \(spec.toolsTop)（≈188），量到 \(got.top)")
        #expect(got.minX >= rail.minX - 2 && got.maxX <= rail.maxX + 2, "外屏：方钮的 x 范围 \(got.minX)…\(got.maxX) 该在条 \(rail.minX)…\(rail.maxX) 里")
        #expect(spec.toolsTop == 188)
    }

    @Test func railToolLandsInTheRailColumnOnInnerLandscape() async throws {
        let land = try fixture("duo-1113-in-land", seq: 3)
        let scale: CGFloat = 0.4                                   // 951 × 0.4 = 380.4，放得进 402
        let h = try Harness(first: land, safe: Safe.landscape, scale: scale)
        defer { h.close() }
        h.host.tools = [STRailTool(id: "x", icon: "x", label: "关", role: .close, action: {})]
        let p0 = h.plan(safe: Safe.landscape, toolCount: 1)
        let rail = try #require(p0.railFrame)
        let spec = try #require(p0.appMetrics.rail)
        let found = try await railButtonTop(h, scale: scale, column: rail.midX - 14, rail: rail)
        let got = try #require(found, "条那一列里没找到亮的方钮")
        #expect(abs(got.top - spec.toolsTop) <= 5, "内屏横：方钮顶该是 \(spec.toolsTop)（≈138），量到 \(got.top)")
        #expect(got.minX >= rail.minX - 4 && got.maxX <= rail.maxX + 4, "内屏横：方钮的 x 范围 \(got.minX)…\(got.maxX) 该在条 \(rail.minX)…\(rail.maxX) 里")
        #expect(spec.toolsTop == 138)
    }

    // MARK: - 6 焦点

    @Test func keeperFocusRequestFocusesTheBarAndHidingReleasesIt() async throws {
        let land = try fixture("duo-1113-in-land", seq: 3)
        let h = try Harness(first: land, safe: Safe.landscape, key: true)
        defer { h.close() }
        let ready = await waitUntil { h.router.arrangement == .dual && h.record.ids["street"] != nil }
        #expect(ready)
        let p = h.plan(safe: Safe.landscape)
        let barFrame = p.keeperBar.frame
        let found = await waitUntil { barField(in: h.window, within: barFrame) != nil }
        #expect(found, "条里的字段该在")
        guard let field = barField(in: h.window, within: barFrame) else { return }
        #expect(!field.isFirstResponder)
        #expect(h.router.keeperFocusRequest == nil)

        h.router.requestKeeperFocus()
        let focused = await waitUntil(2) { field.isFirstResponder }
        #expect(focused, "两格 requestKeeperFocus ⇒ 2 秒内掌柜条的字段是 first responder")
        #expect(h.router.keeperFocusRequest == nil, "请求该被清回 nil")
        #expect(h.router.lastTouched == .keeper)

        // 压一页订阅页：撑满，掌柜条藏起 ⇒ 先放掉焦点
        h.router.push(.paywall(.link))
        let released = await waitUntil(2) { !field.isFirstResponder }
        #expect(released, "撑满、掌柜条藏起 ⇒ first responder 该放掉")
        let hidden = h.plan(safe: Safe.landscape)
        #expect(hidden.spanned)
        #expect(!hidden.keeperBar.visible)
    }

    // MARK: - 7 竖着撑满

    @Test func portraitExpandsWhenASheetOpensInTheAppPane() async throws {
        let port = try fixture("duo-1113-in-port", seq: 3)
        let h = try Harness(first: port, safe: Safe.portrait)
        defer { h.close() }
        let normal = h.plan(safe: Safe.portrait)
        await expectFrame(h, "street", normal.appStacks[.street]?.frame ?? .zero, "未开弹层时街区根页探针")
        rectIs(normal.appStacks[.street]?.frame ?? .zero, 0, 0, 669, 455.5, "未开弹层时 App 格")
        h.router.present(.amount(receiptID: UUID()))                    // 随便一个 UUID：弹层内容画不出来没关系，看框
        let expanded = h.plan(safe: Safe.portrait)
        #expect(expanded.expanded)
        await expectFrame(h, "street", CGRect(x: 0, y: 0, width: 669, height: 951), "开弹层后街区根页探针")
        await expectFrame(h, "keeper", expanded.keeperHome.frame, "开弹层后掌柜对话探针（仍摆在掌柜格那儿，只是不露）")
        #expect(!expanded.keeperHome.visible)
        // 不可见：字段已不存在，或存在但不透明度是 0
        let invisible = await waitUntil {
            guard let kf = probeField("keeper", record: h.record, in: h.window) else { return true }
            return effectiveOpacity(kf) == 0
        }
        #expect(invisible, "开弹层后掌柜对话探针该不可见")
        // 弹层收起，回到上下两格
        h.router.dismissSheet()
        await expectFrame(h, "street", normal.appStacks[.street]?.frame ?? .zero, "关弹层后街区根页探针")
        let back = h.plan(safe: Safe.portrait)
        #expect(!back.expanded)
    }

    // MARK: - DuoLaunchWait

    @Test func launchWaitTimesOutWhenNoReadingEverArrives() async {
        let layout = STLayoutModel()
        let router = AppRouter()
        let clock = ContinuousClock()
        let start = clock.now
        let settled = await DuoLaunchWait.untilSettled(layout: layout, router: router, timeout: .milliseconds(200), poll: .milliseconds(10))
        let elapsed = clock.now - start
        #expect(!settled)
        #expect(elapsed >= .milliseconds(200), "没收过读数 ⇒ 用满超时：用时 \(elapsed)")
    }

    @Test func launchWaitReturnsTrueOnceThePostureIsSettledAndHandedToTheRouter() async throws {
        let layout = STLayoutModel()
        let router = AppRouter()
        layout.receive(try fixture("duo-1113-in-land", seq: 3))
        #expect(layout.posture == .dual)
        // 只有 posture、路由还是一格：还不算
        let early = await DuoLaunchWait.untilSettled(layout: layout, router: router, timeout: .milliseconds(100), poll: .milliseconds(10))
        #expect(!early, "路由还没收到排法 ⇒ 不算定了")
        router.setArrangement(.dual)
        let clock = ContinuousClock()
        let start = clock.now
        let settled = await DuoLaunchWait.untilSettled(layout: layout, router: router)
        #expect(settled)
        #expect(clock.now - start < .milliseconds(200), "已满足 ⇒ 立刻回")
    }
}
