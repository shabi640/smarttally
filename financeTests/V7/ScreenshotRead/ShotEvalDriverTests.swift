//
//  ShotEvalDriverTests.swift
//  financeTests · v7 · 截图记账「交给掌柜 AI 读」的评测入口（`ScreenshotEvalDriver`）
//
//  只有给了题目文件夹才跑（`ST_SHOT_EVAL_DIR`；平常整套单测里它是「跳过」）。跑法：
//    bash scripts/v7/ai/shot-eval-run.sh <题目文件夹> <输出文件夹>
//  脚本把路径、上游档位、答卷种类、桥目录等经 `TEST_RUNNER_` 前缀的环境变量交给测试进程（xcodebuild 会去掉前缀转给它）。
//  ⛔ 这些变量会被 xcodebuild 写进 xcresult：所以这条路上**不许有任何令牌**（脚本和入口两头都拦，见 shot-eval-run.sh 与
//  `ScreenshotEvalDriver.config(environment:)`）。要接真上游走文件桥（`ST_SHOT_EVAL_UPSTREAM=bridge`），令牌只在对面那台机器上。
//
//  断言只管入口自己跑没跑通（题数 > 0、写出了行、`errors.jsonl` 是空的）；模型答得对不对由仓外的判分脚本判。
//  ⛔ 留出那份（路径里带 held-out / heldout，或题里 split 是 heldout）入口会直接抛错、一题不跑 —— 这一轮不跑它。
//

#if DEBUG

import Testing
import Foundation
@testable import finance

@Suite(.v7Serial)
@MainActor
struct ShotEvalDriverTests {

    @Test(.enabled(if: ProcessInfo.processInfo.environment["ST_SHOT_EVAL_DIR"] != nil))
    func runQuestionFolder() async throws {
        let env = ProcessInfo.processInfo.environment
        let config = try ScreenshotEvalDriver.config(environment: env)
        let summary = try await ScreenshotEvalDriver.run(config: config)
        let counts = summary.statusCounts.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " ")
        print("shot-eval-driver: 题 \(summary.questions)，开跑 \(summary.questionsRun)，结果行 \(summary.rows)，errors.jsonl \(summary.errors) 条；\(counts)")
        // 驱动本身的毛病（题读不懂、店名单对不上、传输出错 / 超时、模型不对、写不进文件）才算红；模型答得对不对由判分脚本判，不在这里。
        #expect(summary.questions > 0, "题目文件夹里一道题都没读到")
        #expect(summary.rows > 0, "一行结果都没写出来")
        if summary.errors > 0 {
            Issue.record("有 \(summary.errors) 条进了 errors.jsonl（输出文件夹里；修好重跑，它们不是模型的错、不能算成 0 分）")
        }
    }
}

#endif
