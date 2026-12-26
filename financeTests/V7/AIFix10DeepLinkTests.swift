//
//  AIFix10DeepLinkTests.swift
//  financeTests · v7 AI 接口批 fix10（规格 §9 第 0 步 = §10 第 1、2 条）
//
//  ① `paylog://mock/<屏>` 只在夹具 / DEBUG 下跑（`MockupScreenRegistry.isAllowed`；不许时 prepare 一次都不调）。
//  ② `paylog://close` 不再收摊：只回街区根页、一行不写（假 effects 数次数 + 真库数 DayClose 行）；
//     小组件的收摊钮走 `CloseTodayFromWidgetIntent` → App Group 槽 → `ShellHandoff.drainWidgetClose` → 收 + 04。
//  ⚠️ 挂 `.v7Serial`：intent 那一条读写 App Group defaults 的同一个键（前后都清）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIFix10DeepLinkTests {

    private let receiptID = UUID(uuidString: "00000000-0000-4000-8000-0000000F1010")!

    private func url(_ s: String) -> URL { URL(string: s)! }

    /// 每条测试一份自己的 defaults（不碰 App Group 那一份）。
    private func isolatedDefaults() -> UserDefaults {
        let name = "AIFix10DeepLinkTests-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    // MARK: - ① mock 深链

    @Test func mockScreensOnlyRunInFixtureOrDebug() {
        #expect(MockupScreenRegistry.isAllowed(fixture: true, debugBuild: false))
        #expect(MockupScreenRegistry.isAllowed(fixture: false, debugBuild: true))
        #expect(MockupScreenRegistry.isAllowed(fixture: true, debugBuild: true))
        #expect(!MockupScreenRegistry.isAllowed(fixture: false, debugBuild: false))   // 正式构建 + 真库
        // 单测跑的是 Debug 构建：这一进程里是放行的（实拍 / 调试照旧能用）。
        #expect(MockupScreenRegistry.isAllowedHere)
    }

    @Test func registryDoesNothingWhenNotAllowed() throws {
        let container = try SharedModelContainer.makeInMemoryContainer()
        let context = ModelContext(container)
        var prepared: [String] = []
        let screens = [MockupScreen(id: "24-newshop") { router, _ in
            prepared.append("24-newshop")
            router.push(.receipt(receiptID))
        }]
        let router = AppRouter()
        #expect(!MockupScreenRegistry.run(id: "24-newshop", router: router, context: context, screens: screens, allowed: false))
        #expect(prepared.isEmpty)
        #expect(router.path.isEmpty)
        #expect(MockupScreenRegistry.run(id: "24-newshop", router: router, context: context, screens: screens, allowed: true))
        #expect(prepared == ["24-newshop"])
        #expect(router.path == [.receipt(receiptID)])
    }

    @Test func mockLinkThroughTheRouterIsANoOpWhenTheRegistryRefuses() throws {
        let container = try SharedModelContainer.makeInMemoryContainer()
        let context = ModelContext(container)
        var prepared = 0
        let screens = [MockupScreen(id: "13-shop-budget") { _, _ in prepared += 1 }]
        let r = AppRouter()
        r.sheetSwapDelay = .seconds(3600)
        r.go(.ledger)
        r.push(.trend)
        r.present(.period)
        // 壳的 live effects 形状，只把「许不许」钉成正式构建的 false。
        r.effects = AppRouterEffects(closeToday: { nil }, runMockScreen: { id, router in
            MockupScreenRegistry.run(id: id, router: router, context: context, screens: screens, allowed: false)
        })
        #expect(!r.open(url: url("paylog://mock/13-shop-budget")))
        #expect(prepared == 0)
        // 整条深链无操作：频道、栈、弹层都原样。
        #expect(r.channel == .ledger)
        #expect(r.path == [.trend])
        #expect(r.sheet == .period)
    }

    // MARK: - ② close 深链

    @Test func closeLinkOnlyGoesToTheStreetAndNeverCloses() {
        let r = AppRouter()
        var closes = 0
        r.effects = AppRouterEffects(closeToday: { closes += 1; return "2026-11-24" }, runMockScreen: { _, _ in false })
        r.push(.receipt(receiptID))
        r.go(.keeper)
        #expect(r.open(url: url("paylog://close")))
        #expect(closes == 0)
        #expect(r.channel == .street)
        #expect(r.path.isEmpty)          // 街区根页：今天块的「收摊」钮在这儿，按不按由用户
        #expect(r.overlay == nil)
        #expect(r.sheet == nil)
        #expect(r.open(url: url("paylog:///close")))
        #expect(closes == 0)
    }

    @Test func closeLinkWritesNothingToARealStore() throws {
        let container = try SharedModelContainer.makeInMemoryContainer()
        let context = ModelContext(container)
        let r = AppRouter()
        r.effects = .live(context: context)
        let before = try context.fetchCount(FetchDescriptor<DayClose>())
        let records = try context.fetchCount(FetchDescriptor<ChangeRecord>())
        #expect(r.open(url: url("paylog://close")))
        #expect(try context.fetchCount(FetchDescriptor<DayClose>()) == before)
        #expect(try context.fetchCount(FetchDescriptor<ChangeRecord>()) == records)
        #expect(DayCloseEngine.dayClose(dayKey: DayCloseEngine.currentDayKey(), context: context) == nil)
        #expect(r.overlay == nil)
    }

    @Test func widgetCloseStillClosesAndShowsTheSlip() {
        let r = AppRouter()
        r.sheetSwapDelay = .seconds(3600)
        var closes = 0
        r.effects = AppRouterEffects(closeToday: { closes += 1; return "2026-11-24" }, runMockScreen: { _, _ in false })
        r.go(.ledger)
        r.push(.trend)
        r.present(.period)
        r.closeTodayFromWidget()
        #expect(closes == 1)
        #expect(r.channel == .street)
        #expect(r.path.isEmpty)
        #expect(r.sheet == nil)
        #expect(r.overlay == .dayClosed(dayKey: "2026-11-24"))

        r.hideOverlay()
        r.effects = AppRouterEffects(closeToday: { nil }, runMockScreen: { _, _ in false })   // 收不了（库降级之类）
        r.closeTodayFromWidget()
        #expect(r.overlay == nil)
    }

    // MARK: - ② 小组件 intent → 槽 → 壳

    @Test func handoffSlotIsTakenOnceAndExpires() {
        let d = isolatedDefaults()
        let t0 = Date(timeIntervalSince1970: 1_795_000_000)
        #expect(!WidgetCloseHandoff.take(now: t0, defaults: d))
        WidgetCloseHandoff.request(at: t0, defaults: d)
        #expect(WidgetCloseHandoff.take(now: t0.addingTimeInterval(5), defaults: d))
        #expect(!WidgetCloseHandoff.take(now: t0.addingTimeInterval(6), defaults: d))   // 取走即删

        WidgetCloseHandoff.request(at: t0, defaults: d)
        #expect(!WidgetCloseHandoff.take(now: t0.addingTimeInterval(WidgetCloseHandoff.ttl + 1), defaults: d))   // 过期不替他收
        #expect(d.object(forKey: WidgetCloseHandoff.key) == nil)                                                  // 过期的也删
    }

    @Test func shellDrainClosesOnlyWhenTheWidgetAsked() {
        let d = isolatedDefaults()
        let r = AppRouter()
        var closes = 0
        r.effects = AppRouterEffects(closeToday: { closes += 1; return "2026-11-24" }, runMockScreen: { _, _ in false })
        let now = Date()
        #expect(!ShellHandoff.drainWidgetClose(router: r, defaults: d, now: now))
        #expect(closes == 0)
        WidgetCloseHandoff.request(at: now, defaults: d)
        #expect(ShellHandoff.drainWidgetClose(router: r, defaults: d, now: now))
        #expect(closes == 1)
        #expect(r.overlay == .dayClosed(dayKey: "2026-11-24"))
        #expect(!ShellHandoff.drainWidgetClose(router: r, defaults: d, now: now))   // 同一次按下只收一回
        #expect(closes == 1)
    }

    @Test func intentPerformDropsTheSlipAndRaisesTheFlag() async throws {
        let shared = WidgetCloseHandoff.sharedDefaults
        shared.removeObject(forKey: WidgetCloseHandoff.key)
        defer { shared.removeObject(forKey: WidgetCloseHandoff.key) }
        let before = WidgetCloseSignal.shared.requestedAt
        _ = try await CloseTodayFromWidgetIntent().perform()
        #expect(WidgetCloseSignal.shared.requestedAt != nil)
        #expect(WidgetCloseSignal.shared.requestedAt != before)
        #expect(WidgetCloseHandoff.take(defaults: shared))
        // 只给小组件：快捷指令里不出现；要把 App 拉到前台（收完摆 04）。
        #expect(!CloseTodayFromWidgetIntent.isDiscoverable)
        #expect(CloseTodayFromWidgetIntent.supportedModes == .foreground(.immediate))
    }
}
