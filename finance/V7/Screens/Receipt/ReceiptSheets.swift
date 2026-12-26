//
//  ReceiptSheets.swift
//  finance · v7 屏幕组 U2（进店与小票）—— 14 一张小票上的六个弹层
//
//  39 改备注 `.note` · 40 改时间 `.time` · 47 删掉这张小票 `.deleteEntry` · 58 换店 `.pickEntryShop` · 60 改金额 `.amount` · 64 贴纸 `.tags`。
//  每个都是一张 `STBottomSheet`（暗幕 / 滑入 / 点暗幕关由壳的 STSheetHost 管）：标题一行黑体、副标题一行等宽灰字、中间这件事、
//  底下两颗钮（左取消、右确认；危险的确认用橙色）。写入只在确认之后（`ReceiptWriter`）；写不进去副标题下面一行橙字「出票口卡纸了，再来一次」。
//  文案照 screens.html 39-note / 40-time / 47-del-entry / 58-pick-entry / 60-amount / 64-tags 与 i18n-en-2 / -3 的词典。
//

import SwiftUI
import SwiftData

// MARK: - 共用

private func sheetMoney(_ tx: Transaction) -> String {
    (tx.amount < 0 ? "+" : "") + ReceiptFormat.exact(abs(tx.amount), tx.currencyCode)
}

/// 取消 + 确认两颗钮。
private struct SheetButtons: View {
    let confirm: String
    var icon: String = "check"
    var style: STButton.Style = .lime
    var enabled: Bool = true
    let onCancel: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        STButton(ReceiptCopy.cancel, style: .paper, small: true, expand: true, action: onCancel)
        STButton(confirm, icon: enabled ? icon : nil, style: enabled ? style : .dim, small: true, expand: true, action: onConfirm)
    }
}

/// 小票不在了（别处删了 / 撤销了）：关掉弹层。
private struct GoneSheet: View {
    @Environment(AppRouter.self) private var router
    var body: some View {
        STBottomSheet(title: L("这张小票已经不在了", "This receipt is gone"),
                      sub: L("删了或撤销了，回执里能找回来", "Deleted or undone; History can bring it back")) {
            EmptyView()
        } buttons: {
            STButton(ReceiptCopy.ok, style: .lime, small: true, expand: true) { router.dismissSheet() }
        }
    }
}

private struct FailLine: View {
    let text: String?
    var body: some View {
        if let text { STNote(text, color: ST.Color.orange) }
    }
}

// MARK: - 39 改备注

struct NoteSheet: View {
    let receiptID: UUID
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context

    init(receiptID: UUID) { self.receiptID = receiptID }

    var body: some View {
        if let tx = ReceiptRules.transaction(receiptID, context: context) {
            NoteSheetBody(tx: tx)
        } else {
            GoneSheet()
        }
    }
}

private struct NoteSheetBody: View {
    let tx: Transaction
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @State private var text: String
    @State private var failed: String?

    init(tx: Transaction) {
        self.tx = tx
        _text = State(initialValue: tx.note ?? "")
    }

    var body: some View {
        let hasNoteStamp = StampEngine.awards(sourceID: tx.id, kinds: [.noteStamp], context: context).contains { $0.revokedAt == nil }
        let shop = ReceiptRules.isShopReceipt(tx) || tx.isClaim
            ? ReceiptCopy.shopLabel(canonical: tx.category) : ReceiptCopy.shopName(canonical: DefaultShops.bankCategoryName)
        STBottomSheet(title: L("改备注 · \(tx.merchant) \(sheetMoney(tx))", "Edit note · \(tx.merchant) \(sheetMoney(tx))"),
                      sub: L("\(ReceiptFormat.dot(tx.date)) \(ReceiptFormat.hm(tx.date)) · \(shop) · 写了一句多一个章，改不扣",
                             "\(ReceiptFormat.dot(tx.date)) \(ReceiptFormat.hm(tx.date)) · \(shop) · a note earns a stamp, editing keeps it")) {
            FailLine(text: failed)
            STFields {
                // 一出来就弹系统键盘（契约 §2.2：kb 不做，用系统键盘）。稿图 39 也是键盘弹起、光标在框里，所以夹具实拍也弹
                // （U2 原来在夹具模式关掉它，是怕共享模拟器第一次弹键盘盖一层「滑动输入」引导；那层只出现一次，32 改名的实拍已经把它消掉了 —— 总控 11-09）。
                ReceiptTextField(k: "NOTE", text: $text, placeholder: L("写一句", "Add a note"),
                                 ghost: hasNoteStamp ? L("+1 章 · 已盖", "+1 stamp · done") : L("写一句多一个章", "+1 stamp for a note"),
                                 stacksGhost: true, autoFocus: true, onCommit: save)
            }
            STFilters(items: [.label(L("常写", "Often"))]
                        + ReceiptRules.frequentNotes(context: context).map { STFilterItem.chip($0) }) { item in
                append(item.title)
            }
        } buttons: {
            SheetButtons(confirm: L("改好", "Done"), onCancel: { router.dismissSheet() }, onConfirm: save)
        }
    }

    /// 点「常写」：空的就填上，有字就接在后面（「和同事 · 聊了下季度」），已经有了不重复。
    private func append(_ word: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { text = word } else if !t.contains(word) { text = t + " · " + word }
    }

    private func save() {
        do {
            try ReceiptWriter.editNote(tx, to: text, context: context)
            router.dismissSheet()
        } catch {
            failed = ReceiptCopy.paperJam
        }
    }
}

// MARK: - 40 改时间

struct TimeSheet: View {
    let receiptID: UUID
    @Environment(\.modelContext) private var context

    init(receiptID: UUID) { self.receiptID = receiptID }

    var body: some View {
        if let tx = ReceiptRules.transaction(receiptID, context: context) {
            TimeSheetBody(tx: tx)
        } else {
            GoneSheet()
        }
    }
}

private struct TimeSheetBody: View {
    let tx: Transaction
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @State private var date: Date
    @State private var failed: String?

    init(tx: Transaction) {
        self.tx = tx
        _date = State(initialValue: tx.date)
    }

    var body: some View {
        let now = StreetClock.now()
        let future = date > now
        STBottomSheet(title: L("改时间 · \(tx.merchant) \(sheetMoney(tx))", "Edit time · \(tx.merchant) \(sheetMoney(tx))"),
                      sub: L("现在 \(ReceiptFormat.monthDay(tx.date, lang: "zh-Hans")) \(ReceiptFormat.hm(tx.date)) · 改了账本里那一格跟着挪，章不动",
                             "Now \(ReceiptFormat.monthDay(tx.date, lang: "en")) \(ReceiptFormat.hm(tx.date)) · the ledger cell moves with it, stamps stay")) {
            FailLine(text: failed ?? (future ? L("还没到这个时候", "That time hasn't come yet") : nil))
            TimePickPanel(date: $date, now: now)
        } buttons: {
            SheetButtons(confirm: L("就 \(ReceiptFormat.dot(date)) \(ReceiptFormat.hm(date))", "Set \(ReceiptFormat.dot(date)) \(ReceiptFormat.hm(date))"),
                         enabled: !future, onCancel: { router.dismissSheet() }, onConfirm: save)
        }
    }

    private func save() {
        guard date <= StreetClock.now() else { return }
        do {
            try ReceiptWriter.editTime(tx, to: date, context: context)
            router.dismissSheet()
        } catch {
            failed = ReceiptCopy.paperJam
        }
    }
}

// MARK: - 47 删掉这张小票

struct DeleteEntrySheet: View {
    let receiptID: UUID
    @Environment(\.modelContext) private var context

    init(_ receiptID: UUID) { self.receiptID = receiptID }

    var body: some View {
        if let tx = ReceiptRules.transaction(receiptID, context: context) {
            DeleteEntrySheetBody(tx: tx)
        } else {
            GoneSheet()
        }
    }
}

private struct DeleteEntrySheetBody: View {
    let tx: Transaction
    @Environment(AppRouter.self) private var router
    @Environment(KeeperBridge.self) private var bridge
    @Environment(\.modelContext) private var context
    @State private var failed: String?

    var body: some View {
        let c = ReceiptConsequences.forDelete(tx, context: context)
        let late = tx.isLateEntry ? L(" · 补记的", " · logged late") : ""
        STBottomSheet(title: L("删掉这张小票？", "Delete this receipt?"),
                      sub: "\(tx.merchant) \(sheetMoney(tx)) · \(ReceiptFormat.dot(tx.date)) \(ReceiptFormat.hm(tx.date))\(late)") {
            FailLine(text: failed)
            STReceipt(lines: c.lines.map { ($0.k, $0.v) })
        } buttons: {
            SheetButtons(confirm: L("删掉", "Delete"), icon: "x", style: .orange,
                         onCancel: { router.dismissSheet() }, onConfirm: delete)
        }
    }

    /// 删掉 → 回到街区（UI-SPEC §3.13「删掉 → 01」）→ 掌柜条一句「删了，回执里能撤销」（UI-SPEC §8）。
    private func delete() {
        do {
            try ReceiptWriter.delete(tx, context: context)
            router.dismissSheet()
            router.popToRoot()
            bridge.say(ReceiptCopy.deletedLine)
        } catch {
            failed = ReceiptRules.bankEditFailure(error, tx: tx, context: context)   // W11：目标会变负的照实说，别的照旧「卡纸了」
        }
    }
}

// MARK: - 58 换店

struct PickEntryShopSheet: View {
    let receiptID: UUID
    @Environment(\.modelContext) private var context

    init(receiptID: UUID) { self.receiptID = receiptID }

    var body: some View {
        if let tx = ReceiptRules.transaction(receiptID, context: context) {
            PickEntryShopSheetBody(tx: tx)
        } else {
            GoneSheet()
        }
    }
}

/// 换店那张量到的两样（放在引用里、不进 @State：量的过程不重画）。
private final class ShopListMeasure {
    var rows: CGFloat = 0
    /// 中段内容的高（最新一次）。
    var content: CGFloat = 0
    /// 放不下时中段给过的最大高（`STShopPickerCap.available`）。
    var available: CGFloat = 0
    var task: Task<Void, Never>?
}

private struct PickEntryShopSheetBody: View {
    let tx: Transaction
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @State private var selected: String?
    @State private var remember = true
    @State private var failed: String?
    /// 放大显示的 320（题 619 A · 第 19 处）：店列表的最高收多少，开关才不压在钮后面。
    @Environment(\.stTight) private var tight
    @Environment(\.colorScheme) private var scheme
    @State private var listCap = STShopPickerCap.normal
    /// 量到的行高（记在这里、把列表的高钉住）：弹层中段在「能滑 / 不滑」之间换时里面整个重建，列表自己量的高从 0 起，
    /// 中段一时矮一时高 ⇒ 收完停在哪一种、下沿有没有渐隐时有时无（补修二）。
    @State private var listRows: CGFloat = 0
    @State private var listMeasure = ShopListMeasure()

    var body: some View {
        let shops = ShopsEngine.openShops(context: context)
        let current = shops.first { ReceiptRules.sameShop($0.name, tx.category) }
        let items = Self.items(shops: shops, current: current, currency: tx.currencyCode, context: context)
        let pick = selected ?? current?.id.uuidString
        STBottomSheet(title: L("这张换到哪家店？", "Move this receipt to which shop?"),
                      sub: L("\(tx.merchant) \(sheetMoney(tx)) · 现在在\(ReceiptCopy.shopLabel(canonical: tx.category)) · 换了店页和月结单跟着变，章不动",
                             "\(tx.merchant) \(sheetMoney(tx)) · now in \(ReceiptCopy.shopName(canonical: tx.category)) · shop page and statement follow, stamps stay")) {
            FailLine(text: failed)
            STShopPicker(items: items, selected: pick, maxHeight: listCap, onRowsHeight: tight ? rowsMeasured : nil) { selected = $0.id }
                .frame(height: tight && listRows > 0 ? STShopPickerCap.shown(rows: listRows, cap: listCap, border: listBorder) : nil, alignment: .top)
                .stDefaultMargin(top: 12)
            STList {
                STListRow(label: L("以后「\(tx.merchant)」都记到这家店", "Always file \"\(tx.merchant)\" here"),
                          small: L("成一条规则 · 掌柜下次直接带你去 · 设置 → 掌柜的规则里能改",
                                   "Becomes a rule · the Keeper takes you straight there next time · edit under Settings → Keeper's rules"),
                          toggle: $remember)
            }
        } buttons: {
            SheetButtons(confirm: L("就这家", "This one"), enabled: pick != nil,
                         onCancel: { router.dismissSheet() }, onConfirm: { save(pick) })
        }
        .onMiddleSizes(tight ? sizesMeasured : nil)
    }

    /// 店列表那圈框（白天 3、夜街 2，同 `STShopPicker`）。
    private var listBorder: CGFloat { scheme == .light ? 3 : 2 }

    private func rowsMeasured(_ height: CGFloat) {
        guard height > 0 else { return }
        listMeasure.rows = height
        if height != listRows { listRows = height }
        fitList()
    }

    private func sizesMeasured(_ content: CGFloat, _ given: CGFloat) {
        listMeasure.content = content
        listMeasure.available = STShopPickerCap.available(listMeasure.available, content: content, given: given)
        fitList()
    }

    /// 两样尺寸分头报上来，中间会有对不上的一拍：等它们停下来（0.12 秒没有新的）再收列表。
    private func fitList() {
        listMeasure.task?.cancel()
        listMeasure.task = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            let shown = STShopPickerCap.shown(rows: listMeasure.rows, cap: listCap, border: listBorder)
            guard listMeasure.available > 0 else { return }
            let next = STShopPickerCap.next(cap: listCap, shown: shown, cut: listMeasure.content - listMeasure.available)
            if next != listCap { listCap = next }
        }
    }

    /// 一排店：现在这家在最前，其余照街上的顺序（关掉的店不在里面）。
    /// 小字：「现在这家 · 12 次 · £388」「10 次 · £74 · 额度 £120」「8 次 · £226」「本月还没来过」「…· 自己开的」。
    static func items(shops: [TransactionCategory], current: TransactionCategory?, currency: String,
                      context: ModelContext) -> [STShopPickItem] {
        let tiles = StreetEngine.shops(currency: currency, context: context)
        let cur = ReceiptRules.code(currency)
        var ordered = shops
        if let current, let i = ordered.firstIndex(where: { $0.id == current.id }) {
            ordered.remove(at: i)
            ordered.insert(current, at: 0)
        }
        return ordered.map { (shop: TransactionCategory) -> STShopPickItem in
            let tile = tiles.first { $0.category.id == shop.id }
            var parts: [String] = []
            if shop.id == current?.id { parts.append(L("现在这家", "current")) }
            if let tile, tile.visits > 0 {
                parts.append(ReceiptCopy.visits(tile.visits))
                parts.append(ReceiptFormat.whole(tile.monthTotal, cur))
            } else {
                parts.append(L("本月还没来过", "not yet this month"))
            }
            if let limit = shop.monthlyLimit, limit > 0, cur == ReceiptRules.code(StreetSettings.homeCurrency) {
                parts.append(L("额度 \(ReceiptFormat.whole(limit, cur))", "limit \(ReceiptFormat.whole(limit, cur))"))
            }
            if shop.isUserCreated { parts.append(L("自己开的", "yours")) }
            return STShopPickItem(icon: shop.iconName, name: ReceiptCopy.shopName(shop), sub: parts.joined(separator: " · "),
                                  id: shop.id.uuidString)
        }
    }

    private func save(_ pick: String?) {
        guard let pick, let id = UUID(uuidString: pick), let shop = ShopsEngine.shop(id: id, context: context) else { return }
        do {
            try ReceiptWriter.editShop(tx, to: shop, remember: remember, context: context)
            router.dismissSheet()
        } catch {
            failed = ReceiptCopy.paperJam
        }
    }
}

// MARK: - 60 改金额

struct AmountSheet: View {
    let receiptID: UUID
    @Environment(\.modelContext) private var context

    init(receiptID: UUID) { self.receiptID = receiptID }

    var body: some View {
        if let tx = ReceiptRules.transaction(receiptID, context: context) {
            AmountSheetBody(tx: tx)
        } else {
            GoneSheet()
        }
    }
}

private struct AmountSheetBody: View {
    let tx: Transaction
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @State private var input: AmountInput
    @State private var failed: String?

    init(tx: Transaction) {
        self.tx = tx
        _input = State(initialValue: AmountInput(currency: tx.currencyCode, prefill: abs(tx.amount)))
    }

    var body: some View {
        let cur = ReceiptRules.code(tx.currencyCode)
        let options = AmountSuggestions.options(for: tx.amount, currency: cur)
        let value = input.value ?? 0
        let selected = options.first { MoneyRounding.toMinorUnits($0.value, code: cur).rounded() == MoneyRounding.toMinorUnits(value, code: cur).rounded() }
        let follows = followsLine(cur: cur)
        // S5 · F9-64：别人付的那种，欠条跟着改成同一个数 —— 单子照 121 的句式印两样怎么变；欠条那一头不让写时钮暗着。
        let owed = IOUEngine.owedShare(of: tx, context: context)
        let enabled = owed.map { OwedAmountSlip.amountSheetAllows($0, value: value) } ?? input.isPositive
        STBottomSheet(title: L("改金额 · \(tx.merchant)", "Edit amount · \(tx.merchant)"),
                      sub: L("现在 \(sheetMoney(tx)) · \(ReceiptFormat.dot(tx.date)) · \(follows.zh) · 章不动",
                             "Now \(sheetMoney(tx)) · \(ReceiptFormat.dot(tx.date)) · \(follows.en) · stamps stay")) {
            FailLine(text: failed)
            STAmountBox(currency: ReceiptFormat.boxCurrency(cur), amount: input.display)
            STFilters(items: options.map { STFilterItem.chip(AmountSuggestions.label($0, currency: cur), id: "\($0.kind)") },
                      selected: selected.map { ["\($0.kind)"] } ?? []) { item in
                if let o = options.first(where: { "\($0.kind)" == item.id }) { input.set(o.value, currency: cur) }
            }
            if let owed {
                // 比已还的小（新稿 140，改怎么分、直接改金额同一个规矩）：橙边纸条 + 单子只印一行「现在记的」，钮「先把数对上」。
                if let note = OwedAmountSlip.amountSheetNote(owed, value: value, lang: AppLanguage.current) {
                    OwedWarnNote(small: note.small, text: note.text, bold: note.bold)
                }
                STReceipt(lines: OwedAmountSlip.amountSheetLines(owed, value: value, powerOn: powerOn, lang: AppLanguage.current))
            }
            STNumPad { input.press($0) }
        } buttons: {
            let blocked = owed.map { OwedAmountSlip.amountSheetNote($0, value: value, lang: AppLanguage.current) != nil } ?? false
            SheetButtons(confirm: blocked ? L("先把数对上", "Fix the numbers first")
                                          : L("就 \(ReceiptFormat.exact(value, cur))", "Set \(ReceiptFormat.exact(value, cur))"),
                         enabled: enabled, onCancel: { router.dismissSheet() }, onConfirm: save)
        }
    }

    /// 这张算不算进电力（单子上那句「账本那格、电力跟着变」用）。
    private var powerOn: Bool { ReceiptRules.countsInPower(tx, status: PowerEngine.status(context: context)) }

    /// 「吃饭铺本月、账本 11.23 那格、电力都跟着变」：钱庄的行没有店和账本那格；没设电力 / 不算电力不提电力。
    private func followsLine(cur: String) -> (zh: String, en: String) {
        guard ReceiptRules.isShopReceipt(tx) else { return (zh: "钱庄那一行跟着变", en: "the Bank entry follows") }
        let dot = ReceiptFormat.dot(tx.date)
        let power = ReceiptRules.countsInPower(tx, status: PowerEngine.status(context: context))
        let shopZh = ReceiptCopy.shopLabel(canonical: tx.category, lang: "zh-Hans")
        let shopEn = ReceiptCopy.shopName(canonical: tx.category, lang: "en")
        return power
            ? (zh: "\(shopZh)本月、账本 \(dot) 那格、电力都跟着变", en: "\(shopEn) this month, the \(dot) ledger cell and power all follow")
            : (zh: "\(shopZh)本月、账本 \(dot) 那格都跟着变", en: "\(shopEn) this month and the \(dot) ledger cell follow")
    }

    private func save() {
        guard let value = input.value, value > 0 else { return }
        let owed = IOUEngine.owedShare(of: tx, context: context)
        if let owed, !OwedAmountSlip.amountSheetAllows(owed, value: value) { return }   // 钮暗着：单子上已经直说了为什么
        do {
            try ReceiptWriter.editAmount(tx, to: value, context: context)
            router.dismissSheet()
        } catch {
            failed = owed == nil ? ReceiptRules.bankEditFailure(error, tx: tx, context: context) : OwedReceiptCopy.failure(error)
        }
    }
}

// MARK: - 64 贴纸

struct TagsSheet: View {
    let receiptID: UUID
    @Environment(\.modelContext) private var context

    init(receiptID: UUID) { self.receiptID = receiptID }

    var body: some View {
        if let tx = ReceiptRules.transaction(receiptID, context: context) {
            TagsSheetBody(tx: tx)
        } else {
            GoneSheet()
        }
    }
}

private struct TagsSheetBody: View {
    let tx: Transaction
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @State private var staged: Set<Sticker>
    @State private var reason: String
    @State private var failed: String?

    init(tx: Transaction) {
        self.tx = tx
        _staged = State(initialValue: StickerEngine.stickers(of: tx))
        // REASON = 报税备注（`taxNote`，R3）：和小票备注 `note` 是两格，这里不再预填小票备注。
        _reason = State(initialValue: tx.taxNote ?? "")
    }

    /// 能贴的：税 / 保 / 线上任何小票都行；AA / 报销 / 退款只给店里的小票（E6 `checkCanSet`）。
    private var available: [Sticker] {
        let plain = ReceiptRules.isShopReceipt(tx)
        return Sticker.allCases.filter { s in
            switch s {
            case .tax, .warranty, .online: return true
            case .aa, .refund: return plain || staged.contains(s)
            case .claim: return (plain && tx.amount > 0) || staged.contains(s)
            }
        }
    }

    var body: some View {
        let position = StickerEngine.shoeboxPosition(of: tx, context: context)
        STBottomSheet(title: L("给这张贴纸 · \(tx.merchant) \(sheetMoney(tx))", "Stickers · \(tx.merchant) \(sheetMoney(tx))"),
                      sub: L("贴纸是小票上的记号：搜得到、筛得出、年底导得出；不改金额，不改章",
                             "Stickers are marks on a receipt: searchable, filterable, exportable; amount and stamps unchanged")) {
            FailLine(text: failed)
            STTagPicker(items: available.map { STTagPickItem($0.label(), sub: ReceiptCopy.stickerSub($0), id: $0.rawValue) },
                        selected: Set(staged.map(\.rawValue))) { item in
                guard let s = Sticker(rawValue: item.id) else { return }
                if staged.contains(s) { staged.remove(s) } else { staged.insert(s) }
            }
            if staged.contains(.tax) {
                STFields {
                    ReceiptTextField(k: "REASON", text: $reason, placeholder: L("报税备注", "tax note"),
                                     ghost: L("报税备注 · 可不写", "tax note · optional"), stacksGhost: true)
                    STField(k: "TAX YEAR", v: L("\(StickerEngine.taxYearLabel(position.taxYear)) · 4.6 起 · 这是第 \(position.position) 张",
                                                "\(StickerEngine.taxYearLabel(position.taxYear)) · from 6 Apr · receipt no. \(position.position)"))
                }
            }
            STNote(L("贴了「税」的小票都在账本的鞋盒里，年底一键导出给会计；贴了「保」的进保修柜，到期前一个月掌柜提一句。",
                     "Receipts stickered Tax live in the Ledger's Shoebox and export for your accountant in one go; Warranty ones go to Warranties, with a nudge a month before they expire."))
        } buttons: {
            SheetButtons(confirm: L("贴好", "Done"), onCancel: { router.dismissSheet() }, onConfirm: save)
        }
    }

    private func save() {
        do {
            // R3：走 `StickerEngine.applyStickers`（REASON 和 `taxNote` 比）；`ReceiptWriter.applyStickers` 拿它和小票备注比，拆成两格之后不对了。
            try StickerEngine.applyStickers(staged, on: tx, taxNote: staged.contains(.tax) ? reason : nil, context: context)
            router.dismissSheet()
        } catch {
            failed = ReceiptCopy.paperJam
        }
    }
}
