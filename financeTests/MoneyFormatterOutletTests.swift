//
//  MoneyFormatterOutletTests.swift
//  financeTests
//
//  B060 · U84（2026-10-18 第二轮 money 单元）：**全 App 印钱只剩 `MoneyFormatter` 一条路**。
//
//  改前（基线 cd017f03）还有 39 处出口直接 `.formatted(.currency(code:))`：负号是 ASCII 连字符 U+002D、
//  千分位在 en_PT 一类地区是 U+00A0，而同一屏的账单行 / 页头走 `MoneyFormatter`（U+2212 / U+202F）——
//  裁定 155「全 App 印钱的地方」那条口径只兑现了一半。迁完之后结构上只剩三处 `.formatted(.currency`
//  （`MoneyFormatter` 自己两句同源兜底 + widget 空月的零位单位），由 `scripts/check-money-locale.py`
//  的零基线门数着。
//
//  这里是那几处出口各自的**会红的读者**。判据只用两件与宿主地区无关的事：
//   · **负数**：真减号 U+2212 在、连字符 U+002D 不在（每个地区都判得出来）；
//   · **≥1000**：等于 `MoneyFormatter.string` 本身（任何地区都成立；在 en_PT 这类把千分位解成
//     U+00A0 的地区上，改前的裸路径会在这一格分家）。
//   ⛔ 不断言绝对的 U+202F —— 那会和跑测试那台机的地区耦合（§7-92 同族）。
//
//  空币种码护栏（计划第 1 步）也在这里：改前 `MoneyFormatter.string(1234.5, code: "")` 会被
//  `NumberFormatter` 回落成**设备地区的币种**（en_PT 上印「€1 234,50」，en_GB 上印「£1,234.50」，
//  macOS 27 宿主探针实测）—— 一笔没有币种的账被编出一个币种。
//

import Testing
import Foundation
@testable import finance

/// 一个串里出现过的码位。
private func scalars(_ text: String) -> Set<UInt32> { Set(text.unicodeScalars.map(\.value)) }
private let realMinus: UInt32 = 0x2212
private let hyphenMinus: UInt32 = 0x002D

/// 负数出口的统一判据：真减号在、连字符不在。
private func recordUnlessRealMinus(_ text: String, _ label: String) {
    if !scalars(text).contains(realMinus) || scalars(text).contains(hyphenMinus) {
        Issue.record("\(label)：负号应是 U+2212、不许出现 U+002D，实际「\(text)」")
    }
}

// MARK: - ① 空币种码护栏

struct MoneyFormatterBlankCodeTests {

    /// 一个串里有没有「币种」的痕迹：货币符号（Unicode Sc 类，含 ¤）或任何字母（ISO 码 / 「US$」）。
    private func fabricatesCurrency(_ text: String) -> Bool {
        text.contains { $0.isCurrencySymbol || $0.isLetter }
    }

    @Test("空币种码：不编造设备地区的币种（string / signedString × 空串 / 空白）")
    func blankCodeOnTheDeviceRegion() {
        for code in ["", " ", "\n"] {
            for value in [1234.5, -1234.5, 0.0, 12.125] {
                let plain = MoneyFormatter.string(value, code: code)
                let signed = MoneyFormatter.signedString(value, code: code)
                for text in [plain, signed] where fabricatesCurrency(text) || text.isEmpty {
                    Issue.record("空币种码编出了币种：code「\(code)」\(value) →「\(text)」")
                }
            }
        }
    }

    @Test("空币种码：固定地区上同样不编造（en_GB / en_PT / de_DE / ja_JP / fr_CH / ar_EG）")
    func blankCodeOnPinnedRegions() {
        for id in ["en_GB", "en_PT", "de_DE", "ja_JP", "fr_CH", "ar_EG"] {
            let f = MoneyFormatter.makeFormatter(code: "", locale: Locale(identifier: id))
            for value in [1234.5, -1234.5, 0.0] {
                let plain = MoneyFormatter.string(value, code: "", using: f)
                let signed = MoneyFormatter.signedString(value, code: "", using: f)
                for text in [plain, signed] where fabricatesCurrency(text) || text.isEmpty {
                    Issue.record("空币种码编出了币种：\(id) \(value) →「\(text)」")
                }
            }
        }
    }

    @Test("空币种码：数位按两位小数、负号仍是真减号、正号镜像照旧")
    func blankCodeKeepsTheGuards() {
        for id in ["en_GB", "en_PT", "de_DE"] {
            let f = MoneyFormatter.makeFormatter(code: "", locale: Locale(identifier: id))
            let plain = MoneyFormatter.string(1234.5, code: "", using: f)
            #expect(String(plain.filter { $0.isASCII && $0.isNumber }) == "123450")
            recordUnlessRealMinus(MoneyFormatter.string(-1234.5, code: "", using: f), "空币种码负数 \(id)")
            let signed = MoneyFormatter.signedString(30, code: "", using: f)
            #expect(signed.hasPrefix("+"))
            #expect(MoneyFormatter.signedString(0, code: "", using: f) == MoneyFormatter.string(0, code: "", using: f))
        }
    }

    @Test("有币种码的出口一个字节没动（护栏只拦空码）")
    func realCodesAreUntouched() {
        for id in ["en_GB", "en_PT", "de_DE", "ja_JP"] {
            let locale = Locale(identifier: id)
            for code in ["GBP", "EUR", "JPY", "KWD"] {
                let f = MoneyFormatter.makeFormatter(code: code, locale: locale)
                #expect(f.numberStyle == .currency)
                #expect(f.currencyCode == code)
            }
        }
    }
}

// MARK: - ② 迁过来的出口：负数 / ≥1000 两个判别读者

struct MoneyFormatterOutletTests {

    @Test("助手确认卡的 .money 与设置页预算值同一出口（MoneyFormatter.string）")
    func configValueMoneyMatchesTheSettingsRow() {
        for (value, code) in [(-1234.5, "GBP"), (1234.5, "EUR"), (12.125, "GBP"), (850.0, "GBP"), (2500.0, "JPY")] {
            for lang in ["zh-Hans", "en"] {
                #expect(ConfigValue.money(value, code: code).text(lang) == MoneyFormatter.string(value, code: code))
            }
        }
        recordUnlessRealMinus(ConfigValue.money(-1234.5, code: "GBP").text("en"), "ConfigValue.money 负数")
    }

    @Test("助手流水：负额那一笔的标题里是真减号（记 / 撤两句）")
    func actionLogNegativeEntryTitle() {
        let entry = LoggedEntryPayload(transactionID: UUID().uuidString, merchant: "Tesco", amount: -12.5,
                                       currency: "GBP", category: "Groceries", date: Date())
        let money = MoneyFormatter.string(-12.5, code: "GBP")
        for key in [AssistantActionRecord.logEntryKey, AssistantActionRecord.logEntryUndoKey] {
            let record = AssistantActionRecord(key: key, changes: [], entry: entry)
            for lang in ["zh-Hans", "en"] {
                let title = record.title(lang)
                #expect(title.contains(money))
                recordUnlessRealMinus(title, "助手流水标题 \(key) \(lang)")
            }
        }
    }

    @Test("快捷指令确认摘要：金额那一行走 MoneyFormatter（负数真减号、≥1000 同串）")
    func logSentenceSummaryMoneyLine() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        let now = calendar.date(from: DateComponents(year: 2026, month: 10, day: 18, hour: 12))!
        for amount in [-4.5, 1234.5] {
            let draft = LedgerSentenceDraft(merchant: "Starbucks", amount: amount, amountToken: nil,
                                            amountCandidateCount: 1, currency: "GBP", day: .today,
                                            daySaid: false, category: "Dining")
            for lang in ["zh-Hans", "en"] {
                let text = LogSentenceIntent.summaryText(draft, lang: lang, now: now, calendar: calendar)
                let line = text.split(separator: "\n").first { $0.hasPrefix("💰") }.map(String.init) ?? ""
                #expect(line == "💰 " + MoneyFormatter.string(amount, code: "GBP"))
                if amount < 0 { recordUnlessRealMinus(line, "确认摘要金额行 \(lang)") }
            }
        }
    }

    @Test("草稿确认卡：localizedAmount 走 MoneyFormatter（负数真减号、≥1000 同串）")
    func draftCardLocalizedAmount() {
        for (amount, code) in [(-12.5, "GBP"), (1234.5, "EUR"), (4228.0, "JPY")] {
            let snapshot = DraftCardSnapshot(token: "t", amountText: DraftAudit.formatAmount(amount),
                                             currency: code, merchant: "M", category: "Dining",
                                             dateText: "2026-10-18", tier: .zero, focus: nil,
                                             flagged: [], edited: [], reasons: [:], candidates: [:],
                                             showRememberToggle: false, rememberCategory: false,
                                             failureText: nil)
            #expect(snapshot.localizedAmount == MoneyFormatter.string(amount, code: code))
            if amount < 0 { recordUnlessRealMinus(snapshot.localizedAmount, "草稿卡金额") }
        }
    }

}
