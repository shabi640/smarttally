import Foundation
import Testing
import SwiftData
@testable import finance

@Suite("付款识别：状态词、保留币种与法国应付总额")
struct PaymentRecognitionGuardTests {
    @Test("付款状态不作商户、不提供候选、不学分类规则", arguments: [
        "支付成功", "付款成功", "交易成功", "支付完成", "已支付",
        "Payment Complete", "payment successful", "Paid", "Done", "Completed", "Success",
        "  PAYMENT   COMPLETE  ", "ＰＡＩＤ"
    ])
    func statusIsNotAMerchant(_ status: String) {
        let text = "\(status)\nTesco\nTOTAL £12.00"
        #expect(DraftAudit.isUnusableMerchant(status))
        #expect(DraftAudit.heuristicDraft(ocrText: text).merchant == "Tesco")
        #expect(!DraftAudit.merchantCandidates(ocrText: text, current: status)
            .contains { $0.value == status.trimmingCharacters(in: .whitespacesAndNewlines) })
        let audit = DraftAudit.audit(
            draft: TransactionDraft(amount: 12, currency: "GBP", merchant: status,
                                    categoryName: "Groceries", date: Date()),
            ocrText: text, knownCategories: ["Groceries"])
        #expect(audit.blocksRuleLearning)
    }

    /// 带首尾标点 / 记号的写法（付款成功页常见「支付成功！」「✓ Payment Complete」）：
    /// 剥掉首尾的标点与记号之后再整串比 —— ⛔ 仍然不是子串匹配（下一条钉着真商户不被误伤）。
    @Test("首尾带标点 / 记号的状态词同样不作商户", arguments: [
        "支付成功！", "支付成功!", "✓ Payment Complete", "Payment Complete.", "✅ 支付成功", "（已支付）", "Done!"
    ])
    func decoratedStatusIsNotAMerchant(_ status: String) {
        #expect(DraftAudit.isUnusableMerchant(status))
        #expect(DraftAudit.heuristicDraft(ocrText: "\(status)\nTesco\nTOTAL £12.00").merchant == "Tesco")
    }

    @Test("只收整句，包含状态词的真商户仍可用", arguments: [
        "Paid Coffee", "Done & Dusted", "Success Bakery", "Payment Complete Cafe", "已支付茶馆",
        "Success! Bakery", "Done & Dusted!"
    ])
    func realMerchantNamesArePreserved(_ name: String) {
        #expect(!DraftAudit.isUnusableMerchant(name))
        #expect(DraftAudit.heuristicDraft(ocrText: "\(name)\nTOTAL £12.00").merchant == name)
    }

    @Test("钱包金额里的 ISO 保留码不能成为入账币种", arguments: ["XXX", "XTS", "XAU"])
    func reservedInferenceFallsBackToHome(_ code: String) throws {
        let draft = try LogWalletTransactionIntent.makeDraft(
            amount: "\(code) 12.00", merchant: "Tesco", card: nil, date: nil,
            currency: nil, homeCurrency: "CHF")
        #expect(draft.amount == 12)
        #expect(draft.currency == "CHF")
    }

    @Test("NET À PAYER 不被 NET 诱饵抵消", arguments: ["NET À PAYER", "NET A PAYER"])
    func frenchNetPayableIsTotal(_ label: String) {
        let text = "CAFE\nItem EUR 12.00\n\(label) EUR 45.00"
        let total = DraftAudit.moneyMentions(in: text).first { $0.value == 45 }
        #expect(total?.isTotalish == true)
        #expect(total?.isDecoy == false)
        let draft = TransactionDraft(amount: 12, currency: "EUR", merchant: "CAFE",
                                     categoryName: "Food", date: Date())
        #expect(DraftAudit.audit(draft: draft, ocrText: text)
            .suspicions.contains { $0.kind == .amountBetterTotal })
    }

    @Test("折扣票的两个总额仍亮疑点；NET HT 和裸 NET 仍是诱饵")
    func discountAndNetExclusionsRemainExplicit() {
        let text = "CAFE\nTOTAL EUR 50.00\nREMISE EUR 5.00\nNET À PAYER EUR 45.00"
        let draft = TransactionDraft(amount: 45, currency: "EUR", merchant: "CAFE",
                                     categoryName: "Food", date: Date())
        #expect(DraftAudit.audit(draft: draft, ocrText: text)
            .suspicions.contains { $0.kind == .amountBetterTotal })
        for label in ["NET HT", "NET"] {
            let mention = DraftAudit.moneyMentions(in: "\(label) EUR 45.00").first
            #expect(mention?.isDecoy == true)
            #expect(mention?.isTotalish == false)
        }
    }
}

// MARK: - U19 自然入口：付款成功截图走无 AI 那条常态路径（单测档）

/// 内存账本（当前 schema，同 `DataLayerV2Tests.makeManager`）。
@MainActor
private func makePaymentLedger() throws -> TransactionManager {
    let schema = Schema(versionedSchema: StreetSchemaV1.self)
    let container = try ModelContainer(
        for: schema,
        configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    return TransactionManager(context: ModelContext(container))
}

/// U19「付款状态词当商户」的**自然入口**读者（单测档）。
///
/// 没有 Apple 智能的机型上模型跑不起来 ⇒ 两条截图管线（`PhotoBackfillPipeline` /
/// `SmartLedgerImageIntent`）一律落 `DraftAudit.heuristicDraft`。这里按那条路的**顺序**把
/// OCR 之后的那几步原样走一遍：付款成功页的 OCR 版式 → 启发式草稿 → 第 2.5 步商户币种历史 →
/// 币种裁决 → 审计。账本里**事先攒着**同名的状态词行（HKD），闸一漏就会被喂进议会。
/// ⛔ 钉不住的两跳：Vision 把截图读成什么字、相册那一页怎么点 —— 那是屏上实走（V 项）的事。
/// ⚠️ 截图样本：zh 一张、en 一张（改写自评测台小票实验 `receipt-afm3-2026-10-01/Bench.swift` 的付款页样本：
///    状态行挪到首行、Tab 改空格 —— 比原样更严），外加首尾带标点 / 记号的两张变体。
@MainActor
@Suite("付款成功截图 · 无 AI 路径（U19 自然入口）")
struct PaymentSuccessScreenshotTests {

    struct Shot: Sendable, CustomTestStringConvertible {
        let ocr: String
        /// 截图首行那句付款状态（账本里攒着的同名行就用它当商户名）。
        let status: String
        /// 草稿商户格该落的真店名。
        let merchant: String
        var testDescription: String { status }
    }

    /// ⚠️ `nonisolated`：`@Test(arguments:)` 展开出的代码在 actor 外读它；不写的话这一族套件是 `@MainActor`，
    ///   Swift 5 模式报一条「main actor-isolated static property」警告（Swift 6 模式是错误）。
    nonisolated static let shots: [Shot] = [
        Shot(ocr: "支付成功\n星巴克\n¥38.00", status: "支付成功", merchant: "星巴克"),
        Shot(ocr: "Payment Complete\nTesco\nAmount Paid £12.50\nVisa Debit",
             status: "Payment Complete", merchant: "Tesco"),
        Shot(ocr: "支付成功！\n星巴克\n¥38.00", status: "支付成功！", merchant: "星巴克"),
        Shot(ocr: "✓ Payment Complete\nTesco\nAmount Paid £12.50\nVisa Debit",
             status: "✓ Payment Complete", merchant: "Tesco"),
    ]

    @Test("商户格落真店名、候选里没有状态词、状态词查不出币种历史、币种不被带偏", arguments: shots)
    func statusLineNeverBecomesTheMerchant(_ shot: Shot) throws {
        let manager = try makePaymentLedger()
        let calendar = Calendar(identifier: .gregorian)
        let today = calendar.startOfDay(for: Date())
        for i in 0..<3 {
            let date = try #require(calendar.date(byAdding: .day, value: -1 - i, to: today))
            _ = try manager.save(amount: Double(30 + i), currency: "HKD", merchant: shot.status, date: date)
        }

        // 第 2 步（AI 失败那一支）：启发式草稿。
        let draft = DraftAudit.heuristicDraft(ocrText: shot.ocr, fallbackCurrency: "GBP")
        #expect(draft.merchant == shot.merchant, "商户格落成了 \(draft.merchant)")
        #expect(!DraftAudit.isUnusableMerchant(draft.merchant))

        // 第 2.5 步：管线拿草稿上那一格去查；状态词本身也查不出东西（函数自己的入口闸）。
        #expect(manager.merchantCurrencyHistory(for: shot.status) == nil,
                "账本里攒着的状态词行被当成了一家店")
        let history = manager.merchantCurrencyHistory(for: draft.merchant)
        #expect(history == nil)
        let decided = DraftAudit.decideCurrency(ocrText: shot.ocr, aiCurrency: draft.currency,
                                                homeCurrency: "GBP", historyCurrency: history?.code)
        #expect(decided.code != "HKD", "状态词那几行的 HKD 漏进了币种裁决")

        // 第 3 步：审计。商户候选里不许出现状态词（任何写法）。
        let audit = DraftAudit.audit(draft: draft, ocrText: shot.ocr, aiFailed: true,
                                     homeCurrency: "GBP", historyCurrency: history?.code)
        let merchants = audit.candidates(.merchant).map(\.value)
        #expect(!merchants.contains { DraftAudit.isUnusableMerchant($0) },
                "商户候选里混进了状态词：\(merchants)")
        #expect(merchants.contains(shot.merchant))

        // 模型那一格要是照抄了首行（有 AI 的机型上的同形入口）：亮疑点、不学规则、不查历史。
        var copied = draft
        copied.merchant = shot.status
        #expect(DraftAudit.audit(draft: copied, ocrText: shot.ocr, homeCurrency: "GBP").blocksRuleLearning)
        #expect(manager.merchantCurrencyHistory(for: copied.merchant) == nil)
    }
}
