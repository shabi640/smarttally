//
//  ShopsEngine+Identity.swift
//  finance · v7 引擎 E2（电力 · 街 · 店）
//
//  店的身份（UUID）。契约里所有 `shopID: UUID`（`PowerEngine.shopStatus(shopID:)`、`ShopsEngine.reorder(_ ids:)`、
//  `STRoute.shop(UUID)`、`STSheet.limit(shopID:)`、`ReceiptDraft.shopID` …）都指它。
//
//  ⚠️ `TransactionCategory` 这张表**没有 id 列**（店按 `name` 唯一；1.0 起如此，C1 只给 `CategoryRule` 补了 id）。
//  在总控给它加 `var id: UUID = UUID()` 之前（已写进 E2-NOTES「需要总控合并的共享改动」），身份按下面派生：
//  · 默认店：由 `systemKey` 派生 —— 改名不变（systemKey 保留）、合并 / 关店不变；
//  · 用户开的店（及其他没有 systemKey 的行）：由 `createdAt`（毫秒）派生 —— 改名不变；撤销回来的行
//    （`CategorySnapshot` 原样带回 createdAt）身份也不变。`ShopsEngine.create` 保证新店的 createdAt 不与别的店撞。
//  加了 id 列之后只改 `shopID` 这一个属性。
//

import Foundation
import CryptoKit
import SwiftData

extension TransactionCategory {
    /// 这家店的身份 = 表里的 `id` 列（总控 2026-11-09 给 `TransactionCategory` 加了 id；文件头说的派生法只留作历史）。
    var shopID: UUID { id }
}

extension ShopsEngine {

    /// 派生身份：SHA-256(种子) 的前 16 字节，按 RFC 4122 置版本位（5）与变体位。
    static func derivedShopID(systemKey: String?, createdAt: Date) -> UUID {
        let seed: String
        if let key = systemKey, !key.isEmpty {
            seed = "paylog.v7.shop.system." + key
        } else {
            let millis = Int64((createdAt.timeIntervalSinceReferenceDate * 1000).rounded())
            seed = "paylog.v7.shop.user." + String(millis)
        }
        var b = Array(SHA256.hash(data: Data(seed.utf8)).prefix(16))
        b[6] = (b[6] & 0x0F) | 0x50
        b[8] = (b[8] & 0x3F) | 0x80
        return UUID(uuid: (b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7],
                           b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15]))
    }

    /// 按身份找店（关掉的店也找得到）。
    static func shop(id: UUID, context: ModelContext) -> TransactionCategory? {
        allShops(context: context).first { $0.shopID == id }
    }

    /// 让一家店的 createdAt 不与别的店撞（撞了身份就重了）：撞一次往后挪 1 毫秒。
    static func makeIdentityUnique(_ shop: TransactionCategory, among others: [TransactionCategory]) {
        // 身份已是独立的 id 列，随机 UUID 不会撞；留着这个函数只为调用点不改，直接返回。
        return
        guard shop.systemKey == nil else { return }
        let taken = Set(others.filter { $0 !== shop }.map(\.shopID))
        var guardCount = 0
        while taken.contains(shop.shopID), guardCount < 10_000 {
            shop.createdAt = shop.createdAt.addingTimeInterval(0.001)
            guardCount += 1
        }
    }
}
