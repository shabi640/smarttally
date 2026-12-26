//
//  AIF3ClaudeKeeperModelTests.swift
//  financeTests · v7 AI 接口批 · F3 云端抽取（契约 docs/v7/ai/AI-CONTRACTS.md §2.17）
//
//  全部用 `ScriptedAssistantTransport`（脚本化假传输）：⛔ 不连网络、不出现任何 key、不跑真 Claude（RULINGS A8）。
//  验的是：① 五跳一次请求；② 脚本回放的抽取结果经 1.0 规则层得到的草稿 / 查询 / 请求，与「同一份 raw 直接喂规则层」逐值相等；
//  ③ 连不上时 `takeFailure()` 有值、同一句不发第二次；④ 读不出（拒答 / 撞上限 / 不是 JSON）= 模型那几票弃权；
//  ⑤ 请求的形状（extract 路线、两个 text 块、钉死字段一个不带）与 `system` / 输出结构逐字节相同；⑥ 输出结构只用支持的写法。
//  数据：稿图数据集（MockupFixture），时间钉 2026-11-24 09:41（不改全局时钟）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

/// 一份种好稿图数据集的内存库 + 一只接假传输的云端掌柜。
@MainActor
private struct F3World {
    let container: ModelContainer
    let context: ModelContext
    let transport: ScriptedAssistantTransport
    let claude: ClaudeKeeperModel
    let engine: KeeperEngine
    let eval: AssistantEvalState
    let lang: String

    init(lang: String = "zh-Hans", _ steps: [ScriptedAssistantTransport.Step] = []) throws {
        MockupFixture.apply(settings: ())
        container = try SharedModelContainer.makeInMemoryContainer()
        context = ModelContext(container)
        try MockupFixture.seed(into: context, lang: lang)
        self.lang = lang
        transport = ScriptedAssistantTransport(steps)
        let eval = AssistantEvalState()
        self.eval = eval
        let claude = ClaudeKeeperModel(transport: transport, clock: { MockupFixture.now })
        claude.eval = eval
        self.claude = claude
        engine = KeeperEngine(model: claude, actions: SpyKeeperActions(), readiness: { true },
                              clock: { MockupFixture.now }, lang: { lang })
    }

    var manager: TransactionManager { TransactionManager(context: context) }

    /// 与 `KeeperEngine.World` 同口径的两份名单（路由那一跳的入参）。
    var shops: [KeeperRules.ShopName] { KeeperFacts.shopNames(context: context) }
    var names: [String] { shops.flatMap { [$0.canonical, $0.zh, $0.en] } + KeeperFacts.merchantNames(context: context) }
    var runtime: AssistantRouterRules.RuntimeNames {
        let templates = (try? context.fetch(FetchDescriptor<RecurringTemplate>())) ?? []
        return AssistantRouterRules.RuntimeNames(categories: shops.flatMap { [$0.canonical, $0.zh] }, accounts: [],
                                                 templates: templates.flatMap { [$0.merchant] + ($0.note.map { [$0] } ?? []) })
    }

    func say(_ text: String) async -> KeeperOutcome { await engine.handle(text, context: context) }
    func route(_ text: String) async -> AssistantRoute { await claude.route(text, names: names, runtime: runtime) }
    func rulesOnlyRoute(_ text: String) async -> AssistantRoute {
        await RulesOnlyKeeperModel().route(text, names: names, runtime: runtime)
    }
}

/// 一份完整的抽取结果（没给的格一律 ""，键与输出结构逐一对应）。
private func extraction(verb: String = "log", topics: [String] = [], log: [String: String] = [:],
                        query: [String: String] = [:], edit: [String: String] = [:], capability: String = "") -> AssistantJSON {
    var object: [String: AssistantJSON] = ["verb": .string(verb), "topics": .array(topics.map { .string($0) }),
                                           "capability": .string(capability)]
    let given = ["log": log, "query": query, "edit": edit]
    for section in ClaudeExtractPrompt.sections {
        var fields: [String: AssistantJSON] = [:]
        for plan in section.plans { fields[plan.name] = .string(given[section.key]?[plan.name] ?? "") }
        object[section.key] = .object(fields)
    }
    return .object(object)
}

/// 一次回复：先一个空的 thinking 块（Haiku 5.5 思考默认开、文本默认不回，只有签名），再一个 text 块装 JSON。
private func reply(_ json: AssistantJSON, stop: AssistantCloudResponse.StopReason = .endTurn) -> ScriptedAssistantTransport.Step {
    .reply(AssistantCloudResponse(content: [["type": "thinking", "thinking": "", "signature": "c2lnbmF0dXJl"],
                                            ["type": "text", "text": .string(json.rendered())]],
                                  stopReason: stop, usage: AssistantUsage(inputTokens: 300, cacheReadTokens: 900, outputTokens: 120)))
}

@Suite(.v7Serial)
@MainActor
struct AIF3ClaudeKeeperModelTests {

    // MARK: - ① 五跳一次请求（经掌柜引擎）

    @Test func loggingASentenceSendsOneRequest() async throws {
        let w = try F3World([reply(extraction(verb: "log", topics: ["coffee"],
                                              log: ["merchant": "星巴克", "category": "Coffee"],
                                              query: ["merchant": "星巴克"], edit: ["merchant": "星巴克"]))])
        let out = await w.say("星巴克 32")
        let d = try #require(out.draft)
        #expect(d.merchant == "星巴克")
        #expect(d.amount == 32)
        #expect(d.shopName == "Coffee")
        #expect(w.transport.requests.count == 1)
        #expect(w.eval.modelCalls == 1)
        #expect(w.claude.takeFailure() == nil)
    }

    @Test func askingANumberSendsOneRequest() async throws {
        let w = try F3World([reply(extraction(verb: "query", topics: ["spending"],
                                              query: ["aggregate": "total", "period": "thisPeriod", "category": "Coffee"]))])
        try MockupFixture.seedAfterKeeperEntry(context: w.context, lang: w.lang)
        let out = await w.say("这个月咖啡多少")
        let a = try #require(out.answer)
        #expect(a.big == "£73.80")
        #expect(w.transport.requests.count == 1)
    }

    /// 「记还是问」的贴纸点完之后用的是上一句的结果：三句话、一次请求。
    @Test func chipsFollowUpReusesTheSameResult() async throws {
        // 只给动词票、不给标签票 ⇒ 规则层「模型独票就问」⇒ 摆 chips（AssistantRouterRules.decideWithEvidence）。
        let w = try F3World([reply(extraction(verb: "log", topics: [],
                                              log: ["merchant": "星巴克", "category": "Coffee"]))])
        let first = await w.say("星巴克")
        #expect(first.followUpChips == KeeperCopy.unclear("zh-Hans").chips)
        let second = await w.say("记一笔")
        #expect(second.followUpQuestion == KeeperCopy.howMuch("zh-Hans"))
        let third = await w.say("32")
        let d = try #require(third.draft)
        #expect(d.merchant == "星巴克")
        #expect(d.shopName == "Coffee")
        #expect(w.transport.requests.count == 1)
    }

    /// AA 句：「记」那一跳读剪掉人数的那一句（`KeeperEngine.logReply`），同一份结果也按那一句登记。
    @Test func splitSentenceStillOneRequest() async throws {
        let w = try F3World([reply(extraction(verb: "log", topics: ["dining"],
                                              log: ["merchant": "Nando's", "category": "Food"]))])
        let out = await w.say("Nando's 96 四个人 AA")
        let d = try #require(out.draft)
        #expect(d.aa?.people == 4)
        #expect(d.shopName == "Food")
        #expect(w.transport.requests.count == 1)
    }

    // MARK: - ② 抽取结果经规则层（与同一份 raw 直接喂规则层逐值相等）

    @Test func modelCategoryFillsWhatRulesCannotAndZhNameFoldsBack() async throws {
        let said = "在角落小馆吃了 18"
        // 模型挑的是上下文里的中文名「吃饭」；规则层只认规范名「Food」⇒ 折回去。
        let w = try F3World([reply(extraction(verb: "log", topics: ["dining"],
                                              log: ["merchant": "角落小馆", "category": "吃饭"]))])
        _ = await w.route(said)
        let m = w.manager
        let got = try await w.claude.sentence(said, manager: m, homeCurrency: "GBP")
        let expected = LedgerSentenceExtractor.applyingCategoryRule(
            to: LedgerSentenceRules.resolve(utterance: said, raw: ["merchant": "角落小馆", "category": "Food"],
                                            categories: m.getAllCategoryNames(), currencies: m.recentCurrencies(limit: 6),
                                            accounts: [], homeCurrency: "GBP"),
            manager: m)
        #expect(got == expected)
        #expect(got.category == "Food")
        let rulesOnly = try await RulesOnlyKeeperModel().sentence(said, manager: m, homeCurrency: "GBP")
        #expect(rulesOnly.category != "Food", "规则层自己读不出这一格，模型那一票才有意义")
        #expect(w.transport.requests.count == 1)
    }

    /// 模块闸与端侧一致（`LedgerSentenceExtractor` 私有那一层的三格）：v7 里储值卡 / 计次砍了 ⇒ 充值档、次数被摘；
    /// 别的档位（借贷）和共享标照旧。期望 = 同一份 raw 直接喂规则层、再按端侧的条件摘掉那几格、再套分类规则。
    @Test func moduleGatesMatchTheOnDevicePath() async throws {
        #expect(ModuleToggle.selectableKinds().contains(.topUp) == false, "v7 shim：储值卡砍了")
        #expect(ModuleToggle.sessionCountRowVisible() == false, "v7 shim：计次砍了")
        let cases: [(said: String, raw: [String: String])] = [
            ("健身卡充了 500", ["merchant": "健身卡"]),
            ("上了一节课 200", [:]),
            ("借给阿明 200", ["merchant": "阿明"]),
        ]
        for c in cases {
            let w = try F3World([reply(extraction(verb: "log", log: c.raw))])
            _ = await w.route(c.said)
            let m = w.manager
            let got = try await w.claude.sentence(c.said, manager: m, homeCurrency: "GBP")
            let ungated = LedgerSentenceRules.resolve(utterance: c.said, raw: c.raw, categories: m.getAllCategoryNames(),
                                                      currencies: m.recentCurrencies(limit: 6), accounts: [], homeCurrency: "GBP")
            var gated = ungated
            if let kind = gated.kind, !ModuleToggle.selectableKinds(m.defaults).contains(kind) { gated.kind = nil }
            if gated.sessionCount != nil, !ModuleToggle.sessionCountRowVisible(m.defaults) { gated.sessionCount = nil }
            let expected = LedgerSentenceExtractor.applyingCategoryRule(to: gated, manager: m)
            #expect(got == expected, "\(c.said)")
            #expect(got.amount == ungated.amount, "\(c.said)：金额不受模块闸影响")
            #expect(got.shared == ungated.shared, "\(c.said)：AA 模块开着，共享标照旧")
            #expect(got.sessionCount == nil, "\(c.said)")
            switch c.said {
            case "健身卡充了 500":
                #expect(ungated.kind == .topUp, "前提：规则层读出了充值档")
                #expect(got.kind == nil)
            case "上了一节课 200":
                #expect(ungated.sessionCount == 1, "前提：规则层读出了次数")
            default:
                #expect(ungated.kind == .loan, "前提：规则层读出了借贷档")
                #expect(got.kind == .loan, "借贷模块开着，档位照旧")
            }
            // 同一份口径就是端侧 `LedgerSentenceExtractor` 的口径：云端的公开闸函数对拍一遍。
            #expect(ClaudeKeeperModel.moduleGated(ungated, defaults: m.defaults) == gated, "\(c.said)")
        }
    }

    /// 模型编了一个句子里没有的店名：规则层的商户闸照旧挡下（校验一个字没动）。
    @Test func inventedMerchantIsStillGatedByRules() async throws {
        let said = "午饭 18"
        let w = try F3World([reply(extraction(verb: "log", log: ["merchant": "Maple Cafe", "category": "Food"]))])
        _ = await w.route(said)
        let got = try await w.claude.sentence(said, manager: w.manager, homeCurrency: "GBP")
        #expect(got.merchant != "Maple Cafe")
    }

    @Test func queryRawFeedsTheRulesLayer() async throws {
        let said = "上个月咖啡花了多少"
        let w = try F3World([reply(extraction(verb: "query", topics: ["spending"],
                                              query: ["aggregate": "total", "period": "lastPeriod", "category": "咖啡"]))])
        _ = await w.route(said)
        let m = w.manager
        let got = try await w.claude.query(said, manager: m, today: "2026-11-24")
        let expected = LedgerQueryRules.resolve(utterance: said,
                                                raw: ["aggregate": "total", "period": "lastPeriod", "category": "Coffee"],
                                                categories: m.getAllCategoryNames(),
                                                currencies: LedgerQueryExtractor.currencyCandidates(m), accounts: [],
                                                merchants: LedgerQueryExtractor.merchantCandidates(m))
        #expect(got == expected)
        #expect(got.period == .lastPeriod)
        #expect(w.transport.requests.count == 1)
    }

    @Test func editRawFeedsTheRulesLayerWithFoldedTarget() async throws {
        let said = "把上个月星巴克的都改到吃饭"
        let w = try F3World([reply(extraction(verb: "edit",
                                              edit: ["action": "recategorize", "period": "lastPeriod",
                                                     "merchant": "星巴克", "targetCategory": "吃饭"]))])
        _ = await w.route(said)
        let m = w.manager
        let got = try await w.claude.edit(said, manager: m, today: "2026-11-24")
        let expected = LedgerEditRules.resolve(utterance: said,
                                               raw: ["action": "recategorize", "period": "lastPeriod",
                                                     "merchant": "星巴克", "targetCategory": "Food"],
                                               categories: m.getAllCategoryNames(), accounts: [],
                                               merchants: LedgerQueryExtractor.merchantCandidates(m))
        #expect(got == expected)
        #expect(got.action == .recategorize)
        // ⚠️ 不断言 targetCategory：规则层对「目标分类」还有自己的闸（原话里得说出那个分类名），这句里说的是中文「吃饭」，
        //    闸后为空 —— 那是规则层的落点（KeeperEngine.editReply 接着用 KeeperRules.targetShop 从原话里认店），本单元只保证喂法一致。
        #expect(w.transport.requests.count == 1)
    }

    /// 路由：模型的动词票 + 标签票交给 1.0 的 `decide`，与直接调 `decide` 同一个落点。
    @Test func routeIsTheRulesDecisionWithBothVotes() async throws {
        let said = "星巴克"
        let w = try F3World([reply(extraction(verb: "query", topics: ["coffee"]))])
        let got = await w.route(said)
        let expected = AssistantRouterRules.decide(utterance: said, tags: ["coffee"], modelVerb: .query,
                                                   names: w.names, runtime: w.runtime)
        #expect(got == expected)
        #expect(got != (await w.rulesOnlyRoute(said)), "两票都在时模型那一票能定案（规则层自己是 chips）")
    }

    /// 配：只在候选里挑（候选多于一条时上下文才带 capability_options）；挑了候选外的 = 没挑。
    @Test func capabilityPicksOnlyInsideTheOptions() async throws {
        let probe = try F3World()
        let allKeys = CapabilityKey.allCases.map(\.rawValue)
        let candidates = probe.runtime.templates + ["改一下预算", "预算", "分类", "提醒", "change my budget", "rent", "Rent"]
        let runtime = probe.runtime
        let multi = candidates.first(where: { AssistantCapabilityMatcher.options(for: $0, allKeys: allKeys, runtime: runtime).count > 1 })
        let said = try #require(multi, "夹具里要有一句候选多于一条的话")
        let options = AssistantCapabilityMatcher.options(for: said, allKeys: allKeys, runtime: probe.runtime)

        let w = try F3World([reply(extraction(verb: "configure", capability: options[1]))])
        _ = await w.route(said)
        let context = try AssistantJSON.parse(w.transport.requests.first?.messages.first?["content"]?.arrayValue?.first?["text"]?.stringValue ?? "")
        #expect(context["capability_options"]?.arrayValue?.compactMap(\.stringValue) == options)
        #expect(await w.claude.capability(said, allKeys: allKeys, runtime: w.runtime) == options[1])

        let outside = try F3World([reply(extraction(verb: "configure", capability: "notAKey"))])
        _ = await outside.route(said)
        #expect(await outside.claude.capability(said, allKeys: allKeys, runtime: outside.runtime) == nil)
        #expect(outside.transport.requests.count == 1)
    }

    // MARK: - ③ 连不上

    @Test func offlineRecordsTheFailureAndDoesNotResendTheSameSentence() async throws {
        let said = "这个月咖啡多少"
        let w = try F3World([.fail(.offline)])
        #expect(await w.route(said) == .unclear)
        let got = try await w.claude.query(said, manager: w.manager, today: "2026-11-24")
        let rulesOnly = try await RulesOnlyKeeperModel().query(said, manager: w.manager, today: "2026-11-24")
        #expect(got == rulesOnly)
        #expect(w.transport.requests.count == 1)
        #expect(w.claude.takeFailure() == .offline)
        #expect(w.claude.takeFailure() == nil)
        #expect(w.eval.modelCalls == 0)
    }

    @Test func offlineThroughTheEngineLeavesAFailureForTheConversation() async throws {
        let w = try F3World([.fail(.quotaExceeded(retryAfter: 3600))])
        _ = await w.say("星巴克 32")
        #expect(w.claude.takeFailure() == .quotaExceeded(retryAfter: 3600))
        #expect(w.transport.requests.count == 1)
    }

    /// 「再试一次」= 同一句再提交一遍：`route` 每次都重新发。
    @Test func retryAfterOfflineSendsAgain() async throws {
        let w = try F3World([.fail(.offline), reply(extraction(verb: "log", topics: ["coffee"],
                                                               log: ["merchant": "星巴克", "category": "Coffee"]))])
        _ = await w.say("星巴克 32")
        #expect(w.claude.takeFailure() == .offline)
        let again = await w.say("星巴克 32")
        #expect(again.draft?.shopName == "Coffee")
        #expect(w.claude.takeFailure() == nil)
        #expect(w.transport.requests.count == 2)
    }

    // MARK: - ④ 读不出 = 弃权

    @Test func refusalTruncationAndGarbageAbstain() async throws {
        let garbage = AssistantCloudResponse(content: [["type": "text", "text": "I can't fill that in."]], stopReason: .endTurn)
        let w = try F3World([reply(extraction(verb: "query", topics: ["coffee"]), stop: .refusal),
                             reply(extraction(verb: "query", topics: ["coffee"]), stop: .maxTokens),
                             .reply(garbage)])
        for said in ["星巴克", "咖啡上个月", "星巴克 32"] {
            #expect(await w.route(said) == (await w.rulesOnlyRoute(said)), "弃权 = 规则层自己的落点")
            #expect(w.claude.takeFailure() == nil, "读不出不算连不上")
        }
        #expect(w.eval.modelCalls == 3)
        #expect(w.transport.requests.count == 3)
    }

    @Test func emptySentenceIsOutOfScopeWithoutACall() async throws {
        let w = try F3World()
        #expect(await w.route("   ") == .outOfScope)
        #expect(w.transport.requests.isEmpty)
    }

    // MARK: - ⑤ 请求的形状与字节

    @Test func requestIsExtractWithStaticSystemAndTwoTextBlocks() async throws {
        let said = "这个月花了多少"
        let w = try F3World([reply(extraction(verb: "query", topics: ["spending"],
                                              query: ["aggregate": "total", "period": "thisPeriod"]))])
        _ = await w.route(said)
        let request = try #require(w.transport.requests.first)
        #expect(request.route == .extract)
        #expect(request.tools == nil)
        #expect(request.system == ClaudeExtractPrompt.system)
        #expect(request.outputFormat == ClaudeExtractPrompt.outputFormat)
        #expect(request.messages.count == 1)
        let message = try #require(request.messages.first)
        #expect(message.keys == ["role", "content"])
        #expect(message["role"]?.stringValue == "user")
        let blocks = message["content"]?.arrayValue ?? []
        #expect(blocks.count == 2)
        for block in blocks {
            #expect(block.keys == ["type", "text"])
            #expect(block["type"]?.stringValue == "text")
        }
        let line = blocks.first?["text"]?.stringValue ?? ""
        let context = try AssistantJSON.parse(line)
        #expect(context.keys == ["today", "categories"])
        #expect(context["today"]?.stringValue == "2026-11-24")
        let categories = context["categories"]?.arrayValue?.compactMap(\.stringValue) ?? []
        #expect(categories.contains("Coffee"))
        #expect(categories.contains("咖啡"))
        #expect(line.contains("星巴克") == false, "账本里的商户名单不出设备")
        #expect(blocks.last?["text"]?.stringValue == said)
        // App 只带转发服务允许的那几样；钉死的字段一个不带（relay/PROTOCOL.md §8.1 / §8.2）。
        #expect(request.body.keys == ["route", "system", "messages", "output_format"])
        let rendered = request.body.rendered()
        for pinned in ["\"model\"", "max_tokens", "\"thinking\"", "effort", "context_management", "temperature", "betas", "fallbacks"] {
            #expect(rendered.contains(pinned) == false, "请求体里不该有 \(pinned)")
        }
        // system 块只收 type / text / cache_control，缓存只用 5 分钟档。
        let system = try #require(request.system.first)
        #expect(system.keys == ["type", "text", "cache_control"])
        #expect(system["cache_control"] == ["type": "ephemeral"])
    }

    /// 固定说明 + 输出结构对所有用户逐字节相同：两个账本（中 / 英）、三句不同的话，字节一样。
    @Test func systemAndSchemaAreByteIdenticalAcrossUsers() async throws {
        let zh = try F3World([reply(extraction()), reply(extraction())])
        let en = try F3World(lang: "en", [reply(extraction())])
        _ = await zh.route("星巴克 32")
        _ = await zh.route("这个月咖啡多少")
        _ = await en.route("how much coffee this month")
        let requests = zh.transport.requests + en.transport.requests
        #expect(requests.count == 3)
        let systems = Set(requests.map { AssistantJSON.array($0.system).rendered() })
        let formats = Set(requests.map { $0.outputFormat?.rendered() ?? "" })
        #expect(systems.count == 1)
        #expect(formats.count == 1)
        let rules = try #require(ClaudeExtractPrompt.rules)
        #expect(requests.first?.system.first?["text"]?.stringValue == rules)
        #expect(rules.contains("2026") == false, "固定说明里不放日期")
    }

    // MARK: - ⑥ 输出结构

    /// 只用 claude-api 资料列为支持的写法；每个对象 additionalProperties: false 且全部 required。
    @Test func schemaUsesOnlySupportedKeywords() throws {
        let allowed: Set<String> = ["type", "properties", "required", "additionalProperties", "enum", "items"]
        func walk(_ node: AssistantJSON, _ path: String) {
            #expect(node.keys.isSubset(of: allowed), "\(path) 用了不支持的写法：\(node.keys.subtracting(allowed))")
            if node["type"]?.stringValue == "object" {
                #expect(node["additionalProperties"] == false, "\(path) 缺 additionalProperties: false")
                let properties = node["properties"]?.objectValue ?? [:]
                let required = Set(node["required"]?.arrayValue?.compactMap(\.stringValue) ?? [])
                #expect(required == Set(properties.keys), "\(path) 的 required 不是全部格")
                for (name, child) in properties { walk(child, "\(path).\(name)") }
            }
            if let items = node["items"] { walk(items, "\(path)[]") }
        }
        walk(ClaudeExtractPrompt.schema, "$")
        #expect(ClaudeExtractPrompt.outputFormat.keys == ["type", "schema"])
        #expect(ClaudeExtractPrompt.outputFormat["type"]?.stringValue == "json_schema")
    }

    /// 每一格的名字与封闭取值就是 1.0 规则层读的那一格（字段清单只读、照表生成）。
    @Test func schemaFieldsAreTheRulesLayerFields() throws {
        let schema = ClaudeExtractPrompt.schema
        #expect(Set(schema.keys) == ["type", "properties", "required", "additionalProperties"])
        #expect(Set(schema["properties"]?.keys ?? []) == ["verb", "shape", "topics", "log", "query", "edit", "capability"])   // W13 多一格 shape
        #expect(schema["properties"]?["verb"]?["enum"]?.arrayValue?.compactMap(\.stringValue) == AssistantVerb.allCases.map(\.rawValue))
        let tables: [(String, [DeltaFieldPlan])] = [("log", LedgerSentenceSchema.fieldPlans), ("query", LedgerQuerySchema.fieldPlans),
                                                    ("edit", LedgerEditSchema.fieldPlans)]
        for (key, plans) in tables {
            let fields = schema["properties"]?[key]?["properties"]?.objectValue ?? [:]
            let kept = plans.filter { $0.name != "account" }
            #expect(Set(fields.keys) == Set(kept.map(\.name)), "\(key) 的格")
            for plan in kept {
                if case .fixed(let options) = plan.shape {
                    #expect(fields[plan.name]?["enum"]?.arrayValue?.compactMap(\.stringValue) == options + [""], "\(key).\(plan.name)")
                } else {
                    #expect(fields[plan.name] == ["type": "string"], "\(key).\(plan.name)")
                }
            }
        }
        // 卡名单在 v7 掌柜里恒为空（规则层读不了这一格）⇒ 不进结构。
        #expect(schema["properties"]?["edit"]?["properties"]?["account"] == nil)
    }

    /// 固定说明讲到了每一格、每一个封闭取值；里面那份完整示例逐格对得上输出结构。
    @Test func rulesTextCoversEveryFieldAndItsExampleMatchesTheSchema() throws {
        let rules = try #require(ClaudeExtractPrompt.rules)
        for word in ClaudeExtractPrompt.verbOptions + ["topics", "capability", "capability_options", "today", "categories"] {
            #expect(rules.contains(word), "说明里没讲到 \(word)")
        }
        for section in ClaudeExtractPrompt.sections {
            #expect(rules.contains("\(section.key), "), "说明里没有 \(section.key) 那一段")
            for plan in section.plans {
                #expect(rules.contains("- \(plan.name):") || rules.contains("\(plan.name)"), "说明里没讲到 \(section.key).\(plan.name)")
                if case .fixed(let options) = plan.shape {
                    for option in options { #expect(rules.contains(option), "说明里没讲到 \(section.key).\(plan.name) = \(option)") }
                }
            }
        }
        let exampleLine = try #require(rules.split(separator: "\n").first { $0.hasPrefix("{\"verb\"") })
        let example = try AssistantJSON.parse(String(exampleLine))
        #expect(example.keys == Set(ClaudeExtractPrompt.schema["properties"]?.keys ?? []))
        for section in ClaudeExtractPrompt.sections {
            #expect(example[section.key]?.keys == Set(section.plans.map(\.name)), "示例的 \(section.key) 段")
        }
        // 示例读回来就是一份完整的结果（解码不丢格）。
        let decoded = ClaudeExtractResult(json: example)
        #expect(decoded.verb == .log)
        #expect(decoded.log == ["merchant": "Maple Cafe", "category": "Food"])
    }

    /// 固定部分的字节数（写进 F3-NOTES；改一个字这里就红，记得同步交付说明）。
    /// 第四轮 W13（多一格 shape，docs/v7/ai/W13-NOTES.md）：说明 5,708 → 6,990、system 5,931 → 7,229、format 1,681 → 1,807、schema 1,649 → 1,775。
    /// 题 443 `bdbd8cde`（「垫」按替谁垫分两种：reimbursable 改成替公司 / 老板垫的，loan 多一句「替点了名的人垫的钱也算」；规则里改两句）：说明 6,990 → 7,062、system 7,229 → 7,301，format / schema 不变。
    @Test func fixedBytesArePinned() throws {
        let rules = try #require(ClaudeExtractPrompt.rules)
        let system = try #require(ClaudeExtractPrompt.system)
        #expect(Data(rules.utf8).count == 7_062)
        #expect(AssistantJSON.array(system).renderedData().count == 7_301)
        #expect(ClaudeExtractPrompt.outputFormat.renderedData().count == 1_807)
        #expect(ClaudeExtractPrompt.schema.renderedData().count == 1_775)
    }

    /// 解码：空串当没有、结构外的键不读、标签只取三个。
    @Test func decodingDropsEmptiesAndExtras() throws {
        var json = extraction(verb: "edit", topics: ["a", "b", "c", "d", " "], edit: ["action": "delete", "merchant": "  "])
        if case .object(var o) = json {
            o["extra"] = "x"
            if case .object(var e)? = o["edit"] { e["account"] = "Gym card"; o["edit"] = .object(e) }
            json = .object(o)
        }
        let r = ClaudeExtractResult(json: json)
        #expect(r.verb == .edit)
        #expect(r.topics == ["a", "b", "c"])
        #expect(r.edit == ["action": "delete"])
        #expect(r.log.isEmpty)
        #expect(r.capability == nil)
    }
}
