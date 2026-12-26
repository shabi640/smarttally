//
//  DuoShell3Tests.swift
//  financeTests · iPhone Duo 适配 · 所有者 2026-11-24 答的两道选择题落进壳的摆法表（分支 `v7/duo-shell2`，都选建议项 A）
//
//   A 选择题 122：横着撑满两格（引导页 / 订阅页）时，壳的弹层宿主和覆盖层只盖右半（折痕右缘到屏右、含条那一列，不跨折痕），度量换成右格那一份
//     （`kind == .main`、带条、没有折痕，别让日结单 / 面板读到 `.span`）；左半另有一层同色暗幕 `spanScrim`（只在弹层开在 App 格或有会压暗的覆盖层时露）。
//     一格、竖着、不撑满的两格：弹层 / 覆盖层的框和度量与改前一个数不差。
//   B 选择题 124：引导期间在两格上掌柜条说了问句 / 掌柜开了确认小票（路由 `onboardingKeeperPeek`）⇒ 引导页不撑满（回到右格宽）、掌柜对话露在左格、
//     掌柜条回到掌柜格底下、「内容由 AI 生成」照两格摆、条底四格「掌柜」那一格亮；竖着同理（引导页在上格、掌柜对话在下格）；订阅页压着时订阅页照旧撑满。
//   C `DuoRouterFacts` 多抄的两样（`onboardingKeeperPeek`、`overlayIsCoach`）+ 真路由走一遍。
//
//  路由那一半（置真 / 清掉 / 一格恒假 / 24,000 步对拍里的不变量）在 `AppRouterDuoTests` 的第 18 节。
//  期望都是手算的（算式写在旁边），照抄；算出来不一样就是摆法表有问题，不改期望。矩形写成 (x, y, w, h)，场景坐标。
//  读数用 D1 的夹具（`DuoFixtures`）：外屏 `duo-1113-out-kb` · 内屏横 `duo-1113-in-land`（951 × 669，折痕 (455.5, 0, 40, 669)，条 84）· 内屏竖 `duo-1113-in-port`（669 × 951）。
//  共同的数：折痕右缘 = 455.5 + 40 = 495.5；右半 = 495.5 到屏右 951，宽 = 951 − 495.5 = 455.5；条规格 toolsTop = 124 + 14 = 138（同 `DuoShellPlanTests.innerLandscape`）。
//

import Testing
import Foundation
import CoreGraphics
import SwiftUI
@testable import finance

@MainActor
@Suite("D4c · 选择题 122 / 124（撑满时弹层只盖右半 · 引导里请掌柜到左格）")
struct DuoShell3Tests {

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

    /// 一层：给了哪样就核哪样（nil = 不核）。
    private func layerIs(_ l: DuoLayer, _ label: String, frame: (CGFloat, CGFloat, CGFloat, CGFloat)? = nil,
                         visible: Bool? = nil, interactive: Bool? = nil, accessible: Bool? = nil) {
        if let frame { rectIs(l.frame, frame.0, frame.1, frame.2, frame.3, "\(label).frame") }
        if let visible { flagIs(l.visible, visible, "\(label).visible") }
        if let interactive { flagIs(l.interactive, interactive, "\(label).interactive") }
        if let accessible { flagIs(l.accessible, accessible, "\(label).accessible") }
    }

    private func stack(_ p: DuoShellPlan, _ ch: STChannel) -> DuoLayer {
        p.appStacks[ch] ?? .hidden
    }

    /// 摆着的字：露着、读屏读得到、不接点击。
    private func labelIs(_ p: DuoShellPlan, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ label: String) {
        layerIs(p.aiLabel, "\(label).字", frame: (x, y, w, h), visible: true, interactive: false, accessible: true)
    }

    private func rawRoute() -> STRoute { .shopPay(shopID: nil, draft: nil) }

    private static let proposal = KeeperProposal(id: UUID(uuidString: "00000000-0000-4000-8000-0000000000E5")!,
                                                 summaryZh: "本月电力 £1,200", summaryEn: "Power £1,200",
                                                 consequences: [], kind: .setPower(1200))

    /// 手造的内屏横：951 × 669，安全区 0 / 84 / 34 / 0，竖条在左，折痕 (455.5, 0, 40, 669)，一条 active 的 occlusion (0, 0, 84, 124)（同 `DuoShellPlanTests`）。
    private func leadingRailLandscape() -> STPostureInputs {
        STPostureInputs(size: CGSize(width: 951, height: 669),
                        safe: EdgeInsets(top: 0, leading: 84, bottom: 34, trailing: 0),
                        barEdge: .leading,
                        divisions: [CGRect(x: 455.5, y: 0, width: 40, height: 669)],
                        occlusions: [STOcclusion(frame: CGRect(x: 0, y: 0, width: 84, height: 124), isActive: true)],
                        sawHinge: true)
    }

    // MARK: - A1 撑满 · 引导页 + 弹层开在 App 格（引导第 4 步的电力弹层）

    @Test func spannedOnboardingAppSheetCoversOnlyTheRightHalf() throws {
        let r = try fixture("duo-1113-in-land", seq: 3)
        let calm = plan(r, router: dualFacts())                                   // 不撑满时 App 格的度量，当「同一个算法」的参照
        let p = plan(r, router: dualFacts { $0.onboarding = .power; $0.appChrome = false; $0.sheetActive = true; $0.sheetPane = .main })
        #expect(p.spanned)
        // App 栈照旧撑满整个场景（页面自己画左右两半）、度量仍是 `.span`
        layerIs(stack(p, .street), "街区栈", frame: (0, 0, 951, 669), visible: true)
        #expect(p.appMetrics.kind == .span)
        // 壳的弹层宿主 = 折痕右缘 495.5 到屏右 951（含条那一列 84），宽 = 951 − 495.5 = 455.5
        layerIs(p.sheet, "弹层宿主", frame: (495.5, 0, 455.5, 669), visible: true, interactive: true, accessible: true)
        layerIs(p.overlay, "覆盖层", frame: (495.5, 0, 455.5, 669), visible: true, interactive: true, accessible: true)
        // 往下传的度量 = 右格那一份：`.main`、带条（toolsTop = 124 + 14）、没有折痕、底边距 = 不含键盘的下安全区 34；和不撑满时 App 格的度量逐项相同
        #expect(p.sheetMetrics.kind == .main)
        #expect(p.sheetMetrics.crease == nil)
        #expect(p.sheetMetrics.rail == STRailSpec(edge: .trailing, width: 84, toolsTop: 138))
        numIs(p.sheetMetrics.footHeight, 34, "sheetMetrics.footHeight")
        #expect(p.sheetMetrics.compactHeight)
        #expect(p.sheetMetrics == calm.appMetrics)
        #expect(p.overlayMetrics == calm.appMetrics)
        // 左半暗幕：屏幕左边 0 到折痕右缘 495.5；露、点得到、读屏藏掉；条在右边（trailing），条那一列的暗幕不用
        layerIs(p.spanScrim, "左半暗幕", frame: (0, 0, 495.5, 669), visible: true, interactive: true, accessible: false)
        hiddenIs(p.railScrim, "条那一列的暗幕")
        // 掌柜对话仍藏起
        hiddenIs(p.keeperHome, "掌柜对话")
    }

    // MARK: - A2 撑满 · 引导第 3 步的日结单（覆盖层）

    @Test func spannedOnboardingOverlayCoversOnlyTheRightHalfAndDimsTheLeft() throws {
        let r = try fixture("duo-1113-in-land", seq: 3)
        let p = plan(r, router: dualFacts { $0.onboarding = .close; $0.overlayShown = true })      // 第 3 步根页摆频道件（appChrome 默认 true）
        #expect(p.spanned)
        layerIs(p.overlay, "覆盖层", frame: (495.5, 0, 455.5, 669), visible: true, interactive: true)
        layerIs(p.sheet, "弹层宿主", frame: (495.5, 0, 455.5, 669), visible: true)
        layerIs(p.spanScrim, "左半暗幕", frame: (0, 0, 495.5, 669), visible: true, interactive: true, accessible: false)
        // 第 3 步掌柜条在 App 格底下：撑满的 App 格底边距 = 92（条 + foot），但日结单只盖右半、右半里没有这条，度量里的底边距 = 不含键盘的下安全区 34
        #expect(p.appMetrics.kind == .span)
        numIs(p.appMetrics.footHeight, 92, "appMetrics.footHeight（撑满、条在 App 格底下）")
        #expect(p.overlayMetrics.kind == .main)
        #expect(p.overlayMetrics.crease == nil)
        #expect(p.overlayMetrics.rail == STRailSpec(edge: .trailing, width: 84, toolsTop: 138))
        numIs(p.overlayMetrics.footHeight, 34, "overlayMetrics.footHeight")
        // 订阅页撑满 + 订上了的小票（覆盖层）：同样只盖右半、左半压暗
        let paywall = plan(r, router: dualFacts { $0.appTopIsPaywall = true; $0.appChrome = false; $0.overlayShown = true })
        layerIs(paywall.overlay, "订阅页·覆盖层", frame: (495.5, 0, 455.5, 669), visible: true)
        layerIs(paywall.spanScrim, "订阅页·左半暗幕", frame: (0, 0, 495.5, 669), visible: true, interactive: true, accessible: false)
        #expect(paywall.overlayMetrics.kind == .main)
        #expect(paywall.sheetMetrics.kind == .main)
    }

    // MARK: - A3 撑满 · 没东西 / 引导气泡 / 掌柜格的弹层 ⇒ 左半暗幕不露

    @Test func spannedWithNothingOrCoachOrKeeperPaneSheetKeepsTheLeftScrimOff() throws {
        let r = try fixture("duo-1113-in-land", seq: 3)
        // 没有弹层也没有覆盖层：宿主和覆盖层的框仍在右半（宿主一直在树里），左半暗幕不露、不接点击
        let idle = plan(r, router: dualFacts { $0.onboarding = .start; $0.appChrome = false })
        #expect(idle.spanned)
        layerIs(idle.spanScrim, "没东西·左半暗幕", frame: (0, 0, 495.5, 669), visible: false, interactive: false, accessible: false)
        layerIs(idle.sheet, "没东西·弹层宿主", frame: (495.5, 0, 455.5, 669), visible: true)
        layerIs(idle.overlay, "没东西·覆盖层", frame: (495.5, 0, 455.5, 669), visible: true)
        // 引导气泡（覆盖层 `.coach`）只画气泡、不铺暗幕：不压暗左半（撑满时 `OnboardingFlow` 本来也不开它，这里防它收掉之前那一两帧闪一下）
        let coach = plan(r, router: dualFacts { $0.onboarding = .say; $0.overlayShown = true; $0.overlayIsCoach = true })
        #expect(coach.spanned)
        layerIs(coach.spanScrim, "气泡·左半暗幕", visible: false, interactive: false, accessible: false)
        // 只有掌柜格的弹层（`.keeperConfirm`，撑满的订阅页上压着它）：它只盖掌柜格，左半暗幕不露；宿主的框也在右半、度量不是 `.span`
        let keeperSheet = plan(r, router: dualFacts { $0.appTopIsPaywall = true; $0.appChrome = false; $0.sheetActive = true; $0.sheetPane = .keeper })
        #expect(keeperSheet.spanned)
        layerIs(keeperSheet.spanScrim, "掌柜格弹层·左半暗幕", visible: false, interactive: false, accessible: false)
        layerIs(keeperSheet.sheet, "掌柜格弹层·宿主", frame: (495.5, 0, 455.5, 669), visible: true)
        #expect(keeperSheet.sheetMetrics.kind == .main)
        // 撑满的订阅页 + 弹层开在 App 格：左半暗幕露
        let paywallSheet = plan(r, router: dualFacts { $0.appTopIsPaywall = true; $0.appChrome = false; $0.sheetActive = true; $0.sheetPane = .main })
        layerIs(paywallSheet.spanScrim, "订阅页弹层·左半暗幕", frame: (0, 0, 495.5, 669), visible: true, interactive: true, accessible: false)
        // 纯函数：撑满才压暗；弹层开在 App 格 / 会压暗的覆盖层 才算；气泡、掌柜格弹层不算
        #expect(DuoShellPlan.dimsSpanLeft(dualFacts { $0.sheetActive = true; $0.sheetPane = .main }, spanned: true))
        #expect(DuoShellPlan.dimsSpanLeft(dualFacts { $0.overlayShown = true }, spanned: true))
        #expect(!DuoShellPlan.dimsSpanLeft(dualFacts { $0.sheetActive = true; $0.sheetPane = .main }, spanned: false))
        #expect(!DuoShellPlan.dimsSpanLeft(dualFacts { $0.sheetActive = true; $0.sheetPane = .keeper }, spanned: true))
        #expect(!DuoShellPlan.dimsSpanLeft(dualFacts { $0.overlayShown = true; $0.overlayIsCoach = true }, spanned: true))
        #expect(!DuoShellPlan.dimsSpanLeft(dualFacts(), spanned: true))
    }

    // MARK: - A4 竖条在左的撑满两格

    @Test func spannedWithTheRailOnTheLeftStartsTheLeftScrimAtTheRailsInnerEdge() {
        let r = leadingRailLandscape()
        #expect(STPostureRules.posture(r) == .dual)
        let p = plan(r, router: dualFacts { $0.onboarding = .power; $0.appChrome = false; $0.sheetActive = true; $0.sheetPane = .main })
        #expect(p.spanned)
        // 条在最左 (0, 0, 84, 669)，由 `railScrim` 压暗；左半暗幕从条的内边 84 起，到折痕右缘 495.5：宽 = 495.5 − 84 = 411.5（不和条那一列叠两层）
        layerIs(p.railScrim, "条那一列的暗幕", frame: (0, 0, 84, 669), visible: true, interactive: false, accessible: false)
        layerIs(p.spanScrim, "左半暗幕", frame: (84, 0, 411.5, 669), visible: true, interactive: true, accessible: false)
        // 宿主 / 覆盖层仍是折痕右缘到屏右
        layerIs(p.sheet, "弹层宿主", frame: (495.5, 0, 455.5, 669), visible: true)
        layerIs(p.overlay, "覆盖层", frame: (495.5, 0, 455.5, 669), visible: true)
        // 度量：这时 App 格不挨条（`rail == nil`），照 §6.4 不画竖栏，根页右边不白留 46
        #expect(p.sheetMetrics.kind == .main)
        #expect(p.sheetMetrics.rail == nil)
        #expect(!p.sheetMetrics.drawsSpine)
        numIs(p.sheetMetrics.pageTrailingWithSpine, p.sheetMetrics.pageTrailing, "sheetMetrics.pageTrailingWithSpine = pageTrailing")
        #expect(p.sheetMetrics.crease == nil)
    }

    // MARK: - A5 不撑满的两格 / 竖着 / 一格 / waiting：弹层与覆盖层的框和度量不变

    @Test func nonSpannedLayoutsKeepTheOldSheetAndOverlayFrames() throws {
        let land = try fixture("duo-1113-in-land", seq: 3)
        // 平常的两格：弹层 / 覆盖层 = App 格 + 条 (495.5, 0, 455.5, 669)，掌柜格的 `.keeperConfirm` = 掌柜格 (0, 0, 455.5, 669)；没有左半暗幕
        let calm = plan(land, router: dualFacts())
        layerIs(calm.sheet, "弹层宿主", frame: (495.5, 0, 455.5, 669), visible: true)
        layerIs(calm.overlay, "覆盖层", frame: (495.5, 0, 455.5, 669), visible: true)
        #expect(calm.spanScrim == DuoLayer.hidden)
        #expect(calm.overlayMetrics == calm.appMetrics)
        #expect(calm.sheetMetrics == calm.appMetrics)
        let keeperSheet = plan(land, router: dualFacts { $0.sheetActive = true; $0.sheetPane = .keeper })
        layerIs(keeperSheet.sheet, "掌柜格弹层", frame: (0, 0, 455.5, 669), visible: true)
        #expect(keeperSheet.sheetMetrics.kind == .keeper)
        #expect(keeperSheet.spanScrim == DuoLayer.hidden)
        // 引导里压进了进店页（不撑满）：照旧；引导第 2 步换到账本根页（不撑满，掌柜条在 App 格底下 ⇒ footHeight 92）：覆盖层度量仍 = appMetrics
        let pushed = plan(land, router: dualFacts { $0.onboarding = .say; $0.streetStackEmpty = false; $0.appChrome = false; $0.overlayShown = true })
        #expect(!pushed.spanned)
        layerIs(pushed.overlay, "引导压进页·覆盖层", frame: (495.5, 0, 455.5, 669), visible: true)
        #expect(pushed.overlayMetrics == pushed.appMetrics)
        #expect(pushed.spanScrim == DuoLayer.hidden)
        let ledger = plan(land, router: dualFacts { $0.onboarding = .say; $0.mainChannel = .ledger; $0.channel = .ledger; $0.overlayShown = true })
        #expect(!ledger.spanned)
        numIs(ledger.appMetrics.footHeight, 92, "账本根页 appMetrics.footHeight")
        #expect(ledger.overlayMetrics == ledger.appMetrics)
        // 竖着：整块屏 (0, 0, 669, 951)
        let port = try fixture("duo-1113-in-port", seq: 3)
        let stacked = plan(port, router: dualFacts { $0.onboarding = .power; $0.sheetActive = true; $0.sheetPane = .main }, safeTop: 82)
        layerIs(stacked.sheet, "竖着·弹层宿主", frame: (0, 0, 669, 951), visible: true)
        layerIs(stacked.overlay, "竖着·覆盖层", frame: (0, 0, 669, 951), visible: true)
        #expect(stacked.spanScrim == DuoLayer.hidden)
        #expect(stacked.overlayMetrics == stacked.appMetrics)
        // 一格（外屏）：App 列 (0, 0, 466, 678)
        let out = try fixture("duo-1113-out-kb", seq: 3)
        let single = plan(out, router: singleFacts { $0.onboarding = .power })
        layerIs(single.sheet, "一格·弹层宿主", frame: (0, 0, 466, 678), visible: true)
        layerIs(single.overlay, "一格·覆盖层", frame: (0, 0, 466, 678), visible: true)
        #expect(single.spanScrim == DuoLayer.hidden)
        #expect(single.overlayMetrics == single.appMetrics)
        // waiting：没有任何层，度量仍是 Duo 的（不是 `.phone`）
        let waiting = DuoShellPlan.make(DuoShellPlanInputs(posture: nil, readings: land, safeTop: 0, bottomSafe: 34))
        #expect(waiting.spanScrim == DuoLayer.hidden)
        #expect(waiting.overlayMetrics.kind != .phone)
        #expect(waiting.overlayMetrics.compactHeight)
    }

    // MARK: - B1 横着：引导第 2 步，掌柜被请到左格

    @Test func peekPutsTheKeeperBackOnTheLeftAndUnspansTheOnboardingPage() throws {
        let r = try fixture("duo-1113-in-land", seq: 3)
        let facts = dualFacts { $0.onboarding = .say; $0.onboardingKeeperPeek = true }          // 第 2 步根页：appChrome 默认 true
        #expect(DuoShellPlan.peeksKeeper(facts))
        #expect(!DuoShellPlan.appShowsOnboardingPage(facts))
        #expect(!DuoShellPlan.spans(facts))
        #expect(!DuoShellPlan.fillsAppPane(posture: .dual, router: facts, pageSheetsOpen: false))
        let p = plan(r, router: facts)
        // 不撑满：App 格回到右格宽（495.5, 0, 455.5, 669）= 右格 371.5 + 条 84，度量 `.main`、没有折痕、底边距 34（条不在 App 格底下）
        flagIs(p.spanned, false, "spanned")
        layerIs(stack(p, .street), "街区栈", frame: (495.5, 0, 455.5, 669), visible: true, interactive: true, accessible: true)
        #expect(p.appMetrics.kind == .main)
        #expect(p.appMetrics.crease == nil)
        #expect(p.appMetrics.rail == STRailSpec(edge: .trailing, width: 84, toolsTop: 138))
        numIs(p.appMetrics.footHeight, 34, "appMetrics.footHeight")
        // 掌柜对话露在左格 (0, 0, 455.5, 669)；掌柜条回到掌柜格底下：条顶 = 669 − 24（离底）− 12（抬高）− 54（高）= 579，宽 = 455.5 − 14 − 16 = 425.5；
        // foot 高 104，顶 = 579 − (104 − (24 + 12) − 54 = 14) = 565；字的框：顶 = 条底 633 + 硬影 5 = 638，高 16（同 `DuoShellPlanTests.innerLandscape` 与 `DuoShell2Tests`）
        flagIs(p.keeperWithdrawn, false, "keeperWithdrawn")
        layerIs(p.keeperHome, "掌柜对话", frame: (0, 0, 455.5, 669), visible: true, interactive: true, accessible: true)
        layerIs(p.keeperBar, "掌柜条", frame: (14, 579, 425.5, 54), visible: true)
        layerIs(p.foot, "foot", frame: (0, 565, 455.5, 104), visible: true)
        labelIs(p, 14, 638, 425.5, 16, "请来看答案")
        #expect(p.barMetrics.kind == .keeper)
        // 条底四格：照常露，亮的是「街区」，「掌柜」也亮；点「掌柜」= 让掌柜条拿焦点
        layerIs(p.railTabs, "四格", frame: (885, 363, 48, 272), visible: true)
        #expect(p.tabsActive == .street)
        #expect(p.keeperLit)
        #expect(p.keeperTabFocuses)
        // 折痕线、左半暗幕：折痕线照旧画；没撑满 ⇒ 没有左半暗幕
        layerIs(p.crease, "折痕线", frame: (474.5, 0, 2, 669), visible: true)
        #expect(p.spanScrim == DuoLayer.hidden)
        // 对照：同一个引导步、没被请来 ⇒ 撑满、掌柜对话收起、条在 App 格底下、「掌柜」不亮（`DuoShell2Tests` 的老样子）
        let away = plan(r, router: dualFacts { $0.onboarding = .say })
        #expect(away.spanned)
        #expect(away.keeperWithdrawn)
        #expect(!away.keeperLit)
        hiddenIs(away.keeperHome, "没被请来·掌柜对话")
    }

    @Test func peekWorksOnEveryOnboardingStepAndWithAPageOnTheStreetStack() throws {
        let r = try fixture("duo-1113-in-land", seq: 3)
        for step in OnboardingStep.allCases {
            let facts = dualFacts { $0.onboarding = step; $0.onboardingKeeperPeek = true; $0.appChrome = step.showsShellChrome }
            let p = plan(r, router: facts)
            flagIs(p.spanned, false, "第 \(step.rawValue) 步·spanned")
            flagIs(p.keeperWithdrawn, false, "第 \(step.rawValue) 步·keeperWithdrawn")
            layerIs(p.keeperHome, "第 \(step.rawValue) 步·掌柜对话", frame: (0, 0, 455.5, 669), visible: true)
            layerIs(p.keeperBar, "第 \(step.rawValue) 步·掌柜条", frame: (14, 579, 425.5, 54), visible: true)
            flagIs(p.aiLabel.visible, true, "第 \(step.rawValue) 步·字")
            flagIs(p.keeperLit, true, "第 \(step.rawValue) 步·「掌柜」亮")
            // 条底四格只在 App 格是频道根页时露（`appChrome`，和有没有请来无关）：第 1、4 步引导页是整页、不摆
            flagIs(p.railTabs.visible, step.showsShellChrome, "第 \(step.rawValue) 步·四格")
            #expect(p.appMetrics.kind == .main)
            layerIs(stack(p, .street), "第 \(step.rawValue) 步·街区栈", frame: (495.5, 0, 455.5, 669), visible: true)
        }
        // 引导里压进了进店页：请来的状态不变，仍不撑满、掌柜条仍在左格
        let pushed = plan(r, router: dualFacts { $0.onboarding = .say; $0.onboardingKeeperPeek = true; $0.streetStackEmpty = false; $0.appChrome = false })
        flagIs(pushed.spanned, false, "压进进店页·spanned")
        layerIs(pushed.keeperHome, "压进进店页·掌柜对话", visible: true)
        layerIs(pushed.keeperBar, "压进进店页·掌柜条", frame: (14, 579, 425.5, 54), visible: true)
        // 路由那边说请来、可引导已经没了（不该出现）：摆法表只认引导开着的时候，当没请
        let stale = plan(r, router: dualFacts { $0.onboardingKeeperPeek = true })
        #expect(!DuoShellPlan.peeksKeeper(dualFacts { $0.onboardingKeeperPeek = true }))
        flagIs(stale.spanned, false, "引导没了·spanned")
        flagIs(stale.keeperWithdrawn, false, "引导没了·keeperWithdrawn")
    }

    /// 引导开着时人先点去了账本，再在掌柜条说话：账本根页（第 2 步摆频道件）本来是掌柜条在 App 格底下、左格空着，请来之后答案露在左格、条回到掌柜格底下。
    @Test func peekAlsoWorksWhileTheOnboardingIsOpenOnAnotherChannelRoot() throws {
        let r = try fixture("duo-1113-in-land", seq: 3)
        let ledger = dualFacts { $0.onboarding = .say; $0.mainChannel = .ledger; $0.channel = .ledger; $0.onboardingKeeperPeek = true }
        let p = plan(r, router: ledger)
        flagIs(p.spanned, false, "spanned")
        layerIs(stack(p, .ledger), "账本栈", frame: (495.5, 0, 455.5, 669), visible: true)
        layerIs(p.keeperHome, "掌柜对话", frame: (0, 0, 455.5, 669), visible: true)
        layerIs(p.keeperBar, "掌柜条", frame: (14, 579, 425.5, 54), visible: true)             // 回到掌柜格底下（没请来时在 App 格底下 (509.5, 591, 345.5, 54)）
        numIs(p.appMetrics.footHeight, 34, "appMetrics.footHeight")                                // 条不在 App 格底下
        labelIs(p, 14, 638, 425.5, 16, "账本根页请来看答案")
        #expect(p.tabsActive == .ledger)                                                           // 亮的仍是账本；「掌柜」也亮
        #expect(p.keeperLit)
        layerIs(p.railTabs, "四格", frame: (885, 363, 48, 272), visible: true)
    }

    @Test func peekDoesNotUnspanThePaywallAndKeepsKeeperPaneSheetsOnTheLeft() throws {
        let r = try fixture("duo-1113-in-land", seq: 3)
        // 订阅页压在街区栈上：订阅页那一条照旧撑满（`DuoShell2Tests.keeperLayerOrPaywallDuringOnboarding` 同），掌柜条仍藏起
        let paywall = dualFacts { $0.onboarding = .say; $0.onboardingKeeperPeek = true; $0.streetStackEmpty = false; $0.appTopIsPaywall = true; $0.appChrome = false }
        let p = plan(r, router: paywall)
        flagIs(p.spanned, true, "订阅页·spanned")
        flagIs(p.keeperWithdrawn, true, "订阅页·keeperWithdrawn")
        hiddenIs(p.keeperBar, "订阅页·掌柜条")
        // 掌柜的确认小票开在掌柜格（请来之后它就在眼前）：框 = 掌柜格 (0, 0, 455.5, 669)，度量 `.keeper`，没有左半暗幕
        let confirm = plan(r, router: dualFacts { $0.onboarding = .say; $0.onboardingKeeperPeek = true; $0.sheetActive = true; $0.sheetPane = .keeper })
        flagIs(confirm.spanned, false, "确认小票·spanned")
        layerIs(confirm.sheet, "确认小票·宿主", frame: (0, 0, 455.5, 669), visible: true)
        #expect(confirm.sheetMetrics.kind == .keeper)
        layerIs(confirm.keeperHome, "确认小票·掌柜对话", visible: true)
        #expect(confirm.spanScrim == DuoLayer.hidden)
    }

    // MARK: - B2 竖着：引导页在上格、掌柜对话在下格

    @Test func peekKeepsThePortraitInTwoPanes() throws {
        let r = try fixture("duo-1113-in-port", seq: 3)
        for step in OnboardingStep.allCases {
            let facts = dualFacts { $0.onboarding = step; $0.onboardingKeeperPeek = true; $0.appChrome = step.showsShellChrome }
            let p = plan(r, router: facts, safeTop: 82)
            let name = "第 \(step.rawValue) 步"
            flagIs(p.expanded, false, "\(name)·expanded")
            #expect(!DuoShellPlan.fillsAppPane(posture: .stacked, router: facts, pageSheetsOpen: false))
            // 上格 (0, 0, 669, 455.5)（补回上安全区 82、下 0），下格 (0, 495.5, 669, 455.5)；折痕线 (0, 474.5, 669, 2)
            layerIs(stack(p, .street), "\(name)·街区栈", frame: (0, 0, 669, 455.5), visible: true)
            layerIs(p.keeperHome, "\(name)·掌柜对话", frame: (0, 495.5, 669, 455.5), visible: true, interactive: true, accessible: true)
            layerIs(p.crease, "\(name)·折痕线", frame: (0, 474.5, 669, 2), visible: true)
            // 掌柜条在下格底下：条顶 = 951 − 24 − 12 − 54 = 861，宽 = 669 − 30 = 639；字顶 = 861 + 54 + 5 = 920
            layerIs(p.keeperBar, "\(name)·掌柜条", frame: (14, 861, 639, 54), visible: true)
            labelIs(p, 14, 920, 639, 16, name)
            #expect(p.appMetrics.kind == .main)
            numIs(p.appMetrics.footHeight, 0, "\(name)·appMetrics.footHeight")      // 上格底下是折痕
            #expect(p.barMetrics.kind == .keeper)
            // 上格自己画竖栏（竖着没有条）：跟着 `appChrome`；竖栏 (623, 82, 46, 455.5 − 0 − 82 = 373.5)
            flagIs(p.spine.visible, step.showsShellChrome, "\(name)·竖栏")
        }
        // 对照：同一个引导步、没被请来 ⇒ 撑满整块屏（G1-10，`DuoShellPlanTests.portraitExpandedWithOnboardingSayKeepsKeeperBarInApp` 的老样子）
        let away = plan(r, router: dualFacts { $0.onboarding = .say }, safeTop: 82)
        flagIs(away.expanded, true, "没被请来·expanded")
        hiddenIs(away.keeperHome, "没被请来·掌柜对话")
        layerIs(away.keeperBar, "没被请来·掌柜条", frame: (14, 873, 643, 54), visible: true)
    }

    /// 第 ⑤ 轮（稿图 232、契约 §12.9「竖着同理」）：竖着 + 掌柜被请出来 ⇒ 竖栏两格都亮（App 格的频道 + 「掌柜」）。
    /// 平常竖着（稿图 165：源码给「掌柜」加了 on、UI-SPEC §165「都亮」）也两格都亮，和横着两格同一条规矩；只有引导撑满整块屏（没请来）时只亮一格。
    @Test func peekInPortraitLightsBothSpineCells() throws {
        let r = try fixture("duo-1113-in-port", seq: 3)
        for step in OnboardingStep.allCases {
            let p = plan(r, router: dualFacts { $0.onboarding = step; $0.onboardingKeeperPeek = true; $0.appChrome = step.showsShellChrome }, safeTop: 82)
            #expect(p.tabsActive == .street, "第 \(step.rawValue) 步·亮的仍是街区")
            flagIs(p.keeperLit, true, "第 \(step.rawValue) 步·「掌柜」也亮")
            let lit = STChannel.allCases.filter { STSpine.isOn($0, active: p.tabsActive, keeperLit: p.keeperLit) }
            #expect(lit == [.street, .keeper], "第 \(step.rawValue) 步·竖栏亮的两格")
        }
        // 在账本根页被请来：亮账本 + 掌柜
        let ledger = plan(r, router: dualFacts { $0.onboarding = .say; $0.mainChannel = .ledger; $0.channel = .ledger; $0.onboardingKeeperPeek = true }, safeTop: 82)
        #expect(STChannel.allCases.filter { STSpine.isOn($0, active: ledger.tabsActive, keeperLit: ledger.keeperLit) } == [.ledger, .keeper])
        // 对照：引导开着没请来 ⇒ 只亮一格
        let away = plan(r, router: dualFacts { $0.onboarding = .say; $0.appChrome = true }, safeTop: 82)
        flagIs(away.keeperLit, false, "没请来·「掌柜」不亮")
        #expect(STChannel.allCases.filter { STSpine.isOn($0, active: away.tabsActive, keeperLit: away.keeperLit) } == [.street], "没请来")
        // 没有引导（稿图 165）、路由说请来可引导已经没了 ⇒ 两格都亮（同横着 `onboarding == nil`）
        for (name, facts) in [("没有引导", dualFacts { _ in }),
                              ("引导没了", dualFacts { $0.onboardingKeeperPeek = true })] {
            let p = plan(r, router: facts, safeTop: 82)
            flagIs(p.keeperLit, true, "\(name)·「掌柜」也亮")
            #expect(STChannel.allCases.filter { STSpine.isOn($0, active: p.tabsActive, keeperLit: p.keeperLit) } == [.street, .keeper], "\(name)")
        }
    }

    /// 竖栏组件：不传 `keeperLit`（手机、画廊）⇒ 只亮 `active`，和改前一样；传了也只多亮「掌柜」。
    @Test func spineLightsOnlyTheActiveCellUnlessKeeperLit() {
        for active in STChannel.allCases {
            #expect(STChannel.allCases.filter { STSpine.isOn($0, active: active, keeperLit: false) } == [active])
            let both = STChannel.allCases.filter { STSpine.isOn($0, active: active, keeperLit: true) }
            #expect(both == (active == .keeper ? [.keeper] : [active, .keeper]))
        }
        #expect(STSpine(active: .board).keeperLit == false)
    }

    /// 题 605 = A：竖栏名字只在 `tightEnglish` + 英文时收成 10 pt / 字距 0；英文平常 11 / .14、中文 14 / .22（kit.css），传不传都不变。
    @Test func spineWordStyleTightensOnlyEnglishWhenAsked() {
        let tight = STSpine.wordStyle(english: true, tightEnglish: true)
        let en = STSpine.wordStyle(english: true, tightEnglish: false)
        let zh = STSpine.wordStyle(english: false, tightEnglish: false)
        let zhTight = STSpine.wordStyle(english: false, tightEnglish: true)
        numIs(tight.size, 10, "竖着英文·字号"); numIs(tight.em, 0, "竖着英文·字距")
        numIs(en.size, 11, "英文·字号"); numIs(en.em, 0.14, "英文·字距")
        numIs(zh.size, 14, "中文·字号"); numIs(zh.em, 0.22, "中文·字距")
        numIs(zhTight.size, 14, "竖着中文·字号"); numIs(zhTight.em, 0.22, "竖着中文·字距")
        #expect(STSpine(active: .street).tightEnglish == false)
    }

    @Test func peekInPortraitStillExpandsForOtherReasonsButNotForTheCoachBubbleOrAKeeperPaneSheet() throws {
        let r = try fixture("duo-1113-in-port", seq: 3)
        func expanded(_ tweak: (inout DuoRouterFacts) -> Void) -> Bool {
            var f = dualFacts { $0.onboarding = .say; $0.onboardingKeeperPeek = true }
            tweak(&f)
            return plan(r, router: f, safeTop: 82).expanded
        }
        // 引导气泡（第 2 步一直开着）不撑满；掌柜格的确认小票不撑满
        #expect(!expanded { $0.overlayShown = true; $0.overlayIsCoach = true })
        #expect(!expanded { $0.sheetActive = true; $0.sheetPane = .keeper })
        // 别的覆盖层（出票 / 日结单）、开在 App 格的弹层、订阅页、页面自带的弹层宿主：照旧撑满整块屏
        #expect(expanded { $0.overlayShown = true })
        #expect(expanded { $0.sheetActive = true; $0.sheetPane = .main })
        #expect(expanded { $0.appTopIsPaywall = true })
        let pageSheet = plan(r, router: dualFacts { $0.onboarding = .say; $0.onboardingKeeperPeek = true }, safeTop: 82, pageSheetsOpen: true)
        #expect(pageSheet.expanded)
        // 没有引导的竖着：覆盖层（`.coach` 不会出现）和老样子一样
        #expect(plan(r, router: dualFacts { $0.overlayShown = true }, safeTop: 82).expanded)
    }

    // MARK: - B3 一格不受影响

    @Test func singlePaneIgnoresThePeekFlagEntirely() throws {
        let out = try fixture("duo-1113-out-kb", seq: 3)
        let plain = plan(out, router: singleFacts { $0.onboarding = .say })
        let flagged = plan(out, router: singleFacts { $0.onboarding = .say; $0.onboardingKeeperPeek = true })
        #expect(flagged == plain)                                  // 一格的壳不读这个状态：整张摆法表逐项相同
        flagIs(flagged.keeperWithdrawn, false, "一格·keeperWithdrawn")
        flagIs(flagged.spanned, false, "一格·spanned")
    }

    // MARK: - C DuoRouterFacts 多抄的两样 + 真路由走一遍

    @Test func routerFactsCopyThePeekAndCoachFlags() {
        let r = AppRouter(channel: .street, onboarding: .say)
        r.sheetSwapDelay = .seconds(3600)
        r.setArrangement(.dual)
        #expect(!DuoRouterFacts.read(r).onboardingKeeperPeek)
        #expect(!DuoRouterFacts.read(r).overlayIsCoach)
        r.showKeeperChat()
        #expect(DuoRouterFacts.read(r).onboardingKeeperPeek)
        #expect(DuoRouterFacts.read(r).onboarding == .say)
        r.go(.street)
        #expect(!DuoRouterFacts.read(r).onboardingKeeperPeek)
        // 覆盖层：气泡 ⇒ overlayShown 且 overlayIsCoach；别的 ⇒ 只有 overlayShown
        r.show(.coach(.say))
        #expect(DuoRouterFacts.read(r).overlayShown)
        #expect(DuoRouterFacts.read(r).overlayIsCoach)
        r.show(.subscribed)
        #expect(DuoRouterFacts.read(r).overlayShown)
        #expect(!DuoRouterFacts.read(r).overlayIsCoach)
        r.hideOverlay()
        #expect(!DuoRouterFacts.read(r).overlayShown)
        #expect(!DuoRouterFacts.read(r).overlayIsCoach)
        // 一格：恒 false
        let single = AppRouter(channel: .street, onboarding: .say)
        single.showKeeperChat()
        #expect(!DuoRouterFacts.read(single).onboardingKeeperPeek)
        #expect(DuoRouterFacts.read(AppRouter(channel: .street)) == DuoRouterFacts())
    }

    @Test func realRouterWalkThroughThePeekAndTheSpan() throws {
        let land = try fixture("duo-1113-in-land", seq: 3)
        let router = AppRouter(channel: .street, onboarding: .say)
        router.sheetSwapDelay = .seconds(3600)
        router.setArrangement(.dual)
        func now() -> DuoShellPlan { plan(land, router: DuoRouterFacts.read(router)) }

        flagIs(now().spanned, true, "引导根页")
        // 掌柜条说了问句（`showExchange` → `showKeeperChat`）：请到左格
        router.showKeeperChat()
        flagIs(now().spanned, false, "说了问句·spanned")
        layerIs(now().keeperHome, "说了问句·掌柜对话", frame: (0, 0, 455.5, 669), visible: true)
        layerIs(now().keeperBar, "说了问句·掌柜条", frame: (14, 579, 425.5, 54), visible: true)
        // 点「街区」（壳的 `select`）= `endOnboardingKeeperPeek()` + `popToRoot()`：回到引导的左右两半
        router.endOnboardingKeeperPeek()
        router.popToRoot()
        flagIs(now().spanned, true, "点「街区」回到引导")
        hiddenIs(now().keeperHome, "回到引导·掌柜对话")
        // 掌柜开了确认小票（`.proposal`）：先请来，小票开在掌柜格
        router.present(.keeperConfirm(Self.proposal))
        let confirm = now()
        flagIs(confirm.spanned, false, "确认小票·spanned")
        layerIs(confirm.sheet, "确认小票·宿主", frame: (0, 0, 455.5, 669), visible: true)
        #expect(confirm.sheetMetrics.kind == .keeper)
        // 按了「好」/「算了」，小票收了：左格仍露着对话，等人点「街区」
        router.dismissSheet()
        flagIs(now().spanned, false, "小票收了·spanned")
        layerIs(now().keeperHome, "小票收了·掌柜对话", visible: true)
        // 换步：回到引导的左右两半
        router.advanceOnboarding()
        #expect(router.onboarding == .close)
        flagIs(now().spanned, true, "换步")
        // 引导里往右格压了一页（`pushCarried` = push）+ 再请来：不撑满；`go(.street)` 清掉后街区栈里那一页还在，仍不撑满
        router.pushCarried(rawRoute())
        router.showKeeperChat()
        flagIs(now().spanned, false, "压了页又请来")
        router.go(.street)
        flagIs(now().spanned, false, "清掉之后街区栈还压着页，不撑满")
        router.popToRoot()
        flagIs(now().spanned, true, "退回引导页")
    }
}
