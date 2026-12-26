//
//  AIB1ShowToolsTests.swift
//  financeTests · v7 AI 接口批 · B1：画在会话流里的几种 + 导出 + 帮助 + 展示日志（规格 §4.4；契约 §2.8）
//
//  每个接口：规格那一节的例子（入参 → 返回的形状）、每个「出错时回」、「不许做的」里能测的（库没变、没走深链、行 ≤ 3）、
//  返回字符数 ≤ `maxResultChars`。`show_page` 的 35 个目的地与 busy 在 AIB1ShowPageTests。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIB1ShowToolsTests {

    // MARK: show_receipts

    @Test func showReceiptsPutsAnAnswerCardAndReturnsAtMostThreeRows() async throws {
        let w = try B1World()
        let all = B1World.allReceipts(w.context)
        try #require(all.count > AssistantLimits.readMaxRows, "夹具要有 20 张以上才测得到「看全部」")
        let before = w.fingerprint()

        let result = await w.call(.showReceipts, ["period": "this_month"])
        let value = try #require(result.b1OK)

        #expect(value["shown"]?.boolValue == true)
        #expect(value["surface"]?.stringValue == "chat")
        #expect(value["view"]?.stringValue == "receipts")
        #expect(value["basis"]?.stringValue == "search_net")
        #expect(value["count"]?.intValue == all.count)
        #expect(value["more"]?.boolValue == true)
        #expect(value["handle"]?.stringValue == "h_001")
        let rows = value["rows"]?.arrayValue ?? []
        // 第四轮 W12（RULINGS H4-97）：这一批钱几个方向都有，卡上分开印 ⇒ 返回里一定带着 `by_dir`，放不下时少给一行（原来宁可不带它、给满 3 行）。
        #expect(value["by_dir"] != nil)
        #expect((2...3).contains(rows.count), "\(rows.count) 行")
        // 短 id：夹具的 UUID 前缀相同，同一组里撞号会加长（B2 的 `AssistantRow.json`），所以只比前缀。
        #expect(AssistantShortID.matches(rows.first?["id"]?.stringValue ?? "", all[0].id))
        let title = value["title"]?.stringValue ?? ""
        #expect(title.isEmpty == false)
        #expect(title.count <= 40)
        #expect(value.renderedCount <= AssistantToolName.showReceipts.maxResultChars)
        // 合计按币种分开、主币种在前，不相加。
        let totals = value["totals"]?.arrayValue ?? []
        let curs = totals.compactMap { $0["cur"]?.stringValue }
        #expect(curs.first == "GBP")
        #expect(Set(curs).count == curs.count)
        #expect(totals.allSatisfy { $0["count"] == nil })

        // 会话流：一张答案卡，数据里最多 20 张，卡底右边「看全部 N 张」→ 账本频道的搜索页（用户点了才去）。
        #expect(w.blocks.count == 1)
        guard case .answer(let card)? = w.blocks.first else { Issue.record("不是答案卡"); return }
        #expect(card.receiptIDs.count == AssistantLimits.readMaxRows)
        #expect(card.total == all.count)
        #expect(card.more?.title == KeeperChatCopy.seeAll(all.count, "zh-Hans"))
        if case .route(.search(let state), let channel)? = card.more?.target {
            #expect(state != nil)
            #expect(channel == .ledger)
        } else {
            Issue.record("「看全部」不是带筛选的搜索页")
        }
        #expect(card.text.text.contains("新的在上"))
        // 第五轮 R5A（稿图 187，UI-SPEC §3.24 第 1 条）：那一句的张数只算主币种（夹具里还有日元街的小票，改之前数的是全部）。
        #expect(card.text.bold == ["\(all.filter { $0.currencyCode.uppercased() == "GBP" }.count) 张"])

        // 不主动跳：路由一动没动；库没变。
        #expect(w.router.path.isEmpty)
        #expect(w.router.channel == .keeper)
        #expect(w.router.sheet == nil)
        #expect(w.fingerprint() == before)
        #expect(w.context.hasChanges == false)
    }

    @Test func showReceiptsWithinTwentyHasNoSeeAllAndSaysAllHere() async throws {
        let w = try B1World(lang: "en")
        let five = Array(B1World.allReceipts(w.context).prefix(5))
        w.presenter.source = B1World.fakeSource(rows: { five })
        let value = try #require(await w.call(.showReceipts, [:]).b1OK)
        #expect(value["count"]?.intValue == 5)
        #expect(value["more"]?.boolValue == true)
        guard case .answer(let card)? = w.blocks.first else { Issue.record("不是答案卡"); return }
        #expect(card.more == nil)
        #expect(card.text.text.hasPrefix("5 receipts · all here"))
        #expect(card.receiptIDs.count == 5)
    }

    @Test func showReceiptsWithNoHitsStillAnswers() async throws {
        let w = try B1World()
        w.presenter.source = B1World.fakeSource(rows: { [] })
        let value = try #require(await w.call(.showReceipts, [:]).b1OK)
        #expect(value["count"]?.intValue == 0)
        #expect(value["more"]?.boolValue == false)
        #expect(value["rows"] == nil)
        #expect(value["totals"] == nil)
        guard case .answer(let card)? = w.blocks.first else { Issue.record("不是答案卡"); return }
        #expect(card.big == nil)
        #expect(card.text.text == "0 张")
    }

    @Test func showReceiptsKeepsCurrenciesApartAndNotesTheSearchBasisWhenRowsAreNegative() async throws {
        let w = try B1World()
        let all = B1World.allReceipts(w.context)
        let gbp = try #require(all.first { $0.currencyCode.uppercased() == "GBP" && $0.amount > 0 })
        let refund = try #require(all.first { $0.amount < 0 }, "夹具要有一张负数的（退款 / 进账）")
        let jpy = try #require(all.first { $0.currencyCode.uppercased() == "JPY" }, "夹具要有日元的小票")
        w.presenter.source = B1World.fakeSource(rows: { [gbp, refund, jpy] })
        let value = try #require(await w.call(.showReceipts, [:]).b1OK)
        let totals = value["totals"]?.arrayValue ?? []
        #expect(totals.count == Set([gbp, refund, jpy].map { $0.currencyCode.uppercased() }).count)
        let jpyTotal = totals.first { $0["cur"]?.stringValue == "JPY" }?["total"]?.doubleValue
        #expect(jpyTotal == jpy.amount)
        guard case .answer(let card)? = w.blocks.first else { Issue.record("不是答案卡"); return }
        // 第四轮 W12（RULINGS H4-97）：这三张钱有出有进，卡上分开印两个方向，原来那行口径小字不出（只有一个方向、又有负数时才出，
        // 见 `AIW12SplitColumnsTests.oneDirectionHasNoColumns`）。
        // 第五轮 R5A（稿图 188）：别的币种不再接在那一句后面，写在它那个方向的栏下「另有 ¥… · 1 张」，卡上记着是哪个币种。
        #expect(card.split != nil)
        #expect(card.note == nil)
        #expect(!card.text.text.contains("另有"))
        #expect(card.split?.columns.contains { $0.also.contains { $0.hasPrefix("另有 ¥") } } == true)
        #expect(card.others?.items.map(\.code) == ["JPY"])
    }

    @Test func showReceiptsDropsRowsRatherThanBlowingTheLimit() async throws {
        let w = try B1World()
        let long = String(repeating: "很长的备注", count: 40)
        let rows = B1World.allReceipts(w.context).prefix(3).map { tx -> Transaction in tx.note = long; return tx }
        try w.context.save()
        w.presenter.source = B1World.fakeSource(rows: { Array(rows) })
        let value = try #require(await w.call(.showReceipts, [:]).b1OK)
        #expect(value.renderedCount <= AssistantToolName.showReceipts.maxResultChars)
        #expect((value["rows"]?.arrayValue ?? []).count < 3)
        #expect(value["count"]?.intValue == 3)
        #expect(w.services.eval.overBudget.isEmpty)
    }

    @Test func showReceiptsPassesFilterErrorsThrough() async throws {
        let w = try B1World()
        let result = await w.call(.showReceipts, ["handle": "h_zzz"])
        #expect(result.b1Code == .expired)
        #expect(w.blocks.isEmpty)
        #expect(w.services.eval.presented.isEmpty)
        #expect(await w.call(.showReceipts, "not an object").b1Code == .invalid)
    }

    @Test func showReceiptsWithoutATurnStillLogs() async throws {
        let w = try B1World()
        let value = try #require(await w.call(.showReceipts, [:], headless: true).b1OK)
        #expect(value["shown"]?.boolValue == true)
        #expect(w.blocks.isEmpty)
        #expect(w.services.eval.presented.count == 1)
    }

    // MARK: show_receipt

    @Test func showReceiptPutsOneRowCardAndDoesNotNavigate() async throws {
        let w = try B1World()
        let tx = try #require(B1World.allReceipts(w.context).first)
        let before = w.fingerprint()
        // 夹具的 UUID 只在末尾几位不同（8 位、12 位前缀都撞），这里用完整 UUID 指认。
        let value = try #require(await w.call(.showReceipt, ["id": .string(tx.id.uuidString)]).b1OK)
        #expect(value["view"]?.stringValue == "receipt")
        #expect(value["surface"]?.stringValue == "chat")
        // FX-D（R2-L6）：id 是整本账里唯一的那一截（原来断言固定 8 位；夹具 UUID 前 20 位相同，8 位必撞）
        #expect(value["receipt"]?["id"]?.stringValue == AssistantShortID.unique([tx.id], context: w.context)[tx.id])
        #expect(value["receipt"]?["amount"]?.doubleValue == abs(tx.amount))          // 第四轮 W2（A6）：金额给正数，方向在 dir
        #expect(value.renderedCount <= AssistantToolName.showReceipt.maxResultChars)
        guard case .receiptRow(let row)? = w.blocks.first else { Issue.record("不是一行小票卡"); return }
        #expect(row.receiptID == tx.id)
        #expect(w.router.path.isEmpty)
        #expect(w.fingerprint() == before)
    }

    @Test func showReceiptOnScreenAndErrors() async throws {
        let w = try B1World()
        let tx = try #require(B1World.allReceipts(w.context).dropFirst(2).first)
        w.router.push(.receipt(tx.id))
        let value = try #require(await w.call(.showReceipt, ["ref": "on_screen"]).b1OK)
        // FX-D（R2-L6）：id 是整本账里唯一的那一截（原来断言固定 8 位；夹具 UUID 前 20 位相同，8 位必撞）
        #expect(value["receipt"]?["id"]?.stringValue == AssistantShortID.unique([tx.id], context: w.context)[tx.id])
        #expect(w.router.path == [.receipt(tx.id)])

        #expect(await w.call(.showReceipt, ["id": "deadbeef"]).b1Code == .notFound)
        #expect(await w.call(.showReceipt, [:]).b1Code == .invalid)
        #expect(await w.call(.showReceipt, ["ref": "first"]).b1Code == .invalid)
        #expect(await w.call(.showReceipt, ["id": 12]).b1Code == .invalid)
        w.router.pop()
        #expect(await w.call(.showReceipt, ["ref": "on_screen"]).b1Code == .notFound)
    }

    /// 总控合流（11-11）改写：B1 单独测时行编码是替身（备注给全文，超了上限就整格删掉，所以原来断言 `note == nil`）；
    /// 接上 B2 的真行编码之后，行里的备注本来就截到 40 字，放得进上限，不再整格删。两种落法都守同一条：返回不超上限、不给全文。
    @Test func showReceiptKeepsALongNoteWithinTheLimit() async throws {
        let w = try B1World()
        let tx = try #require(B1World.allReceipts(w.context).first)
        let longNote = String(repeating: "备注", count: 120)
        tx.note = longNote
        try w.context.save()
        let value = try #require(await w.call(.showReceipt, ["id": .string(tx.id.uuidString)]).b1OK)
        #expect(value.renderedCount <= AssistantToolName.showReceipt.maxResultChars)
        let shownNote = value["receipt"]?["note"]?.stringValue ?? ""
        #expect(shownNote.count < longNote.count, "返回里的备注不该是全文")
        #expect(shownNote.count <= 41, "行里的备注截到 40 字（外加一个省略号）")
    }

    // MARK: show_statement

    static let october = KeeperStatementCardData(
        periodKey: "2026-10", from: "2026-10-01", to: "2026-10-31", isFinal: true, currency: "GBP", total: 2098.0, count: 142,
        lines: [.init(name: "Home", sub: nil, total: 950.0, count: 1), .init(name: "Food", sub: nil, total: 412.3, count: 38),
                .init(name: "Travel", sub: nil, total: 221.0, count: 19), .init(name: "Coffee", sub: nil, total: 80.0, count: 20)],
        shopCount: 9, vsPrevious: 86.0, powerLeft: nil, closedDays: 29, days: 31, flags: [.held])

    @Test func showStatementMatchesTheSpecExampleExactly() async throws {
        let w = try B1World()
        var asked: (String?, String?)?
        w.presenter.source.statement = { period, currency, _ in asked = (period, currency); return Self.october }
        let before = w.fingerprint()
        let value = try #require(await w.call(.showStatement, ["period": "last_period"]).b1OK)
        // 规格 §4.4 show_statement 的例子，一字不差（lines 只给 3 行）。
        let spec = try AssistantJSON.parse(#"{"shown": true, "surface": "chat", "view": "statement", "period": {"key": "2026-10", "from": "2026-10-01", "to": "2026-10-31"}, "final": true, "total": {"cur": "GBP", "total": 2098.0}, "count": 142, "lines": [{"shop": "Home", "total": 950.0, "count": 1}, {"shop": "Food", "total": 412.3, "count": 38}, {"shop": "Travel", "total": 221.0, "count": 19}], "vs_previous": 86.0, "closed_days": "29/31", "flags": ["held"]}"#)
        #expect(value == spec)
        #expect(asked?.0 == "last_period")
        #expect(asked?.1 == nil)
        #expect(value.renderedCount <= AssistantToolName.showStatement.maxResultChars)
        guard case .statement(let card)? = w.blocks.first else { Issue.record("不是月结单卡"); return }
        #expect(card.data == Self.october)
        #expect(card.chips.map(\.title) == ["9 月的呢", "这个月到现在"])
        #expect(w.router.path.isEmpty)
        #expect(w.fingerprint() == before)
    }

    @Test func showStatementRefusesWeeklyAndYearlyAndBadPeriods() async throws {
        let w = try B1World()
        w.presenter.source.statement = { _, _, _ in Self.october }
        for period in ["this_week", "last_year", "2026", "2026-W45"] {
            let result = await w.call(.showStatement, ["period": .string(period)])
            #expect(result.b1Code == .unsupported, "\(period)")
            #expect(result.error?.instead == "show_trend")
        }
        #expect(await w.call(.showStatement, ["period": "yesterday"]).b1Code == .invalid)
        #expect(await w.call(.showStatement, ["currency": "pounds"]).b1Code == .invalid)
        #expect(w.blocks.isEmpty)
        w.presenter.source.statement = { _, _, _ in nil }
        #expect(await w.call(.showStatement, ["period": "2026-10", "currency": "jpy"]).b1Code == .notFound)
    }

    @Test func showStatementPassesTheCurrencyUppercased() async throws {
        let w = try B1World()
        var asked: String?
        w.presenter.source.statement = { _, currency, _ in asked = currency; return Self.october }
        _ = await w.call(.showStatement, ["currency": "jpy"])
        #expect(asked == "JPY")
    }

    // MARK: show_trend

    static let trend = KeeperTrendCardData(
        currency: "GBP",
        points: (0..<12).map { (i: Int) -> KeeperTrendCardData.Point in
            KeeperTrendCardData.Point(key: String(format: "%04d-%02d", i == 0 ? 2025 : 2026, i == 0 ? 12 : i), total: 1840.37 + Double(i), isCurrent: i == 11)
        },
        top: [.init(name: "Home", total: 11400.4), .init(name: "Food", total: 4630.0), .init(name: "Travel", total: 2410.0), .init(name: "Pets", total: 90)],
        share: .current, excludeFixed: true)

    @Test func showTrendGivesTwelvePointsAndTopThreeWithoutPercentages() async throws {
        let w = try B1World()
        var asked: (String?, TrendShareMode, Bool)?
        w.presenter.source.trend = { cur, share, fixed, _ in asked = (cur, share, fixed); return Self.trend }
        let before = w.fingerprint()
        let value = try #require(await w.call(.showTrend, ["share": "current", "exclude_fixed": true]).b1OK)
        #expect(value.keys == ["shown", "surface", "view", "cur", "points", "top"])
        #expect(value["view"]?.stringValue == "trend")
        #expect(value["points"]?.arrayValue?.count == 12)
        #expect(value["points"]?.arrayValue?.first == ["2025-12", 1840])
        #expect(value["top"]?.arrayValue == [["shop": "Home", "total": 11400], ["shop": "Food", "total": 4630], ["shop": "Travel", "total": 2410]])
        #expect(value.renderedCount <= AssistantToolName.showTrend.maxResultChars)
        #expect(asked?.1 == .current)
        #expect(asked?.2 == true)
        guard case .trend(let card)? = w.blocks.first else { Issue.record("不是趋势卡"); return }
        #expect(card.data == Self.trend)
        #expect(w.fingerprint() == before)

        #expect(await w.call(.showTrend, ["share": "half"]).b1Code == .invalid)
        #expect(await w.call(.showTrend, ["exclude_fixed": "yes"]).b1Code == .invalid)
        w.presenter.source.trend = { _, _, _, _ in nil }
        #expect(await w.call(.showTrend, ["currency": "EUR"]).b1Code == .notFound)
    }

    // MARK: show_day

    func dayData(_ w: B1World, key: String = "2026-11-08") throws -> KeeperDayCardData {
        let four = Array(B1World.allReceipts(w.context).prefix(4))
        try #require(four.count == 4)
        return KeeperDayCardData(dayKey: key, status: .closed, count: 4, totals: [AssistantMoneyTotal(cur: "GBP", total: 41.8, count: 4)],
                                 receiptIDs: four.map(\.id), shops: ["咖啡", "日用"], stamps: 1, lateClose: false,
                                 routeStops: 3, routeKm: 2.46, routeOnline: 0)
    }

    @Test func showDayPutsADayCardWithThreeRows() async throws {
        let w = try B1World()
        let data = try dayData(w)
        var asked: String?
        w.presenter.source.day = { key, _ in asked = key; return data }
        let before = w.fingerprint()
        let value = try #require(await w.call(.showDay, ["date": "2026-11-08"]).b1OK)
        #expect(asked == "2026-11-08")
        #expect(value["surface"]?.stringValue == "chat")
        #expect(value["view"]?.stringValue == "day")
        #expect(value["date"]?.stringValue == "2026-11-08")
        #expect(value["status"]?.stringValue == "closed")
        #expect(value["count"]?.intValue == 4)
        #expect(value["totals"]?.arrayValue == [["cur": "GBP", "total": 41.8]])
        // 最多 3 行；夹具的中文备注长，3 行放不进 480 字时从后往前去掉行（守上限）。
        let rows = value["rows"]?.arrayValue ?? []
        #expect(rows.isEmpty == false && rows.count <= 3)
        #expect(value["more"]?.boolValue == true)
        #expect(value["km"] == nil)
        #expect(value.renderedCount <= AssistantToolName.showDay.maxResultChars)
        guard case .day(let card)? = w.blocks.first else { Issue.record("不是某一天的卡"); return }
        #expect(card.data == data)
        #expect(card.chips.map(\.title) == ["那天走了哪儿", "9 号呢"])
        #expect(card.chips.first?.target == .route(.dayRoute(dayKey: "2026-11-08"), channel: .keeper))
        // 不主动跳到账本或搜索页。
        #expect(w.router.path.isEmpty)
        #expect(w.router.channel == .keeper)
        #expect(w.fingerprint() == before)
    }

    @Test func showDayRouteJumpsToTheRoutePage() async throws {
        let w = try B1World()
        let data = try dayData(w)
        w.presenter.source.day = { _, _ in data }
        let value = try #require(await w.call(.showDay, ["date": "2026-11-08", "view": "route"]).b1OK)
        #expect(value["surface"]?.stringValue == "page")
        #expect(value["view"]?.stringValue == "route")
        #expect(value["km"]?.doubleValue == 2.5)
        #expect(w.router.channel == .keeper)
        #expect(w.router.path == [.dayRoute(dayKey: "2026-11-08")])
        guard case .gostrip(let strip)? = w.blocks.last else { Issue.record("没留去处条"); return }
        #expect(strip.target == .route(.dayRoute(dayKey: "2026-11-08"), channel: .keeper))
    }

    @Test func showDayResolvesRelativeDatesAndRejectsBadOnes() async throws {
        let now = B1World.now                                    // 2026-11-24 09:41
        #expect(AssistantPresenter.dayKey("today", now: now) == "2026-11-24")
        #expect(AssistantPresenter.dayKey("yesterday", now: now) == "2026-11-23")
        // F1-6：business_today 不再认（原来认成营业日：09:41 → 11.24、02:30 → 11.23）。
        #expect(AssistantPresenter.dayKey("business_today", now: now) == nil)
        let earlyMorning = MockupFixture.date(2026, 11, 24, 2, 30)
        #expect(AssistantPresenter.dayKey("business_today", now: earlyMorning) == nil)
        #expect(AssistantPresenter.dayKey("today", now: earlyMorning) == "2026-11-24")
        #expect(AssistantPresenter.dayKey("2026-02-30", now: now) == nil)
        #expect(AssistantPresenter.dayKey("8 号", now: now) == nil)

        let w = try B1World()
        let data = try dayData(w)
        w.presenter.source.day = { _, _ in data }
        #expect(await w.call(.showDay, ["date": "2026-13-01"]).b1Code == .invalid)
        #expect(await w.call(.showDay, [:]).b1Code == .invalid)
        #expect(await w.call(.showDay, ["date": "today", "view": "map"]).b1Code == .invalid)
        #expect(w.blocks.isEmpty)
    }

    // MARK: show_export

    @Test func showExportOpensTheSheetWithTheFormatPicked() async throws {
        let w = try B1World()
        let before = w.fingerprint()
        let value = try #require(await w.call(.showExport, ["kind": "backup_json"]).b1OK)
        let all = try w.context.fetchCount(FetchDescriptor<Transaction>())
        #expect(value == ["shown": true, "surface": "page", "view": "export_sheet", "kind": "backup_json", "receipt_count": .number(Double(all))])
        #expect(value.renderedCount <= AssistantToolName.showExport.maxResultChars)
        #expect(w.router.sheet == .exportBackup)
        #expect(AssistantPrefill.exportKind == "backup_json")
        guard case .gostrip(let strip)? = w.blocks.last else { Issue.record("没留去处条"); return }
        #expect(strip.target == .sheet(.exportBackup))
        #expect(w.fingerprint() == before)
        AssistantPrefill.reset()
    }

    @Test func showExportShoeboxGoesToTheTaxSheetForThatYear() async throws {
        let w = try B1World()
        let value = try #require(await w.call(.showExport, ["kind": "tax_csv"]).b1OK)
        let year = StickerEngine.currentTaxYear(now: B1World.now)
        #expect(year == 2026)
        #expect(w.router.sheet == .taxExport(taxYear: 2026))
        #expect(value["receipt_count"]?.intValue == StickerEngine.shoebox(taxYear: 2026, context: w.context).count)
        #expect(AssistantPrefill.exportKind == nil)

        let w2 = try B1World()
        _ = await w2.call(.showExport, ["kind": "tax_pdf", "tax_year": 2025])
        #expect(w2.router.sheet == .taxExport(taxYear: 2025))

        let w3 = try B1World()
        #expect(await w3.call(.showExport, ["kind": "pdf"]).b1Code == .invalid)
        #expect(await w3.call(.showExport, ["kind": "tax_csv", "tax_year": 1800]).b1Code == .invalid)
        #expect(await w3.call(.showExport, ["kind": "tax_csv", "tax_year": "2025"]).b1Code == .invalid)
        #expect(w3.router.sheet == nil)
    }

    @Test func showExportWaitsWhileASheetIsOpen() async throws {
        let w = try B1World()
        w.router.present(.power)
        let result = await w.call(.showExport, ["kind": "csv"])
        #expect(result.b1Code == .busy)
        #expect(w.router.sheet == .power)
        #expect(AssistantPrefill.exportKind == nil)
        guard case .stub(let stub)? = w.blocks.last else { Issue.record("没留「等着」"); return }
        #expect(stub.style == .off)
        #expect(stub.stamp == KeeperChatCopy.stampWaiting("zh-Hans"))
    }

    // MARK: ask_choice

    @Test func askChoicePutsTheQuestionAndChips() async throws {
        let w = try B1World()
        let before = w.fingerprint()
        let value = try #require(await w.call(.askChoice, ["question": "删哪一张？", "options": ["周一 £4.50", "周三 £5.20"]]).b1OK)
        #expect(value == ["shown": true])
        #expect(value.renderedCount <= AssistantToolName.askChoice.maxResultChars)
        #expect(w.turn.say?.text == "删哪一张？")
        guard case .picks(let picks)? = w.blocks.first else { Issue.record("没摆贴纸"); return }
        #expect(picks.items.map(\.title) == ["周一 £4.50", "周三 £5.20"])
        #expect(picks.items.map(\.target) == [.say("周一 £4.50"), .say("周三 £5.20")])
        #expect(picks.items.allSatisfy { !$0.lime })
        #expect(w.fingerprint() == before)
    }

    @Test func askChoiceValidatesCountsAndLengths() async throws {
        let w = try B1World()
        let bad: [AssistantJSON] = [
            ["question": "哪个？", "options": ["只有一个"]],
            ["question": "哪个？", "options": ["一", "二", "三", "四", "五"]],
            ["question": "哪个？", "options": ["一", .string(String(repeating: "长", count: 17))]],
            ["question": .string(String(repeating: "问", count: 61)), "options": ["一", "二"]],
            ["question": "哪个？", "options": ["一", "一"]],
            ["question": "哪个？", "options": ["一", 2]],
            ["question": "哪个？", "options": ["一", ""]],
            ["options": ["一", "二"]],
            ["question": "哪个？"],
        ]
        for input in bad {
            #expect(await w.call(.askChoice, input).b1Code == .invalid, "\(input.rendered())")
        }
        #expect(w.blocks.isEmpty)
        #expect(w.turn.say == nil)
        let ok = await w.call(.askChoice, ["question": .string(String(repeating: "问", count: 60)),
                                           "options": ["一", "二", "三", .string(String(repeating: "长", count: 16))]])
        #expect(ok.b1OK == ["shown": true])
    }

    // MARK: show_help

    @Test func showHelpOpensTheSectionWithoutReturningItsText() async throws {
        let w = try B1World()
        let before = w.fingerprint()
        let value = try #require(await w.call(.showHelp, ["id": "period.set_billing_day"]).b1OK)
        #expect(value == ["shown": true, "surface": "page", "view": "help", "title": "结账日"])
        #expect(value.renderedCount <= AssistantToolName.showHelp.maxResultChars)
        #expect(w.router.channel == .keeper)
        #expect(w.router.path == [.help(id: "period.set_billing_day")])
        #expect(w.fingerprint() == before)

        let o = try B1World()
        let onboarding = try #require(await o.call(.showHelp, ["id": "onboarding"]).b1OK)
        #expect(onboarding["title"]?.stringValue == "新手引导")
        #expect(o.router.onboarding == .start)
        #expect(o.router.channel == .street)

        #expect(await w.call(.showHelp, ["id": "nope"]).b1Code == .notFound)
        #expect(await w.call(.showHelp, [:]).b1Code == .invalid)
    }

    // MARK: 展示日志

    @Test func everySuccessfulShowLeavesOneLogEntry() async throws {
        let w = try B1World()
        let tx = try #require(B1World.allReceipts(w.context).first)
        let data = try dayData(w)
        w.presenter.source.statement = { _, _, _ in Self.october }
        w.presenter.source.trend = { _, _, _, _ in Self.trend }
        w.presenter.source.day = { _, _ in data }
        let calls: [(AssistantToolName, AssistantJSON)] = [
            (.showReceipts, [:]), (.showReceipt, ["id": .string(tx.id.uuidString)]), (.showStatement, [:]), (.showTrend, [:]),
            (.showDay, ["date": "2026-11-08"]), (.askChoice, ["question": "哪个？", "options": ["一", "二"]]),
            (.showPage, ["page": "bills"]),
        ]
        for (name, input) in calls { #expect(await w.call(name, input).isError == false, "\(name.rawValue)") }
        w.router.popToRoot()
        #expect(await w.call(.showHelp, ["id": "period.set_billing_day"]).isError == false)
        w.router.popToRoot()
        #expect(await w.call(.showExport, ["kind": "csv"]).isError == false)
        AssistantPrefill.reset()

        let log = w.services.eval.presented
        #expect(log.compactMap { $0["tool"]?.stringValue } == ["show_receipts", "show_receipt", "show_statement", "show_trend", "show_day",
                                                                "ask_choice", "show_page", "show_help", "show_export"])
        #expect(log.allSatisfy { $0["at"]?.stringValue == "2026-11-24 09:41" })
        let surfaces = log.compactMap { $0["surface"]?.stringValue }
        #expect(surfaces == ["chat", "chat", "chat", "chat", "chat", "chat", "page", "page", "page"])
        #expect(log[0]["count"]?.intValue == B1World.allReceipts(w.context).count)
        #expect(log[2]["filter"] == ["period": "2026-10", "cur": "GBP"])
        #expect(log[6]["filter"] == ["page": "bills"])
        #expect(log[6]["view"]?.stringValue == "bills")
        #expect(w.services.eval.overBudget.isEmpty)

        // 失败的不记。
        #expect(await w.call(.showHelp, ["id": "nope"]).isError)
        #expect(w.services.eval.presented.count == log.count)
    }

    @Test func readsWithShowTrueLogUnderTheReadToolsName() throws {
        let w = try B1World()
        let card = KeeperAnswerCardModel(k: "COFFEE", big: "£32.00", text: KeeperSay("3 张"))
        #expect(w.presenter.showAnswer(card, tool: .getSpending, view: "spending", count: 3,
                                       totals: [AssistantMoneyTotal(cur: "GBP", total: 32, count: 3)], ctx: w.ctx()))
        #expect(w.presenter.showPower(currency: "GBP", tool: .getBudget, ctx: w.ctx()))
        #expect(w.presenter.showPower(currency: "GBP", tool: .getBudget, ctx: w.ctx(headless: true)) == false)
        #expect(w.blocks.count == 2)
        let log = w.services.eval.presented
        #expect(log.count == 3)
        #expect(log[0]["tool"]?.stringValue == "get_spending")
        #expect(log[0]["totals"]?.arrayValue == [["cur": "GBP", "total": 32]])
        #expect(log[1]["view"]?.stringValue == "power")
    }

    // MARK: 三处页面读预填槽

    @Test func trendPageTakesThePrefillOnce() {
        AssistantPrefill.reset()
        AssistantPrefill.trend = AssistantPrefill.Trend(share: .current, excludeFixed: true)
        _ = TrendPage()
        #expect(AssistantPrefill.trend == nil)
    }
}
