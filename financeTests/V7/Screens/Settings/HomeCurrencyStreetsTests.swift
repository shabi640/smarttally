//
//  HomeCurrencyStreetsTests.swift
//  financeTests · v7 屏幕组 U7（E5 主币种弹层里「去别的街」那一块；所有者 2026-12-05 题 302 B）
//
//  钉三件事：
//  · 摆哪些：和设置那行小字同一份数据（条数、先后一样；过了期的老街也列；一条都没有 = 这一块不画；键盘起来时收起）；
//  · 一行的字：中文「去日元街」/ 英文 "Go to the yen street"；
//  · 点了以后路由怎么动：切到街区那一栏、街区栈里原来压着的页不动、最上面已经是这条街时不再叠一页。
//  跑法：`bash scripts/v7/test.sh financeTests/HomeCurrencyStreetsTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.serialized, .v7Serial)
@MainActor
struct HomeCurrencyStreetsTests {

    // MARK: - 摆哪些

    /// 稿图那份夹具：别的街只有日元街 1 条 ⇒ E5 里 1 行，设置那行小字写「日元街 1 条」，两边同一份。
    @Test func fixtureHasOneRowAndTheSettingsSmallLineCountsTheSame() throws {
        let w = try E2World()
        defer { w.tearDown() }
        let codes = SettingsFacts.otherStreetCodes(home: "GBP", context: w.ctx)
        #expect(codes == ["JPY"])
        let facts = SettingsFacts.collect(context: w.ctx, lang: "zh-Hans", bundle: U7World.about)
        #expect(facts.otherStreets == codes)
        #expect(SettingsSummary.make(facts, lang: "zh-Hans").currencySmall == "别的币种各自一条街 · 日元街 1 条")
        #expect(HomeCurrencyStreets.shows(streets: codes, keyboardUp: false))
    }

    /// 过了期的老街也列：11.24 那天日元街的小票都在 10 月，街区顶上没有胶囊，E5 里仍有「去日元街」。
    @Test func aStreetWhosePeriodHasPassedIsStillListed() throws {
        let w = try E2World()
        defer { w.tearDown() }
        #expect(StreetHomeModel.load(currency: nil, context: w.ctx).streets.isEmpty)
        #expect(SettingsFacts.otherStreetCodes(home: "GBP", context: w.ctx) == ["JPY"])
    }

    /// 好几条街：先后和设置小字一样（每条街第一张小票的日子，早的在上），条数一致，一条街一行。
    @Test func severalStreetsKeepTheOrderOfTheSettingsSmallLine() throws {
        let w = try E2World()
        defer { w.tearDown() }
        try w.receipt(12, shop: "Food", at: e2Date(2026, 11, 20), currency: "EUR")
        try w.receipt(9, shop: "Food", at: e2Date(2026, 11, 21), currency: "USD")
        let codes = SettingsFacts.otherStreetCodes(home: "GBP", context: w.ctx)
        #expect(codes == ["JPY", "EUR", "USD"])
        let facts = SettingsFacts.collect(context: w.ctx, lang: "zh-Hans", bundle: U7World.about)
        #expect(facts.otherStreets == codes)
        #expect(SettingsSummary.make(facts, lang: "zh-Hans").currencySmall == "别的币种各自一条街 · 日元街、欧元街、美元街 3 条")
        let rows = codes.map { HomeCurrencyStreets.title($0, lang: "zh-Hans") }
        #expect(rows == ["去日元街", "去欧元街", "去美元街"])
    }

    /// 只有钱庄的行（一张美元欠条）不开一条街，E5 里也不多一行。
    @Test func bankOnlyCurrencyIsNotAStreetRow() throws {
        let w = try E2World()
        defer { w.tearDown() }
        try w.receipt(40, shop: DefaultShops.bankCategoryName, at: e2Date(2026, 11, 21), currency: "USD", kind: .loanOut)
        #expect(SettingsFacts.otherStreetCodes(home: "GBP", context: w.ctx) == ["JPY"])
    }

    /// 主币种换了，「别的街」跟着换：主币种是日元时，英镑成了别的街。
    @Test func theHomeCurrencyItselfIsNeverARow() throws {
        let w = try E2World()
        defer { w.tearDown() }
        StreetSettings.homeCurrency = "JPY"
        #expect(SettingsFacts.otherStreetCodes(home: "JPY", context: w.ctx) == ["GBP"])
        #expect(SettingsFacts.otherStreetCodes(home: "jpy", context: w.ctx) == ["GBP"])
    }

    /// 一条别的街都没有：这一块不画（行数 0）。
    @Test func noOtherStreetMeansNoBlock() throws {
        let w = try E2World(fixture: false)
        defer { w.tearDown() }
        try w.receipt(4.6, shop: "Coffee", at: e2Date(2026, 11, 24, 8, 0))
        let codes = SettingsFacts.otherStreetCodes(home: "GBP", context: w.ctx)
        #expect(codes.isEmpty)
        #expect(!HomeCurrencyStreets.shows(streets: codes, keyboardUp: false))
        let facts = SettingsFacts.collect(context: w.ctx, lang: "zh-Hans", bundle: U7World.about)
        #expect(SettingsSummary.make(facts, lang: "zh-Hans").currencySmall == "别的币种各自一条街")
    }

    /// 键盘起来（正在搜币种）这一块收起，落下再出现。
    @Test func theBlockFoldsAwayWhileTheKeyboardIsUp() {
        #expect(HomeCurrencyStreets.shows(streets: ["JPY"], keyboardUp: false))
        #expect(!HomeCurrencyStreets.shows(streets: ["JPY"], keyboardUp: true))
        #expect(!HomeCurrencyStreets.shows(streets: [], keyboardUp: true))
    }

    // MARK: - 一行的字

    @Test func rowTitleZhAndEn() {
        #expect(HomeCurrencyStreets.title("JPY", lang: "zh-Hans") == "去日元街")
        #expect(HomeCurrencyStreets.title("JPY", lang: "en") == "Go to the yen street")
        #expect(HomeCurrencyStreets.title("USD", lang: "zh-Hans") == "去美元街")
        #expect(HomeCurrencyStreets.title("USD", lang: "en") == "Go to the dollar street")
        #expect(HomeCurrencyStreets.title("HKD", lang: "en") == "Go to the HK dollar street")
    }

    // MARK: - 点了以后路由怎么动

    /// 从设置（掌柜那一栏）点过去：切到街区那一栏，推出日元街；设置还压在掌柜那一栏上，回得去。
    @Test func fromSettingsOnTheKeeperChannelItSwitchesToTheStreetAndPushesTheStreet() {
        let r = AppRouter(channel: .keeper)
        r.push(.settings)
        HomeCurrencyStreets.visit("JPY", router: r)
        #expect(r.channel == .street)
        #expect(r.path == [.street(currency: "JPY")])
        #expect(r.path(for: .keeper) == [.settings])
    }

    /// 街区那一栏原来压着的页不动：新的一页叠在它上面。
    @Test func pagesAlreadyOnTheStreetStackStayUnderneath() {
        let id = UUID()
        let r = AppRouter(channel: .street)
        r.push(.shop(id))
        r.go(.keeper)
        r.push(.settings)
        HomeCurrencyStreets.visit("JPY", router: r)
        #expect(r.channel == .street)
        #expect(r.path == [.shop(id), .street(currency: "JPY")])
        #expect(r.path(for: .keeper) == [.settings])
    }

    /// 最上面已经是这条街：只切过去，不再叠一页（连点两次也一样）。
    @Test func whenTheStreetIsAlreadyOnTopItOnlySwitchesChannel() {
        let r = AppRouter(channel: .street)
        r.push(.street(currency: "JPY"))
        r.go(.keeper)
        r.push(.settings)
        HomeCurrencyStreets.visit("JPY", router: r)
        #expect(r.channel == .street)
        #expect(r.path == [.street(currency: "JPY")])
        HomeCurrencyStreets.visit("JPY", router: r)
        #expect(r.path == [.street(currency: "JPY")])
    }

    /// 最上面是另一条街（美元街）：日元街叠上去（同掌柜去处条 D12 的走法）；这条街压在更下面时也照叠。
    @Test func anotherStreetOnTopDoesNotCountAsTheSameStreet() {
        let r = AppRouter(channel: .street)
        r.push(.street(currency: "USD"))
        HomeCurrencyStreets.visit("JPY", router: r)
        #expect(r.path == [.street(currency: "USD"), .street(currency: "JPY")])
        r.push(.shop(UUID()))
        HomeCurrencyStreets.visit("JPY", router: r)
        #expect(r.path.count == 4)
        #expect(r.path.last == .street(currency: "JPY"))
    }

    /// 币种码写成小写也认成同一条街。
    @Test func lowercaseCodeIsTheSameStreet() {
        let r = AppRouter(channel: .keeper)
        HomeCurrencyStreets.visit("jpy", router: r)
        #expect(r.path == [.street(currency: "JPY")])
        HomeCurrencyStreets.visit("JPY", router: r)
        #expect(r.path == [.street(currency: "JPY")])
    }

    /// 走的是掌柜去处条带人去日元街的同一条路：`go(.street)` + `push(.street(currency:))`（`AssistantPresenter.go`）。
    @Test func sameResultAsTheKeeperGoStrip() {
        let viaVisit = AppRouter(channel: .keeper)
        HomeCurrencyStreets.visit("JPY", router: viaVisit)
        let viaStrip = AppRouter(channel: .keeper)
        viaStrip.go(.street)
        viaStrip.push(.street(currency: "JPY"))
        #expect(viaVisit.channel == viaStrip.channel)
        #expect(viaVisit.path == viaStrip.path)
    }
}
