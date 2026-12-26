//
//  AIW5PromptReplayTests.swift
//  financeTests · v7 AI 接口批 · 第四轮 W5：联网掌柜的静态规则（清单 C1、C2；对方提示词 E3（第五版 → E2 → E3）+ H6 + 各单元要的句子）
//  与帮助检索的重放（对方实测的 1,888 条 help_search 调用，`docs/v7/ai/win/data/win-help-search-calls-20261113.jsonl`）。
//
//  先红后绿：只用改之前就有的口子（`AssistantPrompt.rules`、注册表里的 `help_search`、`AssistantHelpIndex.search`），改前跑是红的。
//  重放的各步数字：设了环境变量 `W5_REPLAY_OUT`（跑的时候在外面写 `TEST_RUNNER_W5_REPLAY_OUT=<文件>`）就把各步的比例写成 JSON。
//  跑法：`bash scripts/v7/test.sh financeTests/AIW5PromptReplayTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIW5PromptReplayTests {

    private func rules() throws -> String { try #require(AssistantPrompt.rules) }

    // MARK: 静态规则

    /// 清单 C1：中文术语表（中文在前、英文放括号、写明别把英文名留在句子里）；W5 加的「账本」与核过界面叫法的几个。
    /// 对方实测：上线的提示词下「把 11 月 8 号的摊补收了」被读成收钱（去读欠条和报销），带术语表的第五版就对（WIN W1a 复查第二节）。
    @Test func rulesCarryTheChineseGlossary() throws {
        let rules = try rules()
        #expect(rules.contains("When you reply in Chinese, call things what the app calls them and do not leave the English name in the sentence"))
        for term in ["电力 (Power", "收摊 (close up)", "补收 (", "账本 (Ledger)", "日结单 (day slip)", "封 (seal)", "保修柜 (", "补记 (",
                     "钱庄 (Bank)", "金库 (Vault)", "固定账单 (fixed bill)", "回执 (History)", "掌柜 (the Keeper)"] {
            #expect(rules.contains(term), "术语表里没有「\(term)」")
        }
        #expect(rules.contains("The basis names are for you only"))
    }

    /// 清单 C2：`expired` 进了状态表；对方 E3 的几句（用户 11-13 的裁定：单价乘数量掌柜自己乘、三周前是那一整周；
    /// 币种照 RULINGS H4-95：「块」跟主币种、「元」按人民币、都不问 —— E3 = E2 只换了这一段，「卡上改」那半句删了，草稿上换不了币种）。
    @Test func rulesCarryRevisionE3() throws {
        let rules = try rules()
        #expect(rules.contains("expired: the card timed out and nothing was written"))
        #expect(rules.contains("When the user logs something with an amount in 块 and names no currency, it is in the home currency."))
        // 第五批 W19（RULINGS H5-111「元」的记忆）：「元」那一句改成照上下文头的 `yuan_cur`（App 算好的那一种）；「块」那半句与「都不问」不动。
        #expect(rules.contains("An amount in 元 with no currency named is in yuan_cur from the context line. Do not ask which currency in either case."))
        #expect(rules.contains("Chinese yuan: pass CNY") == false)
        #expect(rules.contains("if that is wrong the user changes it on the card") == false)
        #expect(rules.contains("Ask about the currency only for a bare ¥ sign."))
        #expect(rules.contains("draft the receipt with the product as the amount and put the working in the note; the user corrects the card if it is wrong"))
        #expect(rules.contains("Only when a price is per weight, volume or distance and no quantity is given"))
        #expect(rules.contains("means the whole Monday-to-Sunday week that many weeks before the current one"))
        #expect(rules.contains("Never use ask_choice to get consent for a change"))
    }

    /// 对方的 H6：返回的节里没写明答案，就说帮助里没写，不拿相关的内容去猜。
    /// 总控追加（11-13 深夜，对方不带裁判比了三种写法）：原句（"or nothing it returns states the answer … do not guess from related text"）
    /// 让模型在帮助里有答案的题上也更爱说「没写」⇒ 先照节里写的答，只有问到的那一点没提才说没写。
    @Test func rulesSayAHelpGapIsNotFilledByGuessing() throws {
        let rules = try rules()
        #expect(rules.contains("call help_search first and answer from what it returns, never from memory. Answer from what the returned sections say."))
        #expect(rules.contains("If they say nothing about the exact point asked, say the help doesn't cover that point; never fill the gap with a guess."))
        #expect(rules.contains("never fill the gap with a guess. If it returns nothing, say the help doesn't cover it."))
        #expect(rules.contains("or nothing it returns states the answer") == false)
        #expect(rules.contains("do not guess from related text") == false)
    }

    /// 总控追加（对方 21:1x）：点名的自然月按那个月的日子查（结账日不是 1 号时 last_period ≠ 10 月）；只有用户知道的日子先问或按名字搜，
    /// 别把旅行 / 事件的名字当成店或商户传（对方实测有一次传了 shop: "Lisbon trip"）。
    /// 对方真 Claude 实测（`win-two-sentences-20261113.jsonl`）：「上个月花了多少」原来一次 last_period 一次 last_month ⇒ 「这个月」「上个月」都写明是账期。
    @Test func rulesPinNamedMonthsAndVagueStretches() throws {
        let rules = try rules()
        #expect(rules.contains("\"This month\" and \"last month\" (这个月, 上个月) mean the current and the previous billing period;"))
        #expect(rules.contains("a month the user names (10 月, October) means that calendar month"))
        #expect(rules.contains("never this_period or last_period"))
        #expect(rules.contains("never pass a trip or event name as a shop or merchant"))
    }

    /// W2-NOTES ④ 第 2 条（两个方向都有时用 by_dir，不说带符号的净额；行金额是正数、方向看 dir 那半句工具说明里有了）；
    /// W3-NOTES ⑦ 三条（auto_saved、超过 3 张卡先说、invalid 里让问用户的就问）。「超过 3 张卡」那句原来写宽了（一句话报五笔账，一步并排五张草稿是想要的走法），
    /// 照对方实测过的写法改成：一句话报几样就一步各一张；只有一步一张、要超过 3 步的活（批量办不了的贴纸）才先说。
    @Test func rulesCarryTheSentencesOtherUnitsAskedFor() throws {
        let rules = try rules()
        #expect(rules.contains("When a result has by_dir, give each direction from it rather than the signed net."))
        #expect(rules.contains("if it has auto_saved, which vault goal the money went to"))
        #expect(rules.contains("When the user lists several things to log or change in one message, propose them all in the same step, one card each."))
        #expect(rules.contains("if a job would take more than 3 such steps (for example a tag that bulk edit can't set, on many receipts), say so first instead of proposing them one by one."))
        #expect(rules.contains("if it would take more than 3 cards") == false)
        #expect(rules.contains("if it says to ask the user, ask instead of filling it in yourself"))
    }

    /// RULINGS H3-91：欠条逐张算、两个方向不相抵；提示词里不出现「按人轧净」那套口径（W2-NOTES ④ 第 1、3 条不采纳）。
    @Test func rulesNeverNetIOUs() throws {
        let rules = try rules()
        #expect(rules.contains("the two directions are never netted"))
        #expect(rules.contains("per_person") == false)
        #expect(rules.contains("netted into one") == false)
    }

    /// 第 10 条的两句是对方在真模型上量过的原文（WIN-077，2026-11-15：252 遍、504 次调用，不带裁判），一个字不改：
    /// · 回话语言：界面是中文的用户只打「店名 + 数字」，原来 24 遍里 6 遍得到英文回话，这一句 23 遍里 0 遍
    ///   （它先试的「太短看不出就照 lang」不管用：24 遍里对 19 遍）；
    /// · 按钮的叫法：中文回话里出现英文按钮名，原来 51 遍里 13 遍，加了这一句之后三种写法共 135 遍里 0 遍。
    /// ⚠️ 没管的一种：用户的整句话和 `lang` 不是一种语言时回话语言不稳（四种写法各只量了 4 遍），这一批不动。
    @Test func rule10CarriesTheMeasuredReplyLanguageAndButtonNames() throws {
        let rules = try rules()
        #expect(rules.contains("Reply in the language of the user's words (Chinese or English; a message of only names and numbers has no language, then use lang) in a plain, factual, friendly voice."))
        #expect(rules.contains("掌柜 (the Keeper), 付款 / 记上 / 好 (the buttons Pay / Log / OK)."))
    }

    /// 前缀每个字都要钱：十条、不超过 11,100 字符（改前 5,745，对方 E3 8,790，W5 定稿 9,619，总控追加换三句之后 9,949，W5c 指到 W8 的现成的数之后 10,454，
    /// WIN-029 规则 3 加「除了 X」那一句之后 10,648，第五批 W19 把「元」那一句换成照 `yuan_cur` 之后 10,570，
    /// 第 10 条换上对方 WIN-077 量过的两句（回话语言、按钮的叫法，共多 110）之后 10,680）。
    /// 护栏原来是 10,000：W8 给工具加了一批现成的数（比去年同期 / 任意一段、日均、几家店一起、除了某几家、收回与还出、已还、汇率），
    /// 规则里不指路模型不会用、照旧自己加减；那几句压到最短也放不进一万，总控 11-14 准放宽（上限 11,000），取够用的整数。
    /// 10,500 → 10,700（总控 11-14，WIN-029）：对方真 API 复测，「除了打车…」第一步用 exclude_shop 从 0 / 17 到 14 / 16；那一句是对方测过的原文、一个字不改，放不进 10,500。
    /// 10,700 → 11,100（2026-11-18 加不点名那一句 +322 → 11,002，总控准；那一句是所有者点过头的原文，不改字）。
    /// 代价：每多 1,000 字符约多 250 个词元，在缓存的前缀里。
    @Test func rulesStayTenAndWithinTheCharacterGuard() throws {
        let rules = try rules()
        let numbered = rules.split(separator: "\n").filter { line in
            guard let dot = line.firstIndex(of: ".") else { return false }
            return line[..<dot].allSatisfy(\.isNumber) && line.first?.isNumber == true
        }
        #expect(numbered.count == 10)
        #expect(rules.count <= 11_100, "\(rules.count) 字符")
    }

    /// W5c（W8-NOTES ⑤ 第 1–4 条，W5-NOTES ⑩ 第 1–4 条）：把模型指到工具现成的数上 —— 差额、日均、几家店一起、除了某几家、收回 / 还出、已还、
    /// 「≈」折算都从工具拿、照着报；既不是店也不是商户的一类东西先按字查（`get_spending.text`），查不到再读整家店并说明（替换规则 3 原来那句）；
    /// 标记都要有的用 `find_receipts.tags_all` 再把 handle 交给 `show_receipts`。句子里写到的参数名逐个对着工具定义核（定义里没有就红）。
    @Test func rulesPointAtTheReadyMadeFigures() throws {
        let rules = try rules()
        #expect(rules.contains("Do not add, subtract, average, convert, project or estimate. Quote the tools' ready-made figures and never work them out yourself: delta.diff from get_spending compare (previous, year_ago, range), per_day, shops with by_shop, exclude_shop (all but some shops), get_bank's got_back and paid_back, repaid on IOU rows, and get_exchange_rate's ≈ values, which are reference only: say ≈, never add them to home-currency amounts, and give rate_day when stale."))
        #expect(rules.contains("try get_spending text with the user's word; if nothing matches, read the shop that covers it and say the figure is that whole shop; do not add up several searches."))
        #expect(rules.contains("read the shop that covers it with get_spending and say in your reply that the figure is that whole shop") == false)
        #expect(rules.contains("Never put more than 3 receipt rows in a reply. Receipts that must carry several marks at once: find_receipts with tags_all, then show_receipts with its handle."))

        let definitions = try #require(AssistantToolCatalog.definitions?.arrayValue)
        func properties(_ tool: String) -> [String: AssistantJSON] {
            definitions.first { $0["name"]?.stringValue == tool }?["input_schema"]?["properties"]?.objectValue ?? [:]
        }
        let spending = properties("get_spending")
        for name in ["compare", "shops", "exclude_shop", "text"] { #expect(spending[name] != nil, "get_spending 没有 \(name)") }
        let compare = (spending["compare"]?["enum"]?.arrayValue ?? []).compactMap(\.stringValue)
        for value in ["previous", "year_ago", "range"] { #expect(compare.contains(value), "compare 没有 \(value)：\(compare)") }
        #expect(properties("find_receipts")["tags_all"] != nil)
        #expect(properties("show_receipts")["handle"] != nil)
        #expect(definitions.contains { $0["name"]?.stringValue == "get_exchange_rate" })
        #expect(definitions.contains { $0["name"]?.stringValue == "get_bank" })
    }

    // MARK: 帮助检索的重放

    private struct Call: Decodable { var query: String; var limit: Int?; var area: String? }
    private struct Row: Decodable {
        var q: String
        var lang: String
        var phrasing: String
        var help_search_calls: [Call]
        var expected_sections: [String]?
    }

    private static var repoRoot: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
    }

    private static func phoneLang(_ tag: String) -> String { tag == "zh" ? "zh-Hans" : "en" }
    private static func textLang(_ text: String) -> String {
        text.unicodeScalars.contains { $0.value >= 0x4E00 && $0.value <= 0x9FFF } ? "zh-Hans" : "en"
    }
    private static func clip(_ text: String) -> String { String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80)) }
    private static func union(_ lists: [[String]]) -> [String] {
        var out: [String] = []
        for list in lists { for id in list where !out.contains(id) { out.append(id) } }
        return out
    }
    private static func interleave(_ a: [String], _ b: [String], limit: Int) -> [String] {
        var out: [String] = []
        for i in 0..<max(a.count, b.count) {
            if i < a.count, !out.contains(a[i]) { out.append(a[i]) }
            if i < b.count, !out.contains(b[i]) { out.append(b[i]) }
        }
        return Array(out.prefix(limit))
    }

    /// 改之前的 `help_search`：按手机语言的索引、带 area、limit 照模型给的（没给 = 1）、每节第一段、合计 1,500 字符封顶。
    private static func before(_ index: AssistantHelpIndex, _ row: Row, _ call: Call, area: Bool, limit: Int?) -> [String] {
        let hits = index.search(clip(call.query), limit: limit ?? call.limit ?? 1, area: area ? call.area : nil, lang: phoneLang(row.lang))
        var rows: [AssistantJSON] = []
        var ids: [String] = []
        for hit in hits {
            let candidate = rows + [hit.json]
            if rows.isEmpty == false, AssistantJSON.object(["hits": .array(candidate)]).renderedCount > 1_500 { break }
            rows = candidate
            ids.append(hit.id)
        }
        return ids
    }

    /// 1,888 条里有 1,883 条带着「应该命中的节」：逐步算返回的节里有没有它。改前的 App 是 75.7%（与对方用 Python 版索引算的相同）。
    @Test func replayingTheWindowsCallsFindsTheSectionMoreOften() async throws {
        let url = Self.repoRoot.appendingPathComponent("docs/v7/ai/win/data/win-help-search-calls-20261113.jsonl")
        let text = try String(contentsOf: url, encoding: .utf8)
        let rows = try text.split(separator: "\n").map { try JSONDecoder().decode(Row.self, from: Data($0.utf8)) }
            .filter { ($0.expected_sections ?? []).isEmpty == false }
        #expect(rows.count == 1_883)

        let index = AssistantHelpIndex.bundled
        let container = try SharedModelContainer.makeInMemoryContainer()
        let context = ModelContext(container)
        let services = AssistantServices(handles: AssistantHandleStore(), help: index, eval: AssistantEvalState())
        let registry = AssistantToolRegistry(tools: AssistantHelpTools.tools)
        func tool(_ row: Row, _ call: Call, limit: Int?) async -> [String] {
            var input: [String: AssistantJSON] = ["query": .string(call.query)]
            if let limit = limit ?? call.limit { input["limit"] = .number(Double(limit)) }
            let ctx = AssistantToolContext(modelContext: context, now: Date(timeIntervalSince1970: 1_800_000_000),
                                           lang: Self.phoneLang(row.lang), utterance: row.q, services: services)
            let result = await registry.call(name: "help_search", input: .object(input), ctx: ctx)
            return (result.value?["hits"]?.arrayValue ?? []).compactMap { $0["id"]?.stringValue }
        }

        // 各步（前五步只看节的 id，与对方的表同一个做法；后两步是改完的 App 真的会回的东西：整节、3,000 字符封顶）
        var variants: [(name: String, got: [[String]])] = []
        variants.append(("改前（手机语言的索引 · 带 area · limit 照给 · 第一段 · 1,500 封顶）",
                         rows.map { r in Self.union(r.help_search_calls.map { Self.before(index, r, $0, area: true, limit: nil) }) }))
        variants.append(("不看 area", rows.map { r in Self.union(r.help_search_calls.map { Self.before(index, r, $0, area: false, limit: nil) }) }))
        variants.append(("不看 area · 固定 3 节",
                         rows.map { r in Self.union(r.help_search_calls.map { c in
                             index.search(Self.clip(c.query), limit: 3, lang: Self.phoneLang(r.lang)).map(\.id) }) }))
        variants.append(("+ 按查询的文字选索引",
                         rows.map { r in Self.union(r.help_search_calls.map { c in
                             index.search(Self.clip(c.query), limit: 3, lang: Self.textLang(c.query)).map(\.id) }) }))
        variants.append(("+ 用户原话也查一次 · 交替取 3 节（模型的在前）",
                         rows.map { r in Self.union(r.help_search_calls.map { c in
                             Self.interleave(index.search(Self.clip(c.query), limit: 3, lang: Self.textLang(c.query)).map(\.id),
                                             index.search(Self.clip(r.q), limit: 3, lang: Self.textLang(r.q)).map(\.id), limit: 3) }) }))
        var toolRecorded: [[String]] = []
        var toolThree: [[String]] = []
        for r in rows {
            var a: [[String]] = []
            var b: [[String]] = []
            for c in r.help_search_calls {
                a.append(await tool(r, c, limit: nil))
                b.append(await tool(r, c, limit: 3))
            }
            toolRecorded.append(Self.union(a))
            toolThree.append(Self.union(b))
        }
        variants.append(("工具本身 · limit 照模型当时给的（多数是 2）", toolRecorded))
        variants.append(("工具本身 · limit 都给 3", toolThree))

        func rate(_ got: [[String]], _ phrasing: String?) -> (hit: Int, n: Int) {
            var hit = 0, n = 0
            for (r, ids) in zip(rows, got) where phrasing == nil || r.phrasing == phrasing {
                n += 1
                if ids.contains(where: (r.expected_sections ?? []).contains) { hit += 1 }
            }
            return (hit, n)
        }
        var report: [AssistantJSON] = []
        for v in variants {
            let all = rate(v.got, nil), seen = rate(v.got, "in_index_keys"), unseen = rate(v.got, "unseen")
            report.append(["step": .string(v.name), "all": .array([.number(Double(all.hit)), .number(Double(all.n))]),
                           "in_index_keys": .array([.number(Double(seen.hit)), .number(Double(seen.n))]),
                           "unseen": .array([.number(Double(unseen.hit)), .number(Double(unseen.n))])])
        }
        if let out = ProcessInfo.processInfo.environment["W5_REPLAY_OUT"], out.isEmpty == false {
            try? AssistantJSON.object(["rows": .number(Double(rows.count)), "steps": .array(report)]).renderedData()
                .write(to: URL(fileURLWithPath: out))
        }

        // 「改前」那一步用的是现在打包的帮助数据（W5 加了检索键、改了挂靠），所以不钉 1,425；各步的实数写在 W5-NOTES。
        let first = rate(variants[0].got, nil)
        let recorded = rate(toolRecorded, nil), three = rate(toolThree, nil)
        #expect(recorded.hit > first.hit, "工具（limit 照给）\(recorded.hit) 不比改前 \(first.hit) 多")
        #expect(Double(recorded.hit) / Double(recorded.n) >= 0.88, "工具（limit 照给）\(recorded.hit) / \(recorded.n)")
        #expect(Double(three.hit) / Double(three.n) >= 0.92, "工具（limit 3）\(three.hit) / \(three.n)")
    }
}
