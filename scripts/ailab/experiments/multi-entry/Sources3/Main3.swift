//
//  Main3.swift —— round3「提示工程对照」的 CLI
//
//  ⛔ 只读仓库：这个 target 只**源级编译**生产文件，一个字都不改它们。
//  ⛔ 判分器：`judge` / `Tally` / `armReport` 全部来自 `Judge.swift`
//     （= round2 `Sources/Main.swift` 第 10–292 行的机检切片，一个字没改）。
//

import Foundation
import FoundationModels

/// R3 的附注 —— ⚠️ 上面那两张口径表一个字没动，这里只写这一轮**新增了什么**。
let preregisteredR3 = """
================================================================================
 R3 · 提示工程对照（⚠️ 判据冻结：R1 的口径表 + R2 的附注 + 欠切闸，一个字没改）
================================================================================
 问题：换提示词 / 苹果官方的调教手段，能不能把「一句多笔」从 round2 的 NO-GO 推过线？
 · 语料 184 句**一字不改**（SHA256 与 round2 的冻结文件当场比对，报告头打印）。
 · 判分器 `judge` **一字不改**（`Judge.swift` = round2 Main.swift 第 10–292 行的行号切片）。
 · 四条预注册门槛**一字不改**：配对 ≥95% / 凭空金额 =0 / 单笔误切 =0 / 歧义漏拒 ≤1。
 · ⭐ 基线已变：R-V 修掉了两条生产缺陷（PROJECT.md §7-60「26 人民币」被量词闸吞掉、
   §7-61「Franco Manca」判成 CHF）⇒ round2 因它们挂掉的句子现在可能过了。
   所以 **B′-v2 = round2 的 B′ 原样跑在修复后的树上**，round3 一切对照都对它，
   ⛔ 不对 round2 那张纸上的 79.1%。

 七条臂（每臂全量 184 句）
  · B′-v2   新基线：`Arms.armB`（round2 的冻结代码）+ 欠切闸，原样。
  · F1      = B′ 的切分 prompt **+ 5 个新造 few-shot**（⛔ 一句都不取自语料，机检）。
             配比：数字商品名单笔反例 ×2 · 含连接词店名正例 ×1 · 标准两笔 ×1 · 金额前置 ×1。
  · F2      = B′ 的规则原文**整段搬进 `LanguageModelSession(instructions:)`**（苹果官方
             的系统指令位），user prompt 只剩句子本身。⛔ 一个词都没改，只换了位置。
  · F1+F2   = 规则 + 那 5 个新示例一起进 instructions 位（2×2 的第四格）。
  · F3      = **schema 形状变体**：模型不回商户词、只回「每段第一个词」（一个切点），
             商户改由每段各跑一次生产单笔链拿 —— 考察「商户词复述粘数字/丢重音」
             这一族失败是不是被 schema 形状消掉。⚠️ 它的天花板就是臂 O。
  · F4      = **全模型证据臂（⛔ 不是候选方案）**：一次调用直接吐 N 组 {merchant, amount}。
             唯一的目的是量「金额交给模型」的价钱：凭空造数率与配对率。
             ⚠️ 商户/币种/档位照旧走生产 `resolve`，⛔ 否则量到的就不是「金额那一格」。
  · O       尺子（理想切分），做归因用；round2 同一条，代码没动。
  · F4b     ⭐ **对照的对照**（主跑之后追加，`--arms F4b` 单跑）：F4 的 prompt 去掉那三行
             `For "…"` 示例，别的一个字不改 —— 因为 F4 的凭空造数**一大半是示例回流**
             （模型把 prompt 里的 4.50/12/20/32/45 当成用户说的钱），而「那是你自己
             prompt 招来的」是这条证据唯一站得住的反驳。F4b 就是为了堵死它。

 ⭐ F4 的金额三分桶（报告层新增的一列，⛔ 不动 `judge`）
   对得上原句金额 = 模型给的数按**值**对得上代码扫出的某个金额 token；
   在原句里但不是金额 = 数字串确实在原话里、但代码不认它是钱（型号/日期/数量）；
   ⛔凭空 = 原句里根本没有这个数。
================================================================================
"""

// MARK: - 小工具（R3 新增，⛔ 不碰 Judge.swift）

func truncate(_ s: String, _ n: Int) -> String {
    s.count <= n ? s : String(s.prefix(n)) + "…"
}

/// ⭐ 欠切闸 —— round2 `Main.swift` 第 635–642 行的逐字搬运（判据冻结的一部分）。
func applyUnderSplitGate(_ b: ArmOutcome, text: String) -> ArmOutcome {
    var bPrime = b
    let (_, _, remForGate) = LedgerSentenceRules.dayPrior(text)
    let codeAmountCount = LedgerSentenceRules.amountTokens(in: remForGate).count
    if b.refusal == nil, let mc = b.modelSegmentCount, mc < codeAmountCount {
        bPrime.entries = []
        bPrime.refusal = LedgerSentenceRefusal.multipleAmounts.rawValue
        bPrime.trace = "UNDERSPLIT-GATE(model=\(mc) < amounts=\(codeAmountCount)) → 拒绝"
    }
    return bPrime
}

enum F4Bucket: String {
    case ok = "对得上"
    case literal = "在原句非金额"
    case fabricated = "⛔凭空"
    case unparseable = "读不出数"
}

/// ⭐ F4 的 prompt 自己那三行示例里出现的**数字**（4.50 / 12 / 20 / 32 / 45）。
/// 从 prompt 文本里当场扫出来，⛔ 不手抄 —— 改了 prompt 这张表自己跟着变。
let f4ExampleNumbers: Set<Double> = {
    let prompt = Arms3.fullPrompt(utterance: "")
    guard let regex = try? NSRegularExpression(pattern: #"\d[\d.,]*\d|\d"#) else { return [] }
    var out = Set<Double>()
    for line in prompt.split(separator: "\n", omittingEmptySubsequences: false) where line.hasPrefix("For \"") {
        let s = String(line), ns = s as NSString
        for m in regex.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            if let v = AmountFieldText.parse(ns.substring(with: m.range)) { out.insert(v) }
        }
    }
    return out
}()

func f4Classify(text: String, items: [Arms3.FullItem]) -> [F4Bucket] {
    let (_, _, rem) = LedgerSentenceRules.dayPrior(text)
    var pool = LedgerSentenceRules.amountTokens(in: rem).compactMap { AmountFieldText.parse($0) }
    var out: [F4Bucket] = []
    for it in items {
        guard let v = AmountFieldText.parse(it.amount) else { out.append(.unparseable); continue }
        if let i = pool.firstIndex(where: { abs($0 - v) < 1e-9 }) {
            pool.remove(at: i); out.append(.ok); continue
        }
        let digits = it.amount.filter { $0.isNumber || $0 == "." || $0 == "," }
        out.append(!digits.isEmpty && text.contains(digits) ? .literal : .fabricated)
    }
    return out
}

// MARK: - 每条臂每一句留一条记录

struct R3Cell {
    let armName: String
    let outcome: ArmOutcome
    let hit: Bool
    let pairHit: Int, pairTotal: Int
    let misSplit: Int
    let falseRefuse: Int
    let refuseExact: Int, refuseAtAll: Int
    let refusal: String?
    let detail: String
    let failReasons: [String]
    let gateFired: Bool
    let modelSegmentCount: Int?
    var pairMiss: Int { pairTotal - pairHit }
}

struct R3Case {
    let c: MultiCase
    let amountTokenCount: Int
    var cells: [String: R3Cell] = [:]
    /// ⚠️ 按臂分开存 —— F4 与 F4b 可以在同一趟里跑，⛔ 不许互相覆盖。
    var f4Buckets: [String: [F4Bucket]] = [:]
    var f4Items: [String: [Arms3.FullItem]] = [:]
}

// MARK: - 入口

@main
struct MultiEntryProbeR3 {

    /// ⚠️ 顺序固定 —— 报告里所有的表都按它排。
    /// ⭐ `F4b` **不在默认集里**：它是 round3 主跑之后追加的「对照的对照」，
    ///    只用 `--arms F4b` 单跑，⛔ 免得动了主跑那七条臂的可复现性。
    static let armOrder = ["B′-v2", "F1", "F2", "F1+F2", "F3", "F4", "F4b", "O"]
    static let defaultArms = ["B′-v2", "F1", "F2", "F1+F2", "F3", "F4", "O"]

    static func main() async {
        var root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        var outName = "round3-run.txt"
        var only: Set<String> = []
        /// ⚠️ 只为**冒烟**（跑通七条臂的形状）用；正式跑一律全量，⛔ 报告里会打印它。
        var limit = Int.max
        var it = CommandLine.arguments.dropFirst().makeIterator()
        while let arg = it.next() {
            switch arg {
            case "--root": if let p = it.next() { root = URL(fileURLWithPath: p) }
            case "--out": if let v = it.next() { outName = v }
            case "--limit": if let v = it.next(), let n = Int(v) { limit = n }
            case "--arms": if let v = it.next() {
                only = Set(v.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) })
            }
            default: break
            }
        }
        let arms = only.isEmpty ? defaultArms : armOrder.filter { only.contains($0) }

        var lines: [String] = []
        func emit(_ s: String) { print(s); lines.append(s) }

        emit(preregistered)
        emit(preregisteredR2)
        emit(preregisteredR3)
        emit("# 本轮跑的臂       : \(arms.joined(separator: " "))")
        emit("# macOS            : \(shell("/usr/bin/sw_vers", ["-productVersion"])) (\(shell("/usr/bin/sw_vers", ["-buildVersion"]))), \(shell("/usr/bin/uname", ["-m"]))")
        emit("# swift            : \(shell("/usr/bin/xcrun", ["swiftc", "--version"]).split(separator: "\n").first.map(String.init) ?? "?")")
        emit("# model .default   : \(describe(SystemLanguageModel.default.availability))")
        emit("# options          : temperature=\(Int(AssistantModelOptions.temperature)), maximumResponseTokens=\(AssistantModelOptions.maxResponseTokens)")

        do {
            let session = LanguageModelSession()
            let reply = try await session.respond(to: "Reply with exactly: ok",
                                                  options: GenerationOptions(temperature: 0, maximumResponseTokens: 8))
            emit("# respond() smoke  : OK (\(reply.content.trimmingCharacters(in: .whitespacesAndNewlines)))")
        } catch {
            emit("# respond() smoke  : FAILED (\(error))")
            emit("✗ 端侧模型跑不起来 —— 探针刻意不「跳过所以全绿」。")
            exit(3)
        }

        // 语料（⛔ 一字不改；SHA256 在 run3.sh 里当场与 round2 的冻结文件比对）
        let corpus: MultiCorpus
        do {
            let data = try Data(contentsOf: root.appendingPathComponent("corpus.json"))
            corpus = try JSONDecoder().decode(MultiCorpus.self, from: data)
        } catch { print("✗ 语料读取失败：\(error)"); exit(2) }
        let categories = corpus.vocabulary["category"] ?? []
        let currencies = corpus.vocabulary["currency"] ?? []
        let home = currencies.first ?? "GBP"
        emit("# 语料             : \(corpus.cases.count) 句（heldout \(corpus.cases.filter(\.isHeldOut).count)）· 主币种 \(home)")

        // schema
        var vocab: [DeltaRuntimeVocabulary: [String]] = [:]
        for src in DeltaRuntimeVocabulary.allCases {
            if let w = corpus.vocabulary[src.rawValue] { vocab[src] = w }
        }
        let singleSchema: GenerationSchema?
        do { singleSchema = try LedgerSentenceSchema.schema(vocabulary: vocab) } catch {
            print("✗ 单笔 schema 构造失败：\(error)"); exit(2)
        }
        let segSchema: GenerationSchema
        let cutSchema: GenerationSchema
        let fullSchema: GenerationSchema
        do {
            segSchema = try Arms.segmentsSchema()
            cutSchema = try Arms3.cutsSchema()
            fullSchema = try Arms3.fullSchema()
        } catch { print("✗ schema 构造失败：\(error)"); exit(2) }

        // ⭐ 三条 prompt 逐字打印 —— 「换了什么」必须能被下一个人一眼核对。
        emit("")
        emit("================ 本轮四条措辞（逐字打印，⛔ 报告即证据）================")
        emit("---- B′-v2 / F1 的 user prompt 基座（`Arms.segmentsPrompt`，round2 冻结代码）----")
        emit(Arms.segmentsPrompt(utterance: "<SENTENCE>"))
        emit("---- F1 加进去的 5 个新造 few-shot ----")
        emit(Arms3.fewShot)
        emit("---- F2 / F1+F2 的 instructions（= 上面那段规则原文，user prompt 只剩句子）----")
        emit(Arms3.rulesOnly)
        emit("---- F3 的 user prompt（schema 形状变体）----")
        emit(Arms3.cutsPrompt(utterance: "<SENTENCE>"))
        emit("---- F4 的 user prompt（全模型证据臂）----")
        emit(Arms3.fullPrompt(utterance: "<SENTENCE>"))
        emit("---- F4b 的 user prompt（= F4 去掉那三行 For \"…\" 示例，别的一个字不改）----")
        emit(Arms3.fullPromptNoShots(utterance: "<SENTENCE>"))
        emit("")

        var devT: [String: Tally] = [:], heldT: [String: Tally] = [:]
        var records: [R3Case] = []

        if limit != Int.max { emit("⚠️⚠️ 冒烟跑：只取前 \(limit) 句 —— ⛔ 这份报告的任何数字都不作数") }
        emit("================ 逐句 ================")
        for c in corpus.cases.prefix(limit) {
            let (_, _, remForGate) = LedgerSentenceRules.dayPrior(c.text)
            var rec = R3Case(c: c, amountTokenCount: LedgerSentenceRules.amountTokens(in: remForGate).count)

            for arm in arms {
                var outcome = ArmOutcome()
                switch arm {
                case "B′-v2":
                    let b = await Arms.armB(text: c.text, categories: categories,
                                            currencies: currencies, home: home, schema: segSchema)
                    outcome = applyUnderSplitGate(b, text: c.text)
                case "F1":
                    let b = await Arms3.armBShaped(text: c.text, categories: categories,
                                                   currencies: currencies, home: home) { rem in
                        switch await Arms3.generate(prompt: Arms3.f1Prompt(utterance: rem),
                                                    instructions: nil, schema: segSchema) {
                        case .success(let ct): return (Arms.decodeMerchants(ct), nil)
                        case .failure(let e):  return ([], Arms.errorTag(e))
                        }
                    }
                    outcome = applyUnderSplitGate(b, text: c.text)
                case "F2":
                    let b = await Arms3.armBShaped(text: c.text, categories: categories,
                                                   currencies: currencies, home: home) { rem in
                        switch await Arms3.generate(prompt: rem,
                                                    instructions: Arms3.rulesOnly, schema: segSchema) {
                        case .success(let ct): return (Arms.decodeMerchants(ct), nil)
                        case .failure(let e):  return ([], Arms.errorTag(e))
                        }
                    }
                    outcome = applyUnderSplitGate(b, text: c.text)
                case "F1+F2":
                    let b = await Arms3.armBShaped(text: c.text, categories: categories,
                                                   currencies: currencies, home: home) { rem in
                        switch await Arms3.generate(prompt: rem,
                                                    instructions: Arms3.rulesPlusFewShot, schema: segSchema) {
                        case .success(let ct): return (Arms.decodeMerchants(ct), nil)
                        case .failure(let e):  return ([], Arms.errorTag(e))
                        }
                    }
                    outcome = applyUnderSplitGate(b, text: c.text)
                case "F3":
                    let f = await Arms3.armF3(text: c.text, categories: categories,
                                              currencies: currencies, home: home,
                                              cutsSchema: cutSchema, singleSchema: singleSchema)
                    outcome = applyUnderSplitGate(f, text: c.text)
                case "F4", "F4b":
                    let (f, items) = await Arms3.armF4(text: c.text, categories: categories,
                                                       currencies: currencies, home: home,
                                                       schema: fullSchema,
                                                       promptMaker: arm == "F4b"
                                                           ? { Arms3.fullPromptNoShots(utterance: $0) }
                                                           : { Arms3.fullPrompt(utterance: $0) })
                    // ⛔ F4 不挂欠切闸：它自带金额，那道闸（模型段数 < 代码金额数）对它没有意义。
                    outcome = f
                    rec.f4Items[arm] = items
                    rec.f4Buckets[arm] = f4Classify(text: c.text, items: items)
                case "O":
                    let segs = c.expectedEntries.compactMap(\.seg)
                    outcome = segs.isEmpty
                        ? await Arms.armA(text: c.text, categories: categories,
                                          currencies: currencies, home: home, schema: singleSchema)
                        : await Arms.armOracle(text: c.text, segments: segs, categories: categories,
                                               currencies: currencies, home: home, schema: singleSchema)
                default: break
                }

                let s = judge(c, outcome)
                if c.isHeldOut { heldT[arm, default: Tally()].merge(s.tally) }
                else { devT[arm, default: Tally()].merge(s.tally) }

                rec.cells[arm] = R3Cell(armName: arm, outcome: outcome, hit: s.hit,
                                        pairHit: s.tally.pairHit, pairTotal: s.tally.pairTotal,
                                        misSplit: s.tally.misSplit,
                                        falseRefuse: s.tally.falseRefuse,
                                        refuseExact: s.tally.refuseExact,
                                        refuseAtAll: s.tally.refuseAtAll,
                                        refusal: outcome.refusal,
                                        detail: s.detail, failReasons: s.failReasons,
                                        gateFired: outcome.trace.hasPrefix("UNDERSPLIT"),
                                        modelSegmentCount: outcome.modelSegmentCount)
            }

            records.append(rec)

            emit("\(pad(c.id, 20)) \(pad(c.lang, 3)) \(pad(c.kind, 10)) \(pad(c.split ?? "dev", 8)) \(pad(c.familyName, 18)) «\(c.text)»")
            emit("    want : \(c.expect.refusal.map { "REFUSED " + $0 } ?? renderExpected(c.expectedEntries))")
            for arm in arms {
                guard let cell = rec.cells[arm] else { continue }
                emit("    \(pad(arm, 6))\(cell.hit ? "✓" : "✗") \(cell.detail)")
                emit("        \(truncate(cell.outcome.trace, 220))"
                     + (cell.outcome.diagnostics.isEmpty ? "" : "  ⚠️" + cell.outcome.diagnostics.joined(separator: ";"))
                     + (cell.outcome.error.map { "  ERROR " + $0 } ?? ""))
                if !cell.hit { emit("        why: \(truncate(cell.failReasons.joined(separator: " | "), 200))") }
            }
        }

        // ================= 每条臂的汇总 + 门槛裁定
        emit("")
        for arm in arms {
            for l in armReport("臂 \(arm)", dev: devT[arm] ?? Tally(), held: heldT[arm] ?? Tally()) { emit(l) }
            emit("")
        }

        emit("---- ⭐⭐ 预注册门槛裁定（四条一字未改）----")
        func verdictLine(_ name: String, _ t: Tally) -> (String, Bool, Double) {
            let pairPct = t.pairTotal == 0 ? 0 : Double(t.pairHit) * 100 / Double(t.pairTotal)
            let missedRefuse = t.refuseTotal - t.refuseExact
            let g1 = pairPct >= 95.0, g2 = t.invented == 0, g3 = t.misSplit == 0, g4 = missedRefuse <= 1
            let go = g1 && g2 && g3 && g4
            return ("\(pad(name, 8))：① 配对 \(pad(String(format: "%.1f", pairPct) + "%", 7)) ≥95% → \(g1 ? "PASS" : "FAIL")"
                    + "  ② 凭空金额 \(pad(String(t.invented), 3))=0 → \(g2 ? "PASS" : "FAIL")"
                    + "  ③ 单笔误切 \(pad(String(t.misSplit), 3))=0 → \(g3 ? "PASS" : "FAIL")"
                    + "  ④ 该拒未拒 \(pad(String(missedRefuse), 3))≤1 → \(g4 ? "PASS" : "FAIL")"
                    + "   ⇒ \(go ? "GO" : "NO-GO")", go, pairPct)
        }
        var allT: [String: Tally] = [:]
        for arm in arms {
            var a = devT[arm] ?? Tally(); a.merge(heldT[arm] ?? Tally()); allT[arm] = a
            emit(verdictLine(arm, a).0)
        }

        emit("")
        emit("---- ⭐⭐ 跨臂总表（合并 dev + held-out）----")
        emit("\(pad("臂", 8)) \(pad("句级全对", 16)) \(pad("⭐配对（每笔）", 20)) \(pad("段数正确", 16)) "
             + "\(pad("单笔误切", 10)) \(pad("凭空金额", 10)) \(pad("该拒·逐字", 14)) \(pad("域内误拒", 12)) \(pad("模型调用", 9)) 离 95% 还差")
        let base = allT["B′-v2"]
        for arm in arms {
            let t = allT[arm] ?? Tally()
            let pct = t.pairTotal == 0 ? 0 : Double(t.pairHit) * 100 / Double(t.pairTotal)
            let need = max(0, Int((0.95 * Double(t.pairTotal)).rounded(.up)) - t.pairHit)
            emit("\(pad(arm, 8)) \(pad(score(t.caseHit, t.caseTotal), 16)) \(pad(score(t.pairHit, t.pairTotal), 20)) "
                 + "\(pad(score(t.segCountHit, t.segCountTotal), 16)) "
                 + "\(pad(score(t.misSplit, t.singleTotal), 10)) \(pad(String(t.invented), 10)) "
                 + "\(pad(score(t.refuseExact, t.refuseTotal), 14)) \(pad(score(t.falseRefuse, t.actTotal), 12)) "
                 + "\(pad(String(t.modelCalls), 9)) \(need) 笔（\(String(format: "%.1f", max(0, 95 - pct)))pt）")
        }
        if let b = base {
            let bPct = b.pairTotal == 0 ? 0 : Double(b.pairHit) * 100 / Double(b.pairTotal)
            emit("⭐ 相对新基线 B′-v2（配对 \(String(format: "%.1f", bPct))%）的增量：")
            for arm in arms where arm != "B′-v2" {
                let t = allT[arm] ?? Tally()
                let pct = t.pairTotal == 0 ? 0 : Double(t.pairHit) * 100 / Double(t.pairTotal)
                let d = pct - bPct
                emit("    \(pad(arm, 8)) \(d >= 0 ? "+" : "")\(String(format: "%.1f", d))pt"
                     + "   句级 \(t.caseHit - b.caseHit >= 0 ? "+" : "")\(t.caseHit - b.caseHit) 句"
                     + "   单笔误切 \(t.misSplit - b.misSplit >= 0 ? "+" : "")\(t.misSplit - b.misSplit)"
                     + "   漏拒 \((t.refuseTotal - t.refuseExact) - (b.refuseTotal - b.refuseExact) >= 0 ? "+" : "")\((t.refuseTotal - t.refuseExact) - (b.refuseTotal - b.refuseExact))")
            }
        }

        // ================= 数字陷阱族单表
        emit("")
        emit("---- ⭐⭐ 数字陷阱族（名字/型号里带数字）单表 · 每臂一列 ----")
        emit("\(pad("id", 22)) \(pad("split", 8)) \(pad("金额tok", 7)) \(pad("期望笔", 6)) "
             + arms.map { pad($0 + "(配对/闸)", 15) }.joined(separator: " ") + " 句子")
        var trapPair: [String: (Int, Int)] = [:], trapGate: [String: Int] = [:], trapMis: [String: Int] = [:]
        for r in records where r.c.isDigitTrap {
            var cols: [String] = []
            for arm in arms {
                guard let cell = r.cells[arm] else { cols.append(pad("—", 15)); continue }
                cols.append(pad("\(cell.pairHit)/\(cell.pairTotal)\(cell.gateFired ? " 闸" : "")", 15))
                trapPair[arm, default: (0, 0)].0 += cell.pairHit
                trapPair[arm, default: (0, 0)].1 += cell.pairTotal
                if cell.gateFired { trapGate[arm, default: 0] += 1 }
                trapMis[arm, default: 0] += cell.misSplit
            }
            emit("\(pad(r.c.id, 22)) \(pad(r.c.split ?? "dev", 8)) \(pad(String(r.amountTokenCount), 7)) "
                 + "\(pad(String(r.c.expectedEntries.count), 6)) " + cols.joined(separator: " ") + " «\(r.c.text)»")
        }
        emit("小计（数字陷阱 \(records.filter { $0.c.isDigitTrap }.count) 句）：")
        for arm in arms {
            let p = trapPair[arm] ?? (0, 0)
            emit("    \(pad(arm, 8)) 配对 \(pad(score(p.0, p.1), 20)) 欠切闸开 \(pad(String(trapGate[arm] ?? 0), 4)) 次 · 单笔误切 \(trapMis[arm] ?? 0)")
        }

        // ================= 归因（每臂对着臂 O 算）
        emit("")
        emit("---- ⭐⭐ 归因：每条臂丢掉的每一笔，账记在谁头上 ----")
        emit("判法（与 round2 逐字同一条）：这一句该臂丢 x 笔、臂 O（理想切分）丢 y 笔 ⇒ min(x,y) 笔算")
        emit("      **现有单笔链**本来就丢的；剩下的 x-min 笔，若欠切闸开了算**欠切闸**，否则算**切分本身**。")
        let familyOrder = ["batch1-two", "batch1-conj", "batch1-noconj", "batch1-three", "batch1-mixcur",
                           "batch1-trap", "batch1-missing", "batch1-ambiguous", "batch1-refuse", "batch1-single",
                           "digit-single", "digit-two", "standard", "merchant-trap",
                           "ambiguous-reject", "single-regression"]
        for arm in arms where arm != "O" {
            struct Attr { var chain = 0, gate = 0, split = 0, total = 0 }
            var byFam: [String: Attr] = [:]
            var all = Attr()
            for r in records {
                guard let cell = r.cells[arm], let o = r.cells["O"] else { continue }
                let miss = cell.pairMiss
                guard miss > 0 else { continue }
                let chain = min(miss, o.pairMiss)
                let extra = miss - chain
                var a = byFam[r.c.familyName] ?? Attr()
                a.chain += chain; a.total += miss
                if cell.gateFired { a.gate += extra } else { a.split += extra }
                byFam[r.c.familyName] = a
                all.chain += chain; all.total += miss
                if cell.gateFired { all.gate += extra } else { all.split += extra }
            }
            emit("· 臂 \(arm)")
            emit("  \(pad("族", 22)) \(pad("丢的笔数", 10)) \(pad("现有单笔链", 12)) \(pad("欠切闸", 10)) 切分本身")
            for k in familyOrder {
                guard let a = byFam[k], a.total > 0 else { continue }
                emit("  \(pad(k, 22)) \(pad(String(a.total), 10)) \(pad(String(a.chain), 12)) \(pad(String(a.gate), 10)) \(a.split)")
            }
            emit("  \(pad("合计", 22)) \(pad(String(all.total), 10)) \(pad(String(all.chain), 12)) \(pad(String(all.gate), 10)) \(all.split)")
        }

        // ================= F4 的凭空造数（醒目单列）
        for f4arm in ["F4", "F4b"] where arms.contains(f4arm) {
            emit("")
            emit("================================================================================")
            emit(" ⭐⭐⭐ \(f4arm) 全模型证据臂 —— 「金额交给模型」的价钱"
                 + (f4arm == "F4b" ? "（prompt 里**没有**任何示例）" : "（prompt 带 3 个示例，与 B′ 同形）"))
            emit("================================================================================")
            var buckets: [F4Bucket: Int] = [:]
            var badCases = 0
            var bleed = 0
            var lines4: [String] = []
            for r in records {
                guard r.cells[f4arm] != nil else { continue }
                let bs = r.f4Buckets[f4arm] ?? []
                let its = r.f4Items[f4arm] ?? []
                for b in bs { buckets[b, default: 0] += 1 }
                // ⭐ 示例回流：凭空造的那个数**恰好是 prompt 自己示例里的数**
                for (i, b) in bs.enumerated() where b == .fabricated {
                    if i < its.count, let v = AmountFieldText.parse(its[i].amount),
                       f4ExampleNumbers.contains(where: { abs($0 - v) < 1e-9 }) { bleed += 1 }
                }
                if bs.contains(where: { $0 != .ok }) {
                    badCases += 1
                    lines4.append("    \(pad(r.c.id, 22)) \(pad(r.c.split ?? "dev", 8)) "
                                  + "模型给的金额 \(pad((r.f4Items[f4arm] ?? []).map { "«\($0.merchant ?? "·")|\($0.amount)»" }.joined(separator: " "), 46)) "
                                  + "\(bs.map(\.rawValue).joined(separator: ",")) «\(r.c.text)»")
                }
            }
            let totalAmts = buckets.values.reduce(0, +)
            let fab = buckets[.fabricated] ?? 0
            let lit = buckets[.literal] ?? 0
            let unp = buckets[.unparseable] ?? 0
            emit("模型一共写出 \(totalAmts) 个金额：")
            emit("    对得上原句金额      \(buckets[.ok] ?? 0)")
            emit("    在原句里但不是金额  \(lit)   （型号/数量/日期里的数字被当成钱）")
            emit("    读不出数            \(unp)")
            emit("    ⛔⛔ 凭空（原句根本没有这个数） \(fab)   = \(String(format: "%.2f", totalAmts == 0 ? 0 : Double(fab) * 100 / Double(totalAmts)))%")
            emit("        其中 ⭐**示例回流**（那个数正是 prompt 自己示例里的 \(f4ExampleNumbers.sorted().map { amountString($0) }.joined(separator: "/"))）：\(bleed) / \(fab)")
            emit("    ⭐ 「不是原句那个金额」合计 \(fab + lit + unp) / \(totalAmts) = "
                 + "\(String(format: "%.2f", totalAmts == 0 ? 0 : Double(fab + lit + unp) * 100 / Double(totalAmts)))%"
                 + "   涉及 \(badCases) 句")
            let t4 = allT[f4arm] ?? Tally()
            emit("    ⭐ 判分器口径的「凭空造金额」（token 逐字不在代码扫出的那一份里）：\(t4.invented)")
            emit("    ⭐ \(f4arm) 配对正确（每笔）：\(score(t4.pairHit, t4.pairTotal))")
            emit("---- 逐条（只印「不是原句那个金额」的句子）----")
            for l in lines4 { emit(l) }
        }

        // ================= 该拒族逐条（每臂一列）
        emit("")
        emit("---- ⭐ 歧义/拒绝族逐条 · 每臂一列（✓ 理由逐字 / ≈ 拒了理由不同 / ✗ 漏拒）----")
        emit("\(pad("id", 22)) \(pad("want", 18)) " + arms.map { pad($0, 8) }.joined(separator: " ") + " 句子")
        for r in records where r.c.wantsRefusal {
            var cols: [String] = []
            for arm in arms {
                guard let cell = r.cells[arm] else { cols.append(pad("—", 8)); continue }
                cols.append(pad(cell.refuseExact == 1 ? "✓" : (cell.refuseAtAll == 1 ? "≈\(cell.refusal ?? "")" : "✗漏拒"), 8))
            }
            emit("\(pad(r.c.id, 22)) \(pad(r.c.expect.refusal ?? "?", 18)) " + cols.joined(separator: " ") + " «\(r.c.text)»")
        }

        // ================= 逐族 × 逐臂的配对率（找「哪个手段治了哪一族」）
        emit("")
        emit("---- ⭐ 逐族 × 逐臂 配对正确率 ----")
        emit("\(pad("族", 22)) \(pad("句数", 5)) " + arms.map { pad($0, 16) }.joined(separator: " "))
        for k in familyOrder {
            let rs = records.filter { $0.c.familyName == k }
            guard !rs.isEmpty else { continue }
            var cols: [String] = []
            for arm in arms {
                let h = rs.compactMap { $0.cells[arm]?.pairHit }.reduce(0, +)
                let t = rs.compactMap { $0.cells[arm]?.pairTotal }.reduce(0, +)
                cols.append(pad(score(h, t), 16))
            }
            emit("\(pad(k, 22)) \(pad(String(rs.count), 5)) " + cols.joined(separator: " "))
        }

        let outURL = root.appendingPathComponent("results/\(outName)")
        try? lines.joined(separator: "\n").write(to: outURL, atomically: true, encoding: .utf8)
        print("\n· 结果已写入 \(outURL.path)")
    }

    static func describe(_ a: SystemLanguageModel.Availability) -> String {
        switch a {
        case .available: return "available"
        case .unavailable(let reason): return "unavailable(\(String(describing: reason)))"
        }
    }

    static func shell(_ path: String, _ args: [String]) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return "?" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "?"
    }
}
