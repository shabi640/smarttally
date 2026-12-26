//
//  STNarrowTests.swift
//  下一版 · 小屏这一批的地基：「窄屏」判据（窗口宽 < 402，设计 DA §0 G0 第二种触发）。
//
//  钉住：
//  ① 判据本身：375（SE / 13 mini）、393（iPhone 16）、320 = 窄；402（17 Pro / 16 Pro）、440（Pro Max）、iPad 窗口 = 不窄；刚好 402 不窄、差一点就窄；
//  ② 环境值默认 false（没有根的地方当 402 及更宽 ⇒ `if narrow` 那一支走不到，原来的视图一个像素不变）；
//  ③ 根上的量法让环境值真的变：375 / 393 宽的窗口里读到 true，402 / 440 宽的读到 false，而且从系统的 `.sheet` 里读也一样（系统弹层继承环境值）。
//  排版本身（窄屏折行）看 `STFoldTests`。
//  跑法：bash scripts/v7/test.sh financeTests/STNarrowTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("窄屏判据（窗口宽 < 402）", .v7Serial)
struct STNarrowTests {

    @Test func breakpointIs402() {
        let bp: CGFloat = 402
        #expect(STNarrow.breakpoint == bp)
    }

    @Test(arguments: [320.0, 375.0, 393.0, 401.99])
    func narrowWindows(_ width: Double) {
        #expect(STNarrow.isNarrow(windowWidth: CGFloat(width)) == true)
    }

    @Test(arguments: [402.0, 402.01, 430.0, 440.0, 744.0, 1024.0])
    func notNarrowWindows(_ width: Double) {
        #expect(STNarrow.isNarrow(windowWidth: CGFloat(width)) == false)
    }

    @Test func defaultEnvironmentIsNotNarrow() {
        let env = EnvironmentValues()
        #expect(env.stNarrow == false)
    }

    // MARK: 根上的量法（UIHostingController 里真排一次）

    /// 读环境值的小视图：每次读到的值都写进盒子（起始值读的是测试宿主 App 自己的窗口，随后 `onGeometryChange` 才量到这个窗口，所以看最后一次）。
    private final class Box { var value: Bool?; var sheetValue: Bool? }
    private struct Probe: View {
        let box: Box
        var inSheet = false
        @Environment(\.stNarrow) private var narrow
        var body: some View {
            Color.clear.onChange(of: narrow, initial: true) { _, v in
                if inSheet { box.sheetValue = v } else { box.value = v }
            }
        }
    }

    /// 带一张系统 `.sheet` 的根：点开后里面也读一次。
    private struct SheetHost: View {
        let box: Box
        @State private var shown = false
        var body: some View {
            Color.clear
                .onAppear { shown = true }
                .sheet(isPresented: $shown) { Probe(box: box, inSheet: true) }
        }
    }

    private func spin(_ seconds: TimeInterval, _ host: UIViewController) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            host.view.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
    }

    private func window(width: CGFloat) -> UIWindow {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let w = scene.map { UIWindow(windowScene: $0) } ?? UIWindow(frame: .zero)
        w.frame = CGRect(x: 0, y: 0, width: width, height: 700)
        return w
    }

    private func readNarrow(windowWidth: CGFloat) -> Bool? {
        let box = Box()
        let w = window(width: windowWidth)
        let host = UIHostingController(rootView: Probe(box: box).stNarrowRoot())
        w.rootViewController = host
        w.isHidden = false
        host.view.frame = w.bounds
        spin(0.4, host)
        w.isHidden = true
        return box.value
    }

    private func readNarrowInSystemSheet(windowWidth: CGFloat) -> Bool? {
        let box = Box()
        let w = window(width: windowWidth)
        let host = UIHostingController(rootView: SheetHost(box: box).stNarrowRoot())
        w.rootViewController = host
        w.makeKeyAndVisible()
        host.view.frame = w.bounds
        spin(1.5, host)
        let v = box.sheetValue
        host.dismiss(animated: false)
        w.isHidden = true
        return v
    }

    @Test func rootMeasuresTheWindow() {
        #expect(readNarrow(windowWidth: 375) == true)
        #expect(readNarrow(windowWidth: 393) == true)
        #expect(readNarrow(windowWidth: 402) == false)
        #expect(readNarrow(windowWidth: 440) == false)
    }

    @Test func systemSheetInheritsTheValue() {
        #expect(readNarrowInSystemSheet(windowWidth: 375) == true)
        #expect(readNarrowInSystemSheet(windowWidth: 402) == false)
    }

    // MARK: 窄屏里的窄屏 `\.stTight`（题 619 A：窗口宽 < 360，不是折叠屏、不是 iPad 兼容窗口）

    @Test(arguments: [320.0, 359.99])
    func tightWindows(_ width: Double) {
        #expect(STNarrow.isTight(windowWidth: CGFloat(width), duo: false, isPadCompat: false))
    }

    /// 375（SE）、393（iPhone 16）、402、440，和刚好 360。
    @Test(arguments: [360.0, 375.0, 393.0, 402.0, 440.0])
    func notTightWindows(_ width: Double) {
        #expect(!STNarrow.isTight(windowWidth: CGFloat(width), duo: false, isPadCompat: false))
    }

    /// 折叠屏各格和 iPad 兼容窗口（410 宽）不进，再窄也不进。
    @Test(arguments: [320.0, 410.0, 466.0])
    func duoAndPadCompatAreNeverTight(_ width: Double) {
        #expect(!STNarrow.isTight(windowWidth: CGFloat(width), duo: true, isPadCompat: false))
        #expect(!STNarrow.isTight(windowWidth: CGFloat(width), duo: false, isPadCompat: true))
    }

    @Test func defaultEnvironmentIsNotTight() {
        #expect(EnvironmentValues().stTight == false)
    }

    private struct TightProbe: View {
        let box: Box
        @Environment(\.stTight) private var tight
        var body: some View {
            Color.clear.onChange(of: tight, initial: true) { _, v in box.value = v }
        }
    }

    private func readTight(windowWidth: CGFloat, duo: Bool = false) -> Bool? {
        let box = Box()
        let w = window(width: windowWidth)
        let host = UIHostingController(rootView: TightProbe(box: box).stNarrowRoot(duo: duo))
        w.rootViewController = host
        w.isHidden = false
        host.view.frame = w.bounds
        spin(0.4, host)
        w.isHidden = true
        return box.value
    }

    @Test func rootWritesTightOnlyOnTheNarrowestWindows() {
        #expect(readTight(windowWidth: 320) == true)
        #expect(readTight(windowWidth: 375) == false)
        #expect(readTight(windowWidth: 402) == false)
        #expect(readTight(windowWidth: 320, duo: true) == false)
    }
}
