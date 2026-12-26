//
//  SmallKeeperBarTests.swift
//  下一版 · 小屏 148（设计 DA §3 T2 / T5，所有者已点头）：掌柜条的灰字示例放不下一行（被右边麦克风挤掉末尾）⇒ 在冒号后面折成两行（12 号字、行高 1.3，两行 31.2，不缩不截）；
//  输入框里打的字放不下 ⇒ 不显示省略号、露着末尾。
//
//  钉住：
//  ① `STKeeperHint.tail(of:)`：英文「: 」/ 中文「：」后面那一段当整块；没有冒号时取第一句（句号 / 问号 / 叹号）后面那一段（小屏这一轮，`RoundSmallLayoutTests` 钉）；都没有 / 前后是空的 = nil（交给空格折）。
//  ② `STKeeperHint` 实际排版（UIHostingController 按 SwiftUI 量的宽量高）：理想宽超出可用宽不到 12（字伸进右边内边距、原来也不被裁）= 一行高；
//     超出 12 以上 = 两行高（「Tell the Keeper:」/「Starbucks 32」）；可用宽按 SE（375 → 179）/ iPhone 16（393 → 197）喂。
//  ③ `STKeeperTyped`：放得下、放不下都是一行高（放不下靠右露着末尾，不折行）。
//  跑法：bash scripts/v7/test.sh financeTests/SmallKeeperBarTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("小屏 · 掌柜条灰字折两行 / 输入框露末尾", .v7Serial)
struct SmallKeeperBarTests {

    // MARK: 冒号后面那一段

    @Test func tailIsWhatComesAfterTheColon() {
        #expect(STKeeperHint.tail(of: "Tell the Keeper: Starbucks 32") == "Starbucks 32")
        #expect(STKeeperHint.tail(of: "Tell the Keeper: Ichiran 1180") == "Ichiran 1180")
        #expect(STKeeperHint.tail(of: "跟掌柜说一句：星巴克 32") == "星巴克 32")
        #expect(STKeeperHint.tail(of: "跟掌柜说一句：一兰 1180") == "一兰 1180")
    }

    @Test func noColonOrAnEmptySideMeansNoFold() {
        #expect(STKeeperHint.tail(of: "The Keeper is out, tap a shop to enter") == nil)
        #expect(STKeeperHint.tail(of: "掌柜不在，点店面进店") == nil)
        #expect(STKeeperHint.tail(of: "Tap the square to stop") == nil)
        #expect(STKeeperHint.tail(of: "Tell the Keeper: ") == nil)
        #expect(STKeeperHint.tail(of: ": Starbucks 32") == nil)
        // 时间里的冒号后面没有空格，不算
        #expect(STKeeperHint.tail(of: "At 09:12 tell me") == nil)
    }

    // MARK: 实际排版

    private func height<V: View>(_ view: V, width: CGFloat) -> CGFloat {
        UIHostingController(rootView: view).sizeThatFits(in: CGSize(width: width, height: 10_000)).height
    }

    private let style = STKeeperHint.style
    private var line: CGFloat { height(Text(verbatim: "X").stType(style).lineLimit(1), width: 400) }

    private func hint(_ text: String, width: CGFloat) -> CGFloat {
        return height(STKeeperHint(text: text, tail: STKeeperHint.tail(of: text)).frame(width: width, alignment: .leading).environment(\.stEnglish, true), width: width)
    }

    @Test func fitsAlmostFitsAndFolds() {
        let text = "Tell the Keeper: Starbucks 32"
        let ideal = STMeasure.width(text, style)
        // 放得下 / 超出不到 12 的余量：一行
        #expect(abs(hint(text, width: ideal + 1) - line) < 0.6)
        #expect(abs(hint(text, width: ideal - 11) - line) < 0.6)
        // 超出 12 以上：两行（每行 15.6 的行盒，系统量出来 16；两行 ≤ 32，条高 58 里放得下）
        #expect(abs(hint(text, width: ideal - 14) - 2 * line) < 1.0)
        #expect(2 * line <= 32.01)
    }

    @Test(arguments: [179.0, 197.0])
    func foldsOnSEAndIPhone16(_ width: Double) {
        // 英文「Tell the Keeper: Starbucks 32」在 SE（179）/ 16（197）的灰字可用宽里放不下 ⇒ 两行
        #expect(abs(hint("Tell the Keeper: Starbucks 32", width: CGFloat(width)) - 2 * line) < 1.0)
        #expect(abs(hint("Tell the Keeper: Ichiran 1180", width: CGFloat(width)) - 2 * line) < 1.0)
    }

    @Test func chineseExampleStaysOnOneLineOnSE() {
        // 中文「跟掌柜说一句：星巴克 32」在 SE 本来就放得下，不折
        #expect(abs(hint("跟掌柜说一句：星巴克 32", width: 179) - line) < 0.6)
    }

    // MARK: 输入框里的字

    private func typed(_ text: String, cursor: Bool, width: CGFloat) -> CGFloat {
        height(STKeeperTyped(text: text, type: .sans(.bold, 15, lh: 1.3), cursor: cursor).frame(width: width), width: width)
    }

    @Test func typedTextStaysOnOneLine() {
        // 一行高 19.5（带光标 20）：放不下（宽 160）也不折两行，靠右露着末尾；放得下（宽 400）同样一行
        for cursor in [false, true] {
            for width in [160.0, 400.0] {
                #expect(typed("And how much on coffee", cursor: cursor, width: CGFloat(width)) < 30)
            }
        }
    }
}
