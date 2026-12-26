//
//  TaxboxPage.swift
//  finance · v7 屏幕组 U10 —— 65 鞋盒 · 报税（`STRoute.taxbox`）+ 每行长按「写一句报税备注」
//
//  组装照 screens.html TAXBOX_PAGE：
//    .page.full → hdrBack('账本', '鞋盒 · 报税', 'export') → blk（TAX · 税年 / 4.6 → 4.5 / 合计 / 几张 / 按店小计 / 还有几个月）
//    → filters（税年胶囊 · 只看 · 报销了的 · 线上）→ rc（SHOEBOX · 税年 / 几张 · 新的在上；露 5 行 + SUBTOTAL · 还有 N 张）
//    → note → 底部 .dock「导出 · 给会计」。
//  去路（UI-SPEC §3.13）：一行 → 14（`.receipt`）；分享钮 / dock → 66（`.taxExport(taxYear:)`）；‹ → 10。
//  简报写的税年切换是 `STStreetSwitcher`，稿图（png/65-taxbox-*.png）画的是 .filters 胶囊 ⇒ 照稿图。
//  报税备注 = `Transaction.taxNote`（R3 起单独一格，不再借小票备注 `note`）：长按一行 → 本页托管的弹层（39 同款，`TaxNoteSheet`）
//  → `StickerEngine.setTaxNote`（记一条可撤销的 editNote 回执）。契约的 `STSheet` 没有这一档 ⇒ 弹层由本页自己托管（同 U8 钱庄托管 37 / 48 的做法）。
//  右滑没做（自绘的小票不在 List 里，没有系统的滑动操作）：长按菜单 + 读屏的自定义动作。
//

import SwiftUI
import SwiftData
import Combine

struct TaxboxPage: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @Environment(\.stEnglish) private var en

    /// nil = 现在这个税年。
    @State private var year: Int?
    @State private var onlyClaimed = false
    @State private var onlyOnline = false
    @State private var expanded = false
    /// 本页托管的报税备注弹层（哪一张小票）。
    @State private var noteTarget: UUID?
    /// 关的时候 `noteTarget` 已经是 nil，滑下去那 220ms 还得画它（同壳的 lastSheet）。
    @State private var lastNoteTarget: UUID?
    /// 库存了一次 +1，页面重画（数都是现读的）。
    @State private var version = 0
    /// 页面还能不能往下滑（底钮底托要不要画上沿渐隐，`STDock(fades:)`）。
    @State private var scrollsDown = false

    init() {}

    var body: some View {
        let _ = version
        let now = StreetClock.now()
        let lang = AppLanguage.current
        let m = TaxboxModel.load(year: year ?? StickerEngine.currentTaxYear(now: now), onlyClaimed: onlyClaimed,
                                 onlyOnline: onlyOnline, expanded: expanded, context: context, now: now, lang: lang)
        STPage(full: true) {
            STBackHeader(back: router.backLabelChannel.title(english: en), title: StickerCopy.taxboxTitle(lang), tool: "export",
                         onBack: { router.pop() }, onTool: { router.present(.taxExport(taxYear: m.year)) })
            STBlackBlock(k: m.key, big: m.big, bigPlaceholder: m.bigPlaceholder, side: m.side,
                         capL: STStripPart(m.capL), capR: STStripPart(m.capR)) {
                STTag(m.span, style: .ghost)
            }
            STFilters(items: m.filters, selected: m.selectedFilters, onSelect: select)
            TaxboxReceipt(model: m, lang: lang,
                          onOpen: { router.push(.receipt($0)) },
                          onNote: { noteTarget = $0 },
                          onToggle: { expanded.toggle() })
            STNote(StickerCopy.taxboxNote(lang))
            // 底部 dock 盖着的那一截：dock 54 高、离屏幕底 30（Duo 24，读 `stPane.dockBottom`）、上面留 12；页面底部已经让过 home 条（34）。
            STDockTail()
        }
        .overlay(alignment: .bottom) {
            STDock(fades: scrollsDown) {
                STButton(StickerCopy.exportDock(lang), icon: "export", style: .lime, expand: true) {
                    router.present(.taxExport(taxYear: m.year))
                }
            }
            .ignoresSafeArea(.container, edges: .bottom)
        }
        .stScrollsDown($scrollsDown)
        .overlay { noteSheetLayer }
        .onChange(of: noteTarget) { _, id in if let id { lastNoteTarget = id } }
        .onStickerDataChange { version &+= 1 }
    }

    private func select(_ item: STFilterItem) {
        switch item.id {
        case TaxboxModel.claimedID: onlyClaimed.toggle()
        case TaxboxModel.onlineID: onlyOnline.toggle()
        default:
            if item.id.hasPrefix("year:"), let y = Int(item.id.dropFirst("year:".count)) {
                year = y
                expanded = false
            }
        }
    }

    private var noteSheetLayer: some View {
        STSheetHost(isPresented: Binding(get: { noteTarget != nil }, set: { if !$0 { noteTarget = nil } })) {
            if let id = noteTarget ?? lastNoteTarget {
                TaxNoteSheet(receiptID: id, close: { noteTarget = nil })
            }
        }
        .ignoresSafeArea()
    }
}

// MARK: - 鞋盒那张小票

/// 行能长按（写一句报税备注 / 看这张）、小计能点（展开 / 收起）：都走设计层 `STReceipt` 的 `rowMenu` / `onTapTotal`
/// （D2 收编：原来这里自己摆行和小计行的副本）。行的 id 就是小票的 UUID（`TaxboxModel` 里 `STReceiptRowModel.id = tx.id.uuidString`）。
private struct TaxboxReceipt: View {
    let model: TaxboxModel
    let lang: String
    var onOpen: (UUID) -> Void
    var onNote: (UUID) -> Void
    var onToggle: () -> Void

    var body: some View {
        if model.isEmpty {
            STReceipt(head: model.head, headR: model.headR, lines: [model.emptyLine])
        } else {
            STReceipt(head: model.head, headR: model.headR, rows: model.rows.map(\.model),
                      total: (model.totalLabel, model.totalValue),
                      onTapRow: { r in if let id = UUID(uuidString: r.id) { onOpen(id) } },
                      rowMenu: { r in
                          guard let id = UUID(uuidString: r.id) else { return [] }
                          return [STReceiptMenuItem(StickerCopy.writeTaxNote(lang)) { onNote(id) },
                                  STReceiptMenuItem(StickerCopy.openReceipt(lang)) { onOpen(id) }]
                      },
                      onTapTotal: onToggle,
                      totalHint: model.hiddenCount > 0 ? L("展开全部", "Show all") : L("收起", "Collapse"))
        }
    }
}

// MARK: - 报税备注弹层（39 同款）

/// 「写一句报税备注」：REASON 一格（= `taxNote`，小票备注不动）+ 常写 + 取消 / 写好。写 `StickerEngine.setTaxNote`（可撤销）。
struct TaxNoteSheet: View {
    let receiptID: UUID
    var close: () -> Void

    @Environment(\.modelContext) private var context

    init(receiptID: UUID, close: @escaping () -> Void) {
        self.receiptID = receiptID
        self.close = close
    }

    var body: some View {
        if let tx = StickerEngine.receipt(receiptID, context: context) {
            // 常写在外层查一次：里面每打一个字都会重画。
            TaxNoteSheetBody(tx: tx, often: TaxNoteOften.notes(context: context, lang: AppLanguage.current), close: close)
        } else {
            StickerGoneSheet(close: close)
        }
    }
}

private struct TaxNoteSheetBody: View {
    let tx: Transaction
    let often: [String]
    var close: () -> Void

    @Environment(\.modelContext) private var context
    @State private var text: String
    @State private var failed: String?

    init(tx: Transaction, often: [String], close: @escaping () -> Void) {
        self.tx = tx
        self.often = often
        self.close = close
        _text = State(initialValue: tx.taxNote ?? "")
    }

    var body: some View {
        let lang = AppLanguage.current
        let money = (tx.amount < 0 ? "+" : "") + StickerFormat.exact(abs(tx.amount), tx.currencyCode)
        STBottomSheet(title: StickerCopy.taxNoteTitle(merchant: tx.merchant, money: money, lang: lang),
                      sub: StickerCopy.taxNoteSub(date: tx.date, shop: tx.category, year: StickerEngine.taxYear(of: tx.date), lang: lang)) {
            StickerFailLine(text: failed)
            STFields {
                // 一出来就弹系统键盘；夹具实拍不弹（共享模拟器上第一次弹键盘会盖一层系统引导，U2 撞过）。
                ReceiptTextField(k: "REASON", text: $text, placeholder: StickerCopy.taxNotePlaceholder(lang),
                                 ghost: StickerCopy.taxNoteGhost(lang), stacksGhost: true,
                                 autoFocus: !SharedModelContainer.shared.isMockupFixture, onCommit: save)
            }
            STFilters(items: [.label(StickerCopy.taxNoteOften(lang))] + often.map { STFilterItem.chip($0) }) { item in
                append(item.title)
            }
        } buttons: {
            STButton(StickerCopy.cancel(lang), style: .paper, small: true, expand: true, action: close)
            STButton(StickerCopy.taxNoteConfirm(lang), icon: "check", style: .lime, small: true, expand: true, action: save)
        }
    }

    /// 点「常写」：空的就填上，有字就接在后面，已经有了不重复（同 39）。
    private func append(_ word: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { text = word } else if !t.contains(word) { text = t + " · " + word }
    }

    private func save() {
        do {
            try StickerEngine.setTaxNote(text, on: tx, context: context)
            close()
        } catch StickerEngine.Refusal.unchanged {
            close()
        } catch {
            failed = StickerCopy.paperJam()
        }
    }
}

/// 报税备注的「常写」：贴了税的小票的报税备注（`taxNote`）里写过 ≥ 2 次、≤ 12 个字的四句（多的在前，一样多看最近）；不够用常见说法补。
enum TaxNoteOften {
    static func notes(context: ModelContext, lang: String) -> [String] {
        let tag: String? = Transaction.taxRelevantTag
        let rows = (try? context.fetch(FetchDescriptor<Transaction>(predicate: #Predicate { $0.taxTag == tag }))) ?? []
        return pick(rows.compactMap { tx in tx.taxNote.map { ($0, tx.date) } }, lang: lang)
    }

    /// 纯函数：（备注, 日子）→ 四句。
    static func pick(_ notes: [(String, Date)], lang: String) -> [String] {
        var count: [String: Int] = [:]
        var latest: [String: Date] = [:]
        for (raw, date) in notes {
            let n = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !n.isEmpty, n.count <= 12 else { continue }
            count[n, default: 0] += 1
            latest[n] = max(latest[n] ?? .distantPast, date)
        }
        var out = count.filter { $0.value >= 2 }.keys.sorted { a, b in
            if count[a] != count[b] { return (count[a] ?? 0) > (count[b] ?? 0) }
            return (latest[a] ?? .distantPast) > (latest[b] ?? .distantPast)
        }
        for d in StickerCopy.taxNoteDefaults(lang) where out.count < 4 && !out.contains(d) { out.append(d) }
        return Array(out.prefix(4))
    }
}

// MARK: - 共用的小件

/// 弹层里写不进去的那一行橙字。
struct StickerFailLine: View {
    let text: String?
    var body: some View {
        if let text { STNote(text, color: ST.Color.orange) }
    }
}

/// 要改的那一行已经不在了（别处删了 / 撤销了）。
struct StickerGoneSheet: View {
    var close: () -> Void
    var body: some View {
        STBottomSheet(title: L("这一张已经不在了", "This one is gone"),
                      sub: L("删了或撤销了，回执里能找回来", "Deleted or undone; History can bring it back")) {
            EmptyView()
        } buttons: {
            STButton(StickerCopy.done(), style: .lime, small: true, expand: true, action: close)
        }
    }
}

extension View {
    /// 库存盘之后（主线程）调一次 `action`（数都是重画时现读的：记一张、改备注、撤销、快捷指令进来的小票…都让页面重画）。
    func onStickerDataChange(_ action: @escaping () -> Void) -> some View {
        onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave).receive(on: DispatchQueue.main)) { _ in
            action()
        }
    }
}
