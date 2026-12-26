//
//  SmallN1Tests.swift
//  下一版 · 小屏 N1（设计答复 141 第 2 条 + G5、145）：两个纯函数。
//
//  ① `STSheetScrollFade`：弹层中段能滑时，截口那两条 18 点渐隐画不画（在顶上 / 在中间 / 在底 / 内容刚好等高 / 浮点尾巴 / 回弹拉过头 / 内边距），
//     与一进来停在哪头时的初值；
//  ② `KeeperConsentFit.plan`：同意卡放不放得下 —— 放得下滚到底（402 / iPhone 16 走这一支）；放不下对齐卡顶（偏移 = 顶部安全区 + 8）；
//     卡高 / 滚动区高量不到当放得下；刚好等高的边界。
//  跑法：bash scripts/v7/test.sh financeTests/V7/Design（一次只传一个套件，见 CLAUDE.md）
//

import Testing
import SwiftUI
@testable import finance

@MainActor
@Suite("小屏 N1 · 弹层截口渐隐与同意卡对齐")
struct SmallN1Tests {

    // MARK: ① 弹层截口渐隐

    /// 内容 600、容器 400（最多能滑 200）的 ScrollView，滑到 `offset`。
    private func fade(_ offset: CGFloat, content: CGFloat = 600, container: CGFloat = 400,
                      insetTop: CGFloat = 0, insetBottom: CGFloat = 0) -> STSheetScrollFade.Edges {
        STSheetScrollFade.edges(offset: offset, contentHeight: content, containerHeight: container,
                                insetTop: insetTop, insetBottom: insetBottom)
    }

    @Test func fadeHeightIsEighteen() {
        #expect(STSheetScrollFade.height == 18)
    }

    @Test func fadeAtTopOnlyBottomEdge() {
        // 一进来停在顶上：只有下沿那条
        let e = fade(0)
        #expect(e.top == false)
        #expect(e.bottom == true)
    }

    @Test func fadeInTheMiddleBothEdges() {
        let e = fade(100)
        #expect(e.top == true)
        #expect(e.bottom == true)
    }

    @Test func fadeAtBottomOnlyTopEdge() {
        let e = fade(200)
        #expect(e.top == true)
        #expect(e.bottom == false)
    }

    @Test func fadeNoneWhenContentFitsExactly() {
        // 内容刚好等高：没有可滑的量，两条都不画
        let e = fade(0, content: 400, container: 400)
        #expect(e.top == false)
        #expect(e.bottom == false)
    }

    @Test func fadeIgnoresFloatingPointTail() {
        // 内容只比容器高 0.3（≤ 0.5 的余量）：当作放得下，不画下沿
        #expect(fade(0, content: 400.3, container: 400).bottom == false)
        // 滑到离底只差 0.3：当作到底了
        #expect(fade(199.7).bottom == false)
        #expect(fade(199.7).top == true)
        // 离顶只差 0.3：当作还在顶上
        #expect(fade(0.3).top == false)
        #expect(fade(0.3).bottom == true)
    }

    @Test func fadeJustPastTolerance() {
        // 超出 0.6 > 0.5：算还有内容
        #expect(fade(0, content: 400.6, container: 400).bottom == true)
        #expect(fade(0.6).top == true)
        #expect(fade(199.4).bottom == true)
    }

    @Test func fadeRubberBandOverscroll() {
        // 回弹拉过头：顶上拉过头（offset < 0）不算「不在顶上」、下面仍有内容；底下拉过头不算「下面还有」
        let pastTop = fade(-20)
        #expect(pastTop.top == false)
        #expect(pastTop.bottom == true)
        let pastBottom = fade(230)
        #expect(pastBottom.top == true)
        #expect(pastBottom.bottom == false)
    }

    @Test func fadeCountsContentInsets() {
        // 上内边距 50：停在顶上时 offset = -50，已滑过的量 = 0
        let atTop = fade(-50, insetTop: 50)
        #expect(atTop.top == false)
        #expect(atTop.bottom == true)
        // 下内边距 34：最多能滑 600 + 34 − 400 = 234，滑到 234 就是到底
        let atBottom = fade(234, insetBottom: 34)
        #expect(atBottom.top == true)
        #expect(atBottom.bottom == false)
        #expect(fade(233, insetBottom: 34).bottom == true)
    }

    @Test func fadeInitialFollowsTheStartAnchor() {
        // nil / .top：停在顶上，只有下沿那条
        #expect(STSheetScrollFade.initial(anchor: nil) == STSheetScrollFade.Edges(top: false, bottom: true))
        #expect(STSheetScrollFade.initial(anchor: .top) == STSheetScrollFade.Edges(top: false, bottom: true))
        // .bottom：停在底，只有上沿那条
        #expect(STSheetScrollFade.initial(anchor: .bottom) == STSheetScrollFade.Edges(top: true, bottom: false))
        // 在中间：两条都有
        #expect(STSheetScrollFade.initial(anchor: .center) == STSheetScrollFade.Edges(top: true, bottom: true))
    }

    @Test func fadeInitialMatchesTheDefaultStartAnchor() {
        // 默认值（`STOverflowStart.anchor` = nil）一进来：只有下沿那条
        #expect(STSheetScrollFade.initial(anchor: STOverflowStart.anchor) == STSheetScrollFade.Edges(top: false, bottom: true))
    }

    // MARK: ② 同意卡对齐

    /// 底下那块：foot + 条下面那行字抬高的 barLift，键盘没起来。
    private var reserve: CGFloat { ST.M.footHeight + KeeperAILabel.barLift }

    @Test func consentFitsScrollsToBottom() {
        // iPhone 16 Pro Max / 402 级：滚动区 874、顶部安全区 59、底下那块 112 ⇒ 可见 703，卡 400 放得下
        let plan = KeeperConsentFit.plan(cardHeight: 400, containerHeight: 874, topInset: 59, bottomReserve: reserve)
        #expect(plan == .scrollToBottom)
    }

    @Test func consentTallerThanVisibleAlignsCardTop() {
        // SE 级：滚动区 667、顶部安全区 20、底下那块 112 ⇒ 可见 535，卡 600 放不下
        let plan = KeeperConsentFit.plan(cardHeight: 600, containerHeight: 667, topInset: 20, bottomReserve: reserve)
        guard case .alignCardTop(let anchorY, let offset) = plan else {
            Issue.record("放不下该对齐卡顶")
            return
        }
        #expect(offset == 28)                                        // 顶部安全区 20 + 8
        #expect(abs(anchorY - 28.0 / 666.0) < 1e-9)                  // d / (滚动区高 − 锚高 1)
        #expect(anchorY >= 0 && anchorY <= 1)
    }

    @Test func consentOffsetIsTopInsetPlusEight() {
        // 偏移 = 顶部安全区 + 8：灵动岛机型 59 → 67；横屏 / 没有安全区 0 → 8
        let cases: [(inset: CGFloat, want: CGFloat)] = [(59, 67), (0, 8), (20, 28)]
        for (inset, want) in cases {
            let plan = KeeperConsentFit.plan(cardHeight: 900, containerHeight: 700, topInset: inset, bottomReserve: reserve)
            guard case .alignCardTop(_, let offset) = plan else {
                Issue.record("放不下该对齐卡顶")
                return
            }
            #expect(offset == want)
        }
    }

    @Test func consentCardTallerThanTheWholeContainerStillAligns() {
        // 卡比整个滚动区还高（英文卡在小屏上）：照样对齐卡顶，锚点仍在 [0, 1]
        let plan = KeeperConsentFit.plan(cardHeight: 700, containerHeight: 667, topInset: 20, bottomReserve: reserve)
        guard case .alignCardTop(let anchorY, _) = plan else {
            Issue.record("放不下该对齐卡顶")
            return
        }
        #expect(anchorY > 0 && anchorY < 1)
    }

    @Test func consentMissingMeasureScrollsToBottom() {
        // 量不到卡高 / 滚动区高：当放得下，滚到底（同改之前）
        #expect(KeeperConsentFit.plan(cardHeight: nil, containerHeight: 667, topInset: 20, bottomReserve: reserve) == .scrollToBottom)
        #expect(KeeperConsentFit.plan(cardHeight: 900, containerHeight: nil, topInset: 20, bottomReserve: reserve) == .scrollToBottom)
        #expect(KeeperConsentFit.plan(cardHeight: nil, containerHeight: nil, topInset: 20, bottomReserve: reserve) == .scrollToBottom)
    }

    @Test func consentExactlyAsTallAsVisibleScrollsToBottom() {
        // 边界：可见 = 667 − 20 − 112 = 535。刚好等高、超出 0.5 以内（浮点尾巴）当放得下
        #expect(KeeperConsentFit.plan(cardHeight: 535, containerHeight: 667, topInset: 20, bottomReserve: reserve) == .scrollToBottom)
        #expect(KeeperConsentFit.plan(cardHeight: 535.3, containerHeight: 667, topInset: 20, bottomReserve: reserve) == .scrollToBottom)
        #expect(KeeperConsentFit.plan(cardHeight: 535.5, containerHeight: 667, topInset: 20, bottomReserve: reserve) == .scrollToBottom)
        // 超出 0.6 > 0.5：放不下
        #expect(KeeperConsentFit.plan(cardHeight: 535.6, containerHeight: 667, topInset: 20, bottomReserve: reserve) != .scrollToBottom)
    }

    @Test func consentKeyboardShrinksTheVisibleArea() {
        // 键盘起来 260：底下那块 = 112 + 260 = 372 ⇒ 可见 667 − 20 − 372 = 275；卡 400 在没键盘时放得下、有键盘就放不下
        #expect(KeeperConsentFit.plan(cardHeight: 400, containerHeight: 667, topInset: 20, bottomReserve: reserve) == .scrollToBottom)
        #expect(KeeperConsentFit.plan(cardHeight: 400, containerHeight: 667, topInset: 20, bottomReserve: reserve + 260) != .scrollToBottom)
    }

    @Test func consentDegenerateContainerScrollsToBottom() {
        // 滚动区高 ≤ 锚高（不会有，防除零 / 负数）：当放得下
        #expect(KeeperConsentFit.plan(cardHeight: 900, containerHeight: 1, topInset: 0, bottomReserve: 0) == .scrollToBottom)
    }

    @Test func consentTopGapAndAnchorConstants() {
        #expect(KeeperConsentFit.topGap == 8)
        #expect(KeeperConsentFit.anchorHeight == 1)
    }

    @Test func consentAnchorIDIsStablePerCard() {
        let a = UUID(), b = UUID()
        #expect(KeeperConsentFit.anchorID(a) == KeeperConsentFit.anchorID(a))
        #expect(KeeperConsentFit.anchorID(a) != KeeperConsentFit.anchorID(b))
    }

    // MARK: ② 补：① 支（新一轮里摆出没答的同意卡）靠它认卡

    private func consent(_ decision: AssistantConsent? = nil) -> KeeperConsentCardModel {
        let card = KeeperConsentCardModel(onDeviceReady: true)
        card.decision = decision
        return card
    }

    @Test func pendingConsentIDFindsTheUnansweredCardOfTheLastTurn() {
        let chat = KeeperChat()
        let turn = chat.begin(said: "星巴克 32", at: MockupFixture.now)
        let card = consent()
        turn.add(.consent(card))
        #expect(KeeperHomeScroll.pendingConsentID(chat) == card.id)
    }

    @Test func pendingConsentIDIsNilWhenAnsweredOrAbsent() {
        for decision in [AssistantConsent.granted, .declined] {
            let chat = KeeperChat()
            let turn = chat.begin(said: "星巴克 32", at: MockupFixture.now)
            turn.add(.consent(consent(decision)))
            #expect(KeeperHomeScroll.pendingConsentID(chat) == nil)
        }
        let plain = KeeperChat()
        let turn = plain.begin(said: "这个月咖啡多少", at: MockupFixture.now)
        turn.say = KeeperSay("10 张小票")
        #expect(KeeperHomeScroll.pendingConsentID(plain) == nil)
        #expect(KeeperHomeScroll.pendingConsentID(KeeperChat()) == nil)
    }

    @Test func pendingConsentIDOnlyLooksAtTheLastTurn() {
        let chat = KeeperChat()
        let first = chat.begin(said: "星巴克 32", at: MockupFixture.now)
        first.add(.consent(consent()))                               // 上一轮还挂着一张没答的
        let second = chat.begin(said: "这个月咖啡多少", at: MockupFixture.now)
        second.say = KeeperSay("10 张小票")
        #expect(KeeperHomeScroll.pendingConsentID(chat) == nil)
    }

    @Test func pendingConsentIDTakesTheLastOfSeveral() {
        let chat = KeeperChat()
        let turn = chat.begin(said: "星巴克 32", at: MockupFixture.now)
        let a = consent(), b = consent()
        turn.add(.consent(a))
        turn.add(.consent(b))
        #expect(KeeperHomeScroll.pendingConsentID(chat) == b.id)
        #expect(KeeperHomeScroll.pendingConsentID(chat) != a.id)
    }
}
