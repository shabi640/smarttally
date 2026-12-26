//
//  KeeperActions.swift
//  finance · v7 掌柜（P1-E7）
//
//  掌柜 / 通知要**同步**写别的引擎的表（电力、额度、先问我账单、收摊），但引擎之间⛔ 不互相 import 类型、
//  事件总线又是「通知」不是「调用」（写入要当场拿回回执）。所以这里留两只可注入的协议：
//  · 默认实现一律抛「未接线」，掌柜照样能摆确认小票、按「好」时如实说一句「还没接上」；
//  · 总控合流时注入真实实现：`KeeperEngine.sharedActions = …`（PowerEngine.set / remove、ShopsEngine.setLimit、
//    BillsEngine.post、StampEngine.activeAwardIDs）与 `NotificationEngine.actions = …`
//    （`DayCloseEngine.close(dayKey:)`，收的是那条通知所属的那一天）。
//
//  ⚠️ 与简报的签名差一个 `context:` 参数：真实实现（`PowerEngine.set(amount:by:context:)` 那一族）都要 ModelContext，
//     单测又用各自的内存库 —— 从调用方传进来比实现里自己去拿 `SharedModelContainer` 干净。
//

import Foundation
import SwiftData

/// 掌柜要同步写别的引擎时走的口子。实现方负责记回执（`HistoryEngine.record(actor: .keeper, …)`）并发事件。
@MainActor protocol KeeperActions {
    /// 设本月电力（主币种）。→ PowerEngine.set(amount:by: "keeper", context:)
    func setPower(_ amount: Double, context: ModelContext) throws -> ChangeRecord
    /// 不要电力了。→ PowerEngine.remove(context:)
    func removePower(context: ModelContext) throws -> ChangeRecord
    /// 按店额度：`shop` = 店的规范名；`amount == nil` = 不定额度了。→ ShopsEngine.setLimit(_:amount:context:)
    func setLimit(shop: String, amount: Double?, context: ModelContext) throws -> ChangeRecord
    /// 「电费 68」= 点了 50 屏「打这张」：`name` = 模板的商户名。→ BillsEngine.post(_:amount:context:)
    func postDueBill(name: String, amount: Double, context: ModelContext) throws -> ChangeRecord
    /// 一张小票身上还算数的章 / 封的 id（删小票之前取，回执的 awardIDs 用它）。→ StampEngine.activeAwardIDs(for:)
    /// 只读；默认实现按 `Award.sourceID` 直接查（与 StampEngine 同一张表），总控注入后以 E1 为准。
    func activeAwardIDs(for receiptID: UUID, context: ModelContext) -> [UUID]
}

/// 通知动作要同步做的事。
@MainActor protocol NotificationActions {
    /// 22:00 通知上的「☾ 收摊 · 打日结单」（后台执行，不开 UI）。`dayKey` = 那条通知所属的日历日（F1-3）：
    /// 过了 0 点才按 = 收昨天那一摊，算补收（`isLate` 由 E1 按日历判）。已经收过就什么都不做。
    /// 由总控注入 `DayCloseEngine.close(dayKey:context:)`。
    func closeDay(dayKey: String, context: ModelContext) throws
}

/// 还没接上的那一类写入。UI 拿到它就说一句「这件事掌柜还没接上」（`KeeperCopy.unwired`）。
struct KeeperUnwiredError: Error, Equatable {
    let action: String
}

/// 默认实现：全部抛「未接线」。
struct UnwiredKeeperActions: KeeperActions {
    nonisolated init() {}

    func setPower(_ amount: Double, context: ModelContext) throws -> ChangeRecord {
        throw KeeperUnwiredError(action: "setPower")
    }
    func removePower(context: ModelContext) throws -> ChangeRecord {
        throw KeeperUnwiredError(action: "removePower")
    }
    func setLimit(shop: String, amount: Double?, context: ModelContext) throws -> ChangeRecord {
        throw KeeperUnwiredError(action: "setLimit")
    }
    func postDueBill(name: String, amount: Double, context: ModelContext) throws -> ChangeRecord {
        throw KeeperUnwiredError(action: "postDueBill")
    }
    /// 读的那一件不算「未接线」：直接查 Award 表（`sourceID` 是这张、没撤销的——小票身上只有 stamp / noteStamp）。
    func activeAwardIDs(for receiptID: UUID, context: ModelContext) -> [UUID] {
        KeeperFacts.activeAwardIDs(onReceipt: receiptID, context: context)
    }
}

/// 默认实现：抛「未接线」。
struct UnwiredNotificationActions: NotificationActions {
    nonisolated init() {}

    func closeDay(dayKey: String, context: ModelContext) throws {
        throw KeeperUnwiredError(action: "closeDay")
    }
}
