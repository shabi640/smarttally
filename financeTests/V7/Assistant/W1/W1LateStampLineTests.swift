//
//  W1LateStampLineTests.swift
//  financeTests · v7 文案补充小表（总控定的毛病）：没联网时掌柜摆草稿说「补记也盖章」，要看设置
//
//  毛病：草稿上的日子不是今天，`KeeperCopy.draftExtras` 一律说「记在昨天，补记也盖章。」，没看设置「补记也盖章」
//  （`StreetSettings.lateEntryStamps`，默认开）；设置关着时 `StampEngine.isEligible` 不给补记发章，这句就成了假话。
//  修法：`draftExtras` 多收一个 `lateEntryStamps`（调用点 `KeeperEngine` 显式传 `StreetSettings.lateEntryStamps`）——
//  开着 = 原句；关着 = 只说前半句「记在昨天。」/ "Dated yesterday."。
//  这里钉：纯函数两种开关 × 中英；今天 / 没有日子两种开关都不说；关着不碰同一段里别的附带说明；
//  整条没联网的引擎路（`KeeperWorld`，只跑规则层）的草稿那一句；以及「关着确实不发章」这个前提本身。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct W1LateStampLineTests {

    private static let now = MockupFixture.now
    private static let yesterday = MockupFixture.now.addingTimeInterval(-86_400)
    private static let threeDaysAgo = MockupFixture.now.addingTimeInterval(-3 * 86_400)

    private func extras(day: Date?, stickers: Set<Sticker> = [], late: Bool, _ lang: String) -> String {
        KeeperCopy.draftExtras(stickers: stickers, warrantyUntil: nil, foreign: nil,
                               day: day, now: Self.now, lateEntryStamps: late, lang)
    }

    // MARK: - 纯函数

    @Test("开着 = 原句一字不变（中 / 英）")
    func switchOnKeepsTheWholeSentence() {
        #expect(extras(day: Self.yesterday, late: true, "zh-Hans") == "记在昨天，补记也盖章。")
        #expect(extras(day: Self.yesterday, late: true, "en") == "Dated yesterday; late entries still get a stamp.")
    }

    @Test("关着 = 只说前半句，不含盖章（中 / 英）")
    func switchOffSaysOnlyTheFirstHalf() {
        let zh = extras(day: Self.yesterday, late: false, "zh-Hans")
        let en = extras(day: Self.yesterday, late: false, "en")
        #expect(zh == "记在昨天。")
        #expect(en == "Dated yesterday.")
        #expect(!zh.contains("补记") && !zh.contains("盖章"))
        #expect(!en.contains("late entries") && !en.contains("stamp"))
    }

    @Test("日子是更早的那几种（前天 / 具体日期）关着也只剩前半句")
    func olderDaysFollowTheSameRule() {
        let twoDays = Self.now.addingTimeInterval(-2 * 86_400)
        #expect(extras(day: twoDays, late: false, "zh-Hans") == "记在前天。")
        #expect(extras(day: twoDays, late: false, "en") == "Dated two days ago.")
        let zh = extras(day: Self.threeDaysAgo, late: false, "zh-Hans")
        let en = extras(day: Self.threeDaysAgo, late: false, "en")
        #expect(zh == "记在\(KeeperCopy.shortDate(Self.threeDaysAgo, "zh-Hans"))。")
        #expect(en == "Dated \(KeeperCopy.shortDate(Self.threeDaysAgo, "en")).")
        #expect(extras(day: twoDays, late: true, "zh-Hans") == "记在前天，补记也盖章。")
    }

    @Test("日子是今天 / 没有日子：开关怎么拨都不说")
    func todayOrNoDayNeverMentionsIt() {
        for late in [true, false] {
            #expect(extras(day: Self.now, late: late, "zh-Hans").isEmpty)
            #expect(extras(day: Self.now, late: late, "en").isEmpty)
            #expect(extras(day: nil, late: late, "zh-Hans").isEmpty)
            #expect(extras(day: nil, late: late, "en").isEmpty)
        }
    }

    @Test("关着只改补记日子那一句，同一段里别的附带说明照旧")
    func switchOffLeavesTheOtherPartsAlone() {
        #expect(extras(day: Self.yesterday, stickers: [.tax], late: false, "zh-Hans") == "记在昨天。贴了「税」，进鞋盒。")
        #expect(extras(day: Self.yesterday, stickers: [.tax], late: true, "zh-Hans") == "记在昨天，补记也盖章。贴了「税」，进鞋盒。")
        #expect(extras(day: Self.yesterday, stickers: [.online], late: false, "en") == "Dated yesterday. Marked Online: stays off the map.")
        #expect(extras(day: Self.yesterday, stickers: [.online], late: true, "en")
                == "Dated yesterday; late entries still get a stamp. Marked Online: stays off the map.")
    }

    @Test("外币那一支只说记在哪条街（文61），不再说不和主币种相加；和补记日子那一句并排时各说各的")
    func foreignCurrencySentenceIsJustTheStreet() {
        func foreign(_ code: String, day: Date?, late: Bool, _ lang: String) -> String {
            KeeperCopy.draftExtras(stickers: [], warrantyUntil: nil, foreign: code,
                                   day: day, now: Self.now, lateEntryStamps: late, lang)
        }
        #expect(foreign("CNY", day: nil, late: true, "zh-Hans") == "记在人民币街。")
        #expect(foreign("CNY", day: nil, late: true, "en") == "Goes on the yuan street.")
        #expect(foreign("JPY", day: nil, late: false, "zh-Hans") == "记在日元街。")
        #expect(foreign("CNY", day: Self.yesterday, late: true, "zh-Hans") == "记在人民币街。记在昨天，补记也盖章。")
        #expect(foreign("CNY", day: Self.yesterday, late: false, "en") == "Goes on the yuan street. Dated yesterday.")
    }

    // MARK: - 没联网的引擎路（掌柜只跑规则层）

    @Test("引擎：说「昨天星巴克 32」，设置开着草稿那一句带「补记也盖章」，关着只有「记在昨天。」")
    func engineDraftSentenceFollowsTheSetting() async throws {
        let saved = StreetSettings.lateEntryStamps
        defer { StreetSettings.lateEntryStamps = saved }
        let w = try KeeperWorld()                       // 建夹具会把设置落成稿图那一份（开着），下面再显式拨
        StreetSettings.lateEntryStamps = true
        let on = await w.say("昨天星巴克 32")
        let onLine = on.keeperLine ?? ""
        #expect(on.draft != nil, "\(on.shape)")
        #expect(onLine.hasSuffix("记在昨天，补记也盖章。"), "\(onLine)")

        StreetSettings.lateEntryStamps = false
        let off = await w.say("昨天星巴克 32")
        let offLine = off.keeperLine ?? ""
        #expect(off.draft != nil, "\(off.shape)")
        #expect(offLine.hasSuffix("记在昨天。"), "\(offLine)")
        #expect(!offLine.contains("补记也盖章"), "\(offLine)")
    }

    @Test("引擎（英文）：yesterday 同理")
    func engineDraftSentenceFollowsTheSettingInEnglish() async throws {
        let saved = StreetSettings.lateEntryStamps
        defer { StreetSettings.lateEntryStamps = saved }
        let w = try KeeperWorld(lang: "en")
        StreetSettings.lateEntryStamps = true
        let on = await w.say("lunch 12 yesterday")
        let onLine = on.keeperLine ?? ""
        #expect(on.draft != nil, "\(on.shape)")
        #expect(onLine.hasSuffix("Dated yesterday; late entries still get a stamp."), "\(onLine)")

        StreetSettings.lateEntryStamps = false
        let off = await w.say("lunch 12 yesterday")
        let offLine = off.keeperLine ?? ""
        #expect(off.draft != nil, "\(off.shape)")
        #expect(offLine.hasSuffix("Dated yesterday."), "\(offLine)")
        #expect(!offLine.contains("late entries"), "\(offLine)")
    }

    @Test("今天记的账：开关怎么拨，草稿那一句都不带补记日子")
    func engineTodayDraftNeverMentionsLateStamps() async throws {
        let saved = StreetSettings.lateEntryStamps
        defer { StreetSettings.lateEntryStamps = saved }
        let w = try KeeperWorld()
        for late in [true, false] {
            StreetSettings.lateEntryStamps = late
            let out = await w.say("星巴克 32")
            let line = out.keeperLine ?? ""
            #expect(out.draft != nil, "\(out.shape)")
            #expect(!line.contains("补记也盖章") && !line.contains("记在今天"), "\(line)")
        }
    }

    // MARK: - 前提：设置关着，补记真的不发章

    @Test("StampEngine：补记的小票，设置开着发章、关着不发；不是补记的两种都发")
    func stampEngineHonoursTheSwitchForLateEntries() throws {
        let saved = StreetSettings.lateEntryStamps
        defer { StreetSettings.lateEntryStamps = saved }
        let container = try SharedModelContainer.makeInMemoryContainer()
        let context = ModelContext(container)
        let late = Transaction(amount: 32, merchant: "星巴克", date: Self.yesterday, createdAt: Self.now)
        let onTime = Transaction(amount: 12, merchant: "星巴克", date: Self.now, createdAt: Self.now)
        context.insert(late)
        context.insert(onTime)
        #expect(late.isLateEntry)
        #expect(!onTime.isLateEntry)

        StreetSettings.lateEntryStamps = false
        #expect(try StampEngine.awardStamp(for: late, context: context) == nil)
        #expect(try StampEngine.awardStamp(for: onTime, context: context) != nil)

        StreetSettings.lateEntryStamps = true
        #expect(try StampEngine.awardStamp(for: late, context: context) != nil)
    }
}
