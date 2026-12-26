//
//  MockupScreensAIW12.swift
//  finance · v7 AI 接口批 · 第四轮 W12 的稿图屏注册（`-v7Screen <id>` / 夹具模式下的 `paylog://mock/<id>`）
//
//  174-chat-both-ways（设计补稿 · UI-SPEC §3.23「一张建议稿（174）」· 用户 11-13 定了照做，RULINGS H4-97）：
//  · 「这个月的还款」：答案卡黑块里两个方向分开印（还出去 £200 · 1 笔 · 我欠的 ｜ 收回来 £24 · 1 笔 · 欠我的），底下「两个方向各算各的，
//    不相加也不相抵」，不印相加出来的 £176；下面贴两张还款。查询照 `show_receipts(kinds: [repayment], period: this_period)` 那一份
//    （`AssistantFilter` → `SearchModel.query` → `SearchEngine.run`，同 `AssistantReceiptQuery.run`），几栏由 `AssistantAnswerSplit`
//    从 `byDir`（= 返回里的 `by_dir`）现算 —— ⛔ 不写死稿图的 £200 / £24；掌柜那句也照这两栏的数拼。
//    小标题照稿图的字（同 79 / 80 / 84 几屏的做法；真的卡上小标题是筛选摘要，`AssistantFilter.title`）。
//    小票的先后照 App（新的在上：11.23 Sam 在前）—— 稿图画的是早的在上，RULINGS H4-97 末段：这一处照现状，不改。
//  · 「工资 3200」：进账草稿卡，来源 · 时间 · 发工资后「自动存 £300 → 日本机票」（`KeeperDraftCardCopy.autoSaves`，夹具里日本机票每次
//    发工资自动存 £300、还差 £400）。
//  稿图屏不走模型：两轮直接摆上。
//

import Foundation
import SwiftData

enum MockupScreensAIW12 {
    static let screens: [MockupScreen] = [
        MockupScreen(id: "174-chat-both-ways") { router, context in prepare174(router, context) },
    ]

    private static func at(_ h: Int, _ m: Int) -> Date { MockupFixture.date(2026, 11, 24, h, m) }

    @MainActor
    static func prepare174(_ router: AppRouter, _ context: ModelContext) {
        KeeperHomeChrome.hidesSubtitle = true          // 稿图 `chat(…, { sub: '' })`：页眉不印副标题（同 172）
        let lang = MockupFixture.defaultLang
        router.go(.keeper)
        let chat = KeeperChat.shared
        chat.reset()

        // 第一轮：这个月的还款。
        var filter = AssistantFilter()
        filter.kinds = [.repayment]
        filter.period = .thisPeriod
        let found = SearchEngine.run(SearchModel.query(filter.searchFilterState(now: MockupFixture.now), home: StreetSettings.homeCurrency),
                                     context: context)
        let hits = AssistantReceiptHits(rows: found, totals: AssistantMoneyTotal.from(SearchEngine.summary(found).totals))
        let split = AssistantAnswerSplit.make(rows: hits.rows, byDir: hits.byDir, lang: lang)
        let t1 = chat.begin(said: L("这个月的还款", "Repayments this month", lang), at: at(15, 2), scrollsIntoView: false)
        let out = split?.columns.first?.big ?? ""
        let back = split?.columns.dropFirst().first?.big ?? ""
        t1.say = KeeperSay(L("这个月还出去 \(out)，收回来 \(back)。", "Paid back \(out), got back \(back) this month.", lang))
        let count = AssistantPresentCopy.receiptCount(hits.count, lang)
        t1.add(.answer(KeeperAnswerCardModel(
            k: L("REPAYMENTS · 11 月到今天", "REPAYMENTS · NOV TO DATE", lang), big: nil,
            text: KeeperSay(count, bold: [count]),
            receiptIDs: hits.rows.map(\.id), total: hits.count, split: split)))

        // 第二轮：工资 3200 —— 进账草稿卡，记上之后会顺带自动存的那一行。
        let t2 = chat.begin(said: L("工资 3200", "Salary 3200", lang), at: at(15, 5), scrollsIntoView: false)
        let salary = ReceiptDraft(amount: 3200, currencyCode: StreetSettings.homeCurrency, date: at(15, 5),
                                  source: ReceiptSource.keeper, entry: .income, incomeSource: .salary)
        t2.add(.draft(KeeperDraftCardModel(previewID: "p_174", draft: salary, utterance: t2.said)))
    }
}
