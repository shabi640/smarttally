//
//  AIB2FilterTests.swift
//  financeTests · v7 AI 接口批 · 单元 B2：筛选（`AssistantFilter`）、时段、handle、一份判定
//
//  跑法：`bash scripts/v7/test.sh financeTests/AIB2FilterTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIB2FilterTests {

    // MARK: 时段 17 档 ↔ LedgerPeriodResolver

    @Test func seventeenPeriodsMapOneToOneOntoTheOnDevicePeriods() {
        #expect(AssistantPeriod.allCases.count == 17)
        #expect(LedgerQueryPeriod.allCases.count == 17)
        #expect(Set(AssistantPeriod.allCases.map(\.ledgerPeriod)) == Set(LedgerQueryPeriod.allCases))
        #expect(AssistantPeriod.allCases.filter(\.followsBillingDay) == [.thisPeriod, .lastPeriod, .periodBeforeLast])
        #expect(AssistantPeriod.thisPeriod.rangeKind == "billing")
        #expect(AssistantPeriod.lastQuarter.rangeKind == "calendar")
    }

    /// 每一档的区间 = `LedgerPeriodResolver.range` 原样（结账日 1 号与 20 号各对一遍）；换成两头都含的日子再换回来，区间一分不差。
    @Test(arguments: [1, 20])
    func periodRangesMatchTheResolverAndSurviveTheDayKeyRoundTrip(billingDay: Int) throws {
        let w = try B2World(seed: false)
        StreetSettings.billingDay = billingDay
        defer { StreetSettings.billingDay = 1 }
        for p in AssistantPeriod.allCases {
            let expected = LedgerPeriodResolver.range(p.ledgerPeriod, now: w.now, calendar: StreetClock.calendar, startDay: billingDay)
            let mine = p.range(now: w.now)
            #expect(mine?.lowerBound == expected?.start, "\(p.rawValue)")
            #expect(mine?.upperBound == expected?.end, "\(p.rawValue)")
            var f = AssistantFilter()
            f.period = p
            let state = f.searchFilterState(now: w.now)
            #expect(SearchModel.dateRange(from: state.dateFrom, to: state.dateTo) == mine, "\(p.rawValue)")
        }
        // 结账日 20 号：本期 = 10.20 – 11.19（稿图那一刻 11.24 ⇒ 11.20 – 12.19）
        var f = AssistantFilter()
        f.period = .thisPeriod
        let b = f.dayBounds(now: w.now)
        if billingDay == 20 {
            #expect(b.from == "2026-11-20")
            #expect(b.to == "2026-12-19")
        } else {
            #expect(b.from == "2026-11-01")
            #expect(b.to == "2026-11-30")
        }
    }

    // MARK: parse：每个参数

    @Test func parseReadsEveryParameter() throws {
        let w = try B2World()
        let f = try w.filter(["text": " 拿铁 ", "shop": "咖啡铺", "merchant": "星巴克", "from": "2026-11-01", "to": "2026-11-24",
                              "kinds": ["spend", "refund"], "tags": ["late", "online"], "currency": "gbp",
                              "amount_min": 2, "amount_max": 50.5, "sort": "amount_desc", "limit": 7, "whatever": true])
        #expect(f.text == "拿铁")
        #expect(f.shopID == w.shop("coffee")?.id)
        #expect(f.shopName == "Coffee")
        #expect(f.merchant == "星巴克")
        #expect(f.from == "2026-11-01" && f.to == "2026-11-24" && f.period == nil)
        #expect(f.kinds == [.spend, .refund])
        #expect(f.tags == [.late, .online])
        #expect(f.currency == "GBP")
        #expect(f.amountMin == 2 && f.amountMax == 50.5)
        #expect(f.sort == .amountDesc)
        #expect(f.rangeKind == "custom")
        // 英文店名、规范名也认
        #expect(try w.filter(["shop": "Coffee"]).shopID == f.shopID)
        #expect(try w.filter(["shop": "coffee"]).shopID == f.shopID)
        // 空串 = 没给
        let empty = try w.filter(["text": "  ", "merchant": "", "kinds": []])
        #expect(empty.isEmpty)
        #expect(try w.filter(["period": "all"]).isEmpty == false)
    }

    @Test func parseRejectsBadInputWithTheRightCode() throws {
        let w = try B2World()
        let cases: [(AssistantJSON, String)] = [
            (["period": "this_month", "from": "2026-11-01"], "invalid"),
            (["period": "next_month"], "invalid"),
            (["from": "2026-02-30"], "invalid"),
            (["from": "2026/11/01"], "invalid"),
            (["from": "2026-11-20", "to": "2026-11-01"], "invalid"),
            (["kinds": "spend"], "invalid"),
            (["kinds": ["spend", "gift"]], "invalid"),
            (["tags": ["vip"]], "invalid"),
            (["currency": "pounds"], "invalid"),
            (["currency": 826], "invalid"),
            (["amount_min": -1], "invalid"),
            (["amount_max": "50"], "invalid"),
            (["amount_min": 60, "amount_max": 50], "invalid"),
            (["sort": "price"], "invalid"),
            (["text": .string(String(repeating: "字", count: 81))], "invalid"),
            (["merchant": .string(String(repeating: "a", count: 41))], "invalid"),
            (["text": 42], "invalid"),
            (["shop": "火星铺"], "not_found"),
            (["handle": "h_zzz"], "expired"),
        ]
        for (input, code) in cases {
            switch AssistantFilter.parse(input, ctx: w.ctx()) {
            case .success: Issue.record("应该回 \(code)：\(input.rendered())")
            case .failure(let e):
                #expect(e.code.rawValue == code, "\(input.rendered())")
                #expect(e.message.isEmpty == false)
            }
        }
        // 店名解析不到：附 ≤3 个候选店，名字相近的在前
        guard case .failure(let e) = AssistantFilter.parse(["shop": "咖"], ctx: w.ctx()) else {
            Issue.record("「咖」不该解析成一家店"); return
        }
        #expect(e.candidates.count >= 1 && e.candidates.count <= 3)
        #expect(e.candidates.first?["shop"]?.stringValue == "咖啡")
    }

    // MARK: handle

    @Test func handleIsTheBaseAndOtherParametersOverrideItsCells() throws {
        let w = try B2World()
        var base = AssistantFilter()
        base.merchant = "Tesco"
        base.period = .thisYear
        base.amountMin = 5
        let h = w.services.handles.put(base, now: w.now)
        let narrowed = try w.filter(["handle": .string(h), "amount_min": 20, "kinds": ["spend"]])
        #expect(narrowed.merchant == "Tesco" && narrowed.period == .thisYear)
        #expect(narrowed.amountMin == 20 && narrowed.kinds == [.spend])
        // 给了 from / to 就顶掉底下的 period
        let dated = try w.filter(["handle": .string(h), "from": "2026-11-01"])
        #expect(dated.period == nil && dated.from == "2026-11-01")
        // 10 分钟之后过期
        let late = AssistantFilter.parse(["handle": .string(h)], ctx: w.ctx(now: w.now.addingTimeInterval(601)))
        if case .failure(let e) = late { #expect(e.code == .expired) } else { Issue.record("过了 10 分钟应该 expired") }
    }

    // MARK: 一份判定：接口张数 = 搜索页张数

    @Test func receiptQueryCountsEqualTheSearchPageCountsForTheSameFilter() throws {
        let w = try B2World()
        let inputs: [AssistantJSON] = [
            [:],
            ["period": "this_period"],
            ["period": "last_month", "amount_min": 50],
            ["merchant": "星巴克"],
            ["shop": "咖啡", "period": "this_month"],
            ["kinds": ["income"]],
            ["kinds": ["lent", "borrowed", "repayment"]],
            ["tags": ["late", "aa"], "period": "last_3_months"],
            ["currency": "JPY"],
            ["from": "2026-11-20", "to": "2026-11-24", "amount_max": 10],
            ["text": "Tesco", "period": "this_year", "sort": "amount_desc"],
            MockupScreensAIB2.filterInput,
        ]
        for input in inputs {
            let f = try w.filter(input)
            let hits = AssistantReceiptQuery.run(f, ctx: w.ctx())
            let page = SearchEngine.run(SearchModel.query(f.searchFilterState(now: w.now), home: "GBP"), context: w.context)
            #expect(hits.count == page.count, "\(input.rendered())")
            #expect(Set(hits.rows.map(\.id)) == Set(page.map(\.id)), "\(input.rendered())")
            #expect(hits.totals == AssistantMoneyTotal.from(SearchEngine.summary(page).totals), "\(input.rendered())")
        }
        // 稿图自检屏那一份：本期 · ≥ £20 · GBP · 消费 / 退款 —— 手数一遍
        let f = try w.filter(MockupScreensAIB2.filterInput)
        let start = try #require(StreetClock.date(fromDayKey: "2026-11-01")), end = try #require(StreetClock.date(fromDayKey: "2026-12-01"))
        let manual = w.transactions.filter { t in
            t.date >= start && t.date < end && abs(t.amount) >= 20 && t.currencyCode == "GBP"
                && [.spend, .refund].contains(SearchEngine.kind(of: t))
        }
        #expect(AssistantReceiptQuery.run(f, ctx: w.ctx()).count == manual.count)
        #expect(manual.isEmpty == false)
    }

    @Test func sortOrdersAreStable() throws {
        let w = try B2World()
        // 第四轮 W2（审查清单 B10-6）：amount_desc 按币种成段（主币种在前），段里大的在前；不同币种不比大小。
        let amountRows = AssistantReceiptQuery.run(try w.filter(["sort": "amount_desc"]), ctx: w.ctx()).rows
        for code in Set(amountRows.map { $0.currencyCode.uppercased() }) {
            let byAmount = amountRows.filter { $0.currencyCode.uppercased() == code }.map { abs($0.amount) }
            #expect(zip(byAmount, byAmount.dropFirst()).allSatisfy { $0 >= $1 }, "\(code)")
        }
        let byCreated = AssistantReceiptQuery.run(try w.filter(["sort": "created_desc"]), ctx: w.ctx()).rows.map(\.createdAt)
        #expect(zip(byCreated, byCreated.dropFirst()).allSatisfy { $0 >= $1 })
        let byDate = AssistantReceiptQuery.run(try w.filter([:]), ctx: w.ctx()).rows.map(\.date)
        #expect(zip(byDate, byDate.dropFirst()).allSatisfy { $0 >= $1 })
    }

    // MARK: 摘要 · 日志 · 搜索页状态

    @Test func titleIsAShortSummaryInBothLanguages() throws {
        let w = try B2World()
        let f = try w.filter(["period": "last_month", "amount_min": 50])
        #expect(f.title(lang: "zh-Hans", now: w.now) == "10 月 · ≥ £50")
        #expect(f.title(lang: "en", now: w.now) == "Oct · ≥ £50")
        #expect(AssistantFilter().title(lang: "zh-Hans", now: w.now) == "全部小票")
        #expect(AssistantFilter().title(lang: "en", now: w.now) == "All receipts")
        let shop = try w.filter(["shop": "咖啡", "merchant": "星巴克", "kinds": ["refund"], "currency": "GBP"])
        #expect(shop.title(lang: "zh-Hans", now: w.now) == "咖啡 · 星巴克 · 退款 · GBP")
        #expect(shop.title(lang: "en", now: w.now) == "Coffee · 星巴克 · Refund · GBP")
        let range = try w.filter(["from": "2026-11-08", "to": "2026-11-20", "amount_min": 5, "amount_max": 20])
        #expect(range.title(lang: "zh-Hans", now: w.now) == "11.8 – 11.20 · £5 – £20")
        #expect(range.title(lang: "en", now: w.now) == "8 Nov – 20 Nov · £5 – £20")
        let crowded = try w.filter(["period": "last_12_months", "shop": "咖啡", "merchant": "Some Very Long Merchant Name Ltd",
                                    "text": "oat latte extra hot", "kinds": ["spend", "refund", "bill"], "tags": ["late", "aa", "online"],
                                    "amount_min": 1, "amount_max": 999])
        #expect(crowded.title(lang: "en", now: w.now).count <= 40)
        #expect(crowded.title(lang: "zh-Hans", now: w.now).count <= 40)
    }

    @Test func jsonIsNormalisedAndStable() throws {
        let w = try B2World()
        let a = try w.filter(["kinds": ["refund", "spend"], "tags": ["online", "late"], "shop": "咖啡铺", "period": "this_month"])
        let b = try w.filter(["period": "this_month", "shop": "Coffee", "tags": ["late", "online"], "kinds": ["spend", "refund"]])
        #expect(a.json == b.json)
        #expect(a.json.rendered() == #"{"kinds":["refund","spend"],"period":"this_month","shop":"Coffee","tags":["late","online"]}"#)
        #expect(try w.filter(["sort": "amount_desc"]).json.rendered() == #"{"sort":"amount_desc"}"#)
        #expect(AssistantFilter().json.rendered() == "{}")
    }

    @Test func searchFilterStateCarriesEveryDimensionWithFixedDays() throws {
        let w = try B2World()
        let f = try w.filter(["period": "last_week", "merchant": "Tesco", "kinds": ["bill"], "tags": ["tax"], "currency": "EUR",
                              "amount_min": 1, "amount_max": 9, "text": "牛奶", "shop": "日用"])
        let s = f.searchFilterState(now: w.now)
        #expect(s.text == "牛奶" && s.shopID == f.shopID && s.merchant == "Tesco")
        #expect(s.kinds == [.bill] && s.marks == [.tax] && s.currency == "EUR")
        #expect(s.amountMin == 1 && s.amountMax == 9)
        #expect(s.monthKey == nil && s.overAmount == false)
        let r = try #require(AssistantPeriod.lastWeek.range(now: w.now))
        #expect(s.dateFrom == StreetClock.dayKey(r.lowerBound))
        #expect(s.dateTo == StreetClock.dayKey(r.upperBound.addingTimeInterval(-1)))
        #expect(f.rangeJSON(now: w.now)?["kind"]?.stringValue == "calendar")
    }
}
