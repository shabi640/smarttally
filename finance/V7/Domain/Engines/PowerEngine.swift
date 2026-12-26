//
//  PowerEngine.swift
//  finance · v7 引擎 E2（契约 §5.2）
//
//  电力两层（UI-SPEC §3.4，都可选）：
//  · **本月电力**：一期一条 `PowerPlan`（主币种）。没有这一期的行（或已打 `removedAt`）= 看看派，`status` 返回 nil。
//  · **按店额度**：`TransactionCategory.monthlyLimit`（主币种），`shopStatus` 给剩多少与三态。
//
//  口径（简报 + UI-SPEC §3.4 / §4）：
//  · spent = 本期、那个币种的**店里的小票**（`countsTowardSpending`），**不含**固定账单打出来的（`source == "bill"`：
//    「电力 = 月预算减掉固定账单，房租订阅先缴」）；进账 / 存取 / 欠条 / 报销都不在里面（钱庄不算花掉）；退款（负数）抵回。
//  · left = amount − spent（可以是负数，用完了时 `over` = 多出多少）。
//  · daysLeft = 期内**今天之后**的天数（11.24 在 11 月 = 6，见 `E2BillingPeriod.daysLeft` 的注释）；
//    perDayLeft = max(0, left) / max(daysLeft, 1)（期末那天 = 今天还能花的全部）；
//    屏上「每天还能 £53」是对它四舍五入（318.20 / 6 = 53.03 → £53；286.20 / 6 = 47.70 → £48）。
//  · segmentsOn = round(20 × clamp(left / amount, 0, 1))（02 屏 318.20 / 1,200 → 5 格；13 屏 46.20 / 120 → 8 格）。
//  · state：left ≤ 0 → .out；left < daysLeft × (amount / 本期天数)（剩得比天数少）→ .low；否则 .normal。
//  · 标签：节奏稳 Steady / 有点快 A bit fast / 用完了 · 多出 £X  Used up · £X over（`paceLabel`）。
//  · 设 / 撤：`record(kind: .setPower / .removePower, undo: [.restorePowerPlan(before)])` + `post(.powerChanged)`。
//

import Foundation
import SwiftData

enum PowerEngine {

    /// 电力条与店页小条都是 20 格（kit `segs`）。
    static let segmentsTotal = 20

    // MARK: - 形状

    struct PowerStatus: Equatable, Sendable {
        var amount, spent, left, perDayLeft: Double
        var daysLeft: Int
        /// 0…20
        var segmentsOn: Int
        var state: State
        enum State: String, Equatable, Sendable, CaseIterable { case normal, low, out }

        // E2 补充（有默认值，契约那几格的成员初始化照样能用）
        var currencyCode: String = ""
        var periodKey: String = ""
        /// 本期一共几天（11 月 = 30）。
        var daysInPeriod: Int = 0

        /// 用完之后多出多少（没用完 = 0）。
        var over: Double { max(0, -left) }

        /// 「节奏稳 / 有点快 / 用完了 · 多出 £X」。
        func paceLabel(lang: String = AppLanguage.current) -> String {
            PowerEngine.paceLabel(state, over: over, currency: currencyCode, lang: lang)
        }
    }

    /// 按店额度的状态（13 屏：「额度 £120 · 剩 £46.20 · 还有 6 天」+ 20 格小条）。
    struct ShopLimitStatus: Equatable, Sendable {
        var shopName: String
        var limit, spent, left, perDayLeft: Double
        var daysLeft: Int
        var segmentsOn: Int
        var state: PowerStatus.State
        var currencyCode: String
        var periodKey: String

        var over: Double { max(0, -left) }

        func paceLabel(lang: String = AppLanguage.current) -> String {
            PowerEngine.paceLabel(state, over: over, currency: currencyCode, lang: lang)
        }
    }

    /// 掌柜算的参考数（61 屏「掌柜算的」那一行的几个数）。
    struct Suggestion: Equatable, Sendable {
        var currencyCode: String
        /// 上一期的进账（正数，全部进账：工资 + 利息 + 转账…）。
        var income: Double
        /// 上一期的工资（进账里分类是 salary 的那部分，正数；没有就 0）。稿图 61 与掌柜那句都写「工资 − 固定账单 − 存」，
        /// 所以有工资行就按工资算，没有（进账没分到 salary）才退回用全部进账 —— 总控 2026-11-09 按稿图订。
        var pay: Double
        /// 在跑的月度固定账单（支出）合计。
        var fixedBills: Double
        /// 金库目标的「发工资后自动存」合计。
        var autoSave: Double
        /// 算式的第一项：有工资用工资，没有用全部进账。
        var basis: Double { pay > 0 ? pay : income }
        /// 留点余地 = (basis − fixedBills − autoSave) 的 5%。
        var margin: Double
        /// 建议的电力（掌柜发工资那句用）：(basis − fixedBills − autoSave − margin) 向下取整到 10。
        var amount: Double
        /// 61 屏小单印的数：稿图「工资 3,200 − 固定账单 1,278 − 存 300 = £1,622」不带余地，芯片「£1,622 · 掌柜算的」同一个数。
        var plainAmount: Double { basis - fixedBills - autoSave }
    }

    enum PowerError: Error, Equatable {
        case invalidAmount
        case noPlan
    }

    /// 契约约定的登记口（电力不监听别人的事件）。
    static func install() {}

    // MARK: - 读

    /// 这一期在用的那条电力（`removedAt == nil`；万一有多条取最近设的）。
    static func plan(periodKey: String, context: ModelContext) -> PowerPlan? {
        plans(periodKey: periodKey, context: context).first { $0.isActive }
    }

    /// 现在这一期的电力（没有 = 看看派）。
    static func currentPlan(context: ModelContext) -> PowerPlan? {
        plan(periodKey: E2BillingPeriod.current().key, context: context)
    }

    /// 这一期的全部行（含已撤的），最近设的在前。
    static func plans(periodKey: String, context: ModelContext) -> [PowerPlan] {
        let predicate = #Predicate<PowerPlan> { $0.periodKey == periodKey }
        let descriptor = FetchDescriptor<PowerPlan>(predicate: predicate,
                                                    sortBy: [SortDescriptor(\.setAt, order: .reverse)])
        return (try? context.fetch(descriptor)) ?? []
    }

    /// 本月电力的状态；没设 = nil（看看派）。
    static func status(context: ModelContext) -> PowerStatus? {
        let now = StreetClock.now()
        let period = E2BillingPeriod.period(containing: now)
        guard let plan = plan(periodKey: period.key, context: context) else { return nil }
        let rows = E2Ledger.transactions(from: period.start, to: period.end, context: context)
        return status(plan: plan, rows: rows, period: period, now: now)
    }

    /// 纯函数版（`StreetEngine` 复用同一趟取数）：`rows` 至少要盖住这一期。
    static func status(plan: PowerPlan, rows: [Transaction],
                       period: E2BillingPeriod.Period, now: Date) -> PowerStatus {
        let cur = E2Ledger.code(plan.currencyCode)
        let spentRows = rows.filter {
            period.contains($0.date) && E2Ledger.countsTowardPower($0) && E2Ledger.code($0.currencyCode) == cur
        }
        let spent = E2Ledger.sum(spentRows, currency: cur)
        let m = meter(budget: plan.amount, spent: spent, currency: cur, period: period, now: now)
        return PowerStatus(amount: plan.amount, spent: spent, left: m.left, perDayLeft: m.perDayLeft,
                           daysLeft: m.daysLeft, segmentsOn: m.segmentsOn, state: m.state,
                           currencyCode: cur, periodKey: period.key, daysInPeriod: m.daysInPeriod)
    }

    /// 按店额度（按身份找店）。没定额度 / 找不到店 = nil。
    static func shopStatus(shopID: UUID, context: ModelContext) -> ShopLimitStatus? {
        guard let shop = ShopsEngine.shop(id: shopID, context: context) else { return nil }
        return shopStatus(shop, context: context)
    }

    /// 按店额度：本期这家店主币种的支出（口径同电力：不含固定账单打的小票，退款抵回）对额度。
    static func shopStatus(_ shop: TransactionCategory, context: ModelContext) -> ShopLimitStatus? {
        guard let limit = shop.monthlyLimit, limit.isFinite, limit > 0 else { return nil }
        let now = StreetClock.now()
        let period = E2BillingPeriod.period(containing: now)
        let rows = E2Ledger.transactions(from: period.start, to: period.end, context: context)
        return shopStatus(shop: shop, limit: limit, rows: rows, currency: E2Ledger.homeCurrency,
                          period: period, now: now)
    }

    /// 纯函数版（`StreetEngine` 复用同一趟取数）。
    static func shopStatus(shop: TransactionCategory, limit: Double, rows: [Transaction], currency: String,
                           period: E2BillingPeriod.Period, now: Date) -> ShopLimitStatus {
        let cur = E2Ledger.code(currency)
        let key = E2Ledger.foldKey(shop.name)
        let mine = rows.filter {
            period.contains($0.date) && E2Ledger.countsTowardPower($0)
                && E2Ledger.code($0.currencyCode) == cur && E2Ledger.foldKey($0.category) == key
        }
        let spent = E2Ledger.sum(mine, currency: cur)
        let m = meter(budget: limit, spent: spent, currency: cur, period: period, now: now)
        return ShopLimitStatus(shopName: shop.name, limit: limit, spent: spent, left: m.left,
                               perDayLeft: m.perDayLeft, daysLeft: m.daysLeft, segmentsOn: m.segmentsOn,
                               state: m.state, currencyCode: cur, periodKey: period.key)
    }

    /// 掌柜算的参考数：上一期工资（没有工资行才用全部进账）− 在跑的月度固定账单 − 金库自动存 − 留点余地（取结果的 5%），向下取整到 10。
    /// 没有上一期的进账记录 → nil；算出来 ≤ 0 也给 nil（掌柜不提一个 0 或负数的电力）。
    static func suggestion(context: ModelContext) -> Double? {
        suggestionBreakdown(context: context)?.amount
    }

    /// 同上，带拆分（61 屏那张小单要印「工资 − 固定账单 − 存」）。
    static func suggestionBreakdown(context: ModelContext) -> Suggestion? {
        let cur = E2Ledger.homeCurrency
        let current = E2BillingPeriod.current()
        let previous = E2BillingPeriod.previous(of: current)
        let incomeRows = E2Ledger.transactions(from: previous.start, to: previous.end, context: context).filter {
            $0.kind == .income && E2Ledger.code($0.currencyCode) == cur
        }
        guard !incomeRows.isEmpty else { return nil }
        // 进账行是负数（钱进来），取反成正数。
        let income = -E2Ledger.sum(incomeRows, currency: cur)
        let pay = -E2Ledger.sum(incomeRows.filter { $0.category == IncomeSource.salary.rawValue }, currency: cur)
        let bills = E2Ledger.sum(E2Ledger.templates(context: context)
            .filter { E2Ledger.isActiveFixedBill($0) && E2Ledger.code($0.currency) == cur }
            .map(\.amount), currency: cur)
        let goals = (try? context.fetch(FetchDescriptor<VaultGoal>())) ?? []
        let autoSave = E2Ledger.sum(goals
            .filter { $0.archivedAt == nil && $0.completedAt == nil && E2Ledger.code($0.currencyCode) == cur }
            .compactMap(\.autoSaveAmount)
            .filter { $0.isFinite && $0 > 0 }, currency: cur)
        let base = (pay > 0 ? pay : income) - bills - autoSave
        guard base > 0 else { return nil }
        let margin = MoneyRounding.round(base * 0.05, to: cur)
        let amount = ((base - base * 0.05) / 10).rounded(.down) * 10
        guard amount > 0 else { return nil }
        return Suggestion(currencyCode: cur, income: income, pay: pay, fixedBills: bills, autoSave: autoSave,
                          margin: margin, amount: amount)
    }

    // MARK: - 写

    /// 设本月电力（61 屏 / 掌柜「这个月电力 1200」）。这一期已有行（含撤掉的）就改那一行（一期一条），没有就新建。
    /// - Parameter by: "me" | "keeper"（`PowerPlan.setByMe / setByKeeper`），也决定回执的操作者。
    @discardableResult
    static func set(amount: Double, by: String, context: ModelContext) throws -> ChangeRecord {
        guard amount.isFinite, amount > 0, amount < 1e12 else { throw PowerError.invalidAmount }
        try E2Ledger.ensureWritable()
        let now = StreetClock.now()
        let period = E2BillingPeriod.period(containing: now)
        let cur = E2Ledger.homeCurrency
        let setter = by == PowerPlan.setByKeeper ? PowerPlan.setByKeeper : PowerPlan.setByMe

        let row: PowerPlan
        let before: PowerPlanSnapshot
        var previousAmount: Double?
        if let existing = plans(periodKey: period.key, context: context).first {
            before = PowerPlanSnapshot(existing)
            previousAmount = existing.isActive ? existing.amount : nil
            row = existing
            row.amount = amount
            row.currencyCode = cur
            row.setAt = now
            row.setBy = setter
            row.removedAt = nil
        } else {
            row = PowerPlan(periodKey: period.key, currencyCode: cur, amount: amount, setAt: now, setBy: setter)
            context.insert(row)
            // 「当时没有」：用这一行自己的快照 + removedAt 表达（撤销 = 这一行打标），
            // ⛔ 不用 `.restorePowerPlan(nil)` —— nil 要执行器自己去猜「当期」是哪一期（跨期撤销会猜错）。
            var snapshot = PowerPlanSnapshot(row)
            snapshot.removedAt = now
            before = snapshot
        }

        let new = E2Copy.wholeMoney(amount, cur)
        let title: (zh: String, en: String)
        if let old = previousAmount {
            let oldText = E2Copy.wholeMoney(old, cur)
            title = ("改电力 \(oldText) → \(new)", "Power: \(oldText) → \(new)")
        } else {
            title = ("设了本月电力 \(new)", "Monthly power \(new)")
        }
        let record = try HistoryEngine.record(
            kind: .setPower, actor: setter == PowerPlan.setByKeeper ? .keeper : .me,
            title: title,
            detail: ("不含房租订阅 · 按店额度不受影响", "Fixed bills not included · shop limits unchanged"),
            undo: UndoPlan(.restorePowerPlan(before)), entityIDs: [row.id], context: context)
        StreetEvents.post(.powerChanged, context: context)
        return record
    }

    /// 撤掉电力（「不要电力」）：这一期那一行打 `removedAt`，⛔ 不物理删；记录一点不动（UI-SPEC §8「撤掉电力」）。
    @discardableResult
    static func remove(by: String = PowerPlan.setByMe, context: ModelContext) throws -> ChangeRecord {
        guard let row = currentPlan(context: context) else { throw PowerError.noPlan }
        try E2Ledger.ensureWritable()
        let before = PowerPlanSnapshot(row)
        row.removedAt = StreetClock.now()
        let record = try HistoryEngine.record(
            kind: .removePower, actor: by == PowerPlan.setByKeeper ? .keeper : .me,
            title: ("撤掉了电力", "Power off"),
            detail: ("街上回到只看花了多少 · 记录一点不动", "Back to just watching · nothing else changes"),
            undo: UndoPlan(.restorePowerPlan(before)), entityIDs: [row.id], context: context)
        StreetEvents.post(.powerChanged, context: context)
        return record
    }

    // MARK: - 跨期自动续（UI-SPEC §3.15「结账日那天 · 电力重新满」，总控 2026-11-09 裁定三次）

    /// 自动续出来的那一行的 `setBy`。
    static let setByAuto = "auto"

    /// 「上一次检查自动续是什么时候」（`StreetSettings.defaults` = App Group suite，键带 `v7.` 前缀；
    /// 不在 `StreetSettings.Key.all` 里，`resetAll()` 不清它）。存**时刻**不存期键：改了结账日期键会整体漂移
    /// （"2026-11" → "2026-11-20"），按时刻和期首比才不受影响。
    static let renewCheckKey = "v7.powerRenewCheckedAt"

    static var lastRenewCheckAt: Date? {
        get { StreetSettings.defaults.object(forKey: renewCheckKey) as? Date }
        set {
            if let newValue {
                StreetSettings.defaults.set(newValue, forKey: renewCheckKey)
            } else {
                StreetSettings.defaults.removeObject(forKey: renewCheckKey)
            }
        }
    }

    /// 新的一期开始后把电力照抄一条（setBy "auto"，回执 actor `.auto`，可撤销），`post(.powerChanged)`。
    /// 由 `StreetMaintenance` 每次打开调用；返回续出来的那一行，没续返回 nil。
    ///
    /// 判定（按顺序，任何一条不满足 = 不续）：
    /// 1. 不是夹具模式（`-v7Fixture mockup` 的电力状态只由 `seedPowerPlan` 变体决定；夹具 10 月那条往期电力**没撤**，
    ///    11.24 的 01 屏是看看派全靠这一条）；
    /// 2. 这一期还没查过（上一次检查的时刻早于本期期首）—— 幂等：同一期第二次调用直接 nil、什么都不写；
    /// 3. 这一期还没有任何电力行（含撤掉的）—— 本期已经设过 / 撤过就不动；
    /// 4. **按 setAt 取最近一条电力**：它没撤（`removedAt == nil`）且期键 ≠ 本期键 → 照抄它的 amount / currency；
    ///    最近一条是撤掉的（用户撤了电力 = 回到看看派）/ 从没设过 → 不续。中间隔了几期没打开 App 也照续
    ///    （「发薪日重新满」是连续的，总控 11-09 第三次裁定）。⛔ 不按「上一期的键」去找：改了结账日之后期键会漂移
    ///    （"2026-11" → "2026-11-20"，E1 还可能给过渡期键），按新键找不到旧计划。
    /// 2 之后每一条「不续」都把「上一次检查」记成现在；续成功才记（写库失败不记，下次还会再试）。
    @discardableResult
    static func renewIfNeeded(context: ModelContext, now: Date = StreetClock.now()) throws -> PowerPlan? {
        try renewIfNeeded(context: context, now: now, fixtureMode: V7LaunchOptions.isMockupFixture)
    }

    /// 同上，夹具模式显式给（单测用：进程里的启动参数改不了）。
    @discardableResult
    static func renewIfNeeded(context: ModelContext, now: Date, fixtureMode: Bool) throws -> PowerPlan? {
        guard !fixtureMode else { return nil }
        let current = E2BillingPeriod.period(containing: now)
        if let lastCheck = lastRenewCheckAt, lastCheck >= current.start { return nil }

        guard plans(periodKey: current.key, context: context).isEmpty,
              let source = latestPlan(context: context),
              source.isActive, source.periodKey != current.key else {
            lastRenewCheckAt = now
            return nil
        }
        try E2Ledger.ensureWritable()

        let currency = E2Ledger.code(source.currencyCode)
        let row = PowerPlan(periodKey: current.key, currencyCode: currency, amount: source.amount,
                            setAt: now, setBy: setByAuto)
        context.insert(row)
        // 「当时没有」：同 `set` —— 新行快照 + removedAt（撤销 = 这一行打标，回到看看派）。
        var snapshot = PowerPlanSnapshot(row)
        snapshot.removedAt = now
        let text = E2Copy.wholeMoney(source.amount, currency)
        try HistoryEngine.record(
            kind: .setPower, actor: .auto,
            title: ("电力重新满 \(text)", "Power refilled \(text)"),
            detail: ("新的一期照上一次的数 · 不含房租订阅", "Same as before · fixed bills not included"),
            undo: UndoPlan(.restorePowerPlan(snapshot)), entityIDs: [row.id], context: context)
        lastRenewCheckAt = now
        StreetEvents.post(.powerChanged, context: context)
        return row
    }

    /// 全部电力里按 `setAt` 最近的一条（不分期、不分撤没撤）。
    static func latestPlan(context: ModelContext) -> PowerPlan? {
        var descriptor = FetchDescriptor<PowerPlan>(sortBy: [SortDescriptor(\.setAt, order: .reverse)])
        descriptor.fetchLimit = 1
        return (try? context.fetch(descriptor))?.first
    }

    // MARK: - 内部

    struct Meter: Equatable {
        let left: Double
        let perDayLeft: Double
        let daysLeft: Int
        let daysInPeriod: Int
        let segmentsOn: Int
        let state: PowerStatus.State
    }

    /// 电力和按店额度共用的那一套算术（见文件头）。
    static func meter(budget: Double, spent: Double, currency: String,
                      period: E2BillingPeriod.Period, now: Date) -> Meter {
        let left = MoneyRounding.round(budget - spent, to: E2Ledger.code(currency))
        let daysLeft = E2BillingPeriod.daysLeft(after: now, in: period)
        let daysInPeriod = E2BillingPeriod.dayCount(period)
        let perDay = max(0, left) / Double(max(daysLeft, 1))
        let ratio = budget > 0 ? min(max(left / budget, 0), 1) : 0
        let segments = Int((Double(segmentsTotal) * ratio).rounded())
        let state: PowerStatus.State
        if left <= 0 {
            state = .out
        } else if left < Double(daysLeft) * (budget / Double(daysInPeriod)) {
            state = .low
        } else {
            state = .normal
        }
        return Meter(left: left, perDayLeft: perDay, daysLeft: daysLeft, daysInPeriod: daysInPeriod,
                     segmentsOn: segments, state: state)
    }

    static func paceLabel(_ state: PowerStatus.State, over: Double, currency: String, lang: String) -> String {
        switch state {
        case .normal:
            return L("节奏稳", "Steady", lang)
        case .low:
            return L("有点快", "A bit fast", lang)
        case .out:
            guard over > 0 else { return L("用完了", "Used up", lang) }
            let x = E2Copy.wholeMoney(over, currency)
            return L("用完了 · 多出 \(x)", "Used up · \(x) over", lang)
        }
    }
}
