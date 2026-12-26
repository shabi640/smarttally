//
//  AssistantReadToolsMore+Bank.swift
//  finance · v7 AI 接口批 · get_bank（单元 B4；规格 1264–1313 行）
//
//  钱庄四个柜台：欠条、报销、金库、进账。数全部出自钱庄页（20 / 42 / 43）读的引擎函数：
//  · 欠条 / 报销：`IOUEngine.owedToMe` / `iOwe` / `summary(currency:)` / `allRows(asOf:)` / `repayments(moneyIn:in:)`；
//  · 金库：`VaultEngine.total` / `goals` / `progress` / `monthFlow` / `previousMonthFlow`；
//  · 进账：`IncomeEngine.monthIncome` / `previousMonthIncome` / `rows(currency:in:)` / `nextPayday`。
//  口径 `basis: "per_iou"`：欠条逐张算剩余（钱庄页那一套）。W10（RULINGS H3-91）起街尾招牌、`get_overview.bank` 也是这一套，
//  都取 `IOUEngine.summary`（原来招牌按人 × 币种轧净、口径名 `per_person`，已经没有了）。
//  钱庄页黑块里「别人欠我」含等报销的垫付（20 屏「公司〔报销〕」那一行），所以 `owed_to_me` 含 `claims`，`summary.claims_in_owed` 点明。
//  `show: true`：钱庄的问话用现成的钱庄答案卡 `KeeperBankAnswers.reply`，经展示出口摆；不跳页面。按「某一天的账」(`as_of`) 没有对应的卡 ⇒ `shown: false`。
//  第四轮 W2（审查清单）：
//  · B10-4：带 `as_of` 时只出那一天结束时的欠条与报销；金库余额、本期进账、下次发薪、本期报销到账这几个「现在 / 本期」的数不出
//    （原来混在同一份返回里，模型会当成那一天的数）。
//  · A6：金库存取那一格的键从 `in` / `out` 改成 `to_vault` / `from_vault`，和小票行的 `dir`（`in` = 钱到了我这儿）不打架。
//  · B9：`limit` 的上限 = 平常长短的行在 700 字符里放得下的行数（`maxRows`，量法见 W2-NOTES）；说明里写的是同一个数。
//  第四轮 W8（审查清单 B3；总控追加）：
//  · 摘要多两格 `got_back` / `paid_back`：这一期（或上一期）收回来的（别人还我 + 报销到账）/ 我还出去的 —— 钱庄页黑块那句
//    「本月收回 £24 · 还了 £200」（`BankCopy.iouBlock`，数出自 `IOUEngine.summary` 的 `received` / `repaid`，同一个 `repaymentRows`）。
//    这里按币种逐个给（主币种一定给，别的币种这一期有才给），带 `as_of` 时不出（同 B10-4）。
//  · 欠条与报销的每一行多一格 `repaid`：已经还了多少（`IOURow.repaid`，= 原数 − 还剩，最小货币单位；欠条弹层那句「还了 £200」同一个数），
//    一分没还的不出 —— 对方实测模型会自己拿 orig − left 减出「已还」，这一格给了就不用减。
//  第四轮 W10 跟进二（真模型带账本跑钱庄查数 45 句，`docs/v7/ai/win/data/mac-bank-asks-45-20261114.jsonl`）：
//  · 金库：目标原来最多 5 个、再被字符上限截到 4 个，`limit` 不管用、没有按名字找 ⇒ 存满的那个可能根本不在返回里。
//    改成不给 `limit` 就全列（三个以上一律短行 `briefGoal`，按个数定、不按字符长短，中英一个样；真放不下才少列，没列的名字进 `more_goals`）；
//    给了 `limit` 就只列前几个；存到了的目标名字另进不截的 `reached`；
//    多一格 `goal`（目标名，认法照 `person`：`BankKit.personKey` 整名相等），对不上回 not_found 带候选。存满照金库页（`BankCopy.goalCard`）的判法出 `done`。
//  · 欠条：`by_person` 不再跟着 `limit` / 前三名截（`limit` 只管 `rows`），别的币种的人也在（带 `cur`）；字符上限 700 → 1,800（`AssistantToolTypes`），
//    合计永远给全；放不下时先少给明细行（`more_rows`），行都给不了才少给人（`more_people`）—— 合计 > 人名 > 明细行（总控 11-14 定）。
//    急修：700 字符时 by_person 全列把 limit 99 的行挤成 0 行，上限给够之后夹具上「5 行 + 全部人名 + 合计」都放得下。
//  · 点了人、一张都没有时分开说：那时（或那个方向）从来没有过 ⇒ `never: true`（`as_of` 时那人后来才有欠条，另给 `first_iou` 第一张的日子）；
//    有过、都结清了 ⇒ `settled: true`（原来两种都回 `settled`，cat-1526 模型照着说「已经全部结清」）。
//  N5（稿图 94）：多一格 `dir`（`owed_to_me` / `i_owe`，规格没有，在 build-tools.py 的 EXTRA_PARAMS 加的）只看一个方向的欠条；
//  `dir: i_owe` + `show: true`（「我还欠谁钱」）摆 `KeeperIOUOweCard` —— 标题「IOU · 我欠别人」、一张欠条一行带「我欠」；
//  `dir: owed_to_me` 摆的照旧是 84 那张。两个方向各算各的，不相抵。
//

import Foundation
import SwiftData

struct AssistantToolGetBank: AssistantTool {
    static let toolName = AssistantToolName.getBank
    var name: AssistantToolName { Self.toolName }

    enum Section: String { case summary, ious, claims, vault, income }
    enum PeriodChoice: String { case thisPeriod = "this_period", lastPeriod = "last_period" }
    enum DirChoice: String { case owedToMe = "owed_to_me", iOwe = "i_owe" }

    static let maxRows = 5

    var presenter: (any AssistantAnswerPresenting)? = nil

    func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult {
        let lang = ctx.lang
        if let bad = AssistantNumbers.requireObject(input, lang) { return bad }
        let section: Section, period: PeriodChoice
        switch AssistantMore.choice(input, "section", Section.self, lang: lang) {
        case .failure(let e): return .failed(e)
        case .success(let s): section = s ?? .summary
        }
        switch AssistantMore.choice(input, "period", PeriodChoice.self, lang: lang) {
        case .failure(let e): return .failed(e)
        case .success(let p): period = p ?? .thisPeriod
        }
        let dir: DirChoice?
        switch AssistantMore.choice(input, "dir", DirChoice.self, lang: lang) {
        case .failure(let e): return .failed(e)
        case .success(let d): dir = d
        }
        let limit: Int
        switch AssistantMore.limit(input, defaultRows: AssistantLimits.readDefaultRows, maxRows: Self.maxRows, lang: lang) {
        case .failure(let e): return .failed(e)
        case .success(let n): limit = n
        }
        guard let show = AssistantNumbers.showFlag(input) else {
            return AssistantMore.invalid("show 要是 true 或 false。", "show must be true or false.", lang)
        }
        let person: String?
        switch AssistantMore.text(input, "person", lang: lang) {
        case .failure(let e): return .failed(e)
        case .success(let p): person = p
        }
        let goal: String?
        switch AssistantMore.text(input, "goal", lang: lang) {
        case .failure(let e): return .failed(e)
        case .success(let g): goal = g
        }
        // 金库：给了 limit 才按它截目标（不给 = 全列，放得下的话）；别的柜台的 limit 照旧（默认 3）。
        let goalLimit: Int? = input["limit"] == nil ? nil : limit
        var asOfDay: Date?
        if let raw = input["as_of"] {
            guard let text = raw.stringValue, let day = AssistantMore.date(text) else {
                return AssistantMore.invalid("as_of 要是 YYYY-MM-DD 的日期。", "as_of must be a YYYY-MM-DD date.", lang)
            }
            asOfDay = day
        }
        // 点了人而没点柜台 = 看欠条；人只配欠条。
        var section2 = section
        if person != nil {
            if section == .summary { section2 = .ious }
            guard section2 == .ious else {
                return AssistantMore.invalid("person 只能配 ious 用。", "person only goes with section ious.", lang)
            }
        }
        // 点了方向而没点柜台 = 看欠条；方向只配欠条。
        if dir != nil {
            if section2 == .summary { section2 = .ious }
            guard section2 == .ious else {
                return AssistantMore.invalid("dir 只能配 ious 用。", "dir only goes with section ious.", lang)
            }
        }
        // 点了目标而没点柜台 = 看金库；目标只配金库。
        if goal != nil {
            if section2 == .summary { section2 = .vault }
            guard section2 == .vault else {
                return AssistantMore.invalid("goal 只能配 vault 用。", "goal only goes with section vault.", lang)
            }
        }
        if asOfDay != nil, section2 == .vault || section2 == .income {
            return AssistantMore.invalid("as_of 只能看欠条和报销。", "as_of only works for IOUs and claims.", lang)
        }

        let built: Result<AssistantJSON, AssistantToolError> = AssistantNumbers.reading(at: ctx.now) {
            Self.build(section: section2, period: period, limit: limit, person: person, asOfDay: asOfDay, dir: dir,
                       goal: goal, goalLimit: goalLimit, ctx: ctx)
        }
        switch built {
        case .failure(let e): return .failed(e)
        case .success(let value):
            var out = value
            if show {
                let sink = presenter ?? ctx.services.presenter
                var shown = false
                if asOfDay == nil {
                    shown = AssistantNumbers.reading(at: ctx.now) {
                        Self.present(section: section2, period: period, person: person, dir: dir, goal: goal, out: sink, ctx: ctx)
                    }
                }
                if case .object(var o) = out { o["shown"] = .bool(shown); out = .object(o) }
            }
            return .ok(out)
        }
    }

    // MARK: - 取数

    /// 一张欠条账（现在的，或某一天结束时的）。
    struct Book {
        var owed: [IOURow]
        var owe: [IOURow]
        var asOf: Date?
        var all: [IOURow] { owed + owe }
        var claims: [IOURow] { owed.filter { $0.kind == .claim } }
    }

    @MainActor
    static func book(asOfDay: Date?, ctx: AssistantToolContext) -> Book {
        // 某一天结束时 = 第二天 00:00 之前；还没过完（含今天及以后）= 照现在答（掌柜问账同一个规矩）。
        if let day = asOfDay,
           let cutoff = StreetClock.calendar.date(byAdding: .day, value: 1, to: day), cutoff <= ctx.now {
            let open = IOUEngine.allRows(asOf: cutoff, context: ctx.modelContext).filter { $0.settledAt == nil && $0.amount > 0 }
            return Book(owed: open.filter { $0.direction == .owedToMe }, owe: open.filter { $0.direction == .iOwe }, asOf: cutoff)
        }
        return Book(owed: IOUEngine.owedToMe(context: ctx.modelContext), owe: IOUEngine.iOwe(context: ctx.modelContext), asOf: nil)
    }

    @MainActor
    static func build(section: Section, period: PeriodChoice, limit: Int, person: String?, asOfDay: Date?,
                      dir: DirChoice? = nil, goal: String? = nil, goalLimit: Int? = nil,
                      ctx: AssistantToolContext) -> Result<AssistantJSON, AssistantToolError> {
        var book = Self.book(asOfDay: asOfDay, ctx: ctx)
        switch dir {
        case .owedToMe?: book.owe = []
        case .iOwe?: book.owed = []
        case nil: break
        }
        switch section {
        case .summary:
            return .success(["summary": summary(book, period: period, ctx: ctx)])
        case .ious:
            return iousBlock(book, person: person, limit: limit, dir: dir, ctx: ctx).map { ["ious": $0] }
        case .claims:
            return .success(["claims": claimsBlock(book, period: period, limit: limit, ctx: ctx)])
        case .vault:
            return vaultBlock(period: period, goal: goal, limit: goalLimit, ctx: ctx).map { ["vault": $0] }
        case .income:
            return .success(["income": incomeBlock(period: period, limit: limit, ctx: ctx)])
        }
    }

    static func periodRange(_ period: PeriodChoice, now: Date) -> Range<Date> {
        let this = BankKit.periodRange(containing: now, billingDay: StreetSettings.billingDay)
        guard period == .lastPeriod else { return this }
        return BankKit.periodRange(containing: this.lowerBound.addingTimeInterval(-1), billingDay: StreetSettings.billingDay)
    }

    // MARK: summary

    @MainActor
    static func summary(_ book: Book, period: PeriodChoice, ctx: AssistantToolContext) -> AssistantJSON {
        let home = E2Ledger.homeCurrency
        let context = ctx.modelContext
        let codes = AssistantMore.orderedCurrencies(book.all.map(\.currency) + [home], home: home)

        // 欠条两边：现在 = 钱庄页黑块那一份（`IOUEngine.summary`）；某一天结束时 = 那一刻的账逐币种求和（同一个 `BankKit.sum`）。
        var owed: [(cur: String, total: Double, n: Int?)] = []
        var owe: [(cur: String, total: Double, n: Int?)] = []
        for code in codes {
            if book.asOf == nil {
                let s = IOUEngine.summary(currency: code, context: context, now: ctx.now)
                owed.append((code, s.owedToMe, s.owedCount))
                owe.append((code, s.iOwe, s.iOweCount))
            } else {
                let o = book.owed.filter { $0.currency == code }, e = book.owe.filter { $0.currency == code }
                owed.append((code, BankKit.sum(o.map(\.amount), code), o.count))
                owe.append((code, BankKit.sum(e.map(\.amount), code), e.count))
            }
        }
        let claimRows = book.claims
        let claims = codes.map { code -> (cur: String, total: Double, n: Int?) in
            let mine = claimRows.filter { $0.currency == code }
            return (code, BankKit.sum(mine.map(\.amount), code), mine.count)
        }
        // 金库、进账：本期 / 上期（钱庄页 43 / 42 的数）。按某一天看（`as_of`）时不出：它们是「现在 / 本期」的数，不是那一天的（B10-4）。
        let current = book.asOf == nil
        let vault = current ? vaultTotals(ctx: ctx).map { (cur: $0.cur, total: $0.total, n: Int?.none) } : []
        let flow = repaymentTotals(period: period, ctx: ctx)          // 按某一天看时不出（下面 `current`）
        let income = current ? incomeTotals(period: period, ctx: ctx).map { (cur: $0.cur, total: $0.total, n: Int?.none) } : []
        return .compact([("basis", .string(AssistantBasis.perIOU.rawValue)),
                         ("owed_to_me", AssistantMore.totals(owed)),
                         ("i_owe", AssistantMore.totals(owe)),
                         ("claims", AssistantMore.totals(claims)),
                         ("claims_in_owed", claimRows.isEmpty ? nil : .bool(true)),
                         ("got_back", current ? AssistantMore.totals(flow.gotBack) : nil),
                         ("paid_back", current ? AssistantMore.totals(flow.paidBack) : nil),
                         ("vault", current ? AssistantMore.totals(vault) : nil),
                         ("income_period", current ? AssistantMore.totals(income) : nil),
                         ("next_payday", current ? IncomeEngine.nextPayday(context: context).map(AssistantMore.day) : nil)])
    }

    /// 这一期（或上一期）收回 / 还出，按币种（钱庄页黑块那句「本月收回 £24 · 还了 £200」的数：`IOUEngine.repayments` =
    /// `IOUEngine.summary` 的 `received` / `repaid` 同一个 `repaymentRows`；收回里含报销到账）。
    /// 每一格各自：主币种一定给（0 也给），别的币种这一格这一期有才给（摘要没有裁剪，币种多的人别让两格 0 撑长它）。
    @MainActor
    static func repaymentTotals(period: PeriodChoice, ctx: AssistantToolContext)
    -> (gotBack: [(cur: String, total: Double, n: Int?)], paidBack: [(cur: String, total: Double, n: Int?)]) {
        let home = E2Ledger.homeCurrency
        let range = periodRange(period, now: ctx.now)
        func sums(_ rows: [IOURow]) -> [(cur: String, total: Double, n: Int?)] {
            AssistantMore.orderedCurrencies(rows.map(\.currency) + [home], home: home).map { code in
                (cur: code, total: BankKit.sum(rows.filter { $0.currency == code }.map(\.amount), code), n: Int?.none)
            }
        }
        return (sums(IOUEngine.repayments(moneyIn: true, in: range, context: ctx.modelContext)),
                sums(IOUEngine.repayments(moneyIn: false, in: range, context: ctx.modelContext)))
    }

    /// 一张欠条 / 报销已经还了多少（`IOURow.repaid`，钱庄页那句「还了 £200」的同一个数）；一分没还 = nil（不出这一格）。
    static func repaidJSON(_ r: IOURow) -> AssistantJSON? {
        BankKit.minor(r.repaid, r.currency) > 0 ? AssistantNumbers.money(r.repaid, r.currency) : nil
    }

    /// 金库每个币种存着多少：主币种一定给（0 也给），别的币种有存取才给。
    @MainActor
    static func vaultTotals(ctx: AssistantToolContext) -> [(cur: String, total: Double)] {
        let home = E2Ledger.homeCurrency
        let codes = AssistantMore.orderedCurrencies(VaultEngine.allDeposits(context: ctx.modelContext).map(\.currencyCode) + [home], home: home)
        return codes.map { ($0, VaultEngine.total(currency: $0, context: ctx.modelContext)) }
    }

    /// 本期 / 上期每个币种的进账：主币种一定给，别的币种这一期有进账才给。
    @MainActor
    static func incomeTotals(period: PeriodChoice, ctx: AssistantToolContext) -> [(cur: String, total: Double)] {
        let home = E2Ledger.homeCurrency
        let codes = incomeCurrencies(in: periodRange(period, now: ctx.now), context: ctx.modelContext) + [home]
        return AssistantMore.orderedCurrencies(codes, home: home).map { code in
            switch period {
            case .thisPeriod: return (code, IncomeEngine.monthIncome(currency: code, context: ctx.modelContext, now: ctx.now))
            case .lastPeriod: return (code, IncomeEngine.previousMonthIncome(currency: code, context: ctx.modelContext, now: ctx.now))
            }
        }
    }

    /// 这个区间里有进账的币种（只为知道要问引擎哪几个币种）。
    @MainActor
    static func incomeCurrencies(in range: Range<Date>, context: ModelContext) -> [String] {
        let raw: String? = LedgerEntryKind.income.rawValue
        let lo = range.lowerBound, hi = range.upperBound
        let rows = (try? context.fetch(FetchDescriptor<Transaction>(
            predicate: #Predicate { $0.entryKind == raw && $0.date >= lo && $0.date < hi }))) ?? []
        return rows.map(\.currencyCode)
    }

    // MARK: ious

    @MainActor
    static func iousBlock(_ book: Book, person: String?, limit: Int, dir: DirChoice? = nil,
                          ctx: AssistantToolContext) -> Result<AssistantJSON, AssistantToolError> {
        let lang = ctx.lang
        let home = E2Ledger.homeCurrency
        var owed = book.owed, owe = book.owe
        if let person {
            let key = BankKit.personKey(person)
            func theirs(_ rows: [IOURow]) -> [IOURow] { rows.filter { $0.kind != .claim && BankKit.personKey($0.merchant) == key } }
            let known = IOUEngine.people(context: ctx.modelContext)
            guard known.contains(where: { BankKit.personKey($0) == key }) else {
                return .failure(AssistantToolError(.notFound, L("账上没有叫「\(person)」的人。", "There's nobody called \"\(person)\" in the IOUs.", lang),
                                                   candidates: known.prefix(AssistantLimits.maxCandidates).map { ["who": .string($0)] }))
            }
            owed = theirs(owed)
            owe = theirs(owe)
        }
        let rows = owed + owe
        guard !rows.isEmpty else {
            guard let person else { return .success(.compact([("basis", .string(AssistantBasis.perIOU.rawValue)), ("count", 0)])) }
            // 点了人、一张挂着的都没有：分开「有过、都结清了」（钱庄页上它也不在两张单子里）和「那时 / 这个方向从来没有过」。
            let key = BankKit.personKey(person)
            let side: IOURow.Direction? = dir.map { $0 == .iOwe ? .iOwe : .owedToMe }
            func theirs(_ list: [IOURow], _ d: IOURow.Direction?) -> [IOURow] {
                list.filter { $0.kind != .claim && BankKit.personKey($0.merchant) == key && (d == nil || $0.direction == d) }
            }
            let everRows = IOUEngine.allRows(context: ctx.modelContext)
            let thenRows = book.asOf.map { IOUEngine.allRows(asOf: $0, context: ctx.modelContext) } ?? everRows
            let now = theirs(everRows, side)
            let then = theirs(thenRows, side)
            // W10 跟进三：点了方向、这个方向一张挂着的都没有时，把另一个方向的情形顺手回出来（`other_dir`）——
            // 原来只回 settled / never，模型把「这个方向没有」说成「和这个人没有欠条」，其实是反方向挂着。
            // 挂着几张（`count`）+ 按币种分开的合计（`total`，不相加）；有过、都结清了 ⇒ `count: 0, settled: true`；从来没有过 ⇒ 不出这一格。
            // 「挂着」的口径同 `book`：现在 = 钱庄页那两张单子；`as_of` = 那一天结束时还没还清的。
            var other: AssistantJSON?
            if let side {
                let o: IOURow.Direction = side == .iOwe ? .owedToMe : .iOwe
                let name = o == .owedToMe ? DirChoice.owedToMe.rawValue : DirChoice.iOwe.rawValue
                let open = theirs(book.asOf == nil ? (o == .owedToMe ? IOUEngine.owedToMe(context: ctx.modelContext)
                                                                      : IOUEngine.iOwe(context: ctx.modelContext))
                                                   : thenRows.filter { $0.settledAt == nil && $0.amount > 0 }, o)
                if !open.isEmpty {
                    let codes = AssistantMore.orderedCurrencies(open.map(\.currency), home: home)
                    let sums = codes.map { code -> (cur: String, total: Double, n: Int?) in
                        (code, BankKit.sum(open.filter { E2Ledger.code($0.currency) == code }.map(\.amount), code), nil)
                    }
                    other = .compact([("dir", .string(name)), ("count", .number(Double(open.count))), ("total", AssistantMore.totals(sums))])
                } else if !theirs(thenRows, o).isEmpty {
                    other = .compact([("dir", .string(name)), ("count", 0), ("settled", .bool(true))])
                }
            }
            if !then.isEmpty {
                return .success(.compact([("basis", .string(AssistantBasis.perIOU.rawValue)), ("count", 0), ("settled", .bool(true)),
                                          ("other_dir", other)]))
            }
            if let other {
                return .success(.compact([("basis", .string(AssistantBasis.perIOU.rawValue)), ("count", 0), ("other_dir", other)]))
            }
            let first = book.asOf == nil ? nil : now.map(\.date).min()
            return .success(.compact([("basis", .string(AssistantBasis.perIOU.rawValue)), ("count", 0), ("never", .bool(true)),
                                      ("first_iou", first.map(AssistantMore.day))]))
        }
        let ids = AssistantShortID.unique(rows.map(\.id), context: ctx.modelContext)
        let rowJSON: [AssistantJSON] = rows.prefix(limit).map { r in
            .compact([("id", .string(ids[r.id] ?? AssistantShortID.short(r.id))),
                      ("who", .string(AssistantMore.clip(KeeperBankCopy.who(r, lang)))),
                      ("dir", .string(r.direction == .owedToMe ? "owed_to_me" : "i_owe")),
                      ("left", AssistantNumbers.money(r.amount, r.currency)),
                      ("orig", AssistantNumbers.money(r.original, r.currency)),
                      ("repaid", repaidJSON(r)),
                      ("cur", .string(r.currency)),
                      ("date", AssistantMore.day(r.date)),
                      ("from_aa", r.kind == .split ? .bool(true) : nil),
                      ("claim", r.kind == .claim ? .bool(true) : nil)])
        }
        // 两边的合计（币种分开）与按人的名单（`KeeperBankAnswers.byPerson`：多的在前，报销那一栏的「谁」是公司）——
        // 名单不跟着 limit 截（W10 跟进二：问「谁」时名字要全，别的币种的人也在）。
        let codes = AssistantMore.orderedCurrencies(rows.map(\.currency), home: home)
        func side(_ list: [IOURow]) -> [(cur: String, total: Double, n: Int?)] {
            codes.compactMap { code in
                let mine = list.filter { $0.currency == code }
                return mine.isEmpty ? nil : (code, BankKit.sum(mine.map(\.amount), code), mine.count)
            }
        }
        var people: [AssistantJSON] = []
        for (dir, list) in [("owed_to_me", owed), ("i_owe", owe)] {
            for code in codes {
                for p in KeeperBankAnswers.byPerson(list.filter { $0.currency == code }, code: code, lang) {
                    people.append(["who": .string(AssistantMore.clip(p.name)), "dir": .string(dir), "cur": .string(code),
                                   "total": AssistantNumbers.money(p.total, code)])
                }
            }
        }
        // 合计（各币种的数与张数）永远给全、不进截断；放不下时先少给明细行（`more` + `more_rows` 还有几笔），
        // 行都给不了才少给人（`more_people` 还有几个）。理由（评测会话实测）：行少了模型看得见 `more`、只是答得不全；
        // 人名或合计少了，模型会把「没列出来」当成「没有」——那是答错。上限给够之后（`AssistantToolName.maxResultChars`），
        // 这个先后只在人很多的大账本上才起作用；剩下的按人（`person`）查或把 limit 调小分次拿。
        var shownRows = rowJSON, shownPeople = people
        let value = AssistantNumbers.fit(Self.toolName.maxResultChars, make: {
            .compact([("basis", .string(AssistantBasis.perIOU.rawValue)), ("count", .number(Double(rows.count))),
                      ("owed_to_me", AssistantMore.totals(side(owed))),
                      ("i_owe", AssistantMore.totals(side(owe))),
                      ("by_person", .array(shownPeople)),
                      ("more_people", people.count > shownPeople.count ? .number(Double(people.count - shownPeople.count)) : nil),
                      ("rows", .array(shownRows)),
                      ("more", rows.count > shownRows.count ? .bool(true) : nil),
                      ("more_rows", rows.count > shownRows.count ? .number(Double(rows.count - shownRows.count)) : nil)])
        }, trim: {
            if !shownRows.isEmpty { shownRows.removeLast(); return true }
            if !shownPeople.isEmpty { shownPeople.removeLast(); return true }
            return false
        })
        return .success(value)
    }

    // MARK: claims

    @MainActor
    static func claimsBlock(_ book: Book, period: PeriodChoice, limit: Int, ctx: AssistantToolContext) -> AssistantJSON {
        let home = E2Ledger.homeCurrency
        let rows = book.claims
        let ids = AssistantShortID.unique(rows.map(\.id), context: ctx.modelContext)
        let rowJSON: [AssistantJSON] = rows.prefix(limit).map { r in
            .compact([("id", .string(ids[r.id] ?? AssistantShortID.short(r.id))),
                      ("merchant", .string(AssistantMore.clip(r.merchant))),
                      ("left", AssistantNumbers.money(r.amount, r.currency)),
                      ("orig", AssistantNumbers.money(r.original, r.currency)),
                      ("repaid", repaidJSON(r)),
                      ("cur", .string(r.currency)),
                      ("date", AssistantMore.day(r.date))])
        }
        let codes = AssistantMore.orderedCurrencies(rows.map(\.currency) + [home], home: home)
        let totals = codes.map { code -> (cur: String, total: Double, n: Int?) in
            let mine = rows.filter { $0.currency == code }
            return (code, BankKit.sum(mine.map(\.amount), code), mine.count)
        }
        // 这一期（或上一期）已经到账的报销（钱庄页「收回来的」里 kind == .claim 的那几张，掌柜问「还有多少没报」同一份）。
        let range = periodRange(period, now: ctx.now)
        let received = IOUEngine.repayments(moneyIn: true, in: range, context: ctx.modelContext).filter { $0.kind == .claim }
        let receivedTotals = AssistantMore.orderedCurrencies(received.map(\.currency), home: home).map { code -> (cur: String, total: Double, n: Int?) in
            (code, BankKit.sum(received.filter { $0.currency == code }.map(\.amount), code), nil)
        }
        // 按某一天看（`as_of`）时不出本期到账：那是本期的数，不是那一天的（B10-4）。
        var shownRows = rowJSON, withReceived = book.asOf == nil
        return AssistantNumbers.fit(Self.toolName.maxResultChars, make: {
            .compact([("basis", .string(AssistantBasis.perIOU.rawValue)), ("count", .number(Double(rows.count))),
                      ("totals", AssistantMore.totals(totals)), ("rows", .array(shownRows)),
                      ("received", withReceived ? AssistantMore.totals(receivedTotals) : nil),
                      ("more", rows.count > shownRows.count ? .bool(true) : nil)])
        }, trim: {
            if !shownRows.isEmpty { shownRows.removeLast(); return true }
            if withReceived { withReceived = false; return true }
            return false
        })
    }

    // MARK: vault

    /// `goal` = 只看这一个目标（名字，认法照 `person`）；`limit` = 只列前几个（nil = 全列，放得下的话）。
    @MainActor
    static func vaultBlock(period: PeriodChoice, goal: String? = nil, limit: Int? = nil,
                           ctx: AssistantToolContext) -> Result<AssistantJSON, AssistantToolError> {
        let home = E2Ledger.homeCurrency
        let context = ctx.modelContext
        let all = VaultEngine.goals(context: context)            // 金库页的顺序（sortOrder、建的先后）
        let ids = AssistantShortID.short(all.map(\.id), among: all.map(\.id))
        var goals = all
        if let goal {
            let key = BankKit.personKey(goal)
            goals = all.filter { BankKit.personKey($0.name) == key }
            guard !goals.isEmpty else {
                return .failure(AssistantToolError(.notFound, L("金库里没有叫「\(goal)」的目标。", "There's no vault goal called \"\(goal)\".", ctx.lang),
                                                   candidates: all.prefix(AssistantLimits.maxCandidates).map { ["name": .string(AssistantMore.clip($0.name))] }))
            }
        }
        // 存到了：照金库页目标卡（`BankCopy.goalCard`）的判法 —— 盖过 completedAt，或者还差的是 0。
        func facts(_ g: VaultGoal) -> (p: (have: Double, left: Double, monthsToGo: Int?, segmentsOn: Int), code: String, done: Bool) {
            let p = VaultEngine.progress(g, context: context, now: ctx.now)
            let code = E2Ledger.code(g.currencyCode)
            return (p, code, g.completedAt != nil || BankKit.minor(p.left, code) == 0)
        }
        func fullGoal(_ g: VaultGoal) -> AssistantJSON {
            let (p, code, done) = facts(g)
            return .compact([("id", .string(ids[g.id] ?? AssistantShortID.short(g.id))),
                             ("name", .string(AssistantMore.clip(g.name))),
                             ("cur", .string(code)),
                             ("target", AssistantNumbers.money(g.target, code)),
                             ("saved", AssistantNumbers.money(p.have, code)),
                             ("left", AssistantNumbers.money(p.left, code)),
                             ("done", done ? .bool(true) : nil),
                             ("months_to_go", done ? nil : p.monthsToGo.map { .number(Double($0)) }),
                             ("auto_save", (g.autoSaveAmount ?? 0) > 0 && !done ? AssistantNumbers.money(g.autoSaveAmount ?? 0, code) : nil),
                             ("deadline", g.deadline.map(AssistantMore.day))])
        }
        // 短行：三个以上目标时一律用这种 —— 不带 id（改目标时 `propose_vault.goal` 收名字；要 id 就带 `goal` 再查一次，那时回整行），
        // 币种是主币种就不写；没存满给还差多少，存满了给 done。
        func briefGoal(_ g: VaultGoal) -> AssistantJSON {
            let (p, code, done) = facts(g)
            return .compact([("name", .string(AssistantMore.clip(g.name))),
                             ("cur", code == home ? nil : .string(code)),
                             ("target", AssistantNumbers.money(g.target, code)),
                             ("saved", AssistantNumbers.money(p.have, code)),
                             ("left", done ? nil : AssistantNumbers.money(p.left, code)),
                             ("done", done ? .bool(true) : nil)])
        }
        // 本期（或上期）存取：钱庄页 43 的「本月存 · 取」。
        let codes = AssistantMore.orderedCurrencies(VaultEngine.allDeposits(context: context).map(\.currencyCode) + [home], home: home)
        let flow: [AssistantJSON] = codes.compactMap { code in
            let f = period == .thisPeriod
                ? VaultEngine.monthFlow(currency: code, context: context, now: ctx.now)
                : VaultEngine.previousMonthFlow(currency: code, context: context, now: ctx.now)
            guard code == home || f.saved != 0 || f.withdrawn != 0 else { return nil }
            return ["cur": .string(code), "to_vault": AssistantNumbers.money(f.saved, code), "from_vault": AssistantNumbers.money(f.withdrawn, code)]
        }
        let listed = limit.map { Array(goals.prefix($0)) } ?? goals
        // 用哪种行只按**个数**定，不看字符长短（同一本账中英两种界面要一个样：原来按长短截，中文回 5 个、英文回 4 个）：
        // 两个以内整行，三个以上一律短行；短行还放不下（几十个目标、名字很长）才少列，没列的名字进 more_goals。
        var shown = listed.count, brief = listed.count > 2
        let totals = AssistantMore.totals(vaultTotals(ctx: ctx).map { (cur: $0.cur, total: $0.total, n: Int?.none) })
        // 存到了的目标名单（不截）：行被截掉也问得出「哪些存满了」。
        let reached = goals.filter { facts($0).done }.map { AssistantJSON.string(AssistantMore.clip($0.name)) }
        return .success(AssistantNumbers.fit(Self.toolName.maxResultChars, make: {
            let row: (VaultGoal) -> AssistantJSON = brief ? briefGoal : fullGoal
            let rest = goals.dropFirst(shown).map { AssistantJSON.string(AssistantMore.clip($0.name)) }
            return .compact([("total", totals),
                             ("goals", .array(listed.prefix(shown).map(row))), ("flow", .array(flow)),
                             ("reached", reached.isEmpty ? nil : .array(reached)),
                             ("more", rest.isEmpty ? nil : .bool(true)),
                             ("more_goals", rest.isEmpty ? nil : .array(Array(rest)))])
        }, trim: {
            // 两个整行都放不下（名字特长）先换短行，再少列。
            if !brief, shown > 0 { brief = true; return true }
            guard shown > 0 else { return false }
            shown -= 1
            return true
        }))
    }

    // MARK: income

    @MainActor
    static func incomeBlock(period: PeriodChoice, limit: Int, ctx: AssistantToolContext) -> AssistantJSON {
        let home = E2Ledger.homeCurrency
        let context = ctx.modelContext
        let range = periodRange(period, now: ctx.now)
        let before = BankKit.periodRange(containing: range.lowerBound.addingTimeInterval(-1), billingDay: StreetSettings.billingDay)
        let codes = AssistantMore.orderedCurrencies(incomeCurrencies(in: range, context: context) + [home], home: home)
        let total = incomeTotals(period: period, ctx: ctx).map { (cur: $0.cur, total: $0.total, n: Int?.none) }
        // 上一段：本期 → 上月（钱庄页「上月 £3,204」）；上期 → 再往前一期（同一个 `IncomeEngine.total`）。
        let prev = codes.map { code -> (cur: String, total: Double, n: Int?) in
            let t = period == .thisPeriod
                ? IncomeEngine.previousMonthIncome(currency: code, context: context, now: ctx.now)
                : IncomeEngine.total(IncomeEngine.rows(currency: code, in: before, context: context), currency: code)
            return (code, t, nil)
        }
        var rows: [Transaction] = []
        var bySource: [AssistantJSON] = []
        for code in codes {
            let mine = IncomeEngine.rows(currency: code, in: range, context: context)
            rows += mine
            var order: [String] = []
            var groups: [String: [Transaction]] = [:]
            for r in mine {
                if groups[r.category] == nil { order.append(r.category) }
                groups[r.category, default: []].append(r)
            }
            var ranked: [KeeperBankAnswers.Ranked] = []
            for (i, key) in order.enumerated() {
                let label = IncomeSource(rawValue: key)?.displayName(lang: ctx.lang) ?? key
                ranked.append(KeeperBankAnswers.Ranked(index: i, name: label, total: IncomeEngine.total(groups[key] ?? [], currency: code)))
            }
            for r in KeeperBankAnswers.Ranked.sorted(ranked, code: code) {
                bySource.append(["source": .string(r.name), "cur": .string(code), "total": AssistantNumbers.money(r.total, code)])
            }
        }
        rows.sort { $0.date != $1.date ? $0.date > $1.date : $0.createdAt > $1.createdAt }
        let rowJSON = AssistantRow.json(Array(rows.prefix(limit)), lang: ctx.lang)
        var shownRows = rowJSON, shownSources = Array(bySource.prefix(3))
        return AssistantNumbers.fit(Self.toolName.maxResultChars, make: {
            .compact([("total", AssistantMore.totals(total)), ("prev_total", AssistantMore.totals(prev)),
                      ("count", .number(Double(rows.count))),
                      ("by_source", .array(shownSources)),
                      ("next_payday", IncomeEngine.nextPayday(context: context).map(AssistantMore.day)),
                      ("rows", .array(shownRows)),
                      ("more", rows.count > shownRows.count ? .bool(true) : nil)])
        }, trim: {
            if limit > AssistantLimits.readDefaultRows, !shownSources.isEmpty { shownSources.removeLast(); return true }
            if !shownRows.isEmpty { shownRows.removeLast(); return true }
            if !shownSources.isEmpty { shownSources.removeLast(); return true }
            return false
        })
    }

    // MARK: - show: true

    /// 钱庄的问话 → 现成的钱庄答案卡（`KeeperBankAnswers.reply`，钱庄页 / 掌柜同一份）→ 展示出口。办成 = 摆了；掌柜只会说一句话（没有卡）= 没摆。
    @MainActor
    static func present(section: Section, period: PeriodChoice, person: String?, dir: DirChoice? = nil, goal: String? = nil,
                        out: any AssistantAnswerPresenting, ctx: AssistantToolContext) -> Bool {
        let bankPeriod: KeeperBankPeriod = period == .thisPeriod ? .thisPeriod : .lastPeriod
        let side: KeeperBankAsk.Side? = dir.map { $0 == .iOwe ? .iOwe : .owedToMe }
        // 「我还欠谁钱」（稿图 94）：一张欠条一行、带「我欠」的那张卡；一张都不欠就照旧走钱庄那张「你不欠谁的钱」。
        if section == .ious, person == nil, dir == .iOwe,
           let card = KeeperIOUOweCard.card(context: ctx.modelContext, now: ctx.now, lang: ctx.lang, home: StreetSettings.homeCurrency) {
            return out.showAnswer(card, tool: .getBank, view: "bank_ious_i_owe", filter: nil, count: card.receiptIDs.count,
                                  totals: [], ctx: ctx)
        }
        let ask: KeeperBankAsk
        switch section {
        case .summary: ask = .overview
        case .ious:
            if let person { ask = .iouPerson(name: person, side: side, period: nil) } else { ask = .iouTotals(side: side, period: nil) }
        case .claims: ask = .claims(merchant: nil, period: nil)
        case .vault: ask = .vault(goal: goal, period: period == .thisPeriod ? nil : bankPeriod, wantsLeft: false)
        case .income: ask = .income(source: nil, period: bankPeriod)
        }
        let env = KeeperBankAnswers.Env(context: ctx.modelContext, now: ctx.now, lang: ctx.lang, home: StreetSettings.homeCurrency)
        guard case .answer(let answer) = KeeperBankAnswers.reply(ask, env) else { return false }
        let card = KeeperChatMapper.answerParts(answer, lang: ctx.lang).card
        return out.showAnswer(card, tool: .getBank, view: "bank_\(section.rawValue)", filter: nil, count: answer.receiptIDs.count,
                              totals: [], ctx: ctx)
    }
}
