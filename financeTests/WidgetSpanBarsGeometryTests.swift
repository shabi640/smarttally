//
//  WidgetSpanBarsGeometryTests.swift
//  financeTests
//
//  钉住 2026-09-21 中号 widget 右列那排柱子重画（裁定 282）里**不许说谎**的那几条性质。
//  被测件是共编的纯函数 `WidgetSpanBarsGeometry`（`finance/Services/WidgetSpanBarsGeometry.swift`）；
//  画法（`SpanBars` / `SpanBarsShape`）是 widget target 里的 `private` 类型，单测够不着 ——
//  ⇒ 这里断的是**矩形**，⛔ 不是像素。版式验收在实拍上（`scratchpad/EVIDENCE-WBARS/`）。
//
//   ① **一条线性映射**：柱高与数值成同一个系数（地板之外），最高那根恰好顶到图带上沿；
//      离群月⛔不截断、其余月⛔不被抬高（渲染台上「柱宽 / 2 地板」把 11 个小月抬成同高，判死）。
//   ② **零不画**：零值 / 半分钱以内 / 非有限数 ⇒ `.null`，⛔ 不给地板；
//      **一分钱也是钱**：最小的真实金额正负都有 2pt 地板（epsilon 的上侧）。
//   ③ **负值挂在零线下**：小退款不动零线，大退款整窗线性、零线上浮，仍只有一个系数；
//      正值一侧不足地板时先留出地板（⛔ 地板柱不许顶出槽位）。
//   ④ **横向**：柱永远比缝宽；最右一根贴右缘；全部落在整像素上；柱距**真的是最大值**（与穷举对拍）；
//      根数 2…12 × 槽宽扫一遍都成立；窄到柱宽不足 `minBar` ⇒ 整排不画（⛔ 不画半排、不画细丝）。
//   ⑤ **高度不够时三段同比缩**：槽高 × 带不带 `≈` × @2x / @3x 扫一遍，柱子不探出槽位。
//   ⑥ **`minimumWidth` 就是几何的门槛**（2026-10-13 B047）：widget 侧头顶那枚 `≈` 用它选档，
//      槽宽 ≥ 门槛 ⇔ 画得出整排 —— 两份门槛一漂开就回到「只剩一枚悬空的 ≈」。
//
//  ⚠️ ④⑤ 两条扫描与「一分钱」那条是 2026-09-21 审查轮补的：第一版的「不溢出」只采了 4 个槽高、
//     只测不带 `≈` 那一档，靠采样运气才绿（审查探针 10,320 档里 165 档超差）；几何随之收紧。
//  ⚠️ 零 `import FoundationModels`、零 UserDefaults、零 SwiftData。
//

import Testing
import Foundation
import CoreGraphics
@testable import finance

struct WidgetSpanBarsGeometryTests {

    // MARK: 夹具

    /// 渲染台里中号右列最宽的那个槽位（左列 `€123,40` 那一档）。
    private static let slot = CGRect(x: 0, y: 0, width: 213, height: 132)
    private static let band = WidgetSpanBarsSpec.band
    private static let pad = WidgetSpanBarsSpec.pad
    private static let nudge = WidgetSpanBarsSpec.groundNudge
    private static let floorHeight = WidgetSpanBarsSpec.floorHeight

    /// `marked` = 头顶带那枚 `≈` 的那一态：上格让出去（0），那一丁点挪到下格 —— 与 `SpanBars.body` 逐字同款。
    private static func geometry(_ values: [Double], in rect: CGRect = slot,
                                 scale: CGFloat = 3, marked: Bool = false) -> WidgetSpanBarsGeometry {
        WidgetSpanBarsGeometry(values: values, in: rect, band: band,
                               topPad: marked ? 0 : pad + nudge,
                               bottomPad: marked ? pad + nudge : pad, scale: scale)
    }

    private static func isOnPixelGrid(_ v: CGFloat, scale: CGFloat) -> Bool {
        abs(v * scale - (v * scale).rounded()) < 0.001
    }

    private static let monthly: [Double] = [470, 410, 830, 250, 560, 385, 585, 372, 695, 640, 1020, 123.4]

    // MARK: ① 线性映射

    @Test("最高那根顶到图带上沿，其余按同一个系数")
    func tallestBarHitsBandTopOthersShareOneUnit() {
        let g = Self.geometry(Self.monthly)
        #expect(g.slots.count == 12)
        let tallest = g.slots[10].rect
        #expect(abs(tallest.height - Self.band) < 0.34)
        #expect(abs(tallest.maxY - g.zeroY) < 0.001)
        for (slot, value) in zip(g.slots, Self.monthly) {
            // 取整到 1/3pt ⇒ 允许半个像素的误差。
            #expect(abs(slot.rect.height - Self.band * CGFloat(value / 1020)) < 0.34)
        }
    }

    @Test("离群月不截断，小月不被抬高")
    func outlierIsNotClippedAndSmallMonthsAreNotLifted() {
        let values: [Double] = [310, 280, 295, 330, 4200, 305, 290, 350, 320, 300, 315, 88]
        let g = Self.geometry(values)
        #expect(abs(g.slots[4].rect.height - Self.band) < 0.34)
        // 310 / 4200 × 57.67 ≈ 4.26pt —— 比地板高 ⇒ 必须是它自己的高度，⛔ 不是某个更大的地板。
        #expect(abs(g.slots[0].rect.height - Self.band * CGFloat(310.0 / 4200)) < 0.34)
        // 小月之间的高低关系还在（350 那根比 280 那根高）。
        #expect(g.slots[7].rect.height > g.slots[1].rect.height)
        // 当月 88 / 4200 ≈ 1.2pt < 地板 ⇒ 吃 2pt 地板，⛔ 不更多。
        #expect(abs(g.slots[11].rect.height - Self.floorHeight) < 0.001)
    }

    // MARK: ② 零与地板

    @Test("零值不画，也不给地板")
    func zeroIsNotDrawn() {
        let g = Self.geometry([21, 8, 50, 0, 32, 12, 104])
        #expect(g.slots[3].rect.isNull)
        #expect(!g.slots[1].rect.isNull)
    }

    @Test("半分钱以内与非有限数都当零，且不毒掉量程")
    func subEpsilonAndNonFiniteCountAsZero() {
        let g = Self.geometry([100, 0.004, .nan, .infinity, -.infinity, 50])
        #expect(g.slots.count == 6)
        for index in 1...4 { #expect(g.slots[index].rect.isNull) }
        // 量程仍由 100 定：50 那根是半高。
        #expect(abs(g.slots[0].rect.height - Self.band) < 0.34)
        #expect(abs(g.slots[5].rect.height - Self.band / 2) < 0.34)
    }

    @Test("一分钱也是钱：最小的真实金额正负都有 2pt 地板，负的挂在零线下")
    func smallestRealAmountsGetTheFloorOnBothSides() {
        let g = Self.geometry([1000, 0.01, -0.01, 500, -1, 0.006, 3])
        for index in [1, 2, 4, 5] {
            #expect(!g.slots[index].rect.isNull)
            #expect(abs(g.slots[index].rect.height - Self.floorHeight) < 0.001)
        }
        for index in [2, 4] {
            #expect(g.slots[index].isNegative)
            #expect(abs(g.slots[index].rect.minY - g.zeroY) < 0.001)
        }
        for index in [1, 5] {
            #expect(!g.slots[index].isNegative)
            #expect(abs(g.slots[index].rect.maxY - g.zeroY) < 0.001)
        }
    }

    @Test("全零的一周：一根都不画，但零线与柱组范围还在")
    func allZeroWeekKeepsBaselineOnly() {
        let g = Self.geometry(Array(repeating: 0, count: 7))
        #expect(g.slots.count == 7)
        #expect(g.slots.allSatisfy { $0.rect.isNull })
        #expect(g.spanMaxX > g.spanMinX)
        #expect(g.hairline > 0)
    }

    // MARK: ③ 负值

    @Test("小退款挂在零线下，零线不动，正值一个像素不动")
    func smallRefundHangsBelowWithoutMovingTheBaseline() {
        let plain = Self.geometry(Self.monthly)
        var values = Self.monthly
        values[3] = -160
        let g = Self.geometry(values)
        #expect(g.zeroY == plain.zeroY)
        let refund = g.slots[3]
        #expect(refund.isNegative)
        #expect(abs(refund.rect.minY - g.zeroY) < 0.001)
        #expect(refund.rect.maxY > g.zeroY)
        // 同一个系数：160 / 1020 × 图带。
        #expect(abs(refund.rect.height - Self.band * CGFloat(160.0 / 1020)) < 0.34)
        #expect(g.slots[10] == plain.slots[10])
    }

    @Test("大退款整窗线性，零线上浮，仍是一个系数")
    func bigRefundFloatsTheBaselineWithOneUnit() {
        let g = Self.geometry([21, 8, -35, 0, 32, 12, 44])
        let plain = Self.geometry([21, 8, 35, 0, 32, 12, 44])
        #expect(g.zeroY < plain.zeroY)
        let up = g.slots[6].rect.height, down = g.slots[2].rect.height
        #expect(abs(up / down - 44.0 / 35.0) < 0.05)
        #expect(abs(g.slots[2].rect.minY - g.zeroY) < 0.001)
        #expect(abs(g.slots[6].rect.maxY - g.zeroY) < 0.001)
    }

    @Test("全是负值：全部往下挂，不出槽位")
    func allNegativeHangsDown() {
        let g = Self.geometry([-10, -20, -5])
        #expect(g.slots.allSatisfy { $0.isNegative && abs($0.rect.minY - g.zeroY) < 0.001 })
        #expect(g.slots.allSatisfy { $0.rect.maxY <= Self.slot.maxY + 0.001 })
    }

    @Test("一笔小钱 + 一笔大退款：先给正值留出地板，地板柱不顶出上沿（带 ≈ 那一态上格是 0）")
    func tinyPositivesNextToHugeRefundStayInsideTheFrame() {
        for marked in [false, true] {
            let height = marked ? Self.band + Self.pad + Self.nudge : Self.band + 2 * Self.pad + Self.nudge
            let rect = CGRect(x: 0, y: 0, width: 213, height: height)
            let g = Self.geometry([1, -1000, 0.5, 3, 0, 0, 2], in: rect, marked: marked)
            for slot in g.slots where !slot.rect.isNull {
                if slot.rect.minY < -0.01 || slot.rect.maxY > height + 0.01 {
                    Issue.record("柱子出了槽位：marked=\(marked) 槽高 \(height) 柱 \(slot.rect)")
                }
            }
            // 正值那几根都是地板柱，坐在零线上；那笔大退款仍是整排最长的一根。
            #expect(abs(g.slots[0].rect.height - Self.floorHeight) < 0.001)
            #expect(g.slots[1].rect.height > Self.band)
        }
    }

    // MARK: ④ 横向

    @Test("根数 × 槽宽 × 倍率扫一遍：柱比缝宽、封顶、贴右缘、整像素；扫描范围内每一格都画得出来")
    func horizontalSweepHoldsEverywhere() {
        for scale in [CGFloat(2), 3] {
            for count in 2...12 {
                for width in stride(from: CGFloat(110), through: 236, by: 3.7) {
                    let rect = CGRect(x: 0, y: 0, width: width, height: 132)
                    let g = Self.geometry(Array(repeating: 10, count: count), in: rect, scale: scale)
                    guard g.slots.count == count else {
                        Issue.record("这一格本该画得出来：n=\(count) w=\(width) @\(scale)x")
                        continue
                    }
                    let first = g.slots[0].rect, last = g.slots[count - 1].rect
                    let pitch = g.slots[1].rect.minX - first.minX
                    let gap = pitch - first.width
                    if first.width <= gap {
                        Issue.record("柱不比缝宽：n=\(count) w=\(width) @\(scale)x 柱 \(first.width) 缝 \(gap)")
                    }
                    if first.width > WidgetSpanBarsSpec.maxBar + 0.001 || pitch > WidgetSpanBarsSpec.maxPitch + 0.001 {
                        Issue.record("封顶失守：n=\(count) w=\(width) 柱 \(first.width) 柱距 \(pitch)")
                    }
                    if last.maxX > rect.maxX + 0.001 || rect.maxX - last.maxX >= 1 / scale + 0.001 {
                        Issue.record("最右一根没贴右缘：n=\(count) w=\(width) maxX \(last.maxX)")
                    }
                    if first.minX < -0.001 {
                        Issue.record("最左一根溢出槽位：n=\(count) w=\(width) minX \(first.minX)")
                    }
                    let edges = [first.minX, first.maxX, last.minX, last.maxX, g.spanMinX, g.spanMaxX, g.zeroY]
                    if !edges.allSatisfy({ Self.isOnPixelGrid($0, scale: scale) }) {
                        Issue.record("有边不在整像素上：n=\(count) w=\(width) @\(scale)x \(edges)")
                    }
                    #expect(abs(g.spanMinX - first.minX) < 0.001)
                    #expect(abs(g.spanMaxX - last.maxX) < 0.001)
                }
            }
        }
    }

    @Test("柱距真的是「放得下的最大整数像素」—— 与穷举对拍（按天 7 根 × 中等槽宽是第一版栽的那一格）")
    func pitchIsTheTrueMaximum() {
        let scale: CGFloat = 3
        let maxPitchPx = Int((WidgetSpanBarsSpec.maxPitch * scale).rounded())
        let maxBarPx = Int((WidgetSpanBarsSpec.maxBar * scale).rounded())
        func barPx(_ pitch: Int) -> Int {
            min(maxBarPx, max(1, Int((CGFloat(pitch) * WidgetSpanBarsSpec.barShare).rounded())))
        }
        for count in [2, 7, 12] {
            for widthPx in stride(from: 240, through: 700, by: 1) {
                let rect = CGRect(x: 0, y: 0, width: CGFloat(widthPx) / scale, height: 132)
                let g = Self.geometry(Array(repeating: 10, count: count), in: rect, scale: scale)
                guard g.slots.count == count else { continue }   // 画不下那几格由「窄到画不下」那条管
                let pitch = Int(((g.slots[1].rect.minX - g.slots[0].rect.minX) * scale).rounded())
                let best = (1...maxPitchPx).last { (count - 1) * $0 + barPx($0) <= widthPx } ?? 0
                if pitch != best {
                    Issue.record("柱距不是最大值：n=\(count) 槽 \(widthPx)px 得 \(pitch)px，穷举 \(best)px")
                }
            }
        }
    }

    @Test("按天七根整排收窄贴右：「现在」那根与按月档同一个位置")
    func dailyGroupNarrowsButNowStaysPut() {
        let monthly = Self.geometry(Self.monthly)
        let daily = Self.geometry([21, 8, 50, 0, 32, 12, 104])
        #expect(abs(daily.slots[6].rect.maxX - monthly.slots[11].rect.maxX) < 0.001)
        #expect(daily.spanMinX > monthly.spanMinX)
        #expect(abs(daily.slots[6].rect.width - WidgetSpanBarsSpec.maxBar) < 0.001)
    }

    @Test("窄到柱宽不足 minBar：整排不画（不画半排、不画细丝）")
    func tooNarrowDrawsNothing() {
        // 12 根 × 40pt 槽：算出来柱宽 2pt < `minBar` ⇒ 不画；60pt 槽柱宽正好 3pt ⇒ 画。
        #expect(Self.geometry(Self.monthly, in: CGRect(x: 0, y: 0, width: 40, height: 132)).slots.isEmpty)
        #expect(Self.geometry(Self.monthly, in: CGRect(x: 0, y: 0, width: 60, height: 132)).slots.count == 12)
        #expect(Self.geometry([], in: Self.slot).slots.isEmpty)
        #expect(Self.geometry(Self.monthly, in: .zero).slots.isEmpty)
    }

    /// B047（2026-10-13）：widget 侧 `ApproxMarkedBars` 拿 `minimumWidth` 决定头顶那枚 `≈` 画不画 ——
    /// 它必须与几何「画不画得出柱子」**逐像素同一个门槛**，否则就回到「只剩一枚悬空的 ≈」或「柱子没带 ≈」。
    /// 步长取八分之一个物理像素：门槛落在「整像素 − 0.01px」上，最近的扫描点在它上方 0.01px、下方 0.115px
    /// （都比 Double 的舍入误差大十几个数量级）⇒ 判定不靠浮点运气。
    @Test("minimumWidth 与几何同一个门槛：槽宽 ≥ 门槛 ⇔ 画得出整排（根数 1…12 × @2x / @3x × 0…120pt）")
    func minimumWidthIsTheGeometryThreshold() {
        for scale in [CGFloat(2), 3] {
            for count in 1...12 {
                let threshold = WidgetSpanBarsGeometry.minimumWidth(count: count, scale: scale)
                guard threshold.isFinite, threshold > 0 else {
                    Issue.record("门槛不是有限正数：n=\(count) @\(scale)x 得 \(threshold)")
                    continue
                }
                let steps = Int((120 * scale * 8).rounded())
                for k in 0...steps {
                    let width = CGFloat(k) / (scale * 8)
                    let g = Self.geometry(Array(repeating: 10, count: count),
                                          in: CGRect(x: 0, y: 0, width: width, height: 132), scale: scale)
                    if g.slots.isEmpty != (width < threshold) {
                        Issue.record("门槛与几何不一致：n=\(count) @\(scale)x 槽 \(width)pt 门槛 \(threshold)pt 画出 \(g.slots.count) 根")
                    }
                }
            }
        }
        // 12 根钉死（`WidgetSpanBarsSpec.minBar` 碑上那个 58pt）：@3x 174px、@2x 116px，各减 0.01px。
        #expect(abs(WidgetSpanBarsGeometry.minimumWidth(count: 12, scale: 3) - (174 - 0.01) / 3) < 1e-9)
        #expect(abs(WidgetSpanBarsGeometry.minimumWidth(count: 12, scale: 2) - (116 - 0.01) / 2) < 1e-9)
        // 按天 7 根：@3x 6 × 15 + 9 = 99px。
        #expect(abs(WidgetSpanBarsGeometry.minimumWidth(count: 7, scale: 3) - (99 - 0.01) / 3) < 1e-9)
        // 画不出任何东西的入参 ⇒ 门槛无穷大（`init` 在这两种入参下一根都不画）。
        #expect(WidgetSpanBarsGeometry.minimumWidth(count: 0, scale: 3) == .infinity)
        #expect(WidgetSpanBarsGeometry.minimumWidth(count: 12, scale: 0) == .infinity)
        // 倍率读成 0 时两处都按 @3x 算（`SpanBars` 与 `ApproxMarkedBars` 共用这一句）。
        #expect(WidgetSpanBarsGeometry.effectiveScale(0) == 3)
        #expect(WidgetSpanBarsGeometry.effectiveScale(2) == 2)
    }

    // MARK: ⑤ 纵向

    @Test("槽高 × 带不带 ≈ × 倍率扫一遍：柱子不探出槽位（容差 0.01pt）")
    func verticalSweepNeverLeavesTheFrame() {
        var values = Self.monthly
        values[3] = -900
        let sets: [[Double]] = [values, [1, -1000, 0.5, 3, 0, 0, 2], [-10, -20, -5], Self.monthly]
        for scale in [CGFloat(2), 3] {
            for marked in [false, true] {
                for height in stride(from: CGFloat(28.8), through: 132, by: 0.37) {
                    let rect = CGRect(x: 0, y: 0, width: 213, height: height)
                    for set in sets {
                        let g = Self.geometry(set, in: rect, scale: scale, marked: marked)
                        for slot in g.slots where !slot.rect.isNull {
                            if slot.rect.minY < -0.01 || slot.rect.maxY > height + 0.01 {
                                Issue.record("柱子探出槽位：@\(scale)x marked=\(marked) 槽高 \(height) 柱 \(slot.rect)")
                            }
                        }
                    }
                }
            }
        }
    }

    @Test("零基线按屏幕倍率落到整像素")
    func hairlineSnapsToWholePixels() {
        #expect(abs(Self.geometry(Self.monthly, scale: 3).hairline - 2.0 / 3) < 0.001)
        #expect(abs(Self.geometry(Self.monthly, scale: 2).hairline - 0.5) < 0.001)
        #expect(abs(Self.geometry(Self.monthly, scale: 1).hairline - 1) < 0.001)
    }
}
