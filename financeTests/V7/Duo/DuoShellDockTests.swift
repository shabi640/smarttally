//
//  DuoShellDockTests.swift
//  financeTests · iPhone Duo 适配 · 账本打不开时钉在掌柜条上面的去处条接进 Duo 壳（折叠屏第 ③ 轮；稿图 233 外屏 / 234 大屏，设计 R2-1 / R2-3 / R2-6）
//
//   · 摆法表（`DuoShellPlan.restoreDock` / `dockReserveApp` / `dockReserveKeeper`）：
//       一格（外屏 / 分屏 / plain）：App 根页和掌柜根页都摆，条上面 14（`dockGap`），左右 = 那一格的页边距，两个 reserve 都 61；
//       两格（横着 / 竖着）：只在掌柜格（稿图 234，所有者点头「只在左格」），App 格底下不多留（`dockReserveApp == 0`）；
//     不降级 / 引导里 / 键盘起来 / 子页（一格）/ 条不露（订阅页撑满）⇒ `.hidden`、两个 reserve 0。
//   · `DuoRouterFacts.appStackEmpty`：一格 = 当前频道那一栈是空的（同手机 `RestoreDock.isShown` 的「当前频道在根页」）。
//
//  期望都是手算的（算式写在旁边），照抄；算出来不一样就是摆法表有问题，不改期望。矩形写成 (x, y, w, h)，场景坐标。
//  条的框照 `DuoShell2Tests`：摆字的条（掌柜根页 / 两格掌柜格）离底 24 + 12，别的条离底 24。
//

import Testing
import Foundation
import CoreGraphics
import SwiftUI
@testable import finance

@MainActor
@Suite("D4c · 去处条接进 Duo 壳（摆法 / 底下多留 / 路由事实）")
struct DuoShellDockTests {

    // MARK: - 小工具

    private func fixture(_ name: String, seq: Int, scene: String? = nil) throws -> STPostureInputs {
        let rs = try DuoFixtures.load(name)
        return try DuoFixtures.at(rs, seq: seq, scene: scene).inputs
    }

    private func plan(_ r: STPostureInputs, router: DuoRouterFacts, safeTop: CGFloat = 0, bottomSafe: CGFloat = 34,
                      keyboardTop: CGFloat? = nil, pageSheetsOpen: Bool = false, english: Bool = false,
                      degraded: Bool = true) -> DuoShellPlan {
        DuoShellPlan.make(DuoShellPlanInputs(posture: STPostureRules.posture(r), readings: r, safeTop: safeTop, bottomSafe: bottomSafe,
                                             keyboardTop: keyboardTop, router: router, pageSheetsOpen: pageSheetsOpen,
                                             english: english, appToolCount: 0, degraded: degraded))
    }

    private func singleFacts(channel: STChannel = .street, _ tweak: (inout DuoRouterFacts) -> Void = { _ in }) -> DuoRouterFacts {
        var f = DuoRouterFacts()
        f.arrangement = .single
        f.channel = channel
        tweak(&f)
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

    private func rectIs(_ got: CGRect, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ label: String) {
        if let d = DuoCompare.rect(got, CGRect(x: x, y: y, width: w, height: h), label) { Issue.record("\(d)") }
    }

    private func numIs(_ got: CGFloat, _ want: CGFloat, _ label: String) {
        if !DuoCompare.same(got, want) { Issue.record("\(label)：得到 \(got)，期望 \(want)") }
    }

    private func flagIs(_ got: Bool, _ want: Bool, _ label: String) {
        if got != want { Issue.record("\(label)：得到 \(got)，期望 \(want)") }
    }

    /// 摆着的去处条：露着、点得到、读屏读得到。
    private func dockIs(_ p: DuoShellPlan, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat,
                        app: CGFloat, keeper: CGFloat, _ label: String) {
        rectIs(p.restoreDock.frame, x, y, w, h, "\(label).去处条的框")
        flagIs(p.restoreDock.visible, true, "\(label).visible")
        flagIs(p.restoreDock.interactive, true, "\(label).interactive")
        flagIs(p.restoreDock.accessible, true, "\(label).accessible")
        numIs(p.dockReserveApp, app, "\(label).dockReserveApp")
        numIs(p.dockReserveKeeper, keeper, "\(label).dockReserveKeeper")
    }

    /// 没摆：`.hidden`、两个 reserve 都是 0。
    private func noDock(_ p: DuoShellPlan, _ label: String) {
        #expect(p.restoreDock == DuoLayer.hidden, "没摆")
        numIs(p.dockReserveApp, 0, "\(label).dockReserveApp")
        numIs(p.dockReserveKeeper, 0, "\(label).dockReserveKeeper")
    }

    // MARK: - 一格：外屏（稿图 233）

    /// 外屏 (0, 0, 382, 678)，页边距 左 16 右 12（Duo 一格带条）。掌柜根页：条 (14, 588, 356, 54)，去处条下沿 = 588 − 14 = 574（稿图 233：去处条 521–574），
    /// 框 = 格顶到 574，x = 16、宽 = 382 − 16 − 12 = 354（右缘 370 = 条的右缘 14 + 356）。
    @Test func outerScreenKeeperRootPinsTheDockFourteenAboveTheBar() throws {
        let r = try fixture("duo-1113-out-kb", seq: 3)
        let p = plan(r, router: singleFacts(channel: .keeper))
        rectIs(p.keeperBar.frame, 14, 588, 356, 54, "掌柜条")
        dockIs(p, 16, 0, 354, 574, app: 61, keeper: 61, "外屏掌柜根页")
        // 英文：框只看条，不看字多长（折两行就往上长、下沿不动，那是去处条自己的事）
        dockIs(plan(r, router: singleFacts(channel: .keeper), english: true), 16, 0, 354, 574, app: 61, keeper: 61, "外屏掌柜根页英文")
    }

    /// 街区 / 告示 / 账本的根页：条不抬（条 (14, 600, 356, 54)），去处条下沿 = 600 − 14 = 586；App 根页底下和掌柜对话底下都多留 61。
    @Test func outerScreenChannelRootsPinTheDockToo() throws {
        let r = try fixture("duo-1113-out-kb", seq: 3)
        for channel in [STChannel.street, .board, .ledger] {
            let p = plan(r, router: singleFacts(channel: channel) { $0.mainChannel = channel })
            rectIs(p.keeperBar.frame, 14, 600, 356, 54, "\(channel) 掌柜条")
            dockIs(p, 16, 0, 354, 586, app: 61, keeper: 61, "外屏 \(channel) 根页")
        }
    }

    @Test func outerScreenShowsNoDockWhenNothingIsWrongOrWhenItShouldStepAside() throws {
        let r = try fixture("duo-1113-out-kb", seq: 3)
        // 没降级：不摆、不多留
        noDock(plan(r, router: singleFacts(channel: .keeper), degraded: false), "没降级")
        // 键盘起来：收起、reserve 回 0（同手机：这条不浮、直接让位）
        noDock(plan(r, router: singleFacts(channel: .keeper), keyboardTop: 374), "键盘起来")
        // 引导里（不管哪一步）：不摆
        noDock(plan(r, router: singleFacts(channel: .street) { $0.onboarding = .say }), "引导里")
        // 子页（带返回头，条不露）：不摆
        noDock(plan(r, router: singleFacts(channel: .keeper) { $0.keeperStackEmpty = false; $0.appChrome = false; $0.appStackEmpty = false }), "掌柜频道子页")
        // 25「另一条街」那种长得像根页的子页（条还露着、栈不空）：同手机 `path(for: channel).isEmpty` 不摆
        noDock(plan(r, router: singleFacts(channel: .street) { $0.appChrome = true; $0.appStackEmpty = false }), "栈不空的根页样子")
        // 条不露：不摆
        noDock(plan(r, router: singleFacts(channel: .keeper) { $0.appChrome = false }), "条不露")
    }

    // MARK: - 一格：分屏与 plain

    /// 分屏左：格 (84, 0, 371.5, 669)，竖条在左 ⇒ 页边距 左 12 右 16（kit.css 1647）；分屏右：格 (13.5, 0, 371.5, 669)，页边距 左 16 右 12。
    /// 掌柜根页的条在 579（669 − 24 − 12 − 54），去处条下沿 565。
    @Test func splitPanesPinTheDockWithTheirOwnMargins() throws {
        let left = plan(try fixture("duo-1113-split-kb", seq: 8, scene: "0E7DBEB0"), router: singleFacts(channel: .keeper))
        // x = 84 + 12 = 96，宽 = 371.5 − 12 − 16 = 343.5
        dockIs(left, 96, 0, 343.5, 565, app: 61, keeper: 61, "分屏左")
        let right = plan(try fixture("duo-1113-split-kb", seq: 8, scene: "535B8A22"), router: singleFacts(channel: .keeper))
        // x = 13.5 + 16 = 29.5，宽 = 371.5 − 16 − 12 = 343.5
        dockIs(right, 29.5, 0, 343.5, 565, app: 61, keeper: 61, "分屏右")
    }

    /// plain（669 × 951，格里自己画竖栏）：页边距 左 16 右 62（让竖栏）；街区根页条 873，去处条下沿 859。
    @Test func plainPinsTheDockLeavingRoomForTheSpine() {
        let plainReadings = STPostureInputs(size: CGSize(width: 669, height: 951),
                                            safe: EdgeInsets(top: 82, leading: 0, bottom: 34, trailing: 0),
                                            barEdge: nil, divisions: [],
                                            occlusions: [STOcclusion(frame: CGRect(x: 525, y: 0, width: 144, height: 82), isActive: true)],
                                            sawHinge: true)
        let street = plan(plainReadings, router: singleFacts(channel: .street), safeTop: 82)
        // x = 16，宽 = 669 − 16 − 62 = 591，高 = 859
        dockIs(street, 16, 0, 591, 859, app: 61, keeper: 61, "plain 街区")
        // 掌柜根页：条 861，下沿 847
        dockIs(plan(plainReadings, router: singleFacts(channel: .keeper), safeTop: 82), 16, 0, 591, 847, app: 61, keeper: 61, "plain 掌柜")
    }

    // MARK: - 两格：只在掌柜格（稿图 234）

    /// 内屏横：掌柜格 (0, 0, 455.5, 669)，页边距 左 16 右 16；条 (14, 579, 425.5, 54)，去处条下沿 565；x = 16，宽 = 455.5 − 32 = 423.5（右缘 439.5 = 条的右缘）。
    /// App 格（右格）没有去处条、底下也不多留。
    @Test func dualLandscapePinsTheDockOnlyOverTheKeeperPane() throws {
        let r = try fixture("duo-1113-in-land", seq: 3)
        let p = plan(r, router: dualFacts())
        rectIs(p.keeperBar.frame, 14, 579, 425.5, 54, "掌柜条")
        dockIs(p, 16, 0, 423.5, 565, app: 0, keeper: 61, "内屏横")
        // 两格里 App 格换到告示 / 账本的根页：照旧只在左格
        dockIs(plan(r, router: dualFacts { $0.mainChannel = .board }), 16, 0, 423.5, 565, app: 0, keeper: 61, "内屏横·告示")
        // 掌柜层压在 App 格上（掌柜对话仍在左格、条仍在）：去处条照旧
        dockIs(plan(r, router: dualFacts { $0.keeperLayerShown = true; $0.keeperStackEmpty = false; $0.appChrome = false }),
               16, 0, 423.5, 565, app: 0, keeper: 61, "掌柜层开着")
    }

    @Test func dualLandscapeShowsNoDockWhereTheBarIsNotUnderTheKeeperPane() throws {
        let r = try fixture("duo-1113-in-land", seq: 3)
        noDock(plan(r, router: dualFacts(), degraded: false), "没降级")
        noDock(plan(r, router: dualFacts(), keyboardTop: 405), "键盘起来")
        // 撑满（订阅页）：条藏起、掌柜对话收起
        noDock(plan(r, router: dualFacts { $0.appTopIsPaywall = true; $0.appChrome = false }), "订阅页")
        // 引导里：撑满（条在 App 格底下）、请来看答案（条在掌柜格底下）都不摆（同手机：引导里不摆）
        noDock(plan(r, router: dualFacts { $0.onboarding = .say }), "引导第 2 步")
        noDock(plan(r, router: dualFacts { $0.onboarding = .say; $0.onboardingKeeperPeek = true }), "引导里请来看答案")
        noDock(plan(r, router: dualFacts { $0.onboarding = .start; $0.appChrome = false }), "引导第 1 步")
    }

    /// 内屏竖：下格 (0, 495.5, 669, 455.5)，页边距 左 16 右 16；条 (14, 861, 639, 54)，去处条下沿 847；框 = 下格顶 495.5 到 847，x = 16、宽 = 669 − 32 = 637。
    /// 竖着没画稿图，同横着的规矩：只在掌柜格（下格），上格不摆、底下不多留。
    @Test func stackedPortraitPinsTheDockOnlyOverTheKeeperPane() throws {
        let r = try fixture("duo-1113-in-port", seq: 3)
        let p = plan(r, router: dualFacts(), safeTop: 82)
        rectIs(p.keeperBar.frame, 14, 861, 639, 54, "掌柜条")
        dockIs(p, 16, 495.5, 637, 351.5, app: 0, keeper: 61, "内屏竖")
        // 撑满（覆盖层 / 页面自带弹层开着）：掌柜条藏起 ⇒ 不摆
        noDock(plan(r, router: dualFacts { $0.overlayShown = true }, safeTop: 82), "覆盖层撑满")
        noDock(plan(r, router: dualFacts(), safeTop: 82, pageSheetsOpen: true), "页面弹层撑满")
        noDock(plan(r, router: dualFacts(), safeTop: 82, keyboardTop: 601), "键盘起来")
        noDock(plan(r, router: dualFacts(), safeTop: 82, degraded: false), "没降级")
    }

    // MARK: - 默认值 / waiting

    @Test func defaultsAndWaitingShowNoDock() throws {
        // 输入里 `degraded` 默认 false（别的调用点不用改）
        let land = try fixture("duo-1113-in-land", seq: 3)
        let plain = DuoShellPlan.make(DuoShellPlanInputs(posture: STPostureRules.posture(land), readings: land, safeTop: 0, bottomSafe: 34,
                                                         router: dualFacts()))
        noDock(plain, "不带 degraded")
        // 等保留区域：什么都不摆
        let waiting = DuoShellPlan.make(DuoShellPlanInputs(posture: nil, readings: land, safeTop: 0, bottomSafe: 34, degraded: true))
        noDock(waiting, "waiting")
        // 常数：下沿离条上沿 14（手机 16），去处条自己的高 53、多留 61 都是手机那一份
        numIs(DuoShellPlan.dockGap, 14, "dockGap")
        numIs(RestoreDock.reserve, 61, "RestoreDock.reserve")
        numIs(RestoreDock.height, 53, "RestoreDock.height")
    }

    // MARK: - 路由事实：appStackEmpty

    @Test func appStackEmptyFollowsTheStackOfTheChannelOnShow() {
        // 一格：当前频道那一栈
        let street = AppRouter(channel: .street)
        #expect(DuoRouterFacts.read(street).appStackEmpty)
        street.push(.items)
        #expect(!DuoRouterFacts.read(street).appStackEmpty)
        street.popToRoot()
        #expect(DuoRouterFacts.read(street).appStackEmpty)
        // 别的频道的栈不算：街区压着页、人在告示根页 ⇒ 空
        let board = AppRouter(channel: .street)
        board.push(.items)
        board.go(.board)
        #expect(DuoRouterFacts.read(board).appStackEmpty)
        // 两格：App 格显示的那一栈（和 `appChrome` 看的同一栈）
        let dual = AppRouter(channel: .street)
        dual.setArrangement(.dual)
        #expect(DuoRouterFacts.read(dual).appStackEmpty)
        dual.push(.items)
        #expect(!DuoRouterFacts.read(dual).appStackEmpty)
    }
}
