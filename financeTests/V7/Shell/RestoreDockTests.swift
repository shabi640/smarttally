//
//  RestoreDockTests.swift
//  financeTests · v7 壳 · 账本没打开时钉在掌柜条上面的去处条（`RestoreDock`，设计答复 `DESIGN-ANSWERS-9` §21-4 / 222 / 223）
//
//  钉的是：
//  · 摆在哪的数（稿图量出来的）：宽 324（左 16、右 62）、高 53、下沿离掌柜条上沿 16 ⇒ 街区 / 告示 / 账本离屏底 104、掌柜页（条抬高 8）112；页面内容底下多留 53 + 8 = 61。
//  · 什么时候出：降级 + 四个频道的根页（栈是空的）+ 不在新手引导里 + 键盘没起来；子页（含另一条街 25）不出；不降级什么都不出、什么都不多留。
//  · 条的字和去处（中英，一字一字抄）：标题 = 第 11 句、小字 = 第 12 句的短版、图标 import、点了到恢复页。
//  · 环境值 `stDockReserve` 默认 0（不降级、或不在壳里的页面布局逐点不变）。
//  视图的摆位（`RestoreDockView` 的 padding / frame）和层次（壳 `chrome` 里排第一个）、弹层暗幕盖住、键盘起落，由领班实拍核。
//  降级用 `LedgerStoreHealth.$forcedDegraded.withValue(true) { … }`（task-local，别的测试看不见）。
//  跑法：`bash scripts/v7/test.sh financeTests/RestoreDockTests`
//

import Testing
import SwiftUI
@testable import finance

@MainActor
struct RestoreDockTests {

    // MARK: 摆在哪

    @Test("尺寸：宽 324（402 − 16 − 62）、高 53、离掌柜条上沿 16、页面内容多留 61")
    func theNumbersAreTheMockupsNumbers() {
        #expect(RestoreDock.leading == 16)
        #expect(RestoreDock.trailing == 62)
        #expect(402 - RestoreDock.leading - RestoreDock.trailing == 324)
        #expect(RestoreDock.height == 53)
        #expect(RestoreDock.contentGap == 8)
        #expect(RestoreDock.reserve == 61)
        #expect(RestoreDock.aboveBar == 16)
    }

    @Test("下沿：掌柜条离底 30 ⇒ 104（街区 / 告示 / 账本）；条抬高 8 ⇒ 112（掌柜页）")
    func theBottomEdgeFollowsTheBar() {
        #expect(RestoreDock.bottomOffset(barBottom: 30) == 104)
        #expect(RestoreDock.bottomOffset(barBottom: 38) == 112)
    }

    @Test("下沿跟着条走：街区 / 告示 / 账本的根页 104，掌柜频道的根页 112，掌柜频道推进子页后条落回 104")
    func theBottomEdgeUsesTheRealBarPosition() {
        for channel in [STChannel.street, .board, .ledger] {
            let router = AppRouter(channel: channel)
            #expect(RestoreDock.bottomOffset(barBottom: KeeperAILabel.barBottom(router)) == 104)
        }
        let keeper = AppRouter(channel: .keeper)
        #expect(RestoreDock.bottomOffset(barBottom: KeeperAILabel.barBottom(keeper)) == 112)
        keeper.push(.settings)
        #expect(RestoreDock.bottomOffset(barBottom: KeeperAILabel.barBottom(keeper)) == 104)
    }

    // MARK: 什么时候出（纯函数）

    @Test("四个条件都满足才出：降级、在频道根页、不在引导里、键盘没起来")
    func allFourConditionsMustHold() {
        #expect(RestoreDock.isShown(degraded: true, onChannelRoot: true, inOnboarding: false, keyboardUp: false))
        #expect(!RestoreDock.isShown(degraded: false, onChannelRoot: true, inOnboarding: false, keyboardUp: false))
        #expect(!RestoreDock.isShown(degraded: true, onChannelRoot: false, inOnboarding: false, keyboardUp: false))
        #expect(!RestoreDock.isShown(degraded: true, onChannelRoot: true, inOnboarding: true, keyboardUp: false))
        #expect(!RestoreDock.isShown(degraded: true, onChannelRoot: true, inOnboarding: false, keyboardUp: true))
    }

    // MARK: 什么时候出（对着路由）

    @Test("降级：四个频道的根页都出")
    func degradedShowsOnEveryChannelRoot() {
        for channel in STChannel.allCases {
            let router = AppRouter(channel: channel)
            let shown = LedgerStoreHealth.$forcedDegraded.withValue(true) { RestoreDock.isShown(router, keyboardHeight: 0) }
            #expect(shown, "频道 \(channel.rawValue)")
        }
    }

    @Test("不降级：四个频道的根页都不出，页面内容也不多留")
    func notDegradedShowsNothing() {
        for channel in STChannel.allCases {
            let router = AppRouter(channel: channel)
            let shown = LedgerStoreHealth.$forcedDegraded.withValue(false) { RestoreDock.isShown(router, keyboardHeight: 0) }
            let reserve = LedgerStoreHealth.$forcedDegraded.withValue(false) { RestoreDock.contentReserve(router, keyboardHeight: 0) }
            #expect(!shown, "频道 \(channel.rawValue)")
            #expect(reserve == 0, "频道 \(channel.rawValue)")
        }
    }

    @Test("降级：推进去的子页不出（含另一条街 25：它长得像根页、带竖栏和掌柜条，但是推进去的）；退回根页又出")
    func degradedHidesOnPushedPages() {
        let router = AppRouter(channel: .keeper)
        router.push(.settings)
        let onSettings = LedgerStoreHealth.$forcedDegraded.withValue(true) { RestoreDock.isShown(router, keyboardHeight: 0) }
        #expect(!onSettings)
        router.pop()
        let backAtRoot = LedgerStoreHealth.$forcedDegraded.withValue(true) { RestoreDock.isShown(router, keyboardHeight: 0) }
        #expect(backAtRoot)

        let street = AppRouter(channel: .street)
        street.push(.street(currency: "JPY"))
        #expect(street.showsChannelChrome)
        let onOtherStreet = LedgerStoreHealth.$forcedDegraded.withValue(true) { RestoreDock.isShown(street, keyboardHeight: 0) }
        #expect(!onOtherStreet)
    }

    @Test("降级：看的是当前频道的栈 —— 别的频道有子页、当前频道在根页，照样出")
    func degradedLooksAtTheCurrentChannelsStack() {
        let router = AppRouter(channel: .ledger)
        router.push(.trend)
        router.go(.board)
        let boardRoot = LedgerStoreHealth.$forcedDegraded.withValue(true) { RestoreDock.isShown(router, keyboardHeight: 0) }
        #expect(boardRoot)
        router.go(.ledger)
        let ledgerPushed = LedgerStoreHealth.$forcedDegraded.withValue(true) { RestoreDock.isShown(router, keyboardHeight: 0) }
        #expect(!ledgerPushed)
    }

    @Test("降级：新手引导里不出；引导走完（街区根页）出")
    func degradedHidesDuringOnboarding() {
        let router = AppRouter(channel: .street, onboarding: .say)
        let duringOnboarding = LedgerStoreHealth.$forcedDegraded.withValue(true) { RestoreDock.isShown(router, keyboardHeight: 0) }
        #expect(!duringOnboarding)
        let after = AppRouter(channel: .street)
        let shownAfter = LedgerStoreHealth.$forcedDegraded.withValue(true) { RestoreDock.isShown(after, keyboardHeight: 0) }
        #expect(shownAfter)
    }

    @Test("降级：键盘起来（高度 > 0）不出，收起来（0）回来")
    func degradedStepsAsideForTheKeyboard() {
        let router = AppRouter(channel: .keeper)
        let up = LedgerStoreHealth.$forcedDegraded.withValue(true) { RestoreDock.isShown(router, keyboardHeight: 291) }
        #expect(!up)
        let upReserve = LedgerStoreHealth.$forcedDegraded.withValue(true) { RestoreDock.contentReserve(router, keyboardHeight: 291) }
        #expect(upReserve == 0)
        let down = LedgerStoreHealth.$forcedDegraded.withValue(true) { RestoreDock.isShown(router, keyboardHeight: 0) }
        #expect(down)
    }

    @Test("降级：条出着，页面内容底下多留 61；子页 / 不降级 0")
    func contentReserveIsTheStripsHeightPlusEight() {
        let root = AppRouter(channel: .street)
        let reserve = LedgerStoreHealth.$forcedDegraded.withValue(true) { RestoreDock.contentReserve(root, keyboardHeight: 0) }
        #expect(reserve == 61)
        let pushed = AppRouter(channel: .street)
        pushed.push(.shops)
        let pushedReserve = LedgerStoreHealth.$forcedDegraded.withValue(true) { RestoreDock.contentReserve(pushed, keyboardHeight: 0) }
        #expect(pushedReserve == 0)
    }

    // MARK: 字和去处

    @Test("条的字和图标和去处（中英）：标题 = 第 11 句，小字 = 第 12 句的短版，图标 import，点了到恢复页")
    func theStripTextIconAndTarget() {
        let zh = RestoreBackupStrip.model(lang: "zh-Hans")
        #expect(zh.title == "设置 › 从备份恢复")
        #expect(zh.sub == "用备份把账本建回来")
        let en = RestoreBackupStrip.model(lang: "en")
        #expect(en.title == "Settings › Restore from backup")
        #expect(en.sub == "Rebuild the ledger from a backup")
        #expect(zh.icon == "import")
        #expect(en.icon == "import")
        #expect(zh.target == .route(.restoreBackup, channel: .keeper))
        #expect(STIconLibrary.raw("import") != nil)          // 图标库里真有这一个（没有的话左边那格会画空）
    }

    @Test("会话流里别的去处条的图标不变：模型默认还是 send（→）")
    func otherStripsKeepTheDefaultIcon() {
        let other = KeeperGoStripModel(title: "固定账单", sub: nil, target: .route(.bills, channel: nil))
        #expect(other.icon == "send")
    }

    // MARK: 环境值

    @Test("stDockReserve 默认 0")
    func theEnvironmentValueDefaultsToZero() {
        let values = EnvironmentValues()
        #expect(values.stDockReserve == 0)
    }

    @Test("SE（条平时离底 14、没有横条）：别的页 14 + 58 + 16 = 88；掌柜页条再抬 15 ⇒ 103；手机的 104 / 112 不变")
    func theBottomEdgeOnSE() {
        let se = STPhoneTier.metrics(windowHeight: 667, safeTop: 20, safeBottom: 0)
        let router = AppRouter(channel: .street)
        #expect(RestoreDock.bottomOffset(barBottom: KeeperAILabel.barBottom(router, pane: se)) == 88)
        let keeper = AppRouter(channel: .keeper)
        #expect(RestoreDock.bottomOffset(barBottom: KeeperAILabel.barBottom(keeper, pane: se)) == 103)
        #expect(RestoreDock.bottomOffset(barBottom: KeeperAILabel.barBottom(keeper, pane: .phone)) == 112)
        #expect(RestoreDock.bottomOffset(barBottom: KeeperAILabel.barBottom(router, pane: .phone)) == 104)
    }
}
