//
//  LogWalletTransactionSaveTests.swift
//  financeTests
//
//  钱包自动化「参数直给一笔 → 落库」的端到端（in-memory）。
//
//  这条路是全 App 唯一**静默直接入库**的记账路径 —— 没有确认卡片兜着，
//  所以落库层的四条语义必须在这里钉死：
//
//  ① 分类走规则引擎：draft.categoryName 恒为空串 → saveAndFinish :69-75
//     还原成 nil → TransactionManager.save 内 suggestCategory 查规则表。
//     规则优先天然成立，且钱包给的脏商户串（"TESCO STORES 3421"）也要
//     经三级归一化命中用户建的 "Tesco" 规则。
//  ② 保存这一步 rule 恒 .none：`saveAndFinish` **不写**规则表（老 worktree「一笔 Apple Pay
//     毒化商户规则」前科）—— 保存完规则表必须一行都没长。
//     ⭐ 2026-11-18 所有者推翻了「自动化绝不写规则」的另一半：保存**之后**多一步「定店」
//     （`WalletShopPicker`），只在规则没命中、存成「其他」时才问 AI；**只有云端挑中、名字在名单里、
//     那家店写入时还开着**才写一条「掌柜学的」规则。那一步由 `WSWalletShopPickerTests` 钉；
//     这里钉的仍是保存这一步一行规则都不写（⛔ 别把这条读宽成「自动化路径永不写规则」）。
//  ③ 60 秒幂等窗挡双触发：Wallet 触发器有偶发跑两次的社区实测，第二次必须
//     如实报 wasDuplicate、不新建行。
//  ④ cardName 恒非 nil（缺省 "Apple Pay"）。⚠️ Transaction 表**没有** isAutoRecord
//     列 —— isAutoRecord:true 在 save() 里的全部可观察语义就是
//     `cardName ?? (isAutoRecord ? "AI自动记账" : nil)` 这一格（TransactionManager:146），
//     所以「isAutoRecord 标记正确」在这里断言的就是：cardName == "Apple Pay"、
//     假标签分支永远走不进。
//
//  ⚠️ 走的是真 TransactionSharedLogic.saveAndFinish（注入 in-memory context，
//  照 DataLayerV2Tests 的容器摆法）。它入口有一道 `SharedModelContainer.shared
//  .isDegraded` 守卫，会在测试进程里初始化那个单例（在测试宿主沙盒里开真磁盘库）。
//  模拟器测试宿主里这一步成功、守卫放行；哪天换了跑法挂在 databaseUnavailable 上，
//  先查这里，别怀疑测试本身。
//
//  ⚠️ 调用拼写 seam 与 LogWalletTransactionDraftTests 同款（file-private 各留一份）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

/// 内存容器 + **当前** schema（V3），与生产容器同一份定义（DataLayerV2Tests 同款）。
@MainActor
private func makeContext() throws -> ModelContext {
    let schema = Schema(versionedSchema: StreetSchemaV1.self)
    let container = try ModelContainer(
        for: schema,
        configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    return ModelContext(container)
}

/// 调用 seam：契约签名 makeDraft(amount:merchant:card:date:currency:homeCurrency:)。
private func makeWalletDraft(amount: String,
                             merchant: String? = nil,
                             card: String? = nil,
                             date: Date? = nil,
                             currency: String? = nil,
                             homeCurrency: String) throws -> TransactionDraft {
    try LogWalletTransactionIntent.makeDraft(amount: amount,
                                             merchant: merchant,
                                             card: card,
                                             date: date,
                                             currency: currency,
                                             homeCurrency: homeCurrency)
}

/// 自动化路径的固定调用形状：rule 恒 .none、isAutoRecord 恒 true、分类恒非显式。
@MainActor
@discardableResult
private func saveViaWalletPath(_ draft: TransactionDraft,
                               into ctx: ModelContext) throws -> TransactionManager.SaveOutcome {
    try TransactionSharedLogic.saveAndFinish(draft: draft,
                                             rule: .none,
                                             context: ctx,
                                             isAutoRecord: true,
                                             categoryIsExplicit: false)
}

@MainActor
struct WalletSaveFlowTests {

    @Test("参数直给一笔：字段逐格落对，分类来自预置规则，cardName 不是假标签")
    func endToEndFieldsAndRuleEngine() throws {
        let ctx = try makeContext()
        ctx.insert(CategoryRule(merchantKeyword: "Tesco", category: "日用"))
        try ctx.save()

        let printed = Date().addingTimeInterval(-3 * 86_400)   // 补记三天前的交易
        let draft = try makeWalletDraft(amount: "£6.22", merchant: "Tesco",
                                        date: printed, homeCurrency: "GBP")
        let outcome = try saveViaWalletPath(draft, into: ctx)

        #expect(outcome.wasDuplicate == false)
        let tx = outcome.transaction
        #expect(tx.amount == 6.22)
        #expect(tx.currencyCode == "GBP")
        #expect(tx.merchant == "Tesco")
        #expect(tx.category == "日用",
                "空 categoryName 必须被还原成 nil 再走规则引擎，不是原样落库")
        #expect(tx.date == printed, "date 参数只管交易日期")
        #expect(abs(tx.createdAt.timeIntervalSinceNow) < 5,
                "createdAt 是记账时刻，由模型自己写，与交易日期无关")
        #expect(tx.cardName == "Apple Pay")
        #expect(tx.cardName != "AI自动记账",
                "isAutoRecord:true 的全部可观察语义就在这一格 —— Wallet 金额是终端真值，不是 AI 猜的")
    }

    @Test("钱包给的脏商户串也命中规则：TESCO STORES 3421 归到用户建的 Tesco 规则")
    func normalisedRuleMatchStillWins() throws {
        // Wallet 的 Merchant 字段是收单行商户名（大写 + 门店号是常态）。
        // 三级匹配的第 3 级（归一化包含、键长 ≥3）就是给这种串留的。
        let ctx = try makeContext()
        ctx.insert(CategoryRule(merchantKeyword: "Tesco", category: "日用"))
        try ctx.save()

        let draft = try makeWalletDraft(amount: "£12.30", merchant: "TESCO STORES 3421",
                                        homeCurrency: "GBP")
        let tx = try saveViaWalletPath(draft, into: ctx).transaction
        #expect(tx.category == "日用")
        #expect(tx.merchant == "TESCO STORES 3421", "命中规则不等于改写商户名")
    }

    @Test("60 秒内同参二次保存：如实报重复、不新建行")
    func doubleTriggerIsIdempotent() throws {
        // Wallet 触发器偶发双跑（同一笔交易拉起两次自动化）—— 两次 perform 的
        // 参数一字不差，落库层的幂等窗是唯一防线。
        let ctx = try makeContext()
        let draft = try makeWalletDraft(amount: "£2.50", merchant: "Costa",
                                        homeCurrency: "GBP")

        let first = try saveViaWalletPath(draft, into: ctx)
        let second = try saveViaWalletPath(draft, into: ctx)

        #expect(first.wasDuplicate == false)
        #expect(second.wasDuplicate == true, "第二次必须**如实**报重复，不许装成新保存")
        #expect(second.transaction.persistentModelID == first.transaction.persistentModelID,
                "报重复时还回来的是已存在的那一笔")
        #expect(try ctx.fetch(FetchDescriptor<Transaction>()).count == 1)
    }

    @Test("保存这一步不写规则：没规则的商户落 Uncategorized（不是空串），规则表一行不长；写规则只在之后的定店里、只限云端挑中且店开着")
    func theSaveStepNeverWritesRules() throws {
        let ctx = try makeContext()

        // € 符号推断也顺带走一遍真路径：homeCurrency 是 GBP，落库必须是 EUR。
        let draft = try makeWalletDraft(amount: "€3.49", merchant: "Aldi Süd",
                                        homeCurrency: "GBP")
        let tx = try saveViaWalletPath(draft, into: ctx).transaction

        #expect(tx.category == "Uncategorized",
                "没规则可查就落 Uncategorized —— 绝不是空串分组，也绝不瞎猜")
        #expect(tx.currencyCode == "EUR")
        #expect(try ctx.fetch(FetchDescriptor<CategoryRule>()).isEmpty,
                "⛔ 保存这一步绝不写分类规则 —— 一笔 Apple Pay 毒化商户规则的前科（定店那一步的规则另见 WSWalletShopPickerTests）")
    }

    @Test("空商户合法落库 —— 显示层才兜底「未知商户」，库里不落哨兵串")
    func emptyMerchantIsSavable() throws {
        // DTS thread 797233：Merchant 偶发空串。金额是终端真值，商户缺了
        // 也值得记 —— 事后可改可删。
        let ctx = try makeContext()
        let draft = try makeWalletDraft(amount: "£4.00", merchant: nil,
                                        homeCurrency: "GBP")
        let tx = try saveViaWalletPath(draft, into: ctx).transaction

        #expect(tx.merchant == "")
        #expect(tx.category == "Uncategorized")
        #expect(tx.cardName == "Apple Pay")
    }
}
