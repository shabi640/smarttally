//
//  SmallAmountBoxTests.swift
//  下一版 · 小屏 1.6（设计 DA §5 44 英，A1，所有者已点头）：窄屏上大金额框左边那串小字（「£ GBP · from current account」）和大数放不下一行时，
//  大数不缩、不让；左边小字在「 · 」处折成两行（「£ GBP ·」/「from current account」），最后一行和大数底对齐；只有大数自己比框宽才缩（下限 0.5）。
//  402 及更宽永远是原来的一行（大数 minimumScaleFactor 0.5）。DA §6 第 3 条（9 位数把整页撑宽）不在这一轮。
//
//  钉住：
//  ① 左边小字在 SE / iPhone 16 上怎么折（真字体量宽：框里字宽 = 页内容宽 − 3 × 2 − 17 × 2，减去大数宽和 8 的空）；
//  ② 实际渲染（ImageRenderer）：窄屏上放不下的框，大数那一块像素和只有短字时逐点相同（= 大数没缩、没让）；402 上同一对字大数照旧被缩（原来的行为）；
//     放得下的框窄屏上和 402 上逐点相同（一行，一个像素不变）。
//  跑法：bash scripts/v7/test.sh financeTests/SmallAmountBoxTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("小屏 · 大金额框 A1", .v7Serial)
struct SmallAmountBoxTests {

    private let small = STType.mono(11, lh: 1, em: 0.24)
    private let big = STType.display(56, lh: 1, em: 0.01)
    private let long = "£ GBP · from current account"

    // MARK: 左边小字怎么折

    private func leftRows(inner: CGFloat, number: String) -> [String] {
        let space = STMeasure.width(" ", small)
        let atoms = STFold.atoms(long)
        let ws = atoms.map { STMeasure.width($0.text, small) }
        let avail = inner - 8 - STMeasure.width(number, big)
        let f = STFold.flow(atoms: atoms, widths: ws, space: space, maxWidth: avail)
        return f.ranges.map { r in
            r.map { i in atoms[i].text + (i < r.upperBound - 1 && atoms[i].gapAfter ? " " : "") }.joined()
        }
    }

    // 页内容宽：SE 343、iPhone 16 361；框里字宽 = 页内容宽 − 3 × 2（边）− 17 × 2（内边距）
    @Test(arguments: [343.0, 361.0])
    func leftFoldsAtTheDotAndTheNumberKeepsItsSize(_ page: Double) {
        let inner = CGFloat(page) - 6 - 34
        #expect(leftRows(inner: inner, number: "200") == ["£ GBP ·", "from current account"])
        #expect(STMeasure.width("£ GBP · from current account", small) + 8 + STMeasure.width("200", big) > inner)   // 一行确实放不下
    }

    // MARK: 实际渲染

    /// 放进真窗口里排一遍再画（ImageRenderer 不给高度、大数会按另一套提议排，不像真页面）。
    private func render(_ currency: String, _ amount: String, width: CGFloat, narrow: Bool) -> UIImage? {
        let v = STAmountBox(currency: currency, amount: amount)
            .padding(8)
            .frame(width: width + 16)
            .background(Color.white)
            .environment(\.stEnglish, true)
            .environment(\.stNarrow, narrow)
        let host = UIHostingController(rootView: v)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: width + 16, height: 600))
        window.rootViewController = host
        window.makeKeyAndVisible()
        let size = host.sizeThatFits(in: CGSize(width: width + 16, height: 600))
        host.view.frame = CGRect(origin: .zero, size: size)
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 2
        let renderer = UIGraphicsImageRenderer(size: size, format: fmt)
        // 同一个进程里第一次画会差几个字节（字体 / 图层暖机），先画一遍扔掉
        _ = renderer.image { _ in host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true) }
        let img = renderer.image { _ in host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true) }
        window.isHidden = true
        return img
    }

    /// 图的右边 `rightPoints` 宽那一条（大数在那里）的原始像素。
    private func strip(_ img: UIImage, rightPoints: CGFloat) -> [UInt8] {
        guard let cg = img.cgImage else { return [] }
        let scale = img.scale
        let x = cg.width - Int(rightPoints * scale)
        guard let crop = cg.cropping(to: CGRect(x: x, y: 0, width: cg.width - x, height: cg.height)) else { return [] }
        let w = crop.width, h = crop.height
        var data = [UInt8](repeating: 0, count: w * h * 4)
        let ctx = CGContext(data: &data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        ctx?.draw(crop, in: CGRect(x: 0, y: 0, width: w, height: h))
        return data
    }

    @Test func narrowKeepsTheBigNumberAtFullSizeWhenTheLeftFolds() throws {
        let short = try #require(render("£ GBP", "200", width: 343, narrow: true))
        let folded = try #require(render(long, "200", width: 343, narrow: true))
        // 大数那一条（右边 110 点）逐像素相同 = 大数没缩、没让
        let a = strip(short, rightPoints: 110), b = strip(folded, rightPoints: 110)
        #expect(!a.isEmpty)
        #expect(a == b)
    }

    @Test func wideKeepsTheBigNumberAtFullSizeWhenTheDottedLeftFolds() throws {
        // 402 及更宽（表二第 9 项，44 英）：左边带「 · 」的和窄屏一样，大数不缩、左边折行（原来大数被缩到约 76%）
        let short = try #require(render("£ GBP", "200", width: 343, narrow: false))
        let folded = try #require(render(long, "200", width: 343, narrow: false))
        #expect(strip(short, rightPoints: 110) == strip(folded, rightPoints: 110))
        let narrow = try #require(render(long, "200", width: 343, narrow: true))
        #expect(folded.pngData() == narrow.pngData())
    }

    @Test func wideWithoutDotStillShrinksTheNumberLikeBefore() throws {
        // 左边不带「 · 」又放不下：402 及更宽还是原来的一行（大数被缩）；窄屏才走折行那一支
        let left = "£ GBP / MONTH FROM CURRENT ACCOUNT"
        let short = try #require(render("£ GBP", "200", width: 343, narrow: false))
        let crowded = try #require(render(left, "200", width: 343, narrow: false))
        #expect(strip(short, rightPoints: 110) != strip(crowded, rightPoints: 110))
    }

    @Test func aBoxThatFitsIsIdenticalOnNarrowAndWide() throws {
        let n = try #require(render("£ GBP", "200", width: 343, narrow: true))
        let w = try #require(render("£ GBP", "200", width: 343, narrow: false))
        #expect(n.pngData() == w.pngData())
        let n2 = try #require(render("£ GBP · from account", "20", width: 370, narrow: true))
        let w2 = try #require(render("£ GBP · from account", "20", width: 370, narrow: false))
        #expect(n2.pngData() == w2.pngData())
    }

    @Test func heightDoesNotChangeWhenTheLeftFolds() throws {
        let a = try #require(render("£ GBP", "200", width: 343, narrow: true))
        let b = try #require(render(long, "200", width: 343, narrow: true))
        #expect(a.size == b.size)
    }
}
