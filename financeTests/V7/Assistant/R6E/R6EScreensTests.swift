//
//  R6EScreensTests.swift
//  financeTests · v7 AI 接口批 · 第六轮 R6E：稿图屏的夹具（84 / 187 的行序、新注册的 202）
//
//  依据：UI-SPEC §3.25「顶格长的贴纸（202）」与「187 主币种那几行的先后」、`### 84` / `### 187` / `### 202`；稿图 `202-chat-ask-long-*.png`。
//  ① 202 追问贴纸字顶格长的那一屏：App 的贴纸排法不动（设计说「行，不用调」），只补稿图屏 —— 注册进 `MockupScreensAIA2.screens`
//     （聚合 `MockupScreensAI` 里本来就有 A2），也要在总表 `MockupScreenRegistry.all()` 里找得到；
//  ② 84 / 85 / 187 三屏别在改夹具时弄丢；所有稿图屏 id 不重复（同一个 id 注册两次以先注册的为准，后一个就成了死代码）。
//  84 / 187 主币种那几行改成「新的在上」（同钱庄页）是夹具里的排法，要摆会话流（`AppRouter` / `KeeperChat.shared`）才看得见，不进单测，靠实拍核。
//  ⛔ 不连网、不出现任何 key、不跑真模型。
//

import Testing
import Foundation
@testable import finance

@Suite(.v7Serial) @MainActor
struct R6EScreensTests {

    private let ask202 = "202-chat-ask-long"

    @Test func ask202IsRegisteredInA2AndInTheRegistry() {
        let a2 = MockupScreensAIA2.screens.map(\.id)
        #expect(a2.contains(ask202), "202 要注册进 MockupScreensAIA2.screens")
        #expect(a2.filter { $0 == ask202 }.count == 1, "202 在 A2 里只注册一次")
        let all = MockupScreenRegistry.all().map(\.id)
        #expect(all.filter { $0 == ask202 }.count == 1, "总表里要找得到 202，而且只有一个")
    }

    @Test func screenIDsAreUnique() {
        let all = MockupScreenRegistry.all().map(\.id)
        let duplicated = Dictionary(grouping: all, by: { $0 }).filter { $0.value.count > 1 }.keys.sorted()
        #expect(duplicated.isEmpty, "稿图屏 id 不许重复")
    }

    @Test func neighbourScreensAreStillThere() {
        let all = MockupScreenRegistry.all().map(\.id)
        for id in ["84-chat-bank", "85-chat-ask", "187-chat-bank-other-cur"] {
            #expect(all.contains(id), "84 / 85 / 187 还要在注册表里")
        }
    }
}
