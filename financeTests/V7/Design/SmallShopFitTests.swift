//
//  SmallShopFitTests.swift
//  下一版 · 小屏 1.4（设计 DA §3 第六类 + §5 25 中英，所有者已点头）：街上那一排，窄屏上放不下「前三家整块」时店面宽 78 → 72、间距 9 → 8（还差就 70）。
//
//  钉住：
//  ① 三家整块的宽怎么算（左边 2pt 内边距 + 前三家店 + 插在它们前面的路灯 14 / 长椅 30 / 邮筒 14 + 项间距；不含右边 2pt），路灯 / 长椅 / 邮筒的宽
//     和真视图的宽是同一个数；
//  ② 判法：按算出来的宽判（SE 内容宽 297、iPhone 16 内容宽 315、402 内容宽 324 各喂一份），放得下 78 / 9 就不动，放不下 72 / 8，还放不下 70 / 8；
//     「放得下」留 1 点余量（`STShopFit.fitSlack`）：理想宽超出能用的宽不到（含）1 点也当放得下 ⇒ iPhone 16（393）上 316 对 315 不收（设计：iPhone 16、402 不变）、SE 照旧收；
//  ③ 店面真视图：默认 78 宽；环境值给 72 / 70 就是 72 / 70；高不变；一排的 HStack（`STShopRowStack`）间距默认 9、环境值给 8 就是 8。
//  跑法：bash scripts/v7/test.sh financeTests/SmallShopFitTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("小屏 · 街上店面按能用的宽收（STShopFit）", .v7Serial)
struct SmallShopFitTests {

    /// 25 / 01 那一排：咖啡、（路灯）、日用、（长椅）、出行。
    private let yen = STStreetDecorations(lamps: [1], bench: true, benchAt: 2)

    // MARK: 三家整块的宽

    @Test func normalBlockWidthOfTheYenStreetIs316() {
        // 2 + 78 × 3 + 14（路灯）+ 30（长椅）+ 4 × 9 = 316；SE 内容宽 297 ⇒ 第三家超出 19（DA：「超出约 19」）
        let w = STShopFit.blockWidth(shopCount: 5, decorations: yen, metrics: STShopFit.normal)
        #expect(w == 316)
        let overflow = w - 297
        #expect(overflow == 19)
    }

    @Test func compactAndTightBlockWidths() {
        #expect(STShopFit.blockWidth(shopCount: 5, decorations: yen, metrics: STShopFit.compact) == 294)    // 2 + 216 + 44 + 32
        #expect(STShopFit.blockWidth(shopCount: 5, decorations: yen, metrics: STShopFit.tight) == 288)      // 2 + 210 + 44 + 32
    }

    @Test func onlyTheFirstThreeShopsCount() {
        // 五家店：第四、五家不算「整块」
        let plain = STStreetDecorations()
        let three = STShopFit.blockWidth(shopCount: 3, decorations: plain, metrics: STShopFit.normal)
        #expect(three == 254)                                                                   // 2 + 234 + 2 × 9
        #expect(STShopFit.blockWidth(shopCount: 7, decorations: plain, metrics: STShopFit.normal) == three)
    }

    @Test func fewerThanThreeShopsMeasureTheWholeRow() {
        let plain = STStreetDecorations()
        let two: CGFloat = 167                  // 2 + 78 × 2 + 9
        let one: CGFloat = 80                   // 2 + 78
        #expect(STShopFit.blockWidth(shopCount: 2, decorations: plain, metrics: STShopFit.normal) == two)
        #expect(STShopFit.blockWidth(shopCount: 1, decorations: plain, metrics: STShopFit.normal) == one)
        #expect(STShopFit.blockWidth(shopCount: 0, decorations: plain, metrics: STShopFit.normal) == 0)
    }

    @Test func decorationsAfterTheThirdShopDoNotCount() {
        // 邮筒插在第四家前面（postAt 3）：不在前三家整块里
        let d = STStreetDecorations(post: true, postAt: 3)
        #expect(STShopFit.blockWidth(shopCount: 5, decorations: d, metrics: STShopFit.normal) == 254)
        // 邮筒插在第三家前面（postAt 2）：算
        let d2 = STStreetDecorations(post: true, postAt: 2)
        let withPost: CGFloat = 277             // 2 + 78 × 3 + 14（邮筒）+ 3 × 9
        #expect(STShopFit.blockWidth(shopCount: 5, decorations: d2, metrics: STShopFit.normal) == withPost)
    }

    @Test func insertedItemWidthsAreTheRealViewsWidths() {
        func width<V: View>(_ v: V) -> CGFloat {
            UIHostingController(rootView: v).sizeThatFits(in: CGSize(width: 1_000, height: 1_000)).width
        }
        #expect(width(STLamp()) == STShopFit.lampWidth)
        #expect(width(STBench()) == STShopFit.benchWidth)
        #expect(width(STPostbox()) == STShopFit.postWidth)
    }

    // MARK: 判法

    @Test func fitsAtNormalWhenTheBlockFits() {
        // 402：内容宽 324 ≥ 316 ⇒ 稿图的 78 / 9
        #expect(STShopFit.metrics(available: 324, shopCount: 5, decorations: yen) == STShopFit.normal)
        // 刚好放得下
        #expect(STShopFit.metrics(available: 316, shopCount: 5, decorations: yen) == STShopFit.normal)
        // 超出 1 点以内（含 1 点）也当放得下：393 上 316 对 315
        #expect(STShopFit.metrics(available: 315, shopCount: 5, decorations: yen) == STShopFit.normal)
        #expect(STShopFit.metrics(available: 315.01, shopCount: 5, decorations: yen) == STShopFit.normal)
    }

    @Test func slackIsOnePointAndOvershootBeyondItStillCompacts() {
        #expect(STShopFit.fitSlack == 1)
        // 超出 1.01 点（超过余量）⇒ 收
        #expect(STShopFit.metrics(available: 314.99, shopCount: 5, decorations: yen) == STShopFit.compact)
        #expect(STShopFit.metrics(available: 314.9, shopCount: 5, decorations: yen) == STShopFit.compact)
    }

    @Test func compactWhenTheBlockDoesNotFit() {
        // SE / 13 mini：内容宽 297
        #expect(STShopFit.metrics(available: 297, shopCount: 5, decorations: yen) == STShopFit.compact)
        #expect(STShopFit.metrics(available: 314.9, shopCount: 5, decorations: yen) == STShopFit.compact)
        // 收完刚好放下：294（含余量：293 也算放得下）
        #expect(STShopFit.metrics(available: 294, shopCount: 5, decorations: yen) == STShopFit.compact)
        #expect(STShopFit.metrics(available: 293, shopCount: 5, decorations: yen) == STShopFit.compact)
    }

    @Test func tightWhenCompactStillDoesNotFit() {
        #expect(STShopFit.metrics(available: 292.9, shopCount: 5, decorations: yen) == STShopFit.tight)
        #expect(STShopFit.metrics(available: 288, shopCount: 5, decorations: yen) == STShopFit.tight)
        // 70 也放不下：还是 70（能多露一点是一点）
        #expect(STShopFit.metrics(available: 250, shopCount: 5, decorations: yen) == STShopFit.tight)
    }

    @Test func iPhone16ContentWidthIsJudgedByTheBlockNotByTheModel() {
        // iPhone 16（393）内容宽 = 393 − 16 − 62 = 315：这一排要 316，只超 1 点，在余量里 ⇒ 当放得下，78 / 9 不动（设计：iPhone 16、402 不变）。
        let content: CGFloat = 393 - 16 - 62
        #expect(content == 315)
        let block = STShopFit.blockWidth(shopCount: 5, decorations: yen, metrics: STShopFit.normal)
        #expect(block == 316)
        #expect(block - content == STShopFit.fitSlack)
        #expect(STShopFit.metrics(available: content, shopCount: 5, decorations: yen) == STShopFit.normal)
        // SE（375，内容宽 297）：超出 19，照旧收
        let seContent: CGFloat = 375 - 16 - 62
        #expect(seContent == 297)
        #expect(STShopFit.metrics(available: seContent, shopCount: 5, decorations: yen) == STShopFit.compact)
        // 没有长椅的一排（前三家 + 一盏路灯 = 2 + 234 + 14 + 3 × 9 = 277 ≤ 315）：放得下就不动
        let noBench = STStreetDecorations(lamps: [1])
        let noBenchWidth: CGFloat = 277
        #expect(STShopFit.blockWidth(shopCount: 5, decorations: noBench, metrics: STShopFit.normal) == noBenchWidth)
        #expect(STShopFit.metrics(available: content, shopCount: 5, decorations: noBench) == STShopFit.normal)
    }

    @Test func unmeasuredOrEmptyIsNormal() {
        #expect(STShopFit.metrics(available: 0, shopCount: 5, decorations: yen) == STShopFit.normal)
        #expect(STShopFit.metrics(available: 297, shopCount: 0, decorations: yen) == STShopFit.normal)
    }

    @Test func normalIsTheTokenConstants() {
        #expect(STShopFit.normal.shopWidth == ST.M.shopWidth)
        #expect(STShopFit.normal.gap == ST.M.shopGap)
        #expect(ST.M.shopWidth == 78)
        #expect(ST.M.shopGap == 9)
    }

    // MARK: 店面真视图

    private let shop = STShopFrontModel(.go, amount: "¥6,860", times: "7 次", english: false)

    private func shopSize(_ m: STShopFit.Metrics?) -> CGSize {
        let host: UIHostingController<AnyView>
        if let m {
            host = UIHostingController(rootView: AnyView(STShopFront(model: shop).environment(\.stShopMetrics, m)))
        } else {
            host = UIHostingController(rootView: AnyView(STShopFront(model: shop)))
        }
        return host.sizeThatFits(in: CGSize(width: 1_000, height: 1_000))
    }

    @Test func shopFrontIs78WideByDefault() {
        #expect(shopSize(nil).width == 78)
    }

    @Test func shopFrontFollowsTheEnvironment() {
        #expect(shopSize(STShopFit.compact).width == 72)
        #expect(shopSize(STShopFit.tight).width == 70)
    }

    // MARK: 一排的 HStack

    private func stackWidth(_ m: STShopFit.Metrics?) -> CGFloat {
        let two = STShopRowStack {
            Color.red.frame(width: 10, height: 10)
            Color.blue.frame(width: 10, height: 10)
        }
        let host: UIHostingController<AnyView>
        if let m {
            host = UIHostingController(rootView: AnyView(two.environment(\.stShopMetrics, m)))
        } else {
            host = UIHostingController(rootView: AnyView(two))
        }
        return host.sizeThatFits(in: CGSize(width: 1_000, height: 1_000)).width
    }

    @Test func rowStackGapFollowsTheEnvironment() {
        let normalWidth: CGFloat = 29           // 10 + 9 + 10
        let compactWidth: CGFloat = 28          // 10 + 8 + 10
        #expect(stackWidth(nil) == normalWidth)
        #expect(stackWidth(STShopFit.compact) == compactWidth)
        #expect(stackWidth(STShopFit.tight) == compactWidth)
    }

    @Test func shopFrontHeightDoesNotChange() {
        let h = shopSize(nil).height
        #expect(shopSize(STShopFit.compact).height == h)
        #expect(shopSize(STShopFit.tight).height == h)
    }
}
