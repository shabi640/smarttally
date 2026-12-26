//
//  OverlayDestinations.swift
//  finance · v7 导航壳（P1-N 建骨架）
//
//  ⚠️ **这份由总控维护**：`STOverlay → View`。覆盖层盖在竖栏、掌柜条、弹层之上，铺满整屏；暗幕由视图自己画
//     （`STPrintedOverlay` 自带 --scrim）。引导气泡（coach）只画气泡、别铺会挡点击的底 —— 54 屏用户要点到底下真的招牌。
//     屏幕组在 NOTES 里给出构造语句，总控合流时接进来（占位页 Placeholders.swift 已于 2026-11-09 全部接完后删除）。屏幕组⛔ 不直接改这份。
//  收起：`router.hideOverlay()`。
//

import SwiftUI

enum OverlayDestinations {

    @MainActor @ViewBuilder
    static func view(for overlay: STOverlay) -> some View {
        switch overlay {
        case .printed(let id): PrintedReceiptOverlay(receiptID: id)                // U2：08 / 19
        case .dayClosed(let key): DayClosedOverlay(dayKey: key)                         // U1：04
        case .coach(let step): CoachOverlay(step: step)                             // U11：54 / 55
        case .subscribed: SubscribedOverlay()                                        // 第三轮 S2a：101 / 123 订上了
        }
    }
}
