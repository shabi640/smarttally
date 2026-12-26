//
//  StreetWidgetSnapshotWriter.swift
//  finance · v7 小组件快照（P1-E7，契约 §5.7）
//
//  从模型算出 `StreetWidgetSnapshot`（Award / DayClose / Transaction / PowerPlan / TransactionCategory / RecurringTemplate /
//  VaultGoal —— 走 `KeeperFacts`，⛔ 不 import 别的引擎），写到 App Group 的 `street-widget.json`，然后
//  `WidgetCenter.shared.reloadAllTimelines()`。
//  `install()`：监听全部事件，去抖 1 秒再重写（连着记三张只写一次）；读库在主线程（mainContext），编码 + 写文件 + 刷新放后台。
//

import Foundation
import SwiftData
import WidgetKit

enum StreetWidgetSnapshotWriter {

    /// 去抖时长（简报：1 秒）。
    static let debounce: TimeInterval = 1

    /// 算一份快照（纯读库，不写文件）。单测直接调它。
    static func snapshot(context: ModelContext, now: Date = StreetClock.now(),
                         lang: String = AppLanguage.current,
                         home: String = StreetSettings.homeCurrency,
                         billingDay: Int = StreetSettings.billingDay) -> StreetWidgetSnapshot {
        let code = home.uppercased()
        let cal = StreetClock.calendar
        let period = KeeperFacts.period(containing: now, billingDay: billingDay)

        // 今天（金额 / 张数 / 章 / 「收摊了没」都按日历日，F1：一天 0:00–24:00）
        let today = KeeperFacts.today(currency: code, now: now, context: context)
        let weekday = ["SUN", "MON", "TUE", "WED", "THU", "FRI", "SAT"][max(0, cal.component(.weekday, from: now) - 1)]
        let c = cal.dateComponents([.month, .day], from: now)
        let todayPart = StreetWidgetSnapshot.Today(total: today.total, count: today.count, stamps: today.stamps,
                                                   closed: today.closed, currency: code,
                                                   dayLabel: String(format: "%02d.%02d %@", c.month ?? 0, c.day ?? 0, weekday),
                                                   dayIndex: period.dayIndex, dayKey: today.dayKey)

        // 本月
        let month = KeeperFacts.month(currency: code, now: now, context: context)
        let monthPart = StreetWidgetSnapshot.Month(total: month.total, deltaVsLast: month.deltaVsLastSamePeriod,
                                                   currency: code, billingDay: billingDay)

        // 电力
        let power = KeeperFacts.power(now: now, context: context, currency: code).map {
            StreetWidgetSnapshot.Power(left: $0.left, of: $0.amount, daysLeft: $0.daysLeft, perDay: $0.perDayLeft,
                                       segmentsOn: $0.segmentsOn, state: $0.state.rawValue)
        }

        // 店：街上的顺序；本期到现在的合计 / 次数；今天来过的亮、本期没来过的虚线。
        let periodRows = KeeperFacts.shopReceipts(from: period.start, to: min(period.end, KeeperFacts.endOfToday(now)),
                                                  currency: code, context: context)
        let todayStart = cal.startOfDay(for: now)
        let fixed = KeeperFacts.fixedShopNames(context: context)
        let allShops = KeeperFacts.openShops(context: context).map { shop -> StreetWidgetSnapshot.ShopMini in
            let rows = periodRows.filter { $0.category == shop.name }
            let total = KeeperFacts.sum(rows, currency: code)
            return StreetWidgetSnapshot.ShopMini(
                id: KeeperFacts.shopID(for: shop), name: shop.name,
                nameZh: ShopNaming.displayName(shop, lang: "zh-Hans"), nameEn: ShopNaming.displayName(shop, lang: "en"),
                iconName: shop.iconName, monthTotal: total, visits: KeeperFacts.visits(rows),
                lit: rows.contains { $0.date >= todayStart && $0.amount > 0 }, dim: rows.isEmpty,
                left: shop.monthlyLimit.map { $0 - total }, isFixed: fixed.contains(shop.name))
        }
        let frequent = allShops.enumerated()
            .sorted { $0.element.visits != $1.element.visits ? $0.element.visits > $1.element.visits : $0.offset < $1.offset }
            .prefix(2).map(\.element)

        // 今天最近的三张（按时间先后）。
        let todayRows = KeeperFacts.shopReceipts(from: todayStart, to: cal.date(byAdding: .day, value: 1, to: todayStart) ?? now,
                                                 currency: code, context: context)
        let receipts = todayRows.sorted { $0.date < $1.date }.suffix(3).map { tx in
            StreetWidgetSnapshot.ReceiptMini(id: tx.id, time: tx.date, merchant: tx.merchant, shop: tx.category,
                                             shopZh: ShopNaming.displayName(canonical: tx.category, lang: "zh-Hans"),
                                             shopEn: ShopNaming.displayName(canonical: tx.category, lang: "en"),
                                             note: tx.note, amount: tx.amount, currency: tx.currencyCode)
        }

        // 钱庄
        let bank = KeeperFacts.bank(currency: code, now: now, context: context)
        let bankPart = StreetWidgetSnapshot.Bank(income: bank.income, incomeSources: bank.incomeSources, owed: bank.owedToMe,
                                                 iouCount: bank.iouCount, owedCount: bank.owedCount, iOwe: bank.iOwe, vault: bank.vault,
                                                 goalName: bank.topGoal?.name, goalHave: bank.topGoal?.have,
                                                 goalTarget: bank.topGoal?.target, nextPayday: bank.nextPayday, currency: code)

        return StreetWidgetSnapshot(version: StreetWidgetSnapshot.currentVersion, today: todayPart, month: monthPart,
                                    power: power, shops: Array(allShops.prefix(7)), shopCount: allShops.count,
                                    receipts: Array(receipts), bank: bankPart, frequentShops: Array(frequent),
                                    totalStamps: KeeperFacts.totalStamps(context: context),
                                    isCloseTime: cal.component(.hour, from: now) >= NotificationEngine.closeHour,
                                    lang: lang.hasPrefix("zh") ? "zh-Hans" : "en", generatedAt: now)
    }

    /// 算一份、写文件、叫小组件刷新。`url` 给测试用（默认 App Group 那个文件）。
    /// 返回后台写文件那一步的句柄（单测等它写完用；调用方不关心可以丢掉）。
    /// 降级（账本库没打开、退成了空的内存库）时什么都不算、不写文件、不刷新时间线，返回 nil ——
    /// 否则空账会被当真数刷成「£0」盖掉小组件上上一次的真快照。
    @MainActor
    @discardableResult
    static func write(context: ModelContext, to url: URL? = nil) -> Task<Void, Never>? {
        guard !LedgerStoreHealth.isDegraded else { return nil }
        let snap = snapshot(context: context)
        guard let target = url ?? StreetWidgetSnapshot.defaultURL() else { return nil }
        return Task.detached(priority: .utility) {
            try? snap.write(to: target)
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    // MARK: - 去抖

    @MainActor private static var pending: Task<Void, Never>?

    /// 任何事件 ⇒ 1 秒后重写一次（这一秒里又来事件就重新计时）。壳启动时调一次；重复调只登记一次，
    /// `StreetEvents.reset()` 之后能再装（键与 `EngineRegistry` 外层不同名，见 `StampEngine.install`）。
    static func install() {
        StreetEvents.installOnce("StreetWidgetSnapshotWriter.on") {
            StreetEvents.on { _, context in
                StreetWidgetSnapshotWriter.schedule(context: context)
            }
        }
    }

    @MainActor
    static func schedule(context: ModelContext) {
        pending?.cancel()
        pending = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(debounce * 1_000_000_000))
            guard !Task.isCancelled else { return }
            write(context: context)
        }
    }
}
