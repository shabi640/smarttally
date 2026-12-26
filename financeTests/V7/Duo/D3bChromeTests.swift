//
//  D3bChromeTests.swift
//  financeTests · 小屏兼容档 开关进主线 ③（从折叠屏支线 D3b 的同名文件搬来）；折叠屏第 ③ 轮补回往条上发方钮、方钮 / 竖栏的手机逐字节那一半
//  页眉 / 方钮 / 页边距 / 竖栏顶底 / 掌柜条 / 底钮 / 引导条 读 `\.stPane`。
//
//  ① `STPaneMetrics` 新字段与新规则：`dockBottom`、`guideTop`、竖条在 leading（分屏左）。期望值按 kit.css 行号手算，不调工厂自己的公式。（支线原样）
//  ② 往条上发了什么（契约 §6.2）：`STBackHeader`（宽 / 窄两支）/ `STChannelHeader` 里的方钮、不在页眉里的 `STSquareButton`。
//     收法照 D3aRailTests：`overlayPreferenceValue(STRailToolsKey.self)` 把这一轮收到的写进一个 class 盒子。
//  ③ 手机上逐字节相同：把**改之前**的那段 body 原样抄进来当 `Legacy…`（页眉 / 掌柜条 / 底钮 / 引导条 / 页边距从 `c39596d0` 的主线重抄，不是支线 11-17 的旧样子；
//     `LegacySquareButton` / `LegacySpine` 抄自 `ba9e0fb0` 的主线 body，和分叉点 `1b0c89ea` 的一样：这两个部件从分叉点起主线没改过），
//     和改后的组件在默认环境下各渲一张（scale 2，夜街 / 白天 × 中 / 英，语言用 `ST.languageOverride` + `\.stEnglish` 两边一起切），逐字节比 PNG。
//     `STBackHeader` 现在分宽 / 窄两支（`stNarrow`）：宽那一支抄 `STBackHeaderWide`，窄那一支连排版 `STBackHeaderLayout` 一起抄成 `LegacyBackHeaderLayout`。
//     ⚠️ 带 `ScrollView` 的 `STPage` 不在这里比（`ImageRenderer` 画不出 `ScrollView` 里的东西，两边都是空的也会「相同」）：
//        页边距这一半用 `stPagePadding(full:)` 套一块定高色块来比。
//  ④ 读表：页眉高 58 / 112、掌柜条高 54 / 58、foot 高 92 且右边不让竖栏、底钮四边、页边距、引导条离顶、竖栏在 strip 格里画不画、页眉 / 频道页眉右边的方钮在条旁边透明；
//     另加一条主线自己的：SE 那一份（`STPhoneTier.metrics`，顶上收 34）读下去，页眉整张图 = 手机那一张往上挪 34（总开关关着，这一批手机上读不到它，只证明部件读对了表）。
//
//  折叠屏支线 `1.1-wip/duo`（`5612c654`）上这个文件有 37 条，主线同名 19 条留主线的；支线独有的 18 条里补回 17 条，
//  有一条没有搬：`backHeaderMatchesLegacyOnPhone`（支线的单支页眉对改前）：主线页眉分宽 / 窄两支以后，
//  `backHeaderWideMatchesLegacyOnPhone` / `backHeaderWideTightEnglishTitleMatchesLegacyOnPhone` / `backHeaderNarrowMatchesLegacyOnPhone` 三条已经取代它（抄的是 `c39596d0` 的主线 body）。
//  贴条 / 方钮搬走那些（②、④ 里的「透明」几条）不要「改前」副本：它们断言的是 Duo 上发了什么、藏没藏，手机不变由 ③ 里宽 / 窄页眉、频道页眉的逐字节对拍兜着。
//

import Testing
import Foundation
import SwiftUI
import UIKit
@testable import finance

/// 接「条」那一头收到的工具（`overlayPreferenceValue` 里写进来）。
@MainActor
private final class ChromeToolBox {
    var tools: [STRailTool] = []
    func capture(_ t: [STRailTool]) { tools = t }
}

@MainActor
private final class ChromeCounter {
    var n = 0
}

// MARK: - Legacy：改之前的 body（原样抄自 `c39596d0`；只把类型改名、把私有小件换成这里能用的写法）

/// `STBackHeader` 宽那一支（改前）：`STBackHeaderWide` 的 body + 返回钮 + 标题字（`titleType`），数全是写死的 52 / 60 / 74 / 23。
private struct LegacyBackHeader: View {
    let back: String
    let title: String
    var tool: String?
    var toolLabel: String?
    var spine: Bool = false
    var tightEnglishTitle: Bool = false

    @Environment(\.stEnglish) private var en

    var body: some View {
        HStack(spacing: 0) {
            Button(action: {}) {
                HStack(spacing: 2) {
                    STIcon("chevL", size: 20)
                    Text(verbatim: back)
                        .stType(.sans(.black, 15, lh: 1, em: en ? 0.04 : 0.08))
                        .fixedSize()
                }
                .foregroundStyle(ST.Color.ink)
                .stTouchTarget()
            }
            .buttonStyle(STPressStyle())
            Spacer(minLength: 0)
            if let tool {
                STSquareButton(icon: tool, label: toolLabel, action: {})
            }
        }
        .frame(height: 52)
        .padding(.top, 60)
        .overlay(alignment: .top) {
            LegacyBackHeaderTitle(title: title, tight: tightEnglishTitle, en: en)
                .offset(x: spine ? 23 : 0, y: 74)
                .allowsHitTesting(false)
        }
    }
}

private struct LegacyBackHeaderTitle: View {
    let title: String
    let tight: Bool
    let en: Bool

    var body: some View {
        Text(verbatim: title)
            .stType((en && tight) ? .sans(.black, 16, lh: 1, em: 0.02) : .sans(.black, 17, lh: 1, em: en ? 0.06 : 0.12))
            .foregroundStyle(ST.Color.ink)
            .lineLimit(1)
            .fixedSize()
    }
}

/// `STBackHeader` 窄那一支（改前）：`STBackHeaderNarrow` + 排版 `LegacyBackHeaderLayout`（数是三个 static let 60 / 52 / 74、竖栏 23）。
private struct LegacyBackHeaderNarrow: View {
    let back: String
    let title: String
    var tool: String?
    var toolLabel: String?
    var spine: Bool = false
    var tightEnglishTitle: Bool = false

    @Environment(\.stEnglish) private var en

    var body: some View {
        LegacyBackHeaderLayout(hasTool: tool != nil, spineOffset: spine ? 23 : 0) {
            Button(action: {}) {
                HStack(spacing: 2) {
                    STIcon("chevL", size: 20)
                    Text(verbatim: back)
                        .stType(.sans(.black, 15, lh: 1, em: en ? 0.04 : 0.08))
                        .fixedSize()
                }
                .foregroundStyle(ST.Color.ink)
                .stTouchTarget()
            }
            .buttonStyle(STPressStyle())
            if let tool {
                STSquareButton(icon: tool, label: toolLabel, action: {})
            }
            LegacyBackHeaderTitle(title: title, tight: tightEnglishTitle, en: en)
                .allowsHitTesting(false)
        }
    }
}

/// `STBackHeaderLayout`（改前，抄自 `c39596d0`）：三个数是 static let，`fit` 原样。
private struct LegacyBackHeaderLayout: Layout {
    var hasTool: Bool
    var spineOffset: CGFloat

    static let topPadding: CGFloat = 60
    static let rowHeight: CGFloat = 52
    static let titleTop: CGFloat = 74
    static let minGap: CGFloat = 8
    static let secondLineGap: CGFloat = 8

    struct Fit: Equatable {
        var shift: CGFloat
        var dropsToSecondLine: Bool
    }

    static func fit(width: CGFloat, backWidth: CGFloat, titleWidth: CGFloat, toolWidth: CGFloat, spineOffset: CGFloat,
                    minGap: CGFloat = LegacyBackHeaderLayout.minGap) -> Fit {
        guard titleWidth <= width else { return Fit(shift: 0, dropsToSecondLine: false) }
        let natural = (width - titleWidth) / 2 + spineOffset
        let lowest = backWidth + minGap
        let highest = (toolWidth > 0 ? width - toolWidth - minGap : width) - titleWidth
        if lowest > highest + STFold.tolerance { return Fit(shift: 0, dropsToSecondLine: true) }
        if natural < lowest - STFold.tolerance { return Fit(shift: lowest - natural, dropsToSecondLine: false) }
        if natural > highest + STFold.tolerance { return Fit(shift: highest - natural, dropsToSecondLine: false) }
        return Fit(shift: 0, dropsToSecondLine: false)
    }

    private struct Sizes {
        var back: CGSize
        var tool: CGSize
        var title: CGSize
    }

    private func sizes(_ subviews: Subviews) -> Sizes? {
        guard subviews.count >= (hasTool ? 3 : 2) else { return nil }
        return Sizes(back: subviews[0].sizeThatFits(.unspecified),
                     tool: hasTool ? subviews[1].sizeThatFits(.unspecified) : .zero,
                     title: subviews[subviews.count - 1].sizeThatFits(.unspecified))
    }

    private func fit(_ s: Sizes, width: CGFloat) -> Fit {
        Self.fit(width: width, backWidth: s.back.width, titleWidth: s.title.width, toolWidth: s.tool.width, spineOffset: spineOffset)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let s = sizes(subviews) else { return .zero }
        var height = Self.topPadding + Self.rowHeight
        guard let w = proposal.width, w.isFinite else { return CGSize(width: s.back.width + s.tool.width, height: height) }
        if fit(s, width: w).dropsToSecondLine { height += Self.secondLineGap + s.title.height }
        return CGSize(width: w, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let s = sizes(subviews) else { return }
        let rowTop = bounds.minY + Self.topPadding
        subviews[0].place(at: CGPoint(x: bounds.minX, y: rowTop + (Self.rowHeight - s.back.height) / 2), anchor: .topLeading, proposal: .unspecified)
        if hasTool {
            subviews[1].place(at: CGPoint(x: bounds.maxX - s.tool.width, y: rowTop + (Self.rowHeight - s.tool.height) / 2), anchor: .topLeading, proposal: .unspecified)
        }
        let f = fit(s, width: bounds.width)
        let title = subviews[subviews.count - 1]
        if f.dropsToSecondLine {
            title.place(at: CGPoint(x: bounds.minX, y: rowTop + Self.rowHeight + Self.secondLineGap), anchor: .topLeading, proposal: .unspecified)
        } else {
            title.place(at: CGPoint(x: bounds.minX + (bounds.width - s.title.width) / 2 + spineOffset + f.shift, y: bounds.minY + Self.titleTop),
                        anchor: .topLeading, proposal: .unspecified)
        }
    }
}

/// `STChannelHeader`（改前，抄自 `c39596d0`）：副标题走 `STChannelHeaderSub`、窄屏带 `narrowestLeft`；页眉顶写死 60。
private struct LegacyChannelHeader<Right: View>: View {
    let no: String
    let title: String
    var sub: String?
    var gutter: CGFloat = ST.M.pageTrailingWithSpine - ST.M.spineWidth
    var right: Right

    @Environment(\.stEnglish) private var en
    @Environment(\.stNarrow) private var narrow

    var body: some View {
        STChannelHeaderRow(gap: 10, gutter: gutter, narrowestLeft: narrow ? STChannelHeader<EmptyView>.narrowestLeft(no: no, title: title, sub: sub, english: en) : nil) {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: "CH·\(no)")
                    .stType(.mono(11, lh: 1, em: 0.28))
                    .foregroundStyle(ST.Color.limeText)
                    .fixedSize()
                    .padding(.bottom, 8)
                Text(verbatim: title)
                    .stType(.sans(.black, en ? 34 : 38, lh: 1, em: -0.01))
                    .foregroundStyle(ST.Color.ink)
                    .lineLimit(1)
                    .fixedSize()
                if let sub {
                    STChannelHeaderSub(sub: sub, english: en)
                        .padding(.top, 7)
                }
            }
            right
                .fixedSize()
                .padding(.bottom, 2)
        }
        .padding(.top, 60)
    }
}

/// `STKeeperBar`（改前，抄自 `c39596d0`）。⚠️ 只抄了「不可编辑」那一支（`isEditable == false`：`ImageRenderer` 画不出 TextField）；
/// 有字 / 占位、听写中 / 没听写、掌柜在想 / 不在想、降级那一句（折行 + 警告档）、窄屏灰字折两行（T2）都在比。`.frame(height:)` 写死 `ST.M.keeperBarHeight`。
private struct LegacyKeeperBar: View {
    var text: String
    var placeholder: String
    var isListening: Bool = false
    var isBusy: Bool = false
    var placeholderWraps: Bool = false
    var isWarning: Bool = false

    @Environment(\.stEnglish) private var en
    @Environment(\.stNarrow) private var narrow

    var body: some View {
        HStack(spacing: 0) {
            Text(verbatim: en ? "K" : "掌")
                .stType(.display(20, lh: 1, em: 0.05))
                .foregroundStyle(ST.Color.lime)
                .frame(width: 50)
                .frame(maxHeight: .infinity)
                .background(ST.Color.black)
            middle
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .clipped()
            Button(action: {}) {
                STIcon("mic", size: 18)
                    .foregroundStyle(isListening ? ST.Color.orange : ST.Color.hex(0x777777))
                    .frame(width: 38)
                    .frame(maxHeight: .infinity)
                    .padding(.leading, 6)
                    .contentShape(Rectangle())
                    .padding(.leading, -6)
            }
            .buttonStyle(STPressStyle())
            .accessibilityLabel(Text(verbatim: ST.t(isListening ? "停止听写" : "听写", isListening ? "Stop dictation" : "Dictate", en)))
            goCell
        }
        .padding(3)
        .frame(height: ST.M.keeperBarHeight)
        .background(ST.Color.white)
        .stBorder(3, ST.Color.black)
        .stHardShadow(STKeeperBar.shadowColor(isBusy: isBusy, isWarning: isWarning), 5)
    }

    @ViewBuilder private var goCell: some View {
        if isBusy {
            Button(action: {}) {
                Rectangle()
                    .fill(ST.Color.lime)
                    .frame(width: 14, height: 14)
                    .frame(width: 47)
                    .frame(maxHeight: .infinity)
                    .padding(.leading, 3)
                    .background(ST.Color.black)
                    .contentShape(Rectangle())
            }
            .buttonStyle(STPressStyle())
            .accessibilityLabel(Text(verbatim: ST.t("停下", "Stop", en)))
        } else {
            Button(action: {}) {
                STIcon("send", size: 20, strokeWidth: 2.6)
                    .foregroundStyle(ST.Color.black)
                    .frame(width: 47)
                    .frame(maxHeight: .infinity)
                    .background(ST.Color.lime)
                    .padding(.leading, 3)
                    .background(ST.Color.black)
                    .contentShape(Rectangle())
            }
            .buttonStyle(STPressStyle())
            .accessibilityLabel(Text(verbatim: ST.t("发给掌柜", "Send to the Keeper", en)))
        }
    }

    @ViewBuilder private var middle: some View {
        let txt = STType.sans(.bold, 15, lh: 1.3)
        if text.isEmpty {
            placeholderText
        } else {
            STKeeperTyped(text: text, type: txt, cursor: true)
        }
    }

    @ViewBuilder private var placeholderText: some View {
        if narrow, !placeholderWraps, let tail = STKeeperHint.tail(of: placeholder) {
            STKeeperHint(text: placeholder, tail: tail)
                .foregroundStyle(isWarning ? ST.Color.black : ST.Color.hex(0x666666))
                .padding(.horizontal, 12)
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                .clipped()
        } else {
            placeholderLine
        }
    }

    private var placeholderLine: some View {
        Text(verbatim: placeholder)
            .stType(.mono(12, lh: 1.3))
            .foregroundStyle(isWarning ? ST.Color.black : ST.Color.hex(0x666666))
            .lineLimit(placeholderWraps ? 3 : nil)
            .fixedSize(horizontal: !placeholderWraps, vertical: false)
            .padding(.horizontal, 12)
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .clipped()
    }
}

/// `STKeeperFoot`（改前，抄自 `c39596d0`）：高 104、右边让竖栏 46，都是写死的。
private struct LegacyKeeperFoot: View {
    var body: some View {
        ST.Color.page
            .frame(height: ST.M.footHeight)
            .padding(.trailing, ST.M.spineWidth)
    }
}

/// `STDock`（改前，抄自 `c39596d0`）：左右 16、离底 30，写死。
private struct LegacyDock<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
    }
}

/// `STGuideBar`（改前，抄自 `c39596d0`）。离顶 64 靠 `stDefaultMargin`，只有 `STFlow` 读 ⇒ 比的时候放进 `STFlow`。
private struct LegacyGuideBar: View {
    var step: Int
    var total: Int
    var title: String

    @Environment(\.stEnglish) private var en

    var body: some View {
        let mono = STType.mono(10, bold: true, lh: 1, em: 0.18)
        HStack(alignment: .center, spacing: 8) {
            Text(verbatim: "GUIDE · \(step) / \(total)")
                .stType(mono)
                .foregroundStyle(ST.Color.black)
                .lineLimit(1)
                .fixedSize()
                .padding(EdgeInsets(top: 9, leading: 10, bottom: 8, trailing: 10))
                .background(ST.Color.lime)
                .stBorder(2, ST.Color.black)
            Text(verbatim: title)
                .stType(.sans(.black, 14, lh: 1, em: en ? 0.02 : 0.08))
                .foregroundStyle(ST.Color.ink)
                .stClipLine()
            Button(action: {}) {
                Text(verbatim: en ? "skip" : "跳过")
                    .stType(mono)
                    .foregroundStyle(ST.Color.ink2)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(EdgeInsets(top: 9, leading: 10, bottom: 8, trailing: 10))
                    .background(ST.Color.panel)
                    .stBorder(2, ST.Color.line)
                    .stTouchTarget()
            }
            .buttonStyle(STPressStyle())
        }
        .frame(maxWidth: .infinity)
        .stDefaultMargin(top: 64)
    }
}

/// `stPagePadding(full:)`（改前，抄自 `c39596d0`）：左 16、右 62 / 16，写死（`ST.M.*`）。
private struct LegacyPagePadding: ViewModifier {
    var full: Bool
    func body(content: Content) -> some View {
        content
            .padding(.leading, ST.M.pageLeading)
            .padding(.trailing, full ? ST.M.pageTrailing : ST.M.pageTrailingWithSpine)
    }
}

/// `STSquareButton`（改前，抄自 `ba9e0fb0`，和分叉点一样）：没有 stPane / stSquareToRail、没有 opacity / hitTesting / accessibilityHidden / stRailTools。
private struct LegacySquareButton: View {
    let icon: String
    var label: String?
    var action: () -> Void = {}

    var body: some View {
        Button(action: action) {
            STIcon(icon, size: 20, strokeWidth: 2.4)
                .foregroundStyle(ST.Color.black)
                .frame(width: 44, height: 44)
                .background(ST.Color.white)
                .stBorder(3, ST.Color.black)
        }
        .buttonStyle(STPressStyle())
        .accessibilityLabel(Text(verbatim: label ?? icon))
    }
}

/// `STSpine`（改前，抄自 `ba9e0fb0`，和分叉点一样）：没有读 `pane.drawsSpine`。
private struct LegacySpine: View {
    var active: STChannel
    @Environment(\.stEnglish) private var en
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let light = scheme == .light
        VStack(spacing: 0) {
            ForEach(Array(STChannel.allCases.enumerated()), id: \.element) { i, ch in
                let on = ch == active
                Button { } label: {
                    VStack(spacing: 8) {
                        STRotated90 {
                            Text(verbatim: "CH·\(ch.number)")
                                .stType(.mono(10, lh: 1, em: 0.1))
                                .fixedSize()
                                .rotationEffect(.degrees(90))
                        }
                        .opacity(on ? 0.75 : 0.55)
                        STVerticalText(ch.title(english: en), .sans(.black, en ? 11 : 14, lh: 1, em: en ? 0.14 : 0.22))
                    }
                    .foregroundStyle(on || light ? ST.Color.black : ST.Color.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(on ? ST.Color.lime : Color.clear)
                    .overlay(alignment: .bottom) {
                        if i < STChannel.allCases.count - 1 {
                            Rectangle().fill(light ? ST.Color.hex(0xD6D4CC) : ST.Color.hex(0x26262B)).frame(height: 2)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(STPressStyle())
            }
        }
        .padding(.leading, light ? 3 : 0)
        .frame(width: ST.M.spineWidth)
        .background(light ? ST.Color.pureWhite : ST.Color.black)
        .overlay(alignment: .leading) {
            if light { Rectangle().fill(ST.Color.black).frame(width: 3) }
        }
    }
}

// MARK: - 渲染小工具

/// 一张渲出来的图的像素（RGBA，自上而下）。
private struct ChromePixels {
    let width: Int
    let height: Int
    let data: [UInt8]

    func at(_ x: Int, _ y: Int) -> (r: Int, g: Int, b: Int, a: Int) {
        let i = (y * width + x) * 4
        return (Int(data[i]), Int(data[i + 1]), Int(data[i + 2]), Int(data[i + 3]))
    }
    /// 系统红（背景用）：R 大、G B 小。
    func isRed(_ x: Int, _ y: Int) -> Bool { let p = at(x, y); return p.r > 200 && p.g < 120 && p.b < 120 && p.a > 200 }
    /// 系统蓝（内容块用）：B 大、R 小。
    func isBlue(_ x: Int, _ y: Int) -> Bool { let p = at(x, y); return p.b > 200 && p.r < 80 && p.a > 200 }
    /// 这一行里蓝色的第一个与最后一个像素的 x（没有 = nil）。
    func blueSpan(row y: Int) -> (first: Int, last: Int)? {
        let xs = (0..<width).filter { isBlue($0, y) }
        guard let f = xs.first, let l = xs.last else { return nil }
        return (f, l)
    }
    /// 第 `from` 行起（含）到 `to` 行（不含）的原始字节。
    func rows(_ from: Int, _ to: Int) -> ArraySlice<UInt8> { data[(from * width * 4)..<(to * width * 4)] }
}

@MainActor
@Suite("D3b · 页眉 / 边距 / 竖栏 / 掌柜条 / 底钮 / 引导条 读表", .serialized, .v7Serial)
struct D3bChromeTests {

    // MARK: 固定的几种格子

    private static let trailingRail = STRailSpec(edge: .trailing, width: 84, toolsTop: 188)
    private static let leadingRail = STRailSpec(edge: .leading, width: 84, toolsTop: 124)

    /// 外屏一格：贴着右边那条、顶上没有横状态栏。
    private var onRail: STPaneMetrics { .duo(kind: .main, topBar: 0, rail: Self.trailingRail, compactHeight: true) }
    /// 内屏横着的掌柜格：没有条。
    private var keeperPane: STPaneMetrics { .duo(kind: .keeper, topBar: 0, rail: nil, compactHeight: true) }
    /// 内屏竖着的上格：顶上有横状态栏（实测 82），自己画竖栏。
    private var topPane: STPaneMetrics { .duo(kind: .main, topBar: 82, rail: nil, compactHeight: true) }
    /// 分屏左：竖条在 leading。
    private var leadPane: STPaneMetrics { .duo(kind: .main, topBar: 0, rail: Self.leadingRail, compactHeight: true) }
    /// SE 那一份（窗口高 667、上安全区 20、下安全区 0：G1 顶上收 34 + G2 底下收 16 + G3 矮屏）；总开关关着、手机上读不到，这里直接调纯函数。
    private var sePane: STPaneMetrics { STPhoneTier.metrics(windowHeight: 667, safeTop: 20, safeBottom: 0) }

    // MARK: ① STPaneMetrics 新字段与新规则

    @Test func defaultsDockBottomAndGuideTop() {
        let m = STPaneMetrics()
        #expect(m.dockBottom == 30)                      // kit.css 225
        #expect(m.guideTop == 64)                        // kit.css 586
        #expect(STPaneMetrics.phone.dockBottom == 30)
        #expect(STPaneMetrics.phone.guideTop == 64)
        #expect(EnvironmentValues().stPane.dockBottom == 30)
        #expect(EnvironmentValues().stPane.guideTop == 64)
    }

    @Test func outerScreenDockGuideAndPageMargins() {
        let m = onRail
        #expect(m.dockBottom == 24)                      // kit.css 1180
        #expect(m.guideTop == 20)                        // kit.css 1326
        #expect(m.pageLeading == 16)
        #expect(m.pageTrailing == 12)
        #expect(m.pageTrailingWithSpine == 12)
    }

    @Test func innerLandscapeKeeperPaneDockAndGuide() {
        let m = keeperPane
        #expect(m.dockBottom == 24)
        #expect(m.guideTop == 20)
        #expect(m.pageTrailing == 16)                    // kit.css 1172
    }

    /// 内屏竖着的上格：引导条离顶 = 手机的值 − 54 + 82 = 92（同页眉那几样）。
    @Test func innerPortraitTopGuide() {
        let m = topPane
        #expect(m.guideTop == 92)                        // 64 − 54 + 82
        #expect(m.dockBottom == 24)
        #expect(m.pageTrailingWithSpine == 62)
        #expect(m.drawsSpine == true)
    }

    /// 竖条在 leading（分屏左，kit.css 1261 / 1262）：页边 12 / 16，带竖栏的右边距跟着等于页右，掌柜条左 12 右 14。
    @Test func leadingRailPageMarginsAndKeeperBar() {
        let m = leadPane
        #expect(m.kind == .main)
        #expect(m.rail == Self.leadingRail)
        #expect(m.pageLeading == 12)
        #expect(m.pageTrailing == 16)
        #expect(m.pageTrailingWithSpine == 16)
        #expect(m.keeperBar == STKeeperBarSpec(height: 54, bottom: 24, leading: 12, trailing: 14))
        #expect(m.drawsSpine == false)
        // 其余照贴着条的格
        #expect(m.backTitleTop == 20)
        #expect(m.dockBottom == 24)
        #expect(m.guideTop == 20)
        #expect(m.footHeight == 92)
    }

    /// trailing 条的页边与掌柜条规则一字不变（D3aPaneMetricsTests 也在钉）。
    @Test func trailingRailRulesUnchanged() {
        let m = onRail
        #expect(m.keeperBar == STKeeperBarSpec(height: 54, bottom: 24, leading: 14, trailing: 12))
        #expect(m.pageLeading == 16)
    }

    // MARK: ② 往条上发了什么

    /// 渲一次，把 `overlayPreferenceValue` 收到的工具返回。
    private func emitted<V: View>(from view: V, width: CGFloat = 370) -> [STRailTool] {
        let box = ChromeToolBox()
        let host = view
            .frame(width: width)
            .overlayPreferenceValue(STRailToolsKey.self) { tools in
                let _ = box.capture(tools)
                Color.clear
            }
        let r = ImageRenderer(content: host)
        r.scale = 1
        _ = r.uiImage
        return box.tools
    }

    /// 带着回调的返回页眉（宽 / 窄两支都发同样的工具，所以下面几条都两支各跑一遍）。
    private func railBackHeader(tool: String? = "more", narrow: Bool = false,
                                onBack: @escaping () -> Void = {}, onTool: @escaping () -> Void = {}) -> some View {
        STBackHeader(back: "街区", title: "小票", tool: tool, toolLabel: tool == nil ? nil : "更多", onBack: onBack, onTool: onTool)
            .environment(\.stNarrow, narrow)
    }

    @Test func backHeaderEmitsNothingOnPhone() {
        for narrow in [false, true] {
            #expect(emitted(from: railBackHeader(narrow: narrow)).isEmpty, "narrow=\(narrow)")
            #expect(emitted(from: railBackHeader(tool: nil, narrow: narrow)).isEmpty, "narrow=\(narrow)")
        }
    }

    @Test func backHeaderEmitsBackAndToolOnRail() {
        for narrow in [false, true] {
            let counter = ChromeCounter()
            let toolCounter = ChromeCounter()
            let got = emitted(from: railBackHeader(narrow: narrow, onBack: { counter.n += 1 }, onTool: { toolCounter.n += 1 })
                .environment(\.stPane, onRail)).stRailOrdered
            #expect(got.count == 2, "narrow=\(narrow)")
            guard got.count == 2 else { continue }
            #expect(got[0].id == "back")
            #expect(got[0].icon == "chevL")
            #expect(got[0].label == "街区")
            #expect(got[0].role == .back)
            #expect(got[1].id == "more")
            #expect(got[1].icon == "more")
            #expect(got[1].label == "更多")
            #expect(got[1].role == .action)
            // 发出去的 action 就是传进来的那两个
            got[0].action()
            #expect(counter.n == 1)
            #expect(toolCounter.n == 0)
            got[1].action()
            #expect(toolCounter.n == 1)
        }
    }

    @Test func backHeaderWithoutToolEmitsOnlyBackOnRail() {
        for narrow in [false, true] {
            let got = emitted(from: railBackHeader(tool: nil, narrow: narrow).environment(\.stPane, onRail))
            #expect(got.map(\.id) == ["back"], "narrow=\(narrow)")
            #expect(got.first?.role == .back, "narrow=\(narrow)")
        }
    }

    /// 分屏左（条在 leading）也算贴着条：`rail != nil`。
    @Test func backHeaderEmitsOnLeadingRailToo() {
        for narrow in [false, true] {
            let got = emitted(from: railBackHeader(narrow: narrow).environment(\.stPane, leadPane)).stRailOrdered
            #expect(got.map(\.id) == ["back", "more"], "narrow=\(narrow)")
        }
    }

    @Test func backHeaderEmitsNothingInKeeperPane() {
        for narrow in [false, true] {
            #expect(emitted(from: railBackHeader(narrow: narrow).environment(\.stPane, keeperPane)).isEmpty, "narrow=\(narrow)")
            #expect(emitted(from: railBackHeader(narrow: narrow).environment(\.stPane, topPane)).isEmpty, "narrow=\(narrow)")
        }
    }

    private func channelRight() -> some View {
        HStack(spacing: 6) {
            STSquareButton(icon: "list", label: "回执")
            STSquareButton(icon: "gear", label: "设置")
        }
    }

    private func channelHeader() -> some View {
        STChannelHeader(no: "04", title: "掌柜", sub: "11.24 TUE") { channelRight() }
    }

    @Test func channelHeaderEmitsNothingOnPhone() {
        #expect(emitted(from: channelHeader()).isEmpty)
    }

    @Test func channelHeaderEmitsRightButtonsOnRail() {
        let got = emitted(from: channelHeader().environment(\.stPane, onRail))
        #expect(got.count == 2)
        guard got.count == 2 else { return }
        #expect(got[0].id == "list")
        #expect(got[0].icon == "list")
        #expect(got[0].label == "回执")
        #expect(got[0].role == .action)
        #expect(got[1].id == "gear")
        #expect(got[1].icon == "gear")
        #expect(got[1].label == "设置")
        #expect(got[1].role == .action)
        // 稳定排序后顺序不变（都是 .action）
        #expect(got.stRailOrdered.map(\.id) == ["list", "gear"])
    }

    @Test func channelHeaderEmitsNothingInKeeperPane() {
        #expect(emitted(from: channelHeader().environment(\.stPane, keeperPane)).isEmpty)
    }

    /// 右边是一段字（街区的章数 / 告示的计数那种，不是方钮）：贴着条也不发。
    @Test func channelHeaderWithTextRightEmitsNothingOnRail() {
        let header = STChannelHeader(no: "01", title: "街区", sub: "sub") {
            Text(verbatim: "1,323 章")
        }
        #expect(emitted(from: header.environment(\.stPane, onRail)).isEmpty)
    }

    /// 不在页眉里的 `STSquareButton`（没设 `stSquareToRail`）：贴着条也不发、也不藏。
    @Test func bareSquareButtonEmitsNothingOnRail() {
        let button = STSquareButton(icon: "more", label: "更多")
        #expect(emitted(from: button.environment(\.stPane, onRail)).isEmpty)
        #expect(emitted(from: button.environment(\.stPane, keeperPane)).isEmpty)
    }

    /// 设了 `stSquareToRail` 但在手机 / 没有条的格里：不发。
    @Test func squareToRailNeedsRail() {
        let button = STSquareButton(icon: "more", label: "更多").environment(\.stSquareToRail, true)
        #expect(emitted(from: button).isEmpty)
        #expect(emitted(from: button.environment(\.stPane, keeperPane)).isEmpty)
    }

    /// 没给 label 就拿图标名当读屏名（同钮自己的 accessibilityLabel）；id 取图标名。
    @Test func squareButtonLabelFallsBackToIcon() {
        let counter = ChromeCounter()
        let button = STSquareButton(icon: "export", action: { counter.n += 1 })
            .environment(\.stSquareToRail, true)
            .environment(\.stPane, onRail)
        let got = emitted(from: button)
        #expect(got.count == 1)
        guard let t = got.first else { return }
        #expect(t.id == "export")
        #expect(t.label == "export")
        t.action()
        #expect(counter.n == 1)
    }

    // MARK: ③ 手机上逐像素相同

    private func png<V: View>(_ v: V, width: CGFloat, height: CGFloat? = nil, en: Bool, scheme: ColorScheme)
        -> (data: Data, pixels: CGSize)? {
        let view = v
            .frame(width: width, height: height)
            .background(ST.Color.page)
            .environment(\.colorScheme, scheme)
            .environment(\.stEnglish, en)
        let r = ImageRenderer(content: view)
        r.scale = 2
        guard let img = r.uiImage, let data = img.pngData() else { return nil }
        return (data, CGSize(width: img.size.width * img.scale, height: img.size.height * img.scale))
    }

    /// 夜街 / 白天 × 中 / 英 各渲一张，逐字节比；返回四张里不同的有几种（调用方按需要断言，防「全是同一张空图」）。
    @discardableResult
    private func expectSamePixels<L: View, N: View>(_ what: String, width: CGFloat, height: CGFloat? = nil,
                                                    @ViewBuilder legacy: (Bool) -> L, @ViewBuilder new: (Bool) -> N,
                                                    minPixelHeight: CGFloat = 40) -> Int {
        defer { ST.languageOverride = nil }
        var seen: [String: Data] = [:]
        for en in [false, true] {
            ST.languageOverride = en
            for scheme in [ColorScheme.dark, .light] {
                let name = "\(what) \(scheme == .dark ? "dark" : "light")-\(en ? "en" : "zh")"
                guard let a = png(legacy(en), width: width, height: height, en: en, scheme: scheme),
                      let b = png(new(en), width: width, height: height, en: en, scheme: scheme) else {
                    Issue.record("渲染失败：\(name)")
                    continue
                }
                #expect(a.pixels.width == width * 2, "宽不对：\(name)")
                #expect(a.pixels.height >= minPixelHeight, "高度不对（像是空图）：\(name)")
                #expect(a.pixels == b.pixels, "尺寸不同：\(name)")
                #expect(a.data == b.data, "改前和改后在手机上的 PNG 不逐字节相同：\(name)")
                seen[name] = a.data
            }
        }
        #expect(seen.count == 4)
        return Set(seen.values).count
    }

    @Test func squareButtonMatchesLegacyOnPhone() {
        let varied = expectSamePixels("STSquareButton", width: 44, legacy: { _ in LegacySquareButton(icon: "more", label: "更多") },
                                      new: { _ in STSquareButton(icon: "more", label: "更多") }, minPixelHeight: 88)
        #expect(varied >= 1)
    }

    /// 返回页眉宽那一支（`stNarrow` = false，402 及更宽）：有 / 没有 tool × spine true / false，四种各比夜街 / 白天 × 中 / 英。
    @Test func backHeaderWideMatchesLegacyOnPhone() {
        for hasTool in [true, false] {
            for spine in [true, false] {
                let tool: String? = hasTool ? "more" : nil
                let toolLabel: String? = hasTool ? "更多" : nil
                let varied = expectSamePixels("STBackHeader 宽 tool=\(hasTool) spine=\(spine)", width: 370,
                    legacy: { en in LegacyBackHeader(back: en ? "Street" : "街区", title: en ? "Receipts" : "小票",
                                                      tool: tool, toolLabel: toolLabel, spine: spine) },
                    new: { en in STBackHeader(back: en ? "Street" : "街区", title: en ? "Receipts" : "小票",
                                              tool: tool, toolLabel: toolLabel, spine: spine) },
                    minPixelHeight: 224)
                #expect(varied == 4, "四组 PNG 该两两不同（主题 / 语言都会改像素）")
            }
        }
    }

    /// 设置 › 从备份恢复那一页的英文标题（`tightEnglishTitle`，16 号 / .02em）：宽那一支照旧。
    @Test func backHeaderWideTightEnglishTitleMatchesLegacyOnPhone() {
        let varied = expectSamePixels("STBackHeader 宽 tight", width: 370,
            legacy: { en in LegacyBackHeader(back: en ? "Settings" : "设置", title: en ? "Restore from backup" : "从备份恢复",
                                              tool: nil, toolLabel: nil, spine: false, tightEnglishTitle: true) },
            new: { en in STBackHeader(back: en ? "Settings" : "设置", title: en ? "Restore from backup" : "从备份恢复", tightEnglishTitle: true) },
            minPixelHeight: 224)
        #expect(varied == 4)
    }

    /// 返回页眉窄那一支（`stNarrow` = true，窗口宽 < 402）：页眉宽 343（SE）/ 361（393）；
    /// 不挤的（标题居中）、挤得挪的（英文长标题 + 工具钮）、两边都不够掉到第二行的，都和改前（连排版一起抄的 `LegacyBackHeaderLayout`）逐字节相同。
    @Test func backHeaderNarrowMatchesLegacyOnPhone() {
        struct Case { let name: String; let width: CGFloat; let backZh, backEn, titleZh, titleEn: String; let tool: Bool; let spine: Bool; let tight: Bool }
        let cases: [Case] = [
            Case(name: "不挤 有钮", width: 343, backZh: "街区", backEn: "Street", titleZh: "小票", titleEn: "Receipts", tool: true, spine: false, tight: false),
            Case(name: "不挤 无钮 竖栏", width: 361, backZh: "街区", backEn: "Street", titleZh: "小票", titleEn: "Receipts", tool: false, spine: true, tight: false),
            Case(name: "恢复页 英文挪", width: 343, backZh: "设置", backEn: "Settings", titleZh: "从备份恢复", titleEn: "Restore from backup", tool: false, spine: false, tight: true),
            Case(name: "恢复页 英文挪 393", width: 361, backZh: "设置", backEn: "Settings", titleZh: "从备份恢复", titleEn: "Restore from backup", tool: false, spine: false, tight: true),
            Case(name: "长标题 有钮 掉第二行", width: 343, backZh: "设置返回", backEn: "Settings", titleZh: "从备份文件里恢复整个账本", titleEn: "Restore from a backup file", tool: true, spine: false, tight: false),
        ]
        var sawHeights = Set<CGFloat>()
        for c in cases {
            let tool: String? = c.tool ? "more" : nil
            let toolLabel: String? = c.tool ? "更多" : nil
            let varied = expectSamePixels("STBackHeader 窄 \(c.name)", width: c.width,
                legacy: { en in LegacyBackHeaderNarrow(back: en ? c.backEn : c.backZh, title: en ? c.titleEn : c.titleZh,
                                                        tool: tool, toolLabel: toolLabel, spine: c.spine, tightEnglishTitle: c.tight)
                                    .environment(\.stNarrow, true) },
                new: { en in STBackHeader(back: en ? c.backEn : c.backZh, title: en ? c.titleEn : c.titleZh,
                                          tool: tool, toolLabel: toolLabel, spine: c.spine, tightEnglishTitle: c.tight)
                                .environment(\.stNarrow, true) },
                minPixelHeight: 224)
            #expect(varied >= 2, "\(c.name)：夜 / 昼至少两种不同的图")
            if let h = png(STBackHeader(back: c.backEn, title: c.titleEn, tool: tool, toolLabel: toolLabel, spine: c.spine, tightEnglishTitle: c.tight)
                .environment(\.stNarrow, true), width: c.width, en: true, scheme: .light)?.pixels.height { sawHeights.insert(h / 2) }
        }
        #expect(sawHeights.contains(112), "至少有一种排出来是不掉行的 112")
        #expect(sawHeights.contains { $0 > 112 }, "至少有一种排出来掉到第二行（> 112）：不然这条没测到掉行那一支")
    }

    @Test func channelHeaderMatchesLegacyOnPhone() {
        // 右边 = 两颗方钮（掌柜页）
        let a = expectSamePixels("STChannelHeader 方钮", width: 340,
            legacy: { en in LegacyChannelHeader(no: "04", title: en ? "Keeper" : "掌柜", sub: "11.24 TUE · 22:10",
                                                 right: HStack(spacing: 6) {
                                                     STSquareButton(icon: "list", label: "回执")
                                                     STSquareButton(icon: "gear", label: "设置")
                                                 }) },
            new: { en in STChannelHeader(no: "04", title: en ? "Keeper" : "掌柜", sub: "11.24 TUE · 22:10") {
                HStack(spacing: 6) {
                    STSquareButton(icon: "list", label: "回执")
                    STSquareButton(icon: "gear", label: "设置")
                }
            } },
            minPixelHeight: 200)
        #expect(a == 4)
        // 右边 = 一段字（街区的章数；带 sub）
        let b = expectSamePixels("STChannelHeader 章数", width: 340,
            legacy: { en in LegacyChannelHeader(no: "01", title: en ? "Street" : "街区", sub: "11.24 TUE · 22:10 · CLOSING",
                                                 right: Text(verbatim: "1,323").stType(.mono(11, lh: 1, em: 0.1))
                                                     .foregroundStyle(ST.Color.ink)) },
            new: { en in STChannelHeader(no: "01", title: en ? "Street" : "街区", sub: "11.24 TUE · 22:10 · CLOSING") {
                Text(verbatim: "1,323").stType(.mono(11, lh: 1, em: 0.1)).foregroundStyle(ST.Color.ink)
            } },
            minPixelHeight: 200)
        #expect(b == 4)
        // 没有右边、没有 sub（`where Right == EmptyView` 那个 init）
        let c = expectSamePixels("STChannelHeader 无右无副标题", width: 340,
            legacy: { en in LegacyChannelHeader(no: "02", title: en ? "Board" : "告示", sub: nil, right: EmptyView()) },
            new: { en in STChannelHeader(no: "02", title: en ? "Board" : "告示") },
            minPixelHeight: 200)
        #expect(c == 4)
    }

    /// 窄屏（`stNarrow` = true）：副标题折两行 + 退档量法（`narrowestLeft`）那一支也照旧。
    @Test func channelHeaderNarrowMatchesLegacyOnPhone() {
        let varied = expectSamePixels("STChannelHeader 窄 副标题折行", width: 343,
            legacy: { en in LegacyChannelHeader(no: "04", title: en ? "Keeper" : "掌柜",
                                                 sub: en ? "11.24 TUE · 22:10 · closing time tonight" : "11.24 周二 · 22:10 · 今晚收摊时间",
                                                 right: HStack(spacing: 6) {
                                                     STSquareButton(icon: "list", label: "回执")
                                                     STSquareButton(icon: "gear", label: "设置")
                                                 }).environment(\.stNarrow, true) },
            new: { en in STChannelHeader(no: "04", title: en ? "Keeper" : "掌柜",
                                         sub: en ? "11.24 TUE · 22:10 · closing time tonight" : "11.24 周二 · 22:10 · 今晚收摊时间") {
                HStack(spacing: 6) {
                    STSquareButton(icon: "list", label: "回执")
                    STSquareButton(icon: "gear", label: "设置")
                }
            }.environment(\.stNarrow, true) },
            minPixelHeight: 200)
        #expect(varied == 4)
    }

    @Test func spineMatchesLegacyOnPhone() {
        for active in STChannel.allCases {
            let varied = expectSamePixels("STSpine \(active.rawValue)", width: 46, height: 400,
                                          legacy: { _ in LegacySpine(active: active) }, new: { _ in STSpine(active: active) },
                                          minPixelHeight: 800)
            #expect(varied == 4, "四组 PNG 该两两不同（主题 / 语言都会改像素）")
        }
    }

    @Test func keeperBarMatchesLegacyOnPhone() {
        // 占位 / 有字；都不可编辑
        let ph = expectSamePixels("STKeeperBar 占位", width: 374,
            legacy: { en in LegacyKeeperBar(text: "", placeholder: en ? "Tell the Keeper: Starbucks 32" : "告诉掌柜：星巴克 32") },
            new: { en in STKeeperBar(text: .constant(""), placeholder: en ? "Tell the Keeper: Starbucks 32" : "告诉掌柜：星巴克 32",
                                     isEditable: false) },
            minPixelHeight: 100)
        #expect(ph >= 2)
        let typed = expectSamePixels("STKeeperBar 有字", width: 374,
            legacy: { en in LegacyKeeperBar(text: en ? "Coffee 4.5" : "咖啡 4.5", placeholder: "") },
            new: { en in STKeeperBar(text: .constant(en ? "Coffee 4.5" : "咖啡 4.5"), placeholder: "", isEditable: false) },
            minPixelHeight: 100)
        #expect(typed >= 2)
        // 听写中 / 掌柜在想（影子变灰、「停」格）
        let listening = expectSamePixels("STKeeperBar 听写", width: 374,
            legacy: { _ in LegacyKeeperBar(text: "", placeholder: "…", isListening: true) },
            new: { _ in STKeeperBar(text: .constant(""), placeholder: "…", isListening: true, isEditable: false) },
            minPixelHeight: 100)
        #expect(listening >= 1)
        let busy = expectSamePixels("STKeeperBar 在想", width: 374,
            legacy: { _ in LegacyKeeperBar(text: "", placeholder: "…", isBusy: true) },
            new: { _ in STKeeperBar(text: .constant(""), placeholder: "…", isEditable: false, isBusy: true) },
            minPixelHeight: 100)
        #expect(busy >= 1)
        // 降级那一句：折行（最多三行）+ 警告档（黑字、橙影）
        let degraded = expectSamePixels("STKeeperBar 降级", width: 374,
            legacy: { en in LegacyKeeperBar(text: "", placeholder: en ? "The ledger could not be opened. Open Settings to restore from a backup." : "账本没能打开。到设置里从备份恢复。",
                                            placeholderWraps: true, isWarning: true) },
            new: { en in STKeeperBar(text: .constant(""), placeholder: en ? "The ledger could not be opened. Open Settings to restore from a backup." : "账本没能打开。到设置里从备份恢复。",
                                     isEditable: false, placeholderWraps: true, isWarning: true) },
            minPixelHeight: 100)
        #expect(degraded >= 2)
    }

    /// 窄屏（`stNarrow` = true）灰字示例在冒号后面折成两行（T2）：条宽 347（SE 375 − 14 × 2）。
    @Test func keeperBarNarrowMatchesLegacyOnPhone() {
        let varied = expectSamePixels("STKeeperBar 窄 灰字折行", width: 347,
            legacy: { en in LegacyKeeperBar(text: "", placeholder: en ? "Tell the Keeper: Starbucks 32" : "告诉掌柜：星巴克 32").environment(\.stNarrow, true) },
            new: { en in STKeeperBar(text: .constant(""), placeholder: en ? "Tell the Keeper: Starbucks 32" : "告诉掌柜：星巴克 32",
                                     isEditable: false).environment(\.stNarrow, true) },
            minPixelHeight: 100)
        #expect(varied >= 2)
    }

    @Test func keeperFootMatchesLegacyOnPhone() {
        expectSamePixels("STKeeperFoot", width: 370, legacy: { _ in LegacyKeeperFoot() }, new: { _ in STKeeperFoot() },
                         minPixelHeight: 200)
    }

    @Test func dockMatchesLegacyOnPhone() {
        // 里面放一颗真的底钮；STButton 的签名照现有页面的用法
        let varied = expectSamePixels("STDock", width: 370,
            legacy: { en in LegacyDock { Text(verbatim: en ? "Pay" : "付款").stType(.sans(.black, 16, lh: 1, em: 0.1))
                .foregroundStyle(ST.Color.ink).frame(height: 52) } },
            new: { en in STDock { Text(verbatim: en ? "Pay" : "付款").stType(.sans(.black, 16, lh: 1, em: 0.1))
                .foregroundStyle(ST.Color.ink).frame(height: 52) } },
            minPixelHeight: 164)
        #expect(varied == 4)
    }

    @Test func pagePaddingMatchesLegacyOnPhone() {
        for full in [true, false] {
            expectSamePixels("stPagePadding full=\(full)", width: 370,
                legacy: { _ in Color.blue.frame(height: 40).modifier(LegacyPagePadding(full: full)) },
                new: { _ in Color.blue.frame(height: 40).stPagePadding(full: full) },
                minPixelHeight: 80)
        }
    }

    @Test func guideBarMatchesLegacyOnPhone() {
        // 离顶 64 是 stDefaultMargin：放进 STFlow、前面垫一块 20 高的色块才看得出
        let varied = expectSamePixels("STGuideBar", width: 370,
            legacy: { en in STFlow { Color.clear.frame(height: 20)
                LegacyGuideBar(step: 2, total: 4, title: en ? "Open your street" : "开张你的街") } },
            new: { en in STFlow { Color.clear.frame(height: 20)
                STGuideBar(step: 2, total: 4, title: en ? "Open your street" : "开张你的街") } },
            minPixelHeight: 200)
        #expect(varied == 4)
    }

    // MARK: ④ 读表

    private func render<V: View>(_ v: V, width: CGFloat, height: CGFloat? = nil) -> UIImage? {
        let r = ImageRenderer(content: v.frame(width: width, height: height))
        r.scale = 1
        return r.uiImage
    }

    private func pixels<V: View>(of v: V, width: CGFloat, height: CGFloat? = nil, background: Color? = nil) -> ChromePixels? {
        let host = ZStack { if let background { background }; v }.frame(width: width, height: height)
        let r = ImageRenderer(content: host)
        r.scale = 1
        guard let cg = r.uiImage?.cgImage else { return nil }
        let w = cg.width, h = cg.height
        var data = [UInt8](repeating: 0, count: w * h * 4)
        let ok: Bool = data.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return ok ? ChromePixels(width: w, height: h, data: data) : nil
    }

    private func backHeader(tool: String? = "more", spine: Bool = false, narrow: Bool = false) -> some View {
        STBackHeader(back: "街区", title: "小票", tool: tool, toolLabel: tool == nil ? nil : "更多", spine: spine)
            .environment(\.stNarrow, narrow)
    }

    /// 页眉高：手机 112；Duo 贴着条 / 掌柜格 58（kit.css 1174）；内屏竖着的上格 140（112 − 54 + 82）；SE 那一份 78（G1 112 − 34）。宽、窄两支都读同一组数。
    @Test func backHeaderHeight() {
        for narrow in [false, true] {
            let phone = render(backHeader(narrow: narrow), width: 343)?.size.height
            let rail = render(backHeader(narrow: narrow).environment(\.stPane, onRail), width: 343)?.size.height
            let keeper = render(backHeader(narrow: narrow).environment(\.stPane, keeperPane), width: 343)?.size.height
            let top = render(backHeader(narrow: narrow).environment(\.stPane, topPane), width: 343)?.size.height
            let se = render(backHeader(narrow: narrow).environment(\.stPane, sePane), width: 343)?.size.height
            #expect(phone == 112, "narrow=\(narrow)")
            #expect(rail == 58, "narrow=\(narrow)")
            #expect(keeper == 58, "narrow=\(narrow)")
            #expect(top == 140, "narrow=\(narrow)")
            #expect(se == 78, "narrow=\(narrow)")
        }
    }

    /// SE 那一份（G1：页眉顶 60 → 26、一行 52 不变、标题顶 74 → 40）读下去：整张页眉 = 手机那一张往上挪 34 行（逐字节）。宽、窄两支、带 / 不带工具钮、带 / 不带竖栏。
    @Test func backHeaderUnderSEMetricsIsPhoneShiftedUp34() {
        for narrow in [false, true] {
            for tool in ["more", nil] as [String?] {
                for spine in [false, true] {
                    let name = "narrow=\(narrow) tool=\(tool ?? "-") spine=\(spine)"
                    let phone = pixels(of: backHeader(tool: tool, spine: spine, narrow: narrow).environment(\.colorScheme, .light), width: 343)
                    let se = pixels(of: backHeader(tool: tool, spine: spine, narrow: narrow).environment(\.colorScheme, .light).environment(\.stPane, sePane), width: 343)
                    guard let phone, let se else { Issue.record("渲染失败：\(name)"); continue }
                    #expect(phone.height == 112, "\(name)")
                    #expect(se.height == 78, "\(name)")
                    #expect(se.rows(0, 78) == phone.rows(34, 112), "SE 那一份的页眉不是手机那张往上挪 34：\(name)")
                    #expect(se.rows(0, 78) != phone.rows(0, 78), "两张被裁出来的该不一样（不然像是空图）：\(name)")
                }
            }
        }
    }

    /// 频道页眉顶：手机 60；SE 那一份 26（G1）：整张图 = 手机那一张往上挪 34；Duo 一格 22（kit.css 1173）。
    @Test func channelHeaderTopReadsThePane() {
        func header(_ pane: STPaneMetrics?) -> ChromePixels? {
            let h = STChannelHeader(no: "04", title: "掌柜", sub: "11.24 TUE") { STSquareButton(icon: "gear", label: "设置") }.environment(\.colorScheme, .light)
            return pane.map { pixels(of: h.environment(\.stPane, $0), width: 340) } ?? pixels(of: h, width: 340)
        }
        guard let phone = header(nil), let se = header(sePane), let rail = header(onRail) else { Issue.record("渲染失败"); return }
        #expect(se.height == phone.height - 34)
        #expect(se.rows(0, se.height) == phone.rows(34, phone.height), "SE 那一份的频道页眉不是手机那张往上挪 34")
        #expect(rail.height == phone.height - 38)                      // 60 → 22
    }

    @Test func keeperBarHeight() {
        let bar = STKeeperBar(text: .constant(""), placeholder: "…", isEditable: false)
        #expect(render(bar, width: 374)?.size.height == 58)
        #expect(render(bar.environment(\.stPane, keeperPane), width: 374)?.size.height == 54)
        #expect(render(bar.environment(\.stPane, onRail), width: 374)?.size.height == 54)
        #expect(render(bar.environment(\.stPane, sePane), width: 374)?.size.height == 58)       // G2 说掌柜条高不变（58）
    }

    @Test func keeperFootHeight() {
        #expect(render(STKeeperFoot(), width: 370)?.size.height == 104)
        #expect(render(STKeeperFoot().environment(\.stPane, keeperPane), width: 370)?.size.height == 92)
        #expect(render(STKeeperFoot().environment(\.stPane, sePane), width: 370)?.size.height == 88)   // G2：104 − 16
    }

    /// foot 右边让竖栏：手机让 46（最右 46 列是背景色），Duo 的格里不画竖栏 ⇒ 不让（整行都是 foot 的页底色）。
    /// 内屏竖着的上格画竖栏（`drawsSpine`）⇒ 照旧让 46；SE 那一份也画竖栏 ⇒ 让 46。
    @Test func keeperFootRightGap() {
        func rightmostIsBackground(_ pane: STPaneMetrics?) -> Bool? {
            let foot = STKeeperFoot().environment(\.colorScheme, .light)
            let p: ChromePixels?
            if let pane { p = pixels(of: foot.environment(\.stPane, pane), width: 370, background: .red) }
            else { p = pixels(of: foot, width: 370, background: .red) }
            guard let p else { return nil }
            let y = p.height / 2
            // 左边 foot 自己、再往右 46 列是否露出红色背景
            return p.isRed(369, y) && !p.isRed(0, y) && !p.isRed(369 - 46, y)
        }
        #expect(rightmostIsBackground(nil) == true)             // 手机：右边 46 让出来
        #expect(rightmostIsBackground(keeperPane) == false)     // Duo 掌柜格：不让
        #expect(rightmostIsBackground(onRail) == false)         // Duo 贴着条：不让
        #expect(rightmostIsBackground(topPane) == true)         // 内屏竖着的上格：画竖栏，照旧让
        #expect(rightmostIsBackground(sePane) == true)          // SE 那一份：照旧让
    }

    private func dockPixels(_ pane: STPaneMetrics?) -> ChromePixels? {
        let dock = STDock { Color.blue.frame(height: 50) }
        if let pane { return pixels(of: dock.environment(\.stPane, pane), width: 370, background: .red) }
        return pixels(of: dock, width: 370, background: .red)
    }

    /// 底钮：手机 左 16 / 右 16 / 离底 30；外屏一格 16 / 12 / 24（kit.css 1180）；分屏左 12 / 16 / 24（照页边距推，稿图没画）；SE 那一份 16 / 16 / 16（G2：底钮收 16）。
    @Test func dockEdges() {
        func check(_ pane: STPaneMetrics?, leading: Int, trailing: Int, bottom: Int, _ name: String) {
            guard let p = dockPixels(pane), let span = p.blueSpan(row: 25) else { Issue.record("渲染失败：\(name)"); return }
            #expect(span.first == leading, "左边不对：\(name)")
            #expect(span.last == 370 - 1 - trailing, "右边不对：\(name)")
            #expect(p.height == 50 + bottom, "离底不对：\(name)")
        }
        check(nil, leading: 16, trailing: 16, bottom: 30, "手机")
        check(onRail, leading: 16, trailing: 12, bottom: 24, "外屏一格")
        check(keeperPane, leading: 16, trailing: 16, bottom: 24, "掌柜格")
        check(leadPane, leading: 12, trailing: 16, bottom: 24, "分屏左")
        check(sePane, leading: 16, trailing: 16, bottom: 16, "SE 那一份")
    }

    /// 引导条离顶：前面垫 20 高的色块，总高 = 20 + 离顶 + 引导条本身高。手机 64，Duo 20，竖着的上格 92，SE 那一份 30（G1：64 − 34）。
    @Test func guideBarTop() {
        func total(_ pane: STPaneMetrics?) -> CGFloat? {
            let flow = STFlow { Color.clear.frame(height: 20); STGuideBar(step: 1, total: 4, title: "开张你的街") }
            return render(pane.map { AnyView(flow.environment(\.stPane, $0)) } ?? AnyView(flow), width: 370)?.size.height
        }
        guard let phone = total(nil), let rail = total(onRail), let top = total(topPane), let se = total(sePane) else { Issue.record("渲染失败"); return }
        let bar = phone - 20 - 64
        #expect(bar > 20, "引导条本身该有一定高度")
        #expect(rail == 20 + 20 + bar)
        #expect(top == 20 + 92 + bar)
        #expect(se == 20 + 30 + bar)
    }

    /// `stPagePadding(full:)`：手机 根页 16 / 62，子页 16 / 16；Duo 贴着条 16 / 12（根页子页一样）；内屏竖着的上格根页 16 / 62；分屏左 12 / 16；SE 那一份不动边距（16 / 62、16 / 16）。
    @Test func pagePaddingEdges() {
        func check(_ pane: STPaneMetrics?, full: Bool, leading: Int, trailing: Int, _ name: String) {
            let block = Color.blue.frame(height: 40).stPagePadding(full: full)
            let p = pane.map { pixels(of: block.environment(\.stPane, $0), width: 370, background: .red) }
                ?? pixels(of: block, width: 370, background: .red)
            guard let p, let span = p.blueSpan(row: 20) else { Issue.record("渲染失败：\(name)"); return }
            #expect(span.first == leading, "左边不对：\(name)")
            #expect(span.last == 370 - 1 - trailing, "右边不对：\(name)")
        }
        check(nil, full: false, leading: 16, trailing: 62, "手机根页")
        check(nil, full: true, leading: 16, trailing: 16, "手机子页")
        check(onRail, full: false, leading: 16, trailing: 12, "外屏根页")
        check(onRail, full: true, leading: 16, trailing: 12, "外屏子页")
        check(topPane, full: false, leading: 16, trailing: 62, "竖着的上格根页")
        check(topPane, full: true, leading: 16, trailing: 12, "竖着的上格子页")
        check(leadPane, full: false, leading: 12, trailing: 16, "分屏左根页")
        check(leadPane, full: true, leading: 12, trailing: 16, "分屏左子页")
        check(sePane, full: false, leading: 16, trailing: 62, "SE 根页")
        check(sePane, full: true, leading: 16, trailing: 16, "SE 子页")
    }

    /// 竖栏：手机、内屏竖着的上格（自己画）照画；Duo 贴着条 / 掌柜格（不画）透明、不可点（契约 §6.4）。
    @Test func spineDrawnOnlyWhereThePaneDrawsIt() {
        func alpha(_ pane: STPaneMetrics?) -> Int? {
            let spine = STSpine(active: .street)
            let p = pane.map { pixels(of: spine.environment(\.stPane, $0), width: 46, height: 400) }
                ?? pixels(of: spine, width: 46, height: 400)
            return p?.at(40, 395).a                       // 最下面一格靠右的空处：竖栏底色
        }
        #expect(alpha(nil) == 255)
        #expect(alpha(topPane) == 255)
        #expect(alpha(onRail) == 0)
        #expect(alpha(keeperPane) == 0)
        #expect(alpha(leadPane) == 0)
    }

    /// 页眉右边的方钮在贴着条的格里透明（占位还在），手机 / 没条的格里照画。宽、窄两支都一样。
    @Test func headerToolButtonHiddenOnRailOnly() {
        for narrow in [false, true] {
            func alpha(_ pane: STPaneMetrics?) -> Int? {
                let header = backHeader(narrow: narrow)
                let p = pane.map { pixels(of: header.environment(\.stPane, $0), width: 370) }
                    ?? pixels(of: header, width: 370)
                guard let p else { return nil }
                let y = p.height - 24                          // 方钮纵向的中间（手机 112 高、Duo 58 高；钮 44，底下留 6 / 4 ⇒ 取靠下偏中）
                return p.at(370 - 22, y).a
            }
            #expect(alpha(nil) == 255, "narrow=\(narrow)")
            #expect(alpha(onRail) == 0, "narrow=\(narrow)")
            #expect(alpha(leadPane) == 0, "narrow=\(narrow)")
            #expect(alpha(keeperPane) == 255, "narrow=\(narrow)")
        }
    }

    @Test func channelHeaderRightButtonHiddenOnRailOnly() {
        func alpha(_ pane: STPaneMetrics?) -> Int? {
            let header = STChannelHeader(no: "04", title: "掌柜") {
                STSquareButton(icon: "gear", label: "设置")
            }
            let p = pane.map { pixels(of: header.environment(\.stPane, $0), width: 340) }
                ?? pixels(of: header, width: 340)
            guard let p else { return nil }
            return p.at(340 - 22, p.height - 24).a         // 右边那段 = 44 + 底下 2；方钮中心离底 24
        }
        #expect(alpha(nil) == 255)
        #expect(alpha(onRail) == 0)
        #expect(alpha(keeperPane) == 255)
    }

    // MARK: ④′ 真窗口里的 `STPage`：根页底下留的 foot 高（`pane.footHeight + dockReserve`）

    private func spin(_ seconds: TimeInterval, _ host: UIViewController) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            host.view.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
    }

    private func firstScrollView(in view: UIView) -> UIScrollView? {
        if let sv = view as? UIScrollView { return sv }
        for sub in view.subviews { if let sv = firstScrollView(in: sub) { return sv } }
        return nil
    }

    /// `STPage` 放进真窗口（402 × 874），读它里面那个滚动视图的内容高：内容 100 + 底下留的。
    private func pageContentHeight<V: View>(_ root: V) -> CGFloat? {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return nil }
        let w = UIWindow(windowScene: scene)
        w.frame = CGRect(x: 0, y: 0, width: 402, height: 874)
        let host = UIHostingController(rootView: root)
        w.rootViewController = host
        w.isHidden = false
        host.view.frame = w.bounds
        spin(0.4, host)
        let h = firstScrollView(in: host.view)?.contentSize.height
        w.isHidden = true
        return h
    }

    /// 根页底下留 `footHeight`（手机 104；SE 那一份 88；Duo 一格 92）再加去处条的 `dockReserve`；子页（`full`）0。
    @Test func pageBottomRoomReadsFootHeightPlusDockReserve() {
        func height(full: Bool, _ pane: STPaneMetrics?, reserve: CGFloat = 0) -> CGFloat? {
            let page = STPage(full: full) { Color.blue.frame(height: 100) }.environment(\.stDockReserve, reserve)
            return pane.map { pageContentHeight(page.environment(\.stPane, $0)) } ?? pageContentHeight(page)
        }
        let content: CGFloat = 100
        let foot: CGFloat = 104, seFoot: CGFloat = 88, duoFoot: CGFloat = 92, reserve: CGFloat = 36
        #expect(height(full: false, nil) == content + foot)
        #expect(height(full: false, nil, reserve: reserve) == content + foot + reserve)     // 去处条出着：多留它的高 + 8（这里直接给 36）
        #expect(height(full: false, sePane) == content + seFoot)                            // G2：104 − 16
        #expect(height(full: false, sePane, reserve: reserve) == content + seFoot + reserve)
        #expect(height(full: false, keeperPane) == content + duoFoot)
        #expect(height(full: true, nil) == content)
        #expect(height(full: true, sePane) == content)
    }
}
