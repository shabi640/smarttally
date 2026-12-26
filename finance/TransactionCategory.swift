//
//  TransactionCategory.swift
//  finance
//
//  Created by Mingzhou Li on 02/12/2025.
//

// 文件名: TransactionCategory.swift
//
// v7 起这张表就是**街上的店**（契约 §1.2）。
// ⚠️ 这个文件同时编进 PayLogWidgetExtension（pbxproj 的同步组例外表），
//    所以这里⛔ 不许引用只在主 App 里的类型（StreetClock、ShopNaming…）——
//    时间默认值用 `.now`，主 App 的写入口（`TransactionManager` / `ShopsEngine`）显式传 `StreetClock.now()`。
import Foundation
import SwiftData

@Model
final class TransactionCategory {
    /// 店的身份（总控 2026-11-09 补）：契约里所有 `shopID: UUID` 都指它；改名 / 合并 / 关店 / 撤销都不变。
    var id: UUID = UUID()
    /// 店名。默认店存英文规范名（"Food" "Coffee" … 与 `systemKey` 一一对应，见 `DefaultShops`）；
    /// 用户开的店 = 用户写的名字。`Transaction.category` 存的就是它。
    @Attribute(.unique) var name: String

    // MARK: - v7（StreetSchemaV1，契约 §1.2）—— 纯加法、全部带默认值

    /// 默认店的键：eat coffee daily go buy play home sub other；用户开的店为 nil。
    var systemKey: String? = nil
    /// ST 图标目录里的名字（契约 §2.4）。
    var iconName: String = "unfiled"
    /// 街上的顺序（升序）。
    var sortOrder: Int = 0
    /// 关店：招牌收起，小票不删。
    var isClosed: Bool = false
    var closedAt: Date? = nil
    /// 按店额度（主币种），nil = 没定。
    var monthlyLimit: Double? = nil
    var isUserCreated: Bool = false
    var createdAt: Date = Date.now

    init(id: UUID = UUID(),
         name: String,
         systemKey: String? = nil,
         iconName: String = "unfiled",
         sortOrder: Int = 0,
         isClosed: Bool = false,
         closedAt: Date? = nil,
         monthlyLimit: Double? = nil,
         isUserCreated: Bool = false,
         createdAt: Date = .now) {
        self.id = id
        self.name = name
        self.systemKey = systemKey
        self.iconName = iconName
        self.sortOrder = sortOrder
        self.isClosed = isClosed
        self.closedAt = closedAt
        self.monthlyLimit = monthlyLimit
        self.isUserCreated = isUserCreated
        self.createdAt = createdAt
    }
}
