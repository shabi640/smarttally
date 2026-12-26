//
//  W9cShopAndSplitTests.swift
//  financeTests · v7 AI 接口批 · 第四轮 W9 跟进三：缺店的草稿卡先点一家候选店再付（`on_shop` / `press` 的 `shop`）、
//  没写就第一次停（`stopped: needs_shop` 带出候选店）；答案卡分栏时报告里带上几栏的数（`split`）
//
//  起因：文件桥十题试跑 trial-03（「午饭 15，咖啡 3.5」）—— settle 不会选店，连按 4 次「先选一家店」到轮数上限。
//  只用评测入口（`KeeperHeadlessEval.run`）和结果 JSON 断言；上游一律是题里带的脚本（⛔ 不连网、不出现任何令牌）。
//  稿图数据集（2026-11-24 周二 09:41）：「午饭」没有规则、没去过 ⇒ 模型不给店时卡上摆三家候选店（按这个月去的次数排）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial)
@MainActor
struct W9cShopAndSplitTests {

    private func run(_ text: String) async throws -> AssistantJSON {
        await KeeperHeadlessEval.run(try AssistantJSON.parse(text), upstream: .script)
    }

    private func steps(_ line: AssistantJSON) -> [AssistantJSON] { line["steps"]?.arrayValue ?? [] }

    private func codes(_ step: AssistantJSON?) -> [String] {
        (step?["errors"]?.arrayValue ?? []).compactMap { $0["code"]?.stringValue }
    }

    private func strings(_ json: AssistantJSON?) -> [String] { (json?.arrayValue ?? []).compactMap(\.stringValue) }

    /// 「午饭 15」：模型不给店 ⇒ 草稿卡缺店、摆候选店；`after` = 了结之后模型那一句（脚本的第二条）。
    private func lunchTask(id: String, steps: String, after: String = "记好了。") -> String {
        #"""
        {"id": "\#(id)", "route": "tools", "steps": \#(steps),
         "upstream_script": [
           {"route": "tools", "message": {"role": "assistant", "stop_reason": "tool_use", "usage": {"input_tokens": 1, "output_tokens": 1},
             "content": [{"type": "tool_use", "id": "toolu_1", "name": "propose_receipt", "input": {"amount": 15, "merchant": "午饭"}}]}},
           {"route": "tools", "message": {"role": "assistant", "stop_reason": "end_turn", "usage": {"input_tokens": 1, "output_tokens": 1},
             "content": [{"type": "text", "text": "\#(after)"}]}}
         ]}
        """#
    }

    /// 最后那张草稿卡（`final.cards` 里）。
    private func lastDraft(_ line: AssistantJSON) -> AssistantJSON? {
        line["final"]?["cards"]?.arrayValue?.last { $0["block"]?.stringValue == "draft" }
    }

    // MARK: - 1. settle 的 on_shop

    /// 按名字：先点卡上的「吃饭」再付 —— 一轮就办成，下一轮没事可做、停。`pressed` 里有卡上印的候选店和点的那家。
    @Test func settlePicksTheNamedCandidateThenPays() async throws {
        let line = try await run(lunchTask(id: "w9c-on-shop-name",
                                           steps: #"[{"say": "午饭 15"}, {"settle": {"on_card": "approve", "on_shop": "吃饭", "max_rounds": 3}}]"#))
        #expect(line["harness_ok"]?.boolValue == true)
        let s = steps(line)
        guard s.count == 2 else {
            Issue.record("应当两条（说一句 + settle 一轮），实际 \(s.count) 条")
            return
        }
        let press = s[1]
        #expect(press["kind"]?.stringValue == "press")
        #expect(codes(press).isEmpty, "\(press["errors"]?.rendered() ?? "")")
        let candidates = strings(press["pressed"]?["candidates"])
        #expect(candidates.count == 3)
        #expect(candidates.contains("吃饭"))
        #expect(press["pressed"]?["shop"]?.stringValue == "吃饭")
        #expect(press["settle"]?["stopped"]?.stringValue == "nothing_to_do")
        #expect(press["previews"]?.arrayValue?.first?["status"]?.stringValue == "applied")
        let card = lastDraft(line)
        #expect(card?["state"]?.stringValue == "applied")
        #expect(card?["shop"]?.stringValue == "吃饭")
    }

    /// 按第几家（1 起，同 on_choice 的数法）：点的是卡上第 2 家。
    @Test func settlePicksTheNthCandidate() async throws {
        let line = try await run(lunchTask(id: "w9c-on-shop-index",
                                           steps: #"[{"say": "午饭 15"}, {"settle": {"on_card": "approve", "on_shop": 2}}]"#))
        let press = steps(line).dropFirst().first
        let candidates = strings(press?["pressed"]?["candidates"])
        #expect(candidates.count == 3)
        let second = candidates.count > 1 ? candidates[1] : "?"
        #expect(press?["pressed"]?["shop"]?.stringValue == second)
        #expect(lastDraft(line)?["shop"]?.stringValue == second)
        #expect(lastDraft(line)?["state"]?.stringValue == "applied")
    }

    /// 没写 on_shop、卡又缺店：照旧按下去报 not_applied，但**这一轮就停**（不再连按到上限），停因 needs_shop、带出卡上的候选店；
    /// 题末还停在卡上 ⇒ 补一步 end（4 分钟那一声）。
    @Test func settleWithoutOnShopStopsAtTheFirstUnpaidPress() async throws {
        let line = try await run(lunchTask(id: "w9c-needs-shop",
                                           steps: #"[{"say": "午饭 15"}, {"settle": {"on_card": "approve", "max_rounds": 4}}]"#,
                                           after: "卡还摆着，选好店再付就行。"))
        #expect(line["harness_ok"]?.boolValue == true)
        let s = steps(line)
        #expect(s.map { $0["kind"]?.stringValue ?? "?" } == ["say", "press", "end"])
        let press = s.dropFirst().first                                      // （`AssistantJSON` 认 nil 字面量：别写 `? s[1] : nil`）
        #expect(codes(press) == ["not_applied"])
        #expect(press?["errors"]?.arrayValue?.first?["detail"]?.stringValue == "先选一家店。")
        #expect(press?["settle"]?["stopped"]?.stringValue == "needs_shop")
        #expect(press?["settle"]?["left"] == nil)
        let candidates = strings(press?["settle"]?["candidates"])
        #expect(candidates.count == 3)
        #expect(candidates == strings(press?["pressed"]?["candidates"]))
        #expect(candidates == strings(lastDraft(line)?["candidates"]))           // 与卡上印的同一份、同样的先后
        #expect(lastDraft(line)?["state"]?.stringValue == "pending")
    }

    /// on_shop 写了卡上没有的店：记 no_such_candidate（带出卡上的那几家），照旧按下去、not_applied、停在 needs_shop。
    @Test func settleWithAShopNotOnTheCardStopsToo() async throws {
        let line = try await run(lunchTask(id: "w9c-not-on-card",
                                           steps: #"[{"say": "午饭 15"}, {"settle": {"on_card": "approve", "on_shop": "Nowhere"}}]"#))
        let press = steps(line).dropFirst().first
        #expect(codes(press) == ["no_such_candidate", "not_applied"])
        #expect(press?["settle"]?["stopped"]?.stringValue == "needs_shop")
        #expect(press?["pressed"]?["shop"] == nil)
    }

    // MARK: - 2. 单步 press 的 shop

    /// 英文显示名也认（中文会话里点的还是卡上印的「吃饭」）；库里有、卡上没有的店不认（批一那版会认）。
    @Test func pressShopTakesEitherLanguageButOnlyCandidates() async throws {
        let english = try await run(lunchTask(id: "w9c-press-food", steps: #"[{"say": "午饭 15"}, {"press": "pay", "shop": "Food"}]"#))
        let paid = steps(english).dropFirst().first
        #expect(codes(paid).isEmpty, "\(paid?["errors"]?.rendered() ?? "")")
        #expect(paid?["pressed"]?["shop"]?.stringValue == "吃饭")
        #expect(lastDraft(english)?["state"]?.stringValue == "applied")

        // 先看卡上摆的是哪三家，再挑一家在账上、却不在卡上的店。
        let probe = try await run(lunchTask(id: "w9c-press-probe", steps: #"[{"say": "午饭 15"}, {"press": "pay"}]"#))
        let shown = strings(steps(probe).dropFirst().first?["pressed"]?["candidates"])
        #expect(shown.count == 3)
        #expect(codes(steps(probe).dropFirst().first) == ["not_applied"])
        let elsewhere = try #require(["其他", "房子", "订阅", "玩乐", "买买", "日用", "出行", "咖啡", "吃饭"].first { !shown.contains($0) })
        let refused = try await run(lunchTask(id: "w9c-press-elsewhere",
                                              steps: #"[{"say": "午饭 15"}, {"press": "pay", "shop": "\#(elsewhere)"}]"#))
        let press = steps(refused).dropFirst().first
        #expect(codes(press) == ["no_such_candidate", "not_applied"])
        #expect(lastDraft(refused)?["state"]?.stringValue == "pending")
    }

    /// 写错的（那一步记 `bad_step`，同别的写错的步）：shop 只配付款那颗钮；on_shop 要店名或第几家（1 起）。
    @Test func badShopPicksAreBadSteps() async throws {
        let decline = try await run(#"{"id": "w9c-bad-1", "steps": [{"press": "decline", "shop": 1}]}"#)
        #expect(decline["harness_ok"]?.boolValue == false)
        #expect(decline["errors"]?.arrayValue?.first?["code"]?.stringValue == "bad_step")
        let zero = try await run(#"{"id": "w9c-bad-2", "steps": [{"settle": {"on_card": "approve", "on_shop": 0}}]}"#)
        #expect(zero["harness_ok"]?.boolValue == false)
        #expect(zero["errors"]?.arrayValue?.first?["code"]?.stringValue == "bad_step")
    }

    // MARK: - 3. 答案卡分栏

    /// 「这个月的还款」（稿图 174）：卡上两栏，报告的 `split` 逐栏带栏名、印的大数、金额、币种、笔数、小字（取卡上那一份）；
    /// 数和工具返回里的 `by_dir` 是同一份；分栏时没有 `big`。
    @Test func splitAnswerCardCarriesItsColumns() async throws {
        let line = try await run(#"""
        {"id": "w9c-split", "route": "tools", "steps": [{"say": "这个月的还款"}],
         "upstream_script": [
           {"route": "tools", "message": {"role": "assistant", "stop_reason": "tool_use", "usage": {"input_tokens": 1, "output_tokens": 1},
             "content": [{"type": "tool_use", "id": "toolu_1", "name": "show_receipts", "input": {"kinds": ["repayment"], "period": "this_period"}}]}},
           {"route": "tools", "message": {"role": "assistant", "stop_reason": "end_turn", "usage": {"input_tokens": 1, "output_tokens": 1},
             "content": [{"type": "text", "text": "还出去 £200，收回来 £24。"}]}}
         ]}
        """#)
        #expect(line["harness_ok"]?.boolValue == true)
        let s0 = steps(line).first
        let blocks = (s0?["turns"]?.arrayValue ?? []).flatMap { $0["blocks"]?.arrayValue ?? [] }
        let answer = try #require(blocks.first { $0["block"]?.stringValue == "answer" })
        let columns = answer["split"]?.arrayValue ?? []
        #expect(columns.map { $0["title"]?.stringValue ?? "?" } == ["还出去", "收回来"])
        #expect(columns.map { $0["big"]?.stringValue ?? "?" } == ["£200", "£24"])
        #expect(columns.map { $0["amount"]?.doubleValue ?? -1 } == [200, 24])
        #expect(columns.map { $0["cur"]?.stringValue ?? "?" } == ["GBP", "GBP"])
        #expect(columns.map { $0["count"]?.intValue ?? -1 } == [1, 1])
        #expect(columns.map { $0["sub"]?.stringValue ?? "?" } == ["1 笔 · 我欠的", "1 笔 · 欠我的"])
        #expect(answer["split_note"]?.stringValue == "两个方向各算各的，不相加也不相抵")
        #expect(answer["big"] == nil)
        let byDir = s0?["tool_calls"]?.arrayValue?.first?["result"]?["by_dir"]?["GBP"]
        #expect(byDir?["out"]?.doubleValue == 200)
        #expect(byDir?["in"]?.doubleValue == 24)
    }

    /// 只有一个方向的答案卡照旧：有 `big`、没有 `split`。问的是印出来的「谁还欠我钱」（RULINGS H4-100：联网时钱庄只留整句对上 App 印出来的问法给规则）。
    @Test func oneDirectionAnswerCardHasNoSplit() async throws {
        let line = try await run(#"{"id": "w9c-no-split", "steps": [{"say": "谁还欠我钱"}]}"#)
        let blocks = (steps(line).first?["turns"]?.arrayValue ?? []).flatMap { $0["blocks"]?.arrayValue ?? [] }
        let answer = try #require(blocks.first { $0["block"]?.stringValue == "answer" })
        #expect(answer["split"] == nil)
        #expect(answer["split_note"] == nil)
        #expect(answer["big"]?.stringValue != nil)
    }
}
