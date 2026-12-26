//
//  D3aPaneMetricsTests.swift
//  financeTests · iPhone Duo 适配 D3a · `STPaneMetrics`（契约 §6.1）
//
//  ① 默认值 = 手机现在的常数：`STPaneMetrics()`、`.phone`、`EnvironmentValues().stPane` 三者相等，逐项等于 `ST.M`
//     （60 / 74 / 60 三个字面量是 STBackHeader / ShopPayPage 里写的，不在 ST.M 里）。
//  ② 工厂 `.duo(...)` 四种：外屏一格 · 内屏横着的掌柜格 · 内屏竖着的上格（上安全区实测 82，FACTS §6.3）· 撑满两格。
//     每个字段都断言；期望值按契约 §6.1 与 kit.css 1170–1179 / 1219–1221 行手算，不调工厂自己的公式。
//

import Testing
import SwiftUI
@testable import finance

@MainActor
@Suite("D3a · STPaneMetrics", .serialized, .v7Serial)
struct D3aPaneMetricsTests {

    // MARK: ① 默认值

    @Test func threeDefaultsAreEqual() {
        #expect(STPaneMetrics() == STPaneMetrics.phone)
        #expect(EnvironmentValues().stPane == STPaneMetrics.phone)
        #expect(EnvironmentValues().stPane == STPaneMetrics())
    }

    @Test func defaultsAreThePhoneConstants() {
        let m = STPaneMetrics()
        #expect(m.kind == .phone)
        #expect(m.spineWidth == 46)
        #expect(m.spineWidth == ST.M.spineWidth)
        #expect(m.keeperBar == STKeeperBarSpec(height: 58, bottom: 30, leading: 14, trailing: 14))
        #expect(m.keeperBar.height == ST.M.keeperBarHeight)
        #expect(m.keeperBar.bottom == ST.M.keeperBarBottom)
        #expect(m.keeperBar.leading == ST.M.keeperBarInset)
        #expect(m.keeperBar.trailing == ST.M.keeperBarInset)
        #expect(m.footHeight == 104)
        #expect(m.footHeight == ST.M.footHeight)
        #expect(m.pageLeading == 16)
        #expect(m.pageLeading == ST.M.pageLeading)
        #expect(m.pageTrailingWithSpine == 62)
        #expect(m.pageTrailingWithSpine == ST.M.pageTrailingWithSpine)
        #expect(m.pageTrailing == 16)
        #expect(m.pageTrailing == ST.M.pageTrailing)
        #expect(m.statusBarHeight == 54)
        #expect(m.statusBarHeight == ST.M.statusBarHeight)
        #expect(m.channelHeaderTop == 60)
        #expect(m.channelHeaderTop == ST.M.channelHeaderTop)
        #expect(m.backHeaderHeight == 112)
        #expect(m.backHeaderHeight == ST.M.headerHeight)
        // ST.M 里没有的三个：STBackHeader 的 .padding(.top, 60) / .offset(y: 74)、ShopPayPage 的 .padding(.top, 60)
        #expect(m.backHeaderTop == 60)
        #expect(m.backTitleTop == 74)
        #expect(m.shopHeadTop == 60)
        #expect(m.drawsSpine == true)
        #expect(m.rail == nil)
        #expect(m.compactHeight == false)
        #expect(m.crease == nil)
    }

    @Test func railSpecConstants() {
        #expect(STRailSpec.toolSize == 44)
        #expect(STRailSpec.toolGap == 8)
        #expect(STRailSpec.toolsSpacing == 14)
        #expect(STRailSpec.tabsWidth == 48)
        #expect(STRailSpec.fallbackWidth == 84)
    }

    // MARK: ② 工厂

    private let rail84 = STRailSpec(edge: .trailing, width: 84, toolsTop: 174 + STRailSpec.toolsSpacing)

    /// 外屏一格：条在右边、顶上没有横状态栏。页眉几样取 Duo 表（kit.css 1173–1176）；贴着条，标题顶取 20（kit.css 1184）。
    @Test func outerScreenMainPane() {
        let m = STPaneMetrics.duo(kind: .main, topBar: 0, rail: rail84, compactHeight: true)
        #expect(m.kind == .main)
        #expect(m.statusBarHeight == 0)
        #expect(m.channelHeaderTop == 22)
        #expect(m.backHeaderTop == 10)
        #expect(m.backHeaderHeight == 58)
        #expect(m.backTitleTop == 20)               // 贴着条：kit.css 1184
        #expect(m.shopHeadTop == 18)
        #expect(m.pageLeading == 16)
        #expect(m.pageTrailing == 12)
        #expect(m.pageTrailingWithSpine == 12)          // 格里不画竖栏 ⇒ 带竖栏的右边距 = 右边距
        #expect(m.spineWidth == 46)
        #expect(m.drawsSpine == false)
        #expect(m.footHeight == 92)
        #expect(m.keeperBar == STKeeperBarSpec(height: 54, bottom: 24, leading: 14, trailing: 12))
        #expect(m.rail == rail84)
        #expect(m.compactHeight == true)
        #expect(m.crease == nil)
    }

    /// 内屏横着的掌柜格：没有条；右边距 16、掌柜条右边 16（kit.css 1172 / 1179）。
    @Test func innerLandscapeKeeperPane() {
        let m = STPaneMetrics.duo(kind: .keeper, topBar: 0, rail: nil, compactHeight: true)
        #expect(m.kind == .keeper)
        #expect(m.statusBarHeight == 0)
        #expect(m.channelHeaderTop == 22)
        #expect(m.backHeaderTop == 10)
        #expect(m.backHeaderHeight == 58)
        #expect(m.backTitleTop == 25)
        #expect(m.shopHeadTop == 18)
        #expect(m.pageLeading == 16)
        #expect(m.pageTrailing == 16)
        #expect(m.pageTrailingWithSpine == 16)
        #expect(m.spineWidth == 46)
        #expect(m.drawsSpine == false)                  // 只有 .main 且没有条才自己画竖栏
        #expect(m.footHeight == 92)
        #expect(m.keeperBar == STKeeperBarSpec(height: 54, bottom: 24, leading: 14, trailing: 16))
        #expect(m.rail == nil)
        #expect(m.compactHeight == true)
        #expect(m.crease == nil)
    }

    /// 内屏竖着的上格：顶上有横状态栏（上安全区实测 82），页眉顶 = 手机的值 − 54 + 82；格里自己画竖栏（kit.css 1220 / 1221）。
    @Test func innerPortraitTopPane() {
        let m = STPaneMetrics.duo(kind: .main, topBar: 82, rail: nil, compactHeight: true)
        #expect(m.kind == .main)
        #expect(m.statusBarHeight == 82)
        #expect(m.channelHeaderTop == 88)               // 60 − 54 + 82
        #expect(m.backHeaderTop == 88)                  // 60 − 54 + 82
        #expect(m.backHeaderHeight == 140)              // 112 − 54 + 82
        #expect(m.backTitleTop == 102)                  // 74 − 54 + 82
        #expect(m.shopHeadTop == 88)                    // 60 − 54 + 82
        #expect(m.pageLeading == 16)
        #expect(m.pageTrailing == 12)
        #expect(m.pageTrailingWithSpine == 62)
        #expect(m.spineWidth == 46)
        #expect(m.drawsSpine == true)
        #expect(m.footHeight == 92)
        #expect(m.keeperBar == STKeeperBarSpec(height: 54, bottom: 24, leading: 14, trailing: 12))
        #expect(m.rail == nil)
        #expect(m.compactHeight == true)
        #expect(m.crease == nil)
    }

    /// 撑满两格（订阅页、引导）：条在外侧，折痕的框原样带进去，不画竖栏；有条，标题顶 20。
    @Test func spanPaneKeepsCrease() {
        let crease = CGRect(x: 455.5, y: 0, width: 40, height: 669)
        let m = STPaneMetrics.duo(kind: .span, topBar: 0, rail: rail84, compactHeight: true, crease: crease)
        #expect(m.kind == .span)
        #expect(m.statusBarHeight == 0)
        #expect(m.channelHeaderTop == 22)
        #expect(m.backHeaderTop == 10)
        #expect(m.backHeaderHeight == 58)
        #expect(m.backTitleTop == 20)               // 贴着条：kit.css 1184
        #expect(m.shopHeadTop == 18)
        #expect(m.pageLeading == 16)
        #expect(m.pageTrailing == 12)
        #expect(m.pageTrailingWithSpine == 12)
        #expect(m.spineWidth == 46)
        #expect(m.drawsSpine == false)
        #expect(m.footHeight == 92)
        #expect(m.keeperBar == STKeeperBarSpec(height: 54, bottom: 24, leading: 14, trailing: 12))
        #expect(m.rail == rail84)
        #expect(m.compactHeight == true)
        #expect(m.crease == crease)
    }

    /// 没给 crease 就是 nil；compactHeight 给 false 原样带进去。
    @Test func factoryPassesFlagsThrough() {
        let m = STPaneMetrics.duo(kind: .main, topBar: 0, rail: nil, compactHeight: false)
        #expect(m.compactHeight == false)
        #expect(m.crease == nil)
        #expect(m.drawsSpine == true)                   // .main 且没有条
        #expect(m != STPaneMetrics.phone)
    }
}
