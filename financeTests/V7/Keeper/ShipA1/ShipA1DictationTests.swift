//
//  ShipA1DictationTests.swift
//  financeTests · v7 上架批 · 单元 SHIP-A1「S」：语音输入只在本机识别
//
//  所有者定：强制只在本机识别；不支持本机识别的手机用不了语音输入（掌柜条照样能打字）；权限说明的字不动。
//  这里钉三件纯函数 / 注入能测的事（听写本身不进单测：模拟器没有麦克风输入，真机验）：
//   ① `SpeechDictation.onDeviceRequest(supportsOnDevice:)`：支持 ⇒ 一个「只在本机、边说边出字」的请求；不支持 ⇒ nil（没有可发的识别请求）；
//   ② `KeeperBridge.dictationFailureLine`：不支持本机识别专门一句（暂定，待设计过目），其余错误一律是原来那句「麦克风没开」；
//   ③ 经 `KeeperBridge.toggleListening` 走一遍：假听写 `start()` 抛什么，条上就说对应那一句，且没有进入「在听」。
//  ⛔ 不碰麦克风、不碰音频会话、不连网络。
//

import Testing
import Foundation
import Speech
@testable import finance

/// 假听写：`start()` 记一次、抛指定的错；从不进入「在听」。
@MainActor
private final class FailingDictation: KeeperDictating {
    var transcript = ""
    var isListening = false
    private(set) var startCalls = 0
    private let failure: Error

    init(failing failure: Error) { self.failure = failure }

    func start() async throws {
        startCalls += 1
        throw failure
    }

    func stop() {}
}

@Suite(.v7Serial) @MainActor
struct ShipA1DictationTests {

    private static let newLineZH = "这台手机不支持在本机听写，打字也行"
    private static let newLineEN = "This phone can't dictate on-device, typing works too"
    private static let oldLineZH = "麦克风没开，打字也行"
    private static let oldLineEN = "Mic is off, typing works too"

    private struct OtherFailure: Error {}

    /// 有上限的轮询：条件成立返回 true；超时返回 false（不无限等）。
    private func wait(timeout: Duration = .seconds(5), until condition: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while !condition() {
            if ContinuousClock.now >= deadline { return false }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return true
    }

    // MARK: ① 识别请求

    @Test func supportedDeviceGetsAnOnDeviceOnlyPartialResultsRequest() throws {
        let request = try #require(SpeechDictation.onDeviceRequest(supportsOnDevice: true))
        #expect(request.requiresOnDeviceRecognition == true, "只在本机识别")
        #expect(request.shouldReportPartialResults == true, "边说边出字")
    }

    @Test func unsupportedDeviceGetsNoRequestAtAll() {
        let request = SpeechDictation.onDeviceRequest(supportsOnDevice: false)
        #expect(request == nil, "不支持本机识别 ⇒ 没有可发给识别器的请求")
    }

    // MARK: ② 条上那一句

    @Test func failureLineSaysOnDeviceUnavailableInBothLanguages() {
        #expect(KeeperBridge.dictationFailureLine(SpeechDictation.DictationError.onDeviceUnavailable, lang: "zh-Hans") == Self.newLineZH)
        #expect(KeeperBridge.dictationFailureLine(SpeechDictation.DictationError.onDeviceUnavailable, lang: "en") == Self.newLineEN)
    }

    @Test func everyOtherFailureKeepsTheOldLine() {
        let others: [Error] = [SpeechDictation.DictationError.speechDenied,
                               SpeechDictation.DictationError.microphoneDenied,
                               SpeechDictation.DictationError.recognizerUnavailable,
                               SpeechDictation.DictationError.audioEngineFailed,
                               OtherFailure()]
        for error in others {
            let zh = KeeperBridge.dictationFailureLine(error, lang: "zh-Hans")
            let en = KeeperBridge.dictationFailureLine(error, lang: "en")
            if zh != Self.oldLineZH || en != Self.oldLineEN {
                Issue.record("这个错误该说原来那句「麦克风没开」：\(error) → \(zh) / \(en)")
            }
        }
    }

    // MARK: ③ 经桥走一遍

    @Test func toggleListeningWithUnsupportedOnDeviceSaysTheNewLineAndDoesNotListen() async {
        let saved = AppLanguage.testOverride
        defer { AppLanguage.testOverride = saved }
        for (lang, expected) in [("zh-Hans", Self.newLineZH), ("en", Self.newLineEN)] {
            AppLanguage.testOverride = lang
            let fake = FailingDictation(failing: SpeechDictation.DictationError.onDeviceUnavailable)
            let bridge = KeeperBridge(chat: KeeperChat())
            bridge.dictation = fake
            bridge.toggleListening(router: AppRouter())
            let arrived = await wait { bridge.line != nil }
            #expect(arrived, "条上该出现一句话")
            #expect(bridge.line == expected)
            #expect(bridge.isListening == false)
            #expect(fake.startCalls == 1)
        }
    }

    @Test func toggleListeningWithMicrophoneDeniedKeepsTheOldLine() async {
        let saved = AppLanguage.testOverride
        defer { AppLanguage.testOverride = saved }
        for (lang, expected) in [("zh-Hans", Self.oldLineZH), ("en", Self.oldLineEN)] {
            AppLanguage.testOverride = lang
            let fake = FailingDictation(failing: SpeechDictation.DictationError.microphoneDenied)
            let bridge = KeeperBridge(chat: KeeperChat())
            bridge.dictation = fake
            bridge.toggleListening(router: AppRouter())
            let arrived = await wait { bridge.line != nil }
            #expect(arrived, "条上该出现一句话")
            #expect(bridge.line == expected)
            #expect(bridge.isListening == false)
            #expect(fake.startCalls == 1)
        }
    }
}
