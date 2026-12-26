//
//  DayClosedOverlay.swift
//  finance · v7 屏幕组 U1 —— 04 收摊 · 日结单（`STOverlay.dayClosed(dayKey:)` 的覆盖层视图）
//
//  稿图 04（screens.html `S.push(['04-close'…`）：暗幕 + 纸屑；顶上「CLOSED · 收摊 / 街上的灯亮了」；出票口打出日结单：
//  DAILY CLOSE · 11.24 TUE · No.D-…／顶上印今天的路线小地图／小票 · 走了 · 去了 · 写了一句的 · 补记的 · 最大一张 ·（电力）／
//  SEALED + 「已封」章／「连续收摊 N 天 · 本月 N 封」「明天 22:00 再来」；贴纸「+1 封」「今天 N 章」；钮「看看街区」「好」。
//  0 张那天：「0 张 · £0」，掌柜在条上说「记下了」（UI-SPEC §3.2，不说「太棒了」）。
//  补收的那一天（过了 0 点才收的，`DayClose.isLate`）：页眉左边那串字后面多一枚「补收」/ "LATE"（RULINGS F1-2；稿图没画，
//  样子和位置照小票行上「补记」那一枚摆的，M3 追加）。当天收的日结单不带，一个像素不变。
//  数字：`DayClose`（张数 / 合计 / 收摊时电力剩多少）、那天的小票（去了哪几家 / 写了一句 / 补记 / 最大一张）、
//  `RouteEngine`（站 / 公里 / 线上）、`DayCloseEngine.closeStreak`、`StampEngine`（那天的章 / 本期的封）、`PowerEngine.status`（节奏）。
//  打印音 + 震动在 `StreetActions.closeDay` 里（收的那一下），这里只画。
//

import SwiftUI
import SwiftData

/// 日结单上要印的全部字（纯数据，单测比字）。
struct DayCloseSlip: Equatable {
    struct Line: Equatable {
        var k: String
        var v: String
    }

    var dayKey: String
    var leadTop: String
    var leadBold: String
    var head: String
    var headR: String
    var stops: [STRouteStop]
    var lines: [Line]
    var totalLabel: String
    var totalValue: String
    var stamp: String
    var metaL: String
    var metaR: String
    var gain: String
    var gain2: String
    var buttonStreet: String
    var buttonOK: String
    /// 0 张那天（掌柜说「记下了」）。
    var isEmptyDay: Bool
    /// 补收的那一天（`DayClose.isLate`）页眉多一枚标「补收」/ "LATE"（RULINGS F1-2「日结单和回执上标『补收』」，M3 追加）；当天收的 nil。
    /// 稿图没画这个标：样子用小票行上「补记」那一枚（`STTag` ghost），放在页眉左边那串字后面（`STReceipt.headTag`）。
    /// 英文照聊天里某一天卡、小票行「补记」现成的 LATE。
    var lateTag: String?

    /// 那天没收过 ⇒ nil（覆盖层什么都不画、自己收起）。
    static func load(dayKey: String, context: ModelContext, lang: String = AppLanguage.current,
                     now: Date = StreetClock.now()) -> DayCloseSlip? {
        guard let slip = DayCloseEngine.dayClose(dayKey: dayKey, context: context),
              let day = StreetClock.date(fromDayKey: dayKey) else { return nil }
        let home = StreetMoney.normalized(StreetSettings.homeCurrency)
        let end = DayCloseEngine.nextDay(after: day)
        let rows = PeriodEngine.spendingReceipts(from: day, to: end, context: context)
            .sorted { $0.date != $1.date ? $0.date < $1.date : $0.createdAt < $1.createdAt }
        let totals = slip.totals
        let money = totals.isEmpty ? StreetMoney.whole(0, home)
            : totals.map { $0.total == 0 ? StreetMoney.whole(0, $0.currency) : StreetMoney.exact($0.total, $0.currency) }
                .joined(separator: " · ")

        var lines: [Line] = []
        // 小票：「4 张 · £81.50」/「4 · £81.50」（词典 "# 张 · #": "# · #"）
        lines.append(Line(k: L("小票", "Receipts", lang),
                          v: L("\(slip.receiptCount) 张 · \(money)", "\(slip.receiptCount) · \(money)", lang)))
        // 走了：「3.1 km · 线下 4 站 · 线上 0 张」（没带位置、也没有线上的那天不印）
        let stops = RouteEngine.stops(dayKey: dayKey, context: context)
        let online = RouteEngine.onlineCount(dayKey: dayKey, context: context)
        if !stops.isEmpty {
            let km = String(format: "%.1f", RouteEngine.distanceKm(stops))
            lines.append(Line(k: L("走了", "Walked", lang),
                              v: L("\(km) km · 线下 \(stops.count) 站 · 线上 \(online) 张",
                                   "\(km) km · \(StreetDates.plural(stops.count, "stop")) · \(online) online", lang)))
        } else if online > 0 {
            lines.append(Line(k: L("走了", "Walked", lang), v: L("线上 \(online) 张", "\(online) online", lang)))
        }
        // 去了：按第一次去的先后，店名
        var went: [String] = []
        for tx in rows where tx.amount > 0 {
            let name = ShopNaming.displayName(canonical: tx.category, lang: lang)
            if !went.contains(name) { went.append(name) }
        }
        if !went.isEmpty { lines.append(Line(k: L("去了", "Went to", lang), v: went.joined(separator: " · "))) }
        // 写了一句的：「2 张 · 多盖 2 个章」（张 = 那天写了备注的小票；章 = 那天发的「写了一句」章）
        let noted = rows.filter { !($0.note ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
        let noteKind = AwardKind.noteStamp.rawValue
        let noteStamps = (try? context.fetchCount(FetchDescriptor<Award>(predicate: #Predicate {
            $0.dayKey == dayKey && $0.kind == noteKind && $0.revokedAt == nil
        }))) ?? 0
        lines.append(Line(k: L("写了一句的", "With a note", lang),
                          v: noteStamps > 0
                            ? L("\(noted) 张 · 多盖 \(noteStamps) 个章", "\(StreetDates.plural(noted, "receipt")) · +\(StreetDates.plural(noteStamps, "stamp"))", lang)
                            : L("\(noted) 张", StreetDates.plural(noted, "receipt"), lang)))
        // 补记的：「0 张」
        let late = rows.filter(\.isLateEntry).count
        lines.append(Line(k: L("补记的", "Logged late", lang), v: L("\(late) 张", StreetDates.plural(late, "receipt"), lang)))
        // 最大一张：「Tesco £38.20」（主币种优先：不同币种的数不比大小）
        let homeRows = rows.filter { StreetMoney.normalized($0.currencyCode) == home && $0.amount > 0 }
        let pool = homeRows.isEmpty ? rows.filter { $0.amount > 0 } : homeRows
        if let big = pool.max(by: { $0.amount < $1.amount }) {
            lines.append(Line(k: L("最大一张", "Biggest", lang),
                              v: "\(big.merchant) \(StreetMoney.exact(big.amount, big.currencyCode))"))
        }
        // 电力（设了才有）：「剩 £286 · 还有 6 天 · 节奏稳」
        if let left = slip.powerLeft {
            let leftText = StreetMoney.whole(max(0, left), home)
            let days = PeriodEngine.daysRemaining(after: day)
            var pace: String?
            if dayKey == DayCloseEngine.currentDayKey(at: now), let s = PowerEngine.status(context: context) {
                pace = s.paceLabel(lang: lang)
            }
            let zh = ["剩 \(leftText)", "还有 \(days) 天"] + [pace].compactMap { $0 }
            let en = ["\(leftText) left", "\(StreetDates.plural(days, "day")) to go"] + [pace?.lowercasedFirst].compactMap { $0 }
            lines.append(Line(k: L("电力", "Power", lang),
                              v: L(zh: zh.joined(separator: " · "), en: en.joined(separator: " · "), lang)))
        }

        let streak = DayCloseEngine.closeStreak(endingAt: dayKey, context: context)
        let seals = StampEngine.sealCount(in: PeriodEngine.range(containing: day), context: context)
        let dayStamps = StampEngine.stampCount(dayKey: dayKey, context: context)
        let isToday = dayKey == DayCloseEngine.currentDayKey(at: now)
        let tonight = Self.nextCloseIsTonight(now)
        let sealNo = Self.sealOrdinal(upTo: dayKey, context: context)

        return DayCloseSlip(
            dayKey: dayKey,
            leadTop: L("CLOSED · 收摊", "CLOSED · DAY DONE", lang),
            leadBold: L("街上的灯亮了", "Lights on", lang),
            head: "DAILY CLOSE · \(StreetDates.mdWeekday(day))",
            headR: String(format: "No.D-%04d", sealNo),
            stops: stops,
            lines: lines,
            totalLabel: "SEALED",
            totalValue: money,
            stamp: StreetCopy.sealedStamp(lang: lang),
            metaL: L("连续收摊 \(streak) 天 · 本月 \(seals) 封",
                     "\(StreetDates.plural(streak, "day")) closed in a row · \(StreetDates.plural(seals, "seal")) this month", lang),
            metaR: tonight ? L("今晚 22:00 再来", "See you tonight at 22:00", lang)
                           : L("明天 22:00 再来", "See you tomorrow at 22:00", lang),
            gain: L("+1 封", "+1 seal", lang),
            gain2: isToday ? L("今天 \(dayStamps) 章", "\(StreetDates.plural(dayStamps, "stamp")) today", lang)
                           : L("\(StreetDates.md(day)) · \(dayStamps) 章", "\(StreetDates.plural(dayStamps, "stamp")) on \(StreetDates.dayMonthEN(day))", lang),
            buttonStreet: L("看看街区", "See the street", lang),
            buttonOK: L("好", "OK", lang),
            isEmptyDay: slip.receiptCount == 0,
            lateTag: slip.isLate ? L("补收", "LATE", lang) : nil)
    }

    /// 下一个 22:00 是不是今晚（09:41 补收昨天 →「今晚 22:00 再来」；22:10 收今天 →「明天 22:00 再来」；00:30 →「今晚」）。
    static func nextCloseIsTonight(_ now: Date) -> Bool {
        StreetClock.calendar.component(.hour, from: now) < DayCloseEngine.closeHour
    }

    /// 日结单号：到这一天为止第几个封（「No.D-0088」；FIXTURE §8-14「小票号 UI 现算」，同一张单子以后再看号不变）。
    static func sealOrdinal(upTo dayKey: String, context: ModelContext) -> Int {
        let seal = AwardKind.seal.rawValue
        let rows = (try? context.fetch(FetchDescriptor<Award>(predicate: #Predicate {
            $0.kind == seal && $0.revokedAt == nil
        }))) ?? []
        return rows.filter { $0.dayKey <= dayKey }.count
    }
}

private extension String {
    /// 「Steady」→「steady」（日结单那行英文小写，词典「# left · # days to go · steady」）。
    var lowercasedFirst: String {
        guard let f = first else { return self }
        return f.lowercased() + dropFirst()
    }
}

struct DayClosedOverlay: View {
    let dayKey: String

    @Environment(AppRouter.self) private var router
    @Environment(KeeperBridge.self) private var bridge
    @Environment(\.modelContext) private var context

    @State private var slip: DayCloseSlip?

    var body: some View {
        ZStack {
            if let slip {
                STPrintedOverlay(lead: (slip.leadTop, slip.leadBold), gain: slip.gain, gain2: slip.gain2, confetti: true) {
                    STReceipt(head: slip.head, headR: slip.headR, lines: slip.lines.map { ($0.k, $0.v) },
                              total: (slip.totalLabel, slip.totalValue), stamp: slip.stamp, stampLime: true,
                              meta: [(slip.metaL, slip.metaR)], long: true) {
                        if !slip.stops.isEmpty {
                            Button { openRoute() } label: {
                                STMapWrap(inReceipt: true) { StreetRouteMap(stops: slip.stops, mini: true, h: 86) }
                            }
                            .buttonStyle(STPressStyle())
                        }
                    }
                    .headTag(slip.lateTag)
                } buttons: {
                    STButton(slip.buttonStreet, icon: "store", style: .paper, small: true, expand: true) { seeStreet() }
                    STButton(slip.buttonOK, style: .lime, small: true, expand: true) { router.hideOverlay() }
                }
            }
        }
        .ignoresSafeArea()
        .onAppear {
            slip = DayCloseSlip.load(dayKey: dayKey, context: context)
            if slip == nil {
                router.hideOverlay()
            } else if slip?.isEmptyDay == true {
                bridge.say(L("记下了", "Noted"))
            }
        }
        // 日结单被关掉之后：收满 7 天摊、以前没请过，就约 1 秒后请一次系统评分（口径见 DayCloseReviewAsk）。
        .onDisappear { DayCloseReviewAsk.slipDismissed(context: context, router: router) }
    }

    private func seeStreet() {
        router.hideOverlay()
        router.go(.street)
        router.popToRoot()
    }

    /// 地图 → 26 今天的路线（UI-SPEC §3.13「04 · 地图 → 26」）。
    private func openRoute() {
        router.hideOverlay()
        router.go(.street)
        router.popToRoot()
        router.push(.dayRoute(dayKey: dayKey))
    }
}
