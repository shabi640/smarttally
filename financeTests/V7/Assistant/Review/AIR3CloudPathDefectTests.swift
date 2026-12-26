//
//  AIR3CloudPathDefectTests.swift
//  financeTests · v7 AI 接口批 · 对抗复审 R3：云端那条路上**现在会失败、修好后会通过**的四条
//
//  每条是一个具体的失败场景（详见 docs/v7/ai/R3-FINDINGS.md 同号的那一条）：
//    R3-01  撤回联网同意之后，正在办的那一句还在往外发（工具循环不看同意）。
//    R3-03  `ask_choice` 的贴纸点下去，没回到工具循环，而是被当成全新的一句交给规则 / 抽取（可能摆出一张新的草稿卡）。
//    R3-04  转发服务回 4xx（请求本身不被接受）之后这一段历史原样留着，「再试一次」和后面每一句都带着同一份历史再败。
//    R3-05  模型写的 `tool_use.input` 里的数字回传时被截成 4 位小数（「历史原样回传」不成立）。
//  全部用脚本化假传输；⛔ 不连网、不出现任何 key、不跑真模型。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial)
@MainActor
struct AIR3CloudPathDefectTests {

    // MARK: R3-01 撤回同意之后不许再发

    /// 场景：同意联网 → 说一句，掌柜升级到工具循环 → 模型调 `find_receipts` → 就在这时用户在设置里把联网关了
    /// （设置页写同一格同意、发 `settingsChanged`，会话编排收到后调 `consentChanged()`）。
    /// 期望：从这一刻起一个请求都不再发 —— 尤其不把刚查到的小票（商家、金额、日期）作为 `tool_result` 发出去。
    @Test func nothingIsSentAfterConsentIsWithdrawnMidTurn() async throws {
        let hook = AIR3Hook()
        let registry = AssistantToolRegistry(tools: [AIR3HookTool(name: .findReceipts, hook: hook)])
        let w = try F5World(consent: .granted, steps: [
            ScriptedAssistantTransport.toolUse([(id: "r1", name: "find_receipts", input: ["merchant": "Maple"])]),
            ScriptedAssistantTransport.text("找到一张。"),
        ], cloud: F5SpyModel(route: .outOfScope), registry: registry)
        var sentAtWithdrawal = -1
        hook.onCall = {
            sentAtWithdrawal = w.transport.requests.count
            w.consent.value = .declined            // 设置页那一行开关
            w.conversation.consentChanged()        // `listenForConsentChanges` 收到 settingsChanged 之后调的就是它
        }
        _ = await w.say("帮我看看这个")
        #expect(hook.calls == 1)
        #expect(sentAtWithdrawal == 1)
        let sentAfterWithdrawal = w.transport.requests.count - sentAtWithdrawal
        #expect(sentAfterWithdrawal == 0, "撤回同意之后还发了请求（带着刚查到的小票）")
    }

    // MARK: R3-03 ask_choice 的回答要回到问它的那一段

    /// 场景：工具循环里模型拿不准是哪一笔，调 `ask_choice` 摆了两颗贴纸；用户点了其中一颗。
    /// 贴纸的去向是 `.say(字)`，会话编排把它当成全新的一句：先过规则 / 云端抽取（这里钉成「记一笔」，
    /// 真的 `ClaudeKeeperModel` 对「枫叶咖啡 32」给的就是它）—— 掌柜引擎办成了就不升级，工具循环永远收不到这个回答。
    /// 期望：这一句进工具循环，user 消息开头是 `ask_choice` 的 `tool_result`，后面跟着用户点的字。
    @Test func tappedChoiceGoesBackToTheToolLoop() async throws {
        let spy = F5SpyModel(route: .outOfScope)
        let w = try F5World(consent: .granted, steps: [
            ScriptedAssistantTransport.toolUse([(id: "q1", name: "ask_choice", input: ["question": "哪一笔？", "options": ["枫叶咖啡 32", "街角面馆 18"]])]),
            ScriptedAssistantTransport.text("好，是 32 的那一笔。"),
        ], cloud: spy)
        let asked = await w.say("帮我看看这个")
        var chipTarget: KeeperLinkTarget?
        for block in asked.blocks {
            if case .picks(let picks) = block { chipTarget = picks.items.first?.target }
        }
        #expect(chipTarget == .say("枫叶咖啡 32"))
        #expect(w.transport.requests.count == 1)
        #expect(w.conversation.toolLoop.segment.carry.count == 1)

        spy.route = .verb(.log)                     // 云端抽取对「枫叶咖啡 32」的那一票
        let answered = await w.say("枫叶咖啡 32")      // = 点那颗贴纸（`perform(.say)` → `submit`）
        let requests = w.transport.requests
        #expect(requests.count == 2, "点了贴纸，工具循环没有收到这个回答")
        let last = requests.count == 2 ? requests[1] : nil
        #expect(last?.route == .tools)
        #expect(AIR3.types(last?.messages.last).first == "tool_result")
        #expect(answered.draftCard == nil, "回答追问的那颗贴纸被当成了新的一笔，摆出了草稿卡")
        #expect(w.conversation.toolLoop.segment.carry.isEmpty)
    }

    // MARK: R3-04 4xx 之后别带着同一份历史再败

    /// 场景：第二轮请求被转发服务以 400 拒收（`field_not_allowed` / `block_not_allowed` / `invalid_request` 这类：
    /// 历史里有一块它不收的东西，比如上游给 `tool_use` 带了 `caller`）。`RelayWire.error` 把它们映射成 `.server(status: 400)`。
    /// 这一轮落到「现在连不上」+「再试一次」；但那份历史原样留在这一段里，重试和后面的每一句都带着它，必然再 400。
    /// 期望：4xx（请求本身不被接受）之后新开一段，下一次请求不再带那份历史。
    @Test func aRejectedHistoryIsNotResentOnTheNextTurn() async throws {
        let world = try AIF4World([
            ScriptedAssistantTransport.toolUse([(id: "t1", name: "get_overview", input: [:])]),
            .fail(.server(status: 400)),
            ScriptedAssistantTransport.text("这个月花了 £640。"),
        ], tools: { log in [AIF4FakeTool(name: .getOverview, log: log)] })
        let first = await world.run("这个月怎么样")
        #expect(first == .offline(.server(status: 400)))
        let rejectedSegment = world.loop.conversationID

        let second = await world.run("这个月怎么样")          // 「再试一次」/ 下一句
        #expect(second == .said("这个月花了 £640。"))
        let retry = world.requests.count == 3 ? world.requests[2] : nil
        #expect(retry != nil)
        let retryConversation = retry?.conversationId ?? ""
        #expect(retryConversation != rejectedSegment, "被 400 拒收的那一段还在接着用")
        let resentMessages = retry?.messages.count ?? 0
        #expect(resentMessages == 1, "被拒收的历史又原样发了一遍")
    }

    // MARK: R3-05 模型写的数字回传时不能变

    /// 场景：模型在 `tool_use.input` 里写了一个多于 4 位小数的数（汇率、三个人分 100 的 33.333333、很小的数）。
    /// `AssistantJSON.rendered()` 把非整数一律四舍五入到 4 位小数 —— 这是给 App 自己拼的东西定的规范写法，
    /// 但 assistant 消息是「上游的原话」，协议 §8.4 第 1 条要求原样带回。
    @Test(arguments: [("0.123456", 0.123456), ("33.333333", 33.333333), ("0.00000015", 0.00000015), ("12.34567", 12.34567)])
    func modelWrittenNumbersSurviveTheEcho(_ literal: String, _ value: Double) throws {
        let raw = AIR3.upstream(content: """
            [{"type":"tool_use","id":"toolu_1","name":"propose_receipt","input":{"amount":\(literal),"merchant":"Maple Cafe"}}]
            """, stop: "tool_use")
        let response = try RelayWire.response(from: Data(raw.utf8))
        let echoed = AssistantSegment.assistantMessage(response.content).renderedData()
        let object = try JSONSerialization.jsonObject(with: echoed) as? [String: Any]
        let block = (object?["content"] as? [Any])?.first as? [String: Any]
        let input = block?["input"] as? [String: Any]
        let amount = (input?["amount"] as? NSNumber)?.doubleValue ?? .nan
        #expect(amount == value, "回传的 tool_use.input 里数字变了")
    }
}
