//
//  ScreenshotConfirmLineTests.swift
//  financeTests · v7 · 快捷指令确认框第一行「谁读的」（`DraftReader`、`DraftEditStore.Session.readBy`、`SmartLedgerImageIntent.resultPrefix`；
//  RULINGS 第 196 条 = 题 492 A；字以方案 §5.0 末句 / 任务书 §3 第 4 条为准：「掌柜 AI 读的:」/ "Read by Keeper AI:"，半角冒号，和「识别结果:」同一种）
//
//  钉的是：
//   ① `open(…)` 的 `readBy` 默认 `.onDevice`（别的调用点不用改），显式给的原样存进会话；
//   ② 没有疑点时：手机模型读的 = 今天的「识别结果:」/ "Scanned result:"；掌柜 AI 读的 = 新字；`.card` / `.text` 两档的前缀（`resultPrefix`）同样；
//   ③ 有「⚠️」疑点时照旧先说疑点（和谁读的无关）；
//   ④ 退回本机草稿时第一行仍是今天那句原因（`aiFailure.localizedMessage`），不加任何字。
//
//  中英都钉（`lang:` 显式传值，测试机的系统语言不该决定断言过不过）。纯值类型 + 一个局部的 `DraftEditStore()`，不碰共享会话。
//

import Testing
import Foundation
@testable import finance

// MARK: - 语料

/// Tier 0：一格疑点都没有（`ConfirmChoiceMenuTests.MenuFixtures.tierZeroSession` 同一份参数）。
private func clAuditClean() -> (draft: TransactionDraft, audit: DraftAudit) {
    let text = "Tesco Express\nTotal\t£4.50"
    let draft = TransactionDraft(amount: 4.50, currency: "GBP", merchant: "Tesco Express", categoryName: "日用")
    let audit = DraftAudit.audit(draft: draft, ocrText: text,
                                 knownCategories: ["日用"], ruleSuggestion: "日用",
                                 aiCategory: "日用", aiDateRaw: "none",
                                 homeCurrency: "GBP", appleCurrencyVotes: ["GBP"],
                                 aiCurrency: "GBP")
    return (draft, audit)
}

/// 全诱饵页：AI 报的 77.02 在原文里根本不存在 ⇒ 金额「找不到」（`ConfirmChoiceMenuTests.MenuFixtures.ungroundedSession` 同一份参数）。
private func clAuditSuspicious() -> (draft: TransactionDraft, audit: DraftAudit) {
    let text = "SUPERFOOD PLAZA\nChange\t2.98\nCash\t10.00"
    let draft = TransactionDraft(amount: 77.02, currency: "EUR", merchant: "PLAZA", categoryName: "餐饮")
    let audit = DraftAudit.audit(draft: draft, ocrText: text,
                                 knownCategories: ["餐饮"], ruleSuggestion: "餐饮",
                                 aiCategory: "餐饮", aiDateRaw: "none", homeCurrency: "GBP")
    return (draft, audit)
}

@MainActor
private func clSession(_ store: DraftEditStore,
                       world: (draft: TransactionDraft, audit: DraftAudit),
                       failure: LedgerIntentError? = nil,
                       readBy: DraftReader? = nil) throws -> DraftEditStore.Session {
    let token: String
    if let readBy {
        token = store.open(draft: world.draft, audit: world.audit, aiFailure: failure, readBy: readBy)
    } else {
        token = store.open(draft: world.draft, audit: world.audit, aiFailure: failure)
    }
    return try #require(store.session(token))
}

// MARK: - 套件

@Suite @MainActor
struct ScreenshotConfirmLineTests {

    // MARK: ① readBy 存进会话

    @Test func theReaderDefaultsToTheOnDeviceModel() throws {
        let store = DraftEditStore()
        let session = try clSession(store, world: clAuditClean())
        #expect(session.readBy == .onDevice, "不带 readBy 的老调用点和今天一样")
    }

    @Test(arguments: [DraftReader.onDevice, .keeperAI, .heuristic])
    func anExplicitReaderIsKept(_ reader: DraftReader) throws {
        let store = DraftEditStore()
        let session = try clSession(store, world: clAuditClean(), readBy: reader)
        #expect(session.readBy == reader)
    }

    // MARK: ② 没有疑点时那一行

    @Test func theResultPrefixNamesTheReaderOnlyForKeeperAI() {
        #expect(SmartLedgerImageIntent.resultPrefix(readBy: .onDevice, lang: "zh-Hans") == "识别结果:")
        #expect(SmartLedgerImageIntent.resultPrefix(readBy: .onDevice, lang: "en") == "Scanned result:")
        #expect(SmartLedgerImageIntent.resultPrefix(readBy: .heuristic, lang: "zh-Hans") == "识别结果:")
        #expect(SmartLedgerImageIntent.resultPrefix(readBy: .heuristic, lang: "en") == "Scanned result:")
        #expect(SmartLedgerImageIntent.resultPrefix(readBy: .keeperAI, lang: "zh-Hans") == "掌柜 AI 读的:")
        #expect(SmartLedgerImageIntent.resultPrefix(readBy: .keeperAI, lang: "en") == "Read by Keeper AI:")
    }

    /// 冒号是半角（和「识别结果:」同一种）：⛔ 不是全角「：」。
    @Test func theColonIsTheSameHalfWidthColonAsToday() {
        let zh = SmartLedgerImageIntent.resultPrefix(readBy: .keeperAI, lang: "zh-Hans")
        #expect(zh.hasSuffix(":"))
        #expect(!zh.contains("\u{FF1A}"), "全角冒号 U+FF1A 不许出现")
        #expect(SmartLedgerImageIntent.resultPrefix(readBy: .onDevice, lang: "zh-Hans").hasSuffix(":"))
    }

    @Test func theFirstLineWithoutSuspicionsFollowsTheReader() throws {
        let store = DraftEditStore()
        let phone = try clSession(store, world: clAuditClean(), readBy: .onDevice)
        let keeper = try clSession(store, world: clAuditClean(), readBy: .keeperAI)

        #expect(SmartLedgerImageIntent.suspicionLine(phone, lang: "zh-Hans") == "识别结果:")
        #expect(SmartLedgerImageIntent.suspicionLine(phone, lang: "en") == "Scanned result:")
        #expect(SmartLedgerImageIntent.suspicionLine(keeper, lang: "zh-Hans") == "掌柜 AI 读的:")
        #expect(SmartLedgerImageIntent.suspicionLine(keeper, lang: "en") == "Read by Keeper AI:")

        // 对话首行整块（列表档那一行）就是它，不多一行。
        #expect(SmartLedgerImageIntent.dialogPrefix(keeper, roundsExhausted: false, lang: "zh-Hans") == "掌柜 AI 读的:")
        #expect(SmartLedgerImageIntent.dialogPrefix(keeper, roundsExhausted: false, lang: "en") == "Read by Keeper AI:")
        #expect(SmartLedgerImageIntent.dialogPrefix(phone, roundsExhausted: false, lang: "zh-Hans") == "识别结果:")
        #expect(SmartLedgerImageIntent.dialogPrefix(phone, roundsExhausted: false, lang: "en") == "Scanned result:")
    }

    /// `.card` / `.text` 两档的前缀就是 `resultPrefix`：摘要的第一行换成新字，后面四行一个字不变。
    @Test func theSummaryTextOfTheCardAndTextStylesCarriesTheNewPrefix() {
        let draft = clAuditClean().draft
        let keeper = SmartLedgerImageIntent.summaryText(
            draft, prefix: SmartLedgerImageIntent.resultPrefix(readBy: .keeperAI, lang: "zh-Hans"), lang: "zh-Hans")
        let phone = SmartLedgerImageIntent.summaryText(
            draft, prefix: SmartLedgerImageIntent.resultPrefix(readBy: .onDevice, lang: "zh-Hans"), lang: "zh-Hans")

        let keeperLines = keeper.components(separatedBy: "\n")
        let phoneLines = phone.components(separatedBy: "\n")
        #expect(keeperLines.first == "掌柜 AI 读的:")
        #expect(phoneLines.first == "识别结果:")
        #expect(Array(keeperLines.dropFirst()) == Array(phoneLines.dropFirst()), "除了第一行，摘要一个字不变")

        let keeperEN = SmartLedgerImageIntent.summaryText(
            draft, prefix: SmartLedgerImageIntent.resultPrefix(readBy: .keeperAI, lang: "en"), lang: "en")
        #expect(keeperEN.hasPrefix("Read by Keeper AI:\n"))
    }

    // MARK: ③ 有疑点：先说疑点

    @Test func aSuspicionIsStillSpokenFirstWhoeverReadIt() throws {
        let store = DraftEditStore()
        let phone = try clSession(store, world: clAuditSuspicious(), readBy: .onDevice)
        let keeper = try clSession(store, world: clAuditSuspicious(), readBy: .keeperAI)

        for lang in ["zh-Hans", "en"] {
            let line = SmartLedgerImageIntent.suspicionLine(keeper, lang: lang)
            #expect(line.hasPrefix("⚠️ "), "有疑点 ⇒ 先说疑点")
            #expect(line == SmartLedgerImageIntent.suspicionLine(phone, lang: lang), "疑点那句和谁读的无关")
            #expect(!line.contains("掌柜 AI 读的") && !line.contains("Read by Keeper AI"))
            #expect(SmartLedgerImageIntent.dialogPrefix(keeper, roundsExhausted: false, lang: lang)
                    == SmartLedgerImageIntent.dialogPrefix(phone, roundsExhausted: false, lang: lang))
        }
    }

    // MARK: ④ 退回本机草稿

    /// 退回本机草稿时第一行还是今天那句原因（`aiFailure` 那一句，不看有没有疑点、不加任何字）。
    @Test(arguments: [LedgerIntentError.deviceNotSupported, .appleIntelligenceNotEnabled, .modelNotReady])
    func aFallbackToTheLocalDraftKeepsTodaysReasonLine(_ failure: LedgerIntentError) throws {
        let store = DraftEditStore()
        let session = try clSession(store, world: clAuditClean(), failure: failure, readBy: .heuristic)

        for lang in ["zh-Hans", "en"] {
            let line = try #require(SmartLedgerImageIntent.dialogPrefix(session, roundsExhausted: false, lang: lang))
            #expect(line == failure.localizedMessage, "就是 aiFailure 那一句，一字不差")
            #expect(!line.contains("掌柜 AI") && !line.contains("Keeper AI"), "失败时不加「没连上掌柜 AI」之类的话（题 214）")
        }
    }

    /// 不带 `readBy` 的老写法（手机模型自己失败）：同样是原因那一句。
    @Test func anOnDeviceFailureStillShowsItsReasonLine() throws {
        let store = DraftEditStore()
        let session = try clSession(store, world: clAuditClean(), failure: .modelNotReady)
        let line = try #require(SmartLedgerImageIntent.dialogPrefix(session, roundsExhausted: false, lang: "en"))
        #expect(line == LedgerIntentError.modelNotReady.localizedMessage)
    }
}
