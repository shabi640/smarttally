//
//  DuoProbeSplit.swift
//  finance · iPhone Duo 分屏（两个窗口场景并排）的调试件（D0，⛔ 只在调试构建里；入口见 DuoProbe.swift 文件头）
//
//  Apple 给人的分屏做法是拖 home 条（Tech Talk 111461），命令行、Device Hub 的钮、XCUITest 合成的拖动都做不出来（D0-NOTES §2 实测）。
//  这里换一条公开接口的路：App 自己向系统要一个新窗口场景（`UIApplication.activateSceneSession(for:)`，placement = prominent），
//  2026-11-13 本机实测内屏平放时系统会把两个场景并排摆成两半（各 469 × 669，中间隔 13），左边那个场景 verticalBarEdge = leading、
//  右边那个 = trailing —— 分屏的几何就有了。另一半要像「另一个 App」：给那一半的场景盖一层占位窗口（DuoSplitPlaceholder）。
//
//  启动参数：
//    -v7DuoProbeNewScene standard|prominent   第一个场景激活 2 秒后要一个新场景（standard 实测是整屏顶替、不并排；分屏用 prominent）
//    -v7DuoProbeCover left|right              两个场景并排之后，给那一边（按 verticalBarEdge 认：leading = 左、trailing = 右）盖占位
//  状态写到 Documents/duo-split.json（启动后 20 秒里每 0.5 秒覆盖一次）：sideBySide、盖在哪个场景、每个场景的宽高 / 竖条边 / 状态、
//    要场景时的报错。scripts/v7/duo/duo-shot.sh 的 split-left / split-right 靠它判断分屏成没成。
//  ⚠️ G1-7（用户裁定「只开一个窗口」）之后，默认构建的 Info.plist 里 UIApplicationSupportsMultipleScenes = false：
//    `activateSceneSession` 在默认构建里会报错（错误写进 duo-split.json 的 error），这个调试件只在「多窗口打开」的变体构建里有效。
//  ⚠️ 两半都是我们自己的 App（router 只有一个，两边显示同一页）；系统时间和状态只在右边那个场景的条上（实测右场景有 84 × 124 的
//    状态占位、左场景没有）。真的「和另一个 App 分屏」时我们这一半的几何应当一样，但没法在这台机上直接验（拖不动 home 条）。
//  ⚠️ 姿态读数也只有一份（两个场景的探针都往同一个 `STLayoutModel` 里写）：盖上占位之后摘掉被盖那一半的探针（`postureFromVisibleHalf`），
//    不然左半会照右半的读数排（第 5 轮以前存档的 163 / 236 四格在折痕一侧就是这么来的，`docs/v7/duo/RULINGS.md` G8-8）。
//

#if DEBUG
import SwiftUI
import UIKit

enum DuoSplit {

    static var placement: String? {
        guard let k = UserDefaults.standard.string(forKey: "v7DuoProbeNewScene"), k == "standard" || k == "prominent" else { return nil }
        return k
    }
    static var coverSide: String? {
        guard let k = UserDefaults.standard.string(forKey: "v7DuoProbeCover"), k == "left" || k == "right" else { return nil }
        return k
    }

    @MainActor private static var originalSession: UISceneSession?
    @MainActor private static var requested = false
    @MainActor private static var coverWindow: UIWindow?
    @MainActor private static var lastError: String?
    @MainActor private static var ticks = 0
    @MainActor private static var timer: Timer?

    @MainActor
    static func installIfRequested() {
        guard let placement else { return }
        NotificationCenter.default.addObserver(forName: UIScene.didActivateNotification, object: nil, queue: .main) { note in
            let scene = note.object as? UIWindowScene
            MainActor.assumeIsolated { sceneActivated(scene, placement: placement) }
        }
    }

    @MainActor
    private static func sceneActivated(_ scene: UIWindowScene?, placement: String) {
        guard let scene else { return }
        if originalSession == nil { originalSession = scene.session }
        guard requested == false else { return }
        requested = true
        // 上几趟留下的、没连着的场景会话先清掉（每趟都要一个新场景，不清会在 App 切换器里越攒越多）
        for s in UIApplication.shared.openSessions where s.scene == nil {
            UIApplication.shared.requestSceneSessionDestruction(s, options: nil, errorHandler: nil)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { MainActor.assumeIsolated { request(placement) } }
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
            MainActor.assumeIsolated {
                ticks += 1
                writeStatus()
                if ticks >= 40 { timer?.invalidate(); timer = nil }
            }
        }
    }

    @MainActor
    private static func request(_ placement: String) {
        let options = UIWindowScene.ActivationRequestOptions()
        if placement == "prominent" { options.placement = .prominent() } else { options.placement = .standard() }
        let request = UISceneSessionActivationRequest(role: .windowApplication, options: options)   // Swift 里是值类型
        UIApplication.shared.activateSceneSession(for: request) { error in
            let text = String(describing: error)
            Task { @MainActor in lastError = text; writeStatus() }
        }
    }

    @MainActor
    private static func writeStatus() {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let foreground = scenes.filter { $0.activationState == .foregroundActive || $0.activationState == .foregroundInactive }
        let screenWidth = scenes.first?.screen.bounds.width ?? 0
        let sideBySide = foreground.count == 2
            && foreground.allSatisfy { $0.effectiveGeometry.coordinateSpace.bounds.width < screenWidth - 1 }
        var bySide: [String: UIWindowScene] = [:]
        var items: [DuoJSON] = []
        for s in scenes {
            let size = s.effectiveGeometry.coordinateSpace.bounds.size
            var edge = "n/a(<27.1)"
            if #available(iOS 27.1, *) { edge = edgeName(s.traitCollection.verticalBarEdge) }
            if foreground.contains(s) {
                if edge == "leading" { bySide["left"] = s } else if edge == "trailing" { bySide["right"] = s }
            }
            items.append(.object([("role", .str(s.session == originalSession ? "original" : "new")), ("key", .str(DuoProbe.sceneKey(s))),
                                  ("w", .num(size.width)), ("h", .num(size.height)), ("verticalBarEdge", .str(edge)),
                                  ("foreground", .bool(foreground.contains(s)))]))
        }
        if sideBySide, coverWindow == nil, let side = coverSide, let target = bySide[side] { attachCover(to: target) }
        if let covered = coverWindow?.windowScene, STPostureProbeWindow.shared?.probeWindow(in: covered) != nil {
            postureFromVisibleHalf(covered: covered, visible: foreground.filter { $0 !== covered })
        }
        let json = DuoJSON.object([
            ("sideBySide", .bool(sideBySide)),
            ("cover", coverSide.map { .str($0) } ?? .null),
            ("coveredScene", coverWindow?.windowScene.map { .str(DuoProbe.sceneKey($0)) } ?? .null),
            ("error", lastError.map { .str($0) } ?? .null),
            ("scenes", .arr(items)),
        ])
        if let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
            try? (json.rendered + "\n").data(using: .utf8)?.write(to: docs.appendingPathComponent("duo-split.json"))
        }
        if DuoProbe.isRequested { DuoProbeModel.shared.set("split", json) }
    }

    @MainActor
    private static func attachCover(to scene: UIWindowScene) {
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .normal + 2   // 比探针窗口（normal + 1）还高
        window.rootViewController = UIHostingController(rootView: DuoSplitPlaceholder())
        window.isHidden = false            // 不抢 key：键盘焦点留在 App 自己的窗口
        coverWindow = window
    }

    /// 两半都是我们自己的 App，共用一份姿态读数（`financeApp` 只建一个 `STLayoutModel`，每个场景一个探针都往里写），
    /// 谁最后交读数两个窗口就照谁排：实测（第 5 轮 E1，8 趟，卸载重装 / 不卸载交替）最后写的都是右半，左半于是照右半的读数排、四格跑到折痕那一侧（第 5 轮查明，
    /// `1.1-材料/折叠屏/第5轮/分屏翻转-分析.md`）。盖住的那一半是「另一个 App」，不该再写：摘掉它的探针；露着那一半的探针摘了重装，
    /// 把它现在的读数重交一遍（新探针 `onChange(initial: true)`），0.35 s 后两个窗口都照露着这一半排 = 真分屏里我们只有一个场景时的样子。
    /// 每拍 `writeStatus` 都查一次：被盖那一半的探针要是后装上（场景晚激活），照样摘掉、露着那一半再重交一次。
    @MainActor
    private static func postureFromVisibleHalf(covered: UIWindowScene, visible: [UIWindowScene]) {
        guard let installer = STPostureProbeWindow.shared else { return }
        installer.detach(from: covered)
        for scene in visible {
            installer.detach(from: scene)
            installer.attach(to: scene)
        }
    }

    @available(iOS 27.1, *)
    private static func edgeName(_ e: UIVerticalBarEdge) -> String {
        switch e {
        case .leading: return "leading"
        case .trailing: return "trailing"
        case .unspecified: return "unspecified"
        @unknown default: return "raw\(e.rawValue)"
        }
    }
}

/// 「另一个 App」占位（照稿图 163 右半边的意思：一个标题、一行小字、三块灰条；系统色，不用 ST 设计层）。
private struct DuoSplitPlaceholder: View {
    var body: some View {
        let zh = V7LaunchOptions.lang != "en"
        ZStack(alignment: .topLeading) {
            Color(uiColor: .secondarySystemBackground).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 12) {
                Text(verbatim: zh ? "另一个 App" : "Another app").font(.system(size: 22, weight: .bold))
                Text(verbatim: zh ? "D0 分屏占位：这一半是系统里的另一个 App" : "D0 split placeholder: another app takes this half")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                ForEach(0..<3, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 4).fill(Color(uiColor: .tertiarySystemFill)).frame(height: 56)
                }
            }
            .padding(24)
        }
    }
}
#endif
