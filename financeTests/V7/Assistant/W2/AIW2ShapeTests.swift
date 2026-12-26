//
//  AIW2ShapeTests.swift
//  financeTests · v7 AI 接口批第四轮 · 单元 W2：改后的返回形状逐字节钉住（W2-NOTES ② 里「改后」那几段就是这里的字串）
//
//  稿图数据集（「现在」= 2026-11-24 09:41）。夹具的固定 UUID 前 20 位相同，短 id 会加长到 32 位（B2-NOTES，真机是 8 位），所以这里的 id 很长。
//  跑法：`bash scripts/v7/test.sh financeTests/AIW2ShapeTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIW2ShapeTests {

    /// A6-1：本期的还款（清单原例）。
    @Test func repaymentsThisPeriod() async throws {
        let w = try B2World()
        let value = try #require(await w.call(.findReceipts, ["kinds": ["repayment"], "period": "this_period", "limit": 20]).b2Value)
        #expect(value.rendered() == #"{"basis":"search_net","by_dir":{"GBP":{"in":24,"out":200}},"count":2,"handle":"h_001","more":false,"rows":[{"amount":24,"cur":"GBP","date":"2026-11-23","dir":"in","id":"f1c70000000040008000000000000204","kind":"repayment","merchant":"Sam","note":"转账收到了","shop":"钱庄"},{"amount":200,"cur":"GBP","date":"2026-11-15","dir":"out","id":"f1c70000000040008000000000000207","kind":"repayment","merchant":"小王","shop":"钱庄"}],"totals":[{"cur":"GBP","total":176}]}"#)
    }

    /// A6-2：我付的那张 AA 与别人付的那张。第四轮 W8（总控追加）：还过钱的欠条多一格 `repaid`（Sam 还清了 24、阿杰还了 10）。
    @Test func aaBlocks() async throws {
        let w = try B2World()
        let mine = try #require(await w.call(.getReceipt, ["id": .string(MockupFixture.IDs.aaMine.uuidString)]).b2Value)
        #expect(mine["aa"]?.rendered() == #"{"debts":[{"amount":24,"left":24,"who":"阿明"},{"amount":24,"left":24,"who":"小周"},{"amount":24,"left":0,"repaid":24,"settled":true,"who":"Sam"}],"dir":"owed_to_me","paid_by":"me","people":4}"#)

        let shop = try #require(w.shop("eat"))
        let draft = ReceiptDraft(shopID: shop.id, merchant: "Corner Diner", amount: 24, currencyCode: "GBP", date: w.now,
                                 note: nil, stickers: [.aa], source: ReceiptSource.manual,
                                 aa: .shareOnly(mine: 24, payer: "阿杰"), shopName: shop.name)
        let paid = try ReceiptWriter.pay(draft, shop: shop, learn: false, context: w.context, now: w.now)
        _ = try IOUEngine.settle(try #require(paid.debtIDs.first), amount: 10, context: w.context, now: w.now)
        let other = try #require(await w.call(.getReceipt, ["id": .string(paid.receiptID.uuidString)]).b2Value)
        #expect(other["aa"]?.rendered() == #"{"debts":[{"amount":24,"left":14,"repaid":10,"who":"阿杰"}],"dir":"i_owe","paid_by":"阿杰"}"#)
    }

    /// A6-3：钱庄招牌那一块（夹具 + 小明欠我 50、我欠小明 30，同 `AIW2DirectionTests` 那一例；W2 改前红的那一趟是
    /// `{"basis":"per_person","i_owe":300,"income_period":3404.2,"iou_count":6,"owed_to_me":306,"vault_total":2150}`，
    /// W2 交的是同一组数只改名 `open_balances`；W10（RULINGS H3-91）换成逐张：欠我 286 + 50、我欠 300 + 30、欠条 5 + 2 张）。
    @Test func overviewBank() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        _ = try AIW2ReadFixTests.pinned(w.now) { try IOUEngine.addIOU(.owedToMe, who: "小明", amount: 50, date: w.now, context: w.context, now: w.now) }
        _ = try AIW2ReadFixTests.pinned(w.now) { try IOUEngine.addIOU(.iOwe, who: "小明", amount: 30, date: w.now, context: w.context, now: w.now) }
        let registry = AssistantToolRegistry(tools: [AssistantToolGetOverview()])
        let value = try #require(await registry.call(name: "get_overview", input: ["sections": ["bank"]], ctx: w.ctx()).b4Value)
        #expect(value["bank"]?.rendered() == #"{"basis":"per_iou","i_owe":330,"income_period":3404.2,"open_ious":7,"owed_to_me":336,"vault_total":2150}"#)
    }

    /// B10-3：本期电力按 GBP 设、主币种中途换成 JPY。
    @Test func powerAfterHomeCurrencyChange() async throws {
        let w = try B3World(power: true)
        defer { w.tearDown() }
        StreetSettings.homeCurrency = "JPY"
        let value = try #require(await w.call(.getBudget, ["scope": "power"]).b3Value)
        #expect(value.rendered() == #"{"basis":"power","cur":"JPY","power":{"amount":1200,"cur":"GBP","days_left":6,"left":318.2,"per_day":53,"spent":881.8,"state":"normal"}}"#)
    }

    /// B10-4：按 11.20 结束时看钱庄摘要。
    @Test func bankAsOf() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        let value = try #require(await w.call(.getBank, ["as_of": "2026-11-20"]).b4Value)
        #expect(value.rendered() == #"{"summary":{"basis":"per_iou","claims":[{"cur":"GBP","n":1,"total":38}],"claims_in_owed":true,"i_owe":[{"cur":"GBP","n":1,"total":300}],"owed_to_me":[{"cur":"GBP","n":2,"total":238}]}}"#)
    }

    /// B10-1：固定进账那一档。
    @Test func fixedIncome() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        let value = try #require(await w.call(.getBills, ["status": "income"]).b4Value)
        #expect(value.rendered() == #"{"count":1,"rows":[{"amount":3200,"cur":"GBP","day":20,"from":"公司","id":"f1c70000000040008000000000000505","mode":"auto","name":"工资","next":"2026-12-20"}]}"#)
    }
}
