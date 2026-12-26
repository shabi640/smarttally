//
//  StreetShopRoutes.swift
//  finance · v7 屏幕组 U1（街区）—— 街上一块店面「点一下」和「长按」各去哪（纯函数，单测钉）
//
//  所有者 2026-12-05：题 301 B「都按推荐」—— 街区首页（A1）长按店面进这家店的店页（A17），点一下仍是进店记一笔（A2）；
//  题 330 A「照这样定」—— 别的币种的街（A29）不挂长按，只在 A1 挂。
//  · 点一下：钱庄（id `StreetHomeModel.bankShopID`）→ 20 借还（A19，`.bank(.ious)`）；其余所有店面（含房子、订阅，
//    它们只是 systemKey 为 home / sub 的普通店）→ 06 进店（A2，`.shopPay`）。
//  · 长按：除钱庄外每一块店面 → 12 / 13 一家店（A17，`.shop(id)`）；钱庄不挂（按住再松手照点一下走，A19）；
//    不是主街（别的币种的街、引导里的街）一律不挂。
//  视图（`StreetHome`）只管 `router.push` 和震一下；去哪在这里定。
//

import Foundation

enum StreetShopRoutes {

    /// 点一下一块店面去哪；id 不是钱庄、也不是一个 UUID（读不出是哪家店）→ nil。
    static func tap(shopID: String) -> STRoute? {
        if shopID == StreetHomeModel.bankShopID { return .bank(.ious) }
        guard let id = UUID(uuidString: shopID) else { return nil }
        return .shopPay(shopID: id, draft: nil)
    }

    /// 长按一块店面去哪；nil = 这一块不挂长按（钱庄、不在主街上、读不出是哪家店）。
    /// - Parameter onMainStreet: 看的是不是主币种那条街（`StreetHome.currency == nil`）；别的币种的街不挂。
    static func hold(shopID: String, onMainStreet: Bool) -> STRoute? {
        guard onMainStreet, shopID != StreetHomeModel.bankShopID, let id = UUID(uuidString: shopID) else { return nil }
        return .shop(id)
    }
}
