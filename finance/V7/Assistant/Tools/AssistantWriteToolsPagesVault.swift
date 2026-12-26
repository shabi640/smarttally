//
//  AssistantWriteToolsPagesVault.swift
//  finance · v7 AI 接口批 · propose_vault：金库的存、取、新目标、改目标、删目标（单元 C3；规格 §5.4 `propose_vault`）
//
//  | 动作 | 摆在哪 | 写入（用户按了才写） |
//  |---|---|---|
//  | save / withdraw | 44 存 / 取弹层，目标选好、金额填好 | 弹层上「就存 £200」/「就取 £200」→ `VaultEngine.save / withdraw` |
//  | add_goal | 46 新目标，名字 / 金额 / 截止 / 自动存 / 币种填好 | 弹层上「开始存」→ `VaultEngine.addGoal` |
//  | edit_goal / delete_goal | 聊天里的确认小票（v7 没有改 / 删目标的界面，规格「App 显示什么」） | 按「好」→ `VaultEngine.editGoal / deleteGoal`（actor `.keeper`） |
//  不许做的：取钱不能超过该目标已存；目标的币种不能改；存取不算花销也不算进账（引擎本来就这样记，这里不另说）。
//  删目标：目标那一行删掉，存着的钱一张不动、照样算在金库里（`VaultEngine.deleteGoal` 的口径，卡上照实印）。
//

import Foundation
import SwiftData

@MainActor
struct ProposeVaultTool: AssistantTool {
    let name = AssistantToolName.proposeVault
    static let actions = ["save", "withdraw", "add_goal", "edit_goal", "delete_goal"]

    func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult {
        let lang = ctx.lang
        do {
            let action = try AssistantPagesInput.action(input, allowed: Self.actions, lang: lang)
            let dry = try AssistantPagesInput.dryRun(input, lang: lang)
            switch action {
            case "save", "withdraw":
                return try AssistantVaultPlans.move(input, withdraw: action == "withdraw", dry: dry, ctx: ctx)
            case "add_goal":
                return try AssistantVaultPlans.addGoal(input, dry: dry, ctx: ctx)
            default:
                let goal = try AssistantVaultPlans.goal(input, ctx: ctx, required: true)
                let plan = action == "edit_goal" ? try AssistantVaultPlans.editGoal(goal, input, ctx: ctx)
                                                 : AssistantVaultPlans.deleteGoal(goal, ctx: ctx)
                if dry { return AssistantPagesInput.dryRunResult(plan.lines) }
                return await plan.run(ctx)
            }
        } catch let error as AssistantToolError {
            return .failed(error)
        } catch {
            return .failed(AssistantToolError(.invalid, AssistantPreviewCopy.notWritten(lang)))
        }
    }
}

@MainActor
enum AssistantVaultPlans {
    typealias C = AssistantWriteToolsPagesCopy

    /// `goal`（名字或 id）→ 在用的那个目标。没给：只有一个目标就是它；`required` 或有好几个 → `invalid`（附候选）。
    static func goal(_ input: AssistantJSON, ctx: AssistantToolContext, required: Bool) throws -> VaultGoal {
        let lang = ctx.lang
        let goals = VaultEngine.goals(context: ctx.modelContext)
        guard let text = try AssistantReceiptInput.string(input, "goal", lang: lang).flatMap({ $0.isEmpty ? nil : $0 }) else {
            if !required, goals.count == 1 { return goals[0] }
            guard !goals.isEmpty else { throw AssistantToolError(.notFound, C.noGoals(lang)) }
            throw AssistantToolError(.invalid, C.whichGoal(lang),
                                     candidates: goals.prefix(AssistantLimits.maxCandidates).map { ["id": .string(AssistantShortID.short($0.id)), "name": .string($0.name)] })
        }
        switch AssistantPageTargets.goal(text, ctx: ctx) {
        case .failure(let error): throw error
        case .success(let item):
            guard let goal = VaultEngine.goal(id: item.id, context: ctx.modelContext) else {
                throw AssistantToolError(.notFound, AssistantPresentCopy.notFound(text, lang))
            }
            return goal
        }
    }

    /// 返回给模型的目标：`{id, name, target, saved, left}`。
    static func json(_ goal: VaultGoal, context: ModelContext) -> AssistantJSON {
        let p = VaultEngine.progress(goal, context: context)
        let c = goal.currencyCode
        return ["id": .string(AssistantShortID.short(goal.id)), "name": .string(goal.name),
                "target": .number(MoneyRounding.round(goal.target, to: c)), "saved": .number(MoneyRounding.round(p.have, to: c)),
                "left": .number(MoneyRounding.round(p.left, to: c))]
    }

    static func minor(_ value: Double, _ code: String) -> Double { MoneyRounding.toMinorUnits(value, code: code).rounded() }

    // MARK: save / withdraw

    static func move(_ input: AssistantJSON, withdraw: Bool, dry: Bool, ctx: AssistantToolContext) throws -> AssistantToolResult {
        let lang = ctx.lang
        let goal = try goal(input, ctx: ctx, required: false)
        let c = goal.currencyCode
        let amount = try AssistantPagesInput.amount(input, currency: c, lang: lang)
        let p = VaultEngine.progress(goal, context: ctx.modelContext)
        if withdraw, let amount, minor(amount, c) > minor(p.have, c) {
            throw AssistantReceiptInput.invalid(C.withdrawTooMuch(STMoney.compact(p.have, c), lang))
        }
        var lines: [KeeperCardLine] = []
        if let amount {
            let after = withdraw ? BankKit.fromMinor(minor(p.have, c) - minor(amount, c), c) : BankKit.sum([p.have, amount], c)
            lines.append(KeeperCardLine(withdraw ? C.takeOutLabel(lang) : C.saveIntoLabel(lang),
                                        "\(goal.name) \(STMoney.whole(p.have, c)) → \(STMoney.whole(after, c)) / \(STMoney.whole(goal.target, c))"))
        }
        lines.append(KeeperCardLine(C.notSpendLabel(lang), C.notSpendValue(lang)))
        if dry { return AssistantPagesInput.dryRunResult(lines) }
        let goalID = goal.id
        let kind: ChangeKind = withdraw ? .vaultWithdraw : .vaultSave
        let money = amount.map { STMoney.compact($0, c) }
        let tap = withdraw ? (money.map { L("就取 \($0)", "Take out \($0)", lang) } ?? L("就取", "Take out", lang))
                           : (money.map { L("就存 \($0)", "Save \($0)", lang) } ?? L("就存", "Save", lang))
        let place = withdraw ? C.placeWithdraw(lang) : C.placeSave(lang)
        let handoff = AssistantPageHandoff(
            tool: .proposeVault, target: ["action": .string(withdraw ? "withdraw" : "save"), "goal": .string(AssistantShortID.short(goalID))],
            changed: .compact([("amount", amount.map(AssistantJSON.number))]),
            destination: .sheet(.vaultSave(goalID: goalID, withdraw: withdraw)),
            title: "\(withdraw ? C.withdrawTitle(goal.name, lang) : C.saveTitle(goal.name, lang))\(money.map { " · \($0)" } ?? "")",
            tap: tap, place: place, prefilled: amount != nil,
            expectation: AssistantPreviewExpectation(kinds: [kind], entityID: goalID),
            matches: { _, _ in true },
            prefill: {
                AssistantPagePrefill.put(.vault(goalID: goalID, withdraw: withdraw))
                AssistantPrefill.vaultAmount = amount
            },
            report: { record, context, lang in
                let after = VaultEngine.goal(id: goalID, context: context)
                let row = record.entityIDs.lazy.compactMap { ReceiptRules.transaction($0, context: context) }.first
                var fields: [String: AssistantJSON] = ["record_id": .string(AssistantRecordRef.short(record.id))]
                var fact: String?
                if let after {
                    fields["goal"] = json(after, context: context)
                    let left = VaultEngine.progress(after, context: context).left
                    if withdraw {
                        fact = C.vaultLeft(STMoney.whole(VaultEngine.have(after, context: context), c), lang)
                    } else if minor(left, c) == 0 {
                        fields["reached"] = true
                        fact = C.goalReached(lang)
                    } else {
                        fact = C.toGo(STMoney.whole(left, c), lang)
                    }
                }
                let edited = amount.flatMap { a in row.map { minor(abs($0.amount), c) != minor(a, c) } } ?? false
                let stub = AssistantPreviewStub(stamp: KeeperChatCopy.stampLogged(lang), title: AssistantPagesInput.title(record, lang: lang),
                                                sub: AssistantPagesInput.pageSub(record, place: place, tap: withdraw ? L("就取", "Take out", lang) : L("就存", "Save", lang),
                                                                                 fact: fact, lang: lang),
                                                receiptID: row?.id)
                return AssistantPreviewOutcome(edited ? .editedApplied : .applied, fields: fields, recordID: record.id, stub: stub)
            })
        return handoff.run(ctx)
    }

    // MARK: add_goal

    static func addGoal(_ input: AssistantJSON, dry: Bool, ctx: AssistantToolContext) throws -> AssistantToolResult {
        let lang = ctx.lang
        let name = try AssistantPagesInput.required(input, "name", max: 20, lang: lang)
        let currency = try AssistantPagesInput.currency(input, lang: lang)
        let c = currency ?? StreetSettings.homeCurrency
        let target = try AssistantPagesInput.amount(input, "target", currency: c, lang: lang)
        let deadline = try deadline(input, ctx: ctx)
        let autoSave = try autoSave(input, currency: c, lang: lang)
        var lines = [KeeperCardLine(C.newGoalLabel(lang), name)]
        if let target { lines.append(KeeperCardLine(C.targetLabel(lang), STMoney.whole(target, c))) }
        if let deadline { lines.append(KeeperCardLine(C.deadlineLabel(lang), STDates.md(deadline))) }
        if let autoSave, autoSave > 0 { lines.append(KeeperCardLine(C.autoSaveLabel(lang), C.perMonth(STMoney.compact(autoSave, c), lang))) }
        if dry { return AssistantPagesInput.dryRunResult(lines) }
        let tap = L("开始存", "Start saving", lang)
        let handoff = AssistantPageHandoff(
            tool: .proposeVault, target: ["action": "add_goal"],
            changed: .compact([("name", .string(name)), ("target", target.map(AssistantJSON.number))]),
            destination: .sheet(.newGoal), title: C.newGoalTitle(name, lang), tap: tap, place: C.placeNewGoal(lang), prefilled: true,
            expectation: AssistantPreviewExpectation(kinds: [.addGoal]),
            matches: { _, _ in true },
            prefill: {
                AssistantPagePrefill.put(.newGoal)
                AssistantPrefill.goal = AssistantPrefill.Goal(name: name, target: target, currency: currency, deadline: deadline,
                                                              autoSave: (autoSave ?? 0) > 0 ? autoSave : nil)
            },
            report: { record, context, lang in
                let goal = record.entityIDs.first.flatMap { VaultEngine.goal(id: $0, context: context) }
                let edited = goal.map { g in g.name != name || target.map { t in minor(t, g.currencyCode) != minor(g.target, g.currencyCode) } ?? false } ?? false
                var fields: [String: AssistantJSON] = ["record_id": .string(AssistantRecordRef.short(record.id))]
                if let goal { fields["goal"] = json(goal, context: context) }
                let stub = AssistantPreviewStub(stamp: KeeperChatCopy.stampLogged(lang), title: AssistantPagesInput.title(record, lang: lang),
                                                sub: AssistantPagesInput.pageSub(record, place: C.placeNewGoal(lang), tap: tap, fact: nil, lang: lang))
                return AssistantPreviewOutcome(edited ? .editedApplied : .applied, fields: fields, recordID: record.id, stub: stub)
            },
            requiresPageTake: true)   // 新建类：只认交接条被那一页取走之后的回执（FX-B · R1-5）
        return handoff.run(ctx)
    }

    /// 截止日：`YYYY-MM-DD`，不早于今天；那天的最后一刻（同夹具「12.15 23:59」那种口径）。
    static func deadline(_ input: AssistantJSON, ctx: AssistantToolContext) throws -> Date? {
        guard let day = try AssistantPagesInput.day(input, "deadline", lang: ctx.lang) else { return nil }
        guard day >= StreetClock.startOfDay(ctx.now) else { throw AssistantReceiptInput.invalid(C.deadlinePast(ctx.lang)) }
        return KeeperFacts.endOfToday(day).addingTimeInterval(-60)
    }

    /// 发工资后自动存：≥ 0（0 = 不自动存），按目标的币种取整（W3 · 清单 D2；取整成 0 就是不自动存）。
    static func autoSave(_ input: AssistantJSON, currency: String, lang: String) throws -> Double? {
        guard let value = input["auto_save"] else { return nil }
        guard let n = value.doubleValue, n.isFinite, n >= 0, n < 1e12 else { throw AssistantReceiptInput.invalid(C.badAutoSave(lang)) }
        return MoneyRounding.round(n, to: currency)
    }

    // MARK: edit_goal / delete_goal（聊天里的确认小票）

    struct GoalSnapshot: Equatable {
        let name: String, target: Double, deadline: Date?, autoSave: Double?
        init(_ g: VaultGoal) { name = g.name; target = g.target; deadline = g.deadline; autoSave = g.autoSaveAmount }
    }

    static func current(_ id: UUID, _ snap: GoalSnapshot, context: ModelContext, lang: String) throws -> VaultGoal {
        guard let goal = VaultEngine.goal(id: id, context: context), GoalSnapshot(goal) == snap else {
            throw AssistantPreviewFailure(C.goalChanged(lang), changedAfterPreview: true)
        }
        return goal
    }

    struct GoalPlan {
        let lines: [KeeperCardLine]
        let confirm: AssistantChatConfirm
        func run(_ ctx: AssistantToolContext) async -> AssistantToolResult { await confirm.run(ctx) }
    }

    static func editGoal(_ goal: VaultGoal, _ input: AssistantJSON, ctx: AssistantToolContext) throws -> GoalPlan {
        let lang = ctx.lang
        if input["currency"] != nil { throw AssistantReceiptInput.invalid(C.goalCurrencyFixed(lang)) }
        let c = goal.currencyCode
        let name = try AssistantReceiptInput.string(input, "name", max: 20, lang: lang).flatMap { $0.isEmpty ? nil : $0 }
        let target = try AssistantPagesInput.amount(input, "target", currency: c, lang: lang)
        let deadline = try deadline(input, ctx: ctx)
        let autoSave = try autoSave(input, currency: c, lang: lang)
        var lines: [KeeperCardLine] = []
        if let name, name != goal.name { lines.append(KeeperCardLine(C.nameLabel(lang), "\(goal.name) → \(name)", emphasis: name)) }
        if let target, minor(target, c) != minor(goal.target, c) {
            let to = STMoney.whole(target, c)
            lines.append(KeeperCardLine(C.targetLabel(lang), "\(STMoney.whole(goal.target, c)) → \(to)", emphasis: to))
        }
        if let deadline, goal.deadline.map({ StreetClock.dayKey($0) != StreetClock.dayKey(deadline) }) ?? true {
            lines.append(KeeperCardLine(C.deadlineLabel(lang), "\(goal.deadline.map { STDates.md($0) } ?? C.none(lang)) → \(STDates.md(deadline))"))
        }
        if let autoSave, minor(autoSave, c) != minor(goal.autoSaveAmount ?? 0, c) {
            lines.append(KeeperCardLine(C.autoSaveLabel(lang), "\(goal.autoSaveAmount.map { STMoney.compact($0, c) } ?? C.none(lang)) → \(autoSave > 0 ? STMoney.compact(autoSave, c) : C.none(lang))"))
        }
        guard !lines.isEmpty else { throw AssistantReceiptInput.invalid(name == nil && target == nil && deadline == nil && autoSave == nil ? C.nothingToEdit(lang) : C.alreadySo(lang)) }
        let snap = GoalSnapshot(goal)
        let goalID = goal.id
        let context = ctx.modelContext
        let confirm = AssistantChatConfirm(
            tool: .proposeVault, target: ["action": "edit_goal", "goal": .string(AssistantShortID.short(goalID))],
            changed: .compact([("name", name.map(AssistantJSON.string)), ("target", target.map(AssistantJSON.number)),
                               ("auto_save", autoSave.map(AssistantJSON.number))]),
            title: C.editGoalTitle(goal.name, lang), lines: lines, warn: nil, tone: .normal, okTitle: KeeperChatCopy.ok(lang), okIcon: "check",
            apply: { now in
                let goal = try current(goalID, snap, context: context, lang: lang)
                let record = try VaultEngine.editGoal(goal, name: name ?? goal.name, target: target ?? goal.target,
                                                      deadline: deadline ?? goal.deadline,
                                                      autoSaveAmount: autoSave ?? goal.autoSaveAmount,
                                                      context: context, actor: .keeper, now: now)
                var fields: [String: AssistantJSON] = ["goal": json(goal, context: context), "record_id": .string(AssistantRecordRef.short(record.id))]
                if goal.completedAt != nil { fields["reached"] = true }
                let stub = AssistantPreviewStub(stamp: KeeperChatCopy.stampEdited(lang), title: AssistantPagesInput.title(record, lang: lang),
                                                sub: AssistantPagesInput.keeperSub(now, lang: lang))
                return AssistantPreviewOutcome(.applied, fields: fields, recordID: record.id, stub: stub)
            })
        return GoalPlan(lines: lines, confirm: confirm)
    }

    static func deleteGoal(_ goal: VaultGoal, ctx: AssistantToolContext) -> GoalPlan {
        let lang = ctx.lang
        let c = goal.currencyCode
        let have = VaultEngine.have(goal, context: ctx.modelContext)
        let lines = [KeeperCardLine(C.savedLabel(lang), C.savedStays(STMoney.whole(have, c), lang)),
                     KeeperCardLine(C.regretLabel(lang), C.undoInHistory(lang))]
        let snap = GoalSnapshot(goal)
        let goalID = goal.id
        let goalName = goal.name
        let context = ctx.modelContext
        let confirm = AssistantChatConfirm(
            tool: .proposeVault, target: ["action": "delete_goal", "goal": .string(AssistantShortID.short(goalID))], changed: ["delete": true],
            title: C.deleteGoalTitle(goal.name, lang), lines: lines, warn: nil, tone: .destructive,
            okTitle: KeeperChatCopy.okDelete(lang), okIcon: "x",
            apply: { now in
                let goal = try current(goalID, snap, context: context, lang: lang)
                let record = try VaultEngine.deleteGoal(goal, context: context, actor: .keeper)
                let stub = AssistantPreviewStub(stamp: KeeperChatCopy.stampDeleted(lang), title: AssistantPagesInput.title(record, lang: lang),
                                                sub: AssistantPagesInput.keeperSub(now, lang: lang))
                return AssistantPreviewOutcome(.applied, fields: ["goal": ["id": .string(AssistantShortID.short(goalID)), "name": .string(goalName)],
                                                                  "record_id": .string(AssistantRecordRef.short(record.id))],
                                               recordID: record.id, stub: stub)
            })
        return GoalPlan(lines: lines, confirm: confirm)
    }
}
