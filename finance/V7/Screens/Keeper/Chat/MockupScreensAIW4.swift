//
//  MockupScreensAIW4.swift
//  finance · v7 AI 接口批第四轮 · W4 的稿图屏（`-v7Screen <id>` / 夹具模式下的 `paylog://mock/<id>`）
//
//  171-chat-undo-more：撤销确认小票的另外两种行（UI-SPEC §3.23；Windows 审查清单 A5、RULINGS H3-88）。
//  原来的两个自检屏 w4-undo-fields / w4-undo-autopost 并进这一屏（设计 11-13 交了稿）。两张卡都由 `AssistantUndoPlan.make` 拼（和掌柜摆卡同一份）：
//  ① 15:10「撤销」→ 改固定账单 房租的那条回执（11.22，我做的）：一条回执里改了金额和备注 →「金额回到 £1,250 → £1,200」「备注回到「涨价了」→ 房东」；
//     夹具里房租的备注是「房东 · 自动缴」，这里先把它写成稿图的「房东」再改（只在夹具库里）。卡的标题是那条回执自己的标题（RULINGS H2「H3-88 落地时总控定的三处」③，
//     设计 11-15 第五轮照这个改了稿图 171：「撤销 · 改了固定账单 房租」/ "Undo · Edited fixed bill Rent"）。
//  ② 15:12 → 撤账单自动打出来的那一张（11.06，自动的）→「那张小票 · 收回 · 订阅铺本月 £15.99 → £0」「这一期 · 记成跳过 · 不再自动打」「下一期 · 12.06 照常自动打」。
//     稿图那张是 Netflix；夹具 / 稿图屏不用真公司名（用户 11-09），这里把夹具那条 £15.99、6 号、订阅铺的账单改叫品类名「视频会员 / Streaming」，
//     删掉夹具里它 11.06 那张，再真跑一趟 11.06 的维护让它自动打出来（订阅铺 11 月只剩这一张，所以是「£15.99 → £0」）。
//  回执的时刻钉到稿图那一刻（11.22 / 11.06），所以「那条回执」那一行印日子。⛔ 只在夹具模式下写：`V7LaunchOptions.isMockupFixture`。
//
//  185-chat-undo-income（第五轮新稿 · UI-SPEC §3.24 · R5B）：撤自动进的固定进账（工资）。15:20「把这个月的工资撤了」→ 确认小票 P-99：
//  「撤销 · 自动进的 工资 £3,200」/ 11.20 那条回执 · 自动的 / 那笔进账 · 收回 · 本月进账 £3,404 → £204 / 自动存的 · 一起收回 · 日本机票 £800 → £500 /
//  这一期 · 记成跳过 · 不再自动进 / 下一期 · 12.20 照常自动进 / 这次撤销。卡同样由 `AssistantUndoPlan.make` 拼。
//  夹具里 11.20 那笔工资是手摆的（回执里没有固定进账的模板，认不出是自动进的）：`autoLoggedSalary` 换成真跑一趟 11.20 的维护让它自动进。
//
//  r6d-undo-two-goals / r6d-undo-goal-deleted（第六轮 R6D · 自检屏，不是稿图编号，只为实拍看「自动存的」那一格怎么排）：稿图 203（UI-SPEC §3.25 末段）是对照板，
//  App 里不做那一屏；它画的两种排法在这里各摆一张 185 那样的小票 ——
//  · r6d-undo-two-goals：应急也开自动存 £100（夹具里只有日本机票开着），工资自动进之后一笔存进两个目标 →「自动存的」一个目标一行；
//  · r6d-undo-goal-deleted：工资自动进之后把日本机票目标删了（存的钱还在金库里）→「一起收回 · 日本机票 £300 · 目标已经删了」。
//

import Foundation
import SwiftData

enum MockupScreensAIW4 {

    static let screens: [MockupScreen] = [
        MockupScreen(id: "171-chat-undo-more") { router, context in prepare171(router, context) },
        MockupScreen(id: "185-chat-undo-income") { router, context in prepare185(router, context) },
        MockupScreen(id: "r6d-undo-two-goals") { router, context in prepareTwoGoals(router, context) },
        MockupScreen(id: "r6d-undo-goal-deleted") { router, context in prepareGoalDeleted(router, context) },
    ]

    @MainActor static func prepare171(_ router: AppRouter, _ context: ModelContext) {
        guard V7LaunchOptions.isMockupFixture else { return }
        KeeperHomeChrome.hidesSubtitle = true                     // 稿图 171 是 `chat(…, { sub: '' })`（同 91）
        let lang = MockupFixture.defaultLang
        let ctx = AssistantToolContext(modelContext: context, now: MockupFixture.now, lang: lang, services: AssistantServices())
        if router.channel != .keeper { router.go(.keeper) }

        // ① 改固定账单 房租（11.22 10:00，我做的）：金额 £1,200 → £1,250、备注「房东」→「涨价了」。
        if let edit = rentEdit(context, lang: lang) {
            show(AssistantUndoPlan.make(edit, ctx: ctx), said: L("撤销", "Undo", lang), previewID: "p_97", at: (15, 10), lang: lang)
        }

        // ② 11.06 自动打出来的那一张（自动的）。
        if let bill = BillsEngine.bill(id: MockupFixture.IDs.billNetflix, context: context) {
            let name = L("视频会员", "Streaming", lang)
            let nov6 = MockupFixture.date(2026, 11, 6, 6, 5)
            let printed = ((try? context.fetch(FetchDescriptor<Transaction>())) ?? [])
                .filter { $0.merchant == bill.merchant && StreetClock.calendar.isDate($0.date, inSameDayAs: nov6) }
            for tx in printed { context.delete(tx) }
            bill.merchant = name
            bill.nextDueDate = nov6
            bill.lastPostedAt = MockupFixture.date(2026, 10, 6, 6, 5)
            try? context.save()
            if let auto = (try? BillsEngine.runDue(context: context, now: MockupFixture.date(2026, 11, 6, 9, 0)))?
                .first(where: { $0.entityIDs.contains(bill.id) }) {
                pin(auto, at: nov6, context)
                show(AssistantUndoPlan.make(auto, ctx: ctx), said: L("把视频会员那张撤了", "Undo the Streaming receipt", lang),
                     previewID: "p_98", at: (15, 12), lang: lang)
            }
        }
    }

    /// 171 第一张卡撤的那条回执：房租一次改了金额（£1,200 → £1,250）和备注（「房东」→「涨价了」），11.22 10:00，我做的。
    /// 夹具里房租的备注是「房东 · 自动缴」，先写成稿图的「房东」再改。⛔ 只在夹具库 / 单测的内存库里调（会改那条账单）。
    @MainActor static func rentEdit(_ context: ModelContext, lang: String) -> ChangeRecord? {
        guard let rent = BillsEngine.bill(id: MockupFixture.IDs.billRent, context: context) else { return nil }
        let at = MockupFixture.date(2026, 11, 22, 10, 0)
        rent.note = L("房东", "landlord", lang)
        guard let edit = try? BillsEngine.update(rent, amount: 1250, note: L("涨价了", "price went up", lang), context: context, now: at)
        else { return nil }
        pin(edit, at: at, context)
        return edit
    }

    // MARK: 185 撤自动进的固定进账

    @MainActor static func prepare185(_ router: AppRouter, _ context: ModelContext) {
        showUndoIncome(router, context)
    }

    // MARK: r6d 自检屏（185 的两种变体：自动存进两个目标 / 目标删了）

    /// 应急也开自动存 £100（夹具里只有日本机票开着自动存 £300）：这一笔工资存进两个目标，「自动存的」一个目标一行。
    @MainActor static func prepareTwoGoals(_ router: AppRouter, _ context: ModelContext) {
        showUndoIncome(router, context, beforeAutoLog: { context in
            guard let emergency = VaultEngine.goal(id: MockupFixture.IDs.goalEmergency, context: context) else { return }
            emergency.autoSaveAmount = 100
            try? context.save()
        })
    }

    /// 工资自动进之后把日本机票目标删了（存的钱还在金库里；删法同 `R5BUndoIncomeTests` 里目标删了那条）：那一行带「目标已经删了」。
    @MainActor static func prepareGoalDeleted(_ router: AppRouter, _ context: ModelContext) {
        showUndoIncome(router, context, afterAutoLog: { context in
            guard let japan = VaultEngine.goal(id: MockupFixture.IDs.goalJapan, context: context) else { return }
            context.delete(japan)
            try? context.save()
        })
    }

    /// 185 与两张 r6d 自检屏共用的开头：只在夹具里写、15:20「把这个月的工资撤了」、卡由 `AssistantUndoPlan.make` 拼。
    /// `beforeAutoLog` 在真跑 11.20 的维护之前（改自动存的设置），`afterAutoLog` 在它之后、拼卡之前（删目标）。185 自己两个都不传，行为同改前。
    @MainActor private static func showUndoIncome(_ router: AppRouter, _ context: ModelContext,
                                                  beforeAutoLog: (ModelContext) -> Void = { _ in },
                                                  afterAutoLog: (ModelContext) -> Void = { _ in }) {
        guard V7LaunchOptions.isMockupFixture else { return }
        KeeperHomeChrome.hidesSubtitle = true                     // 稿图 185 是 `chat(…, { sub: '' })`（同 171）
        let lang = MockupFixture.defaultLang
        let ctx = AssistantToolContext(modelContext: context, now: MockupFixture.now, lang: lang, services: AssistantServices())
        if router.channel != .keeper { router.go(.keeper) }
        beforeAutoLog(context)
        guard let auto = autoLoggedSalary(context) else { return }
        afterAutoLog(context)
        show(AssistantUndoPlan.make(auto, ctx: ctx), said: L("把这个月的工资撤了", "Undo this month's salary", lang),
             previewID: "p_99", at: (15, 20), lang: lang)
    }

    /// 185 撤的那条回执：工资那条固定进账 11.20 自动进的那一笔（连同发工资后自动存进日本机票的 £300，同一条回执，actor 自动）。
    /// 夹具里 11.20 那笔工资和那 £300 是手摆的（那条回执里只有两个「删掉这张」，没有固定进账的模板，`HistoryEngine.autoPostedPeriod` 认不出）：
    /// 这里删掉那两张和那条手摆的回执，把工资的下一张拨回 11.20、上一张拨回 10.20，真跑一趟 11.20 09:00 的维护（`BillsEngine.runDue`）让它自动进，
    /// 回执时刻钉到 11.20 08:00。跑完的样子同夹具原样：本月进账 £3,404.20（11.03 利息 £4.20 + 11.10 妈妈 £200 + 工资 £3,200）、日本机票存着 £800。
    /// ⛔ 只在夹具库 / 单测的内存库里调（会删行、跑维护）。
    @MainActor static func autoLoggedSalary(_ context: ModelContext) -> ChangeRecord? {
        guard let salary = BillsEngine.bill(id: MockupFixture.IDs.incomeSalaryTemplate, context: context) else { return nil }
        let nov20 = MockupFixture.date(2026, 11, 20, 8, 0)
        let handMade = ((try? context.fetch(FetchDescriptor<Transaction>())) ?? []).filter {
            $0.id == MockupFixture.IDs.incomeSalaryNov
                || ($0.source == ReceiptSource.autoSave && StreetClock.calendar.isDate($0.date, inSameDayAs: nov20))
        }
        for tx in handMade { context.delete(tx) }
        for record in HistoryEngine.recent(limit: 0, context: context)
        where record.entityIDs.contains(MockupFixture.IDs.incomeSalaryNov) {
            context.delete(record)
        }
        salary.nextDueDate = nov20
        salary.lastPostedAt = MockupFixture.date(2026, 10, 20, 8, 0)
        try? context.save()
        guard let auto = (try? BillsEngine.runDue(context: context, now: MockupFixture.date(2026, 11, 20, 9, 0)))?
            .first(where: { $0.entityIDs.contains(salary.id) }) else { return nil }
        pin(auto, at: nov20, context)
        return auto
    }

    /// 回执钉到稿图那一刻（夹具库里才改；「那条回执」那一行按它印日子）。
    @MainActor private static func pin(_ record: ChangeRecord, at date: Date, _ context: ModelContext) {
        record.at = date
        try? context.save()
    }

    /// 一轮：你说的那句，下面一张撤销的确认小票（字段同 `ProposeUndoTool` 摆的那张）。
    @MainActor private static func show(_ plan: AssistantUndoPlan, said: String, previewID: String, at time: (Int, Int), lang: String) {
        let turn = KeeperChat.shared.begin(said: said, at: MockupFixture.date(2026, 11, 24, time.0, time.1), scrollsIntoView: false)
        turn.add(.confirm(KeeperConfirmCardModel(previewID: previewID, number: AssistantPreviewStore.number(previewID),
                                                 title: AssistantWriteToolsReceiptCopy.undoTitle(plan.recordTitle, lang),
                                                 said: plan.said, lines: plan.lines, tone: .normal,
                                                 okTitle: KeeperChatCopy.okUndo(lang), okIcon: "undo")))
    }
}
