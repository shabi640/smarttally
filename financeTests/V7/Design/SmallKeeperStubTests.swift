//
//  SmallKeeperStubTests.swift
//  下一版 · 小屏 148 第三批（设计 DA §3，D1 Q10 / Q11 / Q13，所有者已点头）：回执小条：标题里店名 / 「→ 名字」/ 金额不拆、末行不留孤字、方向标跟着前后的字排；小字只在「 · 」后折
//  纯函数部分按真实字体量宽（`SmallFoldRows.rows` = `STMeasure` 量宽 + `STFold.flow`）喂可用宽；聊天栏宽 = 屏宽 − 左边距 16 − 右边的频道条 62（375 → 297、393 → 315；
//  只在 393 上出的毛病按 393 的宽断言，D1 Q2）。排版部分（UIHostingController）：窄屏放得下 = 原来的高、放不下才变高；402 及更宽（`stNarrow` = false）小屏这一轮起也接折行件（`wideJudged: true`）：一行放得下 / 系统折得合规 / 判不准 = 原视图，一个像素不动（放得下的那条用像素比）。
//  跑法：bash scripts/v7/test.sh financeTests/SmallKeeperStubTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("小屏 · 回执小条", .v7Serial)
struct SmallKeeperStubTests {

    private func rows(_ text: String, _ style: STType, blocks: [String] = [], in maxWidth: CGFloat, orphans: Bool = false) -> [String] {
        SmallFoldRows.rows(text, style, blocks: blocks, in: maxWidth, orphans: orphans)
    }

    private func height<V: View>(_ v: V, width: CGFloat, narrow: Bool = true, english: Bool = true) -> CGFloat {
        SmallFoldRows.height(v, width: width, narrow: narrow, english: english)
    }

    // MARK: 标题（W1 / W2 / W3）

    @Test(arguments: [112.0, 121.0, 135.0])
    func stubTitleKeepsTheShopAndTheArrowBlockWhole(_ avail: Double) {
        let style = STType.sans(.bold, 13, lh: 1.3)
        // 74 / 169 / 186 中：不再「咖 / 啡铺」，「→ 咖啡铺」整块
        let t = "星巴克 £32.00 → 咖啡铺"
        let lines = rows(t, style, blocks: STFieldFold.blocks(t), in: CGFloat(avail), orphans: true)
        #expect(lines.contains("→ 咖啡铺") || lines.count == 1)
        #expect(lines.allSatisfy { !$0.hasSuffix("咖") && !$0.hasSuffix("咖啡") })
    }

    @Test func stubTitleKeepsAmountWithTheArrow() {
        let style = STType.sans(.bold, 13, lh: 1.3)
        // 75 中「改金额 星巴克 £32.00 → £23.00」⇒「改金额 星巴克 £32.00」/「→ £23.00」
        let t = "改金额 星巴克 £32.00 → £23.00"
        #expect(rows(t, style, blocks: STFieldFold.blocks(t), in: 150, orphans: true) == ["改金额 星巴克 £32.00", "→ £23.00"])
    }

    @Test func stubTitleWithADotBreaksOnlyAfterTheDot() {
        // 98 中「撤回去了 · 星巴克 £4.60 的小票回来了」（393）：「撤回去了 ·」/「星巴克 £4.60 的小票回来了」，末行不是「了」
        let style = STType.sans(.bold, 13, lh: 1.3)
        let t = "撤回去了 · 星巴克 £4.60 的小票回来了"
        #expect(rows(t, style, in: 190) == ["撤回去了 ·", "星巴克 £4.60 的小票回来了"])
        // 136 英「Undone · Starbucks £32.00 → Coffee」
        let u = "Undone · Starbucks £32.00 → Coffee"
        #expect(rows(u, STType.sans(.bold, 12, lh: 1.3), in: 180) == ["Undone ·", "Starbucks £32.00 → Coffee"])
    }

    @Test func titleBlocksKeepNamesWhole() {
        // 有箭头：「星巴克 £32.00」「→ 咖啡铺」
        #expect(KeeperStubTitle.blocks("星巴克 £32.00 → 咖啡铺") == ["星巴克 £32.00", "→ 咖啡铺"])
        // 没有箭头、没有「 · 」：带汉字的词各自一块（人名 / 店名 / 「还剩」）
        #expect(KeeperStubTitle.blocks("小李 £24") == ["小李"])
        #expect(KeeperStubTitle.blocks("还了 小王 £100") == ["还了", "小王"])
        #expect(KeeperStubTitle.blocks("还剩 £200") == ["还剩"])
        // 英文词、一个字的词不算；有「 · 」的每段本来就是一块
        #expect(KeeperStubTitle.blocks("Paid Wang £100").isEmpty)
        #expect(KeeperStubTitle.blocks("撤回去了 · 星巴克 £4.60 的小票回来了").isEmpty)
    }

    @Test func personNameAfterTheMarkIsNotSplit() {
        // 94 中：「Nando's £24 → 吃饭铺 [我欠] 小李 £24」放不下一行：「小李」不拆成「小」/「李」
        let built = KeeperStubTitleMarkFold.atoms(before: "Nando's £24 → 吃饭铺", after: "小李 £24")
        let style = STType.sans(.bold, 13, lh: 1.3)
        let widths = built.atoms.enumerated().map { i, a in i == built.markIndex ? CGFloat(40) : STMeasure.width(a.text, style) }
        let space = STMeasure.width(" ", style)
        for w in [90.0, 110.0, 130.0, 150.0, 170.0] {
            let f = STFold.flow(atoms: built.atoms, widths: widths, space: space, maxWidth: CGFloat(w), avoidOrphan: true)
            for r in f.ranges {
                let t = r.map { built.atoms[$0].text }.joined()
                #expect(!t.hasSuffix("小") && !t.hasPrefix("李"), "「小李」不能拆开")
            }
        }
    }

    // MARK: 方向标和前后的字一起排（94 / 95）

    @Test func markAtomSitsBetweenTheTwoHalves() {
        let built = KeeperStubTitleMarkFold.atoms(before: "还了 小王 £100", after: "还剩 £200")
        #expect(built.markIndex == 5)
        #expect(built.atoms.count == 9)
        #expect(built.atoms[built.markIndex].text.isEmpty)
        #expect(built.atoms[built.markIndex - 1].gapAfter && built.atoms[built.markIndex].gapAfter)
        #expect(built.atoms.last?.breakAfter == nil)
        // 前半句有箭头：「→ 吃饭铺」整块
        let owed = KeeperStubTitleMarkFold.atoms(before: "Nando's £24 → 吃饭铺", after: "小李 £24")
        #expect(owed.atoms.map(\.text).prefix(owed.markIndex).joined(separator: "|") == "Nando's|£24|→|吃|饭|铺")
        #expect(owed.atoms[owed.markIndex + 1].text == "小")
        #expect(owed.atoms[owed.markIndex - 1].breakAfter == 0)
    }

    @Test func partsAroundTheMarkNeverEndOnAnOrphan() {
        // 95 中：「还了 小王 £100 [我欠] 还剩 £200」放不下一行时，末行是「还剩 £200」，不是孤字「£200」
        let built = KeeperStubTitleMarkFold.atoms(before: "还了 小王 £100", after: "还剩 £200")
        let style = STType.sans(.bold, 13, lh: 1.3)
        let markWidth: CGFloat = 40
        let widths = built.atoms.enumerated().map { i, a in i == built.markIndex ? markWidth : STMeasure.width(a.text, style) }
        let space = STMeasure.width(" ", style)
        for w in [150.0, 170.0, 190.0, 210.0] {
            let f = STFold.flow(atoms: built.atoms, widths: widths, space: space, maxWidth: CGFloat(w), avoidOrphan: true)
            guard f.ranges.count > 1, let last = f.ranges.last else { continue }
            #expect(last.count >= 2, "末行不能只剩一块")
        }
    }

    // MARK: 小字

    @Test func subLinesSplitOnNewlinesAndKeepTheirOwnBoldRuns() {
        let sub = "AA ×4 · 小李付的 · JPY 日元\n还了说「还小李 3000 日元」"
        let lines = KeeperStubSub.lines(sub, bold: ["JPY 日元"])
        #expect(lines.count == 2)
        #expect(lines[0].map(\.text).joined() == "AA ×4 · 小李付的 · JPY 日元")
        #expect(lines[0].filter(\.bold).map(\.text) == ["JPY 日元"])
        #expect(lines[1].map(\.text).joined() == "还了说「还小李 3000 日元」")
        #expect(lines[1].allSatisfy { !$0.bold })
        #expect(KeeperStubSub.lines("No.0529 · 12:31", bold: []).count == 1)
    }

    @Test func subBreaksOnlyAfterTheDots() {
        let style = STType.mono(9, lh: 1.45)
        // 197 中：「No.0529 · 12:31 · JPY 日元 · 本月 ¥1,180」不再在「JPY / 日元」中间断
        let s = "No.0529 · 12:31 · JPY 日元 · 本月 ¥1,180"
        for w in [150.0, 165.0, 180.0] {
            let lines = rows(s, style, in: CGFloat(w))
            #expect(lines.allSatisfy { !$0.hasSuffix("JPY") && !$0.hasSuffix("本月") })
        }
        // 136 英「Undid the 14:05 entry · this one can't be undone」
        let u = "Undid the 14:05 entry · this one can't be undone"
        #expect(rows(u, style, in: 180) == ["Undid the 14:05 entry ·", "this one can't be undone"])
    }

    // MARK: 排版（窄屏放得下 = 原来的高；402 及更宽不动）

    @Test func narrowTitleStaysOneLineWhenItFits() {
        let title = "Starbucks £32.00 → Coffee"
        let wide = height(KeeperStubTitle(title: title, struck: false, ink: .black), width: 400)
        let old = height(KeeperStubTitle(title: title, struck: false, ink: .black), width: 400, narrow: false)
        #expect(wide == old)
        let tight = height(KeeperStubTitle(title: title, struck: false, ink: .black), width: 110)
        #expect(tight > wide + 10)
    }

    @Test func narrowSubFoldsToTwoLinesAndWideScreensStayAsBefore() {
        let s = "Undid the 14:05 entry · this one can't be undone"
        let one = height(KeeperStubSub(sub: "x", bold: []), width: 400)
        let ideal = STMeasure.width(s, STType.mono(9, lh: 1.45))
        #expect(abs(height(KeeperStubSub(sub: s, bold: []), width: ideal + 6) - one) < 0.01)
        #expect(abs(height(KeeperStubSub(sub: s, bold: []), width: ideal - 40) - 2 * one) < 0.6)
        #expect(height(KeeperStubSub(sub: s, bold: []), width: ideal + 6, narrow: false) == one)
    }
}
