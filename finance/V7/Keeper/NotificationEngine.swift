//
//  NotificationEngine.swift
//  finance · v7 通知（P1-E7，契约 §5.7；用户决策 18：22:00 两个钮用 UNNotificationAction，没有通知内容扩展）
//
//  三种本地通知：
//  ① **22:00 收摊**（71 屏）：标题「该收摊了 · 今天 4 张 · £81.50」，正文「打一张日结单，整条街亮，+1 封。没花钱也收摊，
//     封一样多。」；两个钮：「一会儿」/「☾ 收摊 · 打日结单」（后台执行，不开 UI）；点通知本体 → `paylog://street`（晚上的街区）。
//     · 当天收过摊不发（UI-SPEC §3.17）；`StreetSettings.closeReminderOn == false` → 全部取消。
//     · ⚠️ 与简报的偏差：**不用 repeats 的每日触发**，而是往后排 7 天、一天一条（`UNCalendarNotificationTrigger`，带年月日的 22:00）。
//       理由：repeats 的日历触发跳不过某一天 —— 当天收过摊它照样响，违反「当天收过不发」。今天那条带今天的数，每次
//       `receiptWritten` / `receiptPatched` / `receiptDeleted` / `dayClosed` 后重排；以后几天的那几条不带数（「该收摊了」+ 同一句正文），
//       哪天打开过 App 就换成带数的。7 天里一次都没打开 App，第 8 天起不再提醒（补的决定；打开一次就续上）。
//  ② **保修**（67 / 68）：`WarrantyItem.remindAt` 那天早上 9 点一条（「到期前一个月提一句」开关 = remindAt 有没有值）；
//     时刻照 1.0 `WarrantyReminders` / `RecurringReminders.reminderTime` 的 09:00 口径、标识前缀同用 `warranty-`。
//  ③ **先问我账单到日子**（49）：开着的「先问我」账单到期那天早上 9 点一条；关掉 = 把那条账单改成自动 / 停掉。
//  ④ **订阅快到日子**（109，第三轮 S1）：首月免费结束前 3 天 / 优惠价回到原价前 3 天的上午 10 点一条，只这一次；
//     两个钮「管理订阅」/「知道了」。在 `NotificationEngine+Subscription.swift`。
//  · ⛔ 这里不主动要权限（1.0 那条「角落功能不弹权限」的碑）：`requestAuthorization()` 留给 55 屏 / 设置里打开 22:00 开关那一下调。
//  · 收摊这一下要同步写 DayCloseEngine（E1）：走可注入的 `NotificationActions.closeDay(dayKey:)`（默认「未接线」），
//    ⛔ 不 import 它；收的是**那条通知所属的日历日**（F1-3：过了 0 点才按 = 收昨天那一摊，算补收）。
//

import Foundation
import SwiftData
import UserNotifications
import UIKit

enum NotificationEngine {

    static let closeCategory = "paylog.close"
    static let actionLater = "later"
    static let actionClose = "closeDay"

    /// 三家通知的标识前缀（每家只清自己的）。
    static let closePrefix = "paylog.close."
    static let billPrefix = "paylog.bill."
    static let warrantyPrefix = WarrantyReminders.notificationPrefix

    /// 22:00 往后排几天（含今天）。
    static let horizonDays = 7
    static let closeHour = 22

    /// 点通知本体去哪（契约 §3 的深链表）。
    static let streetURL = URL(string: "paylog://street")!

    /// 总控注入 `DayCloseEngine.close(dayKey:)`（收那条通知所属的那一天）。
    @MainActor static var actions: NotificationActions = UnwiredNotificationActions()
    /// 壳注入 `AppRouter.open(url:)`；没注入就交给系统 `UIApplication.open`（落到 App 自己的 onOpenURL）。
    @MainActor static var deepLinkHandler: (@MainActor (URL) -> Void)?

    // MARK: - 类别与权限

    /// 注册 22:00 那条的两个钮（App 启动时调一次；`NotificationDelegate.install()` 会调）。
    static func registerCategories() {
        UNUserNotificationCenter.current().setNotificationCategories([closeCategoryDefinition(), subscriptionCategoryDefinition()])
    }

    static func closeCategoryDefinition(lang: String = AppLanguage.current) -> UNNotificationCategory {
        let later = UNNotificationAction(identifier: actionLater, title: L("一会儿", "Later", lang), options: [])
        let close = UNNotificationAction(identifier: actionClose,
                                         title: L("☾ 收摊 · 打日结单", "☾ Close up · print day close", lang),
                                         options: [])
        return UNNotificationCategory(identifier: closeCategory, actions: [later, close],
                                      intentIdentifiers: [], options: [])
    }

    /// 要通知权限（55 屏 / 设置里打开「22:00 收摊提醒」那一下调；⛔ 别在启动时调）。
    static func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    // MARK: - 22:00 的文案（纯函数）

    /// 「该收摊了 · 今天 4 张 · £81.50」/ "Time to close up · 4 receipts today · £81.50"（71 屏 + 词典）。
    static func closeTitle(count: Int, total: String, lang: String = AppLanguage.current) -> String {
        if lang.hasPrefix("zh") { return "该收摊了 · 今天 \(count) 张 · \(total)" }
        return "Time to close up · \(count == 1 ? "1 receipt" : "\(count) receipts") today · \(total)"
    }

    /// 不知道当天数的那几天（以后几天预排的）只说「该收摊了」。
    static func genericCloseTitle(lang: String = AppLanguage.current) -> String {
        L("该收摊了", "Time to close up", lang)
    }

    static func closeBody(lang: String = AppLanguage.current) -> String {
        L("打一张日结单，整条街亮，+1 封。没花钱也收摊，封一样多。",
          "Print a day close, the whole street lights up, +1 seal. Even on a no-spend day, same seal.", lang)
    }

    // MARK: - 22:00 排哪几条（纯函数，单测钉这一层）

    struct CloseRequest: Equatable {
        let identifier: String
        let dayKey: String
        let fireDate: Date
        let title: String
        let body: String
    }

    /// 从今天起往后 `horizon` 天，每天 22:00 一条：今天那条带今天的数（收过摊 / 已过 22:00 就不排）；以后几天不带数。
    /// `reminderOn == false` → 一条都不排。
    static func planClose(now: Date, todayCount: Int, todayTotal: String, closedToday: Bool, reminderOn: Bool,
                          lang: String = AppLanguage.current, horizon: Int = horizonDays) -> [CloseRequest] {
        guard reminderOn else { return [] }
        let cal = StreetClock.calendar
        let today = cal.startOfDay(for: now)
        var out: [CloseRequest] = []
        for offset in 0..<max(0, horizon) {
            guard let day = cal.date(byAdding: .day, value: offset, to: today),
                  let fire = cal.date(bySettingHour: closeHour, minute: 0, second: 0, of: day) else { continue }
            if offset == 0 && (closedToday || fire <= now) { continue }
            let key = StreetClock.dayKey(day)
            let title = offset == 0 ? closeTitle(count: todayCount, total: todayTotal, lang: lang) : genericCloseTitle(lang: lang)
            out.append(CloseRequest(identifier: closePrefix + key, dayKey: key, fireDate: fire, title: title, body: closeBody(lang: lang)))
        }
        return out
    }

    /// 今天那条的金额串：主币种的街（`£81.50`）；今天还记过别的币种就接在后面（`£81.50 · ¥1,180`，⛔ 不相加）。
    static func todayTotalText(context: ModelContext, now: Date, home: String) -> (count: Int, text: String) {
        let start = StreetClock.startOfDay(now)
        let end = StreetClock.calendar.date(byAdding: .day, value: 1, to: start) ?? now
        let rows = KeeperFacts.shopReceipts(from: start, to: end, context: context)
        var codes = [home.uppercased()]
        for code in rows.map({ $0.currencyCode.uppercased() }) where !codes.contains(code) { codes.append(code) }
        let parts = codes.compactMap { code -> String? in
            let these = rows.filter { $0.currencyCode.uppercased() == code }
            guard code == home.uppercased() || !these.isEmpty else { return nil }
            return KeeperMoney.exact(KeeperFacts.sum(these, currency: code), code)
        }
        return (rows.count, parts.joined(separator: " · "))
    }

    // MARK: - 排 / 撤

    /// 重排 22:00 那几条（开关关着 = 全撤）。读库在调用线程上做（主线程的 mainContext），往通知中心加是异步的。
    static func schedule22(context: ModelContext) {
        let now = StreetClock.now()
        let home = StreetSettings.homeCurrency
        let today = todayTotalText(context: context, now: now, home: home)
        let closed = KeeperFacts.isClosed(dayKey: StreetClock.dayKey(now), context: context)
        let plan = planClose(now: now, todayCount: today.count, todayTotal: today.text, closedToday: closed,
                             reminderOn: StreetSettings.closeReminderOn)
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { pending in
            let stale = pending.map(\.identifier).filter { $0.hasPrefix(closePrefix) }
            center.removePendingNotificationRequests(withIdentifiers: stale)
            for item in plan {
                let content = UNMutableNotificationContent()
                content.title = item.title
                content.body = item.body
                content.categoryIdentifier = closeCategory
                content.threadIdentifier = closeCategory
                content.sound = .default
                content.userInfo = ["dayKey": item.dayKey, "url": streetURL.absoluteString]
                let comps = StreetClock.calendar.dateComponents([.year, .month, .day, .hour, .minute], from: item.fireDate)
                let request = UNNotificationRequest(identifier: item.identifier, content: content,
                                                    trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false))
                center.add(request)
            }
        }
    }

    /// 保修：一件东西一条（到期前一个月那天 09:00）。过保收起 / 没开提醒 / 时刻已过 ⇒ 撤掉那一条。
    static func scheduleWarranty(_ item: WarrantyItem, lang: String = AppLanguage.current) {
        let center = UNUserNotificationCenter.current()
        let id = warrantyPrefix + item.id.uuidString
        center.removePendingNotificationRequests(withIdentifiers: [id])
        guard let request = warrantyRequest(item, now: StreetClock.now(), lang: lang) else { return }
        center.add(request)
    }

    /// 保修那一条长什么样（纯函数）：nil = 不该排。
    static func warrantyRequest(_ item: WarrantyItem, now: Date, lang: String = AppLanguage.current) -> UNNotificationRequest? {
        guard item.archivedAt == nil, let remindAt = item.remindAt, item.until > now else { return nil }
        let fire = RecurringReminders.reminderTime(on: remindAt, calendar: StreetClock.calendar)
        guard fire > now else { return nil }
        let days = max(0, StreetClock.calendar.dateComponents([.day], from: StreetClock.startOfDay(fire),
                                                              to: StreetClock.startOfDay(item.until)).day ?? 0)
        let content = UNMutableNotificationContent()
        content.title = L("\(item.name) · 还有 \(days) 天过保", "\(item.name) · \(days) days of warranty left", lang)
        content.body = L("保到 \(KeeperCopy.fullDate(item.until, lang)) · 保修柜里能看", "Covered until \(KeeperCopy.fullDate(item.until, lang)) · see Warranties", lang)
        content.threadIdentifier = WarrantyReminders.threadIdentifier
        content.interruptionLevel = .passive
        content.userInfo = ["url": streetURL.absoluteString]
        let comps = StreetClock.calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
        return UNNotificationRequest(identifier: warrantyPrefix + item.id.uuidString, content: content,
                                     trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false))
    }

    /// 全部保修重排（维护任务 / 改了保修柜之后调）。
    static func scheduleWarranties(context: ModelContext) {
        let items = (try? context.fetch(FetchDescriptor<WarrantyItem>())) ?? []
        let now = StreetClock.now()
        let lang = AppLanguage.current
        let requests = items.compactMap { warrantyRequest($0, now: now, lang: lang) }
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { pending in
            center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix(warrantyPrefix) })
            for r in requests { center.add(r) }
        }
    }

    /// 「先问我」账单到日子那天 09:00 一条（49 屏的纸条同一句）。
    static func scheduleDueBills(context: ModelContext) {
        let templates = (try? context.fetch(FetchDescriptor<RecurringTemplate>())) ?? []
        let now = StreetClock.now()
        let lang = AppLanguage.current
        let requests = templates.compactMap { dueBillRequest($0, now: now, lang: lang) }
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { pending in
            center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix(billPrefix) })
            for r in requests { center.add(r) }
        }
    }

    /// 一条「先问我」账单的通知（纯函数）：nil = 不该排（自动的 / 停掉的 / 进账 / 时刻已过）。
    static func dueBillRequest(_ t: RecurringTemplate, now: Date, lang: String = AppLanguage.current) -> UNNotificationRequest? {
        guard t.isActive, t.askFirst, t.entryKind == nil else { return nil }
        let fire = RecurringReminders.reminderTime(on: t.nextDueDate, calendar: StreetClock.calendar)
        guard fire > now else { return nil }
        let name = [t.merchant, t.note].compactMap { $0 }.joined(separator: " · ")
        let last = KeeperMoney.exact(t.amount, t.currency)
        let say = t.note ?? t.merchant
        let content = UNMutableNotificationContent()
        content.title = L("\(name) · 到日子了", "\(name) · due today", lang)
        content.body = L("上回 \(last)，这回多少？说一句「\(say) \(KeeperMoney.plain(t.amount))」也行；没有就跳过。",
                         "Last time \(last). How much this time? Just saying \"\(say) \(KeeperMoney.plain(t.amount))\" works too; nothing this month? Skip it.", lang)
        content.threadIdentifier = "paylog.bill"
        content.userInfo = ["url": streetURL.absoluteString]
        let comps = StreetClock.calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
        return UNNotificationRequest(identifier: billPrefix + t.id.uuidString, content: content,
                                     trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false))
    }

    // MARK: - 点了通知

    /// 22:00 那条通知属于哪一天：标识 `paylog.close.2026-11-24` 里的日子（排的时候写进去的）；标识不认得就用送达那一刻的日历日。
    static func closeDayKey(identifier: String, deliveredAt: Date) -> String {
        if identifier.hasPrefix(closePrefix) {
            let key = String(identifier.dropFirst(closePrefix.count))
            if StreetClock.date(fromDayKey: key) != nil { return key }
        }
        return StreetClock.dayKey(deliveredAt)
    }

    /// 用户点了通知 / 通知上的钮。`closeDay` → 收那条通知所属的日历日（不开 UI）；点通知本体 → 街区；「一会儿」→ 什么都不做（补的决定：不再追一条）。
    @MainActor
    @discardableResult
    static func handle(response: UNNotificationResponse, context: ModelContext) async -> URL? {
        switch response.actionIdentifier {
        case actionClose:
            let note = response.notification
            try? actions.closeDay(dayKey: closeDayKey(identifier: note.request.identifier, deliveredAt: note.date),
                                  context: context)
            schedule22(context: context)
            return nil
        case actionManageSubscription:
            // 109「管理订阅」→ 设置 › 订阅（稿图 §3.13；`RootComposition.wire` 接的 `SubscriptionNav.openFromNotification`）。
            // 没接线（单测、没有路由的入口）时落到账本设置（订阅是第一行）。
            if let openSubscription { openSubscription() } else if let deepLinkHandler { deepLinkHandler(settingsURL) } else {
                await UIApplication.shared.open(settingsURL)
            }
            return settingsURL
        case UNNotificationDefaultActionIdentifier:
            let raw = response.notification.request.content.userInfo["url"] as? String
            let url = raw.flatMap(URL.init(string:)) ?? streetURL
            if let deepLinkHandler { deepLinkHandler(url) } else { await UIApplication.shared.open(url) }
            return url
        default:
            return nil
        }
    }

    // MARK: - 事件

    /// 记一张 / 改一张 / 删一张 / 收摊 / 反收摊 / 改了开关 ⇒ 重排今天那条（壳启动时调一次 install）。
    /// 去抖 0.3 秒再重排：删小票的事件是**删之前**发的（写入姿势），当场算会算进那张还没删掉的。
    /// 重复调只登记一次，`StreetEvents.reset()` 之后能再装（键与 `EngineRegistry` 外层不同名，见 `StampEngine.install`）。
    static func install() {
        StreetEvents.installOnce("NotificationEngine.on") {
            StreetEvents.on { event, context in
                switch event {
                case .receiptWritten, .receiptPatched, .receiptDeleted, .dayClosed, .dayReopened:
                    NotificationEngine.scheduleSoon(context: context)
                case .settingsChanged(let key) where key == StreetSettings.Key.closeReminderOn || key == "closeReminderOn":
                    NotificationEngine.scheduleSoon(context: context)
                default:
                    break
                }
            }
        }
    }

    @MainActor private static var pendingReschedule: Task<Void, Never>?

    @MainActor
    static func scheduleSoon(context: ModelContext) {
        pendingReschedule?.cancel()
        pendingReschedule = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            schedule22(context: context)
        }
    }
}
