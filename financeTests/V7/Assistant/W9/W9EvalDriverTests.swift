//
//  W9EvalDriverTests.swift
//  financeTests · v7 AI 接口批 · 第四轮 W9 / W9b：评测驱动的入口（审查清单 F1 第 5 条）
//
//  只有给了任务文件才跑（`ST_EVAL_TASKS`；平常整套单测里它是「跳过」）。跑法：
//    bash scripts/v7/ai/eval-run.sh <tasks.jsonl> <out.jsonl>
//  脚本把路径、上游种类等经 `TEST_RUNNER_` 前缀的环境变量交给测试进程（xcodebuild 会去掉前缀转给它）。
//  ⛔ 这些变量会被 xcodebuild 写进 xcresult：所以这条路上**不许有任何令牌**（脚本和驱动两头都拦，见 eval-run.sh 与
//  `KeeperHeadlessEval.upstream(environment:)`）。要接真上游走文件桥（`ST_EVAL_UPSTREAM=bridge`），令牌只在对面那台机器上。
//

import Testing
import Foundation
@testable import finance

@Suite(.v7Serial)
@MainActor
struct W9EvalDriverTests {

    @Test(.enabled(if: ProcessInfo.processInfo.environment["ST_EVAL_TASKS"] != nil))
    func runTaskFile() async throws {
        let env = ProcessInfo.processInfo.environment
        let tasks = URL(fileURLWithPath: env["ST_EVAL_TASKS"] ?? "")
        let out = URL(fileURLWithPath: env["ST_EVAL_OUT"] ?? (tasks.path + ".out.jsonl"))
        let upstream = try KeeperHeadlessEval.upstream(environment: env)
        let summary = try await KeeperHeadlessEval.runFile(tasks: tasks, out: out, upstream: upstream, environment: env)
        print("eval-driver: 跑了 \(summary.tasks) 题，续跑跳过 \(summary.skipped) 题，驱动没跑通 \(summary.harnessFailures) 题，文件桥没办成 \(summary.unfinished) 题")
        // 驱动本身的毛病（题写错、种子种不进、脚本没取完、一步撞了时限）才算红；模型办得对不对由结果文件判，不在这里。
        #expect(summary.tasks + summary.skipped + summary.unfinished > 0, "任务文件里一题都没有")
        if summary.harnessFailures > 0 {
            Issue.record("有 \(summary.harnessFailures) 题驱动没跑通（看结果文件里 harness_ok: false 那几行的 errors）")
        }
        if summary.unfinished > 0 {
            Issue.record("有 \(summary.unfinished) 题文件桥没办成（等回复超时 / 对面回 bridge_error；在 <out>.unfinished.jsonl，同一个结果文件再跑一遍会补上）")
        }
    }
}
