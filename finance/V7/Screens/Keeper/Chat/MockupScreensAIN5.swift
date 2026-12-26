//
//  MockupScreensAIN5.swift
//  finance · v7 AI 接口批 · 第二轮 · 单元 N5 的稿图屏：93 94 95（欠条的方向 · 聊天这一头）
//
//  空壳由总控建（2026-11-11 晚），屏由单元 N5 填；聚合在 `MockupScreensAI.swift`。
//  写法照 `MockupScreensAIA1`：切到掌柜频道、往 `KeeperChat.shared` 里放这一屏的几轮；卡上的字一律走真的拼法
//  （草稿走 `propose_receipt` 的 `AssistantReceiptAA.make`、回执走付款 / 弹层办成之后的那两个 `outcome`、答案卡走 `KeeperIOUOweCard`），⛔ 不写死。
//  掌柜那一句（`say`）：93 没有；94 / 95 是稿图原话那种模型的答句，数从库里现算（还剩多少、欠几张）。
//  故事线一条（稿图 93 → 94 → 95）：19:40 记上别人付的 AA（小李 £24）→ 19:50 问「我还欠谁钱」→ 20:05 先还小王 100 → 20:07 还清小李 £24。
//  这里照着真的写一遍（夹具库里才写，`V7LaunchOptions.isMockupFixture`）：`ReceiptWriter.pay` 记下小李那份、`IOUEngine.settle` 在弹层上按「还了」，
//  回执的时刻改成稿图那一刻（写入函数按夹具钟 09:41 记；同 A1 / N4 的做法）。
//  补的数据：93–95 的电力（方向条「电力只扣这个」）照 78 先 `MockupFixture.seedPowerPlan`；夹具里小王那张（11.02 借入 £500、11.15 还了 £200）原样用；
//  记上的小李那张欠条备注改成「Nando's 晚饭 · 4 人 AA」（稿图 94 那一行带「晚饭」）。
//  与稿图不同、照实画的（写进 N5-NOTES ④）：95 的去处条在弹层上办成之后小字换成「已带你去过 · 点这儿再去一次」（FX-F · SD2 的规矩）；
//  95 第二轮「还清小李 £24」同样带去 96 那一层、留一条去处条（F3-13：一次还清也走这条路；稿图 0a10f38d 起也画了这一条）。
//

import Foundation
import SwiftData

enum MockupScreensAIN5 {
    static var screens: [MockupScreen] {
        [
            MockupScreen(id: "93-chat-owe-draft") { router, context in prepare93(router, context) },
            MockupScreen(id: "94-chat-owe") { router, context in prepare94(router, context) },
            MockupScreen(id: "95-chat-repay") { router, context in prepare95(router, context) },
        ]
    }

    private static var lang: String { MockupFixture.defaultLang }
    private static var zh: Bool { lang.hasPrefix("zh") }
    private static var li: String { zh ? "小李" : "Li" }
    private static func at(_ h: Int, _ m: Int) -> Date { MockupFixture.date(2026, 11, 24, h, m) }

    /// 切到掌柜频道、清掉会话流（第一轮），开一轮；稿图 93–95 都是 `sub: ''`（页眉不印副标题）。
    @MainActor
    private static func begin(_ router: AppRouter, said: String, _ h: Int, _ m: Int, reset: Bool = false) -> KeeperChatTurn {
        KeeperHomeChrome.hidesSubtitle = true
        router.go(.keeper)
        if reset { KeeperChat.shared.reset() }
        return KeeperChat.shared.begin(said: said, at: at(h, m), scrollsIntoView: false)
    }

    @MainActor
    private static func seedPower(_ context: ModelContext) {
        if V7LaunchOptions.isMockupFixture, PowerEngine.status(context: context) == nil {
            try? MockupFixture.seedPowerPlan(context: context)
        }
    }

    /// 「Nando’s 四个人 AA，小李付的，我欠他 24」那张草稿：照 `propose_receipt` 收到 `{amount: 24, aa: {people: 4, paid_by: 小李, amount_is: mine}}` 拼。
    @MainActor
    static func owedDraft(_ context: ModelContext) -> ReceiptDraft? {
        guard let food = ShopNaming.resolve("Food", context: context),
              let plan = try? AssistantReceiptAA.make(["people": 4, "paid_by": .string(li), "amount_is": "mine"], amount: MockupLongSum.ls(24),
                                                      currency: MockupFixture.currency, lang: lang) else { return nil }
        return ReceiptDraft(shopID: food.id, merchant: "Nando's", amount: plan.amount, currencyCode: MockupFixture.currency,
                            date: MockupFixture.date(2026, 11, 22, 19, 40), stickers: [.aa], source: ReceiptSource.keeper,
                            aa: plan.aa, shopName: food.name)
    }

    static func owedSaid(_ lang: String) -> String {
        L("Nando’s 四个人 AA，小李付的，我欠他 24", "Nando's split four ways, Li paid, I owe him 24", lang)
    }

    // MARK: - 93 我欠别人的草稿卡

    @MainActor
    static func prepare93(_ router: AppRouter, _ context: ModelContext) {
        seedPower(context)
        let t1 = begin(router, said: owedSaid(lang), 19, 40, reset: true)
        if let draft = owedDraft(context) {
            t1.add(.draft(KeeperDraftCardModel(previewID: "p_95", draft: draft, utterance: t1.said)))
        }
        let t2 = begin(router, said: L("跟小王借了 500", "Borrowed 500 from Wang", lang), 19, 45)
        let borrowed = ReceiptDraft(merchant: zh ? "小王" : "Wang", amount: 500, currencyCode: MockupFixture.currency,
                                    date: at(19, 45), source: ReceiptSource.keeper, entry: .borrowed)
        t2.add(.draft(KeeperDraftCardModel(previewID: "p_96", draft: borrowed, utterance: t2.said)))
    }

    // MARK: - 94 记上之后 + 我还欠谁钱

    /// 照 93 的那张按「记上」：真付一次（夹具库里，每次启动只调一次），回执卡那一行用草稿卡付款之后的同一个拼法。
    @MainActor
    static func payOwed(_ context: ModelContext) -> KeeperStubModel? {
        guard V7LaunchOptions.isMockupFixture, let draft = owedDraft(context),
              let shop = draft.shopID.flatMap({ ShopsEngine.shop(id: $0, context: context) }),
              let payment = try? ReceiptWriter.pay(draft, shop: shop, learn: false, context: context, now: MockupFixture.now) else { return nil }
        // 稿图 94 答案卡第一行「Nando's 晚饭 · 小李付的」：夹具里那张欠条的备注照稿图带上那顿饭的「晚饭」（总控 N5 追加第 7 条）。
        if let debt = payment.debtIDs.first.flatMap({ ReceiptRules.transaction($0, context: context) }) {
            debt.note = L("Nando's 晚饭 · 4 人 AA", "Nando's dinner · split 4 ways", lang)
        }
        var line: String?
        let outcome = AssistantPreviewDraftPay.outcome(payment, context: context, now: MockupFixture.now, lang: lang, paidLine: &line,
                                                       people: draft.aa?.people)
        guard let stub = outcome.stub else { return nil }
        return KeeperStubModel(stamp: stub.stamp, title: stub.title, sub: stub.sub, gain: stub.gain, recordID: outcome.recordID,
                               style: .done, link: stub.receiptID.map { .route(.receipt($0), channel: nil) }, titleTag: stub.titleTag)
    }

    @MainActor
    static func prepare94(_ router: AppRouter, _ context: ModelContext) {
        seedPower(context)
        let t1 = begin(router, said: owedSaid(lang), 19, 40, reset: true)
        if let stub = payOwed(context) {
            t1.say = KeeperSay(AssistantPreviewCopy.owedShareSay(mine: STMoney.compact(MockupLongSum.ls(24), MockupFixture.currency),
                                                                 shop: "Food", payer: li, lang))
            t1.add(.stub(stub))
        }
        let t2 = begin(router, said: L("我还欠谁钱", "Who do I owe", lang), 19, 50)
        let home = StreetSettings.homeCurrency
        if let line = KeeperIOUOweCard.say(context: context, lang: lang, home: home) { t2.say = KeeperSay(line) }
        if let card = KeeperIOUOweCard.card(context: context, now: MockupFixture.now, lang: lang, home: home) {
            t2.add(.answer(card))
        }
    }

    // MARK: - 95 还钱

    /// 在 96 那一层按「还了」：真还一次（夹具库里），回执卡那一行用 `propose_iou` 在弹层上办成之后的同一个拼法；回执的时刻改成稿图那一刻。
    @MainActor
    static func repay(_ iouID: UUID, amount: Double?, _ h: Int, _ m: Int, _ context: ModelContext) -> (strip: KeeperGoStripModel, stub: KeeperStubModel?)? {
        guard V7LaunchOptions.isMockupFixture, let row = IOUEngine.row(iouID, context: context), row.direction == .iOwe else { return nil }
        let c = row.currency
        let pay = amount ?? row.remaining
        let strip = KeeperGoStripModel(title: AssistantWriteToolsPagesCopy.oweStripTitle(row.who, STMoney.compact(row.remaining, c), lang),
                                       sub: KeeperChatCopy.alreadyTookYou(lang), icon: "swap",
                                       target: .route(.iou(iouID), channel: .keeper))
        guard let record = try? IOUEngine.settle(iouID, amount: pay, context: context, actor: .me, now: MockupFixture.now) else {
            return (strip, nil)
        }
        record.at = at(h, m)
        let place = AssistantWriteToolsPagesCopy.placeIOU(lang)
        let outcome = AssistantIOUPlans.outcome(record, iouID: iouID, owed: false, who: row.who, currency: c, kind: .settleIOU,
                                                proposed: pay, place: place, verb: L("还了", "Paid back", lang), context: context, lang: lang)
        guard let s = outcome.stub else { return (strip, nil) }
        return (strip, KeeperStubModel(stamp: s.stamp, title: s.title, sub: s.sub, recordID: record.id, style: .done,
                                       link: .route(.history, channel: nil), titleTag: s.titleTag))
    }

    @MainActor
    static func prepare95(_ router: AppRouter, _ context: ModelContext) {
        seedPower(context)
        _ = payOwed(context)          // 故事线：19:40 已经记上了小李那份（94）
        let c = MockupFixture.currency
        let wang = MockupFixture.IDs.iouWangBorrowed
        let t1 = begin(router, said: L("先还小王 100", "Pay Wang back 100", lang), 20, 5, reset: true)
        t1.say = KeeperSay(L("小王那张欠条开了，填的是 \(STMoney.compact(100, c))，按「还了」就行。",
                             "Wang's IOU is open with \(STMoney.compact(100, c)) filled in; tap \"Paid back\".", lang))
        if let done = repay(wang, amount: MockupLongSum.ls(100), 20, 6, context) {
            t1.add(.gostrip(done.strip))
            let left = IOUEngine.row(wang, context: context)?.remaining ?? 0
            let after = begin(router, said: "", 20, 6)
            after.say = KeeperSay(L("还好了，还欠小王 \(STMoney.compact(left, c))。", "Paid. You still owe Wang \(STMoney.compact(left, c)).", lang))
            if let stub = done.stub { after.add(.stub(stub)) }
        }
        // 第二轮照稿图 0a10f38d 的 95：说的是 94 那颗贴纸（F7-29「还清小李 £24」），一条去处条之后直接是回执卡、中间没有掌柜那一句。
        // 英文用 App 贴纸上的说法（`KeeperIOUOweCard.payOffChip`）：第三轮 S5 照英文稿改成「Pay Li £24 in full」，
        // 规则层的放手判据同时认了这种说法（`KeeperIOUPhrases.namedRepay`；M3-NOTES 问的 ② 由此了结）。
        let liIOU = IOUEngine.iOwe(context: context).first(where: { $0.kind == .split && $0.who == li })
        let liLeft = STMoney.compact(liIOU?.remaining ?? 24, c)
        let t2 = begin(router, said: KeeperIOUOweCard.payOffChip(li, amount: liLeft, lang), 20, 7)
        if let liIOU, let done = repay(liIOU.iouID, amount: nil, 20, 7, context) {
            t2.add(.gostrip(done.strip))
            if let stub = done.stub { t2.add(.stub(stub)) }
        }
        let t3 = begin(router, said: L("把我欠小李的和他欠我的抵掉", "Net what I owe Li against what he owes me", lang), 20, 8)
        t3.say = KeeperSay(L("这个办不了：欠条一张一张算，不相抵。两张各点一下「还了」「收到了」就行。",
                             "Can't do that: IOUs are counted one by one, never netted. Tap \"Paid back\" on one and \"Received\" on the other.", lang))
    }
}
