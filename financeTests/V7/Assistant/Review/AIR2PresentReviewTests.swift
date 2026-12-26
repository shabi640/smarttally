//
//  AIR2PresentReviewTests.swift
//  financeTests · v7 AI 接口批 · 对抗复审 R2：展示接口、上下文头、一步的字符预算
//
//  这几条是复审时找到的缺陷，**现在会失败、修好后会通过**（docs/v7/ai/R2-FINDINGS.md 对应编号）。
//  内存库；结账日 / 主币种 / 开街日是全局设置，每条自己设、`tearDown` 还原；时间一律显式传。
//

import Testing
import Foundation
import SwiftData
@testable import finance

/// 一个空的内存库（不种稿图数据）+ 一套新建的服务 + 只装展示 / 读取接口的注册表。
@MainActor
final class AIR2World {
    let container: ModelContainer
    let context: ModelContext
    let presenter: AssistantPresenter
    let services: AssistantServices
    let registry: AssistantToolRegistry
    private let savedBillingDay: Int
    private let savedHome: String
    private let savedFirstOpen: Date?

    init(billingDay: Int = 1) throws {
        container = try SharedModelContainer.makeInMemoryContainer()
        context = ModelContext(container)
        savedBillingDay = StreetSettings.billingDay
        savedHome = StreetSettings.homeCurrency
        savedFirstOpen = StreetSettings.firstOpenAt
        StreetSettings.billingDay = billingDay
        StreetSettings.homeCurrency = "GBP"
        StreetSettings.firstOpenAt = MockupFixture.firstOpenAt
        presenter = AssistantPresenter()                 // 没有路由：画在会话流里的几种照常，跳页面的回 unavailable
        services = AssistantServices(presenter: presenter, handles: AssistantHandleStore(),
                                     help: AssistantHelpIndex(sections: []), eval: AssistantEvalState())
        registry = AssistantToolRegistry(tools: AssistantShowTools.tools + AssistantReadToolsNumbers.tools)
    }

    func tearDown() {
        StreetSettings.billingDay = savedBillingDay
        StreetSettings.homeCurrency = savedHome
        StreetSettings.firstOpenAt = savedFirstOpen
    }

    func ctx(now: Date = MockupFixture.now, lang: String = "zh-Hans") -> AssistantToolContext {
        AssistantToolContext(modelContext: context, now: now, lang: lang, utterance: "测试", services: services)
    }

    func call(_ name: AssistantToolName, _ input: AssistantJSON, now: Date = MockupFixture.now) async -> AssistantToolResult {
        await registry.call(name: name.rawValue, input: input, ctx: ctx(now: now))
    }

    @discardableResult
    func receipt(_ amount: Double, on date: Date, merchant: String = "Pret", note: String? = nil,
                 category: String = "Coffee", entryKind: String? = nil) -> Transaction {
        let t = Transaction(amount: amount, currencyCode: "GBP", merchant: merchant, date: date, category: category,
                            createdAt: date, note: note, entryKind: entryKind)
        context.insert(t)
        return t
    }
}

@Suite(.v7Serial) @MainActor
struct AIR2PresentReviewTests {

    // MARK: show_statement

    /// R2-M4：结账日 20 号时，「2026-10」不是任何一期（一期是 9.20–10.19 / 10.20–11.19），show_statement 却照「10.01–10.31」现算一张
    /// 不存在的月结单回给模型（`KeeperCardDataBuilder.statementKey` 只校验键的写法、`PeriodEngine.range(forKey:)` 对自然月键退回自然月）。
    /// 结账日 1 号时「2026-10-20」同理会算出 10.20–11.19。应当回 not_found / invalid，或者落到真实的那一期。
    @Test func statementKeyThatIsNotARealPeriodIsNotInvented() async throws {
        let w = try AIR2World(billingDay: 20)
        defer { w.tearDown() }
        w.receipt(12, on: MockupFixture.date(2026, 10, 10))
        w.receipt(30, on: MockupFixture.date(2026, 10, 25))
        try w.context.save()
        let result = await w.call(.showStatement, ["period": "2026-10"])
        if case .ok(let v) = result {
            let from = v["period"]?["from"]?.stringValue ?? ""
            #expect(from.hasSuffix("-20"), "结账日 20 号，月结单卡却从 \(from) 起：编出了一期")
        }

        StreetSettings.billingDay = 1
        let natural = await w.call(.showStatement, ["period": "2026-10-20"])
        if case .ok(let v) = natural {
            let from = v["period"]?["from"]?.stringValue ?? ""
            #expect(from.hasSuffix("-01"), "结账日 1 号，月结单卡却从 \(from) 起：编出了一期")
        }
    }

    // MARK: show_day

    /// R2-M5：某一天的卡（本期以外的日子）「打开那天」去搜索页筛到那一天；卡上的张数是「算进花掉的」小票
    /// （`DayCloseEngine.daySummary`），搜索页那一份没带资金类型，钱庄的行（进账 / 借还 / 金库）也算进去 —— 张数对不上。
    @Test func openDayOnSearchCountsTheSameAsTheDayCard() throws {
        let w = try AIR2World()
        defer { w.tearDown() }
        let day = MockupFixture.date(2026, 10, 15)
        w.receipt(4.5, on: day)
        w.receipt(-2_000, on: day.addingTimeInterval(3_600), merchant: "Payroll", category: "salary",
                  entryKind: LedgerEntryKind.income.rawValue)
        try w.context.save()
        let card = try #require(KeeperCardDataBuilder.day(dayKey: "2026-10-15", context: w.context, now: MockupFixture.now, lang: "zh-Hans"))
        guard case .route(let route, _) = KeeperCardDataBuilder.openDayTarget(dayKey: "2026-10-15", now: MockupFixture.now),
              case .search(let state?) = route else {
            Issue.record("本期以外的日子应该去搜索页")
            return
        }
        let onSearch = SearchEngine.run(SearchModel.query(state, home: "GBP"), context: w.context).count
        #expect(onSearch == card.count, "卡上 \(card.count) 张，搜索页 \(onSearch) 张")
    }

    /// R2-L2：放不下 3 行时 show_day / show_receipts 从末尾少给行，但 `more` 仍按「总数 > 3」算 ——
    /// 正好 3 张、只回了 1–2 行时 `more: false`，模型以为行都给全了（契约 §2.2 第 7 条：行可以少，`more` 永远给且要对）。
    @Test func moreIsTrueWheneverRowsWereLeftOut() async throws {
        let w = try AIR2World()
        defer { w.tearDown() }
        let day = MockupFixture.date(2026, 11, 20, 9)
        let merchant = String(repeating: "M", count: 40)
        let note = String(repeating: "很长的备注", count: 8)
        for i in 0..<3 { w.receipt(12.5, on: day.addingTimeInterval(Double(i) * 600), merchant: merchant, note: note) }
        try w.context.save()

        let dayResult = await w.call(.showDay, ["date": "2026-11-20"])
        let d = try #require(dayResult.b1OK)
        let dRows = d["rows"]?.arrayValue?.count ?? 0
        let dCount = d["count"]?.intValue ?? 0
        if dRows < dCount { #expect(d["more"]?.boolValue == true, "show_day 少给了行，more 却是 false") }

        let listResult = await w.call(.showReceipts, .object([:]))
        let r = try #require(listResult.b1OK)
        let rRows = r["rows"]?.arrayValue?.count ?? 0
        let rCount = r["count"]?.intValue ?? 0
        if rRows < min(rCount, AssistantLimits.readDefaultRows) {
            #expect(r["more"]?.boolValue == true, "show_receipts 少给了行，more 却是 false")
        }
    }

    // MARK: show_page(sheet_due_bill)

    /// R2-L5：`sheet_due_bill` 是「到日子的账单」那张弹层（50 打这张：「打小票」= 记今天、前进一期）。`AssistantPageTargets.bill`
    /// 却在全部账单（含没到日子的、停掉的、固定进账）里找，所以「带我去打 Netflix 那张」会给一张没到日子的账单开出打小票的弹层。
    /// 没到日子的应回 not_found（或 invalid），不开弹层。
    @Test func dueBillSheetOnlyOpensForABillThatIsDue() async throws {
        let w = try B1World()
        let due = Set(BillsEngine.dueNotes(context: w.context, now: B1World.now).map(\.bill.id))
        let notDue = try #require(BillsEngine.all(context: w.context).first { !due.contains($0.id) })
        let result = await w.call(.showPage, ["page": "sheet_due_bill", "id": .string(notDue.id.uuidString)])
        #expect(result.isError, "没到日子的账单也开出了「打这张」弹层")
        #expect(w.router.sheet == nil)
    }

    // MARK: show_receipts 的入参

    /// R2-L3：工具定义里 show_receipts 的 `sort` 只有 date_desc / amount_desc；`created_desc` 是定义外的值，应回 invalid
    /// （B2-NOTES ⑦ 已提醒「parse 也认 created_desc，要拒自己判」），现在照办。
    @Test func showReceiptsRejectsASortOutsideItsDefinition() async throws {
        let w = try AIR2World()
        defer { w.tearDown() }
        let result = await w.call(.showReceipts, ["sort": "created_desc"])
        #expect(result.error?.code == .invalid)
    }

    // MARK: 上下文头 ↔ get_overview

    /// R2-M6：凌晨 04:00 前、正好是一期的第一天（结账日 1 号的 12.01 02:00）：上下文头的 `period` 按日历时刻算出 12 月那一期，
    /// get_overview 的 `context.period` 按营业日（11.30）算出 11 月那一期，而同一个返回里 `period.total`（`StreetEngine.month`）
    /// 又是 12 月那一期的数 —— 同一次请求里模型看到两个「本期」，且 get_overview 把 12 月的合计标成了 11 月。
    @Test func overviewPeriodAgreesWithTheContextHeaderBeforeFourOnTheFirstDay() async throws {
        let w = try AIR2World(billingDay: 1)
        defer { w.tearDown() }
        let now = MockupFixture.date(2026, 12, 1, 2, 0)
        w.receipt(5, on: MockupFixture.date(2026, 12, 1, 1, 0))     // 日历上是 12.01，营业日是 11.30
        try w.context.save()
        let ctx = w.ctx(now: now)
        let header = AssistantContextHeader.make(ctx: ctx, lastReceiptID: nil)
        let headerFrom = header["period"]?.arrayValue?.first?.stringValue
        let overview = try #require(await w.call(.getOverview, .object([:]), now: now).b1OK)
        let from = overview["context"]?["period"]?["from"]?.stringValue ?? ""
        let to = overview["context"]?["period"]?["to"]?.stringValue ?? ""
        let total = overview["period"]?["total"]?.doubleValue ?? -1
        #expect(from == headerFrom, "上下文头说本期从 \(headerFrom ?? "nil") 起，get_overview 说从 \(from) 起")
        // `period.total` 算没算 12.01 那张，要和 `context.period` 包不包 12.01 一致（不然就是把一期的合计标成了另一期）
        let labelledIncludesIt = from <= "2026-12-01" && "2026-12-01" <= to
        #expect(labelledIncludesIt == (total == 5), "period.total = \(total)，标的却是 \(from)–\(to)")
    }

    // MARK: 一步的字符预算

    /// R2-L4：总控定的「同一步工具返回合计 ≤ 4,000 字符」：超了的读取换成一行 busy，但 busy 那一行本身不受上限约束，
    /// 一步里调得越多超得越多（这里 1 个大读取 + 6 个读取 ⇒ 合计超过 4,000）。
    @Test func oneStepNeverSendsMoreThanTheRoundBudget() async throws {
        let cap = AssistantLimits.maxToolResultCharsPerRound
        let big = String(repeating: "x", count: cap - 40)
        let names: [AssistantToolName] = [.getBank, .getBills, .getShops, .getRules, .getHistory, .getSettings]
        let uses = [(id: "big", name: "get_overview", input: AssistantJSON.object([:]))]
            + names.map { (id: $0.rawValue, name: $0.rawValue, input: AssistantJSON.object([:])) }
        let world = try AIF4World([ScriptedAssistantTransport.toolUse(uses), ScriptedAssistantTransport.text("好。")],
                                  tools: { log in
                                      [AIF4FakeTool(name: .getOverview, log: log, reply: { _ in .ok(["blob": .string(big)]) })]
                                          + names.map { AIF4FakeTool(name: $0, log: log, reply: { _ in .ok(["ok": true]) }) }
                                  })
        _ = await world.run("都给我看看")
        let results = AIF4Read.toolResults(world.requests[1].messages[2])
        let total = results.reduce(0) { $0 + ($1["content"]?.stringValue?.count ?? 0) }
        #expect(total <= cap, "这一步工具返回合计 \(total) 字符，超过 \(cap)")
    }
}
