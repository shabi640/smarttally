//
//  StreetWidgets.swift
//  PayLogWidget · v7 主屏六种 + 锁屏三种（UI-SPEC §3.17；稿图 69 / 70 / 71）
//
//  视图本体在 finance/V7/Screens/Widgets/Shared/（主 App 的 69 / 70 / 71 画廊页用同一套），这里只管：
//  时间线（读 App Group 的 street-widget.json → 推到每个 entry 的时刻）、六个 Widget 的配置、底色与系统边距。
//
//  kind 与家族（字面量在共用的 `StreetWidgetKinds` / `StreetWidgetFamilies`，App 的单测钉着）：
//    · 本月已花（`personal.finance.monthSpend` = 1.0「Spent this month」那张的 kind，K3 用户拍板）：
//        1.0 那张的五种一个不少 —— 主屏小（69 稿）/ 中、锁屏长条（71 稿）/ 圆 / 一行；中、圆、一行是兼容 1.0 补的，
//        稿图没有（内容只用小号 / 长条已有的数）。老用户主屏 / 锁屏上原来那张升级后直接是本月已花；
//    · 街区（`paylog.v7.street`，K3 起的新 kind；之前占着上面那个 1.0 kind）小 = 今天、中 = 街、大 = 街 + 小票；
//    · 记一笔（`paylog.v7.say`）小；钱庄（`paylog.v7.bank`）中；
//    · 锁屏 · 今天（`paylog.v7.lock.today`）一行 / 圆（灯点 + 几张）；锁屏 · 章（`paylog.v7.lock.stamps`）圆。
//      两个圆是两个不同的 kind（简报），锁屏上能同时放。R1 前长条在「锁屏 · 今天」里画今天，现在挪到本月已花。
//  时间线：现在、22:00、次日 00:00（StreetWidgetTimeline.entryDates）；`.atEnd` 后系统再来要。
//  App 写快照后 `WidgetCenter.reloadAllTimelines()`（E7 写入端）。
//  「现在」用 `Date()`：小组件进程里没有 StreetClock（-v7Now 只钉 App 进程）。
//

import WidgetKit
import SwiftUI

// MARK: - 时间线

struct StreetEntry: TimelineEntry {
    let date: Date
    /// 已经推到 `date` 那一刻的快照；nil = App 还没写过（画空态）。
    let snapshot: StreetWidgetSnapshot?
}

struct StreetProvider: TimelineProvider {

    func placeholder(in context: Context) -> StreetEntry {
        StreetEntry(date: Date(), snapshot: StreetWidgetSample.screen69(lang: AppLanguage.current))
    }

    func getSnapshot(in context: Context, completion: @escaping (StreetEntry) -> Void) {
        let now = Date()
        // 系统「添加小组件」画廊里的预览：用稿图那一刻的样子（不推时间，不然日期一变今天就归零了）。
        if context.isPreview {
            completion(StreetEntry(date: now, snapshot: StreetWidgetSample.screen69(lang: AppLanguage.current)))
            return
        }
        completion(Self.entry(at: now, from: StreetWidgetSnapshot.read(), calendar: StreetWidgetClock.calendar))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<StreetEntry>) -> Void) {
        let cal = StreetWidgetClock.calendar
        let snap = StreetWidgetSnapshot.read()
        let entries = StreetWidgetTimeline.entryDates(now: Date(), calendar: cal).map {
            Self.entry(at: $0, from: snap, calendar: cal)
        }
        completion(Timeline(entries: entries, policy: .atEnd))
    }

    static func entry(at date: Date, from snap: StreetWidgetSnapshot?, calendar: Calendar) -> StreetEntry {
        StreetEntry(date: date, snapshot: snap.map { StreetWidgetTimeline.project($0, to: date, calendar: calendar) })
    }
}

// MARK: - 主屏

/// 街区：小 = 今天（69）、中 = 街（69）、大 = 街 + 小票（70）。
struct StreetHomeWidget: Widget {
    /// `paylog.v7.street`（K3 起；1.0 那张的 kind 给了本月已花，见 `StreetMonthWidget`）。
    static let kind = StreetWidgetKinds.street

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: StreetProvider()) { entry in
            StreetHomeEntryView(entry: entry)
        }
        .configurationDisplayName(L("街区", "Street"))
        .description(L("今天几张、收摊了没。中号多五家店和电力，大号多今天的小票和收摊钮。",
                       "Today’s receipts and whether you’ve closed up. Medium adds five shops and power; large adds today’s receipts and the close-up button."))
        .supportedFamilies(StreetWidgetFamilies.street)
        .contentMarginsDisabled()
    }
}

struct StreetHomeEntryView: View {
    let entry: StreetEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if let s = entry.snapshot {
                switch family {
                case .systemMedium: StreetWidgetView(snap: s)
                case .systemLarge: StreetReceiptsWidgetView(snap: s)
                default: TodayWidgetView(snap: s)
                }
            } else {
                EmptyStreetWidgetView(date: entry.date, lang: AppLanguage.current)
            }
        }
        .containerBackground(WG.bg, for: .widget)
    }
}

/// 记一笔（69）：说一句开麦 + 两家最常去的店。
struct StreetSayWidget: Widget {
    static let kind = StreetWidgetKinds.say

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: StreetProvider()) { entry in
            Group {
                if let s = entry.snapshot {
                    SayWidgetView(snap: s)
                } else {
                    EmptyStreetWidgetView(date: entry.date, lang: AppLanguage.current)
                }
            }
            .containerBackground(WG.bg, for: .widget)
        }
        .configurationDisplayName(L("记一笔", "Log"))
        .description(L("说一句就记上；常去的两家店一点就进。", "Say it and it’s logged; your two usual shops are one tap away."))
        .supportedFamilies(StreetWidgetFamilies.say)
        .contentMarginsDisabled()
    }
}

/// 钱庄（70）：进账 · 欠我 · 金库。
struct StreetBankWidget: Widget {
    static let kind = StreetWidgetKinds.bank

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: StreetProvider()) { entry in
            Group {
                if let s = entry.snapshot {
                    BankWidgetView(snap: s)
                } else {
                    EmptyStreetWidgetView(date: entry.date, lang: AppLanguage.current)
                }
            }
            .containerBackground(WG.bg, for: .widget)
        }
        .configurationDisplayName(L("钱庄", "Bank"))
        .description(L("进账、欠我、金库三个柜台；下次工资几号。", "Income, owed to you and the vault; when the next payday is."))
        .supportedFamilies(StreetWidgetFamilies.bank)
        .contentMarginsDisabled()
    }
}

// MARK: - 锁屏

/// 锁屏 · 今天（71）：一行「£81.50 · 4 张 · 还没收摊」（时间上面那一行）、圆（灯点 + 几张）。
/// 长条 R1 起是本月已花（`StreetMonthWidget`），UI-SPEC §3.17：今天的数在时间上面那一行。
struct StreetLockWidget: Widget {
    static let kind = StreetWidgetKinds.lockToday

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: StreetProvider()) { entry in
            StreetLockEntryView(entry: entry)
        }
        .configurationDisplayName(L("今天 · 锁屏", "Today · Lock Screen"))
        .description(L("今天几张、多少钱、收摊了没。", "Today’s receipts, total and whether you’ve closed up."))
        .supportedFamilies(StreetWidgetFamilies.lockToday)
    }
}

struct StreetLockEntryView: View {
    let entry: StreetEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if let s = entry.snapshot {
                switch family {
                case .accessoryInline:
                    // 一行只认 Text；放不下系统会截，给它从长到短三档（ViewThatFits）。
                    ViewThatFits {
                        Text(verbatim: StreetWidgetCopy.lockInline(s))
                        Text(verbatim: StreetWidgetCopy.todayAmount(s) + " · " + StreetWidgetCopy.receipts(s.today.count, s.lang))
                        Text(verbatim: StreetWidgetCopy.todayAmount(s))
                    }
                    .widgetURL(StreetWidgetLinks.street)
                default:
                    ZStack {
                        AccessoryWidgetBackground()
                        LockLampView(snap: s)
                    }
                }
            } else {
                Text(verbatim: "Smart Tally")
            }
        }
        .containerBackground(for: .widget) { Color.clear }
    }
}

/// 本月已花（69 小号 / 71 锁屏长条，R1）：本期到现在花了多少、比上月同期、电力剩（设了才有）；整块 → 账本。
/// K3：kind 是 1.0「Spent this month」那张的（`personal.finance.monthSpend`），家族是 1.0 那五种（`StreetWidgetFamilies.month`）：
/// 老用户主屏 / 锁屏上原来那张，不管放的是哪种大小，升级后都接着是本月已花。中号、锁屏圆、锁屏一行稿图没有，是兼容补的
/// （`MonthMediumWidgetView` / `LockMonthCircleView` / `StreetWidgetCopy.monthInlineCandidates`，只用小号 / 长条已有的数）。
/// 刷新：App 写快照时（记一张、收摊、设电力、月结单…… 写入端听全部事件）`reloadAllTimelines`；
/// 月初 App 没开：时间线 00:00 那条把快照推进新的一期（`StreetWidgetTimeline.project`：£0、第 1 天、不画电力）。
/// 系统画廊预览 / placeholder 用 `StreetWidgetSample.screen69`（£2,098 · 24 天 · +£86 · 电力剩 £318 · 还有 6 天）。
struct StreetMonthWidget: Widget {
    static let kind = StreetWidgetKinds.month

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: StreetProvider()) { entry in
            StreetMonthEntryView(entry: entry)
        }
        .configurationDisplayName(L("本月已花", "Spent this month"))
        .description(L("本月花了多少、比上月同期；设了电力多一条电力。",
                       "This month’s spending against the same point last month; with power set, what’s left."))
        .supportedFamilies(StreetWidgetFamilies.month)
        .contentMarginsDisabled()
    }
}

struct StreetMonthEntryView: View {
    let entry: StreetEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryRectangular, .accessoryCircular, .accessoryInline:
            lockBody.containerBackground(for: .widget) { Color.clear }
        default:
            homeBody.containerBackground(WG.bg, for: .widget)
        }
    }

    /// 主屏：小号（69 稿）/ 中号（K3 兼容补的）；没有快照画空态。
    @ViewBuilder private var homeBody: some View {
        if let s = entry.snapshot {
            if family == .systemMedium {
                MonthMediumWidgetView(snap: s)
            } else {
                MonthWidgetView(snap: s)
            }
        } else {
            EmptyStreetWidgetView(date: entry.date, lang: AppLanguage.current, month: true)
        }
    }

    /// 锁屏：长条（71 稿）/ 圆、一行（K3 兼容补的）；没有快照同「今天 · 锁屏」只写 Smart Tally。
    @ViewBuilder private var lockBody: some View {
        if let s = entry.snapshot {
            switch family {
            case .accessoryInline:
                // 一行只认 Text；放不下系统会截，候选从长到短（同「今天 · 锁屏」那一行的做法）。
                ViewThatFits {
                    ForEach(StreetWidgetCopy.monthInlineCandidates(s), id: \.self) { Text(verbatim: $0) }
                }
                .widgetURL(StreetWidgetLinks.ledger)
            case .accessoryCircular:
                ZStack {
                    AccessoryWidgetBackground()
                    LockMonthCircleView(snap: s)
                }
            default:
                ZStack {
                    AccessoryWidgetBackground()
                    LockRectView(snap: s)
                }
            }
        } else {
            Text(verbatim: "Smart Tally")
        }
    }
}

/// 锁屏 · 章（71）：今天几个章。
struct StreetLockStampsWidget: Widget {
    static let kind = StreetWidgetKinds.lockStamps

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: StreetProvider()) { entry in
            ZStack {
                AccessoryWidgetBackground()
                if let s = entry.snapshot {
                    LockStampsView(snap: s)
                } else {
                    Text(verbatim: "0")
                }
            }
            .containerBackground(for: .widget) { Color.clear }
        }
        .configurationDisplayName(L("章 · 今天", "Stamps today"))
        .description(L("今天盖了几个章。", "How many stamps you’ve earned today."))
        .supportedFamilies(StreetWidgetFamilies.lockStamps)
    }
}
