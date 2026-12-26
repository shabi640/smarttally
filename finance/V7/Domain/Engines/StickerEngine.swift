//
//  StickerEngine.swift
//  finance · v7 引擎（P1-E6：贴纸 · 鞋盒 · 保修柜）
//
//  64 屏六张贴纸：税 · 保 · 线上 · AA · 报销 · 退款（`Sticker`，契约 §4 的共用值类型）。契约 §5.6。
//  贴纸是小票上的记号：搜得到、筛得出、年底导得出；不改章（64 屏原话「不改金额，不改章」—— 退款是唯一翻金额符号的那张，简报定的）。
//
//  ## 每张贴纸落在哪一格（简报「贴纸」一条，逐条照做）
//  | 贴纸 | 贴上 | 撕掉 | 谁能贴 |
//  |---|---|---|---|
//  | 税 tax | `taxTag = "tax"`（REASON 写进 `taxNote`，R3） | nil，`taxNote` 一起清 | 任何小票 |
//  | 保 warranty | `warrantyUntil = 买的那天 + 1 年`（可传）+ 新建一件 `WarrantyItem`（`transactionID` 指回） | `warrantyUntil = nil` + 删掉指回它的那件（未归档的） | 任何小票 |
//  | 线上 online | `isOnline = true`，坐标与地名清掉 | `isOnline = false`（坐标回不来） | 任何小票 |
//  | AA aa | `splitTag = "shared"` | nil | 店里的普通小票（`entryKind == nil`） |
//  | 报销 claim | `entryKind = reimbursable`（和 E3 `IOUEngine.markClaim` 同一个口径：普通小票、金额 > 0） | 回到普通（还没到账的才能撕；到账了去钱庄） | 店里的普通正数小票 |
//  | 退款 refund | 金额翻成负数 | 翻回正数 | 店里的普通小票 |
//  ⚠️「报销」和 E3 的报销流程是同一件事：这里只翻档位并记 `addSticker` 回执，到账结算归 E3（`IOUEngine.claimPaid`）。
//
//  ## 报税备注（R3，2026-11-09）
//  64 屏 REASON「报税备注 · 可不写」、65 屏长按「写一句报税备注」写的是 `Transaction.taxNote`，⛔ 不再和小票备注 `note` 共用：
//  小票上的备注行照旧读 `note`；鞋盒（65）、导出鞋盒（66）的「报税备注」列、会计 PDF 读 `taxNote`。写报税备注不发「写了一句」的章
//  （E1 只看 `note`；64 屏「不改金额，不改章」）。撕掉「税」时 `taxNote` 一起清（`TransactionManager.applySticker`）。
//
//  ## 写入姿势（契约 §1.5：引擎之间只靠事件 / 回执 / 撤销载荷耦合）
//  先改库（`TransactionManager.applySticker`，只改字段）→ `post(.receiptPatched)`（处理器这一下若发了章，照样收进回执）
//  → 收这一下新发的章进回执 → `HistoryEngine.record`（一次 save；失败整趟 rollback）→ `post(.historyChanged)`。
//  撤销载荷：`.patchTransaction(before)`（整行回去，含 `taxNote`）+ 保修那一件的 `.deleteWarranty` / `.restoreWarranty` + 新发的章 `.revokeAwards`。
//
//  ## 保修件和小票的 `warrantyUntil` 保持一致（install 里的处理器）
//  U2 付款时带「保」、掌柜「洗衣机保两年」两条路只写小票的 `warrantyUntil`（E7-NOTES ⑤-7 / `TransactionManager+Keeper`），不建保修件。
//  ⇒ `install()` 登记一个便宜的处理器：小票写入 / 改动后，有 `warrantyUntil` 而没有指回它的在保件 → 补一件
//  （已经过保收起、日子也没变的那件算同一份，不补）；
//  日子变了 → 那件跟着改；`warrantyUntil` 清掉了 → 删掉指回它的那件（未归档的）。不记回执（回执是发起那一下的事）。
//

import Foundation
import SwiftData

enum StickerEngine {

    /// 贴不了 / 撕不了的原因（UI 按它说一句话）。
    enum Refusal: Error, Equatable {
        /// 这张贴纸本来就是这个状态（贴着的再贴、没贴的去撕）。
        case unchanged
        /// AA / 报销 / 退款只给店里的普通小票（进账、借还、金库的行不行）。
        case notAShopReceipt
        /// 报销只给花出去的正数小票。
        case notASpend
        /// 报销已经到账：撕不掉（到钱庄那边处理）。
        case alreadySettled
        /// 保修件找不到 / 已经删了。
        case notFound
        /// 日子不对（保到的日子早于买的日子、坏值）。
        case invalidDate
        /// 名字是空的（手登保修件）。
        case emptyName
    }

    // MARK: - 读

    /// 这张小票现在贴着哪些。
    static func stickers(of tx: Transaction) -> Set<Sticker> {
        Set(Sticker.allCases.filter { has($0, tx) })
    }

    /// 贴着这一张吗。
    static func has(_ sticker: Sticker, _ tx: Transaction) -> Bool {
        switch sticker {
        case .tax: return tx.isTax
        case .warranty: return tx.warrantyUntil != nil
        case .online: return tx.isOnline
        case .aa: return tx.isAA
        case .claim: return tx.isClaim
        // 店里的退款：普通小票、金额为负（进账 / 收回的钱也是负数，那些不叫退款）。
        case .refund: return tx.amount < 0 && LedgerEntryKind.normalized(tx.entryKind) == nil
        }
    }

    // MARK: - 贴 / 撕（契约）

    /// 贴一张。
    /// - Parameters:
    ///   - taxNote: 只对「税」：顺手写报税备注（`Transaction.taxNote`，不碰小票备注 `note`）；nil = 不动，空串 = 清空。
    ///   - warrantyUntil: 只对「保」：保到哪天；nil = 买的那天 + 1 年（简报）。
    @discardableResult
    static func set(_ sticker: Sticker, on tx: Transaction, actor: ChangeActor = .me,
                    taxNote: String? = nil, warrantyUntil: Date? = nil,
                    context: ModelContext) throws -> ChangeRecord {
        let noteChanges = sticker == .tax && taxNote.map { TransactionManager.normalizedNote($0) != tx.taxNote } == true
        if has(sticker, tx) {
            // 已经贴着：只剩报税备注要改 → 那是一次改备注（editNote），不是再贴一次。
            guard noteChanges else { throw Refusal.unchanged }
            return try setTaxNote(taxNote, on: tx, actor: actor, context: context)
        }
        try checkCanSet(sticker, tx)
        let manager = TransactionManager(context: context)
        let before = TransactionSnapshot(tx)
        var undo: [UndoOp] = [.patchTransaction(before: before)]
        var extraIDs: [UUID] = []
        var inserted: WarrantyItem?
        do {
            let until = sticker == .warranty ? (warrantyUntil ?? defaultWarrantyUntil(boughtOn: tx.date)) : nil
            if let until, !(until.timeIntervalSinceReferenceDate.isFinite) || until < StreetClock.startOfDay(tx.date) {
                throw Refusal.invalidDate
            }
            try manager.applySticker(sticker, on: true, to: tx, warrantyUntil: until)
            if sticker == .warranty, let until, warranty(forReceipt: tx.id, context: context) == nil {
                // 保修件先插、事件后发：处理器看见已有指回它的那件就不再补（见文件头）。
                let item = makeWarrantyItem(for: tx, until: until)
                context.insert(item)
                inserted = item
                // ⚠️ 顺序：撤销是逆序执行 —— 先删这件、再把小票整行退回去（退回去时 warrantyUntil 已经是 nil，处理器不会再补一件）。
                undo.append(.deleteWarranty(id: item.id))
                extraIDs.append(item.id)
            }
            if sticker == .tax, let taxNote { try manager.applyTaxNote(taxNote, to: tx) }
            let title = setTitle(sticker, tx)
            let detail = setDetail(sticker, tx, context: context)
            return try commit(kind: .addSticker, actor: actor, title: title, detail: detail,
                              patched: tx, undo: undo, extraIDs: extraIDs, context: context)
        } catch {
            before.apply(to: tx)
            if let inserted, inserted.modelContext != nil { context.delete(inserted) }
            throw error
        }
    }

    /// 撕一张。
    @discardableResult
    static func remove(_ sticker: Sticker, on tx: Transaction, actor: ChangeActor = .me,
                       context: ModelContext) throws -> ChangeRecord {
        let linked = sticker == .warranty ? activeWarranties(forReceipt: tx.id, context: context) : []
        guard has(sticker, tx) || !linked.isEmpty else { throw Refusal.unchanged }
        if sticker == .claim, tx.settledAt != nil { throw Refusal.alreadySettled }
        let manager = TransactionManager(context: context)
        let before = TransactionSnapshot(tx)
        let title = removeTitle(sticker, tx)
        // ⚠️ 顺序：撤销逆序执行 —— 先把保修件放回来、再把小票退回去（小票先回来的话处理器会抢先补一件新的）。
        var undo: [UndoOp] = [.patchTransaction(before: before)]
        var removed: [WarrantySnapshot] = []
        do {
            try manager.applySticker(sticker, on: false, to: tx)
            for item in linked {
                let snap = WarrantySnapshot(item)
                removed.append(snap)
                undo.append(.restoreWarranty(snap))
                context.delete(item)
            }
            return try commit(kind: .removeSticker, actor: actor, title: title, detail: nil,
                              patched: tx, undo: undo, extraIDs: removed.map(\.id), context: context)
        } catch {
            before.apply(to: tx)
            for snap in removed where warranty(id: snap.id, context: context) == nil { snap.insert(into: context) }
            throw error
        }
    }

    /// 只改报税备注（65 屏每行「写一句报税备注」、64 屏已经贴着税时改 REASON）：写 `Transaction.taxNote`，小票备注 `note` 不动。
    /// 记一条 `editNote` 回执（可撤销）。调用方只对贴了税的小票用（撕掉税时报税备注一起清）。
    @discardableResult
    static func setTaxNote(_ text: String?, on tx: Transaction, actor: ChangeActor = .me,
                           context: ModelContext) throws -> ChangeRecord {
        let manager = TransactionManager(context: context)
        guard TransactionManager.normalizedNote(text) != tx.taxNote else { throw Refusal.unchanged }
        let before = TransactionSnapshot(tx)
        do {
            try manager.applyTaxNote(text, to: tx)
            let money = moneyText(tx)
            let title = (zh: "改了报税备注 · \(tx.merchant) \(money)", en: "Tax note · \(tx.merchant) \(money)")
            let detail = tx.taxNote.map { (zh: "「\($0)」", en: "\"\($0)\"") }
            return try commit(kind: .editNote, actor: actor, title: title, detail: detail,
                              patched: tx, undo: [.patchTransaction(before: before)], extraIDs: [], context: context)
        } catch {
            before.apply(to: tx)
            throw error
        }
    }

    /// 64 屏「贴好」：弹层上选好的那一组贴纸一次落下 —— 先撕后贴，每张一条回执（同 `set` / `remove`）；
    /// 「税」的 REASON 写进 `taxNote`：还没贴税 → 贴的同时写；已经贴着、只是报税备注变了 → 一条 `editNote`（`setTaxNote`）；没变 → 不写。
    /// - Parameter taxNote: 只在目标里有「税」时看；nil = 不动。
    /// ⚠️ 取代 U2 的 `ReceiptWriter.applyStickers`：那一份拿 REASON 和小票备注 `note` 比，R3 之后会把报税备注写丢（和备注同字时）
    ///    或者抛 `.unchanged`（和报税备注同字、和备注不同时）。64 弹层（`ReceiptSheets.swift` 的 `TagsSheetBody`）改调这里。
    @discardableResult
    static func applyStickers(_ target: Set<Sticker>, on tx: Transaction, taxNote: String?, actor: ChangeActor = .me,
                              context: ModelContext) throws -> [ChangeRecord] {
        let current = stickers(of: tx)
        var out: [ChangeRecord] = []
        for s in Sticker.allCases where current.contains(s) && !target.contains(s) {
            out.append(try remove(s, on: tx, actor: actor, context: context))
        }
        for s in Sticker.allCases where target.contains(s) {
            let note: String? = s == .tax ? taxNote : nil
            if current.contains(s) {
                guard s == .tax, let note, TransactionManager.normalizedNote(note) != tx.taxNote else { continue }
                out.append(try setTaxNote(note, on: tx, actor: actor, context: context))
            } else {
                out.append(try set(s, on: tx, actor: actor, taxNote: note, context: context))
            }
        }
        return out
    }

    /// 能不能贴（字段之外的规矩）。
    static func checkCanSet(_ sticker: Sticker, _ tx: Transaction) throws {
        let isPlain = LedgerEntryKind.normalized(tx.entryKind) == nil
        switch sticker {
        case .tax, .warranty, .online:
            return
        case .aa, .refund:
            guard isPlain else { throw Refusal.notAShopReceipt }
        case .claim:
            guard isPlain else { throw Refusal.notAShopReceipt }
            guard tx.amount > 0 else { throw Refusal.notASpend }
        }
    }

    // MARK: - 事件：保修件跟着小票的 warrantyUntil 走

    /// 壳启动时 `EngineRegistry.installAll()` 调。只登记一次（`installOnce`）。
    /// ⚠️ 键是 "StickerEngine.on"：`EngineRegistry` 外面包的那层也叫 "StickerEngine"，里外同名时这层永远不跑 ——
    /// 改之前经 `installAll()` 装，这个处理器一次都没登记上（T，2026-11-09 发现）。
    static func install() {
        StreetEvents.installOnce("StickerEngine.on") {
            StreetEvents.on { event, context in
                switch event {
                case .receiptWritten(let tx), .receiptPatched(let tx):
                    // 降级时不存：先过闸（闸会把没存的改动回滚），过不了就不 save。
                    if syncWarranty(for: tx, context: context), (try? LedgerWriteGate.ensureWritable(context)) != nil {
                        try? context.save()
                    }
                default:
                    break
                }
            }
        }
    }

    /// 让「指回这张小票的保修件」和小票的 `warrantyUntil` 一致。改了库返回 true（调用方决定存不存）。
    @discardableResult
    static func syncWarranty(for tx: Transaction, context: ModelContext) -> Bool {
        guard tx.modelContext != nil else { return false }
        let linked = (try? context.fetch(warrantyDescriptor(forReceipt: tx.id))) ?? []
        if let until = tx.warrantyUntil {
            let active = linked.filter { $0.archivedAt == nil }
            if active.isEmpty {
                // 已经过保收起、日子也没变的那件 = 同一份保修（小票上的「保」是历史），不再补；日子换了才是新的一份。
                guard !linked.contains(where: { $0.until == until }) else { return false }
                context.insert(makeWarrantyItem(for: tx, until: until))
                return true
            }
            var changed = false
            for item in active where item.until != until {
                let hadReminder = item.remindAt != nil
                item.until = until
                item.remindAt = hadReminder ? remindDate(until: until) : nil
                changed = true
            }
            return changed
        }
        let active = linked.filter { $0.archivedAt == nil }
        for item in active { context.delete(item) }
        return !active.isEmpty
    }

    // MARK: - 收尾（同 E3 `BankKit.commit` 的姿势，E6 自己一份）

    /// 发 `receiptPatched` → 收处理器这一下新发的章 → `HistoryEngine.record` → `historyChanged`。
    static func commit(kind: ChangeKind, actor: ChangeActor,
                       title: (zh: String, en: String), detail: (zh: String, en: String)?,
                       patched tx: Transaction, undo: [UndoOp], extraIDs: [UUID],
                       context: ModelContext) throws -> ChangeRecord {
        let before = Set(activeAwardIDs(tx.id, context: context))
        StreetEvents.post(.receiptPatched(tx), context: context)
        let issued = activeAwardIDs(tx.id, context: context).filter { !before.contains($0) }
        var ops = undo
        if !issued.isEmpty { ops.append(.revokeAwards(issued)) }
        var ids = [tx.id]
        for id in extraIDs where !ids.contains(id) { ids.append(id) }
        let record = try HistoryEngine.record(kind: kind, actor: actor, title: title, detail: detail,
                                              undo: UndoPlan(ops: ops), entityIDs: ids, awardIDs: issued,
                                              context: context)
        StreetEvents.post(.historyChanged, context: context)
        return record
    }

    /// 挂在这张小票上、还算数的章 / 封的 id。
    static func activeAwardIDs(_ receiptID: UUID, context: ModelContext) -> [UUID] {
        let target: UUID? = receiptID
        let rows = (try? context.fetch(FetchDescriptor<Award>(
            predicate: #Predicate<Award> { $0.sourceID == target && $0.revokedAt == nil }))) ?? []
        return rows.map(\.id)
    }

    // MARK: - 回执文字

    /// 贴纸的名字（64 屏 / UI-SPEC §12.1：税 Tax · 保 Warranty · 线上 Online · AA Split · 报销 Claim · 退款 Refund）。
    static func label(_ sticker: Sticker, lang: String) -> String {
        sticker.label(lang: lang)
    }

    /// 回执里的金额：绝对值，退款前面带「+」（全仓「钱回来带 +」）。
    /// 写法走 `STMoney`、不跟设备地区（FX-F · SD1）。
    static func moneyText(_ tx: Transaction) -> String {
        let text = STMoney.exact(abs(tx.amount), tx.currencyCode)
        return tx.amount < 0 ? "+" + text : text
    }

    private static func setTitle(_ sticker: Sticker, _ tx: Transaction) -> (zh: String, en: String) {
        let money = moneyText(tx)
        if sticker == .claim {
            // 同 E3 `markClaim` 与夹具 52 屏那一条：「报销 Uber £38 → 钱庄」。
            return (zh: "报销 \(tx.merchant) \(money) → 钱庄", en: "Claim: \(tx.merchant) \(money) → Bank")
        }
        return (zh: "贴了「\(label(sticker, lang: "zh-Hans"))」· \(tx.merchant) \(money)",
                en: "\(label(sticker, lang: "en")) sticker · \(tx.merchant) \(money)")
    }

    private static func removeTitle(_ sticker: Sticker, _ tx: Transaction) -> (zh: String, en: String) {
        let money = moneyText(tx)
        return (zh: "撕了「\(label(sticker, lang: "zh-Hans"))」· \(tx.merchant) \(money)",
                en: "Removed \(label(sticker, lang: "en")) · \(tx.merchant) \(money)")
    }

    private static func setDetail(_ sticker: Sticker, _ tx: Transaction, context: ModelContext) -> (zh: String, en: String)? {
        switch sticker {
        case .tax:
            let year = taxYearLabel(taxYear(of: tx.date))
            return (zh: "进鞋盒 · \(year) 税年", en: "into the Shoebox · \(year) tax year")
        case .warranty:
            guard let until = tx.warrantyUntil else { return nil }
            return (zh: "进保修柜 · 保到 \(dotDate(until))", en: "into Warranties · covered until \(dayMonthYearEN(until))")
        case .online:
            return (zh: "不上地图", en: "off the map")
        case .aa:
            return (zh: "记成 AA", en: "marked as split")
        case .claim:
            let shop = (zh: ShopNaming.displayName(canonical: tx.category, lang: "zh-Hans") + "铺",
                        en: ShopNaming.displayName(canonical: tx.category, lang: "en"))
            return (zh: "从\(shop.zh)挪进钱庄", en: "moved from \(shop.en) to the Bank")
        case .refund:
            return (zh: "绿色 +", en: "green +")
        }
    }

    // MARK: - 日期文字（回执 / 导出共用）

    /// 「2027.01.14」。
    static func dotDate(_ d: Date) -> String {
        let c = StreetClock.calendar.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d.%02d.%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// "14 Jan 2027"（月份缩写钉死英文，不跟系统地区漂）。
    static func dayMonthYearEN(_ d: Date) -> String {
        let c = StreetClock.calendar.dateComponents([.year, .month, .day], from: d)
        let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        let m = max(1, min(12, c.month ?? 1))
        return "\(c.day ?? 0) \(months[m - 1]) \(c.year ?? 0)"
    }
}
