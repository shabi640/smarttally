//
//  Transaction+V7.swift
//  finance · v7 数据层（P0-C1）
//
//  小票的派生属性（契约 §1.2），**不落库**。判据只在这里写一次，屏幕与引擎一律读它们。
//

import Foundation

extension Transaction {

    /// 退款 / 回来的钱：金额为负（全仓「负数 = 回来的钱」那条约定）。
    /// ⚠️ 只看符号：进账（`income`）、借还的回款行也是负数 —— 要「店里的退款」请再看 `kind == nil`。
    var isRefund: Bool { amount < 0 }

    /// 补记：记账那天（`createdAt`）比小票日期（`date`）晚 ⇒ 小票标「补记」（14 屏）。
    /// 按 `StreetClock.calendar` 的「天」比，不按秒比（当天下午补早上的不算补记）。
    var isLateEntry: Bool {
        StreetClock.startOfDay(createdAt) > StreetClock.startOfDay(date)
    }

    /// AA：共享标是「共享」那一组（`Transaction.sharedSplitTag`）。
    var isAA: Bool { splitTag == Transaction.sharedSplitTag }

    /// 贴了「税」：进鞋盒（65 屏）。
    var isTax: Bool { taxTag == Transaction.taxRelevantTag }

    /// 报销：垫付待报销那一档（48 屏）。
    var isClaim: Bool { LedgerEntryKind(rawValue: entryKind ?? "") == .reimbursable }

    /// 资金流动档位。nil = 普通消费 / 退款（或库里有一个不认识的串 —— 那种行照样在场，见 `LedgerEntryKind.counts`）。
    var kind: LedgerEntryKind? {
        guard let raw = entryKind else { return nil }
        return LedgerEntryKind(rawValue: raw)
    }

    /// 小票落在哪一天（本地日历）："2026-11-24"。
    var dayKey: String { StreetClock.dayKey(date) }
}

/// `Transaction.source` 的合法取值（契约 §1.2）。只是常量，不做校验 —— 不认识的串原样保住。
enum ReceiptSource {
    static let manual = "manual"
    static let keeper = "keeper"
    static let shortcut = "shortcut"
    static let ocr = "ocr"
    static let bill = "bill"
    static let autoSave = "autoSave"
    static let settlement = "settlement"
    static let all: [String] = [manual, keeper, shortcut, ocr, bill, autoSave, settlement]
}
