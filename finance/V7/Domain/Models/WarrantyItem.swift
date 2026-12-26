//
//  WarrantyItem.swift
//  finance · v7 数据层（P0-C1，契约 §1.3）
//
//  保修柜里的一件（67 / 68 屏）。贴了「保」的小票生成一件（`transactionID` 指回小票），没小票的旧东西手登（nil）。
//

import Foundation
import SwiftData

@Model
final class WarrantyItem {
    var id: UUID
    var name: String
    var boughtOn: Date
    var until: Date
    var serialNumber: String?
    /// `Documents/Photos/<uuid>.jpg`（发票照片）。
    var photoFileName: String?
    /// 来源小票；手登的为 nil。
    var transactionID: UUID?
    var shopName: String?
    var price: Double?
    var currencyCode: String?
    /// 到期前一个月提醒的时刻。
    var remindAt: Date?
    /// 过保收起。
    var archivedAt: Date?
    var createdAt: Date

    init(id: UUID = UUID(),
         name: String,
         boughtOn: Date,
         until: Date,
         serialNumber: String? = nil,
         photoFileName: String? = nil,
         transactionID: UUID? = nil,
         shopName: String? = nil,
         price: Double? = nil,
         currencyCode: String? = nil,
         remindAt: Date? = nil,
         archivedAt: Date? = nil,
         createdAt: Date = StreetClock.now()) {
        self.id = id
        self.name = name
        self.boughtOn = boughtOn
        self.until = until
        self.serialNumber = serialNumber
        self.photoFileName = photoFileName
        self.transactionID = transactionID
        self.shopName = shopName
        self.price = price
        self.currencyCode = currencyCode
        self.remindAt = remindAt
        self.archivedAt = archivedAt
        self.createdAt = createdAt
    }
}
