//
//  ItemsEngineTests.swift
//  financeTests · v7 引擎 E4：街上的东西
//
//  数字来源：screens.html 的 `ITEMS` 表（22 / 23 屏）、UI-SPEC §3.10 / §4、FIXTURE.md §4。
//

import Testing
import Foundation
import SwiftData
@testable import finance

// 整套标 @MainActor 的原因：`ItemsEngine.consumeArrivals()` 是全进程共用的一份内存队列，而测试宿主就是 App 本身 ——
// 宿主里的 `StreetHome` 听着 `ModelContext.didSave`（任何库的存盘都算，含这里的内存库），在主线程的 `reload()` 里取走这份队列。
// 测试体在别的线程上跑的话，主线程的 reload 能插在「亮满（noteArrivals）」和「取走」之间，测试取到 `[]`
// （探针实测：非主线程上亮满后让出一下 / 发一次 didSave，40 / 40 次取到 `[]`，被取走的 61 次全是 `StreetHome.reload` 在主线程上取的；
//  另一条线程每 5 ms 存一次盘当背景噪声时，这套没标 @MainActor 的「灯串四段」那条跑 200 次有 60 次在 295 行取到 `[]`、
//  「handle 里程碑」那条 200 次有 14 次在 441 行取到 `[]`；标上之后同样的噪声下 200 + 200 + 60 次全过、宿主一次都没抢到。）
// 体内整段在主线程上同步跑完，宿主的 reload 插不进来。⚠️ 体内别加 `await` 或转 run loop 的调用，否则这层保护就没了。
@Suite(.v7Serial) @MainActor
struct ItemsEngineTests {

    private let nov24 = MockupFixture.now   // 2026-11-24 周二 09:41

    // MARK: - 目录

    @Test func catalogHas32ItemsInSixSlots() {
        let c = ItemsEngine.catalog
        #expect(c.count == 32)
        #expect(Set(c.map(\.id)).count == 32)
        #expect(c.allSatisfy { $0.id == $0.iconName })
        #expect(StreetSlot.allCases.map { s in c.filter { $0.slot == s }.count } == [6, 5, 4, 7, 6, 4])
        // kit.js 顶部 `extra` 的 32 个图标名
        let kit: Set<String> = ["lights", "bunting", "snow", "stars", "balloons", "umbrellas", "lampC", "lampG", "lampN",
                                "lampB", "lampH", "bench", "planter", "table", "bike", "postbox", "hydrant", "aboard",
                                "cat", "dog", "pigeon", "rack", "plant", "records", "books", "cake", "clock", "neonOpen",
                                "plaqueE", "plaqueW", "plaqueB", "plaqueN"]
        #expect(Set(c.map(\.iconName)) == kit)
        // 23 屏的组内顺序
        #expect(ItemsEngine.items(in: .sky).map(\.id) == ["lights", "bunting", "snow", "stars", "balloons", "umbrellas"])
        #expect(ItemsEngine.items(in: .lamp).map(\.id) == ["lampC", "lampG", "lampB", "lampN", "lampH"])
        #expect(ItemsEngine.items(in: .groundLeft).map(\.id) == ["bench", "planter", "table", "bike"])
        #expect(ItemsEngine.items(in: .groundRight).map(\.id) == ["postbox", "aboard", "pigeon", "dog", "rack", "cat", "hydrant"])
        #expect(ItemsEngine.items(in: .window).map(\.id) == ["plant", "books", "clock", "cake", "neonOpen", "records"])
        #expect(ItemsEngine.items(in: .plaque).map(\.id) == ["plaqueE", "plaqueW", "plaqueB", "plaqueN"])
    }

    @Test func monthlyCalendarAndMilestones() {
        let c = ItemsEngine.catalog
        #expect(c.compactMap(\.seasonalMonth).sorted() == Array(1...12))
        // 23 屏「一年的月历」：1 星星灯 · 2 挂灯 · 3 花箱 · 4 气球 · 5 伞串 · 6 咖啡桌 · 7 自行车 · 8 彩旗 · 9 黑板牌 · 10 煤气灯 · 11 灯串 · 12 雪花灯
        #expect((1...12).map { ItemsEngine.seasonalItem(month: $0).nameZh }
                == ["星星灯", "挂灯", "花箱", "气球", "伞串", "咖啡桌", "自行车", "彩旗", "黑板牌", "煤气灯", "灯串", "雪花灯"])
        func ladder(_ kind: ItemsEngine.MilestoneKind) -> [String] {
            c.compactMap { item -> (String, Int)? in
                guard let m = item.milestone, m.kind == kind else { return nil }
                return (item.nameZh, m.threshold)
            }.sorted { $0.1 < $1.1 }.map { "\($0.1) \($0.0)" }
        }
        #expect(ladder(.stamps) == ["50 经典路灯", "150 长椅", "300 盆栽", "500 邮筒", "800 霓虹 OPEN", "1200 球形灯",
                                    "1600 唱片", "2000 报刊架", "2800 猫", "3600 消防栓"])
        #expect(ladder(.seals) == ["30 书", "90 挂钟", "180 小蛋糕", "365 鸽子", "600 狗"])
        #expect(ladder(.fullMonths) == ["1 搪瓷牌", "2 霓虹管", "3 木牌", "6 铜牌", "12 霓虹牌"])
        // 静态的「怎么得」与英文名（i18n-en-2.js）
        let lampB = ItemsEngine.item(id: "lampB")!
        #expect(lampB.how(lang: "zh-Hans") == "1,200 章")
        #expect(lampB.how(lang: "en") == "1,200 stamps")
        #expect(lampB.name(lang: "en") == "Globe lamp")
        #expect(ItemsEngine.item(id: "lampN")!.how(lang: "en") == "2 full months")
        #expect(ItemsEngine.item(id: "plaqueE")!.how(lang: "en") == "1 full month")
        #expect(ItemsEngine.item(id: "snow")!.how(lang: "zh-Hans") == "12 月")
        #expect(ItemsEngine.item(id: "snow")!.how(lang: "en") == "Dec")
        #expect(ItemsEngine.item(id: "aboard")!.nameEn == "A-board")
        #expect(ItemsEngine.item(id: "nope") == nil)
        #expect(ItemsEngine.slotName(.groundLeft, lang: "zh-Hans") == "地上 · 左")
        #expect(ItemsEngine.slotSectionTitle(.plaque, lang: "zh-Hans") == "街口的牌子")
        #expect(ItemsEngine.slotSectionTitle(.plaque, lang: "en") == "Street plaque")
        #expect(ItemsEngine.grouped(1318) == "1,318")
        #expect(ItemsEngine.grouped(3600) == "3,600")
        #expect(ItemsEngine.grouped(282) == "282")
    }

    // MARK: - 里程碑（1,318 章 · 86 封 · 1 个满月）

    @Test func fixtureCountsUnlockTheEightMilestoneItems() throws {
        let (container, ctx) = try E4Test.seeded()
        _ = container
        for row in (try ctx.fetch(FetchDescriptor<StreetItemState>())) { ctx.delete(row) }
        try ctx.save()
        _ = ItemsEngine.consumeArrivals()

        let counts = ItemsEngine.counts(context: ctx)
        #expect(counts == ItemsEngine.Counts(stamps: 1318, seals: 86, fullMonths: 1))

        let got = try ItemsEngine.checkMilestones(context: ctx, now: nov24)
        #expect(got.map(\.id) == ["lampC", "bench", "plant", "postbox", "neonOpen", "lampB", "books", "plaqueE"])
        #expect(ItemsEngine.consumeArrivals().map(\.id) == got.map(\.id))
        #expect(try ItemsEngine.checkMilestones(context: ctx, now: nov24).isEmpty)

        // 应季那半（UI-SPEC §4）：彩旗 8 月 / 煤气灯 10 月亮满了，灯串 11 月 2 / 4 挂着，黑板牌 9 月 3 / 4。
        let all = E4Test.states(ctx)
        #expect(all["lights"]?.monthKey == "2026-11")   // checkMilestones 顺手做了月初那一步
        #expect(all["lights"]?.slot == "sky")
        all["lights"]?.litSegments = 2
        E4Test.state(ctx, "bunting", owned: E4Test.date(2026, 8, 31, 23), month: "2026-08", lit: 4,
                     updated: E4Test.date(2026, 8, 31, 23))
        E4Test.state(ctx, "lampG", owned: E4Test.date(2026, 10, 31, 23), month: "2026-10", lit: 4,
                     updated: E4Test.date(2026, 10, 31, 23))
        E4Test.state(ctx, "aboard", month: "2026-09", lit: 3, updated: E4Test.date(2026, 9, 30, 23))
        try ctx.save()

        let have = ItemsEngine.collected(context: ctx, now: nov24)
        #expect(have.have == 11)
        #expect(have.total == 32)
        #expect(E4Test.states(ctx)["lights"]?.ownedAt == nil)   // 2 / 4 还不算拥有，但挂着算进 11
        let next = ItemsEngine.nextMilestone(context: ctx)
        #expect(next?.item.id == "records")
        #expect(next?.remaining == 282)
        #expect(ItemsEngine.stampBars(context: ctx) == 8)
    }

    @Test func fixtureAsSeededMatchesScreen22() throws {
        let (container, ctx) = try E4Test.seeded()
        _ = container
        _ = ItemsEngine.consumeArrivals()
        #expect(try ItemsEngine.checkMilestones(context: ctx, now: nov24).isEmpty)
        #expect(ItemsEngine.collected(context: ctx, now: nov24).have == 11)

        let hung = ItemsEngine.hanging(context: ctx, now: nov24)
        #expect(hung[.sky]?.id == "lights")
        #expect(hung[.lamp]?.id == "lampG")
        #expect(hung[.groundLeft]?.id == "bench")
        #expect(hung[.groundRight]?.id == "postbox")
        #expect(hung[.window]?.id == "plant")
        #expect(hung[.plaque]?.id == "plaqueE")

        let slots = ItemsEngine.hungSlots(context: ctx, now: nov24)
        #expect(slots.map { $0.label(lang: "zh-Hans") } == ["灯串 2 / 4", "煤气灯", "长椅", "邮筒", "盆栽", "搪瓷牌"])
        #expect(slots.map { $0.label(lang: "en") } == ["Lights 2 / 4", "Gas lamp", "Bench", "Postbox", "Plant", "Enamel plaque"])

        let lights = ItemsEngine.seasonal(monthKey: "2026-11", context: ctx)
        #expect(lights.item.id == "lights")
        #expect(lights.lit == 2)
        #expect(ItemsEngine.seasonal(monthKey: "2026-09", context: ctx).lit == 3)
        #expect(ItemsEngine.seasonal(monthKey: "2026-08", context: ctx).lit == 4)
        #expect(ItemsEngine.seasonal(monthKey: "2026-12", context: ctx).item.id == "snow")
        #expect(ItemsEngine.seasonal(monthKey: "2026-12", context: ctx).lit == 0)
    }

    @Test func catalogTilesReadLikeScreen22() throws {
        let (container, ctx) = try E4Test.seeded()
        _ = container
        let tiles = ItemsEngine.tiles(context: ctx, now: nov24)
        let byID = Dictionary(uniqueKeysWithValues: tiles.map { ($0.id, $0) })
        // 22 屏 `ITEMS` 表的 st / how 逐格（中文）与 i18n-en-2.js（英文）
        let expected: [(String, ItemsEngine.Tile.State, String, String)] = [
            ("lights", .hung, "11 月 · 2 / 4 · 挂着", "Nov · 2 / 4 · up"),
            ("bunting", .have, "8 月 · 亮满了", "Aug · fully lit"),
            ("snow", .lock, "12 月", "Dec"),
            ("stars", .lock, "1 月", "Jan"),
            ("balloons", .lock, "4 月", "Apr"),
            ("umbrellas", .lock, "5 月", "May"),
            ("lampC", .have, "50 章", "50 stamps"),
            ("lampG", .hung, "10 月 · 挂着", "Oct · up"),
            ("lampB", .have, "1,200 章", "1,200 stamps"),
            ("lampN", .lock, "2 个满月", "2 full months"),
            ("lampH", .lock, "2 月", "Feb"),
            ("bench", .hung, "150 章 · 挂着", "150 stamps · up"),
            ("planter", .lock, "3 月", "Mar"),
            ("table", .lock, "6 月", "Jun"),
            ("bike", .lock, "7 月", "Jul"),
            ("postbox", .hung, "500 章 · 挂着", "500 stamps · up"),
            ("aboard", .lock, "9 月 · 3 / 4 · 明年再来", "Sep · 3 / 4 · next year"),
            ("pigeon", .lock, "365 封", "365 seals"),
            ("dog", .lock, "600 封", "600 seals"),
            ("rack", .lock, "2,000 章", "2,000 stamps"),
            ("cat", .lock, "2,800 章", "2,800 stamps"),
            ("hydrant", .lock, "3,600 章", "3,600 stamps"),
            ("plant", .hung, "300 章 · 挂着", "300 stamps · up"),
            ("books", .have, "30 封", "30 seals"),
            ("clock", .lock, "90 封 · 还差 4", "90 seals · 4 to go"),
            ("cake", .lock, "180 封", "180 seals"),
            ("neonOpen", .have, "800 章", "800 stamps"),
            ("records", .lock, "1,600 章 · 还差 282", "1,600 stamps · 282 to go"),
            ("plaqueE", .hung, "1 个满月 · 挂着", "1 full month · up"),
            ("plaqueW", .lock, "3 个满月", "3 full months"),
            ("plaqueB", .lock, "6 个满月", "6 full months"),
            ("plaqueN", .lock, "12 个满月", "12 full months"),
        ]
        #expect(tiles.map(\.id) == expected.map(\.0))
        for (id, state, zh, en) in expected {
            let tile = byID[id]
            if tile?.state != state || tile?.how(lang: "zh-Hans") != zh || tile?.how(lang: "en") != en {
                Issue.record("tile \(id): \(String(describing: tile?.state)) \(tile?.howZh ?? "-") / \(tile?.howEn ?? "-")")
            }
        }
        // 每一节的「n / m」：天上 2 / 6 · 路灯 3 / 5 · 地上左 1 / 4 · 地上右 1 / 7 · 橱窗 3 / 6 · 牌子 1 / 4
        let sections = StreetSlot.allCases.map { ItemsEngine.sectionCount($0, tiles: tiles) }
        #expect(sections.map(\.have) == [2, 3, 1, 1, 3, 1])
        #expect(sections.map(\.total) == [6, 5, 4, 7, 6, 4])
    }

    @Test func milestonesCountOnlyLiveAwardsAndStick() throws {
        let (container, ctx) = try E4Test.store()
        _ = container
        _ = ItemsEngine.consumeArrivals()
        let at = E4Test.date(2026, 11, 2)
        E4Test.awards(ctx, .stamp, 49, at: at)
        E4Test.awards(ctx, .stamp, 5, at: at, revoked: true)
        try ctx.save()
        #expect(try ItemsEngine.checkMilestones(context: ctx, now: at).isEmpty)

        E4Test.awards(ctx, .noteStamp, 1, at: at)            // 写一句的章也算章
        E4Test.awards(ctx, .seal, 30, at: at)
        E4Test.awards(ctx, .monthFull, 1, at: at, revoked: true)
        try ctx.save()
        #expect(try ItemsEngine.checkMilestones(context: ctx, now: at).map(\.id) == ["lampC", "books"])

        E4Test.awards(ctx, .monthFull, 1, at: at)
        try ctx.save()
        #expect(try ItemsEngine.checkMilestones(context: ctx, now: at).map(\.id) == ["plaqueE"])

        // 拥有是粘的：章掉回门槛以下也不收回
        let stamps = (try ctx.fetch(FetchDescriptor<Award>())).filter { $0.kind == AwardKind.stamp.rawValue && $0.revokedAt == nil }
        for a in stamps.prefix(10) { a.revokedAt = at }
        try ctx.save()
        #expect(try ItemsEngine.checkMilestones(context: ctx, now: at).isEmpty)
        #expect(E4Test.states(ctx)["lampC"]?.ownedAt != nil)
        // 不自动挂：掌柜问「经典路灯到了，挂上？」
        #expect(ItemsEngine.hanging(context: ctx, now: at)[.lamp] == nil)
    }

    @Test func nextMilestoneAndBars() {
        typealias C = ItemsEngine.Counts
        #expect(ItemsEngine.stampBars(counts: C(stamps: 0, seals: 0, fullMonths: 0)) == 0)
        #expect(ItemsEngine.nextMilestone(kind: .stamps, counts: C(stamps: 0, seals: 0, fullMonths: 0))?.item.id == "lampC")
        #expect(ItemsEngine.stampBars(counts: C(stamps: 1318, seals: 86, fullMonths: 1)) == 8)
        #expect(ItemsEngine.stampBars(counts: C(stamps: 1323, seals: 86, fullMonths: 1)) == 8)   // 03 屏
        #expect(ItemsEngine.nextMilestone(kind: .seals, counts: C(stamps: 1318, seals: 86, fullMonths: 1))?.item.id == "clock")
        #expect(ItemsEngine.nextMilestone(kind: .seals, counts: C(stamps: 1318, seals: 86, fullMonths: 1))?.remaining == 4)
        #expect(ItemsEngine.nextMilestone(kind: .fullMonths, counts: C(stamps: 0, seals: 0, fullMonths: 1))?.item.id == "lampN")
        #expect(ItemsEngine.nextMilestone(kind: .stamps, counts: C(stamps: 3600, seals: 0, fullMonths: 0)) == nil)
        #expect(ItemsEngine.stampBars(counts: C(stamps: 3600, seals: 0, fullMonths: 0)) == 10)
    }

    // MARK: - 应季：换月、四段满才拥有

    @Test func newMonthHangsTheNewItemAndFourSegmentsOwnIt() throws {
        let (container, ctx) = try E4Test.store()
        _ = container
        _ = ItemsEngine.consumeArrivals()
        let nov2 = E4Test.date(2026, 11, 2, 9)
        #expect(try ItemsEngine.rolloverIfNeeded(context: ctx, now: nov2))
        #expect(try ItemsEngine.rolloverIfNeeded(context: ctx, now: nov2) == false)   // 幂等
        var lights = E4Test.states(ctx)["lights"]
        #expect(lights?.monthKey == "2026-11")
        #expect(lights?.litSegments == 0)
        #expect(lights?.slot == "sky")
        #expect(ItemsEngine.hanging(context: ctx, now: nov2)[.sky]?.id == "lights")
        #expect(ItemsEngine.collected(context: ctx, now: nov2).have == 1)

        try ItemsEngine.lightSegment(monthKey: "2026-11", context: ctx, now: E4Test.date(2026, 11, 8, 22))
        try ItemsEngine.lightSegment(monthKey: "2026-11", context: ctx, now: E4Test.date(2026, 11, 15, 22))
        lights = E4Test.states(ctx)["lights"]
        #expect(lights?.litSegments == 2)
        #expect(lights?.ownedAt == nil)
        let records = E4Test.records(ctx)
        #expect(records.map(\.titleZh) == ["灯串亮了第 1 段", "灯串亮了第 2 段"])
        #expect(records.map(\.titleEn) == ["Lights: part 1 lit", "Lights: part 2 lit"])
        #expect(records.allSatisfy { $0.kind == ChangeKind.hangItem.rawValue && $0.actor == ChangeActor.auto.rawValue && !$0.undoable })

        // 12 月 1 日：天上换成雪花灯（素的），灯串 2 / 4 不算得到，明年再来
        let dec1 = E4Test.date(2026, 12, 1, 8)
        #expect(try ItemsEngine.rolloverIfNeeded(context: ctx, now: dec1))
        let all = E4Test.states(ctx)
        #expect(all["snow"]?.monthKey == "2026-12")
        #expect(all["snow"]?.litSegments == 0)
        #expect(all["snow"]?.slot == "sky")
        #expect(all["lights"]?.slot == nil)
        #expect(all["lights"]?.ownedAt == nil)
        #expect(ItemsEngine.hanging(context: ctx, now: dec1)[.sky]?.id == "snow")
        #expect(ItemsEngine.seasonal(monthKey: "2026-11", context: ctx).lit == 2)
        let lightsTile = ItemsEngine.tiles(context: ctx, now: dec1).first { $0.id == "lights" }
        #expect(lightsTile?.state == .lock)
        #expect(lightsTile?.how(lang: "zh-Hans") == "11 月 · 2 / 4 · 明年再来")
        let snowTile = ItemsEngine.tiles(context: ctx, now: dec1).first { $0.id == "snow" }
        #expect(snowTile?.how(lang: "zh-Hans") == "12 月 · 0 / 4 · 挂着")

        // 四段：第 4 段亮起那一刻才拥有；再亮不加、不多记回执
        for day in [6, 13, 20] {
            try ItemsEngine.lightSegment(monthKey: "2026-12", context: ctx, now: E4Test.date(2026, 12, day, 22))
            #expect(E4Test.states(ctx)["snow"]?.ownedAt == nil)
        }
        let fourth = E4Test.date(2026, 12, 27, 22)
        try ItemsEngine.lightSegment(monthKey: "2026-12", context: ctx, now: fourth)
        #expect(E4Test.states(ctx)["snow"]?.litSegments == 4)
        #expect(E4Test.states(ctx)["snow"]?.ownedAt == fourth)
        let before = E4Test.records(ctx).count
        try ItemsEngine.lightSegment(monthKey: "2026-12", context: ctx, now: E4Test.date(2026, 12, 31, 22))
        #expect(E4Test.states(ctx)["snow"]?.litSegments == 4)
        #expect(E4Test.records(ctx).count == before)
        #expect(ItemsEngine.consumeArrivals().map(\.id) == ["snow"])
        try ItemsEngine.rolloverIfNeeded(context: ctx, now: E4Test.date(2027, 1, 2))   // 1 月：星星灯上天，雪花灯卸下
        let snowDone = ItemsEngine.tiles(context: ctx, now: E4Test.date(2027, 1, 2)).first { $0.id == "snow" }
        #expect(snowDone?.state == .have)
        #expect(snowDone?.how(lang: "zh-Hans") == "12 月 · 亮满了")
    }

    @Test func ownedSeasonalNextYearKeepsItsSpot() throws {
        let (container, ctx) = try E4Test.store()
        _ = container
        let past = E4Test.date(2026, 10, 31, 23)
        E4Test.state(ctx, "lampG", owned: past, month: "2026-10", lit: 4, slot: .lamp, updated: past)
        E4Test.state(ctx, "lights", owned: E4Test.date(2026, 11, 29), month: "2026-11", lit: 4,
                     updated: E4Test.date(2026, 11, 29))
        E4Test.state(ctx, "bunting", owned: E4Test.date(2026, 8, 30), month: "2026-08", lit: 4, slot: .sky,
                     updated: E4Test.date(2026, 9, 2))
        try ctx.save()
        // 2027 年 10 月：煤气灯去年就有了 —— 不从路灯位置摘走，段数记满
        let oct = E4Test.date(2027, 10, 1, 9)
        try ItemsEngine.rolloverIfNeeded(context: ctx, now: oct)
        #expect(E4Test.states(ctx)["lampG"]?.slot == "lamp")
        #expect(E4Test.states(ctx)["lampG"]?.monthKey == "2027-10")
        #expect(E4Test.states(ctx)["lampG"]?.litSegments == 4)
        #expect(E4Test.states(ctx)["bunting"]?.slot == "sky")
        // 2027 年 11 月：灯串属于天上那组 → 挂上天，彩旗卸下
        let nov = E4Test.date(2027, 11, 1, 9)
        try ItemsEngine.rolloverIfNeeded(context: ctx, now: nov)
        #expect(E4Test.states(ctx)["lights"]?.slot == "sky")
        #expect(E4Test.states(ctx)["bunting"]?.slot == nil)
        #expect(ItemsEngine.seasonal(monthKey: "2027-11", context: ctx).lit == 4)
    }

    // MARK: - 挂 / 卸

    @Test func hangSwapsTheSlotAndUndoesWithItsReceipt() throws {
        let (container, ctx) = try E4Test.seeded()
        _ = container
        var seen = E4Test.recordIDs(ctx)
        try ItemsEngine.hang(itemID: "lampB", context: ctx, now: nov24)
        #expect(ItemsEngine.hanging(context: ctx, now: nov24)[.lamp]?.id == "lampB")
        #expect(E4Test.states(ctx)["lampG"]?.slot == nil)
        let fresh = E4Test.newRecords(ctx, since: seen)
        #expect(fresh.count == 1)
        let record = try #require(fresh.first)
        #expect(record.kind == ChangeKind.hangItem.rawValue)
        #expect(record.actor == ChangeActor.me.rawValue)
        #expect(record.undoable)
        #expect(record.titleZh == "挂上球形灯 · 路灯")
        #expect(record.titleEn == "Hung Globe lamp · Lamps")
        let plan = try #require(record.undoPlan)
        #expect(plan.ops.count == 2)
        try E4Test.replay(plan, ctx)
        #expect(ItemsEngine.hanging(context: ctx, now: nov24)[.lamp]?.id == "lampG")
        #expect(E4Test.states(ctx)["lampB"]?.slot == nil)

        // 已经挂着 = 什么都不做
        let count = E4Test.records(ctx).count
        try ItemsEngine.hang(itemID: "lampG", context: ctx, now: nov24)
        #expect(E4Test.records(ctx).count == count)

        // 还没有的不能挂；不认识的 id 报错
        #expect(throws: ItemsEngine.ItemsError.notOwned("snow")) {
            try ItemsEngine.hang(itemID: "snow", context: ctx, now: nov24)
        }
        #expect(throws: ItemsEngine.ItemsError.unknownItem("nope")) {
            try ItemsEngine.hang(itemID: "nope", context: ctx, now: nov24)
        }

        // 11 月挂 8 月的彩旗也行（UI-SPEC §3.10 第 4 点）；灯串卸下，再挂回去
        try ItemsEngine.hang(itemID: "bunting", context: ctx, now: nov24)
        #expect(ItemsEngine.hanging(context: ctx, now: nov24)[.sky]?.id == "bunting")
        #expect(E4Test.states(ctx)["lights"]?.slot == nil)
        try ItemsEngine.hang(itemID: "lights", context: ctx, now: nov24)
        #expect(ItemsEngine.hanging(context: ctx, now: nov24)[.sky]?.id == "lights")
        #expect(E4Test.states(ctx)["bunting"]?.slot == nil)

        // 卸：路灯空着；天上卸了回到这个月那件
        try ItemsEngine.unhang(slot: .lamp, context: ctx, now: nov24)
        #expect(ItemsEngine.hanging(context: ctx, now: nov24)[.lamp] == nil)
        seen = E4Test.recordIDs(ctx)
        try ItemsEngine.unhang(slot: .sky, context: ctx, now: nov24)
        #expect(E4Test.states(ctx)["lights"]?.slot == nil)
        #expect(ItemsEngine.hanging(context: ctx, now: nov24)[.sky]?.id == "lights")
        let unhang = try #require(E4Test.newRecords(ctx, since: seen).first)
        #expect(unhang.titleZh == "取下灯串 · 天上")
        #expect(unhang.undoable)
    }

    @Test func thisMonthsItemHangsBackWithoutBeingOwned() throws {
        let (container, ctx) = try E4Test.store()
        _ = container
        let nov10 = E4Test.date(2026, 11, 10)
        try ItemsEngine.rolloverIfNeeded(context: ctx, now: nov10)
        E4Test.state(ctx, "bunting", owned: E4Test.date(2026, 8, 30), month: "2026-08", lit: 4,
                     updated: E4Test.date(2026, 8, 30))
        try ctx.save()
        try ItemsEngine.hang(itemID: "bunting", context: ctx, now: nov10)
        #expect(ItemsEngine.hanging(context: ctx, now: nov10)[.sky]?.id == "bunting")
        #expect(ItemsEngine.collected(context: ctx, now: nov10).have == 1)   // 灯串没挂、没拥有 → 不算
        try ItemsEngine.hang(itemID: "lights", context: ctx, now: nov10)       // 没拥有，但它是这个月那件
        #expect(ItemsEngine.hanging(context: ctx, now: nov10)[.sky]?.id == "lights")
        #expect(E4Test.states(ctx)["bunting"]?.slot == nil)
        #expect(ItemsEngine.collected(context: ctx, now: nov10).have == 2)
        #expect(throws: ItemsEngine.ItemsError.notOwned("snow")) {
            try ItemsEngine.hang(itemID: "snow", context: ctx, now: nov10)
        }
    }

    @Test func hangDefaultsPutsLatestItemsUp() throws {
        let (container, ctx) = try E4Test.seeded()
        _ = container
        let seen = E4Test.recordIDs(ctx)
        try ItemsEngine.hangDefaults(context: ctx, now: nov24)
        let hung = ItemsEngine.hanging(context: ctx, now: nov24)
        #expect(hung[.sky]?.id == "lights")
        #expect(hung[.lamp]?.id == "lampB")         // 11.14 拿到，比煤气灯（10.31）新
        #expect(hung[.window]?.id == "neonOpen")    // 9.30，比盆栽（8.27）、书（9.22）新
        #expect(hung[.groundLeft]?.id == "bench")
        #expect(hung[.groundRight]?.id == "postbox")
        #expect(hung[.plaque]?.id == "plaqueE")
        let record = try #require(E4Test.newRecords(ctx, since: seen).first)
        #expect(record.titleZh == "街上的东西挂回默认")
        try E4Test.replay(try #require(record.undoPlan), ctx)
        let back = ItemsEngine.hanging(context: ctx, now: nov24)
        #expect(back[.lamp]?.id == "lampG")
        #expect(back[.window]?.id == "plant")
        // 已经是默认的样子再按一次：不记回执
        try ItemsEngine.hangDefaults(context: ctx, now: nov24)
        let n = E4Test.records(ctx).count
        try ItemsEngine.hangDefaults(context: ctx, now: nov24)
        #expect(E4Test.records(ctx).count == n)
    }

    // MARK: - 事件

    @Test func handleChecksMilestonesOnAwardEvents() throws {
        let (container, ctx) = try E4Test.store()
        _ = container
        _ = ItemsEngine.consumeArrivals()
        let at = E4Test.date(2026, 11, 3)
        E4Test.awards(ctx, .stamp, 50, at: at)
        try ctx.save()
        ItemsEngine.handle(.powerChanged, context: ctx, now: at)
        #expect(E4Test.states(ctx)["lampC"] == nil)
        ItemsEngine.handle(.awardsChanged, context: ctx, now: at)
        #expect(E4Test.states(ctx)["lampC"]?.ownedAt == at)
        #expect(ItemsEngine.consumeArrivals().map(\.id) == ["lampC"])
        #expect(ItemsEngine.consumeArrivals().isEmpty)
    }
}
