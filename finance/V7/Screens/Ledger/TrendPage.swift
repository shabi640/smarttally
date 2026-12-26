//
//  TrendPage.swift
//  finance · v7 屏幕组 U4 —— 51 近 12 个月 + 占比（`STRoute.trend`）
//
//  screens.html 51-trend 的组装顺序：
//    hdrBack（‹ 账本 · 近 12 个月 · 分享）→ blk（TREND · 12 个月 · 不含进账 · 不含金库 · 平均 · 去年 12 月到 10 月 · 最多 / 最少 · 本月到今天）
//    → chartbox（每月花了多少 · bars12：黑柱整月、本期荧光黄斜纹，只给最多 / 最少 / 最近三根写数；点柱 → 11）
//    → filters（占比 · 10 月 · 整月 / 11 月 · 到今天 / 不算房子订阅）→ chartbox（按店 · 10 月 · £2,140 · 分段高柱 + 按大小排的行）→ note。
//  结账日不是 1 号：标题「近 12 期」、柱下印「10.20」（PeriodEngine.trendLabel / TrendPageModel.barLabel）。
//

import SwiftUI
import SwiftData

struct TrendPage: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @Environment(\.colorScheme) private var scheme
    @Environment(\.stEnglish) private var en
    @State private var dataVersion = 0
    @State private var mode: TrendShareMode = .full
    @State private var excludeFixed = false

    /// 掌柜「打开趋势 ›」放的两个开关（`AssistantPrefill.trend`，AI 接口批 B1）：建页时取走即清，自己再进来就是默认。
    /// 写在 init 里（同 `TaxExportSheet` 读自检预填的写法），不加修饰符，类型深度不变。
    init() {
        if let prefill = AssistantPrefill.trend {
            AssistantPrefill.trend = nil
            _mode = State(initialValue: prefill.share)
            _excludeFixed = State(initialValue: prefill.excludeFixed)
        }
    }

    var body: some View {
        let _ = dataVersion
        let m = TrendPageModel.load(context: context, mode: mode, excludeFixed: excludeFixed)
        STPage(full: true) {
            STBackHeader(back: L("账本", "Ledger"), title: m.title, tool: "export",
                         onBack: { router.pop() }, onTool: { share(m) })
            STBlackBlock(k: m.blockKey, big: m.big, bigPlaceholder: m.bigPlaceholder, side: m.side,
                         capL: m.capL.map { STStripPart($0) }, capR: m.capR.map { STStripPart($0) }) {
                STTag(m.blockTag, style: .ghost)
            }
            TrendBarsBox(model: m) { i in
                guard m.barKeys.indices.contains(i) else { return }
                router.push(.statement(periodKey: m.barKeys[i], currency: m.currency))
            }
            STFilters(items: m.filters, selected: selection, onSelect: select)
            TrendShareBox(model: m)
            STNote(m.note)
        }
        .onLedgerDataChange { dataVersion &+= 1 }
    }

    private var selection: Set<String> {
        var s: Set<String> = [mode == .full ? TrendPageModel.fullID : TrendPageModel.currentID]
        if excludeFixed { s.insert(TrendPageModel.noFixedID) }
        return s
    }

    private func select(_ item: STFilterItem) {
        switch item.id {
        case TrendPageModel.fullID: mode = .full
        case TrendPageModel.currentID: mode = .current
        case TrendPageModel.noFixedID: excludeFixed.toggle()
        default: break
        }
    }

    /// 分享钮：两张图印在一张纸上渲成图。
    private func share(_ m: TrendPageModel) {
        let content = STFlow {
            TrendBarsBox(model: m, onTap: nil)
            TrendShareBox(model: m)
        }
        LedgerShare.share(content, width: 370, scheme: scheme, english: en)
    }
}

/// 「每月花了多少」那张纸（bars12）。
struct TrendBarsBox: View {
    var model: TrendPageModel
    var onTap: ((Int) -> Void)?

    init(model: TrendPageModel, onTap: ((Int) -> Void)?) {
        self.model = model
        self.onTap = onTap
    }

    var body: some View {
        STChartBox(title: model.barsTitle, right: model.barsRight) {
            STBars12(items: model.bars, onTap: onTap)
        }
    }
}

/// 「按店占比」那张纸（分段高柱 + 按大小排的行；颜色按店固定）。
struct TrendShareBox: View {
    var model: TrendPageModel

    var body: some View {
        STChartBox(title: model.shareTitle, right: model.shareRight) {
            if model.shares.isEmpty {
                Text(verbatim: L("这一期还没有小票。", "No receipts in this one yet."))
                    .stType(.mono(10, lh: 1.6))
                    .foregroundStyle(ST.Color.hex(0x666666))
            } else {
                LedgerShareChart(shares: model.shares, currency: model.currency)
            }
        }
    }
}
