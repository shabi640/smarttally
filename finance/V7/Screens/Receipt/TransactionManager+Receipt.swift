//
//  TransactionManager+Receipt.swift
//  finance · v7 屏幕组 U2（进店与小票）
//
//  U2 写小票的三个口子（COMMON：要加写入方法就在自己目录写 `extension TransactionManager`，⛔ 不改本体）。
//  三个都**只改对象、不 save**：调用方（`ReceiptWriter`）改完发事件、最后交给 `HistoryEngine.record` 一次落库
//  （回执存不下去整趟 rollback —— 不留「改了却没有可撤销那一行」的半截账）。
//
//  为什么不用 1.0 的 `save(...)` / `updateTransaction(...)` / `updateCategory(...)`（读过再决定的，同 E3 / E6 的理由）：
//  · 它们每次自己 `context.save()` 再写 1.0 的自动备份，回执要和小票同生共死就做不成一次提交；
//  · `save` 收不了 v7 的 `source` / `isOnline`，`createdAt` 用的是 `Date()` 不是 `StreetClock.now()`（「补记」判据读 createdAt）；
//  · `updateTransaction` 是「按表单全量改写」，`updateCategory(rememberRule:)` 走 1.0 的 `upsertRule`（不记回执、不可撤销）——
//    v7 的规则一律走 `RulesEngine.set`（E5-NOTES ⑤-3）。
//  新小票的插入转调 E3 的 `insertBankRow`（同一套校验与归一：金额有限 / 非 0 / < 1e12、币种 trim + 大写、备注 trim、
//  `createdAt = StreetClock.now()`、⛔ 不建店行、不查规则），再补它没有的 `warrantyUntil`。
//

import Foundation
import SwiftData

extension TransactionManager {

    /// 付款写的那一张（只 insert）。`category`：店里的小票 = 店名；钱庄 = "Bank"；进账 = 来源键。
    @discardableResult
    func insertPaidReceipt(amount: Double, currency: String, merchant: String, date: Date, category: String,
                           note: String?, entryKind: LedgerEntryKind?, splitTag: String?, taxTag: String?,
                           isOnline: Bool, location: ReceiptLocation?, warrantyUntil: Date?, source: String,
                           now: Date = StreetClock.now()) throws -> Transaction {
        let keepLocation = !isOnline && location.map { RouteEngine.isValid(lat: $0.lat, lon: $0.lon) } == true
        let row = BankRow(amount: amount, currency: currency, merchant: merchant, date: date, category: category,
                          note: note, entryKind: entryKind, splitTag: splitTag, taxTag: taxTag, source: source,
                          isOnline: isOnline,
                          latitude: keepLocation ? location?.lat : nil,
                          longitude: keepLocation ? location?.lon : nil,
                          locationName: keepLocation ? location?.name : nil)
        let tx = try insertBankRow(row, now: now)
        if let warrantyUntil, warrantyUntil.timeIntervalSinceReferenceDate.isFinite { tx.warrantyUntil = warrantyUntil }
        return tx
    }

    /// 改一张小票的几格（只改）。nil = 不动；`note` / `photoFileName` 传 `.some(nil)` = 清空。金额的符号跟着原来的走（退款还是退款）。
    /// `photoFileName`（1.1，A6 的 PHOTO 一行）：只认一层文件名（`PhotoStore.isPlainFileName`），别的一律拒（备份可以手改，不让它指到容器外面去）。
    func patchReceipt(_ tx: Transaction, amount: Double? = nil, date: Date? = nil, note: String?? = nil,
                      category: String? = nil, photoFileName: String?? = nil) throws {
        guard !SharedModelContainer.shared.isDegraded else { throw LedgerIntentError.databaseUnavailable }
        if let amount {
            guard amount.isFinite, amount != 0, abs(amount) < 1e12 else { throw LedgerIntentError.invalidAmount }
            tx.amount = tx.amount < 0 ? -abs(amount) : abs(amount)
        }
        if let date {
            guard date.timeIntervalSinceReferenceDate.isFinite else { throw LedgerIntentError.invalidAmount }
            tx.date = date
        }
        if let note { tx.note = Self.normalizedNote(note) }
        if let photoFileName {
            if let name = photoFileName {
                guard PhotoStore.isPlainFileName(name) else { throw LedgerIntentError.emptyInput }
                tx.photoFileName = name
            } else {
                tx.photoFileName = nil
            }
        }
        if let category {
            let clean = category.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { throw LedgerIntentError.emptyInput }
            tx.category = clean
        }
    }

    /// 删一张小票（只 delete）。
    func removeReceipt(_ tx: Transaction) throws {
        guard !SharedModelContainer.shared.isDegraded else { throw LedgerIntentError.databaseUnavailable }
        context.delete(tx)
    }
}
