//
//  PhotoPlaceholderRowTests.swift
//  financeTests · v7（1.1 · 题 460：英文「none yet · snap or pick one」那一行在窄屏上是截了还是折成两行）
//
//  模拟器没有相机，〔拍〕不摆，量不出真机上的折法；`PhotoAttachCamera.debugForceAvailable`（DEBUG 口子）让它摆出来。
//  这里把 A6 / C9 共用的 `PhotoAttachRow`（没有照片那一支：灰字 + 〔拍〕〔选〕）按 402 / 393 / SE 的内容宽画出来量行高、存图。
//  结论（2026-12-16 量）：没有〔拍〕时 402 上一行（只多 3.3，在 `STFieldFold.hairline` 里）；真机有〔拍〕时 402 / 393 / SE 都折成「none yet ·」/「snap or pick one」两行，**没有截**。
//
import SwiftUI
import Testing
import UIKit
@testable import finance

@Suite("1.1 · 英文 PHOTO 那一行（题 460）", .v7Serial)
@MainActor
struct PhotoPlaceholderRowTests {

    /// 屏宽 402 / 393 / SE（375）去掉左右各 16 的内容宽（同 `SmallNoteTests`）。
    static let widths: [(name: String, width: CGFloat)] = [("402", 370), ("393", 361), ("SE", 343)]

    private func row() -> some View {
        STFields(tight: true) {
            PhotoAttachRow(fileName: nil, valueText: "unused", lang: "en", onReplace: { _ in }, onRemove: {})
        }
    }

    /// 这一行排出来的自然高度（不画图，只量）。
    private func height(width: CGFloat) -> CGFloat {
        let host = UIHostingController(rootView: row().environment(\.stNarrow, width < 370).environment(\.stEnglish, true))
        return host.sizeThatFits(in: CGSize(width: width, height: 10_000)).height
    }

    @Test func englishPlaceholderRowFoldsWhenTheSnapTagIsThereAndIsNeverCut() throws {
        // 没有〔拍〕（模拟器的老样子）：402 上一行放得下（多 3.3，在 `STFieldFold.hairline` 里）。
        let oneLine = height(width: 370)
        PhotoAttachCamera.debugForceAvailable = true
        defer { PhotoAttachCamera.debugForceAvailable = false }
        // 真机有〔拍〕：右边多一颗钮，402 / 393 / SE 三档都放不下一行 ⇒ 折成两行（行变高），不是截成半个字。
        for (name, width) in Self.widths {
            let h = height(width: width)
            #expect(h > oneLine + 8, "\(name)：有〔拍〕时折成两行（一行 \(oneLine)，现在 \(h)）")
            let png = try #require(SmallFoldRows.render(row(), width: width, narrow: width < 370, english: true))
            Attachment.record(png, named: "photo-placeholder-en-\(name).png")
            if let dir = ProcessInfo.processInfo.environment["ST_SHOT_DIR"] {
                try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("A6-C9-PHOTO-en-\(name)-render.png"))
            }
        }
    }
}
