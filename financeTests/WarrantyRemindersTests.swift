//
//  WarrantyRemindersTests.swift
//  financeTests
//
//  钉住保修提醒（`WarrantyReminders`，V7 / R-AC）的纯函数半场：
//  三家通知前缀互不越界、默认到期日、提醒时刻、文案红线（永不带金额）。
//  排程本体（UNUserNotificationCenter）不在这里测 —— 那半归模拟器实看。
//

import Testing
import Foundation
@testable import finance

struct WarrantyRemindersTests {

    /// ⭐ 三家互不越界（`ReviewRemindersTests` 那条约束长出第三家）：
    /// warranty 只认自己的前缀，recurring-/review- 一条不碰 —— 反向同样成立。
    @Test("三家通知前缀互不越界")
    func threeFamiliesNeverCrossClear() {
        let pending = ["recurring-AAA", "review-monthly", "warranty-BBB",
                       "review-weekly", "warranty-CCC", "recurring-DDD"]
        #expect(WarrantyReminders.warrantyIdentifiers(toClear: pending)
                == ["warranty-BBB", "warranty-CCC"])
        #expect(RecurringReminders.recurringIdentifiers(toClear: pending)
                == ["recurring-AAA", "recurring-DDD"])
        // 前缀三家各不相同（谁改了一个字母，这里当场红）。
        #expect(Set([WarrantyReminders.notificationPrefix,
                     RecurringReminders.notificationPrefix, "review-"]).count == 3)
    }

    @Test("默认到期日 = 购买日 + 24 个月（调研拍的档）")
    func defaultUntilIsTwoYears() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/London")!
        let bought = cal.date(from: DateComponents(year: 2026, month: 8, day: 19, hour: 12))!
        let until = WarrantyReminders.defaultUntil(from: bought, calendar: cal)
        let comps = cal.dateComponents([.year, .month, .day], from: until)
        #expect(comps.year == 2028 && comps.month == 8 && comps.day == 19)
    }

    @Test("提醒时刻 = 到期前 7 天的 09:00（与周期账同一条 09:00 归一）")
    func fireDateIsSevenDaysBeforeAtNine() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/London")!
        let until = cal.date(from: DateComponents(year: 2028, month: 3, day: 15, hour: 18))!
        let fire = WarrantyReminders.fireDate(for: until, calendar: cal)
        let comps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
        #expect(comps.year == 2028 && comps.month == 3 && comps.day == 8)
        #expect(comps.hour == 9 && comps.minute == 0)
    }

    /// ⚠️⚠️ 锁屏红线的保修分身：标题/正文永不带金额（这条通知本来也没有金额可带 ——
    /// 这条测试钉的是**将来**谁往文案里塞金额时当场红）。
    @Test("通知文案：带商户不带金额，六语一个数字符号都不带")
    func notificationCopyCarriesNoMoney() {
        let until = Date(timeIntervalSince1970: 1_900_000_000)
        for lang in ["zh-Hans", "en", "fr", "de", "es", "pt"] {
            let title = WarrantyReminders.notificationTitle(merchant: "Currys", lang: lang)
            let body = WarrantyReminders.notificationBody(until: until, lang: lang)
            #expect(title.contains("Currys"))
            for money in ["£", "€", "$", "¥"] {
                #expect(!title.contains(money) && !body.contains(money),
                        "\(lang) 的保修通知里出现了货币符号")
            }
        }
    }
}
