//
//  AssistantRows.swift
//  finance · v7 AI 接口批 · 地基（契约 docs/v7/ai/AI-CONTRACTS.md §2.3；骨架由总控建，单元 B2 实现）
//
//  规格全文通用的「行的形状」（§4.1）：`{id, date, merchant, amount, cur, shop, kind?, tags?, note?}`。
//  · `id`：UUID 去掉连字符的十六进制小写前缀，默认 8 位；和库里别的小票撞了就加长（12 → 16 → 20 → 32 位，见 `AssistantShortID`）。
//  · `date`：本地日历日 `YYYY-MM-DD`（`StreetClock.dayKey`，不出 UTC 时间戳）。
//  · `amount`：**正数**（库里符号的绝对值），按币种最小单位取整；钱往哪边走在 `dir`（第四轮 W2，审查清单 A6：
//    原来照库里的符号出，「还款 / 报销 / 金库」各有两个相反方向共用一个 `kind`，方向只靠正负号，模型会读反）。
//  · `dir`：普通花销（钱出去的店里小票、固定账单打的）不出；其余一律出（`AssistantDir`）：
//    `in` = 钱到了我这儿（进账、退款、借入、别人还我、报销到账）、`out` = 钱从我这儿出去（借出、我还别人、报销先垫）、
//    金库两档 `to_vault` / `from_vault`（存进去 / 取出来）。判定只看库里的符号与是不是金库（`AssistantDir.of`）。
//  · `shop`：店的显示名（按用户的语言，`ShopNaming.displayName`）；进账行是来源（工资 / 转账 …）。
//  · `kind`：只在不是 `spend` 时出现（`SearchEngine.kind(of:)` 的九档）；`tags`：`SearchEngine.Mark` 七档里命中的；`note`：空的不出。
//  · 列表里的行把备注截到 40 字、商户截到 40 字（规格 §7.3「先给摘要」，一行约 90 字符）；`fields: ["note"]` 点名才给全文（封顶 200 字）。
//  · `fields` 点名的附加格：`time`（HH:mm）、`card`（付款卡名 `cardName`，截到 24 字；⛔ 不出 1.0 的储值账户 `accountName`）、
//    `place`（地点名 `locationName`，截到 40 字；⛔ 不出经纬度）、`source`、`created`（记账时刻，本地）。`card` / `place` 空的不出。
//  · 地点名、付款卡名交给联网的掌柜：用户 11-11 晚的裁定（RULINGS F2-7「给掌柜发位置和卡名」），同意卡、隐私清单照此写；
//    经纬度（`latitude` / `longitude`）不进任何一格。
//

import Foundation
import SwiftData

/// 按币种分开的一个合计：`{"cur": "GBP", "total": 612.4}`（规格 §5.1：永远按币种分开，不相加、不折算）。
struct AssistantMoneyTotal: Hashable, Sendable {
    var cur: String
    var total: Double
    var count: Int?

    var json: AssistantJSON {
        .compact([("cur", .string(cur)), ("total", .number(total)), ("count", count.map { .number(Double($0)) })])
    }

    /// 一组小票按币种合计（带符号相加）；主币种在前，其余按币种码排。
    static func totals(_ rows: [Transaction], home: String = StreetSettings.homeCurrency, withCount: Bool = false) -> [AssistantMoneyTotal] {
        var sums: [String: (total: Double, count: Int)] = [:]
        for row in rows {
            let code = row.currencyCode.trimmingCharacters(in: .whitespaces).uppercased()
            sums[code, default: (0, 0)].total += row.amount
            sums[code, default: (0, 0)].count += 1
        }
        let homeCode = home.uppercased()
        return sums.keys.sorted { a, b in
            if (a == homeCode) != (b == homeCode) { return a == homeCode }
            return a < b
        }.map { AssistantMoneyTotal(cur: $0, total: MoneyRounding.round(sums[$0]?.total ?? 0, to: $0), count: withCount ? sums[$0]?.count : nil) }
    }

    /// 搜索页结果条那一份合计（`SearchEngine.summary`）照搬成接口的形状 —— `search_net` 口径只有这一个出处。
    static func from(_ totals: [CurrencyTotal]) -> [AssistantMoneyTotal] {
        totals.map { AssistantMoneyTotal(cur: $0.currency, total: MoneyRounding.round($0.total, to: $0.currency)) }
    }
}

/// 一张小票的钱往哪边走（第四轮 W2，审查清单 A6）。行的金额一律给正数，方向看它。
/// 判定只看库里的符号（全仓「正 = 钱出去、负 = 钱回来」）与是不是金库那一档（`SearchEngine.kind(of:)`），不看别的格：
/// · `out`：钱从我这儿出去 —— 花销、借出（含 AA 别人欠我的那几张）、我还别人、报销先垫的那一笔；
/// · `in`：钱到了我这儿 —— 进账、退款、借入（含别人付的 AA 我欠的那张）、别人还我、报销到账；
/// · `to_vault` / `from_vault`：存进金库 / 从金库取出（钱还是我的，只是换了格子；1.0 老库的储值卡充值同族）。
enum AssistantDir: String, CaseIterable, Sendable {
    case out
    case `in`
    case toVault = "to_vault"
    case fromVault = "from_vault"

    /// 这一张的方向；金额是 0（或不是有限数）的没有方向。
    static func flow(of t: Transaction) -> AssistantDir? {
        guard t.amount.isFinite, t.amount != 0 else { return nil }
        if SearchEngine.kind(of: t) == .vault { return t.amount > 0 ? .toVault : .fromVault }
        return t.amount > 0 ? .out : .in
    }

    /// 行里写不写出来：普通花销（钱出去的店里小票、固定账单打出来的）不写 —— 一行约 90 字符，多数行是它；其余都写。
    static func shown(for t: Transaction) -> AssistantDir? {
        guard let dir = flow(of: t) else { return nil }
        if dir == .out {
            switch SearchEngine.kind(of: t) {
            case .spend, .bill: return nil
            default: break
            }
        }
        return dir
    }
}

/// 一组行按方向拆开的合计（`by_dir`，A6）：一个方向 × 一个币种一格，金额正数。
/// 求和走搜索页那一份合计的同一个函数（`SearchEngine.summary`，逐笔取整再相加），所以「出去的 − 回来的」就是 `totals` 那个净额，逐分对得上。
struct AssistantDirTotal: Hashable, Sendable {
    var dir: AssistantDir
    var cur: String
    var total: Double

    /// 返回里的写法：按币种一格、格里按方向 —— `{"GBP": {"in": 24, "out": 200}}`。没有可拆的 = nil（不出这一格）。
    /// 用对象不用 `[{cur, dir, total}]` 数组：宽的查询（不筛资金类型）一个币种里四个方向都有，每格都重复写 `cur` / `dir` / `total` 三个键，
    /// W2 先写成数组时，稿图夹具上不筛、按金额排的那一次 `find_receipts`（默认 500 字符）一行都放不下了（`AIW2ReadFixTests` 当场红过）。
    static func object(_ split: [AssistantDirTotal]) -> AssistantJSON? {
        guard !split.isEmpty else { return nil }
        var byCurrency: [String: [String: AssistantJSON]] = [:]
        for entry in split { byCurrency[entry.cur, default: [:]][entry.dir.rawValue] = .number(entry.total) }
        return .object(byCurrency.mapValues { AssistantJSON.object($0) })
    }

    /// 命中里不止一个方向才拆（只有花销、只有进账这种就是空数组，调用方不出这一格）。
    /// 币种排法同 `totals`（主币种在前，其余按币种码）；同一币种里按 out · in · to_vault · from_vault。
    static func split(_ rows: [Transaction], home: String = StreetSettings.homeCurrency) -> [AssistantDirTotal] {
        var groups: [AssistantDir: [Transaction]] = [:]
        for t in rows {
            guard let dir = AssistantDir.flow(of: t) else { continue }
            groups[dir, default: []].append(t)
        }
        guard groups.count > 1 else { return [] }
        let homeCode = home.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        func code(_ t: Transaction) -> String { t.currencyCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() }
        let codes = Set(rows.map(code)).sorted { a, b in
            if (a == homeCode) != (b == homeCode) { return a == homeCode }
            return a < b
        }
        var out: [AssistantDirTotal] = []
        for c in codes {
            for dir in AssistantDir.allCases {
                let mine = (groups[dir] ?? []).filter { code($0) == c }
                guard !mine.isEmpty, let sum = SearchEngine.summary(mine).totals.first else { continue }
                out.append(AssistantDirTotal(dir: dir, cur: c, total: MoneyRounding.round(abs(sum.total), to: c)))
            }
        }
        return out
    }
}

/// 数字的口径名（规格 §5.1「数字带口径名」）。助手照着说，不自己加减乘除。
enum AssistantBasis: String, Sendable {
    /// 只算普通小票，退款抵减；进账、借还、报销、金库、充值都不算；截到今天结束。
    case spendNet = "spend_net"
    /// 搜索页合计：命中的所有行带符号相加，含钱庄行。
    case searchNet = "search_net"
    /// 电力已用：本期、主币种、店里小票，不含固定账单打出的小票（勾了「算进电力」的除外）。
    case power
    /// 欠条逐张算剩余（钱庄页口径；W10 起街尾招牌、`get_overview` 的钱庄那一块也是它）。
    case perIOU = "per_iou"
    /// 外币按手机上缓存的汇率折成主币种的参考数（外币街那句「≈ … 只是参考」；`get_exchange_rate` 用，第四轮 W8 加）：
    /// 只是参考，⛔ 不和主币种的数相加。
    case fxApprox = "fx_approx"
}

enum AssistantShortID {

    /// 撞号时依次试的长度（契约 §2.3 写「加长到 12 位」；稿图夹具的固定 UUID 前 20 位都一样，12 位不够，所以继续加长）。
    static let lengths = [8, 12, 16, 20, 32]

    /// 一个 UUID 的短 id：去掉连字符、小写、取前 `length` 位（默认 8）。
    static func short(_ id: UUID, length: Int = 8) -> String {
        String(hex(id).prefix(max(1, length)))
    }

    /// 一组 id 各自的短 id：先都取 8 位，在这一组里撞了的那几个加长（规格 `find_receipts`「要补的」）。
    static func short(_ ids: [UUID]) -> [UUID: String] {
        short(ids, among: ids)
    }

    /// 一组 id 各自的短 id，要求在 `universe`（∪ `ids`）里唯一：取 `lengths` 里第一个比「与最相近的那个 id 的公共前缀」长的长度。
    /// 接口返回的 id 模型下一轮会拿回来指认，所以比的是整本账（`unique(_:context:)`），不只是这一次返回的几行。
    static func short(_ ids: [UUID], among universe: [UUID]) -> [UUID: String] {
        let sorted = Array(Set((universe + ids).map(hex))).sorted()
        var out: [UUID: String] = [:]
        for id in ids {
            let h = hex(id)
            var common = 0
            if let i = lowerBound(sorted, h) {
                if i > 0 { common = max(common, commonPrefix(sorted[i - 1], h)) }
                if i + 1 < sorted.count { common = max(common, commonPrefix(sorted[i + 1], h)) }
            }
            let length = lengths.first { $0 > common } ?? 32
            out[id] = String(h.prefix(length))
        }
        return out
    }

    /// 这几张小票在整本账里各自唯一的短 id（多数是 8 位）。
    static func unique(_ ids: [UUID], context: ModelContext?) -> [UUID: String] {
        guard let context, !ids.isEmpty else { return short(ids) }
        let all = ((try? context.fetch(FetchDescriptor<Transaction>())) ?? []).map(\.id)
        return short(ids, among: all)
    }

    /// 模型给的 id（短 id 或完整 UUID）是不是 `id` 的前缀。少于 8 位的不认（太容易撞）。
    static func matches(_ text: String, _ id: UUID) -> Bool {
        let wanted = text.replacingOccurrences(of: "-", with: "").lowercased()
        guard wanted.count >= 8, wanted.allSatisfy(\.isHexDigit) else { return false }
        return hex(id).hasPrefix(wanted)
    }

    /// 回执（`ChangeRecord`）给模型的 id：`r_` + 8 位（规格的例子写 `r_5512`）。B2 的 `get_receipt.last_change` 用；
    /// 撤销 / 历史那几个接口照同一个写法认（`matchesRecord`），写进 B2-NOTES ⑦。
    static func record(_ id: UUID) -> String { "r_" + short(id) }

    /// `r_xxxxxxxx` / 不带 `r_` 的前缀 / 完整 UUID 是不是这条回执。
    static func matchesRecord(_ text: String, _ id: UUID) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return matches(trimmed.hasPrefix("r_") ? String(trimmed.dropFirst(2)) : trimmed, id)
    }

    /// 按短 id / 完整 UUID 找一张小票。找不到 `not_found`；前缀撞了两张以上 `ambiguous`（附候选）。
    @MainActor
    static func receipt(_ text: String, ctx: AssistantToolContext) -> Result<Transaction, AssistantToolError> {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let full = UUID(uuidString: trimmed) {
            let hits = (try? ctx.modelContext.fetch(FetchDescriptor<Transaction>(predicate: #Predicate { $0.id == full }))) ?? []
            if let hit = hits.first { return .success(hit) }
            return .failure(AssistantToolError(.notFound, notFoundLine(ctx.lang)))
        }
        let all = (try? ctx.modelContext.fetch(FetchDescriptor<Transaction>(sortBy: [SortDescriptor(\.date, order: .reverse)]))) ?? []
        let hits = all.filter { matches(trimmed, $0.id) }
        switch hits.count {
        case 0: return .failure(AssistantToolError(.notFound, notFoundLine(ctx.lang)))
        case 1: return .success(hits[0])
        default:
            let shown = Array(hits.prefix(AssistantLimits.maxCandidates))
            return .failure(AssistantToolError(.ambiguous, L("这个 id 对得上 \(hits.count) 张小票。", "That id matches \(hits.count) receipts.", ctx.lang),
                                               candidates: AssistantRow.json(shown, lang: ctx.lang)))
        }
    }

    static func notFoundLine(_ lang: String) -> String {
        L("没找到这张小票。", "No such receipt.", lang)
    }

    // MARK: 内部

    static func hex(_ id: UUID) -> String {
        id.uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    }

    private static func lowerBound(_ sorted: [String], _ value: String) -> Int? {
        var lo = 0, hi = sorted.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if sorted[mid] < value { lo = mid + 1 } else { hi = mid }
        }
        return lo < sorted.count && sorted[lo] == value ? lo : nil
    }

    private static func commonPrefix(_ a: String, _ b: String) -> Int {
        var n = 0
        for (x, y) in zip(a, b) {
            guard x == y else { break }
            n += 1
        }
        return n
    }
}

/// 指认一张小票的三种办法里的两种：`id`、`ref: last | on_screen`（规格 §5.1「指认对象不用先查」）。
/// 第三种（`match`：一组条件恰好命中一张）归 C1，用 B2 的 `AssistantReceiptQuery`。
@MainActor
enum AssistantTargets {

    /// 入参里有 `id` 用 `id`，没有看 `ref`；两样都没给 ⇒ nil（调用方再去看 `match`，或者回 `invalid`）。
    static func receipt(_ input: AssistantJSON, ctx: AssistantToolContext) -> Result<Transaction, AssistantToolError>? {
        if let raw = input["id"] {
            guard let id = raw.stringValue else {
                return .failure(AssistantToolError(.invalid, L("id 要是一串字。", "id must be a string.", ctx.lang)))
            }
            return AssistantShortID.receipt(id, ctx: ctx)
        }
        guard let rawRef = input["ref"] else { return nil }
        guard let ref = rawRef.stringValue else {
            return .failure(AssistantToolError(.invalid, "ref must be last or on_screen"))
        }
        let target: UUID?
        switch ref {
        case "last": target = KeeperLastReceipt.current(context: ctx.modelContext)   // W16 · ⑧：今天记下、还在账上的主小票
        case "on_screen": target = ctx.screen.onScreenReceiptID
        default: return .failure(AssistantToolError(.invalid, "ref must be last or on_screen"))
        }
        guard let target else {
            if ref == "last" { return .failure(lastMissing(ctx)) }
            return .failure(AssistantToolError(.notFound, L("你现在没停在哪张小票上。", "You're not on a receipt page right now.", ctx.lang)))
        }
        return AssistantShortID.receipt(target.uuidString, ctx: ctx)
    }

    /// `ref: "last"` 指不到时的报错（W10 跟进三）。原来只说「这段时间还没记过小票。」，模型转述成「账本里还没记过小票」就停下了。
    /// 照 `KeeperLastReceipt` 的实际口径说清 `last` 指什么（第五批 W16 · RULINGS H5-110 ⑧ ⑨ 改的口径）：今天（本地日 0:00–24:00）经 `receiptWritten`
    /// 记下、还在账上的那张主小票（手动记的、聊天卡上付掉的、「先问我」账单按了才打的都算；伴行、后台自动打的固定账单不算；落盘，App 重启后照样认）。
    /// 再用 `candidates` 带上账本里最近记的一张（按记账时刻 `createdAt`，伴行不算）—— 让模型先问用户、或带它的 id 再调；⛔ 不替用户选。
    static func lastMissing(_ ctx: AssistantToolContext) -> AssistantToolError {
        var fetch = FetchDescriptor<Transaction>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        fetch.fetchLimit = 8
        let latest = ((try? ctx.modelContext.fetch(fetch)) ?? []).filter { !KeeperEngine.isCompanionRow($0) }.prefix(lastCandidates)
        guard !latest.isEmpty else {
            return AssistantToolError(.notFound, L("ref: last 只指今天记下、还在账上的那张，现在没有这样一张；账本里也还没有小票。",
                                                   "ref last only means a receipt logged today that is still in the ledger, and there is none right now; the ledger has no receipts yet.",
                                                   ctx.lang))
        }
        return AssistantToolError(.notFound, L("ref: last 只指今天记下、还在账上的那张，现在没有这样一张。账本里最近记的一张在 candidates 里：要用它就带它的 id 再调一次，拿不准就先问用户是不是这张。",
                                               "ref last only means a receipt logged today that is still in the ledger, and there is none right now. The latest receipt in the ledger is in candidates: to use it, call again with its id; if unsure, first ask the user whether it's this one.",
                                               ctx.lang),
                                  candidates: AssistantRow.json(Array(latest), lang: ctx.lang))
    }

    /// `ref: last` 指不到时带几张最近记的小票（评测方量的是一张）。
    static let lastCandidates = 1

    /// 最近写下的那张小票（「刚才那笔」；`KeeperEngine.install()` 监听 `receiptWritten` 记下的，落盘、当天有效 —— `KeeperLastReceipt`）。
    /// 只看 id 和日子；要核那张还在、是主小票用 `KeeperLastReceipt.current(context:)`（`ref: "last"` 就是这么取的）。
    static func lastWrittenReceiptID() -> UUID? { KeeperEngine.lastWrittenReceiptID }
}

/// 一行小票。
@MainActor
enum AssistantRow {

    /// `find_receipts.fields` 点名的附加格（默认行是 id、date、merchant、amount、cur、shop + 不为空的 kind / tags / note）。
    /// `card`（付款卡名）、`place`（地点名）点名才给（RULINGS F2-7；`get_receipt` 有就给）；经纬度没有对应的一档。
    enum Field: String, CaseIterable, Sendable { case time, note, tags, kind, card, place, source, created }

    /// 列表里商户、备注各截到多少字（规格 §4.1「一行约 90 字符」）；`fields: ["note"]` 时备注截到 `noteFullLimit`。
    static let merchantLimit = 40
    static let noteListLimit = 40
    static let noteFullLimit = 200
    /// 地点名、付款卡名截到多少字（B2 原来的截法：地点名同商户 40，卡名 24）。
    static let placeLimit = 40
    static let cardLimit = 24

    /// 一行。`shortID` 没给就取 8 位（单张的调用方请先用 `AssistantShortID.unique` 拿整本账里唯一的那个）；
    /// `warrantyIDs`：保修柜里指着小票的 id（`tags` 的「保」要用；nil = 现查一次）。
    static func json(_ t: Transaction, lang: String, shortID: String? = nil, fields: Set<Field> = [],
                     warrantyIDs: Set<UUID>? = nil) -> AssistantJSON {
        let cur = t.currencyCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let kind = SearchEngine.kind(of: t)
        let warranty = warrantyIDs ?? t.modelContext.map { SearchEngine.warrantyTransactionIDs(context: $0) } ?? []
        let tags = SearchEngine.Mark.allCases.filter { SearchEngine.has($0, t, warrantyIDs: warranty) }
        let note = clip(t.note, fields.contains(.note) ? noteFullLimit : noteListLimit)
        var pairs: [(String, AssistantJSON?)] = [
            ("id", .string(shortID ?? AssistantShortID.short(t.id))),
            ("date", .string(StreetClock.dayKey(t.date))),
            ("merchant", .string(clip(t.merchant, merchantLimit))),
            ("amount", .number(MoneyRounding.round(abs(t.amount), to: cur))),
            ("dir", AssistantDir.shown(for: t).map { .string($0.rawValue) }),
            ("cur", .string(cur)),
            ("shop", .string(shopName(t, lang: lang))),
            ("kind", kind == .spend ? nil : .string(kind.rawValue)),
            ("tags", .array(tags.map { .string($0.rawValue) })),
            ("note", .string(note)),
        ]
        if fields.contains(.time) { pairs.append(("time", .string(STDates.hm(t.date)))) }
        if fields.contains(.card) { pairs.append(("card", .string(clip(t.cardName, cardLimit)))) }
        if fields.contains(.place) { pairs.append(("place", .string(clip(t.locationName, placeLimit)))) }
        if fields.contains(.source) { pairs.append(("source", t.source.map(AssistantJSON.string))) }
        if fields.contains(.created) { pairs.append(("created", .string(StreetClock.dayKey(t.createdAt) + " " + STDates.hm(t.createdAt)))) }
        return .compact(pairs)
    }

    /// 一组行：短 id 在整本账里唯一（撞了的加长）；保修柜只查一次。
    static func json(_ rows: [Transaction], lang: String, fields: Set<Field> = []) -> [AssistantJSON] {
        let context = rows.first?.modelContext
        let ids = AssistantShortID.unique(rows.map(\.id), context: context)
        let warranty = context.map { SearchEngine.warrantyTransactionIDs(context: $0) } ?? []
        return rows.map { json($0, lang: lang, shortID: ids[$0.id], fields: fields, warrantyIDs: warranty) }
    }

    /// 行上的 `shop`：店的显示名；进账行的 `category` 是来源键（salary …），印来源的名字。
    static func shopName(_ t: Transaction, lang: String) -> String {
        if SearchEngine.kind(of: t) == .income, let source = IncomeSource(rawValue: t.category) {
            return ShopNaming.isChinese(lang) ? source.zh : source.en
        }
        return ShopNaming.displayName(canonical: t.category, lang: lang)
    }

    /// trim 之后截到 `limit` 个字（超了末尾换成「…」）；空 = 空串（`compact` 会丢掉）。
    static func clip(_ raw: String?, _ limit: Int) -> String {
        let text = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count > limit else { return text }
        return String(text.prefix(max(1, limit - 1))) + "…"
    }
}
