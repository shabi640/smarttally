//
//  ShellHandoffTests.swift
//  financeTests · v7 导航壳（P1-N）
//
//  极速记账交接槽 → 壳的路由：判定真值表（`ShellHandoff.plan`）+ 用隔离的槽（各自一套 UserDefaults suite、
//  各自一份 DraftEditStore）走一遍 drain：手记一笔 → 06、改一笔 → 14、草稿 → 07、过期 → 掌柜说一句、弹层开着 → 等。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct ShellHandoffTests {

    private let receiptID = UUID(uuidString: "00000000-0000-4000-8000-0000000000C3")!

    private func isolated() -> (DraftHandoffRouter, UserDefaults, String) {
        let name = "ShellHandoffTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        return (DraftHandoffRouter(defaults: defaults), defaults, name)
    }

    @Test func planTruthTable() {
        typealias A = ShellHandoff.Action
        #expect(ShellHandoff.plan(draftDecision: .present(token: "t"), hasQuickAdd: true,
                                  editTransactionID: nil, busy: false) == A.presentDraft(token: "t"))
        #expect(ShellHandoff.plan(draftDecision: .expired(token: "t"), hasQuickAdd: false,
                                  editTransactionID: nil, busy: false) == A.expiredDraft(token: "t"))
        #expect(ShellHandoff.plan(draftDecision: .wait, hasQuickAdd: true,
                                  editTransactionID: nil, busy: true) == A.wait)
        #expect(ShellHandoff.plan(draftDecision: .idle, hasQuickAdd: false,
                                  editTransactionID: nil, busy: true) == A.none)
        #expect(ShellHandoff.plan(draftDecision: .idle, hasQuickAdd: true,
                                  editTransactionID: nil, busy: false) == A.quickAdd)
        #expect(ShellHandoff.plan(draftDecision: .idle, hasQuickAdd: true,
                                  editTransactionID: nil, busy: true) == A.wait)
        #expect(ShellHandoff.plan(draftDecision: .idle, hasQuickAdd: true,
                                  editTransactionID: receiptID.uuidString, busy: false) == A.quickAdd)
        #expect(ShellHandoff.plan(draftDecision: .idle, hasQuickAdd: false,
                                  editTransactionID: receiptID.uuidString, busy: false) == A.editReceipt(receiptID))
        #expect(ShellHandoff.plan(draftDecision: .idle, hasQuickAdd: false,
                                  editTransactionID: "garbage", busy: false) == A.dropEdit)
        #expect(ShellHandoff.plan(draftDecision: .idle, hasQuickAdd: true, editTransactionID: nil,
                                  busy: true, enteringReceipt: true) == A.quickAddAlreadyOpen)
        #expect(ShellHandoff.plan(draftDecision: .idle, hasQuickAdd: false, editTransactionID: receiptID.uuidString,
                                  busy: true, enteringReceipt: true) == A.wait)
    }

    @Test func aHalfFilledShopPageIsNeverThrownAway() throws {
        let (handoff, defaults, name) = isolated()
        defer { defaults.removePersistentDomain(forName: name) }
        let container = try SharedModelContainer.makeInMemoryContainer()
        let router = AppRouter()
        router.push(.shopPay(shopID: nil, draft: nil))           // 用户正在 06 上填着
        handoff.handOff(token: "tok-2", draft: TransactionDraft(amount: 7, currency: "GBP", merchant: "Pret",
                                                                categoryName: "Coffee"))
        handoff.handOffQuickAdd()

        let action = ShellHandoff.drain(router: router, bridge: KeeperBridge(), context: ModelContext(container),
                                        handoff: handoff, store: DraftEditStore())
        #expect(action == .wait)
        #expect(router.path == [.shopPay(shopID: nil, draft: nil)])   // 那一页还在
        #expect(handoff.slot?.token == "tok-2")                         // 草稿原样等着

        router.pop()                                                    // 他退出来了：闸门放开再取
        let next = ShellHandoff.drain(router: router, bridge: KeeperBridge(), context: ModelContext(container),
                                      handoff: handoff, store: DraftEditStore())
        #expect(next == .presentDraft(token: "tok-2"))
    }

    @Test func quickAddOpensAnEmptyShopPageOnTheStreet() throws {
        let (handoff, defaults, name) = isolated()
        defer { defaults.removePersistentDomain(forName: name) }
        let container = try SharedModelContainer.makeInMemoryContainer()
        let router = AppRouter()
        router.go(.ledger)
        handoff.handOffQuickAdd()

        let action = ShellHandoff.drain(router: router, bridge: KeeperBridge(), context: ModelContext(container),
                                        handoff: handoff, store: DraftEditStore())
        #expect(action == .quickAdd)
        #expect(router.channel == .street)
        #expect(router.path == [.shopPay(shopID: nil, draft: nil)])
        #expect(!handoff.hasPendingQuickAdd)                 // 消费掉了
        #expect(ShellHandoff.drain(router: router, bridge: KeeperBridge(), context: ModelContext(container),
                                   handoff: handoff, store: DraftEditStore()) == .none)
    }

    @Test func editHandoffOpensThatReceipt() throws {
        let (handoff, defaults, name) = isolated()
        defer { defaults.removePersistentDomain(forName: name) }
        let container = try SharedModelContainer.makeInMemoryContainer()
        let router = AppRouter()
        handoff.handOffEditTransaction(id: receiptID.uuidString)

        let action = ShellHandoff.drain(router: router, bridge: KeeperBridge(), context: ModelContext(container),
                                        handoff: handoff, store: DraftEditStore())
        #expect(action == .editReceipt(receiptID))
        #expect(router.path == [.receipt(receiptID)])
        #expect(handoff.editTransactionSlot == nil)
    }

    @Test func draftHandoffOpensTheKeeperLedShopPage() throws {
        let (handoff, defaults, name) = isolated()
        defer { defaults.removePersistentDomain(forName: name) }
        let container = try SharedModelContainer.makeInMemoryContainer()
        let router = AppRouter()
        let legacy = TransactionDraft(amount: 32, currency: "gbp", merchant: "Starbucks", categoryName: "Coffee")
        handoff.handOff(token: "tok-1", draft: legacy)

        let action = ShellHandoff.drain(router: router, bridge: KeeperBridge(), context: ModelContext(container),
                                        handoff: handoff, store: DraftEditStore())
        #expect(action == .presentDraft(token: "tok-1"))
        guard case .shopPay(_, let draft)? = router.path.last, let draft else {
            Issue.record("没推出带草稿的进店页：\(router.path)")
            return
        }
        #expect(draft.amount == 32)
        #expect(draft.currencyCode == "GBP")
        #expect(draft.merchant == "Starbucks")
        #expect(handoff.slot == nil)                         // present 即消费
        #expect(handoff.pending == nil)
    }

    @Test func expiredDraftMakesTheKeeperSayIt() throws {
        let (handoff, defaults, name) = isolated()
        defer { defaults.removePersistentDomain(forName: name) }
        let container = try SharedModelContainer.makeInMemoryContainer()
        let router = AppRouter()
        let bridge = KeeperBridge()
        handoff.handOff(token: "tok-old", draft: TransactionDraft(amount: 5, currency: "GBP", merchant: "Pret",
                                                                  categoryName: "Coffee"))
        // 11 分钟之后才来取（TTL 10 分钟）。
        let action = ShellHandoff.drain(router: router, bridge: bridge, context: ModelContext(container),
                                        handoff: handoff, store: DraftEditStore(),
                                        now: Date().addingTimeInterval(11 * 60))
        #expect(action == .expiredDraft(token: "tok-old"))
        #expect(router.path.isEmpty)                         // ⛔ 不静默给一张空的
        #expect(bridge.line == ShellHandoff.expiredLine)
        #expect(handoff.pending == nil)
    }

    @Test func openSheetMakesTheHandoffWait() throws {
        let (handoff, defaults, name) = isolated()
        defer { defaults.removePersistentDomain(forName: name) }
        let container = try SharedModelContainer.makeInMemoryContainer()
        let router = AppRouter()
        router.present(.power)
        handoff.handOffQuickAdd()

        let action = ShellHandoff.drain(router: router, bridge: KeeperBridge(), context: ModelContext(container),
                                        handoff: handoff, store: DraftEditStore())
        #expect(action == .wait)
        #expect(handoff.hasPendingQuickAdd)                  // 原样留着
        #expect(router.sheet == .power)
    }
}
