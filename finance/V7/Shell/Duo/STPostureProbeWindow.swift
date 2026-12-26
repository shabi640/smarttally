//
//  STPostureProbeWindow.swift
//  finance · V7 / Shell / Duo（iPhone Duo 适配 D4 · 姿态探针的家，契约 docs/v7/duo/CONTRACT.md §2.1）
//
//  D1 的 `STPostureProbe`（两个 `GeometryReader`、一个 `.onHingeChange`、读 `toolbarVerticalEdge` 与 `reservedRegions`）原来挂在 `RootComposition` 的 `.background {}` 里。
//  **挪到 SwiftUI 的树外面**：装进一个看不见的独立 `UIWindow`（或退路：App 窗口最底下的一个子视图），读数照旧往 `STLayoutModel` 里写。
//
//  为什么放在树外（第 4 轮量具 `DuoShellPhonePixelTests`，11-17 10:42 量到、xcresult `v7-ai-w2-103707`）：
//    描边图标（`STIcon` 用 `Canvas` 画）的边缘像素对 SwiftUI 视图树的形状很敏感：同一个固定内容 C 上，根上多挂一层 `.background {}`，和不挂比，
//    `GeometryReader` 忽略安全区 差 58 个像素、`GeometryReader` 不忽略 差 25、`onHingeChange` 差 58、`Color.clear` 差 25、`.overlay { 探针 }` 差 58、`ZStack { 探针; C }` 差 25，
//    最大通道差都是 1（只差红通道），而 `.background { 探针 }` 本身差 0 —— 翻不翻没有规律，只要树形一变就可能翻。手机实拍旧屏有 20 张这样差 1。
//    所以普通 iPhone 的 SwiftUI 树要尽量和改前字面一样：根上不挂任何探针，手机路径上树里只多 `RootShellSwitch` 的 `if` 和 `PhoneRoot` 一层。
//
//  普通 iPhone 上不建、不跑（第 ③ 轮起，契约 §13.13）：装之前先过 `STPostureGate` 这道闸 —— 读**场景**的特征（`verticalBarEdge`、`horizontalSizeClass`），
//  明确读到「compact 且没有竖条」就什么都不装（不建窗口、不挂探针），`STLayoutModel` 留在手机；其余（有竖条、regular、尺寸类别还没定）照旧装。
//  闸只管「装不装」；族和样子仍然只由探针读数定（契约 §2.2、§2.3）。闸在 `attach(to:)` 里读（和今天装探针是同一刻），装上之前每来一次场景通知读一次；
//  装上之后不再读（族粘住，探针不拆）。27.0 上照旧什么都不装（探针是 27.1 的接口，部署目标不动）。
//  这一处原来的理由（「判是不是 Duo 只能靠读数、内屏竖着冷启动头几条读数分不开，所以手机上也得建」）只对「靠探针判族」成立；闸读的是场景特征，不靠探针，
//  所以现在手机上不用建。内屏竖着冷启动那一格闸靠 `horizontalSizeClass = regular` 认出来，这一格没在机器上量过（第 ④ 轮，契约 §13.11）。
//
//  和 G1-7（只开一个窗口）的关系：G1-7 管的是 App 能不能开第二个**场景**（用户看得见的窗口，`UIApplicationSupportsMultipleScenes`）。这里是同一个场景里一个看不见、
//  不接点击、不当 key 的 `UIWindow`（透明、`windowLevel` 比 App 窗口低一级、读屏藏掉），不新开场景、不违反 G1-7。
//
//  两种放法（`Placement`；两种都量过四件，见 `DuoShellProbeWindowTests`）：
//    · `.window`（默认）：独立 `UIWindow` 子类（`canBecomeKey` 恒 false），`windowLevel = .normal − 1`，不接点击、读屏藏掉、背景透明，**不调 `makeKeyAndVisible`**；
//    · `.subview`（退路）：不另开窗口，把探针的 hosting view 作为 App 窗口最底下的一个子视图（`insertSubview(_, at: 0)`）：同样不接点击、读屏藏掉、铺满窗口、随窗口大小变。
//    选哪个看一件事：装了探针窗口之后，仓库里 6 处 `scene.keyWindow ?? scene.windows.first`（`ExportBackupSheet`、`LedgerShare`、`ExportEngine+U10`、`BankInput`、
//    `DayRoutePage`、`StoreKitSubscriptionService`）拿到的会不会是探针窗口。2026-11-17 UTC 在 iPhone 17 Pro 模拟器（iOS 27.2）上量（`DuoShellProbeWindowTests`）：
//    `scene.windows` 按创建先后排、不按 `windowLevel` 排（App 窗口 [0]，探针窗口 level −1 排在它后面），`scene.keyWindow` 是 App 窗口 ⇒ 6 处老写法拿到的都是 App 窗口，选 `.window`。
//    前提是探针窗口比 App 窗口晚建：所以装之前要 App 窗口已经在 `scene.windows` 里（下一段）。
//  装的时机：听 `UIScene.willConnectNotification` / `UIScene.didActivateNotification`，给每个 `UIWindowScene` 装一个（装过就不再装；闸说不装的场景每次通知再读一次闸）；
//  装之前要 App 自己的窗口已经在 `scene.windows` 里（不在就等 `didActivate` 再装）：探针窗口不能比 App 窗口先进 `windows`；
//  听 `UIScene.didDisconnectNotification`：把那个场景的探针藏起来、放掉。照 D0（`DuoProbe.installIfRequested` / `attach`）用 `[ObjectIdentifier: …]` 记。
//

import SwiftUI
import UIKit

/// 永不当 key window 的透明窗口。
final class STPostureProbeUIWindow: UIWindow {
    override var canBecomeKey: Bool { false }
}

@MainActor
final class STPostureProbeWindow {

    enum Placement {
        /// 独立的看不见的窗口。
        case window
        /// App 窗口最底下的一个子视图。
        case subview
    }

    /// 选定的放法（见文件头：看 6 处老写法会不会拿到探针窗口，`DuoShellProbeWindowTests` 量的）。
    nonisolated static let defaultPlacement: Placement = .window

    /// App 里装的那一个（`financeApp.init` 调 `install(model:)`）。测试自己造安装器，不动它。
    private(set) static var shared: STPostureProbeWindow?

    /// `financeApp.init()` 调一次：建安装器、开始听场景通知。
    static func install(model: STLayoutModel) {
        guard shared == nil else { return }
        let installer = STPostureProbeWindow(model: model)
        shared = installer
        installer.start()
    }

    let model: STLayoutModel
    let placement: Placement

    private struct Slot {
        var window: STPostureProbeUIWindow?
        var view: UIView?
        var controller: UIViewController
    }

    /// 闸读场景特征的那一步（`STPostureGate.reading(of:)`）。**只给测试注入**：默认读真场景；测试喂手机 / 折叠屏那几组读数，量「装不装」两头的行为。
    typealias SceneReading = @MainActor (UIWindowScene) -> STPostureGateReading
    private let sceneReading: SceneReading

    private var slots: [ObjectIdentifier: Slot] = [:]
    private var tokens: [NSObjectProtocol] = []

    init(model: STLayoutModel,
         placement: Placement = STPostureProbeWindow.defaultPlacement,
         sceneReading: @escaping SceneReading = { STPostureGate.reading(of: $0) }) {
        self.model = model
        self.placement = placement
        self.sceneReading = sceneReading
    }

    // MARK: - 开始 / 停

    /// 开始听场景通知；已经连着的场景马上装（晚建的安装器 —— 测试 —— 用得上；`financeApp.init` 里那一次没有连着的场景）。
    func start() {
        guard tokens.isEmpty else { return }
        let center = NotificationCenter.default
        for name in [UIScene.willConnectNotification, UIScene.didActivateNotification] {
            tokens.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let scene = note.object as? UIWindowScene
                MainActor.assumeIsolated {
                    if let scene { self?.attach(to: scene) }
                }
            })
        }
        tokens.append(center.addObserver(forName: UIScene.didDisconnectNotification, object: nil, queue: .main) { [weak self] note in
            let scene = note.object as? UIWindowScene
            MainActor.assumeIsolated {
                if let scene { self?.detach(from: scene) }
            }
        })
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes { attach(to: scene) }
    }

    /// 不再听、把装过的都收掉（测试用；App 里那一个不收）。
    func stop() {
        for token in tokens { NotificationCenter.default.removeObserver(token) }
        tokens = []
        for id in Array(slots.keys) { release(id) }
    }

    // MARK: - 装 / 收

    /// 给这个场景装一个探针。装过就不再装；闸（`STPostureGate`）说不装就什么都不建（手机）；App 自己的窗口还不在 `scene.windows` 里就先不装（等 `didActivate`）；27.0 上什么都不装。
    func attach(to scene: UIWindowScene) {
        guard #available(iOS 27.1, *) else { return }
        let id = ObjectIdentifier(scene)
        guard slots[id] == nil else { return }
        // 闸只管装不装：明确读到「compact 且没有竖条」= 普通 iPhone ⇒ 不建窗口、不挂探针，`STLayoutModel` 留在手机。族和样子仍由探针读数定。
        guard STPostureGate.shouldInstall(sceneReading(scene)) else { return }
        guard let appWindow = Self.appWindow(in: scene) else { return }
        let host = UIHostingController(rootView: STPostureProbe(model: model))
        host.view.backgroundColor = .clear
        switch placement {
        case .window:
            let window = STPostureProbeUIWindow(windowScene: scene)
            window.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.normal.rawValue - 1)    // 在 App 窗口底下
            window.isUserInteractionEnabled = false
            window.accessibilityElementsHidden = true
            window.backgroundColor = .clear
            window.rootViewController = host
            window.isHidden = false                                                              // ⛔ 不调 makeKeyAndVisible
            slots[id] = Slot(window: window, view: nil, controller: host)
        case .subview:
            let view: UIView = host.view
            view.frame = appWindow.bounds
            view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.isUserInteractionEnabled = false
            view.accessibilityElementsHidden = true
            appWindow.insertSubview(view, at: 0)
            slots[id] = Slot(window: nil, view: view, controller: host)
        }
    }

    /// 场景断开：藏起来、放掉。
    func detach(from scene: UIWindowScene) {
        release(ObjectIdentifier(scene))
    }

    private func release(_ id: ObjectIdentifier) {
        guard let slot = slots.removeValue(forKey: id) else { return }
        slot.window?.isHidden = true
        slot.window?.rootViewController = nil
        slot.window?.windowScene = nil              // 藏起来的窗口不再留在 `scene.windows` 里（量到：不摘的话藏掉的探针窗口一直排在 App 窗口后面）
        slot.view?.removeFromSuperview()
    }

    /// App 自己的窗口：key window（不是探针窗口）优先，否则第一个层级是 `.normal`、带根控制器、不是探针的窗口。
    private static func appWindow(in scene: UIWindowScene) -> UIWindow? {
        if let key = scene.keyWindow, !(key is STPostureProbeUIWindow) { return key }
        return scene.windows.first {
            !($0 is STPostureProbeUIWindow) && $0.windowLevel == .normal && $0.rootViewController != nil
        }
    }

    // MARK: - 给测试读

    /// 装了几个（每个场景至多一个）。
    var count: Int { slots.count }

    func probeWindow(in scene: UIWindowScene) -> UIWindow? { slots[ObjectIdentifier(scene)]?.window }

    func probeView(in scene: UIWindowScene) -> UIView? { slots[ObjectIdentifier(scene)]?.view }
}
