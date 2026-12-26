//
//  VaultGoal.swift
//  finance · v7 数据层（P0-C1，契约 §1.3）
//
//  金库目标。存 / 取 = `Transaction(entryKind: savingsDeposit, vaultGoalID:, amount 正存负取)`，
//  「存了多少」由那些行求和得出（VaultEngine，E3），⛔ 不在这张表里另存一份余额。
//

import Foundation
import SwiftData

@Model
final class VaultGoal {
    var id: UUID
    var name: String
    var target: Double
    var currencyCode: String
    /// 什么时候前；nil = 不急。
    var deadline: Date?
    /// 发工资后自动存多少；nil = 不自动存。
    var autoSaveAmount: Double?
    var sortOrder: Int
    var createdAt: Date
    var completedAt: Date?
    var archivedAt: Date?

    init(id: UUID = UUID(),
         name: String,
         target: Double,
         currencyCode: String,
         deadline: Date? = nil,
         autoSaveAmount: Double? = nil,
         sortOrder: Int = 0,
         createdAt: Date = StreetClock.now(),
         completedAt: Date? = nil,
         archivedAt: Date? = nil) {
        self.id = id
        self.name = name
        self.target = target
        self.currencyCode = currencyCode
        self.deadline = deadline
        self.autoSaveAmount = autoSaveAmount
        self.sortOrder = sortOrder
        self.createdAt = createdAt
        self.completedAt = completedAt
        self.archivedAt = archivedAt
    }
}
