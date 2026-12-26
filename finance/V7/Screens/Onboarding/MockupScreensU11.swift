//
//  MockupScreensU11.swift
//  finance · v7 屏幕组 U11（新手引导）—— `-v7Screen <id>` / `paylog://mock/<id>` 的 prepare
//  （总控把 `MockupScreensU11.screens` 拼进 `MockupScreenRegistry.all()`，见 U11-NOTES ③）
//
//  壳跑 prepare 时：引擎已装好、router 在街区根页、库里是稿图数据（`-v7Fixture mockup`，11.24 09:41）。
//  四步都 `router.startOnboarding(at:)` 进那一步（`-v7Screen` 时壳不进引导，RootComposition.initialOnboarding）。
//  稿图 54 / 55 / 56 画的是**第一天**（54「SINCE 11.01 · 第 1 天」、八家虚线店；55 日结单「11.01 SUN · No.D-0001」）：
//  ⛔ 只在夹具模式下改库 / 拨钟（同 U1：一条 `paylog://mock/54-ob-say` 不能抹掉真用户的库）——
//    54：U1 的第一天（清空 + 九家默认店 + SINCE 11.01 + 钟拨到 11.01 09:41）；
//    55 / 56：再记一张咖啡铺的星巴克 £4.60（走 U2 的 `ReceiptWriter.pay`，章由 StampEngine 发 —— 稿 55「£4.60 · 1 张小票 · 1 个章 · 咖啡铺亮了」；
//    也就是简报说的「夹具里今天第一张小票」：夹具 11.24 第一张正是 08:12 星巴克 £4.60）。
//  54 再把例句打进掌柜条、开气泡覆盖层（`OnboardingFlow` 出现时也会做，这里先做好免得实拍等它）。
//

import Foundation
import SwiftData

enum MockupScreensU11 {

    static let screens: [MockupScreen] = [
        // 53 开街：页面本身不读库（币种默认 = 主币种，夹具是 GBP）。
        // 第三轮 S2a：稿图 53 底下那一行价钱只给没订阅的人看 ⇒ 订阅换到「没订过」（夹具默认是「订阅中」）。
        MockupScreen(id: "53-ob-start") { router, _ in
            MockupScreensSUBA.show(.never)
            firstTime()
            router.startOnboarding(at: .start)
        },
        // 54 记第一笔：第一天的街 + 掌柜条里打着「星巴克 4.6」+ 两个气泡。
        MockupScreen(id: "54-ob-say") { router, context in
            if fixtureMode { MockupScreensU1.firstDay(context) }
            firstTime()
            router.startOnboarding(at: .say)
            router.keeperText = OnboardingCopy.sayExample()
            router.show(.coach(.say))
        },
        // 55 收摊：第一天 + 刚记的那张星巴克 £4.60。
        MockupScreen(id: "55-ob-close") { router, context in
            if fixtureMode { firstReceipt(context) }
            firstTime()
            router.startOnboarding(at: .close)
        },
        // 56 要不要通电：同 55 的数据，没设电力（「先看看」选中、预览是示例）。
        // 第三轮 S2a：稿图 56 的钮是「下一步 · 掌柜联网」（没订阅的人；订着的人还是「开始记 · 进街区」）⇒ 同 53，换到「没订过」。
        MockupScreen(id: "56-ob-power") { router, context in
            MockupScreensSUBA.show(.never)
            if fixtureMode { firstReceipt(context) }
            firstTime()
            router.startOnboarding(at: .power)
        },
    ]

    /// 只在 `-v7Fixture mockup`（内存库）里改数据。
    @MainActor static var fixtureMode: Bool { SharedModelContainer.shared.isMockupFixture }

    /// 稿图 53–56 画的是第一次打开的引导（56 的钮是「下一步 · 掌柜联网」，走完 / 跳过到 99）。夹具的设置里「走完过引导」是 08.01
    /// （`MockupFixture.apply`），那样就成了「再看一遍」⇒ 走完不出订阅页（RULINGS F9-54）。夹具模式下把它清掉（S4）。
    @MainActor static func firstTime() {
        if fixtureMode { StreetSettings.onboardingCompletedAt = nil }
    }

    /// 第一天 + 第一张小票：咖啡铺 · 星巴克 £4.60 · 手记（同用户在 54 点了咖啡铺的招牌、填 4.6、付款）。
    @MainActor static func firstReceipt(_ context: ModelContext) {
        MockupScreensU1.firstDay(context)
        guard let coffee = ShopsEngine.allShops(context: context).first(where: { $0.systemKey == "coffee" }) else { return }
        let draft = ReceiptDraft(shopID: coffee.shopID, merchant: L("星巴克", "Starbucks", MockupFixture.defaultLang),
                                 amount: 4.6, currencyCode: StreetMoney.normalized(StreetSettings.homeCurrency),
                                 date: StreetClock.now(), source: ReceiptSource.manual)
        _ = try? ReceiptWriter.pay(draft, shop: coffee, learn: false, context: context)
    }
}
