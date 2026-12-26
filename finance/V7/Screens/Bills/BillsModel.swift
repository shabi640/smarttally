//
//  BillsModel.swift
//  finance · v7 屏幕组 U9（固定账单）—— 27 / 28 / 38 / 50 要画的字与数（值类型，从引擎现取）
//
//  页面不长期拿着 `RecurringTemplate`：每次重画按 id 现取、拼成这里的值类型再画（删掉一条之后旧对象再被读会出事 ——
//  SwiftData 删行存盘后对象的 `modelContext` 变 nil，见 memory「isDeleted 保存后归 false」）。
//  读一律走 `BillsEngine`（`groups` / `bill(id:)` / `monthlyFixedTotal` / `nextBill` / `postedReceipts` / `note(for:)` / `advance`），
//  店名走 `ShopNaming`；⛔ 这里不写库（写入在 `BillActions`）。
//

import Foundation
import SwiftData

// MARK: - 共用的读口

enum BillsModel {

    /// 每月几号：模板的锚日；旧数据没有锚日（0）就取下一张那天的日号。
    static func anchorDay(_ bill: RecurringTemplate) -> Int {
        if (1...31).contains(bill.anchorDay) { return bill.anchorDay }
        return StreetClock.calendar.component(.day, from: bill.nextDueDate)
    }

    static func isIncome(_ bill: RecurringTemplate) -> Bool { BillsEngine.isIncome(bill) }

    /// 账单记到的店（`categoryName`）→ 库里那一行（改过名的默认店、自己开的店都认）。钱庄 / 没定店 = nil。
    static func shop(_ canonical: String?, context: ModelContext) -> TransactionCategory? {
        guard let raw = canonical?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty,
              raw != DefaultShops.bankCategoryName else { return nil }
        return ShopNaming.resolve(raw, context: context)
    }

    /// 店名本身：「房子」/「Home」（店招上印这个）。
    static func shopName(_ canonical: String?, context: ModelContext, lang: String = AppLanguage.current) -> String? {
        guard let raw = canonical?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        if raw == DefaultShops.bankCategoryName { return BillCopy.bank(lang) }
        if let row = shop(raw, context: context) { return ShopNaming.displayName(row, lang: lang) }
        return ShopNaming.displayName(canonical: raw, lang: lang)
    }

    /// 「房子铺」/「Home shop」（钱庄只叫「钱庄」/「Bank」；名字本来就带「铺」「店」的不再加）。没定店 = 「店按名字猜」。
    static func shopLabel(_ canonical: String?, context: ModelContext, lang: String = AppLanguage.current) -> String {
        guard let name = shopName(canonical, context: context, lang: lang) else {
            return L("店按名字猜", "shop by name", lang)
        }
        if lang.hasPrefix("zh") {
            return name == "钱庄" || name.hasSuffix("铺") || name.hasSuffix("店") ? name : name + "铺"
        }
        return name == "Bank" ? name : name + " shop"
    }

    /// 固定进账一行 / 28 标题用的「工资」「转账」…（来源键在 `categoryName`）。
    static func incomeSource(_ bill: RecurringTemplate) -> IncomeSource {
        IncomeSource(rawValue: bill.categoryName ?? "") ?? .otherIncome
    }

    /// 这条账单打过的小票：几张、第一张那天、分在哪几家店（`BillsEngine.postedReceipts`：先按 billID 认，旧行回落按商户名）。
    struct Posted: Equatable {
        var count: Int
        var first: Date?
        /// 小票落在的店（规范名，去重、按第一次出现）。
        var shops: [String]
    }

    static func posted(_ bill: RecurringTemplate, context: ModelContext) -> Posted {
        let rows = BillsEngine.postedReceipts(for: bill, context: context)          // 新 → 旧
        var shops: [String] = []
        var seen: Set<String> = []
        for tx in rows.reversed() {
            let key = ShopNaming.foldKey(tx.category)
            if seen.insert(key).inserted { shops.append(tx.category) }
        }
        return Posted(count: rows.count, first: rows.last?.date, shops: shops)
    }

    /// 28 AMOUNT 弹层的快捷数：现在的数 + 打过的、和现在不一样的数（新 → 旧，最多再给 3 个，按月标「£28 · 10 月」）。
    /// 打过的只取账单现在这个币种的（R3 起按 billID 认，改过币种的旧小票也认得 —— 那几张的数不当这个币种的快捷数）。
    static func amountChips(_ bill: RecurringTemplate, context: ModelContext, lang: String = AppLanguage.current) -> [BillChip] {
        let code = BillFormat.code(bill.currency)
        let current = abs(bill.amount)
        var chips = [BillChip(id: "now", label: BillCopy.nowChip(BillFormat.compact(current, code), lang: lang), value: current)]
        var seen: Set<Double> = [MoneyRounding.toMinorUnits(current, code: code).rounded()]
        for tx in BillsEngine.postedReceipts(for: bill, context: context)
        where chips.count < 4 && BillFormat.code(tx.currencyCode) == code {
            let value = abs(tx.amount)
            guard seen.insert(MoneyRounding.toMinorUnits(value, code: code).rounded()).inserted else { continue }
            chips.append(BillChip(id: "p\(chips.count)",
                                  label: BillCopy.monthChip(BillFormat.compact(value, code), month: BillFormat.month(tx.date, lang: lang)),
                                  value: value))
        }
        return chips
    }

    /// 28 NOTE 弹层的「常写」（39 屏「常写」的账单版）：账单备注里写过的段（夹具：「房东」「自动缴」「电费」），去重、最多 4 个。
    static func noteSuggestions(context: ModelContext) -> [String] {
        var out: [String] = []
        for bill in BillsEngine.all(context: context) {
            for part in (bill.note ?? "").components(separatedBy: "·") {
                let t = part.trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty, !out.contains(t), out.count < 4 { out.append(t) }
            }
        }
        return out
    }

    /// 停掉的那天：最近一条没撤销的「停掉」回执的时刻；回执里没有（夹具、被 trim 掉了）就用停在的那一期（下一张那天，
    /// 只在它已经过去时 —— 27 稿图 Spotify「10.01 停的」= 它停在的那一期）。都不知道 = nil（不印）。
    static func stoppedOn(_ bill: RecurringTemplate, context: ModelContext, now: Date = StreetClock.now()) -> Date? {
        let kind = ChangeKind.stopBill.rawValue
        let records = (try? context.fetch(FetchDescriptor<ChangeRecord>(
            predicate: #Predicate<ChangeRecord> { $0.kind == kind },
            sortBy: [SortDescriptor(\.at, order: .reverse)]))) ?? []
        if let hit = records.first(where: { $0.undoneAt == nil && $0.entityIDs.contains(bill.id) }) { return hit.at }
        return bill.nextDueDate <= now ? bill.nextDueDate : nil
    }
}

// MARK: - 28 加一条 · 进账档要用的两个读口

extension BillsModel {

    /// 「这个月那天已经过了（或就是今天）」：第一张排到了不是这个月的月份（今天正好是那天时 `firstDue` 也排到下个月，算过了）。
    /// 判法照掌柜加固定进账的确认小票（`AssistantFixedIncome.addPlan` 里的 `passed`）：`first` 的年月 ≠ `now` 的年月。
    static func monthPassed(first: Date, now: Date) -> Bool {
        let cal = StreetClock.calendar
        return cal.component(.month, from: first) != cal.component(.month, from: now)
            || cal.component(.year, from: first) != cal.component(.year, from: now)
    }

    /// 撞上那一行：「工资 · 公司 · 每月 20 号」/「自动进 · 下一张 12.20 · 点这儿去改这一条」。
    /// 28 进账档（撞上在跑的那一条）、45「记一笔进账」开着每月重复撞上、28 改一条那页「再开就撞」共用这一行。
    static func duplicateRow(_ bill: RecurringTemplate, lang: String = AppLanguage.current) -> BillIncomeForm.Dup {
        BillIncomeForm.Dup(id: bill.id,
                           label: BillCopy.incomeDupLabel(source: BankCopy.sourceTitle(incomeSource(bill), lang: lang),
                                                          from: bill.merchant, day: anchorDay(bill), lang: lang),
                           small: BillCopy.incomeDupSmall(askFirst: bill.askFirst, next: BillFormat.dot(bill.nextDueDate), lang: lang))
    }

    /// 发工资后金库会自动存的几笔，拼成「£300 → 日本机票」（金额取紧凑写法，箭头前后各一个空格，目标名照原样）。
    /// 口径同聊天里确认小票那句（`AssistantPaydayPreview.saves`：没存满、同币种、设了自动存的目标）。
    @MainActor
    static func incomeSaves(currency: String, context: ModelContext) -> [String] {
        let code = BillFormat.code(currency)
        return AssistantPaydayPreview.saves(currency: code, context: context).map {
            "\(STMoney.compact($0.amount, code)) → \($0.goal)"
        }
    }
}

/// 单子上的一行（38 / 50 的小票里那几行「左粗字 · 右等宽」）。
struct BillLine: Hashable {
    var k: String
    var v: String
    var pair: (String, String) { (k, v) }
}

/// 金额框下面的一个快捷数（50：上回 / 往前几回 / 平均；28 的 AMOUNT 弹层：现在 / 打过的别的数）。
struct BillChip: Equatable, Identifiable {
    var id: String
    var label: String
    var value: Double
}

extension Array where Element == BillChip {
    /// 和输入一样的那个（亮着）：最小单位上相等的第一个。
    func selected(for value: Double?, currency: String) -> BillChip? {
        guard let value else { return nil }
        let minor = MoneyRounding.toMinorUnits(value, code: currency).rounded()
        return first { MoneyRounding.toMinorUnits($0.value, code: currency).rounded() == minor }
    }
}

// MARK: - 27 固定账单

struct BillsPageModel: Equatable {

    /// 在跑的一张小票（一个币种一张：不跨币种求和）。
    struct Group: Equatable, Identifiable {
        var id: String { currency }
        var currency: String
        var head: String
        var rows: [STReceiptRowModel]
        var total: String
    }

    var big: String
    var tag: String
    var side: String
    var capL: String
    var capR: String
    var year: String
    var runningRight: String
    var groups: [Group]
    var incomeRight: String?
    var income: [STReceiptRowModel]
    var stoppedRight: String?
    var stopped: [STReceiptRowModel]

    /// 行 id = 账单 id（点一行 → `.bill(id)`）。
    static func billID(of row: STReceiptRowModel) -> UUID? { UUID(uuidString: row.id) }

    static func load(context: ModelContext, lang: String = AppLanguage.current, now: Date = StreetClock.now(),
                     home homeRaw: String = StreetSettings.homeCurrency) -> BillsPageModel {
        let home = BillFormat.code(homeRaw)
        let g = BillsEngine.groups(context: context)
        let runningHome = g.running.filter { BillFormat.code($0.currency) == home }
        let incomeOn = g.income.filter(\.isActive)
        let incomeHome = incomeOn.filter { BillFormat.code($0.currency) == home }
        let paused = g.stopped.count + g.income.filter { !$0.isActive }.count

        // 黑块：每月出多少（主币种，在跑的支出账单，含先问我的）· 几条 · 进多少 · 下一张 · 自动 / 先问我各几条。
        let total = BillsEngine.monthlyFixedTotal(currency: home, context: context)
        let incomeTotal = BankKit.sum(incomeHome.map { abs($0.amount) }, home)
        var capL = BillCopy.blockNext(date: nil, name: "", amount: "", auto: true, lang: lang)
        if let next = BillsEngine.nextBill(context: context) {
            let code = BillFormat.code(next.currency)
            capL = BillCopy.blockNext(date: BillFormat.dot(next.nextDueDate), name: next.merchant,
                                      amount: BillFormat.whole(abs(next.amount), code), auto: !next.askFirst, lang: lang)
        }

        // 在跑的：一个币种一张小票，主币种在前。
        let codes = Array(Set(g.running.map { BillFormat.code($0.currency) }))
            .sorted { ($0 == home ? 0 : 1, $0) < ($1 == home ? 0 : 1, $1) }
        let groups = codes.map { code -> Group in
            let bills = g.running.filter { BillFormat.code($0.currency) == code }
            let rows = bills.map { bill -> STReceiptRowModel in
                let sub = BillCopy.runningSub(shop: BillsModel.shopLabel(bill.categoryName, context: context, lang: lang),
                                              note: bill.note, askFirst: bill.askFirst, countsInPower: bill.countsInPower,
                                              next: BillFormat.dot(bill.nextDueDate), lang: lang)
                return STReceiptRowModel(id: bill.id.uuidString, tm: BillFormat.day(BillsModel.anchorDay(bill), lang: lang),
                                         n: bill.merchant, s: sub, amount: BillFormat.plain(bill.amount, code),
                                         tag: bill.askFirst ? BillCopy.askTag(lang) : BillCopy.autoTag(lang))
            }
            return Group(currency: code, head: BillCopy.receiptHead(currency: code == home ? nil : code, lang: lang),
                         rows: rows, total: BillFormat.exact(BankKit.sum(bills.map { abs($0.amount) }, code), code))
        }

        // 固定进账（在跑的与停着的都在这一组）。
        let income = g.income.map { bill -> STReceiptRowModel in
            let code = BillFormat.code(bill.currency)
            let source = BillsModel.incomeSource(bill)
            let tag = !bill.isActive ? BillCopy.stoppedTag(lang) : (bill.askFirst ? BillCopy.askTag(lang) : BillCopy.autoTag(lang))
            return STReceiptRowModel(id: bill.id.uuidString,
                                     tm: bill.isActive ? BillFormat.day(BillsModel.anchorDay(bill), lang: lang) : BillCopy.stoppedTM(lang),
                                     n: source.displayName(lang: lang),
                                     s: BillCopy.incomeSub(from: bill.merchant, next: bill.isActive ? BillFormat.dot(bill.nextDueDate) : nil,
                                                           salary: source == .salary, lang: lang),
                                     amount: BillFormat.plain(bill.amount, code), kind: .income, tag: tag)
        }

        // 停掉的。
        let stopped = g.stopped.map { bill -> STReceiptRowModel in
            let code = BillFormat.code(bill.currency)
            let on = BillsModel.stoppedOn(bill, context: context, now: now).map(BillFormat.dot)
            return STReceiptRowModel(id: bill.id.uuidString, tm: BillCopy.stoppedTM(lang), n: bill.merchant,
                                     s: BillCopy.stoppedSub(shop: BillsModel.shopLabel(bill.categoryName, context: context, lang: lang),
                                                            stoppedOn: on, printed: BillsModel.posted(bill, context: context).count,
                                                            lang: lang),
                                     amount: BillFormat.plain(bill.amount, code), tag: BillCopy.stoppedTag(lang))
        }

        return BillsPageModel(
            big: BillFormat.whole(total, home),
            tag: BillCopy.blockTag(out: g.running.count, income: incomeOn.count, paused: paused, lang: lang),
            side: BillCopy.blockSide(out: runningHome.count, incomeTotal: BillFormat.whole(incomeTotal, home),
                                     incomeCount: incomeHome.count, lang: lang),
            capL: capL,
            capR: BillCopy.blockModes(auto: g.running.filter { !$0.askFirst }.count,
                                      ask: g.running.filter(\.askFirst).count, lang: lang),
            year: BillFormat.year(now),
            runningRight: BillCopy.runningRight(g.running.count, lang: lang),
            groups: groups,
            incomeRight: g.income.isEmpty ? nil : BillCopy.incomeRight(g.income.count, lang: lang),
            income: income,
            stoppedRight: g.stopped.isEmpty ? nil : BillCopy.stoppedRight(g.stopped.count, lang: lang),
            stopped: stopped)
    }
}

// MARK: - 28 改一条 / 加一条

/// 新建态（「加一条」）还没落库的那一条：确认「加上」时整条交给 `BillsEngine.add`。
struct BillDraft: Equatable {
    var name: String = ""
    var amount: Double?
    var day: Int?
    /// 店的规范名（`TransactionCategory.name`）；nil = 不选，按名字猜（`BillsEngine.add(shop: nil)`）。
    var shopName: String?
    var note: String = ""
    var auto: Bool = true
    var countsInPower: Bool = false
    var currency: String = StreetSettings.homeCurrency

    var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    var isComplete: Bool { !trimmedName.isEmpty && (amount ?? 0) > 0 && day != nil }
}

/// 28 要画的一整页（改一条 = 从库里那条拼；加一条 = 从草稿拼）。nil 的格子印占位字。
struct BillForm: Equatable {
    /// nil = 新建态。
    var id: UUID?
    var isIncome: Bool
    var isActive: Bool
    var title: String
    var signIcon: String
    var signName: String
    var signSmall: String
    var name: String?
    var amount: String?
    var day: String?
    var shop: String?
    var shopChangeable: Bool
    var note: String?
    var auto: Bool
    var countsInPower: Bool
    var bubble: STStripPart
    var printed: Int
    var canAdd: Bool
    /// 停着的固定进账「再开就撞」：同来源、同一天已经有一条在跑的（判据 `BillsEngine.resumeClash` = `IncomeEngine.runningFixedIncome`）。
    /// 有它：掌柜那一句换成进账档撞上时那一句、「再开」变灰、底下多一行「去改那一条」。别的情况（含新建态）一律 nil。
    var resumeClash: BillIncomeForm.Dup?

    var isNew: Bool { id == nil }

    static func load(_ bill: RecurringTemplate, context: ModelContext, lang: String = AppLanguage.current) -> BillForm {
        let code = BillFormat.code(bill.currency)
        let income = BillsModel.isIncome(bill)
        let day = BillsModel.anchorDay(bill)
        let posted = BillsModel.posted(bill, context: context)
        let row = BillsModel.shop(bill.categoryName, context: context)
        let source = BillsModel.incomeSource(bill)
        let dayText = bill.isActive
            ? BillCopy.dayValue(day: day, next: BillFormat.dot(bill.nextDueDate), lang: lang)
            : BillCopy.dayValue(day: day, next: nil, lang: lang) + L(" · 停着", " · paused", lang)
        let shopText = income
            ? BillCopy.bank(lang) + " · " + source.displayName(lang: lang)
            : BillsModel.shopLabel(bill.categoryName, context: context, lang: lang)
        // 固定进账打出来的小票 category 是来源键（salary…），不是店：都在钱庄。
        let oneShop = income ? BillCopy.bank(lang)
            : (posted.shops.count == 1 ? BillsModel.shopLabel(posted.shops[0], context: context, lang: lang) : nil)
        let facts = BillCopy.BubbleFacts(printed: posted.count, since: posted.first.map(BillFormat.dot),
                                         oneShop: oneShop, shopCount: max(1, posted.shops.count),
                                         next: BillFormat.dot(bill.nextDueDate), askFirst: bill.askFirst, isActive: bill.isActive)
        let note = TransactionManager.normalizedNote(bill.note)
        let clash = BillsEngine.resumeClash(bill, context: context).map { BillsModel.duplicateRow($0, lang: lang) }
        return BillForm(
            id: bill.id, isIncome: income, isActive: bill.isActive,
            title: bill.merchant,
            signIcon: income ? "swap" : (row?.iconName ?? "bills"),
            signName: income ? BillCopy.bank(lang)
                             : (BillsModel.shopName(bill.categoryName, context: context, lang: lang) ?? BillCopy.pageTitle(lang)),
            signSmall: BillCopy.signSmall(income: income, lang: lang),
            name: bill.merchant,
            amount: (income ? "+" : "") + BillFormat.exact(abs(bill.amount), code),
            day: dayText,
            shop: shopText,
            shopChangeable: !income,
            note: note,
            auto: !bill.askFirst,
            countsInPower: bill.countsInPower,
            bubble: clash == nil ? BillCopy.bubble(facts, lang: lang) : BillCopy.incomeBubble(.duplicate, lang: lang),
            printed: posted.count,
            canAdd: false,
            resumeClash: clash)
    }

    static func draft(_ d: BillDraft, context: ModelContext, lang: String = AppLanguage.current) -> BillForm {
        let code = BillFormat.code(d.currency)
        let row = BillsModel.shop(d.shopName, context: context)
        let name = d.trimmedName
        return BillForm(
            id: nil, isIncome: false, isActive: true,
            title: BillCopy.newTitle(lang),
            signIcon: row?.iconName ?? "bills",
            signName: d.shopName == nil ? BillCopy.signNoShop(lang)
                                        : (BillsModel.shopName(d.shopName, context: context, lang: lang) ?? BillCopy.signNoShop(lang)),
            signSmall: BillCopy.signSmall(income: false, isNew: true, lang: lang),
            name: name.isEmpty ? nil : name,
            amount: d.amount.map { BillFormat.exact($0, code) },
            day: d.day.map { BillCopy.dayValue(day: $0, next: nil, lang: lang) },
            shop: d.shopName.map { BillsModel.shopLabel($0, context: context, lang: lang) },
            shopChangeable: true,
            note: TransactionManager.normalizedNote(d.note),
            auto: d.auto,
            countsInPower: d.countsInPower,
            bubble: BillCopy.newBubble(lang),
            printed: 0,
            canAdd: d.isComplete)
    }
}

// MARK: - 28 加一条 · 进账档（稿图 192–196）

/// 新建页的两档：账单（每月付的）/ 进账（每月进的）。
enum BillNewMode: String, Equatable {
    case bill, income
}

/// 进账档还没落库的那一条：确认「加上」时整条交给 `BillActions.addIncome`（只设固定进账的日程，现在不记账）。
/// 只收主币种（`currency` 取建草稿时的主币种，页面不给换，同 45）。
struct IncomeDraft: Equatable {
    var source: IncomeSource = .salary
    var from: String = ""
    var amount: Double?
    var day: Int?
    var note: String = ""
    var auto: Bool = true
    var currency: String = StreetSettings.homeCurrency

    var trimmedFrom: String { from.trimmingCharacters(in: .whitespacesAndNewlines) }
    /// 来源永远有值（默认工资），所以只看金额与每月几号。
    var isComplete: Bool { (amount ?? 0) > 0 && day != nil }
}

/// 新建页上的两份草稿：各记各的，来回切档两份都留着、切回来还在。
struct BillNewDrafts: Equatable {
    var mode: BillNewMode = .bill
    var bill = BillDraft()
    var income = IncomeDraft()
}

/// 进账档掌柜那一句（稿图 193–196 · 204，UI-SPEC §3.26）：只有两种时候只说一句 ——
/// 没填齐（193 那句）、撞上同来源同一天在跑的一条（195 那句，压过一切）；填齐了、没撞上就拼：一种情况一句、都成立就都说、先后不变，
/// 最长四句：① 开头（开关开着「第一张 X 自动进钱庄…」/ 关着「X 那天我贴一张纸条问你…」）② 来源是工资、金库设了自动存才有
/// ③「现在不记账。」④ 第一张不落在这个月（这个月那天已经过了或就是今天）才有。字在 `BillCopy.incomeBubble`。
enum BillIncomeSay: Equatable {
    case empty
    case duplicate
    /// `first` 第一张的日子「12.01」；`auto` 开关开没开；`saves` 工资时金库设了的自动存（「£300 → 日本机票」，可以是空的；不是工资一律空）；
    /// `passed` 这个月那天已经过了或就是今天（`BillsModel.monthPassed`）。
    case compose(first: String, auto: Bool, saves: [String], passed: Bool)

    /// `duplicate`：同来源同一天已有一条在跑的（不论齐没齐）；`complete`：金额与每月几号齐了；`first`：第一张的日子（选了几号才有）。
    static func pick(duplicate: Bool, complete: Bool, first: String?, auto: Bool, saves: [String], passed: Bool) -> BillIncomeSay {
        if duplicate { return .duplicate }
        guard complete, let first else { return .empty }
        return .compose(first: first, auto: auto, saves: saves, passed: passed)
    }
}

/// 28 新建页进账档要画的一整页（从草稿拼；没填的格子是 nil，印占位字）。
struct BillIncomeForm: Equatable {

    /// 撞上的那一条：点了去改它（`id` = 那条模板）。
    struct Dup: Equatable {
        var id: UUID
        var label: String
        var small: String
    }

    var title: String
    var signIcon: String
    var signName: String
    var signSmall: String
    var source: IncomeSource
    var from: String?
    var amount: String?
    var day: String?
    var note: String?
    var auto: Bool
    var say: BillIncomeSay
    var bubble: STStripPart
    var duplicate: Dup?
    var canAdd: Bool

    @MainActor
    static func load(_ d: IncomeDraft, context: ModelContext, now: Date = StreetClock.now(),
                     lang: String = AppLanguage.current) -> BillIncomeForm {
        let code = BillFormat.code(d.currency)
        let first = d.day.map { BankKit.firstDue(day: $0, after: now) }
        let firstText = first.map(BillFormat.dot)
        // 来源和几号一选好就判，不等金额齐（和掌柜那头同一个判据：`IncomeEngine.runningFixedIncome`）。
        let hit = d.day.flatMap { IncomeEngine.runningFixedIncome(source: d.source, day: $0, context: context) }
        let complete = d.isComplete
        // 自动存只有来源是工资才说（开关开着关着都说）。
        let saves = (complete && hit == nil && d.source == .salary) ? BillsModel.incomeSaves(currency: code, context: context) : []
        let say = BillIncomeSay.pick(duplicate: hit != nil, complete: complete, first: firstText, auto: d.auto, saves: saves,
                                     passed: first.map { BillsModel.monthPassed(first: $0, now: now) } ?? false)
        let from = d.trimmedFrom
        return BillIncomeForm(
            title: BillCopy.newTitle(lang),
            signIcon: "swap",
            signName: BillCopy.bank(lang),
            signSmall: BillCopy.incomeSignSmall(lang),
            source: d.source,
            from: from.isEmpty ? nil : from,
            amount: d.amount.map { "+" + BillFormat.exact($0, code) },
            day: d.day.flatMap { day in firstText.map { BillCopy.incomeDayValue(day: day, first: $0, lang: lang) } },
            note: TransactionManager.normalizedNote(d.note),
            auto: d.auto,
            say: say,
            bubble: BillCopy.incomeBubble(say, lang: lang),
            duplicate: hit.map { BillsModel.duplicateRow($0, lang: lang) },
            canAdd: complete && hit == nil)
    }
}

// MARK: - 38 删一条

struct DeleteBillModel: Equatable {
    var id: UUID
    var title: String
    var sub: String
    var lines: [BillLine]

    static func load(_ bill: RecurringTemplate, context: ModelContext, lang: String = AppLanguage.current) -> DeleteBillModel {
        let income = BillsModel.isIncome(bill)
        let posted = BillsModel.posted(bill, context: context)
        // 「照样有」说的是已打的小票所在的那家店：都在一家就说那家，否则说账单现在记的那家。
        let shop = income ? BillCopy.bank(lang)
            : (posted.shops.count == 1 ? BillsModel.shopLabel(posted.shops[0], context: context, lang: lang)
                                       : BillsModel.shopLabel(bill.categoryName, context: context, lang: lang))
        let lines = BillCopy.deleteLines(printed: posted.count, shop: shop, day: BillsModel.anchorDay(bill),
                                         countsInPower: bill.countsInPower, income: income, lang: lang)
        return DeleteBillModel(id: bill.id, title: BillCopy.deleteTitle(name: bill.merchant, lang: lang),
                               sub: BillCopy.deleteSub(lang), lines: lines.map { BillLine(k: $0.0, v: $0.1) })
    }
}

// MARK: - 50 打这张

struct DueBillModel: Equatable {

    var id: UUID
    var title: String
    var sub: String
    var currency: String
    var box: String
    var chips: [BillChip]
    var lines: [BillLine]
    /// 金额框预填：上回的数（没打过 = 模板金额）。
    var prefill: Double

    static func load(_ bill: RecurringTemplate, context: ModelContext, lang: String = AppLanguage.current) -> DueBillModel {
        load(BillsEngine.note(for: bill, context: context), context: context, lang: lang)
    }

    static func load(_ note: DueNote, context: ModelContext, lang: String = AppLanguage.current) -> DueBillModel {
        let bill = note.bill
        let code = BillFormat.code(bill.currency)
        let income = BillsModel.isIncome(bill)
        let shop = income ? BillCopy.bank(lang) : BillsModel.shopLabel(bill.categoryName, context: context, lang: lang)
        var chips = [BillChip(id: "last", label: BillCopy.lastChip(BillFormat.compact(note.lastAmount, code), lang: lang),
                          value: note.lastAmount)]
        for (i, amount) in note.previousAmounts.enumerated() where i < note.previousDates.count {
            chips.append(BillChip(id: "prev\(i)",
                              label: BillCopy.monthChip(BillFormat.compact(amount, code),
                                                        month: BillFormat.month(note.previousDates[i], lang: lang)),
                              value: amount))
        }
        // 平均只在有往前几回时给（只有上回一个数时它就是上回）。印整数、点了也填整数：稿图 62 / 58 / 71 的平均 63.67 印「平均 £64」。
        if !note.previousAmounts.isEmpty {
            let average = MoneyRounding.round(note.average, decimals: 0)
            chips.append(BillChip(id: "avg", label: BillCopy.averageChip(BillFormat.whole(average, code), lang: lang),
                                  value: average))
        }
        let next = BillsEngine.advance(bill, from: bill.nextDueDate)
        let lines = BillCopy.dueLines(shop: shop, countsInPower: bill.countsInPower, income: income, askFirst: bill.askFirst,
                                      next: BillFormat.dot(next), lang: lang)
        return DueBillModel(
            id: bill.id,
            title: BillCopy.dueTitle(merchant: bill.merchant, note: bill.note),
            sub: BillCopy.dueSub(day: BillsModel.anchorDay(bill), askFirst: bill.askFirst, shop: shop,
                                 last: BillFormat.exact(note.lastAmount, code), lang: lang),
            currency: code,
            box: BillCopy.thisTimeBox(BillFormat.boxCurrency(code), lang: lang),
            chips: chips,
            lines: lines.map { BillLine(k: $0.0, v: $0.1) },
            prefill: note.lastAmount)
    }
}
