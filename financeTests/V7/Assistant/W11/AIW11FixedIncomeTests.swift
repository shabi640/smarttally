//
//  AIW11FixedIncomeTests.swift
//  financeTests · v7 AI 接口批 · 第四轮 W11（RULINGS H5-108 ① B、⑤ A、设计页 §1.5-e）
//
//  · ① A 那条路：`propose_receipt(entry: income, repeat_monthly: true)` → 带去 45、「每月重复」开着；页上按「记上」⇒ applied（带固定进账）。
//  · ① B：`propose_bill(add, income_source)` → 聊天里的确认小票，按「好」只建固定进账、这一笔不记，第一张到日子才进。
//  · 两条路都先拦「同一来源、同一天已经有一条在跑的」。
//  · ⑤ A：14 页对欠条本身的「改金额 / 删除」打开欠条那一页（判据 `ReceiptRules.opensIOUSheet`）。
//  · §1.5-e：掌柜引擎「删掉刚才那笔 / 刚才那笔改成 X」指到还款时过同一套规矩（还清的欠条重新挂回、比欠的多照实拒）。
//  这几样都是新入口 / 新符号，改之前编不过，没有「先红」那一趟（交付说明里写明）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIW11FixedIncomeTests {

    private func cents(_ v: Double?) -> Int { Int(((v ?? .nan) * 100).rounded()) }

    // MARK: - ① A：repeat_monthly → 45

    @Test("repeat_monthly：不摆草稿卡，带去 45（来源 / 金额 / 谁给的 / 哪天填好、每月重复开着）；页上按「记上」⇒ applied，带固定进账")
    func repeatMonthlyOpensTheIncomeSheet() async throws {
        let w = try AIC3World()
        let before = w.digest()
        let (result, turn) = await w.call(ProposeReceiptTool(), ["entry": "income", "amount": 120, "income_source": "sale",
                                                                 "merchant": "W11 二手", "repeat_monthly": true], said: "二手店每月给我 120")
        let value = try #require(result.c3Value)
        #expect(value.c3Status == "awaiting_user")
        #expect(w.router.sheet == .incomeAdd)
        #expect(AssistantPagePrefill.slot == .incomeAdd)
        #expect(AIC3World.gostrip(turn) != nil)
        #expect(w.digest() == before)
        let p = try #require(AssistantPagePrefill.takeIncomeAdd())
        #expect(p.source == .sale)
        #expect(p.amount == 120)
        #expect(p.from == "W11 二手")
        #expect(p.repeatMonthly)
        #expect(AssistantPagePrefill.takeIncomeAdd() == nil)          // 取一次即清

        try IncomeEngine.add(source: p.source, amount: p.amount, from: p.from ?? "", date: p.date, repeatMonthly: true,
                             currency: "GBP", context: w.context)
        w.pageDone()
        let outcome = try #require(w.previews.outcome(value.c3PreviewID))
        #expect(outcome.status == .applied)
        #expect(outcome.fields["fixed_income"]?["name"]?.stringValue == "W11 二手")
    }

    @Test("repeat_monthly 收不下的 ⇒ invalid：不是进账、外币、带备注、早于 7 天、同一来源同一天已经有一条")
    func repeatMonthlyLimits() async throws {
        let w = try AIC3World()
        let old = StreetClock.dayKey(StreetClock.now().addingTimeInterval(-10 * 86_400))
        let base: [String: AssistantJSON] = ["entry": "income", "amount": 120, "income_source": "sale", "merchant": "W11 二手", "repeat_monthly": true]
        func with(_ extra: [String: AssistantJSON]) -> AssistantJSON { .object(base.merging(extra) { $1 }) }
        #expect(await w.call(ProposeReceiptTool(), ["entry": "spend", "amount": 120, "merchant": "W11 二手", "repeat_monthly": true]).result.c3Code == .invalid)
        #expect(await w.call(ProposeReceiptTool(), with(["currency": "EUR"])).result.c3Code == .invalid)
        #expect(await w.call(ProposeReceiptTool(), with(["note": "W11"])).result.c3Code == .invalid)
        #expect(await w.call(ProposeReceiptTool(), with(["date": .string(old)])).result.c3Code == .invalid)
        let day = StreetClock.calendar.component(.day, from: StreetClock.now())
        try BillsEngine.add(name: "W11 二手", amount: 120, day: day, shop: nil, income: .sale, context: w.context)
        let dup = await w.call(ProposeReceiptTool(), with([:])).result
        #expect(dup.c3Code == .invalid)
        #expect(dup.error?.message.hasPrefix("已经有一条：卖东西 · W11 二手 · 每月 \(day) 号 · 自动。") == true)
        #expect(w.router.sheet == nil)
    }

    // MARK: - ① B：propose_bill(add, income_source)

    @Test("只设固定进账：确认小票照 92 排；按「好」⇒ 建一条自动进的固定进账，这一笔不记，第一张在以后")
    func fixedIncomeOnlySlip() async throws {
        let w = try AIC3World()
        let incomesBefore = w.transactionsCount(kind: .income)
        let (task, turn) = await w.start(ProposeBillTool(), ["action": "add", "income_source": "salary", "name": "W11 公司",
                                                             "amount": 3200, "day": 28], said: "我每月 28 号发工资 3200")
        let card = try #require(AIC3World.confirmCard(turn))
        #expect(card.title == "加固定进账 · 工资 · W11 公司")
        #expect(card.lines.first?.value == "+£3,200.00 · 每月")
        #expect(card.lines.contains { $0.label == "这一笔" && $0.value == "不当场记（第一张到日子自动进）" })
        w.previews.approve(card.previewID)
        let value = try #require(await task.value.c3Value)
        #expect(value.c3Status == "applied")
        let bill = try #require(IncomeEngine.fixedIncome(context: w.context).first { $0.merchant == "W11 公司" })
        #expect(bill.anchorDay == 28)
        #expect(bill.askFirst == false)
        #expect(bill.categoryName == IncomeSource.salary.rawValue)
        #expect(bill.nextDueDate > StreetClock.now())
        #expect(w.transactionsCount(kind: .income) == incomesBefore)
        #expect(w.record(value)?.changeActor == .keeper)
    }

    @Test("只设固定进账收不下的 ⇒ invalid：没给 day、带店、同一来源同一天已有、income_source 配了别的动作")
    func fixedIncomeOnlyLimits() async throws {
        let w = try AIC3World()
        #expect(await w.call(ProposeBillTool(), ["action": "add", "income_source": "salary", "name": "W11 公司", "amount": 3200]).result.c3Code == .invalid)
        #expect(await w.call(ProposeBillTool(), ["action": "add", "income_source": "salary", "name": "W11 公司", "amount": 3200, "day": 27,
                                                 "shop": "Coffee"]).result.c3Code == .invalid)
        try BillsEngine.add(name: "W11 公司", amount: 3200, day: 27, shop: nil, income: .salary, context: w.context)
        #expect(await w.call(ProposeBillTool(), ["action": "add", "income_source": "salary", "name": "W11 别家", "amount": 100, "day": 27]).result.c3Code == .invalid)
        #expect(await w.call(ProposeBillTool(), ["action": "edit", "bill": "W11 公司", "income_source": "salary", "amount": 1]).result.c3Code == .invalid)
    }

    // MARK: - ⑤ A

    @Test("⑤ A：欠条本身（借出 / 借入那一行）在 14 页上的改金额 / 删除开欠条那一页；还款、进账照旧开 60 / 47")
    func iouRowsOpenTheIOUSheet() throws {
        let w = try AIC3World()
        try IOUEngine.addIOU(.owedToMe, who: "W11 阿青", amount: 30, context: w.context)
        let iou = try #require(w.allTransactions().first { $0.merchant == "W11 阿青" && $0.kind == .loanOut })
        try IOUEngine.settle(iou.id, amount: 10, context: w.context)
        let repayment = try #require(w.allTransactions().first { $0.merchant == "W11 阿青" && $0.kind == .loanRepay })
        #expect(ReceiptRules.opensIOUSheet(iou))
        #expect(ReceiptRules.opensIOUSheet(repayment) == false)
    }

    // MARK: - §1.5-e 掌柜引擎那条路

    @Test("§1.5-e：「删掉刚才那笔」指到还清欠条的那笔还款 ⇒ 按「好」欠条重新挂回（不再走 1.0 的单笔改直接删）")
    func keeperEngineDeleteReopens() async throws {
        let w = try KeeperWorld()
        try IOUEngine.addIOU(.owedToMe, who: "W11K 阿明", amount: 24, context: w.context, now: MockupFixture.date(2026, 11, 24, 23, 0))
        let iou = try #require(((try? w.context.fetch(FetchDescriptor<Transaction>())) ?? []).first { $0.merchant == "W11K 阿明" && $0.kind == .loanOut })
        try IOUEngine.settle(iou.id, amount: 24, context: w.context, now: MockupFixture.date(2026, 11, 24, 23, 40))   // 比夹具里最后写的那一张晚（1.0 的「刚才那笔」认记账时刻最大的那一笔；同 AIS5 用 23:30 的做法）
        let row = try #require(((try? w.context.fetch(FetchDescriptor<Transaction>())) ?? []).first { $0.merchant == "W11K 阿明" && $0.kind == .loanRepay })
        w.engine.lastReceiptID = row.id
        let out = await w.say("删掉刚才那笔")
        let proposal = try #require(out.proposal, "\(out.shape)")
        #expect(proposal.kind == .delete(receiptID: row.id))
        _ = try w.engine.apply(proposal, context: w.context)
        #expect(w.transaction(row.id) == nil)
        #expect(w.transaction(iou.id)?.settledAt == nil)
        #expect(IOUEngine.owedToMe(context: w.context).contains { $0.iouID == iou.id })
    }

    @Test("§1.5-e：「刚才那笔改成 30」指到一笔还款、比欠的多 ⇒ 按「好」照实拒，一个字节不写")
    func keeperEngineOverpayRefused() async throws {
        let w = try KeeperWorld()
        try IOUEngine.addIOU(.owedToMe, who: "W11K 小周", amount: 24, context: w.context, now: MockupFixture.date(2026, 11, 24, 23, 0))
        let iou = try #require(((try? w.context.fetch(FetchDescriptor<Transaction>())) ?? []).first { $0.merchant == "W11K 小周" && $0.kind == .loanOut })
        try IOUEngine.settle(iou.id, amount: 10, context: w.context, now: MockupFixture.date(2026, 11, 24, 23, 40))   // 比夹具里最后写的那一张晚（1.0 的「刚才那笔」认记账时刻最大的那一笔；同 AIS5 用 23:30 的做法）
        let row = try #require(((try? w.context.fetch(FetchDescriptor<Transaction>())) ?? []).first { $0.merchant == "W11K 小周" && $0.kind == .loanRepay })
        w.engine.lastReceiptID = row.id
        let out = await w.say("刚才那笔改成 30")
        let proposal = try #require(out.proposal, "\(out.shape)")
        #expect(throws: IOUEngine.Refusal.overpaid) { try w.engine.apply(proposal, context: w.context) }
        #expect(cents(w.transaction(row.id)?.amount) == -1_000)
    }
}

extension AIC3World {
    /// 库里全部小票（W11 自己的小工具）。
    func allTransactions() -> [Transaction] { (try? context.fetch(FetchDescriptor<Transaction>())) ?? [] }
    func transactionsCount(kind: LedgerEntryKind) -> Int { allTransactions().filter { $0.kind == kind }.count }
}
