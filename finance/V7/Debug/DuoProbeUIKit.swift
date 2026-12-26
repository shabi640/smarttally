//
//  DuoProbeUIKit.swift
//  finance · iPhone Duo 探针的 UIKit 那一路（D0，⛔ 只在调试构建里；入口与用法见 DuoProbe.swift 文件头）
//
//  探针窗口的根控制器：里面套一个 UIHostingController 放 SwiftUI 探针页（DuoProbeView），自己量 UIKit 能看到的：
//  窗口 / 场景 / 屏幕的框、安全区、特征（尺寸类别、verticalBarEdge）、朝向、状态栏框、保留区域、键盘框、铰链（UIHingeInteraction）、
//  以及当前弹出来的每一层呈现件（类名、呈现方式、在窗口里的框 —— alert / 分享 / 文件选择这些系统画的东西也量得到框）。
//  布局一变、特征一变、键盘一动都量一次；另外每 0.5 秒补量一次（只有内容变了才会追加记录，见 DuoProbeModel.set）。
//  ⛔ 不覆写 supportedInterfaceOrientations：探针窗口在最上面，它的朝向偏好要和 App 自己的根控制器一样是默认值，量到的才是 App 的。
//

#if DEBUG
import SwiftUI
import UIKit

@MainActor
final class DuoProbeHostController: UIViewController {

    private weak var scene: UIWindowScene?
    private let key: String
    private var timer: Timer?
    private var keyboardFrameInScreen: CGRect?
    private var keyboardEvents = 0
    private var hingeReading: DuoJSON = .object([("updates", .int(0))])
    private var hingeUpdates = 0
    private var hingeInteraction: AnyObject?

    init(scene: UIWindowScene) {
        self.scene = scene
        self.key = DuoProbe.sceneKey(scene)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("DuoProbeHostController 不从 storyboard 建") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        let page = DuoProbeView(model: .shared, sceneKey: key,
                                presentShare: { [weak self] in self?.presentShare() },
                                makeKey: { [weak self] in self?.view.window?.makeKey() })
        let host = UIHostingController(rootView: page)
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)

        if #available(iOS 27.1, *) {
            let interaction = UIHingeInteraction { [weak self] _, update in
                self?.hingeChanged(status: update.hinge.map { Self.hingeName($0.status) } ?? "nil",
                                   angle: update.hinge.map { Double($0.angle) })
            }
            view.addInteraction(interaction)
            hingeInteraction = interaction
        }

        let center = NotificationCenter.default
        for name in [UIResponder.keyboardWillChangeFrameNotification, UIResponder.keyboardDidChangeFrameNotification,
                     UIResponder.keyboardDidHideNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let end = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue
                let hidden = note.name == UIResponder.keyboardDidHideNotification
                MainActor.assumeIsolated { self?.keyboardChanged(end: end, hidden: hidden) }
            }
        }
        center.addObserver(forName: UIDevice.orientationDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        refresh()
    }

    override func viewWillTransition(to size: CGSize, with coordinator: any UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: nil) { [weak self] _ in self?.refresh() }
    }

    // MARK: - 量

    private func refresh() {
        guard let scene, let window = view.window else { return }
        let screen = scene.screen
        let tc = window.traitCollection
        var pairs: [(String, DuoJSON)] = [
            ("windowBounds", .rect(window.bounds)),
            ("windowFrameInScreen", .rect(window.convert(window.bounds, to: screen.coordinateSpace))),
            ("sceneBounds", .rect(scene.effectiveGeometry.coordinateSpace.bounds)),
            ("screen", .object([("bounds", .rect(screen.bounds)), ("nativeBounds", .rect(screen.nativeBounds)),
                                ("scale", .num(screen.scale)), ("nativeScale", .num(screen.nativeScale))])),
            ("safeArea", .insets(window.safeAreaInsets)),
            ("sizeClass", .object([("h", .str(Self.name(tc.horizontalSizeClass))), ("v", .str(Self.name(tc.verticalSizeClass)))])),
            ("idiom", .str(Self.name(tc.userInterfaceIdiom))),
            ("displayScale", .num(tc.displayScale)),
            ("interfaceOrientation", .str(Self.name(scene.effectiveGeometry.interfaceOrientation))),
            ("deviceOrientation", .str(Self.name(UIDevice.current.orientation))),
            ("statusBar", .object([("frame", .rect(scene.statusBarManager?.statusBarFrame ?? .null)),
                                   ("hidden", .bool(scene.statusBarManager?.isStatusBarHidden ?? true))])),
            ("supportedOrientations", .str(Self.maskName(UIApplication.shared.supportedInterfaceOrientations(for: window)))),
            ("activation", .str(Self.name(scene.activationState))),
        ]
        if #available(iOS 27.1, *) {
            pairs.append(("verticalBarEdge", .str(Self.name(tc.verticalBarEdge))))
            pairs.append(("reservedRegions", .object([
                ("occlusion", Self.regions(window.reservedRegions(kind: .occlusion, options: .includeInactive))),
                ("division", Self.regions(window.reservedRegions(kind: .division, options: .includeInactive))),
            ])))
        } else {
            pairs.append(("verticalBarEdge", .str("n/a(<27.1)")))
        }
        pairs.append(("hinge", hingeReading))
        pairs.append(("keyboard", .object([
            ("events", .int(keyboardEvents)),
            ("endFrameInWindow", keyboardFrameInScreen.map { .rect(window.convert($0, from: screen.coordinateSpace)) } ?? .null),
            ("layoutGuideFrame", .rect(view.keyboardLayoutGuide.layoutFrame)),
        ])))
        pairs.append(("presentedChain", presentedChain(in: window)))
        pairs.append(("connectedScenes", .arr(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.map { s in
            DuoJSON.object([("key", .str(DuoProbe.sceneKey(s))), ("screenBounds", .rect(s.screen.bounds)),
                            ("sceneBounds", .rect(s.effectiveGeometry.coordinateSpace.bounds)),
                            ("activation", .str(Self.name(s.activationState)))])
        })))
        DuoProbeModel.shared.set("uikit." + key, .object(pairs))
    }

    /// 从探针窗口的根往上弹出来的每一层：类名、呈现方式、在探针窗口坐标里的框。
    private func presentedChain(in window: UIWindow) -> DuoJSON {
        var out: [DuoJSON] = []
        var vc = window.rootViewController?.presentedViewController
        while let p = vc {
            let frame: CGRect = p.viewIfLoaded.map { v in v.window == nil ? .null : v.convert(v.bounds, to: window) } ?? .null
            out.append(.object([
                ("class", .str(String(describing: type(of: p)))),
                ("style", .str(Self.name(p.modalPresentationStyle))),
                ("frameInWindow", .rect(frame)),
                ("containerFrame", .rect(p.presentationController?.containerView?.frame ?? .null)),
                ("sameWindow", .bool(p.viewIfLoaded?.window === window)),
            ]))
            vc = p.presentedViewController
        }
        return .arr(out)
    }

    private func keyboardChanged(end: CGRect?, hidden: Bool) {
        keyboardEvents += 1
        keyboardFrameInScreen = hidden ? nil : end
        refresh()
    }

    private func hingeChanged(status: String, angle: Double?) {
        hingeUpdates += 1
        hingeReading = .object([("updates", .int(hingeUpdates)), ("status", .str(status)), ("angle", angle.map { .num($0) } ?? .null)])
        refresh()
    }

    /// 分享（V7 里五处 `UIActivityViewController`）：从最上面那一层弹；常规宽度下它要锚点，锚在探针页正中。
    private func presentShare() {
        let vc = UIActivityViewController(activityItems: ["Duo probe"], applicationActivities: nil)
        vc.popoverPresentationController?.sourceView = view
        vc.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        var top: UIViewController = self
        while let p = top.presentedViewController { top = p }
        top.present(vc, animated: true)
    }

    // MARK: - 名字

    @available(iOS 27.1, *)
    private static func regions(_ rs: [UIView.ReservedRegion]) -> DuoJSON {
        .arr(rs.map { r in
            .object([("id", .str(String(describing: r.id))), ("kind", .str(r.kind == .occlusion ? "occlusion" : r.kind == .division ? "division" : "other")),
                     ("frame", .rect(r.frame)), ("margins", .insets(r.margins)), ("isActive", .bool(r.isActive))])
        })
    }

    @available(iOS 27.1, *)
    private static func hingeName(_ s: UIHinge.Status) -> String {
        switch s {
        case .unknown: return "unknown"
        case .closed: return "closed"
        case .partiallyOpen: return "partiallyOpen"
        case .fullyOpen: return "fullyOpen"
        @unknown default: return "raw\(s.rawValue)"
        }
    }

    @available(iOS 27.1, *)
    private static func name(_ e: UIVerticalBarEdge) -> String {
        switch e {
        case .unspecified: return "unspecified"
        case .leading: return "leading"
        case .trailing: return "trailing"
        @unknown default: return "raw\(e.rawValue)"
        }
    }

    private static func name(_ c: UIUserInterfaceSizeClass) -> String {
        switch c {
        case .compact: return "compact"
        case .regular: return "regular"
        case .unspecified: return "unspecified"
        @unknown default: return "raw\(c.rawValue)"
        }
    }

    private static func name(_ i: UIUserInterfaceIdiom) -> String {
        switch i {
        case .phone: return "phone"
        case .pad: return "pad"
        case .unspecified: return "unspecified"
        default: return "raw\(i.rawValue)"
        }
    }

    private static func name(_ o: UIInterfaceOrientation) -> String {
        switch o {
        case .portrait: return "portrait"
        case .portraitUpsideDown: return "portraitUpsideDown"
        case .landscapeLeft: return "landscapeLeft"
        case .landscapeRight: return "landscapeRight"
        case .unknown: return "unknown"
        @unknown default: return "raw\(o.rawValue)"
        }
    }

    private static func name(_ o: UIDeviceOrientation) -> String {
        switch o {
        case .portrait: return "portrait"
        case .portraitUpsideDown: return "portraitUpsideDown"
        case .landscapeLeft: return "landscapeLeft"
        case .landscapeRight: return "landscapeRight"
        case .faceUp: return "faceUp"
        case .faceDown: return "faceDown"
        case .unknown: return "unknown"
        @unknown default: return "raw\(o.rawValue)"
        }
    }

    private static func name(_ s: UIScene.ActivationState) -> String {
        switch s {
        case .foregroundActive: return "foregroundActive"
        case .foregroundInactive: return "foregroundInactive"
        case .background: return "background"
        case .unattached: return "unattached"
        @unknown default: return "raw\(s.rawValue)"
        }
    }

    private static func name(_ s: UIModalPresentationStyle) -> String {
        switch s {
        case .fullScreen: return "fullScreen"
        case .pageSheet: return "pageSheet"
        case .formSheet: return "formSheet"
        case .currentContext: return "currentContext"
        case .custom: return "custom"
        case .overFullScreen: return "overFullScreen"
        case .overCurrentContext: return "overCurrentContext"
        case .popover: return "popover"
        case .none: return "none"
        case .automatic: return "automatic"
        default: return "raw\(s.rawValue)"
        }
    }

    private static func maskName(_ m: UIInterfaceOrientationMask) -> String {
        var parts: [String] = []
        if m.contains(.portrait) { parts.append("portrait") }
        if m.contains(.portraitUpsideDown) { parts.append("portraitUpsideDown") }
        if m.contains(.landscapeLeft) { parts.append("landscapeLeft") }
        if m.contains(.landscapeRight) { parts.append("landscapeRight") }
        return parts.isEmpty ? "none" : parts.joined(separator: "|")
    }
}
#endif
