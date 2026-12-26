//
//  PrintSoundTests.swift
//  financeTests · v7 打印音（P1-E7）
//
//  0.6 秒的点阵打印机声（每 18 ms 一个 4 ms 的方波脉冲 + 白噪，末尾一声「咔」）：采样数、时长、峰值不出界、
//  脉冲之间是静的、确定性（同一份参数算两遍逐样本相同）。不出声（单测不碰音频硬件）。
//

import Testing
import Foundation
@testable import finance

@Suite(.v7Serial)
struct PrintSoundTests {

    @Test func lengthAndDuration() {
        let samples = PrintSound.render()
        #expect(PrintSound.duration == 0.6)
        #expect(samples.count == PrintSound.sampleCount())
        #expect(samples.count == 26_460)   // 0.6 s × 44,100 Hz
        let atLowRate = PrintSound.render(sampleRate: 8_000)
        #expect(atLowRate.count == 4_800)
    }

    @Test func staysInRangeAndIsNotSilent() {
        let samples = PrintSound.render()
        #expect(samples.allSatisfy { $0 >= -1 && $0 <= 1 })
        let peak = samples.map { abs($0) }.max() ?? 0
        #expect(peak > 0.3)
        #expect(samples.last == 0)   // 末尾 5 ms 渐出到 0
    }

    @Test func pulsesEvery18msWithQuietGaps() {
        let samples = PrintSound.render()
        let rate = PrintSound.sampleRate
        func energy(_ from: Double, _ to: Double) -> Float {
            let a = Int(from * rate), b = Int(to * rate)
            return samples[a..<b].reduce(0) { $0 + $1 * $1 } / Float(b - a)
        }
        // 第 3 个脉冲（36–40 ms）比它后面的空档（41–53 ms）响得多。
        #expect(energy(0.036, 0.040) > 20 * energy(0.041, 0.053))
        // 「咔」那一段（540–550 ms）是整段里最响的地方之一。
        #expect(energy(0.540, 0.550) > energy(0.041, 0.053))
    }

    @Test func deterministic() {
        #expect(PrintSound.render() == PrintSound.render())
    }
}
