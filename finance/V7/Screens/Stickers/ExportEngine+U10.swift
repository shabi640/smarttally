//
//  ExportEngine+U10.swift
//  finance · v7 屏幕组 U10 —— 66 屏「范围 · 自己选日期」的 PDF 合集（E6 只给了按税年的 `shoeboxPDF(taxYear:)`）
//
//  同 E6 `ExportEngine+Shoebox` 的版式：第一页总览（几张、按店小计、按币种合计、区间、报销了几张），之后一张税小票一页
//  （每页那张小票的字用 E6 的 `ShoeboxReceiptModel`，税年按每张小票自己的日子算），`withPhotos` 在小票下面附 `PhotoStore` 的照片。
//  页视图和排页（`ShoeboxCoverPage` / `ShoeboxReceiptPage` / `ExportEngine.shoeboxPages`）用 E6 那一份：原来这里照抄了一份，2026-12-06 收回成一份
//  （U10-NOTES ⑤ 记的「收编时删副本」）；这里只剩总览页头上写区间（`ShoeboxCoverPage.forRange`）这一处不同。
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
        let pages = shoeboxPages(cover: ShoeboxCoverPage.forRange(rows: rows, from: range.lowerBound, lastDay: lastDay, lang: lang),
                                 rows: rows, taxYearOf: { StickerEngine.taxYear(of: $0.date) }, withPhotos: withPhotos, lang: lang)
        try await writePDF(pages: pages, to: url)
        return url
    }
}

// MARK: - 系统分享

/// 系统分享面板（邮件 · 存到文件 · AirDrop 都在里面）。挂在最上面那个 presented 的控制器上
/// （壳的弹层是自绘的，不占 UIKit 的 present 链）。同 U4 `LedgerShare.present` 的做法，本组一份。
@MainActor
enum StickerShare {
    /// `source` = 点它的那颗钮在全局坐标里的框（Duo 内屏 popover 指着它；nil = 照旧，见 `STShareSource`）。
    static func present(_ items: [Any], source: CGRect? = nil) {
        guard !items.isEmpty, let top = topController() else { return }
        let vc = UIActivityViewController(activityItems: items, applicationActivities: nil)
        vc.popoverPresentationController?.sourceView = top.view
        STShareSource.apply(source, to: vc, presenter: top)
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
