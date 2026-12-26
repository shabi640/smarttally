//
//  PayLogWidgetBundle.swift
//  PayLogWidget
//
//  扩展的 @main。v7（W 组）：主屏 街区（小 今天 / 中 街 / 大 街 + 小票）· 记一笔 · 钱庄，锁屏 今天（一行 / 圆）· 章（圆）；
//  R1 加 本月已花（主屏小号 + 锁屏长条）。
//  K3：本月已花接过 1.0「Spent this month」的 kind（五种大小一个不少），街区换新 kind；kind / 家族见 StreetWidgetKinds / StreetWidgetFamilies。
//  视图与时间线见 StreetWidgets.swift；共用视图在 finance/V7/Screens/Widgets/Shared/。
//  控制中心「记一笔」控件已在 P0-A 砍掉（PayLogControlWidget.swift 删除）。
//

import WidgetKit
import SwiftUI

@main
struct PayLogWidgetBundle: WidgetBundle {
    init() {
        // 小组件进程没有 UIAppFonts 以外的注册时机：入口先把 Anton / Space Mono / Noto Sans SC 注册上（幂等）。
        ST.Font.registerIfNeeded()
    }

    var body: some Widget {
        StreetHomeWidget()
        StreetSayWidget()
        StreetBankWidget()
        StreetMonthWidget()
        StreetLockWidget()
        StreetLockStampsWidget()
    }
}
