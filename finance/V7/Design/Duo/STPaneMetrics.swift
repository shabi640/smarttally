//
//  STPaneMetrics.swift —— iPhone Duo 适配 · 每一格的度量（契约 §6.1，环境值 `\.stPane`）
//
//  ① 默认值 = 现在手机上的常数（`ST.M.*` 与 STBackHeader / STChannelHeader 里写的 60 / 74）。
//     手机上没人设这个环境值 ⇒ 组件读到的就是这些常数 ⇒ 一个像素不变（契约 §0-2、§7「靠什么」2）。
//  ② 只有 DuoShell 给每一格设（`STPaneMetrics.duo(...)`）；组件里所有 Duo 分支都写成「`kind != .phone` 才走」，
//     手机那一支一行不动（契约 §6.1 最后一条）。
//  ③ 这一份只放数和规则，不碰任何 Duo 的系统接口（不需要 `#available(iOS 27.1, *)`）。
//  ④ D3b 补：`dockBottom`（底钮离底，kit.css 225 / 1180）、`guideTop`（引导条离顶，kit.css 586 / 1326）两个字段；
//     工厂补一条「竖条在 leading（分屏左）」的规则：页边距 12 / 16、掌柜条左 12 右 14（kit.css 1261 / 1262）。
//
//  ⑤ 主线加的两个字段（折叠屏支线上没有；默认值 = 主线现在写死的数，所以手机上一个像素不变）：
//     `sheetBottom`（底部弹层底内边距，`STBottomSheet` 里原来写死的 34）、`compactFields`（「字段收紧」开关，默认关）。
//     这一份从折叠屏支线 `1.1-wip/duo`（`5612c654`）逐字照搬，只多这两个字段和这一段说明；工厂 `.duo(...)` 不给它们设值。
//     搬进来的那一笔（75bba4a7）里没有任何部件读这张表；之后 f39624d8 / 8ae561e2 / b67d9e85 / 68e9c9a6 / 4838838b 五笔起部件陆续改成读它
//     （各部件文件头的「读表」一段写了读哪几个字段；`shopHeadTop`、`keeperBar.bottom / leading / trailing` 到 4838838b 还没有部件读）；根上由 `STNarrowRoot` 把 `STPhoneTier.rootMetrics(…)` 写进 `\.stPane`（总开关关着 = 恒 `.phone`），
//     SE 那一份见 `STPhoneTier.swift`。
//
//  数字出处：`kit.css` 的行号（design/v7-street/mockups/kit.css，iPhone Duo 一段在 1153–1232 行）；
//  「契约 §x」指 docs/v7/duo/CONTRACT.md。
//

import SwiftUI

/// 这一格是什么（契约 §1 / §6.1）。
enum STPaneKind: Equatable, Sendable { case phone, main, keeper, span }

/// 条（契约 §1「条」、§2.4、§6.2）：竖条在哪一边、多宽、方钮从哪儿开始（从场景顶量）。
struct STRailSpec: Equatable, Sendable {
    var edge: HorizontalEdge
    var width: CGFloat
    var toolsTop: CGFloat
    /// 条上方钮的边长：kit.css 62 行 `.sq`
    static let toolSize: CGFloat = 44
    /// 方钮之间的间隔：kit.css 1196 行 `.duo .dtools` 的 gap
    static let toolGap: CGFloat = 8
    /// 系统那一截底下再空多少：kit.css 1196 行 `.duo .dtools` 的 margin-top（契约 §2.4「设计层的间距」）
    static let toolsSpacing: CGFloat = 14
    /// 条底四格的宽：kit.css 1198 行 `.duo .dtabs` 的 width
    static let tabsWidth: CGFloat = 48
    /// 竖条那一边的安全区是 0 时（分屏左）用的宽：契约 §2.4「取值」（= 另外三种姿态的实测 84）
    static let fallbackWidth: CGFloat = 84
}

/// 掌柜条的规格（kit.css 41 行 `.aibar` 与 1178 / 1179 行的 Duo 覆盖）。
struct STKeeperBarSpec: Equatable, Sendable {
    var height: CGFloat, bottom: CGFloat, leading: CGFloat, trailing: CGFloat
    /// 手机上的：`.aibar { left: 14; right: 14; bottom: 30; height: 58 }`
    static let phone = STKeeperBarSpec(height: ST.M.keeperBarHeight, bottom: ST.M.keeperBarBottom,
                                       leading: ST.M.keeperBarInset, trailing: ST.M.keeperBarInset)
}

/// 一格的度量。`.phone`（= 默认值）就是手机现在的常数。
struct STPaneMetrics: Equatable, Sendable {
    var kind: STPaneKind = .phone
    /// 顶上的横状态栏高：手机 54（`ST.M.statusBarHeight`，kit.css 32 行 `.spine` 的 top）
    var statusBarHeight: CGFloat = ST.M.statusBarHeight
    /// 频道页眉顶：kit.css 53 行 `.chh` 的 padding-top
    var channelHeaderTop: CGFloat = ST.M.channelHeaderTop
    /// 带返回头的页眉顶：kit.css 58 行 `.hdr` 的 padding-top（STBackHeader 的 `.padding(.top, 60)`）
    var backHeaderTop: CGFloat = 60
    /// 带返回头的页眉高：kit.css 58 行 `.hdr` 的 height
    var backHeaderHeight: CGFloat = ST.M.headerHeight
    /// 页眉标题顶：kit.css 61 行 `.hdr .ttl` 的 top（STBackHeader 标题的 `.offset(y: 74)`）
    var backTitleTop: CGFloat = 74
    /// 进店页店招顶：kit.css 229 行 `.shophead` 的 padding-top
    var shopHeadTop: CGFloat = 60
    /// 页左边距：kit.css 27 行 `.page`
    var pageLeading: CGFloat = ST.M.pageLeading
    /// 页右边距（子页 / 不带竖栏）：kit.css 28 行 `.page.full`
    var pageTrailing: CGFloat = ST.M.pageTrailing
    /// 页右边距（带竖栏的根页）：kit.css 27 行 `.page` 的 62
    var pageTrailingWithSpine: CGFloat = ST.M.pageTrailingWithSpine
    /// 竖栏宽：kit.css 32 行 `.spine`
    var spineWidth: CGFloat = ST.M.spineWidth
    /// 格里自己画不画竖栏
    var drawsSpine: Bool = true
    /// 掌柜条底下那块遮底的高：kit.css 40 行 `.foot`
    var footHeight: CGFloat = ST.M.footHeight
    /// 底钮（STDock）离底：kit.css 225 行 `.dock { bottom: 30px }`
    var dockBottom: CGFloat = 30
    /// 引导条（STGuideBar）离顶：kit.css 586 行 `.guide { margin-top: 64px }`
    var guideTop: CGFloat = 64
    /// 底部弹层（`STBottomSheet`）的底内边距：kit.css 726 行 `.sheet { padding: 10px 16px 34px }`（`STBottomSheet` 里 `reserve: 13 + max(pane.sheetBottom, keyboard)` 和 `.padding(.bottom, max(pane.sheetBottom, keyboard))` 两处读它）。
    /// 主线加，D3 之后；默认 = 现在写死的数 34。
    var sheetBottom: CGFloat = 34
    var keeperBar: STKeeperBarSpec = .phone
    /// nil = 这一格不贴着条（手机就是 nil）
    var rail: STRailSpec? = nil
    /// 矮屏（契约 §6.3）
    var compactHeight: Bool = false
    /// 「字段收紧」：只收紧字段行 / 金额框 / 键盘上边距，不换键盘排法（题 140 第 2 条）。主线加，D3 之后；默认 false = 现在的样子。
    var compactFields: Bool = false
    /// 撑满两格时折痕（division）在这一格坐标里的框；其余 nil
    var crease: CGRect? = nil

    static let phone = STPaneMetrics()

    /// 顶上比手机常数挪了多少：手机 0、SE −34（状态栏区 20）、iPad 兼容窗口 +16。凡「从屏幕顶量」、又不在表里的数（出票 lead / 贴纸、引导第 2 步气泡）一律加它，别各算各的。
    /// 折叠屏的格（`kind != .phone`）恒 0：它们的顶由壳按格量（`topBar`），不是手机那一格的位移，这些数在折叠屏上一个不动。
    var topShift: CGFloat { kind == .phone ? statusBarHeight - ST.M.statusBarHeight : 0 }
}

struct STPaneKey: EnvironmentKey {
    static let defaultValue = STPaneMetrics.phone
}

extension EnvironmentValues {
    /// 这一格的度量。没人设就是手机的常数（契约 §6.1）。
    var stPane: STPaneMetrics {
        get { self[STPaneKey.self] }
        set { self[STPaneKey.self] = newValue }
    }
}

// MARK: - Duo 的常数表与工厂（给以后的壳用）

extension STPaneMetrics {
    /// Duo 一格里的常数。每个数旁边写 kit.css 行号。
    enum Duo {
        /// kit.css 1173 `.duo .dpane .chh { padding-top }`
        static let channelHeaderTop: CGFloat = 22
        /// kit.css 1174 `.duo .dpane .hdr { padding-top }`
        static let backHeaderTop: CGFloat = 10
        /// kit.css 1174 `.duo .dpane .hdr { height }`
        static let backHeaderHeight: CGFloat = 58
        /// kit.css 1175 `.duo .dpane .hdr .ttl { top }`
        static let backTitleTop: CGFloat = 25
        /// kit.css 1184 `.duo .dpane.bar .hdr .ttl { top }`（贴着条的格：标题顶是 20，不是 25）
        static let backTitleTopOnRail: CGFloat = 20
        /// kit.css 1176 `.duo .dpane .shophead { padding-top }`
        static let shopHeadTop: CGFloat = 18
        /// kit.css 1170–1171 `.duo .dpane .page / .page.full { padding-right }`
        static let pageTrailing: CGFloat = 12
        /// kit.css 1172 `.duo .dpane.lead .page { padding-right }`（掌柜格）
        static let keeperPageTrailing: CGFloat = 16
        /// kit.css 1177 `.duo .dpane .foot { height }`
        static let footHeight: CGFloat = 92
        /// kit.css 1180 `.duo .dpane .dock { bottom }`
        static let dockBottom: CGFloat = 24
        /// kit.css 1326 `.duo .dpane.obg .guide { margin-top }`
        static let guideTop: CGFloat = 20
        /// kit.css 1261 `.duo .dwin.l .dpane .page { padding: 0 16px 0 12px }`（竖条在 leading：分屏左）
        static let leadingRailPageLeading: CGFloat = 12, leadingRailPageTrailing: CGFloat = 16
        /// kit.css 1262（竖条在 leading 的格里的掌柜条：左 12 右 14）
        static let keeperBarOnLeadingRail = STKeeperBarSpec(height: 54, bottom: 24, leading: 12, trailing: 14)
        /// kit.css 1178 `.duo .dpane .aibar { left: 14; right: 12; bottom: 24; height: 54 }`
        static let keeperBar = STKeeperBarSpec(height: 54, bottom: 24, leading: 14, trailing: 12)
        /// kit.css 1179 `.duo .dpane.lead .aibar { right: 16 }`（掌柜格里的掌柜条）
        static let keeperBarInKeeperPane = STKeeperBarSpec(height: 54, bottom: 24, leading: 14, trailing: 16)
    }

    /// Duo 一格的度量。`kind` 只给 `.main` / `.keeper` / `.span`。
    /// - Parameter topBar: 这一格顶上系统横状态栏有多高 —— 外屏 / 内屏横着 / 分屏 = 0；
    ///   内屏竖着的上格 = 上安全区（实测 82，FACTS §6.3）。
    ///
    /// 规则（契约 §6.1）：
    /// - `topBar == 0`：页眉几样用 `Duo` 表（稿图 kit.css 1173–1176）；
    /// - `topBar > 0`：页眉顶 = 上安全区 + 手机上「页眉顶 − 状态栏」那一截，即手机的值 − 54 + topBar
    ///   （例：chh 60 − 54 + 82 = 88；kit.css 1219 `.duo.inp .dpane.top .chh { padding-top: 60px }` 是稿图里「状态栏 54」的画法，
    ///   实测上安全区 82 比稿图的 54 高，所以照契约这条算，不照 60）。
    /// - 标题顶（`topBar == 0`）：贴着条（`rail != nil`）取 20（kit.css 1184），否则 25（kit.css 1175）。
    ///   贴着条时标题还靠左 16、字号 22、字距 .06em（同一行 kit.css 1184）—— 那是 `STBackHeader` 怎么画的事（D3b），这里只给顶。
    /// - 竖栏：格里自己画 = `kind == .main && rail == nil`（内屏竖着的上格，kit.css 1220）；
    ///   画的时候带竖栏的右边距 62（kit.css 1221），不画就等于右边距。
    /// - 底钮离底：Duo 一律 24（kit.css 1180）。引导条离顶：`topBar == 0` ⇒ 20（kit.css 1326）；`topBar > 0` ⇒ 手机的值 − 54 + topBar（和页眉几样同一条规则）。
    /// - 竖条在 leading（分屏左，`rail?.edge == .leading`）：页左 12、页右 16（带竖栏的右边距跟着等于页右）、掌柜条左 12 右 14（kit.css 1261 / 1262）；
    ///   trailing 条与没有条的规则不变。
    static func duo(kind: STPaneKind, topBar: CGFloat, rail: STRailSpec?, compactHeight: Bool,
                    crease: CGRect? = nil) -> STPaneMetrics {
        let phone = STPaneMetrics.phone
        var m = STPaneMetrics()
        m.kind = kind
        m.statusBarHeight = topBar
        if topBar == 0 {
            m.channelHeaderTop = Duo.channelHeaderTop
            m.backHeaderTop = Duo.backHeaderTop
            m.backHeaderHeight = Duo.backHeaderHeight
            m.backTitleTop = rail != nil ? Duo.backTitleTopOnRail : Duo.backTitleTop
            m.shopHeadTop = Duo.shopHeadTop
        } else {
            let shift = topBar - phone.statusBarHeight          // 手机的值 − 54 + topBar
            m.channelHeaderTop = phone.channelHeaderTop + shift
            m.backHeaderTop = phone.backHeaderTop + shift
            m.backHeaderHeight = phone.backHeaderHeight + shift
            m.backTitleTop = phone.backTitleTop + shift
            m.shopHeadTop = phone.shopHeadTop + shift
        }
        m.pageLeading = ST.M.pageLeading
        m.pageTrailing = kind == .keeper ? Duo.keeperPageTrailing : Duo.pageTrailing
        m.drawsSpine = kind == .main && rail == nil
        m.pageTrailingWithSpine = m.drawsSpine ? ST.M.pageTrailingWithSpine : m.pageTrailing
        m.spineWidth = ST.M.spineWidth
        m.footHeight = Duo.footHeight
        m.dockBottom = Duo.dockBottom
        m.guideTop = topBar == 0 ? Duo.guideTop : phone.guideTop + (topBar - phone.statusBarHeight)
        m.keeperBar = kind == .keeper ? Duo.keeperBarInKeeperPane : Duo.keeperBar
        if rail?.edge == .leading {
            m.pageLeading = Duo.leadingRailPageLeading
            m.pageTrailing = Duo.leadingRailPageTrailing
            m.pageTrailingWithSpine = m.pageTrailing
            m.keeperBar = Duo.keeperBarOnLeadingRail
        }
        m.rail = rail
        m.compactHeight = compactHeight
        m.crease = crease
        return m
    }
}
