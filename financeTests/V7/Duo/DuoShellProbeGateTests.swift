//
//  DuoShellProbeGateTests.swift
//  financeTests · iPhone Duo 适配 第 ③ 轮 · 探针的闸接上安装器（`STPostureProbeWindow` 的 `sceneReading`，契约 §13.13）
//
//  普通 iPhone 上不建探针窗口、不跑探针，`STLayoutModel` 直接留在手机；折叠屏（闸说装）上照旧。
//  测试宿主就是 App 本身、模拟器是 iPhone 17 Pro，所以：
//    · 「真读数」那两条读的是真场景：场景特征是 compact + unspecified、App 自己（`financeApp.init` 装的）那个安装器一个窗口也没建；
//    · 其余几条给安装器注入读数（`sceneReading`，默认读真场景、只给测试用）：喂手机那组 ⇒ 场景里窗口数不变、探针没跑、族仍是手机；
//      喂折叠屏那几组 ⇒ 探针窗口照旧建、探针照旧装、读数照旧写进模型（场景是真的手机，读到的就是手机的读数，所以族仍是手机，不是这条要钉的）；
//      先说不、后来才说装 ⇒ 下一次 `didActivate` 装上；装上之后闸再说不也不拆。
//  判据本身（五组读数 → 装不装）在 `STPostureGateTests`；放法 / key / 点击 / 断开四件在 `DuoShellProbeWindowTests`（那一份也改成喂折叠屏的读数）。
//

import Testing
import Foundation
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("D4 · 探针的闸接上安装器（手机不建窗口、折叠屏照旧）", .serialized, .v7Serial)
struct DuoShellProbeGateTests {

    private func activeScene() throws -> UIWindowScene {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return try #require(scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first)
    }

    private func probeWindowCount(_ scene: UIWindowScene) -> Int {
        scene.windows.filter { $0 is STPostureProbeUIWindow }.count
    }

    /// 可变的读数（装之前每次都会读，测「先说不、后来才说装」）。
    @MainActor
    private final class ReadingBox {
        var reading: STPostureGateReading
        init(_ reading: STPostureGateReading) { self.reading = reading }
    }

    // MARK: 真场景

    @Test("真读数：这台宿主（iPhone 17 Pro 模拟器）的场景特征是 compact + 没有竖条 ⇒ 闸说不装")
    func realSceneReadsAsPhone() throws {
        let scene = try activeScene()
        let reading = STPostureGate.reading(of: scene)
        #expect(reading == .phone, "场景特征该是 compact + unspecified")
        #expect(STPostureGate.shouldInstall(reading) == false)
    }

    @Test("App 自己的安装器（financeApp.init 装的）在手机上什么都没建：没有探针窗口、没有读数、族是手机")
    func appOwnInstallerBuiltNothingOnPhone() throws {
        let scene = try activeScene()
        let shared = try #require(STPostureProbeWindow.shared)
        #expect(shared.count == 0)
        #expect(shared.probeWindow(in: scene) == nil)
        #expect(shared.probeView(in: scene) == nil)
        #expect(probeWindowCount(scene) == 0, "场景里不该有探针窗口")
        #expect(shared.model.family == .phone)
        #expect(shared.model.posture == nil)
        #expect(shared.model.inputs == nil, "探针没跑 ⇒ 模型里没有读数")
    }

    // MARK: 注入读数

    @Test("喂手机那组特征：场景里窗口数不变、探针没装没跑、族仍是手机")
    func phoneReadingBuildsNothing() async throws {
        let scene = try activeScene()
        let before = scene.windows.count
        let model = STLayoutModel()
        let installer = STPostureProbeWindow(model: model, sceneReading: { _ in .phone })
        installer.start()                                                         // 场景已连着 ⇒ start 里就会 attach 一次（同步的）
        defer { installer.stop() }
        // 窗口数只在这一刻数：`start` 返回时没有 await，场景里的窗口数是确定的；后面等的那 1.2 秒里，整套测试别的东西（别的套件留下的弹层、系统的窗口）也可能动窗口数，
        // 整套里量到过一次 before 2 → 3，那一个不是探针（下面数探针窗口是 0）。
        #expect(scene.windows.count == before, "窗口数该不变")
        NotificationCenter.default.post(name: UIScene.didActivateNotification, object: scene)
        // 探针要是装了，读数 2 秒内会写进模型（DuoShellProbeWindowTests 量到的）；这里等 1.2 秒，什么都不该发生。
        try await Task.sleep(for: .milliseconds(1200))
        #expect(installer.count == 0)
        #expect(installer.probeWindow(in: scene) == nil)
        #expect(installer.probeView(in: scene) == nil)
        #expect(probeWindowCount(scene) == 0, "场景里不该有探针窗口（didActivate 之后也没有）")
        #expect(model.inputs == nil, "探针没跑")
        #expect(model.family == .phone)
        #expect(model.posture == nil)
    }

    @Test("喂折叠屏那几组特征：探针窗口照旧建、探针照旧装、读数照旧写进模型",
          arguments: [
            STPostureGateReading(barEdge: .trailing, horizontalSizeClass: .compact),      // 外屏（实测）
            STPostureGateReading(barEdge: .leading, horizontalSizeClass: .compact),       // 分屏左
            STPostureGateReading(barEdge: .unspecified, horizontalSizeClass: .regular),   // 内屏竖（推断）
            STPostureGateReading(barEdge: .unspecified, horizontalSizeClass: .unspecified), // 还没定
          ])
    func duoReadingInstallsAsBefore(_ reading: STPostureGateReading) async throws {
        let scene = try activeScene()
        let before = scene.windows.count
        let model = STLayoutModel()
        let installer = STPostureProbeWindow(model: model, sceneReading: { _ in reading })
        installer.start()
        defer { installer.stop() }
        #expect(installer.count == 1)
        #expect(installer.probeWindow(in: scene) != nil, "默认放法 .window：该建一个探针窗口")
        #expect(scene.windows.count == before + 1, "窗口数该多一个")
        let arrived = await D3bHost.waitUntil { model.inputs != nil }
        #expect(arrived, "探针装好之后读数该在 2 秒内写进模型")
        if let inputs = model.inputs {
            #expect(inputs.size.width > 0 && inputs.size.height > 0)
        }
    }

    @Test("先说不、后来才说装：下一次 didActivate 装上；装上之后闸再说不也不拆")
    func gateIsReadUntilInstalled() async throws {
        let scene = try activeScene()
        let box = ReadingBox(.phone)
        let model = STLayoutModel()
        let installer = STPostureProbeWindow(model: model, sceneReading: { _ in box.reading })
        installer.start()
        defer { installer.stop() }
        #expect(installer.count == 0)

        box.reading = STPostureGateReading(barEdge: .trailing, horizontalSizeClass: .compact)
        NotificationCenter.default.post(name: UIScene.didActivateNotification, object: scene)
        let installed = await D3bHost.waitUntil { installer.count == 1 }
        #expect(installed, "读数变成折叠屏之后，下一次 didActivate 该装上")

        box.reading = .phone
        NotificationCenter.default.post(name: UIScene.didActivateNotification, object: scene)
        try await Task.sleep(for: .milliseconds(300))
        #expect(installer.count == 1, "装过就不拆：族粘住，闸只管装不装")
        #expect(installer.probeWindow(in: scene) != nil)
    }
}
