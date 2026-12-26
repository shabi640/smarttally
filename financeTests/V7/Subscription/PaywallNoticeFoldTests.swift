//
//  PaywallNoticeFoldTests.swift
//  financeTests · 订阅页钮上面那张纸条的正文（`PaywallNoticeView`）：「」括起来的钮名 / 路径名不拆开（总控加的一件，102 中 402 上「点「先不 / 订」。」）
//
//  正文走 `STPaperNoteText`（`STFoldText`，`blocks` = 正文里所有「…」整块、`avoidOrphan`、`hyphen: .whenSplit`、`wideJudged: true`）：
//  · 102 中（没订成，「…不想订，点「先不订」。」）402 上系统把钮名拆成「先不」/「订」：改成「…不想订，点」/「「先不订」。」，行数不变；
//  · 同一个视图画的别的纸条（等批准 / 连不上的四种 / 没找到，中英）在 402 上：系统折得合规的、一行放得下的，画得和原来（`STRich.text(…).stType(…)`）逐像素一样。
//  纸条正文宽：402 − 页边距 16 × 2 − 纸条里 20 + 15 = 335。
//  跑法：`bash scripts/v7/test.sh financeTests/PaywallNoticeFoldTests`
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
struct PaywallNoticeFoldTests {

    private static let style = STType.sans(.medium, 12, lh: 1.55)
    private static let boldFont = STType.sans(.black, 12, lh: 1.55).font

    private func quoted(_ text: String) -> [String] { PaywallCopy.quotedBlocks(text) }

    private func old(_ text: String) -> some View {
        STRich.text(STRich.runs(text, bold: []), boldFont: Self.boldFont).stType(Self.style).fixedSize(horizontal: false, vertical: true)
    }

    private func new(_ text: String) -> some View {
        STPaperNoteText(text: STStripPart(text), size: 12, blocks: quoted(text)).fixedSize(horizontal: false, vertical: true)
    }

    private static let notices: [(String, PaywallNotice)] = [
        ("failed", .failed(.unknown)), ("waiting", .waiting), ("offline-catalog", .offline(.catalog)), ("offline-purchase", .offline(.purchase)),
        ("offline-restore", .offline(.restore)), ("offline-redeem", .offline(.redeem)), ("notFound", .notFound),
    ]

    @Test("102 中 402：钮名「先不订」不拆开，折成「…不想订，点」/「「先不订」。」，行数和原来一样")
    func theButtonNameIsNotSplitOn402() throws {
        let text = PaywallCopy.notice(.failed(.unknown), "zh-Hans").text
        let width: CGFloat = 335
        let rows = SmallFoldRows.rows(text, Self.style, blocks: quoted(text), in: width, orphans: true)
        #expect(rows.count == 2, "\(rows)")
        #expect(rows.last == "「先不订」。", "\(rows)")
        let a = try #require(SmallFoldRows.render(old(text), width: width, narrow: false, english: false))
        let b = try #require(SmallFoldRows.render(new(text), width: width, narrow: false, english: false))
        #expect(SmallFoldRows.diffPixels(a, b) > 20, "402 上应该变（钮名不拆）")
        #expect(abs(SmallFoldRows.height(old(text), width: width, narrow: false, english: false)
                    - SmallFoldRows.height(new(text), width: width, narrow: false, english: false)) < 1.1, "行数不变")
    }

    /// 402 上变了的三张（都是英文、末行孤字：系统折成「…try」/「again.」，按规矩把前一个词带下去，行数不变）；别的都逐像素一样。
    private static let orphanFixed: Set<String> = ["offline-purchase/en", "offline-restore/en", "offline-redeem/en"]

    @Test("别的纸条（等批准 / 连不上四种 / 没找到，中英）402 上：只有末行孤字的三张英文变了（带下去一个词、行数不变），别的逐像素一样")
    func theOtherNoticesOn402() throws {
        var changed: Set<String> = []
        for (name, notice) in Self.notices {
            for lang in ["zh-Hans", "en"] {
                if name == "failed", lang == "zh-Hans" { continue }
                let text = PaywallCopy.notice(notice, lang).text
                let en = lang == "en"
                let a = try #require(SmallFoldRows.render(old(text), width: 335, narrow: false, english: en))
                let b = try #require(SmallFoldRows.render(new(text), width: 335, narrow: false, english: en))
                guard SmallFoldRows.diffPixels(a, b) != 0 else { continue }
                changed.insert("\(name)/\(lang)")
                let rows = SmallFoldRows.rows(text, Self.style, blocks: quoted(text), in: 335, orphans: true)
                #expect((rows.last ?? "").contains(" "), "\(name)/\(lang) 末行还是孤字：\(rows)")
                #expect(abs(SmallFoldRows.height(old(text), width: 335, narrow: false, english: en)
                            - SmallFoldRows.height(new(text), width: 335, narrow: false, english: en)) < 1.1, "\(name)/\(lang) 行数变了")
            }
        }
        #expect(changed == Self.orphanFixed, "变了的：\(changed.sorted())")
    }

    @Test("SE / 393 的窄屏：钮名「先不订」同样不拆（末行是整块）")
    func narrowScreensKeepTheButtonNameWhole() {
        let text = PaywallCopy.notice(.failed(.unknown), "zh-Hans").text
        for width in [CGFloat(308), 326] {
            let rows = SmallFoldRows.rows(text, Self.style, blocks: quoted(text), in: width, orphans: true)
            #expect(rows.joined().contains("「先不订」"), "\(width)：\(rows)")
            #expect(!rows.contains { $0.hasSuffix("「先不") || $0.hasSuffix("「先") }, "\(width)：\(rows)")
        }
    }
}
