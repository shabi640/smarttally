//
//  SideClipTests.swift
//  下一版 · 小屏（辰）：§2 剪裁形状只裁左右（`STSideClip`）、字段行值右边放宽一丝（`STRightSlackClip`），纯函数测 path。
//  跑法：bash scripts/v7/test.sh financeTests/SideClipTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("字尾别被切（stClipLine / 字段行值）", .v7Serial)
struct SideClipTests {

    // MARK: ① 剪裁形状

    @Test func sideClipKeepsTheWidthAndOpensUpAndDown() {
        let rect = CGRect(x: 0, y: 0, width: 100, height: 12)
        let b = STSideClip().path(in: rect).boundingRect
        #expect(b.minX == 0 && b.width == 100, "左右就是视图的宽")
        #expect(b.minY <= -12 && b.maxY >= 24, "上下各放开一个视图高")
    }

    @Test func rightSlackClipOnlyWidensTheRightEdge() {
        let rect = CGRect(x: 0, y: 0, width: 100, height: 20)
        let b = STRightSlackClip(slack: STFieldFold.hairline).path(in: rect).boundingRect
        #expect(b.minX == 0 && b.minY == 0 && b.height == 20)
        #expect(b.maxX == 100 + STFieldFold.hairline)
    }

}
