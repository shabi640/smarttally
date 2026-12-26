//
//  MockupScreensAIW18.swift
//  finance · v7 AI 接口批 · 一步摆出几张要按的卡的两屏（稿图 200 / 201，第六轮 R6C）+ 一屏自检（w18-chips-wide）
//
//  RULINGS H5-112「一句话提了几张草稿：一次全摆出来」—— 第五批 W18 时稿图没有两张要按的卡同屏的画法，当时这里先放了两屏自检
//  （w18-two-drafts / w18-draft-confirm）；第六轮稿图补了 200 / 201（UI-SPEC §3.18 / §3.25「一步摆出几张要按的卡」），这两屏改成照稿图：
//  · 200-chat-two-drafts：「午饭 15，咖啡 3.5」→ 两张草稿（吃饭铺 · 午饭 · £15.00；咖啡铺 · 咖啡 · £3.50），两张都有店；
//  · 201-chat-draft-confirm：「拿铁 4.6，咖啡额度改成 150」→ 一张草稿（咖啡铺 · 拿铁 · £4.60）+ 一张确认小票（咖啡额度 £120 → £150，No.P-101）。
//  两屏都没有掌柜那一句（要等几张了结了才说）、没有页眉副标题；每张自己那行小字不印，只在最后一张底下印一句（`KeeperStepNote`，同一个 `stepID`）。
//  稿图里的真店名（Nando's / 星巴克 / Pret）换成品类名（夹具不用真公司名），这是预期内的字差。
//  · w18-chips-wide（总控追加：`ask_choice` 选项上限改按字宽算）：三颗 32 个英文字符的贴纸（跟进二起上限是 32；第一版是 24）、四颗 16 个汉字的贴纸 —— 两种上限顶格，
//    看贴纸那一排有没有顶出屏、换行对不对（稿图 85 是照着短贴纸画的）。贴纸的字中英界面一样（要看的就是这两种顶格的长度）。这一屏是自检，稿图里没有。
//  稿图屏不走模型：卡直接摆上（与 170 同一种做法）。
//
import Foundation
import SwiftData

enum MockupScreensAIW18 {
    static let screens: [MockupScreen] = [
        MockupScreen(id: "200-chat-two-drafts") { router, context in prepareTwoDrafts(router, context) },
        MockupScreen(id: "201-chat-draft-confirm") { router, context in prepareDraftAndSlip(router, context) },
        MockupScreen(id: "w18-chips-wide") { router, _ in prepareWideChips(router) },
    ]

    private static func at(_ h: Int, _ m: Int) -> Date { MockupFixture.date(2026, 11, 24, h, m) }

    @MainActor
    private static func begin(_ router: AppRouter, said: String, at time: Date? = nil) -> KeeperChatTurn {
        KeeperHomeChrome.hidesSubtitle = true
        router.go(.keeper)
        let chat = KeeperChat.shared
        chat.reset()
        return chat.begin(said: said, at: time ?? at(12, 41), scrollsIntoView: false)
    }

    // MARK: 200 · 一步两张草稿

    @MainActor
    static func prepareTwoDrafts(_ router: AppRouter, _ context: ModelContext) {
        let lang = MockupFixture.defaultLang
        let said = L("午饭 15，咖啡 3.5", "Lunch 15, coffee 3.5", lang)
        let turn = begin(router, said: said, at: at(12, 40))
        guard let food = ShopNaming.resolve("Food", context: context),
              let coffeeShop = ShopNaming.resolve("Coffee", context: context) else { return }
        let lunch = ReceiptDraft(shopID: food.id, merchant: L("午饭", "Lunch", lang), amount: 15,
                                 currencyCode: MockupFixture.currency, date: at(12, 40))
        let coffee = ReceiptDraft(shopID: coffeeShop.id, merchant: L("咖啡", "Coffee", lang), amount: 3.5,
                                  currencyCode: MockupFixture.currency, date: at(12, 40))
        let step = UUID()                                                    // 同一步一起摆的两张共用一个记号（R6C）
        let first = KeeperDraftCardModel(previewID: "p_181", draft: lunch, learnRule: nil, utterance: said)
        let second = KeeperDraftCardModel(previewID: "p_182", draft: coffee, learnRule: nil, utterance: said)
        first.stepID = step
        second.stepID = step
        turn.add(.draft(first))
        turn.add(.draft(second))
    }

    // MARK: 201 · 一步一张草稿 + 一张确认小票

    @MainActor
    static func prepareDraftAndSlip(_ router: AppRouter, _ context: ModelContext) {
        let lang = MockupFixture.defaultLang
        let said = L("拿铁 4.6，咖啡额度改成 150", "Latte 4.6, set coffee limit to 150", lang)
        let turn = begin(router, said: said, at: at(14, 31))
        guard let coffee = ShopNaming.resolve("Coffee", context: context) else { return }
        let latte = ReceiptDraft(shopID: coffee.id, merchant: L("拿铁", "Latte", lang), amount: 4.6,
                                 currencyCode: MockupFixture.currency, date: at(14, 31))
        let step = UUID()                                                    // 同一步一起摆的两张共用一个记号（R6C）
        let draft = KeeperDraftCardModel(previewID: "p_183", draft: latte, learnRule: nil, utterance: said)
        draft.stepID = step
        turn.add(.draft(draft))
        if PowerEngine.shopStatus(shopID: coffee.id, context: context) == nil, V7LaunchOptions.isMockupFixture {
            try? MockupFixture.seedPowerPlan(context: context)
        }
        let label = lang.hasPrefix("zh") ? ReceiptCopy.shopLabel(coffee, lang: lang) : ReceiptCopy.shopName(coffee, lang: lang)   // 同 92 的小票标题
        let cur = MockupFixture.currency
        let status = PowerEngine.shopStatus(shopID: coffee.id, context: context)
        let fromLimit = status?.limit ?? 120
        let from = STMoney.whole(fromLimit, cur), to = STMoney.whole(150, cur)
        var lines = [KeeperCardLine(L("每月额度", "Monthly limit", lang), "\(from) → \(to)", emphasis: to)]
        if let status {
            lines.append(KeeperCardLine(L("本月还剩", "Left this month", lang),
                                        "\(STMoney.exact(status.left, cur)) → \(STMoney.exact(status.left + 150 - status.limit, cur))"))
        }
        let slip = KeeperConfirmCardModel(previewID: "p_101", number: AssistantPreviewStore.number("p_101"),
                                          title: L("\(label)额度 · \(from) → \(to)", "\(label) limit · \(from) → \(to)", lang),
                                          said: L("你说：「拿铁 4.6，咖啡额度改成 150」", "You said: \"Latte 4.6, set coffee limit to 150\"", lang),
                                          lines: lines, okTitle: KeeperChatCopy.ok(lang), okIcon: "check")
        slip.stepID = step
        turn.add(.confirm(slip))
    }

    // MARK: 顶格的贴纸（ask_choice 的新上限）

    @MainActor
    static func prepareWideChips(_ router: AppRouter) {
        let lang = MockupFixture.defaultLang
        let t1 = begin(router, said: L("把那笔删了", "Delete that one", lang))
        t1.say = KeeperSay(L("你说的是哪一笔？", "Which one do you mean?", lang))
        t1.add(.picks(KeeperPicksModel(["Noodle bar · Tue 18 Nov 26 12:40", "Corner coffee · Tue 18 Nov 18:05", "Bus to work · Wed 19 Nov 08:10am"]
            .map { KeeperChip($0) })))
        let t2 = KeeperChat.shared.begin(said: L("那天买的东西改到吃饭铺", "Move that day's one to Food", lang), at: at(12, 43),
                                         scrollsIntoView: false)
        t2.say = KeeperSay(L("是哪一样？", "Which one?", lang))
        t2.add(.picks(KeeperPicksModel(["十一月十八号中午在面馆吃的那碗面", "十一月十八号晚上买的那杯热咖啡了",
                                         "十一月十九号早上坐的那趟公交车了", "十一月二十号下午买的那盒小点心呀"].map { KeeperChip($0) })))
    }
}
