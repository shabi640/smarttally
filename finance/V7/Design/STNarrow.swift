//
//  STNarrow.swift —— 「窄屏」判据 + 根上量窗口、写环境值的那一处（下一版 · 小屏这一批的地基；设计 DA §0 G0 的第二种触发）
//
//  根上写两个环境值，各管各的（别搞混）：
//   · `\.stNarrow`（Bool）= 按**窗口宽**分档（< 402），只管「字放不下怎么折」，不换密度；
//   · `\.stPane`（`STPaneMetrics`，`Duo/STPaneMetrics.swift`）= 这一格的**尺寸表**（页眉顶、边距、掌柜条、键盘排法…）：
//     手机上由窗口高 + 上下安全区决定（`STPhoneTier`；总开关 `STPhoneTier.enabled` 现在开着：SE 收成「SE 那一份」，402 / 393 恒 = 手机常数 `.phone`，iPad 兼容窗口顶上让 16；
//     各部件读表的来历见 `STPhoneTier.swift` 文件头），折叠屏上由壳按格写。
//  两个都在 `STNarrowRoot` 这一处量、这一处写（同一个 `onGeometryChange`，不多一层 `GeometryReader`）。
//  折叠屏族（`duo == true`）：根上的 `\.stPane` 恒是手机常数 `.phone`，不管总开关开没开（外屏窗口 466 × 678、上安全区 0，开关打开后会被当成 SE 那一份的矮屏）；
//  折叠屏的各格由壳自己按格写 `\.stPane`。`\.stNarrow`（按窗口宽）不分族，折叠屏上根上量到的窗口都 ≥ 402，各格读到 false。
//
//  窄屏 = 窗口宽 < 402（iPhone SE / 13 mini 的 375、iPhone 16 的 393 是窄屏；iPhone 17 Pro 的 402、Pro Max 的 440、iPad 的 402 栏都不是）。
//  它**不是**「矮屏档」（窗口高 < 700，G0 的另一种触发，只有 SE）：矮屏档在 `STPhoneTier`（`compactHeight`），总开关关着。
//
//  怎么用：整个 App 只在一处量（`RootComposition` 的壳外面套 `.stNarrowRoot()`），往下传环境值 `\.stNarrow`；组件读
//      @Environment(\.stNarrow) private var narrow
//  再 `if narrow { … } else { 原来的样子 }`（分支放进单独的小 View，免得加深页面 body 的类型）。判法本身是纯函数 `STNarrow.isNarrow(windowWidth:)`，单测直接钉。
//  默认值 = false（没有根、画廊、渲染探针里都当 402 及更宽），所以 402 上 `if narrow` 的那一支永远走不到、原来的视图结构一个像素不变。
//
//  窗口怎么量：根视图上的 `onGeometryChange` 读「自己的大小 + 四边安全区」（= 窗口大小；转屏 / iPad 分屏 / 滑过来都会重新读），
//  起始值读窗口场景的大小（`STNarrow.currentWindow()`），所以第一帧就是对的、不会先按 402 排一遍再跳；读不到（单测、预览）就当 402 × 874（17 Pro）。
//  题 619 A · 窄屏里的窄屏 = `\.stTight`（窗口宽 < 360，且不是折叠屏、不是 iPad 兼容窗口）：今天只有打开「放大显示」的手机（320 宽）。
//  平时最窄的 SE 是 375，放大后是 320，线放在中间；iPad 兼容窗口 410 本来就进不来，再写明一道；折叠屏不看宽度直接排除（分屏的格可能很窄，也不许进）。
//  默认 false（预览、单测、小组件、通知扩展都不进）；只在 `STNarrowRoot` 这一处写。
//
//  上下安全区**不从 `onGeometryChange` 的 `safeAreaInsets` 读**（折叠屏支线 D3a-NOTES 实测：不忽略安全区的读法，键盘起来时 `safeAreaInsets.bottom` 会变成键盘高，
//  iPhone 上 328；SE 一起键盘「下安全区 = 0」就翻了），从 `UIWindow.safeAreaInsets` 读（同 `STSheetScreen.maxHeight()`、`KeeperHome` 的取法）；
//  四边全 0 = 窗口还没排好（或横屏）⇒ 当「读不到」= nil，`STPhoneTier` 对 nil 不收。
//  窗口高 = 自己的高 + 上下安全区之和（按「键盘起落时这个和不变」设计）；开总开关那一批（寅）在 SE 上起键盘实拍核过，结果写在进度文件里。
//  环境值在整棵壳的子树里（频道栈、`STSheetHost` 弹层、覆盖层、新手引导、订阅页都在里面）一路带下去；系统的 `.fullScreenCover`
//  （只有 `PhotoAttach` 的相机和大图两处）继承出现它的那个视图的环境值，里面没有用到这个判据的字。小组件和通知扩展不用。
//

import SwiftUI
import UIKit

enum STNarrow {
    /// 窄屏的上界（不含）：窗口宽 < 402。
    static let breakpoint: CGFloat = 402

    /// 窗口宽 < 402 = 窄屏。刚好 402 不是。
    static func isNarrow(windowWidth: CGFloat) -> Bool {
        windowWidth < breakpoint
    }

    /// 窄屏里的窄屏的上界（不含）：窗口宽 < 360。
    static let tightBreakpoint: CGFloat = 360

    /// `\.stTight`（题 619 A）：窗口宽 < 360、不是折叠屏、不是 iPad 兼容窗口。刚好 360 不是。
    static func isTight(windowWidth: CGFloat, duo: Bool, isPadCompat: Bool) -> Bool {
        windowWidth < tightBreakpoint && !duo && !isPadCompat
    }

    /// 窄档且矮的那条线（窗口高）：放大显示的 568 在下面、693 在上面。
    static let tightShortBreakpoint: CGFloat = 600

    /// 窄档且矮（`\.stTightShort`）。
    static func isTightShort(windowWidth: CGFloat, windowHeight: CGFloat, duo: Bool, isPadCompat: Bool) -> Bool {
        isTight(windowWidth: windowWidth, duo: duo, isPadCompat: isPadCompat) && windowHeight < tightShortBreakpoint
    }

    /// 窗口场景现在的宽（点）；没有窗口场景（单测、预览）或不在主线程时 nil。
    /// 取法同 `STSheetScreen.maxHeight()`：前台那个窗口场景的 key window；iPad 分屏 / 滑过来时是这个窗口的宽，不是整块屏的宽。
    static func currentWindowWidth() -> CGFloat? {
        currentWindow()?.width
    }

    /// 窗口场景现在的大小 + 上下安全区（`currentWindowWidth()` 的完整版）；没有窗口场景或不在主线程时 nil。
    static func currentWindow() -> STWindowReading? {
        guard Thread.isMainThread else { return nil }
        return MainActor.assumeIsolated {
            guard let window = keyWindow() else { return nil }
            let size = window.bounds.size
            return size.width > 0 ? reading(size: size, insets: window.safeAreaInsets, isPadCompat: isPadCompatWindow()) : nil
        }
    }

    /// App（只有 iPhone 一族）是不是跑在 iPad 的 iPhone 兼容窗口里：窗口在 iPad 上、系统给的 idiom 仍是 `.phone`。
    /// 判法：`UIDevice.current.model` 以 "iPad" 开头（设备是 iPad）且 `userInterfaceIdiom == .phone`（App 在兼容窗口里；通用 App 在 iPad 上 idiom 是 `.pad`，这里不是它）。
    /// 实测（iPad (A16) 模拟器 iOS 27.2，2026-12-16）：`userInterfaceIdiom.rawValue` = 0（`.phone`）、`UIDevice.current.model` = "iPad"、窗口 410 × 1180（`UIScreen.main.bounds` 是 820 × 1180）、
    /// 窗口安全区 上 32 / 左 0 / 下 20 / 右 0（左右量到的是 0，所以「左右安全区 > 0 恒 .phone」那道保险在这里碰不到；万一以后报了，`STPhoneTier.rootMetrics` 让 padCompat 先于它）。
    /// 兼容窗口左上角是系统的红黄绿三点（顶上约 84 pt 的药丸），不让一截会压住「CH·01」。
    static func isPadCompat(idiom: UIUserInterfaceIdiom, model: String) -> Bool {
        idiom == .phone && model.hasPrefix("iPad")
    }

    /// 现在这台设备上是不是 iPad 兼容窗口（不在主线程时 false，同 `currentWindow()`）。
    static func isPadCompatWindow() -> Bool {
        guard Thread.isMainThread else { return false }
        return MainActor.assumeIsolated { isPadCompat(idiom: UIDevice.current.userInterfaceIdiom, model: UIDevice.current.model) }
    }

    /// 窗口的四边安全区（从 `UIWindow` 读，不含键盘）；没有窗口场景或不在主线程时 nil。
    static func currentWindowInsets() -> UIEdgeInsets? {
        guard Thread.isMainThread else { return nil }
        return MainActor.assumeIsolated { keyWindow()?.safeAreaInsets }
    }

    /// 大小 + 安全区 → 读数。四边安全区全 0 = 还没量到（窗口没排好，或横屏）⇒ 四边都当 nil（`STPhoneTier` 对 nil 不收 G1 / G2）。
    static func reading(size: CGSize, insets: UIEdgeInsets, isPadCompat: Bool = false) -> STWindowReading {
        let measured = insets != .zero
        return STWindowReading(width: size.width, height: size.height,
                               safeTop: measured ? insets.top : nil, safeBottom: measured ? insets.bottom : nil,
                               safeLeft: measured ? insets.left : nil, safeRight: measured ? insets.right : nil,
                               isPadCompat: isPadCompat)
    }

    /// 前台那个窗口场景的 key window。
    @MainActor
    private static func keyWindow() -> UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        return scene?.keyWindow ?? scene?.windows.first
    }
}

/// 根上量到的窗口：宽、高（点，含安全区）+ 四边安全区（`UIWindow` 读的；读不到 = nil）。给 `STPhoneTier.rootMetrics` 用。
/// 左右安全区只给「折叠屏的窗口」那一道保险用（`STPhoneTier.rootMetrics`）：普通 iPhone 只许竖屏（`INFOPLIST_KEY_UISupportedInterfaceOrientations_iPhone = UIInterfaceOrientationPortrait`），左右恒 0。
struct STWindowReading: Equatable, Sendable {
    var width: CGFloat
    var height: CGFloat
    var safeTop: CGFloat?
    var safeBottom: CGFloat?
    var safeLeft: CGFloat? = nil
    var safeRight: CGFloat? = nil
    /// 跑在 iPad 的 iPhone 兼容窗口里（`STNarrow.isPadCompatWindow()`，147 A）：顶上让一截，见 `STPhoneTier.metrics(padCompat:)`。
    var isPadCompat: Bool = false

    /// 左或右安全区量到了而且 > 0（普通 iPhone 竖屏恒 false）。
    var hasSideInsets: Bool { (safeLeft ?? 0) > 0 || (safeRight ?? 0) > 0 }

    /// 读不到窗口（单测、预览）：当 402 × 874（iPhone 17 Pro 的窗口），安全区 nil。
    static let fallback = STWindowReading(width: STNarrow.breakpoint, height: 874, safeTop: nil, safeBottom: nil)
}

struct STNarrowKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// 窗口宽 < 402（见文件头）。默认 false。
    var stNarrow: Bool {
        get { self[STNarrowKey.self] }
        set { self[STNarrowKey.self] = newValue }
    }
}

struct STTightKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// 窗口宽 < 360 的手机（放大显示的 320；判据 `STNarrow.isTight`，见文件头）。默认 false。
    var stTight: Bool {
        get { self[STTightKey.self] }
        set { self[STTightKey.self] = newValue }
    }
}

struct STTightShortKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// 窄档且矮（`\.stTight` 且窗口高 < 600，今天只有放大显示的 320 × 568；判据 `STNarrow.isTightShort`）。默认 false。
    var stTightShort: Bool {
        get { self[STTightShortKey.self] }
        set { self[STTightShortKey.self] = newValue }
    }
}

/// 根上的量法（只在 `RootComposition` 用一次）：窗口 → `\.stNarrow`（按宽分档）+ `\.stPane`（这一格的度量表）。
/// `\.stPane` 由 `STPhoneTier.rootMetrics` 按量到的窗口算（`STPhoneTier.enabled` 开着）；`tierEnabled` 给单测传，验「量到的窗口高真的写进了环境」。
struct STNarrowRoot: ViewModifier {
    @State private var window: STWindowReading = STNarrow.currentWindow() ?? .fallback
    private let tierEnabled: Bool
    private let duo: Bool
    /// 单测用：根每重读一次（`onGeometryChange` 的 action 跑一次、窗口宽 > 0）就报一次跟的值。App 里不传（nil）。
    private let onReread: ((STNarrowGeometryKey) -> Void)?

    init(tierEnabled: Bool = STPhoneTier.enabled, duo: Bool = false, onReread: ((STNarrowGeometryKey) -> Void)? = nil) {
        self.tierEnabled = tierEnabled
        self.duo = duo
        self.onReread = onReread
    }

    func body(content: Content) -> some View {
        content
            .environment(\.stNarrow, STNarrow.isNarrow(windowWidth: window.width))
            .environment(\.stTight, STNarrow.isTight(windowWidth: window.width, duo: duo, isPadCompat: window.isPadCompat))
            .environment(\.stTightShort, STNarrow.isTightShort(windowWidth: window.width, windowHeight: window.height, duo: duo, isPadCompat: window.isPadCompat))
            .environment(\.stPane, STPhoneTier.rootMetrics(window, enabled: tierEnabled, duo: duo))
            .onGeometryChange(for: STNarrowGeometryKey.self) { proxy in
                STNarrowGeometryKey(size: proxy.size, insets: proxy.safeAreaInsets)
            } action: { key in
                guard key.window.width > 0 else { return }
                onReread?(key)
                let next = STNarrow.reading(size: key.window, insets: STNarrow.currentWindowInsets() ?? .zero, isPadCompat: window.isPadCompat || STNarrow.isPadCompatWindow())
                if next != window { window = next }
            }
    }
}

/// 根上 `onGeometryChange` 跟的值：窗口大小（大小 + 四边安全区），再加左、右两边安全区本身。
/// 第 ⑤ 轮（扫描 S6）：原来只跟窗口大小，竖条那一边变了、尺寸没变（开合时安全区比尺寸晚到、竖条左右对调）就不重读，`window` 里的安全区停在旧的。
/// 不跟上边（加固，复核 2）：Home 键机（SE）藏状态栏时上边 20 → 0、内容高等量变大，跟了会多出改前没有的重读；S6 担心的只是左右。
/// 不跟下边：键盘起来时下边安全区变大、`size` 等量变小、窗口大小不变 —— 键盘不该让根重读（重读用的 `currentWindowInsets` 是窗口的安全区，本来就不含键盘）。
/// 普通 iPhone 只许竖着、左右安全区恒为 0 ⇒ 跟的值变不变和改前跟的窗口大小一模一样，一次新的重读都没有（单测 `STPhoneTierTests` 挂真窗口数过）。
struct STNarrowGeometryKey: Equatable {
    var window: CGSize
    var leading: CGFloat
    var trailing: CGFloat

    init(size: CGSize, insets: EdgeInsets) {
        window = CGSize(width: size.width + insets.leading + insets.trailing,
                        height: size.height + insets.top + insets.bottom)
        leading = insets.leading
        trailing = insets.trailing
    }
}

extension View {
    /// 在根上量窗口、往下传 `\.stNarrow` 和 `\.stPane`。全 App 只在 `RootComposition` 用一次。
    /// `duo`：折叠屏族（`RootComposition` 传 `layout.family == .duo`）⇒ 根上的 `\.stPane` 恒给 `.phone`，各格自己再写各格的（见 `STPhoneTier.rootMetrics`）。
    func stNarrowRoot(tierEnabled: Bool = STPhoneTier.enabled, duo: Bool = false) -> some View {
        modifier(STNarrowRoot(tierEnabled: tierEnabled, duo: duo))
    }
}
