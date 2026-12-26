//
//  AIB4StreetTests.swift
//  financeTests · v7 AI 接口批 · 单元 B4：get_bills · get_shops · get_rules
//
//  数和名单拿固定账单页（27）、店的管理（29）、规则页（57）的页面模型 / 引擎对拍。
//  跑法：`bash scripts/v7/test.sh financeTests/AIB4StreetTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIB4StreetTests {

    // MARK: get_bills

    /// 规格的例子 `{}`：在跑的固定账单、每月合计、下一张 —— 都是固定账单页（27）黑块与第一张小票上的那一份。
    @Test(arguments: ["zh-Hans", "en"])
    func billsEqualTheBillsPage(lang: String) async throws {
        let w = try B4World(lang: lang)
        defer { w.tearDown() }
        let before = w.fingerprint()
        let gbp = "GBP"
        let value = try #require(await w.call(.getBills, ["limit": 10]).b4Value)
        let page = w.at { BillsPageModel.load(context: w.context, lang: lang, now: w.now) }
        let running = w.at { BillsEngine.groups(context: w.context).running }

        // 黑块「每月 £x」
        let monthly = try #require(value["monthly_fixed"]?.b4Entry(gbp))
        #expect(BillFormat.whole(monthly["total"]?.b4Number ?? .nan, gbp) == page.big)
        #expect(value["count"]?.intValue == running.count)
        // 下一张
        let nextBill = try #require(w.at { BillsEngine.nextBill(context: w.context) })
        let next = try #require(value["next"])
        #expect(next["name"]?.stringValue == nextBill.merchant)
        #expect(next["date"]?.stringValue == StreetClock.dayKey(nextBill.nextDueDate))
        #expect(abs((next["amount"]?.b4Number ?? .nan) - abs(nextBill.amount)) < 0.005)
        // 名单 = 页面上主币种那张小票的行（同一个顺序）
        let group = try #require(page.groups.first { $0.currency == gbp })
        let rows = try #require(value["rows"]?.arrayValue)
        let homeRows = rows.filter { $0["cur"]?.stringValue == gbp }
        #expect(homeRows.count == group.rows.count)
        for (row, pageRow) in zip(homeRows, group.rows) {
            let id = try #require(UUID(uuidString: pageRow.id))
            #expect(AssistantShortID.matches(row["id"]?.stringValue ?? "", id))
            #expect(row["name"]?.stringValue == pageRow.n)
            #expect(row["mode"]?.stringValue == (pageRow.tag == BillCopy.askTag(lang) ? "ask" : "auto"))
        }
        // 每一行的字段 = 账单本身
        for row in rows {
            let bill = try #require(running.first { AssistantShortID.matches(row["id"]?.stringValue ?? "", $0.id) })
            #expect(abs((row["amount"]?.b4Number ?? .nan) - abs(bill.amount)) < 0.005)
            #expect(row["day"]?.intValue == BillsModel.anchorDay(bill))
            #expect(row["next"]?.stringValue == StreetClock.dayKey(bill.nextDueDate))
            #expect(row["in_power"]?.boolValue == (bill.countsInPower ? true : nil))
        }
        #expect(w.fingerprint() == before)
    }

    /// 不算年化：返回里没有任何「一年」「年」的数；只有按月的合计。
    @Test
    func billsNeverAnnualize() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        for status in ["running", "stopped", "income", "due", "all"] {
            let text = try #require(await w.call(.getBills, ["status": .string(status), "limit": 10]).b4Value).rendered()
            for banned in ["annual", "yearly", "per_year", "year", "x12", "null"] {
                #expect(!text.contains(banned), "\(status) 出了 \(banned)")
            }
        }
        let monthly = try #require(await w.call(.getBills, [:]).b4Value)["monthly_fixed"]
        #expect(monthly != nil)
    }

    @Test
    func billStatuses() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        let g = w.at { BillsEngine.groups(context: w.context) }
        let stopped = try #require(await w.call(.getBills, ["status": "stopped", "limit": 10]).b4Value)
        #expect(stopped["count"]?.intValue == g.stopped.count)
        #expect(stopped["rows"]?.arrayValue?.allSatisfy { $0["off"]?.boolValue == true && $0["next"] == nil } == true)
        let income = try #require(await w.call(.getBills, ["status": "income", "limit": 10]).b4Value)
        #expect(income["count"]?.intValue == g.income.count)
        for row in income["rows"]?.arrayValue ?? [] {
            let bill = try #require(g.income.first { AssistantShortID.matches(row["id"]?.stringValue ?? "", $0.id) })
            #expect(row["name"]?.stringValue == BillsModel.incomeSource(bill).displayName(lang: w.lang))
            #expect(row["from"]?.stringValue == bill.merchant)
        }
        let all = try #require(await w.call(.getBills, ["status": "all", "limit": 10]).b4Value)
        #expect(all["count"]?.intValue == g.running.count + g.stopped.count + g.income.count)
        // 默认 5 行、limit 超了按 10
        let dflt = try #require(await w.call(.getBills, ["status": "all"]).b4Value)
        #expect((dflt["rows"]?.arrayValue?.count ?? 0) <= 5)
    }

    /// 「先问我」到日子了的账单 = 49 屏的纸条（`BillsEngine.dueNotes`）：上回金额与平均数也是纸条那一份。
    @Test
    func dueBillsAreTheStreetNotes() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        let quiet = try #require(await w.call(.getBills, [:]).b4Value)
        #expect(quiet["due"] == nil)
        try MockupFixture.makeBillDue(context: w.context)
        let notes = w.at { BillsEngine.dueNotes(context: w.context, now: w.now) }
        #expect(!notes.isEmpty)
        let value = try #require(await w.call(.getBills, ["status": "due"]).b4Value)
        #expect(value["count"]?.intValue == notes.count)
        let due = try #require(value["due"]?.arrayValue)
        #expect(due.count == min(3, notes.count))
        for (row, note) in zip(due, notes) {
            #expect(AssistantShortID.matches(row["id"]?.stringValue ?? "", note.bill.id))
            #expect(abs((row["last"]?.b4Number ?? .nan) - note.lastAmount) < 0.005)
            #expect(abs((row["avg"]?.b4Number ?? .nan) - note.average) < 0.005)
        }
        // 在跑的那一页也带着 due
        let running = try #require(await w.call(.getBills, [:]).b4Value)
        #expect(running["due"]?.arrayValue?.count == due.count)
    }

    /// 点名一条：名字或 id，带它打过的最近 3 张小票（`BillsEngine.postedReceipts`）与总张数（28 屏「打过 N 张」）。
    @Test
    func oneBillWithItsPostedReceipts() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        let running = w.at { BillsEngine.groups(context: w.context).running }
        let bill = try #require(running.first)
        let posted = w.at { BillsEngine.postedReceipts(for: bill, context: w.context) }
        let page = w.at { BillsModel.posted(bill, context: w.context) }
        #expect(page.count == posted.count)
        let byName = try #require(await w.call(.getBills, ["bill": .string(bill.merchant.uppercased())]).b4Value)
        #expect(byName["rows"]?.arrayValue?.count == 1)
        #expect(byName["posted_count"]?.intValue == posted.count)
        let got = try #require(byName["posted"]?.arrayValue)
        #expect(got.count == min(3, posted.count))
        for (row, tx) in zip(got, posted) {
            #expect(AssistantShortID.matches(row["id"]?.stringValue ?? "", tx.id))
            #expect(abs((row["amount"]?.b4Number ?? .nan) - abs(tx.amount)) < 0.005)   // 第四轮 W2（A6）：行的金额给正数
        }
        // id：用接口自己给出的那个（夹具里固定 UUID 前缀相同，8 位会撞，接口给的是整本里唯一的写法）
        let listed = try #require(await w.call(.getBills, ["limit": 10]).b4Value)
        let id = try #require(listed["rows"]?.arrayValue?.first { AssistantShortID.matches($0["id"]?.stringValue ?? "", bill.id) }?["id"]?.stringValue)
        let byID = try #require(await w.call(.getBills, ["bill": .string(id)]).b4Value)
        #expect(byID["rows"]?.arrayValue?.first?["name"]?.stringValue == bill.merchant)
        // 认不出 / 说不清
        let missing = await w.call(.getBills, ["bill": "no such bill"])
        #expect(missing.b4Code == "not_found")
        // 两条账单同名 → ambiguous + ≤ 3 个候选
        let twin = RecurringTemplate(merchant: bill.merchant, amount: 9, currency: "GBP", categoryName: bill.categoryName,
                                     period: RecurringTemplate.periodMonthly, nextDueDate: w.now.addingTimeInterval(86_400 * 5))
        w.context.insert(twin)
        try w.context.save()
        let vague = await w.call(.getBills, ["bill": .string(bill.merchant)])
        #expect(vague.b4Code == "ambiguous")
        #expect((vague.error?.candidates.count ?? 0) <= 3 && !(vague.error?.candidates.isEmpty ?? true))
    }

    @Test
    func billsInvalidInputs() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        for input: AssistantJSON in [["status": "weekly"], ["status": 1], ["limit": -2], ["limit": "5"], ["limit": 2.5], ["bill": 3]] {
            #expect(await w.call(.getBills, input).b4Code == "invalid", "\(input.rendered())")
        }
        #expect(await w.call(.getBills, "running").b4Code == "invalid")
        // FX-D：定义外的参数 → invalid（26 个只读接口统一过 `AssistantReadGate`；原来断言忽略）
        #expect(await w.call(.getBills, ["extra": true]).b4Code == "invalid")
    }

    @Test(arguments: ["zh-Hans", "en"])
    func billsCharacterLimit(lang: String) async throws {
        let w = try B4World(lang: lang)
        defer { w.tearDown() }
        try MockupFixture.makeBillDue(context: w.context)
        for status in ["running", "stopped", "income", "due", "all"] {
            for limit in [0, 5, 10] {
                let r = try #require(await w.call(.getBills, ["status": .string(status), "limit": .number(Double(limit))]).b4Value)
                #expect(r.renderedCount <= AssistantToolName.getBills.maxResultChars, "\(status) \(limit): \(r.renderedCount)")
            }
        }
        let first = try #require(w.at { BillsEngine.groups(context: w.context).running }.first)
        let one = try #require(await w.call(.getBills, ["bill": .string(first.merchant)]).b4Value)
        #expect(one.renderedCount <= AssistantToolName.getBills.maxResultChars)
        #expect(w.services.eval.overBudget.isEmpty)
    }

    // MARK: get_shops

    @Test(arguments: ["zh-Hans", "en"])
    func shopsEqualTheShopsPage(lang: String) async throws {
        let w = try B4World(lang: lang)
        defer { w.tearDown() }
        let before = w.fingerprint()
        let page = w.at { ShopsPageModel.load(context: w.context, lang: lang) }
        let plain = try #require(await w.call(.getShops, [:]).b4Value)
        let open = try #require(plain["open"]?.arrayValue)
        #expect(plain["home_cur"]?.stringValue == "GBP")
        #expect(open.map { $0["name"]?.stringValue } == page.open.map(\.name))
        #expect(open.allSatisfy { $0["total"] == nil && $0["limit"] == nil })
        for (row, pageRow) in zip(open, page.open) {
            #expect(AssistantShortID.matches(row["id"]?.stringValue ?? "", pageRow.id))
        }
        #expect(plain["closed"] == nil)

        let full = try #require(await w.call(.getShops, ["with": ["totals", "limits"]]).b4Value)
        let rows = try #require(full["open"]?.arrayValue)
        for (row, pageRow) in zip(rows, page.open) {
            #expect(abs((row["total"]?.b4Number ?? .nan) - pageRow.total) < 0.005)
            #expect(row["visits"]?.intValue == pageRow.visits)
            #expect(row["limit"]?.b4Number == pageRow.limit)
        }
        #expect(rows.contains { $0["limit"] != nil })
        let totalsOnly = try #require(await w.call(.getShops, ["with": ["totals"]]).b4Value)
        #expect(totalsOnly["open"]?.arrayValue?.allSatisfy { $0["limit"] == nil && $0["total"] != nil } == true)
        let limitsOnly = try #require(await w.call(.getShops, ["with": ["limits"]]).b4Value)
        #expect(limitsOnly["open"]?.arrayValue?.allSatisfy { $0["total"] == nil } == true)
        #expect(w.fingerprint() == before)
    }

    @Test
    func closedShopsAreTheClosedList() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        let page = w.at { ShopsPageModel.load(context: w.context, lang: w.lang) }
        let value = try #require(await w.call(.getShops, ["include_closed": true]).b4Value)
        let closed = value["closed"]?.arrayValue ?? []
        #expect(closed.map { $0["name"]?.stringValue } == page.closed.map(\.name))
        let shops = w.at { ShopsEngine.closedShops(context: w.context) }
        for (row, shop) in zip(closed, shops) {
            #expect(row["closed_on"]?.stringValue == shop.closedAt.map { StreetClock.dayKey($0) })
        }
        // 钱庄不是店，进账来源不是店
        let names = (value["open"]?.arrayValue ?? []).compactMap { $0["name"]?.stringValue } + closed.compactMap { $0["name"]?.stringValue }
        #expect(!names.contains("钱庄") && !names.contains("Bank"))
        #expect(!names.contains("salary") && !names.contains("工资"))
    }

    @Test
    func shopsInvalidInputsAndCap() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        for input: AssistantJSON in [["include_closed": "yes"], ["with": "totals"], ["with": ["totals", "history"]], ["with": [1]]] {
            #expect(await w.call(.getShops, input).b4Code == "invalid", "\(input.rendered())")
        }
        // 开了 40 家店：最多给 30 家，字符上限照守，多的数在 more_open
        for i in 0..<40 {
            let shop = TransactionCategory(name: "Shop number \(i)", iconName: "unfiled", sortOrder: 100 + i, isUserCreated: true)
            w.context.insert(shop)
        }
        try w.context.save()
        let value = try #require(await w.call(.getShops, ["with": ["totals", "limits"], "include_closed": true]).b4Value)
        #expect((value["open"]?.arrayValue?.count ?? 99) <= 30)
        #expect(value.renderedCount <= AssistantToolName.getShops.maxResultChars)
        #expect((value["more_open"]?.intValue ?? 0) > 0)
    }

    // MARK: get_rules

    @Test(arguments: ["zh-Hans", "en"])
    func rulesEqualTheRulesPage(lang: String) async throws {
        let w = try B4World(lang: lang)
        defer { w.tearDown() }
        let before = w.fingerprint()
        let groups = w.at { RulesEngine.groups(context: w.context) }
        let all = groups.flatMap(\.rules)
        let header = RulesModel.header(total: all.count, shops: groups.count, learned: all.filter { !$0.isUserDefined }.count,
                                       mine: all.filter(\.isUserDefined).count, lang: lang)
        let value = try #require(await w.call(.getRules, ["limit": 10]).b4Value)
        #expect(value["count"]?.intValue == all.count)
        #expect(header.big == "\(all.count)")
        #expect(value["by_n"]?["me"]?.intValue == all.filter(\.isUserDefined).count)
        #expect(value["by_n"]?["keeper"]?.intValue == all.filter { !$0.isUserDefined }.count)
        let rows = try #require(value["rows"]?.arrayValue)
        #expect(rows.count == min(10, all.count) || value["more"]?.boolValue == true)
        for (row, rule) in zip(rows, all) {
            #expect(row["merchant"]?.stringValue == rule.merchantKeyword)
            #expect(row["by"]?.stringValue == (rule.isUserDefined ? "me" : "keeper"))
            let shop = try #require(w.at { ShopNaming.resolve(rule.category, context: w.context) })
            #expect(row["shop"]?.stringValue == ShopNaming.displayName(shop, lang: lang))
            #expect(AssistantShortID.matches(row["id"]?.stringValue ?? "", rule.id))
        }
        #expect(w.fingerprint() == before)
    }

    /// 「用过 N 次」不能出现：哪怕库里有这个数，返回里也没有。
    @Test
    func rulesNeverReturnHitCount() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        let rules = (try? w.context.fetch(FetchDescriptor<CategoryRule>())) ?? []
        for r in rules { r.hitCount = 41 }
        try w.context.save()
        let before = w.fingerprint()
        let value = try #require(await w.call(.getRules, ["limit": 10]).b4Value)
        // FX-E 改（原来时红时绿）：原来在整串返回里找子串「41」，而每行带一个随机 UUID 的短 id（十六进制），id 里碰巧出现「41」就红。
        // 本意是「返回里没有命中次数这一格、也没有这个数」：每行只许这四格；把随机的 id 抹掉之后，整串里再找那个数和相关字眼。
        let rows = try #require(value["rows"]?.arrayValue)
        try #require(rows.isEmpty == false, "前提：夹具里有规则")
        let allowed: Set<String> = ["id", "merchant", "shop", "by"]
        for row in rows {
            let keys = Set(row.objectValue?.keys.map { $0 } ?? [])
            #expect(keys.isSubset(of: allowed), "规则行多了格子：\(keys.subtracting(allowed).sorted())")
        }
        var scrubbed = value.objectValue ?? [:]
        scrubbed["rows"] = .array(rows.map { row in
            var fields = row.objectValue ?? [:]
            fields["id"] = nil
            return .object(fields)
        })
        let text = AssistantJSON.object(scrubbed).rendered()
        for banned in ["41", "hit", "used", "uses", "times", "次", "null"] {
            #expect(!text.contains(banned), "出了 \(banned)")
        }
        #expect(w.fingerprint() == before)
    }

    @Test
    func rulesFilters() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        let all = w.at { RulesEngine.groups(context: w.context) }.flatMap(\.rules)
        let first = try #require(all.first)
        let hit = w.at { RulesEngine.search(first.merchantKeyword.uppercased(), context: w.context) }
        let byQuery = try #require(await w.call(.getRules, ["query": .string(first.merchantKeyword.uppercased())]).b4Value)
        #expect(byQuery["count"]?.intValue == hit.count)
        // 按店：同一家店下的规则
        let shop = try #require(w.at { ShopNaming.resolve(first.category, context: w.context) })
        let inShop = all.filter { TransactionManager.categoryFoldKey($0.category) == TransactionManager.categoryFoldKey(shop.name) }
        let byShop = try #require(await w.call(.getRules, ["shop": .string(ShopNaming.displayName(shop, lang: "en"))]).b4Value)
        #expect(byShop["count"]?.intValue == inShop.count)
        // 两个一起 = 交集
        let both = try #require(await w.call(.getRules, ["query": .string(first.merchantKeyword), "shop": .string(shop.name)]).b4Value)
        #expect((both["count"]?.intValue ?? 0) >= 1)
        // 没有命中：count 0、不出 rows
        let none = try #require(await w.call(.getRules, ["query": "zzzz-no-such-merchant"]).b4Value)
        #expect(none["count"]?.intValue == 0 && none["rows"] == nil)
        // 店认不出
        let bad = await w.call(.getRules, ["shop": "No Such Shop"])
        #expect(bad.b4Code == "not_found")
        for input: AssistantJSON in [["limit": -1], ["limit": 2.5], ["query": 5], ["shop": 5]] {
            #expect(await w.call(.getRules, input).b4Code == "invalid", "\(input.rendered())")
        }
    }

    @Test(arguments: ["zh-Hans", "en"])
    func rulesCharacterLimit(lang: String) async throws {
        let w = try B4World(lang: lang)
        defer { w.tearDown() }
        for limit in [0, 3, 5, 10] {
            let r = try #require(await w.call(.getRules, ["limit": .number(Double(limit))]).b4Value)
            #expect(r.renderedCount <= AssistantToolName.getRules.maxResultChars, "limit \(limit): \(r.renderedCount)")
        }
        #expect(w.services.eval.overBudget.isEmpty)
    }
}
