//
//  SmartLedgerSummaryTextTests.swift
//  financeTests
//
//  截图快捷指令**确认那一步**的四行摘要（`SmartLedgerImageIntent.summaryText`，
//  `summaryDialog` 把它包成 `IntentDialog`；列表档 / 纯文字档 / 卡片档三个调用点共用）。
//
//  为什么值得单测（F-10，2026-10-13）：分类那一行改前原样印 `draft.categoryName`。
//  没有 AI、也没有商户规则命中时，那是存储哨兵 "Uncategorized"（`DraftAudit.heuristicDraft`），
//  于是 zh / fr / de / es / pt 界面下确认框里冒出一个英文词 —— 而表单、卡片、钱包回执
//  早就走 `CategoryChip.displayName`。快捷指令宿主的对话框截不到图，这几行字就是它唯一的读者。
//
//  ⭐ 第四条用例（`matchesTheWalletReceiptBody`）是**对拍**：同一组标量喂进去，四行与 `LogWalletTransactionIntent.receiptBody`
//  逐字相同（`receiptBody` 那块碑上「两处的 emoji 行序号一旦要改必须一起改」从此有了机器读者）。
//
//  ⚠️ 语言一律靠 `lang:` 参数传，⛔ 不碰 `appLanguage` 那个 UserDefaults 键
//  （Swift Testing 默认并行跑，改进程级全局会串台 —— 同 `LogWalletTransactionReceiptTests` 的纪律）。
//

import Testing
import Foundation
@testable import finance

/// 固定时区正午，避免任何时区把日期推到前后一天。
private func day(_ y: Int, _ m: Int, _ d: Int) -> Date {
    Calendar.current.date(from: DateComponents(year: y, month: m, day: d, hour: 12))!
}

struct SmartLedgerSummaryTextTests {

    private let date = day(2026, 8, 12)

    private func draft(merchant: String = "Costa", category: String) -> TransactionDraft {
        TransactionDraft(amount: 4.2, currency: "GBP", merchant: merchant,
                         categoryName: category, date: date)
    }

    /// v7（T）：只做中英（用户决策 6），四语表已删 —— 分类行走 v7 的店名（`ShopNaming.displayName(canonical:)`）：1.0 哨兵 Uncategorized 在 v7 读成「其他」；
    /// fr / de / es / pt 跟英文（下一条）。
    @Test("分类哨兵在中文界面里印 v7 的店名「其他」，不印裸 Uncategorized")
    func sentinelUsesTheSharedDisplayName() {
        let lang = "zh-Hans"
        let text = SmartLedgerImageIntent.summaryText(draft(category: "Uncategorized"), lang: lang)
        let shown = ShopNaming.displayName(canonical: "Uncategorized", lang: lang)
        // 显示名本身得是本地化过的 —— 否则下面两条一起假绿。
        #expect(shown == "其他")
        #expect(text.contains("🏷️ " + shown), "分类那一行应印显示名：\(text)")
        #expect(!text.contains("Uncategorized"), "裸哨兵漏到了界面上：\(text)")
    }

    @Test("v7：非中文界面一律是英文那一套（四语表已删），哨兵印 v7 的店名 Other",
          arguments: ["fr", "de", "es", "pt"])
    func nonChineseFallsBackToEnglish(_ lang: String) {
        let text = SmartLedgerImageIntent.summaryText(draft(category: "Uncategorized"), lang: lang)
        #expect(ShopNaming.displayName(canonical: "Uncategorized", lang: lang) == "Other")
        #expect(text.contains("🏷️ Other"), "\(lang) 界面应跟英文：\(text)")
    }

    @Test("英文界面印 v7 的店名 Other（1.0 哨兵 Uncategorized 在 v7 读成「其他」）")
    func englishStillReadsUncategorized() {
        let text = SmartLedgerImageIntent.summaryText(draft(category: "Uncategorized"), lang: "en")
        #expect(text.contains("🏷️ Other"), "英文界面应印 Other：\(text)")
        #expect(!text.contains("Uncategorized"), "裸哨兵漏到了界面上：\(text)")
    }

    @Test("普通分类名原样印出（显示名只管哨兵那一个值）",
          arguments: ["zh-Hans", "en", "fr", "de", "es", "pt"])
    func ordinaryCategoryIsPrintedVerbatim(_ lang: String) {
        let text = SmartLedgerImageIntent.summaryText(draft(category: "餐饮"), lang: lang)
        #expect(text.contains("🏷️ 餐饮"), "\(lang)：普通分类名应原样印：\(text)")
    }

    @Test("四行与钱包回执逐字相同（含空商户兜底与分类哨兵）",
          arguments: ["zh-Hans", "en", "fr", "de", "es", "pt"])
    func matchesTheWalletReceiptBody(_ lang: String) {
        for (merchant, category) in [("Costa", "Uncategorized"), ("", "Uncategorized"), ("Tesco", "日用")] {
            let summary = SmartLedgerImageIntent.summaryText(
                draft(merchant: merchant, category: category), lang: lang)
            let receipt = LogWalletTransactionIntent.receiptBody(
                merchant: merchant, currency: "GBP", amount: 4.2,
                category: category, date: date, lang: lang)
            #expect(summary == receipt, "两份四行摘要分家了（\(lang)）：\(summary) ≠ \(receipt)")
        }
    }

    @Test("前缀独占第一行，后缀前空一行")
    func prefixAndSuffixFraming() {
        let body = SmartLedgerImageIntent.summaryText(draft(category: "餐饮"), lang: "en")
        let framed = SmartLedgerImageIntent.summaryText(
            draft(category: "餐饮"), prefix: "PREFIX", suffix: "SUFFIX", lang: "en")
        #expect(framed == "PREFIX\n" + body + "\n\nSUFFIX", "前后缀的拼法变了：\(framed)")
        #expect(body.split(separator: "\n", omittingEmptySubsequences: false).count == 4,
                "正文必须恰好四行：\(body)")
    }
}
