//
//  D6OnbTests.swift
//  financeTests · iPhone Duo 适配 D6（新手引导）· 撑满两格（`\.stPane.kind == .span`）时四步照稿图 175–178 排
//
//  这一批的机器不能构建 / 不能跑测试（写手没编译过这份文件，领班之后统一构建、修编译）。能在 iPhone 17 Pro 上证的几样：
//   ① 规则（纯值）：撑满时不开 54 的 `.coach` 覆盖层、开着的收掉但只收 `.coach` 这一种；一格 / 手机照旧；`spanned` 进了 `CoachState` 的相等比较（`onChange` 才看得见开合）。
//   ② 左半说明条点了 = 下一步：说明条的动作就是 `OnboardingProgress.next`（和手机点气泡同一个），这里钉它在第 2、3 步各走一步；Duo 专用三句话中英都在、加粗词真在句子里。
//   ③ 度量：`OnboardingSpanBottom` 的两档（钉底大钮 / 壳摆的掌柜条）读 `stPane`。
//   ④ 骨架 `OnboardingSpanColumns` 的框（探针色块挂 867 × 669，折痕 (455.5, 0, 40, 669)）：左半 20…折痕左缘、右半折痕右缘…页右 − 12、大钮钉在右半底上 24。
//   ⑤ 四个页在三种度量下的竖向滚动区：`.span` 两个（左半、右半，框对）、`.main`（一格）一个、手机（不设 `\.stPane`）一个 ⇒ 证分支选对。
//   ⑥ `OnboardingFlow` 在 `.span` 不开 `.coach` 覆盖层、在 `.main` 照旧开、已开着的 `.coach` 收掉、日结单覆盖层不被收。
//   ⑦（选择题 123）第 2 步的两个气泡在一格带条（外屏 / 分屏：`kind == .main` 且 `rail != nil`）改成页面里的内容：规则（不开 `.coach`、开着的只收 `.coach`、
//     竖着撑满整块屏 `rail == nil` 和手机照旧开）、哪几种度量算「一格带条」、两个气泡的清单（编号 / 尖角方向 / 字照手机那两句）、
//     真页面在外屏度量下比去掉条的同一份度量多出两个气泡的高、`OnboardingFlow` 在一格带条时不开 `.coach`。点了 = 下一步靠 ② 钉住的 `OnboardingProgress.next`。
//   ⑧（选择题 122）第 1 步页面自己的弹层宿主在撑满两格时只占折痕右缘到页面右边：纯值规则（宿主左缘、左半暗幕露不露）、
//     `OnboardingSpanSheetLayout` 的框（探针色块）、`OnboardingSpanSheetLayer` 真窗口里面板的框和取色（左半暗幕、条那一列、不开时不露；一格 / 手机宿主占整块）。
//
//  数的出处：
//   · 951 × 669 内屏横着；条宽 84；折痕 (455.5, 0, 40, 669)：契约 §11 / D4-NOTES ⑧ 实测；页面区域 951 − 84 = 867（`STDuoPageChrome` 在右边让出条宽）。
//   · 左半左边距 20、右半右边距 12（`pageTrailing`）、大钮离底 24（`dockBottom`）：kit.css 1324 / 1170 / 1180（`OnboardingSpanMetrics` 与 `STPaneMetrics.Duo` 的注释里有行号）。
//   · 大钮高 54：`OnboardingSpanMetrics.dockButtonHeight`（同 `OnboardingObPage` 的 30 + 54 + 16）。
//   · 第 2、3 步 `footHeight` 92：`STPaneMetrics.Duo.footHeight`（kit.css 1177）。
//  ⚠️ 窗口只能是 iPhone 17 Pro 的 402 × 874：内容框（867 × 669）超出窗口的部分照样排版、量全局坐标（同 `DuoShellHostTests`）。
//  ⚠️ 没测的：左半说明条 / 一格带条的页面气泡在 UIKit 上的点按（读屏按钮的触发）、第 1 步页面里弹层真的被打开（私有状态；弹层宿主那一层的框和取色用 `OnboardingSpanSheetLayer` 的探针测，
//     宿主在条旁只让一次靠读代码核）、`CoachOverlay` 在一格带条时不画（一行条件，靠读代码核）、点左半暗幕真的收弹层（点按打不出来）。
//  外屏窗口 466 × 678、条宽 84：领班给的外屏度量（`STPaneMetrics.duo(kind: .main, rail: 条在右)`）；窗口仍是 402 宽，框超出照样排版。
//

import Testing
import Foundation
import SwiftUI
import SwiftData
import UIKit
@testable import finance

// MARK: - 度量与小工具

private enum D6 {
    /// 内屏横着时页面区域（951 − 条 84）× 高。
    static let region = CGSize(width: 867, height: 669)
    /// 折痕在页面坐标里的框（D4-NOTES ⑧ 实测）。
    static let crease = CGRect(x: 455.5, y: 0, width: 40, height: 669)

    static func rail(toolsTop: CGFloat = 138) -> STRailSpec {
        STRailSpec(edge: .trailing, width: 84, toolsTop: toolsTop)
    }

    /// 撑满两格那一页读到的度量（壳：`kind == .span`、`crease` 给、`compactHeight` 真、条在右）。
    static func span(footHeight: CGFloat? = nil) -> STPaneMetrics {
        var m = STPaneMetrics.duo(kind: .span, topBar: 0, rail: rail(), compactHeight: true, crease: crease)
        if let footHeight { m.footHeight = footHeight }
        return m
    }

    /// Duo 一格带条（外屏 / 分屏）读到的度量：`kind == .main`，条在右，没有折痕。
    static func main() -> STPaneMetrics {
        STPaneMetrics.duo(kind: .main, topBar: 0, rail: rail(), compactHeight: true)
    }

    /// Duo 竖着拿时引导撑满整块屏读到的度量：`kind == .main`、没有条（`rail == nil`），排得像手机（契约 §6.5 末、选择题 Q3 = A）。
    static func mainPlain() -> STPaneMetrics {
        STPaneMetrics.duo(kind: .main, topBar: 0, rail: nil, compactHeight: true)
    }

    /// 外屏（合上）的窗口：466 × 678、条宽 84（任务单给的）。
    static let outer = CGSize(width: 466, height: 678)

    static func close(_ a: CGRect, _ b: CGRect, tolerance: CGFloat = 0.5) -> Bool {
        abs(a.minX - b.minX) <= tolerance && abs(a.minY - b.minY) <= tolerance
            && abs(a.width - b.width) <= tolerance && abs(a.height - b.height) <= tolerance
    }
}

@MainActor @Observable
private final class D6Record {
    var frames: [String: CGRect] = [:]
}

/// 把一棵视图挂进真 `UIWindow`（窗口 = 场景大小），内容框 `content` 左上角对齐、超出窗口的部分照样排版（同 `DuoShellHostTests`）。
@MainActor
private func d6Mount<V: View>(_ root: V, content: CGSize) throws -> UIWindow {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let scene = try #require(scenes.first)
    let size = scene.screen.bounds.size
    let window = UIWindow(windowScene: scene)
    window.frame = CGRect(origin: .zero, size: size)
    window.overrideUserInterfaceStyle = .dark
    let hosted = root
        .frame(width: content.width, height: content.height)
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .ignoresSafeArea()
    let vc = UIHostingController(rootView: hosted)
    vc.view.backgroundColor = .clear
    window.rootViewController = vc
    window.isHidden = false
    window.layoutIfNeeded()
    return window
}

@MainActor
private func d6Unmount(_ window: UIWindow) {
    window.isHidden = true
    window.rootViewController = nil
}

/// 窗口里高度 ≥ 600 的 `UIScrollView` 的框（窗口坐标），按左缘排。页面那几个竖向滚动区高 669；街的横向滚动区只有几百高以下，不算。
@MainActor
private func d6TallScrollers(in window: UIWindow) -> [CGRect] {
    var out: [CGRect] = []
    func walk(_ v: UIView) {
        if let s = v as? UIScrollView, s.bounds.height >= 600 {
            out.append(s.convert(s.bounds, to: nil))
        }
        for sub in v.subviews { walk(sub) }
    }
    walk(window)
    return out.sorted { $0.minX < $1.minX }
}

/// 窗口里第一个高度 ≥ 600 的 `UIScrollView`（页面的整页竖向滚动区；街的横向滚动区没这么高）。
@MainActor
private func d6TallScrollView(in window: UIWindow) -> UIScrollView? {
    var found: UIScrollView?
    func walk(_ v: UIView) {
        if found == nil, let s = v as? UIScrollView, s.bounds.height >= 600 { found = s }
        for sub in v.subviews { walk(sub) }
    }
    walk(window)
    return found
}

private typealias D6Pixel = (r: Int, g: Int, b: Int, a: Int)

/// 白底上的暗幕色：发暗、不偏红（同 `D3bSheetTests` 的判法）。
private func d6IsScrim(_ p: D6Pixel?) -> Bool {
    guard let p else { return false }
    return p.r < 120 && p.g < 120 && p.b < 120 && abs(p.r - p.b) < 20
}

private func d6IsRed(_ p: D6Pixel?) -> Bool {
    guard let p else { return false }
    return p.r > 200 && p.g < 110 && p.b < 110
}

private func d6IsWhite(_ p: D6Pixel?) -> Bool {
    guard let p else { return false }
    return p.r > 240 && p.g > 240 && p.b > 240
}

// MARK: - 骨架探针

private struct D6ColumnsProbe: View {
    let record: D6Record
    let crease: CGRect?
    var withDock = true
    var dockHalf: OnboardingSpanDockHalf = .right

    var body: some View {
        OnboardingSpanColumns(leading: OnboardingSpanMetrics.leftInset, trailing: 12, crease: crease, dockBottom: 24, dockHalf: dockHalf) {
            Color.red
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { record.frames["left"] = $0 }
            Color.green
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { record.frames["right"] = $0 }
            if withDock {
                Color.blue
                    .frame(height: OnboardingSpanMetrics.dockButtonHeight)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { record.frames["dock"] = $0 }
            }
        }
    }
}

/// `OnboardingSpanSheetLayout` 的两个子视图（红 = 左半暗幕、绿 = 宿主）。
private struct D6SheetLayoutProbe: View {
    let record: D6Record
    let split: CGFloat?

    var body: some View {
        OnboardingSpanSheetLayout(split: split) {
            Color.red
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { record.frames["dim"] = $0 }
            Color.green
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { record.frames["host"] = $0 }
        }
    }
}

/// 白底 + `OnboardingSpanSheetLayer`（`presented` 决定开不开）+ 一块纯红面板（高 100，量全局框）。
private struct D6SheetLayerProbe: View {
    let record: D6Record
    let presented: Bool

    var body: some View {
        ZStack {
            Color.white
            OnboardingSpanSheetLayer(isPresented: .constant(presented)) {
                Color.red
                    .frame(height: 100)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { record.frames["panel"] = $0 }
            }
        }
    }
}

// MARK: - 页面探针（带真环境）

@MainActor
private struct D6PageEnv: View {
    let step: OnboardingStep
    let router: AppRouter
    let container: ModelContainer
    let metrics: STPaneMetrics?

    var body: some View {
        let base = OnboardingFlow(step: step)
            .environment(router)
            .environment(KeeperBridge())
            .environment(SubscriptionCenter.shared)
            .modelContainer(container)
            .environment(\.colorScheme, .dark)
        if let metrics {
            base.environment(\.stPane, metrics)
        } else {
            base
        }
    }
}

// MARK: - 测试

@Suite(.v7Serial)
@MainActor
struct D6OnbTests {

    // MARK: ① 规则：撑满时不开 `.coach` 覆盖层

    @Test func spannedNeverOpensCoach() {
        typealias S = OnboardingRules.CoachState
        // 对照：不撑满时和原来一样 —— 第 2 步 / 街区 / 根页 / 没弹层 = 摆
        #expect(OnboardingRules.coachAction(S(step: .say)) == .show(.say))
        // 撑满：没开着就不开
        #expect(OnboardingRules.coachAction(S(step: .say, spanned: true)) == .none)
        #expect(OnboardingRules.coachAction(S(step: .close, spanned: true)) == .none)
        #expect(OnboardingRules.coachAction(S(step: .start, spanned: true)) == .none)
    }

    @Test func spannedClosesOnlyTheCoachOverlay() {
        typealias S = OnboardingRules.CoachState
        // 已经开着的 `.coach`（先在一格里开了、再开成大屏）一律收掉，不论是哪一步的
        #expect(OnboardingRules.coachAction(S(step: .say, overlay: .coach(.say), spanned: true)) == .hide)
        #expect(OnboardingRules.coachAction(S(step: .say, overlay: .coach(.close), spanned: true)) == .hide)
        #expect(OnboardingRules.coachAction(S(step: .close, overlay: .coach(.say), spanned: true)) == .hide)
        // 别的覆盖层不动：日结单 04 / 出票 08 / 订上了
        let slip = STOverlay.dayClosed(dayKey: "2026-11-01")
        #expect(OnboardingRules.coachAction(S(step: .close, overlay: slip, spanned: true)) == .none)
        #expect(OnboardingRules.coachAction(S(step: .say, overlay: slip, spanned: true)) == .none)
        #expect(OnboardingRules.coachAction(S(step: .say, overlay: .printed(receiptID: UUID()), spanned: true)) == .none)
        #expect(OnboardingRules.coachAction(S(step: .say, overlay: .subscribed, spanned: true)) == .none)
    }

    @Test func spannedIsPartOfTheStateComparison() {
        typealias S = OnboardingRules.CoachState
        // `OnboardingFlow` 用 `onChange(of: coachState)` 看开合：撑满与否要进相等比较，否则开合那一拍不会重新对一遍
        #expect(S(step: .say, spanned: true) != S(step: .say))
        #expect(S(step: .say, spanned: false) == S(step: .say))
        // 路由那一支的读法不带格：默认 false（手机和一格）
        let router = AppRouter(onboarding: .say)
        #expect(S(router: router).spanned == false)
        #expect(S(router: router) == S(step: .say))
    }

    // MARK: ② 左半说明条点了 = 下一步

    @Test func bubbleActionIsTheOnboardingNext() throws {
        // 说明条的动作调的就是 `OnboardingProgress.next(router:context:)`（和手机点气泡同一个）：第 2 步 → 第 3 步 → 第 4 步
        let w = try OnboardingWorld()
        defer { w.tearDown() }
        let router = AppRouter(onboarding: .say)
        OnboardingProgress.next(router: router, context: w.ctx)
        #expect(router.onboarding == .close)
        OnboardingProgress.next(router: router, context: w.ctx)
        #expect(router.onboarding == .power)
    }

    @Test func spanCopyHasTheRightWordsInBothLanguages() {
        for lang in ["zh-Hans", "en"] {
            let shop = OnboardingCopy.sayBubbleShopSpan(lang: lang)
            let keeper = OnboardingCopy.sayBubbleKeeperSpan(lang: lang)
            #expect(!shop.text.isEmpty)
            #expect(!keeper.text.isEmpty)
            #expect(!OnboardingCopy.sayNoteSpan(lang: lang).isEmpty)
            // 加粗的词真在句子里（`STRich.runs` 顺着找，找不到就整句不加粗）
            for word in shop.bold { #expect(shop.text.contains(word)) }
            for word in keeper.bold { #expect(keeper.text.contains(word)) }
        }
        // 稿图 176：话里写「在右边」
        let zhShop = OnboardingCopy.sayBubbleShopSpan(lang: "zh-Hans").text
        let zhKeeper = OnboardingCopy.sayBubbleKeeperSpan(lang: "zh-Hans").text
        #expect(zhShop.contains("在右边"))
        #expect(zhKeeper.contains("在右边底下"))
        #expect(zhKeeper.contains("咖啡 4.6"))          // 2026-12-16 起例句换普通词（文133–文144，RULINGS 第 225 条）
        // 英文一律直引号（UI-SPEC §12.1）
        let enKeeper = OnboardingCopy.sayBubbleKeeperSpan(lang: "en").text
        #expect(!enKeeper.contains("\u{201C}"))
        #expect(!enKeeper.contains("\u{201D}"))
        #expect(enKeeper.contains("\"Coffee 4.6\""))
    }

    // MARK: ③ 度量

    @Test func bottomInsetsReadThePane() {
        // 钉着大钮的页（175 / 178）：大钮离底 + 大钮高 + 离内容的空；Duo 的大钮离底 24（kit.css 1180）
        let spanPane = D6.span()
        #expect(OnboardingSpanBottom.dock.inset(spanPane) == spanPane.dockBottom + OnboardingSpanMetrics.dockButtonHeight + OnboardingSpanMetrics.dockClear)
        #expect(spanPane.dockBottom == 24)
        // 右半底下有壳摆的掌柜条的页（176 / 177）：读 `footHeight`（壳给第 2、3 步 92）
        let withBar = D6.span(footHeight: 92)
        #expect(OnboardingSpanBottom.foot.inset(withBar) == 92)
        #expect(OnboardingSpanBottom.foot.inset(D6.span(footHeight: 34)) == 34)
    }

    // MARK: ④ 骨架的框

    @Test func columnsFollowTheCrease() async throws {
        let record = D6Record()
        let window = try d6Mount(D6ColumnsProbe(record: record, crease: D6.crease), content: D6.region)
        defer { d6Unmount(window) }
        let ok = await D3bHost.waitUntil(2) { record.frames.count == 3 }
        #expect(ok)
        // 左半 = 20 … 折痕左缘 455.5；右半 = 折痕右缘 495.5 … 867 − 12；大钮 = 右半宽、离底 24
        let left = try #require(record.frames["left"])
        let right = try #require(record.frames["right"])
        let dock = try #require(record.frames["dock"])
        #expect(D6.close(left, CGRect(x: 20, y: 0, width: 435.5, height: 669)))
        #expect(D6.close(right, CGRect(x: 495.5, y: 0, width: 359.5, height: 669)))
        #expect(D6.close(dock, CGRect(x: 495.5, y: 669 - 24 - 54, width: 359.5, height: 54)))
    }

    /// 第 ⑤ 轮（177 / 226 的「下一步」）：大钮钉在左半 = 左半宽、离底 24（和右半的大钮同一条底线）；左右两半的框和钉在右半时一样。
    @Test func dockPinnedToTheLeftHalfSitsAtTheSameBottom() async throws {
        let record = D6Record()
        let window = try d6Mount(D6ColumnsProbe(record: record, crease: D6.crease, dockHalf: .left), content: D6.region)
        defer { d6Unmount(window) }
        let ok = await D3bHost.waitUntil(2) { record.frames.count == 3 }
        #expect(ok)
        let left = try #require(record.frames["left"])
        let right = try #require(record.frames["right"])
        let dock = try #require(record.frames["dock"])
        #expect(D6.close(left, CGRect(x: 20, y: 0, width: 435.5, height: 669)))
        #expect(D6.close(right, CGRect(x: 495.5, y: 0, width: 359.5, height: 669)))
        #expect(D6.close(dock, CGRect(x: 20, y: 669 - 24 - 54, width: 435.5, height: 54)))
    }

    @Test func columnsFallBackToTheMiddleWithoutACrease() async throws {
        let record = D6Record()
        let window = try d6Mount(D6ColumnsProbe(record: record, crease: nil, withDock: false), content: D6.region)
        defer { d6Unmount(window) }
        let ok = await D3bHost.waitUntil(2) { record.frames.count == 2 }
        #expect(ok)
        // 没读到折痕：用 40 宽的兜底放在页面正中（867 / 2 ± 20）
        let left = try #require(record.frames["left"])
        let right = try #require(record.frames["right"])
        #expect(D6.close(left, CGRect(x: 20, y: 0, width: 867 / 2 - 20 - 20, height: 669)))
        #expect(D6.close(right, CGRect(x: 867 / 2 + 20, y: 0, width: 867 - 12 - (867 / 2 + 20), height: 669)))
        #expect(record.frames["dock"] == nil)
    }

    // MARK: ⑤ 四个页在三种度量下的竖向滚动区

    @Test(arguments: OnboardingStep.allCases)
    func pagesPickTheirArrangementByPaneKind(step: OnboardingStep) async throws {
        let w = try OnboardingWorld()
        defer { w.tearDown() }

        // 撑满两格：左半、右半各一个竖向滚动区，框照折痕
        do {
            let router = AppRouter(onboarding: step)
            let window = try d6Mount(D6PageEnv(step: step, router: router, container: w.container, metrics: D6.span()),
                                     content: D6.region)
            defer { d6Unmount(window) }
            let ok = await D3bHost.waitUntil(2) { d6TallScrollers(in: window).count >= 2 }
            #expect(ok)
            let scrollers = d6TallScrollers(in: window)
            #expect(scrollers.count == 2)
            if scrollers.count == 2 {
                #expect(D6.close(scrollers[0], CGRect(x: 20, y: 0, width: 435.5, height: 669)))
                #expect(D6.close(scrollers[1], CGRect(x: 495.5, y: 0, width: 359.5, height: 669)))
            }
        }
        // Duo 一格（`kind == .main`）：照手机排，一个整页的滚动区，宽 = 页面区域
        do {
            let router = AppRouter(onboarding: step)
            let window = try d6Mount(D6PageEnv(step: step, router: router, container: w.container, metrics: D6.main()),
                                     content: D6.region)
            defer { d6Unmount(window) }
            let ok = await D3bHost.waitUntil(2) { !d6TallScrollers(in: window).isEmpty }
            #expect(ok)
            try? await Task.sleep(for: .milliseconds(200))
            let scrollers = d6TallScrollers(in: window)
            #expect(scrollers.count == 1)
            if let only = scrollers.first { #expect(abs(only.width - D6.region.width) < 0.5) }
        }
        // 手机（不设 `\.stPane`）：同上，一个整页的滚动区
        do {
            let router = AppRouter(onboarding: step)
            let window = try d6Mount(D6PageEnv(step: step, router: router, container: w.container, metrics: nil),
                                     content: D6.region)
            defer { d6Unmount(window) }
            let ok = await D3bHost.waitUntil(2) { !d6TallScrollers(in: window).isEmpty }
            #expect(ok)
            try? await Task.sleep(for: .milliseconds(200))
            #expect(d6TallScrollers(in: window).count == 1)
        }
    }

    // MARK: ⑥ `OnboardingFlow` 对 `.coach` 覆盖层

    @Test func flowDoesNotOpenCoachWhenSpanned() async throws {
        let w = try OnboardingWorld()
        defer { w.tearDown() }
        let router = AppRouter(onboarding: .say)
        let window = try d6Mount(D6PageEnv(step: .say, router: router, container: w.container, metrics: D6.span()),
                                 content: D6.region)
        defer { d6Unmount(window) }
        _ = await D3bHost.waitUntil(2) { !d6TallScrollers(in: window).isEmpty }
        try? await Task.sleep(for: .milliseconds(300))
        #expect(router.overlay == nil)
    }

    @Test func flowStillOpensCoachWhenPortraitFillsTheScreen() async throws {
        // 竖着拿时引导撑满整块屏：`kind == .main`、没有条 ⇒ 排得像手机，两个气泡还是覆盖层（选择题 123：只有一格带条才改）
        let w = try OnboardingWorld()
        defer { w.tearDown() }
        let router = AppRouter(onboarding: .say)
        let window = try d6Mount(D6PageEnv(step: .say, router: router, container: w.container, metrics: D6.mainPlain()),
                                 content: D6.region)
        defer { d6Unmount(window) }
        let shown = await D3bHost.waitUntil(2) { router.overlay == .coach(.say) }
        #expect(shown)
    }

    @Test func flowStillOpensCoachOnPhone() async throws {
        let w = try OnboardingWorld()
        defer { w.tearDown() }
        let router = AppRouter(onboarding: .say)
        let window = try d6Mount(D6PageEnv(step: .say, router: router, container: w.container, metrics: nil),
                                 content: D6.region)
        defer { d6Unmount(window) }
        let shown = await D3bHost.waitUntil(2) { router.overlay == .coach(.say) }
        #expect(shown)
    }

    @Test func flowClosesAnOpenCoachWhenSpanned() async throws {
        let w = try OnboardingWorld()
        defer { w.tearDown() }
        let router = AppRouter(onboarding: .say)
        router.show(.coach(.say))
        let window = try d6Mount(D6PageEnv(step: .say, router: router, container: w.container, metrics: D6.span()),
                                 content: D6.region)
        defer { d6Unmount(window) }
        let closed = await D3bHost.waitUntil(2) { router.overlay == nil }
        #expect(closed)
    }

    @Test func flowKeepsADayClosedOverlayWhenSpanned() async throws {
        let w = try OnboardingWorld()
        defer { w.tearDown() }
        let router = AppRouter(onboarding: .close)
        let slip = STOverlay.dayClosed(dayKey: "2026-11-01")
        router.show(slip)
        let window = try d6Mount(D6PageEnv(step: .close, router: router, container: w.container, metrics: D6.span()),
                                 content: D6.region)
        defer { d6Unmount(window) }
        _ = await D3bHost.waitUntil(2) { !d6TallScrollers(in: window).isEmpty }
        try? await Task.sleep(for: .milliseconds(300))
        #expect(router.overlay == slip)
    }
    // MARK: ⑦ 第 2 步的两个气泡在一格带条时在页面里

    @Test func flowBubblesNeverOpenCoach() {
        typealias S = OnboardingRules.CoachState
        // 一格带条：不开
        #expect(OnboardingRules.coachAction(S(step: .say, flowBubbles: true)) == .none)
        #expect(OnboardingRules.coachAction(S(step: .close, flowBubbles: true)) == .none)
        #expect(OnboardingRules.coachAction(S(step: .start, flowBubbles: true)) == .none)
        // 对照：不是一格带条（手机、竖着撑满整块屏）照旧开
        #expect(OnboardingRules.coachAction(S(step: .say, flowBubbles: false)) == .show(.say))
    }

    @Test func flowBubblesCloseOnlyTheCoachOverlay() {
        typealias S = OnboardingRules.CoachState
        // 先在别的格里开了、再变成一格带条（开合）：开着的 `.coach` 一律收掉
        #expect(OnboardingRules.coachAction(S(step: .say, overlay: .coach(.say), flowBubbles: true)) == .hide)
        #expect(OnboardingRules.coachAction(S(step: .close, overlay: .coach(.say), flowBubbles: true)) == .hide)
        // 别的覆盖层不动
        let slip = STOverlay.dayClosed(dayKey: "2026-11-01")
        #expect(OnboardingRules.coachAction(S(step: .close, overlay: slip, flowBubbles: true)) == .none)
        #expect(OnboardingRules.coachAction(S(step: .say, overlay: .printed(receiptID: UUID()), flowBubbles: true)) == .none)
        #expect(OnboardingRules.coachAction(S(step: .say, overlay: .subscribed, flowBubbles: true)) == .none)
    }

    @Test func flowBubblesIsPartOfTheStateComparison() {
        typealias S = OnboardingRules.CoachState
        // `OnboardingFlow` 用 `onChange(of: coachState)` 看开合（外屏 ↔ 大屏）：一格带条与否要进相等比较
        #expect(S(step: .say, flowBubbles: true) != S(step: .say))
        #expect(S(step: .say, flowBubbles: false) == S(step: .say))
        #expect(S(step: .say, spanned: true, flowBubbles: true) != S(step: .say, spanned: true))
        // 路由那一支的读法不带格：默认 false（手机和竖着撑满整块屏）
        let router = AppRouter(onboarding: .say)
        #expect(S(router: router).flowBubbles == false)
    }

    @Test func oneRailedPaneIsWhatPutsBubblesInTheFlow() {
        // 外屏：一格、条在右
        #expect(OnboardingRules.sayBubblesInFlow(D6.main()))
        // 分屏左：一格、条在左
        let leftRail = STRailSpec(edge: .leading, width: 84, toolsTop: 0)
        #expect(OnboardingRules.sayBubblesInFlow(STPaneMetrics.duo(kind: .main, topBar: 0, rail: leftRail, compactHeight: true)))
        // 竖着撑满整块屏（`.main`、没有条）、手机（默认值 / `.phone`）、撑满两格、掌柜格：不是
        #expect(!OnboardingRules.sayBubblesInFlow(D6.mainPlain()))
        #expect(!OnboardingRules.sayBubblesInFlow(STPaneMetrics.phone))
        #expect(!OnboardingRules.sayBubblesInFlow(STPaneMetrics()))
        #expect(!OnboardingRules.sayBubblesInFlow(D6.span()))
        #expect(!OnboardingRules.sayBubblesInFlow(STPaneMetrics.duo(kind: .keeper, topBar: 0, rail: nil, compactHeight: true)))
        // 手机族就算有人给了条（不会发生）也不算：`.phone` 优先
        var phoneWithRail = STPaneMetrics.phone
        phoneWithRail.rail = D6.rail()
        #expect(!OnboardingRules.sayBubblesInFlow(phoneWithRail))
    }

    /// 稿图 232（竖着拿，引导里在下格问了一句不是记账的话）：掌柜被请到下格后引导页缩回上格（还是 `.main`、没有条，和「竖着撑满整块屏」读到的是同一份度量），
    /// 浮动的覆盖层气泡会按整块屏的坐标叠到下格去，所以这时两个气泡也跟在街下面（② 不带尖角）。区别只在 `keeperPeek`。
    @Test func keeperPeekPutsThePortraitUpperPaneBubblesInTheFlow() {
        let upper = D6.mainPlain()
        // 没请掌柜：撑满整块屏，浮动的覆盖层气泡（照手机）
        #expect(!OnboardingRules.sayBubblesInFlow(upper))
        #expect(!OnboardingRules.sayBubblesInFlow(upper, keeperPeek: false))
        #expect(OnboardingSayFlowBubble.bubbles(for: upper).isEmpty)
        // 请到下格：两个气泡进流里
        #expect(OnboardingRules.sayBubblesInFlow(upper, keeperPeek: true))
        #expect(OnboardingSayFlowBubble.bubbles(for: upper, keeperPeek: true) == [.shop, .keeper])
        // 一格带条（条在，横着请来 / 外屏 / 分屏）：不管请没请都在流里，② 请来时才不带尖角
        #expect(OnboardingRules.sayBubblesInFlow(D6.main(), keeperPeek: false))
        #expect(OnboardingRules.sayBubblesInFlow(D6.main(), keeperPeek: true))
        // 手机、撑满两格：请不请都不是（手机的 `onboardingKeeperPeek` 恒 false；撑满两格时请来了就不撑满了）
        #expect(!OnboardingRules.sayBubblesInFlow(.phone, keeperPeek: true))
        #expect(!OnboardingRules.sayBubblesInFlow(STPaneMetrics(), keeperPeek: true))
        #expect(!OnboardingRules.sayBubblesInFlow(D6.span(), keeperPeek: true))
        #expect(OnboardingSayFlowBubble.bubbles(for: .phone, keeperPeek: true).isEmpty)
        #expect(OnboardingSayFlowBubble.bubbles(for: D6.span(), keeperPeek: true).isEmpty)
        // 路由那一支的状态比较：`flowBubbles` 变了（请来 / 点回街区）`OnboardingFlow` 的 `onChange(of: coachState)` 才会收 / 开覆盖层气泡
        typealias S = OnboardingRules.CoachState
        #expect(OnboardingRules.coachAction(S(step: .say, overlay: .coach(.say), flowBubbles: true)) == .hide)
        #expect(OnboardingRules.coachAction(S(step: .say, flowBubbles: false)) == .show(.say))
    }

    @Test func sayFlowBubbleListIsTheTwoPhoneOnes() {
        let list = OnboardingSayFlowBubble.bubbles(for: D6.main())
        #expect(list == [.shop, .keeper])
        #expect(list.map(\.number) == [1, 2])
        // ① 尖角朝上指街、② 尖角朝下指掌柜条
        #expect(list.map(\.direction) == [.up, .down])
        // 字照手机那两句（中英）
        for lang in ["zh-Hans", "en"] {
            let shop = OnboardingSayFlowBubble.shop.copy(lang: lang)
            let keeper = OnboardingSayFlowBubble.keeper.copy(lang: lang)
            #expect(shop.text == OnboardingCopy.sayBubbleShop(lang: lang).text)
            #expect(keeper.text == OnboardingCopy.sayBubbleKeeper(lang: lang).text)
            #expect(shop.bold == OnboardingCopy.sayBubbleShop(lang: lang).bold)
            #expect(keeper.bold == OnboardingCopy.sayBubbleKeeper(lang: lang).bold)
        }
        // 上外边距：① 离街底 22、② 离 ① 22（设计答复 §25「离上一块 22」；手机覆盖层那份的 34 另算、不动）；下外边距：只有最后一个（②）另留，免得朝下的尖角和影子滚到底被 foot 盖住
        #expect(OnboardingSayFlowBubble.shop.topMargin == OnboardingSpanMetrics.flowShopGap)
        let shopTop: CGFloat = OnboardingSayFlowBubble.shop.topMargin
        #expect(shopTop == 22, "① 离街底钉字面量 22（设计答复 §25）")
        #expect(OnboardingSpanMetrics.flowShopGap == 22)
        #expect(SayCoachPlan.shopGap == 34, "手机覆盖层气泡 ① 离街底的 34 不跟着动")
        #expect(OnboardingSayFlowBubble.keeper.topMargin == OnboardingSpanMetrics.flowBubbleTop)
        #expect(OnboardingSayFlowBubble.shop.bottomMargin == 0)
        #expect(OnboardingSayFlowBubble.keeper.bottomMargin == OnboardingSpanMetrics.flowKeeperClear)
        #expect(OnboardingSpanMetrics.flowKeeperClear > 0)
        // 别的格一个都没有
        #expect(OnboardingSayFlowBubble.bubbles(for: .phone).isEmpty)
        #expect(OnboardingSayFlowBubble.bubbles(for: D6.mainPlain()).isEmpty)
        #expect(OnboardingSayFlowBubble.bubbles(for: D6.span()).isEmpty)
    }

    @Test func sayPageHasTwoMoreBubblesInOnePaneWithRail() async throws {
        let w = try OnboardingWorld()
        defer { w.tearDown() }
        // 同一份度量只差「条在不在」：宽、边距、foot 都一样，多出来的高就是两个气泡（含它们的上外边距）
        let withRail = D6.main()
        var withoutRail = D6.main()
        withoutRail.rail = nil

        func contentHeight(_ metrics: STPaneMetrics) async throws -> CGFloat {
            let router = AppRouter(onboarding: .say)
            let window = try d6Mount(D6PageEnv(step: .say, router: router, container: w.container, metrics: metrics),
                                     content: D6.outer)
            defer { d6Unmount(window) }
            _ = await D3bHost.waitUntil(2) { d6TallScrollView(in: window) != nil }
            try? await Task.sleep(for: .milliseconds(500))            // 等 `onAppear` 里的 `reload()` 把街读出来
            return d6TallScrollView(in: window)?.contentSize.height ?? 0
        }

        let tall = try await contentHeight(withRail)
        let short = try await contentHeight(withoutRail)
        #expect(short > 0)
        // 两个气泡每个至少：上下内边距 13 + 13、一行字 13 × 行高 1.5（`STCoachBubble` 里的数）
        let atLeastTwoBubbles: CGFloat = 2 * (13 + 13 + 13 * 1.5)
        #expect(tall - short >= atLeastTwoBubbles)
    }

    @Test func flowDoesNotOpenCoachInOnePaneWithRail() async throws {
        let w = try OnboardingWorld()
        defer { w.tearDown() }
        let router = AppRouter(onboarding: .say)
        let window = try d6Mount(D6PageEnv(step: .say, router: router, container: w.container, metrics: D6.main()),
                                 content: D6.outer)
        defer { d6Unmount(window) }
        _ = await D3bHost.waitUntil(2) { d6TallScrollView(in: window) != nil }
        try? await Task.sleep(for: .milliseconds(300))
        #expect(router.overlay == nil)
    }

    @Test func flowClosesAnOpenCoachInOnePaneWithRail() async throws {
        let w = try OnboardingWorld()
        defer { w.tearDown() }
        let router = AppRouter(onboarding: .say)
        router.show(.coach(.say))
        let window = try d6Mount(D6PageEnv(step: .say, router: router, container: w.container, metrics: D6.main()),
                                 content: D6.outer)
        defer { d6Unmount(window) }
        let closed = await D3bHost.waitUntil(2) { router.overlay == nil }
        #expect(closed)
    }

    // MARK: ⑧ 第 1 步页面自己的弹层宿主在撑满两格时只占折痕右边

    @Test func sheetSpanRules() {
        let creaseRight: CGFloat = D6.crease.maxX
        // 撑满两格：宿主左缘 = 折痕右缘；开着才露左半暗幕
        #expect(OnboardingSheetSpan.hostLeading(D6.span()) == creaseRight)
        #expect(OnboardingSheetSpan.leftDimShown(pane: D6.span(), presented: true))
        #expect(!OnboardingSheetSpan.leftDimShown(pane: D6.span(), presented: false))
        // 一格带条 / 竖着撑满整块屏 / 手机：不分，没有左半暗幕
        for pane in [D6.main(), D6.mainPlain(), STPaneMetrics.phone] {
            #expect(OnboardingSheetSpan.hostLeading(pane) == nil)
            #expect(!OnboardingSheetSpan.leftDimShown(pane: pane, presented: true))
            #expect(!OnboardingSheetSpan.leftDimShown(pane: pane, presented: false))
        }
        // 撑满但没读到折痕（壳一定会给，这是兜底）：不分
        var noCrease = D6.span()
        noCrease.crease = nil
        #expect(OnboardingSheetSpan.hostLeading(noCrease) == nil)
        #expect(!OnboardingSheetSpan.leftDimShown(pane: noCrease, presented: true))
    }

    @Test func sheetLayoutFollowsTheSplit() async throws {
        let record = D6Record()
        // 内屏横着的整块：页面区域 867 + 条 84 = 951；折痕右缘 495.5
        let whole = CGSize(width: 951, height: 669)
        let split: CGFloat = D6.crease.maxX
        let window = try d6Mount(D6SheetLayoutProbe(record: record, split: split), content: whole)
        defer { d6Unmount(window) }
        let ok = await D3bHost.waitUntil(2) { record.frames.count == 2 }
        #expect(ok)
        let dim = try #require(record.frames["dim"])
        let host = try #require(record.frames["host"])
        #expect(D6.close(dim, CGRect(x: 0, y: 0, width: 495.5, height: 669)))
        #expect(D6.close(host, CGRect(x: 495.5, y: 0, width: 951 - 495.5, height: 669)))
    }

    @Test func sheetLayoutWithoutSplitGivesTheHostEverything() async throws {
        let record = D6Record()
        let whole = CGSize(width: 951, height: 669)
        let window = try d6Mount(D6SheetLayoutProbe(record: record, split: nil), content: whole)
        defer { d6Unmount(window) }
        let ok = await D3bHost.waitUntil(2) { record.frames["host"] != nil }
        #expect(ok)
        let host = try #require(record.frames["host"])
        // 左半暗幕 0 宽（零大小的视图 SwiftUI 不一定报几何，没报就当 0）
        let dimWidth = record.frames["dim"]?.width ?? 0
        #expect(dimWidth == 0)
        #expect(D6.close(host, CGRect(x: 0, y: 0, width: 951, height: 669)))
    }

    /// 在 402 × 600 的窗口里挂 `OnboardingSpanSheetLayer`（白底垫着）、取面板的框和几个点的颜色。
    private func measureSheetLayer(pane: STPaneMetrics?, presented: Bool, sample: [(Int, Int)])
        async throws -> (panel: CGRect?, pixels: [D6Pixel?]) {
        let record = D6Record()
        let size = CGSize(width: 402, height: 600)
        let window: UIWindow
        if let pane {
            window = try D3bHost.mount(D6SheetLayerProbe(record: record, presented: presented).environment(\.stPane, pane), size: size)
        } else {
            window = try D3bHost.mount(D6SheetLayerProbe(record: record, presented: presented), size: size)
        }
        defer { D3bHost.unmount(window) }
        if presented {
            let got = await D3bHost.waitUntil { record.frames["panel"] != nil }
            #expect(got, "没量到面板的框")
        }
        try await Task.sleep(for: .milliseconds(400))                // 等第一帧画上去
        guard let image = D3bHost.snapshot(window) else {
            Issue.record("取窗口画面失败")
            return (record.frames["panel"], sample.map { _ in nil })
        }
        return (record.frames["panel"], sample.map { D3bHost.pixel(image, x: $0.0, y: $0.1) })
    }

    /// 402 宽的窗口里的撑满两格度量：条宽 84、折痕 (160, 0, 40, 600) ⇒ 折痕右缘 200（测试自己的数，不是实测）。
    private func spanPane402() -> STPaneMetrics {
        STPaneMetrics.duo(kind: .span, topBar: 0, rail: D6.rail(), compactHeight: true,
                          crease: CGRect(x: 160, y: 0, width: 40, height: 600))
    }

    @Test func spanSheetOpenStartsAtTheCreaseAndDimsTheLeftHalf() async throws {
        // 取色点：左半面板那么高的地方 (100, 560)、左半上面 (100, 100)、右半面板里 (250, 560)、右半面板上面 (300, 100)、条那一列 (360, 560)
        let r = try await measureSheetLayer(pane: spanPane402(), presented: true,
                                            sample: [(100, 560), (100, 100), (250, 560), (300, 100), (360, 560)])
        let panel = try #require(r.panel)
        let cellRight: CGFloat = 402 - 84                     // 面板右缘停在条的内边（`STSheetHost` 让条宽那一句）
        let creaseRight: CGFloat = 200
        #expect(panel.minX == creaseRight, "面板左缘该从折痕右缘起")
        #expect(panel.maxX == cellRight)
        #expect(panel.maxY == 600)
        #expect(d6IsScrim(r.pixels[0]), "左半（面板那么高的地方）该是暗幕色：不被面板盖、也不露页面")
        #expect(d6IsScrim(r.pixels[1]), "左半上面该是暗幕色")
        #expect(d6IsRed(r.pixels[2]), "右半面板里该是面板的红")
        #expect(d6IsScrim(r.pixels[3]), "右半面板上面该是暗幕色")
        #expect(d6IsScrim(r.pixels[4]), "条那一列照旧被压暗")
    }

    @Test func spanSheetClosedLeavesTheLeftHalfAlone() async throws {
        let r = try await measureSheetLayer(pane: spanPane402(), presented: false, sample: [(100, 100), (300, 100), (360, 300)])
        #expect(r.panel == nil)
        #expect(d6IsWhite(r.pixels[0]), "不开时左半暗幕不露（白底垫着）")
        #expect(d6IsWhite(r.pixels[1]))
        #expect(d6IsWhite(r.pixels[2]))
    }

    @Test func sheetInOnePaneFillsTheWholeHost() async throws {
        // 一格带条（外屏）：没有折痕、不分 —— 宿主占整块，面板从 0 起、停在条的内边
        let r = try await measureSheetLayer(pane: STPaneMetrics.duo(kind: .main, topBar: 0, rail: D6.rail(), compactHeight: true),
                                            presented: true, sample: [(100, 560), (100, 100)])
        let panel = try #require(r.panel)
        let cellRight: CGFloat = 402 - 84
        #expect(panel.minX == 0)
        #expect(panel.maxX == cellRight)
        #expect(d6IsRed(r.pixels[0]), "一格里左边也是面板（不是左半暗幕）")
        #expect(d6IsScrim(r.pixels[1]))
    }

    @Test func sheetOnPhoneFillsTheWholeHost() async throws {
        // 不设 `\.stPane`（手机的默认值）：宿主占整块，面板铺满（手机上页面走原来的 `STSheetHost`，这里只证这层在默认环境下也不分）
        let r = try await measureSheetLayer(pane: nil, presented: true, sample: [(100, 560), (100, 100)])
        let panel = try #require(r.panel)
        let width: CGFloat = 402
        #expect(panel.minX == 0)
        #expect(panel.maxX == width)
        #expect(d6IsRed(r.pixels[0]))
        #expect(d6IsScrim(r.pixels[1]))
    }
}
