//
//  BillsEngine.swift
//  finance · v7 引擎（P1-E3，契约 §5.3）
//
//  固定账单（27 / 28 / 35 / 38 / 49 / 50）与固定进账（27「固定进账」一组、42「工资 20 号 · 自动」）。
//  数据 = `RecurringTemplate`（v7 只用月度档）：
//  · `askFirst == false`（标「自动」）：到日子由 `runDue` 直接打小票 —— 日期 = 到期日那天（不是今天）、
//    `source = "bill"`、商户 = 账单名、店 = 模板的店；前进到下一期（29–31 在短月按月底，下个月回到原日号）。
//    进账模板（`entryKind == income`）同样自动打一张进账小票；来源是工资时顺带「发工资后自动存」（`IncomeEngine`）。
//  · `askFirst == true`（标「先问我」）：到日子不打，`dueNotes` 给街上那张纸条（49）；
//    `post(_:amount:)` = 50 屏「打这张」：小票记**今天**、`source = "bill"`（电力口径由 E2 按 source 排除）；
//    `skipThisPeriod` = 「这月没有 · 跳过」：写 `skippedPeriodKey`、前进到下一期。
//  · 加 / 改 / 停 / 再开 / 删全部记回执、可撤销（`UndoPlan` 交给 HistoryEngine），并 `post(.billsChanged)`；
//    新小票 `post(.receiptWritten)`，章由 E1 监听发（这里不碰 Award 表，只把处理器发出的章 id 收进回执）。
//
//  「到日子」的判据照简报：`isActive && nextDueDate <= now`（模板的到期时刻带时分；新加的账单到期时刻是 06:00）。
//  「算进电力」（28 屏开关，`RecurringTemplate.countsInPower`）：打出来的小票 `source = "bill-power"`，否则 `"bill"`
//  （E2 的电力只排除 `"bill"`）。
//  账单 ↔ 小票（R3，2026-11-09）：打出来的每一张都写 `Transaction.billID = 账单 id`；「打过 N 张」「上一张」「50 屏历史金额芯片」
//  都走 `postedReceipts` —— 先按 billID 认，没有 billID 的旧行（夹具、R3 之前打的）回落按商户名认；改名 / 改币种之前
//  `update` 先把按旧名字认得的旧行认领下来（写上 billID），所以改名不再让 N 归零。
//

import Foundation
import SwiftData

/// 「先问我」的账单到日子了：街上那张纸条（49）与「打这张」弹层（50）要的数。
struct DueNote: Identifiable, Hashable {
    /// 那条账单。
    let bill: RecurringTemplate
    /// 这一期的到期日（= 模板此刻的 `nextDueDate`）。
    let dueDate: Date
    /// 上回打的金额（正数）；从没打过 = 模板金额（FIXTURE §8-8：电费没种历史，「上回」= £62）。
    let lastAmount: Double
    /// 上回那张的日子（没打过为 nil）。
    let lastDate: Date?
    /// 再往前几回（≤ 3，正数，新 → 旧）——50 屏「£58 · 10 月 / £71 · 9 月」。
    let previousAmounts: [Double]
    /// 与 `previousAmounts` 一一对应的日子。
    let previousDates: [Date]
    /// 上回 + 往前几回的平均（最小单位上算，四舍五入到最小单位）——50 屏「平均 £64」。
    let average: Double

    var id: UUID { bill.id }
}

enum BillsEngine {

    /// 账单引擎不监听事件：到期补打由 `StreetMaintenance` 调 `runDue`（契约 §5.0 第二步）。
    static func install() {}

    /// 做不到的几件事。
    enum Refusal: Error, Equatable {
        /// 每月几号不在 1…31。
        case invalidDay
        /// 已经停着（停）/ 已经在跑（再开）。
        case alreadyStopped, alreadyRunning
        /// 同一来源、同一天已经有一条在跑的固定进账（再加一条 / 再开一条 / 改成那一天都会每月进两次、自动存两次）。
        /// 判据只用 `IncomeEngine.runningFixedIncome`（掌柜加固定进账、28 进账档、45 的「每月重复」共用的那一个）；
        /// 停掉的不算（新加的不拦停着的那条）。
        case duplicateFixedIncome
    }

    /// 一次 `runDue` 最多替一条账单补几期（坏数据防死循环；10 年的月度账单）。
    static let maxCatchUp = 120

    /// `runDue`（自动补打）正在跑：这段时间里发出的 `receiptWritten` 是后台自动打的固定账单（第五批 W16 · RULINGS H5-110 ⑨，`KeeperLastReceipt` 读）。
    /// 「先问我」由人按的 `post` 不设它。事件只在主线程同步投递（`StreetEvents.post`），`runDue` 的调用方（`StreetMaintenance`）也在主线程。
    nonisolated(unsafe) static private(set) var isAutoPosting = false

    // MARK: - 读

    /// 全部模板（含固定进账、含停掉的），按下一张的日子。
    static func all(context: ModelContext) -> [RecurringTemplate] {
        let descriptor = FetchDescriptor<RecurringTemplate>(sortBy: [SortDescriptor(\.nextDueDate)])
        return (try? context.fetch(descriptor)) ?? []
    }

    static func bill(id: UUID, context: ModelContext) -> RecurringTemplate? {
        var descriptor = FetchDescriptor<RecurringTemplate>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    /// 这条是固定进账（工资 20 号自动进）。
    static func isIncome(_ bill: RecurringTemplate) -> Bool {
        LedgerEntryKind(rawValue: bill.entryKind ?? "") == .income
    }

    /// 再开这一条停着的固定进账会撞上的那一条在跑的（同来源、同一天；判据只有 `IncomeEngine.runningFixedIncome`）。
    /// 不是固定进账、来源认不出、或者这一条本来就在跑 ⇒ nil。`resume`、28 改一条那页（「再开」变灰）、掌柜的「再开」小票共用这一个口。
    static func resumeClash(_ bill: RecurringTemplate, context: ModelContext) -> RecurringTemplate? {
        guard !bill.isActive, isIncome(bill), let source = IncomeSource(rawValue: bill.categoryName ?? "") else { return nil }
        return IncomeEngine.runningFixedIncome(source: source, day: bill.anchorDay, context: context)
    }

    /// 把这一条（在跑的固定进账）改到 `day` 号会撞上的那一条在跑的（同来源、同一天；判据只有 `IncomeEngine.runningFixedIncome`）。
    /// 日子没变、这一条停着、不是固定进账、来源认不出 ⇒ nil。`update(day:)` 的守卫、35 改日期弹层（「就 N 号」变灰）共用这一个口。
    static func dayClash(_ bill: RecurringTemplate, day: Int, context: ModelContext) -> RecurringTemplate? {
        guard day != bill.anchorDay, bill.isActive, isIncome(bill),
              let source = IncomeSource(rawValue: bill.categoryName ?? "") else { return nil }
        return IncomeEngine.runningFixedIncome(source: source, day: day, context: context)
    }

    /// 到日子了：在跑、且下一张的时刻已经到了。
    static func isDue(_ bill: RecurringTemplate, now: Date = StreetClock.now()) -> Bool {
        bill.isActive && bill.nextDueDate <= now
    }

    /// 27 屏的三组。
    struct Groups {
        /// 在跑的固定账单（支出），按下一张。
        var running: [RecurringTemplate]
        /// 停掉的固定账单（支出）。
        var stopped: [RecurringTemplate]
        /// 固定进账（在跑的与停掉的都在，按下一张）。
        var income: [RecurringTemplate]
    }

    static func groups(context: ModelContext) -> Groups {
        let rows = all(context: context)
        return Groups(running: rows.filter { !isIncome($0) && $0.isActive },
                      stopped: rows.filter { !isIncome($0) && !$0.isActive },
                      income: rows.filter(isIncome))
    }

    /// 27 屏黑块「每月 £1,278」：在跑的月度固定账单（不含固定进账）在这个币种的金额和。
    /// 「先问我」的也算（它们每月照样要缴）；停掉的不算。
    static func monthlyFixedTotal(currency: String, context: ModelContext) -> Double {
        let code = currency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let amounts = all(context: context).filter {
            $0.isActive
                && $0.period == RecurringTemplate.periodMonthly
                && LedgerEntryKind.normalized($0.entryKind) == nil
                && $0.currency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == code
        }.map(\.amount)
        return BankKit.sum(amounts, code)
    }

    /// 27 屏黑块那句「不算电力」的那一部分：在跑的月度支出模板里**没开**「算进电力」的金额和。
    static func monthlyFixedOutsidePower(currency: String, context: ModelContext) -> Double {
        let code = currency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let amounts = all(context: context).filter {
            $0.isActive && !$0.countsInPower
                && $0.period == RecurringTemplate.periodMonthly
                && LedgerEntryKind.normalized($0.entryKind) == nil
                && $0.currency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == code
        }.map(\.amount)
        return BankKit.sum(amounts, code)
    }

    /// 27 屏「下一张 12.06 · 房租」：最近要到的那一条在跑的固定账单（不含进账）。
    static func nextBill(context: ModelContext) -> RecurringTemplate? {
        all(context: context).first { !isIncome($0) && $0.isActive }
    }

    /// 这条账单打出过的小票，新 → 旧（同一天同一刻再按记账时刻、id 排，顺序不漂）。
    /// 认法（R3）：① `Transaction.billID == 账单 id` —— 改名、改币种之后照样认得；
    /// ② 没有 billID 的旧行（夹具、R3 之前打的）**回落按商户名**：见 `legacyPostedReceipts`。
    /// 带着别的账单 id 的小票一律不认（哪怕商户名一样）。账单删了再撤销回来是同一个 id，小票自然认回去。
    static func postedReceipts(for bill: RecurringTemplate, context: ModelContext) -> [Transaction] {
        let target: UUID? = bill.id
        let linked = (try? context.fetch(FetchDescriptor<Transaction>(predicate: #Predicate { $0.billID == target }))) ?? []
        return (linked + legacyPostedReceipts(for: bill, context: context)).sorted(by: newestFirst)
    }

    /// 回落：没有 billID、`source` 是 "bill" / "bill-power"、商户名（折叠键）/ 币种 / 进账与否都和账单**现在**的对得上的旧行。
    /// ⚠️ 只认现在的名字：改名之前由 `update` 把它们认领下来（写上 billID），否则改完名就对不上了。
    static func legacyPostedReceipts(for bill: RecurringTemplate, context: ModelContext) -> [Transaction] {
        let plain: String? = ReceiptSource.bill
        let power: String? = BankKit.billPowerSource
        let descriptor = FetchDescriptor<Transaction>(predicate: #Predicate { $0.source == plain || $0.source == power })
        let rows = (try? context.fetch(descriptor)) ?? []
        let key = BankKit.personKey(bill.merchant)
        let code = currencyKey(bill.currency)
        let income = isIncome(bill)
        return rows.filter {
            $0.billID == nil
                && BankKit.personKey($0.merchant) == key && $0.currencyCode == code && ($0.kind == .income) == income
        }
    }

    /// 新 → 旧：小票日子，再记账时刻，再 id。
    private static func newestFirst(_ a: Transaction, _ b: Transaction) -> Bool {
        if a.date != b.date { return a.date > b.date }
        if a.createdAt != b.createdAt { return a.createdAt > b.createdAt }
        return a.id.uuidString > b.id.uuidString
    }

    /// 币种的比较键（trim + 大写；`insertBankRow` 落库也是这个写法）。
    private static func currencyKey(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    /// 49 屏的纸条：每条「先问我」且到日子了的账单一张（几条同一天到 = 几张，按到期时刻排）。
    static func dueNotes(context: ModelContext, now: Date = StreetClock.now()) -> [DueNote] {
        all(context: context).filter { $0.askFirst && isDue($0, now: now) }.map { note(for: $0, context: context) }
    }

    /// 一条账单的纸条数据（不管到没到日子）。
    /// 金额历史只取账单**现在这个币种**的小票（上回 / 往前几回 / 平均都是同一个币种，不跨币种求平均）。
    static func note(for bill: RecurringTemplate, context: ModelContext) -> DueNote {
        let code = currencyKey(bill.currency)
        let history = postedReceipts(for: bill, context: context).filter { $0.currencyCode == code }
        let last = history.first.map { abs($0.amount) } ?? abs(bill.amount)
        let earlier = Array(history.dropFirst().prefix(2))   // 稿图 50 的芯片：上回 + 两个往月 + 平均，四枚（总控 11-09：原来 3 个往月会出五枚）
        let previous = earlier.map { abs($0.amount) }
        let all = [last] + previous
        let averageMinor = (all.reduce(0.0) { $0 + BankKit.minor($1, code) } / Double(all.count)).rounded()
        return DueNote(bill: bill, dueDate: bill.nextDueDate, lastAmount: last, lastDate: history.first?.date,
                       previousAmounts: previous, previousDates: earlier.map(\.date),
                       average: BankKit.fromMinor(averageMinor, code))
    }

    // MARK: - 到期：自动的补打

    /// 自动的补打：每条在跑、标「自动」、`nextDueDate <= now` 的账单，一期一张小票（日期 = 那一期的到期日），
    /// 一期一条回执（`postBill` / 进账是 `addIncome`，actor `.auto`），前进到下一期；错过几期补几期。
    /// 「这一期说过跳过」（`skippedPeriodKey` 等于那一期的账期键）只前进、不打。
    /// 先问我的不打（纸条由 `dueNotes` 现算）。App 自己的月费那一条不打、也不推它的日子（`SubscriptionLedger` 照实际扣款打）。
    /// 最后记 `StreetSettings.lastBillsRunAt = now`。
    /// 一条账单打不出来（坏数据 / 存不下去）不挡别的账单：记下第一个错接着跑下一条（它下次还会再试）；
    /// 一张都没打成又出了错才抛（多半是库打不开）。
    @discardableResult
    static func runDue(context: ModelContext, now: Date = StreetClock.now()) throws -> [ChangeRecord] {
        // 第五批 W16（RULINGS H5-110 ⑨）：这一段里发出去的 `receiptWritten` 是后台自动打的，掌柜不把它当「刚才那笔」（`KeeperLastReceipt`）。
        isAutoPosting = true
        defer { isAutoPosting = false }
        var records: [ChangeRecord] = []
        var touched = false
        var firstError: Error?
        // 第三轮 S1：App 自己的月费那一条（`SubscriptionLedger.billID`）不在这里打 —— 它的小票只照 Apple 实际扣的打（F8-37）。
        let external = SubscriptionLedger.billID
        for bill in all(context: context) where bill.isActive && !bill.askFirst && bill.id != external {
            var rounds = 0
            do {
                while bill.isActive, bill.nextDueDate <= now, rounds < maxCatchUp {
                    rounds += 1
                    let before = TemplateSnapshot(bill)
                    let due = bill.nextDueDate
                    let next = advance(bill, from: due)
                    guard next > due else { break }               // 推不动的坏数据：别死循环
                    touched = true
                    bill.nextDueDate = next
                    if let skipped = bill.skippedPeriodKey, skipped == BankKit.periodKey(for: due) {
                        do { try BankKit.saveOrRollback(context) } catch { before.apply(to: bill); throw error }
                        continue
                    }
                    records.append(try postPeriod(bill, before: before, amount: bill.amount, date: due,
                                                  actor: .auto, isAuto: true, context: context, now: now))
                }
            } catch {
                if firstError == nil { firstError = error }
            }
        }
        if touched { StreetEvents.post(.billsChanged, context: context) }
        if records.isEmpty, let firstError { throw firstError }
        StreetSettings.lastBillsRunAt = now
        return records
    }

    // MARK: - 先问我：打这张 / 跳过

    /// 50 屏「就 £68.40 · 打小票」：小票记**今天**（`now`）、金额用用户改过的（正数输入；进账模板自动取负）、
    /// `source = "bill"`（开了「算进电力」= "bill-power"）；前进到下一期；回执 `postBill`（进账模板是 `addIncome`），可撤销。
    @discardableResult
    static func post(_ bill: RecurringTemplate, amount: Double, context: ModelContext,
                     actor: ChangeActor = .me, now: Date = StreetClock.now()) throws -> ChangeRecord {
        guard amount.isFinite, amount != 0, abs(amount) < 1e12 else { throw LedgerIntentError.invalidAmount }
        let before = TemplateSnapshot(bill)
        let next = advance(bill, from: bill.nextDueDate)
        bill.nextDueDate = next > bill.nextDueDate ? next : bill.nextDueDate
        let record = try postPeriod(bill, before: before, amount: amount, date: now,
                                    actor: actor, isAuto: false, context: context, now: now)
        StreetEvents.post(.billsChanged, context: context)
        return record
    }

    /// 50 屏「这月没有 · 跳过」：`skippedPeriodKey` = 这一期的账期键，前进到下一期；一张小票都不打。
    @discardableResult
    static func skipThisPeriod(_ bill: RecurringTemplate, context: ModelContext,
                               actor: ChangeActor = .me, now: Date = StreetClock.now()) throws -> ChangeRecord {
        let before = TemplateSnapshot(bill)
        let due = bill.nextDueDate
        bill.skippedPeriodKey = BankKit.periodKey(for: due)
        bill.nextDueDate = advance(bill, from: due)
        let month = monthLabel(due)
        do {
            return try BankKit.commitPlain(kind: .skipBill, actor: actor,
                                           title: (zh: "跳过 \(bill.merchant) · \(month.zh)",
                                                   en: "Skipped \(bill.merchant) · \(month.en)"),
                                           detail: (zh: "这月没有 · 下一张 \(dayText(bill.nextDueDate))",
                                                    en: "None this month · next \(dayText(bill.nextDueDate))"),
                                           undo: [.patchTemplate(before: before)], entityIDs: [bill.id],
                                           after: [.billsChanged], context: context)
        } catch {
            before.apply(to: bill)
            throw error
        }
    }

    // MARK: - 加 / 改 / 停 / 再开 / 删

    /// 加一条（27 右上 ＋ / 底部「加一条」）。第一张 = 从明天起第一个「每月 `day` 号」的 06:00
    /// （今天正好是那天也排到下个月：新加一条不当场自动打）。`income` 非 nil = 固定进账（金额存负数，店 = 来源键）。
    /// `countsInPower` = 28 屏「算进电力」（默认不算）。
    @discardableResult
    static func add(name: String, amount: Double, currency: String = StreetSettings.homeCurrency,
                    day: Int, shop: String?, note: String? = nil, askFirst: Bool = false,
                    countsInPower: Bool = false, income: IncomeSource? = nil, context: ModelContext,
                    actor: ChangeActor = .me, now: Date = StreetClock.now()) throws -> ChangeRecord {
        let bill = try makeTemplate(name: name, amount: amount, currency: currency, day: day, shop: shop,
                                    note: note, askFirst: askFirst, countsInPower: countsInPower, income: income,
                                    firstDue: BankKit.firstDue(day: day, after: now), context: context)
        let money = BankKit.money(bill.amount, bill.currency)
        let title = income == nil
            ? (zh: "加了固定账单 \(bill.merchant) \(money) · \(day) 号",
               en: "Added fixed bill \(bill.merchant) \(money) · \(BankKit.ordinal(day))")
            : (zh: "加了固定进账 \(bill.merchant) +\(money) · \(day) 号",
               en: "Added fixed income \(bill.merchant) +\(money) · \(BankKit.ordinal(day))")
        do {
            return try BankKit.commitPlain(kind: .addBill, actor: actor, title: title,
                                           detail: (zh: "下一张 \(dayText(bill.nextDueDate))",
                                                    en: "next \(dayText(bill.nextDueDate))"),
                                           undo: [.deleteTemplate(id: bill.id)], entityIDs: [bill.id],
                                           after: [.billsChanged], context: context)
        } catch {
            if bill.modelContext != nil { context.delete(bill) }
            throw error
        }
    }

    /// 改一条（28）。参数为 nil = 那一格不动；`note: ""` = 清掉备注。
    /// 改日期（35）**下个月生效**：`anchorDay` 换成新日子；下一张若已经排在以后的月份（这个月那张打过了），
    /// 就在那个月里换成新日子；下一张还在这个月（或已过期没打），这一张照旧，从下一期起按新日子（`advanceDueDate` 读新锚日）。
    /// 这样既不会一个月打两张，也不会漏掉这个月那张。
    @discardableResult
    static func update(_ bill: RecurringTemplate, name: String? = nil, amount: Double? = nil,
                       currency: String? = nil, day: Int? = nil, shop: String? = nil, note: String? = nil,
                       askFirst: Bool? = nil, countsInPower: Bool? = nil, context: ModelContext,
                       actor: ChangeActor = .me, now: Date = StreetClock.now()) throws -> ChangeRecord {
        if let name, name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { throw LedgerIntentError.emptyInput }
        if let amount, !(amount.isFinite && amount != 0 && abs(amount) < 1e12) { throw LedgerIntentError.invalidAmount }
        if let day, !(1...31).contains(day) { throw Refusal.invalidDay }
        if let currency, currency.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw LedgerIntentError.emptyInput
        }
        // 把一条在跑的固定进账改到「同来源、同一天已经有一条在跑的」那天 ⇒ 每月进两次：在改任何东西之前拦下（判据 `dayClash`）。
        // 停着的那条改日子不拦（再开的时候 `resume` 会再查）。
        if let day, dayClash(bill, day: day, context: context) != nil { throw Refusal.duplicateFixedIncome }
        let before = TemplateSnapshot(bill)
        var changed: [(zh: String, en: String)] = []
        // R3：改名 / 改币种之前，把按旧名字（旧币种）回落认得的旧行认领下来（写上 billID）——
        // 改完它们照样算这条账单打的，「打过 N 张」「上一张」不归零。认领不进撤销载荷：billID 是事实（这张就是它打的），
        // 撤销改名后名字回来、这几张照样按 billID 认得，屏上的数一样。
        let renames = name.map { BankKit.personKey($0) != BankKit.personKey(bill.merchant) } ?? false
        let recurrencies = currency.map { currencyKey($0) != currencyKey(bill.currency) } ?? false
        let adopted = renames || recurrencies ? legacyPostedReceipts(for: bill, context: context) : []
        for tx in adopted { tx.billID = bill.id }
        if let name {
            bill.merchant = name.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let amount {
            bill.amount = isIncome(bill) ? -abs(amount) : abs(amount)
            changed.append((zh: "金额 \(BankKit.money(bill.amount, bill.currency))",
                            en: "amount \(BankKit.money(bill.amount, bill.currency))"))
        }
        if let currency {
            bill.currency = currency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        }
        if let shop, !isIncome(bill) {
            bill.categoryName = shop.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? nil : TransactionManager(context: context).bankShopName(shop, merchant: bill.merchant)
        }
        if let note { bill.note = TransactionManager.normalizedNote(note) }
        if let askFirst { bill.askFirst = askFirst }
        if let countsInPower, countsInPower != bill.countsInPower {
            bill.countsInPower = countsInPower
            changed.append(countsInPower ? (zh: "算进电力", en: "counts in power") : (zh: "不算电力", en: "outside power"))
        }
        if let day, day != bill.anchorDay {
            applyNewDay(bill, day: day, now: now)
            changed.append((zh: "每月 \(day) 号 · 下一张 \(dayText(bill.nextDueDate))",
                            en: "monthly on the \(BankKit.ordinal(day)) · next \(dayText(bill.nextDueDate))"))
        }
        do {
            return try BankKit.commitPlain(kind: .editBill, actor: actor,
                                           title: (zh: "改了固定账单 \(bill.merchant)", en: "Edited fixed bill \(bill.merchant)"),
                                           detail: changed.isEmpty ? nil
                                               : (zh: changed.map(\.zh).joined(separator: " · "),
                                                  en: changed.map(\.en).joined(separator: " · ")),
                                           undo: [.patchTemplate(before: before)], entityIDs: [bill.id],
                                           after: [.billsChanged], context: context)
        } catch {
            before.apply(to: bill)
            for tx in adopted where tx.modelContext != nil { tx.billID = nil }
            throw error
        }
    }

    /// 停掉（28「停掉」）：不再自动打、也不再问；已打的小票一张不动；留在「停掉的」里随时再开。
    @discardableResult
    static func stop(_ bill: RecurringTemplate, context: ModelContext,
                     actor: ChangeActor = .me, now: Date = StreetClock.now()) throws -> ChangeRecord {
        guard bill.isActive else { throw Refusal.alreadyStopped }
        let before = TemplateSnapshot(bill)
        bill.isActive = false
        do {
            return try BankKit.commitPlain(kind: .stopBill, actor: actor,
                                           title: (zh: "停掉 \(bill.merchant)", en: "Paused \(bill.merchant)"),
                                           detail: (zh: "已打的小票一张不动", en: "Receipts already printed stay"),
                                           undo: [.patchTemplate(before: before)], entityIDs: [bill.id],
                                           after: [.billsChanged], context: context)
        } catch {
            before.apply(to: bill)
            throw error
        }
    }

    /// 再开：停着那几期不补（1.0 `nextFutureDueDate` 的口径：从明天起的第一期）。
    @discardableResult
    static func resume(_ bill: RecurringTemplate, context: ModelContext,
                       actor: ChangeActor = .me, now: Date = StreetClock.now()) throws -> ChangeRecord {
        guard !bill.isActive else { throw Refusal.alreadyRunning }
        // 停着期间同来源、同一天又加了一条在跑的 ⇒ 再开就是两条都在跑：在改任何东西之前拦下。
        if resumeClash(bill, context: context) != nil { throw Refusal.duplicateFixedIncome }
        let before = TemplateSnapshot(bill)
        let next = try TransactionManager.nextFutureDueDate(bill.nextDueDate, period: bill.period,
                                                            anchorDay: bill.anchorDay, asOf: now,
                                                            calendar: StreetClock.calendar)
        bill.isActive = true
        bill.nextDueDate = next
        do {
            return try BankKit.commitPlain(kind: .resumeBill, actor: actor,
                                           title: (zh: "再开 \(bill.merchant)", en: "Resumed \(bill.merchant)"),
                                           detail: (zh: "下一张 \(dayText(next))", en: "next \(dayText(next))"),
                                           undo: [.patchTemplate(before: before)], entityIDs: [bill.id],
                                           after: [.billsChanged], context: context)
        } catch {
            before.apply(to: bill)
            throw error
        }
    }

    /// 删一条（38）：删的是日程，**已打的小票不删**；能撤销（`.restoreTemplate`）。
    @discardableResult
    static func delete(_ bill: RecurringTemplate, context: ModelContext,
                       actor: ChangeActor = .me) throws -> ChangeRecord {
        let snapshot = TemplateSnapshot(bill)
        let posted = postedReceipts(for: bill, context: context).count
        context.delete(bill)
        return try BankKit.commitPlain(kind: .deleteBill, actor: actor,
                                       title: (zh: "删了固定账单 \(snapshot.merchant)",
                                               en: "Deleted fixed bill \(snapshot.merchant)"),
                                       detail: (zh: "已打的小票 \(posted) 张留着", en: "\(posted) printed receipts stay"),
                                       undo: [.restoreTemplate(snapshot)], entityIDs: [snapshot.id],
                                       after: [.billsChanged], context: context)
    }

    // MARK: - 内部

    /// 建一条月度模板（插入、不 save）。给 `add` 与 `IncomeEngine.add(repeatMonthly:)` 共用。
    static func makeTemplate(name: String, amount: Double, currency: String, day: Int, shop: String?,
                             note: String?, askFirst: Bool, countsInPower: Bool = false, income: IncomeSource?,
                             firstDue: Date, context: ModelContext) throws -> RecurringTemplate {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { throw LedgerIntentError.emptyInput }
        guard amount.isFinite, amount != 0, abs(amount) < 1e12 else { throw LedgerIntentError.invalidAmount }
        guard (1...31).contains(day) else { throw Refusal.invalidDay }
        let code = currency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !code.isEmpty else { throw LedgerIntentError.emptyInput }
        // 同一来源、同一天已经有一条在跑的固定进账 ⇒ 不再建（每月进两次）。`add(income:)` 与 `IncomeEngine.add(repeatMonthly:)` 都走这里。
        if let income, IncomeEngine.runningFixedIncome(source: income, day: day, context: context) != nil {
            throw Refusal.duplicateFixedIncome
        }
        let category: String?
        if let income {
            category = income.rawValue
        } else if let shop, !shop.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            category = TransactionManager(context: context).bankShopName(shop, merchant: cleanName)
        } else {
            category = nil
        }
        let template = RecurringTemplate(merchant: cleanName,
                                         amount: income == nil ? abs(amount) : -abs(amount),
                                         currency: code,
                                         categoryName: category,
                                         period: RecurringTemplate.periodMonthly,
                                         nextDueDate: firstDue,
                                         isActive: true,
                                         anchorDay: day,
                                         entryKind: income == nil ? nil : LedgerEntryKind.income.rawValue,
                                         askFirst: askFirst,
                                         note: TransactionManager.normalizedNote(note))
        template.countsInPower = countsInPower
        context.insert(template)
        return template
    }

    /// 打一期（自动补打与「打这张」共用）：插一张小票（`billID` = 这条账单）、记 `lastPostedAt`，进账且来源是工资时顺带自动存，最后收尾记回执。
    /// 调用方已经把 `nextDueDate` 推到下一期；`before` 是推之前的样子（撤销载荷 + 失败时复原）。
    private static func postPeriod(_ bill: RecurringTemplate, before: TemplateSnapshot, amount: Double,
                                   date: Date, actor: ChangeActor, isAuto: Bool,
                                   context: ModelContext, now: Date) throws -> ChangeRecord {
        let manager = TransactionManager(context: context)
        let income = isIncome(bill)
        let signed = income ? -abs(amount) : (bill.amount < 0 ? -abs(amount) : abs(amount))
        var inserted: [Transaction] = []
        var undo: [UndoOp] = []
        var payday = IncomeEngine.PaydayResult()
        let receipt: Transaction
        // 规则「用过 N 次」：这张账单没给店名、店是商家规则定的 ⇒ 打成功之后那条规则用过一次（见下面 commit 之后）。
        var placedBy: CategoryRule?
        do {
            let category: String
            if income {
                category = bill.categoryName.flatMap { IncomeSource(rawValue: $0)?.rawValue } ?? IncomeSource.otherIncome.rawValue
            } else {
                let placed = manager.bankShop(bill.categoryName, merchant: bill.merchant)
                category = placed.name
                placedBy = placed.rule
            }
            let kind: LedgerEntryKind? = income ? .income : LedgerEntryKind(rawValue: bill.entryKind ?? "")
            // 只有店里的小票（普通 / 报销）才算规则管到的；别的档位（充值、存入等）商家那一格不是店里的商家。
            if kind != nil, kind != .reimbursable { placedBy = nil }
            receipt = try manager.insertBankRow(.init(amount: signed, currency: bill.currency, merchant: bill.merchant,
                                                      date: date, category: category, entryKind: kind,
                                                      source: bill.countsInPower ? BankKit.billPowerSource
                                                                                 : ReceiptSource.bill,
                                                      billID: bill.id), now: now)
            inserted.append(receipt)
            bill.lastPostedAt = now
            undo = [.deleteTransaction(id: receipt.id), .patchTemplate(before: before)]
            if income, receipt.category == IncomeSource.salary.rawValue {
                payday = try IncomeEngine.applyPayday(receipt, context: context, now: now)
                inserted.append(contentsOf: payday.rows)
                undo.append(contentsOf: payday.undo)
            }
        } catch {
            for tx in inserted { context.delete(tx) }
            payday.restore()
            before.apply(to: bill)
            throw error
        }

        let money = BankKit.money(signed, receipt.currencyCode)
        let title: (zh: String, en: String)
        let detail: (zh: String, en: String)
        if income {
            let source = IncomeSource(rawValue: receipt.category) ?? .otherIncome
            let saved = payday.savedText(receipt.currencyCode)
            title = (zh: "\(source.zh) +\(money)" + (saved.map { " · 存 \($0)" } ?? ""),
                     en: "\(source.en) +\(money)" + (saved.map { " · saved \($0)" } ?? ""))
            let goals = payday.goalNames
            detail = (zh: "钱庄 · 固定进账" + (goals.isEmpty ? "" : " · 自动存到\(goals.joined(separator: "、"))"),
                      en: "Bank · fixed income" + (goals.isEmpty ? "" : " · auto-saved to \(goals.joined(separator: ", "))"))
        } else {
            let shop = BankKit.shopLabel(receipt.category)
            title = isAuto
                ? (zh: "自动打了 \(bill.merchant) \(money)", en: "Auto: \(bill.merchant) \(money)")
                : (zh: "打了 \(bill.merchant) \(money)", en: "Printed \(bill.merchant) \(money)")
            detail = isAuto
                ? (zh: "\(shop.zh) · 固定账单 · 每月 \(bill.anchorDay) 号",
                   en: "\(shop.en) · fixed bill · monthly on the \(BankKit.ordinal(bill.anchorDay))")
                : (zh: "\(shop.zh) · 固定账单 · 先问我 · 记在今天",
                   en: "\(shop.en) · fixed bill · ask me · dated today")
        }
        do {
            let record = try BankKit.commit(kind: income ? .addIncome : .postBill, actor: actor, title: title, detail: detail,
                                            written: inserted, undo: undo, entityIDs: [bill.id], context: context)
            // 打成功了才算（⛔ 别挪到 commit 前面：回执记失败会把小票删掉，那时不该留下一次计数）。撤销不减（见 `bumpRuleHit`）。
            if let placedBy { manager.countRuleUse(placedBy) }
            return record
        } catch {
            payday.restore()
            before.apply(to: bill)
            throw error
        }
    }

    /// 前进一期（月度按锚日；周 / 年档走 1.0 原样，v7 不产生）。
    static func advance(_ bill: RecurringTemplate, from date: Date) -> Date {
        TransactionManager.advanceDueDate(date, period: bill.period, anchorDay: bill.anchorDay,
                                          calendar: StreetClock.calendar)
    }

    /// 改日期的落点（见 `update` 的文档）。
    static func applyNewDay(_ bill: RecurringTemplate, day: Int, now: Date) {
        let calendar = StreetClock.calendar
        bill.anchorDay = day
        guard let thisMonth = calendar.dateInterval(of: .month, for: now),
              bill.nextDueDate >= thisMonth.end else { return }
        bill.nextDueDate = redate(bill.nextDueDate, toDay: day)
    }

    /// 同一个月、同一时刻，换成「每月 `day` 号」那天（短月钳到月底）。加整数天，时分秒原样（同 1.0 `applyAnchorDay`）。
    static func redate(_ date: Date, toDay day: Int) -> Date {
        let calendar = StreetClock.calendar
        let span = calendar.range(of: .day, in: .month, for: date)?.count ?? 28
        let target = min(max(day, 1), span)
        let current = calendar.component(.day, from: date)
        return calendar.date(byAdding: .day, value: target - current, to: date) ?? date
    }

    /// 回执里的日子："12.06"。
    static func dayText(_ d: Date) -> String {
        let parts = StreetClock.calendar.dateComponents([.month, .day], from: d)
        return String(format: "%02d.%02d", parts.month ?? 0, parts.day ?? 0)
    }

    /// 回执里的月份：「11 月」/ "Nov"。
    static func monthLabel(_ d: Date) -> (zh: String, en: String) {
        let month = StreetClock.calendar.component(.month, from: d)
        let symbols = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        return (zh: "\(month) 月", en: symbols[max(0, min(11, month - 1))])
    }
}
