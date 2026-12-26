//
//  W18AskChoiceTests.swift
//  financeTests · v7 AI 接口批 · 第五批 W18 总控追加：`ask_choice` 的选项上限按字宽算 + 次数用完时把问句问出去
//
//  现象（评测那边真模型上看到的类型）：英文选项带了日期和店名、超过 16 个字符被拒；模型连改三次还是超（16 / 18 / 15），
//  这一句的工具次数用完，用户只看到「卡纸了」，问题没问出去。
//  改法：① 字宽 = 中日韩字 1.5、其余 1，合计 ≤ 24（纯汉字照旧 16 个、纯英文 24 个）；② 超了照旧拒，报错点名第几个、多宽、上限；
//  ③ 次数用完、最后一步是被拒的 `ask_choice`、这一轮什么都没摆 ⇒ 问句当掌柜的一句话问出去（不带贴纸）。
//  ⛔ 不连网、不出现任何 key、不跑真模型（脚本化假上游）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct W18AskChoiceTests {

    private func call(_ options: [String], question: String = "Which one?") async throws -> (AssistantToolResult, KeeperChatTurn) {
        let w = try F5World(consent: .granted, steps: [])
        let turn = w.chat.begin(said: "x", at: MockupFixture.now, scrollsIntoView: false)
        let ctx = AssistantToolContext(modelContext: w.context, now: MockupFixture.now, lang: "en", utterance: "x", turn: turn,
                                       services: w.services)
        let input: AssistantJSON = ["question": .string(question), "options": .array(options.map(AssistantJSON.string))]
        return (await AskChoiceTool().call(input, ctx), turn)
    }

    private func message(_ result: AssistantToolResult) -> String? {
        if case .failed(let error) = result { return error.message }
        return nil
    }

    // MARK: - ① 字宽

    /// 字宽的几个样（经工具本身量：只看摆不摆得出来，不碰内部函数 —— 红的那一趟要能在改之前的代码上编过）。
    @Test func widthRule() async throws {
        // 第二版（总控 11-15 晚，评测量过）：中日韩字算 2、其余算 1，合计 ≤ 32。
        let cases: [([String], Bool, String)] = [
            ([String(repeating: "a", count: 31), "No"], true, "31 个英文字符：摆"),
            ([String(repeating: "a", count: 32), "No"], true, "32 个英文字符：摆"),
            ([String(repeating: "a", count: 33), "No"], false, "33 个英文字符：拒"),
            ([String(repeating: "咖", count: 16), "No"], true, "16 个汉字 = 32：摆"),
            ([String(repeating: "咖", count: 17), "No"], false, "17 个汉字 = 34：拒"),
            (["¥ 日元 · 东京那条街", "£ 英镑"], true, "稿图 85 的贴纸（5 个半角 + 7 个汉字 = 19）：摆"),
            ([String(repeating: "咖", count: 10) + "123456789012", "No"], true, "10 个汉字 + 12 个数字 = 32：摆"),
            ([String(repeating: "咖", count: 10) + "1234567890123", "No"], false, "10 个汉字 + 13 个数字 = 33：拒"),
            (["Coffee shop · 18 Nov 2026 12:40", "No"], true, "店名 + 日期 + 时刻 31 宽：摆"),
        ]
        for (options, shows, why) in cases {
            let (result, _) = try await call(options)
            if result.isError == shows { Issue.record("\(why)：实际 \(result.isError ? "拒了" : "摆了")") }
        }
    }

    /// 评测那边看到的那一种：三个英文选项带日子和商户、有的超过 16 个字符，改前被拒（> 16）。
    @Test func englishOptionsWithDatesAndShopsNowFit() async throws {
        let options = ["18 Nov · Lunch £8", "18 Nov · Coffee £3.40", "18 Nov · Bus £5"]
        #expect(options.map(\.count) == [17, 21, 15])
        let (result, turn) = try await call(options)
        #expect(!result.isError, "英文选项 24 个字以内应当摆出来：\(message(result) ?? "")")
        #expect(turn.blocks.contains { if case .picks = $0 { return true }; return false })
    }

    @Test func sixteenChineseFitSeventeenDoNot() async throws {
        let (ok, _) = try await call([String(repeating: "咖", count: 16), "不是"])
        #expect(!ok.isError)
        let (bad, turn) = try await call([String(repeating: "咖", count: 17), "不是"])
        #expect(bad.isError)
        #expect(!turn.blocks.contains { if case .picks = $0 { return true }; return false }, "拒了就不摆（不截断）")
    }

    // MARK: - ② 报错点名

    @Test func tooWideNamesTheOptionItsWidthAndTheLimit() async throws {
        let (result, _) = try await call(["Yes", String(repeating: "x", count: 33)])
        #expect(message(result) == "Option 2 is 33 wide; max 32 (CJK counts 2, other 1). Shorten it.")
        let (mixed, _) = try await call([String(repeating: "咖", count: 15) + "abc", "No"])
        #expect(message(mixed) == "Option 1 is 33 wide; max 32 (CJK counts 2, other 1). Shorten it.")
    }

    // MARK: - ③ 次数用完时把问句问出去

    @Test func exhaustedAfterARejectedAskChoiceAsksTheQuestionAsALine() async throws {
        let long = String(repeating: "x", count: 40)   // 跟进二起上限 32：30 个已经摆得出来了，改成 40
        let steps = (1...AssistantLimits.maxRoundsPerTurn).map { i in
            ScriptedAssistantTransport.toolUse([(id: "q\(i)", name: "ask_choice",
                                                 input: ["question": "哪一张？", "options": ["这张", .string(long)]])])
        }
        let w = try F5World(consent: .granted, steps: steps, cloud: F5SpyModel(route: .outOfScope))
        w.conversation.entitledReader = { true }
        let turn = await w.say("帮我看看这个")
        #expect(w.transport.requests.count == AssistantLimits.maxRoundsPerTurn)
        #expect(turn.say?.text == "哪一张？", "次数用完：问句应当当掌柜的一句话问出去，不是「卡纸了」")
        #expect(!turn.hasRetry)
        #expect(!turn.blocks.contains { if case .picks = $0 { return true }; return false }, "不带贴纸，用户打字回答")
    }

    /// 对照：次数用完、最后一步不是被拒的 ask_choice ⇒ 照旧「卡纸了」。
    @Test func exhaustedOtherwiseStillSaysPaperJam() async throws {
        let steps = (1...AssistantLimits.maxRoundsPerTurn).map { i in
            ScriptedAssistantTransport.toolUse([(id: "t\(i)", name: "get_overview", input: .object([:]))])
        }
        let w = try F5World(consent: .granted, steps: steps, cloud: F5SpyModel(route: .outOfScope))
        w.conversation.entitledReader = { true }
        let turn = await w.say("帮我看看这个")
        #expect(turn.say?.text == KeeperCopy.paperJam("zh-Hans"))
    }
}
