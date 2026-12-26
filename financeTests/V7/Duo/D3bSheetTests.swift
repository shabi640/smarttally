//
//  D3bSheetTests.swift
//  financeTests · iPhone Duo 适配 D3b（写手 B）· 弹层宿主（契约 §4、§6.3）
//
//  ① `STOpenSheets`（登记处）：同一个 id 报开两次还是 1、两个 id 各开 = 2、关一个 = 1、关没开过的不出错；不通知「没变」；环境值默认 nil。
//  ② 宿主真的会报：把 `STSheetHost` 放进真 `UIWindow`（`D3bHost.swift`），改状态后轮询等（最多 2 秒）；
//     Duo 的 `stPane` ⇒ 开 1 / 关 0 / 开着时把宿主拿掉也变 0；默认环境（手机）⇒ 开了也一直是 0。
//  ③ `STSheetHost.overlap` 的几种输入。
//  ④ 面板让开条那一列：真 `UIWindow` + `onGeometryChange` 量面板的框（全局坐标），再 `drawHierarchy` 取色证明条那一列里是暗幕色
//     （白底垫在宿主下面，暗幕盖在白上面 ⇒ 发暗；面板是纯红）。手机 ⇒ 面板铺满、同一个点是面板的红。
//     ⚠️ 窗口宽只能 ≤ 模拟器场景宽 402，所以不用稿图的 455.5：框 402 宽 + 条 84（格 318）；竖向取 600。
//
//  折叠屏支线 `1.1-wip/duo`（`5612c654`）上这个文件有 11 条：小屏那一轮搬了 ① 的 3 条，折叠屏第 ③ 轮补回 ②③④ 的 7 条（现在共 10 条），
//  有一条没有搬：`bottomSheetMatchesLegacyPixelForPixelOnPhone`（手机上 `STBottomSheet` 和「改前」的 body 逐字节相同）。
//  不搬的理由：支线那条的「改前」抄的是分叉点的旧 body，主线的 `STBottomSheet` 之后整个换了排法（`SheetColumn` / `SheetScroller` / `STSheetSubtitle` / `sheetBottom`），
//  旧副本作废；要照主线重抄就得把约 450 行私有排版（`SheetColumn`、`SheetScroller`、`SheetScrollMark` 等都是 `private`）整段抄进测试里，测试里够不着它们，
//  抄一份等于再写一遍实现。Duo 对 `STBottomSheet.body` 只改了一行：`.background(…, ignoresSafeAreaEdges: pane.kind == .phone ? .all : [])`（`.all` 就是 SwiftUI 的默认值）；
//  手机上的样子由 402 / SE 两台机的实拍里弹层那几屏兜着。
//  真 `UIWindow` 小工具 `D3bHost` 在 `D3bHost.swift`（D3bInputTests / D5PageTests / D6OnbTests / DuoShell*Tests 等也在用）。
//

import Testing
import Foundation
import SwiftUI
import UIKit
@testable import finance

// MARK: - 测试用的视图

@MainActor @Observable
private final class HostSwitch {
    var presented = false
    var mounted = true
}

private struct ReportProbe: View {
    let model: HostSwitch
    var body: some View {
        ZStack {
            if model.mounted {
                STSheetHost(isPresented: Binding(get: { model.presented }, set: { model.presented = $0 })) {
                    Color.red.frame(height: 100)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

@MainActor @Observable
private final class PanelBox {
    var panel: CGRect = .zero
}

/// 白底 + 宿主（一直开着）+ 一块纯红面板（高 100）；量面板的全局框。
private struct RailProbe: View {
    let box: PanelBox
    var body: some View {
        ZStack {
            Color.white
            STSheetHost(isPresented: .constant(true)) {
                Color.red
                    .frame(height: 100)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { box.panel = $0 }
            }
        }
    }
}

@MainActor
@Suite("D3b · 弹层宿主 / 登记处", .serialized, .v7Serial)
struct D3bSheetTests {

    /// Duo 外屏一格那样的度量：条在右边 84、矮屏。
    private static let duoPane = STPaneMetrics.duo(
        kind: .main, topBar: 0,
        rail: STRailSpec(edge: .trailing, width: 84, toolsTop: 124), compactHeight: true)
    private static let duoPaneLeadingRail = STPaneMetrics.duo(
        kind: .main, topBar: 0,
        rail: STRailSpec(edge: .leading, width: 84, toolsTop: 124), compactHeight: true)

    // MARK: ① STOpenSheets

    @Test func openSheetsCountsDistinctIds() {
        let reg = STOpenSheets()
        let a = UUID(), b = UUID()
        #expect(reg.count == 0)
        #expect(!reg.anyOpen)
        reg.set(a, open: true)
        reg.set(a, open: true)                       // 同一个 id 报两次开
        #expect(reg.count == 1)
        #expect(reg.anyOpen)
        reg.set(b, open: true)
        #expect(reg.count == 2)
        reg.set(a, open: false)
        #expect(reg.count == 1)
        #expect(reg.open == [b])
        reg.set(UUID(), open: false)                 // 关一个没开过的：不出错、数不变
        #expect(reg.count == 1)
        reg.set(b, open: false)
        #expect(reg.count == 0)
        #expect(!reg.anyOpen)
    }

    @Test func openSheetsDoesNotNotifyWhenNothingChanges() {
        final class Flag { var fired = false }
        let reg = STOpenSheets()
        let id = UUID()
        reg.set(id, open: true)
        let flag = Flag()
        withObservationTracking { _ = reg.count } onChange: { flag.fired = true }
        reg.set(id, open: true)                      // 和现在一样
        reg.set(UUID(), open: false)                 // 关没开过的
        #expect(!flag.fired)
        reg.set(id, open: false)
        #expect(flag.fired)
    }

    @Test func environmentDefaultIsNil() {
        #expect(EnvironmentValues().stOpenSheets == nil)
    }

    // MARK: ② 宿主真的会报

    @Test func hostReportsOpenAndCloseOnDuo() async throws {
        let reg = STOpenSheets()
        let model = HostSwitch()
        let window = try D3bHost.mount(
            ReportProbe(model: model).environment(\.stOpenSheets, reg).environment(\.stPane, Self.duoPane),
            size: CGSize(width: 402, height: 600))
        defer { D3bHost.unmount(window) }
        try await Task.sleep(for: .milliseconds(200))
        #expect(reg.count == 0)
        model.presented = true
        let opened = await D3bHost.waitUntil { reg.count == 1 }
        #expect(opened, "Duo 上宿主一开，登记处 2 秒内该是 1")
        model.presented = false
        let closed = await D3bHost.waitUntil { reg.count == 0 }
        #expect(closed, "Duo 上宿主一关，登记处 2 秒内该回到 0")
        // 开着时把宿主整个从树上拿掉（页面带着开着的弹层被退掉）⇒ 也要报关
        model.presented = true
        let reopened = await D3bHost.waitUntil { reg.count == 1 }
        #expect(reopened)
        model.mounted = false
        let removed = await D3bHost.waitUntil { reg.count == 0 }
        #expect(removed, "开着的宿主被拿掉，登记处 2 秒内该回到 0")
    }

    @Test func hostReportsNothingOnPhone() async throws {
        let reg = STOpenSheets()
        let model = HostSwitch()
        // 没人设 stPane ⇒ 默认值（手机）；登记处在环境里也不报
        let window = try D3bHost.mount(
            ReportProbe(model: model).environment(\.stOpenSheets, reg),
            size: CGSize(width: 402, height: 600))
        defer { D3bHost.unmount(window) }
        model.presented = true
        try await Task.sleep(for: .milliseconds(600))
        #expect(reg.count == 0, "手机上宿主不该往登记处报")
        model.mounted = false
        try await Task.sleep(for: .milliseconds(300))
        #expect(reg.count == 0)
    }

    // MARK: ③ STSheetHost.overlap

    @Test func overlapRules() {
        // 没有键盘 ⇒ 0（不管宿主底边知不知道、fallback 是多少）
        #expect(STSheetHost<Color>.overlap(hostBottom: 951, keyboardTop: nil, fallback: 350) == 0)
        #expect(STSheetHost<Color>.overlap(hostBottom: nil, keyboardTop: nil, fallback: 350) == 0)
        // 宿主底 951、键盘顶 601（内屏竖着，键盘高 350）⇒ 350
        #expect(STSheetHost<Color>.overlap(hostBottom: 951, keyboardTop: 601, fallback: 350) == 350)
        // 宿主底 455.5（竖着撑开之前只在上格）、键盘顶 601 ⇒ 键盘没盖到它 = 0（不是 fallback 的 350）
        #expect(STSheetHost<Color>.overlap(hostBottom: 455.5, keyboardTop: 601, fallback: 350) == 0)
        // 不知道宿主底边 ⇒ fallback
        #expect(STSheetHost<Color>.overlap(hostBottom: nil, keyboardTop: 601, fallback: 350) == 350)
        // 宿主底边刚好在键盘顶上 ⇒ 0
        #expect(STSheetHost<Color>.overlap(hostBottom: 601, keyboardTop: 601, fallback: 350) == 0)
    }

    // MARK: ④ 面板让开条那一列

    private func measureRail(pane: STPaneMetrics?, sample: [(Int, Int)]) async throws -> (panel: CGRect, pixels: [(r: Int, g: Int, b: Int, a: Int)?]) {
        let box = PanelBox()
        let size = CGSize(width: 402, height: 600)
        let window: UIWindow
        if let pane {
            window = try D3bHost.mount(RailProbe(box: box).environment(\.stPane, pane), size: size)
        } else {
            window = try D3bHost.mount(RailProbe(box: box), size: size)
        }
        defer { D3bHost.unmount(window) }
        let got = await D3bHost.waitUntil { box.panel.width > 0 }
        #expect(got, "没量到面板的框")
        try await Task.sleep(for: .milliseconds(400))      // 等量完、等第一帧画上去
        guard let image = D3bHost.snapshot(window) else {
            Issue.record("取窗口画面失败")
            return (box.panel, sample.map { _ in nil })
        }
        return (box.panel, sample.map { D3bHost.pixel(image, x: $0.0, y: $0.1) })
    }

    private func isRed(_ p: (r: Int, g: Int, b: Int, a: Int)?) -> Bool {
        guard let p else { return false }
        return p.r > 200 && p.g < 110 && p.b < 110
    }

    private func isDarkScrim(_ p: (r: Int, g: Int, b: Int, a: Int)?) -> Bool {
        guard let p else { return false }
        return p.r < 120 && p.g < 120 && p.b < 120 && abs(p.r - p.b) < 20     // 白底上的暗幕：发暗、不偏红
    }

    @Test func panelYieldsToTrailingRail() async throws {
        // 取色点：条那一列里面板那么高的地方 (360, 560)、条那一列上面 (360, 100)、格里面板上 (100, 560)、格里面板上面 (100, 100)
        let r = try await measureRail(pane: Self.duoPane, sample: [(360, 560), (360, 100), (100, 560), (100, 100)])
        let cellRight: CGFloat = 402 - 84       // ⚠️ `maxX == 402 - 84` 会被 #expect 当成 CGFloat == AnyHashable(Int)，318.0 != 318，所以先落成 CGFloat
        #expect(r.panel.minX == 0)
        #expect(r.panel.maxX == cellRight, "面板右缘该停在条的内边 318")
        #expect(r.panel.maxY == 600, "面板仍贴宿主底")
        #expect(r.panel.height == 100)
        #expect(isDarkScrim(r.pixels[0]), "条那一列里面板那么高的地方该是暗幕色（条被压暗），不是面板")
        #expect(isDarkScrim(r.pixels[1]), "条那一列上面该是暗幕色")
        #expect(isRed(r.pixels[2]), "格里面板那么高的地方该是面板的红")
        #expect(isDarkScrim(r.pixels[3]), "格里面板上面该是暗幕色")
    }

    @Test func panelYieldsToLeadingRail() async throws {
        let r = try await measureRail(pane: Self.duoPaneLeadingRail, sample: [(40, 560), (300, 560)])
        #expect(r.panel.minX == 84)
        #expect(r.panel.maxX == 402)
        #expect(isDarkScrim(r.pixels[0]), "条在左边：条那一列里是暗幕色")
        #expect(isRed(r.pixels[1]))
    }

    @Test func panelFillsWidthOnPhone() async throws {
        let r = try await measureRail(pane: nil, sample: [(360, 560), (100, 560)])
        #expect(r.panel.minX == 0)
        #expect(r.panel.maxX == 402, "手机上面板铺满宿主的宽")
        #expect(isRed(r.pixels[0]))
        #expect(isRed(r.pixels[1]))
    }

    @Test func panelFillsWidthWhenRailIsNil() async throws {
        // Duo 的格但不贴条（竖条在左的两格里的 App 格、内屏竖着的上格）⇒ 也铺满
        let pane = STPaneMetrics.duo(kind: .main, topBar: 0, rail: nil, compactHeight: true)
        let r = try await measureRail(pane: pane, sample: [(360, 560)])
        #expect(r.panel.minX == 0)
        #expect(r.panel.maxX == 402)
        #expect(isRed(r.pixels[0]))
    }
}
