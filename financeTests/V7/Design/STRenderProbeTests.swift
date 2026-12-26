//
//  STRenderProbeTests.swift
//  v7 设计层 · 渲染自检：把组件画廊按节渲成 PNG（402pt 宽、@2x），夜街 / 白天 × 中 / 英各一张，
//  写到 /tmp/v7-design-probe/<节>-<dark|light>-<zh|en>.png，和 design/v7-street/mockups/png(-en)/ 的稿图比对。
//  跑法：bash scripts/v7/test.sh financeTests/V7/Design
//

import Testing
import Foundation
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("ST 渲染自检", .serialized, .v7Serial)
struct STRenderProbeTests {
    static let outDir = URL(fileURLWithPath: "/tmp/v7-design-probe")

    @Test func renderGallerySections() throws {
        try? FileManager.default.createDirectory(at: Self.outDir, withIntermediateDirectories: true)
        // 语言跟系统走、不再存 UserDefaults（P0-A）；测试里用 AppLanguage.testOverride 切（总控 11-09 改）
        let saved = AppLanguage.testOverride
        defer { AppLanguage.testOverride = saved }
        var written: [String] = []
        var failed: [String] = []
        for en in [false, true] {
            // 画廊示例数据用 ST.t（读 AppLanguage.current）；组件内收缩读 \.stEnglish —— 两边一起切
            AppLanguage.testOverride = en ? "en" : "zh-Hans"
            for scheme in [ColorScheme.dark, .light] {
                for sec in STComponentGallery.sections {
                    let view = sec.render()
                        .frame(width: ST.M.mockupWidth)
                        .background(ST.Color.page)
                        .environment(\.colorScheme, scheme)
                        .environment(\.stEnglish, en)
                    let r = ImageRenderer(content: view)
                    r.scale = 2
                    let name = "\(sec.id)-\(scheme == .dark ? "dark" : "light")-\(en ? "en" : "zh").png"
                    guard let img = r.uiImage, let data = img.pngData() else { failed.append(name); continue }
                    do {
                        try data.write(to: Self.outDir.appendingPathComponent(name))
                        written.append(name)
                    } catch {
                        failed.append(name)
                    }
                }
            }
        }
        #expect(failed.isEmpty, "渲染失败：\(failed.joined(separator: ", "))")
        #expect(written.count == STComponentGallery.sections.count * 4)
        try? (written.joined(separator: "\n") + "\n").write(to: Self.outDir.appendingPathComponent("index.txt"), atomically: true, encoding: .utf8)
    }
}
