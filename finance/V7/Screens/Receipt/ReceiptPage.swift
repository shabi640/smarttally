//
//  ReceiptPage.swift
//  finance · v7 屏幕组 U2（进店与小票）—— 14 一张小票（路由 `.receipt(id)`）
//
//  screens.html ENTRY_PAGE：‹ 街区 ·「小票」· ⋯ → 小票（顶上小地图：有坐标才有；行：时刻 · 商家〔补记〕· 店 · 备注 · 金额；
//  PAID〔已记〕；GBP · 卡 · 线下 │ 本月第 12 次来吃饭铺）→ 字段（tight）：
//  AMOUNT〔改〕→ 60 · SHOP〔换店〕→ 58 · WHERE〔地图〕→ 26 · TIME〔改〕→ 40 · NOTE〔改〕→ 39 · TAGS〔贴纸〕→ 64 ·
//  ADDED「11 月 24 日 09:12 补记的」〔+1 章〕（只有补记的才有）→ 掌柜一句（事实）→「撤销」「删除」（47，橙字黑钮）。
//  来路 / 去路照 UI-SPEC §3.13：‹ 回上一页（街区频道里就是 01）；⋯ → 31 搜索；地图 → 26 今天的路线。
//  「撤销」= 撤销最近一条涉及这张小票、还能撤销的回执（没有就灰着）；撤销掉的是「记了这张」⇒ 小票没了，退回上一页。
//  钱庄的行（借还 / 进账 / 存取）没有店：SHOP 印「钱庄」、不给换店，WHERE 不印。
//  别人付的 AA（119，UI-SPEC §3.20；`IOUEngine.owedShare` 认）：顶上是那张两段的小票（`OwedShareReceiptFace`），字段多三行 ——
//  PAID 谁付的〔换人〕→ 120 · AA 怎么分的〔改〕→ 121 · IOU 那张欠条〔欠条〕→ 96；AMOUNT 写「£24.00 · 我的那份」，点「改」开的也是 121
//  （我的那份是算出来的）。120 / 121 是本页弹层（`OwedShareSheets.swift`），按了走 `IOUEngine.changePayer / changeSplit`。
//

import SwiftUI
import SwiftData

struct ReceiptPage: View {
    let receiptID: UUID

    @Environment(AppRouter.self) private var router
    @Environment(KeeperBridge.self) private var bridge
    @Environment(\.modelContext) private var context
    @Environment(\.colorScheme) private var scheme

    @State private var snapshot: UIImage?
    @State private var failed: String?
    /// 别人付的 AA 上开着的本页弹层（120 谁付的 / 121 怎么分的）。
    @State private var owedSheet: OwedReceiptSheet?
    @State private var lastOwedSheet: OwedReceiptSheet?

    init(_ receiptID: UUID) { self.receiptID = receiptID }

    var body: some View {
        ZStack {
            STPage(full: true) {
                STBackHeader(back: backLabel, title: L("小票", "Receipts"), tool: "more",
                             onBack: { router.pop() }, onTool: { router.push(.search(nil)) })
                if let tx = ReceiptRules.transaction(receiptID, context: context) {
                    content(tx)
                } else {
                    STNote(L("这张小票已经不在了（删了或撤销了），回执里能找回来。", "This receipt is gone (deleted or undone). History can bring it back."))
                }
            }
            STSheetHost(isPresented: Binding(get: { owedSheet != nil }, set: { if !$0 { owedSheet = nil } })) {
                if let s = owedSheet ?? lastOwedSheet {
                    OwedReceiptSheets(receiptID: receiptID, sheet: s, close: { owedSheet = nil })
                }
            }
            .ignoresSafeArea()
        }
        .onChange(of: owedSheet) { _, s in if let s { lastOwedSheet = s } }
        .onAppear { openMockupSheet() }
    }

    /// 稿图屏 120 / 121：进来就开那一层（`OwedReceiptSheet.pending`，取了就清）。
    private func openMockupSheet() {
        guard let s = OwedReceiptSheet.pending else { return }
        OwedReceiptSheet.pending = nil
        owedSheet = s
    }

    private var backLabel: String {
        switch router.channel {
        case .street: return L("街区", "Street")
        case .board: return L("告示", "Board")
        case .ledger: return L("账本", "Ledger")
        case .keeper: return L("掌柜", "Keeper")
        }
    }

    @ViewBuilder private func content(_ tx: Transaction) -> some View {
        let cur = ReceiptRules.code(tx.currencyCode)
        let isShop = ReceiptRules.isShopReceipt(tx) || tx.isClaim
        let stop = RouteEngine.stop(of: tx)
        let stamps = StampEngine.awards(sourceID: tx.id, kinds: AwardKind.stampKinds, context: context)
            .filter { $0.revokedAt == nil }.count
        let owed = IOUEngine.owedShare(of: tx, context: context)
        receipt(tx, cur: cur, isShop: isShop, stop: stop, owed: owed)
            .task(id: stop) { await loadSnapshot(stop) }
        STFields(tight: true) {
            row(k: "AMOUNT", v: owed.map { OwedReceiptCopy.amountRow($0) } ?? amountText(tx, cur: cur), tag: L("改", "edit")) {
                // 写了一共的：我的那份是算出来的，「改」开的是 121（店里那张和欠条一起改）。
                // 没写一共的（只知道我的那份）：开 60，同样两样一起改成同一个数（S5 · RULINGS F9-64；60 上的单子照 121 的句式印两样怎么变）。
                // 欠条本身（借出 / 借入那一行，从搜索页点进来的）：开欠条自己的那一页（RULINGS H5-108 ⑤ A · W11 设计页 §1.5-d）。
                if ReceiptRules.opensIOUSheet(tx) { router.push(.iou(tx.id)) }
                else if owed?.facts != nil { owedSheet = .split } else { router.present(.amount(receiptID: tx.id)) }
            }
            if isShop {
                row(k: "SHOP", v: ReceiptCopy.shopLabel(canonical: tx.category), tag: L("换店", "move")) {
                    router.present(.pickEntryShop(receiptID: tx.id))
                }
            } else {
                STField(k: "SHOP", v: ReceiptCopy.shopName(canonical: DefaultShops.bankCategoryName), tight: true)
            }
            if let whereText = whereText(tx, stop: stop) {
                if stop != nil {
                    row(k: "WHERE", v: whereText, tag: L("地图", "map")) { router.push(.dayRoute(dayKey: tx.dayKey)) }
                } else {
                    STField(k: "WHERE", v: whereText, tight: true)
                }
            }
            if let owed {
                OwedReceiptRows(share: owed, open: { owedSheet = $0 }, openIOU: { router.push(.iou(owed.debt.id)) })
            }
            row(k: "TIME", v: ReceiptFormat.monthDayTime(tx.date), tag: L("改", "edit")) { router.present(.time(receiptID: tx.id)) }
            row(k: "NOTE", v: TransactionManager.normalizedNote(tx.note), placeholder: L("写一句（写了多一个章）", "Add a note (+1 stamp)"),
                tag: L("改", "edit")) { router.present(.note(receiptID: tx.id)) }
            Button { router.present(.tags(receiptID: tx.id)) } label: {
                ReceiptTagsField(marks: marks(tx, stop: stop), stickers: highlighted(tx), trailing: taxTrailing(tx))
                    .contentShape(Rectangle())
            }
            .buttonStyle(STPressStyle())
            if tx.isLateEntry {
                STField(k: "ADDED", v: addedText(tx), tag: stamps > 0 ? L("+1 章", "+1 stamp") : nil, tight: true)
            }
        }
        STKeeperBubble(text: failed.map { STStripPart($0) } ?? owed.map { OwedReceiptCopy.keeperLine($0) }
                       ?? keeperLine(tx, cur: cur, stamps: stamps))
        let undoRecord = ReceiptWriter.latestRecord(touching: tx.id, context: context)
        STButtonRow {
            STButton(ReceiptCopy.undo, icon: "undo", style: undoRecord == nil ? .dim : .paper, small: true, expand: true) {
                if let r = undoRecord { undo(r) }
            }
            STButton(ReceiptCopy.delete, style: .danger, small: true, expand: true) {
                if ReceiptRules.opensIOUSheet(tx) { router.push(.iou(tx.id)) } else { router.present(.deleteEntry(tx.id)) }   // ⑤ A，同上
            }
        }
        Color.clear.frame(height: 24)
    }

    // MARK: 小票

    private func receipt(_ tx: Transaction, cur: String, isShop: Bool, stop: STRouteStop?, owed: OwedShare?) -> some View {
        let big = ReceiptRules.isBig(tx, context: context)
        var tag: String?
        if tx.isLateEntry { tag = ReceiptCopy.lateTag } else if big { tag = ReceiptCopy.bigTag }
        let moneyIn = tx.amount < 0
        let sub = [isShop ? ReceiptCopy.shopLabel(canonical: tx.category) : ReceiptCopy.shopName(canonical: DefaultShops.bankCategoryName),
                   TransactionManager.normalizedNote(tx.note)].compactMap { $0 }.joined(separator: " · ")
        let row = STReceiptRowModel(id: tx.id.uuidString, tm: ReceiptFormat.hm(tx.date), n: tx.merchant, s: sub,
                                    amount: ReceiptFormat.plain(tx.amount, cur),
                                    kind: moneyIn ? .income : (big ? .big : .normal), tag: tag)
        // 119：别人付的 AA 顶上是那张两段的小票（同 113），页脚左边「GBP · 线下 · AA 4 人」。
        let face = owed.map { OwedShareReceiptFace(share: $0, context: context) }
        let total = face?.total ?? (moneyIn ? "RECEIVED" : "PAID", (moneyIn ? "+" : "") + ReceiptFormat.exact(abs(tx.amount), cur))
        let visit = ReceiptRules.visitIndex(of: tx, context: context)
        let right = visit.map { n in
            L("本月第 \(n) 次来\(ReceiptCopy.shopLabel(canonical: tx.category))",
              "Visit no. \(n) to \(ReceiptCopy.shopName(canonical: tx.category)) this month")
        } ?? ""
        return STReceipt(head: ReceiptFormat.receiptHead(tx.date),
                         headR: ReceiptFormat.receiptNo(ReceiptRules.receiptNumber(of: tx, context: context)),
                         rows: face?.rows ?? [row], total: total, stamp: ReceiptCopy.logged,
                         meta: [(face?.pageMetaLeft ?? paymentLine(tx, cur: cur), right)],
                         onTapRow: { if let face, $0.id == OwedShareReceiptFace.iouRowID { router.push(.iou(face.debtID)) } }) {
            if let stop {
                Button { router.push(.dayRoute(dayKey: tx.dayKey)) } label: {
                    STMapWrap(inReceipt: true) {
                        STMapBox(snapshot: snapshot, stops: [stop], mini: true, h: 64)
                    }
                }
                .buttonStyle(STPressStyle())
            }
        }
    }

    /// 「GBP · 卡 · 线下」：币种 · 卡（有卡名才印）· 线上 / 线下。
    private func paymentLine(_ tx: Transaction, cur: String) -> String {
        var parts = [cur]
        if let card = tx.cardName, !card.trimmingCharacters(in: .whitespaces).isEmpty { parts.append(L("卡", "card")) }
        parts.append(tx.isOnline ? L("线上", "online") : L("线下", "in person"))
        return parts.joined(separator: " · ")
    }

    private func amountText(_ tx: Transaction, cur: String) -> String {
        var parts = [(tx.amount < 0 ? "+" : "") + ReceiptFormat.exact(abs(tx.amount), cur), cur]
        if let card = tx.cardName, !card.trimmingCharacters(in: .whitespaces).isEmpty { parts.append(L("卡", "card")) }
        return parts.joined(separator: " · ")
    }

    private func whereText(_ tx: Transaction, stop: STRouteStop?) -> String? {
        if tx.isOnline { return L("线上 · 不上地图", "online · off the map") }
        guard let stop else { return nil }
        return "\(stop.label) · " + L("线下", "in person")
    }

    private func addedText(_ tx: Transaction) -> String {
        L("\(ReceiptFormat.monthDay(tx.createdAt)) \(ReceiptFormat.hm(tx.createdAt)) 补记的",
          "\(ReceiptFormat.monthDay(tx.createdAt, lang: "en")) \(ReceiptFormat.hm(tx.createdAt)) · logged late")
    }

    /// TAGS 一行的普通字：补记 · 线上 / 线下 · AA · 报销 · 退款（税 / 保 另画成黑底荧光黄的小块）。
    private func marks(_ tx: Transaction, stop: STRouteStop?) -> [String] {
        var out: [String] = []
        if tx.isLateEntry { out.append(L("补记", "Late")) }
        if tx.isOnline { out.append(L("线上", "Online")) } else if stop != nil { out.append(L("线下", "In person")) }
        if tx.isAA { out.append(L("AA", "Split")) }
        if tx.isClaim { out.append(L("报销", "Claim")) }
        if StickerEngine.has(.refund, tx) { out.append(L("退款", "Refund")) }
        return out
    }

    private func highlighted(_ tx: Transaction) -> [String] {
        var out: [String] = []
        if tx.isTax { out.append(Sticker.tax.label()) }
        if tx.warrantyUntil != nil { out.append(Sticker.warranty.label()) }
        return out
    }

    /// 税那块后面跟的报税备注（稿图 14「税 和客户吃饭」；R3 之后它在 `taxNote`，不再是小票备注）。
    private func taxTrailing(_ tx: Transaction) -> String? {
        guard tx.isTax, let n = tx.taxNote?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty else { return nil }
        return n
    }

    // MARK: 掌柜一句

    private func keeperLine(_ tx: Transaction, cur: String, stamps: Int) -> STStripPart {
        var text = ""
        var bold: [String] = []
        let now = StreetClock.now()
        if ReceiptRules.isShopReceipt(tx), tx.amount > 0, let n = ReceiptRules.visitIndex(of: tx, context: context) {
            let rows = ReceiptRules.shopRows(like: tx, context: context)
            let current = PeriodEngine.range(containing: now).contains(tx.date)
            let upto = current ? rows.filter { $0.date < KeeperFacts.endOfToday(now) } : rows
            let total = ReceiptFormat.whole(ReceiptRules.sum(upto, currency: cur), cur)
            bold = ["\(n)", total]
            if current {
                let prev = KeeperFacts.previousSamePeriod(now: now)
                let prevRows = ReceiptRules.receipts(from: prev.start, to: prev.end, context: context).filter {
                    ReceiptRules.isShopReceipt($0) && ReceiptRules.code($0.currencyCode) == cur && ReceiptRules.sameShop($0.category, tx.category)
                }
                let last = ReceiptFormat.whole(ReceiptRules.sum(prevRows, currency: cur), cur)
                text = L("这家店本月第 \(n) 次，一共 \(total)，上月同期 \(last)。",
                         "Visit \(n) to this shop this month, total \(total), \(last) same time last month.")
            } else {
                let label = PeriodEngine.label(PeriodEngine.key(for: tx.date))
                text = L("这家店 \(label)第 \(n) 次，那个月一共 \(total)。", "Visit \(n) to this shop in \(label), \(total) that month.")
            }
        } else if !ReceiptRules.isShopReceipt(tx) {
            text = L("这张在钱庄：不算花掉、不算电力。", "This one lives in the Bank: not spending, not power.")
        } else {
            text = L("退款回来的，店里加回去。", "A refund: it goes back into the shop.")
        }
        if tx.isLateEntry, stamps > 0 {
            let cal = StreetClock.calendar
            let days = cal.dateComponents([.day], from: cal.startOfDay(for: tx.date), to: cal.startOfDay(for: tx.createdAt)).day ?? 0
            text += days == 1
                ? L("昨天的账今天补，一样盖章。", " Yesterday's entry logged today still gets its stamp.")
                : L("补记的账一样盖章。", " Late entries still get their stamp.")
        }
        return STStripPart(text, bold: bold)
    }

    // MARK: 动作

    private func row(k: String, v: String?, placeholder: String? = nil, tag: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            STField(k: k, v: v, placeholder: placeholder, tight: true) { STTag(tag, style: .ghost) }
                .contentShape(Rectangle())
        }
        .buttonStyle(STPressStyle())
    }

    private func undo(_ record: ChangeRecord) {
        do {
            try ReceiptWriter.undo(record, context: context)
            failed = nil
            if ReceiptRules.transaction(receiptID, context: context) == nil { router.pop() }
        } catch {
            failed = HistoryEngine.undoConflictLine(error) ?? ReceiptCopy.paperJam   // 撞车照实说为什么撤不了（FX-C）
        }
    }

    private func loadSnapshot(_ stop: STRouteStop?) async {
        guard let stop else { snapshot = nil; return }
        snapshot = await MapSnapshotService.image(for: [stop], size: CGSize(width: 338, height: 64), dark: scheme == .dark)
    }
}

/// TAGS 一行（STField 的版式：k 56 宽 · 值 · 第三列「贴纸」灰标签）：普通的记号用字，税 / 保画成黑底荧光黄的小块
/// （UI-SPEC §8「贴了『税』→ 小票 TAGS 多一张黑底荧光黄的『税』」；稿里 `<b style="background:var(--black);color:var(--lime)">税</b>`）。
struct ReceiptTagsField: View {
    let marks: [String]
    let stickers: [String]
    /// 贴纸块后面跟的一句（报税备注），没有就不画。
    var trailing: String? = nil

    @Environment(\.stEnglish) private var en
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let light = scheme == .light
        HStack(alignment: .center, spacing: 10) {
            Text(verbatim: "TAGS")
                .stType(.mono(9, lh: 1.3, em: en ? 0.12 : 0.18))
                .foregroundStyle(ST.Color.ink2)
                .frame(width: 56, alignment: .leading)
            HStack(spacing: 6) {
                if marks.isEmpty && stickers.isEmpty {
                    Text(verbatim: L("没贴", "none"))
                        .stType(.sans(.medium, 15, lh: 1.3))
                        .foregroundStyle(ST.Color.ink3)
                } else {
                    let plain = marks.joined(separator: " · ") + (stickers.isEmpty || marks.isEmpty ? "" : " ·")
                    if !plain.isEmpty {
                        Text(verbatim: plain).stType(.sans(.bold, 15, lh: 1.3)).foregroundStyle(ST.Color.ink).fixedSize()
                    }
                    ForEach(stickers, id: \.self) { s in
                        // 稿里是行内 `color: var(--lime)`（固定 #D8FF2A，两种主题都一样），不是 --lime-text。
                        Text(verbatim: s)
                            .stType(.sans(.bold, 15, lh: 1.3))
                            .foregroundStyle(ST.Color.lime)
                            .fixedSize()
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(ST.Color.black)
                    }
                    if let trailing {
                        Text(verbatim: trailing).stType(.sans(.bold, 15, lh: 1.3)).foregroundStyle(ST.Color.ink).lineLimit(1)
                    }
                }
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .clipped()
            STTag(L("贴纸", "stickers"), style: .ghost)
        }
        .padding(.vertical, 7)
        .padding(.horizontal, 14)
        .frame(minHeight: 40)
        .frame(maxWidth: .infinity)
        .background(light ? ST.Color.pureWhite : ST.Color.panel)
        .stBorder(2, light ? ST.Color.hex(0xD6D4CC) : ST.Color.line)
    }
}

// MARK: - 119 别人付的 AA：多出来的三行与两层

/// 119 上开的本页弹层。
enum OwedReceiptSheet: Hashable {
    /// 120 谁付的（记上之后）；`preselect` = 一开始选中哪一行（稿图屏用）。
    case whoPaid(preselect: String?)
    /// 121 怎么分的（记上之后）/ 没写一共的：补上一共和人数。
    case split
    /// 稿图屏 121 的那一刻：人数已经点成了 `people`。
    case splitPreset(people: Int)
    /// 稿图屏 128 / 140 的那一刻：切到了「我的那份自己填」，我的那份填着 `mine`、人数 `people`。
    case splitCustom(people: Int, mine: Double)

    static var whoPaid: OwedReceiptSheet { .whoPaid(preselect: nil) }

    /// 稿图屏（120 / 121）要小票页一进来就开的那一层；页取了就清。
    @MainActor static var pending: OwedReceiptSheet?
}

@MainActor
enum OwedReceiptCopy {

    /// AMOUNT：「£24.00 · 我的那份」。
    static func amountRow(_ share: OwedShare, lang: String = AppLanguage.current) -> String {
        L("\(ReceiptFormat.exact(share.mine, share.currency)) · 我的那份", "\(ReceiptFormat.exact(share.mine, share.currency)) · my share", lang)
    }

    /// AA：「4 人 · 平分 · 一共 £96」；我的那份不是平分出来的：「4 人 · 自定 · 一共 £100」；没写一共 = nil（印灰字占位）。
    static func aaRow(_ share: OwedShare, lang: String = AppLanguage.current) -> String? {
        guard let facts = share.facts else { return nil }
        let total = ReceiptFormat.trimmed(facts.total, share.currency)
        return share.isEven
            ? L("\(facts.people) 人 · 平分 · 一共 \(total)", "\(facts.people) people · even · \(total) in all", lang)
            : L("\(facts.people) 人 · 自定 · 一共 \(total)", "\(facts.people) people · custom · \(total) in all", lang)
    }

    /// IOU（新稿 119 / 138 / 139）：「我欠小李 £24 · 还没还」/「我欠小李 · 还了 £10 · 剩 £14」/「我欠小李 £24 · 还清了」。
    static func iouRow(_ share: OwedShare, lang: String = AppLanguage.current) -> String {
        let c = share.currency
        let owed = ReceiptFormat.trimmed(share.owed, c)
        if share.settled {
            return L("我欠\(share.payer) \(owed) · 还清了", "I owe \(share.payer) \(owed) · settled", lang)
        }
        if share.repaid > 0 {
            let r = ReceiptFormat.trimmed(share.repaid, c)
            let left = ReceiptFormat.trimmed(max(0, share.owed - share.repaid), c)
            return L("我欠\(share.payer) · 还了 \(r) · 剩 \(left)", "I owe \(share.payer) · repaid \(r) · \(left) left", lang)
        }
        return L("我欠\(share.payer) \(owed) · 还没还", "I owe \(share.payer) \(owed) · not repaid", lang)
    }

    /// 掌柜那句（新稿 119 / 138 / 139；英文 i18n-en-7.js）：
    /// 没还过「记了两样：吃饭铺 £24 和欠条我欠小李 £24。换人、改 AA、撤销、删除，都是两样一起。」；
    /// 还了一部分「欠条还了 £10，还剩 £14。我的那份不小于 £10 就能改；换人要先撤销那次还款。」；
    /// 还清了「欠条还清了。我的那份改大了，多的算还欠着；不能比 £24 小。换人要先撤销还款。」
    static func keeperLine(_ share: OwedShare, lang: String = AppLanguage.current) -> STStripPart {
        let c = share.currency
        let mine = ReceiptFormat.trimmed(share.mine, c)
        let owed = ReceiptFormat.trimmed(share.owed, c)
        let zh = lang.hasPrefix("zh")
        if share.settled {
            let r = ReceiptFormat.trimmed(share.repaidShown, c)
            return zh ? STStripPart("欠条还清了。我的那份改大了，多的算还欠着；不能比 \(r) 小。换人要先撤销还款。", bold: ["还清了"])
                      : STStripPart("IOU is settled. Raising my share reopens it; not below \(r). New payer: undo the repayment.", bold: ["is settled"])
        }
        if share.repaid > 0 {
            let r = ReceiptFormat.trimmed(share.repaid, c)
            let left = ReceiptFormat.trimmed(max(0, share.owed - share.repaid), c)
            return zh ? STStripPart("欠条还了 \(r)，还剩 \(left)。我的那份不小于 \(r) 就能改；换人要先撤销那次还款。", bold: [r])
                      : STStripPart("Repaid: \(r), \(left) left. My share can be \(r) or more; to change payer, undo the repayment.", bold: [r])
        }
        if zh {
            let owe = "我欠\(share.payer) \(owed)"
            return STStripPart("记了两样：\(ReceiptCopy.shopLabel(canonical: share.receipt.category, lang: lang)) \(mine) 和欠条\(owe)。换人、改 AA、撤销、删除，都是两样一起。",
                               bold: [mine, owe])
        }
        let owe = "I owe \(share.payer) \(owed)"
        return STStripPart("Two things logged: \(ReceiptCopy.shopName(canonical: share.receipt.category, lang: lang)) \(mine) and the IOU \(owe). Edits and undo act on both.",
                           bold: [mine, owe])
    }

    /// 写不下去时给用户看的那一句。
    static func failure(_ error: Error, lang: String = AppLanguage.current) -> String {
        if let e = error as? OwedShareRefusal {
            switch e {
            case .repaid(let amount, let currency):
                let money = STMoney.compact(amount, currency)
                return amount > 0
                    ? L("这张欠条已经还过 \(money)，先撤销那次还款", "\(money) is already repaid on this IOU; undo that repayment first", lang)
                    : L("这张欠条已经结清了，先撤销那次还款", "This IOU is already settled; undo that repayment first", lang)
            case .belowRepaid(let repaid, let currency):
                // S5 · F9-64：还过一部分的欠条，新的数比已还的小。
                let money = STMoney.compact(repaid, currency)
                return L("这张欠条已经还过 \(money)，新的数不能比它小", "\(money) is already repaid on this IOU; the new amount can't be lower", lang)
            case .notOwedShare, .unchanged, .missingPayer:
                break
            }
        }
        return LedgerWriteGate.failureLine(otherwise: L("出票口卡纸了，再来一次", "The printer jammed, try again", lang), lang: lang)
    }
}

/// 119 多出来的三行：PAID〔换人〕/ AA〔改〕/ IOU〔欠条〕。
struct OwedReceiptRows: View {
    let share: OwedShare
    let open: (OwedReceiptSheet) -> Void
    let openIOU: () -> Void

    var body: some View {
        row(k: "PAID", v: ReceiptCopy.paidRow(payer: share.payer), tag: L("换人", "change")) { open(.whoPaid) }
        row(k: "AA", v: OwedReceiptCopy.aaRow(share), placeholder: ReceiptCopy.addSplitPlaceholder(), tag: L("改", "edit")) { open(.split) }
        row(k: "IOU", v: OwedReceiptCopy.iouRow(share), tag: L("欠条", "IOU"), action: openIOU)
    }

    private func row(k: String, v: String?, placeholder: String? = nil, tag: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            STField(k: k, v: v, placeholder: placeholder, tight: true) { STTag(tag, style: .ghost) }
                .contentShape(Rectangle())
        }
        .buttonStyle(STPressStyle())
    }
}

/// 119 上那两层（120 / 121）：从库里现取这张小票现在的样子拼模型，按了走引擎的两种写入。
struct OwedReceiptSheets: View {
    let receiptID: UUID
    let sheet: OwedReceiptSheet
    let close: () -> Void

    @Environment(\.modelContext) private var context
    @Environment(AppRouter.self) private var router

    var body: some View {
        if let share = IOUEngine.owedShare(of: receiptID, context: context) {
            let lang = AppLanguage.current
            let powerOn = ReceiptRules.countsInPower(share.receipt, status: PowerEngine.status(context: context))
            let day = ReceiptFormat.dot(share.receipt.date)
            switch sheet {
            case .whoPaid(let preselect):
                WhoPaidSheet(model: WhoPaidSheetModel(stage: .logged, payer: share.payer, mine: share.owed, currency: share.currency,
                                                      people: share.facts?.people, total: share.facts?.total,
                                                      shop: share.receipt.category, powerOn: powerOn, day: day,
                                                      repaid: Self.repaidForSheet(share),
                                                      known: WhoPaidSheetModel.knownPeople(excluding: share.debt.id, context: context, lang: lang),
                                                      settled: share.settled),
                             preselect: preselect, onCancel: close, onConfirm: { choice in
                    do {
                        try IOUEngine.changePayer(of: receiptID, to: choice, context: context)
                        close()
                        return nil
                    } catch {
                        return OwedReceiptCopy.failure(error, lang: lang)
                    }
                }, onOpenIOU: {
                    // 新稿 141：还过钱换不了人 ⇒ 「去那张欠条」（96），先撤销那次还款再回来换。
                    close()
                    router.push(.iou(share.debt.id))
                })
            case .split, .splitPreset, .splitCustom:
                OwedSplitSheet(model: Self.splitModel(share, sheet: sheet, powerOn: powerOn, day: day), onCancel: close) { r in
                    // 记上之后一共不会空着（`OwedSplitSheetModel.totalMayBeEmpty` 只放进店页上补的那种）。
                    guard let total = r.total else { return nil }
                    do {
                        try IOUEngine.changeSplit(of: receiptID, total: total, people: r.people, mine: r.even ? nil : r.mine,
                                                  context: context)
                        close()
                        return nil
                    } catch {
                        return OwedReceiptCopy.failure(error, lang: lang)
                    }
                }
            }
        } else {
            // 这张已经不是「别人付的」了（刚换成我付的 / 撤销了）：滑下去那一下什么都不画。
            Color.clear.frame(height: 1)
        }
    }

    /// 两层上「已经还过多少」：没还过 = 0；盖了结清而账上没有还款行的按原额算（一样先撤销才能改）。
    static func repaidForSheet(_ share: OwedShare) -> Double { share.repaidShown }

    /// 121 的模型：写了一共的 = 改（填着现在的一共、人数、分法）；没写的 = 补（一共空着、人数从 2 起）。
    static func splitModel(_ share: OwedShare, sheet: OwedReceiptSheet = .split, powerOn: Bool, day: String) -> OwedSplitSheetModel {
        var people = share.facts?.people ?? 2
        if case .splitPreset(let n) = sheet { people = n }
        var custom = share.facts != nil && !share.isEven
        var customMine: Double? = custom ? share.mine : nil
        if case .splitCustom(let n, let mine) = sheet { people = n; custom = true; customMine = mine }
        return OwedSplitSheetModel(stage: .logged, hadFacts: share.facts != nil, payer: share.payer, currency: share.currency,
                                   said: share.mine, oldTotal: share.facts?.total, oldPeople: share.facts?.people,
                                   shop: share.receipt.category, powerOn: powerOn, day: day,
                                   repaid: repaidForSheet(share),
                                   total: share.facts?.total, people: people,
                                   split: custom ? .custom : .even, customMine: customMine,
                                   settled: share.settled)
    }
}
