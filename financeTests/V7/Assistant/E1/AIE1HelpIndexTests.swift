//
//  AIE1HelpIndexTests.swift
//  financeTests · v7 AI 接口批 · 单元 E1：帮助的本地检索（`AssistantHelpIndex`）
//
//  两类：① 手搓的几节小数据上钉检索的规则（词元化、同义归一、权重、area、limit、找不到回空、removed 原样带出）；
//  ② 打包的那份 `AssistantHelp.json` 上钉「怎么改账期 / 结账日在哪设」这类同义说法落在同一节，并拿 `build-help.py` 抽样出来的
//  问法（`HelpEvalSample.json`）对拍：Swift 这边每一条的第一名必须和 Python 那边算的一模一样，命中率不低于阈值。
//  跑法：`bash scripts/v7/test.sh financeTests/AIE1HelpIndexTests`
//

import Testing
import Foundation
@testable import finance

private final class E1BundleToken {}

@Suite(.v7Serial) @MainActor
struct AIE1HelpIndexTests {

    // MARK: 手搓的小数据

    static func section(_ id: String, area: String = "settings", zh: String, en: String, bodyZh: String, bodyEn: String,
                        keysZh: [String] = [], keysEn: [String] = [], page: String? = nil, removed: Bool = false) -> AssistantHelpSection {
        AssistantHelpSection(id: id, area: area, title: AssistantHelpText(zh: zh, en: en),
                             paras: [.init(label: nil, body: AssistantHelpText(zh: bodyZh, en: bodyEn)),
                                     .init(label: nil, body: AssistantHelpText(zh: bodyZh + "二", en: bodyEn + " two"))],
                             page: page, removed: removed, keysZh: keysZh, keysEn: keysEn, related: [])
    }

    static var small: AssistantHelpIndex {
        AssistantHelpIndex(sections: [
            section("period.set_billing_day", zh: "结账日", en: "Month start",
                    bodyZh: "一个月从几号开始算。", bodyEn: "Which day a month starts on.",
                    keysZh: ["结账日", "账期", "月初从几号开始"], keysEn: ["billing day", "month start"], page: "sheet_billing_day"),
            section("export.csv", area: "export", zh: "导出 CSV", en: "Export CSV",
                    bodyZh: "把全部小票导出成表格。", bodyEn: "Export every receipt as a table.",
                    keysZh: ["导出", "表格"], keysEn: ["export", "spreadsheet"]),
            section("removed.app_lock", area: "removed", zh: "App 锁", en: "App lock",
                    bodyZh: "这一版没有 App 锁了。", bodyEn: "This version has no app lock.",
                    keysZh: ["App 锁", "面容解锁"], keysEn: ["app lock", "face id"], removed: true),
        ])
    }

    // MARK: 词元化

    @Test func tokenizerSplitsChineseIntoBigramsAndDropsFillers() {
        #expect(AssistantHelpIndex.tokenize("怎么改账期") == ["改账", "账期"])
        #expect(AssistantHelpIndex.tokenize("结账日在哪设") == ["结账", "账日", "设"])
        #expect(AssistantHelpIndex.tokenize("为什么半夜记的账算昨天") == ["半夜", "夜记", "账算", "算昨", "昨天"])
    }

    @Test func tokenizerFoldsSynonymsAndStemsEnglish() {
        #expect(AssistantHelpIndex.tokenize("怎么改分类") == ["改店"])
        #expect(AssistantHelpIndex.tokenize("Closing the categories") == ["clos", "shop"])
        #expect(AssistantHelpIndex.tokenize("receipts") == AssistantHelpIndex.tokenize("receipt"))
        #expect(AssistantHelpIndex.stem("closed") == AssistantHelpIndex.stem("closing"))
        #expect(AssistantHelpIndex.tokenize("22:00 reminder").first == "22")
    }

    // MARK: 手搓数据上的检索

    @Test func chineseAndEnglishEachFindTheirSection() {
        let index = Self.small
        #expect(index.search("结账日在哪设", lang: "zh-Hans").first?.id == "period.set_billing_day")
        #expect(index.search("怎么改账期", lang: "zh-Hans").first?.id == "period.set_billing_day")
        #expect(index.search("how do I change the month start", lang: "en").first?.id == "period.set_billing_day")
        #expect(index.search("导出表格", lang: "zh-Hans").first?.id == "export.csv")
        #expect(index.search("export to a spreadsheet", lang: "en").first?.id == "export.csv")
    }

    @Test func hitTextIsTheFirstParaInTheAskedLanguageAndCarriesPageAndRemoved() throws {
        let index = Self.small
        let zh = try #require(index.search("结账日", lang: "zh-Hans").first)
        #expect(zh.text == "一个月从几号开始算。")
        #expect(zh.title == "结账日")
        #expect(zh.page == "sheet_billing_day")
        #expect(zh.removed == false)
        let en = try #require(index.search("billing day", lang: "en").first)
        #expect(en.text == "Which day a month starts on.")
        #expect(en.title == "Month start")
        let lock = try #require(index.search("App 锁", lang: "zh-Hans").first)
        #expect(lock.id == "removed.app_lock")
        #expect(lock.removed)
        #expect(lock.page == nil)
    }

    @Test func noMatchReturnsEmptyNotAGuess() {
        let index = Self.small
        #expect(index.search("今天天气怎么样", lang: "zh-Hans").isEmpty)
        #expect(index.search("tell me a joke about elephants", lang: "en").isEmpty)
        #expect(index.search("", lang: "zh-Hans").isEmpty)
        #expect(index.search("？？？", lang: "zh-Hans").isEmpty)
        #expect(AssistantHelpIndex(sections: []).search("结账日", lang: "zh-Hans").isEmpty)
    }

    @Test func areaNarrowsTheSearchAndLimitIsClamped() {
        let index = Self.small
        #expect(index.search("导出", area: "settings", lang: "zh-Hans").isEmpty)
        #expect(index.search("导出", area: "export", lang: "zh-Hans").first?.id == "export.csv")
        // limit 0 / 负数 → 至少 1 条；9 → 最多 3 条
        #expect(index.search("结账日 导出 App 锁", limit: 0, lang: "zh-Hans").count == 1)
        #expect(index.search("结账日 导出 App 锁", limit: -4, lang: "zh-Hans").count == 1)
        #expect(index.search("结账日 导出 App 锁", limit: 9, lang: "zh-Hans").count <= 3)
        #expect(index.search("结账日 导出 App 锁", limit: 3, lang: "zh-Hans").count == 3)
    }

    @Test func searchIsDeterministic() {
        let index = Self.small
        let first = index.search("结账日 导出 App 锁", limit: 3, lang: "zh-Hans").map(\.id)
        for _ in 0..<5 { #expect(index.search("结账日 导出 App 锁", limit: 3, lang: "zh-Hans").map(\.id) == first) }
    }

    @Test func partWalksTheParasAndStopsAtTheEnd() throws {
        let index = Self.small
        let one = try #require(index.part("period.set_billing_day", 1, lang: "zh-Hans"))
        #expect(one.title == "结账日")
        #expect(one.text == "一个月从几号开始算。")
        #expect(one.parts == 2)
        let two = try #require(index.part("period.set_billing_day", 2, lang: "en"))
        #expect(two.text == "Which day a month starts on. two")
        #expect(index.part("period.set_billing_day", 3, lang: "zh-Hans") == nil)
        #expect(index.part("period.set_billing_day", 0, lang: "zh-Hans") == nil)
        #expect(index.part("nope", 1, lang: "zh-Hans") == nil)
    }

    // MARK: 打包的那份

    @Test func synonymousPhrasingsLandOnTheSameBundledSection() {
        let index = AssistantHelpIndex.bundled
        let phrasings = ["怎么改账期", "结账日在哪设", "一个月从几号开始", "月初从几号算", "改结账日", "每月几号开始算一个月"]
        let hits = phrasings.map { index.search($0, lang: "zh-Hans").first?.id }
        #expect(Set(hits).count == 1, "\(hits)")
        #expect(hits.first == "period.set_billing_day")
        let english = ["where do I change the billing day", "how to change when the month starts", "change month start"]
        let enHits = english.map { index.search($0, lang: "en").first?.id }
        #expect(Set(enHits).count == 1, "\(enHits)")
        #expect(enHits.first == "period.set_billing_day")
    }

    @Test func bundledAnswersTheSpecExample() throws {
        let hit = try #require(AssistantHelpIndex.bundled.search("为什么半夜 1 点记的账算到昨天？", lang: "zh-Hans").first)
        #expect(hit.id == "num.business_day_key")
        #expect(hit.text.contains("过了 12 点记的账，算新的一天"))            // N1（F1-5）：原来断言含「0 点到 4 点」；M3 追加：第一段照新稿 89
        #expect(hit.page == "street")
    }

    @Test func bundledFindsRemovedFeaturesAndFlagsThem() throws {
        let index = AssistantHelpIndex.bundled
        for (query, id) in [("怎么设个 App 锁", "removed.app_lock"), ("储值卡余额在哪看", "removed.stored_value"),
                            ("周回顾在哪", "removed.weekly_review"), ("打赏", "removed.tip_jar"), ("模块库", "removed.modules_tutorial")] {
            let hit = try #require(index.search(query, area: "removed", lang: "zh-Hans").first, "\(query)")
            #expect(hit.id == id, "\(query) → \(hit.id)")
            #expect(hit.removed)
        }
        let english = try #require(index.search("is there an app lock", area: "removed", lang: "en").first)
        #expect(english.id == "removed.app_lock")
    }

    /// `build-help.py --sample` 抽出来的问法（固定种子、按领域分层、只取自测半边）：Swift 的第一名要和 Python 算的逐条相同，命中率不低于阈值。
    @Test func pythonParityAndHitRateOnTheStratifiedSample() throws {
        struct Item: Decodable { var q: String; var expected: [String]; var lang: String; var top: String? }
        struct Sample: Decodable { var seed: Int; var items: [Item] }
        let url = try #require(Bundle(for: E1BundleToken.self).url(forResource: "HelpEvalSample", withExtension: "json"))
        let sample = try JSONDecoder().decode(Sample.self, from: Data(contentsOf: url))
        #expect(sample.items.count >= 200)
        let index = AssistantHelpIndex.bundled
        var mismatches: [String] = []
        var top1 = 0, top3 = 0
        for item in sample.items {
            let lang = item.lang == "zh" ? "zh-Hans" : "en"
            let ids = index.search(item.q, limit: 3, lang: lang).map(\.id)
            if ids.first != item.top { mismatches.append("\(item.q) → \(ids.first ?? "nil") (python \(item.top ?? "nil"))") }
            if let first = ids.first, item.expected.contains(first) { top1 += 1 }
            if ids.contains(where: { item.expected.contains($0) }) { top3 += 1 }
        }
        #expect(mismatches.isEmpty, "Swift 与 Python 的第一名不一致 \(mismatches.count) 条：\(mismatches.prefix(5))")
        let n = Double(sample.items.count)
        // 阈值 = build-help.py --eval 在抽样上量到的数再留一点余量（量到的数写在 E1-NOTES.md）。
        #expect(Double(top1) / n >= 0.50, "第一名命中 \(top1) / \(sample.items.count)")
        #expect(Double(top3) / n >= 0.70, "前三命中 \(top3) / \(sample.items.count)")
    }
}
