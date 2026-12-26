//
//  STPhoneTierTests.swift
//  下一版 · 小屏兼容档（开关进主线 ①）：SE 那一份度量表的纯函数 `STPhoneTier.metrics(windowHeight:safeTop:safeBottom:)`、
//  总开关 `STPhoneTier.enabled`、根上选择函数 `rootMetrics`，以及根（`STNarrowRoot`）真的把度量表写进了 `\.stPane`。
//
//  钉住：
//  ① SE（窗口高 667、上安全区 20、下安全区 0）三档全中，每个字段的数照 DESIGN-ANSWERS-small.md G1 / G2 / G3：
//     G1 顶上收 34（状态栏区高取 20）：statusBarHeight 20、channelHeaderTop 26、backHeaderTop 26、backHeaderHeight 78、backTitleTop 40、shopHeadTop 26、guideTop 30；
//     G2 底下收 16：keeperBar.bottom 14、footHeight 88、dockBottom 16、sheetBottom 16；
//     G3 矮屏：compactHeight true；掌柜条高仍是 58；其余（kind / rail / drawsSpine / 左右边距 / spineWidth / crease / compactFields）不动；
//  ② 三档各自独立（只 G1、只 G2、只 G3 各只动自己那几个字段）；
//  ③ 402 / 440 / 16 / 13 mini 这类（上安全区 > 24、下安全区 > 0、窗口高 ≥ 700）一个字段不动 = `.phone`；
//  ④ 安全区 nil（还没量到）⇒ 不收 G1 / G2；边界（24 / 24.01、0 / 0.01、700 / 699.99）；
//  ⑤ 总开关：`enabled == false`、`rootMetrics(…, enabled: false)` 恒 `.phone`；开着时 = `metrics(…)`；
//  ⑥ 根上的读数：`STNarrow.reading(size:insets:)`（四边全 0 = 没量到 ⇒ nil）、`STWindowReading.fallback`；
//  ⑦ 根真的写了：真 `UIWindow` + `UIHostingController(rootView: Probe.stNarrowRoot())`，375 × 667 / 402 × 874 两种窗口里读 `\.stPane` 都 `== .phone`（总开关关着）；
//     用 `tierEnabled: true` 打开之后，375 × 667 的窗口读到 `compactHeight == true`、402 × 874 读到 false（量到的窗口高真的进了环境值）。
//  ⑧ 折叠屏族（`rootMetrics(…, duo: true)` / `.stNarrowRoot(duo: true)`）：总开关打开后外屏 466 × 678、大屏横 951 × 669、大屏竖 669 × 951、分屏 469 × 669 的根上读数全是 `.phone`
//     （各格自己写各格的）；对照：同样的外屏读数不给 duo（左右安全区 0）落进 SE 那一份；再加的一道保险：量到左右安全区 > 0（横着的窗口、折叠屏外屏的 84）也是 `.phone`；
//     手机表（SE / 402 / 393 / 440 / 13 mini）不给 duo 时结果逐字不变。折叠屏各窗口的数是照任务书写的设的输入，不是量的。
//
//  ⚠️ 各机型的上下安全区数（SE 20 / 0；17 Pro 62 / 34；17 Pro Max 62 / 34；16 59 / 34；13 mini 50 / 34）和窗口高（667 / 874 / 956 / 852 / 812）是这份测试**设的输入，不是量的**：
//  SE、17 Pro 的数和 DESIGN-ANSWERS-small.md、折叠屏支线 D3a-NOTES ③ 表对得上；别的机型的数只要求「上 > 24、下 > 0、高 ≥ 700」这三条成立。
//  跑法：bash scripts/v7/test.sh financeTests/STPhoneTierTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("SE 那一份度量表 + 总开关", .serialized, .v7Serial)
struct STPhoneTierTests {

    private let phone = STPaneMetrics.phone

    // MARK: ① SE 三档全中

    /// SE：窗口高 667、上 20、下 0（设的输入，不是量的）。
    private var se: STPaneMetrics { STPhoneTier.metrics(windowHeight: 667, safeTop: 20, safeBottom: 0) }

    @Test func seG1TopShrinksBy34() {
        let m = se
        #expect(m.statusBarHeight == 20)        // 竖栏顶 54 → 20
        #expect(m.channelHeaderTop == 26)       // 60 → 26
        #expect(m.backHeaderTop == 26)          // 60 → 26
        #expect(m.backHeaderHeight == 78)       // 112 → 78
        #expect(m.backTitleTop == 40)           // 74 → 40
        #expect(m.shopHeadTop == 26)            // 60 → 26
        #expect(m.guideTop == 30)               // 64 → 30
    }

    @Test func seG2BottomShrinks() {
        let m = se
        #expect(m.keeperBar.bottom == 14)       // 30 → 14
        #expect(m.footHeight == 88)             // 104 → 88（竖栏离底跟着它）
        #expect(m.dockBottom == 16)             // 30 → 16
        #expect(m.sheetBottom == 16)            // 34 → 16
    }

    @Test func seG3ShortScreenOn() {
        #expect(se.compactHeight == true)
    }

    @Test func seKeepsTheRest() {
        let m = se
        #expect(m.kind == .phone)
        #expect(m.keeperBar.height == 58)       // G3 表：掌柜条高「58，不变」
        #expect(m.keeperBar.leading == 14)
        #expect(m.keeperBar.trailing == 14)
        #expect(m.pageLeading == 16)
        #expect(m.pageTrailing == 16)
        #expect(m.pageTrailingWithSpine == 62)
        #expect(m.spineWidth == 46)
        #expect(m.drawsSpine == true)
        #expect(m.rail == nil)
        #expect(m.crease == nil)
        #expect(m.compactFields == false)
    }

    /// 整张表一次对：SE 的每一个字段（按字段，不省）。
    @Test func seWholeTable() {
        var want = STPaneMetrics()
        want.statusBarHeight = 20
        want.channelHeaderTop = 26
        want.backHeaderTop = 26
        want.backHeaderHeight = 78
        want.backTitleTop = 40
        want.shopHeadTop = 26
        want.guideTop = 30
        want.keeperBar = STKeeperBarSpec(height: 58, bottom: 14, leading: 14, trailing: 14)
        want.footHeight = 88
        want.dockBottom = 16
        want.sheetBottom = 16
        want.compactHeight = true
        #expect(se == want)
    }

    // MARK: ② 三档各自独立

    /// 只 G1：上 20、下 34、高 812（设的输入）⇒ 只动顶上那 7 个。
    @Test func onlyG1() {
        let m = STPhoneTier.metrics(windowHeight: 812, safeTop: 20, safeBottom: 34)
        var want = phone
        want.statusBarHeight = 20
        want.channelHeaderTop = 26
        want.backHeaderTop = 26
        want.backHeaderHeight = 78
        want.backTitleTop = 40
        want.shopHeadTop = 26
        want.guideTop = 30
        #expect(m == want)
    }

    /// 只 G2：上 62、下 0、高 874（设的输入）⇒ 只动底下那 4 个。
    @Test func onlyG2() {
        let m = STPhoneTier.metrics(windowHeight: 874, safeTop: 62, safeBottom: 0)
        var want = phone
        want.keeperBar.bottom = 14
        want.footHeight = 88
        want.dockBottom = 16
        want.sheetBottom = 16
        #expect(m == want)
    }

    /// 只 G3：上 62、下 34、高 690（设的输入）⇒ 只开 compactHeight。
    @Test func onlyG3() {
        let m = STPhoneTier.metrics(windowHeight: 690, safeTop: 62, safeBottom: 34)
        var want = phone
        want.compactHeight = true
        #expect(m == want)
    }

    // MARK: ③ 别的手机 = .phone

    @Test func iPhone17Pro402() {          // 设的输入：402 × 874，上 62、下 34
        #expect(STPhoneTier.metrics(windowHeight: 874, safeTop: 62, safeBottom: 34) == phone)
    }

    @Test func iPhone17ProMax440() {       // 设的输入：440 × 956，上 62、下 34
        #expect(STPhoneTier.metrics(windowHeight: 956, safeTop: 62, safeBottom: 34) == phone)
    }

    @Test func iPhone16With393() {         // 设的输入：393 × 852，上 59、下 34
        #expect(STPhoneTier.metrics(windowHeight: 852, safeTop: 59, safeBottom: 34) == phone)
    }

    @Test func iPhone13Mini375() {         // 设的输入：375 × 812，上 50、下 34
        #expect(STPhoneTier.metrics(windowHeight: 812, safeTop: 50, safeBottom: 34) == phone)
    }

    // MARK: ④ 安全区 nil 与边界

    /// 安全区读不到（第一帧窗口还没排好）⇒ 不收 G1 / G2；G3 只认窗口高。
    @Test func nilSafeAreaDoesNotShrink() {
        #expect(STPhoneTier.metrics(windowHeight: 874, safeTop: nil, safeBottom: nil) == phone)
        var onlyG3 = phone
        onlyG3.compactHeight = true
        #expect(STPhoneTier.metrics(windowHeight: 667, safeTop: nil, safeBottom: nil) == onlyG3)
    }

    @Test func nilOneSideOnlyDisablesThatSide() {
        let topNil = STPhoneTier.metrics(windowHeight: 874, safeTop: nil, safeBottom: 0)
        #expect(topNil.statusBarHeight == 54)
        #expect(topNil.footHeight == 88)
        let bottomNil = STPhoneTier.metrics(windowHeight: 874, safeTop: 20, safeBottom: nil)
        #expect(bottomNil.statusBarHeight == 20)
        #expect(bottomNil.footHeight == 104)
    }

    @Test func safeTopBoundary() {
        #expect(STPhoneTier.metrics(windowHeight: 874, safeTop: 24, safeBottom: 34).statusBarHeight == 20)       // ≤ 24 收
        #expect(STPhoneTier.metrics(windowHeight: 874, safeTop: 24.01, safeBottom: 34).statusBarHeight == 54)    // > 24 不收
    }

    @Test func safeBottomBoundary() {
        #expect(STPhoneTier.metrics(windowHeight: 874, safeTop: 62, safeBottom: 0).footHeight == 88)             // = 0 收
        #expect(STPhoneTier.metrics(windowHeight: 874, safeTop: 62, safeBottom: 0.01).footHeight == 104)         // > 0 不收
    }

    @Test func windowHeightBoundary() {
        #expect(STPhoneTier.metrics(windowHeight: 699.99, safeTop: 62, safeBottom: 34).compactHeight == true)    // < 700 开
        #expect(STPhoneTier.metrics(windowHeight: 700, safeTop: 62, safeBottom: 34).compactHeight == false)      // = 700 不开
    }

    @Test func constantsMatchTheDesignAnswers() {
        #expect(STPhoneTier.homeButtonSafeTopMax == 24)
        #expect(STPhoneTier.homeButtonStatusBar == 20)
        #expect(STPhoneTier.homeIndicatorlessKeeperBarBottom == 14)
        #expect(STPhoneTier.homeIndicatorlessFoot == 88)
        #expect(STPhoneTier.homeIndicatorlessDockBottom == 16)
        #expect(STPhoneTier.homeIndicatorlessSheetBottom == 16)
        #expect(STPhoneTier.shortWindowBelow == 700)
    }

    // MARK: ⑤ 总开关

    @Test func masterSwitchIsOn() {
        #expect(STPhoneTier.enabled == true)
    }

    /// `enabled` 参数传 false 恒 `.phone`；不传 = 总开关（开着）⇒ SE 读数落进 SE 那一份，读不到窗口（fallback）仍是 `.phone`。
    @Test func rootMetricsIsPhoneWhenTheParameterIsOff() {
        let seReading = STWindowReading(width: 375, height: 667, safeTop: 20, safeBottom: 0)     // 设的输入
        #expect(STPhoneTier.rootMetrics(seReading, enabled: false) == phone)
        #expect(STPhoneTier.rootMetrics(seReading) == se)                                       // 默认 = 总开关（开着）
        #expect(STPhoneTier.rootMetrics(.fallback, enabled: false) == phone)
        #expect(STPhoneTier.rootMetrics(.fallback) == phone)
    }

    @Test func rootMetricsFollowsTheWindowWhenOn() {
        let seReading = STWindowReading(width: 375, height: 667, safeTop: 20, safeBottom: 0)     // 设的输入
        #expect(STPhoneTier.rootMetrics(seReading, enabled: true) == se)
        let pro = STWindowReading(width: 402, height: 874, safeTop: 62, safeBottom: 34)          // 设的输入
        #expect(STPhoneTier.rootMetrics(pro, enabled: true) == phone)
        #expect(STPhoneTier.rootMetrics(.fallback, enabled: true) == phone)
    }

    // MARK: ⑧ 折叠屏族：根上恒给手机常数（总开关开着也一样）

    /// 折叠屏各窗口的读数（设的输入，不是量的）：外屏 466 × 678（上 0、下 34、右 84）、大屏横 951 × 669、大屏竖 669 × 951（上 82、下 34）、分屏 469 × 669。
    private var duoReadings: [(name: String, reading: STWindowReading)] {
        [("外屏", STWindowReading(width: 466, height: 678, safeTop: 0, safeBottom: 34, safeLeft: 0, safeRight: 84)),
         ("大屏横", STWindowReading(width: 951, height: 669, safeTop: 0, safeBottom: 34, safeLeft: 0, safeRight: 0)),
         ("大屏竖", STWindowReading(width: 669, height: 951, safeTop: 82, safeBottom: 34, safeLeft: 0, safeRight: 0)),
         ("分屏", STWindowReading(width: 469, height: 669, safeTop: 0, safeBottom: 34, safeLeft: 0, safeRight: 0))]
    }

    @Test func rootMetricsIsPhoneForTheDuoFamilyEvenWhenOn() {
        for (name, r) in duoReadings {
            #expect(STPhoneTier.rootMetrics(r, enabled: true, duo: true) == phone, "\(name)：总开关开着、给 duo ⇒ 手机常数")
            #expect(STPhoneTier.rootMetrics(r, enabled: false, duo: true) == phone, "\(name)：总开关关着当然也是")
        }
    }

    /// 对照：同样的外屏 / 分屏读数不给 duo、左右安全区 0 ⇒ 落进 SE 那一份（上安全区 0 ≤ 24 收顶、窗口高 < 700 矮屏；下 34 不收）。
    @Test func theSameWindowWithoutDuoFallsIntoTheSEShare() {
        for (name, w, h) in [("外屏", 466.0, 678.0), ("大屏横", 951.0, 669.0), ("分屏", 469.0, 669.0)] {
            let r = STWindowReading(width: CGFloat(w), height: CGFloat(h), safeTop: 0, safeBottom: 34, safeLeft: 0, safeRight: 0)
            let got = STPhoneTier.rootMetrics(r, enabled: true)
            #expect(got != phone, "\(name)：对照该落进 SE 那一份")
            #expect(got == STPhoneTier.metrics(windowHeight: CGFloat(h), safeTop: 0, safeBottom: 34))
            #expect(got.compactHeight == true && got.statusBarHeight == 20, "\(name)：矮屏 + 顶上收")
        }
    }

    /// 保险：量到左右安全区 > 0 也是手机常数（总开关开着、不给 duo）：折叠屏外屏的 84、横着的 iPhone（左右 62）。
    @Test func sideInsetsAlsoGivePhone() {
        let outer = STWindowReading(width: 466, height: 678, safeTop: 0, safeBottom: 34, safeLeft: 0, safeRight: 84)
        #expect(outer.hasSideInsets)
        #expect(STPhoneTier.rootMetrics(outer, enabled: true) == phone)
        let landscape = STNarrow.reading(size: CGSize(width: 874, height: 402), insets: UIEdgeInsets(top: 0, left: 62, bottom: 21, right: 62))   // 设的输入
        #expect(landscape.hasSideInsets && landscape.safeLeft == 62 && landscape.safeRight == 62)
        #expect(STPhoneTier.rootMetrics(landscape, enabled: true) == phone)
        // 只有一侧 > 0 也算
        #expect(STWindowReading(width: 466, height: 678, safeTop: 0, safeBottom: 34, safeLeft: 12, safeRight: 0).hasSideInsets)
        // 竖屏 iPhone：左右 0 / nil ⇒ 不触发
        #expect(STWindowReading(width: 375, height: 667, safeTop: 20, safeBottom: 0, safeLeft: 0, safeRight: 0).hasSideInsets == false)
        #expect(STWindowReading(width: 375, height: 667, safeTop: 20, safeBottom: 0).hasSideInsets == false, "没量到（nil）不触发")
    }

    /// 手机表（不给 duo、左右安全区 0）逐字不变：SE 落进 SE 那一份，别的机型 = 手机常数。
    @Test func phoneTableIsUnchangedWithoutDuo() {
        // 设的输入：SE 375 × 667（20 / 0）、17 Pro 402 × 874（62 / 34）、16 393 × 852（59 / 34）、17 Pro Max 440 × 956（62 / 34）、13 mini 375 × 812（50 / 34）
        let se = STWindowReading(width: 375, height: 667, safeTop: 20, safeBottom: 0, safeLeft: 0, safeRight: 0)
        #expect(STPhoneTier.rootMetrics(se, enabled: true) == STPhoneTier.metrics(windowHeight: 667, safeTop: 20, safeBottom: 0))
        #expect(STPhoneTier.rootMetrics(se, enabled: true) != phone)
        for (w, h, top) in [(402.0, 874.0, 62.0), (393.0, 852.0, 59.0), (440.0, 956.0, 62.0), (375.0, 812.0, 50.0)] {
            let r = STWindowReading(width: CGFloat(w), height: CGFloat(h), safeTop: CGFloat(top), safeBottom: 34, safeLeft: 0, safeRight: 0)
            #expect(STPhoneTier.rootMetrics(r, enabled: true) == phone, "\(w) × \(h)")
            #expect(STPhoneTier.rootMetrics(r, enabled: true, duo: false) == phone)
        }
        // 开关关着：恒手机常数
        #expect(STPhoneTier.rootMetrics(se, enabled: false) == phone)
    }

    // MARK: ⑥ 根上的读数

    @Test func readingTurnsAllZeroInsetsIntoNil() {
        let r = STNarrow.reading(size: CGSize(width: 402, height: 874), insets: .zero)
        #expect(r.width == 402)
        #expect(r.height == 874)
        #expect(r.safeTop == nil)
        #expect(r.safeBottom == nil)
        #expect(r.safeLeft == nil && r.safeRight == nil)
    }

    @Test func readingKeepsMeasuredInsets() {
        let r = STNarrow.reading(size: CGSize(width: 375, height: 667), insets: UIEdgeInsets(top: 20, left: 0, bottom: 0, right: 0))   // 设的输入：SE
        #expect(r.safeTop == 20)
        #expect(r.safeBottom == 0)          // 上不是 0 ⇒ 量到了；下 0 是真的 0（SE）
        let rotated = STNarrow.reading(size: CGSize(width: 874, height: 402), insets: UIEdgeInsets(top: 0, left: 62, bottom: 21, right: 62))   // 设的输入
        #expect(rotated.safeTop == 0)
        #expect(rotated.safeBottom == 21)
        #expect(r.safeLeft == 0 && r.safeRight == 0, "竖屏 SE：左右量到了、是 0")
        #expect(rotated.safeLeft == 62 && rotated.safeRight == 62)
    }

    @Test func fallbackIs402By874() {
        let f = STWindowReading.fallback
        #expect(f.width == 402)
        #expect(f.height == 874)
        #expect(f.safeTop == nil)
        #expect(f.safeBottom == nil)
    }

    // MARK: ⑦ 根真的写了（UIHostingController 里真排一次）

    /// 读环境值的小视图：每次读到的值都写进盒子（起始值读的是测试宿主 App 自己的窗口，随后 `onGeometryChange` 才量到这个窗口，所以看最后一次）。
    private final class Box { var value: STPaneMetrics? }
    private struct Probe: View {
        let box: Box
        @Environment(\.stPane) private var pane
        var body: some View {
            Color.clear.onChange(of: pane, initial: true) { _, v in box.value = v }
        }
    }

    private func spin(_ seconds: TimeInterval, _ host: UIViewController) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            host.view.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
    }

    private func window(width: CGFloat, height: CGFloat) -> UIWindow {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let w = scene.map { UIWindow(windowScene: $0) } ?? UIWindow(frame: .zero)
        w.frame = CGRect(x: 0, y: 0, width: width, height: height)
        return w
    }

    private func readPane(width: CGFloat, height: CGFloat, tierEnabled: Bool? = nil, duo: Bool = false) -> STPaneMetrics? {
        let box = Box()
        let w = window(width: width, height: height)
        let host: UIHostingController<AnyView>
        if let tierEnabled {
            host = UIHostingController(rootView: AnyView(Probe(box: box).stNarrowRoot(tierEnabled: tierEnabled, duo: duo)))
        } else {
            host = UIHostingController(rootView: AnyView(Probe(box: box).stNarrowRoot()))
        }
        w.rootViewController = host
        w.isHidden = false
        host.view.frame = w.bounds
        spin(0.4, host)
        w.isHidden = true
        return box.value
    }

    @Test func rootWritesThePhoneConstantsWhenTheTierParameterIsOff() {
        #expect(readPane(width: 375, height: 667, tierEnabled: false) == phone)
        #expect(readPane(width: 402, height: 874, tierEnabled: false) == phone)
    }

    @Test func rootPutsTheMeasuredWindowHeightIntoTheEnvironmentWhenOn() {
        let short = readPane(width: 375, height: 667, tierEnabled: true)
        #expect(short?.compactHeight == true)           // 667 < 700（G3）
        let tall = readPane(width: 402, height: 874, tierEnabled: true)
        #expect(tall?.compactHeight == false)           // 874 ≥ 700
    }

    /// 折叠屏族：总开关打开、窗口高 678 < 700，不给 duo 读到矮屏（SE 那一份的 G3），给 duo 读到的是手机常数（`compactHeight == false`、整张表 == `.phone`）。
    @Test func rootWritesThePhoneConstantForTheDuoFamilyEvenWhenOn() {
        let notDuo = readPane(width: 402, height: 678, tierEnabled: true)
        #expect(notDuo?.compactHeight == true, "对照：不给 duo，678 高的窗口落进矮屏档")
        let duo = readPane(width: 402, height: 678, tierEnabled: true, duo: true)
        #expect(duo == phone, "给 duo：根上恒是手机常数")
        #expect(readPane(width: 402, height: 678, tierEnabled: false, duo: true) == phone)
    }

    // MARK: ⑨ 总开关一开：根上选择函数（寅）

    /// iPad 兼容窗口：410 × 1180（设的输入，不是量的；上安全区实测值见 `STPhoneTier.swift` 的 iPad 一段）。
    private func padReading(top: CGFloat?, bottom: CGFloat? = 20, left: CGFloat? = 0, right: CGFloat? = 0) -> STWindowReading {
        STWindowReading(width: 410, height: 1180, safeTop: top, safeBottom: bottom, safeLeft: left, safeRight: right, isPadCompat: true)
    }

    @Test func rootMetricsOnForTheFourPhoneKinds() {
        // SE（667 高、上 20、下 0）= G1 + G2 + G3 全部数
        let seReading = STWindowReading(width: 375, height: 667, safeTop: 20, safeBottom: 0, safeLeft: 0, safeRight: 0)
        let got = STPhoneTier.rootMetrics(seReading, enabled: true)
        #expect(got == se)
        #expect(got.statusBarHeight == 20 && got.guideTop == 30 && got.keeperBar.bottom == 14 && got.footHeight == 88 && got.compactHeight)
        // 402（874、上 62、下 34）、393（852、上 59、下 34）= .phone
        #expect(STPhoneTier.rootMetrics(STWindowReading(width: 402, height: 874, safeTop: 62, safeBottom: 34, safeLeft: 0, safeRight: 0), enabled: true) == phone)
        #expect(STPhoneTier.rootMetrics(STWindowReading(width: 393, height: 852, safeTop: 59, safeBottom: 34, safeLeft: 0, safeRight: 0), enabled: true) == phone)
        // 折叠屏恒 .phone
        for (_, r) in duoReadings { #expect(STPhoneTier.rootMetrics(r, enabled: true, duo: true) == phone) }
        // enabled 传 false 恒 .phone（不管读数是 SE 还是 iPad 兼容窗口）
        #expect(STPhoneTier.rootMetrics(seReading, enabled: false) == phone)
        #expect(STPhoneTier.rootMetrics(padReading(top: 24), enabled: false) == phone)
    }

    @Test func topShiftIsZeroOnPhonesMinus34OnSEAndPlus16OnPad() {
        #expect(phone.topShift == 0)
        #expect(se.topShift == -34)
        #expect(STPhoneTier.metrics(windowHeight: 1180, safeTop: 24, safeBottom: 20, padCompat: true).topShift == 16)
        // 折叠屏的格恒 0（顶由壳按格量）
        #expect(STPaneMetrics.duo(kind: .main, topBar: 0, rail: nil, compactHeight: false).topShift == 0)
        #expect(STPaneMetrics.duo(kind: .keeper, topBar: 82, rail: nil, compactHeight: false).topShift == 0)
    }

    /// iPad 兼容窗口（上安全区 < 66）：只顶上七个字段 +16，别的一个不动（底下、矮屏都不动）。
    @Test func padCompatShiftsOnlyTheTopBy16() {
        let m = STPhoneTier.rootMetrics(padReading(top: 24), enabled: true)
        var want = phone
        want.statusBarHeight = 70
        want.channelHeaderTop = 76
        want.backHeaderTop = 76
        want.shopHeadTop = 76
        want.backHeaderHeight = 128
        want.backTitleTop = 90
        want.guideTop = 80
        #expect(m == want)
        #expect(m.topShift == 16)
        // 上安全区 24（≤ 24）也不走 G1（那是 Home 键机型的收法）
        #expect(STPhoneTier.rootMetrics(padReading(top: 20), enabled: true) == want)
        // 上安全区读不到（nil）也是 +16
        #expect(STPhoneTier.rootMetrics(padReading(top: nil, bottom: nil), enabled: true) == want)
    }

    /// iPad 兼容窗口上安全区已经 ≥ 66：让到「安全区 + 6」，不再另加 16。
    @Test func padCompatWithTallSafeTopLeavesRoomBelowIt() {
        let m = STPhoneTier.rootMetrics(padReading(top: 70), enabled: true)    // 设的输入：70 + 6 − 60 = 16
        #expect(m.topShift == 16)
        let m2 = STPhoneTier.rootMetrics(padReading(top: 80), enabled: true)   // 80 + 6 − 60 = 26
        #expect(m2.statusBarHeight == 54 + 26 && m2.channelHeaderTop == 60 + 26 && m2.guideTop == 64 + 26 && m2.backTitleTop == 74 + 26)
        #expect(m2.backHeaderHeight == 112 + 26 && m2.topShift == 26)
        #expect(STPhoneTier.rootMetrics(padReading(top: 66), enabled: true).topShift == 12, "边界：66 起按安全区 + 6")
        #expect(STPhoneTier.rootMetrics(padReading(top: 65.99), enabled: true).topShift == 16)
    }

    /// 兼容窗口就算量到了左右安全区，`padCompat` 也先于那道保险；不是兼容窗口的照旧恒 .phone。
    @Test func padCompatComesBeforeTheSideInsetsGuard() {
        let withSides = padReading(top: 24, left: 10, right: 10)
        #expect(withSides.hasSideInsets)
        #expect(STPhoneTier.rootMetrics(withSides, enabled: true).topShift == 16)
        var notCompat = withSides
        notCompat.isPadCompat = false
        #expect(STPhoneTier.rootMetrics(notCompat, enabled: true) == phone)
        // 折叠屏族恒 .phone：不管读数怎么写
        #expect(STPhoneTier.rootMetrics(withSides, enabled: true, duo: true) == phone)
    }

    @Test func padCompatDetection() {
        #expect(STNarrow.isPadCompat(idiom: .phone, model: "iPad"))                 // iPhone 兼容窗口：idiom 报 .phone、model 报 iPad
        #expect(!STNarrow.isPadCompat(idiom: .phone, model: "iPhone"))
        #expect(!STNarrow.isPadCompat(idiom: .pad, model: "iPad"))                  // 通用 App 在 iPad 上 idiom 是 .pad，不是兼容窗口
        #expect(STNarrow.reading(size: CGSize(width: 410, height: 1180), insets: UIEdgeInsets(top: 24, left: 0, bottom: 20, right: 0), isPadCompat: true).isPadCompat)
        #expect(!STNarrow.reading(size: CGSize(width: 402, height: 874), insets: .zero).isPadCompat)
        #expect(STWindowReading.fallback.isPadCompat == false)
    }

    // MARK: 第 ⑤ 轮 · 根上什么时候重读安全区（`STNarrowGeometryKey`，扫描 S6；加固：不跟上边，复核 2）

    /// 尺寸不变、左 / 右安全区变了 ⇒ 跟的值变了 ⇒ 重读（`onGeometryChange` 只在值变了时调 action）；只有上边变 ⇒ 跟的值不变 ⇒ 不重读。
    /// 设的输入：折叠屏外屏 466 × 678（实测：上 0、下 34、右 84，FACTS）；竖条从右边换到左边 / 竖条没了 / 上边多出 20，窗口大小都不变。
    @Test func sideInsetChangeWithTheSameWindowRereads() {
        let right = STNarrowGeometryKey(size: CGSize(width: 382, height: 644), insets: EdgeInsets(top: 0, leading: 0, bottom: 34, trailing: 84))
        let left = STNarrowGeometryKey(size: CGSize(width: 382, height: 644), insets: EdgeInsets(top: 0, leading: 84, bottom: 34, trailing: 0))
        #expect(right.window == CGSize(width: 466, height: 678) && left.window == right.window, "窗口大小没变")
        #expect(right != left, "竖条换边 ⇒ 重读")
        let noBar = STNarrowGeometryKey(size: CGSize(width: 466, height: 644), insets: EdgeInsets(top: 0, leading: 0, bottom: 34, trailing: 0))
        #expect(noBar.window == right.window && noBar != right, "竖条没了（内容宽等量变大）⇒ 重读")
        let topMoved = STNarrowGeometryKey(size: CGSize(width: 382, height: 624), insets: EdgeInsets(top: 20, leading: 0, bottom: 34, trailing: 84))
        #expect(topMoved.window == right.window && topMoved == right, "只有上边安全区变了 ⇒ 不重读（加固：不跟上边）")
    }

    /// 键盘起来（下边安全区变大、内容高等量变小）⇒ 跟的值不变 ⇒ 不重读，和改前一样。设的输入：402 × 874、上 62 / 下 34，键盘 336。
    @Test func keyboardOnlyDoesNotReread() {
        let idle = STNarrowGeometryKey(size: CGSize(width: 402, height: 778), insets: EdgeInsets(top: 62, leading: 0, bottom: 34, trailing: 0))
        let keyboard = STNarrowGeometryKey(size: CGSize(width: 402, height: 476), insets: EdgeInsets(top: 62, leading: 0, bottom: 336, trailing: 0))
        #expect(idle == keyboard)
    }

    /// 普通 iPhone（只许竖着，左右安全区恒为 0）：任意两条读数，新的跟的值相等 ⇔ 改前跟的窗口大小（大小 + 四边安全区）相等 ⇒ 一次新的重读都没有。
    /// 设的输入：17 Pro 402 × 874（上 62 / 下 34）、16 393 × 852（上 59 / 下 34）、SE 375 × 667（上 20 / 下 0），
    /// 外加 SE 藏状态栏（上 0）、17 Pro 键盘起来（下 336）、SE 键盘起来（下 216）。
    @Test func phoneKeyChangesExactlyWhenTheOldWindowSizeDoes() {
        let phones: [(CGSize, EdgeInsets)] = [
            (CGSize(width: 402, height: 778), EdgeInsets(top: 62, leading: 0, bottom: 34, trailing: 0)),
            (CGSize(width: 393, height: 759), EdgeInsets(top: 59, leading: 0, bottom: 34, trailing: 0)),
            (CGSize(width: 375, height: 647), EdgeInsets(top: 20, leading: 0, bottom: 0, trailing: 0)),
            (CGSize(width: 375, height: 667), EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0)),
            (CGSize(width: 402, height: 476), EdgeInsets(top: 62, leading: 0, bottom: 336, trailing: 0)),
            (CGSize(width: 375, height: 431), EdgeInsets(top: 20, leading: 0, bottom: 216, trailing: 0)),
        ]
        func before(_ p: (CGSize, EdgeInsets)) -> CGSize {
            CGSize(width: p.0.width + p.1.leading + p.1.trailing, height: p.0.height + p.1.top + p.1.bottom)
        }
        for a in phones {
            let key = STNarrowGeometryKey(size: a.0, insets: a.1)
            #expect(key.window == before(a))
            #expect(key.leading == 0 && key.trailing == 0)
            for b in phones {
                let same = STNarrowGeometryKey(size: a.0, insets: a.1) == STNarrowGeometryKey(size: b.0, insets: b.1)
                if same != (before(a) == before(b)) { Issue.record("\(a) 对 \(b)：新的相等 = \(same)，改前相等 = \(before(a) == before(b))") }
            }
        }
    }

    /// 挂真窗口数根重读了几次（`STNarrowRoot(onReread:)`，App 里不传）：只动宿主的 `additionalSafeAreaInsets` 和窗口大小。
    private final class Rereads { var keys: [STNarrowGeometryKey] = [] }

    @Test func rootOnARealWindowRereadsOnlyForSizeOrSideInsets() {
        let log = Rereads()
        let w = window(width: 402, height: 874)
        let host = UIHostingController(rootView: AnyView(Color.clear.modifier(STNarrowRoot(tierEnabled: true, duo: false, onReread: { log.keys.append($0) }))))
        w.rootViewController = host
        w.isHidden = false
        host.view.frame = w.bounds
        spin(0.4, host)
        defer { w.isHidden = true }
        let start = log.keys.count
        #expect(start >= 1, "挂上时读过")

        host.additionalSafeAreaInsets = UIEdgeInsets(top: 20, left: 0, bottom: 0, right: 0)
        spin(0.3, host)
        #expect(log.keys.count == start, "只有上边变（SE 藏 / 露状态栏那种）⇒ 不重读")
        host.additionalSafeAreaInsets = UIEdgeInsets(top: 0, left: 0, bottom: 300, right: 0)
        spin(0.3, host)
        #expect(log.keys.count == start, "只有下边变（键盘那种）⇒ 不重读")
        host.additionalSafeAreaInsets = .zero
        spin(0.3, host)
        #expect(log.keys.count == start, "回到原样 ⇒ 不重读")

        host.additionalSafeAreaInsets = UIEdgeInsets(top: 0, left: 84, bottom: 0, right: 0)
        spin(0.3, host)
        let afterLeft = log.keys.count
        #expect(afterLeft > start, "左边变 ⇒ 重读")
        #expect(log.keys.last?.leading == 84)
        host.additionalSafeAreaInsets = UIEdgeInsets(top: 0, left: 0, bottom: 0, right: 84)
        spin(0.3, host)
        let afterRight = log.keys.count
        #expect(afterRight > afterLeft, "竖条换到右边 ⇒ 重读")
        #expect(log.keys.last?.trailing == 84 && log.keys.last?.leading == 0)

        w.frame = CGRect(x: 0, y: 0, width: 402, height: 700)
        host.view.frame = w.bounds
        spin(0.3, host)
        #expect(log.keys.count > afterRight, "尺寸变 ⇒ 重读")
        #expect(log.keys.last?.window.height == 700)
    }
}
