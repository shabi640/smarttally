//
//  W9EvalTests.swift
//  financeTests · v7 AI 接口批 · 第四轮 W9：评测入口（审查清单 F1）
//
//  一道三步的题（说一句 → 回答 ask_choice → 按草稿卡的「付款」）从任务 JSON 走到结果 JSON，逐栏断言；外加：
//  直接交工具循环的一题（题末停在卡上 ⇒ 驱动当作用户走开）、掌柜引擎那条路摆的答案卡进 `presented[]`、「改一下」之后 `final` 是最终值、
//  评测出口多出来的用量与 `via`、写错的题回一行错而不是抛、一个任务文件一题一行。
//  上游一律是任务里带的脚本（`upstream_script`，形状同 `ST_DEBUG_ASSISTANT_SCRIPT`）—— ⛔ 不连网、不跑真 Claude、不出现任何 key（RULINGS A8）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial)
@MainActor
struct W9EvalTests {

    // MARK: - 题

    /// 草稿里那道三步的题（W9-NOTES 的「任务文件例子」逐字就是它）。用量是编的（脚本化上游），不是量出来的数。
    static let threeStep = #"""
    {"id": "w9-three-step", "now": "2026-11-24T12:30", "lang": "zh-Hans", "consent": "granted", "subscribed": true,
     "steps": [
       {"say": "上周三午饭 12"},
       {"choose": "吃饭"},
       {"press": "pay"}
     ],
     "upstream_script": [
       {"route": "tools", "message": {"role": "assistant", "stop_reason": "tool_use",
         "content": [{"type": "thinking", "thinking": "", "signature": "c2ln"},
                     {"type": "tool_use", "id": "toolu_1", "name": "ask_choice",
                      "input": {"question": "记到哪家店？", "options": ["吃饭", "咖啡"]}}],
         "usage": {"input_tokens": 300, "cache_read_input_tokens": 1000, "cache_creation_input_tokens": 0, "output_tokens": 50}}},
       {"route": "tools", "message": {"role": "assistant", "stop_reason": "tool_use",
         "content": [{"type": "tool_use", "id": "toolu_2", "name": "propose_receipt",
                      "input": {"amount": 12, "merchant": "午饭", "shop": "吃饭", "date": "2026-11-18"}}],
         "usage": {"input_tokens": 40, "cache_read_input_tokens": 1300, "cache_creation_input_tokens": 0, "output_tokens": 30}}},
       {"route": "tools", "message": {"role": "assistant", "stop_reason": "end_turn",
         "content": [{"type": "text", "text": "记好了，上周三午饭 £12.00，在吃饭铺。"}],
         "usage": {"input_tokens": 60, "cache_read_input_tokens": 1340, "cache_creation_input_tokens": 0, "output_tokens": 20}}}
     ]}
    """#

    private func run(_ text: String) async throws -> AssistantJSON {
        let json = try AssistantJSON.parse(text)
        return await KeeperHeadlessEval.run(json, upstream: .script)
    }

    private func steps(_ line: AssistantJSON) -> [AssistantJSON] { line["steps"]?.arrayValue ?? [] }

    // MARK: - 三步

    @Test func threeStepTaskReportsEveryColumn() async throws {
        let line = try await run(Self.threeStep)
        // 整题
        #expect(line["id"]?.stringValue == "w9-three-step")
        #expect(line["harness_ok"]?.boolValue == true)
        #expect(line["errors"]?.arrayValue?.isEmpty == true)
        #expect(line["script"]?["taken"]?.intValue == 3)
        #expect(line["script"]?["left"]?.intValue == 0)
        #expect(line["script"]?["mismatch"]?.intValue == 0)
        #expect(line["config"]?["route"]?.stringValue == "app")
        #expect(line["config"]?["now"]?.stringValue == "2026-11-24T12:30:00")
        #expect(line["config"]?["home_currency"]?.stringValue == "GBP")
        let s = steps(line)
        #expect(s.count == 3)                                    // 没停在卡上 ⇒ 驱动没加「走开」那一步
        guard s.count == 3 else { return }

        // —— 第 1 步：说一句 → 闸放手（「上周三」是别的日子）→ 工具循环 → ask_choice
        let s0 = s[0]
        #expect(s0["kind"]?.stringValue == "say")
        #expect(s0["do"]?["say"]?.stringValue == "上周三午饭 12")
        #expect(s0["at"]?.stringValue == "2026-11-24 12:30")
        #expect(s0["route"]?["brain"]?.stringValue == "cloud")
        #expect(s0["route"]?["decision"]?.stringValue == "tools")
        #expect(s0["route"]?["reason"]?.stringValue == "date")
        #expect(s0["route"]?["path"]?.stringValue == "tools")
        #expect(s0["route"]?["requests"] == ["tools"])
        #expect(s0["route"]?["gate_mismatch"] == nil)
        #expect(s0["route"]?["context_header"]?["now"]?.stringValue == "2026-11-24T12:30")
        #expect(s0["route"]?["context_header"]?["lang"]?.stringValue == "zh")
        let c0 = s0["model_calls"]?.arrayValue ?? []
        #expect(c0.count == 1)
        #expect(c0.first?["route"]?.stringValue == "tools")
        #expect(c0.first?["stop_reason"]?.stringValue == "tool_use")
        #expect(c0.first?["tool_uses"] == ["ask_choice"])
        #expect(c0.first?["usage"]?["input_tokens"]?.intValue == 300)
        #expect(c0.first?["usage"]?["cache_read_input_tokens"]?.intValue == 1000)
        #expect(c0.first?["usage"]?["output_tokens"]?.intValue == 50)
        #expect(c0.first?["ms"]?.intValue != nil)
        let t0 = s0["tool_calls"]?.arrayValue ?? []
        #expect(t0.count == 1)
        #expect(t0.first?["name"]?.stringValue == "ask_choice")
        #expect(t0.first?["input"]?["options"] == ["吃饭", "咖啡"])
        #expect(t0.first?["result"] == ["shown": true])
        #expect(t0.first?["delivered"]?.boolValue == true)     // 下一句（第 2 步）开头才送到模型
        let p0 = s0["presented"]?.arrayValue ?? []
        #expect(p0.count == 1)
        #expect(p0.first?["tool"]?.stringValue == "ask_choice")
        #expect(p0.first?["view"]?.stringValue == "choice")
        #expect(p0.first?["surface"]?.stringValue == "chat")
        #expect(p0.first?["via"]?.stringValue == "tools")
        #expect(s0["previews"]?.arrayValue?.isEmpty == true)
        #expect(s0["ledger"] == [:])                             // 一行没写
        #expect(s0["usage"]?["input_tokens"]?.intValue == 300)
        #expect(s0["parked"] == nil)
        #expect(s0["errors"]?.arrayValue?.isEmpty == true)
        let turn0 = s0["turns"]?.arrayValue?.first
        #expect(turn0?["said"]?.stringValue == "上周三午饭 12")
        #expect(turn0?["say"]?.stringValue == "记到哪家店？")
        #expect(turn0?["blocks"]?.arrayValue?.first?["block"]?.stringValue == "picks")
        #expect(turn0?["blocks"]?.arrayValue?.first?["chips"] == ["吃饭", "咖啡"])

        // —— 第 2 步：点贴纸「吃饭」→ 直接回到同一段工具循环 → propose_receipt 摆草稿卡、停在卡上
        let s1 = s[1]
        #expect(s1["kind"]?.stringValue == "choose")
        #expect(s1["chose"]?.stringValue == "吃饭")
        #expect(s1["route"]?["decision"]?.stringValue == "tools")
        #expect(s1["route"]?["reason"]?.stringValue == "choice_answer")
        #expect(s1["route"]?["path"]?.stringValue == "tools")
        let c1 = s1["model_calls"]?.arrayValue ?? []
        #expect(c1.count == 1)
        #expect(c1.first?["tool_uses"] == ["propose_receipt"])
        let t1 = s1["tool_calls"]?.arrayValue ?? []
        #expect(t1.first?["name"]?.stringValue == "propose_receipt")
        #expect(t1.first?["input"]?["amount"]?.intValue == 12)
        #expect(t1.first?["result"]?["status"]?.stringValue == "applied")   // 第 3 步按了之后才回来，`finish` 补上
        #expect(t1.first?["result"]?["receipt"]?["merchant"]?.stringValue == "午饭")
        let pv1 = s1["previews"]?.arrayValue ?? []
        #expect(pv1.count == 1)
        #expect(pv1.first?["preview_id"]?.stringValue == "p_81")
        #expect(pv1.first?["tool"]?.stringValue == "propose_receipt")
        #expect(pv1.first?["status"]?.stringValue == "awaiting_user")
        #expect(pv1.first?["surface"]?.stringValue == "chat")
        #expect(pv1.first?["changed"]?["amount"]?.intValue == 12)
        #expect(pv1.first?["changed"]?["date"]?.stringValue == "2026-11-18")
        #expect(pv1.first?["card"]?["block"]?.stringValue == "draft")
        #expect(pv1.first?["card"]?["state"]?.stringValue == "pending")
        #expect(pv1.first?["card"]?["shop"]?.stringValue == "吃饭")
        #expect(pv1.first?["card"]?["merchant"]?.stringValue == "午饭")
        #expect(s1["parked"]?["preview_id"]?.stringValue == "p_81")
        #expect(s1["parked"]?["card"]?.stringValue == "draft")
        #expect(s1["ledger"] == [:])                             // 摆卡不写库
        #expect(s1["presented"]?.arrayValue?.isEmpty == true)

        // —— 第 3 步：按「付款」→ 写库 → 模型写完那一句
        let s2 = s[2]
        #expect(s2["kind"]?.stringValue == "press")
        #expect(s2["pressed"]?["preview_id"]?.stringValue == "p_81")
        #expect(s2["pressed"]?["card"]?.stringValue == "draft")
        #expect(s2["pressed"]?["button"]?.stringValue == "approve")
        let c2 = s2["model_calls"]?.arrayValue ?? []
        #expect(c2.count == 1)
        #expect(c2.first?["stop_reason"]?.stringValue == "end_turn")
        #expect(c2.first?["text"]?.stringValue == "记好了，上周三午饭 £12.00，在吃饭铺。")
        let pv2 = s2["previews"]?.arrayValue ?? []
        #expect(pv2.first?["status"]?.stringValue == "applied")
        #expect(pv2.first?["status_before"]?.stringValue == "awaiting_user")
        #expect(pv2.first?["final"]?["receipt"]?["amount"]?.intValue == 12)
        #expect(pv2.first?["final"]?["receipt"]?["date"]?.stringValue == "2026-11-18")
        #expect(pv2.first?["record_id"]?.stringValue?.hasPrefix("r_") == true)
        #expect(pv2.first?["card"]?["state"]?.stringValue == "applied")
        let inserted = s2["ledger"]?["inserted"]?.arrayValue ?? []
        let tx = inserted.first { $0["type"]?.stringValue == "Transaction" }
        #expect(tx?["row"]?["merchant"]?.stringValue == "午饭")
        #expect(tx?["row"]?["amount"]?.intValue == 12)
        #expect(tx?["row"]?["category"]?.stringValue == "Food")
        #expect(tx?["row"]?["date"]?.stringValue?.hasPrefix("2026-11-18") == true)
        #expect(inserted.contains { $0["type"]?.stringValue == "ChangeRecord" })
        #expect(s2["ledger"]?["deleted"] == nil)
        let turnsChanged = s2["turns"]?.arrayValue ?? []
        #expect(turnsChanged.contains { $0["say"]?.stringValue == "记好了，上周三午饭 £12.00，在吃饭铺。" && $0["new"]?.boolValue == false })
        #expect(s2["parked"] == nil)

        // —— 整题的出口（规格 §8.1 的四条 + W9 加的用量）
        let snapshot = line["final"]?["snapshot"]?["assistant"]
        #expect(snapshot?["model_calls"]?.intValue == 3)
        #expect(snapshot?["presented"]?.arrayValue?.count == 1)
        #expect(snapshot?["previews"]?.arrayValue?.first?["status"]?.stringValue == "applied")
        #expect(snapshot?["previews"]?.arrayValue?.first?["final"]?["receipt"]?["amount"]?.intValue == 12)
        #expect(snapshot?["usage"]?["input_tokens"]?.intValue == 400)
        #expect(snapshot?["usage"]?["output_tokens"]?.intValue == 100)
        let toolChars = snapshot?["tool_result_chars"]?.intValue ?? 0
        #expect(toolChars > 0)
        #expect(line["totals"]?["model_calls"]?.intValue == 3)
        #expect(line["totals"]?["usage"]?["cache_read_input_tokens"]?.intValue == 3640)
        let cards = line["final"]?["cards"]?.arrayValue ?? []
        #expect(cards.count == 1)
        #expect(cards.first?["state"]?.stringValue == "applied")
    }

    // MARK: - 直接交工具循环

    /// 「星巴克 32」照 App 会走规则 / 抽取；题里写 `route: tools` ⇒ 直接交工具循环。题末还停在卡上 ⇒ 驱动加一步「走开」（4 分钟到点）。
    @Test func forcedToolsRouteAndWalkAwayAtTheEnd() async throws {
        let line = try await run(#"""
        {"id": "w9-forced", "route": "tools", "steps": [{"say": "星巴克 32"}],
         "upstream_script": [
           {"route": "tools", "message": {"role": "assistant", "stop_reason": "tool_use",
             "content": [{"type": "tool_use", "id": "toolu_9", "name": "propose_receipt",
                          "input": {"amount": 32, "merchant": "星巴克", "shop": "咖啡"}}],
             "usage": {"input_tokens": 10, "output_tokens": 5}}},
           {"route": "tools", "message": {"role": "assistant", "stop_reason": "end_turn",
             "content": [{"type": "text", "text": "摆好了，你看一眼再按。"}], "usage": {"input_tokens": 10, "output_tokens": 5}}}
         ]}
        """#)
        #expect(line["harness_ok"]?.boolValue == true)
        let s = steps(line)
        #expect(s.count == 2)
        guard s.count == 2 else { return }
        #expect(s[0]["route"]?["reason"]?.stringValue == "forced")
        #expect(s[0]["route"]?["path"]?.stringValue == "tools")
        #expect(s[0]["loop_outcome"]?.stringValue == "said")
        #expect(s[0]["parked"]?["preview_id"]?.stringValue == "p_81")
        #expect(s[0]["tool_calls"]?.arrayValue?.first?["result"]?["status"]?.stringValue == "awaiting_user")
        #expect(s[1]["kind"]?.stringValue == "end")
        #expect(s[1]["do"] == ["end": "nudge"])
        #expect(s[1]["at"]?.stringValue == "2026-11-24 09:41")
        #expect(s[1]["clock_after"]?.stringValue == "2026-11-24 09:45")
        #expect(s[1]["model_calls"]?.arrayValue?.first?["text"]?.stringValue == "摆好了，你看一眼再按。")
        #expect(s[1]["ledger"] == [:])
        #expect(line["final"]?["cards"]?.arrayValue?.first?["state"]?.stringValue == "pending")
    }

    /// 卡片处理后的事件（清单 F1 第 1 条）：停在卡上 → 过 4 分钟（工具调用回 `awaiting_user`、模型说一句）→ 这时才按「付款」→
    /// 下一句话开头把「那张办成了」作为一行事件带给模型（`events_delivered`）。
    @Test func aLateTapComesBackAsAnEventOnTheNextSentence() async throws {
        let line = try await run(#"""
        {"id": "w9-late-tap", "route": "tools",
         "steps": [{"say": "星巴克 32"}, {"wait": "nudge"}, {"press": "pay"}, {"say": "记上了吗"}],
         "upstream_script": [
           {"route": "tools", "message": {"role": "assistant", "stop_reason": "tool_use",
             "content": [{"type": "tool_use", "id": "toolu_7", "name": "propose_receipt",
                          "input": {"amount": 32, "merchant": "星巴克", "shop": "咖啡"}}], "usage": {"input_tokens": 10, "output_tokens": 5}}},
           {"route": "tools", "message": {"role": "assistant", "stop_reason": "end_turn",
             "content": [{"type": "text", "text": "摆好了，你看一眼再按。"}], "usage": {"input_tokens": 10, "output_tokens": 5}}},
           {"route": "tools", "message": {"role": "assistant", "stop_reason": "end_turn",
             "content": [{"type": "text", "text": "记上了，星巴克 £32.00。"}], "usage": {"input_tokens": 10, "output_tokens": 5}}}
         ]}
        """#)
        #expect(line["harness_ok"]?.boolValue == true)
        let s = steps(line)
        guard s.count == 4 else {
            Issue.record("应当四步，实际 \(s.count) 步")
            return
        }
        #expect(s[0]["parked"]?["preview_id"]?.stringValue == "p_81")
        #expect(s[0]["tool_calls"]?.arrayValue?.first?["result"]?["status"]?.stringValue == "awaiting_user")
        #expect(s[1]["kind"]?.stringValue == "wait")
        #expect(s[1]["model_calls"]?.arrayValue?.first?["text"]?.stringValue == "摆好了，你看一眼再按。")
        #expect(s[1]["parked"] == nil)
        #expect(s[2]["model_calls"]?.arrayValue?.isEmpty == true)            // 工具调用早就回了：按下去不调模型
        #expect(s[2]["previews"]?.arrayValue?.first?["status"]?.stringValue == "applied")
        #expect((s[2]["ledger"]?["inserted"]?.arrayValue ?? []).contains { $0["type"]?.stringValue == "Transaction" })
        let event = s[3]["events_delivered"]?.arrayValue?.first
        #expect(event?["event"]?.stringValue == "preview_resolved")
        #expect(event?["preview_id"]?.stringValue == "p_81")
        #expect(event?["status"]?.stringValue == "applied")
        #expect(s[3]["model_calls"]?.arrayValue?.first?["text"]?.stringValue == "记上了，星巴克 £32.00。")
    }

    // MARK: - 掌柜引擎那条路

    /// 钱庄的原样问句联网时也留给规则（RULINGS H1-78；用户 11-14 定只留 App 印出来的那几句，所以这里问「谁还欠我钱」）：
    /// 答案卡是 `KeeperChatMapper` 摆的，原来不进 `presented[]`（清单 F1）。
    @Test func engineAnswerCardIsPresented() async throws {
        let line = try await run(#"{"id": "w9-engine-answer", "steps": [{"say": "谁还欠我钱"}]}"#)
        #expect(line["harness_ok"]?.boolValue == true)
        let s0 = steps(line).first
        #expect(s0?["route"]?["decision"]?.stringValue == "engine")
        #expect(s0?["route"]?["reason"]?.stringValue == "bank")
        #expect(s0?["route"]?["path"]?.stringValue == "rules")
        #expect(s0?["model_calls"]?.arrayValue?.isEmpty == true)
        let p = s0?["presented"]?.arrayValue ?? []
        #expect(p.count == 1)
        #expect(p.first?["tool"]?.stringValue == "keeper_engine")
        #expect(p.first?["view"]?.stringValue == "answer")
        #expect(p.first?["via"]?.stringValue == "engine")
        #expect(p.first?["big"]?.stringValue == "£286.00")                // 别人欠我的合计（阿明 £24 · 小周 £24 · 小李 £200 · 报销 £38）
        #expect(line["final"]?["snapshot"]?["assistant"]?["presented"]?.arrayValue?.count == 1)
        // 卡上那张欠条的短 id 是整本账里唯一的那种：稿图夹具的固定 UUID 只取 8 位会全撞成 `f1c70000`（第一版就撞了）。
        // W9b 起卡上的小票是 `{id, key?}`（种子里起了名字的行带 key）。
        let receipt = s0?["turns"]?.arrayValue?.first?["blocks"]?.arrayValue?.first?["receipts"]?.arrayValue?.first?["id"]?.stringValue ?? ""
        #expect(receipt.count > 8)
        #expect(MockupFixture.IDs.iouMing.uuidString.lowercased().replacingOccurrences(of: "-", with: "").hasPrefix(receipt))
    }

    /// 草稿卡点「改一下」改金额再付：`previews[].final` 是页上存下去的最终值（清单 F1：原来只有 `changed` 的提议值）。
    /// 第四轮 W14（RULINGS H4-104）：联网时「星巴克 32」不再走抽取 → 引擎出草稿，卡改由工具循环摆（`propose_receipt`）；按了之后模型再说一句。
    @Test func editOnTheDraftCardGivesTheFinalValue() async throws {
        let propose: AssistantJSON = ["role": "assistant", "stop_reason": "tool_use",
                                      "content": [["type": "tool_use", "id": "w14p", "name": "propose_receipt",
                                                   "input": ["amount": 32, "merchant": "星巴克", "shop": "咖啡"]]],
                                      "usage": ["input_tokens": 20, "output_tokens": 10]]
        let done: AssistantJSON = ["role": "assistant", "stop_reason": "end_turn",
                                   "content": [["type": "text", "text": "记好了。"]],
                                   "usage": ["input_tokens": 20, "output_tokens": 10]]
        let task: AssistantJSON = ["id": "w9-engine-edit",
                                   "steps": [["say": "星巴克 32"], ["press": "edit", "set": ["amount": 23]]],
                                   "upstream_script": [["route": "tools", "message": propose], ["route": "tools", "message": done]]]
        let line = await KeeperHeadlessEval.run(task, upstream: .script)
        #expect(line["harness_ok"]?.boolValue == true)
        let s = steps(line)
        guard s.count == 2 else {
            Issue.record("应当两步，实际 \(s.count) 步")
            return
        }
        #expect(s[0]["route"]?["reason"]?.stringValue == "notKept")      // W14：改前 plain / extract
        #expect(s[0]["route"]?["path"]?.stringValue == "tools")
        #expect(s[0]["previews"]?.arrayValue?.first?["changed"]?["amount"]?.intValue == 32)
        #expect(s[0]["presented"]?.arrayValue?.isEmpty == true)        // 草稿卡走 previews[]，不算展示
        let pv = s[1]["previews"]?.arrayValue?.first
        #expect(pv?["status"]?.stringValue == "edited_applied")
        #expect(pv?["changed"]?["amount"]?.intValue == 32)                // 提议值照旧
        #expect(pv?["final"]?["receipt"]?["amount"]?.intValue == 23)      // 最终值
        let tx = (s[1]["ledger"]?["inserted"]?.arrayValue ?? []).first { $0["type"]?.stringValue == "Transaction" }
        #expect(tx?["row"]?["amount"]?.intValue == 23)
        let exit = line["final"]?["snapshot"]?["assistant"]?["previews"]?.arrayValue?.first
        #expect(exit?["changed"]?["amount"]?.intValue == 32)
        #expect(exit?["final"]?["receipt"]?["amount"]?.intValue == 23)
    }

    /// 带去页面办的提议（`propose_shop` 开店 = 24 屏预填；夹具里已经有一家关了的「宠物」，所以用「花草」）：聊天里没有钮，工具立刻回 `awaiting_user`；按它 = 这一步记 `page_not_simulated`、库不动。
    @Test func pageProposalIsNotPressable() async throws {
        let line = try await run(#"""
        {"id": "w9-page", "route": "tools", "steps": [{"say": "开一家花草店"}, {"press": "pay", "card": {"tool": "propose_shop"}}],
         "upstream_script": [
           {"route": "tools", "message": {"role": "assistant", "stop_reason": "tool_use",
             "content": [{"type": "tool_use", "id": "toolu_5", "name": "propose_shop", "input": {"action": "create", "name": "花草"}}],
             "usage": {"input_tokens": 10, "output_tokens": 5}}},
           {"route": "tools", "message": {"role": "assistant", "stop_reason": "end_turn",
             "content": [{"type": "text", "text": "开店页填好了，你看一眼再开张。"}], "usage": {"input_tokens": 10, "output_tokens": 5}}}
         ]}
        """#)
        #expect(line["harness_ok"]?.boolValue == true)
        let s = steps(line)
        guard s.count == 2 else {
            Issue.record("应当两步，实际 \(s.count) 步")
            return
        }
        let pv = s[0]["previews"]?.arrayValue?.first
        #expect(pv?["tool"]?.stringValue == "propose_shop")
        #expect(pv?["surface"]?.stringValue == "page")
        #expect(pv?["status"]?.stringValue == "awaiting_user")
        #expect(s[0]["parked"] == nil)                                     // 带去页面的不停在卡上
        #expect(s[1]["errors"]?.arrayValue?.first?["code"]?.stringValue == "page_not_simulated")
        #expect(s[1]["ledger"] == [:])
    }

    // MARK: - 出口本身

    @Test func evalExitCarriesUsageViaAndEngineEntries() {
        let eval = AssistantEvalState()
        eval.addModelCall(AssistantUsage(inputTokens: 7, cacheReadTokens: 100, cacheWriteTokens: 3, outputTokens: 11))
        eval.addModelCall(AssistantUsage(inputTokens: 1, cacheReadTokens: 0, cacheWriteTokens: 0, outputTokens: 2))
        let usage = eval.snapshot()["assistant"]?["usage"]
        #expect(usage?["input_tokens"]?.intValue == 8)
        #expect(usage?["cache_read_input_tokens"]?.intValue == 100)
        #expect(usage?["cache_creation_input_tokens"]?.intValue == 3)
        #expect(usage?["output_tokens"]?.intValue == 13)
        #expect(eval.callUsages.count == 2)
        eval.recordPresented(["tool": "show_receipts", "view": "receipts"])
        #expect(eval.presented.last?["via"] == nil)                       // App 里不设 = 记法照旧
        eval.presentedVia = { "tools" }
        eval.recordPresented(["tool": "show_receipt", "view": "receipt"])
        #expect(eval.presented.last?["via"]?.stringValue == "tools")
        let card = KeeperAnswerCardModel(k: "IOU · 阿明", big: "£24.00", text: KeeperSay("阿明欠你 1 张欠条"), receiptIDs: [UUID()])
        #expect(eval.recordEngineShown(.answer(card), at: MockupFixture.now))
        #expect(eval.presented.last?["tool"]?.stringValue == "keeper_engine")
        #expect(eval.presented.last?["count"]?.intValue == 1)
        let picks = KeeperPicksModel([KeeperChip("记一笔"), KeeperChip("问一下")])
        #expect(eval.recordEngineShown(.picks(picks), at: MockupFixture.now))
        #expect(eval.presented.last?["options"] == ["记一笔", "问一下"])
        #expect(!eval.recordEngineShown(.needsCloud(KeeperNeedsCloudModel(utterance: "x")), at: MockupFixture.now))
        eval.reset()
        #expect(eval.callUsages.isEmpty)
    }

    // MARK: - 写错的题、任务文件

    @Test func badTasksComeBackAsALineNotAThrow() async throws {
        let unknownKey = try await run(#"{"id": "w9-bad", "stepz": [], "steps": [{"say": "x"}]}"#)
        #expect(unknownKey["harness_ok"]?.boolValue == false)
        #expect(unknownKey["errors"]?.arrayValue?.first?["code"]?.stringValue == "bad_task")
        let badStep = try await run(#"{"id": "w9-bad-step", "steps": [{"press": "pay", "card": "second"}, {"jump": 1}]}"#)
        #expect(badStep["harness_ok"]?.boolValue == false)
        #expect(badStep["errors"]?.arrayValue?.count == 2)
        #expect(steps(badStep).isEmpty)
        // 按了一张根本不存在的卡：不是驱动的毛病，是这一步的结果（这一步的 errors 里有 no_card）
        let noCard = try await run(#"{"id": "w9-no-card", "steps": [{"press": "pay"}]}"#)
        #expect(noCard["harness_ok"]?.boolValue == true)
        #expect(steps(noCard).first?["errors"]?.arrayValue?.first?["code"]?.stringValue == "no_card")
    }

    @Test func runFileWritesOneLinePerTask() async throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "w9-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let tasks = dir.appending(path: "tasks.jsonl")
        let out = dir.appending(path: "out.jsonl")
        let compact = (try AssistantJSON.parse(Self.threeStep)).rendered()
        let text = "# 两题\n" + compact + "\n\n" + #"{"id": "w9-engine-answer", "steps": [{"say": "谁还欠我钱"}]}"# + "\nnot json\n"
        try text.write(to: tasks, atomically: true, encoding: .utf8)
        let summary = try await KeeperHeadlessEval.runFile(tasks: tasks, out: out, upstream: .script)
        #expect(summary.tasks == 3)
        #expect(summary.harnessFailures == 1)                              // 「not json」那一行
        let lines = try String(contentsOf: out, encoding: .utf8).split(separator: "\n")
        #expect(lines.count == 4)                                          // W9b 起第一行是运行信息 `{"run": …}`
        let first = try? AssistantJSON.parse(String(lines.first ?? ""))
        #expect(first?["run"] != nil)
        let ids = lines.compactMap { (try? AssistantJSON.parse(String($0)))?["id"]?.stringValue }
        #expect(ids == ["w9-three-step", "w9-engine-answer"])
    }

    /// 上游只认环境变量。W9b：第一批的 `relay`（令牌经环境变量直连）去掉了 —— `TEST_RUNNER_` 交给测试进程的变量会被写进 xcresult；
    /// 环境里出现令牌类变量（不管选哪种上游）⇒ 一题不跑、报出变量名。
    @Test func upstreamComesOnlyFromTheEnvironment() throws {
        if case .script = try KeeperHeadlessEval.upstream(environment: [:]) {} else { Issue.record("默认应当是 script") }
        if case .refuse = try KeeperHeadlessEval.upstream(environment: ["ST_EVAL_UPSTREAM": "refuse"]) {} else { Issue.record("应当是 refuse") }
        let bridge = try KeeperHeadlessEval.upstream(environment: ["ST_EVAL_UPSTREAM": "bridge", "ST_EVAL_BRIDGE_DIR": "/tmp/w9-bridge",
                                                                   "ST_EVAL_BRIDGE_TIMEOUT": "30"])
        if case .bridge(let config) = bridge {
            #expect(config.dir.path == "/tmp/w9-bridge")
            #expect(config.timeout == 30)
        } else {
            Issue.record("应当是 bridge")
        }
        #expect(throws: KeeperHeadlessEval.SetupError.self) {       // 文件桥没给目录
            _ = try KeeperHeadlessEval.upstream(environment: ["ST_EVAL_UPSTREAM": "bridge"])
        }
        #expect(throws: KeeperHeadlessEval.SetupError.self) {       // 直连去掉了
            _ = try KeeperHeadlessEval.upstream(environment: ["ST_EVAL_UPSTREAM": "relay", "ST_RELAY_BASE_URL": "https://relay.example.invalid"])
        }
        for name in ["ST_RELAY_DEV_BYPASS_TOKEN", "ST_EVAL_BRIDGE_TOKEN", "ST_SOME_API_KEY"] {
            do {
                _ = try KeeperHeadlessEval.upstream(environment: [name: "placeholder-not-a-token-000000"])
                Issue.record("\(name) 在环境里应当不让跑")
            } catch let error as KeeperHeadlessEval.SetupError {
                let text = String(describing: error)
                #expect(text.contains(name))                             // 报出变量名
                #expect(!text.contains("placeholder-not-a-token"))       // ⛔ 不报值
            }
        }
    }
}
