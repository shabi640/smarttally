//
//  BulletinEngine.swift
//  finance · v7 引擎 E4（告示）
//
//  契约 §5.4 + 简报。题库与海报文案在 `BulletinEngine+Posters.swift`，AI 题在 `BulletinEngine+AI.swift`。
//
//  板上有两种东西（09 屏六张海报）：
//  · **现算的三张**（不入表）：今日「记今天的小票」、今日「收摊」、本月「守住本月电力」（本期有电力计划才有）。
//    它们完全由数据决定（今天的小票 / 今天的日结单 / 电力计划），所以每次现算；C1 的夹具也是这个口径
//    （FIXTURE.md §4「『今日』『本月』那三张海报是 BulletinEngine 现算的，不入表」）。
//  · **一周一批的题**（`BulletinTask` 行，`weekKey` = ISO 周）：「七天都收摊」每周都有（它是给天上那件亮段的唯一来路，
//    UI-SPEC §3.10 第 2 点「四周亮满」—— 不能轮换掉）+ 一道轮换题（「给 10 张小票写一句」/「这周记满 5 天」）
//    + 模型可用时一道 AI 题（「补上没写店名的 N 张」）。夹具 W48 就是这三行。
//
//  规则：
//  · `refreshIfNeeded`：这一周还没有批次（且这一周没出过 —— 出过又全撕了就不补）→ 出新的一批；
//    「周一换告示」关着：不换新，把最近那一批原样抄到这一周（周题照样能挣这一周的那一段），从来没出过则照常出第一批。
//    顺手跑 `ItemsEngine.rolloverIfNeeded`（月初换天上那件，和告示一样按日历走）。
//  · `recomputeProgress`：按数据重算（这一周 + 上一周没完成的；上一周的「补收的也算」），可升可降；
//    第一次够数记 `doneAt`（之后不再清掉：奖励只发一次）；「七天都收摊」够数 → `ItemsEngine.lightSegment`
//    （E4 一人实现两个引擎，简报写明这是唯一允许直接调用的一对），亮的是那一周周日所在月的那件。
//    ⚠️ 只在事件里和出新批次时重算，`refreshIfNeeded` 不顺手重算已有的批次 —— 夹具的 5 / 7 · 6 / 10 · 1 / 3
//    是稿图上的数，按夹具的数据算不出来（见 E4-NOTES ⑤），这样实拍 09 屏时还是稿图的数。
//  · 撕掉 `tear`：删那一行，章 / 封一个不动。
//  · 不出「花多少」的题（UI-SPEC §3.5）；守电力那张只是把你自己定的电力摆上来，结算看月结单（「守」章，E1）。
//

import Foundation
import SwiftData

enum BulletinEngine {

    /// 题库键（`BulletinTask.templateKey`）。AI 题的行固定是 `BulletinTask.aiTemplateKey`（"ai"）。
    enum Key {
        static let todayLog = "todayLog"
        static let todayClose = "todayClose"
        static let holdPower = "holdPower"
        static let closeAllWeek = "closeAllWeek"      // 与夹具同名
        static let noteReceipts = "noteReceipts"      // 与夹具同名
        static let logDays = "logDays"
        static let placeless = "placeless"
    }

    /// 报销差额回店的调整行（E1 `StampEngine.settlementAdjustSource` 同一个串；这里不引用别的引擎的类型，抄值）。
    static let settlementAdjustSource = "settlement-adjust"

    /// AI 题「这一周已经出过」的标记（App Group suite，`v7.` 前缀）。⚠️ 不在 `StreetSettings.Key.all` 里
    /// （那是 C1 的文件），`resetAll()` 清不到它 —— 写进 E4-NOTES ⑤ 请总控并进去。
    static let aiWeekDefaultsKey = "v7.lastBoardAIWeekKey"

    // MARK: - 环境（单测注入；默认读 StreetClock / StreetSettings）

    struct Env {
        var now: Date
        /// 结账日（守电力那张按它找本期的电力计划）。
        var billingDay: Int
        /// 「周一换告示」。
        var weeklyRefreshOn: Bool
        /// AI 题用哪种语言写（另一种语言落模板原句）。
        var lang: String
        var readLastWeekKey: () -> String?
        var writeLastWeekKey: (String) -> Void
        var readAIWeekKey: () -> String?
        var writeAIWeekKey: (String) -> Void
        /// 端侧模型能不能用（默认 `AIReadiness.current == .ready`）。
        var modelAvailable: () -> Bool
        /// 让模型写 AI 题的那句理由；nil = 没写成（落模板原句）。
        var phrase: (BulletinAIFacts, String) async -> String?

        static var current: Env {
            Env(now: StreetClock.now(),
                billingDay: StreetSettings.billingDay,
                weeklyRefreshOn: StreetSettings.boardWeeklyRefreshOn,
                lang: AppLanguage.current,
                readLastWeekKey: { StreetSettings.lastBoardWeekKey },
                writeLastWeekKey: { StreetSettings.lastBoardWeekKey = $0 },
                readAIWeekKey: { StreetSettings.defaults.string(forKey: BulletinEngine.aiWeekDefaultsKey) },
                writeAIWeekKey: { StreetSettings.defaults.set($0, forKey: BulletinEngine.aiWeekDefaultsKey) },
                modelAvailable: { BulletinAI.isAvailable() },
                phrase: { facts, lang in await BulletinAI.phrase(facts, lang) })
        }

        /// 只换「现在」。
        func at(_ date: Date) -> Env {
            var copy = self
            copy.now = date
            return copy
        }
    }

    // MARK: - 刷新

    /// 契约 §5.4 的形状。
    static func refreshIfNeeded(context: ModelContext, now: Date) throws {
        try refreshIfNeeded(context: context, env: Env.current.at(now))
    }

    /// 这一周该有一批就出一批（规则见文件头）。返回这一趟有没有出新的 / 抄过来一批。
    @discardableResult
    static func refreshIfNeeded(context: ModelContext, env: Env) throws -> Bool {
        try ItemsEngine.rolloverIfNeeded(context: context, now: env.now)
        let wk = StreetClock.weekKey(env.now)
        let all = allTasks(context: context)
        if all.contains(where: { $0.weekKey == wk }) {
            if env.readLastWeekKey() != wk { env.writeLastWeekKey(wk) }
            return false
        }
        let last = env.readLastWeekKey()
        if last == wk { return false }   // 这一周出过、全撕了：不补

        var batch: [BulletinTask] = []
        if !env.weeklyRefreshOn, last != nil,
           let latest = all.filter({ !$0.isAI }).map(\.weekKey).max() {
            // 开关关着：抄最近那一批（AI 题是按那一周的数据出的，不抄）。
            for old in all where old.weekKey == latest && !old.isAI {
                batch.append(BulletinTask(weekKey: wk, templateKey: old.templateKey,
                                          titleZh: old.titleZh, titleEn: old.titleEn,
                                          detailZh: old.detailZh, detailEn: old.detailEn,
                                          goal: old.goal, progress: 0,
                                          rewardItemID: old.templateKey == Key.closeAllWeek
                                            ? rewardItemID(weekKey: wk) : old.rewardItemID,
                                          isAI: false, createdAt: env.now))
            }
        }
        if batch.isEmpty { batch = makeBatch(weekKey: wk, now: env.now) }
        for row in batch { context.insert(row) }
        try ItemsEngine.commit(context)
        env.writeLastWeekKey(wk)
        // 新批次的进度当场按数据算一次（失败不影响批次本身；下一次事件再算）。
        try? recomputeProgress(context: context, env: env)
        return true
    }

    /// 新的一批：「七天都收摊」+ 这一周的轮换题。
    static func makeBatch(weekKey wk: String, now: Date) -> [BulletinTask] {
        var out: [BulletinTask] = []
        if let close = template(Key.closeAllWeek) {
            out.append(BulletinTask(weekKey: wk, templateKey: close.key, titleZh: close.titleZh, titleEn: close.titleEn,
                                    detailZh: close.detailZh, detailEn: close.detailEn, goal: close.goal,
                                    progress: 0, rewardItemID: rewardItemID(weekKey: wk), isAI: false, createdAt: now))
        }
        let rotating = rotatingTemplate(weekKey: wk)
        out.append(BulletinTask(weekKey: wk, templateKey: rotating.key, titleZh: rotating.titleZh,
                                titleEn: rotating.titleEn, detailZh: rotating.detailZh, detailEn: rotating.detailEn,
                                goal: rotating.goal, progress: 0, rewardItemID: nil, isAI: false, createdAt: now))
        return out
    }

    /// 这一周的轮换题：按 ISO 周序号轮（W48 → 「给 10 张小票写一句」，与夹具那一周一致）。
    static func rotatingTemplate(weekKey wk: String) -> BulletinTemplate {
        let pool = templates.filter { $0.role == .rotating }
        let n = Int(wk.split(separator: "W").last ?? "") ?? 0
        return pool[((n % pool.count) + pool.count) % pool.count]
    }

    /// 「七天都收摊」的奖品：那一周周日所在月的应季件。
    static func rewardItemID(weekKey wk: String) -> String? {
        guard let key = sundayMonthKey(weekKey: wk), let m = ItemsEngine.month(ofKey: key) else { return nil }
        return ItemsEngine.seasonalItem(month: m).id
    }

    // MARK: - 读

    /// 契约 §5.4：这一周板上的题（入表的那些：周题 + AI 题），「七天都收摊」在前、轮换题、AI 题在后。
    /// 现算的三张海报不在这里，整块板请用 `posters(context:)`。
    static func tasks(context: ModelContext) -> [BulletinTask] {
        tasks(context: context, env: .current)
    }

    static func tasks(context: ModelContext, env: Env) -> [BulletinTask] {
        let wk = StreetClock.weekKey(env.now)
        let all = allTasks(context: context)
        var rows = all.filter { $0.weekKey == wk }
        if rows.isEmpty, !env.weeklyRefreshOn, let latest = all.map(\.weekKey).max() {
            rows = all.filter { $0.weekKey == latest }   // 开关关着、这周还没抄过来：先给最近那一批
        }
        return rows.sorted(by: boardOrder)
    }

    static func allTasks(context: ModelContext) -> [BulletinTask] {
        (try? context.fetch(FetchDescriptor<BulletinTask>())) ?? []
    }

    private static func rank(_ t: BulletinTask) -> Int {
        if t.isAI || t.templateKey == BulletinTask.aiTemplateKey { return 2 }
        return t.templateKey == Key.closeAllWeek ? 0 : 1
    }

    private static func boardOrder(_ a: BulletinTask, _ b: BulletinTask) -> Bool {
        if rank(a) != rank(b) { return rank(a) < rank(b) }
        if a.createdAt != b.createdAt { return a.createdAt < b.createdAt }
        return a.id.uuidString < b.id.uuidString
    }

    // MARK: - 进度

    /// 契约 §5.4 的形状。
    static func recomputeProgress(context: ModelContext) throws {
        try recomputeProgress(context: context, env: .current)
    }

    /// 按数据重算这一周的题（与上一周还没完成的）。够数第一次 → `doneAt`；「七天都收摊」够数 → 亮一段。
    static func recomputeProgress(context: ModelContext, env: Env) throws {
        let wk = StreetClock.weekKey(env.now)
        let thisWeek = weekRange(containing: env.now)
        let prevWk = StreetClock.weekKey(thisWeek.lowerBound.addingTimeInterval(-1))
        let rows = allTasks(context: context).filter {
            $0.weekKey == wk || ($0.weekKey == prevWk && $0.doneAt == nil)
        }
        guard !rows.isEmpty else { return }
        var dirty = false
        var rewards: [BulletinTask] = []
        for row in rows {
            guard let week = weekRange(weekKey: row.weekKey),
                  let p = progress(for: row, week: week, context: context) else { continue }
            if row.progress != p {
                row.progress = p
                dirty = true
            }
            if row.doneAt == nil, row.goal > 0, p >= row.goal {
                row.doneAt = env.now
                dirty = true
                if row.templateKey == Key.closeAllWeek { rewards.append(row) }
            }
        }
        // 奖励：`lightSegment` 的回执 save 一次，把上面的进度 / doneAt 一起带走；失败整趟回滚，下一次事件再来。
        for row in rewards {
            guard let key = sundayMonthKey(weekKey: row.weekKey) else { continue }
            try ItemsEngine.lightSegment(monthKey: key, context: context, now: env.now)
        }
        if dirty, context.hasChanges { try ItemsEngine.commit(context) }
    }

    /// 一道题按数据算的进度；认不出的题库键返回 nil（保留库里的数）。
    static func progress(for row: BulletinTask, week: Range<Date>, context: ModelContext) -> Int? {
        switch row.templateKey {
        case Key.closeAllWeek:
            return closedDays(in: week, context: context)
        case Key.noteReceipts:
            return receipts(in: week, context: context).filter { TransactionManager.normalizedNote($0.note) != nil }.count
        case Key.logDays:
            return Set(receipts(in: week, context: context).map { StreetClock.dayKey($0.date) }).count
        case Key.placeless, BulletinTask.aiTemplateKey:
            // 「补上没写店名的 N 张」：上一周只有金额的店里小票还剩几张 → 补了几张。AI 题目前只出这一种。
            let last = previousWeek(of: week)
            return max(0, row.goal - placelessReceipts(in: last, context: context).count)
        default:
            return nil
        }
    }

    // MARK: - 撕掉

    /// 撕掉一道题（U3 简报要的 `tear`）：删那一行；章 / 封一个不动（UI-SPEC §3.5「不想做的撕掉，不扣章」）。
    /// 现算的三张海报没有行，撕不掉。找不到这一行 = 什么都不做。
    static func tear(taskID: UUID, context: ModelContext) throws {
        let id = taskID
        let rows = (try? context.fetch(FetchDescriptor<BulletinTask>(predicate: #Predicate { $0.id == id }))) ?? []
        guard !rows.isEmpty else { return }
        for row in rows { context.delete(row) }
        try ItemsEngine.commit(context)
    }

    // MARK: - 登记

    /// 登记事件处理器（`EngineRegistry.installAll()` 调；重复调只登记一次，`StreetEvents.reset()` 之后能再装；
    /// 键与 `EngineRegistry` 外层不同名，见 `StampEngine.install`）。
    static func install() {
        StreetEvents.installOnce("BulletinEngine.on") {
            StreetEvents.on { event, context in
                BulletinEngine.handle(event, context: context)
            }
        }
    }

    /// 事件 → 重算进度（`install` 登记的就是它；单测直接调）。处理器不能抛：失败只在 DEBUG 打一行。
    static func handle(_ event: StreetEvent, context: ModelContext, env: Env = .current) {
        switch event {
        case .receiptWritten, .receiptPatched, .receiptDeleted, .dayClosed, .dayReopened,
             .historyChanged, .statementGenerated:
            do {
                try recomputeProgress(context: context, env: env)
            } catch {
                #if DEBUG
                print("BulletinEngine.handle failed: \(error)")
                #endif
            }
        default:
            break
        }
    }

    // MARK: - 周（ISO 周，周一起；和 `StreetClock.weekKey` 同口径）

    /// 包含 `d` 的那一周 `[周一 00:00, 下周一 00:00)`。
    static func weekRange(containing d: Date) -> Range<Date> {
        let cal = StreetClock.calendar
        if let i = cal.dateInterval(of: .weekOfYear, for: d) { return i.start..<i.end }
        let start = cal.startOfDay(for: d)
        return start..<(cal.date(byAdding: .day, value: 7, to: start) ?? start.addingTimeInterval(7 * 86_400))
    }

    /// "2026-W48" → 那一周；认不出 nil。
    static func weekRange(weekKey: String) -> Range<Date>? {
        let parts = weekKey.components(separatedBy: "-W")
        guard parts.count == 2, let y = Int(parts[0]), let w = Int(parts[1]) else { return nil }
        var iso = Calendar(identifier: .iso8601)
        iso.timeZone = StreetClock.calendar.timeZone
        var c = DateComponents()
        c.weekday = 2
        c.weekOfYear = w
        c.yearForWeekOfYear = y
        guard let monday = iso.date(from: c) else { return nil }
        let cal = StreetClock.calendar
        let start = cal.startOfDay(for: monday)
        guard let end = cal.date(byAdding: .day, value: 7, to: start),
              StreetClock.weekKey(start) == weekKey else { return nil }
        return start..<end
    }

    /// 那一周周日所在的月 "2026-11"（「七天都收摊」亮的是这个月那件）。
    static func sundayMonthKey(weekKey: String) -> String? {
        guard let week = weekRange(weekKey: weekKey),
              let sunday = StreetClock.calendar.date(byAdding: .day, value: 6, to: week.lowerBound) else { return nil }
        return ItemsEngine.monthKey(sunday)
    }

    /// 这一周还剩几天（今天之后到周日；周二 → 5）。09 屏页眉「本周还剩 4 天」照夹具的周二算不出 4，见 E4-NOTES。
    static func daysLeftThisWeek(now: Date = StreetClock.now()) -> Int {
        let cal = StreetClock.calendar
        let week = weekRange(containing: now)
        let today = cal.startOfDay(for: now)
        let lastDay = cal.date(byAdding: .day, value: -1, to: week.upperBound) ?? today
        return max(0, cal.dateComponents([.day], from: today, to: cal.startOfDay(for: lastDay)).day ?? 0)
    }

    static func previousWeek(of week: Range<Date>) -> Range<Date> {
        let cal = StreetClock.calendar
        let start = cal.date(byAdding: .day, value: -7, to: week.lowerBound) ?? week.lowerBound.addingTimeInterval(-7 * 86_400)
        return start..<week.lowerBound
    }

    // MARK: - 取数

    /// 能盖章的那些小票（和 E1 的判据同一组例外：AA 欠条伴行、报销差额回店的调整行不算一张）。
    static func receipts(in range: Range<Date>, context: ModelContext) -> [Transaction] {
        let lo = range.lowerBound, hi = range.upperBound
        let rows = (try? context.fetch(FetchDescriptor<Transaction>(predicate: #Predicate { $0.date >= lo && $0.date < hi }))) ?? []
        return rows.filter(isCountable)
    }

    static func isCountable(_ tx: Transaction) -> Bool {
        if tx.splitSourceID != nil && tx.kind == .loanOut { return false }
        if tx.source == settlementAdjustSource { return false }
        return true
    }

    /// 只有金额、没写店名（商家）的店里小票。
    static func placelessReceipts(in range: Range<Date>, context: ModelContext) -> [Transaction] {
        receipts(in: range, context: context).filter {
            $0.entryKind == nil && $0.merchant.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    /// 一周里有日结单的天数（补收的也算：只看收的是哪一天，不看哪天收的）。
    static func closedDays(in week: Range<Date>, context: ModelContext) -> Int {
        let lo = StreetClock.dayKey(week.lowerBound)
        let hi = StreetClock.dayKey(week.upperBound.addingTimeInterval(-1))
        let rows = (try? context.fetch(FetchDescriptor<DayClose>())) ?? []
        return Set(rows.map(\.dayKey).filter { $0 >= lo && $0 <= hi }).count
    }
}
