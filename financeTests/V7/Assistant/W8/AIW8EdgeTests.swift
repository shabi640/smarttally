//
//  AIW8EdgeTests.swift
//  financeTests · v7 AI 接口批第四轮 · 单元 W8：现成的数的边界、组合规则、字符上限、说明（改完之后写的，守着不改坏）
//
//  期望值手算（每条测试里写着怎么算的）。边界：账期第一天 / 最后一天、跨年、只有一天的区间、闰年、多币种。
//  跑法：`bash scripts/v7/test.sh financeTests/AIW8EdgeTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIW8EdgeTests {

    // MARK: - 去年同期 · 边界

    /// 结账日 20 号、跨年：今天 2027-01-05 ⇒ 本期 2026-12-20 起、到今天 17 天；去年同期 = 2025-12-20 起同样 17 天（到 2026-01-05）。
    @Test func yearAgoAcrossTheYearWithBillingDay20() async throws {
        let w = try W8World(billingDay: 20, now: MockupFixture.date(2027, 1, 5, 10, 0))
        defer { w.tearDown() }
        w.spend(10.00, "Coffee", 2026, 12, 22)
        w.spend(5.00, "Coffee", 2027, 1, 3)
        w.spend(7.00, "Coffee", 2027, 1, 10)                 // 还没到的日子
        w.spend(4.00, "Coffee", 2025, 12, 21)
        w.spend(6.00, "Coffee", 2026, 1, 5, hour: 20)        // 去年同期的最后一天：算
        w.spend(100.00, "Coffee", 2026, 1, 6)                // 过了同样天数：不算
        w.spend(50.00, "Coffee", 2025, 12, 19)               // 去年那一期之前：不算
        try w.context.save()
        let value = try #require(await w.call("get_spending", ["compare": "year_ago"]).w8Value)
        #expect(value["range"]?["from"]?.stringValue == "2026-12-20")
        #expect(value["range"]?["to"]?.stringValue == "2027-01-05")
        #expect(value["range"]?["days"]?.intValue == 17)
        let gbp = try #require(value["totals"]?.w8Entry("GBP"))
        #expect(w8Same(gbp["total"]?.doubleValue, 15.00))
        #expect(w8Same(gbp["per_day"]?.doubleValue, 0.88), "15 / 17 = 0.882：\(value.rendered())")
        #expect(value["delta"]?["prev_range"]?["from"]?.stringValue == "2025-12-20")
        #expect(value["delta"]?["prev_range"]?["to"]?.stringValue == "2026-01-05")
        #expect(w8Same(value["delta"]?["prev_total"]?.doubleValue, 10.00), "4 + 6：\(value.rendered())")
        #expect(w8Same(value["delta"]?["diff"]?.doubleValue, 5.00))

        // 紧邻的上一期同样 17 天（2026-11-20 起）一张都没有：照旧不说差多少
        let previous = try #require(await w.call("get_spending", ["compare": "previous"]).w8Value)
        #expect(previous["delta"]?["vs"] == nil, "previous 的形状不变：\(previous.rendered())")
        #expect(previous["delta"]?["no_previous"]?.boolValue == true)
        #expect(previous["delta"]?["prev_range"]?["from"]?.stringValue == "2026-11-20")
        #expect(previous["delta"]?["prev_range"]?["to"]?.stringValue == "2026-12-06")
    }

    /// 账期第一天（结账日 20 号，今天 11.20 早上）：区间就一天，日均 = 合计；去年同期也只有 2025-11-20 那一天。
    @Test func firstDayOfAPeriod() async throws {
        let w = try W8World(billingDay: 20, now: MockupFixture.date(2026, 11, 20, 8, 0))
        defer { w.tearDown() }
        w.spend(9.00, "Coffee", 2026, 11, 20, hour: 7)
        w.spend(2.00, "Coffee", 2025, 11, 20, hour: 10)
        w.spend(99.00, "Coffee", 2025, 11, 21)
        try w.context.save()
        let value = try #require(await w.call("get_spending", ["compare": "year_ago"]).w8Value)
        #expect(value["range"]?["days"]?.intValue == 1)
        #expect(w8Same(value["totals"]?.w8Entry("GBP")?["per_day"]?.doubleValue, 9.00))
        #expect(value["delta"]?["prev_range"]?["from"]?.stringValue == "2025-11-20")
        #expect(value["delta"]?["prev_range"]?["to"]?.stringValue == "2025-11-20")
        #expect(w8Same(value["delta"]?["diff"]?.doubleValue, 7.00))
    }

    /// 账期最后一天（结账日 20 号，今天 12.19 晚上）：11.20–12.19 一共 30 天，日均 = 36 / 30。
    @Test func lastDayOfAPeriod() async throws {
        let w = try W8World(billingDay: 20, now: MockupFixture.date(2026, 12, 19, 21, 0))
        defer { w.tearDown() }
        w.spend(6.00, "Coffee", 2026, 11, 20)
        w.spend(30.00, "Coffee", 2026, 12, 19, hour: 20)
        try w.context.save()
        let value = try #require(await w.call("get_spending", [:]).w8Value)
        #expect(value["range"]?["from"]?.stringValue == "2026-11-20")
        #expect(value["range"]?["to"]?.stringValue == "2026-12-19")
        #expect(value["range"]?["days"]?.intValue == 30)
        #expect(w8Same(value["totals"]?.w8Entry("GBP")?["per_day"]?.doubleValue, 1.20))
    }

    /// 闰年：2024-02-28 – 03-01 是 3 天；去年同期从 2023-02-28 起同样 3 天（到 03-02）。2-29 往前一年落到 2-28。
    @Test func yearAgoOverALeapDay() async throws {
        let w = try W8World()
        defer { w.tearDown() }
        w.spend(1.00, "Coffee", 2024, 2, 28)
        w.spend(2.00, "Coffee", 2024, 2, 29)
        w.spend(4.00, "Coffee", 2024, 3, 1)
        w.spend(0.50, "Coffee", 2023, 2, 28)
        w.spend(8.00, "Coffee", 2023, 3, 2)
        w.spend(100.00, "Coffee", 2023, 3, 3)
        try w.context.save()
        let three = try #require(await w.call("get_spending", ["from": "2024-02-28", "to": "2024-03-01", "compare": "year_ago"]).w8Value)
        #expect(three["range"]?["days"]?.intValue == 3)
        #expect(w8Same(three["totals"]?.w8Entry("GBP")?["per_day"]?.doubleValue, 2.33), "7 / 3：\(three.rendered())")
        #expect(three["delta"]?["prev_range"]?["from"]?.stringValue == "2023-02-28")
        #expect(three["delta"]?["prev_range"]?["to"]?.stringValue == "2023-03-02")
        #expect(w8Same(three["delta"]?["prev_total"]?.doubleValue, 8.50))
        #expect(w8Same(three["delta"]?["diff"]?.doubleValue, -1.50))

        let two = try #require(await w.call("get_spending", ["from": "2024-02-29", "to": "2024-03-01", "compare": "year_ago"]).w8Value)
        #expect(two["delta"]?["prev_range"]?["from"]?.stringValue == "2023-02-28")
        #expect(two["delta"]?["prev_range"]?["to"]?.stringValue == "2023-03-01")
        #expect(w8Same(two["delta"]?["diff"]?.doubleValue, 5.50), "6 − 0.5：\(two.rendered())")
    }

    /// 同一份筛选：只看日元（差额就按日元算）、几家店一起、任意起止日期，去年同期都照同一份筛选算。
    @Test func yearAgoKeepsEveryOtherFilter() async throws {
        let w = try W8World()
        defer { w.tearDown() }
        try w.seedSpending()
        let yen = try #require(await w.call("get_spending", ["currency": "JPY", "compare": "year_ago"]).w8Value)
        #expect(yen["delta"]?["cur"]?.stringValue == "JPY")
        #expect(yen["delta"]?["diff"]?.doubleValue == 300, "¥1,200 − ¥900：\(yen.rendered())")
        let shops = try #require(await w.call("get_spending", ["shops": ["咖啡", "吃饭"], "compare": "year_ago"]).w8Value)
        #expect(w8Same(shops["delta"]?["prev_total"]?.doubleValue, 38.00), "去年咖啡 3 + 4、吃饭 6 + 25：\(shops.rendered())")
        #expect(w8Same(shops["delta"]?["diff"]?.doubleValue, 6.70))
        let week = try #require(await w.call("get_spending", ["from": "2026-11-03", "to": "2026-11-09", "compare": "year_ago"]).w8Value)
        #expect(week["range"]?["days"]?.intValue == 7)
        #expect(w8Same(week["totals"]?.w8Entry("GBP")?["total"]?.doubleValue, 57.30))
        #expect(w8Same(week["totals"]?.w8Entry("GBP")?["per_day"]?.doubleValue, 8.19), "57.30 / 7 = 8.186")
        #expect(week["delta"]?["prev_range"]?["from"]?.stringValue == "2025-11-03")
        #expect(week["delta"]?["prev_range"]?["to"]?.stringValue == "2025-11-09")
        #expect(w8Same(week["delta"]?["diff"]?.doubleValue, 51.30), "57.30 − 6.00")
    }

    // MARK: - 任意第二段 · 日均的边界

    /// 第二段伸到今天以后的部分不算（花销截到今天结束），日子也只报到今天。
    @Test func otherStretchStopsAtToday() async throws {
        let w = try W8World()
        defer { w.tearDown() }
        try w.seedSpending()
        let value = try #require(await w.call("get_spending", ["period": "last_period", "compare_period": "this_period"]).w8Value)
        #expect(value["delta"]?["prev_range"]?["from"]?.stringValue == "2026-11-01")
        #expect(value["delta"]?["prev_range"]?["to"]?.stringValue == "2026-11-24")
        #expect(w8Same(value["delta"]?["prev_total"]?.doubleValue, 95.30), "11.26 那张还没到：\(value.rendered())")
        #expect(w8Same(value["delta"]?["diff"]?.doubleValue, -50.30), "45 − 95.30")
    }

    /// 只有一天（今天）、过去的一段、还没开始的一段、全部时间、只给起点：分母都是「区间里已经过去的天数（含今天）」。
    @Test func perDayOnEveryKindOfRange() async throws {
        let w = try W8World()
        defer { w.tearDown() }
        try w.seedSpending()
        let today = try #require(await w.call("get_spending", ["period": "today"]).w8Value)
        #expect(today["range"]?["days"]?.intValue == 1)
        #expect(w8Same(today["totals"]?.w8Entry("GBP")?["per_day"]?.doubleValue, 3.20))
        let since = try #require(await w.call("get_spending", ["from": "2026-11-20"]).w8Value)
        #expect(since["range"]?["days"]?.intValue == 5, "11.20–11.24：\(since.rendered())")
        #expect(w8Same(since["totals"]?.w8Entry("GBP")?["per_day"]?.doubleValue, 3.70), "(12.50 + 2.80 + 3.20) / 5")
        let future = try #require(await w.call("get_spending", ["from": "2026-12-01", "to": "2026-12-05"]).w8Value)
        #expect(future["range"]?["days"] == nil, "还没开始：不给分母：\(future.rendered())")
        #expect(future["totals"]?.w8Entry("GBP")?["per_day"] == nil)
        let all = try #require(await w.call("get_spending", ["period": "all"]).w8Value)
        #expect(all["range"]?["days"] == nil, "全部时间没有起点：\(all.rendered())")
        #expect(all["totals"]?.arrayValue?.allSatisfy { $0["per_day"] == nil } == true)
    }

    // MARK: - 组合规则

    @Test func combinationRules() async throws {
        let w = try W8World()
        defer { w.tearDown() }
        try w.seedSpending()
        let invalid: [AssistantJSON] = [
            ["compare": "range"],                                                       // 第二段没给
            ["compare": "previous", "compare_from": "2026-10-01", "compare_to": "2026-10-05"],
            ["compare": "year_ago", "compare_period": "last_period"],
            ["compare_period": "last_period", "compare_from": "2026-10-01", "compare_to": "2026-10-05"],
            ["compare_from": "2026-10-01"],                                             // 只给一头
            ["compare_to": "2026-10-05"],
            ["compare_from": "2026-10-09", "compare_to": "2026-10-01"],                 // 起点晚于终点
            ["compare_from": "2026-02-30", "compare_to": "2026-03-01"],                 // 日子不存在
            ["compare_period": "all"],                                                  // 全部时间比不了（定义里也没有这一档）
            ["compare": "last_year"],
            ["shop": "咖啡", "shops": ["吃饭", "出行"]],
            ["shop": "咖啡", "exclude_shop": ["吃饭"]],
            ["shops": ["咖啡", "吃饭"], "exclude_shop": ["出行"]],
            ["shops": ["咖啡", "吃饭", "日用", "出行", "买买", "玩乐"]],                  // 超过 5 家
            ["exclude_shop": ["咖啡", "吃饭", "日用", "出行", "买买", "玩乐"]],
            ["shops": [1, 2]],
            ["shops": "咖啡,吃饭", "zz_extra": 1],                                       // 定义之外的键
            ["text": 3],
            ["text": .string(String(repeating: "长", count: 81))],
        ]
        for input in invalid {
            let code = await w.call("get_spending", input).w8Code
            if code != "invalid" { Issue.record("\(input.rendered()) 应回 invalid，实际 \(code ?? "ok")") }
        }
        #expect(await w.call("get_spending", ["period": "all", "compare": "year_ago"]).w8Code == "unsupported")
        #expect(await w.call("get_spending", ["to": "2026-11-10", "compare": "year_ago"]).w8Code == "unsupported")
        #expect(await w.call("get_spending", ["shops": ["咖啡", "火星咖啡馆"]]).w8Code == "not_found")
        #expect(await w.call("get_spending", ["exclude_shop": ["火星咖啡馆"]]).w8Code == "not_found")
        // 全部时间作为第一段、和一个有界的第二段比：能比（第二段照原样）
        let wide = try #require(await w.call("get_spending", ["period": "all", "compare_period": "last_period"]).w8Value)
        #expect(w8Same(wide["delta"]?["prev_total"]?.doubleValue, 45.00), "\(wide.rendered())")
    }

    /// 一串字当一家；同一家写两遍（中文 + 规范名）只算一家 ⇒ 和 `shop` 一样（没有逐家）；`exclude_shop` 给一串字也认。
    @Test func shopListsAreForgiving() async throws {
        let w = try W8World()
        defer { w.tearDown() }
        try w.seedSpending()
        let single = try #require(await w.call("get_spending", ["shop": "咖啡"]).w8Value)
        let twice = try #require(await w.call("get_spending", ["shops": ["咖啡", "Coffee"]]).w8Value)
        #expect(twice["totals"] == single["totals"])
        #expect(twice["by_shop"] == nil, "一家就不列逐家：\(twice.rendered())")
        let one = try #require(await w.call("get_spending", ["exclude_shop": "出行"]).w8Value)
        #expect(w8Same(one["totals"]?.w8Entry("GBP")?["total"]?.doubleValue, 74.70))
        // 逐家里一张都没有的店也列（0）
        let none = try #require(await w.call("get_spending", ["shops": ["咖啡", "玩乐"]]).w8Value)
        let fun = try #require(none["by_shop"]?.arrayValue?.last, "\(none.rendered())")
        #expect(fun["shop"]?.stringValue == "玩乐" && fun["total"]?.doubleValue == 0 && fun["count"]?.intValue == 0)
    }

    // MARK: - handle · 「看全部」

    /// 搜索页摆不出的筛选（几家店一起、除了某几家）不给「看全部」—— 带过去的张数会和卡上的对不上；卡上照样列前 20 张。
    /// 搜索页摆得出的（一家店）照旧给，搜索页那一份数出来就是卡上那个数。handle 交给 show_receipts 列出来的是同一批。
    @Test func seeAllOnlyWhenTheSearchPageCanShowTheFilter() async throws {
        let w = try W8World()
        defer { w.tearDown() }
        for i in 0..<25 { w.spend(2.00, "Coffee", 2026, 11, 1 + i % 24, merchant: "街角咖啡") }
        w.spend(10.00, "Food", 2026, 11, 5, merchant: "面馆")
        try w.context.save()

        let one = try #require(await w.call("get_spending", ["shop": "咖啡", "show": true]).w8Value)
        #expect(one["totals"]?.w8Entry("GBP")?["count"]?.intValue == 25)
        let oneCard = try #require(w.presenter.answers.last?.card)
        guard case .route(.search(let state?), _)? = oneCard.more?.target else {
            Issue.record("一家店、25 张：该有「看全部」")
            return
        }
        #expect(SearchEngine.run(SearchModel.query(state, home: "GBP"), context: w.context).count == 25)

        let two = try #require(await w.call("get_spending", ["shops": ["咖啡", "吃饭"], "show": true]).w8Value)
        #expect(two["totals"]?.w8Entry("GBP")?["count"]?.intValue == 26)
        let twoCard = try #require(w.presenter.answers.last?.card)
        #expect(twoCard.more == nil, "几家店一起搜索页摆不出：不给「看全部」")
        #expect(twoCard.receiptIDs.count == 20)
        #expect(twoCard.total == 26)
        #expect(twoCard.k == "COFFEE + FOOD · 11 月到今天", "\(twoCard.k)")

        let rest = try #require(await w.call("get_spending", ["exclude_shop": ["吃饭"], "show": true]).w8Value)
        #expect(rest["totals"]?.w8Entry("GBP")?["count"]?.intValue == 25)
        #expect(w.presenter.answers.last?.card.more == nil)

        // handle → show_receipts：同一批（几家店一起这一格在 handle 里）
        let handle = try #require(two["handle"]?.stringValue)
        let shown = try #require(await w.call("show_receipts", ["handle": .string(handle)]).w8Value)
        #expect(shown["count"]?.intValue == 26, "\(shown.rendered())")
        let saved = try #require(w.services.handles.get(handle, now: w.now))
        #expect(saved.searchPageExact == false)
        #expect(saved.json["shops"]?.arrayValue?.compactMap(\.stringValue) == ["Coffee", "Food"])
    }

    /// `tags_all` 翻页：cursor 沿用那一份筛选（都要有）。
    @Test func tagsAllKeepsItsMeaningAcrossPages() async throws {
        let w = try W8World()
        defer { w.tearDown() }
        for d in 1...5 {
            w.spend(Double(d), "Travel", 2026, 11, d, merchant: "出差 \(d)", taxTag: Transaction.taxRelevantTag,
                    entryKind: LedgerEntryKind.reimbursable.rawValue)
        }
        for d in 6...8 { w.spend(Double(d), "Coffee", 2026, 11, d, merchant: "文具 \(d)", taxTag: Transaction.taxRelevantTag) }
        try w.context.save()
        let first = try #require(await w.call("find_receipts", ["tags_all": ["tax", "claim"], "limit": 2]).w8Value)
        #expect(first["count"]?.intValue == 5)
        let cursor = try #require(first["cursor"]?.stringValue)
        let next = try #require(await w.call("find_receipts", ["cursor": .string(cursor), "limit": 2]).w8Value)
        #expect(next["count"]?.intValue == 5)
        let merchants = (next["rows"]?.arrayValue ?? []).compactMap { $0["merchant"]?.stringValue }
        #expect(merchants.count == 2 && merchants.allSatisfy { $0.hasPrefix("出差") }, "\(next.rendered())")
        #expect(await w.call("find_receipts", ["tags_all": ["tax", "lat"]]).w8Code == "invalid")
        #expect(await w.call("find_receipts", ["tags_all": "tax"]).w8Code == "invalid")
    }

    // MARK: - 字符上限

    @Test func staysWithinTheLimit() async throws {
        let w = try W8World()
        defer { w.tearDown() }
        try w.seedSpending()
        let before = (try? w.context.fetchCount(FetchDescriptor<Transaction>())) ?? -1
        let inputs: [AssistantJSON] = [
            ["shops": ["咖啡", "吃饭", "日用", "出行", "买买"], "group_by": "merchant", "top": 10, "compare": "year_ago", "metric": "last"],
            ["exclude_shop": ["咖啡", "吃饭", "日用", "出行", "买买"], "group_by": "day", "top": 10, "compare_period": "period_before_last"],
            ["shops": ["咖啡", "吃饭", "日用", "出行", "买买"], "text": "街角", "compare_from": "2026-10-01", "compare_to": "2026-10-31", "show": true],
        ]
        for input in inputs {
            let value = try #require(await w.call("get_spending", input).w8Value, "\(input.rendered())")
            let chars = value.renderedCount
            if chars > AssistantToolName.getSpending.maxResultChars { Issue.record("\(input.rendered()) 返回 \(chars) 字符") }
        }
        #expect(((try? w.context.fetchCount(FetchDescriptor<Transaction>())) ?? -2) == before)
    }

    /// 最重的那一种（5 家店 + 按商户分组 top 10 + 去年同期 + 最近一笔）：分组全裁掉之后就放得下，不用再瘦身。
    /// 原来（上限 700、`other` 是 `{n, total}`）裁完正好 700；W10 跟进三 ④ 之后 `other` 是 `{groups, count, total}`（这里长 16 个字符），
    /// 上限跟着放到 720（`AssistantToolName.maxResultChars`），量得 716。
    @Test func heaviestCombinationLandsOnTheLimit() async throws {
        let w = try W8World()
        defer { w.tearDown() }
        try w.seedSpending()
        let value = try #require(await w.call("get_spending", ["shops": ["咖啡", "吃饭", "日用", "出行", "买买"], "group_by": "merchant",
                                                               "top": 10, "compare": "year_ago", "metric": "last"]).w8Value)
        #expect(value.renderedCount == 716, "\(value.renderedCount)：\(value.rendered())")
        #expect(value["groups"] == nil, "\(value.rendered())")
        #expect(value["other"]?.rendered() == #"{"count":10,"groups":6,"total":95.3}"#, "\(value.rendered())")
        #expect(value["last"]?["shop"]?.stringValue == "咖啡", "还没到瘦身那一步：\(value.rendered())")
        #expect(value["by_shop"]?.arrayValue?.count == 5)
        #expect(value["by_shop"]?.arrayValue?.allSatisfy { $0["count"] != nil } == true)
    }

    /// 再重一点（最近一笔是一张商户名、备注都 40 字的小票）：分组裁完还放不下 ⇒ 瘦身第 1 步（`last` 只留几格）还放不下 ⇒ 第 2 步（逐家不带张数）放下，`other` 还在。
    @Test func leanTrimKeepsTheRestUnderTheLimit() async throws {
        let w = try W8World()
        defer { w.tearDown() }
        try w.seedSpending()
        w.spend(1.00, "Coffee", 2026, 11, 24, hour: 9, merchant: String(repeating: "长", count: 40), note: String(repeating: "注", count: 40))
        try w.context.save()
        let value = try #require(await w.call("get_spending", ["shops": ["咖啡", "吃饭", "日用", "出行", "买买"], "group_by": "merchant",
                                                               "top": 10, "compare": "year_ago", "metric": "last"]).w8Value)
        #expect(value.renderedCount <= AssistantToolName.getSpending.maxResultChars, "\(value.renderedCount)")
        let last = try #require(value["last"]?.objectValue)
        #expect(Set(last.keys) == ["id", "date", "merchant", "amount", "cur"], "\(value.rendered())")
        #expect(value["by_shop"]?.arrayValue?.count == 5)
        #expect(value["by_shop"]?.arrayValue?.allSatisfy { $0["count"] == nil } == true, "\(value.rendered())")
        #expect(value["other"]?["groups"]?.intValue == 7)
        #expect(w8Same(value["totals"]?.w8Entry("GBP")?["per_day"]?.doubleValue, 4.01), "96.30 / 24 = 4.0125")
    }

    // MARK: - get_bank

    /// 上一期的收回 / 还出（10 月收回老周 £20，没有还出）；带 `as_of` 时不出；别的币种这一期有才给。
    @Test func bankFlowsByPeriodAndCurrency() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        let oct5 = MockupFixture.date(2026, 10, 5), oct20 = MockupFixture.date(2026, 10, 20)
        let lent = try IOUEngine.addIOU(.owedToMe, who: "老周", amount: 50, date: oct5, context: w.context, now: oct5)
        _ = try IOUEngine.settle(try #require(lent.entityIDs.first), amount: 20, context: w.context, now: oct20)
        let nov2 = MockupFixture.date(2026, 11, 2), nov10 = MockupFixture.date(2026, 11, 10)
        let yen = try IOUEngine.addIOU(.owedToMe, who: "山田", amount: 5_000, currency: "JPY", date: nov2, context: w.context, now: nov2)
        _ = try IOUEngine.settle(try #require(yen.entityIDs.first), amount: 2_000, context: w.context, now: nov10)
        let registry = W8Registry.standardReads(presenter: w.presenter)

        let last = try #require(await registry.call(name: "get_bank", input: ["period": "last_period"], ctx: w.ctx()).w8Value)
        #expect(w8Same(last["summary"]?["got_back"]?.w8Entry("GBP")?["total"]?.doubleValue, 20), "\(last.rendered())")
        #expect(w8Same(last["summary"]?["paid_back"]?.w8Entry("GBP")?["total"]?.doubleValue, 0))

        let this = try #require(await registry.call(name: "get_bank", input: [:], ctx: w.ctx()).w8Value)
        #expect(this["summary"]?["got_back"]?.w8Entry("JPY")?["total"]?.doubleValue == 2_000, "\(this.rendered())")
        #expect(w8Same(this["summary"]?["got_back"]?.w8Entry("GBP")?["total"]?.doubleValue, 24))
        #expect(this.renderedCount <= AssistantToolName.getBank.maxResultChars)

        let asOf = try #require(await registry.call(name: "get_bank", input: ["as_of": "2026-11-20"], ctx: w.ctx()).w8Value)
        #expect(asOf["summary"]?["got_back"] == nil && asOf["summary"]?["paid_back"] == nil, "\(asOf.rendered())")
    }

    /// 按某一天看的欠条行：「已还」是那一天结束时还了多少（小王 11.15 还的 200：11.10 那天还没有，11.20 那天有）。
    @Test func repaidAsOfADay() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        let registry = W8Registry.standardReads(presenter: w.presenter)
        let before = try #require(await registry.call(name: "get_bank", input: ["section": "ious", "dir": "i_owe", "as_of": "2026-11-10"],
                                                      ctx: w.ctx()).w8Value)
        let early = try #require(before["ious"]?["rows"]?.arrayValue?.first, "\(before.rendered())")
        #expect(early["left"]?.doubleValue == 500 && early["repaid"] == nil, "\(early.rendered())")
        let after = try #require(await registry.call(name: "get_bank", input: ["section": "ious", "dir": "i_owe", "as_of": "2026-11-20"],
                                                     ctx: w.ctx()).w8Value)
        let late = try #require(after["ious"]?["rows"]?.arrayValue?.first, "\(after.rendered())")
        #expect(late["left"]?.doubleValue == 300 && late["repaid"]?.doubleValue == 200, "\(late.rendered())")
    }

    // MARK: - get_exchange_rate

    /// 新鲜（今天、按主币种取的）不写 `stale`；旧的写 `stale: true`，报价日照给；主币种换过（表的 base 不是主币种）也算旧的，交叉汇率照算。
    @Test func freshAndStaleRates() async throws {
        let w = try B3World()
        defer { w.tearDown() }
        let registry = W8Registry.standardReads(presenter: w.presenter)
        try await W8Rates.keep {
            await W8Rates.install(day: "2026-11-24", quoteDate: "2026-11-24", rates: ["GBP": 1, "JPY": 190])
            let fresh = try #require(await registry.call(name: "get_exchange_rate", input: [:], ctx: w.ctx()).w8Value)
            #expect(fresh["stale"] == nil, "\(fresh.rendered())")
            #expect(fresh["basis"]?.stringValue == "fx_approx")
            #expect(fresh["rates"]?.arrayValue?.map { $0["cur"]?.stringValue } == ["JPY"], "没点名 = 账上的外币街")

            await W8Rates.install(day: "2026-11-20", quoteDate: "2026-11-19", rates: ["GBP": 1, "JPY": 190])
            let stale = try #require(await registry.call(name: "get_exchange_rate", input: ["currency": "JPY"], ctx: w.ctx()).w8Value)
            #expect(stale["stale"]?.boolValue == true)
            #expect(stale["rate_day"]?.stringValue == "2026-11-19")

            await W8Rates.install(base: "EUR", day: "2026-11-24", quoteDate: "2026-11-24", rates: ["EUR": 1, "GBP": 0.85, "JPY": 161.5])
            let cross = try #require(await registry.call(name: "get_exchange_rate", input: ["currency": "JPY"], ctx: w.ctx()).w8Value)
            #expect(cross["stale"]?.boolValue == true, "表的 base 不是主币种：\(cross.rendered())")
            #expect(cross["rates"]?.w8Entry("JPY")?["street"]?["approx"]?.doubleValue == 310, "0.85 / 161.5 = 1 / 190")
        }
    }

    /// 折一个给定的数；表里有、但账上没有那条街的币种（只给汇率和折算）；表里没有的币种、没有表、主币种、amount 不配 currency。
    @Test func amountsAndRefusals() async throws {
        let w = try B3World()
        defer { w.tearDown() }
        let registry = W8Registry.standardReads(presenter: w.presenter)
        try await W8Rates.keep {
            await W8Rates.install(day: "2026-11-24", quoteDate: "2026-11-24", rates: ["GBP": 1, "JPY": 190, "USD": 1.27])
            let yen = try #require(await registry.call(name: "get_exchange_rate", input: ["currency": "JPY", "amount": 12_480], ctx: w.ctx()).w8Value)
            let amount = try #require(yen["rates"]?.w8Entry("JPY")?["amount"], "\(yen.rendered())")
            #expect(amount["value"]?.doubleValue == 12_480)
            #expect(amount["approx"]?.doubleValue == 65.7, "12,480 / 190 = 65.68：\(amount.rendered())")
            let usd = try #require(await registry.call(name: "get_exchange_rate", input: ["currency": "USD"], ctx: w.ctx()).w8Value)
            let dollar = try #require(usd["rates"]?.w8Entry("USD"))
            #expect(dollar["street"] == nil, "账上没有美元街")
            #expect(dollar["per_home"]?.doubleValue == 1.27)
            #expect(dollar["rate"]?.rendered() == "0.787402", "1 / 1.27，6 位有效数字：\(dollar.rendered())")

            #expect(await registry.call(name: "get_exchange_rate", input: ["currency": "CHF"], ctx: w.ctx()).w8Code == "unavailable")
            #expect(await registry.call(name: "get_exchange_rate", input: ["currency": "GBP"], ctx: w.ctx()).w8Code == "invalid")
            #expect(await registry.call(name: "get_exchange_rate", input: ["amount": 100], ctx: w.ctx()).w8Code == "invalid")
            #expect(await registry.call(name: "get_exchange_rate", input: ["currency": "JPY", "amount": -1], ctx: w.ctx()).w8Code == "invalid")
            #expect(await registry.call(name: "get_exchange_rate", input: ["currency": "JPY", "zz_extra": 1], ctx: w.ctx()).w8Code == "invalid")
            W8Rates.clear()
            #expect(await registry.call(name: "get_exchange_rate", input: ["currency": "JPY"], ctx: w.ctx()).w8Code == "unavailable")
        }
    }

    /// ⛔ 不打网：缓存是旧的也只读缓存（外币街打开时才会去取）—— 换一个带计数假抓取的服务，调完抓取次数还是 0。
    @Test func neverFetches() async throws {
        let w = try B3World()
        defer { w.tearDown() }
        let suite = "w8-fx-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let old = ExchangeRateTable.sanitized(base: "GBP", day: "2026-11-01", quoteDate: "2026-10-31", rawRates: ["GBP": 1, "JPY": 190])
        _ = await ExchangeRateService(fetcher: W8FakeFetcher(table: old), defaults: defaults, today: { MockupFixture.now })
            .status(currencies: ["GBP", "JPY"], target: "GBP")                 // 经界面那条路写进这个 suite
        let counter = W8CountingFetcher()
        let tool = AssistantToolGetExchangeRate(service: ExchangeRateService(fetcher: counter, defaults: defaults, today: { MockupFixture.now }))
        let value = try #require(await tool.call(["currency": "JPY"], w.ctx()).w8Value)
        #expect(value["stale"]?.boolValue == true && value["rate_day"]?.stringValue == "2026-10-31")
        #expect(counter.calls == 0, "工具去抓了汇率")
    }

    /// 字符上限：外币街多的时候最多列 4 条，`more` 说还有几条；库降级 ⇒ unavailable（读取的门）。
    @Test func manyStreetsAndADegradedStore() async throws {
        let w = try W8World()
        defer { w.tearDown(); AssistantStoreHealth.probe = AssistantStoreHealth.liveProbe }
        for (i, code) in ["JPY", "EUR", "USD", "CHF", "CAD", "AUD"].enumerated() {
            w.spend(Double(100 * (i + 1)), "Coffee", 2026, 10, 1 + i, merchant: "外币小店", currency: code)
        }
        try w.context.save()
        try await W8Rates.keep {
            await W8Rates.install(day: "2026-11-24", quoteDate: "2026-11-24",
                                  rates: ["GBP": 1, "JPY": 190, "EUR": 1.16, "USD": 1.27, "CHF": 1.12, "CAD": 1.78, "AUD": 1.95])
            let value = try #require(await w.call("get_exchange_rate", [:]).w8Value)
            #expect(value["rates"]?.arrayValue?.count == 4)
            #expect(value["more"]?.intValue == 2)
            #expect(value.renderedCount <= AssistantToolName.getExchangeRate.maxResultChars, "\(value.renderedCount)")
            #expect(value["rates"]?.arrayValue?.first?["cur"]?.stringValue == "JPY", "街的顺序：第一次出现的先后")
            AssistantStoreHealth.probe = { true }
            #expect(await w.call("get_exchange_rate", ["currency": "JPY"]).w8Code == "unavailable")
        }
    }

    /// 折算的取整与外币街同一个写法（`STMoney.approx`：≥ 100 取整，否则一位小数）；汇率 6 位有效数字（4 位小数装不下的写原文）。
    @Test func roundingAndPrecision() {
        for v in [310.4, 99.95, 100.0, 2.526, 0.04, 65.68421, -3.14, 1_234.5] {
            let ours = AssistantToolGetExchangeRate.approx(v)
            #expect(STMoney.approx(ours, "GBP") == STMoney.approx(v, "GBP"), "\(v) → \(ours)")
        }
        #expect(AssistantToolGetExchangeRate.rateNumber(1.0 / 190).rendered() == "0.00526316")
        #expect(AssistantToolGetExchangeRate.rateNumber(1.0 / 33_000).rendered() == "0.000030303")   // 第 6 位是 0，不补（本机 NumberFormatter 实测）
        #expect(AssistantToolGetExchangeRate.rateNumber(190) == .number(190))
        #expect(AssistantToolGetExchangeRate.rateNumber(0.85).rendered() == "0.85")
    }

    // MARK: - 工具定义

    /// 新参数都进了定义、都有说明；新工具与别的工具同形（来自 tool-extras.json）；说明里写着口径。
    @Test func definitionsCarryTheNewParameters() throws {
        let tools = try #require(AssistantToolCatalog.definitions?.arrayValue)
        func tool(_ name: String) -> AssistantJSON? { tools.first { $0["name"]?.stringValue == name } }
        let spending = try #require(tool("get_spending")?["input_schema"]?["properties"])
        for key in ["shops", "exclude_shop", "text", "compare_period", "compare_from", "compare_to"] {
            #expect((spending[key]?["description"]?.stringValue ?? "").isEmpty == false, "get_spending.\(key)")
        }
        let compare = spending["compare"]?["enum"]?.arrayValue?.compactMap(\.stringValue) ?? []
        #expect(compare == ["none", "previous", "year_ago", "range"])
        let periods = spending["compare_period"]?["enum"]?.arrayValue?.compactMap(\.stringValue) ?? []
        #expect(Set(periods) == Set(AssistantPeriod.allCases.filter { $0 != .all }.map(\.rawValue)))
        let spendText = tool("get_spending")?["description"]?.stringValue ?? ""
        #expect(spendText.contains("per_day") && spendText.contains("range.days"), "\(spendText)")
        let find = try #require(tool("find_receipts")?["input_schema"]?["properties"])
        #expect(Set(find["tags_all"]?["items"]?["enum"]?.arrayValue?.compactMap(\.stringValue) ?? []) == Set(SearchEngine.Mark.allCases.map(\.rawValue)))
        let fx = try #require(tool("get_exchange_rate"))
        #expect(fx["input_schema"]?["additionalProperties"]?.boolValue == false)
        #expect(Set(fx["input_schema"]?["properties"]?.objectValue?.keys.map { $0 } ?? []) == ["currency", "amount"])
        let fxText = fx["description"]?.stringValue ?? ""
        for word in ["never", "rate_day", "stale", "per_home"] { #expect(fxText.contains(word), "\(word)：\(fxText)") }
        let bank = tool("get_bank")?["description"]?.stringValue ?? ""
        for word in ["got_back", "paid_back", "repaid"] { #expect(bank.contains(word), "\(word)：\(bank)") }
        #expect((tool("get_receipt")?["description"]?.stringValue ?? "").contains("repaid"))
    }
}

/// 数抓了几次的假抓取（`neverFetches`）。
final class W8CountingFetcher: ExchangeRateFetching, @unchecked Sendable {
    private(set) var calls = 0
    func fetch(base: String) async throws -> ExchangeRateTable {
        calls += 1
        throw URLError(.notConnectedToInternet)
    }
}
