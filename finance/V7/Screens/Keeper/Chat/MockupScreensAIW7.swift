//
//  MockupScreensAIW7.swift
//  finance · v7 AI 接口批 · 第四轮 W7 / W7b 的稿图屏注册（`-v7Screen <id>` / 夹具模式下的 `paylog://mock/<id>`）
//
//  172-chat-ask-old（设计补稿 9e7dab59 · UI-SPEC §3.23 · 审查清单 B6）：问题过去之后的追问贴纸 —— 答过了的一排（点的那一颗留实线边 + 勾）、
//  换了话题的一排（整排灰）、还挂着的一排照旧能点。世界同 `MockupScreensAIA2.prepare85`（14:03 那杯星巴克已改成 £23.00）。
//  稿图屏不走模型：几轮直接摆上，旧的两排用 `KeeperPicksModel.markTook` / `markPast` 摆成过去了的样子；
//  「这个月咖啡」那句的数从夹具库里算（咖啡铺、本期、英镑；⛔ 不写死稿图的 £73.80 / 10 次）。
//  W7b（第四轮第二批）：167–170 掌柜在想时的「停」与停了之后那几句、173 重试也没用的四句。句子都从 App 落句子的同一个函数来
//  （`KeeperConversationCopy.stopped` / `notSetUp` / `deviceCheckFailed` / `cooldown` / `fullForToday`），掌柜条的「停」由会话流里那一轮的「在想」带出来。
//  「办好了」的那一句点名用的是那张卡收成的那一行的标题（同 App：`doneTitles`），不是稿图里你说的原话「星巴克 32」（设计 11-15 照这个改了稿图 169）。
//  第五轮新稿 R5B（UI-SPEC §3.24）：186 重试也没用的另外几种（`prepare186`，同一个 `noRetryLine`；先办成了一张卡的那一句排在卡后面）；
//  173「刚才没连上」那一轮的夹具时刻照稿图改成 10:19 说的、10:24 之后再试。169 / 186 记小票的那一截多了一个 `writes` 口子（单测拿内存库用）。
//
import Foundation
import SwiftData

enum MockupScreensAIW7 {
    static let screens: [MockupScreen] = [
        MockupScreen(id: "167-chat-thinking") { router, _ in prepareThinking(router, typed: false) },
        MockupScreen(id: "168-chat-thinking-typed") { router, _ in prepareThinking(router, typed: true) },
        MockupScreen(id: "169-chat-stopped") { router, context in prepare169(router, context) },
        MockupScreen(id: "170-chat-stopped-card") { router, context in prepare170(router, context) },
        MockupScreen(id: "172-chat-ask-old") { router, context in prepare172(router, context) },
        MockupScreen(id: "173-chat-no-retry") { router, _ in prepare173(router) },
        MockupScreen(id: "186-chat-no-retry-more") { router, context in prepare186(router, context) },
    ]

    private static func at(_ h: Int, _ m: Int) -> Date { MockupFixture.date(2026, 11, 24, h, m) }

    // MARK: 172 问题过去之后的追问贴纸

    @MainActor
    static func prepare172(_ router: AppRouter, _ context: ModelContext) {
        KeeperHomeChrome.hidesSubtitle = true          // 稿图 `chat(…, { sub: '' })`：页眉不印副标题（同 76 / 78 / 88 / 91 / 92）
        let lang = MockupFixture.defaultLang
        try? MockupFixture.seedAfterKeeperEntry(context: context, lang: lang)
        MockupScreensAIA2.replayEditTo23(context: context)
        router.go(.keeper)
        let chat = KeeperChat.shared
        chat.reset()
        let today = StreetClock.startOfDay(MockupFixture.now)

        // 第一问（同 85）：两张星巴克删哪一张 —— 答过了，点的是改成 £23.00 的那一张。
        let starbucks = L("星巴克", "Starbucks", lang)
        let two = PeriodEngine.spendingReceipts(from: today, to: DayCloseEngine.nextDay(after: today), context: context)
            .filter { $0.merchant == starbucks }
        let label = { (r: Transaction) -> String in "\(STDates.hm(r.date)) · \(STMoney.exact(r.amount, r.currencyCode))" }
        let picked = two.first { $0.id == MockupFixture.IDs.afterStarbucks } ?? two.last
        let t1 = chat.begin(said: L("把星巴克那笔删了", "Delete the Starbucks one", lang), at: at(14, 22), scrollsIntoView: false)
        t1.say = KeeperSay(L("今天有\(two.count == 2 ? "两" : " \(two.count) ")张星巴克，删哪一张？",
                             "There are \(two.count == 2 ? "two" : "\(two.count)") Starbucks receipts today. Which one?", lang))
        let first = KeeperPicksModel(two.map { KeeperChip(label($0)) })
        if let picked { first.markTook(label(picked)) } else { first.markPast() }
        t1.add(.picks(first))
        // 点了那一颗 = 你说的下一句（稿图这一轮后面没画别的）。
        chat.begin(said: picked.map(label) ?? "", at: at(14, 22), scrollsIntoView: false)

        // 第二问：1180 是日元还是英镑 —— 用户换了话题，整排灰掉、哪一颗都没勾。
        let t3 = chat.begin(said: L("拉面 1180", "Ramen 1180", lang), at: at(14, 23), scrollsIntoView: false)
        t3.say = KeeperSay(L("1180 是日元还是英镑？", "Is 1180 yen or pounds?", lang))
        let second = KeeperPicksModel([KeeperChip(L("¥ 日元 · 东京那条街", "¥ Yen · the Tokyo street", lang)),
                                       KeeperChip(L("£ 英镑", "£ Pounds", lang))])
        second.markPast()
        t3.add(.picks(second))

        // 换的那个话题：这个月咖啡（咖啡铺、本期、英镑，从库里算）。
        let t4 = chat.begin(said: L("算了，这个月咖啡喝了多少", "Never mind. Coffee this month?", lang), at: at(14, 24), scrollsIntoView: false)
        let period = PeriodEngine.range(containing: MockupFixture.now)
        let coffee = ShopsEngine.allShops(context: context).first { $0.systemKey == "coffee" }
        let cups = PeriodEngine.spendingReceipts(from: period.lowerBound, to: min(period.upperBound, DayCloseEngine.nextDay(after: today)),
                                                 currency: "GBP", context: context)
            .filter { $0.category == coffee?.name }
        let total = STMoney.exact(MoneyRounding.displaySum(cups.map(\.amount), times: 1, to: "GBP"), "GBP")
        t4.say = KeeperSay(L("这个月咖啡 \(total)，\(cups.count) 次。",
                             "Coffee this month is \(total), \(cups.count) \(cups.count == 1 ? "visit" : "visits").", lang))

        // 还挂着的问题：记到哪家店 —— 照旧能点（纸白、黑边、影子）。
        let t5 = chat.begin(said: L("给妈妈买花 18", "Flowers for Mum 18", lang), at: at(14, 26), scrollsIntoView: false)
        t5.say = KeeperSay(L("记到哪家店？", "Which shop?", lang))
        let shops = ShopsEngine.allShops(context: context)
        let live = ["buy", "daily", "other"].compactMap { key in shops.first { $0.systemKey == key } }
        t5.add(.picks(KeeperPicksModel(live.map { KeeperChip(ReceiptCopy.shopName($0, lang: lang)) })))
    }

    // MARK: 167 / 168 掌柜在想（掌柜条右边那一格是「停」）

    /// 一轮在想：会话流里那一轮的「在想」把掌柜条带成忙的样子（右边「停」、影子变灰、占位字换成「掌柜在想 · 点右边的方块停下」）。
    /// 168 = 同一刻、条里已经打好了下一句（字留着、发不出去）。
    @MainActor
    static func prepareThinking(_ router: AppRouter, typed: Bool) {
        KeeperHomeChrome.hidesSubtitle = true          // 稿图 `chat(…, { sub: '' })`
        let lang = MockupFixture.defaultLang
        router.go(.keeper)
        let chat = KeeperChat.shared
        chat.reset()
        let turn = chat.begin(said: L("为什么这个月比上个月多", "Why is this month higher than last", lang), at: at(14, 35), scrollsIntoView: false)
        turn.isThinking = true
        router.keeperText = typed ? L("顺便看看咖啡喝了多少", "And how much on coffee", lang) : ""
    }

    // MARK: 169 停了之后的三种

    /// `writes`：第三轮真的记一张小票，只在稿图数据集里写（夹具模式）；单测拿内存库传 true（第五轮 R5B 加的口子，App 里照旧只看夹具模式）。
    @MainActor
    static func prepare169(_ router: AppRouter, _ context: ModelContext, writes: Bool = V7LaunchOptions.isMockupFixture) {
        KeeperHomeChrome.hidesSubtitle = true
        let lang = MockupFixture.defaultLang
        router.go(.keeper)
        let chat = KeeperChat.shared
        chat.reset()
        // 自己点了停（这一句什么都还没办）。
        let first = L("为什么这个月比上个月多", "Why is this month higher than last", lang)
        let t1 = chat.begin(said: first, at: at(14, 35), scrollsIntoView: false)
        t1.say = KeeperSay(KeeperConversationCopy.stopped(.tapped, lang))
        t1.add(retry(first, lang))
        // 一分钟还没办完，自己停了。
        let second = L("把今年每个月的咖啡都列出来", "List coffee for every month this year", lang)
        let t2 = chat.begin(said: second, at: at(14, 37), scrollsIntoView: false)
        t2.say = KeeperSay(KeeperConversationCopy.stopped(.deadline, lang))
        t2.add(retry(second, lang))
        // 这一句里已经办成了一件（星巴克 32 记上了），后面的停了：办成的那一件留着回执卡，那一句排在卡后面。
        let third = L("星巴克 32，再看看今年咖啡一共多少", "Starbucks 32, then total coffee this year", lang)
        let t3 = chat.begin(said: third, at: at(14, 40), scrollsIntoView: false)
        if writes, let card = paidStarbucks(context, lang: lang) {
            t3.add(.draft(card))
            let done = card.outcome.map { [$0.title] } ?? []
            t3.add(.line(KeeperLineModel(KeeperSay(KeeperConversationCopy.stopped(.tapped, done: done, lang)))))
        } else {
            t3.say = KeeperSay(KeeperConversationCopy.stopped(.tapped, lang))
        }
        t3.add(retry(third, lang))
    }

    // MARK: 170 停的时候已经摆出来一张卡

    @MainActor
    static func prepare170(_ router: AppRouter, _ context: ModelContext) {
        KeeperHomeChrome.hidesSubtitle = true
        let lang = MockupFixture.defaultLang
        router.go(.keeper)
        let chat = KeeperChat.shared
        chat.reset()
        let said = L("星巴克 32，再看看今年咖啡一共多少", "Starbucks 32, then total coffee this year", lang)
        let turn = chat.begin(said: said, at: at(14, 40), scrollsIntoView: false)
        guard let coffee = ShopNaming.resolve("Coffee", context: context) else { return }
        let label = ReceiptCopy.shopLabel(coffee, lang: lang)
        turn.say = KeeperSay(L("带你去\(label)，店和时间我填好了，看一眼就付。",
                               "Taking you to the \(label). Shop and time are filled in; check and pay.", lang), bold: [label])
        turn.add(.draft(KeeperDraftCardModel(previewID: "p_170", draft: starbucksDraft(coffee, lang), learnRule: nil, utterance: said)))
        turn.add(.line(KeeperLineModel(KeeperSay(KeeperConversationCopy.stopped(.tapped, pending: .draft(logs: false), lang)))))
        turn.add(retry(said, lang))
    }

    // MARK: 173 重试也没用的四句

    @MainActor
    static func prepare173(_ router: AppRouter) {
        KeeperHomeChrome.hidesSubtitle = true
        let lang = MockupFixture.defaultLang
        router.go(.keeper)
        let chat = KeeperChat.shared
        chat.reset()
        // 第五轮 R5B：「刚才没连上」那一轮照稿图 173 改成 10:19 说的、10:24 之后再试（冷却期 5 分钟；原来 10:09 说的，隔了 15 分钟），
        // 最后一轮跟着是 10:26（同稿图）。改的只是夹具时刻，句子的逻辑没动。
        let lines: [(String, Date, String)] = [
            (L("今年的 Tesco 都列出来", "List all of this year's Tesco", lang), at(10, 2), KeeperConversationCopy.notSetUp(lang)),
            (L("8 号那天买了什么", "What did I buy on the 8th", lang), at(10, 5), KeeperConversationCopy.deviceCheckFailed(lang)),
            (L("钱主要花在哪几类", "Where most money goes", lang), at(10, 19),
             KeeperConversationCopy.cooldown(until: at(10, 24), now: at(10, 19), lang)),
            (L("咖啡额度改成 150", "Set coffee limit to 150", lang), at(10, 26), KeeperConversationCopy.fullForToday(lang)),
        ]
        for (said, when, line) in lines {
            let turn = chat.begin(said: said, at: when, scrollsIntoView: false)
            turn.say = KeeperSay(line)
        }
    }

    // MARK: 共用

    /// 原地重试那一颗（同 `KeeperConversation.landStopped`）。
    @MainActor
    private static func retry(_ said: String, _ lang: String) -> KeeperChatBlock {
        .picks(KeeperPicksModel([KeeperChip(AssistantConsentCopy.retry(lang), target: .retry(utterance: said))]))
    }

    /// 14:40 那一句前半截的草稿：星巴克 32 → 咖啡铺。
    private static func starbucksDraft(_ coffee: TransactionCategory, _ lang: String) -> ReceiptDraft {
        ReceiptDraft(shopID: coffee.id, merchant: L("星巴克", "Starbucks", lang), amount: 32, currencyCode: MockupFixture.currency,
                     date: at(14, 40))
    }

    /// 169 第三轮：星巴克 32 真的记上（只在调用方许写的库里：稿图数据集 / 单测的内存库），卡收成〔已记〕那一行（同 `MockupScreensAIA1` 74 的第一轮）。
    @MainActor
    private static func paidStarbucks(_ context: ModelContext, lang: String) -> KeeperDraftCardModel? {
        guard let coffee = ShopNaming.resolve("Coffee", context: context) else { return nil }
        return paidCard(starbucksDraft(coffee, lang), shop: coffee, previewID: "p_169", context, lang: lang)
    }

    /// 一张真的记上了的草稿卡（〔已记〕那一行：店、钱、小票号、时刻、店本月、章，都是 App 自己算的）。`draft.date` = 记在几点。
    /// ⛔ 会写库：只在调用方许写的库里调（169 / 186 的 `writes`）。
    @MainActor
    private static func paidCard(_ draft: ReceiptDraft, shop: TransactionCategory, previewID: String, _ context: ModelContext,
                                 lang: String) -> KeeperDraftCardModel? {
        guard let payment = try? ReceiptWriter.pay(draft, shop: shop, learn: false, context: context, now: draft.date),
              let receipt = ReceiptRules.transaction(payment.receiptID, context: context) else { return nil }
        // 店的写法同真的那条路与 74 / 136（中文「咖啡铺」、英文「Coffee」）；R5B 跟进之前这里英文印「Coffee shop」。
        let label = KeeperStubCopy.shopInTitle(shop, lang: lang)
        let money = STMoney.exact(receipt.amount, receipt.currencyCode)
        let month = KeeperFacts.shopMonth(shopName: shop.name, currency: receipt.currencyCode, now: MockupFixture.now, context: context)
        let card = KeeperDraftCardModel(previewID: previewID, draft: draft, learnRule: nil, utterance: "")
        card.state = .applied
        card.outcome = KeeperStubCopy.logged(
            merchant: receipt.merchant, amount: money, shopLabel: label,
            receiptNo: ReceiptRules.receiptNumber(of: receipt, context: context), at: receipt.date,
            monthTotal: STMoney.exact(month.total, receipt.currencyCode),
            stamps: StampEngine.activeAwardIDs(sourceID: receipt.id, context: context).count,
            recordID: payment.recordIDs.first, link: .route(.receipt(receipt.id), channel: .keeper), lang: lang)
        return card
    }

    // MARK: 186 重试也没用的另外几种（第五轮 R5B · UI-SPEC §3.24，接 173）

    /// 三轮，都不给「再试一次」。句子从 App 落句子的同一个函数来（`KeeperConversationCopy.noRetryLine`：服务器说「忙」，要等的秒数让到点落在稿图那一刻）：
    /// ① 10:31「这个月日用花了多少」→ 等 600 秒 →「联网的掌柜这会儿满了，10:41 之后再来；手记照常。」
    /// ② 10:45「星巴克 32，再看看今年咖啡一共多少」→ 星巴克 32 记上了（〔已记〕那一行）→ 等 1,200 秒 → 卡后面
    ///    「「星巴克 £32.00 → 咖啡铺」已经办好了；联网的掌柜这会儿满了，剩下的 11:05 之后再来；手记照常。」
    /// ③ 11:20「Tesco 12.4，再看看这个月日用一共多少」→ Tesco 12.40 记上了 → 到点已是明天 → 卡后面
    ///    「「Tesco £12.40 → 日用铺」已经办好了；今天联网的掌柜满了，剩下的明天再来；手记照常。」
    /// 办成的那一件点名用回执卡上那一行的标题（同 App 的 `doneTitles`），那一句排在卡后面（同 App 的 `landOffline` 先有卡办成的那一支）。
    /// `writes`：记小票只在稿图数据集里写（同 169）；单测拿内存库传 true。不写时 ②③ 落成没办成的那一句。
    @MainActor
    static func prepare186(_ router: AppRouter, _ context: ModelContext, writes: Bool = V7LaunchOptions.isMockupFixture) {
        KeeperHomeChrome.hidesSubtitle = true          // 稿图 `chat(…, { sub: '' })`
        let lang = MockupFixture.defaultLang
        router.go(.keeper)
        let chat = KeeperChat.shared
        chat.reset()
        let first = chat.begin(said: L("这个月日用花了多少", "How much on grocery this month", lang), at: at(10, 31), scrollsIntoView: false)
        first.say = KeeperSay(KeeperConversationCopy.noRetryLine(for: .busy(retryAfter: 600), now: at(10, 31), lang) ?? "")
        let rounds: [(said: String, when: Date, shop: String, merchant: String, amount: Double, wait: Int, previewID: String)] = [
            (L("星巴克 32，再看看今年咖啡一共多少", "Starbucks 32, then total coffee this year", lang), at(10, 45),
             "Coffee", L("星巴克", "Starbucks", lang), 32, 1_200, "p_186a"),
            (L("Tesco 12.4，再看看这个月日用一共多少", "Tesco 12.4, then total grocery this month", lang), at(11, 20),
             "Grocery", "Tesco", 12.4, 13 * 3_600, "p_186b"),
        ]
        for r in rounds {
            let turn = chat.begin(said: r.said, at: r.when, scrollsIntoView: false)
            let busy = AssistantTransportError.busy(retryAfter: r.wait)
            guard writes, let shop = ShopNaming.resolve(r.shop, context: context),
                  let card = paidCard(ReceiptDraft(shopID: shop.id, merchant: r.merchant, amount: r.amount, currencyCode: MockupFixture.currency,
                                                   date: r.when),
                                      shop: shop, previewID: r.previewID, context, lang: lang) else {
                turn.say = KeeperSay(KeeperConversationCopy.noRetryLine(for: busy, now: r.when, lang) ?? "")
                continue
            }
            turn.add(.draft(card))
            let done = card.outcome.map { [$0.title] } ?? []
            turn.add(.line(KeeperLineModel(KeeperSay(KeeperConversationCopy.noRetryLine(for: busy, done: done, now: r.when, lang) ?? ""))))
        }
    }
}
