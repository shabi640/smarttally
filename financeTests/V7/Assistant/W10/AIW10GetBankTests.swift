//
//  AIW10GetBankTests.swift
//  financeTests · v7 AI 接口批第四轮 · 单元 W10 跟进二：get_bank 的三处返回（真模型带账本跑钱庄查数 45 句时答错的根子）
//
//  依据：`docs/v7/ai/win/data/mac-bank-asks-45-20261114.jsonl`（稿图夹具 + 种子：金库另补 5 个目标、其中 Laptop 存满；Lucas 欠我 €40）。
//  ① 金库：原来只回前 4 个目标（字符上限把后面的截了，`limit` 不管用、没有按名字找），存满的 Laptop 不在里头 ⇒
//     cat-1482「Which goals are complete?」答成一个都没存满、cat-1478「How far am I from my laptop goal?」答成找不到。
//  ② 欠条：`by_person` 跟着截（cat-0250 / 1803 只说了「另有 €40」，没点 Lucas）。
//  ③ `as_of` 查一个那时还没有欠条的人回 `{"count": 0, "settled": true}`（cat-1526「上个月阿明欠我多少」答成「已经全部结清」）。
//  跑法：`bash scripts/v7/test.sh financeTests/AIW10GetBankTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIW10GetBankTests {

    /// 评测种子里补的五个目标（`scripts/v7/ai/eval-tasks/win028.py` 的 WORLD_SEED）：名字、目标、存了多少、哪天存的。
    static let seededGoals: [(name: String, target: Double, saved: Double, day: (Int, Int, Int))] = [
        ("旅行基金", 2000, 600, (2026, 10, 12)),
        ("Japan trip", 3000, 900, (2026, 11, 5)),
        ("Laptop", 1000, 1000, (2026, 9, 14)),
        ("Emergency fund", 5000, 1200, (2026, 11, 12)),
        ("Holiday fund", 1500, 300, (2026, 10, 28)),
    ]

    /// 稿图夹具 + 五个目标（Laptop 存满）+ Lucas 欠我 €40。返回 Lucas 那张欠条的 id。
    @discardableResult
    static func seed(_ w: B4World) throws -> UUID {
        for g in seededGoals {
            let at = MockupFixture.date(g.day.0, g.day.1, g.day.2, 12, 0)
            try VaultEngine.addGoal(name: g.name, target: g.target, context: w.context, now: at)
            let goal = try #require(VaultEngine.goals(context: w.context).first { $0.name == g.name })
            try VaultEngine.save(goalID: goal.id, amount: g.saved, context: w.context, now: at)
        }
        let lucas = try IOUEngine.addIOU(.owedToMe, who: "Lucas", amount: 40, currency: "EUR",
                                         date: MockupFixture.date(2026, 11, 12, 12, 0), context: w.context, now: w.now)
        return try #require(lucas.entityIDs.first)
    }

    private func names(_ goals: AssistantJSON?) -> [String] {
        (goals?.arrayValue ?? []).compactMap { $0["name"]?.stringValue }
    }

    // MARK: - ① 金库

    /// 三种入参（对方那三题原样）：不给 limit 就全列 7 个，存满的 Laptop 带 `done`，另有不截的 `reached` 名单；顺序 = 金库页（`VaultEngine.goals`）。
    /// 中英两种界面一个样（原来按返回的字符长短截：中文回 5 个、英文回 4 个，英文里 Laptop 不在）。
    @Test(arguments: ["zh-Hans", "en"])
    func vaultListsEveryGoalAndMarksTheDoneOne(lang: String) async throws {
        let w = try B4World(lang: lang)
        defer { w.tearDown() }
        try Self.seed(w)
        let order = w.at { VaultEngine.goals(context: w.context) }.map(\.name)
        #expect(order.count == 7)
        for input: AssistantJSON in [["section": "vault"], ["section": "vault", "show": true]] {
            let vault = try #require(await w.call(.getBank, input).b4Value?["vault"])
            #expect(names(vault["goals"]) == order, "\(input.rendered()) → \(vault.rendered())")
            let laptop = vault["goals"]?.arrayValue?.first { $0["name"]?.stringValue == "Laptop" }
            #expect(laptop?["done"]?.boolValue == true, "\(vault.rendered())")
            #expect(vault["reached"]?.arrayValue?.compactMap(\.stringValue) == ["Laptop"], "\(vault.rendered())")
            #expect(vault["more"] == nil)
            // 行的样子只按个数定（7 个 ⇒ 短行、不带 id），两种语言一个样。
            #expect(vault["goals"]?.arrayValue?.allSatisfy { $0["id"] == nil && $0["saved"] != nil && $0["target"] != nil } == true)
            #expect(vault.renderedCount <= AssistantToolName.getBank.maxResultChars)
        }
    }

    /// `limit` 给了就真的管用：只列前几个，后面的给「还有几个、叫什么」。
    @Test func vaultLimitIsHonouredAndNamesTheRest() async throws {
        let w = try B4World(lang: "en")
        defer { w.tearDown() }
        try Self.seed(w)
        let order = w.at { VaultEngine.goals(context: w.context) }.map(\.name)
        let vault = try #require(await w.call(.getBank, ["limit": 5, "section": "vault"]).b4Value?["vault"])
        #expect(names(vault["goals"]) == Array(order.prefix(5)), "\(vault.rendered())")
        #expect(vault["more_goals"]?.arrayValue?.compactMap(\.stringValue) == Array(order.dropFirst(5)), "\(vault.rendered())")
    }

    /// 按名字找（照 `person` 的认法：折叠大小写 / 空格的整名）：「laptop」= Laptop，带 `done`；对不上回 not_found 带候选。
    @Test func vaultFindsAGoalByName() async throws {
        let w = try B4World(lang: "en")
        defer { w.tearDown() }
        try Self.seed(w)
        let vault = try #require(await w.call(.getBank, ["section": "vault", "goal": "laptop"]).b4Value?["vault"])
        #expect(names(vault["goals"]) == ["Laptop"], "\(vault.rendered())")
        #expect(vault["goals"]?.arrayValue?.first?["done"]?.boolValue == true)
        // 没给 section 时点了目标 = 看金库。
        let bare = try #require(await w.call(.getBank, ["goal": "Holiday fund"]).b4Value?["vault"])
        #expect(names(bare["goals"]) == ["Holiday fund"])
        // 对不上
        let missing = await w.call(.getBank, ["section": "vault", "goal": "boat"])
        #expect(missing.b4Code == "not_found")
        #expect(missing.error?.candidates.isEmpty == false)
        // 目标只配金库
        #expect(await w.call(.getBank, ["section": "ious", "goal": "laptop"]).b4Code == "invalid")
    }

    /// 截掉了也问得出哪些存满了：`limit: 1` 只列第一个，`reached` 照旧有 Laptop、`more_goals` 有它的名字。
    @Test func reachedSurvivesALimit() async throws {
        let w = try B4World(lang: "en")
        defer { w.tearDown() }
        try Self.seed(w)
        let vault = try #require(await w.call(.getBank, ["limit": 1, "section": "vault"]).b4Value?["vault"])
        #expect(vault["goals"]?.arrayValue?.count == 1)
        #expect(vault["reached"]?.arrayValue?.compactMap(\.stringValue) == ["Laptop"], "\(vault.rendered())")
        #expect(vault["more_goals"]?.arrayValue?.compactMap(\.stringValue).contains("Laptop") == true)
    }

    // MARK: - get_overview.bank 带上别的币种（cat-1091）

    /// 主币种那几个数照旧（逐张、不含欧元）；多一格 `other_currencies`，写法同 get_bank 的分币种合计，不相加。
    @Test func overviewBankMentionsOtherCurrencies() async throws {
        let w = try B4World(lang: "en")
        defer { w.tearDown() }
        try Self.seed(w)
        let registry = AssistantToolRegistry(tools: [AssistantToolGetOverview()])
        let value = try #require(await registry.call(name: "get_overview", input: ["sections": ["bank"]], ctx: w.ctx()).b4Value)
        let bank = try #require(value["bank"])
        #expect(bank["owed_to_me"]?.b4Number == 286)
        #expect(bank["open_ious"]?.intValue == 5)
        #expect(bank["other_currencies"]?.rendered() == #"{"owed_to_me":[{"cur":"EUR","n":1,"total":40}]}"#, "\(bank.rendered())")
        // 没有别的币种的欠条：不出这一格（W10 那一例的逐字节形状不变）。
        let plain = try B4World(lang: "en")
        defer { plain.tearDown() }
        let v2 = try #require(await registry.call(name: "get_overview", input: ["sections": ["bank"]], ctx: plain.ctx()).b4Value)
        #expect(v2["bank"]?["other_currencies"] == nil)
    }

    // MARK: - ② by_person 不跟着 limit 截

    /// 对方那一题原样（`{"dir":"owed_to_me","limit":3,"section":"ious","show":true}`）：名字要全，别的币种的人也在（带币种）；
    /// `limit` 只管 `rows`；摆的那张卡的行里也有 Lucas。
    @Test func byPersonNamesEveryoneIncludingOtherCurrencies() async throws {
        let w = try B4World(lang: "en")
        defer { w.tearDown() }
        let lucas = try Self.seed(w)
        let ious = try #require(await w.call(.getBank, ["dir": "owed_to_me", "limit": 3, "section": "ious", "show": true]).b4Value?["ious"])
        let people = (ious["by_person"]?.arrayValue ?? []).map { "\($0["who"]?.stringValue ?? "?") \($0["cur"]?.stringValue ?? "?")" }
        #expect(Set(people) == Set(["Li GBP", "Work GBP", "Ming GBP", "Zhou GBP", "Lucas EUR"]), "\(ious.rendered())")
        #expect((ious["rows"]?.arrayValue?.count ?? 0) <= 3)
        #expect(ious["more_people"] == nil)
        #expect(ious.renderedCount <= AssistantToolName.getBank.maxResultChars)
        let card = try #require(w.presenter.answers.last?.card)
        #expect(card.receiptIDs.contains(lucas), "卡上的行：\(card.receiptIDs)")
    }

    /// 急修（合流后整套单测里 `AIW2ReadFixTests.rowCapsMatchTheDescriptionsAndFit` 红：limit 99 钳到 5 只回了 0 行）：
    /// 先保钳后的 limit 行、再保人名 —— 夹具（32 位 id）+ Lucas 上 `limit: 5` 是 5 行，两个方向 6 个人也都在。
    @Test func fiveRowsAndEveryNameFit() async throws {
        let w = try B4World(lang: "en")
        defer { w.tearDown() }
        try Self.seed(w)
        let ious = try #require(await w.call(.getBank, ["section": "ious", "limit": 99]).b4Value?["ious"])
        #expect(ious["rows"]?.arrayValue?.count == AssistantToolGetBank.maxRows, "\(ious.rendered())")
        #expect(ious["by_person"]?.arrayValue?.count == 6, "\(ious.rendered())")
        #expect(ious["more_people"] == nil)
        #expect(ious.renderedCount <= AssistantToolName.getBank.maxResultChars)
    }

    /// 人多到放不下（大账本：夹具 + Lucas + 60 个人各借出一张，再加 3 个人的欧元欠条）：先后是 合计 > 人名 > 明细行 ——
    /// 各币种的合计与张数永远给全；行先少（给 `more_rows`），行都没了还放不下才少给人（给 `more_people`）；中英一个样。
    @Test(arguments: ["zh-Hans", "en"])
    func tooManyPeopleKeepsTotalsThenNamesThenRows(lang: String) async throws {
        let w = try B4World(lang: lang)
        defer { w.tearDown() }
        try Self.seed(w)
        for i in 0..<60 {
            try IOUEngine.addIOU(.owedToMe, who: "Person \(i)", amount: Double(10 + i), date: w.now, context: w.context, now: w.now)
        }
        for i in 0..<3 {
            try IOUEngine.addIOU(.owedToMe, who: "Euro \(i)", amount: 5, currency: "EUR", date: w.now, context: w.context, now: w.now)
        }
        let ious = try #require(await w.call(.getBank, ["section": "ious", "limit": 5]).b4Value?["ious"])
        #expect(ious.renderedCount <= AssistantToolName.getBank.maxResultChars)
        // 合计全：两个方向、每个币种的数与张数 = 钱庄页黑块（IOUEngine.summary）
        for code in ["GBP", "EUR"] {
            let s = w.at { IOUEngine.summary(currency: code, context: w.context, now: w.now) }
            #expect(ious["owed_to_me"]?.b4Entry(code)?["n"]?.intValue == s.owedCount, "\(code)：\(ious.rendered())")
            #expect(abs((ious["owed_to_me"]?.b4Entry(code)?["total"]?.b4Number ?? .nan) - s.owedToMe) < 0.005)
        }
        #expect(ious["i_owe"]?.b4Entry("GBP")?["n"]?.intValue == 1)
        // 人放不下 ⇒ 行已经先让完了；人名列多少、还有几个说清楚
        let rows = ious["rows"]?.arrayValue ?? []
        let shown = ious["by_person"]?.arrayValue?.count ?? 0
        let morePeople = ious["more_people"]?.intValue ?? 0
        #expect(morePeople > 0, "这个大小应该放不下全部人名：\(ious.renderedCount) 字符")
        #expect(rows.isEmpty, "人名被截了，行应该先让完：\(rows.count) 行")
        #expect(ious["more"]?.boolValue == true)
        #expect(ious["more_rows"]?.intValue == ious["count"]?.intValue)
        // 按人 × 币种 × 方向：英镑欠我的 4 人（小李 · 公司 · 阿明 · 小周）+ 60 人，欧元 Lucas + 3 人，我欠小王 1 人（Sam 结清了不在）
        #expect(shown + morePeople == 4 + 60 + 1 + 3 + 1, "人数：\(shown) + \(morePeople)")
        #expect(shown > 0)
    }

    // MARK: - ③ 那时还没有过 ≠ 有过、结清了

    /// 对方那一题原样（cat-1526）：阿明的第一张欠条 11.22 才有，10.31 那天还没有 —— 不许说结清了，给第一张是哪天。
    @Test func asOfBeforeTheFirstIOUIsNotSettled() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        let ious = try #require(await w.call(.getBank, ["as_of": "2026-10-31", "dir": "owed_to_me", "limit": 3, "person": "阿明",
                                                        "section": "ious", "show": true]).b4Value?["ious"])
        #expect(ious["settled"] == nil, "\(ious.rendered())")
        #expect(ious["never"]?.boolValue == true, "\(ious.rendered())")
        #expect(ious["first_iou"]?.stringValue == "2026-11-22", "\(ious.rendered())")
        #expect(ious["count"]?.intValue == 0)
        #expect(ious["other_dir"] == nil, "两个方向那天都没有过：\(ious.rendered())")
    }

    /// 有过、结清了的照旧是 `settled`（Sam：11.22 借出、11.23 还清）；不带 as_of 时只在问的那个方向从来没有过 ⇒ `never`，不是 `settled`。
    @Test func settledAndNeverStayApart() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        let sam = try #require(await w.call(.getBank, ["person": "Sam", "section": "ious"]).b4Value?["ious"])
        #expect(sam["settled"]?.boolValue == true, "\(sam.rendered())")
        #expect(sam["never"] == nil)
        // 小王只有「我欠他」的欠条：问「小王欠我的」= 这个方向从来没有过；跟进三起另一个方向还挂着 ⇒ 不是 never，给 other_dir（见下面 ④ 那几条）。
        let wang = try #require(await w.call(.getBank, ["person": "小王", "dir": "owed_to_me", "section": "ious"]).b4Value?["ious"])
        #expect(wang["settled"] == nil, "\(wang.rendered())")
        #expect(wang["never"] == nil, "\(wang.rendered())")
        #expect(wang["other_dir"] != nil, "\(wang.rendered())")
        #expect(wang["first_iou"] == nil)
    }

    // MARK: - ④ 跟进三：点了方向、这个方向一张挂着的都没有 ⇒ 把另一个方向的情形回出来（other_dir）

    /// 另一个方向还挂着：小王只有「我欠他」£300，问「小王欠我多少」（dir: owed_to_me）。
    /// 改前回 `{"count":0,"never":true}`，模型说成「和小王没有欠条」。
    @Test func otherDirectionStillOpenIsNamed() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        let ious = try #require(await w.call(.getBank, ["person": "小王", "dir": "owed_to_me", "section": "ious"]).b4Value?["ious"])
        #expect(ious.rendered() == #"{"basis":"per_iou","count":0,"other_dir":{"count":1,"dir":"i_owe","total":[{"cur":"GBP","total":300}]}}"#,
                "\(ious.rendered())")
    }

    /// 另一个方向有几种币种：分开给、不相加（主币种在前，其余按币种码）。
    @Test func otherDirectionKeepsCurrenciesApart() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        try IOUEngine.addIOU(.iOwe, who: "小王", amount: 15, currency: "EUR", date: MockupFixture.date(2026, 11, 20, 12, 0),
                             context: w.context, now: w.now)
        let ious = try #require(await w.call(.getBank, ["person": "小王", "dir": "owed_to_me", "section": "ious"]).b4Value?["ious"])
        #expect(ious["other_dir"]?.rendered() == #"{"count":2,"dir":"i_owe","total":[{"cur":"GBP","total":300},{"cur":"EUR","total":15}]}"#,
                "\(ious.rendered())")
        #expect(ious["never"] == nil)
    }

    /// 另一个方向有过、都结清了：Sam 只有一张借出、已还清，问「我欠 Sam 多少」（dir: i_owe）。
    @Test func otherDirectionSettledSaysSettled() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        let ious = try #require(await w.call(.getBank, ["person": "Sam", "dir": "i_owe", "section": "ious"]).b4Value?["ious"])
        #expect(ious.rendered() == #"{"basis":"per_iou","count":0,"other_dir":{"count":0,"dir":"owed_to_me","settled":true}}"#,
                "\(ious.rendered())")
        // 这个方向有过、结清了，另一个方向从来没有过：照旧 settled，不出 other_dir。
        let back = try #require(await w.call(.getBank, ["person": "Sam", "dir": "owed_to_me", "section": "ious"]).b4Value?["ious"])
        #expect(back.rendered() == #"{"basis":"per_iou","count":0,"settled":true}"#, "\(back.rendered())")
    }

    /// 两个方向都从来没有过（as_of 那天）⇒ 照旧 never + first_iou，不出 other_dir；
    /// 另一个方向那天之后才有的不算（as_of 的口径不回退）；那天之前就挂着的照 as_of 那天回 other_dir。
    @Test func asOfAppliesToTheOtherDirectionToo() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        let input: AssistantJSON = ["as_of": "2026-10-31", "dir": "owed_to_me", "person": "阿明", "section": "ious"]
        try IOUEngine.addIOU(.iOwe, who: "阿明", amount: 10, date: MockupFixture.date(2026, 11, 20, 12, 0), context: w.context, now: w.now)
        let later = try #require(await w.call(.getBank, input).b4Value?["ious"])
        #expect(later.rendered() == #"{"basis":"per_iou","count":0,"first_iou":"2026-11-22","never":true}"#, "\(later.rendered())")
        try IOUEngine.addIOU(.iOwe, who: "阿明", amount: 12.5, date: MockupFixture.date(2026, 10, 15, 12, 0), context: w.context, now: w.now)
        let before = try #require(await w.call(.getBank, input).b4Value?["ious"])
        #expect(before.rendered() == #"{"basis":"per_iou","count":0,"other_dir":{"count":1,"dir":"i_owe","total":[{"cur":"GBP","total":12.5}]}}"#,
                "\(before.rendered())")
        // 不带 as_of：现在两张都挂着。
        let current = try #require(await w.call(.getBank, ["dir": "owed_to_me", "person": "阿明", "section": "ious"]).b4Value?["ious"])
        #expect(current["count"]?.intValue == 1, "阿明本来就欠我 £24：\(current.rendered())")
        let mine = try #require(await w.call(.getBank, ["dir": "i_owe", "person": "阿明", "section": "ious"]).b4Value?["ious"])
        #expect(mine["count"]?.intValue == 2 && mine["other_dir"] == nil, "\(mine.rendered())")
    }
}
