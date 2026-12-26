//
//  MockupScreensAIA1.swift
//  finance · v7 AI 接口批 · 单元 A1 的稿图屏注册（`-v7Screen <id>` / 夹具模式下的 `paylog://mock/<id>`）
//
//  73-chat-draft · 74-chat-paid · 75-chat-confirm · 76-chat-states · 77-chat-bulk · 78-chat-aa · 91-chat-undo · 92-chat-setting
//  （+ 自检 `a1-draft-noshop`：85 屏第三轮那张缺店的草稿卡单独一屏 —— 85 屏归 A2 注册，这张卡的视图归 A1。）
//  写法照 `MockupScreensU6.swift`：prepare 运行时库里已是稿图数据集、路由在街区根页；这里切到掌柜频道、往 `KeeperChat.shared`
//  里放这一屏的几轮（`begin` → 设 `say` → `add` 块）。卡上的数从夹具库里算（引擎的只读函数），⛔ 不写死；
//  这一屏要补的数据在本文件里补，并且先判 `V7LaunchOptions.isMockupFixture`（⛔ 不许往真库里写）。时间照稿图钉（`MockupFixture.date`）。
//
//  稿图的故事线是一条：14:03 付了「星巴克 32」（73 → 74）→ 14:05 改成 23（74 → 75）→ 14:06 删了早上那杯（75 → 76）→ 撤销 / 收摊（91）。
//  这里照着真的写一遍（`ReceiptWriter.pay` / `editAmount` / `delete`，夹具库里才写），卡上的数就是写完之后引擎算出来的。
//  补的数据（写进 A1-NOTES ④）：
//  · 74–76、78、91、92 的电力：11 月夹具默认不设电力（01 看看派），这几屏先 `MockupFixture.seedPowerPlan`（£1,200，同 02 屏）。
//  · 回执的时间和「掌柜做的」：改 / 删的回执由写入函数按「现在」（夹具钟 09:41）记、记成「我做的」；这里改成稿图那一刻（14:05 / 14:06）和掌柜。
//  · 77：夹具里的 Tesco 全在日用铺（FIXTURE §3 规则）、11 月今天以前只有 3 张。这一屏把那 3 张挪到买买 / 吃饭（第二张改叫
//    Tesco Express 去吃饭），再补 9 张照稿图的 Tesco（含稿图样例那三笔 11.22 £21.40 / 11.18 £6.80 / 11.12 £38.20；
//    挪的加补的 = 买买 7、吃饭 5、一共 12 张 £184.60，同稿图）。卡上的数全按补完的库算；「日用铺本月」起点是夹具自己的数（不是稿图的 £226）。
//  · 78：只摆两张草稿（除了设电力不写库）；AA 的名字照稿图（阿明、小周、Sam）。N5 照改版：方向条、「我付的」、借出前面没有掌柜那句。
//  ⛔ 掌柜那一句（`say`）是这一屏的稿图原话（掌柜引擎 / 模型那一路由 A3 / F5 接）；卡上的字按各接口的拼法在这里拼一遍。
//

import Foundation
import SwiftData

enum MockupScreensAIA1 {

    static let screens: [MockupScreen] = [
        MockupScreen(id: "73-chat-draft") { router, context in prepare73(router, context) },
        MockupScreen(id: "74-chat-paid") { router, context in prepare74(router, context) },
        MockupScreen(id: "75-chat-confirm") { router, context in prepare75(router, context) },
        MockupScreen(id: "76-chat-states") { router, context in noSubtitle(); prepare76(router, context) },
        MockupScreen(id: "77-chat-bulk") { router, context in prepare77(router, context) },
        MockupScreen(id: "78-chat-aa") { router, context in noSubtitle(); prepare78(router, context) },
        MockupScreen(id: "91-chat-undo") { router, context in noSubtitle(); prepare91(router, context) },
        MockupScreen(id: "92-chat-setting") { router, context in noSubtitle(); prepare92(router, context) },
        MockupScreen(id: "a1-draft-noshop") { router, context in prepareNoShop(router, context) },
    ]

    /// 稿图 76 / 78 / 91 / 92 是 `chat(…, { sub: '' })`：页眉没有副标题（88 同样，在 `MockupScreensAIA3`）。
    /// 这五屏的共同点是内容一屏摆不下（两张确认小票 / 两张草稿卡 / 四轮结果 / 在想 + 连不上 + 同意卡），稿图去掉副标题腾地方；
    /// App 里会话流本来就能滚，页眉不跟着内容多少变高变矮 ⇒ 一律印副标题，只在这几屏的夹具里去掉（`KeeperHomeChrome`）。
    @MainActor static func noSubtitle() { KeeperHomeChrome.hidesSubtitle = true }

    // MARK: - 73 草稿卡

    @MainActor static func prepare73(_ router: AppRouter, _ context: ModelContext) {
        let lang = MockupFixture.defaultLang
        guard let coffee = World.shop("Coffee", context) else { return }
        let turn = World.begin(router, said: L("星巴克 32", "Starbucks 32", lang), 14, 3)
        let label = ReceiptCopy.shopLabel(coffee, lang: lang)
        turn.say = KeeperSay(L("带你去\(label)，店和时间我填好了，看一眼就付。",
                               "Taking you to the \(label). Shop and time are filled in; check and pay.", lang), bold: [label])
        turn.add(.draft(KeeperDraftCardModel(previewID: "p_81", draft: World.starbucksDraft(coffee, lang), learnRule: true,
                                             utterance: L("星巴克 32", "Starbucks 32", lang))))
    }

    // MARK: - 74 回执卡 + 确认小票（改）

    @MainActor static func prepare74(_ router: AppRouter, _ context: ModelContext) {
        let lang = MockupFixture.defaultLang
        guard let story = World.story(context, lang: lang, upTo: .paid) else { return }
        World.paidTurn(router, story, context, lang: lang)
        let said = L("刚才那笔改成 23", "Change the last one to 23", lang)
        let turn = World.begin(router, said: said, 14, 5)
        turn.add(.confirm(World.editCard(story, context, lang: lang)))
    }

    // MARK: - 75 确认小票（删）

    @MainActor static func prepare75(_ router: AppRouter, _ context: ModelContext) {
        let lang = MockupFixture.defaultLang
        guard let story = World.story(context, lang: lang, upTo: .edited) else { return }
        World.editedTurn(router, story, context, lang: lang)
        let turn = World.begin(router, said: L("把早上那杯星巴克删了", "Delete this morning's Starbucks", lang), 14, 6)
        if let card = World.deleteCard(context, lang: lang) { turn.add(.confirm(card)) }
    }

    // MARK: - 76 四种结果

    @MainActor static func prepare76(_ router: AppRouter, _ context: ModelContext) {
        let lang = MockupFixture.defaultLang
        guard let story = World.story(context, lang: lang, upTo: .edited) else { return }
        // 删之前先把「删了会怎样」算好（卡上那一行的小字照它），再真的删掉。
        guard let deleteCard = World.deleteCard(context, lang: lang),
              let morning = ReceiptRules.transaction(MockupFixture.IDs.todayStarbucks, context: context) else { return }
        let stamps = StampEngine.activeAwardIDs(sourceID: morning.id, context: context).count
        let money = STMoney.exact(morning.amount, morning.currencyCode)
        let merchant = morning.merchant
        guard let record = try? ReceiptWriter.delete(morning, context: context) else { return }
        World.stamp(record, 14, 6, context)
        _ = story

        let t1 = World.begin(router, said: L("把早上那杯星巴克删了", "Delete this morning's Starbucks", lang), 14, 6)
        t1.say = KeeperSay(L("删掉了，早上那杯 \(money)；回执里能撤销。", "Deleted the \(money). Undo in History.", lang))
        deleteCard.state = .applied
        deleteCard.outcome = KeeperStubCopy.done(
            stamp: KeeperChatCopy.stampDeleted(lang), title: L("删了 \(merchant) \(money)", "Deleted \(merchant) \(money)", lang),
            sub: L("14:06 · 章收回 \(stamps) 个 · 电力退回 \(money)", "14:06 · \(stamps == 1 ? "1 stamp" : "\(stamps) stamps") back · power +\(money)", lang),
            recordID: record.id, link: .route(.history, channel: .keeper))
        t1.add(.confirm(deleteCard))

        let tesco = ReceiptRules.transaction(MockupFixture.IDs.todayTesco, context: context)
        let tescoTitle = L("删掉 \(tesco?.merchant ?? "Tesco") \(STMoney.exact(tesco?.amount ?? 0, MockupFixture.currency))",
                           "Delete \(tesco?.merchant ?? "Tesco") \(STMoney.exact(tesco?.amount ?? 0, MockupFixture.currency))", lang)
        let t2 = World.begin(router, said: L("Tesco 那张也删了", "Delete the Tesco one too", lang), 14, 7)
        t2.say = KeeperSay(KeeperChatCopy.declined(lang))
        let declined = World.plainCard("p_84", title: tescoTitle, tone: .destructive, lang: lang)
        declined.state = .declined
        declined.outcome = KeeperStubCopy.declined(title: tescoTitle, lang: lang)
        t2.add(.confirm(declined))

        let undoTitle = L("撤销 · 删了 \(merchant) \(money)", "Undo · deleted \(merchant) \(money)", lang)
        let t3 = World.begin(router, said: L("撤销", "Undo", lang), 14, 8)
        t3.say = KeeperSay(L("没撤成：那张小票刚才又被改过了。", "Couldn't undo: that receipt changed again.", lang))
        let failed = World.plainCard("p_85", title: undoTitle, tone: .normal, lang: lang)
        failed.state = .failed
        failed.outcome = KeeperStubCopy.failed(title: undoTitle, reason: nil, lang: lang)
        t3.add(.confirm(failed))

        let power = PowerEngine.status(context: context)
        let from = STMoney.whole(power?.amount ?? 0, MockupFixture.currency)
        let to = STMoney.whole(1500, MockupFixture.currency)
        let powerTitle = L("本月电力 \(from) → \(to)", "Monthly power \(from) → \(to)", lang)
        let t4 = World.begin(router, said: L("电力设成 1500", "Set power to 1500", lang), 14, 9)
        t4.say = KeeperSay(KeeperChatCopy.expired(lang))
        let expired = World.plainCard("p_86", title: powerTitle, tone: .normal, lang: lang)
        expired.state = .expired
        expired.outcome = KeeperStubCopy.expired(title: powerTitle, minutes: Int(AssistantLimits.previewExpiresAfterNudge / 60),
                                                 lang: lang)
        t4.add(.confirm(expired))
    }

    // MARK: - 77 批量

    @MainActor static func prepare77(_ router: AppRouter, _ context: ModelContext) {
        let lang = MockupFixture.defaultLang
        guard V7LaunchOptions.isMockupFixture, let grocery = World.shop("Grocery", context) else { return }
        World.refileTesco(context)
        let turn = World.begin(router, said: L("把这个月所有 Tesco 都改成日用", "Move all of this month's Tesco to Grocery", lang), 14, 10)
        turn.say = KeeperSay(KeeperChatCopy.nudge(lang))
        if let card = World.bulkCard(grocery, context, lang: lang) { turn.add(.confirm(card)) }
    }

    /// 79（A2 的屏）也调：稿图 79 和 77 是同一刻的库 —— 79 的三行（11.22 Tesco 买买 21.40 / 11.18 Tesco Express 吃饭 6.80 /
    /// 11.12 Tesco 买买 38.20）就是 77 那三行样例，79 的贴纸「都改成日用」点了就是 77。
    @MainActor static func refileTesco(_ context: ModelContext) { World.refileTesco(context) }

    // MARK: - 78 钱庄的草稿卡

    @MainActor static func prepare78(_ router: AppRouter, _ context: ModelContext) {
        let lang = MockupFixture.defaultLang
        guard let food = World.shop("Food", context) else { return }
        // AA 框「电力只扣这个」看电力开没开：照 74–76 先设上（同 02 屏）。
        if V7LaunchOptions.isMockupFixture, PowerEngine.status(context: context) == nil {
            try? MockupFixture.seedPowerPlan(context: context)
        }
        let zh = lang.hasPrefix("zh")
        // N5：稿图 78 改版（c50a46f3）—— 你说的那句多了「我付的」，借出那张前面掌柜那句「记成一张欠条…」去掉了。
        let t1 = World.begin(router, said: L("Nando’s 96 四个人 AA，我付的", "Nando's 96 split four ways, I paid", lang), 19, 40)
        let names = zh ? ["阿明", "小周", "Sam"] : ["Ming", "Zhou", "Sam"]
        let aa = ReceiptDraft(shopID: food.id, merchant: "Nando's", amount: 96, currencyCode: MockupFixture.currency,
                              date: MockupFixture.date(2026, 11, 22, 19, 40), stickers: [.aa],
                              aa: AASplitDraft.even(total: 96, people: 4, currency: MockupFixture.currency, names: names))
        t1.add(.draft(KeeperDraftCardModel(previewID: "p_87", draft: aa, utterance: t1.said)))

        let t2 = World.begin(router, said: L("借给小李 200", "Lent Li 200", lang), 19, 42)
        let lent = ReceiptDraft(merchant: zh ? "小李" : "Li", amount: 200, currencyCode: MockupFixture.currency,
                                date: MockupFixture.date(2026, 11, 24, 19, 42), entry: .lent)
        t2.add(.draft(KeeperDraftCardModel(previewID: "p_88", draft: lent, utterance: t2.said)))
    }

    // MARK: - 91 撤销 / 收摊

    @MainActor static func prepare91(_ router: AppRouter, _ context: ModelContext) {
        let lang = MockupFixture.defaultLang
        guard let story = World.story(context, lang: lang, upTo: .deleted), let edit = story.editRecord else { return }
        let t1 = World.begin(router, said: L("撤销", "Undo", lang), 14, 40)
        t1.add(.confirm(World.undoCard(edit, story, context, lang: lang)))
        let t2 = World.begin(router, said: L("帮我收摊", "Close up for me", lang), 22, 10)
        t2.add(.confirm(World.closeCard(context, lang: lang)))
    }

    // MARK: - 92 设置类

    @MainActor static func prepare92(_ router: AppRouter, _ context: ModelContext) {
        let lang = MockupFixture.defaultLang
        guard let story = World.story(context, lang: lang, upTo: .edited) else { return }
        let t1 = World.begin(router, said: L("咖啡额度改成 150", "Set coffee limit to 150", lang), 14, 42)
        if let card = World.limitCard(story, context, lang: lang) { t1.add(.confirm(card)) }
        let t2 = World.begin(router, said: L("关掉收摊提醒", "Turn off the closing reminder", lang), 14, 43)
        t2.add(.confirm(World.reminderCard(lang: lang)))
    }

    // MARK: - 自检：缺店的草稿卡（85 第三轮）

    @MainActor static func prepareNoShop(_ router: AppRouter, _ context: ModelContext) {
        let lang = MockupFixture.defaultLang
        let candidates = ["Shopping", "Grocery", "Other"].compactMap { World.shop($0, context)?.id }
        let turn = World.begin(router, said: L("给妈妈买花 18", "Flowers for Mum 18", lang), 14, 24)
        let draft = ReceiptDraft(merchant: L("花店", "Florist", lang), amount: 18, currencyCode: MockupFixture.currency,
                                 date: MockupFixture.date(2026, 11, 24, 14, 24))
        turn.add(.draft(KeeperDraftCardModel(previewID: "p_89", draft: draft, candidateShopIDs: candidates, utterance: turn.said)))
    }
}

// MARK: - 这几屏共用的库和卡

/// 稿图故事线（付 → 改 → 删）在夹具库里真写一遍，和卡上要用的几样东西。
@MainActor
private enum World {

    enum Step: Int { case paid, edited, deleted }

    struct Story {
        let coffee: TransactionCategory
        let receipt: Transaction
        let payRecordID: UUID?
        let editRecord: ChangeRecord?
    }

    static func shop(_ canonical: String, _ context: ModelContext) -> TransactionCategory? {
        ShopNaming.resolve(canonical, context: context)
    }

    /// 切到掌柜频道、清掉会话流（第一次调时），开一轮（时间钉到 11.24 的 h:m）。
    static func begin(_ router: AppRouter, said: String, _ h: Int, _ m: Int) -> KeeperChatTurn {
        if router.channel != .keeper {
            router.go(.keeper)
        }
        return KeeperChat.shared.begin(said: said, at: MockupFixture.date(2026, 11, 24, h, m), scrollsIntoView: false)
    }

    static func starbucksDraft(_ coffee: TransactionCategory, _ lang: String) -> ReceiptDraft {
        ReceiptDraft(shopID: coffee.id, merchant: L("星巴克", "Starbucks", lang), amount: 32, currencyCode: MockupFixture.currency,
                     date: MockupFixture.date(2026, 11, 24, 14, 3))
    }

    /// 把回执钉到稿图那一刻、记成掌柜做的（夹具库里才改）。
    static func stamp(_ record: ChangeRecord, _ h: Int, _ m: Int, _ context: ModelContext) {
        guard V7LaunchOptions.isMockupFixture else { return }
        record.at = MockupFixture.date(2026, 11, 24, h, m)
        record.actor = ChangeActor.keeper.rawValue
        try? context.save()
    }

    /// 付 14:03 的星巴克 32 → 14:05 改成 23 → 14:06 删早上那杯（到 `upTo` 为止）。电力先设上（同 02 屏）。
    static func story(_ context: ModelContext, lang: String, upTo step: Step) -> Story? {
        guard V7LaunchOptions.isMockupFixture, let coffee = shop("Coffee", context) else { return nil }
        if PowerEngine.status(context: context) == nil { try? MockupFixture.seedPowerPlan(context: context) }
        guard let payment = try? ReceiptWriter.pay(starbucksDraft(coffee, lang), shop: coffee, learn: true, context: context,
                                                   now: MockupFixture.date(2026, 11, 24, 14, 3)),
              let receipt = ReceiptRules.transaction(payment.receiptID, context: context) else { return nil }
        if let first = payment.recordIDs.first, let r = HistoryEngine.record(id: first, context: context) { stamp(r, 14, 3, context) }
        var edit: ChangeRecord?
        if step.rawValue >= Step.edited.rawValue, let r = try? ReceiptWriter.editAmount(receipt, to: 23, context: context) {
            stamp(r, 14, 5, context)
            edit = r
        }
        if step.rawValue >= Step.deleted.rawValue,
           let morning = ReceiptRules.transaction(MockupFixture.IDs.todayStarbucks, context: context),
           let r = try? ReceiptWriter.delete(morning, context: context) {
            stamp(r, 14, 6, context)
        }
        return Story(coffee: coffee, receipt: receipt, payRecordID: payment.recordIDs.first, editRecord: edit)
    }

    // MARK: 74 / 75 的第一轮

    /// 74 第一轮：草稿卡付过了，收成〔已记〕那一行。
    static func paidTurn(_ router: AppRouter, _ story: Story, _ context: ModelContext, lang: String) {
        let t = begin(router, said: L("星巴克 32", "Starbucks 32", lang), 14, 3)
        let r = story.receipt
        let label = shopLabel(story.coffee, lang)
        let money = STMoney.exact(r.amount, r.currencyCode)
        t.say = KeeperSay(L("记好了，\(r.merchant) \(money)，在\(label)。", "Logged: \(r.merchant) \(money), in \(label).", lang))
        let card = KeeperDraftCardModel(previewID: "p_81", draft: starbucksDraft(story.coffee, lang), learnRule: true, utterance: t.said)
        let month = KeeperFacts.shopMonth(shopName: story.coffee.name, currency: r.currencyCode, now: MockupFixture.now, context: context)
        card.state = .applied
        card.outcome = KeeperStubCopy.logged(
            merchant: r.merchant, amount: money, shopLabel: label,
            receiptNo: ReceiptRules.receiptNumber(of: r, context: context), at: r.date,
            monthTotal: STMoney.exact(month.total, r.currencyCode),
            stamps: StampEngine.activeAwardIDs(sourceID: r.id, context: context).count,
            recordID: story.payRecordID, link: .route(.receipt(r.id), channel: .keeper), lang: lang)
        t.add(.draft(card))
    }

    /// 75 第一轮：改金额的确认小票按了「好」，收成〔已改〕那一行。
    static func editedTurn(_ router: AppRouter, _ story: Story, _ context: ModelContext, lang: String) {
        let t = begin(router, said: L("刚才那笔改成 23", "Change the last one to 23", lang), 14, 5)
        let cur = story.receipt.currencyCode
        let old = STMoney.exact(32, cur), new = STMoney.exact(story.receipt.amount, cur)
        t.say = KeeperSay(L("改好了，\(old) → \(new)；回执里能撤销。", "Done: \(old) → \(new). Undo in History.", lang))
        let card = plainCard("p_82", title: L("改金额 · \(story.receipt.merchant)", "Edit amount · \(story.receipt.merchant)", lang),
                             tone: .normal, lang: lang)
        let month = KeeperFacts.shopMonth(shopName: story.coffee.name, currency: cur, now: MockupFixture.now, context: context)
        card.state = .applied
        card.outcome = KeeperStubCopy.done(
            stamp: KeeperChatCopy.stampEdited(lang),
            title: story.editRecord.map { L(zh: $0.titleZh, en: $0.titleEn, lang) } ?? card.title,
            sub: L("14:05 · 掌柜做的 · \(shopLabel(story.coffee, lang))本月 \(STMoney.exact(month.total, cur))",
                   "14:05 · by the Keeper · month \(STMoney.exact(month.total, cur))", lang),
            recordID: story.editRecord?.id, link: .route(.history, channel: .keeper))
        t.add(.confirm(card))
    }

    // MARK: 确认小票

    /// 只用来收成一行的卡（76 的三种结果）：卡面上的字用不到，只填标题。
    static func plainCard(_ id: String, title: String, tone: KeeperConfirmCardModel.Tone, lang: String) -> KeeperConfirmCardModel {
        KeeperConfirmCardModel(previewID: id, number: AssistantPreviewStore.number(id), title: title, tone: tone,
                               okTitle: KeeperChatCopy.ok(lang))
    }

    static func shopLabel(_ shop: TransactionCategory, _ lang: String) -> String {
        lang.hasPrefix("zh") ? ReceiptCopy.shopLabel(shop, lang: lang) : ReceiptCopy.shopName(shop, lang: lang)
    }

    static func said(_ zh: String, _ en: String, _ lang: String) -> String {
        L("你说：「\(zh)」", "You said: \"\(en)\"", lang)
    }

    /// 74：「刚才那笔改成 23」→ 改金额（金额、店本月、店额度、电力、章）。
    static func editCard(_ story: Story, _ context: ModelContext, lang: String) -> KeeperConfirmCardModel {
        let r = story.receipt, cur = r.currencyCode
        let delta = r.amount - 23
        let month = KeeperFacts.shopMonth(shopName: story.coffee.name, currency: cur, now: MockupFixture.now, context: context)
        let new = STMoney.exact(23, cur)
        var lines = [KeeperCardLine(L("金额", "Amount", lang), "\(STMoney.exact(r.amount, cur)) → \(new)", emphasis: new),
                     KeeperCardLine(L("\(shopLabel(story.coffee, lang))本月", "\(shopLabel(story.coffee, lang)) this month", lang),
                                    "\(STMoney.exact(month.total, cur)) → \(STMoney.exact(month.total - delta, cur))")]
        if let limit = PowerEngine.shopStatus(shopID: story.coffee.id, context: context) {
            lines.append(KeeperCardLine(L("这家店额度", "Shop limit", lang),
                                        L("剩 \(STMoney.exact(limit.left, cur)) → \(STMoney.exact(limit.left + delta, cur))",
                                          "left \(STMoney.exact(limit.left, cur)) → \(STMoney.exact(limit.left + delta, cur))", lang)))
        }
        if let power = PowerEngine.status(context: context) {
            lines.append(KeeperCardLine(L("电力", "Power", lang),
                                        L("剩 \(STMoney.whole(power.left, cur)) → \(STMoney.whole(power.left + delta, cur))",
                                          "left \(STMoney.whole(power.left, cur)) → \(STMoney.whole(power.left + delta, cur))", lang)))
        }
        lines.append(KeeperCardLine(L("章", "Stamps", lang), L("不动", "unchanged", lang)))
        return KeeperConfirmCardModel(previewID: "p_82", number: AssistantPreviewStore.number("p_82"),
                                      title: L("改金额 · \(r.merchant)", "Edit amount · \(r.merchant)", lang),
                                      said: said("刚才那笔改成 23", "change the last one to 23", lang),
                                      lines: lines, okTitle: KeeperChatCopy.ok(lang), okIcon: "check")
    }

    /// 75：删早上那杯（印出那一张、店本月、账本那格、章、电力）。删除类。
    static func deleteCard(_ context: ModelContext, lang: String) -> KeeperConfirmCardModel? {
        guard let t = ReceiptRules.transaction(MockupFixture.IDs.todayStarbucks, context: context),
              let shop = shop(t.category, context) else { return nil }
        let cur = t.currencyCode
        let month = KeeperFacts.shopMonth(shopName: shop.name, currency: cur, now: MockupFixture.now, context: context)
        let day = DayCloseEngine.daySummary(dayKey: StreetClock.dayKey(t.date), context: context)
        let dayTotal = day.totals.first { $0.currency == cur }?.total ?? 0
        let awards = StampEngine.awards(sourceID: t.id, context: context)
        let noted = awards.contains { $0.kind == AwardKind.noteStamp.rawValue }
        let row = STReceiptRowModel(id: t.id.uuidString, tm: STDates.hm(t.date), n: t.merchant,
                                    s: ReceiptCopy.rowSub(shopCanonical: t.category, note: t.note, lang: lang),
                                    amount: STMoney.bare(t.amount, cur))
        var lines = [
            KeeperCardLine(L("\(shopLabel(shop, lang))本月", "\(shopLabel(shop, lang)) this month", lang),
                           "\(STMoney.exact(month.total, cur)) → \(STMoney.exact(month.total - t.amount, cur)) · "
                               + ReceiptCopy.visits(max(0, month.visits - 1), lang: lang)),
            KeeperCardLine(L("账本", "Ledger", lang),
                           L("\(STDates.md(t.date)) 那格 \(STMoney.exact(dayTotal, cur)) → \(STMoney.exact(dayTotal - t.amount, cur))",
                             "the \(STDates.md(t.date)) cell \(STMoney.exact(dayTotal, cur)) → \(STMoney.exact(dayTotal - t.amount, cur))", lang)),
            KeeperCardLine(L("章", "Stamps", lang),
                           L(zh: "收回 \(awards.count) 个" + (noted ? "（这张写了一句）" : ""),
                             en: "\(awards.count) taken back" + (noted ? " (this one had a note)" : ""), lang)),
        ]
        if let power = PowerEngine.status(context: context) {
            let back = STMoney.exact(t.amount, cur), left = STMoney.exact(power.left + t.amount, cur)
            lines.append(KeeperCardLine(L("电力", "Power", lang), L("退回 \(back) · 剩 \(left)", "\(back) returned · \(left) left", lang)))
        }
        return KeeperConfirmCardModel(previewID: "p_83", number: AssistantPreviewStore.number("p_83"),
                                      title: L("删掉这张小票", "Delete this receipt", lang),
                                      said: said("把早上那杯星巴克删了", "delete this morning's Starbucks", lang),
                                      rows: [row], lines: lines, tone: .destructive,
                                      okTitle: KeeperChatCopy.okDelete(lang), okIcon: "x")
    }

    /// 91：撤销 14:05 那条改金额。
    static func undoCard(_ record: ChangeRecord, _ story: Story, _ context: ModelContext, lang: String) -> KeeperConfirmCardModel {
        let r = story.receipt, cur = r.currencyCode
        let back = STMoney.exact(32, cur)
        let delta = 32 - r.amount
        let month = KeeperFacts.shopMonth(shopName: story.coffee.name, currency: cur, now: MockupFixture.now, context: context)
        let who = record.actor == ChangeActor.keeper.rawValue ? L("掌柜做的", "by the Keeper", lang) : L("我做的", "by me", lang)
        let hm = STDates.hm(record.at)
        return KeeperConfirmCardModel(
            previewID: "p_93", number: AssistantPreviewStore.number("p_93"),
            title: L("撤销 · \(record.titleZh)", "Undo · \(record.titleEn)", lang),
            said: L("\(hm) 那条回执 · \(who)", "the \(hm) history item · \(who)", lang),
            lines: [KeeperCardLine(L("会回到", "Goes back to", lang), back, emphasis: back),
                    KeeperCardLine(L("\(shopLabel(story.coffee, lang))本月", "\(shopLabel(story.coffee, lang)) this month", lang),
                                   "\(STMoney.exact(month.total, cur)) → \(STMoney.exact(month.total + delta, cur))"),
                    KeeperCardLine(L("这次撤销", "This undo", lang), L("也记一条回执 · 它自己不能再撤", "logged too · can't be undone", lang))],
            okTitle: KeeperChatCopy.okUndo(lang), okIcon: "undo")
    }

    /// 91：收摊（今天几张、多少钱、去了哪几家）。
    static func closeCard(_ context: ModelContext, lang: String) -> KeeperConfirmCardModel {
        let today = MockupFixture.now
        let key = StreetClock.dayKey(today)
        let day = DayCloseEngine.daySummary(dayKey: key, context: context)
        let cur = MockupFixture.currency
        let total = day.totals.first { $0.currency == cur }?.total ?? 0
        let start = StreetClock.calendar.startOfDay(for: today)
        let rows = PeriodEngine.spendingReceipts(from: start, to: start.addingTimeInterval(86_400), context: context)
        let shops = (try? context.fetch(FetchDescriptor<TransactionCategory>())) ?? []
        let visited = shops.filter { s in rows.contains { $0.category == s.name } }
            .sorted { $0.sortOrder < $1.sortOrder }
            .map { ReceiptCopy.shopName($0, lang: lang) }
        let w = max(0, min(6, StreetClock.calendar.component(.weekday, from: today) - 1))
        let dayText = "\(STDates.md(today)) \(lang.hasPrefix("zh") ? ReceiptFormat.weekdaysZH[w] : ReceiptFormat.weekdaysENShort[w])"
        return KeeperConfirmCardModel(
            previewID: "p_92", number: AssistantPreviewStore.number("p_92"),
            title: L("收摊 · \(dayText)", "Close up · \(dayText)", lang),
            said: said("帮我收摊", "close up for me", lang),
            lines: [KeeperCardLine(L("小票", "Receipts", lang), L("\(day.count) 张 · \(STMoney.exact(total, cur))", "\(day.count) · \(STMoney.exact(total, cur))", lang)),
                    KeeperCardLine(L("去了", "Went to", lang), visited.joined(separator: " · ")),
                    KeeperCardLine(L("之后", "Then", lang), L("打日结单 · +1 封 · 整条街亮", "day close prints · +1 seal · street lights up", lang))],
            okTitle: KeeperChatCopy.okClose(lang), okIcon: "moon")
    }

    /// 92：咖啡额度改成 150。
    static func limitCard(_ story: Story, _ context: ModelContext, lang: String) -> KeeperConfirmCardModel? {
        guard let status = PowerEngine.shopStatus(shopID: story.coffee.id, context: context) else { return nil }
        let cur = status.currencyCode.isEmpty ? MockupFixture.currency : status.currencyCode
        let from = STMoney.whole(status.limit, cur), to = STMoney.whole(150, cur)
        let label = shopLabel(story.coffee, lang)
        return KeeperConfirmCardModel(
            previewID: "p_94", number: AssistantPreviewStore.number("p_94"),
            title: L("\(label)额度 · \(from) → \(to)", "\(label) limit · \(from) → \(to)", lang),
            said: said("咖啡额度改成 150", "set coffee limit to 150", lang),
            lines: [KeeperCardLine(L("每月额度", "Monthly limit", lang), "\(from) → \(to)", emphasis: to),
                    KeeperCardLine(L("本月还剩", "Left this month", lang),
                                   "\(STMoney.exact(status.left, cur)) → \(STMoney.exact(status.left + 150 - status.limit, cur))"),
                    KeeperCardLine(L("招牌", "Sign", lang), L("还是多一行「剩多少」", "still shows the \"left\" line", lang))],
            okTitle: KeeperChatCopy.ok(lang), okIcon: "check")
    }

    /// 92：关掉 22:00 收摊提醒（开关：撤销不了）。
    static func reminderCard(lang: String) -> KeeperConfirmCardModel {
        KeeperConfirmCardModel(
            previewID: "p_95", number: AssistantPreviewStore.number("p_95"),
            title: L("关掉 22:00 收摊提醒", "Turn off the 22:00 closing reminder", lang),
            said: said("关掉收摊提醒", "turn off the closing reminder", lang),
            lines: [KeeperCardLine(L("以后", "From now on", lang), L("晚上不再提醒", "no more evening reminder", lang)),
                    KeeperCardLine(L("收摊", "Close up", lang), L("照样能收 · 忘了第二天补也算", "you can still close · next-day closes count", lang))],
            warn: L("开关不进回执，撤销不了。想开回来，再说一句「打开收摊提醒」。",
                    "Switches don't go into History, so this can't be undone. To turn it back on, say \"turn on the closing reminder\".", lang),
            tone: .irreversible, okTitle: KeeperChatCopy.okTurnOff(lang), okIcon: "check")
    }

    // MARK: 77

    /// 夹具里的 Tesco 都在日用铺：把 11 月今天以前的挪到买买（Tesco Express 去吃饭），好让「都改成日用」有东西可搬。
    static func refileTesco(_ context: ModelContext) {
        guard V7LaunchOptions.isMockupFixture else { return }
        let rows = tescoThisMonth(context).filter { $0.date < StreetClock.calendar.startOfDay(for: MockupFixture.now) }
        for (i, t) in rows.enumerated() {
            t.category = i % 3 == 1 ? "Food" : "Shopping"
            if i % 3 == 1 { t.merchant = "Tesco Express" }
        }
        // 补的 9 张（日、时、分、店、便士）：前三张是稿图印的样例金额（屏上第三行样例会是夹具原有的 11.15 那张，比 11.12 新）。
        let extra: [(Int, Int, Int, String, Int)] = [
            (22, 11, 20, "Shopping", 2140), (18, 18, 5, "Food", 680), (12, 10, 40, "Shopping", 3820),
            (11, 17, 30, "Shopping", 450), (8, 12, 15, "Food", 620), (10, 12, 50, "Food", 580),
            (9, 16, 10, "Shopping", 520), (4, 13, 0, "Food", 700), (3, 18, 45, "Shopping", 710),
        ]
        for (d, h, m, shop, pence) in extra {
            let at = MockupFixture.date(2026, 11, d, h, m)
            context.insert(Transaction(amount: Double(pence) / 100, currencyCode: MockupFixture.currency,
                                       merchant: shop == "Food" ? "Tesco Express" : "Tesco", date: at, category: shop,
                                       createdAt: at, source: ReceiptSource.manual))
        }
        try? context.save()
    }

    static func tescoThisMonth(_ context: ModelContext) -> [Transaction] {
        let start = MockupFixture.date(2026, 11, 1, 0, 0)
        let end = StreetClock.calendar.date(byAdding: .day, value: 1, to: StreetClock.calendar.startOfDay(for: MockupFixture.now)) ?? MockupFixture.now
        let all = (try? context.fetch(FetchDescriptor<Transaction>(predicate: #Predicate { $0.date >= start && $0.date < end }))) ?? []
        return all.filter { $0.merchant.hasPrefix("Tesco") && $0.kind == nil && $0.amount > 0 }
            .sorted { $0.date > $1.date }
    }

    /// 77：本月的 Tesco 都搬到日用（张数、3 行样例、会变成什么、日用铺本月）。
    static func bulkCard(_ grocery: TransactionCategory, _ context: ModelContext, lang: String) -> KeeperConfirmCardModel? {
        let hits = tescoThisMonth(context).filter { $0.category != grocery.name }
        guard !hits.isEmpty else { return nil }
        let cur = MockupFixture.currency
        let total = hits.reduce(0) { $0 + $1.amount }
        let to = ReceiptCopy.shopName(grocery, lang: lang)
        let samples = hits.prefix(3).map { t in
            STReceiptRowModel(id: t.id.uuidString, tm: STDates.md(t.date), n: t.merchant,
                              s: "\(ReceiptCopy.shopName(canonical: t.category, lang: lang)) → \(to)", amount: STMoney.bare(t.amount, cur))
        }
        var counts: [(String, Int)] = []
        for t in hits {
            if let i = counts.firstIndex(where: { $0.0 == t.category }) { counts[i].1 += 1 } else { counts.append((t.category, 1)) }
        }
        let becomes = counts.map { name, n in
            L("\(ReceiptCopy.shopName(canonical: name, lang: lang)) \(n) 张", "\(ReceiptCopy.shopName(canonical: name, lang: lang)) ×\(n)", lang)
        }.joined(separator: L("、", ", ", lang))
        let month = KeeperFacts.shopMonth(shopName: grocery.name, currency: cur, now: MockupFixture.now, context: context)
        let n = hits.count
        let from = STDates.md(MockupFixture.date(2026, 11, 1)), till = STDates.md(MockupFixture.now)
        return KeeperConfirmCardModel(
            previewID: "p_90", number: AssistantPreviewStore.number("p_90"),
            title: L("批量换店 · \(n) 张 Tesco → \(to)", "Move \(n) Tesco receipts → \(to)", lang),
            said: said("把这个月所有 Tesco 都改成日用", "move all of this month's Tesco to Grocery", lang),
            rows: Array(samples),
            lines: [KeeperCardLine(L("命中", "Matches", lang),
                                   L("\(n) 张 · \(from) → \(till) · \(STMoney.exact(total, cur))", "\(n) receipts · \(from) → \(till) · \(STMoney.exact(total, cur))", lang)),
                    KeeperCardLine(L("会变成", "Becomes", lang), "\(becomes) → \(to)"),
                    KeeperCardLine(L("\(shopLabel(grocery, lang))本月", "\(shopLabel(grocery, lang)) this month", lang),
                                   "\(STMoney.compact(month.total, cur)) → \(STMoney.compact(month.total + total, cur))"),
                    KeeperCardLine(L("规则", "Rule", lang),
                                   L("不记，要记说「以后 Tesco 都记\(to)」", "none; say \"always file Tesco under \(to)\" to add one", lang))],
            warn: n > 3 ? L("只印 3 行样例，其余 \(n - 3) 张同样处理。一次撤销能全部搬回去。",
                            "Only 3 samples shown; the other \(n - 3) get the same. One undo moves them all back.", lang) : nil,
            okTitle: KeeperChatCopy.okMove(n, lang), okIcon: "check")
    }
}
