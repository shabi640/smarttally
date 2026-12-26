//
//  WideStubConsentTests.swift
//  下一版 · 小屏（辰补 · 补充清单）：402 及更宽的屏上，聊天回执小条的标题 / 小字（`KeeperStubTitle` / `KeeperStubSub`）、纸条正文（`STPaperNoteText`）、
//  橙字提示（`KeeperConfirmCardWarn`）按四条口径判（一行放得下 / 折得合规 / 判不准 = 原样；折坏了且不多占行 = 按规矩排），同意卡值里「数字 + 单位」之间用不断开的空格（只在画的时候）。
//  句子写死在测试里，宽按真字体量现算，不跟 App 文案走；「走哪一条」靠逐像素比（宽屏画出来 = 原来那个 `Text` 还是 = 窄屏那一份）。
//  跑法：bash scripts/v7/test.sh financeTests/WideStubConsentTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("402 上的回执小条 / 纸条 / 橙字 / 同意卡（辰补）", .v7Serial)
struct WideStubConsentTests {

    private func render<V: View>(_ v: V, _ w: CGFloat, narrow: Bool, english: Bool) throws -> Data {
        try #require(SmallFoldRows.render(v, width: w, narrow: narrow, english: english))
    }

    // MARK: 回执小条的小字

    private let subStyle = STType.mono(9, lh: 1.45)

    @Test func stubSubBreakingOutsideTheDotsIsFoldedAtTheDots() throws {
        // 75 英一类：「…this month / £64.80」（系统在「month」后断、金额孤字）⇒ 「Starbucks · Coffee ·」/「this month £64.80」
        let sub = "Starbucks · Coffee · this month £64.80"
        let w = STMeasure.width("Starbucks · Coffee · this month", subStyle) + 2
        let wide = try render(KeeperStubSub(sub: sub, bold: []), w, narrow: false, english: true)
        let original = try render(STRich.plain(sub).stType(subStyle), w, narrow: false, english: true)
        #expect(SmallFoldRows.diffPixels(wide, original) != 0, "stub sub changed")
        let m: (String) -> CGFloat = { STMeasure.width($0, self.subStyle) }
        #expect(STFold.ruleLines(sub, width: w, measure: m) == ["Starbucks · Coffee ·", "this month £64.80"])
        // 不多占行：原来两行、现在两行
        #expect(SmallFoldRows.height(KeeperStubSub(sub: sub, bold: []), width: w, narrow: false)
                == SmallFoldRows.height(STRich.plain(sub).stType(subStyle), width: w, narrow: false))
    }

    @Test func stubSubThatFitsOrWrapsAtTheDotIsTheOriginal() throws {
        let sub = "Starbucks · Coffee · this month £64.80"
        let one = STMeasure.width(sub, subStyle).rounded(.up) + 2
        #expect(SmallFoldRows.diffPixels(try render(KeeperStubSub(sub: sub, bold: []), one, narrow: false, english: true),
                                         try render(STRich.plain(sub).stType(subStyle), one, narrow: false, english: true)) == 0)
        // 系统在「 · 」后断（折得合规）
        let good = STMeasure.width("Starbucks · Coffee ·", subStyle) + 4
        #expect(SmallFoldRows.diffPixels(try render(KeeperStubSub(sub: sub, bold: []), good, narrow: false, english: true),
                                         try render(STRich.plain(sub).stType(subStyle), good, narrow: false, english: true)) == 0)
    }

    @Test func stubSubWithBoldRunsKeepsItsHeight() throws {
        // 带加粗段（办成的那条）：放得下时高一个像素不差
        let sub = "Starbucks · Coffee · this month £64.80"
        let one = STMeasure.width(sub, subStyle).rounded(.up) + 2
        let boldFont = STType.mono(9, bold: true, lh: 1.45).font
        let original = STRich.text(STRich.runs(sub, bold: ["£64.80"]), boldFont: boldFont, boldColor: ST.Color.black).stType(subStyle)
        #expect(SmallFoldRows.height(KeeperStubSub(sub: sub, bold: ["£64.80"]), width: one, narrow: false)
                == SmallFoldRows.height(original, width: one, narrow: false))
        #expect(SmallFoldRows.diffPixels(try render(KeeperStubSub(sub: sub, bold: ["£64.80"]), one, narrow: false, english: true),
                                         try render(original, one, narrow: false, english: true)) == 0)
    }

    @Test func stubSubRowsAreJudgedOneByOne() throws {
        let sub = "Starbucks · Coffee · this month £64.80\nnothing changed"
        let w = STMeasure.width("Starbucks · Coffee · this month", subStyle) + 2
        let wide = try render(KeeperStubSub(sub: sub, bold: []), w, narrow: false, english: true)
        let original = try render(STRich.plain(sub).stType(subStyle), w, narrow: false, english: true)
        #expect(SmallFoldRows.diffPixels(wide, original) != 0, "stub sub rows")
        // 每一行都放得下：还是那一个 Text
        let fine = "Starbucks · Coffee\nnothing changed"
        let fw = STMeasure.width("Starbucks · Coffee", subStyle).rounded(.up) + 2
        #expect(SmallFoldRows.diffPixels(try render(KeeperStubSub(sub: fine, bold: []), fw, narrow: false, english: true),
                                         try render(STRich.plain(fine).stType(subStyle), fw, narrow: false, english: true)) == 0)
    }

    @Test func stubSubAtNarrowIsUntouched() throws {
        let sub = "Starbucks · Coffee · this month £64.80"
        let w = STMeasure.width("Starbucks · Coffee · this month", subStyle) + 2
        let now = try render(KeeperStubSub(sub: sub, bold: []), w, narrow: true, english: true)
        let ref = try render(KeeperStubSubLine(runs: [STRich.Run(text: sub, bold: false)], hasBold: false), w, narrow: true, english: true)
        #expect(SmallFoldRows.diffPixels(now, ref) == 0)
    }

    // MARK: 回执小条的标题

    private let titleStyle = STType.sans(.bold, 12, lh: 1.3)

    @Test func stubTitleKeepsTheArrowWithItsAmount() throws {
        // 75 英：「Amount: Starbucks £32.00 → / £23.00」⇒ 箭头跟着后面的金额走：「Amount: Starbucks £32.00」/「→ £23.00」
        let title = "Amount: Starbucks £32.00 → £23.00"
        let w = STMeasure.width("Amount: Starbucks £32.00 →", titleStyle) + 2
        let wide = try render(KeeperStubTitle(title: title, struck: false, ink: .black), w, narrow: false, english: true)
        let original = try render(STRich.plain(title).stType(titleStyle), w, narrow: false, english: true)
        #expect(SmallFoldRows.diffPixels(wide, original) != 0, "stub title arrow")
        #expect(SmallFoldRows.height(KeeperStubTitle(title: title, struck: false, ink: .black), width: w, narrow: false)
                == SmallFoldRows.height(STRich.plain(title).stType(titleStyle), width: w, narrow: false))
        // 一行放得下：原样
        let one = STMeasure.width(title, titleStyle).rounded(.up) + 2
        #expect(SmallFoldRows.diffPixels(try render(KeeperStubTitle(title: title, struck: false, ink: .black), one, narrow: false, english: true),
                                         try render(STRich.plain(title).stType(titleStyle), one, narrow: false, english: true)) == 0)
    }

    @Test func stubTitleWithDotsFoldsAtTheDots() throws {
        // 98 英：「Undone · the Starbucks £4.60 receipt / is back」⇒ 系统在「 · 」以外断 = 折坏了
        let title = "Undone · the Starbucks £4.60 receipt is back"
        let w = STMeasure.width("Undone · the Starbucks £4.60 receipt", titleStyle) + 2
        let wide = try render(KeeperStubTitle(title: title, struck: false, ink: .black), w, narrow: false, english: true)
        let original = try render(STRich.plain(title).stType(titleStyle), w, narrow: false, english: true)
        #expect(SmallFoldRows.diffPixels(wide, original) != 0, "stub title dots")
        let m: (String) -> CGFloat = { STMeasure.width($0, self.titleStyle) }
        #expect(STFold.ruleLines(title, width: w, measure: m) == ["Undone ·", "the Starbucks £4.60 receipt is back"])
    }

    // MARK: 纸条正文（加粗段按粗体量）

    @Test func paperNoteWithBoldRunsIsMeasuredWithTheBoldFace() throws {
        // 127 中：「…或者把一共删空不 / 写。」末行只剩一个字 ⇒ 带下一个字：「…删空」/「不写。」
        let text = "我的那份 £30 比一共 £24 还多。改一个数，或者把一共删空不写。"
        let bold = ["£30", "£24"]
        let style = STType.sans(.medium, 12, lh: 1.55)
        let boldFont = STType.sans(.black, 12, lh: 1.55).font
        let note = STPaperNoteText(text: STStripPart(text, bold: bold), size: 12)
        let original = STRich.text(STRich.runs(text, bold: bold), boldFont: boldFont).stType(style)
        // 在一段宽里扫一遍：系统折成「…删空不 / 写。」的那些宽上，宽屏要换掉（带加粗段的句子按加粗字样量宽、判得出来）；放得下一行 / 折得合规的宽上原样
        var changed = 0
        for w in stride(from: 150.0, through: 330.0, by: 1.5) {
            let a = try render(note, w, narrow: false, english: false)
            let b = try render(original, w, narrow: false, english: false)
            if SmallFoldRows.diffPixels(a, b) != 0 { changed += 1 }
        }
        #expect(changed > 0, "paper note 127")
        // 一行放得下：原样
        let one = STMeasure.width(text, style) + 40
        #expect(SmallFoldRows.diffPixels(try render(note, one, narrow: false, english: false), try render(original, one, narrow: false, english: false)) == 0)
        // 窄屏那一支不变：量宽不带加粗字样（和改前一样）
        let w0 = STMeasure.width("我的那份 £30 比一共 £24 还多。改一个数，或者把一共删空不", style) + 1.5
        let narrowNow = try render(note, w0, narrow: true, english: false)
        let narrowRef = try render(STFoldText(text, style: style, avoidOrphan: true,
                                              rich: STFoldRich(text, bold: bold, font: boldFont), wideJudged: true, original: original),
                                   w0, narrow: true, english: false)
        #expect(SmallFoldRows.diffPixels(narrowNow, narrowRef) == 0)
    }

    @Test func warnNotesDrawnByTheirOwnCopiesUseThePaperNoteText() throws {
        // 129 中（订阅页的橙边纸条 `SubWarnNote`）、127 中（欠条的 `OwedWarnNote`）画正文用的是 `STPaperNoteWideText`：402 上折坏了（「就接着联 / 网。」「删空不 / 写。」）要换，窄屏不动
        let t129 = "掌柜联网先停了，现在用手机自带的；记账照常。付款方式更新好、补扣成了，就接着联网。"
        let t127 = "我的那份 £30 比一共 £24 还多。改一个数，或者把一共删空不写。"
        let style = STType.sans(.medium, 12, lh: 1.55)
        for (id, t, bold) in [("129", t129, [String]()), ("127", t127, ["£30", "£24"])] {
            let original = STRich.text(STRich.runs(t, bold: bold), boldFont: STType.sans(.black, 12, lh: 1.55).font).stType(style)
            var changed = 0
            for w in stride(from: 200.0, through: 380.0, by: 2.5) {
                let a = try render(STPaperNoteWideText(text: t, bold: bold), w, narrow: false, english: false)
                let b = try render(original, w, narrow: false, english: false)
                if SmallFoldRows.diffPixels(a, b) != 0 { changed += 1 }
                // 窄屏：和原来那个 Text 逐像素相同
                #expect(SmallFoldRows.diffPixels(try render(STPaperNoteWideText(text: t, bold: bold), w, narrow: true, english: false),
                                                 try render(original, w, narrow: true, english: false)) == 0, "\(id) 窄屏 @\(w)")
            }
            #expect(changed > 0, "\(id) 中在 402 上有折坏要换的宽")
        }
    }

    @Test func lapseCardTextFollowsTheRules() throws {
        // 129 中（到期后掌柜页上那张纸条 `SubscriptionLapseCard`）：「…就接着联 / 网。」末行孤字 ⇒ 换；窄屏、宽屏一样；放得下一行原样
        let t = "宽限到 12.17 也过了，掌柜联网先停，现在用手机自带的。付款方式更新好、补扣成了，就接着联网。"
        let style = STType.sans(.medium, 12, lh: 1.55)
        let original = Text(verbatim: t).stType(style)
        var changed = 0
        for w in stride(from: 200.0, through: 330.0, by: 1.0) {
            let a = try render(STPaperNotePlainWideText(text: t), w, narrow: false, english: false)
            let b = try render(original, w, narrow: false, english: false)
            if SmallFoldRows.diffPixels(a, b) != 0 { changed += 1 }
            // 窄屏也走折行件（戌：SE 110 英末行只剩「usual.」；孤字那几条在 SmallTailSixTests 里数像素）
        }
        #expect(changed > 0, "129 中在 402 上有折坏要换的宽")
        let one = STMeasure.width(t, style).rounded(.up) + 2
        #expect(SmallFoldRows.diffPixels(try render(STPaperNotePlainWideText(text: t), one, narrow: false, english: false),
                                         try render(original, one, narrow: false, english: false)) == 0)
    }

    // MARK: 橙字提示

    @Test func warnLineDoesNotEndOnALoneCharacter() throws {
        // 77 中：「…一次撤销能全部搬回 / 去。」⇒ 末行不留孤字
        let text = "只印 3 行样例，其余 9 张同样处理。一次撤销能全部搬回去。"
        let style = STType.sans(.medium, 11, lh: 1.45)
        let inner = STMeasure.width("只印 3 行样例，其余 9 张同样处理。一次撤销能全部搬回", style) + 1.5
        let w = inner + 12 + 8
        let wide = try render(KeeperConfirmCardWarn(text: text), w, narrow: false, english: false)
        let original = try render(chrome(STRich.plain(text).stType(style)), w, narrow: false, english: false)
        #expect(SmallFoldRows.diffPixels(wide, original) != 0, "warn 77")
        let m: (String) -> CGFloat = { STMeasure.width($0, style) }
        let rows = STFold.ruleLines(text, width: inner, measure: m, avoidOrphan: true)
        #expect(rows.count == 2)
        #expect((rows.last ?? "").count >= 3)
        // 一行放得下：原样
        let one = STMeasure.width(text, style).rounded(.up) + 12 + 8 + 2
        #expect(SmallFoldRows.height(KeeperConfirmCardWarn(text: text), width: one, narrow: false)
                == SmallFoldRows.height(chrome(STRich.plain(text).stType(style)), width: one, narrow: false))
        // 窄屏不动
        #expect(SmallFoldRows.diffPixels(try render(KeeperConfirmCardWarn(text: text), w, narrow: true, english: false),
                                         try render(chrome(STRich.plain(text).stType(style)), w, narrow: true, english: false)) == 0)
    }

    /// 橙字提示条的外壳（和 `KeeperConfirmCardWarn.body` 同一套修饰）。
    private func chrome<V: View>(_ v: V) -> some View {
        v.foregroundStyle(ST.Color.black)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(EdgeInsets(top: 5, leading: 8 + 4, bottom: 5, trailing: 8))
            .background(ST.Color.hex(0xFFF1E8))
            .overlay(alignment: .leading) { ST.Color.orange.frame(width: 4) }
            .padding(.top, 6)
    }

    // MARK: 同意卡：数字和单位之间不断开

    @Test func consentKeepsNumberAndUnitTogetherOnlyWhenDrawing() {
        let zh = "默认 30 天内删掉；被它的自动审查判成违规的，最长留 2 年；法律要求时会更久。"
        let glued = KeeperConsentRunText.glueNumberUnits(zh)
        #expect(glued.contains("30\u{00A0}天"))
        #expect(glued.contains("2\u{00A0}年"))
        #expect(glued.replacingOccurrences(of: "\u{00A0}", with: " ") == zh)
        let en = "Keeper AI deletes it within 30 days by default; up to 2 years if flagged; longer if required by law."
        let gen = KeeperConsentRunText.glueNumberUnits(en)
        #expect(gen.contains("30\u{00A0}days") && gen.contains("2\u{00A0}years"))
        // 不碰别的空格
        #expect(gen.contains("within 30") && gen.contains("by default"))
        #expect(!gen.contains("Keeper\u{00A0}AI"))
        // 读屏标签不变：行上设的是原文案（`KeeperConsentRunRow` 的 accessibilityLabel 用 value）
        let attributed = KeeperConsentRunText.attributed(label: "Kept for", value: en, english: true)
        #expect(String(attributed.characters).contains("30\u{00A0}days"))
    }

    @Test func consentRowsKeepTheirLineCount() {
        let value = "我们的服务器只转手，不留这些内容。掌柜 AI 那边默认 30 天内删掉；被它的自动审查判成违规的，最长留 2 年；法律要求时会更久。不拿去训练模型。"
        let en = "Our server keeps none of it. Keeper AI deletes it within 30 days by default; up to 2 years if flagged for a policy violation; longer if required by law. Never used for training."
        for (label, v, english) in [("留多久", value, false), ("Kept for", en, true)] {
            for w in stride(from: 280.0, through: 340.0, by: 4) {
                let glued = KeeperConsentRunRow(label: label, value: v)
                let rawHeight = SmallFoldRows.height(RawRunRow(label: label, value: v, english: english), width: w, narrow: false, english: english)
                #expect(SmallFoldRows.height(glued, width: w, narrow: false, english: english) == rawHeight, "\(label) @\(w)")
            }
        }
    }

    /// 改前的画法（不换不断开的空格），拿来比行数。
    private struct RawRunRow: View {
        let label: String
        let value: String
        let english: Bool
        var body: some View {
            var gap = AttributedString(KeeperConsentRunText.gapCharacter)
            gap.foregroundColor = .clear
            gap.tracking = KeeperConsentRunText.gapTracking(label: label, english: english)
            var all = gap
            all += AttributedString(value)
            all += STRich.greedyTail
            return Text(all).stType(KeeperConsentType.value(english: english))
                .foregroundStyle(ST.Color.black).multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, KeeperConsentType.rowPadding).padding(.bottom, 1)
        }
    }
}
