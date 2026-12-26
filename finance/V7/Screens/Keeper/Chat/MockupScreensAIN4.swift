//
//  MockupScreensAIN4.swift
//  finance · v7 AI 接口批 · 第二轮 · 单元 N4 的稿图屏：98（撤销之后）
//
//  空壳由总控建（2026-11-11 晚），屏由单元 N4 填；聚合在 `MockupScreensAI.swift`。
//
//  98 的故事线接着 74–76 / 91（A1 那几屏）：14:03 付了「星巴克 32」→ 14:05 掌柜改成 23 → 14:06 掌柜删了早上那杯 →
//  14:12 你说「撤销」、过了确认小票（91 的「好 · 撤回去」）把改金额撤回去 → 14:13 你在「删了」那张回执卡上直接按「撤销」。
//  这里照着真的写一遍、真的撤一遍（`ReceiptWriter.pay / editAmount / delete` + `HistoryEngine.undo`，夹具库里才写），
//  原卡变灰纸是视图按库画的（`KeeperStubUndone.face`）；底下两条「已撤」用会话编排那两条路同一个拼法（`KeeperStubUndone.undidStub`），
//  章还回几个是撤之前 / 之后数出来的（⛔ 不写死）。
//  补的数据（写进 N4-NOTES ④）：回执的时间和「掌柜做的」照稿图钉（写入函数按夹具钟 09:41 记、记成「我做的」）：
//  改 14:05 / 删 14:06 记成掌柜做的；撤改金额 14:12（掌柜撤的，说「撤销」那条路）、撤删 14:13（你按的）。
//  ⛔ 掌柜那三句是这一屏的稿图原话照各路的拼法拼（改 / 删两句同 75 / 76 屏；「撤回去了，…」= `KeeperStubUndone.say`）。
//
//  第三轮 S5 加 136（新稿 383eaeea「撤销之后的另外几种」，总控 11-12 授权改这张表）：三轮都真的写一遍、真的撤一遍，卡上的字全走
//  `KeeperStubCopy` / `KeeperStubUndone` / 各写入函数自己的拼法（⛔ 不在这里写一套平行的字）：
//  ① 14:05 付「星巴克 32」（草稿卡收成〔已记〕）→ 14:12 说「撤销」（底下添「已撤」）；
//  ② 14:20 批量换店：本月的 Tesco 搬进日用铺（联网那条路的 `AssistantBulkEditPlan`，回执标题照它的拼法）→ 14:26 说「撤销」；
//     夹具里本月的 Tesco 本来都在日用铺，所以先逐张挪去吃饭铺（`ReceiptWriter.editShop`，记成我做的，这一屏看不到、52 上看得到），批量才有得搬；
//  ③ 14:42 「咖啡额度改成 150」（规则那条路的写入 `ShopsEngine.setLimit`、掌柜做的）→ 14:50 在回执页（52）上撤（`HistoryModel.undoFromHistory`，
//     灰卡小字「14:50 在回执页撤了」），底下不添「已撤」。稿图末尾那行说明小字不做（RULINGS F10-72：用户选「不印」，真聊天和这一屏都不印）。
//

import Foundation
import SwiftData

enum MockupScreensAIN4 {
    static var screens: [MockupScreen] {
        [MockupScreen(id: "98-chat-undone") { router, context in prepare98(router, context) },
         MockupScreen(id: "136-chat-undone-more") { router, context in prepare136(router, context) }]
    }

    @MainActor static func prepare136(_ router: AppRouter, _ context: ModelContext) {
        KeeperHomeChrome.hidesSubtitle = true          // 稿图 136 是 `chat(…, { sub: '' })`（同 98）
        guard V7LaunchOptions.isMockupFixture else { return }
        if router.channel != .keeper { router.go(.keeper) }
        build136(chat: KeeperChat.shared, context: context, lang: MockupFixture.defaultLang)
    }

    /// 136 的三轮，摆进 `chat`（稿图屏用 `KeeperChat.shared`；单测给一个新的会话流、看摆出来的卡）。
    /// 回执的时间钉到稿图那一刻（写入函数按当时的钟记）：只在夹具库 / 单测的内存库里调，⛔ 别的地方别调。
    @MainActor static func build136(chat: KeeperChat, context: ModelContext, lang: String) {
        guard let coffee = ShopNaming.resolve("Coffee", context: context),
              let grocery = ShopNaming.resolve("Grocery", context: context),
              let food = ShopNaming.resolve("Food", context: context) else { return }
        let code = MockupFixture.currency
        func at(_ h: Int, _ m: Int) -> Date { MockupFixture.date(2026, 11, 24, h, m) }
        func turn(_ said: String, _ h: Int, _ m: Int) -> KeeperChatTurn { chat.begin(said: said, at: at(h, m), scrollsIntoView: false) }
        func done(_ record: ChangeRecord, _ h: Int, _ m: Int) {
            record.at = at(h, m)
            record.actor = ChangeActor.keeper.rawValue
            try? context.save()
        }
        func undone(_ record: ChangeRecord, _ undo: ChangeRecord, _ h: Int, _ m: Int) {
            record.undoneAt = at(h, m)
            undo.at = at(h, m)
            try? context.save()
        }

        // ① 记一张，再说「撤销」：灰卡「14:05 记的 · 14:12 撤了」，底下「已撤」（认不出回到了什么 ⇒ 标题接上面那张卡的标题，
        //    「撤回去了 · 星巴克 £32.00 → 咖啡铺」；第三轮 S5 收尾，`KeeperStubUndone.cardTitle`）。
        let said1 = L("星巴克 32", "Starbucks 32", lang)
        let draft = ReceiptDraft(shopID: coffee.id, merchant: L("星巴克", "Starbucks", lang), amount: 32, currencyCode: code, date: at(14, 5))
        guard let payment = try? ReceiptWriter.pay(draft, shop: coffee, learn: false, context: context, now: at(14, 5)),
              let receipt = ReceiptRules.transaction(payment.receiptID, context: context),
              let payID = payment.recordIDs.first, let pay = HistoryEngine.record(id: payID, context: context) else { return }
        done(pay, 14, 5)
        let month = KeeperFacts.shopMonth(shopName: coffee.name, currency: receipt.currencyCode, now: at(14, 5), context: context)
        let card = KeeperDraftCardModel(previewID: "p_136a", draft: draft, learnRule: false, utterance: said1)
        card.state = .applied
        card.outcome = KeeperStubCopy.logged(
            merchant: receipt.merchant, amount: STMoney.exact(receipt.amount, receipt.currencyCode),
            // 店名的写法同 74（A1 的 `paidTurn`）：中文「咖啡铺」、英文「Coffee」。
            shopLabel: lang.hasPrefix("zh") ? ReceiptCopy.shopLabel(coffee, lang: lang) : ReceiptCopy.shopName(coffee, lang: lang),
            receiptNo: ReceiptRules.receiptNumber(of: receipt, context: context),
            at: receipt.date, monthTotal: STMoney.exact(month.total, receipt.currencyCode),
            stamps: StampEngine.activeAwardIDs(sourceID: receipt.id, context: context).count,
            recordID: payID, link: .route(.receipt(receipt.id), channel: .keeper), lang: lang)
        guard let undoPay = try? HistoryEngine.undo(pay, actor: .keeper, context: context) else { return }
        undone(pay, undoPay, 14, 12)
        let t1 = turn(said1, 14, 5)
        t1.add(.draft(card))
        t1.add(.confirm(applied("p_136b", title: L("撤销 · \(pay.titleZh)", "Undo · \(pay.titleEn)", lang), lang: lang,
                                outcome: KeeperStubUndone.undidStub(pay, via: .said, chat: chat, lang: lang))))

        // ② 批量换店，再说「撤销」：灰卡「14:20 改的 · 14:26 撤了」，底下「已撤」（几张一起搬的认不出回到了什么，同上）。
        let said2 = L("这个月 Tesco 都改成日用", "Move this month's Tesco to Grocery", lang)
        let period = KeeperFacts.period(containing: at(14, 20))
        let tescos = ((try? context.fetch(FetchDescriptor<Transaction>())) ?? []).filter {
            $0.merchant == "Tesco" && $0.date >= period.start && $0.date < period.end && ReceiptRules.sameShop($0.category, grocery.name)
        }
        for tx in tescos { _ = try? ReceiptWriter.editShop(tx, to: food, remember: false, context: context) }
        let ctx = AssistantToolContext(modelContext: context, now: at(14, 20), lang: lang, utterance: said2, services: AssistantServices())
        let input: AssistantJSON = ["action": "move_shop", "merchant": "Tesco", "period": "this_month", "to_shop": .string(grocery.name)]
        guard let plan = try? AssistantBulkEditPlan.make(input, ctx: ctx),
              let moved = try? plan.apply(ctx: ctx, context: context, now: at(14, 20), lang: lang, utterance: said2),
              let moveID = moved.recordID, let move = HistoryEngine.record(id: moveID, context: context),
              let movedStub = moved.stub else { return }
        done(move, 14, 20)
        // 办成的那一行照预览存储收成回执卡的写法（`AssistantPreviewStore.stubModel`：字是 `apply` 给的，点它去回执页）。
        let movedRow = KeeperStubModel(stamp: movedStub.stamp, title: movedStub.title, sub: movedStub.sub, gain: movedStub.gain,
                                       recordID: moveID, style: .done, link: .route(.history, channel: nil))
        guard let undoMove = try? HistoryEngine.undo(move, actor: .keeper, context: context) else { return }
        undone(move, undoMove, 14, 26)
        let t2 = turn(said2, 14, 20)
        t2.add(.confirm(applied("p_136c", title: movedStub.title, lang: lang, outcome: movedRow)))
        t2.add(.confirm(applied("p_136d", title: L("撤销 · \(move.titleZh)", "Undo · \(move.titleEn)", lang), lang: lang,
                                outcome: KeeperStubUndone.undidStub(move, via: .said, chat: chat, lang: lang))))

        // ③ 改额度，在回执页（52）上撤：灰卡「14:42 改的 · 14:50 在回执页撤了」，底下不添「已撤」。
        let said3 = L("咖啡额度改成 150", "Set coffee limit to 150", lang)
        guard let limit = try? ShopsEngine.setLimit(coffee, amount: MockupLongSum.ls(150), actor: .keeper, context: context) else { return }
        done(limit, 14, 42)
        // 规则那条路收成的回执卡：章「已改」、标题 = 那条回执的标题（`KeeperChatMapper.proposal`）；小字撤了之后换成灰卡那两段，这里不另给。
        let limitRow = KeeperStubCopy.done(stamp: KeeperChatCopy.stampEdited(lang), title: L(zh: limit.titleZh, en: limit.titleEn, lang),
                                           sub: nil, recordID: limit.id, link: .route(.history, channel: nil))
        guard let undoLimit = try? HistoryModel.undoFromHistory(limit, context: context) else { return }
        undone(limit, undoLimit, 14, 50)
        let t3 = turn(said3, 14, 42)
        t3.add(.confirm(applied("p_136e", title: limitRow.title, lang: lang, outcome: limitRow)))
    }

    @MainActor static func prepare98(_ router: AppRouter, _ context: ModelContext) {
        KeeperHomeChrome.hidesSubtitle = true          // 稿图 98 是 `chat(…, { sub: '' })`（同 76 / 91）
        let lang = MockupFixture.defaultLang
        guard V7LaunchOptions.isMockupFixture, let coffee = ShopNaming.resolve("Coffee", context: context) else { return }

        // 付 14:03 → 改 14:05 → 删 14:06（同 A1 的故事线）。
        let draft = ReceiptDraft(shopID: coffee.id, merchant: L("星巴克", "Starbucks", lang), amount: 32,
                                 currencyCode: MockupFixture.currency, date: MockupFixture.date(2026, 11, 24, 14, 3))
        guard let payment = try? ReceiptWriter.pay(draft, shop: coffee, learn: true, context: context,
                                                   now: MockupFixture.date(2026, 11, 24, 14, 3)),
              let receipt = ReceiptRules.transaction(payment.receiptID, context: context) else { return }
        if let first = payment.recordIDs.first, let r = HistoryEngine.record(id: first, context: context) { pin(r, 14, 3, context) }
        let cur = receipt.currencyCode
        let old = STMoney.exact(receipt.amount, cur)
        guard let edit = try? ReceiptWriter.editAmount(receipt, to: 23, context: context) else { return }
        pin(edit, 14, 5, context)
        let new = STMoney.exact(receipt.amount, cur)
        guard let morning = ReceiptRules.transaction(MockupFixture.IDs.todayStarbucks, context: context) else { return }
        let money = STMoney.exact(morning.amount, morning.currencyCode)
        let merchant = morning.merchant
        guard let delete = try? ReceiptWriter.delete(morning, context: context) else { return }
        pin(delete, 14, 6, context)

        // 14:12 说「撤销」：掌柜撤改金额；14:13 在回执卡上按「撤销」：你撤删小票（数一下章还回几个）。
        guard let undoEdit = try? HistoryEngine.undo(edit, actor: .keeper, context: context) else { return }
        pinUndo(edit, undoEdit, 14, 12, context)
        let revoked = KeeperStubUndone.revokedStamps(context: context)
        guard let undoDelete = try? HistoryEngine.undo(delete, actor: .me, context: context) else { return }
        let back = KeeperStubUndone.stampsBack(since: revoked, context: context)
        pinUndo(delete, undoDelete, 14, 13, context)

        let t1 = begin(router, said: L("刚才那笔改成 23", "Change the last one to 23", lang), 14, 5)
        t1.say = KeeperSay(L("改好了，\(old) → \(new)；回执里能撤销。", "Done: \(old) → \(new). Undo in History.", lang))
        t1.add(.confirm(applied("p_82", title: L("改金额 · \(receipt.merchant)", "Edit amount · \(receipt.merchant)", lang), lang: lang,
                                outcome: KeeperStubCopy.done(stamp: KeeperChatCopy.stampEdited(lang),
                                                             title: L(zh: edit.titleZh, en: edit.titleEn, lang),
                                                             sub: nil, recordID: edit.id, link: .route(.history, channel: nil)))))

        let t2 = begin(router, said: L("把早上那杯星巴克删了", "Delete this morning's Starbucks", lang), 14, 6)
        t2.say = KeeperSay(L("删掉了，早上那杯 \(money)；回执里能撤销。", "Deleted the \(money). Undo in History.", lang))
        t2.add(.confirm(applied("p_83", title: L("删掉这张小票", "Delete this receipt", lang), lang: lang,
                                outcome: KeeperStubCopy.done(stamp: KeeperChatCopy.stampDeleted(lang),
                                                             title: L("删了 \(merchant) \(money)", "Deleted \(merchant) \(money)", lang),
                                                             sub: nil, recordID: delete.id, link: .route(.history, channel: nil)))))

        let t3 = begin(router, said: L("撤销", "Undo", lang), 14, 12)
        t3.say = KeeperSay(KeeperStubUndone.say(edit, lang: lang))
        t3.add(.confirm(applied("p_93", title: L("撤销 · \(edit.titleZh)", "Undo · \(edit.titleEn)", lang), lang: lang,
                                outcome: KeeperStubUndone.undidStub(edit, via: .said, lang: lang))))

        let t4 = begin(router, said: "", 14, 13)
        t4.add(.stub(KeeperStubUndone.undidStub(delete, via: .tapped(at: MockupFixture.date(2026, 11, 24, 14, 13), stampsBack: back),
                                                lang: lang)))
    }

    /// 切到掌柜频道，开一轮（时间钉到 11.24 的 h:m）。
    @MainActor private static func begin(_ router: AppRouter, said: String, _ h: Int, _ m: Int) -> KeeperChatTurn {
        if router.channel != .keeper { router.go(.keeper) }
        return KeeperChat.shared.begin(said: said, at: MockupFixture.date(2026, 11, 24, h, m), scrollsIntoView: false)
    }

    /// 按了「好」、收成一行的确认小票（卡面上的字用不到，只填标题）。
    @MainActor private static func applied(_ id: String, title: String, lang: String, outcome: KeeperStubModel) -> KeeperConfirmCardModel {
        let card = KeeperConfirmCardModel(previewID: id, number: AssistantPreviewStore.number(id), title: title, okTitle: KeeperChatCopy.ok(lang))
        card.state = .applied
        card.outcome = outcome
        return card
    }

    /// 回执钉到稿图那一刻、记成掌柜做的（夹具库里才改）。
    @MainActor private static func pin(_ record: ChangeRecord, _ h: Int, _ m: Int, _ context: ModelContext) {
        guard V7LaunchOptions.isMockupFixture else { return }
        record.at = MockupFixture.date(2026, 11, 24, h, m)
        record.actor = ChangeActor.keeper.rawValue
        try? context.save()
    }

    /// 撤销钉到稿图那一刻：原回执的 `undoneAt` 与「撤销了 …」那条的 `at`。
    @MainActor private static func pinUndo(_ record: ChangeRecord, _ undo: ChangeRecord, _ h: Int, _ m: Int, _ context: ModelContext) {
        guard V7LaunchOptions.isMockupFixture else { return }
        let at = MockupFixture.date(2026, 11, 24, h, m)
        record.undoneAt = at
        undo.at = at
        try? context.save()
    }
}
