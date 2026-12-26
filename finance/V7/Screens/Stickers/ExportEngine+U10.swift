//
//  ExportEngine+U10.swift
//  finance · v7 屏幕组 U10 —— 66 屏「范围 · 自己选日期」的 PDF 合集（E6 只给了按税年的 `shoeboxPDF(taxYear:)`）
//
//  同 E6 `ExportEngine+Shoebox` 的版式：第一页总览（几张、按店小计、按币种合计、区间、报销了几张），之后一张税小票一页
//  （每页那张小票的字用 E6 的 `ShoeboxReceiptModel`，税年按每张小票自己的日子算），`withPhotos` 在小票下面附 `PhotoStore` 的照片。
//  E6 的两种页视图是 private 的，这里照抄一份（版式一样）；写 PDF 走 E6 的 `writePDF(pages:to:)`。
//  ⚠️ 收编时可以把 E6 那两个页视图改成 internal、删掉这里的副本（写进 U10-NOTES ⑤）。
//

import SwiftUI
import UIKit

extension ExportEngine {

    /// 给定的税小票（旧 → 新）出一份 PDF 合集，写到 `tmp/<fileName>`。
    @MainActor
    static func shoeboxRangePDF(rows: [Transaction], range: Range<Date>, withPhotos: Bool,
                                fileName: String, lang: String = AppLanguage.current) async throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        let lastDay = StreetClock.calendar.date(byAdding: .day, value: -1, to: range.upperBound) ?? range.upperBound
        var pages: [AnyView] = [AnyView(ShoeboxRangeCoverPage(rows: rows, from: range.lowerBound, lastDay: lastDay, lang: lang))]
        for (index, tx) in rows.enumerated() {
            let photo = withPhotos ? tx.photoFileName.flatMap(PhotoStore.load) : nil
            let model = ShoeboxReceiptModel(tx, index: index + 1, of: rows.count,
                                            taxYear: StickerEngine.taxYear(of: tx.date), lang: lang)
            pages.append(AnyView(ShoeboxRangeReceiptPage(model: model, photo: photo, lang: lang)))
        }
        try await writePDF(pages: pages, to: url)
        return url
    }
}

/// 一张税小票一页（照抄 E6 `ShoeboxReceiptPage`）。
private struct ShoeboxRangeReceiptPage: View {
    var model: ShoeboxReceiptModel
    var photo: UIImage?
    var lang: String

    var body: some View {
        VStack(spacing: 18) {
            STReceipt(head: model.head, headR: model.headR,
                      rows: [STReceiptRowModel(tm: model.time, n: model.merchant, s: model.sub, amount: model.amount,
                                               kind: model.isRefund ? .income : .normal,
                                               tag: L("税", "Tax", lang), tagStyle: .tax)],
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

/// 总览页（照抄 E6 `ShoeboxCoverPage`，头上写区间而不是税年）。
private struct ShoeboxRangeCoverPage: View {
    var rows: [Transaction]
    var from: Date
    var lastDay: Date
    var lang: String

    var body: some View {
        let zh = lang.hasPrefix("zh")
        let span = StickerFormat.dot(from) + " → " + StickerFormat.dot(lastDay)
        let lines: [(String, String)] = StickerEngine.shopSubtotals(rows).map { s in
            (ShopNaming.displayName(canonical: s.shop, lang: lang) + (zh ? " · \(s.count) 张" : " · \(s.count)"),
             STMoney.exact(s.total, s.currency))
        }
        let totals = StickerEngine.totals(rows).map { STMoney.exact($0.total, $0.currency) }.joined(separator: " / ")
        let claimed = rows.filter(\.isClaim).count
        return VStack(spacing: 18) {
            STReceipt(head: "SHOEBOX · " + span,
                      headR: zh ? "\(rows.count) 张" : "\(rows.count)",
                      lines: lines,
                      total: (zh ? "合计" : "TOTAL", totals.isEmpty ? "—" : totals),
                      meta: [(span, zh ? "报销了 \(claimed) 张" : "\(claimed) claimed")])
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

// MARK: - 系统分享

/// 系统分享面板（邮件 · 存到文件 · AirDrop 都在里面）。挂在最上面那个 presented 的控制器上
/// （壳的弹层是自绘的，不占 UIKit 的 present 链）。同 U4 `LedgerShare.present` 的做法，本组一份。
@MainActor
enum StickerShare {
    static func present(_ items: [Any]) {
        guard !items.isEmpty, let top = topController() else { return }
        let vc = UIActivityViewController(activityItems: items, applicationActivities: nil)
        vc.popoverPresentationController?.sourceView = top.view
        top.present(vc, animated: true)
    }

    private static func topController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        guard var top = scene?.keyWindow?.rootViewController ?? scene?.windows.first?.rootViewController else { return nil }
        while let next = top.presentedViewController { top = next }
        return top
    }
}
