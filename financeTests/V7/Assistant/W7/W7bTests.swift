//
//  W7bTests.swift
//  financeTests · v7 AI 接口批 · 第四轮 W7b（会话流程第二批，UNITS「W7b」十条）
//
//  停钮与在想时的掌柜条（稿图 167–170）、掌柜引擎自己的追问那一排（172 的同类）、`Facts.names` 经会话走、上下文头两格、
//  评测入口的两个口子（W9-NOTES §9 S1 / S2）、同一步里两次 help_search 不重复同一节、稿图屏 167–170 / 173。
//  停下 / 一分钟到点 / 冷却那几句话逐字钉在 `W7TurnLimitTests` / `W7NoRetryTests`。
//  夹具：`F5World` / `W7World`（脚本化假上游 + 规则模型替身）；⛔ 不连网、不出现任何 key、不跑真模型。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct W7bTests {

    /// 放手的闸直接交给工具循环的一句（带日子、又是问句）。
    private static let toolSentence = "我上周在哪花了钱？"

    private func grantedWorld(_ steps: [ScriptedAssistantTransport.Step], cloud: (any KeeperCloudModelPort)? = nil) throws -> F5World {
        let w = try F5World(consent: .granted, steps: steps, cloud: cloud)
        w.conversation.entitledReader = { true }
        return w
    }

    // MARK: - 1 / 2 · 掌柜条上的「停」（167–169）

    /// 在想的时候：条是忙的样子（右边「停」、占位字换了）；打的字留着、发不出去；点「停」⇒ 在路上的那一发停掉，
    /// 那一轮落「停了，这句没办。」+「再试一次」；条变回箭头，字还在条里。
    /// 条上的字跟 App 的界面语言走（`AppLanguage.current`，同平常那句占位字）；`W7World` 只钉了会话的语言，这里把界面语言也钉成中文
    /// （共享模拟器的界面语言不是中文：第一趟红在这一句，实际是 "Tap the square to stop"）。
    @Test func theStopButtonStopsTheSentenceAndKeepsWhatWasTyped() async throws {
        let savedLang = AppLanguage.testOverride
        AppLanguage.testOverride = "zh-Hans"
        defer { AppLanguage.testOverride = savedLang }
        let w = try W7World(steps: [.hang, .step(ScriptedAssistantTransport.text("上周吃饭花得最多。"))])
        let bridge = KeeperBridge(chat: w.chat)
        bridge.conversation = w.conversation
        #expect(bridge.isThinking == false)
        let first = Task { @MainActor in await bridge.submit(Self.toolSentence, router: w.router, context: w.context) }
        await w7Wait { w.transport.isHanging }
        #expect(bridge.isThinking)
        #expect(bridge.placeholder == "掌柜在想 · 点右边的方块停下")
        AppLanguage.testOverride = "en"
        #expect(bridge.placeholder == "Tap the square to stop", "英文照稿图 167（i18n-en-8.js）：只有后半句")
        AppLanguage.testOverride = "zh-Hans"
        w.router.keeperText = "顺便看看咖啡喝了多少"                       // 168：先把下一句打好
        await bridge.submit(w.router.keeperText, router: w.router, context: w.context)
        #expect(w.chat.turns.count == 1, "在想的时候发出去了")
        bridge.stop()
        await first.value
        await w.settle()
        let turn = try #require(w.chat.turns.first)
        #expect(turn.say?.text == "停了，这句没办。")
        #expect(turn.hasRetry)
        #expect(bridge.isThinking == false, "停了：右边变回箭头")
        #expect(bridge.placeholder == KeeperBridge.defaultPlaceholder)
        #expect(w.router.keeperText == "顺便看看咖啡喝了多少", "条里的字不丢")
        await w7Wait { w.transport.cancellations == 1 }
        #expect(w.transport.cancellations == 1)
    }

    /// 没有会话编排（老路 / 新手引导）：「停」什么都不做，也不出错。
    @Test func theStopButtonWithoutAConversationDoesNothing() {
        let bridge = KeeperBridge(chat: KeeperChat())
        bridge.stop()
        #expect(bridge.isThinking == false)
    }

    // MARK: - 3 · 掌柜引擎自己的追问那一排（172 的同类，会话编排这一层接；没联网时就是它在问）

    private func onDeviceWorld() throws -> F5World {
        try F5World(consent: .declined, deviceReady: true)
    }

    /// 引擎问「记一笔，还是问一下？」+ 一排贴纸：点了一颗 ⇒ 整排灰、引擎接住了那一颗打勾；别的点不动。
    @Test func anEngineQuestionTicksTheChosenChip() async throws {
        let w = try onDeviceWorld()
        let first = await w.say("星巴克")
        let row = try #require(first.lastPicks, "前提：引擎追问、摆了一排贴纸")
        #expect(first.chipTitles == KeeperCopy.unclear("zh-Hans").chips)
        #expect(row.isAnswerable != nil, "引擎追问那一排应接上「还能不能答」")
        #expect(!row.isPast)
        #expect(w7Tap(row, "记一笔", w.actions))
        await w7Wait { w.chat.turns.count == 2 }
        await w.settle()
        #expect(row.isPast)
        #expect(row.took == "记一笔", "引擎接住了：点的那一颗应带勾")
        #expect(!w7Tap(row, "问一下", w.actions))
        await w.settle()
        #expect(w.chat.turns.count == 2, "点灰了的贴纸又办了一句")
    }

    /// 换了话题：那一排灰、不带勾、点不动。
    @Test func anEngineQuestionGreysWhenTheSubjectChanges() async throws {
        let w = try onDeviceWorld()
        let first = await w.say("星巴克")
        let row = try #require(first.lastPicks)
        await w.say("这个月咖啡多少")
        #expect(row.isPast)
        #expect(row.took == nil)
        #expect(!w7Tap(row, "记一笔", w.actions))
        await w.settle()
        #expect(w.chat.turns.count == 2)
    }

    /// 又问了一句：只有最新的那一排能点，旧的灰掉。
    @Test func onlyTheNewestEngineQuestionIsLive() async throws {
        let w = try onDeviceWorld()
        let first = await w.say("星巴克")
        let old = try #require(first.lastPicks)
        let second = await w.say("星巴克")
        let new = try #require(second.lastPicks)
        #expect(old.isPast)
        #expect(old.took == nil)
        #expect(!new.isPast)
        let open = new.isAnswerable?() ?? false
        #expect(open)
    }

    // MARK: - 4 · 握手冷却那一档（173 第 3 句）落在会话里：逐字见 `W7NoRetryTests`；这里看不给钮、不退回端侧

    @Test func aHandshakeCooldownSaysWhenAndGivesNoRetry() async throws {
        let until = MockupFixture.date(2026, 11, 24, 9, 46)
        let w = try grantedWorld([.fail(.handshakeCooldown(until: until))], cloud: F5SpyModel(route: .outOfScope))
        let turn = await w.say("帮我看看这个")
        #expect(turn.say?.text == "刚才没连上，09:46 之后再试。")
        #expect(turn.hasRetry == false)
        #expect(turn.needsCloudBlock == nil)
    }

    // MARK: - 6 · 上下文头两格

    // 第四轮 W14（RULINGS H4-104「只砍抽取快路」）：原来这里有一条 `theHeaderCarriesTheEnginesPendingDraftAndEnglishShopNames` ——
    // 引擎联网时摆的草稿卡还挂着、下一句交工具循环，头里带 `engine_draft`。联网时引擎不再摆草稿卡，`engine_draft` 那一格走不到了，删掉；
    // 那条里「中文界面带 `shops_en`」的两句挪到下一条。

    /// 没有挂着的草稿卡：不出 `engine_draft` 这一格。
    @Test func theHeaderHasNoEngineDraftWhenNoneIsPending() async throws {
        let w = try grantedWorld([ScriptedAssistantTransport.text("好。")], cloud: F5SpyModel())
        await w.say(Self.toolSentence)
        let message = w.transport.requests.first?.messages.last
        let texts = w7Texts(message)
        let headerText = try #require(texts.first)
        let header = try AssistantJSON.parse(headerText)
        #expect(header["engine_draft"] == nil)
        // 中文界面带 `shops_en`（原来在上一条里，W14 挪过来）。
        let shopsEn = header["shops_en"]?.arrayValue?.compactMap(\.stringValue) ?? []
        #expect(shopsEn.contains("Grocery"))
        #expect(shopsEn.count == (header["shops"]?.arrayValue?.count ?? -1))
    }

    // MARK: - 7 · 评测入口的两个口子（W9-NOTES §9 S1 / S2）

    /// S1：`forcesTools` 命中 ⇒ 不问闸、直接交工具循环；`onTrace` 报闸的判定（nil）和落点。
    @Test func forcesToolsSendsTheSentenceStraightToTheToolLoop() async throws {
        let w = try grantedWorld([ScriptedAssistantTransport.text("好。")], cloud: F5SpyModel())
        var traces: [KeeperConversationTrace] = []
        w.conversation.forcesTools = { _ in true }
        w.conversation.onTrace = { traces.append($0) }
        await w.say("星巴克 32")
        #expect(w.transport.requests.map(\.route) == [.tools])
        guard case .gate(let said, let decision)? = traces.first else {
            Issue.record("第一条去向应是闸")
            return
        }
        #expect(said == "星巴克 32")
        #expect(decision == nil, "forcesTools 命中时不问闸")
        guard case .landed(_, .said(let text))? = traces.last else {
            Issue.record("最后一条去向应是工具循环的落点")
            return
        }
        #expect(text == "好。")
    }

    /// S2：引擎那条路摆的答案卡记进评测出口的 `presented[]`（`via` 是 keeper_engine）。
    @Test func anEngineAnswerCardIsRecordedAsPresented() async throws {
        let w = try grantedWorld([], cloud: F5SpyModel())
        let before = w.services.eval.presented.count
        // 钱庄问句联网时只留 App 印出来的原样问法（RULINGS H4-100）：「阿明还欠我多少」现在交工具循环，这里用印出来的那一句。
        let bank = await w.say("谁还欠我钱")
        #expect(bank.answerCard != nil, "前提：钱庄那一问由规则答")
        let added = w.services.eval.presented.dropFirst(before)
        #expect(added.contains { $0["tool"]?.stringValue == "keeper_engine" && $0["view"]?.stringValue == "answer" })
    }

    // MARK: - 8 · 同一步里两次 help_search 不重复同一节

    @Test func twoHelpSearchesInOneStepDoNotRepeatASection() async throws {
        let w = try grantedWorld([
            ScriptedAssistantTransport.toolUse([(id: "h1", name: "help_search", input: ["query": "收摊"]),
                                                (id: "h2", name: "help_search", input: ["query": "收摊"])]),
            ScriptedAssistantTransport.text("好。"),
        ])
        await w.say("收摊是什么意思？")
        let results = w7ToolResults(w.transport.requests.last?.messages.last)
        #expect(results.count == 2)
        func ids(_ id: String) throws -> [String] {
            let found = results.first { $0["tool_use_id"]?.stringValue == id }
            let block = try #require(found)
            let content = try AssistantJSON.parse(block["content"]?.stringValue ?? "")
            return (content["hits"]?.arrayValue ?? []).compactMap { $0["id"]?.stringValue }
        }
        let first = try ids("h1"), second = try ids("h2")
        #expect(!first.isEmpty, "前提：第一次查到了")
        #expect(Set(first).isDisjoint(with: second), "同一步里第二次又回了第一次回过的节：\(second)")
    }

    // MARK: - 9 · `Facts.names` 经会话走（「Coffee from Costa 3.2」）

    /// 账上的商户名跟在 from 后面不算点了人（闸记的理由不是 `person`）；名字不认识的照旧算点了人。
    /// 第四轮 W14（RULINGS H4-104）起两句都交工具循环，理由只当标签：认识的商户记 `notKept`（改前交引擎走抽取），不认识的记 `person`。
    @Test func aKnownMerchantAfterFromIsNotCountedAsAPerson() async throws {
        let w = try grantedWorld([ScriptedAssistantTransport.text("好。")], cloud: F5SpyModel())
        var traces: [KeeperConversationTrace] = []
        w.conversation.onTrace = { traces.append($0) }
        await w.say("Coffee from Costa 3.2")
        #expect(w.transport.requests.map(\.route) == [.tools])
        guard case .gate(_, let decision?)? = traces.first else {
            Issue.record("应先问闸")
            return
        }
        #expect(decision == .tools(.notKept))

        let other = try grantedWorld([ScriptedAssistantTransport.text("记谁的？")], cloud: F5SpyModel())
        var otherTraces: [KeeperConversationTrace] = []
        other.conversation.onTrace = { otherTraces.append($0) }
        await other.say("Coffee from Anna 3.2")
        guard case .gate(_, let personal?)? = otherTraces.first else {
            Issue.record("应先问闸")
            return
        }
        #expect(personal == .tools(.person), "不认识的名字照旧算点了人")
    }

    // MARK: - 10 · 稿图屏 167–170 / 173

    @Test func mockup167And168ShowTheBusyBar() {
        let hid = KeeperHomeChrome.hidesSubtitle
        defer { KeeperChat.shared.reset(); KeeperHomeChrome.hidesSubtitle = hid }
        let router = AppRouter(channel: .street)
        MockupScreensAIW7.prepareThinking(router, typed: false)
        let bridge = KeeperBridge(chat: .shared)
        #expect(KeeperHomeChrome.hidesSubtitle)
        #expect(bridge.isThinking)
        #expect(bridge.placeholder == KeeperBridge.thinkingPlaceholder)
        #expect(router.keeperText.isEmpty)
        MockupScreensAIW7.prepareThinking(router, typed: true)
        #expect(KeeperChat.shared.turns.count == 1)
        #expect(router.keeperText == L("顺便看看咖啡喝了多少", "And how much on coffee", MockupFixture.defaultLang))
    }

    @Test func mockup169And170And173UseTheAppsOwnLines() throws {
        let lang = MockupFixture.defaultLang
        let w = try KeeperWorld(lang: lang)
        let hid = KeeperHomeChrome.hidesSubtitle
        defer { KeeperChat.shared.reset(); KeeperHomeChrome.hidesSubtitle = hid }
        let router = AppRouter(channel: .street)

        MockupScreensAIW7.prepare169(router, w.context)
        var turns = KeeperChat.shared.turns
        #expect(turns.count == 3)
        #expect(turns.first?.say?.text == KeeperConversationCopy.stopped(.tapped, lang))
        #expect(turns.dropFirst().first?.say?.text == KeeperConversationCopy.stopped(.deadline, lang))
        #expect(turns.allSatisfy { $0.hasRetry })

        MockupScreensAIW7.prepare170(router, w.context)
        turns = KeeperChat.shared.turns
        #expect(turns.count == 1)
        let card = turns.first?.draftCard
        #expect(card?.state == .pending)
        #expect(turns.first?.lineTexts == [KeeperConversationCopy.stopped(.tapped, pending: .draft(logs: false), lang)])
        #expect(turns.first?.blockNames == ["draft", "line", "picks"])

        MockupScreensAIW7.prepare173(router)
        turns = KeeperChat.shared.turns
        let says = turns.compactMap { $0.say?.text }
        #expect(says == [KeeperConversationCopy.notSetUp(lang), KeeperConversationCopy.deviceCheckFailed(lang),
                         KeeperConversationCopy.cooldown(until: MockupFixture.date(2026, 11, 24, 10, 24),
                                                         now: MockupFixture.date(2026, 11, 24, 10, 19), lang),   // R5B：稿图 173 改成 10:19 说的
                         KeeperConversationCopy.fullForToday(lang)])
        #expect(turns.allSatisfy { !$0.hasRetry })
        #expect(KeeperHomeChrome.hidesSubtitle)
    }
}
