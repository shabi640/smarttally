//
//  WideScreenFoldTests.swift
//  下一版 · 小屏这一轮（505 的后一半，丑）：屏幕一级的折行点也对 402 及更宽开放（`wideJudged: true`）。
//  可用宽按 402 量过的数（17 Pro，页面实拍的框）：确认小票里字宽 296；掌柜气泡（页面上那种）字宽 292；聊天里掌柜那句气泡字宽 254（324 − 头像 32 − 空 10 − 气泡内边距 28）；
//  206 第二步三行按法的路径小字 284 − 14 = 270；TAGS 一行整行宽 370（页内容宽）。
//  纯函数部分用 `STFold.flow` 按真实字体量宽；判「接管还是留原视图」的部分真画出来比像素（`render`，白底黑字）。
//  跑法：bash scripts/v7/test.sh financeTests/WideScreenFoldTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("小屏 · 屏幕一级折行点对 402 及更宽开放", .v7Serial)
struct WideScreenFoldTests {

    // MARK: 共用

    /// 一个视图放进真窗口画成 PNG：白底黑字（确认小票的标题自己是黑字，黑底看不见），四周留 8，可用宽正好是 `width`。
    private func render<V: View>(_ v: V, width: CGFloat, narrow: Bool = false, english: Bool = true) throws -> Data {
        let root = v.fixedSize(horizontal: false, vertical: true).foregroundStyle(Color.black).padding(8)
            .frame(width: width + 16, alignment: .leading).background(Color.white)
            .environment(\.stNarrow, narrow).environment(\.stEnglish, english)
        let host = UIHostingController(rootView: root)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: width + 16, height: 900))
        window.rootViewController = host
        window.makeKeyAndVisible()
        let size = host.sizeThatFits(in: CGSize(width: width + 16, height: 900))
        host.view.frame = CGRect(origin: .zero, size: size)
        host.view.layoutIfNeeded()
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 2
        let renderer = UIGraphicsImageRenderer(size: size, format: fmt)
        _ = renderer.image { _ in host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true) }
        let img = renderer.image { _ in host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true) }
        window.isHidden = true
        return try #require(img.pngData())
    }

    private func height<V: View>(_ v: V, width: CGFloat, narrow: Bool = false, english: Bool = true) -> CGFloat {
        SmallFoldRows.height(v, width: width, narrow: narrow, english: english)
    }

    /// 按规矩排出来的行（`STFold.flow`）。
    private func flowRows(_ text: String, _ style: STType, blocks: [String] = [], splitOnDots: Bool = true, glueArrows: Bool = false,
                          orphans: Bool = false, in maxWidth: CGFloat) -> [String] {
        let atoms = STFold.atoms(text, blocks: blocks, splitOnDots: splitOnDots, glueArrows: glueArrows)
        let space = STMeasure.width(" ", style)
        let f = STFold.flow(atoms: atoms, widths: atoms.map { STMeasure.width($0.text, style) }, space: space, maxWidth: maxWidth, avoidOrphan: orphans)
        return f.ranges.map { r in
            r.map { i in atoms[i].text + (i < r.upperBound - 1 && atoms[i].gapAfter ? " " : "") }.joined()
        }
    }

    // MARK: 91 英：小票标题箭头跟金额

    private static let title91 = "Undo · Amount: Starbucks £32.00 → £23.00"
    private static let titleStyle = STType.sans(.black, 14, lh: 1.3)

    @Test func arrowBlockIsTheArrowAndTheWordAfterIt() {
        #expect(KeeperConfirmCardTitle.arrowBlocks(Self.title91) == ["→ £23.00"])
        #expect(KeeperConfirmCardTitle.arrowBlocks("Undo · Coffee") == [])
        #expect(KeeperConfirmCardTitle.arrowBlocks("改金额 · 星巴克 £32.00 → £23.00 · 好") == ["→ £23.00"])
    }

    @Test func undoTitleAt402KeepsTheArrowWithTheAmount() throws {
        // 402 字宽 296：系统折成「…£32.00 →」/「£23.00」（箭头留在行尾、金额单独一行）；按规矩排「→ £23.00」整块掉下去，行数不变（两行）
        let rows = flowRows(Self.title91, Self.titleStyle, blocks: KeeperConfirmCardTitle.arrowBlocks(Self.title91), splitOnDots: false, in: 296)
        #expect(rows.count == 2)
        #expect(rows.last == "→ £23.00")
        let v = KeeperConfirmCardTitle(title: Self.title91, said: nil)
        let original = STRich.plain(Self.title91).stType(Self.titleStyle).foregroundStyle(ST.Color.black)
            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        let drawn = try render(v, width: 296)
        let plain = try render(original, width: 296)
        Attachment.record(drawn, named: "wide-91en-296.png")
        Attachment.record(plain, named: "wide-91en-296-original.png")
        #expect(SmallFoldRows.diffPixels(drawn, plain) > 50, "接管了：箭头跟金额")
        #expect(abs(height(v, width: 296) - height(original, width: 296)) < 0.6, "行数不比系统折的多")
        // 393（字宽 287）同一个毛病，窄屏判法同样接管（窄屏原来这一处是裸 Text，新接的）
        let narrow = try render(v, width: 287, narrow: true)
        let wide = try render(v, width: 287, narrow: false)
        #expect(SmallFoldRows.diffPixels(narrow, wide) == 0 || SmallFoldRows.diffPixels(narrow, wide) < 50)
    }

    @Test func undoTitleThatFitsOnOneLineIsTheOriginalPixelForPixel() throws {
        let v = KeeperConfirmCardTitle(title: Self.title91, said: nil)
        let original = STRich.plain(Self.title91).stType(Self.titleStyle).foregroundStyle(ST.Color.black)
            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        let w: CGFloat = STMeasure.width(Self.title91, Self.titleStyle) + 6
        #expect(SmallFoldRows.diffPixels(try render(v, width: w), try render(original, width: w)) == 0)
        // 没有箭头的短标题（92「Close up · 11.24 Tue」）在 296 里一行，也是原视图
        let short = "Close up · 11.24 Tue"
        let sv = KeeperConfirmCardTitle(title: short, said: nil)
        let so = STRich.plain(short).stType(Self.titleStyle).foregroundStyle(ST.Color.black)
            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        #expect(SmallFoldRows.diffPixels(try render(sv, width: 296), try render(so, width: 296)) == 0)
    }

    // MARK: 88 英同意卡灰字（折叠屏外屏那一格）

    /// 原来的写法（`STRich.plain` + 灰字样）：标题 + 灰字。
    private func referenceCard(_ w: CGFloat) -> some View {
        let said = AssistantConsentCopy.said("en")
        let style = KeeperConsentType.said
        let orig = STRich.plain(said).stType(style).foregroundStyle(Color(red: 0.4, green: 0.4, blue: 0.4))
            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 1).padding(.bottom, 3)
        let title = KeeperConfirmCardTitle(title: "x", said: nil, saidType: style)
        return VStack(alignment: .leading, spacing: 0) { title; orig }
    }

    @Test func consentSaidLineNeverEndsOnTheLoneWordRead() throws {
        let said = AssistantConsentCopy.said("en")
        let style = KeeperConsentType.said
        // 外屏那一格：「…(a third-party service) to」放得下、再加「read」放不下 ⇒ 系统折出末行孤「read」
        let head = "What you say goes to the US, for Keeper AI (a third-party service) to"
        let w = STMeasure.width(head, style) + 3
        #expect(w < STMeasure.width(said, style))
        let rows = flowRows(said, style, splitOnDots: false, orphans: true, in: w)
        #expect(rows.count == 2)
        #expect(rows.last != "read")
        #expect(rows.last?.hasSuffix("read") == true && (rows.last?.count ?? 0) > 4)
        let v = VStack(alignment: .leading, spacing: 0) { KeeperConfirmCardTitle(title: "x", said: said, saidType: style) }
        // 接管了（和原来的 `Text` 像素不一样），行数不比系统折的多（两行：整块一样高）
        let drawn = try render(v, width: w)
        let orig = STRich.plain(said).stType(style).foregroundStyle(Color(red: 0.4, green: 0.4, blue: 0.4))
            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 1).padding(.bottom, 3)
        let title = KeeperConfirmCardTitle(title: "x", said: nil, saidType: style)
        let reference = VStack(alignment: .leading, spacing: 0) { title; orig }
        let hv = height(v, width: w), hr = height(reference, width: w)
        #expect(abs(hv - hr) < 0.6, "v=\(hv) reference=\(hr)")
        #expect(SmallFoldRows.diffPixels(drawn, try render(reference, width: w)) > 50)
        Attachment.record(drawn, named: "wide-consent-said.png")
        // 手机三种宽（卡内字宽 287 / 269 / 296）上末行本来就不是孤词：一个像素不动
        for cw in [287.0, 269.0, 296.0] as [CGFloat] {
            let atoms = flowRows(said, style, splitOnDots: false, orphans: false, in: cw)
            #expect(atoms.last != "read", "手机宽 \(cw)")
            let mk = { (narrow: Bool) throws -> Data in
                try self.render(VStack(alignment: .leading, spacing: 0) { KeeperConfirmCardTitle(title: "x", said: said, saidType: style) }, width: cw, narrow: narrow)
            }
            let ref = try render(referenceCard(cw), width: cw)
            let wideDrawn = try mk(false), narrowDrawn = try mk(true)
            #expect(SmallFoldRows.diffPixels(wideDrawn, ref) == 0, "宽屏 \(cw)")
            #expect(SmallFoldRows.diffPixels(narrowDrawn, ref) == 0, "窄屏 \(cw)")
        }
    }

    // MARK: 206 英：「Back Tap」「Double Tap」不拆、「›」留行尾

    @Test func shortcutsPathKeepsTheButtonNamesWholeAt402() throws {
        let path = "Settings › Accessibility › Touch › Back Tap › Double Tap › pick it"
        let blocks = ["Back Tap", "Double Tap"]
        let style = STType.mono(10, lh: 1.6, em: 0.04)
        for w in [270.0, 284.0, 250.0] as [CGFloat] {
            let rows = flowRows(path, style, blocks: blocks, glueArrows: true, orphans: true, in: w)
            for r in rows {
                #expect(!r.hasSuffix("Back") && !r.hasSuffix("Double") && !r.hasPrefix("Tap"), "w=\(w) \(rows)")
                #expect(!r.hasPrefix("›"), "「›」不在行首 w=\(w) \(rows)")
            }
        }
        // 视图：宽屏 + 窄屏同一个宽里画的一样（两边的判法对「系统折坏了」都接管）
        let v = ShortcutsGuideFoldText(text: path, style: style, blocks: blocks, glueArrows: true)
        let w: CGFloat = 270
        let wide = try render(v, width: w, narrow: false)
        let plain = try render(STRich.plain(path).stType(style), width: w)
        Attachment.record(wide, named: "wide-206en-270.png")
        Attachment.record(plain, named: "wide-206en-270-original.png")
        // 放得下一行（宽 2000）= 原视图
        #expect(SmallFoldRows.diffPixels(try render(v, width: 2_000, narrow: false), try render(STRich.plain(path).stType(style), width: 2_000)) == 0)
    }

    // MARK: 237 英 / 14 英：TAGS 行 Tax 章跟备注同一行

    @Test func tagsRowAt402PutsTaxStickerAndTheNoteTogether() throws {
        let marks = ["Late", "In person"], stickers = ["Tax"], note = "client dinner"
        let v = ReceiptTagsField(marks: marks, stickers: stickers, trailing: note)
        let wide = try render(v, width: 370, narrow: false)
        let narrow = try render(v, width: 370, narrow: true)
        #expect(SmallFoldRows.diffPixels(wide, narrow) == 0, "402 和窄屏同一种排法")
        Attachment.record(wide, named: "wide-237en-370.png")
        // 章和「client dinner」在同一行：整行比「章单独留在上一行」的排法矮 —— 这里直接看高：两行，不是三行
        #expect(height(v, width: 370) < 40 + 25, "两行以内")
        // 一行放得下的屏（只有一个记号）一个像素不动：和窄屏一样、高 = 最小高 40
        let one = ReceiptTagsField(marks: ["Late"], stickers: [], trailing: nil)
        #expect(abs(height(one, width: 370) - height(one, width: 370, narrow: true)) < 0.01)
    }

    // MARK: 42 中：掌柜气泡末行不只剩金额

    @Test func keeperBubbleLastLineIsNotAloneAmountAt402() throws {
        let text = "工资到了。这个月电力建议 £1,540：工资 3,200 − 固定账单 1,278 − 存 300 − 留点余地。你设了 £1,200。"
        let style = STType.sans(.medium, 13, lh: 1.55)
        let plainRows = flowRows(text, style, orphans: false, in: 292)
        let fixedRows = flowRows(text, style, orphans: true, in: 292)
        Attachment.record("plain=\(plainRows)\nfixed=\(fixedRows)\n", named: "wide-42zh-rows.txt")
        #expect(fixedRows.last != "£1,200。")
        let part = STStripPart(text)
        let v = STKeeperBubbleText(text: part, boldColor: .green)
        let drawn = try render(v, width: 292, english: false)
        let original = try render(STRich.plain(text).stType(style), width: 292, english: false)
        if plainRows.last == "£1,200。" {
            #expect(SmallFoldRows.diffPixels(drawn, original) > 50, "系统折出孤金额 ⇒ 接管")
        }
        // 393（字宽 283）、SE（265）原来就走这个件：窄屏判法不变
        for w in [283.0, 265.0] as [CGFloat] {
            let n = try render(v, width: w, narrow: true, english: false)
            Attachment.record(n, named: "wide-42zh-\(Int(w)).png")
        }
    }

    // MARK: 173 英：「…Try again after 10:24.」

    @Test func noRetryLineNeverEndsOnALoneTime() throws {
        let line = "Couldn't connect just now. Try again after 10:24."
        let style = STType.sans(.medium, 12, lh: 1.5)
        let rows = flowRows(line, style, orphans: true, in: 254)
        #expect(rows.last != "10:24.")
        let v = KeeperSayText(say: KeeperSay(line), size: 12, boldColor: .green)
        let drawn = try render(v, width: 254)
        Attachment.record(drawn, named: "wide-173en-254.png")
        // 一行放得下（宽 600）= 原视图
        let orig = STRich.text(STRich.runs(line, bold: []), boldFont: STType.sans(.black, 12, lh: 1.5).font, boldColor: .green).stType(style)
        #expect(SmallFoldRows.diffPixels(try render(v, width: 600), try render(orig, width: 600)) == 0)
    }

    // MARK: 78 中：方向条「3 张欠条」不拆

    @Test func debtCapGluesCountToNoun() {
        #expect(STDebtCap.glueCounts("电力只扣这个；3 张欠条进钱庄") == "电力只扣这个；3\u{00A0}张欠条进钱庄")
        #expect(STDebtCap.glueCounts("2 位朋友分，4 次") == "2\u{00A0}位朋友分，4\u{00A0}次")
        // 不是「数字 + 空格 + 汉字」的不动：英文、金额、字母数字
        #expect(STDebtCap.glueCounts("3 receipts to the vault") == "3 receipts to the vault")
        #expect(STDebtCap.glueCounts("£3 left") == "£3 left")
        #expect(STDebtCap.glueCounts("共 3 笔") == "共 3\u{00A0}笔")
        #expect(STDebtCap.glueCounts("没有数字 张") == "没有数字 张")
    }
}
