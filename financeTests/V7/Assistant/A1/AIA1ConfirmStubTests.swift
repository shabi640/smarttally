//
//  AIA1ConfirmStubTests.swift
//  financeTests · v7 AI 接口批 · 单元 A1：确认小票的固定排法、回执那一行的字、「撤销」去库里看、三张卡各状态能画出来
//
//  · 删除类 / 撤销不了的页眉与钮色（`KeeperConfirmCardStyle`）；
//  · 回执卡五种结果的字（`KeeperStubCopy`，对稿图 74 / 76 / 87）；
//  · 「撤销 / 已撤销 / 不画」看库里那条回执（真写一张、真撤一次）；
//  · 三张卡在每种状态下都能出一张非空的图（`ImageRenderer`；钮没接线时什么都不做）。
//

import Testing
import Foundation
import SwiftData
import SwiftUI
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIA1ConfirmStubTests {

    // MARK: 确认小票的页眉与钮色

    @Test func headAndOkColourFollowTone() {
        #expect(KeeperConfirmCardStyle.headRight(tone: .normal, number: "P-82", lang: "zh-Hans") == "No.P-82")
        #expect(KeeperConfirmCardStyle.headRight(tone: .destructive, number: "P-83", lang: "zh-Hans") == "删除 · 能撤销")
        #expect(KeeperConfirmCardStyle.headRight(tone: .irreversible, number: "P-95", lang: "zh-Hans") == "撤销不了")
        #expect(KeeperConfirmCardStyle.headRight(tone: .destructive, number: "P-83", lang: "en") == "DELETE · UNDOABLE")
        #expect(KeeperConfirmCardStyle.headRight(tone: .irreversible, number: "P-95", lang: "en") == "CAN'T BE UNDONE")

        #expect(KeeperConfirmCardStyle.headRightWarning(.normal) == false)
        #expect(KeeperConfirmCardStyle.headRightWarning(.destructive))
        #expect(KeeperConfirmCardStyle.headRightWarning(.irreversible))

        #expect(KeeperConfirmCardStyle.okStyle(.normal) == .lime)
        #expect(KeeperConfirmCardStyle.okStyle(.destructive) == .orange)
        #expect(KeeperConfirmCardStyle.okStyle(.irreversible) == .lime)   // 稿图 92「好 · 关掉」仍是荧光黄
    }

    @Test func buttonColoursAreThePaperOnes() {
        #expect(KeeperCardButtonColors(.orange).bg == ST.Color.orange)
        #expect(KeeperCardButtonColors(.lime).bg == ST.Color.lime)
        #expect(KeeperCardButtonColors(.paper).bg == ST.Color.pureWhite)
        #expect(KeeperCardButtonColors(.ghost).bg == .clear)
        #expect(KeeperCardButtonColors(.dim).fg == ST.Color.hex(0x8B8A85))
    }

    // MARK: 回执那一行的字

    @Test func loggedStubMatchesMockup74() {
        let id = UUID()
        let stub = KeeperStubCopy.logged(merchant: "星巴克", amount: "£32.00", shopLabel: "咖啡铺", receiptNo: 412,
                                         at: MockupFixture.date(2026, 11, 24, 14, 3), monthTotal: "£73.80", stamps: 1,
                                         recordID: id, link: nil, lang: "zh-Hans")
        #expect(stub.stamp == "已 记")
        #expect(stub.title == "星巴克 £32.00 → 咖啡铺")
        #expect(stub.sub == "No.0412 · 14:03 · 本月 £73.80")
        #expect(stub.gain == "+1 章")
        #expect(stub.recordID == id)
        #expect(stub.style == .done)

        let en = KeeperStubCopy.logged(merchant: "Starbucks", amount: "£32.00", shopLabel: "Coffee", receiptNo: 412,
                                       at: MockupFixture.date(2026, 11, 24, 14, 3), monthTotal: "£73.80", stamps: 2,
                                       recordID: nil, link: nil, lang: "en")
        #expect(en.stamp == "LOGGED")
        #expect(en.title == "Starbucks £32.00 → Coffee")
        #expect(en.sub == "No.0412 · 14:03 · month £73.80")
        #expect(en.gain == "+2 stamps")
        #expect(KeeperStubCopy.gain(stamps: 0, lang: "zh-Hans") == nil)
    }

    @Test func fourOutcomesMatchMockup76And87() {
        let off = KeeperStubCopy.declined(title: "删掉 Tesco £38.20", lang: "zh-Hans")
        #expect(off.stamp == "没 办")
        #expect(off.sub == "你按了「算了」")
        #expect(off.style == .off)
        #expect(off.recordID == nil)

        let fail = KeeperStubCopy.failed(title: "撤销 · 删了 星巴克 £4.60", reason: nil, lang: "zh-Hans")
        #expect(fail.stamp == "没办成")
        #expect(fail.sub == "小票在预览之后变了 · 没有自动重试")
        #expect(fail.style == .fail)
        let failReason = KeeperStubCopy.failed(title: "x", reason: "  那张小票已经删了  ", lang: "zh-Hans")
        #expect(failReason.sub == "那张小票已经删了")

        let exp = KeeperStubCopy.expired(title: "本月电力 £1,200 → £1,500", minutes: 10, lang: "zh-Hans")
        #expect(exp.stamp == "过 期")
        #expect(exp.sub == "摆了 10 分钟没按 · 什么都没改")
        #expect(exp.style == .off)

        let wait = KeeperStubCopy.waiting(title: "结账日 · 1 号 → 20 号", lang: "zh-Hans")
        #expect(wait.stamp == "等 着")
        #expect(wait.sub == "你正开着一张弹层 · 没有打断你")
        #expect(wait.style == .off)

        let en = KeeperStubCopy.declined(title: "Delete Tesco £38.20", lang: "en")
        #expect(en.stamp == "NOT DONE")
        #expect(en.sub == "you tapped Cancel")
        #expect(KeeperStubCopy.expired(title: "t", minutes: 10, lang: "en").stamp == "EXPIRED")
        #expect(KeeperStubCopy.failed(title: "t", reason: nil, lang: "en").stamp == "FAILED")
        #expect(KeeperStubCopy.waiting(title: "t", lang: "en").stamp == "WAITING")
    }

    @Test func fallbackCoversEveryState() {
        let lang = "zh-Hans"
        let applied = KeeperStubCopy.fallback(state: .applied, title: "星巴克 £32.00", appliedStamp: "已 记", lang: lang)
        #expect(applied.stamp == "已 记")
        #expect(applied.style == .done)
        #expect(KeeperStubCopy.fallback(state: .declined, title: "t", appliedStamp: "已 记", lang: lang).stamp == "没 办")
        #expect(KeeperStubCopy.fallback(state: .failed, title: "t", appliedStamp: "已 记", lang: lang).style == .fail)
        let expired = KeeperStubCopy.fallback(state: .expired, title: "t", appliedStamp: "已 记", lang: lang)
        #expect(expired.sub == "摆了 10 分钟没按 · 什么都没改")
    }

    // MARK: 撤销那颗：去库里看

    @Test func undoTagReadsTheRecord() throws {
        MockupFixture.apply(settings: ())
        let container = try SharedModelContainer.makeInMemoryContainer()
        let context = ModelContext(container)
        try MockupFixture.seed(into: context, lang: "zh-Hans")
        let coffee = try #require(ShopNaming.resolve("Coffee", context: context))
        let draft = ReceiptDraft(shopID: coffee.id, merchant: "星巴克", amount: 32, currencyCode: "GBP",
                                 date: MockupFixture.date(2026, 11, 24, 14, 3))
        let payment = try ReceiptWriter.pay(draft, shop: coffee, learn: false, context: context, now: MockupFixture.now)
        let recordID = try #require(payment.recordIDs.first)

        #expect(KeeperStubCopy.undoState(recordID: nil, context: context) == .none)
        #expect(KeeperStubCopy.undoState(recordID: UUID(), context: context) == .none)
        #expect(KeeperStubCopy.undoState(recordID: recordID, context: context) == .available)
        #expect(KeeperStubCopy.undoTitle(.available, lang: "zh-Hans") == "撤销")

        let record = try #require(HistoryEngine.record(id: recordID, context: context))
        let undo = try HistoryEngine.undo(record, context: context)
        #expect(KeeperStubCopy.undoState(recordID: recordID, context: context) == .undone)
        // N4（RULINGS F3-14）：撤过了不再是右边那颗换成「已撤销」—— 整行变灰纸、章换成「已撤销」、右边不画（`KeeperStubUndone.face`）。
        #expect(KeeperStubCopy.undoTitle(.undone, lang: "zh-Hans") == nil)
        #expect(KeeperStubCopy.undoTitle(.undone, lang: "en") == nil)
        // 「撤销了 …」那一条本身撤不了 ⇒ 不画
        #expect(KeeperStubCopy.undoState(recordID: undo.id, context: context) == .none)
        #expect(KeeperStubCopy.undoTitle(.none, lang: "zh-Hans") == nil)
    }

    // MARK: 三张卡在每种状态下都画得出来

    @Test func everyCardRendersInEveryState() throws {
        MockupFixture.apply(settings: ())
        let container = try SharedModelContainer.makeInMemoryContainer()
        let context = ModelContext(container)
        try MockupFixture.seed(into: context, lang: "zh-Hans")
        let coffee = try #require(ShopNaming.resolve("Coffee", context: context))
        let states: [KeeperCardState] = [.pending, .applied, .declined, .failed, .expired]
        for state in states {
            let draft = KeeperDraftCardModel(previewID: "p_1", draft: ReceiptDraft(shopID: coffee.id, merchant: "星巴克", amount: 32,
                                                                                 currencyCode: "GBP", date: MockupFixture.now),
                                             learnRule: true)
            draft.state = state
            let noShop = KeeperDraftCardModel(previewID: "p_2", draft: ReceiptDraft(merchant: "花店", amount: 18, currencyCode: "GBP",
                                                                                  date: MockupFixture.now),
                                              candidateShopIDs: [coffee.id])
            noShop.state = state
            let confirm = KeeperConfirmCardModel(previewID: "p_3", number: "P-3", title: "删掉这张小票", said: "你说：「删了」",
                                                 rows: [STReceiptRowModel(tm: "08:12", n: "星巴克", s: "咖啡", amount: "4.60")],
                                                 lines: [KeeperCardLine("金额", "£32.00 → £23.00", emphasis: "£23.00")],
                                                 warn: "撤销不了。", tone: .destructive, okTitle: "好 · 删掉", okIcon: "x")
            confirm.state = state
            for view in [AnyView(KeeperDraftCardView(model: draft)), AnyView(KeeperDraftCardView(model: noShop)),
                         AnyView(KeeperConfirmCardView(model: confirm))] {
                let size = render(view, container: container)
                #expect(size.width > 300, "state \(String(describing: state))")
                #expect(size.height > 30, "state \(String(describing: state))")
            }
        }
        let stub = KeeperStubCopy.waiting(title: "结账日 · 1 号 → 20 号", lang: "zh-Hans")
        #expect(render(AnyView(KeeperStubView(model: stub)), container: container).height > 30)
    }

    private func render(_ view: AnyView, container: ModelContainer) -> CGSize {
        let renderer = ImageRenderer(content: view.frame(width: 340).modelContainer(container))
        renderer.scale = 1
        return renderer.uiImage?.size ?? .zero
    }
}
