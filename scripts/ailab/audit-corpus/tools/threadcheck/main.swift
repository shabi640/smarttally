//
//  threadcheck/main.swift —— 多轮语料（P10 格式）的**代码侧**自检（2026-09-05 审计，家族 F8）
//
//  ⭐ 只调生产代码：AssistantThreadRules.follow（多轮裁定）、AssistantDraftPatch.applied（补丁落草稿）、
//    AssistantRouterRules.decideWithEvidence(tags: [], modelVerb: nil)（弃挂起后的路由，⚠️ 无模型票、无标签票）、
//    AssistantCapabilityMatcher.options（能力候选收窄）。⛔ 一次模型调用都没有。
//  ⚠️ 与 scripts/ailab/Sources/Probes.swift 的 P10 探针相比少了三件事（都要模型）：
//    弃挂起后的模型动词票、单格窄 schema 抽取（expectValue）、商户补丁的值。这三格这里只标 MODEL。
//  ⚠️ 下面四个小工具（pendingFrom / seedDraft / dayFrom / render）逐字照 Probes.swift 的 private 同名函数复刻 ——
//    它们是探针胶水不是判据；判据一行都没重写。
//
import Foundation

enum Args {
    static var file: String?
    static var out: String?
    /// 候选全集从哪份语料读（run.sh 默认传 `scripts/ailab/corpus/capability-route.json`）。
    static var keys: String?
    static func parse() {
        var it = CommandLine.arguments.dropFirst().makeIterator()
        while let a = it.next() {
            switch a {
            case "--file": file = it.next()
            case "--out": out = it.next()
            case "--keys": keys = it.next()
            default:
                FileHandle.standardError.write("✗ 未知参数 \(a)\n".data(using: .utf8)!)
                exit(2)
            }
        }
    }
}

/// P10 拿它当 `pickCapability` 的候选全集。⭐ 2026-10-19（B059 · U50）起**读能力路由语料的 allKeys**
/// （P6 / P10 / 本工具 / trace 四个读者同一份，生产顺序 51 条，逐位对拍在
/// `financeTests/EvalCorpusReaderGateTests.swift`）。改前这里是一份手抄的 24 条（与 `Probes.threadCapabilityKeys` 同款，
/// 两份都已删）。⛔ 读不到就 exit 2，⛔ 不回落到任何内置名单 —— 回落就是第三份副本。
/// ⚠️ 在 `Args.parse()` 之后调（见文末 main 段）。
func loadThreadCapabilityKeys() -> [String] {
    guard let path = Args.keys else {
        FileHandle.standardError.write("✗ 需要 --keys <capability-route.json>（run.sh 默认会传）\n".data(using: .utf8)!)
        exit(2)
    }
    do {
        return try CorpusLoader.load(CapabilityCorpus.self, from: URL(fileURLWithPath: path)).allKeys
    } catch {
        FileHandle.standardError.write("✗ 候选全集读取失败（\(path)）：\(error)\n".data(using: .utf8)!)
        exit(2)
    }
}

func pendingFrom(_ label: String, draft: LedgerSentenceDraft) -> AssistantPending? {
    if label == "none" { return nil }
    let parts = label.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
    switch parts.first {
    case "slot":
        guard parts.count == 2 else { return nil }
        let pair = parts[1].split(separator: ".", maxSplits: 1).map(String.init)
        guard pair.count == 2 else { return nil }
        return .slot(capability: pair[0], field: pair[1])
    case "card":
        guard parts.count >= 2 else { return nil }
        switch parts[1] {
        case "config":  return parts.count == 3 ? .card(.config(capability: parts[2])) : nil
        case "draft":   return .card(.logDraft(draft))
        case "receipt": return parts.count == 3 ? .card(.receipt(key: parts[2])) : nil
        case "opaque":  return .card(.opaque)
        default:        return nil
        }
    default:
        return nil
    }
}

func dayFrom(_ token: String?) -> LedgerSentenceDay {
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

func seedDraft(_ seed: ThreadDraftSeed?, home: String) -> LedgerSentenceDraft {
    guard let seed else { return LedgerSentenceDraft(currency: home) }
    let amount: Double? = seed.amount.flatMap { AmountFieldText.parse($0) }
    return LedgerSentenceDraft(merchant: seed.merchant,
                               amount: amount,
                               amountToken: seed.amount,
                               amountCandidateCount: amount == nil ? 0 : 1,
                               currency: seed.currency,
                               day: dayFrom(seed.day),
                               daySaid: seed.daySaid ?? false,
                               category: seed.category)
}

let nilMark = "·"

func sanitize(_ s: String, limit: Int) -> String {
    var out = ""
    var lastWasSpace = false
    for ch in s.unicodeScalars {
        let isSpace = CharacterSet.whitespacesAndNewlines.contains(ch) || CharacterSet.controlCharacters.contains(ch)
        if isSpace {
            if !lastWasSpace { out.unicodeScalars.append(" ") }
            lastWasSpace = true
        } else {
            out.unicodeScalars.append(ch)
            lastWasSpace = false
        }
    }
    let trimmed = out.trimmingCharacters(in: .whitespaces)
    if trimmed.count > limit { return String(trimmed.prefix(limit)) + "…" }
    return trimmed
}

func amountToken(_ value: Double?) -> String? {
    guard let value else { return nil }
    if value == value.rounded(), abs(value) < 1e15 { return String(Int(value)) }
    return String(value)
}

func render(_ draft: LedgerSentenceDraft) -> String {
    let shop: String = draft.merchant.map { sanitize($0, limit: 24) } ?? nilMark
    let amt: String = amountToken(draft.amount) ?? nilMark
    let day: String = draft.day.token + (draft.daySaid ? "" : "(default)")
    let cat: String = draft.category ?? nilMark
    let knd: String = draft.kind?.rawValue ?? nilMark
    let acc: String = draft.accountName.map { sanitize($0, limit: 16) } ?? nilMark
    let note: String = draft.note.map { sanitize($0, limit: 32) } ?? nilMark
    let flags: String = (draft.shared ? " SPLIT" : "") + (draft.taxRelevant ? " TAX" : "")
    return "shop=\(shop) amt=\(amt) cur=\(draft.currency) day=\(day) cat=\(cat) knd=\(knd) acc=\(acc) note=\(note)\(flags) n=\(draft.amountCandidateCount)"
}

func routeLabel(_ route: AssistantRoute) -> String {
    switch route {
    case .verb(let verb): return verb.rawValue
    case .unclear:        return "unclear"
    case .outOfScope:     return "outOfScope"
    }
}

// MARK: - main

Args.parse()
guard let file = Args.file else {
    FileHandle.standardError.write("✗ 需要 --file\n".data(using: .utf8)!)
    exit(2)
}
let threadCapabilityKeys = loadThreadCapabilityKeys()
// 只走 stderr：stdout 是改前改后要逐行对拍的那一份，⛔ 别往里加行。
FileHandle.standardError.write("· 候选全集 \(threadCapabilityKeys.count) 条（\(Args.keys ?? "?")）\n".data(using: .utf8)!)
let corpus: ThreadCorpus
do {
    corpus = try CorpusLoader.load(ThreadCorpus.self, from: URL(fileURLWithPath: file))
} catch {
    FileHandle.standardError.write("✗ 语料解码失败：\(error)\n".data(using: .utf8)!)
    exit(2)
}
let categories = corpus.vocabulary["category"] ?? []
let currencies = corpus.vocabulary["currency"] ?? []

var outHandle: FileHandle?
if let path = Args.out {
    FileManager.default.createFile(atPath: path, contents: nil)
    outHandle = FileHandle(forWritingAtPath: path)
}

struct Tally { var pass = 0; var fail = 0; var model = 0 }
var caseTally: [String: Tally] = [:]      // key: "lang/split" 与 "kind:x"
var turnPass = 0, turnFail = 0, turnModel = 0
var failLines: [String] = []
var modelLines: [String] = []
var casePassCount = 0
var caseFailCount = 0
var caseModelOnlyCount = 0

func bump(_ key: String, _ status: String) {
    var t = caseTally[key] ?? Tally()
    switch status {
    case "PASS": t.pass += 1
    case "FAIL": t.fail += 1
    default: t.model += 1
    }
    caseTally[key] = t
}

for c in corpus.cases {
    let lang = c.lang ?? (c.turns.first?.text.unicodeScalars.contains { $0.value > 0x2E80 } == true ? "zh" : "en")
    var draft = seedDraft(c.draft, home: currencies.first ?? "GBP")
    var pending = pendingFrom(c.start, draft: draft)
    var caseStatus = "PASS"   // PASS / FAIL / MODEL
    print("== \(c.id) [\(lang)/\(c.split ?? "dev")/\(c.kind)] start=\(c.start)")
    for (i, turn) in c.turns.enumerated() {
        var status = "PASS"
        var lines: [String] = []
        var record: [String: Any] = ["case": c.id, "lang": lang, "split": c.split ?? "dev", "kind": c.kind,
                                     "turn": i + 1, "text": turn.text, "pendingBefore": pending?.label ?? "none"]

        // ① 多轮裁定（纯代码）
        let follow: AssistantFollowUp = pending.map {
            AssistantThreadRules.follow(pending: $0, utterance: turn.text, categories: categories)
        } ?? .fresh
        record["follow"] = follow.canonical
        if let want = turn.expectFollow {
            record["expectFollow"] = want
            if follow.canonical != want {
                status = "FAIL"
                lines.append("follow want=\(want) got=\(follow.canonical)")
            }
        }

        // ② 弃挂起后的路由（⚠️ 无模型票 / 无标签票）
        if let wantRoute = turn.expectRoute {
            let decision = AssistantRouterRules.decideWithEvidence(utterance: turn.text, tags: [], modelVerb: nil)
            let got = routeLabel(decision.route)
            let ev = decision.evidence
            let gate = "D=\(ev.domainSignal ? "1" : "0") prior=\(ev.prior?.rawValue ?? "-")/\(ev.priorMarker ?? "-")"
            record["route"] = got
            record["expectRoute"] = wantRoute
            record["gate"] = gate
            if got == wantRoute {
                lines.append("route ok \(got) [\(gate)]")
            } else if got == "unclear" {
                if status != "FAIL" { status = "MODEL" }
                lines.append("route MODEL want=\(wantRoute) (域内、先验落空 → 交模型) [\(gate)]")
            } else {
                status = "FAIL"
                lines.append("route want=\(wantRoute) got=\(got) [\(gate)]")
            }
            if let wantCap = turn.expectCapability {
                let options = AssistantCapabilityMatcher.options(for: turn.text, allKeys: threadCapabilityKeys)
                record["capabilityOptions"] = options
                record["expectCapability"] = wantCap
                if options.count == 1 {
                    if options[0] == wantCap {
                        lines.append("capability ok \(wantCap) (零模型)")
                    } else {
                        status = "FAIL"
                        lines.append("capability want=\(wantCap) got=\(options[0]) (零模型、确定性)")
                    }
                } else if options.contains(wantCap) {
                    if status != "FAIL" { status = "MODEL" }
                    lines.append("capability MODEL want=\(wantCap) ∈ options(\(options.count)): \(options.prefix(4).joined(separator: ","))\(options.count > 4 ? ",…" : "")")
                } else {
                    status = "FAIL"
                    lines.append("capability want=\(wantCap) ∉ options(\(options.count)): \(options.prefix(4).joined(separator: ","))\(options.count > 4 ? ",…" : "")")
                }
            }
        }

        // ③ 单格窄 schema 那一跳（要模型）—— 只有代码读出来的值能在这里比
        if let wantValue = turn.expectValue {
            record["expectValue"] = wantValue
            switch follow {
            case .slotValue(_, let v), .cardValue(_, _, let v):
                if v != wantValue {
                    status = "FAIL"
                    lines.append("value want=\(wantValue) got=\(v)")
                } else {
                    lines.append("value ok \(v) (代码读出)")
                }
            case .slotNarrow, .cardNarrow:
                if status != "FAIL" { status = "MODEL" }
                lines.append("value MODEL want=\(wantValue)（单格窄 schema）")
            case .draftPatch(let p) where p.merchantNeedsModel:
                if status != "FAIL" { status = "MODEL" }
                lines.append("value MODEL want=\(wantValue)（商户窄 schema）")
            default:
                status = "FAIL"
                lines.append("value want=\(wantValue) 但裁定不是取值形态（\(follow.label)）")
            }
        }

        // ④ 补丁落到草稿上（纯代码）；商户格用 expectValue 顶替模型
        if case .draftPatch(let patch) = follow {
            draft = patch.applied(to: draft)
            if patch.merchantNeedsModel, let m = turn.expectValue { draft.merchant = m }
        }
        if let wantDraft = turn.expectDraft {
            let got = render(draft)
            record["draft"] = got
            record["expectDraft"] = wantDraft
            if got != wantDraft {
                status = "FAIL"
                lines.append("draft want=\(wantDraft)")
                lines.append("      got =\(got)")
            }
        }

        // ⑤ 推进挂起（由语料声明）
        pending = pendingFrom(turn.pendingAfter, draft: draft)
        record["status"] = status
        let mark = status == "PASS" ? " ok " : (status == "FAIL" ? " ✗  " : " ?  ")
        print("\(mark)t\(i + 1) 「\(turn.text)」 → \(follow.canonical)  ⇒ \(turn.pendingAfter)")
        for l in lines { print("      \(l)") }
        switch status {
        case "PASS": turnPass += 1
        case "FAIL": turnFail += 1; failLines.append("\(c.id) t\(i + 1) 「\(turn.text)」: " + lines.filter { $0.contains("want=") }.joined(separator: " | "))
        default: turnModel += 1; modelLines.append("\(c.id) t\(i + 1) 「\(turn.text)」: " + lines.filter { $0.contains("MODEL") }.joined(separator: " | "))
        }
        if status == "FAIL" { caseStatus = "FAIL" } else if status == "MODEL", caseStatus == "PASS" { caseStatus = "MODEL" }
        if let outHandle, let data = try? JSONSerialization.data(withJSONObject: record, options: [.sortedKeys, .withoutEscapingSlashes]) {
            outHandle.write(data); outHandle.write("\n".data(using: .utf8)!)
        }
    }
    switch caseStatus {
    case "PASS": casePassCount += 1
    case "FAIL": caseFailCount += 1
    default: caseModelOnlyCount += 1
    }
    bump("\(lang)/\(c.split ?? "dev")", caseStatus)
    bump("kind:\(c.kind)", caseStatus)
    print("[\(caseStatus)] \(c.id)\n")
}
outHandle?.closeFile()

print("================ 汇总（代码侧；MODEL = 只有带模型才判得出，不算失败）================")
print("对话级: PASS \(casePassCount) / FAIL \(caseFailCount) / MODEL-only \(caseModelOnlyCount) / 总 \(corpus.cases.count)")
print("句级  : PASS \(turnPass) / FAIL \(turnFail) / MODEL-only \(turnModel) / 总 \(turnPass + turnFail + turnModel)")
for key in caseTally.keys.sorted() {
    let t = caseTally[key]!
    print("  \(key): pass \(t.pass) / fail \(t.fail) / model \(t.model)")
}
print("---- 代码侧失败（\(failLines.count)）----")
for l in failLines { print("  ✗ \(l)") }
print("---- 要模型才判得出的格（\(modelLines.count)）----")
for l in modelLines { print("  ? \(l)") }
