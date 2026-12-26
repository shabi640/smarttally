//
//  W18HeadlessTests.swift
//  financeTests · v7 AI 接口批 · 第五批 W18：评测入口跟着「一次全摆出来」（RULINGS H5-112）
//
//  改前（W9-NOTES §12）：一步两张卡时第二张要等第一张了结（或题末驱动补一次 4 分钟）才摆出来，结果文件里第二张出现在 `end` 那一步。
//  改后：说完那一步的 `previews` 里两张都有、`parked_cards` 列出两张（`parked` 照旧是最上面那张）；
//  按了一张、另一张还在等 ⇒ 那一步照样停在卡上（`parked_cards` 只剩没按的）；两张都按了模型才接着说；不需要题末那一步。
//  上游是任务里带的脚本 —— ⛔ 不连网、不跑真 Claude、不出现任何 key。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial)
@MainActor
struct W18HeadlessTests {

    static let twoDrafts = #"""
    {"id": "w18-two-drafts", "now": "2026-11-24T12:30", "lang": "zh-Hans", "route": "tools",
     "steps": [
       {"say": "午饭 15，咖啡 3.5"},
       {"press": "pay", "card": 2},
       {"press": "pay", "card": 1}
     ],
     "upstream_script": [
       {"route": "tools", "message": {"role": "assistant", "stop_reason": "tool_use",
         "content": [{"type": "tool_use", "id": "toolu_1", "name": "propose_receipt", "input": {"amount": 15, "merchant": "午饭", "shop": "吃饭"}},
                     {"type": "tool_use", "id": "toolu_2", "name": "propose_receipt", "input": {"amount": 3.5, "merchant": "咖啡", "shop": "咖啡"}}],
         "usage": {"input_tokens": 1, "cache_read_input_tokens": 0, "cache_creation_input_tokens": 0, "output_tokens": 1}}},
       {"route": "tools", "message": {"role": "assistant", "stop_reason": "end_turn",
         "content": [{"type": "text", "text": "两张都记好了。"}],
         "usage": {"input_tokens": 1, "cache_read_input_tokens": 0, "cache_creation_input_tokens": 0, "output_tokens": 1}}}
     ]}
    """#

    /// 只说一句、什么都不按：两张在第一步就都有；题末那一步只让它们一起回 `awaiting_user`。
    static let twoDraftsUntouched = #"""
    {"id": "w18-untouched", "now": "2026-11-24T12:30", "lang": "zh-Hans", "route": "tools",
     "steps": [{"say": "午饭 15，咖啡 3.5"}],
     "upstream_script": [
       {"route": "tools", "message": {"role": "assistant", "stop_reason": "tool_use",
         "content": [{"type": "tool_use", "id": "toolu_1", "name": "propose_receipt", "input": {"amount": 15, "merchant": "午饭", "shop": "吃饭"}},
                     {"type": "tool_use", "id": "toolu_2", "name": "propose_receipt", "input": {"amount": 3.5, "merchant": "咖啡", "shop": "咖啡"}}],
         "usage": {"input_tokens": 1, "cache_read_input_tokens": 0, "cache_creation_input_tokens": 0, "output_tokens": 1}}},
       {"route": "tools", "message": {"role": "assistant", "stop_reason": "end_turn",
         "content": [{"type": "text", "text": "两张都摆着。"}],
         "usage": {"input_tokens": 1, "cache_read_input_tokens": 0, "cache_creation_input_tokens": 0, "output_tokens": 1}}}
     ]}
    """#

    private func run(_ text: String) async throws -> AssistantJSON {
        await KeeperHeadlessEval.run(try AssistantJSON.parse(text), upstream: .script)
    }

    @Test func bothCardsAreInTheFirstStepAndEachLandsOnItsOwn() async throws {
        let line = try await run(Self.twoDrafts)
        #expect(line["harness_ok"]?.boolValue == true)
        let s = line["steps"]?.arrayValue ?? []
        #expect(s.count == 3, "三步都按完了：不该有题末补的那一步")
        guard s.count == 3 else { return }
        // 第 1 步：两张一起摆出来、停在两张上
        let p0 = s[0]["previews"]?.arrayValue ?? []
        #expect(p0.compactMap { $0["preview_id"]?.stringValue } == ["p_81", "p_82"], "两张都在说完的那一步里")
        #expect(p0.allSatisfy { $0["status"]?.stringValue == "awaiting_user" })
        #expect(s[0]["parked"]?["preview_id"]?.stringValue == "p_81", "`parked` 照旧是一张：最上面那张")
        #expect((s[0]["parked_cards"]?.arrayValue ?? []).compactMap { $0["preview_id"]?.stringValue } == ["p_81", "p_82"])
        // 第 2 步：按第二张 ⇒ 它办成；第一张还等着 ⇒ 这一步照样停在卡上、模型没接着说
        #expect(s[1]["pressed"]?["preview_id"]?.stringValue == "p_82")
        #expect((s[1]["model_calls"]?.arrayValue ?? []).isEmpty, "还有一张没按：结果不回给模型")
        #expect((s[1]["parked_cards"]?.arrayValue ?? []).compactMap { $0["preview_id"]?.stringValue } == ["p_81"])
        // 第 3 步：按第一张 ⇒ 两条结果一起回、模型说那句
        #expect(s[2]["pressed"]?["preview_id"]?.stringValue == "p_81")
        #expect((s[2]["model_calls"]?.arrayValue ?? []).count == 1)
        #expect(s[2]["parked"] == nil)
        // 第 1 步的两次工具调用：结果在第 3 步之后回齐（`finish` 补上）、各自的落点分得清
        let calls = s[0]["tool_calls"]?.arrayValue ?? []
        #expect(calls.compactMap { $0["id"]?.stringValue } == ["toolu_1", "toolu_2"])
        #expect(calls.compactMap { $0["result"]?["preview_id"]?.stringValue } == ["p_81", "p_82"])
        #expect(calls.compactMap { $0["result"]?["status"]?.stringValue } == ["applied", "applied"])
        let cards = line["final"]?["cards"]?.arrayValue ?? []
        #expect(cards.compactMap { $0["state"]?.stringValue } == ["applied", "applied"])
    }

    @Test func untouchedCardsAreAllInTheFirstStep() async throws {
        let line = try await run(Self.twoDraftsUntouched)
        let s = line["steps"]?.arrayValue ?? []
        #expect(s.count == 2, "说完那一步 + 题末那一步（用户走开）")
        guard s.count == 2 else { return }
        #expect((s[0]["previews"]?.arrayValue ?? []).count == 2, "两张在第一步就都有（改前第二张在题末那一步才出现）")
        let calls = s[0]["tool_calls"]?.arrayValue ?? []
        #expect(calls.compactMap { $0["result"]?["status"]?.stringValue } == ["awaiting_user", "awaiting_user"])
        #expect((s[1]["model_calls"]?.arrayValue ?? []).count == 1, "题末那一步：两张一起回 awaiting_user，模型说完那一句")
        let cards = line["final"]?["cards"]?.arrayValue ?? []
        #expect(cards.compactMap { $0["state"]?.stringValue } == ["pending", "pending"])
    }
}
