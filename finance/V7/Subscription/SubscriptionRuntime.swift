//
//  SubscriptionRuntime.swift
//  finance · v7 第三轮 · 订阅（单元 S1）· 快照变了之后跟着做的那几件事
//
//  `RootComposition.wire` 调一次 `SubscriptionRuntime.wire(context:)`：
//  · 快照（或「把月费记进订阅铺」的开关）每变一次：重排快到日子的那条通知（`NotificationEngine.scheduleSubscriptionReminder`）、
//    把固定账单里那一条对齐、把新出现的真扣款打成小票、把苹果退了的那几笔撤掉（`SubscriptionLedger.sync`，S4 起含 F9-59 / F9-60）；
//  · 固定账单一变（`StreetEvents.billsChanged`）：再对一遍 —— 用户删了 / 停了那一条 = 关月费开关（F9-60），当场跟上；
//  · App 回前台：再取一遍（续订、退款、在别处取消，苹果那边的状态可能已经变了）。
//  ⚠️ **只在生产的实现下做**。装的是假实现（夹具 `-v7Fixture mockup`、单测宿主、`-v7Sub <档名>`）时这三件事都不做：
//  不然假的「订阅中」会往账本里塞一条固定账单、往模拟器上排真的通知 —— 旧屏会变、别的套件会受牵连（COMMON-R3 第 7 条）。
//  要在夹具 / 单测里看这两件事，直接调 `SubscriptionLedger.sync(...)` / `NotificationEngine.subscriptionReminderRequest(...)`。
//
//  「掌柜因为订阅停了要当场停」不在这里：会话编排自己听（`KeeperConversation.listenForSubscriptionChanges`）。
//

import Foundation
import Observation
import SwiftData
import UIKit

@MainActor
enum SubscriptionRuntime {

    private static var wired = false
    /// 写账本用的那一个上下文（`wire` 给的主上下文）。
    private static var context: ModelContext?

    static func wire(context: ModelContext, center: SubscriptionCenter? = nil) {
        guard !wired else { return }
        wired = true
        self.context = context
        let center = center ?? .shared
        NotificationCenter.default.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in
                guard center.scripted == nil else { return }
                await center.service.refresh()
            }
        }
        // RULINGS F9-60（S4）：用户在固定账单里把「Smart Tally 月付」删了 / 停了 = 关掉月费开关 —— 固定账单一变就对一遍，
        // 不等下一次快照变化或回前台（不然设置 › 订阅里那个开关要过一阵才跟上）。挪到下一拍办：这一路自己改账单时也会发这个事件，别在它里面重入。
        StreetEvents.on { event, _ in
            guard case .billsChanged = event else { return }
            Task { @MainActor in
                if let context = Self.context { apply(center, context: context) }
            }
        }
        observe(center)
        apply(center, context: context)
    }

    private static func observe(_ center: SubscriptionCenter) {
        withObservationTracking {
            _ = center.snapshot
            _ = center.prefs.ledgerFeeOn
        } onChange: {
            Task { @MainActor in
                if let context { apply(center, context: context) }
                observe(center)
            }
        }
    }

    /// 照现在的快照做一遍（幂等）。还没取过一遍（`catalog == .pending`）时不动：启动那一下的「没订过」只是还没问到苹果。
    static func apply(_ center: SubscriptionCenter, context: ModelContext) {
        guard center.scripted == nil else { return }
        let snapshot = center.snapshot
        guard snapshot.catalog != .pending else { return }
        NotificationEngine.scheduleSubscriptionReminder(snapshot)
        guard !SharedModelContainer.shared.isDegraded else { return }
        SubscriptionLedger.sync(snapshot: snapshot, prefs: center.prefs, context: context)
    }

    /// 「删掉全部数据」时调：订阅这一块记在本机的东西全部回到初值（月费开关回到默认开、叉掉过的到期纸条忘掉、月费记账的记号清掉）。
    /// ⛔ 不碰订阅本身：订阅在苹果那边，删数据不影响它。
    static func resetLocalState(center: SubscriptionCenter? = nil, ledger: SubscriptionLedgerState = .shared) {
        (center ?? .shared).prefs.reset()
        ledger.reset()
    }
}
