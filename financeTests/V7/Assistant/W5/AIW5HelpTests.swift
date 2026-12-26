//
//  AIW5HelpTests.swift
//  financeTests · v7 AI 接口批 · 第四轮 W5：帮助（清单 A7、A8、C4；对方帮助整轮测试的 H1–H5；这一轮改了行为、帮助要跟着说准的几处）
//
//  先红后绿：这些用例只用改之前就有的口子（注册表里的 `help_search` / `help_get`、`AssistantHelpIndex.bundled`），
//  在改之前的代码上跑是红的，改完是绿的（实数见 docs/v7/ai/W5-NOTES.md）。
//  跑法：`bash scripts/v7/test.sh financeTests/AIW5HelpTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

@MainActor
private struct W5World {
    let container: ModelContainer
    let context: ModelContext
    let services: AssistantServices
    let registry: AssistantToolRegistry

    /// `help` 不给 = 随 App 打包的那一份（参数用可选型：默认参数不在主 actor 上求值，直接写 `= .bundled` 会报隔离的警告）。
    init(help: AssistantHelpIndex? = nil) throws {
        container = try SharedModelContainer.makeInMemoryContainer()
        context = ModelContext(container)
        services = AssistantServices(handles: AssistantHandleStore(), help: help ?? .bundled, eval: AssistantEvalState())
        registry = AssistantToolRegistry(tools: AssistantHelpTools.tools)
    }

    /// `said` = 用户这一句原话（工具循环里就是 `ctx.utterance`）；`lang` = 手机的语言。
    func call(_ name: AssistantToolName, _ input: AssistantJSON, lang: String = "zh-Hans", said: String = "") async -> AssistantToolResult {
        let ctx = AssistantToolContext(modelContext: context, now: Date(timeIntervalSince1970: 1_800_000_000), lang: lang,
                                       utterance: said, services: services)
        return await registry.call(name: name.rawValue, input: input, ctx: ctx)
    }

    func ids(_ input: AssistantJSON, lang: String = "zh-Hans", said: String = "") async -> [String] {
        let result = await call(.helpSearch, input, lang: lang, said: said)
        return (result.value?["hits"]?.arrayValue ?? []).compactMap { $0["id"]?.stringValue }
    }
}

@Suite(.v7Serial) @MainActor
struct AIW5HelpTests {

    private static func wholeText(_ id: String, _ lang: String) -> String {
        guard let section = AssistantHelpIndex.bundled.section(id) else { return "" }
        return section.paras.map { $0.body.text(lang) }.joined(separator: "\n")
    }

    private static func allText(_ id: String, _ lang: String) -> String {
        guard let section = AssistantHelpIndex.bundled.section(id) else { return "" }
        return ([section.title.text(lang)] + section.paras.map { $0.body.text(lang) }).joined(separator: "\n")
    }

    // MARK: A7 / H4 按查询的文字选索引，不按手机语言

    /// 清单 A7：手机是英文、用中文问「结账日怎么改」，改前一条都搜不到（只查英文索引）；反过来也一样。
    @Test func aQuestionFindsItsSectionWhateverThePhoneLanguage() async throws {
        let w = try W5World()
        let zhOnEnglishPhone = await w.ids(["query": "结账日怎么改"], lang: "en", said: "结账日怎么改")
        #expect(zhOnEnglishPhone.contains("period.set_billing_day"), "英文手机问中文：\(zhOnEnglishPhone)")
        let enOnChinesePhone = await w.ids(["query": "how do I change the month start"], lang: "zh-Hans",
                                           said: "how do I change the month start")
        #expect(enOnChinesePhone.contains("period.set_billing_day"), "中文手机问英文：\(enOnChinesePhone)")
    }

    /// 返回的字跟着用户说话的语言（答句也是这个语言，规则第 10 条）：英文手机上问中文，拿到的是中文那一份。
    @Test func theTextComesBackInTheLanguageTheUserWrote() async throws {
        let w = try W5World()
        let result = await w.call(.helpSearch, ["query": "结账日怎么改"], lang: "en", said: "结账日怎么改")
        let hit = try #require(result.value?["hits"]?.arrayValue?.first { $0["id"]?.stringValue == "period.set_billing_day" })
        let title = hit["title"]?.stringValue ?? ""
        let zhTitle = AssistantHelpIndex.bundled.section("period.set_billing_day")?.title.zh ?? "?"
        #expect(title == zhTitle, "标题：\(title)")
    }

    // MARK: H1 每节给全部段落

    @Test func aHitCarriesTheWholeSection() async throws {
        let w = try W5World()
        let result = await w.call(.helpSearch, ["query": "结账日在哪设"], said: "结账日在哪设")
        let hit = try #require(result.value?["hits"]?.arrayValue?.first)
        let id = try #require(hit["id"]?.stringValue)
        let section = try #require(AssistantHelpIndex.bundled.section(id))
        #expect(section.paras.count >= 2, "这一节只有一段，量不出来：\(id)")
        let text = hit["text"]?.stringValue ?? ""
        #expect(text == Self.wholeText(id, "zh-Hans"), "\(id) 只给了：\(text.prefix(80))")
        #expect(hit["next_part"] == nil)
    }

    /// 单次上限 3,000 字符（`AssistantHelpIndex.searchCharLimit`）：中英各种问法、给满 3 节，一次都不超；第一节一定在。
    @Test func aSearchNeverExceedsThreeThousandCharacters() async throws {
        let w = try W5World()
        var checked = 0
        for query in ["结账日", "怎么记一笔", "电力", "导出", "App 锁", "收摊", "欠条怎么还", "固定账单", "保修", "快捷指令", "AA 怎么分",
                      "how do I log a receipt", "what is power", "settle an IOU", "split a bill", "vault goals", "statement",
                      "widgets", "undo", "keeper online"] {
            for lang in ["zh-Hans", "en"] {
                let result = await w.call(.helpSearch, ["query": .string(query), "limit": 3], lang: lang, said: query)
                let value = try #require(result.value, "\(query)")
                if value.renderedCount > 3_000 { Issue.record("\(query)（\(lang)）：\(value.renderedCount) 字符") }
                checked += 1
            }
        }
        #expect(checked == 40)
    }

    /// 整节放不下时按段截：第一节一定整节在（它本身放得下）；后面的放不下整节就只放前几段、标 `next_part`，`help_get` 取得到那一段。
    @Test func aSectionThatDoesNotFitIsCutByParagraphAndPointsAtTheNextPart() async throws {
        // 每节 4 段、每段 300 字：一节整节约 1,250 字符 ⇒ 前两节整节放得下，第三节只剩四五百字符，只放得下第一段。
        func long(_ id: String, _ word: String) -> AssistantHelpSection {
            let para = String(repeating: "\(word) 这是很长的一段说明。", count: 40)
            let paras = (0..<4).map { i in AssistantHelpSection.Para(label: nil, body: AssistantHelpText(zh: String(("\(i)" + para).prefix(300)),
                                                                                                      en: "long \(word) part \(i)")) }
            return AssistantHelpSection(id: id, area: "settings", title: AssistantHelpText(zh: "长节 \(word)", en: "Long \(word)"),
                                        paras: paras, page: nil, removed: false, keysZh: ["长节 \(word)", "很长"], keysEn: ["long"], related: [])
        }
        // 另放十节不相干的：只有三节的索引里「很长」节节都有，idf 太低、过不了总分下限（量过：三节时一条都搜不到）。
        let fillers = (0..<10).map { i in
            AssistantHelpSection(id: "w5.f\(i)", area: "settings", title: AssistantHelpText(zh: "别的 \(i)", en: "Other \(i)"),
                                 paras: [.init(label: nil, body: AssistantHelpText(zh: "不相干的话 \(i)。", en: "unrelated \(i)"))],
                                 page: nil, removed: false, keysZh: ["别的事情 \(i)"], keysEn: ["other \(i)"], related: [])
        }
        let index = AssistantHelpIndex(sections: [long("w5.a", "甲"), long("w5.b", "乙"), long("w5.c", "丙")] + fillers)
        let w = try W5World(help: index)
        let result = await w.call(.helpSearch, ["query": "很长", "limit": 3], said: "很长")
        let value = try #require(result.value)
        #expect(value.renderedCount <= 3_000, "\(value.renderedCount) 字符")
        let hits = value["hits"]?.arrayValue ?? []
        #expect(hits.count == 3, "\(hits.count) 节")
        #expect(hits.prefix(2).allSatisfy { $0["next_part"] == nil }, "前两节该是整节")
        let cut = try #require(hits.first { $0["next_part"] != nil }, "没有一节标 next_part")
        let id = try #require(cut["id"]?.stringValue)
        let next = try #require(cut["next_part"]?.intValue)
        let section = try #require(index.section(id))
        let shown = section.paras.prefix(next - 1).map { $0.body.zh }.joined(separator: "\n")
        #expect(cut["text"]?.stringValue == shown)
        let part = await w.call(.helpGet, ["id": .string(id), "part": .number(Double(next))])
        #expect(part.value?["text"]?.stringValue == section.paras[next - 1].body.zh)
    }

    // MARK: H2 area 不当硬过滤；工具定义里没有这个参数

    @Test func areaIsIgnoredNotUsedAsAFilterNorRejected() async throws {
        let w = try W5World()
        let narrowed = await w.ids(["query": "结账日", "area": "removed"], said: "结账日")
        #expect(narrowed.contains("period.set_billing_day"), "带了 area 还是只在那一块里找：\(narrowed)")
        let unknown = await w.call(.helpSearch, ["query": "结账日", "area": "nope"], said: "结账日")
        #expect(unknown.isError == false, "area 取值不认识就回了 invalid：\(unknown.json.rendered())")
        // 定义外的别的键照旧拦（门没被绕开）
        let extra = await w.call(.helpSearch, ["query": "结账日", "zz_extra": true], said: "结账日")
        #expect(extra.error?.code == .invalid)
    }

    @Test func theToolDefinitionTakesQueryAndLimitOnly() throws {
        let definitions = try #require(AssistantToolCatalog.definitions?.arrayValue)
        let search = try #require(definitions.first { $0["name"]?.stringValue == "help_search" })
        let properties = search["input_schema"]?["properties"]?.objectValue ?? [:]
        #expect(Set(properties.keys) == ["query", "limit"], "\(properties.keys.sorted())")
        let limit = properties["limit"]?["description"]?.stringValue ?? ""
        #expect(limit.contains("default 3"), "limit：\(limit)")
        let query = properties["query"]?["description"]?.stringValue ?? ""
        #expect(query.contains("word for word") && query.contains("Do not translate"), "query：\(query)")
    }

    // MARK: H3 用户原话也查一次，与模型的查询交替合并（模型的在前）

    @Test func theUsersOwnWordsAreSearchedToo() async throws {
        let w = try W5World()
        // 模型给的查询什么都撞不上；用户原话「怎么改结账日」撞得上 ⇒ 照样拿到那一节。
        let fromSaid = await w.ids(["query": "zzqx wvvb"], lang: "en", said: "怎么改结账日")
        #expect(fromSaid.contains("period.set_billing_day"), "\(fromSaid)")
        // 两边各撞一节：模型的第一名在前，用户原话的第一名在第二。
        let modelFirst = await w.ids(["query": "怎么设个 App 锁"], said: "结账日在哪设")
        #expect(modelFirst.first == "removed.app_lock", "\(modelFirst)")
        #expect(modelFirst.dropFirst().first == "period.set_billing_day", "\(modelFirst)")
    }

    // MARK: H5 limit 默认 3

    @Test func withoutALimitThreeSectionsComeBack() async throws {
        let w = try W5World()
        let ids = await w.ids(["query": "撤销"], said: "撤销")
        #expect(ids.count == 3, "\(ids)")
        let one = await w.ids(["query": "撤销", "limit": 1], said: "撤销")
        #expect(one.count == 1, "给了 limit 1 照给：\(one)")
    }

    // MARK: 「掌柜管不了的事」照旧只回它（R2-M2 那条没被合并弄坏）

    @Test func offTopicStillComesBackAlone() async throws {
        let w = try W5World()
        for q in ["今天天气怎么样", "帮我订一张去巴黎的机票", "比特币现在多少钱"] {
            let ids = await w.ids(["query": .string(q)], said: q)
            #expect(Set(ids).isSubset(of: ["keeper.off_topic"]), "「\(q)」：\(ids)")
        }
    }

    // MARK: C4 覆盖：问掌柜能干什么落到「管不了的事」；6 个问题搜不到（核实：6 个都是空的，其中 4 个这一节里有答案）

    @Test func askingWhatTheKeeperCanDoFindsThatSection() async throws {
        let w = try W5World()
        let what = await w.ids(["query": "掌柜能帮我做什么？"], said: "掌柜能帮我做什么？")
        #expect(what.first == "keeper.what_i_can_do", "\(what)")
        let open = await w.ids(["query": "掌柜能帮我开一个新分类吗？"], said: "掌柜能帮我开一个新分类吗？")
        let first = open.first ?? "nil"
        #expect(["keeper.what_i_can_do", "keeper.points_elsewhere"].contains(first), "\(open)")
        let english = await w.ids(["query": "Can I ask how much I owe someone?"], lang: "en", said: "Can I ask how much I owe someone?")
        #expect(english.isEmpty == false && english != ["keeper.off_topic"], "\(english)")
    }

    @Test func questionsThatFoundNothingNowReachTheSectionThatAnswersThem() async throws {
        let w = try W5World()
        let cases = [("怎么改成白色背景？", "language.follows_system"), ("存满了会怎样", "vault.goals"),
                     ("还多了怎么办", "iou.settle"), ("排店的时候为什么会轻震？", "settings.sound_haptics")]
        for (q, id) in cases {
            let ids = await w.ids(["query": .string(q)], said: q)
            #expect(ids.contains(id), "「\(q)」：\(ids)")
        }
    }

    // MARK: A8 帮助里写着掌柜只会指路（那是没联网的掌柜）

    @Test func whatTheKeeperCanDoSaysWhatItDoesOnlineAndOnTheDevice() {
        for id in ["keeper.what_i_can_do", "keeper.points_elsewhere"] {
            let zh = Self.allText(id, "zh-Hans")
            let en = Self.allText(id, "en").lowercased()            // 英文里「On-device」在句首是大写
            #expect(zh.contains("联网") && zh.contains("没联网"), "\(id) 中文没分两种：\(zh.prefix(120))")
            #expect(en.contains("online") && en.contains("on-device"), "\(id) English doesn't split the two: \(en.prefix(120))")
        }
        let zh = Self.allText("keeper.what_i_can_do", "zh-Hans")
        for thing in ["开店", "结账日", "主币种", "固定账单", "导出"] {
            #expect(zh.contains(thing), "掌柜能办什么：没提「\(thing)」")
        }
        #expect(zh.contains("它只告诉你去哪一页。") == false, "还是只写了端侧那一种")
    }

    // MARK: 这一轮改了行为、帮助要跟着说准的几处

    /// W4：撤销之前先看之后有没有人动过同一样东西（W4-NOTES ⑧ 的句子）。
    @Test func undoHelpSaysALaterChangeToTheSameThingGoesFirst() {
        let zh = Self.allText("history.undo", "zh-Hans")
        let en = Self.allText("history.undo", "en")
        #expect(zh.contains("也不用按顺序") == false && en.contains("no required order") == false)
        #expect(zh.contains("先撤后面那条"), "\(zh.prefix(160))")
        #expect(en.contains("undo the later change first"), "\(en.prefix(160))")
        for thing in ["小票", "固定账单", "店", "目标", "规则"] { #expect(zh.contains(thing), "没提「\(thing)」") }
    }

    /// RULINGS H3-89：掌柜只收手动页面收得了的那几天（今天、昨天、这一期里过去的日子）。
    @Test func dayCloseHelpSaysTheKeeperClosesTheSameDaysAsByHand() {
        let zh = Self.allText("day_close.late", "zh-Hans")
        let en = Self.allText("day_close.late", "en")
        #expect(zh.contains("掌柜") && zh.contains("这一期"), "\(zh.prefix(200))")
        #expect(en.contains("Keeper") && en.contains("this period"), "\(en.prefix(200))")
    }

    /// RULINGS H3-90：掌柜批量贴纸也开放「报销」和「线上」（保修、退款仍不开）。
    @Test func bulkStickerHelpNamesClaimAndOnline() {
        let zh = Self.allText("keeper.what_i_can_do", "zh-Hans")
        let en = Self.allText("keeper.what_i_can_do", "en")
        #expect(zh.contains("批量") && zh.contains("报销") && zh.contains("线上"), "\(zh)")
        #expect(en.contains("in bulk") && en.contains("Claim") && en.contains("Online"), "\(en)")
    }

    /// RULINGS H4-95（用户 11-13 21:5x）：没带币种的「元」按人民币、「块」跟主币种，都不反问；草稿上换不了币种 ⇒ 记错了点「算了」、带上币种再说一遍。
    /// 「记下以后不能改币种」那一句照旧属实，一字不动。
    @Test func foreignCurrencyHelpSaysYuanIsCNYAndKuaiIsTheMainCurrency() {
        let zh = Self.allText("entry.foreign_currency", "zh-Hans")
        let en = Self.allText("entry.foreign_currency", "en")
        #expect(zh.contains("「元」") && zh.contains("按人民币记") && zh.contains("「块」") && zh.contains("按主币种记"), "\(zh)")
        #expect(zh.contains("「算了」") && zh.contains("火锅 200 英镑"), "\(zh)")
        #expect(en.contains("yuan (元)") && en.contains("kuai (块)") && en.contains("main currency") && en.contains("tap Cancel"), "\(en)")
        #expect(zh.contains("小票记下以后不能改币种；记错了币种就删掉重记。"))
        #expect(en.contains("A receipt's currency can't be changed once it's logged; if it's wrong, delete it and log it again."))
    }
}
