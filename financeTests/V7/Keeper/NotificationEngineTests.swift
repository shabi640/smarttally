//
//  NotificationEngineTests.swift
//  financeTests · v7 通知（P1-E7）
//
//  22:00 的文案（71 屏 + 词典英文）、「当天收过不发」、开关关掉全撤、两个钮；保修与先问我账单那两条的时刻与内容。
//  只测纯函数那一层（不碰真的通知中心）。
//

import Testing
import Foundation
import SwiftData
import UserNotifications
@testable import finance

@Suite(.v7Serial)
@MainActor
struct NotificationEngineTests {

    @Test func closeCopyMatchesScreen71() {
        #expect(NotificationEngine.closeTitle(count: 4, total: "£81.50", lang: "zh-Hans") == "该收摊了 · 今天 4 张 · £81.50")
        #expect(NotificationEngine.closeBody(lang: "zh-Hans") == "打一张日结单，整条街亮，+1 封。没花钱也收摊。")
        #expect(NotificationEngine.closeTitle(count: 4, total: "£81.50", lang: "en") == "Time to close up · 4 receipts today · £81.50")
        #expect(NotificationEngine.closeTitle(count: 1, total: "£4.60", lang: "en") == "Time to close up · 1 receipt today · £4.60")
        #expect(NotificationEngine.closeBody(lang: "en") == "Print a day close, the whole street lights up, +1 seal. Close up even if you spent nothing.")
    }

    @Test func twoActionsInTheCloseCategory() {
        let category = NotificationEngine.closeCategoryDefinition(lang: "zh-Hans")
        #expect(category.identifier == "paylog.close")
        #expect(category.actions.map(\.identifier) == ["later", "closeDay"])
        #expect(category.actions.map(\.title) == ["一会儿", "☾ 收摊 · 打日结单"])
        // 「一会儿」仍是后台执行（options 为空：不开 App、不要求解锁）；「收摊」要打开 App 摆日结单（`.foreground`：锁着屏系统先要解锁）。
        let later = category.actions.first { $0.identifier == "later" }
        let close = category.actions.first { $0.identifier == "closeDay" }
        #expect(later?.options.isEmpty == true)
        #expect(close?.options == [.foreground])
    }

    @Test func plansTonightWithNumbersAndNextDaysWithout() {
        let plan = NotificationEngine.planClose(now: MockupFixture.now, todayCount: 4, todayTotal: "£81.50",
                                                closedToday: false, reminderOn: true, lang: "zh-Hans")
        #expect(plan.count == NotificationEngine.horizonDays)
        #expect(plan.first?.dayKey == "2026-11-24")
        #expect(plan.first?.title == "该收摊了 · 今天 4 张 · £81.50")
        #expect(plan.first.map { StreetClock.calendar.component(.hour, from: $0.fireDate) } == 22)
        #expect(plan.dropFirst().allSatisfy { $0.title == "该收摊了" })
        #expect(plan.map(\.identifier).allSatisfy { $0.hasPrefix(NotificationEngine.closePrefix) })
    }

    @Test func closedTodayIsSkippedAndSwitchOffCancelsAll() {
        let closed = NotificationEngine.planClose(now: MockupFixture.now, todayCount: 3, todayTotal: "£49.50",
                                                  closedToday: true, reminderOn: true, lang: "zh-Hans")
        #expect(closed.contains { $0.dayKey == "2026-11-24" } == false)
        #expect(closed.first?.dayKey == "2026-11-25")
        let off = NotificationEngine.planClose(now: MockupFixture.now, todayCount: 3, todayTotal: "£49.50",
                                               closedToday: false, reminderOn: false, lang: "zh-Hans")
        #expect(off.isEmpty)
        // 已经过了 22:00：今天那条不排。
        let late = NotificationEngine.planClose(now: MockupFixture.date(2026, 11, 24, 22, 30), todayCount: 3,
                                                todayTotal: "£49.50", closedToday: false, reminderOn: true, lang: "zh-Hans")
        #expect(late.first?.dayKey == "2026-11-25")
    }

    @Test func todayTotalFromTheFixture() throws {
        MockupFixture.apply(settings: ())
        let container = try SharedModelContainer.makeInMemoryContainer()
        let ctx = ModelContext(container)
        try MockupFixture.seed(into: ctx, lang: "zh-Hans")
        try MockupFixture.seedAfterKeeperEntry(context: ctx, lang: "zh-Hans")
        let today = NotificationEngine.todayTotalText(context: ctx, now: MockupFixture.now, home: "GBP")
        #expect(today.count == 4)
        #expect(today.text == "£81.50")
    }

    @Test func warrantyAndDueBillRequests() throws {
        MockupFixture.apply(settings: ())
        let container = try SharedModelContainer.makeInMemoryContainer()
        let ctx = ModelContext(container)
        try MockupFixture.seed(into: ctx, lang: "zh-Hans")
        let items = (try? ctx.fetch(FetchDescriptor<WarrantyItem>())) ?? []
        // FIXTURE §7：洗衣机保到 2027-01-14，12.14 提醒 ⇒ 那天 09:00 一条。
        if let bosch = items.first(where: { $0.id == MockupFixture.IDs.warrantyBosch }),
           let request = NotificationEngine.warrantyRequest(bosch, now: MockupFixture.now, lang: "zh-Hans"),
           let trigger = request.trigger as? UNCalendarNotificationTrigger {
            #expect(trigger.dateComponents.hour == 9)
            #expect(trigger.dateComponents.month == 12)
            #expect(request.content.title.hasSuffix("天过保"))
            #expect(request.identifier.hasPrefix(NotificationEngine.warrantyPrefix))
        } else {
            Issue.record("洗衣机那条保修提醒没排出来")
        }
        // 过保收起的不排。
        for item in items where item.archivedAt != nil {
            #expect(NotificationEngine.warrantyRequest(item, now: MockupFixture.now) == nil)
        }
        // 先问我的电费：基础状态下一张是 12.24（FIXTURE §5）⇒ 那天 09:00 排一条；自动扣的房租不问。
        let templates = (try? ctx.fetch(FetchDescriptor<RecurringTemplate>())) ?? []
        if let power = templates.first(where: { $0.id == MockupFixture.IDs.billElectricity }) {
            let request = NotificationEngine.dueBillRequest(power, now: MockupFixture.now, lang: "zh-Hans")
            #expect(request?.content.title == "电费 · 到日子了")
            #expect(request?.content.body.contains("上回 £62.00") == true)
        } else {
            Issue.record("夹具里没有电费那条")
        }
        if let rent = templates.first(where: { $0.id == MockupFixture.IDs.billRent }) {
            #expect(NotificationEngine.dueBillRequest(rent, now: MockupFixture.now) == nil)   // 自动的不问
        }
    }

    /// `schedule22` 和 DEBUG 调试口子共用的内容（原来写在 `schedule22` 循环里的那几行，抽成 `closeContent(for:)`）：字段一个不少、和计划里的那一条一一对上。
    @Test func closeContentCarriesEverythingThePlanSays() throws {
        let plan = NotificationEngine.planClose(now: MockupFixture.now, todayCount: 4, todayTotal: "£81.50",
                                                closedToday: false, reminderOn: true, lang: "zh-Hans")
        let first = try #require(plan.first)
        let content = NotificationEngine.closeContent(for: first)
        #expect(content.title == "该收摊了 · 今天 4 张 · £81.50")
        #expect(content.body == "打一张日结单，整条街亮，+1 封。没花钱也收摊。")
        #expect(content.categoryIdentifier == NotificationEngine.closeCategory)
        #expect(content.threadIdentifier == NotificationEngine.closeCategory)
        #expect(content.sound == UNNotificationSound.default)
        #expect(content.userInfo["dayKey"] as? String == "2026-11-24")
        #expect(content.userInfo["url"] as? String == "paylog://street")
    }

    #if DEBUG
    /// `-v7DebugCloseNoticeIn <秒>`（页面地图 H7 拍图用）：只在夹具模式下认、值要是正数；没给 / 乱写 = 没设；不到 1 秒取 1 秒。
    @Test func debugCloseNoticeArgumentParsing() {
        let flag = V7LaunchOptions.debugCloseNoticeArgument
        #expect(flag == "-v7DebugCloseNoticeIn")
        #expect(V7LaunchOptions.parseDebugCloseNotice(arguments: ["x", "-v7Fixture", "mockup", flag, "10"]) == 10)
        #expect(V7LaunchOptions.parseDebugCloseNotice(arguments: ["x", "-v7Fixture", "mockup", flag, " 7.5 "]) == 7.5)
        #expect(V7LaunchOptions.parseDebugCloseNotice(arguments: ["x", "-v7Fixture", "mockup", flag, "0.2"]) == 1)
        // 不是夹具模式 = 生产启动：不认。
        #expect(V7LaunchOptions.parseDebugCloseNotice(arguments: ["x", flag, "10"]) == nil)
        // 没给值 / 值不是正数 / 不是数。
        #expect(V7LaunchOptions.parseDebugCloseNotice(arguments: ["x", "-v7Fixture", "mockup"]) == nil)
        #expect(V7LaunchOptions.parseDebugCloseNotice(arguments: ["x", "-v7Fixture", "mockup", flag]) == nil)
        #expect(V7LaunchOptions.parseDebugCloseNotice(arguments: ["x", "-v7Fixture", "mockup", flag, "0"]) == nil)
        #expect(V7LaunchOptions.parseDebugCloseNotice(arguments: ["x", "-v7Fixture", "mockup", flag, "-3"]) == nil)
        #expect(V7LaunchOptions.parseDebugCloseNotice(arguments: ["x", "-v7Fixture", "mockup", flag, "soon"]) == nil)
        #expect(V7LaunchOptions.parseDebugCloseNotice(arguments: ["x", "-v7Fixture", "mockup", flag, "inf"]) == nil)
        // 它不是 `Parsed` 的字段：别的参数的解析一个字不变。
        #expect(V7LaunchOptions.parse(["x", "-v7Fixture", "mockup", flag, "10"]) == V7LaunchOptions.parse(["x", "-v7Fixture", "mockup"]))
    }
    #endif
}
