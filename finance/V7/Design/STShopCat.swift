//
//  STShopCat.swift
//  v7 设计层 · 稿图里的店（kit.js CAT）
//
//  分类 → 店（固定一小套；商家写在小票上，不按商家开店）。只给设计层的组件和画廊用：
//  真实的店是 TransactionCategory 数据行（契约 §1.2：systemKey / iconName），屏幕组用那边的名字和图标名
//  调组件的「icon + name」初始化；这里的枚举只是稿图示例数据的简写。
//

import Foundation

enum STShopCat: String, CaseIterable, Hashable, Sendable {
    case eat, coffee, daily, go, buy, play, home, sub, other, bank, gym

    /// STIcon 名（kit.js CAT[cat][0]）
    var icon: String {
        switch self {
        case .eat: return "dining"
        case .coffee: return "cup"
        case .daily: return "groceries"
        case .go: return "transport"
        case .buy: return "shopping"
        case .play: return "entertainment"
        case .home: return "bills"
        case .sub: return "subscriptions"
        case .other: return "unfiled"
        case .bank: return "swap"
        case .gym: return "gym"
        }
    }

    /// 店名（kit.js CAT[cat][1]；英文按 UI-SPEC §12.1）
    func name(english: Bool) -> String {
        switch self {
        case .eat: return english ? "Food" : "吃饭"
        case .coffee: return english ? "Coffee" : "咖啡"
        case .daily: return english ? "Grocery" : "日用"
        case .go: return english ? "Travel" : "出行"
        case .buy: return english ? "Shopping" : "买买"
        case .play: return english ? "Fun" : "玩乐"
        case .home: return english ? "Home" : "房子"
        case .sub: return english ? "Subs" : "订阅"
        case .other: return english ? "Other" : "其他"
        case .bank: return english ? "Bank" : "钱庄"
        case .gym: return english ? "Gym" : "健身"
        }
    }
}
