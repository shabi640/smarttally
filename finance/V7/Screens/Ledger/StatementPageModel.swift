//
//  StatementPageModel.swift
//  finance · v7 屏幕组 U4（11 月结单：取数）
//
//  已打的那一张用 `StatementEngine.statement`；没打的（本期进行中、或从 51 屏点了一根没有月结单的柱）用 `StatementEngine.preview`
//  （不落库、不发章）。「上一张」= 同一币种、期末不晚于这一张期首的那张里最新的（架上新的在前）。
//  长小票每行那一句、黑块的字都在 `StatementLogic`（纯函数）。
//

import Foundation
import SwiftData

struct StatementPageModel {
    var periodKey: String
    var currency: String
    var label: String
    var live: Bool
    var blockKey: String
    var sealTag: String
    var itemTag: String?
    var big: String
    var side: String
    var capL: String?
    var capR: String?
    var receiptHead: String
    var receiptHeadR: String
    var rows: [STReceiptRowModel]
    /// 行 id → 那一行的店（库里的名字，取第一家）
    var rowShops: [String: String]
    var total: String
    var stamp: String?
    var stamp2: String?
    var keeper: String
    var previous: (key: String, label: String)?

    @MainActor
    static func load(periodKey: String, currency: String, context: ModelContext,
                     now: Date = StreetClock.now(), billingDay: Int = StreetSettings.billingDay,
                     lang: String = AppLanguage.current) -> StatementPageModel {
        let code = LedgerReceipt.code(currency)
        var env = PeriodEngine.Env.current
        env.now = now
        env.billingDay = billingDay
        let stored = StatementEngine.statement(periodKey: periodKey, currency: code, context: context)
        let s = stored ?? StatementEngine.preview(periodKey: periodKey, currency: code, env: env, context: context)
        let live = stored == nil
        let label = PeriodEngine.label(s.periodKey, lang: lang)
        let natural = PeriodEngine.parse(s.periodKey)?.naturalMonth ?? true

        // 上一张
        let shelf = StatementEngine.statements(currency: code, context: context)
        let prev = shelf.first { $0.periodEnd <= s.periodStart && $0.id != s.id }
        let prevLabel = prev.map { PeriodEngine.label($0.periodKey, lang: lang) }

        // 这一期的小票
        let all = LedgerData.receipts(from: s.periodStart, to: s.periodEnd, context: context)
        let spending = all.filter { $0.counts && $0.currency == code }
        let income = all.filter { $0.entryKind == LedgerEntryKind.income.rawValue && $0.currency == code }
            .reduce(0) { $0 + abs($1.amount) }
        let vaultIn = all.filter { $0.entryKind == LedgerEntryKind.savingsDeposit.rawValue && $0.currency == code && $0.amount > 0 }
            .reduce(0) { $0 + $1.amount }
        let late = spending.filter(\.isLate).count
        let billTotal = MoneyRounding.displaySum(spending.filter(\.isBill).map(\.amount), times: 1, to: code)
        let left = StatementLogic.powerLeft(total: s.total, billTotal: billTotal, powerAmount: s.powerAmount, currency: code)

        // 应季装饰（自然月才有：装饰按日历月走）
        var itemTag: String?
        if natural {
            let seasonal = ItemsEngine.seasonal(monthKey: s.periodKey, context: context)
            itemTag = StatementLogic.itemTag(nameZh: seasonal.item.nameZh, nameEn: seasonal.item.nameEn, lit: seasonal.lit, lang: lang)
        }

        // 长小票
        let isHome = code == LedgerReceipt.code(StreetSettings.homeCurrency)
        let input = StatementLogic.RowsInput(lines: s.lines, receipts: spending, previousLines: prev?.lines,
                                             previousLabel: prevLabel,
                                             shops: LedgerData.shopInfos(context: context, lang: lang),
                                             limits: isHome ? LedgerData.limits(context: context) : [:],
                                             currency: code, lang: lang)
        let logicRows = StatementLogic.rows(input)
        var rowShops: [String: String] = [:]
        let rows = logicRows.enumerated().map { i, r -> STReceiptRowModel in
            let id = "row-\(i)"
            rowShops[id] = r.shops.first
            return STReceiptRowModel(id: id, tm: StatementLogic.countText(r.count, lang: lang), n: r.name, s: r.sub,
                                     amount: LedgerFormat.plain(r.total, code), kind: r.total < 0 ? .income : .normal)
        }

        let dayIndex = PeriodEngine.days(from: s.periodStart, to: min(now, s.periodEnd.addingTimeInterval(-1))) + 1
        let stamp2: String? = s.isHeld ? L("守 住", "HELD", lang) : (s.isSaved ? L("存 到 了", "SAVED", lang) : nil)
        let keeper = s.remark?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
            ?? StatementLogic.keeperLine(live: live, label: label, total: s.total, count: s.receiptCount, days: s.daysInPeriod,
                                         dayIndex: dayIndex, closed: s.closedDays, powerLeft: left, isHeld: s.isHeld,
                                         currency: code, lang: lang)
        let shopsN = s.lines.count
        return StatementPageModel(
            periodKey: s.periodKey, currency: code, label: label, live: live,
            blockKey: StatementLogic.blockKey(label: label, live: live, lang: lang),
            sealTag: StatementLogic.sealTag(closed: s.closedDays, isFull: s.isFull, lang: lang),
            itemTag: itemTag,
            big: LedgerFormat.whole(s.total, code),
            side: StatementLogic.blockSide(live: live, days: s.daysInPeriod, dayIndex: dayIndex, count: s.receiptCount,
                                           closed: s.closedDays, income: income, vaultIn: vaultIn, currency: code, lang: lang),
            capL: StatementLogic.blockCapLeft(powerAmount: s.powerAmount, powerLeft: left, isHeld: s.isHeld, late: late,
                                              currency: code, lang: lang),
            capR: prev.map { StatementLogic.versus(label: prevLabel ?? "", delta: s.total - $0.total, currency: code, lang: lang) },
            receiptHead: L("按店 · \(label)", "By shop · \(label)", lang),
            receiptHeadR: L("\(shopsN) 家", shopsN == 1 ? "1 shop" : "\(shopsN) shops", lang),
            rows: rows, rowShops: rowShops,
            total: LedgerFormat.whole(s.total, code),
            stamp: live ? nil : L("已 结", "CLOSED", lang),
            stamp2: live ? nil : stamp2,
            keeper: keeper,
            previous: prev.map { ($0.periodKey, PeriodEngine.label($0.periodKey, lang: lang)) })
    }
}

extension String {
    /// 空串 → nil（月结单的 remark 留空时退到模板句）。
    fileprivate var nilIfEmpty: String? { isEmpty ? nil : self }
}
