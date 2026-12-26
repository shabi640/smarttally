//
//  AIB3SpendingTests.swift
//  financeTests · v7 AI 接口批 · 单元 B3：get_spending
//
//  数字对拍：掌柜问账的答案卡（15 屏「这个月咖啡多少」）、月结单（11 屏 / A2 的 `KeeperCardDataBuilder.statement`）、
//  任意起止日期 = `PeriodEngine.spendingReceipts`、首页「比上月同期」、搜索页「看全部」的张数。
//  外加：每个参数（period / from / to / shop / merchant / currency / group_by / top / compare / metric / show）、每种出错、
//  多币种不相加、字符上限、调用前后库没变。
//  跑法：`bash scripts/v7/test.sh financeTests/AIB3SpendingTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIB3SpendingTests {

    /// 一币种一行的合计（按 `displaySum`），从一组小票现算 —— 只用来和接口的 `totals` 对形状，数的出处见各条测试。
    private func gbp(_ value: AssistantJSON) -> AssistantJSON? {
        value["totals"]?.arrayValue?.first { $0["cur"]?.stringValue == "GBP" }
    }

    // MARK: 规格的例子 · 掌柜的答案卡

    /// 规格的例子 `{shop: 咖啡, compare: previous, show: true}` = 15 屏掌柜「这个月咖啡多少」那张卡：
    /// £73.80 · 10 张 · 比上月同期 · 额度剩 £46.20；卡的标题、大数、卡上那句、口径、卡底那颗、小票与掌柜引擎那条路的卡逐格相同。
    @Test(arguments: ["zh-Hans", "en"])
    func coffeeEqualsTheKeeperAnswerCard(lang: String) async throws {
        let w = try B3World(lang: lang, afterEntry: true)
        defer { w.tearDown() }
        let before = w.fingerprint()
        let shopName = lang == "en" ? "Coffee" : "咖啡"
        let value = try #require(await w.call(.getSpending, ["shop": .string(shopName), "compare": "previous", "show": true], lang: lang).b3Value)
        #expect(value["basis"]?.stringValue == "spend_net")
        #expect(value["range"]?["from"]?.stringValue == "2026-11-01")
        #expect(value["range"]?["to"]?.stringValue == "2026-11-24")
        #expect(value["range"]?["kind"]?.stringValue == "billing")
        #expect(value["range"]?["to_today"]?.boolValue == true)
        let totals = value["totals"]?.arrayValue ?? []
        #expect(totals.count == 1)
        #expect(abs((totals.first?["total"]?.b3Number ?? 0) - 73.80) < 0.005)
        #expect(totals.first?["count"]?.intValue == 10)
        #expect(abs((value["limit_left"]?.b3Number ?? 0) - 46.20) < 0.005)
        #expect(value["handle"]?.stringValue == "h_001")
        #expect(value["shown"]?.boolValue == true)

        let keeper = try #require(await w.ask(lang == "en" ? "how much coffee this month" : "这个月咖啡多少"))
        let shown = try #require(w.presenter.answers.first)
        #expect(shown.tool == .getSpending)
        #expect(shown.card.k == keeper.k)
        #expect(shown.card.big == keeper.big)
        // 总控 11-11（V2A 之后）：工具摆的这张卡与掌柜引擎那条路摆的是**同一张**（稿图 15）——
        // 原来比的是卡上那句 == `KeeperAnswer.text`（整句事实句）；现在比映射出来的卡：「**10 张** · 星巴克 7 张」、口径小字、「去咖啡铺 ›」。
        let mapped = KeeperChatMapper.answerParts(keeper, lang: lang).card
        #expect(shown.card.text == mapped.text)
        #expect(shown.card.text.bold == [lang == "en" ? "10 receipts" : "10 张"])
        #expect(shown.card.note == mapped.note)
        #expect(shown.card.note == KeeperCopy.spendNote(lang))
        #expect(shown.card.receiptIDs == keeper.receiptIDs)
        #expect(shown.card.total == 10)
        #expect(shown.card.more == mapped.more)               // 10 张 ≤ 20：没有「看全部」，卡底是「去咖啡铺 ›」
        #expect(shown.card.more?.title == (lang == "en" ? "To the Coffee shop ›" : "去咖啡铺 ›"))
        // 差额 = 卡上那句「比上月同期多 / 少 £x」用的那个数
        let diff = try #require(value["delta"]?["diff"]?.b3Number)
        let phrase = abs(diff) < 0.5 ? (lang == "en" ? "About the same" : "和上月同期差不多")
            : (lang == "en" ? KeeperMoney.whole(abs(diff), "GBP") : (diff > 0 ? "比上月同期多 " : "比上月同期少 ") + KeeperMoney.whole(abs(diff), "GBP"))
        #expect(keeper.text.contains(phrase))
        #expect(value["delta"]?["prev_range"]?["from"]?.stringValue == "2026-10-01")
        #expect(value["delta"]?["prev_range"]?["to"]?.stringValue == "2026-10-24")      // 上期同样天数：10.01 → 10.24
        #expect(value.renderedCount <= AssistantToolName.getSpending.maxResultChars)
        #expect(w.fingerprint() == before)
    }

    /// 上一期咖啡 = 掌柜「上个月呢」那张卡（FIXTURE §2：10 月咖啡 £96.00 · 19 张）；`show` 没给就不摆、不出 `shown`。
    @Test func lastPeriodCoffeeEqualsTheKeeper() async throws {
        let w = try B3World(afterEntry: true)
        defer { w.tearDown() }
        let value = try #require(await w.call(.getSpending, ["shop": "咖啡", "period": "last_period"]).b3Value)
        #expect(abs((gbp(value)?["total"]?.b3Number ?? 0) - 96.00) < 0.005)
        #expect(gbp(value)?["count"]?.intValue == 19)
        #expect(value["range"]?["to_today"] == nil)
        #expect(value["range"]?["to"]?.stringValue == "2026-10-31")
        #expect(value["limit_left"] == nil)                       // 额度只对本期
        #expect(value["shown"] == nil)
        #expect(w.presenter.answers.isEmpty)
        let engine = w.keeper()
        _ = await engine.handle("这个月咖啡多少", context: w.context)
        let last = try #require(await engine.handle("上个月呢", context: w.context).answer)
        #expect(last.big == KeeperMoney.exact(gbp(value)?["total"]?.b3Number ?? .nan, "GBP"))
    }

    // MARK: 月结单 · 首页

    /// 上一期全部 = 10 月的月结单（11 屏 £2,140 · 86 张）；本期 = 本期的活月结单；本期比上期同期 = 首页那一行的差额。
    @Test func periodTotalsEqualTheStatementAndTheHome() async throws {
        let w = try B3World()
        defer { w.tearDown() }
        let last = try #require(await w.call(.getSpending, ["period": "last_period"]).b3Value)
        let oct = try #require(KeeperCardDataBuilder.statement(period: "last_period", currency: "GBP", context: w.context, now: w.now, lang: w.lang))
        #expect(gbp(last)?["total"]?.b3Number == MoneyRounding.round(oct.total, to: "GBP"))
        // ⚠️ 夹具里 10 月那张已打的月结单是手写的稿图数据：`receiptCount: 86`，而它自己的八行张数加起来是 84（库里的小票也是 84 张）。
        //    接口给的是小票现数；张数拿月结单的行与引擎现算的预览对（同一个 `countsTowardSpending` 口径）。
        let stored = try #require(StatementEngine.statement(periodKey: "2026-10", currency: "GBP", context: w.context))
        #expect(gbp(last)?["count"]?.intValue == stored.lines.map(\.count).reduce(0, +))
        var env = PeriodEngine.Env.current
        env.now = w.now
        let preview = StatementEngine.preview(periodKey: "2026-10", currency: "GBP", env: env, context: w.context)
        #expect(gbp(last)?["count"]?.intValue == preview.receiptCount)
        #expect(gbp(last)?["total"]?.b3Number == MoneyRounding.round(preview.total, to: "GBP"))

        let this = try #require(await w.call(.getSpending, ["compare": "previous"]).b3Value)       // 默认 this_period
        let nov = try #require(KeeperCardDataBuilder.statement(period: "this_period", currency: "GBP", context: w.context, now: w.now, lang: w.lang))
        #expect(gbp(this)?["total"]?.b3Number == MoneyRounding.round(nov.total, to: "GBP"))
        #expect(gbp(this)?["count"]?.intValue == nov.count)
        let month = w.at { StreetEngine.month(currency: "GBP", context: w.context) }
        #expect(gbp(this)?["total"]?.b3Number == month.total)
        #expect(this["delta"]?["diff"]?.b3Number == month.deltaVsLastSamePeriod)
        #expect(this["delta"]?["cur"]?.stringValue == "GBP")
    }

    // MARK: 任意起止日期

    /// `from` / `to` 走搜索页的日期范围；数 = `PeriodEngine.spendingReceipts`（两头都含）。`to` 在未来 ⇒ 截到今天、`to_today`。
    @Test func arbitraryRangeEqualsSpendingReceipts() async throws {
        let w = try B3World()
        defer { w.tearDown() }
        let value = try #require(await w.call(.getSpending, ["from": "2026-11-03", "to": "2026-11-09", "compare": "previous"]).b3Value)
        let start = MockupFixture.date(2026, 11, 3, 0, 0), end = MockupFixture.date(2026, 11, 10, 0, 0)
        let rows = PeriodEngine.spendingReceipts(from: start, to: end, context: w.context)
        let expected = PeriodEngine.totalsByCurrency(rows, first: "GBP")
        let totals = value["totals"]?.arrayValue ?? []
        #expect(totals.count == expected.count)
        for (got, want) in zip(totals, expected) {
            #expect(got["cur"]?.stringValue == want.currency)
            #expect(got["total"]?.b3Number == want.total)
            #expect(got["count"]?.intValue == rows.filter { $0.currencyCode == want.currency }.count)
        }
        #expect(value["range"]?["kind"]?.stringValue == "custom")
        #expect(value["range"]?["to_today"] == nil)
        // 上一段 = 紧挨在前面、同样 7 天
        #expect(value["delta"]?["prev_range"]?["from"]?.stringValue == "2026-10-27")
        #expect(value["delta"]?["prev_range"]?["to"]?.stringValue == "2026-11-02")

        let open = try #require(await w.call(.getSpending, ["from": "2026-11-20", "to": "2026-12-05"]).b3Value)
        #expect(open["range"]?["to"]?.stringValue == "2026-11-24")
        #expect(open["range"]?["to_today"]?.boolValue == true)
        let cut = PeriodEngine.spendingReceipts(from: MockupFixture.date(2026, 11, 20, 0, 0), to: KeeperFacts.endOfToday(w.now),
                                                currency: "GBP", context: w.context)
        #expect(gbp(open)?["total"]?.b3Number == MoneyRounding.displaySum(cut.map(\.amount), times: 1, to: "GBP"))
        #expect(gbp(open)?["count"]?.intValue == cut.count)
    }

    // MARK: 分组

    @Test func groupsByShopMerchantMonthAndDay() async throws {
        let w = try B3World()
        defer { w.tearDown() }
        let byShop = try #require(await w.call(.getSpending, ["group_by": "shop"]).b3Value)
        let groups = byShop["groups"]?.arrayValue ?? []
        #expect(groups.count == 3)                                 // top 默认 3
        let totals = groups.map { $0["total"]?.b3Number ?? 0 }
        #expect(totals == totals.sorted(by: >))
        let other = try #require(byShop["other"])
        let sum = totals.reduce(0, +) + (other["total"]?.b3Number ?? 0)
        #expect(abs(sum - (gbp(byShop)?["total"]?.b3Number ?? 0)) < 0.005)   // 分组 + 其余 = 合计（同一个币种）
        let count = groups.compactMap { $0["count"]?.intValue }.reduce(0, +)
        #expect(count <= gbp(byShop)?["count"]?.intValue ?? 0)
        #expect(byShop["group_cur"] == nil)                         // 只有一个币种时不写

        let top10 = try #require(await w.call(.getSpending, ["group_by": "merchant", "top": 25, "period": "last_3_months"]).b3Value)
        #expect((top10["groups"]?.arrayValue?.count ?? 0) <= 10)
        #expect(top10.renderedCount <= AssistantToolName.getSpending.maxResultChars)

        let months = try #require(await w.call(.getSpending, ["group_by": "month", "period": "last_3_months", "top": 5]).b3Value)
        let keys = months["groups"]?.arrayValue?.compactMap { $0["key"]?.stringValue } ?? []
        #expect(keys == ["2026-09", "2026-10", "2026-11"])           // 按先后

        let days = try #require(await w.call(.getSpending, ["group_by": "day", "period": "this_period", "top": 2]).b3Value)
        let dayKeys = days["groups"]?.arrayValue?.compactMap { $0["key"]?.stringValue } ?? []
        #expect(dayKeys.count == 2)
        #expect(dayKeys.last == "2026-11-24")                       // 留最近的两天
        #expect(dayKeys == dayKeys.sorted())
        #expect((days["other"]?["groups"]?.intValue ?? 0) > 0)
    }

    // MARK: 多币种

    /// 10 月有日元街的小票：GBP 与 JPY 各一行、主币种在前，⛔ 不相加；分组按主币种并写明 `group_cur`；卡上另一种币种单说一句。
    @Test func currenciesAreNeverSummed() async throws {
        let w = try B3World()
        defer { w.tearDown() }
        let value = try #require(await w.call(.getSpending, ["period": "last_period", "group_by": "shop", "show": true]).b3Value)
        let totals = value["totals"]?.arrayValue ?? []
        #expect(totals.map { $0["cur"]?.stringValue } == ["GBP", "JPY"])
        let yenRows = PeriodEngine.spendingReceipts(from: MockupFixture.date(2026, 10, 1, 0, 0), to: MockupFixture.date(2026, 11, 1, 0, 0),
                                                    currency: "JPY", context: w.context)
        #expect(totals.last?["total"]?.b3Number == MoneyRounding.displaySum(yenRows.map(\.amount), times: 1, to: "JPY"))
        #expect(totals.last?["count"]?.intValue == yenRows.count)
        #expect(value["group_cur"]?.stringValue == "GBP")
        let card = try #require(w.presenter.answers.first?.card)
        #expect(card.big?.hasPrefix("£") == true)
        // 总控 11-11：问合计的卡大数旁边只印「N 张 · …」（稿图 15），别的币种那一句挪到口径小字后面（原来断言它在卡上那句里）。
        // 第五轮 R5A（稿图 187，UI-SPEC §3.24）：别的币种不再接在口径小字后面，在大数下面单起一行「另有 ¥… · N 张」（文59：不再说不和英镑相加）。
        #expect(card.note == KeeperCopy.spendNote("zh-Hans"))
        #expect(KeeperAnswerCurrencyCopy.alsoLine(card.others, "zh-Hans")?.hasSuffix(" 张") == true)
        #expect(card.text.text.contains("相加") == false)

        let yen = try #require(await w.call(.getSpending, ["period": "last_period", "currency": "JPY"]).b3Value)
        #expect(yen["totals"]?.arrayValue?.count == 1)
        #expect(yen["totals"]?.arrayValue?.first?["cur"]?.stringValue == "JPY")
    }

    // MARK: metric

    @Test func metricLastAndCount() async throws {
        let w = try B3World(afterEntry: true)
        defer { w.tearDown() }
        let last = try #require(await w.call(.getSpending, ["merchant": "星巴克", "metric": "last", "show": true]).b3Value)
        let row = try #require(last["last"])
        #expect(row["merchant"]?.stringValue == "星巴克")
        #expect(row["date"]?.stringValue == "2026-11-24")
        #expect(row["amount"]?.b3Number == 32)                      // 14:03 那张（今天晚些时候的也算，截到今天结束）
        #expect(Set(row.keys).isSubset(of: ["id", "date", "merchant", "amount", "dir", "cur", "shop", "kind", "tags", "note"]))
        let card = try #require(w.presenter.answers.last?.card)
        #expect(card.receiptIDs == [MockupFixture.IDs.afterStarbucks])
        #expect(card.big == "£32.00")

        let count = try #require(await w.call(.getSpending, ["shop": "咖啡", "metric": "count", "show": true]).b3Value)
        #expect(count["totals"]?.arrayValue?.first?["count"]?.intValue == 10)
        #expect(w.presenter.answers.last?.card.big == "10")
    }

    // MARK: 「看全部」

    /// 超过 20 张：卡底「看全部 N 张」去搜索页，搜索页那一份筛选算出来的张数 = 卡上的张数 = 接口的 count；`handle` 交给 B2 的读取同样数得出这个数。
    @Test func seeAllAndHandleCountTheSameReceipts() async throws {
        let w = try B3World()
        defer { w.tearDown() }
        let value = try #require(await w.call(.getSpending, ["period": "this_month", "show": true]).b3Value)
        let count = try #require(gbp(value)?["count"]?.intValue)
        #expect(count > 20)
        let card = try #require(w.presenter.answers.first?.card)
        #expect(card.total == count)
        #expect(card.receiptIDs.count == 20)
        let more = try #require(card.more)
        #expect(more.title == KeeperChatCopy.seeAll(count, w.lang))
        guard case .route(.search(let state?), let channel) = more.target else {
            Issue.record("「看全部」不是去搜索页")
            return
        }
        #expect(channel == .ledger)
        let found = SearchEngine.run(SearchModel.query(state, home: "GBP"), context: w.context)
        #expect(found.count == count)

        let handle = try #require(value["handle"]?.stringValue)
        // FX-D：find_receipts 的定义里没有 handle（它只给 show_receipts / propose_bulk_edit），多余的键现在回 invalid；
        // 原来这里借 find_receipts 认 handle 数张数，改成直接取回句柄存的那份筛选、走同一条查询（`AssistantReceiptQuery.run`）。
        #expect(await w.call(.findReceipts, ["handle": .string(handle), "limit": 0]).b3Code == "invalid")
        let saved = try #require(w.services.handles.get(handle, now: w.now))
        #expect(AssistantReceiptQuery.run(saved, ctx: w.ctx()).count == count)
    }

    // MARK: 出错

    @Test func rejectsWhatTheEngineCannotAnswer() async throws {
        let w = try B3World()
        defer { w.tearDown() }
        let all = await w.call(.getSpending, ["period": "all", "compare": "previous"])
        #expect(all.b3Code == "unsupported")
        #expect(await w.call(.getSpending, ["to": "2026-11-10", "compare": "previous"]).b3Code == "unsupported")
        // 没有 compare 时「全部时间」照常给数
        let allTime = try #require(await w.call(.getSpending, ["period": "all"]).b3Value)
        #expect(allTime["range"]?["kind"]?.stringValue == "all")
        #expect(allTime["range"]?["from"] == nil)

        for input: AssistantJSON in [
            ["group_by": "week"], ["metric": "average"], ["compare": "last_year"], ["top": 0], ["top": 2.5], ["top": "3"],
            ["show": "yes"], ["period": "this_period", "from": "2026-11-01"], ["from": "2026-02-30"],
            ["from": "2026-11-10", "to": "2026-11-01"], ["currency": "pounds"], ["period": "fortnight"], "how much",
        ] {
            let code = await w.call(.getSpending, input).b3Code
            if code != "invalid" { Issue.record("\(input.rendered()) 应回 invalid，实际 \(code ?? "ok")") }
        }
        let missing = await w.call(.getSpending, ["shop": "火星咖啡馆"])
        #expect(missing.b3Code == "not_found")
        #expect((missing.error?.candidates.count ?? 0) <= 3)
        // 这个接口没有的筛选参数（kinds / 金额区间）不漏进来：结果与不给一样。
        // 第四轮 W8（对方第一步审计 T4）起 text 是这个接口的参数了（全文条件，同 find_receipts 的搜法），不再算「漏进来」——
        // 它的数在 AIW8ChecklistTests.textMatchesTheWayFindReceiptsDoes。
        let plain = try #require(await w.call(.getSpending, [:]).b3Value)
        let noisy = try #require(await w.call(.getSpending, ["kinds": ["income"], "amount_min": 500]).b3Value)
        #expect(plain["totals"] == noisy["totals"])
    }

    // MARK: 上限 · 不写库

    @Test(arguments: ["zh-Hans", "en"])
    func staysWithinTheLimitAndNeverWrites(lang: String) async throws {
        let w = try B3World(lang: lang, power: true, afterEntry: true)
        defer { w.tearDown() }
        let before = w.fingerprint()
        let inputs: [AssistantJSON] = [
            [:], ["show": true], ["period": "last_12_months", "group_by": "merchant", "top": 10, "compare": "previous", "metric": "last"],
            ["period": "all", "group_by": "day", "top": 10], ["period": "last_period", "group_by": "shop", "top": 10, "compare": "previous"],
            ["shop": "Coffee", "compare": "previous", "show": true, "metric": "last"],
        ]
        for input in inputs {
            let value = try #require(await w.call(.getSpending, input, lang: lang).b3Value)
            let chars = value.renderedCount
            if chars > AssistantToolName.getSpending.maxResultChars { Issue.record("\(input.rendered()) 返回 \(chars) 字符") }
        }
        _ = await w.call(.getOverview, [:], lang: lang)
        _ = await w.call(.getBudget, ["scope": "power", "show": true], lang: lang)
        #expect(w.fingerprint() == before)
    }
}
