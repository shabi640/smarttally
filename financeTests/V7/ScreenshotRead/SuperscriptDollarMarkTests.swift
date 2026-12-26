//
//  SuperscriptDollarMarkTests.swift
//  financeTests
//
//  下一版 · 截图发 Claude 那一轮核出来的毛病（方案 §2.3a 第 6 条）：
//  还原上标便士那一步（`DraftAudit.normalizeSuperscriptPrices`）的规矩是「`£` / `$` / `€` 后面紧跟数字」，
//  `NT$285` / `HK$128` / `R$ 150` 里的 `$` 也中；整页没有一个带两位小数的价格时，`NT$285` 变成 `NT$2.85`
//  （台币平时没有小数，等于每张台湾的截图第一选择都是错的）。
//
//  修法：整数位还原跳过这样的匹配 —— `$` 前面紧挨着的那一串字母（向左取到非字母为止）整串是
//  `CurrencyMarks.unambiguous` 里一个「字母 + `$`」记号的字母部分（NT、HK、R、US、CA、A、S……）。
//  别的字母串（识字吞空格后粘在 `$` 前的词：Was / Tax / TOTAL……）照旧还原、照旧提醒。
//  修之前（照旧代码推演，没跑过）：`Total\tNT$285` → `Total\tNT$2.85`（changed = true）、
//  `總計\tHK$128` → `總計\tHK$1.28`、`Total R$ 150` → `Total R$1.50`（符号和数字之间的空格被一起吃掉）。
//
//  这里钉三头：表里的字母记号后面不动；原来那几种（`£` / `€` / 单独的 `$` / 粘着别的词的 `$`）照旧还原；
//  还盖不住的几种写法钉住今天的样子（不是「应该这样」，是「这一笔没管」）。
//

import Testing
import Foundation
@testable import finance

struct SuperscriptDollarMarkTests {

    @Test("NT$285 / HK$128 / R$ 150：整页只有整数价，也不当成上标便士，一个字不改")
    func integerPricesWithLetterDollarMarksStayUntouched() {
        let pages: [String] = [
            "Total\tNT$285",
            "總計\tHK$128",
            "Total R$ 150",
            "Subtotal NT$1280",
            "全聯福利中心\n牛奶 NT$285\n運費 NT$60\n合計 NT$345",
        ]
        for page in pages {
            let result = DraftAudit.normalizeSuperscriptPrices(page)
            #expect(!result.changed)
            #expect(result.text == page)
        }
    }

    @Test("不还原之后，金额候选里是 285，不是 2.85")
    func mentionsKeepTheWholeNumber() {
        let text = DraftAudit.normalizeSuperscriptPrices("Total\tNT$285").text
        let values: [Double] = DraftAudit.moneyMentions(in: text).map(\.value)
        #expect(values.contains(285))
        #expect(!values.contains(2.85))
    }

    @Test("原来的还原照旧：£ / € / 单独的 $ 后面的上标便士")
    func plainMarksAreStillRestored() {
        let cases: [(page: String, expected: String)] = [
            ("Subtotal £4228", "Subtotal £42.28"),
            ("Subtotal €4228", "Subtotal €42.28"),
            ("Subtotal $4228", "Subtotal $42.28"),
            ("$4228", "$42.28"),
            ("Total: $4228", "Total: $42.28"),
        ]
        for c in cases {
            let result = DraftAudit.normalizeSuperscriptPrices(c.page)
            #expect(result.changed)
            #expect(result.text == c.expected)
        }
    }

    @Test("粘在 $ 前面的别的词照旧还原、照旧提醒：Was / Now / Due / Tax / Fee / Tip / TOTAL")
    func wordsGluedToTheDollarAreStillRestored() {
        let cases: [(page: String, expected: String)] = [
            ("Was$4228", "Was$42.28"),
            ("Now$4228", "Now$42.28"),
            ("Due$4228", "Due$42.28"),
            ("Tax$4228", "Tax$42.28"),
            ("Fee$4228", "Fee$42.28"),
            ("Tip$4228", "Tip$42.28"),
            ("TOTAL$4228", "TOTAL$42.28"),
        ]
        for c in cases {
            let result = DraftAudit.normalizeSuperscriptPrices(c.page)
            #expect(result.changed)
            #expect(result.text == c.expected)
        }
    }

    @Test("跳过是逐个匹配的，不是整页：同一页上 £4228 照还原，NT$285 不动")
    func skipIsPerMatchNotPerPage() {
        let result = DraftAudit.normalizeSuperscriptPrices("Subtotal £4228\nShipping NT$285")
        #expect(result.changed)
        #expect(result.text == "Subtotal £42.28\nShipping NT$285")
    }

    @Test("副作用（已知、钉在这里，别当成漏洞）：表里的 US$ / CA$ / A$ / S$ / C$ / CDN$ / AUS$ 后面的上标便士也不再还原")
    func otherMarksInTheTableAreSkippedToo() {
        let pages: [String] = [
            "Total US$4228",
            "Total CA$4228",
            "Total A$4228",
            "Total S$4228",
            "Total C$4228",
            "Total CDN$4228",
            "Total AUS$4228",
        ]
        for page in pages {
            let result = DraftAudit.normalizeSuperscriptPrices(page)
            #expect(!result.changed)
            #expect(result.text == page)
        }
    }

    @Test("已知盖不住、这一笔不改：今天的样子钉在这里（NT $285 / 裸 $285 / TotalNT$285 / 表外的 NTD$ TWD$）")
    func knownUncoveredShapesAreStillRestored() {
        let cases: [(page: String, expected: String)] = [
            ("Total NT $285", "Total NT $2.85"),
            ("Total\t$285", "Total\t$2.85"),
            ("TotalNT$285", "TotalNT$2.85"),
            ("Total NTD$285", "Total NTD$2.85"),
            ("Total TWD$285", "Total TWD$2.85"),
        ]
        for c in cases {
            let result = DraftAudit.normalizeSuperscriptPrices(c.page)
            #expect(result.changed)
            #expect(result.text == c.expected)
        }
    }
}
