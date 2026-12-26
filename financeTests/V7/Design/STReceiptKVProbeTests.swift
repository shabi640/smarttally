//
//  STReceiptKVProbeTests.swift
//  v7 设计层 · `.rc .kv` 行高探针：UIHostingController 量 STReceiptKV 单行 / 值折两行 / 长键只折值的实际高度，
//  和稿图 PNG 量出来的比（29.5 / 47.0，见 STReceiptKV.swift 文件头「行高」与 K2-NOTES ⑨）。
//  总控 11-10：数字钉成 #expect（探针第一版只打印，量出键误折行的真相后收口）。
//  V2B 11-11：组件改到 kit.css 末尾「单子的行」三条（间隙 12、键不折行、值靠右折行）——
//    · 原来只打印的「长键」那一行（Changed your mind? · 38 英文稿的原句）现在断言 47.0（键一行、值两行），原来打印的「键折两行」高度删了（键不再折）；
//    · 新加 `layoutFollowsKitRules`：ImageRenderer 画成位图量墨迹 —— 键那一栏第二行没有墨迹（键没折）、值第二行的墨迹贴右边（靠右）、
//      值的墨迹从键右边 12 以外开始（间隙）。
//

import Testing
import Foundation
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("kv 行高探针", .serialized, .v7Serial)
struct STReceiptKVProbeTests {
    private func height<V: View>(_ v: V, width: CGFloat) -> CGFloat {
        let hc = UIHostingController(rootView: v.frame(width: width))
        hc.view.setNeedsLayout(); hc.view.layoutIfNeeded()
        return hc.sizeThatFits(in: CGSize(width: width, height: 10_000)).height
    }

    @Test func probeHeights() {
        let w: CGFloat = 338   // 62 弹层里小票内宽（402 − 2×20 − 2×12）量级；只要值能折成两行就行
        let vt = STType.mono(11, lh: 1.6), kt = STType.sans(.bold, 12, lh: 1.6)
        let v1 = "refills on payday · £995 left this period"
        let v2 = "prints after closing on 12.19 · called the \"11.20 period\""
        let kv1 = height(STReceiptKV(k: "Power", v: v1), width: w)
        let kv2 = height(STReceiptKV(k: "Statement", v: v2), width: w)
        let kvK2 = height(STReceiptKV(k: "Changed your mind?", v: "undo from the last 20 history items"), width: w)
        let t1 = height(STRich.plain(v1).stType(vt), width: w)
        let t2 = height(STRich.plain(v2).stType(vt), width: 230)
        let k1 = height(STRich.plain("Power").stType(kt), width: w)
        print("PROBE kv1=\(kv1) kv2=\(kv2) kvK2=\(kvK2) | text1=\(t1) text2=\(t2) key1=\(k1)")
        #expect(kv1 > 0 && kv2 > kv1)
        // 稿图 PNG 量的：单行 29.5、值折两行 47.0（= 29.5 + 一行值 17.5）；@3x 排版落在 1/3 pt 格上。
        // 11-10 之前这里是 47.67：键被收到 CoreText 量的 min-content 后 greedyTail 折到第二行，多出一个键行（见 STFlexRow.minSlack）。
        #expect(abs(kv1 - 29.5) <= 0.34, "单行 kv \(kv1)")
        #expect(abs(kv2 - 47.0) <= 0.5, "值折两行的 kv \(kv2)")
        #expect(abs((kv2 - kv1) - t1) <= 0.34, "两行比单行只多一行值：\(kv2 - kv1) vs 值一行 \(t1)")
        #expect(abs(t2 - 2 * t1) <= 0.34 && abs(k1 - 19.2) <= 0.34)
        // V2B：38 英文稿那一行 —— 键一行不折、值折两行（新稿图 png-en/38-del-bill-*），行高同值两行 47.0。
        #expect(abs(kvK2 - 47.0) <= 0.5, "长键只折值的 kv \(kvK2)")
    }

    /// 墨迹的外框（pt）：在 x ∈ xs、y ∈ ys 范围里找深色像素（RGB 之和 < 300）。没有墨迹返回 nil。
    private func ink(_ img: CGImage, scale: CGFloat, xs: ClosedRange<CGFloat>, ys: ClosedRange<CGFloat>) -> CGRect? {
        let w = img.width, h = img.height
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        buf.withUnsafeMutableBytes { p in
            guard let ctx = CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        var minX = Int.max, maxX = Int.min, minY = Int.max, maxY = Int.min
        let x0 = max(0, Int(xs.lowerBound * scale)), x1 = min(w - 1, Int(xs.upperBound * scale))
        let y0 = max(0, Int(ys.lowerBound * scale)), y1 = min(h - 1, Int(ys.upperBound * scale))
        guard x0 <= x1, y0 <= y1 else { return nil }
        for y in y0...y1 {
            for x in x0...x1 {
                let i = (y * w + x) * 4
                if Int(buf[i]) + Int(buf[i + 1]) + Int(buf[i + 2]) < 300 {
                    minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
                }
            }
        }
        guard minX <= maxX else { return nil }
        return CGRect(x: CGFloat(minX) / scale, y: CGFloat(minY) / scale,
                      width: CGFloat(maxX - minX + 1) / scale, height: CGFloat(maxY - minY + 1) / scale)
    }

    @Test func layoutFollowsKitRules() throws {
        let w: CGFloat = 338, scale: CGFloat = 2
        let k = "Changed your mind?", v = "undo from the last 20 history items"
        let kw = STMeasure.width(k, STType.sans(.bold, 12, lh: 1.6))
        let r = ImageRenderer(content: STReceiptKV(k: k, v: v, divider: false).frame(width: w).background(Color.white))
        r.scale = scale
        let img = try #require(r.cgImage)
        let hpt = CGFloat(img.height) / scale
        // 第一行（键与值第一行）的墨迹在 4 + 19.2 之内；第二行从 24 往下。
        let keyLine2 = ink(img, scale: scale, xs: 0...(kw - 1), ys: 25...(hpt - 1))
        let valueLine1 = ink(img, scale: scale, xs: 0...(w - 1), ys: 0...23)
        let valueLine2 = ink(img, scale: scale, xs: 0...(w - 1), ys: 25...(hpt - 1))
        let keyInk = ink(img, scale: scale, xs: 0...(kw + 2), ys: 0...23)
        print("PROBE kw=\(kw) keyInk=\(String(describing: keyInk)) line1=\(String(describing: valueLine1)) line2=\(String(describing: valueLine2)) h=\(hpt)")
        // 键不折：键那一栏第二行一点墨迹都没有。
        #expect(keyLine2 == nil, "键折行了：键那一栏第二行有墨迹")
        // 值折了第二行，且靠右：第二行墨迹的右缘贴着行右边（右边留的只有字形自己的侧边距，< 2pt）。
        let l2 = try #require(valueLine2, "值没折行")
        #expect(l2.maxX > w - 2, "值第二行没靠右：右缘 \(l2.maxX)")
        #expect(l2.minX > kw + 12, "值第二行伸进了键那一栏：左缘 \(l2.minX)")
        // 间隙 12：第一行里键右边 12 以内没有值的墨迹（键墨迹的右缘 ≤ 键宽）。
        let l1 = try #require(valueLine1)
        let gapInk = ink(img, scale: scale, xs: (kw + 1)...(kw + 11), ys: 0...23)
        #expect(gapInk == nil, "键和值之间不到 12：\(String(describing: gapInk))")
        #expect(l1.maxX > w - 2, "值第一行没贴右：右缘 \(l1.maxX)")
    }
}
