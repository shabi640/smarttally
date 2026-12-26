//
//  BoardScreensTests.swift
//  financeTests · v7 屏幕组 U3：09 告示 · 22 街上的东西 —— 屏幕的数据面（`BoardScreenModel` / `ItemsScreenModel`）
//
//  数字与文案来源：screens.html `09-board` / `22-items`（`ITEMS` `HUNG` 两张表）、i18n-en-1.js「09 告示」、
//  i18n-en-2.js「22 街上的东西」、FIXTURE.md §4（W48 三张周题、有了 11 / 32、挂着的六件）。
//  现在一律显式传（夹具那一刻 2026-11-24 周二 09:41）；告示的环境不碰 StreetSettings（两个周标记给空闭包）。
//  ⛔ 不调任何 `install()`（处理器是进程级的）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial)
struct BoardScreensTests {

    private let nov24 = MockupFixture.now   // 2026-11-24 周二 09:41（W48）

    // MARK: - 小工具

    /// 稿图数据集的内存库。⚠️ 调用方要拿住 container。
    private func seeded(lang: String = "zh-Hans") throws -> (ModelContainer, ModelContext) {
        let container = try SharedModelContainer.makeInMemoryContainer()
        let ctx = ModelContext(container)
        try MockupFixture.seed(into: ctx, lang: lang)
        return (container, ctx)
    }

    /// 告示的环境：只有现在 / 结账日 / 周一换告示这三样被 `posters` 读到；标记与模型都给空的。
    private func env(_ now: Date, billingDay: Int = 1) -> BulletinEngine.Env {
        BulletinEngine.Env(now: now, billingDay: billingDay, weeklyRefreshOn: true, lang: "zh-Hans",
                           readLastWeekKey: { nil }, writeLastWeekKey: { _ in },
                           readAIWeekKey: { nil }, writeAIWeekKey: { _ in },
                           modelAvailable: { false }, phrase: { _, _ in nil })
    }

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date {
        var c = DateComponents()
        c.year = y; c.month = m; c.day = d; c.hour = h
        return StreetClock.calendar.date(from: c)!
    }

    private func ids(_ c: [ItemsScreenModel.Candidate]) -> [String] { c.map { $0.itemID ?? "none" } }

    // MARK: - 09 告示

    @Test func board09ReadsLikeTheMockupInChinese() throws {
        let (container, ctx) = try seeded()
        _ = container
        try MockupFixture.seedPowerPlan(context: ctx)
        let m = BoardScreenModel.make(context: ctx, env: env(nov24), lang: "zh-Hans")

        // 页眉：CH·02 告示 + 小字 + 右边 1,318 章、十根小柱亮 8 根（09 屏 `stamps('1,318', 8)`）
        #expect(m.title == "告示")
        #expect(m.stamps == "1,318")
        #expect(m.bars == 8)
        // 稿图印「本周还剩 4 天」；E4 按周二算到周日是 5 天（E4-NOTES ③-7），屏上跟引擎
        #expect(m.subtitle == "本周还剩 5 天 · 周一换新一批")

        // hd 行（左 / 右）
        #expect(m.posters.map(\.when) == ["今日", "今日", "本月", "本周", "本周", "本周"])
        #expect(m.posters.map(\.status) == ["DONE", "OPEN", "OPEN", "OPEN", "OPEN", "掌柜出题"])
        // 题目与说明
        #expect(m.posters.map(\.title) == ["记今天的小票", "收摊", "守住本月电力", "七天都收摊", "给 10 张小票写一句",
                                           "补上没写店名的 3 张"])
        #expect(m.posters.map(\.sub) == ["3 张 · 记了就算，花多少不管", "22:00–24:00 打日结单 · 没花钱也收",
                                         "剩 £318 · 11.30 结算 · 设了电力才有这题", "5 / 7 · 补收的也算 · 周日结算",
                                         "6 / 10 · 写了一句的小票以后好找", "1 / 3 · 上周有 3 张小票只有金额，所以出这题"])
        // 底行（左奖励 / 右）；AI 题的奖励句是总控 11-09 订正后的事实句（稿图写「+3 章」，补店名不盖章）
        #expect(m.posters.map(\.reward) == ["+3 章 · 已盖", "+1 封", "奖：月结单盖「守」章", "奖：灯串亮第 3 段", "每张 +1 章",
                                            "写清楚了 · 不扣不加"])
        #expect(m.posters.map(\.prize) == [nil, "到 24:00", "只在月结单上", "11 月 · 2 / 4", "1,600 章 → 唱片", "还差 282 章"])
        // 进度条：稿图 pct 100 / 无 / 80 / 71 / 60 / 33
        #expect(m.posters.map { $0.pct.map { Int($0.rounded()) } } == [100, nil, 80, 71, 60, 33])
        #expect(m.posters.map(\.done) == [true, false, false, false, false, false])
        #expect(m.posters.map(\.ai) == [false, false, false, false, false, true])
        // 只有入表的三张撕得掉
        #expect(m.posters.map(\.canTear) == [false, false, false, true, true, true])
        // 板底一行：09 屏源码那段
        #expect(m.note == BulletinEngine.boardNote(lang: "zh-Hans"))
        #expect(m.note.hasPrefix("告示只关于记账，和你自己定的电力。"))
    }

    @Test func board09ReadsLikeTheMockupInEnglish() throws {
        let (container, ctx) = try seeded(lang: "en")
        _ = container
        try MockupFixture.seedPowerPlan(context: ctx)
        let m = BoardScreenModel.make(context: ctx, env: env(nov24), lang: "en")

        #expect(m.title == "Board")
        #expect(m.stamps == "1,318")
        #expect(m.bars == 8)
        #expect(m.subtitle == "5 days left this week · new batch Monday")
        #expect(m.posters.map(\.when) == ["TODAY", "TODAY", "MONTH", "WEEK", "WEEK", "WEEK"])
        #expect(m.posters.map(\.status) == ["DONE", "OPEN", "OPEN", "OPEN", "OPEN", "KEEPER'S PICK"])
        #expect(m.posters.map(\.title) == ["Log today's receipts", "Close up", "Hold this month's power",
                                           "Close up all seven days", "Add a note to 10 receipts",
                                           "Add the place to 3 receipts"])
        #expect(m.posters.map(\.sub) == ["3 so far · logging counts, spending doesn't",
                                         "22:00–24:00: day close · even on a no-spend day",
                                         "£318 left · settles 11.30 · only if you set power",
                                         "5 / 7 · late closes count · settles Sunday",
                                         "6 / 10 · receipts with notes are easier to find",
                                         "1 / 3 · last week 3 receipts had only an amount, hence this one"])
        #expect(m.posters.map(\.reward) == ["+3 stamps · done", "+1 seal", "Prize: HELD seal", "Prize: lights, part 3",
                                            "+1 stamp each", "Books clear · nothing added or taken"])
        #expect(m.posters.map(\.prize) == [nil, "until 24:00", "on the statement", "Nov · 2 / 4",
                                           "1,600 stamps → Records", "282 stamps to go"])
        #expect(m.note.hasPrefix("The board is only about logging, plus the power you set yourself."))
        // 英文一律直引号（UI-SPEC §12.1）
        let all = m.posters.flatMap { [$0.title, $0.sub, $0.reward, $0.prize ?? ""] } + [m.note, m.subtitle]
        #expect(all.allSatisfy { !$0.contains("’") && !$0.contains("“") && !$0.contains("”") })
    }

    @Test func boardWithoutPowerHasNoPowerPoster() throws {
        let (container, ctx) = try seeded()
        _ = container
        // 基础数据集是看看派（没种电力）：板上没有「守住本月电力」，别的照旧
        let m = BoardScreenModel.make(context: ctx, env: env(nov24), lang: "zh-Hans")
        #expect(m.posters.map(\.templateKey) == ["todayLog", "todayClose", "closeAllWeek", "noteReceipts", "ai"])
        #expect(m.posters.map(\.when) == ["今日", "今日", "本周", "本周", "本周"])
        #expect(m.posters.contains { $0.title == "守住本月电力" } == false)
    }

    @Test func tearingAPosterRemovesOnlyThatOneAndCostsNoStamps() throws {
        let (container, ctx) = try seeded()
        _ = container
        try MockupFixture.seedPowerPlan(context: ctx)
        let before = BoardScreenModel.make(context: ctx, env: env(nov24), lang: "zh-Hans")
        let note = try #require(before.posters.first { $0.templateKey == "noteReceipts" })
        let id = try #require(note.taskID)

        // 确认那一句
        #expect(BoardScreenModel.tearTitle(note, lang: "zh-Hans") == "撕掉「给 10 张小票写一句」？")
        let noteEn = try #require(BoardScreenModel.make(context: ctx, env: env(nov24), lang: "en").posters
            .first { $0.templateKey == "noteReceipts" })
        #expect(BoardScreenModel.tearTitle(noteEn, lang: "en") == "Tear off \"Add a note to 10 receipts\"?")
        #expect(BoardScreenModel.tearMessage(lang: "zh-Hans") == "不扣章；这周不会再贴回来。")
        #expect(BoardScreenModel.tearMessage(lang: "en") == "No stamps lost; it won't come back this week.")

        try BulletinEngine.tear(taskID: id, context: ctx)
        let after = BoardScreenModel.make(context: ctx, env: env(nov24), lang: "zh-Hans")
        #expect(after.posters.map(\.templateKey) == ["todayLog", "todayClose", "holdPower", "closeAllWeek", "ai"])
        #expect(after.stamps == "1,318")   // 不扣章
        #expect(after.bars == before.bars)
        // 现算的三张没有那一行，撕不掉
        #expect(after.posters.filter { !$0.canTear }.map(\.templateKey) == ["todayLog", "todayClose", "holdPower"])
    }

    // MARK: - 22 街上的东西

    @Test func items22HungSlotsReadLikeTheMockup() throws {
        let (container, ctx) = try seeded()
        _ = container
        let zh = ItemsScreenModel.make(context: ctx, now: nov24, lang: "zh-Hans")
        let en = ItemsScreenModel.make(context: ctx, now: nov24, lang: "en")

        // 22 屏 `HUNG`：天上 灯串 2 / 4 · 路灯 煤气灯 · 地上 · 左 长椅 · 地上 · 右 邮筒 · 橱窗 盆栽 · 牌子 搪瓷牌
        #expect(zh.slots.map(\.slot) == StreetSlot.allCases)
        #expect(zh.slots.map(\.tile.icon) == ["lights", "lampG", "bench", "postbox", "plant", "plaqueE"])
        #expect(zh.slots.map(\.tile.name) == ["天上", "路灯", "地上 · 左", "地上 · 右", "橱窗", "牌子"])
        #expect(zh.slots.map(\.tile.how) == ["灯串 2 / 4", "煤气灯", "长椅", "邮筒", "盆栽", "搪瓷牌"])
        #expect(zh.slots.allSatisfy { $0.tile.state == .on })
        #expect(en.slots.map(\.tile.name) == ["Sky", "Lamps", "Ground · left", "Ground · right", "Window", "Plaque"])
        #expect(en.slots.map(\.tile.how) == ["Lights 2 / 4", "Gas lamp", "Bench", "Postbox", "Plant", "Enamel plaque"])

        #expect(ItemsScreenModel.slotsRight(lang: "zh-Hans") == "6 个位置 · 点一个换")
        #expect(ItemsScreenModel.slotsRight(lang: "en") == "6 spots · tap to swap")
        // 有了 11 / 32（FIXTURE.md §4；灯串 2 / 4 挂着等亮也算）
        #expect(zh.have == 11)
        #expect(zh.total == 32)

        // RULES 纸条
        let rulesZh = ItemsScreenModel.rules(lang: "zh-Hans")
        #expect(rulesZh.text.hasPrefix("位置就这 6 个，不会越堆越多。天上每个月一件应季的"))
        #expect(rulesZh.bold == "天上")
        let rulesEn = ItemsScreenModel.rules(lang: "en")
        #expect(rulesEn.text.hasPrefix("Just 6 spots, so nothing piles up. The sky item changes monthly"))
        #expect(rulesEn.bold == "sky item")
        #expect(rulesEn.text.contains("Anything you've earned can go back up any time."))
    }

    @Test func items22SectionsCountsAndEveryTileByState() throws {
        let (container, ctx) = try seeded()
        _ = container
        let zh = ItemsScreenModel.make(context: ctx, now: nov24, lang: "zh-Hans")
        let en = ItemsScreenModel.make(context: ctx, now: nov24, lang: "en")

        // 六个位置各几件：6 / 5 / 4 / 7 / 6 / 4；有了的：2 / 3 / 1 / 1 / 3 / 1
        #expect(zh.sections.map(\.total) == [6, 5, 4, 7, 6, 4])
        #expect(zh.sections.map(\.have) == [2, 3, 1, 1, 3, 1])
        #expect(zh.sections.map(\.cells.count) == [6, 5, 4, 7, 6, 4])
        #expect(zh.sections.map(\.title) == ["天上", "路灯", "地上 · 左", "地上 · 右", "橱窗", "街口的牌子"])
        #expect(zh.sections.map(\.right) == ["2 / 6 · 一个月一件应季的，分四周点亮；亮满才进目录", "3 / 5 · 两盏，样式换着来",
                                             "1 / 4 · 店门口左边一样", "1 / 7 · 路边一样", "3 / 6 · 每家店的橱窗里摆一样",
                                             "1 / 4 · 写着开张多少天、多少张小票、收摊多少天"])
        #expect(en.sections.map(\.title) == ["Sky", "Lamps", "Ground · left", "Ground · right", "Window", "Street plaque"])
        #expect(en.sections.map(\.right) == ["2 / 6 · one a month, lit weekly; full = catalog",
                                             "3 / 5 · two lamps, swap the style", "1 / 4 · one thing left of the door",
                                             "1 / 7 · one thing by the kerb", "3 / 6 · one thing in every window",
                                             "1 / 4 · days open, receipts, days closed"])

        // 32 格逐格：图标、名字、三态（挂着 on / 有了 have / 还没有 lock）、怎么得（22 屏 `ITEMS` + i18n-en-2.js）
        struct Row {
            let id: String, zh: String, en: String
            let state: STItemTile.State
            let howZh: String, howEn: String
        }
        let rows: [Row] = [
            Row(id: "lights", zh: "灯串", en: "Lights", state: .on, howZh: "11 月 · 2 / 4 · 挂着", howEn: "Nov · 2 / 4 · up"),
            Row(id: "bunting", zh: "彩旗", en: "Bunting", state: .have, howZh: "8 月 · 亮满了", howEn: "Aug · fully lit"),
            Row(id: "snow", zh: "雪花灯", en: "Snowflakes", state: .lock, howZh: "12 月", howEn: "Dec"),
            Row(id: "stars", zh: "星星灯", en: "Star lights", state: .lock, howZh: "1 月", howEn: "Jan"),
            Row(id: "balloons", zh: "气球", en: "Balloons", state: .lock, howZh: "4 月", howEn: "Apr"),
            Row(id: "umbrellas", zh: "伞串", en: "Umbrellas", state: .lock, howZh: "5 月", howEn: "May"),
            Row(id: "lampC", zh: "经典路灯", en: "Classic lamp", state: .have, howZh: "50 章", howEn: "50 stamps"),
            Row(id: "lampG", zh: "煤气灯", en: "Gas lamp", state: .on, howZh: "10 月 · 挂着", howEn: "Oct · up"),
            Row(id: "lampB", zh: "球形灯", en: "Globe lamp", state: .have, howZh: "1,200 章", howEn: "1,200 stamps"),
            Row(id: "lampN", zh: "霓虹管", en: "Neon tube", state: .lock, howZh: "2 个满月", howEn: "2 full months"),
            Row(id: "lampH", zh: "挂灯", en: "Hanging lamp", state: .lock, howZh: "2 月", howEn: "Feb"),
            Row(id: "bench", zh: "长椅", en: "Bench", state: .on, howZh: "150 章 · 挂着", howEn: "150 stamps · up"),
            Row(id: "planter", zh: "花箱", en: "Planter", state: .lock, howZh: "3 月", howEn: "Mar"),
            Row(id: "table", zh: "咖啡桌", en: "Café table", state: .lock, howZh: "6 月", howEn: "Jun"),
            Row(id: "bike", zh: "自行车", en: "Bicycle", state: .lock, howZh: "7 月", howEn: "Jul"),
            Row(id: "postbox", zh: "邮筒", en: "Postbox", state: .on, howZh: "500 章 · 挂着", howEn: "500 stamps · up"),
            Row(id: "aboard", zh: "黑板牌", en: "A-board", state: .lock, howZh: "9 月 · 3 / 4 · 明年再来",
                howEn: "Sep · 3 / 4 · next year"),
            Row(id: "pigeon", zh: "鸽子", en: "Pigeon", state: .lock, howZh: "365 封", howEn: "365 seals"),
            Row(id: "dog", zh: "狗", en: "Dog", state: .lock, howZh: "600 封", howEn: "600 seals"),
            Row(id: "rack", zh: "报刊架", en: "News rack", state: .lock, howZh: "2,000 章", howEn: "2,000 stamps"),
            Row(id: "cat", zh: "猫", en: "Cat", state: .lock, howZh: "2,800 章", howEn: "2,800 stamps"),
            Row(id: "hydrant", zh: "消防栓", en: "Hydrant", state: .lock, howZh: "3,600 章", howEn: "3,600 stamps"),
            Row(id: "plant", zh: "盆栽", en: "Plant", state: .on, howZh: "300 章 · 挂着", howEn: "300 stamps · up"),
            Row(id: "books", zh: "书", en: "Books", state: .have, howZh: "30 封", howEn: "30 seals"),
            Row(id: "clock", zh: "挂钟", en: "Clock", state: .lock, howZh: "90 封 · 还差 4", howEn: "90 seals · 4 to go"),
            Row(id: "cake", zh: "小蛋糕", en: "Cake", state: .lock, howZh: "180 封", howEn: "180 seals"),
            Row(id: "neonOpen", zh: "霓虹 OPEN", en: "Neon OPEN", state: .have, howZh: "800 章", howEn: "800 stamps"),
            Row(id: "records", zh: "唱片", en: "Records", state: .lock, howZh: "1,600 章 · 还差 282",
                howEn: "1,600 stamps · 282 to go"),
            Row(id: "plaqueE", zh: "搪瓷牌", en: "Enamel plaque", state: .on, howZh: "1 个满月 · 挂着",
                howEn: "1 full month · up"),
            Row(id: "plaqueW", zh: "木牌", en: "Wooden plaque", state: .lock, howZh: "3 个满月", howEn: "3 full months"),
            Row(id: "plaqueB", zh: "铜牌", en: "Brass plaque", state: .lock, howZh: "6 个满月", howEn: "6 full months"),
            Row(id: "plaqueN", zh: "霓虹牌", en: "Neon plaque", state: .lock, howZh: "12 个满月", howEn: "12 full months"),
        ]
        let cellsZh = zh.sections.flatMap(\.cells)
        let cellsEn = en.sections.flatMap(\.cells)
        #expect(cellsZh.map(\.itemID) == rows.map(\.id))
        for (i, r) in rows.enumerated() where i < cellsZh.count && i < cellsEn.count {
            let z = cellsZh[i].tile, e = cellsEn[i].tile
            if z.icon != r.id || z.name != r.zh || e.name != r.en || z.state != r.state || e.state != r.state
                || z.how != r.howZh || e.how != r.howEn {
                Issue.record("tile \(r.id): \(z.name) / \(e.name) · \(z.state) · \(z.how) / \(e.how)")
            }
        }
    }

    @Test func tappingASlotOffersWhatCanHangThere() throws {
        let (container, ctx) = try seeded()
        _ = container
        let m = ItemsScreenModel.make(context: ctx, now: nov24, lang: "zh-Hans")

        // 天上：这个月的灯串（挂着）+ 8 月亮满的彩旗；天上不给「不挂」
        #expect(ids(m.candidates(for: .sky)) == ["lights", "bunting"])
        #expect(m.candidates(for: .sky).map(\.hung) == [true, false])
        #expect(m.candidates(for: .sky).map(\.tile.state) == [.on, .have])
        // 其余：拥有的那几件 + 末尾「不挂」
        #expect(ids(m.candidates(for: .lamp)) == ["lampC", "lampG", "lampB", "none"])
        #expect(m.candidates(for: .lamp).map(\.hung) == [false, true, false, false])
        #expect(ids(m.candidates(for: .groundLeft)) == ["bench", "none"])
        #expect(ids(m.candidates(for: .groundRight)) == ["postbox", "none"])
        #expect(ids(m.candidates(for: .window)) == ["plant", "books", "neonOpen", "none"])
        #expect(ids(m.candidates(for: .plaque)) == ["plaqueE", "none"])
        let none = try #require(m.candidates(for: .lamp, lang: "zh-Hans").last)
        #expect(none.tile.name == "不挂")
        #expect(none.tile.how == "空着")
        #expect(none.tile.state == .lock)
        #expect(m.candidates(for: .lamp, lang: "en").last?.tile.name == "None")
        #expect(ItemsScreenModel.pickerCaption(.lamp, lang: "zh-Hans") == "路灯 · 点一件挂上")
        #expect(ItemsScreenModel.pickerCaption(.groundLeft, lang: "en") == "Ground · left · tap one to put up")

        // 每一格能挂到哪（= 出现在哪一格的候选里）：拥有的去自己那组的位置；这个月没亮满的灯串去天上；其余哪都去不了
        let cells = Dictionary(uniqueKeysWithValues: m.sections.flatMap(\.cells).map { ($0.itemID, $0) })
        #expect(cells["bunting"]?.target == .sky)
        #expect(cells["lampB"]?.target == .lamp)
        #expect(cells["lights"]?.target == .sky)      // 没拥有，但它是这个月那件
        #expect(cells["lights"]?.owned == false)
        #expect(cells["snow"]?.target == nil)         // 还没有
        #expect(cells["aboard"]?.target == nil)       // 9 月没亮满，明年再来
    }

    @Test func hangingAndTakingDownShowUpOnThePage() throws {
        let (container, ctx) = try seeded()
        _ = container
        // 路灯换成球形灯
        try ItemsEngine.hang(itemID: "lampB", context: ctx, now: nov24)
        let swapped = ItemsScreenModel.make(context: ctx, now: nov24, lang: "zh-Hans")
        #expect(swapped.slots[1].itemID == "lampB")
        #expect(swapped.slots[1].tile.how == "球形灯")
        #expect(swapped.sections[1].cells.map(\.state) == [.have, .have, .hung, .lock, .lock])
        #expect(swapped.sections[1].cells.map(\.tile.how) == ["50 章", "10 月 · 亮满了", "1,200 章 · 挂着", "2 个满月", "2 月"])
        #expect(swapped.candidates(for: .lamp).map(\.hung) == [false, false, true, false])
        #expect(swapped.have == 11)

        // 「不挂」：路灯空着（虚线格、小字「空着」、图标借这一组第一件），候选里不再有「不挂」，拥有的不变
        try ItemsEngine.unhang(slot: .lamp, context: ctx, now: nov24)
        let empty = ItemsScreenModel.make(context: ctx, now: nov24, lang: "zh-Hans")
        #expect(empty.slots[1].itemID == nil)
        #expect(empty.slots[1].tile.state == .lock)
        #expect(empty.slots[1].tile.how == "空着")
        #expect(empty.slots[1].tile.icon == "lampC")
        #expect(ItemsScreenModel.make(context: ctx, now: nov24, lang: "en").slots[1].tile.how == "empty")
        #expect(ids(empty.candidates(for: .lamp)) == ["lampC", "lampG", "lampB"])
        #expect(empty.sections[1].have == 3)
        #expect(empty.have == 11)

        // 天上挂 8 月的彩旗（11 月挂 8 月的也行，UI-SPEC §3.10），再「挂回默认」→ 天上回到这个月的灯串
        try ItemsEngine.hang(itemID: "bunting", context: ctx, now: nov24)
        #expect(ItemsScreenModel.make(context: ctx, now: nov24, lang: "zh-Hans").slots[0].itemID == "bunting")
        try ItemsEngine.hangDefaults(context: ctx, now: nov24)
        let back = ItemsScreenModel.make(context: ctx, now: nov24, lang: "zh-Hans")
        #expect(back.slots[0].itemID == "lights")
        #expect(back.slots[0].tile.how == "灯串 2 / 4")
        #expect(back.slots.allSatisfy { $0.itemID != nil })
    }

    @Test func thisMonthsItemFromAnotherSpotHangsInTheSky() throws {
        // 空库、10 月 10 日：月初换挂把煤气灯（10 月那件，目录在路灯组）挂上天、0 段
        let container = try SharedModelContainer.makeInMemoryContainer()
        let ctx = ModelContext(container)
        let oct10 = date(2026, 10, 10)
        try ItemsEngine.rolloverIfNeeded(context: ctx, now: oct10)
        let m = ItemsScreenModel.make(context: ctx, now: oct10, lang: "zh-Hans")
        #expect(m.slots[0].itemID == "lampG")
        #expect(m.slots[0].tile.how == "煤气灯 0 / 4")
        // 天上的候选只有它；路灯组一件都没有（没拥有的煤气灯挂不到路灯上）、也没挂东西 ⇒ 空
        #expect(ids(m.candidates(for: .sky)) == ["lampG"])
        #expect(m.candidates(for: .lamp).isEmpty)
        let gas = try #require(m.sections[1].cells.first { $0.itemID == "lampG" })
        #expect(gas.target == .sky)
        #expect(gas.state == .hung)
        #expect(gas.tile.how == "10 月 · 0 / 4 · 挂着")
        #expect(m.have == 1)
    }

    @Test func backLabelAndSettingsFollowWhereYouCameFrom() {
        // 01 牌子 / 天上进来：「‹ 街区」（22 屏稿图）
        #expect(ItemsScreenModel.backLabel(path: [.items], channel: .street, lang: "zh-Hans") == "街区")
        #expect(ItemsScreenModel.backLabel(path: [.items], channel: .street, lang: "en") == "Street")
        // 16 设置进来：「‹ 设置」（稿里设置的子页都这么写）
        #expect(ItemsScreenModel.backLabel(path: [.settings, .items], channel: .keeper, lang: "zh-Hans") == "设置")
        #expect(ItemsScreenModel.backLabel(path: [.settings, .items], channel: .keeper, lang: "en") == "Settings")
        // ⋯「账本设置」：从设置进来的退回去，否则 push 16
        #expect(ItemsScreenModel.settingsGoesBack(path: [.settings, .items]))
        #expect(ItemsScreenModel.settingsGoesBack(path: [.items]) == false)
        #expect(ItemsScreenModel.settingsGoesBack(path: []) == false)
    }
}
