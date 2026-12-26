//
//  D5PrintedShareTests.swift
//  financeTests · iPhone Duo 适配 D5（写手 2）· 出票 / 日结单在 Duo 矮格里的两处 + 分享面板的出处（契约 §4 末条、§6.3）
//
//  壳（D4）还没写出来，Duo 上的样子用「把视图装进一个 Duo 大小的真 `UIWindow`（贴屏幕底放、根上忽略安全区 = 壳里 `overlayLayer` 的写法）+ 手动设 `\.stPane`」的探针来看。
//  三种格（数都出自契约 §2.4 与 FACTS，窗口宽只能 ≤ 模拟器场景宽 402）：
//   · 内屏横 · 右格：窗口 402 × 669 + 条 `STRailSpec(edge: .trailing, width: 30.5, toolsTop: 138)` ⇒ 格宽 371.5（契约 §2.4 实测 App 格宽）；
//   · 外屏：窗口 402 × 678 + 条宽 20 ⇒ 格宽 382（toolsTop 188）；
//   · 手机：窗口 402 × 874，不设 `\.stPane`。
//
//  ① 顶上那几样（两张贴纸）画到哪一行为止：`ImageRenderer`（scale 2）在手机环境下，两次渲染（有 / 没有那两张贴纸，都带 `lead` 让小票块位置相同）做差，
//     只看出票口那一段宽度里（块的左右各 34、出票口 240 居中）差出来的最下一行，要在 N3 给 Duo 的块顶下限（贴纸底 + 6）上面；记进 `d5-printed-top-rows.txt`。
//  ② Duo 矮格里块的位置（照主线 N3 的 `STPrintedStage` + Duo 的 `topEdge`）：纯函数 `STPrintedPlace.plan(… topEdge:)`；短小票居中位置不变（和不给 `gain` 时相同）；
//     高小票（≈ 日结单）把块顶推到 `max(lead 底 + 12, 贴纸底 + 6)`、钮不出格、放不下的部分在块里滑；只有 `gain`（08 / 19 / 113）推到右上贴纸底 + 6（题 F1-b）；
//     什么都没有：上下各 24；格的左边有条时也让开；手机不推。
//  ③ 小票的影子：放得下的块不进 ScrollView、影子不裁；放不下才进 ScrollView、影子画不到钮上（真窗口取图：小票和钮之间 12 点的缝）。
//  ④ 手机逐像素回归不在这里：`D3bInputTests` 里「改之前的 body（主线 N3）抄成 `LegacyPrintedOverlay`、和现在的逐字节比」那几条，跑它就是回归；
//     这里另有一条把手机上没有 lead 的 `STPrintedStage` 和原来的 `.frame(maxWidth: .infinity, maxHeight: .infinity)` 在各种块高下逐点对拍。
//     （这一支是 N3 的一部分，从折叠屏支线 `5612c654` 的 `STPrintedColumn` 那几组测试照 N3 + `topEdge` 改写过来：支线那套 `STPrintedMetrics` 的 165 / 200 / 24 三个数没了。）
//  ⑤ `STShareSource.apply`：nil 不动；有 source 换算到 presenter 的 view；没有 popover 的控制器不崩；SwiftUI 的 `.global` 就是窗口坐标（端到端）。
//     实测（`d5-printed-share-facts.txt` / `d5-printed-share-global.txt`）：`UIActivityViewController` 在 iPhone 上 `popoverPresentationController` 非 nil（私有类
//     `_UIActivityViewControllerPresentationController`，`sourceView` 写成窗口里 VC 的根 view 读回 nil，`sourceRect` 读得回；详见 `activityControllerHasAPopoverOnPhone`）；
//     窗口 y = 274、宿主偏移 (20, 50) 时 SwiftUI `.global` 量到 (140, 310, 90, 44) = 宿主里 (120, 260) + (20, 50)，**不含窗口自己的 y** ⇒ `.global` = 窗口坐标。
//  ⑥ 渲染探针出图：真 `PrintedReceiptOverlay`（08 / 19 / 113）与 `DayClosedOverlay`（04）× 三种格 × 夜街中文 / 白天英文，
//     `drawHierarchy` scale 2，写 `/tmp/v7-design-probe/d5-printed-<08|19|113|04>-<dual|out|phone>-<dark|light>-<zh|en>.png`。
//

import Testing
import Foundation
import SwiftUI
import SwiftData
import UIKit
@testable import finance

// MARK: - 三种格 · 两种外观

enum PrintCell: String, CaseIterable, Sendable, CustomTestStringConvertible {
    case dual   // 内屏横 · 右格（窗口 402 × 669，条 30.5 ⇒ 格宽 371.5）
    case out    // 外屏（窗口 402 × 678，条 20 ⇒ 格宽 382）
    case phone  // 普通 iPhone（402 × 874，不设 `\.stPane`）

    var testDescription: String { rawValue }

    var size: CGSize {
        switch self {
        case .dual: return CGSize(width: 402, height: 669)
        case .out: return CGSize(width: 402, height: 678)
        case .phone: return CGSize(width: 402, height: 874)
        }
    }

    var railWidth: CGFloat {
        switch self {
        case .dual: return 30.5
        case .out: return 20
        case .phone: return 0
        }
    }

    /// 格宽（窗口宽 − 条宽）：dual 371.5、out 382、phone 402。
    var cellWidth: CGFloat { size.width - railWidth }

    /// nil = 手机（不设环境值）。
    var metrics: STPaneMetrics? {
        switch self {
        case .dual:
            return STPaneMetrics.duo(kind: .main, topBar: 0,
                                     rail: STRailSpec(edge: .trailing, width: railWidth, toolsTop: 138), compactHeight: true)
        case .out:
            return STPaneMetrics.duo(kind: .main, topBar: 0,
                                     rail: STRailSpec(edge: .trailing, width: railWidth, toolsTop: 188), compactHeight: true)
        case .phone:
            return nil
        }
    }
}

enum PrintLook: String, CaseIterable, Sendable, CustomTestStringConvertible {
    case darkZh = "dark-zh"      // 夜街 · 中文
    case lightEn = "light-en"    // 白天 · 英文

    var testDescription: String { rawValue }
    var scheme: ColorScheme { self == .darkZh ? .dark : .light }
    var en: Bool { self == .lightEn }
    var lang: String { en ? "en" : "zh-Hans" }
}

/// 最长的真实写法（中文 / 英文），给顶上那几样用。
private struct PrintTexts {
    let lead: (String, String)
    let gain: String
    let gain2: String
    let gainAlone: String

    init(en: Bool) {
        lead = en ? ("CLOSED · DAY DONE", "Lights on") : ("CLOSED · 收摊", "街上的灯亮了")
        gain = en ? "+1 seal" : "+1 封"
        gain2 = en ? "12 stamps today" : "今天 12 章"
        gainAlone = en ? "+2 stamps" : "+2 章"
    }
}

// MARK: - 窗口

/// 把一棵视图装进真 `UIWindow`：贴屏幕底放（`y = 场景高 − 窗口高`），根上忽略安全区（壳里 `overlayLayer` 也是 `.ignoresSafeArea()`）。
/// ⚠️ 不照 `D5PageTests.D5Session` 补宿主视图的安全区（`additionalSafeAreaInsets` 补成窗口的数）：Duo 大小的窗口里宿主视图报上 62 下 34、窗口报上 0 下 34，
/// 补 −62 之后根上 `.ignoresSafeArea()` 的内容整体上移 17（实测：覆盖层的框 (0, −17, 402, 669)；不补 = (0, 0, 402, 669)，`overlayFillsTheWindow` 记在
/// `d5-printed-host-facts.txt`）。页面不忽略安全区、要读安全区的探针才需要补（`D5Session`）；覆盖层本来就忽略安全区，不补。
@MainActor
private enum PrintHost {
    static var sceneHeight: CGFloat {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first?.effectiveGeometry.coordinateSpace.bounds.height ?? 874
    }

    static func mount<V: View>(_ root: V, size: CGSize, dark: Bool? = nil, compensateSafeArea: Bool = false) throws -> UIWindow {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = try #require(scenes.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: sceneHeight - size.height, width: size.width, height: size.height)
        if let dark { window.overrideUserInterfaceStyle = dark ? .dark : .light }
        let hosted = root
            .frame(width: size.width, height: size.height)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .ignoresSafeArea()
        let vc = UIHostingController(rootView: hosted)
        vc.view.backgroundColor = .clear
        window.rootViewController = vc
        window.isHidden = false
        window.layoutIfNeeded()
        if compensateSafeArea {
            let raw = vc.view.safeAreaInsets
            let own = window.safeAreaInsets
            vc.additionalSafeAreaInsets = UIEdgeInsets(top: own.top - raw.top, left: own.left - raw.left,
                                                       bottom: own.bottom - raw.bottom, right: own.right - raw.right)
            window.layoutIfNeeded()
        }
        return window
    }

    static func unmount(_ window: UIWindow) {
        window.isHidden = true
        window.rootViewController = nil
    }
}

// MARK: - 量整列位置的探针

@MainActor @Observable
private final class ColumnBox {
    var root: CGRect = .zero
    var receipt: CGRect = .zero
    var left: CGRect = .zero
    var right: CGRect = .zero

    /// 全局坐标 → 以探针根（= 窗口左上角）为原点。
    func rel(_ r: CGRect) -> CGRect { r.offsetBy(dx: -root.minX, dy: -root.minY) }
    var measured: Bool { root.width > 0 && receipt.height > 0 && left.width > 0 && right.width > 0 }
}

/// 小票 = 指定高的白块，两颗钮 = 40 高的色块；量它们的全局框（照 `D3bInputTests.PrintedProbe`，多了 `lead` / `gain` / `gain2` 三个开关）。
private struct ColumnProbe: View {
    let box: ColumnBox
    var receiptHeight: CGFloat
    var lead: (String, String)? = nil
    var gain: String? = nil
    var gain2: String? = nil

    var body: some View {
        STPrintedOverlay(lead: lead, gain: gain, gain2: gain2, confetti: false) {
            Color.white
                .frame(height: receiptHeight)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { box.receipt = $0 }
        } buttons: {
            Color.green.frame(height: 40)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { box.left = $0 }
            Color.blue.frame(height: 40)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { box.right = $0 }
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { box.root = $0 }
    }
}

/// 一次量到的几何（都已经换成窗口内坐标）。
private struct ColumnGeo {
    var receipt: CGRect
    var left: CGRect
    var right: CGRect
    /// 出票口的顶（= 整列的顶）：小票顶 − (12 − 4)。
    var columnTop: CGFloat { receipt.minY - 8 }
    /// 小票那块滚动区的高：钮顶 − 12 − 小票顶（小票自己更高时多出来的在滚动区里滚）。
    var scrollAreaHeight: CGFloat { left.minY - 12 - receipt.minY }
}

// MARK: - 渲染探针用的小件

enum PrintScreen: String, CaseIterable, Sendable, CustomTestStringConvertible {
    case s08 = "08", s19 = "19", s113 = "113", s04 = "04"
    var testDescription: String { rawValue }
}

struct ProbeCase: Sendable, CustomTestStringConvertible {
    let screen: PrintScreen
    let cell: PrintCell
    let look: PrintLook
    var testDescription: String { "\(screen.rawValue)-\(cell.rawValue)-\(look.rawValue)" }
    var fileName: String { "d5-printed-\(screen.rawValue)-\(cell.rawValue)-\(look.rawValue).png" }

    static var all: [ProbeCase] {
        var out: [ProbeCase] = []
        for s in PrintScreen.allCases { for c in PrintCell.allCases { for l in PrintLook.allCases { out.append(ProbeCase(screen: s, cell: c, look: l)) } } }
        return out
    }
}

private struct ProbeEnv: View {
    let screen: AnyView
    let router: AppRouter
    let bridge: KeeperBridge
    let container: ModelContainer
    let look: PrintLook
    let metrics: STPaneMetrics?

    var body: some View {
        let base = screen
            .environment(router)
            .environment(bridge)
            .modelContainer(container)
            .environment(\.colorScheme, look.scheme)
            .environment(\.stEnglish, look.en)
        if let metrics {
            base.environment(\.stPane, metrics)
        } else {
            base
        }
    }
}

@MainActor @Observable
private final class FrameBox { var frame: CGRect = .zero }

// MARK: - 套件

@MainActor
@Suite("D5 · 出票在 Duo 矮格里 / 分享面板的出处", .serialized, .v7Serial)
struct D5PrintedShareTests {

    static let outDir = URL(fileURLWithPath: "/tmp/v7-design-probe")

    // MARK: 量几何

    private func measure(cell: PrintCell, receiptHeight: CGFloat, lead: Bool, gain: Bool, gain2: Bool,
                         en: Bool = false, metrics: STPaneMetrics? = nil) async throws -> ColumnGeo {
        let t = PrintTexts(en: en)
        let box = ColumnBox()
        let probe = ColumnProbe(box: box, receiptHeight: receiptHeight,
                                lead: lead ? t.lead : nil, gain: gain ? t.gain : nil, gain2: gain2 ? t.gain2 : nil)
            .environment(\.stEnglish, en)
        let window: UIWindow
        if let m = metrics ?? cell.metrics {
            window = try PrintHost.mount(probe.environment(\.stPane, m), size: cell.size)
        } else {
            window = try PrintHost.mount(probe, size: cell.size)
        }
        defer { PrintHost.unmount(window) }
        let got = await D3bHost.waitUntil { box.measured }
        #expect(got, "没量到小票 / 两颗钮的框")
        try await Task.sleep(for: .milliseconds(300))
        #expect(abs(box.root.width - cell.size.width) < 0.01 && abs(box.root.height - cell.size.height) < 0.01, "覆盖层该和窗口一样大：\(box.root)")
        return ColumnGeo(receipt: box.rel(box.receipt), left: box.rel(box.left), right: box.rel(box.right))
    }

    // MARK: 探针自己：覆盖层铺满窗口吗

    /// 覆盖层（根上忽略安全区）在窗口里的框：补不补安全区（`additionalSafeAreaInsets`，照 `D5PageTests.D5Session`）各量一次，记进 `d5-printed-host-facts.txt`。
    @Test("覆盖层铺满窗口（不补安全区）", arguments: [PrintCell.dual, PrintCell.out, PrintCell.phone])
    func overlayFillsTheWindow(cell: PrintCell) async throws {
        var lines = ""
        for compensate in [true, false] {
            let box = ColumnBox()
            let probe = ColumnProbe(box: box, receiptHeight: 200)
            let window: UIWindow
            if let m = cell.metrics {
                window = try PrintHost.mount(probe.environment(\.stPane, m), size: cell.size, compensateSafeArea: compensate)
            } else {
                window = try PrintHost.mount(probe, size: cell.size, compensateSafeArea: compensate)
            }
            defer { PrintHost.unmount(window) }
            _ = await D3bHost.waitUntil { box.measured }
            try await Task.sleep(for: .milliseconds(200))
            let vcView = window.rootViewController?.view
            lines += "\(cell.rawValue) 补安全区 \(compensate)：覆盖层 \(box.root)；窗口 \(window.frame)；窗口安全区 \(window.safeAreaInsets)；宿主 view \(String(describing: vcView?.frame)) 安全区 \(String(describing: vcView?.safeAreaInsets))\n"
            if !compensate {
                #expect(abs(box.root.minX) < 0.01 && abs(box.root.minY) < 0.01, "不补安全区：覆盖层该从窗口左上角起：\(box.root)")
                #expect(abs(box.root.width - cell.size.width) < 0.01 && abs(box.root.height - cell.size.height) < 0.01, "不补安全区：覆盖层该和窗口一样大：\(box.root)")
            }
        }
        let url = Self.outDir.appendingPathComponent("d5-printed-host-facts.txt")
        try? FileManager.default.createDirectory(at: Self.outDir, withIntermediateDirectories: true)
        let old = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        var kept = old.split(separator: "\n", omittingEmptySubsequences: true).map(String.init).filter { !$0.hasPrefix(cell.rawValue + " ") }
        kept.append(contentsOf: lines.split(separator: "\n").map(String.init))
        try? (kept.joined(separator: "\n") + "\n").write(to: url, atomically: true, encoding: .utf8)
    }

    // MARK: ① 顶上那两张贴纸画到哪一行为止

    private func rgba(_ img: UIImage) -> (w: Int, h: Int, bytes: [UInt8])? {
        guard let cg = img.cgImage else { return nil }
        let w = cg.width, h = cg.height
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        return (w, h, bytes)
    }

    /// 顶上那几样 + 透明的 1 × 1 小票和钮，手机环境，`width` × 1400 点（有 lead 时块顶被夹在 lead 底 + 120 以内，离贴纸很远；没有 lead 时居中在 1400 的正中）。
    private func topImage(en: Bool, scheme: ColorScheme, width: CGFloat, lead: (String, String)?, gain: String?, gain2: String?) -> UIImage? {
        let view = STPrintedOverlay(lead: lead, gain: gain, gain2: gain2, confetti: false) {
            Color.clear.frame(width: 1, height: 1)
        } buttons: {
            Color.clear.frame(width: 1, height: 1)
        }
        .frame(width: width, height: 1400)
        .background(ST.Color.page)
        .environment(\.colorScheme, scheme)
        .environment(\.stEnglish, en)
        let r = ImageRenderer(content: view)
        r.scale = 2
        return r.uiImage
    }

    /// 两张图不同的最下一行的下边缘（只看列 `columns` 里的，点；scale 2）；一行都没不同 = nil。
    private func lowestDiffPoint(_ img: UIImage, blank: UIImage, columns: Range<Int>) -> CGFloat? {
        guard let a = rgba(img), let b = rgba(blank), a.w == b.w, a.h == b.h else { return nil }
        for row in stride(from: a.h - 1, through: 0, by: -1) {
            let base = row * a.w * 4
            for col in columns where col >= 0 && col < a.w {
                for k in 0..<4 where a.bytes[base + col * 4 + k] != b.bytes[base + col * 4 + k] {
                    return CGFloat(row + 1) / 2
                }
            }
        }
        return nil
    }

    /// 两张贴纸（转了 6° / −11°，画出来比排版框多出一截）画到的最下一行：只看出票口那一段宽度（块左右各 34、出票口 240 居中）里的，
    /// 要在 N3 给 Duo 的块顶下限（有 `gain2` ⇒ 它的排版底 172 + 6 = 178；只有 `gain` ⇒ 它的排版底 142 + 6 = 148）上面，容差 2 点（见下面）—— 块顶贴着下限时出票口基本擦不到贴纸。
    /// 窗口宽取 402（手机）和 382（外屏一格）。实数记进 `d5-printed-top-rows.txt`（每次跑重写，单位点）。
    @Test("顶上两张贴纸在出票口那一段宽度里画到的最下一行，在块顶下限上面", arguments: [false, true], [ColorScheme.dark, .light])
    func stickersStayAboveTheBlockFloor(en: Bool, scheme: ColorScheme) throws {
        defer { ST.languageOverride = nil }
        ST.languageOverride = en
        let t = PrintTexts(en: en)
        for w in [CGFloat(402), 382] {
            let slot = Int(((w - 240) / 2) * 2)..<Int(((w + 240) / 2) * 2)
            let tag = "\(en ? "en" : "zh")-\(scheme == .dark ? "dark" : "light")-\(Int(w))"

            // 有 gain2（和 gain）：对照图 = 只有 lead（块位置相同）
            let all = try #require(topImage(en: en, scheme: scheme, width: w, lead: t.lead, gain: t.gain, gain2: t.gain2))
            let leadOnly = try #require(topImage(en: en, scheme: scheme, width: w, lead: t.lead, gain: nil, gain2: nil))
            let allRow = try #require(lowestDiffPoint(all, blank: leadOnly, columns: slot), "两张贴纸：和只有 lead 的图一行都没差")
            // 只有 gain2：对照图 = 什么都没有（没有 lead 时块居中，离贴纸很远）
            let blank = try #require(topImage(en: en, scheme: scheme, width: w, lead: nil, gain: nil, gain2: nil))
            let g2 = try #require(topImage(en: en, scheme: scheme, width: w, lead: nil, gain: nil, gain2: t.gain2))
            let g2Row = try #require(lowestDiffPoint(g2, blank: blank, columns: slot))
            // 只有 gain（08 / 19 / 113 的样子）
            let g = try #require(topImage(en: en, scheme: scheme, width: w, lead: nil, gain: t.gainAlone, gain2: nil))
            let gRow = try #require(lowestDiffPoint(g, blank: blank, columns: slot))
            // 整张（含出票口以外的列）里 gain2 最低画到哪，只记数
            let g2Any = try #require(lowestDiffPoint(g2, blank: blank, columns: 0..<Int(w * 2)))

            Self.recordTop("\(tag) · 有 gain2 出票口段 \(allRow) · 只 gain2 出票口段 \(g2Row) · 只 gain2 全宽 \(g2Any) · 只 gain 出票口段 \(gRow)", key: tag)

            // 转了 −11°（`STSticker` 自己 −5° 再 −6°）的白贴纸，尾巴在出票口那一段宽度里还会比排版框低一点：N3 的 6 点余量在最宽的英文白天 382 格里被吃掉一点点
            // （实测 179.5 vs 下限 178，多 1.5 点，块顶贴着下限时出票口左上角被贴纸尾巴盖住 1.5 点；记成题 F1-a 的一部分），所以容差取 2 点：再多就是版式真变了。
            let overhang: CGFloat = 2
            let floor2 = STPrintedPlace.stickerGap + 172 + overhang      // 左上白贴纸：顶 150 + 高 22；块顶下限 = 底 + 6
            let floor1 = STPrintedPlace.stickerGap + 142 + overhang      // 右上 lime 贴纸：顶 120 + 高 22
            if allRow >= floor2 { Issue.record("有 gain2（\(tag)）：出票口那段最下一行 \(allRow) 点，该 < \(floor2)") }
            if g2Row >= floor2 { Issue.record("只有 gain2（\(tag)）：出票口那段最下一行 \(g2Row) 点，该 < \(floor2)") }
            if gRow >= floor1 { Issue.record("只有 gain（\(tag)）：出票口那段最下一行 \(gRow) 点，该 < \(floor1)") }
            // 左上那张比右上那张低（所以块顶的下限有 178 / 148 两档）
            if g2Row <= gRow { Issue.record("gain2 该比 gain 画得更低（\(tag)）：\(g2Row) vs \(gRow)") }
        }
    }

    private static let topRowsFile = outDir.appendingPathComponent("d5-printed-top-rows.txt")

    private static func recordTop(_ line: String, key: String) {
        try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
        let old = (try? String(contentsOf: topRowsFile, encoding: .utf8)) ?? ""
        var lines = old.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
        lines.removeAll { $0.hasPrefix(key + " ") }
        lines.append(line)
        try? (lines.joined(separator: "\n") + "\n").write(to: topRowsFile, atomically: true, encoding: .utf8)
    }

    // MARK: ① 的纯函数：Duo 的块顶怎么取

    @Test func duoPlanPicksTheRightFloor() {
        typealias P = STPrintedPlace
        #expect(P.duoEdge == 24)
        let lead: CGFloat = 140.2          // lead 的排版底（90 + 11 × 1.6 + 4 + 22 × 1.3，量法见 SmallN3Tests）
        // 三样都没有：居中；很高 ⇒ 顶 = 24、滑、高 = 格高 − 48
        var p = P.plan(containerHeight: 669, blockHeight: 260, leadBottom: nil, stickerBottom: nil, bottomMargin: 24, topEdge: 24)
        #expect(p == P.Plan(top: 204.5, height: 260, scrolls: false))
        p = P.plan(containerHeight: 669, blockHeight: 1260, leadBottom: nil, stickerBottom: nil, bottomMargin: 24, topEdge: 24)
        #expect(p == P.Plan(top: 24, height: 669 - 48, scrolls: true))
        // 只有贴纸（08 / 19 / 113 的右上 gain，Duo 上也当下限）：下限 = 贴纸底 + 6
        p = P.plan(containerHeight: 669, blockHeight: 1260, leadBottom: nil, stickerBottom: 142, bottomMargin: 24, topEdge: 24)
        #expect(p == P.Plan(top: 148, height: 669 - 24 - 148, scrolls: true))
        p = P.plan(containerHeight: 669, blockHeight: 260, leadBottom: nil, stickerBottom: 142, bottomMargin: 24, topEdge: 24)
        #expect(p.top == 204.5 && !p.scrolls, "居中位置在下限下面：不被推")
        // 有 lead + 左上贴纸（04）：下限 = max(lead 底 + 12, 贴纸底 + 6)
        p = P.plan(containerHeight: 669, blockHeight: 490, leadBottom: lead, stickerBottom: 172, bottomMargin: 24, topEdge: 24)
        #expect(p.top == 178 && p.scrolls && p.height == 669 - 24 - 178)
        // 有 lead、没有贴纸（订上了）：下限 = lead 底 + 12
        p = P.plan(containerHeight: 669, blockHeight: 490, leadBottom: lead, stickerBottom: nil, bottomMargin: 24, topEdge: 24)
        #expect(p.top == lead + 12 && !p.scrolls, "放得下：块顶就是 lead 底 + 12")
        // 上边比 lead 的下限还高：听 lead 的；topEdge 比下限高：听 topEdge
        p = P.plan(containerHeight: 400, blockHeight: 600, leadBottom: 10, stickerBottom: nil, bottomMargin: 24, topEdge: 24)
        #expect(p.top == 24, "lead 底 + 12 = 22 < topEdge 24 ⇒ 听 topEdge")
    }

    /// 手机（`topEdge == nil`）：和 N3 一样 —— 没有 lead 不夹、不滑、一个数都不变（贴纸底也不当下限），有 lead 才夹。
    @Test func planWithoutTopEdgeKeepsTheN3Rules() {
        typealias P = STPrintedPlace
        let p = P.plan(containerHeight: 874, blockHeight: 1260, leadBottom: nil, stickerBottom: 142, bottomMargin: 34, topEdge: nil)
        #expect(p == P.Plan(top: (874 - 1260) / 2, height: 1260, scrolls: false))
        let q = P.plan(containerHeight: 874, blockHeight: 490, leadBottom: 140.2, stickerBottom: 172, bottomMargin: 34, topEdge: nil)
        #expect(q == P.plan(containerHeight: 874, blockHeight: 490, leadBottom: 140.2, stickerBottom: 172, bottomMargin: 34))
        #expect(q.top == 192, "手机上 04：居中 (874 − 490) / 2 = 192，在 [178, 260] 里，不动")
    }

    @Test func duoPlanScrollTolerance() {
        typealias P = STPrintedPlace
        // 格高 669、上下各 24 ⇒ 屋里高 621；块高刚好 621 放得下；多 0.4 当浮点误差放得下；多 0.6 才滑
        for (h, scrolls) in [(621.0, false), (621.4, false), (621.6, true), (1200.0, true)] {
            let p = P.plan(containerHeight: 669, blockHeight: CGFloat(h), leadBottom: nil, stickerBottom: nil, bottomMargin: 24, topEdge: 24)
            #expect(p.scrolls == scrolls, "块高 \(h)：scrolls 该是 \(scrolls)")
            if scrolls { #expect(p.height == 621) }
        }
    }

    // MARK: ② Duo 矮格里块的位置

    /// 短小票（高 200）+ 只有 `gain`：居中放得下、不被推 ⇒ 小票顶 = 居中位置，和不给 `gain` 时完全相同（位置没变）。
    @Test("短小票居中位置不变（内屏横右格）")
    func shortReceiptStaysCenteredOnDualCell() async throws {
        let cell = PrintCell.dual
        let withGain = try await measure(cell: cell, receiptHeight: 200, lead: false, gain: true, gain2: false)
        let without = try await measure(cell: cell, receiptHeight: 200, lead: false, gain: false, gain2: false)
        #expect(abs(withGain.receipt.minY - without.receipt.minY) < 0.01, "给不给 gain，小票顶不该变")
        #expect(abs(withGain.left.minY - without.left.minY) < 0.01)
        // 块 = 12 − 4 + 200 + 12 + 40 = 260，在 669 里居中：顶 204.5，小票顶 212.5
        let expectedColumnTop = (cell.size.height - 260) / 2
        #expect(abs(withGain.columnTop - expectedColumnTop) < 0.5, "块该居中：顶 \(withGain.columnTop)，该是 \(expectedColumnTop)")
        #expect(withGain.columnTop > STPrintedPlace.stickerGap + 142, "居中位置本来就在右上贴纸下面（> 148）")
        #expect(abs(withGain.receipt.height - 200) < 0.01)
        #expect(abs(withGain.left.minY - (withGain.receipt.maxY + 12)) < 0.5)
    }

    /// 高小票（≈ 日结单）+ `lead` + `gain` + `gain2`：块顶 = max(lead 底 + 12, 贴纸底 + 6) = 178，两颗钮完整落在格里、钮底 ≤ 窗口高 − 24；放不下的部分在块里滑。
    @Test("高小票 + 三样：块顶推到贴纸下面（内屏横右格 / 外屏）", arguments: [PrintCell.dual, PrintCell.out], [430.0, 1200.0])
    func tallReceiptIsPushedBelowStickers(cell: PrintCell, receiptHeight: Double) async throws {
        let geo = try await measure(cell: cell, receiptHeight: receiptHeight, lead: true, gain: true, gain2: true)
        let h = cell.size.height
        let floor: CGFloat = 178     // 左上白贴纸：顶 150 + 高 22 = 172，+ 6
        #expect(geo.columnTop >= floor - 0.5, "块顶 \(geo.columnTop) 该 ≥ \(floor)")
        #expect(abs(geo.columnTop - floor) < 0.5, "推下来就贴着下限：块顶 \(geo.columnTop)")
        for (name, r) in [("左钮", geo.left), ("右钮", geo.right)] {
            #expect(r.minY >= 0 && r.maxY <= h, "\(name)该完整落在窗口里：\(r)")
            #expect(r.maxY <= h - 24 + 0.5, "\(name)底 \(r.maxY) 该 ≤ \(h - 24)")
            #expect(r.minX >= 34 - 0.5, "\(name)左 \(r.minX) 该 ≥ 34")
            #expect(r.maxX <= cell.cellWidth - 34 + 0.5, "\(name)右 \(r.maxX) 该 ≤ 格宽 − 34 = \(cell.cellWidth - 34)")
        }
        // 小票区 = 格高 − 块顶 − 24（底）− 出票口 8 − 钮 12 − 40
        let expectedArea = h - floor - 24 - 8 - 12 - 40
        #expect(abs(geo.scrollAreaHeight - expectedArea) < 0.5, "小票区高 \(geo.scrollAreaHeight)，该是 \(expectedArea)")
        #expect(geo.scrollAreaHeight < receiptHeight, "放不下的部分在块里滑：小票区高 \(geo.scrollAreaHeight) 该 < 小票 \(receiptHeight)")
        #expect(abs(geo.receipt.height - receiptHeight) < 0.01, "小票内容还是它自己的高（在 ScrollView 里滑）")
    }

    /// 只有 `gain`（没有 `gain2`、没有 lead；08 / 19 / 113）：块顶 = 右上贴纸底 + 6 = 148（题 F1-b：Duo 上 gain 也当下限）。
    @Test("高小票 + 只有 gain：推到右上贴纸下面 148（内屏横右格）")
    func tallReceiptWithOnlyGainIsPushedBelowGain() async throws {
        let geo = try await measure(cell: .dual, receiptHeight: 1200, lead: false, gain: true, gain2: false)
        #expect(abs(geo.columnTop - 148) < 0.5, "块顶 \(geo.columnTop) 该贴着 148")
        #expect(geo.left.maxY <= 669 - 24 + 0.5)
        // 放得下的那种：430 高 ⇒ 块 490，148 + 490 = 638 ≤ 645 ⇒ 放得下、不滑，块顶就在 148（居中位置 89.5 比下限高 ⇒ 被推）
        let fits = try await measure(cell: .dual, receiptHeight: 430, lead: false, gain: true, gain2: false)
        #expect(abs(fits.columnTop - 148) < 0.5, "块顶 \(fits.columnTop) 该贴着 148")
        #expect(abs(fits.scrollAreaHeight - 430) < 0.5, "放得下：小票区高就是小票自己的 430，没进 ScrollView 缩水：\(fits.scrollAreaHeight)")
        #expect(fits.left.maxY <= 669 - 24 + 0.5)
    }

    /// 三样都没有：下限只有 `topEdge`（24）；很高的小票 ⇒ 块贴着上下各 24。
    @Test("很高的小票 + 什么都没有：上下各留 24（内屏横右格）")
    func tallReceiptWithNothingFillsBetweenEdges() async throws {
        let geo = try await measure(cell: .dual, receiptHeight: 1200, lead: false, gain: false, gain2: false)
        #expect(abs(geo.columnTop - 24) < 0.5, "块顶 \(geo.columnTop) 该 = 24")
        #expect(abs(geo.left.maxY - (669 - 24)) < 0.5, "钮底 \(geo.left.maxY) 该 = \(669 - 24)")
    }

    /// 条在格的左边（大屏竖着 / 条在左的格）：块、钮都在条右边那一格里。
    @Test("条在左边时块也让开（内屏横右格尺寸）")
    func printedStaysInsideTheCellWhenTheRailIsOnTheLeft() async throws {
        let rail: CGFloat = 30.5
        let left = STPaneMetrics.duo(kind: .main, topBar: 0, rail: STRailSpec(edge: .leading, width: rail, toolsTop: 138), compactHeight: true)
        let geo = try await measure(cell: .dual, receiptHeight: 1200, lead: true, gain: true, gain2: true, metrics: left)
        for (name, r) in [("左钮", geo.left), ("右钮", geo.right)] {
            #expect(r.minX >= rail + 34 - 0.5, "\(name)左 \(r.minX) 该 ≥ 条宽 + 34 = \(rail + 34)")
            #expect(r.maxX <= 402 - 34 + 0.5, "\(name)右 \(r.maxX) 该 ≤ \(402 - 34)")
        }
        #expect(geo.receipt.minX >= rail + 34 - 0.5 && geo.receipt.maxX <= 402 - 34 + 0.5, "小票在格里：\(geo.receipt)")
    }

    /// 手机（402 × 874，默认环境）：高 430 + 三样 ⇒ 小票顶 = 居中位置（手机不推，和现在一样）。
    @Test("手机不推：高小票 + 三样仍居中")
    func phoneDoesNotPush() async throws {
        let geo = try await measure(cell: .phone, receiptHeight: 430, lead: true, gain: true, gain2: true)
        // 整列 = 12 − 4 + 430 + 12 + 40 = 490，在 874 里居中：顶 192（稿图 04 上出票口的顶也是 192）
        let expectedTop = (874.0 - 490.0) / 2
        #expect(abs(geo.columnTop - expectedTop) < 0.5, "手机上整列该居中：顶 \(geo.columnTop)，该是 \(expectedTop)")
        #expect(geo.columnTop < 200, "手机上这条整列顶（192）比 Duo 的 200 低 —— 证明手机没有被推")
        #expect(abs(geo.receipt.height - 430) < 0.01)
    }

    // MARK: ④ 的另一面：手机上没有 lead 的 `STPrintedStage` 居中，和原来的 `.frame(maxWidth: .infinity, maxHeight: .infinity)` 一样

    /// 同一个子视图放进 `STPrintedStage`（`topEdge` nil、没有 lead，手机那样）当 `.block`，和放进 `.frame(maxWidth: .infinity, maxHeight: .infinity)`（N3 之前的写法）：
    /// 块比格矮的各种高度下，子视图的全局框逐点相同。（比格还高的：Stage 居中、顶出到屏顶外面，`.frame` 贴着顶往下溢出 —— N3 定的，这里不比。）
    @Test("STPrintedStage（手机、没有 lead）≡ .frame(maxWidth: .infinity, maxHeight: .infinity)", arguments: [20.0, 200.0, 490.0, 874.0])
    func stageWithoutLeadMatchesInfiniteFrame(childHeight: Double) async throws {
        let oldBox = ColumnBox(), newBox = ColumnBox()
        func child(_ box: ColumnBox) -> some View {
            Color.red.frame(width: 300, height: childHeight)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { box.receipt = $0 }
        }
        func root(_ box: ColumnBox) -> some View {
            Color.clear.onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { box.root = $0 }
        }
        let w1 = try PrintHost.mount(ZStack(alignment: .topLeading) {
            root(oldBox)
            child(oldBox).frame(maxWidth: .infinity, maxHeight: .infinity)
        }, size: CGSize(width: 402, height: 874))
        _ = await D3bHost.waitUntil { oldBox.root.width > 0 && oldBox.receipt.height > 0 }
        try await Task.sleep(for: .milliseconds(200))
        PrintHost.unmount(w1)
        let w2 = try PrintHost.mount(ZStack(alignment: .topLeading) {
            root(newBox)
            STPrintedStage(bottomMargin: STPrintedPlace.currentBottomMargin()) {
                child(newBox).stPrintedRole(.block)
            }
        }, size: CGSize(width: 402, height: 874))
        _ = await D3bHost.waitUntil { newBox.root.width > 0 && newBox.receipt.height > 0 }
        try await Task.sleep(for: .milliseconds(200))
        PrintHost.unmount(w2)
        let a = oldBox.rel(oldBox.receipt), b = newBox.rel(newBox.receipt)
        #expect(a.height > 0 && b.height > 0, "没量到子视图")
        let d = [abs(a.minX - b.minX), abs(a.minY - b.minY), abs(a.width - b.width), abs(a.height - b.height)]
        if (d.max() ?? 0) > 0.001 {
            Issue.record("子视图高 \(childHeight)：原来的 frame 放在 \(a)，STPrintedStage 放在 \(b)")
        }
    }

    // MARK: ③ 影子裁不裁

    /// 真窗口里取图：白底 + 暗幕 + 出票（白天）。看小票和钮之间那条 12 点的缝（x = 小票正中、y = 钮顶 − 6）：
    /// 放得下（短小票，块不进 ScrollView）⇒ 小票的大影子（radius 30、y 30）画在缝里 ⇒ 比暗幕更暗；
    /// 放不下（很高的小票，块里小票在 ScrollView 里滑）⇒ 影子被滚动区裁在缝外面 ⇒ 缝和暗幕一样（不然影子盖到钮上）。
    /// 暗幕色取条那一列里的一个点（x = 窗口右边 10 点、y = 300：不在格里，没有小票的影子、也没有滚动区的渐隐；左上角 (8, 8) 在高小票那种里会落进顶上的渐隐里，量到偏亮 12）。
    private func gapShadowProbe(receiptHeight: CGFloat) async throws -> (corner: Int, gap: Int) {
        let box = ColumnBox()
        let root = ZStack {
            Color.white
            ColumnProbe(box: box, receiptHeight: receiptHeight)
        }
        .environment(\.colorScheme, .light)
        .environment(\.stPane, PrintCell.dual.metrics ?? STPaneMetrics.phone)
        let window = try PrintHost.mount(root, size: PrintCell.dual.size, dark: false)
        defer { PrintHost.unmount(window) }
        let got = await D3bHost.waitUntil { box.measured }
        #expect(got, "没量到小票的框")
        let receipt = box.rel(box.receipt)
        let left = box.rel(box.left)
        let sample = CGPoint(x: receipt.midX, y: left.minY - 6)
        // 放得下的那种要等第一次渲染稳定；放不下的那种要等 ScrollView 量好：都取 1.5 秒内最暗的一次
        var best = Int.max
        var corner = 0
        var last: UIImage?
        var trail = ""
        for _ in 0..<15 {
            try await Task.sleep(for: .milliseconds(100))
            guard let img = D3bHost.snapshot(window, scale: 2),
                  let c = D3bHost.pixel(img, x: Int((PrintCell.dual.size.width - 10) * 2), y: 600),
                  let p = D3bHost.pixel(img, x: Int(sample.x * 2), y: Int(sample.y * 2)) else { continue }
            corner = (c.r + c.g + c.b) / 3
            best = min(best, (p.r + p.g + p.b) / 3)
            trail += "\(corner)/\((p.r + p.g + p.b) / 3) "
            last = img
        }
        // 留一张最后的画面和每次的读数，出问题时看
        try? FileManager.default.createDirectory(at: Self.outDir, withIntermediateDirectories: true)
        try? last?.pngData()?.write(to: Self.outDir.appendingPathComponent("d5-printed-shadow-\(Int(receiptHeight)).png"))
        try? "样点 \(sample)；缝 y = 钮顶 − 6；暗幕取条那一列；每次 暗幕/缝：\(trail)\n".write(to: Self.outDir.appendingPathComponent("d5-printed-shadow-\(Int(receiptHeight)).txt"), atomically: true, encoding: .utf8)
        return (corner, best)
    }

    @Test("影子：短小票（放得下）画在缝里，很高的小票（要滑）被裁 · 真窗口")
    func shadowIsClippedOnlyWhenScrolling() async throws {
        let short = try await gapShadowProbe(receiptHeight: 200)
        let tall = try await gapShadowProbe(receiptHeight: 1200)
        try? FileManager.default.createDirectory(at: Self.outDir, withIntermediateDirectories: true)
        let line = "短小票 暗幕 \(short.corner) 缝里 \(short.gap) · 高小票 暗幕 \(tall.corner) 缝里 \(tall.gap)\n"
        try? line.write(to: Self.outDir.appendingPathComponent("d5-printed-shadow.txt"), atomically: true, encoding: .utf8)
        #expect(short.corner - short.gap >= 10, "短小票：影子该画在缝里（比暗幕更暗）；暗幕 \(short.corner)，缝里 \(short.gap)")
        #expect(abs(tall.corner - tall.gap) <= 3, "高小票：影子该被滚动区裁掉（和暗幕一样，容差 3 = 影子尾巴）；暗幕 \(tall.corner)，缝里 \(tall.gap)")
    }

    // MARK: ⑤ STShareSource

    private func activity() -> UIActivityViewController {
        let vc = UIActivityViewController(activityItems: ["x"], applicationActivities: nil)
        if vc.popoverPresentationController == nil { vc.modalPresentationStyle = .popover }   // 实测 iPhone 上本来就非 nil，这一行是保险
        return vc
    }

    /// 一个有 popover 的普通控制器（`.popover` 样式）：`UIPopoverPresentationController` 就是公开那个类，`sourceView` 读得回。
    private func plainPopover() -> UIViewController {
        let vc = UIViewController()
        vc.modalPresentationStyle = .popover
        return vc
    }

    /// 实测（2026-11-17，iPhone 17 Pro · iOS 27.2 模拟器）：
    ///  · `UIActivityViewController(activityItems:applicationActivities:)` 在 iPhone 上 `popoverPresentationController` **非 nil**（默认样式 rawValue 7 = `.popover`），不用先改样式；
    ///  · 它的类是私有的 `_UIActivityViewControllerPresentationController`，不是 `UIPopoverPresentationController`：`sourceRect` 写了读得回，
    ///    `sourceView` 写成「在窗口里的 VC 的根 view」（根控制器的 view、子控制器的 view、宿主控制器的 view）**读回来是 nil**；写成别的 view（普通子 view、没进窗口的 VC 的 view）读得回；
    ///    普通 `.popover` 控制器（公开的 `UIPopoverPresentationController`）写哪个都读得回。
    ///    ⇒ 下面「sourceView === presenter.view」的断言用普通 `.popover` 控制器，活动控制器那边只断言 `sourceRect`；读回是 nil 是不是影响 Duo 内屏上真 popover 的锚，单测里看不出（不许真 present）。
    ///  这一条把实测记进 `d5-printed-share-facts.txt`（每次跑重写），只断言 popover 非 nil。
    @Test func activityControllerHasAPopoverOnPhone() throws {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = try #require(scenes.first)
        let window = UIWindow(windowScene: scene)
        let root = UIViewController()
        window.rootViewController = root
        window.isHidden = false
        defer { PrintHost.unmount(window) }
        let vc = UIActivityViewController(activityItems: ["x"], applicationActivities: nil)
        let pop = vc.popoverPresentationController
        pop?.sourceView = root.view
        let loose = UIView()
        pop?.sourceView = loose
        let looseSticks = pop?.sourceView === loose
        pop?.sourceView = root.view
        let rootSticks = pop?.sourceView === root.view
        let line = "UIActivityViewController 在 iPhone 模拟器上 popoverPresentationController \(pop != nil ? "非 nil" : "nil")（类 \(pop.map { String(describing: type(of: $0)) } ?? "-")）；"
            + "默认 modalPresentationStyle rawValue \(vc.modalPresentationStyle.rawValue)；sourceView 写普通 view 读得回 \(looseSticks)、写窗口里根控制器的 view 读得回 \(rootSticks)\n"
        try? FileManager.default.createDirectory(at: Self.outDir, withIntermediateDirectories: true)
        try? line.write(to: Self.outDir.appendingPathComponent("d5-printed-share-facts.txt"), atomically: true, encoding: .utf8)
        #expect(pop != nil, "iPhone 上的活动控制器该有 popoverPresentationController")
    }

    @Test func shareSourceNilKeepsEverything() throws {
        let vc = activity()
        let presenter = UIViewController()
        let oldView = UIView()
        let oldRect = CGRect(x: 1, y: 2, width: 3, height: 4)
        let pop = try #require(vc.popoverPresentationController)
        pop.sourceView = oldView
        pop.sourceRect = oldRect
        STShareSource.apply(nil, to: vc, presenter: presenter)
        #expect(pop.sourceView === oldView, "source == nil：sourceView 不该动")
        #expect(pop.sourceRect == oldRect, "source == nil：sourceRect 不该动")
    }

    /// 窗口贴屏幕底放（y ≠ 0）；根控制器里放一个偏移 (20, 100)、300 × 400 的子控制器当 presenter ⇒ 窗口坐标 → presenter 的 view 坐标要减 (20, 100)。
    @Test func shareSourceConvertsWindowRectIntoPresenterView() throws {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = try #require(scenes.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: PrintHost.sceneHeight - 600, width: 402, height: 600)
        let container = UIViewController()
        let presenter = UIViewController()
        window.rootViewController = container
        container.addChild(presenter)
        container.view.addSubview(presenter.view)
        presenter.view.frame = CGRect(x: 20, y: 100, width: 300, height: 400)
        presenter.didMove(toParent: container)
        window.isHidden = false
        window.layoutIfNeeded()
        defer { PrintHost.unmount(window) }

        let vc = activity()
        let pop = try #require(vc.popoverPresentationController)
        pop.sourceView = nil
        pop.sourceRect = .zero
        STShareSource.apply(CGRect(x: 50, y: 160, width: 80, height: 44), to: vc, presenter: presenter)
        #expect(pop.sourceRect == CGRect(x: 30, y: 60, width: 80, height: 44), "窗口坐标 (50, 160) 在 presenter 的 view 里该是 (30, 60)：\(pop.sourceRect)")
        // 活动控制器的私有 popover 读不回 sourceView（见 `activityControllerHasAPopoverOnPhone`）⇒ sourceView 用普通 .popover 控制器核
        let plain = plainPopover()
        let plainPop = try #require(plain.popoverPresentationController)
        STShareSource.apply(CGRect(x: 50, y: 160, width: 80, height: 44), to: plain, presenter: presenter)
        #expect(plainPop.sourceView === presenter.view, "sourceView 该是 presenter.view")
        #expect(plainPop.sourceRect == CGRect(x: 30, y: 60, width: 80, height: 44))
    }

    @Test func shareSourceIgnoresControllersWithoutPopover() {
        let vc = UIViewController()
        vc.modalPresentationStyle = .fullScreen
        #expect(vc.popoverPresentationController == nil, "全屏样式的普通控制器没有 popover")
        let presenter = UIViewController()
        STShareSource.apply(CGRect(x: 1, y: 2, width: 3, height: 4), to: vc, presenter: presenter)   // 不崩
        #expect(vc.popoverPresentationController == nil)
        #expect(vc.modalPresentationStyle == .fullScreen)
    }

    /// 端到端：窗口贴屏幕底放（y ≠ 0）、宿主放在偏移 (20, 50) 的容器里；SwiftUI 的钮用 `.padding` 摆在宿主里 (120, 260)、90 × 44，
    /// 用 `.onGeometryChange { $0.frame(in: .global) }` 量，交给 `apply` ⇒ `sourceRect` 落在那颗钮上（宿主 view 里的 (120, 260, 90, 44)）。
    /// 证明 SwiftUI 的 `.global` 就是窗口坐标（`convert(_, from: nil)` 的 nil 就是窗口）。
    @Test func shareSourceLandsOnTheSwiftUIButton() async throws {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = try #require(scenes.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: PrintHost.sceneHeight - 600, width: 402, height: 600)
        let box = FrameBox()
        let hosted = Text("分享")
            .frame(width: 90, height: 44)
            .background(Color.blue)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { box.frame = $0 }
            .padding(.leading, 120)
            .padding(.top, 260)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .ignoresSafeArea()
        let host = UIHostingController(rootView: hosted)
        host.view.backgroundColor = .clear
        let container = UIViewController()
        window.rootViewController = container
        container.addChild(host)
        container.view.addSubview(host.view)
        host.view.frame = CGRect(x: 20, y: 50, width: 340, height: 500)
        host.didMove(toParent: container)
        window.isHidden = false
        window.layoutIfNeeded()
        defer { PrintHost.unmount(window) }
        let got = await D3bHost.waitUntil { box.frame.width > 0 }
        #expect(got, "没量到钮的框")
        try await Task.sleep(for: .milliseconds(200))

        let vc = activity()
        let pop = try #require(vc.popoverPresentationController)
        STShareSource.apply(box.frame, to: vc, presenter: host)
        let plain = plainPopover()
        let plainPop = try #require(plain.popoverPresentationController)
        STShareSource.apply(box.frame, to: plain, presenter: host)
        #expect(plainPop.sourceView === host.view)
        #expect(plainPop.sourceRect == pop.sourceRect, "两种控制器换算出同一个框")
        let r = pop.sourceRect
        try? "SwiftUI .global 量到 \(box.frame)；换算成宿主 view 里 \(r)（窗口 y = \(window.frame.minY)，宿主偏移 (20, 50)）\n"
            .write(to: Self.outDir.appendingPathComponent("d5-printed-share-global.txt"), atomically: true, encoding: .utf8)
        let expected = CGRect(x: 120, y: 260, width: 90, height: 44)
        let d = [abs(r.minX - expected.minX), abs(r.minY - expected.minY), abs(r.width - expected.width), abs(r.height - expected.height)]
        #expect((d.max() ?? 99) < 0.5, "sourceRect 该落在那颗钮上 \(expected)，量到 \(r)（SwiftUI 的 .global 量到 \(box.frame)）")
    }

    // MARK: ⑥ 渲染探针出图

    /// 真的 `PrintedReceiptOverlay` / `DayClosedOverlay` + 夹具数据，按稿图 08 / 19 / 113 / 04 的 prepare 摆（夹具不自动收、不出声，那一支这里关着）。
    @Test("渲染探针 · 出票 / 日结单", arguments: ProbeCase.all)
    func printedProbe(c: ProbeCase) async throws {
        // 日结单（04）被卸载时 `DayClosedOverlay.onDisappear` 会走 `DayCloseReviewAsk.slipDismissed`（主线 1.0 (15) 加的「第 7 次收摊后请一次系统评分」）：
        // 04 的夹具里收满了 7 天摊、测试里又没带 `-v7Fixture`，于是起一个 1 秒后的任务，任务醒来时 `world` 已拆、容器没了 ⇒ SwiftData 崩（合并进 duo-next 后第一次跑才撞上，
        // 支线上没有这个评分请求）。先把「请过」的记号打上（卸载时就不起任务），跑完还原：这个 defer 最先声明、最后执行；
        // 但 `onDisappear` 不在卸载窗口那一刻同步触发，所以函数末尾卸载之后要多等一小会儿（见最后几行），等它在记号还在的时候触发完了，才轮到这个 defer 还原。
        let savedAskedAt = DayCloseReviewAsk.askedAt()
        DayCloseReviewAsk.markAsked(at: Date())
        defer {
            if let savedAskedAt { DayCloseReviewAsk.markAsked(at: savedAskedAt) }
            else { StreetSettings.defaults.removeObject(forKey: DayCloseReviewAsk.askedAtKey) }
        }
        let savedApp = AppLanguage.testOverride
        let savedST = ST.languageOverride
        AppLanguage.testOverride = c.look.lang
        ST.languageOverride = c.look.en
        defer {
            AppLanguage.testOverride = savedApp
            ST.languageOverride = savedST
        }
        let world = try StreetWorld(fixture: true, lang: c.look.lang)
        defer { world.tearDown() }
        let ctx = world.ctx
        let view: AnyView
        switch c.screen {
        case .s08:      // 稿图 08：电力计划 + 记了星巴克 32 之后
            try? MockupFixture.seedPowerPlan(context: ctx)
            try? MockupFixture.seedAfterKeeperEntry(context: ctx)
            view = AnyView(PrintedReceiptOverlay(receiptID: MockupFixture.IDs.afterStarbucks))
        case .s19:      // 稿图 19：AA 的小票
            try? MockupFixture.seedPowerPlan(context: ctx)
            view = AnyView(PrintedReceiptOverlay(receiptID: MockupFixture.IDs.aaMine))
        case .s113:     // 稿图 113：别人付的 AA（照 `MockupScreensAIS3.payOther`：Nando's 一共 £96 · 4 人 · 小李付的，11.22 19:40）
            try? MockupFixture.seedPowerPlan(context: ctx)
            let eat = try #require(ShopsEngine.allShops(context: ctx).first { $0.systemKey == "eat" })
            let when = MockupFixture.date(2026, 11, 22, 19, 40)
            let draft = ReceiptDraft(shopID: eat.id, merchant: "Nando's", amount: 96, currencyCode: MockupFixture.currency,
                                     date: when, note: c.look.en ? "with colleagues" : "和同事", stickers: [.aa],
                                     source: ReceiptSource.manual,
                                     aa: AASplitDraft.even(total: 96, people: 4, currency: MockupFixture.currency,
                                                           payer: c.look.en ? "Li" : "小李"),
                                     shopName: eat.name)
            let id = try #require((try? ReceiptWriter.pay(draft, shop: eat, learn: false, context: ctx, now: when))?.receiptID)
            ReceiptWriter.lastPayment = nil   // 夹具模式不自动收、不出声：这里没开夹具开关，把「刚付的」清掉免得 `arrive` 响一声
            view = AnyView(PrintedReceiptOverlay(receiptID: id))
        case .s04:      // 稿图 04：22:10 收摊（`MockupScreensU1.night` + `StreetActions.closeDay`）
            MockupScreensU1.night(ctx)
            _ = StreetActions.closeDay(dayKey: "2026-11-24", router: nil, context: ctx, feedback: false)
            view = AnyView(DayClosedOverlay(dayKey: "2026-11-24"))
        }
        let router = AppRouter()
        let env = ProbeEnv(screen: view, router: router, bridge: KeeperBridge(), container: world.container,
                           look: c.look, metrics: c.cell.metrics)
        let window = try PrintHost.mount(env, size: c.cell.size, dark: c.look.scheme == .dark)
        defer { PrintHost.unmount(window) }
        try await Task.sleep(for: .milliseconds(1200))
        window.layoutIfNeeded()

        try FileManager.default.createDirectory(at: Self.outDir, withIntermediateDirectories: true)
        let url = Self.outDir.appendingPathComponent(c.fileName)
        let image = try #require(D3bHost.snapshot(window, scale: 2), "drawHierarchy 失败")
        let data = try #require(image.pngData())
        try data.write(to: url)
        #expect(FileManager.default.fileExists(atPath: url.path))
        let cg = try #require(image.cgImage)
        #expect(cg.width == Int(c.cell.size.width * 2), "图宽 ≠ 窗口宽 × 2")
        #expect(cg.height == Int(c.cell.size.height * 2), "图高 ≠ 窗口高 × 2")
        #expect(data.count > 5_000, "图太小（像是空图）")
        // 卸载窗口，并等 `onDisappear`（评分请求的挂点）在「请过」记号还在的时候触发完，再由最上面的 defer 还原记号。
        PrintHost.unmount(window)
        try await Task.sleep(for: .milliseconds(400))
    }
}
