//
//  WarrantyReminders.swift
//  finance
//
//  保修到期的本地提醒（V7 / R-AC 2026-08-19，调研原话「一个徽章 + 一条通知，
//  不加任何新页面」的后半句）。
//
//  ## 三家通知互不越界（第三个前缀）
//  `recurring-*`（周期账）/ `review-*`（回顾）/ **`warranty-*`（这里）** ——
//  每家只清自己前缀的待发通知（`ReviewRemindersTests` 那条互不越界回归的同族约束）。
//
//  ## 口径（照 `RecurringReminders` 的既有裁定，⛔ 别另发明）
//  · 提醒时刻 = **到期日前 7 天的 09:00**（`reminderTime` 那条「时机可预期、不打扰」；
//    7 天是「还来得及去修/去退」的量级，⛔ 不做可调 —— 旋钮 = 静默失效那条老账）。
//  · 内容**带商户不带金额**（锁屏红线；保修这条连金额都没有可带的 —— 更干净）。
//  · **永不主动请求权限**：这是角落功能。权限由周期账那条路（建第一个模板时）要过，
//    没给就静默不排 —— 详情页那一行「保修至」本身就是提醒的兜底形态。
//  · 已经过了「前 7 天」才登记的保修：**不补一条迟到的提醒**（此刻用户正看着
//    详情页上那行日期，再弹一条通知是打扰不是信息）。
//

import Foundation
import SwiftData
import UserNotifications

enum WarrantyReminders {

    /// 本服务全部通知 identifier 的前缀（完整形态 `"warranty-<交易 UUID>"`）。
    static let notificationPrefix = "warranty-"

    /// 通知分组线程（与 `recurring` / `review` 三家分居）。
    static let threadIdentifier = "warranty"

    /// 待发列表里属于**本服务**的那些 identifier（互不越界的判据，单测钉）。
    static func warrantyIdentifiers(toClear identifiers: [String]) -> [String] {
        identifiers.filter { $0.hasPrefix(notificationPrefix) }
    }

    /// 登记保修时的默认到期日：**购买日 + 24 个月**（调研拍的默认档，详情页可改）。
    static func defaultUntil(from purchaseDate: Date,
                             calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .month, value: 24, to: purchaseDate) ?? purchaseDate
    }

    /// 这一条保修该在哪一刻提醒：到期日**前 7 天**的 09:00。
    /// 09:00 归一走 `RecurringReminders.reminderTime`（⛔ 别抄第二份 —— 半夜时分
    /// 与「00:00 不存在的时区」两条坑都在那边修过）。
    static func fireDate(for until: Date, calendar: Calendar = .current) -> Date {
        let weekBefore = calendar.date(byAdding: .day, value: -7, to: until) ?? until
        return RecurringReminders.reminderTime(on: weekBefore, calendar: calendar)
    }

    /// 通知标题：「\(商户) 的保修快到期」。⚠️ 纯函数（单测钉文案红线）。
    static func notificationTitle(merchant: String,
                                  lang: String = AppLanguage.current) -> String {
        L("\(merchant) 的保修快到期", "Warranty ending soon: \(merchant)", lang)
    }

    /// 通知正文：「保修至 \(日期)」。⚠️ **永不带金额**（锁屏红线）。
    static func notificationBody(until: Date,
                                 lang: String = AppLanguage.current) -> String {
        let day = until.formatted(.dateTime.year().month().day().locale(appLocale(lang)))
        return L("保修至 \(day)", "Covered until \(day)", lang)
    }

    /// 作用域全删重排（照 `RecurringReminders.sync` 的策略与理由）。
    /// 调用时机：详情页改动保修那一格、App 进前台。
    @MainActor
    static func sync(context: ModelContext) async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        // 没授权就什么都不排，也**不在这里请求**（角落功能，见文件头）。
        guard settings.authorizationStatus == .authorized else { return }

        let pending = await center.pendingNotificationRequests()
        center.removePendingNotificationRequests(
            withIdentifiers: warrantyIdentifiers(toClear: pending.map(\.identifier)))

        // `#Predicate` 纪律（R-M-3）：只写字面比较。
        let descriptor = FetchDescriptor<Transaction>(
            predicate: #Predicate { $0.warrantyUntil != nil })
        let rows = (try? context.fetch(descriptor)) ?? []
        let now = Date()
        let lang = AppLanguage.current
        for row in rows {
            guard let until = row.warrantyUntil else { continue }
            let fire = fireDate(for: until)
            // 过了提醒窗就不补（文件头最后一条）；到期本身已过的更不提。
            guard fire > now, until > now else { continue }

            let content = UNMutableNotificationContent()
            content.title = notificationTitle(merchant: row.merchant, lang: lang)
            content.body = notificationBody(until: until, lang: lang)
            content.threadIdentifier = threadIdentifier
            // 保修是「这周找个时间处理」不是「今天必须办」：静默进通知中心，
            // 比周期账（.active，账单是当天待办）再低一档，与回顾（.passive）同档。
            content.interruptionLevel = .passive
            content.relevanceScore = 0.3

            let comps = Calendar.current.dateComponents(
                [.year, .month, .day, .hour, .minute], from: fire)
            let request = UNNotificationRequest(
                identifier: notificationPrefix + row.id.uuidString,
                content: content,
                trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false))
            try? await center.add(request)
        }
    }

    /// App 进前台时的同步入口（financeApp 的 scenePhase 钩子用，姿势同两家前辈）。
    @MainActor
    static func syncFromSharedContainer() async {
        guard !SharedModelContainer.shared.isDegraded else { return }
        await sync(context: SharedModelContainer.shared.container.mainContext)
    }
}
