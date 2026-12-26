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
//  · **附小票照片**：同上，有 `photoFileName` 的小票在小票下面附那张照片（`PhotoStore.loadForPDF`：长边缩到 2,000 像素、按 JPEG 嵌；找不到就不附、那张照常一页）。
//    照片框 = 页面上小票下面剩下的地方（`ShoeboxPDFLayout`，等比、1 点黑框）；一张照片都没有 = 和「PDF · 小票合集」一样。
//  · 两条路（按税年 `shoeboxPDF`、自己选日期 `shoeboxRangePDF` 在 `ExportEngine+U10.swift`）共用同一份页视图（`ShoeboxCoverPage` / `ShoeboxReceiptPage`）和同一个排页函数 `shoeboxPages`，
//    只有总览页上的日期 / 税年字样两边各自拼。（原来 `ExportEngine+U10.swift` 里抄着一份，2026-12-06 收回成这一份。）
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
        let pages = shoeboxPages(cover: ShoeboxCoverPage.forTaxYear(summary, lang: lang), rows: rows,
                                 taxYearOf: { _ in taxYear }, withPhotos: withPhotos, lang: lang)
        try await writePDF(pages: pages, to: url)
        return url
    }

    /// 两条 PDF 路共用的排页：总览一页 + 每张小票一页（旧 → 新，`rows` 已经是这个顺序）；`withPhotos` 时有照片的那页在小票下面附图
    /// （照片文件不在 / 读不出 = 不画，那页照常一页）。
    @MainActor
    static func shoeboxPages(cover: ShoeboxCoverPage, rows: [Transaction], taxYearOf: (Transaction) -> Int,
                             withPhotos: Bool, lang: String) -> [AnyView] {
        var pages: [AnyView] = [AnyView(cover)]
        for (index, tx) in rows.enumerated() {
            let photo = withPhotos ? tx.photoFileName.flatMap(PhotoStore.loadForPDF) : nil
            let model = ShoeboxReceiptModel(tx, index: index + 1, of: rows.count, taxYear: taxYearOf(tx), lang: lang)
            pages.append(AnyView(ShoeboxReceiptPage(model: model, photo: photo, lang: lang)))
        }
        return pages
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
        // 小票行右边那格的数：千分位、位数跟币种（和 App 里税盒那一行、同一页底下的合计同一种写法；以前是 CSV 那一套「3430000.00」没有千分位）
        amount = (isRefund ? "+" : "") + StickerFormat.plain(abs(tx.amount), tx.currencyCode)
        total = (zh ? (isRefund ? "退款" : "PAID") : (isRefund ? "REFUND" : "PAID"), (isRefund ? "+" : "") + money)
        let year = StickerEngine.taxYearLabel(taxYear)
        let place = tx.isOnline ? (zh ? "线上" : "online") : (zh ? "线下" : "in person")
        meta = [(StickerEngine.code(tx.currencyCode) + " · " + place,
                 zh ? "\(year) 税年" : "\(year) tax year"),
                (StickerEngine.dotDate(tx.date), zh ? "报税用" : "for tax")]
    }
}

/// 鞋盒 PDF 一页的版式尺寸（点）。两条 PDF 路、小票页和单测都读这一处。
/// 页面是 A4（`ExportEngine.pdfPageSize` 595.28 × 841.89）。竖着从上往下：上边留 `topInset`、小票（宽 `receiptWidth`、高 `receiptHeight`）、
/// 间隔 `spacing`、照片框、下边留 `bottomMargin`；左右各留 `sideMargin`。
/// 照片框 = 页面上小票下面剩下的地方：宽 = 页宽 − 左右边距，高 = 页高 − 上边 − 小票 − 间隔 − 下边距（原来固定 420 × 460）。
enum ShoeboxPDFLayout {
    static let topInset: CGFloat = 56
    static let spacing: CGFloat = 18
    static let receiptWidth: CGFloat = 360
    static let sideMargin: CGFloat = 48
    static let bottomMargin: CGFloat = 48
    /// 一行的小票（税 / 报销了 / 一行店名；夹具里 23 张小票中英各一遍）画出来的高度（点）：190.0。量法：`ImageRenderer(content: ShoeboxReceiptCard(…)).uiImage.size.height`
    /// （`ExportEngineTests` / `ShoeboxPhotoExportTests` 里照样量一遍核对）。店名和报税备注长到换行的小票更高（实测一张约 100 个字母的店名 + 约 100 个字母的备注 = 271.0）：
    /// 那一页上面的小票占得多，照片框在 VStack 里自己缩小（见 `ShoeboxPhotoFrame`），不会出页。
    static let receiptHeight: CGFloat = 190
    /// 照片框最大宽：595.28 − 2 × 48 = 499.28（约 500）。
    static let photoBoxWidth: CGFloat = ExportEngine.pdfPageSize.width - 2 * sideMargin
    /// 照片框最大高：841.89 − 56 − 190 − 18 − 48 = 529.89（约 530；方案估的 540）。
    static let photoBoxHeight: CGFloat = ExportEngine.pdfPageSize.height - topInset - receiptHeight - spacing - bottomMargin
}

extension ExportEngine {
    /// 照片框最大宽（`PhotoStore.pdfLongEdge` 的注释说的是这个数）。
    static var shoeboxPhotoBoxWidth: CGFloat { ShoeboxPDFLayout.photoBoxWidth }
}

/// 一张税小票（设计层的纸白小票，一行）。页面和量高度的单测都用它。
struct ShoeboxReceiptCard: View {
    var model: ShoeboxReceiptModel
    var lang: String

    var body: some View {
        STReceipt(head: model.head, headR: model.headR,
                  rows: [STReceiptRowModel(tm: model.time, n: model.merchant, s: model.sub, amount: model.amount,
                                           kind: model.isRefund ? .income : .normal,
                                           tag: L("税", "Tax", lang), tagStyle: .tax)],
                  total: model.total, meta: model.meta)
            .frame(width: ShoeboxPDFLayout.receiptWidth)
    }
}

/// 小票下面的照片框：等比放进 `photoBoxWidth` × `photoBoxHeight`，1 点黑框。放在 VStack 里它只是「最大」，
/// 上面的小票换行变高时，剩下的地方变小，照片框跟着缩（不出页）。
struct ShoeboxPhotoFrame: View {
    var photo: UIImage

    var body: some View {
        Image(uiImage: photo)
            .resizable()
            .scaledToFit()
            .frame(maxWidth: ShoeboxPDFLayout.photoBoxWidth, maxHeight: ShoeboxPDFLayout.photoBoxHeight)
            .overlay(Rectangle().stroke(Color.black, lineWidth: 1))
    }
}

/// 一张税小票一页：小票在上，有照片就附在下面。
struct ShoeboxReceiptPage: View {
    var model: ShoeboxReceiptModel
    var photo: UIImage?
    var lang: String

    var body: some View {
        VStack(spacing: ShoeboxPDFLayout.spacing) {
            ShoeboxReceiptCard(model: model, lang: lang)
            if let photo { ShoeboxPhotoFrame(photo: photo) }
        }
        .padding(.top, ShoeboxPDFLayout.topInset)
        .padding(.bottom, ShoeboxPDFLayout.bottomMargin)   // 下边距：上面的小票换行变高时，照片框缩小去让它（不是顶到纸边）
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)   // 不放 Spacer：它会多吃一个 `spacing`，照片框就小了 18 点
        .background(Color.white)
    }
}

/// 总览页：一张小票（几张、按店小计、合计）+ 底下一行小字。按税年和自己选日期两条路只在头上的字样不同，各自用 `forTaxYear` / `forRange` 拼。
struct ShoeboxCoverPage: View {
    var head: String
    var headR: String
    var lines: [(String, String)]
    var total: (String, String)
    var meta: [(String, String)]
    var lang: String

    /// 按税年那条路：头上写「SHOEBOX · 2026 / 27 税年」。
    static func forTaxYear(_ summary: StickerEngine.ShoeboxSummary, lang: String) -> ShoeboxCoverPage {
        let zh = lang.hasPrefix("zh")
        let year = StickerEngine.taxYearLabel(summary.taxYear)
        let range = StickerEngine.taxYearRange(summary.taxYear)
        let lastDay = StreetClock.calendar.date(byAdding: .day, value: -1, to: range.upperBound) ?? range.upperBound
        let lines: [(String, String)] = summary.shops.map { s in
            (ShopNaming.displayName(canonical: s.shop, lang: lang) + (zh ? " · \(s.count) 张" : " · \(s.count)"),
             STMoney.exact(s.total, s.currency))
        }
        let totals = summary.totals.map { STMoney.exact($0.total, $0.currency) }.joined(separator: " / ")
        return ShoeboxCoverPage(head: zh ? "SHOEBOX · \(year) 税年" : "SHOEBOX · \(year) TAX YEAR",
                                headR: zh ? "\(summary.count) 张" : "\(summary.count)",
                                lines: lines,
                                total: (zh ? "合计" : "TOTAL", totals.isEmpty ? "—" : totals),
                                meta: [(StickerEngine.dotDate(range.lowerBound) + " → " + StickerEngine.dotDate(lastDay),
                                        zh ? "报销了 \(summary.claimedCount) 张" : "\(summary.claimedCount) claimed")],
                                lang: lang)
    }

    /// 自己选日期那条路：头上写区间「SHOEBOX · 2026.07.01 → 2026.11.24」。
    static func forRange(rows: [Transaction], from: Date, lastDay: Date, lang: String) -> ShoeboxCoverPage {
        let zh = lang.hasPrefix("zh")
        let span = StickerFormat.dot(from) + " → " + StickerFormat.dot(lastDay)
        let lines: [(String, String)] = StickerEngine.shopSubtotals(rows).map { s in
            (ShopNaming.displayName(canonical: s.shop, lang: lang) + (zh ? " · \(s.count) 张" : " · \(s.count)"),
             STMoney.exact(s.total, s.currency))
        }
        let totals = StickerEngine.totals(rows).map { STMoney.exact($0.total, $0.currency) }.joined(separator: " / ")
        let claimed = rows.filter(\.isClaim).count
        return ShoeboxCoverPage(head: "SHOEBOX · " + span,
                                headR: zh ? "\(rows.count) 张" : "\(rows.count)",
                                lines: lines,
                                total: (zh ? "合计" : "TOTAL", totals.isEmpty ? "—" : totals),
                                meta: [(span, zh ? "报销了 \(claimed) 张" : "\(claimed) claimed")],
                                lang: lang)
    }

    var body: some View {
        VStack(spacing: ShoeboxPDFLayout.spacing) {
            STReceipt(head: head, headR: headR, lines: lines, total: total, meta: meta)
                .frame(width: ShoeboxPDFLayout.receiptWidth)
            Text(lang.hasPrefix("zh") ? "Smart Tally · 贴了「税」的小票" : "Smart Tally · receipts stickered Tax")
                .font(ST.Font.mono(9))
                .foregroundStyle(Color(white: 0.35))
            Spacer(minLength: 0)
        }
        .padding(.top, ShoeboxPDFLayout.topInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.white)
    }
}
