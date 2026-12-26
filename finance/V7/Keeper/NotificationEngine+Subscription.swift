//
//  NotificationEngine+Subscription.swift
//  finance · v7 第三轮 · 订阅（单元 S1）· 快到日子的那一条本地通知（稿图 109；UI-SPEC §3.19 第 3 条规矩与「优惠码」一节）
//
//  首月免费结束前 3 天、优惠价回到原价前 3 天的**上午 10 点**一条（不和 22:00 的收摊提醒挤在一起），只提醒这一次：
//  · 哪天、几点、是哪一件事，全取快照的派生量 `SubscriptionSnapshot.reminder`（`fireDate` / `eventDate` / `id`，S0 的契约）；
//    通知的标识就是 `reminder.id` —— 同一件事永远同一个，重排只会顶替、不会多发；钟点过了就不再排（「只提醒这一次」）。
//  · 已取消的人快到期（`accessEnding`）不发通知，只有街上的纸条（任务书「总控补充」）；家人共享的成员不发（钱不是他付的）。
//  · 价钱给不出（续订信息和商品都没给）就不发：这条通知的全部意思就是「哪天起扣多少」，不编数。
//  · 两个钮一样大：「管理订阅」（开 App，去设置 › 订阅）/「知道了」。⛔ 这里不要通知权限：没给权限就只有街上那张纸条。
//  字（标题、正文、两颗钮）只有一个出处：`SubscriptionReminderCopy`（`Screens/Subscription/SubscriptionNotes.swift`），
//  街上那张纸条（108）用的是同一份（S4 合线：S1 原来在这里另有一份同名的，去重时收成一份，见 S4-NOTES 第 2 节）。
//

import Foundation
import UserNotifications

extension NotificationEngine {

    static let subscriptionCategory = "paylog.subscription"
    static let actionManageSubscription = "manageSubscription"
    static let actionGotIt = "subscriptionGotIt"
    /// 这一家通知的标识前缀（= `SubscriptionReminder.id` 的前缀）。
    static let subscriptionPrefix = "v7.sub.reminder."
    /// 「管理订阅」落到哪：没接线时（单测、没有路由的入口）退到账本设置（订阅是第一行）。
    static let settingsURL = URL(string: "paylog://settings")!
    /// 去设置 › 订阅那一页（`RootComposition.wire` 接成 `SubscriptionNav.openFromNotification(router)`，S4 合线）。
    @MainActor static var openSubscription: (@MainActor () -> Void)?

    static func subscriptionCategoryDefinition(lang: String = AppLanguage.current) -> UNNotificationCategory {
        // 「管理订阅」要把 App 开到前台才去得了那一页；「知道了」只收起通知。
        let manage = UNNotificationAction(identifier: actionManageSubscription, title: SubscriptionReminderCopy.manageAction(lang: lang),
                                          options: [.foreground])
        let gotIt = UNNotificationAction(identifier: actionGotIt, title: SubscriptionReminderCopy.okAction(lang: lang), options: [])
        return UNNotificationCategory(identifier: subscriptionCategory, actions: [manage, gotIt], intentIdentifiers: [], options: [])
    }

    /// 这张快照该排的那一条（纯函数）：nil = 不该排。
    static func subscriptionReminderRequest(_ snapshot: SubscriptionSnapshot, now: Date,
                                            lang: String = AppLanguage.current) -> UNNotificationRequest? {
        guard !snapshot.isFamilyShared, var reminder = snapshot.reminder,
              reminder.kind == .trialEnding || reminder.kind == .offerEnding,
              reminder.fireDate > now else { return nil }
        // 价钱：那一天起扣的数（续订信息没给就退到标准价）；两样都没有 = 不发（这条通知的全部意思就是「哪天起扣多少」，不编数）。
        reminder.price = reminder.price ?? snapshot.price
        guard reminder.price != nil else { return nil }
        // 通知在提醒的那一刻发：「还剩几天」按 fireDate 数（= 3）。
        let copy = SubscriptionReminderCopy.make(reminder, now: reminder.fireDate, lang: lang)
        let content = UNMutableNotificationContent()
        content.title = copy.title
        content.body = copy.body
        content.categoryIdentifier = subscriptionCategory
        content.threadIdentifier = subscriptionCategory
        content.sound = .default
        content.userInfo = ["url": streetURL.absoluteString]      // 点通知本体 → 街区（那张纸条挂在街上，稿图 108）
        let comps = StreetClock.calendar.dateComponents([.year, .month, .day, .hour, .minute], from: reminder.fireDate)
        return UNNotificationRequest(identifier: reminder.id, content: content,
                                     trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false))
    }

    /// 照快照重排：不该排的撤掉（取消了、订阅没了、换了一件事），该排的那一条放上（同一个标识，放几次都只有一条）。
    static func scheduleSubscriptionReminder(_ snapshot: SubscriptionSnapshot) {
        let request = subscriptionReminderRequest(snapshot, now: StreetClock.now())
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { pending in
            let stale = pending.map(\.identifier).filter { $0.hasPrefix(subscriptionPrefix) && $0 != request?.identifier }
            center.removePendingNotificationRequests(withIdentifiers: stale)
            if let request { center.add(request) }
        }
    }
}
