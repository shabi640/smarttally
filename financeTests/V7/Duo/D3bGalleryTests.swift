//
//  D3bGalleryTests.swift
//  financeTests · iPhone Duo 适配 D3b（写手 A，第二段）· 画廊 Duo 四节的真尺寸示意
//
//  ① 四个示意视图（`duo-out` / `duo-right` / `duo-left` / `duo-stacked`，见 `STGallery+Duo.swift`）各按真尺寸渲一遍
//     （`ImageRenderer`，scale 2，夜街 / 白天 × 中 / 英，语言用 `ST.languageOverride` + `\.stEnglish` 两边一起切），
//     写到 `/tmp/v7-design-probe/d3b-<节 id>-<dark|light>-<zh|en>.png`（16 张）；图的像素尺寸 = 真尺寸 × 2。
//  ② 条上收到几颗钮（`overlayPreferenceValue(STRailToolsKey.self)` 收）：`duo-out` 1 颗（close）、`duo-right` 2 颗（back 在前、more）、
//     `duo-left` 0（掌柜格没有条，页眉的两颗钮留在原地）、`duo-stacked` 0。
//  ③ 画廊节 id 不重复：`STGallerySubsetTests.sectionIDsAreUnique` 已有，跑它即可；这里再钉一条「四节按顺序排在原有两节后面」。
//  ⚠️ `STPrintedOverlay` 的 Duo 支里有 ScrollView，ImageRenderer 画不出来，四节里都没放出票。
//

import Testing
import Foundation
import SwiftUI
import UIKit
@testable import finance

/// 接「条」那一头收到的工具（`overlayPreferenceValue` 里写进来）。
@MainActor
private final class GalleryToolBox {
    var tools: [STRailTool] = []
    func capture(_ t: [STRailTool]) { tools = t }
}

@MainActor
@Suite("D3b · 画廊 Duo 四节（真尺寸示意）", .serialized, .v7Serial)
struct D3bGalleryTests {

    static let outDir = URL(fileURLWithPath: "/tmp/v7-design-probe")

    /// 节 id → 真尺寸（pt）。每次现取，语言在调用前切好。
    private struct Diagram {
        let id: String
        let size: CGSize
        let view: () -> AnyView
    }

    private var diagrams: [Diagram] {
        [
            Diagram(id: "duo-out", size: STComponentGallery.duoOutSize) { AnyView(STComponentGallery.duoOutDiagram()) },
            Diagram(id: "duo-right", size: STComponentGallery.duoInnerSize) { AnyView(STComponentGallery.duoRightDiagram()) },
            Diagram(id: "duo-left", size: STComponentGallery.duoInnerSize) { AnyView(STComponentGallery.duoLeftDiagram()) },
            Diagram(id: "duo-stacked", size: STComponentGallery.duoStackedSize) { AnyView(STComponentGallery.duoStackedDiagram()) },
        ]
    }

    // MARK: ① 真尺寸渲 16 张

    @Test func rendersSixteenRealSizePictures() throws {
        try FileManager.default.createDirectory(at: Self.outDir, withIntermediateDirectories: true)
        defer { ST.languageOverride = nil }
        var written = 0
        for en in [false, true] {
            ST.languageOverride = en
            for scheme in [ColorScheme.dark, .light] {
                for d in diagrams {
                    let name = "d3b-\(d.id)-\(scheme == .dark ? "dark" : "light")-\(en ? "en" : "zh").png"
                    let view = d.view()
                        .frame(width: d.size.width, height: d.size.height, alignment: .topLeading)
                        .background(ST.Color.page)
                        .environment(\.colorScheme, scheme)
                        .environment(\.stEnglish, en)
                    let r = ImageRenderer(content: view)
                    r.scale = 2
                    guard let img = r.uiImage, let data = img.pngData() else { Issue.record("渲染失败：\(name)"); continue }
                    #expect(img.size.width * img.scale == d.size.width * 2, "宽 ≠ 真尺寸 × 2")
                    #expect(img.size.height * img.scale == d.size.height * 2, "高 ≠ 真尺寸 × 2")
                    try data.write(to: Self.outDir.appendingPathComponent(name))
                    written += 1
                }
            }
        }
        #expect(written == 16)
    }

    // MARK: ② 条上收到几颗钮

    private func tools(_ make: () -> AnyView) -> [STRailTool] {
        let box = GalleryToolBox()
        let host = make()
            .overlayPreferenceValue(STRailToolsKey.self) { tools in
                let _ = box.capture(tools)
                Color.clear
            }
        let r = ImageRenderer(content: host)
        r.scale = 1
        _ = r.uiImage
        return box.tools
    }

    @Test func outPaneEmitsCloseOnly() {
        defer { ST.languageOverride = nil }
        ST.languageOverride = false
        let got = tools { AnyView(STComponentGallery.duoOutDiagram()) }
        #expect(got.count == 1)
        guard let t = got.first else { return }
        #expect(t.id == "close")
        #expect(t.role == .close)
        #expect(t.icon == "x")
    }

    @Test func rightPaneEmitsBackThenMore() {
        defer { ST.languageOverride = nil }
        ST.languageOverride = false
        let got = tools { AnyView(STComponentGallery.duoRightDiagram()) }.stRailOrdered
        #expect(got.count == 2)
        guard got.count == 2 else { return }
        #expect(got[0].id == "back")
        #expect(got[0].role == .back)
        #expect(got[0].label == "街区")
        #expect(got[1].id == "more")
        #expect(got[1].role == .action)
        #expect(got[1].label == "更多")
    }

    @Test func leftAndStackedPanesEmitNothing() {
        defer { ST.languageOverride = nil }
        for en in [false, true] {
            ST.languageOverride = en
            #expect(tools { AnyView(STComponentGallery.duoLeftDiagram()) }.isEmpty, "掌柜格没有条，页眉的钮留在原地")
            #expect(tools { AnyView(STComponentGallery.duoStackedDiagram()) }.isEmpty, "竖着的上格没有条")
        }
    }

    // MARK: ③ 节的顺序

    @Test func duoSectionsFollowTheOriginalTwoInOrder() {
        let ids = STComponentGallery.duo.map(\.id)
        #expect(ids == ["duo-rail", "duo-shophead", "duo-out", "duo-right", "duo-left", "duo-stacked"])
        #expect(STComponentGallery.duo.allSatisfy { $0.bare })
    }
}
