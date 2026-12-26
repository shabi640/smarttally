//
//  ShortcutsGuideHandoffTests.swift
//  financeTests · v7 导航壳 —— 快捷指令磁贴「Set Up Wallet Logging」→ 槽 → 壳（`OpenShortcutsGuideIntent`）
//
//  钉：交接槽只认一次、过 10 分钟不认、往回拨钟一分钟内认（拨 30 秒认、拨 2 分钟不认）；
//  `ShellHandoff.drainShortcutsGuide`：空闲时开到 设置 › 快捷指令（刷卡记账）、弹层 / 覆盖层 / 新手引导 / 进店页开着时不取槽、没有槽就不动路由；
//  intent 的元数据（要打开 App、title）。
//  槽用各自一套 UserDefaults suite（不碰 App Group 的真槽）；挂 `.v7Serial`（同 `ShellHandoffTests`）。
//  ⚠️ 没有直接跑 `perform()`：它写的是 App Group 的真槽、还会举同进程的旗，测试宿主就是 App 本身，
//  旗一举壳那头的 onChange 可能抢先把槽取走，断言会时对时错。
//

import Testing
import Foundation
@testable import finance

@Suite(.v7Serial) @MainActor
struct ShortcutsGuideHandoffTests {

    private let t0 = Date(timeIntervalSince1970: 1_795_000_000)

    /// 干净的 defaults；调用方 `defer { d.removePersistentDomain(forName: name) }`。
    private func isolated() -> (defaults: UserDefaults, name: String) {
        let name = "sg-test-\(UUID())"
        return (UserDefaults(suiteName: name)!, name)
    }

    // MARK: - 槽

    @Test func slotIsTakenOnlyOnce() {
        let (d, name) = isolated()
        defer { d.removePersistentDomain(forName: name) }
        #expect(!ShortcutsGuideHandoff.take(now: t0, defaults: d))               // 没有槽
        ShortcutsGuideHandoff.request(at: t0, defaults: d)
        #expect(d.object(forKey: ShortcutsGuideHandoff.key) is Date)             // 槽里只有一个时间戳
        #expect(ShortcutsGuideHandoff.take(now: t0.addingTimeInterval(5), defaults: d))
        #expect(!ShortcutsGuideHandoff.take(now: t0.addingTimeInterval(6), defaults: d))   // 取走即删
    }

    @Test func slotExpiresAfterTenMinutes() {
        let (d, name) = isolated()
        defer { d.removePersistentDomain(forName: name) }
        #expect(ShortcutsGuideHandoff.ttl == 10 * 60)

        ShortcutsGuideHandoff.request(at: t0, defaults: d)
        #expect(ShortcutsGuideHandoff.take(now: t0.addingTimeInterval(9 * 60), defaults: d))   // 9 分钟还认

        ShortcutsGuideHandoff.request(at: t0, defaults: d)
        #expect(!ShortcutsGuideHandoff.take(now: t0.addingTimeInterval(10 * 60 + 1), defaults: d))   // 过 10 分钟不认
        #expect(d.object(forKey: ShortcutsGuideHandoff.key) == nil)                                  // 过期的也删
    }

    @Test func clockSetBackTwoMinutesIsRefusedButThirtySecondsIsFine() {
        let (d, name) = isolated()
        defer { d.removePersistentDomain(forName: name) }

        ShortcutsGuideHandoff.request(at: t0, defaults: d)
        #expect(!ShortcutsGuideHandoff.take(now: t0.addingTimeInterval(-120), defaults: d))     // 往回拨 2 分钟：不认
        #expect(d.object(forKey: ShortcutsGuideHandoff.key) == nil)                              // 不认的也删

        ShortcutsGuideHandoff.request(at: t0, defaults: d)
        #expect(ShortcutsGuideHandoff.take(now: t0.addingTimeInterval(-30), defaults: d))       // 往回拨 30 秒：认
    }

    // MARK: - 壳

    @Test func idleRouterOpensTheWalletSection() {
        let (d, name) = isolated()
        defer { d.removePersistentDomain(forName: name) }
        let router = AppRouter()
        router.go(.ledger)
        ShortcutsGuideHandoff.request(at: t0, defaults: d)

        let opened = ShellHandoff.drainShortcutsGuide(router: router, defaults: d, now: t0)
        #expect(opened)
        #expect(router.channel == .keeper)
        #expect(router.path == [.settings, .shortcutsGuide(.wallet)])
        #expect(!ShortcutsGuideHandoff.take(now: t0, defaults: d))                 // 槽取走了
        #expect(!ShellHandoff.drainShortcutsGuide(router: router, defaults: d, now: t0))   // 同一次点击只开一回
    }

    @Test func openShortcutsGuideReplacesTheKeeperStack() {
        let router = AppRouter()
        router.go(.keeper)
        router.push(.settings)
        router.push(.about)
        router.openShortcutsGuide(.scan)
        #expect(router.channel == .keeper)
        #expect(router.path == [.settings, .shortcutsGuide(.scan)])
    }

    @Test func anOpenSheetKeepsTheSlipForLater() {
        let (d, name) = isolated()
        defer { d.removePersistentDomain(forName: name) }
        let router = AppRouter()
        router.present(.power)
        #expect(router.sheet != nil)
        ShortcutsGuideHandoff.request(at: t0, defaults: d)

        #expect(!ShellHandoff.drainShortcutsGuide(router: router, defaults: d, now: t0))
        #expect(router.channel == .street)
        #expect(router.path.isEmpty)
        #expect(ShortcutsGuideHandoff.take(now: t0, defaults: d))                  // 槽还在
    }

    @Test func anOverlayKeepsTheSlipForLater() {
        let (d, name) = isolated()
        defer { d.removePersistentDomain(forName: name) }
        let router = AppRouter()
        router.show(.dayClosed(dayKey: "2026-11-24"))
        ShortcutsGuideHandoff.request(at: t0, defaults: d)

        #expect(!ShellHandoff.drainShortcutsGuide(router: router, defaults: d, now: t0))
        #expect(router.path.isEmpty)
        #expect(ShortcutsGuideHandoff.take(now: t0, defaults: d))
    }

    @Test func onboardingKeepsTheSlipForLater() {
        let (d, name) = isolated()
        defer { d.removePersistentDomain(forName: name) }
        let router = AppRouter(onboarding: .start)
        ShortcutsGuideHandoff.request(at: t0, defaults: d)

        #expect(!ShellHandoff.drainShortcutsGuide(router: router, defaults: d, now: t0))
        #expect(router.onboarding == .start)
        #expect(router.path.isEmpty)
        #expect(ShortcutsGuideHandoff.take(now: t0, defaults: d))
    }

    @Test func aHalfFilledShopPageIsNotThrownAway() {
        let (d, name) = isolated()
        defer { d.removePersistentDomain(forName: name) }
        let router = AppRouter()
        router.push(.shopPay(shopID: nil, draft: nil))                             // 用户正在 06 上填着
        ShortcutsGuideHandoff.request(at: t0, defaults: d)

        #expect(!ShellHandoff.drainShortcutsGuide(router: router, defaults: d, now: t0))
        #expect(router.path == [.shopPay(shopID: nil, draft: nil)])                // 那一页还在
        #expect(ShortcutsGuideHandoff.take(now: t0, defaults: d))
    }

    @Test func noSlipMeansNothingMoves() {
        let (d, name) = isolated()
        defer { d.removePersistentDomain(forName: name) }
        let router = AppRouter()
        router.push(.shops)

        #expect(!ShellHandoff.drainShortcutsGuide(router: router, defaults: d, now: t0))
        #expect(router.channel == .street)
        #expect(router.path == [.shops])
    }

    @Test func anExpiredSlipOpensNothing() {
        let (d, name) = isolated()
        defer { d.removePersistentDomain(forName: name) }
        let router = AppRouter()
        ShortcutsGuideHandoff.request(at: t0, defaults: d)

        let late = t0.addingTimeInterval(ShortcutsGuideHandoff.ttl + 1)
        #expect(!ShellHandoff.drainShortcutsGuide(router: router, defaults: d, now: late))
        #expect(router.path.isEmpty)
    }

    // MARK: - intent 的元数据

    @Test func intentMetadata() {
        #expect(OpenShortcutsGuideIntent.openAppWhenRun == true)
        let key: String = OpenShortcutsGuideIntent.title.key
        #expect(key == "Set Up Wallet Logging")
        #expect(OpenShortcutsGuideIntent.isDiscoverable == true)                   // 默认值：快捷指令里看得见
    }

    /// 磁贴的标题、说明、搜索词里不许出现 apple / siri（不分大小写）：苹果刚因为这条退过一个构建（ITMS-90626）。
    /// 口令与短标题在 `FinanceAppShortcuts` 里、测试读不到，靠看一眼那几行（派工单逐字给的）。
    @Test func tileMetadataNamesNeitherAppleNorSiri() {
        let title: String = OpenShortcutsGuideIntent.title.key
        let description: String = OpenShortcutsGuideIntent.description.descriptionText.key
        let keywords: [String] = OpenShortcutsGuideIntent.description.searchKeywords.map { (k: LocalizedStringResource) -> String in k.key }
        #expect(!keywords.isEmpty)
        for text in [title, description] + keywords {
            let lowered = text.lowercased()
            if lowered.contains("apple") { Issue.record("含 apple：\(text)") }
            if lowered.contains("siri") { Issue.record("含 siri：\(text)") }
        }
        #expect(description == "Opens Smart Tally at the steps for logging card payments automatically with a Wallet automation.")
    }
}
