//
//  MockupScreensAIR6B.swift
//  finance · v7 AI 接口批 · 第六轮 R6B 的稿图屏注册（`-v7Screen <id>` / 夹具模式下的 `paylog://mock/<id>`）
//
//  197-chat-draft-cur（稿图 197，UI-SPEC §3.25「草稿卡上的币种」）：两轮 ——
//    第一轮：你说「拉面 1180 日元」12:31 → 一张日元的草稿**走真的那条路付掉**（`ReceiptWriter.pay` → `AssistantPreviewDraftPay.outcome`），
//    收成的回执卡小字里时刻后面多一截黑色加粗的「JPY 日元」；第二轮：你说「火锅 200 元」19:20，掌柜那一句 + 一张人民币的草稿卡（摆着、没付），
//    大数底下印「CNY 人民币」。主币种是英镑（夹具），所以两张都印。
//  199-chat-ask-yen（稿图 199，没联网时只写了 ¥）：「拉面 ¥1200」→ 掌柜问「1200 是日元还是人民币？」+ 两颗贴纸（点过的那颗带勾、整排灰掉，照 172）→
//    你说的就是那颗贴纸的字 → 掌柜那一句 + 一张日元的草稿卡（大数底下印「JPY 日元」）。贴纸和问句用 App 落句子的同一个函数（`KeeperCopy.yenOrYuan`）。
//  和稿图不一样的地方（都是预期内的）：
//    · 示例商户用品类名（拉面 / 火锅，英文 Ramen / Hotpot），不用稿图里的真公司名；
//    · 卡下那行小字不带稿图上多出来的那半句「币种不对就点「算了」…」（那一句是单元 R6W5）；
//    · 回执卡小字里的 No. 号、本月合计、章数都是夹具库里真算出来的数，和稿图的 No.0362 / ¥18,400 不一样；
//    · 两屏的页眉都没有副标题（稿图 `chat(…, { sub: '' })`，同 76 / 78 / 172）。
//  r6b-stub-cur（自检屏，稿图里没有这一屏；对的是设计的对照板 205「回执卡上的币种 · 对照」，板不注册，UI-SPEC §3.26 第 5 件）：从上到下五轮，
//    每轮一张草稿卡**走真的那条路付掉**（同 197 第一轮的 `paid(...)`），收成的回执卡五种小字：① 主币种（GBP 咖啡铺）不加 ② JPY 吃饭铺·本期：
//    「No.… · 12:31 · JPY 日元 · 本月 ¥…」③ JPY 吃饭铺·日子放在上一期（10 月 20 日；没有「本月」）④ 钱庄借出 EUR 40「19:02 · EUR 欧元」
//    ⑤ 别人付的 AA（JPY 一共 12000、4 个人、小李付的、我的那份 3000）：小字两行，第一行币种加粗、第二行「还了说「还小李 3000 日元」」。
//    每轮「你说的」那句是自己编的短句（中英），商户 / 人名用品类名和常见名，不用真公司名。号码、本月合计、章数都是夹具库里真算的数，和板上的不一样。
//  稿图屏不走模型：几轮直接摆上；这一屏要写库的那几笔先判 `V7LaunchOptions.isMockupFixture`（⛔ 不许往真库里写）。
//
import Foundation
import SwiftData

enum MockupScreensAIR6B {
    static let screens: [MockupScreen] = [
        MockupScreen(id: "197-chat-draft-cur") { router, context in prepare197(router, context) },
        MockupScreen(id: "199-chat-ask-yen") { router, context in prepare199(router, context) },
        MockupScreen(id: "r6b-stub-cur") { router, context in prepareStubCur(router, context) },
    ]

    private static func at(_ h: Int, _ m: Int) -> Date { MockupFixture.date(2026, 11, 24, h, m) }

    /// 切到掌柜频道、清掉会话流；页眉不印副标题。
    @MainActor
    private static func begin(_ router: AppRouter) {
        KeeperHomeChrome.hidesSubtitle = true
        router.go(.keeper)
        KeeperChat.shared.reset()
    }

    /// 掌柜那一句「带你去吃饭铺，店和时间我填好了，看一眼就付。」（同 73，店名加粗）。
    @MainActor
    private static func takingYouSay(_ shop: TransactionCategory, _ lang: String) -> KeeperSay {
        let label = ReceiptCopy.shopLabel(shop, lang: lang)
        return KeeperSay(L("带你去\(label)，店和时间我填好了，看一眼就付。",
                           "Taking you to the \(label). Shop and time are filled in; check and pay.", lang), bold: [label])
    }

    // MARK: 197 草稿卡上的币种

    @MainActor
    static func prepare197(_ router: AppRouter, _ context: ModelContext) {
        let lang = MockupFixture.defaultLang
        begin(router)
        guard let food = ShopNaming.resolve("Food", context: context) else { return }
        let chat = KeeperChat.shared

        // 第一轮：日元的一张付掉了（走真的那条路），收成回执卡；这一轮没有掌柜那一句。
        let said1 = L("拉面 1180 日元", "Ramen 1180 yen", lang)
        let t1 = chat.begin(said: said1, at: at(12, 31), scrollsIntoView: false)
        let ramen = ReceiptDraft(shopID: food.id, merchant: L("拉面", "Ramen", lang), amount: 1180, currencyCode: "JPY",
                                 date: at(12, 31), source: ReceiptSource.keeper)
        let card1 = KeeperDraftCardModel(previewID: "p_1971", draft: ramen, utterance: said1)
        if V7LaunchOptions.isMockupFixture, let paid = paid(ramen, shop: food, now: at(12, 31), context: context, lang: lang) {
            card1.outcome = paid
            card1.state = .applied
        }
        t1.add(.draft(card1))

        // 第二轮：人民币的一张摆着、没付。
        let said2 = L("火锅 200 元", "Hotpot 200 yuan", lang)
        let t2 = chat.begin(said: said2, at: at(19, 20), scrollsIntoView: false)
        t2.say = takingYouSay(food, lang)
        let hotpot = ReceiptDraft(shopID: food.id, merchant: L("火锅", "Hotpot", lang), amount: 200, currencyCode: "CNY",
                                  date: at(19, 20), source: ReceiptSource.keeper)
        t2.add(.draft(KeeperDraftCardModel(previewID: "p_1972", draft: hotpot, learnRule: true, utterance: said2)))
    }

    /// 草稿卡「付款」走的那一条路：写库（夹具库）→ 回执那一行。`now` = 按「付款」的那一刻（回执钉到这一刻；本月合计、算不算在本期都按它）。
    /// 别人付的 AA 的人数从草稿来（库里不记，同 `AssistantPreviewDraftPay.pay`）。
    @MainActor
    private static func paid(_ draft: ReceiptDraft, shop: TransactionCategory?, now: Date, context: ModelContext,
                             lang: String) -> KeeperStubModel? {
        guard let payment = try? ReceiptWriter.pay(draft, shop: shop, learn: false, context: context, now: now) else { return nil }
        if let first = payment.recordIDs.first, let record = HistoryEngine.record(id: first, context: context) {
            record.at = now
            try? context.save()
        }
        var paidLine: String?
        let outcome = AssistantPreviewDraftPay.outcome(payment, context: context, now: now, lang: lang, paidLine: &paidLine,
                                                       people: draft.aa?.people)
        guard let stub = outcome.stub else { return nil }
        let link: KeeperLinkTarget = .route(.receipt(stub.receiptID ?? payment.receiptID), channel: .keeper)
        return KeeperStubModel(stamp: stub.stamp, title: stub.title, sub: stub.sub, gain: stub.gain,
                               recordID: payment.recordIDs.first, style: .done, link: link, titleTag: stub.titleTag,
                               subBold: stub.subBold)
    }

    // MARK: r6b-stub-cur 回执卡上的币种 · 几种卡（自检，对的是板 205）

    /// 自检屏的一行：你说的、草稿、店（钱庄的 = nil）、按「付款」的那一刻。
    private struct StubRow {
        let said: String
        let shop: TransactionCategory?
        let now: Date
        let draft: ReceiptDraft
    }

    @MainActor
    static func prepareStubCur(_ router: AppRouter, _ context: ModelContext) {
        let lang = MockupFixture.defaultLang
        begin(router)
        guard let coffee = ShopNaming.resolve("Coffee", context: context), let food = ShopNaming.resolve("Food", context: context) else { return }
        // `now` = 按「付款」的那一刻；小票的日子（`draft.date`）只有 ③ 放在上一期，别的和付款同一刻。
        var rows: [StubRow] = []
        // ① 主币种：不加
        rows.append(StubRow(said: L("拿铁 32", "Latte 32", lang), shop: coffee, now: at(12, 31),
                            draft: ReceiptDraft(shopID: coffee.id, merchant: L("拿铁", "Latte", lang), amount: 32,
                                                currencyCode: MockupFixture.currency, date: at(12, 31), source: ReceiptSource.keeper)))
        // ② JPY · 本期：时刻后面加币种，后面还有「本月」
        rows.append(StubRow(said: L("拉面 1180 日元", "Ramen 1180 yen", lang), shop: food, now: at(12, 31),
                            draft: ReceiptDraft(shopID: food.id, merchant: L("拉面", "Ramen", lang), amount: 1180,
                                                currencyCode: "JPY", date: at(12, 31), source: ReceiptSource.keeper)))
        // ③ JPY · 不在本期（小票日子放在上一期：10 月 20 日）：没有「本月」那一截
        rows.append(StubRow(said: L("10 月 20 日 拉面 1180 日元", "Ramen 1180 yen on 20 Oct", lang), shop: food, now: at(12, 31),
                            draft: ReceiptDraft(shopID: food.id, merchant: L("拉面", "Ramen", lang), amount: 1180,
                                                currencyCode: "JPY", date: MockupFixture.date(2026, 10, 20, 12, 31),
                                                source: ReceiptSource.keeper)))
        // ④ 钱庄借出 EUR 40：小字只有时刻，币种也加在时刻后面
        rows.append(StubRow(said: L("借给小王 40 欧元", "Lent Wang 40 euros", lang), shop: nil, now: at(19, 2),
                            draft: ReceiptDraft(merchant: L("小王", "Wang", lang), amount: 40, currencyCode: "EUR", date: at(19, 2),
                                                source: ReceiptSource.keeper, entry: .lent)))
        // ⑤ 别人付的 AA（JPY、一共 12000、4 个人、小李付的、我的那份 3000）：小字两行
        let split = AASplitDraft.even(total: 12000, people: 4, currency: "JPY", payer: L("小李", "Li", lang))
        rows.append(StubRow(said: L("拉面 12000 日元 四个人 AA，小李付的", "Ramen 12000 yen, 4-way split, Li paid", lang), shop: food,
                            now: at(20, 10),
                            draft: ReceiptDraft(shopID: food.id, merchant: L("拉面", "Ramen", lang), amount: 12000, currencyCode: "JPY",
                                                date: at(20, 10), stickers: [.aa], source: ReceiptSource.keeper, aa: split)))
        for (index, row) in rows.enumerated() {
            let turn = KeeperChat.shared.begin(said: row.said, at: row.now, scrollsIntoView: false)
            let card = KeeperDraftCardModel(previewID: "p_20\(index + 1)", draft: row.draft, utterance: row.said)
            if V7LaunchOptions.isMockupFixture, let stub = paid(row.draft, shop: row.shop, now: row.now, context: context, lang: lang) {
                card.outcome = stub
                card.state = .applied
            }
            turn.add(.draft(card))
        }
    }

    // MARK: 199 只写了 ¥ 的追问

    @MainActor
    static func prepare199(_ router: AppRouter, _ context: ModelContext) {
        let lang = MockupFixture.defaultLang
        begin(router)
        guard let food = ShopNaming.resolve("Food", context: context) else { return }
        let chat = KeeperChat.shared
        let ask = KeeperCopy.yenOrYuan(amount: "1200", lang)

        // 第一轮：只写了 ¥ → 问一句，两颗贴纸；点过的那一颗带勾、整排灰掉（同 172）。
        let t1 = chat.begin(said: L("拉面 ¥1200", "Ramen ¥1200", lang), at: at(12, 5), scrollsIntoView: false)
        t1.say = KeeperSay(ask.question)
        let picks = KeeperPicksModel(ask.chips.map { KeeperChip($0) })
        if let yen = ask.chips.first { picks.markTook(yen) } else { picks.markPast() }
        t1.add(.picks(picks))

        // 第二轮：点了那颗贴纸 = 你说的下一句；草稿卡印的就是选的那一种。
        let said2 = ask.chips.first ?? ""
        let t2 = chat.begin(said: said2, at: at(12, 5), scrollsIntoView: false)
        t2.say = takingYouSay(food, lang)
        let ramen = ReceiptDraft(shopID: food.id, merchant: L("拉面", "Ramen", lang), amount: 1200, currencyCode: "JPY",
                                 date: at(12, 5), source: ReceiptSource.keeper)
        t2.add(.draft(KeeperDraftCardModel(previewID: "p_1991", draft: ramen, utterance: said2)))
    }
}
