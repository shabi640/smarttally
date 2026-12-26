//
//  StickerModels.swift
//  finance · v7 屏幕组 U10 —— 65 鞋盒 / 66 导出 / 67 保修柜 / 68 一件东西 要画的东西（从引擎现读，拼成纯值）
//
//  读数全走 E6 的 `StickerEngine`（`taxYears / shoebox / shoeboxSummary / totals / shopSubtotals / warranties /
//  archivedWarranties / warrantyTotals / isDueSoon / daysLeft / timeLeft / until(boughtOn:years:) / remindDate`），
//  视图只拿这里的值画。`lang` / `now` 都显式传（单测钉死）。
//

import Foundation
import SwiftData

// MARK: - 65 鞋盒

/// 鞋盒里的一行（点了去 14，长按写报税备注）。
struct TaxboxRow: Identifiable, Hashable {
    var id: UUID
    var model: STReceiptRowModel
}

struct TaxboxModel {
    var year: Int
    /// 税年胶囊（有税小票的税年 ∪ 现在这个税年，新的在前）。
    var years: [Int]
    var key: String
    var span: String
    var big: String
    var bigPlaceholder: Bool
    var side: String
    var capL: String
    var capR: String
    var head: String
    var headR: String
    var rows: [TaxboxRow]
    /// 筛完之后还有几张没露出来（「SUBTOTAL · 还有 18 张」）。
    var hiddenCount: Int
    var totalLabel: String
    var totalValue: String
    var isEmpty: Bool
    /// 小票里没有行时的那一行（这个税年一张都没有 / 筛完没有）。
    var emptyLine: (String, String)
    var filters: [STFilterItem]
    var selectedFilters: Set<String>

    /// 稿图露出 5 张（65 屏：5 行 + 「还有 18 张」），点小票底那一行全展开。
    static let previewCount = 5
    static let claimedID = "only:claimed"
    static let onlineID = "only:online"
    static func yearID(_ year: Int) -> String { "year:\(year)" }

    /// 有税小票的税年 ∪ 现在这个税年，新的在前。
    static func years(context: ModelContext, now: Date) -> [Int] {
        Array(Set(StickerEngine.taxYears(context: context)).union([StickerEngine.currentTaxYear(now: now)])).sorted(by: >)
    }

    static func load(year: Int, onlyClaimed: Bool, onlyOnline: Bool, expanded: Bool,
                     context: ModelContext, now: Date = StreetClock.now(), lang: String = AppLanguage.current) -> TaxboxModel {
        let summary = StickerEngine.shoeboxSummary(taxYear: year, context: context, now: now)
        let all = StickerEngine.shoebox(taxYear: year, context: context)
        let filtered = all.filter { (!onlyClaimed || $0.isClaim) && (!onlyOnline || $0.isOnline) }
        return make(year: year, years: years(context: context, now: now), summary: summary, filtered: filtered,
                    onlyClaimed: onlyClaimed, onlyOnline: onlyOnline, expanded: expanded, now: now, lang: lang)
    }

    /// 拼（纯函数：给定这个税年的汇总与筛完的小票）。
    static func make(year: Int, years: [Int], summary: StickerEngine.ShoeboxSummary, filtered: [Transaction],
                     onlyClaimed: Bool, onlyOnline: Bool, expanded: Bool, now: Date, lang: String) -> TaxboxModel {
        let home = StreetSettings.homeCurrency
        // 大数 = 主币种的合计（没有主币种的票就用第一个币种）；一张都没有 = 灰的 £0。
        let first = summary.totals.first { $0.currency == home } ?? summary.totals.first
        let big = first.map { StickerFormat.whole($0.total, $0.currency) } ?? StickerFormat.whole(0, home)
        let shown = expanded ? filtered : Array(filtered.prefix(previewCount))
        let hidden = filtered.count - shown.count
        let shownTotals = StickerEngine.totals(shown)
        let totalValue = shownTotals.isEmpty ? StickerFormat.exact(0, home)
            : shownTotals.map { StickerFormat.exact($0.total, $0.currency) }.joined(separator: " · ")
        let rows = shown.map { tx in
            TaxboxRow(id: tx.id, model: STReceiptRowModel(
                id: tx.id.uuidString, tm: StickerFormat.monthDay(tx.date), n: tx.merchant,
                s: StickerCopy.rowSub(shop: tx.category, note: tx.taxNote, claimed: tx.isClaim, online: tx.isOnline,
                                      warranty: tx.warrantyUntil != nil, lang: lang),      // 报税备注（R3：taxNote，不是小票备注）
                amount: StickerFormat.plain(tx.amount, tx.currencyCode),
                kind: tx.amount < 0 ? .income : .normal,
                tag: L("税", "Tax", lang), tagStyle: .ghost))
        }
        var filters = years.map { STFilterItem.chip(StickerCopy.yearLabel($0), id: yearID($0)) }
        filters.append(.label(StickerCopy.only(lang)))
        filters.append(.chip(StickerCopy.claimedChip(lang), id: claimedID))
        filters.append(.chip(StickerCopy.onlineChip(lang), id: onlineID))
        var selected: Set<String> = [yearID(year)]
        if onlyClaimed { selected.insert(claimedID) }
        if onlyOnline { selected.insert(onlineID) }
        return TaxboxModel(
            year: year, years: years,
            key: StickerCopy.taxKey(year, lang: lang), span: StickerCopy.taxSpan(year),
            big: big, bigPlaceholder: summary.count == 0,
            side: StickerCopy.taxSide(count: summary.count, lang: lang),
            capL: summary.count == 0 ? StickerCopy.emptyShopLine(lang) : StickerCopy.shopLine(summary.shops, lang: lang),
            capR: StickerCopy.yearStatus(summary, now: now, lang: lang),
            head: StickerCopy.shoeboxHead(year), headR: StickerCopy.shoeboxHeadR(count: filtered.count, lang: lang),
            rows: rows, hiddenCount: hidden,
            totalLabel: hidden > 0 ? StickerCopy.subtotalLabel(hidden: hidden, lang: lang)
                                   : StickerCopy.totalLabel(count: filtered.count, lang: lang),
            totalValue: totalValue, isEmpty: filtered.isEmpty,
            emptyLine: summary.count == 0 ? StickerCopy.emptyBox(lang) : StickerCopy.noMatch(lang),
            filters: filters, selectedFilters: selected)
    }
}

// MARK: - 66 导出鞋盒

/// 导出的范围：一个税年 / 自己选的两天（含首尾）。
enum TaxExportRange: Hashable {
    case year(Int)
    case custom(from: Date, to: Date)

    /// [起, 止)。自己选的：起那天 00:00 到止那天的第二天 00:00。
    var interval: Range<Date> {
        switch self {
        case .year(let y):
            return StickerEngine.taxYearRange(y)
        case .custom(let from, let to):
            let start = StreetClock.startOfDay(min(from, to))
            let endDay = StreetClock.startOfDay(max(from, to))
            let end = StreetClock.calendar.date(byAdding: .day, value: 1, to: endDay) ?? endDay
            return start..<max(end, start)
        }
    }

    /// 区间的最后一天（含）。
    var lastDay: Date {
        let end = interval.upperBound
        return StreetClock.calendar.date(byAdding: .day, value: -1, to: end) ?? end
    }
}

struct TaxExportModel {
    var title: String
    var sub: String
    var lines: [(String, String)]
    var confirm: String
    var count: Int
    var formatItems: [STFilterItem]
    var rangeItems: [STFilterItem]

    static let csvID = "fmt:csv", pdfID = "fmt:pdf", photosID = "fmt:photos"
    static let thisYearID = "range:this", lastYearID = "range:last", customID = "range:custom"

    static func formatID(_ f: TaxExportFormat) -> String {
        switch f { case .csv: return csvID; case .pdf: return pdfID; case .pdfPhotos: return photosID }
    }

    /// 这个范围里贴了税的小票，新的在上（同 65 屏的顺序；导出时引擎翻成旧 → 新）。
    static func rows(_ range: TaxExportRange, context: ModelContext) -> [Transaction] {
        switch range {
        case .year(let y): return StickerEngine.shoebox(taxYear: y, context: context)
        case .custom: return StickerEngine.shoebox(from: range.interval.lowerBound, to: range.interval.upperBound, context: context)
        }
    }

    static func load(taxYear: Int, format: TaxExportFormat, range: TaxExportRange, context: ModelContext,
                     now: Date = StreetClock.now(), lang: String = AppLanguage.current) -> TaxExportModel {
        make(taxYear: taxYear, format: format, range: range, rows: rows(range, context: context), now: now, lang: lang)
    }

    static func make(taxYear: Int, format: TaxExportFormat, range: TaxExportRange, rows: [Transaction],
                     now: Date, lang: String) -> TaxExportModel {
        let label: String
        let span: String
        switch range {
        case .year(let y):
            label = StickerCopy.yearLabel(y)
            span = StickerCopy.exportSpan(from: range.interval.lowerBound, lastDay: range.lastDay, now: now, lang: lang)
        case .custom:
            label = L("· 自己选的日子", "· picked dates", lang)
            span = StickerFormat.dot(range.interval.lowerBound) + " → " + StickerFormat.dot(range.lastDay)
        }
        // 单子第三行的 N：数「照片文件真的在」的（`PhotoStore.exists`）；库里记着文件名、文件却不在了（换手机只靠 JSON 备份）的不算。只有「附小票照片」那一格用得上它，别的格式不去碰磁盘。
        let photos = format == .pdfPhotos ? rows.filter { $0.photoFileName.map(PhotoStore.exists) ?? false }.count : 0
        let shopRows = StickerEngine.shopSubtotals(rows).count
        return TaxExportModel(
            title: StickerCopy.exportTitle(rangeLabel: label, lang: lang),
            sub: StickerCopy.exportSub(count: rows.count, totals: StickerEngine.totals(rows), span: span, lang: lang),
            lines: StickerCopy.exportLines(format: format, count: rows.count, shopRows: shopRows, photos: photos, lang: lang),
            confirm: StickerCopy.exportConfirm(format: format, lang: lang),
            count: rows.count,
            formatItems: [.label(StickerCopy.formatLabel(lang)),
                          .chip(StickerCopy.csvChip(lang), id: csvID),
                          .chip(StickerCopy.pdfChip(lang), id: pdfID),
                          .chip(StickerCopy.photosChip(lang), id: photosID)],
            rangeItems: [.label(StickerCopy.rangeLabel(lang)),
                         .chip(StickerCopy.yearChip(taxYear, lang: lang), id: thisYearID),
                         .chip(StickerCopy.lastYearChip(lang), id: lastYearID),
                         .chip(StickerCopy.pickDatesChip(lang), id: customID)])
    }

    /// 选中的那个范围芯片。
    static func rangeID(_ range: TaxExportRange, taxYear: Int) -> String {
        switch range {
        case .year(let y): return y == taxYear ? thisYearID : lastYearID
        case .custom: return customID
        }
    }
}

// MARK: - 67 保修柜

struct WarrantyRow: Identifiable, Hashable {
    var id: UUID
    var label: String
    var small: String
    var value: String
    var warn: Bool
}

struct WarrantiesModel {
    var key: String
    var nudge: String
    var big: String
    var side: String
    var capL: String
    var capR: String
    var rows: [WarrantyRow]
    var archived: [WarrantyRow]
    var expiredRight: String

    static func load(context: ModelContext, now: Date = StreetClock.now(), lang: String = AppLanguage.current) -> WarrantiesModel {
        make(active: StickerEngine.warranties(context: context), archived: StickerEngine.archivedWarranties(context: context),
             totals: StickerEngine.warrantyTotals(context: context), now: now, lang: lang)
    }

    static func make(active: [WarrantyItem], archived: [WarrantyItem], totals: [CurrencyTotal],
                     now: Date, lang: String) -> WarrantiesModel {
        WarrantiesModel(
            key: StickerCopy.warrantyKey(lang), nudge: StickerCopy.nudgeTag(lang),
            big: "\(active.count)",
            side: StickerCopy.warrantySide(totals: totals, lang: lang),
            capL: StickerCopy.nextToExpire(active.first, now: now, lang: lang),
            capR: StickerCopy.expiredCap(archived.count, lang: lang),
            rows: active.map { row($0, now: now, lang: lang) },
            archived: archived.map { row($0, now: now, lang: lang) },
            expiredRight: StickerCopy.expiredRight(archived.map(\.name), lang: lang))
    }

    static func row(_ item: WarrantyItem, now: Date, lang: String) -> WarrantyRow {
        let archived = item.archivedAt != nil
        return WarrantyRow(
            id: item.id, label: item.name,
            small: StickerCopy.warrantySmall(shop: item.shopName, boughtOn: item.boughtOn, price: item.price,
                                             currency: item.currencyCode, until: item.until, lang: lang),
            value: archived ? L("\(StickerFormat.dot(item.until)) 过保", "expired \(StickerFormat.dot(item.until))", lang)
                            : StickerCopy.leftPhrase(until: item.until, now: now, lang: lang),
            warn: StickerEngine.isDueSoon(item, now: now))
    }
}

// MARK: - 68 一件东西的保修（弹层里正在改的那一份）

/// 68 屏的草稿：按「保存」之前只改这一份，不碰库。
struct WarrantyDraft: Equatable {
    var name: String
    var boughtOn: Date
    var until: Date
    var serial: String
    /// 只在新登记时可填（手登的旧东西；贴「保」来的那件价钱抄小票）。
    var price: String
    var photoFileName: String?
    var remind: Bool

    /// 「保几年」的四个芯片（68 屏）。
    static let yearChips = [1, 2, 3, 5]

    init(name: String, boughtOn: Date, until: Date, serial: String = "", price: String = "",
         photoFileName: String? = nil, remind: Bool = true) {
        self.name = name; self.boughtOn = boughtOn; self.until = until; self.serial = serial
        self.price = price; self.photoFileName = photoFileName; self.remind = remind
    }

    init(_ item: WarrantyItem) {
        self.init(name: item.name, boughtOn: item.boughtOn, until: item.until, serial: item.serialNumber ?? "",
                  price: "", photoFileName: item.photoFileName, remind: item.remindAt != nil)
    }

    /// 新登记一件：买的那天 = 今天、保到 = 一年后（`StickerEngine.defaultWarrantyUntil`）、提醒开。
    static func blank(now: Date = StreetClock.now()) -> WarrantyDraft {
        WarrantyDraft(name: "", boughtOn: now, until: StickerEngine.defaultWarrantyUntil(boughtOn: now))
    }

    /// 现在亮哪个芯片：保到的那天 = 买的那天 + N 年（同一天）⇒ N；都不是 ⇒ nil（「自己填」亮）。
    var yearsChip: Int? {
        Self.yearChips.first { n in
            StreetClock.calendar.isDate(StickerEngine.until(boughtOn: boughtOn, years: n), inSameDayAs: until)
        }
    }

    /// 点芯片：保到 = 买的那天 + N 年。
    mutating func setYears(_ n: Int) {
        until = StickerEngine.until(boughtOn: boughtOn, years: n)
    }

    /// 改买的日子：芯片亮着就跟着挪（2 年还是 2 年），自己填的不动。
    mutating func setBought(_ d: Date) {
        let years = yearsChip
        boughtOn = d
        if let years { until = StickerEngine.until(boughtOn: d, years: years) }
    }

    var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// 日子对不对（保到的那天不早于买的那天，同引擎 `Refusal.invalidDate` 的判据）。
    var datesValid: Bool { until >= StreetClock.startOfDay(boughtOn) }

    /// 价钱（空 = 没填；填了不是数 = nil 当没填）。
    var priceValue: Double? {
        let t = price.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "")
        guard !t.isEmpty, let v = Double(t), v.isFinite, v >= 0 else { return nil }
        return v
    }
}
