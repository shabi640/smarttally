//
//  Tight320PaywallTests.swift
//  题 619 A · 第 1 处：放大显示的 320 上订阅页没有东西比栏宽（用很长的价钱量）。
//
//  量法：挂一个真的 320 宽窗口画整页（够高，内容一屏放得下），左右页边（各 16）里应当只有页面色。
//  页里的部件大多是私有的，量不到单件；比栏宽的东西会画进页边或出屏。
//  跑法：bash scripts/v7/test.sh financeTests/Tight320PaywallTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("放大显示的 320 · 订阅页不比栏宽（题 619 A）", .v7Serial)
struct Tight320PaywallTests {

    private func model(_ fixture: SubscriptionFixture, lang: String) -> PaywallPageModel {
        var s = fixture.snapshot
        s.price = SubscriptionPrice(amount: 129_000, currencyCode: "VND", display: "VND 129,000.00")
        s.intro?.price = SubscriptionPrice(amount: 0, currencyCode: "VND", display: "VND 0.00")
        return PaywallPageModel.make(snapshot: s, source: .onboarding, backLabel: lang == "en" ? "Street" : "街区",
                                     now: StreetClock.now(), lang: lang)
    }

    /// 画出来的东西最左、最右到哪（pt）：逐个像素和左上角那一格（页面色）比。
    private func inkEdges(_ image: UIImage) -> (left: CGFloat, right: CGFloat)? {
        guard let cg = image.cgImage else { return nil }
        let w = cg.width, h = cg.height
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        var left = w, right = -1
        for y in 0..<h {
            for x in 0..<w {
                let i = (y * w + x) * 4
                let off = abs(Int(px[i]) - Int(px[0])) + abs(Int(px[i + 1]) - Int(px[1])) + abs(Int(px[i + 2]) - Int(px[2]))
                if off > 12 {
                    left = min(left, x)
                    right = max(right, x)
                }
            }
        }
        guard right >= 0 else { return nil }
        return (CGFloat(left) / image.scale, CGFloat(right + 1) / image.scale)
    }

    @Test(arguments: [SubscriptionFixture.never, .expired], ["zh-Hans", "en"])
    func nothingIsWiderThanTheColumn(_ fixture: SubscriptionFixture, _ lang: String) async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let before = scene.windows.first { $0.isKeyWindow }
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 320, height: 1400)
        window.overrideUserInterfaceStyle = .light
        defer {
            window.isHidden = true
            before?.makeKey()
        }
        let page = PaywallScaffold(model: model(fixture, lang: lang))
            .environment(\.stTight, true)
            .environment(\.stNarrow, true)
            .environment(\.stEnglish, lang == "en")
            .environment(\.colorScheme, .light)
        window.rootViewController = UIHostingController(rootView: page)
        window.makeKeyAndVisible()
        #expect(STNarrow.currentWindowWidth() == 320, "量的不是 320 的窗口")
        for _ in 0..<2 {
            try? await Task.sleep(for: .milliseconds(350))
            window.layoutIfNeeded()
        }
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            _ = window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let edges = try #require(inkEdges(image), "什么都没画出来")
        // 页边 16（墨迹应当在 16…304）；黑块的实心投影在右边多出 6
        #expect(edges.left >= 15.5 && edges.right <= 310.5, "左 \(edges.left)，右 \(edges.right)")
    }
}
