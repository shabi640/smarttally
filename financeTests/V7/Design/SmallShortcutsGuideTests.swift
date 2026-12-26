//
//  SmallShortcutsGuideTests.swift
//  下一版 · 小屏 1.10（设计 DA §5 206 英 / 207 英，§3 W2；所有者已点头）：快捷指令引导页（206 截图记账、207 刷卡记账）窄屏上的三处折法。
//
//  钉住：
//  ① 206 三行按法（`ShortcutsGuideWayHead`）：名字不折；后面的灰标放不下就掉到名字下面一行靠左（「Action Button」+「iPhone 15 Pro and later」）；
//     放得下 = 原来的一行（SE 257 放不下，iPhone 16 的 275 和 402 的 284 放得下：量出来要 264.3）；402 及更宽（`stNarrow` = false）就是原来的 HStack。路径小字不限行数、不加省略号（`ShortcutsGuideHint` 本来就会折，不再被撑宽的一行挤成「…Shortcut ›…」）；
//  ② 207 接线示意（`ShortcutsGuideWireRows`）：两行里只要有一行放不下，两行一起改成两层（第一层「参数名 ← 来源 ›」、第二层荧光块，缩进 92 = 参数名列 74 + 箭头列 18，和「Shortcut」的 S 对齐），高 = 两行各两层；
//     放得下 = 原来的两行；402 及更宽永远是原来的两行；
//  ③ 步骤正文的孤字（W2，`STFold.flow(avoidOrphan:)`，按 SE / iPhone 16 的可用宽喂数）：207 第 3 步标题（SE）、206 第 1 步小字（iPhone 16）、207 第 5 步警告（iPhone 16）
//     最后一行不许只剩一个汉字。
//  页内可用宽（页内容宽 SE 343 / iPhone 16 361 / 402 370；206 步骤卡内文字宽 = 卡宽 − 30 − 号块 30 − 间距 12，紧凑的 207 = 卡宽 − 24 − 号块 24 − 间距 10）：
//     三行按法的名字行 SE 257 / iPhone 16 275 / 402 284；接线示意的行 SE 261 / iPhone 16 279 / 402 288；207 步骤标题 SE 285 / iPhone 16 303；206 步骤小字 SE 271 / iPhone 16 289。
//  跑法：bash scripts/v7/test.sh financeTests/SmallShortcutsGuideTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("小屏 · 快捷指令引导折行", .v7Serial)
struct SmallShortcutsGuideTests {

    private func host<V: View>(_ view: V, width: CGFloat) -> CGSize {
        UIHostingController(rootView: view).sizeThatFits(in: CGSize(width: width, height: 10_000))
    }

    // MARK: 206 三行按法的名字行

    private let actionButton = ShortcutsGuideCopy.scanWays(lang: "en")[1]      // Action Button + 「iPhone 15 Pro and later」

    private func wayHead(_ way: ShortcutsGuideWay, width: CGFloat, narrow: Bool) -> CGSize {
        host(ShortcutsGuideWayHead(name: way.name, badge: way.badge).environment(\.stNarrow, narrow), width: width)
    }

    /// 名字 + 灰标一行要的宽（量出来：窄屏、给足宽时 `ViewThatFits` 的第一支的理想宽）。
    private var wayNeed: CGFloat {
        host(ShortcutsGuideWayHead(name: actionButton.name, badge: actionButton.badge).environment(\.stNarrow, true).fixedSize(), width: 2_000).width
    }

    @Test func badgeDropsUnderTheNameWhenItDoesNotFit() {
        let one = wayHead(actionButton, width: 2_000, narrow: true).height
        let need = wayNeed
        // 灰标贴在名字右边的一行放得下的最小宽以下 ⇒ 灰标掉到名字下面一行（名字 13 × 1.3 一行 + 4 + 灰标一行）
        let two = wayHead(actionButton, width: need - 1, narrow: true).height
        #expect(two > one + 10)
        #expect(abs(wayHead(actionButton, width: need + 1, narrow: true).height - one) < 0.5)
        // SE（257）放不下；iPhone 16（275）、402（284）放得下（量出来要 264.3）
        #expect(need > 257)
        #expect(need <= 275)
    }

    @Test func nameNeverFoldsOnNarrowScreens() {
        // 窄到灰标掉下去以后，名字仍是一行（「Action Button」不折成「Action / Button」）：高 = 名字一行 + 灰标一行 + 4
        let one = wayHead(ShortcutsGuideWay(name: actionButton.name, badge: nil, path: ""), width: 257, narrow: true).height
        let dropped = wayHead(actionButton, width: 257, narrow: true).height
        let badgeOnly = host(ShortcutsGuideBadge(text: actionButton.badge), width: 257).height
        #expect(abs(dropped - (one + 4 + badgeOnly)) < 0.5)
    }

    @Test func notNarrowKeepsTheOldHStack() {
        // 402 及更宽：原来的 HStack（名字可折、灰标贴右），放得下一行；比一行窄时名字折成两行、灰标仍在右边（高不是「一行 + 灰标一行」）
        let one = wayHead(actionButton, width: 2_000, narrow: false).height
        #expect(abs(wayHead(actionButton, width: 284, narrow: false).height - one) < 0.5)
        let squeezed = wayHead(actionButton, width: 257, narrow: false).height
        #expect(squeezed > one + 10)
        #expect(squeezed < wayHead(actionButton, width: 257, narrow: true).height + 20)
    }

    @Test func noBadgeStaysOneLineOnNarrowScreens() {
        let control = ShortcutsGuideCopy.scanWays(lang: "en")[0]                // Control Centre，没有灰标
        let h = wayHead(control, width: 257, narrow: true).height
        #expect(abs(h - wayHead(control, width: 2_000, narrow: true).height) < 0.5)
    }

    // MARK: 207 接线示意

    private let wireEn = ShortcutsGuideCopy.walletSteps(lang: "en")[4].wire        // Amount / Merchant ← Shortcut Input ›
    private let wireZh = ShortcutsGuideCopy.walletSteps(lang: "zh")[4].wire

    private func wire(_ rows: [ShortcutsGuideWire], width: CGFloat, narrow: Bool) -> CGSize {
        host(ShortcutsGuideWireRows(rows: rows).environment(\.stNarrow, narrow), width: width)
    }

    /// 两行都放在一行里要的宽（量出来：窄屏、给足宽时第一支的理想宽）。
    private func wireNeed(_ rows: [ShortcutsGuideWire]) -> CGFloat {
        host(ShortcutsGuideWireRows(rows: rows).environment(\.stNarrow, true).fixedSize(), width: 2_000).width
    }

    @Test func wireRowsGoToTwoLayersTogether() {
        let need = wireNeed(wireEn)
        let oneLayer = wire(wireEn, width: need + 1, narrow: true).height           // 两行各一行 + 行距 4
        let twoLayers = wire(wireEn, width: need - 1, narrow: true).height           // 两行各两层
        let lineH = (oneLayer - 4) / 2
        // 两行各两层：比原来两行高出两个行高，不到原来的两倍（参数名那一层是基线对齐的，比纯行高多零点几个点）
        #expect(twoLayers > oneLayer + lineH)
        #expect(abs(twoLayers - (oneLayer + 2 * lineH)) < 3)
        // SE（261）、iPhone 16（279）放不下，402（288）放得下
        #expect(need > 279)
        #expect(need <= 288)
    }

    @Test func secondLayerIndentIsTheValueColumnLeftEdge() {
        // 小屏第二轮 W8 件 3（设计 D2 第 4 条）：第二层荧光块缩进 = 参数名列 74 + 箭头列 18 = 92，和第一层「Shortcut」的 S 左对齐（原来是 74，贴着箭头那一列的左缘）
        let param: CGFloat = 74, arrow: CGFloat = 18, indent: CGFloat = 92
        #expect(ShortcutsGuideWireRow.paramColumn == param)
        #expect(ShortcutsGuideWireRow.arrowColumn == arrow)
        #expect(ShortcutsGuideWireRow.valueIndent == indent)
        #expect(ShortcutsGuideWireRow.valueIndent == ShortcutsGuideWireRow.paramColumn + ShortcutsGuideWireRow.arrowColumn)
    }

    @Test func layeredRowIsAsWideAsItsWiderLayer() {
        // 两层各自的宽：第一层 74 + 18 + 来源，第二层 缩进 92 + 荧光块（内边距各 4）；整行宽 = 宽的那层。缩进从 74 变 92 后第二层宽了 18，仍比 SE 的 261 窄
        let row = wireEn[1]                                     // Merchant ← Shortcut Input › Merchant Name
        let layered = host(ShortcutsGuideWireRow(row: row, layered: true).environment(\.stNarrow, true).fixedSize(), width: 2_000)
        let source = host(Text(verbatim: row.source).stType(.sans(.regular, 12, lh: 1.4)).fixedSize(), width: 2_000).width
        let value = host(Text(verbatim: row.value).stType(.sans(.black, 12, lh: 1.4)).padding(.horizontal, 4).fixedSize(), width: 2_000).width
        let firstLayer: CGFloat = 74 + 18 + source
        let secondLayer: CGFloat = ShortcutsGuideWireRow.valueIndent + value
        #expect(abs(layered.width - max(firstLayer, secondLayer)) < 0.5)
        #expect(secondLayer <= 261, "第二层放得下 SE 的接线示意宽")
    }

    @Test func notNarrowKeepsTheTwoOldRows() {
        // 402 及更宽：永远是原来的两行（窄的宽上第三列自己折，原样不动）
        let old = wire(wireEn, width: 2_000, narrow: false).height
        #expect(abs(wire(wireEn, width: 288, narrow: false).height - old) < 0.5)
        #expect(wire(wireEn, width: 261, narrow: false).height >= old)
        #expect(wire(wireEn, width: 261, narrow: true).height > old)
    }

    @Test func chineseWireFitsOneLayerOnSE() {
        // 中文的来源和荧光块短，SE（261）放得下 ⇒ 还是原来的两行
        let old = wire(wireZh, width: 2_000, narrow: false).height
        #expect(abs(wire(wireZh, width: 261, narrow: true).height - old) < 0.5)
    }

    // MARK: 步骤正文的孤字（W2）

    /// 排好之后每一行的字。
    private func rows(_ text: String, _ style: STType, width: CGFloat, orphan: Bool) -> [String] {
        let atoms = STFold.atoms(text)
        let ws = atoms.map { STMeasure.width($0.text, style) }
        let space = STMeasure.width(" ", style)
        let f = STFold.flow(atoms: atoms, widths: ws, space: space, maxWidth: width, avoidOrphan: orphan)
        return f.ranges.map { r in
            r.map { i in atoms[i].text + (i < r.upperBound - 1 && atoms[i].gapAfter ? " " : "") }.joined()
        }
    }

    private func lastLineIsOrphan(_ lines: [String]) -> Bool {
        guard lines.count > 1, let last = lines.last else { return false }
        return last.filter { !"」』）】，。、：；！？".contains($0) }.count <= 1
    }

    @Test func step3TitleOnSEKeepsTwoCharactersOnTheLastLine() {
        // 207 第 3 步「选要记的卡（或「任一卡片」），选「立即运行」」，紧凑卡标题 13.5 号、SE 文字宽 285：原来末行只剩「行」
        let title = ShortcutsGuideCopy.walletSteps(lang: "zh")[2].title
        let style = STType.sans(.black, 13.5, lh: 1.3)
        let plain = rows(title, style, width: 285, orphan: false)
        #expect(plain.count == 2)
        #expect(lastLineIsOrphan(plain))
        let fixed = rows(title, style, width: 285, orphan: true)
        #expect(fixed.count == 2)
        #expect(!lastLineIsOrphan(fixed))
        #expect(fixed.joined() == title)
    }

    @Test func step1HintOnIPhone16KeepsMoreThanOneCharacter() {
        // 206 第 1 步小字（mono 10）：iPhone 16 文字宽 289，原来末行只剩「令」」
        let hint = ShortcutsGuideCopy.scanSteps(lang: "zh")[0].hint ?? ""
        let style = STType.mono(10, lh: 1.6, em: 0.04)
        let plain = rows(hint, style, width: 289, orphan: false)
        #expect(lastLineIsOrphan(plain))
        let fixed = rows(hint, style, width: 289, orphan: true)
        #expect(!lastLineIsOrphan(fixed))
        #expect(fixed.joined() == hint)
    }

    @Test func step5WarningOnIPhone16KeepsMoreThanOneCharacter() {
        // 207 第 5 步橙字警告（mono 10）：iPhone 16 文字宽 303，原来末行是「的。」
        let warning = ShortcutsGuideCopy.walletSteps(lang: "zh")[4].warning ?? ""
        let style = STType.mono(10, lh: 1.6, em: 0.04)
        let plain = rows(warning, style, width: 303, orphan: false)
        #expect(plain.last.map { $0.filter { !"。".contains($0) }.count } == 1)
        let fixed = rows(warning, style, width: 303, orphan: true)
        #expect((fixed.last ?? "").filter { !"。".contains($0) }.count >= 2)
        #expect(fixed.joined() == warning)
    }

    @Test func foldTextKeepsTheOriginalLabel() {
        let hint = ShortcutsGuideCopy.scanSteps(lang: "zh")[0].hint ?? ""
        let style = STType.mono(10, lh: 1.6, em: 0.04)
        let t = STFoldText(hint, style: style, avoidOrphan: true, original: STRich.plain(hint).stType(style))
        #expect(t.label == hint)
    }

    // MARK: 小屏第二轮收口 W9：207 中文第 5 步警告在 SE 上不留孤字

    /// 原来的 `Text` 在宽 `width` 里折行时，系统报的宽（折成多行时是最宽那一行，向上取整到像素）。
    private func systemWidth(_ text: String, _ style: STType, width: CGFloat) -> CGFloat {
        UIHostingController(rootView: STRich.plain(text).stType(style)).sizeThatFits(in: CGSize(width: width, height: 10_000)).width
    }

    @Test func step5WarningOnSETakesOverBecauseTheSystemLeavesAnOrphan() {
        // 207 第 5 步橙字警告（mono 10 / 1.6 / .04em），SE 文字宽 285：前 19 块恰好 284.84，系统把「错」放在第一行、「的。」落到末行（孤字）。
        // 原来判法在 ±0.75 的宽里找到一个合规的宽就保留原视图（回到 W3 之前的样子）；现在用系统量出来的最宽一行（285）当裁判，接管。
        let warning = ShortcutsGuideCopy.walletSteps(lang: "zh")[4].warning ?? ""
        let style = STType.mono(10, lh: 1.6, em: 0.04)
        let atoms = STFold.atoms(warning)
        let ws = atoms.map { STMeasure.width($0.text, style) }
        let space = STMeasure.width(" ", style)
        let dot = STMeasure.width("·", style)
        let gap = STMeasure.width("a a", style) - 2 * STMeasure.width("a", style)
        let seWidth: CGFloat = 285
        let sys = systemWidth(warning, style, width: seWidth)
        // 系统确实把前 19 块放在了第一行（最宽一行 ≈ 284.84，向上取整到像素 ≤ 285）
        #expect(sys > 280)
        let keeps = STFold.keepsNaturalWrap(atoms: atoms, widths: ws, space: gap, dotWidth: dot, maxWidth: seWidth, avoidOrphan: true,
                                            measuredLines: 2, measuredWidth: sys)
        #expect(!keeps)
        // 接管之后（按规矩排）：末行不是孤字，拼回来就是原句
        let rows = SmallFoldRows.rows(warning, style, in: seWidth, orphans: true)
        #expect(rows.count == 2)
        #expect((rows.last ?? "").filter { !"。".contains($0) }.count >= 2)
        #expect(rows.joined() == warning)
    }

    @Test func step5WarningWhereTheSystemWrapsCompliantlyKeepsTheOriginal() {
        // 窄一点（可用宽 280）：系统自己折在「是」后面，末行「错的。」不是孤字：模拟与量出来的宽（≈ 274.5）一致、合规，保留原视图
        let warning = ShortcutsGuideCopy.walletSteps(lang: "zh")[4].warning ?? ""
        let style = STType.mono(10, lh: 1.6, em: 0.04)
        let atoms = STFold.atoms(warning)
        let ws = atoms.map { STMeasure.width($0.text, style) }
        let dot = STMeasure.width("·", style)
        let gap = STMeasure.width("a a", style) - 2 * STMeasure.width("a", style)
        let width: CGFloat = 280
        let sys = systemWidth(warning, style, width: width)
        #expect(sys < 280)
        #expect(STFold.keepsNaturalWrap(atoms: atoms, widths: ws, space: gap, dotWidth: dot, maxWidth: width, avoidOrphan: true,
                                        measuredLines: 2, measuredWidth: sys))
    }

    @Test func step3TitleOnSEHasTheSameHeightAsTheOriginalText() {
        // 207 第 3 步标题（sans 900 13.5 / 1.3 = 17.55）两行：折行件按系统排的高（35.5），不是单行 18 × 2 = 36（SE 上多 0.5 点，下面整屏低 1 像素）
        let style = STType.sans(.black, 13.5, lh: 1.3)
        for lang in ["zh", "en"] {
            let title = ShortcutsGuideCopy.walletSteps(lang: lang)[2].title
            let old = host(ShortcutsGuideFoldText(text: title, style: style).environment(\.stNarrow, false), width: 285).height
            let new = host(ShortcutsGuideFoldText(text: title, style: style).environment(\.stNarrow, true), width: 285).height
            #expect(new == old)
        }
    }

    // MARK: 真画出来：207 中文第 5 步警告在 SE 上是接管之后的样子，不是系统自己的折法

    /// 放进真窗口里排一遍再画（同 SmallButtonRowTests）。
    private func render<V: View>(_ v: V, width: CGFloat) -> Data? {
        let root = v.foregroundStyle(Color.white).padding(8).frame(width: width + 16).background(Color.black).environment(\.stEnglish, false)
        let host = UIHostingController(rootView: root)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: width + 16, height: 600))
        window.rootViewController = host
        window.makeKeyAndVisible()
        let size = host.sizeThatFits(in: CGSize(width: width + 16, height: 600))
        host.view.frame = CGRect(origin: .zero, size: size)
        host.view.layoutIfNeeded()
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 2
        let renderer = UIGraphicsImageRenderer(size: size, format: fmt)
        _ = renderer.image { _ in host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true) }
        let img = renderer.image { _ in host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true) }
        window.isHidden = true
        return img.pngData()
    }

    /// 两张 PNG 差得多的像素数（任一通道差 > 8）；尺寸不同 = Int.max。
    private func diffPixels(_ a: Data, _ b: Data) -> Int {
        func raw(_ d: Data) -> (w: Int, h: Int, px: [UInt8])? {
            guard let cg = UIImage(data: d)?.cgImage else { return nil }
            let w = cg.width, h = cg.height
            var px = [UInt8](repeating: 0, count: w * h * 4)
            let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            ctx?.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return (w, h, px)
        }
        guard let x = raw(a), let y = raw(b), x.w == y.w, x.h == y.h else { return Int.max }
        var n = 0
        for i in stride(from: 0, to: x.px.count, by: 4) {
            let d = max(abs(Int(x.px[i]) - Int(y.px[i])), abs(Int(x.px[i + 1]) - Int(y.px[i + 1])), abs(Int(x.px[i + 2]) - Int(y.px[i + 2])))
            if d > 8 { n += 1 }
        }
        return n
    }

    @Test func step5WarningOnSEIsDrawnAsTheFoldedLinesNotTheSystemWrap() throws {
        // 原来（件 0 之后）这一句在 SE 上画的是系统自己的折法：「…记下来的数是错」/「的。」。子视图量的宽每块向上取整到像素，十几块加起来比系统真排的宽出近 3 点，
        // 模拟的断点比系统实际的早一块，判成合规、留了原视图。现在按字样量的宽（没取整）判，再用系统量出来的最宽一行裁判，接管成按规矩排的两行。
        let warning = ShortcutsGuideCopy.walletSteps(lang: "zh")[4].warning ?? ""
        let style = STType.mono(10, lh: 1.6, em: 0.04)
        let width: CGFloat = 285
        let narrow = try #require(render(ShortcutsGuideFoldText(text: warning, style: style).environment(\.stNarrow, true), width: width))
        let folded = try #require(render(STFoldLines(atoms: STFold.atoms(warning), style: style, label: warning, avoidOrphan: true), width: width))
        let system = try #require(render(STRich.plain(warning).stType(style), width: width))
        #expect(diffPixels(narrow, folded) == 0)
        #expect(diffPixels(narrow, system) > 100)
    }
}
