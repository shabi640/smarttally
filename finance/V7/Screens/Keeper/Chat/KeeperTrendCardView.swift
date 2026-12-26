//
//  KeeperTrendCardView.swift
//  finance · v7 AI 接口批 · 趋势卡（单元 A2；契约 docs/v7/ai/AI-CONTRACTS.md §3）
//
//  稿图 82：纸上一排 12 根小柱（这一期荧光黄斜纹），下面花得最多的 3 家和钱数，⛔ 不印百分比；卡底「打开趋势 ›」
//  → 先放 `AssistantPrefill.trend`（卡上的 share / excludeFixed）、再 `.route(.trend, channel: .ledger)`
//  （`.route(.trend)` 不带参数，执行方不知道这两格，所以这张卡点下去之前自己放预填；见 A2-NOTES ⑦）。
//  kit.css：
//    .chartbox { background: --white; border: 3px solid --black; padding: 10px 14px 12px }  .chartbox.att { margin-top: 8px; padding: 9px 12px 10px }
//    .chartbox .h { flex; space-between; mono 9/1 粗、字距 .18em、#666、大写; margin-bottom: 10px }
//    .bars12.sm { height: 62px }（柱顶不写数）；柱子的画法照 `STBars12`（荧光黄斜纹 4 / 白 3、2px 黑边；这一期的月份字加粗）
//    .top3 { margin-top: 8px; border-top: 2px dashed #000; padding-top: 5px }
//    .kv { flex; space-between; baseline; padding: 3px 0; border-bottom: 1px dotted #999; mono 11/1.6 }  .kv b { 700 12/1.6 }  最后一行没有点线
//    白天：.chartbox { background: #FFFFFF }
//  柱子下面的字照稿图只写月份数字（「12」「1」…「11」，中英一样）；结账日不是 1 号时写「10.20」（同 51 屏 `TrendPageModel.barLabel`）。
//

import SwiftUI

struct KeeperTrendCardView: View {
    let model: KeeperTrendCardModel

    var body: some View {
        let lang = AppLanguage.current
        let d = model.data
        STFlow {
            KeeperTrendBox(data: d, lang: lang)
            KeeperCardFoot(right: KeeperCardLink(KeeperChatCopy.openTrend(lang), .route(.trend, channel: .ledger)),
                           beforeRight: { AssistantPrefill.trend = AssistantPrefill.Trend(share: d.share, excludeFixed: d.excludeFixed) })
        }
        .stDefaultMargin(top: 8)
    }
}

/// `.chartbox.att`：页眉 + 12 根柱 + 前 3 家。
struct KeeperTrendBox: View {
    let data: KeeperTrendCardData
    let lang: String

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(verbatim: KeeperTrendCardCopy.head(data, lang: lang)).lineLimit(1)
                Spacer(minLength: 0)
                Text(verbatim: KeeperTrendCardCopy.headRight(lang: lang)).lineLimit(1).fixedSize()
            }
            .stType(.mono(9, bold: true, lh: 1, em: 0.18, upper: true))
            .foregroundStyle(ST.Color.hex(0x666666))
            .padding(.bottom, 10)
            KeeperTrendBars(items: KeeperTrendCardCopy.bars(data, lang: lang))
                .frame(height: 62)
            if !data.top.isEmpty {
                KeeperTrendTop(data: data)
                    .padding(.top, 8)
            }
        }
        .foregroundStyle(ST.Color.black)
        .padding(EdgeInsets(top: 12, leading: 15, bottom: 13, trailing: 15))     // 9 12 10 + 3px 边
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(scheme == .light ? ST.Color.pureWhite : ST.Color.white)
        .stBorder(3, ST.Color.black)
    }
}

/// `.bars12.sm`：12 根柱，列宽照 `STBars12Grid`、一列照 `STBars12Column`（没有柱顶的数）。
struct KeeperTrendBars: View {
    let items: [STBarItem]

    var body: some View {
        let maxV = items.map(\.value).max() ?? 0
        STBars12Grid(gap: 4) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, it in
                STBars12Column(hasVal: false, pct: maxV > 0 ? (it.value / maxV * 100).rounded() / 100 : 0) {
                    KeeperTrendBar(item: it)
                    Text(verbatim: it.month)
                        .stType(.mono(8, bold: it.on, lh: 1))
                        .foregroundStyle(it.on ? ST.Color.black : ST.Color.hex(0x666666))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .layoutValue(key: STBars12MinKey.self, value: STMeasure.minContent(it.month, .mono(8, bold: it.on, lh: 1)))
            }
        }
    }
}

struct KeeperTrendBar: View {
    let item: STBarItem

    var body: some View {
        if item.part {
            STBars12Stripes().padding(2).stBorder(2, ST.Color.black)
        } else if item.on {
            ST.Color.lime.stBorder(2, ST.Color.black)
        } else {
            ST.Color.black
        }
    }
}

/// `.top3`：前 3 家，店名粗体、钱数等宽，不印百分比。
struct KeeperTrendTop: View {
    let data: KeeperTrendCardData

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(data.top.enumerated()), id: \.offset) { i, top in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: top.name).stType(.sans(.bold, 12, lh: 1.6)).lineLimit(1)
                    Spacer(minLength: 0)
                    // 值那格比字多往下撑 1pt：同 `STReceiptKV.pngValueDrop`（稿图 PNG 里等宽值的行盒比 CSS 算的低一截）。
                    // V1 量的（82 英文白天，相邻点线间距）：稿图三行 26.5 / 27 / 26.5pt；不撑时实拍 26 / 25.65 / 26pt（三行累计让卡底和第二轮
                    // 往上 2.35pt）；撑了之后 27 / 26.67 / 27pt（三行合计比稿图多 0.67pt）。
                    Text(verbatim: STMoney.whole(top.total, data.currency)).stType(.mono(11, lh: 1.6)).fixedSize()
                        .padding(.bottom, STReceiptKV.pngValueDrop)
                }
                .padding(.vertical, 3)
                .padding(.bottom, i < data.top.count - 1 ? 1 : 0)
                .overlay(alignment: .bottom) {
                    if i < data.top.count - 1 { STDashLine(color: ST.Color.hex(0x999999), width: 1, dotted: true) }
                }
            }
        }
        .padding(.top, 2 + 5)
        .overlay(alignment: .top) { STDashLine(color: ST.Color.hex(0x000000), width: 2) }
    }
}

/// 趋势卡上的字（纯函数）。
enum KeeperTrendCardCopy {

    /// 「近 12 期 · £」/ "LAST 12 · £"（稿图 82：自然月也写「期」）。
    static func head(_ d: KeeperTrendCardData, lang: String) -> String {
        let symbol = STMoney.symbol(d.currency).trimmingCharacters(in: .whitespaces)
        return L("近 \(d.points.count) 期 · \(symbol)", "Last \(d.points.count) · \(symbol)", lang)
    }

    static func headRight(lang: String) -> String {
        PeriodEngine.isNaturalMonth(StreetSettings.billingDay)
            ? L("斜纹 = 这个月还没过完", "Stripes = in progress", lang)
            : L("斜纹 = 这期还没过完", "Stripes = in progress", lang)
    }

    /// 柱子：钱数只比高低（负数按 0），这一期荧光黄斜纹、月份字加粗。
    static func bars(_ d: KeeperTrendCardData, lang: String) -> [STBarItem] {
        d.points.map { p in
            STBarItem(month: label(p.key), value: max(0, p.total), on: p.isCurrent, part: p.isCurrent)
        }
    }

    /// 自然月「11」；结账日制「10.20」。
    static func label(_ key: String) -> String {
        guard let p = PeriodEngine.parse(key) else { return key }
        return p.naturalMonth ? "\(p.month)" : "\(p.month).\(p.day)"
    }
}
