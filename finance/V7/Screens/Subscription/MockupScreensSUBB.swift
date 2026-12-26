//
//  MockupScreensSUBB.swift
//  finance · v7 第三轮的稿图屏：103 104 106 107 108 109 112 125（设置里的订阅一族；单元 S2b）
//  + 新稿 383eaeea 补的 110 129 130 131 132 133 134 137 144 145（S4）
//
//  空壳由总控建（2026-11-12），聚合在 `Screens/Keeper/Chat/MockupScreensAI.swift`。
//  写法照 `MockupScreensU7` / `MockupScreensAIA3`：prepare 运行时库里是稿图数据集、路由在街区根页；订阅的状态用契约里的假实现设
//  （`SubscriptionCenter.shared.scripted?.show(…)`，夹具模式下 shared 装的就是假实现；日子与数照稿图，见 `SubscriptionFixtures`）。
//  ⛔ 不调 StoreKit、不连网。
//  · 103 / 104 / 106 / 107 / 125：设置 → 订阅（返回钮「‹ 设置」），各设一档。
//  · 108：稿图是「新来的人的第 28 天」（11.28 SAT · 131 章 · 今天 £12.40）—— 夹具模式下把库换成那位新来的人的一个月
//    （`MockupSUBB.newcomerDay28`），钟拨到 11.28 10:05（提醒是 10:00 起挂的）。
//  · 109：稿图画的是锁屏。照 71 那一屏的做法（用户 11-09：不要假锁屏）只摆通知本体：设置 → 订阅 → 「提醒你一次」那一行。
//  · 112：掌柜频道里三轮（订阅到哪天 / 怎么取消订阅 / 把 Netflix 的订阅取消），三句话各走一遍真的那条路（规则认 → 照快照拼 → 摆进会话流）。
//  · 110 / 129 / 130：掌柜页（副标题「现在用手机自带的 · 没联网」）+ 到期纸条三种 + 下面的会话流照常（`MockupSUBB.prepareLapse`）。
//  · 131–134：设置 → 订阅，各设一档（同 103 那一路）。
//  · 137：掌柜频道里五轮，每轮掌柜照实说一句联不上网的话（第一轮是「连不上」+「再试一次」，后四句取 `KeeperConversationCopy`，就是 App 里落这四种情况时说的那四句）。
//  · 144 / 145：两块对照板（`SubscriptionStateBoards`；返回钮「‹ 掌柜」、标题「账本设置」）。
//  自检屏（稿图没有；S2b 留下的，界面测试还在用）：id 以 `sub-` 开头。
//

import Foundation
import SwiftData

enum MockupScreensSUBB {

    /// 用 `manage` / `lapseChat` 注册的稿图屏（id 不是字面写在 `MockupScreen(id: "…")` 里的那几屏）。
    /// 给 `scripts/v7/shots/compare.py` 认「接线了」：它只认字面写法，见到 `MockupScreen(id: 变量` 时再读这张表（同 `MockupScreensU3.ids`）；
    /// 没有这张表时这 12 屏在实拍报告里标「未接线」、不进中位数与「差异大」。表与 `screens` 对不上会红（`S4MockupAlignTests`）。
    static let ids = ["103-sub-trial", "104-sub-active", "106-sub-cancelled", "107-sub-billing", "125-sub-promo",
                      "110-lapsed", "129-lapsed-billing", "130-lapsed-refund",
                      "131-sub-retry", "132-sub-expired", "133-sub-refunded", "134-sub-none"]

    static var screens: [MockupScreen] {
        [
            manage("103-sub-trial", .trial),
            manage("104-sub-active", .active),
            manage("106-sub-cancelled", .cancelled),
            manage("107-sub-billing", .grace),
            manage("125-sub-promo", .promo),
            MockupScreen(id: "108-trial-remind") { router, context in
                SubscriptionCenter.shared.scripted?.show(.trial)
                if MockupSUBB.fixtureMode { MockupSUBB.newcomerDay28(context, lang: MockupFixture.defaultLang) }
                router.go(.street); router.popToRoot()
            },
            MockupScreen(id: "109-trial-notify") { router, _ in
                SubscriptionCenter.shared.scripted?.show(.trial)
                router.go(.keeper)
                router.path = [.settings, .subscription(.manage), .subscription(.notice)]
            },
            MockupScreen(id: "112-chat-sub") { router, context in
                KeeperHomeChrome.hidesSubtitle = true          // 稿图 `chat(…, { sub: '' })`
                SubscriptionCenter.shared.scripted?.show(.active)
                router.go(.keeper); router.popToRoot()
                MockupSUBB.prepareChat(context: context, lang: MockupFixture.defaultLang)
            },

            // —— 新稿 383eaeea 补的（S4）——
            lapseChat("110-lapsed", .expired),
            lapseChat("129-lapsed-billing", .retry),
            lapseChat("130-lapsed-refund", .revoked),
            manage("131-sub-retry", .retry),
            manage("132-sub-expired", .expired),
            manage("133-sub-refunded", .revoked),
            manage("134-sub-none", .never),
            MockupScreen(id: "137-chat-cloud-limits") { router, _ in
                KeeperHomeChrome.hidesSubtitle = true          // 稿图 `chat(…, { sub: '' })`
                router.go(.keeper); router.popToRoot()
                MockupSUBB.prepareCloudLimits(lang: MockupFixture.defaultLang)
            },
            MockupScreen(id: "144-settings-sub-states") { router, _ in
                router.go(.keeper)
                router.path = [.subscription(.boardSettings)]
            },
            MockupScreen(id: "145-settings-online-states") { router, _ in
                router.go(.keeper)
                router.path = [.subscription(.boardOnline)]
            },

            // —— 自检（稿图没有）——
            manage("sub-retry", .retry),
            manage("sub-expired", .expired),
            manage("sub-revoked", .revoked),
            manage("sub-never", .never),
            manage("sub-promo-new", .promoNew),
            // 到期后掌柜频道里那张「续上」纸条（F8-36）：到期 / 没扣成过了宽限期 / 退款各一张。
            lapse("sub-lapse-note", .expired),
            lapse("sub-lapse-note-retry", .retry),
            lapse("sub-lapse-note-revoked", .revoked),
            // 设置第一行在没订过 / 到期时的样子。
            settings("sub-settings-never", .never, consent: false, ledger: false),
            settings("sub-settings-expired", .expired, consent: false, ledger: false),
            // 「掌柜联网」那一行：同意了但没订阅。
            settings("sub-settings-consent", .never, consent: true, ledger: true),
            // 街上的纸条另外两种：优惠价快结束（02.26 起）、已取消的最后 3 天。
            street("sub-note-offer", .promo, now: MockupFixture.date(2027, 2, 26, 10, 5)),
            street("sub-note-ending", .cancelled, now: MockupFixture.date(2026, 11, 28, 10, 5)),
            // S4 收尾 · RULINGS F10-75：在设置里点「再看一遍」走到第 4 步（UI-SPEC 56「这一种稿图没画」）。数据同稿图屏 56（只差那颗钮），
            // 走完过引导（夹具的 08.01，不清）、没订阅 ⇒ 钮写「看完了」、点了回设置（不出订阅页）。放这一组不放 U11：U11 那一组钉着正好四步。
            MockupScreen(id: "sub-guide-replay") { router, context in
                MockupScreensSUBA.show(.never)
                if MockupScreensU11.fixtureMode { MockupScreensU11.firstReceipt(context) }
                router.go(.keeper)
                router.popToRoot()
                router.push(.settings)
                router.startOnboarding(at: .power, returningTo: .keeper)
            },
        ]
    }

    /// 设置 → 订阅，开在那一档。
    private static func manage(_ id: String, _ fixture: SubscriptionFixture) -> MockupScreen {
        MockupScreen(id: id) { router, _ in
            SubscriptionCenter.shared.scripted?.show(fixture)
            router.go(.keeper)
            router.path = [.settings, .subscription(.manage)]
        }
    }

    /// 110 / 129 / 130：订阅换到那一档 → 掌柜页 → 纸条下面摆稿图那两轮（`LAPSE_CHAT`）。
    private static func lapseChat(_ id: String, _ fixture: SubscriptionFixture) -> MockupScreen {
        MockupScreen(id: id) { router, context in
            SubscriptionCenter.shared.scripted?.show(fixture)
            router.go(.keeper); router.popToRoot()
            MockupSUBB.prepareLapse(context: context, lang: MockupFixture.defaultLang)
        }
    }

    private static func lapse(_ id: String, _ fixture: SubscriptionFixture) -> MockupScreen {
        MockupScreen(id: id) { router, _ in
            SubscriptionCenter.shared.scripted?.show(fixture)
            KeeperChat.shared.reset()
            router.go(.keeper); router.popToRoot()
        }
    }

    private static func settings(_ id: String, _ fixture: SubscriptionFixture, consent: Bool, ledger: Bool) -> MockupScreen {
        MockupScreen(id: id) { router, context in
            SubscriptionCenter.shared.scripted?.show(fixture)
            try? MockupFixture.seedPowerPlan(context: context)
            if consent {
                AssistantConsentStore.set(.granted, now: MockupFixture.now)
                AssistantConsentStore.setCardRev(AssistantConsentStore.latestCardRev)   // 代表在 1.1 里点过新卡的人（下一版 · 截图记账）
            } else {
                AssistantConsentStore.reset()
            }
            SettingsPage.pendingScrollToLedger = ledger
            router.go(.keeper); router.popToRoot()
            router.push(.settings)
        }
    }

    private static func street(_ id: String, _ fixture: SubscriptionFixture, now: Date) -> MockupScreen {
        MockupScreen(id: id) { router, _ in
            SubscriptionCenter.shared.scripted?.show(fixture)
            if MockupSUBB.fixtureMode { StreetClock.now = { now } }
            router.go(.street); router.popToRoot()
        }
    }
}

/// 稿图屏的数据（单测也调）。
@MainActor
enum MockupSUBB {

    /// 只在 `-v7Fixture mockup`（内存库）里改数据、拨钟。
    static var fixtureMode: Bool { SharedModelContainer.shared.isMockupFixture }

    // MARK: 112

    /// 稿图 112 的三轮。三句话各走一遍真的那条路（S4 合线）：规则认句子（`KeeperSubscriptionRules.ask`，固定账单取夹具里在跑的那几条）→
    /// 照当前快照拼答句与去处条（`KeeperSubscriptionCopy.reply`）→ 摆进会话流（`SubscriptionChat.add`）—— 和对掌柜说这三句时是同一段代码。
    static func prepareChat(context: ModelContext, lang: String, chat: KeeperChat? = nil,
                            snapshot: SubscriptionSnapshot? = nil) {
        let snap = snapshot ?? SubscriptionCenter.shared.snapshot
        let bills = KeeperSubscriptionAsk.BillRef.running(context: context)
        func at(_ minute: Int) -> Date { MockupFixture.date(2026, 11, 24, 15, minute) }
        for (minute, said) in [(20, L("订阅到哪天", "When does my subscription renew", lang)),
                               (21, L("怎么取消订阅", "How do I cancel my subscription", lang)),
                               (22, L("把 Netflix 的订阅取消", "Cancel my Netflix subscription", lang))] {
            SubscriptionChat.post(said: said, snapshot: snap, lang: lang, bills: bills, at: at(minute), chat: chat, scrollsIntoView: false)
        }
    }

    // MARK: 110 / 129 / 130

    /// 稿图 `LAPSE_CHAT`：纸条下面的会话流照常 —— 手机自带的办不了的话（这个月 Tesco 都改成日用）回「这句要联网才答得了。」+「让掌柜联网」
    /// （同 App 里落这一种时的那一段，`KeeperChatMapper.needsCloud`）；它办得了的（星巴克 4.6）照常摆草稿卡。时间照稿图 09:12 / 09:14。
    static func prepareLapse(context: ModelContext, lang: String, chat: KeeperChat? = nil) {
        let chat = chat ?? KeeperChat.shared
        chat.reset()
        func at(_ minute: Int) -> Date { MockupFixture.date(2026, 11, 24, 9, minute) }
        let ask = chat.begin(said: L("这个月 Tesco 都改成日用", "This month's Tesco → Grocery", lang), at: at(12), scrollsIntoView: false)
        KeeperChatMapper.needsCloud(to: ask, lang: lang)
        guard let coffee = ShopNaming.resolve("Coffee", context: context) else { return }
        let said = L("星巴克 4.6", "Starbucks 4.6", lang)
        let log = chat.begin(said: said, at: at(14), scrollsIntoView: false)
        let draft = ReceiptDraft(shopID: coffee.id, merchant: L("星巴克", "Starbucks", lang), amount: 4.6,
                                 currencyCode: MockupFixture.currency, date: at(14))
        log.add(.draft(KeeperDraftCardModel(previewID: "p_lapse", draft: draft, utterance: said)))
    }

    // MARK: 137

    /// 稿图 137：五轮，每轮掌柜只有一句。第一轮（R7A，2026-11-17：从 88 搬来，给变长了的同意卡腾地方）放在最前面：「删了章会少吗」09:58 →
    /// 「现在连不上，这句我答不了…」+「再试一次」（原地重试同一句）；后四轮都不带「再试一次」。「12 月 1 日」= 稿图那一档的下一次续费日（订阅中 · 下次 12.01）。
    static func prepareCloudLimits(lang: String, chat: KeeperChat? = nil) {
        let chat = chat ?? KeeperChat.shared
        chat.reset()
        let first = L("删了章会少吗", "Do I lose stamps if I delete", lang)
        let offline = chat.begin(said: first, at: MockupFixture.date(2026, 11, 24, 9, 58), scrollsIntoView: false)
        offline.say = KeeperSay(AssistantConsentCopy.offline(lang))
        offline.add(.picks(KeeperPicksModel([KeeperChip(AssistantConsentCopy.retry(lang), target: .retry(utterance: first))])))
        func at(_ minute: Int) -> Date { MockupFixture.date(2026, 11, 24, 10, minute) }
        let rows: [(said: String, minute: Int, say: String)] = [
            (L("今年的 Tesco 都列出来", "All of this year's Tesco", lang), 2, KeeperConversationCopy.subscriptionRejected(lang)),
            (L("8 号那天买了什么", "What did I buy on the 8th", lang), 5, KeeperConversationCopy.deviceLimitReached(nil, lang)),
            (L("钱主要花在哪几类", "Where most money goes", lang), 9,
             KeeperConversationCopy.periodUsedUp(resetsAt: MockupFixture.date(2026, 12, 1, 9, 41), lang)),
            (L("咖啡额度改成 150", "Set coffee limit to 150", lang), 12, KeeperConversationCopy.quotaUsedUp(lang)),
        ]
        for row in rows {
            let turn = chat.begin(said: row.said, at: at(row.minute), scrollsIntoView: false)
            turn.say = KeeperSay(row.say)
        }
    }

    // MARK: 108

    /// 稿图 108 那位「新来的人」：11.01 开街，到 11.28 上午一共 131 张小票（今天 2 张 £12.40）、收了 25 天的摊。
    /// 街上看得见的四家照稿图：咖啡 £42 · 9 次 / 日用 £226 · 8 次 / 出行 £88 · 15 次 / 吃饭 12 次（稿图只露出「£3」，这里定 £318）；
    /// 看不见的几家是为了凑出稿图的「131 张」「本月 £2,204」定的（买买 40 张 £200.40、玩乐 45 张 £114、房子 1 张 £1,200、订阅 1 张 £15.99）。
    /// 今天的两张照稿图（Costa £3.90、Tesco £8.50）；别的小票的商户用品类名，不用真公司名。
    static func newcomerDay28(_ context: ModelContext, lang: String) {
        let zh = lang.hasPrefix("zh")
        let now = MockupFixture.date(2026, 11, 28, 10, 5)
        StreetClock.now = { now }
        try? MockupFixture.clearAll(context)
        StreetSettings.firstOpenAt = MockupFixture.date(2026, 11, 1, 9, 0)
        try? ShopsEngine.seedIfEmpty(context: context)
        // 街上的顺序照稿图（同夹具 `MockupBuilder.buildShops`）：咖啡 · 日用 · 出行 · 吃饭 · 买买 · 玩乐 · 房子 · 订阅 · 其他。
        let order = ["coffee", "daily", "go", "eat", "buy", "play", "home", "sub", "other"]
        for shop in ShopsEngine.allShops(context: context) {
            if let key = shop.systemKey, let index = order.firstIndex(of: key) { shop.sortOrder = index }
        }

        func add(_ key: String, _ merchant: String, _ pence: Int, _ date: Date, note: String? = nil) {
            guard let shop = DefaultShops.shop(systemKey: key) else { return }
            let tx = Transaction(amount: Double(pence) / 100, currencyCode: MockupFixture.currency, merchant: merchant, date: date,
                                 category: shop.canonicalName, cardName: "Visa 4821", createdAt: date, note: note,
                                 source: ReceiptSource.manual)
            context.insert(tx)
            context.insert(Award(kind: .stamp, earnedAt: date, dayKey: StreetClock.dayKey(date), sourceID: tx.id))
        }
        /// `count` 张、一共 `pence` 便士，摊在 11.01–11.27：每张一样多，零头加在第一张上。
        func spread(_ key: String, _ merchant: String, count: Int, pence: Int, hour: Int) {
            guard count > 0 else { return }
            let each = pence / count
            for i in 0..<count {
                let day = 1 + (i * 27 / count)
                add(key, merchant, each + (i == 0 ? pence - each * count : 0),
                    MockupFixture.date(2026, 11, day, hour + i % 3, (i * 7) % 60))
            }
        }
        spread("coffee", zh ? "咖啡" : "Coffee", count: 8, pence: 4_200 - 390, hour: 8)
        spread("daily", zh ? "超市" : "Groceries", count: 7, pence: 22_600 - 850, hour: 17)
        spread("go", zh ? "公交" : "Bus", count: 15, pence: 8_800, hour: 7)
        spread("eat", zh ? "午饭" : "Lunch", count: 12, pence: 31_800, hour: 12)
        spread("buy", zh ? "网购" : "Online order", count: 40, pence: 20_040, hour: 19)
        spread("play", zh ? "电影" : "Cinema", count: 45, pence: 11_400, hour: 20)
        add("home", zh ? "房租" : "Rent", 120_000, MockupFixture.date(2026, 11, 6, 9, 0))
        add("sub", zh ? "视频会员" : "Streaming", 1_599, MockupFixture.date(2026, 11, 6, 9, 5))
        add("coffee", "Costa", 390, MockupFixture.date(2026, 11, 28, 9, 30), note: zh ? "周末的第一杯" : "first of the weekend")
        add("daily", "Tesco", 850, MockupFixture.date(2026, 11, 28, 10, 2), note: zh ? "面包和鸡蛋" : "bread and eggs")
        try? context.save()

        // 收摊 25 / 27 天：11.09、11.16 两天没收，别的都收了（昨天 11.27 收了 —— 稿图没有「昨天没收摊」那张纸条）。
        for day in 1...27 where day != 9 && day != 16 {
            let key = StreetClock.dayKey(MockupFixture.date(2026, 11, day, 12, 0))
            if DayCloseEngine.canClose(dayKey: key, context: context) { _ = try? DayCloseEngine.close(dayKey: key, context: context) }
        }
        _ = try? ItemsEngine.checkMilestones(context: context)
        _ = ItemsEngine.consumeArrivals()
        try? context.save()
    }
}
