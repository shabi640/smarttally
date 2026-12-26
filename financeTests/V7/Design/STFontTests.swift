//
//  STFontTests.swift
//  v7 设计层 · 字体实测（在模拟器上跑：bash scripts/v7/test.sh financeTests/V7/Design）
//
//  要证明的事：
//  ① 四个字体文件都进了 App bundle、Info.plist 的 UIAppFonts 登记了；
//  ② Anton / Space Mono 400 / 700 / Noto Sans SC 变量字体能按 PostScript 名实例化；
//  ③ Noto Sans SC 的 400 / 500 / 700 / 900 四档真的拿得到（wght 轴的值对上），而且画出来墨量逐档变多 ——
//     900 不是 400 的回落（ImageRenderer 渲同一个字、统计 alpha）。
//  数字写到 /tmp/v7-design-probe/font-report.txt（DESIGN-NOTES §3 引用）。
//

import Testing
import Foundation
import SwiftUI
import UIKit
import CoreText
@testable import finance

@MainActor
@Suite("ST 字体", .v7Serial)
struct STFontTests {
    static let reportDir = URL(fileURLWithPath: "/tmp/v7-design-probe")

    @Test func bundleAndInfoPlist() throws {
        let listed = Bundle.main.object(forInfoDictionaryKey: "UIAppFonts") as? [String] ?? []
        for name in ST.Font.fileNames {
            #expect(listed.contains(name), "UIAppFonts 缺 \(name)")
            #expect(ST.Font.fontURL(name) != nil, "bundle 里找不到 \(name)")
        }
    }

    @Test func postScriptNamesResolve() throws {
        ST.Font.registerIfNeeded()
        for ps in [ST.Font.antonName, ST.Font.monoName, ST.Font.monoBoldName, ST.Font.notoName] {
            #expect(ST.Font.isAvailable(ps), "字体不在：\(ps)")
            #expect(UIFont(name: ps, size: 20) != nil, "UIFont(name:) 拿不到 \(ps)")
        }
    }

    @Test func notoFourWeightsAreReal() throws {
        ST.Font.registerIfNeeded()
        var lines: [String] = []
        var inks: [CGFloat: Double] = [:]
        for w in ST.Font.SansWeight.allCases {
            let f = ST.Font.ctSans(40, w)
            let ps = CTFontCopyPostScriptName(f) as String
            let variation = (CTFontCopyVariation(f) as? [Int: Double]) ?? [:]
            let wght = variation[ST.Font.wghtTag] ?? -1
            #expect(ps.hasPrefix("NotoSansSC"), "字重 \(w.axisValue) 回落到了 \(ps)")
            #expect(abs(wght - Double(w.axisValue)) < 0.5, "wght 轴 = \(wght)，应为 \(w.axisValue)")
            let ink = Self.ink(Text(verbatim: "街").font(ST.Font.sans(40, w)))
            inks[w.axisValue] = ink
            lines.append("sans \(Int(w.axisValue))  ps=\(ps)  wght=\(wght)  ink(街 @40pt, scale 2)=\(String(format: "%.1f", ink))")
        }
        let i400 = inks[400] ?? 0, i500 = inks[500] ?? 0, i700 = inks[700] ?? 0, i900 = inks[900] ?? 0
        #expect(i400 > 0)
        #expect(i500 > i400, "500 不比 400 重")
        #expect(i700 > i500, "700 不比 500 重")
        #expect(i900 > i700, "900 不比 700 重")
        #expect(i900 > i400 * 1.3, "900 和 400 的墨量差太小：可能拿到的是同一档")
        lines.append(String(format: "ratio 900/400 = %.3f", i900 / max(i400, 1)))
        // 等宽字里的汉字按稿图回落到 Noto Sans SC 同字重
        let monoBoldCJK = Self.ink(Text(verbatim: "街").font(ST.Font.mono(40, bold: true)))
        lines.append(String(format: "mono bold 里的「街」ink = %.1f（应 ≈ sans 700 的 %.1f）", monoBoldCJK, i700))
        #expect(abs(monoBoldCJK - i700) / max(i700, 1) < 0.02, "等宽字里的汉字没回落到 Noto Sans SC 700")
        // Anton / Space Mono 本身
        for (name, font) in [("Anton", CTFontCreateWithName(ST.Font.antonName as CFString, 20, nil)),
                             ("SpaceMono", CTFontCreateWithName(ST.Font.monoName as CFString, 20, nil)),
                             ("SpaceMono-Bold", CTFontCreateWithName(ST.Font.monoBoldName as CFString, 20, nil))] {
            lines.append("\(name): ps=\(CTFontCopyPostScriptName(font)) ascent=\(CTFontGetAscent(font)) descent=\(CTFontGetDescent(font)) @20pt")
        }
        try? FileManager.default.createDirectory(at: Self.reportDir, withIntermediateDirectories: true)
        try? (lines.joined(separator: "\n") + "\n").write(to: Self.reportDir.appendingPathComponent("font-report.txt"), atomically: true, encoding: .utf8)
    }

    /// 渲一段字（scale 2），统计 alpha 之和（墨量）。
    static func ink<V: View>(_ v: V) -> Double {
        let r = ImageRenderer(content: v.foregroundStyle(Color.black).fixedSize())
        r.scale = 2
        guard let cg = r.cgImage else { return 0 }
        let w = cg.width, h = cg.height
        var data = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return 0 }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        var s = 0.0
        for i in stride(from: 3, to: data.count, by: 4) { s += Double(data[i]) / 255 }
        return s
    }
}
