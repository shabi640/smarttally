//
//  D5PressSourceTests.swift
//  financeTests · iPhone Duo 适配 D5（写手 3）· 设计层按钮记下「刚按的是哪颗」，分享面板拿它当出处（契约 §4 末条）
//
//  `STButton` / `STSquareButton` 被按下（动作触发）时先把自己在全局（= 窗口）坐标里的框记进 `STPressedFrame`，再做动作；
//  `STShareSource.apply` 收到的 `source` 是 nil 时用 `STPressedFrame.recent()`。五个分享 presenter 的调用方一个都不用改。
//
//  ① 手机上逐字节相同：把**改之前**的 `STButton.body` + `label`（和 `fg` / `bg` / `border`）、`STSquareButton.body` 原样抄进来当
//     `LegacyButton` / `LegacySquareButton`（抄自 HEAD 6952db06 的那一版，只改类型名），和改后的组件在默认环境（手机，没人设 `\.stPane`）下
//     各用 `ImageRenderer`（scale 2）渲一张，逐字节比 PNG；先断言图里真有东西（非底色像素够多），免得两边都是空图也「相同」。
//  ② 按下就记：**单测里没法用读屏去「按」SwiftUI 的钮**。先试过：把一颗 `STButton` 和一颗 `STSquareButton` 装进真 `UIWindow`（贴屏幕底放、窗口 y ≠ 0、
//     宿主偏移 (20, 50)），在宿主 view 下找读屏节点、调 `accessibilityActivate()` —— 实测（iPhone 17 Pro · iOS 27.2 模拟器，2026-11-17 10:40 UTC，
//     xcresult `/tmp/v7-results/v7-ai-w7-102114.xcresult`，节点清单当时写进 `d5-press-ax-facts.txt`）读屏树里只有宿主 view 一个节点
//     （`_UIHostingView`，label 空、不是读屏元素），两颗钮都找不到 ⇒ 读屏没开时 SwiftUI 不建读屏树；不去碰私有接口打开它。
//     于是照派工单的退路：把「先记再做」那一句抽成 `STPressedFrame.fire(_:_:)`，两个组件的 `Button` 都只调它，单测直接测它；
//     另写一条在真窗口里量「`onGeometryChange` + `.global` 在组件上量到的框」对不对（`PressProbe` 在两个真组件外面套同样的修饰符，暴露进盒子）。
//     ⚠️ 没覆盖到的一小段：组件里 `fire(frame.value, action)` 里的 `frame.value` 是不是那颗钮自己的框，要靠真的按（UI 测试 / Duo 实拍）才看得到。
//  ③ 槽的规矩：`record` 后 `recent()` 给框；过了 10 秒（传 `now:`）给 nil；空框给 nil；`reset()` 之后 nil；只留最近一个。
//  ④ 分享面板拿它当出处：槽里有最近的框 + `apply(nil, …)` ⇒ `sourceRect` 是换算过的那个框；槽里的框过期了 ⇒ 原来设的 `sourceView` / `sourceRect` 不动；
//     显式传了 `source` ⇒ 用显式的。写法照 `D5PrintedShareTests`：`UIActivityViewController` 的 popover 是私有类、`sourceView` 读不回，
//     `sourceView` 用普通 `.popover` 控制器核、活动控制器只核 `sourceRect`；不真的 present。
//  每条用到槽的测试开头、结尾都 `STPressedFrame.reset()`，别把状态漏给别的测试（`.v7Serial` 让各套件不并行）。
//

import Testing
import Foundation
import SwiftUI
import UIKit
@testable import finance

// MARK: - Legacy：改之前的 body（原样抄自 HEAD 6952db06；只把类型名改成 Legacy…）

/// `STButton`（改前）：`Button(action: action) { label }`，没有 `@State frame`、没有 `onGeometryChange`、不记框。
private struct LegacyButton: View {
    let title: String
    var icon: String?
    var style: STButton.Style = .black
    var small: Bool = false
    var expand: Bool = false
    var action: () -> Void = {}

    @Environment(\.stEnglish) private var en
    @Environment(\.stInSheet) private var inSheet
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button(action: action) { label }
            .buttonStyle(STPressStyle())
            .disabled(style == .dim)
    }

    var label: some View {
        let size: CGFloat = small ? (en ? 12 : 13) : (en ? 14 : 15)
        return HStack(spacing: 8) {
            if let icon { STIcon(icon, size: 18, strokeWidth: 2.4) }
            Text(verbatim: title)
                .stType(.sans(.black, size, lh: 1, em: en ? 0.04 : 0.1))
                .lineLimit(1)
                .fixedSize()
        }
        .foregroundStyle(fg)
        .padding(.horizontal, (small ? 14 : 20) + 3)      // border-box：padding 在 3px 边里面
        .frame(height: small ? 44 : 54)
        .frame(maxWidth: expand ? .infinity : nil)
        .background(bg)
        .stBorder(3, border)
        .stCutCorner(12)
        .contentShape(STCutCornerShape(cut: 12))
    }

    private var fg: Color {
        switch style {
        case .black: return ST.Color.white
        case .lime, .paper: return ST.Color.black
        case .orange: return ST.Color.hex(0x000000)
        case .dim: return scheme == .light ? ST.Color.hex(0x8B8A85) : ST.Color.hex(0x777777)
        case .danger: return ST.Color.orange
        }
    }
    private var bg: Color {
        switch style {
        case .black, .danger: return ST.Color.black
        case .lime: return ST.Color.lime
        case .paper: return (scheme == .light && inSheet) ? ST.Color.pureWhite : ST.Color.white
        case .orange: return ST.Color.orange
        case .dim: return scheme == .light ? ST.Color.hex(0xD6D4CC) : ST.Color.hex(0x2A2A2E)
        }
    }
    private var border: Color {
        switch style {
        case .orange: return ST.Color.orange
        case .dim: return scheme == .light ? ST.Color.hex(0xD6D4CC) : ST.Color.hex(0x2A2A2E)
        default: return ST.Color.black
        }
    }
}

/// `STSquareButton`（改前）：`Button(action: action) { … }`，没有 `@State frame`、没有 `onGeometryChange`、不记框；
/// 其余（opacity / hitTesting / accessibilityHidden / stRailTools）照 HEAD 原样，让「手机上 `moved` 恒为 false」的那几行也一并对拍。
private struct LegacySquareButton: View {
    let icon: String
    var label: String?
    var action: () -> Void = {}

    @Environment(\.stPane) private var pane
    @Environment(\.stSquareToRail) private var toRail

    var body: some View {
        let moved = toRail && pane.kind != .phone && pane.rail != nil
        Button(action: action) {
            STIcon(icon, size: 20, strokeWidth: 2.4)
                .foregroundStyle(ST.Color.black)
                .frame(width: 44, height: 44)
                .background(ST.Color.white)
                .stBorder(3, ST.Color.black)
        }
        .buttonStyle(STPressStyle())
        .accessibilityLabel(Text(verbatim: label ?? icon))
        .opacity(moved ? 0 : 1)
        .allowsHitTesting(!moved)
        .accessibilityHidden(moved)
        .stRailTools(moved ? [STRailTool(id: icon, icon: icon, label: label ?? icon, role: .action, action: action)] : [])
    }
}

// MARK: - 像素

private struct PressRaster {
    let width: Int
    let height: Int
    let data: [UInt8]

    init?(png: Data) {
        guard let cg = UIImage(data: png)?.cgImage else { return nil }
        let w = cg.width, h = cg.height
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        let ok: Bool = bytes.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return nil }
        width = w; height = h; data = bytes
    }

    /// 和左上角那个点（外面套了 4 点空边，所以是底色）不同的点数。
    var nonBackgroundCount: Int {
        guard data.count >= 4 else { return 0 }
        let bg = Array(data[0..<4])
        var n = 0
        var i = 0
        while i + 3 < data.count {
            if data[i] != bg[0] || data[i + 1] != bg[1] || data[i + 2] != bg[2] || data[i + 3] != bg[3] { n += 1 }
            i += 4
        }
        return n
    }
}

// MARK: - 窗口

@MainActor
private enum PressHost {
    static var scene: UIWindowScene? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
    }

    static var sceneHeight: CGFloat {
        scene?.effectiveGeometry.coordinateSpace.bounds.height ?? 874
    }

    static func unmount(_ window: UIWindow) {
        window.isHidden = true
        window.rootViewController = nil
    }

    /// 窗口贴屏幕底放（y ≠ 0）；根控制器里放一个偏移 (20, 100)、300 × 400 的子控制器当 presenter ⇒ 窗口坐标 → presenter 的 view 坐标要减 (20, 100)。
    static func mountPresenter() throws -> (window: UIWindow, presenter: UIViewController) {
        let scene = try #require(scene)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: sceneHeight - 600, width: 402, height: 600)
        let container = UIViewController()
        let presenter = UIViewController()
        window.rootViewController = container
        container.addChild(presenter)
        container.view.addSubview(presenter.view)
        presenter.view.frame = CGRect(x: 20, y: 100, width: 300, height: 400)
        presenter.didMove(toParent: container)
        window.isHidden = false
        window.layoutIfNeeded()
        return (window, presenter)
    }
}

/// 外面量到的两颗钮的框（全局坐标）。
@MainActor
private final class PressLog {
    var shareFrame: CGRect = .zero
    var squareFrame: CGRect = .zero
}

/// 一颗 `STButton`（撑满 250 宽）和一颗 `STSquareButton`，摆在 ZStack 左上，用 `.padding` 定位：
/// 分享 (60, 200) 250 × 54；方钮 (90, 360) 44 × 44（相对宿主 view）。两颗钮外面套和组件里同样的 `onGeometryChange`，量出来放进盒子。
private struct PressProbe: View {
    let log: PressLog

    var body: some View {
        ZStack(alignment: .topLeading) {
            STButton("分享", expand: true)
                .frame(width: 250)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { log.shareFrame = $0 }
                .padding(.leading, 60)
                .padding(.top, 200)
            STSquareButton(icon: "more", label: "更多")
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { log.squareFrame = $0 }
                .padding(.leading, 90)
                .padding(.top, 360)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .ignoresSafeArea()
    }
}

// MARK: - 套件

@MainActor
@Suite("D5 · 按下的钮当分享面板的出处", .serialized, .v7Serial)
struct D5PressSourceTests {

    static let outDir = URL(fileURLWithPath: "/tmp/v7-design-probe")

    // MARK: ① 手机上逐字节相同

    private struct Look: Sendable {
        let scheme: ColorScheme
        let en: Bool
        var name: String { "\(scheme == .dark ? "dark" : "light")-\(en ? "en" : "zh")" }
        static let all: [Look] = [Look(scheme: .dark, en: false), Look(scheme: .dark, en: true),
                                  Look(scheme: .light, en: false), Look(scheme: .light, en: true)]
    }

    /// 四周留 4 点空边（左上角那个点才是底色），宽 300（不撑满的钮居中，撑满的钮占满）；语言用 `ST.languageOverride` + `\.stEnglish` 两边一起切。
    private func png<V: View>(_ v: V, look: Look) -> Data? {
        let view = v
            .frame(width: 300)
            .padding(4)
            .background(ST.Color.page)
            .environment(\.colorScheme, look.scheme)
            .environment(\.stEnglish, look.en)
        let r = ImageRenderer(content: view)
        r.scale = 2
        return r.uiImage?.pngData()
    }

    /// 比一对（改前 / 改后），记进计数；返回这张图里非底色点数（调用方汇总，防两边都是空图）。
    private func compare<L: View, N: View>(_ name: String, look: Look, legacy: L, new: N,
                                           mismatches: inout [String], minInk: inout Int, total: inout Int) {
        ST.languageOverride = look.en
        guard let a = png(legacy, look: look), let b = png(new, look: look) else {
            mismatches.append("渲染失败：\(name)")
            return
        }
        total += 1
        if a != b { mismatches.append("PNG 不逐字节相同：\(name)") }
        guard let ra = PressRaster(png: a), let rb = PressRaster(png: b) else {
            mismatches.append("解码失败：\(name)")
            return
        }
        if ra.width != rb.width || ra.height != rb.height { mismatches.append("尺寸不同：\(name)") }
        minInk = min(minInk, ra.nonBackgroundCount, rb.nonBackgroundCount)
    }

    /// 六种 style × small 两档 × 有 / 无图标 × expand 两档 × 夜街 / 白天 × 中 / 英；`.paper` 另加 `stInSheet` 开 / 关（白天弹层里是纸白）。
    @Test("STButton：手机上和改前逐字节相同（六种 style × small × 图标 × expand × 夜街/白天 × 中/英）")
    func buttonMatchesLegacyOnPhone() {
        defer { ST.languageOverride = nil }
        let styles: [STButton.Style] = [.black, .lime, .paper, .orange, .dim, .danger]
        var mismatches: [String] = []
        var minInk = Int.max
        var total = 0
        for style in styles {
            for small in [false, true] {
                for icon in [String?.none, "export"] {
                    for expand in [false, true] {
                        for inSheet in (style == .paper ? [false, true] : [false]) {
                            for look in Look.all {
                                let title = look.en ? "Share" : "分享"
                                let name = "\(style) small=\(small) icon=\(icon ?? "-") expand=\(expand) inSheet=\(inSheet) \(look.name)"
                                compare(name, look: look,
                                        legacy: LegacyButton(title: title, icon: icon, style: style, small: small, expand: expand)
                                            .environment(\.stInSheet, inSheet),
                                        new: STButton(title, icon: icon, style: style, small: small, expand: expand)
                                            .environment(\.stInSheet, inSheet),
                                        mismatches: &mismatches, minInk: &minInk, total: &total)
                            }
                        }
                    }
                }
            }
        }
        for m in mismatches.prefix(20) { Issue.record("\(m)") }
        #expect(mismatches.isEmpty, "改前和改后在手机上有不同的图")
        // 6 style × 2 × 2 × 2 × 4 外观 = 192，再加 `.paper` 的 inSheet 另一档 2 × 2 × 2 × 4 = 32
        #expect(total == 224, "对拍的对数不对")
        #expect(minInk > 200, "有一张图几乎是空的（非底色点太少），对拍没意义")
    }

    @Test("STSquareButton：手机上和改前逐字节相同（三个图标 × 夜街/白天 × 中/英；再加 stSquareToRail = true）")
    func squareButtonMatchesLegacyOnPhone() {
        defer { ST.languageOverride = nil }
        var mismatches: [String] = []
        var minInk = Int.max
        var total = 0
        for icon in ["more", "export", "gear"] {
            for toRail in [false, true] {
                for look in Look.all {
                    let name = "\(icon) toRail=\(toRail) \(look.name)"
                    compare(name, look: look,
                            legacy: LegacySquareButton(icon: icon, label: "标签").environment(\.stSquareToRail, toRail),
                            new: STSquareButton(icon: icon, label: "标签").environment(\.stSquareToRail, toRail),
                            mismatches: &mismatches, minInk: &minInk, total: &total)
                }
            }
        }
        for m in mismatches.prefix(20) { Issue.record("\(m)") }
        #expect(mismatches.isEmpty, "改前和改后在手机上有不同的图")
        #expect(total == 24, "对拍的对数不对")
        #expect(minInk > 100, "有一张图几乎是空的（非底色点太少），对拍没意义")
    }

    // MARK: ② 按下就记

    private func near(_ a: CGRect, _ b: CGRect, tol: CGFloat = 0.5) -> Bool {
        abs(a.minX - b.minX) < tol && abs(a.minY - b.minY) < tol && abs(a.width - b.width) < tol && abs(a.height - b.height) < tol
    }

    /// 「先记再做」：动作被调一次、调动作那一刻槽里已经有框；之后槽里还是那个框。
    @Test func fireRecordsBeforeRunningTheAction() {
        STPressedFrame.reset()
        defer { STPressedFrame.reset() }
        let r = CGRect(x: 80, y: 250, width: 250, height: 54)
        var calls = 0
        var slotWhenRan: CGRect?
        STPressedFrame.fire(r) {
            calls += 1
            slotWhenRan = STPressedFrame.recent()
        }
        #expect(calls == 1, "动作该被调一次")
        #expect(slotWhenRan == r, "调动作那一刻槽里该已有框（先记再做）")
        #expect(STPressedFrame.recent() == r)
    }

    /// 还没量到框的钮（`.zero`）被按下：动作照做，槽里是空（不指到上一颗钮上）。
    @Test func fireWithAnUnmeasuredFrameStillRunsTheAction() {
        STPressedFrame.reset()
        defer { STPressedFrame.reset() }
        STPressedFrame.record(CGRect(x: 1, y: 2, width: 30, height: 40))
        var calls = 0
        STPressedFrame.fire(.zero) { calls += 1 }
        #expect(calls == 1)
        #expect(STPressedFrame.recent() == nil, "没量到框 ⇒ 槽被顶成空的，不留上一颗钮的框")
    }

    /// 组件外面套同样的 `onGeometryChange { $0.frame(in: .global) }`：窗口贴屏幕底放（y ≠ 0）、宿主偏移 (20, 50) 时，量到的是窗口坐标里的框，
    /// 尺寸是组件自己的（`STButton` 非 small 高 54、撑满 250 宽；`STSquareButton` 44 × 44）。
    @Test func globalFrameOnTheRealComponentsIsInWindowCoordinates() async throws {
        let scene = try #require(PressHost.scene)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: PressHost.sceneHeight - 600, width: 402, height: 600)
        let log = PressLog()
        let host = UIHostingController(rootView: PressProbe(log: log).environment(\.stEnglish, false))
        host.view.backgroundColor = .clear
        let container = UIViewController()
        window.rootViewController = container
        container.addChild(host)
        container.view.addSubview(host.view)
        host.view.frame = CGRect(x: 20, y: 50, width: 340, height: 500)
        host.didMove(toParent: container)
        window.isHidden = false
        window.layoutIfNeeded()
        defer { PressHost.unmount(window) }

        let measured = await D3bHost.waitUntil { log.shareFrame.width > 0 && log.squareFrame.width > 0 }
        #expect(measured, "没量到两颗钮的框")
        try await Task.sleep(for: .milliseconds(200))
        // 宿主 view 在窗口里偏移 (20, 50) ⇒ 窗口坐标 = 宿主里的 (60, 200, 250, 54) / (90, 360, 44, 44) + (20, 50)
        let expectShare = CGRect(x: 80, y: 250, width: 250, height: 54)
        let expectSquare = CGRect(x: 110, y: 410, width: 44, height: 44)
        #expect(near(log.shareFrame, expectShare), "分享钮在窗口坐标里该是 \(expectShare)，量到 \(log.shareFrame)")
        #expect(near(log.squareFrame, expectSquare), "方钮在窗口坐标里该是 \(expectSquare)，量到 \(log.squareFrame)")
    }

    // MARK: ③ 槽的规矩

    @Test func slotGivesTheRecordedFrame() {
        STPressedFrame.reset()
        defer { STPressedFrame.reset() }
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        let r = CGRect(x: 50, y: 160, width: 80, height: 44)
        #expect(STPressedFrame.recent(now: t0) == nil, "没记过：nil")
        STPressedFrame.record(r, at: t0)
        #expect(STPressedFrame.recent(now: t0) == r)
        #expect(STPressedFrame.recent(now: t0.addingTimeInterval(9.9)) == r, "9.9 秒：还给")
    }

    @Test func slotExpiresAfterTenSeconds() {
        STPressedFrame.reset()
        defer { STPressedFrame.reset() }
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        let r = CGRect(x: 50, y: 160, width: 80, height: 44)
        STPressedFrame.record(r, at: t0)
        #expect(STPressedFrame.recent(now: t0.addingTimeInterval(10.1)) == nil, "10.1 秒：过期")
        #expect(STPressedFrame.recent(now: t0.addingTimeInterval(60)) == nil)
        #expect(STPressedFrame.recent(within: 100, now: t0.addingTimeInterval(60)) == r, "自己放宽上限就还给")
        #expect(STPressedFrame.window == 10)
    }

    @Test func slotNeverGivesAnEmptyFrame() {
        STPressedFrame.reset()
        defer { STPressedFrame.reset() }
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        for r in [CGRect.zero, CGRect(x: 10, y: 10, width: 0, height: 44), CGRect(x: 10, y: 10, width: 80, height: 0)] {
            STPressedFrame.record(r, at: t0)
            #expect(STPressedFrame.recent(now: t0) == nil, "空框不给")
        }
    }

    @Test func slotKeepsOnlyTheLatestAndResets() {
        STPressedFrame.reset()
        defer { STPressedFrame.reset() }
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        let a = CGRect(x: 1, y: 2, width: 30, height: 40)
        let b = CGRect(x: 100, y: 200, width: 50, height: 60)
        STPressedFrame.record(a, at: t0)
        STPressedFrame.record(b, at: t0.addingTimeInterval(1))
        #expect(STPressedFrame.recent(now: t0.addingTimeInterval(2)) == b, "只留最近一个")
        // 后记的空框也顶掉前面好的那个（没量到框的钮刚被按下，宁可不指，也不指到上一颗）
        STPressedFrame.record(.zero, at: t0.addingTimeInterval(3))
        #expect(STPressedFrame.recent(now: t0.addingTimeInterval(4)) == nil)
        STPressedFrame.record(a, at: t0)
        STPressedFrame.reset()
        #expect(STPressedFrame.recent(now: t0) == nil, "reset 之后 nil")
    }

    // MARK: ④ 分享面板拿它当出处

    private func activity() -> UIActivityViewController {
        let vc = UIActivityViewController(activityItems: ["x"], applicationActivities: nil)
        if vc.popoverPresentationController == nil { vc.modalPresentationStyle = .popover }   // 实测 iPhone 上本来就非 nil，这一行是保险
        return vc
    }

    /// 一个有 popover 的普通控制器（`.popover` 样式）：`UIPopoverPresentationController` 就是公开那个类，`sourceView` 读得回。
    private func plainPopover() -> UIViewController {
        let vc = UIViewController()
        vc.modalPresentationStyle = .popover
        return vc
    }

    @Test("槽里有最近的框 + apply(nil)：sourceRect 是换算过的那个框")
    func applyNilUsesRecentPress() throws {
        STPressedFrame.reset()
        defer { STPressedFrame.reset() }
        let (window, presenter) = try PressHost.mountPresenter()
        defer { PressHost.unmount(window) }
        STPressedFrame.record(CGRect(x: 50, y: 160, width: 80, height: 44))

        let vc = activity()
        let pop = try #require(vc.popoverPresentationController)
        pop.sourceView = nil
        pop.sourceRect = .zero
        STShareSource.apply(nil, to: vc, presenter: presenter)
        #expect(pop.sourceRect == CGRect(x: 30, y: 60, width: 80, height: 44), "窗口坐标 (50, 160) 在 presenter 的 view 里该是 (30, 60)：\(pop.sourceRect)")
        // 活动控制器的私有 popover 读不回 sourceView ⇒ sourceView 用普通 .popover 控制器核
        let plain = plainPopover()
        let plainPop = try #require(plain.popoverPresentationController)
        STShareSource.apply(nil, to: plain, presenter: presenter)
        #expect(plainPop.sourceView === presenter.view, "sourceView 该是 presenter.view")
        #expect(plainPop.sourceRect == CGRect(x: 30, y: 60, width: 80, height: 44))
    }

    @Test("槽里的框过期了 + apply(nil)：原来设的 sourceView / sourceRect 不动")
    func applyNilIgnoresExpiredPress() throws {
        STPressedFrame.reset()
        defer { STPressedFrame.reset() }
        let (window, presenter) = try PressHost.mountPresenter()
        defer { PressHost.unmount(window) }
        STPressedFrame.record(CGRect(x: 50, y: 160, width: 80, height: 44), at: Date().addingTimeInterval(-30))

        let oldView = UIView()
        let oldRect = CGRect(x: 1, y: 2, width: 3, height: 4)
        let vc = activity()
        let pop = try #require(vc.popoverPresentationController)
        pop.sourceView = oldView
        pop.sourceRect = oldRect
        STShareSource.apply(nil, to: vc, presenter: presenter)
        #expect(pop.sourceView === oldView, "过期的框不该动 sourceView")
        #expect(pop.sourceRect == oldRect, "过期的框不该动 sourceRect")
        let plain = plainPopover()
        let plainPop = try #require(plain.popoverPresentationController)
        plainPop.sourceView = oldView
        plainPop.sourceRect = oldRect
        STShareSource.apply(nil, to: plain, presenter: presenter)
        #expect(plainPop.sourceView === oldView)
        #expect(plainPop.sourceRect == oldRect)
    }

    @Test("槽里什么都没有 + apply(nil)：什么都不动")
    func applyNilWithEmptySlotKeepsEverything() throws {
        STPressedFrame.reset()
        defer { STPressedFrame.reset() }
        let (window, presenter) = try PressHost.mountPresenter()
        defer { PressHost.unmount(window) }
        let oldView = UIView()
        let oldRect = CGRect(x: 1, y: 2, width: 3, height: 4)
        let plain = plainPopover()
        let plainPop = try #require(plain.popoverPresentationController)
        plainPop.sourceView = oldView
        plainPop.sourceRect = oldRect
        STShareSource.apply(nil, to: plain, presenter: presenter)
        #expect(plainPop.sourceView === oldView)
        #expect(plainPop.sourceRect == oldRect)
    }

    @Test("显式传了 source：用显式的，不用槽里的")
    func explicitSourceWinsOverPress() throws {
        STPressedFrame.reset()
        defer { STPressedFrame.reset() }
        let (window, presenter) = try PressHost.mountPresenter()
        defer { PressHost.unmount(window) }
        STPressedFrame.record(CGRect(x: 50, y: 160, width: 80, height: 44))

        let vc = activity()
        let pop = try #require(vc.popoverPresentationController)
        STShareSource.apply(CGRect(x: 70, y: 200, width: 60, height: 30), to: vc, presenter: presenter)
        #expect(pop.sourceRect == CGRect(x: 50, y: 100, width: 60, height: 30), "显式的 (70, 200) 在 presenter 的 view 里该是 (50, 100)：\(pop.sourceRect)")
        let plain = plainPopover()
        let plainPop = try #require(plain.popoverPresentationController)
        STShareSource.apply(CGRect(x: 70, y: 200, width: 60, height: 30), to: plain, presenter: presenter)
        #expect(plainPop.sourceView === presenter.view)
        #expect(plainPop.sourceRect == CGRect(x: 50, y: 100, width: 60, height: 30))
    }
}
