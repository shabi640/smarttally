//
//  STPaneMetricsDefaultsTests.swift
//  下一版 · 小屏兼容档（把折叠屏支线的度量表搬进主线）：`STPaneMetrics.phone` 的每一个字段 = 主线现在写死在各部件里的那个数。
//
//  为什么要这份：这一批里任何一台手机上都不许变长相。度量表在手机上的默认值要是和部件里写死的数差一点，
//  以后部件改成读表的那一天，整台手机就悄悄变样了。所以这里逐字段写字面量，每条注释写明这个数原来写死在主线哪个文件哪一行；
//  行号一律是 `9e0972d9`（度量表搬进来之前的那个头）上的。之后 f39624d8 / 8ae561e2 / b67d9e85 / 68e9c9a6 / 4838838b 五笔把部件改成读表，
//  改过的文件行号已经挪了，所以注释写成「原来写死在 <文件>:<行>（9e0972d9），现在读 <字段>」；没动过的文件（Tokens / STSpine / KeeperAILabel / 三个店页）行号现在的头上也一样。
//  部件那边的数以后要是改了，来这里一起改。
//  这份只钉默认值；折叠屏支线的工厂 `.duo(...)` 那些在 `D3aPaneMetricsTests`（从支线逐字搬来，不改一字）。
//
//  跑法：bash scripts/v7/test.sh financeTests/STPaneMetricsDefaultsTests
//

import Testing
import SwiftUI
@testable import finance

@MainActor
@Suite("STPaneMetrics 默认值 = 主线写死的数", .v7Serial)
struct STPaneMetricsDefaultsTests {

    private let m = STPaneMetrics.phone

    @Test func kindIsPhone() {
        #expect(m.kind == .phone)                       // 主线没有「几号格」这个概念；手机永远是 .phone
    }

    // MARK: 顶上

    @Test func statusBarHeightIs54() {
        #expect(m.statusBarHeight == 54)                // Tokens.swift:130 `statusBarHeight`（没动过）；竖栏顶原来写死在 StreetShell.swift:132 `.padding(.top, ST.M.statusBarHeight)`（9e0972d9），现在读 `pane.statusBarHeight`
        #expect(m.statusBarHeight == ST.M.statusBarHeight)
    }

    @Test func channelHeaderTopIs60() {
        #expect(m.channelHeaderTop == 60)               // 原来写死在 STChannelHeader.swift:64 `.padding(.top, 60)`（9e0972d9），现在读 `pane.channelHeaderTop`；Tokens.swift:126 `channelHeaderTop`（没动过）
        #expect(m.channelHeaderTop == ST.M.channelHeaderTop)
    }

    @Test func backHeaderIs60Plus52AndTitle74() {
        let top: CGFloat = 60
        let row: CGFloat = 52
        #expect(m.backHeaderTop == 60)                  // 原来写死在 STBackHeader.swift:94 `.padding(.top, 60)`（宽支）、STBackHeader.swift:130 `STBackHeaderLayout.topPadding`（窄支）（9e0972d9），现在宽支读 `pane.backHeaderTop`、窄支由 `STBackHeaderNarrow` 按表传进 `topPadding`
        #expect(m.backHeaderTop == top)
        #expect(m.backHeaderHeight == 112)              // Tokens.swift:126 `headerHeight`
        #expect(m.backHeaderHeight == ST.M.headerHeight)
        #expect(m.backHeaderHeight - m.backHeaderTop == row)   // 原来写死在 STBackHeader.swift:93 `.frame(height: 52)`（宽支）、STBackHeader.swift:131 `rowHeight`（窄支）（9e0972d9），现在都读 `pane.backHeaderHeight - pane.backHeaderTop`
        #expect(m.backTitleTop == 74)                   // 原来写死在 STBackHeader.swift:97 `.offset(x: …, y: 74)`（宽支）、STBackHeader.swift:132 `titleTop`（窄支）（9e0972d9），现在都读 `pane.backTitleTop`
    }

    @Test func shopHeadTopIs60() {
        #expect(m.shopHeadTop == 60)                    // ShopPayPage.swift:451、NewShopPage.swift:112、STShopPayPage.swift:46 三处 `.padding(.top, 60)`（这三个文件没动过，行号现在也一样；还没有部件读 `shopHeadTop`）
    }

    @Test func guideTopIs64() {
        #expect(m.guideTop == 64)                       // 原来写死在 STGuideBar.swift:55 `.stDefaultMargin(top: 64)`（9e0972d9），现在读 `pane.guideTop`
    }

    // MARK: 左右

    @Test func pageMargins() {
        #expect(m.pageLeading == 16)                    // 原来写死在 STPage.swift:47 `ST.M.pageLeading`（Tokens.swift:120）、STButton.swift:264 STDock 的 `.padding(.horizontal, 16)`（9e0972d9），现在 `STPagePadding` 和 STDock 都读 `pane.pageLeading`
        #expect(m.pageLeading == ST.M.pageLeading)
        #expect(m.pageTrailing == 16)                   // 原来写死在 STPage.swift:48（子页 `ST.M.pageTrailing`，Tokens.swift:120）、STButton.swift:264 同上（9e0972d9），现在 `STPagePadding` 和 STDock 都读 `pane.pageTrailing`
        #expect(m.pageTrailing == ST.M.pageTrailing)
        #expect(m.pageTrailingWithSpine == 62)          // 原来写死在 STPage.swift:48（根页 `ST.M.pageTrailingWithSpine`，Tokens.swift:120）（9e0972d9），现在 `STPagePadding` 读 `pane.pageTrailingWithSpine`
        #expect(m.pageTrailingWithSpine == ST.M.pageTrailingWithSpine)
        let spineGutter: CGFloat = 62 - 46
        #expect(m.pageTrailingWithSpine - m.spineWidth == spineGutter)   // STChannelHeader.swift:37 默认 `gutter = pageTrailingWithSpine - spineWidth` = 16（9e0972d9 的行号；这个默认参数现在还在，手机（`pane.kind == .phone`）上仍用它，只有非手机那一格才读表）
    }

    @Test func spine() {
        #expect(m.spineWidth == 46)                     // STSpine.swift:82 `.frame(width: ST.M.spineWidth)`（没动过，现在还是它）；STKeeperBar.swift:195 `.padding(.trailing, ST.M.spineWidth)`（9e0972d9）现在读 `pane.drawsSpine ? pane.spineWidth : 0`；Tokens.swift:116（没动过）
        #expect(m.spineWidth == ST.M.spineWidth)
        #expect(m.drawsSpine == true)                   // 原来 STKeeperBar.swift:195 无条件让出竖栏那 46（9e0972d9），现在读 `pane.drawsSpine`（手机恒 true）
    }

    // MARK: 底下

    @Test func footAndDock() {
        #expect(m.footHeight == 104)                    // 原来写死在 STKeeperBar.swift:194 `.frame(height: ST.M.footHeight)`、STPage.swift:30 `ST.M.footHeight + dockReserve`、StreetShell.swift:133（竖栏离底）（9e0972d9），现在都读 `pane.footHeight`；Tokens.swift:118（没动过）
        #expect(m.footHeight == ST.M.footHeight)
        #expect(m.dockBottom == 30)                     // 原来写死在 STButton.swift:265 STDock 的 `.padding(.bottom, 30)`（9e0972d9），现在读 `pane.dockBottom`
    }

    @Test func keeperBar() {
        #expect(m.keeperBar.height == 58)               // 原来写死在 STKeeperBar.swift:93 `.frame(height: ST.M.keeperBarHeight)`（9e0972d9），现在读 `pane.keeperBar.height`；Tokens.swift:118（没动过）
        #expect(m.keeperBar.height == ST.M.keeperBarHeight)
        #expect(m.keeperBar.bottom == 30)               // StreetShell.swift:145 `KeeperAILabel.barBottom(router)`（9e0972d9 的行号）→ KeeperAILabel.swift:46 `ST.M.keeperBarBottom + (掌柜根页 ? 抬 8 : 0)`；这里是不抬的那一档（Tokens.swift:118）。这两处都没改读表（`keeperBar.bottom` 还没有部件读）
        #expect(m.keeperBar.bottom == ST.M.keeperBarBottom)
        #expect(m.keeperBar.leading == 14)              // StreetShell.swift:144 `.padding(.horizontal, ST.M.keeperBarInset)`（9e0972d9 的行号）；KeeperAILabel.swift:72；Tokens.swift:118。这两处都没改读表（`keeperBar.leading` / `trailing` 还没有部件读）
        #expect(m.keeperBar.trailing == 14)             // 同上（左右各 14）
        #expect(m.keeperBar.leading == ST.M.keeperBarInset)
        #expect(m.keeperBar.trailing == ST.M.keeperBarInset)
    }

    @Test func sheetBottomIs34() {
        #expect(m.sheetBottom == 34)                    // 原来写死在 STBottomSheet.swift:647 `reserve: 13 + max(34, keyboard)`、STBottomSheet.swift:681 `.padding(.bottom, max(34, keyboard))`（9e0972d9），现在两处都读 `pane.sheetBottom`
    }

    // MARK: 矮屏 / 字段收紧（关着 = 各部件现在的样子）

    @Test func compactSwitchesAreOff() {
        #expect(m.compactHeight == false)               // 关着 ⇒ 部件里「收的数 : 现在的数」那些三元式取后一支。下面的行号是 9e0972d9 上这些数还直接写死时的行号：键盘 3 列 4 排、键高 52、上边距 10（STNumPad.swift:26 / 28 / 60 / 33）；金额框大数 56、上下内边距 11、上边距 12（STAmountBox.swift:76 / 95 / 35 / 42）；
                                                        // 字段行内边距 9（tight 时 7）、最小高 44（tight 时 40）、行距 6（tight 时 5）、上边距 12（STField.swift:85 / 87 / 141 / 143）；68e9c9a6 起这三处的「收」条件读表：键盘只认 `pane.compactHeight`（上边距还认 `compactFields`），金额框认 `compactHeight || compactFields`，字段 / 行距认 `(compactHeight || compactFields) && !inSheet`
        #expect(m.compactFields == false)               // 主线新加的「字段收紧」开关；关着 = 同上那几处的数
    }

    @Test func nothingElseIsSet() {
        #expect(m.rail == nil)                          // 手机不贴着条
        #expect(m.crease == nil)                        // 手机没有折痕
    }

    /// 字段数卡一道：以后度量表再加字段，这里的条数跟着加（不让新字段漏掉「默认值 = 现在的数」这一道）。
    @Test func fieldCountIsPinned() {
        let count = Mirror(reflecting: m).children.count
        #expect(count == 21)                            // kind、statusBarHeight、channelHeaderTop、backHeaderTop、backHeaderHeight、backTitleTop、shopHeadTop、pageLeading、pageTrailing、pageTrailingWithSpine、spineWidth、drawsSpine、footHeight、dockBottom、guideTop、sheetBottom、keeperBar、rail、compactHeight、compactFields、crease
    }

    @Test func threeWaysOfAskingAgree() {
        #expect(STPaneMetrics() == STPaneMetrics.phone)
        #expect(EnvironmentValues().stPane == STPaneMetrics.phone)
    }
}
