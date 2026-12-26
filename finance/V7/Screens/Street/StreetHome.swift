//
//  StreetHome.swift
//  finance · v7 屏幕组 U1 —— CH·01 街区：01 看看派 / 02 规划派 / 03 22:10 / 05 第一天 / 49 到日子了 / 25 另一条街
//
//  `StreetHome()` 挂在 `RootComposition` 的 street 槽位（总控接，见 U1-NOTES ②）；`StreetHome(currency: "JPY")` 是
//  `STRoute.street(currency:)` 那一页（25 日元街：长得像根页，壳照样摆竖栏和掌柜条）。
//  画什么全由 `StreetHomeModel` 定（数据决定状态，UI-SPEC §3.8）；这里只摆组件、接点击：
//  · 章 → CH·02 告示（UI-SPEC §3.13「章 → 09」）；今天块 → CH·03 账本（§3.13「今天块 → 10」）；
//  · 电力条 → `.power` 弹层（61）；店面 → `.shopPay(shopID:)`（06）；钱庄 → `.bank(.ious)`（20）；天上 / 牌子 → `.items`（22）；
//  · 「今天的小票 · 路线 ›」→ `.dayRoute`（26）；小票行 → `.receipt(id)`（14）；
//  · 纸条：「收摊 11.23」/ 大钮「收摊 · 打日结单」→ `StreetActions.closeDay`（04）；「打这张」→ `.dueBill`（50）；
//    「看看」→ `.warranty`（68）；「挂上」→ `ItemsEngine.hang`。
//  什么时候重读：出现时、库存过盘（`ModelContext.didSave`：记账 / 收摊 / 撤销 / 改设置都会存）、每 30 秒看一眼钟
//  （过 22:00、过零点要换状态）。
//

import SwiftUI
import Combine
import SwiftData

struct StreetHome: View {
    /// 看哪条街；nil = 主币种（街区根页）。
    var currency: String?

    @Environment(AppRouter.self) private var router
    @Environment(KeeperBridge.self) private var bridge
    @Environment(\.modelContext) private var context

    @State private var model: StreetHomeModel?
    @State private var arrivals: [StreetItem] = []
    @State private var rate: Double?
    @State private var shownHint: String?
    @State private var clockMark = ""

    init(currency: String? = nil) {
        self.currency = currency
    }

    var body: some View {
        STPage {
            if let model {
                content(model)
            }
        }
        .onAppear { reload() }
        .onDisappear { clearHint() }
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave).receive(on: RunLoop.main)) { _ in reload() }
        .task { await watchClock() }
        .task(id: currency) { await loadRate() }
    }

    // MARK: - 摆

    @ViewBuilder
    private func content(_ m: StreetHomeModel) -> some View {
        // 副标题从全到简取第一种放得下的（03 英文「CLOSING TIME」在 402pt 放不下，见 `StreetCopy.headerNightVariants`）。
        ViewThatFits(in: .horizontal) {
            ForEach(Array(m.headerSubs.enumerated()), id: \.offset) { _, sub in
                STChannelHeader(no: "01", title: L("街区", "Street"), sub: sub) {
                    Button { router.go(.board) } label: {
                        STStampCounter(n: StreetMoney.grouped(m.stampCount), bars: m.stampBars)
                    }
                    .buttonStyle(STPressStyle())
                    .accessibilityLabel(Text(verbatim: L("\(m.stampCount) 个章", "\(m.stampCount) stamps")))
                }
            }
        }
        if !m.streets.isEmpty {
            STStreetSwitcher(items: m.streets, selected: m.currency) { selectStreet($0.id, home: m) }
        }
        today(m)
        if let p = m.power {
            STPowerBar(on: p.on, pace: p.pace, state: p.state, capL: p.capL, capR: p.capR)
                .contentShape(Rectangle())
                .onTapGesture { router.present(.power) }
                .stMargin(top: 12)
        }
        SubscriptionStreetNote(enabled: currency == nil)      // 第三轮 S2b：订阅快到日子的那张纸条（稿图 108；只挂在主街）
        ForEach(m.notesBeforeStreet) { note in paperNote(note) }
        STStreetScroller(shops: m.shops, decorations: m.decorations, focusShopID: m.focusShopID,
                         onTapShop: { tapShop($0) },
                         onTapSky: { router.push(.items) },
                         onTapPlaque: { router.push(.items) })
        if m.isFirstDay {
            STKeeperBubble(StreetCopy.firstDayBubble(), paper: true)
            let how = StreetCopy.firstDayHow()
            STPaperNote(small: how.small, items: how.items)
        }
        ForEach(m.notesAfterStreet) { note in paperNote(note) }
        ForEach(arrivals) { item in
            let c = StreetCopy.arrivalNote(name: item.name())
            STPaperNote(small: c.small, text: c.text, button: c.button, buttonIcon: "check") { hang(item) }
        }
        if let s = m.todaySection { section(s) }
        if let s = m.yesterdaySection { section(s) }
    }

    @ViewBuilder
    private func today(_ m: StreetHomeModel) -> some View {
        let t = m.today
        STTodayBlock(big: t.big, bigPlaceholder: t.placeholder, n: t.n, stampsLine: t.stampsLine, stamps: t.stamps,
                     capL: t.capL, capR: t.capR, button: t.button, buttonIcon: "moon",
                     onButton: { StreetActions.closeDay(dayKey: m.todayKey, router: router, context: context) }) {
            STTag(t.tag.text(), style: tagStyle(t.tag))
        }
        .contentShape(Rectangle())
        .onTapGesture { if !m.isFirstDay { router.go(.ledger) } }
        .stMargin(top: 14)
    }

    private func paperNote(_ note: StreetHomeModel.Note) -> some View {
        STPaperNote(small: note.small, text: note.text, button: note.button, buttonIcon: note.icon) { act(note.action) }
    }

    @ViewBuilder
    private func section(_ s: StreetHomeModel.Section) -> some View {
        STSectionHeader(s.title, right: s.right,
                        onTapRight: s.routeDayKey.map { key in { router.push(.dayRoute(dayKey: key)) } })
        STReceipt(head: s.head, headR: s.headR, rows: s.rows, total: (s.totalLabel, s.totalValue),
                  stamp: s.stamp, stampLime: true,
                  onTapRow: { row in if let id = UUID(uuidString: row.id) { router.push(.receipt(id)) } })
    }

    private func tagStyle(_ tag: StreetCopy.TodayTag) -> STTag.Style {
        switch tag {
        case .open: return .lime
        case .notClosed: return .orange
        case .closed, .notOpenYet: return .paper
        }
    }

    // MARK: - 点

    private func tapShop(_ shop: STShopFrontModel) {
        if shop.id == StreetHomeModel.bankShopID {
            router.push(.bank(.ious))
        } else if let id = UUID(uuidString: shop.id) {
            router.push(.shopPay(shopID: id, draft: nil))
        }
    }

    private func act(_ action: StreetHomeModel.Note.Action) {
        switch action {
        case .closeDay(let key):
            StreetActions.closeDay(dayKey: key, router: router, context: context)
        case .dueBill(let id):
            router.present(.dueBill(id))
        case .warranty(let id):
            router.push(.warranty(id))
        case .hang(let itemID):
            try? ItemsEngine.hang(itemID: itemID, context: context)
        }
    }

    private func hang(_ item: StreetItem) {
        do {
            try ItemsEngine.hang(itemID: item.id, context: context)
        } catch {
            print("⚠️ 街区：挂 \(item.id) 失败：\(error)")
        }
        arrivals.removeAll { $0.id == item.id }
    }

    /// 胶囊：主街 → 回根页；别的街 → `.street(currency:)`（25）。
    private func selectStreet(_ code: String, home m: StreetHomeModel) {
        guard code != m.currency else { return }
        if code == StreetMoney.normalized(StreetSettings.homeCurrency) {
            router.popToRoot()
        } else {
            router.path = [.street(currency: code)]
        }
    }

    // MARK: - 读

    private func reload() {
        let fresh = StreetHomeModel.load(currency: currency, context: context, rate: rate)
        if fresh != model { model = fresh }
        // 东西到了：事件处理器已经先跑过 checkMilestones，这里只取走「刚拿到的」（E4-NOTES ⑤-6；取一次就清空，所以存在页面里）
        if currency == nil {
            let newItems = ItemsEngine.consumeArrivals().filter { item in !arrivals.contains { $0.id == item.id } }
            if !newItems.isEmpty { arrivals.append(contentsOf: newItems) }
        }
        applyHint(fresh.keeperHint)
        clockMark = Self.clockMark(StreetClock.now())
    }

    /// 掌柜条的占位字（N-NOTES ②：页面 onAppear 设、onDisappear 清；只清自己设的那句，免得把下一页刚设的抹掉）。
    private func applyHint(_ hint: String?) {
        if let hint {
            bridge.placeholderOverride = hint
        } else if bridge.placeholderOverride == shownHint {
            bridge.placeholderOverride = nil
        }
        shownHint = hint
    }

    private func clearHint() {
        if let shownHint, bridge.placeholderOverride == shownHint { bridge.placeholderOverride = nil }
        shownHint = nil
    }

    /// 钟走到 22:00 / 零点要换状态：每 30 秒看一眼，状态键变了才重读。
    private func watchClock() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(30))
            if Self.clockMark(StreetClock.now()) != clockMark { reload() }
        }
    }

    private static func clockMark(_ now: Date) -> String {
        "\(DayCloseEngine.currentDayKey(at: now))|\(DayCloseEngine.isCloseTime(now))|\(StreetDates.hm(now))"
    }

    /// 另一条街的「≈ 只是参考」：先读缓存的汇率表（不打网），再按需刷新一次（单币种不打网 —— ExchangeRateService 的硬约束）。
    private func loadRate() async {
        guard let code = currency.map(StreetMoney.normalized) else { rate = nil; return }
        let home = StreetMoney.normalized(StreetSettings.homeCurrency)
        guard code != home else { rate = nil; return }
        let service = ExchangeRateService()
        if let cached = service.readCache()?.rate(from: code, to: home) {
            rate = cached
            reload()
        }
        switch await service.status(currencies: [code, home], target: home) {
        case .fresh(let table), .stale(let table):
            if let r = table.rate(from: code, to: home), r != rate {
                rate = r
                reload()
            }
        default:
            break
        }
    }
}
