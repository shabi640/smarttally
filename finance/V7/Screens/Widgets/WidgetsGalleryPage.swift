//
//  WidgetsGalleryPage.swift
//  v7 W / R1 · App 内画廊页 69 / 70 / 71（路由 `.widgetsGallery(page:)`，设置 16b「主屏小组件」、16「22:00 收摊提醒」进来）
//
//  ‹ 设置 · 主屏小组件 / 锁屏 · 22:00；下面只摆小组件本体（`WidgetsGalleryTiles.swift`，R1：用户 11-09 决定不要假主屏 / 假锁屏）——
//  和小组件 target 是同一套 SwiftUI 视图，数据是 App 当场算的快照（E7 `StreetWidgetSnapshotWriter.snapshot`）。
//  页码：0 = 69（今天 · 记一笔 · 街 · 本月已花）、1 = 70（街 + 小票 · 钱庄）、2 = 71（锁屏三块）；传 69 / 70 / 71 也认。
//  69 ↔ 70 左右划着切（页码点跟着假主屏一起拿掉了）；71 单独从 22:00 那一行进来（UI-SPEC §3.13 的去向表：71 不和 69 / 70 互通）。
//  页面照 `.page.full`（`STPage(full: true)`：左右 16、页底色）；两列 338 宽的格子在内容区里居中
//  （402pt 宽的机器：内容区 402 − 16 × 2 = 370，格子两边各再空 16 —— 小组件的横向位置正好和稿图一样）。
//  小组件里每个能点的地方都是 `Link(paylog://…)`：App 里交给系统的 openURL，落回 App 自己的 onOpenURL（壳接 `router.open(url:)`）。
//

import SwiftUI
import SwiftData

struct WidgetsGalleryPage: View {
    var onBack: () -> Void

    @State private var page: Int
    @State private var snapshot: StreetWidgetSnapshot?
    @Environment(\.modelContext) private var context
    /// 放大显示的 320（题 619 A · 岔路 3）。
    @Environment(\.stTight) private var tight

    init(page: Int, onBack: @escaping () -> Void = {}) {
        _page = State(initialValue: Self.normalized(page))
        self.onBack = onBack
    }

    /// 0 / 1 / 2，或者屏号 69 / 70 / 71。
    static func normalized(_ page: Int) -> Int {
        page >= 69 ? max(0, min(2, page - 69)) : max(0, min(2, page))
    }

    var body: some View {
        STPage(full: true) {
            STBackHeader(back: L("设置", "Settings"), title: title, onBack: onBack)
            fittedTiles
                .frame(maxWidth: .infinity)
                .stMargin(top: 14)
        }
        .onAppear { snapshot = StreetWidgetSnapshotWriter.snapshot(context: context) }
    }

    private var title: String {
        page == 2 ? L("锁屏 · 22:00", "Lock screen") : L("主屏小组件", "Widgets")
    }

    /// 320 上整组缩小；别的一律原来那一组。
    @ViewBuilder private var fittedTiles: some View {
        if tight {
            WGGalleryShrink(natural: page == 2 ? WGGallery.lockRowWidth : WGGallery.gridWidth) { tiles }
        } else {
            tiles
        }
    }

    @ViewBuilder private var tiles: some View {
        let snap = snapshot ?? StreetWidgetSample.screen69(lang: AppLanguage.current)
        let cal = StreetClock.calendar
        if page == 2 {
            WidgetsLockRow(snap: StreetWidgetTimeline.project(snap, to: Self.closeTime(on: StreetClock.now(), calendar: cal),
                                                              calendar: cal))
        } else {
            WidgetsHomeGrid(snap: StreetWidgetTimeline.project(snap, to: StreetClock.now(), calendar: cal), page: page, calendar: cal)
                .contentShape(Rectangle())
                // 竖着划交给 STPage 的滚动；横着划（|dx| > 60 且比竖向大）换页
                .simultaneousGesture(DragGesture(minimumDistance: 30).onEnded { v in
                    guard abs(v.translation.width) > 60, abs(v.translation.width) > abs(v.translation.height) else { return }
                    page = v.translation.width < 0 ? 1 : 0
                })
        }
    }

    /// 71 屏标的是「22:00 那一刻」：今天的 22:00（时间线里 isCloseTime 翻成亮的那一刻）。
    static func closeTime(on now: Date, calendar: Calendar) -> Date {
        calendar.date(bySettingHour: StreetWidgetClock.closeHour, minute: 0, second: 0, of: now) ?? now
    }
}
