//
//  STCompactReadersTests.swift
//  小屏兼容档 开关进主线 ④：数字键盘 / 金额框 / 字段（`STNumPad`、`STAmountBox`、`STFields` + `STField`）读 `\.stPane` 的「矮屏」条件；弹层底内边距（`STBottomSheet`）读 `sheetBottom`。
//
//  折叠屏支线里这三处的判据是「不是手机 并且 矮屏」（`pane.kind != .phone && pane.compactHeight`）；主线上手机那一格（SE）也要进矮屏档，
//  所以改成（施工表 5.4）：
//    · `STNumPad`：`pane.compactHeight`（4 列 3 排、键 50、距上 8）；
//    · `STAmountBox`：`pane.compactHeight || pane.compactFields`（大数 46、竖向内边距 5 + 3、距上 10）；
//    · `STFields` / `STField`：`(pane.compactHeight || pane.compactFields) && !inSheet`（行高 38、行距 5、距上 10）。
//  `compactFields` = 题 140 第 2 条「字段收紧」：不是矮屏档的机器上只有 AA 那几页收紧字段 / 金额框 / 键盘上边距；键盘排法和键高仍只认 `compactHeight`。
//  根上这一批恒给 `.phone`（总开关 `STPhoneTier.enabled == false`，两个开关都是 false）⇒ 三处恒走原来那一支；这里直接喂 `\.stPane` 钉：
//    ① `.phone`（默认）：键盘 226、金额框原高、字段 44 / 6（tight 40 / 5）、三者距上 10 / 12 / 12 —— 原来的数；
//    ② SE 那一份（`STPhoneTier.metrics(windowHeight: 667, safeTop: 20, safeBottom: 0)`，`kind == .phone`、`compactHeight == true`）：三处走矮屏那一支；
//    ③ 只开 `compactHeight`（手机种类）：同 ②；
//    ④ 只开 `compactFields`：金额框和字段收紧、键盘排法与键高不变（226）、键盘距上 8。
//  ⑤ 弹层底内边距（`STBottomSheet`，④ 笔 2）：`SheetColumn` 收高的预算 `reserve: 13 + max(pane.sheetBottom, 键盘)`（原 647 行的 34）和真的 `.padding(.bottom, max(pane.sheetBottom, 键盘))`
//     （原 681 行的 34）两处一起读 `sheetBottom`：默认 34 = 原来；喂 16（SE 那一份，G2）两处都 16。键盘起来时仍是 `max(sheetBottom, 键盘)`。
//  第 ③ 轮要补的：折叠屏那几格的壳把 `\.stPane` 按格写进来之后，这三处的读法不用再动（`D3bInputTests` 里 Duo 矮格那几条已钉）。
//
//  跑法：bash scripts/v7/test.sh financeTests/STCompactReadersTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("STNumPad / STAmountBox / STFields / STBottomSheet 读表（矮屏 / 字段收紧 / 弹层底内边距）", .serialized, .v7Serial)
struct STCompactReadersTests {

    // MARK: 几种格子

    /// 手机原样（根上这一批给的就是它）。
    private var phone: STPaneMetrics { .phone }
    /// SE 那一份：窗口高 667 / 上安全区 20 / 下安全区 0 ⇒ G1 + G2 + G3；`kind == .phone`、`compactHeight == true`、`compactFields == false`。
    private var se: STPaneMetrics { STPhoneTier.metrics(windowHeight: 667, safeTop: 20, safeBottom: 0) }
    /// 手机种类、只开矮屏（`compactHeight`）。
    private var heightOnly: STPaneMetrics { var m = STPaneMetrics.phone; m.compactHeight = true; return m }
    /// 手机种类、只开字段收紧（`compactFields`）。
    private var fieldsOnly: STPaneMetrics { var m = STPaneMetrics.phone; m.compactFields = true; return m }
    /// 两个都开。
    private var both: STPaneMetrics { var m = STPaneMetrics.phone; m.compactHeight = true; m.compactFields = true; return m }

    // MARK: 量具

    private func size<V: View>(of v: V, width: CGFloat = 358) -> CGSize? {
        let r = ImageRenderer(content: v.frame(width: width))
        r.scale = 1
        return r.uiImage?.size
    }

    private func png<V: View>(_ v: V, width: CGFloat = 358, scheme: ColorScheme = .light, inSheet: Bool = false) -> Data? {
        let view = v
            .environment(\.stInSheet, inSheet)
            .frame(width: width)
            .background(inSheet ? ST.Color.panel : ST.Color.page)
            .environment(\.colorScheme, scheme)
        let r = ImageRenderer(content: view)
        r.scale = 2
        return r.uiImage?.pngData()
    }

    /// 放进 `STFlow`（外边距折叠）里量总高：上面一块 20 高、没有外边距的色块 + 被测视图。总高 = 20 + 它的上外边距 + 它的高。
    private func flowHeight<V: View>(_ v: V, pane: STPaneMetrics, inSheet: Bool = false) -> CGFloat? {
        let flow = STFlow { Color.clear.frame(height: 20); v }
            .environment(\.stPane, pane)
            .environment(\.stInSheet, inSheet)
        return size(of: flow)?.height
    }

    // MARK: ① 数字键盘

    /// 高：手机 4 × 52 + 3 × 6 = 226；矮屏 3 × 50 + 2 × 6 = 162（SE 那一份、只开 `compactHeight`、两个都开）；只开 `compactFields` 不动排法和键高 = 226。
    @Test func numPadHeightFollowsCompactHeightOnly() {
        func h(_ pane: STPaneMetrics) -> CGFloat? { size(of: STNumPad().environment(\.stPane, pane))?.height }
        let tall: CGFloat = 4 * 52 + 3 * 6
        let short: CGFloat = 3 * 50 + 2 * 6
        #expect(size(of: STNumPad()) == CGSize(width: 358, height: tall), "不设 \\.stPane：照原来")
        #expect(h(phone) == tall)
        #expect(h(se) == short)
        #expect(h(heightOnly) == short)
        #expect(h(both) == short)
        #expect(h(fieldsOnly) == tall, "只开字段收紧：键盘还是 3 列 4 排、键 52")
    }

    /// 距上（`stDefaultMargin(top:)`，STFlow 里读）：手机 10；矮屏 8；字段收紧也 8（只收这一项）。
    @Test func numPadTopMargin() {
        let tall: CGFloat = 4 * 52 + 3 * 6
        let short: CGFloat = 3 * 50 + 2 * 6
        #expect(flowHeight(STNumPad(), pane: phone) == 20 + 10 + tall)
        #expect(flowHeight(STNumPad(), pane: se) == 20 + 8 + short)
        #expect(flowHeight(STNumPad(), pane: heightOnly) == 20 + 8 + short)
        #expect(flowHeight(STNumPad(), pane: fieldsOnly) == 20 + 8 + tall)
        #expect(flowHeight(STNumPad(), pane: both) == 20 + 8 + short)
    }

    /// 只开字段收紧：键盘渲出来的图和手机一张不差（排法、键高、键序都不变；距上不在图里）。矮屏那张和手机不同，且 SE = 只开矮屏。
    @Test func numPadFieldsOnlyDrawsLikePhone() {
        for scheme in [ColorScheme.dark, .light] {
            for inSheet in [false, true] {
                let name = "\(scheme == .dark ? "dark" : "light") \(inSheet ? "sheet" : "page")"
                let a = png(STNumPad().environment(\.stPane, phone), scheme: scheme, inSheet: inSheet)
                let b = png(STNumPad().environment(\.stPane, fieldsOnly), scheme: scheme, inSheet: inSheet)
                let c = png(STNumPad().environment(\.stPane, se), scheme: scheme, inSheet: inSheet)
                let d = png(STNumPad().environment(\.stPane, heightOnly), scheme: scheme, inSheet: inSheet)
                #expect(a != nil && a == b, "只开字段收紧的键盘该和手机逐字节相同：\(name)")
                #expect(c != nil && c != a, "矮屏那张该和手机不同（不然像是没读到）：\(name)")
                #expect(c == d, "SE 那一份的键盘 = 只开矮屏的键盘：\(name)")
            }
        }
    }

    // MARK: ② 金额框

    /// 高：手机原样；矮屏 / 字段收紧 / 两个都开 / SE 那一份：矮 16（大数 56 → 46 省 10、竖向内边距 11 → 5 + 3 各省 3 共 6），弹层里也一样。
    @Test func amountBoxIsSixteenShorterWhenEitherSwitchIsOn() {
        func h(_ pane: STPaneMetrics, amount: String?, inSheet: Bool) -> CGFloat? {
            size(of: STAmountBox(currency: "£ GBP", amount: amount).environment(\.stInSheet, inSheet).environment(\.stPane, pane))?.height
        }
        for inSheet in [false, true] {
            for amount in ["123.45", nil] as [String?] {
                let name = "弹层 \(inSheet) 金额 \(amount ?? "占位")"
                guard let base = h(phone, amount: amount, inSheet: inSheet) else { Issue.record("渲染失败：\(name)"); continue }
                let plain = size(of: STAmountBox(currency: "£ GBP", amount: amount).environment(\.stInSheet, inSheet))?.height
                #expect(plain == base, "不设 \\.stPane = 手机：\(name)")
                #expect(h(se, amount: amount, inSheet: inSheet) == base - 16, "SE：\(name)")
                #expect(h(heightOnly, amount: amount, inSheet: inSheet) == base - 16, "只开矮屏：\(name)")
                #expect(h(fieldsOnly, amount: amount, inSheet: inSheet) == base - 16, "只开字段收紧：\(name)")
                #expect(h(both, amount: amount, inSheet: inSheet) == base - 16, "两个都开：\(name)")
            }
        }
    }

    /// 距上：手机 12；矮屏 / 字段收紧 10。
    @Test func amountBoxTopMargin() {
        func box() -> some View { STAmountBox(currency: "£ GBP", amount: "123.45") }
        guard let tall = size(of: box().environment(\.stPane, phone))?.height,
              let short = size(of: box().environment(\.stPane, se))?.height else { Issue.record("渲染失败"); return }
        #expect(flowHeight(box(), pane: phone) == 20 + 12 + tall)
        #expect(flowHeight(box(), pane: se) == 20 + 10 + short)
        #expect(flowHeight(box(), pane: heightOnly) == 20 + 10 + short)
        #expect(flowHeight(box(), pane: fieldsOnly) == 20 + 10 + short)
    }

    /// 矮屏、字段收紧画出来是同一张（两个开关对金额框是 `||`）；和手机那张不同。
    @Test func amountBoxEitherSwitchDrawsTheSame() {
        for scheme in [ColorScheme.dark, .light] {
            for inSheet in [false, true] {
                let name = "\(scheme == .dark ? "dark" : "light") \(inSheet ? "sheet" : "page")"
                func img(_ pane: STPaneMetrics) -> Data? {
                    png(STAmountBox(currency: "£ GBP", amount: "123.45").environment(\.stPane, pane), scheme: scheme, inSheet: inSheet)
                }
                let a = img(phone)
                #expect(a != nil && img(se) != a, "矮屏那张该和手机不同：\(name)")
                #expect(img(se) == img(heightOnly), "SE = 只开矮屏：\(name)")
                #expect(img(heightOnly) == img(fieldsOnly), "只开矮屏 = 只开字段收紧：\(name)")
                #expect(img(fieldsOnly) == img(both), "两个都开 = 只开字段收紧：\(name)")
            }
        }
    }

    /// 窄屏（`stNarrow`，`ViewThatFits` 两支，`a9f090ab`）里大数的字号也跟着收：两支都走 `size`。
    /// 放得下的那一支（短币种串）：窄屏 + 矮屏 = 窄屏 + 手机矮 16（和不窄时一样）；
    /// 折行的那一支（长币种串，左边小字折成两行、和大数底对齐）：行高由两列的上沿 / 下沿共同定，矮得没有 16 那么多，但一定比只收内边距（6）多，也不超过 16
    /// （屏幕上量到：宽 370 矮 11）。
    @Test func amountBoxNarrowRowsAlsoShrink() {
        func h(_ pane: STPaneMetrics, currency: String, width: CGFloat) -> CGFloat? {
            size(of: STAmountBox(currency: currency, amount: "1,234.56")
                .environment(\.stNarrow, true).environment(\.stPane, pane), width: width)?.height
        }
        guard let tall = h(phone, currency: "£ GBP", width: 370), let short = h(se, currency: "£ GBP", width: 370) else {
            Issue.record("渲染失败"); return
        }
        #expect(tall - short == 16, "窄屏、放得下一行：量到 \(tall - short)")
        for width: CGFloat in [370, 300] {
            let long = "£ GBP · from current account"
            guard let base = h(phone, currency: long, width: width), let compact = h(se, currency: long, width: width) else {
                Issue.record("渲染失败：宽 \(width)"); continue
            }
            let diff = base - compact
            #expect(diff > 6 && diff <= 16, "宽 \(width)：折行那一支该比手机矮 6 到 16（大数也收了），量到 \(diff)")
        }
    }

    // MARK: ③ 字段

    private func fields(tight: Bool = false) -> some View {
        STFields(tight: tight) {
            STField(k: "SHOP", v: "Starbucks", tight: tight)
            STField(k: "TIME", v: "Today 14:03", tight: tight)
            STField(k: "NOTE", v: nil, placeholder: "Optional", tight: tight)
        }
    }

    /// 高：手机 3 × 44 + 2 × 6（tight 3 × 40 + 2 × 5）；矮屏 / 字段收紧 / SE：3 × 38 + 2 × 5（tight 也一样）；弹层里不收。
    @Test func fieldsRowHeightAndGapFollowEitherSwitchOutsideSheets() {
        func h(_ pane: STPaneMetrics, tight: Bool, inSheet: Bool) -> CGSize? {
            size(of: fields(tight: tight).environment(\.stInSheet, inSheet).environment(\.stPane, pane))
        }
        let normal = CGSize(width: 358, height: 3 * 44 + 2 * 6)
        let tightPhone = CGSize(width: 358, height: 3 * 40 + 2 * 5)
        let compact = CGSize(width: 358, height: 3 * 38 + 2 * 5)
        #expect(size(of: fields()) == normal, "不设 \\.stPane：照原来")
        #expect(h(phone, tight: false, inSheet: false) == normal)
        #expect(h(phone, tight: true, inSheet: false) == tightPhone)
        for (name, pane) in [("SE", se), ("只开矮屏", heightOnly), ("只开字段收紧", fieldsOnly), ("两个都开", both)] {
            #expect(h(pane, tight: false, inSheet: false) == compact, "页面里：\(name)")
            #expect(h(pane, tight: true, inSheet: false) == compact, "页面里 tight：\(name)")
            #expect(h(pane, tight: false, inSheet: true) == normal, "弹层里不收：\(name)")
            #expect(h(pane, tight: true, inSheet: true) == tightPhone, "弹层里 tight 不收：\(name)")
        }
    }

    /// 距上：手机 12；矮屏 / 字段收紧 10；弹层里仍 12。
    @Test func fieldsTopMargin() {
        func rows() -> some View { fields() }
        guard let tall = size(of: rows().environment(\.stPane, phone))?.height,
              let short = size(of: rows().environment(\.stPane, se))?.height else { Issue.record("渲染失败"); return }
        #expect(flowHeight(rows(), pane: phone) == 20 + 12 + tall)
        #expect(flowHeight(rows(), pane: se) == 20 + 10 + short)
        #expect(flowHeight(rows(), pane: fieldsOnly) == 20 + 10 + short)
        #expect(flowHeight(rows(), pane: heightOnly) == 20 + 10 + short)
        #expect(flowHeight(rows(), pane: se, inSheet: true) == 20 + 12 + tall, "弹层里不收：距上还是 12、行高还是 44")
    }

    /// 字段单个（不在 `STFields` 里）永远照旧：收紧是 `STFields` 用环境值 `\.stFieldCompact` 告诉里面的 `STField` 的。
    @Test func loneFieldIsNotAffectedByThePane() {
        let a = size(of: STField(k: "SHOP", v: "Starbucks").environment(\.stPane, phone))
        let b = size(of: STField(k: "SHOP", v: "Starbucks").environment(\.stPane, se))
        let c = size(of: STField(k: "SHOP", v: "Starbucks").environment(\.stPane, fieldsOnly))
        #expect(a == CGSize(width: 358, height: 44))
        #expect(b == a)
        #expect(c == a)
    }

    // MARK: ④ 默认值没变

    /// 度量表默认：两个开关都关着、弹层底 34；这三处读的就是它们。
    @Test func phoneDefaultsKeepEveryReaderOnTheOriginalBranch() {
        #expect(phone.compactHeight == false)
        #expect(phone.compactFields == false)
        #expect(STPaneMetrics().compactHeight == false)
        #expect(STPaneMetrics().compactFields == false)
        // 根上 `enabled` 参数传 false：给出去的恒是 .phone ⇒ 三处恒走原来那一支（总开关本身已在小屏这一轮最后一笔打开，402 / 393 的读数本来就是 .phone）
        let window = STWindowReading(width: 375, height: 667, safeTop: 20, safeBottom: 0)
        #expect(STPhoneTier.rootMetrics(window, enabled: false) == .phone)
        // SE 那一份打开矮屏、没打开字段收紧
        #expect(se.compactHeight == true)
        #expect(se.compactFields == false)
        #expect(se.kind == .phone)
    }

    // MARK: ⑤ 弹层底内边距 `sheetBottom`

    private func sheetContent(lines: Int) -> some View {
        ForEach(0..<lines, id: \.self) { i in
            Text(verbatim: "第 \(i) 行")
                .frame(maxWidth: .infinity, alignment: .leading)
                .stDefaultMargin(top: 4, bottom: 4)
        }
    }

    private func sheet(lines: Int, pane: STPaneMetrics?, keyboard: CGFloat = 0) -> AnyView {
        let base = STBottomSheet(title: "标题", sub: "副标题", body: { sheetContent(lines: lines) }, buttons: { Text(verbatim: "确认") })
            .environment(\.stKeyboardOverlap, keyboard)
        if let pane { return AnyView(base.environment(\.stPane, pane)) }
        return AnyView(base)
    }

    private func fitted(_ v: AnyView, height: CGFloat) -> CGFloat {
        UIHostingController(rootView: v).sizeThatFits(in: CGSize(width: 375, height: height)).height
    }

    private var sheet16: STPaneMetrics { var m = STPaneMetrics.phone; m.sheetBottom = 16; return m }

    /// 放得下：默认（不设 / .phone / 显式 34）三者一样高；喂 16 矮 18（真的底内边距 34 → 16）；SE 那一份（sheetBottom 16 + 矮屏档抓手下 12 → 8 + 按钮行上 12 → 8）矮 26。
    @Test func sheetBottomPaddingReadsThePane() {
        var explicit34 = STPaneMetrics.phone
        explicit34.sheetBottom = 34
        let plain = fitted(sheet(lines: 2, pane: nil), height: 10_000)
        #expect(plain > 100, "前提：量到了弹层的高（\(plain)）")
        #expect(fitted(sheet(lines: 2, pane: phone), height: 10_000) == plain)
        #expect(fitted(sheet(lines: 2, pane: explicit34), height: 10_000) == plain)
        #expect(fitted(sheet(lines: 2, pane: sheet16), height: 10_000) == plain - 18)
        // SE 那一份除了 sheetBottom = 16（矮 18）还有 compactHeight：抓手下边距 12 → 8（矮 4，子 b760c353 起），共矮 22
        // 卯（141 第 1 条后一半）：弹层里的按钮行上边距 12 → 8（`STButtonRow`，矮屏档 + 弹层里），又矮 4，共矮 26
        #expect(fitted(sheet(lines: 2, pane: se), height: 10_000) == plain - 18 - 4 - 4, "SE 那一份 sheetBottom = 16、抓手下 8、按钮行上 8")
        #expect(se.sheetBottom == 16)
        #expect(phone.sheetBottom == 34)
    }

    /// 键盘起来：底内边距 = max(sheetBottom, 键盘)。键盘 300 ⇒ 两个都是 300，一样高；键盘 20 ⇒ 34 vs 20，差 14。
    @Test func sheetBottomPaddingKeepsMaxWithKeyboard() {
        let tall = fitted(sheet(lines: 2, pane: phone, keyboard: 300), height: 10_000)
        let tall16 = fitted(sheet(lines: 2, pane: sheet16, keyboard: 300), height: 10_000)
        #expect(tall == tall16, "键盘 300 高过两个底内边距：一样高")
        let low = fitted(sheet(lines: 2, pane: phone, keyboard: 20), height: 10_000)
        let low16 = fitted(sheet(lines: 2, pane: sheet16, keyboard: 20), height: 10_000)
        #expect(low - low16 == 14, "键盘 20：max(34, 20) = 34 对 max(16, 20) = 20，差 14，量到 \(low - low16)")
    }

    /// 放不下（中段很长、提议高度比窗口还高）：`SheetColumn` 的 `reserve` 把提议高度收到「窗口高 − 顶部安全区」以内。
    /// reserve 和真的底内边距读同一个数时，整张弹层高 = 窗口高 − 顶部安全区，和 sheetBottom 是多少无关；
    /// 要是只改了一处（reserve 还是 13 + 34、真底内边距变 16），整张会矮 18（下一轮 SE 打开开关时两边差 18，N1「放不下」的判据会偏）。
    @Test func sheetReserveAndPaddingReadTheSameNumber() throws {
        let screen = try #require(STSheetScreen.maxHeight(), "取不到窗口：量不了")
        for (name, pane) in [("手机 34", phone), ("sheetBottom 16", sheet16), ("SE", se)] as [(String, STPaneMetrics)] {
            let h = fitted(sheet(lines: 120, pane: pane), height: 10_000)
            #expect(abs(h - screen) <= 0.5, "\(name)：放不下时整张弹层该 = 窗口高 − 顶部安全区 \(screen)，量到 \(h)")
        }
    }

    // MARK: ⑥ 进店页掌柜那一句（卯 G3）

    /// 离店招：手机 12；矮屏 / 字段收紧 / 折叠屏的格 8。
    @Test func shopPageKeeperBubbleTopFollowsTheTightSwitches() {
        #expect(ShopPayPage.bubbleTop(pane: phone) == 12)
        #expect(ShopPayPage.bubbleTop(pane: se) == 8)
        #expect(ShopPayPage.bubbleTop(pane: heightOnly) == 8)
        #expect(ShopPayPage.bubbleTop(pane: fieldsOnly) == 8, "compactFields 下进店页掌柜那句上边距 8")
        #expect(NewShopPage.bubbleTop(pane: fieldsOnly) == 8)
        #expect(NewShopPage.bubbleTop(pane: phone) == 12)
    }
}
