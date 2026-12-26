//
//  PhotoStoreTests.swift
//  financeTests · v7 引擎 E6 的照片仓「存」这一步：长边超过 `PhotoStore.maxLongEdge` 的等比缩小、不够的不放大、
//  带方向的把方向画进像素、不带定位等元数据。图都是现画的，存在临时目录里，跑完删。
//

import Testing
import Foundation
import ImageIO
import UIKit
@testable import finance

@Suite(.v7Serial)
@MainActor
struct PhotoStoreSaveTests {

    // MARK: - 小工具

    /// 现画一张图：`pixels` 是像素宽高，`scale` 是 UIImage 的倍数（size = 像素 / scale）。
    private func drawn(pixels: CGSize, scale: CGFloat = 1, _ draw: (CGContext, CGSize) -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        let points = CGSize(width: pixels.width / scale, height: pixels.height / scale)
        return UIGraphicsImageRenderer(size: points, format: format).image { ctx in
            draw(ctx.cgContext, points)
        }
    }

    /// 一张渐变图（不是纯色）。
    private func gradient(_ width: Int, _ height: Int, scale: CGFloat = 1) -> UIImage {
        drawn(pixels: CGSize(width: width, height: height), scale: scale) { cg, size in
            let colors = [UIColor.red.cgColor, UIColor.blue.cgColor] as CFArray
            let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1])!
            cg.drawLinearGradient(g, start: .zero, end: CGPoint(x: size.width, y: size.height), options: [])
        }
    }

    private func withTempStore<T>(_ body: () throws -> T) rethrows -> T {
        let dir = E6Test.tempDirectory("photostore-save")
        PhotoStore.directoryOverride = dir
        defer { PhotoStore.directoryOverride = nil; try? FileManager.default.removeItem(at: dir) }
        return try body()
    }

    private func properties(of name: String) throws -> [CFString: Any] {
        let url = try #require(PhotoStore.url(for: name))
        let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        return try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
    }

    /// 存好的文件里的像素宽高（直接问 ImageIO，不经 UIImage，所以不受 EXIF 方向影响）。
    private func pixelSize(of name: String) throws -> (width: Int, height: Int) {
        let props = try properties(of: name)
        let w = try #require(props[kCGImagePropertyPixelWidth] as? Int)
        let h = try #require(props[kCGImagePropertyPixelHeight] as? Int)
        return (w, h)
    }

    /// 存好的文件解出来的原始像素里，第 `y` 行（从上数）第 `x` 列那个点的 (r, g, b)——不应用 EXIF 方向。
    private func rawPixel(of name: String, x: Int, y: Int) throws -> (r: Int, g: Int, b: Int) {
        let url = try #require(PhotoStore.url(for: name))
        let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        let cg = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        var pixel = [UInt8](repeating: 0, count: 4)
        let ctx = try #require(CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                         space: CGColorSpaceCreateDeviceRGB(),
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.draw(cg, in: CGRect(x: -x, y: -(cg.height - 1 - y), width: cg.width, height: cg.height))
        return (Int(pixel[0]), Int(pixel[1]), Int(pixel[2]))
    }

    // MARK: - 缩到长边 3,000

    @Test func longEdgeOverTheLimitIsScaledDownKeepingTheAspectRatio() throws {
        try withTempStore {
            let wide = try PhotoStore.save(gradient(4000, 3000))
            let wideSize = try pixelSize(of: wide)
            #expect(wideSize.width == 3000)
            #expect(wideSize.height == 2250)

            let tall = try PhotoStore.save(gradient(3000, 4500))
            let tallSize = try pixelSize(of: tall)
            #expect(tallSize.width == 2000)
            #expect(tallSize.height == 3000)
        }
        #expect(PhotoStore.maxLongEdge == 3000)
    }

    @Test func imagesThatAreNotOverTheLimitKeepTheirPixelSize() throws {
        try withTempStore {
            let small = try PhotoStore.save(gradient(2000, 1000))
            let smallSize = try pixelSize(of: small)
            #expect(smallSize.width == 2000)
            #expect(smallSize.height == 1000)

            // 刚好 3,000：不算超过，原样
            let edge = try PhotoStore.save(gradient(3000, 2000))
            let edgeSize = try pixelSize(of: edge)
            #expect(edgeSize.width == 3000)
            #expect(edgeSize.height == 2000)
        }
    }

    @Test func limitIsCountedInPixelsNotPoints() throws {
        try withTempStore {
            // 1500×1000 点 × 3 倍 = 4500×3000 像素：照像素算，缩到 3000×2000
            let image = gradient(4500, 3000, scale: 3)
            #expect(image.size.width == 1500)
            let name = try PhotoStore.save(image)
            let size = try pixelSize(of: name)
            #expect(size.width == 3000)
            #expect(size.height == 2000)

            // 600×400 点 × 2 倍 = 1200×800 像素：没超过，别按点数放大或缩小
            let small = try PhotoStore.save(gradient(1200, 800, scale: 2))
            let smallSize = try pixelSize(of: small)
            #expect(smallSize.width == 1200)
            #expect(smallSize.height == 800)
        }
    }

    // MARK: - 方向画进像素

    @Test func orientationIsBakedIntoThePixels() throws {
        try withTempStore {
            // 原始像素 400×200：左半红、右半蓝。方向 .right = 顺时针转 90° 才是正的：
            // 看到的样子是 200×400，原来的左半（红）在上、右半（蓝）在下。
            let raw = drawn(pixels: CGSize(width: 400, height: 200)) { cg, size in
                cg.setFillColor(UIColor.red.cgColor)
                cg.fill(CGRect(x: 0, y: 0, width: size.width / 2, height: size.height))
                cg.setFillColor(UIColor.blue.cgColor)
                cg.fill(CGRect(x: size.width / 2, y: 0, width: size.width / 2, height: size.height))
            }
            let rotated = UIImage(cgImage: try #require(raw.cgImage), scale: 1, orientation: .right)
            #expect(rotated.size.width == 200)
            #expect(rotated.size.height == 400)

            let name = try PhotoStore.save(rotated)
            let size = try pixelSize(of: name)
            #expect(size.width == 200)
            #expect(size.height == 400)
            // 不靠 EXIF 方向标记：没有标记，或标记是「正」（1）
            let tag = try properties(of: name)[kCGImagePropertyOrientation] as? Int
            #expect(tag == nil || tag == 1)
            let top = try rawPixel(of: name, x: 100, y: 50)
            let bottom = try rawPixel(of: name, x: 100, y: 350)
            #expect(top.r > 200 && top.b < 60)
            #expect(bottom.b > 200 && bottom.r < 60)
        }
    }

    @Test func orientedImageOverTheLimitIsTurnedAndScaled() throws {
        try withTempStore {
            // 原始 4000×3000、方向 .right ⇒ 看到的是 3000×4000，长边 4000 缩到 3000 ⇒ 2250×3000
            let raw = gradient(4000, 3000)
            let rotated = UIImage(cgImage: try #require(raw.cgImage), scale: 1, orientation: .right)
            let name = try PhotoStore.save(rotated)
            let size = try pixelSize(of: name)
            #expect(size.width == 2250)
            #expect(size.height == 3000)
        }
    }

    // MARK: - 不带定位

    @Test func gpsFromTheSourceFileIsNotCarriedIntoTheSavedPhoto() throws {
        try withTempStore {
            // 现造一张带 GPS 的 JPEG，当成相机 / 相册给的那张
            let source = gradient(800, 600)
            let data = NSMutableData()
            let dest = try #require(CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil))
            let gps: [CFString: Any] = [kCGImagePropertyGPSLatitude: 51.5007, kCGImagePropertyGPSLatitudeRef: "N",
                                        kCGImagePropertyGPSLongitude: 0.1246, kCGImagePropertyGPSLongitudeRef: "W"]
            CGImageDestinationAddImage(dest, try #require(source.cgImage), [kCGImagePropertyGPSDictionary: gps] as CFDictionary)
            #expect(CGImageDestinationFinalize(dest))

            // 先确认造出来的那张真的带 GPS（不然下面的断言什么也没证明）
            let sourceImage = try #require(CGImageSourceCreateWithData(data, nil))
            let sourceProps = try #require(CGImageSourceCopyPropertiesAtIndex(sourceImage, 0, nil) as? [CFString: Any])
            #expect(sourceProps[kCGImagePropertyGPSDictionary] != nil)

            let image = try #require(UIImage(data: data as Data))
            let name = try PhotoStore.save(image)
            let saved = try properties(of: name)
            #expect(saved[kCGImagePropertyGPSDictionary] == nil)
        }
    }
}
