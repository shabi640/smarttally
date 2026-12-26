//
//  W13ShapeTests.swift
//  financeTests · v7 AI 接口批第四轮 · W13 云端抽取多答一格 `shape`（docs/v7/ai/W13-NOTES.md）
//
//  全部用 `ScriptedAssistantTransport`：⛔ 不连网络、不出现任何 key、不跑真 Claude。
//  ① 说明与输出结构（新段落逐字照落、例子那一行、`required` 的顺序、八个取值）；② 解码（八个值、认不得、没有）；
//  ③ 引擎（联网那只、`reply(scope: .cloud)` 直接喂，绕开放手的闸）：~~只有 verb log + purchase / split_even（读得出人数）出草稿~~ ——
//    第四轮 W14（RULINGS H4-104）起联网那一档一次抽取都不发（`cloudNoModel`），这一节改成钉住这一点；④ 没联网那条路不变；⑤ 删了（见文件末）。
//  例句与 shape 取自评测会话量过的那一臂（docs/v7/ai/win/data/win-shape-measure-20261114.jsonl 的 w2c）与回放数据里喂进去的抽取。
//  数据：稿图数据集（MockupFixture），时间钉 2026-11-24 09:41。
//

import Testing
import Foundation
import SwiftData
@testable import finance

/// 一份种好稿图数据集的内存库 + 一只接假传输的云端掌柜引擎。
@MainActor
private struct W13World {
    let context: ModelContext
    let transport: ScriptedAssistantTransport
    let engine: KeeperEngine
    let container: ModelContainer

    init(lang: String = "zh-Hans", _ steps: [ScriptedAssistantTransport.Step]) throws {
        MockupFixture.apply(settings: ())
        container = try SharedModelContainer.makeInMemoryContainer()
        context = ModelContext(container)
        try MockupFixture.seed(into: context, lang: lang)
        transport = ScriptedAssistantTransport(steps)
        let claude = ClaudeKeeperModel(transport: transport, clock: { MockupFixture.now })
        engine = KeeperEngine(model: claude, actions: SpyKeeperActions(), readiness: { true },
                              clock: { MockupFixture.now }, lang: { lang })
    }

    func cloud(_ text: String) async -> KeeperReply { await engine.reply(text, context: context, scope: .cloud) }
    func full(_ text: String) async -> KeeperReply { await engine.reply(text, context: context, scope: .full) }
}

/// 一份完整的抽取回话；`shape` 为 nil 时这一格不出现（旧回话 / 回放记录的样子）。
private func w13Extraction(verb: String = "log", shape: String?, topics: [String] = ["purchase"],
                           log: [String: String] = [:]) -> AssistantJSON {
    let base = f5Extraction(verb: verb, topics: topics, log: log)
    guard let shape, case .object(var object) = base else { return base }
    object["shape"] = .string(shape)
    return .object(object)
}

private func w13Reply(verb: String = "log", shape: String?, topics: [String] = ["purchase"], log: [String: String] = [:])
    -> ScriptedAssistantTransport.Step {
    f5ExtractReply(w13Extraction(verb: verb, shape: shape, topics: topics, log: log))
}

/// 草稿逐格比：店的 id 每个内存库各生成一份，比店名，不比 id。
private func w13Cells(_ d: ReceiptDraft?) -> ReceiptDraft? {
    guard var d else { return nil }
    d.shopID = nil
    return d
}

/// 仓库根（读 docs/ 里评测会话量过的那一版写法）。
private let w13Repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

@Suite(.v7Serial)
@MainActor
struct W13ShapeTests {

    // MARK: - ① 说明与输出结构

    /// 量过的那一版（`win-shape-wording-20261114.txt` ①）逐字照落：接在 `verb:` 那一段后面，前后各空一行。
    @Test func rulesCarryTheMeasuredShapeParagraphVerbatim() throws {
        let wording = try String(contentsOf: w13Repo.appending(path: "docs/v7/ai/win/data/win-shape-wording-20261114.txt"), encoding: .utf8)
        // 那份文件是 Windows 写的（CRLF）；Swift 里 "\r\n" 是一个字符，先换成 "\n" 再拆行。
        let paragraph = try #require(wording.replacingOccurrences(of: "\r\n", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false).first { $0.hasPrefix("shape: ") })
        let rules = try #require(ClaudeExtractPrompt.rules)
        let lines = rules.split(separator: "\n", omittingEmptySubsequences: false)
        let verbAt = try #require(lines.firstIndex { $0.hasPrefix("verb: ") })
        #expect(lines.count > verbAt + 4)
        guard lines.count > verbAt + 4 else { return }
        #expect(lines[verbAt + 1].isEmpty)
        #expect(lines[verbAt + 2] == paragraph)
        #expect(lines[verbAt + 3].isEmpty)
        #expect(lines[verbAt + 4].hasPrefix("topics: "))
        #expect(rules.components(separatedBy: "shape: what the message is in money terms").count == 2, "只出现一次")
    }

    /// 例子那一行：`"verb":"log"` 后面紧跟 `"shape":"purchase"`，读回来就是 purchase。
    @Test func exampleLineCarriesShapePurchase() throws {
        let rules = try #require(ClaudeExtractPrompt.rules)
        let exampleLine = try #require(rules.split(separator: "\n").first { $0.hasPrefix("{\"verb\"") })
        #expect(exampleLine.hasPrefix(#"{"verb":"log","shape":"purchase","topics":["lunch","dining"],"log":{"#))
        let decoded = ClaudeExtractResult(json: try AssistantJSON.parse(String(exampleLine)))
        #expect(decoded.shape == .purchase)
    }

    /// 顶层多一格 shape：必填、八选一（顺序照 ③）；`required` 的顺序就是评测会话测的那个顺序。
    @Test func schemaHasRequiredShapeWithEightValuesInOrder() throws {
        let schema = ClaudeExtractPrompt.schema
        #expect(schema["required"]?.arrayValue?.compactMap(\.stringValue) == ["verb", "shape", "topics", "log", "query", "edit", "capability"])
        let shape = schema["properties"]?["shape"]
        #expect(shape == ["enum": ["purchase", "split_even", "needs_sum", "money_in", "people", "savings", "change", "other"], "type": "string"])
        #expect(ClaudeExtractShape.allCases.map(\.rawValue) == ["purchase", "split_even", "needs_sum", "money_in", "people", "savings", "change", "other"])
        // properties 渲染出来按字母排（评测会话测的就是这个样子）。
        let rendered = schema.rendered()
        let order = ["\"capability\"", "\"edit\"", "\"log\"", "\"query\"", "\"shape\"", "\"topics\"", "\"verb\""]
            .compactMap { rendered.range(of: $0)?.lowerBound }
        #expect(order.count == 7 && order == order.sorted())
    }

    // MARK: - ② 解码

    @Test(arguments: [("purchase", ClaudeExtractShape.purchase), ("split_even", .splitEven), ("needs_sum", .needsSum),
                      ("money_in", .moneyIn), ("people", .people), ("savings", .savings), ("change", .change), ("other", .other)])
    func decodesEachShape(raw: String, shape: ClaudeExtractShape) {
        #expect(ClaudeExtractResult(json: w13Extraction(shape: raw)).shape == shape)
    }

    @Test func unknownMissingOrEmptyShapeIsNil() {
        #expect(ClaudeExtractResult(json: w13Extraction(shape: "refund")).shape == nil)
        #expect(ClaudeExtractResult(json: w13Extraction(shape: "Purchase")).shape == nil)
        #expect(ClaudeExtractResult(json: w13Extraction(shape: "")).shape == nil)
        #expect(ClaudeExtractResult(json: w13Extraction(shape: nil)).shape == nil)
        #expect(ClaudeExtractResult.abstained.shape == nil)
    }

    // MARK: - 判据本身（纯函数）

    @Test func gateMatrix() {
        #expect(KeeperShapeGate.reason(nil, evenSplitRead: false) == nil)
        for shape in ClaudeExtractShape.allCases {
            for verb in [AssistantVerb?.none] + AssistantVerb.allCases.map(Optional.some) {
                let vote = KeeperShapeVote(shape: shape, verb: verb)
                let passes = verb == .log && (shape == .purchase || shape == .splitEven)
                #expect((KeeperShapeGate.reason(vote, evenSplitRead: true) == nil) == passes, "\(shape) \(String(describing: verb))")
                if passes {
                    #expect((KeeperShapeGate.reason(vote, evenSplitRead: false) == nil) == (shape == .purchase))
                } else {
                    #expect(KeeperShapeGate.reason(vote, evenSplitRead: true) == .extractShape(shape, verb: verb))
                }
            }
        }
        #expect(KeeperEscalationReason.extractShape(.savings, verb: .log).rawValue == "extractShape:savings:log")
        #expect(KeeperEscalationReason.extractShape(.change, verb: nil).rawValue == "extractShape:change:none")
        #expect(KeeperEscalationReason.askBack.rawValue == "askBack")
        #expect(KeeperEscalationReason.extractShape(.other, verb: .log).promptsCloudOnDevice == false)
        #expect(KeeperEscalationReason.extractShape(.other, verb: .log).keepsOnDeviceLine == false)
    }

    // MARK: - ③ 引擎（联网那只）

    /// 第四轮 W14（RULINGS H4-104「只砍抽取快路」）：联网那一档引擎一次模型都不问 —— 带不带 shape、shape 是哪一类，
    /// 一律在要问模型那一刻升级 `cloudNoModel`，⛔ 一次抽取都不发。改前这一节的 8 条（savings / change / money_in / needs_sum / people /
    /// split_even 读不出人数 ⇒ 升级；purchase / split_even 读得出人数 ⇒ 草稿与没有这一格时逐格相同；单价那一道先拦）测的都是
    /// 「抽取 → 引擎出草稿」这一跳本身，联网时走不到了，删掉（docs/v7/ai/W14-NOTES.md 列了名字）。shape 那一道的纯函数见上面的 `gateMatrix`。
    @Test(arguments: [("往旅行基金存 200", "zh-Hans", "savings"), ("Netflix 17.99 now", "en", "change"), ("eBay 45", "en", "money_in"),
                      ("星巴克 32", "zh-Hans", "purchase"), ("Nando's 96 四个人 AA", "zh-Hans", "split_even")])
    func cloudEngineSendsNoExtractionWhateverTheShape(text: String, lang: String, shape: String) async throws {
        let w = try W13World(lang: lang, [w13Reply(shape: shape, log: ["merchant": "x", "category": "Other"])])
        let r = await w.cloud(text)
        #expect(w.transport.requests.isEmpty, "\(text)：联网那一档不该发抽取")
        #expect(r.outcome.draft == nil)
        // 要问模型那一刻是 `cloudNoModel`；引擎自己的规则先拦下的（例：往金库存钱）照旧是那一道的原因 —— 都交工具循环。
        #expect(r.escalation != nil, "\(text)")
        if text == "星巴克 32" { #expect(r.escalation == .cloudNoModel, "\(String(describing: r.escalation))") }
    }

    /// cat-0403「Change Netflix to £17.99」：w2c 三次都是 change / edit。
    /// 合流后（整合线 0952b224）：闸那一路（W1b · WIN-028 B2）在引擎的 `v7Reply` 里加了「改口给一个新数、又没指着哪一张 ⇒ 不新出一张开销」
    /// （`KeeperHandoff.correctsAnAmountWithoutPointing`，原因 `outOfScope`）。那一道在路由与 `logReply` **之前**，shape 那一道在 `logReply` 末尾 ——
    /// 所以这句不管有没有 shape、动词票是 edit 还是 log，都是 W1b 那道先拦，原因是 `outOfScope`、不出草稿（两道都拦，先到的给原因）。
    @Test(arguments: [("edit", String?.none), ("edit", "change"), ("log", "change"), ("log", nil)])
    func changeNetflixIsStoppedByTheCorrectionRuleFirst(verb: String, shape: String?) async throws {
        let w = try W13World(lang: "en", [w13Reply(verb: verb, shape: shape, log: ["category": "Subs", "merchant": "Netflix"])])
        let r = await w.cloud("Change Netflix to £17.99")
        #expect(r.outcome.draft == nil)
        #expect(r.escalation == .outOfScope, "\(verb) \(String(describing: shape)) → \(String(describing: r.escalation))")
    }

    // MARK: - ④ 没联网那条路

    /// 同一只引擎、同一份带 shape 的回话，`.full`（端侧 / 只有规则那一套）不拦；端侧那几只模型根本没有这一格。
    @Test func onDevicePathIsUntouched() async throws {
        let w = try W13World([w13Reply(shape: "savings", log: ["category": "Travel", "merchant": "旅行基金"])])
        let r = await w.full("往旅行基金存 200")
        if case .extractShape? = r.escalation { Issue.record("没联网那一套不该看 shape") }
        #expect(RulesOnlyKeeperModel().extractShape("星巴克 32") == nil)
        #expect(LiveKeeperModel().extractShape("星巴克 32") == nil)

        // 只有规则的那只引擎：三句话的落点与 shape 无关（这只模型没有这一格），出草稿的照出。
        MockupFixture.apply(settings: ())
        let container = try SharedModelContainer.makeInMemoryContainer()
        let context = ModelContext(container)
        try MockupFixture.seed(into: context, lang: "zh-Hans")
        let device = KeeperEngine(model: RulesOnlyKeeperModel(), actions: SpyKeeperActions(), readiness: { true },
                                  clock: { MockupFixture.now }, lang: { "zh-Hans" })
        for text in ["星巴克 32", "Nando's 96 四个人 AA", "往旅行基金存 200"] {
            let reply = await device.reply(text, context: context)
            if case .extractShape? = reply.escalation { Issue.record("\(text)：没联网不该出现 shape 的升级") }
            device.reset()
        }
        let starbucks = await device.reply("星巴克 32", context: context)
        #expect(starbucks.outcome.draft?.amount == 32)
    }

    // ⑤ 评测入口那一条（engine_probe 看得到 shape 的原因）第四轮 W14 起走不到（联网那一档不再发抽取），删掉；旁路本身见 `W9bEvalTests.explainEngineRecordsWhatTheEngineWouldDo`。
}
