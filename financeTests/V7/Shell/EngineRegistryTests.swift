//
//  EngineRegistryTests.swift
//  financeTests · v7 测试对账（T，2026-11-09）
//
//  `EngineRegistry.installAll()` 与各引擎 `install()` 的「只装一次、reset 之后能再装」。
//  为什么要这一组：
//  · E1 / E4 的 `install()` 原来各带一个不可重置的 `installed` 标 ⇒ `StreetEvents.reset()` 之后再装，章 / 月结单 / 告示 /
//    街上的东西四个处理器回不来（N-NOTES ④-7、E3-NOTES ⑤-9）；T 统一换成 `StreetEvents.installOnce`。
//  · `StickerEngine.install()` 里面那层 installOnce 原来与 `EngineRegistry` 外层同名（都叫 "StickerEngine"）⇒ 经 `installAll()`
//    装的时候里面那层永远不跑：U2 付款带「保」、掌柜「洗衣机保两年」只写小票的 `warrantyUntil`，靠这个处理器补保修件，
//    合流头上它一次都没登记上（T 发现，改成 "StickerEngine.on"）。
//  跑法：`bash scripts/v7/test.sh financeTests/EngineRegistryTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct EngineRegistryTests {

    /// 现在真登记处理器的引擎（其余 `install()` 是空函数）：章、月结单、掌柜（记最近一张）、22:00 提醒、小组件快照、
    /// 告示、街上的东西、贴纸（保修件跟小票走）—— 共 8 个（2026-11-09 合流头 + T 的改动后，`grep "StreetEvents.on" finance/V7` 数的）。
    private static let liveHandlers = 8

    @Test func installAllRegistersEachHandlerOnceAndComesBackAfterReset() {
        StreetEvents.reset()
        defer { StreetEvents.reset() }

        EngineRegistry.installAll()
        #expect(StreetEvents.handlerCount == Self.liveHandlers)

        // 再装一遍、单独再调各引擎的 install()：一个都不多。
        EngineRegistry.installAll()
        StampEngine.install()
        StatementEngine.install()
        BulletinEngine.install()
        ItemsEngine.install()
        StickerEngine.install()
        KeeperEngine.install()
        NotificationEngine.install()
        StreetWidgetSnapshotWriter.install()
        ShopsEngine.install()
        #expect(StreetEvents.handlerCount == Self.liveHandlers)

        // reset 之后装得回来（原来 E1 / E4 的不可重置标会让这里少 4 个）。
        StreetEvents.reset()
        #expect(StreetEvents.handlerCount == 0)
        EngineRegistry.installAll()
        #expect(StreetEvents.handlerCount == Self.liveHandlers)
    }

    @Test func singleEngineInstallComesBackAfterReset() {
        StreetEvents.reset()
        defer { StreetEvents.reset() }
        StampEngine.install()
        StampEngine.install()
        #expect(StreetEvents.handlerCount == 1)
        StreetEvents.reset()
        StampEngine.install()
        #expect(StreetEvents.handlerCount == 1)
    }

    /// 经 `installAll()` 装上的贴纸处理器真的在：只写了 `warrantyUntil` 的小票，发 `receiptWritten` 之后保修柜里有它那一件。
    @Test func stickerHandlerIsLiveThroughInstallAll() throws {
        StreetEvents.reset()
        defer { StreetEvents.reset() }
        EngineRegistry.installAll()

        let container = try SharedModelContainer.makeInMemoryContainer()
        let ctx = ModelContext(container)
        let bought = MockupFixture.date(2026, 11, 20, 12, 0)
        let until = StickerEngine.until(boughtOn: bought, years: 2)
        let tx = Transaction(amount: 399, currencyCode: "GBP", merchant: "Currys", date: bought,
                             category: "Home", createdAt: bought, warrantyUntil: until)
        ctx.insert(tx)
        try ctx.save()

        StreetEvents.post(.receiptWritten(tx), context: ctx)
        let item = try #require(StickerEngine.warranty(forReceipt: tx.id, context: ctx))
        #expect(item.until == until)
    }
}
