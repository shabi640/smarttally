//
//  D5bTests.swift
//  financeTests · iPhone Duo 适配 D5b（页面那一单的第二轮）
//
//  ① `AppRouter.backLabelChannel`（`finance/V7/Shell/Duo/AppRouter+DuoBackLabel.swift`）：一格逐字 = `channel`；两格 = `mainChannel`
//     （掌柜层开着、没开、「预约那一拍」三种时刻）。再看它喂进去的几个拼字函数在两格时写对右格的名字、一格时和原来一样：
//     `KeeperFormat.backLabel` / `ItemsScreenModel.backLabel`（传 `backLabelChannel`）、`BankCopy` / `BillCopy.backLabel`（新增可选参数 `revealed`）、
//     `ShopNav.backLabel`（读路由）、`SettingsPage.backLabel`（一格写死「掌柜」，两格按 `backLabelChannel`）。
//  ② 「打开那天」（D5-NOTES ⑥-1）：`AssistantPrefill.ledgerOpenDayRequest` 的序号、`LedgerHomeWake.current` / `shouldTakeOpenDay`、`LedgerHome.takeOpenDayKey`：
//     两格时右格已经是账本根页、再来一次请求也能取到，取走即清；一格（手机）的取法与时机和原来一样（切进账本才取、已经在账本时不取）。
//  ③ 底钮让位读 `stPane.dockBottom`、设置页右边距读 `stPane.pageTrailing`：手机默认值时数和原来写死的相同（这里用字面数当「原来」），Duo 的数出自 kit.css。
//
//  纯函数 / 模型测试，不挂窗口。⚠️ ②挂 `.v7Serial`：碰 `AssistantPrefill` / `LedgerMockupState` 两份全局槽，用完复原。
//

import Testing
import Foundation
import SwiftUI
import SwiftData
import Observation
@testable import finance

// MARK: - 路由夹具

@MainActor
private enum D5bRouters {
    /// 两格（计时器不抢先）。
    static func dual(_ channel: STChannel = .street) -> AppRouter {
        let r = AppRouter(channel: channel)
        r.sheetSwapDelay = .seconds(3600)
        r.setArrangement(.dual)
        return r
    }

    static func single(_ channel: STChannel = .street) -> AppRouter {
        let r = AppRouter(channel: channel)
        r.sheetSwapDelay = .seconds(3600)
        return r
    }
}

// MARK: - ① 返回钮上的频道

@Suite @MainActor
struct D5bBackLabelTests {

    private let rent = UUID(uuidString: "00000000-0000-4000-8000-0000000000B1")!

    private func context() throws -> ModelContext { ModelContext(try SharedModelContainer.makeInMemoryContainer()) }

    // MARK: backLabelChannel 本身

    @Test(arguments: STChannel.allCases)
    func singleReadsChannelVerbatim(_ ch: STChannel) {
        let r = D5bRouters.single(ch)
        #expect(r.arrangement == .single)
        #expect(r.backLabelChannel == r.channel)
        #expect(r.backLabelChannel == ch)
    }

    @Test func singleFollowsKeeperStackToo() {
        let r = D5bRouters.single(.street)
        r.go(.keeper)
        r.push(.settings)
        #expect(r.channel == .keeper)
        #expect(r.backLabelChannel == .keeper)             // 一格：和 `channel` 同一个值，手机上返回字原样
        r.go(.board)
        #expect(r.backLabelChannel == .board)
    }

    @Test func dualWithoutKeeperLayerEqualsChannel() {
        let r = D5bRouters.dual(.ledger)
        #expect(!r.keeperLayerShown)
        #expect(r.channel == .ledger)
        #expect(r.backLabelChannel == .ledger)             // 掌柜层没开：栈在 mainChannel 上，两者本来就相等
        #expect(r.backLabelChannel == r.mainChannel)
        r.push(.trend)
        #expect(r.backLabelChannel == .ledger)
    }

    @Test func dualWithKeeperLayerReadsMainChannelNotKeeper() {
        let r = D5bRouters.dual(.board)
        r.pushCarried(.settings)
        #expect(r.keeperLayerShown)
        #expect(r.channel == .keeper)                      // `channel` 读成「掌柜」…
        #expect(r.backLabelChannel == .board)              // …返回字要写的是退空后露出来的右格
        r.pushCarried(.history)
        #expect(r.backLabelChannel == .board)
        r.pop()
        r.pop()
        #expect(!r.keeperLayerShown)
        #expect(r.backLabelChannel == .board)
    }

    @Test func dualOnTheReservationBeatReadsMainChannel() {
        let r = D5bRouters.dual(.ledger)
        r.go(.keeper)                                      // 只预约，掌柜栈还是空的
        #expect(r.keeperStackReservation != nil)
        #expect(!r.keeperLayerShown)
        #expect(r.channel == .keeper)                      // 预约那一拍 `channel` 短暂读成「掌柜」（契约 §3.2）
        #expect(r.backLabelChannel == .ledger)             // `backLabelChannel` 不跟着晃
        r.push(.settings)
        #expect(r.backLabelChannel == .ledger)
    }

    @Test func dualFollowsMainChannelSwitches() {
        let r = D5bRouters.dual(.street)
        r.pushCarried(.history)
        r.go(.ledger)                                      // 点别的频道 ⇒ 掌柜层关掉，右格换成账本
        #expect(!r.keeperLayerShown)
        #expect(r.backLabelChannel == .ledger)
    }

    // MARK: 拼字函数

    /// 恢复页（主线新页，折叠屏第 ③ 轮跟上）：一格 = 原来的字；两格从左格的去处条进来、页开在掌柜层、右格是账本 ⇒ 写右格的名字，不写「掌柜」。
    @Test func restoreBackupBackLabelFollowsBackLabelChannel() {
        // 一格：掌柜频道里从去处条进恢复页（栈里只有这一页）⇒「掌柜」（同 `RestoreBackupTests` 里原来的断言）。
        let s = D5bRouters.single(.keeper)
        s.push(.restoreBackup)
        #expect(RestoreBackupCopy.backLabel(path: s.path, channel: s.backLabelChannel, lang: "zh-Hans") == "掌柜")
        #expect(RestoreBackupCopy.backLabel(path: s.path, channel: s.backLabelChannel, lang: "en") == "Keeper")
        // 两格：同一页开在掌柜层、右格是账本 ⇒ 账本。
        let d = D5bRouters.dual(.ledger)
        d.pushCarried(.restoreBackup)
        #expect(d.path == [.restoreBackup])
        #expect(d.channel == .keeper)                     // 读 `channel` 的话字会写成「掌柜」
        #expect(RestoreBackupCopy.backLabel(path: d.path, channel: d.channel, lang: "zh-Hans") == "掌柜")
        #expect(RestoreBackupCopy.backLabel(path: d.path, channel: d.backLabelChannel, lang: "zh-Hans") == "账本")
        #expect(RestoreBackupCopy.backLabel(path: d.path, channel: d.backLabelChannel, lang: "en") == "Ledger")
        // 从设置进（栈里这一页下面压着设置）：写「设置」，不看频道。
        let fromSettings = D5bRouters.dual(.board)
        fromSettings.pushCarried(.settings)
        fromSettings.pushCarried(.restoreBackup)
        #expect(RestoreBackupCopy.backLabel(path: fromSettings.path, channel: fromSettings.backLabelChannel, lang: "zh-Hans")
                == RestoreBackupCopy.back("zh-Hans"))
    }

    @Test func keeperFormatBackLabelFollowsBackLabelChannel() {
        // 一格：掌柜栈里的回执 ⇒「掌柜」（和 KeeperScreensTests 里原来的断言同一句）。
        let s = D5bRouters.single(.keeper)
        s.push(.history)
        #expect(KeeperFormat.backLabel(path: s.path, channel: s.backLabelChannel, lang: "zh-Hans") == "掌柜")
        #expect(KeeperFormat.backLabel(path: s.path, channel: s.backLabelChannel, lang: "en") == "Keeper")
        // 两格：同一页开在掌柜层、右格是账本 ⇒ 写右格的名字。
        let d = D5bRouters.dual(.ledger)
        d.pushCarried(.history)
        #expect(KeeperFormat.backLabel(path: d.path, channel: d.backLabelChannel, lang: "zh-Hans") == "账本")
        #expect(KeeperFormat.backLabel(path: d.path, channel: d.backLabelChannel, lang: "en") == "Ledger")
        // 掌柜层第二层：返回回到前一页，字写那一页的名字，不看频道。
        d.pushCarried(.rules)
        #expect(KeeperFormat.backLabel(path: d.path, channel: d.backLabelChannel, lang: "zh-Hans") == "回执")
    }

    @Test func itemsBackLabelFollowsBackLabelChannel() {
        let s = D5bRouters.single(.street)
        s.push(.items)
        #expect(ItemsScreenModel.backLabel(path: s.path, channel: s.backLabelChannel, lang: "zh-Hans") == "街区")
        let d = D5bRouters.dual(.board)
        d.pushCarried(.items)
        #expect(ItemsScreenModel.backLabel(path: d.path, channel: d.backLabelChannel, lang: "zh-Hans") == "告示")
        #expect(ItemsScreenModel.backLabel(path: d.path, channel: d.backLabelChannel, lang: "en") == "Board")
    }

    @Test func bankBackLabelWritesTheRevealedChannelOnlyOnTheKeeperLayer() {
        // 旧调用（不给 revealed）与一格：逐字原来。
        #expect(BankCopy.backLabel(path: [.bank(.ious)], channel: .keeper, lang: "zh-Hans") == "掌柜")
        #expect(BankCopy.backLabel(path: [.bank(.ious)], channel: .keeper, revealed: .keeper, lang: "zh-Hans") == "掌柜")
        #expect(BankCopy.backLabel(path: [.bank(.ious)], channel: .keeper, revealed: .keeper, lang: "en") == "Keeper")
        #expect(BankCopy.backLabel(path: [.bank(.ious)], channel: .street, revealed: .street, lang: "zh-Hans") == "街区")
        #expect(BankCopy.backLabel(path: [], channel: .keeper, lang: "zh-Hans") == "掌柜")        // 退场那一拍：栈空了就是从根上退的
        // 两格：钱庄压在掌柜层的根上、右格是账本 ⇒ 退空露出账本。
        #expect(BankCopy.backLabel(path: [.bank(.ious)], channel: .keeper, revealed: .ledger, lang: "zh-Hans") == "账本")
        #expect(BankCopy.backLabel(path: [.bank(.ious)], channel: .keeper, revealed: .ledger, lang: "en") == "Ledger")
        #expect(BankCopy.backLabel(path: [], channel: .keeper, revealed: .board, lang: "zh-Hans") == "告示")
        // 不在掌柜栈、或不在栈底：仍是「街区」，和 revealed 无关。
        #expect(BankCopy.backLabel(path: [.bank(.ious)], channel: .street, revealed: .ledger, lang: "zh-Hans") == "街区")
        #expect(BankCopy.backLabel(path: [.settings, .bank(.ious)], channel: .keeper, revealed: .ledger, lang: "zh-Hans") == "街区")
    }

    @Test func billBackLabelWritesTheRevealedChannelOnlyOnTheKeeperLayer() {
        #expect(BillCopy.backLabel(path: [.bill(rent)], channel: .keeper, billID: rent, lang: "zh-Hans") == "掌柜")
        #expect(BillCopy.backLabel(path: [.bill(rent)], channel: .keeper, billID: rent, revealed: .keeper, lang: "zh-Hans") == "掌柜")
        #expect(BillCopy.backLabel(path: [.bill(rent)], channel: .keeper, billID: rent, revealed: .keeper, lang: "en") == "Keeper")
        #expect(BillCopy.backLabel(path: [], channel: .keeper, billID: BillPage.newID, lang: "zh-Hans") == "掌柜")
        // 两格：掌柜层根上的这一条，退空露出右格。
        #expect(BillCopy.backLabel(path: [.bill(rent)], channel: .keeper, billID: rent, revealed: .ledger, lang: "zh-Hans") == "账本")
        #expect(BillCopy.backLabel(path: [.bill(rent)], channel: .keeper, billID: rent, revealed: .street, lang: "en") == "Street")
        // 设置 → 固定账单 → 这一条：返回回到固定账单，与 revealed 无关；撞上已有一条的「加一条」判断也在频道判断之前、不受影响。
        #expect(BillCopy.backLabel(path: [.settings, .bills, .bill(rent)], channel: .keeper, billID: rent, revealed: .ledger,
                                   lang: "zh-Hans") == "固定账单")
        #expect(BillCopy.backLabel(path: [.bill(BillPage.newID), .bill(rent)], channel: .keeper, billID: rent, revealed: .ledger,
                                   lang: "zh-Hans") == "加一条")
        #expect(BillCopy.backLabel(path: [.bill(rent)], channel: .street, billID: rent, revealed: .ledger, lang: "zh-Hans") == "固定账单")
    }

    @Test func shopNavBackLabelReadsBackLabelChannel() throws {
        let ctx = try context()
        // 一格：掌柜栈根上的「店的管理」⇒「掌柜」；街区栈根上 ⇒「街区」。
        let s = D5bRouters.single(.keeper)
        s.push(.shops)
        #expect(ShopNav.backLabel(router: s, for: .shops, fallback: "x", context: ctx, lang: "zh-Hans") == "掌柜")
        s.go(.street)
        s.push(.shops)
        #expect(ShopNav.backLabel(router: s, for: .shops, fallback: "x", context: ctx, lang: "zh-Hans") == "街区")
        // 两格：开在掌柜层根上、右格是告示 ⇒ 写右格。
        let d = D5bRouters.dual(.board)
        d.pushCarried(.shops)
        #expect(ShopNav.backLabel(router: d, for: .shops, fallback: "x", context: ctx, lang: "zh-Hans") == "告示")
        #expect(ShopNav.backLabel(router: d, for: .shops, fallback: "x", context: ctx, lang: "en") == "Board")
        // 前一页是设置：写「设置」，与频道无关。
        let e = D5bRouters.dual(.board)
        e.pushCarried(.settings)
        e.pushCarried(.shops)
        #expect(ShopNav.backLabel(router: e, for: .shops, fallback: "x", context: ctx, lang: "zh-Hans") == "设置")
    }

    @Test func settingsBackLabelIsKeeperOnSingleAndMainChannelOnDual() {
        // 一格：任何频道里都是原来写死的「掌柜」（包括从告示栈里压进来的那一条路，原来就写它）。
        for ch in STChannel.allCases {
            let s = D5bRouters.single(ch)
            s.push(.settings)
            #expect(SettingsPage.backLabel(router: s, lang: "zh-Hans") == "掌柜")
            #expect(SettingsPage.backLabel(router: s, lang: "en") == "Keeper")
        }
        // 两格：掌柜页眉进的设置压在掌柜层，退空露出右格。
        let d = D5bRouters.dual(.ledger)
        d.pushCarried(.settings)
        #expect(SettingsPage.backLabel(router: d, lang: "zh-Hans") == "账本")
        #expect(SettingsPage.backLabel(router: d, lang: "en") == "Ledger")
        let e = D5bRouters.dual(.street)
        e.pushCarried(.settings)
        #expect(SettingsPage.backLabel(router: e, lang: "zh-Hans") == "街区")
    }
}

// MARK: - ② 打开那天

@Suite(.v7Serial) @MainActor
struct D5bOpenDayTests {

    private let day = "2026-11-08"
    private let otherDay = "2026-11-05"

    private func clear() {
        AssistantPrefill.reset()
        LedgerMockupState.openDay = nil
    }

    private func wake(_ r: AppRouter) -> LedgerHomeWake { LedgerHomeWake.current(phase: .active, router: r) }

    // MARK: 请求序号

    @Test func requestSerialBumpsOnEverySetOfADayAndNotOnClear() {
        clear()
        defer { clear() }
        let start = AssistantPrefill.ledgerOpenDayRequest.serial
        AssistantPrefill.ledgerOpenDay = day
        #expect(AssistantPrefill.ledgerOpenDayRequest.serial == start &+ 1)
        AssistantPrefill.ledgerOpenDay = day                // 同一天再来一次也算一条新请求
        #expect(AssistantPrefill.ledgerOpenDayRequest.serial == start &+ 2)
        AssistantPrefill.ledgerOpenDay = nil                // 取走不加
        #expect(AssistantPrefill.ledgerOpenDayRequest.serial == start &+ 2)
        AssistantPrefill.ledgerOpenDay = otherDay
        AssistantPrefill.reset()                            // 全清不加
        #expect(AssistantPrefill.ledgerOpenDayRequest.serial == start &+ 3)
        #expect(AssistantPrefill.ledgerOpenDay == nil)
    }

    private final class FireBox: @unchecked Sendable { var fired = false }

    @Test func requestSerialIsObservable() {
        clear()
        defer { clear() }
        let box = FireBox()
        withObservationTracking {
            _ = AssistantPrefill.ledgerOpenDayRequest.serial
        } onChange: {
            box.fired = true
        }
        #expect(!box.fired)
        AssistantPrefill.ledgerOpenDay = day
        #expect(box.fired)
    }

    // MARK: 取走

    @Test func takeOpenDayKeyClearsBothSlotsAndTheAskedDayWins() {
        clear()
        defer { clear() }
        #expect(LedgerHome.takeOpenDayKey() == nil)
        LedgerMockupState.openDay = otherDay
        #expect(LedgerHome.takeOpenDayKey() == otherDay)    // 只有稿图槽
        #expect(LedgerMockupState.openDay == nil)
        AssistantPrefill.ledgerOpenDay = day
        #expect(LedgerHome.takeOpenDayKey() == day)         // 只有掌柜槽
        #expect(AssistantPrefill.ledgerOpenDay == nil)
        LedgerMockupState.openDay = otherDay
        AssistantPrefill.ledgerOpenDay = day
        #expect(LedgerHome.takeOpenDayKey() == day)         // 两个都有：掌柜放的赢（同原来两个 if 的先后）
        #expect(LedgerMockupState.openDay == nil)
        #expect(AssistantPrefill.ledgerOpenDay == nil)
        #expect(LedgerHome.takeOpenDayKey() == nil)         // 取走即清：不会取两次
    }

    @Test func takingDoesNotMakeANewRequest() {
        clear()
        defer { clear() }
        AssistantPrefill.ledgerOpenDay = day
        let serial = AssistantPrefill.ledgerOpenDayRequest.serial
        _ = LedgerHome.takeOpenDayKey()
        #expect(AssistantPrefill.ledgerOpenDayRequest.serial == serial)   // 取走置 nil 不再触发一次取
    }

    // MARK: 一格（手机）：取法与时机和原来一样

    @Test func singleWakeNeverReadsTheSerial() {
        clear()
        defer { clear() }
        let r = D5bRouters.single(.keeper)
        let before = wake(r)
        #expect(before.openRequest == 0)
        AssistantPrefill.ledgerOpenDay = day
        let after = wake(r)
        #expect(after == before)                            // 序号动了，一格的值不动：不会多触发一次 onChange
        #expect(!after.shouldTakeOpenDay(after: before))
    }

    @Test func singleSwitchingIntoLedgerTakesOnce() {
        clear()
        defer { clear() }
        let r = D5bRouters.single(.keeper)                   // 手机上点「打开那天」的人在掌柜频道
        let before = wake(r)
        AssistantPrefill.ledgerOpenDay = day                 // `AssistantPresenter.follow` / `KeeperBridge.performLegacy` 的那两句
        r.go(.ledger)
        let after = wake(r)
        #expect(after.channel == .ledger)
        #expect(after.shouldTakeOpenDay(after: before))      // 切进账本 ⇒ 取（和原来的判据一样）
        #expect(LedgerHome.takeOpenDayKey() == day)
        #expect(LedgerHome.takeOpenDayKey() == nil)
    }

    @Test func singleAlreadyInLedgerStillDoesNotTake() {
        clear()
        defer { clear() }
        let r = D5bRouters.single(.ledger)
        let before = wake(r)
        AssistantPrefill.ledgerOpenDay = day
        r.go(.ledger)
        let after = wake(r)
        #expect(after == before)
        #expect(!after.shouldTakeOpenDay(after: before))     // 一格的老样子：已经在账本时不取，预填挂着等下一次切进来
        #expect(AssistantPrefill.ledgerOpenDay == day)
    }

    @Test func singleWakeFlagsLeavingAndPhaseChangesOnlyAsBefore() {
        clear()
        defer { clear() }
        let r = D5bRouters.single(.ledger)
        let inLedger = wake(r)
        r.go(.board)
        let out = wake(r)
        #expect(!out.shouldTakeOpenDay(after: inLedger))     // 离开账本不取
        let background = LedgerHomeWake.current(phase: .background, router: r)
        #expect(!background.shouldTakeOpenDay(after: out))   // 只换前后台不取
    }

    // MARK: 两格

    @Test func dualRightCellAlreadyOnLedgerRootTakesANewRequest() {
        clear()
        defer { clear() }
        let r = D5bRouters.dual(.ledger)
        let first = wake(r)
        #expect(first.channel == .ledger)
        AssistantPrefill.ledgerOpenDay = day
        r.go(.ledger)                                        // 两格时 `go(.ledger)` 不改 `channel`（还是 .ledger）
        let second = wake(r)
        #expect(second.channel == first.channel)
        #expect(second != first)                             // 但请求序号变了：账本根页看得到
        #expect(second.shouldTakeOpenDay(after: first))
        #expect(LedgerHome.takeOpenDayKey() == day)
        #expect(LedgerHome.takeOpenDayKey() == nil)          // 取走即清
        // 再来一次（换一天、再同一天）都能取到。
        AssistantPrefill.ledgerOpenDay = otherDay
        r.go(.ledger)
        let third = wake(r)
        #expect(third.shouldTakeOpenDay(after: second))
        #expect(LedgerHome.takeOpenDayKey() == otherDay)
        AssistantPrefill.ledgerOpenDay = otherDay
        r.go(.ledger)
        let fourth = wake(r)
        #expect(fourth.shouldTakeOpenDay(after: third))
        #expect(LedgerHome.takeOpenDayKey() == otherDay)
    }

    @Test func dualTakingTheRequestAloneDoesNotRetrigger() {
        clear()
        defer { clear() }
        let r = D5bRouters.dual(.ledger)
        AssistantPrefill.ledgerOpenDay = day
        r.go(.ledger)
        let withRequest = wake(r)
        _ = LedgerHome.takeOpenDayKey()
        let afterTake = wake(r)
        #expect(afterTake == withRequest)                    // 取走（置 nil）不动序号 ⇒ 不会再触发一次
    }

    @Test func dualSwitchingIntoLedgerFromElsewhereTakesOnceNotTwice() {
        clear()
        defer { clear() }
        let r = D5bRouters.dual(.street)
        let before = wake(r)
        AssistantPrefill.ledgerOpenDay = day
        r.go(.ledger)                                        // 频道变了、序号也变了，同一拍里合成一次变化
        let after = wake(r)
        #expect(after.channel == .ledger)
        #expect(after.shouldTakeOpenDay(after: before))
        #expect(LedgerHome.takeOpenDayKey() == day)          // 只有一个槽，取一次就没了
        #expect(LedgerHome.takeOpenDayKey() == nil)
    }

    @Test func dualOpenDayFromTheKeeperCellCollapsesTheKeeperLayerAndTakes() {
        clear()
        defer { clear() }
        let r = D5bRouters.dual(.ledger)
        r.pushCarried(.settings)                             // 右格盖着掌柜层
        #expect(r.keeperLayerShown)
        let before = wake(r)
        #expect(before.channel == .keeper)
        AssistantPrefill.ledgerOpenDay = day
        r.go(.ledger)                                        // 点别的频道 ⇒ 掌柜层关掉（Q1 = A）
        #expect(!r.keeperLayerShown)
        let after = wake(r)
        #expect(after.channel == .ledger)
        #expect(after.shouldTakeOpenDay(after: before))
        #expect(LedgerHome.takeOpenDayKey() == day)
    }

    // MARK: 经真的 presenter（两格 / 一格）

    @Test func presenterFollowInDualWithLedgerAlreadyShownExpandsTheDay() throws {
        let w = try B1World()
        defer { clear() }
        w.router.sheetSwapDelay = .seconds(3600)
        w.router.setArrangement(.dual)
        w.router.go(.ledger)
        let before = wake(w.router)
        #expect(w.presenter.follow(.ledgerDay(dayKey: day), now: B1World.now))
        let after = wake(w.router)
        #expect(after.channel == before.channel)             // 右格还是账本根页
        #expect(after.shouldTakeOpenDay(after: before))
        #expect(LedgerHome.takeOpenDayKey() == day)
        #expect(LedgerHome.takeOpenDayKey() == nil)
    }

    @Test func presenterFollowInSingleStillTakesOnTheChannelSwitch() throws {
        let w = try B1World()                                // B1World 的路由从掌柜频道起、一格
        defer { clear() }
        let before = wake(w.router)
        #expect(w.presenter.follow(.ledgerDay(dayKey: day), now: B1World.now))
        let after = wake(w.router)
        #expect(after.openRequest == 0)
        #expect(after.channel == .ledger)
        #expect(after.shouldTakeOpenDay(after: before))
        #expect(LedgerHome.takeOpenDayKey() == day)
    }
}

// MARK: - ③ 底钮让位与页边距读每格的度量

@Suite @MainActor
struct D5bPaneNumbersTests {

    private var phone: STPaneMetrics { STPaneMetrics.phone }

    private var duoMain: STPaneMetrics {
        STPaneMetrics.duo(kind: .main, topBar: 0, rail: STRailSpec(edge: .trailing, width: 84, toolsTop: 138), compactHeight: true)
    }

    @Test func phoneDefaultsAreTheOldHardCodedNumbers() {
        #expect(phone.dockBottom == 30)
        #expect(phone.pageLeading == 16)
        #expect(phone.pageTrailing == 16)
        #expect(phone.pageTrailing == ST.M.pageLeading)      // 设置页原来 `.horizontal` 用 `pageLeading` 两边都 16
    }

    @Test func duoDockAndTrailingFollowTheStylesheet() {
        #expect(duoMain.dockBottom == 24)                    // kit.css 1180 `.duo .dpane .dock { bottom: 24px }`
        #expect(duoMain.pageTrailing == 12)                  // kit.css 1170 / 1171
        #expect(duoMain.pageLeading == 16)
    }
}
