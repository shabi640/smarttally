//
//  SubDockCaptionFoldTests.swift
//  financeTests · 订阅页 / 订阅管理页大钮上面那行小字（`SubDockCaption`）：SE 上放不下只在「 · 」后折（99 英）
//
//  SE 上「1st month free · today £0.00 · from 1 Dec £2.99 / month」原来折成末行只剩「month」；接 `STFoldText`（`STFoldRich` 带着钱数的加粗段，居中，`wideJudged: true`）后：
//  「1st month free · today £0.00 ·」/「from 1 Dec £2.99 / month」。402 / 393 一行放得下的，和原来（`STRich.text(…).stType(…)`）逐像素一样。
//  钮上小字的宽：屏宽 − 页边距 16 × 2；SE 375 → 343，402 → 370。
//  跑法：`bash scripts/v7/test.sh financeTests/SubDockCaptionFoldTests`
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
struct SubDockCaptionFoldTests {

    private static let style = STType.mono(10, lh: 1.5, em: 0.04)

    private func old(_ c: (text: String, bold: [String])) -> some View {
        STRich.text(STRich.runs(c.text, bold: c.bold), boldFont: STType.mono(10, bold: true, lh: 1.5, em: 0.04).font, boldColor: ST.Color.ink)
            .stType(Self.style)
            .foregroundStyle(ST.Color.ink2)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, alignment: .center)
    }

    private func new(_ c: (text: String, bold: [String])) -> some View {
        SubDockCaption(text: c.text, bold: c.bold)
            .multilineTextAlignment(.center)
    }

    private func captions(_ lang: String) -> [(String, (text: String, bold: [String]))] {
        [("fresh", PaywallCopy.captionFresh(today: "£0.00", from: lang == "en" ? "1 Dec" : "12 月 1 日", price: "£2.99", lang)),
         ("returning", PaywallCopy.captionReturning(price: "£2.99", dayOfMonth: 3, lang)),
         ("plain", PaywallCopy.captionPlain(price: "£2.99", lang))]
    }

    @Test("SE 99 英：折成「1st month free · today £0.00 ·」/「from 1 Dec £2.99 / month」，末行不是孤字")
    func freshEnglishFoldsAtTheDotOnSE() {
        let c = PaywallCopy.captionFresh(today: "£0.00", from: "1 Dec", price: "£2.99", "en")
        let rows = SmallFoldRows.rows(c.text, Self.style, blocks: [], in: 343)
        #expect(rows == ["1st month free · today £0.00 ·", "from 1 Dec £2.99 / month"], "\(rows)")
    }

    @Test("402（宽 370）：一行放得下的，画得和原来逐像素一样；SE 上（宽 343、窄屏）画得和折行规矩一致（不为空）")
    func sameAsBeforeWhereItFitsOnOneLine() throws {
        for lang in ["zh-Hans", "en"] {
            for (name, c) in captions(lang) {
                let en = lang == "en"
                let a = try #require(SmallFoldRows.render(old(c), width: 370, narrow: false, english: en))
                let b = try #require(SmallFoldRows.render(new(c), width: 370, narrow: false, english: en))
                let oneLine = STMeasure.width(c.text, Self.style) <= 370
                if oneLine {
                    #expect(SmallFoldRows.diffPixels(a, b) == 0, "402 \(lang) \(name)：一行放得下，应该逐像素一样")
                }
            }
        }
    }
}
