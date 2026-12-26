//
//  AIB4KeepsakesTests.swift
//  financeTests · v7 AI 接口批 · 单元 B4：get_tax_box · get_warranties · get_rewards
//
//  鞋盒拿 `TaxboxModel`（65）、保修柜拿 `WarrantiesModel`（67）、章 / 告示 / 街上的东西拿 `BoardScreenModel`（09）与引擎对拍。
//  跑法：`bash scripts/v7/test.sh financeTests/AIB4KeepsakesTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIB4KeepsakesTests {

    // MARK: get_tax_box

    @Test(arguments: ["zh-Hans", "en"])
    func taxBoxEqualsTheShoeboxPage(lang: String) async throws {
        let w = try B4World(lang: lang)
        defer { w.tearDown() }
        let before = w.fingerprint()
        let years = w.at { TaxboxModel.years(context: w.context, now: w.now) }
        #expect(!years.isEmpty)
        for year in years {
            let page = w.at { TaxboxModel.load(year: year, onlyClaimed: false, onlyOnline: false, expanded: true, context: w.context, now: w.now, lang: lang) }
            let summary = w.at { StickerEngine.shoeboxSummary(taxYear: year, context: w.context, now: w.now) }
            let value = try #require(await w.call(.getTaxBox, ["tax_year": .number(Double(year)), "limit": 10], lang: lang).b4Value)
            #expect(value["tax_year"]?.stringValue == String(format: "%d/%02d", year, (year + 1) % 100))
            #expect(value["count"]?.intValue == summary.count, "\(year)")
            // 页眉大数 = 主币种合计
            if summary.count > 0 {
                let home = try #require(summary.totals.first { $0.currency == "GBP" } ?? summary.totals.first)
                let got = try #require(value["totals"]?.b4Entry(home.currency))
                #expect(StickerFormat.whole(got["total"]?.b4Number ?? .nan, home.currency) == page.big)
            }
            #expect(value["totals"]?.arrayValue?.count == max(1, summary.totals.count))
            // 按店小计前三 = 页眉第二行那几家（同一份 `shopSubtotals`）
            let shops = StickerEngine.shopSubtotals(w.at { StickerEngine.shoebox(taxYear: year, context: w.context) }).prefix(3)
            // 默认 3 行时按店前三都给；要得多（limit 10）时字符上限先裁按店，把位置让给小票
            let brief = try #require(await w.call(.getTaxBox, ["tax_year": .number(Double(year)), "limit": 3], lang: lang).b4Value)
            let got = brief["by_shop"]?.arrayValue ?? []
            #expect(got.count == shops.count)
            for (row, s) in zip(got, shops) {
                #expect(row["shop"]?.stringValue == ShopNaming.displayName(canonical: s.shop, lang: lang))
                #expect(abs((row["total"]?.b4Number ?? .nan) - s.total) < 0.005)
                #expect(row["count"]?.intValue == s.count)
            }
            // 名单 = 页面小票（新的在上）的前几张；夹具 id 32 位、500 字符的上限会少给几张（标 more），真库 id 8 位
            let rows = value["rows"]?.arrayValue ?? []
            #expect(rows.count <= min(10, page.rows.count))
            #expect(rows.count >= 1 || page.rows.isEmpty)
            #expect(rows.count == min(10, page.rows.count) || value["more"]?.boolValue == true)
            for (row, pageRow) in zip(rows, page.rows) {
                #expect(AssistantShortID.matches(row["id"]?.stringValue ?? "", pageRow.id))
            }
        }
        #expect(w.fingerprint() == before)
    }

    /// 税年是英国口径：4 月 5 日那张在上一个税年，4 月 6 日那张在这一个；`range` 是 4.6 到次年 4.5；不按自然年。
    @Test
    func taxYearIsTheUKOne() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        let tax = w.transactions.filter { $0.taxTag == Transaction.taxRelevantTag }
        guard tax.count >= 2 else { Issue.record("夹具里至少要有两张贴了税的小票"); return }
        tax[0].date = MockupFixture.date(2026, 4, 5, 23, 30)
        tax[1].date = MockupFixture.date(2026, 4, 6, 0, 30)
        try w.context.save()
        let old = try #require(await w.call(.getTaxBox, ["tax_year": 2025, "limit": 20]).b4Value)
        let new = try #require(await w.call(.getTaxBox, ["tax_year": 2026, "limit": 20]).b4Value)
        // 名单里给不给得下取决于字符上限；判「落在哪个税年」看张数与引擎的名单（同一个 `StickerEngine.shoebox`）
        let boxOld = w.at { StickerEngine.shoebox(taxYear: 2025, context: w.context) }
        let boxNew = w.at { StickerEngine.shoebox(taxYear: 2026, context: w.context) }
        #expect(boxOld.contains { $0.id == tax[0].id } && !boxNew.contains { $0.id == tax[0].id })
        #expect(boxNew.contains { $0.id == tax[1].id } && !boxOld.contains { $0.id == tax[1].id })
        #expect(old["count"]?.intValue == boxOld.count)
        #expect(new["count"]?.intValue == boxNew.count)
        #expect(new["range"]?["from"]?.stringValue == "2026-04-06")
        #expect(new["range"]?["to"]?.stringValue == "2027-04-05")
        #expect(old["range"]?["from"]?.stringValue == "2025-04-06")
        #expect(old["range"]?["to"]?.stringValue == "2026-04-05")
        #expect(new["tax_year"]?.stringValue == "2026/27")
        // 默认 = 现在这个税年（11.24 → 2026/27）
        let dflt = try #require(await w.call(.getTaxBox, [:]).b4Value)
        #expect(dflt["tax_year"]?.stringValue == "2026/27")
        // 还有几个月：现在这个税年有，过去的税年没有
        let summary = w.at { StickerEngine.shoeboxSummary(taxYear: 2026, context: w.context, now: w.now) }
        #expect(dflt["months_left"]?.intValue == summary.monthsLeft)
        #expect(old["months_left"] == nil)
    }

    @Test
    func taxBoxOnlyFilters() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        let year = StickerEngine.currentTaxYear(now: w.now)
        for (only, claimed, online) in [("claim", true, false), ("online", false, true)] {
            let page = w.at { TaxboxModel.load(year: year, onlyClaimed: claimed, onlyOnline: online, expanded: true, context: w.context, now: w.now, lang: w.lang) }
            let value = try #require(await w.call(.getTaxBox, ["only": .string(only), "limit": 10]).b4Value)
            let summary = w.at { StickerEngine.shoeboxSummary(taxYear: year, context: w.context, now: w.now) }
            #expect(value["count"]?.intValue == (claimed ? summary.claimedCount : summary.onlineCount), "\(only)")
            #expect(value["count"]?.intValue == page.rows.count)
        }
    }

    @Test
    func taxBoxEmptyYearAndInvalidInputs() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        let empty = try #require(await w.call(.getTaxBox, ["tax_year": 2010]).b4Value)
        #expect(empty["count"]?.intValue == 0)
        #expect(empty["totals"]?.b4Entry("GBP")?["total"]?.intValue == 0)
        #expect(empty["rows"] == nil)
        for input: AssistantJSON in [["tax_year": 26], ["tax_year": 1999], ["tax_year": "2026"], ["tax_year": 2026.5], ["tax_year": 2101],
                                     ["only": "personal"], ["only": 1], ["limit": -1], ["limit": "2"]] {
            #expect(await w.call(.getTaxBox, input).b4Code == "invalid", "\(input.rendered())")
        }
        #expect(await w.call(.getTaxBox, "2026").b4Code == "invalid")
    }

    @Test(arguments: ["zh-Hans", "en"])
    func taxBoxCharacterLimit(lang: String) async throws {
        let w = try B4World(lang: lang)
        defer { w.tearDown() }
        let years = w.at { TaxboxModel.years(context: w.context, now: w.now) }
        for year in years {
            for limit in [0, 3, 10] {
                let r = try #require(await w.call(.getTaxBox, ["tax_year": .number(Double(year)), "limit": .number(Double(limit))]).b4Value)
                #expect(r.renderedCount <= AssistantToolName.getTaxBox.maxResultChars, "\(year) \(limit): \(r.renderedCount)")
            }
        }
        #expect(w.services.eval.overBudget.isEmpty)
    }

    // MARK: get_warranties

    @Test(arguments: ["zh-Hans", "en"])
    func warrantiesEqualTheCabinetPage(lang: String) async throws {
        let w = try B4World(lang: lang)
        defer { w.tearDown() }
        let before = w.fingerprint()
        let page = w.at { WarrantiesModel.load(context: w.context, now: w.now, lang: lang) }
        let value = try #require(await w.call(.getWarranties, ["limit": 10], lang: lang).b4Value)
        #expect(value["active"]?.intValue == Int(page.big))
        #expect(value["archived"]?.intValue == page.archived.count)
        #expect(value["due_soon"]?.intValue == page.rows.filter(\.warn).count)
        let totals = w.at { StickerEngine.warrantyTotals(context: w.context) }
        // 第四轮 W2（审查清单 B10-2）：在保物品的价钱合计叫 active_value（原名 value，跟在过保列表旁边会读错）
        for t in totals { #expect(abs((value["active_value"]?.b4Entry(t.currency)?["total"]?.b4Number ?? .nan) - t.total) < 0.005) }
        let rows = try #require(value["rows"]?.arrayValue)
        #expect(rows.count >= 1 && rows.count <= page.rows.count)
        #expect(rows.count == page.rows.count || value["more"]?.boolValue == true)   // 夹具 id 32 位，450 字符的上限会少给几行
        for (row, pageRow) in zip(rows, page.rows) {
            #expect(AssistantShortID.matches(row["id"]?.stringValue ?? "", pageRow.id))
            #expect(row["name"]?.stringValue == pageRow.label)
        }
        // 「还有 51 天」= 每一行的 days_left（67 屏同一个 `daysLeft`）
        let items = w.at { StickerEngine.warranties(context: w.context) }
        for (row, item) in zip(rows, items) {
            #expect(row["days_left"]?.intValue == StickerEngine.daysLeft(item, now: w.now))
            #expect(row["until"]?.stringValue == StreetClock.dayKey(item.until))
        }
        #expect(w.fingerprint() == before)
    }

    @Test
    func warrantyStatuses() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        let page = w.at { WarrantiesModel.load(context: w.context, now: w.now, lang: w.lang) }
        let due = try #require(await w.call(.getWarranties, ["status": "due_soon", "limit": 10]).b4Value)
        let warn = page.rows.filter(\.warn)
        #expect((due["rows"]?.arrayValue?.count ?? 0) <= warn.count)
        #expect(due["rows"]?.arrayValue?.count == warn.count || due["more"]?.boolValue == true)
        for (row, pageRow) in zip(due["rows"]?.arrayValue ?? [], warn) {
            #expect(AssistantShortID.matches(row["id"]?.stringValue ?? "", pageRow.id))
        }
        let archived = try #require(await w.call(.getWarranties, ["status": "archived", "limit": 10]).b4Value)
        #expect(archived["archived"]?.intValue == page.archived.count)
        #expect(archived["rows"]?.arrayValue?.count == page.archived.count || archived["more"]?.boolValue == true)
        #expect(archived["rows"]?.arrayValue?.allSatisfy { $0["days_left"] == nil } == true)
        for (row, pageRow) in zip(archived["rows"]?.arrayValue ?? [], page.archived) {
            #expect(AssistantShortID.matches(row["id"]?.stringValue ?? "", pageRow.id))
        }
        // 默认 3 行，数永远给
        let dflt = try #require(await w.call(.getWarranties, [:]).b4Value)
        #expect((dflt["rows"]?.arrayValue?.count ?? 0) <= min(3, page.rows.count))
        #expect(dflt["more"]?.boolValue == (page.rows.count > (dflt["rows"]?.arrayValue?.count ?? 0) ? true : nil))
        let zero = try #require(await w.call(.getWarranties, ["limit": 0]).b4Value)
        #expect(zero["rows"] == nil && zero["active"]?.intValue == page.rows.count)
    }

    /// 指回小票的那件带 `receipt_id`（= 小票的短 id，能拿去 get_receipt），手登的没有。
    @Test
    func warrantyReceiptLink() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        let items = w.at { StickerEngine.warranties(context: w.context) }
        let value = try #require(await w.call(.getWarranties, ["limit": 10]).b4Value)
        var linked = 0
        for (row, item) in zip(value["rows"]?.arrayValue ?? [], items) {
            if let tx = item.transactionID {
                linked += 1
                #expect(AssistantShortID.matches(row["receipt_id"]?.stringValue ?? "", tx))
            } else {
                #expect(row["receipt_id"] == nil)
            }
        }
        #expect(linked > 0 || items.allSatisfy { $0.transactionID == nil })
        // 序列号、店名、价格这些不出
        let text = value.rendered()
        for banned in ["serial", "photo", "shopName", "price", "null"] { #expect(!text.contains(banned)) }
    }

    @Test(arguments: ["zh-Hans", "en"])
    func warrantyInvalidInputsAndCap(lang: String) async throws {
        let w = try B4World(lang: lang)
        defer { w.tearDown() }
        for input: AssistantJSON in [["status": "expired"], ["status": 1], ["limit": -1], ["limit": 1.5], ["limit": "3"]] {
            #expect(await w.call(.getWarranties, input).b4Code == "invalid", "\(input.rendered())")
        }
        for status in ["active", "due_soon", "archived"] {
            for limit in [0, 3, 10] {
                let r = try #require(await w.call(.getWarranties, ["status": .string(status), "limit": .number(Double(limit))]).b4Value)
                #expect(r.renderedCount <= AssistantToolName.getWarranties.maxResultChars, "\(status) \(limit): \(r.renderedCount)")
            }
        }
        #expect(w.services.eval.overBudget.isEmpty)
    }

    // MARK: get_rewards

    @Test(arguments: ["zh-Hans", "en"])
    func rewardsEqualTheBoardAndItems(lang: String) async throws {
        let w = try B4World(lang: lang)
        defer { w.tearDown() }
        let before = w.fingerprint()
        let value = try #require(await w.call(.getRewards, [:], lang: lang).b4Value)
        let counts = w.at { ItemsEngine.counts(context: w.context) }
        let board = w.at { BoardScreenModel.make(context: w.context, env: BulletinEngine.Env.current.at(w.now), lang: lang) }

        #expect(value["stamps"]?.intValue == counts.stamps)
        #expect(ItemsEngine.grouped(value["stamps"]?.intValue ?? -1) == board.stamps)       // 09 屏页眉右边「1,318」
        #expect(value["seals"]?.intValue == counts.seals)
        let day = DayCloseEngine.currentDayKey(at: w.now)
        #expect(value["today_stamps"]?.intValue == w.at { StampEngine.stampCount(dayKey: day, context: w.context) })
        // 下一件：「还差 N 章」
        let next = w.at { ItemsEngine.nextMilestone(context: w.context, kind: .stamps) }
        #expect(value["next"]?["remaining"]?.intValue == next?.remaining)
        #expect(value["next"]?["item"]?.stringValue == next?.item.name(lang: lang))
        #expect(value["next"]?["kind"]?.stringValue == "stamps")
        // 街上的东西「有了 11 / 32」
        let collected = w.at { ItemsEngine.collected(context: w.context, now: w.now) }
        #expect(value["items"]?["have"]?.intValue == collected.have)
        #expect(value["items"]?["total"]?.intValue == collected.total)
        // 告示 = 09 屏整块板（同一个顺序、同一个进度）
        let rows = try #require(value["board"]?.arrayValue)
        #expect(rows.count >= 3 && rows.count <= min(6, board.posters.count))
        for (row, poster) in zip(rows, board.posters) {
            #expect(row["title"]?.stringValue == poster.title)
            #expect(row["done"]?.boolValue == (poster.done ? true : nil))      // done 只在做完了才出
        }
        // 只问告示时六张都给得下
        let boardOnly = try #require(await w.call(.getRewards, ["section": "board"], lang: lang).b4Value)
        #expect(boardOnly["board"]?.arrayValue?.count == min(6, board.posters.count))
        let posters = w.at { BulletinEngine.posters(context: w.context, env: BulletinEngine.Env.current.at(w.now)) }
        for (row, poster) in zip(rows, posters) {
            #expect(row["progress"]?.intValue == poster.progress)
            #expect(row["target"]?.intValue == poster.goal)
        }
        #expect(w.fingerprint() == before)
    }

    @Test
    func rewardsSections() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        let stamps = try #require(await w.call(.getRewards, ["section": "stamps"]).b4Value)
        #expect(stamps.keys == ["stamps", "seals", "today_stamps", "next"] || stamps.keys == ["stamps", "seals", "today_stamps"])
        let board = try #require(await w.call(.getRewards, ["section": "board"]).b4Value)
        #expect(board.keys == ["board"])
        let items = try #require(await w.call(.getRewards, ["section": "items"]).b4Value)
        #expect(items.keys == ["items", "next"] || items.keys == ["items"])
        let all = try #require(await w.call(.getRewards, ["section": "all"]).b4Value)
        #expect(all.keys.isSuperset(of: ["stamps", "seals", "today_stamps", "board", "items"]))
        #expect(await w.call(.getRewards, ["section": "everything"]).b4Code == "invalid")
        #expect(await w.call(.getRewards, ["section": 1]).b4Code == "invalid")
        #expect(await w.call(.getRewards, "all").b4Code == "invalid")
    }

    /// 凌晨 02:00 已经是新的一天（F1）：今天的章按日历日数（同街区首页「今天」）。N1 改写：原名 `todayStampsFollowTheBusinessDay`，
    /// 原来断言 == 11.23 的章数（营业日还算昨天）。
    @Test
    func todayStampsFollowTheCalendarDay() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        let early = MockupFixture.date(2026, 11, 24, 2, 0)
        let value = try #require(await w.call(.getRewards, ["section": "stamps"], now: early).b4Value)
        let today = StampEngine.stampCount(dayKey: "2026-11-24", context: w.context)
        #expect(value["today_stamps"]?.intValue == today)
    }

    @Test(arguments: ["zh-Hans", "en"])
    func rewardsCharacterLimit(lang: String) async throws {
        let w = try B4World(lang: lang)
        defer { w.tearDown() }
        for section in ["all", "stamps", "board", "items"] {
            let r = try #require(await w.call(.getRewards, ["section": .string(section)]).b4Value)
            #expect(r.renderedCount <= AssistantToolName.getRewards.maxResultChars, "\(section): \(r.renderedCount)")
        }
        #expect(w.services.eval.overBudget.isEmpty)
    }
}
