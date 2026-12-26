//
//  SearchPage.swift
//  finance · v7 屏幕组 U4 —— 31 搜索（`STRoute.search`；账本右上放大镜、14 的 ⋯）
//
//  screens.html 31-search 的组装顺序：
//    hdrBack（‹ 账本 · 搜索）→ search（系统键盘）→ filters × 2（店 · 月 / 标记 · 金额）
//    →（AI 接口批 B2：带筛选打开时多一排只读芯片「条件 · 11.1 – 11.30 · ≥ £50 …」，稿图没有，见 SearchModel 文件头）
//    → strip（找到几张 │ 一共多少 │ 筛了什么）
//    → rc（最新那个月：头「11 月 · 星巴克」· 前 4 行 · SUBTOTAL · 还有 N 张）→ sec（更早的月份，收起）→ note。
//  行 → 14（`.receipt`）。筛选与分组的口径在 SearchModel 文件头。
//

import SwiftUI
import SwiftData

struct SearchPage: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @State private var filter = SearchFilterState()
    /// 展开了的更早月份
    @State private var expanded: Set<String> = []
    /// 最新那个月是否列全
    @State private var showAllLatest = false
    @State private var dataVersion = 0

    /// `initial`：`STRoute.search(filter)` 带来的筛选（答案卡「看全部 N 张」，AI 接口批 B2）；nil = 空搜索页。
    init(initial: SearchFilterState? = nil) {
        _filter = State(initialValue: initial ?? SearchFilterState())
    }

    var body: some View {
        let _ = dataVersion
        let lang = AppLanguage.current
        let home = LedgerReceipt.code(StreetSettings.homeCurrency)
        let results = SearchEngine.run(SearchModel.query(filter, home: home), context: context)
        let summary = SearchEngine.summary(results)
        let groups = SearchEngine.byMonth(results)
        let shops = (try? context.fetch(FetchDescriptor<TransactionCategory>())) ?? []
        let chips = shopChips(shops: shops, home: home)
        let selection = SearchModel.selection(filter)
        let shopName = filter.shopID.flatMap { id in shops.first { $0.id == id } }.map { ShopNaming.displayName($0, lang: lang) }
        STPage(full: true) {
            STBackHeader(back: L("账本", "Ledger"), title: L("搜索", "Search"), onBack: { router.pop() })
            STSearchBar(text: $filter.text, placeholder: L("搜店名、备注、金额", "Search place, note or amount"))
            STFilters(items: SearchModel.firstRow(shops: chips, months: monthChoices(), lang: lang),
                      selected: selection, onSelect: { filter = SearchModel.apply($0, to: filter) })
            STFilters(items: SearchModel.secondRow(home: home, lang: lang),
                      selected: selection, onSelect: { filter = SearchModel.apply($0, to: filter) })
            SearchExtraFilters(items: SearchModel.extraRow(filter, home: home, lang: lang, now: StreetClock.now()),
                               onRemove: { filter = SearchModel.apply($0, to: filter) })
            STStrip(SearchModel.stripParts(count: summary.count, totals: summary.totals,
                                           scope: SearchModel.scopeText(filter, shopName: shopName, home: home, lang: lang),
                                           lang: lang))
            if let latest = groups.first {
                SearchMonthReceipt(group: latest, text: filter.text, showAll: showAllLatest, lang: lang,
                                   onRow: { router.push(.receipt($0)) },
                                   onToggle: { showAllLatest.toggle() })
                ForEach(groups.dropFirst(), id: \.monthKey) { g in
                    STSectionHeader(PeriodEngine.label(g.monthKey, lang: lang),
                                    right: SearchModel.groupRight(count: g.count, totals: g.totals,
                                                                  expanded: expanded.contains(g.monthKey), lang: lang),
                                    onTapRight: { toggle(g.monthKey) })
                    if expanded.contains(g.monthKey) {
                        SearchMonthReceipt(group: g, text: filter.text, showAll: true, lang: lang,
                                           onRow: { router.push(.receipt($0)) }, onToggle: nil)
                    }
                }
            } else {
                STNote(L("没找到。换个词，或者少筛一点。", "Nothing found. Try another word or fewer filters.", lang))
            }
            STNote(L("搜店名、备注、金额，筛店、月份、标记；关掉的店的小票也搜得到。跟掌柜说「星巴克这个月」也一样。",
                     "Search by place, note or amount; filter by shop, month or tag; receipts from closed shops still show up. Telling the Keeper “Starbucks this month” does the same.",
                     lang))
        }
        .onAppear(perform: consumePrefill)
        .onChange(of: filter) { _, _ in showAllLatest = false }
        .onLedgerDataChange { dataVersion &+= 1 }
    }

    private func toggle(_ key: String) {
        if expanded.contains(key) { expanded.remove(key) } else { expanded.insert(key) }
    }

    /// 店那两家：搜到的店在前，再补这个月花得最多的店（SearchModel.shopChoices）。
    private func shopChips(shops: [TransactionCategory], home: String) -> [TransactionCategory] {
        let text = filter.text.trimmingCharacters(in: .whitespacesAndNewlines)
        var hits: [LedgerReceipt] = []
        if !text.isEmpty {
            var q = SearchEngine.Query()
            q.text = text
            hits = SearchEngine.run(q, context: context).map(LedgerReceipt.init)
        }
        let month = monthRange()
        let monthReceipts = LedgerData.receipts(from: month.lowerBound, to: month.upperBound, context: context)
        return SearchModel.shopChoices(hits: hits, monthReceipts: monthReceipts, shops: shops,
                                       selected: filter.shopID, home: home)
    }

    /// 这个日历月（31 屏「11 月」不跟结账日走 —— 同 SearchEngine 的月份口径）。
    private func monthRange() -> Range<Date> {
        let cal = StreetClock.calendar
        let now = StreetClock.now()
        let start = cal.date(from: cal.dateComponents([.year, .month], from: now)) ?? now
        let end = cal.date(byAdding: .month, value: 1, to: start) ?? now
        return start..<end
    }

    /// 月：这个月、上个月（+ 预填 / 选中的别的月份）。
    private func monthChoices() -> [String] {
        let now = StreetClock.now()
        var keys = [SearchEngine.monthKey(now)]
        if let prev = StreetClock.calendar.date(byAdding: .month, value: -1, to: now) { keys.append(SearchEngine.monthKey(prev)) }
        if let m = filter.monthKey, !keys.contains(m) { keys.append(m) }
        return keys
    }

    private func consumePrefill() {
        guard let p = LedgerMockupState.searchPrefill else { return }
        LedgerMockupState.searchPrefill = nil
        filter = p
    }
}

/// 第三排只读芯片（「看全部 N 张」带来的日期范围 / 金额区间 / 币种 / 资金类型 / 商户）：生效的全画成选中，点一下去掉。
/// 一颗都没有就什么都不画。单独一个 `View`：`SearchPage.body` 不多一层条件分支（类型深度纪律）。
struct SearchExtraFilters: View {
    let items: [STFilterItem]
    var onRemove: (STFilterItem) -> Void

    var body: some View {
        if !items.isEmpty {
            STFilters(items: items, selected: Set(items.map(\.id)), onSelect: onRemove)
        }
    }
}

/// 一个月的长小票：头「11 月 · 星巴克 · 7 张」、行、合计（超过 4 行先收着，点合计那一行列全）。
struct SearchMonthReceipt: View {
    var group: SearchEngine.MonthGroup
    var text: String
    var showAll: Bool
    var lang: String
    var onRow: (UUID) -> Void
    var onToggle: (() -> Void)?

    var body: some View {
        let all = group.receipts.map { SearchModel.row($0, lang: lang) }
        let hidden = showAll ? 0 : max(0, all.count - SearchModel.visibleRows)
        let rows = showAll ? all : Array(all.prefix(SearchModel.visibleRows))
        let n = group.count
        STReceipt(head: SearchModel.groupHead(monthKey: group.monthKey, text: text, lang: lang),
                  headR: L("\(n) 张", n == 1 ? "1 receipt" : "\(n) receipts", lang),
                  rows: rows, total: (SearchModel.subtotalLabel(hidden: hidden, lang: lang), SearchModel.totalsText(group.totals)),
                  onTapRow: { r in if let id = UUID(uuidString: r.id) { onRow(id) } })
            .overlay(alignment: .bottom) {
                if all.count > SearchModel.visibleRows, let onToggle {
                    Color.clear
                        .frame(height: 52)
                        .contentShape(Rectangle())
                        .onTapGesture(perform: onToggle)
                        .accessibilityAddTraits(.isButton)
                        .accessibilityLabel(Text(verbatim: L("列全这个月", "Show the whole month", lang)))
                }
            }
            .stDefaultMargin(top: 10)
    }
}
