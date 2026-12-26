import XCTest
import SwiftUI
import SwiftData
import UIKit
@testable import finance

/// iPhone Duo **内屏代理**实截（2026-10-31，Duo 适配批）。
/// ⛔ 只临时拷进隔离源码树的 financeTests/ 跑（`duo-capture.sh` 的 proxy 步骤），拍完即删，不进 target。
///
/// 为什么是代理：本机 Xcode 27.2 / iOS 27.2 Duo runtime 没有公开的折叠控件，模拟器只给合上（外屏）那一档。
/// 协调者裁定（2026-10-31）：内屏用「App 进程里一扇**正好** 669×951 / 951×669 的 `UIWindow`，宿主真的根视图 +
/// 真的种子账本，`traitOverrides` 把横竖尺寸类都钉成 `.regular`，`drawHierarchy(afterScreenUpdates:)` 截图」代替。
/// ⚠️ 每张图都必须带这句标签：**proxy: regular/regular window, no vertical bars / no reserved regions**
/// —— 它看得出可读宽度、卡片 / 柱图有没有被拉得离谱、居中 sheet 像不像样；它**看不出**系统竖栏、遮挡区、
/// 铰链分隔区、真实的 sheet 定宽（那些只有真机或带姿态控件的 Xcode 才验得了，清单在 `real-pose-checklist.md`）。
///
/// 账本：读本机 App 组里那本（UI 量具先播过 `perf1000` + `rmModules`）。语言 / 模块开关写进本 App 的
/// `UserDefaults.standard`、收尾还原；外观 / 字号走 `traitOverrides`，不改设备。
@MainActor
final class DuoProxySnapshotTests: XCTestCase {

    private static let label = "proxy: regular/regular window, no vertical bars / no reserved regions"
    private static let portrait = CGSize(width: 669, height: 951)
    private static let landscape = CGSize(width: 951, height: 669)

    private var env: [String: String] { ProcessInfo.processInfo.environment }
    private var lang: String { env["DUO_LANG"] ?? "en" }
    private var dark: Bool { env["DUO_APPEARANCE"] == "dark" }
    private var ax5: Bool { env["DUO_AX5"] == "1" }

    private let moduleKeys = ["module.savingsGoal", "module.storedValue", "module.iouLedger",
                              "module.expenseClaims", "module.relationsLedger"]
    private var saved: [String: Any?] = [:]

    override func setUp() async throws {
        let defaults = UserDefaults.standard
        for key in ["appLanguage"] + moduleKeys { saved[key] = defaults.object(forKey: key) }
        defaults.set(lang, forKey: "appLanguage")
        for key in moduleKeys { defaults.set(true, forKey: key) }
    }

    override func tearDown() async throws {
        let defaults = UserDefaults.standard
        for (key, value) in saved {
            if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
        }
    }

    // MARK: - 宿主与截图

    private var container: ModelContainer { SharedModelContainer.shared.container }

    /// 页面本体外面包一层与 `ContentView.mainTabs` 相同的环境（闸门 + 排版语言），sheet 内容各自再注一次。
    private func wrapped<V: View>(_ view: V) -> some View {
        view
            .modifier(AppLanguageEnvironment(language: lang))
            .environment(SheetGate())
            .modelContainer(container)
    }

    /// tab 根（及其导航栈里推出来的页）：与 `ContentView.mainTabs` 一样在外面挂 `.readableColumn()`。
    /// ⚠️ 量「改前」那一档时，脚本把隔离副本里这一处的 `.readableColumn()` 删掉（改前的源码里没有这支修饰符）。
    private func tabRoot<V: View>(_ view: V) -> some View {
        wrapped(view.readableColumn())
    }

    private func snapshot<V: View>(_ name: String, size: CGSize, settle: Double = 3, _ view: V) async throws {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            XCTFail("no window scene"); return
        }
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        window.windowLevel = .alert + 1
        let host = UIHostingController(rootView: AnyView(view))
        window.traitOverrides.horizontalSizeClass = .regular
        window.traitOverrides.verticalSizeClass = .regular
        host.traitOverrides.horizontalSizeClass = .regular
        host.traitOverrides.verticalSizeClass = .regular
        if ax5 {
            window.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
            host.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        }
        window.overrideUserInterfaceStyle = dark ? .dark : .light
        window.rootViewController = host
        window.isHidden = false
        try await Task.sleep(for: .seconds(settle))

        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(bounds: window.bounds, format: format)
        var method = "drawHierarchy"
        var image = renderer.image { _ in _ = window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
        if Self.isBlankOnRight(image) {
            // 窗口比外屏宽：屏外那一截 drawHierarchy 可能是空的 ⇒ 退回客户端渲染（模糊 / 玻璃会失真，如实标注）。
            method = "layer.render (drawHierarchy blank beyond the 466pt screen)"
            image = renderer.image { ctx in window.layer.render(in: ctx.cgContext) }
        }
        let tag = "\(Int(size.width))x\(Int(size.height))"
        let shot = XCTAttachment(image: image)
        shot.name = "proxy-\(tag)-\(name)"
        shot.lifetime = .keepAlways
        add(shot)
        let note = XCTAttachment(string: "\(Self.label)\nsize: \(tag) pt @3x\nmethod: \(method)\nlang: \(lang) dark: \(dark) ax5: \(ax5)\n"
                                 + "window traits: \(window.traitCollection.horizontalSizeClass.rawValue)/\(window.traitCollection.verticalSizeClass.rawValue)")
        note.name = "proxy-\(tag)-\(name)-note"
        note.lifetime = .keepAlways
        add(note)
        window.isHidden = true
        window.rootViewController = nil
    }

    /// 右边四分之一整块是同一个暗色像素 ⇒ 认为屏外那截没画出来。
    private static func isBlankOnRight(_ image: UIImage) -> Bool {
        guard let cg = image.cgImage, cg.width > 8 else { return false }
        let x = cg.width * 7 / 8
        guard let data = cg.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else { return false }
        let bpr = cg.bytesPerRow, bpp = cg.bitsPerPixel / 8
        var first: [UInt8]? = nil
        for y in stride(from: cg.height / 8, to: cg.height * 7 / 8, by: max(1, cg.height / 40)) {
            let p = bytes + y * bpr + x * bpp
            let px = [p[0], p[1], p[2]]
            if first == nil { first = px } else if px != first! { return false }
        }
        guard let px = first else { return false }
        return px.allSatisfy { $0 < 8 }
    }

    private func both<V: View>(_ name: String, settle: Double = 3, _ make: () -> V) async throws {
        try await snapshot(name, size: Self.portrait, settle: settle, make())
        try await snapshot(name, size: Self.landscape, settle: settle, make())
    }

    private func firstTransaction() throws -> finance.Transaction? {
        var fetch = FetchDescriptor<finance.Transaction>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        fetch.fetchLimit = 1
        return try container.mainContext.fetch(fetch).first
    }

    // MARK: - 量具：系统可读宽度（核 `DS.Layout.readableWidth` 那个数的出处）

    /// 在同样的 regular/regular 代理窗口里读 UIKit `readableContentGuide` 的宽度（默认字号与 AX5 各一次），
    /// 连同窗口的横向安全区一起写进附注 —— `DS.Layout.readableWidth` 的注释引用的就是这里量到的数。
    func test00_ReadableGuideWidth() async throws {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            XCTFail("no window scene"); return
        }
        var lines: [String] = [Self.label]
        for size in [Self.landscape, Self.portrait] {
            for category in [UIContentSizeCategory.large, .accessibilityExtraExtraExtraLarge] {
                let window = UIWindow(windowScene: scene)
                window.frame = CGRect(origin: .zero, size: size)
                window.traitOverrides.horizontalSizeClass = .regular
                window.traitOverrides.verticalSizeClass = .regular
                window.traitOverrides.preferredContentSizeCategory = category
                let controller = UIViewController()
                window.rootViewController = controller
                window.isHidden = false
                controller.view.setNeedsLayout()
                controller.view.layoutIfNeeded()
                try await Task.sleep(for: .milliseconds(300))
                let guide = controller.view.readableContentGuide.layoutFrame
                let insets = controller.view.safeAreaInsets
                lines.append("window \(Int(size.width))x\(Int(size.height)) \(category.rawValue): readable width \(guide.width) (x \(guide.minX)) · safe area L \(insets.left) R \(insets.right)")
                window.isHidden = true
                window.rootViewController = nil
            }
        }
        let note = XCTAttachment(string: lines.joined(separator: "\n"))
        note.name = "proxy-readable-guide-note"
        note.lifetime = .keepAlways
        add(note)
    }

    // MARK: - 量具：可读列到底收进去多少（诊断用；frame 与安全区记进附注）

    /// 三种宿主各挂一次 `.readableColumn()`：纯 SwiftUI 的 `ScrollView`、`NavigationStack + List`、
    /// `NavigationStack + ScrollView`。里面放一条撑满宽的探针，记它的全局 frame 与它看到的安全区。
    func test09_ReadableColumnProbe() async throws {
        DuoGeometryProbe.records.removeAll()
        let probe = { (key: String) in
            Color.red.frame(height: 30).frame(maxWidth: .infinity).modifier(DuoGeometryProbe(key: key))
        }
        try await snapshot("probe-scroll", size: Self.landscape,
                           ScrollView { probe("scroll-content") }.modifier(DuoGeometryProbe(key: "scroll-root")).readableColumn())
        try await snapshot("probe-nav-list", size: Self.landscape,
                           NavigationStack { List { probe("list-row") } }.modifier(DuoGeometryProbe(key: "nav-list-root")).readableColumn())
        try await snapshot("probe-nav-scroll", size: Self.landscape,
                           NavigationStack { ScrollView { probe("nav-scroll-content") } }.modifier(DuoGeometryProbe(key: "nav-scroll-root")).readableColumn())
        let lines = DuoGeometryProbe.records.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }
        let note = XCTAttachment(string: ([Self.label] + lines).joined(separator: "\n"))
        note.name = "proxy-readable-column-probe-note"
        note.lifetime = .keepAlways
        add(note)
    }

    // MARK: - 页面

    func test01_MainTabs() async throws {
        try await both("tabs-ledger", settle: 4) { ContentView().modelContainer(container) }
    }

    func test02_Analysis() async throws {
        try await both("analysis", settle: 4) { tabRoot(AnalysisView()) }
    }

    func test03_Settings() async throws {
        try await both("settings") { tabRoot(SettingsView()) }
    }

    func test04_Wallet() async throws {
        try await both("wallet") { tabRoot(WalletView()) }
    }

    func test05_Assistant() async throws {
        try await both("assistant") { tabRoot(NavigationStack { SmartSettingsView() }) }
    }

    func test06_Library() async throws {
        try await both("library") { tabRoot(NavigationStack { ModuleLibraryView() }) }
    }

    func test07_Calendar() async throws {
        try await both("calendar") { tabRoot(NavigationStack { CalendarView(initialMonth: Date()) }) }
    }

    func test08_Detail() async throws {
        guard let item = try firstTransaction() else { XCTFail("ledger is empty — run the UI seeds first"); return }
        try await both("detail") { tabRoot(NavigationStack { TransactionDetailView(item: item) }) }
    }

    // MARK: - 居中 sheet（regular 宽下系统按表单 sheet 居中呈现）

    func test10_AddFormSheet() async throws {
        try await both("sheet-add-form", settle: 4) {
            wrapped(Color.clear.sheet(isPresented: .constant(true)) { self.wrapped(AddTransactionFormView()) })
        }
    }

    func test11_ReviewSheet() async throws {
        let start = TransactionManager.monthRange(of: Date()).start
        try await both("sheet-review", settle: 4) {
            wrapped(Color.clear.sheet(isPresented: .constant(true)) {
                self.wrapped(ReviewView(route: ReviewRoute(kind: .month(start: start))))
            })
        }
    }
}

/// 诊断探针：把视图的全局 frame、尺寸与它看到的安全区记进一个静态表（只给 `test09` 用）。
@MainActor
struct DuoGeometryProbe: ViewModifier {
    static var records: [String: String] = [:]
    let key: String

    func body(content: Content) -> some View {
        content.onGeometryChange(for: String.self) { proxy in
            let f = proxy.frame(in: .global), i = proxy.safeAreaInsets
            return "frame x \(f.minX) w \(f.width) · size \(proxy.size.width) · safe L \(i.leading) R \(i.trailing)"
        } action: { value in
            DuoGeometryProbe.records[key] = value
        }
    }
}
