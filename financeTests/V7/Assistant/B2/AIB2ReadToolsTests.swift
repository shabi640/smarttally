//
//  AIB2ReadToolsTests.swift
//  financeTests · v7 AI 接口批 · 单元 B2：find_receipts · get_receipt · get_day
//
//  走注册表那个口子调（和工具循环一样，顺带数字符）。每个接口：规格的例子、每个参数、每种出错、字符上限、库没变。
//  跑法：`bash scripts/v7/test.sh financeTests/AIB2ReadToolsTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIB2ReadToolsTests {

    /// 行里允许出现的键（规格 §4.1 的形状 + `fields` 的附加格）；⛔ 经纬度、splitSourceID、accountName 这类不许出现。
    /// `card` / `place` 点名才出（RULINGS F2-7，用户 11-11 晚），默认行里没有（`AIN2PlaceCardTests` 钉着）。
    /// `dir`：第四轮 W2（审查清单 A6）加的方向格（普通花销不出）。
    static let rowKeys: Set<String> = ["id", "date", "merchant", "amount", "dir", "cur", "shop", "kind", "tags", "note",
                                       "time", "card", "place", "source", "created"]

    // MARK: find_receipts

    /// 规格的例子：「把星巴克那笔删了」→ `{"merchant": "星巴克", "period": "this_week"}`。
    @Test func findReceiptsExampleShape() async throws {
        let w = try B2World()
        let before = w.fingerprint()
        let result = await w.call(.findReceipts, ["merchant": "星巴克", "period": "this_week"])
        let value = try #require(result.b2Value)
        let week = try #require(AssistantPeriod.thisWeek.range(now: w.now))
        let expected = w.transactions.filter { week.contains($0.date) && $0.merchant.lowercased().contains("星巴克") }
        #expect(value["count"]?.intValue == expected.count)
        #expect(value["basis"]?.stringValue == "search_net")
        #expect(value["handle"]?.stringValue == "h_001")
        let rows = value["rows"]?.arrayValue ?? []
        #expect(rows.count <= 3)
        #expect(rows.count >= 1)
        #expect(value["more"]?.boolValue == (expected.count > rows.count))
        for row in rows {
            #expect(Set(row.keys).isSubset(of: Self.rowKeys))
            #expect(row["merchant"]?.stringValue == "星巴克")
            #expect(row["cur"]?.stringValue == "GBP")
            #expect(row["kind"] == nil)                                   // 普通小票不出 kind
        }
        let totals = value["totals"]?.arrayValue ?? []
        let gbp = expected.filter { $0.currencyCode == "GBP" }.map(\.amount).reduce(0, +)
        #expect(totals.first?["cur"]?.stringValue == "GBP")
        #expect(abs((totals.first?["total"]?.doubleValue ?? 0) - gbp) < 0.005)
        #expect(value.renderedCount <= AssistantToolFindReceipts.defaultCharLimit)
        #expect(w.fingerprint() == before)
    }

    @Test func findReceiptsLimitAndCursorPageThroughEverything() async throws {
        let w = try B2World()
        let all = AssistantReceiptQuery.run(try w.filter(["period": "this_month"]), ctx: w.ctx())
        #expect(all.count > 10)
        var seen: [String] = []
        var input: AssistantJSON = ["period": "this_month", "limit": 5]
        var pages = 0
        while pages < 40 {
            let value = try #require(await w.call(.findReceipts, input).b2Value)
            #expect(value["count"]?.intValue == all.count)
            let rows = value["rows"]?.arrayValue ?? []
            #expect(rows.count >= 1 && rows.count <= 5)
            seen += rows.compactMap { $0["id"]?.stringValue }
            pages += 1
            guard value["more"]?.boolValue == true else {
                #expect(value["cursor"] == nil)
                break
            }
            let cursor = try #require(value["cursor"]?.stringValue)
            #expect(cursor.hasPrefix("h_001:"))
            input = ["cursor": .string(cursor), "limit": 5, "period": "last_year"]   // 翻页时别的筛选参数不看
        }
        #expect(seen.count == all.count)
        #expect(Set(seen).count == all.count)
        // 同一份顺序
        let ids = AssistantShortID.unique(all.rows.map(\.id), context: w.context)
        #expect(seen == all.rows.compactMap { ids[$0.id] })
    }

    @Test func findReceiptsLimitEdges() async throws {
        let w = try B2World()
        let zero = try #require(await w.call(.findReceipts, ["period": "this_month", "limit": 0]).b2Value)
        #expect(zero["rows"] == nil)
        #expect((zero["count"]?.intValue ?? 0) > 0)
        #expect(zero["totals"]?.arrayValue?.isEmpty == false)
        #expect(zero["more"]?.boolValue == true)
        let big = try #require(await w.call(.findReceipts, ["limit": 50, "fields": ["time", "note", "tags", "kind", "card", "place", "source", "created"]]).b2Value)
        let bigRows = big["rows"]?.arrayValue ?? []
        #expect(bigRows.count <= 20)
        // 八个附加格全点名时一行变长，2,000 字符放不下 20 行，从末尾少给（夹具实测 7 行：固定 UUID 撞号，id 都是 32 位）
        #expect(bigRows.count >= 5)
        #expect(big["more"]?.boolValue == true && big["cursor"] != nil)
        #expect(big.renderedCount <= AssistantToolName.findReceipts.maxResultChars)
        let bads: [AssistantJSON] = [["limit": -1], ["limit": 2.5], ["limit": "3"], ["fields": ["lat"]], ["fields": "time"],
                                     ["cursor": "nope"], ["cursor": "h_001:x"]]
        for bad in bads {
            #expect(await w.call(.findReceipts, bad).b2Code == "invalid", "\(bad.rendered())")
        }
        #expect(await w.call(.findReceipts, ["cursor": "h_0zz:3"]).b2Code == "expired")
        #expect(await w.call(.findReceipts, ["shop": "火星铺"]).b2Code == "not_found")
        #expect(await w.call(.findReceipts, ["period": "today", "from": "2026-11-24"]).b2Code == "invalid")
    }

    /// 默认那一档 ≤ 500 字符、limit 20 ≤ 2,000（规格「默认 500；limit=20 时约 2,000」）：一组典型筛选都量一遍。
    @Test func findReceiptsStaysWithinTheCharacterLimits() async throws {
        let w = try B2World()
        let filters: [AssistantJSON] = [[:], ["period": "this_month"], ["kinds": ["income"]], ["kinds": ["lent", "borrowed", "repayment", "claim"]],
                                        ["tags": ["aa", "late"]], ["currency": "JPY"], ["sort": "amount_desc"], ["text": "Tesco"]]
        for f in filters {
            let small = try #require(await w.call(.findReceipts, f).b2Value)
            #expect(small.renderedCount <= 500, "\(f.rendered()) → \(small.renderedCount)")
            var wide = f.objectValue ?? [:]
            wide["limit"] = 20
            wide["fields"] = ["time", "note", "card", "place", "source", "created"]
            let large = try #require(await w.call(.findReceipts, .object(wide)).b2Value)
            #expect(large.renderedCount <= 2_000, "\(f.rendered()) → \(large.renderedCount)")
            if (small["count"]?.intValue ?? 0) > 0 { #expect((small["rows"]?.arrayValue?.count ?? 0) >= 1) }
        }
    }

    @Test func findReceiptsRowsCarryKindTagsAndRequestedFields() async throws {
        let w = try B2World()
        let income = try #require(await w.call(.findReceipts, ["kinds": ["income"], "limit": 20]).b2Value)
        let incomeRows = income["rows"]?.arrayValue ?? []
        #expect(incomeRows.isEmpty == false)
        #expect(incomeRows.allSatisfy { $0["kind"]?.stringValue == "income" })
        // 第四轮 W2（审查清单 A6）：金额给正数、方向看 dir（原来进账是负数，钱进来靠符号说）
        #expect(incomeRows.allSatisfy { ($0["amount"]?.doubleValue ?? 0) > 0 && $0["dir"]?.stringValue == "in" })
        // 昨天那张 Nando's 是补记：tags 里有 late；点名 time / source / created 才出
        let nandos = try #require(w.tx(MockupFixture.IDs.yesterdayNandos))
        let found = try #require(await w.call(.findReceipts, ["from": .string(nandos.dayKey), "to": .string(nandos.dayKey), "merchant": .string(nandos.merchant),
                                                             "fields": ["time", "source", "created"]]).b2Value)
        let row = try #require(found["rows"]?.arrayValue?.first)
        #expect(row["tags"]?.arrayValue?.contains(.string("late")) == true)
        #expect(row["time"]?.stringValue == STDates.hm(nandos.date))
        #expect(row["created"]?.stringValue == StreetClock.dayKey(nandos.createdAt) + " " + STDates.hm(nandos.createdAt))
        let plain = try #require(await w.call(.findReceipts, ["from": .string(nandos.dayKey), "to": .string(nandos.dayKey), "merchant": .string(nandos.merchant)]).b2Value)
        #expect(plain["rows"]?.arrayValue?.first?["time"] == nil)
        #expect(plain["rows"]?.arrayValue?.first?["created"] == nil)
    }

    /// 稿图夹具的固定 UUID 前 20 位都一样：返回的 id 必须在整本账里唯一，拿回来能指认回同一张。
    @Test func shortIDsAreUniqueInTheWholeLedgerAndResolveBack() async throws {
        let w = try B2World()
        let value = try #require(await w.call(.findReceipts, ["limit": 20, "period": "this_month"]).b2Value)
        let rows = value["rows"]?.arrayValue ?? []
        #expect(rows.count >= 10)
        for row in rows {
            let id = try #require(row["id"]?.stringValue)
            #expect(AssistantShortID.lengths.contains(id.count))
            guard case .success(let t) = AssistantShortID.receipt(id, ctx: w.ctx()) else {
                Issue.record("短 id \(id) 指认不回来"); continue
            }
            #expect(StreetClock.dayKey(t.date) == row["date"]?.stringValue)
        }
        // 随机 UUID 多数是 8 位
        let a = UUID(), b = UUID()
        let shorts = AssistantShortID.short([a, b], among: [a, b])
        #expect(shorts[a]?.count == 8 || AssistantShortID.short(a) == AssistantShortID.short(b))
    }

    // MARK: get_receipt

    @Test func getReceiptByShortIDFullUUIDAndOnScreen() async throws {
        let w = try B2World()
        let before = w.fingerprint()
        let t = try #require(w.tx(MockupFixture.IDs.todayStarbucks))
        let short = try #require(AssistantShortID.unique([t.id], context: w.context)[t.id])
        let byShort = try #require(await w.call(.getReceipt, ["id": .string(short)]).b2Value)
        let byFull = try #require(await w.call(.getReceipt, ["id": .string(t.id.uuidString)]).b2Value)
        var screen = AssistantScreenState.idle
        screen.onScreenReceiptID = t.id
        let onScreen = try #require(await w.call(.getReceipt, ["ref": "on_screen"], screen: screen).b2Value)
        #expect(byShort == byFull)
        #expect(byShort == onScreen)
        let receipt = try #require(byShort["receipt"])
        #expect(receipt["id"]?.stringValue == short)
        #expect(receipt["date"]?.stringValue == t.dayKey)
        #expect(receipt["time"]?.stringValue == STDates.hm(t.date))
        #expect(receipt["amount"]?.doubleValue == t.amount)
        #expect(receipt["source"]?.stringValue == t.source)
        #expect(receipt["latitude"] == nil && receipt["longitude"] == nil && receipt["split_source_id"] == nil)
        #expect(byShort.renderedCount <= AssistantToolName.getReceipt.maxResultChars)
        #expect(w.fingerprint() == before)
    }

    @Test func getReceiptErrors() async throws {
        let w = try B2World()
        #expect(await w.call(.getReceipt, [:]).b2Code == "invalid")
        #expect(await w.call(.getReceipt, ["ref": "first"]).b2Code == "invalid")
        #expect(await w.call(.getReceipt, ["id": 42]).b2Code == "invalid")
        #expect(await w.call(.getReceipt, ["id": "0123abcd"]).b2Code == "not_found")
        #expect(await w.call(.getReceipt, ["id": .string(UUID().uuidString)]).b2Code == "not_found")
        #expect(await w.call(.getReceipt, ["ref": "on_screen"]).b2Code == "not_found")       // 没停在小票页上
        // 夹具的固定 id 前 8 位都是 f1c70000：撞了 ⇒ ambiguous + ≤3 个候选
        let amb = await w.call(.getReceipt, ["id": "f1c70000"])
        #expect(amb.b2Code == "ambiguous")
        #expect(amb.error?.candidates.count == 3)
        #expect(amb.json.renderedCount <= AssistantToolName.getReceipt.maxResultChars)
    }

    @Test func getReceiptShowsTheAASplitAndTheLatestChange() async throws {
        let w = try B2World()
        let mine = try #require(w.tx(MockupFixture.IDs.aaMine))
        let debts = IOUEngine.splitDebts(of: mine.id, context: w.context)
        #expect(debts.isEmpty == false)
        let value = try #require(await w.call(.getReceipt, ["id": .string(mine.id.uuidString)]).b2Value)
        let aa = try #require(value["aa"])
        if debts.allSatisfy({ $0.amount > 0 }) { #expect(aa["people"]?.intValue == debts.count + 1) }
        let shown = aa["debts"]?.arrayValue ?? []
        #expect(shown.count == min(debts.count, AssistantToolGetReceipt.debtsShown))
        #expect(shown.first?["who"]?.stringValue == debts.first?.merchant)
        // 第四轮 W2（A6-2）：`settled` 只在结清时出（`true`），没结清不写；方向写在 aa 这一层（`dir`）
        let firstSettled = shown.first?["settled"]?.boolValue ?? false
        #expect(firstSettled == (debts.first?.settledAt != nil))
        #expect(value["receipt"]?["tags"]?.arrayValue?.contains(.string("aa")) == true)
        #expect(value.renderedCount <= AssistantToolName.getReceipt.maxResultChars)

        // 碰过它的最近一条回执：record_id = r_ + 8 位，title 按语言，undoable 照 canUndo
        let fresh = Transaction(amount: 3.2, currencyCode: "GBP", merchant: "Pret", date: w.now, category: "Coffee",
                                createdAt: w.now, source: ReceiptSource.manual)
        w.context.insert(fresh)
        let record = try HistoryEngine.record(kind: .addReceipt, actor: .me, title: ("记了 Pret £3.20", "Logged Pret £3.20"),
                                              undo: UndoPlan(.deleteTransaction(id: fresh.id)), entityIDs: [fresh.id], context: w.context)
        let zh = try #require(await w.call(.getReceipt, ["id": .string(fresh.id.uuidString)]).b2Value)
        let change = try #require(zh["last_change"])
        #expect(change["record_id"]?.stringValue == AssistantShortID.record(record.id))
        #expect(change["record_id"]?.stringValue?.count == 10)
        #expect(change["title"]?.stringValue == "记了 Pret £3.20")
        #expect(change["undoable"]?.boolValue == HistoryEngine.canUndo(record))
        #expect(AssistantShortID.matchesRecord(change["record_id"]?.stringValue ?? "", record.id))
        let en = try #require(await w.call(.getReceipt, ["id": .string(fresh.id.uuidString)], lang: "en").b2Value)
        #expect(en["last_change"]?["title"]?.stringValue == "Logged Pret £3.20")
    }

    @Test func getReceiptShrinksToFitFiveHundredCharacters() async throws {
        let w = try B2World(seed: false)
        let long = String(repeating: "很长的备注", count: 60)
        let t = Transaction(amount: 12.5, currencyCode: "GBP", merchant: String(repeating: "M", count: 80), date: w.now, category: "Coffee",
                            locationName: String(repeating: "某条街", count: 30), cardName: "Visa 4821", createdAt: w.now, note: long,
                            warrantyUntil: w.now.addingTimeInterval(86_400 * 400), isOnline: true, source: ReceiptSource.keeper,
                            taxNote: String(repeating: "增值税", count: 40))
        w.context.insert(t)
        try w.context.save()
        let value = try #require(await w.call(.getReceipt, ["id": .string(t.id.uuidString)]).b2Value)
        #expect(value.renderedCount <= AssistantToolName.getReceipt.maxResultChars)
        let receipt = try #require(value["receipt"])
        #expect(receipt["warranty_until"]?.stringValue == StreetClock.dayKey(t.warrantyUntil ?? w.now))
        #expect((receipt["merchant"]?.stringValue?.count ?? 0) <= AssistantRow.merchantLimit)
        #expect(receipt["note"]?.stringValue?.hasSuffix("…") == true)
    }

    // MARK: get_day

    @Test func getDayResolvesTheThreeDateForms() {
        let now = MockupFixture.now                                      // 11-24 09:41
        #expect(AssistantToolGetDay.resolve("today", now: now)?.key == "2026-11-24")
        #expect(AssistantToolGetDay.resolve("yesterday", now: now)?.key == "2026-11-23")
        // F1-6：business_today 不再认（原来 09:41 → 11.24 / basis business_day，01:30 → 11.23）。
        #expect(AssistantToolGetDay.resolve("business_today", now: now) == nil)
        let small = MockupFixture.date(2026, 11, 24, 1, 30)              // 过了 0 点就是新的一天
        #expect(AssistantToolGetDay.resolve("business_today", now: small) == nil)
        #expect(AssistantToolGetDay.resolve("today", now: small)?.key == "2026-11-24")
        #expect(AssistantToolGetDay.resolve("today", now: small)?.basis == "calendar")
        #expect(AssistantToolGetDay.resolve("2026-11-09", now: now)?.key == "2026-11-09")
        #expect(AssistantToolGetDay.resolve("2026-11-09", now: now)?.basis == "calendar")
        #expect(AssistantToolGetDay.resolve("2026-13-01", now: now) == nil)
        #expect(AssistantToolGetDay.resolve("tomorrow", now: now) == nil)
    }

    @Test func getDayEncodesTheCardDataWithoutInventingAnything() {
        let closed = KeeperDayCardData(dayKey: "2026-11-09", status: .closed, count: 5,
                                       totals: [AssistantMoneyTotal(cur: "GBP", total: 62.1)], receiptIDs: [], shops: ["咖啡"],
                                       stamps: 6, lateClose: false, routeStops: nil, routeKm: nil, routeOnline: nil)
        let a = AssistantToolGetDay.encode(closed, basis: "calendar")
        #expect(a.rendered() == #"{"basis":"calendar","count":5,"date":"2026-11-09","stamps":6,"status":"closed","totals":[{"cur":"GBP","total":62.1}]}"#)
        let late = KeeperDayCardData(dayKey: "2026-11-22", status: .closed, count: 0, totals: [], receiptIDs: [], shops: [],
                                     stamps: 0, lateClose: true, routeStops: 4, routeKm: 3.04, routeOnline: 1)
        let b = AssistantToolGetDay.encode(late, basis: "calendar")
        #expect(b["late_close"]?.boolValue == true)
        #expect(b["count"]?.intValue == 0)
        #expect(b["stamps"] == nil && b["totals"] == nil)
        #expect(b["route"]?.rendered() == #"{"km":3,"online":1,"stops":4}"#)
        #expect(b.renderedCount <= AssistantToolName.getDay.maxResultChars)
    }

    @Test func getDayMissedListsUnclosedDaysOfThisPeriod() async throws {
        let w = try B2World()
        let before = w.fingerprint()
        let value = try #require(await w.call(.getDay, ["missed": true]).b2Value)
        let days = (value["missed"]?.arrayValue ?? []).compactMap(\.stringValue)
        let count = value["count"]?.intValue ?? -1
        #expect(days.count <= AssistantToolGetDay.missedLimit)
        #expect(count >= days.count)
        #expect(days == days.sorted())
        var env = PeriodEngine.Env.current
        env.now = w.now
        for day in days {
            #expect(day >= "2026-11-01" && day < "2026-11-24", "\(day)")
            if case .closed = DayCloseEngine.status(dayKey: day, env: env, context: w.context) { Issue.record("\(day) 已经收了摊") }
        }
        // 反过来：本期里今天之前没收的日子都在 count 里
        let unclosed = DayCloseEngine.statuses(in: try #require(StreetClock.date(fromDayKey: "2026-11-01"))..<(try #require(StreetClock.date(fromDayKey: "2026-11-24"))),
                                               env: env, context: w.context).filter {
            if case .closed = $0.status { return false }
            return true
        }
        #expect(count == unclosed.count)
        #expect(value.renderedCount <= AssistantToolName.getDay.maxResultChars)
        #expect(w.fingerprint() == before)
    }

    @Test func getDayErrors() async throws {
        let w = try B2World()
        #expect(await w.call(.getDay, [:]).b2Code == "invalid")
        #expect(await w.call(.getDay, ["date": "2026-02-30"]).b2Code == "invalid")
        #expect(await w.call(.getDay, ["date": "next friday"]).b2Code == "invalid")
        #expect(await w.call(.getDay, ["date": 20261109]).b2Code == "invalid")
        #expect(await w.call(.getDay, ["date": "today", "missed": "yes"]).b2Code == "invalid")
    }

    /// 那一天的数出自 A2 的 `KeeperCardDataBuilder.day`。W1 里它还是骨架（恒 nil），这条等合流后才跑（跑不了时报「跳过」，不装过）。
    @Test(.enabled("等 A2 的 KeeperCardDataBuilder.day 合流") { await AIB2ReadToolsTests.dayBuilderReady() })
    func getDayUsesTheDayCardData() async throws {
        let w = try B2World()
        let before = w.fingerprint()
        let data = try #require(KeeperCardDataBuilder.day(dayKey: "2026-11-23", context: w.context, now: w.now, lang: w.lang))
        let value = try #require(await w.call(.getDay, ["date": "yesterday"]).b2Value)
        #expect(value == AssistantToolGetDay.encode(data, basis: "calendar"))
        #expect(value["count"]?.intValue == DayCloseEngine.daySummary(dayKey: "2026-11-23", context: w.context).count)
        #expect(value.renderedCount <= AssistantToolName.getDay.maxResultChars)
        #expect(w.fingerprint() == before)
    }

    static func dayBuilderReady() -> Bool {
        guard let container = try? SharedModelContainer.makeInMemoryContainer() else { return false }
        return KeeperCardDataBuilder.day(dayKey: "2026-11-23", context: ModelContext(container), now: MockupFixture.now, lang: "en") != nil
    }
}
