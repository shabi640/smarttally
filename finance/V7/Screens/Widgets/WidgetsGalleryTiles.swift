//
//  WidgetsGalleryTiles.swift
//  v7 W / R1 · 69 / 70 / 71 画廊页里摆的小组件本体
//
//  R1（用户 2026-11-09 决定，高于稿图）：画廊页连假主屏都不要 —— 没有壁纸、App 图标、Dock、页码点、手机框；
//  锁屏页也没有时钟、日期、22:00 通知卡。只摆小组件本体，排在页面正常的内容区里（`STPage` 的左右边距），底就是页底色。
//  本体的尺寸、圆角、内容照稿图：`.wg.s` 158 × 158、`.wg.m` / `.wg.l` 跨两列（稿图 402 机身 − `.ios` 左右 32 × 2 = 338）、
//  圆角 22；`.wgrid` 两列、缝 22；锁屏 `.lw.circ` 64 圆、`.lw.rect` 170 × 64 圆角 16，`.lws` 居中、缝 12（kit.css 640–705）。
//  只在主 App 里编（小组件 target 不需要它）。
//

import SwiftUI

enum WGGallery {
    /// `.wgrid { grid-template-columns: 1fr 1fr; gap: 22px }`
    static let gridGap: CGFloat = 22
    /// 两列的总宽 = 中号的宽 338（158 + 22 + 158）
    static let gridWidth: CGFloat = WG.medium.width
    /// 放大显示的 320 上内容区的宽（320 − 16 × 2）：整组缩到这么宽（题 619 A · 岔路 3）。
    static let tightColumn: CGFloat = 288
    /// 锁屏那一排自己的宽（64 + 12 + 64 + 12 + 170）。
    static let lockRowWidth: CGFloat = WG.circle.width * 2 + WG.rect.width + lockGap * 2
    /// 缩到几倍（放得下 = 1，只缩不放大）。
    static func shrink(natural: CGFloat) -> CGFloat { min(1, tightColumn / natural) }
    /// `.lockscr .lws { gap: 12px }`
    static let lockGap: CGFloat = 12
    /// `.lw.rect { border-radius: 16px }`
    static let lockRectCorner: CGFloat = 16
    /// 锁屏小组件的底：`.lw { background: rgba(255,255,255,.14) }` 叠在锁屏渐变上的样子。画廊没有锁屏壁纸了，
    /// 直接铺叠好的颜色 —— 71 稿 png（@2x）圆 · 章里没字的 (250, 520) 实测 #414147（三块去掉字和灯后 5%–95% 分位在
    /// #3A3A3F–#47474E 之间，长条的中位数 #404046：渐变让左边暗、中间亮）。
    /// 夜街 / 白天都是它：锁屏小组件的字是纸白和灰，放在白天的页底色上必须有这层深底才看得见。
    static let lockPlate = ST.Color.hex(0x414147)
    /// 主屏小组件的边：夜街页底和小组件都是 #0C0C0E，不描一圈看不出小组件在哪儿 —— 描 1pt 的 --line（#2C2C32）；
    /// 白天黑块压在纸白底上本来就清楚，不描（透明）。稿图里这一圈是壁纸衬出来的，这里是画廊页自己补的。
    static let ring = ST.Color.dynamic(0x2C2C32, 0x2C2C32, darkAlpha: 1, lightAlpha: 0)
}

// MARK: - 一块小组件的外壳

/// 主屏小组件：`.wg { #0C0C0E; border-radius 22 }`（系统切的圆角在画廊里自己切）+ 夜街描边（`WGGallery.ring`）。
/// `.wg` 的 box-shadow（0 8px 24px rgba(0,0,0,.45)）是压在假壁纸上的，页底色上不画（UI-SPEC §1「没有柔和阴影」）。
struct WGFrame<Content: View>: View {
    let size: CGSize
    @ViewBuilder var content: Content
    var body: some View {
        content
            .frame(width: size.width, height: size.height)
            .background(WG.bg)
            .clipShape(RoundedRectangle(cornerRadius: WG.corner, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: WG.corner, style: .continuous)
                    .strokeBorder(WGGallery.ring, lineWidth: 1)
            }
    }
}

/// 锁屏小组件：圆（`.lw.circ` 64 × 64）或长条（`.lw.rect` 170 × 64、圆角 16），底是 `WGGallery.lockPlate`。
struct WGLockFrame<Content: View>: View {
    let size: CGSize
    let circle: Bool
    @ViewBuilder var content: Content
    var body: some View {
        content
            .frame(width: size.width, height: size.height)
            .background(WGGallery.lockPlate, in: RoundedRectangle(cornerRadius: circle ? size.height / 2 : WGGallery.lockRectCorner,
                                                                  style: .continuous))
    }
}

// MARK: - 69 / 70：主屏小组件

/// 第一页（69）：今天（小）· 记一笔（小）/ 街（中）/ 本月已花（小）；第二页（70）：街 + 小票（大）/ 钱庄（中）。
/// 两列 338 宽，按 `.wgrid` 排；本月已花在第三排左边那一格（69 稿里它右边是两列 App 图标，用户决定不要）。
struct WidgetsHomeGrid: View {
    let snap: StreetWidgetSnapshot
    /// 0 = 69、1 = 70
    let page: Int
    var calendar: Calendar = StreetWidgetClock.calendar

    var body: some View {
        VStack(alignment: .leading, spacing: WGGallery.gridGap) {
            if page == 0 {
                HStack(spacing: WGGallery.gridGap) {
                    // 小号整块只有一个去处：画廊里用 Link 包住（小组件里是 widgetURL）
                    Link(destination: StreetWidgetLinks.street) {
                        WGFrame(size: WG.small) { TodayWidgetView(snap: snap) }
                    }
                    WGFrame(size: WG.small) { SayWidgetView(snap: snap) }
                }
                WGFrame(size: WG.medium) { StreetWidgetView(snap: snap) }
                Link(destination: StreetWidgetLinks.ledger) {
                    WGFrame(size: WG.small) { MonthWidgetView(snap: snap) }
                }
            } else {
                WGFrame(size: WG.large) { StreetReceiptsWidgetView(snap: snap, calendar: calendar) }
                WGFrame(size: WG.medium) { BankWidgetView(snap: snap, calendar: calendar) }
            }
        }
        .frame(width: WGGallery.gridWidth, alignment: .leading)
    }
}

// MARK: - 71：锁屏小组件

/// 两个圆（灯 + 几张 → 街区；章 · 今天 → 告示）+ 一个长的（本月已花 → 账本），`.lws` 一排居中。
/// 锁屏一行（今天，时间上面那一行）是系统用自己的字体画在时钟上面的，没有「本体」可摆（用户：只预览三块）。
struct WidgetsLockRow: View {
    /// 已经推到 22:00 的快照（页眉「锁屏 · 22:00」）。
    let snap: StreetWidgetSnapshot

    var body: some View {
        HStack(spacing: WGGallery.lockGap) {
            Link(destination: StreetWidgetLinks.street) {
                WGLockFrame(size: WG.circle, circle: true) { LockLampView(snap: snap) }
            }
            Link(destination: StreetWidgetLinks.board) {
                WGLockFrame(size: WG.circle, circle: true) { LockStampsView(snap: snap) }
            }
            Link(destination: StreetWidgetLinks.ledger) {
                WGLockFrame(size: WG.rect, circle: false) { LockRectView(snap: snap) }
            }
        }
    }
}

// MARK: - 放大显示的 320：整组缩小

/// 样张是写死宽度的「小组件的照片」，320 上整组等比缩小（主屏 288 / 338、锁屏 288 / 322）；占位按缩后的大小报，
/// 圆角、间距、里面的字跟着缩。小组件本身的视图一个字不动。
struct WGGalleryShrink<Content: View>: View {
    let natural: CGFloat
    @ViewBuilder var content: Content

    var body: some View {
        let scale = WGGallery.shrink(natural: natural)
        STScaledBox(scale: scale) {
            content.scaleEffect(scale, anchor: .topLeading)
        }
    }
}
