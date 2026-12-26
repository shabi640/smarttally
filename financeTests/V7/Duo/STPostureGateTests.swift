//
//  STPostureGateTests.swift
//  financeTests · iPhone Duo 适配 第 ③ 轮 · 探针的闸 `STPostureGate.shouldInstall`（纯函数）
//
//  闸只管「要不要装姿态探针」（契约 §13.13）：`barEdge != .unspecified || horizontalSizeClass != .compact` 就装；
//  只有明确读到「compact 且没有竖条」才不装，尺寸类别还没定（unspecified）也算装。
//  下面的读数里，`(unspecified, compact)` 是 2026-12-10 在三台普通 iPhone 模拟器（17 Pro / 16 / SE）上实测的场景特征，
//  `(trailing, compact)` 是 iPhone Duo 合着（外屏）的实测（四台各 1 + 5 趟冷启动，24 趟一致）；
//  `(unspecified, regular)`、`(leading, compact)` 和尺寸类别还没定的是其余姿态 / 未定状态的推断值（打开的大屏横 / 竖没有量过，见契约 §13.11），这里只钉判据本身。
//  安装器接上闸之后的行为（手机上不建窗口、折叠屏上照旧建）在 `DuoShellProbeGateTests`。
//

import Testing
import UIKit
@testable import finance

@Suite("D4 · 探针的闸（纯函数）")
struct STPostureGateTests {

    @Test("手机：竖条 unspecified + compact ⇒ 不装")
    func phoneDoesNotInstall() {
        #expect(STPostureGate.shouldInstall(barEdge: .unspecified, horizontalSizeClass: .compact) == false)
        #expect(STPostureGate.shouldInstall(.phone) == false)
    }

    @Test("有竖条（外屏 trailing、分屏 leading / trailing）+ compact ⇒ 装")
    func barEdgeInstalls() {
        #expect(STPostureGate.shouldInstall(barEdge: .trailing, horizontalSizeClass: .compact))
        #expect(STPostureGate.shouldInstall(barEdge: .leading, horizontalSizeClass: .compact))
        #expect(STPostureGate.shouldInstall(barEdge: .other, horizontalSizeClass: .compact), "系统以后加的边也不是 unspecified")
    }

    @Test("没有竖条但横向是 regular（内屏竖着）⇒ 装")
    func regularInstalls() {
        #expect(STPostureGate.shouldInstall(barEdge: .unspecified, horizontalSizeClass: .regular))
        #expect(STPostureGate.shouldInstall(barEdge: .trailing, horizontalSizeClass: .regular))
    }

    @Test("尺寸类别还没定（unspecified）⇒ 装（宁可装 = 今天的行为）")
    func unspecifiedSizeClassInstalls() {
        #expect(STPostureGate.shouldInstall(barEdge: .unspecified, horizontalSizeClass: .unspecified))
        #expect(STPostureGate.shouldInstall(barEdge: .trailing, horizontalSizeClass: .unspecified))
    }

    @Test("`STPostureGateReading.phone` 就是实测的手机那一组")
    func phoneReadingIsTheMeasuredOne() {
        #expect(STPostureGateReading.phone == STPostureGateReading(barEdge: .unspecified, horizontalSizeClass: .compact))
    }
}
