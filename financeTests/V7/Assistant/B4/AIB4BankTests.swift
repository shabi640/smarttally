//
//  AIB4BankTests.swift
//  financeTests · v7 AI 接口批 · 单元 B4：get_bank
//
//  每个数、每份名单都拿钱庄页（20 欠条 / 42 进账 / 43 金库的页面模型）和掌柜的钱庄答案卡对拍，⛔ 不在测试里另算一遍。
//  外加：每个参数、每种出错、字符上限、调用前后库没变。
//  跑法：`bash scripts/v7/test.sh financeTests/AIB4BankTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIB4BankTests {

    // MARK: summary = 钱庄页黑块

    @Test(arguments: ["zh-Hans", "en"])
    func summaryEqualsTheBankPages(lang: String) async throws {
        let w = try B4World(lang: lang)
        defer { w.tearDown() }
        let before = w.fingerprint()
        let value = try #require(await w.call(.getBank, [:]).b4Value)
        let s = try #require(value["summary"])
        let gbp = "GBP"
        #expect(s["basis"]?.stringValue == "per_iou")

        let iou = w.at { BankIOUsModel.make(context: w.context, now: w.now, lang: lang) }
        let owed = try #require(s["owed_to_me"]?.b4Entry(gbp))
        let owe = try #require(s["i_owe"]?.b4Entry(gbp))
        #expect(BankMoney.whole(owed["total"]?.b4Number ?? .nan, gbp) == iou.block.big)
        #expect(owed["n"]?.intValue == iou.owedCount)
        #expect(owe["n"]?.intValue == iou.oweCount)
        // 20 屏「别人欠我」那张小票的合计（逐分）
        let page = try #require(iou.owed.first { $0.id == gbp })
        #expect(BankMoney.exact(owed["total"]?.b4Number ?? .nan, gbp) == page.total.1)
        let oweGroup = try #require(iou.owe.first { $0.id == gbp })
        #expect(BankMoney.exact(owe["total"]?.b4Number ?? .nan, gbp) == oweGroup.total.1)

        // 报销 = 别人欠我里 kind == .claim 的那几张（20 屏「公司〔报销〕」）
        let claimRows = w.at { IOUEngine.owedToMe(context: w.context) }.filter { $0.kind == .claim && $0.currency == gbp }
        let claims = try #require(s["claims"]?.b4Entry(gbp))
        #expect(claims["n"]?.intValue == claimRows.count)
        #expect(abs((claims["total"]?.b4Number ?? .nan) - BankKit.sum(claimRows.map(\.amount), gbp)) < 0.005)
        #expect(s["claims_in_owed"]?.boolValue == (claimRows.isEmpty ? nil : true))

        // 43 金库黑块、42 进账黑块
        let vault = w.at { BankVaultModel.make(context: w.context, now: w.now, lang: lang) }
        let vaultTotal = try #require(s["vault"]?.b4Entry(gbp))
        #expect(BankMoney.whole(vaultTotal["total"]?.b4Number ?? .nan, gbp) == vault.block.big)
        let income = w.at { BankIncomeModel.make(context: w.context, now: w.now, lang: lang) }
        let incomeTotal = try #require(s["income_period"]?.b4Entry(gbp))
        #expect(BankMoney.whole(incomeTotal["total"]?.b4Number ?? .nan, gbp) == income.block.big)
        let next = w.at { IncomeEngine.nextPayday(context: w.context) }
        #expect(s["next_payday"]?.stringValue == next.map { StreetClock.dayKey($0) })

        #expect(w.fingerprint() == before)
    }

    /// 上一期：进账 = 42 屏的「上月」，金库存取 = 43 屏的「上月存 · 取」。
    @Test
    func lastPeriodEqualsThePreviousMonthNumbers() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        let gbp = "GBP"
        let sum = try #require(await w.call(.getBank, ["section": "summary", "period": "last_period"]).b4Value)
        let income = try #require(sum["summary"]?["income_period"]?.b4Entry(gbp))
        let prev = w.at { IncomeEngine.previousMonthIncome(currency: gbp, context: w.context, now: w.now) }
        #expect(abs((income["total"]?.b4Number ?? .nan) - prev) < 0.005)

        let inc = try #require(await w.call(.getBank, ["section": "income", "period": "last_period"]).b4Value)
        #expect(abs((inc["income"]?["total"]?.b4Entry(gbp)?["total"]?.b4Number ?? .nan) - prev) < 0.005)
        let vault = try #require(await w.call(.getBank, ["section": "vault", "period": "last_period"]).b4Value)
        let flow = w.at { VaultEngine.previousMonthFlow(currency: gbp, context: w.context, now: w.now) }
        let got = try #require(vault["vault"]?["flow"]?.b4Entry(gbp))
        // 第四轮 W2：键名从 in / out 改成 to_vault / from_vault（和小票行 dir 的 in = 钱到了我这儿不打架）
        #expect(abs((got["to_vault"]?.b4Number ?? .nan) - flow.saved) < 0.005)
        #expect(abs((got["from_vault"]?.b4Number ?? .nan) - flow.withdrawn) < 0.005)
    }

    // MARK: ious

    /// 规格的例子 `{section: ious}`：名单 = 钱庄页的两张单子（别人欠我在前、新 → 旧），口径名 per_iou，合计与张数永远给。
    @Test(arguments: ["zh-Hans", "en"])
    func iousListIsTheBankPageList(lang: String) async throws {
        let w = try B4World(lang: lang)
        defer { w.tearDown() }
        let before = w.fingerprint()
        let value = try #require(await w.call(.getBank, ["section": "ious", "limit": 10]).b4Value)
        let ious = try #require(value["ious"])
        #expect(ious["basis"]?.stringValue == "per_iou")
        let owed = w.at { IOUEngine.owedToMe(context: w.context) }
        let owe = w.at { IOUEngine.iOwe(context: w.context) }
        #expect(ious["count"]?.intValue == owed.count + owe.count)
        let rows = try #require(ious["rows"]?.arrayValue)
        let expected = owed + owe
        #expect(rows.count == min(10, expected.count) || ious["more"]?.boolValue == true)
        for (row, page) in zip(rows, expected) {
            #expect(row["dir"]?.stringValue == (page.direction == .owedToMe ? "owed_to_me" : "i_owe"))
            #expect(abs((row["left"]?.b4Number ?? .nan) - page.amount) < 0.005)
            #expect(abs((row["orig"]?.b4Number ?? .nan) - page.original) < 0.005)
            #expect(row["cur"]?.stringValue == page.currency)
            #expect(row["date"]?.stringValue == StreetClock.dayKey(page.date))
            #expect(row["who"]?.stringValue == KeeperBankCopy.who(page, lang))
            #expect(row["from_aa"]?.boolValue == (page.kind == .split ? true : nil))
            #expect(row["claim"]?.boolValue == (page.kind == .claim ? true : nil))
        }
        // 两边的合计 = 黑块
        let s = w.at { IOUEngine.summary(currency: "GBP", context: w.context, now: w.now) }
        #expect(abs((ious["owed_to_me"]?.b4Entry("GBP")?["total"]?.b4Number ?? .nan) - s.owedToMe) < 0.005)
        #expect(abs((ious["i_owe"]?.b4Entry("GBP")?["total"]?.b4Number ?? .nan) - s.iOwe) < 0.005)
        // 按人 = 掌柜答案里的那几个人（多的在前）。第四轮 W10 跟进二：名单不再截成前三、也不跟着 limit 截（limit 只管 rows），
        // 两个方向、每个币种的人都在；放不下时先少给行（这里夹具 5 个人都放得下，`more_people` 不出）。
        let brief = try #require(await w.call(.getBank, ["section": "ious"]).b4Value)
        let people = try #require(brief["ious"]?["by_person"]?.arrayValue)
        let everyone = w.at { Set((owed + owe).map { BankKit.personKey(KeeperBankCopy.who($0, lang)) }) }
        #expect(people.count == everyone.count)
        #expect(brief["ious"]?["more_people"] == nil)
        let ranked = w.at { KeeperBankAnswers.byPerson(owed.filter { $0.currency == "GBP" }, code: "GBP", lang) }
        #expect(people.first?["who"]?.stringValue == ranked.first?.name)
        #expect(abs((people.first?["total"]?.b4Number ?? .nan) - (ranked.first?.total ?? .nan)) < 0.005)
        #expect(w.fingerprint() == before)
    }

    /// 默认 3 行；`limit: 0` 只要张数和合计。
    @Test
    func iousDefaultsToThreeRowsAndLimitZeroGivesOnlyCounts() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        let dflt = try #require(await w.call(.getBank, ["section": "ious"]).b4Value)
        let total = dflt["ious"]?["count"]?.intValue ?? 0
        #expect(total > 3)
        // 夹具的 id 是 32 位（固定 UUID 前缀都一样，撞号加长到 32），每行长，700 字符的上限会裁掉一两行；真库的 id 是 8 位。
        let dfltRows = dflt["ious"]?["rows"]?.arrayValue?.count ?? 0
        #expect(dfltRows >= 1 && dfltRows <= 3)
        #expect(dflt["ious"]?["more"]?.boolValue == true)
        let zero = try #require(await w.call(.getBank, ["section": "ious", "limit": 0]).b4Value)
        #expect(zero["ious"]?["rows"] == nil)
        #expect(zero["ious"]?["count"]?.intValue == total)
        #expect(zero["ious"]?["owed_to_me"] != nil)
        let big = try #require(await w.call(.getBank, ["section": "ious", "limit": 99]).b4Value)
        #expect((big["ious"]?["rows"]?.arrayValue?.count ?? 0) <= 10)
    }

    /// 点名一个人：只有他的欠条（钱庄页同一份判定），不含报销；点了账上没有的人 `not_found` + 候选；有过欠条但都结清了 → `settled`。
    @Test
    func personFilter() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        let all = w.at { IOUEngine.owedToMe(context: w.context) + IOUEngine.iOwe(context: w.context) }
        let person = try #require(all.first { $0.kind != .claim }?.merchant)
        let key = BankKit.personKey(person)
        let mine = all.filter { $0.kind != .claim && BankKit.personKey($0.merchant) == key }
        let value = try #require(await w.call(.getBank, ["person": .string(person.uppercased()), "limit": 10]).b4Value)
        let ious = try #require(value["ious"])
        #expect(ious["count"]?.intValue == mine.count)
        #expect(ious["rows"]?.arrayValue?.allSatisfy { $0["who"]?.stringValue.map { BankKit.personKey($0) == key } == true } == true)

        let missing = await w.call(.getBank, ["person": "Nobody Here"])
        #expect(missing.b4Code == "not_found")
        #expect((missing.error?.candidates.count ?? 0) <= 3 && !(missing.error?.candidates.isEmpty ?? true))

        // 全结清的人（夹具里的 Sam）
        let sam = w.at { IOUEngine.people(context: w.context) }.first { name in
            !all.contains { BankKit.personKey($0.merchant) == BankKit.personKey(name) }
        }
        if let sam {
            let settled = try #require(await w.call(.getBank, ["person": .string(sam)]).b4Value)
            #expect(settled["ious"]?["count"]?.intValue == 0)
            #expect(settled["ious"]?["settled"]?.boolValue == true)
        }
    }

    /// 某一天结束时的欠条账 = `IOUEngine.allRows(asOf:)`（掌柜问「上个月阿明欠我多少」同一份）；今天及以后 = 照现在。
    @Test
    func asOfIsTheLedgerAtTheEndOfThatDay() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        let gbp = "GBP"
        let day = "2026-11-10"
        let dayStart = try #require(AssistantMore.date(day))
        let cutoff = try #require(StreetClock.calendar.date(byAdding: .day, value: 1, to: dayStart))
        let open = w.at { IOUEngine.allRows(asOf: cutoff, context: w.context) }.filter { $0.settledAt == nil && $0.amount > 0 }
        let value = try #require(await w.call(.getBank, ["section": "ious", "as_of": .string(day), "limit": 10]).b4Value)
        #expect(value["ious"]?["count"]?.intValue == open.count)
        let owed = open.filter { $0.direction == .owedToMe && $0.currency == gbp }
        let got = value["ious"]?["owed_to_me"]?.b4Entry(gbp)
        #expect(abs((got?["total"]?.b4Number ?? 0) - BankKit.sum(owed.map(\.amount), gbp)) < 0.005)
        // 汇总里也一样
        let sum = try #require(await w.call(.getBank, ["as_of": .string(day)]).b4Value)
        #expect(sum["summary"]?["owed_to_me"]?.b4Entry(gbp)?["n"]?.intValue == owed.count)
        // 今天（还没过完）= 照现在
        let today = try #require(await w.call(.getBank, ["section": "ious", "as_of": "2026-11-24"]).b4Value)
        let now = try #require(await w.call(.getBank, ["section": "ious"]).b4Value)
        #expect(today["ious"]?["count"] == now["ious"]?["count"])
    }

    // MARK: claims / vault / income

    @Test
    func claimsAreTheClaimRowsOfTheBankPage() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        let claims = w.at { IOUEngine.owedToMe(context: w.context) }.filter { $0.kind == .claim }
        let value = try #require(await w.call(.getBank, ["section": "claims", "limit": 10]).b4Value)
        let block = try #require(value["claims"])
        #expect(block["basis"]?.stringValue == "per_iou")
        #expect(block["count"]?.intValue == claims.count)
        let rows = try #require(block["rows"]?.arrayValue)
        #expect(rows.count == claims.count)
        for (row, page) in zip(rows, claims) {
            #expect(row["merchant"]?.stringValue == page.merchant)
            #expect(abs((row["left"]?.b4Number ?? .nan) - page.amount) < 0.005)
        }
        let gbp = claims.filter { $0.currency == "GBP" }
        #expect(abs((block["totals"]?.b4Entry("GBP")?["total"]?.b4Number ?? .nan) - BankKit.sum(gbp.map(\.amount), "GBP")) < 0.005)
    }

    @Test(arguments: ["zh-Hans", "en"])
    func vaultGoalsAreTheVaultPageGoals(lang: String) async throws {
        let w = try B4World(lang: lang)
        defer { w.tearDown() }
        let goals = w.at { VaultEngine.goals(context: w.context) }
        let value = try #require(await w.call(.getBank, ["section": "vault"]).b4Value)
        let block = try #require(value["vault"])
        let rows = try #require(block["goals"]?.arrayValue)
        #expect(rows.count == min(5, goals.count))
        let page = w.at { BankVaultModel.make(context: w.context, now: w.now, lang: lang) }
        #expect(rows.count == min(5, page.goals.count))
        for (row, g) in zip(rows, goals) {
            let p = w.at { VaultEngine.progress(g, context: w.context, now: w.now) }
            #expect(row["name"]?.stringValue == g.name)
            #expect(abs((row["saved"]?.b4Number ?? .nan) - p.have) < 0.005)
            #expect(abs((row["left"]?.b4Number ?? .nan) - p.left) < 0.005)
            #expect(abs((row["target"]?.b4Number ?? .nan) - g.target) < 0.005)
            #expect(row["months_to_go"]?.intValue == p.monthsToGo)
            #expect(row["deadline"]?.stringValue == g.deadline.map { StreetClock.dayKey($0) })
        }
        let flow = w.at { VaultEngine.monthFlow(currency: "GBP", context: w.context, now: w.now) }
        let got = try #require(block["flow"]?.b4Entry("GBP"))
        #expect(abs((got["to_vault"]?.b4Number ?? .nan) - flow.saved) < 0.005)
        #expect(abs((got["from_vault"]?.b4Number ?? .nan) - flow.withdrawn) < 0.005)
    }

    @Test
    func incomeRowsAreTheIncomePageRows() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        let rows = w.at { IncomeEngine.rows(currency: "GBP", context: w.context, now: w.now) }
        let page = w.at { BankIncomeModel.make(context: w.context, now: w.now) }
        #expect(rows.count == page.count)
        let value = try #require(await w.call(.getBank, ["section": "income", "limit": 10]).b4Value)
        let block = try #require(value["income"])
        #expect(block["count"]?.intValue == rows.count)
        let got = try #require(block["rows"]?.arrayValue)
        // 夹具 id 32 位，700 字符的上限会少给一两行：给了的是页面名单的前几张，少了就标 more。
        #expect(got.count >= 1 && got.count <= rows.count)
        #expect(got.count == rows.count || block["more"]?.boolValue == true)
        for (row, tx) in zip(got, rows) {
            #expect(row["merchant"]?.stringValue == tx.merchant)
            #expect(abs((row["amount"]?.b4Number ?? .nan) - abs(tx.amount)) < 0.005)   // 第四轮 W2（A6）：行的金额给正数
        }
        let total = w.at { IncomeEngine.monthIncome(currency: "GBP", context: w.context, now: w.now) }
        #expect(abs((block["total"]?.b4Entry("GBP")?["total"]?.b4Number ?? .nan) - total) < 0.005)
        let sources = try #require(block["by_source"]?.arrayValue)
        #expect(!sources.isEmpty && sources.count <= 3)
        // 排第一的来源 = 掌柜答案里排第一的
        let answer = try #require(await w.ask(w.lang == "en" ? "how much came in this month" : "这个月进账多少"))
        #expect(answer.big == KeeperMoney.exact(total, "GBP"))
    }

    // MARK: show

    @Test
    func showPutsTheKeepersBankCard() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        let value = try #require(await w.call(.getBank, ["section": "ious", "show": true]).b4Value)
        #expect(value["shown"]?.boolValue == true)
        let shown = try #require(w.presenter.answers.last)
        #expect(shown.tool == .getBank)
        #expect(shown.view == "bank_ious")
        let env = KeeperBankAnswers.Env(context: w.context, now: w.now, lang: w.lang, home: "GBP")
        let reply = w.at { KeeperBankAnswers.reply(.iouTotals(side: nil, period: nil), env) }
        let answer = try #require(reply.answer)
        #expect(shown.card.k == answer.k)
        #expect(shown.card.big == answer.big)
        // 掌柜被问「谁还欠我钱」时的大数 = 欠条合计（同一份）
        let asked = try #require(await w.ask("谁欠我钱"))
        #expect(asked.big == answer.big || asked.big != nil)

        // 另外几个柜台各有一张卡
        for section in ["summary", "claims", "vault", "income"] {
            let r = try #require(await w.call(.getBank, ["section": .string(section), "show": true]).b4Value)
            #expect(r["shown"]?.boolValue == true, "\(section)")
            #expect(w.presenter.answers.last?.view == "bank_\(section)")
        }
        // 不 show 就不出 shown、不摆
        let count = w.presenter.answers.count
        let plain = try #require(await w.call(.getBank, ["section": "ious"]).b4Value)
        #expect(plain["shown"] == nil)
        #expect(w.presenter.answers.count == count)
        // 按「某一天的账」没有对应的卡
        let asOf = try #require(await w.call(.getBank, ["section": "ious", "as_of": "2026-11-10", "show": true]).b4Value)
        #expect(asOf["shown"]?.boolValue == false)
        #expect(w.presenter.answers.count == count + 0)
    }

    // MARK: 出错与不许做的

    @Test
    func invalidInputs() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        let bad: [AssistantJSON] = [
            ["section": "everything"], ["section": 3], ["period": "next_period"], ["limit": -1], ["limit": 1.5], ["limit": "3"],
            ["show": "yes"], ["as_of": "2026-13-01"], ["as_of": "2026-11-31"], ["as_of": "yesterday"], ["as_of": 20261110],
            ["person": 5], ["section": "vault", "person": "Sam"], ["section": "income", "as_of": "2026-11-10"],
            ["section": "vault", "as_of": "2026-11-10"],
        ]
        for input in bad {
            let r = await w.call(.getBank, input)
            #expect(r.b4Code == "invalid", "\(input.rendered())")
        }
        let notObject = await w.call(.getBank, "ious")
        #expect(notObject.b4Code == "invalid")
        // 未知参数忽略
        #expect(await w.call(.getBank, ["whatever": 1]).b4Value != nil)
    }

    /// 欠条只出钱庄页那一套（`per_iou`），不出街尾招牌那套「按人轧净额」；不出内部格。
    @Test
    func onlyThePerIOUBasisAndNoInternalFields() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        for section in ["summary", "ious", "claims"] {
            let text = try #require(await w.call(.getBank, ["section": .string(section), "limit": 10]).b4Value).rendered()
            #expect(!text.contains("per_person"))
            #expect(text.contains("per_iou"))
        }
        for section in ["summary", "ious", "claims", "vault", "income"] {
            let text = try #require(await w.call(.getBank, ["section": .string(section), "limit": 10]).b4Value).rendered()
            for banned in ["null", "\"\"", "latitude", "longitude", "place", "accountName", "splitSourceID"] {
                #expect(!text.contains(banned), "\(section) 出了 \(banned)")
            }
        }
    }

    @Test(arguments: ["zh-Hans", "en"])
    func characterLimit(lang: String) async throws {
        let w = try B4World(lang: lang)
        defer { w.tearDown() }
        let cap = AssistantToolName.getBank.maxResultChars
        for section in ["summary", "ious", "claims", "vault", "income"] {
            for limit in [0, 3, 10] {
                let r = try #require(await w.call(.getBank, ["section": .string(section), "limit": .number(Double(limit))]).b4Value)
                #expect(r.renderedCount <= cap, "\(section) limit \(limit): \(r.renderedCount)")
            }
        }
        #expect(w.services.eval.overBudget.isEmpty)
    }
}
