//
//  ExportEngine+Shoebox.swift
//  finance · v7 引擎（P1-E6：导出鞋盒，66 屏）
//
//  66 屏三种格式：
//  · **CSV · 表格**（给会计）：一行一张「日期 · 商家 · 店 · 金额 · 币种 · 报税备注 · 报销了没」，最后「按店小计 + 合计」（66 屏单子原话）。
//    「报税备注」列读 `Transaction.taxNote`（R3；小票备注 `note` 不进会计的表）。PDF 每页小票的小字同样读 `taxNote`。
//    这是给人看的报表，表头跟 App 语言（词典 "日期 · 商家 · 店 · 金额 · 币种 · 报税备注 · 报销了没" → "date · place · shop · amount · currency · tax note · claimed?"）；
//    全量备份式的机器表头请用 `csv(_:)`（1.0 列契约那份）。小计 / 合计按币种分开（永不跨币种求和）。
//  · **PDF · 小票合集**：第一页是这个税年的总览（几张、按币种合计、按店小计），之后一张税小票一页 ——
//    页上是设计层的纸白小票 `STReceipt`（ImageRenderer 渲成矢量画进 PDF，浅色主题、按 App 语言）。
//  · **附小票照片**：同上，有 `photoFileName` 的小票在小票下面附那张照片（`PhotoStore`；找不到就不附）。
//  文件写进 `tmp/`：PDF 叫 `<税年>-shoebox.pdf`（简报定的名字），CSV 叫 `<税年>-shoebox.csv`。导出的小票按日期旧 → 新（合集照时间翻）。
//

import Foundation
import SwiftData
import SwiftUI
import UIKit

extension ExportEngine {

    /// A4（pt）：鞋盒是给英国会计的，纸张按 A4。
    static let pdfPageSize = CGSize(width: 595.28, height: 841.89)

    // MARK: - CSV（66 屏「CSV · 表格」）

    /// 这个税年的鞋盒 CSV（BOM + UTF-8，CRLF）。
    static func shoeboxCSV(taxYear: Int, context: ModelContext, lang: String = AppLanguage.current) -> Data {
        let rows = StickerEngine.shoebox(taxYear: taxYear, context: context).reversed()
        return Data((LedgerCSV.byteOrderMark + shoeboxCSVText(Array(rows), lang: lang)).utf8)
    }

    /// 鞋盒 CSV 正文（不带 BOM；给定的小票原样按顺序出）。
    static func shoeboxCSVText(_ txs: [Transaction], lang: String = AppLanguage.current,
                               timeZone: TimeZone = StreetClock.calendar.timeZone) -> String {
        let zh = lang.hasPrefix("zh")
        let header = zh ? ["日期", "商家", "店", "金额", "币种", "报税备注", "报销了没"]
                        : ["Date", "Place", "Shop", "Amount", "Currency", "Tax note", "Claimed"]
        let claimedWord = zh ? "报销了" : "claimed"
        func line(_ fields: [String]) -> String {
            fields.map(LedgerCSV.escape).joined(separator: ",") + LedgerCSV.recordSeparator
        }
        var out = line(header)
        for tx in txs {
            out += line([LedgerCSV.dateString(tx.date, timeZone: timeZone),
                         tx.merchant,
                         ShopNaming.displayName(canonical: tx.category, lang: lang),
                         LedgerCSV.amountString(tx.amount),
                         StickerEngine.code(tx.currencyCode),
                         tx.taxNote ?? "",
                         tx.isClaim ? claimedWord : ""])
        }
        out += LedgerCSV.recordSeparator
        let subtotalWord = zh ? "小计" : "Subtotal"
        for s in StickerEngine.shopSubtotals(txs) {
            out += line([subtotalWord, "", ShopNaming.displayName(canonical: s.shop, lang: lang),
                         LedgerCSV.amountString(s.total), s.currency, zh ? "\(s.count) 张" : "\(s.count)", ""])
        }
        let totalWord = zh ? "合计" : "Total"
        for t in StickerEngine.totals(txs) {
            let count = txs.filter { StickerEngine.code($0.currencyCode) == t.currency }.count
            out += line([totalWord, "", "", LedgerCSV.amountString(t.total), t.currency, zh ? "\(count) 张" : "\(count)", ""])
        }
        return out
    }

    /// `2026-shoebox.csv`。
    static func shoeboxCSVFileName(taxYear: Int) -> String { "\(taxYear)-shoebox.csv" }

    // MARK: - PDF（契约）

    /// 鞋盒 PDF：总览一页 + 一张税小票一页（`withPhotos` 附照片）。写到 `tmp/<税年>-shoebox.pdf`，返回 URL。
    @MainActor
    static func shoeboxPDF(taxYear: Int, withPhotos: Bool, context: ModelContext) async throws -> URL {
        let rows = Array(StickerEngine.shoebox(taxYear: taxYear, context: context).reversed())
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(taxYear)-shoebox.pdf")
        let lang = AppLanguage.current
        let summary = StickerEngine.shoeboxSummary(taxYear: taxYear, context: context)
        var pages: [AnyView] = [AnyView(ShoeboxCoverPage(summary: summary, lang: lang))]
        for (index, tx) in rows.enumerated() {
            let photo = withPhotos ? tx.photoFileName.flatMap(PhotoStore.load) : nil
            pages.append(AnyView(ShoeboxReceiptPage(model: .init(tx, index: index + 1, of: rows.count, taxYear: taxYear, lang: lang),
                                                    photo: photo)))
        }
        try await writePDF(pages: pages, to: url)
        return url
    }

    /// 把一页页 SwiftUI 视图画进一个多页 PDF（ImageRenderer 的矢量输出；Apple 文档那种 CGContext PDF 写法）。
    /// 每画完一页让一下主线程（`Task.yield`），几百张的鞋盒也不把界面卡住。
    @MainActor
    static func writePDF(pages: [AnyView], to url: URL) async throws {
        var box = CGRect(origin: .zero, size: pdfPageSize)
        try? FileManager.default.removeItem(at: url)
        guard let pdf = CGContext(url as CFURL, mediaBox: &box, nil) else { throw Failure.pdfFailed }
        for page in pages {
            let renderer = ImageRenderer(content: page
                .frame(width: pdfPageSize.width, height: pdfPageSize.height)
                .environment(\.colorScheme, .light))
            renderer.proposedSize = ProposedViewSize(pdfPageSize)
            renderer.render { _, draw in
                pdf.beginPDFPage(nil)
                draw(pdf)
                pdf.endPDFPage()
            }
            await Task.yield()
        }
        pdf.closePDF()
    }
}

// MARK: - PDF 的两种页

/// 一张税小票在 PDF 里的样子（纯值，单测可以直接看字段）。
struct ShoeboxReceiptModel: Equatable {
    var head: String
    var headR: String
    var time: String
    var merchant: String
    var sub: String
    var amount: String
    var isRefund: Bool
    var total: (String, String)
    var meta: [(String, String)]

    static func == (a: ShoeboxReceiptModel, b: ShoeboxReceiptModel) -> Bool {
        a.head == b.head && a.headR == b.headR && a.time == b.time && a.merchant == b.merchant && a.sub == b.sub
            && a.amount == b.amount && a.isRefund == b.isRefund && a.total == b.total
            && a.meta.map(\.0) == b.meta.map(\.0) && a.meta.map(\.1) == b.meta.map(\.1)
    }

    init(_ tx: Transaction, index: Int, of count: Int, taxYear: Int, lang: String) {
        let zh = lang.hasPrefix("zh")
        let cal = StreetClock.calendar
        let c = cal.dateComponents([.month, .day, .hour, .minute], from: tx.date)
        head = String(format: "RECEIPT · %02d.%02d", c.month ?? 0, c.day ?? 0)
        headR = "\(index) / \(count)"
        time = String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
        merchant = tx.merchant.isEmpty ? L("未知商户", "Unknown merchant", lang) : tx.merchant
        var subParts = [ShopNaming.displayName(canonical: tx.category, lang: lang)]
        if let note = tx.taxNote { subParts.append(note) }       // 报税备注（R3：taxNote，不是小票备注）
        if tx.isClaim { subParts.append(zh ? "报销了" : "claimed") }
        sub = subParts.joined(separator: " · ")
        let money = STMoney.exact(abs(tx.amount), tx.currencyCode)
        isRefund = tx.amount < 0
        amount = (isRefund ? "+" : "") + LedgerCSV.amountString(abs(tx.amount))
        total = (zh ? (isRefund ? "退款" : "PAID") : (isRefund ? "REFUND" : "PAID"), (isRefund ? "+" : "") + money)
        let year = StickerEngine.taxYearLabel(taxYear)
        let place = tx.isOnline ? (zh ? "线上" : "online") : (zh ? "线下" : "in person")
        meta = [(StickerEngine.code(tx.currencyCode) + " · " + place,
                 zh ? "\(year) 税年" : "\(year) tax year"),
                (StickerEngine.dotDate(tx.date), zh ? "报税用" : "for tax")]
    }
}

private struct ShoeboxReceiptPage: View {
    var model: ShoeboxReceiptModel
    var photo: UIImage?

    var body: some View {
        VStack(spacing: 18) {
            STReceipt(head: model.head, headR: model.headR,
                      rows: [STReceiptRowModel(tm: model.time, n: model.merchant, s: model.sub, amount: model.amount,
                                               kind: model.isRefund ? .income : .normal,
                                               tag: L("税", "Tax"), tagStyle: .tax)],
                      total: model.total, meta: model.meta)
                .frame(width: 360)
            if let photo {
                Image(uiImage: photo)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 420, maxHeight: 460)
                    .overlay(Rectangle().stroke(Color.black, lineWidth: 1))
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 56)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.white)
    }
}

private struct ShoeboxCoverPage: View {
    var summary: StickerEngine.ShoeboxSummary
    var lang: String

    var body: some View {
        let zh = lang.hasPrefix("zh")
        let year = StickerEngine.taxYearLabel(summary.taxYear)
        let range = StickerEngine.taxYearRange(summary.taxYear)
        let lastDay = StreetClock.calendar.date(byAdding: .day, value: -1, to: range.upperBound) ?? range.upperBound
        let lines: [(String, String)] = summary.shops.map { s in
            (ShopNaming.displayName(canonical: s.shop, lang: lang) + (zh ? " · \(s.count) 张" : " · \(s.count)"),
             STMoney.exact(s.total, s.currency))
        }
        let totals = summary.totals.map { STMoney.exact($0.total, $0.currency) }.joined(separator: " / ")
        return VStack(spacing: 18) {
            STReceipt(head: zh ? "SHOEBOX · \(year) 税年" : "SHOEBOX · \(year) TAX YEAR",
                      headR: zh ? "\(summary.count) 张" : "\(summary.count)",
                      lines: lines,
                      total: (zh ? "合计" : "TOTAL", totals.isEmpty ? "—" : totals),
                      meta: [(StickerEngine.dotDate(range.lowerBound) + " → " + StickerEngine.dotDate(lastDay),
                              zh ? "报销了 \(summary.claimedCount) 张" : "\(summary.claimedCount) claimed")])
                .frame(width: 360)
            Text(zh ? "Smart Tally · 贴了「税」的小票" : "Smart Tally · receipts stickered Tax")
                .font(ST.Font.mono(9))
                .foregroundStyle(Color(white: 0.35))
            Spacer(minLength: 0)
        }
        .padding(.top, 56)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.white)
    }
}
