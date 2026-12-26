//
//  AIFXDReadFixTests.swift
//  financeTests · v7 AI 接口批 · 修复 FX-D（读取接口 / 展示出口 / 帮助）：R2 红测试之外补的几条
//
//  R2 的 11 条红测试（`Review/AIR2*`）钉着各自的发现；这里补 R2 没写测试、或修法多出来的那几样：
//  库降级 ⇒ unavailable（M7）、26 个只读接口的「多余的键 / 枚举外的值 ⇒ invalid」（L3 的推广）、id 唯一（L6）、
//  get_bills 同名候选带 id、get_overview 本期写明截到哪天、show_statement 的账期键怎么认、「打开那天」的筛选。
//  内存库；全局设置由 `AIR2World` 设、`tearDown` 还原；时间一律显式传。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIFXDReadFixTests {

    /// 27 个只读接口（16 读取 + 9 展示 + 2 帮助）各自最小的一份合法入参。第四轮 W8 加了 get_exchange_rate（规格之外的读取）。
    static let minimal: [(AssistantToolName, AssistantJSON)] = [
        (.showReceipts, [:]), (.showReceipt, ["ref": "last"]), (.showPage, ["page": "street"]), (.showStatement, [:]),
        (.showTrend, [:]), (.showDay, ["date": "today"]), (.showExport, ["kind": "csv"]),
        (.askChoice, ["question": "哪个？", "options": ["甲", "乙"]]), (.showHelp, ["id": "period.set_billing_day"]),
        (.getOverview, [:]), (.getSpending, [:]), (.getBudget, [:]), (.findReceipts, [:]), (.getReceipt, ["ref": "last"]),
        (.getDay, ["date": "today"]), (.getBank, [:]), (.getBills, [:]), (.getShops, [:]), (.getHistory, [:]),
        (.getSettings, [:]), (.getRules, [:]), (.getTaxBox, [:]), (.getWarranties, [:]), (.getRewards, [:]), (.getExchangeRate, [:]),
        (.helpSearch, ["query": "结账日"]), (.helpGet, ["id": "period.set_billing_day"]),
    ]

    static var allReadTools: [any AssistantTool] {
        AssistantShowTools.tools + AssistantReadToolsLedger.tools + AssistantReadToolsNumbers.tools
            + AssistantReadToolsMore.tools + AssistantHelpTools.tools
    }

    private func call(_ w: AIR2World, _ name: AssistantToolName, _ input: AssistantJSON) async -> AssistantToolResult {
        let registry = AssistantToolRegistry(tools: Self.allReadTools)
        return await registry.call(name: name.rawValue, input: input, ctx: w.ctx())
    }

    // MARK: R2-M7 库降级

    /// 库降级（磁盘库打不开、退成空的内存库）时，读库的 23 个接口一律回 `unavailable`，不把「£0」「0 张」当真数交给模型；
    /// 不读库的四个（ask_choice、show_help、help_search、help_get）照常。
    @Test func degradedStoreAnswersUnavailable() async throws {
        let w = try AIR2World()
        defer { w.tearDown(); AssistantStoreHealth.probe = AssistantStoreHealth.liveProbe }
        #expect(Self.minimal.count == 27)
        AssistantStoreHealth.probe = { true }
        for (name, input) in Self.minimal {
            let result = await call(w, name, input)
            if AssistantReadGate.storeFree.contains(name) {
                if result.error?.code == .unavailable { Issue.record("\(name.rawValue) 不读库，降级时也该照常") }
            } else if result.error?.code != .unavailable {
                Issue.record("\(name.rawValue) 降级时回了 \(result.json.rendered())")
            }
        }
        AssistantStoreHealth.probe = { false }
        let overview = await call(w, .getOverview, [:])
        #expect(overview.isError == false)
    }

    // MARK: R2-L3 的推广：定义外的键 / 值

    /// 27 个只读接口：多给一个定义里没有的键 ⇒ `invalid`；定义里是枚举的格给了枚举外的值 ⇒ `invalid`；最小的合法入参不是 `invalid`。
    @Test func extraKeysAndOffEnumValuesAreInvalidOnAll27() async throws {
        let w = try AIR2World()
        defer { w.tearDown(); AssistantStoreHealth.probe = AssistantStoreHealth.liveProbe }
        AssistantStoreHealth.probe = { false }
        for (name, input) in Self.minimal {
            let fine = await call(w, name, input)
            if fine.error?.code == .invalid { Issue.record("\(name.rawValue) 最小入参被拒：\(fine.json.rendered())") }

            var extra = input.objectValue ?? [:]
            extra["zz_extra"] = .number(1)
            let withExtra = await call(w, name, .object(extra))
            if withExtra.error?.code != .invalid { Issue.record("\(name.rawValue) 收下了定义外的键：\(withExtra.json.rendered())") }

            let properties = try #require(AssistantReadGate.schemas[name.rawValue], "\(name.rawValue) 没有工具定义")
            for (key, schema) in properties.sorted(by: { $0.key < $1.key }) {
                var bad = input.objectValue ?? [:]
                if schema["enum"] != nil {
                    bad[key] = .string("zz_not_in_enum")
                } else if schema["items"]?["enum"] != nil {
                    bad[key] = .array([.string("zz_not_in_enum")])
                } else {
                    continue
                }
                let result = await call(w, name, .object(bad))
                if result.error?.code != .invalid { Issue.record("\(name.rawValue).\(key) 收下了枚举外的值：\(result.json.rendered())") }
            }
        }
    }

    // MARK: R2-L6 id 唯一

    /// show_receipt 的 id 用整本账里唯一的那一截：夹具小票的 UUID 前 20 位都一样，固定 8 位必撞。
    @Test func showReceiptIDIsUniqueAcrossTheLedger() async throws {
        let w = try B1World()
        let all = B1World.allReceipts(w.context)
        let target = try #require(all.first { t in all.contains { $0.id != t.id && AssistantShortID.short($0.id) == AssistantShortID.short(t.id) } },
                                  "夹具里应当有 8 位前缀撞号的小票")
        let value = try #require(await w.call(.showReceipt, ["id": .string(target.id.uuidString)]).b1OK)
        let id = try #require(value["receipt"]?["id"]?.stringValue)
        let matching = all.filter { AssistantShortID.matches(id, $0.id) }
        #expect(matching.map(\.id) == [target.id], "show_receipt 回的 id \(id) 对得上 \(matching.count) 张")
    }

    /// show_page 的候选：同名对上两个、8 位前缀又一样时，候选的短 id 各自唯一（拿回来能指认）。
    @Test func pageCandidatesUseIDsUniqueAmongTheirKind() throws {
        let a = try #require(UUID(uuidString: "ABCDEF12-3456-0000-0000-000000000001"))
        let b = try #require(UUID(uuidString: "ABCDEF12-3456-0000-0000-000000000002"))
        let items = [AssistantNamedItem(id: a, names: ["Sam"], title: "Sam"), AssistantNamedItem(id: b, names: ["Sam"], title: "Sam")]
        guard case .failure(let error) = AssistantNamedItem.pick("Sam", from: items, lang: "zh-Hans") else {
            Issue.record("两个同名应当 ambiguous")
            return
        }
        #expect(error.code == .ambiguous)
        let ids = error.candidates.compactMap { $0["id"]?.stringValue }
        #expect(ids.count == 2)
        for id in ids {
            let hits = items.filter { AssistantShortID.matches(id, $0.id) }
            #expect(hits.count == 1, "候选 id \(id) 对得上 \(hits.count) 个")
        }
    }

    // MARK: get_bills 同名候选

    /// get_bills 的 `bill` 对上好几条时，候选带 id（同名账单只给名字，模型挑不了）。
    @Test func billCandidatesCarryAnID() throws {
        let due = MockupFixture.date(2026, 12, 1)
        let one = RecurringTemplate(merchant: "Gym", amount: 30, currency: "GBP", period: "monthly", nextDueDate: due)
        let two = RecurringTemplate(merchant: "Gym", amount: 45, currency: "GBP", period: "monthly", nextDueDate: due)
        guard case .failure(let error) = AssistantToolGetBills.resolve("Gym", in: [one, two], lang: "zh-Hans") else {
            Issue.record("两条同名账单应当 ambiguous")
            return
        }
        #expect(error.code == .ambiguous)
        let ids = error.candidates.compactMap { $0["id"]?.stringValue }
        #expect(ids.count == 2)
        #expect(Set(ids).count == 2)
        if case .success(let picked) = AssistantToolGetBills.resolve(ids[1], in: [one, two], lang: "zh-Hans") {
            #expect(picked.id == two.id || picked.id == one.id)
        } else {
            Issue.record("候选的 id 拿回来认不出")
        }
    }

    // MARK: get_overview 的本期截到哪天

    /// `period.total` 是整期合计（同首页），`get_spending(this_period)` 截到今天：期内有今天以后的小票时，前者写明 `to_today: false`
    /// （两个数这时才不一样），范围就是 `context.period`；没有今天以后的小票 = 两个数相同，不出这一格。
    @Test func overviewPeriodSaysWhereItEnds() async throws {
        let w = try AIR2World(billingDay: 1)
        defer { w.tearDown() }
        w.receipt(10, on: MockupFixture.date(2026, 11, 20))
        try w.context.save()
        let plain = try #require(await w.call(.getOverview, ["sections": ["period"]]).b1OK)
        #expect(plain["period"]?["to_today"] == nil)
        #expect(plain["period"]?["total"]?.doubleValue == 10)

        w.receipt(4, on: MockupFixture.date(2026, 11, 28))           // 期内、晚于今天（11.24）
        try w.context.save()
        let value = try #require(await w.call(.getOverview, ["sections": ["period"]]).b1OK)
        #expect(value["period"]?["to_today"]?.boolValue == false)
        #expect(value["period"]?["total"]?.doubleValue == 14)
        #expect(value["context"]?["period"]?["to"]?.stringValue == "2026-11-30")
        let spending = try #require(await w.call(.getSpending, [:]).b1OK)
        #expect(spending["range"]?["to_today"]?.boolValue == true)
        #expect(spending["totals"]?.arrayValue?.first?["total"]?.doubleValue == 10)
    }

    /// 凌晨、一期第一天（总控改判 (a)，FX-E 改写；原名 `overviewUsesTheBusinessDaysPeriodBeforeFour`，原来断言 key 2026-11、合计只含 11 月那张）：
    /// `context.period`、`period.total` 按此刻的日历时间落在的那一期（12 月），与上下文头同一期。
    /// N1（F1）改写：没有营业日了 —— 不再有 `business_day`，`today` 块就是 12.01（原来断言 `business_day` = 11-30、今天块只有 11.30 那张 7）。
    @Test func overviewUsesTheCalendarMomentsPeriodBeforeFour() async throws {
        let w = try AIR2World(billingDay: 1)
        defer { w.tearDown() }
        w.receipt(7, on: MockupFixture.date(2026, 11, 30, 20, 0))         // 11.30 晚上那张：11 月
        w.receipt(5, on: MockupFixture.date(2026, 12, 1, 1, 0))           // 12.01 01:00：12 月、也是今天
        try w.context.save()
        let now = MockupFixture.date(2026, 12, 1, 2, 0)
        let value = try #require(await w.call(.getOverview, .object([:]), now: now).b1OK)
        let header = AssistantContextHeader.make(ctx: w.ctx(now: now), lastReceiptID: nil)
        #expect(value["context"]?["period"]?["key"]?.stringValue == "2026-12")
        #expect(value["context"]?["period"]?["from"]?.stringValue == "2026-12-01")
        #expect(value["context"]?["period"]?["to"]?.stringValue == "2026-12-31")
        #expect(value["context"]?["period"]?["from"]?.stringValue == header["period"]?.arrayValue?.first?.stringValue)
        #expect(value["context"]?["period"]?["to"]?.stringValue == header["period"]?.arrayValue?.last?.stringValue)
        #expect(value["context"]?["business_day"] == nil)
        #expect(header["business_day"] == nil)
        // today 块 = 12.01（日历日）：只有 12.01 01:00 那张；period.total 也只含它。
        #expect(value["today"]?["total"]?.doubleValue == 5)
        #expect(value["today"]?["count"]?.intValue == 1)
        #expect(value["period"]?["total"]?.doubleValue == 5)
    }

    // MARK: show_statement 的账期键

    /// 结账日 20 号：期首键照认；「2026-10」= 10 月里开始的那一期（10.20 起）；日子对不上期首的键回 invalid 并说清怎么写。
    /// 结账日 1 号：日期键回 invalid。
    @Test func statementKeysMustNameARealPeriod() async throws {
        let w = try AIR2World(billingDay: 20)
        defer { w.tearDown() }
        w.receipt(30, on: MockupFixture.date(2026, 10, 25))
        try w.context.save()
        let byStart = try #require(await w.call(.showStatement, ["period": "2026-10-20"]).b1OK)
        #expect(byStart["period"]?["from"]?.stringValue == "2026-10-20")
        let byMonth = try #require(await w.call(.showStatement, ["period": "2026-10"]).b1OK)
        #expect(byMonth["period"]?["key"]?.stringValue == "2026-10-20")
        let off = await w.call(.showStatement, ["period": "2026-10-05"])
        #expect(off.error?.code == .invalid)
        let hint = off.error?.message ?? ""
        #expect(hint.contains("20"), "invalid 要说清结账日是几号：\(hint)")

        StreetSettings.billingDay = 1
        #expect(await w.call(.showStatement, ["period": "2026-10-20"]).error?.code == .invalid)
        #expect(KeeperCardDataBuilder.realPeriodKey("2026-10", billingDay: 1) == "2026-10")
        #expect(KeeperCardDataBuilder.realPeriodKey("2026-02", billingDay: 31) == "2026-02-28")
    }

    // MARK: R2-M5 打开那天（点卡上的钮那一路）

    /// 用户点「打开那天」（`follow(.ledgerDay)`）去搜索页时，筛选与卡上同一份判定：那一天 + 算进花掉的三档。
    @Test func followingOpenDayCarriesTheSpendKinds() throws {
        let w = try AIR2World()
        defer { w.tearDown() }
        let router = AppRouter(channel: .keeper)
        router.sheetSwapDelay = .zero
        w.presenter.router = router
        #expect(w.presenter.follow(.ledgerDay(dayKey: "2026-10-15"), now: MockupFixture.now))
        guard case .search(let state?)? = router.path(for: .ledger).last else {
            Issue.record("本期以外的日子应当推出搜索页")
            return
        }
        #expect(state.dateFrom == "2026-10-15" && state.dateTo == "2026-10-15")
        #expect(state.kinds == AssistantToolGetSpending.spendKinds)
    }
}
