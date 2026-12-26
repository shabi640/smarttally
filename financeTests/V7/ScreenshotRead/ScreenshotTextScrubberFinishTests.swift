//
//  ScreenshotTextScrubberFinishTests.swift
//  financeTests · v7 · 抹信息：复核第二轮留下的几处小边（P2-1、P2-2、P2-3、19 位银联卡号），第 1.5 轮最后一段
//
//  全部走同步核心 `scrub(_:systemSpans:)`（纯规则，Mac 上确定）。号码、金额一律编的。
//

import Testing
import Foundation
@testable import finance

private typealias Scrub = ScreenshotTextScrubber

private func scrubbed(_ text: String) -> Scrub.Outcome {
    Scrub.scrub(text, systemSpans: [])
}

@Suite("ScreenshotTextScrubber：第 1.5 轮最后一段的小边")
struct ScreenshotTextScrubberFinishTests {

    // MARK: P2-1 超过 20 段不再逐段试的行：整行全抹会带走日期 ⇒ 这一次不发

    @Test func aLineTooLongToTryPieceByPieceNeverLosesItsPrintedDateSilently() {
        let page = "F: 06/12/26 14:05 " + String(repeating: "Tel 4960732 ", count: 21)
        let out = scrubbed(page)
        let keptDate = out.text.contains("06/12/26")
        #expect(keptDate || out.realAmountsChanged, "日期被抹掉了，却没有标成「这一次不发」：\(out.text)")
    }

    @Test func aLineWithManySegmentsAndNoDateIsNotFlagged() {
        let page = "Ref " + String(repeating: "Tel 4960732 ", count: 21)
        let out = scrubbed(page)
        #expect(!out.realAmountsChanged)
        #expect(!out.text.contains("4960732"))
    }

    // MARK: P2-2 全角空格两边是字母或数字就折

    @Test func fullWidthSpaceBetweenLettersAndDigitsFolds() {
        let out = scrubbed("ＮＬ９１　ＡＢＮＡ　０４１７　１６４３　００")
        #expect(!out.text.contains("0417"), "全角 IBAN 带字母组，抹完不许剩原样的 0417：\(out.text)")
        #expect(!out.text.contains("1643"))
    }

    @Test func fullWidthSpaceNextToChineseIsLeftAlone() {
        let text = "合计　１２"
        #expect(Scrub.foldFullWidth(text) == "合计\u{3000}12")
    }

    // MARK: P2-3 号码块以日期开头：日期后面紧跟数字的不算日期；分行号的斜杠、点写法照抹

    @Test func aDateGluedToMoreDigitsIsStillAnAccountNumber() {
        // 点分的 `01.02.20234567` 另有一道「1.02 像金额」的老规矩挡着（`followedByDecimalFraction`），不在这一条里；斜杠、短横写法才走到「以日期开头」。
        for input in ["Konto 31/12/20234567", "Konto 31-12-20234567", "Cuenta: 10/12/20264567"] {
            let out = scrubbed(input)
            #expect(!out.text.contains("4567"), "日期后面还连着数字，不是日期：\(input) → \(out.text)")
        }
    }

    @Test func sortCodesWrittenWithSlashesOrDotsAreScrubbedLikeTheDashedOne() {
        for input in ["Sort code 07/01/16", "Sort code 07.01.16", "Sort code: 07/01/16", "sortcode 07.01.16"] {
            let out = scrubbed(input)
            #expect(out.text.hasSuffix("[number]") && !out.text.contains("07"), "分行号没抹：\(input) → \(out.text)")
        }
        let two = scrubbed("Sort code\n07/01/16")
        #expect(two.text == "Sort code\n[number]", "\(two.text)")
        let table = scrubbed("Sort code\tAmount\n07.01.16\t£25.00")
        #expect(table.text == "Sort code\tAmount\n[number]\t£25.00", "\(table.text)")
    }

    @Test func billWordsFollowedByDatesStayUntouched() {
        for input in ["Cuenta: 10/12/26", "CUENTA\n10/12/2026 14:05", "Cuenta: 10.12.26", "Konto 10.12.2026"] {
            let page = input + "\nTotal 12,50 €"
            #expect(scrubbed(page).text == page, "日期被当成号码抹了：\(input)")
        }
    }

    // MARK: 19 位银联卡号 4-4-4-4-3 跨 TAB / 换行

    @Test func nineteenDigitUnionPayCardAcrossTabsAndNewlinesIsScrubbed() {
        let inputs = [
            "6222 0212 3456\t7890 128",
            "6222 0212 3456 7890\n128",
            "6212\t2600\t0000\t0000\t125",
            "6212\n2600\n0000\n0000\n125",
        ]
        for input in inputs {
            let out = scrubbed("Paid\n" + input + "\nThanks")
            let digits = out.text.filter { $0.isNumber }
            #expect(digits.count < 6, "19 位卡号没抹：\(input) → \(out.text)")
        }
    }

    @Test func nineteenDigitShapeThatFailsLuhnIsLeftAlone() {
        // 前 12 位（三组空格相连）长号码规则本来就抹；过不了 Luhn 的 19 位链不再多抹后面那一截。
        let out = scrubbed("Paid\n6222 0212 3456\t7890 129\nThanks")
        #expect(out.text.contains("7890 129"), "\(out.text)")
    }
}
