//
//  R6CStepNoteTests.swift
//  financeTests · v7 AI 接口批 · 第六轮 R6C：一句话摆出几张卡时，卡底下那行小字只在最后一张下面印一次（稿图 200 / 201；UI-SPEC §3.18 / §3.25）
//
//  钉的：
//  · 分组（纯，`KeeperChatSteps`）：同一个 `stepID` ≥ 2 张才算一组；句子只在每组最后一张底下、且组里还有任何一张摆着时才有；
//    按了哪一张都不挪位置、全了结才收；一张的 / 前后两步挨着的 / `stepID` 都是 nil 挨着的都不成组（证明不是按「挨着的几张」凑的）；
//    中间夹着别的块（掌柜的话、回执行）不影响分组；
//  · 工具循环里打的记号：一步里两张 `propose_receipt` / 一张草稿加一张 `propose_budget` 共用一个；第二步再摆的、卡了结之后才执行的工具后面再摆的是新的一批；
//    一个工具里一口气摆了两张以上（「认不出」那条路）这几张共用一个新的，和同一步前面单张摆的不同；
//  · 字：`KeeperChatCopy.stepNote` 中英逐字；
//  · 记号不出门：评测出口（`KeeperHeadlessCards.json`）和回给模型的 `tool_result` 里没有任何带 "step" 的键。
//  夹具：F5 的 `F5World`（脚本化假传输 + 规则模型替身）；⛔ 不连网、不出现任何 key、不跑真模型。
//

import Testing
import Foundation
import SwiftData
@testable import finance

// MARK: - 分组（纯）

@Suite(.v7Serial) @MainActor
struct R6CStepGroupTests {

    private func draft(_ step: UUID?, _ id: String, state: KeeperCardState = .pending) -> KeeperDraftCardModel {
        let card = KeeperDraftCardModel(previewID: id, draft: ReceiptDraft(merchant: "午饭", amount: 15, currencyCode: "GBP", date: MockupFixture.now))
        card.stepID = step
        card.state = state
        return card
    }

    private func slip(_ step: UUID?, _ id: String, state: KeeperCardState = .pending) -> KeeperConfirmCardModel {
        let card = KeeperConfirmCardModel(previewID: id, number: AssistantPreviewStore.number(id), title: "咖啡额度 · £120 → £150",
                                          okTitle: "好", okIcon: "check")
        card.stepID = step
        card.state = state
        return card
    }

    private func line() -> KeeperChatBlock { .line(KeeperLineModel(KeeperSay("上面这张还在。"))) }
    private func stub() -> KeeperChatBlock { .stub(KeeperStubModel(stamp: "已 记", title: "午饭 £15.00")) }

    // MARK: 摆着的

    @Test func twoPendingDraftsOfOneStepGetTheNoteAfterTheSecond() {
        let step = UUID()
        let a = draft(step, "p_1"), b = draft(step, "p_2")
        let steps = KeeperChatSteps([.draft(a), .draft(b)])
        #expect(steps.members == [a.id, b.id], "两张都是成员：各自那行小字不印")
        #expect(steps.noteAfter == [b.id], "句子只在最后一张底下")
    }

    @Test func aDraftAndASlipOfOneStepGroupToo() {
        let step = UUID()
        let a = draft(step, "p_1"), s = slip(step, "p_2")
        let steps = KeeperChatSteps([.draft(a), .confirm(s)])
        #expect(steps.members == [a.id, s.id])
        #expect(steps.noteAfter == [s.id])
        let reversed = KeeperChatSteps([.confirm(s), .draft(a)])
        #expect(reversed.noteAfter == [a.id], "谁在最后句子就在谁底下（草稿卡、确认小票不分）")
    }

    @Test func threeCardsPutTheNoteAfterTheThird() {
        let step = UUID()
        let a = draft(step, "p_1"), b = draft(step, "p_2"), c = slip(step, "p_3")
        let steps = KeeperChatSteps([.draft(a), .draft(b), .confirm(c)])
        #expect(steps.members == [a.id, b.id, c.id])
        #expect(steps.noteAfter == [c.id])
    }

    // MARK: 按了之后：位置不动、全了结才收

    @Test func pressingTheFirstCardKeepsTheNoteAfterTheLast() {
        let step = UUID()
        let a = draft(step, "p_1"), b = draft(step, "p_2")
        a.state = .applied
        let steps = KeeperChatSteps([.draft(a), .draft(b)])
        #expect(steps.noteAfter == [b.id], "按了第一张、第二张还摆着：句子照样在第二张下面，不换回原来那句")
        #expect(steps.members == [a.id, b.id])
    }

    @Test func pressingTheLastCardKeepsTheNoteAfterItWhileAnotherIsPending() {
        let step = UUID()
        let a = draft(step, "p_1"), b = draft(step, "p_2")
        b.state = .applied
        let steps = KeeperChatSteps([.draft(a), .draft(b)])
        #expect(steps.noteAfter == [b.id], "最后一张已经收成回执那一行了，前一张还摆着：句子还在最后一张的位置")
    }

    @Test func theNoteGoesAwayOnlyWhenEveryCardIsSettled() {
        let step = UUID()
        for state in [KeeperCardState.applied, .declined, .expired, .failed] {
            let a = draft(step, "p_1", state: state), b = slip(step, "p_2", state: state)
            let steps = KeeperChatSteps([.draft(a), .confirm(b)])
            #expect(steps.noteAfter.isEmpty, "两张都了结（按了 / 算了 / 过期 / 没办成）：句子收起来")
        }
        let a = draft(step, "p_1", state: .applied), b = draft(step, "p_2", state: .declined), c = draft(step, "p_3")
        #expect(KeeperChatSteps([.draft(a), .draft(b), .draft(c)]).noteAfter == [c.id], "三张里只剩一张摆着：句子还在")
        c.state = .expired
        #expect(KeeperChatSteps([.draft(a), .draft(b), .draft(c)]).noteAfter.isEmpty, "最后一张也了结：收")
    }

    // MARK: 不成组

    @Test func aSingleCardOfAStepIsNotAGroup() {
        let a = draft(UUID(), "p_1")
        let steps = KeeperChatSteps([.draft(a)])
        #expect(steps.members.isEmpty, "只摆一张的照旧：自己那行小字照印")
        #expect(steps.noteAfter.isEmpty)
        let b = draft(UUID(), "p_2")
        let withNil = KeeperChatSteps([.draft(a), .draft(b), .draft(draft(nil, "p_3"))])
        #expect(withNil.members.isEmpty, "各是各的步、或没有记号：都不成组")
    }

    @Test func oneCardWithAStepIDBesideACardWithoutOneIsNotAGroup() {
        let a = draft(UUID(), "p_1"), b = draft(nil, "p_2")
        let steps = KeeperChatSteps([.draft(a), .draft(b)])
        #expect(steps.members.isEmpty)
        #expect(steps.noteAfter.isEmpty)
    }

    @Test func aSettledCardOfAnEarlierStepNextToANewOneIsNotAGroup() {
        let old = draft(UUID(), "p_1", state: .applied), new = draft(UUID(), "p_2")
        let steps = KeeperChatSteps([.draft(old), .draft(new)])
        #expect(steps.members.isEmpty, "前一步了结的卡和下一步新摆的卡挨着：不是一组")
        #expect(steps.noteAfter.isEmpty)
    }

    @Test func adjacentCardsWithoutAStepIDAreNotGroupedByNeighbourhood() {
        let a = draft(nil, "p_1"), b = draft(nil, "p_2"), c = slip(nil, "p_3")
        let steps = KeeperChatSteps([.draft(a), .draft(b), .confirm(c)])
        #expect(steps.members.isEmpty, "分组靠明确的记号，不靠挨着")
        #expect(steps.noteAfter.isEmpty)
    }

    // MARK: 夹着别的块 / 两组

    @Test func otherBlocksInBetweenDoNotBreakAStep() {
        let step = UUID()
        let a = draft(step, "p_1"), b = slip(step, "p_2")
        let steps = KeeperChatSteps([.draft(a), stub(), line(), .confirm(b), line()])
        #expect(steps.members == [a.id, b.id])
        #expect(steps.noteAfter == [b.id], "句子在组里最后一张卡底下，不在最后一块底下")
    }

    @Test func twoStepsInOneTurnAreGroupedSeparately() {
        let s1 = UUID(), s2 = UUID()
        let a = draft(s1, "p_1", state: .applied), b = draft(s1, "p_2", state: .declined)
        let c = draft(s2, "p_3"), d = slip(s2, "p_4")
        let steps = KeeperChatSteps([.draft(a), .draft(b), .draft(c), .confirm(d)])
        #expect(steps.members == [a.id, b.id, c.id, d.id])
        #expect(steps.noteAfter == [d.id], "前一步全了结：那一步的句子收了；新一步还摆着：它自己的句子在它的最后一张底下")
    }

    // MARK: 字

    @Test func theNoteWordsAreVerbatim() {
        #expect(KeeperChatCopy.stepNote("zh-Hans") == "几张卡各按各的：按了哪张才写哪张，没按的不写。")
        #expect(KeeperChatCopy.stepNote("en") == "Each card is on its own: only the one you press is written.")
    }
}

// MARK: - 工具循环里打记号

@Suite(.v7Serial) @MainActor
struct R6CToolLoopStepTests {

    private static func receipt(_ id: String, amount: Double, merchant: String? = nil, shop: String) -> (id: String, name: String, input: AssistantJSON) {
        var input: [String: AssistantJSON] = ["amount": .number(amount), "shop": .string(shop)]
        if let merchant { input["merchant"] = .string(merchant) }
        return (id: id, name: "propose_receipt", input: .object(input))
    }

    private static func budget(_ id: String, amount: Double) -> (id: String, name: String, input: AssistantJSON) {
        (id: id, name: "propose_budget", input: ["scope": "shop_limit", "shop": "咖啡", "amount": .number(amount)])
    }

    private func world(_ steps: [ScriptedAssistantTransport.Step], registry: AssistantToolRegistry? = nil) throws -> F5World {
        let w = try F5World(consent: .granted, steps: steps, cloud: F5SpyModel(route: .outOfScope), registry: registry)
        w.conversation.entitledReader = { true }
        return w
    }

    private func drafts(_ turn: KeeperChatTurn) -> [KeeperDraftCardModel] {
        turn.blocks.compactMap { if case .draft(let card) = $0 { return card } else { return nil } }
    }

    /// 一个 JSON 里所有的键（递归）。
    private func keys(_ json: AssistantJSON) -> [String] {
        var out: [String] = []
        for (key, value) in json.objectValue ?? [:] { out.append(key); out += keys(value) }
        for value in json.arrayValue ?? [] { out += keys(value) }
        return out
    }

    // MARK: 同一步

    /// 一步两张 `propose_receipt`：两张卡的 `stepID` 一样、不为 nil。
    @Test func twoReceiptsOfOneStepShareAStepID() async throws {
        let w = try world([
            ScriptedAssistantTransport.toolUse([Self.receipt("d1", amount: 15, shop: "吃饭"), Self.receipt("d2", amount: 3.5, shop: "咖啡")]),
            ScriptedAssistantTransport.text("两张都摆好了。"),
        ])
        let turn = await w.submitOnly("午饭 15，咖啡 3.5")
        let cards = drafts(turn)
        try #require(cards.count == 2)
        let first = cards[0].stepID
        #expect(first != nil, "停进这一批的那一刻就打了记号")
        #expect(cards[1].stepID == first, "同一步里一起摆的两张共用一个")
        let groups = KeeperChatSteps(turn.blocks)
        #expect(groups.noteAfter == [cards[1].id], "视图那头：句子在第二张底下")
        w.services.previews.yieldWaiting()
        await w18Settle(w)
    }

    /// 一步一张草稿 + 一张 `propose_budget`（确认小票）：两张同一个。
    @Test func aReceiptAndABudgetOfOneStepShareAStepID() async throws {
        let w = try world([
            ScriptedAssistantTransport.toolUse([Self.receipt("a", amount: 4.6, merchant: "Pret", shop: "咖啡"), Self.budget("b", amount: 150)]),
            ScriptedAssistantTransport.text("摆好了。"),
        ])
        let turn = await w.submitOnly("拿铁 4.6，咖啡额度改成 150")
        let draft = try #require(turn.draftCard)
        let slip = try #require(turn.confirmCard)
        #expect(draft.stepID != nil)
        #expect(slip.stepID == draft.stepID, "草稿卡和确认小票也算同一步")
        #expect(KeeperChatSteps(turn.blocks).noteAfter == [slip.id])
        w.services.previews.yieldWaiting()
        await w18Settle(w)
    }

    // MARK: 不同步

    /// 第一步一张、按了之后模型第二步再摆一张：两张的 `stepID` 不同（前一张了结的和后一张新摆的挨着，也不成组）。
    @Test func aCardFromALaterStepGetsANewStepID() async throws {
        let w = try world([
            ScriptedAssistantTransport.toolUse([Self.receipt("d1", amount: 15, shop: "吃饭")]),
            ScriptedAssistantTransport.toolUse([Self.receipt("d2", amount: 3.5, shop: "咖啡")]),
            ScriptedAssistantTransport.text("两张都记好了。"),
        ])
        let turn = await w.submitOnly("午饭 15，咖啡 3.5")
        let first = try #require(drafts(turn).first)
        w.actions.approve(first.previewID)
        await w7Wait { drafts(turn).count == 2 }
        let cards = drafts(turn)
        try #require(cards.count == 2, "前提：按了第一张之后模型第二步又摆了一张")
        #expect(cards[0].stepID != nil)
        #expect(cards[1].stepID != nil)
        #expect(cards[0].stepID != cards[1].stepID, "不同的两步：记号不同")
        let groups = KeeperChatSteps(turn.blocks)
        #expect(groups.members.isEmpty, "挨着也不成组：第二张照印自己那行小字")
        #expect(groups.noteAfter.isEmpty)
        w.actions.approve(cards[1].previewID)
        await w18Settle(w)
    }

    /// 一张卡摆着、后面跟一个要先等卡了结才执行的工具（加固定账单：带去页面）、再摆一张：前后两张不是同一批。
    @Test func aCardAfterAToolThatWaitedForTheEarlierCardIsANewBatch() async throws {
        let w = try world([
            ScriptedAssistantTransport.toolUse([Self.receipt("a", amount: 4.6, merchant: "Pret", shop: "咖啡"),
                                                (id: "b", name: "propose_bill", input: ["action": "add", "name": "健身房", "amount": 35, "day": 5]),
                                                Self.receipt("c", amount: 15, merchant: "面馆", shop: "吃饭")]),
            ScriptedAssistantTransport.text("都办了。"),
        ])
        let turn = await w.submitOnly("拿铁 4.6，再加个每月 5 号健身房 35，面馆 15")
        let first = try #require(drafts(turn).first)
        #expect(drafts(turn).count == 1, "前提：卡摆着时加账单那一步要等它了结，后面那张还没摆")
        w.actions.approve(first.previewID)
        await w7Wait { drafts(turn).count == 2 }
        let cards = drafts(turn)
        try #require(cards.count == 2, "前提：第一张了结、账单带去页面之后，第三个工具摆出了第二张")
        #expect(cards[0].stepID != nil)
        #expect(cards[1].stepID != nil)
        #expect(cards[0].stepID != cards[1].stepID, "中间等过一次卡了结：后面再摆的是新的一批")
        w.actions.approve(cards[1].previewID)
        await w18Settle(w)
    }

    // MARK: 一个工具里摆了两张以上（「认不出」那条路）

    /// 假的 `propose_receipt`：入参 `n` 说这一个工具里摆几张草稿并各自等（工具循环里这些 `wait` 先回占位、`deferred.ids` 记下它们）。
    private struct TwoCardsTool: AssistantTool {
        var name: AssistantToolName { .proposeReceipt }

        func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult {
            let count = input["n"]?.intValue ?? 1
            let previews = ctx.services.previews
            var ids: [String] = []
            for index in 0..<count {
                let draft = ReceiptDraft(merchant: "店\(input["tag"]?.stringValue ?? "x")\(index)", amount: Double(10 + index),
                                         currencyCode: "GBP", date: ctx.now)
                let card = previews.registerDraft(draft, learnRule: nil, utterance: ctx.utterance, context: ctx.modelContext,
                                                  now: ctx.now, lang: ctx.lang, turn: ctx.turn)
                ids.append(card.previewID)
            }
            var last = AssistantPreviewOutcome(.awaitingUser)
            for id in ids { last = await previews.wait(id) }
            // 摆一张时原样交回占位（带 `preview_id`），工具循环才认得出是哪张、把它停进这一批；摆两张以上它认不出，就地等。
            return .ok(last.json(previewID: ids[0]))
        }
    }

    /// 同一步：先一个工具摆一张（停进批里）、再一个工具一口气摆两张（就地等）：这两张共用一个新记号、和前面那张不同。
    @Test func aToolThatShowsTwoCardsMarksThemTogether() async throws {
        let registry = AssistantToolRegistry(tools: [TwoCardsTool()])
        let one: (id: String, name: String, input: AssistantJSON) = (id: "t1", name: "propose_receipt", input: ["n": 1, "tag": "a"])
        let two: (id: String, name: String, input: AssistantJSON) = (id: "t2", name: "propose_receipt", input: ["n": 2, "tag": "b"])
        let w = try world([
            ScriptedAssistantTransport.toolUse([one, two]),
            ScriptedAssistantTransport.text("摆好了。"),
        ], registry: registry)
        let turn = await w.submitOnly("记几笔")
        let cards = drafts(turn)
        try #require(cards.count == 3, "前提：一个工具摆一张、另一个工具摆两张")
        #expect(cards[0].stepID != nil)
        #expect(cards[1].stepID != nil)
        #expect(cards[1].stepID == cards[2].stepID, "一个工具里摆的两张共用一个")
        #expect(cards[0].stepID != cards[1].stepID, "它们和前面单张停进批里的那张不是一批")
        let groups = KeeperChatSteps(turn.blocks)
        #expect(groups.members == [cards[1].id, cards[2].id])
        #expect(groups.noteAfter == [cards[2].id])
        w.services.previews.yieldWaiting()
        await w18Settle(w)
    }

    // MARK: 记号不出门

    /// 评测出口（`KeeperHeadlessCards.json`）和回给模型的 `tool_result` 里没有任何带 "step" 的键。
    @Test func theStepMarkNeverLeavesTheApp() async throws {
        let w = try world([
            ScriptedAssistantTransport.toolUse([Self.receipt("d1", amount: 15, shop: "吃饭"), Self.receipt("d2", amount: 3.5, shop: "咖啡")]),
            ScriptedAssistantTransport.text("两张都记好了。"),
        ])
        let turn = await w.submitOnly("午饭 15，咖啡 3.5")
        let cards = drafts(turn)
        try #require(cards.count == 2)
        try #require(cards[0].stepID != nil, "前提：卡上有记号")
        for card in cards {
            let json = KeeperHeadlessCards.json(.draft(card), context: w.context, lang: "zh-Hans")
            let bad = keys(json).filter { $0.lowercased().contains("step") }
            #expect(bad.isEmpty, "评测出口里不该有带 step 的键")
            #expect(!keys(json).isEmpty, "前提：这一份不是空的")
        }
        w.actions.approve(cards[0].previewID)
        w.actions.approve(cards[1].previewID)
        await w18Settle(w)
        let results = w7ToolResults(w.transport.requests.last?.messages.last)
        try #require(results.count == 2, "前提：两张的结果一起回给了模型")
        for result in results {
            let body = (try? AssistantJSON.parse(result["content"]?.stringValue ?? "")) ?? .null
            let bad = keys(body).filter { $0.lowercased().contains("step") }
            #expect(bad.isEmpty, "回给模型的结果里不该有带 step 的键")
            #expect(!keys(body).isEmpty, "前提：这一份不是空的")
        }
    }
}
