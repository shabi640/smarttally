//
//  AIF5BrainTests.swift
//  financeTests · v7 AI 接口批 · F5 会话编排 —— 契约 §0.2「用哪个大脑」五行，每行一条（RULINGS A4）
//
//  每条都盯落点：这一句交给了谁（云端请求几次、端侧模型被问过没有）、会话流里出现的是什么、库变没变。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial)
@MainActor
struct AIF5BrainTests {

    // MARK: 第 1 行：同意（手机有没有 Apple 智能都一样）→ 云端（第四轮 W14 · RULINGS H4-104 起不再走 ClaudeKeeperModel 抽取：留给规则的那几支之外直接交工具循环）

    @Test(arguments: [true, false])
    func grantedGoesToTheCloudWhateverTheDevice(deviceReady: Bool) async throws {
        let w = try F5World(consent: .granted, deviceReady: deviceReady, steps: [f5StarbucksPropose()])
        let before = w.digest
        let turn = await w.submitOnly("星巴克 32")                      // 卡停着等按（`say` 会一直等）
        #expect(w.conversation.brain == .cloud)
        #expect(w.transport.requests.count == 1)
        #expect(w.transport.requests.first?.route == .tools)            // W14：第一发就是工具路线（改前是抽取那一跳）
        #expect(w.device.calls.isEmpty)                                 // 端侧模型一次都没被问
        let card = try #require(turn.draftCard)                         // 工具摆的草稿卡（W14 之前是掌柜引擎的草稿）
        #expect(card.draft.merchant == "星巴克")
        #expect(card.draft.amount == 32)
        #expect(card.state == .pending)
        #expect(w.router.channel == .keeper)                            // 切到掌柜频道
        #expect(w.router.path.isEmpty)                                  // ⛔ 不直达 07
        #expect(w.digest == before)                                     // 按钮之前库没变
    }

    // MARK: 第 2 行：同意但连不上 → 规则那几步照办；要模型的那一跳失败 →「连不上」+「再试一次」，⛔ 不退回端侧

    @Test func grantedButOfflineSaysSoAndNeverFallsBackToTheDevice() async throws {
        let w = try F5World(consent: .granted, deviceReady: true, steps: [.fail(.offline)])
        let before = w.digest
        let turn = await w.say("这个月咖啡多少")
        #expect(w.transport.requests.count == 1)
        #expect(w.device.calls.isEmpty)                                 // ⛔ 不自动退回端侧（RULINGS A4）
        #expect(turn.say?.text == AssistantConsentCopy.offline("zh-Hans"))
        #expect(turn.hasRetry)
        #expect(turn.blockNames == ["picks"])                           // 只有一句 + 一颗贴纸：没有卡、没有追问
        #expect(turn.isThinking == false)
        #expect(w.digest == before)
        // 引擎退回这一句之前：挂着的「记还是问」不会把下一句带偏（F3-NOTES ⑤）——下一句「记一笔」照样去问模型（又连不上）。
        w.transport.enqueue(.fail(.offline))
        let next = await w.say("记一笔")
        #expect(w.transport.requests.count == 2)
        #expect(next.say?.text == AssistantConsentCopy.offline("zh-Hans"))
    }

    @Test func grantedButOfflineStillAnswersPureRuleSentences() async throws {
        let w = try F5World(consent: .granted, deviceReady: false, steps: [])
        let turn = await w.say("电力还剩多少")
        #expect(w.transport.requests.isEmpty)                           // 规则就答了，一个请求都不发
        let power = turn.answerCard?.k == KeeperCopy.powerTitle("zh-Hans") || turn.say?.text == KeeperCopy.noPower("zh-Hans")
        #expect(power)
        #expect(turn.hasRetry == false)
    }

    // MARK: 第 3 行：不同意、有 Apple 智能 → 端侧：规则 → LiveKeeperModel（这里是规则模型替身）

    @Test func declinedWithAppleIntelligenceUsesTheDeviceModel() async throws {
        let w = try F5World(consent: .declined, deviceReady: true, steps: [])
        let before = w.digest
        let turn = await w.say("星巴克 32")
        #expect(w.conversation.brain == .onDevice)
        #expect(w.transport.requests.isEmpty)                           // 一个字都不出设备
        #expect(w.device.calls.contains { $0.hasPrefix("route:") })     // 问的是端侧那只
        let card = try #require(turn.draftCard)
        #expect(card.draft.amount == 32)
        #expect(w.digest == before)
    }

    // MARK: 第 4 行：不同意、没有 Apple 智能 → 只有规则；办不了的回「要联网」+ 钮

    @Test func declinedWithoutAppleIntelligenceIsRulesOnly() async throws {
        let w = try F5World(consent: .declined, deviceReady: false, steps: [])
        #expect(w.conversation.brain == .rulesOnly)
        let ruled = await w.say("电力还剩多少")
        let answered = ruled.answerCard?.k == KeeperCopy.powerTitle("zh-Hans") || ruled.say?.text == KeeperCopy.noPower("zh-Hans")
        #expect(answered)                                               // 规则能办的照办
        let before = w.digest
        let turn = await w.say("星巴克 32")
        #expect(turn.say?.text == AssistantConsentCopy.needsCloud("zh-Hans"))
        #expect(turn.needsCloudBlock?.utterance == "星巴克 32")
        #expect(turn.draftCard == nil)
        #expect(w.transport.requests.isEmpty)
        #expect(w.device.calls.isEmpty)                                 // 模型没就绪：一跳都没问
        #expect(w.digest == before)
    }

    // MARK: 第 5 行：还没问过 → 先摆同意卡（稿图 88），那句话押着

    @Test func undecidedShowsTheConsentCardAndHoldsTheSentence() async throws {
        let w = try F5World(consent: .undecided, deviceReady: true, steps: [])
        let before = w.digest
        let turn = await w.say("星巴克 32")
        let card = try #require(turn.consentCard)
        #expect(card.heldUtterance == "星巴克 32")
        #expect(card.onDeviceReady == true)                             // 「先不用」那一行按设备分两种（RULINGS E1）
        #expect(card.decision == nil)
        #expect(turn.blockNames == ["consent"])
        #expect(turn.say == nil)
        #expect(w.transport.requests.isEmpty)                           // 答之前一个字都不发
        #expect(w.device.calls.isEmpty)                                 // 端侧也不问（这句押着）
        #expect(w.digest == before)
    }
}
