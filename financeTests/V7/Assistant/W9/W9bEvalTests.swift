//
//  W9bEvalTests.swift
//  financeTests · v7 AI 接口批 · 第四轮 W9b：评测入口第二批（对方 WIN-019 的回答 + 三个请求；任务书 UNITS.md「W9b」）
//
//  这一组只用第一批就有的三个入口（`KeeperHeadlessEval.run` / `runFile` / `upstream(environment:)`）和结果 JSON 来断言，
//  所以在第二批动手之前就编得过、跑得红（红的实数记在 W9-NOTES）。上游一律是题里带的脚本、立刻回错的替身、或测试里一个假的「对面」
//  （文件桥）—— ⛔ 不连网、不跑真 Claude、不出现任何令牌（RULINGS A8）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial)
@MainActor
struct W9bEvalTests {

    private func run(_ text: String, upstream: KeeperHeadlessEval.Upstream = .script) async throws -> AssistantJSON {
        await KeeperHeadlessEval.run(try AssistantJSON.parse(text), upstream: upstream)
    }

    private func steps(_ line: AssistantJSON) -> [AssistantJSON] { line["steps"]?.arrayValue ?? [] }

    private func tempDir(_ name: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appending(path: "w9b-\(name)-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// JSONL 的每一行（空行、`#` 开头的注释行跳过 —— 同驱动读任务文件的规矩）。
    private func lines(_ url: URL) throws -> [AssistantJSON] {
        try String(contentsOf: url, encoding: .utf8).split(separator: "\n")
            .filter { !$0.hasPrefix("#") }
            .map { try AssistantJSON.parse(String($0)) }
    }

    // MARK: - 1. settle：看屏上有什么来走

    /// 说一句 → 模型先 `ask_choice` → settle 第 1 轮点「吃饭」→ 模型摆草稿卡、停在卡上 → 第 2 轮按「好」→ 模型写完 → 第 3 轮没事可做、停。
    @Test func settleWalksWhateverIsOnScreen() async throws {
        let line = try await run(#"""
        {"id": "w9b-settle", "route": "tools",
         "steps": [{"say": "上周三午饭 12"}, {"settle": {"on_card": "approve", "on_choice": ["吃饭", 1], "on_question": "就今天", "max_rounds": 3}}],
         "upstream_script": [
           {"route": "tools", "message": {"role": "assistant", "stop_reason": "tool_use", "usage": {"input_tokens": 1, "output_tokens": 1},
             "content": [{"type": "tool_use", "id": "toolu_1", "name": "ask_choice", "input": {"question": "记到哪家店？", "options": ["咖啡", "吃饭"]}}]}},
           {"route": "tools", "message": {"role": "assistant", "stop_reason": "tool_use", "usage": {"input_tokens": 1, "output_tokens": 1},
             "content": [{"type": "tool_use", "id": "toolu_2", "name": "propose_receipt", "input": {"amount": 12, "merchant": "午饭", "shop": "吃饭", "date": "2026-11-18"}}]}},
           {"route": "tools", "message": {"role": "assistant", "stop_reason": "end_turn", "usage": {"input_tokens": 1, "output_tokens": 1},
             "content": [{"type": "text", "text": "记好了。"}]}}
         ]}
        """#)
        #expect(line["harness_ok"]?.boolValue == true)
        let s = steps(line)
        guard s.count == 3 else {
            Issue.record("应当三条（说一句 + settle 两轮），实际 \(s.count) 条")
            return
        }
        #expect(s[1]["kind"]?.stringValue == "choose")
        #expect(s[1]["chose"]?.stringValue == "吃饭")                     // on_choice 里写着字的那颗优先于「第 1 颗」（第 1 颗是「咖啡」）
        #expect(s[1]["settle"]?["round"]?.intValue == 1)
        #expect(s[1]["settle"]?["acted"]?.stringValue == "choice")
        #expect(s[1]["parked"]?["card"]?.stringValue == "draft")
        #expect(s[2]["kind"]?.stringValue == "press")
        #expect(s[2]["settle"]?["round"]?.intValue == 2)
        #expect(s[2]["settle"]?["acted"]?.stringValue == "card")
        #expect(s[2]["previews"]?.arrayValue?.first?["status"]?.stringValue == "applied")
        #expect(line["final"]?["cards"]?.arrayValue?.first?["state"]?.stringValue == "applied")
    }

    /// 掌柜用文字反问（没有卡、没有贴纸、那一句是问句）⇒ 说 `on_question`；下一轮那一句不是问句 ⇒ 停。
    @Test func settleAnswersATextQuestion() async throws {
        let line = try await run(#"""
        {"id": "w9b-settle-question", "route": "tools",
         "steps": [{"say": "记一下打车"}, {"settle": {"on_question": "15 镑", "max_rounds": 2}}],
         "upstream_script": [
           {"route": "tools", "message": {"role": "assistant", "stop_reason": "end_turn", "usage": {"input_tokens": 1, "output_tokens": 1},
             "content": [{"type": "text", "text": "多少钱？"}]}},
           {"route": "tools", "message": {"role": "assistant", "stop_reason": "end_turn", "usage": {"input_tokens": 1, "output_tokens": 1},
             "content": [{"type": "text", "text": "好的。"}]}}
         ]}
        """#)
        #expect(line["harness_ok"]?.boolValue == true)
        let s = steps(line)
        guard s.count == 2 else {
            Issue.record("应当两条，实际 \(s.count) 条")
            return
        }
        #expect(s[1]["kind"]?.stringValue == "say")
        #expect(s[1]["settle"]?["acted"]?.stringValue == "question")
        #expect(s[1]["turns"]?.arrayValue?.first?["said"]?.stringValue == "15 镑")
    }

    /// 屏上什么都不用做（掌柜引擎答完了、没有卡、没有贴纸、不是问句）⇒ 记一条 `kind: settle`、什么都没做。
    @Test func settleWithNothingToDoRecordsOneIdleStep() async throws {
        let line = try await run(#"{"id": "w9b-settle-idle", "steps": [{"say": "谁还欠我钱"}, {"settle": {"on_card": "approve", "max_rounds": 3}}]}"#)
        #expect(line["harness_ok"]?.boolValue == true)
        let s = steps(line)
        #expect(s.count == 2)
        #expect(s.last?["kind"]?.stringValue == "settle")
        #expect(s.last?["settle"]?["acted"]?.stringValue == "none")
        #expect(s.last?["model_calls"]?.arrayValue?.isEmpty == true)
    }

    // MARK: - 2. 种子

    /// 对方 WIN-019 表后那个例子（底子 empty），只等一秒：种进去的每一行都在 `final.keyed` 里按 key 认得出来。
    @Test func winSeedExampleOnAnEmptyBase() async throws {
        let line = try await run(#"""
        {"id": "v7-aa-three-ways", "now": "2026-10-30T12:00", "lang": "en",
         "seed": {"base": "empty",
                  "settings": {"home_currency": "GBP", "billing_day": 1, "power": 1200},
                  "shops": [{"key": "dining", "name": "Dining"}],
                  "rules": [{"merchant": "Tesco", "shop": "Grocery"}],
                  "receipts": [{"key": "bridge", "date": "2026-10-26", "merchant": "Bridge & Bloom", "amount": 100, "currency": "GBP", "shop": "Dining"}],
                  "ious": [{"key": "noor", "person": "Noor", "dir": "owed_to_me", "amount": 20, "currency": "GBP", "date": "2026-10-20"}],
                  "claims": [], "bills": [{"key": "rent", "name": "Rent", "amount": 1200, "day": 6, "mode": "auto"}],
                  "vault_goals": [{"key": "trip", "name": "Japan trip", "target": 3000, "saved": 2150}]},
         "steps": [{"wait": 1}]}
        """#)
        #expect(line["harness_ok"]?.boolValue == true)
        let keyed = line["final"]?["keyed"]
        #expect(keyed?["dining"]?["row"]?["name"]?.stringValue == "Dining")
        #expect(keyed?["bridge"]?["row"]?["merchant"]?.stringValue == "Bridge & Bloom")
        #expect(keyed?["bridge"]?["row"]?["category"]?.stringValue == "Dining")
        #expect(keyed?["bridge"]?["row"]?["amount"]?.intValue == 100)
        #expect(keyed?["noor"]?["row"]?["merchant"]?.stringValue == "Noor")
        #expect(keyed?["noor"]?["row"]?["entryKind"]?.stringValue == "loanOut")
        #expect(keyed?["noor"]?["row"]?["amount"]?.intValue == 20)                 // 别人欠我 = 正数（同 App 写的借出）
        #expect(keyed?["rent"]?["row"]?["merchant"]?.stringValue == "Rent")
        #expect(keyed?["trip"]?["row"]?["target"]?.intValue == 3000)
        #expect(keyed?["trip.saved"]?["row"]?["amount"]?.intValue == 2150)          // 存进去的那一笔
        #expect(line["config"]?["base"]?.stringValue == "empty")
        #expect(steps(line).first?["ledger"] == [:])                               // 种子不算这一步写的
    }

    /// 种进去的欠条，掌柜答钱庄问句时卡上那张小票带回对方起的 key。（问的是印出来的「谁还欠我钱」：用户 11-14 定联网时钱庄只留整句对上 App 印出来的问法，
    /// 「阿诺还欠我多少」从此交工具循环；空账本上只有阿诺这一张，「别人欠我」那张卡上的第一张就是它。）
    @Test func seededRowsCarryTheirKeyOnCards() async throws {
        let line = try await run(#"""
        {"id": "w9b-seed-key", "seed": {"base": "empty", "ious": [{"key": "nuo", "person": "阿诺", "dir": "owed_to_me", "amount": 30, "date": "2026-11-20"}]},
         "steps": [{"say": "谁还欠我钱"}]}
        """#)
        #expect(line["harness_ok"]?.boolValue == true)
        let s0 = steps(line).first
        #expect(s0?["route"]?["reason"]?.stringValue == "bank")
        let receipt = s0?["turns"]?.arrayValue?.first?["blocks"]?.arrayValue?.first?["receipts"]?.arrayValue?.first
        #expect(receipt?["key"]?.stringValue == "nuo")
    }

    /// 写错的种子：不认识的店、重复的 key ⇒ 这一题回一行错（不抛、不跑）。
    @Test func badSeedsComeBackAsALine() async throws {
        let unknownShop = try await run(#"{"id": "w9b-bad-shop", "seed": {"base": "empty", "receipts": [{"date": "2026-11-20", "merchant": "X", "amount": 1, "shop": "Nowhere"}]}, "steps": [{"wait": 1}]}"#)
        #expect(unknownShop["harness_ok"]?.boolValue == false)
        #expect(unknownShop["errors"]?.arrayValue?.first?["code"]?.stringValue == "bad_seed")
        let dupKey = try await run(#"{"id": "w9b-dup", "seed": {"base": "empty", "shops": [{"key": "a", "name": "Aa"}, {"key": "a", "name": "Bb"}]}, "steps": [{"wait": 1}]}"#)
        #expect(dupKey["errors"]?.arrayValue?.first?["code"]?.stringValue == "bad_seed")
    }

    // MARK: - 4. derived

    /// 付款那一步：章、告示进度挪到 `ledger.derived`；学的规则和它的回执留在主栏。
    @Test func derivedRowsMoveToTheirOwnColumn() async throws {
        let line = try await run(W9EvalTests.threeStep)
        let ledger = steps(line).last?["ledger"]
        let main = (ledger?["inserted"]?.arrayValue ?? []).compactMap { $0["type"]?.stringValue }
        #expect(main.contains("Transaction"))
        #expect(main.contains("CategoryRule"))
        #expect(main.contains("ChangeRecord"))
        #expect(!main.contains("Award"))
        let derivedInserted = (ledger?["derived"]?["inserted"]?.arrayValue ?? []).compactMap { $0["type"]?.stringValue }
        #expect(derivedInserted.contains("Award"))
        let updatedMain = (ledger?["updated"]?.arrayValue ?? []).compactMap { $0["type"]?.stringValue }
        #expect(!updatedMain.contains("BulletinTask"))
    }

    // MARK: - 3 / 7. 运行信息行、续跑

    @Test func runInfoLineComesFirstAndResumeSkipsFinishedTasks() async throws {
        let dir = try tempDir("resume")
        defer { try? FileManager.default.removeItem(at: dir) }
        let tasks = dir.appending(path: "tasks.jsonl")
        let out = dir.appending(path: "out.jsonl")
        let text = #"{"id": "r1", "steps": [{"say": "谁还欠我钱"}]}"# + "\n" + #"{"id": "r2", "steps": [{"wait": 1}]}"# + "\n"
        try text.write(to: tasks, atomically: true, encoding: .utf8)
        _ = try await KeeperHeadlessEval.runFile(tasks: tasks, out: out, upstream: .script)
        let first = try lines(out)
        #expect(first.count == 3)
        let run = first.first?["run"]
        #expect(run?["upstream"]?.stringValue == "script")
        let rules = run?["rules_sha256"]?.stringValue ?? ""
        #expect(rules.count == 64)
        let tools = run?["tools_sha256"]?.stringValue ?? ""
        #expect(tools.count == 64)
        #expect(run?["started_at"]?.stringValue != nil)
        #expect(run?["fixture"] != nil)
        // 再跑一遍同一个结果文件：两题都已经有了 ⇒ 全跳过，只多一行运行信息
        let again = try await KeeperHeadlessEval.runFile(tasks: tasks, out: out, upstream: .script)
        #expect(again.tasks == 0)
        let second = try lines(out)
        #expect(second.count == 4)
        #expect(second.last?["run"]?["resumed"]?["skipped"]?.intValue == 2)
        let ids = second.compactMap { $0["id"]?.stringValue }
        #expect(ids == ["r1", "r2"])
    }

    // MARK: - 5. 只过闸的一趟

    @Test func refuseUpstreamStillShowsTheRoute() async throws {
        let upstream = try KeeperHeadlessEval.upstream(environment: ["ST_EVAL_UPSTREAM": "refuse"])
        // 第四轮 W14（RULINGS H4-104）：「星巴克 32」联网时不再走抽取（改前 path == extract、reason == plain）—— 直接交工具循环，理由 notKept。
        let plain = try await run(#"{"id": "g1", "steps": [{"say": "星巴克 32"}]}"#, upstream: upstream)
        #expect(plain["harness_ok"]?.boolValue == true)
        #expect(steps(plain).first?["route"]?["decision"]?.stringValue == "tools")
        #expect(steps(plain).first?["route"]?["path"]?.stringValue == "tools")
        #expect(steps(plain).first?["route"]?["reason"]?.stringValue == "notKept")
        let tools = try await run(#"{"id": "g2", "steps": [{"say": "这个月咖啡花了多少"}]}"#, upstream: upstream)
        #expect(steps(tools).first?["route"]?["decision"]?.stringValue == "tools")
        #expect(steps(tools).first?["route"]?["path"]?.stringValue == "tools")
        #expect(steps(tools).first?["route"]?["reason"]?.stringValue == "date")          // 闸先认出「这个月」（不是 question）
        let rules = try await run(#"{"id": "g3", "steps": [{"say": "谁还欠我钱"}]}"#, upstream: upstream)
        #expect(steps(rules).first?["route"]?["path"]?.stringValue == "rules")
    }

    /// 「这一批共用一个世界、每题只换会话」：不写库的题接着用同一个世界；写了库的那一题标 `dirty`，下一题重建。
    @Test func sharedWorldIsReusedUntilATaskWrites() async throws {
        let dir = try tempDir("shared")
        defer { try? FileManager.default.removeItem(at: dir) }
        let tasks = dir.appending(path: "tasks.jsonl")
        let out = dir.appending(path: "out.jsonl")
        let threeStep = (try AssistantJSON.parse(W9EvalTests.threeStep)).rendered()
        let text = [#"{"id": "s1", "steps": [{"say": "谁还欠我钱"}]}"#, threeStep,
                    #"{"id": "s3", "steps": [{"say": "谁还欠我钱"}]}"#, #"{"id": "s4", "steps": [{"say": "谁还欠我钱"}]}"#,
                    #"{"id": "s5", "lang": "en", "steps": [{"wait": 1}]}"#, #"{"id": "s6", "steps": [{"say": "谁还欠我钱"}]}"#]
            .joined(separator: "\n") + "\n"
        try text.write(to: tasks, atomically: true, encoding: .utf8)
        let summary = try await KeeperHeadlessEval.runFile(tasks: tasks, out: out, upstream: .script,
                                                           environment: ["ST_EVAL_SHARED_WORLD": "1"])
        #expect(summary.harnessFailures == 0)
        let all = try lines(out)
        #expect(all.first?["run"]?["shared_world"]?.boolValue == true)
        let byID = Dictionary(uniqueKeysWithValues: all.compactMap { line in line["id"]?.stringValue.map { ($0, line) } })
        #expect(byID["s1"]?["world"]?["reused"]?.boolValue == false)
        #expect(byID["s1"]?["world"]?["dirty"]?.boolValue == false)
        #expect(byID["w9-three-step"]?["world"]?["reused"]?.boolValue == true)
        #expect(byID["w9-three-step"]?["world"]?["dirty"]?.boolValue == true)    // 付了款、学了规则
        #expect(byID["s3"]?["world"]?["reused"]?.boolValue == false)              // 上一题写了库 ⇒ 重建
        #expect(byID["s4"]?["world"]?["reused"]?.boolValue == true)
        #expect(byID["s5"]?["world"]?["reused"]?.boolValue == false)              // 英文第一题：另建一个英文的世界
        #expect(byID["s6"]?["world"]?["reused"]?.boolValue == true)               // 换回中文：中文那个还在，不重建
        // 共用世界里答出来的和各自一个世界答出来的一样
        let alone = try await run(#"{"id": "s-alone", "steps": [{"say": "谁还欠我钱"}]}"#)
        #expect(steps(byID["s4"] ?? .null).first?["presented"] == steps(alone).first?["presented"])
    }

    // MARK: - 6. 文件桥（照对面实际的格式：总控 11-13 转述）

    private func bridgeEnv(_ dir: URL, _ extra: [String: String] = [:]) -> [String: String] {
        ["ST_EVAL_UPSTREAM": "bridge", "ST_EVAL_BRIDGE_DIR": dir.path].merging(extra) { $1 }
    }

    private func files(_ dir: URL, _ sub: String) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: dir.appending(path: sub).path)) ?? []).sorted()
    }

    @Test func bridgeRoundTripsThroughFilesWithoutAnyToken() async throws {
        let dir = try tempDir("bridge")
        defer { try? FileManager.default.removeItem(at: dir) }
        let far = W9bFarSide(dir: dir, replies: W9bFarSide.threeStepReplies())
        far.start()
        defer { far.stop() }
        try await Task.sleep(nanoseconds: 300_000_000)                       // 等对面写出第一份心跳
        let upstream = try KeeperHeadlessEval.upstream(environment: bridgeEnv(dir, ["ST_EVAL_BRIDGE_TIMEOUT": "10"]))
        let tasks = dir.appending(path: "tasks.jsonl")
        let out = dir.appending(path: "out.jsonl")
        let task = try AssistantJSON.parse(W9EvalTests.threeStep)
        var object = task.objectValue ?? [:]
        object["upstream_script"] = nil                                     // 文件桥：上游是对面，不是脚本
        try (AssistantJSON.object(object).rendered() + "\n").write(to: tasks, atomically: true, encoding: .utf8)
        _ = try await KeeperHeadlessEval.runFile(tasks: tasks, out: out, upstream: upstream)
        let all = try lines(out)
        let result = all.last
        #expect(result?["harness_ok"]?.boolValue == true)
        #expect(steps(result ?? .null).last?["previews"]?.arrayValue?.first?["status"]?.stringValue == "applied")
        #expect(steps(result ?? .null).first?["model_calls"]?.arrayValue?.first?["usage_raw"]?["input_tokens"]?.intValue == 1)
        #expect(all.first?["run"]?["upstream"]?.stringValue == "bridge")
        #expect(all.first?["run"]?["bridge"]?["relay_ok"]?.boolValue == true)
        let sent = far.requestBodies()
        #expect(sent.count == 3)
        for body in sent {
            let json = try AssistantJSON.parse(body)
            #expect(json["route"]?.stringValue == "tools")                  // = App 发给 /v1/keeper/messages 的请求体（顶层 route + request）
            #expect(json["request"]?["messages"] != nil)
            #expect(!body.lowercased().contains("bearer"))
            #expect(!body.lowercased().contains("token"))
        }
        #expect(files(dir, "responses").filter { $0.hasPrefix("resp-") }.isEmpty)    // 读完由我们删
        #expect(files(dir, "done").count == 3)                               // 请求由对面挪进 done/
    }

    /// 对面没办成（`status: 0` + `bridge_error`）⇒ 当「连不上」（同 App 断网的落点），原文记进结果；这一题进 `unfinished`。
    @Test func bridgeErrorCountsAsOfflineAndKeepsTheText() async throws {
        let dir = try tempDir("bridge-error")
        defer { try? FileManager.default.removeItem(at: dir) }
        let far = W9bFarSide(dir: dir, replies: [W9bFarSide.bridgeError("relay unreachable: connect ECONNREFUSED 127.0.0.1:8787")])
        far.start()
        defer { far.stop() }
        try await Task.sleep(nanoseconds: 300_000_000)
        let upstream = try KeeperHeadlessEval.upstream(environment: bridgeEnv(dir, ["ST_EVAL_BRIDGE_TIMEOUT": "10"]))
        let tasks = dir.appending(path: "tasks.jsonl")
        let out = dir.appending(path: "out.jsonl")
        try (#"{"id": "e1", "route": "tools", "steps": [{"say": "这个月咖啡花了多少"}, {"say": "那上个月呢"}]}"# + "\n")
            .write(to: tasks, atomically: true, encoding: .utf8)
        let summary = try await KeeperHeadlessEval.runFile(tasks: tasks, out: out, upstream: upstream)
        #expect(summary.unfinished == 1)
        #expect(try lines(out).compactMap { $0["id"]?.stringValue }.isEmpty)
        let line = try lines(URL(fileURLWithPath: out.path + ".unfinished.jsonl")).first
        let errors = line?["errors"]?.arrayValue ?? []
        #expect(errors.contains { $0["code"]?.stringValue == "bridge_error"
                && $0["detail"]?.stringValue == "relay unreachable: connect ECONNREFUSED 127.0.0.1:8787" })
        #expect(errors.contains { $0["code"]?.stringValue == "skipped_after_bridge_failure" })   // 第二句不再办
        let s0 = steps(line ?? .null).first
        #expect(s0?["loop_outcome"]?.stringValue == "offline:offline")
        #expect(s0?["model_calls"]?.arrayValue?.first?["bridge_error"]?.stringValue == "relay unreachable: connect ECONNREFUSED 127.0.0.1:8787")
        #expect(far.requestBodies().count == 1)
    }

    /// 对面心跳着、但不回：等满时限 ⇒ 这一题不进结果文件，进 `<out>.unfinished.jsonl`，那份请求留在原地；
    /// 对面开始回了再跑一遍（它先办掉留下的那一份，再办新的）⇒ 这一题补上。
    @Test func bridgeTimeoutLeavesTheTaskForTheNextRun() async throws {
        let dir = try tempDir("bridge-timeout")
        defer { try? FileManager.default.removeItem(at: dir) }
        let far = W9bFarSide(dir: dir, replies: [])
        far.answering = false
        far.start()
        defer { far.stop() }
        try await Task.sleep(nanoseconds: 300_000_000)
        let upstream = try KeeperHeadlessEval.upstream(environment: bridgeEnv(dir, ["ST_EVAL_BRIDGE_TIMEOUT": "1"]))
        let tasks = dir.appending(path: "tasks.jsonl")
        let out = dir.appending(path: "out.jsonl")
        try (#"{"id": "b1", "route": "tools", "steps": [{"say": "这个月咖啡花了多少"}]}"# + "\n").write(to: tasks, atomically: true, encoding: .utf8)
        _ = try await KeeperHeadlessEval.runFile(tasks: tasks, out: out, upstream: upstream)
        #expect(try lines(out).compactMap { $0["id"]?.stringValue }.isEmpty)
        let unfinished = try lines(URL(fileURLWithPath: out.path + ".unfinished.jsonl"))
        #expect(unfinished.first?["id"]?.stringValue == "b1")
        #expect(unfinished.first?["errors"]?.arrayValue?.contains { $0["code"]?.stringValue == "bridge_timeout" } == true)
        #expect(files(dir, "requests") == ["req-000001.json"])               // 超时那一份留在原地
        far.replies = [W9bFarSide.text("（迟到的回复，给上一趟超时的那一份）"), W9bFarSide.text("这个月咖啡 £41.80。")]
        far.answering = true
        _ = try await KeeperHeadlessEval.runFile(tasks: tasks, out: out, upstream: upstream)
        let done = try lines(out).filter { $0["id"] != nil }
        #expect(done.compactMap { $0["id"]?.stringValue } == ["b1"])
        let said = steps(done.first ?? .null).first?["turns"]?.arrayValue?.first?["say"]?.stringValue ?? ""   // 先取局部变量再断言（可选链写在 #expect 里会假红）
        #expect(said.contains("41.80"))
        #expect(!FileManager.default.fileExists(atPath: out.path + ".unfinished.jsonl"))
    }

    /// 心跳不新（10 秒以前的…）、或桥停着（`stopped: true`）⇒ 一题都不开始，报清楚。（默认再等 15 秒；这里只等 1 秒。）
    @Test func staleOrStoppedHeartbeatDoesNotStart() async throws {
        let iso = ISO8601DateFormatter()
        for (name, beat) in [("stale", #"{"time": "\#(iso.string(from: Date().addingTimeInterval(-60)))", "started": "x", "relay_ok": true}"#),
                             ("stopped", #"{"time": "\#(iso.string(from: Date()))", "stopped": true}"#)] {
            let dir = try tempDir("bridge-\(name)")
            defer { try? FileManager.default.removeItem(at: dir) }
            for sub in ["requests", "responses", "done"] {
                try FileManager.default.createDirectory(at: dir.appending(path: sub), withIntermediateDirectories: true)
            }
            try beat.write(to: dir.appending(path: "bridge-alive.json"), atomically: true, encoding: .utf8)
            let upstream = try KeeperHeadlessEval.upstream(environment: bridgeEnv(dir, ["ST_EVAL_BRIDGE_ALIVE_WAIT": "1"]))
            let tasks = dir.appending(path: "tasks.jsonl")
            try (#"{"id": "s1", "steps": [{"wait": 1}]}"# + "\n").write(to: tasks, atomically: true, encoding: .utf8)
            do {
                _ = try await KeeperHeadlessEval.runFile(tasks: tasks, out: dir.appending(path: "out.jsonl"), upstream: upstream)
                Issue.record("\(name)：不该开跑")
            } catch let error as KeeperHeadlessEval.SetupError {
                let text = String(describing: error)
                #expect(text.contains(name == "stale" ? "秒以前" : "stopped"))
            }
            #expect(files(dir, "requests").isEmpty)                          // 一个请求都没写
        }
    }

    /// 跑的中途心跳断了（对面整个没了）⇒ 停下整批、报清楚；已经跑完的题在结果文件里，后面的题不记成连不上。
    @Test func heartbeatGoingQuietStopsTheBatch() async throws {
        let dir = try tempDir("bridge-quiet")
        defer { try? FileManager.default.removeItem(at: dir) }
        let far = W9bFarSide(dir: dir, replies: [W9bFarSide.text("这个月咖啡 £41.80。")])
        far.diesAfterServing = 1
        far.start()
        defer { far.stop() }
        try await Task.sleep(nanoseconds: 300_000_000)
        let upstream = try KeeperHeadlessEval.upstream(environment: bridgeEnv(dir, ["ST_EVAL_BRIDGE_TIMEOUT": "2",
                                                                                     "ST_EVAL_BRIDGE_STALE_AFTER": "0.5"]))
        let tasks = dir.appending(path: "tasks.jsonl")
        let out = dir.appending(path: "out.jsonl")
        let text = ["t1", "t2", "t3"].map { #"{"id": "\#($0)", "route": "tools", "steps": [{"say": "这个月咖啡花了多少"}]}"# }.joined(separator: "\n") + "\n"
        try text.write(to: tasks, atomically: true, encoding: .utf8)
        do {
            _ = try await KeeperHeadlessEval.runFile(tasks: tasks, out: out, upstream: upstream)
            Issue.record("心跳断了应当停下整批")
        } catch let error as KeeperHeadlessEval.SetupError {
            #expect(String(describing: error).contains("没更新"))
        }
        #expect(try lines(out).compactMap { $0["id"]?.stringValue } == ["t1"])
        let unfinished = (try? lines(URL(fileURLWithPath: out.path + ".unfinished.jsonl"))) ?? []
        #expect(!unfinished.contains { $0["id"]?.stringValue == "t3" })    // t3 根本没开始
        #expect(unfinished.count <= 1)                                       // 最多正在等的那一题（t2）记了连不上
    }

    /// 账本快照印日子的 `stamp` 不再每次新建格式器：输出要与格式器逐字相同（伦敦夏令时切换那两天的前后、跨年、月底）。
    @Test func stampMatchesTheFormatter() {
        let formatter = DateFormatter()
        formatter.calendar = StreetClock.calendar
        formatter.timeZone = StreetClock.calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        let base = MockupFixture.now.timeIntervalSince1970
        var dates = [MockupFixture.now, Date(timeIntervalSince1970: 0), Date(timeIntervalSince1970: base + 0.999)]
        for text in ["2026-03-29T00:59:59Z", "2026-03-29T01:00:00Z", "2026-10-25T00:59:59Z", "2026-10-25T01:00:00Z",
                     "2026-12-31T23:59:59Z", "2027-01-01T00:00:00Z", "2026-02-28T23:30:00Z"] {
            if let d = ISO8601DateFormatter().date(from: text) { dates.append(d) }
        }
        for step in stride(from: 0.0, to: 400 * 86_400.0, by: 9_997.3) { dates.append(Date(timeIntervalSince1970: base + step)) }
        for date in dates {
            #expect(KeeperHeadlessLedger.stamp(date) == formatter.string(from: date))
        }
    }

    // MARK: - W9 跟进（WIN-028）：账单照 App 开机那样打、目标的开始日、卡上小票带账上那一行、引擎旁路

    /// 夹具里停掉的 Spotify 当作 10.25 再开；新加一张 08.10 起、15 号自动打的 Disney+，10.20 停；种完照 App 开机那样跑一遍到期的
    /// ⇒ Spotify 打出 11.01 那张、Disney+ 最后一张是 10.15；Netflix 认夹具里那张、最新打出来的是 11.06。Laptop 09.14 一次存满 ⇒ 存到了。
    @Test func seededBillsPostLikeTheAppOnLaunch() async throws {
        let line = try await run(#"""
        {"id": "w9-bills", "seed": {"base": "mockup",
          "bills": [{"key": "netflix", "name": "Netflix", "existing": true},
                    {"key": "spotify", "name": "Spotify", "existing": true, "stopped": false, "since": "2026-10-25"},
                    {"key": "disney", "name": "Disney+", "amount": 7.99, "day": 15, "mode": "auto", "shop": "Subs",
                     "since": "2026-08-10", "stopped_on": "2026-10-20"}],
          "vault_goals": [{"key": "laptop", "name": "Laptop", "target": 1000, "saved": 1000, "saved_date": "2026-09-14"}]},
         "steps": [{"wait": 1}]}
        """#)
        #expect(line["harness_ok"]?.boolValue == true)
        let keyed = line["final"]?["keyed"]
        #expect(keyed?["spotify"]?["row"]?["isActive"]?.boolValue == true)
        let spotifyPosted = keyed?["spotify.posted"]?["row"]?["date"]?.stringValue ?? ""
        #expect(spotifyPosted.hasPrefix("2026-11-01"))
        #expect(keyed?["spotify.posted"]?["row"]?["amount"]?.doubleValue == 10.99)
        #expect(keyed?["disney"]?["row"]?["isActive"]?.boolValue == false)
        let disneyPosted = keyed?["disney.posted"]?["row"]?["date"]?.stringValue ?? ""
        #expect(disneyPosted.hasPrefix("2026-10-15"))
        let netflixPosted = keyed?["netflix.posted"]?["row"]?["date"]?.stringValue ?? ""
        #expect(netflixPosted.hasPrefix("2026-11-06"))
        let created = keyed?["laptop"]?["row"]?["createdAt"]?.stringValue ?? ""
        #expect(created.hasPrefix("2026-09-14"))
        let completed = keyed?["laptop"]?["row"]?["completedAt"]?.stringValue ?? ""
        #expect(completed.hasPrefix("2026-09-14"))
        #expect(steps(line).first?["ledger"] == [:])                               // 种子打的小票不算这一步写的
    }

    /// 答案卡上的小票带账上那一行（日子、商户、金额、币种、店、档位）。问的是印出来的「谁还欠我钱」（RULINGS H4-100：联网时钱庄只留整句对上
    /// App 印出来的问法给规则，「阿明还欠我多少」从此交工具循环）：那张「别人欠我」的卡上每一张都带那一行，阿明那张照账上核。
    @Test func answerCardReceiptsCarryTheirRows() async throws {
        let line = try await run(#"{"id": "w9-rows", "steps": [{"say": "谁还欠我钱"}]}"#)
        let block = steps(line).first?["turns"]?.arrayValue?.first?["blocks"]?.arrayValue?.first
        #expect(block?["block"]?.stringValue == "answer")
        let receipts = block?["receipts"]?.arrayValue ?? []
        #expect(!receipts.isEmpty)
        for row in receipts {
            let merchant = row["merchant"]?.stringValue
            let amount = row["amount"]?.doubleValue
            let cur = row["cur"]?.stringValue
            let date = row["date"]?.stringValue
            #expect(merchant != nil && amount != nil && cur != nil && date != nil, "\(row.rendered())")
        }
        let receipt = receipts.first { $0["merchant"]?.stringValue == "阿明" }
        #expect(receipt?["merchant"]?.stringValue == "阿明")
        #expect(receipt?["amount"]?.doubleValue == 24)
        #expect(receipt?["cur"]?.stringValue == "GBP")
        #expect(receipt?["kind"]?.stringValue == "loanOut")
        let date = receipt?["date"]?.stringValue ?? ""
        #expect(date.hasPrefix("2026-11-22"))
    }

    /// `explain_engine`：照 App 走之前另起一只云端引擎问一次它会怎么办；用的是自己那一份脚本，真的那一步照样把主传输的脚本取完、照样出草稿卡。
    /// 第四轮 W14（RULINGS H4-104）起这个旁路没有信息量了：联网那一档引擎不问模型，规则没接住的一律 `cloudNoModel`（旁路留着，旧任务读得了）；
    /// 真的那一步交工具循环、卡由 `propose_receipt` 摆。
    @Test func explainEngineRecordsWhatTheEngineWouldDo() async throws {
        let propose: AssistantJSON = ["role": "assistant", "stop_reason": "tool_use",
                                      "content": [["type": "tool_use", "id": "w14p", "name": "propose_receipt",
                                                   "input": ["amount": 32, "merchant": "星巴克", "shop": "咖啡"]]],
                                      "usage": ["input_tokens": 0, "output_tokens": 0]]
        let task: AssistantJSON = ["id": "w9-probe", "explain_engine": true, "steps": [["say": "星巴克 32"]],
                                   "upstream_script": [["route": "tools", "message": propose]]]
        let line = await KeeperHeadlessEval.run(task, upstream: .script)
        #expect(line["harness_ok"]?.boolValue == true)
        let s0 = steps(line).first
        #expect(s0?["route"]?["path"]?.stringValue == "tools")
        #expect(s0?["engine_probe"]?["outcome"]?["kind"]?.stringValue == "say")
        #expect(s0?["engine_probe"]?["escalation"]?.stringValue == "cloudNoModel")
        #expect(s0?["engine_probe"]?["changed_ledger"] == nil)
        #expect(s0?["previews"]?.arrayValue?.first?["changed"]?["amount"]?.intValue == 32)
        #expect(line["config"]?["explain_engine"]?.boolValue == true)
    }

    // MARK: - 8. W1a 的例句表做成的任务文件

    @Test func w1aRoutingTaskFileParsesAndRoutesLikeTheTable() async throws {
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let file = repo.appending(path: "scripts/v7/ai/eval-tasks/w1a-routing.jsonl")
        let tasks = try lines(file)
        #expect(tasks.count >= 180)
        for task in tasks { _ = try KeeperHeadlessEval.parseTask(task) }
        // 一步的题里每 15 题抽 1 题，用立刻回错的替身跑：第一跳落在哪与表里的「改后」第一跳一致。
        // 两步的题（「先说 X」）不抽：替身下第一句也回错，第二句的路可能与 W1a 单测（第一句办成了）不同（W9-NOTES 附录 B）。
        let upstream = try KeeperHeadlessEval.upstream(environment: ["ST_EVAL_UPSTREAM": "refuse"])
        var mismatches: [String] = []
        // 只抽一步、不带前提的（`needs_setup` = 表里写着「上文：…」这种替身造不出的前提，例 W-52）。
        let single = tasks.filter { task in
            (task["steps"]?.arrayValue?.count ?? 0) == 1 && !(task["tags"]?.arrayValue ?? []).contains("needs_setup")
        }
        #expect(single.count >= 170)
        for task in single.enumerated().filter({ $0.offset % 15 == 0 }).map(\.element) {
            let line = await KeeperHeadlessEval.run(task, upstream: upstream)
            let path = (line["steps"]?.arrayValue?.last?["route"]?["path"]?.stringValue) ?? "?"
            // 第四轮 W14（RULINGS H4-104「只砍抽取快路」）：联网时不再有抽取那一跳 —— 表里写着 extract / extract_then_tools 的，现在第一跳是 tools。
            // （任务文件在 `scripts/v7/` 下，归总控；这里只在比对时换算，文件本身没改。）
            let listed = task["expect"]?["first_hop"]?.stringValue ?? "?"
            let wanted = ["extract", "extract_then_tools"].contains(listed) ? "tools" : listed
            if path != wanted { mismatches.append("\(task["id"]?.stringValue ?? "?") 表 \(wanted) 实 \(path)") }
        }
        if !mismatches.isEmpty { Issue.record("第一跳对不上：\(mismatches.joined(separator: "；"))") }
    }

}

// MARK: - 假的「对面」（文件桥的另一头，照对面实际的格式）

/// 测试里的「对面」：每 0.1 秒重写一次心跳 `bridge-alive.json`（`{"time", "started", "relay_ok", "served", "failed", "last_request"}`），
/// 按文件名先后把 `requests/` 里的请求挪进 `done/`、回 `responses/resp-N.json`（`{"status", "headers", "body"}`，先写 `.tmp` 再改名；不删回复，
/// 由驱动读完删）。`diesAfterServing` = 办完几份之后整个没了（不再写心跳、不再回）。线程安全（在后台跑）。
final class W9bFarSide: @unchecked Sendable {
    let dir: URL
    private let lock = NSLock()
    private var queue: [AssistantJSON]
    private var answeringValue = true
    private var diesAfter: Int?
    private var served = 0
    private var bodies: [String] = []
    private var task: Task<Void, Never>?
    private let started = ISO8601DateFormatter().string(from: Date())

    init(dir: URL, replies: [AssistantJSON]) {
        self.dir = dir
        self.queue = replies
        let fm = FileManager.default
        for sub in ["requests", "responses", "done"] {
            try? fm.createDirectory(at: dir.appending(path: sub, directoryHint: .isDirectory), withIntermediateDirectories: true)
        }
    }

    var answering: Bool {
        get { lock.withLock { answeringValue } }
        set { lock.withLock { answeringValue = newValue } }
    }

    var replies: [AssistantJSON] {
        get { lock.withLock { queue } }
        set { lock.withLock { queue = newValue } }
    }

    var diesAfterServing: Int? {
        get { lock.withLock { diesAfter } }
        set { lock.withLock { diesAfter = newValue } }
    }

    private var dead: Bool { lock.withLock { diesAfter.map { served >= $0 } ?? false } }

    func requestBodies() -> [String] { lock.withLock { bodies } }

    func start() {
        task = Task.detached { [self] in
            while !Task.isCancelled {
                if !dead {
                    heartbeat()
                    serve()
                }
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
        }
    }

    func stop() { task?.cancel() }

    private func write(_ text: String, to url: URL) {
        let tmp = URL(fileURLWithPath: url.path + ".tmp")
        try? text.write(to: tmp, atomically: false, encoding: .utf8)
        try? FileManager.default.removeItem(at: url)
        try? FileManager.default.moveItem(at: tmp, to: url)
    }

    private func heartbeat() {
        let (n, last) = lock.withLock { (served, bodies.count) }
        let beat: AssistantJSON = ["time": .string(ISO8601DateFormatter().string(from: Date())), "started": .string(started),
                                   "relay_ok": true, "served": .number(Double(n)), "failed": 0,
                                   "last_request": .string(last == 0 ? "" : String(format: "req-%06d.json", last))]
        write(beat.rendered(), to: dir.appending(path: "bridge-alive.json"))
    }

    private func serve() {
        let fm = FileManager.default
        let requests = dir.appending(path: "requests", directoryHint: .isDirectory)
        let names = ((try? fm.contentsOfDirectory(atPath: requests.path)) ?? []).filter { $0.hasPrefix("req-") && $0.hasSuffix(".json") }.sorted()
        for name in names {
            guard answering, !dead else { return }
            let url = requests.appending(path: name)
            guard let body = try? String(contentsOf: url, encoding: .utf8) else { continue }
            let number = name.dropFirst(4).dropLast(5)
            let reply: AssistantJSON? = lock.withLock {
                bodies.append(body)
                served += 1
                return queue.isEmpty ? nil : queue.removeFirst()
            }
            try? fm.moveItem(at: url, to: dir.appending(path: "done/\(name)"))
            let response = reply ?? ["status": 500, "headers": ["content-type": "application/json"],
                                     "body": ["error": ["code": "internal_error"]]]
            write(response.rendered(), to: dir.appending(path: "responses/resp-\(number).json"))
        }
    }

    /// 一次回复：`{status: 200, headers, body: <上游原样的 message>}`（转发服务回的 JSON = 上游的 message）。
    static func message(_ content: [AssistantJSON], stop: String) -> AssistantJSON {
        ["status": 200, "headers": ["content-type": "application/json"],
         "body": ["role": "assistant", "stop_reason": .string(stop), "content": .array(content),
                  "usage": ["input_tokens": 1, "output_tokens": 1]]]
    }

    static func text(_ text: String) -> AssistantJSON { message([["type": "text", "text": .string(text)]], stop: "end_turn") }

    /// 对面没办成：`{status: 0, body: {bridge_error}}`。
    static func bridgeError(_ text: String) -> AssistantJSON { ["status": 0, "headers": [:], "body": ["bridge_error": .string(text)]] }

    /// W9EvalTests 三步那一题的三次回复。
    static func threeStepReplies() -> [AssistantJSON] {
        [message([["type": "tool_use", "id": "toolu_1", "name": "ask_choice",
                   "input": ["question": "记到哪家店？", "options": ["吃饭", "咖啡"]]]], stop: "tool_use"),
         message([["type": "tool_use", "id": "toolu_2", "name": "propose_receipt",
                   "input": ["amount": 12, "merchant": "午饭", "shop": "吃饭", "date": "2026-11-18"]]], stop: "tool_use"),
         text("记好了，上周三午饭 £12.00，在吃饭铺。")]
    }
}
