//
//  SmallCoachBubblesTests.swift
//  下一版 · 小屏 143（设计 DA §1 143 + D1 Q3，所有者已点头）：引导第 2 步（54）两只气泡在小屏上怎么摆 —— `SayCoachPlan` 纯函数。
//
//  钉住：
//  ① 放得下（402）= 稿图的位置：① 顶 = max(528, 街底 + 34)、箭头朝上、② 画、② 框底离屏幕底 137（掌柜条底 30 + 条高 58 + 49）；
//  ② 判据「掌柜条顶 − 14 −（街底 + 34）< ① 高 + 24 + ② 高」：刚好等于 = 放得下，多 0.5 = 放不下；
//  ③ 放不下（SE）：① 翻到招牌排上面（箭头朝下，底 = 招牌排顶 − 14）、② 底 = 条顶 − 14；
//     ② 连编号方块（比框高出 13）在「街底 + 7」到「条顶 − 14」之间放不下就不画 ②（SE 上中英都只剩 ①）；放得下才画（G1 / G2 做完之后的样子）；
//  ④ ① 顶不高过今天块顶 + 30；
//  ⑤ 没量到（锚点 / 气泡高）= 按稿图摆；② 的宽 = min(300, 屏宽 − 40)；
//  ⑥ 题 471 A（所有者 2026-12-08 19:44 UTC「都按推荐」）：① 翻上去之后的宽和 ② 同一条规矩 min(300, 屏宽 − 40)，没翻 = 稿图的 262（402 / 393 放得下不翻，一个像素不变）；
//     判翻不翻用 ① 在 262 宽上量到的高（`shopHeightStandard`），翻上去变宽高少一行也不会翻回来。
//
//  SE 的数（375×667）：掌柜条顶 = 667 − 30 − 58 = 579；中文街底 481.5（那条灰白牌子 459 + 22.5）、招牌排顶 310.5、今天块顶 111、
//  ① 一行 45.5（19.5 + 26）、② 两行 65；英文街底 504（471 + 33）、招牌排顶 325.5、① 两行 65、② 两行 65。XCUITest 量的框 + 实拍图上的位置（W4 探针，2026-12-07）。
//  跑法：bash scripts/v7/test.sh financeTests/SmallCoachBubblesTests
//

import Testing
import SwiftUI
@testable import finance

@Suite("小屏 · 引导第 2 步两只气泡怎么摆（SayCoachPlan）")
struct SmallCoachBubblesTests {

    private let se: CGFloat = 667
    private let tall: CGFloat = 874

    private func m(_ height: CGFloat, street: CGFloat, row: CGFloat?, today: CGFloat?, h1: CGFloat?, h2: CGFloat?) -> SayCoachPlan.Measures {
        SayCoachPlan.Measures(screenHeight: height, streetBottom: street, shopRowTop: row, todayTop: today, shopHeight: h1, keeperHeight: h2)
    }

    // MARK: 稿图的数

    @Test func draftConstantsAreTheMockupsNumbers() {
        #expect(SayCoachPlan.shopTop == 528)
        #expect(SayCoachPlan.shopGap == 34)
        #expect(SayCoachPlan.keeperBottom == 137)           // 30 + 58 + 49
        #expect(SayCoachPlan.minBetween == 24)
        #expect(SayCoachPlan.shopWidth == 262)
    }

    @Test func keeperWidthIs300UnlessTheScreenIsTooNarrow() {
        #expect(SayCoachPlan.keeperWidth(screenWidth: 402) == 300)
        #expect(SayCoachPlan.keeperWidth(screenWidth: 393) == 300)
        #expect(SayCoachPlan.keeperWidth(screenWidth: 375) == 300)      // SE：375 − 40 = 335
        #expect(SayCoachPlan.keeperWidth(screenWidth: 340) == 300)
        #expect(SayCoachPlan.keeperWidth(screenWidth: 320) == 280)      // 屏宽 − 24 − 16
    }

    @Test func shopBubbleWidthIs262UnlessFoldedThenTheKeeperRule() {
        // 没翻：稿图的 262（402 / 393 / 375 都一样）；翻上去（SE 上今天）：min(300, 屏宽 − 40)
        for w in [402.0, 393.0, 375.0] { #expect(SayCoachPlan.shopBubbleWidth(folded: false, screenWidth: CGFloat(w)) == 262) }
        #expect(SayCoachPlan.shopBubbleWidth(folded: true, screenWidth: 375) == 300)
        #expect(SayCoachPlan.shopBubbleWidth(folded: true, screenWidth: 393) == 300)
        #expect(SayCoachPlan.shopBubbleWidth(folded: true, screenWidth: 402) == 300)
        #expect(SayCoachPlan.shopBubbleWidth(folded: true, screenWidth: 320) == 280)
        // 翻上去的宽 = ② 的宽
        #expect(SayCoachPlan.shopBubbleWidth(folded: true, screenWidth: 375) == SayCoachPlan.keeperWidth(screenWidth: 375))
    }

    @Test func standardHeightKeepsTheDecisionFromFlippingBack() {
        // SE：条顶 579，街底 391 ⇒ room = 579 − 14 − (391 + 34) = 140。① 在 262 宽上两行 65：140 < 65 + 24 + 65 = 154 ⇒ 翻上去；
        // 翻上去变宽 300，① 少成一行 45.5：只看这个高 140 ≥ 45.5 + 24 + 65 = 134.5 ⇒ 会判成放得下、翻回去（来回闪）；带上 262 宽上量的高就一直是翻着的
        func plan(standard: CGFloat?) -> SayCoachPlan.Layout {
            SayCoachPlan.layout(SayCoachPlan.Measures(screenHeight: se, streetBottom: 391, shopRowTop: 250, todayTop: 77,
                                                      shopHeight: 45.5, keeperHeight: 65, shopHeightStandard: standard))
        }
        #expect(plan(standard: nil).isFolded == false)
        let folded = plan(standard: 65)
        #expect(folded.isFolded)
        #expect(folded.shopTop == 190.5)               // 位置用当前的高：250 − 14 − 45.5
        // 262 宽上的高和当前的高一样（没翻过）：判得和原来一模一样
        let same = SayCoachPlan.layout(m(se, street: 481.5, row: 310.5, today: 111, h1: 45.5, h2: 65))
        let withStandard = SayCoachPlan.layout(SayCoachPlan.Measures(screenHeight: se, streetBottom: 481.5, shopRowTop: 310.5, todayTop: 111,
                                                                     shopHeight: 45.5, keeperHeight: 65, shopHeightStandard: 45.5))
        #expect(same == withStandard)
    }

    // MARK: 放得下 = 稿图

    @Test func roomyScreenKeepsTheDraft() {
        // 402：街底 494（英文稿「牌子底到 494」）、① 两行 65、② 两行 65：room = 874 − 88 − 14 − (494 + 34) = 244 ≥ 154
        let l = SayCoachPlan.layout(m(tall, street: 494, row: 331, today: 111, h1: 65, h2: 65))
        #expect(l.isFolded == false)
        #expect(l.shopTop == 528)
        #expect(l.shopDirection == .up)
        #expect(l.showsKeeper)
        #expect(l.keeperInset == 137)
    }

    @Test func shopTopFollowsTheStreetWhenTheStreetIsLow() {
        // 街底 + 34 比 528 还低：① 跟着街走（和原来一样），放得下的话照旧
        let l = SayCoachPlan.layout(m(tall, street: 520, row: 331, today: 111, h1: 51.5, h2: 65))
        #expect(l.isFolded == false)
        #expect(l.shopTop == 554)
    }

    @Test func theCriterionIsStrict() {
        // room = 874 − 88 − 14 − (street + 34) = 738 − street；need = 65 + 24 + 65 = 154
        let fits = SayCoachPlan.layout(m(tall, street: 584, row: 300, today: 111, h1: 65, h2: 65))
        #expect(fits.isFolded == false)             // room 154 = need 154 ⇒ 放得下
        let breaks = SayCoachPlan.layout(m(tall, street: 584.5, row: 300, today: 111, h1: 65, h2: 65))
        #expect(breaks.isFolded)                    // room 153.5 < 154 ⇒ 放不下
    }

    // MARK: 放不下（SE）

    @Test func seChineseFoldsAndDropsTheKeeperBubble() {
        // room = 579 − 14 − (481.5 + 34) = 49.5 < 45.5 + 24 + 65
        let l = SayCoachPlan.layout(m(se, street: 481.5, row: 310.5, today: 111, h1: 45.5, h2: 65))
        #expect(l.isFolded)
        #expect(l.shopDirection == .down)
        #expect(l.shopTop == 251)                   // 招牌排顶 310.5 − 14 − 45.5
        // ② 底 565、顶（连编号方块）565 − 65 − 13 = 487 < 街底 + 7 = 488.5 ⇒ 不画
        #expect(l.showsKeeper == false)
        #expect(l.keeperInset == 102)               // 667 − 565
    }

    @Test func seEnglishFoldsAndDropsTheKeeperBubble() {
        // room = 579 − 14 − (504 + 34) = 27 < 65 + 24 + 65
        let l = SayCoachPlan.layout(m(se, street: 504, row: 325.5, today: 111, h1: 65, h2: 65))
        #expect(l.isFolded)
        #expect(l.shopDirection == .down)
        #expect(l.shopTop == 246.5)                 // 325.5 − 14 − 65
        #expect(l.showsKeeper == false)             // 565 − 65 − 13 = 487 < 504 + 7 = 511
    }

    @Test func keeperBubbleComesBackWhenThereIsRoomBetweenStreetAndBar() {
        // G1（整页上移 34）/ G2（掌柜条离底 14）做完之后的 SE 的样子（假设的数：街底 440、招牌排顶 276、今天块顶 77）：
        // 565 − 65 − 13 = 487 ≥ 440 + 7 ⇒ ② 回来；room = 579 − 14 − 474 = 91 < 134.5 ⇒ 仍翻 ①
        let l = SayCoachPlan.layout(m(se, street: 440, row: 276, today: 77, h1: 45.5, h2: 65))
        #expect(l.isFolded)
        #expect(l.shopDirection == .down)
        #expect(l.showsKeeper)
        #expect(l.keeperInset == 102)
    }

    @Test func keeperBubbleIsKeptWhenItFitsToTheLastPoint() {
        // ② 顶（连方块）刚好 = 街底 + 7 ⇒ 画；多 0.5 ⇒ 不画
        let on = SayCoachPlan.layout(m(se, street: 487 - 7, row: 276, today: 77, h1: 45.5, h2: 65))
        #expect(on.showsKeeper)
        let off = SayCoachPlan.layout(m(se, street: 487 - 7 + 0.5, row: 276, today: 77, h1: 45.5, h2: 65))
        #expect(off.showsKeeper == false)
    }

    @Test func shopBubbleNeverRisesAboveTheTodayBlockPlus30() {
        // 招牌排顶 150：150 − 14 − 65 = 71，比今天块顶 111 + 30 = 141 还高 ⇒ 顶压在 141
        let l = SayCoachPlan.layout(m(se, street: 481.5, row: 150, today: 111, h1: 65, h2: 65))
        #expect(l.isFolded)
        #expect(l.shopTop == 141)
    }

    // MARK: 没量到 = 稿图

    @Test func unmeasuredFallsBackToTheDraft() {
        let none = SayCoachPlan.layout(m(se, street: 0, row: nil, today: nil, h1: nil, h2: nil))
        #expect(none.isFolded == false)
        #expect(none.shopTop == 528)
        #expect(none.shopDirection == .up)
        #expect(none.showsKeeper)
        #expect(none.keeperInset == 137)
        // 有街底、没有招牌排顶：判不了，照稿图（不翻）
        let noRow = SayCoachPlan.layout(m(se, street: 481.5, row: nil, today: 111, h1: 45.5, h2: 65))
        #expect(noRow.isFolded == false)
        #expect(noRow.shopTop == 528)
        // 有锚点、气泡高还没量到：同上
        let noHeight = SayCoachPlan.layout(m(se, street: 481.5, row: 310.5, today: 111, h1: 45.5, h2: nil))
        #expect(noHeight.isFolded == false)
    }

    // MARK: 总开关开了以后读表：顶上位移、条离底（寅）

    @Test func topShiftMovesTheDraftsShopTopAndBarBottomMovesTheKeeperBubble() {
        // 手机默认（topShift 0、barBottom 30）一个数不变
        #expect(SayCoachPlan.keeperBottom(barBottom: 30) == SayCoachPlan.keeperBottom)
        let phoneDefault = SayCoachPlan.layout(SayCoachPlan.Measures(screenHeight: tall, streetBottom: 0))
        #expect(phoneDefault.shopTop == 528 && phoneDefault.keeperInset == 137)
        // SE：topShift −34、条离底 14 —— 没翻时 ① 顶 528 − 34、② 框底离屏底 = 14 + 58 + 49
        let normal = SayCoachPlan.layout(SayCoachPlan.Measures(screenHeight: se, topShift: -34, barBottom: 14, streetBottom: 300))
        #expect(normal.shopTop == 494)
        #expect(normal.keeperInset == 121)
        #expect(!normal.isFolded)
        // SE 翻上去的那种：② 底 = 屏高 − 14 − 58 − 14（条顶 595 − 箭头那 14），离屏底 86
        let folded = SayCoachPlan.layout(SayCoachPlan.Measures(screenHeight: se, topShift: -34, barBottom: 14, streetBottom: 440,
                                                              shopRowTop: 276, todayTop: 77, shopHeight: 45.5, keeperHeight: 65))
        #expect(folded.isFolded)
        #expect(folded.keeperInset == 86)
        #expect(se - folded.keeperInset == se - 14 - 58 - 14, "② 底 = 屏高 − 14 − 58 − 14")
        #expect(folded.showsKeeper)
        // 街底比位移后的 528 还低时，① 顶跟街底走（不会被位移推进街里）
        let low = SayCoachPlan.layout(SayCoachPlan.Measures(screenHeight: se, topShift: -34, barBottom: 14, streetBottom: 481.5))
        #expect(low.shopTop == 515.5)
        // iPad 兼容窗口 +16：① 顶 544
        #expect(SayCoachPlan.layout(SayCoachPlan.Measures(screenHeight: 1180, topShift: 16, streetBottom: 0)).shopTop == 544)
    }
}
