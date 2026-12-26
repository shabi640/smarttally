//
//  ShoeboxPhotoExportTests.swift
//  financeTests · v7 引擎 E6 · 1.1「小票也能拍照片」的导出：C6 单子第三行只数「文件真的在」的照片、附小票照片的 PDF（页数 / 有照片的那页画了图 /
//  文件不在的那页照常一页没图 / 一张照片都没有 = 和「PDF · 小票合集」一样）、照片按 JPEG 嵌且缩到长边 2,000 像素、照片框放大且不出页、
//  按税年和自己选日期两条路用同一份页视图、`PhotoStore.loadForPDF`。
//  图都是现画的、存在临时目录里，跑完删。
//

import Testing
import Foundation
import SwiftData
import PDFKit
import SwiftUI
import UIKit
@testable import finance

@Suite(.v7Serial)
@MainActor
struct ShoeboxPhotoExportTests {

    // MARK: - 小工具

    /// 照片目录换成临时目录，跑完复原并删掉。
    private func withStore<T>(_ body: (URL) async throws -> T) async rethrows -> T {
        let dir = E6Test.tempDirectory("shoebox-photos")
        PhotoStore.directoryOverride = dir
        defer { PhotoStore.directoryOverride = nil; try? FileManager.default.removeItem(at: dir) }
        return try await body(dir)
    }

    /// 现画一张图：`pixels` 是像素宽高（渐变 + 几个圆，不是纯色）。
    private func drawn(_ width: Int, _ height: Int, hue: CGFloat = 0.1) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let size = CGSize(width: width, height: height)
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext
            let colors = [UIColor(hue: hue, saturation: 0.8, brightness: 0.9, alpha: 1).cgColor,
                          UIColor(hue: hue + 0.4, saturation: 0.7, brightness: 0.3, alpha: 1).cgColor] as CFArray
            let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1])!
            cg.drawLinearGradient(g, start: .zero, end: CGPoint(x: size.width, y: size.height), options: [])
            for i in 0..<40 {
                cg.setFillColor(UIColor(hue: CGFloat(i) / 40, saturation: 0.6, brightness: 0.8, alpha: 0.5).cgColor)
                let r = CGFloat(60 + (i * 37) % 300)
                cg.fillEllipse(in: CGRect(x: CGFloat((i * 211) % width), y: CGFloat((i * 157) % height), width: r, height: r))
            }
        }
    }

    /// 像素宽高（直接问 ImageIO，不受 EXIF 方向影响）。
    private func pixelSize(of name: String) throws -> (width: Int, height: Int) {
        let url = try #require(PhotoStore.url(for: name))
        let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        let props = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        return (try #require(props[kCGImagePropertyPixelWidth] as? Int), try #require(props[kCGImagePropertyPixelHeight] as? Int))
    }

    /// UIImage 的像素宽高。
    private func pixels(_ image: UIImage) -> (width: Int, height: Int) {
        (Int((image.size.width * image.scale).rounded()), Int((image.size.height * image.scale).rounded()))
    }

    private func fileSize(_ url: URL) -> Int {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? -1
    }

    /// PDF 里的原始文本（Latin-1：二进制也能读成串，拿来数 `/DCTDecode` 之类的标记）。
    private func raw(_ url: URL) throws -> String {
        try #require(String(data: Data(contentsOf: url), encoding: .isoLatin1))
    }

    private func count(of marker: String, in text: String) -> Int {
        text.components(separatedBy: marker).count - 1
    }

    /// PDF 里所有图的像素宽（`/Subtype /Image … /Width n`）。
    private func imageWidths(_ text: String) -> [Int] {
        var out: [Int] = []
        let regex = try! NSRegularExpression(pattern: #"/Subtype /Image[^>]*?/Width (\d+)"#)
        for m in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            if let r = Range(m.range(at: 1), in: text), let w = Int(text[r]) { out.append(w) }
        }
        return out
    }

    /// 某一页资源里的 XObject 个数（这个 App 的 PDF 里页面上的图都挂在这里）。
    private func xObjectCount(_ url: URL, page index: Int) -> Int {
        guard let doc = CGPDFDocument(url as CFURL), let page = doc.page(at: index + 1), let dict = page.dictionary else { return 0 }
        var resources: CGPDFDictionaryRef?
        guard CGPDFDictionaryGetDictionary(dict, "Resources", &resources), let resources else { return 0 }
        var xobjects: CGPDFDictionaryRef?
        guard CGPDFDictionaryGetDictionary(resources, "XObject", &xobjects), let xobjects else { return 0 }
        return CGPDFDictionaryGetCount(xobjects)
    }

    // MARK: - C6 单子第三行

    @Test func theThirdLineCountsOnlyPhotosThatReallyExist() async throws {
        try await withStore { _ in
            let (container, ctx) = try E6Test.store()
            _ = container
            let withFile = try E6Test.receipt(ctx, merchant: "Has file")
            withFile.photoFileName = try PhotoStore.save(E6Test.solidImage(.orange))
            let fileGone = try E6Test.receipt(ctx, merchant: "File gone")
            fileGone.photoFileName = UUID().uuidString + ".jpg"            // 库里记着、文件不在（换手机只靠 JSON 备份）
            let noPhoto = try E6Test.receipt(ctx, merchant: "No photo")
            let emptyName = try E6Test.receipt(ctx, merchant: "Empty name")
            emptyName.photoFileName = ""
            try ctx.save()
            let now = E6Test.date(2026, 11, 24)

            func line(_ rows: [finance.Transaction], lang: String) -> String {
                TaxExportModel.make(taxYear: 2026, format: .pdfPhotos, range: .year(2026), rows: rows, now: now, lang: lang).lines[2].1
            }
            #expect(line([withFile, fileGone, noPhoto, emptyName], lang: "zh-Hans") == "有照片的附在小票下面 · 1 张")
            #expect(line([withFile, fileGone, noPhoto, emptyName], lang: "en") == "under its receipt · 1 photo")
            #expect(line([fileGone, noPhoto, emptyName], lang: "zh-Hans") == "这些小票都没拍照片")              // 0 张：字照旧
            #expect(line([fileGone, noPhoto, emptyName], lang: "en") == "none of these has a photo")
            #expect(line([], lang: "zh-Hans") == "这些小票都没拍照片")
            let two = try E6Test.receipt(ctx, merchant: "Second file")
            two.photoFileName = try PhotoStore.save(E6Test.solidImage(.blue))
            #expect(line([withFile, two, fileGone], lang: "en") == "under each receipt · 2 photos")
            // 弹层别的格式不受影响
            let csv = TaxExportModel.make(taxYear: 2026, format: .csv, range: .year(2026), rows: [withFile], now: now, lang: "zh-Hans")
            #expect(csv.lines.map { $0.0 } == ["一行一张", "最后", "发给"])
        }
    }

    // MARK: - PDF：附照片

    @Test func photoPDFHasACoverAndOnePagePerReceiptAndDrawsOnlyThePhotosThatExist() async throws {
        try await withStore { _ in
            let (container, ctx) = try E6Test.fixture()
            _ = container
            let rows = Array(StickerEngine.shoebox(taxYear: 2026, context: ctx).reversed())      // 旧 → 新，23 张
            #expect(rows.count == 23)
            rows[0].photoFileName = try PhotoStore.save(drawn(4032, 3024))
            rows[1].photoFileName = try PhotoStore.save(drawn(3024, 4032, hue: 0.5))
            rows[2].photoFileName = UUID().uuidString + ".jpg"                  // 文件不在：那一页照常一页、不画图
            // rows[3...] 没照片
            try ctx.save()

            let plain = try await ExportEngine.shoeboxPDF(taxYear: 2026, withPhotos: false, context: ctx)
            let plainURL = FileManager.default.temporaryDirectory.appendingPathComponent("plain-\(UUID().uuidString).pdf")
            try FileManager.default.copyItem(at: plain, to: plainURL)
            defer { try? FileManager.default.removeItem(at: plainURL) }
            let withPhotos = try await ExportEngine.shoeboxPDF(taxYear: 2026, withPhotos: true, context: ctx)

            let doc = try #require(PDFDocument(url: withPhotos))
            #expect(doc.pageCount == 1 + 23)                                     // 总览 1 页 + 每张小票 1 页，有没有照片都是
            let text = try raw(withPhotos)
            let plainText = try raw(plainURL)
            #expect(count(of: "/Subtype /Image", in: plainText) == 0)
            #expect(count(of: "/Subtype /Image", in: text) == 2)                // 只画了两张（第三张文件不在）
            // 页 0 = 总览；页 1、2 = 前两张有照片；页 3 = 文件不在；页 4 = 没照片
            let blank = xObjectCount(withPhotos, page: 4)
            #expect(xObjectCount(withPhotos, page: 0) == xObjectCount(plainURL, page: 0))
            #expect(xObjectCount(withPhotos, page: 1) == blank + 1)
            #expect(xObjectCount(withPhotos, page: 2) == blank + 1)
            #expect(xObjectCount(withPhotos, page: 3) == blank)
        }
    }

    @Test func aPDFWithoutAnyPhotoIsTheSameAsThePlainCollection() async throws {
        try await withStore { _ in
            let (container, ctx) = try E6Test.fixture()
            _ = container
            let plain = try await ExportEngine.shoeboxPDF(taxYear: 2026, withPhotos: false, context: ctx)
            let plainText = try raw(plain)
            let plainPages = try #require(PDFDocument(url: plain)).pageCount
            let plainSize = fileSize(plain)
            let plainStrings = (0..<plainPages).map { PDFDocument(url: plain)?.page(at: $0)?.string ?? "" }
            let again = try await ExportEngine.shoeboxPDF(taxYear: 2026, withPhotos: true, context: ctx)     // 夹具的小票一张照片都没有
            let doc = try #require(PDFDocument(url: again))
            #expect(doc.pageCount == plainPages)
            #expect((0..<plainPages).map { doc.page(at: $0)?.string ?? "" } == plainStrings)
            #expect(count(of: "/Subtype /Image", in: try raw(again)) == 0)
            #expect(count(of: "/Subtype /Image", in: plainText) == 0)
            #expect(abs(fileSize(again) - plainSize) < max(plainSize / 50, 1024))      // 除了时间戳 / 文件标识，字节上差不多
        }
    }

    @Test func photosGoIntoThePDFAsJPEGScaledToTwoThousandPixelsAndTheFileIsSmaller() async throws {
        try await withStore { _ in
            let (container, ctx) = try E6Test.fixture()
            _ = container
            let rows = Array(StickerEngine.shoebox(taxYear: 2026, context: ctx).reversed())
            var stored = 0
            for i in 0..<3 {
                let name = try PhotoStore.save(drawn(i == 1 ? 3024 : 4032, i == 1 ? 4032 : 3024, hue: CGFloat(i) * 0.3))
                rows[i].photoFileName = name
                stored += fileSize(try #require(PhotoStore.url(for: name)))
                let size = try pixelSize(of: name)
                #expect(max(size.width, size.height) == 3000)                    // 存的时候已经缩到 3,000
            }
            try ctx.save()
            let url = try await ExportEngine.shoeboxPDF(taxYear: 2026, withPhotos: true, context: ctx)
            let text = try raw(url)
            #expect(count(of: "/Subtype /Image", in: text) == 3)
            #expect(count(of: "/Filter /DCTDecode", in: text) == 3)             // 三张都是按 JPEG 嵌进去的（不是无损位图）
            let widths = imageWidths(text)
            #expect(widths.count == 3)
            #expect(widths.allSatisfy { $0 <= Int(PhotoStore.pdfLongEdge) })     // 横的 2,000 宽，竖的 1,500 宽
            #expect(widths.contains(2000))
            #expect(fileSize(url) < stored)                                      // 比把三张原图原样嵌进去小
        }
    }

    @Test func theTwoRoutesShareOnePageView() async throws {
        try await withStore { _ in
            let (container, ctx) = try E6Test.fixture()
            _ = container
            let rows = Array(StickerEngine.shoebox(taxYear: 2026, context: ctx).reversed())
            rows[0].photoFileName = try PhotoStore.save(drawn(4032, 3024))
            try ctx.save()
            let year = try await ExportEngine.shoeboxPDF(taxYear: 2026, withPhotos: true, context: ctx)
            let yearURL = FileManager.default.temporaryDirectory.appendingPathComponent("route-year-\(UUID().uuidString).pdf")
            try FileManager.default.copyItem(at: year, to: yearURL)
            defer { try? FileManager.default.removeItem(at: yearURL) }
            let range = try await ExportEngine.shoeboxRangePDF(rows: rows, range: StickerEngine.taxYearRange(2026), withPhotos: true,
                                                               fileName: "route-range-\(UUID().uuidString).pdf")
            defer { try? FileManager.default.removeItem(at: range) }

            let a = try #require(PDFDocument(url: yearURL)), b = try #require(PDFDocument(url: range))
            #expect(a.pageCount == 1 + 23 && b.pageCount == a.pageCount)
            // 总览页头上的字不同（税年 / 区间），之后每一页（小票 + 照片）两条路出来的字一样、图一样多
            #expect(a.page(at: 0)?.string != b.page(at: 0)?.string)
            for i in 1..<a.pageCount {
                #expect(a.page(at: i)?.string == b.page(at: i)?.string)
                #expect(xObjectCount(yearURL, page: i) == xObjectCount(range, page: i))
            }
            #expect(xObjectCount(yearURL, page: 1) == xObjectCount(range, page: 1))
            #expect(count(of: "/Subtype /Image", in: try raw(range)) == 1)
            // 排页函数本身也只有一个
            let pages = ExportEngine.shoeboxPages(cover: ShoeboxCoverPage.forRange(rows: rows, from: StickerEngine.taxYearRange(2026).lowerBound,
                                                                                    lastDay: StickerEngine.taxYearRange(2026).lowerBound, lang: "en"),
                                                  rows: rows, taxYearOf: { _ in 2026 }, withPhotos: false, lang: "en")
            #expect(pages.count == 1 + rows.count)
        }
    }

    // MARK: - 照片框

    /// 一页（总览之外）画成 595.28 × 841.89 的位图，返回「最底下一行不是白的」那一行（从上数，点）和整页的 UIImage。
    private func renderPage(_ page: ShoeboxReceiptPage) throws -> UIImage {
        let renderer = ImageRenderer(content: page
            .frame(width: ExportEngine.pdfPageSize.width, height: ExportEngine.pdfPageSize.height)
            .environment(\.colorScheme, .light))
        renderer.scale = 1
        renderer.proposedSize = ProposedViewSize(ExportEngine.pdfPageSize)
        return try #require(renderer.uiImage)
    }

    /// 最下面一行有「不是白」像素的行号（从上数，1 像素 = 1 点）；整页全白 = -1。
    private func lastInkRow(_ image: UIImage) throws -> Int {
        let cg = try #require(image.cgImage)
        let w = cg.width, h = cg.height
        var data = [UInt8](repeating: 255, count: w * h * 4)
        let ctx = try #require(CGContext(data: &data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                         space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        for y in stride(from: h - 1, through: 0, by: -1) {
            for x in 0..<w {
                let o = (y * w + x) * 4
                if data[o] < 200 || data[o + 1] < 200 || data[o + 2] < 200 { return y }
            }
        }
        return -1
    }

    @Test func thePhotoBoxIsBiggerThanBeforeAndFitsInsideThePage() throws {
        let page = ExportEngine.pdfPageSize
        // 比原来的固定框（420 × 460）大，量出来约 500 × 540
        #expect(ShoeboxPDFLayout.photoBoxWidth > 420)
        #expect(ShoeboxPDFLayout.photoBoxHeight > 460)
        // 放得下：左右各留 sideMargin；竖着 上边 + 小票 + 间隔 + 照片框 + 下边距 正好等于页高
        #expect(ShoeboxPDFLayout.photoBoxWidth + 2 * ShoeboxPDFLayout.sideMargin <= page.width + 0.001)
        let used = ShoeboxPDFLayout.topInset + ShoeboxPDFLayout.receiptHeight + ShoeboxPDFLayout.spacing
            + ShoeboxPDFLayout.photoBoxHeight + ShoeboxPDFLayout.bottomMargin
        #expect(abs(used - page.height) < 0.001)

        // 小票那一块画出来的真高度和常数一致（核对 `receiptHeight` 是量出来的）：夹具里 23 张一行的小票，中英各一遍
        let (container, ctx) = try E6Test.fixture()
        _ = container
        let rows = Array(StickerEngine.shoebox(taxYear: 2026, context: ctx).reversed())
        for lang in ["zh-Hans", "en"] {
            for (i, tx) in rows.enumerated() {
                let model = ShoeboxReceiptModel(tx, index: i + 1, of: rows.count, taxYear: 2026, lang: lang)
                let r = ImageRenderer(content: ShoeboxReceiptCard(model: model, lang: lang).environment(\.colorScheme, .light))
                r.scale = 1
                let size = try #require(r.uiImage).size
                #expect(size.width == ShoeboxPDFLayout.receiptWidth)
                #expect(abs(size.height - ShoeboxPDFLayout.receiptHeight) < 0.5)
            }
        }
    }

    @Test func aTallPhotoFillsTheWholeBoxAndNeverRunsOffThePage() async throws {
        try await withStore { _ in
            let (container, ctx) = try E6Test.fixture()
            _ = container
            let rows = Array(StickerEngine.shoebox(taxYear: 2026, context: ctx).reversed())
            // 一张又高又深的照片（3:4 竖的）：框里最底下的一行就是 1 点黑框
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true
            let tall = UIGraphicsImageRenderer(size: CGSize(width: 3000, height: 4000), format: format).image { c in
                UIColor.darkGray.setFill()
                c.fill(CGRect(x: 0, y: 0, width: 3000, height: 4000))
            }
            let jpeg = try #require(tall.jpegData(compressionQuality: 0.8))
            let photo = try #require(UIImage(data: jpeg))

            // 1) 一行的小票：照片框顶到页面剩下的地方，下边留 bottomMargin
            let normal = try renderPage(ShoeboxReceiptPage(model: ShoeboxReceiptModel(rows[0], index: 1, of: 23, taxYear: 2026, lang: "en"),
                                                           photo: photo, lang: "en"))
            let bottom = try lastInkRow(normal)
            let expected = ExportEngine.pdfPageSize.height - ShoeboxPDFLayout.bottomMargin
            #expect(abs(CGFloat(bottom) - expected) <= 2)

            // 2) 小票换行变高（长店名 + 长报税备注）：照片框自己缩，一样不出页、不压到下边距
            let long = try E6Test.receipt(ctx, merchant: "A very long merchant name that will surely wrap onto more than one line in the receipt row",
                                          date: E6Test.date(2026, 9, 1))
            long.taxNote = "A very long tax note that goes on and on and on for many words to force the sub line to wrap around"
            let tallReceipt = try renderPage(ShoeboxReceiptPage(model: ShoeboxReceiptModel(long, index: 1, of: 1, taxYear: 2026, lang: "en"),
                                                                photo: photo, lang: "en"))
            let bottomLong = try lastInkRow(tallReceipt)
            #expect(CGFloat(bottomLong) <= expected + 2)
            #expect(bottomLong > 0)
        }
    }

    // MARK: - PhotoStore.loadForPDF

    @Test func loadForPDFScalesBigPhotosAndKeepsSmallOnes() async throws {
        try await withStore { dir in
            let big = try PhotoStore.save(drawn(4032, 3024))
            #expect(try pixelSize(of: big).width == 3000)
            let scaled = try #require(PhotoStore.loadForPDF(big))
            #expect(pixels(scaled).width == 2000 && pixels(scaled).height == 1500)

            let small = try PhotoStore.save(drawn(1200, 800))
            let kept = try #require(PhotoStore.loadForPDF(small))
            #expect(pixels(kept).width == 1200 && pixels(kept).height == 800)

            #expect(PhotoStore.loadForPDF("missing.jpg") == nil)
            #expect(PhotoStore.loadForPDF("../" + big) == nil)
            #expect(PhotoStore.loadForPDF("") == nil)

            // 老文件：像素 3000 × 2000、带 EXIF「向右转」的标记（没把方向画进像素）⇒ 交出去的是转正后的 1333 × 2000
            let raw = drawn(3000, 2000)
            let oriented = UIImage(cgImage: try #require(raw.cgImage), scale: 1, orientation: .right)
            let oldName = UUID().uuidString + ".jpg"
            try #require(oriented.jpegData(compressionQuality: 0.85)).write(to: dir.appendingPathComponent(oldName))
            let turned = try #require(PhotoStore.loadForPDF(oldName))
            let t = pixels(turned)
            #expect(t.width < t.height)
            #expect(t.height == 2000)
        }
    }
}
