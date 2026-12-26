//
//  MockupScreensU9.swift
//  finance · v7 屏幕组 U9（固定账单）—— `-v7Screen <id>` / `paylog://mock/<id>` 的 prepare
//
//  壳跑 prepare 时：引擎已装好、router 在街区根页、库里是稿图数据（`-v7Fixture mockup`，现在 = 11.24 09:41）。
//  · 27 / 28 / 38：固定账单从设置进（UI-SPEC §3.13「27 ← 设置」；设置在掌柜频道，N-NOTES ② 深链 `settings`）⇒ 掌柜频道里 push 16 → 27（→ 28）；
//    28 / 38 是房租（`IDs.billRent`）；夹具底子就是 27 稿图的状态（电费 11 月已跳过、下一张 12.24 —— FIXTURE §5）。
//  · 50：49 的街区（规划派 + 昨天已收摊 + 电费今天到日子 —— 同 U1 的 `49-due`）再开 `.dueBill(电费)`；
//    改库只在夹具模式下做（⛔ 一条 `paylog://mock/50-due-sheet` 不能动真用户的库），不在夹具模式只开弹层。
//  · `28-bill-new`：不是稿图编号，给自检看新建态（27 的 ＋ /「加一条」）。
//  · 192–195（第六轮 R6A）：新建页店招下面多一排「账单｜进账」两档开关 ——
//    192 一进来（账单档）· 193 进账档刚切过来（空草稿、默认工资）· 194 进账档填好了（转账 · 妈妈 · £200 · 1 号 · 生活费）·
//    195 进账档撞上夹具里那条在跑的工资（工资 · 公司 · £3,200 · 20 号）。193–195 的草稿放进 `BillMockupPresets`，页面出现时取走一次。
//    夹具「现在」是 11.24，194 选的是每月 1 号 ⇒ 这个月那天已经过了：掌柜那一句是 ①③④（「第一张 12.01 自动进钱庄…现在不记账。这个月那一笔要记…」），
//    正好对上新稿 194（设计 11-17 改的：一种情况一句、都成立就都说）。
//    196 / 204 是设计的对照板，不是页面（not-built.tsv 留着那两行）。
//  · `28-bill-income`：不是稿图编号，给自检看 28 改一条「固定进账」那一页（夹具里那条工资，27 的「固定进账」那一行点进去）。
//  ⚠️ 这一份由屏幕组提供、总控把 `MockupScreensU9.screens` 接进 `MockupScreenRegistry.all()`（见 U9-NOTES ③）。
//  49「到日子了」归 U1（`MockupScreensU1` 的 `49-due`），这里不重复注册。
//

import Foundation
import SwiftData

enum MockupScreensU9 {

    static let screens: [MockupScreen] = [
        MockupScreen(id: "27-bills") { router, _ in
            openBills(router)
        },
        MockupScreen(id: "28-bill") { router, _ in
            openBills(router)
            router.push(.bill(MockupFixture.IDs.billRent))
        },
        MockupScreen(id: "38-del-bill") { router, _ in
            openBills(router)
            router.push(.bill(MockupFixture.IDs.billRent))
            router.present(.deleteBill(MockupFixture.IDs.billRent))
        },
        MockupScreen(id: "50-due-sheet") { router, context in
            router.go(.street)
            router.popToRoot()
            if SharedModelContainer.shared.isMockupFixture { dueToday(context) }
            router.present(.dueBill(MockupFixture.IDs.billElectricity))
        },
        MockupScreen(id: "28-bill-new") { router, _ in
            openBills(router)
            router.push(.bill(BillPage.newID))
        },
        // 自检：28 改一条 · 固定进账（夹具那条工资）
        MockupScreen(id: "28-bill-income") { router, _ in
            openBills(router)
            router.push(.bill(MockupFixture.IDs.incomeSalaryTemplate))
        },
        // 自检：28 改一条 · 停掉的固定进账（每月 15 号；夹具里没有 15 号在跑的工资，再开不撞）
        MockupScreen(id: "28-bill-income-paused") { router, context in
            if SharedModelContainer.shared.isMockupFixture { seedPausedSalary(context, id: pausedSalaryID, day: 15) }
            openBills(router)
            router.push(.bill(pausedSalaryID))
        },
        // 自检：28 改一条 · 停掉的固定进账（每月 20 号；夹具里本来就有一条在跑的「工资 · 公司 · 20 号」，再开就撞）
        MockupScreen(id: "28-bill-income-paused-dup") { router, context in
            if SharedModelContainer.shared.isMockupFixture { seedPausedSalary(context, id: pausedSalaryDupID, day: 20) }
            openBills(router)
            router.push(.bill(pausedSalaryDupID))
        },
        // 192 加一条 · 一进来（账单档）
        MockupScreen(id: "192-bill-new") { router, _ in
            openBills(router)
            router.push(.bill(BillPage.newID))
        },
        // 193 进账档 · 刚切过来：空草稿（默认工资）
        MockupScreen(id: "193-bill-new-income") { router, _ in
            BillMockupPresets.newPage = (.income, IncomeDraft())
            openBills(router)
            router.push(.bill(BillPage.newID))
        },
        // 194 进账档 · 填好了：转账 · 妈妈 · 200 · 每月 1 号 · 生活费 · 自动进
        MockupScreen(id: "194-bill-new-income-filled") { router, _ in
            BillMockupPresets.newPage = (.income, IncomeDraft(source: .transfer, from: L("妈妈", "Mum"), amount: 200, day: 1,
                                                             note: L("生活费", "allowance"), auto: true))
            openBills(router)
            router.push(.bill(BillPage.newID))
        },
        // 195 进账档 · 撞上已有的一条：工资 · 公司 · 3200 · 每月 20 号（夹具里那条在跑的工资）
        MockupScreen(id: "195-bill-new-income-dup") { router, _ in
            BillMockupPresets.newPage = (.income, IncomeDraft(source: .salary, from: L("公司", "Work"), amount: 3200, day: 20,
                                                             note: "", auto: true))
            openBills(router)
            router.push(.bill(BillPage.newID))
        },
    ]

    /// 自检屏放进库里的两条停掉的工资（写死的 id：重复打开不会多出来）。
    static let pausedSalaryID = UUID(uuidString: "5E1F0028-0000-4000-8000-0000000000A1")!
    static let pausedSalaryDupID = UUID(uuidString: "5E1F0028-0000-4000-8000-0000000000A2")!

    /// 往库里插一条**停掉的**固定进账（工资 · 旧公司 · 3000 · 主币种 · 每月 `day` 号；写法同 `MockupBuilder` 里工资那条）。
    /// 已经有了就不再插；只存库，不走 `BillsEngine.add / stop`（不要多出回执）。只在夹具模式下调（⛔ 不动真用户的库）。
    @MainActor static func seedPausedSalary(_ context: ModelContext, id: UUID, day: Int) {
        let exists = ((try? context.fetch(FetchDescriptor<RecurringTemplate>())) ?? []).contains { $0.id == id }
        guard !exists else { return }
        let tpl = RecurringTemplate(merchant: L("旧公司", "Old job"), amount: -3000, currency: StreetSettings.homeCurrency,
                                    categoryName: IncomeSource.salary.rawValue,
                                    period: RecurringTemplate.periodMonthly, nextDueDate: MockupFixture.date(2026, 10, day, 8, 0),
                                    isActive: false, anchorDay: day, entryKind: LedgerEntryKind.income.rawValue)
        tpl.id = id
        context.insert(tpl)
        try? context.save()
    }

    /// 掌柜频道：16 设置 → 27 固定账单。
    @MainActor static func openBills(_ router: AppRouter) {
        router.go(.keeper)
        router.popToRoot()
        router.push(.settings)
        router.push(.bills)
    }

    /// 49 / 50 的底子：本月电力 £1,200 + 收了 11.23（稿图 02 / 49 没有昨天那张纸条）+ 电费今天 09:00 到日子（`makeBillDue`）。
    @MainActor static func dueToday(_ context: ModelContext) {
        try? MockupFixture.seedPowerPlan(context: context)
        if DayCloseEngine.canClose(dayKey: "2026-11-23", context: context) {
            _ = try? DayCloseEngine.close(dayKey: "2026-11-23", context: context)
        }
        try? MockupFixture.makeBillDue(context: context)
    }
}

/// `MockupScreensU9` 的 prepare 往这里放新建页进账档的预置草稿，`BillPage` 新建态出现时取走（取一次就清）。App 正常用永远是 nil。
@MainActor
enum BillMockupPresets {
    static var newPage: (mode: BillNewMode, income: IncomeDraft)?

    static func takeNewPage() -> (mode: BillNewMode, income: IncomeDraft)? { defer { newPage = nil }; return newPage }
}
