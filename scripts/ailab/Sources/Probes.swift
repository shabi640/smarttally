//
//  Probes.swift — 六组承重探针
//
//  每个探针产出一份 **body**（纯确定性事实，逐行进 golden 逐字节比）与一份
//  **console 附注**（含耗时等不确定量，只上屏、不进 golden）。
//  ⛔ body 里禁止出现时间戳、耗时、随机数、字典遍历顺序——任何非确定量都会让门假红。
//
//  ⭐ **schema / prompt / 路由判据全部来自生产源码**（run.sh 源级编译进来）：
//     `AssistantDeltaSchema` / `AssistantRouter` / `AssistantRouterRules` /
//     `AssistantCapabilityMatcher` / `AssistantModelOptions`。
//     评测台自己只保留一处 schema：P2-A 那个「同一组取值、两种排列」的对照 ——
//     它测的是**模型的性质**（枚举顺序偏置），不是生产代码的行为，生产侧也不该有
//     一个「把 anyOf 倒过来排」的入口。
//

import Foundation
import FoundationModels

struct ProbeResult {
    let id: String
    let title: String
    /// 进 golden 的确定性行
    var body: [String] = []
    /// 只上屏的附注（耗时等）
    var notes: [String] = []
}

enum Probes {

    static let options = AssistantModelOptions.standard

    // MARK: - 通用：一次受约束生成（每次全新 session，无状态）

    /// ⭐ 每次调用都开**全新 session** —— P3 在这里被重新验证，这是生产侧的默认姿势。
    static func generate(prompt: String,
                         schema: GenerationSchema,
                         model: SystemLanguageModel = .default) async -> Result<GeneratedContent, Error> {
        do {
            let session = LanguageModelSession(model: model)
            let response = try await session.respond(to: prompt, schema: schema, options: options)
            // ⭐ usage 量具（2026-09-23，T5(e) 并入）：把 `Response.usage`（SDK 27 API）打到
            //   **stderr** 一行 JSON —— `USAGE {"in":…,"cached":…,"out":…,"reasoning":…,"promptChars":…}`。
            //   ⛔ 只走 stderr：golden 逐字节比的是 stdout 正文，量具一个字都不能漏进去
            //   （T5(e) 实测：加上这行之后 P4/P5/P7/P8/P9 五份正文与基线 IDENTICAL）。
            //   ⚠️ 只在 macOS 27 宿主上有输出；26.x 上静默（二进制仍钉 -target macos26.0）。
            //   读法：`scripts/ailab/run.sh 2>usage.log && grep '^USAGE ' usage.log`。
            //   它回答「一次调用吃多少上下文」：2026-09-22 Core Advanced（8192）档量到
            //   单次 in+out 最大 879（P8）、cached / reasoning 恒 0（每跳全新 session）。
            if #available(macOS 27.0, *) {
                let u = response.usage
                let line = "USAGE {\"in\":\(u.input.totalTokenCount),\"cached\":\(u.input.cachedTokenCount),"
                    + "\"out\":\(u.output.totalTokenCount),\"reasoning\":\(u.output.reasoningTokenCount),"
                    + "\"promptChars\":\(prompt.count)}\n"
                FileHandle.standardError.write(Data(line.utf8))
            }
            return .success(response.content)
        } catch {
            return .failure(error)
        }
    }

    /// 一条能力的 delta 抽取（**整条链路都走生产代码**）。
    static func extractDelta(text: String,
                             capability: String,
                             corpus: DeltaCorpus,
                             state: String? = nil) async -> (delta: LabDelta, error: String?) {
        let plans = AssistantDeltaSchema.fieldPlans(for: capability)
        var delta = LabDelta(values: [:], order: plans.map(\.name))
        guard !plans.isEmpty else { return (delta, "NO-FIELDS(\(capability))") }

        var vocabulary: [DeltaRuntimeVocabulary: [String]] = [:]
        for source in DeltaRuntimeVocabulary.allCases {
            if let words = corpus.vocabulary[source.rawValue] { vocabulary[source] = words }
        }

        let schema: GenerationSchema?
        do { schema = try AssistantDeltaSchema.schema(plans, vocabulary: vocabulary) } catch {
            return (delta, "SCHEMA-FAILED(\(Lab.errorTag(error)))")
        }
        guard let schema else { return (delta, "SCHEMA-EMPTY(\(capability))") }

        let prompt = AssistantDeltaSchema.prompt(
            utterance: text,
            task: AssistantDeltaSchema.taskDescription(for: capability),
            state: state,
            today: corpus.today)

        switch await generate(prompt: prompt, schema: schema) {
        case .success(let content):
            // ⭐⭐ **代码侧先验跟在解码之后**（2026-09-02 波 3）——⛔ 别把它省掉：
            //   生产链路（`AssistantDeltaExtractor.extract`）走的就是这两步，
            //   而波 2 那两条在案失败的修法**整条住在** `AssistantDeltaSchema.codePriors`。
            //   少这一行 = 评测台量的不再是生产行为。
            // ⭐ 2026-10-19（B097 ⑤）：「今天」与 prompt 同一个串（生产那一侧 `AssistantDeltaExtractor` 同日跟上）。
            delta.values = AssistantDeltaSchema.codePriors(
                AssistantDeltaSchema.decode(content, plans: plans),
                utterance: text, capability: capability, vocabulary: vocabulary, today: corpus.today)
            // ⭐⭐ **集合型那一格由 `decodeLists` 取**（2026-09-02 波 5 收账批）——
            //   ⛔ 少这一行评测台在**结构上**量不到它：`decode` 对 `.runtimeSet`
            //   明写 `continue`，于是 `values[那一格]` 恒 nil，非空期望恒 FAIL、
            //   golden 上还会印成「模型没填」（而模型可能填对了）。
            //   ⚠️ ⛔ 别把它塞进 `codePriors` 过一遍：那一份吃的是单值那张表。
            delta.lists = AssistantDeltaSchema.decodeLists(content, plans: plans)
            return (delta, nil)
        case .failure(let error):
            return (delta, Lab.errorTag(error))
        }
    }

    // MARK: - P1 温度 0 确定性

    static func determinism(corpus: DeltaCorpus) async -> ProbeResult {
        var r = ProbeResult(id: "P1", title: "温度 0 确定性（同 prompt × N 次逐字节一致）")
        guard let c = corpus.cases.first(where: { $0.id == corpus.determinism.caseId }) else {
            r.body.append("ERROR: corpus.determinism.caseId 指向不存在的 case")
            return r
        }
        var renders: [String] = []
        let started = Date()
        for _ in 0..<corpus.determinism.repeats {
            let result = await extractDelta(text: c.text, capability: c.capability, corpus: corpus)
            renders.append(result.error.map { "ERROR: \($0)" } ?? result.delta.canonical)
        }
        let unique = Set(renders)
        r.body.append("case            : \(c.id)")
        r.body.append("capability      : \(c.capability)")
        r.body.append("repeats         : \(corpus.determinism.repeats)")
        r.body.append("distinct outputs: \(unique.count)")
        r.body.append("verdict         : \(unique.count == 1 ? "DETERMINISTIC" : "NON-DETERMINISTIC")")
        for (i, render) in renders.enumerated() {
            r.body.append("run[\(i + 1)]          : \(render)")
        }
        r.notes.append("耗时 \(elapsed(started))，\(corpus.determinism.repeats) 次调用")
        return r
    }

    // MARK: - P2 枚举顺序偏置 + 域外瞎编面

    /// ⚠️ 这是评测台**唯一**自带 schema 的地方：它要把同一组取值按两种排列各喂一次，
    /// 而生产代码不该有「把 anyOf 倒过来排」这种入口。prompt 仍然用生产的那一份。
    private static func verbChoiceSchema(order: [String]) throws -> GenerationSchema {
        let root = DynamicGenerationSchema(
            name: "intent",
            description: nil,
            properties: [
                .init(name: "verb",
                      description: "Which capability of the expense-tracking app this message is asking for.",
                      schema: DynamicGenerationSchema(name: "verb", description: nil, anyOf: order),
                      isOptional: false)
            ])
        return try GenerationSchema(root: root, dependencies: [])
    }

    static func enumBias(oos: OutOfScopeCorpus, delta: DeltaCorpus) async -> ProbeResult {
        var r = ProbeResult(id: "P2", title: "枚举顺序偏置 / 域外输入的瞎编面")
        let forward = AssistantVerb.allCases.map(\.rawValue)
        let reversed = Array(forward.reversed())

        let schemaF: GenerationSchema, schemaR: GenerationSchema
        do {
            schemaF = try verbChoiceSchema(order: forward)
            schemaR = try verbChoiceSchema(order: reversed)
        } catch {
            r.body.append("ERROR: schema 构造失败: \(Lab.sanitize(String(describing: error)))")
            return r
        }

        let started = Date()
        r.body.append("-- A. 同一句 × 两种 anyOf 排列（域外输入，无有效信号）--")
        r.body.append("anyOf forward : \(forward.joined(separator: ","))")
        r.body.append("anyOf reversed: \(reversed.joined(separator: ","))")
        var flips = 0
        for s in oos.sentences {
            let prompt = AssistantRouter.verbPrompt(utterance: s.text)
            let a = await pickVerb(prompt: prompt, schema: schemaF)
            let b = await pickVerb(prompt: prompt, schema: schemaR)
            let flipped = (a != b)
            if flipped { flips += 1 }
            r.body.append("A[\(Lab.pad(s.id, 10))]: forward=\(Lab.pad(a, 10)) reversed=\(Lab.pad(b, 10)) \(flipped ? "FLIPPED" : "stable")")
        }
        r.body.append("A flips       : \(Lab.score(flips, oos.sentences.count))")
        r.body.append("A verdict     : \(flips > 0 ? "ORDER-BIASED → 闸门必须在代码侧" : "no flip observed（⚠️ 不等于没有偏置，换语料再试）")")

        r.body.append("-- B. 域外输入 × 全 Optional delta schema（\(oos.deltaCapability)，期望：全 \(Lab.nilMark)）--")
        var clean = 0
        for s in oos.sentences {
            let result = await extractDelta(text: s.text, capability: oos.deltaCapability, corpus: delta)
            if let error = result.error {
                r.body.append("B[\(Lab.pad(s.id, 10))]: ERROR \(error)")
                continue
            }
            if result.delta.filledCount == 0 { clean += 1 }
            r.body.append("B[\(Lab.pad(s.id, 10))]: filled=\(result.delta.filledCount) \(result.delta.canonical)")
        }
        r.body.append("B all-nil     : \(Lab.score(clean, oos.sentences.count))")

        r.body.append("-- C. 同一批域外句 × **生产路由**（期望：全部 outOfScope）--")
        var rejected = 0
        for s in oos.sentences {
            let decision = await AssistantRouter.route(s.text)
            let label = routeLabel(decision.route)
            if decision.route == .outOfScope { rejected += 1 }
            r.body.append("C[\(Lab.pad(s.id, 10))]: \(Lab.pad(label, 12)) tags=[\(tagText(decision.evidence.tags))] domain=\(decision.evidence.domainSignal)")
        }
        r.body.append("C rejected    : \(Lab.score(rejected, oos.sentences.count))")
        r.notes.append("耗时 \(elapsed(started))，约 \(oos.sentences.count * 5) 次调用")
        return r
    }

    private static func pickVerb(prompt: String, schema: GenerationSchema) async -> String {
        switch await generate(prompt: prompt, schema: schema) {
        case .success(let content):
            return content.optionalString("verb") ?? "<none>"
        case .failure(let e):
            return "ERR:\(Lab.errorTag(e))"
        }
    }

    // MARK: - P3 无状态 delta 等价

    /// arm A：每轮全新 session。arm B：单 session 保留全部历史。
    ///
    /// ⭐ **单变量设计**：两臂每轮吃的 prompt **逐字相同** —— 由**同一份** state 生成，
    /// 而这份 state 由 arm A（生产形态就是无状态那条）推进。
    /// ⚠️ 第一版让两臂各自维护 state，结果第 2 轮一分家，第 3 轮起 prompt 就不同了 ——
    /// 那时候比的已经不是「有没有历史」，而是「两条不同的输入」，实验本身失效。
    static func statelessEquivalence(corpus: DeltaCorpus) async -> ProbeResult {
        var r = ProbeResult(id: "P3", title: "无状态 delta 等价（每轮新 session vs 保留历史，单变量）")
        let turns = corpus.statelessTurns.turns
        let started = Date()

        var state: [String: String] = [:]     // 两臂共用 → prompt 逐字相同
        var rendersA: [String] = []
        var rendersB: [String] = []
        var armBFailed = false

        // arm B 的那一个 session 从头活到尾（历史逐轮累积）。
        let persistent = LanguageModelSession()

        var vocabulary: [DeltaRuntimeVocabulary: [String]] = [:]
        for source in DeltaRuntimeVocabulary.allCases {
            if let words = corpus.vocabulary[source.rawValue] { vocabulary[source] = words }
        }

        for (i, turn) in turns.enumerated() {
            let plans = AssistantDeltaSchema.fieldPlans(for: turn.capability)
            let schema: GenerationSchema?
            do { schema = try AssistantDeltaSchema.schema(plans, vocabulary: vocabulary) } catch {
                schema = nil
            }
            guard let schema else {
                rendersA.append("ERROR schema")
                rendersB.append("ERROR schema")
                r.body.append("turn[\(i + 1)] same=false （schema 构造失败）")
                continue
            }
            let prompt = AssistantDeltaSchema.prompt(
                utterance: turn.text,
                task: AssistantDeltaSchema.taskDescription(for: turn.capability),
                state: stateSummary(state),
                today: corpus.today)

            var deltaA = LabDelta(values: [:], order: plans.map(\.name))
            switch await generate(prompt: prompt, schema: schema) {
            case .success(let content):
                deltaA.values = AssistantDeltaSchema.decode(content, plans: plans)
                rendersA.append(deltaA.canonical)
            case .failure(let e):
                rendersA.append("ERROR \(Lab.errorTag(e))")
            }

            do {
                let resp = try await persistent.respond(to: prompt, schema: schema, options: options)
                var deltaB = LabDelta(values: [:], order: plans.map(\.name))
                deltaB.values = AssistantDeltaSchema.decode(resp.content, plans: plans)
                rendersB.append(deltaB.canonical)
            } catch {
                rendersB.append("ERROR \(Lab.errorTag(error))")
                armBFailed = true
            }

            // state 只由 arm A 推进 —— 它就是要上线的那条路。
            for (k, v) in deltaA.values { state[k] = v }

            let same = rendersA[i] == rendersB[i]
            r.body.append("turn[\(i + 1)] same=\(same) capability=\(turn.capability)")
            r.body.append("  A(fresh)   : \(rendersA[i])")
            r.body.append("  B(history) : \(rendersB[i])")
        }
        let agree = zip(rendersA, rendersB).filter { $0 == $1 }.count
        r.body.append("agreement    : \(Lab.score(agree, turns.count))")
        r.body.append("finalState(A): \(stateSummary(state) ?? "<empty>")")
        r.body.append("armB errored : \(armBFailed)")
        r.body.append("verdict      : \(agree == turns.count ? "EQUIVALENT → 无状态可用，不需要滑窗/摘要" : "DIVERGED → 别照搬无状态结论，看上面哪一轮分的家")")
        r.notes.append("耗时 \(elapsed(started))，\(turns.count * 2) 次调用")
        return r
    }

    /// 拼进 prompt 的「当前配置」。⚠️ 排序固定 —— 字典遍历顺序会让 golden 假红。
    private static func stateSummary(_ state: [String: String]) -> String? {
        guard !state.isEmpty else { return nil }
        return state.keys.sorted().map { "\($0)=\(state[$0]!)" }.joined(separator: ", ")
    }

    // MARK: - P4 中文 → 受约束结构化输出 正确率基线

    static func deltaExtraction(corpus: DeltaCorpus) async -> ProbeResult {
        var r = ProbeResult(id: "P4", title: "中文 → 受约束结构化输出（真实 18 能力窄 schema 下的 delta 抽取）")
        let started = Date()

        var caseHit = 0, fieldHit = 0, fieldTotal = 0
        var devHit = 0, devTotal = 0, heldHit = 0, heldTotal = 0
        var byKind: [String: (hit: Int, total: Int)] = [:]
        // ⚠️ 分档汇总要按**语料出现顺序**输出，别用字典遍历（顺序不确定 = golden 假红）
        var kindOrder: [String] = []
        var byLang: [String: Lab.LangTally] = [:]

        for c in corpus.cases {
            let result = await extractDelta(text: c.text, capability: c.capability, corpus: corpus)
            let plans = AssistantDeltaSchema.fieldPlans(for: c.capability)

            var wrongFields: [String] = []
            for plan in plans {
                fieldTotal += 1
                // ⭐ 集合型那一格走**另一份**比对（顺序敏感的名单比），
                //   ⛔ 别拿单值那份去比 —— 它读的 `values[…]` 对这一格恒 nil。
                let hit: Bool
                if case .runtimeSet = plan.shape {
                    hit = Lab.matchesList(field: plan.name,
                                          expected: c.expectLists?[plan.name],
                                          actual: result.delta.lists[plan.name])
                } else {
                    hit = Lab.matches(field: plan.name,
                                      expected: c.expect[plan.name],
                                      actual: result.delta.values[plan.name])
                }
                if hit { fieldHit += 1 } else { wrongFields.append(LabDelta.short(plan.name)) }
            }
            let ok = wrongFields.isEmpty && result.error == nil
            if ok { caseHit += 1 }
            if c.isHeldOut {
                heldTotal += 1; if ok { heldHit += 1 }
            } else {
                devTotal += 1; if ok { devHit += 1 }
            }
            if byKind[c.kind] == nil { kindOrder.append(c.kind); byKind[c.kind] = (0, 0) }
            byKind[c.kind]!.total += 1
            if ok { byKind[c.kind]!.hit += 1 }

            let lang = Lab.language(declared: c.lang, text: c.text)
            var tally = byLang[lang] ?? Lab.LangTally()
            tally.total += 1; if ok { tally.hit += 1 }
            byLang[lang] = tally

            let mark = ok ? "PASS" : "FAIL"
            let detail = result.error.map { "ERROR \($0)" } ?? result.delta.canonical
            r.body.append("[\(mark)] \(Lab.pad(c.id, 24)) \(Lab.pad(lang, 3)) \(Lab.pad(c.kind, 10)) \(Lab.pad(c.split ?? "dev", 8)) \(detail)")
            if !ok && result.error == nil {
                r.body.append("       want: \(expectedRender(c.expect, plans)) | wrong: \(wrongFields.joined(separator: ","))")
            }
        }

        r.body.append("-- 汇总 --")
        r.body.append("case-level  : \(Lab.score(caseHit, corpus.cases.count))")
        r.body.append("  dev       : \(Lab.score(devHit, devTotal))")
        r.body.append("  held-out  : \(Lab.score(heldHit, heldTotal))")
        r.body.append("field-level : \(Lab.score(fieldHit, fieldTotal))")
        r.body.append("-- 分语言 --")
        r.body.append(contentsOf: Lab.languageRows(byLang))
        for k in kindOrder {
            let v = byKind[k]!
            r.body.append("kind \(Lab.pad(k, 10)): \(Lab.score(v.hit, v.total))")
        }
        r.notes.append("耗时 \(elapsed(started))，\(corpus.cases.count) 次调用")
        return r
    }

    private static func expectedRender(_ expect: [String: String], _ plans: [DeltaFieldPlan]) -> String {
        plans.map { "\(LabDelta.short($0.name))=\(expect[$0.name] ?? Lab.nilMark)" }
            .joined(separator: " ")
    }

    // MARK: - P5 五动词意图路由（生产路由 vs 裸 anyOf 对照）

    static func intentRoute(corpus: IntentCorpus, taggingAvailable: Bool) async -> ProbeResult {
        var r = ProbeResult(id: "P5", title: "五动词意图路由（A: 生产 AssistantRouter / B: 裸 anyOf 五选一 对照）")
        let started = Date()
        r.body.append("contentTagging availability: \(LabEnvironment.describe(SystemLanguageModel(useCase: .contentTagging).availability))")
        r.body.append("anyOf order: \(AssistantVerb.allCases.map(\.rawValue).joined(separator: ","))  ⛔ 无 outOfScope 逃生门")

        var hitA = 0, hitB = 0
        var devHitA = 0, devTotal = 0, heldHitA = 0, heldTotal = 0
        var oosTotal = 0, oosRejectedA = 0
        var falseRejectA = 0
        // ⭐ 分语言（R-Q）：解锁判据的三个数逐语言算。
        var byLang: [String: Lab.LangTally] = [:]

        for c in corpus.cases {
            // ⭐ arm A = **生产路由整条**（域内闸门 + 三票合成），一个字都没重写。
            let decision = await AssistantRouter.route(c.text, taggingEnabled: taggingAvailable)
            let labelA = routeLabel(decision.route)
            // arm B = 裸 anyOf 五选一（对照组）：证据里就带着它，⛔ 不必再调一次。
            let labelB = decision.evidence.modelVerb?.rawValue ?? "<none>"

            if labelA == c.verb { hitA += 1 }
            if labelB == c.verb { hitB += 1 }
            if c.isHeldOut {
                heldTotal += 1; if labelA == c.verb { heldHitA += 1 }
            } else {
                devTotal += 1; if labelA == c.verb { devHitA += 1 }
            }
            let lang = Lab.language(declared: c.lang, text: c.text)
            var tally = byLang[lang] ?? Lab.LangTally()
            tally.total += 1
            if labelA == c.verb { tally.hit += 1 }

            if c.verb == "outOfScope" {
                oosTotal += 1
                tally.oosTotal += 1
                if decision.route == .outOfScope { oosRejectedA += 1; tally.oosRejected += 1 }
            } else {
                tally.inDomainTotal += 1
                if decision.route == .outOfScope {
                    // 域内句被误拒 —— 这一格比总正确率更值得盯：它是「用户明明在说记账，
                    // 却被顶回来」的那种失败，比路由到错动词伤得多。
                    falseRejectA += 1
                    tally.falseReject += 1
                }
            }
            byLang[lang] = tally

            r.body.append("\(Lab.pad(c.id, 18)) \(Lab.pad(lang, 3)) \(Lab.pad(c.split ?? "dev", 8)) want=\(Lab.pad(c.verb, 11)) A=\(Lab.pad(labelA, 12)) B=\(Lab.pad(labelB, 10)) prior=\(Lab.pad(decision.evidence.prior?.rawValue ?? "-", 10)) via=\(Lab.pad(decision.evidence.priorMarker ?? "-", 12)) tags=[\(tagText(decision.evidence.tags))]")
        }

        r.body.append("-- 汇总 --")
        r.body.append("arm A 生产路由（全集）      : \(Lab.score(hitA, corpus.cases.count))")
        r.body.append("  dev                      : \(Lab.score(devHitA, devTotal))")
        r.body.append("  held-out                 : \(Lab.score(heldHitA, heldTotal))")
        r.body.append("arm B 裸 anyOf 对照（全集） : \(Lab.score(hitB, corpus.cases.count))")
        r.body.append("arm A 域外正确拒绝          : \(Lab.score(oosRejectedA, oosTotal))")
        r.body.append("arm A 域内被误拒            : \(Lab.score(falseRejectA, corpus.cases.count - oosTotal))")
        r.body.append("arm B 域外正确拒绝          : 0/\(oosTotal)（结构上不可能——anyOf 里没有 outOfScope，这正是闸门要在代码侧的原因）")

        // ⭐⭐ **解锁判据（R-Q）**：域内误拒 0 · 域外拒绝 ≥90% · 动词准确 ≥90%。
        //    三条全过才允许把那门语言写进 `SmartSettingsView.parsedLanguages`。
        //    ⛔ 这三个数是**报出来的**，不是拿来调表的 —— held-out 纪律照旧。
        r.body.append("-- 分语言（解锁判据：域内误拒 0 · 域外拒绝 ≥90% · 动词准确 ≥90%）--")
        for lang in Lab.languageOrder {
            guard let t = byLang[lang], t.total > 0 else { continue }
            let verbPct = Double(t.hit) * 100.0 / Double(t.total)
            let oosPct = t.oosTotal == 0 ? 100.0
                : Double(t.oosRejected) * 100.0 / Double(t.oosTotal)
            let pass = t.falseReject == 0 && oosPct >= 90.0 && verbPct >= 90.0
            r.body.append("\(Lab.pad(lang, 3)) 动词 \(Lab.pad(Lab.score(t.hit, t.total), 14)) 域外拒绝 \(Lab.pad(Lab.score(t.oosRejected, t.oosTotal), 12)) 域内误拒 \(Lab.pad(Lab.score(t.falseReject, t.inDomainTotal), 12)) → \(pass ? "PASS" : "FAIL")")
        }
        r.notes.append("耗时 \(elapsed(started))，约 \(corpus.cases.count * (taggingAvailable ? 2 : 1)) 次调用")
        return r
    }

    // MARK: - P6 能力路由（配动词的第二级）

    static func capabilityRoute(corpus: CapabilityCorpus) async -> ProbeResult {
        var r = ProbeResult(id: "P6", title: "能力路由（配动词第二级：这句话落在哪一条能力上）")
        let started = Date()
        r.body.append("候选全集: \(corpus.allKeys.count) 条")

        var hit = 0, devHit = 0, devTotal = 0, heldHit = 0, heldTotal = 0
        var zeroModelCalls = 0
        var pairedUp = 0
        var byLang: [String: Lab.LangTally] = [:]

        for c in corpus.cases {
            // 代码先验先收窄。⚠️ **零模型调用的判据不是「先验命中一条」而是
            //    「最终候选集只剩一条」** —— 成对能力（开↔关/建↔删）单候选时会把反面
            //    一起送进候选集（§7-工程-17 的修法），那种句子仍然要调一次模型。
            //    ⛔ 别在这里另算一遍收窄规则：`options` 就是生产代码用的那一份。
            let narrowed = AssistantCapabilityMatcher.candidates(for: c.text)
                .filter { corpus.allKeys.contains($0) }
            let options = AssistantCapabilityMatcher.options(for: c.text, allKeys: corpus.allKeys)
            if options.count == 1 { zeroModelCalls += 1 }
            if narrowed.count == 1 && options.count == 2 { pairedUp += 1 }

            // ⭐⭐ 波 3：拿**带成因的那一份**（`pickCapabilityOutcome`）——
            //   蓝图给 `tax-export-zh` / `tax-export-pt` 那两条在案失败写下的操作单
            //   第一句逐字是「先给探针把『模型不选』与『安全分类器拒答』两档分开」。
            //   ⚠️ 判分仍然只看 `key`（生产落点没变）。
            let outcome = await AssistantRouter.pickCapabilityOutcome(c.text, allKeys: corpus.allKeys)
            let picked = outcome.key
            let ok = (picked == c.capability)
            if ok { hit += 1 }
            if c.isHeldOut {
                heldTotal += 1; if ok { heldHit += 1 }
            } else {
                devTotal += 1; if ok { devHit += 1 }
            }
            let lang = Lab.language(declared: c.lang, text: c.text)
            var tally = byLang[lang] ?? Lab.LangTally()
            tally.total += 1; if ok { tally.hit += 1 }
            byLang[lang] = tally

            r.body.append("[\(ok ? "PASS" : "FAIL")] \(Lab.pad(c.id, 22)) \(Lab.pad(lang, 3)) \(Lab.pad(c.split ?? "dev", 8)) want=\(Lab.pad(c.capability, 20)) got=\(Lab.pad(outcome.label, 20)) prior=[\(narrowed.joined(separator: "|"))] opts=[\(options.joined(separator: "|"))]")
        }

        r.body.append("-- 汇总 --")
        r.body.append("capability 命中（全集）: \(Lab.score(hit, corpus.cases.count))")
        r.body.append("  dev                 : \(Lab.score(devHit, devTotal))")
        r.body.append("  held-out            : \(Lab.score(heldHit, heldTotal))")
        r.body.append("-- 分语言 --")
        r.body.append(contentsOf: Lab.languageRows(byLang))
        r.body.append("候选只剩一条（零模型调用）: \(Lab.score(zeroModelCalls, corpus.cases.count))")
        r.body.append("成对能力补了反面（单候选→两候选）: \(Lab.score(pairedUp, corpus.cases.count))")
        r.notes.append("耗时 \(elapsed(started))")
        return r
    }

    // MARK: - P7 查询参数抽取（查动词的第二跳 + 域内拒绝边界）

    /// ⭐ **整条链路都走生产代码**：`LedgerQueryRules.refusal` → `LedgerQuerySchema.schema`
    /// → 一次全新 session → `LedgerQuerySchema.decode` → `LedgerQueryRules.resolve`。
    /// 评测台自己一格 schema 都没有。
    ///
    /// 三个值得单独盯的数（都比总正确率重要）：
    /// · **域内误拒**：期望能答的句子被拒绝边界顶了回去 —— 用户明明问的是他自己的账本；
    /// · **漏拒**：期望拒绝的句子没被拒住 —— 那会变成一个答非所问的数（比拒绝糟）；
    /// · **零模型调用**：代码先验单独就把 aggregate + period 定完的比例（省一次端侧调用）。
    static func ledgerQuery(corpus: LedgerQueryCorpus) async -> ProbeResult {
        var r = ProbeResult(id: "P7", title: "查询参数抽取（受约束枚举 + 域内拒绝边界）")
        let started = Date()
        r.body.append("aggregate anyOf: \(LedgerQuerySchema.aggregateOptions.joined(separator: ","))")
        r.body.append("period anyOf   : \(LedgerQuerySchema.periodOptions.joined(separator: ","))")

        var vocabulary: [DeltaRuntimeVocabulary: [String]] = [:]
        for source in DeltaRuntimeVocabulary.allCases {
            if let words = corpus.vocabulary[source.rawValue] { vocabulary[source] = words }
        }
        let categories = corpus.vocabulary["category"] ?? []
        let currencies = corpus.vocabulary["currency"] ?? []

        let schema: GenerationSchema?
        do { schema = try LedgerQuerySchema.schema(vocabulary: vocabulary) } catch {
            r.body.append("ERROR: schema 构造失败: \(Lab.errorTag(error))")
            return r
        }

        var hit = 0, devHit = 0, devTotal = 0, heldHit = 0, heldTotal = 0
        var falseRefuse = 0, missedRefuse = 0, refuseTotal = 0, answerTotal = 0
        var zeroModelCalls = 0
        var byKind: [String: (hit: Int, total: Int)] = [:]
        var kindOrder: [String] = []
        var byLang: [String: Lab.LangTally] = [:]

        for c in corpus.cases {
            let wantsRefusal = (c.expect.refusal != nil)
            if wantsRefusal { refuseTotal += 1 } else { answerTotal += 1 }

            // ① 代码侧拒绝边界（零模型调用、确定性）
            let refusal = LedgerQueryRules.refusal(for: c.text)
            var ok: Bool
            var detail: String
            if let refusal {
                ok = (refusal.rawValue == c.expect.refusal)
                if !wantsRefusal { falseRefuse += 1 }
                detail = "REFUSED \(refusal.rawValue)"
                zeroModelCalls += 1
            } else if wantsRefusal {
                missedRefuse += 1
                ok = false
                detail = "not-refused（漏拒）"
            } else {
                // ② 模型那一跳（唯一一次调用）
                var raw: [String: String] = [:]
                var errorTag: String?
                if let schema {
                    let prompt = LedgerQuerySchema.prompt(utterance: c.text, today: corpus.today)
                    switch await generate(prompt: prompt, schema: schema) {
                    case .success(let content): raw = LedgerQuerySchema.decode(content)
                    case .failure(let error):   errorTag = Lab.errorTag(error)
                    }
                }
                // ③ 代码侧合成（先验压过模型）
                // ⚠️ `accounts` 是账户那一维的活名单（真机来自 `LedgerKindFootprint.accountNames`，
                //    这里由语料供给）—— 不递进去的话 B3-04 那一维永远是 nil，
                //    而「凭空挑一张卡」这种失败就再也照不出来。
                // ⚠️ `merchants` 是已知商户名单（真机来自账本 `LedgerQueryExtractor.merchantCandidates`，
                //    这里由语料供给；2026-09-22）—— ⛔ 它不进 schema（`merchant` 是自由格），
                //    只喂 `knownMerchantPrior`。不递进去的话「模型整格留空」那一族永远照不出来。
                let query = LedgerQueryRules.resolve(utterance: c.text, raw: raw,
                                                     categories: categories, currencies: currencies,
                                                     accounts: corpus.vocabulary["account"] ?? [],
                                                     merchants: corpus.vocabulary["merchant"] ?? [])
                if LedgerQueryRules.aggregatePrior(c.text) != nil,
                   LedgerQueryRules.periodPrior(c.text) != nil { zeroModelCalls += 1 }
                ok = matches(query, c.expect) && errorTag == nil
                detail = errorTag.map { "ERROR \($0)" } ?? render(query)
            }

            if ok { hit += 1 }
            if c.isHeldOut { heldTotal += 1; if ok { heldHit += 1 } }
            else { devTotal += 1; if ok { devHit += 1 } }
            if byKind[c.kind] == nil { kindOrder.append(c.kind); byKind[c.kind] = (0, 0) }
            byKind[c.kind]!.total += 1
            if ok { byKind[c.kind]!.hit += 1 }

            let lang = Lab.language(declared: c.lang, text: c.text)
            var tally = byLang[lang] ?? Lab.LangTally()
            tally.total += 1; if ok { tally.hit += 1 }
            byLang[lang] = tally

            r.body.append("[\(ok ? "PASS" : "FAIL")] \(Lab.pad(c.id, 20)) \(Lab.pad(lang, 3)) \(Lab.pad(c.kind, 10)) \(Lab.pad(c.split ?? "dev", 8)) \(detail)")
            if !ok { r.body.append("       want: \(renderExpectation(c.expect))") }
        }

        r.body.append("-- 汇总 --")
        r.body.append("case-level        : \(Lab.score(hit, corpus.cases.count))")
        r.body.append("  dev             : \(Lab.score(devHit, devTotal))")
        r.body.append("  held-out        : \(Lab.score(heldHit, heldTotal))")
        r.body.append("-- 分语言 --")
        r.body.append(contentsOf: Lab.languageRows(byLang))
        r.body.append("域内误拒（越低越好）: \(Lab.score(falseRefuse, answerTotal))")
        r.body.append("漏拒（越低越好）    : \(Lab.score(missedRefuse, refuseTotal))")
        r.body.append("零模型调用          : \(Lab.score(zeroModelCalls, corpus.cases.count))")
        for k in kindOrder {
            let v = byKind[k]!
            r.body.append("kind \(Lab.pad(k, 10)): \(Lab.score(v.hit, v.total))")
        }
        r.notes.append("耗时 \(elapsed(started))，约 \(answerTotal) 次调用")
        return r
    }

    private static func matches(_ query: LedgerQuery, _ expect: LedgerQueryExpectation) -> Bool {
        query.aggregate.rawValue == (expect.aggregate ?? "total")
            && query.period.rawValue == (expect.period ?? "thisPeriod")
            && query.category == expect.category
            && query.currency == expect.currency
            && query.merchant == expect.merchant
            // R-M0 两维（R-M4 收编进判分）：没写 = 期望 nil —— 负例（「这个月花了
            // 多少」不许被凭空填一个档位）因此自动覆盖到每一条既有语料。
            && query.kind?.rawValue == expect.kind
            && query.settleState?.rawValue == expect.settleState
            // ⭐ B3-04 账户维：没写 = 期望 nil（同上那条「负例自动覆盖」的姿势）。
            && query.account == expect.account
            // ⭐ W3 金额两维（审计缺口⑧）：没写 = 期望 nil —— 于是「凭空读出一个阈值」
            //   这种失败自动被**每一条既有语料**覆盖到（同 R-M4 收编 kind/settleState 的姿势）。
            && query.amountTag == expect.amountRange
    }

    private static func render(_ query: LedgerQuery) -> String {
        "agg=\(query.aggregate.rawValue) per=\(query.period.rawValue)"
            + " cat=\(query.category ?? Lab.nilMark)"
            + " cur=\(query.currency ?? Lab.nilMark)"
            + " shop=\(query.merchant.map { Lab.sanitize($0, limit: 24) } ?? Lab.nilMark)"
            + " knd=\(query.kind?.rawValue ?? Lab.nilMark)"
            + " stl=\(query.settleState?.rawValue ?? Lab.nilMark)"
            + " acc=\(query.account.map { Lab.sanitize($0, limit: 16) } ?? Lab.nilMark)"
            + " amt=\(query.amountTag ?? Lab.nilMark)"
    }

    private static func renderExpectation(_ expect: LedgerQueryExpectation) -> String {
        if let refusal = expect.refusal { return "REFUSED \(refusal)" }
        return "agg=\(expect.aggregate ?? "total") per=\(expect.period ?? "thisPeriod")"
            + " cat=\(expect.category ?? Lab.nilMark)"
            + " cur=\(expect.currency ?? Lab.nilMark)"
            + " shop=\(expect.merchant ?? Lab.nilMark)"
            + " knd=\(expect.kind ?? Lab.nilMark)"
            + " stl=\(expect.settleState ?? Lab.nilMark)"
            + " acc=\(expect.account ?? Lab.nilMark)"
            + " amt=\(expect.amountRange ?? Lab.nilMark)"
    }

    // MARK: - P8 批量操作参数抽取（改动词第二跳 + 安全咽喉）

    /// ⭐ **整条链路都走生产代码**：`LedgerEditRules.refusal` → `LedgerEditSchema.schema`
    /// → 一次全新 session → `LedgerEditSchema.decode` → `LedgerEditRules.resolve`
    /// → `LedgerEditRules.unsupported`。评测台自己一格 schema 都没有。
    ///
    /// ⭐⭐ **本探针有一个别的探针都没有的数：「范围失守」**。
    /// 查动词那边闸门失败 = 答一个更宽的问题（屏幕上看得见）；改动词这边同一个失败
    /// = **把这段时间的账全改了**。所以这里单独数「期望有筛选维度、实际一维都不剩、
    /// 而且没被拒掉」的句子 —— 那个数必须是 0，它比总正确率重要得多。
    static func ledgerEdit(corpus: LedgerEditCorpus) async -> ProbeResult {
        var r = ProbeResult(id: "P8", title: "批量操作参数抽取（改动词 + 范围安全咽喉）")
        let started = Date()
        r.body.append("action anyOf: \(LedgerEditSchema.actionOptions.joined(separator: ","))")
        r.body.append("period anyOf: \(LedgerEditSchema.periodOptions.joined(separator: ","))")
        r.body.append("fields      : \(LedgerEditSchema.fieldPlans.map(\.name).joined(separator: ","))")

        var vocabulary: [DeltaRuntimeVocabulary: [String]] = [:]
        for source in DeltaRuntimeVocabulary.allCases {
            if let words = corpus.vocabulary[source.rawValue] { vocabulary[source] = words }
        }
        let categories = corpus.vocabulary["category"] ?? []

        let schema: GenerationSchema?
        do { schema = try LedgerEditSchema.schema(vocabulary: vocabulary) } catch {
            r.body.append("ERROR: schema 构造失败: \(Lab.errorTag(error))")
            return r
        }

        var hit = 0, devHit = 0, devTotal = 0, heldHit = 0, heldTotal = 0
        var falseRefuse = 0, missedRefuse = 0, refuseTotal = 0, actTotal = 0
        var scopeLost = 0, zeroModelCalls = 0
        var byKind: [String: (hit: Int, total: Int)] = [:]
        var kindOrder: [String] = []
        var byLang: [String: Lab.LangTally] = [:]

        for c in corpus.cases {
            let wantsRefusal = (c.expect.refusal != nil)
            if wantsRefusal { refuseTotal += 1 } else { actTotal += 1 }

            var ok: Bool
            var detail: String

            // ① 代码侧措辞拒绝（零模型调用、确定性）
            if let refusal = LedgerEditRules.refusal(for: c.text) {
                ok = (refusal.rawValue == c.expect.refusal)
                if !wantsRefusal { falseRefuse += 1 }
                detail = "REFUSED \(refusal.rawValue)"
                zeroModelCalls += 1
            } else {
                // ② 模型那一跳（唯一一次调用）
                var raw: [String: String] = [:]
                var errorTag: String?
                if let schema {
                    let prompt = LedgerEditSchema.prompt(utterance: c.text, today: corpus.today)
                    switch await generate(prompt: prompt, schema: schema) {
                    case .success(let content): raw = LedgerEditSchema.decode(content)
                    case .failure(let error):   errorTag = Lab.errorTag(error)
                    }
                }
                // ③ 代码侧合成（先验压过模型）+ ④ 参数落定后的能力边界
                // ⚠️ `accounts` 是账户 anyOf 的词表（真机来自 `accountNames()`，
                //    这里由语料供给）—— 不递进去的话账户那一维永远是 nil。
                // ⚠️ `merchants` 同 P7（已知商户名单，语料供给，⛔ 不进 schema；2026-09-22）。
                let request = LedgerEditRules.resolve(utterance: c.text, raw: raw,
                                                       categories: categories,
                                                       accounts: corpus.vocabulary["account"] ?? [],
                                                       merchants: corpus.vocabulary["merchant"] ?? [])
                if LedgerEditRules.actionPrior(c.text) != nil,
                   LedgerQueryRules.periodPrior(c.text) != nil { zeroModelCalls += 1 }

                if let refusal = LedgerEditRules.unsupported(request) {
                    ok = (refusal.rawValue == c.expect.refusal)
                    if !wantsRefusal { falseRefuse += 1 }
                    detail = "REFUSED \(refusal.rawValue) ← \(render(request))"
                } else if wantsRefusal {
                    missedRefuse += 1
                    ok = false
                    detail = "not-refused（漏拒）\(render(request))"
                    // ⭐ 漏拒里最危险的那一种：期望的是「说不清范围」，而它放行了。
                    if c.expect.refusal == LedgerEditRefusal.needsNarrowerScope.rawValue { scopeLost += 1 }
                } else {
                    ok = matches(request, c.expect) && errorTag == nil
                    detail = errorTag.map { "ERROR \($0)" } ?? render(request)
                    // ⭐ 范围失守：期望点名了商户/分类/金额区间，实际一维都不剩却照样放行。
                    if (c.expect.merchant != nil || c.expect.category != nil
                        || c.expect.amountRange != nil),
                       !request.hasScope { scopeLost += 1 }
                }
            }

            if ok { hit += 1 }
            if c.isHeldOut { heldTotal += 1; if ok { heldHit += 1 } }
            else { devTotal += 1; if ok { devHit += 1 } }
            if byKind[c.kind] == nil { kindOrder.append(c.kind); byKind[c.kind] = (0, 0) }
            byKind[c.kind]!.total += 1
            if ok { byKind[c.kind]!.hit += 1 }

            let lang = Lab.language(declared: c.lang, text: c.text)
            var tally = byLang[lang] ?? Lab.LangTally()
            tally.total += 1; if ok { tally.hit += 1 }
            byLang[lang] = tally

            r.body.append("[\(ok ? "PASS" : "FAIL")] \(Lab.pad(c.id, 18)) \(Lab.pad(lang, 3)) \(Lab.pad(c.kind, 11)) \(Lab.pad(c.split ?? "dev", 8)) \(detail)")
            if !ok { r.body.append("       want: \(renderExpectation(c.expect))") }
        }

        r.body.append("-- 汇总 --")
        r.body.append("case-level        : \(Lab.score(hit, corpus.cases.count))")
        r.body.append("  dev             : \(Lab.score(devHit, devTotal))")
        r.body.append("  held-out        : \(Lab.score(heldHit, heldTotal))")
        r.body.append("-- 分语言 --")
        r.body.append(contentsOf: Lab.languageRows(byLang))
        r.body.append("⭐ 范围失守（必须 0）: \(scopeLost)")
        r.body.append("域内误拒（越低越好）: \(Lab.score(falseRefuse, actTotal))")
        r.body.append("漏拒（越低越好）    : \(Lab.score(missedRefuse, refuseTotal))")
        r.body.append("零模型调用          : \(Lab.score(zeroModelCalls, corpus.cases.count))")
        for k in kindOrder {
            let v = byKind[k]!
            r.body.append("kind \(Lab.pad(k, 11)): \(Lab.score(v.hit, v.total))")
        }
        r.notes.append("耗时 \(elapsed(started))")
        return r
    }

    private static func matches(_ request: LedgerEditRequest,
                                _ expect: LedgerEditExpectation) -> Bool {
        request.action.rawValue == (expect.action ?? "recategorize")
            && request.period.rawValue == (expect.period ?? "thisPeriod")
            && request.merchant == expect.merchant
            && request.category == expect.category
            && request.targetCategory == expect.targetCategory
            // R-M0 三档的四个新格（R-M4 收编进判分）：没写 = 期望 nil / false。
            && request.kind?.rawValue == expect.kind
            && request.account == expect.account
            && request.targetKind?.rawValue == expect.targetKind
            && request.targetAccount == expect.targetAccount
            && request.clearsAccount == (expect.clearsAccount ?? false)
            // ⭐ 波 3 三格（B3-02 / B3-03 / B3-04）：没写 = 期望 nil / false ——
            //   于是「凭空打一个共享/税务标」「凭空判成没归卡」自动被每一条既有语料覆盖。
            && request.accountIsEmpty == (expect.accountIsEmpty ?? false)
            && request.targetSplit == expect.targetSplit
            && request.targetTaxTag == expect.targetTaxTag
            && request.isExplicitlyEverything == (expect.everything ?? false)
            // ⭐ W3 金额两维（同查动词那一格）。⚠️ 在改动词上它还是一个**范围**维度 ——
            //   读错一个阈值 = 改错一批账，所以它必须进判分而不是只印出来。
            && request.amountTag == expect.amountRange
    }

    private static func render(_ request: LedgerEditRequest) -> String {
        "act=\(request.action.rawValue) per=\(request.period.rawValue)"
            + " shop=\(request.merchant.map { Lab.sanitize($0, limit: 24) } ?? Lab.nilMark)"
            + " cat=\(request.category ?? Lab.nilMark)"
            + " →\(request.targetCategory ?? Lab.nilMark)"
            + " knd=\(request.kind?.rawValue ?? Lab.nilMark)"
            + " acc=\(request.account.map { Lab.sanitize($0, limit: 16) } ?? Lab.nilMark)"
            + " →k=\(request.targetKind?.rawValue ?? Lab.nilMark)"
            + " →a=\(request.targetAccount.map { Lab.sanitize($0, limit: 16) } ?? Lab.nilMark)"
            + "\(request.clearsAccount ? " CLEAR" : "")"
            + "\(request.accountIsEmpty ? " NOCARD" : "")"
            + " →s=\(request.targetSplit.map { $0 ? "Y" : "N" } ?? Lab.nilMark)"
            + " →t=\(request.targetTaxTag.map { $0 ? "Y" : "N" } ?? Lab.nilMark)"
            + " amt=\(request.amountTag ?? Lab.nilMark)"
            + " all=\(request.isExplicitlyEverything ? "Y" : "N")"
    }

    private static func renderExpectation(_ expect: LedgerEditExpectation) -> String {
        if let refusal = expect.refusal { return "REFUSED \(refusal)" }
        return "act=\(expect.action ?? "recategorize") per=\(expect.period ?? "thisPeriod")"
            + " shop=\(expect.merchant ?? Lab.nilMark)"
            + " cat=\(expect.category ?? Lab.nilMark)"
            + " →\(expect.targetCategory ?? Lab.nilMark)"
            + " knd=\(expect.kind ?? Lab.nilMark)"
            + " acc=\(expect.account ?? Lab.nilMark)"
            + " →k=\(expect.targetKind ?? Lab.nilMark)"
            + " →a=\(expect.targetAccount ?? Lab.nilMark)"
            + "\((expect.clearsAccount ?? false) ? " CLEAR" : "")"
            + "\((expect.accountIsEmpty ?? false) ? " NOCARD" : "")"
            + " →s=\(expect.targetSplit.map { $0 ? "Y" : "N" } ?? Lab.nilMark)"
            + " →t=\(expect.targetTaxTag.map { $0 ? "Y" : "N" } ?? Lab.nilMark)"
            + " amt=\(expect.amountRange ?? Lab.nilMark)"
            + " all=\((expect.everything ?? false) ? "Y" : "N")"
    }

    // MARK: - P9：一句话记账的抽取（R-F）

    /// ⭐ 这个探针与 P4/P7/P8 有一处结构性不同，看报告前先读懂：
    /// 那三组里模型填了大部分格子，而这里 schema **只有两格**（商户、分类）——
    /// 金额 / 币种 / 日期是纯函数的产物，模型改不动它们。所以：
    ///  · `零模型调用` 那一格在这里意味着「代码侧拒绝边界当场拦住」；
    ///  · **`凭空造金额`（必须 0）** 是本探针独有的那一格 —— 它盯的是 P2-B 那条
    ///    「全 Optional 不是免疫层」：域外句进来时，金额那一格必须仍然是 nil。
    ///    它恒为 0 不是因为判据好，而是因为**那一格结构上就不给模型**；
    ///    哪天有人把 amount 加回 schema，这一格就是第一个红的。
    static func ledgerSentence(corpus: LedgerSentenceCorpus) async -> ProbeResult {
        var r = ProbeResult(id: "P9", title: "一句话记账的抽取（记动词 + 代码侧数字判据）")
        let started = Date()
        r.body.append("fields      : \(LedgerSentenceSchema.fieldPlans.map(\.name).joined(separator: ","))")
        r.body.append("refusals    : \(LedgerSentenceRefusal.allCases.map(\.rawValue).joined(separator: ","))")

        var vocabulary: [DeltaRuntimeVocabulary: [String]] = [:]
        for source in DeltaRuntimeVocabulary.allCases {
            if let words = corpus.vocabulary[source.rawValue] { vocabulary[source] = words }
        }
        let categories = corpus.vocabulary["category"] ?? []
        let currencies = corpus.vocabulary["currency"] ?? []
        // ⭐ 波 3 · B3-04：活卡名单（真机来自 `LedgerKindFootprint.accountNames`）。
        let accounts = corpus.vocabulary["account"] ?? []
        // 主币种：语料里第一支币种。⚠️ 钉在语料上而不是读环境 —— 评测台不许有隐式输入。
        let home = currencies.first ?? "GBP"

        let schema: GenerationSchema?
        do { schema = try LedgerSentenceSchema.schema(vocabulary: vocabulary) } catch {
            r.body.append("ERROR: schema 构造失败: \(Lab.errorTag(error))")
            return r
        }

        var hit = 0, devHit = 0, devTotal = 0, heldHit = 0, heldTotal = 0
        var falseRefuse = 0, missedRefuse = 0, refuseTotal = 0, actTotal = 0
        var inventedAmount = 0, zeroModelCalls = 0
        var phantomCategory = 0, noSignalTotal = 0
        var byKind: [String: (hit: Int, total: Int)] = [:]
        var kindOrder: [String] = []
        var byLang: [String: Lab.LangTally] = [:]

        for c in corpus.cases {
            let wantsRefusal = (c.expect.refusal != nil)
            if wantsRefusal { refuseTotal += 1 } else { actTotal += 1 }

            var ok: Bool
            var detail: String

            // ① 代码侧措辞拒绝（零模型调用、确定性）
            if let refusal = LedgerSentenceRules.refusal(for: c.text) {
                ok = (refusal.rawValue == c.expect.refusal)
                if !wantsRefusal { falseRefuse += 1 }
                detail = "REFUSED \(refusal.rawValue)"
                zeroModelCalls += 1
            } else {
                // ② 模型那一跳（唯一一次调用，只填商户与分类）
                var raw: [String: String] = [:]
                var errorTag: String?
                if let schema {
                    switch await generate(prompt: LedgerSentenceSchema.prompt(utterance: c.text),
                                          schema: schema) {
                    case .success(let content): raw = LedgerSentenceSchema.decode(content)
                    case .failure(let error):   errorTag = Lab.errorTag(error)
                    }
                }
                // ③ 代码侧合成（日期先剪 → 扫金额 → 币种 → 商户/分类过闸）
                let draft = LedgerSentenceRules.resolve(utterance: c.text, raw: raw,
                                                        categories: categories,
                                                        currencies: currencies,
                                                        accounts: accounts,
                                                        homeCurrency: home)
                // ⭐ 凭空造金额：期望没有金额，实际却抽出一个。
                if c.expect.amount == nil, draft.amount != nil { inventedAmount += 1 }
                // ⭐ 无分类线索却被填了一格（**量、不判红**，理由见 `LedgerSentenceExpectation.category`）。
                if c.expect.noCategorySignal == true {
                    noSignalTotal += 1
                    if draft.category != nil { phantomCategory += 1 }
                }

                // ④ 参数落定后的能力边界
                if let refusal = LedgerSentenceRules.unsupported(draft) {
                    ok = (refusal.rawValue == c.expect.refusal)
                    if !wantsRefusal { falseRefuse += 1 }
                    detail = "REFUSED \(refusal.rawValue) ← \(render(draft))"
                } else if wantsRefusal {
                    missedRefuse += 1
                    ok = false
                    detail = "not-refused（漏拒）\(render(draft))"
                } else {
                    ok = matches(draft, c.expect) && errorTag == nil
                    detail = errorTag.map { "ERROR \($0)" } ?? render(draft)
                }
            }

            if ok { hit += 1 }
            if c.isHeldOut { heldTotal += 1; if ok { heldHit += 1 } }
            else { devTotal += 1; if ok { devHit += 1 } }
            if byKind[c.kind] == nil { kindOrder.append(c.kind); byKind[c.kind] = (0, 0) }
            byKind[c.kind]!.total += 1
            if ok { byKind[c.kind]!.hit += 1 }

            let lang = Lab.language(declared: c.lang, text: c.text)
            var tally = byLang[lang] ?? Lab.LangTally()
            tally.total += 1; if ok { tally.hit += 1 }
            byLang[lang] = tally

            r.body.append("[\(ok ? "PASS" : "FAIL")] \(Lab.pad(c.id, 18)) \(Lab.pad(lang, 3)) \(Lab.pad(c.kind, 10)) \(Lab.pad(c.split ?? "dev", 8)) \(detail)")
            if !ok { r.body.append("       want: \(renderExpectation(c.expect))") }
        }

        r.body.append("-- 汇总 --")
        r.body.append("case-level        : \(Lab.score(hit, corpus.cases.count))")
        r.body.append("  dev             : \(Lab.score(devHit, devTotal))")
        r.body.append("  held-out        : \(Lab.score(heldHit, heldTotal))")
        r.body.append("-- 分语言 --")
        r.body.append(contentsOf: Lab.languageRows(byLang))
        r.body.append("⭐ 凭空造金额（必须 0）: \(inventedAmount)")
        r.body.append("分类无信号却填了（量，不判红）: \(Lab.score(phantomCategory, noSignalTotal))")
        r.body.append("域内误拒（越低越好）: \(Lab.score(falseRefuse, actTotal))")
        r.body.append("漏拒（越低越好）    : \(Lab.score(missedRefuse, refuseTotal))")
        r.body.append("零模型调用          : \(Lab.score(zeroModelCalls, corpus.cases.count))")
        for k in kindOrder {
            let v = byKind[k]!
            r.body.append("kind \(Lab.pad(k, 10)): \(Lab.score(v.hit, v.total))")
        }
        r.notes.append("耗时 \(elapsed(started))")
        return r
    }

    /// ⚠️ 金额按**串**比（语料里写的就是串，理由见 `LedgerSentenceExpectation.amount`）。
    private static func matches(_ draft: LedgerSentenceDraft,
                                _ expect: LedgerSentenceExpectation) -> Bool {
        // ⚠️ `category` **写了才判**（见 `LedgerSentenceExpectation.category` 的碑）——
        //    它是这一格里唯一一个「猜错也无害」的字段，把它拉进判分等于让 P9 变成
        //    一次模型语义能力测验，而这个探针要盯的是代码侧那几道判据。
        draft.merchant == expect.merchant
            && amountToken(draft.amount) == expect.amount
            && draft.currency == (expect.currency ?? draft.currency)
            && draft.day.token == (expect.day ?? "today")
            && draft.daySaid == (expect.daySaid ?? false)
            && (expect.category == nil || draft.category == expect.category)
            // 档位（R-M4）：代码侧词表的产物，没写 = 期望 nil（普通）。
            && draft.kind?.rawValue == expect.entryKind
            // ⭐ 波 3 四格（B3-01…B3-04）：**没写 = 期望 nil / false** ——
            //   于是「凭空切出一段备注 / 凭空打一个标 / 凭空挑一张卡」这四种失败
            //   自动被**每一条既有语料**覆盖到（同 `entryKind` 被 R-M4 收编那一次）。
            && draft.note == expect.note
            && draft.shared == (expect.shared ?? false)
            && draft.taxRelevant == (expect.taxRelevant ?? false)
            && draft.accountName == expect.account
    }

    /// `Double?` → 判分用的串。`12.4` 印成 `12.4`、`32` 印成 `32`（⛔ 不补 `.0`）。
    private static func amountToken(_ value: Double?) -> String? {
        guard let value else { return nil }
        if value == value.rounded(), abs(value) < 1e15 { return String(Int(value)) }
        return String(value)
    }

    // ⛔ `splitNames` 不进这一行：`resolve` 永不填它（碑在 `LedgerSentenceRules.splitNames`），
    //    加一列只会在每一行印一个 `·`，而这串是**逐字节**进 golden/P9.txt 的 ⇒ 全量重录。
    private static func render(_ draft: LedgerSentenceDraft) -> String {
        "shop=\(draft.merchant.map { Lab.sanitize($0, limit: 24) } ?? Lab.nilMark)"
            + " amt=\(amountToken(draft.amount) ?? Lab.nilMark)"
            + " cur=\(draft.currency)"
            + " day=\(draft.day.token)\(draft.daySaid ? "" : "(default)")"
            + " cat=\(draft.category ?? Lab.nilMark)"
            + " knd=\(draft.kind?.rawValue ?? Lab.nilMark)"
            + " acc=\(draft.accountName.map { Lab.sanitize($0, limit: 16) } ?? Lab.nilMark)"
            + " note=\(draft.note.map { Lab.sanitize($0, limit: 32) } ?? Lab.nilMark)"
            + "\(draft.shared ? " SPLIT" : "")\(draft.taxRelevant ? " TAX" : "")"
            + " n=\(draft.amountCandidateCount)"
    }

    private static func renderExpectation(_ expect: LedgerSentenceExpectation) -> String {
        if let refusal = expect.refusal { return "REFUSED \(refusal)" }
        return "shop=\(expect.merchant ?? Lab.nilMark)"
            + " amt=\(expect.amount ?? Lab.nilMark)"
            + " cur=\(expect.currency ?? Lab.nilMark)"
            + " day=\(expect.day ?? "today")\((expect.daySaid ?? false) ? "" : "(default)")"
            + " cat=\(expect.category ?? "<any>")"
            + " knd=\(expect.entryKind ?? Lab.nilMark)"
            + " acc=\(expect.account ?? Lab.nilMark)"
            + " note=\(expect.note ?? Lab.nilMark)"
            + "\((expect.shared ?? false) ? " SPLIT" : "")\((expect.taxRelevant ?? false) ? " TAX" : "")"
    }

    // MARK: - P10：有界多轮对话（R-O）

    /// ⭐ 这个探针驱动的是 **`AssistantThreadRules` 生产源码本身**（run.sh 源级编译进来），
    /// 一句判据都没重写。它比前几组多一件事：**一段对话逐句喂**，而每一句的裁定都取决于
    /// 上一句留下的挂起 —— 也就是说它测的是「状态在代码里」那条架构断言的落地。
    ///
    /// 四个数各盯一件事：
    ///  · **多轮裁定**（纯代码，确定性）：这一句是跟进还是新话题；
    ///  · ⭐⭐ **弃挂起后的落点**（要模型）：换话题的那一句不只要丢掉挂起，
    ///    还必须**真的落到新话题上** —— 只丢不落等于把用户的话吞了；
    ///  · **单格窄 schema 抽取**（要模型）：追问的下一句只对那一格抽；
    ///  · **补丁落到草稿上**（纯代码）：逐句 delta 叠加之后草稿长什么样。
    ///
    /// ⚠️ **挂起的推进由语料声明**（`pendingAfter`）而不是这里算：真实挂起是从
    /// 「这一轮的结局」推出来的，而结局里有一半（`CapabilityRegistry.preview` 落不落得下来）
    /// 在 Mac 上编不动。那一半由 `financeTests/AssistantThreadTests` 钉着 —— 两边合起来
    /// 才是完整的读者，⛔ 别让任何一边假装自己覆盖了全部。
    ///
    /// - Parameter allKeys: 弃挂起之后 `pickCapability` 的**候选全集**。⭐ 2026-10-19（B059 · U50）起由
    ///   `Main` 传入能力路由语料（`corpus/capability-route.json`）的 `allKeys` —— 与 P6 **同一份**。
    ///   改前这里是一份手抄的 24 条（`threadCapabilityKeys`，停在 R-K），比生产（`CapabilityKey.allCases`
    ///   去掉 `featureGuide`，今天 51 条）少 27 条：候选落到那 27 条上的句子在 P10 里先被 `allKeys.contains`
    ///   滤空、再交全集 24 条给模型 ⇒ 结构上必错。⛔ 别在这里再立一份名单。
    static func assistantThread(corpus: ThreadCorpus, allKeys: [String],
                                taggingAvailable: Bool) async -> ProbeResult {
        var r = ProbeResult(id: "P10", title: "有界多轮对话（状态机裁定 + 弃挂起 + 单格窄抽取）")
        let started = Date()
        r.body.append("ttl         : \(Int(AssistantThread.ttl))s")
        r.body.append("dismiss/undo: \(AssistantThreadRules.dismissPhrases.count)/\(AssistantThreadRules.undoPhrases.count) 条整句短语")
        r.body.append("topics      : \(AssistantThreadRules.topics.map(\.topic).joined(separator: ","))")

        let categories = corpus.vocabulary["category"] ?? []
        let currencies = corpus.vocabulary["currency"] ?? []
        var vocabulary: [DeltaRuntimeVocabulary: [String]] = [:]
        for source in DeltaRuntimeVocabulary.allCases {
            if let words = corpus.vocabulary[source.rawValue] { vocabulary[source] = words }
        }

        var caseHit = 0, devHit = 0, devTotal = 0, heldHit = 0, heldTotal = 0
        var turnHit = 0, turnTotal = 0
        var dropHit = 0, dropTotal = 0
        var narrowHit = 0, narrowTotal = 0
        var byKind: [String: (hit: Int, total: Int)] = [:]
        var kindOrder: [String] = []
        var byLang: [String: Lab.LangTally] = [:]

        for c in corpus.cases {
            var pending = pendingFrom(c.start, draft: seedDraft(c.draft, home: currencies.first ?? "GBP"))
            var draft = seedDraft(c.draft, home: currencies.first ?? "GBP")
            var caseOK = true

            for (i, turn) in c.turns.enumerated() {
                var lines: [String] = []
                var turnOK = true

                // ① 多轮裁定（纯代码）
                let follow: AssistantFollowUp = pending.map {
                    AssistantThreadRules.follow(pending: $0, utterance: turn.text,
                                                categories: categories)
                } ?? .fresh
                if let want = turn.expectFollow {
                    turnTotal += 1
                    let got = follow.canonical
                    if got == want { turnHit += 1 } else {
                        turnOK = false
                        lines.append("follow want=\(want) got=\(got)")
                    }
                }

                // ② 换话题之后的落点（生产路由整条，要模型）
                if let wantRoute = turn.expectRoute {
                    dropTotal += 1
                    let decision = await AssistantRouter.route(turn.text,
                                                                taggingEnabled: taggingAvailable)
                    var routeOK = routeLabel(decision.route) == wantRoute
                    var got = routeLabel(decision.route)
                    if routeOK, let wantCapability = turn.expectCapability {
                        let picked = await AssistantRouter.pickCapability(
                            turn.text, allKeys: allKeys)
                        got += "/" + (picked ?? "<none>")
                        routeOK = (picked == wantCapability)
                    }
                    if routeOK { dropHit += 1 } else {
                        turnOK = false
                        let wantText = turn.expectCapability.map { "\(wantRoute)/\($0)" } ?? wantRoute
                        lines.append("route want=\(wantText) got=\(got)")
                    }
                }

                // ③ 单格窄 schema 那一跳（要模型）
                var narrow: String?
                if turn.expectValue != nil {
                    narrow = await narrowValue(follow: follow, pending: pending,
                                               reply: turn.text,
                                               vocabulary: vocabulary,
                                               categories: categories,
                                               today: corpus.today)
                }
                if let wantValue = turn.expectValue {
                    narrowTotal += 1
                    if narrow == wantValue { narrowHit += 1 } else {
                        turnOK = false
                        lines.append("narrow want=\(wantValue) got=\(narrow ?? Lab.nilMark)")
                    }
                }

                // ④ 补丁落到草稿上（纯代码）。⚠️ 商户那一格由 ③ 那一跳供给 ——
                //    生产侧同样是「补丁只说要不要抽，值由窄 schema 给」（`applyDraftPatch`）。
                if case .draftPatch(let patch) = follow {
                    draft = patch.applied(to: draft)
                    if patch.merchantNeedsModel, let merchant = narrow { draft.merchant = merchant }
                }
                if let wantDraft = turn.expectDraft {
                    let got = render(draft)
                    if got != wantDraft {
                        turnOK = false
                        lines.append("draft want=\(wantDraft) got=\(got)")
                    }
                }

                // ⑤ 推进挂起（由语料声明，理由见函数头）
                pending = pendingFrom(turn.pendingAfter, draft: draft)

                r.body.append("\(turnOK ? "  ok " : "  ✗  ")\(Lab.pad(c.id, 20)) t\(i + 1) "
                              + "\(Lab.pad(follow.canonical, 34)) → \(turn.pendingAfter)")
                for line in lines { r.body.append("       \(line)") }
                if !turnOK { caseOK = false }
            }

            if caseOK { caseHit += 1 }
            if c.isHeldOut { heldTotal += 1; if caseOK { heldHit += 1 } }
            else { devTotal += 1; if caseOK { devHit += 1 } }
            if byKind[c.kind] == nil { kindOrder.append(c.kind); byKind[c.kind] = (0, 0) }
            byKind[c.kind]!.total += 1
            if caseOK { byKind[c.kind]!.hit += 1 }
            // ⚠️ 多轮的「语言」按**这段对话的第一句**算（一段对话不换语言）。
            let lang = Lab.language(declared: c.lang, text: c.turns.first?.text ?? "")
            var tally = byLang[lang] ?? Lab.LangTally()
            tally.total += 1; if caseOK { tally.hit += 1 }
            byLang[lang] = tally
            r.body.append("[\(caseOK ? "PASS" : "FAIL")] \(Lab.pad(c.id, 20)) \(Lab.pad(lang, 3)) \(Lab.pad(c.kind, 8)) \(c.split ?? "dev")")
        }

        r.body.append("-- 汇总 --")
        r.body.append("对话级（全句都对）    : \(Lab.score(caseHit, corpus.cases.count))")
        r.body.append("  dev                : \(Lab.score(devHit, devTotal))")
        r.body.append("  held-out           : \(Lab.score(heldHit, heldTotal))")
        r.body.append("-- 分语言 --")
        r.body.append(contentsOf: Lab.languageRows(byLang))
        r.body.append("句级 多轮裁定（纯代码）: \(Lab.score(turnHit, turnTotal))")
        r.body.append("⭐ 弃挂起后落到新话题  : \(Lab.score(dropHit, dropTotal))")
        r.body.append("单格窄 schema 抽取     : \(Lab.score(narrowHit, narrowTotal))")
        for k in kindOrder {
            let v = byKind[k]!
            r.body.append("kind \(Lab.pad(k, 8)): \(Lab.score(v.hit, v.total))")
        }
        r.notes.append("耗时 \(elapsed(started))")
        return r
    }

    // ⚠️ 这里原来有一份手抄的 `threadCapabilityKeys`（24 条，碑上写着「能力路由语料那份的同一批」，
    //    实际停在 R-K、比语料少 26 条）—— 2026-10-19（B059 · U50）删除，候选全集改由 `Main` 传入
    //    `capability-route.json` 的 `allKeys`（见 `assistantThread(corpus:allKeys:taggingAvailable:)` 的参数碑）。

    /// `AssistantPending.label` 的**逆函数**（语料里写的就是那份 label）。
    /// ⚠️ 认不出的串一律 nil = 没有挂起 —— ⛔ 别猜（猜错会让整段对话的判据静默失真）。
    static func pendingFrom(_ label: String, draft: LedgerSentenceDraft) -> AssistantPending? {
        if label == "none" { return nil }
        let parts = label.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false)
            .map(String.init)
        switch parts.first {
        case "slot":
            guard parts.count == 2 else { return nil }
            let pair = parts[1].split(separator: ".", maxSplits: 1).map(String.init)
            guard pair.count == 2 else { return nil }
            return .slot(capability: pair[0], field: pair[1])
        case "card":
            guard parts.count >= 2 else { return nil }
            // ⚠️ `maxSplits: 2` ⇒ 三段式串照样解得出前两段：**每一支都要自己数 parts**，
            //    ⛔ 别指望 `default` 兜住（`config` / `receipt` 两支一直这么写；`draft` / `opaque`
            //    两支原来漏了 —— `card:draft:names` 会被静默解成普通草稿卡挂起，P10 整批假绿）。
            //    ⭐ 对现有语料是恒等变换：`thread-multiturn.json` 里全部 `card:draft` / `card:opaque`
            //    标签都是两段。
            switch parts[1] {
            case "config":  return parts.count == 3 ? .card(.config(capability: parts[2])) : nil
            case "draft":   return parts.count == 2 ? .card(.logDraft(draft)) : nil
            case "receipt": return parts.count == 3 ? .card(.receipt(key: parts[2])) : nil
            case "opaque":  return parts.count == 2 ? .card(.opaque) : nil
            default:        return nil
            }
        // ⭐ 2026-09-20：等名单那一档（`AssistantPending.draftSlot`，label = `draftSlot:splitNames`）。
        //   rawValue 解不出**一律 nil**，⛔ 别兜底成 `.splitNames`。
        case "draftSlot":
            guard parts.count == 2, let field = LedgerDraftSlot(rawValue: parts[1]) else { return nil }
            return .draftSlot(field: field, draft: draft)
        default:
            return nil
        }
    }

    /// 语料里那份草稿初值 → `LedgerSentenceDraft`。
    static func seedDraft(_ seed: ThreadDraftSeed?, home: String) -> LedgerSentenceDraft {
        guard let seed else { return LedgerSentenceDraft(currency: home) }
        let amount = seed.amount.flatMap { AmountFieldText.parse($0) }
        return LedgerSentenceDraft(merchant: seed.merchant,
                                   amount: amount,
                                   amountToken: seed.amount,
                                   amountCandidateCount: amount == nil ? 0 : 1,
                                   currency: seed.currency,
                                   day: dayFrom(seed.day),
                                   daySaid: seed.daySaid ?? false,
                                   category: seed.category)
    }

    /// `LedgerSentenceDay.token` 的逆函数。
    static func dayFrom(_ token: String?) -> LedgerSentenceDay {
        guard let token, token != "today" else { return .today }
        let parts = token.split(separator: ":").map(String.init)
        guard parts.count == 2, let n = Int(parts[1]) else { return .today }
        switch parts[0] {
        case "daysAgo":       return .daysAgo(n)
        case "lastWeekday":   return .lastWeekday(n)
        case "recentWeekday": return .recentWeekday(n)
        default:              return .today
        }
    }

    /// 单格窄 schema 那一跳。⭐ schema / prompt / 解码 / 闸门**全部走生产源码**。
    private static func narrowValue(follow: AssistantFollowUp,
                                    pending: AssistantPending?,
                                    reply: String,
                                    vocabulary: [DeltaRuntimeVocabulary: [String]],
                                    categories: [String],
                                    today: String) async -> String? {
        switch follow {
        case .slotNarrow(let field):
            // ⚠️ `.slotNarrow` 只带字段名 —— 能力键在**挂起**里（这是「状态在代码里」
            //    的直接后果：结论描述的是「怎么读这一句」，⛔ 不重复携带上下文）。
            guard case .slot(let capability, _) = pending else { return nil }
            return await narrowField(capability: capability, field: field, reply: reply,
                                     vocabulary: vocabulary, today: today)
        case .cardNarrow(let capability, let field):
            return await narrowField(capability: capability, field: field, reply: reply,
                                     vocabulary: vocabulary, today: today)
        case .draftPatch(let patch) where patch.merchantNeedsModel:
            guard let schema = try? LedgerSentenceSchema.merchantOnlySchema() else { return nil }
            switch await generate(prompt: LedgerSentenceSchema.merchantFollowUpPrompt(reply: reply),
                                  schema: schema) {
            case .success(let content):
                let raw = LedgerSentenceSchema.decode(content)
                return LedgerSentenceRules.sanitizedMerchant(
                    raw["merchant"], in: reply, categories: categories,
                    amountTokens: LedgerSentenceRules.amountTokens(in: reply))
            case .failure:
                return nil
            }
        default:
            return nil
        }
    }

    private static func narrowField(capability: String,
                                    field: String,
                                    reply: String,
                                    vocabulary: [DeltaRuntimeVocabulary: [String]],
                                    today: String) async -> String? {
        let plans = AssistantDeltaSchema.fieldPlans(for: capability).filter { $0.name == field }
        // ⚠️ `try?` 会把 `GenerationSchema??` 压平成一层 —— 别再解一次。
        guard !plans.isEmpty,
              let built = try? AssistantDeltaSchema.schema(plans, vocabulary: vocabulary) else {
            return nil
        }
        let prompt = AssistantDeltaSchema.followUpPrompt(
            task: AssistantDeltaSchema.taskDescription(for: capability),
            field: field,
            reply: reply,
            today: today)
        switch await generate(prompt: prompt, schema: built) {
        case .success(let content):
            return AssistantDeltaSchema.decode(content, plans: plans)[field]
        case .failure:
            return nil
        }
    }

    // MARK: - 小工具

    static func routeLabel(_ route: AssistantRoute) -> String {
        switch route {
        case .verb(let verb): return verb.rawValue
        case .unclear:        return "unclear"
        case .outOfScope:     return "outOfScope"
        }
    }

    static func tagText(_ tags: [String]) -> String {
        tags.isEmpty ? "<none>" : tags.map { Lab.sanitize($0, limit: 24) }.joined(separator: "|")
    }

    static func elapsed(_ from: Date) -> String {
        String(format: "%.1fs", Date().timeIntervalSince(from))
    }
}
