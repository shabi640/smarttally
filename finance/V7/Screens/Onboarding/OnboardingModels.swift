//
//  OnboardingModels.swift
//  finance · v7 屏幕组 U11（新手引导）—— 四步要画的字与数（纯数据、Equatable，单测直接比）
//
//  · 53 `OnboardingCurrencyChoice`：一排币种芯片（稿：£ GBP · 英镑 ✓ / € EUR / $ USD / ¥ CNY / ¥ JPY / HK$ / 更多）。
//    默认选中 = 现在的主币种（`StreetSettings.homeCurrency`：没设过 = 系统地区的币种，拿不到 = GBP）；选了表外的就排到最前。
//  · 54 `OnboardingSayModel`：真的街 = U1 的 `StreetHomeModel`（店、街上的东西、牌子、今天块的数），只把今天块底下两句换成引导的
//    「记一张小票，那家店的灯就亮 / 不用设任何东西」，大钮不给（第 2 步只管记账）。
//  · 55 `OnboardingCloseModel`：今天块（真数据：日历日、主币种、店里的小票 —— 口径同 U1）+ 示例日结单（口径同 U1 `DayCloseSlip`：
//    小票 / 去了 / 写了一句的 / 补记的；单号 = 今晚收了是第几个封；「明天 22:00 再来」= 今晚收完的样子）+ 开关。
//  · 56 `OnboardingPowerModel`：设了电力 = 真的电力条（同 02）；没设 = 稿里的示例（£1,200 · 这一期几天 · 每天多少 · 刚通电 · 20 格）。
//

import Foundation
import SwiftData

// MARK: - 53 主街的币种

struct OnboardingCurrencyChoice: Equatable {
    /// 稿 53 那一排（英镑在前）。
    static let common = ["GBP", "EUR", "USD", "CNY", "JPY", "HKD"]
    /// 「更多」那一枚的 id。
    static let moreID = "more"

    var selected: String

    init(selected: String) { self.selected = StreetMoney.normalized(selected) }

    /// 默认值 = 现在的主币种。
    static func initial() -> OnboardingCurrencyChoice { OnboardingCurrencyChoice(selected: StreetSettings.homeCurrency) }

    /// 芯片上的币种（选了表外的，排到最前）。
    var codes: [String] { Self.common.contains(selected) ? Self.common : [selected] + Self.common }

    func items(lang: String = AppLanguage.current) -> [STFilterItem] {
        codes.map { STFilterItem.chip(OnboardingCopy.chipTitle($0, selected: $0 == selected, lang: lang), id: $0) }
            + [STFilterItem.chip(OnboardingCopy.moreChip(lang: lang), id: Self.moreID)]
    }

    /// 「更多」弹层里的全部币种：常用的在前，其余按代码；只要 App 认得的（`DraftAudit.isKnownCurrencyCode`，同 `HomeCurrency.set` 的校验）。
    static func allCodes() -> [String] {
        let popular = ["GBP", "EUR", "USD", "CNY", "JPY", "HKD", "CHF", "AUD", "CAD", "SGD", "KRW", "INR", "NZD",
                       "SEK", "NOK", "DKK", "PLN", "CZK", "HUF", "TWD", "THB", "MXN", "BRL", "ZAR", "AED", "TRY"]
        let known = Set(Locale.commonISOCurrencyCodes.map { $0.uppercased() }.filter(DraftAudit.isKnownCurrencyCode))
        return popular.filter { known.contains($0) } + known.subtracting(popular).sorted()
    }

    /// 搜：代码、中英两种名字里有这几个字就算。
    static func search(_ query: String, in codes: [String]) -> [String] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return codes }
        return codes.filter { code in
            code.lowercased().contains(q)
                || OnboardingCopy.currencyName(code, lang: "zh-Hans").lowercased().contains(q)
                || OnboardingCopy.currencyName(code, lang: "en").lowercased().contains(q)
        }
    }
}

// MARK: - 54 记第一笔

struct OnboardingSayModel: Equatable {
    var today: StreetHomeModel.Today
    var shops: [STShopFrontModel]
    var decorations: STStreetDecorations
    var focusShopID: String?

    static func load(context: ModelContext, lang: String = AppLanguage.current) -> OnboardingSayModel {
        let home = StreetHomeModel.load(currency: nil, context: context, lang: lang)
        var t = home.today
        let caps = OnboardingCopy.sayCaps(lang: lang)
        t.capL = STStripPart(caps.0)
        t.capR = STStripPart(caps.1)
        t.button = nil      // 第 2 步只管记账；收摊是第 3 步的事（晚上「再看一遍」也不在这一步给大钮）
        return OnboardingSayModel(today: t, shops: home.shops, decorations: home.decorations, focusShopID: home.focusShopID)
    }
}

// MARK: - 55 收摊

struct OnboardingCloseModel: Equatable {
    struct Today: Equatable {
        var big: String
        var placeholder: Bool
        var n: String
        var stampsLine: String
        var stamps: Int
        var tag: StreetCopy.TodayTag
        var capL: String
        var capR: String
        /// 「收摊 · 打日结单」；今天收过了 = nil。
        var button: String?
    }

    struct Line: Equatable {
        var k: String
        var v: String
    }

    /// 示例日结单（今天还没收 = 今晚收了会打出来的样子，底下那行灰字接「SAMPLE」；收过了 = 那一张，不标）。
    struct Sample: Equatable {
        var head: String
        var headR: String
        var lines: [Line]
        var totalLabel: String
        var totalValue: String
        var stamp: String
        var metaL: String
        var metaR: String
        var isSample: Bool
    }

    var todayKey: String
    var today: Today
    var sample: Sample
    var reminderOn: Bool

    static func load(context: ModelContext, lang: String = AppLanguage.current,
                     now: Date = StreetClock.now()) -> OnboardingCloseModel {
        let home = StreetMoney.normalized(StreetSettings.homeCurrency)
        let todayKey = DayCloseEngine.currentDayKey(at: now)
        let day = StreetClock.date(fromDayKey: todayKey) ?? StreetClock.startOfDay(now)
        let closed = DayCloseEngine.dayClose(dayKey: todayKey, context: context) != nil

        // 今天块（口径同 U1 街区：日历日、主币种、店里的小票，张数含退款）
        let rows = StreetEngine.receipts(onDay: todayKey, currency: home, context: context)
        let total = MoneyRounding.displaySum(rows.map(\.amount), times: 1, to: home)
        let stamps = StreetEngine.stamps(onDay: todayKey, currency: home, context: context)
        let isFirstDay = StreetEngine.allReceiptCount(context: context) == 0
        let positive = rows.filter { $0.amount > 0 }
        let latest = positive.max { a, b in a.createdAt != b.createdAt ? a.createdAt < b.createdAt : a.date < b.date }
        let today = Today(big: rows.isEmpty ? StreetMoney.whole(0, home) : StreetMoney.exact(total, home),
                          placeholder: rows.isEmpty,
                          n: StreetCopy.receiptsLine(rows.count, lang: lang),
                          stampsLine: StreetCopy.stampsLine(stamps, lang: lang),
                          stamps: stamps,
                          tag: StreetCopy.todayTag(isFirstDay: isFirstDay, todayClosed: closed,
                                                   isCloseTime: DayCloseEngine.isCloseTime(now)),
                          capL: OnboardingCopy.closeCapLeft(count: positive.count, shop: latest?.category, lang: lang),
                          capR: OnboardingCopy.closeCapRight(lang: lang),
                          button: closed ? nil : StreetCopy.closeButton(lang: lang))

        return OnboardingCloseModel(todayKey: todayKey, today: today,
                                    sample: sample(dayKey: todayKey, day: day, closed: closed, home: home,
                                                   context: context, lang: lang),
                                    reminderOn: StreetSettings.closeReminderOn)
    }

    /// 示例日结单（口径同 U1 `DayCloseSlip.load`：算进花掉的小票、各币种分开合计、主币种在前）。
    static func sample(dayKey: String, day: Date, closed: Bool, home: String,
                       context: ModelContext, lang: String) -> Sample {
        let rows = PeriodEngine.spendingReceipts(from: day, to: DayCloseEngine.nextDay(after: day), context: context)
            .sorted { $0.date != $1.date ? $0.date < $1.date : $0.createdAt < $1.createdAt }
        let totals = PeriodEngine.totalsByCurrency(rows, first: home)
        let money = totals.isEmpty ? StreetMoney.whole(0, home)
            : totals.map { $0.total == 0 ? StreetMoney.whole(0, $0.currency) : StreetMoney.exact($0.total, $0.currency) }
                .joined(separator: " · ")
        var went: [String] = []
        for tx in rows where tx.amount > 0 {
            let name = ShopNaming.displayName(canonical: tx.category, lang: lang)
            if !went.contains(name) { went.append(name) }
        }
        let noted = rows.filter { !($0.note ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
        let noteKind = AwardKind.noteStamp.rawValue
        let noteStamps = (try? context.fetchCount(FetchDescriptor<Award>(predicate: #Predicate {
            $0.dayKey == dayKey && $0.kind == noteKind && $0.revokedAt == nil
        }))) ?? 0
        let late = rows.filter(\.isLateEntry).count
        let sealNo = DayCloseSlip.sealOrdinal(upTo: dayKey, context: context) + (closed ? 0 : 1)
        let meta = OnboardingCopy.sampleMeta(sealNo: sealNo, isSample: !closed, lang: lang)
        let lines = OnboardingCopy.sampleLines(count: rows.count, money: money, went: went, noted: noted,
                                               noteStamps: noteStamps, late: late, lang: lang)
        return Sample(head: "DAILY CLOSE · \(StreetDates.mdWeekday(day))",
                      headR: String(format: "No.D-%04d", sealNo),
                      lines: lines.map { Line(k: $0.0, v: $0.1) },
                      totalLabel: "SEALED",
                      totalValue: money,
                      stamp: StreetCopy.sealedStamp(lang: lang),
                      metaL: meta.0,
                      metaR: meta.1,
                      isSample: !closed)
    }
}

// MARK: - 56 要不要通电

struct OnboardingPowerModel: Equatable {
    /// 现在这一期设了电力没有（「设本月电力」那张卡选中 = 设了）。
    var powerSet: Bool
    var on: Int
    var pace: String
    var state: STPowerBar.State
    var capL: STStripPart
    var capR: STStripPart

    /// 示例的数：稿 56「剩 £1,200 / 1,200」，也是 53 那句「这个月电力 1200」。
    static let sampleAmount: Double = 1200

    static func load(context: ModelContext, lang: String = AppLanguage.current,
                     now: Date = StreetClock.now()) -> OnboardingPowerModel {
        let home = StreetMoney.normalized(StreetSettings.homeCurrency)
        guard let s = PowerEngine.status(context: context) else { return sample(currency: home, lang: lang, now: now) }
        let cur = StreetMoney.normalized(s.currencyCode.isEmpty ? home : s.currencyCode)
        let left = StreetMoney.whole(max(0, s.left), cur)
        let perDay = StreetMoney.whole(s.perDayLeft, cur)
        let state: STPowerBar.State
        switch s.state {
        case .normal: state = .normal
        case .low: state = .low
        case .out: state = .out
        }
        return OnboardingPowerModel(
            powerSet: true, on: s.segmentsOn, pace: s.paceLabel(lang: lang), state: state,
            capL: STStripPart(StreetCopy.powerLeft(left: left, of: StreetMoney.bare(s.amount, cur, decimals: 0), lang: lang),
                              bold: [left]),
            capR: STStripPart(StreetCopy.powerDays(days: s.daysLeft, perDay: perDay, lang: lang), bold: [perDay]))
    }

    /// 没设：刚通电那一刻的样子 —— 整期的天数（稿 11 月「还有 30 天」）、每天 = 1,200 ÷ 天数、20 格全亮、「刚通电」。
    static func sample(currency: String, lang: String = AppLanguage.current, now: Date = StreetClock.now()) -> OnboardingPowerModel {
        let days = max(PeriodEngine.daysInPeriod(containing: now), 1)
        let left = StreetMoney.whole(sampleAmount, currency)
        let perDay = StreetMoney.whole(sampleAmount / Double(days), currency)
        return OnboardingPowerModel(
            powerSet: false, on: PowerEngine.segmentsTotal, pace: OnboardingCopy.justOn(lang: lang), state: .normal,
            capL: STStripPart(StreetCopy.powerLeft(left: left, of: StreetMoney.bare(sampleAmount, currency, decimals: 0), lang: lang),
                              bold: [left]),
            capR: STStripPart(StreetCopy.powerDays(days: days, perDay: perDay, lang: lang), bold: [perDay]))
    }
}
