//
//  PrintSound.swift
//  finance · v7 掌柜（P1-E7，契约 §4；用户决策 15：打印音代码合成）
//
//  付款打小票时那一声：0.6 秒的点阵打印机（简报）——
//  · 每 18 ms 一个 4 ms 的方波脉冲（打针）+ 白噪（纸和机壳），脉冲之间只留一点底噪（走纸）；
//  · 末尾一声「咔」（切纸）：一小段衰减很快的噪声 + 一个低频的「咚」。
//  · `StreetSettings.soundOn == false` 就不响（16 屏「音效 · 打小票的声音」）。
//  波形是确定的（噪声用固定种子的线性同余），`render` 是纯函数 —— 单测量采样数与时长、峰值不出界。
//  播放：`AVAudioEngine` + `AVAudioSourceNode` 把算好的那一段推出去；音频会话 `.ambient`（跟静音键、和别的声音混着）。
//

import Foundation
import AVFoundation
import UIKit

enum PrintSound {

    // MARK: 参数（简报的数）

    static let duration: TimeInterval = 0.6
    static let pulsePeriod: TimeInterval = 0.018
    static let pulseWidth: TimeInterval = 0.004
    /// 「咔」从哪一刻开始（最后 60 ms）。
    static let clickStart: TimeInterval = 0.54
    static let sampleRate: Double = 44_100
    /// 打针那一下方波的频率。
    static let squareHz: Double = 2_200

    /// 一共多少个采样。
    static func sampleCount(sampleRate: Double = sampleRate) -> Int { Int((duration * sampleRate).rounded()) }

    /// 算出整段波形（单声道，[-1, 1]）。纯函数。
    static func render(sampleRate: Double = sampleRate) -> [Float] {
        let n = sampleCount(sampleRate: sampleRate)
        var out = [Float](repeating: 0, count: n)
        var seed: UInt32 = 0x5EED_1234
        func noise() -> Float {
            seed = seed &* 1_664_525 &+ 1_013_904_223
            return Float(Int32(bitPattern: seed)) / Float(Int32.max)
        }
        let periodSamples = max(1, Int(pulsePeriod * sampleRate))
        let pulseSamples = max(1, Int(pulseWidth * sampleRate))
        let clickAt = Int(clickStart * sampleRate)
        let squarePeriod = sampleRate / squareHz
        for i in 0..<n {
            var v: Float = 0.015 * noise()                      // 走纸的底噪
            if i < clickAt {
                let phase = i % periodSamples
                if phase < pulseSamples {
                    // 4 ms 方波 + 白噪，起落各 0.5 ms 的包络免得爆音。
                    let t = Double(phase)
                    let ramp = Swift.min(1, Swift.min(t, Double(pulseSamples - phase)) / (0.0005 * sampleRate))
                    let square: Float = (Double(i).truncatingRemainder(dividingBy: squarePeriod) < squarePeriod / 2) ? 1 : -1
                    v += Float(ramp) * (0.32 * square + 0.22 * noise())
                }
            } else {
                // 「咔」：6 ms 内衰减掉的噪声 + 180 Hz 的「咚」。
                let t = Double(i - clickAt) / sampleRate
                let burst = Float(exp(-t / 0.006)) * 0.7 * noise()
                let thump = Float(exp(-t / 0.02) * sin(2 * .pi * 180 * t)) * 0.4
                v += burst + thump
            }
            out[i] = Swift.max(-1, Swift.min(1, v))
        }
        // 最后 5 ms 渐出，免得停的那一下咔哒。
        let fade = Int(0.005 * sampleRate)
        if n > fade {
            for k in 0..<fade { out[n - 1 - k] *= Float(k) / Float(fade) }
        }
        return out
    }

    // MARK: 播放

    private static var engine: AVAudioEngine?
    private static var source: AVAudioSourceNode?
    private static let lock = NSLock()

    /// 响一声（音效开关关着就不响）。可以在任何线程调；重复调会打断上一声重来。
    static func play() {
        guard StreetSettings.soundOn else { return }
        let samples = render()
        lock.lock()
        defer { lock.unlock() }
        stopLocked()

        try? AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)

        let engine = AVAudioEngine()
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else { return }
        var cursor = 0
        let node = AVAudioSourceNode(format: format) { _, _, frameCount, audioBufferList -> OSStatus in
            let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
            for frame in 0..<Int(frameCount) {
                let value: Float = cursor < samples.count ? samples[cursor] : 0
                cursor += 1
                for buffer in buffers {
                    buffer.mData?.assumingMemoryBound(to: Float.self)[frame] = value
                }
            }
            return noErr
        }
        engine.attach(node)
        do {
            // iOS 27 起带错误的连接 API（旧的 `connect(_:to:format:)` 27.0 弃用）。
            try engine.connectNode(node, to: engine.mainMixerNode, format: format)
            try engine.start()
        } catch {
            return
        }
        self.engine = engine
        self.source = node
        DispatchQueue.main.asyncAfter(deadline: .now() + duration + 0.1) {
            lock.lock()
            defer { lock.unlock() }
            if self.engine === engine { stopLocked() }
        }
    }

    private static func stopLocked() {
        engine?.stop()
        if let source, let engine { engine.detach(source) }
        engine = nil
        source = nil
    }
}

/// 系统触感（用户决策 15：震动用系统触感）。
enum Haptics {
    /// 盖章：一下硬的。
    @MainActor static func stamp() {
        let g = UIImpactFeedbackGenerator(style: .rigid)
        g.prepare()
        g.impactOccurred()
    }

    /// 收摊封口：重的两下。
    @MainActor static func seal() {
        let g = UIImpactFeedbackGenerator(style: .heavy)
        g.prepare()
        g.impactOccurred()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { g.impactOccurred() }
    }

    /// 点一下：轻的。
    @MainActor static func tap() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}
