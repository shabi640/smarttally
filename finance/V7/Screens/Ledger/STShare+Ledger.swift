//
//  STShare+Ledger.swift
//  finance · v7 屏幕组 U4（51 屏「按店占比」：分段高柱 + 按大小排的行，颜色按店固定）
//
//  设计层的 `STSegBar` / `STRanked` / `STShare` 按序号上色（kit.js SHARE_C[i]）—— 第一名永远黑、第二名永远荧光黄。
//  简报要「颜色按店固定：房子 / 订阅黑、吃饭荧光黄、日用橙、其余灰阶」「换月不换色」：点「不算房子订阅」之后吃饭排第一，
//  按序号上色它就变黑了。所以这里照抄那三个组件的版式（kit.css `.share` `.segbar` `.ranked` `.rk`，数字一个没改），
//  只把颜色换成每份自己带的下标（`TrendData.Share.colorIndex` → `ST.Color.shareFill / shareText`）。
//  ⚠️ 建议设计层收编：给 `STSharePart` 加一个可选的 `colorIndex`（nil = 按序号），这个文件就可以删（写进 U4-NOTES ⑤）。
//

import SwiftUI

struct LedgerShareChart: View {
    var shares: [TrendData.Share]
    var currency: String

    @Environment(\.stEnglish) private var en
    @Environment(\.stTight) private var tight

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            segBar
                .frame(maxHeight: .infinity)
            rankedColumn
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
    }

    private static func fill(_ i: Int) -> Color {
        ST.Color.shareFill[min(max(i, 0), ST.Color.shareFill.count - 1)]
    }

    private static func ink(_ i: Int) -> Color {
        ST.Color.shareText[min(max(i, 0), ST.Color.shareText.count - 1)]
    }

    // MARK: 分段高柱（同 STSegBar）

    private var segBar: some View {
        STSegBarLayout(pcts: shares.map { CGFloat(max(0, $0.pct)) }) {
            ForEach(Array(shares.enumerated()), id: \.offset) { i, s in
                segment(s, last: i == shares.count - 1)
            }
        }
        .padding(2)
        .frame(width: 118)
        .stBorder(2, ST.Color.black)
    }

    private func segment(_ s: TrendData.Share, last: Bool) -> some View {
        VStack(spacing: 0) {
            ZStack {
                Self.fill(s.colorIndex)
                if s.pct >= 10 {
                    VStack(spacing: 0) {
                        STRich.plain(s.name)
                            .stType(.sans(.black, 11, lh: 1.2, em: 0.1))
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                        segmentMoney(s)
                    }
                    .foregroundStyle(Self.ink(s.colorIndex))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            if !last {
                ST.Color.white.frame(height: 2)
            }
        }
    }

    /// 方块里名字下面那行「£1,228 · 57%」：位数多放不下（宽二）先去币种符号、再不行就不写这一行（只写名字；方块宽 118 − 边）。读屏念原句。
    @ViewBuilder private func segmentMoney(_ s: TrendData.Share) -> some View {
        let full = "\(LedgerFormat.whole(s.total, currency)) · \(s.pct)%"
        let bare = "\(STDayAmountFit.bare(LedgerFormat.whole(s.total, currency))) · \(s.pct)%"
        ViewThatFits(in: .horizontal) {
            STRich.plain(full).stType(.mono(8, lh: 1.4)).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                .fixedSize(horizontal: true, vertical: false)
            if bare != full {
                STRich.plain(bare).stType(.mono(8, lh: 1.4)).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    .fixedSize(horizontal: true, vertical: false)
                    .accessibilityLabel(Text(verbatim: full))
            }
            Color.clear.frame(width: 0, height: 0).accessibilityLabel(Text(verbatim: full))
        }
    }

    // MARK: 按大小排的行（同 STRanked）

    /// 各写法的金额宽，按这一张卡里**最宽**的那个金额量（宽四：同一张卡同一列要么都带符号要么都不带，几行用同一档；
    /// 原来每行各选各的，日元 SE 英 51 一行去了符号、一行还带着）。alt 0 = 带符号 10 号，alt k = 去符号 `STShareRowFit.sizes[k-1]` 号。
    private var sharedAmountWidths: [CGFloat] {
        let mono = STType.mono(10, lh: 1)
        let moneys = shares.map { LedgerFormat.whole($0.total, currency) }
        guard let widest = moneys.max(by: { STMeasure.width($0, mono) < STMeasure.width($1, mono) }) else { return [] }
        let bare = STDayAmountFit.bare(widest)
        return [STMeasure.width(widest, mono)] + STShareRowFit.sizes.map { STMeasure.width(bare, .mono($0, lh: 1)) }
    }

    /// 右边那一列。`\.stTight` 之外 = 原来的一家一行；320 上整张卡都改成一家两层（分享图另渲、读不到这个值，不变）。
    @ViewBuilder private var rankedColumn: some View {
        if tight { rankedStacked } else { ranked }
    }

    /// 题 619 A · T4：第一层 色块 + 名字（名字拿整行剩下的），第二层缩进 16：小横条 + 金额 + 百分比；两层隔 3、行与行至少 8。
    private var rankedStacked: some View {
        let widths = sharedAmountWidths
        return VStack(spacing: 0) {
            ForEach(Array(shares.enumerated()), id: \.offset) { i, s in
                if i > 0 { Spacer(minLength: 8) }
                LedgerShareStackedRow(share: s, money: LedgerFormat.whole(s.total, currency), sharedWidths: widths,
                                      fill: Self.fill(s.colorIndex))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var ranked: some View {
        let widths = sharedAmountWidths
        return VStack(spacing: 0) {
            ForEach(Array(shares.enumerated()), id: \.offset) { i, s in
                if i > 0 { Spacer(minLength: 4) }
                row(s, sharedWidths: widths)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func row(_ s: TrendData.Share, sharedWidths: [CGFloat]) -> some View {
        let fill = Self.fill(s.colorIndex)
        let mono = STType.mono(10, lh: 1)
        let money = LedgerFormat.whole(s.total, currency)
        let bare = STDayAmountFit.bare(money)
        // 原来的那一行（金额不比 44 宽时原样用它，英镑一个像素不变）；读屏只念下面几块新的
        let legacy = HStack(alignment: .center, spacing: 6) {
            fill.frame(width: 10, height: 10).stBorder(1, ST.Color.black)
            Text(verbatim: s.name)
                .stType(.sans(.bold, 11, lh: 1))
                .stClipLine()
                .frame(width: en ? 74 : 62)
            ST.Color.hex(0xE8E6DF)
                .frame(height: 8)
                .overlay(alignment: .leading) {
                    GeometryReader { g in
                        fill.frame(width: g.size.width * CGFloat(min(max(s.pct, 0), 100)) / 100)
                    }
                }
                .frame(maxWidth: .infinity)
            Text(verbatim: money)
                .stType(mono)
                .lineLimit(1)
                .fixedSize()
                .frame(width: 44, alignment: .trailing)
            Text(verbatim: "\(s.pct)%")
                .stType(mono)
                .foregroundStyle(ST.Color.hex(0x666666))
                .lineLimit(1)
                .fixedSize()
                .frame(width: 26, alignment: .trailing)
        }
        .accessibilityHidden(true)
        return STShareRowLayout(nameWidth: en ? 74 : 62, sharedWidths: sharedWidths) {
            legacy.layoutValue(key: STShareRowSlotKey.self, value: .legacy)
            fill.frame(width: 10, height: 10).stBorder(1, ST.Color.black)
                .layoutValue(key: STShareRowSlotKey.self, value: .swatch)
            Text(verbatim: s.name)
                .stType(.sans(.bold, 11, lh: 1))
                .stClipLine()
                .frame(width: en ? 74 : 62)
                .layoutValue(key: STShareRowSlotKey.self, value: .name)
            ST.Color.hex(0xE8E6DF)
                .frame(height: 8)
                .overlay(alignment: .leading) {
                    GeometryReader { g in
                        fill.frame(width: g.size.width * CGFloat(min(max(s.pct, 0), 100)) / 100)
                    }
                }
                .layoutValue(key: STShareRowSlotKey.self, value: .bar)
            Text(verbatim: "\(s.pct)%")
                .stType(mono)
                .foregroundStyle(ST.Color.hex(0x666666))
                .lineLimit(1)
                .fixedSize()
                .frame(width: 26, alignment: .trailing)
                .layoutValue(key: STShareRowSlotKey.self, value: .pct)
            // 金额：原写法（带符号、mono 10）+ 位数多时放不下的几种写法（去符号、一档档缩）；上场的由 `STShareRowLayout` 按行宽选，别的摆到屏外，读屏只念 `.read` 那一块
            Text(verbatim: money).stType(mono).lineLimit(1).fixedSize()
                .accessibilityRepresentation { EmptyView() }
                .layoutValue(key: STShareRowSlotKey.self, value: .amount(0))
            ForEach(Array(STShareRowFit.sizes.enumerated()), id: \.offset) { k, size in
                Text(verbatim: bare).stType(.mono(size, lh: 1)).lineLimit(1).fixedSize()
                    .accessibilityRepresentation { EmptyView() }
                    .layoutValue(key: STShareRowSlotKey.self, value: .amount(k + 1))
            }
            Color.clear
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: money))
                .accessibilityAddTraits(.isStaticText)
                .layoutValue(key: STShareRowSlotKey.self, value: .read)
        }
        .foregroundStyle(ST.Color.black)
    }
}

/// 320 上「按店」的一家（两层）。金额的几种写法同 `STShareRowFit`：带符号 → 去符号一档档缩；同一张卡各行金额格一样宽（`sharedWidths`），所以选到同一档。
private struct LedgerShareStackedRow: View {
    let share: TrendData.Share
    let money: String
    let sharedWidths: [CGFloat]
    let fill: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .center, spacing: STShareRowFit.gap) {
                fill.frame(width: STShareRowFit.swatch, height: STShareRowFit.swatch).stBorder(1, ST.Color.black)
                Text(verbatim: share.name)
                    .stType(.sans(.bold, 11, lh: 1))
                    .stClipLine()
            }
            ViewThatFits(in: .horizontal) {
                ForEach(0...STShareRowFit.sizes.count, id: \.self) { alt in
                    second(alt)
                }
            }
            .padding(.leading, STShareRowFit.swatch + STShareRowFit.gap)
        }
        .foregroundStyle(ST.Color.black)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func second(_ alt: Int) -> some View {
        let text = alt == 0 ? money : STDayAmountFit.bare(money)
        let size: CGFloat = alt == 0 ? 10 : STShareRowFit.sizes[alt - 1]
        let width = max(STShareRowFit.amountBase, alt < sharedWidths.count ? sharedWidths[alt] : STShareRowFit.amountBase)
        return HStack(alignment: .center, spacing: STShareRowFit.gap) {
            ST.Color.hex(0xE8E6DF)
                .frame(height: 8)
                .overlay(alignment: .leading) {
                    GeometryReader { g in
                        fill.frame(width: g.size.width * CGFloat(min(max(share.pct, 0), 100)) / 100)
                    }
                }
                .frame(minWidth: 0, idealWidth: 0, maxWidth: .infinity)
            Text(verbatim: text)
                .stType(.mono(size, lh: 1))
                .lineLimit(1)
                .fixedSize()
                .frame(width: width, alignment: .trailing)
                .accessibilityLabel(Text(verbatim: money))
            Text(verbatim: "\(share.pct)%")
                .stType(.mono(10, lh: 1))
                .foregroundStyle(ST.Color.hex(0x666666))
                .lineLimit(1)
                .fixedSize()
                .frame(width: STShareRowFit.pct, alignment: .trailing)
        }
    }
}

/// 「按店」那一行的排法（宽二，纯函数，单测钉）：行里依次是 色块 10 · 名字（英文 74 / 中文 62）· 小横条（吃剩下的）· 金额 · 百分比 26，相邻 6。
/// ① 金额不比原来的 44 宽 = 原来的排法（金额靠右放在 44 宽的格里，一个像素不变）；
/// ② 金额比 44 宽：先让小横条缩短（最短到 0）放下带符号的整句；③ 还不行去掉币种符号（标题行写着币种）；④ 还不行整个金额缩（10 → 9 → 8.5 → 8，不小于 8），小横条 0。
/// 名字、色块、百分比不动；金额永远不压到名字上。
enum STShareRowFit {
    /// 去符号之后各写法的字号（alt = 下标 + 1；alt 0 = 带符号 10 号）。
    static let sizes: [CGFloat] = [10, 9, 8.5, 8]
    static let gap: CGFloat = 6
    static let swatch: CGFloat = 10
    static let pct: CGFloat = 26
    static let amountBase: CGFloat = 44

    struct Plan: Equatable {
        var alt: Int
        var amountWidth: CGFloat
        var barWidth: CGFloat
    }

    /// `amountWidths[alt]` = 各写法一行的宽（alt 0 = 带符号 10 号）。
    static func plan(width W: CGFloat, nameWidth: CGFloat, amountWidths: [CGFloat]) -> Plan {
        let fixed = swatch + gap + nameWidth + gap + gap + gap + pct     // 色块 名字 [横条] 金额 百分比 之间四个 6
        let original = max(0, W - fixed - amountBase)
        guard let a0 = amountWidths.first, a0 > amountBase + 0.01 else { return Plan(alt: 0, amountWidth: amountBase, barWidth: original) }
        for (alt, a) in amountWidths.enumerated() {
            let bar = W - fixed - a
            if bar >= 0 { return Plan(alt: alt, amountWidth: a, barWidth: bar) }
        }
        let last = amountWidths.count - 1
        return Plan(alt: last, amountWidth: amountWidths[last], barWidth: 0)
    }
}

enum STShareRowSlot: Equatable {
    case swatch, name, bar, pct, read, legacy
    case amount(Int)
}

struct STShareRowSlotKey: LayoutValueKey {
    static let defaultValue = STShareRowSlot.read
}

struct STShareRowLayout: Layout {
    var nameWidth: CGFloat
    /// 同一张卡里各行共用的各写法金额宽（宽四，见 `LedgerShareChart.sharedAmountWidths`）；空 = 各行按自己的量。
    var sharedWidths: [CGFloat] = []
    private static let offscreen: CGFloat = 50_000

    private func find(_ subviews: Subviews) -> (swatch: LayoutSubview?, name: LayoutSubview?, bar: LayoutSubview?, pct: LayoutSubview?, read: LayoutSubview?, amounts: [LayoutSubview], legacy: LayoutSubview?) {
        var r: (LayoutSubview?, LayoutSubview?, LayoutSubview?, LayoutSubview?, LayoutSubview?) = (nil, nil, nil, nil, nil)
        var legacy: LayoutSubview?
        var amounts: [(Int, LayoutSubview)] = []
        for sv in subviews {
            switch sv[STShareRowSlotKey.self] {
            case .swatch: r.0 = sv
            case .name: r.1 = sv
            case .bar: r.2 = sv
            case .pct: r.3 = sv
            case .read: r.4 = sv
            case .legacy: legacy = sv
            case .amount(let k): amounts.append((k, sv))
            }
        }
        return (r.0, r.1, r.2, r.3, r.4, amounts.sorted { $0.0 < $1.0 }.map(\.1), legacy)
    }

    /// 金额不比原来的 44 宽 = 用原来那一行（英镑 / 日元放得下的都在这一档）。
    private func usesLegacy(_ f: (swatch: LayoutSubview?, name: LayoutSubview?, bar: LayoutSubview?, pct: LayoutSubview?, read: LayoutSubview?, amounts: [LayoutSubview], legacy: LayoutSubview?)) -> Bool {
        guard f.legacy != nil, let a = f.amounts.first else { return false }
        return (sharedWidths.first ?? a.sizeThatFits(.unspecified).width) <= STShareRowFit.amountBase + 0.01
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let f = find(subviews)
        // 原样那一档：宽高都报原来那一行的（宽四：原来这里报 `proposal.width ?? 0`，402 / SE 英文行的理想宽比卡里面多 1 点时，
        // 原来的 HStack 会把卡撑宽 1 点，这里不撑 ⇒ 英镑 SE 英 51 的卡右缘窄了 2 像素；报原来那一行的尺寸才和 final2 逐像素一样）
        if usesLegacy(f), let l = f.legacy { return l.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil)) }
        let hs = [f.swatch, f.name, f.bar, f.pct].compactMap { $0?.sizeThatFits(.unspecified).height } + (f.amounts.first.map { [$0.sizeThatFits(.unspecified).height] } ?? [])
        return CGSize(width: proposal.width ?? 0, height: hs.max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let f = find(subviews)
        if usesLegacy(f), let l = f.legacy {
            l.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: nil))
            let away = CGPoint(x: bounds.minX - Self.offscreen, y: bounds.minY)
            for sv in [f.swatch, f.name, f.bar, f.pct].compactMap({ $0 }) + f.amounts {
                sv.place(at: away, anchor: .topLeading, proposal: .unspecified)
            }
            if let read = f.read {
                let w = f.amounts.first?.sizeThatFits(.unspecified).width ?? 0
                read.place(at: CGPoint(x: bounds.maxX - STShareRowFit.pct - STShareRowFit.gap - w, y: bounds.midY), anchor: .leading, proposal: ProposedViewSize(width: w, height: 10))
            }
            return
        }
        if let l = f.legacy { l.place(at: CGPoint(x: bounds.minX - Self.offscreen, y: bounds.minY), anchor: .topLeading, proposal: .unspecified) }
        let ownWidths = f.amounts.map { $0.sizeThatFits(.unspecified).width }
        let widths = sharedWidths.count == ownWidths.count ? sharedWidths : ownWidths
        let plan = STShareRowFit.plan(width: bounds.width, nameWidth: nameWidth, amountWidths: widths)
        let midY = bounds.midY
        func put(_ sv: LayoutSubview?, x: CGFloat, w: CGFloat? = nil) {
            guard let sv else { return }
            let size = sv.sizeThatFits(ProposedViewSize(width: w, height: nil))
            sv.place(at: CGPoint(x: x, y: midY), anchor: .leading, proposal: ProposedViewSize(width: w ?? size.width, height: size.height))
        }
        var x = bounds.minX
        put(f.swatch, x: x); x += STShareRowFit.swatch + STShareRowFit.gap
        put(f.name, x: x, w: nameWidth); x += nameWidth + STShareRowFit.gap
        put(f.bar, x: x, w: plan.barWidth); x += plan.barWidth + STShareRowFit.gap
        let amountRight = bounds.maxX - STShareRowFit.pct - STShareRowFit.gap
        let amountX = amountRight - plan.amountWidth
        for (k, sv) in f.amounts.enumerated() {
            let w = sv.sizeThatFits(.unspecified).width
            if k == plan.alt {
                // 原样那一档：金额靠右放在 44 宽的格里；别的档：金额占自己的宽、靠右
                sv.place(at: CGPoint(x: amountRight - w, y: midY), anchor: .leading, proposal: ProposedViewSize(width: w, height: nil))
            } else {
                sv.place(at: CGPoint(x: bounds.minX - Self.offscreen, y: midY), anchor: .leading, proposal: ProposedViewSize(width: w, height: nil))
            }
        }
        _ = amountX
        put(f.pct, x: bounds.maxX - STShareRowFit.pct)
        if let read = f.read {
            let w = f.amounts.indices.contains(plan.alt) ? ownWidths[plan.alt] : 0
            read.place(at: CGPoint(x: amountRight - w, y: midY), anchor: .leading, proposal: ProposedViewSize(width: w, height: 10))
        }
    }
}
