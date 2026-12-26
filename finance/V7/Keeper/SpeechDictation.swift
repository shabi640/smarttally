//
//  SpeechDictation.swift
//  finance · v7 掌柜（P1-E7，契约 §4；用户决策 12：麦克风用 Speech 框架真听写）
//
//  掌柜条的麦克风：`SFSpeechRecognizer` + `AVAudioEngine`。
//  · 语言跟 App（`AppLanguage`）：zh-Hans → zh-CN；en → 设备地区的英文（en-GB / en-US …，拿不到地区就 en-US）；
//  · `start()` 先要两个权限（语音识别 + 麦克风，权限串 P0-A 已进 pbxproj / InfoPlist.xcstrings），没给就抛；
//  · `transcript` 边说边更新；最后一次有字之后静音 1.5 秒自动停，或者 `stop()`；
//    还一个字都没说出来时多给一点时间（5 秒，补的决定：一按下就 1.5 秒收掉太急）；
//  · 只在本机识别（所有者定，合规核对第 4 节做法甲）：`requiresOnDeviceRecognition = true` 的请求才发给识别器；这台手机不支持本机识别
//    ⇒ 不开听、抛 `onDeviceUnavailable`（在 `AVAudioSession` 设类别 / 激活、装抽头、起引擎、`recognitionTask` 之前抛，不碰麦克风与音频会话），
//    掌柜条照样能打字。权限说明里「只在手机上处理」那句字不动（`InfoPlist.xcstrings`）。
//  ⚠️ 听写本身不进单测（简报）；模拟器上没有麦克风输入，真机验。请求怎么建、不支持时怎么说（`onDeviceRequest` / `KeeperBridge.dictationFailureLine`）是纯函数，有单测
//    （`financeTests/V7/Keeper/ShipA1/ShipA1DictationTests.swift`）。
//

import Foundation
import Speech
import AVFoundation

@MainActor
final class SpeechDictation: ObservableObject {

    /// 最后一次有字之后，静音多久自动停（简报：1.5 秒）。
    static let silenceTimeout: TimeInterval = 1.5
    /// 一个字都还没识别出来时的等待（补的决定）。
    static let initialTimeout: TimeInterval = 5

    enum DictationError: Error, Equatable {
        case speechDenied
        case microphoneDenied
        case recognizerUnavailable
        /// 这台手机不支持本机识别：只在本机听写（见文件头），所以不听。
        case onDeviceUnavailable
        case audioEngineFailed
    }

    @Published private(set) var transcript: String = ""
    @Published private(set) var isListening = false

    private let audioEngine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var silenceTimer: Task<Void, Never>?

    init() {}

    /// 识别用的 locale：zh → zh-CN；其余 → en-<设备地区>。
    nonisolated static func localeIdentifier(lang: String = AppLanguage.current,
                                             region: String? = Locale.current.region?.identifier) -> String {
        if lang.hasPrefix("zh") { return "zh-CN" }
        if let region, region.count == 2 { return "en-\(region)" }
        return "en-US"
    }

    /// 只在本机识别的请求（纯函数，单测直接问）：这台手机支持本机识别 ⇒ 建一个 `requiresOnDeviceRecognition = true`、边说边出字的请求；
    /// 不支持 ⇒ nil（没有可发给识别器的请求，`start()` 据此抛 `onDeviceUnavailable`）。
    /// 全文件只有这一处构造识别请求：别处不许自己建一个绕过本机识别。
    nonisolated static func onDeviceRequest(supportsOnDevice: Bool) -> SFSpeechAudioBufferRecognitionRequest? {
        guard supportsOnDevice else { return nil }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = true
        return request
    }

    /// 开始听。先要两个权限；任何一步不行就抛（UI 说一句「麦克风没开」之类，掌柜条照样能打字）。
    func start() async throws {
        guard !isListening else { return }

        let speech = await withCheckedContinuation { (cont: CheckedContinuation<SFSpeechRecognizerAuthorizationStatus, Never>) in
            SFSpeechRecognizer.requestAuthorization { cont.resume(returning: $0) }
        }
        guard speech == .authorized else { throw DictationError.speechDenied }
        guard await AVAudioApplication.requestRecordPermission() else { throw DictationError.microphoneDenied }

        let lang = AppLanguage.current
        let recognizer = SFSpeechRecognizer(locale: Locale(identifier: Self.localeIdentifier(lang: lang)))
            ?? SFSpeechRecognizer(locale: Locale(identifier: lang.hasPrefix("zh") ? "zh-CN" : "en-US"))
        guard let recognizer, recognizer.isAvailable else { throw DictationError.recognizerUnavailable }
        // 只在本机识别：不支持就在这里停下（下面才碰音频会话、麦克风抽头与引擎）。
        guard let request = Self.onDeviceRequest(supportsOnDevice: recognizer.supportsOnDeviceRecognition) else {
            throw DictationError.onDeviceUnavailable
        }

        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            throw DictationError.audioEngineFailed
        }

        self.request = request

        let input = audioEngine.inputNode
        let format = input.outputFormat(forBus: 0)
        input.removeTap(onBus: 0)
        do {
            // iOS 27 起的抽头 API（旧的 `installTap(onBus:bufferSize:format:block:)` 27.0 弃用）：给的是只读缓冲，拷一份交给识别请求。
            try input.installAudioTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
                request.append(AVAudioPCMBuffer(copying: buffer))
            }
            audioEngine.prepare()
            try audioEngine.start()
        } catch {
            input.removeTap(onBus: 0)
            self.request = nil
            throw DictationError.audioEngineFailed
        }

        transcript = ""
        isListening = true
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let failed = error != nil
            Task { @MainActor [weak self] in
                self?.receive(text: text, isFinal: isFinal, failed: failed)
            }
        }
        armSilenceTimer(Self.initialTimeout)
    }

    /// 停（按钮再按一下 / 发送前）。已经识别出来的字留在 `transcript`。
    func stop() {
        guard isListening else { return }
        request?.endAudio()
        finish()
    }

    // MARK: - 内部

    private func receive(text: String?, isFinal: Bool, failed: Bool) {
        guard isListening else { return }
        if let text, !text.isEmpty {
            transcript = text
            armSilenceTimer(Self.silenceTimeout)
        }
        if isFinal || failed { finish() }
    }

    private func armSilenceTimer(_ seconds: TimeInterval) {
        silenceTimer?.cancel()
        silenceTimer = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.stop()
        }
    }

    private func finish() {
        silenceTimer?.cancel()
        silenceTimer = nil
        if audioEngine.isRunning { audioEngine.stop() }
        audioEngine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        request = nil
        task?.finish()
        task = nil
        isListening = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
