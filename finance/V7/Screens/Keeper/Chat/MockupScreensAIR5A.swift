//
//  MockupScreensAIR5A.swift
//  finance · v7 AI 接口批 · 第五轮新稿 R5A 的稿图屏注册（`-v7Screen <id>` / 夹具模式下的 `paylog://mock/<id>`）
//
//  写法照 `MockupScreensAIW12`（174）与 `MockupScreensAIA2.prepare84`：切到掌柜频道、往 `KeeperChat.shared` 里放这一屏的几轮；
//  卡上和币种有关的几样（大数下面那行「另有…」、行的先后、小标题、栏下另起的那一行）走真的拼法（`AssistantAnswerCurrencies` /
//  `KeeperAnswerCurrencyCopy` / `AssistantAnswerSplit`），⛔ 不写死；稿图屏不走模型，掌柜那一句在这里照稿图的句式拼、数从库里算。
//  补的数据（只在稿图数据集里补，先判 `V7LaunchOptions.isMockupFixture`，⛔ 不往真库里写；重复调用不会多出来）：
//  · 187-chat-bank-other-cur：Lucas 11.02 借出 €40「巴黎那顿饭」（稿图 187 的那一张；夹具里没有欧元的欠条）。
//    卡照 84 的拼法（大数取整「£286」、一句「4 张欠条 · 我欠别人 £300」、主币种的行新的在上 —— 同 `prepare84`），画的是展开的样子。
//    行的先后：照引擎给的（`IOUEngine.owedToMe` 新 → 旧，同钱庄页；同一天的照钱庄页的先后），不按钱数排 —— UI-SPEC §3.25「187 主币种那几行的先后」，
//    设计 11-16 改了稿图 84 / 187（原来 187 照抄 84 按钱数排，是画错了）。
//  · 188-chat-both-ways-cur：阿明那张日元的 AA（10.06 京都那顿饭，我的那份 ¥5,000 + 阿明欠我 ¥5,000），11.21 他现金还我 ¥5,000。
//    查询照 174：`show_receipts(kinds: [repayment], period: this_period)` 那一份。
//  · 189-chat-dirs-more：「20 号那天的全部」「10 月的全部」。⚠️ 资金类型只取花销 / 固定账单 / 进账 / 金库（稿图画的就是这几样）：
//    夹具 11.20 还有一张借给小李的欠条、10 月有报销和借还，真不筛的话「出去」那一栏混着几类、叫「出去的」—— 这一屏要对的是三栏 / 四栏怎么排、
//    张数怎么说、底下那行小字。10 月另外只取英镑（日元街那一周会在「花出去」下面另起一行「另有 ¥…」，稿图没画）。
//    下面贴的小票和卡底稿图省了（「照 79 / 174 不变」），这里同样不摆行。
//  小标题照稿图的字（同 79 / 80 / 84 / 174 几屏的做法；真的卡上小标题是筛选摘要 `AssistantFilter.title`，欠条两栏的卡换成「IOU · 11 月新挂的」）。
//  注册：`MockupScreensAI.swift` 的聚合由总控维护，这一份由总控合流时加一行 `+ MockupScreensAIR5A.screens`（见 R5A-NOTES）。
//

import Foundation
import SwiftData

enum MockupScreensAIR5A {
    static let screens: [MockupScreen] = [
        MockupScreen(id: "187-chat-bank-other-cur") { router, context in prepare187(router, context) },
        MockupScreen(id: "188-chat-both-ways-cur") { router, context in prepare188(router, context) },
        MockupScreen(id: "189-chat-dirs-more") { router, context in prepare189(router, context) },
    ]

    private static var lang: String { MockupFixture.defaultLang }
    private static var zh: Bool { lang.hasPrefix("zh") }
    private static func at(_ h: Int, _ m: Int) -> Date { MockupFixture.date(2026, 11, 24, h, m) }

    @MainActor
    private static func turn(_ router: AppRouter, said: String, at: Date, reset: Bool = false) -> KeeperChatTurn {
        router.go(.keeper)
        if reset { KeeperChat.shared.reset() }
        return KeeperChat.shared.begin(said: said, at: at, scrollsIntoView: false)
    }

    // MARK: - 187 钱庄答案卡上别的币种的欠条

    /// 稿图 187 的 Lucas €40（11.02 借出，「巴黎那顿饭」）。只在稿图数据集里补；已经有了就不再补。
    @MainActor
    static func seedLucas(_ context: ModelContext) {
        guard V7LaunchOptions.isMockupFixture,
              !IOUEngine.owedToMe(context: context).contains(where: { $0.who == "Lucas" }) else { return }
        _ = try? IOUEngine.addIOU(.owedToMe, who: "Lucas", amount: 40, currency: "EUR",
                                  date: MockupFixture.date(2026, 11, 2, 19, 30), note: L("巴黎那顿饭", "that dinner in Paris", lang),
                                  context: context, now: MockupFixture.now)
    }

    @MainActor
    static func prepare187(_ router: AppRouter, _ context: ModelContext) {
        KeeperHomeChrome.hidesSubtitle = false          // 稿图 187 是 `chat(…)`：页眉照印副标题
        let lang = lang
        seedLucas(context)
        let home = IOUEngine.code(StreetSettings.homeCurrency)
        let open = IOUEngine.owedToMe(context: context)
        // 主币种的行照 84 的排法（引擎给的先后：新的在上，同一天的照钱庄页；UI-SPEC §3.25「187 主币种那几行的先后」）；
        // 别的币种排在后面（`AssistantAnswerCurrencies.mainFirst`）。
        let mains = open.filter { $0.currency == home }
        let owe = IOUEngine.iOwe(context: context).filter { $0.currency == home }
        let owedTotal = MoneyRounding.displaySum(mains.map(\.amount), times: 1, to: home)
        let big = STMoney.whole(owedTotal, home)
        let oweTotal = STMoney.whole(MoneyRounding.displaySum(owe.map(\.amount), times: 1, to: home), home)
        let foreign = open.filter { $0.currency != home }
        let others = KeeperBankAnswers.iouOthers(foreign, main: home)
        let rows = AssistantAnswerCurrencies.mainFirst(mains + foreign, main: home, currency: \.currency)

        let t = turn(router, said: L("谁还欠我钱", "Who still owes me", lang), at: at(14, 20), reset: true)
        // 掌柜那一句照稿图 187 的句式：「还有 4 张没收回，一共 £286。另有 Lucas €40，不和英镑相加。」
        let names = foreign.map { "\($0.who) \(STMoney.compact($0.amount, $0.currency))" }.joined(separator: zh ? "、" : ", ")
        let tail = names.isEmpty ? "" : L("另有 \(names)，\(KeeperAnswerCurrencyCopy.keptApart(home, lang))。",
                                          " Plus \(names), \(KeeperAnswerCurrencyCopy.keptApart(home, lang)).", lang)
        t.say = KeeperSay(KeeperWords.tidy(L("还有 \(mains.count) 张没收回，一共 \(big)。", "\(mains.count) IOUs still out, \(big) in total.", lang) + tail))
        let count = L("\(mains.count) 张欠条", mains.count == 1 ? "1 IOU" : "\(mains.count) IOUs", lang)
        let card = KeeperAnswerCardModel(
            k: KeeperBankCopy.totalsTitle(.owedToMe, lang), big: big,
            text: KeeperSay(L("\(count) · 我欠别人 \(oweTotal)", "\(count) · I owe \(oweTotal)", lang), bold: [count]),
            receiptIDs: rows.map(\.iouID), total: rows.count,
            more: KeeperCardLink(L("去钱庄 · 借还 ›", "To the Bank · IOUs ›", lang), .route(.bank(.ious), channel: .street)),
            others: others)
        card.expanded = true                             // 稿图 187 画的是展开的样子
        t.add(.answer(card))
    }

    // MARK: - 188 两个方向的答案卡 · 一个方向上有几个币种

    /// 阿明那张日元的 AA：10.06 京都那顿饭两人平分（我的那份 ¥5,000 是一张小票、阿明欠我 ¥5,000 一张欠条），11.21 他现金还我 ¥5,000。
    @MainActor
    static func seedYenRepayment(_ context: ModelContext) {
        guard V7LaunchOptions.isMockupFixture else { return }
        let ming = L("阿明", "Ming", lang)
        let all = (try? context.fetch(FetchDescriptor<Transaction>())) ?? []
        guard !all.contains(where: { $0.currencyCode == "JPY" && $0.kind == .loanOut }) else { return }
        let note = L("京都那顿饭", "Kyoto dinner", lang)
        let day = MockupFixture.date(2026, 10, 6, 20, 0)
        let mine = Transaction(amount: 5000, currencyCode: "JPY", merchant: L("居酒屋", "Izakaya", lang), date: day, category: "Food",
                               cardName: "Visa 4821", createdAt: day, note: note, splitTag: Transaction.sharedSplitTag,
                               source: ReceiptSource.manual)
        context.insert(mine)
        let iou = Transaction(amount: 5000, currencyCode: "JPY", merchant: ming, date: day, category: DefaultShops.bankCategoryName,
                              createdAt: day, note: note + L(" · 两人平分", " · split two ways", lang),
                              entryKind: LedgerEntryKind.loanOut.rawValue, splitSourceID: mine.id, source: ReceiptSource.keeper)
        context.insert(iou)
        try? context.save()
        _ = try? IOUEngine.settle(iou.id, amount: 5000, note: L("现金收到了", "cash received", lang), context: context,
                                  now: MockupFixture.date(2026, 11, 21, 20, 30))
    }

    @MainActor
    static func prepare188(_ router: AppRouter, _ context: ModelContext) {
        KeeperHomeChrome.hidesSubtitle = true            // 稿图 `chat(…, { sub: '' })`
        let lang = lang
        seedYenRepayment(context)
        var filter = AssistantFilter()
        filter.kinds = [.repayment]
        filter.period = .thisPeriod
        let found = SearchEngine.run(SearchModel.query(filter.searchFilterState(now: MockupFixture.now), home: StreetSettings.homeCurrency),
                                     context: context)
        let hits = AssistantReceiptHits(rows: found, totals: AssistantMoneyTotal.from(SearchEngine.summary(found).totals))
        let split = AssistantAnswerSplit.make(rows: hits.rows, byDir: hits.byDir, lang: lang)
        let parts = AssistantAnswerCurrencies.receiptsCard(rows: hits.rows, totals: hits.totals, split: split != nil)
        let t = turn(router, said: L("这个月的还款", "Repayments this month", lang), at: at(15, 2), reset: true)
        let out = split?.columns.first?.big ?? ""
        let back = split?.columns.dropFirst().first?.big ?? ""
        let extra = (parts.others?.items ?? []).compactMap { item in item.total.map { KeeperAnswerCurrencyCopy.money($0, item.code) } }
            .joined(separator: zh ? "、" : ", ")
        t.say = KeeperSay(extra.isEmpty
            ? L("这个月还出去 \(out)，收回来 \(back)。", "Paid back \(out), got back \(back) this month.", lang)
            : L("这个月还出去 \(out)，收回来 \(back)，另有 \(extra)。", "Paid back \(out), got back \(back) this month, plus \(extra).", lang))
        let count = AssistantPresentCopy.receiptCount(parts.mainCount, lang)
        t.add(.answer(KeeperAnswerCardModel(
            k: L("REPAYMENTS · 11 月到今天", "REPAYMENTS · NOV TO DATE", lang), big: nil,
            text: KeeperSay(count, bold: [count]),
            receiptIDs: parts.rows.map(\.id), total: hits.count, split: split, others: parts.others)))
    }

    // MARK: - 189 三个、四个方向的答案卡

    /// 一段时间里「花销 · 进账 · 金库」几个方向的卡（不摆行，稿图省了）。
    @MainActor
    private static func directionsCard(_ filter: AssistantFilter, title: String, context: ModelContext) -> KeeperAnswerCardModel? {
        let found = SearchEngine.run(SearchModel.query(filter.searchFilterState(now: MockupFixture.now), home: StreetSettings.homeCurrency),
                                     context: context)
        let hits = AssistantReceiptHits(rows: found, totals: AssistantMoneyTotal.from(SearchEngine.summary(found).totals))
        guard let split = AssistantAnswerSplit.make(rows: hits.rows, byDir: hits.byDir, lang: lang) else { return nil }
        return KeeperAnswerCardModel(k: title, big: nil, text: KeeperSay(""), receiptIDs: [], total: 0, split: split)
    }

    private static func kinds() -> Set<SearchEngine.Kind> { [.spend, .bill, .income, .vault] }

    private static func say(_ split: KeeperAnswerSplit?, day: String) -> String {
        let n = split?.columns.count ?? 0
        let zhN = ["", "一", "两", "三", "四"][min(n, 4)], enN = ["", "one", "two", "three", "four"][min(n, 4)]
        return L("\(day)进出有\(zhN)样，分开印。", "\(day) had \(enN) directions; shown apart.", lang)
    }

    @MainActor
    static func prepare189(_ router: AppRouter, _ context: ModelContext) {
        KeeperHomeChrome.hidesSubtitle = true            // 稿图 `chat(…, { sub: '' })`
        let lang = lang
        var day = AssistantFilter()
        day.kinds = kinds()
        day.from = "2026-11-20"
        day.to = "2026-11-20"
        let t1 = turn(router, said: L("20 号那天的全部", "Everything on the 20th", lang), at: at(15, 12), reset: true)
        if let card = directionsCard(day, title: L("ALL · 11.20 FRI", "ALL · 11.20 FRI", lang), context: context) {
            t1.say = KeeperSay(say(card.split, day: L("20 号", "The 20th", lang)))
            t1.add(.answer(card))
        }
        var october = AssistantFilter()
        october.kinds = kinds()
        october.period = .lastPeriod
        october.currency = "GBP"        // 10 月还有日元街：不筛币种的话「花出去」那一栏下面会另起一行「另有 ¥58,900 · …」（188 的规矩），稿图 189 没画这一行
        let t2 = turn(router, said: L("10 月的全部", "Everything in Oct", lang), at: at(15, 14))
        if let card = directionsCard(october, title: L("ALL · 10 月", "ALL · OCT", lang), context: context) {
            t2.say = KeeperSay(say(card.split, day: L("10 月", "Oct", lang)))
            t2.add(.answer(card))
        }
    }
}
