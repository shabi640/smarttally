//
//  OwedShareReceipt.swift
//  finance · v7 第三轮 · 单元 S3 —— 别人付的 AA 的小票：印两段（稿图 113 打出来的那张 / 119 小票页顶上那张，UI-SPEC §3.20）
//
//  | | 我付的（19，三段） | 别人付的（113，两段） |
//  |---|---|---|
//  | 第一段 | Nando's · 一共 £96 | Nando's〔我的那份〕· £24 · 小字「吃饭 · 和同事 · 一共 £96，小李付的」 |
//  | 第二段 | 我的那份 £24 | 欠条 ×1〔钱庄〕〔我欠〕· 我欠小李 · 还没还 · £24 |
//  | 底下那行 | PAID £96.00 | LOGGED · 钱还没出去 £24.00 |
//  这一下记了两样（店里一张、钱庄一张欠条），小票照实印这两样；两行是同一笔钱的两面，底下那行印我的那份，不相加；
//  钱还没从我这儿出去，不印 PAID；没写一共就不印「一共 £96，」那半句；没有的东西不印（没有「别人欠我 +£0」）。
//  字全在这里拼（纯读），`PrintedReceiptOverlay`（113）与 `ReceiptPage`（119）各取要的那几样。
//

import Foundation
import SwiftData

@MainActor
struct OwedShareReceiptFace {

    static let mineRowID = "owed-mine"
    static let iouRowID = "owed-iou"

    /// 两行：我的那份、欠条 ×1。
    let rows: [STReceiptRowModel]
    /// 底下那行：「LOGGED · 钱还没出去」£24.00（欠条还过钱之后只印 LOGGED）。
    let total: (String, String)
    /// 113 底下两行小字：「吃饭铺本月 +£24 · 电力扣这个 │ 钱庄 · 我欠别人 +£24」「两行是同一笔 £24，不相加 │ 还小李时不再算花掉」。
    let printedMeta: [(String, String)]
    /// 119 页脚左边：「GBP · 线下 · AA 4 人」（没写一共：「GBP · 线下 · AA」）。
    let pageMetaLeft: String
    /// 欠条那一行点了去哪张欠条（96）。
    let debtID: UUID

    init(share: OwedShare, context: ModelContext, lang: String = AppLanguage.current) {
        let tx = share.receipt
        let cur = share.currency
        let payer = share.payer
        let mine = ReceiptFormat.trimmed(share.mine, cur)
        debtID = share.debt.id

        // 第一段的小字：店 · 备注 · 一共 £96，小李付的（没写一共只印「小李付的」）。
        let paid: String
        if let facts = share.facts {
            let total = ReceiptFormat.trimmed(facts.total, cur)
            paid = L("一共 \(total)，\(payer)付的", "\(total) in all · \(payer) paid", lang)
        } else {
            paid = L("\(payer)付的", "\(payer) paid", lang)
        }
        // 第二段的小字：我欠小李 · 还没还 / 还了 £10 / 还清了。
        let state: String
        if share.settled {
            state = L("还清了", "settled", lang)                    // 新稿 139（英文 i18n-en-7.js「I owe Li · settled」）
        } else if share.repaid > 0 {
            let r = ReceiptFormat.trimmed(share.repaid, cur)
            state = L("还了 \(r)", "repaid \(r)", lang)              // 新稿 138（英文同 IOU 那一行「repaid £10」）
        } else {
            state = L("还没还", "not repaid yet", lang)
        }
        rows = [
            STReceiptRowModel(id: Self.mineRowID, tm: ReceiptFormat.hm(tx.date), n: tx.merchant,
                              s: ReceiptCopy.rowSub(shopCanonical: tx.category, note: tx.note, extra: [paid], lang: lang),
                              amount: ReceiptFormat.plain(share.mine, cur), tag: L("我的那份", "My share", lang)),
            STReceiptRowModel(id: Self.iouRowID, tm: "", n: L("欠条 ×1", "IOU ×1", lang),
                              s: L("我欠\(payer) · \(state)", "I owe \(payer) · \(state)", lang),
                              amount: ReceiptFormat.plain(share.owed, cur), tag: L("钱庄", "Bank", lang), dir: .iOwe),
        ]
        let untouched = share.untouched
        total = (untouched ? L("LOGGED · 钱还没出去", "LOGGED · NOT PAID", lang) : "LOGGED", ReceiptFormat.exact(share.mine, cur))

        let shopLabel = ReceiptCopy.shopLabel(canonical: tx.category, lang: lang)
        let shopName = ReceiptCopy.shopName(canonical: tx.category, lang: lang)
        let inPower = ReceiptRules.countsInPower(tx, status: PowerEngine.status(context: context))
        let owed = ReceiptFormat.trimmed(share.owed, cur)
        let left = inPower ? L("\(shopLabel)本月 +\(mine) · 电力扣这个", "\(shopName) +\(mine) · off power", lang)
                           : L("\(shopLabel)本月 +\(mine)", "\(shopName) +\(mine)", lang)
        printedMeta = [(left, L("钱庄 · 我欠别人 +\(owed)", "Bank · I owe +\(owed)", lang)),
                       (L("两行是同一笔 \(mine)，不相加", "Same \(mine) twice: don't add", lang),
                        L("还\(payer)时不再算花掉", "Repaying \(payer) isn't spending", lang))]

        var parts = [cur]
        if let card = tx.cardName, !card.trimmingCharacters(in: .whitespaces).isEmpty { parts.append(L("卡", "card", lang)) }
        parts.append(tx.isOnline ? L("线上", "online", lang) : L("线下", "in person", lang))
        parts.append(share.facts.map { L("AA \($0.people) 人", "split \($0.people)", lang) } ?? L("AA", "split", lang))
        pageMetaLeft = parts.joined(separator: " · ")
    }
}
