//
//  STFoldDotsTests.swift
//  小屏兼容档（compact-switch）件 8 的地基：`STFoldText(judgeDots: true)` —— 带「 · 」的串也先判系统折得合不合规，合规就留原视图（弹层副标题、引导步骤小字用）。
//  钉住：
//  ① `judgeDots` 默认 false，已有调用方带「 · 」的串仍一律接管（`naturalWrap` 为 false）；开了才让带「 · 」的串走「违规才接管」；
//  ② `keepsNaturalWrap(strictWidth:)`：系统量出来的最宽一行必须能被模拟解释 —— 按真实字体、真实系统（`UIHostingController`）量的数喂（句子写死在测试里，不跟 App 文案走）：
//     53 英第 1 步小字（mono 10 / 1.5 / .04em；写死的是「…the Keeper "Breakfast 32" · +1 stamp」，和 App 现在的「Coffee 32」不一样长，见 ④）SE 251（合规：「…the Keeper」/「"Breakfast 32" · +1 stamp」）、393 269（违规：「…"Breakfast」/「32" · +1 stamp」）；
//     第 2 步 393 269（合规：「…no-spend day ·」/「+1 seal」）、SE 251（违规：「…no-spend」/「day · +1 seal」）；
//     系统折成多行时报的宽带着行尾那个空格（SE 251 的第 1 步：195.6 + 6.52 = 202.12，系统报 202.33）。
//  ③ 写死句子的原因：`ed6a4611` 把 App 里第 1 步的「Starbucks 32」换成「Coffee 32」（短 3 个字），折行的位置跟着变；「Breakfast」和「Starbucks」都是 9 个字母（等宽字体一样长），上面四个数一个字不差。
//  ④ App 现在那句（`OnboardingCopy`，「Coffee 32」）：SE 251 和 393 269 系统自己折得都不合规（251：系统报 251、两行，「…the Keeper "Coffee」/「32" · +1 stamp」；269：系统报 254.33、两行，同样拆开「"Coffee 32"」），
//     所以两个宽都由 `STFoldText` 接管，折成「Tap a sign, or tell the Keeper」/「"Coffee 32" · +1 stamp」两行；这条钉的是接管后的两行，不拆「"Coffee 32"」、行首不是「·」。
//  跑法：bash scripts/v7/test.sh financeTests/STFoldDotsTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("STFold · 带「 · 」的串先判系统折得合不合规（judgeDots）", .v7Serial)
struct STFoldDotsTests {

    private static let style = STType.mono(10, lh: 1.5, em: 0.04)

    private struct Judge {
        var atoms: [STFold.Atom]
        var widths: [CGFloat]
        var gap: CGFloat
        var dot: CGFloat
        var cuts: [[CGFloat]]
        var system: CGSize
    }

    private func judge(_ text: String, width: CGFloat) -> Judge {
        let style = Self.style
        let atoms = STFold.atoms(text)
        return Judge(atoms: atoms, widths: atoms.map { STMeasure.width($0.text, style) },
                     gap: STMeasure.width("a a", style) - 2 * STMeasure.width("a", style), dot: STMeasure.width("·", style),
                     cuts: STFold.hyphenCuts(atoms: atoms) { STMeasure.width($0, style) },
                     system: UIHostingController(rootView: STRich.plain(text).stType(style)).sizeThatFits(in: CGSize(width: width, height: 10_000)))
    }

    private func keeps(_ text: String, width: CGFloat, strict: Bool, measuredWidth: CGFloat? = nil) -> Bool {
        let j = judge(text, width: width)
        let lines = Int((j.system.height / Self.style.lineBox).rounded())
        return STFold.keepsNaturalWrap(atoms: j.atoms, widths: j.widths, space: j.gap, dotWidth: j.dot, maxWidth: width, avoidOrphan: true,
                                       measuredLines: lines, measuredWidth: measuredWidth ?? j.system.width, hyphenCuts: j.cuts, strictWidth: strict)
    }

    /// 判法的地基用写死的句子：App 里的第 1 步句子换过店名（`ed6a4611`：Starbucks → Coffee，短 3 个字）、折行位置跟着变，量出来的数就不再是原来那四个。
    /// 「Breakfast」和「Starbucks」都是 9 个字母，等宽字体下一样长，所以下面这四个数跟句子写死那天量到的一个字不差。
    private let step1 = "Tap a sign, or tell the Keeper \"Breakfast 32\" · +1 stamp"
    private let step2 = "22:00 reminder · even on a no-spend day · +1 seal"
    /// App 里现在的两句（`OnboardingCopy`）：只在最后一条里用。
    private let liveStep1 = OnboardingCopy.startSteps(lang: "en")[0].sub    // Tap a sign, or tell the Keeper "Coffee 32" · +1 stamp
    private let liveStep2 = OnboardingCopy.startSteps(lang: "en")[1].sub

    @Test func dotsAreStillTakenOverUnlessAskedToJudgeThem() {
        let orig = STRich.plain(step1).stType(Self.style)
        #expect(STFoldText(step1, style: Self.style, original: orig).naturalWrap == false)
        #expect(STFoldText(step1, style: Self.style, judgeDots: true, original: orig).naturalWrap == true)
        // 整句（没有「 · 」）和以前一样
        let plain = "Same merchant and amount within a minute: logged once."
        #expect(STFoldText(plain, style: Self.style, original: STRich.plain(plain).stType(Self.style)).naturalWrap == true)
        // `naturalWrap: false`（页头小字）压过 judgeDots
        #expect(STFoldText(step1, style: Self.style, naturalWrap: false, judgeDots: true, original: orig).naturalWrap == false)
    }

    @Test func compliantSystemWrapsAreKeptAndTheOthersAreNot() {
        // 第 1 步：SE 251 合规 / 393 269 违规
        #expect(keeps(step1, width: 251, strict: true))
        #expect(!keeps(step1, width: 269, strict: true))
        // 第 2 步：393 269 合规 / SE 251 违规
        #expect(keeps(step2, width: 269, strict: true))
        #expect(!keeps(step2, width: 251, strict: true))
        // 旧判法（strictWidth: false）对这四处的结论一样（模拟本来就对）
        #expect(keeps(step1, width: 251, strict: false))
        #expect(!keeps(step1, width: 269, strict: false))
        #expect(keeps(step2, width: 269, strict: false))
        #expect(!keeps(step2, width: 251, strict: false))
    }

    @Test func theSystemReportsTheWidestLineWithItsTrailingSpace() {
        // SE 251 第 1 步：第一行「Tap a sign, or tell the Keeper」30 个字 × 6.52 = 195.6，系统报 202.33 = 195.6 + 一个词距 6.52 向上取整到像素（@3x）
        let j = judge(step1, width: 251)
        #expect(abs(j.system.width - 202.33) < 0.01)
        #expect(abs(j.gap - 6.52) < 0.01)
        #expect(abs(STMeasure.width("Tap a sign, or tell the Keeper", Self.style) - 195.6) < 0.05)
        // 折得放不下行尾空格时（393 第 2 步，第一行 267.32，加空格 273.84 > 269）系统报提议宽
        let k = judge(step2, width: 269)
        #expect(k.system.width == 269)
    }

    @Test func aWidthNoSimulatedLayoutExplainsMakesStrictModeTakeOver() {
        // 模拟判得出「合规」（第 2 步 393 的折法 = 按规矩排），但系统量出来的最宽一行比模拟的短一整个「 ·」（pushOut 把行尾的「·」挤到下一行行首时的样子）：
        // 旧判法照旧保留原视图（只在对得上的宽里筛、一个都对不上就三个宽都算），strict 当判不准、接管
        let j = judge(step2, width: 269)
        let pushedOut = j.system.width - (j.gap + j.dot) - 6      // 比真的少一个「 ·」还多 6：任何一个宽上的模拟都解释不了
        #expect(keeps(step2, width: 269, strict: false, measuredWidth: pushedOut))
        #expect(!keeps(step2, width: 269, strict: true, measuredWidth: pushedOut))
        // 对得上的宽（带行尾空格 / 不带）都算对得上
        #expect(keeps(step2, width: 269, strict: true, measuredWidth: 267.32))
        #expect(keeps(step2, width: 269, strict: true, measuredWidth: 269))
    }

    /// 接管以后折出来的每一行（`STFoldLayout` 同一个 `STFold.flow`）。
    private func takeoverLines(_ text: String, width: CGFloat) -> [String] {
        let j = judge(text, width: width)
        let flow = STFold.flow(atoms: j.atoms, widths: j.widths, space: j.gap, maxWidth: width, avoidOrphan: true)
        return flow.ranges.map { r in
            var line = ""
            for i in r { line += j.atoms[i].text; if i < r.upperBound - 1, j.atoms[i].gapAfter { line += " " } }
            return line
        }
    }

    @Test func theLiveStepOneSentenceAtTheTwoNarrowWidths() {
        // App 里现在那句（「Coffee 32」）：系统自己折得合不合规、接管以后折成哪两行。
        #expect(liveStep1 == "Tap a sign, or tell the Keeper \"Coffee 32\" · +1 stamp")
        let keeps251 = keeps(liveStep1, width: 251, strict: true)
        let keeps269 = keeps(liveStep1, width: 269, strict: true)
        let t251 = takeoverLines(liveStep1, width: 251)
        let t269 = takeoverLines(liveStep1, width: 269)
        // 系统自己折的：两个宽都不合规（都把「"Coffee 32"」拆在两行），所以两个宽都接管
        #expect(!keeps251)
        #expect(!keeps269)
        // 接管以后：不拆「"Coffee 32"」、行首不是「·」
        for (w, lines) in [(251, t251), (269, t269)] {
            #expect(lines.count == 2, "\(w)：\(lines)")
            #expect(lines.contains { $0.contains("\"Coffee 32\"") }, "\(w)：\(lines)")
            #expect(!lines.contains { $0.hasPrefix("·") }, "\(w)：\(lines)")
            #expect(lines.joined(separator: " ") == liveStep1, "\(w)：\(lines)")
        }
        // 第 2 步没变：和写死的那句一样
        #expect(liveStep2.replacingOccurrences(of: OnboardingCopy.closeTime, with: "22:00") == step2)
    }

    @Test func foldTextLabelAndShapeAreUnchanged() {
        let t = STFoldText(step2, style: Self.style, judgeDots: true, original: STRich.plain(step2).stType(Self.style))
        #expect(t.label == step2)
        #expect(t.atoms == STFold.atoms(step2))
    }
}
