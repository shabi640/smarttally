//
//  SmallFoldRows.swift —— 小屏这一批的单测共用的小工具：按真实字体量宽（`STMeasure`）把一句话交给 `STFold.flow` 排成一行一行，返回每一行的字。
//

import SwiftUI
import UIKit
@testable import finance

@MainActor
enum SmallFoldRows {
    static func rows(_ text: String, _ style: STType, blocks: [String] = [], in maxWidth: CGFloat, orphans: Bool = false) -> [String] {
        let atoms = STFold.atoms(text, blocks: blocks)
        let space = STMeasure.width(" ", style)
        let f = STFold.flow(atoms: atoms, widths: atoms.map { STMeasure.width($0.text, style) }, space: space, maxWidth: maxWidth, avoidOrphan: orphans)
        return f.ranges.map { r in
            r.map { i in atoms[i].text + (i < r.upperBound - 1 && atoms[i].gapAfter ? " " : "") }.joined()
        }
    }

    /// 一个视图在宽 `width` 里排出来的高（`UIHostingController`）；`narrow` 对应环境值 `\.stNarrow`。
    static func height<V: View>(_ v: V, width: CGFloat, narrow: Bool = true, english: Bool = true) -> CGFloat {
        let host = UIHostingController(rootView: v.frame(width: width, alignment: .leading)
            .environment(\.stNarrow, narrow).environment(\.stEnglish, english))
        return host.sizeThatFits(in: CGSize(width: width, height: 10_000)).height
    }

    /// 一个视图放进真窗口里排一遍再画成 PNG（同 `SmallShortcutsGuideTests.render`）：白字黑底，四周各留 8，所以视图拿到的可用宽正好是 `width`（高度不限：裸 `Text` 放进去不会被截成「…」，同界面里真实的栈）；`narrow` / `english` 对应环境值。
    static func render<V: View>(_ v: V, width: CGFloat, narrow: Bool = true, english: Bool = true) -> Data? {
        let root = v.fixedSize(horizontal: false, vertical: true).foregroundStyle(Color.white).padding(8).frame(width: width + 16, alignment: .leading).background(Color.black)
            .environment(\.stNarrow, narrow).environment(\.stEnglish, english)
        let host = UIHostingController(rootView: root)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: width + 16, height: 900))
        window.rootViewController = host
        window.makeKeyAndVisible()
        let size = host.sizeThatFits(in: CGSize(width: width + 16, height: 900))
        host.view.frame = CGRect(origin: .zero, size: size)
        host.view.layoutIfNeeded()
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 2
        let renderer = UIGraphicsImageRenderer(size: size, format: fmt)
        _ = renderer.image { _ in host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true) }
        let img = renderer.image { _ in host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true) }
        window.isHidden = true
        return img.pngData()
    }

    /// 两张 PNG 差得多的像素数（任一通道差 > 8）；尺寸不同 = Int.max。
    static func diffPixels(_ a: Data, _ b: Data) -> Int {
        func raw(_ d: Data) -> (w: Int, h: Int, px: [UInt8])? {
            guard let cg = UIImage(data: d)?.cgImage else { return nil }
            let w = cg.width, h = cg.height
            var px = [UInt8](repeating: 0, count: w * h * 4)
            let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            ctx?.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return (w, h, px)
        }
        guard let x = raw(a), let y = raw(b), x.w == y.w, x.h == y.h else { return Int.max }
        var n = 0
        for i in stride(from: 0, to: x.px.count, by: 4) {
            let d = max(abs(Int(x.px[i]) - Int(y.px[i])), abs(Int(x.px[i + 1]) - Int(y.px[i + 1])), abs(Int(x.px[i + 2]) - Int(y.px[i + 2])))
            if d > 8 { n += 1 }
        }
        return n
    }
}
