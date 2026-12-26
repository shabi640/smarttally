//
//  KeeperConsentReserveTests.swift
//  掌柜页 · 同意卡的落点（小屏 N1）和会话流底下那一格（「从备份恢复」的去处条）对同一块底一样算。
//
//  背景：`KeeperHome` 会话流最底下那一格（`bottomID`）在账本没打开、去处条（`RestoreDock`）出着时多留了 `dockReserve`（61）；
//  小屏 N1 的 `consentLanding()` 判「同意卡放不放得下」时扣的底下那块（`bottomReserve`）原来没算它。
//  现在两处都从 `KeeperHome.bottomSpacerHeight` / `consentBottomReserve` 取，这里钉三件事：
//  ① 平常（没有去处条、没有键盘）一个数不变；② 去处条出着时两处各多 61、两处只差硬影余量那 4；③ 卡刚好放得下 / 多 1pt 放不下的分界跟着去处条走。
//

import Testing
import SwiftUI
@testable import finance

@MainActor
@Suite("掌柜页 · 同意卡落点与会话流底下那一格")
struct KeeperConsentReserveTests {

    /// 硬影余量（`KeeperHome.shadowRoom`，私有；这里按它的值 4 写）：那一格比扣的底下那块多的就是它。
    private let shadowRoom: CGFloat = 4

    @Test func reserveWithoutDockAndKeyboardIsTheOldValue() {
        // 改之前：foot + barLift（+ 键盘）；平常 dockReserve = 0，不变。
        let old: CGFloat = ST.M.footHeight + KeeperAILabel.barLift
        let now: CGFloat = KeeperHome.consentBottomReserve(keyboard: 0, dockReserve: 0)
        #expect(now == old)
    }

    @Test func reserveWithKeyboardAndWithoutDockIsTheOldValue() {
        let keyboard: CGFloat = 336
        let old: CGFloat = ST.M.footHeight + KeeperAILabel.barLift + keyboard
        let now: CGFloat = KeeperHome.consentBottomReserve(keyboard: keyboard, dockReserve: 0)
        #expect(now == old)
    }

    @Test func dockAddsItsReserveToBothSides() {
        let dock: CGFloat = RestoreDock.reserve
        let reserve0: CGFloat = KeeperHome.consentBottomReserve(keyboard: 0, dockReserve: 0)
        let reserve1: CGFloat = KeeperHome.consentBottomReserve(keyboard: 0, dockReserve: dock)
        let spacer0: CGFloat = KeeperHome.bottomSpacerHeight(keyboard: 0, dockReserve: 0)
        let spacer1: CGFloat = KeeperHome.bottomSpacerHeight(keyboard: 0, dockReserve: dock)
        #expect(reserve1 - reserve0 == dock)
        #expect(spacer1 - spacer0 == dock)
        #expect(dock == 61)
    }

    @Test func spacerIsReservePlusShadowRoom() {
        // 两处只差硬影余量那 4：没有去处条 / 有去处条、没有键盘 / 有键盘，都一样。
        let dock: CGFloat = RestoreDock.reserve
        let cases: [(CGFloat, CGFloat)] = [(0, 0), (0, dock), (336, 0), (291, dock)]
        for (keyboard, dockReserve) in cases {
            let spacer: CGFloat = KeeperHome.bottomSpacerHeight(keyboard: keyboard, dockReserve: dockReserve)
            let reserve: CGFloat = KeeperHome.consentBottomReserve(keyboard: keyboard, dockReserve: dockReserve)
            #expect(spacer - reserve == shadowRoom)
        }
    }

    @Test func spacerWithoutDockAndKeyboardIsTheOldValue() {
        // body 里原来那一行：foot + barLift + shadowRoom + 键盘 + dockReserve。
        let old: CGFloat = ST.M.footHeight + KeeperAILabel.barLift + shadowRoom
        let now: CGFloat = KeeperHome.bottomSpacerHeight(keyboard: 0, dockReserve: 0)
        #expect(now == old)
    }

    @Test func cardThatJustFitsFlipsToAlignTopWhenTheDockAppears() {
        let container: CGFloat = 874
        let topInset: CGFloat = 62
        let dock: CGFloat = RestoreDock.reserve
        let reserve0: CGFloat = KeeperHome.consentBottomReserve(keyboard: 0, dockReserve: 0)
        let reserve1: CGFloat = KeeperHome.consentBottomReserve(keyboard: 0, dockReserve: dock)
        let visible0: CGFloat = container - topInset - reserve0     // 没有去处条时的可见区
        let visible1: CGFloat = container - topInset - reserve1     // 去处条出着时的可见区（少 61）
        #expect(visible0 - visible1 == dock)

        // 卡比有去处条时的可见区矮一点、又比没有时高 → 没有去处条滚到底；有去处条放不下，卡顶对齐。
        let card: CGFloat = visible1 + 10
        let without = KeeperConsentFit.plan(cardHeight: card, containerHeight: container, topInset: topInset, bottomReserve: reserve0)
        let with = KeeperConsentFit.plan(cardHeight: card, containerHeight: container, topInset: topInset, bottomReserve: reserve1)
        #expect(without == .scrollToBottom)
        if case .alignCardTop = with {} else { Issue.record("有去处条时这张卡放不下，该对齐卡顶") }

        // 分界：卡高 = 可见区 → 放得下；多 1pt → 放不下。
        let exact = KeeperConsentFit.plan(cardHeight: visible1, containerHeight: container, topInset: topInset, bottomReserve: reserve1)
        let over = KeeperConsentFit.plan(cardHeight: visible1 + 1, containerHeight: container, topInset: topInset, bottomReserve: reserve1)
        #expect(exact == .scrollToBottom)
        if case .alignCardTop = over {} else { Issue.record("多 1pt 就放不下，该对齐卡顶") }
    }

    @Test func reserveOnSEFollowsTheFootAndTheExtraLift() {
        // SE：foot 88 + 抬高 15（8 + 题 590 的 7）= 103；键盘 / 去处条照加；手机（pane 不给）仍是 104 + 8
        let se = STPhoneTier.metrics(windowHeight: 667, safeTop: 20, safeBottom: 0)
        #expect(KeeperHome.footReserve(se) == 103)
        #expect(KeeperHome.consentBottomReserve(keyboard: 300, dockReserve: 0, pane: se) == 403)
        #expect(KeeperHome.bottomSpacerHeight(keyboard: 0, dockReserve: 0, pane: se) == 107)
        #expect(KeeperHome.footReserve(.phone) == 112)
        #expect(KeeperHome.consentBottomReserve(keyboard: 0, dockReserve: 0) == 112)
    }
}
