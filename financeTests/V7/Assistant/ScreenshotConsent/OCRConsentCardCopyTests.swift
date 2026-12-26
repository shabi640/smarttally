//
//  OCRConsentCardCopyTests.swift
//  financeTests · 下一版 · 截图记账交给掌柜 AI 读 · 同意卡上的字（所有者 2026-12-06 题 490–496「都按推荐」，方案 §5.0 / §5.1 的定稿）
//
//  钉的是：① 美国那张卡「会发出去」第 6 小行（中英逐字）、「不会发」带上「截图本身」（中英逐字）；② 内地那张卡一字不动（不带第 6 行、「不会发」是旧字；
//  不带区的老函数 `sentLines(_:)` / `notSent(_:)` 仍是内地那几句）；③ 页眉右边：第一次摆的「只问这一次」、再摆的「新加了一行」（中英逐字），按卡的 `reprompt` 取；
//  ④ 卡上排出来的各行跟卡的区走（行数不变，只变字）；⑤ 新字不点名供应商、英文没有弯引号；⑥ 第 6 小行在窄屏上末行不留孤字（和 `SmallConsentStackTests` 对前五小行的同一个判法）。
//  ⛔ 这一件的字只用任务书 §3 的定稿，逐字照抄：改字时先改所有者那边的定稿，再改这里。
//  ⚠️ 写的时候这台机器不归写手：没编译、没跑。⑥ 是第一次量那一行，要是红了，看是不是真的孤字（卡上第 6 行是新写的一行）。
//  跑法：`bash scripts/v7/test.sh financeTests/OCRConsentCardCopyTests`
//

import Testing
import Foundation
@testable import finance

@Suite(.v7Serial) @MainActor
struct OCRConsentCardCopyTests {

    private static let langs = ["zh-Hans", "en"]

    // MARK: - ① 美国那张卡：第 6 小行、「不会发」

    @Test func theSixthLineIsVerbatim() {
        #expect(AssistantConsentCopy.sentScreenshotLine("zh-Hans")
                == "截图记账：Apple 智能用不了时，截图里认出的文字（认得出的邮箱、电话、地址和长串号码先抹掉）和你的店名，给掌柜 AI 读出这一笔")
        #expect(AssistantConsentCopy.sentScreenshotLine("en")
                == "Scan & Log when Apple Intelligence isn't available: the screenshot's text (emails, phone numbers, addresses and long numbers the phone recognises are removed first) and your shop names, for Keeper AI to read the payment")
    }

    @Test func theUsCardHasSixSentLinesAndTheSixthIsLast() {
        for lang in Self.langs {
            let base = AssistantConsentCopy.sentLines(lang)
            let us = AssistantConsentCopy.sentLines(.us, lang)
            #expect(base.count == 5)
            #expect(us.count == 6)
            #expect(Array(us.prefix(5)) == base, "前五小行一字不动")
            #expect(us.last == AssistantConsentCopy.sentScreenshotLine(lang))
            #expect(AssistantConsentCopy.sent(.us, lang).value == us.joined(separator: "\n"))
            #expect(AssistantConsentCopy.sent(.us, lang).label == AssistantConsentCopy.sent(lang).label, "行名不变")
        }
    }

    @Test func theUsNeverSentLineSaysTheScreenshotItself() {
        #expect(AssistantConsentCopy.notSent(.us, "zh-Hans").value == "整本账 · 备份 · 小票照片 · 截图本身")
        #expect(AssistantConsentCopy.notSent(.us, "en").value == "the whole ledger · backups · photos · the screenshot itself")
        for lang in Self.langs {
            #expect(AssistantConsentCopy.notSent(.us, lang).label == AssistantConsentCopy.notSent(lang).label, "行名不变")
        }
    }

    // MARK: - ② 内地那张卡一字不动

    @Test func theMainlandCardKeepsTheOldWords() {
        for lang in Self.langs {
            #expect(AssistantConsentCopy.sentLines(.cn, lang) == AssistantConsentCopy.sentLines(lang))
            #expect(AssistantConsentCopy.sentLines(.cn, lang).count == 5, "内地卡没有第 6 小行")
            #expect(AssistantConsentCopy.sent(.cn, lang).value == AssistantConsentCopy.sent(lang).value)
            let notSent = AssistantConsentCopy.notSent(.cn, lang)
            #expect(notSent.value == AssistantConsentCopy.notSent(lang).value)
            #expect(notSent.label == AssistantConsentCopy.notSent(lang).label)
        }
        // 不带区的老函数仍是旧字（内地那张卡用的就是它们；`CNConsentCopyTests` 照旧钉着）
        #expect(AssistantConsentCopy.notSent("zh-Hans").value == "整本账 · 备份 · 小票照片")
        #expect(AssistantConsentCopy.notSent("en").value == "the whole ledger · backups · photos")
        for lang in Self.langs {
            for line in AssistantConsentCopy.sentLines(.cn, lang) where line.contains("截图记账") || line.contains("Scan & Log") {
                Issue.record("内地卡上不该有截图记账那一行：\(line)")
            }
        }
    }

    // MARK: - ③ 页眉右边

    @Test func theHeaderWordsAreVerbatim() {
        #expect(AssistantConsentCopy.tag("zh-Hans") == "只问这一次 · 设置里能关")
        #expect(AssistantConsentCopy.tag("en") == "ASKED ONCE · OFF IN SETTINGS")
        #expect(AssistantConsentCopy.tag(reprompt: false, "zh-Hans") == "只问这一次 · 设置里能关")
        #expect(AssistantConsentCopy.tag(reprompt: false, "en") == "ASKED ONCE · OFF IN SETTINGS")
        #expect(AssistantConsentCopy.tag(reprompt: true, "zh-Hans") == "新加了一行 · 设置里能关")
        #expect(AssistantConsentCopy.tag(reprompt: true, "en") == "ONE LINE ADDED · OFF IN SETTINGS")
    }

    @Test func theCardReadsItsHeaderFromItsRepromptFlag() {
        for lang in Self.langs {
            let first = KeeperConsentCardModel(onDeviceReady: true, region: .us)
            let again = KeeperConsentCardModel(onDeviceReady: true, region: .us, reprompt: true)
            #expect(first.reprompt == false, "不传 = 第一次摆的")
            #expect(KeeperConsentCardText.tag(first, lang: lang) == AssistantConsentCopy.tag(lang))
            #expect(KeeperConsentCardText.tag(again, lang: lang) == AssistantConsentCopy.tag(reprompt: true, lang))
            #expect(KeeperConsentCardText.tag(first, lang: lang) != KeeperConsentCardText.tag(again, lang: lang))
        }
    }

    // MARK: - ④ 卡上排出来的各行

    @Test func theCardRowsFollowTheRegionAndKeepTheirCount() {
        for lang in Self.langs {
            let us = KeeperConsentCardText.lines(KeeperConsentCardModel(onDeviceReady: true, region: .us), lang: lang)
            let again = KeeperConsentCardText.lines(KeeperConsentCardModel(onDeviceReady: true, region: .us, reprompt: true), lang: lang)
            let cn = KeeperConsentCardText.lines(KeeperConsentCardModel(onDeviceReady: true, region: .cn), lang: lang)
            #expect(us.count == 7)
            #expect(cn.count == 7)
            #expect(us.map(\.label) == cn.map(\.label))
            #expect(us.map(\.kind) == cn.map(\.kind), "排法不变：还是一行上下排 + 六行别的")
            #expect(us[0].lines == AssistantConsentCopy.sentLines(.us, lang))
            #expect(us[0].lines.count == 6)
            #expect(us[1].lines == [AssistantConsentCopy.notSent(.us, lang).value])
            #expect(cn[0].lines.count == 5)
            #expect(cn[1].lines == [AssistantConsentCopy.notSent(lang).value])
            #expect(again == us, "再摆的那张只有页眉换字，各行和第一次摆的美国卡一样")
        }
    }

    // MARK: - ⑤ 不点名、英文直引号

    @Test func theNewWordsNameNoVendorAndHaveNoCurlyQuotes() {
        let vendors = ["anthropic", "claude", "cloudflare", "alibaba", "阿里", "qwen", "千问", "通义"]
        for lang in Self.langs {
            let texts: [String] = [AssistantConsentCopy.sentScreenshotLine(lang),
                                   AssistantConsentCopy.notSent(.us, lang).value,
                                   AssistantConsentCopy.tag(reprompt: true, lang)]
            for text in texts {
                let lower = text.lowercased()
                for word in vendors where lower.contains(word) {
                    Issue.record("同意卡上不点名：\(word)（\(text)）")
                }
                #expect(text == ST.straightQuotes(text), "没有弯引号")
            }
        }
    }

    // MARK: - ⑥ 窄屏上第 6 小行的末行不是孤字

    /// 末行是不是孤字：判法同 `SmallConsentStackTests.endsOnAnOrphan`（中文 = 只剩一个汉字；英文 = 只剩一个 ≤ 6 个字母的词或一个数）。
    private func endsOnAnOrphan(_ last: String, english: Bool) -> Bool {
        if english { return !last.contains(" ") && STFold.isOrphan(STFold.classify(last)) }
        return last.filter { !STFold.closePunct.contains($0) }.count < 2
    }

    @Test func theSixthLineEndsOnNoOrphanOnTheNarrowAndWideCards() {
        // 卡内宽：SE 375 → 269、393 → 287、402 → 296（`SmallConsentStackTests` 头上写的、I/plan.md A4 量过）。
        for (lang, english) in [("zh-Hans", false), ("en", true)] {
            let line = AssistantConsentCopy.sentScreenshotLine(lang)
            for width in [269.0, 287.0, 296.0] as [CGFloat] {
                let rows = SmallFoldRows.rows(line, KeeperConsentType.value(english: english), in: width, orphans: true)
                #expect(rows.count >= 1)
                #expect(!endsOnAnOrphan(rows.last ?? "", english: english), "第 6 小行在卡内宽 \(Int(width)) 上末行不能是孤字")
            }
        }
    }
}
