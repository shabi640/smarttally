//
//  KeeperDayCardView.swift
//  finance · v7 AI 接口批 · 某一天的卡（单元 A2；契约 docs/v7/ai/AI-CONTRACTS.md §3）
//
//  稿图 83（kit.js `dayCard`）：黑块 —— 左边是账本里那一格（收了摊是纸白带封），右边「DAY · 11.08 · 已收摊」、合计、
//  「4 张 · 去了咖啡、日用、吃饭」；下面 3 行小票可展开到那天的全部（最多 20 行）；卡底「打开那天 ›」（本期里 → 账本那一格，
//  本期外 → 搜索页筛到那天，`KeeperCardDataBuilder.openDayTarget`）；贴纸（「那天走了哪儿」→ 路线页）由放卡的一方给。
//  kit.css 955–967：
//    .daycard { margin-top: 8px; grid 70px 1fr; gap: 12px; stretch; background: --black; border: 3px solid --black;
//               box-shadow: 4px 4px 0 --lime; padding: 10px; color: --white }
//    .cell { background: #1A1A1E; border: 3px solid --lime; flex column center; gap: 3px; min-height: 74px }
//    .cell.sealed { background: --white; color: --black; border-color: --white }  .cell b { Anton 32/1 }  .cell small { mono 8/1 字距 .2em #666 }
//    .cell .seal { absolute; right 5; bottom 5; 12×12; --lime; 2px 黑边; rotate(-8deg) }
//    .k { mono 10/1 字距 .2em 荧光黄 }  .v b { Anton 34/1.1 }  .s { 500 12/1.45 #E4E2DA }
//    白天：.daycard { #FFFFFF; 黑字; 阴影黑 }  .cell.sealed { 黑边 }  .k --lime-text  .s #4F4E4A（没收摊的格子白天也是深色格，CSS 没覆盖）
//  小票行照账本展开那天的写法：时刻 · 商家 · 「店 · 备注」（`KeeperCardRows`，`.time`）。
//

import SwiftUI
import SwiftData

struct KeeperDayCardView: View {
    let model: KeeperDayCardModel

    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let lang = AppLanguage.current
        let d = model.data
        let keep = KeeperAnswerCardModel.collapsedRows
        let all = KeeperCardRows.rows(ids: d.receiptIDs, clock: .time, showShop: true, context: context, lang: lang)
        let shown = KeeperCardFold.visible(all, expanded: model.expanded)
        let left = KeeperCardFootCopy.left(listed: all.count, total: d.count, expanded: model.expanded, lang: lang)
        let open = KeeperCardLink(KeeperChatCopy.openDay(lang), KeeperCardDataBuilder.openDayTarget(dayKey: d.dayKey, now: StreetClock.now()))
        STFlow {
            KeeperDayBlock(data: d, lang: lang)
            if !shown.isEmpty {
                KeeperSlip(rows: shown, fixedRows: keep, onTapRow: KeeperAnswerCardView.open)
            }
            KeeperCardFoot(left: left, onLeft: toggle, right: open)
            if !model.chips.isEmpty {
                KeeperCardStickers(chips: model.chips)
            }
        }
        .stDefaultMargin(top: 8)
    }

    private func toggle() {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { model.expanded.toggle() }
    }
}

/// `.daycard`：左边那一格 + 右边三行字。
struct KeeperDayBlock: View {
    let data: KeeperDayCardData
    let lang: String

    @Environment(\.stEnglish) private var en
    @Environment(\.colorScheme) private var scheme

    static let shrunkBigSizes: [CGFloat] = stride(from: 32, through: 16, by: -2).map { (v: Int) -> CGFloat in CGFloat(v) }

    private func bigText(_ size: CGFloat) -> some View {
        Text(verbatim: KeeperDayCardCopy.big(data))
            .stType(.display(size, lh: 1.1))
            .lineLimit(1)
            .fixedSize()
    }

    var body: some View {
        let light = scheme == .light
        HStack(alignment: .top, spacing: 12) {
            KeeperDayCell(data: data, light: light)
                .frame(width: 70)
                .frame(maxHeight: .infinity)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: KeeperDayCardCopy.key(data, lang: lang))
                    .stType(.mono(10, lh: 1, em: 0.2))
                    .foregroundStyle(light ? ST.Color.limeText : ST.Color.lime)
                    .lineLimit(1)
                // 位数多放不下这一栏（宽二）：一档一档缩（每档 2，最小 16），不撑宽整张卡
                ViewThatFits(in: .horizontal) {
                    bigText(34)
                    ForEach(Self.shrunkBigSizes, id: \.self) { (size: CGFloat) in bigText(size) }
                }
                KeeperDayLine(text: KeeperDayCardCopy.line(data, lang: lang))
                    .foregroundStyle(light ? ST.Color.hex(0x4F4E4A) : ST.Color.hex(0xE4E2DA))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(light ? ST.Color.black : ST.Color.white)
        .padding(13)                                                     // 10 + 3px 边
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(light ? ST.Color.pureWhite : ST.Color.black)
        .stBorder(3, ST.Color.black)
        .stHardShadow(light ? ST.Color.black : ST.Color.lime, 4)
    }
}

/// 黑卡右边最下面那行（`.s`：500 12/1.45「4 张 · 去了咖啡、日用、吃饭」）：一行放不下只在「 · 」后折（所有宽都接，`wideJudged: true`：402 及更宽系统折得合规 / 判不准留原视图）
/// （W1：「·」留在上一行行尾、一段之内不断；没有「 · 」的整句末行不留孤字，`STFoldText`：折得合规还是原来那个 `Text`；读屏标签 = 原句）。
struct KeeperDayLine: View {
    let text: String

    private static let style = STType.sans(.medium, 12, lh: 1.45)

    var body: some View {
        STFoldText(text, style: Self.style, avoidOrphan: !text.contains(" · "), naturalWrap: !text.contains(" · "),
                   wideJudged: true, original: STRich.plain(text).stType(Self.style))
    }
}

/// 左边那一格：日子的数、星期、收了摊的封。
struct KeeperDayCell: View {
    let data: KeeperDayCardData
    let light: Bool

    var body: some View {
        let sealed = data.status == .closed
        let date = StreetClock.date(fromDayKey: data.dayKey)
        let day = date.map { String(StreetClock.calendar.component(.day, from: $0)) } ?? ""
        VStack(spacing: 3) {
            Text(verbatim: day)
                .stType(.display(32, lh: 1))
                .foregroundStyle(sealed ? ST.Color.black : ST.Color.white)
                .fixedSize()
            Text(verbatim: date.map { STDates.weekday3($0) } ?? "")
                .stType(.mono(8, lh: 1, em: 0.2))
                .foregroundStyle(ST.Color.hex(0x666666))
                .fixedSize()
        }
        .frame(maxWidth: .infinity, minHeight: 74, maxHeight: .infinity)
        .background(sealed ? ST.Color.white : ST.Color.hex(0x1A1A1E))
        .stBorder(3, sealed ? (light ? ST.Color.black : ST.Color.white) : ST.Color.lime)
        .overlay(alignment: .bottomTrailing) {
            if sealed {
                Rectangle().fill(ST.Color.lime)
                    .frame(width: 12, height: 12)
                    .stBorder(2, ST.Color.black)
                    .rotationEffect(.degrees(-8))
                    .padding(8)                                          // right / bottom 5 + 3px 边
            }
        }
    }
}

/// 某一天的卡上的字（纯函数）。
enum KeeperDayCardCopy {

    /// 「DAY · 11.08 · 已收摊」/ "DAY · 11.08 · CLOSED"。
    static func key(_ d: KeeperDayCardData, lang: String) -> String {
        let md = StreetClock.date(fromDayKey: d.dayKey).map { STDates.md($0) } ?? d.dayKey
        return "DAY · \(md) · " + status(d, lang: lang)
    }

    static func status(_ d: KeeperDayCardData, lang: String) -> String {
        switch d.status {
        case .closed: return d.lateClose ? L("补收了摊", "CLOSED LATE", lang) : L("已收摊", "CLOSED", lang)
        case .unclosed: return L("未收摊", "OPEN", lang)
        case .unlogged: return L("没登记", "NO ENTRY", lang)
        case .future: return L("还没到", "NOT YET", lang)
        }
    }

    /// 大数：第一个币种（主币种在前）的合计；一张都没有写「—」。别的币种写进下一行，⛔ 不相加。
    static func big(_ d: KeeperDayCardData) -> String {
        guard let first = d.totals.first else { return "—" }
        return STMoney.exact(first.total, first.cur)
    }

    /// 「4 张 · 去了咖啡、日用、吃饭」/ "4 receipts · Coffee, Grocery, Food"；别的币种「 · ¥1,180」接在后面。
    static func line(_ d: KeeperDayCardData, lang: String) -> String {
        guard d.count > 0 else { return L("这天没有小票", "No receipts that day", lang) }
        var s = L("\(d.count) 张 · 去了\(d.shops.joined(separator: "、"))",
                  "\(PeriodEngine.plural(d.count, "receipt")) · \(d.shops.joined(separator: ", "))", lang)
        for other in d.totals.dropFirst() {
            s += " · " + STMoney.exact(other.total, other.cur)
        }
        return s
    }
}

/// 街上那一条电力条（稿图 82 的第二轮：`get_budget(show: true)`）。画的时候现读 `PowerEngine.status`，与街区首页同一套拼法
/// （`StreetHomeModel` 里电力条那一段：`StreetCopy.powerLeft` / `powerDays`、`StreetMoney`），不另画一套。
/// 这个币种这一期没设电力 ⇒ 一行小字说没设。
/// 设了电力的那一条是一颗按钮（所有者 2026-12-05 题 305 A）：点了开「本月电力」弹层（E2），和街区首页那条电力条同一个去处；
/// 写法照街上「天上」「牌子」（`STStreetScroller`：`Button` + `contentShape` + `STPressStyle`，按下去 0.8 透明），读屏把整条当一颗按钮、念条上现成的字。
/// 没设电力的那行小字不是按钮。
struct KeeperPowerBlockView: View {
    let model: KeeperPowerBlockModel

    @Environment(\.modelContext) private var context

    var body: some View {
        let lang = AppLanguage.current
        if let p = KeeperPowerBlockData.make(currency: model.currency, context: context, lang: lang) {
            Button {
                if let target = KeeperPowerBlockData.tapTarget(p) { KeeperChatActions.shared.perform(target) }
            } label: {
                STPowerBar(on: p.on, pace: p.pace, state: p.state, capL: p.capL, capR: p.capR)
                    .contentShape(Rectangle())
            }
            .buttonStyle(STPressStyle())
            .stDefaultMargin(top: 12)                // 同 `STPowerBar` 自己声明的默认外边距，在 Button 外面再声明一次，聊天里的间距照旧
        } else {
            STNote(L("这一期没设电力。", "No power set for this period.", lang))
        }
    }
}

/// 电力条上的字（同 `StreetHomeModel.load` 里那一段；单测对街区首页的数）。
@MainActor
enum KeeperPowerBlockData {

    /// 电力条点了去哪（题 305 A）：画得出电力条（`make` 给了数）→ 开「本月电力」弹层（`.power`，E2）；没设电力（nil）→ 没有去处。
    /// 执行走 `KeeperChatActions.perform`（会话编排那一路由 `AssistantPresenter.follow` 开弹层）。
    static func tapTarget(_ power: StreetHomeModel.Power?) -> KeeperLinkTarget? {
        power == nil ? nil : .sheet(.power)
    }

    static func make(currency: String, context: ModelContext, lang: String) -> StreetHomeModel.Power? {
        guard let s = PowerEngine.status(context: context) else { return nil }
        let home = StreetSettings.homeCurrency
        let cur = StreetMoney.normalized(currency)
        guard StreetMoney.normalized(s.currencyCode.isEmpty ? home : s.currencyCode) == cur else { return nil }
        let left = StreetMoney.whole(max(0, s.left), cur)
        let perDay = StreetMoney.whole(s.perDayLeft, cur)
        return StreetHomeModel.Power(
            on: s.segmentsOn, pace: s.paceLabel(lang: lang), state: StreetHomeModel.powerState(s.state),
            capL: STStripPart(StreetCopy.powerLeft(left: left, of: StreetMoney.bare(s.amount, cur, decimals: 0), lang: lang), bold: [left]),
            capR: STStripPart(StreetCopy.powerDays(days: s.daysLeft, perDay: perDay, lang: lang), bold: [perDay]))
    }
}
