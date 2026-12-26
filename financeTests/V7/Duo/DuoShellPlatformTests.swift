//
//  DuoShellPlatformTests.swift
//  financeTests · iPhone Duo 适配 D4（壳）· 壳依赖的三条平台行为（第 0 轮探针收成的长期测试）
//
//  壳（`DuoShell`）有三处要靠 SwiftUI / UIKit 的具体行为；第 0 轮在共用的 iPhone 17 Pro 模拟器（iOS 27.2）上量过，这个文件把「壳依赖的」那几组留成长期测试：
//  以后系统一改，这几条先红。每一处量到的数都原样写进测试附件（`Attachment.record`，名字 `problem…`）和失败信息。
//
//  ① 安全区用 B 法（问题 1 的 B 组）：自定义 `Layout` 把孩子摆在场景坐标上，画布 `.ignoresSafeArea(.container)`（四边），每个孩子按「贴不贴场景的上 / 下边」
//     用 `.safeAreaPadding` 补回 62 / 34（贴顶补上 62、贴底补下 34、中间不补）。量到：孩子读到的安全区对（T 上 62 / 下 0、M 0 / 0、B 0 / 34）；
//     尊重安全区的视图（孩子本体）的框缩进（T (0, 62, 402, 238)、B (0, 574, 402, 266)），和手机上页面根的样子一样；
//     页面里 `.ignoresSafeArea(.container, edges: …)` 的子视图能扩回整格（T ② 框 (0, 0, 402, 300)、B ③ 框 (0, 574, 402, 300)）。
//  ② 掌柜层的透明根（问题 2 的 (ii)）：`ZStack { 红; NavigationStack(path:) { Color.clear + .toolbar(.hidden, for: .navigationBar)
//     + .containerBackground(.clear, for: .navigation) } }`，栈外 `.allowsHitTesting(!path.isEmpty)`：path 空 = 红（看穿）、`[1]` 后 0.6 秒 = 蓝、退回 `[]` 后 0.6 秒 = 红。
//  ③ 掌柜条的焦点（问题 3 的 (a) 两条）：壳在 `STKeeperBar` 外面套 `.focused($barFocused)`，双向都通：`outer = true` ⇒ 字段成为 first responder、`false` ⇒ 放掉；
//     UIKit 让字段拿到 / 放掉焦点 ⇒ `outer` 跟着变。不改 `STKeeperBar`（设计层）。
//
//  第 0 轮对照组量到的（2026-11-17 UTC，xcresult `v7-ai-w2-072341`；这些组测试已删，数留在这里，选 B 法不选它们的依据）：
//   · 问题 1 A「横向接管」（画布只 `.ignoresSafeArea(.container, edges: .horizontal)`，originY 62 摆孩子）：画布自己上 62 / 下 34、框 (0, 62, 402, 778)；
//     三个孩子（含超出画布底边的 B 格）读到的安全区全是 0 / 0，框都对（T (0, 0, 402, 300)、M (0, 300, 402, 274)、B (0, 574, 402, 300)）；
//     T ② minY 0、B ③ maxY 874（`.ignoresSafeArea` 照样能扩到场景边）。⇒ 孩子读不到安全区，T 和 B 不知道自己贴边。
//   · 问题 1 C「全接管、不补」：画布 (0, 0, 402, 874)，十处读数安全区全是 0 / 0，框都对。⇒ 全接管之后什么安全区都不给，必须靠补。
//   · 问题 2 (i)（只有 `Color.clear` + 隐藏导航栏）：path 空时 (201, 437) 与 (20, 100) 都是 rgba(255, 255, 255, 255) ——栈是白色不透明的（不是红）；
//     `[1]` 后 0.6 秒 (201, 437) = (0, 136, 255)、(20, 100) = (0, 135, 253)（蓝）；退回 `[]` 后仍是白（不是红）。
//   · 问题 2 (iii)（(ii) 再加栈外 `.background(Color.clear)`）：和 (ii) 逐点相同（红 (255, 56, 60)、蓝 (0, 136, 255) / (0, 135, 253)），没有区别。
//   · 问题 3 (b)（不碰 SwiftUI 焦点，条背景里一个 `UIViewRepresentable` 在窗口视图树里找「全局框中心落在自己框里的 `UITextField`」）：
//     找得到（类名 `SwiftUI.UIKitTextField`，继承链 → UITextField → UIControl → UIView → UIResponder → NSObject）；字段全局框 (79, 440, 206, 22)、整个落在条的框 (14, 422, 374, 58) 里；
//     `becomeFirstResponder()` 返回 true、`isFirstResponder` 为 true，`UITextField.textDidBeginEditingNotification` 收到 1 次、`object` 就是这个字段；
//     `resignFirstResponder()` 返回 true、不再是 first responder，`textDidEndEditingNotification` 收到 1 次、`object` 同样是它。（这条路也通，壳不用它。）
//
//  取值：几何的期望数（402 × 874、安全区 上 62 / 下 34、三个矩形 300 / 274 / 300 高）是 iPhone 17 Pro 模拟器（共用机）的数；
//  每条测试开头先核窗口真的是这几个数，不是就红（免得换了机器还拿这些期望去比）。
//  ⚠️ 窗口根上不 `.ignoresSafeArea()`：窗口 = 整个场景（原点 (0,0)），这样窗口有真的上 / 下安全区。
//

import Testing
import Foundation
import SwiftUI
import UIKit
@testable import finance

// MARK: - 挂载 / 取图 / 汇报的小工具

@MainActor
private enum ProbeWindow {
    /// 把一棵视图装进真 `UIWindow`（盖在当前场景上）。窗口 = 整个场景大小、原点 (0,0)，根上不忽略安全区。
    /// `makeKey`：问题 3 用（真 App 里壳所在的窗口就是 key window，first responder 的行为要在 key window 里量）。
    static func mount<V: View>(_ root: V, makeKey: Bool = false) throws -> UIWindow {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = try #require(scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: scene.screen.bounds.size)
        let vc = UIHostingController(rootView: root)
        vc.view.backgroundColor = .clear
        window.rootViewController = vc
        if makeKey { window.makeKeyAndVisible() } else { window.isHidden = false }
        window.layoutIfNeeded()
        return window
    }

    static func unmount(_ window: UIWindow) {
        window.endEditing(true)
        window.isHidden = true
        window.rootViewController = nil
    }

    /// 每 50 ms 看一次，最多等 `seconds` 秒；到时条件还不成立返回 false。
    static func waitUntil(_ seconds: Double = 2, _ condition: @MainActor () -> Bool) async -> Bool {
        let steps = Int(seconds * 20)
        for _ in 0..<steps {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return condition()
    }

    /// 取窗口当前画面（scale 1，点 = 像素）。
    static func snapshot(_ window: UIWindow) -> UIImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(bounds: window.bounds, format: format)
        var ok = false
        let image = renderer.image { _ in
            ok = window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        return ok ? image : nil
    }

    /// 取图上一个点的 RGBA（0–255）。
    static func pixel(_ image: UIImage, x: Int, y: Int) -> (r: Int, g: Int, b: Int, a: Int)? {
        guard let cg = image.cgImage, x >= 0, y >= 0, x < cg.width, y < cg.height else { return nil }
        var px = [UInt8](repeating: 0, count: 4)
        let space = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(cg, in: CGRect(x: -x, y: -(cg.height - 1 - y), width: cg.width, height: cg.height))
        return (Int(px[0]), Int(px[1]), Int(px[2]), Int(px[3]))
    }
}

private func num(_ v: CGFloat) -> String { String(format: "%.2f", Double(v)) }
private func rect(_ r: CGRect) -> String { "(\(num(r.minX)), \(num(r.minY)), \(num(r.width)), \(num(r.height)))" }
private func near(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) < 0.01 }
private func nearRect(_ a: CGRect, _ b: CGRect) -> Bool {
    near(a.minX, b.minX) && near(a.minY, b.minY) && near(a.width, b.width) && near(a.height, b.height)
}

/// 一条测试里量到的所有数：逐行记下（`line` 记事实、`expect` 记「期望 + 实数」），收尾时整份进附件，没达到期望的逐条 `Issue.record`。
@MainActor
private final class Report {
    private(set) var lines: [String] = []
    private(set) var misses: [String] = []

    func line(_ s: String) { lines.append(s) }

    func expect(_ ok: Bool, _ what: String, got: String) {
        lines.append("\(ok ? "符合" : "不符") · \(what) —— 实测：\(got)")
        if !ok { misses.append("\(what) —— 实测：\(got)") }
    }

    func finish(named name: String) {
        let text = lines.joined(separator: "\n") + "\n"
        print(text)
        Attachment.record(text, named: name)
        for m in misses { Issue.record("\(m)") }
    }

    /// 窗口本身是不是假定的那台机（402 × 874、安全区 上 62 / 下 34）。
    func environment(_ window: UIWindow) {
        let s = window.safeAreaInsets
        let sceneBounds = window.windowScene?.screen.bounds ?? .zero
        line("环境：iOS \(UIDevice.current.systemVersion)，\(UIDevice.current.model)，场景 \(rect(sceneBounds))，窗口 \(rect(window.frame))，"
             + "窗口安全区 上 \(num(s.top)) / 下 \(num(s.bottom)) / 左 \(num(s.left)) / 右 \(num(s.right))，scale \(num(window.traitCollection.displayScale))")
        expect(near(window.frame.width, 402) && near(window.frame.height, 874) && near(window.frame.minX, 0) && near(window.frame.minY, 0),
               "窗口 = (0, 0, 402, 874)", got: rect(window.frame))
        expect(near(s.top, 62) && near(s.bottom, 34), "窗口安全区 上 62 / 下 34", got: "上 \(num(s.top)) / 下 \(num(s.bottom))")
    }
}

// MARK: - 问题 1（B 组）：自定义 Layout 摆在场景坐标上的孩子，每个孩子补回上 / 下安全区

/// 孩子的「场景坐标」矩形（全局坐标，窗口原点就是场景原点）。
private struct ProbeRectKey: LayoutValueKey {
    static let defaultValue: CGRect = .zero
}

/// 最小的自定义 Layout：每个孩子按自己带的矩形摆（画布全接管、原点在场景原点，场景矩形就是画布坐标）。
private struct ProbeCanvas: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 402, height: 874))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for sub in subviews {
            let r = sub[ProbeRectKey.self]
            sub.place(at: CGPoint(x: bounds.minX + r.minX, y: bounds.minY + r.minY),
                      anchor: .topLeading,
                      proposal: ProposedViewSize(width: r.width, height: r.height))
        }
    }
}

/// 一次量到的东西：这个视图拿到的上 / 下安全区 + 它的全局框。
private struct ProbeReading: Equatable, Sendable {
    var top: CGFloat
    var bottom: CGFloat
    var frame: CGRect

    init(_ proxy: GeometryProxy) {
        top = proxy.safeAreaInsets.top
        bottom = proxy.safeAreaInsets.bottom
        frame = proxy.frame(in: .global)
    }
}

@MainActor @Observable
private final class ProbeBox {
    var readings: [String: ProbeReading] = [:]
    func put(_ key: String, _ r: ProbeReading) { readings[key] = r }
}

/// 一个孩子里面放三层：① 本体（读安全区 + 全局框）；② 铺满的子视图 `.ignoresSafeArea(.container, edges: .top)` 量全局框；
/// ③ 同上 `edges: .vertical`。②③ 放在 `.overlay` 里（不让它们往外扩的框影响 ① 的大小）。
private struct ProbeCell: View {
    let key: String
    let box: ProbeBox

    var body: some View {
        Color.clear
            .onGeometryChange(for: ProbeReading.self) { ProbeReading($0) } action: { box.put("\(key).1", $0) }
            .overlay {
                Color.clear
                    .onGeometryChange(for: ProbeReading.self) { ProbeReading($0) } action: { box.put("\(key).2", $0) }
                    .ignoresSafeArea(.container, edges: .top)
            }
            .overlay {
                Color.clear
                    .onGeometryChange(for: ProbeReading.self) { ProbeReading($0) } action: { box.put("\(key).3", $0) }
                    .ignoresSafeArea(.container, edges: .vertical)
            }
    }
}

/// B「全接管 + 每个孩子补回」：画布 `.ignoresSafeArea(.container)`；T 补上 62、B 补下 34、M 不补。
private struct CanvasScene: View {
    let box: ProbeBox

    static let rectT = CGRect(x: 0, y: 0, width: 402, height: 300)
    static let rectM = CGRect(x: 0, y: 300, width: 402, height: 274)
    static let rectB = CGRect(x: 0, y: 574, width: 402, height: 300)

    var body: some View {
        ProbeCanvas {
            ProbeCell(key: "T", box: box)
                .safeAreaPadding(.top, 62).safeAreaPadding(.bottom, 0)
                .layoutValue(key: ProbeRectKey.self, value: Self.rectT)
            ProbeCell(key: "M", box: box)
                .safeAreaPadding(.top, 0).safeAreaPadding(.bottom, 0)
                .layoutValue(key: ProbeRectKey.self, value: Self.rectM)
            ProbeCell(key: "B", box: box)
                .safeAreaPadding(.top, 0).safeAreaPadding(.bottom, 34)
                .layoutValue(key: ProbeRectKey.self, value: Self.rectB)
        }
        .onGeometryChange(for: ProbeReading.self) { ProbeReading($0) } action: { box.put("canvas", $0) }
        .ignoresSafeArea(.container)
    }
}

// MARK: - 问题 2（(ii)）：透明根的 NavigationStack

@MainActor @Observable
private final class StackBox {
    var path: [Int] = []
}

/// 红底 + 掌柜层那样的透明根栈：`Color.clear` + 隐藏导航栏 + `.containerBackground(.clear, for: .navigation)`，栈外 `.allowsHitTesting(!path.isEmpty)`。
private struct StackProbe: View {
    @Bindable var box: StackBox

    var body: some View {
        ZStack {
            Color.red.ignoresSafeArea()
            NavigationStack(path: $box.path) {
                Color.clear
                    .toolbar(.hidden, for: .navigationBar)
                    .containerBackground(.clear, for: .navigation)
                    .navigationDestination(for: Int.self) { _ in Color.blue.ignoresSafeArea() }
            }
            .allowsHitTesting(!box.path.isEmpty)
        }
    }
}

// MARK: - 问题 3（(a)）：真的 STKeeperBar 的焦点

@MainActor @Observable
private final class KeeperBox {
    var text = ""
    /// 测试 → 视图：把外面那个 `@FocusState outer` 设成这个值。
    var outerRequest = false
    /// 视图 → 测试：`outer` 现在读回是什么。
    var outerReadback = false
    /// 键盘条背景里那个找 `UITextField` 的 UIKit 视图（视图一出来就登记在这里；只给测试拿字段、手动 becomeFirstResponder 用）。
    @ObservationIgnored weak var finder: FinderView?
}

/// 放在键盘条的 `.background` 里（和条同一个框）的 UIKit 视图：在窗口的视图树里找「全局框的中心落在自己框里的那个 `UITextField`」。
private final class FinderView: UIView {
    func ownFrameInWindow() -> CGRect? {
        window == nil ? nil : convert(bounds, to: nil)
    }

    func findField() -> UITextField? {
        guard let window else { return nil }
        let mine = convert(bounds, to: nil)
        var hit: UITextField?
        func walk(_ v: UIView) {
            if hit != nil { return }
            if let tf = v as? UITextField {
                let f = tf.convert(tf.bounds, to: nil)
                if mine.contains(CGPoint(x: f.midX, y: f.midY)) { hit = tf; return }
            }
            for s in v.subviews { walk(s) }
        }
        walk(window)
        return hit
    }
}

private struct FieldFinder: UIViewRepresentable {
    let box: KeeperBox

    func makeUIView(context: Context) -> FinderView {
        let v = FinderView()
        v.isUserInteractionEnabled = false
        v.backgroundColor = .clear
        box.finder = v
        return v
    }

    func updateUIView(_ uiView: FinderView, context: Context) {}
}

/// 窗口中间一条 374 × 58 的真 `STKeeperBar`，外面套 `.focused($outer)`（壳要用的那条路）。
private struct KeeperProbe: View {
    @Bindable var box: KeeperBox
    @FocusState private var outer: Bool

    var body: some View {
        ZStack {
            Color.white.ignoresSafeArea()
            STKeeperBar(text: $box.text, placeholder: "probe")
                .frame(width: 374, height: 58)
                .background { FieldFinder(box: box) }
                .focused($outer)
        }
        .onChange(of: box.outerRequest) { _, v in outer = v }
        .onChange(of: outer, initial: true) { _, v in box.outerReadback = v }
    }
}

@MainActor
private func textFields(in root: UIView) -> [UITextField] {
    var out: [UITextField] = []
    func walk(_ v: UIView) {
        if let tf = v as? UITextField { out.append(tf) }
        for s in v.subviews { walk(s) }
    }
    walk(root)
    return out
}

/// 窗口里所有「是文本输入」的视图（`UITextInput` 一族）：类名、是不是 `UITextField`、是不是 first responder、全局框。
@MainActor
private func textInputSummary(in root: UIView) -> [String] {
    var out: [String] = []
    func walk(_ v: UIView) {
        if v is any UITextInput {
            let isField = v is UITextField
            out.append("\(NSStringFromClass(type(of: v)))（\(isField ? "是" : "不是") UITextField，firstResponder=\(v.isFirstResponder)，全局框 \(rect(v.convert(v.bounds, to: nil)))）")
        }
        for s in v.subviews { walk(s) }
    }
    walk(root)
    return out
}

private func classChain(_ obj: AnyObject) -> String {
    var names: [String] = []
    var c: AnyClass? = type(of: obj)
    while let k = c {
        names.append(NSStringFromClass(k))
        c = class_getSuperclass(k)
    }
    return names.joined(separator: " → ")
}

// MARK: - 测试

@MainActor
@Suite("D4 · 壳依赖的平台行为", .serialized, .v7Serial)
struct DuoShellPlatformTests {

    // MARK: ① 安全区 B 法

    private func describe(_ r: ProbeReading?) -> String {
        guard let r else { return "（没量到）" }
        return "安全区 上 \(num(r.top)) / 下 \(num(r.bottom))，全局框 \(rect(r.frame))"
    }

    @Test func safeAreaPatchedPerChildGivesPhoneLikeInsets() async throws {
        let box = ProbeBox()
        let window = try ProbeWindow.mount(CanvasScene(box: box))
        defer { ProbeWindow.unmount(window) }
        let report = Report()
        report.line("问题 1 B「全接管 + 每个孩子补回」（画布 .ignoresSafeArea(.container)；T 补上 62、B 补下 34）")
        report.environment(window)

        let keys = ["canvas", "T.1", "T.2", "T.3", "M.1", "M.2", "M.3", "B.1", "B.2", "B.3"]
        let arrived = await ProbeWindow.waitUntil { keys.allSatisfy { box.readings[$0] != nil } }
        try await Task.sleep(for: .milliseconds(400))       // 等安全区之类的后到的值落定，取最后一次
        report.expect(arrived, "10 处读数 2 秒内都到了", got: "到了 \(box.readings.count) 处")
        for key in keys {
            report.line("  \(key)：\(describe(box.readings[key]))")
        }

        func check(_ key: String, top: CGFloat? = nil, bottom: CGFloat? = nil, frame: CGRect? = nil) {
            guard let r = box.readings[key] else {
                report.expect(false, "\(key) 有读数", got: "没量到")
                return
            }
            if let top { report.expect(near(r.top, top), "\(key) 安全区上 \(num(top))", got: "上 \(num(r.top))") }
            if let bottom { report.expect(near(r.bottom, bottom), "\(key) 安全区下 \(num(bottom))", got: "下 \(num(r.bottom))") }
            if let frame { report.expect(nearRect(r.frame, frame), "\(key) 的全局框 = \(rect(frame))", got: rect(r.frame)) }
        }
        check("canvas", top: 0, bottom: 0, frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        // T：补上 62。尊重安全区的本体读到 62 / 0，框缩进到安全区里（和手机上页面根的样子一样）；② 忽略 .container 的子视图扩回整格
        check("T.1", top: 62, bottom: 0, frame: CGRect(x: 0, y: 62, width: 402, height: 238))
        check("T.2", frame: CGRect(x: 0, y: 0, width: 402, height: 300))
        // M：不补，什么都是 0
        check("M.1", top: 0, bottom: 0, frame: CGRect(x: 0, y: 300, width: 402, height: 274))
        // B：补下 34
        check("B.1", top: 0, bottom: 34, frame: CGRect(x: 0, y: 574, width: 402, height: 266))
        check("B.3", frame: CGRect(x: 0, y: 574, width: 402, height: 300))
        report.finish(named: "problem1-B-full-patched.txt")
    }

    // MARK: ② 掌柜层的透明根

    private func isRed(_ p: (r: Int, g: Int, b: Int, a: Int)?) -> Bool {
        guard let p else { return false }
        return p.r > 200 && p.g < 110 && p.b < 110
    }

    private func isBlue(_ p: (r: Int, g: Int, b: Int, a: Int)?) -> Bool {
        guard let p else { return false }
        return p.b > 200 && p.r < 80 && p.g < 170
    }

    private func rgba(_ p: (r: Int, g: Int, b: Int, a: Int)?) -> String {
        guard let p else { return "取不到" }
        return "rgba(\(p.r), \(p.g), \(p.b), \(p.a))"
    }

    @Test func transparentRootStackSeesThroughAndPushesOpaque() async throws {
        let box = StackBox()
        let window = try ProbeWindow.mount(StackProbe(box: box))
        defer { ProbeWindow.unmount(window) }
        let report = Report()
        report.line("问题 2 (ii) · 根 = Color.clear + .toolbar(.hidden, for: .navigationBar) + .containerBackground(.clear, for: .navigation)")
        report.environment(window)

        /// 取一张窗口画面，量三个点：中间 (201, 437)、左上 (20, 100)（这两个断言），右上 (380, 100)（只记录：左上那点可能落在系统返回钮上）。
        func sample(_ stage: String, wantRed: Bool) {
            guard let image = ProbeWindow.snapshot(window) else {
                report.expect(false, "\(stage)：取窗口画面", got: "drawHierarchy 失败")
                return
            }
            let center = ProbeWindow.pixel(image, x: 201, y: 437)
            let corner = ProbeWindow.pixel(image, x: 20, y: 100)
            let extra = ProbeWindow.pixel(image, x: 380, y: 100)
            let want = wantRed ? "红" : "蓝"
            let okCenter = wantRed ? isRed(center) : isBlue(center)
            let okCorner = wantRed ? isRed(corner) : isBlue(corner)
            report.expect(okCenter, "\(stage)：(201, 437) 是\(want)", got: rgba(center))
            report.expect(okCorner, "\(stage)：(20, 100) 是\(want)", got: rgba(corner))
            report.line("  \(stage)：(380, 100)（只记录，期望也是\(want)）= \(rgba(extra))")
        }

        try await Task.sleep(for: .milliseconds(500))
        sample("path 空", wantRed: true)
        box.path = [1]
        try await Task.sleep(for: .milliseconds(600))
        report.line("  path = \(box.path)")
        sample("path = [1] 等 0.6 秒后", wantRed: false)
        box.path = []
        try await Task.sleep(for: .milliseconds(600))
        report.line("  path = \(box.path)")
        sample("path 退回 [] 等 0.6 秒后", wantRed: true)
        report.finish(named: "problem2-ii-container-background.txt")
    }

    // MARK: ③ 掌柜条的焦点

    @Test func outerFocusStateDrivesTheField() async throws {
        let box = KeeperBox()
        let window = try ProbeWindow.mount(KeeperProbe(box: box), makeKey: true)
        defer { ProbeWindow.unmount(window) }
        let report = Report()
        report.line("问题 3 (a) · 条外面套 .focused($outer)")
        report.environment(window)
        report.line("  window.isKeyWindow = \(window.isKeyWindow)")

        let found = await ProbeWindow.waitUntil { box.finder?.findField() != nil }
        report.expect(found, "窗口里找得到条里的 UITextField（2 秒内）", got: "found=\(found)")
        for s in textInputSummary(in: window) { report.line("  文本输入视图：\(s)") }
        if let field = box.finder?.findField() {
            report.line("  TextField 底下的 UIKit 视图类名 = \(String(describing: type(of: field)))（NSStringFromClass = \(NSStringFromClass(type(of: field)))）")
            report.line("  类继承链：\(classChain(field))")
            report.line("  条（finder）全局框 \(rect(box.finder?.ownFrameInWindow() ?? .zero))，字段全局框 \(rect(field.convert(field.bounds, to: nil)))")
        }
        func anyFirstResponder() -> Bool { textFields(in: window).contains { $0.isFirstResponder } }
        report.line("  起始：有 UITextField 是 first responder = \(anyFirstResponder())，outer 读回 = \(box.outerReadback)")

        // 1) outer 设 true
        box.outerRequest = true
        try await Task.sleep(for: .milliseconds(600))
        let afterSet = anyFirstResponder()
        report.expect(afterSet, "outer = true 等 0.6 秒后：窗口里有 UITextField 是 first responder", got: "\(afterSet)")
        report.expect(box.outerReadback, "outer = true 等 0.6 秒后：outer 读回 true", got: "\(box.outerReadback)")

        // 2) outer 设 false（放掉焦点）
        box.outerRequest = false
        try await Task.sleep(for: .milliseconds(600))
        let afterClear = anyFirstResponder()
        report.expect(!afterClear, "outer = false 等 0.6 秒后：没有 UITextField 是 first responder", got: "有 first responder = \(afterClear)")
        report.expect(!box.outerReadback, "outer = false 等 0.6 秒后：outer 读回 false", got: "\(box.outerReadback)")

        // 3) 手动让 UITextField becomeFirstResponder，看 outer 有没有跟着变 true
        if let field = box.finder?.findField() {
            let became = field.becomeFirstResponder()
            try await Task.sleep(for: .milliseconds(300))
            report.line("  field.becomeFirstResponder() 返回 \(became)，isFirstResponder = \(field.isFirstResponder)")
            report.expect(box.outerReadback, "手动 becomeFirstResponder 等 0.3 秒后：outer 跟着变 true", got: "outer = \(box.outerReadback)")
            // 4) 手动 resign
            let resigned = field.resignFirstResponder()
            try await Task.sleep(for: .milliseconds(300))
            report.line("  field.resignFirstResponder() 返回 \(resigned)，isFirstResponder = \(field.isFirstResponder)")
            report.expect(!box.outerReadback, "手动 resignFirstResponder 等 0.3 秒后：outer 跟着变回 false", got: "outer = \(box.outerReadback)")
        } else {
            report.expect(false, "手动 becomeFirstResponder 一步", got: "找不到 UITextField，这一步没法做")
        }
        report.finish(named: "problem3a-outer-focus.txt")
    }

    @Test func uikitFirstResponderReflectsIntoOuter() async throws {
        // 干净的一次：不先碰 outer，直接 UIKit 拿焦点，看外面的 outer 知不知道。
        let box = KeeperBox()
        let window = try ProbeWindow.mount(KeeperProbe(box: box), makeKey: true)
        defer { ProbeWindow.unmount(window) }
        let report = Report()
        report.line("问题 3 (a) 干净一遍 · 不碰 outer，直接 UIKit becomeFirstResponder")
        report.environment(window)
        let found = await ProbeWindow.waitUntil { box.finder?.findField() != nil }
        report.expect(found, "窗口里找得到条里的 UITextField（2 秒内）", got: "found=\(found)")
        if let field = box.finder?.findField() {
            report.line("  起始：outer 读回 = \(box.outerReadback)，isFirstResponder = \(field.isFirstResponder)")
            let became = field.becomeFirstResponder()
            try await Task.sleep(for: .milliseconds(300))
            report.line("  becomeFirstResponder() 返回 \(became)，isFirstResponder = \(field.isFirstResponder)")
            report.expect(box.outerReadback, "UIKit 让字段拿到焦点 0.3 秒后：外面的 outer 跟着变 true", got: "outer = \(box.outerReadback)")
            _ = field.resignFirstResponder()
            try await Task.sleep(for: .milliseconds(300))
            report.expect(!box.outerReadback, "UIKit 放掉焦点 0.3 秒后：outer 回到 false", got: "outer = \(box.outerReadback)，isFirstResponder = \(field.isFirstResponder)")
        } else {
            report.expect(false, "找到字段才能继续", got: "没找到")
        }
        report.finish(named: "problem3a-uikit-into-outer.txt")
    }
}
