//
//  DuoPaneNarrowTests.swift
//  financeTests · iPhone Duo 适配 · 题 530 = A「每一格按自己的宽折行」（折叠屏第 ④ 轮）
//
//  钉住：
//  ① 判据：格宽 < 402 = 窄（`STPaneNarrow.isNarrow`，同手机的 `STNarrow.isNarrow`）；
//  ② 摆法表（`DuoShellPlan` 的 `appNarrow` / `keeperNarrow` / `barNarrow` / `sheetNarrow` / `overlayNarrow` / `spanNarrow`），每个姿态每一格一条：
//     外屏一格 382 ⇒ 窄；分屏左右两格 371.5 ⇒ 窄；内屏横着右格 371.5 ⇒ 窄、左格 455.5 ⇒ 不窄；内屏竖着 669 ⇒ 不窄；plain 669 ⇒ 不窄；等保留区域 ⇒ 不窄；
//     撑满两格（引导页 / 订阅页）⇒ App 那一层按右格（窄）、左右两半另给（左不窄、右窄）；引导第 2、3 步条在右格底下 ⇒ 条窄。
//  ③ 环境件：`DuoPaneEnvironment` 写进去的 `\.stNarrow` / `\.stSpanNarrow` 页面里读得到；`STSpanHalfNarrow` 有撑满的那一份就换成那一半、没有就原样；
//  ④ 普通 iPhone 走的根（`.stNarrowRoot()`）：375 / 393 宽读到 true、402 宽读到 false —— 和合并前一样（这条路这一轮一个字没动）。
//  格宽是 FACTS §6 实测的读数经 `DuoFrames` 算出来的（夹具同 `DuoShellDockTests`），写在每条旁边。
//

import Testing
import Foundation
import CoreGraphics
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("D4 · 每一格按自己的宽判窄屏（题 530）", .v7Serial)
struct DuoPaneNarrowTests {

    // MARK: - 小工具

    private func fixture(_ name: String, seq: Int, scene: String? = nil) throws -> STPostureInputs {
        let rs = try DuoFixtures.load(name)
        return try DuoFixtures.at(rs, seq: seq, scene: scene).inputs
    }

    private func plan(_ r: STPostureInputs?, router: DuoRouterFacts, safeTop: CGFloat = 0) -> DuoShellPlan {
        DuoShellPlan.make(DuoShellPlanInputs(posture: r.map { STPostureRules.posture($0) }, readings: r, safeTop: safeTop, bottomSafe: 34,
                                             keyboardTop: nil, router: router, pageSheetsOpen: false,
                                             english: false, appToolCount: 0, degraded: false))
    }

    private func singleFacts(channel: STChannel = .street) -> DuoRouterFacts {
        var f = DuoRouterFacts()
        f.arrangement = .single
        f.channel = channel
        return f
    }

    private func dualFacts(_ tweak: (inout DuoRouterFacts) -> Void = { _ in }) -> DuoRouterFacts {
        var f = DuoRouterFacts()
        f.arrangement = .dual
        f.channel = .street
        f.mainChannel = .street
        tweak(&f)
        return f
    }

    private func stackedFacts() -> DuoRouterFacts {
        var f = DuoRouterFacts()
        f.arrangement = .dual              // 竖着两格在路由里也是 `.dual`（App 格在上、掌柜格在下）
        f.channel = .street
        f.mainChannel = .street
        return f
    }

    private struct Want: Equatable, CustomStringConvertible {
        var app: Bool, keeper: Bool, bar: Bool, sheet: Bool, overlay: Bool
        var span: STSpanNarrow? = nil
        var description: String { "app \(app) keeper \(keeper) bar \(bar) sheet \(sheet) overlay \(overlay) span \(String(describing: span))" }
    }

    private func got(_ p: DuoShellPlan) -> Want {
        Want(app: p.appNarrow, keeper: p.keeperNarrow, bar: p.barNarrow, sheet: p.sheetNarrow, overlay: p.overlayNarrow, span: p.spanNarrow)
    }

    private func expectNarrow(_ p: DuoShellPlan, _ want: Want, _ label: String) {
        let g = got(p)
        if g != want { Issue.record("\(label)：得到 \(g)，期望 \(want)") }
    }

    private static let allNarrow = Want(app: true, keeper: true, bar: true, sheet: true, overlay: true)
    private static let noneNarrow = Want(app: false, keeper: false, bar: false, sheet: false, overlay: false)

    // MARK: - ① 判据

    @Test("格宽 < 402 才窄：382 / 371.5 / 401.99 窄，402 / 455.5 / 669 不窄")
    func breakpointIsTheSameAsThePhone() {
        for w: CGFloat in [382, 371.5, 401.99] { #expect(STPaneNarrow.isNarrow(paneWidth: w) == true) }
        for w: CGFloat in [402, 455.5, 669] { #expect(STPaneNarrow.isNarrow(paneWidth: w) == false) }
    }

    // MARK: - ② 摆法表：每个姿态、每一格

    @Test("外屏一格（格 382 = 466 − 条 84）：街区根页和掌柜根页每一层都窄")
    func outerScreenIsNarrowEverywhere() throws {
        let r = try fixture("duo-1113-out-kb", seq: 3)
        let street = plan(r, router: singleFacts(channel: .street))
        #expect(abs((street.appStacks[.street]?.frame.width ?? 0) - 466) < 0.01)      // App 栈的框连条
        expectNarrow(street, Self.allNarrow, "外屏 · 街区")
        expectNarrow(plan(r, router: singleFacts(channel: .keeper)), Self.allNarrow, "外屏 · 掌柜")
    }

    @Test("分屏左右两格（各 371.5，竖条一左一右）：每一层都窄")
    func splitPanesAreNarrow() throws {
        let left = plan(try fixture("duo-1113-split-kb", seq: 8, scene: "0E7DBEB0"), router: singleFacts(channel: .keeper))
        expectNarrow(left, Self.allNarrow, "分屏左")
        let right = plan(try fixture("duo-1113-split-kb", seq: 8, scene: "535B8A22"), router: singleFacts(channel: .street))
        expectNarrow(right, Self.allNarrow, "分屏右")
    }

    @Test("内屏横着两格：右格 371.5（951 − 495.5 − 84）窄，掌柜格 455.5 不窄；掌柜条在掌柜格 ⇒ 不窄；弹层开在掌柜格 ⇒ 不窄")
    func innerLandscapeSplitsByPane() throws {
        let r = try fixture("duo-1113-in-land", seq: 3)
        expectNarrow(plan(r, router: dualFacts()), Want(app: true, keeper: false, bar: false, sheet: true, overlay: true), "内屏横")
        let keeperSheet = plan(r, router: dualFacts { $0.sheetActive = true; $0.sheetPane = .keeper })
        expectNarrow(keeperSheet, Want(app: true, keeper: false, bar: false, sheet: false, overlay: true), "内屏横 · 弹层在掌柜格")
    }

    @Test("内屏横着撑满两格（引导第 1 步 / 订阅页）：App 那一层按右格（窄），左右两半另给（左 455.5 不窄、右 371.5 窄）")
    func spannedPagesGetBothHalves() throws {
        let r = try fixture("duo-1113-in-land", seq: 3)
        let onboarding = plan(r, router: dualFacts { $0.onboarding = .start; $0.appChrome = OnboardingStep.start.showsShellChrome })
        #expect(onboarding.spanned)
        expectNarrow(onboarding, Want(app: true, keeper: false, bar: false, sheet: true, overlay: true, span: STSpanNarrow(left: false, right: true)),
                     "撑满 · 引导第 1 步")
        let paywall = plan(r, router: dualFacts { $0.appTopIsPaywall = true })
        #expect(paywall.spanned)
        #expect(paywall.spanNarrow == STSpanNarrow(left: false, right: true))
        #expect(paywall.appNarrow == true)
    }

    @Test("引导第 2 步（撑满、条在右格底下）：条按右格（371.5）算 ⇒ 窄")
    func onboardingBarInTheRightPaneIsNarrow() throws {
        let r = try fixture("duo-1113-in-land", seq: 3)
        let say = plan(r, router: dualFacts { $0.onboarding = .say; $0.appChrome = OnboardingStep.say.showsShellChrome })
        #expect(say.keeperBar.visible)
        #expect(say.barNarrow == true)
        #expect(say.spanNarrow == STSpanNarrow(left: false, right: true))
    }

    @Test("内屏竖着两格（上下都是 669 宽）、plain（669）、等保留区域：每一层都不窄")
    func portraitPlainAndWaitingAreNotNarrow() throws {
        expectNarrow(plan(try fixture("duo-1113-in-port", seq: 3), router: stackedFacts(), safeTop: 82), Self.noneNarrow, "内屏竖")
        let plainReadings = STPostureInputs(size: CGSize(width: 669, height: 951),
                                            safe: EdgeInsets(top: 82, leading: 0, bottom: 34, trailing: 0),
                                            barEdge: nil, divisions: [],
                                            occlusions: [STOcclusion(frame: CGRect(x: 525, y: 0, width: 144, height: 82), isActive: true)],
                                            sawHinge: true)
        expectNarrow(plan(plainReadings, router: singleFacts(), safeTop: 82), Self.noneNarrow, "plain")
        let waiting = plan(nil, router: singleFacts())
        #expect(waiting.waiting)
        expectNarrow(waiting, Self.noneNarrow, "等保留区域")
    }

    // MARK: - ③ 环境件

    private final class Box { var values: [String: Bool] = [:] }

    private struct Probe: View {
        let name: String
        let box: Box
        @Environment(\.stNarrow) private var narrow
        var body: some View {
            Color.clear.onChange(of: narrow, initial: true) { _, v in box.values[name] = v }
        }
    }

    private func spin(_ seconds: TimeInterval, _ window: UIWindow) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            window.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
    }

    private func read<V: View>(_ root: V, width: CGFloat = 402, _ box: Box) throws -> [String: Bool] {
        let window = try D3bHost.mount(root, size: CGSize(width: width, height: 700))
        defer { D3bHost.unmount(window) }
        spin(0.3, window)
        return box.values
    }

    @Test("壳写的环境件页面里读得到；撑满时两半各按各的，没撑满时两半原样读壳给的那一个")
    func paneEnvironmentReachesThePageAndTheHalves() throws {
        let box = Box()
        let spanned = VStack {
            Probe(name: "page", box: box)
            Probe(name: "left", box: box).modifier(STSpanHalfNarrow(half: .left))
            Probe(name: "right", box: box).modifier(STSpanHalfNarrow(half: .right))
        }
        .duoPane(.phone, narrow: true, span: STSpanNarrow(left: false, right: true))
        let v = try read(spanned, box)
        #expect(v["page"] == true)
        #expect(v["left"] == false)
        #expect(v["right"] == true)

        let box2 = Box()
        let plainPane = VStack {
            Probe(name: "page", box: box2)
            Probe(name: "left", box: box2).modifier(STSpanHalfNarrow(half: .left))
            Probe(name: "right", box: box2).modifier(STSpanHalfNarrow(half: .right))
        }
        .duoPane(.phone, narrow: true)
        let v2 = try read(plainPane, box2)
        #expect(v2["page"] == true && v2["left"] == true && v2["right"] == true)
    }

    // MARK: - ④ 普通 iPhone 的根（和合并前一样）

    @Test("普通 iPhone 的根：375 / 393 宽读到 true、402 宽读到 false；两半修饰符在手机上（没有撑满那一份）原样不动")
    func phoneRootReadsTheSameAsBefore() throws {
        for (width, want) in [(CGFloat(375), true), (393, true), (402, false)] {
            let box = Box()
            let root = VStack {
                Probe(name: "root", box: box)
                Probe(name: "half", box: box).modifier(STSpanHalfNarrow(half: .left))
            }
            .stNarrowRoot()
            let v = try read(root, width: width, box)
            if v["root"] != want { Issue.record("手机 \(width)：根上读到 \(String(describing: v["root"]))，期望 \(want)") }
            if v["half"] != want { Issue.record("手机 \(width)：两半修饰符读到 \(String(describing: v["half"]))，期望 \(want)") }
        }
    }
}
