//
//  DuoShellPlanTests.swift
//  financeTests · iPhone Duo 适配 D4（壳）· 摆法表 `DuoShellPlan`（纯值）与 `DuoRouterFacts.read`
//
//  读数用 D1 的夹具（`DuoFixtures.load`）取某一行的 `inputs`，手造的读数写在用到它的那一条里；`safeTop` / `bottomSafe` / `keyboardTop` 每条自己给。
//  期望是领班另外手算的（矩形写成 (x, y, w, h)），照抄；算出来不一样就是摆法表有问题，不改期望。
//  「hidden」= `visible` / `interactive` / `accessible` 三样都是 false（`DuoLayer.hidden` 只有 waiting 才逐字相等）。
//
//   1 外屏（含键盘）· 2 内屏横（含键盘、英文、有方钮）· 3 掌柜层显示着 · 4 `.keeperConfirm` 在掌柜格 · 5 撑满 · 订阅页 · 6 撑满 · 引导 ·
//   7 内屏竖（含键盘）· 8 竖着撑满 · 9 分屏左 / 右 · 10 竖条在左的两格 · 11 plain · 12 waiting · 13 一格在掌柜频道 ·
//   14 Duo 族里没有一格是 `.phone` · 15 `DuoRouterFacts.read`；另有 `fillsAppPane`。
//
//  2026-11-24：掌柜条摆「内容由 AI 生成」那行小字时抬高、键盘起来时离键盘顶多让一点，所以两格里正常态（1 内屏横 / 2 内屏横含键盘 / 7 内屏竖 / 7 内屏竖含键盘）
//  的掌柜条（和 foot）期望值改了，算式写在各条旁边；新增的小字、引导撑满的用例在 `DuoShell2Tests`。
//  2026-12（折叠屏第 ③ 轮，照设计 233 / 234 / 165 / 179）：抬高从 8 改成 12（Duo 自己的 `aiBarLift`）、离键盘顶 24、摆字时 foot 长高 12（92 → 104），上面这几条的数跟着重算。
//

import Testing
import Foundation
import CoreGraphics
import SwiftUI
@testable import finance

@MainActor
@Suite("D4 · 壳的摆法表（DuoShellPlan）")
struct DuoShellPlanTests {

    // MARK: - 小工具

    private func fixture(_ name: String, seq: Int, scene: String? = nil) throws -> STPostureInputs {
        let rs = try DuoFixtures.load(name)
        return try DuoFixtures.at(rs, seq: seq, scene: scene).inputs
    }

    private func plan(_ r: STPostureInputs, router: DuoRouterFacts, safeTop: CGFloat = 0, bottomSafe: CGFloat = 34,
                      keyboardTop: CGFloat? = nil, barKeyboard: DuoBarKeyboard? = nil, pageSheetsOpen: Bool = false, english: Bool = false,
                      toolCount: Int = 0) -> DuoShellPlan {
        DuoShellPlan.make(DuoShellPlanInputs(posture: STPostureRules.posture(r), readings: r, safeTop: safeTop, bottomSafe: bottomSafe,
                                             keyboardTop: keyboardTop, barKeyboard: barKeyboard, router: router, pageSheetsOpen: pageSheetsOpen,
                                             english: english, appToolCount: toolCount))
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

    /// 一层：给了哪样就核哪样（nil = 不核）。`top` / `bottom` = 补回的上 / 下安全区，左右恒 0。
    private func layerIs(_ l: DuoLayer, _ label: String, frame: (CGFloat, CGFloat, CGFloat, CGFloat)? = nil,
                         visible: Bool? = nil, interactive: Bool? = nil, accessible: Bool? = nil,
                         top: CGFloat? = nil, bottom: CGFloat? = nil) {
        if let frame { rectIs(l.frame, frame.0, frame.1, frame.2, frame.3, "\(label).frame") }
        if let visible { flagIs(l.visible, visible, "\(label).visible") }
        if let interactive { flagIs(l.interactive, interactive, "\(label).interactive") }
        if let accessible { flagIs(l.accessible, accessible, "\(label).accessible") }
        if top != nil || bottom != nil {
            numIs(l.insets.top, top ?? l.insets.top, "\(label).insets.top")
            numIs(l.insets.bottom, bottom ?? l.insets.bottom, "\(label).insets.bottom")
            numIs(l.insets.leading, 0, "\(label).insets.leading")
            numIs(l.insets.trailing, 0, "\(label).insets.trailing")
        }
    }

    private func hiddenIs(_ l: DuoLayer, _ label: String) {
        flagIs(l.visible, false, "\(label).visible")
        flagIs(l.interactive, false, "\(label).interactive")
        flagIs(l.accessible, false, "\(label).accessible")
    }

    private func stack(_ p: DuoShellPlan, _ ch: STChannel) -> DuoLayer {
        p.appStacks[ch] ?? .hidden
    }

    private func overview(_ p: DuoShellPlan) -> [DuoLayer] {
        [stack(p, .street), stack(p, .board), stack(p, .ledger), p.keeperHome, p.keeperLayer, p.keeperBar, p.foot, p.spine,
         p.railTabs, p.railScrim, p.crease, p.sheet, p.overlay]
    }

    /// 手造的内屏横：951 × 669，安全区 0 / 84 / 34 / 0，竖条在左，折痕 (455.5, 0, 40, 669)，一条 active 的 occlusion (0, 0, 84, 124)。
    private func leadingRailLandscape() -> STPostureInputs {
        STPostureInputs(size: CGSize(width: 951, height: 669),
                        safe: EdgeInsets(top: 0, leading: 84, bottom: 34, trailing: 0),
                        barEdge: .leading,
                        divisions: [CGRect(x: 455.5, y: 0, width: 40, height: 669)],
                        occlusions: [STOcclusion(frame: CGRect(x: 0, y: 0, width: 84, height: 124), isActive: true)],
                        sawHinge: true)
    }

    /// 手造的 plain：669 × 951，安全区 82 / 0 / 34 / 0，没竖条、没折痕、`sawHinge` true、一条 occlusion。
    private func plainPortrait() -> STPostureInputs {
        STPostureInputs(size: CGSize(width: 669, height: 951),
                        safe: EdgeInsets(top: 82, leading: 0, bottom: 34, trailing: 0),
                        barEdge: nil, divisions: [],
                        occlusions: [STOcclusion(frame: CGRect(x: 525, y: 0, width: 144, height: 82), isActive: true)],
                        sawHinge: true)
    }

    // MARK: - 1 外屏

    @Test func outerScreen() throws {
        let r = try fixture("duo-1113-out-kb", seq: 3)
        #expect(STPostureRules.posture(r) == .strip(edge: .trailing))
        let p = plan(r, router: singleFacts())
        #expect(!p.waiting)
        layerIs(stack(p, .street), "街区栈", frame: (0, 0, 466, 678), visible: true, interactive: true, accessible: true, top: 0, bottom: 34)
        layerIs(stack(p, .board), "告示栈", frame: (0, 0, 466, 678), visible: false)
        layerIs(p.keeperBar, "掌柜条", frame: (14, 600, 356, 54), visible: true)
        layerIs(p.foot, "foot", frame: (0, 586, 382, 92), visible: true)
        layerIs(p.railTabs, "四格", frame: (400, 372, 48, 272), visible: true, interactive: true, accessible: true)
        #expect(p.appMetrics.rail == STRailSpec(edge: .trailing, width: 84, toolsTop: 188))
        #expect(p.appMetrics.kind == .main)
        numIs(p.appMetrics.footHeight, 92, "appMetrics.footHeight")
        hiddenIs(p.spine, "竖栏")
        hiddenIs(p.crease, "折痕线")
        hiddenIs(p.railScrim, "暗幕")
        #expect(!p.spanned)
        #expect(!p.expanded)
        #expect(p.tabsActive == .street)
        #expect(!p.keeperLit)
        #expect(!p.keeperTabFocuses)
        let railFrame = try #require(p.railFrame)
        rectIs(railFrame, 382, 0, 84, 678, "条那一列")
        // 一格带条时，三个 App 栈、掌柜对话、掌柜层、壳的弹层和覆盖层的度量都是 appMetrics
        #expect(p.keeperMetrics == p.appMetrics)
        #expect(p.barMetrics == p.appMetrics)
        #expect(p.sheetMetrics == p.appMetrics)
        layerIs(p.sheet, "弹层宿主", frame: (0, 0, 466, 678), visible: true, interactive: true, accessible: true)
        layerIs(p.overlay, "覆盖层", frame: (0, 0, 466, 678), visible: true, interactive: true, accessible: true)
    }

    @Test func outerScreenWithKeyboard() throws {
        let r = try fixture("duo-1113-out-kb", seq: 5)          // 安全区下 304（含键盘）
        let p = plan(r, router: singleFacts(), keyboardTop: 374)
        layerIs(p.keeperBar, "掌柜条", frame: (14, 308, 356, 54), visible: true)
        layerIs(p.foot, "foot", frame: (0, 294, 382, 92), visible: true)
        // 四格底边 = 键盘顶 374，顶 102 < 方钮起点 174 ⇒ 放不下，收起
        layerIs(p.railTabs, "四格", frame: (400, 102, 48, 272), visible: false)
        layerIs(stack(p, .street), "街区栈", visible: true, top: 0, bottom: 304)
        layerIs(p.keeperHome, "掌柜对话", top: 0, bottom: 304)
        layerIs(p.sheet, "弹层宿主", top: 0, bottom: 0)             // 弹层宿主自己按 STKeyboard.top 让键盘，补了会让两遍
    }

    // MARK: - 2 内屏横

    @Test func innerLandscape() throws {
        let r = try fixture("duo-1113-in-land", seq: 3)
        #expect(STPostureRules.posture(r) == .dual)
        let p = plan(r, router: dualFacts())
        layerIs(stack(p, .street), "街区栈", frame: (495.5, 0, 455.5, 669), visible: true, interactive: true, accessible: true, top: 0, bottom: 34)
        layerIs(stack(p, .ledger), "账本栈", frame: (495.5, 0, 455.5, 669), visible: false)
        layerIs(p.keeperHome, "掌柜对话", frame: (0, 0, 455.5, 669), visible: true, interactive: true, accessible: true)
        // 2026-11-24：两格时掌柜条在掌柜格底下、掌柜对话露着 ⇒ 摆「内容由 AI 生成」，条抬高（2026-12 照设计从 8 改成 12，Duo 自己的 `aiBarLift`）：
        // 条顶 = 669 − 24（条离底）− 12（抬高）− 54（条高）= 579；foot 高 92 + 12 = 104，顶 = 条顶 579 − (104 − (24 + 12) − 54 = 14) = 565（foot 的底边仍在格底 669）
        layerIs(p.keeperBar, "掌柜条", frame: (14, 579, 425.5, 54), visible: true)
        layerIs(p.foot, "foot", frame: (0, 565, 455.5, 104), visible: true)
        layerIs(p.railTabs, "四格", frame: (885, 363, 48, 272), visible: true)
        layerIs(p.crease, "折痕线", frame: (474.5, 0, 2, 669), visible: true)
        #expect(p.appMetrics.kind == .main)
        #expect(p.appMetrics.rail == STRailSpec(edge: .trailing, width: 84, toolsTop: 138))
        numIs(p.appMetrics.footHeight, 34, "appMetrics.footHeight")
        #expect(p.keeperMetrics.kind == .keeper)
        #expect(p.keeperMetrics.rail == nil)
        #expect(p.keeperLit)
        #expect(p.keeperTabFocuses)
        #expect(p.tabsActive == .street)
        #expect(!p.spanned)
        hiddenIs(p.spine, "竖栏")
        hiddenIs(p.railScrim, "暗幕")
        layerIs(p.keeperLayer, "掌柜层", frame: (495.5, 0, 455.5, 669), visible: false)
    }

    @Test func innerLandscapeWithKeyboardAndEnglishAndTools() throws {
        let r = try fixture("duo-1113-in-land", seq: 3)
        let p = plan(r, router: dualFacts(), keyboardTop: 405)
        // 摆字时条的底边离键盘顶 = max(12 + 12, 5（硬影）+ 16（行盒高）) = 24（稿图 179）⇒ 条顶 = 405 − 24 − 54 = 327（不摆字时 339：离键盘顶 12，405 − 12 − 54）；
        // foot 高 104，顶 = 327 − (104 − 36 − 54 = 14) = 313，底 = 417，在键盘顶 405 下面（盖得住）
        layerIs(p.keeperBar, "掌柜条", frame: (14, 327, 425.5, 54), visible: true)
        layerIs(p.foot, "foot", frame: (0, 313, 455.5, 104), visible: true)
        // 中文四格顶 133 ≥ 124 ⇒ 露（底边 = 键盘顶 405）
        layerIs(p.railTabs, "中文四格", frame: (885, 133, 48, 272), visible: true)
        // 英文四格高 4 × 76 = 304，顶 101 < 124 ⇒ 收起
        let en = plan(r, router: dualFacts(), keyboardTop: 405, english: true)
        layerIs(en.railTabs, "英文四格", frame: (885, 101, 48, 304), visible: false)
        // 条上有 1 颗页面的钮：need = 138 + 44 + 8 = 190，中文顶 133 也放不下
        let tool = plan(r, router: dualFacts(), keyboardTop: 405, toolCount: 1)
        layerIs(tool.railTabs, "一颗钮时的四格", frame: (885, 133, 48, 272), visible: false)
        // 没有键盘时一颗钮也放得下（顶 363 ≥ 190）
        let calm = plan(r, router: dualFacts(), toolCount: 1)
        layerIs(calm.railTabs, "没键盘一颗钮", frame: (885, 363, 48, 272), visible: true)
        // 手算的 need：n = 0 用 D1 的原数 124；n = 1 用 138 + 44 + 8 = 190；n = 2 用 138 + 88 + 8 + 8 = 242
        let rail = DuoRail(edge: .trailing, frame: CGRect(x: 867, y: 0, width: 84, height: 669), toolsTop: 124, bottomInset: 34)
        let spec = DuoShellPlan.railSpec(for: rail)
        numIs(DuoShellPlan.tabsNeed(rail: rail, spec: spec, toolCount: 0), 124, "need(0)")
        numIs(DuoShellPlan.tabsNeed(rail: rail, spec: spec, toolCount: 1), 190, "need(1)")
        numIs(DuoShellPlan.tabsNeed(rail: rail, spec: spec, toolCount: 2), 242, "need(2)")
    }

    // MARK: - 3 掌柜层显示着

    @Test func keeperLayerShown() throws {
        let r = try fixture("duo-1113-in-land", seq: 3)
        let p = plan(r, router: dualFacts { $0.keeperLayerShown = true; $0.keeperStackEmpty = false; $0.appChrome = false })
        layerIs(p.keeperLayer, "掌柜层", frame: (495.5, 0, 455.5, 669), visible: true, interactive: true, accessible: true)
        layerIs(stack(p, .street), "街区栈", visible: true, interactive: false, accessible: false)
        layerIs(p.railTabs, "四格", visible: false)
        layerIs(p.keeperBar, "掌柜条", visible: true)
        layerIs(p.keeperHome, "掌柜对话", visible: true)
    }

    // MARK: - 4 `.keeperConfirm` 在掌柜格

    @Test func keeperConfirmSheetOpensInKeeperPane() throws {
        let r = try fixture("duo-1113-in-land", seq: 3)
        let keeperSide = plan(r, router: dualFacts { $0.sheetActive = true; $0.sheetPane = .keeper })
        layerIs(keeperSide.sheet, "弹层宿主（掌柜格）", frame: (0, 0, 455.5, 669), visible: true)
        #expect(keeperSide.sheetMetrics.kind == .keeper)
        let appSide = plan(r, router: dualFacts { $0.sheetActive = true; $0.sheetPane = .main })
        layerIs(appSide.sheet, "弹层宿主（App 格）", frame: (495.5, 0, 455.5, 669), visible: true)
        #expect(appSide.sheetMetrics.kind == .main)
        layerIs(appSide.overlay, "覆盖层", frame: (495.5, 0, 455.5, 669), visible: true)
    }

    // MARK: - 5 撑满 · 订阅页

    @Test func spannedPaywall() throws {
        let r = try fixture("duo-1113-in-land", seq: 3)
        let facts = dualFacts { $0.appTopIsPaywall = true; $0.appChrome = false }
        let p = plan(r, router: facts)
        #expect(p.spanned)
        layerIs(stack(p, .street), "街区栈", frame: (0, 0, 951, 669), visible: true)
        #expect(p.appMetrics.kind == .span)
        rectIs(p.appMetrics.crease ?? .zero, 455.5, 0, 40, 669, "appMetrics.crease")
        hiddenIs(p.keeperHome, "掌柜对话")
        hiddenIs(p.keeperBar, "掌柜条")
        hiddenIs(p.foot, "foot")
        hiddenIs(p.railTabs, "四格")
        layerIs(p.crease, "折痕线", frame: (474.5, 0, 2, 669), visible: true)
        #expect(DuoShellPlan.fillsAppPane(posture: .dual, router: facts, pageSheetsOpen: false))
        // 撑满时 App 栈（含条那一列）= 整个场景
        // 2026-11-24（选择题 122 = A）：撑满时壳的弹层宿主和覆盖层只盖右半，不跨折痕：折痕右缘 = 455.5 + 40 = 495.5，到屏右 951 ⇒ (495.5, 0, 951 − 495.5 = 455.5, 669)
        // （原来是整个场景 (0, 0, 951, 669)）；左半另有暗幕，见 `DuoShell3Tests`。
        layerIs(p.overlay, "覆盖层", frame: (495.5, 0, 455.5, 669), visible: true)
    }

    // MARK: - 6 撑满 · 引导

    @Test func spannedOnboarding() throws {
        let r = try fixture("duo-1113-in-land", seq: 3)
        let say = plan(r, router: dualFacts { $0.onboarding = .say; $0.appChrome = true })
        #expect(say.spanned)
        layerIs(say.keeperBar, "第 2 步掌柜条", frame: (509.5, 591, 345.5, 54), visible: true)
        layerIs(say.foot, "第 2 步 foot", frame: (495.5, 577, 371.5, 92), visible: true)
        layerIs(say.railTabs, "第 2 步四格", frame: (885, 363, 48, 272), visible: true)
        #expect(!say.keeperLit)
        numIs(say.appMetrics.footHeight, 92, "第 2 步 appMetrics.footHeight")
        #expect(say.appMetrics.kind == .span)
        #expect(say.barMetrics == say.appMetrics)
        hiddenIs(say.keeperHome, "第 2 步掌柜对话")
        #expect(DuoShellPlan.fillsAppPane(posture: .dual, router: dualFacts { $0.onboarding = .say }, pageSheetsOpen: false))

        let start = plan(r, router: dualFacts { $0.onboarding = .start; $0.appChrome = false })
        #expect(start.spanned)
        hiddenIs(start.keeperBar, "第 1 步掌柜条")
        hiddenIs(start.railTabs, "第 1 步四格")
        numIs(start.appMetrics.footHeight, 34, "第 1 步 appMetrics.footHeight")
    }

    // MARK: - 7 内屏竖

    @Test func innerPortrait() throws {
        let r = try fixture("duo-1113-in-port", seq: 3)
        #expect(STPostureRules.posture(r) == .stacked)
        let p = plan(r, router: dualFacts(), safeTop: 82)
        layerIs(stack(p, .street), "街区栈", frame: (0, 0, 669, 455.5), visible: true, top: 82, bottom: 0)
        layerIs(p.keeperHome, "掌柜对话", frame: (0, 495.5, 669, 455.5), visible: true, top: 0, bottom: 34)
        layerIs(p.spine, "竖栏", frame: (623, 82, 46, 373.5), visible: true)
        // 下格掌柜条摆字，抬高 12（2026-11-24 时是 8）：条顶 = 951 − 24 − 12 − 54 = 861；foot 高 104，顶 = 861 − 14 = 847，底 = 951
        layerIs(p.keeperBar, "掌柜条", frame: (14, 861, 639, 54), visible: true)
        layerIs(p.foot, "foot", frame: (0, 847, 669, 104), visible: true)
        layerIs(p.crease, "折痕线", frame: (0, 474.5, 669, 2), visible: true)
        hiddenIs(p.railTabs, "四格")
        hiddenIs(p.railScrim, "暗幕")
        numIs(p.appMetrics.footHeight, 0, "appMetrics.footHeight")
        numIs(p.appMetrics.statusBarHeight, 82, "appMetrics.statusBarHeight")
        #expect(p.appMetrics.drawsSpine)
        #expect(p.keeperTabFocuses)
        #expect(!p.expanded)
        #expect(p.keeperLit)                                       // 第 ⑤ 轮：稿图 165「街区」「掌柜」都亮（原来断言不亮，是 D4 照当时的实现写的）
        #expect(p.spineTightEnglish)                               // 题 605 = A
        layerIs(p.sheet, "弹层宿主", frame: (0, 0, 669, 951), visible: true)
        layerIs(p.overlay, "覆盖层", frame: (0, 0, 669, 951), visible: true)
    }

    @Test func innerPortraitWithKeyboard() throws {
        let r = try fixture("duo-1113-in-port", seq: 3)
        let p = plan(r, router: dualFacts(), safeTop: 82, keyboardTop: 601)
        // 摆字时条底边离键盘顶 24（同内屏横）⇒ 条顶 = 601 − 24 − 54 = 523（不摆字时 535 = 601 − 12 − 54）
        layerIs(p.keeperBar, "掌柜条", frame: (14, 523, 639, 54), visible: true)
        layerIs(p.keeperHome, "掌柜对话", top: 0, bottom: 350)
        layerIs(stack(p, .street), "街区栈", top: 82, bottom: 0)
    }

    // MARK: - 7′ 键盘起落时条那几层跟哪一份键盘顶（RULINGS G8-7：条按壳的弹簧另跟，安全区照旧读 `STKeyboard.top`；两格、一格——外屏、分屏——都这样）

    @Test func barKeyboardTellsNotFollowingFromNoKeyboard() {
        // 「不另跟」（测试默认，= 同 `keyboardTop`）和「另跟、键盘没起」分得开
        var i = DuoShellPlanInputs(posture: .dual, readings: nil, safeTop: 0, bottomSafe: 34, keyboardTop: 405)
        #expect(i.barKeyboardTop == 405)
        i.barKeyboard = DuoBarKeyboard(top: nil)
        #expect(i.barKeyboardTop == nil)
        i.barKeyboard = DuoBarKeyboard(top: 500)
        #expect(i.barKeyboardTop == 500)
    }

    /// 路上（键盘还在升）：条、foot、条下小字按 `barKeyboard`（弹簧那一份）摆；掌柜对话、App 栈的安全区照旧按 `keyboardTop`（`STKeyboard.top`）——
    /// 安全区要和 `STKeyboard.height` 撑的会话流底部留白同一条曲线，先试过的一版连安全区一起换，稿图 179 掌柜对话停的滚动位置连拍不稳。静止时两份相等 = 和原来一字不差。
    @Test func barChromeFollowsItsOwnKeyboardTopButInsetsDoNot() throws {
        let r = try fixture("duo-1113-in-port", seq: 3)
        let mid = plan(r, router: dualFacts(), safeTop: 82, keyboardTop: 800, barKeyboard: DuoBarKeyboard(top: 650))
        let barAt650 = plan(r, router: dualFacts(), safeTop: 82, keyboardTop: 650)
        let insetsAt800 = plan(r, router: dualFacts(), safeTop: 82, keyboardTop: 800)
        #expect(mid.keeperBar == barAt650.keeperBar)
        #expect(mid.foot == barAt650.foot)
        #expect(mid.aiLabel == barAt650.aiLabel)
        #expect(mid.keeperHome == insetsAt800.keeperHome)
        #expect(stack(mid, .street) == stack(insetsAt800, .street))
        // 静止：两份相等 ⇒ 整张摆法表和不另跟时一样
        #expect(plan(r, router: dualFacts(), safeTop: 82, keyboardTop: 601, barKeyboard: DuoBarKeyboard(top: 601))
                == plan(r, router: dualFacts(), safeTop: 82, keyboardTop: 601))
        #expect(plan(r, router: dualFacts(), safeTop: 82, barKeyboard: DuoBarKeyboard(top: nil))
                == plan(r, router: dualFacts(), safeTop: 82))
        // 横着两格：条和右边竖栏四格（`tabsFrame` 底边 = 键盘顶）也跟 `barKeyboard`
        let land = try fixture("duo-1113-in-land", seq: 3)
        let lmid = plan(land, router: dualFacts(), keyboardTop: 600, barKeyboard: DuoBarKeyboard(top: 450))
        let lbar = plan(land, router: dualFacts(), keyboardTop: 450)
        #expect(lmid.keeperBar == lbar.keeperBar)
        #expect(lmid.railTabs.frame == lbar.railTabs.frame)
        #expect(lmid.keeperHome == plan(land, router: dualFacts(), keyboardTop: 600).keeperHome)
    }

    /// 一格（外屏、分屏左右，掌柜频道根页 = 摆字）同一条：条、foot、条下小字、四格跟 `barKeyboard`；掌柜对话、App 栈、弹层宿主的安全区跟 `keyboardTop`；
    /// 静止时两份相等 ⇒ 整张摆法表和不另跟时一样（外屏条停在键盘顶上 24、四格放不下收起，和 `outerScreenWithKeyboard` 一样）。
    @Test func singlePaneBarChromeFollowsItsOwnKeyboardTopToo() throws {
        let cases: [(String, STPostureInputs)] = [
            ("外屏", try fixture("duo-1113-out-kb", seq: 5)),
            ("分屏左", try fixture("duo-1113-split-kb", seq: 8, scene: "0E7DBEB0")),
            ("分屏右", try fixture("duo-1113-split-kb", seq: 8, scene: "535B8A22")),
        ]
        for (name, r) in cases {
            let facts = singleFacts(channel: .keeper)
            let mid = plan(r, router: facts, keyboardTop: 600, barKeyboard: DuoBarKeyboard(top: 374))
            let barAt374 = plan(r, router: facts, keyboardTop: 374)
            let insetsAt600 = plan(r, router: facts, keyboardTop: 600)
            #expect(barAt374.keeperBar != insetsAt600.keeperBar, "\(name)：两个键盘顶摆出来的条得不一样，下面才比得出东西")
            #expect(mid.keeperBar == barAt374.keeperBar, "\(name)")
            #expect(mid.foot == barAt374.foot, "\(name)")
            #expect(mid.aiLabel == barAt374.aiLabel, "\(name)")
            #expect(mid.railTabs == barAt374.railTabs, "\(name)")
            #expect(mid.keeperHome == insetsAt600.keeperHome, "\(name)")
            #expect(stack(mid, .street) == stack(insetsAt600, .street), "\(name)")
            #expect(mid.sheet == insetsAt600.sheet, "\(name)")
            #expect(plan(r, router: facts, keyboardTop: 374, barKeyboard: DuoBarKeyboard(top: 374)) == barAt374, "\(name)")
            #expect(plan(r, router: facts, barKeyboard: DuoBarKeyboard(top: nil)) == plan(r, router: facts), "\(name)")
        }
    }

    /// 系统键盘按临界阻尼 ω ≈ 23 走（Duo / 手机实录拟合 22.5–24）、条比键盘晚起步（实录 17–34 ms：升起取 30、收起取 20）；条按 `keyboardFollowSpring` 走：
    /// 升起时整条从不被盖、下沿和小字跟键盘顶重叠只在头 0.1 s 里；收起时条的下沿从不落到键盘顶下面（快一点的弹簧也不钻到键盘后面）；0.25 s 到 98%；不过冲。
    /// 两头的框都是摆法表原来的算法（终点不变）。内屏竖着（掌柜在下格、摆字；键盘 951 → 601）和外屏（掌柜根页、摆字；键盘 678 → 374）各算一遍。
    @Test func keyboardSpringKeepsTheBarAboveTheKeyboard() throws {
        let port = try fixture("duo-1113-in-port", seq: 3)
        let portUp = plan(port, router: dualFacts(), safeTop: 82, keyboardTop: 601).keeperBar.frame
        numIs(portUp.maxY, 601 - 24, "竖着键盘起来时条底 = 键盘顶 − 24")
        springRun("内屏竖着", rest: plan(port, router: dualFacts(), safeTop: 82).keeperBar.frame, up: portUp, screenBottom: 951, keyboardHeight: 350)
        let out = try fixture("duo-1113-out-kb", seq: 5)
        let outUp = plan(out, router: singleFacts(channel: .keeper), keyboardTop: 374).keeperBar.frame
        numIs(outUp.maxY, 374 - 24, "外屏键盘起来时条底 = 键盘顶 − 24")
        springRun("外屏", rest: plan(out, router: singleFacts(channel: .keeper)).keeperBar.frame, up: outUp, screenBottom: 678, keyboardHeight: 304)
        let spring = DuoShellPlan.keyboardFollowSpring
        #expect(spring.value(target: 1.0, time: 0.25) >= 0.98)
        for i in 0...100 where spring.value(target: 1.0, time: Double(i) * 0.01) > 1.0005 {
            Issue.record("t=\(Double(i) * 0.01) 过冲了")
        }
    }

    private func springRun(_ name: String, rest: CGRect, up: CGRect, screenBottom: CGFloat, keyboardHeight: CGFloat) {
        let spring = DuoShellPlan.keyboardFollowSpring
        func keyboard(_ t: Double) -> CGFloat {
            let u = 23 * t
            return t <= 0 ? 0 : CGFloat(1 - (1 + u) * exp(-u))
        }
        func bar(_ t: Double) -> CGFloat { CGFloat(spring.value(target: 1.0, time: max(0, t))) }
        var lastOverlap = -1.0
        for i in 0...60 {
            let t = Double(i) * 0.01
            let kbTop = screenBottom - keyboard(t) * keyboardHeight
            let barTop = rest.minY + (up.minY - rest.minY) * bar(t - 0.03)
            if barTop >= kbTop { Issue.record("\(name) 升起 t=\(t)：条整条被键盘盖住（条顶 \(barTop)、键盘顶 \(kbTop)）") }
            if barTop + rest.height > kbTop { lastOverlap = t }
            let kbDown = screenBottom - keyboardHeight + keyboard(t) * keyboardHeight
            let barDownBottom = up.maxY + (rest.maxY - up.maxY) * bar(t - 0.02)
            if barDownBottom > kbDown + 0.5 { Issue.record("\(name) 收起 t=\(t)：条的下沿落到键盘顶下面（\(barDownBottom) > \(kbDown)）") }
        }
        if lastOverlap >= 0.1 { Issue.record("\(name)：条和键盘顶重叠一直到 t=\(lastOverlap)") }
    }

    // MARK: - 8 竖着撑满

    @Test func portraitExpandsToWholeScreen() throws {
        let r = try fixture("duo-1113-in-port", seq: 3)
        let cases: [(String, (inout DuoRouterFacts) -> Void, Bool)] = [
            ("壳的弹层开在 App 格", { $0.sheetActive = true; $0.sheetPane = .main }, false),
            ("页面自带的弹层宿主开着", { _ in }, true),
            ("覆盖层", { $0.overlayShown = true }, false),
            ("订阅页", { $0.appTopIsPaywall = true }, false),
            ("引导第 1 步", { $0.onboarding = .start }, false),
        ]
        for (name, tweak, pageSheetsOpen) in cases {
            let facts = dualFacts(tweak)
            let p = plan(r, router: facts, safeTop: 82, pageSheetsOpen: pageSheetsOpen)
            #expect(p.expanded, "\(name)")
            #expect(DuoShellPlan.fillsAppPane(posture: .stacked, router: facts, pageSheetsOpen: pageSheetsOpen), "\(name)")
            layerIs(stack(p, .street), "\(name)·街区栈", frame: (0, 0, 669, 951), visible: true, top: 82, bottom: 34)
            hiddenIs(p.keeperHome, "\(name)·掌柜对话")
            hiddenIs(p.keeperBar, "\(name)·掌柜条")
            hiddenIs(p.foot, "\(name)·foot")
            flagIs(p.crease.visible, false, "\(name)·折痕线.visible")
            layerIs(p.sheet, "\(name)·弹层宿主", frame: (0, 0, 669, 951), visible: true)
            layerIs(p.overlay, "\(name)·覆盖层", frame: (0, 0, 669, 951), visible: true)
            numIs(p.appMetrics.footHeight, 34, "\(name)·appMetrics.footHeight")
            layerIs(p.spine, "\(name)·竖栏", frame: (623, 82, 46, 835), visible: true)
            #expect(p.appMetrics.compactHeight, "\(name)")                       // 撑满的那一格照样矮屏（稿图 184）
        }
    }

    @Test func keeperConfirmDoesNotExpandPortrait() throws {
        let r = try fixture("duo-1113-in-port", seq: 3)
        let facts = dualFacts { $0.sheetActive = true; $0.sheetPane = .keeper }
        let p = plan(r, router: facts, safeTop: 82)
        #expect(!p.expanded)
        #expect(!DuoShellPlan.fillsAppPane(posture: .stacked, router: facts, pageSheetsOpen: false))
        layerIs(p.keeperHome, "掌柜对话", frame: (0, 495.5, 669, 455.5), visible: true)
        layerIs(p.sheet, "弹层宿主", frame: (0, 0, 669, 951), visible: true)
        #expect(p.sheetMetrics.kind == .keeper)
    }

    @Test func portraitExpandedWithOnboardingSayKeepsKeeperBarInApp() throws {
        let r = try fixture("duo-1113-in-port", seq: 3)
        let p = plan(r, router: dualFacts { $0.onboarding = .say }, safeTop: 82)
        #expect(p.expanded)
        layerIs(p.keeperBar, "掌柜条", frame: (14, 873, 643, 54), visible: true)
        numIs(p.appMetrics.footHeight, 92, "appMetrics.footHeight")
        #expect(p.barMetrics == p.appMetrics)
    }

    // MARK: - 9 分屏

    @Test func splitLeft() throws {
        let r = try fixture("duo-1113-split-kb", seq: 8, scene: "0E7DBEB0")
        #expect(STPostureRules.posture(r) == .strip(edge: .leading))
        let p = plan(r, router: singleFacts())
        let railFrame = try #require(p.railFrame)
        rectIs(railFrame, 0, 0, 84, 669, "条那一列")
        layerIs(stack(p, .street), "街区栈", frame: (0, 0, 455.5, 669), visible: true)
        #expect(p.appMetrics.rail == STRailSpec(edge: .leading, width: 84, toolsTop: 14))
        numIs(p.appMetrics.pageLeading, 12, "appMetrics.pageLeading")
        layerIs(p.keeperBar, "掌柜条", frame: (96, 591, 345.5, 54), visible: true)
        layerIs(p.railTabs, "四格", frame: (18, 363, 48, 272), visible: true)
    }

    @Test func splitRight() throws {
        let r = try fixture("duo-1113-split-kb", seq: 8, scene: "535B8A22")
        #expect(STPostureRules.posture(r) == .strip(edge: .trailing))
        let p = plan(r, router: singleFacts())
        layerIs(stack(p, .street), "街区栈", frame: (13.5, 0, 455.5, 669), visible: true)
        layerIs(p.keeperBar, "掌柜条", frame: (27.5, 591, 345.5, 54), visible: true)
        layerIs(p.railTabs, "四格", frame: (403, 363, 48, 272), visible: true)
    }

    // MARK: - 10 竖条在左的两格

    @Test func dualWithLeadingRail() {
        let r = leadingRailLandscape()
        #expect(STPostureRules.posture(r) == .dual)
        let p = plan(r, router: dualFacts())
        layerIs(p.keeperHome, "掌柜对话", frame: (84, 0, 371.5, 669), visible: true)
        layerIs(stack(p, .street), "街区栈", frame: (495.5, 0, 455.5, 669), visible: true)
        #expect(p.appMetrics.rail == nil)
        // 契约 §6.4：两格里 App 格不画竖栏（工厂按 rail == nil 会判成画，壳在工厂之后改回来）；根页右边距 = 页右，不白留 46
        #expect(!p.appMetrics.drawsSpine)
        numIs(p.appMetrics.pageTrailingWithSpine, p.appMetrics.pageTrailing, "appMetrics.pageTrailingWithSpine = pageTrailing")
        layerIs(p.railTabs, "四格", frame: (18, 363, 48, 272), visible: true)
        hiddenIs(p.railScrim, "没有弹层时的暗幕")
        let sheet = plan(r, router: dualFacts { $0.sheetActive = true; $0.sheetPane = .main })
        layerIs(sheet.railScrim, "条那一列的暗幕", frame: (0, 0, 84, 669), visible: true, interactive: false, accessible: false)
        layerIs(sheet.sheet, "弹层宿主", frame: (495.5, 0, 455.5, 669), visible: true)
        // 掌柜格里的 `.keeperConfirm`：暗幕只盖掌柜格，条那一列不压暗
        let keeperSheet = plan(r, router: dualFacts { $0.sheetActive = true; $0.sheetPane = .keeper })
        hiddenIs(keeperSheet.railScrim, "掌柜格弹层时的暗幕")
        layerIs(keeperSheet.sheet, "掌柜格弹层", frame: (84, 0, 371.5, 669), visible: true)
        // 覆盖层压在 App 格上，条那一列也压暗
        let overlay = plan(r, router: dualFacts { $0.overlayShown = true })
        layerIs(overlay.railScrim, "覆盖层时的暗幕", frame: (0, 0, 84, 669), visible: true)
    }

    // MARK: - 11 plain

    @Test func plainFallback() {
        let r = plainPortrait()
        #expect(STPostureRules.posture(r) == .plain)
        let p = plan(r, router: singleFacts(), safeTop: 82)
        layerIs(stack(p, .street), "街区栈", frame: (0, 0, 669, 951), visible: true, top: 82, bottom: 34)
        layerIs(p.spine, "竖栏", frame: (623, 82, 46, 777), visible: true)
        layerIs(p.keeperBar, "掌柜条", frame: (14, 873, 643, 54), visible: true)
        hiddenIs(p.railTabs, "四格")
        #expect(p.appMetrics.kind == .main)
        #expect(p.appMetrics.rail == nil)
        numIs(p.appMetrics.statusBarHeight, 82, "appMetrics.statusBarHeight")
        #expect(p.railFrame == nil)
    }

    // MARK: - 12 waiting

    /// 题 605 = A：竖栏英文收紧只在竖着（stacked）；外屏、分屏、横着两格、一格（plain）、等待都不收。
    @Test func onlyPortraitTightensSpineEnglish() throws {
        let port = try fixture("duo-1113-in-port", seq: 3)
        flagIs(plan(port, router: dualFacts(), safeTop: 82).spineTightEnglish, true, "竖着")
        flagIs(plan(port, router: dualFacts { $0.onboarding = .say; $0.appChrome = true }, safeTop: 82).spineTightEnglish, true, "竖着·引导撑满")
        let others: [(String, STPostureInputs, DuoRouterFacts)] = [
            ("外屏", try fixture("duo-1113-out-kb", seq: 3), singleFacts()),
            ("分屏左", try fixture("duo-1113-split-kb", seq: 8, scene: "0E7DBEB0"), singleFacts()),
            ("分屏右", try fixture("duo-1113-split-kb", seq: 8, scene: "535B8A22"), singleFacts()),
            ("横着两格", try fixture("duo-1113-in-land", seq: 3), dualFacts()),
            ("一格", plainPortrait(), singleFacts()),
        ]
        for (name, r, facts) in others {
            flagIs(plan(r, router: facts, safeTop: 82).spineTightEnglish, false, name)
        }
    }

    @Test func waitingHasNothingToShow() throws {
        let r = try fixture("duo-1113-in-land", seq: 3)
        let noPosture = DuoShellPlan.make(DuoShellPlanInputs(posture: nil, readings: r, safeTop: 0, bottomSafe: 34))
        let noReadings = DuoShellPlan.make(DuoShellPlanInputs(posture: .dual, readings: nil, safeTop: 0, bottomSafe: 34))
        for (name, p) in [("posture nil", noPosture), ("readings nil", noReadings)] {
            #expect(p.waiting, "\(name)")
            #expect(p.appStacks.count == 3, "\(name)")
            for ch in [STChannel.street, .board, .ledger] {
                #expect(p.appStacks[ch] == DuoLayer.hidden, "\(name) \(ch)")
            }
            #expect(p.appStacks[.keeper] == nil, "\(name)")
            #expect(p.keeperHome == DuoLayer.hidden, "\(name)")
            #expect(p.keeperLayer == DuoLayer.hidden, "\(name)")
            #expect(p.keeperBar == DuoLayer.hidden, "\(name)")
            #expect(p.foot == DuoLayer.hidden, "\(name)")
            #expect(p.spine == DuoLayer.hidden, "\(name)")
            #expect(p.railTabs == DuoLayer.hidden, "\(name)")
            #expect(p.railScrim == DuoLayer.hidden, "\(name)")
            #expect(p.crease == DuoLayer.hidden, "\(name)")
            #expect(p.sheet == DuoLayer.hidden, "\(name)")
            #expect(p.overlay == DuoLayer.hidden, "\(name)")
            #expect(!p.spanned, "\(name)")
            #expect(!p.expanded, "\(name)")
        }
        #expect(DuoLayer.hidden == DuoLayer(frame: .zero, visible: false, interactive: false, accessible: false, insets: EdgeInsets()))
    }

    // MARK: - 13 一格在掌柜频道

    @Test func singlePaneInKeeperChannel() throws {
        let r = try fixture("duo-1113-out-kb", seq: 3)
        let atRoot = plan(r, router: singleFacts(channel: .keeper) { $0.keeperStackEmpty = true })
        layerIs(atRoot.keeperHome, "掌柜对话", visible: true, interactive: true, accessible: true)
        layerIs(atRoot.keeperLayer, "掌柜层", visible: true, interactive: false, accessible: false)
        for ch in [STChannel.street, .board, .ledger] {
            hiddenIs(stack(atRoot, ch), "栈 \(ch)")
        }
        let pushed = plan(r, router: singleFacts(channel: .keeper) { $0.keeperStackEmpty = false; $0.appChrome = false })
        layerIs(pushed.keeperHome, "压了一页后的掌柜对话", visible: true, interactive: false, accessible: false)
        layerIs(pushed.keeperLayer, "压了一页后的掌柜层", visible: true, interactive: true, accessible: true)
        hiddenIs(pushed.railTabs, "压了一页后的四格")
        for ch in [STChannel.street, .board, .ledger] {
            hiddenIs(stack(pushed, ch), "压了一页后的栈 \(ch)")
        }
        #expect(pushed.tabsActive == .keeper)
    }

    // MARK: - 14 Duo 族里没有一格是 `.phone`

    @Test func noPaneIsEverPhoneKind() throws {
        let out = try fixture("duo-1113-out-kb", seq: 3)
        let land = try fixture("duo-1113-in-land", seq: 3)
        let port = try fixture("duo-1113-in-port", seq: 3)
        let splitL = try fixture("duo-1113-split-kb", seq: 8, scene: "0E7DBEB0")
        let splitR = try fixture("duo-1113-split-kb", seq: 8, scene: "535B8A22")
        var plans: [(String, DuoShellPlan)] = [
            ("外屏", plan(out, router: singleFacts())),
            ("外屏掌柜频道", plan(out, router: singleFacts(channel: .keeper))),
            ("内屏横", plan(land, router: dualFacts())),
            ("内屏横·掌柜层", plan(land, router: dualFacts { $0.keeperLayerShown = true; $0.keeperStackEmpty = false })),
            ("内屏横·订阅页", plan(land, router: dualFacts { $0.appTopIsPaywall = true })),
            ("内屏横·引导第 2 步", plan(land, router: dualFacts { $0.onboarding = .say })),
            ("内屏横·掌柜格弹层", plan(land, router: dualFacts { $0.sheetActive = true; $0.sheetPane = .keeper })),
            ("内屏竖", plan(port, router: dualFacts(), safeTop: 82)),
            ("内屏竖·撑满", plan(port, router: dualFacts { $0.overlayShown = true }, safeTop: 82)),
            ("内屏竖·引导第 2 步", plan(port, router: dualFacts { $0.onboarding = .say }, safeTop: 82)),
            ("分屏左", plan(splitL, router: singleFacts())),
            ("分屏右", plan(splitR, router: singleFacts())),
            ("竖条在左的两格", plan(leadingRailLandscape(), router: dualFacts())),
            ("plain", plan(plainPortrait(), router: singleFacts(), safeTop: 82)),
        ]
        plans.append(("waiting（posture nil）", DuoShellPlan.make(DuoShellPlanInputs(posture: nil, readings: land, safeTop: 0, bottomSafe: 34))))
        plans.append(("waiting（readings nil）", DuoShellPlan.make(DuoShellPlanInputs(posture: .dual, readings: nil, safeTop: 0, bottomSafe: 34))))
        for (name, p) in plans {
            for (which, m) in [("appMetrics", p.appMetrics), ("keeperMetrics", p.keeperMetrics), ("barMetrics", p.barMetrics), ("sheetMetrics", p.sheetMetrics)] {
                #expect(m.kind != .phone, "\(name) \(which)")
                #expect(m.compactHeight, "\(name) \(which)")
            }
        }
        #expect(plans.count == 16)
    }

    // MARK: - 15 DuoRouterFacts.read

    private static let proposal = KeeperProposal(id: UUID(uuidString: "00000000-0000-4000-8000-0000000000D4")!,
                                                 summaryZh: "本月电力 £1,200", summaryEn: "Power £1,200",
                                                 consequences: [], kind: .setPower(1200))

    private func dualRouter(_ channel: STChannel = .street, onboarding: OnboardingStep? = nil) -> AppRouter {
        let r = AppRouter(channel: channel, onboarding: onboarding)
        r.sheetSwapDelay = .seconds(3600)        // 计时器不会抢先：要开排队的那张就手动 commit
        r.setArrangement(.dual)
        return r
    }

    @Test func routerFactsDefaults() {
        let f = DuoRouterFacts.read(AppRouter(channel: .street))
        #expect(f == DuoRouterFacts())
        #expect(f.arrangement == .single)
        #expect(f.channel == .street)
        #expect(f.mainChannel == .street)
        #expect(f.keeperStackEmpty)
        #expect(f.appChrome)
        #expect(!f.appTopIsPaywall)
        #expect(!f.sheetActive)
        #expect(!f.overlayShown)
        #expect(f.onboarding == nil)
    }

    @Test func routerFactsSinglePaywallOnStreetStack() {
        let r = AppRouter(channel: .street)
        r.push(.paywall(.link))
        let f = DuoRouterFacts.read(r)
        #expect(f.appTopIsPaywall)
        #expect(f.arrangement == .single)
        #expect(f.channel == .street)
        #expect(!f.appChrome)                   // 订阅页是整页，没有竖栏和掌柜条：逐字用路由的 `showsChannelChrome`
        #expect(f.appChrome == r.showsChannelChrome)
        // 一格在别的频道：订阅页压在别的栈上时读那一栈
        let ledger = AppRouter(channel: .ledger)
        ledger.push(.paywall(.settingsToggle))
        let g = DuoRouterFacts.read(ledger)
        #expect(g.appTopIsPaywall)
        #expect(g.channel == .ledger)
        #expect(g.mainChannel == .ledger)
    }

    @Test func routerFactsDualCarriedPageShowsTheKeeperLayer() {
        let r = dualRouter()
        r.pushCarried(.settings)
        let f = DuoRouterFacts.read(r)
        #expect(f.arrangement == .dual)
        #expect(f.keeperLayerShown)
        #expect(!f.keeperStackEmpty)
        #expect(!f.appChrome)                   // 设置页是带返回头的子页
        #expect(f.mainChannel == .street)
        #expect(!f.appTopIsPaywall)
        // 掌柜层里压的是订阅页：appTopIsPaywall 读掌柜栈
        let paywall = dualRouter()
        paywall.pushCarried(.paywall(.consentCard))
        #expect(DuoRouterFacts.read(paywall).appTopIsPaywall)
    }

    @Test func routerFactsDualReservationDoesNotChangeAppChrome() {
        // 两格时单独 go(.keeper)（预约那一拍）：router.channel 会读成 .keeper，但 appChrome 仍按 mainChannel 那一栈算
        let r = dualRouter(.ledger)
        r.push(.trend)                          // 账本栈上压了一页（不摆频道件）
        #expect(!DuoRouterFacts.read(r).appChrome)
        r.go(.keeper)
        #expect(r.channel == .keeper)           // 预约那一拍里读成 .keeper
        let f = DuoRouterFacts.read(r)
        #expect(f.channel == .keeper)           // 抄的是 router.channel，壳不读它
        #expect(f.mainChannel == .ledger)
        #expect(!f.keeperLayerShown)
        #expect(!f.appChrome)                   // 仍按账本那一栈算，和 router.channel 无关
        #expect(f.keeperStackEmpty)
        // 单格里同样的动作：router.channel 就是 .keeper，appChrome 逐字用路由的
        let single = AppRouter(channel: .ledger)
        single.push(.trend)
        single.go(.keeper)
        let s = DuoRouterFacts.read(single)
        #expect(s.channel == .keeper)
        #expect(s.appChrome == single.showsChannelChrome)
        #expect(s.appChrome)                    // 掌柜频道根页
    }

    @Test func routerFactsDualOnboardingChrome() {
        let start = DuoRouterFacts.read(dualRouter(.street, onboarding: .start))
        #expect(start.onboarding == .start)
        #expect(!start.appChrome)               // 53 整页
        let say = DuoRouterFacts.read(dualRouter(.street, onboarding: .say))
        #expect(say.appChrome)                  // 54 真的街区 + 掌柜条
        let close = DuoRouterFacts.read(dualRouter(.street, onboarding: .close))
        #expect(close.appChrome)
        let power = DuoRouterFacts.read(dualRouter(.street, onboarding: .power))
        #expect(!power.appChrome)               // 56 整页
        // 引导只管街区栈：App 格在别的频道时不看它
        let ledger = dualRouter(.ledger, onboarding: .start)
        #expect(DuoRouterFacts.read(ledger).appChrome)
    }

    @Test func routerFactsSheetPaneAndOverlay() {
        let r = dualRouter()
        let idle = DuoRouterFacts.read(r)
        #expect(!idle.sheetActive)
        #expect(idle.sheetPane == .main)
        r.present(.keeperConfirm(Self.proposal))
        let confirm = DuoRouterFacts.read(r)
        #expect(confirm.sheetActive)
        #expect(confirm.sheetPane == .keeper)
        // 先关再开：旧的已关、新的排着队（旧的 router.sheetPane 还是 .keeper 时，排队的是 App 格那张）
        r.dismissSheet()
        r.present(.power)                       // sheet == nil、pendingSheet == nil ⇒ 直接开在 App 格
        #expect(DuoRouterFacts.read(r).sheetPane == .main)
        r.present(.keeperConfirm(Self.proposal))   // 先关再开：排队，sheet 为 nil、pendingSheet 是掌柜的确认
        #expect(r.sheet == nil)
        #expect(r.pendingSheet == .keeperConfirm(Self.proposal))
        #expect(r.sheetPane == .main)           // 旧的滑下去期间还是旧的
        let pending = DuoRouterFacts.read(r)
        #expect(pending.sheetActive)
        #expect(pending.sheetPane == .keeper)   // 只有排队那张：取它的 preferredPane
        r.commitPendingSheet()
        #expect(DuoRouterFacts.read(r).sheetPane == .keeper)
        // 弹层滑下去：sheet 为 nil、pendingSheet 为 nil ⇒ sheetPane 仍是最后那张的（那 0.22 秒还要知道它在哪一格画）
        r.dismissSheet()
        let gone = DuoRouterFacts.read(r)
        #expect(!gone.sheetActive)
        #expect(gone.sheetPane == .keeper)
        // 覆盖层
        r.show(.subscribed)
        #expect(DuoRouterFacts.read(r).overlayShown)
    }

    // MARK: - fillsAppPane

    @Test func fillsAppPaneByPosture() {
        let paywall = dualFacts { $0.appTopIsPaywall = true }
        let overlay = dualFacts { $0.overlayShown = true }
        let calm = dualFacts()
        #expect(DuoShellPlan.fillsAppPane(posture: .dual, router: paywall, pageSheetsOpen: false))
        #expect(!DuoShellPlan.fillsAppPane(posture: .dual, router: overlay, pageSheetsOpen: false))      // 横着时覆盖层只盖 App 格，不撑满两格
        #expect(!DuoShellPlan.fillsAppPane(posture: .dual, router: calm, pageSheetsOpen: true))          // 横着时页面里的弹层宿主在 App 格里
        #expect(DuoShellPlan.fillsAppPane(posture: .stacked, router: overlay, pageSheetsOpen: false))
        #expect(DuoShellPlan.fillsAppPane(posture: .stacked, router: calm, pageSheetsOpen: true))
        #expect(!DuoShellPlan.fillsAppPane(posture: .stacked, router: calm, pageSheetsOpen: false))
        #expect(!DuoShellPlan.fillsAppPane(posture: .strip(edge: .trailing), router: paywall, pageSheetsOpen: true))
        #expect(!DuoShellPlan.fillsAppPane(posture: .plain, router: paywall, pageSheetsOpen: true))
        #expect(!DuoShellPlan.fillsAppPane(posture: nil, router: paywall, pageSheetsOpen: true))
    }
}
