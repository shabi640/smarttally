//
//  StreetWidgetViews.swift
//  v7 W · 主屏小组件的内容（69 / 70 屏；UI-SPEC §3.17）+ 三种锁屏（71 屏）
//  R1：加「本月已花」小号（`MonthWidgetView`）；锁屏长条换成本月已花（`LockRectView`）。
//  K3：本月已花接过 1.0「Spent this month」的 kind，1.0 那张的五种大小一个不少（`StreetWidgetFamilies.month`）——
//      稿图没有的中号（`MonthMediumWidgetView`）、锁屏圆（`LockMonthCircleView`）、锁屏一行（`StreetWidgetCopy.monthInlineCandidates`）
//      是兼容补的：内容只用小号 / 长条已有的数，样子用稿图现成的 `.wg` / `.lw.circ`。
//
//  ⚠️ 主 App（69 / 70 / 71 画廊页、单测渲染）与小组件 target（PayLogWidget/StreetWidgets.swift）都编它 —— 同一套视图。
//  每个视图只吃一份「推到这一刻」的快照（`StreetWidgetTimeline.project`）；底色、圆角、系统边距不在这里：
//    · 小组件里 `.containerBackground(WG.bg, for: .widget)` + `.contentMarginsDisabled()`（边距用稿图的 12 / 13）；
//    · 画廊里自己铺黑底、切 22 圆角（`WidgetsGalleryTiles.swift` 的 `WGFrame` / `WGLockFrame`）。
//  深链：子区域用 `Link`（中 / 大号的系统能分开点）；整块用 `.widgetURL`（小号只认这一个；App 里它什么都不做）。
//

import SwiftUI
import WidgetKit
import AppIntents

// MARK: - 家族（每个 kind 支持哪几种大小；kind 见 `StreetWidgetKinds`）

enum StreetWidgetFamilies {
    /// 本月已花：= 1.0「Spent this month」（`4f076eb2:PayLogWidget/MonthSpendWidget.swift` 的 `supportedFamilies`）五种，
    /// ⛔ 少一种，老用户放着的那种就变「不可用」。稿图只有小号（69）和长条（71）。
    static let month: [WidgetFamily] = [.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline]
    /// 街区：小 = 今天、中 = 街、大 = 街 + 小票。
    static let street: [WidgetFamily] = [.systemSmall, .systemMedium, .systemLarge]
    static let say: [WidgetFamily] = [.systemSmall]
    static let bank: [WidgetFamily] = [.systemMedium]
    /// 锁屏 · 今天：一行 + 圆（灯点 + 几张）。
    static let lockToday: [WidgetFamily] = [.accessoryInline, .accessoryCircular]
    static let lockStamps: [WidgetFamily] = [.accessoryCircular]
}

// MARK: - 今天（小）

/// 69 · 今天：TODAY · 11.24 · 灯点（收摊了亮）· £49.50 · 3 张 · 3 章 · 章方块 · 还没收摊 · 22:00 能收；整块 → 街区。
struct TodayWidgetView: View {
    let snap: StreetWidgetSnapshot

    var body: some View {
        // 补一 + 收尾（题 599 A）：148 高（最小那档）放不下时逐级往下走，每一级放得下就停（0 = 原样；
        // 1 = 先把几处空白收 2 点、第二行缩到 9 号（保持一行，⛔ 不许折成两行：英文 148 宽 10 号放不下一行，所以不单列「只收空白」那一级）；
        // 2 / 3 = 再把大数缩到 34 / 28 号）
        WGHeightTiers(levels: Self.levels) { (level: Int) in content(level) }
            .widgetURL(StreetWidgetLinks.street)
    }

    static let levels = 4

    /// 收紧的空白（点）：大数上面 8 → 6、勾勾上面 8 → 6、收摊那行上面 8 → 6（共 6 点，大数下面的 4 不动）。0 级（原样）不收。
    static func gaps(level: Int) -> (amountTop: CGFloat, marksTop: CGFloat, closeTop: CGFloat) {
        level == 0 ? (8, 8, 8) : (6, 6, 6)
    }

    private func content(_ level: Int) -> some View {
        let en = StreetWidgetCopy.isEnglish(snap.lang)
        let amount = StreetWidgetCopy.todayAmount(snap)
        let types = Array(Self.amountTypes.dropFirst(max(0, level - 1)))
        let gap = Self.gaps(level: level)
        return VStack(alignment: .leading, spacing: 0) {
            WGHeader(StreetWidgetCopy.todayHeader(snap), english: en) {
                WGLampDot(lit: snap.today.closed)
            }
            WGFitVariantText(variants: WGVariants.amount(amount, bare: StreetWidgetMoney.stripSymbol(amount, snap.today.currency), types: types), color: WG.ink).privacySensitive()
                .padding(.top, gap.amountTop)
            WGDotFold(StreetWidgetCopy.todayCounts(snap), .mono(level == 0 ? 10 : 9, lh: 1.5), color: WG.ink2)
                .padding(.top, 4)
            WGMarks(n: snap.today.stamps)
                .padding(.top, gap.marksTop)
            WGDotFold(StreetWidgetCopy.closeLine(snap), .mono(10, lh: 1.5), color: closeColor)
                .padding(.top, gap.closeTop)
        }
    }

    /// `.wg .n { Anton 40px; .01em }`；钱数长了换小一号（132pt 宽放得下 40pt 的「£999.99」，再长就 34 / 28 / 24）。
    static let amountTypes: [STType] = [.display(40, lh: 1, em: 0.01), .display(34, lh: 1, em: 0.01),
                                        .display(28, lh: 1, em: 0.01), .display(24, lh: 1, em: 0.01)]

    /// 白天灰字；22:00–24:00 没收变橙（UI-SPEC §3.8「晚上 · 标签变橙」）；收了荧光黄。
    private var closeColor: Color {
        if snap.today.closed { return ST.Color.lime }
        return StreetWidgetCopy.isCloseDue(snap) ? ST.Color.orange : WG.ink2
    }
}

// MARK: - 记一笔（小）

/// 69 · 记一笔：SAY · 记一笔 · 掌 ·「说一句」大钮（开麦 → 掌柜带路 07）· 两家最常去的店（→ 进店 06）。
/// 小号系统只认一个 `widgetURL`（整块 → 开麦）；两块招牌的 `Link` 在系统肯分开点的地方生效（画廊里一定生效）。
/// 稿图里两块招牌的下沿被小组件的底边切掉（158 高放不下 26 + 10 + 44 + 10 + 60），照稿画、不压缩。
struct SayWidgetView: View {
    let snap: StreetWidgetSnapshot

    var body: some View {
        let en = StreetWidgetCopy.isEnglish(snap.lang)
        VStack(alignment: .leading, spacing: 0) {
            WGHeader(StreetWidgetCopy.sayHeader(snap.lang), english: en) {
                WGAvatar(text: StreetWidgetCopy.keeperAvatar(snap.lang))
            }
            Link(destination: StreetWidgetLinks.keeperMic) {
                WGBigButton(title: StreetWidgetCopy.sayButton(snap.lang))
            }
            .padding(.top, 10)
            WGShopRow(shops: StreetWidgetTimeline.frequentTwo(snap), currency: snap.today.currency, lang: snap.lang,
                      caption: StreetWidgetCopy.enterShop(snap.lang)) { StreetWidgetLinks.pay($0.id) }
                .padding(.top, 10)
        }
        .wgRoot()
        .widgetURL(StreetWidgetLinks.keeperMic)
    }
}

// MARK: - 街（中）

/// 69 · 街：左 £49.50 · 3 张 · 本月 £2,098 · 比上月同期 +£86（→ 街区）；右 五家店的小招牌（今天来过的亮，→ 那家店）；
/// 底 电力条（设了才有，→ 街区）。`.two { grid 118px 1fr; gap 14 }`。
/// 英文三行左栏 + 电力在 158 高里放不下 ⇒ `ViewThatFits` 退一档（去掉「比上月同期」那行）。
struct StreetWidgetView: View {
    let snap: StreetWidgetSnapshot
    /// 右边几家（简报：五家；街上的顺序取前五）。
    static let shopsShown = 5

    var body: some View {
        // 每档自己按理想高度排（fixedSize），ViewThatFits 拿它和小组件的高比；最后一档放不下也贴顶、从底边裁
        ViewThatFits(in: .vertical) {
            content(withDelta: true).fixedSize(horizontal: false, vertical: true)
            content(withDelta: false).fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.leading)
        .padding(.vertical, WG.padV)
        .padding(.horizontal, WG.padH)
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
        .widgetURL(StreetWidgetLinks.street)
    }

    private func content(withDelta: Bool) -> some View {
        let en = StreetWidgetCopy.isEnglish(snap.lang)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 14) {
                Link(destination: StreetWidgetLinks.street) {
                    VStack(alignment: .leading, spacing: 0) {
                        WGHeader(StreetWidgetCopy.streetHeader(snap.lang), english: en)
                        WGFitVariantText(variants: WGVariants.amount(StreetWidgetCopy.todayAmount(snap),
                                                                     bare: StreetWidgetMoney.stripSymbol(StreetWidgetCopy.todayAmount(snap), snap.today.currency),
                                                                     types: [.display(34, lh: 1, em: 0.01), .display(28, lh: 1, em: 0.01), .display(24, lh: 1, em: 0.01), .display(20, lh: 1, em: 0.01)]),
                                         color: WG.ink).privacySensitive()
                            .padding(.top, 8)
                        VStack(alignment: .leading, spacing: 0) {
                            WGDotFold(StreetWidgetCopy.streetMonthLine(snap), .mono(10, lh: 1.5), color: WG.ink2).privacySensitive()
                            if withDelta, let delta = StreetWidgetCopy.streetDeltaLine(snap) {
                                // 位数多（宽四）：一行放不下（英镑版是一行）→ 去符号 → 缩（10 → 9 → 8）
                                WGFitVariantText(variants: MonthMediumWidgetView.deltaVariants(delta, snap.today.currency), color: WG.ink2).privacySensitive()
                            }
                        }
                        .padding(.top, 4)
                    }
                    .frame(width: 118, alignment: .leading)
                    .multilineTextAlignment(.leading)   // Link 的标签默认把多行字居中
                }
                VStack(alignment: .leading, spacing: 0) {
                    WGHeader(candidates: StreetWidgetCopy.litHeaderCandidates(snap.lang), english: en) {
                        WGKText(StreetWidgetCopy.shopCount(snap.shopCount, snap.lang), english: en)
                    }
                    WGShopRow(shops: Array(snap.shops.prefix(Self.shopsShown)), currency: snap.today.currency,
                              lang: snap.lang) { StreetWidgetLinks.shop($0.id) }
                        .padding(.top, 10)
                }
            }
            if let power = snap.power {
                Link(destination: StreetWidgetLinks.street) {
                    WGPowerMini(power: power, currency: snap.today.currency, lang: snap.lang)
                }
                .padding(.top, 10)
            }
        }
    }
}

// MARK: - 街 + 小票（大）

/// 70 · 街 + 小票：页眉（11.24 TUE · 第 24 天 · 1,318 章）· 今天金额 · 七家店 · 今天的小票三行（→ 那张小票）·
/// 底部收摊钮（22:00–24:00 亮，→ `CloseTodayFromWidgetIntent`：App 起来后直接收摊并显示 04；没到点 / 收过了 → 街区）。
struct StreetReceiptsWidgetView: View {
    let snap: StreetWidgetSnapshot
    var calendar: Calendar = StreetWidgetClock.calendar
    /// 七家（UI-SPEC §3.17）。
    static let shopsShown = 7

    /// 大数右边那行：整句的 10 / 9 / 8 号（原来的三档）→ 8 号去掉状态词 → 8 号只留前半句（宽三）。
    static func largeSubVariants(_ snap: StreetWidgetSnapshot) -> [WGVariants.Variant] {
        let sizes: [STType] = [.mono(10, lh: 1.5), .mono(9, lh: 1.5), .mono(8, lh: 1.5)]
        let cands = StreetWidgetCopy.largeSubCandidates(snap)
        return sizes.map { WGVariants.Variant(text: cands[0], type: $0) } + cands.dropFirst().map { WGVariants.Variant(text: $0, type: sizes[2]) }
    }

    var body: some View {
        let en = StreetWidgetCopy.isEnglish(snap.lang)
        let canClose = StreetWidgetCopy.isCloseDue(snap)
        VStack(alignment: .leading, spacing: 0) {
            WGHeader(StreetWidgetCopy.largeHeader(snap), english: en) {
                WGKText(StreetWidgetCopy.totalStamps(snap), english: en)
            }
            Link(destination: StreetWidgetLinks.street) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    STText(StreetWidgetCopy.todayAmount(snap), .display(40, lh: 1, em: 0.01), color: WG.ink).privacySensitive()
                        .lineLimit(1)
                        .fixedSize()
                    WGFitVariantText(variants: Self.largeSubVariants(snap), color: WG.ink2).privacySensitive()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.top, 8)
            WGShopRow(shops: Array(snap.shops.prefix(Self.shopsShown)), currency: snap.today.currency,
                      lang: snap.lang) { StreetWidgetLinks.shop($0.id) }
                .padding(.top, 10)
            WGReceiptRows(receipts: snap.receipts, lang: snap.lang, calendar: calendar)
                .padding(.top, 8)
            Group {
                if canClose {
                    // 收摊走 App Intent（fix10）：深链 paylog://close 已不再收，别的 App 也按不到这颗钮。
                    Button(intent: CloseTodayFromWidgetIntent()) {
                        WGCloseButton(title: StreetWidgetCopy.closeButton(snap), on: true)
                    }
                    .buttonStyle(.plain)
                } else {
                    Link(destination: StreetWidgetLinks.street) {
                        WGCloseButton(title: StreetWidgetCopy.closeButton(snap), on: false)
                    }
                }
            }
            .padding(.top, 10)
        }
        .wgRoot()
        .widgetURL(StreetWidgetLinks.street)
    }
}

// MARK: - 钱庄（中）

/// 70 · 钱庄：BANK · 钱庄 · 下次工资 12.20；三个柜台 进账 £3,404 · 欠我 £286 · 金库 £2,150（各自 → 钱庄那一页）。
struct BankWidgetView: View {
    let snap: StreetWidgetSnapshot
    var calendar: Calendar = StreetWidgetClock.calendar

    var body: some View {
        let en = StreetWidgetCopy.isEnglish(snap.lang)
        let b = snap.bank
        VStack(alignment: .leading, spacing: 0) {
            WGHeader(StreetWidgetCopy.bankHeader(snap.lang), english: en) {
                if let payday = StreetWidgetCopy.payday(snap, calendar) { WGKText(payday, english: en) }
            }
            HStack(alignment: .top, spacing: 8) {
                Link(destination: StreetWidgetLinks.bank(.income)) {
                    WGCounter(labels: [StreetWidgetCopy.incomeLabel(snap), L("进账", "INCOME", snap.lang)],
                              amount: StreetWidgetMoney.whole(b.income, b.currency),
                              bareAmount: StreetWidgetMoney.stripSymbol(StreetWidgetMoney.whole(b.income, b.currency), b.currency),
                              lines: StreetWidgetCopy.incomeSourceLines(snap), english: en, code: b.currency)
                }
                Link(destination: StreetWidgetLinks.bank(.ious)) {
                    let ious = StreetWidgetCopy.iouCounter(snap)
                    WGCounter(labels: [ious.label], amount: ious.amount,
                              bareAmount: StreetWidgetMoney.stripSymbol(ious.amount, b.currency),
                              lines: StreetWidgetCopy.withBareLines(ious.lines, b.currency), english: en, code: b.currency)
                }
                Link(destination: StreetWidgetLinks.bank(.vault)) {
                    WGCounter(labels: [StreetWidgetCopy.vaultLabel(snap.lang)],
                              amount: StreetWidgetMoney.whole(b.vault, b.currency),
                              bareAmount: StreetWidgetMoney.stripSymbol(StreetWidgetMoney.whole(b.vault, b.currency), b.currency),
                              lines: StreetWidgetCopy.withBareLines(StreetWidgetCopy.vaultLinesStacked(snap), b.currency), english: en, code: b.currency)
                }
            }
            .fixedSize(horizontal: false, vertical: true)   // 三个柜台一样高（CSS grid 的 stretch）
            .padding(.top, 10)
        }
        .wgRoot()
        .widgetURL(StreetWidgetLinks.bank(.ious))
    }
}

// MARK: - 本月已花（小，R1）

/// 69 · 本月已花：MONTH · 本月已花 · £2,098 · 24 天 · 比上月同期 +£86 · 电力条（设了才有）· 电力剩 £318 · 还有 6 天；整块 → 账本。
/// kit.css `.wg.s.month`：.k → .n（Anton 40，margin-top 8）→ .s1（10px/1.5，margin-top 4）→ `.wg.month .pwrm`（margin-top 10）。
/// 第二行英文放不下一行就折（png-en 69：「24 days · +£86 vs / last month」）；内容照 `wgRoot` 贴顶排。
/// 什么时候变：记一张、收摊（写快照的事件）、月初（时间线 00:00 那条把快照推进新的一期：£0、第 1 天、不画电力，等 App 写新快照）。
struct MonthWidgetView: View {
    let snap: StreetWidgetSnapshot

    /// 大数的几档：带符号的四档字号 → 去掉符号的四档（宽三）。
    static func amountVariants(_ snap: StreetWidgetSnapshot) -> [WGVariants.Variant] {
        WGVariants.amount(StreetWidgetCopy.monthAmount(snap), bare: StreetWidgetMoney.stripSymbol(StreetWidgetCopy.monthAmount(snap), snap.month.currency),
                          types: TodayWidgetView.amountTypes)
    }

    /// 第二行的候选：整句 → 去掉币种符号（宽四；没有符号可去就只有整句）。
    static func subCandidates(_ snap: StreetWidgetSnapshot) -> [String] {
        let full = StreetWidgetCopy.monthSub(snap)
        let bare = StreetWidgetMoney.stripSymbol(full, snap.month.currency)
        return bare == full ? [full] : [full, bare]
    }

    var body: some View {
        // 补一 + 收尾（题 599 A）：148 高（最小那档）放不下时逐级往下走，每一级放得下就停
        // （0 = 原样；1 = 先把几处空白收 2–4 点，字和币种都不动；2 = 电力行去符号缩到 8 号；3 = 缩到 7 号，放得下就一行）
        WGHeightTiers(levels: Self.levels) { (level: Int) in content(level) }
            .widgetURL(StreetWidgetLinks.ledger)
    }

    static let levels = 4

    /// 收紧的空白（点）：抬头下面 8 → 6、大数下面 4 → 2、电力那块上面 10 → 6（共 8 点）。0 级（原样）不收。
    static func gaps(level: Int) -> (amountTop: CGFloat, subTop: CGFloat, powerTop: CGFloat) {
        level == 0 ? (8, 4, 10) : (6, 2, 6)
    }

    private func content(_ level: Int) -> some View {
        let en = StreetWidgetCopy.isEnglish(snap.lang)
        let gap = Self.gaps(level: level)
        return VStack(alignment: .leading, spacing: 0) {
            WGHeader(StreetWidgetCopy.monthHeader(snap), english: en)
            WGFitVariantText(variants: Self.amountVariants(snap), color: WG.ink).privacySensitive()
                .padding(.top, gap.amountTop)
            // 位数多（宽四）：整句放不下（三行，比英镑版多一行）→ 去掉币种符号（大数没带、电力那行仍带着，同一块里别处有币种）
            WGDotFoldChain(texts: Self.subCandidates(snap), type: .mono(10, lh: 1.5), color: WG.ink2).privacySensitive()
                .padding(.top, gap.subTop)
            if let power = snap.power {
                WGMonthPower(power: power, currency: snap.month.currency, lang: snap.lang, maxLines: en ? 2 : 1, minTier: level <= 1 ? 0 : level)
                    .padding(.top, gap.powerTop)
            }
        }
    }
}

// MARK: - 本月已花（中，K3：兼容 1.0 补的）

/// 本月已花 · 中号：1.0「Spent this month」有中号，老用户主屏上放着的那张要接得上；**稿图没有中号本月已花**。
/// 内容 = 小号那一套（⛔ 不加新的数）：.k MONTH · 本月已花；左 £2,098 + 两行小字「24 天」「比上月同期 +£86」
/// （= 小号第二行在「 · 」处断开，同街（中）左栏那两行的断法）；右 电力条 + 电力剩 £318 · 还有 6 天（设了才有，没设右边空着）。
/// 排法照稿图中号的 `.wg.m .two { grid 118px 1fr; gap 14; align-items start }`（左栏宽同街（中））；
/// 抬头横跨整宽（同钱庄 `.wg.m.bank` 的 .k），所以右栏的电力条和左栏的大数同一条上沿。整块 → 账本。
struct MonthMediumWidgetView: View {
    let snap: StreetWidgetSnapshot
    /// `.wg.m .two` 左栏宽（kit.css 669）。
    static let leftWidth: CGFloat = 118

    /// 「比上月同期 +£118」一行的几档：带符号 10 号（原样）→ 去符号 10 / 9 / 8 号（宽四，位数多时才会走到）。
    static func deltaVariants(_ delta: String, _ currency: String) -> [WGVariants.Variant] {
        WGVariants.amount(delta, bare: StreetWidgetMoney.stripSymbol(delta, currency), types: [.mono(10, lh: 1.5)], bareExtra: [.mono(9, lh: 1.5), .mono(8, lh: 1.5)])
    }

    var body: some View {
        let en = StreetWidgetCopy.isEnglish(snap.lang)
        VStack(alignment: .leading, spacing: 0) {
            WGHeader(StreetWidgetCopy.monthHeader(snap), english: en)
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 0) {
                    WGFitVariantText(variants: MonthWidgetView.amountVariants(snap), color: WG.ink).privacySensitive()
                    VStack(alignment: .leading, spacing: 0) {
                        STText(StreetWidgetCopy.monthDays(snap), .mono(10, lh: 1.5), color: WG.ink2).privacySensitive()
                        if let delta = StreetWidgetCopy.streetDeltaLine(snap) {
                            // 位数多（宽四）：一行放不下（英镑版是一行）→ 去符号 → 缩（10 → 9 → 8），不折成两行
                            WGFitVariantText(variants: Self.deltaVariants(delta, snap.month.currency), color: WG.ink2).privacySensitive()
                        }
                    }
                    .padding(.top, 4)
                }
                .frame(width: Self.leftWidth, alignment: .leading)
                if let power = snap.power {
                    WGMonthPower(power: power, currency: snap.month.currency, lang: snap.lang)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Spacer(minLength: 0)
                }
            }
            .padding(.top, 8)
        }
        .wgRoot()
        .widgetURL(StreetWidgetLinks.ledger)
    }
}

// MARK: - 锁屏（71）：一行 / 两个圆 / 一个长

/// 锁屏圆 · 灯：灯点 + 几张；→ 街区。背景由外面给（小组件 AccessoryWidgetBackground、画廊 `WGGallery.lockPlate`）。
/// 灯什么时候亮：照 71 稿 —— 22:00 还没收摊、今天 4 张时灯是亮的 ⇒ 今天来过（有小票）就亮，同街上「今天来过的亮灯」；
/// （「今天」小号那颗按 UI-SPEC §3.17 是「收摊了亮」，两颗灯说的不是一件事，W-NOTES 里写了。）灭的画成空框。
/// `.lw.circ { 64×64; column; gap 2 }`、`small { 400 8px/1 mono; .1em; #BDBDB5 }`、`.lampdot { 14×14 }`。
struct LockLampView: View {
    let snap: StreetWidgetSnapshot
    var body: some View {
        VStack(spacing: 2) {
            WGLampDot(lit: Self.isLit(snap), side: 14, outlineWhenOff: true)
            WGFitText(text: StreetWidgetCopy.receipts(snap.today.count, snap.lang),
                      types: [.mono(8, lh: 1, em: 0.1), .mono(7, lh: 1, em: 0.04), .mono(6, lh: 1)],
                      color: WG.ink2, alignment: .center)
        }
        .padding(.horizontal, 3)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .widgetURL(StreetWidgetLinks.street)
    }

    static func isLit(_ s: StreetWidgetSnapshot) -> Bool { s.today.count > 0 }
}

/// 锁屏圆 · 章：今天几个章 + 「章 · 今天」；→ 告示。`b { Anton 22px/1 }`。
struct LockStampsView: View {
    let snap: StreetWidgetSnapshot
    var body: some View {
        VStack(spacing: 2) {
            STText("\(snap.today.stamps)", .display(22, lh: 1), color: WG.ink)
            STText(StreetWidgetCopy.lockStampsCaption(snap.lang), .mono(8, lh: 1, em: 0.1), color: WG.ink2)
                .multilineTextAlignment(.center)
                .lineLimit(2)
        }
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .widgetURL(StreetWidgetLinks.board)
    }
}

/// 锁屏圆 · 本月已花（K3：兼容 1.0 补的 —— 1.0「Spent this month」有锁屏圆；**稿图没有这一块**）。
/// 用 71 稿圆的那一套（`.lw.circ`，同上面「5 · 章 · 今天」：`b { Anton 22px/1 }` + `small { 8px mono .1em #BDBDB5 }`）：
/// 大字 = 本月已花的数（= 长条第二行 `monthAmount`），小字 =「本月已花」/ "this month"（标签，不带新的数）。
/// 钱多了大字放不下就退 18 / 15 / 12（`WGFitText`）。整块 → 账本。
struct LockMonthCircleView: View {
    let snap: StreetWidgetSnapshot
    var body: some View {
        VStack(spacing: 2) {
            WGFitVariantText(variants: WGVariants.amount(StreetWidgetCopy.monthAmount(snap),
                                                         bare: StreetWidgetMoney.stripSymbol(StreetWidgetCopy.monthAmount(snap), snap.month.currency),
                                                         types: [.display(22, lh: 1), .display(18, lh: 1), .display(15, lh: 1), .display(12, lh: 1)]),
                             color: WG.ink, alignment: .center).privacySensitive()
            WGFitText(text: StreetWidgetCopy.monthCircleCaption(snap),
                      types: [.mono(8, lh: 1, em: 0.1), .mono(7, lh: 1, em: 0.04), .mono(6, lh: 1)],
                      color: WG.ink2, alignment: .center)
        }
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .widgetURL(StreetWidgetLinks.ledger)
    }
}

/// 锁屏长条（R1 换成本月已花，UI-SPEC §3.17「锁屏 · 长」）：MONTH · 本月已花 · £2,130 · 比上月同期 +£118 · 电力剩 £286；→ 账本。
/// 今天的数在时间上面那一行（`accessoryInline`，`StreetLockWidget`）。
/// `.lw.rect { 170×64; column; align start; center; padding 0 12; gap 3 }`、`small { 8px mono .16em lime }`、`b { Anton 20 }`、`span { 9px/1.3 mono #BDBDB5 }`
/// （第三行稿图中英都折成两行：「比上月同期 +£118 · 电力剩 / £286」「+£118 vs last month · / power £286 left」）。
struct LockRectView: View {
    let snap: StreetWidgetSnapshot
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            WGFitText(text: StreetWidgetCopy.monthHeader(snap),
                      types: [.mono(8, lh: 1, em: 0.16), .mono(8, lh: 1, em: 0.06), .mono(7, lh: 1)], color: ST.Color.lime)
            WGFitVariantText(variants: WGVariants.amount(StreetWidgetCopy.monthAmount(snap),
                                                         bare: StreetWidgetMoney.stripSymbol(StreetWidgetCopy.monthAmount(snap), snap.month.currency),
                                                         types: [.display(20, lh: 1), .display(17, lh: 1), .display(14, lh: 1)]),
                             color: WG.ink).privacySensitive()
            WGDotFoldChain(texts: StreetWidgetCopy.lockRectLineCandidates(snap), type: .mono(9, lh: 1.3), color: WG.ink2, fallbackLineLimit: 2).privacySensitive()
        }
        .multilineTextAlignment(.leading)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .widgetURL(StreetWidgetLinks.ledger)
    }
}

// MARK: - 没有快照（App 还没开过 / 读不出来）

/// 主屏共用的空态：TODAY · 日期 · £0 · 「打开 Smart Tally 开街」；整块 → 街区。
/// `month` = 本月已花那张（R1）：抬头换成「MONTH · 本月已花」、不画灯（没有快照就不知道结账日，按自然月叫）。
struct EmptyStreetWidgetView: View {
    let date: Date
    let lang: String
    var calendar: Calendar = StreetWidgetClock.calendar
    var month: Bool = false

    var body: some View {
        let en = StreetWidgetCopy.isEnglish(lang)
        VStack(alignment: .leading, spacing: 0) {
            if month {
                WGHeader(StreetWidgetCopy.monthHeader(billingDay: 1, lang: lang), english: en)
            } else {
                WGHeader("TODAY · " + String(StreetWidgetClock.dayLabel(date, calendar).prefix(5)), english: en) {
                    WGLampDot(lit: false)
                }
            }
            // 没有快照就不知道主币种：先按系统地区的币种印「0」（英国 = £0）
            STText(StreetWidgetMoney.whole(0, Locale.current.currency?.identifier ?? "GBP"), .display(40, lh: 1, em: 0.01), color: WG.ink).privacySensitive()
                .padding(.top, 8)
            STText(StreetWidgetCopy.emptyHint(lang), .mono(10, lh: 1.5), color: WG.ink2)
                .padding(.top, 4)
        }
        .wgRoot()
        .widgetURL(month ? StreetWidgetLinks.ledger : StreetWidgetLinks.street)
    }
}
