//
//  W1bRecentReceiptTests.swift
//  financeTests · v7 AI 接口批 · 第四轮 W1b：「刚才那笔」指哪一张（审查清单 A3 的三件事）
//
//  ① AA 之后「刚才那笔」= 我的那份，⛔ 不是最后落库的那张欠条（`IOUEngine.createAA` 依次发「我的那份 → 欠条们」的 `receiptWritten`）；
//  ② 带自动存钱的工资进账之后 = 那张进账，⛔ 不是自动存进金库的那张（`IncomeEngine.add` 依次发「进账 → 自动存」）；
//  ③ 付过一张掌柜引擎的草稿卡之后，又用别的方式（进店页）记了一张 ⇒「刚才那笔」跟着走到新的那张（改前引擎钉住的那张压过它）；
//    钉住的那张过了 5 分钟也不再算。
//  每一条都影响：工具那条路的 `ref: "last"` / 上下文头的 `last_receipt`（读 `KeeperEngine.lastWrittenReceiptID`）、规则引擎的「刚才那笔改成…」。
//  第五批 W16（RULINGS H5-110 ⑧ ⑨）起 `lastWrittenReceiptID` 落盘、当天有效、自动打的账单不算（`KeeperLastReceipt`，测试在 `W16LastReceiptTests`）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct W1bRecentReceiptTests {

    private func shop(_ name: String, _ w: KeeperWorld) throws -> TransactionCategory {
        try #require(ShopNaming.resolve(name, context: w.context))
    }

    /// 稿图夹具的「记账时刻」在真时钟之后：把刚付的这张挪成账本里最后记下的那一张（App 里本来就是；同 `AIFXAConversationTests` 那条）——
    /// 「刚才那笔改成…」要过 1.0 的校验（`EntryRef.justLogged`：回执那一笔必须是 `createdAt` 最大的那一笔，不是就「在那之后又多了一笔」）。
    private func makeNewest(_ id: UUID, _ w: KeeperWorld) throws {
        let all = try w.context.fetch(FetchDescriptor<Transaction>())
        let row = try #require(all.first { $0.id == id })
        row.createdAt = (all.map(\.createdAt).max() ?? MockupFixture.now).addingTimeInterval(60)
        try w.context.save()
    }

    @Test func afterAnAAPaymentTheRecentReceiptIsMyShare() throws {
        let w = try KeeperWorld()
        KeeperEngine.install()
        let food = try shop("Food", w)
        let payment = try ReceiptWriter.pay(ReceiptDraft(shopID: food.id, merchant: "Nando's", amount: 96, currencyCode: "GBP", date: KeeperWorld.now,
                                                         stickers: [.aa], source: ReceiptSource.manual,
                                                         aa: AASplitDraft.even(total: 96, people: 4, currency: "GBP")),
                                            shop: food, learn: false, context: w.context, now: KeeperWorld.now)
        #expect(payment.debtIDs.count == 3)
        #expect(KeeperEngine.lastWrittenReceiptID == payment.receiptID)            // 改前：最后一张欠条
        #expect(!payment.debtIDs.contains(KeeperEngine.lastWrittenReceiptID ?? UUID()))
        #expect(AssistantTargets.lastWrittenReceiptID() == payment.receiptID)      // 工具那条路的 ref: "last" 读同一份
        #expect(w.engine.recentReceiptID == payment.receiptID)
    }

    @Test func afterSomeoneElsePaidTheRecentReceiptIsMyShare() throws {
        let w = try KeeperWorld()
        KeeperEngine.install()
        let food = try shop("Food", w)
        let payment = try ReceiptWriter.pay(ReceiptDraft(shopID: food.id, merchant: "Nando's", amount: 24, currencyCode: "GBP", date: KeeperWorld.now,
                                                         stickers: [.aa], source: ReceiptSource.manual,
                                                         aa: AASplitDraft.shareOnly(mine: 24, payer: "小李")),
                                            shop: food, learn: false, context: w.context, now: KeeperWorld.now)
        #expect(payment.debtIDs.count == 1)
        #expect(KeeperEngine.lastWrittenReceiptID == payment.receiptID)            // 改前：那张欠小李的欠条
    }

    @Test func afterASalaryWithAutoSaveTheRecentReceiptIsTheSalary() throws {
        let w = try KeeperWorld()
        KeeperEngine.install()
        let record = try IncomeEngine.add(source: .salary, amount: 3200, from: "公司", date: KeeperWorld.now, repeatMonthly: false,
                                          context: w.context, actor: .me, now: KeeperWorld.now)
        let rows = record.entityIDs.compactMap { w.transaction($0) }
        let salary = try #require(rows.first { $0.kind == .income })
        let saved = rows.filter { $0.source == ReceiptSource.autoSave }
        #expect(saved.isEmpty == false)                                            // 夹具里日本机票设了发工资后自动存 £300
        #expect(KeeperEngine.lastWrittenReceiptID == salary.id)                    // 改前：自动存的那一张
    }

    @Test func aReceiptLoggedElsewhereAfterAPaidDraftBecomesTheRecentOne() async throws {
        let w = try KeeperWorld()
        KeeperEngine.install()
        let coffee = try shop("Coffee", w)
        // 掌柜摆了一张草稿卡、用户付掉了（同 `KeeperChatDraftPay.pay` → `ReceiptWriter.pay`），下一句开头会话编排告诉引擎写下的是哪一张。
        let held = await w.engine.reply("星巴克 32", context: w.context)
        let draft = try #require(held.outcome.draft)
        let paid = try ReceiptWriter.pay(draft, shop: coffee, learn: false, context: w.context, now: KeeperWorld.now)
        try makeNewest(paid.receiptID, w)
        w.engine.draftSettled(paidReceiptID: paid.receiptID)
        #expect(w.engine.recentReceiptID == paid.receiptID)
        // 用别的方式（进店页）又记了一张。
        let grocery = try shop("Grocery", w)
        let other = try ReceiptWriter.pay(ReceiptDraft(shopID: grocery.id, merchant: "Tesco", amount: 12.4, currencyCode: "GBP",
                                                       date: KeeperWorld.now, source: ReceiptSource.manual),
                                          shop: grocery, learn: false, context: w.context, now: KeeperWorld.now)
        try makeNewest(other.receiptID, w)
        #expect(w.engine.recentReceiptID == other.receiptID)                       // 改前：引擎钉住的星巴克那张
        // 「刚才那笔改成 30」改的是新的那张（改前：付掉的那张草稿的补丁 / 钉住的那张）。
        let fix = await w.engine.reply("刚才那笔改成 30", context: w.context)
        guard case .proposal(let p) = fix.outcome, case .edit(let id, _) = p.kind else {
            Issue.record("\(fix.outcome.shape)"); return
        }
        #expect(id == other.receiptID)
    }

    @Test func aPaidDraftStillTakesItsPatchesWhenNothingElseWasLogged() async throws {
        let w = try KeeperWorld()
        KeeperEngine.install()
        let coffee = try shop("Coffee", w)
        let held = await w.engine.reply("星巴克 32", context: w.context)
        let paid = try ReceiptWriter.pay(try #require(held.outcome.draft), shop: coffee, learn: false, context: w.context, now: KeeperWorld.now)
        try makeNewest(paid.receiptID, w)
        w.engine.draftSettled(paidReceiptID: paid.receiptID)
        // 照旧（FX-A · R1-13）：付掉的那张 5 分钟内「改成 35」改的是它。
        let fix = await w.engine.reply("改成 35", context: w.context)
        guard case .proposal(let p) = fix.outcome, case .edit(let id, _) = p.kind else {
            Issue.record("\(fix.outcome.shape)"); return
        }
        #expect(id == paid.receiptID)
    }

    @Test func aPinnedReceiptExpiresAfterFiveMinutes() throws {
        let w = try KeeperWorld()
        final class Clock { var now = MockupFixture.now }
        let clock = Clock()
        let engine = KeeperEngine(model: RulesOnlyKeeperModel(), actions: SpyKeeperActions(), readiness: { true },
                                  clock: { clock.now }, lang: { "zh-Hans" })
        engine.lastReceiptID = MockupFixture.IDs.todayStarbucks
        #expect(engine.recentReceiptID == MockupFixture.IDs.todayStarbucks)
        clock.now = clock.now.addingTimeInterval(AssistantThread.ttl + 1)
        #expect(engine.recentReceiptID == KeeperEngine.lastWrittenReceiptID)        // 过期了：照 App 里最近写下的那张
        _ = w
    }

    @Test func companionRowsAreTheOnesSkipped() throws {
        let w = try KeeperWorld()
        let mine = Transaction(amount: 24, currencyCode: "GBP", merchant: "Nando's", date: KeeperWorld.now, category: "Food")
        let debt = Transaction(amount: 24, currencyCode: "GBP", merchant: "阿明", date: KeeperWorld.now, category: DefaultShops.bankCategoryName,
                               entryKind: LedgerEntryKind.loanOut.rawValue, splitSourceID: mine.id)
        let repay = Transaction(amount: -24, currencyCode: "GBP", merchant: "阿明", date: KeeperWorld.now, category: DefaultShops.bankCategoryName,
                                entryKind: LedgerEntryKind.loanRepay.rawValue, splitSourceID: debt.id, source: ReceiptSource.settlement)
        let saved = Transaction(amount: 300, currencyCode: "GBP", merchant: "日本机票", date: KeeperWorld.now, category: DefaultShops.bankCategoryName,
                                entryKind: LedgerEntryKind.savingsDeposit.rawValue, vaultGoalID: MockupFixture.IDs.goalJapan, source: ReceiptSource.autoSave)
        let manualSave = Transaction(amount: 50, currencyCode: "GBP", merchant: "日本机票", date: KeeperWorld.now, category: DefaultShops.bankCategoryName,
                                     entryKind: LedgerEntryKind.savingsDeposit.rawValue, vaultGoalID: MockupFixture.IDs.goalJapan, source: ReceiptSource.manual)
        #expect(KeeperEngine.isCompanionRow(mine) == false)
        #expect(KeeperEngine.isCompanionRow(debt))
        #expect(KeeperEngine.isCompanionRow(repay) == false)        // 还钱那一下的主小票
        #expect(KeeperEngine.isCompanionRow(saved))
        #expect(KeeperEngine.isCompanionRow(manualSave) == false)   // 手动存进金库那一下的主小票
        _ = w
    }
}
