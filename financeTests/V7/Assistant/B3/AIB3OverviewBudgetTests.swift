//
//  AIB3OverviewBudgetTests.swift
//  financeTests · v7 AI 接口批 · 单元 B3：get_overview · get_budget
//
//  每个数都拿界面上那一格对拍（街区首页 `StreetHomeModel.load`、电力条、店页 / 招牌的额度、掌柜的答案卡），⛔ 不在测试里另算一遍。
//  外加：每个参数、每种出错、字符上限、调用前后库没变。
//  跑法：`bash scripts/v7/test.sh financeTests/AIB3OverviewBudgetTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIB3OverviewBudgetTests {

    // MARK: get_overview

    /// 规格的例子 `{}`：六块全给，每一块等于街区首页上的那一格（02 屏变体：电力 £1,200）。
    @Test(arguments: ["zh-Hans", "en"])
    func overviewEqualsTheStreetHome(lang: String) async throws {
        let w = try B3World(lang: lang, power: true)
        defer { w.tearDown() }
        let before = w.fingerprint()
        let value = try #require(await w.call(.getOverview, [:], lang: lang).b3Value)
        let home = w.home()
        let gbp = "GBP"

        // 上下文：11.24 是 11 月这一期的第 24 天，还剩 6 天（不含今天）
        let c = try #require(value["context"])
        #expect(c["today"]?.stringValue == "2026-11-24")
        #expect(c["business_day"] == nil)                                  // F1-6：没有营业日（原来断言 == 2026-11-24）
        #expect(c["home_cur"]?.stringValue == gbp)
        #expect(c["billing_day"]?.intValue == 1)
        // F2-10：带时区名（App 算日子用的那个时区）。原来 FX-E 断言 nil（不带）。
        #expect(c["tz"]?.stringValue == StreetClock.calendar.timeZone.identifier)
        #expect(c["period"]?["key"]?.stringValue == "2026-11")
        #expect(c["period"]?["from"]?.stringValue == "2026-11-01")
        #expect(c["period"]?["to"]?.stringValue == "2026-11-30")
        #expect(c["period"]?["day_index"]?.intValue == 24)
        #expect(c["period"]?["days_left"]?.intValue == 6)
        #expect(value["cur"]?.stringValue == gbp)

        // 今天块
        let today = try #require(value["today"])
        #expect(StreetMoney.exact(today["total"]?.b3Number ?? .nan, gbp) == home.today.big)
        #expect(StreetCopy.receiptsLine(today["count"]?.intValue ?? -1, lang: lang) == home.today.n)
        #expect(today["stamps"]?.intValue == home.today.stamps)
        #expect(today["basis"]?.stringValue == "spend_net")

        // 本期那一行「本月 £x · 比上月同期 ±£y」
        let period = try #require(value["period"])
        let monthLine = StreetCopy.monthLine(total: StreetMoney.whole(period["total"]?.b3Number ?? .nan, gbp),
                                             delta: period["delta_same_span"].map { StreetMoney.signedWhole($0.b3Number, gbp) },
                                             naturalMonth: true, lang: lang)
        #expect(monthLine == home.today.capL.text)
        #expect(period["basis"]?.stringValue == "spend_net")

        // 收摊「21 / 23 天」
        let close = try #require(value["close"])
        let closedLine = StreetCopy.closedDaysLine(closed: close["closed"]?.intValue ?? -1, elapsed: close["of"]?.intValue ?? -1, lang: lang)
        #expect(closedLine == home.today.capR?.text)
        #expect(close["yesterday_unclosed"]?.boolValue == home.notesAfterStreet.contains { $0.id.hasPrefix("yesterday-") })
        #expect(close["today_closed"]?.boolValue == false)
        let streak = close["streak"]?.intValue ?? -1
        #expect(streak >= 0)

        // 电力条「剩 £318 / 1,200」「还有 6 天 · 每天 £53」
        let power = try #require(value["power"])
        let homePower = try #require(home.power)
        let left = StreetMoney.whole(max(0, power["left"]?.b3Number ?? .nan), gbp)
        #expect(StreetCopy.powerLeft(left: left, of: StreetMoney.bare(power["amount"]?.b3Number ?? .nan, gbp, decimals: 0), lang: lang)
                == homePower.capL.text)
        #expect(StreetCopy.powerDays(days: power["days_left"]?.intValue ?? -1,
                                     perDay: StreetMoney.whole(power["per_day"]?.b3Number ?? .nan, gbp), lang: lang) == homePower.capR.text)
        #expect(abs((power["left"]?.b3Number ?? 0) - 318.20) < 0.005)
        #expect(power["per_day"]?.intValue == 53)
        #expect(power["state"]?.stringValue == "normal")
        #expect(power["basis"]?.stringValue == "power")

        // 钱庄招牌
        let bank = try #require(value["bank"])
        let sign = try #require(home.shops.last)
        #expect(sign.id == StreetHomeModel.bankShopID)
        #expect(StreetMoney.whole(bank["vault_total"]?.b3Number ?? .nan, gbp) == sign.amount)
        let owed = bank["owed_to_me"]?.b3Number ?? .nan
        #expect(StreetCopy.bankLeft(owed: owed, iOwe: bank["i_owe"]?.b3Number ?? .nan, currency: gbp, lang: lang) == sign.left)
        #expect(bank["basis"]?.stringValue == AssistantToolGetOverview.bankBasis)
        // 第四轮 W10（RULINGS H3-91）：逐张，计数 = 两个方向的欠条张数（设置页「N 张欠条」同一个数）；旧名 iou_count / open_balances 都不在了
        #expect(bank["open_ious"]?.intValue == w.at { StreetEngine.bank(currency: gbp, context: w.context) }.iouCount)
        #expect(bank["iou_count"] == nil)
        #expect(bank["open_balances"] == nil)

        // 账单：基础数据集里电费这一期已跳过 ⇒ 没有到日子的
        let bills = try #require(value["bills"])
        #expect(bills["due"]?.intValue == home.notesBeforeStreet.filter { $0.id.hasPrefix("due") }.count)
        #expect(bills["next"]?["name"]?.stringValue == w.at { BillsEngine.nextBill(context: w.context) }?.merchant)

        #expect(value.renderedCount <= AssistantToolName.getOverview.maxResultChars)
        #expect(w.fingerprint() == before)
    }

    /// 掌柜今天的答案卡：「今天花了多少」「这个月花了多少」的大数 = 接口的 today / period。
    @Test func overviewEqualsTheKeeperAnswers() async throws {
        let w = try B3World(afterEntry: true)
        defer { w.tearDown() }
        let value = try #require(await w.call(.getOverview, ["sections": ["today", "period"]]).b3Value)
        let today = try #require(await w.ask("今天花了多少"))
        #expect(today.big == KeeperMoney.exact(value["today"]?["total"]?.b3Number ?? .nan, "GBP"))
        let month = try #require(await w.ask("这个月花了多少"))
        #expect(month.big == KeeperMoney.exact(value["period"]?["total"]?.b3Number ?? .nan, "GBP"))
        // 15 屏之后：今天 4 张 £81.50（FIXTURE「记了星巴克 32 之后」）
        #expect(value["today"]?["count"]?.intValue == 4)
        #expect(abs((value["today"]?["total"]?.b3Number ?? 0) - 81.50) < 0.005)
    }

    /// 凌晨 02:00：过了 0 点就是新的一天（F1），今天块与首页同是 11.25（原来断言营业日还是 11.24）。
    @Test func overviewTodayFollowsTheCalendarDay() async throws {
        let w = try B3World()
        defer { w.tearDown() }
        let night = MockupFixture.date(2026, 11, 25, 2, 0)
        let value = try #require(await w.call(.getOverview, ["sections": ["today", "close"]], now: night).b3Value)
        #expect(value["context"]?["today"]?.stringValue == "2026-11-25")
        #expect(value["context"]?["business_day"] == nil)
        let home = w.home(now: night)
        #expect(home.todayKey == "2026-11-25")
        #expect(value["close"]?["yesterday_unclosed"]?.boolValue == true)    // 11.24 没收：走「昨天忘了收摊」
        // 新的一天还没有小票：首页画占位「£0」（`StreetMoney.whole`），接口给 0 —— 原来这一天有小票、比的是 `exact` 那一种
        #expect(home.today.placeholder)
        #expect(value["today"]?["total"]?.b3Number == 0)
        #expect(value["today"]?["count"]?.intValue == 0)
        #expect(value["today"]?["stamps"]?.intValue == home.today.stamps)
        let close = try #require(value["close"])
        #expect(StreetCopy.closedDaysLine(closed: close["closed"]?.intValue ?? -1, elapsed: close["of"]?.intValue ?? -1, lang: w.lang)
                == home.today.capR?.text)
    }

    /// `sections` 只给点名的几块；`currency` 换一条街（日元街：没有电力、数按日元算、两种币种不相加）。
    @Test func overviewSectionsAndCurrency() async throws {
        let w = try B3World(power: true)
        defer { w.tearDown() }
        let some = try #require(await w.call(.getOverview, ["sections": ["power", "bills"]]).b3Value)
        #expect(some.keys == ["cur", "context", "power", "bills"])

        let yen = try #require(await w.call(.getOverview, ["currency": "jpy"]).b3Value)
        #expect(yen["cur"]?.stringValue == "JPY")
        #expect(yen["power"]?["none"]?.boolValue == true)                       // 电力只在主币种那条街上
        let month = w.at { StreetEngine.month(currency: "JPY", context: w.context) }
        #expect(yen["period"]?["total"]?.b3Number == month.total)
        let codes = yen["context"]?["currencies"]?.arrayValue?.compactMap(\.stringValue) ?? []
        #expect(codes.first == "GBP")
        #expect(codes.contains("JPY"))
        let yenHome = w.home(currency: "JPY")
        #expect(StreetMoney.exact(yen["today"]?["total"]?.b3Number ?? .nan, "JPY") == yenHome.today.big)
    }

    /// 没设电力 ⇒ `{none: true}`；电费今天到日子（49 屏变体）⇒ `due: 1`，与首页纸条同数。
    @Test func overviewWithoutPowerAndWithABillDue() async throws {
        let w = try B3World()
        defer { w.tearDown() }
        try MockupFixture.makeBillDue(context: w.context)
        let value = try #require(await w.call(.getOverview, [:]).b3Value)
        #expect(value["power"]?["none"]?.boolValue == true)
        #expect(value["bills"]?["due"]?.intValue == 1)
        #expect(w.home().notesBeforeStreet.filter { $0.id.hasPrefix("due") }.count == 1)
    }

    @Test func overviewRejectsBadInput() async throws {
        let w = try B3World()
        defer { w.tearDown() }
        #expect(await w.call(.getOverview, ["sections": ["today", "weather"]]).b3Code == "invalid")
        #expect(await w.call(.getOverview, ["sections": "today"]).b3Code == "invalid")
        #expect(await w.call(.getOverview, ["currency": "pounds"]).b3Code == "invalid")
        #expect(await w.call(.getOverview, ["currency": 826]).b3Code == "invalid")
        #expect(await w.call(.getOverview, "today").b3Code == "invalid")
        // 未知参数忽略
        #expect(await w.call(.getOverview, ["verbose": true]).b3Value != nil)
    }

    // MARK: get_budget

    /// 规格的例子 `{scope: power, show: true}`：电力 = 电力条 = 掌柜「电力还剩多少」；摆的是街上那一条电力条；带「该设多少」的参考数（61 屏）。
    @Test func budgetPowerEqualsThePowerBarAndTheKeeper() async throws {
        let w = try B3World(power: true)
        defer { w.tearDown() }
        let before = w.fingerprint()
        let value = try #require(await w.call(.getBudget, ["scope": "power", "show": true]).b3Value)
        let power = try #require(value["power"])
        let status = try #require(w.at { PowerEngine.status(context: w.context) })
        #expect(power["amount"]?.b3Number == status.amount)
        #expect(power["spent"]?.b3Number == MoneyRounding.round(status.spent, to: "GBP"))
        #expect(power["left"]?.b3Number == MoneyRounding.round(status.left, to: "GBP"))
        #expect(power["days_left"]?.intValue == status.daysLeft)
        #expect(power["state"]?.stringValue == status.state.rawValue)
        #expect(value["basis"]?.stringValue == "power")
        #expect(value["cur"]?.stringValue == "GBP")
        #expect(value["limits"] == nil)

        let homePower = try #require(w.home().power)
        #expect(StreetCopy.powerDays(days: power["days_left"]?.intValue ?? -1,
                                     perDay: StreetMoney.whole(power["per_day"]?.b3Number ?? .nan, "GBP"), lang: w.lang) == homePower.capR.text)
        let keeper = try #require(await w.ask("电力还剩多少"))
        #expect(keeper.big == KeeperMoney.whole(power["left"]?.b3Number ?? .nan, "GBP"))     // 「£318」

        // 61 屏「掌柜算的」那张小单（算式自洽：amount = income − fixed − auto_save）
        let s = try #require(value["suggestion"])
        let breakdown = try #require(w.at { PowerEngine.suggestionBreakdown(context: w.context) })
        #expect(s["amount"]?.b3Number == MoneyRounding.round(breakdown.plainAmount, to: "GBP"))
        #expect(abs((s["income"]?.b3Number ?? 0) - (s["fixed"]?.b3Number ?? 0) - (s["auto_save"]?.b3Number ?? 0) - (s["amount"]?.b3Number ?? 0)) < 0.005)

        #expect(value["shown"]?.boolValue == true)
        #expect(w.presenter.powers.count == 1)
        #expect(w.presenter.powers.first?.currency == "GBP")
        #expect(w.presenter.powers.first?.tool == .getBudget)
        #expect(w.presenter.answers.isEmpty)
        #expect(value.renderedCount <= AssistantToolName.getBudget.maxResultChars)
        #expect(w.fingerprint() == before)
    }

    /// 额度 = 店页 / 招牌那一格（`PowerEngine.shopStatus`）。15 屏之后咖啡剩 £46.20（13 屏）。没设电力 ⇒ `{none: true}`，`scope` 没点 power 就不给参考数。
    @Test func budgetLimitsEqualTheShopPage() async throws {
        let w = try B3World(afterEntry: true)
        defer { w.tearDown() }
        let value = try #require(await w.call(.getBudget, [:]).b3Value)
        #expect(value["power"]?["none"]?.boolValue == true)
        #expect(value["suggestion"] == nil)
        #expect(value["shown"] == nil)
        let limits = value["limits"]?.arrayValue ?? []
        let shops = w.at { ShopsEngine.openShops(context: w.context) }.filter { ($0.monthlyLimit ?? 0) > 0 }
        #expect(limits.count == shops.count)
        #expect(limits.count >= 2)
        let tiles = w.at { StreetEngine.shops(currency: "GBP", context: w.context) }
        for (row, shop) in zip(limits, shops) {
            let status = try #require(w.at { PowerEngine.shopStatus(shop, context: w.context) })
            #expect(row["shop"]?.stringValue == ShopNaming.displayName(shop, lang: w.lang))
            #expect(row["limit"]?.b3Number == status.limit)
            #expect(row["left"]?.b3Number == MoneyRounding.round(status.left, to: "GBP"))
            #expect(row["spent"]?.b3Number == MoneyRounding.round(status.spent, to: "GBP"))
            // 招牌上的「剩 £x」同一个数
            let tile = tiles.first { $0.category.id == shop.id }
            #expect(tile?.left == status.left)
        }
        let coffeeName = ShopNaming.displayName(try #require(w.shop("coffee")), lang: w.lang)
        let coffee = limits.first { $0["shop"]?.stringValue == coffeeName }
        #expect(abs((coffee?["left"]?.b3Number ?? 0) - 46.20) < 0.005)
        #expect(coffee?["limit"]?.b3Number == 120)
    }

    /// 只问一家店：只给它（不带电力）；`show: true` 摆一张额度的答案卡；没定额度的店照实说；认不出的店 `not_found` + 候选。
    @Test func budgetOneShopAndItsCard() async throws {
        let w = try B3World(afterEntry: true)
        defer { w.tearDown() }
        let value = try #require(await w.call(.getBudget, ["shop": "咖啡", "show": true]).b3Value)
        #expect(value["power"] == nil)
        let limits = value["limits"]?.arrayValue ?? []
        #expect(limits.count == 1)
        #expect(abs((limits.first?["left"]?.b3Number ?? 0) - 46.20) < 0.005)
        #expect(value["shown"]?.boolValue == true)
        let card = try #require(w.presenter.answers.first)
        #expect(card.tool == .getBudget)
        #expect(card.view == "limit")
        #expect(card.card.big == "£46.20")
        #expect(card.card.k == "COFFEE · 额度")
        #expect(w.presenter.powers.isEmpty)

        let noLimit = try #require(w.at { ShopsEngine.openShops(context: w.context) }.first { $0.monthlyLimit == nil })
        let name = ShopNaming.displayName(noLimit, lang: w.lang)
        let none = try #require(await w.call(.getBudget, ["shop": .string(name)]).b3Value)
        #expect(none["limits"]?.arrayValue?.first?["none"]?.boolValue == true)
        #expect(none["limits"]?.arrayValue?.first?["shop"]?.stringValue == name)

        let missing = await w.call(.getBudget, ["shop": "火星咖啡馆"])
        #expect(missing.b3Code == "not_found")
        #expect((missing.error?.candidates.count ?? 0) >= 1)
        #expect((missing.error?.candidates.count ?? 9) <= 3)
    }

    @Test func budgetRejectsBadInput() async throws {
        let w = try B3World()
        defer { w.tearDown() }
        #expect(await w.call(.getBudget, ["scope": "shops"]).b3Code == "invalid")
        #expect(await w.call(.getBudget, ["scope": 1]).b3Code == "invalid")
        #expect(await w.call(.getBudget, ["shop": "咖啡", "scope": "power"]).b3Code == "invalid")
        #expect(await w.call(.getBudget, ["show": "yes"]).b3Code == "invalid")
        #expect(await w.call(.getBudget, ["shop": 3]).b3Code == "invalid")
        #expect(await w.call(.getBudget, [1, 2]).b3Code == "invalid")
        #expect(await w.call(.getBudget, ["scope": "limits", "extra": "ignored"]).b3Value != nil)
    }

    /// 没定额度的库：`limits` 照样给一个空数组（问过了、没有）；电力没设时不摆卡、回 shown: false。
    @Test func budgetEmptyLimitsAndNothingToShow() async throws {
        let w = try B3World()
        defer { w.tearDown() }
        for shop in (try? w.context.fetch(FetchDescriptor<TransactionCategory>())) ?? [] { shop.monthlyLimit = nil }
        try w.context.save()
        let value = try #require(await w.call(.getBudget, ["show": true]).b3Value)
        #expect(value["limits"]?.arrayValue?.isEmpty == true)
        #expect(value.rendered().contains("\"limits\":[]"))
        #expect(value["shown"]?.boolValue == false)
        #expect(w.presenter.powers.isEmpty && w.presenter.answers.isEmpty)
    }

    // MARK: 注册表 · 上限

    @Test func theThreeAreRegistered() {
        let implemented = AssistantToolRegistry.standard().implemented
        #expect(implemented.isSuperset(of: [.getOverview, .getSpending, .getBudget]))
    }

    /// 两种语言、几组入参都不超过规格写的上限（overview 800 / budget 500）。
    @Test(arguments: ["zh-Hans", "en"])
    func staysWithinTheCharacterLimits(lang: String) async throws {
        let w = try B3World(lang: lang, power: true)
        defer { w.tearDown() }
        try MockupFixture.makeBillDue(context: w.context)
        let inputs: [(AssistantToolName, AssistantJSON)] = [
            (.getOverview, [:]), (.getOverview, ["currency": "JPY"]),
            (.getBudget, [:]), (.getBudget, ["scope": "power"]), (.getBudget, ["scope": "limits"]),
        ]
        for (name, input) in inputs {
            let value = try #require(await w.call(name, input, lang: lang).b3Value)
            let chars = value.renderedCount
            if chars > name.maxResultChars { Issue.record("\(name.rawValue) \(input.rendered()) 返回 \(chars) 字符") }
        }
    }
}
