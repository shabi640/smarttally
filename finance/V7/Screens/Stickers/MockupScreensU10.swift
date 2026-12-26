//
//  MockupScreensU10.swift
//  finance · v7 屏幕组 U10（鞋盒与保修柜）的稿图屏注册：`-v7Screen <id>` / `paylog://mock/<id>`
//
//  总控把 `MockupScreensU10.screens` 拼进 `MockupScreenRegistry.all()`。prepare 运行时库里已是稿图数据集（FIXTURE §7：
//  鞋盒 2026 / 27 税年 23 张 £1,842、保修柜 6 件在保 £1,689 + 2 件过保、洗衣机还有 51 天），路由在街区根页。
//  四屏都从账本进（10 / 63 的抽屉，UI-SPEC §3.13）⇒ 先切到账本频道再 push，返回头写「‹ 账本」。
//  · 65-taxbox：补前两个税年的税小票（见 `seedEarlierTaxYears`）→ 账本 → 鞋盒（现在这个税年）。
//  · 66-tax-export：同上 → 鞋盒 → 导出弹层（同一个税年）。
//  · 67-warranty：账本 → 保修柜。
//  · 68-warranty-item：给洗衣机补一张发票照片（见 `attachSampleInvoice`）→ 账本 → `.warranty(洗衣机)`（= 保修柜 + 一进来就弹 68）。
//  补的东西只在这一屏的这一次启动里（夹具是内存库），别的屏不受影响。
//

import Foundation
import SwiftData
import UIKit

/// 只给自检 prepare 用的一次性状态：页面出现时取走（同 U4 `LedgerMockupState`）。
@MainActor
enum StickerMockupState {
    /// 保修柜一出现就弹的那张（`68-warranty-new`）。
    static var openWarrantySheet: WarrantyLocalSheet?
    /// 导出弹层一出来就选「自己选日期」（`66-tax-export-dates`）。
    static var exportCustomRange = false
}

enum MockupScreensU10 {
    static let screens: [MockupScreen] = [
        MockupScreen(id: "65-taxbox") { router, context in
            seedEarlierTaxYears(context: context)
            router.go(.ledger)
            router.push(.taxbox)
        },
        MockupScreen(id: "66-tax-export") { router, context in
            seedEarlierTaxYears(context: context)
            router.go(.ledger)
            router.push(.taxbox)
            router.present(.taxExport(taxYear: StickerEngine.currentTaxYear()))
        },
        MockupScreen(id: "67-warranty") { router, _ in
            router.go(.ledger)
            router.push(.warranties)
        },
        MockupScreen(id: "68-warranty-item") { router, context in
            attachSampleInvoice(context: context)
            router.go(.ledger)
            router.push(.warranty(MockupFixture.IDs.warrantyBosch))
        },
        // —— 自检用（稿图没有这几屏）——
        // 右上 ＋ / dock：新登记一件（空的 68）。
        MockupScreen(id: "68-warranty-new") { router, _ in
            StickerMockupState.openWarrantySheet = .new
            router.go(.ledger)
            router.push(.warranties)
        },
        // 过保收着的那件（旧手机）：foot 只剩「删除」（保到的日子早过了，不给放回去）。
        MockupScreen(id: "68-warranty-expired") { router, _ in
            router.go(.ledger)
            router.push(.warranty(MockupFixture.IDs.warrantyOldPhone))
        },
        // 66「自己选日期」：FROM / TO 两格。
        MockupScreen(id: "66-tax-export-dates") { router, context in
            seedEarlierTaxYears(context: context)
            StickerMockupState.exportCustomRange = true
            router.go(.ledger)
            router.push(.taxbox)
            router.present(.taxExport(taxYear: StickerEngine.currentTaxYear()))
        },
    ]

    /// 65 屏稿图有三个税年胶囊（2025 / 26 · 2024 / 25 · 2023 / 24）和「上税年 £3,960」，夹具只种了现在这个税年（FIXTURE §8-11）。
    /// 这一屏补前两个税年的税小票：上一个税年 14 张合计 £3,960（吃饭 1,240 · 出行 1,480 · 买买 820 · 订阅 420），再前一个 3 张 £500。
    /// 数是本组定的（稿图只给了 £3,960 这一个合计）。已经有了就不再补。
    static func seedEarlierTaxYears(context: ModelContext) {
        let current = StickerEngine.currentTaxYear()
        guard StickerEngine.shoebox(taxYear: current - 1, context: context).isEmpty else { return }
        typealias Row = (y: Int, m: Int, d: Int, shop: String, merchant: String, pence: Int)
        let rows: [Row] = [
            (current - 1, 5, 14, "Food", "Dishoom", 31000), (current - 1, 7, 9, "Food", "Hawksmoor", 31000),
            (current - 1, 10, 22, "Food", "Dishoom", 31000), (current, 1, 28, "Food", "Hawksmoor", 31000),
            (current - 1, 6, 3, "Travel", "Trainline", 37000), (current - 1, 9, 17, "Travel", "Trainline", 37000),
            (current - 1, 12, 2, "Travel", "Trainline", 37000), (current, 2, 11, "Travel", "Trainline", 37000),
            (current - 1, 8, 20, "Shopping", "Apple", 41000), (current, 3, 4, "Shopping", "Currys", 41000),
            (current - 1, 6, 12, "Subs", "Adobe", 10500), (current - 1, 9, 12, "Subs", "Adobe", 10500),
            (current - 1, 12, 12, "Subs", "Adobe", 10500), (current, 3, 12, "Subs", "Adobe", 10500),
            (current - 2, 6, 18, "Food", "Dishoom", 15000), (current - 2, 11, 5, "Food", "Hawksmoor", 15000),
            (current - 1, 2, 20, "Travel", "Trainline", 20000),
        ]
        for r in rows {
            let date = MockupFixture.date(r.y, r.m, r.d, 19, 30)
            context.insert(Transaction(amount: Double(r.pence) / 100, currencyCode: MockupFixture.currency,
                                       merchant: r.merchant, date: date, category: r.shop, createdAt: date,
                                       taxTag: Transaction.taxRelevantTag, isOnline: r.shop == "Subs",
                                       source: ReceiptSource.manual))
        }
        try? context.save()
    }

    /// 68 屏稿图 PHOTO 写「发票照片 · 1 张〔看〕」，夹具的保修件都没有照片 ⇒ 这一屏给洗衣机补一张画出来的发票（存进 PhotoStore）。
    static func attachSampleInvoice(context: ModelContext) {
        guard let item = StickerEngine.warranty(id: MockupFixture.IDs.warrantyBosch, context: context),
              item.photoFileName.map(PhotoStore.exists) != true,
              let name = try? PhotoStore.save(sampleInvoice()) else { return }
        item.photoFileName = name
        try? context.save()
    }

    /// 一张示意的纸质发票（纸白底、几行黑条），不含任何文字。
    static func sampleInvoice() -> UIImage {
        let size = CGSize(width: 600, height: 840)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            UIColor(red: 0.96, green: 0.95, blue: 0.93, alpha: 1).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            UIColor(white: 0.12, alpha: 1).setFill()
            ctx.fill(CGRect(x: 60, y: 70, width: 260, height: 28))
            for i in 0..<12 {
                let w: CGFloat = i % 4 == 3 ? 220 : (i % 2 == 0 ? 480 : 380)
                ctx.fill(CGRect(x: 60, y: 160 + CGFloat(i) * 44, width: w, height: 10))
            }
            ctx.fill(CGRect(x: 340, y: 720, width: 200, height: 26))
        }
    }
}
