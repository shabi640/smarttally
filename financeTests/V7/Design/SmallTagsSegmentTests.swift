//
//  SmallTagsSegmentTests.swift
//  小屏兼容档（compact-switch）X6 笔 2：小票页 TAGS 一行（`ReceiptTagsField`）窄屏上章和它后面那句报税备注是一段，章跟着备注走
//  （设计 compact-switch D/answers.md 2.6；DA §3 W1 / F1：237 英「Late · In person · [Tax]」/「client dinner」⇒「Late · In person ·」/「[Tax] client dinner」）。
//  可用宽 = 页内容宽（SE 343 / 393 上 361 / 402 上 370），行里的字 / 贴纸标签 / 键按真实视图量（`UIHostingController`）。
//  怎么看章在哪一行：荧光黄的「Tax」字（税 / 保那种黑底荧光黄小块里的字）是整行里唯一的荧光黄像素，量它的竖直位置（`limeRows`）。
//  跑法：bash scripts/v7/test.sh financeTests/SmallTagsSegmentTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("小屏 · TAGS 章和备注一段", .v7Serial)
struct SmallTagsSegmentTests {

    private func png(_ marks: [String], _ stickers: [String], _ trailing: String?, width: CGFloat, narrow: Bool, english: Bool = true) throws -> Data {
        try #require(SmallFoldRows.render(ReceiptTagsField(marks: marks, stickers: stickers, trailing: trailing),
                                          width: width, narrow: narrow, english: english))
    }

    /// 荧光黄像素的竖直范围（点；渲染比例 2）和整张图的高；没有荧光黄返回 nil。
    private func limeRows(_ data: Data) -> (top: CGFloat, bottom: CGFloat, height: CGFloat)? {
        guard let cg = UIImage(data: data)?.cgImage else { return nil }
        let w = cg.width, h = cg.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        ctx?.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        var top = Int.max, bottom = -1
        for y in 0..<h {
            for x in 0..<w {
                let i = (y * w + x) * 4
                if px[i] > 180, px[i + 1] > 225, px[i + 2] < 120 { top = min(top, y); bottom = max(bottom, y); break }
            }
        }
        guard bottom >= 0 else { return nil }
        return (CGFloat(top) / 2, CGFloat(bottom) / 2, CGFloat(h) / 2)
    }

    // MARK: 237 英

    @Test func taxStickerFollowsItsNoteToTheSecondLineOnNarrowScreens() throws {
        // 393（页内容宽 361）：旧排法「Late · In person · [Tax]」/「client dinner」，章留在第一行；新排法「Late · In person ·」/「[Tax] client dinner」
        let new = try png(["Late", "In person"], ["Tax"], "client dinner", width: 361, narrow: true)
        // 小屏这一轮起 402 及更宽（stNarrow = false）也这么排：同一个宽里两种环境值逐像素一样
        let old = try png(["Late", "In person"], ["Tax"], "client dinner", width: 361, narrow: false)
        #expect(SmallFoldRows.diffPixels(new, old) == 0)
        // 章在第二行（一行放得下的排法里章在第一行，比这一行的章高一整行）
        let oneLine = try png(["Late"], ["Tax"], "client dinner", width: 400, narrow: true)
        let n = try #require(limeRows(new)), o = try #require(limeRows(oneLine))
        Attachment.record("w=361 章 y=\(n.top)…\(n.bottom) 整高 \(n.height)；一行排法 章 y=\(o.top)…\(o.bottom) 整高 \(o.height)\n", named: "x6-237en-361.txt")
        #expect(n.top - o.top > 10, "章在第二行")
        #expect(n.height > o.height, "两行比一行高")
        // SE（343）：「Tax」本来就放不下第一行、在第二行和备注挨着 ⇒ 和 361 的章一样低
        let seNew = try png(["Late", "In person"], ["Tax"], "client dinner", width: 343, narrow: true)
        let seOld = try png(["Late", "In person"], ["Tax"], "client dinner", width: 343, narrow: false)
        #expect(SmallFoldRows.diffPixels(seNew, seOld) == 0)
        let a = try #require(limeRows(seNew))
        #expect(abs(a.top - n.top) < 0.6)
    }

    @Test func rowsThatDoNotNeedTheSegmentAreUnchanged() throws {
        let cases: [(marks: [String], stickers: [String], trailing: String?, width: CGFloat)] = [
            (["Late"], [], nil, 343),                           // 一行放得下
            (["Late", "In person"], ["Tax"], nil, 343),          // 没有备注：章还是一块
            (["Late", "In person"], [], nil, 343),               // 没有贴纸
            (["Late"], ["Tax"], "client dinner", 400),           // 宽得一行放得下
        ]
        for (i, c) in cases.enumerated() {
            let a = try png(c.marks, c.stickers, c.trailing, width: c.width, narrow: true)
            let b = try png(c.marks, c.stickers, c.trailing, width: c.width, narrow: false)
            #expect(SmallFoldRows.diffPixels(a, b) == 0, "case \(i)")
        }
    }

    @Test func wideScreensFoldTheSameWayAsNarrowOnes() throws {
        // 小屏这一轮（505）：402 及更宽（`stNarrow` = false）和窄屏同一种排法：放不下时章跟着备注走；两种环境值、两次渲染逐像素一样
        let wide = try png(["Late", "In person"], ["Tax"], "client dinner", width: 361, narrow: false)
        let again = try png(["Late", "In person"], ["Tax"], "client dinner", width: 361, narrow: false)
        #expect(SmallFoldRows.diffPixels(wide, again) == 0)
        let narrow = try png(["Late", "In person"], ["Tax"], "client dinner", width: 361, narrow: true)
        #expect(SmallFoldRows.diffPixels(wide, narrow) == 0)
    }

    @Test func aNoteLongerThanTheLineFoldsInsideItsOwnSegment() throws {
        // 备注自己比一行宽：这一段占满一行、备注在段里折；章仍和备注的第一行并排，一个字不截
        let note = "client dinner with the whole accounts team at the Soho place"
        let a = try png(["Late", "In person"], ["Tax"], note, width: 343, narrow: true)
        let r = try #require(limeRows(a))
        #expect(r.height > 75, "备注折成几行，整行长高")
    }

    // MARK: 中文

    @Test func chineseRowKeepsTheStickerWithItsNote() throws {
        let marks = ["补记", "线下"], note = "和客户吃饭"
        for w in [343.0, 361.0] as [CGFloat] {
            let new = try png(marks, ["税"], note, width: w, narrow: true, english: false)
            let old = try png(marks, ["税"], note, width: w, narrow: false, english: false)
            let n = try #require(limeRows(new)), o = try #require(limeRows(old))
            Attachment.record("w=\(w) 中文 窄屏 章 y=\(n.top)…\(n.bottom) 整高 \(n.height)；402 排法 章 y=\(o.top)…\(o.bottom) 整高 \(o.height)\n", named: "x6-237zh-\(Int(w)).txt")
            // 放得下一行时两种一样；放不下时章跟着备注
            if abs(n.height - 40 - 16) < 1 { #expect(SmallFoldRows.diffPixels(new, old) == 0) }
            #expect(n.height == o.height)
        }
    }
}
