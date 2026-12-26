//
//  RouteEngineTests.swift
//  financeTests · v7 引擎 E6：今天的路线（按时间排、站名、线上另算、大圆距离）+ Apple Pay 快捷指令的坐标判定。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial)
@MainActor
struct RouteEngineTests {

    // MARK: - 夹具：26 屏

    @Test func fixtureRouteMatchesScreen26() throws {
        let (container, ctx) = try E6Test.fixture()
        _ = container
        try MockupFixture.seedAfterKeeperEntry(context: ctx, lang: "zh-Hans")
        let summary = RouteEngine.summary(dayKey: "2026-11-24", context: ctx)
        #expect(summary.stops.map(\.label) == ["星巴克 · Soho", "Tesco", "Oxford Circus 站", "星巴克 · Holborn"])
        #expect(summary.stops.map(\.receiptID) == [MockupFixture.IDs.todayStarbucks, MockupFixture.IDs.todayTesco,
                                                   MockupFixture.IDs.todayTfL, MockupFixture.IDs.afterStarbucks])
        #expect(summary.stops.allSatisfy { !$0.isOnline })
        #expect(summary.distanceKm == 3.1)
        #expect(summary.legsKm == [0, 1.2, 0.6, 1.3])
        #expect(summary.onlineCount == 0)
        #expect(summary.firstAt == E6Test.date(2026, 11, 24, 8, 12))
        #expect(summary.lastAt == E6Test.date(2026, 11, 24, 14, 3))
    }

    @Test func yesterdayOnlineReceiptsCountedApart() throws {
        let (container, ctx) = try E6Test.fixture()
        _ = container
        let stops = RouteEngine.stops(dayKey: "2026-11-23", context: ctx)
        #expect(stops.map(\.receiptID) == [MockupFixture.IDs.yesterdayNandos])
        #expect(stops.first?.label == "Nando's · Soho")
        #expect(RouteEngine.onlineReceipts(dayKey: "2026-11-23", context: ctx).map(\.id) == [MockupFixture.IDs.yesterdayAmazon])
        #expect(RouteEngine.stops(dayKey: "not-a-day", context: ctx).isEmpty)
    }

    // MARK: - 排序 / 过滤 / 站名

    @Test func stopsSortByTimeAndSkipOnlineAndBadCoordinates() throws {
        let (container, ctx) = try E6Test.store()
        _ = container
        let day = E6Test.date(2026, 6, 1, 0, 0)
        let late = try E6Test.receipt(ctx, merchant: "Late", date: E6Test.date(2026, 6, 1, 18, 0), lat: 51.50, lon: -0.12)
        let early = try E6Test.receipt(ctx, merchant: "Early", date: E6Test.date(2026, 6, 1, 8, 0), lat: 51.51, lon: -0.13,
                                       place: "  ")
        try E6Test.receipt(ctx, merchant: "Online", date: E6Test.date(2026, 6, 1, 9, 0), lat: 51.52, lon: -0.14, online: true)
        try E6Test.receipt(ctx, merchant: "Bad", date: E6Test.date(2026, 6, 1, 10, 0), lat: 200, lon: -0.14)
        try E6Test.receipt(ctx, merchant: "NoCoords", date: E6Test.date(2026, 6, 1, 11, 0))
        try E6Test.receipt(ctx, merchant: "OtherDay", date: E6Test.date(2026, 6, 2, 8, 0), lat: 51.5, lon: -0.1)
        let stops = RouteEngine.stops(dayKey: StreetClock.dayKey(day), context: ctx)
        #expect(stops.map(\.receiptID) == [early.id, late.id])
        #expect(stops.map(\.label) == ["Early", "Late"])   // 空白地名退回商户名
        #expect(RouteEngine.onlineCount(dayKey: StreetClock.dayKey(day), context: ctx) == 1)
        #expect(RouteEngine.stop(of: late)?.receiptID == late.id)
    }

    // MARK: - 距离

    @Test func greatCircleAgainstKnownValues() {
        // 赤道上经度差 1° = R × π / 180（haversine 在这里没有近似误差）
        let oneDegree = RouteEngine.greatCircleKm(lat1: 0, lon1: 0, lat2: 0, lon2: 1)
        #expect(abs(oneDegree - RouteEngine.earthRadiusKm * .pi / 180) < 1e-9)
        // 伦敦（51.5074, −0.1278）→ 巴黎（48.8566, 2.3522）：本机 python 用同一公式同一半径算得 343.5565 km
        let londonParis = RouteEngine.greatCircleKm(lat1: 51.5074, lon1: -0.1278, lat2: 48.8566, lon2: 2.3522)
        #expect(abs(londonParis - 343.5565) < 0.001)
        // 对称、同点为 0
        #expect(abs(RouteEngine.greatCircleKm(lat1: 48.8566, lon1: 2.3522, lat2: 51.5074, lon2: -0.1278) - londonParis) < 1e-9)
        #expect(RouteEngine.greatCircleKm(lat1: 51.5, lon1: -0.1, lat2: 51.5, lon2: -0.1) == 0)
        // 少于两站 = 0
        let one = STRouteStop(receiptID: UUID(), lat: 51.5, lon: -0.1, label: "x", isOnline: false, time: .now)
        #expect(RouteEngine.distanceKm([]) == 0)
        #expect(RouteEngine.distanceKm([one]) == 0)
        #expect(RouteEngine.legsKm([one]) == [0])
    }

    // MARK: - Apple Pay 快捷指令带来的坐标（intent 的判定抽成纯函数测）

    @Test func walletIntentDropsLocationWhenSettingIsOff() {
        let off = LogWalletTransactionIntent.receiptLocation(latitude: 51.5137, longitude: -0.1337,
                                                            name: "Starbucks", thoroughfare: "Old Compton St",
                                                            locationOnReceipts: false)
        #expect(off == nil)
        let on = LogWalletTransactionIntent.receiptLocation(latitude: 51.5137, longitude: -0.1337,
                                                           name: "Starbucks", thoroughfare: "Old Compton St",
                                                           locationOnReceipts: true)
        #expect(on?.lat == 51.5137)
        #expect(on?.lon == -0.1337)
        #expect(on?.name == "Starbucks")
    }

    @Test func walletIntentNameFallsBackToThoroughfareAndRejectsBadCoordinates() {
        let street = LogWalletTransactionIntent.receiptLocation(latitude: 51.5, longitude: -0.1, name: "  ",
                                                               thoroughfare: " Oxford St ", locationOnReceipts: true)
        #expect(street?.name == "Oxford St")
        let bare = LogWalletTransactionIntent.receiptLocation(latitude: 51.5, longitude: -0.1, name: nil,
                                                             thoroughfare: nil, locationOnReceipts: true)
        #expect(bare != nil)
        #expect(bare?.name == nil)
        for (lat, lon) in [(91.0, 0.0), (0.0, 181.0), (Double.nan, 0.0), (0.0, Double.infinity)] {
            #expect(LogWalletTransactionIntent.receiptLocation(latitude: lat, longitude: lon, name: "x",
                                                              thoroughfare: nil, locationOnReceipts: true) == nil)
        }
    }

    @Test func walletIntentPlacemarkOverloadWithoutAPlacemark() {
        // 自动化里没接「获取当前位置」= 参数是 nil：什么都不存。
        // （iOS 27 SDK 里造不出一个带坐标的 CLPlacemark：`init(location:name:postalAddress:)` 不对外、MKPlacemark 已废弃；
        //   带坐标的那一支就是上面的标量版，这里只钉 nil。）
        #expect(LogWalletTransactionIntent.receiptLocation(from: nil, locationOnReceipts: true) == nil)
        #expect(LogWalletTransactionIntent.receiptLocation(from: nil, locationOnReceipts: false) == nil)
    }

    /// 草稿里的坐标经 `saveAndFinish` 落进那一行的三格（intent 的 perform 走的就是这条）。
    @Test func draftLocationLandsOnTheReceipt() throws {
        let (container, ctx) = try E6Test.store()
        _ = container
        var draft = try LogWalletTransactionIntent.makeDraft(amount: "£4.60", merchant: "Starbucks", card: nil,
                                                             date: E6Test.date(2026, 11, 24, 8, 12), currency: nil,
                                                             homeCurrency: "GBP")
        draft.location = LogWalletTransactionIntent.receiptLocation(latitude: 51.5137, longitude: -0.1337,
                                                                   name: "Starbucks · Soho", thoroughfare: nil,
                                                                   locationOnReceipts: true)
        let saved = try TransactionSharedLogic.saveAndFinish(draft: draft, rule: .none, context: ctx,
                                                             isAutoRecord: true, categoryIsExplicit: false)
        #expect(saved.transaction.latitude == 51.5137)
        #expect(saved.transaction.longitude == -0.1337)
        #expect(saved.transaction.locationName == "Starbucks · Soho")
        #expect(RouteEngine.stops(dayKey: saved.transaction.dayKey, context: ctx).count == 1)

        var dropped = try LogWalletTransactionIntent.makeDraft(amount: "£6.70", merchant: "TfL", card: nil,
                                                               date: E6Test.date(2026, 11, 24, 13, 30), currency: nil,
                                                               homeCurrency: "GBP")
        dropped.location = LogWalletTransactionIntent.receiptLocation(latitude: 51.5152, longitude: -0.1418,
                                                                     name: "Oxford Circus", thoroughfare: nil,
                                                                     locationOnReceipts: false)
        let plain = try TransactionSharedLogic.saveAndFinish(draft: dropped, rule: .none, context: ctx,
                                                             isAutoRecord: true, categoryIsExplicit: false)
        #expect(plain.transaction.latitude == nil)
        #expect(plain.transaction.locationName == nil)
    }
}
