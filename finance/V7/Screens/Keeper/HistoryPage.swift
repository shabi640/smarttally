//
//  HistoryPage.swift
//  finance · v7 屏幕组 U6 —— 52 回执（`.history`：最近 20 条改动，掌柜做的 / 我做的 / 自动的，每条都能撤销）
//
//  screens.html 52-log 的组装顺序：
//    hdrBack（‹ 掌柜 · 回执）→ blk（RECEIPTS · 回执 · 留 20 条 · 20 · 条 · 最早 11.18 / 新的进来，老的掉 ·
//    掌柜做的 9 · 我做的 8 · 自动 3）→ filters（全部 / 掌柜做的 / 我做的 / 自动的）
//    黑块最后一行原稿还印着后半句「撤销 = 原样退回去 · 章跟着退」，用户 11-11 晚删掉了（RULINGS F3-15，N4）：那一行只留左半句
//    （稿图 0a10f38d 已同步成只有左半句，M3 对过）。
//    → rc（LOG · 11.18 → 今天 · 20 条；每行：时间 · 标题〔谁做的〕· 详情 · 右边「撤销」/「已撤销」；合计行「最早的 11.18 · 20 / 20」）。
//  数据全走 E5：`HistoryEngine.visible / filter(actor:) / summary`（列表不含「撤销了 …」那种回执，被撤销的那条留在原位划掉）、
//  `canUndo` / `undo`、`entityRoute`（点一条去它改的那样东西：小票 14 / 店 13 / 店的管理 29 / 钱庄 20 · 42 · 43 / 规则 57 …，
//  UI-SPEC §3.13「52 一条 → 14 / 19 / 13 / 29 / 42 / 20」）。
//  行右边那一列在稿里是标签不是金额（`amt: tg('撤销', 'ghost')` / `tg('已撤销', 'paper')`），设计层的 `STReceiptRow` 右列只放金额，
//  所以行自己画（`KeeperLogRow`，版式逐条照 kit.css `.rc .row`），放进 `STReceipt` 的 `top:` 槽（头和合计行照旧由 STReceipt 画）。
//

import SwiftUI
import SwiftData
import Combine

// MARK: - 纯逻辑

enum HistoryModel {

    /// 屏上只看最近几条（52 屏「留 20 条」；E5 `visible` 的默认值）。
    static let limit = 20

    /// 筛选胶囊。
    enum Filter: String, CaseIterable, Hashable {
        case all, keeper, me, auto

        var actor: ChangeActor? {
            switch self {
            case .all: return nil
            case .keeper: return .keeper
            case .me: return .me
            case .auto: return .auto
            }
        }

        /// 胶囊上的字（英文照 i18n-en-2 / 3：All · Keeper · Me · Auto）。
        func title(lang: String) -> String {
            switch self {
            case .all: return L("全部", "All", lang)
            case .keeper: return L("掌柜做的", "Keeper", lang)
            case .me: return L("我做的", "Me", lang)
            case .auto: return L("自动的", "Auto", lang)
            }
        }
    }

    /// 行右边那一列。
    enum Trailing: Equatable {
        /// 「撤销」（ghost 标签，可点）
        case undo
        /// 「已撤销」（paper 标签）
        case undone
        /// 不可撤销的（排保修提醒、灯串亮段那种）：什么都不放
        case none
    }

    /// 一行的字。
    struct Row: Identifiable, Equatable {
        let id: UUID
        let tm: String
        let title: String
        let tag: String?
        let detail: String?
        let trailing: Trailing
        /// 已撤销：时间 / 标题 / 详情划掉变灰（kit.css `.row.undone`）。
        let struck: Bool
    }

    /// 谁做的那张小标签（英文照词典「掌柜」Keeper ·「我」me ·「自动」AUTO，STTag 一律大写）。
    static func actorTag(_ actor: ChangeActor?, lang: String) -> String? {
        switch actor {
        case .keeper?: return L("掌柜", "Keeper", lang)
        case .me?: return L("我", "me", lang)
        case .auto?: return L("自动", "AUTO", lang)
        case nil: return nil
        }
    }

    /// - Parameter undoable: 这一行现在能不能撤（页面传 `HistoryEngine.undoVerdicts` 的结论，与按下去时的判定同一个函数）；
    ///   nil = 只看结构（`canUndo(_:)`，单测里不带库的那几处）。
    static func row(_ r: ChangeRecord, now: Date, lang: String, undoable: Bool? = nil) -> Row {
        let trailing: Trailing = r.isUndone ? .undone : ((undoable ?? HistoryEngine.canUndo(r)) ? .undo : .none)
        let detail = L(zh: r.detailZh ?? "", en: r.detailEn ?? r.detailZh ?? "", lang)
        return Row(id: r.id, tm: KeeperFormat.logTime(r.at, now: now), title: L(zh: r.titleZh, en: r.titleEn, lang),
                   tag: actorTag(r.changeActor, lang: lang), detail: detail.isEmpty ? nil : detail,
                   trailing: trailing, struck: r.isUndone)
    }

    /// 黑块的几段字。
    struct Header: Equatable {
        var k: String
        var tag: String
        var big: String
        var side: String
        /// 黑块最后一行：只有左半句（右半句 F3-15 删了）。
        var capL: String
    }

    static func header(_ s: HistoryEngine.Summary, lang: String) -> Header {
        let oldest = s.oldest.map(KeeperFormat.monthDay)
        let first = oldest.map { L("条 · 最早 \($0)", "changes · oldest \($0)", lang) } ?? L("条", "changes", lang)
        return Header(k: L("RECEIPTS · 回执", "HISTORY", lang),
                      tag: L("留 \(limit) 条", "LAST \(limit)", lang),
                      big: "\(s.count)",
                      side: first + "\n" + L("新的进来，老的掉", "new ones in, old ones out", lang),
                      capL: L("掌柜做的 \(s.keeper) · 我做的 \(s.me) · 自动 \(s.auto)", "Keeper \(s.keeper) · me \(s.me) · auto \(s.auto)", lang))
    }

    /// 长小票的头「LOG · 11.18 → 今天」（STReceipt 会把头转大写）与右边的条数。
    static func receiptHead(oldest: Date?, now: Date, lang: String) -> String {
        guard let oldest, !StreetClock.calendar.isDate(oldest, inSameDayAs: now) else { return L("LOG · 今天", "LOG · TODAY", lang) }
        return L("LOG · \(KeeperFormat.monthDay(oldest)) → 今天", "LOG · \(KeeperFormat.monthDay(oldest)) → TODAY", lang)
    }

    static func count(_ n: Int, lang: String) -> String { L("\(n) 条", "\(n)", lang) }

    /// 合计行：「最早的 11.18」+「20 / 20」（筛过之后左边是筛出来的条数）。
    static func total(shown: Int, of all: Int, oldest: Date?, lang: String) -> (String, String) {
        let left = oldest.map { L("最早的 \(KeeperFormat.monthDay($0))", "OLDEST \(KeeperFormat.monthDay($0))", lang) } ?? ""
        return (left, "\(shown) / \(all)")
    }

    /// 点一条去哪。
    enum Destination: Equatable {
        case route(STRoute)
        case channel(STChannel)
    }

    /// 点一条 → 它改的那样东西（`HistoryEngine.entityRoute` 给 kind + 第一个涉及的 id）。东西已经不在（删掉的小票、删掉的规则）
    /// 就去它所在的那一页，或者哪都不去。
    /// 这一页（52）那一行的「撤销」：撤之前记一笔「是在回执页撤的」（聊天里那张原卡变灰时小字写「14:50 在回执页撤了」，新稿 136；
    /// 只在内存里，见 `KeeperStubUndone.noteUndone`），撤没成就收回。判定照旧是 `HistoryEngine.undo` 自己的。
    @MainActor @discardableResult
    static func undoFromHistory(_ record: ChangeRecord, context: ModelContext) throws -> ChangeRecord {
        KeeperStubUndone.noteUndone(record.id, in: .history)
        do {
            return try HistoryEngine.undo(record, context: context)
        } catch {
            KeeperStubUndone.forgetUndone(record.id)
            throw error
        }
    }

    static func destination(for record: ChangeRecord, context: ModelContext) -> Destination? {
        guard let (kind, entityID) = HistoryEngine.entityRoute(for: record) else { return nil }
        switch kind {
        case .addReceipt, .editAmount, .editTime, .editNote, .editPhoto, .editShop, .deleteReceipt, .addSticker, .removeSticker:
            guard let id = entityID, let tx = transaction(id, context) else { return nil }
            return receiptDestination(tx)
        case .closeDay, .reopenDay:
            return .channel(.ledger)
        case .generateStatement:
            if let id = entityID, let s = fetch(MonthStatement.self, context, { $0.id == id }) {
                return .route(.statement(periodKey: s.periodKey, currency: s.currencyCode))
            }
            return .channel(.ledger)
        case .setPower, .removePower, .setBillingDay:
            return .route(.settings)
        case .setLimit, .removeLimit:
            if let id = shopID(of: record, entityID: entityID), ShopsEngine.shop(id: id, context: context) != nil {
                return .route(.shop(id))
            }
            return .route(.shops)
        case .addShop, .renameShop, .mergeShops, .closeShop, .reopenShop, .reorderShops:
            return .route(.shops)
        case .addBill, .editBill, .stopBill, .resumeBill, .deleteBill, .postBill, .skipBill:
            if let id = entityID {
                if fetch(RecurringTemplate.self, context, { $0.id == id }) != nil { return .route(.bill(id)) }
                if let tx = transaction(id, context) { return receiptDestination(tx) }
            }
            return .route(.bills)
        case .addIncome:
            return .route(.bank(.income))
        case .vaultSave, .vaultWithdraw, .addGoal, .editGoal, .deleteGoal:
            return .route(.bank(.vault))
        case .settleIOU, .claimPaid, .claimDropped, .addIOU, .editIOU, .deleteIOU:
            return .route(.bank(.ious))
        case .addRule, .editRule, .moveHistory:
            if let id = entityID, fetch(CategoryRule.self, context, { $0.id == id }) != nil { return .route(.rule(id)) }
            return .route(.rules)
        case .deleteRule:
            return .route(.rules)
        case .addWarranty, .editWarranty, .deleteWarranty:
            if let id = entityID, fetch(WarrantyItem.self, context, { $0.id == id }) != nil { return .route(.warranty(id)) }
            return .route(.warranties)
        case .hangItem:
            return .route(.items)
        case .undo:
            return nil
        }
    }

    /// 一张小票去哪：店里的小票 → 14；钱庄的行（进账 / 金库 / 借还 / 报销）→ 那个柜台（52 屏「报销 Uber → 钱庄」那条去 20）。
    static func receiptDestination(_ tx: Transaction) -> Destination {
        switch tx.entryKind.flatMap(LedgerEntryKind.init(rawValue:)) {
        case .income?: return .route(.bank(.income))
        case .savingsDeposit?: return .route(.bank(.vault))
        case .loanOut?, .loanRepay?, .reimbursable?: return .route(.bank(.ious))
        default: return .route(.receipt(tx.id))
        }
    }

    /// 额度那几条回执不带店的 id（夹具「改额度 咖啡铺 £100 → £120」entityIDs 是空的）：从撤销载荷里的店快照找。
    static func shopID(of record: ChangeRecord, entityID: UUID?) -> UUID? {
        if let entityID { return entityID }
        for op in record.undoPlan?.ops ?? [] {
            switch op {
            case .patchCategory(let before): return before.id
            case .restoreCategory(let snap): return snap.id
            default: continue
            }
        }
        return nil
    }

    private static func transaction(_ id: UUID, _ context: ModelContext) -> Transaction? {
        fetch(Transaction.self, context) { $0.id == id }
    }

    private static func fetch<T: PersistentModel>(_ type: T.Type, _ context: ModelContext, _ match: (T) -> Bool) -> T? {
        ((try? context.fetch(FetchDescriptor<T>())) ?? []).first(where: match)
    }
}

// MARK: - 页面

struct HistoryPage: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context

    @State private var filter: HistoryModel.Filter = .all
    @State private var undoFailure: String?
    /// 库存了东西就 +1（只用来让 body 重算：撤销之后那一行划掉、黑块的数跟着变）。
    @State private var dataVersion = 0

    init() {}

    var body: some View {
        let _ = dataVersion
        let lang = AppLanguage.current
        let now = StreetClock.now()
        let visible = HistoryEngine.visible(limit: HistoryModel.limit, context: context)
        let summary = HistoryEngine.summary(limit: HistoryModel.limit, context: context)
        let shown = filter.actor.map { a in visible.filter { $0.actor == a.rawValue } } ?? visible
        let verdicts = HistoryEngine.undoVerdicts(shown, context: context)
        let h = HistoryModel.header(summary, lang: lang)
        STPage(full: true) {
            STBackHeader(back: KeeperFormat.backLabel(path: router.path, channel: router.backLabelChannel, lang: lang),
                         title: L("回执", "History", lang), onBack: { router.pop() })
            STBlackBlock(k: h.k, big: h.big, side: h.side, capL: STStripPart(h.capL)) {
                STTag(h.tag, style: .ghost)
            }
            STFilters(items: HistoryModel.Filter.allCases.map { STFilterItem.chip($0.title(lang: lang), id: $0.rawValue) },
                      selected: [filter.rawValue]) { item in
                filter = HistoryModel.Filter(rawValue: item.id) ?? .all
            }
            if let undoFailure {
                STNote(undoFailure, color: ST.Color.orange)
            }
            if visible.isEmpty {
                STNote(L("还没有改动。记一笔、收个摊，这里就多一条，每条都能撤销。",
                         "No changes yet. Log a receipt or close up and it shows here; each one can be undone.", lang))
            } else {
                STReceipt(head: HistoryModel.receiptHead(oldest: summary.oldest, now: now, lang: lang),
                          headR: HistoryModel.count(shown.count, lang: lang),
                          total: HistoryModel.total(shown: shown.count, of: visible.count, oldest: summary.oldest, lang: lang)) {
                    ForEach(shown, id: \.id) { record in
                        KeeperLogRow(row: HistoryModel.row(record, now: now, lang: lang, undoable: verdicts[record.id]?.isClean ?? false),
                                     divider: true,
                                     onUndo: { undo(record) }, onOpen: { open(record) })
                    }
                }
            }
        }
        .onKeeperDataChange { dataVersion &+= 1 }
    }

    private func undo(_ record: ChangeRecord) {
        do {
            try HistoryModel.undoFromHistory(record, context: context)
            undoFailure = nil
        } catch {
            undoFailure = KeeperHistoryCopy.undoFailure(error)
        }
        dataVersion &+= 1
    }

    private func open(_ record: ChangeRecord) {
        switch HistoryModel.destination(for: record, context: context) {
        case .route(let r)?: router.push(r)
        case .channel(let c)?: router.go(c)
        case nil: break
        }
    }
}

/// 撤销没成时的一句（E5 `UndoError`：撞车的那种带两种语言的原话，其余给一句概括）。
enum KeeperHistoryCopy {
    static func undoFailure(_ error: Error) -> String {
        guard let e = error as? HistoryEngine.UndoError else {
            return L("没撤成，账没动。", "Couldn't undo that; nothing changed.")
        }
        switch e {
        case .conflict(let zh, let en): return L(zh: zh, en: en)
        case .alreadyUndone: return L("这条已经撤销过了。", "That one is already undone.")
        case .notUndoable: return L("这条不能撤销。", "That one can't be undone.")
        case .unreadablePayload, .unsupported: return L("这条撤不回去了。", "That one can't be rolled back.")
        }
    }
}

// MARK: - 回执的一行（52 屏 · 15 屏的回执卡共用）

/// kit.css `.rc .row`：grid 40px | 1fr | auto，gap 8，上下 5，下边 1px 点线 #999；
/// .tm mono 10/1.3 #666；.n 700 14/1.3（后面一个空格接谁做的标签 `tg(tag, 'ghost')`，vertical-align: middle）；
/// small mono 10/1.4 #666；右列 =「撤销」ghost 标签 /「已撤销」paper 标签（稿里的 `amt`）。
/// `.row.undone`：时间、标题、详情划掉，#999（标签不划）。
/// 下一版 · 小屏（设计 DA §3 W1 / W2 / W3，D1 Q10，所有者已点头；窄屏 = 窗口宽 < 402 才生效，402 及更宽原来的视图一个像素不变）：
///  · 说明行（`small`）一行放不下只在「 · 」后折（「·」留在上一行行尾、一段之内不断；没有「 · 」的整句末行不留孤字），放得下 = 原来的 `Text`（`STFoldText`，窄屏上的那一支用 `STRich.plain`：
///    段尾接隐形字，系统不把上一行的末字挤下来）；
///  · 标题一行放不下（连后面的谁做的标签）：按词折，金额不单独掉下去（W2：末行不留孤词 / 金额，把前一个词带下去），「 → 」前断、箭头跟着后面那一块（W3），
///    标签跟在最后一个词后面（和最后一个词绑在一起、不单独掉一行）。读屏标签 = 原句。
struct KeeperLogRow: View {
    var row: HistoryModel.Row
    var divider: Bool
    var onUndo: () -> Void
    var onOpen: () -> Void

    var body: some View {
        let grey = ST.Color.hex(0x999999)
        let soft = ST.Color.hex(0x666666)
        HStack(alignment: .center, spacing: 8) {
            Text(verbatim: row.tm)
                .stType(.mono(10, lh: 1.3, em: 0.02))
                .foregroundStyle(row.struck ? grey : soft)
                .strikethrough(row.struck, color: grey)
                .frame(width: 40, alignment: .leading)
            VStack(alignment: .leading, spacing: 0) {
                KeeperLogTitle(row: row)
                if let detail = row.detail {
                    KeeperLogDetail(text: detail)
                        .foregroundStyle(row.struck ? grey : soft)
                        .strikethrough(row.struck, color: grey)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
        .padding(.vertical, 5)
        .padding(.bottom, divider ? 1 : 0)
        .overlay(alignment: .bottom) {
            if divider { STDashLine(color: grey, width: 1, dotted: true) }
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
        // 读屏：标题 / 详情 / 「撤销」各自是一个元素（「撤销」得单独点得到），整行的「打开」挂成一个动作。
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: Text(verbatim: L("打开", "Open"))) { onOpen() }
    }

    @ViewBuilder private var trailing: some View {
        switch row.trailing {
        case .undo:
            Button(action: onUndo) {
                STTag(L("撤销", "Undo"), style: .ghost)
            }
            .buttonStyle(STPressStyle())
            .stTouchTarget()
            .accessibilityLabel(Text(verbatim: L("撤销：\(row.title)", "Undo: \(row.title)")))
        case .undone:
            STTag(L("已撤销", "UNDONE"), style: .paper)
        case .none:
            EmptyView()
        }
    }
}

/// 一行的标题（后面接谁做的标签）：402 及更宽 = 原来的 `HStack`；窄屏一行放得下 = 同一个 `HStack`（`ViewThatFits` 的第一支），放不下 = `KeeperLogTitleFold`。
struct KeeperLogTitle: View {
    var row: HistoryModel.Row

    @Environment(\.stNarrow) private var narrow

    private static let style = STType.sans(.bold, 14, lh: 1.3)

    var body: some View {
        if narrow {
            ViewThatFits(in: .horizontal) {
                line(fixedHorizontally: true)
                KeeperLogTitleFold(row: row)
            }
        } else {
            line(fixedHorizontally: false)
        }
    }

    /// 原来的写法：字（划线 / 灰色跟着已撤销）+ 一个空格宽（Noto 的空格 0.224em，同 STReceiptRow）+ 标签（行内居中）。
    private func line(fixedHorizontally: Bool) -> some View {
        let grey = ST.Color.hex(0x999999)
        return HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(verbatim: row.title)
                .stType(Self.style)
                .foregroundStyle(row.struck ? grey : ST.Color.black)
                .strikethrough(row.struck, color: grey)
                .fixedSize(horizontal: fixedHorizontally, vertical: true)
            if let tag = row.tag {
                STTag(tag, style: .ghost)
                    .stInlineMiddle(14)
                    .padding(.leading, 14 * 0.224)
            }
        }
    }
}

/// 窄屏标题放不下一行：字一块一块摆（`STFold.flow`：W2 末行不留孤词 / 金额，「 → 」前断、箭头跟着后面那一块），标签跟在最后一行最后一个词后面（和最后一个词绑在一起排）。
/// 读屏：第一块字的元素念整句标题（标签 = 原句），其余块字隐藏，标签照旧单独一个元素 —— 和原来的「标题一个元素、标签一个元素」一样。
struct KeeperLogTitleFold: View {
    var row: HistoryModel.Row

    private static let style = STType.sans(.bold, 14, lh: 1.3)

    var body: some View {
        let grey = ST.Color.hex(0x999999)
        let atoms = STFold.atoms(row.title, blocks: STFieldFold.blocks(row.title))
        KeeperLogTitleLayout(atoms: atoms, space: STMeasure.width(" ", Self.style), tagGap: 14 * 0.224, hasTag: row.tag != nil) {
            ForEach(atoms.indices, id: \.self) { i in
                STFoldAtomText(atom: atoms[i], style: Self.style, rich: nil)
                    .foregroundStyle(row.struck ? grey : ST.Color.black)
                    .strikethrough(row.struck, color: grey)
                    .accessibilityHidden(i > 0)
                    .accessibilityLabel(Text(verbatim: row.title))
            }
            if let tag = row.tag {
                STTag(tag, style: .ghost).stInlineMiddle(14)
            }
        }
    }
}

/// `KeeperLogTitleFold` 的排版：子视图 = 每块字（和 `atoms` 一一对应）+ 可选的最后一个标签。
/// 标签和最后一个词绑在一起（隔 `tagGap`，底线对齐字的基线、不会单独掉到一行）当一块排进 `STFold.flow`；W2（末行不留孤词 / 金额）只看字、不算标签：
/// 「Logged Starbucks £32.00 [KEEPER]」→「Logged」/「Starbucks £32.00 [KEEPER]」（金额不单独掉下去，D1 Q10）。
struct KeeperLogTitleLayout: Layout {
    var atoms: [STFold.Atom]
    var space: CGFloat
    var tagGap: CGFloat
    var hasTag: Bool

    struct Cache {
        var widths: [CGFloat] = []
        var lineHeight: CGFloat = 0
        var baseline: CGFloat = 0
        var tagSize: CGSize = .zero
        var tagBaseline: CGFloat = 0
    }

    func makeCache(subviews: Subviews) -> Cache {
        var c = Cache()
        let n = min(atoms.count, subviews.count - (hasTag ? 1 : 0))
        guard n > 0 else { return c }
        c.widths = (0..<n).map { subviews[$0].sizeThatFits(.unspecified).width }
        let d = subviews[0].dimensions(in: .unspecified)
        c.lineHeight = d.height
        c.baseline = d[.firstTextBaseline]
        if hasTag, let tag = subviews.last {
            let td = tag.dimensions(in: .unspecified)
            c.tagSize = CGSize(width: td.width, height: td.height)
            c.tagBaseline = td[.firstTextBaseline]
        }
        return c
    }

    /// 每一行占哪几块字（标签在最后一行最后一个词后面）。`tagWidth == nil` = 没有标签。
    static func rows(atoms: [STFold.Atom], widths: [CGFloat], space: CGFloat, tagWidth: CGFloat?, tagGap: CGFloat, maxWidth: CGFloat) -> [Range<Int>] {
        let n = min(atoms.count, widths.count)
        guard n > 0 else { return [] }
        var w = Array(widths.prefix(n))
        if let tagWidth { w[n - 1] += tagGap + tagWidth }
        return STFold.flow(atoms: Array(atoms.prefix(n)), widths: w, space: space, maxWidth: maxWidth, avoidOrphan: true).ranges
    }

    private func rows(_ maxWidth: CGFloat, _ cache: Cache) -> [Range<Int>] {
        Self.rows(atoms: atoms, widths: cache.widths, space: space, tagWidth: hasTag ? cache.tagSize.width : nil, tagGap: tagGap, maxWidth: maxWidth)
    }

    /// 带标签的那一行的上下探出：标签按基线对齐，比字的行盒高出来的部分撑高这一行。
    private func extras(_ cache: Cache) -> (top: CGFloat, bottom: CGFloat) {
        guard hasTag else { return (0, 0) }
        let top = max(0, cache.tagBaseline - cache.baseline)
        let bottom = max(0, (cache.tagSize.height - cache.tagBaseline) - (cache.lineHeight - cache.baseline))
        return (top, bottom)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        let maxW = proposal.width.map { $0.isFinite ? $0 : CGFloat.greatestFiniteMagnitude } ?? CGFloat.greatestFiniteMagnitude
        let rs = rows(maxW, cache)
        var widest: CGFloat = 0
        for (i, r) in rs.enumerated() {
            var w = STFold.lineWidth(r, atoms: atoms, widths: cache.widths, space: space)
            if hasTag, i == rs.count - 1 { w += tagGap + cache.tagSize.width }
            widest = max(widest, w)
        }
        let e = extras(cache)
        return CGSize(width: widest, height: CGFloat(rs.count) * cache.lineHeight + e.top + e.bottom)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        let rs = rows(bounds.width, cache)
        let e = extras(cache)
        var y = bounds.minY
        for (row, r) in rs.enumerated() {
            let isLast = row == rs.count - 1
            if isLast { y += e.top }
            var x = bounds.minX
            for i in r {
                subviews[i].place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: .unspecified)
                x += cache.widths[i] + (atoms[i].gapAfter ? space : 0)
            }
            if isLast, hasTag, let tag = subviews.last {
                // 标签的基线对齐字的基线；标签前面隔一个空格宽（`tagGap`）
                tag.place(at: CGPoint(x: x + tagGap, y: y + cache.baseline - cache.tagBaseline), anchor: .topLeading, proposal: .unspecified)
            }
            y += cache.lineHeight
            if isLast { y += e.bottom }
        }
    }
}

/// 一行的说明（`small`：mono 10 / 行高 1.4）：一行放不下只在「 · 」后折（所有宽都接，`wideJudged: true`：402 及更宽系统折得合规 / 判不准留原视图）（W1，没有「 · 」的整句末行不留孤字 W2）。
struct KeeperLogDetail: View {
    var text: String

    private static let style = STType.mono(10, lh: 1.4)

    var body: some View {
        STFoldText(text, style: Self.style, avoidOrphan: !text.contains(" · "), naturalWrap: !text.contains(" · "),
                   wideJudged: true, original: STRich.plain(text).stType(Self.style))
    }
}

// MARK: - 刷新

extension View {
    /// 库存盘之后（转主线程）调一次 `action`：撤销、掌柜写了账、别的页面改了东西，这几页现取的数据跟着重画。
    /// （同 U4 `onLedgerDataChange` 的写法；各组各留一份，免得屏幕组之间互相依赖文件。）
    func onKeeperDataChange(_ action: @escaping () -> Void) -> some View {
        onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave).receive(on: DispatchQueue.main)) { _ in
            action()
        }
    }
}
