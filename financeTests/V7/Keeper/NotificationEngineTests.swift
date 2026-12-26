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
        #expect(NotificationEngine.closeBody(lang: "zh-Hans") == "打一张日结单，整条街亮，+1 封。没花钱也收摊，封一样多。")
        #expect(NotificationEngine.closeTitle(count: 4, total: "£81.50", lang: "en") == "Time to close up · 4 receipts today · £81.50")
        #expect(NotificationEngine.closeTitle(count: 1, total: "£4.60", lang: "en") == "Time to close up · 1 receipt today · £4.60")
        #expect(NotificationEngine.closeBody(lang: "en") == "Print a day close, the whole street lights up, +1 seal. Even on a no-spend day, same seal.")
    }

    @Test func twoActionsInTheCloseCategory() {
        let category = NotificationEngine.closeCategoryDefinition(lang: "zh-Hans")
        #expect(category.identifier == "paylog.close")
        #expect(category.actions.map(\.identifier) == ["later", "closeDay"])
        #expect(category.actions.map(\.title) == ["一会儿", "☾ 收摊 · 打日结单"])
        // 两个钮都是后台执行（options 为空：不开 App、不要求解锁）。
        #expect(category.actions.allSatisfy { $0.options.isEmpty })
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
}
