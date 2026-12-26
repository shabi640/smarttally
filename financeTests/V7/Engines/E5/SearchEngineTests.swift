//
//  SearchEngineTests.swift
//  financeTests · v7 引擎 E5 —— 搜索和筛选（31 屏）
//
//  数字来源：FIXTURE.md §1（11 月咖啡 9 次 = 星巴克 6 · Pret 2 · Costa 1；昨天 Nando's £24.50 补记、Amazon 线上、Zara 退款；
//  11.22 AA 我的那份 £24）、§3（关掉的宠物铺 3 张小票）、§5（报销 Uber £38 贴了税）、§6（日元街 23 张 ¥58,900，全在 10 月）。
//  跑法：`bash scripts/v7/test.sh financeTests/SearchEngineTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.serialized, .v7Serial)
@MainActor
struct SearchEngineTests {

    @Test func textMatchesMerchantNoteShopAndAmount() throws {
        let w = try E5World()
        defer { w.tearDown() }
        let starbucks = SearchEngine.run(.init(text: "星巴克"), context: w.ctx)
        let expected = Set(w.transactions.filter {
            $0.merchant.contains("星巴克") || ($0.note ?? "").contains("星巴克")
        }.map(\.id))
        #expect(!starbucks.isEmpty)
        #expect(Set(starbucks.map(\.id)) == expected)
        // 备注
        #expect(SearchEngine.run(.init(text: "拿铁"), context: w.ctx).contains { $0.id == MockupFixture.IDs.todayStarbucks })
        // 金额宽松：输 24.5 找 £24.50；输 24 也找（£24.50 和 AA 的 £24.00）
        let precise = SearchEngine.run(.init(text: "24.5"), context: w.ctx)
        #expect(precise.contains { $0.id == MockupFixture.IDs.yesterdayNandos })
        #expect(precise.allSatisfy { e5Cents(abs($0.amount)) >= 2450 && e5Cents(abs($0.amount)) < 2460 })
        let loose = SearchEngine.run(.init(text: "24"), context: w.ctx)
        #expect(loose.contains { $0.id == MockupFixture.IDs.yesterdayNandos })
        #expect(loose.contains { $0.id == MockupFixture.IDs.aaMine })
        // 店名：中文显示名、英文规范名都认
        #expect(SearchEngine.run(.init(text: "咖啡"), context: w.ctx).contains { $0.id == MockupFixture.IDs.todayStarbucks })
        #expect(SearchEngine.run(.init(text: "coffee"), context: w.ctx).contains { $0.id == MockupFixture.IDs.todayStarbucks })
        // 两个词之间 AND
        let both = SearchEngine.run(.init(text: "星巴克 4.6"), context: w.ctx)
        #expect(both.contains { $0.id == MockupFixture.IDs.todayStarbucks })
        #expect(both.allSatisfy { $0.merchant == "星巴克" && e5Cents(abs($0.amount)) >= 460 && e5Cents(abs($0.amount)) < 470 })
        // 结果按日期新的在前
        let dates = starbucks.map(\.date)
        #expect(zip(dates, dates.dropFirst()).allSatisfy { $0 >= $1 })
    }

    /// R3：报税备注拆成单独的 `taxNote` 之后照样搜得到（R3 之前它就写在小票备注里）；两格之间不拼出假命中。
    @Test func textAlsoMatchesTheTaxNote() throws {
        let w = try E5World()
        defer { w.tearDown() }
        let nandos = try #require(w.tx(MockupFixture.IDs.yesterdayNandos))      // 小票备注「和同事」
        #expect(SearchEngine.run(.init(text: "增值税发票"), context: w.ctx).isEmpty)
        nandos.taxNote = "增值税发票"
        try w.ctx.save()
        #expect(SearchEngine.run(.init(text: "增值税发票"), context: w.ctx).map(\.id) == [nandos.id])
        #expect(SearchEngine.run(.init(text: "和同事 增值税发票"), context: w.ctx).map(\.id) == [nandos.id])   // 两个词各中一格
        #expect(SearchEngine.run(.init(text: "同事增值"), context: w.ctx).isEmpty)                             // 跨两格拼不出来
    }

    @Test func shopFilterIncludesClosedShops() throws {
        let w = try E5World()
        defer { w.tearDown() }
        let coffee = try w.shop("Coffee"), food = try w.shop("Food")
        let coffeeRows = SearchEngine.run(.init(shopIDs: [coffee.id]), context: w.ctx)
        #expect(coffeeRows.count == w.transactions.filter { $0.category == "Coffee" }.count)
        #expect(coffeeRows.allSatisfy { $0.category == "Coffee" })
        let two = SearchEngine.run(.init(shopIDs: [coffee.id, food.id]), context: w.ctx)
        #expect(two.count == coffeeRows.count + w.transactions.filter { $0.category == "Food" }.count)
        // 关掉的宠物铺：3 张照搜（8.10 / 8.24 / 9.14）
        let pets = try #require(w.shops.first { $0.isClosed })
        #expect(SearchEngine.run(.init(shopIDs: [pets.id]), context: w.ctx).count == 3)
        #expect(SearchEngine.run(.init(text: "Pets at Home"), context: w.ctx).count == 3)
        // 认不出的店 → 什么都没有
        #expect(SearchEngine.run(.init(shopIDs: [UUID()]), context: w.ctx).isEmpty)
    }

    @Test func monthsAreCalendarMonths() throws {
        let w = try E5World(billingDay: 20)                              // 结账日 20 号：月份筛选照样按日历月
        defer { w.tearDown() }
        let nov = SearchEngine.run(.init(monthKeys: ["2026-11"]), context: w.ctx)
        let novCount = w.transactions.filter { SearchEngine.monthKey($0.date) == "2026-11" }.count
        #expect(!nov.isEmpty)
        #expect(nov.count == novCount)
        #expect(nov.allSatisfy { SearchEngine.monthKey($0.date) == "2026-11" })
        let octCount = w.transactions.filter { SearchEngine.monthKey($0.date) == "2026-10" }.count
        #expect(SearchEngine.run(.init(monthKeys: ["2026-10", "2026-11"]), context: w.ctx).count == novCount + octCount)

        // 31 屏：「星巴克」· 咖啡铺 · 11 月 → 6 张，合计只有英镑一行
        let coffee = try w.shop("Coffee")
        let q = SearchEngine.Query(text: "星巴克", shopIDs: [coffee.id], monthKeys: ["2026-11"])
        let rows = SearchEngine.run(q, context: w.ctx)
        #expect(rows.count == 6)
        let summary = SearchEngine.summary(rows)
        #expect(summary.count == 6)
        #expect(summary.totals.map(\.currency) == ["GBP"])
        #expect(summary.totals.first.map { e5Cents($0.total) } == rows.reduce(0) { $0 + e5Cents($1.amount) })
        let groups = SearchEngine.byMonth(rows)
        #expect(groups.map(\.monthKey) == ["2026-11"])
        #expect(groups.first?.count == 6)
    }

    @Test func stickerFiltersAreOrWithinTheGroup() throws {
        let w = try E5World()
        defer { w.tearDown() }
        func ids(_ marks: Set<SearchEngine.Mark>) -> Set<UUID> {
            Set(SearchEngine.run(.init(stickers: marks), context: w.ctx).map(\.id))
        }
        let late = SearchEngine.run(.init(stickers: [.late]), context: w.ctx)
        #expect(late.contains { $0.id == MockupFixture.IDs.yesterdayNandos })
        #expect(late.allSatisfy { $0.isLateEntry })
        #expect(ids([.aa]).contains(MockupFixture.IDs.aaMine))
        #expect(ids([.online]).contains(MockupFixture.IDs.yesterdayAmazon))
        let refunds = SearchEngine.run(.init(stickers: [.refund]), context: w.ctx)
        #expect(refunds.contains { $0.id == MockupFixture.IDs.yesterdayZara })
        #expect(refunds.allSatisfy { $0.amount < 0 && $0.entryKind == nil })   // 进账 / 借还的回款不算退款
        #expect(!refunds.contains { $0.id == MockupFixture.IDs.incomeSalaryNov })
        let tax = ids([.tax])
        #expect(tax.contains(MockupFixture.IDs.yesterdayNandos))
        #expect(tax.contains(MockupFixture.IDs.claimUber))
        let claims = SearchEngine.run(.init(stickers: [.claim]), context: w.ctx)
        #expect(claims.contains { $0.id == MockupFixture.IDs.claimUber })
        #expect(claims.allSatisfy { $0.isClaim })
        // 保：warrantyUntil 有值，或保修柜里有一件指着它
        let tesco = try #require(w.tx(MockupFixture.IDs.todayTesco))
        let tfl = try #require(w.tx(MockupFixture.IDs.todayTfL))
        tfl.warrantyUntil = e5Date(2027, 11, 24)
        w.ctx.insert(WarrantyItem(name: "牛奶", boughtOn: tesco.date, until: e5Date(2027, 11, 24), transactionID: tesco.id))
        try w.ctx.save()
        let warranty = ids([.warranty])
        #expect(warranty.contains(tesco.id))
        #expect(warranty.contains(tfl.id))
        // 同一组里几张之间 OR；和别的维度 AND
        let either = ids([.online, .refund])
        #expect(either.contains(MockupFixture.IDs.yesterdayAmazon))
        #expect(either.contains(MockupFixture.IDs.yesterdayZara))
        let onlineAmazon = SearchEngine.run(.init(text: "Amazon", stickers: [.online]), context: w.ctx)
        #expect(onlineAmazon.allSatisfy { $0.merchant == "Amazon" && $0.isOnline })
    }

    @Test func currencyAmountRangeAndSummaryNeverMixCurrencies() throws {
        let w = try E5World()
        defer { w.tearDown() }
        let yen = SearchEngine.run(.init(currency: "jpy"), context: w.ctx)
        #expect(yen.count == 23)
        let yenSummary = SearchEngine.summary(yen)
        #expect(yenSummary.totals.map(\.currency) == ["JPY"])
        #expect(yenSummary.totals.first?.total == 58900)
        // 金额范围按绝对值：Zara 退款 £35 落在 20…∞ 里
        let big = SearchEngine.run(.init(amountRange: 20...Double.infinity), context: w.ctx)
        #expect(big.allSatisfy { abs($0.amount) >= 20 })
        #expect(big.contains { $0.id == MockupFixture.IDs.yesterdayZara })
        #expect(!big.contains { $0.id == MockupFixture.IDs.todayStarbucks })
        // 10 月：英镑和日元各一行，主币种在前，不相加
        let october = SearchEngine.run(.init(monthKeys: ["2026-10"]), context: w.ctx)
        let totals = SearchEngine.summary(october).totals
        #expect(totals.map(\.currency) == ["GBP", "JPY"])
        #expect(totals.last?.total == 58900)
        let gbp = october.filter { $0.currencyCode == "GBP" }.reduce(0) { $0 + e5Cents($1.amount) }
        #expect(totals.first.map { e5Cents($0.total) } == gbp)
        // 什么都不筛 = 全部小票
        #expect(SearchEngine.run(.init(), context: w.ctx).count == w.transactions.count)
    }

    // MARK: - AI 接口批 B2：资金类型九档 · 日期范围 · 商户

    /// 九档各一张夹具小票 + 契约表之外的三种（「算进电力」的账单、充值、不认识的档位串）：每张恰好落一档，
    /// `kinds` 筛出来的正是那一档，九档并起来 = 全部。
    @Test func kindsPartitionEveryReceiptIntoExactlyOneOfNine() throws {
        let w = try E5World(fixture: false)
        defer { w.tearDown() }
        let day = e5Date(2026, 11, 20)
        func add(_ amount: Double, _ merchant: String, _ category: String, kind: LedgerEntryKind? = nil, raw: String? = nil,
                 source: String? = ReceiptSource.manual) -> Transaction {
            let t = Transaction(amount: amount, currencyCode: "GBP", merchant: merchant, date: day, category: category,
                                createdAt: day, entryKind: raw ?? kind?.rawValue, source: source)
            w.ctx.insert(t)
            return t
        }
        let expected: [(Transaction, SearchEngine.Kind)] = [
            (add(4.6, "Pret", "Coffee"), .spend),
            (add(-35, "Zara", "Shopping"), .refund),
            (add(-3200, "公司", "salary", kind: .income), .income),
            (add(200, "小李", "Bank", kind: .loanOut), .lent),
            (add(-500, "小王", "Bank", kind: .loanOut), .borrowed),
            (add(-24, "Sam", "Bank", kind: .loanRepay, source: ReceiptSource.settlement), .repayment),
            (add(24, "小王", "Bank", kind: .loanRepay, source: ReceiptSource.settlement), .repayment),
            (add(38, "Uber", "Travel", kind: .reimbursable), .claim),
            (add(-38, "公司", "Travel", kind: .reimbursable, source: ReceiptSource.settlement), .claim),
            (add(150, "日本机票", "Bank", kind: .savingsDeposit), .vault),
            (add(-50, "日本机票", "Bank", kind: .savingsDeposit), .vault),
            (add(1200, "房租", "Home", source: ReceiptSource.bill), .bill),
            (add(9.99, "Spotify", "Subs", source: BankKit.billPowerSource), .bill),         // 「算进电力」的账单（契约表没写，源码 BankKit.isBillSource）
            (add(-3200, "公司", "salary", kind: .income, source: ReceiptSource.bill), .income), // 进账模板打出来的：先到先得 → income
            (add(20, "储值卡", "Bank", kind: .topUp), .vault),                                  // 充值（v7 不再产生）：同金库一族
            (add(7, "未来的档位", "Other", raw: "futureKind"), .spend),                          // 不认识的串：同 counts() 当店里的小票
            (add(-12, "Settlement", "Food", source: BankKit.settlementAdjust), .refund),
        ]
        try w.ctx.save()
        for (t, kind) in expected { #expect(SearchEngine.kind(of: t) == kind, "\(t.merchant) \(t.amount)") }
        var union: [UUID] = []
        for kind in SearchEngine.Kind.allCases {
            let hits = SearchEngine.run(.init(kinds: [kind]), context: w.ctx)
            #expect(Set(hits.map(\.id)) == Set(expected.filter { $0.1 == kind }.map(\.0.id)), "\(kind.rawValue)")
            #expect(hits.isEmpty == false, "\(kind.rawValue) 至少一张")
            union += hits.map(\.id)
        }
        #expect(union.count == expected.count)
        #expect(Set(union).count == expected.count)
        // 几档之间 OR
        #expect(SearchEngine.run(.init(kinds: [.lent, .borrowed]), context: w.ctx).count == 2)
    }

    @Test func dateRangeIsHalfOpenAndAndsWithMonths() throws {
        let w = try E5World()
        defer { w.tearDown() }
        let lo = try #require(StreetClock.date(fromDayKey: "2026-10-25")), hi = try #require(StreetClock.date(fromDayKey: "2026-11-03"))
        let rows = SearchEngine.run(.init(dateRange: lo..<hi), context: w.ctx)
        #expect(rows.isEmpty == false)
        #expect(Set(rows.map(\.id)) == Set(w.transactions.filter { $0.date >= lo && $0.date < hi }.map(\.id)))
        // 与月份同时给：两个都生效（只剩 11.1 – 11.2）
        let both = SearchEngine.run(.init(monthKeys: ["2026-11"], dateRange: lo..<hi), context: w.ctx)
        let nov = try #require(StreetClock.date(fromDayKey: "2026-11-01"))
        #expect(Set(both.map(\.id)) == Set(w.transactions.filter { $0.date >= nov && $0.date < hi }.map(\.id)))
        // 不相交 = 空
        #expect(SearchEngine.run(.init(monthKeys: ["2026-09"], dateRange: lo..<hi), context: w.ctx).isEmpty)
    }

    @Test func merchantIsACaseInsensitiveSubstring() throws {
        let w = try E5World()
        defer { w.tearDown() }
        let tesco = w.transactions.filter { $0.merchant.lowercased().contains("tesco") }
        #expect(tesco.isEmpty == false)
        #expect(Set(SearchEngine.run(.init(merchant: "TESCO"), context: w.ctx).map(\.id)) == Set(tesco.map(\.id)))
        #expect(SearchEngine.run(.init(merchant: "  "), context: w.ctx).count == w.transactions.count)    // 空白 = 不筛
        // 文字搜「24」会命中金额；商户「24」不会
        #expect(SearchEngine.run(.init(merchant: "24"), context: w.ctx).isEmpty)
    }
}
