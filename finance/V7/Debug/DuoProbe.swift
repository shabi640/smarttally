//
//  DuoProbe.swift
//  finance · iPhone Duo 探针（D0，⛔ 只在调试构建里；docs/v7/duo/UNITS.md D0 第 4 件，读数整理在 docs/v7/duo/FACTS.md §6 起）
//
//  量「系统真的给什么」：不改 App 的正式界面。开了探针，每个窗口场景上多盖一层探针窗口（windowLevel = normal + 1，
//  在 App 自己的窗口之上），屏上印读数，同时写 JSON。
//
//  启动参数（进 UserDefaults 的参数域，按键名读；和 `-v7OpenURL` 同一种读法）：
//    -v7DuoProbe 1               开探针
//    -v7DuoProbeTag <文字>        写进每条记录（脚本拿它标「这是哪一态」）
//    -v7DuoProbeKeyboard 1       启动后把焦点放进探针页的输入框（弹系统键盘）
//    -v7DuoProbePresent <种类>    启动 1.5 秒后弹一种系统呈现件（种类见 `DuoProbe.presentKinds`）
//    -v7DuoProbeNewScene standard|prominent  /  -v7DuoProbeCover left|right
//                                分屏：见 DuoProbeSplit.swift（不带 `-v7DuoProbe` 也认，实拍 split-left / split-right 用）。
//  写到哪：App 沙盒 Documents/duo-probe.jsonl（这一趟启动里每变一次追加一行；启动时清空）与 Documents/duo-probe-latest.json（最新一条）。
//    读法：`xcrun simctl get_app_container <udid> mingzhouli.paylog.personal.finance data` → 它下面的 Documents/。
//  记什么（每条一行 JSON，键见 `DuoProbeModel.snapshot`）：
//    uikit.<场景>：窗口 bounds、场景坐标系 bounds、屏幕 bounds / nativeBounds / scale、窗口安全区、横竖尺寸类别、idiom、
//      verticalBarEdge（27.1）、界面朝向、设备朝向、状态栏框、App 允许的朝向、窗口的保留区域（occlusion / division，含 inactive）、
//      键盘框（通知给的屏幕坐标换到窗口坐标）、keyboardLayoutGuide 的框、UIHingeInteraction 给的铰链。
//    swiftui.<场景>：根的大小与安全区（GeometryReader 忽略安全区）、安全区里那一块的 global 矩形（含键盘避让）、横竖尺寸类别、
//      toolbarVerticalEdge（27.1）、GeometryProxy 的保留区域（同上两种）、onHingeChange 给的铰链。
//    presented.swiftui：探针弹出来的 sheet / fullScreenCover / popover 里那个 GeometryReader 的框；alert、分享、文件选择这些系统画的，
//      看 uikit.<场景>.presentedChain（UIKit 量弹出来的每一层 view 在窗口里的框）。
//  接法：`AppDelegate.application(_:didFinishLaunchingWithOptions:)` 里调一次 `DuoProbe.installIfRequested()`
//    （AppDelegate 是共享文件，D0 只在自己的 worktree 里接着用；原文见 docs/v7/duo/D0-NOTES.md「要总控接的那几行」）。
//

#if DEBUG
import SwiftUI
import UIKit

enum DuoProbe {

    /// `-v7DuoProbePresent` 认的种类（与 V7 里真用到的系统呈现件对应，清单见 D0-NOTES ② 第 6 件）。
    static let presentKinds = ["sheet", "sheetMedium", "fullScreenCover", "alert", "confirmationDialog",
                               "popover", "share", "fileImporter", "photosPicker"]

    static var isRequested: Bool { flag("v7DuoProbe") }
    static var wantsKeyboard: Bool { flag("v7DuoProbeKeyboard") }
    static var tag: String? { UserDefaults.standard.string(forKey: "v7DuoProbeTag") }
    static var presentKind: String? {
        guard let k = UserDefaults.standard.string(forKey: "v7DuoProbePresent"), presentKinds.contains(k) else { return nil }
        return k
    }

    static func flag(_ key: String) -> Bool {
        guard let v = UserDefaults.standard.string(forKey: key) else { return false }
        return v != "0" && v.lowercased() != "false" && v.lowercased() != "no"
    }

    /// AppDelegate 调一次。`-v7DuoProbe` 与 `-v7DuoProbeNewScene` 都没给就什么都不做。
    @MainActor
    static func installIfRequested() {
        DuoSplit.installIfRequested()
        guard isRequested else { return }
        UIDevice.current.beginGeneratingDeviceOrientationNotifications()
        DuoProbeModel.shared.start()
        for name in [UIScene.willConnectNotification, UIScene.didActivateNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { note in
                let scene = note.object as? UIWindowScene
                MainActor.assumeIsolated { attach(to: scene) }
            }
        }
    }

    @MainActor private static var windows: [ObjectIdentifier: UIWindow] = [:]

    @MainActor
    private static func attach(to scene: UIWindowScene?) {
        guard let scene else { return }
        if let w = windows[ObjectIdentifier(scene)] {
            w.makeKey()   // 回到前台 / 再激活：探针窗口要当 key，输入框才拿得到键盘
            return
        }
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .normal + 1
        window.rootViewController = DuoProbeHostController(scene: scene)
        window.makeKeyAndVisible()
        windows[ObjectIdentifier(scene)] = window
    }

    /// 场景在记录里的名字：persistentIdentifier 的前 8 位（一台机上同时可能有两个场景）。
    @MainActor
    static func sceneKey(_ scene: UIWindowScene) -> String { String(scene.session.persistentIdentifier.prefix(8)) }
}

/// 探针的读数：两路（UIKit 控制器、SwiftUI 页面）各自往里放自己那一块，合起来和上一条比，变了就追加一行。
@MainActor
final class DuoProbeModel: ObservableObject {

    static let shared = DuoProbeModel()

    /// 屏上印的（最新一条展开成「a.b = 值」）。
    @Published private(set) var lines: [String] = []
    @Published private(set) var recordCount = 0

    private var sections: [String: DuoJSON] = [:]
    private var lastRendered = ""
    private var pending = false
    private let launched = Date()
    private var logURL: URL?
    private var latestURL: URL?

    func start() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        logURL = docs?.appendingPathComponent("duo-probe.jsonl")
        latestURL = docs?.appendingPathComponent("duo-probe-latest.json")
        if let logURL { try? Data().write(to: logURL) }   // 这一趟启动从空文件开始
    }

    /// 放一块读数（键如 "uikit.ABCD1234"）。同一个 runloop 里多次放只记一次。
    func set(_ key: String, _ value: DuoJSON) {
        guard sections[key] != value else { return }
        sections[key] = value
        guard pending == false else { return }
        pending = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.pending = false
            self.record()
        }
    }

    private var snapshot: DuoJSON {
        let meta: DuoJSON = .object([
            ("tag", DuoProbe.tag.map { .str($0) } ?? .null),
            ("os", .str(UIDevice.current.systemVersion)),
            ("model", .str(UIDevice.current.model)),
            ("present", DuoProbe.presentKind.map { .str($0) } ?? .null),
            ("keyboardRequested", .bool(DuoProbe.wantsKeyboard)),
        ])
        var pairs: [(String, DuoJSON)] = [("meta", meta)]
        for key in sections.keys.sorted() { pairs.append((key, sections[key] ?? .null)) }
        return .object(pairs)
    }

    private func record() {
        let snap = snapshot
        let body = snap.rendered
        guard body != lastRendered else { return }
        lastRendered = body
        recordCount += 1
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let line = DuoJSON.object([("seq", .int(recordCount)),
                                   ("t", .str(iso.string(from: Date()))),
                                   ("sinceLaunch", .num(Date().timeIntervalSince(launched))),
                                   ("snap", snap)]).rendered
        lines = snap.lines()
        append(line)
    }

    private func append(_ line: String) {
        guard let logURL, let data = (line + "\n").data(using: .utf8) else { return }
        if let h = try? FileHandle(forWritingTo: logURL) {
            _ = try? h.seekToEnd()
            try? h.write(contentsOf: data)
            try? h.close()
        } else {
            try? data.write(to: logURL)
        }
        if let latestURL { try? (line + "\n").data(using: .utf8)?.write(to: latestURL) }
    }
}
#endif
