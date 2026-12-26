//
//  MockupScreensAIW11.swift
//  finance · v7 AI 接口批第四轮 · W11 的自检屏（`-v7Screen <id>`；⚠️ 默认不注册，实拍时本地临时加进 `MockupScreensAI.screens`）
//
//  W11（RULINGS H3-92、H5-108）放开的钱庄三档套的是 74 / 75 的确认小票、加固定进账 B 套 92 的排法，稿图没有单画（UI-SPEC §3.23「不另画」）；
//  这两屏只为看「新字套进卡里有没有顶出去」（中英 × 夜昼四个组合）。卡都由真的那几个函数拼（`AssistantReceiptEditPlan.make`、
//  `AssistantFixedIncome.addPlan`），和掌柜摆卡同一份。要动的行在夹具库里现记（名字用品类 / 泛称，不用真公司名）。
//  · w11-bank-1：删一笔还款（Sam 那张原来还清 ⇒ 橙线「重新挂回」）+ 删一笔工资（④ A 的橙线）。
//  · w11-bank-2：改一笔存钱（存到了 ⇒ 改小摘「存到了」）+ 只设固定进账（B，照 92）。
//  · w11-bank-4：只放 B 那张确认小票（同上，在 w11-bank-2 里落在一屏之外）。
//  · w11-bank-3：只放删工资那一张（④ A 的橙线在 w11-bank-1 里落在一屏之外，单放一屏好拍全；跟进 · 总控 11-15）。
//  ⛔ 只在夹具模式下写：`V7LaunchOptions.isMockupFixture`。
//

import Foundation
import SwiftData

enum MockupScreensAIW11 {

    static let screens: [MockupScreen] = [
        MockupScreen(id: "w11-bank-1") { router, context in prepare(router, context, second: false) },
        MockupScreen(id: "w11-bank-2") { router, context in prepare(router, context, second: true) },
        MockupScreen(id: "w11-bank-3") { router, context in prepare(router, context, second: false, salaryOnly: true) },
        MockupScreen(id: "w11-bank-4") { router, context in prepare(router, context, second: true, salaryOnly: true) },
    ]

    /// `salaryOnly`：只放第二张卡（w11-bank-3 = 删工资那张，w11-bank-4 = B 那张）。
    @MainActor static func prepare(_ router: AppRouter, _ context: ModelContext, second: Bool, salaryOnly: Bool = false) {
        guard V7LaunchOptions.isMockupFixture else { return }
        let lang = MockupFixture.defaultLang
        let now = MockupFixture.now
        let ctx = AssistantToolContext(modelContext: context, now: now, lang: lang, services: AssistantServices())
        if router.channel != .keeper { router.go(.keeper) }
        if !second {
            let who = L("同事", "Coworker", lang)
            if !salaryOnly {
                _ = try? IOUEngine.addIOU(.owedToMe, who: who, amount: 24, note: L("晚饭", "dinner", lang), context: context,
                                          now: now.addingTimeInterval(-86_400))
                if let iou = rows(context).first(where: { $0.merchant == who && $0.kind == .loanOut }) {
                    _ = try? IOUEngine.settle(iou.id, amount: 24, context: context, now: now.addingTimeInterval(-3_600))
                }
                if let repay = rows(context).first(where: { $0.merchant == who && $0.kind == .loanRepay }) {
                    show(["id": .string(repay.id.uuidString), "delete": true], said: L("同事还的那笔删了", "Delete the coworker's repayment", lang),
                         ctx: ctx, previewID: "p_93", at: (15, 10))
                }
            }
            let company = L("公司", "Work", lang)
            _ = try? IncomeEngine.add(source: .salary, amount: 3_200, from: company, date: now.addingTimeInterval(-1_800),
                                      repeatMonthly: false, currency: StreetSettings.homeCurrency, context: context, now: now)
            if let salary = rows(context).filter({ $0.merchant == company && $0.kind == .income }).max(by: { $0.createdAt < $1.createdAt }) {
                show(["id": .string(salary.id.uuidString), "delete": true], said: L("把那笔工资删了", "Delete that salary", lang),
                     ctx: ctx, previewID: "p_94", at: (15, 12))
            }
        } else {
            let name = L("相机", "Camera", lang)
            if !salaryOnly {
                _ = try? VaultEngine.addGoal(name: name, target: 100, currency: StreetSettings.homeCurrency, context: context, now: now)
                if let goal = VaultEngine.goals(context: context).first(where: { $0.name == name }) {
                    _ = try? VaultEngine.save(goalID: goal.id, amount: 100, context: context, now: now.addingTimeInterval(-600))
                    if let row = VaultEngine.deposits(goalID: goal.id, context: context).last {
                        show(["id": .string(row.id.uuidString), "set": ["amount": 60]], said: L("存相机那笔其实是 60", "The camera deposit was 60", lang),
                             ctx: ctx, previewID: "p_95", at: (15, 10))
                    }
                }
            }
            let input: AssistantJSON = ["action": "add", "income_source": "salary", "name": .string(L("公司", "Work", lang)), "amount": 3200, "day": 28]
            // 夹具里已经有一条每月 20 号的工资固定进账（同一来源同一天会被拦），这里用 28 号。
            let said = L("我每月 28 号发工资 3200", "I get paid 3200 on the 28th every month", lang)
            if let plan = try? AssistantFixedIncome.addPlan(input, source: "salary",
                                                            ctx: AssistantToolContext(modelContext: context, now: now, lang: lang, utterance: said,
                                                                                      services: AssistantServices())) {
                let turn = KeeperChat.shared.begin(said: said, at: MockupFixture.date(2026, 11, 24, 15, 12), scrollsIntoView: false)
                turn.add(.confirm(KeeperConfirmCardModel(previewID: "p_96", number: AssistantPreviewStore.number("p_96"),
                                                         title: plan.confirm.title, said: AssistantWriteToolsReceiptCopy.said(said, lang),
                                                         lines: plan.confirm.lines, warn: plan.confirm.warn, tone: .normal,
                                                         okTitle: KeeperChatCopy.ok(lang), okIcon: plan.confirm.okIcon)))
            }
        }
    }

    @MainActor private static func rows(_ context: ModelContext) -> [Transaction] {
        (try? context.fetch(FetchDescriptor<Transaction>())) ?? []
    }

    /// 一轮：你说的那句 + `propose_receipt_edit` 会摆的那张确认小票（同 `ProposeReceiptEditTool.call` 拼卡的字段）。
    @MainActor private static func show(_ input: AssistantJSON, said: String, ctx base: AssistantToolContext, previewID: String, at time: (Int, Int)) {
        let ctx = AssistantToolContext(modelContext: base.modelContext, now: base.now, lang: base.lang, utterance: said, services: base.services)
        guard let tx = try? AssistantReceiptEditPlan.target(input, ctx: ctx, matcher: ProposeReceiptEditTool.standardMatcher),
              let plan = try? AssistantReceiptEditPlan.make(input, tx: tx, ctx: ctx) else { return }
        let lang = ctx.lang
        let turn = KeeperChat.shared.begin(said: said, at: MockupFixture.date(2026, 11, 24, time.0, time.1), scrollsIntoView: false)
        turn.add(.confirm(KeeperConfirmCardModel(previewID: previewID, number: AssistantPreviewStore.number(previewID), title: plan.title,
                                                 said: AssistantWriteToolsReceiptCopy.said(said, lang), rows: plan.rows, lines: plan.lines,
                                                 warn: plan.warn, tone: plan.delete ? .destructive : .normal,
                                                 okTitle: plan.delete ? KeeperChatCopy.okDelete(lang) : KeeperChatCopy.ok(lang),
                                                 okIcon: plan.delete ? "x" : "check")))
    }
}
