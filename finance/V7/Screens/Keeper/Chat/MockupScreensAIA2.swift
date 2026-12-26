//
//  MockupScreensAIA2.swift
//  finance · v7 AI 接口批 · 单元 A2 的稿图屏注册（`-v7Screen <id>` / 夹具模式下的 `paylog://mock/<id>`）
//
//  79-chat-answer · 80-chat-open · 81-chat-statement · 82-chat-trend · 83-chat-day · 84-chat-bank · 85-chat-ask · 202-chat-ask-long
//  写法照 `MockupScreensU6.swift`：prepare 运行时库里已是稿图数据集、路由在街区根页；这里切到掌柜频道、往 `KeeperChat.shared`
//  里放这一屏的几轮（`begin` → 设 `say` → `add` 块）。卡上的数从夹具库里算（引擎 / `KeeperCardDataBuilder` 的只读函数），⛔ 不写死；
//  这一屏要补的数据在本文件里补，并且先判 `V7LaunchOptions.isMockupFixture`（⛔ 不许往真库里写）。时间照稿图钉（`MockupFixture.date`）。
//  掌柜那一句话在这里拼（稿图屏不走模型）；数从同一份卡片数据来。
//  补的数据（都是为了版式能对上稿图）：
//  · 80：夹具 10 月 ≥ £50 只有 Amazon £59、房租 £1,200 两张，稿图 7 张 —— 补上稿图另外 5 张（Currys / Wagamama / Zara / Trainline〔税〕/ Tesco）；
//  · 83：夹具 11.08 是 Nando's £42.30 + TfL £2.70 两张，稿图是 4 张合计同样 £45.00 —— 换成稿图那 4 张（Pret 5.20 · Tesco 21.40 ·
//    Deliveroo 14.90，第 4 张稿图没印，补 Tesco Express 3.50 凑满 45.00）。
//  · 79（V1 补）：先调 `MockupScreensAIA1.refileTesco` —— 稿图 79 与 77 是同一刻的库（三行就是 77 的三行样例），夹具原样 Tesco 全在日用铺、
//    行下没有小字，和稿图那种「店 · 备注」两行的版式对不上；数照挪完、补完的库算（不是稿图的 41 张 £1,538.20）。
//  · 84 / 85（V1 补）：照稿图时间线把 14:03 的星巴克改成 £23.00（`replayEditTo23`，见那个函数）。
//  · 202（R6E 补）：顶格长的贴纸。稿图里的「星巴克 / Starbucks」「Nando's」换成品类名「咖啡 / Coffee」「晚饭 / dinner」（夹具不用真公司名，用户 11-09 裁定）；
//    贴纸的字是聊天里模型给的选项，稿图屏不走模型，直接写死（同 `MockupScreensAIW18.prepareWideChips`），不补库里的数据。
//  别的屏的数照夹具算，和稿图不同的地方见 docs/v7/ai/A2-NOTES.md ④、docs/v7/ai/V1-NOTES.md ②。
//

import Foundation
import SwiftData

enum MockupScreensAIA2 {
    static let screens: [MockupScreen] = [
        MockupScreen(id: "79-chat-answer") { router, context in prepare79(router, context) },
        MockupScreen(id: "80-chat-open") { router, context in prepare80(router, context) },
        MockupScreen(id: "81-chat-statement") { router, context in prepare81(router, context) },
        MockupScreen(id: "82-chat-trend") { router, context in prepare82(router, context) },
        MockupScreen(id: "83-chat-day") { router, context in prepare83(router, context) },
        MockupScreen(id: "84-chat-bank") { router, context in prepare84(router, context) },
        MockupScreen(id: "85-chat-ask") { router, context in prepare85(router, context) },
        MockupScreen(id: "202-chat-ask-long") { router, _ in prepare202(router) },
    ]

    private static var lang: String { MockupFixture.defaultLang }
    private static func at(_ h: Int, _ m: Int) -> Date { MockupFixture.date(2026, 11, 24, h, m) }

    /// 切到掌柜频道、清掉会话流，开一轮（稿图 prepare 塞的不滚到底）。
    @MainActor
    private static func turn(_ router: AppRouter, said: String, at: Date, reset: Bool = false) -> KeeperChatTurn {
        router.go(.keeper)
        if reset { KeeperChat.shared.reset() }
        return KeeperChat.shared.begin(said: said, at: at, scrollsIntoView: false)
    }

    // MARK: 79 答案卡（超过 20 张）

    @MainActor
    static func prepare79(_ router: AppRouter, _ context: ModelContext) {
        let lang = lang
        let now = MockupFixture.now
        MockupScreensAIA1.refileTesco(context)      // 同 77 那一刻的库（见文件头「补的数据」）
        var q = SearchEngine.Query()
        q.text = "Tesco"
        let yearStart = StreetClock.date(fromDayKey: "2026-01-01") ?? now
        let hits = SearchEngine.run(q, context: context).filter { $0.date >= yearStart && $0.date <= now && $0.currencyCode == "GBP" }
        let total = MoneyRounding.displaySum(hits.map(\.amount), times: 1, to: "GBP")
        let big = STMoney.exact(total, "GBP")
        var filter = SearchFilterState(text: "Tesco")
        filter.dateFrom = "2026-01-01"
        filter.dateTo = StreetClock.dayKey(now)
        let t = turn(router, said: L("今年的 Tesco 都列出来", "List all of this year's Tesco", lang), at: at(14, 12), reset: true)
        t.say = KeeperSay(L("今年 Tesco 有 \(hits.count) 张，一共 \(big)。", "\(hits.count) Tesco receipts this year, \(big) in total.", lang))
        let count = L("\(hits.count) 张", PeriodEngine.plural(hits.count, "receipt"), lang)
        t.add(.answer(KeeperAnswerCardModel(
            k: L("2026 · TESCO", "2026 · TESCO", lang), big: big,
            text: KeeperSay(L("\(count) · 新的在上", "\(count) · newest first", lang), bold: [count]),
            note: L("搜索口径：命中的行带符号相加，退款会抵减", "Search basis: signed sum of matching rows; refunds reduce it", lang),
            receiptIDs: hits.map(\.id), total: hits.count,
            more: hits.count > AssistantLimits.readMaxRows
                ? KeeperCardLink(KeeperChatCopy.seeAll(hits.count, lang), .route(.search(filter), channel: .ledger)) : nil,
            chips: [KeeperChip(L("只看 11 月", "Nov only", lang)), KeeperChip(L("最大的一张", "The biggest one", lang)),
                    KeeperChip(L("都改成日用", "Move all to Grocery", lang), lime: true)])))
    }

    // MARK: 80 答案卡展开

    @MainActor
    static func prepare80(_ router: AppRouter, _ context: ModelContext) {
        let lang = lang
        if V7LaunchOptions.isMockupFixture { patchOctober50(context: context, lang: lang) }
        var q = SearchEngine.Query()
        q.monthKeys = ["2026-10"]
        q.currency = "GBP"
        let hits = SearchEngine.run(q, context: context).filter { $0.countsTowardSpending && $0.amount >= 50 }
        let total = MoneyRounding.displaySum(hits.map(\.amount), times: 1, to: "GBP")
        let big = STMoney.exact(total, "GBP")
        let t = turn(router, said: L("把 10 月超过 50 镑的都列出来", "List everything over £50 in Oct", lang), at: at(14, 13), reset: true)
        t.say = KeeperSay(L("10 月 50 镑以上的有 \(hits.count) 张，一共 \(big)。",
                            "\(hits.count) receipts over £50 in Oct, \(big) in total.", lang))
        let count = L("\(hits.count) 张", PeriodEngine.plural(hits.count, "receipt"), lang)
        let card = KeeperAnswerCardModel(
            k: L("10 月 · ≥ £50", "OCT · ≥ £50", lang), big: big,
            text: KeeperSay(L("\(count) · 全在这儿", "\(count) · all here", lang), bold: [count]),
            receiptIDs: hits.map(\.id), total: hits.count)
        card.expanded = true
        t.add(.answer(card))
    }

    /// 10 月 ≥ £50：夹具只有 Amazon £59（10.14）和房租 £1,200（10.06）两张，稿图 7 张 —— 补上稿图另外 5 张
    /// （只在稿图数据集里动；重复调用不会多出来）。
    @MainActor
    static func patchOctober50(context: ModelContext, lang: String) {
        guard V7LaunchOptions.isMockupFixture else { return }
        // 夹具 5 月 / 7 月也有 Currys（鞋盒的键盘），所以按「10 月的 Currys」判重
        let monthStart = MockupFixture.date(2026, 10, 1, 0, 0), monthEnd = MockupFixture.date(2026, 11, 1, 0, 0)
        let all = (try? context.fetch(FetchDescriptor<Transaction>(predicate: #Predicate {
            $0.merchant == "Currys" && $0.date >= monthStart && $0.date < monthEnd
        }))) ?? []
        guard all.isEmpty else { return }
        let zh = lang.hasPrefix("zh")
        func add(_ d: Int, _ shop: String, _ merchant: String, _ amount: Double, _ note: String, tax: Bool = false) {
            let at = MockupFixture.date(2026, 10, d, 12, 0)
            context.insert(Transaction(amount: MockupLongSum.ls(amount), currencyCode: MockupLongSum.currencyCode, merchant: merchant, date: at, category: shop,
                                       cardName: "Visa 4821", createdAt: at, note: note,
                                       taxTag: tax ? Transaction.taxRelevantTag : nil, source: ReceiptSource.manual))
        }
        add(28, "Shopping", "Currys", 137.99, zh ? "显示器支架" : "monitor arm")
        add(25, "Food", "Wagamama", 52.60, zh ? "和朋友" : "with friends")
        add(21, "Shopping", "Zara", 72.00, zh ? "外套" : "coat")
        add(18, "Travel", "Trainline", 64.00, zh ? "去曼城" : "to Manchester", tax: true)
        add(9, "Grocery", "Tesco", 86.40, zh ? "大采购" : "big shop")
        try? context.save()
    }

    // MARK: 81 月结单卡

    @MainActor
    static func prepare81(_ router: AppRouter, _ context: ModelContext) {
        let lang = lang
        let t = turn(router, said: L("看看上个月的月结单", "Show me last month's statement", lang), at: at(14, 15), reset: true)
        guard let d = KeeperCardDataBuilder.statement(period: "last_period", currency: nil, context: context,
                                                      now: MockupFixture.now, lang: lang) else { return }
        let label = PeriodEngine.label(d.periodKey, lang: lang)
        let total = STMoney.whole(d.total, d.currency)
        var say = L("\(label)一共 \(total)，\(d.count) 张。", "\(label) came to \(total) across \(d.count) receipts.", lang)
        if let delta = d.vsPrevious, let prev = KeeperCardDataBuilder.previousLabel(of: d, context: context, lang: lang) {
            let x = STMoney.whole(abs(delta), d.currency)
            say = delta < 0
                ? L("\(label)一共 \(total)，\(d.count) 张，比 \(prev)少 \(x)。",
                    "\(label) came to \(total) across \(d.count) receipts, \(x) less than \(prev).", lang)
                : L("\(label)一共 \(total)，\(d.count) 张，比 \(prev)多 \(x)。",
                    "\(label) came to \(total) across \(d.count) receipts, \(x) more than \(prev).", lang)
        }
        t.say = KeeperSay(say)
        t.add(.statement(KeeperStatementCardModel(data: d, chips: [
            KeeperChip(L("9 月的呢", "And Sep?", lang)), KeeperChip(L("这个月到现在", "This month so far", lang)),
        ])))
    }

    // MARK: 82 趋势卡 + 电力

    @MainActor
    static func prepare82(_ router: AppRouter, _ context: ModelContext) {
        let lang = lang
        if V7LaunchOptions.isMockupFixture, PowerEngine.status(context: context) == nil {
            try? MockupFixture.seedPowerPlan(context: context)     // 第二轮问电力：稿图是规划派（本月电力 £1,200）
        }
        let t = turn(router, said: L("我的钱主要花在哪几类", "Where does most of my money go", lang), at: at(14, 16), reset: true)
        if let d = KeeperCardDataBuilder.trend(currency: nil, share: .full, excludeFixed: false, context: context,
                                               now: MockupFixture.now, lang: lang) {
            let names = d.top.map { $0.name.components(separatedBy: " · ").first ?? $0.name }
            let zh = names.joined(separator: "、")
            let en = names.map { $0.lowercased() }
            let enList = en.count > 1 ? en.dropLast().joined(separator: ", ") + " and " + (en.last ?? "") : (en.first ?? "")
            t.say = KeeperSay(L("近 \(d.points.count) 期花得最多的是\(zh)。",
                                "Over the last \(d.points.count) periods, most went on \(enList).", lang))
            t.add(.trend(KeeperTrendCardModel(data: d)))
        }
        let t2 = turn(router, said: L("电力还剩多少", "Power left?", lang), at: at(14, 17))
        let home = StreetSettings.homeCurrency
        if let s = PowerEngine.status(context: context) {
            let left = StreetMoney.whole(max(0, s.left), home), perDay = StreetMoney.whole(s.perDayLeft, home)
            t2.say = KeeperSay(L("电力还剩 \(left)，本期还有 \(s.daysLeft) 天，每天还能花 \(perDay)，\(s.paceLabel(lang: lang))。",
                                 "Power has \(left) left, \(s.daysLeft) days to go, \(perDay) a day. \(s.paceLabel(lang: lang)).", lang))
        }
        t2.add(.power(KeeperPowerBlockModel(currency: home)))
    }

    // MARK: 83 某一天的卡

    @MainActor
    static func prepare83(_ router: AppRouter, _ context: ModelContext) {
        let lang = lang
        if V7LaunchOptions.isMockupFixture { patchNov8(context: context, lang: lang) }
        let key = "2026-11-08"
        let t = turn(router, said: L("8 号那天我买了什么", "What did I buy on the 8th", lang), at: at(14, 18), reset: true)
        guard let d = KeeperCardDataBuilder.day(dayKey: key, context: context, now: MockupFixture.now, lang: lang) else { return }
        let big = KeeperDayCardCopy.big(d)
        let closed = d.status == .closed
        t.say = KeeperSay(L("8 号有 \(d.count) 张，一共 \(big)\(closed ? "，那天收了摊" : "")。",
                            "\(d.count) receipts on the 8th, \(big) in total\(closed ? "; that day was closed" : "").", lang))
        t.add(.day(KeeperDayCardModel(data: d, chips: [
            KeeperChip(L("那天走了哪儿", "Where did I go that day", lang), target: .route(.dayRoute(dayKey: key), channel: nil)),
            KeeperChip(L("9 号呢", "And the 9th?", lang)),
        ])))
    }

    /// 11.08 换成稿图那 4 张（见文件头）。只在稿图数据集里动；重复调用不会多出来。
    @MainActor
    static func patchNov8(context: ModelContext, lang: String) {
        guard V7LaunchOptions.isMockupFixture,
              let start = StreetClock.date(fromDayKey: "2026-11-08") else { return }
        let end = DayCloseEngine.nextDay(after: start)
        let rows = PeriodEngine.spendingReceipts(from: start, to: end, context: context)
        guard !rows.contains(where: { $0.merchant == "Pret" }) else { return }
        for r in rows { context.delete(r) }
        let zh = lang.hasPrefix("zh")
        func add(_ h: Int, _ m: Int, _ shop: String, _ merchant: String, _ amount: Double, _ note: String) {
            context.insert(Transaction(amount: MockupLongSum.ls(amount), currencyCode: MockupLongSum.currencyCode, merchant: merchant,
                                       date: MockupFixture.date(2026, 11, 8, h, m), category: shop,
                                       cardName: "Visa 4821", createdAt: MockupFixture.date(2026, 11, 8, h, m),
                                       note: note, source: ReceiptSource.manual))
        }
        add(9, 10, "Coffee", "Pret", 5.20, zh ? "早上" : "morning")
        add(13, 5, "Grocery", "Tesco", 21.40, zh ? "牛奶和水果" : "milk and fruit")
        add(19, 30, "Food", "Deliveroo", 14.90, zh ? "晚饭" : "dinner")
        add(21, 30, "Grocery", "Tesco Express", 3.50, zh ? "零食" : "snacks")
        try? context.save()
    }

    // MARK: 84 钱庄答案卡 + 一张小票

    @MainActor
    static func prepare84(_ router: AppRouter, _ context: ModelContext) {
        let lang = lang
        try? MockupFixture.seedAfterKeeperEntry(context: context, lang: lang)
        replayEditTo23(context: context)
        let t = turn(router, said: L("谁还欠我钱", "Who still owes me", lang), at: at(14, 20), reset: true)
        // 钱庄的数照 20 屏（`IOUEngine.owedToMe` / `iOwe`）；卡上的字照稿图 84（大数取整、一句「4 张欠条 · 我欠别人 £300」）。
        // 主币种的行照引擎给的先后（新 → 旧，同钱庄页；同一天的照钱庄页的先后），不再按钱数排：UI-SPEC §3.25「187 主币种那几行的先后」，
        // 设计 11-16 改了稿图 84 / 187（原来 84 照掌柜那句「最大的是小李的 £200」按钱数排，是画错了）。真 App 里的卡本来就是新的在上。
        // 真接线时这张卡由 B4 的 `get_bank(show: true)` 摆，字怎么写归 B4；这里只是稿图屏。
        let home = StreetSettings.homeCurrency
        let owed = IOUEngine.owedToMe(context: context).filter { $0.currency == home }
        let owe = IOUEngine.iOwe(context: context).filter { $0.currency == home }
        let owedTotal = MoneyRounding.displaySum(owed.map(\.amount), times: 1, to: home)
        let oweTotal = STMoney.whole(MoneyRounding.displaySum(owe.map(\.amount), times: 1, to: home), home)
        let big = STMoney.whole(owedTotal, home)
        // 掌柜那一句照旧点名最大的一张：另外取。`max(by:)` 一样大时留引擎先后里靠前的那张（只在严格更小时才换，已用小脚本量过）。
        if let top = owed.max(by: { $0.amount < $1.amount }) {
            let topMoney = STMoney.whole(top.amount, home)
            t.say = KeeperSay(L("还有 \(owed.count) 张没收回，一共 \(big)，最大的是\(top.who)的 \(topMoney)。",
                                "\(owed.count) IOUs still out, \(big) in total; the biggest is \(top.who)'s \(topMoney).", lang))
        }
        let count = L("\(owed.count) 张欠条", owed.count == 1 ? "1 IOU" : "\(owed.count) IOUs", lang)
        t.add(.answer(KeeperAnswerCardModel(
            k: L("IOU · 别人欠我", "IOU · OWED TO ME", lang), big: big,
            text: KeeperSay(L("\(count) · 我欠别人 \(oweTotal)", "\(count) · I owe \(oweTotal)", lang), bold: [count]),
            receiptIDs: owed.map(\.id), total: owed.count,
            more: KeeperCardLink(L("去钱庄 · 借还 ›", "To the Bank · IOUs ›", lang), .route(.bank(.ious), channel: .street)))))
        let id = MockupFixture.IDs.afterStarbucks
        let t2 = turn(router, said: L("打开刚才那笔", "Open the last one", lang), at: at(14, 21))
        let rows = (try? context.fetch(FetchDescriptor<Transaction>(predicate: #Predicate { $0.id == id }))) ?? []
        if let r = rows.first {
            let money = STMoney.exact(r.amount, r.currencyCode)
            t2.say = KeeperSay(L("\(r.merchant) \(money) 那张在这儿，点一下看全貌。", "The \(r.merchant) \(money) one is here; tap to see it all.", lang))
        }
        t2.add(.receiptRow(KeeperReceiptRowModel(receiptID: id)))
    }

    /// 84 / 85 在稿图时间线上排在 74 → 75 之后：14:03 那杯星巴克 14:05 被改成了 £23.00（74「刚才那笔改成 23」，稿图 84「星巴克 £23.00
    /// 那张」、85 的贴纸「14:03 · £23.00」）。这里照那条时间线真改一次（`ReceiptWriter.editAmount`，同 A1 `World.story(upTo: .edited)`），
    /// 屏上的数仍由引擎读出来。只在稿图数据集里动；已经改过就不再改。
    @MainActor
    static func replayEditTo23(context: ModelContext) {
        guard V7LaunchOptions.isMockupFixture,
              let t = ReceiptRules.transaction(MockupFixture.IDs.afterStarbucks, context: context), t.amount == 32 else { return }
        _ = try? ReceiptWriter.editAmount(t, to: 23, context: context)
    }

    // MARK: 85 追问贴纸

    @MainActor
    static func prepare85(_ router: AppRouter, _ context: ModelContext) {
        let lang = lang
        try? MockupFixture.seedAfterKeeperEntry(context: context, lang: lang)
        replayEditTo23(context: context)
        let starbucks = L("星巴克", "Starbucks", lang)
        let today = StreetClock.date(fromDayKey: StreetClock.dayKey(MockupFixture.now)) ?? MockupFixture.now
        let two = PeriodEngine.spendingReceipts(from: today, to: DayCloseEngine.nextDay(after: today), context: context)
            .filter { $0.merchant == starbucks }
        let t = turn(router, said: L("把星巴克那笔删了", "Delete the Starbucks one", lang), at: at(14, 22), reset: true)
        t.say = KeeperSay(L("今天有\(two.count == 2 ? "两" : " \(two.count) ")张星巴克，删哪一张？",
                            "There are \(two.count == 2 ? "two" : "\(two.count)") Starbucks receipts today. Which one?", lang))
        t.add(.picks(KeeperPicksModel(two.map { r in
            let label = "\(STDates.hm(r.date)) · \(STMoney.exact(r.amount, r.currencyCode))"
            return KeeperChip(label, target: .say(label))
        })))
        let t2 = turn(router, said: L("拉面 1180", "Ramen 1180", lang), at: at(14, 23))
        t2.say = KeeperSay(L("1180 是日元还是英镑？", "Is 1180 yen or pounds?", lang))
        t2.add(.picks(KeeperPicksModel([KeeperChip(L("¥ 日元 · 东京那条街", "¥ Yen · the Tokyo street", lang)),
                                        KeeperChip(L("£ 英镑", "£ Pounds", lang))])))
        // 第三轮是 A1 的草稿卡（缺店）：这里只按契约把模型摆上，卡怎么画归 A1。
        let t3 = turn(router, said: L("给妈妈买花 18", "Flowers for Mum 18", lang), at: at(14, 24))
        let shops = (try? context.fetch(FetchDescriptor<TransactionCategory>())) ?? []
        let candidates = ["buy", "daily", "other"].compactMap { key in shops.first { $0.systemKey == key }?.id }
        let draft = ReceiptDraft(merchant: L("花店", "Florist", lang), amount: 18, currencyCode: "GBP", date: at(14, 24))
        t3.add(.draft(KeeperDraftCardModel(previewID: "p_85", draft: draft, learnRule: nil, candidateShopIDs: candidates,
                                           utterance: L("给妈妈买花 18", "Flowers for Mum 18", lang))))
    }

    // MARK: 202 追问贴纸 · 字顶格长的时候

    /// 稿图 202：两轮追问，三颗贴纸各一行（字顶格长）；第二轮英文里后两颗短、排在同一行。贴纸怎么折行归 `KeeperPicksView` / `STFlexWrap`
    /// （和 85 同一个排法，设计说「行，不用调」），这里只摆夹具：字写死，不补库里的数据（见文件头）。
    @MainActor
    static func prepare202(_ router: AppRouter) {
        KeeperHomeChrome.hidesSubtitle = true               // 稿图 202 是 `chat(…, { sub: '' })`（同 185）
        let lang = lang
        let coffee = L("咖啡", "Coffee", lang)
        let t1 = turn(router, said: L("把咖啡那笔改成 5", "Change that coffee to 5", lang), at: at(14, 22), reset: true)
        t1.say = KeeperSay(L("这个月有三张咖啡，改哪一张？", "Three coffee receipts this month. Which one?", lang))
        let firstLabels: [String] = ["11.24 14:03 \(coffee) £23.00", "11.24 08:12 \(coffee) £4.60", "11.19 09:05 \(coffee) £4.60"]
        t1.add(.picks(KeeperPicksModel(firstLabels.map { KeeperChip($0, target: .say($0)) })))
        let t2 = turn(router, said: L("昨天晚饭那顿 96", "Yesterday's dinner, 96", lang), at: at(14, 25))
        t2.say = KeeperSay(L("这一顿怎么算？", "How should this one count?", lang))
        let secondLabels: [String] = [L("四个人 AA，我先付的，他们欠我", "Split by 4, I paid, they owe me", lang),
                                      L("我请客，他们三个人都不用还我", "My treat, nobody pays me back", lang),
                                      L("我一个人吃的", "I ate alone", lang)]
        t2.add(.picks(KeeperPicksModel(secondLabels.map { KeeperChip($0, target: .say($0)) })))
    }
}
