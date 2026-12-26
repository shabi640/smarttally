//
//  TransactionManager+Keeper.swift
//  finance · v7 掌柜（P1-E7）
//
//  掌柜「给这张小票贴贴纸 / 补保修 / 改一格」的写入口（COMMON：要加写入方法就在自己目录里写 extension）。
//  fix10（规格 §10 第 3 条）：先查后写 —— 金额要正、日子不能在今天之后、换的店要在且开着、贴纸照 `StickerEngine` 的规矩、
//  保修不早于买的那天；字段落法走 `patchReceipt` / `applySticker`（与手动界面同一组），保修默认 1 年（`StickerEngine.defaultWarrantyYears`）。
//  一次补丁一次 save；失败整趟 rollback（同 `TransactionManager` 里 `saveOrRollback` 的口径 —— 那个是 private，这里照抄一份）。
//  回执与事件由调用方（`KeeperEngine.apply`）记 / 发。
//

import Foundation
import SwiftData

/// 掌柜的补丁不写的原因（fix10：原来 `keeperApply` 直接赋值、一格都不查 —— 规格 §10 第 3 条）。
/// 确认弹层按「好」时抛出来，UI 说「没改成，账没动」（`KeeperConfirmModel.failureLine`）；一格不对整张都不写。
enum KeeperPatchRefusal: Error, Equatable {
    /// 金额不是正数（规格 `propose_receipt_edit`：`amount` 给正数，符号跟原来走）/ 坏值。
    case invalidAmount
    /// 日子在今天之后（或坏值）。
    case futureDate
    /// 换店：叫这个名字的店不存在。
    case unknownShop(String)
    /// 换店：那家店已经关了。
    case closedShop(String)
    /// 贴 / 撕这张贴纸不行（与手动界面 `StickerEngine.set / remove` 同一套规矩）。
    case sticker(Sticker, StickerEngine.Refusal)
    /// 保修到期日早于买的那天 / 坏值。
    case invalidWarrantyDate
}

extension TransactionManager {

    /// 把掌柜的补丁写到这一行。nil 的格不动；贴纸逐张开 / 关。
    /// fix10：先整张查一遍（`keeperCheck`），过了才写；字段落法改用手动界面同一组只改字段的函数
    /// （`patchReceipt` / `applySticker`：贴「线上」清坐标、「退款」只翻一次符号、「保」默认买的那天 + 1 年）。
    /// - Parameter now: 判「未来日子」用的此刻（`KeeperEngine` 传它自己的钟）。
    func keeperApply(_ patch: ReceiptPatch, to row: Transaction, now: Date = StreetClock.now()) throws {
        guard !SharedModelContainer.shared.isDegraded else { throw LedgerIntentError.databaseUnavailable }
        let shop = try keeperCheck(patch, for: row, now: now)
        do {
            try patchReceipt(row, amount: patch.amount, date: patch.date, note: patch.note.map { .some($0) },
                             category: shop?.name)
            for sticker in Sticker.allCases where patch.removeStickers.contains(sticker) && StickerEngine.has(sticker, row) {
                try applySticker(sticker, on: false, to: row)
            }
            for sticker in Sticker.allCases where patch.addStickers.contains(sticker) && !StickerEngine.has(sticker, row) {
                let until = sticker == .warranty
                    ? (patch.warrantyUntil ?? StickerEngine.defaultWarrantyUntil(boughtOn: row.date)) : nil
                try applySticker(sticker, on: true, to: row, warrantyUntil: until)
            }
            if let until = patch.warrantyUntil { row.warrantyUntil = until }
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
        LedgerAutoBackup.write(context: context)
    }

    /// 写之前整张查一遍（一个字段都不动）。换店时返回那家店（落库写它在库里的名字）。
    func keeperCheck(_ patch: ReceiptPatch, for row: Transaction, now: Date) throws -> TransactionCategory? {
        if let amount = patch.amount {
            guard amount.isFinite, amount > 0, amount < 1e12 else { throw KeeperPatchRefusal.invalidAmount }
        }
        if let date = patch.date {
            guard date.timeIntervalSinceReferenceDate.isFinite, date < KeeperFacts.endOfToday(now) else {
                throw KeeperPatchRefusal.futureDate
            }
        }
        var shop: TransactionCategory?
        if let name = patch.shopName {
            guard let found = ShopNaming.resolve(name, context: context) else { throw KeeperPatchRefusal.unknownShop(name) }
            guard !found.isClosed else { throw KeeperPatchRefusal.closedShop(found.name) }
            shop = found
        }
        for sticker in Sticker.allCases where patch.addStickers.contains(sticker) && !StickerEngine.has(sticker, row) {
            do {
                try StickerEngine.checkCanSet(sticker, row)
            } catch let refusal as StickerEngine.Refusal {
                throw KeeperPatchRefusal.sticker(sticker, refusal)
            }
        }
        if patch.removeStickers.contains(.claim), row.isClaim, row.settledAt != nil {
            throw KeeperPatchRefusal.sticker(.claim, .alreadySettled)
        }
        if let until = patch.warrantyUntil {
            let bought = StreetClock.startOfDay(patch.date ?? row.date)
            guard until.timeIntervalSinceReferenceDate.isFinite, until >= bought else {
                throw KeeperPatchRefusal.invalidWarrantyDate
            }
        }
        return shop
    }
}
