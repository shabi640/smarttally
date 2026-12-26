//
//  AIW8Win029Tests.swift
//  financeTests · v7 AI 接口批第四轮 · 单元 W8 跟进：对方 WIN-029（用真 API 复测 W8 的新参数）点名的三处小改
//
//  ① 规则 3 加一句「除了 X」用 `exclude_shop`（对方真 API 原文，一个字符都不改）；② `get_spending` 说明里日均那一句末尾加
//  「只在用户问平均时说」半句（同上）；③ `show_receipts` 也收 `tags_all`（几个标记都要有），门不再挡、执行时真按「都要有」筛，
//  搜索页摆不出的时候不给「看全部」。④（WIN-030）`get_exchange_rate` 手机上没有汇率表时那一句，把「怎么到那条街」说成屏上的入口
//  （叫法照帮助里讲外币街那一节现成的），不带任何内部名字。
//  先红后绿：只用改之前就有的符号（新参数按名字给），改之前跑是红的（④ 里「不带内部名字」那条是护栏，改前改后都绿）。
//  跑法：`bash scripts/v7/test.sh financeTests/AIW8Win029Tests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

/// show_receipts 要看答案卡：真的展示出口 + 一个会话流里的一轮（卡摆在这儿）。数据是测试自己种的（`W8World`）。
@MainActor
final class W8ShowWorld {
    let base: W8World
    let chat = KeeperChat()
    let presenter = AssistantPresenter()
    let services: AssistantServices
    let turn: KeeperChatTurn

    init() throws {
        base = try W8World()
        presenter.chat = chat
        services = AssistantServices(presenter: presenter, handles: AssistantHandleStore(), help: AssistantHelpIndex(sections: []),
                                     eval: AssistantEvalState())
        turn = chat.begin(said: "测试", at: MockupFixture.now, scrollsIntoView: false)
    }

    func tearDown() { base.tearDown() }

    /// 读取 + 展示都过门（定义里没有的键 ⇒ invalid），和工具循环同一个口子。
    func call(_ name: String, _ input: AssistantJSON) async -> AssistantToolResult {
        let registry = AssistantToolRegistry(tools: AssistantShowTools.tools + AssistantReadToolsLedger.tools)
        let ctx = AssistantToolContext(modelContext: base.context, now: MockupFixture.now, lang: "zh-Hans", utterance: "测试",
                                       turn: turn, services: services)
        return await registry.call(name: name, input: input, ctx: ctx)
    }

    /// 最近摆出来的那张答案卡。
    var lastCard: KeeperAnswerCardModel? {
        for block in turn.blocks.reversed() { if case .answer(let card) = block { return card } }
        return nil
    }
}

@Suite(.v7Serial) @MainActor
struct AIW8Win029Tests {

    // MARK: ① 规则 3：「除了 X」

    /// 对方实测：「除了打车…」第一步用 `exclude_shop` 从 0 / 17 到 14 / 16，整轮 3 / 3 答对并说整个出行铺没算。
    /// 句子原样放在「…do not add up several searches.」之后、「The basis names are for you only: …」之前，前后各一个空格。
    @Test func rule3SaysEverythingExceptGoesToExcludeShop() throws {
        let rules = try #require(AssistantPrompt.rules)
        let sentence = #"For "everything except X" (除了 X, other than X) pass exclude_shop with the shop that X is or belongs to and say the whole shop is left out; never read a total and take something off it yourself."#
        #expect(rules.contains("do not add up several searches. " + sentence + " The basis names are for you only:"),
                "规则 3 里没有那一句，或者位置 / 空格不对")
    }

    // MARK: ② get_spending 的说明：日均只在问到时说

    /// 对方实测：没人问时「上个月花了多少」13 次里 7 次带了日均；加这半句后 0 / 8，点名问日均的照报 8 / 8。返回的形状不动。
    @Test func spendingDescriptionSaysPerDayOnlyWhenAsked() throws {
        let tools = try #require(AssistantToolCatalog.definitions?.arrayValue)
        let spending = try #require(tools.first { $0["name"]?.stringValue == "get_spending" })
        let text = spending["description"]?.stringValue ?? ""
        // 第五批 W19（RULINGS H5-110 ⑪）在括号里加了「从开始记账那天数起」那半句；「只在问到时说」这半句（对方量过的）一个字没动。
        #expect(text.contains("(the days of the range passed so far, today included, counted from range.since when the user started recording later than the range starts; none for all time); say it only when the user asks for an average."),
                "\(text)")
    }

    // MARK: ③ show_receipts 收 tags_all

    /// 25 张带「税」：其中 22 张是报销（税 + 报销），3 张只有税；另有 2 张只有报销。
    private func seed(_ w: W8ShowWorld) throws {
        for i in 0..<22 {
            w.base.spend(Double(10 + i), "Travel", 2026, 11, 1 + i, merchant: "出差 \(i + 1)", taxTag: Transaction.taxRelevantTag,
                         entryKind: LedgerEntryKind.reimbursable.rawValue)
        }
        for d in 1...3 { w.base.spend(Double(d), "Coffee", 2026, 11, d, merchant: "文具 \(d)", taxTag: Transaction.taxRelevantTag) }
        for d in 4...5 { w.base.spend(Double(d), "Food", 2026, 11, d, merchant: "工作餐 \(d)", entryKind: LedgerEntryKind.reimbursable.rawValue) }
        try w.base.context.save()
    }

    /// 对方实测：中文「报销过的报税小票」8 次里 3 次模型直接调 `show_receipts {tags_all: …}`，门回 invalid、再绕一步。
    /// 现在：只出两个标记都有的 22 张；搜索页的标记是「任一」、摆不出「都要有」，所以超过 20 张也不给「看全部」（卡上照样 20 行）。
    @Test func showReceiptsTakesTagsAllAndListsOnlyReceiptsWithEveryMark() async throws {
        let w = try W8ShowWorld()
        defer { w.tearDown() }
        try seed(w)
        let all = try #require(await w.call("show_receipts", ["tags_all": ["tax", "claim"]]).w8Value, "show_receipts 不收 tags_all")
        #expect(all["count"]?.intValue == 22, "\(all.rendered())")
        let card = try #require(w.lastCard)
        #expect(card.total == 22)
        #expect(card.receiptIDs.count == 20)
        #expect(card.more == nil, "搜索页摆不出「都要有」：不给「看全部」")

        // 任一（原来就有）：27 张，搜索页摆得出 ⇒ 照旧有「看全部」
        let any = try #require(await w.call("show_receipts", ["tags": ["tax", "claim"]]).w8Value)
        #expect(any["count"]?.intValue == 27)
        #expect(w.lastCard?.more != nil)

        // 只要一个标记的「都要有」= 选那一个标记：搜索页摆得出，「看全部」照给，带过去的张数 = 卡上的张数
        let one = try #require(await w.call("show_receipts", ["tags_all": ["tax"]]).w8Value)
        #expect(one["count"]?.intValue == 25)
        guard case .route(.search(let state?), _)? = w.lastCard?.more?.target else {
            Issue.record("一个标记的 tags_all：该有「看全部」")
            return
        }
        #expect(SearchEngine.run(SearchModel.query(state, home: "GBP"), context: w.base.context).count == 25)
    }

    /// 和 `tags`（任一）同给 = 两样都满足，与 `find_receipts` 同一个规矩（同一个 `AssistantFilter.parse`）：任一「税」且都要有「报销」= 22 张。
    @Test func tagsAndTagsAllTogetherMatchFindReceipts() async throws {
        let w = try W8ShowWorld()
        defer { w.tearDown() }
        try seed(w)
        let input: AssistantJSON = ["tags": ["tax"], "tags_all": ["claim"]]
        let shown = try #require(await w.call("show_receipts", input).w8Value)
        var findInput = input.objectValue ?? [:]
        findInput["limit"] = 0
        let found = try #require(await w.call("find_receipts", .object(findInput)).w8Value)
        #expect(shown["count"]?.intValue == 22)
        #expect(found["count"]?.intValue == 22)
        #expect(shown["totals"] == found["totals"])
    }

    /// `handle` 与 `tags_all` 同给：照现有的规矩 —— handle 是底，给了的参数**覆盖同一格**、新的一格收窄（`AssistantFilter.parse`；两者不互斥）。
    /// · handle 里是「任一：税」，再给「都要有：报销」⇒ 新的一格收窄成 22 张；
    /// · handle 里是「都要有：税 + 报销」，再给「都要有：税」⇒ 同一格被覆盖成只要税，25 张（不是再收窄）。
    @Test func handleWithTagsAllFollowsTheHandleRule() async throws {
        let w = try W8ShowWorld()
        defer { w.tearDown() }
        try seed(w)
        let tax = try #require(await w.call("find_receipts", ["tags": ["tax"], "limit": 0]).w8Value)
        #expect(tax["count"]?.intValue == 25)
        let taxHandle = try #require(tax["handle"])
        let narrowed = try #require(await w.call("show_receipts", ["handle": taxHandle, "tags_all": ["claim"]]).w8Value)
        #expect(narrowed["count"]?.intValue == 22, "\(narrowed.rendered())")

        let both = try #require(await w.call("find_receipts", ["tags_all": ["tax", "claim"], "limit": 0]).w8Value)
        #expect(both["count"]?.intValue == 22)
        let bothHandle = try #require(both["handle"])
        let replaced = try #require(await w.call("show_receipts", ["handle": bothHandle, "tags_all": ["tax"]]).w8Value)
        #expect(replaced["count"]?.intValue == 25, "\(replaced.rendered())")
    }

    /// 门照旧拦枚举外的标记、不是数组的写法（与 `find_receipts.tags_all` 一样）。
    @Test func tagsAllStillRefusesWhatItDoesNotKnow() async throws {
        let w = try W8ShowWorld()
        defer { w.tearDown() }
        try seed(w)
        #expect(await w.call("show_receipts", ["tags_all": ["tax", "zz_not_a_mark"]]).w8Code == "invalid")
        #expect(await w.call("show_receipts", ["tags_all": "tax"]).w8Code == "invalid")
    }

    // MARK: ④ get_exchange_rate：手机上没有汇率表时那一句（WIN-030）

    /// 对方实测：没有汇率表时问「100 美元是多少英镑」，模型让用户去开外币街，29 次里 1 次把内部页面名写进了回话（「打开一次美元街（street_currency 页面）」）——
    /// 原来那句只说「打开那条外币街时会去取」，模型不知道那一页在屏上叫什么，就从 `show_page.page` 的取值里捡了 id。
    /// 现在说成屏上的入口，叫法照帮助里讲外币街的那一节（`street.multi_currency`）现成的，不自己起名字：
    /// 「街区顶上」「币种的胶囊」/「currency pill」「at the top of the Street」。整条返回照旧在这个工具 600 字符的上限以内。
    @Test func noRatesLineNamesTheOnScreenEntry() async throws {
        let w = try W8World()
        defer { w.tearDown() }
        let help = try #require(AssistantHelpIndex.bundled.section("street.multi_currency"), "帮助里讲外币街的那一节不见了")
        try await W8Rates.keep {
            W8Rates.clear()
            for (lang, words) in [("zh-Hans", ["街区顶上", "币种的胶囊"]), ("en", ["currency pill", "at the top of the Street"])] {
                let helpText = help.paras.map { $0.body.text(lang) }.joined(separator: " ")
                let result = await w.call("get_exchange_rate", ["currency": "USD", "amount": 100], lang: lang)
                let error = try #require(result.error, "\(lang)：手机上没有汇率表，该回 unavailable")
                #expect(error.code == .unavailable)
                for word in words {
                    #expect(helpText.contains(word), "\(lang)：帮助里没有「\(word)」这个叫法")
                    #expect(error.message.contains(word), "\(lang)：\(error.message)")
                }
                #expect(result.json.renderedCount <= AssistantToolName.getExchangeRate.maxResultChars, "\(result.json.renderedCount)")
            }
        }
    }

    /// 这个工具回给模型的四句话（没有表 / 账上没有外币街 / 表里没有点名的币种 / 表里没有这几条街的币种），中英都不带内部名字：
    /// 没有带下划线的词（`street_currency` 这类），也没有 `show_page` 任何一个带下划线的页面名（`AssistantPage` 的取值）。
    @Test func exchangeRateLinesCarryNoInternalNames() async throws {
        let w = try W8World()
        defer { w.tearDown() }
        var lines: [String] = []
        try await W8Rates.keep {
            for lang in ["zh-Hans", "en"] {
                W8Rates.clear()
                lines.append(await w.call("get_exchange_rate", ["currency": "USD"], lang: lang).error?.message ?? "没有表：没回错误")
                await W8Rates.install(day: "2026-11-24", quoteDate: "2026-11-24", rates: ["GBP": 1, "JPY": 190])
                lines.append(await w.call("get_exchange_rate", [:], lang: lang).error?.message ?? "账上没有外币街：没回错误")
                lines.append(await w.call("get_exchange_rate", ["currency": "CHF"], lang: lang).error?.message ?? "表里没有 CHF：没回错误")
            }
            w.spend(500, "Coffee", 2026, 11, 3, merchant: "外币小店", currency: "THB")
            try w.context.save()
            for lang in ["zh-Hans", "en"] {
                lines.append(await w.call("get_exchange_rate", [:], lang: lang).error?.message ?? "表里没有这条街的币种：没回错误")
            }
        }
        #expect(Set(lines).count == 8, "\(lines)")
        let pages = AssistantPage.allCases.map(\.rawValue).filter { $0.contains("_") }
        #expect(pages.contains("street_currency"))
        for line in lines {
            #expect(line.range(of: #"[A-Za-z0-9]_[A-Za-z0-9]"#, options: .regularExpression) == nil, "\(line)")
            for page in pages { #expect(!line.contains(page), "\(page)：\(line)") }
        }
    }
}
