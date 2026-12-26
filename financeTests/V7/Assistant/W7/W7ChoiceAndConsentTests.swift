//
//  W7ChoiceAndConsentTests.swift
//  financeTests · v7 AI 接口批 · 第四轮 W7：`ask_choice` 的回答（审查清单 B6）与旧贴纸的样子（设计补稿 172）、
//  交给工具循环之后引擎的「上一问」（W1a 留的 `forgetAsks`）、「让掌柜联网」那颗钮与同一步里的第二张卡（B12 三小条）
//
//  每一条都是先写成「现在会红」的样子跑过一遍（红的那一趟的实数在 docs/v7/ai/W7-NOTES.md），再改代码让它绿。
//  夹具：F5 的 `F5World`（脚本化假传输 + 规则模型替身）与 W7 的 `W7World`；⛔ 不连网、不出现任何 key、不跑真模型。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct W7ChoiceAndConsentTests {

    private static func ask(_ id: String = "q1", _ options: [String] = ["吃饭", "咖啡"]) -> ScriptedAssistantTransport.Step {
        ScriptedAssistantTransport.toolUse([(id: id, name: "ask_choice",
                                             input: ["question": "上周哪一类？", "options": .array(options.map { .string($0) })])])
    }

    /// 放手的闸直接交给工具循环的一句（带日子、又是问句）：第一跳就是工具循环，不发抽取。
    private static let toolSentence = "我上周在哪花了钱？"

    private func grantedWorld(_ steps: [ScriptedAssistantTransport.Step], cloud: (any KeeperCloudModelPort)? = nil) throws -> F5World {
        let w = try F5World(consent: .granted, steps: steps, cloud: cloud)
        w.conversation.entitledReader = { true }
        return w
    }

    // MARK: - B6 · 回答 ask_choice 的那一发没得到回应：问题照旧挂着

    /// 点了贴纸、那一发连不上 → 「再试一次」：还是回答那个问题（同一段工具循环、开场带着那条 `ask_choice` 的结果），
    /// ⛔ 不当成全新的一句先过规则和抽取（审查清单 B6；真的 `ClaudeKeeperModel`，过了抽取就会多一发 `extract`）。
    @Test func aFailedAnswerToAChoiceIsStillAnAnswerOnRetry() async throws {
        let w = try grantedWorld([Self.ask(), .fail(.offline), ScriptedAssistantTransport.text("上周吃饭花得最多。")])
        let first = await w.say(Self.toolSentence)
        #expect(first.chipTitles == ["吃饭", "咖啡"], "前提：问话和贴纸摆出来了")
        let answer = await w.say("吃饭")                                   // 点了贴纸
        #expect(answer.hasRetry, "前提：回答那一发连不上，落「再试一次」")
        await w.conversation.retry("吃饭", router: w.router, context: w.context)
        await w.settle()
        let routes = w.transport.requests.map(\.route)
        #expect(routes == [.tools, .tools, .tools], "「再试一次」把贴纸的字当成了新的一句：\(routes)")
        let last = w.transport.requests.last?.messages.last
        #expect(w7ToolResults(last).first?["tool_use_id"]?.stringValue == "q1", "重发的那一条应带着那条 ask_choice 的结果")
        #expect(w7Texts(last).last == "吃饭")
        #expect(answer.say?.text == "上周吃饭花得最多。")
        #expect(answer.draftCard == nil)
        #expect(w.chat.turns.count == 2)                                   // 原地重试，不多一轮
    }

    /// 同上，用户没点「再试一次」、而是照着那颗贴纸上的字又说了一遍：照样是回答那个问题。
    /// （红的那一趟写的是「回头再点一次那颗贴纸」；稿图 172 之后贴纸点过就灰了、点不动（见下面 172 那几条），这条留着管「打字」这一种。）
    @Test func aFailedAnswerToAChoiceIsStillAnAnswerWhenTappedAgain() async throws {
        let w = try grantedWorld([Self.ask(), .fail(.offline), ScriptedAssistantTransport.text("上周吃饭花得最多。")])
        await w.say(Self.toolSentence)
        await w.say("吃饭")
        let again = await w.say("吃饭")
        let routes = w.transport.requests.map(\.route)
        #expect(routes == [.tools, .tools, .tools], "再点一次贴纸被当成了新的一句：\(routes)")
        #expect(w7ToolResults(w.transport.requests.last?.messages.last).first?["tool_use_id"]?.stringValue == "q1")
        #expect(again.say?.text == "上周吃饭花得最多。")
    }

    /// 回答那一发没得到回应之后，用户没点「再试一次」、另说了一句：问题照旧挂着，所以那条结果照实补 `answered: false`
    /// （R3-03 原来的规矩；改之前问题已经丢了，那条结果原样发出去、不带这一格）。
    @Test func afterAFailedAnswerSayingSomethingElseMarksTheChoiceUnanswered() async throws {
        let w = try grantedWorld([Self.ask(), .fail(.offline), ScriptedAssistantTransport.text("这个月一共 £640。")])
        await w.say(Self.toolSentence)
        await w.say("吃饭")
        let other = await w.say("这个月一共花了多少？")
        #expect(w.transport.requests.map(\.route) == [.tools, .tools, .tools])
        let results = w7ToolResults(w.transport.requests.last?.messages.last)
        let result = try #require(results.first)
        #expect(result["tool_use_id"]?.stringValue == "q1")
        let content = try AssistantJSON.parse(result["content"]?.stringValue ?? "")
        #expect(content["answered"]?.boolValue == false)
        #expect(other.say?.text == "这个月一共 £640。")
    }

    /// 问题挂着过了 5 分钟（这一段闲置、新开一段），照着贴纸上的字打一遍 = 新一段里的一句新话 ——
    /// 不带那条 `ask_choice` 的结果，模型看不到那个问题。（贴纸本身这时点不动、点一下就灰掉：`aChipTappedAfterFiveIdleMinutesGreysAndSendsNothing`。
    /// 上一版这条叫 `aChipTappedAfterFiveIdleMinutesIsANewSentenceToday`，管的是「贴纸样子不变、点了照样发」，稿图 172 之后不再是这样。）
    @Test func typingTheChipsWordsAfterFiveIdleMinutesIsANewSentence() async throws {
        let w = try W7World(steps: [.step(Self.ask()), .step(ScriptedAssistantTransport.text("你说的「吃饭」是要查什么？"))])
        await w.say(Self.toolSentence)
        w.now.advance(AssistantLimits.segmentIdle + 1)
        let turn = await w.say("吃饭")
        let last = w.transport.requests.last
        #expect(w.transport.requests.map(\.route) == [.tools, .tools])
        #expect(last?.messages.count == 1, "新的一段从这句开始")
        let carried = w7ToolResults(last?.messages.last)
        #expect(carried.isEmpty, "新的一段里没有那条 ask_choice 的结果")
        let texts = w7Texts(last?.messages.last)
        #expect(texts.last == "吃饭")
        #expect(turn.say?.text == "你说的「吃饭」是要查什么？")
    }

    // MARK: - B6 的样子（稿图 172 · UI-SPEC §3.23）：问题过去了，那一排贴纸灰掉、点不了、留在原地；答过了的那一颗留勾
    //
    // 这几条在改之前编不过（`KeeperPicksModel` 没有 `isPast` / `took` / `tap`）—— 这是「现在会红」的另一种样子；
    // 改之前的行为（贴纸样子不变、点了照样发）是上一版 `aChipTappedAfterFiveIdleMinutesIsANewSentenceToday` 钉着的（绿），那条现在改名只管打字。

    /// 答过了：点了一颗，整排马上灰掉（不能再点第二颗）；模型回了话 ⇒ 点的那一颗留勾，别的点不动、不再发。
    @Test func answeringGreysTheRowAndTicksTheTappedChip() async throws {
        let w = try grantedWorld([Self.ask(), ScriptedAssistantTransport.text("上周吃饭花得最多。")])
        let first = await w.say(Self.toolSentence)
        let row = try #require(first.lastPicks, "前提：问话那一排贴纸摆出来了")
        #expect(!row.isPast)
        #expect(row.took == nil)
        #expect(w7Tap(row, "吃饭", w.actions), "还挂着的问题：贴纸点得动")
        #expect(row.isPast, "点了一颗，整排应马上灰掉")
        await w7Wait { w.chat.turns.count == 2 }
        await w.settle()
        let reply = w.chat.turns.last?.say?.text
        #expect(reply == "上周吃饭花得最多。")
        #expect(row.took == "吃饭", "答到了：点的那一颗应留勾")
        #expect(!w7Tap(row, "咖啡", w.actions), "答过了：另一颗应点不动")
        await w.settle()
        #expect(w.transport.requests.count == 2, "点灰了的贴纸又发了一句")
        #expect(w.chat.turns.count == 2)
    }

    /// 勾在模型对这个回答有了回应的那一刻就打上：回答之后模型摆了一张卡、卡还等着你按（这一句还没办完）的时候，那一颗已经带勾了。
    /// （界面冒烟 C4 的树上看到的：改之前这时那一排是灰的、没有勾，要等按完卡、这一句办完才补上。）
    @Test func theTickComesAsSoonAsTheModelRepliesEvenWhileACardWaits() async throws {
        let w = try grantedWorld([
            Self.ask("q1", ["午饭 £12", "晚饭 £24"]),
            ScriptedAssistantTransport.toolUse([(id: "p1", name: "propose_receipt", input: ["amount": .number(4.6), "merchant": "Pret", "shop": "咖啡"])]),
            ScriptedAssistantTransport.text("记好了。"),
        ])
        let first = await w.say(Self.toolSentence)
        let row = try #require(first.lastPicks)
        #expect(w7Tap(row, "晚饭 £24", w.actions))
        await w7Wait { w.chat.turns.count == 2 && w.chat.turns.last?.draftCard != nil }
        let card = w.chat.turns.last?.draftCard
        #expect(card != nil, "前提：回答之后模型摆了一张草稿卡、停在卡上")
        #expect(row.took == "晚饭 £24", "卡还等着按：那一颗应已经带勾")
        // 收尾：让那张卡回 awaiting_user（卡留着），等这一句落定。
        w.services.previews.yieldWaiting()
        await w.settle()
        #expect(row.took == "晚饭 £24")
    }

    /// 换了话题（另说的一句交给工具循环）：那一排灰掉，哪一颗都不带勾；之后点不动。
    @Test func changingTheSubjectGreysTheRowWithoutATick() async throws {
        let w = try grantedWorld([Self.ask(), ScriptedAssistantTransport.text("这个月一共 £640。")])
        let first = await w.say(Self.toolSentence)
        let row = try #require(first.lastPicks)
        await w.say("这个月一共花了多少？")
        #expect(row.isPast, "换了话题：那一排应灰掉")
        #expect(row.took == nil, "没答：哪一颗都不该带勾")
        #expect(!w7Tap(row, "吃饭", w.actions), "灰了的贴纸应点不动")
        await w.settle()
        #expect(w.transport.requests.count == 2, "点灰了的贴纸又发了一句")
        #expect(w.chat.turns.count == 2)
    }

    /// 换了话题、那一句由规则答（钱庄的原样问句 —— App 印出来的那一句，用户 11-14 定；不经工具循环）：一样灰掉。
    @Test func aQuestionTheRulesAnswerAlsoGreysTheRow() async throws {
        let w = try grantedWorld([Self.ask()], cloud: F5SpyModel())
        let first = await w.say(Self.toolSentence)
        let row = try #require(first.lastPicks)
        let bank = await w.say("谁还欠我钱")
        #expect(bank.answerCard != nil, "前提：钱庄那一问由规则答")
        #expect(w.transport.requests.count == 1)
        #expect(row.isPast, "规则答的那一句也是换了话题：那一排应灰掉")
        #expect(row.took == nil)
    }

    /// 那一轮没发成（回答那一发连不上）：灰着、不带勾；点「再试一次」答到了 ⇒ 补上勾。
    @Test func anAnswerThatDidNotGetThroughGreysWithoutATickAndTheRetryTicks() async throws {
        let w = try grantedWorld([Self.ask(), .fail(.offline), ScriptedAssistantTransport.text("上周吃饭花得最多。")])
        let first = await w.say(Self.toolSentence)
        let row = try #require(first.lastPicks)
        #expect(w7Tap(row, "吃饭", w.actions))
        await w7Wait { w.chat.turns.count == 2 }
        await w.settle()
        let answer = try #require(w.chat.turns.last)
        #expect(answer.hasRetry, "前提：回答那一发连不上，落「再试一次」")
        #expect(row.isPast, "那一轮没发成：那一排应灰着")
        #expect(row.took == nil, "没发成：不该带勾")
        #expect(!w7Tap(row, "咖啡", w.actions))
        await w.settle()
        #expect(w.transport.requests.count == 2)
        await w.conversation.retry("吃饭", router: w.router, context: w.context)
        await w.settle()
        let reply = answer.say?.text
        #expect(reply == "上周吃饭花得最多。")
        #expect(row.took == "吃饭", "「再试一次」答到了：那一颗应补上勾")
    }

    /// 过了 5 分钟（这一段闲置、问题不再挂着）：点一下不发、整排灰掉，不带勾。
    @Test func aChipTappedAfterFiveIdleMinutesGreysAndSendsNothing() async throws {
        let w = try W7World(steps: [.step(Self.ask())])
        let first = await w.say(Self.toolSentence)
        let row = try #require(first.lastPicks)
        w.now.advance(AssistantLimits.segmentIdle + 1)
        #expect(!w7Tap(row, "吃饭", w.actions), "过了 5 分钟：问题已经不挂着了，点了不该发")
        #expect(row.isPast)
        #expect(row.took == nil)
        await w.settle()
        #expect(w.transport.requests.count == 1)
        #expect(w.chat.turns.count == 1)
    }

    /// 关掉联网（这一段整个作废）：还挂着的那个问题的贴纸灰掉。
    @Test func turningOffOnlineGreysAnOpenQuestion() async throws {
        let w = try grantedWorld([Self.ask()])
        let first = await w.say(Self.toolSentence)
        let row = try #require(first.lastPicks)
        w.consent.value = .declined
        w.conversation.consentChanged()
        #expect(row.isPast, "联网关了：问题作废，那一排应灰掉")
        #expect(row.took == nil)
    }

    /// 回答之后模型接着又问了一句：旧的一排带勾灰着，新的一排照旧能点。
    @Test func aFollowUpQuestionGetsItsOwnLiveRow() async throws {
        let w = try grantedWorld([Self.ask(), Self.ask("q2", ["本周", "上周"])])
        let first = await w.say(Self.toolSentence)
        let q1 = try #require(first.lastPicks)
        #expect(w7Tap(q1, "吃饭", w.actions))
        await w7Wait { w.chat.turns.count == 2 }
        await w.settle()
        let second = try #require(w.chat.turns.last)
        let q2 = try #require(second.lastPicks, "前提：接着问的那一排摆出来了")
        #expect(second.chipTitles == ["本周", "上周"])
        #expect(q1.took == "吃饭")
        #expect(!q2.isPast, "接着问的那一排应照旧能点")
        let open = q2.isAnswerable?() ?? false
        #expect(open)
    }

    /// 别的贴纸（「再试一次」）不是追问那一排：不接「还挂不挂着」，点了照常发、不变灰。
    @Test func theRetryChipIsNotAChoiceAndNeverGreys() async throws {
        let w = try grantedWorld([.fail(.offline), ScriptedAssistantTransport.text("上周吃饭花得最多。")])
        let first = await w.say(Self.toolSentence)
        let row = try #require(first.retryPicks, "前提：连不上，落「再试一次」")
        #expect(row.isAnswerable == nil)
        let retry = try #require(row.items.first)
        #expect(row.tap(retry, actions: w.actions))
        #expect(!row.isPast)
        await w7Wait { first.say?.text == "上周吃饭花得最多。" }
        await w.settle()
        let reply = first.say?.text
        #expect(reply == "上周吃饭花得最多。")
    }

    /// 稿图 172 那一屏（`MockupScreensAIW7.prepare172`）：五轮；第一排答过了（点的那一颗带勾，下一轮你说的就是它）、
    /// 第二排换了话题（灰、没勾）、最后一排还挂着（能点）；「这个月咖啡」那句的数从库里算。
    @Test func mockup172HasATickedRowAGreyRowAndALiveRow() throws {
        let lang = MockupFixture.defaultLang
        let w = try KeeperWorld(lang: lang)
        KeeperChat.shared.reset()
        let hid = KeeperHomeChrome.hidesSubtitle
        defer { KeeperChat.shared.reset(); KeeperHomeChrome.hidesSubtitle = hid }
        KeeperHomeChrome.hidesSubtitle = false
        MockupScreensAIW7.prepare172(AppRouter(channel: .street), w.context)
        #expect(KeeperHomeChrome.hidesSubtitle, "稿图 172 是 `chat(…, { sub: '' })`：页眉不印副标题")
        let turns = KeeperChat.shared.turns
        #expect(turns.count == 5)
        guard turns.count == 5, let first = turns[0].lastPicks, let second = turns[2].lastPicks, let live = turns[4].lastPicks else {
            Issue.record("172 的几轮不对")
            return
        }
        #expect(first.items.count == 2, "今天两张星巴克")
        #expect(first.isPast)
        let took = try #require(first.took)
        #expect(first.items.map(\.title).contains(took))
        #expect(turns[1].said == took, "点的那一颗 = 下一轮你说的那句")
        #expect(turns[1].say == nil)
        #expect(turns[1].blocks.isEmpty)
        #expect(second.isPast)
        #expect(second.took == nil)
        #expect(!live.isPast)
        #expect(live.isAnswerable == nil)
        #expect(live.items.map(\.title) == [L("买买", "Shopping", lang), L("日用", "Grocery", lang), L("其他", "Other", lang)])
        let coffee = turns[3].say?.text ?? ""
        #expect(coffee.hasPrefix(L("这个月咖啡 £", "Coffee this month is £", lang)))
        #expect(turns.allSatisfy { !$0.scrollsIntoView })
    }

    // MARK: - W1a 留的一句：「再试一次」「回答 ask_choice」直接进工具循环时，引擎的「上一问」同样作废

    /// 工具循环问了一句 → 用户先问了钱庄（规则答，引擎记下「上一问」）→ 回头点了工具循环那颗贴纸（工具循环答）→「上个月呢」
    /// 接的是最近那一问（工具循环的），⛔ 不再答「别人欠我 · 10 月」。
    @Test func tappingAnOlderChoiceForgetsTheEnginesLastQuestion() async throws {
        let w = try grantedWorld([Self.ask(), ScriptedAssistantTransport.text("上周吃饭花得最多。"),
                                  ScriptedAssistantTransport.text("上个月也是吃饭最多。")], cloud: F5SpyModel())
        await w.say(Self.toolSentence)
        let bank = await w.say("谁还欠我钱")                          // 钱庄的原样问句：规则答
        #expect(bank.answerCard != nil, "前提：钱庄那一问由规则答")
        #expect(w.transport.requests.count == 1)
        await w.say("吃饭")                                                // 回头点了工具循环那颗贴纸
        #expect(w.transport.requests.count == 2)
        let follow = await w.say("上个月呢")
        #expect(w.transport.requests.map(\.route) == [.tools, .tools, .tools], "「上个月呢」接到了更早那一问（引擎的钱庄答案）上")
        #expect(follow.answerCard == nil)
        #expect(follow.say?.text == "上个月也是吃饭最多。")
    }

    /// 同上，走的是「再试一次」续上尾巴那一支：工具循环一句没办完（第二发连不上）→ 用户问了钱庄（规则答）→ 回头点「再试一次」续上 →
    /// 「上个月呢」接工具循环那一问。
    @Test func aResumedRetryForgetsTheEnginesLastQuestion() async throws {
        let w = try grantedWorld([
            ScriptedAssistantTransport.toolUse([(id: "s1", name: "get_spending", input: ["period": "last_week", "group_by": "shop"])]),
            .fail(.offline),
            ScriptedAssistantTransport.text("上周吃饭花得最多。"),
            ScriptedAssistantTransport.text("上个月也是吃饭最多。"),
        ], cloud: F5SpyModel())
        let first = await w.say(Self.toolSentence)
        #expect(first.hasRetry, "前提：第二发连不上，落「再试一次」")
        let bank = await w.say("谁还欠我钱")
        #expect(bank.answerCard != nil)
        await w.conversation.retry(Self.toolSentence, router: w.router, context: w.context)
        await w.settle()
        #expect(first.say?.text == "上周吃饭花得最多。", "前提：「再试一次」续上了")
        let follow = await w.say("上个月呢")
        #expect(w.transport.requests.map(\.route) == [.tools, .tools, .tools, .tools], "「上个月呢」接到了更早那一问（引擎的钱庄答案）上")
        #expect(follow.say?.text == "上个月也是吃饭最多。")
    }

    // MARK: - B12 第一条 · 同一步里两张卡，摆着的时候关掉联网：卡都留着，不再发请求
    // W18（RULINGS H5-112）改：两张卡一次全摆出来（改前第二张要等第一张了结才摆，这条原来钉的是「关掉之后第二张不再摆」）。
    // 现在钉：两张都在、都还能按；关掉之后一个请求都不再发；落「停下了」那一句（还有卡摆着的那种）。

    @Test func withdrawingWhileTwoCardsWaitKeepsBothAndSendsNothing() async throws {
        let w = try grantedWorld([
            ScriptedAssistantTransport.toolUse([
                (id: "a", name: "propose_receipt", input: ["amount": .number(4.6), "merchant": "Pret", "shop": "咖啡"]),
                (id: "b", name: "propose_budget", input: ["scope": "shop_limit", "shop": "咖啡", "amount": 150]),
            ]),
            ScriptedAssistantTransport.text("不该发出去。"),
        ], cloud: F5SpyModel(route: .outOfScope))
        let before = w.digest
        let turn = await w.submitOnly("帮我看看这个")                     // 两张一起摆出来，停在卡上
        let first = try #require(turn.draftCard, "前提：草稿卡摆出来了")
        let second = try #require(turn.confirmCard, "W18：确认小票和草稿卡一起摆出来")
        w.consent.value = .declined                                        // 这时用户在设置里把联网关了
        w.conversation.consentChanged()
        await w.settle()
        #expect(w.transport.requests.count == 1, "关掉之后又发了请求")
        #expect(first.state == .pending, "卡留着，照样能按")
        #expect(second.state == .pending)
        #expect(turn.say?.text == KeeperConversationCopy.withdrawn(hasPendingCard: true, "zh-Hans"))
        #expect(w.digest == before)
    }

    // MARK: - B12 第二条 · 已经联网时点「让掌柜联网」：押着的那一句在那一轮上重办

    @Test func turnOnWhenAlreadyOnlineRerunsTheHeldSentence() async throws {
        AssistantConsentStore.reset(); SettingsConsentToggle.reset()
        defer { AssistantConsentStore.reset(); SettingsConsentToggle.reset() }
        let w = try F5World(consent: .declined, deviceReady: true, steps: [ScriptedAssistantTransport.text("因为这个月吃饭多了。")],
                            cloud: F5SpyModel(route: .outOfScope))
        w.conversation.entitledReader = { true }
        let turn = await w.say("为什么这个月比上个月多")
        let block = try #require(turn.needsCloudBlock, "前提：没联网时这句落「要联网」+ 钮")
        w.consent.value = .granted                                         // 之后在设置里开了联网（同意了、订着）
        w7TapTurnOn(block, w.actions)                                      // 回头点会话流里那颗「让掌柜联网」
        for _ in 0..<50 where w.transport.requests.isEmpty || turn.isThinking { await Task.yield(); await w.settle() }
        #expect(w.transport.requests.count == 1, "已经联网了：点「让掌柜联网」没反应，押着的那句也没重办")
        #expect(turn.needsCloudBlock == nil)
        #expect(turn.consentCard == nil, "已经同意过：不再摆同意卡")
        #expect(turn.say?.text == "因为这个月吃饭多了。")
        #expect(w.chat.turns.count == 1, "不多出一轮")
    }

    // MARK: - B12 第三条 · 两颗「让掌柜联网」：点旧的那颗，作用在旧的那一句上

    @Test func theOlderTurnOnButtonActsOnItsOwnSentence() async throws {
        AssistantConsentStore.reset(); SettingsConsentToggle.reset()
        defer { AssistantConsentStore.reset(); SettingsConsentToggle.reset() }
        let w = try F5World(consent: .declined, deviceReady: true, steps: [], cloud: F5SpyModel(route: .outOfScope))
        w.conversation.entitledReader = { true }
        let older = await w.say("为什么这个月比上个月多")
        let newer = await w.say("为什么上周比这周多")
        let olderBlock = try #require(older.needsCloudBlock, "前提：两句都落「要联网」+ 钮")
        #expect(newer.needsCloudBlock != nil)
        w7TapTurnOn(olderBlock, w.actions)                                 // 点的是旧的那一颗
        #expect(older.consentCard?.heldUtterance == "为什么这个月比上个月多", "点旧的那颗，同意卡却摆到了最新那一句上")
        #expect(older.needsCloudBlock == nil)
        #expect(newer.consentCard == nil)
        #expect(newer.needsCloudBlock != nil, "新的那一颗应原样留着")
    }
}
