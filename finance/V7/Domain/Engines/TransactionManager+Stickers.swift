//
//  TransactionManager+Stickers.swift
//  finance · v7 引擎（P1-E6：贴纸）
//
//  贴纸改小票字段的唯一一处（扩 TransactionManager，⛔ 不改它的本体）。
//
//  为什么不直接用 1.0 的 `setTaxTag` / `setSplitTag` / `setWarranty`（读过再决定的）：
//  那三个每次自己 `saveOrRollback()` 再写 1.0 的自动备份 —— 贴纸要和回执（`HistoryEngine.record`）**一次**落库，
//  改了字段先存、回执再存就是两次提交：回执存不下去时小票上已经多了一张贴纸、却没有可撤销的那一行。
//  ⇒ 这里**只改字段、不 save**，StickerEngine 改完交给 `HistoryEngine.record` 一起存（失败整趟 rollback）。
//  字段口径逐条照 1.0：税 = `Transaction.taxRelevantTag`、AA = `Transaction.sharedSplitTag`、保修日期坏值（NaN / ∞）折成 nil。
//  降级容器（内存库兜底）拒写，同 1.0 写入口。
//

import Foundation
import SwiftData

extension TransactionManager {

    /// 把一张贴纸贴上 / 撕掉（只改字段、不 save；可不可以贴由 StickerEngine 先判）。
    /// - Parameter warrantyUntil: 只对「保」有用：贴上时写进 `warrantyUntil` 的日子。
    func applySticker(_ sticker: Sticker, on: Bool, to tx: Transaction, warrantyUntil: Date? = nil) throws {
        guard !SharedModelContainer.shared.isDegraded else { throw LedgerIntentError.databaseUnavailable }
        switch sticker {
        case .tax:
            tx.taxTag = on ? Transaction.taxRelevantTag : nil
            // 撕掉「税」：报税备注一起清（R3）—— 它只在鞋盒 / 会计导出里有用，留着就是一格谁也看不见、改不了的字。
            // 撤销那条回执时整行快照（含 taxNote）回来。
            if !on { tx.taxNote = nil }
        case .warranty:
            tx.warrantyUntil = on ? warrantyUntil.flatMap { $0.timeIntervalSinceReferenceDate.isFinite ? $0 : nil } : nil
        case .online:
            tx.isOnline = on
            // 线上的不存位置（UI-SPEC §3.11「线上的标『线上』，不存位置」）：坐标和地名一起清。撕掉「线上」坐标回不来（撤销那条回执才回来）。
            if on {
                tx.latitude = nil
                tx.longitude = nil
                tx.locationName = nil
            }
        case .aa:
            tx.splitTag = on ? Transaction.sharedSplitTag : nil
        case .claim:
            tx.entryKind = on ? LedgerEntryKind.reimbursable.rawValue : nil
        case .refund:
            // 退款 = 金额为负（全仓「负数 = 回来的钱」）：贴上 / 撕掉都是翻一次符号，金额的绝对值不动。
            if (on && tx.amount > 0) || (!on && tx.amount < 0) { tx.amount = -tx.amount }
        }
    }

    /// 改报税备注（`Transaction.taxNote`：64 屏 REASON、65 屏每行的小字；R3 起不再写小票备注 `note`）。
    /// 只改字段、不 save；归一同 `note`（trim、空串折 nil）。
    func applyTaxNote(_ text: String?, to tx: Transaction) throws {
        guard !SharedModelContainer.shared.isDegraded else { throw LedgerIntentError.databaseUnavailable }
        tx.taxNote = Self.normalizedNote(text)
    }
}
