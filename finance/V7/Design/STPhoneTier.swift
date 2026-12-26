//
//  STPhoneTier.swift —— 小屏兼容档 · 「SE 那一份」的度量表（纯函数 + 总开关；总开关已打开）
//
//  作用：由窗口高 + 上下安全区算出手机这一格的 `STPaneMetrics`（环境值 `\.stPane`，定义在 `Duo/STPaneMetrics.swift`）。
//  三档，各改哪几个字段（原话出处：1.1-材料/小屏/DESIGN-ANSWERS-small.md 的 G0–G3；矮屏档的判据见裁定 180，只有 SE）：
//   · G1 顶上收 34：上安全区 ≤ 24（Home 键机型，SE = 20）⇒ 状态栏区高 sb 取 20，不是实测的上安全区；
//       凡「从屏幕顶量」的数都 −（54 − 20）：`statusBarHeight` 54 → 20、`channelHeaderTop` 60 → 26、`backHeaderTop` 60 → 26、
//       `backHeaderHeight` 112 → 78、`backTitleTop` 74 → 40、`shopHeadTop` 60 → 26、`guideTop` 64 → 30。
//   · G2 底下收 16：下安全区 = 0（没有横条，SE）⇒ `keeperBar.bottom` 30 → 14、`footHeight` 104 → 88（竖栏离底跟着它）、
//       `dockBottom` 30 → 16、`sheetBottom` 34 → 16。
//   · G3 矮屏密度：窗口高 < 700 ⇒ `compactHeight` = true（键盘 4 列 3 排、金额框 46、字段 38 …都由部件自己按这个开关算）。
//  掌柜条高仍是 58（G3 表：「58，不变」）；`kind` / `rail` / `drawsSpine` / 左右边距 / `spineWidth` / `crease` / `compactFields` 都不动。
//  402、393、440、13 mini 这类（上安全区 > 24、下安全区 > 0、窗口高 ≥ 700）一个字段都不改 = `.phone`。
//
//  总开关 `STPhoneTier.enabled`：小屏这一轮最后一笔改成 true（寅）。此前（a012ecf5 起）一直是 false ⇒ 根上（`STNarrowRoot`）给出去的恒为 `STPaneMetrics.phone`，
//  f39624d8 … 4838838b 五笔起部件陆续改成读表（页眉 / 页边距 / 竖栏的顶和底 / 引导条 / 掌柜条和条底 / 底钮 / 数字键盘 / 金额框 / 字段 / 弹层底内边距），
//  寅这一轮补上最后几处（出票 lead / 贴纸、引导第 2 步气泡、掌柜条离底 / 左右、订阅页顶条、订阅管理页底钮、设置页往下翻条、`topShift`）。
//  现在开着：SE（窗口高 667、上 20、下 0）按上面三档收；402、393、440 这类一个字段都不动（= `.phone`）；iPad 兼容窗口只顶上让 16（见 `metrics(padCompat:)`）；折叠屏族恒 `.phone`。
//  安全区 = nil（还没量到）⇒ G1 / G2 不收：防第一帧窗口还没排好、读到 0 被当成 Home 键机。G3 只认窗口高。
//  折叠屏族不走这一份（`rootMetrics(…, duo: true)` 恒 `.phone`），量到左右安全区 > 0 的窗口也不走；见 `rootMetrics`。
//
//  纯函数，不碰界面；单测 `STPhoneTierTests` 直接钉。
//

import SwiftUI

enum STPhoneTier {

    /// 总开关。false ⇒ `rootMetrics` 恒返回 `.phone`；现在 true。
    static let enabled = true

    /// G1 判据：上安全区 ≤ 24 当作 Home 键机型（SE = 20；刘海 / 灵动岛机型 47 起）。
    static let homeButtonSafeTopMax: CGFloat = 24
    /// G1：Home 键机型上的状态栏区高（稿图是 54）。
    static let homeButtonStatusBar: CGFloat = 20
    /// G2：没有横条（下安全区 = 0）时，掌柜条离屏底 = 它左右的边距 14。
    static let homeIndicatorlessKeeperBarBottom: CGFloat = 14
    /// G2：同上，掌柜条后面那块底 `.foot` 的高（104 − 16）；竖栏离底跟着它。
    static let homeIndicatorlessFoot: CGFloat = 88
    /// G2：同上，整页大钮 `.dock` 离屏底 = 页面左右边距 16。
    static let homeIndicatorlessDockBottom: CGFloat = 16
    /// G2：同上，底部弹层底内边距 = 弹层左右内边距 16。
    static let homeIndicatorlessSheetBottom: CGFloat = 16
    /// G3 判据：窗口高 < 700 = 矮屏档（今天只有 SE 的 667）。
    static let shortWindowBelow: CGFloat = 700

    /// iPad 兼容窗口实测（iPad (A16) 模拟器，见 `STNarrow.isPadCompatWindow`）：窗口 410 × 1180、上安全区 32、下 20、左右 0；判法 = 设备 model 以 "iPad" 开头且 idiom 仍是 `.phone`。
    /// iPad 兼容窗口（147 A）：顶上的 `statusBarHeight` 等「从屏幕顶量」的字段让出的一截（手机常数的状态栏区 54 往下再让 16）。
    static let padCompatTopShift: CGFloat = 16
    /// iPad 兼容窗口：量到的上安全区 ≥ 这个数时，顶上改成让到「安全区 + 6」（= 在手机的 60 上加 `safeTop + 6 − 60`），不再另加 16。
    static let padCompatSafeTopFloor: CGFloat = 66
    /// 同上，让到安全区下面再空多少。
    static let padCompatBelowSafe: CGFloat = 6

    /// SE 那一份。安全区 nil = 还没量到 ⇒ 不收 G1 / G2。
    /// `padCompat`（iPad 兼容窗口）：只动顶上那七个「从屏幕顶量」的字段，+16（量到的上安全区 ≥ 66 时 +(safeTop + 6 − 60)）；它的上安全区报多少都不走 G1（G1 是 Home 键机型的收法，iPad 不是），
    /// 底下（G2）、矮屏（G3，窗口高 1180）照旧按量到的数判。
    static func metrics(windowHeight: CGFloat, safeTop: CGFloat?, safeBottom: CGFloat?, padCompat: Bool = false) -> STPaneMetrics {
        var m = STPaneMetrics.phone
        if padCompat {
            var shift = padCompatTopShift
            if let top = safeTop, top >= padCompatSafeTopFloor { shift = top + padCompatBelowSafe - 60 }
            m.statusBarHeight += shift
            m.channelHeaderTop += shift
            m.backHeaderTop += shift
            m.backHeaderHeight += shift
            m.backTitleTop += shift
            m.shopHeadTop += shift
            m.guideTop += shift
        } else if let top = safeTop, top <= homeButtonSafeTopMax {
            let shift = m.statusBarHeight - homeButtonStatusBar       // 54 − 20 = 34
            m.statusBarHeight = homeButtonStatusBar
            m.channelHeaderTop -= shift
            m.backHeaderTop -= shift
            m.backHeaderHeight -= shift
            m.backTitleTop -= shift
            m.shopHeadTop -= shift
            m.guideTop -= shift
        }
        if let bottom = safeBottom, bottom == 0 {
            m.keeperBar.bottom = homeIndicatorlessKeeperBarBottom
            m.footHeight = homeIndicatorlessFoot
            m.dockBottom = homeIndicatorlessDockBottom
            m.sheetBottom = homeIndicatorlessSheetBottom
        }
        if windowHeight < shortWindowBelow {
            m.compactHeight = true
        }
        return m
    }

    /// 根上用（`STNarrowRoot`）：`enabled` 参数传 false（默认 = 总开关，现在 true）⇒ 恒 `.phone`；传 true ⇒ 按量到的窗口算。
    /// 折叠屏族（`duo == true`）恒 `.phone`，总开关开着也一样：折叠屏的窗口不是「SE 那一份」的前提（外屏 466 × 678、上安全区 0，会被当成矮屏 + 没有刘海），
    /// 各格自己写各格的 `\.stPane`；`duo` 用 Bool 传，设计层不依赖壳的类型。
    /// 再加一道保险：量到左右安全区 > 0 也恒 `.phone` —— 普通 iPhone 只许竖屏（`INFOPLIST_KEY_UISupportedInterfaceOrientations_iPhone = UIInterfaceOrientationPortrait`），左右恒 0；
    /// 大于 0 只会是横着的 / 折叠屏的窗口，不是 SE 那一份该管的。
    /// iPad 兼容窗口（`window.isPadCompat`）先于「左右安全区 > 0」那道保险：兼容窗口就算量到了左右安全区也走 `padCompat`（见下面的实测）。
    static func rootMetrics(_ window: STWindowReading, enabled: Bool = STPhoneTier.enabled, duo: Bool = false) -> STPaneMetrics {
        guard enabled, !duo else { return .phone }
        if window.isPadCompat {
            return metrics(windowHeight: window.height, safeTop: window.safeTop, safeBottom: window.safeBottom, padCompat: true)
        }
        guard !window.hasSideInsets else { return .phone }
        return metrics(windowHeight: window.height, safeTop: window.safeTop, safeBottom: window.safeBottom)
    }
}
