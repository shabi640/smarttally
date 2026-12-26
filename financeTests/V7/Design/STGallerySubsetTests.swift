//
//  STGallerySubsetTests.swift
//  v7 设计层 · 画廊完整性 + 只补渲改过的几节
//
//  ① 节 id 不能重复（PNG 按 id 命名，重复会互相覆盖 —— 出过一次：两组都叫 shops）。
//  ② 机器忙时只补渲几节：
//       TEST_RUNNER_ST_PROBE_ONLY=today,shopfronts bash scripts/v7/test.sh financeTests/STGallerySubsetTests
//     （xcodebuild 把 TEST_RUNNER_ 前缀的环境变量去掉前缀转给测试进程；没设就什么都不渲、直接过）。
//     全量 192+ 张仍是 STRenderProbeTests。输出同一个目录 /tmp/v7-design-probe/<节>-<dark|light>-<zh|en>.png。
//  语言靠设计层自己的 `ST.languageOverride` 切（不碰 AppLanguage 的存储，P0-A 合流前后都能编）。
//

import Testing
import Foundation
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("ST 画廊（完整性 / 补渲）", .serialized, .v7Serial)
struct STGallerySubsetTests {
    static let outDir = URL(fileURLWithPath: "/tmp/v7-design-probe")

    @Test func sectionIDsAreUnique() {
        let ids = STComponentGallery.sections.map(\.id)
        let dup = Dictionary(grouping: ids, by: { $0 }).filter { $0.value.count > 1 }.keys.sorted()
        #expect(dup.isEmpty, "画廊节 id 重复（PNG 会互相覆盖）：\(dup.joined(separator: ", "))")
    }

    @Test func renderOnlyListedSections() throws {
        guard let raw = ProcessInfo.processInfo.environment["ST_PROBE_ONLY"], !raw.isEmpty else { return }
        let only = Set(raw.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) })
        let known = Set(STComponentGallery.sections.map(\.id))
        #expect(only.isSubset(of: known), "有的节 id 不存在：\(only.subtracting(known).sorted().joined(separator: ", "))")
        try? FileManager.default.createDirectory(at: Self.outDir, withIntermediateDirectories: true)
        defer { ST.languageOverride = nil }
        var failed: [String] = []
        for en in [false, true] {
            ST.languageOverride = en
            // ⚠️ 节要在切完语言之后再取：画廊示例在取 sections 那一刻按当前语言定中 / 英文案（模拟器系统语言是 en-GB）
            let sections = STComponentGallery.sections.filter { only.contains($0.id) }
            for scheme in [ColorScheme.dark, .light] {
                for sec in sections {
                    let view = sec.render()
                        .frame(width: ST.M.mockupWidth)
                        .background(ST.Color.page)
                        .environment(\.colorScheme, scheme)
                        .environment(\.stEnglish, en)
                    let r = ImageRenderer(content: view)
                    r.scale = 2
                    let name = "\(sec.id)-\(scheme == .dark ? "dark" : "light")-\(en ? "en" : "zh").png"
                    guard let data = r.uiImage?.pngData() else { failed.append(name); continue }
                    do { try data.write(to: Self.outDir.appendingPathComponent(name)) } catch { failed.append(name) }
                }
            }
        }
        #expect(failed.isEmpty, "渲染失败：\(failed.joined(separator: ", "))")
    }
}
