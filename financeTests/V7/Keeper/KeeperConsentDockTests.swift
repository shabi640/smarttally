//
//  KeeperConsentDockTests.swift
//  financeTests · v7（1.1 · D13，题 544 A：同意卡的两颗钮一直露出来）
//
//  钉 `KeeperConsentDock.plan`（钉 / 交接 / 卡顶落到条下面 / 键盘 / 超过可见区 1/3 不钉）、渐隐高、钉线 = 滚到底时卡底停的地方（116），
//  和两颗钮上下叠的判据（`KeeperCardButtonGrid.stacks`）。数照答复 1.1-材料/同意卡/答复.md：402 × 874（顶部安全区 62）、SE 375 × 667（顶部 20）。
//  折叠屏第 ④ 轮加：外屏、大屏横着左格、大屏竖着下格各一条（钉线读这一格的度量、离 foot 顶 4、交接、左右）+ 手机的数不变一条。
//
import CoreGraphics
import Foundation
import Testing
@testable import finance

@MainActor
struct KeeperConsentDockTests {

    private static func plan(min: CGFloat? = 100, max: CGFloat? = 1000, container: CGFloat? = 874, top: CGFloat = 62,
                             keyboard: CGFloat = 0, reserve: CGFloat = 0, paper: CGFloat = 62) -> KeeperConsentDock.Plan {
        KeeperConsentDock.plan(cardMinY: min, cardMaxY: max, containerMinY: container == nil ? nil : 0, containerHeight: container,
                               topInset: top, keyboard: keyboard, dockReserve: reserve, paperHeight: paper)
    }

    @Test("钉线 = 滚到底时卡底停的地方 = 离屏幕底 116（foot 104 + 条抬高 8 + 硬影余量 4）")
    func theLineIsWhereTheCardBottomRestsAtTheEnd() {
        #expect(KeeperHome.bottomSpacerHeight(keyboard: 0, dockReserve: 0) == 116)
        #expect(KeeperConsentDock.defaultPaperHeight == 62)      // 上 8 + 钮 42 + 下 12，钮的位置和卡上的一模一样
        #expect(KeeperConsentDock.paperTop == KeeperConsentType.buttonsTop && KeeperConsentDock.paperBottom == KeeperConsentType.paperBottom)
    }

    @Test("卡底在钉线下面、卡顶在条上沿上面：钉着，渐隐 18")
    func pinsWhileTheButtonsAreOutOfSight() {
        #expect(Self.plan() == .pinned(fade: 18))
        #expect(Self.plan(min: 8 + 62, max: 1300) == .pinned(fade: 18))
    }

    @Test("交接：卡底升到钉线（874 − 116 = 758）就拿掉；离钉线不到 18 时渐隐跟着变矮")
    func handsOverAtTheLine() {
        #expect(Self.plan(max: 758) == .hidden)
        #expect(Self.plan(max: 758.4) == .hidden)
        #expect(Self.plan(max: 700) == .hidden)
        #expect(Self.plan(max: 767) == .pinned(fade: 9))
        #expect(Self.plan(max: 770) == .pinned(fade: 12))
        #expect(Self.plan(max: 776) == .pinned(fade: 18))
    }

    @Test("往上翻旧记录、卡顶落到条下面（条上沿 = 钉线 − 纸 − 渐隐 = 758 − 80 = 678）：淡出，回来淡入")
    func fadesWhenTheCardTopIsBelowTheDock() {
        #expect(Self.plan(min: 677) == .pinned(fade: 18))
        #expect(Self.plan(min: 678) == .dimmed)
        #expect(Self.plan(min: 700, max: 1500) == .dimmed)
    }

    @Test("键盘起着：收起（dimmed，收下去后淡入）")
    func keyboardTucksItAway() {
        #expect(Self.plan(keyboard: 300) == .dimmed)
        #expect(Self.plan(min: 700, keyboard: 300) == .dimmed)
        // 键盘起着但卡底已经在钉线上面：本来就不钉
        #expect(Self.plan(max: 700, keyboard: 300) == .hidden)
    }

    @Test("纸（加渐隐）超过可见区的 1/3 就不钉：402 × 874 可见区 700 → 233；SE 可见区 667 − 20 − 112 = 535 → 178")
    func tooTallDoesNotPin() {
        #expect(Self.plan(paper: 112) == .pinned(fade: 18))          // 上下叠、默认字号：112 + 18 = 130
        #expect(Self.plan(paper: 215) == .pinned(fade: 18))          // 233 以内
        #expect(Self.plan(paper: 216) == .hidden)
        #expect(Self.plan(container: 667, top: 20, paper: 112) == .pinned(fade: 18))
        #expect(Self.plan(container: 667, top: 20, paper: 160) == .pinned(fade: 18))      // 178
        #expect(Self.plan(container: 667, top: 20, paper: 161) == .hidden)
    }

    /// 戊 3b：只有 `.pinned` 才建那一层（透明度 0 也不行：它的钮在无障碍树里、盖在卡上自己的钮上）。
    @Test("只有 pinned 才建那一层（交接以后、卡顶落到条下面时卡上自己的钮不被盖着）")
    func onlyHiddenBuildsNoLayer() {
        #expect(!KeeperConsentDock.Plan.hidden.buildsLayer)
        #expect(!KeeperConsentDock.Plan.dimmed.buildsLayer, "dimmed 靠 transition 淡出后拿掉，不留透明度 0 的层")
        #expect(KeeperConsentDock.Plan.pinned(fade: 0).buildsLayer)
        #expect(!Self.plan(max: 758).buildsLayer, "滚到底（卡底 = 钉线）= 交接，不建")
        #expect(!Self.plan(max: 757.9999999999999).buildsLayer, "拖过头弹回来停在钉线上面一丁点也不建")
        #expect(Self.plan(max: 760).buildsLayer, "卡底还在钉线下面一点点：钉着")
        #expect(!Self.plan(min: 700, max: 1500).buildsLayer, "卡顶落到条下面（dimmed）：不留层")
    }

    /// 戊 3（2026-12-16）：屏幕上有两张同意卡（旧的答过了、新的没答）时，位置和高按卡的 id 分开存，先写 A 再写 B，读 A 还是 A 的。
    @Test("两张同意卡的高、上下沿按 id 分开存，互不覆盖")
    func probeKeepsEachCardApart() {
        let probe = KeeperConsentFitProbe.shared
        probe.reset()
        defer { probe.reset() }
        let a = UUID(), b = UUID()
        #expect(probe.height(of: a) == nil && probe.edges(of: a) == nil, "没量到 = nil")
        probe.record(cardID: a, frame: CGRect(x: 0, y: 100, width: 300, height: 500))
        probe.record(cardID: b, frame: CGRect(x: 0, y: 700, width: 300, height: 420))
        #expect(probe.height(of: a) == 500)
        #expect(probe.height(of: b) == 420)
        #expect(probe.edges(of: a)?.minY == 100 && probe.edges(of: a)?.maxY == 600, "读 A 还是 A 的")
        #expect(probe.edges(of: b)?.minY == 700 && probe.edges(of: b)?.maxY == 1120)
        // 滚动：B 动了，A 的不变；A 再写一遍，B 的不变。
        probe.record(cardID: b, frame: CGRect(x: 0, y: 650, width: 300, height: 420))
        #expect(probe.edges(of: b)?.minY == 650 && probe.edges(of: a)?.maxY == 600)
        probe.record(cardID: a, frame: CGRect(x: 0, y: 40, width: 300, height: 500))
        #expect(probe.edges(of: a)?.minY == 40 && probe.edges(of: b)?.minY == 650 && probe.height(of: b) == 420)
        // 钉着的那一层按自己这张卡的上下沿算：A 的边放进 B 的 plan 里不会串。
        let planForB = KeeperConsentDock.plan(cardMinY: probe.edges(of: b)?.minY, cardMaxY: probe.edges(of: b)?.maxY,
                                              containerMinY: 0, containerHeight: 874, topInset: 62, keyboard: 0, dockReserve: 0, paperHeight: 62)
        #expect(planForB == .pinned(fade: 18))
    }

    @Test("量不到就不钉")
    func unknownMeansHidden() {
        #expect(Self.plan(min: nil) == .hidden)
        #expect(Self.plan(max: nil) == .hidden)
        #expect(Self.plan(container: nil) == .hidden)
        #expect(Self.plan(max: .nan) == .hidden)
    }

    @Test("去处条出着时（reserve 61）：钉线、可见区一起上移，同意那条往上让")
    func restoreDockMakesRoom() {
        // 钉线 = 874 − 177 = 697
        #expect(Self.plan(max: 700, reserve: 61) == .pinned(fade: 3))
        #expect(Self.plan(max: 697, reserve: 61) == .hidden)
    }

    @Test("两颗钮上下叠：只要有一颗的字在它那一列里放不下（SE 默认字号：内容宽 297，列 115.6 / 173.4）")
    func stackWhenACaptionDoesNotFit() {
        let fr: [CGFloat] = [1, 1.5]
        #expect(!KeeperCardButtonGrid.stacks(idealWidths: [100, 157], fractions: fr, gap: 8, width: 297))
        #expect(KeeperCardButtonGrid.stacks(idealWidths: [120, 157], fractions: fr, gap: 8, width: 297))
        #expect(KeeperCardButtonGrid.stacks(idealWidths: [100, 180], fractions: fr, gap: 8, width: 297))
        #expect(!KeeperCardButtonGrid.stacks(idealWidths: [100, 157, 80], fractions: fr, gap: 8, width: 297), "只管两颗")
    }

    // MARK: - 折叠屏（折叠屏第 ④ 轮）：读这一格的度量
    //
    // 折叠屏上掌柜条摆字时抬 12（不是 8）、条底下那块页底色 104（92 + 12，不是手机的 104 + 8）、掌柜住在一格里（外屏一格 / 横着左格 / 竖着下格），右边还有条那一列。
    // 钉线 = 滚到底时卡底停的地方：会话流底下那一格和钉着的这一层读同一个 `KeeperHome.bottomSpacerHeight(…, pane:)`；这里用壳的摆法表（夹具同 `DuoShellDockTests`）
    // 核：钉线离这一格 foot 顶 4（同手机：卡底停在 foot 顶上面 4 的硬影余量）、卡底到钉线正好交接、顶部安全区只扣盖住这一格的那一截、左右 = 这一格会话流的页边距。

    private static func duoPlan(_ name: String, seq: Int, dual: Bool, safeTop: CGFloat = 0) throws -> DuoShellPlan {
        let r = try DuoFixtures.at(try DuoFixtures.load(name), seq: seq).inputs
        var f = DuoRouterFacts()
        f.arrangement = dual ? .dual : .single
        f.channel = .keeper
        f.mainChannel = .street
        return DuoShellPlan.make(DuoShellPlanInputs(posture: STPostureRules.posture(r), readings: r, safeTop: safeTop, bottomSafe: 34,
                                                    router: f, english: false, appToolCount: 0))
    }

    /// 一格里的同一套检查：钉线、交接、左右。`windowTop` = 夹具那一姿态窗口的顶部安全区。
    private static func checkDuoPane(_ p: DuoShellPlan, windowTop: CGFloat, leading: CGFloat, trailing: CGFloat, _ label: String) {
        let pane = p.keeperMetrics
        let home = p.keeperHome.frame                                   // 会话流的滚动区忽略上下安全区 = 掌柜对话那一层的框
        let spacer = KeeperHome.bottomSpacerHeight(keyboard: 0, dockReserve: 0, pane: pane)
        if spacer != 108 { Issue.record("\(label)：会话流底下那一格 \(spacer)，期望 108（92 + 12 + 4）") }
        let line = home.maxY - spacer                                   // 滚到底时卡底停的地方（场景坐标）
        if p.foot.frame.minY - line != 4 { Issue.record("\(label)：钉线 \(line) 离 foot 顶 \(p.foot.frame.minY) 应是 4") }
        let top = KeeperConsentFit.clippedTopInset(windowTop: windowTop, containerMinY: home.minY)
        func dock(_ cardMaxY: CGFloat) -> KeeperConsentDock.Plan {
            KeeperConsentDock.plan(cardMinY: home.minY + 40, cardMaxY: cardMaxY, containerMinY: home.minY, containerHeight: home.height,
                                   topInset: top, keyboard: 0, dockReserve: 0, paperHeight: KeeperConsentDock.defaultPaperHeight, pane: pane)
        }
        if dock(line) != .hidden { Issue.record("\(label)：卡底到钉线 \(line) 应交接（hidden），得到 \(dock(line))") }
        if dock(line + 9) != .pinned(fade: 9) { Issue.record("\(label)：卡底低 9 应钉着、渐隐 9，得到 \(dock(line + 9))") }
        if dock(line + 300) != .pinned(fade: 18) { Issue.record("\(label)：卡底低 300 应钉着、渐隐 18，得到 \(dock(line + 300))") }
        if pane.pageLeading != leading || pane.pageTrailingWithSpine != trailing {
            Issue.record("\(label)：钉着那一层的左右 \(pane.pageLeading) / \(pane.pageTrailingWithSpine)，期望 \(leading) / \(trailing)（= 会话流 stPagePadding(full: false)）")
        }
    }

    @Test("折叠屏外屏（一格 382 + 条 84）：钉线离格底 108、离 foot 顶 4，卡底到钉线交接；左右 16 / 12（条那一列由壳让出的安全区让开）")
    func duoOuterScreenPinsWhereTheCardRests() throws {
        let p = try Self.duoPlan("duo-1113-out-kb", seq: 3, dual: false)
        // 掌柜对话那一层 = App 列 (0, 0, 466, 678)；foot 顶 = 678 − 104 = 574，钉线 = 678 − 108 = 570
        #expect(p.keeperHome.frame == CGRect(x: 0, y: 0, width: 466, height: 678))
        Self.checkDuoPane(p, windowTop: 0, leading: 16, trailing: 12, "外屏")
    }

    @Test("折叠屏大屏横着、掌柜在左格（455.5）：钉线离格底 108、离 foot 顶 4；左右 16 / 16")
    func duoInnerLandscapeLeftPanePinsWhereTheCardRests() throws {
        let p = try Self.duoPlan("duo-1113-in-land", seq: 3, dual: true)
        // 掌柜格 (0, 0, 455.5, 669)；foot 顶 = 669 − 104 = 565，钉线 = 669 − 108 = 561
        #expect(p.keeperHome.frame == CGRect(x: 0, y: 0, width: 455.5, height: 669))
        Self.checkDuoPane(p, windowTop: 0, leading: 16, trailing: 16, "大屏横 · 左格")
    }

    @Test("折叠屏大屏竖着、掌柜在下格（上格是 App 格）：顶部安全区 82 盖不到下格 ⇒ 不扣；钉线离格底 108、离 foot 顶 4；左右 16 / 16")
    func duoInnerPortraitKeeperPanePinsWhereTheCardRests() throws {
        let p = try Self.duoPlan("duo-1113-in-port", seq: 3, dual: true, safeTop: 82)
        // 掌柜格 = 折痕下缘（455.5 + 40）到屏底：(0, 495.5, 669, 455.5)；foot 顶 = 951 − 104 = 847，钉线 = 951 − 108 = 843
        #expect(p.keeperHome.frame == CGRect(x: 0, y: 495.5, width: 669, height: 455.5))
        #expect(KeeperConsentFit.clippedTopInset(windowTop: 82, containerMinY: 495.5) == 0)
        Self.checkDuoPane(p, windowTop: 82, leading: 16, trailing: 16, "大屏竖 · 下格")
    }

    @Test("手机上这三样的数不变：底下那一格 116、可见区扣的 112、顶部安全区照窗口（滚动区上沿 0 / 还没量到）")
    func phoneNumbersAreUnchanged() {
        #expect(KeeperHome.bottomSpacerHeight(keyboard: 0, dockReserve: 0, pane: .phone) == 116)
        #expect(KeeperHome.consentBottomReserve(keyboard: 0, dockReserve: 0, pane: .phone) == 112)
        #expect(KeeperConsentFit.clippedTopInset(windowTop: 62, containerMinY: 0) == 62)
        #expect(KeeperConsentFit.clippedTopInset(windowTop: 62, containerMinY: nil) == 62)
        #expect(KeeperConsentFit.clippedTopInset(windowTop: 20, containerMinY: 0) == 20)
    }
}
