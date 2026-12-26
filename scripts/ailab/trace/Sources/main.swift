//
//  TraceMain.swift
//  scripts/ailab/trace —— 任意句子 → 生产 AI 链路全程 trace（2026-09-05）
//
//  ⭐ 它只调**生产代码**：路由（AssistantRouter.route）→ 按动词走第二跳
//  （记 / 查 / 改(批量层) / 配+delta），把每一跳的证据与落点原样打出来。
//  ⚠️ 改动词的**单笔层**（EntryRef / EntryEditSchema）编不进 Mac（见 run.sh），
//  这里只走到 `LedgerEditRules.resolve` 那份批量请求；单笔分岔由 financeTests 回放。
//  ⛔ 判据一行都不重写；⛔ 不判红、不录 golden。
//
//  输出：stdout 每句一行人读摘要；--out 给的话另写 JSONL（每句一个对象，字段见 `trace()`）。
//

import Foundation
import FoundationModels

// MARK: - 输入

struct TraceCase {
    let id: String
    let text: String
    let lang: String?
    /// 语料里自带的期望（原样透传进 JSONL，⛔ 这里不判分 —— 判分由外面的脚本做）。
    let expect: [String: Any]?
    let note: String?
    /// ⭐ 2026-10-19（B070）：这一句自己的「今天」锚点（`yyyy-MM-dd`），给了就压过文件级 `today` / `--today`。
    /// 只为绝对日期那族语料（同一份文件里既有 2026-10-12 也有跨年锚点 2026-01-02）。
    /// ⚠️ 它只进模型那几跳的 prompt（查 / 改 / 配 + delta 带 today）；记账那一跳的日期是代码侧词表、不看 today。
    /// 没写的句子行为与改前逐字节相同（既有语料一条都没写）。
    var today: String? = nil
    /// 每句人物的主币种，与 today 同级覆盖文件默认值。
    var home: String? = nil
}

struct TraceInput {
    var today: String
    var home: String
    var categories: [String]
    var currencies: [String]
    var accounts: [String]
    var merchants: [String]
    var templates: [String]
    var allKeys: [String]
    var cases: [TraceCase]
}

enum Args {
    static var text: String?
    static var file: String?
    static var out: String?
    static var home = "GBP"
    static var today: String?
    static var noModel = false
    /// contentTagging 那一票弃权（模拟 `AIReadiness.contentTagging` 不就绪的真机形态）。
    static var noTags = false
    static var lang: String?
    /// 默认候选全集从哪份语料读（run.sh 默认传 `scripts/ailab/corpus/capability-route.json`，碑在 `loadDefaultAllKeys`）。
    static var keys: String?

    static func parse() {
        var it = CommandLine.arguments.dropFirst().makeIterator()
        while let a = it.next() {
            switch a {
            case "--text": text = it.next()
            case "--file": file = it.next()
            case "--out": out = it.next()
            case "--home": home = it.next() ?? home
            case "--today": today = it.next()
            case "--lang": lang = it.next()
            case "--keys": keys = it.next()
            case "--no-model": noModel = true
            case "--no-tags": noTags = true
            default:
                FileHandle.standardError.write("✗ 未知参数 \(a)\n".data(using: .utf8)!)
                exit(2)
            }
        }
    }
}

// 默认词表：中英各七个播种分类（`TransactionManager.defaultCategoryNames`）+ 常见币种。
let defaultCategories = ["餐饮", "日用", "交通", "购物", "娱乐", "账单", "订阅",
                         "Dining", "Groceries", "Transport", "Shopping", "Entertainment",
                         "Bills", "Subscriptions"]
let defaultCurrencies = ["GBP", "CNY", "EUR", "USD"]
let defaultAccounts = ["健身卡", "Gym card"]
// 全部会被文字触发的能力（`CapabilityKey` 去掉 `featureGuide`）。
// ⭐ 2026-10-19（B059 · U50）：**读 `scripts/ailab/corpus/capability-route.json` 的 allKeys**（`--keys`，run.sh 默认传）。
//   改前这里是一份手抄名单，碑上写着「与 capability-route.json 的 allKeys 同源」—— 其实是第三份副本
//   （它是生产顺序、51 条；语料那份当时是别的顺序、50 条，少 assistantUndoLast）。今天语料那份已改成
//   生产顺序 51 条、逐位对拍在 `financeTests/EvalCorpusReaderGateTests.swift`，这里读它 ⇒ 名单与顺序**逐字节不变**
//   （2026-10-19 零模型全量回放改前改后逐句对拍为证，见 eval-bench 证据目录）。
//   ⛔ 读不到就 exit 2，⛔ 不回落到内置名单（回落就是又一份副本）。语料文件自带 `allKeys` 时照旧以语料为准。
func loadDefaultAllKeys() -> [String] {
    guard let path = Args.keys else {
        FileHandle.standardError.write("✗ 需要 --keys <capability-route.json>（run.sh 默认会传）\n".data(using: .utf8)!)
        exit(2)
    }
    guard let data = FileManager.default.contents(atPath: path),
          let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let keys = obj["allKeys"] as? [String], !keys.isEmpty else {
        FileHandle.standardError.write("✗ 候选全集读取失败：\(path)\n".data(using: .utf8)!)
        exit(2)
    }
    return keys
}

func loadInput() -> TraceInput {
    let df = DateFormatter()
    df.locale = Locale(identifier: "en_US_POSIX")
    df.dateFormat = "yyyy-MM-dd"
    var input = TraceInput(today: Args.today ?? df.string(from: Date()),
                           home: Args.home,
                           categories: defaultCategories,
                           currencies: defaultCurrencies,
                           accounts: defaultAccounts,
                           merchants: [],
                           templates: [],   // ⚠️ 默认无模板：模板名规则只在语料 vocabulary.template 给了名单时生效
                           allKeys: loadDefaultAllKeys(),
                           cases: [])
    if let text = Args.text {
        input.cases = [TraceCase(id: "adhoc", text: text, lang: Args.lang, expect: nil, note: nil)]
        return input
    }
    guard let file = Args.file, let data = FileManager.default.contents(atPath: file) else {
        FileHandle.standardError.write("✗ 需要 --text 或 --file\n".data(using: .utf8)!)
        exit(2)
    }
    if file.hasSuffix(".json"),
       let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
        if let t = obj["today"] as? String { input.today = t }
        if let h = obj["home"] as? String { input.home = h }
        if let v = obj["vocabulary"] as? [String: [String]] {
            if let c = v["category"], !c.isEmpty { input.categories = c }
            if let c = v["currency"], !c.isEmpty { input.currencies = c }
            if let a = v["account"] { input.accounts = a }
            if let m = v["merchant"] { input.merchants = m }
            if let t = v["template"] { input.templates = t }
        }
        if let k = obj["allKeys"] as? [String], !k.isEmpty { input.allKeys = k }
        let raw = (obj["cases"] as? [[String: Any]]) ?? []
        input.cases = raw.enumerated().compactMap { i, c in
            guard let bridged = c["text"] as? String else { return nil }
            // ⚠️⚠️ JSONSerialization 解出来的是 NSString 桥接串（UTF-16 存储）。生产代码里有
            //   「`lowercased()` 串的 index 去切原串」的写法（`LedgerEditRules.targetAccountPrior` /
            //   `LedgerSentenceRules.loanCounterparty`），原串一旦是桥接串就 SIGTRAP（本机实撞：
            //   「把健身卡改名成健身年卡」--file 崩、--text 不崩）。这里折成原生串，让探针
            //   吃到的与 TextField 给 App 的同一种存储 —— ⛔ 这不是替生产代码掩盖那个坑，
            //   那个坑单独记在审计报告里（Siri/快捷指令传入的串同样可能是桥接串）。
            let text = String(decoding: Array(bridged.utf8), as: UTF8.self)
            return TraceCase(id: (c["id"] as? String) ?? "c\(i)",
                             text: text,
                             lang: c["lang"] as? String,
                             expect: c["expect"] as? [String: Any],
                             note: c["note"] as? String,
                             today: c["today"] as? String,
                             home: c["home"] as? String)
        }
    } else {
        let lines = String(decoding: data, as: UTF8.self)
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
        input.cases = lines.enumerated().map {
            TraceCase(id: "l\($0.offset + 1)", text: $0.element, lang: nil, expect: nil, note: nil)
        }
    }
    return input
}

// MARK: - 模型调用（与 ../Sources/Probes.swift 同一姿势）

/// ⭐ usage 量具（2026-09-23，T5(e) 并入）：最近一次 `generate()` 的 `Response.usage`
///   （SDK 27 API），每句开始前清空、每句结束后写进 JSONL 的 `usage` 字段
///   （`{"in","out","cached","reasoning"}`；grade.py 不读它）。同一份也打到 **stderr**
///   一行 `USAGE {…}`。⛔ stdout 那行人读摘要不动。⚠️ 只在 macOS 27 宿主上有值。
///   ⚠️ 只量第二跳那一次 respond（路由的 tags / verb 两跳在生产代码里，这里不插桩）。
nonisolated(unsafe) var lastUsage: [String: Int]?

func generate(prompt: String, schema: GenerationSchema) async -> Result<GeneratedContent, Error> {
    do {
        let session = LanguageModelSession()
        let response = try await session.respond(to: prompt, schema: schema,
                                                 options: AssistantModelOptions.standard)
        if #available(macOS 27.0, *) {
            let u = response.usage
            lastUsage = ["in": u.input.totalTokenCount, "cached": u.input.cachedTokenCount,
                         "out": u.output.totalTokenCount, "reasoning": u.output.reasoningTokenCount]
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

func errorTag(_ error: Error) -> String { AssistantRouter.errorTag(error) }

// MARK: - 每一跳

func vocabulary(_ input: TraceInput) -> [DeltaRuntimeVocabulary: [String]] {
    var v: [DeltaRuntimeVocabulary: [String]] = [:]
    v[.category] = input.categories
    v[.currency] = input.currencies
    if !input.accounts.isEmpty { v[.account] = input.accounts }
    return v
}

func dayToken(_ d: LedgerSentenceDay) -> String { d.token }

func traceLog(_ text: String, _ input: TraceInput) async -> [String: Any] {
    var out: [String: Any] = ["verb": "log"]
    if let refusal = LedgerSentenceRules.refusal(for: text) {
        out["refusal"] = refusal.rawValue
        return out
    }
    var raw: [String: String] = [:]
    var modelError: String?
    if !Args.noModel, let schema = try? LedgerSentenceSchema.schema(vocabulary: [.category: input.categories]) {
        switch await generate(prompt: LedgerSentenceSchema.prompt(utterance: text), schema: schema) {
        case .success(let content): raw = LedgerSentenceSchema.decode(content)
        case .failure(let e): modelError = errorTag(e)
        }
    }
    out["raw"] = raw
    if let modelError { out["modelError"] = modelError }
    let draft = LedgerSentenceRules.resolve(utterance: text, raw: raw,
                                            categories: input.categories,
                                            currencies: input.currencies,
                                            accounts: input.accounts,
                                            homeCurrency: input.home)
    var d: [String: Any] = [
        "amount": draft.amount.map { String($0) } ?? NSNull(),
        "amountToken": draft.amountToken ?? NSNull(),
        "amountCandidates": draft.amountCandidateCount,
        "currency": draft.currency,
        "day": dayToken(draft.day),
        "daySaid": draft.daySaid,
        "merchant": draft.merchant ?? NSNull(),
        "category": draft.category ?? NSNull(),
        "kind": draft.kind?.rawValue ?? NSNull(),
        "note": draft.note ?? NSNull(),
        "shared": draft.shared,
        "taxRelevant": draft.taxRelevant,
        "account": draft.accountName ?? NSNull(),
        "sessionCount": draft.sessionCount.map { String($0) } ?? NSNull(),
        "canConfirm": draft.canConfirm,
        "missing": draft.missingFields.map(\.rawValue),
    ]
    if let u = LedgerSentenceRules.unsupported(draft) { d["unsupported"] = u.rawValue }
    out["draft"] = d
    return out
}

func traceQuery(_ text: String, _ input: TraceInput) async -> [String: Any] {
    var out: [String: Any] = ["verb": "query"]
    if let refusal = LedgerQueryRules.refusal(for: text) {
        out["refusal"] = refusal.rawValue
        return out
    }
    var raw: [String: String] = [:]
    var modelError: String?
    let zeroModel = LedgerQueryRules.aggregatePrior(text) != nil && LedgerQueryRules.periodPrior(text) != nil
    out["zeroModelPrior"] = zeroModel
    if !Args.noModel, let schema = try? LedgerQuerySchema.schema(vocabulary: vocabulary(input)) {
        switch await generate(prompt: LedgerQuerySchema.prompt(utterance: text, today: input.today), schema: schema) {
        case .success(let content): raw = LedgerQuerySchema.decode(content)
        case .failure(let e): modelError = errorTag(e)
        }
    }
    out["raw"] = raw
    if let modelError { out["modelError"] = modelError }
    let q = LedgerQueryRules.resolve(utterance: text, raw: raw,
                                     categories: input.categories,
                                     currencies: input.currencies,
                                     accounts: input.accounts,
                                     merchants: input.merchants)
    var d: [String: Any] = [
        "aggregate": q.aggregate.rawValue,
        "period": q.period.rawValue,
        "category": q.category ?? NSNull(),
        "currency": q.currency ?? NSNull(),
        "merchant": q.merchant ?? NSNull(),
        "kind": q.kind?.rawValue ?? NSNull(),
        "settleState": q.settleState?.rawValue ?? NSNull(),
        "account": q.account ?? NSNull(),
        "amount": q.amountTag ?? NSNull(),
    ]
    if let u = LedgerQueryRules.unsupported(q) { d["unsupported"] = u.rawValue }
    out["query"] = d
    return out
}

func traceEdit(_ text: String, _ input: TraceInput) async -> [String: Any] {
    var out: [String: Any] = ["verb": "edit"]
    // ⚠️ 生产里这一道拒绝可被单笔层 `EntryEditRules.overridesRefusal` 越过；Mac 上编不到
    //    那一层，所以这里**只记录、不返回** —— 让第二跳照跑，回放测试再判分岔。
    if let refusal = LedgerEditRules.refusal(for: text) {
        out["bulkRefusal"] = refusal.rawValue
    }
    var raw: [String: String] = [:]
    var modelError: String?
    var v: [DeltaRuntimeVocabulary: [String]] = [.category: input.categories]
    if !input.accounts.isEmpty { v[.account] = input.accounts }
    if !Args.noModel, let schema = try? LedgerEditSchema.schema(vocabulary: v) {
        switch await generate(prompt: LedgerEditSchema.prompt(utterance: text, today: input.today), schema: schema) {
        case .success(let content): raw = LedgerEditSchema.decode(content)
        case .failure(let e): modelError = errorTag(e)
        }
    }
    out["raw"] = raw
    if let modelError { out["modelError"] = modelError }
    let r = LedgerEditRules.resolve(utterance: text, raw: raw,
                                    categories: input.categories, accounts: input.accounts)
    out["bulk"] = [
        "action": r.action.rawValue,
        "period": r.period.rawValue,
        "merchant": r.merchant ?? NSNull(),
        "category": r.category ?? NSNull(),
        "targetCategory": r.targetCategory ?? NSNull(),
        "kind": r.kind?.rawValue ?? NSNull(),
        "account": r.account ?? NSNull(),
        "targetKind": r.targetKind?.rawValue ?? NSNull(),
        "targetAccount": r.targetAccount ?? NSNull(),
        "clearsAccount": r.clearsAccount,
        "accountIsEmpty": r.accountIsEmpty,
        "targetSplit": r.targetSplit.map { $0 } ?? NSNull(),
        "targetTaxTag": r.targetTaxTag.map { $0 } ?? NSNull(),
        "amount": r.amountTag ?? NSNull(),
        "everything": r.isExplicitlyEverything,
    ] as [String: Any]
    out["path"] = "bulk"
    if let u = LedgerEditRules.unsupported(r) { out["unsupported"] = u.rawValue }
    return out
}

func traceConfigure(_ text: String, _ input: TraceInput) async -> [String: Any] {
    var out: [String: Any] = ["verb": "configure"]
    let runtime = AssistantRouterRules.RuntimeNames(categories: input.categories, accounts: input.accounts, templates: input.templates)
    let candidates = AssistantCapabilityMatcher.candidates(for: text)
    let options = AssistantCapabilityMatcher.options(for: text, allKeys: input.allKeys, runtime: runtime)
    out["candidates"] = candidates
    out["options"] = options
    var key: String?
    if Args.noModel {
        key = options.count == 1 ? options.first : nil
        out["pick"] = options.count == 1 ? "prior" : "needs-model(\(options.count))"
    } else {
        let outcome = await AssistantRouter.pickCapabilityOutcome(text, allKeys: input.allKeys, runtime: runtime)
        out["pick"] = outcome.label
        key = outcome.key
    }
    guard let key else { return out }
    out["capability"] = key
    let plans = AssistantDeltaSchema.fieldPlans(for: key)
    out["fields"] = plans.map(\.name)
    guard !plans.isEmpty else { return out }
    var v = vocabulary(input)
    v[.rule] = ["星巴克", "Tesco"]
    let templates = input.templates.isEmpty ? ["房租", "Rent"] : input.templates
    v[.template] = templates
    v[.dueTemplate] = templates
    let schema: GenerationSchema?
    do { schema = try AssistantDeltaSchema.schema(plans, vocabulary: v) } catch {
        out["schemaError"] = errorTag(error); return out
    }
    guard let schema, !Args.noModel else { return out }
    let prompt = AssistantDeltaSchema.prompt(utterance: text,
                                             task: AssistantDeltaSchema.taskDescription(for: key),
                                             state: nil, today: input.today)
    switch await generate(prompt: prompt, schema: schema) {
    case .success(let content):
        let values = AssistantDeltaSchema.codePriors(
            AssistantDeltaSchema.decode(content, plans: plans),
            utterance: text, capability: key, vocabulary: v, today: input.today)
        out["delta"] = values
        let lists = AssistantDeltaSchema.decodeLists(content, plans: plans)
        if !lists.isEmpty { out["deltaLists"] = lists }
    case .failure(let e):
        out["modelError"] = errorTag(e)
    }
    return out
}

func traceTeach(_ text: String, _ input: TraceInput) -> [String: Any] {
    var out: [String: Any] = ["verb": "teach"]
    let candidates = AssistantCapabilityMatcher.candidates(for: text)
    out["candidates"] = candidates
    out["outcome"] = candidates.contains("capabilityIndex") ? "capabilityIndex" : "guide(FeatureCatalog.matches — App 侧)"
    return out
}

func verbName(_ v: AssistantVerb) -> String { v.rawValue }

func trace(_ c: TraceCase, _ fileInput: TraceInput) async -> [String: Any] {
    var out: [String: Any] = ["id": c.id, "text": c.text]
    if let l = c.lang { out["lang"] = l }
    if let e = c.expect { out["expect"] = e }
    if let n = c.note { out["note"] = n }
    // 逐句 today（碑在 `TraceCase.today`）。⚠️ 只在语料写了的时候才进 JSONL（既有语料的产物一个字节都不变）。
    var input = fileInput
    if let t = c.today { input.today = t; out["today"] = t }
    if let h = c.home { input.home = h; out["home"] = h }

    lastUsage = nil
    let decision: (route: AssistantRoute, evidence: AssistantRouteEvidence)
    if Args.noModel {
        decision = AssistantRouterRules.decideWithEvidence(
            utterance: c.text, tags: [], modelVerb: nil,
            runtime: .init(categories: input.categories, accounts: input.accounts, templates: input.templates))
    } else {
        decision = await AssistantRouter.route(
            c.text, taggingEnabled: !Args.noTags,
            runtime: .init(categories: input.categories, accounts: input.accounts, templates: input.templates))
    }
    let ev = decision.evidence
    out["gate"] = [
        "domainWord": AssistantRouterRules.hasDomainWord(c.text),
        "amountShape": AssistantRouterRules.hasAmountShape(c.text),
        "domainSignal": ev.domainSignal,
        "tags": ev.tags,
        "tagVerb": ev.tagVerb?.rawValue ?? NSNull(),
        "prior": ev.prior?.rawValue ?? NSNull(),
        "priorMarker": ev.priorMarker ?? NSNull(),
        "modelVerb": ev.modelVerb?.rawValue ?? NSNull(),
    ] as [String: Any]

    switch decision.route {
    case .outOfScope:
        out["route"] = "outOfScope"
    case .unclear:
        out["route"] = "unclear"
    case .verb(let v):
        out["route"] = v.rawValue
        switch v {
        case .log: out["hop2"] = await traceLog(c.text, input)
        case .query: out["hop2"] = await traceQuery(c.text, input)
        case .edit: out["hop2"] = await traceEdit(c.text, input)
        case .configure: out["hop2"] = await traceConfigure(c.text, input)
        case .teach: out["hop2"] = traceTeach(c.text, input)
        }
    }
    if let u = lastUsage { out["usage"] = u }
    return out
}

// MARK: - 人读摘要

func summary(_ t: [String: Any]) -> String {
    let route = (t["route"] as? String) ?? "?"
    var s = "[\(t["id"] ?? "")] \(t["text"] ?? "") → \(route)"
    if let g = t["gate"] as? [String: Any] {
        let ds = (g["domainSignal"] as? Bool) == true ? "D" : "-"
        let tv = (g["tagVerb"] as? String) ?? "-"
        let pr = (g["prior"] as? String).map { "\($0)/\(g["priorMarker"] ?? "")" } ?? "-"
        let mv = (g["modelVerb"] as? String) ?? "-"
        s += "  gate[\(ds) tag=\(tv) prior=\(pr) model=\(mv)]"
    }
    guard let h = t["hop2"] as? [String: Any] else { return s }
    if let r = h["refusal"] as? String { return s + "  REFUSED \(r)" }
    if let d = h["draft"] as? [String: Any] {
        s += "  draft{shop=\(d["merchant"] ?? "·") amt=\(d["amount"] ?? "·") cur=\(d["currency"] ?? "") day=\(d["day"] ?? "") cat=\(d["category"] ?? "·") kind=\(d["kind"] ?? "·") note=\(d["note"] ?? "·") acc=\(d["account"] ?? "·")"
        if (d["shared"] as? Bool) == true { s += " SPLIT" }
        if (d["taxRelevant"] as? Bool) == true { s += " TAX" }
        if let u = d["unsupported"] { s += " UNSUPPORTED=\(u)" }
        s += "}"
    }
    if let q = h["query"] as? [String: Any] {
        s += "  query{agg=\(q["aggregate"] ?? "") per=\(q["period"] ?? "") cat=\(q["category"] ?? "·") cur=\(q["currency"] ?? "·") shop=\(q["merchant"] ?? "·") kind=\(q["kind"] ?? "·") stl=\(q["settleState"] ?? "·") acc=\(q["account"] ?? "·") amt=\(q["amount"] ?? "·")"
        if let u = q["unsupported"] { s += " UNSUPPORTED=\(u)" }
        s += "}"
    }
    if let path = h["path"] as? String {
        if path == "bulk", let b = h["bulk"] as? [String: Any] {
            s += "  bulk{\(b["action"] ?? "") per=\(b["period"] ?? "") shop=\(b["merchant"] ?? "·") cat=\(b["category"] ?? "·")→\(b["targetCategory"] ?? "·") kind=\(b["kind"] ?? "·")→\(b["targetKind"] ?? "·") acc=\(b["account"] ?? "·")→\(b["targetAccount"] ?? "·") split→\(b["targetSplit"] ?? "·") tax→\(b["targetTaxTag"] ?? "·") amt=\(b["amount"] ?? "·") all=\(b["everything"] ?? false)"
            if let u = h["unsupported"] { s += " UNSUPPORTED=\(u)" }
            if let u = h["bulkRefusal"] { s += " bulkRefusal=\(u)" }
            s += "}"
        }
    }
    if h["verb"] as? String == "configure" {
        s += "  cfg{cands=\((h["candidates"] as? [String] ?? []).joined(separator: ",")) opts=\((h["options"] as? [String] ?? []).count) pick=\(h["pick"] ?? "·")"
        if let d = h["delta"] as? [String: String] {
            s += " delta=" + d.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ",")
        }
        if let l = h["deltaLists"] as? [String: [String]] {
            s += " lists=" + l.map { "\($0.key)=\($0.value.joined(separator: "|"))" }.joined(separator: ",")
        }
        if let e = h["modelError"] { s += " ERR=\(e)" }
        s += "}"
    }
    if h["verb"] as? String == "teach" {
        s += "  teach{\(h["outcome"] ?? "")}"
    }
    return s
}

// MARK: - main

Args.parse()
let input = loadInput()

if !Args.noModel {
    // 环境戳：真调一次 respond()（availability 会谎报，见 ../Sources/Env.swift）。
    let session = LanguageModelSession()
    do {
        _ = try await session.respond(to: "Reply with the single word OK.",
                                      options: AssistantModelOptions.standard)
    } catch {
        FileHandle.standardError.write("✗ 端侧模型不可用：\(errorTag(error))（exit 3）\n".data(using: .utf8)!)
        exit(3)
    }
}

var outHandle: FileHandle?
if let path = Args.out {
    FileManager.default.createFile(atPath: path, contents: nil)
    outHandle = FileHandle(forWritingAtPath: path)
}
let started = Date()
for c in input.cases {
    let t = await trace(c, input)
    print(summary(t))
    if let outHandle,
       let data = try? JSONSerialization.data(withJSONObject: t, options: [.sortedKeys, .withoutEscapingSlashes]) {
        outHandle.write(data)
        outHandle.write("\n".data(using: .utf8)!)
    }
}
outHandle?.closeFile()
FileHandle.standardError.write("· \(input.cases.count) 句，耗时 \(Int(Date().timeIntervalSince(started)))s\n".data(using: .utf8)!)
