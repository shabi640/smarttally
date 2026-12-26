//
//  DuoShell2Tests.swift
//  financeTests · iPhone Duo 适配 · Duo 壳跟上手机壳的三样（2026-11-24，分支 `v7/duo-shell2`）
//
//   A 「内容由 AI 生成」那行小字（摆法表的 `aiLabel`；所有者 2026-11-24 定：所有地区都加，Duo 上先按建议 A 摆）
//     · 一格（外屏 / 分屏 / plain）：只在掌柜频道根页摆，条抬高 12（Duo 自己的 `aiBarLift`，稿图 233 / 234：2026-12 照设计从 8 改成 12）；两格（横着 / 竖着）：掌柜条在掌柜格底下、掌柜对话露着时一直摆；
//     · 引导期间（条在 App 格底下）、撑满条藏起、条不可见、一格的子页：不摆、条不抬；
//     · 键盘起来时条的底边离键盘顶 = max(12 + 12, 5 + 16) = 24（稿图 179），字的行盒底不压进键盘；foot 摆字时长高 12（92 → 104）、底边仍贴格底（没键盘时）。
//   B 横着撑满两格只在「App 格此刻显示的就是引导那一页」时（`DuoShellPlan.spans` / `appShowsOnboardingPage`）：
//     引导里压进来的页、换到告示 / 账本频道的根页不撑满（掌柜对话仍收起、左格只铺页底色）；竖着、一格不动。
//   C `DuoRouterFacts.streetStackEmpty`（B 要的那一份新事实）。
//
//  期望都是手算的（算式写在旁边），照抄；算出来不一样就是摆法表有问题，不改期望。矩形写成 (x, y, w, h)，场景坐标。
//  读数用 D1 的夹具（`DuoFixtures`）：外屏 `duo-1113-out-kb` · 内屏横 `duo-1113-in-land` · 内屏竖 `duo-1113-in-port` · 分屏 `duo-1113-split-kb`。
//

import Testing
import Foundation
import CoreGraphics
import SwiftUI
@testable import finance

@MainActor
@Suite("D4b · Duo 壳跟上手机壳（AI 小字 / 引导撑满 / 降级折行）")
struct DuoShell2Tests {

    // MARK: - 小工具

    private func fixture(_ name: String, seq: Int, scene: String? = nil) throws -> STPostureInputs {
        let rs = try DuoFixtures.load(name)
        return try DuoFixtures.at(rs, seq: seq, scene: scene).inputs
    }

    private func plan(_ r: STPostureInputs, router: DuoRouterFacts, safeTop: CGFloat = 0, bottomSafe: CGFloat = 34,
                      keyboardTop: CGFloat? = nil, pageSheetsOpen: Bool = false, english: Bool = false) -> DuoShellPlan {
        DuoShellPlan.make(DuoShellPlanInputs(posture: STPostureRules.posture(r), readings: r, safeTop: safeTop, bottomSafe: bottomSafe,
                                             keyboardTop: keyboardTop, router: router, pageSheetsOpen: pageSheetsOpen,
                                             english: english, appToolCount: 0))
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

    private func hiddenIs(_ l: DuoLayer, _ label: String) {
        flagIs(l.visible, false, "\(label).visible")
        flagIs(l.interactive, false, "\(label).interactive")
        flagIs(l.accessible, false, "\(label).accessible")
    }

    /// 摆着的字：露着、读屏读得到、不接点击（字的那一小块不该抢条下面的点击）。
    private func labelIs(_ p: DuoShellPlan, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ label: String) {
        rectIs(p.aiLabel.frame, x, y, w, h, "\(label).字的框")
        flagIs(p.aiLabel.visible, true, "\(label).字.visible")
        flagIs(p.aiLabel.interactive, false, "\(label).字.interactive")
        flagIs(p.aiLabel.accessible, true, "\(label).字.accessible")
    }

    private func stack(_ p: DuoShellPlan, _ ch: STChannel) -> DuoLayer {
        p.appStacks[ch] ?? .hidden
    }

    private func rawRoute() -> STRoute { .shopPay(shopID: nil, draft: nil) }

    // MARK: - A1 一格：外屏

    /// 外屏（strip）掌柜频道根页：格 (0, 0, 382, 678)（= 466 − 条 84），条规格 左 14 右 12 离底 24 高 54（Duo.keeperBar）。
    @Test func outerScreenKeeperChannelRootShowsTheLabel() throws {
        let r = try fixture("duo-1113-out-kb", seq: 3)
        let p = plan(r, router: singleFacts(channel: .keeper))
        // 条顶 = 678 − 24 − 12（抬高）− 54 = 588（稿图 233：条 588–642）；宽 = 382 − 14 − 12 = 356
        rectIs(p.keeperBar.frame, 14, 588, 356, 54, "掌柜条")
        // 字的框：顶 = 条底 642 + 硬影 5 = 647（稿图 233：字 647–663）；宽 = 条宽 356；高 = 行盒 16（10 × 1.6）
        labelIs(p, 14, 647, 356, 16, "外屏掌柜频道")
        // foot 高 = 92 + 12 = 104，顶 = 588 − (104 − (24 + 12) − 54 = 14) = 574，底 = 678 = 格底（稿图 233：页底色 574–678）
        rectIs(p.foot.frame, 0, 574, 382, 104, "foot")
        numIs(p.barMetrics.footHeight, 104, "barMetrics.footHeight")
        numIs(p.appMetrics.footHeight, 92, "appMetrics.footHeight 不跟着长")
        numIs(p.keeperMetrics.footHeight, 92, "keeperMetrics.footHeight 不跟着长")
        // 条底四格不动
        rectIs(p.railTabs.frame, 400, 372, 48, 272, "四格")
    }

    @Test func outerScreenOtherChannelsAndSubpagesShowNothing() throws {
        let r = try fixture("duo-1113-out-kb", seq: 3)
        // 街区：不摆、条不抬（条顶 = 678 − 24 − 54 = 600）
        let street = plan(r, router: singleFacts(channel: .street))
        hiddenIs(street.aiLabel, "街区")
        rectIs(street.keeperBar.frame, 14, 600, 356, 54, "街区掌柜条")
        // 掌柜频道、压着页（子页，条本来就不摆）：不摆
        let pushed = plan(r, router: singleFacts(channel: .keeper) { $0.keeperStackEmpty = false; $0.appChrome = false })
        hiddenIs(pushed.aiLabel, "掌柜频道子页")
        hiddenIs(pushed.keeperBar, "掌柜频道子页的条")
        // 掌柜频道根页但条不露（appChrome 假）：不摆、条不抬（条顶 600）
        let barHidden = plan(r, router: singleFacts(channel: .keeper) { $0.appChrome = false })
        hiddenIs(barHidden.aiLabel, "条不露")
        rectIs(barHidden.keeperBar.frame, 14, 600, 356, 54, "条不露时的框")
    }

    /// 键盘起来：条底边 = 键盘顶 − 24（稿图 179），字的行盒底在键盘顶上面 3（不压进去）。
    @Test func outerScreenKeyboardKeepsTheLabelAboveIt() throws {
        let r = try fixture("duo-1113-out-kb", seq: 5)
        let p = plan(r, router: singleFacts(channel: .keeper), keyboardTop: 374)
        // rest = 678 − 24 − 12 = 642；条底 = min(642, 374 − max(12 + 12, 5 + 16) = 350) = 350；条顶 = 350 − 54 = 296
        rectIs(p.keeperBar.frame, 14, 296, 356, 54, "掌柜条")
        // 字顶 = 350 + 5 = 355，字底 = 355 + 16 = 371，在键盘顶 374 上面 3
        labelIs(p, 14, 355, 356, 16, "外屏键盘")
        numIs(p.aiLabel.frame.maxY, 371, "字的行盒底在键盘顶上面 3")
        // foot 顶 = 296 − 14 = 282；底 = 282 + 104 = 386，在键盘顶 374 下面（盖得住）
        rectIs(p.foot.frame, 0, 282, 382, 104, "foot")
        // 四格底边跟键盘走（不变）：顶 = 374 − 272 = 102 < 方钮起点 ⇒ 收起
        rectIs(p.railTabs.frame, 400, 102, 48, 272, "四格")
        flagIs(p.railTabs.visible, false, "四格.visible")
    }

    // MARK: - A2 一格：分屏与 plain

    @Test func splitPanesShowTheLabelOnTheKeeperChannelRoot() throws {
        // 分屏左：格 (84, 0, 371.5, 669)，条规格 左 12 右 14（竖条在左，kit.css 1262）
        let left = plan(try fixture("duo-1113-split-kb", seq: 8, scene: "0E7DBEB0"), router: singleFacts(channel: .keeper))
        // 条顶 = 669 − 24 − 12 − 54 = 579，x = 84 + 12 = 96，宽 = 371.5 − 12 − 14 = 345.5；字顶 = 579 + 54 + 5 = 638
        rectIs(left.keeperBar.frame, 96, 579, 345.5, 54, "分屏左掌柜条")
        labelIs(left, 96, 638, 345.5, 16, "分屏左")
        // 分屏右：格 (13.5, 0, 371.5, 669)，条规格 左 14 右 12：x = 13.5 + 14 = 27.5，宽 = 371.5 − 14 − 12 = 345.5
        let right = plan(try fixture("duo-1113-split-kb", seq: 8, scene: "535B8A22"), router: singleFacts(channel: .keeper))
        rectIs(right.keeperBar.frame, 27.5, 579, 345.5, 54, "分屏右掌柜条")
        labelIs(right, 27.5, 638, 345.5, 16, "分屏右")
    }

    @Test func plainShowsTheLabelOnTheKeeperChannelRoot() {
        let plain = STPostureInputs(size: CGSize(width: 669, height: 951),
                                    safe: EdgeInsets(top: 82, leading: 0, bottom: 34, trailing: 0),
                                    barEdge: nil, divisions: [],
                                    occlusions: [STOcclusion(frame: CGRect(x: 525, y: 0, width: 144, height: 82), isActive: true)],
                                    sawHinge: true)
        let p = plan(plain, router: singleFacts(channel: .keeper), safeTop: 82)
        // 条顶 = 951 − 24 − 12 − 54 = 861（稿图 165：条 861–915），宽 = 669 − 14 − 12 = 643；字顶 = 861 + 54 + 5 = 920（稿图 165：字 920–936）
        rectIs(p.keeperBar.frame, 14, 861, 643, 54, "plain 掌柜条")
        labelIs(p, 14, 920, 643, 16, "plain")
        // 街区：不摆、条顶 = 951 − 24 − 54 = 873
        let street = plan(plain, router: singleFacts(channel: .street), safeTop: 82)
        hiddenIs(street.aiLabel, "plain 街区")
        rectIs(street.keeperBar.frame, 14, 873, 643, 54, "plain 街区的条")
    }

    // MARK: - A3 两格：横着

    @Test func dualLandscapeShowsTheLabelUnderTheKeeperBar() throws {
        let r = try fixture("duo-1113-in-land", seq: 3)
        let p = plan(r, router: dualFacts())
        // 掌柜格 (0, 0, 455.5, 669)，条规格 左 14 右 16：宽 = 455.5 − 30 = 425.5；条顶 = 669 − 24 − 12 − 54 = 579；字顶 = 579 + 54 + 5 = 638
        rectIs(p.keeperBar.frame, 14, 579, 425.5, 54, "掌柜条")
        labelIs(p, 14, 638, 425.5, 16, "内屏横")
        // 字的行盒底 654 在格底 669 里面
        numIs(p.aiLabel.frame.maxY, 654, "字的行盒底")
        // 掌柜对话在左格，不受影响
        rectIs(p.keeperHome.frame, 0, 0, 455.5, 669, "掌柜对话")
        // 英文：字的框一样（框只看条，不看字多长）
        labelIs(plan(r, router: dualFacts(), english: true), 14, 638, 425.5, 16, "内屏横英文")
    }

    @Test func dualLandscapeKeepsTheLabelWhileTheKeeperLayerOrConfirmSheetIsOpen() throws {
        let r = try fixture("duo-1113-in-land", seq: 3)
        // 掌柜层压在 App 格上：掌柜对话仍在左格、条仍在 ⇒ 字照摆
        let layer = plan(r, router: dualFacts { $0.keeperLayerShown = true; $0.keeperStackEmpty = false; $0.appChrome = false })
        labelIs(layer, 14, 638, 425.5, 16, "掌柜层开着")
        // 掌柜的确认小票开在掌柜格：条和对话都还在 ⇒ 字照摆（弹层宿主在它们上面）
        let confirm = plan(r, router: dualFacts { $0.sheetActive = true; $0.sheetPane = .keeper })
        labelIs(confirm, 14, 638, 425.5, 16, "掌柜格弹层")
    }

    @Test func dualLandscapeKeyboardKeepsTheLabelAboveIt() throws {
        let r = try fixture("duo-1113-in-land", seq: 3)
        let p = plan(r, router: dualFacts(), keyboardTop: 405)
        // 条底 = min(669 − 24 − 12 = 633, 405 − 24 = 381) = 381；条顶 = 381 − 54 = 327；字顶 = 381 + 5 = 386；字底 = 402，在键盘顶 405 上面 3
        rectIs(p.keeperBar.frame, 14, 327, 425.5, 54, "掌柜条")
        labelIs(p, 14, 386, 425.5, 16, "内屏横键盘")
        numIs(p.aiLabel.frame.maxY, 402, "字的行盒底在键盘顶上面 3")
        // 键盘很低（顶在格底下很远）时条不往下掉：条底 = min(633, 1000 − 24) = 633
        let far = plan(r, router: dualFacts(), keyboardTop: 1000)
        rectIs(far.keeperBar.frame, 14, 579, 425.5, 54, "键盘很低时的条")
    }

    @Test func dualLandscapeShowsNoLabelWhereTheBarIsNotUnderTheKeeperPane() throws {
        let r = try fixture("duo-1113-in-land", seq: 3)
        // 撑满（订阅页）：条藏起、不抬（条顶 = 669 − 24 − 54 = 591）、不摆
        let paywall = plan(r, router: dualFacts { $0.appTopIsPaywall = true; $0.appChrome = false })
        hiddenIs(paywall.aiLabel, "订阅页")
        hiddenIs(paywall.keeperBar, "订阅页的条")
        rectIs(paywall.keeperBar.frame, 14, 591, 425.5, 54, "订阅页时条的框不抬")
        // 引导第 2 步根页：条在 App 格底下（引导期间）：不摆、不抬（条顶 591，x = 495.5 + 14 = 509.5，宽 = 371.5 − 26 = 345.5）
        let say = plan(r, router: dualFacts { $0.onboarding = .say })
        hiddenIs(say.aiLabel, "引导第 2 步")
        rectIs(say.keeperBar.frame, 509.5, 591, 345.5, 54, "引导第 2 步的条不抬")
        // 引导第 1 步：条不露：不摆
        let start = plan(r, router: dualFacts { $0.onboarding = .start; $0.appChrome = false })
        hiddenIs(start.aiLabel, "引导第 1 步")
        // 引导里压进了进店页：条不露：不摆
        let pushed = plan(r, router: dualFacts { $0.onboarding = .say; $0.streetStackEmpty = false; $0.appChrome = false })
        hiddenIs(pushed.aiLabel, "引导里压进进店页")
    }

    // MARK: - A4 两格：竖着

    @Test func stackedPortraitShowsTheLabelUnderTheKeeperBar() throws {
        let r = try fixture("duo-1113-in-port", seq: 3)
        let p = plan(r, router: dualFacts(), safeTop: 82)
        // 下格 (0, 495.5, 669, 455.5)，条规格 左 14 右 16：宽 = 669 − 30 = 639；条顶 = 951 − 24 − 12 − 54 = 861；字顶 = 861 + 54 + 5 = 920
        rectIs(p.keeperBar.frame, 14, 861, 639, 54, "掌柜条")
        labelIs(p, 14, 920, 639, 16, "内屏竖")
        numIs(p.aiLabel.frame.maxY, 936, "字的行盒底在屏底 951 里面")
    }

    @Test func stackedPortraitKeyboardKeepsTheLabelAboveIt() throws {
        let r = try fixture("duo-1113-in-port", seq: 3)
        let p = plan(r, router: dualFacts(), safeTop: 82, keyboardTop: 601)
        // 条底 = min(951 − 36 = 915, 601 − 24 = 577) = 577；条顶 = 523；字顶 = 582；字底 = 598，在键盘顶 601 上面 3
        rectIs(p.keeperBar.frame, 14, 523, 639, 54, "掌柜条")
        labelIs(p, 14, 582, 639, 16, "内屏竖键盘")
        numIs(p.aiLabel.frame.maxY, 598, "字的行盒底在键盘顶上面 3")
    }

    @Test func stackedPortraitShowsNoLabelWhenExpanded() throws {
        let r = try fixture("duo-1113-in-port", seq: 3)
        // 撑满（覆盖层）：条藏起、不抬（条顶 = 951 − 24 − 54 = 873）、不摆
        let overlay = plan(r, router: dualFacts { $0.overlayShown = true }, safeTop: 82)
        hiddenIs(overlay.aiLabel, "覆盖层")
        hiddenIs(overlay.keeperBar, "覆盖层的条")
        rectIs(overlay.keeperBar.frame, 14, 873, 639, 54, "撑满时条的框不抬")
        // 引导第 2 步：条在整块屏底下（宽 = 669 − 14 − 12 = 643）：不摆、不抬
        let say = plan(r, router: dualFacts { $0.onboarding = .say }, safeTop: 82)
        hiddenIs(say.aiLabel, "竖着引导第 2 步")
        rectIs(say.keeperBar.frame, 14, 873, 643, 54, "竖着引导第 2 步的条不抬")
    }

    // MARK: - A5 通用

    @Test func waitingAndTheKeyboardMathStayConsistent() throws {
        let land = try fixture("duo-1113-in-land", seq: 3)
        let waiting = DuoShellPlan.make(DuoShellPlanInputs(posture: nil, readings: land, safeTop: 0, bottomSafe: 34))
        #expect(waiting.aiLabel == DuoLayer.hidden)
        #expect(!waiting.keeperWithdrawn)
        // 两个常数的算式：离键盘顶 = max(12 + 12, 5 + 16) = 24（稿图 179：条离键盘 24）；不摆字 = 12
        numIs(DuoShellPlan.keyboardClearance(labeled: true), 24, "摆字时离键盘顶")
        numIs(DuoShellPlan.keyboardClearance(labeled: false), 12, "不摆字时离键盘顶")
        numIs(DuoShellPlan.barLift(labeled: true), 12, "抬高")
        numIs(DuoShellPlan.barLift(labeled: false), 0, "不抬")
        numIs(KeeperAILabel.barLift, 8, "手机读的抬高一字不动")
        // 字的行盒底永远不压进键盘：几种键盘顶、几种格底各验一遍（条底 = min(格底 − 24 − 12, 键盘顶 − 24)，字底 = 条底 + 5 + 16）
        let spec = STPaneMetrics.Duo.keeperBarInKeeperPane
        for pane in [CGRect(x: 0, y: 0, width: 455.5, height: 669), CGRect(x: 0, y: 495.5, width: 669, height: 455.5)] {
            for keyboard in [CGFloat(300), 374, 405, 601, 700, 1200] {
                let bar = DuoShellPlan.barFrame(pane: pane, spec: spec, keyboardTop: keyboard, labeled: true)
                let label = DuoShellPlan.aiLabelFrame(bar: bar)
                if label.maxY > min(keyboard, pane.maxY) + 0.001 {
                    Issue.record("格底 \(pane.maxY)、键盘顶 \(keyboard)：字的行盒底 \(label.maxY) 压进了键盘或超出格底")
                }
                numIs(label.minY, bar.maxY + 5, "字顶 = 条底 + 硬影")
                numIs(label.height, 16, "字的行高")
            }
        }
    }

    /// 不摆字时 `barFrame` / `footFrame` 和以前逐数一样（`labeled` 默认 false）；摆字时 foot 长高 12（92 → 104）、没键盘时底边仍贴格底。
    @Test func unlabeledFramesAreTheOldOnesAndTheLabeledFootGrowsByTwelveAndStaysOnThePaneBottom() {
        let pane = CGRect(x: 0, y: 0, width: 455.5, height: 669)
        let spec = STPaneMetrics.Duo.keeperBarInKeeperPane
        let metrics = STPaneMetrics.duo(kind: .keeper, topBar: 0, rail: nil, compactHeight: true)
        let plainBar = DuoShellPlan.barFrame(pane: pane, spec: spec, keyboardTop: nil)
        rectIs(plainBar, 14, 591, 425.5, 54, "不摆字的条")                                   // 669 − 24 − 54
        let keyboardBar = DuoShellPlan.barFrame(pane: pane, spec: spec, keyboardTop: 405)
        rectIs(keyboardBar, 14, 339, 425.5, 54, "不摆字、键盘起来的条")                      // 405 − 12 − 54
        let plainFoot = DuoShellPlan.footFrame(bar: plainBar, pane: pane, metrics: metrics)
        let labeledBar = DuoShellPlan.barFrame(pane: pane, spec: spec, keyboardTop: nil, labeled: true)
        rectIs(labeledBar, 14, 579, 425.5, 54, "摆字的条")                                    // 669 − 24 − 12 − 54
        let labeledMetrics = DuoShellPlan.footMetrics(metrics, labeled: true)
        numIs(labeledMetrics.footHeight, 104, "摆字时页底色高")                              // 92 + 12
        numIs(DuoShellPlan.footMetrics(metrics, labeled: false).footHeight, 92, "不摆字时页底色高")
        let labeledFoot = DuoShellPlan.footFrame(bar: labeledBar, pane: pane, metrics: labeledMetrics, labeled: true)
        rectIs(plainFoot, 0, 577, 455.5, 92, "不摆字的 foot")                                // 591 − (92 − 24 − 54 = 14)
        rectIs(labeledFoot, 0, 565, 455.5, 104, "摆字的 foot")                               // 579 − (104 − 36 − 54 = 14)，高 104
        numIs(labeledFoot.maxY, pane.maxY, "摆字时 foot 的底边仍在格底")
    }

    /// 一格的判据和手机 `KeeperAILabel.isShown(router)` 同口径：同一个路由，手机说摆、Duo 一格就摆；手机说不摆、Duo 一格就不摆。
    @Test func singlePaneRuleAgreesWithThePhoneRule() throws {
        let out = try fixture("duo-1113-out-kb", seq: 3)
        var routers: [AppRouter] = []
        for ch in [STChannel.keeper, .street, .board, .ledger] { routers.append(AppRouter(channel: ch)) }
        let pushedKeeper = AppRouter(channel: .keeper)
        pushedKeeper.push(.history)
        routers.append(pushedKeeper)
        let pushedStreet = AppRouter(channel: .street)
        pushedStreet.push(.history)
        routers.append(pushedStreet)
        for router in routers {
            let p = plan(out, router: DuoRouterFacts.read(router))
            flagIs(p.aiLabel.visible, KeeperAILabel.isShown(router), "频道 \(router.channel) 栈 \(router.path.count)")
        }
    }

    // MARK: - B1 横着：撑满只在 App 格显示的就是引导那一页时

    @Test func onboardingRootPageStillSpansBothPanes() throws {
        let r = try fixture("duo-1113-in-land", seq: 3)
        for step in OnboardingStep.allCases {
            let facts = dualFacts { $0.onboarding = step; $0.appChrome = step.showsShellChrome }
            let p = plan(r, router: facts)
            flagIs(p.spanned, true, "引导第 \(step.rawValue) 步根页.spanned")
            flagIs(p.keeperWithdrawn, true, "引导第 \(step.rawValue) 步根页.keeperWithdrawn")
            rectIs(stack(p, .street).frame, 0, 0, 951, 669, "引导第 \(step.rawValue) 步根页·街区栈")
            hiddenIs(p.keeperHome, "引导第 \(step.rawValue) 步根页·掌柜对话")
            #expect(p.appMetrics.kind == .span)
            #expect(DuoShellPlan.fillsAppPane(posture: .dual, router: facts, pageSheetsOpen: false))
        }
    }

    @Test func pushedPageDuringOnboardingDoesNotSpan() throws {
        let r = try fixture("duo-1113-in-land", seq: 3)
        // 引导第 2 步里压进了进店页：街区栈不空、子页不摆频道件
        let facts = dualFacts { $0.onboarding = .say; $0.streetStackEmpty = false; $0.appChrome = false }
        let p = plan(r, router: facts)
        flagIs(p.spanned, false, "不撑满")
        #expect(!DuoShellPlan.fillsAppPane(posture: .dual, router: facts, pageSheetsOpen: false))
        // App 格回到平时右格的宽：(495.5, 0, 455.5, 669) = 右格 371.5 + 条 84（同 `innerLandscape`）
        rectIs(stack(p, .street).frame, 495.5, 0, 455.5, 669, "街区栈")
        flagIs(stack(p, .street).visible, true, "街区栈.visible")
        #expect(p.appMetrics.kind == .main)
        #expect(p.appMetrics.crease == nil)
        #expect(p.appMetrics.rail == STRailSpec(edge: .trailing, width: 84, toolsTop: 138))
        // 掌柜还没出场：对话仍藏起、左格只铺页底色（左格里没有任何层：条、foot、字都不露）
        flagIs(p.keeperWithdrawn, true, "掌柜对话仍收起")
        hiddenIs(p.keeperHome, "掌柜对话")
        hiddenIs(p.keeperBar, "掌柜条")
        hiddenIs(p.foot, "foot")
        hiddenIs(p.aiLabel, "字")
        hiddenIs(p.spine, "竖栏")
        // 条底四格照旧按 `appChrome` 走（D4 原来的规矩，和有没有撑满无关）：进店页是子页、不摆频道件 ⇒ 不露，和没有引导时压进子页一样；「掌柜」不亮
        hiddenIs(p.railTabs, "四格（子页）")
        #expect(!p.keeperLit)
        // 折痕线照旧
        flagIs(p.crease.visible, true, "折痕线")
        // App 格底边距 = 不含键盘的下安全区 34（条不在 App 格底下）
        numIs(p.appMetrics.footHeight, 34, "appMetrics.footHeight")
    }

    @Test func backToRootSpansAgainAndOtherChannelRootsDoNot() throws {
        let r = try fixture("duo-1113-in-land", seq: 3)
        // 回到根页：又撑满
        let root = plan(r, router: dualFacts { $0.onboarding = .say })
        flagIs(root.spanned, true, "回到根页又撑满")
        rectIs(stack(root, .street).frame, 0, 0, 951, 669, "街区栈")
        // 换到账本频道根页（第 2 步，根页摆频道件）：不撑满
        let ledger = plan(r, router: dualFacts { $0.onboarding = .say; $0.mainChannel = .ledger; $0.channel = .ledger })
        flagIs(ledger.spanned, false, "账本根页不撑满")
        rectIs(stack(ledger, .ledger).frame, 495.5, 0, 455.5, 669, "账本栈")
        flagIs(stack(ledger, .ledger).visible, true, "账本栈.visible")
        flagIs(stack(ledger, .street).visible, false, "街区栈.visible")
        hiddenIs(ledger.keeperHome, "掌柜对话")
        #expect(ledger.tabsActive == .ledger)
        // 第 2 步 + App 格是频道根页：掌柜条在 App 格底下，同撑满时那一段：x = 495.5 + 14 = 509.5，宽 = 371.5 − 14 − 12 = 345.5，顶 = 669 − 24 − 54 = 591；
        // foot 顶 = 591 − 14 = 577，宽 = 371.5；四格照常露；「掌柜」不亮；App 格底边距 = foot 高 92
        rectIs(ledger.keeperBar.frame, 509.5, 591, 345.5, 54, "账本根页的掌柜条")
        flagIs(ledger.keeperBar.visible, true, "账本根页的掌柜条.visible")
        rectIs(ledger.foot.frame, 495.5, 577, 371.5, 92, "账本根页的 foot")
        rectIs(ledger.railTabs.frame, 885, 363, 48, 272, "账本根页的四格")
        flagIs(ledger.railTabs.visible, true, "账本根页的四格.visible")
        #expect(!ledger.keeperLit)
        numIs(ledger.appMetrics.footHeight, 92, "账本根页 appMetrics.footHeight")
        hiddenIs(ledger.aiLabel, "账本根页没有字（条在 App 格底下）")
        // 第 1 步 + 告示根页：不撑满；条不露（第 1 步整页没有条）；四格照常露（App 格是频道根页）；底边距 34
        let board = plan(r, router: dualFacts { $0.onboarding = .start; $0.mainChannel = .board; $0.channel = .board })
        flagIs(board.spanned, false, "告示根页不撑满")
        hiddenIs(board.keeperBar, "第 1 步告示根页没有条")
        flagIs(board.railTabs.visible, true, "第 1 步告示根页的四格.visible")
        numIs(board.appMetrics.footHeight, 34, "第 1 步告示根页 appMetrics.footHeight")
    }

    @Test func keeperLayerOrPaywallDuringOnboarding() throws {
        let r = try fixture("duo-1113-in-land", seq: 3)
        // 掌柜层开着：App 格显示的是掌柜带去的页、不是引导页 ⇒ 不撑满
        let layer = plan(r, router: dualFacts { $0.onboarding = .say; $0.keeperLayerShown = true; $0.keeperStackEmpty = false; $0.appChrome = false })
        flagIs(layer.spanned, false, "掌柜层开着不撑满")
        // 订阅页压在街区栈上：订阅页那一条照旧 ⇒ 撑满（栈不空也撑）
        let paywall = dualFacts { $0.onboarding = .say; $0.streetStackEmpty = false; $0.appTopIsPaywall = true; $0.appChrome = false }
        flagIs(plan(r, router: paywall).spanned, true, "订阅页照旧撑满")
        #expect(DuoShellPlan.fillsAppPane(posture: .dual, router: paywall, pageSheetsOpen: false))
        // 不在引导里：行为和以前一样（普通频道不撑，订阅页撑）
        flagIs(plan(r, router: dualFacts()).spanned, false, "没有引导的两格不撑")
        flagIs(plan(r, router: dualFacts { $0.appTopIsPaywall = true }).spanned, true, "没有引导的订阅页撑")
        flagIs(plan(r, router: dualFacts()).keeperWithdrawn, false, "没有引导的两格掌柜对话露着")
    }

    @Test func portraitAndSinglePaneAreUnchanged() throws {
        // 竖着：引导期间照旧整块屏（G1-10）：压进进店页 / 换到账本根页都一样撑满整块屏，掌柜格藏起
        let port = try fixture("duo-1113-in-port", seq: 3)
        let atRoot: DuoRouterFacts = dualFacts { $0.onboarding = .say }
        let pushedPage: DuoRouterFacts = dualFacts { $0.onboarding = .say; $0.streetStackEmpty = false; $0.appChrome = false }
        let ledgerRoot: DuoRouterFacts = dualFacts { $0.onboarding = .say; $0.mainChannel = .ledger; $0.channel = .ledger }
        let cases: [DuoRouterFacts] = [atRoot, pushedPage, ledgerRoot]
        for facts in cases {
            let p = plan(port, router: facts, safeTop: 82)
            flagIs(p.expanded, true, "竖着引导.expanded")
            rectIs(stack(p, facts.mainChannel).frame, 0, 0, 669, 951, "竖着引导·App 格")
            hiddenIs(p.keeperHome, "竖着引导·掌柜对话")
            flagIs(p.keeperWithdrawn, false, "竖着不记 keeperWithdrawn")
        }
        // 一格（外屏）：引导开着也不撑、不动（格 = 整个场景 (0, 0, 466, 678)）
        let out = try fixture("duo-1113-out-kb", seq: 3)
        let single = plan(out, router: singleFacts { $0.onboarding = .say })
        flagIs(single.spanned, false, "一格不撑")
        flagIs(single.keeperWithdrawn, false, "一格不记 keeperWithdrawn")
        rectIs(stack(single, .street).frame, 0, 0, 466, 678, "一格街区栈")
    }

    // MARK: - B2 真路由走一遍

    /// 引导第 2 步：根页撑满 → 压进进店页（这里用 `.shopPay` 代）不撑满 → 退回根页又撑满 → 换到账本不撑满 → 换回街区又撑满 → 掌柜层开着不撑满。
    @Test func realRouterWalkThroughOnboarding() throws {
        let land = try fixture("duo-1113-in-land", seq: 3)
        let router = AppRouter(channel: .street, onboarding: .say)
        router.setArrangement(.dual)
        func now() -> DuoShellPlan { plan(land, router: DuoRouterFacts.read(router)) }

        flagIs(now().spanned, true, "引导根页")
        router.push(rawRoute())
        flagIs(now().spanned, false, "压进进店页")
        flagIs(now().keeperWithdrawn, true, "压进进店页·掌柜对话仍收起")
        router.pop()
        flagIs(now().spanned, true, "退回根页")
        router.go(.ledger)
        flagIs(now().spanned, false, "换到账本")
        router.go(.street)
        flagIs(now().spanned, true, "换回街区")
        router.go(.keeper)
        router.push(.history)                                   // 预约了掌柜栈：压进掌柜栈、掌柜层显示着
        #expect(router.keeperLayerShown)
        flagIs(now().spanned, false, "掌柜层开着")
    }

    // MARK: - C DuoRouterFacts.streetStackEmpty

    @Test func streetStackEmptyFactFollowsTheStreetStack() {
        let router = AppRouter(channel: .street)
        #expect(DuoRouterFacts.read(router).streetStackEmpty)
        #expect(DuoRouterFacts.read(router) == DuoRouterFacts())          // 默认值 = 空
        router.push(.history)
        #expect(!DuoRouterFacts.read(router).streetStackEmpty)
        // 别的频道的栈不算
        let ledger = AppRouter(channel: .ledger)
        ledger.push(.history)
        #expect(DuoRouterFacts.read(ledger).streetStackEmpty)
        // 两格：引导页是街区栈的底
        let dual = AppRouter(channel: .street, onboarding: .say)
        dual.setArrangement(.dual)
        #expect(DuoRouterFacts.read(dual).streetStackEmpty)
        dual.push(rawRoute())
        #expect(!DuoRouterFacts.read(dual).streetStackEmpty)
        #expect(DuoRouterFacts.read(dual).onboarding == .say)
    }
}
