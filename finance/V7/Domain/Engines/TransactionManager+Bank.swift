//
//  TransactionManager+Bank.swift
//  finance · v7 引擎（P1-E3：固定账单 · 进账 · 金库 · 欠条）
//
//  两样东西：
//  ① `TransactionManager.insertBankRow`：钱庄与固定账单写小票的唯一入口（扩 TransactionManager，不绕它）；
//  ② `BankKit`：E3 四个引擎共用的小工具 —— 账期、金额文字、「发事件 → 收章 → 记回执」的收尾。
//
//  为什么不直接用 1.0 的 `save(...)` / `logDueTemplate(...)`（读过再决定的，理由写全）：
//  · `save` 第 2 步 `ensureCategoryExists` 会给 `category` 建一行店 —— 钱庄的行 category 是 "Bank"、
//    进账行是来源键（salary / transfer …），走 `save` 街上就会多出「Bank」「salary」两家店（DATA-NOTES ⑥-8：钱庄不建店行）；
//  · `save` 收不了 v7 的 `source` / `vaultGoalID` / `isOnline`，`createdAt` 用的是 `Date()` 而不是 `StreetClock.now()`
//    （「补记」的判据 `isLateEntry` 读 createdAt，钉死时钟的夹具 / 单测里会判错）；
//  · `save` 每次自己 `context.save()`：账单「打一张 + 前进下期」、AA「我那份 + N 张欠条」要和回执同生共死，
//    这里只 insert，最后由 `HistoryEngine.record` 一次落库（record 失败整趟 rollback）。
//  · `logDueTemplate` 走 `save`（同上三条），且 1.0 的 60 秒幂等守卫 / `RecurringConfirmSignal` 是 1.0 跳月闸的语义，v7 用不上；
//    推进期次照用它的 `advanceDueDate` / `nextFutureDueDate` / `anchorDay(of:keeping:)`（日历换成 `StreetClock.calendar`）。
//  校验与归一逐条照 `save`：金额有限 / 非 0 / < 1e12；币种 trim + 大写、空串退主币种；备注 trim、空串折 nil（`normalizedNote`）；
//  标签格走 `LedgerEntryKind.normalized`。降级容器拒写（同 1.0 写入口）。
//

import Foundation
import SwiftData

extension TransactionManager {

    /// 一行钱庄 / 账单小票的全部字段（v7 口径）。
    struct BankRow {
        /// 正 = 花出去 / 借出去 / 存进金库；负 = 钱进来（进账、收回、取出、借入）。
        var amount: Double
        var currency: String
        /// 进账 = 谁给的；欠条 = 对方名字；金库 = 目标名；店里的小票 = 商家。
        var merchant: String
        var date: Date
        /// 店里的小票 = 店的规范名；借还 / 金库 = "Bank"；进账 = `IncomeSource` 键。
        var category: String
        var note: String? = nil
        var entryKind: LedgerEntryKind? = nil
        var settledAt: Date? = nil
        var splitTag: String? = nil
        var taxTag: String? = nil
        var splitSourceID: UUID? = nil
        var vaultGoalID: UUID? = nil
        var source: String = ReceiptSource.manual
        var isOnline: Bool = false
        var latitude: Double? = nil
        var longitude: Double? = nil
        var locationName: String? = nil
        /// 固定账单打出来的小票：那条账单的 id（R3；只有 `BillsEngine` 打小票时给）。
        var billID: UUID? = nil
    }

    /// 插一行小票（⚠️ **不 save**：调用方改完别的东西后交给 `HistoryEngine.record` 一次落库）。
    /// `createdAt = now`（默认 `StreetClock.now()`）。⛔ 不建店行、不查商户规则、不学规则。
    @discardableResult
    func insertBankRow(_ row: BankRow, now: Date = StreetClock.now()) throws -> Transaction {
        guard !SharedModelContainer.shared.isDegraded else { throw LedgerIntentError.databaseUnavailable }
        guard row.amount.isFinite, row.amount != 0, abs(row.amount) < 1e12 else {
            throw LedgerIntentError.invalidAmount
        }
        let merchant = row.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !merchant.isEmpty else { throw LedgerIntentError.emptyInput }
        let trimmedCurrency = row.currency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let currency = trimmedCurrency.isEmpty ? StreetSettings.homeCurrency : trimmedCurrency
        let trimmedCategory = row.category.trimmingCharacters(in: .whitespacesAndNewlines)
        let tx = Transaction(amount: row.amount,
                             currencyCode: currency,
                             merchant: merchant,
                             date: row.date,
                             category: trimmedCategory.isEmpty ? DefaultShops.fallbackCanonicalName : trimmedCategory,
                             latitude: row.latitude,
                             longitude: row.longitude,
                             locationName: row.locationName,
                             createdAt: now,
                             note: Self.normalizedNote(row.note),
                             entryKind: row.entryKind?.rawValue,
                             settledAt: row.settledAt,
                             splitTag: LedgerEntryKind.normalized(row.splitTag),
                             taxTag: LedgerEntryKind.normalized(row.taxTag),
                             splitSourceID: row.splitSourceID,
                             isOnline: row.isOnline,
                             vaultGoalID: row.vaultGoalID,
                             source: row.source,
                             billID: row.billID)
        context.insert(tx)
        return tx
    }

    /// 店里的小票该落哪家店：模板 / 输入给了店名就按 `ShopNaming.resolve` 取库里那一行的拼写（找不到原样留着）；
    /// 没给就按商户规则猜（`suggestCategory`），再没有落「其他」。
    func bankShopName(_ raw: String?, merchant: String) -> String {
        bankShop(raw, merchant: merchant).name
    }

    /// `bankShopName` 加一句「这家店是不是规则给的」：没给店名、由商家规则（`openShopRule`，指向开着的店）定了店 ⇒ `rule` 是那一条
    /// （打小票那一刻该算它用过一次，`BillsEngine.postPeriod`）；给了店名 / 规则没命中 / 落「其他」⇒ `rule == nil`。纯读，不数。
    func bankShop(_ raw: String?, merchant: String) -> (name: String, rule: CategoryRule?) {
        if let raw, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return (ShopNaming.resolve(raw, context: context)?.name
                    ?? raw.trimmingCharacters(in: .whitespacesAndNewlines), nil)
        }
        let rule = openShopRule(for: merchant)
        let guess = rule?.category ?? "Uncategorized"
        guard Self.isMeaningfulCategory(guess) else { return (DefaultShops.fallbackCanonicalName, nil) }
        return (ShopNaming.resolve(guess, context: context)?.name ?? guess, rule)
    }
}

// MARK: - BankKit：E3 四个引擎共用的小工具

enum BankKit {

    /// 报销差额回店那张小票的来源（契约 §5.1 StampEngine 的例外：不发章）。
    /// ⚠️ 不加进 `ReceiptSource`（那是 C1 的文件；E1 判的是字面量 "settlement-adjust"）。
    static let settlementAdjust = "settlement-adjust"

    /// 「算进电力」的固定账单打出来的小票来源（总控 11-09 拍板）：E2 的电力只排除 `source == "bill"`，这一种算进电力。
    /// ⚠️ 同样不加进 `ReceiptSource`（C1 的文件）。
    static let billPowerSource = "bill-power"

    /// 固定账单打出来的小票（两种来源都算）。
    static func isBillSource(_ source: String?) -> Bool {
        source == ReceiptSource.bill || source == billPowerSource
    }

    /// 新建账单 / 进账模板的到期时刻（本地 06:00）：自动打的小票印这个时间。
    static let billHour = 6

    // MARK: 账期（口径同契约 §5.1 `PeriodEngine.range / key`；私有实现，不调 E1 的类型）

    /// `d` 所在账期：结账日 1 = 自然月；2…31 = 每月那一天起（29–31 在短月按月底）。右端开区间。
    static func periodRange(containing d: Date,
                            billingDay: Int = StreetSettings.billingDay,
                            calendar: Calendar = StreetClock.calendar) -> Range<Date> {
        let day = (1...31).contains(billingDay) ? billingDay : 1
        guard let month = calendar.dateInterval(of: .month, for: d) else {
            let start = calendar.startOfDay(for: d)
            return start..<(calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400))
        }
        guard day > 1 else { return month.start..<month.end }
        let anchorThis = anchor(inMonthStartingAt: month.start, day: day, calendar: calendar)
        if d >= anchorThis {
            let nextStart = calendar.dateInterval(of: .month, for: month.end)?.start ?? month.end
            return anchorThis..<anchor(inMonthStartingAt: nextStart, day: day, calendar: calendar)
        }
        let previousStart = calendar.dateInterval(of: .month, for: month.start.addingTimeInterval(-1))?.start
            ?? month.start
        return anchor(inMonthStartingAt: previousStart, day: day, calendar: calendar)..<anchorThis
    }

    /// 账期键：自然月 "2026-10"；其他 = 期首日 "2026-10-20"。
    static func periodKey(for d: Date,
                          billingDay: Int = StreetSettings.billingDay,
                          calendar: Calendar = StreetClock.calendar) -> String {
        let start = periodRange(containing: d, billingDay: billingDay, calendar: calendar).lowerBound
        let day = (1...31).contains(billingDay) ? billingDay : 1
        if day == 1 {
            let parts = calendar.dateComponents([.year, .month], from: start)
            return String(format: "%04d-%02d", parts.year ?? 0, parts.month ?? 0)
        }
        return StreetClock.dayKey(start)
    }

    /// 某个自然月里第 `day` 天（短月钳到月底）的第一时刻。
    private static func anchor(inMonthStartingAt monthStart: Date, day: Int, calendar: Calendar) -> Date {
        let span = calendar.range(of: .day, in: .month, for: monthStart)?.count ?? 28
        let target = min(day, span)
        let shifted = calendar.date(byAdding: .day, value: target - 1, to: monthStart) ?? monthStart
        return calendar.startOfDay(for: shifted)
    }

    // MARK: 账单的日子

    /// 按锚日前进一个月（1.0 `advanceDueDate` 的月档，日历换成 `StreetClock.calendar`）：29–31 在短月按月底、下个月回到原日号。
    static func nextMonthly(after date: Date, anchorDay: Int) -> Date {
        TransactionManager.advanceDueDate(date, period: RecurringTemplate.periodMonthly,
                                          anchorDay: anchorDay, calendar: StreetClock.calendar)
    }

    /// 某个月里「每月 `day` 号」那一天的 `hour:00`（`day` 超过当月天数 → 月底）。
    static func occurrence(inMonthOf d: Date, day: Int, hour: Int = billHour,
                           calendar: Calendar = StreetClock.calendar) -> Date {
        let month = calendar.dateInterval(of: .month, for: d)?.start ?? calendar.startOfDay(for: d)
        let start = anchor(inMonthStartingAt: month, day: max(1, min(day, 31)), calendar: calendar)
        // 按墙上时间设到 hour:00（夏令时切换那天「零点 + 6 小时」不是 06:00）。
        return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: start) ?? start
    }

    /// 「每月 `day` 号」从明天起的第一次（今天正好是那天也排到下个月 —— 新加一条不当场自动打）。
    static func firstDue(day: Int, after now: Date, hour: Int = billHour) -> Date {
        let calendar = StreetClock.calendar
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        var candidate = occurrence(inMonthOf: now, day: day, hour: hour)
        var guardCount = 0
        while candidate < tomorrow && guardCount < 3 {
            candidate = nextMonthly(after: candidate, anchorDay: day)
            guardCount += 1
        }
        return candidate
    }

    // MARK: 金额

    /// 两个数在这个币种的最小单位上相等。
    static func minor(_ value: Double, _ code: String) -> Double {
        MoneyRounding.toMinorUnits(value, code: code)
    }

    static func fromMinor(_ count: Double, _ code: String) -> Double {
        MoneyRounding.fromMinorUnits(count, code: code)
    }

    /// 一串金额在最小单位上求和（不出浮点尾巴）。⚠️ 调用方保证同一币种。
    static func sum(_ values: [Double], _ code: String) -> Double {
        fromMinor(values.reduce(0) { $0 + minor($1, code) }, code)
    }

    /// 回执标题里的金额（绝对值）："£1,200.00"。走 v7 唯一的金额写法 `STMoney`，不跟设备地区
    /// （FX-F · SD1：原来转调 1.0 的 `MoneyFormatter`，en_PT 的模拟器上回执标题印成「£35,00」，SMOKE2-NOTES §6）。
    static func money(_ value: Double, _ code: String) -> String {
        STMoney.exact(abs(value), code)
    }

    /// 英文序数：6th / 21st / 22nd / 23rd / 11th。
    static func ordinal(_ n: Int) -> String {
        let suffix: String
        switch n % 100 {
        case 11, 12, 13: suffix = "th"
        default:
            switch n % 10 {
            case 1: suffix = "st"
            case 2: suffix = "nd"
            case 3: suffix = "rd"
            default: suffix = "th"
            }
        }
        return "\(n)\(suffix)"
    }

    /// 店名两种语言（回执详情用）：中文「出行铺」，英文 "Travel"。
    static func shopLabel(_ canonical: String) -> (zh: String, en: String) {
        (zh: ShopNaming.displayName(canonical: canonical, lang: "zh-Hans") + "铺",
         en: ShopNaming.displayName(canonical: canonical, lang: "en"))
    }

    /// 人名 / 商户名的比较键（trim、小写、连续空白折一个、弯撇号折直）。
    static func personKey(_ raw: String) -> String { ShopNaming.foldKey(raw) }

    // MARK: 收尾：发事件 → 收章 → 记回执

    /// 一次改动的收尾（四个引擎同一个姿势）：
    /// ① 对新写的小票 `post(.receiptWritten)`、改过的 `post(.receiptPatched)`、删掉的 `post(.receiptDeleted)`——
    ///    章由 E1 的 StampEngine 在处理器里发（契约 §1.5：引擎之间只靠事件耦合）；
    /// ② 处理器刚发出的章（`Award.sourceID` = 新小票）收进回执的 `awardIDs` 与撤销载荷 `.revokeAwards`；
    ///    删小票时处理器收回的章进 `.restoreAwards`（撤销时一起回来）；
    /// ③ `HistoryEngine.record` 一次落库（连同调用方此前的全部改动；失败整趟 rollback）；
    /// ④ 落库之后再发 `after` 里的事件（`.billsChanged` 这类不带模型对象的）。
    /// ⚠️ 事件只在主线程投递（`StreetEvents` 文件头）：后台调用时章发不出来，回执里也就没有章 id ——
    ///    后台维护（StreetMaintenance）回主线程后按 `entityIDs` 补发 `receiptWritten`（写进 E3-NOTES）。
    /// ⚠️ 降级（账本库没打开）时第一行就过 `LedgerWriteGate`：事件处理器（StampEngine 等）会自己 save，
    ///    闸不能等到最后的 `HistoryEngine.record` 才拦 —— 那时章已经存进内存库了。
    @discardableResult
    static func commit(kind: ChangeKind,
                       actor: ChangeActor,
                       title: (zh: String, en: String),
                       detail: (zh: String, en: String)? = nil,
                       written: [Transaction] = [],
                       patched: [Transaction] = [],
                       deleted: [UUID] = [],
                       undo: [UndoOp],
                       entityIDs extra: [UUID] = [],
                       after: [StreetEvent] = [],
                       context: ModelContext) throws -> ChangeRecord {
        try LedgerWriteGate.ensureWritable(context)
        let activeBeforeDelete = activeAwards(for: deleted, context: context)
        let activeBeforePatch = Set(activeAwards(for: patched.map(\.id), context: context).map(\.id))
        for tx in written { StreetEvents.post(.receiptWritten(tx), context: context) }
        for tx in patched { StreetEvents.post(.receiptPatched(tx), context: context) }
        for id in deleted { StreetEvents.post(.receiptDeleted(id: id), context: context) }

        // 新小票上的章 + 改过的小票这一下新得的章（E1 在 receiptPatched 里会补「写了一句」那一枚）。
        let issued = activeAwards(for: written.map(\.id), context: context).map(\.id)
            + activeAwards(for: patched.map(\.id), context: context).map(\.id).filter { !activeBeforePatch.contains($0) }
        let revokedByDelete = activeBeforeDelete.filter { $0.revokedAt != nil }.map(\.id)
        var ops = undo
        if !revokedByDelete.isEmpty { ops.append(.restoreAwards(revokedByDelete)) }
        if !issued.isEmpty { ops.append(.revokeAwards(issued)) }

        var ids: [UUID] = []
        for id in written.map(\.id) + patched.map(\.id) + deleted + extra where !ids.contains(id) { ids.append(id) }
        let record = try HistoryEngine.record(kind: kind, actor: actor, title: title, detail: detail,
                                              undo: UndoPlan(ops: ops), entityIDs: ids, awardIDs: issued,
                                              context: context)
        for event in after { StreetEvents.post(event, context: context) }
        return record
    }

    /// 只改了库、没有小票进出（模板、目标）时的收尾：直接记回执，落库后发 `after`。
    @discardableResult
    static func commitPlain(kind: ChangeKind,
                            actor: ChangeActor,
                            title: (zh: String, en: String),
                            detail: (zh: String, en: String)? = nil,
                            undo: [UndoOp],
                            entityIDs: [UUID],
                            after: [StreetEvent] = [],
                            context: ModelContext) throws -> ChangeRecord {
        try commit(kind: kind, actor: actor, title: title, detail: detail, undo: undo,
                   entityIDs: entityIDs, after: after, context: context)
    }

    /// 挂在这些小票上、还没撤销的章。
    static func activeAwards(for receiptIDs: [UUID], context: ModelContext) -> [Award] {
        var out: [Award] = []
        for id in receiptIDs {
            let target: UUID? = id
            let rows = (try? context.fetch(FetchDescriptor<Award>(
                predicate: #Predicate<Award> { $0.sourceID == target && $0.revokedAt == nil }))) ?? []
            out.append(contentsOf: rows)
        }
        return out
    }

    /// 存一下（失败回滚），给「只前进、不记回执」的那几处用。降级时回滚并抛 `databaseUnavailable`（`LedgerWriteGate`）。
    static func saveOrRollback(_ context: ModelContext) throws {
        try LedgerWriteGate.ensureWritable(context)
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    /// 按 id 取一张小票。
    static func transaction(_ id: UUID, context: ModelContext) -> Transaction? {
        var descriptor = FetchDescriptor<Transaction>(predicate: #Predicate<Transaction> { $0.id == id })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }
}
