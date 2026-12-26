//
//  MockupScreensU7.swift
//  finance · v7 屏幕组 U7（设置）—— 实拍 / 深链 `mock/<id>` 用的 prepare（契约 §3「屏幕注册表」）
//
//  总控把 `MockupScreensU7.screens` 拼进 `MockupScreenRegistry.all()`。prepare 进来时 router 在街区根页、库里是稿图数据集。
//  设置的正门在掌柜频道（UI-SPEC §2「齿轮进账本设置」；16 的返回钮写「‹ 掌柜」）⇒ 先 `go(.keeper)` 再 push。
//  16 / 16b / 61 / 62 的稿图里本月电力是 £1,200（16「本月电力 £1,200」、61「现在 £1,200」、62「本期剩 £996」）⇒ 先
//  `MockupFixture.seedPowerPlan`（夹具默认是看看派）。
//  16 / 16b / 72 的稿图是「没联网」的样子 ⇒ prepare 先把联网同意清回「没问过」；`16b-settings-online` / `72-about-online` 是 F1 的自检屏（稿图没有）。
//  25-yen 归 U1（U1 简报的 MockupScreens 一节注册了它），这里不重复注册（同 id 注册两次以先注册的为准，还会打警告）。
//

import Foundation
import SwiftData

enum MockupScreensU7 {
    static let screens: [MockupScreen] = [
        // 16 账本设置（顶上）
        MockupScreen(id: "16-settings") { router, context in
            try? MockupFixture.seedPowerPlan(context: context)
            AssistantConsentStore.reset()
            openSettings(router)
        },
        // 16b 往下翻：第八轮新稿把 16b 滚到了列表最底下（`settingsPage(709)`，最底下是「快捷指令」「关于」两行）⇒ 出现后滚到底（`pendingScrollToBottom`）。
        // 只这一屏；下面几张自检屏（-ask / -online）照旧滚到「账本」节头（和「往下翻」条同一条路）。
        // 新稿 383eaeea 的 16b 画的是「掌柜联网（开）· 开着 · …」（订着 · 点过同意 · 开着）⇒ 夹具记成同意过（第三轮 S4）。
        MockupScreen(id: "16b-settings-more") { router, context in
            try? MockupFixture.seedPowerPlan(context: context)
            AssistantConsentStore.set(.granted, now: MockupFixture.now)
            AssistantConsentStore.setCardRev(AssistantConsentStore.latestCardRev)   // 代表在 1.1 里点过新卡的人（下一版 · 截图记账：不然对掌柜说话会先出「再摆」卡）
            SettingsConsentToggle.reset()
            SettingsPage.pendingScrollToBottom = true
            openSettings(router)
        },
        // 自检（稿图没有，界面测试用）：16b 的「掌柜联网」还没点过同意（订着 · 还没点过同意 / 没订 · 也没点过同意，看 `-v7Sub`）
        MockupScreen(id: "16b-settings-ask") { router, context in
            try? MockupFixture.seedPowerPlan(context: context)
            AssistantConsentStore.reset()
            SettingsConsentToggle.reset()
            SettingsPage.pendingScrollToLedger = true
            openSettings(router)
        },
        // F1 自检（稿图没有）：16b 的「掌柜联网」开着
        MockupScreen(id: "16b-settings-online") { router, context in
            try? MockupFixture.seedPowerPlan(context: context)
            AssistantConsentStore.set(.granted, now: MockupFixture.now)
            AssistantConsentStore.setCardRev(AssistantConsentStore.latestCardRev)   // 代表在 1.1 里点过新卡的人（下一版 · 截图记账：不然对掌柜说话会先出「再摆」卡）
            SettingsPage.pendingScrollToLedger = true
            openSettings(router)
        },
        // 61 设本月电力（16 变暗 + 弹层）
        MockupScreen(id: "61-power") { router, context in
            try? MockupFixture.seedPowerPlan(context: context)
            openSettings(router)
            router.present(.power)
        },
        // 62 结账日（16 变暗 + 弹层；单子里「本期剩」要电力）
        MockupScreen(id: "62-period") { router, context in
            try? MockupFixture.seedPowerPlan(context: context)
            openSettings(router)
            router.present(.period)
        },
        // 35 改日期（28 房租那一页变暗 + 弹层）：设置 → 固定账单 → 房租 → 改日期
        MockupScreen(id: "35-day") { router, _ in
            openSettings(router)
            router.push(.bills)
            router.push(.bill(MockupFixture.IDs.billRent))
            router.present(.billDay(billID: MockupFixture.IDs.billRent))
        },
        // 自检（稿图没有）：35 改日期 · 在跑的固定进账（旧公司 · 每月 15 号），一打开就选中 20 号 —— 夹具里那条工资就在 20 号，所以撞上
        MockupScreen(id: "35-day-income-dup") { router, context in
            if SharedModelContainer.shared.isMockupFixture {
                seedRunningSalary(context, id: runningSalaryID, day: 15)
                BillDayMockupPresets.selection = 20
            }
            openSettings(router)
            router.push(.bills)
            router.push(.bill(runningSalaryID))
            router.present(.billDay(billID: runningSalaryID))
        },
        // 72 关于：设置 → 关于（返回钮「‹ 设置」）
        MockupScreen(id: "72-about") { router, _ in
            AssistantConsentStore.reset()
            openSettings(router)
            router.push(.about)
        },
        // F1 自检（稿图没有）：72 联网了的那两句
        MockupScreen(id: "72-about-online") { router, _ in
            AssistantConsentStore.set(.granted, now: MockupFixture.now)
            AssistantConsentStore.setCardRev(AssistantConsentStore.latestCardRev)   // 代表在 1.1 里点过新卡的人（下一版 · 截图记账：不然对掌柜说话会先出「再摆」卡）
            openSettings(router)
            router.push(.about)
        },
    ]

    /// 自检屏放进库里的那条在跑的工资（写死的 id：重复打开不会多出来）。
    static let runningSalaryID = UUID(uuidString: "5E1F0035-0000-4000-8000-0000000000A1")!

    /// 往库里插一条**在跑的**固定进账（工资 · 旧公司 · 3000 · 主币种 · 每月 `day` 号，下一张 12.`day`；写法同 `MockupBuilder` 里工资那条）。
    /// 已经有了就不再插；只存库，不走 `BillsEngine.add`（不要多出回执）。只在夹具模式下调（⛔ 不动真用户的库）。
    @MainActor
    private static func seedRunningSalary(_ context: ModelContext, id: UUID, day: Int) {
        let exists = ((try? context.fetch(FetchDescriptor<RecurringTemplate>())) ?? []).contains { $0.id == id }
        guard !exists else { return }
        let tpl = RecurringTemplate(merchant: L("旧公司", "Old job"), amount: -3000, currency: StreetSettings.homeCurrency,
                                    categoryName: IncomeSource.salary.rawValue,
                                    period: RecurringTemplate.periodMonthly, nextDueDate: MockupFixture.date(2026, 12, day, 8, 0),
                                    isActive: true, anchorDay: day, entryKind: LedgerEntryKind.income.rawValue)
        tpl.id = id
        context.insert(tpl)
        try? context.save()
    }

    @MainActor
    private static func openSettings(_ router: AppRouter) {
        router.go(.keeper)
        router.popToRoot()
        router.push(.settings)
    }
}
