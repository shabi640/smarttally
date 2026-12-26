//
//  MockupScreensAIN3.swift
//  finance · v7 AI 接口批 · 第二轮 · 单元 N3 的稿图屏：96 97（欠条的方向 · 页面这一头）
//
//  空壳由总控建（2026-11-11 晚），屏由单元 N3 填；聚合在 `MockupScreensAI.swift`。
//  · 96：20 钱庄 + 小王那张（夹具：11.02 借入 £500、11.15 还了 £200）；「这次还」中间那一档 £100 选中 = 聊天里「先还小王 100」
//    开的那一层（`propose_iou` settle 的部分还款预填，走真的 `AssistantPagePrefill` 那条交接）。
//  · 97：草稿卡「改一下」带进来的那张 —— Nando's £96 · 4 人平分 · 小李付的（掌柜填的）。
//  · （原来的自检屏 97s「只知道我的那份」第三轮被稿图 115 取代，屏在 `MockupScreensAIS3`。）
//

import Foundation
import SwiftData

enum MockupScreensAIN3 {
    static var screens: [MockupScreen] {
        [
            MockupScreen(id: "96-iou-owe") { router, _ in
                let id = MockupFixture.IDs.iouWangBorrowed
                AssistantPagePrefill.put(.iou(id: id, mode: .partial))
                AssistantPrefill.iouAmount = 100
                router.push(.iou(id))
            },
            MockupScreen(id: "97-aa-other") { router, context in
                let eat = shop("eat", context)
                let draft = ReceiptDraft(shopID: eat?.id, merchant: "Nando's", amount: 96, currencyCode: MockupFixture.currency,
                                         date: MockupFixture.date(2026, 11, 22, 19, 40), stickers: [.aa],
                                         source: ReceiptSource.keeper,
                                         aa: AASplitDraft.even(total: 96, people: 4, currency: MockupFixture.currency,
                                                               payer: zh ? "小李" : "Li"),
                                         shopName: eat?.name)
                router.push(.shopPay(shopID: eat?.id, draft: draft))
            },
        ]
    }

    /// 种数据用的语言（`-v7Lang` 优先）：名字跟夹具同一种写法。
    private static var zh: Bool { MockupFixture.defaultLang.hasPrefix("zh") }

    @MainActor private static func shop(_ key: String, _ context: ModelContext) -> TransactionCategory? {
        ShopsEngine.allShops(context: context).first { $0.systemKey == key }
    }
}
