//
//  SmallNoteTests.swift
//  小屏兼容档（compact-switch）件 7：页底说明（`STNote`，81 处调用）窄屏上 String 构造的、不带「 · 」的整句话接上折行：末行不留孤字（W2）、带连字符的词按系统实际断不断来判
//  （设计 DA §3 第一类 W2；调查员 I 的 A6：31 英「Search by place, … Telling the Keeper “Starbucks this month” does the」/「same.」⇒「…does」/「the same.」）。
//  带汉字 / 全角标点的串这一轮不接（折行件的模拟判不出系统中文的避头尾 / 末行不留单字，会把系统折得合规的重排成更糟的样子：56 中、125 中），窄屏也是原视图。
//  可用宽：页边距各 16 ⇒ 屏宽 − 32：SE 343 / 393 上 361 / 402 上 370（402 走不到窄屏这一支）；弹层里的 foot 同宽。字样 mono 10 / 1.6 / .04em。
//  「系统折得合规的一个像素不挪」：`STFoldText(avoidOrphan: true, hyphen: .whenSplit)` 先判系统折得合不合规 —— 合规留原视图，违规才接管；
//  排版部分（UIHostingController）按像素比；居中（弹层 foot）接管后每一行也居中。
//  跑法：bash scripts/v7/test.sh financeTests/SmallNoteTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("小屏 · 页底说明折行（件 7）", .v7Serial)
struct SmallNoteTests {

    private static let style = STType.mono(10, lh: 1.6, em: 0.04)
    private static let w393: CGFloat = 361
    private static let wSE: CGFloat = 343
    private static let w402: CGFloat = 370

    /// 31 英（SearchPage 底下那句，`L` 把弯引号换成直引号）。
    private let search = ST.straightQuotes("Search by place, note or amount; filter by shop, month or tag; receipts from closed shops still show up. Telling the Keeper “Starbucks this month” does the same.")
    private let searchZH = "搜店名、备注、金额，筛店、月份、标记；关掉的店的小票也搜得到。跟掌柜说「星巴克这个月」也一样。"
    /// 现在页面上的句子（2026-12-16 起「Coffee」，RULINGS 第 225 条）。上面两句是折行算法的**样本**：原来页面上那句，末行会留下孤词「same.」，留着当反例；页面上现在这句不再有孤词（下面 `theLiveSearchNote…` 钉着）。
    private let searchLive = ST.straightQuotes("Search by place, note or amount; filter by shop, month or tag; receipts from closed shops still show up. Telling the Keeper “Coffee this month” does the same.")
    /// 56 中页底（`OnboardingCopy.moneyNote`）：系统折成「…没有百分比，没有」/「「超支」。」（合规），模拟判不出 ⇒ 不接；125 中页底：系统留「£2.99。」孤在末行，折行件重排会拆开「每月」⇒ 不接。
    private let moneyZH = OnboardingCopy.moneyNote(lang: "zh-Hans")
    private let promoZH = "优惠码在 Apple 的弹层里兑换。优惠到期前 3 天提醒你一次，之后回到每月 £2.99。"
    private let foot = "To import a backup, use Settings › Restore from backup"
    private let dotted = "This month's power stays in £ · set it again to switch"
    private let hyphenated = "Which day does a late-night receipt count for?"

    private func rows(_ text: String, in w: CGFloat) -> [String] {
        SmallFoldRows.rows(text, Self.style, in: w, orphans: true)
    }

    private func isChinese(_ text: String) -> Bool { text.unicodeScalars.contains { $0.value >= 0x4E00 && $0.value <= 0x9FFF } }

    // MARK: 排出来的行（W2）

    @Test func theSearchNoteOn393KeepsMoreThanOneWordOnTheLastLine() {
        let r = rows(search, in: Self.w393)
        Attachment.record(r.joined(separator: "\n") + "\n", named: "x5-note-search-361.txt")
        #expect(r.last == "the same.", "末行不是孤词「same.」")
        #expect(r.joined(separator: " ") == search)
        // 每一行都放得进 361
        for line in r { #expect(STMeasure.width(line, Self.style) <= Self.w393 + 0.01) }
        // 对照：不开 avoidOrphan 的原排法末行就是孤词
        let plain = SmallFoldRows.rows(search, Self.style, in: Self.w393, orphans: false)
        #expect(plain.last == "same.")
    }

    @Test func theLiveSearchNoteNeverEndsOnALoneWord() {
        for w in [Self.w393, Self.wSE, Self.w402] {
            let r = rows(searchLive, in: w)
            #expect(r.joined(separator: " ") == searchLive, "w=\(w)")
            #expect(r.last?.contains(" ") == true, "末行不是孤词：w=\(w) \(r.last ?? "")")
        }
    }

    @Test func theSearchNoteOnSEAndOn402() {
        // SE（343）：末行本来就是「the same.」，402（370）：末行三个词以上
        #expect(rows(search, in: Self.wSE).last == "the same.")
        let wide = rows(search, in: Self.w402)
        Attachment.record(wide.joined(separator: "\n") + "\n", named: "x5-note-search-370.txt")
        #expect(wide.last != "same.")
    }

    @Test func theTaxboxNoteOn393DoesNotEndOnTheLoneWordNote() {
        // 65 英页底（`StickerCopy.taxboxNote`，被底部「Export」钮盖住、实拍上只看得见前两行）：393 上末行原来是孤词「note.」⇒「tax note.」；SE（343）系统折得合规
        let note = StickerCopy.taxboxNote("en")
        let r = rows(note, in: Self.w393)
        Attachment.record(r.joined(separator: "\n") + "\n", named: "x5-note-taxbox-361.txt")
        #expect(r.last == "tax note.")
        #expect(r.joined(separator: " ") == note)
        let plain = SmallFoldRows.rows(note, Self.style, in: Self.w393, orphans: false)
        #expect(plain.last == "note.")
        #expect(rows(note, in: Self.wSE).last != "note.")
    }

    // MARK: 真系统怎么折

    private func system(_ text: String, width: CGFloat) -> (lines: Int, width: CGFloat) {
        let host = UIHostingController(rootView: Text(verbatim: text).stType(Self.style))
        let size = host.sizeThatFits(in: CGSize(width: width, height: 10_000))
        return (Int((size.height / Self.style.lineBox).rounded()), size.width)
    }

    @Test func theSystemLeavesTheLoneWordOn393ButNotOnSE() {
        let atoms = STFold.atoms(search)
        let ws = atoms.map { STMeasure.width($0.text, Self.style) }
        let gap = STMeasure.width("a a", Self.style) - 2 * STMeasure.width("a", Self.style)
        let dot = STMeasure.width("·", Self.style)
        let cuts = STFold.hyphenCuts(atoms: atoms) { STMeasure.width($0, Self.style) }
        func keeps(_ w: CGFloat) -> Bool {
            let sys = system(search, width: w)
            Attachment.record("search @\(w): system lines=\(sys.lines) width=\(sys.width)\n", named: "x5-note-system-\(Int(w)).txt")
            return STFold.keepsNaturalWrap(atoms: atoms, widths: ws, space: gap, dotWidth: dot, maxWidth: w, avoidOrphan: true,
                                           measuredLines: sys.lines, measuredWidth: sys.width, hyphenCuts: cuts)
        }
        #expect(!keeps(Self.w393), "393：系统把「same.」单独留在末行 ⇒ 接管")
        #expect(keeps(Self.wSE), "SE：系统折成「…does」/「the same.」，合规 ⇒ 留原视图")
    }

    // MARK: 画出来的样子

    /// 改之前 `STNote.body` 的写法（原视图）。
    private func reference(_ s: String, center: Bool, color: Color = ST.Color.ink3) -> some View {
        Text(verbatim: s).stType(Self.style)
            .foregroundStyle(color)
            .multilineTextAlignment(center ? .center : .leading)
            .frame(maxWidth: .infinity, alignment: center ? .center : .leading)
    }

    /// 接管之后该画成的样子：一块一块摆，对齐照外面的 `multilineTextAlignment`。
    private func folded(_ s: String, center: Bool, color: Color = ST.Color.ink3) -> some View {
        STFoldLines(atoms: STFold.atoms(s), style: Self.style, label: s, avoidOrphan: true)
            .foregroundStyle(color)
            .multilineTextAlignment(center ? .center : .leading)
            .frame(maxWidth: .infinity, alignment: center ? .center : .leading)
    }

    private func render<V: View>(_ v: V, width: CGFloat, narrow: Bool = true, english: Bool = true) throws -> Data {
        try #require(SmallFoldRows.render(v, width: width, narrow: narrow, english: english))
    }

    @Test func aSystemWrapThatIsAlreadyCompliantKeepsTheOriginalViewPixelForPixel() throws {
        // 31 英在 SE（343）：系统折得合规 ⇒ 靠左、居中都和原视图逐像素相同
        for center in [false, true] {
            let narrow = try render(STNote(search, center: center), width: Self.wSE)
            let plain = try render(reference(search, center: center), width: Self.wSE)
            #expect(SmallFoldRows.diffPixels(narrow, plain) == 0, "center=\(center)")
        }
        // 弹层 foot 那种居中的一行（393 上一行放得下）：原视图
        let one = try render(STNote(foot, center: true), width: Self.w393)
        let oneRef = try render(reference(foot, center: true), width: Self.w393)
        #expect(SmallFoldRows.diffPixels(one, oneRef) == 0)
        // 中文几句：393 / SE 上系统折得合规或一行放得下 ⇒ 原视图
        for w in [Self.wSE, Self.w393] {
            let a = try render(STNote(searchZH), width: w, english: false)
            let b = try render(reference(searchZH, center: false), width: w, english: false)
            #expect(SmallFoldRows.diffPixels(a, b) == 0, "zh @\(w)")
        }
    }

    @Test func aLoneWordIsFixedOn393AndDrawnAsTheFoldedLines() throws {
        for center in [false, true] {
            let narrow = try render(STNote(search, center: center), width: Self.w393)
            let plain = try render(reference(search, center: center), width: Self.w393)
            let fold = try render(folded(search, center: center), width: Self.w393)
            #expect(SmallFoldRows.diffPixels(narrow, fold) == 0, "center=\(center)")
            #expect(SmallFoldRows.diffPixels(narrow, plain) > 20, "center=\(center)")
        }
    }

    /// 一张 PNG（@2x、四周各留 8）里倒数第 `fromBottom + 1` 行字（0 = 末行）的墨迹左右边界（点）。
    /// 从底往上数：`render` 把视图放在高 900 的窗口里，字贴着下沿（上面留空），所以不从顶数。
    private func inkBounds(_ png: Data, fromBottom: Int, width: CGFloat) -> (minX: CGFloat, maxX: CGFloat)? {
        guard let cg = UIImage(data: png)?.cgImage else { return nil }
        let w = cg.width, h = cg.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        ctx?.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        let scale = CGFloat(w) / (width + 16)
        let heightPt = CGFloat(h) / scale
        let bottom = Int((heightPt - 8 - CGFloat(fromBottom) * Self.style.lineBox) * scale)
        // 行盒上面 30% 不看：上一行的下伸部（g、y、引号）会伸进来
        let top = Int((heightPt - 8 - (CGFloat(fromBottom) + 0.7) * Self.style.lineBox) * scale)
        var lo = Int.max, hi = -1
        for y in max(0, top)..<min(h, bottom) {
            for x in 0..<w where max(px[(y * w + x) * 4], px[(y * w + x) * 4 + 1], px[(y * w + x) * 4 + 2]) > 100 {
                lo = min(lo, x); hi = max(hi, x)
            }
        }
        guard hi >= 0 else { return nil }
        return (CGFloat(lo) / scale, CGFloat(hi + 1) / scale)
    }

    @Test func theFoldedLinesFollowTheAlignmentOfTheNote() throws {
        let white = Color.white
        let centered = try render(STNote(search, center: true, color: white), width: Self.w393)
        let leading = try render(STNote(search, center: false, color: white), width: Self.w393)
        Attachment.record(centered, named: "x5-note-centered-361.png")
        Attachment.record(leading, named: "x5-note-leading-361.png")
        let c = try #require(inkBounds(centered, fromBottom: 0, width: Self.w393))
        let l = try #require(inkBounds(leading, fromBottom: 0, width: Self.w393))
        Attachment.record("last row: centered ink \(c.minX)…\(c.maxX), leading ink \(l.minX)…\(l.maxX)\n", named: "x5-note-align.txt")
        // 靠左：行首在左边距（8 + 字的左侧空白）；居中：墨迹中心在容器中心（宽 + 16）/ 2，差不到 2 点
        #expect(l.minX < 12, "靠左的末行从左边距起")
        #expect(abs((c.minX + c.maxX) / 2 - (Self.w393 + 16) / 2) < 2, "居中的末行墨迹居中")
        #expect(c.minX > l.minX + 20, "居中的末行比靠左的往右挪")
    }

    @Test func notesTheFoldDoesNotTouchStayTheOriginalView() throws {
        // 1) 带「 · 」的串这一轮不接：窄屏任何宽都是原视图
        for w in [150.0, Self.wSE, Self.w393] as [CGFloat] {
            let a = try render(STNote(dotted), width: w)
            let b = try render(reference(dotted, center: false), width: w)
            #expect(SmallFoldRows.diffPixels(a, b) == 0, "dotted @\(w)")
        }
        // 2) `init(text: Text)` 那种已经拼好的 Text 不接：393 上系统留孤字的那句也是原样
        let t = try render(STNote(text: Text(verbatim: search)), width: Self.w393)
        let ref = try render(reference(search, center: false), width: Self.w393)
        #expect(SmallFoldRows.diffPixels(t, ref) == 0)
        // 3) 带硬换行的串不接
        let withBreak = "First line of the note\nsecond line does not fold away"
        for w in [150.0, Self.wSE] as [CGFloat] {
            let a = try render(STNote(withBreak), width: w)
            let b = try render(reference(withBreak, center: false), width: w)
            #expect(SmallFoldRows.diffPixels(a, b) == 0, "newline @\(w)")
        }
        // 3b) 带汉字的串这一轮不接：393 / SE 上这几句任何宽都是原视图（逐像素）
        for text in [searchZH, moneyZH, promoZH] {
            for w in [Self.wSE, Self.w393] {
                let a = try render(STNote(text), width: w, english: false)
                let b = try render(reference(text, center: false), width: w, english: false)
                #expect(SmallFoldRows.diffPixels(a, b) == 0, "\(text) zh @\(w)")
                let c = try render(STNote(text, center: true), width: w, english: false)
                let d = try render(reference(text, center: true), width: w, english: false)
                #expect(SmallFoldRows.diffPixels(c, d) == 0, "\(text) zh centered @\(w)")
            }
        }
        // 4) 402（stNarrow = false，宽 370）：原视图（505：折行点所有宽都接，宽屏上排得好的不动；窄宽度上排坏的宽屏也接管，不在这里钉）
        for text in [search, searchZH, foot, hyphenated] {
            for center in [false, true] {
                for w in [Self.w402] {
                    let a = try render(STNote(text, center: center), width: w, narrow: false, english: !isChinese(text))
                    let b = try render(reference(text, center: center), width: w, narrow: false, english: !isChinese(text))
                    #expect(SmallFoldRows.diffPixels(a, b) == 0, "\(text) wide @\(w) center=\(center)")
                }
            }
        }
    }

    @Test func theFoldingPredicateOnlyTakesPlainSentences() {
        #expect(STNoteBody.folds(search))
        #expect(!STNoteBody.folds(searchZH), "汉字串这一轮不接")
        #expect(!STNoteBody.folds("Say “Starbucks 32” — 或者「星巴克 32」"))
        #expect(!STNoteBody.hasCJK(search))
        #expect(STNoteBody.hasCJK("，") && STNoteBody.hasCJK("。") && STNoteBody.hasCJK("星"))
        #expect(!STNoteBody.folds(nil))
        #expect(!STNoteBody.folds(dotted))
        #expect(!STNoteBody.folds("a\nb"))
    }

    // MARK: 连字符（`.whenSplit`）

    @Test func aHyphenatedWordTheSystemDoesNotSplitKeepsTheOriginalView() throws {
        // 「late-night」整个在第一行：系统没在连字符处断、末行不是孤字 ⇒ 留原视图（旧判法 `.always` 会因为连字符一律接管）
        let w = (STMeasure.width("Which day does a late-night", Self.style) + 3).rounded(.up)
        let sys = system(hyphenated, width: w)
        #expect(sys.lines == 2)
        let narrow = try render(STNote(hyphenated), width: w)
        let plain = try render(reference(hyphenated, center: false), width: w)
        #expect(SmallFoldRows.diffPixels(narrow, plain) == 0)
    }

    @Test func aHyphenatedWordTheSystemSplitsIsTakenOver() throws {
        // 「late-」排在第一行行尾、「night」掉到下一行：系统在连字符处断了 ⇒ 接管，「late-night」整块留在一起（D1 Q13）
        let w = (STMeasure.width("Which day does a late-", Self.style) + 3).rounded(.up)
        #expect(STMeasure.width("Which day does a late-night", Self.style) > w, "前提：整个词放不进")
        let narrow = try render(STNote(hyphenated), width: w)
        let plain = try render(reference(hyphenated, center: false), width: w)
        let fold = try render(folded(hyphenated, center: false), width: w)
        #expect(SmallFoldRows.diffPixels(narrow, plain) > 20)
        #expect(SmallFoldRows.diffPixels(narrow, fold) == 0)
        #expect(rows(hyphenated, in: w).first?.hasSuffix("late-night") == false)
    }

    // MARK: 高和读屏

    @Test func foldingKeepsTheLineCountWhereTheSystemAlreadyBreaksCompliantly() {
        // 31 英：393 上系统 4 行、接管后还是 4 行（末行从孤词变成「the same.」），弹层 / 页面整块一样高
        let a = SmallFoldRows.height(STNote(search), width: Self.w393, narrow: true)
        let b = SmallFoldRows.height(STNote(search), width: Self.w393, narrow: false)
        #expect(abs(a - b) < 0.6)
    }

    @Test func labelIsTheOriginalSentence() {
        for text in [search, searchZH, foot, hyphenated] {
            let t = STFoldText(text, style: Self.style, avoidOrphan: true, hyphen: .whenSplit, original: Text(verbatim: text).stType(Self.style))
            #expect(t.label == text)
        }
    }
}
