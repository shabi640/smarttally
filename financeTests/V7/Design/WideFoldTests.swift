//
//  WideFoldTests.swift
//  505：折行规矩对所有宽都接（`STFoldText` 不再只在窄屏上接）。402 及更宽（`stNarrow = false`）走宽屏判法：一行放得下 = 原视图、系统折得合规 = 原视图、
//  判不准也留原视图，只有系统真折坏了的才接管（一段一段摆）。
//
//  每个部件各挑一句「402 上排得好」的字（一行放得下），断言画出来和原视图逐像素一样（`SmallFoldRows.diffPixels == 0`）；
//  再各挑一句「402 上排坏了」的（带「 · 」的串在段里断开 / 末行孤词），断言和原视图不一样、而且和「按规矩排」的画法逐像素一样。
//  句子写死在测试里，宽按真字体量（`STMeasure`）现算，不跟 App 文案走；56 英那一句用真实的卡内宽 296（402）。
//  跑法：bash scripts/v7/test.sh financeTests/WideFoldTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("402 上的折行（505）", .v7Serial)
struct WideFoldTests {

    private static let choice = STType.mono(10, lh: 1.6, em: 0.04)
    private static let step = STType.mono(10, lh: 1.5, em: 0.04)
    private static let listSmall = STType.mono(10, lh: 1.4)
    private static let tileHow = STType.mono(7.5, lh: 1.3, em: 0.02)
    private static let lead = STType.sans(.medium, 14, lh: 1.65)

    /// 带「 · 」的一串：第一段加上第二段的头一个词刚好放得下一行时，系统会在第二段里面断（「delta」/「epsilon zeta」），违规。
    private static let dotted = "alpha beta gamma · delta epsilon zeta"
    private func midSegmentWidth(_ style: STType) -> CGFloat { STMeasure.width("alpha beta gamma · delta", style) + 3 }
    private func oneLineWidth(_ text: String, _ style: STType) -> CGFloat { STMeasure.width(text, style).rounded(.up) + 1 }

    private func draw<V: View>(_ v: V, width: CGFloat, english: Bool = true) throws -> Data {
        try #require(SmallFoldRows.render(v, width: width, narrow: false, english: english))
    }

    private func original(_ text: String, _ style: STType) -> some View { STRich.plain(text).stType(style) }

    // MARK: 排得好的：一个像素不动

    @Test func fittingLinesAreTheOriginalOnEveryComponent() throws {
        let oneLine = "alpha beta · gamma"
        let longOne = "alpha beta gamma delta"
        func same<V: View>(_ v: V, _ style: STType, _ text: String, _ name: String) throws {
            let w = oneLineWidth(text, style)
            #expect(SmallFoldRows.diffPixels(try draw(v, width: w), try draw(original(text, style), width: w)) == 0, "\(name)")
        }
        try same(STChoiceSub(text: oneLine), Self.choice, oneLine, "STChoiceSub")
        try same(STObStepSub(text: oneLine), Self.step, oneLine, "STObStepSub")
        try same(STListRowSmall(text: oneLine, type: Self.listSmall), Self.listSmall, oneLine, "STListRowSmall")
        try same(STItemTileHow(how: oneLine, bold: false, slot: false), Self.tileHow, oneLine, "STItemTileHow")
        try same(STObLeadText(text: longOne), Self.lead, longOne, "STObLeadText")
    }

    @Test func aCompliantSystemWrapIsTheOriginalToo() throws {
        // 不带「 · 」、末行不是孤词：系统折得合规 ⇒ 原视图（STObLeadText：avoidOrphan + whenSplit）
        let text = "alpha beta gamma delta epsilon zeta eta theta"
        let w = STMeasure.width("alpha beta gamma delta", Self.lead) + 3
        #expect(SmallFoldRows.diffPixels(try draw(STObLeadText(text: text), width: w), try draw(original(text, Self.lead), width: w)) == 0)
    }

    @Test func the56EnglishPowerCardAt402StaysTheOriginal() throws {
        // 真实的卡内宽 296：「Today's receipts · this month · vs last month」一行放得下 = 原视图；
        // 「设本月电力」那张卡系统折三行（「(rent and subs」/「excluded) ·」处断，违规），按规矩排要四行 ⇒ 402 不多占行，留原视图（题 506 给所有者看的图上 17 Pro 不变）
        let watch = "Today's receipts · this month · vs last month"
        #expect(SmallFoldRows.diffPixels(try draw(STChoiceSub(text: watch), width: 296), try draw(original(watch, Self.choice), width: 296)) == 0)
        let power = "Pick a figure for the month (rent and subs excluded) · hold it and the statement gets a HELD seal · miss it and nothing is taken"
        #expect(SmallFoldRows.diffPixels(try draw(STChoiceSub(text: power), width: 296), try draw(original(power, Self.choice), width: 296)) == 0)
    }

    @Test func wideKeepsTheOriginalWhenTheRuleLayoutNeedsAnExtraLine() throws {
        // 01 英街景卡「11.23 · YESTERDAY NOT CLOSED」：窄栏里系统折两行（「11.23 · YESTERDAY」/「NOT CLOSED」，违规），
        // 按规矩排「YESTERDAY NOT CLOSED」一段也放不下，要三行 ⇒ 宽屏留原视图；窄屏（同一个宽）照旧接管成三行
        let style = STType.mono(10, lh: 1.5, em: 0.04)
        func check(_ text: String, firstLine: String) throws {
            let w = STMeasure.width(firstLine, style) + 3
            let plain = try draw(original(text, style), width: w)
            #expect(SmallFoldRows.diffPixels(try draw(STListRowSmall(text: text, type: style), width: w), plain) == 0, "宽屏留原视图：\(text)")
            let narrow = try #require(SmallFoldRows.render(STListRowSmall(text: text, type: style), width: w, narrow: true))
            #expect(SmallFoldRows.diffPixels(narrow, plain) > 20, "窄屏照旧接管：\(text)")
        }
        try check("11.23 · YESTERDAY NOT CLOSED", firstLine: "11.23 · YESTERDAY")
        try check("On · what you say and the records go to Keeper AI", firstLine: "On · what you say and")
    }

    @Test func callersWithoutWideJudgedAreTheSameOnEveryWidth() throws {
        // 505 之前宽屏上就一直走折行件的调用方（`STField` 的值、页头副标题…）不传 `wideJudged`：宽屏和窄屏完全一样（64 英 TAX YEAR「… receipt no. 23」）
        let text = Self.dotted
        let style = Self.choice
        let w = midSegmentWidth(style)
        func view() -> some View { STFoldText(text, style: style, blocks: [], original: STRich.plain(text).stType(style)) }
        let wide = try draw(view(), width: w)
        let narrow = try #require(SmallFoldRows.render(view(), width: w, narrow: true))
        #expect(SmallFoldRows.diffPixels(wide, narrow) == 0)
        #expect(SmallFoldRows.diffPixels(wide, try draw(original(text, style), width: w)) > 20)
    }

    @Test func aBoldMarkedKVValueFoldsAtTheDotOnWideAndNarrow() throws {
        // 121 英「The Food receipt | £24 → **£32** · ledger 11.22 & power too」：402 上系统把「too」甩成孤词（折在「power」后），
        // 按规矩排「ledger 11.22 & power too」一段放得下一行：两行不变，断在「·」后。
        // 小屏这一轮（子，f5f2d451）起窄屏也接了同一套折行件，所以宽、窄两边都折在「·」后；行数都不比系统自己折的多。
        let k = "The Food receipt", v = "£24 → **£32** · ledger 11.22 & power too"
        let kv = STReceiptKV(k: k, v: v, divider: false)
        let valueStyle = STType.mono(11, lh: 1.6)
        let plain = STReceiptKV.plain(v)
        let kWidth = STMeasure.width(k, STType.sans(.bold, 12, lh: 1.6))
        var foldedAtDot = 0
        for w in stride(from: 300.0, through: 380.0, by: 4.0) {
            let width = CGFloat(w)
            let hw = SmallFoldRows.height(kv, width: width, narrow: false), hn = SmallFoldRows.height(kv, width: width, narrow: true)
            // 系统自己折（不接折行件）：值那一格的宽 = 总宽 − 键 − 缝；整行比值多上下各 4 + 1 的底移，放 14 的余量（实测多 11；一行 17.6，放不过多出来的一行）
            let sys = SmallFoldRows.height(STRich.plain(plain).stType(valueStyle).multilineTextAlignment(.trailing),
                                           width: width - kWidth - STReceiptKV.gap, narrow: true)
            #expect(abs(hw - hn) < 1.1, "宽窄两边行数一样 @\(w)：宽 \(hw) 窄 \(hn)")
            #expect(hw <= sys + 14, "宽屏不比系统多占行 @\(w)：宽 \(hw) 系统 \(sys)")
            #expect(hn <= sys + 14, "窄屏不比系统多占行 @\(w)：窄 \(hn) 系统 \(sys)")
            // 画出来：两行、一行放不下时第一行停在「·」后（和按规矩排的两行逐像素一样 ⇒ 宽、窄两边的画法相同）
            let wide = try draw(kv, width: width)
            let narrow = try #require(SmallFoldRows.render(kv, width: width, narrow: true))
            if hw > 30, SmallFoldRows.diffPixels(wide, narrow) == 0 { foldedAtDot += 1 }
        }
        #expect(foldedAtDot > 0, "有些宽上宽、窄两边画得一样，都折成「…·」/「ledger 11.22 & power too」")
    }

    // MARK: 排坏了的：换成按规矩排

    @Test func midSegmentBreaksAreTakenOverOnEveryDottedComponent() throws {
        func taken<V: View>(_ v: V, _ style: STType, avoidOrphan: Bool, _ name: String) throws {
            let w = midSegmentWidth(style)
            let drawn = try draw(v, width: w)
            #expect(SmallFoldRows.diffPixels(drawn, try draw(original(Self.dotted, style), width: w)) > 20, "\(name) 不是原视图")
            let folded = try draw(STFoldLines(atoms: STFold.atoms(Self.dotted), style: style, label: Self.dotted, avoidOrphan: avoidOrphan), width: w)
            #expect(SmallFoldRows.diffPixels(drawn, folded) == 0, "\(name) = 按规矩排")
        }
        try taken(STChoiceSub(text: Self.dotted), Self.choice, avoidOrphan: false, "STChoiceSub")
        try taken(STObStepSub(text: Self.dotted), Self.step, avoidOrphan: true, "STObStepSub")
        try taken(STListRowSmall(text: Self.dotted, type: Self.listSmall), Self.listSmall, avoidOrphan: false, "STListRowSmall")
        try taken(STItemTileHow(how: Self.dotted, bold: false, slot: false), Self.tileHow, avoidOrphan: false, "STItemTileHow")
    }

    @Test func settingsRowSmallLineKeepsNoOrphanLastWordOn402() throws {
        // 题 591 A：设置行名下面那行小字（E1 16b、F3 103 / 125、192 的英文）末行不留孤词，402 也守 = 和窄屏同一种折法；
        // 系统折成「…zeta」/「eta」（孤词）⇒ 402 上也把前一个词带下去，不再是原视图。带「 · 」的串仍走 W1，402 上不变。
        let text = "alpha beta gamma delta epsilon zeta eta"
        let w = STMeasure.width("alpha beta gamma delta epsilon zeta", Self.listSmall) + 3
        let wide = try draw(STListRowSmall(text: text, type: Self.listSmall), width: w)
        let narrow = try #require(SmallFoldRows.render(STListRowSmall(text: text, type: Self.listSmall), width: w, narrow: true))
        #expect(SmallFoldRows.diffPixels(wide, try draw(original(text, Self.listSmall), width: w)) > 20, "402 不再是系统自己折的孤词")
        #expect(SmallFoldRows.diffPixels(wide, narrow) == 0, "402 和窄屏同一种折法")
        // 不孤的整句、放得下的整句：一个像素不变
        let ok = "alpha beta gamma delta epsilon zeta eta theta"
        let okW = STMeasure.width("alpha beta gamma delta epsilon zeta", Self.listSmall) + 3
        #expect(SmallFoldRows.diffPixels(try draw(STListRowSmall(text: ok, type: Self.listSmall), width: okW),
                                         try draw(original(ok, Self.listSmall), width: okW)) == 0, "末行不孤 = 原视图")
    }

    @Test func anOrphanLastWordIsTakenOver() throws {
        // 系统折成「…epsilon」/「zeta eta」不算孤词；折成「…zeta」/「eta」才是：导语（W2）一律把前一个词带下去
        let text = "alpha beta gamma delta epsilon zeta eta"
        let w = STMeasure.width("alpha beta gamma delta epsilon zeta", Self.lead) + 3
        let drawn = try draw(STObLeadText(text: text), width: w)
        #expect(SmallFoldRows.diffPixels(drawn, try draw(original(text, Self.lead), width: w)) > 20)
    }
}
