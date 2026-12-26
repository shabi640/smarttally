//
//  AIW8ChecklistTests.swift
//  financeTests · v7 AI 接口批第四轮 · 单元 W8：现成的数（审查清单 B3；对方第一步审计的 T2 / T4 / T5；总控追加的「已还」）
//
//  一条清单一条测试，先红后绿：每条在 1a5f3663（W8 的基准）上都是红的（新参数被门回 invalid、新的格不存在、新工具不认识），
//  改完绿。期望值全是手算的（数据见 `W8World.seedSpending` 那张表），或者拿界面上印着的同一个数对拍（钱庄页黑块、外币街那句「≈ … 只是参考」、
//  欠条弹层那句「还了 £200」）。
//  只用基准里就有的符号（新工具按名字调），基准上编得过 —— 红的那一趟就是这么跑的。
//  跑法：`bash scripts/v7/test.sh financeTests/AIW8ChecklistTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIW8ChecklistTests {

    // MARK: B3「这个月比去年同期多花了多少」

    /// 去年同期 = 同一个账期键的去年那一期；这一期还没过完时只比同样天数（同 `compare: previous` 的对齐法：期首 + 已过的整天，今天算一整天）。
    @Test func yearAgoComparesTheSameStretchLastYear() async throws {
        let w = try W8World()
        defer { w.tearDown() }
        try w.seedSpending()
        let value = try #require(await w.call("get_spending", ["compare": "year_ago"]).w8Value, "去年同期被拒了")
        let delta = try #require(value["delta"], "没有 delta：\(value.rendered())")
        #expect(delta["vs"]?.stringValue == "year_ago")
        #expect(delta["cur"]?.stringValue == "GBP")
        #expect(w8Same(delta["prev_total"]?.doubleValue, 88.00), "去年 11.01–11.24 = 3 + 6 + 50 + 25 + 4：\(delta.rendered())")
        #expect(w8Same(delta["diff"]?.doubleValue, 7.30), "95.30 − 88.00：\(delta.rendered())")
        #expect(delta["prev_range"]?["from"]?.stringValue == "2025-11-01")
        #expect(delta["prev_range"]?["to"]?.stringValue == "2025-11-24")

        // 过完了的一期：去年那一整期
        let last = try #require(await w.call("get_spending", ["period": "last_period", "compare": "year_ago"]).w8Value)
        #expect(w8Same(last["delta"]?["prev_total"]?.doubleValue, 7.00), "\(last.rendered())")
        #expect(w8Same(last["delta"]?["diff"]?.doubleValue, 38.00), "45 − 7：\(last.rendered())")
        #expect(last["delta"]?["prev_range"]?["from"]?.stringValue == "2025-10-01")
        #expect(last["delta"]?["prev_range"]?["to"]?.stringValue == "2025-10-31")
    }

    // MARK: B3「和上上个月比」= 任意第二段

    /// 第二段可以是一个时段名（`compare_period`），也可以是两头的日子（`compare_from` / `compare_to`）；第二段照原样算，不截同样天数。
    @Test func anyOtherStretchByPeriodOrDates() async throws {
        let w = try W8World()
        defer { w.tearDown() }
        try w.seedSpending()
        let byPeriod = try #require(await w.call("get_spending", ["compare": "range", "compare_period": "period_before_last"]).w8Value,
                                    "按时段比被拒了")
        #expect(byPeriod["delta"]?["vs"]?.stringValue == "range")
        #expect(w8Same(byPeriod["delta"]?["prev_total"]?.doubleValue, 20.00), "\(byPeriod.rendered())")
        #expect(w8Same(byPeriod["delta"]?["diff"]?.doubleValue, 75.30), "95.30 − 20.00：\(byPeriod.rendered())")
        #expect(byPeriod["delta"]?["prev_range"]?["from"]?.stringValue == "2026-09-01")
        #expect(byPeriod["delta"]?["prev_range"]?["to"]?.stringValue == "2026-09-30")

        let byDates = try #require(await w.call("get_spending", ["compare_from": "2026-10-01", "compare_to": "2026-10-15"]).w8Value,
                                   "按日子比被拒了")
        #expect(w8Same(byDates["delta"]?["prev_total"]?.doubleValue, 35.00), "10.02 £5 + 10.15 £30：\(byDates.rendered())")
        #expect(w8Same(byDates["delta"]?["diff"]?.doubleValue, 60.30), "\(byDates.rendered())")
        #expect(byDates["delta"]?["prev_range"]?["to"]?.stringValue == "2026-10-15")
    }

    // MARK: B3「这个月平均每天花多少」

    /// 日均 = 合计 ÷ 区间里已经过去的天数（含今天）；`range.days` 就是那个分母。按币种各算各的。
    @Test func perDayIsTheTotalOverThePassedDays() async throws {
        let w = try W8World()
        defer { w.tearDown() }
        try w.seedSpending()
        let value = try #require(await w.call("get_spending", [:]).w8Value)
        #expect(value["range"]?["days"]?.intValue == 24, "11.01–11.24：\(value.rendered())")
        let gbp = try #require(value["totals"]?.w8Entry("GBP"))
        #expect(w8Same(gbp["total"]?.doubleValue, 95.30))
        #expect(w8Same(gbp["per_day"]?.doubleValue, 3.97), "95.30 / 24 = 3.9708：\(value.rendered())")
        #expect(w8Same(value["totals"]?.w8Entry("JPY")?["per_day"]?.doubleValue, 50), "¥1,200 / 24：\(value.rendered())")

        let last = try #require(await w.call("get_spending", ["period": "last_period"]).w8Value)
        #expect(last["range"]?["days"]?.intValue == 31)
        #expect(w8Same(last["totals"]?.w8Entry("GBP")?["per_day"]?.doubleValue, 1.45), "45 / 31 = 1.4516：\(last.rendered())")
    }

    // MARK: B3「两家店合计」

    /// `shops`：几家店的合计（按币种）+ 逐家（`by_shop`，按给的顺序、分组那个币种）。
    @Test func severalShopsAddUpAndComeOneByOne() async throws {
        let w = try W8World()
        defer { w.tearDown() }
        try w.seedSpending()
        let value = try #require(await w.call("get_spending", ["shops": ["咖啡", "吃饭"]]).w8Value, "多家店被拒了")
        let gbp = try #require(value["totals"]?.w8Entry("GBP"))
        #expect(w8Same(gbp["total"]?.doubleValue, 44.70), "咖啡 12.20 + 吃饭 32.50：\(value.rendered())")
        #expect(gbp["count"]?.intValue == 6)
        #expect(w8Same(value["totals"]?.w8Entry("JPY")?["total"]?.doubleValue, 1_200), "日元那张在咖啡：\(value.rendered())")
        let each = try #require(value["by_shop"]?.arrayValue, "没有逐家：\(value.rendered())")
        #expect(each.map { $0["shop"]?.stringValue } == ["咖啡", "吃饭"])
        #expect(w8Same(each.first?["total"]?.doubleValue, 12.20))
        #expect(each.first?["count"]?.intValue == 4)
        #expect(w8Same(each.last?["total"]?.doubleValue, 32.50))
        #expect(value["group_cur"]?.stringValue == "GBP", "两个币种时写明逐家是哪个币种：\(value.rendered())")
    }

    // MARK: T2「除了打车这个月花了多少」

    @Test func excludeShopLeavesThoseShopsOut() async throws {
        let w = try W8World()
        defer { w.tearDown() }
        try w.seedSpending()
        let one = try #require(await w.call("get_spending", ["exclude_shop": ["出行"]]).w8Value, "exclude_shop 被拒了")
        #expect(w8Same(one["totals"]?.w8Entry("GBP")?["total"]?.doubleValue, 74.70), "95.30 − 20.60：\(one.rendered())")
        #expect(one["totals"]?.w8Entry("GBP")?["count"]?.intValue == 7)
        let two = try #require(await w.call("get_spending", ["exclude_shop": ["出行", "Shopping"]]).w8Value)
        #expect(w8Same(two["totals"]?.w8Entry("GBP")?["total"]?.doubleValue, 44.70), "再除了买买 £30：\(two.rendered())")
    }

    // MARK: T4「这周坐地铁花了多少」—— 既不是店也不是商户的一类东西

    /// `text`：和 `find_receipts.text` 同一个搜法（商户、备注、报税备注、店名），口径仍是花销（spend_net）。
    @Test func textMatchesTheWayFindReceiptsDoes() async throws {
        let w = try W8World()
        defer { w.tearDown() }
        try w.seedSpending()
        let metro = try #require(await w.call("get_spending", ["text": "地铁"]).w8Value, "text 被拒了")
        let gbp = try #require(metro["totals"]?.w8Entry("GBP"))
        #expect(w8Same(gbp["total"]?.doubleValue, 5.60), "11.04 + 11.21 两张城市地铁：\(metro.rendered())")
        #expect(gbp["count"]?.intValue == 2)
        #expect(metro["totals"]?.w8Entry("JPY") == nil)
        let taxi = try #require(await w.call("get_spending", ["text": "打车"]).w8Value)
        #expect(w8Same(taxi["totals"]?.w8Entry("GBP")?["total"]?.doubleValue, 15.00), "备注「打车去机场」：\(taxi.rendered())")
        // 同一份搜法：find_receipts 限在店里的三档、同一段日子，张数与合计逐分相同
        let found = try #require(await w.call("find_receipts", ["text": "地铁", "period": "this_period", "kinds": ["spend", "refund", "bill"],
                                                                "limit": 0]).w8Value)
        #expect(found["count"]?.intValue == 2)
        #expect(w8Same(found["totals"]?.w8Entry("GBP")?["total"]?.doubleValue, 5.60))
    }

    // MARK: T5「只看报销过的报税小票」—— tags 是「任一」，tags_all 是「都要有」

    @Test func tagsAllNeedsEveryMark() async throws {
        let w = try W8World()
        defer { w.tearDown() }
        w.spend(10.00, "Coffee", 2026, 11, 6, merchant: "文具店", taxTag: Transaction.taxRelevantTag)                       // 只有税
        let both = w.spend(38.00, "Travel", 2026, 11, 7, merchant: "出差打车", taxTag: Transaction.taxRelevantTag,
                           entryKind: LedgerEntryKind.reimbursable.rawValue)                                               // 税 + 报销
        w.spend(12.00, "Food", 2026, 11, 8, merchant: "工作餐", entryKind: LedgerEntryKind.reimbursable.rawValue)          // 只有报销
        try w.context.save()
        let any = try #require(await w.call("find_receipts", ["tags": ["tax", "claim"], "limit": 0]).w8Value)
        #expect(any["count"]?.intValue == 3, "任一：三张都在")
        let all = try #require(await w.call("find_receipts", ["tags_all": ["tax", "claim"]]).w8Value, "tags_all 被拒了")
        #expect(all["count"]?.intValue == 1, "都要有：只有出差那张：\(all.rendered())")
        #expect(all["rows"]?.arrayValue?.first?["id"]?.stringValue.map { AssistantShortID.matches($0, both.id) } == true)
    }

    // MARK: B3「本期收回或还出多少」

    /// `get_bank` 的摘要多两格：本期收回（别人还我 + 报销到账）、还出（我还别人）—— 钱庄页黑块那句「本月收回 £24 · 还了 £200」。
    @Test func bankSummaryGivesGotBackAndPaidBack() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        let registry = W8Registry.standardReads(presenter: w.presenter)
        let value = try #require(await registry.call(name: "get_bank", input: [:], ctx: w.ctx()).w8Value)
        let s = try #require(value["summary"])
        let got = try #require(s["got_back"]?.w8Entry("GBP"), "没有 got_back：\(s.rendered())")
        let paid = try #require(s["paid_back"]?.w8Entry("GBP"), "没有 paid_back：\(s.rendered())")
        #expect(w8Same(got["total"]?.doubleValue, 24), "Sam 还我 £24")
        #expect(w8Same(paid["total"]?.doubleValue, 200), "我还小王 £200")
        // 钱庄页黑块那一句，拿接口给的数原样拼一遍，逐字相同
        let block = w.at { BankIOUsModel.make(context: w.context, now: w.now, lang: w.lang) }.block
        let summary = IOUSummary(currency: "GBP", received: got["total"]?.doubleValue ?? .nan, repaid: paid["total"]?.doubleValue ?? .nan)
        #expect(block.capR == BankCopy.iouBlock(summary, lang: w.lang).capR, "\(block.capR ?? "nil")")
    }

    // MARK: B3「汇率和折算后的金额（外币街上印着，工具不给）」

    /// 新的只读工具 `get_exchange_rate`：汇率表就是外币街那一处读的那张缓存（这里经外币街那条路写进去），
    /// 那条街的「≈ £310 只是参考」逐字对得上。
    @Test func exchangeRateIsTheForeignStreetsCachedRate() async throws {
        let w = try B3World()
        defer { w.tearDown() }
        try await W8Rates.keep {
            await W8Rates.install(day: "2026-11-24", quoteDate: "2026-11-23", rates: ["GBP": 1, "JPY": 190])
            let registry = W8Registry.standardReads(presenter: w.presenter)
            let value = try #require(await registry.call(name: "get_exchange_rate", input: ["currency": "JPY"], ctx: w.ctx()).w8Value,
                                     "get_exchange_rate 不认识")
            #expect(value["home"]?.stringValue == "GBP")
            #expect(value["rate_day"]?.stringValue == "2026-11-23", "报价日：\(value.rendered())")
            let yen = try #require(value["rates"]?.w8Entry("JPY"), "\(value.rendered())")
            #expect(w8Same(yen["per_home"]?.doubleValue, 190))
            let street = try #require(yen["street"], "\(value.rendered())")
            #expect(street["total"]?.doubleValue == 58_900)
            #expect(street["count"]?.intValue == 23)
            #expect(street["approx"]?.doubleValue == 310, "¥58,900 / 190：\(street.rendered())")
            // 外币街（25 屏）那一句：同一张缓存表的同一个汇率
            let rate = try #require(ExchangeRateService().readCache()?.rate(from: "JPY", to: "GBP"))
            let model = w.at { StreetHomeModel.load(currency: "JPY", context: w.context, lang: w.lang, rate: rate) }
            #expect(model.today.capR?.text == StreetCopy.approxLine(StreetMoney.approx(street["approx"]?.doubleValue ?? .nan, "GBP"), lang: w.lang),
                    "\(model.today.capR?.text ?? "nil")")
        }
    }

    // MARK: 总控追加：每张欠条的「已还」

    /// 对方实测：别人付的那张（原数 24、还剩 14），模型自己减出「已还 £10」。还过钱的欠条多一格 `repaid`（= 原数 − 还剩，
    /// 欠条弹层那句「还了 £10」的同一个数，`IOURow.repaid`）；一分没还的不带。`get_receipt` 的 `aa` 与 `get_bank` 的行同一个键。
    @Test func iouRowsSayHowMuchWasRepaid() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        let registry = W8Registry.standardReads(presenter: w.presenter)
        // 钱庄：我欠小王的那张（借了 500、还了 200、还剩 300）
        let owe = try #require(await registry.call(name: "get_bank", input: ["section": "ious", "dir": "i_owe"], ctx: w.ctx()).w8Value)
        let wang = try #require(owe["ious"]?["rows"]?.arrayValue?.first, "\(owe.rendered())")
        #expect(wang["orig"]?.doubleValue == 500 && wang["left"]?.doubleValue == 300)
        #expect(wang["repaid"]?.doubleValue == 200, "\(wang.rendered())")
        let page = try #require(w.at { IOUEngine.iOwe(context: w.context) }.first)
        #expect(BankMoney.compact(wang["repaid"]?.doubleValue ?? .nan, "GBP") == BankMoney.compact(page.repaid, "GBP"))
        // 别人欠我的那几张都一分没还：不带这一格
        let owed = try #require(await registry.call(name: "get_bank", input: ["section": "ious", "dir": "owed_to_me"], ctx: w.ctx()).w8Value)
        let owedRows = owed["ious"]?["rows"]?.arrayValue ?? []
        #expect(owedRows.isEmpty == false)
        for row in owedRows {
            #expect(row["left"] == row["orig"], "夹具里别人欠我的都没还过：\(row.rendered())")
            #expect(row["repaid"] == nil, "一分没还的不带：\(row.rendered())")
        }

        // 别人付的 AA：我那份 £24，还了 10
        let shop = try #require(w.at { ShopNaming.resolve("Food", context: w.context) })
        let draft = ReceiptDraft(shopID: shop.id, merchant: "转角小馆", amount: 24, currencyCode: "GBP", date: w.now,
                                 note: nil, stickers: [.aa], source: ReceiptSource.manual,
                                 aa: .shareOnly(mine: 24, payer: "阿杰"), shopName: shop.name)
        let paid = try ReceiptWriter.pay(draft, shop: shop, learn: false, context: w.context, now: w.now)
        _ = try IOUEngine.settle(try #require(paid.debtIDs.first), amount: 10, context: w.context, now: w.now)
        let receipt = try #require(await registry.call(name: "get_receipt", input: ["id": .string(paid.receiptID.uuidString)], ctx: w.ctx()).w8Value)
        let debt = try #require(receipt["aa"]?["debts"]?.arrayValue?.first, "\(receipt.rendered())")
        #expect(debt["amount"]?.doubleValue == 24 && debt["left"]?.doubleValue == 14)
        #expect(debt["repaid"]?.doubleValue == 10, "\(debt.rendered())")
    }
}
