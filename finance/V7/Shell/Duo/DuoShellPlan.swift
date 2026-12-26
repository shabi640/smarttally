//
//  DuoShellPlan.swift
//  finance · V7 / Shell / Duo（iPhone Duo 适配 D4 · 壳的摆法表，契约 docs/v7/duo/CONTRACT.md §2.4、§4、§5、§6）
//
//  壳的每一层放在哪、露不露、能不能点、读屏藏不藏、往下传什么 `\.stPane`，全由这一个纯函数算：样子 + 读数 + 路由的事实 → 一份摆法表。
//  下一轮的 `DuoShell` 只是把这张表摆出来（契约 §5：一棵固定的树，样子只改每层的矩形、透明度、能不能点、读屏隐藏和往下传的度量）。
//  纯值、纯函数，不碰视图，不读环境，不读路由本身（路由的事实由 `DuoRouterFacts.read(_:)` 抄一份，单测直接造）。
//
//  坐标：一律是场景坐标（左上角原点，同 `DuoFrames`）。矩形怎么来见 `DuoFrames`；这里再加的几样：
//    · 条挨不挨 App 格：strip 挨；dual 只有竖条在右（`edge == .trailing`）才挨；stacked / plain 没有条。
//    · App 列 `appColumn`：挨着条时 = App 格 ∪ 条那一列（契约 §2.4 末条：App 栈摆的框连条），否则 = App 格。
//    · 补回的安全区 `insets(for:…)`：Duo 壳的画布忽略所有安全区（第 0 轮实测的 B 法：补回之后页面里 `.ignoresSafeArea(.container, edges: …)` 能扩回整格、
//      尊重安全区的视图缩进，和手机上页面根一样；第 0 轮 xcresult `v7-ai-w2-072341`），每一层按「框贴不贴场景上 / 下边、和键盘重不重叠」补上 / 下。
//    · 掌柜条的框、foot 的框、竖栏的框、条底四格的框、折痕线：见各个 static func 的注释。
//
//  2026-11-24 跟手机壳对齐的两处（`v7/duo-shell2`）：
//    · 「内容由 AI 生成」那行小字（`aiLabel`，几何照 `KeeperAILabel`）：一格只在掌柜频道根页摆；两格掌柜条在掌柜格底下、掌柜对话露着时一直摆；
//      摆字时条抬高 Duo 自己的 `aiBarLift`（12，稿图 233 / 234：条 y 588、字 647）、键盘起来时多让一点（`barLift(labeled:)` / `keyboardClearance(labeled:)`）；
//      条底下那块页底色（foot）的底边仍贴格底、跟着长高 12（92 → 104，`footMetrics`，只改 `barMetrics` 这一份），被它盖住的线离条上沿照旧 14。
//      （手机掌柜频道根页抬的是 `KeeperAILabel.barLift` 8，一字不动。）
//    · 横着撑满两格只在 App 格显示的就是引导那一页时（`spans` / `appShowsOnboardingPage`）；引导里压进来的页、告示 / 账本的根页不撑满，
//      掌柜对话仍收起（`keeperWithdrawn`）。竖着、一格不动。
//
//  2026-11-24 所有者答的两道选择题（`v7/duo-shell2`，都选建议项 A）：
//    · 122：横着撑满两格时，壳的弹层宿主和覆盖层只盖右半（折痕右缘到屏右、含条那一列，不跨折痕），度量换成右格那一份（`overlayMetrics` / `sheetMetrics`，
//      `kind == .main`、带条、没有折痕）；左半（屏幕左边到折痕右缘）另铺一层同色暗幕 `spanScrim`（只在弹层开在 App 格或有覆盖层时露，点它 = 点弹层暗幕）。
//    · 124：引导期间在两格上掌柜条说了问句 / 掌柜开了确认小票，路由记 `onboardingKeeperPeek`，这里（`peeksKeeper`）让引导页不撑满、掌柜对话露在左格、
//      掌柜条回到掌柜格底下、「掌柜」那一格亮；竖着同理（引导页在上格、掌柜对话在下格）。一格不受影响。
//
//  2026-12（折叠屏第 ③ 轮，主线 `RestoreDock` 接进折叠屏的壳）：账本打不开（`degraded`）时在掌柜条上面摆去处条（`restoreDock`，稿图 233 外屏 / 234 大屏）：
//    · 只摆在掌柜条所在的那一格：一格 = 那一格（App 根页和掌柜根页都摆，同手机「当前频道在根页」），两格 = 掌柜格（右格 / 上格没有，稿图 234 所有者点头「只在左格」）；
//    · 不在引导里、键盘没起来、条露着才摆（同手机 `RestoreDock.isShown`）；位置 = 条顶 − `dockGap`（14）为下沿，左右留白 = 那一格的页边距；
//    · 页面底下多留的那一截（`dockReserveApp` / `dockReserveKeeper`，各 61 或 0）由壳写进环境值 `stDockReserve`，`STPage` 与 `KeeperHome` 读。
//
//  2026-12-16（折叠屏第 ④ 轮，题 530 = A「每一格按自己的宽折行」）：每一层另给一个 `\.stNarrow`（`appNarrow` / `keeperNarrow` / `barNarrow` / `sheetNarrow` / `overlayNarrow`），
//  = 这一层所在那一格的宽 < 402（`STPaneNarrow`，格宽不含条那一列）；撑满两格时 App 那一层另给左右两半各自的（`spanNarrow`）。手机走的根上判据不动。
//
//  ⛔ 不给任何已有类型加 extension；小工具都是 `DuoShellPlan` 自己的 static func。
//  ⛔ Duo 族里任何一格的 `stPane.kind` 都不是 `.phone`（契约 §5 第 3 条）：waiting 也给 Duo 的度量。
//

import CoreGraphics
import SwiftUI

// MARK: - 路由的事实

/// 壳摆版式要知道的路由事实（纯值；DuoShell 从 AppRouter 抄，单测直接造）。
struct DuoRouterFacts: Equatable {
    var arrangement: STArrangement = .single
    /// 一格时 = router.channel（两格时壳不读它：契约 §3.2「这一拍预约了掌柜栈」时它会短暂读成 `.keeper`）。
    var channel: STChannel = .street
    var mainChannel: STChannel = .street
    var keeperLayerShown: Bool = false
    /// router.path(for: .keeper).isEmpty
    var keeperStackEmpty: Bool = true
    /// router.path(for: .street).isEmpty。横着撑满两格只在「App 格显示的就是引导那一页」时：引导页是街区栈的底，栈里压了页（进店页）就不是它了
    /// （契约 §6.5，2026-11-24 订正；`DuoShellPlan.appShowsOnboardingPage`）。只读路由，不改路由；手机（一格）的壳不读这份事实。
    var streetStackEmpty: Bool = true
    /// App 格显示的那一栈是空的（= 在频道根页）：一格 = `router.path(for: router.channel).isEmpty`（手机去处条的「当前频道在根页」，`RestoreDock.isShown`），
    /// 两格 = 同 `appChrome` 看的那一栈（`keeperLayerShown ? .keeper : mainChannel`）。只有一格时的去处条读它；25「另一条街」那种长得像根页的子页栈不空 ⇒ 不摆去处条（同手机）。
    var appStackEmpty: Bool = true
    /// App 格此刻显示的那一页摆不摆频道件（竖栏 / 掌柜条 / 条底四格），逐字同 `AppRouter.showsChannelChrome`，两格时换成 App 格显示的那一栈来算。
    var appChrome: Bool = true
    /// App 格显示的那一栈栈顶是 `.paywall`
    var appTopIsPaywall: Bool = false
    var onboarding: OnboardingStep? = nil
    /// router.sheet != nil || router.pendingSheet != nil
    var sheetActive: Bool = false
    /// 弹层在哪一格画。有 `sheet` ⇒ `router.sheetPane`；只有排队的那张 ⇒ 它的 `preferredPane`；都没有 ⇒ `router.sheetPane`（弹层滑下去那 0.22 秒还要知道它在哪一格画）。
    var sheetPane: STPaneRole = .main
    /// router.overlay != nil
    var overlayShown: Bool = false
    /// router.overlay 是引导气泡（`.coach`）。气泡只画气泡、不铺暗幕、不挡点击（`OverlayDestinations`），所以它不算「有覆盖层要压暗 / 要撑满」。
    /// 只在 `overlayShown` 为真时才可能为真；单测只给 `overlayShown` 时它是 false = 当成会压暗的覆盖层（出票 / 日结单 / 订上了）。
    var overlayIsCoach: Bool = false
    /// router.onboardingKeeperPeek：两格 + 引导开着，引导里掌柜条说了问句 / 掌柜开了确认小票，掌柜对话被请到左格（选择题 124 = A）。一格恒 false。
    var onboardingKeeperPeek: Bool = false

    /// 从真的路由抄一份。App 格显示的那一栈：一格 = `router.channel`；两格 = `keeperLayerShown ? .keeper : mainChannel`
    /// （⛔ 两格时不读 `router.channel`：契约 §3.2「这一拍预约了掌柜栈」时它会短暂读成 `.keeper`）。
    @MainActor
    static func read(_ router: AppRouter) -> DuoRouterFacts {
        let dual = router.arrangement == .dual
        let stack: STChannel = dual ? (router.keeperLayerShown ? .keeper : router.mainChannel) : router.channel
        let top = router.path(for: stack).last

        var facts = DuoRouterFacts()
        facts.arrangement = router.arrangement
        facts.channel = router.channel
        facts.mainChannel = router.mainChannel
        facts.keeperLayerShown = router.keeperLayerShown
        facts.keeperStackEmpty = router.path(for: .keeper).isEmpty
        facts.streetStackEmpty = router.path(for: .street).isEmpty
        facts.appStackEmpty = top == nil
        facts.onboarding = router.onboarding
        facts.overlayShown = router.overlay != nil
        if case .coach = router.overlay { facts.overlayIsCoach = true }
        facts.onboardingKeeperPeek = router.onboardingKeeperPeek
        facts.sheetActive = router.sheet != nil || router.pendingSheet != nil
        if router.sheet == nil, let pending = router.pendingSheet {
            facts.sheetPane = pending.preferredPane
        } else {
            facts.sheetPane = router.sheetPane
        }
        if let top, case .paywall = top { facts.appTopIsPaywall = true }
        if !dual {
            facts.appChrome = router.showsChannelChrome          // 逐字用路由的
        } else if let top {
            facts.appChrome = top.showsChannelChrome
        } else if stack == .street, let step = router.onboarding {
            facts.appChrome = step.showsShellChrome              // 和 `AppRouter.showsChannelChrome` 同一个规则，只是换成 `stack`
        } else {
            facts.appChrome = true
        }
        return facts
    }
}

// MARK: - 摆法表的输入 / 一层 / 整张表

struct DuoShellPlanInputs: Equatable {
    /// nil = 在等保留区域
    var posture: STPosture?
    /// `STLayoutModel.inputs`（含键盘的安全区，只交给 `DuoFrames`）
    var readings: STPostureInputs?
    /// 不含键盘的上安全区（壳自己读）
    var safeTop: CGFloat
    /// 不含键盘的下安全区（壳自己读；内屏横 / 外屏 / 竖实测 34）
    var bottomSafe: CGFloat
    /// `STKeyboard.shared.top`；nil = 没有键盘
    var keyboardTop: CGFloat? = nil
    /// 条那几层（掌柜条、foot、条下小字、竖栏四格）另跟的键盘顶：壳按弹簧跟着走的那一份（`DuoKeyboardFollower`，RULINGS G8-7；
    /// 壳每次都给，两格、一格（外屏、分屏）都一样）；nil = 不另跟、同 `keyboardTop`（测试默认）。
    /// 只换条那几层、不换各层的安全区（`insets` 照旧只读 `keyboardTop`）：安全区（掌柜对话、App 三栈的底）要和 `STKeyboard.height` 撑的会话流底部留白走同一条 easeOut ——
    /// 先试过的一版连安全区一起换成弹簧，稿图 179（键盘起来那张）连拍 8 次有 3 次掌柜对话停的滚动位置不一样（键盘起完那一下的「滚到底」被打断 / 吞掉），改前连拍 7 次都一样。
    var barKeyboard: DuoBarKeyboard? = nil
    /// 条那几层实际读的键盘顶。
    var barKeyboardTop: CGFloat? { barKeyboard.map(\.top) ?? keyboardTop }
    var router: DuoRouterFacts = DuoRouterFacts()
    /// App 栈上那一个 `STOpenSheets` 的 `anyOpen`
    var pageSheetsOpen: Bool = false
    /// 条底四格每格 68 / 76
    var english: Bool = false
    /// App 格此刻那一页往条上发了几颗方钮（下一轮由页面外框报上来；这一轮当输入）
    var appToolCount: Int = 0
    /// 账本库没打开（`LedgerStoreHealth.isDegraded`）：为真时在掌柜条上面摆去处条（`restoreDock`）。壳每次重算时读。
    var degraded: Bool = false
}

/// 条那几层另跟的键盘顶（包一层是为了分得清「不另跟」= 外面那个 nil 和「另跟、键盘没起」= `top == nil`）。
struct DuoBarKeyboard: Equatable {
    var top: CGFloat?
}

/// 一层的摆法。
struct DuoLayer: Equatable {
    /// 场景坐标
    var frame: CGRect
    /// opacity 1 / 0
    var visible: Bool
    /// allowsHitTesting
    var interactive: Bool
    /// false = accessibilityHidden(true)
    var accessible: Bool
    /// 补回这一层的上下安全区（左右恒 0）
    var insets: EdgeInsets

    /// frame `.zero`，四样都 false，insets 全 0。
    static let hidden = DuoLayer(frame: .zero, visible: false, interactive: false, accessible: false, insets: EdgeInsets())
}

struct DuoShellPlan: Equatable {
    /// posture 或 readings 是 nil：只铺页底色，下面每一层都是 `.hidden`
    var waiting: Bool
    /// 只有 `.street` / `.board` / `.ledger` 三个键
    var appStacks: [STChannel: DuoLayer]
    /// 掌柜对话（KeeperHome）
    var keeperHome: DuoLayer
    /// 掌柜栈（透明根的 NavigationStack）
    var keeperLayer: DuoLayer
    var keeperBar: DuoLayer
    /// 掌柜条底下那块页底色（STKeeperFoot）
    var foot: DuoLayer
    /// 格里自己画的竖栏（plain、竖着的上格）
    var spine: DuoLayer
    /// 条底四格
    var railTabs: DuoLayer
    /// 只有「竖条在左的两格」用：条那一列另铺的暗幕
    var railScrim: DuoLayer
    /// 横着撑满两格时：左半（屏幕左边到折痕右缘；竖条在左时从条的内边起，条那一列由 `railScrim` 管）另铺的暗幕。
    /// 壳的弹层和覆盖层撑满时只盖右半（选择题 122 = A），左半靠它压暗 —— 颜色同弹层宿主 / 出票的暗幕（`ST.Color.scrim`）。
    /// 只在撑满、而且（弹层开在 App 格 或 有会压暗的覆盖层）时 `visible`；`interactive` 同 `visible`（点它 = 点弹层暗幕：弹层开着就关；只有覆盖层时只挡点按），读屏藏掉。
    /// 别的样子 / 不撑满时恒为 `.hidden`。
    var spanScrim: DuoLayer = .hidden
    /// 折痕正中那条 2pt 的线
    var crease: DuoLayer
    /// 壳的弹层宿主
    var sheet: DuoLayer
    /// 覆盖层（出票 / 日结单 / 订上了 / 引导气泡）
    var overlay: DuoLayer
    /// App 栈、掌柜层用
    var appMetrics: STPaneMetrics
    /// 覆盖层用。默认（`blank`）和 `appMetrics` 一样；横着撑满两格时换成右格那一份（`kind == .main`、带条、没有折痕，和不撑满时 App 格的度量同一个算法），
    /// 别让日结单 / 出票读到 `.span`（它们只盖右半，选择题 122 = A）。
    var overlayMetrics: STPaneMetrics
    /// KeeperHome 用
    var keeperMetrics: STPaneMetrics
    /// 掌柜条、foot 用
    var barMetrics: STPaneMetrics
    /// 壳的弹层宿主用
    var sheetMetrics: STPaneMetrics
    /// 条底四格 / 竖栏亮哪一格
    var tabsActive: STChannel
    /// 条底四格（横着）/ 竖栏（竖着，第 ⑤ 轮起）「掌柜」那一格也亮；两种样子同一条规矩：没有引导，或引导里掌柜被请出来
    var keeperLit: Bool
    /// 点「掌柜」= 让掌柜条拿焦点（否则 = 照手机 `go(.keeper)`）
    var keeperTabFocuses: Bool
    /// 横着撑满两格（订阅页 / 引导）
    var spanned: Bool
    /// 竖着 App 格撑满整块屏
    var expanded: Bool
    /// 条那一列的框（`DuoFrames.rail`；没有条 = nil）。字段是这一轮多加的：壳摆条那一列的东西、单测核条，都要它。
    var railFrame: CGRect? = nil
    /// 掌柜条正下方那行小字「内容由 AI 生成」（`KeeperAILabel` 的 Duo 版，所有者 2026-11-24 定：所有地区都加）。不摆 = `.hidden`（框 `.zero`、四样都 false）。
    /// 什么时候摆见 `single` / `dual` / `stacked` 里的 `labeled`：条一摆字，条的框就比平时抬高 `KeeperAILabel.barLift`（键盘起来时再多让一点）。
    var aiLabel: DuoLayer = .hidden
    /// 竖栏名字的英文收紧一档（题 605 = A，所有者 2026-12-20「都按建议」）：只有竖着（`stacked` 上格的竖栏）为真；
    /// 一格（plain）、两格、外屏都是 false ⇒ 竖栏照手机原值。壳传给 `STSpine(tightEnglish:)`。
    var spineTightEnglish: Bool = false
    /// 横着两格时掌柜对话收起了（撑满两格，或新手引导开着 —— 掌柜还没出场）；别的样子恒 false。
    /// 壳用它判「掌柜回来了」那一刻（引导走完 / 订阅页关掉）：左格从左边滑进来（契约 §6.5）。
    var keeperWithdrawn: Bool = false
    /// 账本打不开时钉在掌柜条上面的去处条（`RestoreDock` 的 Duo 版，稿图 233 / 234）。不摆 = `.hidden`。
    /// 框 = 掌柜条所在那一格的「格顶到去处条下沿」（下沿 = 条顶 − `dockGap`），左右留白 = 条那一格的页边距（`pageLeading` / `pageTrailingWithSpine`）：
    /// 去处条贴着框的底边摆（英文折成两行就往上长、下沿不动）。只摆在「掌柜条所在的那一格」：一格 = 那一格，两格 = 掌柜格（右格 / 上格是空账的街区，没有这一条，稿图 234）。
    var restoreDock: DuoLayer = .hidden
    /// 去处条出着时 App 格的根页底下多留多少（`RestoreDock.reserve`，61；写进环境值 `stDockReserve`，`STPage` 读）：一格 = 61，两格 = 0（App 格没有这一条）。
    var dockReserveApp: CGFloat = 0
    /// 同上，掌柜对话（`KeeperHome`）：条在掌柜那一格时 = 61（一格、两格都是），不摆 = 0。
    var dockReserveKeeper: CGFloat = 0

    // 题 530 = A：各层往下传的 `\.stNarrow` = 这一层所在那一格的宽 < 402（`STPaneNarrow.isNarrow`；格宽不含条那一列）。
    // 实测格宽（FACTS §6）：外屏 / 分屏一格 382 / 371.5、内屏横着右格 371.5 ⇒ 窄；内屏横着左格 455.5、竖着 669 ⇒ 不窄。等保留区域时都是 false（同根上的判据）。
    /// App 三栈、掌柜层、竖栏用。撑满两格时 = 右半那一格的（左半另由 `spanNarrow` 给）。
    var appNarrow: Bool = false
    /// 掌柜对话用（一格 = 那一格、两格 = 掌柜格）。
    var keeperNarrow: Bool = false
    /// 掌柜条、foot 用（条所在的那一格）。
    var barNarrow: Bool = false
    /// 壳的弹层宿主用（弹层所在的那一格；竖着盖整块屏 = 整块屏的宽）。
    var sheetNarrow: Bool = false
    /// 覆盖层用（同上）。
    var overlayNarrow: Bool = false
    /// 撑满两格时左右两半各自的判据（左半 = 折痕左边那一格、右半 = 折痕右边到条的内边）；没撑满 = nil。只给 App 三栈和掌柜层（撑满的页在那里）。
    var spanNarrow: STSpanNarrow? = nil
}

// MARK: - 算

extension DuoShellPlan {

    /// 取值 12：键盘起来时掌柜条的底边 = 键盘顶 − 12。稿图 179 的 kit.css（`.duo.kbd .dpane.lead .aibar { bottom: 264px }`）减键盘（`.duo .dkb` 高 252）= 12；
    /// 条底四格的底边不留这 12（契约 §2.1 定论：四格底边 = 键盘顶）。
    static let keyboardGap: CGFloat = 12

    /// 折痕线的宽（kit.css `.duo.inl .dpane.lead::after` 的 2px；实测折痕 40 宽，线画在正中 = 合页那一条）。
    static let creaseLineWidth: CGFloat = 2

    /// 去处条的下沿离掌柜条上沿多远：14（稿图 233：去处条 521–574、条 588；kit.css 1642 / 1644：去处条离格底 92 / 104，条离底 24 / 36 + 条高 54 + 14）。手机是 16（`RestoreDock.aboveBar`）。
    static let dockGap: CGFloat = 14

    /// 条摆字（`labeled`）时比平时抬高多少：12（所有者点了头、「照设计的办」，`docs/v7/ai/RULINGS.md` 第 168 条：稿图 148 / 154–162 / 165 / 179–183 / 231–234，kit.css 1563 `.duo .dpane .aibar.ai { bottom: 36px }`，
    /// Duo 一格里条平时离底 24，摆字抬 12 = 36）。手机掌柜频道根页读的是另一个常数 `KeeperAILabel.barLift`（8），那一个一字不动。
    static let aiBarLift: CGFloat = 12

    /// 折叠屏上键盘起落时，条那几层（掌柜条、foot、条下小字、竖栏四格）跟键盘顶走的动画（两格：内屏横 / 竖；一格：外屏、分屏）：
    /// 临界阻尼弹簧，response 0.21 s（ω ≈ 30 rad/s），终点和原来一样（只换了路上怎么走）。2026-12-21 总控判定：手机上没有这个滞后 ⇒ 当毛病修（RULINGS G8-7）。
    /// 病根（逐帧实录，内屏竖 / 横、外屏各 3 趟）：手机的条吃 SwiftUI 自己的键盘安全区，和键盘同一条曲线、同一刻起步（17 Pro 录屏：条和键盘顶的间距一路都在 115 px 上下）；
    /// Duo 的画布四边忽略安全区、条的位置由键盘顶算，原来跟着 `STKeyboard` 那一份 easeOut（通知给的时长）走，约 0.4 s 才到；
    /// 系统键盘本身是临界阻尼弹簧 ω ≈ 23（Duo 和手机录屏拟合都在 22.5–24），起步还比条早 20–30 ms ⇒ 升起时键盘追上、把条整条盖住（竖 0.22–0.30 s、横 0.26–0.27 s、外屏 0.27–0.29 s）。
    /// 取比键盘快一点的 ω ≈ 30：把晚起步的 20–30 ms 追回来；收起时条起步晚、键盘先走，快一点也不会钻到键盘后面。
    static let keyboardFollowSpring = Spring(response: 0.21, dampingRatio: 1)

    private static let appChannels: [STChannel] = [.street, .board, .ledger]

    /// 「App 格撑满」的判据（D7a 的 MockupScreensDuoTests.fillsAppPane 以后改成调它）：横着 = spanned，竖着 = expanded，一格 = false。
    static func fillsAppPane(posture: STPosture?, router: DuoRouterFacts, pageSheetsOpen: Bool) -> Bool {
        switch posture {
        case .dual?: return spans(router)
        case .stacked?: return expands(router, pageSheetsOpen: pageSheetsOpen)
        default: return false
        }
    }

    /// 横着撑满两格：App 格此刻显示的就是引导那一页，或 App 格顶上是订阅页（契约 §6.5；2026-11-24 订正：原来是「引导开着就撑满」，
    /// 引导里压进来的进店页、换到告示 / 账本频道的根页也会摊满整块屏、横跨折痕，所有者选了建议 A：只有引导页本身撑满）。
    static func spans(_ router: DuoRouterFacts) -> Bool {
        appShowsOnboardingPage(router) || router.appTopIsPaywall
    }

    /// App 格此刻显示的就是引导那一页：引导开着、App 格在街区频道、街区栈是空的（引导页是街区栈的底，`DuoChannelRoot`）、掌柜层没开、
    /// 掌柜对话没被请到左格（`peeksKeeper`，选择题 124 = A：请来时引导页回到右格宽、不撑满）。
    /// 一格（手机、外屏、分屏）的壳不读它：`spans` 只在 `posture == .dual` 时才被问到。
    static func appShowsOnboardingPage(_ router: DuoRouterFacts) -> Bool {
        router.onboarding != nil && router.mainChannel == .street && router.streetStackEmpty && !router.keeperLayerShown
            && !peeksKeeper(router)
    }

    /// 引导期间掌柜对话被请到左格看答案（选择题 124 = A）：路由的 `onboardingKeeperPeek`（只有两格会写）且引导还开着。
    /// 为真时：不撑满（横着 `appShowsOnboardingPage` 为假、竖着 `expands` 不因引导而真）、掌柜对话露在左格（`keeperWithdrawn` 假）、
    /// 掌柜条回到掌柜格底下（`barInApp` 假）、「掌柜」那一格也亮（`keeperLit`）。
    static func peeksKeeper(_ router: DuoRouterFacts) -> Bool {
        router.onboarding != nil && router.onboardingKeeperPeek
    }

    /// 竖着 App 格撑满整块屏（契约 §4 stacked 一行、§6.5、G1-10）：引导（掌柜对话没被请来看答案时）、订阅页、有覆盖层（引导气泡不算）、
    /// 壳的弹层开在 App 格、页面自带的弹层宿主开着。`.keeperConfirm`（`sheetPane == .keeper`）不撑。
    /// 引导气泡（`.coach`）只画气泡、不铺暗幕：引导里它一直在（第 2 步），算进去的话「请来看答案」永远撑不回上下两格。
    static func expands(_ router: DuoRouterFacts, pageSheetsOpen: Bool) -> Bool {
        (router.onboarding != nil && !peeksKeeper(router)) || router.appTopIsPaywall || (router.overlayShown && !router.overlayIsCoach)
            || (router.sheetActive && router.sheetPane == .main) || pageSheetsOpen
    }

    /// 横着撑满两格时，左半（屏幕左边到折痕右缘）要不要另铺暗幕：撑满，而且（壳的弹层开在 App 格，或有会压暗的覆盖层 —— 引导气泡不算）。
    /// 掌柜格里的 `.keeperConfirm` 不算（它本来就只盖掌柜格，G3-3）。
    static func dimsSpanLeft(_ router: DuoRouterFacts, spanned: Bool) -> Bool {
        spanned && ((router.sheetActive && router.sheetPane == .main) || (router.overlayShown && !router.overlayIsCoach))
    }

    // MARK: 共用的小算法（单测可以单独调）

    /// 条的规格（只给挨着条的 App 格）：toolsTop 加上设计层的间距。
    static func railSpec(for rail: DuoRail) -> STRailSpec {
        STRailSpec(edge: rail.edge, width: rail.frame.width, toolsTop: rail.toolsTop + STRailSpec.toolsSpacing)
    }

    /// 补回这一层的上 / 下安全区：上 = 框贴场景顶才补 `safeTop`；下 = 框贴场景底才补 `bottomSafe`；
    /// `keyboard == true` 且有键盘、框的底边在键盘顶下面 ⇒ 下 = `max(下, 框底 − 键盘顶)`（键盘那一截也当下安全区补）。
    /// ⚠️ 这一份只有**不在导航栈里**的层（掌柜对话、弹层、覆盖层……）吃得到：`DuoPlace` 用 `safeAreaPadding` 补。导航栈里的页（App 三栈、掌柜层）背后是 UIKit 的导航控制器，
    /// 上下、左右、键盘都拿 UIKit 的真安全区 / 键盘区，补的进不去（第 2 轮 `DuoShellHostTests.restInsetOfEachPageIsMeasured` 量的），所以那几层的 `insets` 对它们不起作用。
    /// 左右恒 0（水平方向壳已经接管）。
    static func insets(for frame: CGRect, keyboard: Bool, safeTop: CGFloat, bottomSafe: CGFloat,
                       sceneHeight: CGFloat, keyboardTop: CGFloat?) -> EdgeInsets {
        let tol = STPostureRules.edgeTolerance
        let top: CGFloat = frame.minY <= tol ? safeTop : 0
        var bottom: CGFloat = frame.maxY >= sceneHeight - tol ? bottomSafe : 0
        if keyboard, let keyboardTop, frame.maxY > keyboardTop {
            bottom = max(bottom, frame.maxY - keyboardTop)
        }
        return EdgeInsets(top: top, leading: 0, bottom: bottom, trailing: 0)
    }

    /// 条摆字（`labeled`）时比平时抬高多少：`aiBarLift`（12，给条下面那行小字腾地方；手机掌柜频道根页抬的是 `KeeperAILabel.barLift` 8，Duo 自己用 12）；不摆 0。
    static func barLift(labeled: Bool) -> CGFloat {
        labeled ? aiBarLift : 0
    }

    /// 键盘起来时条的底边离键盘顶多远：不摆字 = `keyboardGap`（12）；摆字 = max(12 + 抬高, 条的硬影 + 字的行盒高) = max(24, 21) = 24（稿图 179：条离键盘 24），
    /// 这样字的行盒（顶贴在硬影下沿）底边不压进键盘：条底边 = 键盘顶 − 离开量，字的行盒底 = 条底边 + 硬影 + 行盒高 ≤ 键盘顶。
    static func keyboardClearance(labeled: Bool) -> CGFloat {
        guard labeled else { return keyboardGap }
        return max(keyboardGap + aiBarLift, KeeperAILabel.barShadow + KeeperAILabel.type.lineBox)
    }

    /// 条底下那块页底色用的度量：摆字时条抬高了 `aiBarLift`，页底色也跟着长高同样的数（Duo 92 → 104；设计 §23「foot 跟着长高」，kit.css 1572 `.duo .dpane .foot.ai { height: 104px }`），
    /// 这样被它盖住的那条线离条的上沿照旧 14。只用在 `barMetrics`（`DuoFootSlot` / `DuoKeeperBarSlot` 读的那一份）：`appMetrics` / `keeperMetrics` 不动，
    /// 页底边距（`STPage`）、`KeeperHome` 读的不受影响。不摆字 = 原样。
    static func footMetrics(_ m: STPaneMetrics, labeled: Bool) -> STPaneMetrics {
        guard labeled else { return m }
        var grown = m
        grown.footHeight += aiBarLift
        return grown
    }

    /// 掌柜条的框：`rest = 格底 − 条离底 − 抬高`；有键盘时 `bottom = min(rest, 键盘顶 − keyboardClearance)`；
    /// 框 = (格左 + 条左边距, bottom − 条高, 格宽 − 左右边距, 条高)。`labeled` 不给 = 不摆字，和以前一个数不差。
    static func barFrame(pane: CGRect, spec: STKeeperBarSpec, keyboardTop: CGFloat?, labeled: Bool = false) -> CGRect {
        let rest = pane.maxY - spec.bottom - barLift(labeled: labeled)
        let bottom = keyboardTop.map { min(rest, $0 - keyboardClearance(labeled: labeled)) } ?? rest
        return CGRect(x: pane.minX + spec.leading, y: bottom - spec.height,
                      width: pane.width - spec.leading - spec.trailing, height: spec.height)
    }

    /// 去处条那一层：框 = `pane` 顶到（条顶 − `dockGap`），横向 = 条那一格的页边距（`m.pageLeading` / `m.pageTrailingWithSpine`；
    /// 外屏 16 / 12、掌柜格 16 / 16、分屏左 12 / 16 —— kit.css 1642–1647 `.godock { left / right }`）。摆在掌柜条所在那一格（`pane`）里。
    static func restoreDockLayer(pane: CGRect, bar: CGRect, metrics m: STPaneMetrics) -> DuoLayer {
        let bottom = bar.minY - dockGap
        let frame = CGRect(x: pane.minX + m.pageLeading, y: pane.minY,
                           width: max(0, pane.width - m.pageLeading - m.pageTrailingWithSpine), height: max(0, bottom - pane.minY))
        return layer(frame, visible: true)
    }

    /// foot 的框：顶 = 条顶 − (footHeight − 条离底 − 条高)，即 foot 的底边 = 条的底边 + 条离底（摆字时条离底 = 24 + 抬高）。
    /// 摆字时调用方给的 `metrics` 是 `footMetrics`（footHeight 长高 `aiBarLift`）：Duo 不摆字 92 − 24 − 54 = 14；摆字 104 − 36 − 54 = 14（被盖住的线离条上沿照旧 14），
    /// 没键盘时 foot 顶 = 格底 − 92（摆字 − 104），底边仍在格底，条底下不露出滚上来的内容；键盘起来时跟着条上去，foot 的底边仍在键盘顶下面
    /// （不摆字：键盘顶 − 12 + 24；摆字：键盘顶 − 24 + 36），盖得住。
    static func footFrame(bar: CGRect, pane: CGRect, metrics: STPaneMetrics, labeled: Bool = false) -> CGRect {
        let spec = metrics.keeperBar
        let below = spec.bottom + barLift(labeled: labeled)
        return CGRect(x: pane.minX, y: bar.minY - (metrics.footHeight - below - spec.height),
                      width: pane.width, height: metrics.footHeight)
    }

    /// 「内容由 AI 生成」那一行的框：行盒（`KeeperAILabel.type.lineBox`）顶贴在条的硬影下沿（条底 + `KeeperAILabel.barShadow`），
    /// 横向 = 条那一段（字在这一段里居中、后面只垫字那一小块页底色，见 `DuoAILabel`）。几何同手机 `KeeperAILabel.bottomPadding` 那一段。
    static func aiLabelFrame(bar: CGRect) -> CGRect {
        CGRect(x: bar.minX, y: bar.maxY + KeeperAILabel.barShadow, width: bar.width, height: KeeperAILabel.type.lineBox)
    }

    /// 竖栏的框（plain、竖着的 App 格；手机 `StreetShell.chrome` 的写法）：贴 App 格右边，从状态栏高往下到 foot 顶。
    static func spineFrame(app: CGRect, metrics: STPaneMetrics) -> CGRect {
        let top = app.minY + metrics.statusBarHeight
        return CGRect(x: app.maxX - metrics.spineWidth, y: top, width: metrics.spineWidth,
                      height: max(0, app.maxY - metrics.footHeight - top))
    }

    /// 条底四格的框：宽 48、高 4 格（272 / 304）、中线对条那一列的中线；底边 = 键盘顶（没键盘 = 场景高 − 下安全区），不留空（契约 §2.1 定论）。
    static func tabsFrame(rail: DuoRail, english: Bool, keyboardTop: CGFloat?, bottomSafe: CGFloat, sceneHeight: CGFloat) -> CGRect {
        let height = 4 * STRailTabs.cellHeight(english: english)
        let bottom = keyboardTop ?? (sceneHeight - bottomSafe)
        return CGRect(x: rail.frame.midX - STRailTabs.width / 2, y: bottom - height, width: STRailTabs.width, height: height)
    }

    /// 条底四格的顶边至少要在哪儿才放得下：没有方钮 = 条上方钮的起点（D1 的原数，不含 14）；
    /// n 颗钮 = 起点（含 14）+ n × 44 + (n − 1) × 8 + 8（最后一颗钮和四格之间再空一个间隔）。
    static func tabsNeed(rail: DuoRail, spec: STRailSpec?, toolCount n: Int) -> CGFloat {
        guard n > 0, let spec else { return rail.toolsTop }
        return spec.toolsTop + CGFloat(n) * STRailSpec.toolSize + CGFloat(n - 1) * STRailSpec.toolGap + STRailSpec.toolGap
    }

    /// 折痕线（横着两格）：折痕正中一条竖线，全高。
    static func creaseLineVertical(_ crease: CGRect, sceneHeight: CGFloat) -> CGRect {
        CGRect(x: crease.midX - creaseLineWidth / 2, y: 0, width: creaseLineWidth, height: sceneHeight)
    }

    /// 折痕线（竖着两格）：折痕正中一条横线，全宽。
    static func creaseLineHorizontal(_ crease: CGRect, sceneWidth: CGFloat) -> CGRect {
        CGRect(x: 0, y: crease.midY - creaseLineWidth / 2, width: sceneWidth, height: creaseLineWidth)
    }

    /// 一层：`interactive` / `accessible` 不给就等于 `visible`。
    private static func layer(_ frame: CGRect, visible: Bool, interactive: Bool? = nil, accessible: Bool? = nil,
                              insets: EdgeInsets = EdgeInsets()) -> DuoLayer {
        DuoLayer(frame: frame, visible: visible, interactive: interactive ?? visible, accessible: accessible ?? visible, insets: insets)
    }

    private static func blank(metrics m: STPaneMetrics, waiting: Bool, active: STChannel) -> DuoShellPlan {
        var stacks: [STChannel: DuoLayer] = [:]
        for ch in appChannels { stacks[ch] = .hidden }
        return DuoShellPlan(waiting: waiting, appStacks: stacks, keeperHome: .hidden, keeperLayer: .hidden, keeperBar: .hidden,
                            foot: .hidden, spine: .hidden, railTabs: .hidden, railScrim: .hidden, crease: .hidden,
                            sheet: .hidden, overlay: .hidden,
                            appMetrics: m, overlayMetrics: m, keeperMetrics: m, barMetrics: m, sheetMetrics: m,
                            tabsActive: active, keeperLit: false, keeperTabFocuses: false, spanned: false, expanded: false)
    }

    /// 横着两格里 App 格那一份度量：`spanned == false` = 平时的右格（`kind == .main`、带条、没有折痕）；`true` = 撑满两格（`kind == .span`，`crease` 是折痕在这一格坐标里的框）。
    /// 竖条在左时（条不挨 App 格，`spec == nil`）工厂按 `rail == nil` 会判成「格里自己画竖栏」，契约 §6.4：两格里格里不画竖栏，所以在工厂之后改回来。
    private static func dualAppMetrics(spec: STRailSpec?, spanned: Bool, crease: CGRect, footHeight: CGFloat) -> STPaneMetrics {
        var m = STPaneMetrics.duo(kind: spanned ? .span : .main, topBar: 0, rail: spec, compactHeight: true, crease: spanned ? crease : nil)
        m.footHeight = footHeight
        if spec == nil {
            // 两格里 App 格不挨条（竖条在左，实测没出现过；或根本没有竖条）：根页右边就白留 46（`pageTrailingWithSpine`）。
            m.drawsSpine = false
            m.pageTrailingWithSpine = m.pageTrailing
        }
        return m
    }

    // MARK: 总入口

    static func make(_ i: DuoShellPlanInputs) -> DuoShellPlan {
        guard let posture = i.posture, let readings = i.readings else {
            // 等保留区域：只铺页底色；度量给 Duo 的（Duo 族里任何一格都不许是 `.phone`）。
            let m = STPaneMetrics.duo(kind: .main, topBar: i.safeTop, rail: nil, compactHeight: true)
            return blank(metrics: m, waiting: true, active: i.router.mainChannel)
        }
        let wantsSpan = posture == .dual && spans(i.router)
        let frames = DuoFrames.make(posture: posture, inputs: readings, span: wantsSpan)
        // `STPostureTracker` 保证两格的样子在这条读数上成立；万一不成立（`DuoFrames` 退回按读数判的样子）就按一格排，不崩。
        let twoPane = frames.keeper != nil && frames.crease != nil
        if twoPane, let keeper = frames.keeper, let crease = frames.crease {
            switch posture {
            case .dual: return dual(i, readings, frames, keeper: keeper, crease: crease)
            case .stacked: return stacked(i, readings, frames, keeper: keeper, crease: crease)
            default: break
            }
        }
        return single(i, readings, frames)
    }

    // MARK: 一格（strip 一格带条 / plain 兜底）

    private static func single(_ i: DuoShellPlanInputs, _ r: STPostureInputs, _ f: DuoFrames) -> DuoShellPlan {
        let router = i.router
        let h = r.size.height
        let rail = f.rail                                          // strip 有、plain 没有
        let spec = rail.map { railSpec(for: $0) }
        let appColumn = rail.map { f.main.union($0.frame) } ?? f.main
        let appMetrics = STPaneMetrics.duo(kind: .main, topBar: rail == nil ? i.safeTop : 0, rail: spec, compactHeight: true)
        var p = blank(metrics: appMetrics, waiting: false, active: router.channel)

        let appInsets = insets(for: appColumn, keyboard: true, safeTop: i.safeTop, bottomSafe: i.bottomSafe,
                               sceneHeight: h, keyboardTop: i.keyboardTop)
        for ch in appChannels {
            p.appStacks[ch] = layer(appColumn, visible: router.channel == ch, insets: appInsets)
        }
        let inKeeper = router.channel == .keeper
        p.keeperHome = layer(appColumn, visible: inKeeper,
                             interactive: inKeeper && router.keeperStackEmpty, accessible: inKeeper && router.keeperStackEmpty,
                             insets: appInsets)
        p.keeperLayer = layer(appColumn, visible: inKeeper,
                              interactive: inKeeper && !router.keeperStackEmpty, accessible: inKeeper && !router.keeperStackEmpty,
                              insets: appInsets)

        // 「内容由 AI 生成」：照手机，只在掌柜频道的根页摆（= `KeeperAILabel.isShown`：`channel == .keeper` 且掌柜栈空）；条不露时不摆。
        let labeled = router.channel == .keeper && router.keeperStackEmpty && router.appChrome
        let bar = barFrame(pane: f.main, spec: appMetrics.keeperBar, keyboardTop: i.barKeyboardTop, labeled: labeled)
        let barWithFoot = footMetrics(appMetrics, labeled: labeled)          // 摆字时页底色跟着条长高 12（92 → 104）；只有条和 foot 读这一份
        p.barMetrics = barWithFoot
        p.keeperBar = layer(bar, visible: router.appChrome)
        p.foot = layer(footFrame(bar: bar, pane: f.main, metrics: barWithFoot, labeled: labeled), visible: router.appChrome)
        if labeled { p.aiLabel = layer(aiLabelFrame(bar: bar), visible: true, interactive: false) }
        // 账本打不开时的去处条：同手机 `RestoreDock.isShown`（降级 + 当前频道在根页 + 不在引导里 + 键盘没起来；街区 / 告示 / 账本 / 掌柜四个根页都摆），摆在条上面 14。
        if i.degraded && router.onboarding == nil && router.appChrome && router.appStackEmpty && i.keyboardTop == nil {
            p.restoreDock = restoreDockLayer(pane: f.main, bar: bar, metrics: appMetrics)
            p.dockReserveApp = RestoreDock.reserve
            p.dockReserveKeeper = RestoreDock.reserve
        }

        if rail == nil {
            p.spine = layer(spineFrame(app: appColumn, metrics: appMetrics), visible: router.appChrome)
        }
        if let rail {
            let frame = tabsFrame(rail: rail, english: i.english, keyboardTop: i.barKeyboardTop, bottomSafe: i.bottomSafe, sceneHeight: h)
            let fits = frame.minY >= tabsNeed(rail: rail, spec: spec, toolCount: i.appToolCount)
            p.railTabs = layer(frame, visible: router.appChrome && fits)
        }
        p.sheet = layer(appColumn, visible: true)
        p.overlay = layer(appColumn, visible: true)
        p.railFrame = rail?.frame
        // 题 530：一格里所有层都在同一格（`f.main`，不含条那一列）。
        let narrow = STPaneNarrow.isNarrow(paneWidth: f.main.width)
        p.appNarrow = narrow
        p.keeperNarrow = narrow
        p.barNarrow = narrow
        p.sheetNarrow = narrow
        p.overlayNarrow = narrow
        return p
    }

    // MARK: dual（内屏横着两格）

    private static func dual(_ i: DuoShellPlanInputs, _ r: STPostureInputs, _ f: DuoFrames,
                             keeper: CGRect, crease: CGRect) -> DuoShellPlan {
        let router = i.router
        let w = r.size.width, h = r.size.height
        let spanned = f.spanned
        let attached: DuoRail? = f.rail?.edge == .trailing ? f.rail : nil          // 竖条在左时条不挨 App 格
        let spec = attached.map { railSpec(for: $0) }
        let appColumn = attached.map { f.main.union($0.frame) } ?? f.main
        // 引导期间掌柜对话被请到左格看答案（选择题 124 = A）：不撑满、掌柜对话露着、掌柜条回到掌柜格底下、「掌柜」也亮。
        let peek = peeksKeeper(router)
        // 引导期间掌柜条的位置（G3-10；2026-11-24 订正，引导里不再一律撑满）：这一步摆频道件（第 2、3 步），而且 App 格此刻显示的是频道根页
        // （`appChrome`：引导页本身、告示 / 账本的根页都算，进店页那种子页不算）⇒ 掌柜条在 App 格底下；否则不露。掌柜对话被请来时条回到掌柜格底下。
        let barInApp = router.onboarding?.showsShellChrome == true && router.appChrome && !peek
        // 掌柜对话收起：撑满两格，或引导开着（掌柜还没出场，左格只铺页底色）；引导里被请来看答案时露着。
        let keeperWithdrawn = spanned || (router.onboarding != nil && !peek)

        let appMetrics = dualAppMetrics(spec: spec, spanned: spanned, crease: crease.offsetBy(dx: -appColumn.minX, dy: -appColumn.minY),
                                        footHeight: barInApp ? STPaneMetrics.Duo.footHeight : i.bottomSafe)
        // 撑满时壳的弹层 / 覆盖层只盖右半（选择题 122 = A）：度量换成右格那一份 —— 同不撑满时 App 格的算法，`kind == .main`、带条、没有折痕、
        // 底边距 = 不含键盘的下安全区（右半没有掌柜条）。不撑满时和 `appMetrics` 是同一份，一个数都不变。
        let rightMetrics = spanned ? dualAppMetrics(spec: spec, spanned: false, crease: .zero, footHeight: i.bottomSafe) : appMetrics
        let keeperMetrics = STPaneMetrics.duo(kind: .keeper, topBar: 0, rail: nil, compactHeight: true)
        let barMetrics = barInApp ? appMetrics : keeperMetrics
        let sheetMetrics = spanned ? rightMetrics : ((router.sheetPane == .keeper) ? keeperMetrics : appMetrics)

        var p = blank(metrics: appMetrics, waiting: false, active: router.mainChannel)
        p.overlayMetrics = rightMetrics
        p.keeperMetrics = keeperMetrics
        p.barMetrics = barMetrics
        p.sheetMetrics = sheetMetrics
        p.spanned = spanned
        p.keeperWithdrawn = keeperWithdrawn
        p.keeperLit = router.onboarding == nil || peek
        p.keeperTabFocuses = true

        let appInsets = insets(for: appColumn, keyboard: true, safeTop: i.safeTop, bottomSafe: i.bottomSafe,
                               sceneHeight: h, keyboardTop: i.keyboardTop)
        let keeperInsets = insets(for: keeper, keyboard: true, safeTop: i.safeTop, bottomSafe: i.bottomSafe,
                                  sceneHeight: h, keyboardTop: i.keyboardTop)
        let appUsable = !router.keeperLayerShown
        for ch in appChannels {
            let on = ch == router.mainChannel
            p.appStacks[ch] = layer(appColumn, visible: on, interactive: on && appUsable, accessible: on && appUsable, insets: appInsets)
        }
        p.keeperLayer = layer(appColumn, visible: router.keeperLayerShown, insets: appInsets)
        p.keeperHome = layer(keeper, visible: !keeperWithdrawn, insets: keeperInsets)

        // 掌柜条：掌柜对话露着 = 掌柜格；引导第 2、3 步而且 App 格是频道根页 = 折痕右边到条的内边（竖直铺满，同撑满时那一段）；
        // 其它情形藏起来（仍摆在掌柜格那儿，不塌成 0）。
        let barPane: CGRect
        if barInApp {
            let right = f.rail?.edge == .trailing ? (f.rail?.frame.minX ?? w) : w
            barPane = CGRect(x: crease.maxX, y: 0, width: max(0, right - crease.maxX), height: h)
        } else {
            barPane = keeper
        }
        let barVisible = (router.onboarding == nil || peek) ? !spanned : barInApp
        // 「内容由 AI 生成」：掌柜条在掌柜格底下、掌柜对话露着、条露着的时候一直摆（所有者 2026-11-24 定：两格这样摆，Duo 摆法选择题 120 的建议 A）；
        // 引导期间（条在 App 格底下的那两步）、撑满条藏起、条不可见时不摆、条也不抬。
        let labeled = p.keeperHome.visible && !barInApp && barVisible
        let bar = barFrame(pane: barPane, spec: barMetrics.keeperBar, keyboardTop: i.barKeyboardTop, labeled: labeled)
        let barWithFoot = footMetrics(barMetrics, labeled: labeled)         // 摆字时页底色跟着条长高 12（92 → 104）；只有条和 foot 读这一份
        p.barMetrics = barWithFoot
        p.keeperBar = layer(bar, visible: barVisible)
        p.foot = layer(footFrame(bar: bar, pane: barPane, metrics: barWithFoot, labeled: labeled), visible: barVisible)
        if labeled { p.aiLabel = layer(aiLabelFrame(bar: bar), visible: true, interactive: false) }
        // 账本打不开时的去处条：只摆在掌柜格（条所在的那一格，稿图 234 所有者点头「只在左格」）；右格（App 格）是空账的街区，没有这一条、底下也不多留。
        // 摆的时机同一格：降级 + 不在引导里 + 键盘没起来 + 条在掌柜格底下露着（= `labeled`：掌柜对话露着、条露着）。
        if i.degraded && router.onboarding == nil && i.keyboardTop == nil && labeled {
            p.restoreDock = restoreDockLayer(pane: barPane, bar: bar, metrics: barMetrics)
            p.dockReserveKeeper = RestoreDock.reserve
        }

        if let rail = f.rail {
            let frame = tabsFrame(rail: rail, english: i.english, keyboardTop: i.barKeyboardTop, bottomSafe: i.bottomSafe, sceneHeight: h)
            let n = attached != nil ? i.appToolCount : 0                            // 竖条在左的两格 n 当 0
            let fits = frame.minY >= tabsNeed(rail: rail, spec: spec, toolCount: n)
            p.railTabs = layer(frame, visible: router.appChrome && fits)
            if rail.edge == .leading {
                let dim = (router.sheetActive && router.sheetPane == .main) || router.overlayShown
                p.railScrim = layer(rail.frame, visible: dim, interactive: false, accessible: false)
            }
        }
        p.crease = layer(creaseLineVertical(crease, sceneHeight: h), visible: true)
        // 撑满两格时壳的弹层宿主和覆盖层只盖右半：折痕右缘到屏幕右边（含条那一列，所以条照旧被它们自己的暗幕压暗），不跨折痕（选择题 122 = A）。
        // 不撑满时照旧：弹层在 `sheetPane` 那一格（掌柜格的 `.keeperConfirm` 只盖掌柜格），覆盖层盖 App 格 + 条。
        let rightHalf = CGRect(x: crease.maxX, y: 0, width: max(0, w - crease.maxX), height: h)
        let sheetFrame = spanned ? rightHalf : ((router.sheetPane == .keeper) ? keeper : appColumn)
        p.sheet = layer(sheetFrame, visible: true)
        p.overlay = layer(spanned ? rightHalf : appColumn, visible: true)
        // 左半另铺一层同色暗幕：屏幕左边到折痕右缘（竖条在左时从条的内边起，条那一列由 `railScrim` 管，免得叠两层）。
        if spanned {
            let left: CGFloat = f.rail?.edge == .leading ? (f.rail?.frame.maxX ?? 0) : 0
            let dim = dimsSpanLeft(router, spanned: spanned)
            p.spanScrim = layer(CGRect(x: left, y: 0, width: max(0, crease.maxX - left), height: h), visible: dim, interactive: dim, accessible: false)
        }
        p.railFrame = f.rail?.frame
        // 题 530：右格 = 折痕右缘到条的内边（竖条在左 / 没有竖条时到屏右），左格 = 掌柜格。撑满时 App 那一层整体按右格算，左半由 `spanNarrow` 另给。
        let rightEdge = f.rail?.edge == .trailing ? (f.rail?.frame.minX ?? w) : w
        let rightNarrow = STPaneNarrow.isNarrow(paneWidth: max(0, rightEdge - crease.maxX))
        let keeperNarrow = STPaneNarrow.isNarrow(paneWidth: keeper.width)
        p.appNarrow = rightNarrow
        p.keeperNarrow = keeperNarrow
        p.barNarrow = STPaneNarrow.isNarrow(paneWidth: barPane.width)
        p.sheetNarrow = (!spanned && router.sheetPane == .keeper) ? keeperNarrow : rightNarrow
        p.overlayNarrow = rightNarrow
        p.spanNarrow = spanned ? STSpanNarrow(left: keeperNarrow, right: rightNarrow) : nil
        return p
    }

    // MARK: stacked（内屏竖着上下两格）

    private static func stacked(_ i: DuoShellPlanInputs, _ r: STPostureInputs, _ f: DuoFrames,
                                keeper: CGRect, crease: CGRect) -> DuoShellPlan {
        let router = i.router
        let w = r.size.width, h = r.size.height
        let scene = CGRect(x: 0, y: 0, width: w, height: h)
        let expanded = expands(router, pageSheetsOpen: i.pageSheetsOpen)
        let appColumn = expanded ? scene : f.main
        // 引导期间掌柜对话被请到下格看答案（选择题 124 = A）：引导页在上格（`expands` 不因引导而真）、掌柜条在下格底下。
        let barInApp = expanded && router.onboarding?.showsShellChrome == true && !peeksKeeper(router)

        var appMetrics = STPaneMetrics.duo(kind: .main, topBar: i.safeTop, rail: nil, compactHeight: true)
        appMetrics.footHeight = expanded ? (barInApp ? STPaneMetrics.Duo.footHeight : i.bottomSafe) : 0
        let keeperMetrics = STPaneMetrics.duo(kind: .keeper, topBar: 0, rail: nil, compactHeight: true)
        let barMetrics = barInApp ? appMetrics : keeperMetrics
        let sheetMetrics = router.sheetPane == .keeper ? keeperMetrics : appMetrics

        var p = blank(metrics: appMetrics, waiting: false, active: router.mainChannel)
        p.keeperMetrics = keeperMetrics
        p.barMetrics = barMetrics
        p.sheetMetrics = sheetMetrics
        p.expanded = expanded
        // 第 ⑤ 轮：和横着两格同一条规矩（两格都在屏上就都亮）——平常竖着（稿图 165 源码给「掌柜」那格加了 on、UI-SPEC §165「「街区」「掌柜」都亮」），
        // 和引导里掌柜对话被请到下格看答案（稿图 232、契约 §12.9「竖着同理」）；引导撑满整块屏时不亮。
        p.keeperLit = router.onboarding == nil || peeksKeeper(router)
        p.spineTightEnglish = true                                // 题 605 = A：竖着的竖栏英文 10 pt、字距 0
        p.keeperTabFocuses = true                                  // 契约 §6.4：竖着时竖栏「掌柜」= 光标落到掌柜条

        let appInsets = insets(for: appColumn, keyboard: true, safeTop: i.safeTop, bottomSafe: i.bottomSafe,
                               sceneHeight: h, keyboardTop: i.keyboardTop)
        let keeperInsets = insets(for: keeper, keyboard: true, safeTop: i.safeTop, bottomSafe: i.bottomSafe,
                                  sceneHeight: h, keyboardTop: i.keyboardTop)
        let appUsable = !router.keeperLayerShown
        for ch in appChannels {
            let on = ch == router.mainChannel
            p.appStacks[ch] = layer(appColumn, visible: on, interactive: on && appUsable, accessible: on && appUsable, insets: appInsets)
        }
        p.keeperLayer = layer(appColumn, visible: router.keeperLayerShown, insets: appInsets)
        p.keeperHome = layer(keeper, visible: !expanded, insets: keeperInsets)

        // 掌柜条：没撑满 = 掌柜格；撑满且引导第 2、3 步 = 整块屏；撑满的其它情形藏起来（仍摆在掌柜格那儿）。
        let barPane = barInApp ? scene : keeper
        let barVisible = !expanded || barInApp
        // 「内容由 AI 生成」：同横着两格——条在掌柜格（下格）底下、掌柜对话露着、条露着就摆；撑满（含引导的第 2、3 步，条在整块屏底下）时不摆、条不抬。
        let labeled = p.keeperHome.visible && !barInApp && barVisible
        let bar = barFrame(pane: barPane, spec: barMetrics.keeperBar, keyboardTop: i.barKeyboardTop, labeled: labeled)
        let barWithFoot = footMetrics(barMetrics, labeled: labeled)         // 摆字时页底色跟着条长高 12（92 → 104）；只有条和 foot 读这一份
        p.barMetrics = barWithFoot
        p.keeperBar = layer(bar, visible: barVisible)
        p.foot = layer(footFrame(bar: bar, pane: barPane, metrics: barWithFoot, labeled: labeled), visible: barVisible)
        if labeled { p.aiLabel = layer(aiLabelFrame(bar: bar), visible: true, interactive: false) }
        // 账本打不开时的去处条：跟着掌柜条在下格（竖着没画稿图，同横着的规矩：只在掌柜那一格，上格 App 格不摆、底下不多留）。
        if i.degraded && router.onboarding == nil && i.keyboardTop == nil && labeled {
            p.restoreDock = restoreDockLayer(pane: barPane, bar: bar, metrics: barMetrics)
            p.dockReserveKeeper = RestoreDock.reserve
        }

        p.spine = layer(spineFrame(app: appColumn, metrics: appMetrics), visible: router.appChrome)
        p.crease = layer(creaseLineHorizontal(crease, sceneWidth: w), visible: !expanded)
        p.sheet = layer(scene, visible: true)                      // G1-6：竖着时盖整块屏（`.keeperConfirm` 也是）
        p.overlay = layer(scene, visible: true)
        // 题 530：竖着上下两格都是整块屏宽（实测 669 ⇒ 不窄）；各层照各自所在那一格的宽算。
        p.appNarrow = STPaneNarrow.isNarrow(paneWidth: appColumn.width)
        p.keeperNarrow = STPaneNarrow.isNarrow(paneWidth: keeper.width)
        p.barNarrow = STPaneNarrow.isNarrow(paneWidth: barPane.width)
        p.sheetNarrow = STPaneNarrow.isNarrow(paneWidth: scene.width)
        p.overlayNarrow = STPaneNarrow.isNarrow(paneWidth: scene.width)
        return p
    }
}
