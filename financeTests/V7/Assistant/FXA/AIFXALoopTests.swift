//
//  AIFXALoopTests.swift
//  financeTests · v7 AI 接口批 · 修复 FX-A：工具循环与上下文头
//
//  对应 docs/v7/ai/FXA-NOTES.md：R3-07（「再试一次」续上尾巴、换段带上还摆着的卡）、R1-1（撤回之后整段作废）、
//  R3-03（另说一句时那条 `ask_choice` 结果补 `answered: false`）、R2 · L4（一步合计上限是硬的）、
//  R3-09 / R2 · M6 / R2 · L6（上下文头不带时区名、本期按营业日、`last_receipt` 唯一短 id）。
//  ⚠️ N1（RULINGS F1-6 / F2-10）改了前两条：上下文头带时区名 `tz`、没有 `business_day`；本期按此刻的日历时间（FX-E 起就是）。
//  夹具用 F4 的 `AIF4World`（脚本化假传输 + 假工具）；⛔ 不连网、不出现任何 key、不跑真模型。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIFXALoopTests {

    // MARK: R3-07 · 「再试一次」续上尾巴，不把这句话再说一遍

    /// 第一轮模型提了一笔、卡办成了（applied），第二轮请求连不上 ⇒ 「再试一次」只把那条 `tool_result` 发回去续上：
    /// 请求的最后一条 user 消息里只有结果块，没有这句话（模型不会把它当成第二个请求再提一次）；工具也不再调一次。
    @Test func resumeSendsOnlyTheResultAndNotTheSentenceAgain() async throws {
        let applied = AssistantPreviewOutcome(.applied, fields: ["receipt": ["amount": 32, "cur": "GBP"]]).json(previewID: "p_81")
        let world = try AIF4World([
            ScriptedAssistantTransport.toolUse([(id: "w", name: "propose_receipt", input: ["amount": 32, "merchant": "Maple"])]),
            .fail(.offline),
            ScriptedAssistantTransport.text("记好了。"),
        ], tools: { log in [AIF4FakeTool(name: .proposeReceipt, log: log, reply: { _ in .ok(applied) })] })
        #expect(await world.run("帮我记枫叶咖啡 32") == .offline(.offline))
        #expect(world.loop.canResume("帮我记枫叶咖啡 32"))
        #expect(world.loop.canResume("别的话") == false)
        let resumed = await world.loop.resume("帮我记枫叶咖啡 32", ctx: world.ctx("帮我记枫叶咖啡 32"))
        #expect(resumed == .said("记好了。"))
        let messages = world.requests[2].messages
        #expect(messages.count == 3)                                     // 开场 · 带 tool_use 的回复 · 续上的结果
        #expect(AIF4Read.types(messages[2]) == ["tool_result"])
        #expect(AIF4Read.texts(messages[2]).contains("帮我记枫叶咖啡 32") == false, "这句话又接在已经办成的结果后面说了一遍")
        let sentenceCount = messages.flatMap(AIF4Read.texts).filter { $0 == "帮我记枫叶咖啡 32" }.count
        #expect(sentenceCount == 1)
        #expect(world.log.calls.count == 1)
        // 续上之后就不能再续了
        #expect(world.loop.canResume("帮我记枫叶咖啡 32") == false)
    }

    /// 开场那一发就没人回（模型没看到过这句话）：不能「续上」，「再试一次」照旧把这句话再发（F4 原有的那条路）。
    @Test func aSentenceTheModelNeverSawCannotBeResumed() async throws {
        let world = try AIF4World([.fail(.offline), ScriptedAssistantTransport.text("好。")])
        #expect(await world.run("这个月怎么样") == .offline(.offline))
        #expect(world.loop.canResume("这个月怎么样") == false)
        let resumed = await world.loop.resume("这个月怎么样", ctx: world.ctx("这个月怎么样"))
        #expect(resumed == nil)
        #expect(world.requests.count == 1)
    }

    // MARK: R3-07 · 换段时还摆着的卡要带过去

    /// 工具回了 `awaiting_user`（卡摆着），随后转发服务说太长 ⇒ 新开一段重发：开场里有一行 `preview_pending`（带模型当时写的入参），
    /// 模型才不会照原话再提一张一样的卡。
    @Test func aPendingCardCrossesASegmentSwitchAsAnEvent() async throws {
        let waiting = AssistantPreviewOutcome(.awaitingUser).json(previewID: "p_88")
        let world = try AIF4World([
            ScriptedAssistantTransport.toolUse([(id: "w", name: "propose_receipt", input: ["amount": 4.6, "merchant": "Pret"])]),
            .fail(.contextTooLarge),
            ScriptedAssistantTransport.text("摆好了，你看一眼再按。"),
        ], tools: { log in [AIF4FakeTool(name: .proposeReceipt, log: log, reply: { _ in .ok(waiting) })] })
        #expect(await world.run("早上那杯拿铁 4.6") == .said("摆好了，你看一眼再按。"))
        let retry = world.requests[2].messages
        #expect(retry.count == 1)
        let events = AIF4Read.events(retry[0])
        let pending = events.first { $0["event"]?.stringValue == "preview_pending" }
        #expect(pending?["preview_id"]?.stringValue == "p_88")
        #expect(pending?["tool"]?.stringValue == "propose_receipt")
        #expect(pending?["input"]?["merchant"]?.stringValue == "Pret")
        #expect(world.log.calls.count == 1)
    }

    /// 拒答丢掉一段：还摆着的卡到下一句话的开场里出一行 `preview_pending`；已经了结的（预览存储认得、有结果）不出。
    @Test func aRefusalCarriesOnlyTheCardsStillWaiting() async throws {
        let waiting = AssistantPreviewOutcome(.awaitingUser).json(previewID: "p_89")
        let world = try AIF4World([
            ScriptedAssistantTransport.toolUse([(id: "w", name: "propose_budget", input: ["scope": "power", "amount": 900])]),
            AIF4Reply.content([], .refusal),
            ScriptedAssistantTransport.text("好。"),
        ], tools: { log in [AIF4FakeTool(name: .proposeBudget, log: log, reply: { _ in .ok(waiting) })] })
        #expect(await world.run("电力 900") == .refused)
        _ = await world.run("嗯")
        let events = AIF4Read.events(world.requests[2].messages[0])
        #expect(events.contains { $0["event"]?.stringValue == "preview_pending" && $0["preview_id"]?.stringValue == "p_89" })
    }

    // MARK: R1-1 · 撤回之后整段作废、什么都不带

    @Test func aWithdrawalMidTurnStopsBeforeTheNextSendAndCarriesNothing() async throws {
        var allowed = true
        let applied = AssistantPreviewOutcome(.applied, fields: ["receipt": ["amount": 32]]).json(previewID: "p_90")
        let world = try AIF4World([
            ScriptedAssistantTransport.toolUse([(id: "w", name: "propose_receipt", input: ["amount": 32])]),
            ScriptedAssistantTransport.text("不该发出去的那一轮。"),
            ScriptedAssistantTransport.text("新的一段。"),
        ], tools: { log in [AIF4FakeTool(name: .proposeReceipt, log: log, reply: { _ in
            allowed = false                                              // 这时用户在设置里把联网关了
            return .ok(applied)
        })] })
        world.loop.mayContinue = { allowed }
        #expect(await world.run("星巴克 32") == .withdrawn)
        #expect(world.requests.count == 1, "撤回之后又发了请求")
        #expect(world.loop.segment.messages.isEmpty)
        #expect(world.loop.segment.carry.isEmpty)
        #expect(world.loop.segment.undeliveredEvents.isEmpty)
        // 之后又同意了：新的一段从这句开始，撤回之前那一段的东西（历史、结果、事件）一样都不带
        allowed = true
        _ = await world.run("这个月花了多少")
        let next = world.requests[1].messages
        #expect(next.count == 1)
        #expect(AIF4Read.events(next[0]).isEmpty)
        #expect(AIF4Read.toolResults(next[0]).isEmpty)
    }

    // MARK: R3-03 · 另说一句时那条 ask_choice 结果照实补一格

    @Test func anUnansweredChoiceIsMarkedWhenTheUserSaysSomethingElse() async throws {
        let world = try AIF4World([
            ScriptedAssistantTransport.toolUse([(id: "q1", name: "ask_choice", input: ["question": "哪一笔？", "options": ["枫叶咖啡 32", "街角面馆 18"]])]),
            ScriptedAssistantTransport.text("好。"),
        ], tools: { log in [AIF4FakeTool(name: .askChoice, log: log, reply: { _ in .ok(["shown": true]) })] })
        #expect(await world.run("刚才那笔") == .asked)
        #expect(world.loop.answersPendingChoice("枫叶咖啡 32"))
        #expect(world.loop.answersPendingChoice("街角面馆") == false)
        _ = await world.run("算了，这个月花了多少")
        let result = try #require(AIF4Read.toolResults(world.requests[1].messages[2]).first)
        let content = try AssistantJSON.parse(result["content"]?.stringValue ?? "")
        #expect(content["answered"]?.boolValue == false)
        #expect(content["shown"]?.boolValue == true)
        #expect(world.loop.answersPendingChoice("枫叶咖啡 32") == false)
    }

    // MARK: R2 · L4 · 一步合计上限是硬的（busy 那几行也算）

    @Test(arguments: ["zh-Hans", "en"])
    func oneStepNeverReturnsMoreThanTheCapIncludingBusyLines(_ lang: String) async throws {
        let blob = String(repeating: "x", count: 1_500)
        let uses = (1...6).map { i in (id: "r\(i)", name: "get_overview", input: AssistantJSON.object([:])) }
        let world = try AIF4World([ScriptedAssistantTransport.toolUse(uses), ScriptedAssistantTransport.text("好。")],
                                  tools: { log in [AIF4FakeTool(name: .getOverview, log: log, reply: { _ in .ok(["blob": .string(blob)]) })] })
        _ = await world.loop.run("全给我", ctx: world.ctx("全给我", lang: lang))
        let results = AIF4Read.toolResults(world.requests[1].messages[2])
        #expect(results.count == 6)
        let total = results.reduce(0) { $0 + ($1["content"]?.stringValue?.count ?? 0) }
        #expect(total <= AssistantLimits.maxToolResultCharsPerRound, "一步合计 \(total) 字符，超过上限")
        let busy = results.filter { (try? AssistantJSON.parse($0["content"]?.stringValue ?? ""))?["error"]?.stringValue == "busy" }
        #expect(busy.count >= 4)
    }

    // MARK: 上下文头（R3-09 / R2 · M6 / R2 · L6）

    private func seeded() throws -> ModelContext {
        MockupFixture.apply(settings: ())
        let container = try SharedModelContainer.makeInMemoryContainer()
        let context = ModelContext(container)
        try MockupFixture.seed(into: context, lang: "zh-Hans")
        return context
    }

    private func headerCtx(_ context: ModelContext, now: Date) -> AssistantToolContext {
        let services = AssistantServices(presenter: AssistantPresenter(), previews: AssistantPreviewStore(), handles: AssistantHandleStore(),
                                         help: AssistantHelpIndex(sections: []), eval: AssistantEvalState())
        return AssistantToolContext(modelContext: context, now: now, lang: "zh-Hans", services: services)
    }

    /// N1 改写（原名 `headerCarriesNoTimeZoneName`，原来断言 `tz` == nil、头里找不到本机时区名、`business_day` == 11-24）：
    /// F2-10 带时区名（App 算日子用的那个时区）；F1-6 不带 `business_day`。
    @Test func headerCarriesTheTimeZoneNameAndNoBusinessDay() throws {
        let context = try seeded()
        let header = AssistantContextHeader.make(ctx: headerCtx(context, now: MockupFixture.now), lastReceiptID: nil)
        #expect(header["tz"]?.stringValue == StreetClock.calendar.timeZone.identifier)
        #expect(header["now"]?.stringValue == "2026-11-24T09:41")
        #expect(header["business_day"] == nil)
    }

    /// 「本期」按此刻的日历时间（总控改判 (a)，FX-E 改写；原名 `headerPeriodFollowsTheBusinessDayOnBillingDay`，原来断言结账日 04:00 前
    /// 还算上一期）：结账日当天凌晨 `period` 已经是新的一期 —— 与首页、`get_overview` 同一个时刻。
    /// N1 删掉了这里的三条 `business_day` 断言（原来 11-30 / 11-19 / 11-20；F1-6 头里没有这一格了）。
    @Test func headerPeriodFollowsTheCalendarMomentOnBillingDay() throws {
        let context = try seeded()
        defer { StreetSettings.billingDay = 1 }
        // 结账日 1 号：12.01 02:00 —— 本期 12 月那一期。
        StreetSettings.billingDay = 1
        let first = AssistantContextHeader.make(ctx: headerCtx(context, now: MockupFixture.date(2026, 12, 1, 2, 0)), lastReceiptID: nil)
        #expect(first["now"]?.stringValue == "2026-12-01T02:00")
        let december: AssistantJSON = ["2026-12-01", "2026-12-31"]
        #expect(first["period"] == december)
        // 结账日 20 号：11.20 02:30 与 09:00 都在 11.20 起的那一期。
        StreetSettings.billingDay = 20
        let early = AssistantContextHeader.make(ctx: headerCtx(context, now: MockupFixture.date(2026, 11, 20, 2, 30)), lastReceiptID: nil)
        let current: AssistantJSON = ["2026-11-20", "2026-12-19"]
        #expect(early["period"] == current)
        let later = AssistantContextHeader.make(ctx: headerCtx(context, now: MockupFixture.date(2026, 11, 20, 9, 0)), lastReceiptID: nil)
        #expect(later["period"] == current)
    }

    /// `last_receipt` 是整本账里唯一的短 id：稿图夹具的固定 UUID 前缀都一样，8 位会撞，要加长（与 `find_receipts` 回的同一份）。
    @Test func headerLastReceiptIsUniqueInTheWholeLedger() throws {
        let context = try seeded()
        let ids = ((try? context.fetch(FetchDescriptor<Transaction>())) ?? []).map(\.id)
        let receipt = try #require(ids.first)
        let header = AssistantContextHeader.make(ctx: headerCtx(context, now: MockupFixture.now), lastReceiptID: receipt)
        let short = try #require(header["last_receipt"]?.stringValue)
        #expect(short == AssistantShortID.unique([receipt], context: context)[receipt])
        let clashes = ids.filter { $0 != receipt && $0.uuidString.replacingOccurrences(of: "-", with: "").lowercased().hasPrefix(short) }
        #expect(clashes.isEmpty, "短 id \(short) 在整本账里不唯一")
    }
}
