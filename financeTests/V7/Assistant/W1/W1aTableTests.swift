//
//  W1aTableTests.swift
//  financeTests · v7 AI 接口批 · 第四轮 W1a：把例句表打出来（交付说明 `docs/v7/ai/W1a-NOTES.md` 的几张表照它填）
//
//  三段，每行以前缀开头、`|` 分格：
//  · `W1A|编号|原句|联网第一跳|联网这一轮|没联网这一轮` —— 清单与对照句（74 条）。基准 c00cdfff 上跑一次（改前）、W1a 之后跑一次（改后）。
//  · `W1B|编号|原句|改前第一跳（复刻）|改后第一跳|改后这一轮|没联网这一轮` —— 对方的 52 句（第 52 句另有专门的测试）、仍走抽取的那一批、
//    W1a 改过的现有测试里的句子；
//    它们不在基准那张表里，「改前」用 `W1aHarness.cloudBefore` 照搬 W1a 之前的分法算。
//  · `W1R|编号|复刻的改前第一跳` —— 74 条的复刻结果，拿去和基准那张表的「联网第一跳」逐条对（复刻靠不靠得住）。
//  打到控制台，同时作为附件 `w1a-table.tsv` 记进 xcresult；设了环境变量 `W1A_TABLE_OUT`（测试跑法前缀 `TEST_RUNNER_`）就再写一份到那个路径。
//  ⚠️ 两只模型都是规则层替身（⛔ 不跑真 Claude、不跑 Apple 智能）：「抽取」那一格之后的结果是替身给的，真 Claude 可能不同。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct W1aTableTests {

    /// 造表的工具，不是断言行为的测试：每句例句都要重新种一遍稿图夹具，放在整套单测里一条就要跑很久、占着全机唯一的模拟器
    /// （2026-11-14 实测：整套单测 41 分钟，取样时正在跑它）。给了 `W1A_TABLE_OUT`（测试跑法前缀 `TEST_RUNNER_`）才跑，平常是「跳过」；
    /// 同一批例句的行为由本目录别的套件逐句断言。
    @Test(.enabled(if: ProcessInfo.processInfo.environment["W1A_TABLE_OUT"] != nil))
    func printTheTable() async throws {
        var lines: [String] = ["W1A|编号|原句|联网第一跳|联网这一轮|没联网这一轮"]
        for c in W1aCorpus.all {
            let cloud = try await W1aHarness.cloud(c)
            let device = try await W1aHarness.device(c)
            lines.append("W1A|\(c.id)|\(Self.label(c))|\(cloud.path?.rawValue ?? "?")|\(cloud.summary)|\(device.summary)")
        }
        lines.append("W1B|编号|原句|改前第一跳（复刻）|改后第一跳|改后这一轮|没联网这一轮")
        for c in W1aCorpus.win + W1aCorpus.extracting + W1aCorpus.existingTests {
            let before = try await W1aHarness.cloudBefore(c)
            let cloud = try await W1aHarness.cloud(c)
            let device = try await W1aHarness.device(c)
            lines.append("W1B|\(c.id)|\(Self.label(c))|\(before.rawValue)|\(cloud.path?.rawValue ?? "?")|\(cloud.summary)|\(device.summary)")
        }
        lines.append("W1R|编号|复刻的改前第一跳")
        for c in W1aCorpus.all {
            lines.append("W1R|\(c.id)|\(try await W1aHarness.cloudBefore(c).rawValue)")
        }
        let text = lines.joined(separator: "\n") + "\n"
        print(text)
        Attachment.record(text, named: "w1a-table.tsv")
        if let path = ProcessInfo.processInfo.environment["W1A_TABLE_OUT"] { try? text.write(toFile: path, atomically: true, encoding: .utf8) }
        #expect(lines.count == W1aCorpus.all.count * 2 + W1aCorpus.win.count + W1aCorpus.extracting.count + W1aCorpus.existingTests.count + 3)
    }

    private static func label(_ c: W1aCase) -> String {
        let setup = c.setup.isEmpty ? "" : "（先说「\(c.setup.joined(separator: "」「"))」）"
        return setup + c.said
    }
}
