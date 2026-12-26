//
//  DuoShellPhonePixelTests.swift
//  financeTests · iPhone Duo 适配 D4（壳）· 手机上矢量图标边缘像素：同一棵树逐像素相同；跨挂载 / App 现在的挂法差不超过 1 个通道值
//
//  背景：领班在共用 iPhone 17 Pro 上拍了改前（`f3769395` 的包）与改后（`b81a8aa1` 的包）各 40 张旧屏，状态栏以外 20 张相同、20 张有差，
//  差的全是矢量图标描边的边缘像素（返回的 ‹、掌柜条发送钮的 →、掌柜页页眉 ▤ 的圆角），通道差 1，只差红通道、方向固定；改前的包隔 1.5 小时重拍与第一遍逐字节相同 ⇒ 不是底噪。
//  第 4 轮写了一个把各样单独拆出来比的量具；这一轮探针挪到了树外（`STPostureProbeWindow`），量具收成下面三条断言。
//
//  做法：固定内容 C（页底色上竖着放 `STBackHeader`（带返回 ‹ 与 ▤）、`STSquareButton(icon: "list")`、`STKeeperBar`（发送钮 →），夜街），挂进整个场景大小的窗口
//  （根上不忽略安全区，和 App 的 `WindowGroup` 一样），等 0.6 秒再 `drawHierarchy`，scale = 窗口的 displayScale（3，设备像素）。每张图和第一张逐像素比，
//  数写进附件 `phone-pixel-<名字>.txt`（差几个像素、最大通道差、包围框）。
//   ① V0 同一棵树隔 0.6 秒拍两次：逐像素相同（硬断言，0 个像素）；
//   ② V0 重新挂一遍再拍：最大通道差 ≤ 1（记差了几个像素）；
//   ③ V6：C 外面包 `if flag { C } else { Color.red }`（flag 恒 true）再包一层具名结构体 ——「App 现在的挂法」：手机路径上树里只多 `RootShellSwitch` 的 `if` 和 `PhoneRoot` 一层 ——
//      和不包比，最大通道差 ≤ 1（记差了几个像素）。
//  ⚠️ ②③ 只能断言「≤ 1」，不能断言「逐像素相同」：这一轮（探针挪出树外之后）量到 —— 同一棵树**重新挂一遍**就差 58 个像素（最大通道差 1，包围框 (20, 427)–(1105, 2356)，左上返回 ‹ 到右下发送 → 都有），
//  V6 对 V0 第一次跑差 25 个像素（最大通道差 1，全在右下发送 → 一带，(1093, 2330)–(1105, 2356)）、第二次跑是 0；同一棵树隔 0.6 秒再拍两次都是 0（xcresult `v7-ai-w2-105130` 与 `v7-ai-w2-110022`，2026-11-17 UTC）。
//  也就是说：描边图标的边缘像素在**两次挂载之间**本来就会翻 1（挂载与挂载之间有 58 / 25 / 0 几种状态，同一份代码两趟跑还不一样），和树形有没有变无关；V6 那一趟的 25 是挂载底噪，不是 `if` + 具名一层带的。
//
//  第 4 轮量到的（2026-11-17 10:42 UTC，xcresult `v7-ai-w2-103707`；V1–V5、V7、V8 的测试已删，数留在这里）：C 之外在根上多挂一层的，和不挂比 ——
//   V1 `.background { STPostureProbe }`（原来根上的挂法）0 个像素；V2 `.background { GeometryReader.ignoresSafeArea() }` 58；V3 `.background { GeometryReader }`（不忽略安全区）25；
//   V4 `.background { Color.clear 1×1 .onHingeChange }` 58；V5 `.background { Color.clear }` 25；V7 `.overlay { STPostureProbe }` 58；V8 `ZStack { STPostureProbe; C }` 25；
//   差的最大通道差都是 1。当时的读法：描边图标（`STIcon` 用 `Canvas` 画）的边缘像素对视图树的形状很敏感，根上多一层透明背景 / 叠层就可能翻 1，没有规律
//   （连什么都不读的 `Color.clear` 背景都差 25，探针本身那一种反而是 0）。这一轮的 ② 量到「同一棵树重新挂一遍就差 58」、③ 量到「V6 差 25」，数和上面的 58 / 25 一样，
//   所以第 4 轮各变体差的那 58 / 25 很可能就是挂载底噪，不是树形造成的；探针挪出 SwiftUI 的树（`STPostureProbeWindow`）仍然是对的（手机的树和改前字面更接近），但不能指望它让逐像素对拍归零。
//  断言都是量到的事实（同一棵树两次 = 0；跨挂载差不超过 1 个通道值）；哪天挂载底噪变大（通道差超过 1），这几条会先红。
//

import Testing
import Foundation
import SwiftUI
import UIKit
@testable import finance

// MARK: - 固定内容 C

private struct PixelContent: View {
    var body: some View {
        VStack(spacing: 0) {
            STBackHeader(back: "返回", title: "测试", tool: "list", toolLabel: "工具")
            HStack(spacing: 12) {
                STSquareButton(icon: "list", label: "列表")
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.top, 20)
            Spacer(minLength: 0)
            STKeeperBar(text: .constant(""), placeholder: "probe")
                .padding(.horizontal, 14)
                .padding(.bottom, 30)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ST.Color.page.ignoresSafeArea())
        .environment(\.stEnglish, false)
    }
}

// MARK: - 变体里用到的小结构体

private struct FlagSwitch: View {
    let flag: Bool

    var body: some View {
        if flag { PixelContent() } else { Color.red }
    }
}

private struct FlagWrapper: View {
    var body: some View {
        FlagSwitch(flag: true)
    }
}

// MARK: - 挂载 / 取图 / 比像素

private struct Pixels {
    let width: Int
    let height: Int
    let data: [UInt8]
}

private struct DiffStats {
    var count = 0
    var maxDelta = 0
    var maxR = 0, maxG = 0, maxB = 0, maxA = 0
    var brighterR = 0, darkerR = 0
    var minX = Int.max, minY = Int.max, maxX = -1, maxY = -1
    var total = 0
    var sizeMismatch = false

    var summary: String {
        if sizeMismatch { return "尺寸不同" }
        let box = count == 0 ? "无" : "(\(minX), \(minY))–(\(maxX), \(maxY)) 像素"
        return "差 \(count) 个像素（共 \(total)），最大通道差 \(maxDelta)（R \(maxR) / G \(maxG) / B \(maxB) / A \(maxA)），R 通道变亮 \(brighterR) 个、变暗 \(darkerR) 个，包围框 \(box)"
    }
}

@MainActor
private enum PixelHost {
    /// 挂进整个场景大小的窗口（根上不忽略安全区）、夜街，等 `wait` 后取图（scale = 窗口的 displayScale）。`again` 不为 nil 时同一棵树再等 `again` 取第二张。
    static func capture<V: View>(_ root: V, wait: Duration = .milliseconds(600), again: Duration? = nil) async throws -> (first: UIImage, second: UIImage?) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = try #require(scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: scene.screen.bounds.size)
        let vc = UIHostingController(rootView: root.preferredColorScheme(.dark))
        vc.view.backgroundColor = .clear
        window.rootViewController = vc
        window.isHidden = false
        window.layoutIfNeeded()
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        try await Task.sleep(for: wait)
        let first = try #require(snapshot(window))
        var second: UIImage?
        if let again {
            try await Task.sleep(for: again)
            second = snapshot(window)
            #expect(second != nil, "第二张取图失败")
        }
        return (first, second)
    }

    static func snapshot(_ window: UIWindow) -> UIImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = window.traitCollection.displayScale
        let renderer = UIGraphicsImageRenderer(bounds: window.bounds, format: format)
        var ok = false
        let image = renderer.image { _ in
            ok = window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        return ok ? image : nil
    }

    static func pixels(_ image: UIImage) -> Pixels? {
        guard let cg = image.cgImage else { return nil }
        let w = cg.width, h = cg.height
        var data = [UInt8](repeating: 0, count: w * h * 4)
        let space = CGColorSpaceCreateDeviceRGB()
        let drew: Bool = data.withUnsafeMutableBytes { ptr in
            guard let ctx = CGContext(data: ptr.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return drew ? Pixels(width: w, height: h, data: data) : nil
    }

    static func diff(_ a: UIImage, _ b: UIImage) -> DiffStats {
        var stats = DiffStats()
        guard let pa = pixels(a), let pb = pixels(b) else {
            stats.sizeMismatch = true
            return stats
        }
        guard pa.width == pb.width, pa.height == pb.height else {
            stats.sizeMismatch = true
            return stats
        }
        stats.total = pa.width * pa.height
        for y in 0..<pa.height {
            for x in 0..<pa.width {
                let i = (y * pa.width + x) * 4
                let dr = Int(pb.data[i]) - Int(pa.data[i])
                let dg = Int(pb.data[i + 1]) - Int(pa.data[i + 1])
                let db = Int(pb.data[i + 2]) - Int(pa.data[i + 2])
                let da = Int(pb.data[i + 3]) - Int(pa.data[i + 3])
                if dr == 0 && dg == 0 && db == 0 && da == 0 { continue }
                stats.count += 1
                stats.maxR = max(stats.maxR, abs(dr)); stats.maxG = max(stats.maxG, abs(dg))
                stats.maxB = max(stats.maxB, abs(db)); stats.maxA = max(stats.maxA, abs(da))
                stats.maxDelta = max(stats.maxDelta, abs(dr), abs(dg), abs(db), abs(da))
                if dr > 0 { stats.brighterR += 1 } else if dr < 0 { stats.darkerR += 1 }
                stats.minX = min(stats.minX, x); stats.minY = min(stats.minY, y)
                stats.maxX = max(stats.maxX, x); stats.maxY = max(stats.maxY, y)
            }
        }
        return stats
    }
}

@MainActor
@Suite("D4 · 手机上矢量图标边缘像素：同一棵树逐像素相同、挂载间差不超过 1", .serialized, .v7Serial)
struct DuoShellPhonePixelTests {

    /// 把这一张和 V0 比：数写进附件。`exact` = 要逐像素相同；否则只要求没有哪个通道差超过 1（挂载底噪的上界，见文件头）。
    private func compare(_ name: String, _ variant: UIImage, against base: UIImage, scale: CGFloat, exact: Bool) {
        let stats = PixelHost.diff(base, variant)
        let line = "\(name) 对 V0（scale \(scale)）：\(stats.summary)\n"
        print(line)
        Attachment.record(line, named: "phone-pixel-\(name).txt")
        if stats.sizeMismatch { Issue.record("\(name)：尺寸不同") }
        if exact {
            if stats.count != 0 { Issue.record("\(name) 和 V0 不逐像素相同：\(stats.summary)") }
        } else if stats.maxDelta > 1 {
            Issue.record("\(name) 和 V0 有通道差超过 1：\(stats.summary)")
        }
    }

    private func displayScale() -> CGFloat {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first?.traitCollection.displayScale ?? 0
    }

    // MARK: ①② 底噪

    @Test func v0SameTreeTwiceIsIdentical() async throws {
        let shots = try await PixelHost.capture(PixelContent(), again: .milliseconds(600))
        let second = try #require(shots.second)
        compare("V0b-同一棵树隔0.6秒", second, against: shots.first, scale: displayScale(), exact: true)
    }

    @Test func v0MountedTwiceDiffersAtMostOneLevel() async throws {
        let a = try await PixelHost.capture(PixelContent()).first
        let b = try await PixelHost.capture(PixelContent()).first
        compare("V0c-重新挂一遍", b, against: a, scale: displayScale(), exact: false)
    }

    // MARK: ③ App 现在的挂法（if + 具名一层）

    @Test func v6ConditionalAndNamedWrapperDiffersAtMostOneLevel() async throws {
        let base = try await PixelHost.capture(PixelContent()).first
        let v = try await PixelHost.capture(FlagWrapper()).first
        compare("V6-if与具名一层", v, against: base, scale: displayScale(), exact: false)
    }
}
