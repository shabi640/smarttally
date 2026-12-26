//
//  EvalCorpusReaderGateTests.swift
//  financeTests
//
//  ⭐ 评测台的**参数读者门**（B059 · RDL-AIC-06，2026-10-19）。
//
//  问题：评测台（`scripts/ailab`）P4 量的是「每条能力的每一格参数抽得准不准」，P6 / P10 量「这句话落在哪条能力上」，
//  参数没有读者会造成假绿，2026-09-02 收账批已在案（`ai-coverage-closure-2026-09-02.md` 的②）；
//  此后仍缺一条能持续检查语料与生产覆盖是否漂移的机器读者，直到本门落地：
//   · P6 / P10 的候选全集 `capability-route.json` 的 allKeys 落后生产（少 `assistantUndoLast`，顺序也不同）；
//   · P4 的语料 `delta-config.json` 里 13 格 fieldPlans **从来没有一句正向期望**（2026-10-19 实数，读者门落地同批补齐）——
//     那几格在评测台上**永远绿**：期望 nil、实测 nil；`.runtime` 那几格连词表都没有时整格不进 schema，更是结构上的假绿
//     （裁定 47 写下的陷阱：`docs/ai-coverage-rulings-2026-09-01.md`）。
//  这一份测试把那条「如实记」的人工纪律变成机器读者。⛔ 不调模型、⛔ 不 import FoundationModels（同 `SingleEntryCorpusReplayTests`：
//  从 `#filePath` 定位仓库里的语料，不把评测语料打进产品包）。
//
//  四条断言：
//   ① `capability-route.json` 的 allKeys **逐位等于** `CapabilityKey.allCases` 去掉 `featureGuide`（生产
//      `SmartSettingsView.resolveConfigure` 交给 `pickCapability` 的那一份）。⭐ 逐位而不是集合：先验落空时整张表原样进
//      `capabilityPrompt` 与 anyOf，而 P2 量过 anyOf 有排列偏置 —— 顺序不同，评测台量的就不是生产那份 prompt。
//   ② 每条能力的每一格 `AssistantDeltaSchema.fieldPlans` 在 `delta-config.json` 里**至少有一句正向期望**（期望值非空），
//      否则必须进下面的豁免表（每条写理由与翻案条件）；`.runtime` / `.runtimeSet` 的格还要求语料 vocabulary 里有那一个域。
//      顺带：语料里写的能力名必须是真的 `CapabilityKey`、期望的键必须是那条能力真有的格（写错一个键 = 那一句的正向期望
//      永远不被判 —— 评测台只按 fieldPlans 逐格比，多出来的键静默忽略）。
//   ③ P7 / P8 / P9 三份窄 schema（`LedgerQuerySchema` / `LedgerEditSchema` / `LedgerSentenceSchema` 的 fieldPlans）
//      各自在自己的语料里同样有正向期望，`.runtime` 格的域同样在。
//   ④ 豁免表**反向**：豁免的格必须仍然没有读者（补了句子却不删豁免 ⇒ 红），且豁免指的必须是真实存在的格。
//
//  ⚠️ 负对照（2026-10-19 实跑，证据在 `docs/validation/eval-reader-gate-2026-10-19/`）：
//   删掉 delta-config 里全部 widgetBarsSet 句 ⇒ ② 红；给一条能力临时加一格假字段 ⇒ ② 红；allKeys 少一条 / 换一位 ⇒ ① 红。
//

import Foundation
import Testing
@testable import finance

struct EvalCorpusReaderGateTests {

    // MARK: - 语料

    private static let repoRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()

    private static func corpus(_ name: String) throws -> [String: Any] {
        let url = repoRoot.appendingPathComponent("scripts/ailab/corpus/\(name)")
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: url))
        return try #require(object as? [String: Any])
    }

    private static func cases(_ doc: [String: Any]) -> [[String: Any]] {
        (doc["cases"] as? [[String: Any]]) ?? []
    }

    /// 期望里「这一格写了一个非空的值」。⚠️ JSON 的 null 解出来是 `NSNull`，空串与空名单都不算正向期望。
    private static func isPositive(_ value: Any?) -> Bool {
        switch value {
        case nil: return false
        case is NSNull: return false
        case let s as String: return !s.trimmingCharacters(in: .whitespaces).isEmpty
        case let list as [Any]: return !list.isEmpty
        case is Bool: return true
        case is NSNumber: return true
        default: return false
        }
    }

    /// 一格的运行时词表域（`.runtime` / `.runtimeSet`）；编译期词表与自由串返回 nil。
    private static func runtimeDomain(_ shape: DeltaFieldShape) -> DeltaRuntimeVocabulary? {
        switch shape {
        case .runtime(let v): return v
        case .runtimeSet(let v): return v
        case .free, .fixed: return nil
        }
    }

    // MARK: - 豁免表

    /// 一格「今天没有正向期望、而且有理由先不补」的参数。
    struct Exemption {
        let capability: String
        let field: String
        /// 为什么现在不补。
        let reason: String
        /// 什么时候必须补（翻案条件）。
        let reopenWhen: String
    }

    /// ⭐ 2026-10-19 读者门落地时量到 13 格空白，同批在 `delta-config.json` 补了 12 句 dev 句（id `gate-*`）+ `vocabulary.reviewPeriod`，
    /// 一格不剩 ⇒ 表是空的。⚠️ 以后要往这里加一条，先问一句「补一句 P4 dev 句是不是更便宜」—— 补句子的代价只是
    /// P4 多一次模型调用、golden 多一行；进豁免表的代价是那一格在评测台上永远量不到。
    static let exemptions: [Exemption] = []

    // MARK: - ① 候选全集

    @Test("① capability-route.json 的 allKeys 逐位等于 CapabilityKey.allCases 去掉 featureGuide")
    func allKeysMatchProduction() throws {
        let doc = try Self.corpus("capability-route.json")
        let allKeys = try #require(doc["allKeys"] as? [String])
        let production = CapabilityKey.allCases.filter { $0 != .featureGuide }.map(\.rawValue)
        #expect(allKeys.count == production.count, "allKeys \(allKeys.count) 条 vs 生产 \(production.count) 条")
        #expect(Set(allKeys).count == allKeys.count, "allKeys 有重复")
        let missing = production.filter { !allKeys.contains($0) }
        let extra = allKeys.filter { !production.contains($0) }
        if !missing.isEmpty || !extra.isEmpty {
            Issue.record("allKeys 与生产不同：缺 \(missing)，多 \(extra)")
        }
        for (i, pair) in zip(allKeys, production).enumerated() where pair.0 != pair.1 {
            Issue.record("allKeys 第 \(i) 位是 \(pair.0)，生产是 \(pair.1)（顺序 = 先验落空时交给模型的那份 prompt 的顺序）")
            break
        }
    }

    // MARK: - ② P4 delta 参数

    /// delta-config 里每条能力的每一格有几句正向期望。键 = "能力.格"。
    private static func deltaReaders() throws -> (readers: [String: Int], unknown: [String], vocabulary: Set<String>) {
        let doc = try corpus("delta-config.json")
        let vocabulary = Set(((doc["vocabulary"] as? [String: Any]) ?? [:]).compactMap { key, value -> String? in
            Self.isPositive(value) ? key : nil
        })
        var readers: [String: Int] = [:]
        var unknown: [String] = []
        for c in cases(doc) {
            let id = (c["id"] as? String) ?? "?"
            guard let capability = c["capability"] as? String,
                  CapabilityKey(rawValue: capability) != nil else {
                unknown.append("\(id)：能力名 \(c["capability"] ?? "nil") 不是 CapabilityKey")
                continue
            }
            let fields = Set(AssistantDeltaSchema.fieldPlans(for: capability).map(\.name))
            let expect = (c["expect"] as? [String: Any]) ?? [:]
            let lists = (c["expectLists"] as? [String: Any]) ?? [:]
            for (key, value) in expect.merging(lists, uniquingKeysWith: { a, _ in a }) {
                guard fields.contains(key) else {
                    unknown.append("\(id)：\(capability) 没有「\(key)」这一格")
                    continue
                }
                if isPositive(value) { readers["\(capability).\(key)", default: 0] += 1 }
            }
        }
        return (readers, unknown, vocabulary)
    }

    @Test("② 每条能力的每一格 fieldPlans 在 delta-config 里都有正向期望（或进豁免表），.runtime 格的词表域在")
    func everyDeltaFieldHasAReader() throws {
        let (readers, unknown, vocabulary) = try Self.deltaReaders()
        for line in unknown { Issue.record("delta-config 语料写错：\(line)") }
        let exempt = Set(Self.exemptions.map { "\($0.capability).\($0.field)" })
        var checked = 0
        for key in CapabilityKey.allCases {
            for plan in AssistantDeltaSchema.fieldPlans(for: key.rawValue) {
                checked += 1
                let cell = "\(key.rawValue).\(plan.name)"
                let covered = (readers[cell] ?? 0) > 0
                if !covered && !exempt.contains(cell) {
                    Issue.record("\(cell) 在 delta-config.json 里一句正向期望都没有（补一句 P4 dev 句，或进豁免表写理由）")
                }
                if covered, let domain = Self.runtimeDomain(plan.shape), !vocabulary.contains(domain.rawValue) {
                    Issue.record("\(cell) 是 .runtime(\(domain.rawValue))，但 delta-config 的 vocabulary 里没有这个域 ⇒ 那一格整个不进 schema，期望永远判不到")
                }
            }
        }
        #expect(checked > 0, "一格 fieldPlans 都没读到")
    }

    // MARK: - ③ P7 / P8 / P9

    private static func ledgerReaders(_ file: String, plans: [DeltaFieldPlan]) throws -> [String] {
        let doc = try corpus(file)
        let vocabulary = Set(((doc["vocabulary"] as? [String: Any]) ?? [:]).compactMap { key, value -> String? in
            Self.isPositive(value) ? key : nil
        })
        var problems: [String] = []
        for plan in plans {
            let n = cases(doc).filter { c in
                Self.isPositive(((c["expect"] as? [String: Any]) ?? [:])[plan.name])
            }.count
            if n == 0 { problems.append("\(file)：\(plan.name) 一句正向期望都没有") }
            if let domain = runtimeDomain(plan.shape), !vocabulary.contains(domain.rawValue) {
                problems.append("\(file)：\(plan.name) 是 .runtime(\(domain.rawValue))，vocabulary 里没有这个域")
            }
        }
        return problems
    }

    @Test("③ P7 / P8 / P9 的 fieldPlans 各自在自己的语料里有正向期望，.runtime 格的词表域在")
    func ledgerSchemasHaveReaders() throws {
        var problems: [String] = []
        problems += try Self.ledgerReaders("ledger-query.json", plans: LedgerQuerySchema.fieldPlans)
        problems += try Self.ledgerReaders("ledger-edit.json", plans: LedgerEditSchema.fieldPlans)
        problems += try Self.ledgerReaders("ledger-sentence.json", plans: LedgerSentenceSchema.fieldPlans)
        for p in problems { Issue.record("\(p)") }
        #expect(!LedgerQuerySchema.fieldPlans.isEmpty && !LedgerEditSchema.fieldPlans.isEmpty
                && !LedgerSentenceSchema.fieldPlans.isEmpty)
    }

    // MARK: - ④ 豁免表反向

    @Test("④ 豁免表里的格必须真实存在、且仍然没有读者（补了句子就删豁免）")
    func exemptionsStayNecessary() throws {
        let (readers, _, _) = try Self.deltaReaders()
        for e in Self.exemptions {
            let fields = AssistantDeltaSchema.fieldPlans(for: e.capability).map(\.name)
            #expect(CapabilityKey(rawValue: e.capability) != nil, "豁免表的能力名写错：\(e.capability)")
            #expect(fields.contains(e.field), "豁免表的格不存在：\(e.capability).\(e.field)")
            #expect((readers["\(e.capability).\(e.field)"] ?? 0) == 0,
                    "\(e.capability).\(e.field) 已经有正向期望了 ⇒ 把它从豁免表删掉")
            #expect(!e.reason.isEmpty && !e.reopenWhen.isEmpty, "豁免必须写理由与翻案条件：\(e.capability).\(e.field)")
        }
    }
}
