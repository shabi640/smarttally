//
//  HVConsentLayoutTests.swift
//  financeTests · v7 hide-vendor-names（2026-11-18 第八轮，设计 UI-SPEC §3.29 第 8 件，总控准：三件事加的字把英文卡撑出一屏）：同意卡（稿图 88）换排法
//
//  钉住（字一个不改，只管排法与留白）：
//  · 值超过一行的四行（发到哪 / 留多久 / AI 会出错 / 先不用）是「行名打头，字接着排」（`.run`）；不会发、联网要订阅仍左右排，会发出去仍上下排，
//    隐私政策仍是链接行；行里的字仍取自 `AssistantConsentCopy`；
//  · 英文各行值的行距 1.38、中文 1.5（左右排、上下排、链接行、行名打头接着排都走同一处；行名打头那一行的行名行高 16.5 / 英文 15.18）；
//  · 行名和值之间正好空 8：值那一段开头一截透明占位（一个不换行空格 + 补的字距，宽 = 行名在粗 12 下的宽 + 8），行名是叠在左上角的另一个 `Text`（粗 12），
//    值整段一种字样（第一行的行盒不被行名撑高；11-18 实拍后返工，原来是行名和值拼进同一个 `Text`）；
//  · 同意卡的卡底留白 12、两颗钮上面的空 8；别的确认小票（共用 `KeeperConfirmPaperStyle`、`KeeperCardButtons`）的默认值仍是 16 与 10。
//  ⛔ 不跑界面、不量像素：像素对稿图那一步归实拍。
//

import Testing
import Foundation
import SwiftUI
@testable import finance

@Suite(.v7Serial) @MainActor
struct HVConsentLayoutTests {

    private func close(_ a: CGFloat, _ b: CGFloat, _ eps: CGFloat = 0.001) -> Bool { abs(a - b) < eps }

    // MARK: - 哪几行是哪种排法

    @Test(arguments: ["zh-Hans", "en"])
    func theFourMultiLineRowsRunOnAfterTheirLabel(_ lang: String) {
        let card = KeeperConsentCardModel(onDeviceReady: true)
        let never = KeeperConsentPriceLine.lines(card, lang: lang, snapshot: SubscriptionFixture.never.snapshot)
        #expect(never.map(\.kind) == [.stacked, .sideBySide, .run, .run, .run, .link, .sideBySide, .run])
        let subscribed = KeeperConsentPriceLine.lines(card, lang: lang, snapshot: SubscriptionFixture.active.snapshot)
        #expect(subscribed.map(\.kind) == [.stacked, .sideBySide, .run, .run, .run, .link, .run])
    }

    /// 字一个没动：每一行的行名和值照旧取自 `AssistantConsentCopy`。
    @Test(arguments: ["zh-Hans", "en"])
    func theWordsOnTheRowsAreTheCopysWords(_ lang: String) {
        let card = KeeperConsentCardModel(onDeviceReady: true)
        let rows = KeeperConsentCardText.lines(card, lang: lang)
        #expect(rows.count == 7)
        guard rows.count == 7 else { return }
        let sentTo = AssistantConsentCopy.sentTo(lang)
        let kept = AssistantConsentCopy.keptFor(lang)
        let wrong = AssistantConsentCopy.canBeWrong(lang)
        let decline = AssistantConsentCopy.declineMeans(onDeviceReady: true, lang)
        #expect(rows[2].label == sentTo.label)
        #expect(rows[2].value == sentTo.value)
        #expect(rows[3].label == kept.label)
        #expect(rows[3].value == kept.value)
        #expect(rows[4].label == wrong.label)
        #expect(rows[4].value == wrong.value)
        #expect(rows[6].label == decline.label)
        #expect(rows[6].value == decline.value)
        #expect(rows[0].lines == AssistantConsentCopy.sentLines(.us, lang), "美国那张卡：五小行 + 截图记账那一小行（下一版）")
    }

    // MARK: - 行距

    @Test func theEnglishValueLineHeightIs138AndChineseStays15() {
        #expect(close(KeeperConsentType.valueLineHeight(english: true), 1.38))
        #expect(close(KeeperConsentType.valueLineHeight(english: false), 1.5))
        let en = KeeperConsentType.value(english: true)
        let zh = KeeperConsentType.value(english: false)
        #expect(close(en.lineHeight, 1.38))
        #expect(close(zh.lineHeight, 1.5))
        #expect(close(en.size, 11) && close(zh.size, 11))
        // 行盒高：11 × 1.38 = 15.18、11 × 1.5 = 16.5（kit.css `.kv.run b` 的行高 15.18 / 16.5 就是这两个数）
        #expect(close(en.lineBox, 15.18))
        #expect(close(zh.lineBox, 16.5))
    }

    /// 链接行那一格的三种字样（同意之前请看 / 到了美国怎么保护 / ›）跟着同一处：英文 1.38、中文 1.5。
    @Test func theLinkRowValueUsesTheSameLineHeight() {
        for english in [true, false] {
            let expected: CGFloat = english ? 1.38 : 1.5
            #expect(close(KeeperConsentLinkValue.leadType(english: english).lineHeight, expected))
            #expect(close(KeeperConsentLinkValue.linkType(english: english).lineHeight, expected))
            #expect(close(KeeperConsentLinkValue.arrowType(english: english).lineHeight, expected))
        }
    }

    /// 行名打头那一行的行名：sans 粗 12，行高 16.5（英文 15.18），和同一行里值的行高一样 ⇒ 一段里每一行一样高。
    @Test func theRunLabelIsBold12WithTheSameLineBoxAsTheValue() {
        for english in [true, false] {
            let label = KeeperConsentType.runLabel(english: english)
            #expect(close(label.size, 12))
            #expect(label.face == .sans(.bold))
            #expect(close(label.lineBox, KeeperConsentType.value(english: english).lineBox, 0.01))
        }
        #expect(close(KeeperConsentType.runLabel(english: false).lineBox, 16.5, 0.01))
        #expect(close(KeeperConsentType.runLabel(english: true).lineBox, 15.18, 0.01))
    }

    // MARK: - 行名和值之间的 8

    /// 值那一段第一行要给行名让出的宽 = 行名在粗 12 下的宽 + 8：占位空格本身的宽 + 补的字距正好等于它（中英、几个不同长度的行名都量）。
    @Test func theLeadBeforeTheValueIsTheLabelWidthPlusEight() {
        #expect(close(KeeperConsentType.runGap, 8))
        let labels: [(english: Bool, label: String)] = [(false, "发到哪"), (false, "留多久"), (false, "AI 会出错"), (false, "先不用"),
                                                         (true, "Sent to"), (true, "Kept for"), (true, "AI can be wrong"), (true, "Not now")]
        for item in labels {
            let valueType = KeeperConsentType.value(english: item.english)
            let labelWidth = STMeasure.width(item.label, KeeperConsentType.runLabel(english: item.english))
            let lead = KeeperConsentRunText.leadWidth(label: item.label, english: item.english)
            #expect(close(lead, labelWidth + 8), "「\(item.label)」让出的宽应该是行名宽 \(labelWidth) + 8，实际 \(lead)")
            let natural = STMeasure.width(KeeperConsentRunText.gapCharacter, valueType)
            let tracking = KeeperConsentRunText.gapTracking(label: item.label, english: item.english)
            #expect(natural > 0 && natural < lead, "不换行空格本身的宽要小于要让出的宽，才补得到")
            #expect(close(natural + tracking, lead), "「\(item.label)」空格宽 \(natural) + 字距 \(tracking) 应该正好 \(lead)")
        }
        #expect(KeeperConsentRunText.gapCharacter == "\u{00A0}", "用不换行空格：行名和值的第一个词之间不能断开")
    }

    /// 值那一段的构成：一截透明占位（不换行空格 + 补的字距）、值（整段一种字样：不另设字体、字色、字距）、防孤字的隐形尾巴。
    /// 行名不在这一段里（它是叠在左上角的另一个 `Text`），所以这一段的每一行行盒都是值的 16.5 / 15.18，第一行不会被粗 12 的行名撑高。
    @Test func theValueTextIsLeadThenValueWithOneFont() {
        let label = "先不用"
        let value = "先用手机自带的 Apple 智能，能办的少一些；点招牌手记、搜索、账本照常"
        let text = KeeperConsentRunText.attributed(label: label, value: value, english: false)
        let pieces = text.runs.map { (String(text[$0.range].characters), $0.font, $0.tracking, $0.foregroundColor) }
        #expect(pieces.count == 3, "占位 / 值 / 隐形尾巴")
        guard pieces.count == 3 else { return }
        #expect(pieces[0].0 == KeeperConsentRunText.gapCharacter)
        #expect(pieces[0].1 == nil, "占位用整段的值字样，不另设字体")
        if let tracking = pieces[0].2 {
            #expect(close(tracking, KeeperConsentRunText.gapTracking(label: label, english: false)))
        } else {
            Issue.record("占位那一截没有补字距")
        }
        #expect(pieces[0].3 != nil, "占位是透明的")
        #expect(pieces[1].0 == value)
        #expect(pieces[1].1 == nil, "值那一截不另设字体，用整段的正文字")
        #expect(pieces[1].2 == nil)
        #expect(pieces[1].3 == nil)
        #expect(!String(text.characters).contains(label), "行名不在值那一段里")
        #expect(String(text.characters) == KeeperConsentRunText.gapCharacter + value + " x")
    }

    /// 行名叠在值那一段的左上角、按首行基线对齐（叠层不参与排版，行高由值那一段定）。
    @Test func theLabelSitsOnTheFirstBaselineAtTheLeadingEdge() {
        #expect(KeeperConsentRunText.alignment == Alignment(horizontal: .leading, vertical: .firstTextBaseline))
    }

    // MARK: - 卡底留白与钮上的空

    @Test func theConsentCardHasABottomPaddingOf12AndButtonsGapOf8() {
        #expect(close(KeeperConsentType.paperBottom, 12))
        #expect(close(KeeperConsentType.buttonsTop, 8))
        #expect(close(KeeperConsentCardView.paperStyle.bottom, 12), "同意卡那张纸的卡底留白")
        let card = KeeperConsentCardModel(onDeviceReady: true)
        for lang in ["zh-Hans", "en"] {
            let buttons = KeeperConsentFoot.buttonsRow(model: card, lang: lang)
            #expect(close(buttons.top, 8), "同意卡两颗钮上面的空")
            #expect(buttons.items.count == 2)
        }
    }

    /// 别的确认小票一个像素不变：卡底留白仍 16、钮上的空仍 10（不传参数就是这两个默认值）。
    @Test func otherCardsKeepTheirOldBottomPaddingAndButtonsGap() {
        #expect(close(KeeperConfirmPaperStyle.defaultBottom, 16))
        #expect(close(KeeperConfirmPaperStyle().bottom, 16))
        #expect(close(KeeperCardButtons.defaultTop, 10))
        #expect(close(KeeperCardButtons(items: []).top, 10))
        #expect(close(KeeperCardButtons(items: [KeeperCardButtonSpec("好", style: .lime)]).top, 10))
    }
}
