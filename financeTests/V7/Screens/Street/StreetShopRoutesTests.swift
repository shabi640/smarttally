//
//  StreetShopRoutesTests.swift
//  financeTests · v7 屏幕组 U1（街区）—— 街上一块店面点一下 / 长按各去哪（`StreetShopRoutes`，所有者 2026-12-05 题 301 B / 330 A）
//
//  钉：
//  ① 点一下的去处和原来一样：普通店（含房子、订阅）→ 06 进店 `.shopPay`，钱庄 → 20 借还 `.bank(.ious)`；
//  ② 长按：主街上除钱庄外每一块店面 → 12 / 13 一家店 `.shop(id)`；钱庄不挂（nil）；别的币种的街一块都不挂；
//  ③ 用稿图夹具读出来的真店面逐块过一遍（id 是不是 UUID 由数据定，不是手写的）。
//  长按手势本身（按满 0.5 秒、松手不再进店、横滑不被吃掉）归界面测试 `RulingsQ300UITests`。
//

import Testing
import Foundation
@testable import finance

@Suite(.v7Serial)
@MainActor
struct StreetShopRoutesTests {

    // MARK: - ① 点一下

    @Test func tapGoesToShopPayForOrdinaryShopsAndToTheBankForTheBank() {
        let id = UUID()
        #expect(StreetShopRoutes.tap(shopID: id.uuidString) == .shopPay(shopID: id, draft: nil))
        #expect(StreetShopRoutes.tap(shopID: StreetHomeModel.bankShopID) == .bank(.ious))
        #expect(StreetShopRoutes.tap(shopID: "not-a-shop") == nil)
    }

    // MARK: - ② 长按

    @Test func holdOnTheMainStreetOpensTheShopPage() {
        let id = UUID()
        #expect(StreetShopRoutes.hold(shopID: id.uuidString, onMainStreet: true) == .shop(id))
    }

    @Test func holdIsNotHungOnTheBank() {
        #expect(StreetShopRoutes.hold(shopID: StreetHomeModel.bankShopID, onMainStreet: true) == nil)
    }

    @Test func holdIsNotHungOnAnotherCurrencysStreet() {
        let id = UUID()
        #expect(StreetShopRoutes.hold(shopID: id.uuidString, onMainStreet: false) == nil)
        #expect(StreetShopRoutes.hold(shopID: StreetHomeModel.bankShopID, onMainStreet: false) == nil)
    }

    @Test func holdIgnoresAnIDThatIsNotAShop() {
        #expect(StreetShopRoutes.hold(shopID: "not-a-shop", onMainStreet: true) == nil)
    }

    // MARK: - ③ 夹具里的真店面

    @Test func everyShopFrontOnTheFixtureStreetGoesWhereItShould() throws {
        let w = try StreetWorld()
        defer { w.tearDown() }
        let m = w.home()
        #expect(m.shops.count > 2)
        let bank = try #require(m.shops.last)
        #expect(bank.id == StreetHomeModel.bankShopID)
        for shop in m.shops {
            if shop.id == StreetHomeModel.bankShopID {
                #expect(StreetShopRoutes.tap(shopID: shop.id) == .bank(.ious))
                #expect(StreetShopRoutes.hold(shopID: shop.id, onMainStreet: true) == nil)
            } else {
                let uuid = try #require(UUID(uuidString: shop.id))
                #expect(StreetShopRoutes.tap(shopID: shop.id) == .shopPay(shopID: uuid, draft: nil))
                #expect(StreetShopRoutes.hold(shopID: shop.id, onMainStreet: true) == .shop(uuid))
                #expect(StreetShopRoutes.hold(shopID: shop.id, onMainStreet: false) == nil)
            }
        }
        // 房子、订阅只是 systemKey 为 home / sub 的普通店：照样挂
        for name in ["房子", "订阅"] {
            let shop = try w.shop(m, name)
            #expect(StreetShopRoutes.hold(shopID: shop.id, onMainStreet: true) != nil)
        }
    }

    @Test func theOtherCurrencysStreetHangsNoHoldOnAnyShop() throws {
        let w = try StreetWorld()
        defer { w.tearDown() }
        let yen = w.home(currency: "JPY")
        for shop in yen.shops {
            #expect(StreetShopRoutes.hold(shopID: shop.id, onMainStreet: false) == nil)
        }
    }
}
