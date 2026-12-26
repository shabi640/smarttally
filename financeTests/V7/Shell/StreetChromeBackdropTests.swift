//
//  StreetChromeBackdropTests.swift
//  financeTests · v7 壳 · 钉在屏幕上的 foot + 竖栏（`StreetChromeBackdrop`）不许撑高外面的壳
//
//  毛病（寅补 · SE 起键盘实拍）：SE 上点掌柜条打字，键盘（含联想条）260 高，壳只剩 667 − 20 − 260 = 387 的高；
//  竖栏四格 + 顶上 + foot 的最小高比它多 19，直接当 `chrome` 的 ZStack 子视图就把整个 chrome 撑到 406，
//  掌柜条（底对齐）和它下面那行「内容由 AI 生成」跟着掉了 19、半截压进键盘（实测：条底离键盘顶 −2、字底离键盘顶 −10）。
//  修法：`StreetChromeBackdrop` 把它们放进 `Color.clear.overlay`，不参与外面的尺寸。
//  这里钉的是「被提议多高就只要多高」（`sizeThatFits`）；真键盘上的位置由实拍核（`图/寅补/键盘.png`）。
//  跑法：`bash scripts/v7/test.sh financeTests/StreetChromeBackdropTests`
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
struct StreetChromeBackdropTests {

    private let se = STWindowReading(width: 375, height: 667, safeTop: 20, safeBottom: 0)      // 设的输入

    private func height<V: View>(_ v: V, proposed: CGFloat, pane: STPaneMetrics) -> CGFloat {
        let host = UIHostingController(rootView: v.environment(\.stPane, pane))
        return host.sizeThatFits(in: CGSize(width: 375, height: proposed)).height
    }

    /// 改前的写法（foot + 竖栏直接排在 ZStack 里），量具要量得出它比被提议的高。
    private struct Before: View {
        @Environment(\.stPane) private var pane
        var body: some View {
            ZStack {
                STKeeperFoot().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                STSpine(active: .street)
                    .clipped()
                    .padding(.top, pane.statusBarHeight)
                    .padding(.bottom, pane.footHeight)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
            }
            .ignoresSafeArea()
        }
    }

    @Test("SE：键盘起来只剩 387 高时，backdrop 只要 387（不撑高壳）；改前的写法要 > 387（量具不是空转）")
    func doesNotGrowTheShellWhenTheKeyboardIsUp() {
        let pane = STPhoneTier.rootMetrics(se)
        let proposed: CGFloat = 667 - 20 - 260
        let after = height(StreetChromeBackdrop(active: .street, onSelect: { _ in }), proposed: proposed, pane: pane)
        let before = height(Before(), proposed: proposed, pane: pane)
        #expect(after <= proposed + 0.5, "backdrop 要了 \(after)，只给了 \(proposed)")
        #expect(before > proposed + 0.5, "改前的写法只要了 \(before)：量具量不出毛病")
    }

    @Test("402 / SE 没键盘：backdrop 要的不比被提议的多（SE 647、402 的 874 − 62）")
    func neverAsksForMoreThanProposed() {
        let pro = STWindowReading(width: 402, height: 874, safeTop: 62, safeBottom: 34)         // 设的输入
        for (reading, proposed) in [(se, CGFloat(647)), (pro, CGFloat(780))] {
            let pane = STPhoneTier.rootMetrics(reading)
            let h = height(StreetChromeBackdrop(active: .keeper, onSelect: { _ in }), proposed: proposed, pane: pane)
            #expect(h <= proposed + 0.5)
        }
    }
}
