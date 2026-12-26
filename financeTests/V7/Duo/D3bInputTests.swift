//
//  D3bInputTests.swift
//  financeTests · 小屏兼容档 开关进主线 ④（从折叠屏支线 D3b 的同名文件搬来）；出票 6 条折叠屏第 ③ 轮补回
//  数字键盘 / 金额框 / 字段 读 `\.stPane`（契约 §6.3）
//
//  ① `STNumPad.keys(compact:)` / `columns(compact:)` 的顺序与列数；渲出来的高：矮屏 3 × 50 + 2 × 6 = 162、手机 4 × 52 + 3 × 6 = 226（宽 358、scale 1）。
//  ② `STAmountBox` 矮屏比手机矮；`STFields { STField × 3 }`：矮屏页面里每行 38 / 行距 5、弹层里和手机一样 44 / 6。
//  ③ 手机上逐像素相同：`STNumPad`、`STAmountBox`、`STField` / `STFields` 的旧 body 各抄一份（`Legacy…`），和改后的在默认环境下各用
//     `ImageRenderer`（scale 2，夜街 / 白天 × 中 / 英，页面 / 弹层）渲一张，逐字节比 PNG。
//     ⚠️ `Legacy…` 副本是从 `b67d9e85` 上的主线现状重抄的（不是支线 11-17 的旧样子）：`STAmountBox` 分成两个私有行结构（`STAmountPlainRow` / `STAmountFoldedRow`，
//        外面 `if narrow { ViewThatFits }`）并带着 `STAmountRevealTap`（`a9f090ab`、`4f8abcbc`）；`STField` 的值走 `STFieldValue`（`d179ab9c`）。
//        私有小类型在这里一起抄成 `LegacyAmountPlainRow` 等。窄屏那一支（`stNarrow` = true，ViewThatFits 选折行那一行）另有两条对拍。
//
//  ④ 出票 6 条（`printedOverlay…`）：Duo 外屏一格里高小票的钮在格里（含右上贴纸当块顶下限）、短小票居中、手机上高小票照旧不限高；手机上和改前逐点 / 逐像素相同
//     （改前 = 主线 `ba9e0fb0` 的 N3 body，抄成 `LegacyPrintedOverlay`，私有的 Paper / Gain / Gain2 一起抄）。从折叠屏支线 `1.1-wip/duo`（`5612c654`）搬来，
//     支线那份对的是分叉点的旧 body、测的是支线的 `STPrintedColumn`，这里照 N3 + `topEdge` 重写；真 `UIWindow` 小工具 `D3bHost` 在 `D3bHost.swift`。
//  支线判据 `pane.kind != .phone && pane.compactHeight` 在主线上改成不看 `kind`（表 5.4），所以「手机 + 矮屏」（SE 那一份）也走矮屏那一支：见 `STCompactReadersTests`。
//  支线这份 15 条在这里都有（①②③ 的 9 条 + ④ 出票 6 条），另有主线独有 2 条（`amountBoxNarrowMatchesLegacyOnPhone`、`fieldsFoldedValueMatchesLegacyOnPhone`），现在共 17 条。
//

import Testing
import Foundation
import SwiftUI
import UIKit
@testable import finance

// MARK: - 抄一份改之前的几个组件（`b67d9e85`）

/// `STNumPad`（改之前）逐字抄来。
private struct LegacyNumPad: View {
    var onKey: (STNumPad.Key) -> Void = { _ in }
    @Environment(\.stInSheet) private var inSheet
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let keys: [STNumPad.Key] = [.digit(1), .digit(2), .digit(3), .digit(4), .digit(5), .digit(6), .digit(7), .digit(8), .digit(9), .dot, .digit(0), .delete]
        Grid(horizontalSpacing: 6, verticalSpacing: 6) {
            ForEach(0..<4, id: \.self) { r in
                GridRow {
                    ForEach(0..<3, id: \.self) { c in key(keys[r * 3 + c]) }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .stDefaultMargin(top: 10)
    }

    private func key(_ k: STNumPad.Key) -> some View {
        let light = scheme == .light
        let alt: Bool = { if case .digit = k { return false } else { return true } }()
        let bg: Color, fg: Color, border: Color
        if alt {
            if inSheet && light { bg = ST.Color.hex(0xE5E3DA); fg = ST.Color.hex(0x4F4E4A); border = ST.Color.hex(0xE5E3DA) }
            else if inSheet { bg = ST.Color.panel2; fg = ST.Color.ink2; border = ST.Color.line }
            else if light { bg = ST.Color.hex(0xF1EFE8); fg = ST.Color.hex(0x4F4E4A); border = ST.Color.hex(0xB9B6AD) }
            else { bg = ST.Color.panel2; fg = ST.Color.ink2; border = ST.Color.line }
        } else {
            if inSheet && light { bg = ST.Color.black; fg = ST.Color.white; border = ST.Color.black }
            else if light { bg = ST.Color.pureWhite; fg = ST.Color.black; border = ST.Color.black }
            else { bg = ST.Color.black; fg = ST.Color.white; border = ST.Color.hex(0x333333) }
        }
        return Button { onKey(k) } label: {
            Group {
                switch k {
                case .digit(let d): Text(verbatim: "\(d)").stType(.display(24, lh: 1))
                case .dot: Text(verbatim: ".").stType(.sans(.bold, 13, lh: 1))
                case .delete: STIcon("del", size: 22)
                }
            }
            .foregroundStyle(fg)
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background(bg)
            .stBorder(2, border)
            .contentShape(Rectangle())
        }
        .buttonStyle(STPressStyle())
    }
}

/// `STAmountBox`（改之前，`b67d9e85`）逐字抄来：`body` + `row(ph:)` + 两个私有行结构 + `STAmountRevealTap` + `STAmountShadow`。
private struct LegacyAmountBox: View {
    var currency: String
    var amount: String?
    @Environment(\.stInSheet) private var inSheet
    @Environment(\.stNarrow) private var narrow

    var body: some View {
        let ph = (amount ?? "").isEmpty
        row(ph: ph)
        .foregroundStyle(ST.Color.black)
        .padding(.vertical, 11)
        .padding(.horizontal, 17)
        .frame(maxWidth: .infinity)
        .background(ST.Color.white)
        .stBorder(3, ST.Color.black)
        .modifier(LegacyAmountShadow(inSheet: inSheet))
        .modifier(LegacyAmountRevealTap())
        .stDefaultMargin(top: 12)
    }

    @ViewBuilder private func row(ph: Bool) -> some View {
        let text = ph ? "0" : amount!
        if narrow {
            ViewThatFits(in: .horizontal) {
                LegacyAmountPlainRow(currency: currency, text: text, ph: ph)
                LegacyAmountFoldedRow(currency: currency, text: text, ph: ph)
            }
        } else {
            LegacyAmountPlainRow(currency: currency, text: text, ph: ph)
        }
    }
}

private let legacyAmountSmallType = STType.mono(11, lh: 1, em: 0.24)

private struct LegacyAmountPlainRow: View {
    let currency: String
    let text: String
    let ph: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(verbatim: currency)
                .stType(legacyAmountSmallType)
                .fixedSize()
            Spacer(minLength: 8)
            Text(verbatim: text)
                .stType(.display(56, lh: 1, em: 0.01))
                .foregroundStyle(ph ? ST.Color.hex(0xAAAAAA) : ST.Color.black)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
    }
}

private struct LegacyAmountFoldedRow: View {
    let currency: String
    let text: String
    let ph: Bool

    var body: some View {
        HStack(alignment: .lastTextBaseline, spacing: 0) {
            STFoldText(currency, style: legacyAmountSmallType, original: Text(verbatim: currency).stType(legacyAmountSmallType))
            Spacer(minLength: 8)
            Text(verbatim: text)
                .stType(.display(56, lh: 1, em: 0.01))
                .foregroundStyle(ph ? ST.Color.hex(0xAAAAAA) : ST.Color.black)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .layoutPriority(1)
        }
    }
}

private struct LegacyAmountRevealTap: ViewModifier {
    @Environment(\.stSheetRevealEnd) private var revealEnd

    func body(content: Content) -> some View {
        let outcome = STSheetAmountTap.outcome(lit: true, canReveal: revealEnd != nil)
        if outcome == .reveal, let revealEnd {
            content
                .contentShape(Rectangle())
                .simultaneousGesture(TapGesture().onEnded { revealEnd() })
        } else {
            content
        }
    }
}

private struct LegacyAmountShadow: ViewModifier {
    var inSheet: Bool
    func body(content: Content) -> some View {
        if inSheet { content.stHardShadow(ST.Color.lime, 4) } else { content.stPopShadow() }
    }
}

/// `STField`（改之前，`b67d9e85`，只留带 trailing、不带 TextField 的那一支）逐字抄来；值那一格 `STFieldValue` 是 private，抄成 `LegacyFieldValue`。
private struct LegacyField<Trailing: View>: View {
    var k: String
    var v: String?
    var placeholder: String?
    var tag2: String?
    var tight: Bool = false
    var cursor: Bool = false
    var trailing: Trailing

    @Environment(\.stEnglish) private var en
    @Environment(\.stInSheet) private var inSheet
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let light = scheme == .light
        let bg: Color = inSheet ? (light ? ST.Color.pureWhite : ST.Color.panel2) : (light ? ST.Color.pureWhite : ST.Color.panel)
        let border: Color = inSheet ? (light ? ST.Color.black : ST.Color.line) : (light ? ST.Color.hex(0xD6D4CC) : ST.Color.line)
        let vType = STType.sans(.bold, 15, lh: 1.3)
        HStack(alignment: .center, spacing: 10) {
            Text(verbatim: k)
                .stType(.mono(9, lh: 1.3, em: en ? 0.12 : 0.18))
                .foregroundStyle(ST.Color.ink2)
                .frame(width: 56, alignment: .leading)
            Group {
                HStack(spacing: 0) {
                    let ph = (v ?? "").isEmpty
                    LegacyFieldValue(text: ph ? (placeholder ?? "") : v!,
                                     style: ph ? STType.sans(.medium, 15, lh: 1.3) : vType,
                                     color: ph ? ST.Color.ink3 : ST.Color.ink,
                                     folds: STFieldFold.folds(cursor: cursor, tag2: tag2))
                    if cursor {
                        Rectangle().fill(ST.Color.orange).frame(width: 2, height: 18).padding(.leading, 2)
                    }
                    if let tag2 {
                        STSticker(tag2).padding(.leading, 5)
                    }
                }
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            // 52038695 起有意改的（字尾 p / y / g 别被切）：值那格的 `.clipped()` 右边放宽 `STFieldFold.hairline`，副本跟上；其余照旧逐字节比。
            .clipShape(STRightSlackClip(slack: STFieldFold.hairline))
            trailing
        }
        .padding(.vertical, tight ? 7 : 9)
        .padding(.horizontal, 14)
        .frame(minHeight: tight ? 40 : 44)
        .frame(maxWidth: .infinity)
        .background(bg)
        .stBorder(2, border)
    }
}

private struct LegacyFieldValue: View {
    var text: String
    var style: STType
    var color: Color
    var folds: Bool

    var body: some View {
        if folds {
            STFoldText(text, style: style, blocks: STFieldFold.blocks(text), avoidOrphan: !text.contains(" · "),
                       slack: STFieldFold.hairline, original: Text(verbatim: text).stType(style))
                .foregroundStyle(color)
        } else {
            Text(verbatim: text).stType(style).foregroundStyle(color).fixedSize()
        }
    }
}

/// `STFields`（改之前）逐字抄来。
private struct LegacyFields<Content: View>: View {
    var tight: Bool = false
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: tight ? 5 : 6) { content }
            .frame(maxWidth: .infinity)
            .stDefaultMargin(top: 12)
    }
}

/// `STPrintedOverlay`（改之前 = 主线 `ba9e0fb0` 的 N3 body）逐字抄来；N3 里私有的 `STPrintedPaper` / `STPrintedGain` / `STPrintedGain2` 一起抄成 `Legacy…`。
/// `STPrintedStage` / `STPrintedBlock` / `STPrintedLead` 是 internal，直接用（手机调用形：`bottomMargin: currentBottomMargin()`，不传 `topEdge`）。
private struct LegacyPrintedOverlay<Receipt: View, Buttons: View>: View {
    var lead: (String, String)?
    var gain: String?
    var gain2: String?
    var confetti: Bool = true
    var receipt: Receipt
    var buttons: Buttons

    var body: some View {
        ZStack(alignment: .topLeading) {
            ST.Color.scrim
            STPrintedStage(bottomMargin: STPrintedPlace.currentBottomMargin()) {
                STPrintedBlock {
                    LegacyPrintedPaper(receipt: receipt)
                } buttons: {
                    buttons
                }
                .stPrintedRole(.block)
                if let lead {
                    STPrintedLead(top: lead.0, bold: lead.1)
                        .stPrintedRole(.lead)
                }
                if let gain {
                    LegacyPrintedGain(text: gain)
                }
                if let gain2 {
                    LegacyPrintedGain2(text: gain2)
                        .stPrintedRole(.floor)
                }
            }
            if confetti { STConfetti() }
        }
    }
}

private struct LegacyPrintedPaper<Receipt: View>: View {
    var receipt: Receipt

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        receipt
            .shadow(color: ST.Color.hex(0x000000, scheme == .light ? 0.35 : 0.6), radius: 30, x: 0, y: 30)
    }
}

private struct LegacyPrintedGain: View {
    let text: String

    var body: some View {
        STSticker(text, lime: true).rotationEffect(.degrees(6))
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.trailing, 34)
            .padding(.top, 120)
    }
}

private struct LegacyPrintedGain2: View {
    let text: String

    var body: some View {
        STSticker(text).rotationEffect(.degrees(-6))
            .padding(.leading, 34)
            .padding(.top, 150)
    }
}

// MARK: - 出票测试用的视图

@MainActor @Observable
private final class PrintedBox {
    var receipt: CGRect = .zero
    var left: CGRect = .zero
    var right: CGRect = .zero
}

/// 小票 = 指定高的白块，两颗钮 = 40 高的色块；量它们的全局框。
private struct PrintedProbe: View {
    let box: PrintedBox
    var receiptHeight: CGFloat
    var body: some View {
        STPrintedOverlay(gain: "+1", confetti: false) {
            Color.white
                .frame(height: receiptHeight)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { box.receipt = $0 }
        } buttons: {
            Color.green.frame(height: 40)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { box.left = $0 }
            Color.blue.frame(height: 40)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { box.right = $0 }
        }
    }
}

@MainActor
@Suite("D3b · 数字键盘 / 金额框 / 字段 / 出票 读表", .serialized, .v7Serial)
struct D3bInputTests {

    /// Duo 矮格（外屏那一格那样）：条在右边 84、矮屏。
    private static let duoCompact = STPaneMetrics.duo(
        kind: .main, topBar: 0,
        rail: STRailSpec(edge: .trailing, width: 84, toolsTop: 188), compactHeight: true)
    /// Duo 但不矮（内屏竖着的上格那样：顶上有横状态栏、格里自己画竖栏、不贴条；`compactHeight == false` ⇒ 一切照手机）。
    private static let duoNotCompact = STPaneMetrics.duo(kind: .main, topBar: 82, rail: nil, compactHeight: false)

    private func size<V: View>(of v: V) -> CGSize? {
        let r = ImageRenderer(content: v)
        r.scale = 1
        return r.uiImage?.size
    }

    // MARK: ① STNumPad

    @Test func numPadKeyOrderAndColumns() {
        typealias K = STNumPad.Key
        #expect(STNumPad.columns(compact: false) == 3)
        #expect(STNumPad.columns(compact: true) == 4)
        let phone: [K] = [.digit(1), .digit(2), .digit(3), .digit(4), .digit(5), .digit(6), .digit(7), .digit(8), .digit(9), .dot, .digit(0), .delete]
        let compact: [K] = [.digit(1), .digit(2), .digit(3), .delete, .digit(4), .digit(5), .digit(6), .dot, .digit(7), .digit(8), .digit(9), .digit(0)]
        #expect(STNumPad.keys(compact: false) == phone)
        #expect(STNumPad.keys(compact: true) == compact)
        // 两种都是 12 个键、每个只出现一次、行数整除列数
        #expect(Set(STNumPad.keys(compact: false)).count == 12)
        #expect(Set(STNumPad.keys(compact: true)).count == 12)
        #expect(STNumPad.keys(compact: false).count % STNumPad.columns(compact: false) == 0)
        #expect(STNumPad.keys(compact: true).count % STNumPad.columns(compact: true) == 0)
    }

    @Test func numPadHeights() {
        let phone = size(of: STNumPad().frame(width: 358))
        let duo = size(of: STNumPad().frame(width: 358).environment(\.stPane, Self.duoCompact))
        let notCompact = size(of: STNumPad().frame(width: 358).environment(\.stPane, Self.duoNotCompact))
        #expect(phone == CGSize(width: 358, height: 4 * 52 + 3 * 6))
        #expect(duo == CGSize(width: 358, height: 3 * 50 + 2 * 6))
        #expect(notCompact == phone, "Duo 但不矮（compactHeight == false）：数字键盘照手机")
    }

    @Test func numPadDuoKeysStillSendTheRightKey() {
        // 矮屏只换排法，键本身（按下去发什么）不变：手点的是 STNumPad.keys(compact:) 里对应位置的键，这里只核键集合不变
        #expect(Set(STNumPad.keys(compact: true)) == Set(STNumPad.keys(compact: false)))
    }

    // MARK: ② STAmountBox / STFields 的高

    @Test func amountBoxCompactIsShorter() {
        func h<V: View>(_ v: V) -> CGFloat { size(of: v.frame(width: 358))?.height ?? -1 }
        for inSheet in [false, true] {
            let phone = h(STAmountBox(currency: "£ GBP", amount: "123.45").environment(\.stInSheet, inSheet))
            let duo = h(STAmountBox(currency: "£ GBP", amount: "123.45").environment(\.stInSheet, inSheet).environment(\.stPane, Self.duoCompact))
            let ph = h(STAmountBox(currency: "£ GBP", amount: nil).environment(\.stInSheet, inSheet))
            let phDuo = h(STAmountBox(currency: "£ GBP", amount: nil).environment(\.stInSheet, inSheet).environment(\.stPane, Self.duoCompact))
            let notCompact = h(STAmountBox(currency: "£ GBP", amount: "123.45").environment(\.stInSheet, inSheet).environment(\.stPane, Self.duoNotCompact))
            #expect(phone > 0)
            // 大数 56 → 46（行高 = 字号，lh: 1）省 10，竖向内边距 11 → 5 + 3 = 8 各省 3 共 6 ⇒ 矮 16
            // （派工单写的是 26：56 − 46 + 2 × (11 − 8) 算错了，应是 10 + 6 = 16）
            #expect(phone - duo == 16, "弹层 \(inSheet)：矮屏金额框该比手机矮 16，量到 \(phone - duo)")
            #expect(ph - phDuo == 16, "占位「0」弹层 \(inSheet)：量到 \(ph - phDuo)")
            #expect(notCompact == phone, "Duo 但不矮：金额框照手机")
        }
    }

    @Test func fieldsRowHeightAndGap() {
        func fields(tight: Bool = false) -> some View {
            STFields(tight: tight) {
                STField(k: "SHOP", v: "Starbucks", tight: tight)
                STField(k: "TIME", v: "Today 14:03", tight: tight)
                STField(k: "NOTE", v: nil, placeholder: "Optional", tight: tight)
            }
            .frame(width: 358)
        }
        // 手机：3 × 44 + 2 × 6
        #expect(size(of: fields()) == CGSize(width: 358, height: 3 * 44 + 2 * 6))
        #expect(size(of: fields(tight: true)) == CGSize(width: 358, height: 3 * 40 + 2 * 5))
        // Duo 页面里：3 × 38 + 2 × 5（tight 也一样收到 38 / 5）
        #expect(size(of: fields().environment(\.stPane, Self.duoCompact)) == CGSize(width: 358, height: 3 * 38 + 2 * 5))
        #expect(size(of: fields(tight: true).environment(\.stPane, Self.duoCompact)) == CGSize(width: 358, height: 3 * 38 + 2 * 5))
        // Duo 弹层里：还是 44 / 6（tight 也照旧 40 / 5）
        #expect(size(of: fields().environment(\.stInSheet, true).environment(\.stPane, Self.duoCompact)) == CGSize(width: 358, height: 3 * 44 + 2 * 6))
        #expect(size(of: fields(tight: true).environment(\.stInSheet, true).environment(\.stPane, Self.duoCompact)) == CGSize(width: 358, height: 3 * 40 + 2 * 5))
        // Duo 但不矮：照手机
        #expect(size(of: fields().environment(\.stPane, Self.duoNotCompact)) == CGSize(width: 358, height: 3 * 44 + 2 * 6))
    }

    @Test func fieldCompactEnvironmentDefaultsToFalse() {
        #expect(EnvironmentValues().stFieldCompact == false)
    }

    // MARK: ③ 手机上逐像素相同

    private func png<V: View>(_ v: V, en: Bool, scheme: ColorScheme, inSheet: Bool, narrow: Bool = false, width: CGFloat = ST.M.mockupWidth - 32)
        -> (data: Data, pixels: CGSize)? {
        let view = v
            .environment(\.stInSheet, inSheet)
            .environment(\.stNarrow, narrow)
            .frame(width: width)
            .background(inSheet ? ST.Color.panel : ST.Color.page)
            .environment(\.colorScheme, scheme)
            .environment(\.stEnglish, en)
        let r = ImageRenderer(content: view)
        r.scale = 2
        guard let img = r.uiImage, let data = img.pngData() else { return nil }
        return (data, CGSize(width: img.size.width * img.scale, height: img.size.height * img.scale))
    }

    /// 两个版本各渲 夜街 / 白天 × 中 / 英 × 页面 / 弹层 共 8 张，逐字节比；返回 8 张里不同图的个数（防「全是同一张空图」）。
    private func compare<A: View, B: View>(_ name: String, narrow: Bool = false, width: CGFloat = ST.M.mockupWidth - 32,
                                           old: (Bool) -> A, new: (Bool) -> B) -> Int {
        defer { ST.languageOverride = nil }
        var seen: [String: Data] = [:]
        for en in [false, true] {
            ST.languageOverride = en
            for scheme in [ColorScheme.dark, .light] {
                for inSheet in [false, true] {
                    let tag = "\(name)-\(scheme == .dark ? "dark" : "light")-\(en ? "en" : "zh")-\(inSheet ? "sheet" : "page")"
                    guard let a = png(STFlow { Text(verbatim: "above").frame(height: 6); old(en) }, en: en, scheme: scheme, inSheet: inSheet, narrow: narrow, width: width),
                          let b = png(STFlow { Text(verbatim: "above").frame(height: 6); new(en) }, en: en, scheme: scheme, inSheet: inSheet, narrow: narrow, width: width) else {
                        Issue.record("渲染失败：\(tag)")
                        continue
                    }
                    #expect(a.pixels.width == width * 2, "宽应是 \(width) × 2：\(tag)")
                    #expect(a.pixels.height > 40, "高度不对（像是空图）：\(tag)")
                    #expect(a.pixels == b.pixels, "尺寸不同：\(tag)")
                    #expect(a.data == b.data, "旧的和新的在手机上的 PNG 不逐字节相同：\(tag)")
                    seen[tag] = a.data
                }
            }
        }
        return Set(seen.values).count
    }

    @Test func numPadMatchesLegacyPixelForPixelOnPhone() {
        let distinct = compare("numpad", old: { _ in LegacyNumPad() }, new: { _ in STNumPad() })
        // 页面 / 弹层 × 夜街 / 白天 = 4 种不同的图（中 / 英不改数字键盘）
        #expect(distinct == 4)
    }

    @Test func amountBoxMatchesLegacyPixelForPixelOnPhone() {
        let withValue = compare("amount", old: { _ in LegacyAmountBox(currency: "£ GBP", amount: "123.45") },
                                new: { _ in STAmountBox(currency: "£ GBP", amount: "123.45") })
        let placeholder = compare("amount-ph", old: { _ in LegacyAmountBox(currency: "£ GBP", amount: nil) },
                                  new: { _ in STAmountBox(currency: "£ GBP", amount: nil) })
        #expect(withValue == 4)
        #expect(placeholder == 4)
    }

    /// 窄屏那一支（`stNarrow` = true，`ViewThatFits`：放得下 = 原来那一行；放不下 = 左边小字折行 + 大数先拿宽，`a9f090ab`）：
    /// 370 宽放得下（第一支）、300 宽放不下（折行那一支），改前改后各比 8 张。
    @Test func amountBoxNarrowMatchesLegacyOnPhone() {
        let long = "£ GBP · from current account"
        for width: CGFloat in [370, 300] {
            let distinct = compare("amount-narrow-\(Int(width))", narrow: true, width: width,
                                   old: { en in LegacyAmountBox(currency: en ? long : "£ GBP · 来自活期账户", amount: "1,234,567.89") },
                                   new: { en in STAmountBox(currency: en ? long : "£ GBP · 来自活期账户", amount: "1,234,567.89") })
            // 页面 / 弹层 × 夜街 / 白天 × 中 / 英 = 8 种不同的图
            #expect(distinct == 8, "宽 \(width)")
        }
    }

    private func legacyFields(_ en: Bool, tight: Bool) -> some View {
        LegacyFields(tight: tight) {
            LegacyField(k: "SHOP", v: en ? "Starbucks" : "星巴克", placeholder: nil, trailing: EmptyView())
            LegacyField(k: "TIME", v: nil, placeholder: en ? "Which day" : "哪一天", tight: tight, trailing: EmptyView())
            LegacyField(k: "NOTE", v: en ? "afternoon" : "下午", placeholder: nil, tag2: en ? "Coffee" : "咖啡", tight: tight, trailing: EmptyView())
            LegacyField(k: "TAG", v: en ? "Starbucks" : "星巴克", placeholder: nil, tight: tight, trailing: STSticker(en ? "KEEPER" : "掌柜填的", lime: true))
            LegacyField(k: "RULE", v: en ? "Always Coffee" : "以后都记到咖啡铺", placeholder: nil, tight: tight,
                        trailing: STFieldSwitch(isOn: .constant(true), label: en ? "Always Coffee" : "以后都记到咖啡铺"))
            LegacyField(k: "AMT", v: "12", placeholder: nil, tight: tight, cursor: true, trailing: EmptyView())
        }
    }

    private func currentFields(_ en: Bool, tight: Bool) -> some View {
        STFields(tight: tight) {
            STField(k: "SHOP", v: en ? "Starbucks" : "星巴克")
            STField(k: "TIME", v: nil, placeholder: en ? "Which day" : "哪一天", tight: tight)
            STField(k: "NOTE", v: en ? "afternoon" : "下午", tag2: en ? "Coffee" : "咖啡", tight: tight)
            STField(k: "TAG", v: en ? "Starbucks" : "星巴克", tag: en ? "KEEPER" : "掌柜填的", tight: tight)
            STField(k: "RULE", v: en ? "Always Coffee" : "以后都记到咖啡铺", sw: .constant(true), tight: tight)
            STField(k: "AMT", v: "12", tight: tight, cursor: true)
        }
    }

    @Test func fieldsMatchLegacyPixelForPixelOnPhone() {
        let normal = compare("fields", old: { legacyFields($0, tight: false) }, new: { currentFields($0, tight: false) })
        let tight = compare("fields-tight", old: { legacyFields($0, tight: true) }, new: { currentFields($0, tight: true) })
        // 页面 / 弹层 × 夜街 / 白天 × 中 / 英 = 8 种不同的图
        #expect(normal == 8)
        #expect(tight == 8)
    }

    /// 值放不下要折行的那一支（`STFieldValue` → `STFoldText`，`d179ab9c`）：窄一点的宽（300）放一条很长的值，改前改后逐字节比。
    @Test func fieldsFoldedValueMatchesLegacyOnPhone() {
        func old(_ en: Bool) -> some View {
            LegacyFields {
                LegacyField(k: "TAGS", v: en ? "Groceries · Coffee · Lunch · Weekend trip" : "买菜 · 咖啡 · 午饭 · 周末出游 · 打车回家", placeholder: nil,
                            trailing: STSticker(en ? "EDIT" : "改", lime: true))
                LegacyField(k: "NOTE", v: nil, placeholder: en ? "Anything to remember about this one → later" : "想记一句什么都行 → 以后翻出来看", trailing: EmptyView())
            }
        }
        func new(_ en: Bool) -> some View {
            STFields {
                STField(k: "TAGS", v: en ? "Groceries · Coffee · Lunch · Weekend trip" : "买菜 · 咖啡 · 午饭 · 周末出游 · 打车回家", tag: en ? "EDIT" : "改")
                STField(k: "NOTE", v: nil, placeholder: en ? "Anything to remember about this one → later" : "想记一句什么都行 → 以后翻出来看")
            }
        }
        let distinct = compare("fields-fold", narrow: true, width: 300, old: { old($0) }, new: { new($0) })
        #expect(distinct == 8)
    }

    // MARK: ④ STPrintedOverlay

    /// Duo 外屏一格（402 × 678、条 84）里 1200 高的小票：块顶 = 右上贴纸底 + 6（`PrintedProbe` 带 `gain: "+1"`，Duo 上它也当下限，题 F1-b），
    /// 放不下 ⇒ 小票在块里滑、两颗钮钉在格里（离底 ≥ 24、左右 ≥ 34）。
    @Test func printedOverlayKeepsButtonsInsideTheDuoCell() async throws {
        let box = PrintedBox()
        let window = try D3bHost.mount(
            PrintedProbe(box: box, receiptHeight: 1200).environment(\.stPane, Self.duoCompact),
            size: CGSize(width: 402, height: 678))
        defer { D3bHost.unmount(window) }
        let got = await D3bHost.waitUntil { box.right.width > 0 && box.receipt.height > 0 }
        #expect(got, "没量到两颗钮 / 小票的框")
        try await Task.sleep(for: .milliseconds(300))
        let cellRight: CGFloat = 402 - 84
        for (name, r) in [("左钮", box.left), ("右钮", box.right)] {
            #expect(r.minY >= 0, "\(name) 顶 \(r.minY) 该 ≥ 0")
            #expect(r.maxY <= 678, "\(name) 底 \(r.maxY) 该 ≤ 678")
            #expect(r.maxY <= 678 - 24 + 0.5, "\(name) 底 \(r.maxY) 该留 24 的底边（整列上下各留 24）")
            #expect(r.minX >= 34 - 0.5, "\(name) 左 \(r.minX) 该 ≥ 34")
            #expect(r.maxX <= cellRight - 34 + 0.5, "\(name) 右 \(r.maxX) 该 ≤ 格宽 − 34 = \(cellRight - 34)")
        }
        // 小票内容还是 1200（在 ScrollView 里滚），没被压扁；块顶在贴纸下面（不是 24：右上贴纸当下限）
        #expect(box.receipt.height == 1200)
        #expect(box.receipt.minY - 8 > 24 + 0.5, "右上贴纸当下限：块顶 \(box.receipt.minY - 8) 该比 24 低")
        // 两颗钮并排、等宽
        #expect(abs(box.left.width - box.right.width) < 0.5)
        #expect(box.left.maxX <= box.right.minX)
    }

    @Test func printedOverlayShortReceiptKeepsItsHeightOnDuo() async throws {
        // 放得下的小票在矮格里也不被拉伸、不被压：高 = 自己的 200，钮紧跟在它下面 12（放得下就不进 ScrollView、居中）
        let box = PrintedBox()
        let window = try D3bHost.mount(
            PrintedProbe(box: box, receiptHeight: 200).environment(\.stPane, Self.duoCompact),
            size: CGSize(width: 402, height: 678))
        defer { D3bHost.unmount(window) }
        let got = await D3bHost.waitUntil { box.right.width > 0 && box.receipt.height > 0 }
        #expect(got, "没量到两颗钮 / 小票的框")
        try await Task.sleep(for: .milliseconds(300))
        #expect(box.receipt.height == 200)
        #expect(abs(box.left.minY - (box.receipt.maxY + 12)) < 0.5, "钮该紧跟在小票下面 12：小票底 \(box.receipt.maxY)，钮顶 \(box.left.minY)")
        // 整列在格里竖向居中（出票口 12 −4 + 200 + 12 + 40 = 260）
        let top = box.receipt.minY - 8
        let bottom = box.left.maxY
        #expect(abs((top + bottom) / 2 - 678 / 2) < 1, "整列该在 678 高的格里居中：上 \(top) 下 \(bottom)")
    }

    @Test func printedOverlayDoesNotCapTheReceiptOnPhone() async throws {
        let box = PrintedBox()
        let window = try D3bHost.mount(PrintedProbe(box: box, receiptHeight: 1200), size: CGSize(width: 402, height: 874))
        defer { D3bHost.unmount(window) }
        let got = await D3bHost.waitUntil { box.right.width > 0 && box.receipt.height > 0 }
        #expect(got, "没量到两颗钮 / 小票的框")
        try await Task.sleep(for: .milliseconds(300))
        #expect(box.receipt.height == 1200, "手机上小票区的高该 = 小票自己的 1200（不限高）")
        // 手机上整列照旧居中、放不下就溢出：钮跟着被挤到屏外（原来的行为，不是这次引入的）
        #expect(box.left.minY > 874, "手机上这张高小票下面的钮该照旧在窗口外：\(box.left.minY)")
        #expect(box.left.width > 0)
    }

    private func receipt(_ en: Bool, long: Bool) -> some View {
        STReceipt(head: "RECEIPT · 11.24", headR: "No.0412",
                  rows: long ? [] : [STReceiptRowModel(tm: "14:03", n: en ? "Starbucks" : "星巴克", s: en ? "Coffee · afternoon" : "咖啡 · 下午", amount: "32.00")],
                  lines: long ? [("Receipts", "4 · £81.50"), ("Walked", "3.1 km"), ("Went to", "Coffee · Grocery"), ("Late", "0"),
                                 ("Biggest", "Tesco £38.20"), ("Power", "£286 left")] : [],
                  total: ("PAID", "£32.00"), stamp: en ? "LOGGED" : "已 记",
                  meta: [(en ? "Coffee this month £73.80 · 10" : "咖啡铺本月 £73.80 · 10 次", en ? "4th today · £81.50" : "今天第 4 张 · £81.50"),
                         (en ? "Add a note +1 stamp" : "写一句再 +1 章", "")], long: long)
    }

    /// 手机上版式逐点相同：旧 body 和新 body 里小票、左钮、右钮的全局框，每个数差 ≤ `tolerance`。
    /// 允许的差只有 UIScrollView 把里面内容的原点吸到设备像素格上那一点（实测 190.998 高的小票原点 317.501 → 317.667，差 1/6 pt = 半个设备像素），
    /// 所以公差取 0.2；位置和大小差超过它就是版式真变了。
    @Test func printedOverlayLayoutMatchesLegacyOnPhone() async throws {
        let tolerance: CGFloat = 0.2
        for long in [false, true] {
            let old = PrintedBox(), new = PrintedBox()
            func rec(_ box: PrintedBox) -> some View {
                receipt(false, long: long)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { box.receipt = $0 }
            }
            func left(_ box: PrintedBox) -> some View {
                Color.green.frame(height: 44)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { box.left = $0 }
            }
            func right(_ box: PrintedBox) -> some View {
                Color.blue.frame(height: 44)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { box.right = $0 }
            }
            let w1 = try D3bHost.mount(
                LegacyPrintedOverlay(lead: nil, gain: "+1", gain2: nil, confetti: false,
                                     receipt: rec(old), buttons: Group { left(old); right(old) }),
                size: CGSize(width: 402, height: 874))
            try await Task.sleep(for: .milliseconds(500))
            D3bHost.unmount(w1)
            let w2 = try D3bHost.mount(
                STPrintedOverlay(gain: "+1", confetti: false) { rec(new) } buttons: { left(new); right(new) },
                size: CGSize(width: 402, height: 874))
            try await Task.sleep(for: .milliseconds(500))
            D3bHost.unmount(w2)
            #expect(old.receipt.height > 100, "没量到旧的小票（long \(long)）")
            for (name, a, b) in [("小票", old.receipt, new.receipt), ("左钮", old.left, new.left), ("右钮", old.right, new.right)] {
                let d = [abs(a.minX - b.minX), abs(a.minY - b.minY), abs(a.width - b.width), abs(a.height - b.height)]
                if (d.max() ?? 0) > tolerance {
                    Issue.record("手机上 \(name)的框变了（long \(long)）：旧 \(a) 新 \(b)")
                }
            }
        }
    }

    private func printedButtons(_ en: Bool) -> some View {
        Group {
            STButton(en ? "Undo" : "撤销", icon: "undo", style: .paper, small: true, expand: true)
            STButton(en ? "OK" : "好", style: .lime, small: true, expand: true)
        }
    }

    /// 用真窗口取图（ScrollView 才画得出来）；窗口的明暗按 `scheme` 设。
    private func windowPNG<V: View>(_ v: V, scheme: ColorScheme, en: Bool) async throws -> Data? {
        let window = try D3bHost.mount(v.environment(\.stEnglish, en), size: CGSize(width: 402, height: 874))
        defer { D3bHost.unmount(window) }
        window.overrideUserInterfaceStyle = scheme == .dark ? .dark : .light
        try await Task.sleep(for: .milliseconds(500))
        return D3bHost.snapshot(window, scale: window.traitCollection.displayScale)?.pngData()
    }

    /// 两张 PNG 解出来逐像素比：不同的像素个数、最大通道差；尺寸不同 / 解不出来返回 nil。
    private func pixelDiff(_ a: Data, _ b: Data) -> (count: Int, maxDelta: Int)? {
        func rgba(_ data: Data) -> (w: Int, h: Int, bytes: [UInt8])? {
            guard let cg = UIImage(data: data)?.cgImage else { return nil }
            let w = cg.width, h = cg.height
            var bytes = [UInt8](repeating: 0, count: w * h * 4)
            guard let ctx = CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return (w, h, bytes)
        }
        guard let x = rgba(a), let y = rgba(b), x.w == y.w, x.h == y.h else { return nil }
        var count = 0, maxDelta = 0
        for i in stride(from: 0, to: x.bytes.count, by: 4) {
            var d = 0
            for k in 0..<4 { d = max(d, abs(Int(x.bytes[i + k]) - Int(y.bytes[i + k]))) }
            if d > 0 { count += 1; maxDelta = max(maxDelta, d) }
        }
        return (count, maxDelta)
    }

    /// 不相同时把两张图落到 /tmp/d3b-debug/ 方便看（只在失败时写）。
    private func dump(_ name: String, _ a: Data, _ b: Data) {
        let dir = URL(fileURLWithPath: "/tmp/d3b-debug")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? a.write(to: dir.appendingPathComponent("\(name)-legacy.png"))
        try? b.write(to: dir.appendingPathComponent("\(name)-new.png"))
    }

    @Test func printedOverlayMatchesLegacyPixelForPixelOnPhone() async throws {
        defer { ST.languageOverride = nil }
        var seen: [String: Data] = [:]
        for en in [false, true] {
            ST.languageOverride = en
            for scheme in [ColorScheme.dark, .light] {
                for dayClosed in [false, true] {
                    let name = "\(dayClosed ? "dayclosed" : "printed")-\(scheme == .dark ? "dark" : "light")-\(en ? "en" : "zh")"
                    let lead: (String, String)? = dayClosed ? (en ? "CLOSED" : "CLOSED · 收摊", en ? "The street lights up" : "街上的灯亮了") : nil
                    let gain2: String? = dayClosed ? (en ? "5 stamps today" : "今天 5 章") : nil
                    let gain = dayClosed ? (en ? "+1 seal" : "+1 封") : (en ? "+1 stamp" : "+1 章")
                    let old = LegacyPrintedOverlay(lead: lead, gain: gain, gain2: gain2, confetti: true,
                                                   receipt: receipt(en, long: dayClosed), buttons: printedButtons(en))
                    let new = STPrintedOverlay(lead: lead, gain: gain, gain2: gain2, confetti: true) {
                        receipt(en, long: dayClosed)
                    } buttons: {
                        printedButtons(en)
                    }
                    guard let a = try await windowPNG(old, scheme: scheme, en: en),
                          let b = try await windowPNG(new, scheme: scheme, en: en) else {
                        Issue.record("取窗口画面失败：\(name)")
                        continue
                    }
                    #expect(a.count > 5_000, "图太小（像是空图）：\(name)")
                    // 窗口取图自己有最低位的底噪：旧 body 自己连渲几次，也会在两种画面之间来回跳（只差「撤销」钮上十几个像素、通道差 1，
                    // 返工第 1 轮的诊断里 旧 / 新 / 旧 / 新 / 旧 / 旧 六趟，新的两趟分别和旧的两种画面各相同一次）。
                    // 所以这一条允许 ≤ 50 个像素、通道差 ≤ 1；严格逐字节的是下面 ImageRenderer 那条和画廊 sha256。
                    // （包 ScrollView 的版本差的是 1.4–2 万像素、通道差到 245，这条照样抓得到。）
                    let diff = pixelDiff(a, b)
                    let close = a == b || (diff.map { $0.count <= 50 && $0.maxDelta <= 1 } ?? false)
                    if !close { dump(name, a, b) }
                    #expect(close, "旧的 STPrintedOverlay 和新的在手机上的窗口画面差太多：\(name) \(String(describing: diff))")
                    seen[name] = a
                }
            }
        }
        #expect(seen.count == 8)
        #expect(Set(seen.values).count == 8, "8 组图不该有相同的：取到的可能不是真画面")
    }

    /// ImageRenderer 版的逐字节对拍：手机支没有 ScrollView，ImageRenderer 能画出小票。
    private func rendererPNG<V: View>(_ v: V, en: Bool, scheme: ColorScheme) -> Data? {
        let view = v
            .frame(width: 402, height: 874)
            .background(ST.Color.page)
            .environment(\.colorScheme, scheme)
            .environment(\.stEnglish, en)
        let r = ImageRenderer(content: view)
        r.scale = 2
        return r.uiImage?.pngData()
    }

    @Test func printedOverlayMatchesLegacyViaImageRendererOnPhone() {
        defer { ST.languageOverride = nil }
        var seen: [String: Data] = [:]
        for en in [false, true] {
            ST.languageOverride = en
            for scheme in [ColorScheme.dark, .light] {
                for dayClosed in [false, true] {
                    let name = "\(dayClosed ? "dayclosed" : "printed")-\(scheme == .dark ? "dark" : "light")-\(en ? "en" : "zh")"
                    let lead: (String, String)? = dayClosed ? (en ? "CLOSED" : "CLOSED · 收摊", en ? "The street lights up" : "街上的灯亮了") : nil
                    let gain2: String? = dayClosed ? (en ? "5 stamps today" : "今天 5 章") : nil
                    let gain = dayClosed ? (en ? "+1 seal" : "+1 封") : (en ? "+1 stamp" : "+1 章")
                    let old = LegacyPrintedOverlay(lead: lead, gain: gain, gain2: gain2, confetti: true,
                                                   receipt: receipt(en, long: dayClosed), buttons: printedButtons(en))
                    let new = STPrintedOverlay(lead: lead, gain: gain, gain2: gain2, confetti: true) {
                        receipt(en, long: dayClosed)
                    } buttons: {
                        printedButtons(en)
                    }
                    guard let a = rendererPNG(old, en: en, scheme: scheme), let b = rendererPNG(new, en: en, scheme: scheme) else {
                        Issue.record("渲染失败：\(name)")
                        continue
                    }
                    #expect(a.count > 5_000, "图太小（像是空图）：\(name)")
                    // 图里真有小票：小票纸面左边一点点 (38, 400)（scale 2 ⇒ 像素 76, 800）该是浅色的纸，不是暗幕
                    if let img = UIImage(data: a), let p = D3bHost.pixel(img, x: 38 * 2, y: 400 * 2) {
                        #expect(p.r > 200 && p.g > 200 && p.b > 190, "(38, 400) 该是小票的纸面，量到 \(p)：\(name)")
                    } else {
                        Issue.record("取不到像素：\(name)")
                    }
                    #expect(a == b, "旧的 STPrintedOverlay 和新的在手机上的 ImageRenderer 画面不逐字节相同：\(name)")
                    seen[name] = a
                }
            }
        }
        #expect(seen.count == 8)
        #expect(Set(seen.values).count == 8, "8 组图不该有相同的：渲出来的可能不是真画面")
    }
}
