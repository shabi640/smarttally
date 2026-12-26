//
//  D5PageTests.swift
//  financeTests · iPhone Duo 适配 D5（写手 1）· 进店页、新建店页读每格的度量 + 页面 / 根页的 Duo 渲染探针
//
//  壳（D4）还没写出来，Duo 上的样子用「把页面装进一个 Duo 大小的真 `UIWindow` + 手动设 `\.stPane`」的探针来看：
//   · 窗口贴屏幕底放（`y = 场景高 − 窗口高`），根上不忽略安全区 ⇒ 窗口里上安全区 0、下安全区 34，和 Duo 实测一样（FACTS §6：内屏横 / 外屏都是上 0、下 34）；
//   · 页面要的环境照 `financeApp.swift` 给（路由、掌柜桥、订阅中心、容器、外观、语言），再加 `\.stPane`（手机不设）。
//
//  三种格（数都出自契约 §2.4 与 FACTS，没有凭感觉的）：
//   · 内屏横 · 右格（App 格）：窗口 371.5 × 669（契约 §2.4 实测：App 格宽 371.5，division 高 669）；
//     条 `STRailSpec(edge: .trailing, width: 84, toolsTop: 138)`（宽 84 = 契约 §2.4 实测；toolsTop 138 = 条里 active occlusion 最低点 124（契约 §2.4）+ `STRailSpec.toolsSpacing` 14）；
//     `footHeight` 改成 34（契约 §6.1：两格时 App 格给不含键盘的下安全区，实测 34）；`compactHeight = true`（契约 §6.1 D4 的两条）。
//   · 外屏一格：窗口 382 × 678（外屏 466 × 678 去掉 84 的条，契约 §2.4 / D3b-NOTES ⑤-7）；条 toolsTop 188（= 外屏 occlusion 最低点 174 + 14）；`footHeight` 保持工厂给的 92。
//   · 手机：窗口 402 × 874（y = 0），不设 `\.stPane`（读到默认值 = 手机常数）。
//
//  ① 条上收到的方钮（`overlayPreferenceValue(STRailToolsKey.self)` 在页面外面收，办法照 `D3bGalleryTests.GalleryToolBox`）：
//     进店页、新建店页在两种 Duo 度量下都恰好 1 颗关闭钮（`id == "close"` / `.close` / `x`，字按页、按语言）；手机 0 颗。调它的 `action()` = 原来的「关掉」：路由栈少一层。
//  ② 渲染探针出图：进店页（07 草稿）、新建店页 × 三种格 × 夜街中文 / 白天英文，`drawHierarchy` scale 2，写 `/tmp/v7-design-probe/d5-<页>-<格>-<dark|light>-<zh|en>.png`；
//     每张图里页面那个竖向 `UIScrollView` 的 `bounds.height` / `contentSize.height` / `adjustedContentInset` 追加记进 `d5-page-metrics.txt`（只记数、不断言）。
//  ③ 三个根页（街区 / 告示 / 账本）同样出图；`LedgerHome` 在 Duo 下条上恰好 1 颗放大镜（`search` / `.action`），手机 0；街区、告示两种都是 0（章数不是方钮）。
//
//  ④ 页面自带的弹层宿主在 Duo 竖条旁「只让一次」条宽（`NewShopPage` 的额度 / 放在哪两个宿主套 `.ignoresSafeArea(.container, edges: .horizontal)`）：
//     宿主控制器的 `additionalSafeAreaInsets.right = 84` 模拟导航栈里的页在 Duo 上拿到的真安全区（D4 实测）+ `\.stPane` = Duo 右格；开着的 `STSheetHost` 放一块 200 高的纯色面板，
//     套了的面板宽 402 − 84 = 318、不套的 402 − 168 = 234（多让一份）；条那一列（x 318…402）两种都是暗幕压暗的颜色（暗幕自己 `.ignoresSafeArea()`，不靠宿主套不套；第一趟实测不套的那种也是 (53, 52, 53)）；
//     手机（不设 `\.stPane`、不补安全区）套不套都是满宽 402。
//     ⚠️ `NewShopPage` 的弹层开关是 private 状态、测试打不开，所以用同结构的宿主核；页面那两行（两个 `STSheetHost` 后面各一句 `.ignoresSafeArea(.container, edges: .horizontal)`）由领班读代码核。
//
//  ⚠️ 窗口宽只能 ≤ 模拟器场景宽 402（窗口盖在当前场景上），所以右格取实测的 371.5，不用稿图的 367 / 443。
//

import Testing
import Foundation
import SwiftUI
import SwiftData
import UIKit
@testable import finance

// MARK: - 三种格 · 两种外观 · 五个页面

enum D5Cell: String, CaseIterable, Sendable, CustomTestStringConvertible {
    case dual   // 内屏横 · 右格（App 格）
    case out    // 外屏一格
    case phone  // 普通 iPhone（402 × 874，不设 `\.stPane`）

    var testDescription: String { rawValue }

    var size: CGSize {
        switch self {
        case .dual: return CGSize(width: 371.5, height: 669)
        case .out: return CGSize(width: 382, height: 678)
        case .phone: return CGSize(width: 402, height: 874)
        }
    }

    /// nil = 手机（不设环境值）。
    var metrics: STPaneMetrics? {
        switch self {
        case .dual:
            var m = STPaneMetrics.duo(kind: .main, topBar: 0,
                                      rail: STRailSpec(edge: .trailing, width: 84, toolsTop: 138), compactHeight: true)
            m.footHeight = 34
            return m
        case .out:
            return STPaneMetrics.duo(kind: .main, topBar: 0,
                                     rail: STRailSpec(edge: .trailing, width: 84, toolsTop: 188), compactHeight: true)
        case .phone:
            return nil
        }
    }

    var onRail: Bool { self != .phone }
}

enum D5Look: String, CaseIterable, Sendable, CustomTestStringConvertible {
    case darkZh = "dark-zh"      // 夜街 · 中文
    case lightEn = "light-en"    // 白天 · 英文

    var testDescription: String { rawValue }
    var scheme: ColorScheme { self == .darkZh ? .dark : .light }
    var en: Bool { self == .lightEn }
    var lang: String { en ? "en" : "zh-Hans" }
}

enum D5Page: String, CaseIterable, Sendable, CustomTestStringConvertible {
    case shoppay, newshop, street, board, ledger

    var testDescription: String { rawValue }
}

/// 页面 × 格 × 外观（Swift Testing 的参数化最多收两组实参，三维的探针用它打包）。
struct D5Case: Sendable, CustomTestStringConvertible {
    let page: D5Page
    let cell: D5Cell
    let look: D5Look

    var testDescription: String { "\(page.rawValue)-\(cell.rawValue)-\(look.rawValue)" }

    static func all(_ pages: [D5Page]) -> [D5Case] {
        var out: [D5Case] = []
        for page in pages {
            for cell in D5Cell.allCases {
                for look in D5Look.allCases { out.append(D5Case(page: page, cell: cell, look: look)) }
            }
        }
        return out
    }
}

// MARK: - 收「条」那一头收到的工具

@MainActor
private final class D5ToolBox {
    var tools: [STRailTool] = []
    /// overlay 的闭包被算过几次（手机上收到 0 颗时，用它知道「至少算过一遍」）。
    var passes = 0
    func capture(_ t: [STRailTool]) { tools = t; passes += 1 }
    /// SwiftUI 在页面外面一层读到的安全区（`GeometryProxy.safeAreaInsets`）。
    var safe = EdgeInsets()
}

// MARK: - 环境壳

private struct D5Env: View {
    let page: AnyView
    let router: AppRouter
    let bridge: KeeperBridge
    let container: ModelContainer
    let scheme: ColorScheme
    let en: Bool
    let metrics: STPaneMetrics?
    let box: D5ToolBox

    var body: some View {
        let base = page
            .overlayPreferenceValue(STRailToolsKey.self) { tools in
                let _ = box.capture(tools)
                Color.clear
            }
            .environment(router)
            .environment(bridge)
            .environment(SubscriptionCenter.shared)
            .modelContainer(container)
            .environment(\.colorScheme, scheme)
            .environment(\.stEnglish, en)
            .onGeometryChange(for: EdgeInsets.self) { $0.safeAreaInsets } action: { box.safe = $0 }
        if let metrics {
            base.environment(\.stPane, metrics)
        } else {
            base
        }
    }
}

// MARK: - 一次探针：世界 + 路由 + 窗口

@MainActor
private final class D5Session {
    let page: D5Page
    let cell: D5Cell
    let look: D5Look
    let world: StreetWorld
    let router = AppRouter()
    let box = D5ToolBox()
    let window: UIWindow
    /// 场景高（窗口贴它的底边放）。
    let sceneHeight: CGFloat

    /// 补偿之前宿主视图（`UIHostingController.view`）报的安全区（见 init 里的注释）。
    let rawHostedSafe: UIEdgeInsets

    private let savedAppLanguage: String?
    private let savedSTLanguage: Bool?

    init(page: D5Page, cell: D5Cell, look: D5Look) throws {
        self.page = page
        self.cell = cell
        self.look = look
        let savedApp = AppLanguage.testOverride
        let savedST = ST.languageOverride
        savedAppLanguage = savedApp
        savedSTLanguage = savedST
        AppLanguage.testOverride = look.lang
        ST.languageOverride = look.en
        let world: StreetWorld
        do {
            world = try StreetWorld(fixture: true, lang: look.lang)
        } catch {
            AppLanguage.testOverride = savedApp
            ST.languageOverride = savedST
            throw error
        }
        self.world = world

        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first else {
            world.tearDown()
            AppLanguage.testOverride = savedApp
            ST.languageOverride = savedST
            throw D5Error.noScene
        }
        let sceneHeight = scene.effectiveGeometry.coordinateSpace.bounds.height
        self.sceneHeight = sceneHeight

        // 页面与路由栈
        let view: AnyView
        switch page {
        case .shoppay:
            world.pin(MockupFixture.date(2026, 11, 24, 14, 3))   // 稿里手填页的「今天 14:03」（`MockupScreensU2.pinAfternoon`）
            let coffee = ShopsEngine.allShops(context: world.ctx).first { $0.systemKey == "coffee" }
            // 07-shop-ai 那份草稿（`MockupScreensU2`）：夹具店「咖啡」、商家星巴克 / Starbucks、32、掌柜带来的
            let draft = ReceiptDraft(shopID: coffee?.id, merchant: look.en ? "Starbucks" : "星巴克", amount: 32,
                                     currencyCode: MockupFixture.currency, date: StreetClock.now(),
                                     source: ReceiptSource.keeper, shopName: coffee?.name)
            router.push(.shopPay(shopID: coffee?.id, draft: draft))
            view = AnyView(ShopPayPage(shopID: coffee?.id, draft: draft))
        case .newshop:
            // 24-newshop 的 prepare（`MockupScreensU5`）：夹具里已经有一家「健身」，先拿掉，再把表单填成稿图
            if let gym = ShopsEngine.allShops(context: world.ctx).first(where: { $0.isUserCreated && !$0.isClosed }) {
                world.ctx.delete(gym)
                try? world.ctx.save()
            }
            ShopMockupState.newShopDraft = (name: L("健身", "Gym"), icon: "gym", guess: L("健身房、PureGym", "gym, PureGym"))
            router.push(.newShop)
            view = AnyView(NewShopPage())
        case .street:
            view = AnyView(StreetHome())
        case .board:
            view = AnyView(BoardHome())
        case .ledger:
            view = AnyView(LedgerHome())
        }

        // 窗口：贴屏幕底放，根上不忽略安全区
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: sceneHeight - cell.size.height, width: cell.size.width, height: cell.size.height)
        window.overrideUserInterfaceStyle = look.scheme == .dark ? .dark : .light
        let root = D5Env(page: view, router: router, bridge: KeeperBridge(), container: world.container,
                         scheme: look.scheme, en: look.en, metrics: cell.metrics, box: box)
        let vc = UIHostingController(rootView: root)
        vc.view.backgroundColor = .clear
        window.rootViewController = vc
        window.isHidden = false
        window.layoutIfNeeded()
        // 第一趟量到的怪事（d5-page-metrics.txt）：窗口 371.5 × 669 贴底放（y = 205）时 `window.safeAreaInsets` 是上 0 下 34，
        // 宿主视图（`UIHostingController.view`，SwiftUI 读的就是它）却报上 62 下 34（= 手机整屏窗口的数），和 Duo 实测（上 0 下 34）对不上。
        // 探针要的是 Duo 的数 ⇒ 用 `additionalSafeAreaInsets` 把宿主视图的数补成窗口的数（手机整屏窗口两边本来相同，补 0）。
        let raw = vc.view.safeAreaInsets
        let own = window.safeAreaInsets
        vc.additionalSafeAreaInsets = UIEdgeInsets(top: own.top - raw.top, left: own.left - raw.left,
                                                   bottom: own.bottom - raw.bottom, right: own.right - raw.right)
        window.layoutIfNeeded()
        rawHostedSafe = raw
        self.window = window
    }

    enum D5Error: Error { case noScene }

    /// 用完：藏窗口、清 rootViewController、把世界和语言复原。
    func stop() {
        window.isHidden = true
        window.rootViewController = nil
        ShopMockupState.newShopDraft = nil
        world.tearDown()
        AppLanguage.testOverride = savedAppLanguage
        ST.languageOverride = savedSTLanguage
    }

    // MARK: 等界面落定

    /// 先等条上的钮到齐（`expectTools` = 期望几颗；nil 不等，只等 overlay 至少算过一遍），每 50 ms 看一次、最多 2 秒；
    /// 再等页面那个竖向 `UIScrollView` 的内容高连续 3 次读数不变（每 50 ms 一次，最多 1 秒）—— `.onAppear` 读库的页要等一下。
    func settle(expectTools: Int?) async {
        _ = await waitUntil(2) { [self] in
            if let n = expectTools, n > 0 { return box.tools.count >= n }
            return box.passes >= 1
        }
        var last: CGFloat = -1
        var same = 0
        for _ in 0..<20 {
            window.layoutIfNeeded()
            let h = mainScroll()?.contentSize.height ?? 0
            same = (h == last && h > 0) ? same + 1 : 0
            last = h
            if same >= 3 { break }
            try? await Task.sleep(for: .milliseconds(50))
        }
        window.layoutIfNeeded()
    }

    private func waitUntil(_ seconds: Double, _ condition: @MainActor () -> Bool) async -> Bool {
        for _ in 0..<Int(seconds * 20) {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return condition()
    }

    // MARK: 量

    /// 窗口子视图树里面积最大的那个 `UIScrollView`（页面那个竖向滚动区）。
    func mainScroll() -> UIScrollView? {
        var best: UIScrollView?
        var bestArea: CGFloat = 0
        func walk(_ v: UIView) {
            if let s = v as? UIScrollView {
                let area = s.bounds.width * s.bounds.height
                if area > bestArea { best = s; bestArea = area }
            }
            for sub in v.subviews { walk(sub) }
        }
        walk(window)
        return best
    }

    /// 窗口当前画面，scale 2。
    func snapshot() -> UIImage? {
        window.layoutIfNeeded()
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let renderer = UIGraphicsImageRenderer(bounds: window.bounds, format: format)
        var ok = false
        let image = renderer.image { _ in
            ok = window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        return ok ? image : nil
    }

    var name: String {
        "d5-\(page.rawValue)-\(cell.rawValue)-\(look.rawValue)"
    }

    /// `d5-page-metrics.txt` 里这一张的一行。
    func metricsLine() -> String {
        let w = window.bounds
        var line: String = "\(name) · window \(fmt(w.width))×\(fmt(w.height)) y=\(fmt(window.frame.minY)) scene-h=\(fmt(sceneHeight))"
        line += " window-safe " + topBottom(window.safeAreaInsets)
        line += " hosted-safe " + topBottom(window.rootViewController?.view.safeAreaInsets ?? .zero)
        line += " (补偿前 " + topBottom(rawHostedSafe) + ")"
        line += " swiftui-safe t\(fmt(box.safe.top)) b\(fmt(box.safe.bottom))"
        guard let s = mainScroll() else { return line + " · 没找到 UIScrollView" }
        let a = s.adjustedContentInset
        line += " · scroll bounds.h \(fmt(s.bounds.height)) content.h \(fmt(s.contentSize.height))"
        line += " adjustedInset t\(fmt(a.top)) l\(fmt(a.left)) b\(fmt(a.bottom)) r\(fmt(a.right))"
        return line
    }

    private func topBottom(_ i: UIEdgeInsets) -> String {
        "t\(fmt(i.top)) b\(fmt(i.bottom))"
    }

    private func fmt(_ v: CGFloat) -> String {
        let r = (Double(v) * 100).rounded() / 100
        return r == r.rounded() ? String(Int(r)) : String(r)
    }
}

// MARK: - 弹层宿主「只让一次」的探针

/// 宿主结构探针要量的两个框（全局坐标；`root` 是铺满窗口的那块，用来换成窗口坐标）。
@MainActor @Observable
private final class D5SheetBox {
    var root: CGRect = .zero
    var panel: CGRect = .zero
    /// 面板在窗口坐标里的框。
    var rel: CGRect { panel.offsetBy(dx: -root.minX, dy: -root.minY) }
    var measured: Bool { root.width > 0 && panel.width > 0 }
}

/// 页底色 + 一个一直开着的 `STSheetHost`（面板 = 200 高的纯红）。`NewShopPage` 里两个宿主就是「套了 `.ignoresSafeArea(.container, edges: .horizontal)`」这种结构。
private struct D5SheetRailProbe: View {
    let box: D5SheetBox
    let ignoresHorizontal: Bool

    var body: some View {
        ZStack {
            ST.Color.page.ignoresSafeArea()
            Color.clear
                .ignoresSafeArea()
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { box.root = $0 }
            STSheetHost(isPresented: .constant(true)) {
                Color(red: 1, green: 0, blue: 0)
                    .frame(height: 200)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { box.panel = $0 }
            }
            .ignoresSafeArea(.container, edges: ignoresHorizontal ? .horizontal : [])
        }
    }
}

/// 一格（Duo 右格 / 手机）× 套不套 `.ignoresSafeArea(.container, edges: .horizontal)`。
struct D5SheetRailCase: Sendable, CustomTestStringConvertible {
    let duo: Bool
    let ignoresHorizontal: Bool

    var testDescription: String { (duo ? "duo" : "phone") + (ignoresHorizontal ? "-ignores" : "-plain") }

    static let all: [D5SheetRailCase] = [
        D5SheetRailCase(duo: true, ignoresHorizontal: true),
        D5SheetRailCase(duo: true, ignoresHorizontal: false),
        D5SheetRailCase(duo: false, ignoresHorizontal: true),
        D5SheetRailCase(duo: false, ignoresHorizontal: false),
    ]
}

// MARK: - 套件

@MainActor
@Suite("D5 · 页面读每格的度量", .serialized, .v7Serial)
struct D5PageTests {

    static let outDir = URL(fileURLWithPath: "/tmp/v7-design-probe")
    static let metricsFile = outDir.appendingPathComponent("d5-page-metrics.txt")

    /// 追加一行到 `d5-page-metrics.txt`；同一张图（行首的名字）重跑时先拿掉旧行，免得重复。
    private static func record(_ line: String, key: String, file: URL? = nil) {
        let file = file ?? metricsFile
        try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
        let old = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        var lines = old.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
        lines.removeAll { $0.hasPrefix(key + " ") }
        lines.append(line)
        try? (lines.joined(separator: "\n") + "\n").write(to: file, atomically: true, encoding: .utf8)
    }

    static let sheetFactsFile = outDir.appendingPathComponent("d5-sheet-rail-facts.txt")

    /// 出图：写 PNG、断言写出来了且像素尺寸 = 窗口尺寸 × 2、记数。
    private func renderAndRecord(_ s: D5Session) throws {
        try FileManager.default.createDirectory(at: Self.outDir, withIntermediateDirectories: true)
        let url = Self.outDir.appendingPathComponent(s.name + ".png")
        let image = try #require(s.snapshot(), "drawHierarchy 失败")
        let data = try #require(image.pngData())
        try data.write(to: url)
        #expect(FileManager.default.fileExists(atPath: url.path))
        let cg = try #require(image.cgImage)
        #expect(cg.width == Int(s.cell.size.width * 2), "图宽 ≠ 窗口宽 × 2")
        #expect(cg.height == Int(s.cell.size.height * 2), "图高 ≠ 窗口高 × 2")
        Self.record(s.metricsLine(), key: s.name)
    }

    // MARK: ① 窗口里的安全区

    /// 贴屏幕底放的窗口里上安全区 0、下安全区 34（和 Duo 实测一样，FACTS §6）；手机窗口是整屏：上 62、下 34（契约 §11：安全区 62 / 0 / 34 / 0）。
    @Test("窗口里的安全区 = Duo 实测", arguments: D5Cell.allCases)
    func windowSafeAreaMatchesDuo(cell: D5Cell) async throws {
        let s = try D5Session(page: .shoppay, cell: cell, look: .darkZh)
        defer { s.stop() }
        await s.settle(expectTools: nil)
        let insets = s.window.safeAreaInsets
        let hosted = try #require(s.window.rootViewController?.view.safeAreaInsets)
        let top: CGFloat = cell == .phone ? 62 : 0
        #expect(insets.top == top, "窗口上安全区不对")
        #expect(insets.bottom == 34, "窗口下安全区不对")
        #expect(hosted.top == top && hosted.bottom == 34, "宿主视图的安全区没补成窗口的数")
        #expect(s.box.safe.top == top, "SwiftUI 读到的上安全区不对")
        #expect(s.box.safe.bottom == 34, "SwiftUI 读到的下安全区不对")
    }

    // MARK: ② 条上收到的方钮

    @Test("进店页 · 条上收到的关闭钮", arguments: D5Cell.allCases, D5Look.allCases)
    func shopPayEmitsCloseOnRail(cell: D5Cell, look: D5Look) async throws {
        let s = try D5Session(page: .shoppay, cell: cell, look: look)
        defer { s.stop() }
        await s.settle(expectTools: cell.onRail ? 1 : nil)
        try checkClose(s, label: look.en ? "Close" : "关掉")
    }

    @Test("新建店页 · 条上收到的关闭钮", arguments: D5Cell.allCases, D5Look.allCases)
    func newShopEmitsCloseOnRail(cell: D5Cell, look: D5Look) async throws {
        let s = try D5Session(page: .newshop, cell: cell, look: look)
        defer { s.stop() }
        await s.settle(expectTools: cell.onRail ? 1 : nil)
        try checkClose(s, label: look.en ? "Close" : "不开了")
    }

    /// Duo：恰好 1 颗 `close`，调它的 `action()` = 原来的「关掉」（路由栈少一层）；手机：0 颗。
    private func checkClose(_ s: D5Session, label: String) throws {
        if !s.cell.onRail {
            #expect(s.box.tools.isEmpty, "手机上不该有条上的钮")
            return
        }
        #expect(s.box.tools.count == 1, "Duo 上应恰好 1 颗")
        let tool = try #require(s.box.tools.first)
        #expect(tool.id == "close")
        #expect(tool.role == .close)
        #expect(tool.icon == "x")
        #expect(tool.label == label)
        let before = s.router.path.count
        #expect(before == 1, "起点：路由栈上只有这一页")
        tool.action()
        #expect(s.router.path.count == before - 1, "点条上的 ✕ 应当 = 关掉（路由栈少一层）")
    }

    // MARK: ③ 渲染探针：进店页、新建店页

    @Test("渲染探针 · 进店页 / 新建店页", arguments: D5Case.all([.shoppay, .newshop]))
    func shopPagesProbe(c: D5Case) async throws {
        let s = try D5Session(page: c.page, cell: c.cell, look: c.look)
        defer { s.stop() }
        await s.settle(expectTools: c.cell.onRail ? 1 : nil)
        try renderAndRecord(s)
    }

    // MARK: ④ 三个根页的探针

    @Test("渲染探针 · 街区 / 告示 / 账本", arguments: D5Case.all([.street, .board, .ledger]))
    func rootPagesProbe(c: D5Case) async throws {
        let expected = (c.page == .ledger && c.cell.onRail) ? 1 : 0
        let s = try D5Session(page: c.page, cell: c.cell, look: c.look)
        defer { s.stop() }
        await s.settle(expectTools: expected > 0 ? expected : nil)
        try renderAndRecord(s)
        #expect(s.box.tools.count == expected, "条上方钮的颗数不对")
        if expected == 1, let t = s.box.tools.first {
            #expect(t.icon == "search")
            #expect(t.role == .action)
        }
    }

    // MARK: ⑤ 页面自带的弹层宿主：Duo 竖条旁面板只让一次条宽

    /// 窗口 402 宽（Duo 取 669 高、手机取 874 高），贴屏幕底放；Duo：`additionalSafeAreaInsets.right = 84`（D4 实测：导航栈里的页拿到窗口的真安全区，竖条那一边 84）+ `\.stPane` = Duo 右格（条 84）。
    /// 宿主里放 200 高的纯红面板，量它在窗口里的框；Duo 套了 `.ignoresSafeArea(.container, edges: .horizontal)` 的面板 = 402 − 84 = 318 宽、右缘 318，
    /// 不套的 = 402 − 168 = 234（框被安全区让掉 84、面板又让 84）；手机套不套都是 402。再取图核条那一列（x = 360）：Duo 两种都是暗幕压暗的颜色、不是面板红
    /// （`STSheetHost` 的暗幕自己 `.ignoresSafeArea()`，不靠宿主套不套；套不套只差面板让了几份条宽）。
    @Test("弹层宿主 · Duo 竖条旁面板只让一次条宽", arguments: D5SheetRailCase.all)
    func sheetHostInsetsRailOnce(c: D5SheetRailCase) async throws {
        let size = CGSize(width: 402, height: c.duo ? 669 : 874)
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = try #require(scenes.first)
        let sceneHeight = scene.effectiveGeometry.coordinateSpace.bounds.height
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: sceneHeight - size.height, width: size.width, height: size.height)
        window.overrideUserInterfaceStyle = .light
        let box = D5SheetBox()
        let probe = D5SheetRailProbe(box: box, ignoresHorizontal: c.ignoresHorizontal)
            .environment(\.colorScheme, .light)
        let rootView: AnyView
        if c.duo {
            let m = STPaneMetrics.duo(kind: .main, topBar: 0, rail: STRailSpec(edge: .trailing, width: 84, toolsTop: 138), compactHeight: true)
            rootView = AnyView(probe.environment(\.stPane, m))
        } else {
            rootView = AnyView(probe)
        }
        let vc = UIHostingController(rootView: rootView)
        vc.view.backgroundColor = .clear
        if c.duo { vc.additionalSafeAreaInsets.right = 84 }
        window.rootViewController = vc
        window.isHidden = false
        window.layoutIfNeeded()
        defer { D3bHost.unmount(window) }

        // 等面板的框量到、连续 3 次读数不变（每 50 ms 一次，最多 2 秒）
        var last = CGRect.zero
        var same = 0
        _ = await D3bHost.waitUntil(2) {
            window.layoutIfNeeded()
            same = (box.measured && box.panel == last) ? same + 1 : 0
            last = box.panel
            return same >= 3
        }
        let panel = box.rel
        let expectedWidth: CGFloat = !c.duo ? 402 : (c.ignoresHorizontal ? 318 : 234)
        #expect(box.measured, "没量到面板的框")
        #expect(panel.height == 200, "面板高不是 200")
        #expect(panel.width == expectedWidth, "面板宽不对")
        #expect(panel.minX == 0, "面板左缘不是 0")
        #expect(panel.maxX == expectedWidth, "面板右缘不对")

        // 取图核颜色：面板那一行（窗口高 − 100，面板贴底 200 高）、x = 150（面板里）、x = 360（条那一列）
        let image = try #require(D3bHost.snapshot(window), "drawHierarchy 失败")
        let row = Int(panel.midY)
        let inside = try #require(D3bHost.pixel(image, x: 150, y: row))
        #expect(inside.r > 200 && inside.g < 60 && inside.b < 60, "面板里（x = 150）应当是面板的红")
        var stripNote = "条列 n/a"
        if c.duo {
            let strip = try #require(D3bHost.pixel(image, x: 360, y: row))
            stripNote = "条列 x=360 rgb(\(strip.r), \(strip.g), \(strip.b))"
            // 白天页底 0xEDEBE4 = (237, 235, 228)（Tokens.swift 26）盖 0.82 的暗幕（Tokens.swift 54）⇒ 第一趟实测 (53, 52, 53)；不是面板红 (255, 0, 0)
            #expect(strip.r < 90 && strip.g < 90 && strip.b < 90, "条那一列应当是暗幕压暗的颜色，不是面板红也不是页底色")
        }
        Self.record("\(c.testDescription) · window \(Int(size.width))×\(Int(size.height)) · panel x=\(panel.minX) w=\(panel.width) maxX=\(panel.maxX) h=\(panel.height) · "
                    + "row y=\(row) · 面板里 x=150 rgb(\(inside.r), \(inside.g), \(inside.b)) · " + stripNote,
                    key: c.testDescription, file: Self.sheetFactsFile)
    }
}
