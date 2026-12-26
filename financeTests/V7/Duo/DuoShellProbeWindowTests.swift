//
//  DuoShellProbeWindowTests.swift
//  financeTests · iPhone Duo 适配 D4（壳）· 树外的姿态探针（`STPostureProbeWindow`）量四件
//
//  测试宿主就是 App 本身（`financeApp.init` 在测试进程里跑过；模拟器是普通 iPhone，第 ③ 轮起 App 自己那个安装器被闸拦下、没装探针窗口，见 `DuoShellProbeGateTests`），
//  所以先数现在场景里有几个窗口、各是什么，再造自己的安装器（另一个 `STLayoutModel`，**注入折叠屏那一组场景特征让闸放行**）来量，
//  两种放法（`.window` 独立窗口 / `.subview` 退路）各量一遍：
//   1. 老写法会不会拿到探针窗口：仓库里 6 处 `scene.keyWindow ?? scene.windows.first`（`ExportBackupSheet`、`LedgerShare`、`ExportEngine+U10`、`BankInput`、`DayRoutePage`、`StoreKitSubscriptionService`）。
//      量：`scene.keyWindow` 是不是探针、`scene.windows.first` 是不是探针。**默认放法**的这两条是断言（都不是）；另一种放法只记。
//   2. 读数对不对：探针 2 秒内把读数交给 model —— 场景 402 × 874、安全区 上 62 / 左 0 / 下 34 / 右 0、没有竖条、没有 division、一条 occlusion (0, 0, 402 × 54) active ⇒ 族 phone。
//   3. 不当 key、不接点击、读屏藏掉：`isKeyWindow == false`（装完、App 窗口 `makeKey` 之后都是）、`isUserInteractionEnabled == false`、`accessibilityElementsHidden == true`、
//      `windowLevel < .normal`（`.subview` 放法：子视图不接点击、读屏藏掉、在 App 窗口的最底下）。
//   4. 场景断开会收掉：手动发一次 `UIScene.didDisconnectNotification`（object = 那个场景）之后，安装器里那一个没了、窗口 `isHidden`（`.subview`：子视图摘下来）。
//      这条通知 App 自己那个安装器也听得到：它在手机上本来就没装，收掉等于什么都没发生；测完再发一次 `didActivate`，它仍然是 0 个（闸还是拦着）。
//  只记不断言的三样（状态栏样式 / 键盘 / 截图）的依据写在附件 `probe-window-<放法>.txt` 末尾。
//

import Testing
import Foundation
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("D4 · 探针窗口（树外的姿态探针）", .serialized, .v7Serial)
struct DuoShellProbeWindowTests {

    private func activeScene() throws -> UIWindowScene {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return try #require(scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first)
    }

    private func describe(_ window: UIWindow, probe: UIWindow?) -> String {
        let root = window.rootViewController.map { String(describing: type(of: $0)) } ?? "nil"
        let tag = window === probe ? "【探针】" : ""
        return "\(tag)\(type(of: window))，level \(window.windowLevel.rawValue)，isKey \(window.isKeyWindow)，isHidden \(window.isHidden)，root \(root)，frame \(window.frame)"
    }

    private func listWindows(_ scene: UIWindowScene, probe: UIWindow?) -> [String] {
        scene.windows.enumerated().map { "  windows[\($0.offset)]：\(describe($0.element, probe: probe))" }
    }

    private func same(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) < 0.01 }

    private func rectText(_ r: CGRect) -> String { "(\(r.minX), \(r.minY), \(r.width), \(r.height))" }

    @Test func windowPlacement() async throws {
        try await measure(.window)
    }

    @Test func subviewPlacement() async throws {
        try await measure(.subview)
    }

    private func measure(_ placement: STPostureProbeWindow.Placement) async throws {
        let scene = try activeScene()
        let isDefault = placement == STPostureProbeWindow.defaultPlacement
        let tag = placement == .window ? "window" : "subview"
        var lines: [String] = ["放法 .\(tag)（默认放法 = .\(STPostureProbeWindow.defaultPlacement == .window ? "window" : "subview")）"]

        // 现状：App 自己装的那一个也在
        let appProbe = STPostureProbeWindow.shared?.probeWindow(in: scene)
        lines.append("先数：装之前场景里有 \(scene.windows.count) 个窗口（App 自己装的探针窗口 \(appProbe == nil ? "没有" : "有")）：")
        lines += listWindows(scene, probe: appProbe)
        let statusBefore = (scene.statusBarManager?.isStatusBarHidden, scene.statusBarManager?.statusBarFrame)
        let before = scene.windows.count

        // 自己的安装器（另一个 model）
        let model = STLayoutModel()
        let installer = STPostureProbeWindow(model: model, placement: placement,
                                             sceneReading: { _ in STPostureGateReading(barEdge: .trailing, horizontalSizeClass: .compact) })   // 折叠屏外屏那一组（实测）：闸放行
        installer.start()
        defer { installer.stop() }
        let mine: UIWindow? = installer.probeWindow(in: scene)
        let mineView: UIView? = installer.probeView(in: scene)
        lines.append("装了之后：场景里 \(scene.windows.count) 个窗口，安装器记着 \(installer.count) 个：")
        lines += listWindows(scene, probe: mine)

        // 1. 老写法会不会拿到探针窗口
        let key = scene.keyWindow
        let first = scene.windows.first
        let probeSet: [UIWindow] = [mine, appProbe].compactMap { $0 }
        let keyIsProbe = key.map { k in probeSet.contains { $0 === k } } ?? false
        let firstIsProbe = first.map { f in probeSet.contains { $0 === f } } ?? false
        lines.append("1. scene.keyWindow = \(key.map { describe($0, probe: mine) } ?? "nil")；是探针吗：\(keyIsProbe)")
        lines.append("   scene.windows.first = \(first.map { describe($0, probe: mine) } ?? "nil")；是探针吗：\(firstIsProbe)")
        if isDefault {
            #expect(!keyIsProbe, "默认放法：scene.keyWindow 不该是探针窗口")
            #expect(!firstIsProbe, "默认放法：scene.windows.first 不该是探针窗口（要是它是，就该改用 .subview 退路）")
        }
        if placement == .subview {
            #expect(scene.windows.count == before, "退路不另开窗口：窗口数该不变（\(before)），量到 \(scene.windows.count)")
        } else {
            #expect(mine != nil, "独立窗口放法：安装器该装好一个窗口")
        }

        // 2. 读数
        let arrived = await D3bHost.waitUntil { model.inputs != nil }
        lines.append("2. 2 秒内读数到了：\(arrived)")
        if let inputs = model.inputs {
            let occlusion = inputs.occlusions.first
            lines.append("   family \(model.family)，size \(inputs.size)，safe 上 \(inputs.safe.top) 左 \(inputs.safe.leading) 下 \(inputs.safe.bottom) 右 \(inputs.safe.trailing)，barEdge \(String(describing: inputs.barEdge))，"
                         + "divisions \(inputs.divisions.map(rectText))，occlusions \(inputs.occlusions.map { "\(rectText($0.frame)) active=\($0.isActive)" })，sawHinge \(inputs.sawHinge)")
            #expect(model.family == .phone, "读数该判成手机")
            #expect(same(inputs.size.width, 402) && same(inputs.size.height, 874), "场景该是 402 × 874，量到 \(inputs.size)")
            #expect(same(inputs.safe.top, 62) && same(inputs.safe.leading, 0) && same(inputs.safe.bottom, 34) && same(inputs.safe.trailing, 0),
                    "安全区该是 上 62 / 左 0 / 下 34 / 右 0，量到 \(inputs.safe)")
            #expect(inputs.barEdge == nil, "手机没有竖条")
            #expect(inputs.divisions.isEmpty, "手机没有 division")
            #expect(inputs.occlusions.count == 1, "该只有一条 occlusion，量到 \(inputs.occlusions.count)")
            if let o = occlusion {
                #expect(same(o.frame.minX, 0) && same(o.frame.minY, 0) && same(o.frame.width, 402) && same(o.frame.height, 54) && o.isActive,
                        "occlusion 该是 (0, 0, 402 × 54) active，量到 \(rectText(o.frame)) active=\(o.isActive)")
            }
        } else {
            Issue.record("探针 2 秒内没把读数交给 model（放法 .\(tag)）")
        }

        // 3. 不当 key、不接点击、读屏藏掉
        let appWindow = scene.windows.first { w in !probeSet.contains { $0 === w } && w.windowLevel == .normal && w.rootViewController != nil }
        if let mine {
            lines.append("3. 探针窗口：isKeyWindow \(mine.isKeyWindow)，canBecomeKey \(mine.canBecomeKey)，isUserInteractionEnabled \(mine.isUserInteractionEnabled)，"
                         + "accessibilityElementsHidden \(mine.accessibilityElementsHidden)，windowLevel \(mine.windowLevel.rawValue)（.normal = \(UIWindow.Level.normal.rawValue)），isHidden \(mine.isHidden)")
            #expect(!mine.isKeyWindow, "装完不是 key window")
            #expect(!mine.canBecomeKey)
            #expect(!mine.isUserInteractionEnabled)
            #expect(mine.accessibilityElementsHidden)
            #expect(mine.windowLevel.rawValue < UIWindow.Level.normal.rawValue)
            #expect(!mine.isHidden, "探针窗口要是显示着的（读数才来）")
            appWindow?.makeKey()
            lines.append("   App 窗口 makeKey 之后：探针 isKeyWindow \(mine.isKeyWindow)，App 窗口 isKeyWindow \(appWindow?.isKeyWindow ?? false)")
            #expect(!mine.isKeyWindow, "App 窗口 makeKey 之后探针窗口也不是 key")
        }
        if let mineView {
            lines.append("3. 探针子视图：在 App 窗口里的下标 \(appWindow.flatMap { w in w.subviews.firstIndex { $0 === mineView } }.map(String.init) ?? "不在")，"
                         + "isUserInteractionEnabled \(mineView.isUserInteractionEnabled)，accessibilityElementsHidden \(mineView.accessibilityElementsHidden)，frame \(mineView.frame)")
            #expect(!mineView.isUserInteractionEnabled)
            #expect(mineView.accessibilityElementsHidden)
            #expect(appWindow?.subviews.first === mineView, "退路：探针的 hosting view 该是 App 窗口最底下的子视图")
            if let appWindow { #expect(mineView.frame == appWindow.bounds, "铺满窗口：\(mineView.frame) 对 \(appWindow.bounds)") }
        }

        // 4. 场景断开会收掉
        NotificationCenter.default.post(name: UIScene.didDisconnectNotification, object: scene)
        let gone = await D3bHost.waitUntil { installer.count == 0 }
        lines.append("4. 发 didDisconnect 之后：安装器记着 \(installer.count) 个（该是 0）；探针窗口 isHidden \(mine?.isHidden.description ?? "—")；探针子视图 superview \(mineView.map { $0.superview == nil ? "nil" : "还在" } ?? "—")")
        #expect(gone, "场景断开 ⇒ 记录里那一个该没了")
        if let mine { #expect(mine.isHidden, "场景断开 ⇒ 探针窗口该 isHidden") }
        if let mineView { #expect(mineView.superview == nil, "场景断开 ⇒ 探针子视图该摘下来") }

        // App 自己那个安装器也听到了同一条 didDisconnect；它在手机上没装过，补发 didActivate 之后仍然是 0 个（闸拦着）
        let appHad = STPostureProbeWindow.shared?.count ?? -1
        NotificationCenter.default.post(name: UIScene.didActivateNotification, object: scene)
        try? await Task.sleep(for: .milliseconds(300))
        lines.append("   补发 didActivate：App 自己那个安装器 发之前记着 \(appHad) 个、发之后 \(STPostureProbeWindow.shared?.count ?? -1) 个（手机上该是 0）")
        #expect(appHad == 0 && (STPostureProbeWindow.shared?.count ?? -1) == 0, "App 自己的安装器在手机上该一直是 0 个")

        // 只记不断言：状态栏 / 键盘 / 截图
        let statusAfter = (scene.statusBarManager?.isStatusBarHidden, scene.statusBarManager?.statusBarFrame)
        lines.append("只记不断言：")
        lines.append("  状态栏：装之前 hidden \(String(describing: statusBefore.0)) frame \(String(describing: statusBefore.1))；装之后 hidden \(String(describing: statusAfter.0)) frame \(String(describing: statusAfter.1))（量到的）。"
                     + "依据：状态栏样式 / 显隐由 App 窗口那一边的根控制器定，探针窗口在底下且全透明、不当 key（读 UIKit 头文件 UIViewController 的 preferredStatusBarStyle 一族；没在 Duo 上量）。")
        lines.append("  键盘：没量。依据：键盘画在系统自己的窗口里（高于 App 窗口），第一响应者在 App 窗口；探针窗口不当 key、没有输入框，不会成为键盘的目标。")
        lines.append("  截图：没量。依据：simctl 截图是合成的整屏，探针窗口在不透明的 App 窗口底下，拍不进去；退路的子视图也在根视图后面。")
        let text = lines.joined(separator: "\n") + "\n"
        print(text)
        Attachment.record(text, named: "probe-window-\(tag).txt")
    }
}
