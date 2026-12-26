//
//  AppRouterTests.swift
//  financeTests · v7 导航壳（P1-N）
//
//  AppRouter：push / pop / 切频道各自保留栈、弹层互斥（先关再开）、弹层与覆盖层互斥、竖栏 + 掌柜条什么时候摆、
//  新手引导三个口子、33 选店的回传、`open(url:)` 覆盖契约 §3 全部深链（含错的返回 false 且状态不动）、深链拼回去再解析一致。
//  ⚠️ 挂 `.v7Serial`：`finishOnboarding` 写 `StreetSettings.onboardingCompletedAt`（全局），用完复原。
//

import Testing
import Foundation
@testable import finance

@Suite(.v7Serial) @MainActor
struct AppRouterTests {

    private let idA = UUID(uuidString: "00000000-0000-4000-8000-0000000000A1")!
    private let idB = UUID(uuidString: "00000000-0000-4000-8000-0000000000B2")!

    // MARK: - 栈

    @Test func pushPopAndPopToRootActOnTheCurrentChannel() {
        let r = AppRouter()
        #expect(r.channel == .street)
        #expect(r.path.isEmpty)
        r.push(.receipt(idA))
        r.push(.dayRoute(dayKey: "2026-11-24"))
        #expect(r.path == [.receipt(idA), .dayRoute(dayKey: "2026-11-24")])
        r.pop()
        #expect(r.path == [.receipt(idA)])
        r.pop()
        r.pop()                                   // 空栈再 pop 不出事
        #expect(r.path.isEmpty)
        r.push(.shops); r.push(.merge(idA)); r.push(.newShop)
        r.popToRoot()
        #expect(r.path.isEmpty)
    }

    @Test func switchingChannelsKeepsEachStack() {
        let r = AppRouter()
        r.push(.shop(idA))
        r.push(.receipt(idB))
        r.go(.ledger)
        #expect(r.channel == .ledger)
        #expect(r.path.isEmpty)
        r.push(.trend)
        r.go(.keeper)
        r.push(.settings)
        r.go(.street)
        #expect(r.path == [.shop(idA), .receipt(idB)])
        #expect(r.path(for: .ledger) == [.trend])
        #expect(r.path(for: .keeper) == [.settings])
        #expect(r.path(for: .board).isEmpty)
        r.popToRoot()                             // 只清当前频道
        #expect(r.path.isEmpty)
        #expect(r.path(for: .ledger) == [.trend])
    }

    @Test func setPathWritesOnlyThatChannel() {
        let r = AppRouter()
        r.setPath([.bills, .bill(idA)], for: .keeper)    // NavigationStack 的返回手势走这里
        #expect(r.path.isEmpty)
        #expect(r.path(for: .keeper) == [.bills, .bill(idA)])
        r.go(.keeper)
        r.path = [.bills]
        #expect(r.path(for: .keeper) == [.bills])
        #expect(r.path(for: .street).isEmpty)
    }

    // MARK: - 弹层与覆盖层

    @Test func presentIsExclusiveAndClosesBeforeOpening() {
        let r = AppRouter()
        r.sheetSwapDelay = .seconds(3600)        // 计时器不会抢先：这里手动 commit
        r.present(.limit(shopID: idA))
        #expect(r.sheet == .limit(shopID: idA))
        #expect(r.pendingSheet == nil)

        r.present(.limit(shopID: idA))           // 同一张：什么都不变
        #expect(r.sheet == .limit(shopID: idA))
        #expect(r.pendingSheet == nil)

        r.present(.rename(shopID: idA))          // 另一张：先关，排队
        #expect(r.sheet == nil)
        #expect(r.pendingSheet == .rename(shopID: idA))

        r.present(.power)                        // 还在滑下去时又要开别的：排队的换成最新的
        #expect(r.sheet == nil)
        #expect(r.pendingSheet == .power)

        r.commitPendingSheet()                   // 再开
        #expect(r.sheet == .power)
        #expect(r.pendingSheet == nil)

        r.present(.period)
        r.dismissSheet()                         // 关掉连排队的一起清
        #expect(r.sheet == nil)
        #expect(r.pendingSheet == nil)
        r.commitPendingSheet()
        #expect(r.sheet == nil)
    }

    @Test func queuedSheetOpensAfterTheSwapDelay() async {
        let r = AppRouter()
        r.sheetSwapDelay = .milliseconds(10)
        r.present(.note(receiptID: idA))
        r.present(.time(receiptID: idA))
        #expect(r.sheet == nil)
        // 机器很忙：最多等 5 秒（计时器 10ms）。
        for _ in 0..<500 where r.sheet == nil {
            try? await Task.sleep(for: .milliseconds(10))
        }
        #expect(r.sheet == .time(receiptID: idA))
        #expect(r.pendingSheet == nil)
    }

    @Test func sheetAndOverlayExcludeEachOther() {
        let r = AppRouter()
        r.sheetSwapDelay = .seconds(3600)
        r.present(.dueBill(idA))
        r.show(.printed(receiptID: idB))         // 50 打这张 → 打出小票：弹层收掉
        #expect(r.sheet == nil)
        #expect(r.overlay == .printed(receiptID: idB))
        r.present(.tags(receiptID: idB))         // 开弹层收掉覆盖层
        #expect(r.overlay == nil)
        #expect(r.sheet == .tags(receiptID: idB))
        r.present(.amount(receiptID: idB))       // 排队中 show：排队的也作废
        r.show(.dayClosed(dayKey: "2026-11-23"))
        #expect(r.pendingSheet == nil)
        #expect(r.sheet == nil)
        r.commitPendingSheet()
        #expect(r.sheet == nil)
        r.hideOverlay()
        #expect(r.overlay == nil)
    }

    @Test func sheetIDIsTheSheetItself() {
        let a = STSheet.vaultSave(goalID: nil, withdraw: true)
        #expect(a.id == a)
        #expect(STSheet.vaultSave(goalID: nil, withdraw: false) != a)
    }

    // MARK: - 竖栏 + 掌柜条

    @Test func channelChromeShowsOnRootsAndTheOtherStreetOnly() {
        let r = AppRouter()
        #expect(r.showsChannelChrome)
        r.push(.receipt(idA))
        #expect(!r.showsChannelChrome)           // 14：返回头子页
        r.push(.street(currency: "JPY"))
        #expect(r.showsChannelChrome)            // 25：长得像根页
        r.go(.board)
        #expect(r.showsChannelChrome)
        r.push(.items)
        #expect(!r.showsChannelChrome)
    }

    @Test func onboardingStepsDecideChromeOnTheStreetRoot() {
        let r = AppRouter(onboarding: .start)
        #expect(!r.showsChannelChrome)           // 53 整页
        r.advanceOnboarding()
        #expect(r.onboarding == .say)
        #expect(r.showsChannelChrome)            // 54 真的街区 + 掌柜条
        r.push(.shopPay(shopID: nil, draft: nil))
        #expect(!r.showsChannelChrome)           // 54 点招牌进店
        r.pop()
        r.advanceOnboarding()
        #expect(r.onboarding == .close)
        #expect(r.showsChannelChrome)            // 55
        r.advanceOnboarding()
        #expect(r.onboarding == .power)
        #expect(!r.showsChannelChrome)           // 56 整页
        r.go(.ledger)
        #expect(r.showsChannelChrome)            // 别的频道不受引导影响
    }

    @Test func onboardingFinishWritesCompletionOnlyOnce() {
        let saved = StreetSettings.onboardingCompletedAt
        defer { StreetSettings.onboardingCompletedAt = saved }
        let first = Date(timeIntervalSince1970: 1_790_000_000)
        let later = Date(timeIntervalSince1970: 1_795_000_000)

        StreetSettings.onboardingCompletedAt = nil
        let r = AppRouter(onboarding: .power)
        r.show(.coach(.power))
        r.finishOnboarding(now: first)
        #expect(r.onboarding == nil)
        #expect(r.overlay == nil)
        #expect(StreetSettings.onboardingCompletedAt == first)

        r.go(.keeper); r.push(.settings)
        r.startOnboarding()                      // 16b「新手引导 · 再看一遍」
        #expect(r.onboarding == .start)
        #expect(r.channel == .street)
        #expect(r.path.isEmpty)
        r.advanceOnboarding(); r.advanceOnboarding(); r.advanceOnboarding()
        r.advanceOnboarding()                    // 第 4 步之后 = 完成
        #expect(r.onboarding == nil)
        r.finishOnboarding(now: later)
        #expect(StreetSettings.onboardingCompletedAt == first)   // 再看一遍不刷新
    }

    @Test func initialOnboardingNeedsNoCompletionAndNoMockScreen() {
        #expect(RootComposition.initialOnboarding(completedAt: nil, screen: nil) == .start)
        #expect(RootComposition.initialOnboarding(completedAt: Date(), screen: nil) == nil)
        #expect(RootComposition.initialOnboarding(completedAt: nil, screen: "01-street") == nil)
    }

    @Test func onboardingStepMetadataMatchesTheMockups() {
        #expect(OnboardingStep.allCases.map(\.mockupID) == ["53-ob-start", "54-ob-say", "55-ob-close", "56-ob-power"])
        #expect(OnboardingStep.allCases.map(\.showsShellChrome) == [false, true, true, false])
        #expect(OnboardingStep.power.next == nil)
    }

    // MARK: - 33 选一家店

    @Test func shopPickGoesBackToThePurposeThatAsked() {
        let r = AppRouter()
        r.present(.pickShop(.mergeInto(sourceShopID: idA)))
        r.deliverShopPick(idB, for: .mergeInto(sourceShopID: idA))
        #expect(r.sheet == nil)
        #expect(r.consumeShopPick(for: .shopPay) == nil)               // 别人的不给
        #expect(r.consumeShopPick(for: .mergeInto(sourceShopID: idA)) == idB)
        #expect(r.consumeShopPick(for: .mergeInto(sourceShopID: idA)) == nil)   // 取走即清
    }

    // MARK: - 深链（契约 §3）

    private func url(_ s: String) -> URL { URL(string: s)! }

    @Test func channelLinksGoToTheRootOfThatChannel() {
        let r = AppRouter()
        r.sheetSwapDelay = .seconds(3600)
        r.push(.receipt(idA))
        r.present(.note(receiptID: idA))
        #expect(r.open(url: url("paylog://board")))
        #expect(r.channel == .board)
        #expect(r.sheet == nil)                  // 深链先收掉弹层
        #expect(r.open(url: url("paylog://ledger")))
        #expect(r.channel == .ledger)
        #expect(r.open(url: url("paylog://street")))
        #expect(r.channel == .street)
        #expect(r.path.isEmpty)                  // 回到街区根页
        #expect(r.open(url: url("PAYLOG://STREET")))   // scheme 与第一节不分大小写
    }

    /// FX-A · R3-08 改写（原来断言深链带字会生成一次「替用户提交」的请求 `keeperRequest.text == "星巴克 32"`、同一句再来一次换新 id）：
    /// 现在深链带的字只填进掌柜条的输入框（`keeperText`），⛔ 不生成提交请求（等用户自己按发送）；只有 `mic=1` 生成「开麦」请求，每次换新 id。
    @Test func keeperLinkFillsTheBarAndAsks() {
        let r = AppRouter()
        #expect(r.open(url: url("paylog://keeper")))
        #expect(r.channel == .keeper)
        #expect(r.keeperRequest == nil)
        #expect(r.open(url: url("paylog://keeper?say=%E6%98%9F%E5%B7%B4%E5%85%8B%2032")))
        #expect(r.keeperText == "星巴克 32")
        #expect(r.keeperRequest == nil)          // 只填条，不替用户发
        #expect(r.open(url: url("paylog://keeper?say=&mic=1")))
        #expect(r.keeperRequest?.mic == true)
        #expect(r.keeperRequest?.text == "")
        let first = r.keeperRequest?.id
        #expect(r.open(url: url("paylog://keeper?say=&mic=1")))
        #expect(r.keeperRequest?.id != first)    // 再按一次小组件也算一次
        r.keeperRequest = nil
        #expect(r.open(url: url("paylog://keeper?say=%20%20")))    // 空白 = 没说
        #expect(r.keeperRequest == nil)
    }

    @Test func entityLinksOpenOnTheStreetChannel() {
        let r = AppRouter()
        r.go(.ledger)
        #expect(r.open(url: url("paylog://shop/\(idA.uuidString)")))
        #expect(r.channel == .street)
        #expect(r.path == [.shop(idA)])
        #expect(r.open(url: url("paylog://pay/\(idB.uuidString)")))
        #expect(r.path == [.shopPay(shopID: idB, draft: nil)])
        #expect(r.open(url: url("paylog://pay")))
        #expect(r.path == [.shopPay(shopID: nil, draft: nil)])
        #expect(r.open(url: url("paylog://add")))           // 1.0 的手记深链
        #expect(r.path == [.shopPay(shopID: nil, draft: nil)])
        #expect(r.open(url: url("paylog://receipt/\(idA.uuidString.lowercased())")))
        #expect(r.path == [.receipt(idA)])
        #expect(r.open(url: url("paylog:///receipt/\(idB.uuidString)")))   // host 空、全在 path 里
        #expect(r.path == [.receipt(idB)])
    }

    @Test func bankLinksOpenEachCounter() {
        let r = AppRouter()
        for counter in BankCounter.allCases {
            #expect(r.open(url: url("paylog://bank/\(counter.rawValue)")))
            #expect(r.channel == .street)
            #expect(r.path == [.bank(counter)])
        }
    }

    @Test func settingsLinksOpenSettingsAndThePowerSheet() {
        let r = AppRouter()
        #expect(r.open(url: url("paylog://settings/power")))
        #expect(r.channel == .keeper)
        #expect(r.path == [.settings])
        #expect(r.sheet == .power)
        #expect(r.open(url: url("paylog://settings")))
        #expect(r.path == [.settings])
        #expect(r.sheet == nil)
    }

    /// AI 接口批 fix10：深链 `close` 不再收摊，只回街区根页（小组件的收摊钮改走 App Intent，见 AIFix10DeepLinkTests）。
    @Test func closeLinkOnlyOpensTheStreet() {
        let r = AppRouter()
        var closes = 0
        r.effects = AppRouterEffects(closeToday: { closes += 1; return "2026-11-24" }, runMockScreen: { _, _ in false })
        r.push(.receipt(idA))
        #expect(r.open(url: url("paylog://close")))
        #expect(closes == 0)
        #expect(r.channel == .street)
        #expect(r.path.isEmpty)
        #expect(r.overlay == nil)
    }

    @Test func mockLinkRunsTheRegistryPrepare() {
        let r = AppRouter()
        var asked: [String] = []
        r.effects = AppRouterEffects(closeToday: { nil }, runMockScreen: { id, router in
            asked.append(id)
            if id == "14-entry" { router.push(.receipt(UUID())); return true }
            return false
        })
        #expect(r.open(url: url("paylog://mock/14-entry")))
        #expect(r.path.count == 1)
        #expect(!r.open(url: url("paylog://mock/99-nothing")))
        #expect(asked == ["14-entry", "99-nothing"])
    }

    @Test func badLinksReturnFalseAndChangeNothing() {
        let r = AppRouter()
        r.sheetSwapDelay = .seconds(3600)
        r.go(.ledger)
        r.push(.trend)
        r.present(.period)
        let bad = ["https://street", "paylog://", "paylog://nowhere", "paylog://street/extra",
                   "paylog://shop", "paylog://shop/not-a-uuid", "paylog://pay/123", "paylog://receipt",
                   "paylog://receipt/\(idA.uuidString)/more", "paylog://bank", "paylog://bank/cash",
                   "paylog://settings/rules", "paylog://mock", "paylog://close/now", "paylog://keeper/x",
                   "paylog://add/1"]
        for s in bad {
            #expect(!r.open(url: url(s)), "\(s)")
        }
        #expect(r.channel == .ledger)
        #expect(r.path == [.trend])
        #expect(r.sheet == .period)
    }

    @Test func deepLinksRoundTripThroughTheirURL() {
        let links: [STDeepLink] = [.channel(.street), .channel(.board), .channel(.ledger), .keeper(say: nil, mic: false), .keeper(say: nil, mic: true),
                                   .keeper(say: "星巴克 32", mic: false), .shop(idA), .pay(shopID: idB), .pay(shopID: nil),
                                   .closeToday, .receipt(idA), .bank(.ious), .bank(.income), .bank(.vault),
                                   .settings(power: true), .settings(power: false), .mock("16b-settings-more")]
        for link in links {
            #expect(STDeepLink.parse(link.url) == link, "\(link.url)")
        }
    }
}
