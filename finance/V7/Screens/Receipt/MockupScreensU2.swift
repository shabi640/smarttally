//
//  MockupScreensU2.swift
//  finance · v7 屏幕组 U2（进店与小票）—— `-v7Screen <id>` / `paylog://mock/<id>` 的 prepare
//
//  壳在 `-v7Screen` 时先装好引擎、再跑这里的 prepare（这时 router 在街区根页、库里是 `MockupFixture` 稿图数据）。
//  · 06 / 07 / 18 的稿图 TIME 印「今天 14:03」：FIXTURE §8-1（契约钉 09:41、稿里手填页写 14:03）⇒ prepare 把 `StreetClock` 拨到 14:03；
//  · 06 / 08 / 18 / 47 / 60 的稿图带着「本月电力」那一句 ⇒ prepare 种上电力（`MockupFixture.seedPowerPlan`）；
//  · 08 = 掌柜带路记了「星巴克 32」之后（`seedAfterKeeperEntry`）再打出那张；19 = 夹具 11.22 那顿 AA（`IDs.aaMine`）打出来；
//  · 39 / 40 / 47 / 58 / 60 / 64 = 先 push 14（昨天补记的 Nando's，`IDs.yesterdayNandos`），再开那张弹层。
//  ⚠️ 这一份由屏幕组提供、总控把 `MockupScreensU2.screens` 接进 `MockupScreenRegistry.all()`（见 U2-NOTES ③）。
//

import Foundation
import SwiftData

enum MockupScreensU2 {

    static let screens: [MockupScreen] = [
        MockupScreen(id: "06-shop-in") { router, context in
            try? MockupFixture.seedPowerPlan(context: context)
            pinAfternoon()
            router.push(.shopPay(shopID: shop("eat", context)?.id, draft: nil))
        },
        MockupScreen(id: "07-shop-ai") { router, context in
            pinAfternoon()
            let coffee = shop("coffee", context)
            let draft = ReceiptDraft(shopID: coffee?.id, merchant: zh ? "星巴克" : "Starbucks", amount: 32,
                                     currencyCode: MockupFixture.currency, date: StreetClock.now(),
                                     source: ReceiptSource.keeper, shopName: coffee?.name)
            router.push(.shopPay(shopID: coffee?.id, draft: draft))
        },
        MockupScreen(id: "08-receipt") { router, context in
            try? MockupFixture.seedPowerPlan(context: context)
            try? MockupFixture.seedAfterKeeperEntry(context: context)
            router.show(.printed(receiptID: MockupFixture.IDs.afterStarbucks))
        },
        MockupScreen(id: "18-aa") { router, context in
            try? MockupFixture.seedPowerPlan(context: context)
            pinAfternoon()
            let eat = shop("eat", context)
            let names = zh ? ["阿明", "小周", "Sam"] : ["Ming", "Zhou", "Sam"]
            let draft = ReceiptDraft(shopID: eat?.id, merchant: "Nando's", amount: 96, currencyCode: MockupFixture.currency,
                                     date: MockupFixture.date(2026, 11, 22, 19, 40),
                                     note: zh ? "和同事 · 阿明 小周 Sam" : "with colleagues · Ming Zhou Sam",
                                     stickers: [.aa], source: ReceiptSource.keeper,
                                     aa: AASplitDraft(total: 96, mine: 24, people: 4, names: names),
                                     shopName: eat?.name)
            router.push(.shopPay(shopID: eat?.id, draft: draft))
        },
        MockupScreen(id: "19-aa-receipt") { router, context in
            try? MockupFixture.seedPowerPlan(context: context)
            router.show(.printed(receiptID: MockupFixture.IDs.aaMine))
        },
        MockupScreen(id: "14-entry") { router, _ in
            router.push(.receipt(MockupFixture.IDs.yesterdayNandos))
        },
        MockupScreen(id: "39-note") { router, _ in
            router.push(.receipt(MockupFixture.IDs.yesterdayNandos))
            router.present(.note(receiptID: MockupFixture.IDs.yesterdayNandos))
        },
        MockupScreen(id: "40-time") { router, _ in
            router.push(.receipt(MockupFixture.IDs.yesterdayNandos))
            router.present(.time(receiptID: MockupFixture.IDs.yesterdayNandos))
        },
        MockupScreen(id: "47-del-entry") { router, context in
            try? MockupFixture.seedPowerPlan(context: context)
            router.push(.receipt(MockupFixture.IDs.yesterdayNandos))
            router.present(.deleteEntry(MockupFixture.IDs.yesterdayNandos))
        },
        MockupScreen(id: "58-pick-entry") { router, _ in
            router.push(.receipt(MockupFixture.IDs.yesterdayNandos))
            router.present(.pickEntryShop(receiptID: MockupFixture.IDs.yesterdayNandos))
        },
        MockupScreen(id: "60-amount") { router, context in
            try? MockupFixture.seedPowerPlan(context: context)
            router.push(.receipt(MockupFixture.IDs.yesterdayNandos))
            router.present(.amount(receiptID: MockupFixture.IDs.yesterdayNandos))
        },
        MockupScreen(id: "64-tags") { router, _ in
            router.push(.receipt(MockupFixture.IDs.yesterdayNandos))
            router.present(.tags(receiptID: MockupFixture.IDs.yesterdayNandos))
        },
    ]

    /// 种数据用的语言（`-v7Lang` 优先）：草稿里的商家名 / 备注跟夹具同一种写法。
    private static var zh: Bool { MockupFixture.defaultLang.hasPrefix("zh") }

    /// 默认店（按 systemKey）。
    @MainActor private static func shop(_ key: String, _ context: ModelContext) -> TransactionCategory? {
        ShopsEngine.allShops(context: context).first { $0.systemKey == key }
    }

    /// 稿里手填页的「今天 14:03」（FIXTURE §8-1）：只在没给 `-v7Now` 另钉时拨（给了就照给的）。
    @MainActor private static func pinAfternoon() {
        guard V7LaunchOptions.nowArgument == nil || V7LaunchOptions.pinnedNow == MockupFixture.now else { return }
        let afternoon = MockupFixture.date(2026, 11, 24, 14, 3)
        StreetClock.now = { afternoon }
    }
}
