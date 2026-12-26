//
//  DockBaseTests.swift
//  小屏第二轮（卯）G4：钉底大钮的底托（`STDock` + `STDockBase` + `stScrollsDown`）。
//   · 「还能不能往下滑」的判据（`STDockBase.scrollsDown`，照 `STSheetScrollFade.edges` 的下沿那一半）：放得下 / 还能滑 / 滑到底 / 键盘起来时带上底内边距；
//   · 各页内容末尾垫的空：离底 + 钮 54 + 8，扣掉页面本来就让过的横条（有横条的手机 34、SE 0）⇒ 加上横条 = `dockBottom + 62`（手机 92、SE 78、Duo 86）；
//   · `STDock(fades: false)`：内容没透过来时和原来的 `STDock` 逐像素相同（底托只是页面色，后面本来就是页面色）；`fades: true` 在钮上方 6–24 点画渐变；
//   · 进店页掌柜那一句上边距（G3）、`ShopPayModel.opensAsAA`（题 140 第 2 条）。
//
//  跑法：bash scripts/v7/test.sh financeTests/DockBaseTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("钉底大钮的底托（G4）", .serialized, .v7Serial)
struct DockBaseTests {

    private var phone: STPaneMetrics { .phone }
    private var se: STPaneMetrics { STPhoneTier.metrics(windowHeight: 667, safeTop: 20, safeBottom: 0) }

    // MARK: 判据

    /// 容器 700、内容 600 + 底内边距 0：放得下 ⇒ 不能往下滑。
    @Test func fitsIsNotScrollable() {
        #expect(!STDockBase.scrollsDown(offset: 0, contentHeight: 600, containerHeight: 700))
        // 刚好放满：不画
        #expect(!STDockBase.scrollsDown(offset: 0, contentHeight: 700, containerHeight: 700))
        // 差不到半个点（浮点）：不画
        #expect(!STDockBase.scrollsDown(offset: 0, contentHeight: 700.3, containerHeight: 700))
    }

    @Test func moreBelowIsScrollableAndBottomIsNot() {
        #expect(STDockBase.scrollsDown(offset: 0, contentHeight: 900, containerHeight: 700))
        #expect(STDockBase.scrollsDown(offset: 120, contentHeight: 900, containerHeight: 700))
        // 滑到底（offset = 内容 − 容器 = 200）：不画
        #expect(!STDockBase.scrollsDown(offset: 200, contentHeight: 900, containerHeight: 700))
        // 回弹拉过底：不画
        #expect(!STDockBase.scrollsDown(offset: 230, contentHeight: 900, containerHeight: 700))
        // 回弹拉过顶（offset 为负）：还能往下滑
        #expect(STDockBase.scrollsDown(offset: -30, contentHeight: 900, containerHeight: 700))
    }

    /// 页面自己的底内边距（键盘起来时 `ShopPayPage` 的 `safeAreaPadding`）算进「最多能滑多少」：内容 + 内边距放得下 = 不画，放不下 = 画。
    @Test func bottomInsetCounts() {
        // 内容 600、容器 700：没内边距放得下；加 150 的底内边距（750 > 700）就还能滑 50
        #expect(!STDockBase.scrollsDown(offset: 0, contentHeight: 600, containerHeight: 700, insetBottom: 0))
        #expect(STDockBase.scrollsDown(offset: 0, contentHeight: 600, containerHeight: 700, insetBottom: 150))
        // 滑过 50 就到底
        #expect(!STDockBase.scrollsDown(offset: 50, contentHeight: 600, containerHeight: 700, insetBottom: 150))
        // 顶上的内边距（状态栏那一截）：offset = −insetTop 是停在顶上，内容 900 > 容器 700 仍能往下滑
        #expect(STDockBase.scrollsDown(offset: -20, contentHeight: 900, containerHeight: 700, insetTop: 20, insetBottom: 0))
    }

    /// 真机量到的两组几何（`onScrollGeometryChange`，英文 C5 鞋盒，滑到底停稳）：`containerSize` 已扣掉 `contentInsets`。
    /// 17 Pro：content 844.667、containerSize 840、contentInsets.bottom 34（视口 874），真能滑的量 4.667 —— 停在 4.667 就是底，不该再画渐隐（原来按「840 再加 34」算成还能滑 34）。
    /// SE：content 876.5、containerSize 667、inset 0，真能滑 209.5。
    @Test func realGeometryOnTheHomeBarPhoneAtTheBottomDoesNotFade() {
        func down(_ o: CGFloat, _ c: CGFloat, _ h: CGFloat, _ ib: CGFloat) -> Bool {
            STDockBase.scrollsDown(scrollGeometryOffset: o, contentHeight: c, containerHeight: h, insetTop: 0, insetBottom: ib)
        }
        // 17 Pro
        #expect(down(0, 844.6667, 840, 34), "起始位置：还能滑 4.667，渐隐照旧画")
        #expect(down(3.5, 844.6667, 840, 34), "还差 1.17 点，仍算能滑")
        #expect(!down(4.6667, 844.6667, 840, 34), "滑到底：不再画")
        #expect(!down(39.6667, 844.6667, 840, 34), "回弹拉过头：不画")
        // SE（inset 0，和原来一个数）
        #expect(down(0, 876.5, 667, 0))
        #expect(!down(209.5, 876.5, 667, 0))
        #expect(!down(214, 876.5, 667, 0))
        // 内容放得下（比视口矮）：从来不画
        #expect(!down(0, 600, 840, 34))
        // 键盘起来时页面自己加的底内边距（视口 = containerSize + inset）：内容 600、containerSize 550 + inset 150 = 视口 700；内容 + 150 > 700 ⇒ 还能滑 50
        #expect(down(0, 600, 550, 150))
        #expect(!down(50, 600, 550, 150))
    }

    @Test func criterionIsTheBottomHalfOfTheSheetFade() {
        for (o, c, h, it, ib) in [(0.0, 900.0, 700.0, 0.0, 0.0), (200, 900, 700, 0, 0), (-30, 900, 700, 0, 0),
                                  (10, 600, 700, 0, 150), (-20, 900, 700, 20, 34)] as [(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)] {
            let edges = STSheetScrollFade.edges(offset: o, contentHeight: c, containerHeight: h, insetTop: it, insetBottom: ib)
            #expect(STDockBase.scrollsDown(offset: o, contentHeight: c, containerHeight: h, insetTop: it, insetBottom: ib) == edges.bottom)
        }
    }

    // MARK: 垫的空

    /// 内容末尾离屏幕底 = 页面让过的底部安全区 + 垫的空 = 离底 + 54 + 8（手机 92、SE 78、Duo 86）。
    @Test func clearanceFromTheScreenBottomIsDockBottomPlus62() {
        #expect(STDockBase.reserve(dockBottom: phone.dockBottom) == 92)
        #expect(STDockBase.reserve(dockBottom: se.dockBottom) == 78)
        #expect(STDockBase.reserve(dockBottom: STPaneMetrics.Duo.dockBottom) == 86)
    }

    /// 垫的空读量到的真安全区：0（SE、折叠屏上半格）、34（普通手机）、20（iPad 兼容窗口）；nil = 还没量到，按 `homeBar` 猜（SE 0、其余 34）。
    @Test func tailFollowsTheMeasuredSafeArea() {
        let duo = STPaneMetrics.Duo.dockBottom
        #expect(STDockBase.tail(dockBottom: se.dockBottom, safeBottom: 0) == 78)          // SE
        #expect(STDockBase.tail(dockBottom: phone.dockBottom, safeBottom: 34) == 58)      // 普通手机
        #expect(STDockBase.tail(dockBottom: phone.dockBottom, safeBottom: 20) == 72)      // iPad 兼容窗口
        #expect(STDockBase.tail(dockBottom: duo, safeBottom: 0) == 86)                    // 折叠屏上半格（不贴屏底）
        #expect(STDockBase.tail(dockBottom: duo, safeBottom: 34) == 52)
        #expect(STDockBase.tail(dockBottom: 16, safeBottom: 200) == 0, "不会是负数")
        // 没量到：照猜
        #expect(STDockBase.tail(dockBottom: se.dockBottom) == 78)
        #expect(STDockBase.tail(dockBottom: phone.dockBottom) == 58)
        #expect(STDockBase.homeBar(dockBottom: se.dockBottom) == 0)
        #expect(STDockBase.homeBar(dockBottom: phone.dockBottom) == 34)
    }

    /// 挂进真窗口：窗口底部安全区给 0 / 20 / 34（`additionalSafeAreaInsets.bottom`），内容滑到底时末尾（`STDockTail` 前一格）离钮顶 = 8。
    @Test(arguments: [0.0, 20.0, 34.0] as [CGFloat])
    func contentEndSitsEightPointsAboveTheDockWhenScrolledToTheBottom(safe: CGFloat) async throws {
        final class Marks { var endMaxY: CGFloat = -1; var dockMinY: CGFloat = -1 }
        let marks = Marks()
        struct Probe: View {
            let marks: Marks
            @State private var scrollsDown = false
            var body: some View {
                ZStack(alignment: .bottom) {
                    ScrollView(.vertical) {
                        VStack(spacing: 0) {
                            Color.clear.frame(height: 1500)
                            Color.clear.frame(height: 1)
                                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { marks.endMaxY = $0 }
                            STDockTail()
                        }
                    }
                    .stScrollsDown($scrollsDown)
                    STDock(fades: scrollsDown) {
                        Color.black.frame(height: 54)
                            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { marks.dockMinY = $0 }
                    }
                    .ignoresSafeArea(.container, edges: .bottom)
                }
                .background(ST.Color.page)
            }
        }
        let host = UIHostingController(rootView: Probe(marks: marks))
        host.additionalSafeAreaInsets = UIEdgeInsets(top: 0, left: 0, bottom: safe, right: 0)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 375, height: 700))
        window.rootViewController = host
        window.makeKeyAndVisible()
        func spin() async { try? await Task.sleep(for: .milliseconds(350)); host.view.layoutIfNeeded() }
        await spin()
        func scrollViews(_ v: UIView) -> [UIScrollView] { (v as? UIScrollView).map { [$0] } ?? v.subviews.flatMap(scrollViews) }
        let sv = try #require(scrollViews(host.view).first, "找不到 ScrollView")
        sv.setContentOffset(CGPoint(x: 0, y: sv.contentSize.height - sv.bounds.height + sv.adjustedContentInset.bottom), animated: false)
        await spin()
        await spin()
        window.isHidden = true
        #expect(marks.dockMinY > 0 && marks.endMaxY > 0, "没量到：dock \(marks.dockMinY) end \(marks.endMaxY)")
        #expect(abs((marks.dockMinY - marks.endMaxY) - 8) <= 0.5, "安全区 \(safe)：末尾离钮顶 \(marks.dockMinY - marks.endMaxY)")
    }

    // MARK: 渲染

    private func png<V: View>(_ v: V, scheme: ColorScheme = .light, height: CGFloat = 200) -> Data? {
        let view = ZStack(alignment: .bottom) {
            ST.Color.page
            v
        }
        .frame(width: 358, height: height)
        .environment(\.colorScheme, scheme)
        let r = ImageRenderer(content: view)
        r.scale = 2
        return r.uiImage?.pngData()
    }

    private func button() -> some View {
        STButton("OK", style: .lime, expand: true)
    }

    /// 底托只是页面色：后面是页面色（内容没透过来）时，`STDock` 和原来逐字节相同；`fades: false` 也一样。
    @Test func dockWithoutFadesDrawsLikeBefore() {
        for scheme in [ColorScheme.light, .dark] {
            let a = png(STDock { button() }, scheme: scheme)
            let b = png(STDock(fades: false) { button() }, scheme: scheme)
            let bare = png(button().padding(.horizontal, 16).padding(.bottom, 30).frame(maxWidth: .infinity), scheme: scheme)
            #expect(a != nil && a == b)
            #expect(a == bare, "底托在页面色上看不出来：\(scheme)")
        }
    }

    /// 渐变那一段在钮上方 6–24 点：后面有内容（黑条）时，`fades: true` 把它盖成渐变，`fades: false` 只盖钮上方 6。
    @Test func fadesDrawsTheGradientAboveTheStrip() throws {
        func row<V: View>(_ dock: V) -> Data? {
            let back = Color.black.frame(width: 358, height: 200)
            let view = ZStack(alignment: .bottom) { back; dock }.frame(width: 358, height: 200)
            let r = ImageRenderer(content: view)
            r.scale = 1
            return r.uiImage?.pngData()
        }
        let plain = try #require(row(STDock(fades: false) { button() }))
        let faded = try #require(row(STDock(fades: true) { button() }))
        #expect(SmallFoldRows.diffPixels(plain, faded) > 0, "渐变开着该和没开不一样")
        // 钮顶在 200 − 30 − 54 = 116；底托从 110 起（6）；渐变在 92–110
        func px(_ d: Data, y: Int) -> UInt8 {
            guard let cg = UIImage(data: d)?.cgImage else { return 255 }
            var buf = [UInt8](repeating: 0, count: 4)
            let ctx = CGContext(data: &buf, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            ctx?.draw(cg, in: CGRect(x: -2, y: -(cg.height - 1 - y), width: cg.width, height: cg.height))
            return buf[0]
        }
        #expect(px(plain, y: 100) == 0, "没开渐变：钮上方 16 处还是后面的黑条")
        #expect(px(faded, y: 100) > 0, "开了渐变：钮上方 16 处被盖成半透明的页面色")
        #expect(px(plain, y: 112) > 0, "钮上方 4 处：页面色已经铺上了")
        #expect(px(plain, y: 80) == 0 && px(faded, y: 80) == 0, "再往上 18 以外不动")
    }

    /// 系统键盘开合一轮后记的底部安全区回到起键盘之前的数（SE 实测的顺序：含键盘的 260 在高还是 0 时到、回到 0 的那次在高还没清零时到）；
    /// 没回来的话 `STDockTail` 一直是 0，进店页滑不动。
    @Test func safeBottomReturnsAfterTheKeyboardHides() {
        var kept: CGFloat?
        var measured: CGFloat?
        func report(_ v: CGFloat?, up: Bool) {
            if let v { measured = v }
            kept = STDockBase.keptSafeBottom(old: kept, measured: measured, keyboardUp: up)
        }
        report(nil, up: false)
        #expect(kept == nil, "还没量到：照旧 nil")
        for round in 1...3 {
            report(0, up: false)
            report(260, up: false)     // 起键盘：安全区先到
            report(0, up: true)        // 收键盘：安全区先回去，高还没清零
            #expect(kept == 260, "键盘没收完不动（第 \(round) 轮）")
            report(nil, up: false)     // keyboardDidHide
            #expect(kept == 0, "收完回到起键盘之前（第 \(round) 轮）")
            #expect(STDockBase.tail(dockBottom: STPhoneTier.homeIndicatorlessDockBottom, safeBottom: kept) == 78)
        }
    }

    // MARK: 进店页

    /// G3：掌柜那一句离店招 8（折叠屏的格 / 矮屏 / 字段收紧）；手机 12。
    @Test func bubbleTopIsTightOnSEOnCompactFieldsAndOnDuo() {
        #expect(ShopPayPage.bubbleTop(pane: phone) == 12)
        #expect(ShopPayPage.bubbleTop(pane: se) == 8)
        var f = phone; f.compactFields = true
        #expect(ShopPayPage.bubbleTop(pane: f) == 8)
        var d = phone; d.kind = .main
        #expect(ShopPayPage.bubbleTop(pane: d) == 8)
        #expect(NewShopPage.bubbleTop(pane: phone) == 12)
        #expect(NewShopPage.bubbleTop(pane: se) == 8)
        #expect(NewShopPage.bubbleTop(pane: f) == 8)
        #expect(NewShopPage.bubbleTop(pane: d) == 8)
    }

    /// 题 140 第 2 条：AA 草稿（18 / 97 / 115、钱庄 ＋ → AA）进来 = true；06 / 07（没有 AA）= false；页上打开 AA 不改它。
    @Test func opensAsAAIsDecidedOnEntry() {
        func draft(_ aa: AASplitDraft?) -> ReceiptDraft { ReceiptDraft(merchant: "Cafe", amount: 40, currencyCode: "GBP", date: Date(timeIntervalSince1970: 1_800_000_000), aa: aa) }
        let even = AASplitDraft.even(total: 40, people: 2, currency: "GBP")
        #expect(ShopPayModel(shopID: nil, draft: draft(even)).opensAsAA)                                     // 18
        #expect(ShopPayModel(shopID: nil, draft: draft(AASplitDraft.even(total: 0, people: 2, currency: "GBP"))).opensAsAA)   // 钱庄 ＋ → AA
        #expect(ShopPayModel(shopID: nil, draft: draft(.shareOnly(mine: 20, payer: "Sam"))).opensAsAA)       // 115
        #expect(!ShopPayModel(shopID: nil, draft: draft(nil)).opensAsAA)                                     // 07
        #expect(!ShopPayModel(shopID: nil, draft: nil).opensAsAA)                                            // 06
        let m = ShopPayModel(shopID: nil, draft: nil)
        m.aaOn = true
        #expect(!m.opensAsAA, "页上打开 AA 不跟着变")
        let n = ShopPayModel(shopID: nil, draft: draft(even))
        n.aaOn = false
        #expect(n.opensAsAA, "页上关掉 AA 也不跟着变")
    }
}
