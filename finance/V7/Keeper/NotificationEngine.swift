//
//  NotificationEngine.swift
//  finance · v7 通知（P1-E7，契约 §5.7；用户决策 18：22:00 两个钮用 UNNotificationAction，没有通知内容扩展）
//
//  三种本地通知：
//  ① **22:00 收摊**（71 屏）：标题「该收摊了 · 今天 4 张 · £81.50」，正文「打一张日结单，整条街亮，+1 封。没花钱也收摊。」；
//     两个钮：「一会儿」（后台、什么都不做）/「☾ 收摊 · 打日结单」（`.foreground`：打开 App，锁着屏系统先要解锁；
//     App 起来、启动那一趟跑完之后收那条通知那一天、摆出那一天的日结单，同小组件的「收摊」钮）；点通知本体 → `paylog://street`（晚上的街区）。
//     · 当天收过摊不发（UI-SPEC §3.17）；`StreetSettings.closeReminderOn == false` → 全部取消。
//     · ⚠️ 与简报的偏差：**不用 repeats 的每日触发**，而是往后排 7 天、一天一条（`UNCalendarNotificationTrigger`，带年月日的 22:00）。
//       理由：repeats 的日历触发跳不过某一天 —— 当天收过摊它照样响，违反「当天收过不发」。今天那条带今天的数，每次
//       `receiptWritten` / `receiptPatched` / `receiptDeleted` / `dayClosed` 后重排（换主币种、改提醒开关也重排：`reschedulesClose`）；以后几天的那几条不带数（「该收摊了」+ 同一句正文），
//       哪天打开过 App 就换成带数的。7 天里一次都没打开 App，第 8 天起不再提醒（补的决定；打开一次就续上）。
//  ② **保修**（67 / 68）：`WarrantyItem.remindAt` 那天早上 9 点一条（「到期前一个月提一句」开关 = remindAt 有没有值）；
//     时刻照 1.0 `WarrantyReminders` / `RecurringReminders.reminderTime` 的 09:00 口径、标识前缀同用 `warranty-`。
//  ③ **先问我账单到日子**（49）：开着的「先问我」账单到期那天早上 9 点一条；关掉 = 把那条账单改成自动 / 停掉。
//  ④ **订阅快到日子**（109，第三轮 S1）：首月免费结束前 3 天 / 优惠价回到原价前 3 天的上午 10 点一条，只这一次；
//     两个钮「管理订阅」/「知道了」。在 `NotificationEngine+Subscription.swift`。
//  · ⛔ 这里不主动要权限（1.0 那条「角落功能不弹权限」的碑）：`requestAuthorization()` 留给 55 屏 / 设置里打开 22:00 开关那一下调。
//  · 收摊这一下**不在通知回调里当场收**（冷启动时发章的处理器可能还没装上）：只把「要收哪一天」交给壳记下 ——
//    走可注入的 `NotificationActions.requestClose(dayKey:)`（默认「未接线」），⛔ 不 import DayCloseEngine / 路由；
//    壳（`ShellNotificationActions` → `NotificationCloseSignal`）等启动那一趟跑完再收、摆日结单（`AppRouter.closeDayFromNotification`）。
//    收的是**那条通知所属的日历日**（F1-3：过了 0 点才按 = 收昨天那一摊，算补收；那天已经收过 = 不再收、只再摆一次那张日结单）。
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

    /// 壳注入：把「要收哪一天」交给壳记下（`ShellNotificationActions`，由壳在 App 起来之后收那条通知所属的那一天）。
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
        // 收摊钮要打开 App 摆日结单：`.foreground`（锁着屏系统自己先要解锁，取消解锁 = 什么都不发生）。「一会儿」仍是后台、什么都不做。
        let close = UNNotificationAction(identifier: actionClose,
                                         title: L("☾ 收摊 · 打日结单", "☾ Close up · print day close", lang),
                                         options: [.foreground])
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
        L("打一张日结单，整条街亮，+1 封。没花钱也收摊。",
          "Print a day close, the whole street lights up, +1 seal. Close up even if you spent nothing.", lang)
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

    /// 一条 22:00 收摊通知的内容（标题 / 正文 / 类别 / 分组 / 声音 / userInfo）。`schedule22` 和 DEBUG 调试口子 `scheduleDebugCloseNotice` 共用这一处，
    /// 两边排出来的通知内容一模一样（原来这几行就写在 `schedule22` 的循环里，原样搬出来）。
    static func closeContent(for item: CloseRequest) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = item.title
        content.body = item.body
        content.categoryIdentifier = closeCategory
        content.threadIdentifier = closeCategory
        content.sound = .default
        content.userInfo = ["dayKey": item.dayKey, "url": streetURL.absoluteString]
        return content
    }

    /// 今晚起往后那几条 22:00 通知该排成什么样：读库（今天几张、金额、收过摊没有）+ 读设置（主币种、提醒开关），不碰通知中心。
    /// `schedule22` 排的就是它；单测直接调它（今晚那条标题里的金额按**现在**的主币种算）。开关关着 = 空。
    static func currentClosePlan(context: ModelContext, now: Date = StreetClock.now(),
                                 lang: String = AppLanguage.current) -> [CloseRequest] {
        let home = StreetSettings.homeCurrency
        let today = todayTotalText(context: context, now: now, home: home)
        let closed = KeeperFacts.isClosed(dayKey: StreetClock.dayKey(now), context: context)
        return planClose(now: now, todayCount: today.count, todayTotal: today.text, closedToday: closed,
                         reminderOn: StreetSettings.closeReminderOn, lang: lang)
    }

    /// 重排 22:00 那几条（开关关着 = 全撤）。读库在调用线程上做（主线程的 mainContext），往通知中心加是异步的。
    static func schedule22(context: ModelContext) {
        let plan = currentClosePlan(context: context)
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { pending in
            let stale = pending.map(\.identifier).filter { $0.hasPrefix(closePrefix) }
            center.removePendingNotificationRequests(withIdentifiers: stale)
            for item in plan {
                let content = closeContent(for: item)
                let comps = StreetClock.calendar.dateComponents([.year, .month, .day, .hour, .minute], from: item.fireDate)
                let request = UNNotificationRequest(identifier: item.identifier, content: content,
                                                    trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false))
                center.add(request)
            }
        }
    }

    #if DEBUG
    /// 调试口子（只在 `#if DEBUG` 里，Release 编译期就没有）：给页面地图 H7（通知）拍图用 —— 界面测试里跑不了 Mac 上的 `simctl push`，
    /// 所以让 App 自己排一条真的 22:00 收摊通知、`seconds` 秒后响，配方 `pm-h7-close-notice` 在主屏上等横幅、长按露出两颗钮、截图（⛔ 一颗钮都不点）。
    /// 由 `financeApp.startUp` 在启动参数 `-v7DebugCloseNoticeIn <秒>`（夹具模式下才认，见 `V7LaunchOptions.debugCloseNoticeSeconds`）给了值时调：
    ///   ① 要通知权限（⛔ 生产里不在启动时要，这是调试口子才有的；已经给过 / 拒绝过系统不再弹，拒绝 = 什么都不排）；
    ///   ② 撤掉所有排着的 `paylog.close.` 开头的通知（往后 7 天那几条、上一趟留下的），也撤掉通知中心里已经送到的收摊那一类通知（免得旧的混进图里）；
    ///   ③ 排**一条**收摊通知：内容 = `schedule22` 排的「今天那一条」（同一个 `closeContent(for:)`、同样的标题 / 正文纯函数、今天的数用同一个 `todayTotalText`），
    ///      标识 = `closePrefix` + 今天的 dayKey（夹具的钟），只是触发换成 `UNTimeIntervalNotificationTrigger(seconds)`。
    /// 调的时机在启动维护跑完、再等一小会儿之后（维护里的 `schedule22` 和「写了小票 / 补打账单」触发的 `scheduleSoon` 都会撤光 `paylog.close.` 开头的排着的通知，
    /// 排早了会被撤掉）。
    @MainActor
    static func scheduleDebugCloseNotice(context: ModelContext, after seconds: TimeInterval) async {
        guard await requestAuthorization() else { return }
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix(closePrefix) })
        let delivered = await center.deliveredNotifications()
        center.removeDeliveredNotifications(withIdentifiers: delivered.filter { $0.request.content.categoryIdentifier == closeCategory }.map { $0.request.identifier })
        let now = StreetClock.now()
        let today = todayTotalText(context: context, now: now, home: StreetSettings.homeCurrency)
        let key = StreetClock.dayKey(now)
        let item = CloseRequest(identifier: closePrefix + key, dayKey: key, fireDate: Date(timeIntervalSinceNow: seconds),
                                title: closeTitle(count: today.count, total: today.text), body: closeBody())
        let request = UNNotificationRequest(identifier: item.identifier, content: closeContent(for: item),
                                            trigger: UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false))
        try? await center.add(request)
    }
    #endif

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

    /// 用户点了通知 / 通知上的钮。`closeDay` → 把「要收那条通知所属的哪一天」交给壳记下（钮带 `.foreground`，App 被拉到前台；
    /// 收摊和摆日结单由壳在启动那一趟跑完之后做，这里不收、不开 UI、不重排）；点通知本体 → 街区；「一会儿」→ 什么都不做（补的决定：不再追一条）。
    @MainActor
    @discardableResult
    static func handle(response: UNNotificationResponse, context: ModelContext) async -> URL? {
        switch response.actionIdentifier {
        case actionClose:
            let note = response.notification
            try? actions.requestClose(dayKey: closeDayKey(identifier: note.request.identifier, deliveredAt: note.date))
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

    /// 记一张 / 改一张 / 删一张 / 收摊 / 反收摊 / 改了开关 / 换了主币种 ⇒ 重排今天那条（壳启动时调一次 install）。
    /// 去抖 0.3 秒再重排：删小票的事件是**删之前**发的（写入姿势），当场算会算进那张还没删掉的。
    /// 重复调只登记一次，`StreetEvents.reset()` 之后能再装（键与 `EngineRegistry` 外层不同名，见 `StampEngine.install`）。
    static func install() {
        StreetEvents.installOnce("NotificationEngine.on") {
            StreetEvents.on { event, context in
                switch event {
                case .receiptWritten, .receiptPatched, .receiptDeleted, .dayClosed, .dayReopened:
                    NotificationEngine.scheduleSoon(context: context)
                case .settingsChanged(let key) where NotificationEngine.reschedulesClose(forSettingsKey: key):
                    NotificationEngine.scheduleSoon(context: context)
                default:
                    break
                }
            }
        }
    }

    /// 哪些设置一改就要重排今晚那条：提醒开关（`closeReminderOn`，两种写法），和主币种 ——
    /// 今晚那条标题里「今天 N 张 · 金额」的币种跟着主币种走，不重排的话已经排着的那条还写着旧币种的数。
    /// 主币种的键用数据层的 `HomeCurrency.storageKey`（= `StreetSettings.homeCurrency` 存的那一格）：设置 E5（`SettingsActions.homeCurrencyKey`）、
    /// 备份恢复（`BackupSettings.apply`）、新手引导（`OnboardingProgress.openStreet`）发 `settingsChanged` 用的键字面都是它的 "homeCurrency"；
    /// ⛔ 这里不引用屏幕层的 `SettingsActions`（引擎层不 import 屏幕层），单测钉着这几处的键和它相同。
    static func reschedulesClose(forSettingsKey key: String) -> Bool {
        key == StreetSettings.Key.closeReminderOn || key == "closeReminderOn" || key == HomeCurrency.storageKey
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
