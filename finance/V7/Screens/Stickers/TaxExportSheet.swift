//
//  TaxExportSheet.swift
//  finance · v7 屏幕组 U10 —— 66 导出鞋盒（`STSheet.taxExport(taxYear:)`，盖在 65 上的弹层）
//
//  组装照 screens.html 66-tax-export：sheet(title「导出 · 鞋盒 2025 / 26」, sub「23 张 · £1,842 · 4.6 → 今天 · 只导贴了「税」的」)
//    → filters（格式：CSV · 表格 / PDF · 小票合集 / 附小票照片）→ filters（范围：这个税年 / 上税年 / 自己选日期）
//    → rc（一行一张 … / 最后 按店小计 N 行 · 合计 / 发给 邮件 · 存到文件 · AirDrop）→ btrow（取消 / 导出 CSV）。
//  简报写格式三选是 `STChoiceCard`，稿图画的是 .filters 胶囊 ⇒ 照稿图。「附小票照片」= PDF 合集 + 每张小票下面附照片
//  （`ExportEngine.shoeboxPDF(withPhotos: true)`），三选一。
//  「自己选日期」：两格 FROM / TO（点「改」就地展开系统日历，同 40 屏「更早 · 选个日期」的做法），含首尾两天。
//  导出：CSV → `ExportEngine.shoeboxCSV`（税年）/ `shoeboxCSVText`（自己选的日子）→ `writeTemp`；
//        PDF → `ExportEngine.shoeboxPDF`（税年）/ `shoeboxRangePDF`（自己选的日子，本组补的，见 ExportEngine+U10）；
//  写好文件先收弹层（回到 65，UI-SPEC §3.13「导出 CSV → 65」），再拉系统分享（邮件 · 存到文件 · AirDrop 都在里面）。
//

import SwiftUI
import SwiftData

struct TaxExportSheet: View {
    let taxYear: Int

    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context

    @State private var format: TaxExportFormat = .csv
    @State private var choice: RangeChoice = .thisYear
    @State private var from: Date
    @State private var to: Date
    @State private var picking: DateField?
    @State private var busy = false
    @State private var failed: String?

    enum RangeChoice: Hashable { case thisYear, lastYear, custom }
    enum DateField: Hashable { case from, to }

    init(taxYear: Int) {
        self.taxYear = taxYear
        // 自己选日期的起止：默认这个税年的头一天到今天（税年过完了就到它最后一天）。
        let range = StickerEngine.taxYearRange(taxYear)
        let lastDay = StreetClock.calendar.date(byAdding: .day, value: -1, to: range.upperBound) ?? range.upperBound
        _from = State(initialValue: range.lowerBound)
        _to = State(initialValue: StreetClock.startOfDay(min(StreetClock.now(), lastDay)))
        if StickerMockupState.exportCustomRange {
            // 自检屏 66-tax-export-dates（只在稿图模式的 prepare 里设）。
            StickerMockupState.exportCustomRange = false
            _choice = State(initialValue: .custom)
        }
        // AI 接口批（B1 · show_export 的 tax_pdf，总控合流时接）：掌柜带过来时预选 PDF；取走即清。
        if AssistantPrefill.exportKind == AssistantExportKind.taxPDF.rawValue {
            AssistantPrefill.exportKind = nil
            _format = State(initialValue: .pdf)
        }
    }

    private var range: TaxExportRange {
        switch choice {
        case .thisYear: return .year(taxYear)
        case .lastYear: return .year(taxYear - 1)
        case .custom: return .custom(from: from, to: to)
        }
    }

    var body: some View {
        let lang = AppLanguage.current
        let current = range
        let m = TaxExportModel.load(taxYear: taxYear, format: format, range: current, context: context, lang: lang)
        let ready = m.count > 0 && !busy
        STBottomSheet(title: m.title, sub: m.sub) {
            StickerFailLine(text: failed)
            STFilters(items: m.formatItems, selected: [TaxExportModel.formatID(format)]) { item in
                switch item.id {
                case TaxExportModel.pdfID: format = .pdf
                case TaxExportModel.photosID: format = .pdfPhotos
                default: format = .csv
                }
            }
            STFilters(items: m.rangeItems, selected: [TaxExportModel.rangeID(current, taxYear: taxYear)]) { item in
                switch item.id {
                case TaxExportModel.lastYearID: choice = .lastYear; picking = nil
                case TaxExportModel.customID: choice = .custom
                default: choice = .thisYear; picking = nil
                }
            }
            if choice == .custom {
                TaxExportDates(from: $from, to: $to, picking: $picking, lang: lang)
            }
            // 日历展开时先收起小单子（不然面板比屏幕高，标题会被顶出去）。
            if choice != .custom || picking == nil {
                STReceipt(lines: m.lines)
            }
        } buttons: {
            STButton(StickerCopy.cancel(lang), style: .paper, small: true, expand: true) { router.dismissSheet() }
            STButton(busy ? StickerCopy.exportBusy(lang) : (m.count == 0 ? StickerCopy.exportNothing(lang) : m.confirm),
                     icon: ready ? "export" : nil, style: ready ? .lime : .dim, small: true, expand: true) {
                export(current)
            }
        }
    }

    private func export(_ range: TaxExportRange) {
        guard !busy else { return }
        busy = true
        failed = nil
        let fmt = format
        Task { @MainActor in
            do {
                let url = try await TaxExportRunner.file(format: fmt, range: range, context: context)
                busy = false
                router.dismissSheet()
                // 等弹层滑下去（壳的 220ms）再拉系统分享，免得两层动画叠在一起。
                try? await Task.sleep(for: .milliseconds(260))
                StickerShare.present([url])
            } catch {
                busy = false
                // 先判账本打不开：导出这里说的是导出那句，不是 `StickerCopy.paperJam()`（降级时它会变成「什么都没写」那句）。
                if case LedgerIntentError.databaseUnavailable = error {
                    failed = ExportCopy.unavailable(AppLanguage.current)
                } else {
                    failed = StickerCopy.paperJam()
                }
            }
        }
    }
}

/// 「自己选日期」的两格 + 就地展开的日历（同一时间只开一个）。
private struct TaxExportDates: View {
    @Binding var from: Date
    @Binding var to: Date
    @Binding var picking: TaxExportSheet.DateField?
    let lang: String

    var body: some View {
        let now = StreetClock.now()
        STFlow {
            STFields(tight: true) {
                row(.from, k: StickerCopy.fromKey(), date: from)
                row(.to, k: StickerCopy.toKey(), date: to)
            }
            if let picking {
                DatePicker("", selection: picking == .from ? fromBinding : toBinding,
                           in: picking == .from ? Date.distantPast...now : StreetClock.startOfDay(from)...now,
                           displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                    .tint(ST.Color.limeText)
                    .environment(\.locale, appLocale(lang))
                    .stDefaultMargin(top: 8)
            }
        }
    }

    private func row(_ field: TaxExportSheet.DateField, k: String, date: Date) -> some View {
        Button {
            picking = picking == field ? nil : field
        } label: {
            STField(k: k, v: StickerFormat.long(date, lang: lang), tight: true) {
                STTag(picking == field ? StickerCopy.done(lang) : StickerCopy.edit(lang), style: .ghost)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(STPressStyle())
        .stTouchTarget()          // 字段 40 高（.fields.tight），点按区补到 44（不改样子）
    }

    /// 选的日子只认那一天（00:00）；起晚于止就把止推到起。
    private var fromBinding: Binding<Date> {
        Binding(get: { from }, set: { d in
            from = StreetClock.startOfDay(d)
            if to < from { to = from }
        })
    }

    private var toBinding: Binding<Date> {
        Binding(get: { to }, set: { d in to = max(StreetClock.startOfDay(d), from) })
    }
}

// MARK: - 出文件

@MainActor
enum TaxExportRunner {

    /// 按格式和范围写好文件（`tmp/`），返回 URL 给系统分享。
    /// 降级（账本库没打开）时三种格式（CSV / PDF / PDF 附照片）、两种范围（税年 / 自选日期）全拒：降级库是空的，导出去的是一份空的报税材料。
    static func file(format: TaxExportFormat, range: TaxExportRange, context: ModelContext,
                     lang: String = AppLanguage.current) async throws -> URL {
        guard !LedgerStoreHealth.isDegraded else { throw LedgerIntentError.databaseUnavailable }
        switch (format, range) {
        case (.csv, .year(let y)):
            return try ExportEngine.writeTemp(ExportEngine.shoeboxCSV(taxYear: y, context: context, lang: lang),
                                              name: ExportEngine.shoeboxCSVFileName(taxYear: y))
        case (.csv, .custom):
            // 导出按时间旧 → 新（同引擎的税年版）。
            let rows = Array(TaxExportModel.rows(range, context: context).reversed())
            let data = Data((LedgerCSV.byteOrderMark + ExportEngine.shoeboxCSVText(rows, lang: lang)).utf8)
            return try ExportEngine.writeTemp(data, name: fileName(range, ext: "csv"))
        case (.pdf, .year(let y)), (.pdfPhotos, .year(let y)):
            return try await ExportEngine.shoeboxPDF(taxYear: y, withPhotos: format == .pdfPhotos, context: context)
        case (.pdf, .custom), (.pdfPhotos, .custom):
            let rows = Array(TaxExportModel.rows(range, context: context).reversed())
            return try await ExportEngine.shoeboxRangePDF(rows: rows, range: range.interval, withPhotos: format == .pdfPhotos,
                                                          fileName: fileName(range, ext: "pdf"), lang: lang)
        }
    }

    /// 自己选的日子：`shoebox-20260406-20261124.csv`（文件名不带用户的字）。
    static func fileName(_ range: TaxExportRange, ext: String) -> String {
        func compact(_ d: Date) -> String { StickerFormat.dot(d).replacingOccurrences(of: ".", with: "") }
        return "shoebox-\(compact(range.interval.lowerBound))-\(compact(range.lastDay)).\(ext)"
    }
}
