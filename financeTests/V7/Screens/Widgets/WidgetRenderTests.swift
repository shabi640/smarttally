//
//  WidgetRenderTests.swift
//  financeTests · v7 W / R1 / K3 · 把六种主屏 + 三种锁屏小组件、和 69 / 70 / 71 三页画廊里的那一摞小组件各渲一张 PNG（@2x，中 / 英）
//  K3：加本月已花兼容 1.0 补的三种（中号、锁屏圆、锁屏一行；稿图没有，只看画不画得下）。
//
//  输出 /tmp/v7-k3/render/<名字>-<zh|en>.png，拿去和 design/v7-street/mockups/png(-en)/69-widgets-dark.png 等稿图里的
//  小组件本体并排看（稿图 @2x；R1 起画廊页只摆小组件本体，没有假主屏 / 假锁屏，位置不必和稿图对）。
//  数据：手工构造的稿图快照（StreetWidgetSample；69 / 70 = 09:41、规划派；71 = 记了星巴克之后、推到 22:00）。
//

import Testing
import Foundation
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite(.v7Serial)
struct WidgetRenderTests {
    static let outDir = URL(fileURLWithPath: "/tmp/v7-k3/render")
    let cal = StreetWidgetClock.calendar

    private func render<V: View>(_ view: V, size: CGSize, name: String) -> CGSize? {
        let r = ImageRenderer(content: view.frame(width: size.width, height: size.height).environment(\.colorScheme, .dark))
        r.scale = 2
        guard let img = r.uiImage, let data = img.pngData() else { return nil }
        try? data.write(to: Self.outDir.appendingPathComponent(name + ".png"))
        return img.size
    }

    /// 小组件那块「系统外壳」：黑底 + 22 圆角（同画廊里的 WGFrame，不带投影），放在 .ios 的底色上看。
    private func widget<V: View>(_ v: V, _ size: CGSize) -> some View {
        v.frame(width: size.width, height: size.height)
            .background(WG.bg)
            .clipShape(RoundedRectangle(cornerRadius: WG.corner, style: .continuous))
            .padding(12)
            .background(ST.Color.hex(0x1C1C22))
    }

    private func lockCell<V: View>(_ v: V, _ size: CGSize, circle: Bool) -> some View {
        v.frame(width: size.width, height: size.height)
            .background(Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: circle ? size.height / 2 : 16, style: .continuous))
            .padding(12)
            .background(ST.Color.hex(0x1C1C22))
    }

    private func at(_ hour: Int, _ minute: Int = 0) -> Date { StreetWidgetSample.at(hour, minute) }

    @Test func renderEveryWidgetAndGalleryScreen() throws {
        try FileManager.default.createDirectory(at: Self.outDir, withIntermediateDirectories: true)
        var failed: [String] = []
        var written: [String] = []
        func check(_ size: CGSize?, _ name: String, expect: CGSize) {
            guard let size else { failed.append(name); return }
            if abs(size.width - expect.width) > 0.5 || abs(size.height - expect.height) > 0.5 { failed.append("\(name) 尺寸 \(size)") }
            written.append(name)
        }
        let pad: CGFloat = 24
        for lang in ["zh-Hans", "en"] {
            let tag = lang.hasPrefix("zh") ? "zh" : "en"
            let s69 = StreetWidgetTimeline.project(StreetWidgetSample.screen69(lang: lang), to: at(9, 41), calendar: cal)
            let s71 = StreetWidgetTimeline.project(StreetWidgetSample.screen71(lang: lang), to: at(22), calendar: cal)
            let homes: [(String, AnyView, CGSize)] = [
                ("w-today", AnyView(TodayWidgetView(snap: s69)), WG.small),
                ("w-say", AnyView(SayWidgetView(snap: s69)), WG.small),
                ("w-street", AnyView(StreetWidgetView(snap: s69)), WG.medium),
                ("w-street-receipts", AnyView(StreetReceiptsWidgetView(snap: s69, calendar: cal)), WG.large),
                ("w-bank", AnyView(BankWidgetView(snap: s69, calendar: cal)), WG.medium),
                // R1：本月已花（规划派 / 看看派）
                ("w-month", AnyView(MonthWidgetView(snap: s69)), WG.small),
                ("w-month-nopower", AnyView(MonthWidgetView(snap: StreetWidgetSample.screen69(lang: lang, withPower: false))), WG.small),
                // K3：本月已花中号（兼容 1.0 补的）—— 规划派 / 看看派，再渲一张宽一点的（364 × 170）看两栏在宽的中号上散不散
                ("w-month-medium", AnyView(MonthMediumWidgetView(snap: s69)), WG.medium),
                ("w-month-medium-nopower", AnyView(MonthMediumWidgetView(snap: StreetWidgetSample.screen69(lang: lang, withPower: false))), WG.medium),
                ("w-month-medium-wide", AnyView(MonthMediumWidgetView(snap: s69)), CGSize(width: 364, height: 170)),
                // 22:00 那一档：今天（橙「还没收摊」）、大号收摊钮亮
                ("w-today-22", AnyView(TodayWidgetView(snap: s71)), WG.small),
                ("w-street-receipts-22", AnyView(StreetReceiptsWidgetView(snap: s71, calendar: cal)), WG.large),
            ]
            for (name, v, size) in homes {
                let full = CGSize(width: size.width + pad, height: size.height + pad)
                check(render(widget(v, size), size: full, name: "\(name)-\(tag)"), "\(name)-\(tag)", expect: full)
            }
            let locks: [(String, AnyView, CGSize, Bool)] = [
                ("l-lamp", AnyView(LockLampView(snap: s71)), WG.circle, true),
                ("l-stamps", AnyView(LockStampsView(snap: s71)), WG.circle, true),
                ("l-rect", AnyView(LockRectView(snap: s71)), WG.rect, false),
                // K3：锁屏圆 · 本月已花（兼容 1.0 补的）
                ("l-month-circ", AnyView(LockMonthCircleView(snap: s71)), WG.circle, true),
            ]
            for (name, v, size, circle) in locks {
                let full = CGSize(width: size.width + pad, height: size.height + pad)
                check(render(lockCell(v, size, circle: circle), size: full, name: "\(name)-\(tag)"), "\(name)-\(tag)", expect: full)
            }
            // 锁屏一行：系统用自己的字体画；这里照 71 稿的样子（.lockscr .inline）
            let inline = STText(StreetWidgetCopy.lockInline(s71), .mono(12, bold: true, lh: 1, em: 0.04), color: WG.ink2)
                .fixedSize()
                .padding(12)
                .background(ST.Color.hex(0x1C1C22))
            let inlineSize = CGSize(width: 360, height: 36)
            check(render(inline, size: inlineSize, name: "l-inline-\(tag)"), "l-inline-\(tag)", expect: inlineSize)
            // K3：锁屏一行 · 本月已花（兼容 1.0 补的；画最长那一档，同上用稿图一行的字样）
            let monthInline = STText(StreetWidgetCopy.monthInlineCandidates(s71)[0], .mono(12, bold: true, lh: 1, em: 0.04), color: WG.ink2)
                .fixedSize()
                .padding(12)
                .background(ST.Color.hex(0x1C1C22))
            let monthInlineSize = CGSize(width: 440, height: 36)
            check(render(monthInline, size: monthInlineSize, name: "l-month-inline-\(tag)"), "l-month-inline-\(tag)", expect: monthInlineSize)

            // 三页画廊里的那一摞小组件（1:1，四周各留 16 的页底色）：69 = 158 + 22 + 158 + 22 + 158 高、70 = 354 + 22 + 158 高、
            // 71 = 64 + 12 + 64 + 12 + 170 宽
            let galleries: [(String, AnyView, CGSize)] = [
                ("69-widgets", AnyView(WidgetsHomeGrid(snap: s69, page: 0, calendar: cal)), CGSize(width: 338, height: 518)),
                ("70-widgets-2", AnyView(WidgetsHomeGrid(snap: s69, page: 1, calendar: cal)), CGSize(width: 338, height: 534)),
                ("71-lockscreen", AnyView(WidgetsLockRow(snap: s71)), CGSize(width: 322, height: 64)),
            ]
            for (name, v, size) in galleries {
                let full = CGSize(width: size.width + 32, height: size.height + 32)
                let page = v.frame(width: size.width, height: size.height).padding(16).background(ST.Color.black)
                check(render(page, size: full, name: "\(name)-\(tag)"), "\(name)-\(tag)", expect: full)
            }
        }
        try? (written.joined(separator: "\n") + "\n").write(to: Self.outDir.appendingPathComponent("index.txt"), atomically: true, encoding: .utf8)
        #expect(failed.isEmpty, "渲染失败：\(failed)")
        #expect(written.count == 2 * (12 + 4 + 2 + 3))
    }

    /// 没有快照（App 还没开过）的空态也能画出来。
    @Test func renderEmptyState() throws {
        try FileManager.default.createDirectory(at: Self.outDir, withIntermediateDirectories: true)
        let v = widget(EmptyStreetWidgetView(date: at(9, 41), lang: "zh-Hans", calendar: cal), WG.small)
        let size = CGSize(width: WG.small.width + 24, height: WG.small.height + 24)
        #expect(render(v, size: size, name: "w-empty-zh") != nil)
    }
}
