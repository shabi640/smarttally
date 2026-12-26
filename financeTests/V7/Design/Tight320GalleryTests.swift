//
//  Tight320GalleryTests.swift
//  题 619 A · 岔路 3：放大显示的 320 上，小组件介绍页的样张整组缩小。
//  跑法：bash scripts/v7/test.sh financeTests/Tight320GalleryTests
//

import Testing
import SwiftUI
@testable import finance

@MainActor
@Suite("放大显示的 320 · 小组件样张缩小（题 619 A 岔路 3）")
struct Tight320GalleryTests {

    @Test func bothGroupsShrinkToTheColumnAndNeverGrow() {
        #expect(WGGallery.gridWidth == 338 && WGGallery.lockRowWidth == 322)
        #expect(abs(WGGallery.gridWidth * WGGallery.shrink(natural: WGGallery.gridWidth) - 288) < 0.01)
        #expect(abs(WGGallery.lockRowWidth * WGGallery.shrink(natural: WGGallery.lockRowWidth) - 288) < 0.01)
        #expect(WGGallery.shrink(natural: 200) == 1)
        // 最小的两个触区缩完还大于 44
        #expect(158 * WGGallery.shrink(natural: WGGallery.gridWidth) > 44)
        #expect(64 * WGGallery.shrink(natural: WGGallery.lockRowWidth) > 44)
    }
}
