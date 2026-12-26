//
//  MockupScreensAIS3.swift
//  finance · v7 第三轮的稿图屏：113–121（别人付的那一面补齐，UI-SPEC §3.20）
//
//  空壳由总控建（2026-11-12），屏由单元 S3 填；聚合在 `Screens/Keeper/Chat/MockupScreensAI.swift`。
//  · 113：进店页上按了「记上」打出来的那张两段的小票。照着真的写一遍（夹具库里）：`ReceiptWriter.pay` 记下 Nando's £96 · 4 人 · 小李付的
//    （11.22 19:40，备注「和同事」），再 `router.show(.printed)`。街上通电照 19（`seedPowerPlan`，小票上「电力扣这个」）。
//  · 114：只说了我的那份的草稿卡（`propose_receipt` 收到 `{amount: 24, aa: {paid_by: 小李, amount_is: mine}}` 的那张，走真的 `AssistantReceiptAA.make`）。
//    掌柜那一句是稿图原话那种模型的答句。卡下那两颗贴纸没做（见 S3-NOTES「要问用户的事」）。
//  · 115：114 的「改一下」带进来的进店页（金额 24、SHOP 空着、TIME / PAID 掌柜填的、MINE、空着的 AA）。
//  · 116 / 117 / 118：115 + 一进来就开那一层（`ShopPayModel.pendingMockupSheet`）：116 选中小王；117 填着一共 96 · 4 人；118 一共 100 · 4 人（对不上）。
//  · 119：113 那张的小票页；120 / 121：119 + 一进来就开那一层（`OwedReceiptSheet.pending`）：120 选中小王；121 人数点成了 3。
//  114–118 的稿图 TIME 印「今天 20:10」⇒ 钟拨到 20:10（同 U2 的 `pinAfternoon`：只在没另钉 `-v7Now` 时拨）。
//  · 第三轮 S5 加 126–128、138–143（新稿 383eaeea）：126 / 127 = 115 + 一共多少那一层切到「我的那份自己填」（一共 100 · 我的 24 / 一共 20 · 我的 24、
//    键盘在「一共」）；128 = 119 + 怎么分的、我的那份自己填 30；138 / 139 = 119 那一笔欠条再还上 £10 / 还清；140 = 138 + 怎么分的、我的那份自己填 8
//    （比已还的小）；141 = 138 + 谁付的（换不了人）；142 / 143 = 97 那一页 + 一进来就开谁付的（选中小王）/ 一共多少、几个人（人数点成 3）。
//

import Foundation
import SwiftData

enum MockupScreensAIS3 {
    static var screens: [MockupScreen] {
        [
            MockupScreen(id: "113-aa-other-receipt") { router, context in
                seedPower(context)
                if let id = payOther(context) { router.show(.printed(receiptID: id)) }
            },
            MockupScreen(id: "114-chat-owe-share") { router, context in prepare114(router, context) },
            MockupScreen(id: "115-aa-share-only") { router, context in openShareOnly(router, context) },
            MockupScreen(id: "116-who-paid") { router, context in
                ShopPayModel.pendingMockupSheet = .init(sheet: .whoPaid, preselect: WhoPaidSheetModel.personID(wang))
                openShareOnly(router, context)
            },
            MockupScreen(id: "117-aa-split") { router, context in
                ShopPayModel.pendingMockupSheet = .init(sheet: .split, total: MockupLongSum.ls(96), people: 4)
                openShareOnly(router, context)
            },
            MockupScreen(id: "118-aa-split-diff") { router, context in
                ShopPayModel.pendingMockupSheet = .init(sheet: .split, total: MockupLongSum.ls(100), people: 4)
                openShareOnly(router, context)
            },
            MockupScreen(id: "119-entry-aa-other") { router, context in
                seedPower(context)
                if let id = payOther(context) { router.push(.receipt(id)) }
            },
            MockupScreen(id: "120-entry-who-paid") { router, context in
                seedPower(context)
                guard let id = payOther(context) else { return }
                OwedReceiptSheet.pending = .whoPaid(preselect: WhoPaidSheetModel.personID(wang))
                router.push(.receipt(id))
            },
            MockupScreen(id: "121-entry-aa-split") { router, context in
                seedPower(context)
                guard let id = payOther(context) else { return }
                OwedReceiptSheet.pending = .splitPreset(people: 3)
                router.push(.receipt(id))
            },
            // —— 第三轮 S5：新稿 126–128「我的那份自己填」两个数框（UI-SPEC §3.20）——
            MockupScreen(id: "126-aa-split-self") { router, context in
                ShopPayModel.pendingMockupSheet = .init(sheet: .split, total: MockupLongSum.ls(100), people: 4, mine: MockupLongSum.ls(24))
                openShareOnly(router, context)
            },
            MockupScreen(id: "127-aa-split-self-bad") { router, context in
                ShopPayModel.pendingMockupSheet = .init(sheet: .split, total: MockupLongSum.ls(20), people: 4, mine: MockupLongSum.ls(24), focusTotal: true)
                openShareOnly(router, context)
            },
            MockupScreen(id: "128-entry-aa-split-self") { router, context in
                seedPower(context)
                guard let id = payOther(context) else { return }
                OwedReceiptSheet.pending = .splitCustom(people: 4, mine: 30)
                router.push(.receipt(id))
            },
            // —— 第三轮 S5：新稿 138–143（设计分支 383eaeea，UI-SPEC §3.20「欠条还过钱之后」与 97 上的两层）——
            MockupScreen(id: "138-entry-aa-part") { router, context in
                seedPower(context)
                if let id = payOther(context, repaid: 10) { router.push(.receipt(id)) }
            },
            MockupScreen(id: "139-entry-aa-paid") { router, context in
                seedPower(context)
                if let id = payOther(context, repaid: 24) { router.push(.receipt(id)) }
            },
            // 140：「我的那份自己填」两个数框里填了 £8（比已还的 £10 小）。
            MockupScreen(id: "140-entry-split-blocked") { router, context in
                seedPower(context)
                guard let id = payOther(context, repaid: 10) else { return }
                OwedReceiptSheet.pending = .splitCustom(people: 4, mine: 8)
                router.push(.receipt(id))
            },
            MockupScreen(id: "141-entry-who-blocked") { router, context in
                seedPower(context)
                guard let id = payOther(context, repaid: 10) else { return }
                OwedReceiptSheet.pending = .whoPaid(preselect: nil)
                router.push(.receipt(id))
            },
            MockupScreen(id: "142-aa-other-who") { router, context in
                ShopPayModel.pendingMockupSheet = .init(sheet: .whoPaid, preselect: WhoPaidSheetModel.personID(wang))
                open97(router, context)
            },
            MockupScreen(id: "143-aa-other-split") { router, context in
                ShopPayModel.pendingMockupSheet = .init(sheet: .split, people: 3)
                open97(router, context)
            },
        ]
    }

    /// 97 那一页（N3 的 `97-aa-other` 同一份草稿：Nando's 一共 £96 · 4 人 · 小李付的，11.22 19:40）。
    @MainActor private static func open97(_ router: AppRouter, _ context: ModelContext) {
        let eat = shop("eat", context)
        let draft = ReceiptDraft(shopID: eat?.id, merchant: "Nando's", amount: 96, currencyCode: MockupFixture.currency,
                                 date: MockupFixture.date(2026, 11, 22, 19, 40), stickers: [.aa], source: ReceiptSource.keeper,
                                 aa: AASplitDraft.even(total: 96, people: 4, currency: MockupFixture.currency, payer: li),
                                 shopName: eat?.name)
        router.push(.shopPay(shopID: eat?.id, draft: draft))
    }

    private static var lang: String { MockupFixture.defaultLang }
    private static var zh: Bool { lang.hasPrefix("zh") }
    private static var li: String { zh ? "小李" : "Li" }
    private static var wang: String { zh ? "小王" : "Wang" }

    @MainActor private static func shop(_ key: String, _ context: ModelContext) -> TransactionCategory? {
        ShopsEngine.allShops(context: context).first { $0.systemKey == key }
    }

    @MainActor private static func seedPower(_ context: ModelContext) {
        if V7LaunchOptions.isMockupFixture, PowerEngine.status(context: context) == nil {
            try? MockupFixture.seedPowerPlan(context: context)
        }
    }

    /// 稿图 114–118 的「今天 20:10」：只在没给 `-v7Now` 另钉时拨（给了就照给的）。
    @MainActor private static func pinEvening() -> Date {
        let evening = MockupFixture.date(2026, 11, 24, 20, 10)
        if V7LaunchOptions.nowArgument == nil || V7LaunchOptions.pinnedNow == MockupFixture.now {
            StreetClock.now = { evening }
        }
        return evening
    }

    /// 113 / 119–121 的那一笔：Nando's 一共 £96 · 4 人 · 小李付的，我的那份 £24（11.22 19:40，「和同事」）。
    /// 夹具库里真记一次（记账时刻也钉在 11.22 19:40：不是补记），回那张我的那份的 id；不在夹具模式不写。
    /// `repaid` > 0（新稿 138–141）：欠条再还上这么多（11.23 20:00 在欠条弹层上按的「还了」，`IOUEngine.settle`；还到 £24 = 还清）。
    @MainActor private static func payOther(_ context: ModelContext, repaid: Double = 0) -> UUID? {
        guard V7LaunchOptions.isMockupFixture, let eat = shop("eat", context) else { return nil }
        let when = MockupFixture.date(2026, 11, 22, 19, 40)
        let draft = ReceiptDraft(shopID: eat.id, merchant: "Nando's", amount: 96, currencyCode: MockupFixture.currency,
                                 date: when, note: zh ? "和同事" : "with colleagues", stickers: [.aa],
                                 source: ReceiptSource.manual,
                                 aa: AASplitDraft.even(total: 96, people: 4, currency: MockupFixture.currency, payer: li),
                                 shopName: eat.name)
        guard let id = (try? ReceiptWriter.pay(draft, shop: eat, learn: false, context: context, now: when))?.receiptID else { return nil }
        if repaid > 0, let share = IOUEngine.owedShare(of: id, context: context) {
            _ = try? IOUEngine.settle(share.debt.id, amount: repaid, context: context, now: MockupFixture.date(2026, 11, 23, 20, 0))
        }
        return id
    }

    /// 只说了我的那份的草稿（114 的卡 / 115 的页）：`propose_receipt` 收到 `{amount: 24, aa: {paid_by: 小李, amount_is: mine}}`。
    @MainActor private static func shareOnlyDraft(_ context: ModelContext, at when: Date) -> ReceiptDraft? {
        guard let eat = shop("eat", context),
              let plan = try? AssistantReceiptAA.make(["paid_by": .string(li), "amount_is": "mine"], amount: MockupLongSum.ls(24),
                                                      currency: MockupFixture.currency, lang: lang) else { return nil }
        return ReceiptDraft(shopID: eat.id, amount: plan.amount, currencyCode: MockupFixture.currency, date: when,
                            stickers: [.aa], source: ReceiptSource.keeper, aa: plan.aa, shopName: eat.name)
    }

    @MainActor private static func openShareOnly(_ router: AppRouter, _ context: ModelContext) {
        seedPower(context)
        let when = pinEvening()
        guard let draft = shareOnlyDraft(context, at: when) else { return }
        router.push(.shopPay(shopID: draft.shopID, draft: draft))
    }

    @MainActor private static func prepare114(_ router: AppRouter, _ context: ModelContext) {
        seedPower(context)
        let when = pinEvening()
        KeeperHomeChrome.hidesSubtitle = true
        router.go(.keeper)
        KeeperChat.shared.reset()
        let turn = KeeperChat.shared.begin(said: L("晚饭小李付的，我欠他 24", "Dinner, Li paid, I owe him 24", lang), at: when,
                                           scrollsIntoView: false)
        turn.say = KeeperSay(L("记你的那份。一共多少、几个人没说，不写也行。",
                               "Logging your share. No total or head count given; that's fine.", lang))
        if let draft = shareOnlyDraft(context, at: when) {
            turn.add(.draft(KeeperDraftCardModel(previewID: "p_114", draft: draft, utterance: turn.said)))
        }
    }
}
