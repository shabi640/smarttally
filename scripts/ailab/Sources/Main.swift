//
//  Main.swift — CLI 入口
//
//  用法（一律经 run.sh，它负责编译）：
//    scripts/ailab/run.sh                    跑全部探针，只打报告（不判红）
//    scripts/ailab/run.sh --check            跑全部 + 与 golden 逐字节比，mismatch → exit 1
//    scripts/ailab/run.sh --update-golden    跑全部 + 重录 golden
//    scripts/ailab/run.sh --only P4 --check  只跑一个探针
//
//  ⚠️ 这台机器上没有 Apple Intelligence 就绪的模型时，全部探针会 ERROR 而不是 skip ——
//     刻意的：一份「跳过了所以全绿」的评测台比没有评测台更危险。
//

import Foundation

struct AILabOutcome {
    let status: Int32
    let results: [ProbeResult]
    let comparisons: [String: Golden.Comparison]
    let environment: LabEnvironment?

    static func stopped(_ status: Int32, environment: LabEnvironment? = nil) -> AILabOutcome {
        AILabOutcome(status: status, results: [], comparisons: [:], environment: environment)
    }
}

struct AILabRunner {
    // The anchor comes from this canonical source, never the external test entry.
    static let canonicalSourceFile = #filePath

    static func run(arguments: [String], defaultRoot: URL,
                    metadata: LabHostMetadata? = nil) async -> AILabOutcome {
        var root = defaultRoot
        var mode = Mode.report
        var only: String?

        var it = arguments.makeIterator()
        while let arg = it.next() {
            switch arg {
            case "--check": mode = .check
            case "--update-golden": mode = .update
            case "--only": only = it.next()
            case "--root": if let p = it.next() { root = URL(fileURLWithPath: p) }
            case "-h", "--help": printUsage(); return .stopped(0)
            default:
                FileHandle.standardError.write(Data("未知参数：\(arg)\n".utf8))
                printUsage()
                return .stopped(2)
            }
        }

        // 语料
        let corpusDir = root.appendingPathComponent("corpus")
        let delta: DeltaCorpus
        let oos: OutOfScopeCorpus
        let intent: IntentCorpus
        let capability: CapabilityCorpus
        let ledgerQuery: LedgerQueryCorpus
        let ledgerEdit: LedgerEditCorpus
        let ledgerSentence: LedgerSentenceCorpus
        let thread: ThreadCorpus
        do {
            delta = try CorpusLoader.load(DeltaCorpus.self, from: corpusDir.appendingPathComponent("delta-config.json"))
            oos = try CorpusLoader.load(OutOfScopeCorpus.self, from: corpusDir.appendingPathComponent("out-of-scope.json"))
            intent = try CorpusLoader.load(IntentCorpus.self, from: corpusDir.appendingPathComponent("intent-route.json"))
            capability = try CorpusLoader.load(CapabilityCorpus.self, from: corpusDir.appendingPathComponent("capability-route.json"))
            ledgerQuery = try CorpusLoader.load(LedgerQueryCorpus.self, from: corpusDir.appendingPathComponent("ledger-query.json"))
            ledgerEdit = try CorpusLoader.load(LedgerEditCorpus.self, from: corpusDir.appendingPathComponent("ledger-edit.json"))
            ledgerSentence = try CorpusLoader.load(LedgerSentenceCorpus.self, from: corpusDir.appendingPathComponent("ledger-sentence.json"))
            thread = try CorpusLoader.load(ThreadCorpus.self, from: corpusDir.appendingPathComponent("thread-multiturn.json"))
        } catch {
            print("✗ 语料读取失败（--root 指向 scripts/ailab 了吗？）：\(error)")
            return .stopped(2)
        }

        let env = await LabEnvironment.capture(metadata: metadata)
        print("╭─ ailab · PayLog 端侧 AI 评测台 ────────────────────────────")
        for line in env.stampLines { print("│ " + line.dropFirst(2)) }
        print("│ corpus: delta \(delta.cases.count) 句（held-out \(delta.cases.filter(\.isHeldOut).count)）"
              + " / 域外 \(oos.sentences.count) 句"
              + " / 意图 \(intent.cases.count) 句（held-out \(intent.cases.filter(\.isHeldOut).count)）"
              + " / 能力 \(capability.cases.count) 句（held-out \(capability.cases.filter(\.isHeldOut).count)）"
              + " / 查询 \(ledgerQuery.cases.count) 句（held-out \(ledgerQuery.cases.filter(\.isHeldOut).count)）"
              + " / 批量 \(ledgerEdit.cases.count) 句（held-out \(ledgerEdit.cases.filter(\.isHeldOut).count)）"
              + " / 记账 \(ledgerSentence.cases.count) 句（held-out \(ledgerSentence.cases.filter(\.isHeldOut).count)）"
              + " / 多轮 \(thread.cases.count) 段 \(thread.cases.reduce(0) { $0 + $1.turns.count }) 句"
              + "（held-out \(thread.cases.filter(\.isHeldOut).count)）")
        print("╰────────────────────────────────────────────────────────────")

        if env.smokeRespond.hasPrefix("FAILED") {
            print("""
            ✗ respond() 冒烟失败 —— 这台机器现在跑不了端侧模型。
              ⚠️ availability 说什么都不算数，以这一行为准。
              先确认：Apple Silicon + macOS 26 + 系统设置里 Apple Intelligence 已开启且模型下载完成。
            """)
            return .stopped(3, environment: env)
        }

        let taggingAvailable = (env.contentTaggingAvailability == "available")
        if !taggingAvailable {
            print("⚠️ contentTagging 实例不可用（\(env.contentTaggingAvailability)）——"
                  + "生产路由会自动让那一票弃权（闸门不塌：代码词表与金额句式还在）。"
                  + "订正⑮ 的「两个实例可用性可能独立」在这台机器上已成真，记进回报。")
        }

        // 探针（顺序固定 —— 顺序本身也是 golden 的一部分；新探针**加在末尾**）
        var results: [ProbeResult] = []
        func shouldRun(_ id: String) -> Bool { only == nil || only == id }

        if shouldRun("P1") { results.append(await Probes.determinism(corpus: delta)) }
        if shouldRun("P2") { results.append(await Probes.enumBias(oos: oos, delta: delta)) }
        if shouldRun("P3") { results.append(await Probes.statelessEquivalence(corpus: delta)) }
        if shouldRun("P4") { results.append(await Probes.deltaExtraction(corpus: delta)) }
        if shouldRun("P5") { results.append(await Probes.intentRoute(corpus: intent, taggingAvailable: taggingAvailable)) }
        if shouldRun("P6") { results.append(await Probes.capabilityRoute(corpus: capability)) }
        if shouldRun("P7") { results.append(await Probes.ledgerQuery(corpus: ledgerQuery)) }
        if shouldRun("P8") { results.append(await Probes.ledgerEdit(corpus: ledgerEdit)) }
        if shouldRun("P9") { results.append(await Probes.ledgerSentence(corpus: ledgerSentence)) }
        // ⭐ P10 的候选全集与 P6 同一份（`capability-route.json` 的 allKeys，2026-10-19 B059 · U50）。
        if shouldRun("P10") { results.append(await Probes.assistantThread(corpus: thread, allKeys: capability.allKeys,
                                                                          taggingAvailable: taggingAvailable)) }

        if results.isEmpty {
            print("✗ --only \(only ?? "?") 没有匹配到任何探针（可选：P1 P2 P3 P4 P5 P6 P7 P8 P9 P10）")
            return .stopped(2)
        }

        let recorded = ISO8601DateFormatter.dateOnly.string(from: Date())
        var failed = 0
        var comparisons: [String: Golden.Comparison] = [:]

        for r in results {
            print("")
            print("━━ \(r.id) · \(r.title) ━━")
            for line in r.body { print("  " + line) }
            for n in r.notes { print("  · \(n)") }

            switch mode {
            case .report:
                break
            case .update:
                do {
                    try Golden.write(result: r, root: root, env: env, recorded: recorded)
                    print("  ✎ golden 已重录：golden/\(r.id).txt")
                } catch {
                    print("  ✗ golden 写入失败：\(error)")
                    failed += 1
                }
            case .check:
                let drift = Golden.envDrift(result: r, root: root, env: env)
                if !drift.isEmpty {
                    print("  ⚠️ ENV-DRIFT（不判红，但结果不一致时先看这里）：")
                    for d in drift { print("      现在 \(d.dropFirst(2))") }
                }
                let cmp = Golden.compare(result: r, root: root)
                comparisons[r.id] = cmp
                if cmp.missingGolden {
                    print("  ✗ 缺 golden/\(r.id).txt —— 先跑一次 --update-golden")
                    failed += 1
                } else if cmp.matched {
                    print("  ✓ 与 golden 逐字节一致")
                } else {
                    print("  ✗ 与 golden 不一致（\(cmp.diffs.count) 行）：")
                    if cmp.diffs.count > 3 {
                        print("    ⚠️ diff 是**逐行位置**比对，插入/删除一行会把后面整片推红 —— 先只看第一条。")
                    }
                    for (line, old, new) in cmp.diffs.prefix(12) {
                        print("      L\(line) golden: \(old)")
                        print("      L\(line) 实测  : \(new)")
                    }
                    if cmp.diffs.count > 12 { print("      …还有 \(cmp.diffs.count - 12) 行") }
                    failed += 1
                }
            }
        }

        print("")
        switch mode {
        case .report:
            print("— 报告模式（未与 golden 比对）。判红请加 --check。")
        case .update:
            print(failed == 0 ? "✓ golden 已全部重录（\(results.count) 个探针）"
                              : "✗ \(failed) 个探针 golden 写入失败")
        case .check:
            print(failed == 0 ? "✓ 评测台全绿（\(results.count) 个探针与 golden 逐字节一致）"
                              : "✗ 评测台红 —— \(failed)/\(results.count) 个探针与 golden 不一致")
        }
        return AILabOutcome(status: failed == 0 ? 0 : 1, results: results,
                            comparisons: comparisons, environment: env)
    }

    enum Mode { case report, check, update }

    static func printUsage() {
        print("""
        ailab —— PayLog 端侧 AI 评测台（Mac 命令行，五门之外的独立门）

          run.sh                     跑全部探针，只打报告
          run.sh --check             与 golden 逐字节比对，不一致 exit 1
          run.sh --update-golden     重录 golden
          run.sh --only P4 [--check] 只跑一个探针（P1…P10）

        探针：P1 温度 0 确定性 / P2 枚举顺序偏置 + 生产路由的域外拒绝 / P3 无状态 delta 等价
             P4 真实窄 schema 的 delta 抽取 / P5 五动词意图路由 / P6 能力路由（配动词第二级）
             P7 查询参数抽取（查动词第二跳 + 域内拒绝边界）
             P8 批量操作参数抽取（改动词第二跳 + 范围安全咽喉）
             P9 一句话记账的抽取（记动词第二跳 + 代码侧数字判据）
             P10 有界多轮对话（状态机裁定 + 换话题弃挂起 + 单格窄抽取）
        """)
    }
}

extension ISO8601DateFormatter {
    static let dateOnly: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withFullDate]
        return f
    }()
}

#if os(macOS)
@main
struct AILab {
    static func main() async {
        let outcome = await AILabRunner.run(
            arguments: Array(CommandLine.arguments.dropFirst()),
            defaultRoot: URL(fileURLWithPath: FileManager.default.currentDirectoryPath))
        exit(outcome.status)
    }
}
#endif
