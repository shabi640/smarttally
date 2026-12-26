//
//  RouteDestinations.swift
//  finance · v7 导航壳（P1-N 建骨架）
//
//  ⚠️ **这份由总控维护**：`STRoute → View`。屏幕组在自己的 NOTES 里给出每条路由的视图构造语句，总控合流时替换下面的
//     占位（占位页 Placeholders.swift 已于 2026-11-09 全部接完后删除）。屏幕组⛔ 不直接改这份。
//  壳负责的外层（屏幕组的页面不用管）：隐藏系统导航栏、页底色（`StreetShell.routePage`）。页面自己用 `STBackHeader`
//  （‹ 返回 = `router.pop()`）、`STPage(full: true)` 或 `.stPagePadding(full: true)`。
//

import SwiftUI

enum RouteDestinations {

    @MainActor @ViewBuilder
    static func view(for route: STRoute) -> some View {
        switch route {
        case .shopPay(let shopID, let draft): ShopPayPage(shopID: shopID, draft: draft)  // U2：06 / 07 / 18
        case .receipt(let id):  ReceiptPage(id)                                // U2：14
        case .dayRoute(let key): DayRoutePage(dayKey: key)                           // U1
        case .shop(let id):     ShopPage(shopID: id)                           // U5：12 / 13
        case .bank(let counter): BankPage(counter: counter)                       // U8：20 / 42 / 43
        case .iou(let id):      IOUPage(id: id)                                // U8：37
        case .claim(let id):    ClaimPage(id: id)                              // U8：48
        case .items:            ItemsPage()                                    // U3：22
        case .settings:         SettingsPage()                              // U7（总控 11-09 接）
        case .subscription(let door): SubscriptionDoorPage(door: door)        // 第三轮 S2b：103–107 / 125 设置 › 订阅、109 提醒预览
        case .shops:            ShopsPage()                                    // U5：29 / 36
        case .merge(let id):    MergePage(sourceID: id)                        // U5：30
        case .newShop:          NewShopPage()                                  // U5：24
        case .search(let filter): SearchPage(initial: filter)                  // U4；AI 接口批：带筛选打开（B2）
        case .bills:            BillsPage()                                    // U9：27
        case .bill(let id):     BillPage(id)                                   // U9：28（id == BillPage.newID ⇒ 加一条）
        case .rules:            RulesPage()                                    // U6：57
        case .rule(let id):     RulePage(id)                                   // U6：59（57 + 这一条的弹层已打开）
        case .history:          HistoryPage()                                  // U6：52
        case .statement(let key, let currency): StatementPage(periodKey: key, currency: currency)   // U4
        case .trend:            TrendPage()                                    // U4
        case .taxbox:           TaxboxPage()                                   // U10：65
        case .warranties:       WarrantiesPage()                               // U10：67
        case .warranty(let id): WarrantyPage(id: id)                           // U10：68（保修柜 + 一进来就弹那一件）
        case .widgetsGallery(let page): WidgetsGalleryRoute(page: page)   // W：69 / 70 / 71 画廊（总控 11-09 接）
        case .about:            AboutPage()                                 // U7（总控 11-09 接）
        case .shortcutsGuide(let focus): ShortcutsGuidePage(focus: focus)    // 设置 › 快捷指令：截图记账 / 刷卡记账两段引导
        case .restoreBackup:    RestoreBackupPage()                          // 设置 › 从备份恢复（POST-1.0 4.1 过渡版）
        case .street(let currency): StreetHome(currency: currency)                   // U1：25 日元街
        case .help(let id):     HelpPage(id: id)                               // AI 接口批 A3：89 帮助页
        case .paywall(let source): PaywallPage(source: source)                 // 第三轮 S2a：99 / 102 / 111 订阅页
        }
    }
}

/// W 的画廊页：它要在小组件 target 里也能编，所以不读壳的环境；返回交给壳这层包一下。
private struct WidgetsGalleryRoute: View {
    let page: Int
    @Environment(AppRouter.self) private var router
    var body: some View { WidgetsGalleryPage(page: page, onBack: { router.pop() }) }
}
