//
//  WideNumbersExportsTests.swift
//  financeTests · 位数多的钱（宽三）：月结单「存成图片」的成图（`LedgerShare.image(StatementReceipt…)`）和税表 PDF（`ExportEngine.shoeboxPDF`）
//  用韩元、越南盾（`MockupLongSum.testSpecName`，同 `-STLongSum`）各出一份，写到 /tmp/v7-k3/exports/ 拿去人眼看；断言只管出得来。
//

import Testing
import Foundation
import SwiftUI
import SwiftData
import PDFKit
import UIKit
@testable import finance

@MainActor
@Suite(.v7Serial)
struct WideNumbersExportsTests {
    static let outDir = URL(fileURLWithPath: "/tmp/v7-k3/exports")

    @Test func statementImageAndTaxPDFWithLongNumbers() async throws {
        try FileManager.default.createDirectory(at: Self.outDir, withIntermediateDirectories: true)
        let savedNow = StreetClock.now, savedHome = StreetSettings.homeCurrency, savedBilling = StreetSettings.billingDay
        defer { MockupLongSum.testSpecName = nil; StreetClock.now = savedNow; StreetSettings.homeCurrency = savedHome; StreetSettings.billingDay = savedBilling }
        for name in ["KRW", "VND"] {
            MockupLongSum.testSpecName = name
            let pinned = MockupFixture.now
            StreetClock.now = { pinned }
            StreetSettings.billingDay = 1
            StreetSettings.homeCurrency = MockupFixture.currency
            for lang in ["zh-Hans", "en"] {
                let tag = lang.hasPrefix("zh") ? "zh" : "en"
                let (container, ctx) = try E6Test.fixture(lang: lang)
                _ = container
                // 月结单「存成图片」：10 月那张（11 屏），宽 370、@3x，和 `StatementPage.share` 同一份
                let model = StatementPageModel.load(periodKey: "2026-10", currency: name, context: ctx, now: pinned, billingDay: 1, lang: lang)
                for scheme in [ColorScheme.light] {
                    let img = LedgerShare.image(StatementReceipt(model: model, onShop: nil), width: 370, scheme: scheme, english: !lang.hasPrefix("zh"))
                    let png = try #require(img?.pngData())
                    try png.write(to: Self.outDir.appendingPathComponent("\(name)-月结单图-\(tag).png"))
                }
                // 税表 PDF：封面 + 第一张小票，各转成 PNG
                let rows = Array(StickerEngine.shoebox(taxYear: 2026, context: ctx).reversed())
                let url = try await ExportEngine.shoeboxRangePDF(rows: rows, range: MockupFixture.date(2026, 4, 6)..<MockupFixture.date(2027, 4, 6),
                                                                 withPhotos: false, fileName: "wide-\(name)-\(tag).pdf", lang: lang)
                let doc = try #require(PDFDocument(url: url))
                #expect(doc.pageCount >= 2)
                for i in 0..<min(2, doc.pageCount) {
                    let page = try #require(doc.page(at: i))
                    let size = page.bounds(for: .mediaBox).size
                    let thumb = page.thumbnail(of: CGSize(width: size.width * 2, height: size.height * 2), for: .mediaBox)
                    try #require(thumb.pngData()).write(to: Self.outDir.appendingPathComponent("\(name)-税表PDF-第\(i + 1)页-\(tag).png"))
                }
            }
        }
    }
    /// 英镑（不长的数）的税表 PDF 小票页：渲出来看一眼（题 5：不到一千的英镑金额一个字符不变；小票行右边那格带千分位）。
    @Test func taxPDFReceiptPagesInPounds() async throws {
        try FileManager.default.createDirectory(at: Self.outDir, withIntermediateDirectories: true)
        for lang in ["zh-Hans", "en"] {
            let tag = lang.hasPrefix("zh") ? "zh" : "en"
            let (container, ctx) = try E6Test.fixture(lang: lang)
            _ = container
            let rows = Array(StickerEngine.shoebox(taxYear: 2026, context: ctx).reversed())
            let url = try await ExportEngine.shoeboxRangePDF(rows: rows, range: MockupFixture.date(2026, 4, 6)..<MockupFixture.date(2027, 4, 6),
                                                             withPhotos: false, fileName: "wide-GBP-\(tag).pdf", lang: lang)
            let doc = try #require(PDFDocument(url: url))
            let page = try #require(doc.page(at: 1))
            let size = page.bounds(for: .mediaBox).size
            let thumb = page.thumbnail(of: CGSize(width: size.width * 2, height: size.height * 2), for: .mediaBox)
            try #require(thumb.pngData()).write(to: Self.outDir.appendingPathComponent("GBP-税表PDF-第2页-\(tag).png"))
        }
    }
}
