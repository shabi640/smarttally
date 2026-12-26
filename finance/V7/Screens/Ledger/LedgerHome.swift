//
//  LedgerHome.swift
//  finance · v7 屏幕组 U4 —— CH·03 账本（频道根页；10 屏 · 结账日不是 1 号时就是 63 屏）
//
//  screens.html 10-ledger / 63-ledger-period 的组装顺序：
//    chh（CH·03 账本 · 副标题 · 右上放大镜 → 31）→ wall（本期一天一格，6 列）→ strip（N 天 · 合计 │ 收摊 · 漏 │ 电力剩 / 最大）
//    → drawers（近 12 个月 → 51 · 鞋盒 → 65 · 保修柜 → 67）→ sec（往月的月结单 · 架上 N 张）→ stmts（一张张月结单 → 11）。
//  点一格（UI-SPEC §3.13 写的是「一格 → 01」，简报要「那天的小票」）：就地展开那一天的小票（墙和条下面一张小票，行 → 14），
//  过去没收摊的那天多一颗「收摊 11.23」（→ 收摊 + 04 日结单）；再点一次收起。⚠️ 简报建议的「底部弹层」要总控给 `STSheet` 加一档，
//  合流前先就地展开（U4-NOTES ⑥ 写了加档的现成语句）。
//  数据每次重画现取（`LedgerHomeModel.load`）；库存了东西（`ModelContext.didSave`）或回前台就重画一次。
//

import SwiftUI
import SwiftData

struct LedgerHome: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase

    /// 库存了东西就 +1（只用来让 body 重算）。
    @State private var dataVersion = 0
    /// 就地展开的那一天。
    @State private var openDay: String?

    var body: some View {
        let _ = dataVersion
        let m = LedgerHomeModel.load(context: context)
        STPage {
            LedgerHeader(subs: m.headerSubs) { router.push(.search(nil)) }
            STWall(days: m.wall) { i in tap(i, m) }
            STStrip(m.strip)
            if let key = openDay, let day = m.day(key) {
                LedgerDayCard(day: day, onReceipt: { router.push(.receipt($0)) }, onClose: { close(day.dayKey) })
            }
            STDrawers(items: [
                STDrawerItem(m.trendTitle, small: m.trendSmall) { router.push(.trend) },
                STDrawerItem(L("鞋盒 · 报税", "Shoebox · Tax"), small: m.shoeboxSmall) { router.push(.taxbox) },
                STDrawerItem(L("保修柜", "Warranties"), small: m.warrantySmall) { router.push(.warranties) },
            ])
            STSectionHeader(m.shelfTitle, right: m.shelfCount)
            if m.cards.isEmpty {
                STNote(L("第一期过完、收了最后一天的摊，月结单就打出来放在这儿。",
                         "When the first period ends and its last day is closed up, the statement lands here."))
            } else {
                LedgerShelf(cards: m.cards) { c in router.push(.statement(periodKey: c.periodKey, currency: c.currency)) }
            }
        }
        .onLedgerDataChange { dataVersion &+= 1 }
        // 回前台重画一次；切回账本频道时取走掌柜「打开那天 ›」放的那一天（AI 接口批 B1）。
        // 两件事并在同一个 onChange 上（值 = 前后台 + 频道）：频道切换不会让根页再 onAppear（四个频道常驻、只换透明度），
        // 而多加 / 换修饰符会加深视图类型（2026-11-11 Debug 模拟器构建量 .o 峰值：原文件 21,664 B，换成 `.task(id:)` 那一版 28,848 B，
        // 现在这一版 21,664 B），所以不另加。
        // iPhone Duo（D5b）：两格时右格已经是账本根页，再来一次「打开那天」不改频道 ⇒ 值里多一格「请求序号」，两格时才读（一格恒 0，见 `LedgerHomeWake.current`）；
        // 还是同一个 onChange、同一个值类型，只多一个字段。
        .onChange(of: LedgerHomeWake.current(phase: scenePhase, router: router)) { old, new in
            if new.phase == .active && old.phase != .active { dataVersion &+= 1 }
            if new.shouldTakeOpenDay(after: old) { takeOpenDay() }
        }
        .onAppear { takeOpenDay() }
    }

    /// 取走「展开哪一天」：稿图 prepare 的 `LedgerMockupState.openDay`，以及掌柜「打开那天 ›」放的 `AssistantPrefill.ledgerOpenDay`。取走即清。
    private func takeOpenDay() {
        if let key = Self.takeOpenDayKey() { openDay = key }
    }

    /// `takeOpenDay` 的纯部分（单测直接调）：两个槽都取走并清掉；两个都有时掌柜放的那个赢（和原来两个 `if` 先稿图、后掌柜、后赋值的赢一样）。
    /// 清 `AssistantPrefill.ledgerOpenDay` 不会让请求序号 +1（只有放进一天才加），所以取走不会再触发一次。
    @MainActor static func takeOpenDayKey() -> String? {
        var key: String?
        if let mock = LedgerMockupState.openDay {
            LedgerMockupState.openDay = nil
            key = mock
        }
        if let asked = AssistantPrefill.ledgerOpenDay {
            AssistantPrefill.ledgerOpenDay = nil
            key = asked
        }
        return key
    }

    private func tap(_ index: Int, _ m: LedgerHomeModel) {
        guard m.days.indices.contains(index) else { return }
        let day = m.days[index]
        guard day.state != .future && day.state != .beforeOpen else { return }
        openDay = openDay == day.dayKey ? nil : day.dayKey
    }

    /// 补收那一天：收摊 → 04 日结单覆盖层。
    /// TODO(U1 合流)：换成 `StreetActions.closeDay(dayKey:)`（同一个动作函数，带震动）。
    private func close(_ dayKey: String) {
        do {
            _ = try DayCloseEngine.close(dayKey: dayKey, context: context)
            openDay = nil
            router.show(.dayClosed(dayKey: dayKey))
        } catch {
            #if DEBUG
            print("⚠️ 账本补收 \(dayKey) 失败：\(error)")
            #endif
        }
    }
}

/// `LedgerHome` 的 onChange 看的那一个值：前后台 + 当前频道（见那一处的注释）+ 两格时的「打开那天」请求序号。
struct LedgerHomeWake: Equatable {
    var phase: ScenePhase
    var channel: STChannel
    /// 「打开那天」的请求序号（iPhone Duo · D5b）：两格时 = `AssistantPrefill.ledgerOpenDayRequest.serial`，一格恒 0。
    var openRequest: Int = 0

    /// 从环境读出这一刻的值。一格那一支只读 `router.arrangement` 与 `router.channel`（`channel` 的一格分支本来就读 `arrangement`），不读序号 ⇒
    /// 手机上这个值和原来 `LedgerHomeWake(phase:channel:)` 逐个字段相同、观察的依赖也相同。
    @MainActor static func current(phase: ScenePhase, router: AppRouter) -> LedgerHomeWake {
        LedgerHomeWake(phase: phase, channel: router.channel,
                       openRequest: router.arrangement == .dual ? AssistantPrefill.ledgerOpenDayRequest.serial : 0)
    }

    /// 这一次变化要不要去取「打开那天」：切进账本频道（原来的判据，一格逐字照旧），或两格时又来了一条新请求（序号变了）。
    func shouldTakeOpenDay(after old: LedgerHomeWake) -> Bool {
        (channel == .ledger && old.channel != .ledger) || openRequest != old.openRequest
    }
}

/// 页眉：CH·03 账本 + 副标题 + 右上放大镜（→ 31）。副标题取第一种放得下的写法（`LedgerWall.headerSubVariants`），
/// 免得放大镜被挤到竖栏底下（63 屏稿图的毛病）。
struct LedgerHeader: View {
    var subs: [String]
    var onSearch: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            ForEach(Array(subs.enumerated()), id: \.offset) { _, sub in
                STChannelHeader(no: "03", title: L("账本", "Ledger"), sub: sub) {
                    STSquareButton(icon: "search", label: L("搜索", "Search"), action: onSearch)
                }
            }
        }
    }
}

/// 架上的月结单（.stmts）：一张张纸白长条，点一张进 11。
struct LedgerShelf: View {
    var cards: [LedgerHomeModel.Card]
    var onTap: (LedgerHomeModel.Card) -> Void

    var body: some View {
        STStatementShelf {
            ForEach(cards) { c in
                STStatementCard(month: c.month, sub: c.sub, total: c.total, note: c.note, full: c.full, held: c.held) {
                    onTap(c)
                }
            }
        }
    }
}

/// 点一格就地展开的那一天：一张小票（几点、商家、店 · 备注、金额），过去没收摊的多一颗「收摊 11.23」。
struct LedgerDayCard: View {
    var day: LedgerHomeModel.Day
    var onReceipt: (UUID) -> Void
    var onClose: () -> Void

    var body: some View {
        let lang = AppLanguage.current
        let label = PeriodEngine.monthDot(day.date)
        let rows = day.receipts.map { LedgerDayCard.row($0, threshold: day.threshold, lang: lang) }
        let n = day.receipts.count
        STFlow {
            if rows.isEmpty {
                STReceipt(head: "\(label) · \(LedgerDayCard.stateText(day, lang: lang))", headR: L("0 张", "0 receipts", lang),
                          lines: [(L("小票", "Receipts", lang), L("这天一张都没有", "none that day", lang))])
            } else {
                STReceipt(head: "\(label) · \(LedgerDayCard.stateText(day, lang: lang))",
                          headR: L("\(n) 张", n == 1 ? "1 receipt" : "\(n) receipts", lang),
                          rows: rows, total: ("TOTAL", LedgerFormat.exact(day.total, day.currency)),
                          onTapRow: { r in if let id = UUID(uuidString: r.id) { onReceipt(id) } })
            }
            if day.state != .closed && !day.isToday {
                STButtonRow {
                    STButton(L("收摊 \(label)", "Close up \(label)", lang), icon: "seal", style: .lime, small: true,
                             expand: true, action: onClose)
                }
            }
        }
    }

    /// 小票头上那天的状态：收摊了 / 未收摊 / 没登记 / 今天。
    static func stateText(_ day: LedgerHomeModel.Day, lang: String) -> String {
        switch day.state {
        case .closed: return L("收摊了", "closed", lang)
        case .open: return day.isToday ? L("今天", "today", lang) : L("未收摊", "open", lang)
        case .missed: return L("没登记", "no entry", lang)
        case .future, .beforeOpen: return ""
        }
    }

    /// 一行：几点 · 商家（没有就印店名）· 店 · 备注 · 金额（退款绿「+」，单张 ≥ 大额阈值橙）。
    static func row(_ r: LedgerReceipt, threshold: Double?, lang: String) -> STReceiptRowModel {
        let shop = ShopNaming.displayName(canonical: r.shop, lang: lang)
        let time = StreetClock.calendar.dateComponents([.hour, .minute], from: r.date)
        let tm = String(format: "%02d:%02d", time.hour ?? 0, time.minute ?? 0)
        let name = r.merchant.trimmingCharacters(in: .whitespaces).isEmpty ? shop : r.merchant
        let note = r.note.trimmingCharacters(in: .whitespacesAndNewlines)
        let sub = note.isEmpty ? shop : "\(shop) · \(note)"
        var kind: STReceiptRowModel.Kind = .normal
        if r.amount < 0 { kind = .income } else if let t = threshold, r.amount >= t { kind = .big }
        return STReceiptRowModel(id: r.id.uuidString, tm: tm, n: name, s: sub,
                                 amount: LedgerFormat.plain(r.amount, r.currency), kind: kind,
                                 tag: r.isLate ? L("补记", "LATE", lang) : nil)
    }
}

/// 简报建议的「底部弹层」版（点一格 → 那天的小票）。⚠️ 现在没接：`STSheet` 没有这一档（壳 / 总控的文件）。
/// 总控合流时给 `STSheet` 加 `case ledgerDay(dayKey: String)`、`SheetDestinations` 加 `case .ledgerDay(let key): LedgerDaySheet(dayKey: key)`，
/// 再把 `LedgerHome.tap` 里的就地展开换成 `router.present(.ledgerDay(dayKey: day.dayKey))` 即可（U4-NOTES ⑥）。
struct LedgerDaySheet: View {
    let dayKey: String

    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context

    init(dayKey: String) { self.dayKey = dayKey }

    var body: some View {
        let lang = AppLanguage.current
        let day = LedgerHomeModel.day(dayKey, context: context)
        let label = day.map { PeriodEngine.monthDot($0.date) } ?? dayKey
        let canClose = day.map { $0.state != .closed && !$0.isToday } ?? false
        let n = day?.receipts.count ?? 0
        let money = day.map { LedgerFormat.exact($0.total, $0.currency) } ?? ""
        STBottomSheet(title: day.map { "\(label) · \(LedgerDayCard.stateText($0, lang: lang))" } ?? label,
                      sub: L("\(n) 张 · \(money)", n == 1 ? "1 receipt · \(money)" : "\(n) receipts · \(money)", lang)) {
            if let day {
                let rows = day.receipts.map { LedgerDayCard.row($0, threshold: day.threshold, lang: lang) }
                if rows.isEmpty {
                    STReceipt(lines: [(L("小票", "Receipts", lang), L("这天一张都没有", "none that day", lang))])
                } else {
                    STReceipt(rows: rows, total: ("TOTAL", money),
                              onTapRow: { r in if let id = UUID(uuidString: r.id) { router.dismissSheet(); router.push(.receipt(id)) } })
                }
            }
        } buttons: {
            STButton(L("关", "Close", lang), style: .paper, small: true, expand: true) { router.dismissSheet() }
            if canClose {
                STButton(L("收摊 \(label)", "Close up \(label)", lang), icon: "seal", style: .lime, small: true, expand: true) {
                    // TODO(U1 合流)：换成 `StreetActions.closeDay(dayKey:)`。
                    if (try? DayCloseEngine.close(dayKey: dayKey, context: context)) != nil {
                        router.show(.dayClosed(dayKey: dayKey))
                    }
                }
            }
        }
    }
}
