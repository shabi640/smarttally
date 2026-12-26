//
//  SmallN3Tests.swift
//  下一版 · 小屏 N3（设计答复 142，所有者已点头）：收摊小票 04 / 订阅成功小票 101 / 123 / 135 被 lead「牵住」的排法。
//
//  钉住纯函数 `STPrintedPlace.plan`（块顶该在哪、放不放得下）与 `bottomMargin(safeBottom:)`：
//  ① 402：块顶本来就在 [lead 底 + 12, lead 底 + 120] 里 ⇒ 位置 = 居中（(高 − 块高) / 2，一个数都不变）、不滑；
//  ② SE：居中的顶太靠上 ⇒ 被夹到下限（lead 底 + 12，或有白贴纸时贴纸底 + 6 更大就取它）；
//  ③ iPad：居中的顶太靠下 ⇒ 被夹到上限 lead 底 + 120；
//  ④ 没有 lead（08 / 19 / 113）⇒ 居中，不夹，哪怕块比屏高也不滑；
//  ⑤ 夹住以后块底超出「屏底 − 底边距」⇒ 要滑，块高收成「屏底 − 底边距 − 块顶」；刚好、浮点尾巴都当放得下；
//  ⑥ 底边距：底部安全区 > 0 取 34，否则 16。
//  排版本身（`STPrintedStage` 一遍排完、`ViewThatFits` 换成能滑的那支）是 SwiftUI 的事，这里测不到，要矮屏 / 402 实拍看。
//  数字取法：lead 底 = 90（顶）+ 17.6（11 × 1.6）+ 4 + 28.6（22 × 1.3）= 140.2；左上白贴纸底 ≈ 150 + 24 = 174（贴纸高 24 是估的，只用来钉「取大的」这条规矩）。
//  跑法：bash scripts/v7/test.sh financeTests/V7/Design（一次只传一个套件，见 CLAUDE.md）
//

import Testing
import SwiftUI
@testable import finance

@MainActor
@Suite("小屏 N3 · 出票小票块被 lead 牵住")
struct SmallN3Tests {

    /// 90 + 17.6 + 4 + 28.6：现在的 lead（顶 90，没跟状态栏走）报出来的底。
    private let leadBottom: CGFloat = 140.2
    /// 左上白贴纸（04 的「今天 5 章」）的底：离顶 150 + 贴纸高（估 24）。
    private let stickerBottom: CGFloat = 174

    private func plan(_ container: CGFloat, block: CGFloat, lead: CGFloat? = 140.2, sticker: CGFloat? = nil,
                      margin: CGFloat = 34) -> STPrintedPlace.Plan {
        STPrintedPlace.plan(containerHeight: container, blockHeight: block, leadBottom: lead, stickerBottom: sticker,
                            bottomMargin: margin)
    }

    // MARK: 常量

    @Test func constantsMatchTheAnswer() {
        #expect(STPrintedPlace.minGap == 12)
        #expect(STPrintedPlace.maxGap == 120)
        #expect(STPrintedPlace.stickerGap == 6)
        #expect(STPrintedPlace.bottomMarginWithBar == 34)
        #expect(STPrintedPlace.bottomMarginWithoutBar == 16)
        #expect(STPrintedPlace.sideInset == 34)
        #expect(STPrintedPlace.tolerance == STSheetOverflow.tolerance)
    }

    // MARK: ① 402：不变

    @Test func plan402KeepsTheCenteredTop() {
        // 04：块高 ≈ 492（量自稿图：块顶比 lead 底低 51）、402×874：居中的顶 191 在 [152.2, 260.2] 里（贴纸底 174 + 6 = 180 也比它小）
        let p = plan(874, block: 492, sticker: stickerBottom)
        let want: CGFloat = (874 - 492) / 2     // 期望值先落成 CGFloat 再比：#expect 右边的整数算式会按 Int 算（191 vs 191.0 / -16 vs -16.5）
        #expect(p.top == want)
        #expect(p.height == 492)
        #expect(p.scrolls == false)
    }

    @Test func plan402KeepsTheCenteredTopForEverySlipHeightInRange() {
        // 402 上 04 / 101 / 123 / 135 的块高（量自稿图 ≈ 468…492）：居中的顶都在范围里 ⇒ 夹不夹结果一样，一个数都不能变
        // （有贴纸时下限 180：块高 ≤ 514 居中的顶才 ≥ 180，这里扫 440…508）
        for h in stride(from: CGFloat(440), through: 508, by: 4) {
            let centered = (874 - h) / 2
            let p = plan(874, block: h, sticker: stickerBottom)
            #expect(p.top == centered)
            #expect(p.height == h)
            #expect(p.scrolls == false)
        }
    }

    @Test func plan402WithoutStickerAlsoKeepsIt() {
        // 订阅成功（101 / 123 / 135）没有贴纸
        let p = plan(874, block: 468)
        let want: CGFloat = (874 - 468) / 2
        #expect(p.top == want)
        #expect(p.scrolls == false)
    }

    // MARK: ② SE：被夹到下限

    @Test func planSEClampsUpToLeadBottomPlus12() {
        // SE 375×667、没有贴纸（订阅成功）、块高 468：居中的顶 99.5 < 152.2 ⇒ 152.2；块底 620.2 ≤ 667 − 16 ⇒ 放得下
        let p = plan(667, block: 468, margin: 16)
        #expect(p.top == leadBottom + 12)
        #expect(p.height == 468)
        #expect(p.scrolls == false)
    }

    @Test func planSEWithStickerTakesTheLowerFloor() {
        // 有贴纸：下限 = max(140.2 + 12, 174 + 6) = 180
        let p = plan(667, block: 440, sticker: stickerBottom, margin: 16)
        #expect(p.top == 180)
        #expect(p.scrolls == false)
    }

    @Test func planSEWithTheDesignersNumbersFitsWithoutScrolling() {
        // 设计答复 142 第 5 条的数（用了 G1：lead 顶 56、贴纸 86 / 116 —— 那是 G1 的事，这里只验这条规矩）：lead 底 106.2、贴纸底 140
        // ⇒ 下限 max(118.2, 146) = 146；块高 490 ⇒ 排到 636 ≤ 667 − 16 ⇒ 放得下
        let p = plan(667, block: 490, lead: 106.2, sticker: 140, margin: 16)
        #expect(p.top == 146)
        #expect(p.height == 490)
        #expect(p.scrolls == false)
    }

    // MARK: ③ iPad：被夹到上限

    @Test func planPadClampsDownToLeadBottomPlus120() {
        // iPad 11 寸 820×1180、块高 492：居中的顶 344 > 260.2 ⇒ 260.2（小票跟回标题下面）
        let p = plan(1180, block: 492, sticker: stickerBottom)
        #expect(p.top == leadBottom + 120)
        #expect(p.height == 492)
        #expect(p.scrolls == false)
    }

    @Test func centeredExactlyAtTheEdgesIsNotMoved() {
        // 居中的顶刚好 = 上限 / 下限：夹了也是它
        // （居中的顶是浮点除法，和下限 / 上限差不到 1e-9，比较留一点余量）
        let atCeiling = plan(874, block: 874 - 2 * (140.2 + 120))
        #expect(abs(atCeiling.top - (140.2 + 120)) < 0.000001)
        let atFloor = plan(874, block: 874 - 2 * (140.2 + 12))
        #expect(abs(atFloor.top - (140.2 + 12)) < 0.000001)
    }

    // MARK: ④ 没有 lead：居中、不夹、不滑

    @Test func noLeadCentersExactly() {
        // 08 / 19 / 113：y = (高 − 块高) / 2，不取整
        let p = plan(874, block: 333.3, lead: nil)
        #expect(p.top == (874 - 333.3) / 2)
        #expect(p.height == 333.3)
        #expect(p.scrolls == false)
    }

    @Test func noLeadNeverClampsEvenWhenBlockIsTallerThanScreen() {
        // 没有 lead 的出票照旧：比屏高也居中（顶是负的），不进「滑」那一支
        let p = plan(667, block: 700, lead: nil, margin: 16)
        let want: CGFloat = (667 - 700) / 2
        #expect(p.top == want)
        #expect(p.height == 700)
        #expect(p.scrolls == false)
    }

    @Test func noLeadIgnoresStickerFloorToo() {
        // 没有 lead 时贴纸也不起作用（08 只有右上的 gain，不传；这里钉「没 lead 就整个不夹」）
        let p = plan(874, block: 500, lead: nil, sticker: 600)
        let want: CGFloat = (874 - 500) / 2
        #expect(p.top == want)
    }

    // MARK: ⑤ 白贴纸取大的

    @Test func stickerFloorBeatsLeadFloorWhenLower() {
        // 贴纸底 200 + 6 = 206 > 152.2 ⇒ 206
        let p = plan(900, block: 600, sticker: 200)
        #expect(p.top == 206)
    }

    @Test func leadFloorBeatsStickerFloorWhenLower() {
        // 贴纸底 140 + 6 = 146 < 152.2 ⇒ 152.2
        let p = plan(700, block: 500, sticker: 140)
        #expect(p.top == leadBottom + 12)
    }

    @Test func stickerFloorBelowCeilingStillWins() {
        // 贴纸底很低（超过 lead 底 + 120）：下限比上限大时听下限的
        let p = plan(1200, block: 400, sticker: 300)
        #expect(p.top == 306)
        #expect(p.top > leadBottom + 120)
    }

    // MARK: ⑥ 块底超出：要滑

    @Test func overflowShrinksBlockToRoomAndScrolls() {
        // 667 高、没有横条（底边距 16）、块高 500、没贴纸：顶 152.2、块底 652.2 > 651 ⇒ 滑，块高 = 667 − 16 − 152.2 = 498.8
        let p = plan(667, block: 500, margin: 16)
        #expect(p.top == leadBottom + 12)
        #expect(p.scrolls == true)
        #expect(p.height == 667 - 16 - (leadBottom + 12))
    }

    @Test func overflowWithBarUsesTheBiggerBottomMargin() {
        // 同一个块，换成有横条的机器（底边距 34）：房间少 18，同样块高就更容易滑
        let noBar = plan(700, block: 520, margin: 16)
        let bar = plan(700, block: 520, margin: 34)
        #expect(noBar.scrolls == false)    // 700 − 16 − 152.2 = 531.8 ≥ 520
        #expect(bar.scrolls == true)       // 700 − 34 − 152.2 = 513.8 < 520
        #expect(bar.height == 700 - 34 - (leadBottom + 12))
    }

    @Test func blockBottomExactlyAtTheLimitFits() {
        let room: CGFloat = 700 - 16 - (140.2 + 12)
        let p = plan(700, block: room, margin: 16)
        #expect(p.scrolls == false)
        #expect(p.height == room)
    }

    @Test func floatingPointTailFits() {
        // 只超出 0.3（≤ 0.5）：当放得下，免得放得下时也进 ScrollView（字形会错不到 1 个像素）
        let room: CGFloat = 700 - 16 - (140.2 + 12)
        let p = plan(700, block: room + 0.3, margin: 16)
        #expect(p.scrolls == false)
        #expect(p.height == room + 0.3)
    }

    @Test func justOverTheToleranceScrolls() {
        let room: CGFloat = 700 - 16 - (140.2 + 12)
        let p = plan(700, block: room + 0.6, margin: 16)
        #expect(p.scrolls == true)
        #expect(p.height == room)
    }

    @Test func overflowHeightNeverGoesNegative() {
        // 离谱的小屏：房间算出负数也只收到 0
        let p = plan(150, block: 500, margin: 16)
        #expect(p.scrolls == true)
        #expect(p.height == 0)
    }

    @Test func clampedBlockNeverStartsAboveTheFloorOrBelowTheCeiling() {
        // 随便扫一遍屏高 × 块高：有 lead 时块顶一定在 [下限, max(下限, 上限)] 里
        for container in stride(from: CGFloat(500), through: 1400, by: 50) {
            for block in stride(from: CGFloat(300), through: 700, by: 25) {
                let p = plan(container, block: block, sticker: stickerBottom)
                #expect(p.top >= stickerBottom + 6 - 0.0001)
                #expect(p.top >= leadBottom + 12 - 0.0001)
                #expect(p.top <= max(stickerBottom + 6, leadBottom + 120) + 0.0001)
                if p.scrolls { #expect(p.height < block) } else { #expect(p.height == block) }
            }
        }
    }

    // MARK: ⑦ 底边距

    @Test func bottomMarginFollowsTheHomeBar() {
        #expect(STPrintedPlace.bottomMargin(safeBottom: 34) == 34)     // 刘海 / 灵动岛机型
        #expect(STPrintedPlace.bottomMargin(safeBottom: 20) == 34)     // iPad 的横条
        #expect(STPrintedPlace.bottomMargin(safeBottom: 0.5) == 34)
        #expect(STPrintedPlace.bottomMargin(safeBottom: 0) == 16)      // SE / Home 键机型
        #expect(STPrintedPlace.bottomMargin(safeBottom: -1) == 16)
    }

    // MARK: ⑧ 排版用的标记

    @Test func roleDefaultsToFree() {
        // 没标的孩子（右上贴纸）按 ZStack(.topLeading) 贴在左上角，不参与夹块顶
        #expect(STPrintedRoleKey.defaultValue == .free)
    }

    // MARK: ⑨ 顶上位移（SE −34、iPad 兼容窗口 +16）：lead 顶 = 90 + `pane.topShift`

    private func leadTop(_ pane: STPaneMetrics) -> CGFloat { 90 + pane.topShift }

    @Test func leadAndStickersFollowTheTopShift() {
        let se = STPhoneTier.metrics(windowHeight: 667, safeTop: 20, safeBottom: 0)
        #expect(leadTop(.phone) == 90)
        #expect(leadTop(se) == 56)                                   // SE：90 − 34
        #expect(120 + se.topShift == 86 && 150 + se.topShift == 116) // 两张贴纸
        let pad = STPhoneTier.metrics(windowHeight: 1180, safeTop: 24, safeBottom: 20, padCompat: true)
        #expect(leadTop(pad) == 106)                                 // iPad：90 + 16
        // 折叠屏的格恒 0：lead 顶不动
        #expect(leadTop(STPaneMetrics.duo(kind: .main, topBar: 0, rail: nil, compactHeight: false)) == 90)
    }

    /// lead 的实际底（块顶夹法量的是它）跟着位移走：SE lead 底 = 106.2，块顶下限 = 118.2。
    @Test func clampFollowsTheShiftedLeadBottom() {
        let se = STPhoneTier.metrics(windowHeight: 667, safeTop: 20, safeBottom: 0)
        let shiftedBottom = leadBottom + se.topShift                 // 140.2 − 34
        #expect(abs(shiftedBottom - 106.2) < 0.001)
        let p = plan(667, block: 490, lead: shiftedBottom, margin: 16)
        #expect(p.top >= shiftedBottom + 12 - 0.001)
    }
}
