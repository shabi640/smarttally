//
//  AIW8ShapeTests.swift
//  financeTests · v7 AI 接口批第四轮 · 单元 W8：新的数的返回形状逐字节钉住（W8-NOTES ② 里每个请求 / 返回的例子就是这里的字串）
//
//  `W8World.seedSpending` 那一套（「现在」2026-11-24 09:41、结账日 1 号）与稿图数据集（钱庄、日元街）。
//  稿图夹具的固定 UUID 前 20 位相同，短 id 会加长到 32 位（真机是 8 位）。
//  跑法：`bash scripts/v7/test.sh financeTests/AIW8ShapeTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIW8ShapeTests {

    @Test func spendingShapes() async throws {
        let w = try W8World()
        defer { w.tearDown() }
        try w.seedSpending()
        let cases: [(AssistantJSON, String)] = [
            (["compare": "year_ago"], #"{"basis":"spend_net","delta":{"cur":"GBP","diff":7.3,"prev_range":{"from":"2025-11-01","to":"2025-11-24"},"prev_total":88,"vs":"year_ago"},"handle":"h_001","range":{"days":24,"from":"2026-11-01","kind":"billing","to":"2026-11-24","to_today":true},"totals":[{"count":10,"cur":"GBP","per_day":3.97,"total":95.3},{"count":1,"cur":"JPY","per_day":50,"total":1200}]}"#),
            (["compare": "range", "compare_period": "period_before_last"], #"{"basis":"spend_net","delta":{"cur":"GBP","diff":75.3,"prev_range":{"from":"2026-09-01","to":"2026-09-30"},"prev_total":20,"vs":"range"},"handle":"h_002","range":{"days":24,"from":"2026-11-01","kind":"billing","to":"2026-11-24","to_today":true},"totals":[{"count":10,"cur":"GBP","per_day":3.97,"total":95.3},{"count":1,"cur":"JPY","per_day":50,"total":1200}]}"#),
            (["shops": ["咖啡", "吃饭"]], #"{"basis":"spend_net","by_shop":[{"count":4,"shop":"咖啡","total":12.2},{"count":2,"shop":"吃饭","total":32.5}],"group_cur":"GBP","handle":"h_003","range":{"days":24,"from":"2026-11-01","kind":"billing","to":"2026-11-24","to_today":true},"totals":[{"count":6,"cur":"GBP","per_day":1.86,"total":44.7},{"count":1,"cur":"JPY","per_day":50,"total":1200}]}"#),
            (["exclude_shop": ["出行"]], #"{"basis":"spend_net","handle":"h_004","range":{"days":24,"from":"2026-11-01","kind":"billing","to":"2026-11-24","to_today":true},"totals":[{"count":7,"cur":"GBP","per_day":3.11,"total":74.7},{"count":1,"cur":"JPY","per_day":50,"total":1200}]}"#),
            (["text": "地铁"], #"{"basis":"spend_net","handle":"h_005","range":{"days":24,"from":"2026-11-01","kind":"billing","to":"2026-11-24","to_today":true},"totals":[{"count":2,"cur":"GBP","per_day":0.23,"total":5.6}]}"#),
        ]
        for (input, expected) in cases {
            let value = try #require(await w.call("get_spending", input).w8Value)
            #expect(value.rendered() == expected, "\(input.rendered()) ⇒ \(value.rendered())")
        }
    }

    @Test func tagsAllShape() async throws {
        let w = try W8World()
        defer { w.tearDown() }
        w.spend(10.00, "Coffee", 2026, 11, 6, merchant: "文具店", taxTag: Transaction.taxRelevantTag)
        w.spend(38.00, "Travel", 2026, 11, 7, merchant: "出差打车", taxTag: Transaction.taxRelevantTag, entryKind: LedgerEntryKind.reimbursable.rawValue)
        w.spend(12.00, "Food", 2026, 11, 8, merchant: "工作餐", entryKind: LedgerEntryKind.reimbursable.rawValue)
        try w.context.save()
        let value = try #require(await w.call("find_receipts", ["tags_all": ["tax", "claim"], "limit": 0]).w8Value)
        #expect(value.rendered() == #"{"basis":"search_net","count":1,"cursor":"h_001:0","handle":"h_001","more":true,"totals":[{"cur":"GBP","total":38}]}"#, "⇒ \(value.rendered())")
    }

    @Test func bankShapes() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        let registry = W8Registry.standardReads(presenter: w.presenter)
        let summary = try #require(await registry.call(name: "get_bank", input: [:], ctx: w.ctx()).w8Value)
        #expect(summary.rendered() == #"{"summary":{"basis":"per_iou","claims":[{"cur":"GBP","n":1,"total":38}],"claims_in_owed":true,"got_back":[{"cur":"GBP","total":24}],"i_owe":[{"cur":"GBP","n":1,"total":300}],"income_period":[{"cur":"GBP","total":3404.2}],"next_payday":"2026-12-20","owed_to_me":[{"cur":"GBP","n":4,"total":286}],"paid_back":[{"cur":"GBP","total":200}],"vault":[{"cur":"GBP","total":2150}]}}"#, "⇒ \(summary.rendered())")
        let owe = try #require(await registry.call(name: "get_bank", input: ["section": "ious", "dir": "i_owe"], ctx: w.ctx()).w8Value)
        #expect(owe.rendered() == #"{"ious":{"basis":"per_iou","by_person":[{"cur":"GBP","dir":"i_owe","total":300,"who":"小王"}],"count":1,"i_owe":[{"cur":"GBP","n":1,"total":300}],"rows":[{"cur":"GBP","date":"2026-11-02","dir":"i_owe","id":"f1c70000000040008000000000000206","left":300,"orig":500,"repaid":200,"who":"小王"}]}}"#, "⇒ \(owe.rendered())")
    }

    @Test func exchangeRateShape() async throws {
        let w = try B3World()
        defer { w.tearDown() }
        try await W8Rates.keep {
            await W8Rates.install(day: "2026-11-24", quoteDate: "2026-11-23", rates: ["GBP": 1, "JPY": 190])
            let registry = W8Registry.standardReads(presenter: w.presenter)
            let value = try #require(await registry.call(name: "get_exchange_rate", input: ["currency": "JPY", "amount": 12_480], ctx: w.ctx()).w8Value)
            #expect(value.rendered() == #"{"basis":"fx_approx","home":"GBP","rate_day":"2026-11-23","rates":[{"amount":{"approx":65.7,"value":12480},"cur":"JPY","per_home":190,"rate":0.00526316,"street":{"approx":310,"count":23,"days":5,"since":"2026-10-03","total":58900}}]}"#, "⇒ \(value.rendered())")
        }
    }

    /// 手机上没有汇率表（WIN-030）：「怎么到那条街」说成屏上的入口（帮助里现成的叫法：街区顶上币种的胶囊），不带内部页面名。中英逐字节钉住。
    @Test func noRatesShape() async throws {
        let w = try W8World()
        defer { w.tearDown() }
        try await W8Rates.keep {
            W8Rates.clear()
            let zh = await w.call("get_exchange_rate", ["currency": "USD", "amount": 100]).json.rendered()
            #expect(zh == #"{"error":"unavailable","message":"手机上还没有汇率（本期有外币小票时，点街区顶上那个币种的胶囊就会去取），现在折算不了。"}"#, "⇒ \(zh)")
            let en = await w.call("get_exchange_rate", ["currency": "USD", "amount": 100], lang: "en").json.rendered()
            #expect(en == #"{"error":"unavailable","message":"No exchange rates on this phone yet, so nothing can be converted; tapping a currency pill at the top of the Street (one per currency with receipts this period) fetches them."}"#, "⇒ \(en)")
        }
    }
}
