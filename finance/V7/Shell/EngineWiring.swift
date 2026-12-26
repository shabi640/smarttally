//
//  EngineWiring.swift
//  finance · v7 导航壳（P1-N；简报 N-shell「补充（E7 回报）」）
//
//  掌柜和通知要**同步**写别的引擎的表，但引擎之间⛔ 不互相 import —— E7 留了两只可注入的协议（`KeeperActions` /
//  `NotificationActions`，见 `finance/V7/Keeper/KeeperActions.swift`），真实现由壳（组合根）在这里接到 E1 / E2 / E3 的引擎上，
//  `RootComposition.wire` 启动时注入。听写也在这里对上壳的 `KeeperDictating`。
//

import Foundation
import SwiftData

/// 壳这边找不到掌柜说的那样东西（店名 / 账单名对不上库里任何一行）。
struct ShellWiringError: Error, Equatable {
    let what: String
}

/// 掌柜的同步写入 → 各引擎（回执由引擎自己记：actor = keeper）。
struct ShellKeeperActions: KeeperActions {

    /// 判「到日子了」用的此刻（单测钉死；生产 = `StreetClock.now()`）。
    var now: @MainActor () -> Date = { StreetClock.now() }

    /// 设本月电力（主币种）→ PowerEngine.set(by: "keeper")。
    func setPower(_ amount: Double, context: ModelContext) throws -> ChangeRecord {
        try PowerEngine.set(amount: amount, by: PowerPlan.setByKeeper, context: context)
    }

    /// 不要电力了 → PowerEngine.remove(by: "keeper")。
    func removePower(context: ModelContext) throws -> ChangeRecord {
        try PowerEngine.remove(by: PowerPlan.setByKeeper, context: context)
    }

    /// 按店额度：`shop` 是店的规范名（掌柜给的）→ ShopNaming.resolve 找到那一行 → ShopsEngine.setLimit。
    func setLimit(shop: String, amount: Double?, context: ModelContext) throws -> ChangeRecord {
        guard let row = ShopNaming.resolve(shop, context: context) else { throw ShellWiringError(what: "shop \(shop)") }
        return try ShopsEngine.setLimit(row, amount: amount, actor: .keeper, context: context)
    }

    /// 「电费 68」= 50 屏「打这张」：`name` 是模板的商户名。**只在今天到日子的「先问我」纸条里找**（`BillsEngine.dueNotes`）。
    /// fix10（规格 §10 第 5 条）：原来找不到再去**全部**账单里按名字找（停掉的、还没到日子的都算）然后直接打 ——
    /// 新的调用方（工具）拿一个名字调它，「电费 68」在电费没到期时会提前打一张、把排期往后推一期。现在找不到就抛、一行不写。
    func postDueBill(name: String, amount: Double, context: ModelContext) throws -> ChangeRecord {
        let key = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let at = now()
        let due = BillsEngine.dueNotes(context: context, now: at).map(\.bill)
        guard let bill = due.first(where: { $0.merchant.lowercased() == key }) else {
            throw ShellWiringError(what: "due bill \(name)")
        }
        return try BillsEngine.post(bill, amount: amount, context: context, actor: .keeper, now: at)
    }

    /// 删小票之前取它身上还算数的章（只读）→ StampEngine。
    func activeAwardIDs(for receiptID: UUID, context: ModelContext) -> [UUID] {
        StampEngine.activeAwardIDs(sourceID: receiptID, context: context)
    }
}

/// 22:00 通知上的「☾ 收摊」→ 收那条通知所属的日历日（过了 0 点才按 = 补收，E1 按日历判 `isLate`）；已经收过就什么都不做。
struct ShellNotificationActions: NotificationActions {
    func closeDay(dayKey: String, context: ModelContext) throws {
        guard DayCloseEngine.canClose(dayKey: dayKey, context: context) else { return }
        try DayCloseEngine.close(dayKey: dayKey, context: context)
    }
}

/// E7 的听写正好是壳要的形状（transcript / isListening / start / stop）。
extension SpeechDictation: KeeperDictating {}
