//
//  AIW2ReadFixTests.swift
//  financeTests · v7 AI 接口批第四轮 · 单元 W2：漏查与行数上限（审查清单 B9）、对不上的合计与筛选（B10 六小条）
//
//  每条先复现清单说的毛病（改之前红），再钉住改后的样子。世界用 B2 / B3 / B4 的夹具（稿图数据集，「现在」= 2026-11-24 09:41），
//  需要的行在用例里现加（随机 UUID：短 id 是平常的 8 位，量行数才像真机）。
//  跑法：`bash scripts/v7/test.sh financeTests/AIW2ReadFixTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIW2ReadFixTests {

    /// 把全局时钟钉在 `now` 跑一段会抛错的写入（`HistoryEngine.record` 等读 `StreetClock.now()`），跑完放回。
    static func pinned<T>(_ now: Date, _ body: () throws -> T) rethrows -> T {
        let saved = StreetClock.now
        StreetClock.now = { now }
        defer { StreetClock.now = saved }
        return try body()
    }

    // MARK: - B9 · get_history 先按人筛再截

    /// 掌柜改完之后手记了 25 笔：原来先取最新 20 条再按「谁改的」筛，掌柜那几条全被挤出窗口 ⇒「掌柜没改过」。
    /// 改后：按人筛在留着的 200 条里筛（回执表本身就留 200 条），再截行。
    @Test func keeperChangesAreFoundBeyondTheLatestTwenty() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        let kept = HistoryEngine.visible(limit: AssistantToolGetHistory.keptWindow, context: w.context)
        let keeperCount = kept.filter { $0.actor == ChangeActor.keeper.rawValue }.count
        #expect(keeperCount > 0)
        for i in 0..<25 {
            let at = w.now.addingTimeInterval(Double(60 * (i + 1)))
            try Self.pinned(at) {
                let t = Transaction(amount: Double(i + 1), currencyCode: "GBP", merchant: "Pret", date: at, category: "Coffee",
                                    createdAt: at, source: ReceiptSource.manual)
                w.context.insert(t)
                _ = try HistoryEngine.record(kind: .addReceipt, actor: .me, title: ("记了 Pret", "Logged Pret"),
                                             undo: UndoPlan(.deleteTransaction(id: t.id)), entityIDs: [t.id], context: w.context)
            }
        }
        let later = w.now.addingTimeInterval(3_600)
        let value = try #require(await w.call(.getHistory, ["actor": "keeper"], now: later).b4Value)
        #expect(value["count"]?.intValue == keeperCount, "\(value.rendered())")
        let rows = value["rows"]?.arrayValue ?? []
        #expect(rows.isEmpty == false)
        #expect(rows.allSatisfy { $0["actor"]?.stringValue == "keeper" })
        // 不按人筛的那一份照旧是回执页那 20 条（最新的 3 条都是刚记的手记）
        let plain = try #require(await w.call(.getHistory, [:], now: later).b4Value)
        #expect(plain["count"]?.intValue == AssistantToolGetHistory.pageWindow)
        #expect(plain["rows"]?.arrayValue?.allSatisfy { $0["actor"]?.stringValue == "me" } == true)
    }

    // MARK: - B9 · 行数上限与说明一致

    /// 六个带 `limit` 的读取：说明里写的「0 to N」就是代码钳住的上限 N；平常长短的行（8 位短 id、常见长度的名字）N 行放得进字符上限。
    /// 原来 get_history 的 limit 能给到 20、上限 450 字符只放得下 3 行左右，说明里也没写；另外五个同样（清单 B9 第二段）。
    @Test func rowCapsMatchTheDescriptionsAndFit() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        try Self.seedTypicalRows(w)
        let cases: [(AssistantToolName, Int, AssistantJSON, String)] = [
            (.getHistory, AssistantToolGetHistory.maxRows, ["actor": "me"], "rows"),
            (.getBank, AssistantToolGetBank.maxRows, ["section": "ious"], "rows"),
            (.getBills, AssistantToolGetBills.maxRows, ["status": "running"], "rows"),
            (.getRules, AssistantToolGetRules.maxRows, ["query": "Shop"], "rows"),
            (.getTaxBox, AssistantToolGetTaxBox.maxRows, [:], "rows"),
            (.getWarranties, AssistantToolGetWarranties.maxRows, [:], "rows"),
        ]
        for (tool, maxRows, base, key) in cases {
            let described = AIW2Catalog.paramText(tool.rawValue, "limit")
            let range = described.range(of: #"0 to (\d+)"#, options: .regularExpression)
            #expect(range != nil, "\(tool.rawValue).limit 的说明没写上限：\(described)")
            if let range {
                let n = Int(described[range].split(separator: " ").last ?? "") ?? -1
                #expect(n == maxRows, "\(tool.rawValue)：说明写 \(n)，代码钳在 \(maxRows)")
            }
            // 给得比上限多：照上限钳（不报错），并且算「要得多」—— get_bank / get_tax_box 放不下时先裁按人 / 按店，把位置让给行
            var input = base.objectValue ?? [:]
            input["limit"] = 99
            let path: String? = tool == .getBank ? "ious" : nil
            let value = try #require(await w.call(tool, .object(input), now: w.now.addingTimeInterval(3_600)).b4Value, "\(tool.rawValue)")
            let block = path.flatMap { value[$0] } ?? value
            let got = block[key]?.arrayValue?.count ?? 0
            #expect(got == maxRows, "\(tool.rawValue)：limit 99（钳到 \(maxRows)）只回了 \(got) 行（\(value.renderedCount) 字符）：\(value.rendered())")
            #expect(value.renderedCount <= tool.maxResultChars)
        }
    }

    /// 每个工具 N + 2 份平常长短的东西（随机 UUID ⇒ 8 位短 id）：手记的回执、借出的欠条、固定账单、规则、贴税的小票、保修。
    static func seedTypicalRows(_ w: B4World) throws {
        let n = 12
        let base = w.now
        let names = ["阿明", "小周", "Sam", "Lucy", "阿杰", "小芳", "Tom", "老陈", "Mia", "小林", "Ben", "阿伟"]
        for i in 0..<n {
            let at = base.addingTimeInterval(Double(60 * (i + 1)))
            try Self.pinned(at) {
                // 回执：「记了 Corner Café £12.40」这种长度的标题
                let t = Transaction(amount: 12.4, currencyCode: "GBP", merchant: "Corner Café", date: at, category: "Coffee",
                                    createdAt: at, taxTag: Transaction.taxRelevantTag, source: ReceiptSource.manual)
                w.context.insert(t)
                _ = try HistoryEngine.record(kind: .addReceipt, actor: .me, title: ("记了 Corner Café £12.40", "Logged Corner Café £12.40"),
                                             undo: UndoPlan(.deleteTransaction(id: t.id)), entityIDs: [t.id], context: w.context)
                // 欠条：借给某人 £20
                _ = try IOUEngine.addIOU(.owedToMe, who: names[i], amount: 20, date: at, context: w.context, now: at)
                // 固定账单：每月 £9.99
                _ = try BillsEngine.add(name: "Gym \(i + 1)", amount: 9.99, day: (i % 28) + 1, shop: "Fun", context: w.context, now: at)
                // 规则：Shop N → 日用
                w.context.insert(CategoryRule(merchantKeyword: "Shop \(i + 1)", category: "Grocery", isUserDefined: true, createdAt: at))
                // 保修：两年
                w.context.insert(WarrantyItem(name: "Kettle \(i + 1)", boughtOn: at,
                                              until: StreetClock.calendar.date(byAdding: .year, value: 2, to: at) ?? at,
                                              price: 39.99))
            }
        }
        try w.context.save()
    }

    // MARK: - B10-1 · get_bills(status: income) 旁边的合计

    /// 原来 `status: income` 旁边带的仍是「每月固定支出合计」和「下一张账单」（都是支出那一侧的数）。改后固定进账不带这两格。
    @Test func fixedIncomeListDoesNotCarryTheSpendingTotals() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        let income = try #require(await w.call(.getBills, ["status": "income"]).b4Value)
        #expect((income["rows"]?.arrayValue?.count ?? 0) >= 1)
        #expect(income["monthly_fixed"] == nil, "\(income.rendered())")
        #expect(income["next"] == nil, "\(income.rendered())")
        // 点名看一条固定进账：同样不带支出合计
        let salary = try #require(await w.call(.getBills, ["bill": .string(MockupFixture.IDs.incomeSalaryTemplate.uuidString)]).b4Value)
        #expect(salary["monthly_fixed"] == nil, "\(salary.rendered())")
        // 支出那几档照旧带
        let running = try #require(await w.call(.getBills, [:]).b4Value)
        #expect(running["monthly_fixed"] != nil)
        #expect(running["next"] != nil)
    }

    // MARK: - B10-2 · get_warranties(status: archived) 旁边的 value

    /// 原来 `value` 是在保物品的合计，却跟在「过保的」列表旁边（`due_soon` 也是）。改名 `active_value`，每一档都写明它算的是在保的全部。
    @Test func warrantyValueIsNamedForTheItemsStillInWarranty() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        let archived = try #require(await w.call(.getWarranties, ["status": "archived"]).b4Value)
        #expect(archived["value"] == nil, "\(archived.rendered())")
        let totals = w.at { StickerEngine.warrantyTotals(context: w.context) }
        let gbp = archived["active_value"]?.b4Entry("GBP")?["total"]?.b4Number ?? .nan
        #expect(abs(gbp - (totals.first { $0.currency == "GBP" }?.total ?? .nan)) < 0.005, "\(archived.rendered())")
        let text = AIW2Catalog.text("get_warranties")
        #expect(text.contains("active_value"))
    }

    // MARK: - B10-3 · 换过主币种后 get_budget 的电力

    /// 本期电力是按 GBP 设的；中途主币种换成 JPY：原来返回 `cur: "JPY"` 而电力那一格没有自己的币种 ⇒ 读成 ¥1,200。
    /// 改后：电力的币种和外层不一样时，电力那一格带自己的 `cur`。
    @Test func powerKeepsItsOwnCurrencyAfterTheHomeCurrencyChanges() async throws {
        let w = try B3World(power: true)
        defer { w.tearDown() }
        StreetSettings.homeCurrency = "JPY"
        let value = try #require(await w.call(.getBudget, ["scope": "power"]).b3Value)
        #expect(value["cur"]?.stringValue == "JPY")
        let power = try #require(value["power"])
        #expect(power["amount"]?.doubleValue == 1200)
        #expect(power["cur"]?.stringValue == "GBP", "\(value.rendered())")
        // 没换过主币种时不多写这一格（照旧）
        StreetSettings.homeCurrency = "GBP"
        let same = try #require(await w.call(.getBudget, ["scope": "power"]).b3Value)
        #expect(same["power"]?["cur"] == nil)
    }

    // MARK: - B10-4 · get_bank 带 as_of

    /// 原来带 `as_of` 时，欠条是那一天的账，而金库、本期进账、下次发薪、本期报销到账仍是今天 / 本期的数，混在同一份返回里。
    /// 改后：`as_of` 只出那一天的欠条与报销，别的不出。
    @Test func asOfOnlyReturnsThatDaysIOUsAndClaims() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        // 本期里报销到账一笔（Uber £38，11.21），这样「本期到账」那一格才有数
        _ = try Self.pinned(MockupFixture.date(2026, 11, 21, 10, 0)) {
            try IOUEngine.claimPaid(MockupFixture.IDs.claimUber, received: 38, context: w.context, now: MockupFixture.date(2026, 11, 21, 10, 0))
        }
        let sum = try #require(await w.call(.getBank, ["as_of": "2026-11-20"]).b4Value?["summary"])
        #expect(sum["owed_to_me"] != nil)
        #expect(sum["vault"] == nil, "\(sum.rendered())")
        #expect(sum["income_period"] == nil, "\(sum.rendered())")
        #expect(sum["next_payday"] == nil, "\(sum.rendered())")
        let claims = try #require(await w.call(.getBank, ["section": "claims", "as_of": "2026-11-20"]).b4Value?["claims"])
        #expect((claims["rows"]?.arrayValue?.count ?? 0) >= 1)                       // 11.20 那天 Uber 还没到账
        #expect(claims["received"] == nil, "\(claims.rendered())")
        // 不带 as_of 照旧都有
        let now = try #require(await w.call(.getBank, ["section": "claims"]).b4Value?["claims"])
        #expect(now["received"] != nil)
    }

    // MARK: - B10-5 · get_spending(metric: last) 默认只看本期

    /// 代码照规格：不给时段 = 本期（每种 metric 都是）。上次去是上个月，`metric: last` 就查不到 —— 这是规格定的默认，不改行为；
    /// 说明里写清默认本期、问「上次」要给 `period: all`。
    @Test func lastLooksOnlyAtThisPeriodUnlessToldOtherwise() async throws {
        let w = try B3World()
        defer { w.tearDown() }
        // 日元街的星巴克只在 10 月有：不给时段查不到，给 all 才查到
        let plain = try #require(await w.call(.getSpending, ["merchant": "星巴克", "currency": "JPY", "metric": "last"]).b3Value)
        #expect(plain["last"] == nil)
        let all = try #require(await w.call(.getSpending, ["merchant": "星巴克", "currency": "JPY", "metric": "last", "period": "all"]).b3Value)
        #expect(all["last"]?["cur"]?.stringValue == "JPY")
        let text = AIW2Catalog.paramText("get_spending", "metric")
        #expect(text.contains("period all"), "\(text)")
        #expect(AIW2Catalog.paramText("get_spending", "period").contains("this_period"))
    }

    // MARK: - B10-6 · amount_desc 跨币种

    /// 原来按金额绝对值直接比，¥11,000 排在 £3,200 前面（数字大就在前）。改后：主币种的行在前，其余按币种码，各币种里大的在前 —— 不同币种不比大小。
    @Test func amountSortNeverComparesAcrossCurrencies() async throws {
        let w = try B2World()
        let rows = AssistantReceiptQuery.run(try w.filter(["sort": "amount_desc"]), ctx: w.ctx()).rows
        #expect(rows.first?.currencyCode == "GBP")
        let codes = rows.map { $0.currencyCode.uppercased() }
        // 币种成段：GBP 一段在前，之后不再出现 GBP
        if let firstOther = codes.firstIndex(where: { $0 != "GBP" }) {
            #expect(codes[firstOther...].contains("GBP") == false)
        }
        for code in Set(codes) {
            let amounts = rows.filter { $0.currencyCode.uppercased() == code }.map { abs($0.amount) }
            #expect(zip(amounts, amounts.dropFirst()).allSatisfy { $0 >= $1 }, "\(code) 段里不是大的在前")
        }
        let value = try #require(await w.call(.findReceipts, ["sort": "amount_desc"]).b2Value)
        #expect(value["rows"]?.arrayValue?.first?["cur"]?.stringValue == "GBP")
    }
}
