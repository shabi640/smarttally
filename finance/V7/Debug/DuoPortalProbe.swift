//
//  DuoPortalProbe.swift
//  finance · 弹层「转交给壳」探针（D3a 第二段，⛔ 只在调试构建里；问题与结论落 docs/v7/duo/D3a-NOTES.md）
//
//  要回答的事（契约 §4「页面自己带的弹层宿主」、§6.2「没核实」那条）：iPhone Duo 内屏竖着拿时弹层要盖整块屏（G1-6），
//  但页面里自己带的 `STSheetHost` 只盖得住上面那一格。设想的办法是页面把面板「转交」给壳、壳画在整块屏上。三件没核实的事：
//    ① 自定义 PreferenceKey 能不能从 `NavigationStack` 里被 push 进来的那一页传到栈外面（根页、push 页各量一次）；
//    ② 转交出去、画在壳里的面板，读页面的 @State（按值）/ @Binding / @Observable 能不能照常刷新；输入框连续打字焦点丢不丢；
//    ③ 页面那一层设的环境值，面板在壳里还读得到吗；把页面整份环境带过去再套上读得到吗。
//  另外量一个退路：不转交，竖着时页面弹层一开就让 App 格临时撑满整块屏。
//  探针只回答问题，不是正式界面；不改任何现有的组件、壳、路由、页面。
//
//  启动参数（进 UserDefaults 的参数域，读法同 `DuoProbe.flag`）：
//    -v7DuoPortal <方式>        local | expand | pref | prefInner | env；没给 / 不认识 ⇒ 什么都不装
//    -v7DuoPortalAutoOpen <0|1> 启动 1.5 秒后自动开弹层：0 = 在第 0 层开；1 = 先 push 到第 1 层再开（只给静态实拍用）
//  五种方式（页面这一侧怎么写，见 DuoPortalProbePage.swift；壳这一侧见 DuoPortalProbeShell.swift）：
//    local      对照 = 今天的写法：页面自己带 STSheetHost
//    expand     退路：同 local，另外告诉壳「页面弹层开了」，壳在竖着时把 App 格撑满整块屏
//    pref       页面用 .preference 把面板发出去，壳在栈外用 overlayPreferenceValue 收
//    prefInner  同 pref，但在栈里面用 onPreferenceChange 收进登记处，壳从登记处画
//    env        页面一开就往登记处放一份面板（只登记一次，之后不更新），壳从登记处画
//  装法：照 `DuoProbe.installIfRequested`：每个窗口场景连上 / 激活时盖一层 UIWindow（normal + 1）装迷你壳，同一个场景只装一次。
//  写到哪：App 沙盒 Documents/duo-portal.jsonl，**追加**（每次启动先写一行 {"launch": …, "mode": …, "args": …}，不清空 ——
//    界面测试一趟里会启动好几次）。每条一行 JSON：seq、t（ISO8601 带毫秒）、sinceLaunch、mode、level、key、value。
//    同一个 runloop 里同一个键多次更新只记最后一次，和上一条一样的不记（照 `DuoProbeModel.set / record`）。
//    读法：`xcrun simctl get_app_container <udid> mingzhouli.paylog.personal.finance data` → 它下面的 Documents/。
//  接法：`AppDelegate.application(_:didFinishLaunchingWithOptions:)` 里 `DuoProbe.installIfRequested()` 下面一行 `DuoPortalProbe.installIfRequested()`。
//

#if DEBUG
import SwiftUI
import UIKit

/// 五种转交方式。
enum DuoPortalMode: String, CaseIterable {
    case local, expand, pref, prefInner, env
}

enum DuoPortalProbe {

    static var mode: DuoPortalMode? {
        guard let raw = UserDefaults.standard.string(forKey: "v7DuoPortal") else { return nil }
        return DuoPortalMode(rawValue: raw)
    }

    /// `-v7DuoPortalAutoOpen`：nil = 不自动开；0 = 在第 0 层开；1 = 先 push 到第 1 层再开。
    static var autoOpenLevel: Int? {
        guard let raw = UserDefaults.standard.string(forKey: "v7DuoPortalAutoOpen"), let v = Int(raw), (0...1).contains(v) else { return nil }
        return v
    }

    /// AppDelegate 调一次。没给 `-v7DuoPortal`（或不认识）就什么都不碰。
    @MainActor
    static func installIfRequested() {
        guard let mode else { return }
        DuoPortalLog.shared.start(mode: mode)
        for name in [UIScene.willConnectNotification, UIScene.didActivateNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { note in
                let scene = note.object as? UIWindowScene
                MainActor.assumeIsolated { attach(to: scene, mode: mode) }
            }
        }
    }

    @MainActor private static var windows: [ObjectIdentifier: UIWindow] = [:]

    @MainActor
    private static func attach(to scene: UIWindowScene?, mode: DuoPortalMode) {
        guard let scene else { return }
        if let w = windows[ObjectIdentifier(scene)] {
            w.makeKey()   // 回到前台 / 再激活：探针窗口要当 key，输入框才拿得到键盘
            return
        }
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .normal + 1
        let host = UIHostingController(rootView: DuoPortalProbeShell(mode: mode))
        host.view.backgroundColor = .clear
        window.rootViewController = host
        window.makeKeyAndVisible()
        windows[ObjectIdentifier(scene)] = window
    }
}

/// 日志：JSONL 文件 + 屏上读数。`@Observable` 只为屏上读数（键以 shell. / outer. 开头的那几条展开成「a.b = 值」）；
/// 写入全部在下一拍的 flush 里做，所以视图 body 里调 `set` 不会在更新中改被观察的状态。
@Observable @MainActor
final class DuoPortalLog {
    static let shared = DuoPortalLog()

    /// 屏上印的读数（只含 shell. / outer. 开头的键）。
    private(set) var readout: [String] = []

    @ObservationIgnored private var mode = "-"
    @ObservationIgnored private var launched = Date()
    @ObservationIgnored private var seq = 0
    @ObservationIgnored private var logURL: URL?
    @ObservationIgnored private var lastRendered: [String: String] = [:]
    @ObservationIgnored private var shown: [String: DuoJSON] = [:]
    @ObservationIgnored private var pending: [String: Entry] = [:]
    @ObservationIgnored private var pendingOrder: [String] = []
    @ObservationIgnored private var scheduled = false
    @ObservationIgnored private var panelFields: [Int: [String: String]] = [:]

    private struct Entry { var key: String; var level: Int?; var value: DuoJSON }

    func start(mode: DuoPortalMode) {
        self.mode = mode.rawValue
        launched = Date()
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        logURL = docs?.appendingPathComponent("duo-portal.jsonl")
        let line = DuoJSON.object([("launch", .str(Self.iso(Date()))), ("mode", .str(mode.rawValue)),
                                   ("args", .arr(ProcessInfo.processInfo.arguments.map { .str($0) }))]).rendered
        append(line)
    }

    /// 放一条读数（键如 "shell"、"page"、"panel.frame"；level 可选）。同一个 runloop 里同一个键多次放只记最后一次。
    /// 返回 true 只为让视图 body 里能写 `let _ = log.set(…)`。
    @discardableResult
    func set(_ key: String, level: Int? = nil, _ value: DuoJSON) -> Bool {
        let id = level.map { "\(key).L\($0)" } ?? key
        if pending[id] == nil { pendingOrder.append(id) }
        pending[id] = Entry(key: key, level: level, value: value)
        guard scheduled == false else { return true }
        scheduled = true
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.flush() }
        }
        return true
    }

    /// 面板那一块读数（按值 / 绑定 / 模型 / 环境 / 环境(带过去)）：各小子视图各自报自己看到的，合成一条 `panel.L<level>`。
    @discardableResult
    func panel(level: Int, field: String, value: String) -> Bool {
        panelFields[level, default: [:]][field] = value
        let fields = panelFields[level] ?? [:]
        return set("panel", level: level, .object(fields.keys.sorted().map { ($0, .str(fields[$0] ?? "")) }))
    }

    private func flush() {
        scheduled = false
        let order = pendingOrder
        let entries = pending
        pendingOrder = []
        pending = [:]
        var shownChanged = false
        for id in order {
            guard let e = entries[id] else { continue }
            let body = e.value.rendered
            guard lastRendered[id] != body else { continue }
            lastRendered[id] = body
            seq += 1
            let line = DuoJSON.object([("seq", .int(seq)), ("t", .str(Self.iso(Date()))),
                                       ("sinceLaunch", .num(Date().timeIntervalSince(launched))),
                                       ("mode", .str(mode)), ("level", e.level.map { .int($0) } ?? .null),
                                       ("key", .str(e.key)), ("value", e.value)]).rendered
            append(line)
            if e.key.hasPrefix("shell") || e.key.hasPrefix("outer") {
                shown[id] = e.value
                shownChanged = true
            }
        }
        if shownChanged {
            readout = shown.keys.sorted().flatMap { shown[$0]?.lines(prefix: $0) ?? [] }
        }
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
    }

    private static func iso(_ d: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: d)
    }
}
#endif
