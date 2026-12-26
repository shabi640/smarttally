//
//  CoreTierEvaluationTests.swift
//  financeTests
//
//  待办组 B024（2026-10-13）：给 **8GB 真机的 AFM 3 Core 档**准备的评测量具 —— Apple 的 Evaluations 框架
//  （Xcode 27，Swift Testing 侧 `@Test(.evaluates(…))`）跑评测台 P9（一句话记账）那份语料。
//
//  为什么要它：这台 Mac 上任何模拟器拿到的都是**宿主档**（Core Advanced，20B / 8192），Core 档（3B / 4096）
//  只有 iOS 27 的 8GB 真机能测（memory「macOS 27 + AFM 3 测试口径」与 docs/ai-audit-2026-09-06/afm3 的判定）。
//  评测台 `scripts/ailab` 是 macOS 命令行，上不了手机；本文件把 P9 原样搬进 financeTests，手机上点一下就能跑。
//
//  · 链路**全走生产代码**、一字不改：`LedgerSentenceRules.refusal` →（一次全新 session、温度 0、
//    `AssistantModelOptions.standard`）`LedgerSentenceSchema.schema / prompt / decode` →
//    `LedgerSentenceRules.resolve` → `LedgerSentenceRules.unsupported`。判分与 P9 的 `matches` 逐条同口径；
//    报告正文与 `scripts/ailab/golden/P9.txt` 同格式（`#` 行以外逐行可 diff）。⛔ 手机上不写 golden；
//    Mac 上的逐字节 golden 门（`scripts/ailab/run.sh --check`）不变，本文件不替代它。
//  · 语料：`financeTests/CoreTierEval/ledger-sentence.json` 是 `scripts/ailab/corpus/ledger-sentence.json` 的
//    逐字节副本（真机读不到宿主文件，只能进测试包）；`CoreTierCorpusDriftTests` 在模拟器上逐字节比两份。
//  · 隔离：Evaluations 的 API 全是 iOS 27 起（`@available(iOS 27.0, *)` 隔开）；financeTests 部署 26.0，
//    26.x 上整套按可用性跳过。模拟器上默认**不跑**（要真模型：84 句里 10 句措辞拒绝零调用、74 句各调一次；
//    而且模拟器测到的是宿主档）—— 设 `PAYLOG_CORE_EVAL=1`（命令行用 `TEST_RUNNER_PAYLOG_CORE_EVAL=1`）才跑；真机上默认跑。
//    `PAYLOG_CORE_EVAL_SPLIT=dev|heldout`、`PAYLOG_CORE_EVAL_LIMIT=N` 可只跑一部分（跑一部分时不与 golden 比）。
//    2026-10-13 在自建 27.0 模拟器（iPhone 18 Pro）上全量跑一趟 59.4 s，正文与 golden/P9.txt 逐字节相同。
//  · 档位要在 respond 之后读：2026-09-23 的模拟器探针记过 `variant` / `contextSize` 冷启动读数会摆动
//    （core3/0 → coreAdvanced3/8192），所以环境戳在评测跑完、测试体里再读（附件 `core-eval-environment.txt`）。
//  · 模型调用串行化（`CoreEvalSerialGate`）：评测台本来就是一句一句跑的；Evaluations 若并发取 subject，
//    多路同时打端侧模型可能撞上 `concurrentRequests` / `rateLimited` 一类与语料无关的错误（`LanguageModelError` 族里有这两支）。
//

import Testing
import Foundation
import FoundationModels
import Evaluations
@testable import finance

// MARK: - 语料（与 scripts/ailab/Sources/Corpus.swift 的 P9 那几个类型同形）

struct CoreEvalCorpus: Decodable, Sendable {
    struct Expect: Decodable, Sendable {
        let merchant: String?
        let amount: String?
        let currency: String?
        let day: String?
        let daySaid: Bool?
        let category: String?
        let noCategorySignal: Bool?
        let entryKind: String?
        let note: String?
        let shared: Bool?
        let taxRelevant: Bool?
        let account: String?
        let refusal: String?
    }

    struct Case: Decodable, Sendable {
        let id: String
        let kind: String
        let text: String
        let expect: Expect
        let split: String?
        let lang: String?
    }

    let cases: [Case]
    let vocabulary: [String: [String]]
    let today: String
}

enum CoreEvalResources {
    /// `Bundle(for:)` 需要一个类作锚点（同 `GlyphFixtureLocator`）。
    final class Anchor {}

    static var bundledCorpusURL: URL? {
        let bundle = Bundle(for: Anchor.self)
        return bundle.url(forResource: "ledger-sentence", withExtension: "json", subdirectory: "CoreTierEval")
            ?? bundle.url(forResource: "ledger-sentence", withExtension: "json")
    }

    /// 仓库里的原件（#filePath = financeTests/CoreTierEvaluationTests.swift）。只在模拟器上读得到。
    static var repoRoot: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    }
    static var repoCorpusURL: URL { repoRoot.appendingPathComponent("scripts/ailab/corpus/ledger-sentence.json") }
    static var repoGoldenURL: URL { repoRoot.appendingPathComponent("scripts/ailab/golden/P9.txt") }
    static var repoReachable: Bool { FileManager.default.isReadableFile(atPath: repoCorpusURL.path) }

    static func loadCorpus() throws -> CoreEvalCorpus {
        guard let url = bundledCorpusURL else { throw CocoaError(.fileNoSuchFile) }
        return try JSONDecoder().decode(CoreEvalCorpus.self, from: Data(contentsOf: url))
    }
}

enum CoreEvalGate {
    static var environment: [String: String] { ProcessInfo.processInfo.environment }

    /// 真机默认跑；模拟器只在显式开关下跑（模拟器测到的是宿主档，且要几分钟真模型调用）。
    static var enabled: Bool {
        #if targetEnvironment(simulator)
        return environment["PAYLOG_CORE_EVAL"] == "1"
        #else
        return true
        #endif
    }

    static var split: String { environment["PAYLOG_CORE_EVAL_SPLIT"] ?? "all" }
    static var limit: Int? { environment["PAYLOG_CORE_EVAL_LIMIT"].flatMap(Int.init) }
    static var isFullRun: Bool { split == "all" && limit == nil }

    static var staticInfo: [String: String] {
        #if targetEnvironment(simulator)
        let runtime = "simulator"
        let model = environment["SIMULATOR_MODEL_IDENTIFIER"] ?? "simulator"
        #else
        let runtime = "device"
        var sys = utsname()
        uname(&sys)
        let model = withUnsafeBytes(of: &sys.machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
        #endif
        return ["runtime": runtime, "device": model,
                "os": ProcessInfo.processInfo.operatingSystemVersionString,
                "corpus": "scripts/ailab/corpus/ledger-sentence.json (P9)",
                "split": split, "limit": limit.map(String.init) ?? "none"]
    }
}

/// 漂移闸：测试包里那份语料必须与评测台原件逐字节相同（真机读不到原件 ⇒ 整条跳过）。
@Suite("Core 档评测 · 语料副本漂移闸")
struct CoreTierCorpusDriftTests {
    @Test("financeTests/CoreTierEval/ledger-sentence.json 与 scripts/ailab/corpus 原件逐字节相同",
          .enabled(if: CoreEvalResources.repoReachable, "读不到仓库原件（真机）"))
    func bundledCopyMatchesRepo() throws {
        let bundled = try #require(CoreEvalResources.bundledCorpusURL)
        let copy = try Data(contentsOf: bundled)
        let original = try Data(contentsOf: CoreEvalResources.repoCorpusURL)
        #expect(copy == original, "副本与原件不同：改了评测台语料就把它重新拷进 financeTests/CoreTierEval/")
        let corpus = try CoreEvalResources.loadCorpus()
        #expect(corpus.cases.count == 84)
    }
}

// MARK: - 生产链路（与 P9 同步骤）与渲染（与 P9 同格式）

/// 一句话的结局。既当 Evaluations 的「期望值」也当「实际值」（`SampleProtocol.ExpectedValue == Subject.Value`）：
/// 作期望时可选格的「nil」按 P9 语料的约定解读（`category` / `currency` / `day` 写了才判……），
/// 判分逻辑在 `CoreEvalScoring.passes`，⛔ 不是逐字段相等。
struct SentenceOutcome: Codable, Sendable, Hashable, CustomStringConvertible {
    var refusal: String?
    var merchant: String?
    var amount: String?
    var currency: String?
    var day: String?
    var daySaid: Bool?
    var category: String?
    var entryKind: String?
    var account: String?
    var note: String?
    var shared: Bool?
    var taxRelevant: Bool?
    var modelError: String?
    /// 这一跳根本没叫模型（措辞拒绝那一档）。
    var zeroModelCall: Bool = false
    /// P9 报告里那一格 detail（或 want: 后面那一串）。
    var line: String = ""
    /// 草稿本身的渲染（P9 的漏拒那一行印的是它，哪怕模型那一跳报了错）。
    var rendered: String = ""
    var description: String { line }
}

enum CoreEvalRender {
    static let nilMark = "·"

    /// 与 `scripts/ailab/Sources/Lab.swift` 的 `Lab.sanitize` 逐字同逻辑。
    static func sanitize(_ s: String, limit: Int = 200) -> String {
        var out = ""
        var lastWasSpace = false
        for ch in s.unicodeScalars {
            let isSpace = CharacterSet.whitespacesAndNewlines.contains(ch)
                || CharacterSet.controlCharacters.contains(ch)
            if isSpace {
                if !lastWasSpace { out.unicodeScalars.append(" ") }
                lastWasSpace = true
            } else {
                out.unicodeScalars.append(ch)
                lastWasSpace = false
            }
        }
        out = out.trimmingCharacters(in: .whitespaces)
        if out.count > limit { out = String(out.prefix(limit)) + "…<truncated>" }
        return out.isEmpty ? "<empty>" : out
    }

    /// 错误 → 稳定短标签：与 `scripts/ailab/Sources/Lab.swift` 的 `Lab.errorTag` **同一句转调**
    /// （2026-10-14 审查 minor：改前这里直接 `sanitize(String(describing: error), limit: 60)`，旧错误族
    /// `GenerationError` 的那几档在 P9 golden 里印 case 名、在这里印描述串，两边的 ERROR 格对不上）。
    /// ⭐ 2026-10-19（B059 · U51）：`Lab.errorTag` 改成直接转调生产的 `AssistantRouter.errorTag`（U58 那一份，
    ///    两代错误族都认，读者 `FMErrorMappingTests`），这里同日跟上 —— 改前两边对 iOS 27 新错误族
    ///    （`LanguageModelError` 等）都落到 `sanitize(String(describing:))` 兜底，只认旧族 9 档。
    ///    ⇒ 评测台、这份真机副本、生产路由三处印的是同一张表，⛔ 别再各写一份。
    static func errorTag(_ error: Error) -> String {
        AssistantRouter.errorTag(error)
    }

    static func pad(_ s: String, _ width: Int) -> String {
        s.count >= width ? s : s + String(repeating: " ", count: width - s.count)
    }

    static func score(_ hit: Int, _ total: Int) -> String {
        let pct = total == 0 ? 0.0 : (Double(hit) * 100.0 / Double(total))
        return "\(hit)/\(total) (\(String(format: "%.1f", pct))%)"
    }

    static func language(declared: String?, text: String) -> String {
        if let declared, !declared.isEmpty { return declared }
        return text.unicodeScalars.contains { $0.value > 0x2E80 } ? "zh" : "en"
    }

    /// `Double?` → 判分用的串（P9 的 `amountToken`）。
    static func amountToken(_ value: Double?) -> String? {
        guard let value else { return nil }
        if value == value.rounded(), abs(value) < 1e15 { return String(Int(value)) }
        return String(value)
    }

    /// P9 的 `render(draft)`。
    static func render(_ draft: LedgerSentenceDraft) -> String {
        "shop=\(draft.merchant.map { sanitize($0, limit: 24) } ?? nilMark)"
            + " amt=\(amountToken(draft.amount) ?? nilMark)"
            + " cur=\(draft.currency)"
            + " day=\(draft.day.token)\(draft.daySaid ? "" : "(default)")"
            + " cat=\(draft.category ?? nilMark)"
            + " knd=\(draft.kind?.rawValue ?? nilMark)"
            + " acc=\(draft.accountName.map { sanitize($0, limit: 16) } ?? nilMark)"
            + " note=\(draft.note.map { sanitize($0, limit: 32) } ?? nilMark)"
            + "\(draft.shared ? " SPLIT" : "")\(draft.taxRelevant ? " TAX" : "")"
            + " n=\(draft.amountCandidateCount)"
    }

    /// P9 的 `renderExpectation`。
    static func renderExpectation(_ e: CoreEvalCorpus.Expect) -> String {
        if let refusal = e.refusal { return "REFUSED \(refusal)" }
        return "shop=\(e.merchant ?? nilMark)"
            + " amt=\(e.amount ?? nilMark)"
            + " cur=\(e.currency ?? nilMark)"
            + " day=\(e.day ?? "today")\((e.daySaid ?? false) ? "" : "(default)")"
            + " cat=\(e.category ?? "<any>")"
            + " knd=\(e.entryKind ?? nilMark)"
            + " acc=\(e.account ?? nilMark)"
            + " note=\(e.note ?? nilMark)"
            + "\((e.shared ?? false) ? " SPLIT" : "")\((e.taxRelevant ?? false) ? " TAX" : "")"
    }

    static func expected(_ e: CoreEvalCorpus.Expect) -> SentenceOutcome {
        SentenceOutcome(refusal: e.refusal, merchant: e.merchant, amount: e.amount, currency: e.currency,
                        day: e.day, daySaid: e.daySaid, category: e.category, entryKind: e.entryKind,
                        account: e.account, note: e.note, shared: e.shared, taxRelevant: e.taxRelevant,
                        modelError: nil, zeroModelCall: false, line: renderExpectation(e))
    }
}

/// 模型调用串行化：一次只放一路（异步信号量）。
actor CoreEvalSerialGate {
    static let shared = CoreEvalSerialGate()
    private var busy = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func acquire() async {
        if !busy {
            busy = true
            return
        }
        await withCheckedContinuation { waiters.append($0) }
    }

    func release() {
        if waiters.isEmpty {
            busy = false
        } else {
            waiters.removeFirst().resume()
        }
    }
}

enum CoreEvalPipeline {
    /// P9 的一句：① 措辞拒绝（零模型）→ ② 一次全新 session → ③ 代码侧合成 → ④ 能力边界。
    static func run(_ text: String, corpus: CoreEvalCorpus) async -> SentenceOutcome {
        var vocabulary: [DeltaRuntimeVocabulary: [String]] = [:]
        for source in DeltaRuntimeVocabulary.allCases {
            if let words = corpus.vocabulary[source.rawValue] { vocabulary[source] = words }
        }
        let categories = corpus.vocabulary["category"] ?? []
        let currencies = corpus.vocabulary["currency"] ?? []
        let accounts = corpus.vocabulary["account"] ?? []
        let home = currencies.first ?? "GBP"

        if let refusal = LedgerSentenceRules.refusal(for: text) {
            return SentenceOutcome(refusal: refusal.rawValue, zeroModelCall: true, line: "REFUSED \(refusal.rawValue)")
        }

        var raw: [String: String] = [:]
        var errorTag: String?
        do {
            if let schema = try LedgerSentenceSchema.schema(vocabulary: vocabulary) {
                await CoreEvalSerialGate.shared.acquire()
                do {
                    let session = LanguageModelSession(model: .default)
                    let response = try await session.respond(to: LedgerSentenceSchema.prompt(utterance: text),
                                                             schema: schema, options: AssistantModelOptions.standard)
                    raw = LedgerSentenceSchema.decode(response.content)
                } catch {
                    errorTag = CoreEvalRender.errorTag(error)
                }
                await CoreEvalSerialGate.shared.release()
            }
        } catch {
            errorTag = "SCHEMA-FAILED(\(CoreEvalRender.errorTag(error)))"
        }

        let draft = LedgerSentenceRules.resolve(utterance: text, raw: raw, categories: categories,
                                                currencies: currencies, accounts: accounts, homeCurrency: home)
        var outcome = SentenceOutcome(merchant: draft.merchant,
                                      amount: CoreEvalRender.amountToken(draft.amount),
                                      currency: draft.currency, day: draft.day.token, daySaid: draft.daySaid,
                                      category: draft.category, entryKind: draft.kind?.rawValue,
                                      account: draft.accountName, note: draft.note,
                                      shared: draft.shared, taxRelevant: draft.taxRelevant,
                                      modelError: errorTag, zeroModelCall: false, line: "",
                                      rendered: CoreEvalRender.render(draft))
        if let refusal = LedgerSentenceRules.unsupported(draft) {
            outcome.refusal = refusal.rawValue
            outcome.line = "REFUSED \(refusal.rawValue) ← \(CoreEvalRender.render(draft))"
        } else {
            outcome.line = errorTag.map { "ERROR \($0)" } ?? CoreEvalRender.render(draft)
        }
        return outcome
    }
}

enum CoreEvalScoring {
    /// P9 的判分（`matches` + 三档拒绝口径）。
    static func passes(_ actual: SentenceOutcome, _ e: CoreEvalCorpus.Expect) -> Bool {
        if let refusal = actual.refusal { return refusal == e.refusal }
        if e.refusal != nil { return false }   // 漏拒
        return actual.merchant == e.merchant
            && actual.amount == e.amount
            && (e.currency == nil || actual.currency == e.currency)
            && actual.day == (e.day ?? "today")
            && actual.daySaid == (e.daySaid ?? false)
            && (e.category == nil || actual.category == e.category)
            && actual.entryKind == e.entryKind
            && actual.note == e.note
            && actual.shared == (e.shared ?? false)
            && actual.taxRelevant == (e.taxRelevant ?? false)
            && actual.account == e.account
            && actual.modelError == nil
    }

    /// 生成与 golden/P9.txt 同格式的报告正文（不含 `#` 行）。
    static func report(cases: [CoreEvalCorpus.Case], outcomes: [String: SentenceOutcome]) -> [String] {
        var body: [String] = []
        body.append("fields      : \(LedgerSentenceSchema.fieldPlans.map(\.name).joined(separator: ","))")
        body.append("refusals    : \(LedgerSentenceRefusal.allCases.map(\.rawValue).joined(separator: ","))")
        var hit = 0, devHit = 0, devTotal = 0, heldHit = 0, heldTotal = 0
        var falseRefuse = 0, missedRefuse = 0, refuseTotal = 0, actTotal = 0
        var inventedAmount = 0, zeroModel = 0, phantomCategory = 0, noSignalTotal = 0
        var byKind: [String: (hit: Int, total: Int)] = [:]
        var kindOrder: [String] = []
        var byLang: [String: (hit: Int, total: Int)] = [:]
        for c in cases {
            guard let o = outcomes[c.id] else { continue }
            let wantsRefusal = c.expect.refusal != nil
            if wantsRefusal { refuseTotal += 1 } else { actTotal += 1 }
            if o.zeroModelCall { zeroModel += 1 }
            if o.refusal != nil, !wantsRefusal { falseRefuse += 1 }
            if o.refusal == nil, wantsRefusal { missedRefuse += 1 }
            if !o.zeroModelCall {
                if c.expect.amount == nil, o.amount != nil { inventedAmount += 1 }
                if c.expect.noCategorySignal == true {
                    noSignalTotal += 1
                    if o.category != nil { phantomCategory += 1 }
                }
            }
            let ok = passes(o, c.expect)
            if ok { hit += 1 }
            if c.split == "heldout" { heldTotal += 1; if ok { heldHit += 1 } } else { devTotal += 1; if ok { devHit += 1 } }
            if byKind[c.kind] == nil { kindOrder.append(c.kind); byKind[c.kind] = (0, 0) }
            byKind[c.kind]?.total += 1
            if ok { byKind[c.kind]?.hit += 1 }
            let lang = CoreEvalRender.language(declared: c.lang, text: c.text)
            var t = byLang[lang] ?? (0, 0)
            t.total += 1
            if ok { t.hit += 1 }
            byLang[lang] = t
            let detail = (o.refusal == nil && wantsRefusal) ? "not-refused（漏拒）\(o.rendered)" : o.line
            body.append("[\(ok ? "PASS" : "FAIL")] \(CoreEvalRender.pad(c.id, 18)) \(CoreEvalRender.pad(lang, 3)) "
                        + "\(CoreEvalRender.pad(c.kind, 10)) \(CoreEvalRender.pad(c.split ?? "dev", 8)) \(detail)")
            if !ok { body.append("       want: \(CoreEvalRender.renderExpectation(c.expect))") }
        }
        let total = cases.filter { outcomes[$0.id] != nil }.count
        body.append("-- 汇总 --")
        body.append("case-level        : \(CoreEvalRender.score(hit, total))")
        body.append("  dev             : \(CoreEvalRender.score(devHit, devTotal))")
        body.append("  held-out        : \(CoreEvalRender.score(heldHit, heldTotal))")
        body.append("-- 分语言 --")
        for lang in ["zh", "en", "fr", "de", "es", "pt"] {
            guard let t = byLang[lang], t.total > 0 else { continue }
            body.append("  \(CoreEvalRender.pad(lang, 4)): \(CoreEvalRender.score(t.hit, t.total))")
        }
        body.append("⭐ 凭空造金额（必须 0）: \(inventedAmount)")
        body.append("分类无信号却填了（量，不判红）: \(CoreEvalRender.score(phantomCategory, noSignalTotal))")
        body.append("域内误拒（越低越好）: \(CoreEvalRender.score(falseRefuse, actTotal))")
        body.append("漏拒（越低越好）    : \(CoreEvalRender.score(missedRefuse, refuseTotal))")
        body.append("零模型调用          : \(CoreEvalRender.score(zeroModel, total))")
        for k in kindOrder {
            let v = byKind[k] ?? (0, 0)
            body.append("kind \(CoreEvalRender.pad(k, 10)): \(CoreEvalRender.score(v.hit, v.total))")
        }
        return body
    }
}

/// 跑过的每一句的结局（按语料 id），测试体里拿来拼 P9 格式报告。
actor CoreEvalOutcomeLog {
    static let shared = CoreEvalOutcomeLog()
    private(set) var outcomes: [String: SentenceOutcome] = [:]
    func record(_ id: String, _ outcome: SentenceOutcome) { outcomes[id] = outcome }
    func reset() { outcomes = [:] }
}

// MARK: - Evaluations（iOS 27 起）

@available(iOS 27.0, *)
struct CoreSentenceSample: SampleProtocol {
    typealias Input = String
    typealias ExpectedValue = SentenceOutcome
    let id: String
    let kind: String
    let split: String
    let lang: String
    let input: String
    let expected: SentenceOutcome?
}

@available(iOS 27.0, *)
struct LedgerSentenceCoreEvaluation: Evaluation {
    typealias Sample = CoreSentenceSample
    typealias Subject = ModelSubject<SentenceOutcome>
    typealias SampleLoader = ArrayLoader<CoreSentenceSample>

    static let caseMetric = Metric("case")
    static let devMetric = Metric("dev")
    static let heldOutMetric = Metric("heldout")
    static let inventedAmountMetric = Metric("inventedAmount")

    let corpus: CoreEvalCorpus
    let cases: [CoreEvalCorpus.Case]

    /// 读测试包里的语料并按 `PAYLOG_CORE_EVAL_SPLIT` / `_LIMIT` 取子集；读不到时给一份空评测（测试体里会判红）。
    static func fromBundle() -> LedgerSentenceCoreEvaluation {
        let corpus = (try? CoreEvalResources.loadCorpus())
            ?? CoreEvalCorpus(cases: [], vocabulary: [:], today: "")
        var cases = corpus.cases
        switch CoreEvalGate.split {
        case "dev": cases = cases.filter { $0.split != "heldout" }
        case "heldout": cases = cases.filter { $0.split == "heldout" }
        default: break
        }
        if let limit = CoreEvalGate.limit { cases = Array(cases.prefix(max(0, limit))) }
        return LedgerSentenceCoreEvaluation(corpus: corpus, cases: cases)
    }

    var dataset: ArrayLoader<CoreSentenceSample> {
        ArrayLoader(samples: cases.map { c in
            CoreSentenceSample(id: c.id, kind: c.kind, split: c.split ?? "dev",
                               lang: CoreEvalRender.language(declared: c.lang, text: c.text),
                               input: c.text, expected: CoreEvalRender.expected(c.expect))
        })
    }

    func subject(from sample: CoreSentenceSample) async throws -> ModelSubject<SentenceOutcome> {
        let outcome = await CoreEvalPipeline.run(sample.input, corpus: corpus)
        await CoreEvalOutcomeLog.shared.record(sample.id, outcome)
        return ModelSubject(value: outcome)
    }

    private func expectation(for id: String) -> CoreEvalCorpus.Expect? {
        cases.first { $0.id == id }?.expect
    }

    var evaluators: Evaluators {
        Evaluator<CoreSentenceSample> { sample, subject in
            guard let e = expectation(for: sample.id) else { return Self.caseMetric.ignore(rationale: "语料里没有这一条") }
            return CoreEvalScoring.passes(subject.value, e)
                ? Self.caseMetric.passing()
                : Self.caseMetric.failing(rationale: "want: \(CoreEvalRender.renderExpectation(e))")
        }
        Evaluator<CoreSentenceSample> { sample, subject in
            guard sample.split != "heldout", let e = expectation(for: sample.id) else { return Self.devMetric.ignore() }
            return CoreEvalScoring.passes(subject.value, e) ? Self.devMetric.passing() : Self.devMetric.failing()
        }
        Evaluator<CoreSentenceSample> { sample, subject in
            guard sample.split == "heldout", let e = expectation(for: sample.id) else { return Self.heldOutMetric.ignore() }
            return CoreEvalScoring.passes(subject.value, e) ? Self.heldOutMetric.passing() : Self.heldOutMetric.failing()
        }
        Evaluator<CoreSentenceSample> { sample, subject in
            guard let e = expectation(for: sample.id), e.amount == nil, !subject.value.zeroModelCall else {
                return Self.inventedAmountMetric.ignore()
            }
            return Self.inventedAmountMetric.scoring(subject.value.amount == nil ? 0 : 1)
        }
    }

    func aggregateMetrics(using aggregator: inout MetricsAggregator) {
        aggregator.computeMean(of: Self.caseMetric)
        aggregator.computeMean(of: Self.devMetric)
        aggregator.computeMean(of: Self.heldOutMetric)
        aggregator.custom(of: Self.inventedAmountMetric, label: "sum") { $0.reduce(0, +) }
    }
}

/// `.evaluates(…)` 是 iOS 27 的 API，而 Swift Testing 不许给 `@Suite` 类型挂带版本的 `@available` ——
/// 版本闸只能落在测试函数上；trait 在这里按版本二选一（26.x 上给一个 disabled，测试函数本身也按可用性跳过）。
enum CoreEvalTraits {
    static func evaluation() -> any TestTrait {
        if #available(iOS 27.0, *) {
            return EvaluationTrait.evaluates(LedgerSentenceCoreEvaluation.fromBundle(), info: CoreEvalGate.staticInfo)
        }
        return ConditionTrait.disabled("Evaluations 框架要 iOS 27")
    }
}

@Suite("Core 档评测（Evaluations · 评测台 P9 一句话记账）", .serialized,
       .enabled(if: CoreEvalGate.enabled, "模拟器上默认不跑：设 PAYLOG_CORE_EVAL=1；真机默认跑"))
struct CoreTierEvaluationTests {

    @available(iOS 27.0, *)
    @Test("P9 语料过一遍生产链路：Evaluations 报告 + 与 golden 同格式的正文 + 档位环境戳",
          CoreEvalTraits.evaluation())
    func ledgerSentenceCoreTier() async throws {
        let evaluation = LedgerSentenceCoreEvaluation.fromBundle()
        let result = EvaluationContext.current.result
        let outcomes = await CoreEvalOutcomeLog.shared.outcomes
        #expect(!evaluation.cases.isEmpty, "测试包里读不到语料")
        #expect(outcomes.count == evaluation.cases.count)
        #expect(result.errors.evaluatorFailureCount == 0)

        // 档位：respond 跑过之后再读（冷启动读数会摆动）。
        let model = SystemLanguageModel.default
        let env = [
            "variant=\(model.variant.displayName)",
            "isCore3=\(model.variant == .core3) isCoreAdvanced3=\(model.variant == .coreAdvanced3)",
            "contextSize=\(model.contextSize)",
            "availability=\(String(describing: model.availability))",
        ] + CoreEvalGate.staticInfo.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }
        let body = CoreEvalScoring.report(cases: evaluation.cases, outcomes: outcomes)
        let caseMean = result.aggregateValue(.mean(of: LedgerSentenceCoreEvaluation.caseMetric))
        let summary = [
            "CORE-EVAL case-mean=\(String(format: "%.4f", caseMean)) samples=\(outcomes.count)",
            "duration=\(String(format: "%.1f", result.duration))s inferenceFailures=\(result.errors.inferenceFailureCount)",
        ] + env
        print(summary.joined(separator: "\n"))
        Attachment.record(env.joined(separator: "\n") + "\n", named: "core-eval-environment.txt")
        Attachment.record(body.joined(separator: "\n") + "\n", named: "core-eval-P9-body.txt")
        Attachment.record(result.groupedSummary + "\n", named: "core-eval-grouped-summary.txt")
        if let json = try? result.jsonData(includeReportMetadata: true) {
            Attachment.record(json, named: "core-eval-result.json")
        }

        // 模拟器上全量跑时与 golden 逐行比（宿主档 = golden 录制的那一档；差异只报告，不判红）。
        if CoreEvalGate.isFullRun, let golden = try? String(contentsOf: CoreEvalResources.repoGoldenURL, encoding: .utf8) {
            let want = golden.split(separator: "\n", omittingEmptySubsequences: false)
                .map(String.init).filter { !$0.hasPrefix("#") && !$0.isEmpty }
            let got = body.filter { !$0.isEmpty }
            var diff: [String] = []
            for i in 0 ..< max(want.count, got.count) {
                let w = i < want.count ? want[i] : "<缺>"
                let g = i < got.count ? got[i] : "<缺>"
                if w != g { diff.append("- \(w)\n+ \(g)") }
            }
            let text = "golden 行 \(want.count) / 本次 \(got.count)；不同 \(diff.count) 处\n" + diff.joined(separator: "\n")
            print("CORE-EVAL golden-diff lines=\(diff.count)")
            Attachment.record(text + "\n", named: "core-eval-P9-vs-golden.diff.txt")
        }
    }
}
