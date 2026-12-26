//
//  R5BConversationTests.swift
//  financeTests · v7 AI 接口批 · 第五轮新稿 R5B：会话流程那几处（稿图 186 · 173 · 172 · 169；UI-SPEC §3.24）
//
//  · 186 重试也没用的另外几种：当天稍后就能再来的那一句照设计改字（「联网的掌柜这会儿满了，10:41 之后再来；手记照常。」）；
//    先办成了一张卡再撞上的，那一句排在卡后面（「这一句排在卡后面，不给『再试一次』」）；「「X」已经办好了；」英文一律 is already done。
//  · 173：「刚才没连上」那一轮照稿图是 10:19 说的、10:24 之后再试（冷却期 5 分钟）—— 改的是稿图屏的夹具时刻。
//  · 172：问题过了 5 分钟、不再挂着时，那一排到点自己灰掉（设计定的；改前要点一下才灰）；照着贴纸上的字打出来也算回答、那一颗打勾（核现状）。
//  夹具：F5 的 `F5World`、W7 的 `W7World`（掌柜的钟能往前拨）、`KeeperWorld`；⛔ 不连网、不出现任何 key、不跑真模型。
//

import Testing
import Foundation
import SwiftData
@testable import finance

/// 记下排的计时（`AssistantPreviewStore.Timer`：预览存储那一个，工具循环给 `ask_choice` 那一排到点用的也是它），测试自己决定什么时候到点。
/// 172 那几条里这一轮只摆了问话和贴纸、没有卡，所以排着的只有那一排的计时。
@MainActor
final class R5BTimers {
    var queued: [(delay: TimeInterval, fire: @MainActor () -> Void)] = []

    var timer: AssistantPreviewStore.Timer {
        { [weak self] delay, fire in self?.queued.append((delay, fire)) }
    }

    /// 取出排着的全部（取完清空）。
    func takeChoiceTimers() -> [(delay: TimeInterval, fire: @MainActor () -> Void)] {
        defer { queued.removeAll() }
        return queued
    }
}

@Suite(.v7Serial) @MainActor
struct R5BConversationTests {

    private static func at(_ h: Int, _ m: Int) -> Date { MockupFixture.date(2026, 11, 24, h, m) }

    private static func ask(_ id: String = "q1", _ options: [String] = ["吃饭", "咖啡"]) -> ScriptedAssistantTransport.Step {
        ScriptedAssistantTransport.toolUse([(id: id, name: "ask_choice",
                                             input: ["question": "上周哪一类？", "options": .array(options.map { .string($0) })])])
    }

    /// 放手的闸直接交给工具循环的一句（同 W7 那几条）。
    private static let toolSentence = "我上周在哪花了钱？"

    // MARK: - 186 · 字

    /// 稿图 186 的三句，逐字（中英；英文照 `i18n-en-9.js`，弯引号换成直引号）。句子从 App 落句子的同一个函数来（`noRetryLine`）。
    @Test func the186LinesAreWordForWord() {
        let cases: [(AssistantTransportError, [String], Date, String, String)] = [
            (.busy(retryAfter: 600), [], Self.at(10, 31),
             "联网的掌柜这会儿满了，10:41 之后再来；手记照常。",
             "The online Keeper is full right now. Come back after 10:41; manual logging works as usual."),
            (.busy(retryAfter: 1_200), ["星巴克 £32.00 → 咖啡铺"], Self.at(10, 45),
             "「星巴克 £32.00 → 咖啡铺」已经办好了；联网的掌柜这会儿满了，剩下的 11:05 之后再来；手记照常。",
             "\"#\" is already done; the online Keeper is full right now, so the rest waits until after 11:05; manual logging works as usual."),
            (.busy(retryAfter: 13 * 3_600), ["Tesco £12.40 → 日用铺"], Self.at(11, 20),
             "「Tesco £12.40 → 日用铺」已经办好了；今天联网的掌柜满了，剩下的明天再来；手记照常。",
             "\"#\" is already done; the online Keeper is full for today, so the rest waits until tomorrow; manual logging works as usual."),
        ]
        let enTitles = ["星巴克 £32.00 → 咖啡铺": "Starbucks £32.00 → Coffee", "Tesco £12.40 → 日用铺": "Tesco £12.40 → Grocery"]
        for (error, done, now, zh, en) in cases {
            let gotZh = KeeperConversationCopy.noRetryLine(for: error, done: done, now: now, "zh-Hans")
            #expect(gotZh == zh)
            let enDone = done.map { enTitles[$0] ?? $0 }
            let wantEn = en.replacingOccurrences(of: "#", with: enDone.first ?? "")
            let gotEn = KeeperConversationCopy.noRetryLine(for: error, done: enDone, now: now, "en")
            #expect(gotEn == wantEn)
        }
    }

    /// 「「X」已经办好了；」英文一律写 is already done（UI-SPEC §3.24 与 §8 词表末行）：先办成了一张卡的每一种都是这个开头；
    /// 叫停那一句（169）本来就是。
    @Test func everyDoneLineSaysIsAlreadyDone() {
        let now = MockupFixture.now
        let failures: [KeeperConversationCopy.DoneThenFailure] = [
            .offline, .paperJam, .quota, .subscriptionRejected, .deviceLimit(3), .periodUsedUp(resetsAt: nil), .deviceCheck, .fullForToday,
            .comeBackLater(at: now.addingTimeInterval(3_600), now: now), .cooldown(until: now.addingTimeInterval(300), now: now),
        ]
        for failure in failures {
            let en = KeeperConversationCopy.doneThen(["Latte"], failure, "en")
            #expect(en.hasPrefix("\"Latte\" is already done; "), "\(failure) → \(en)")
            let zh = KeeperConversationCopy.doneThen(["拿铁"], failure, "zh-Hans")
            #expect(zh.hasPrefix("「拿铁」已经办好了；"), "\(failure) → \(zh)")
        }
        #expect(KeeperConversationCopy.stopped(.tapped, done: ["Starbucks £32.00 → Coffee"], "en")
                == "\"Starbucks £32.00 → Coffee\" is already done; the rest was stopped.")
        #expect(KeeperConversationCopy.stopped(.tapped, done: ["星巴克 £32.00 → 咖啡铺"], "zh-Hans")
                == "「星巴克 £32.00 → 咖啡铺」已经办好了；后面的停了。")
    }

    // MARK: - 186 · 那一句排在卡后面

    /// 先办成了一张卡（草稿卡按了「付款」）再撞上「这会儿满了」：那一句排在卡后面（`KeeperChatBlock.line`），不印在卡上面；不给「再试一次」。
    /// 改前：落在 `turn.say`（画在卡的上面）。
    @Test func aDoneCardThenAFullKeeperPutsTheLineAfterTheCard() async throws {
        let w = try F5World(consent: .granted, steps: [
            ScriptedAssistantTransport.toolUse([(id: "p1", name: "propose_receipt", input: ["amount": .number(4.6), "merchant": "Pret", "shop": "咖啡"])]),
            .fail(.busy(retryAfter: 1_200)),
        ], cloud: F5SpyModel(route: .outOfScope))
        w.conversation.entitledReader = { true }
        let turn = await w.submitOnly("早上那杯拿铁 4.6 帮我记上")
        let card = try #require(turn.draftCard)
        w.actions.approve(card.previewID)
        await w.settle()
        let title = try #require(card.outcome?.title)
        let want = "「\(title)」已经办好了；联网的掌柜这会儿满了，剩下的 10:01 之后再来；手记照常。"
        #expect(turn.say == nil, "那一句不该印在卡的上面：\(turn.say?.text ?? "")")
        #expect(turn.lineTexts == [want])
        #expect(turn.blockNames == ["draft", "line"])
        #expect(turn.hasRetry == false)
    }

    /// 没有办成的卡、这一轮什么都没摆：照旧是这一轮的那句话（`turn.say`）。
    @Test func aFullKeeperWithNothingDoneIsStillTheTurnsLine() async throws {
        let w = try F5World(consent: .granted, steps: [.fail(.busy(retryAfter: 600))], cloud: F5SpyModel(route: .outOfScope))
        w.conversation.entitledReader = { true }
        let turn = await w.say("帮我看看这个")
        #expect(turn.say?.text == "联网的掌柜这会儿满了，09:51 之后再来；手记照常。")
        #expect(turn.blocks.isEmpty)
        #expect(turn.hasRetry == false)
    }

    // MARK: - 186 / 169 稿图屏（改完才写的两条：`prepare186` 是新的，169 记小票那一截多了 `writes` 口子；单测拿内存库传 true）

    /// 稿图 186 那一屏：三轮 10:31 / 10:45 / 11:20；第一轮是这一轮的那句话；后两轮办成的回执卡在前、那一句排在卡后面，点名用卡上那一行的标题；都没有「再试一次」。
    /// 英文回执卡那一行的标题照稿图是「→ Coffee」「→ Grocery」（`i18n-en-4.js` 第 20 行）。R5B 跟进：原来这一屏英文印「→ Coffee shop」——
    /// 169 / 186 拼那一行时用了带 " shop" 的店名；现在同 74 / 136 / 真的那条路一个写法（`KeeperStubCopy.shopInTitle`）。那一句点名用的就是卡上这一行。
    @Test(arguments: ["zh-Hans", "en"])
    func mockup186UsesTheAppsOwnLinesAfterTheCards(_ lang: String) throws {
        let saved = AppLanguage.testOverride
        AppLanguage.testOverride = lang
        defer { AppLanguage.testOverride = saved }
        let w = try KeeperWorld(lang: lang)
        let hid = KeeperHomeChrome.hidesSubtitle
        defer { KeeperChat.shared.reset(); KeeperHomeChrome.hidesSubtitle = hid }
        KeeperHomeChrome.hidesSubtitle = false
        MockupScreensAIW7.prepare186(AppRouter(channel: .street), w.context, writes: true)
        #expect(KeeperHomeChrome.hidesSubtitle, "稿图 186 是 `chat(…, { sub: '' })`：页眉不印副标题")
        let turns = KeeperChat.shared.turns
        #expect(turns.map { STDates.hm($0.at) } == ["10:31", "10:45", "11:20"])
        #expect(turns.allSatisfy { !$0.hasRetry && !$0.scrollsIntoView })
        guard turns.count == 3 else { return }
        let en = lang == "en"
        #expect(turns[0].say?.text == (en ? "The online Keeper is full right now. Come back after 10:41; manual logging works as usual."
                                          : "联网的掌柜这会儿满了，10:41 之后再来；手记照常。"))
        #expect(turns[0].blocks.isEmpty)
        for turn in turns.dropFirst() {
            #expect(turn.say == nil, "办成了一张卡的那一句不该印在卡的上面")
            #expect(turn.blockNames == ["draft", "line"])
        }
        let starbucks = turns[1].draftCard?.outcome?.title
        let tesco = turns[2].draftCard?.outcome?.title
        #expect(starbucks == (en ? "Starbucks £32.00 → Coffee" : "星巴克 £32.00 → 咖啡铺"))
        #expect(tesco == (en ? "Tesco £12.40 → Grocery" : "Tesco £12.40 → 日用铺"))
        #expect(turns[1].lineTexts == [en
            ? "\"Starbucks £32.00 → Coffee\" is already done; the online Keeper is full right now, so the rest waits until after 11:05; manual logging works as usual."
            : "「星巴克 £32.00 → 咖啡铺」已经办好了；联网的掌柜这会儿满了，剩下的 11:05 之后再来；手记照常。"])
        #expect(turns[2].lineTexts == [en
            ? "\"Tesco £12.40 → Grocery\" is already done; the online Keeper is full for today, so the rest waits until tomorrow; manual logging works as usual."
            : "「Tesco £12.40 → 日用铺」已经办好了；今天联网的掌柜满了，剩下的明天再来；手记照常。"])
    }

    /// 稿图 169 第三轮（核）：办成的那一件点名用回执卡上那一行的标题（设计 11-15 照 App 改了稿图），那一句在卡后面，后面跟「再试一次」。
    /// 英文卡上那一行是「→ Coffee」（同上一条）。
    @Test(arguments: ["zh-Hans", "en"])
    func mockup169NamesTheDoneCardByItsTitle(_ lang: String) throws {
        let saved = AppLanguage.testOverride
        AppLanguage.testOverride = lang
        defer { AppLanguage.testOverride = saved }
        let w = try KeeperWorld(lang: lang)
        let hid = KeeperHomeChrome.hidesSubtitle
        defer { KeeperChat.shared.reset(); KeeperHomeChrome.hidesSubtitle = hid }
        MockupScreensAIW7.prepare169(AppRouter(channel: .street), w.context, writes: true)
        let turns = KeeperChat.shared.turns
        #expect(turns.count == 3)
        guard turns.count == 3 else { return }
        let third = turns[2]
        #expect(third.blockNames == ["draft", "line", "picks"])
        #expect(third.draftCard?.outcome?.title == (lang == "en" ? "Starbucks £32.00 → Coffee" : "星巴克 £32.00 → 咖啡铺"))
        #expect(third.lineTexts == [lang == "en" ? "\"Starbucks £32.00 → Coffee\" is already done; the rest was stopped."
                                                 : "「星巴克 £32.00 → 咖啡铺」已经办好了；后面的停了。"])
        #expect(third.hasRetry)
    }

    // MARK: - 173 · 夹具时刻

    /// 稿图 173：四轮是 10:02 / 10:05 / 10:19 / 10:26 说的；「刚才没连上」那一轮 10:19 说、10:24 之后再试（冷却期 5 分钟）。改前是 10:09 / 10:12。
    @Test(arguments: ["zh-Hans", "en"])
    func mockup173TimesFollowTheDesign(_ lang: String) throws {
        let saved = AppLanguage.testOverride
        AppLanguage.testOverride = lang
        defer { AppLanguage.testOverride = saved }
        let w = try KeeperWorld(lang: lang)
        let hid = KeeperHomeChrome.hidesSubtitle
        defer { KeeperChat.shared.reset(); KeeperHomeChrome.hidesSubtitle = hid }
        MockupScreensAIW7.prepare173(AppRouter(channel: .street))
        let turns = KeeperChat.shared.turns
        _ = w
        #expect(turns.map { STDates.hm($0.at) } == ["10:02", "10:05", "10:19", "10:26"])
        let cooldown = turns.count == 4 ? turns[2].say?.text : nil
        #expect(cooldown == (lang == "en" ? "Couldn't connect just now. Try again after 10:24." : "刚才没连上，10:24 之后再试。"))
    }

    // MARK: - 172 · 到点自己灰掉

    /// 问题摆出来就排一个计时，到「这一段闲了 5 分钟」那一刻（多 1 秒，判据是严格大于）；到点那一排自己灰掉、不带勾、什么都不发。
    @Test func anOpenChoiceGreysByItselfWhenFiveIdleMinutesPass() async throws {
        let w = try W7World(steps: [.step(Self.ask())])
        let timers = R5BTimers()
        w.services.previews.timer = timers.timer
        let first = await w.say(Self.toolSentence)
        let row = try #require(first.lastPicks)
        #expect(!row.isPast)
        let queued = timers.takeChoiceTimers()
        let expiry = try #require(queued.first, "问题摆出来时应排一个到点的计时")
        #expect(queued.count == 1)
        #expect(abs(expiry.delay - (AssistantLimits.segmentIdle + 1)) < 0.5, "排的是 \(expiry.delay) 秒")
        w.now.advance(AssistantLimits.segmentIdle + 1)
        expiry.fire()
        #expect(row.isPast, "过了 5 分钟：那一排应自己灰掉")
        #expect(row.took == nil)
        await w.settle()
        #expect(w.transport.requests.count == 1, "到点灰掉不该发任何东西")
        #expect(w.chat.turns.count == 1)
    }

    /// 计时早醒了（钟还没走到 5 分钟）：那一排照旧能点，再排一个等剩下的那一截；到点才灰。
    @Test func anEarlyTimerWaitsOutTheRest() async throws {
        let w = try W7World(steps: [.step(Self.ask())])
        let timers = R5BTimers()
        w.services.previews.timer = timers.timer
        let first = await w.say(Self.toolSentence)
        let row = try #require(first.lastPicks)
        let early = try #require(timers.takeChoiceTimers().first)
        w.now.advance(100)
        early.fire()
        #expect(!row.isPast, "才过了 100 秒：那一排应照旧能点")
        let open = row.isAnswerable?() ?? false
        #expect(open)
        let rest = try #require(timers.takeChoiceTimers().first, "应再排一个等剩下的那一截")
        #expect(abs(rest.delay - (AssistantLimits.segmentIdle - 100 + 1)) < 0.5, "排的是 \(rest.delay) 秒")
        w.now.advance(AssistantLimits.segmentIdle - 100 + 1)
        rest.fire()
        #expect(row.isPast)
        #expect(row.took == nil)
    }

    /// 到点之前已经答过了：计时到了什么都不动（勾留着）。
    @Test func anAnsweredRowKeepsItsTickWhenTheTimerFires() async throws {
        let w = try W7World(steps: [.step(Self.ask()), .step(ScriptedAssistantTransport.text("上周吃饭花得最多。"))])
        let timers = R5BTimers()
        w.services.previews.timer = timers.timer
        let first = await w.say(Self.toolSentence)
        let row = try #require(first.lastPicks)
        let expiry = try #require(timers.takeChoiceTimers().first, "问题摆出来时应排一个到点的计时")
        #expect(w7Tap(row, "吃饭", w.actions))
        await w7Wait { w.chat.turns.count == 2 }
        await w.settle()
        #expect(row.took == "吃饭")
        w.now.advance(AssistantLimits.segmentIdle + 1)
        expiry.fire()
        #expect(row.took == "吃饭", "答过了：勾应留着")
        #expect(row.isPast)
        #expect(w.transport.requests.count == 2)
    }

    /// 核现状：不点贴纸、照着贴纸上的字打出来 = 回答那个问题（同一段、带着那条 ask_choice 的结果），那一颗打勾（UI-SPEC §3.24「172 没说到的两种」第二条）。
    @Test func typingAChipsWordsAnswersAndTicksIt() async throws {
        let w = try W7World(steps: [.step(Self.ask()), .step(ScriptedAssistantTransport.text("上周吃饭花得最多。"))])
        let first = await w.say(Self.toolSentence)
        let row = try #require(first.lastPicks)
        let reply = await w.say("吃饭")                                        // 打字，不是点
        #expect(w.transport.requests.map(\.route) == [.tools, .tools])
        #expect(w7ToolResults(w.transport.requests.last?.messages.last).first?["tool_use_id"]?.stringValue == "q1")
        #expect(reply.say?.text == "上周吃饭花得最多。")
        #expect(row.isPast)
        #expect(row.took == "吃饭", "照着贴纸上的字打出来也算回答：那一颗应打勾")
    }
}
