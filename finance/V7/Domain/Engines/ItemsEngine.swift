//
//  ItemsEngine.swift
//  finance · v7 引擎 E4（街上的东西）
//
//  契约 §5.4。目录在 `StreetItemCatalog.swift`；这里是状态机：
//
//  · **里程碑**（`checkMilestones`）：自己数 `Award` 行（⛔ 不调 E1）—— 章 = stamp + noteStamp 未撤销、封 = seal 未撤销、
//    满月 = monthFull 未撤销；够数的件 `ownedAt = now`，返回这一趟新得到的（掌柜条「邮筒到了，挂上？」）。
//    拥有是**粘的**：后来删小票、撤销让章数掉回门槛以下，东西不收回（UI-SPEC §3.10「挣到过的都进目录」）。
//    不自动挂：挂不挂由人决定（UI-SPEC §8「目录里那件变成『有了』，掌柜条一句『邮筒到了，挂上？』」）。
//  · **应季**（`rolloverIfNeeded` / `lightSegment` / `seasonal`）：日历月（不跟结账日，UI-SPEC §3.15「天上的应季装饰
//    按日历走」）。每月 1 日起第一次跑：这个月那件 `monthKey = 本月`、`litSegments = 0`、挂到天上（「素的，等着亮」），
//    天上原来挂的卸下（UI-SPEC §8「月初 天上换成这个月的新装饰；想挂旧的去目录换」）。告示周题「七天都收摊」完成
//    一周 → `lightSegment` +1（上限 4），第 4 段亮起那一刻 `ownedAt`。没亮满的那件下个月就不再亮，明年同月从 0 再来。
//    已经拥有的那件（去年亮满的）到了月份只把 `monthKey` 挪到今年、段数记满，属于天上那组的照样挂上天，
//    别的位置的（煤气灯）不挪 —— 免得十月把你挂着的煤气灯从路灯位置摘走。
//  · **挂**（`hang` / `unhang` / `hanging`）：一件只挂到它在 23 屏的那个位置；同位置原来挂的卸下；写一条可撤销的回执
//    （`hangItem`，载荷 = 涉及几行的 `restoreItemState`）。例外：这个月还没亮满的应季件挂在**天上**（它就是那串
//    「挂着等亮」的灯，见简报）—— 即使它在目录里属于路灯 / 地上。天上没有明确挂的东西时，`hanging` 给这个月那件。
//  · **有了 N / 32**（`collected`）：目录里「挂着」或「有了」的件数 = 拥有的 + 这个月正挂在天上等亮的那件
//    （22 屏的分节计数就是这么数的：`items.filter(st)`，灯串 2 / 4 挂着也算）。夹具 11 / 32。
//
//  事件：`install()` 登记 `awardsChanged` / `receiptWritten` / `dayClosed` → `checkMilestones`（简报）。
//  ⚠️ 单测别调 `install()`（会把处理器挂进进程级的表，别的套件 post 事件时会改到它们的库）；直接调 `handle`。
//

import Foundation
import SwiftData

enum ItemsEngine {

    /// 契约 §5.4 里的 `Slot`：就是 C1 的 `StreetSlot`（sky lamp groundLeft groundRight window plaque）。
    typealias Slot = StreetSlot

    /// 里程碑的三种计数。
    enum MilestoneKind: String, CaseIterable, Sendable {
        case stamps, seals, fullMonths
    }

    enum ItemsError: Error, Equatable {
        /// 目录里没有这个 id。
        case unknownItem(String)
        /// 还没拥有（也不是这个月正在亮的那件），不能挂。
        case notOwned(String)
    }

    /// 三个计数（都只数未撤销的 `Award`）。
    struct Counts: Equatable, Sendable {
        var stamps: Int
        var seals: Int
        var fullMonths: Int

        func value(_ kind: MilestoneKind) -> Int {
            switch kind {
            case .stamps: return stamps
            case .seals: return seals
            case .fullMonths: return fullMonths
            }
        }
    }

    // MARK: - 计数（自己数 Award 行）

    static func counts(context: ModelContext) -> Counts {
        let stamp = AwardKind.stamp.rawValue, note = AwardKind.noteStamp.rawValue
        let seal = AwardKind.seal.rawValue, full = AwardKind.monthFull.rawValue
        let stamps = FetchDescriptor<Award>(predicate: #Predicate {
            ($0.kind == stamp || $0.kind == note) && $0.revokedAt == nil
        })
        let seals = FetchDescriptor<Award>(predicate: #Predicate { $0.kind == seal && $0.revokedAt == nil })
        let fulls = FetchDescriptor<Award>(predicate: #Predicate { $0.kind == full && $0.revokedAt == nil })
        return Counts(stamps: (try? context.fetchCount(stamps)) ?? 0,
                      seals: (try? context.fetchCount(seals)) ?? 0,
                      fullMonths: (try? context.fetchCount(fulls)) ?? 0)
    }

    // MARK: - 状态

    /// 全部状态行，按 `itemID`。同一个 id 出现两行（唯一约束本该挡住）时留最近改过的那行。
    static func states(context: ModelContext) -> [String: StreetItemState] {
        let rows = (try? context.fetch(FetchDescriptor<StreetItemState>())) ?? []
        var out: [String: StreetItemState] = [:]
        for row in rows {
            if let existing = out[row.itemID], existing.updatedAt >= row.updatedAt { continue }
            out[row.itemID] = row
        }
        return out
    }

    // MARK: - 月份（日历月，不跟结账日）

    /// "2026-11"。
    static func monthKey(_ d: Date) -> String {
        let c = StreetClock.calendar.dateComponents([.year, .month], from: d)
        return String(format: "%04d-%02d", c.year ?? 0, c.month ?? 0)
    }

    /// "2026-11" → 11；认不出 nil。
    static func month(ofKey key: String) -> Int? {
        let parts = key.split(separator: "-")
        guard parts.count >= 2, parts[0].count == 4, Int(parts[0]) != nil,
              let m = Int(parts[1]), (1...12).contains(m) else { return nil }
        return m
    }

    /// 现在这个月的应季件（11 月 = 灯串）。
    static func currentSeasonal(now: Date = StreetClock.now()) -> StreetItem {
        seasonalItem(month: StreetClock.calendar.component(.month, from: now))
    }

    // MARK: - 挂

    /// 六个位置现在挂的（契约 §5.4）。没挂的位置不在字典里；天上没有明确挂的东西时给这个月的应季件（「挂着等亮」）。
    static func hanging(context: ModelContext, now: Date = StreetClock.now()) -> [Slot: StreetItem] {
        hanging(states: states(context: context), now: now)
    }

    static func hanging(states: [String: StreetItemState], now: Date) -> [Slot: StreetItem] {
        var out: [Slot: StreetItem] = [:]
        var stamp: [Slot: Date] = [:]
        for state in states.values {
            guard let raw = state.slot, let slot = Slot(rawValue: raw), let item = item(id: state.itemID) else { continue }
            // 同一个位置有两行（不该发生）：最近挂上的那件算数。
            if let seen = stamp[slot], seen >= state.updatedAt { continue }
            out[slot] = item
            stamp[slot] = state.updatedAt
        }
        if out[.sky] == nil { out[.sky] = currentSeasonal(now: now) }
        return out
    }

    /// 挂一件（契约 §5.4）：必须已经拥有 —— 或者是这个月还在亮的那件（挂回天上）。同位置原来挂的卸下。
    /// 写回执 `hangItem`（可撤销：载荷是涉及的每一行挂之前的样子）。已经挂在那儿 = 什么都不做。
    static func hang(itemID: String, context: ModelContext, now: Date = StreetClock.now(),
                     actor: ChangeActor = .me) throws {
        guard let item = item(id: itemID) else { throw ItemsError.unknownItem(itemID) }
        var all = states(context: context)
        let isCurrentSeasonal = item.id == currentSeasonal(now: now).id
        let owned = all[item.id]?.ownedAt != nil
        guard owned || isCurrentSeasonal else { throw ItemsError.notOwned(itemID) }
        let target: Slot = owned ? item.slot : .sky
        if all[item.id]?.slot == target.rawValue { return }

        var before: [ItemStateSnapshot] = []
        for other in all.values where other.slot == target.rawValue && other.itemID != item.id {
            before.append(ItemStateSnapshot(other))
            other.slot = nil
            other.updatedAt = now
        }
        let row: StreetItemState
        if let existing = all[item.id] {
            before.append(ItemStateSnapshot(existing))
            row = existing
        } else {
            // 只可能是这个月那件、月初还没跑过 rollover：照 rollover 的样子建一行（monthKey = 本月、0 段）。
            row = StreetItemState(itemID: item.id, monthKey: monthKey(now), litSegments: 0, updatedAt: now)
            context.insert(row)
            all[item.id] = row
            var empty = ItemStateSnapshot(row)
            empty.slot = nil
            before.append(empty)
        }
        row.slot = target.rawValue
        row.updatedAt = now

        let slotZh = slotName(target, lang: "zh-Hans"), slotEn = slotName(target, lang: "en")
        try HistoryEngine.record(kind: .hangItem, actor: actor,
                                 title: ("挂上\(item.nameZh) · \(slotZh)", "Hung \(item.nameEn) · \(slotEn)"),
                                 undo: UndoPlan(ops: before.map { .restoreItemState($0) }),
                                 entityIDs: [row.id], context: context)
    }

    /// 取下某个位置挂的东西（目录「不挂」；22 屏右上 ⋯ 之类）。天上取下后 `hanging` 回到这个月的应季件。
    /// 那个位置本来就空 = 什么都不做。可撤销（回执 `hangItem`）。
    static func unhang(slot: Slot, context: ModelContext, now: Date = StreetClock.now(),
                       actor: ChangeActor = .me) throws {
        let all = states(context: context)
        let occupants = all.values.filter { $0.slot == slot.rawValue }
        guard !occupants.isEmpty else { return }
        var before: [ItemStateSnapshot] = []
        var names: [(zh: String, en: String)] = []
        for row in occupants {
            before.append(ItemStateSnapshot(row))
            if let item = item(id: row.itemID) { names.append((item.nameZh, item.nameEn)) }
            row.slot = nil
            row.updatedAt = now
        }
        let zh = names.first?.zh ?? slotName(slot, lang: "zh-Hans")
        let en = names.first?.en ?? slotName(slot, lang: "en")
        try HistoryEngine.record(kind: .hangItem, actor: actor,
                                 title: ("取下\(zh) · \(slotName(slot, lang: "zh-Hans"))",
                                         "Took down \(en) · \(slotName(slot, lang: "en"))"),
                                 undo: UndoPlan(ops: before.map { .restoreItemState($0) }),
                                 entityIDs: occupants.map(\.id), context: context)
    }

    /// 「挂回默认」（U3 简报：22 屏右上 ⋯）：天上 = 这个月的应季件（还没拥有、或它本来就属于天上那组）；
    /// 其余每个位置挂**最近拿到**的那件（没有就空着）。一条回执、可撤销。已经是默认的样子 = 什么都不做。
    static func hangDefaults(context: ModelContext, now: Date = StreetClock.now(),
                             actor: ChangeActor = .me) throws {
        let all = states(context: context)
        let current = currentSeasonal(now: now)
        var target: [String: Slot] = [:]
        if all[current.id]?.ownedAt == nil || current.slot == .sky { target[current.id] = .sky }
        for slot in Slot.allCases where slot != .sky {
            let owned = items(in: slot).compactMap { item -> (id: String, at: Date)? in
                guard let at = all[item.id]?.ownedAt else { return nil }
                return (item.id, at)
            }
            if let latest = owned.max(by: { $0.at < $1.at }), target[latest.id] == nil { target[latest.id] = slot }
        }
        var before: [ItemStateSnapshot] = []
        var touched: [UUID] = []
        for row in all.values {
            let want = target[row.itemID]?.rawValue
            guard row.slot != want else { continue }
            before.append(ItemStateSnapshot(row))
            row.slot = want
            row.updatedAt = now
            touched.append(row.id)
        }
        for (id, slot) in target where all[id] == nil {
            // 只可能是这个月那件、月初还没跑过 rollover。
            let row = StreetItemState(itemID: id, monthKey: monthKey(now), litSegments: 0,
                                      slot: slot.rawValue, updatedAt: now)
            context.insert(row)
            var empty = ItemStateSnapshot(row)
            empty.slot = nil
            before.append(empty)
            touched.append(row.id)
        }
        guard !before.isEmpty else { return }
        try HistoryEngine.record(kind: .hangItem, actor: actor,
                                 title: ("街上的东西挂回默认", "Street items back to default"),
                                 undo: UndoPlan(ops: before.map { .restoreItemState($0) }),
                                 entityIDs: touched, context: context)
    }

    // MARK: - 里程碑

    /// 章 / 封 / 满月攒到数 → `ownedAt = now`，返回这一趟新得到的（章 → 封 → 满月，各按门槛升序）。
    /// 顺手跑一次 `rolloverIfNeeded`（StreetMaintenance 只调这一个，月初换天上那件要有人跑）。
    @discardableResult
    static func checkMilestones(context: ModelContext, now: Date = StreetClock.now()) throws -> [StreetItem] {
        try rolloverIfNeeded(context: context, now: now)
        let c = counts(context: context)
        var all = states(context: context)
        var newly: [StreetItem] = []
        let milestones = catalog.compactMap { item -> (StreetItem, MilestoneKind, Int)? in
            guard let m = item.milestone else { return nil }
            return (item, m.kind, m.threshold)
        }.sorted { lhs, rhs in
            let l = MilestoneKind.allCases.firstIndex(of: lhs.1) ?? 0
            let r = MilestoneKind.allCases.firstIndex(of: rhs.1) ?? 0
            return l != r ? l < r : lhs.2 < rhs.2
        }
        for (item, kind, threshold) in milestones where c.value(kind) >= threshold {
            let row = ensureState(item.id, in: &all, context: context, now: now)
            guard row.ownedAt == nil else { continue }
            row.ownedAt = now
            row.updatedAt = now
            newly.append(item)
        }
        guard !newly.isEmpty else { return [] }
        try commit(context)
        noteArrivals(newly.map(\.id))
        return newly
    }

    /// 下一件里程碑与还差多少（默认看章：页眉右上那十根小柱、「下一件 唱片 1,600 章 · 还差 282」）。
    /// 按计数找第一个门槛 > 现在数的；这一种全走完了返回 nil。
    static func nextMilestone(context: ModelContext, kind: MilestoneKind = .stamps) -> (item: StreetItem, remaining: Int)? {
        nextMilestone(kind: kind, counts: counts(context: context))
    }

    static func nextMilestone(kind: MilestoneKind, counts c: Counts) -> (item: StreetItem, remaining: Int)? {
        let have = c.value(kind)
        let next = catalog.compactMap { item -> (StreetItem, Int)? in
            guard let m = item.milestone, m.kind == kind, m.threshold > have else { return nil }
            return (item, m.threshold)
        }.min { $0.1 < $1.1 }
        guard let next else { return nil }
        return (next.0, next.1 - have)
    }

    /// 页眉右上十根小柱亮几根：⌊10 × 章 / 下一件的门槛⌋，0…10；章的里程碑全走完 = 10。
    /// 稿图 01 / 09 屏 1,318 章 → `stamps('1,318', 8)`：⌊10 × 1,318 / 1,600⌋ = 8（03 屏 1,323 也是 8）。
    static func stampBars(context: ModelContext) -> Int {
        stampBars(counts: counts(context: context))
    }

    static func stampBars(counts c: Counts) -> Int {
        guard let next = nextMilestone(kind: .stamps, counts: c), let threshold = next.item.milestone?.threshold,
              threshold > 0 else { return 10 }
        return min(10, max(0, c.stamps * 10 / threshold))
    }

    // MARK: - 应季

    /// 某个月的应季件与亮了几段（契约 §5.4）。那件的状态停在别的月份（去年 / 还没开始）= 0 段。
    /// 键认不出时按现在这个月。
    static func seasonal(monthKey key: String, context: ModelContext) -> (item: StreetItem, lit: Int) {
        let m = month(ofKey: key) ?? StreetClock.calendar.component(.month, from: StreetClock.now())
        let item = seasonalItem(month: m)
        guard let row = states(context: context)[item.id], row.monthKey == key else { return (item, 0) }
        return (item, min(max(row.litSegments, 0), segmentsPerItem))
    }

    /// 告示周题完成：这个月那件亮一段（契约 §5.4 的形状）。
    static func lightSegment(context: ModelContext) throws {
        try lightSegment(monthKey: monthKey(StreetClock.now()), context: context, now: StreetClock.now())
    }

    /// 某个月那件亮一段（+1，上限 4）；第 4 段亮起那一刻 `ownedAt = now`。写一条不可撤销的回执
    /// （`hangItem` · 自动 ·「灯串亮了第 3 段」—— 夹具里那条同一个写法）。
    /// `monthKey` 给周题那一周周日所在的月（周日补收、周一才完成的那周，算回上个月那件）。
    /// 已经亮满 / 那个月已经被更新的一轮盖过 = 什么都不做，返回那一行。
    @discardableResult
    static func lightSegment(monthKey key: String, context: ModelContext,
                             now: Date = StreetClock.now()) throws -> StreetItemState? {
        guard let m = month(ofKey: key) else { return nil }
        if key == monthKey(now) { try rolloverIfNeeded(context: context, now: now) }
        var all = states(context: context)
        let item = seasonalItem(month: m)
        let existed = all[item.id] != nil
        let row = ensureState(item.id, in: &all, context: context, now: now)
        var dirty = !existed
        if row.monthKey != key {
            // 那个月里没跑过 rollover（那个月没打开过 App）：从 0 起算那个月。更新的一轮已经开始了就不再补。
            guard key > (row.monthKey ?? "") else {
                if dirty { try commit(context) }
                return row
            }
            row.monthKey = key
            row.litSegments = row.ownedAt == nil ? 0 : segmentsPerItem
            dirty = true
        }
        guard row.litSegments < segmentsPerItem else {
            if dirty { try commit(context) }
            return row
        }
        row.litSegments += 1
        row.updatedAt = now
        let n = row.litSegments
        let arrived = n >= segmentsPerItem && row.ownedAt == nil
        if arrived { row.ownedAt = now }
        try HistoryEngine.record(kind: .hangItem, actor: .auto,
                                 title: ("\(item.nameZh)亮了第 \(n) 段", "\(item.nameEn): part \(n) lit"),
                                 undo: nil, entityIDs: [row.id], context: context)
        if arrived { noteArrivals([item.id]) }
        return row
    }

    /// 月初换天上那件（幂等，跑多少次都一样）。返回这一趟改没改库。
    /// ① 兜底：四段亮满却没记拥有的应季件补 `ownedAt`；② 这个月那件的 `monthKey` 不是本月 → 换月（见文件头）。
    @discardableResult
    static func rolloverIfNeeded(context: ModelContext, now: Date = StreetClock.now()) throws -> Bool {
        var all = states(context: context)
        let key = monthKey(now)
        let item = currentSeasonal(now: now)
        var changed = false
        var arrived: [String] = []

        for seasonal in catalog where seasonal.isSeasonal {
            guard let row = all[seasonal.id], row.ownedAt == nil, row.litSegments >= segmentsPerItem else { continue }
            row.ownedAt = now
            row.updatedAt = now
            arrived.append(seasonal.id)
            changed = true
        }

        let row = ensureState(item.id, in: &all, context: context, now: now)
        if row.monthKey != key {
            let wasOwned = row.ownedAt != nil
            row.monthKey = key
            row.litSegments = wasOwned ? segmentsPerItem : 0
            if !wasOwned || item.slot == .sky {
                for other in all.values where other.slot == Slot.sky.rawValue && other.itemID != item.id {
                    other.slot = nil
                    other.updatedAt = now
                }
                row.slot = Slot.sky.rawValue
            }
            row.updatedAt = now
            changed = true
        }
        if changed { try commit(context) }
        if !arrived.isEmpty { noteArrivals(arrived) }
        return changed
    }

    // MARK: - 目录页（22 屏）

    /// 一格：挂着 = 荧光黄边；有了 = 实线边；还没有 = 虚线边（23 屏图例）。
    struct Tile: Identifiable, Hashable, Sendable {
        enum State: String, Sendable { case hung, have, lock }
        var item: StreetItem
        var state: State
        /// 格子下面那行：「11 月 · 2 / 4 · 挂着」「8 月 · 亮满了」「1,600 章 · 还差 282」…（22 屏原样）。
        var howZh: String
        var howEn: String
        var id: String { item.id }
        func how(lang: String = AppLanguage.current) -> String { L(zh: howZh, en: howEn, lang) }
    }

    /// 「挂着的」一格：位置 + 现在挂的 + 小字（天上那件没亮满写「灯串 2 / 4」，其余写名字）。
    struct HungSlot: Identifiable, Hashable, Sendable {
        var slot: Slot
        var item: StreetItem?
        var labelZh: String
        var labelEn: String
        var id: String { slot.rawValue }
        func label(lang: String = AppLanguage.current) -> String { L(zh: labelZh, en: labelEn, lang) }
    }

    /// 目录 32 格（`catalog` 顺序）。
    static func tiles(context: ModelContext, now: Date = StreetClock.now()) -> [Tile] {
        let all = states(context: context)
        return tiles(states: all, counts: counts(context: context), now: now)
    }

    static func tiles(states all: [String: StreetItemState], counts c: Counts, now: Date) -> [Tile] {
        let hung = Set(hanging(states: all, now: now).values.map(\.id))
        let currentKey = monthKey(now)
        let current = currentSeasonal(now: now)
        let nextStamp = nextMilestone(kind: .stamps, counts: c)
        let nextSeal = nextMilestone(kind: .seals, counts: c)
        return catalog.map { (item: StreetItem) -> Tile in
            let row = all[item.id]
            let owned = row?.ownedAt != nil
            let isHung = hung.contains(item.id)
            let state: Tile.State = isHung ? .hung : (owned ? .have : .lock)
            let how: (zh: String, en: String)
            switch item.requirement {
            case .seasonal(let m):
                let lit = min(max(row?.litSegments ?? 0, 0), segmentsPerItem)
                let rolled = row?.monthKey == currentKey
                if item.id == current.id && (rolled ? lit < segmentsPerItem : !owned) {
                    // 这个月那件还在亮（还没跑 rollover 的按 0 段）。
                    let shown = rolled ? lit : 0
                    how = isHung ? ("\(monthZh(m)) · \(shown) / 4 · 挂着", "\(monthEn(m)) · \(shown) / 4 · up")
                                 : ("\(monthZh(m)) · \(shown) / 4", "\(monthEn(m)) · \(shown) / 4")
                } else if owned {
                    how = isHung ? ("\(monthZh(m)) · 挂着", "\(monthEn(m)) · up")
                                 : ("\(monthZh(m)) · 亮满了", "\(monthEn(m)) · fully lit")
                } else if let row, let k = row.monthKey, k < currentKey, lit > 0 {
                    how = ("\(monthZh(m)) · \(lit) / 4 · 明年再来", "\(monthEn(m)) · \(lit) / 4 · next year")
                } else {
                    how = (monthZh(m), monthEn(m))
                }
            case .stamps(let n), .seals(let n), .fullMonths(let n):
                let kind = item.milestone?.kind ?? .stamps
                let base = milestoneText(kind, n)
                if owned {
                    how = isHung ? ("\(base.zh) · 挂着", "\(base.en) · up") : base
                } else if kind == .stamps, let next = nextStamp, next.item.id == item.id {
                    how = ("\(base.zh) · 还差 \(grouped(next.remaining))", "\(base.en) · \(grouped(next.remaining)) to go")
                } else if kind == .seals, let next = nextSeal, next.item.id == item.id {
                    how = ("\(base.zh) · 还差 \(grouped(next.remaining))", "\(base.en) · \(grouped(next.remaining)) to go")
                } else {
                    how = base
                }
            }
            return Tile(item: item, state: state, howZh: how.zh, howEn: how.en)
        }
    }

    /// 「挂着的」六格（`StreetSlot.allCases` 顺序）。
    static func hungSlots(context: ModelContext, now: Date = StreetClock.now()) -> [HungSlot] {
        let all = states(context: context)
        let hung = hanging(states: all, now: now)
        let currentKey = monthKey(now)
        return Slot.allCases.map { (slot: Slot) -> HungSlot in
            guard let item = hung[slot] else { return HungSlot(slot: slot, item: nil, labelZh: "", labelEn: "") }
            let row = all[item.id]
            let rolled = row?.monthKey == currentKey
            let lit = rolled ? min(max(row?.litSegments ?? 0, 0), segmentsPerItem) : 0
            let owned = row?.ownedAt != nil
            if item.id == currentSeasonal(now: now).id && (rolled ? lit < segmentsPerItem : !owned) {
                return HungSlot(slot: slot, item: item, labelZh: "\(item.nameZh) \(lit) / 4",
                                labelEn: "\(item.nameEn) \(lit) / 4")
            }
            return HungSlot(slot: slot, item: item, labelZh: item.nameZh, labelEn: item.nameEn)
        }
    }

    /// 「有了 N / 32」（22 屏页眉、街口牌子「东西 11 / 32」）：挂着或拥有的件数。
    static func collected(context: ModelContext, now: Date = StreetClock.now()) -> (have: Int, total: Int) {
        let t = tiles(context: context, now: now)
        return (t.filter { $0.state != .lock }.count, catalog.count)
    }

    /// 某个位置那一节的「n / m」（22 屏 `sec(g.slot, "2 / 6 · …")`）。
    static func sectionCount(_ slot: Slot, tiles: [Tile]) -> (have: Int, total: Int) {
        let mine = tiles.filter { $0.item.slot == slot }
        return (mine.filter { $0.state != .lock }.count, mine.count)
    }

    // MARK: - 刚拿到的（掌柜条「邮筒到了，挂上？」）

    private static let arrivalsLock = NSLock()
    private static var pendingArrivals: [String] = []

    /// 取走自上次以来新拿到的东西（里程碑或第四段亮满），取一次就清空。只在内存里：App 重开后不再提（目录里照样是「有了」）。
    static func consumeArrivals() -> [StreetItem] {
        arrivalsLock.lock()
        defer { arrivalsLock.unlock() }
        let ids = pendingArrivals
        pendingArrivals.removeAll()
        return ids.compactMap { item(id: $0) }
    }

    private static func noteArrivals(_ ids: [String]) {
        arrivalsLock.lock()
        defer { arrivalsLock.unlock() }
        for id in ids where !pendingArrivals.contains(id) { pendingArrivals.append(id) }
    }

    // MARK: - 登记

    /// 登记事件处理器（`EngineRegistry.installAll()` 调；重复调只登记一次，`StreetEvents.reset()` 之后能再装；
    /// 键与 `EngineRegistry` 外层不同名，见 `StampEngine.install`）。
    static func install() {
        StreetEvents.installOnce("ItemsEngine.on") {
            StreetEvents.on { event, context in
                ItemsEngine.handle(event, context: context)
            }
        }
    }

    /// 事件 → 里程碑（`install` 登记的就是它；单测直接调）。处理器不能抛：失败只在 DEBUG 打一行，下次事件再补。
    static func handle(_ event: StreetEvent, context: ModelContext, now: Date = StreetClock.now()) {
        switch event {
        case .awardsChanged, .receiptWritten, .dayClosed:
            do {
                try checkMilestones(context: context, now: now)
            } catch {
                #if DEBUG
                print("ItemsEngine.handle failed: \(error)")
                #endif
            }
        default:
            break
        }
    }

    // MARK: - 内部

    private static func ensureState(_ id: String, in all: inout [String: StreetItemState],
                                    context: ModelContext, now: Date) -> StreetItemState {
        if let row = all[id] { return row }
        let row = StreetItemState(itemID: id, updatedAt: now)
        context.insert(row)
        all[id] = row
        return row
    }

    static func commit(_ context: ModelContext) throws {
        try LedgerWriteGate.ensureWritable(context)
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }
}
