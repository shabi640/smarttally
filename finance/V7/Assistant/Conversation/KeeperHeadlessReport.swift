//
//  KeeperHeadlessReport.swift
//  finance · v7 AI 接口批 · 第四轮 W9：评测结果里的两样 —— 会话流里的卡长什么样、账本这一步变了什么（审查清单 F1）
//
//  · `KeeperHeadlessCards.json`：会话流里一块 → 一个对象（卡上印的字、状态、草稿卡上的几格、贴纸的字；答案卡 / 那一天的小票带账上那一行，
//    月结单 / 趋势 / 电力条带卡上的数 —— W9 跟进 · WIN-028）。字全是 App 拼的那一份。
//    卡上的小票给短 id：整本账里唯一的那种（`AssistantShortID.unique`，工具返回用的同一个；稿图夹具的固定 UUID 只取 8 位会全撞成 `f1c70000`）。
//  · `KeeperHeadlessLedger`：13 张表逐行拍一份（能用现成的撤销快照 `TransactionSnapshot` … 的就用它们，字段跟着模型走；
//    回执、章、月结单、告示四张表手写几格），两份一比得出这一步插了 / 删了 / 改了哪些行、哪几格从什么变成什么；外加七项设置。
//  ⛔ 只在 DEBUG 构建里；只读库、不写。
//

#if DEBUG

import Foundation
import SwiftData

// MARK: - 卡

@MainActor
enum KeeperHeadlessCards {

    /// 卡上的几张小票：每张 `{id, key?, date, merchant, amount, cur, shop, kind?}` —— `id` = 整本账里唯一的短 id，`key` = 种子里对方给这一行
    /// 起的名字（W9b，WIN-019 Q2）；后面几格是那一行在账上的样子（W9 跟进 · WIN-028：对方要对着账看答没答到点上），`amount` 是库里的原值
    /// （欠条：别人欠我为正、我欠别人为负；进账为负），`kind` = 档位（`loanOut` / `income` …；普通花销没有）。
    static func receipts(_ ids: [UUID], keys: [UUID: String], context: ModelContext) -> AssistantJSON {
        let shorts = AssistantShortID.unique(ids, context: context)
        return .array(ids.map { id in
            let tx = ReceiptRules.transaction(id, context: context)
            return .compact([("id", .string(shorts[id] ?? AssistantShortID.short(id))), ("key", keys[id].map(AssistantJSON.string)),
                             ("date", tx.map { .string(KeeperHeadlessLedger.stamp($0.date)) }),
                             ("merchant", tx.map { .string($0.merchant) }), ("amount", tx.map { .number($0.amount) }),
                             ("cur", tx.map { .string($0.currencyCode) }), ("shop", tx.map { .string($0.category) }),
                             ("kind", tx?.entryKind.map(AssistantJSON.string))])
        })
    }

    static func json(_ block: KeeperChatBlock, context: ModelContext, lang: String, keys: [UUID: String] = [:]) -> AssistantJSON {
        switch block {
        case .draft(let card):
            return draft(card, context: context, lang: lang)
        case .confirm(let card):
            let lines: [AssistantJSON] = card.lines.map { [.string($0.label), .string($0.value)] }
            return .compact([("block", "confirm"), ("preview_id", .string(card.previewID)),
                             ("state", .string(state(card.state))), ("title", .string(card.title)),
                             ("said", card.said.map(AssistantJSON.string)), ("lines", .array(lines)),
                             ("rows", card.rows.isEmpty ? nil : .number(Double(card.rows.count))),
                             ("warn", card.warn.map(AssistantJSON.string)), ("tone", .string(tone(card.tone))),
                             ("ok", .string(card.okTitle)), ("outcome", card.outcome.map(stub))])
        case .stub(let model):
            return stub(model)
        case .answer(let card):
            // 分栏（第四轮 W12，钱两个方向都有时）：黑块里印几栏、不印 `big` / `text` / `note`（`big` / `note` 是 nil，`text` 照旧带着、没上屏）。
            // 每栏的数取卡上那一份（`KeeperAnswerSplit.Column`，拼字时存下的原值），⛔ 不另算。
            // 第五轮 R5A（稿图 187 / 188）：栏下另起的「另有 ¥5,000 · 1 笔」（`also`）、大数下面那行「另有 €40 · 1 张 · 不和英镑相加」（`also`，
            // 分栏的卡没有这一行）都是卡上印的字，照拼好的那一份出。
            let split: AssistantJSON? = card.split.map { s in
                .array(s.columns.map { c in
                    .compact([("title", .string(c.title)), ("big", .string(c.big)), ("amount", .number(c.amount)), ("cur", .string(c.currency)),
                              ("count", .number(Double(c.count))), ("sub", .string(c.sub)),
                              ("also", c.also.isEmpty ? nil : .array(c.also.map(AssistantJSON.string)))])
                })
            }
            let also = card.split == nil ? KeeperAnswerCurrencyCopy.alsoLine(card.others, lang) : nil
            return .compact([("block", "answer"), ("k", .string(card.k)), ("big", card.big.map(AssistantJSON.string)),
                             ("text", .string(card.text.text)), ("also", also.map(AssistantJSON.string)), ("note", card.note.map(AssistantJSON.string)),
                             ("split", split), ("split_note", card.split.map { .string($0.note) }),
                             ("count", .number(Double(card.total))),
                             ("rows", card.rowKind == .iOweIOUs ? AssistantJSON.string("i_owe_ious") : nil),
                             ("receipts", receipts(card.receiptIDs, keys: keys, context: context)),
                             ("chips", .array(card.chips.map { .string($0.title) })),
                             ("more", card.more.map { .string($0.title) })])
        case .receiptRow(let row):
            return ["block": "receiptRow", "receipt": receipts([row.receiptID], keys: keys, context: context).arrayValue?.first ?? .null]
        case .statement(let card):
            let d = card.data
            let lines: [AssistantJSON] = d.lines.map {
                .compact([("name", .string($0.name)), ("sub", $0.sub.map(AssistantJSON.string)), ("total", .number($0.total)),
                          ("count", .number(Double($0.count)))])
            }
            return .compact([("block", "statement"), ("period", .string(d.periodKey)), ("from", .string(d.from)), ("to", .string(d.to)),
                             ("final", .bool(d.isFinal)), ("cur", .string(d.currency)), ("total", .number(d.total)),
                             ("count", .number(Double(d.count))), ("lines", .array(lines)),
                             ("vs_previous", d.vsPrevious.map(AssistantJSON.number)), ("power_left", d.powerLeft.map(AssistantJSON.number)),
                             ("closed_days", .number(Double(d.closedDays))), ("days", .number(Double(d.days))),
                             ("flags", .array(d.flags.map(\.rawValue).sorted().map(AssistantJSON.string)))])
        case .trend(let card):
            let d = card.data
            return .compact([("block", "trend"), ("cur", .string(d.currency)),
                             ("points", .array(d.points.map { .compact([("period", .string($0.key)), ("total", .number($0.total)),
                                                                         ("current", $0.isCurrent ? .bool(true) : nil)]) })),
                             ("top", .array(d.top.map { ["name": .string($0.name), "total": .number($0.total)] })),
                             ("exclude_fixed", .bool(d.excludeFixed))])
        case .day(let card):
            let d = card.data
            return .compact([("block", "day"), ("date", .string(d.dayKey)), ("status", .string(d.status.rawValue)),
                             ("count", .number(Double(d.count))), ("totals", .array(d.totals.map(\.json))),
                             ("shops", .array(d.shops.map(AssistantJSON.string))),
                             ("receipts", receipts(d.receiptIDs, keys: keys, context: context))])
        case .power(let model):
            // 电力条画的时候现读 `PowerEngine.status`：这里照同一个函数读一份（拼这一行时的那一刻）。
            let status = PowerEngine.status(context: context)
            return .compact([("block", "power"), ("cur", .string(model.currency)),
                             ("amount", status.map { .number($0.amount) }), ("spent", status.map { .number($0.spent) }),
                             ("left", status.map { .number($0.left) }), ("per_day_left", status.map { .number($0.perDayLeft) }),
                             ("days_left", status.map { .number(Double($0.daysLeft)) }), ("state", status.map { .string(AssistantToolGetBudget.stateValue($0.state)) }),
                             ("period", status.map { .string($0.periodKey) }), ("unset", status == nil ? .bool(true) : nil)])
        case .picks(let picks):
            return ["block": "picks", "chips": .array(picks.items.map { .string($0.title) }),
                    "targets": .array(picks.items.map { .string(target($0.target)) })]
        case .gostrip(let strip):
            return .compact([("block", "gostrip"), ("title", .string(strip.title)), ("sub", strip.sub.map(AssistantJSON.string)),
                             ("target", .string(target(strip.target)))])
        case .consent(let card):
            return .compact([("block", "consent"), ("decision", card.decision.map { .string($0.rawValue) }),
                             ("held", card.heldUtterance.map(AssistantJSON.string))])
        case .needsCloud(let model):
            return ["block": "needsCloud", "utterance": .string(model.utterance)]
        case .line(let model):
            return ["block": "line", "text": .string(model.say.text)]
        }
    }

    /// 草稿卡：卡上那份草稿的几格（金额、币种、商户、店、日子、几点、备注、贴纸、AA）+ 状态 + 收成的那一行。
    private static func draft(_ card: KeeperDraftCardModel, context: ModelContext, lang: String) -> AssistantJSON {
        let d = card.draft
        let shop = KeeperChatDraftPay.shop(for: d, context: context).map { ShopNaming.displayName($0, lang: lang) }
            ?? d.shopName.map { ShopNaming.displayName(canonical: $0, lang: lang) }
        let aa: AssistantJSON? = d.aa.map { split in
            .compact([("total", .number(split.total)), ("mine", .number(split.mine)), ("people", .number(Double(split.people))),
                      ("paid_by", .string(split.payerName ?? "me")), ("names", .array(split.names.map(AssistantJSON.string)))])
        }
        let candidates: [AssistantJSON] = card.candidateShopIDs.compactMap { id in
            ShopsEngine.shop(id: id, context: context).map { .string(ShopNaming.displayName($0, lang: lang)) }
        }
        let cal = StreetClock.calendar
        let hm = cal.dateComponents([.hour, .minute], from: d.date)
        return .compact([("block", "draft"), ("preview_id", .string(card.previewID)), ("state", .string(state(card.state))),
                         ("entry", .string(d.entry.rawValue)), ("amount", d.amount.map(AssistantJSON.number)),
                         ("cur", .string(d.currencyCode)), ("merchant", d.merchant.map(AssistantJSON.string)),
                         ("shop", shop.map(AssistantJSON.string)), ("date", .string(StreetClock.dayKey(d.date))),
                         ("time", .string(String(format: "%02d:%02d", hm.hour ?? 0, hm.minute ?? 0))),
                         ("note", d.note.map(AssistantJSON.string)),
                         ("stickers", .array(d.stickers.map(\.rawValue).sorted().map(AssistantJSON.string))),
                         ("aa", aa), ("candidates", .array(candidates)), ("learn_rule", card.learnRule.map(AssistantJSON.bool)),
                         ("outcome", card.outcome.map(stub))])
    }

    static func stub(_ model: KeeperStubModel) -> AssistantJSON {
        let style: String
        switch model.style {
        case .done: style = "done"
        case .off: style = "off"
        case .fail: style = "fail"
        }
        return .compact([("block", "stub"), ("stamp", .string(model.stamp)), ("title", .string(model.title)),
                         ("sub", model.sub.map(AssistantJSON.string)), ("gain", model.gain.map(AssistantJSON.string)),
                         ("style", .string(style)), ("record_id", model.recordID.map { .string(AssistantRecordRef.short($0)) }),
                         ("undid", model.undid.map { .string(AssistantRecordRef.short($0)) })])
    }

    static func state(_ s: KeeperCardState) -> String {
        switch s {
        case .pending: return "pending"
        case .applied: return "applied"
        case .declined: return "declined"
        case .failed: return "failed"
        case .expired: return "expired"
        }
    }

    private static func tone(_ t: KeeperConfirmCardModel.Tone) -> String {
        switch t {
        case .normal: return "normal"
        case .destructive: return "destructive"
        case .irreversible: return "irreversible"
        }
    }

    /// 点了之后做什么（贴纸 / 去处条）：`say` = 当作下一句话；`retry` = 再试一次；`consent` = 摆同意卡；其余 = 去某页 / 某频道 / 弹层 / 那一天。
    private static func target(_ t: KeeperLinkTarget) -> String {
        switch t {
        case .say: return "say"
        case .retry: return "retry"
        case .consent: return "consent"
        case .route(let route, _): return "route:" + AssistantPresenter.screenName(route)
        case .channel(let ch): return "channel:" + ch.rawValue
        case .sheet: return "sheet"
        case .ledgerDay(let day): return "ledger_day:" + day
        }
    }
}

// MARK: - 账本

@MainActor
enum KeeperHeadlessLedger {

    /// 表名 → 行 id → 那一行（JSON 对象）。
    typealias Snapshot = [String: [String: AssistantJSON]]

    static func snapshot(_ context: ModelContext) -> Snapshot {
        var out: Snapshot = [:]
        // 小票的 `short` = 整本账里唯一的短 id（与工具返回同一个函数；这一组就是整本账）。稿图夹具的固定 UUID 前 20 多位都一样，只取 8 位会撞成一个。
        let ids = ((try? context.fetch(FetchDescriptor<Transaction>())) ?? []).map(\.id)
        let shorts = AssistantShortID.short(ids)
        out["Transaction"] = rows(context, Transaction.self) { m in
            (m.id, encode(TransactionSnapshot(m)).adding("short", .string(shorts[m.id] ?? AssistantShortID.short(m.id))))
        }
        out["TransactionCategory"] = rows(context, TransactionCategory.self) { ($0.id, encode(CategorySnapshot($0))) }
        out["CategoryRule"] = rows(context, CategoryRule.self) { ($0.id, encode(RuleSnapshot($0))) }
        out["RecurringTemplate"] = rows(context, RecurringTemplate.self) { ($0.id, encode(TemplateSnapshot($0))) }
        out["DayClose"] = rows(context, DayClose.self) { ($0.id, encode(DayCloseSnapshot($0))) }
        out["PowerPlan"] = rows(context, PowerPlan.self) { ($0.id, encode(PowerPlanSnapshot($0))) }
        out["VaultGoal"] = rows(context, VaultGoal.self) { ($0.id, encode(VaultGoalSnapshot($0))) }
        out["WarrantyItem"] = rows(context, WarrantyItem.self) { ($0.id, encode(WarrantySnapshot($0))) }
        out["StreetItemState"] = rows(context, StreetItemState.self) { ($0.id, encode(ItemStateSnapshot($0))) }
        out["ChangeRecord"] = rows(context, ChangeRecord.self) { m in
            let row: AssistantJSON = .compact([
                ("short", .string(AssistantRecordRef.short(m.id))), ("at", .string(stamp(m.at))), ("actor", .string(m.actor)),
                ("kind", .string(m.kind)), ("title_zh", .string(m.titleZh)), ("title_en", .string(m.titleEn)),
                ("detail_zh", m.detailZh.map(AssistantJSON.string)), ("detail_en", m.detailEn.map(AssistantJSON.string)),
                ("entity_ids", .array(m.entityIDs.map { .string($0.uuidString) })), ("undoable", .bool(m.undoable)),
                ("undone_at", m.undoneAt.map { .string(stamp($0)) })])
            return (m.id, row)
        }
        out["Award"] = rows(context, Award.self) { m in
            let row: AssistantJSON = .compact([
                ("kind", .string(m.kind)), ("day", .string(m.dayKey)), ("period", m.periodKey.map(AssistantJSON.string)),
                ("source_id", m.sourceID.map { .string($0.uuidString) }), ("earned_at", .string(stamp(m.earnedAt))),
                ("revoked_at", m.revokedAt.map { .string(stamp($0)) })])
            return (m.id, row)
        }
        out["MonthStatement"] = rows(context, MonthStatement.self) { m in
            let row: AssistantJSON = .compact([
                ("period", .string(m.periodKey)), ("cur", .string(m.currencyCode)), ("total", .number(m.total)),
                ("count", .number(Double(m.receiptCount))), ("closed_days", .number(Double(m.closedDays))),
                ("full", .bool(m.isFull)), ("held", .bool(m.isHeld)), ("saved", .bool(m.isSaved))])
            return (m.id, row)
        }
        out["BulletinTask"] = rows(context, BulletinTask.self) { m in
            let row: AssistantJSON = .compact([
                ("week", .string(m.weekKey)), ("template", .string(m.templateKey)), ("goal", .number(Double(m.goal))),
                ("progress", .number(Double(m.progress))), ("done_at", m.doneAt.map { .string(stamp($0)) })])
            return (m.id, row)
        }
        return out
    }

    /// 七项设置（`propose_setting` 能改的五个开关 + 主币种 + 结账日）。
    static func settings() -> AssistantJSON {
        ["home_currency": .string(StreetSettings.homeCurrency), "billing_day": .number(Double(StreetSettings.billingDay)),
         "close_reminder_on": .bool(StreetSettings.closeReminderOn), "board_weekly_refresh_on": .bool(StreetSettings.boardWeeklyRefreshOn),
         "sound_on": .bool(StreetSettings.soundOn), "location_on_receipts": .bool(StreetSettings.locationOnReceipts),
         "late_entry_stamps": .bool(StreetSettings.lateEntryStamps)]
    }

    /// 派生的表（W9b，WIN-019 Q12）：章、告示进度、街上的东西 —— 都是引擎听了事件自己算出来的，不是用户这一步做的事；
    /// 差异里挪到 `derived` 那一栏。「以后 X 都记到这家店」学的规则（`CategoryRule`）和它的回执（`ChangeRecord`）是用户看得见的写入，留在主栏。
    static let derivedTypes: Set<String> = ["Award", "BulletinTask", "StreetItemState"]

    /// 两份一比：`{inserted: [{type, id, key?, row}], deleted: [{type, id, key?, row}], updated: [{type, id, key?, changes: {格: {from, to}}}],
    /// settings: {格: {from, to}}, derived: {inserted, deleted, updated}}`。没变的那一类不出（全都没有 = `{}` = 这一步一行没写）。
    /// `keys`：种子里给行起的名字（实体 id → key），有就带上。
    static func diff(before: Snapshot, after: Snapshot, settingsBefore: AssistantJSON, settingsAfter: AssistantJSON,
                     keys: [UUID: String] = [:]) -> AssistantJSON {
        var main = DiffParts()
        var derived = DiffParts()
        for type in Set(before.keys).union(after.keys).sorted() {
            let old = before[type] ?? [:]
            let new = after[type] ?? [:]
            func entry(_ id: String, _ pairs: [(String, AssistantJSON?)]) -> AssistantJSON {
                .compact([("type", .string(type)), ("id", .string(id)),
                          ("key", UUID(uuidString: id).flatMap { keys[$0] }.map(AssistantJSON.string))] + pairs)
            }
            var parts = DiffParts()
            for id in new.keys.sorted() {
                guard let row = new[id] else { continue }
                if let was = old[id] {
                    let changes = fieldChanges(was, row)
                    if !changes.isEmpty { parts.updated.append(entry(id, [("changes", .object(changes))])) }
                } else {
                    parts.inserted.append(entry(id, [("row", row)]))
                }
            }
            for id in old.keys.sorted() where new[id] == nil {
                parts.deleted.append(entry(id, [("row", old[id] ?? .null)]))
            }
            if derivedTypes.contains(type) { derived.add(parts) } else { main.add(parts) }
        }
        let settings = fieldChanges(settingsBefore, settingsAfter)
        let derivedJSON = derived.json
        return .compact(main.pairs + [("settings", settings.isEmpty ? nil : .object(settings)),
                                      ("derived", derivedJSON.objectValue?.isEmpty == true ? nil : derivedJSON)])
    }

    private struct DiffParts {
        var inserted: [AssistantJSON] = []
        var deleted: [AssistantJSON] = []
        var updated: [AssistantJSON] = []

        mutating func add(_ other: DiffParts) {
            inserted += other.inserted
            deleted += other.deleted
            updated += other.updated
        }

        var pairs: [(String, AssistantJSON?)] {
            [("inserted", .array(inserted)), ("deleted", .array(deleted)), ("updated", .array(updated))]
        }

        var json: AssistantJSON { .compact(pairs) }
    }

    /// 某个实体 id 在快照里是哪张表的哪一行（`final.keyed` 用）。
    static func find(_ id: UUID, in snapshot: Snapshot) -> (type: String, row: AssistantJSON)? {
        let key = id.uuidString
        for (type, rows) in snapshot {
            if let row = rows[key] { return (type, row) }
        }
        return nil
    }

    /// 一行里变了的格：`{格: {from, to}}`（没有的格写 null）。
    static func fieldChanges(_ a: AssistantJSON, _ b: AssistantJSON) -> [String: AssistantJSON] {
        let left = a.objectValue ?? [:]
        let right = b.objectValue ?? [:]
        var out: [String: AssistantJSON] = [:]
        for key in Set(left.keys).union(right.keys) where left[key] != right[key] {
            out[key] = .object(["from": left[key] ?? .null, "to": right[key] ?? .null])
        }
        return out
    }

    // MARK: 小件

    private static func rows<M: PersistentModel>(_ context: ModelContext, _ type: M.Type,
                                                 _ make: (M) -> (UUID, AssistantJSON)) -> [String: AssistantJSON] {
        var out: [String: AssistantJSON] = [:]
        for model in (try? context.fetch(FetchDescriptor<M>())) ?? [] {
            let (id, row) = make(model)
            out[id.uuidString] = row
        }
        return out
    }

    /// 快照每一行都用的编码器（只建一个）：日期写成本地的 `yyyy-MM-ddTHH:mm:ss`。
    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, enc in
            var c = enc.singleValueContainer()
            try c.encode(stamp(date))
        }
        return encoder
    }()

    /// 现成的撤销快照 → JSON（没有的可选格不出）。
    private static func encode<S: Encodable>(_ value: S) -> AssistantJSON {
        guard let data = try? encoder.encode(value), let json = try? AssistantJSON.parse(data) else { return .null }
        return json
    }

    /// 本地的秒：`2026-11-24T14:03:00`（`StreetClock.calendar` 的时区）。（`nonisolated`：编码快照的日期策略闭包里也要调。）
    /// 按日历分量拼，不每次新建 `DateFormatter`：快照里每个日子都印一次（一份快照几百个），新建格式器很贵；
    /// 输出与 `yyyy-MM-dd'T'HH:mm:ss` 的格式器逐字相同（`W9bEvalTests.stampMatchesTheFormatter` 守着，含夏令时切换那两天）。
    nonisolated static func stamp(_ date: Date) -> String {
        let c = StreetClock.calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        func pad(_ n: Int?, _ width: Int) -> String {
            let text = String(n ?? 0)
            return String(repeating: "0", count: max(0, width - text.count)) + text
        }
        return "\(pad(c.year, 4))-\(pad(c.month, 2))-\(pad(c.day, 2))T\(pad(c.hour, 2)):\(pad(c.minute, 2)):\(pad(c.second, 2))"
    }
}

private extension AssistantJSON {
    /// 对象里多加一格（不是对象就原样）。
    func adding(_ key: String, _ value: AssistantJSON) -> AssistantJSON {
        guard case .object(var object) = self else { return self }
        object[key] = value
        return .object(object)
    }
}

#endif
