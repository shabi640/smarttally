//
//  AssistantPresenter.swift
//  finance · v7 AI 接口批 · 展示出口（契约 docs/v7/ai/AI-CONTRACTS.md §2.8；骨架由总控建，实现归单元 B1）
//
//  规格 §4.1「一个出口」：所有展示接口都经过这里 —— 把接口参数换成会话流里的一张卡；只有三类才换成
//  `router.go` / `router.push` / `router.present`（超过 20 张的「看全部」是用户自己点的、用户主动要去的页面 `show_page` /
//  `show_export`、帮助页 `show_help`）。每个方法返回一张「展示回执」（写那一句话需要的东西，不是数据），并记一笔展示日志。
//  走掌柜引擎那条路（端侧 / 规则 / 云端抽取）和走工具那条路，共用同一组函数。
//
//  铁律（规格 §4.1，B1 的单测逐条守）：
//  · 展示不写库：⛔ 不调 `generateIfDue`、收摊、补打账单这类维护函数；
//  · 跳页面用 `go` + `push` / `present`，⛔ 不走 `AppRouter.open(link)`（深链会清栈、收弹层）；
//  · 用户手上有活（开着弹层、栈顶是进店页）时不跳，回 `busy`；画在会话流里的卡是追加，不受这一条限制；
//  · 返回给模型的行最多 3 行；卡上展开的那 20 行是 App 自己画的，不经过模型；
//  · 每次展示成功往 `eval.presented` 追加 `{tool, surface, view, filter?, count?, totals?, at}`。
//
//  没有这一轮（`ctx.turn == nil`，无界面入口）：画在会话流里的几种照样回 `shown: true`、照样记日志，只是不画。
//  没有路由（`router == nil`）：要跳页面的几种回 `unavailable`（无界面入口要测跳页面，就给展示出口一个不挂界面的 `AppRouter()`）。
//
//  页面压在哪个频道上、35 个目的地怎么解析：`AssistantPageTargets.swift`。返回给模型的数怎么编：`AssistantPresentJSON.swift`。
//

import Foundation
import SwiftData

/// 展示回执里的 `surface`：画在会话流里，还是跳了页面 / 开了弹层。
enum AssistantSurface: String, Sendable {
    case chat, page
}

/// `show_page` 的目的地（规格 §4.3 的表，35 个；rawValue = 工具定义里 `page` 的取值，`AssistantToolCatalogTests` 对拍）。
/// 故意不开放的：合并页、删小票 / 删账单 / 关店的确认弹层、掌柜的确认弹层、深链里的 `close` 和 `mock`。
enum AssistantPage: String, CaseIterable, Sendable {
    case street, board, ledger, keeper
    case settings, search
    case shops, shop, newShop = "new_shop"
    case rules, rule
    case bills, bill
    case history
    case taxbox, warranties, warranty
    case items, widgets, about
    case bankIOUs = "bank_ious", bankIncome = "bank_income", bankVault = "bank_vault"
    case iou, claim
    case streetCurrency = "street_currency"
    case sheetPower = "sheet_power", sheetBillingDay = "sheet_billing_day"
    case sheetLimit = "sheet_limit", sheetDueBill = "sheet_due_bill"
    case sheetVaultSave = "sheet_vault_save", sheetIncomeAdd = "sheet_income_add", sheetNewGoal = "sheet_new_goal"
    case sheetReorderShops = "sheet_reorder_shops"
    case onboarding

    /// 要带对象 id 或名字的那几个（缺了回 `invalid`）。
    var needsID: Bool {
        switch self {
        case .shop, .rule, .bill, .iou, .claim, .warranty, .sheetLimit, .sheetDueBill, .sheetVaultSave: return true
        default: return false
        }
    }
}

/// `show_export` 的四种（规格 §4.4）。
enum AssistantExportKind: String, CaseIterable, Sendable {
    case csv, backupJSON = "backup_json", taxCSV = "tax_csv", taxPDF = "tax_pdf"
}

/// 卡上的数从哪来。生产用 `.live`（B2 的小票查询、A2 的三张卡的数）；单测换成假的（契约 §5.1：别人没写完的东西用最小替身顶上）。
struct AssistantPresentSource {
    var receipts: @MainActor (AssistantFilter, AssistantToolContext) -> AssistantReceiptHits
    var statement: @MainActor (_ period: String?, _ currency: String?, AssistantToolContext) -> KeeperStatementCardData?
    var trend: @MainActor (_ currency: String?, TrendShareMode, _ excludeFixed: Bool, AssistantToolContext) -> KeeperTrendCardData?
    var day: @MainActor (_ dayKey: String, AssistantToolContext) -> KeeperDayCardData?

    @MainActor static var live: AssistantPresentSource {
        AssistantPresentSource(
            receipts: { filter, ctx in AssistantReceiptQuery.run(filter, ctx: ctx) },
            statement: { period, currency, ctx in
                KeeperCardDataBuilder.statement(period: period, currency: currency, context: ctx.modelContext, now: ctx.now, lang: ctx.lang)
            },
            trend: { currency, share, excludeFixed, ctx in
                KeeperCardDataBuilder.trend(currency: currency, share: share, excludeFixed: excludeFixed,
                                            context: ctx.modelContext, now: ctx.now, lang: ctx.lang)
            },
            day: { dayKey, ctx in KeeperCardDataBuilder.day(dayKey: dayKey, context: ctx.modelContext, now: ctx.now, lang: ctx.lang) })
    }
}

@MainActor
final class AssistantPresenter {

    /// 壳的路由（`RootComposition.wire` 注入；没有 = 无界面，跳页面的那几种回 `unavailable`、卡照样记日志）。
    weak var router: AppRouter?
    /// 会话流（单测可以换一段）。卡摆在 `ctx.turn` 上；这一份只在「打开趋势」时回头找最近那张趋势卡的开关。
    var chat: KeeperChat = .shared
    /// 展示日志记到哪（`AssistantServices` 建的时候接上）。
    var eval: AssistantEvalState?
    /// 卡上的数从哪来。
    var source: AssistantPresentSource = .live

    init() {}

    // MARK: 屏幕状态

    /// 屏幕现在什么样（上下文头的 `screen`、`ref: on_screen`、busy 判据）。没有路由 = 空闲。
    func screenState() -> AssistantScreenState {
        guard let router else { return .idle }
        let top = router.path.last
        var receiptID: UUID?
        var paying = false
        if case .receipt(let id)? = top { receiptID = id }
        if case .shopPay? = top { paying = true }
        return AssistantScreenState(channel: router.channel,
                                    screen: top.map(AssistantPresenter.screenName) ?? router.channel.rawValue,
                                    hasSheet: router.sheet != nil || router.pendingSheet != nil,
                                    isPaying: paying,
                                    onScreenReceiptID: receiptID)
    }

    /// 用户手上有活（规格 §4.1）：开着一张弹层，或者栈顶是进店页。
    var isBusy: Bool { screenState().isBusy }

    /// 一页的名字：`STRoute.debugName`（「14 · receipt」）去掉稿图编号。
    static func screenName(_ route: STRoute) -> String {
        let name = route.debugName
        guard let dot = name.range(of: " · ") else { return name }
        return String(name[dot.upperBound...]).split(separator: " ").first.map(String.init) ?? name
    }

    // MARK: - 画在会话流里的几种

    /// `show_receipts`：会话流里一张答案卡（3 行，可展开到 20 行；超过 20 张卡底多一颗「看全部 N 张」→ 搜索页带筛选）。
    /// 回执：`{shown, surface: "chat", view: "receipts", title, count, totals, by_dir?, basis: "search_net", rows ≤3, more, handle}`。
    /// 行的金额是正数、方向在 `dir`；命中里两个方向都有时多一格 `by_dir`（第四轮 W2，审查清单 A6；见 `AssistantRow` / `AssistantReceiptHits.byDir`）。
    func showReceipts(_ filter: AssistantFilter, ctx: AssistantToolContext) -> AssistantToolResult {
        let lang = ctx.lang
        let hits = source.receipts(filter, ctx)
        let totals = hits.totals.map { AssistantMoneyTotal(cur: $0.cur, total: $0.total) }
        let summary = filter.title(lang: lang, now: ctx.now)
        let title = AssistantPresentCopy.clip(summary.isEmpty ? AssistantPresentCopy.receiptsFallbackTitle(lang) : summary, 40)
        // 按方向拆开的那一份只算这一次（第四轮 W12 · RULINGS H4-97）：卡上分开印的几栏、返回里的 `by_dir`、展示日志都是它。
        let byDir = hits.byDir
        let byDirJSON = AssistantDirTotal.object(byDir)
        if let turn = ctx.turn {
            turn.add(.answer(answerCard(hits: hits, totals: totals, byDir: byDir, title: title, filter: filter, ctx: ctx)))
        }
        let handle = ctx.services.handles.put(filter, now: ctx.now)
        record(.showReceipts, .chat, "receipts", filter: filter.json, count: hits.count, totals: totals, byDir: byDirJSON, ctx: ctx)
        let rows = AssistantRow.json(Array(hits.rows.prefix(AssistantLimits.readDefaultRows)), lang: lang)
        // `by_dir` 有就一定带上，放不下 3 行时少给行（第四轮 W12）。原来（W2）宁可不带它也要多给一行 —— 那时卡上印的是净额；
        // 现在卡上分开印两个方向，模型手里要是只有 `totals` 的净额，它那句话就和卡对不上（同 `find_receipts` 的裁法那一半已不适用：那个接口不摆卡）。
        // `optionalKeys` 只在一行都不剩还放不下时才去掉它（`AssistantPresentJSON.fit` 先删行）。
        return .ok(AssistantPresentJSON.fit(AssistantPresentJSON.head(.chat, "receipts") + [
                                                ("title", .string(title)),
                                                ("count", .number(Double(hits.count))),
                                                ("totals", .array(AssistantPresentJSON.plainTotals(totals))),
                                                ("by_dir", byDirJSON),
                                                ("basis", .string(AssistantBasis.searchNet.rawValue)),
                                                ("rows", .array(rows)),
                                                ("handle", .string(handle))],
                                            limit: AssistantToolName.showReceipts.maxResultChars, rowsKey: "rows", optionalKeys: ["by_dir"],
                                            total: hits.count))
    }

    /// 答案卡：小标题 = 筛选摘要；大数 = 第一个币种（主币种在前）的合计；一句 =「N 张 · 全在这儿 / 新的在上」；
    /// 命中的行里有负数（退款、进账抵减）才印口径小字；超过 20 张卡底右边「看全部 N 张 ›」→ 账本频道的搜索页带同一组筛选。
    /// 钱两个方向都有时（`byDir` 不空，第四轮 W12 · RULINGS H4-97 · 稿图 174）：黑块里分开印几栏（`AssistantAnswerSplit`），
    /// 不印带符号相加的大数、不印口径小字；那一句照旧留在模型里（不上屏），卡底、小票、「看全部」都不变。
    /// 别的币种（第五轮 R5A · 稿图 187 / 188，`AssistantAnswerCurrencies.receiptsCard`）：大数和那一句的张数只算主币种；别的币种不再接在那一句后面，
    /// 单起一行（稿图 187「另有 €40 · 1 张」；分栏的卡写在栏下，188「另有 ¥5,000 · 1 笔」）；下面的行主币种在前、别的币种排在后面（截前 20 行之前先排，
    /// 主币种的行先占位）。欠条那两栏的卡（190）小标题换成「IOU · 11 月新挂的」（`AssistantAnswerSplit.iouTitle`；返回里的 `title` 不变）。
    private func answerCard(hits: AssistantReceiptHits, totals: [AssistantMoneyTotal], byDir: [AssistantDirTotal], title: String,
                            filter: AssistantFilter, ctx: AssistantToolContext) -> KeeperAnswerCardModel {
        let lang = ctx.lang
        let split = AssistantAnswerSplit.make(rows: hits.rows, byDir: byDir, lang: lang)
        let currencies = AssistantAnswerCurrencies.receiptsCard(rows: hits.rows, totals: totals, split: split != nil)
        let countText = AssistantPresentCopy.receiptCount(currencies.mainCount, lang)
        var parts = [countText]
        if let tail = AssistantPresentCopy.receiptsTail(count: hits.count, byAmount: filter.sort == .amountDesc, lang) { parts.append(tail) }
        // 「看全部」只在搜索页摆得出同一份筛选时给（第四轮 W8）：几家店一起 / 除了几家 / 标记都要有，搜索页没有对应的芯片，
        // 点过去张数会比卡上多 —— 这几种不给（`AssistantFilter.searchPageExact`；`get_spending` 自己那张卡同理）。
        let more: KeeperCardLink? = hits.count > AssistantLimits.readMaxRows && filter.searchPageExact
            ? KeeperCardLink(KeeperChatCopy.seeAll(hits.count, lang), .route(.search(filter.searchFilterState(now: ctx.now)), channel: .ledger))
            : nil
        return KeeperAnswerCardModel(k: AssistantAnswerSplit.iouTitle(split, filter: filter, now: ctx.now, lang: lang) ?? title.uppercased(),
                                     big: split == nil ? totals.first.map { STMoney.exact($0.total, $0.cur) } : nil,
                                     text: KeeperSay(parts.joined(separator: " · "), bold: [countText]),
                                     note: split == nil && hits.rows.contains { $0.amount < 0 } ? AssistantPresentCopy.searchBasisNote(lang) : nil,
                                     receiptIDs: currencies.rows.prefix(AssistantLimits.readMaxRows).map(\.id),
                                     total: hits.count,
                                     more: more,
                                     split: split,
                                     others: currencies.others)
    }

    /// `show_receipt`：会话流里一行小票卡，点了才进小票页。回执：`{shown, surface: "chat", view: "receipt", receipt}`。
    func showReceipt(_ receipt: Transaction, ctx: AssistantToolContext) -> AssistantToolResult {
        ctx.turn?.add(.receiptRow(KeeperReceiptRowModel(receiptID: receipt.id)))
        record(.showReceipt, .chat, "receipt", count: 1, ctx: ctx)
        // id 用整本账里唯一的那一截（契约 §2.3；多数 8 位，撞号的加长）：模型拿它去 get_receipt / propose_receipt_edit 不会 ambiguous（R2-L6）。
        let shortID = AssistantShortID.unique([receipt.id], context: ctx.modelContext)[receipt.id]
        var row = AssistantRow.json(receipt, lang: ctx.lang, shortID: shortID)
        let limit = AssistantToolName.showReceipt.maxResultChars
        func reply(_ row: AssistantJSON) -> AssistantJSON { ["shown": true, "surface": "chat", "view": "receipt", "receipt": row] }
        // 备注太长放不下就不带备注（行里最可省的一格），再不行连标记一起去掉。
        for key in ["note", "tags"] where reply(row).renderedCount > limit {
            if case .object(var fields) = row { fields[key] = nil; row = .object(fields) }
        }
        return .ok(reply(row))
    }

    /// `show_statement`：会话流里一张月结单卡。周 / 年回顾回 `unsupported`（`instead: "show_trend"`）。
    /// `period`：nil / `this_period` / `last_period` / 账期键（`2026-10`、`2026-10-20`）。`currency`：nil = 主币种（已经是大写三字母）。
    func showStatement(period: String?, currency: String?, ctx: AssistantToolContext) -> AssistantToolResult {
        let lang = ctx.lang
        let period = period?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let period, !period.isEmpty {
            if AssistantPresenter.isWeekOrYear(period) {
                return .failed(AssistantToolError(.unsupported, AssistantPresentCopy.noWeeklyOrYearly(lang), instead: AssistantToolName.showTrend.rawValue))
            }
            guard period == "this_period" || period == "last_period" || PeriodEngine.parse(period) != nil else {
                return .failed(AssistantToolError(.invalid, AssistantPresentCopy.badPeriod(lang)))
            }
            // 写法对、但不是一期（结账日 20 号给了日子对不上期首的键…）：⛔ 不现算一张不存在的月结单（R2-M4），说清该怎么写。
            let billingDay = StreetSettings.billingDay
            let code = LedgerReceipt.code(currency ?? StreetSettings.homeCurrency)
            if KeeperCardDataBuilder.statementPeriodKey(period, currency: code, context: ctx.modelContext, now: ctx.now, billingDay: billingDay) == nil {
                return .failed(AssistantToolError(.invalid, KeeperCardDataBuilder.statementKeyHint(now: ctx.now, billingDay: billingDay, lang: lang)))
            }
        }
        let key = (period?.isEmpty ?? true) ? nil : period
        guard let data = source.statement(key, currency, ctx) else {
            return .failed(AssistantToolError(.notFound, AssistantPresentCopy.noStatement(lang)))
        }
        ctx.turn?.add(.statement(KeeperStatementCardModel(data: data, chips: statementChips(data, lang: lang))))
        record(.showStatement, .chat, "statement", filter: ["period": .string(data.periodKey), "cur": .string(data.currency)],
               count: data.count, totals: [AssistantMoneyTotal(cur: data.currency, total: MoneyRounding.round(data.total, to: data.currency))], ctx: ctx)
        return .ok(AssistantPresentJSON.fit(AssistantPresentJSON.head(.chat, "statement") + AssistantPresentJSON.statement(data),
                                            limit: AssistantToolName.showStatement.maxResultChars, rowsKey: "lines"))
    }

    /// 周回顾 / 年回顾的说法（v7 没有）：`this_week` `last_week` `this_year` `last_year` `week` `year`…、`2026`、`2026-W45`。
    static func isWeekOrYear(_ period: String) -> Bool {
        let p = period.lowercased()
        if p.contains("week") || p.contains("year") || p.contains("annual") { return true }
        if p.count == 4, p.allSatisfy(\.isNumber) { return true }
        return p.range(of: #"^\d{4}-w\d{1,2}$"#, options: .regularExpression) != nil
    }

    /// 月结单卡后的两颗贴纸（稿图 81）：「9 月的呢」；看的是已经结了的一期时再加「这个月到现在」。
    private func statementChips(_ data: KeeperStatementCardData, lang: String) -> [KeeperChip] {
        var chips: [KeeperChip] = []
        if let start = PeriodEngine.startDate(ofKey: data.periodKey),
           let dayBefore = StreetClock.calendar.date(byAdding: .day, value: -1, to: start) {
            chips.append(KeeperChip(AssistantPresentCopy.previousPeriodChip(PeriodEngine.label(PeriodEngine.key(for: dayBefore), lang: lang), lang)))
        }
        if data.isFinal { chips.append(KeeperChip(AssistantPresentCopy.thisPeriodSoFarChip(lang))) }
        return chips
    }

    /// `show_trend`：会话流里一张趋势卡（近 12 期 + 花得最多的 3 家，只给钱数）。
    func showTrend(currency: String?, share: TrendShareMode, excludeFixed: Bool, ctx: AssistantToolContext) -> AssistantToolResult {
        guard let data = source.trend(currency, share, excludeFixed, ctx) else {
            return .failed(AssistantToolError(.notFound, AssistantPresentCopy.noTrend(ctx.lang)))
        }
        ctx.turn?.add(.trend(KeeperTrendCardModel(data: data)))
        record(.showTrend, .chat, "trend",
               filter: ["cur": .string(data.currency), "share": .string(data.share.rawValue), "exclude_fixed": .bool(data.excludeFixed)], ctx: ctx)
        return .ok(AssistantPresentJSON.fit(AssistantPresentJSON.head(.chat, "trend") + AssistantPresentJSON.trend(data),
                                            limit: AssistantToolName.showTrend.maxResultChars, rowsKey: "top"))
    }

    /// `show_day`：`route == false` → 会话流里某一天的卡；`true` → 路线页（这一种跳页面，`surface: "page"`）。
    /// `date`：`YYYY-MM-DD` | `today` | `yesterday`（日历日）。那天没有记录也照样摆（`count: 0`）。
    func showDay(date: String, route: Bool, ctx: AssistantToolContext) -> AssistantToolResult {
        let lang = ctx.lang
        guard let dayKey = AssistantPresenter.dayKey(date, now: ctx.now) else {
            return .failed(AssistantToolError(.invalid, AssistantPresentCopy.badDate(lang)))
        }
        guard let data = source.day(dayKey, ctx) else {
            return .failed(AssistantToolError(.unavailable, AssistantPresentCopy.noDay(lang)))
        }
        let view = route ? "route" : "day"
        let surface: AssistantSurface = route ? .page : .chat
        if route {
            let target = AssistantPageTarget(destination: .route(.dayRoute(dayKey: dayKey), .keeper),
                                             title: AssistantPresentCopy.clip(L("路线 · \(dayKey)", "Route · \(dayKey)", lang), 20))
            if let failure = jump(target, ctx: ctx) { return .failed(failure) }
        } else {
            ctx.turn?.add(.day(KeeperDayCardModel(data: data, chips: dayChips(data, now: ctx.now, lang: lang))))
        }
        record(.showDay, surface, view, filter: ["date": .string(dayKey)], count: data.count, totals: data.totals, ctx: ctx)
        return .ok(AssistantPresentJSON.fit(AssistantPresentJSON.head(surface, view) + AssistantPresentJSON.day(data, withKm: route, ctx: ctx),
                                            limit: AssistantToolName.showDay.maxResultChars, rowsKey: "rows", total: data.count))
    }

    /// `YYYY-MM-DD` | `today` | `yesterday`（一律日历日，F1；`business_today` 不再认）→ 日历日键；不合法 nil。
    static func dayKey(_ raw: String, now: Date) -> String? {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "today": return StreetClock.dayKey(now)
        case "yesterday": return StreetClock.calendar.date(byAdding: .day, value: -1, to: now).map(StreetClock.dayKey)
        case let key: return StreetClock.date(fromDayKey: key) != nil ? key : nil
        }
    }

    /// 某一天的卡后的贴纸（稿图 83）：那天有路线才给「那天走了哪儿」（→ 路线页）；下一天还没到未来就给「9 号呢」。
    private func dayChips(_ data: KeeperDayCardData, now: Date, lang: String) -> [KeeperChip] {
        var chips: [KeeperChip] = []
        if (data.routeStops ?? 0) > 0 {
            chips.append(KeeperChip(AssistantPresentCopy.whereThatDayChip(lang), target: .route(.dayRoute(dayKey: data.dayKey), channel: .keeper)))
        }
        let cal = StreetClock.calendar
        if let day = StreetClock.date(fromDayKey: data.dayKey), let next = cal.date(byAdding: .day, value: 1, to: day),
           next <= StreetClock.startOfDay(now) {
            chips.append(KeeperChip(AssistantPresentCopy.nextDayChip(cal.component(.day, from: next), lang)))
        }
        return chips
    }

    /// `ask_choice`：掌柜一句问话 + 一排贴纸；调完这一轮就结束，用户点的那颗当作下一句话进来。回执：`{shown}`。
    /// 入参的长度 / 个数由工具先校验（问句 ≤ 60 字、2–4 个、每个 ≤ 16 字）。
    func askChoice(question: String, options: [String], ctx: AssistantToolContext) -> AssistantToolResult {
        if let turn = ctx.turn {
            if let said = turn.say, !said.text.isEmpty {
                turn.say = KeeperSay(said.text + "\n" + question, bold: said.bold)
            } else {
                turn.say = KeeperSay(question)
            }
            turn.add(.picks(KeeperPicksModel(options.map { KeeperChip($0) })))
        }
        record(.askChoice, .chat, "choice", ctx: ctx)
        return .ok(["shown": true])
    }

    // MARK: - 跳页面的几种

    /// `show_page`：跳到那一页 / 开那张弹层，并在会话流里留一条去处条。回执：`{shown, surface: "page", view: <page>, title}`。
    /// 手上有活回 `busy`（会话流里留一行「等着」）；`id` 解析不到回 `not_found`；该给没给回 `invalid`。
    func showPage(_ page: AssistantPage, id: String?, currency: String?, ctx: AssistantToolContext) -> AssistantToolResult {
        let target: AssistantPageTarget
        switch AssistantPageTargets.resolve(page, id: id, currency: currency, ctx: ctx) {
        case .failure(let error): return .failed(error)
        case .success(let t): target = t
        }
        if let failure = jump(target, ctx: ctx) { return .failed(failure) }
        record(.showPage, .page, page.rawValue,
               filter: .compact([("page", .string(page.rawValue)), ("id", target.objectID.map(AssistantJSON.string))]), ctx: ctx)
        return .ok(["shown": true, "surface": "page", "view": .string(page.rawValue), "title": .string(target.title)])
    }

    /// `show_export`：开导出 / 备份弹层（或鞋盒的导出弹层），格式已选好。⛔ 不生成、不读取、不返回文件内容或路径。
    /// `receipt_count` 是那张弹层上印的张数：导出 / 备份 = 整本账的小票数；鞋盒 = 那个税年贴了「税」的小票数。
    func showExport(_ kind: AssistantExportKind, taxYear: Int?, ctx: AssistantToolContext) -> AssistantToolResult {
        let lang = ctx.lang
        let year = taxYear ?? StickerEngine.currentTaxYear(now: ctx.now)
        let sheet: STSheet
        let count: Int
        switch kind {
        case .csv, .backupJSON:
            sheet = .exportBackup
            count = (try? ctx.modelContext.fetchCount(FetchDescriptor<Transaction>())) ?? 0
        case .taxCSV, .taxPDF:
            sheet = .taxExport(taxYear: year)
            count = StickerEngine.shoebox(taxYear: year, context: ctx.modelContext).count
        }
        let target = AssistantPageTarget(destination: .sheet(sheet),
                                         title: AssistantPresentCopy.clip(AssistantPresentCopy.exportTitle(kind, taxYear: year, lang: lang), 20))
        if let failure = jump(target, ctx: ctx, beforeGo: {
            // 导出 / 备份弹层预选格式（`ExportBackupSheet` 出现时取走）；鞋盒的 PDF 由 `TaxExportSheet.init` 取走（总控合流时接的口子）。
            // 鞋盒的 CSV 是那张弹层的默认档，不放槽（没人取的槽会一直留着）。
            if kind == .csv || kind == .backupJSON || kind == .taxPDF { AssistantPrefill.exportKind = kind.rawValue }
        }) { return .failed(failure) }
        record(.showExport, .page, "export_sheet", filter: .compact([("kind", .string(kind.rawValue)),
                                                                     ("tax_year", kind == .taxCSV || kind == .taxPDF ? .number(Double(year)) : nil)]),
               count: count, ctx: ctx)
        return .ok(["shown": true, "surface": "page", "view": "export_sheet", "kind": .string(kind.rawValue), "receipt_count": .number(Double(count))])
    }

    /// `show_help`：打开帮助页那一节（`STRoute.help(id:)`）；`id == "onboarding"` 落到 `router.startOnboarding`。
    /// 回执：`{shown, surface: "page", view: "help", title}`（⛔ 不把整节文本返回给模型）。
    func showHelp(id: String, ctx: AssistantToolContext) -> AssistantToolResult {
        let lang = ctx.lang
        let id = id.trimmingCharacters(in: .whitespacesAndNewlines)
        let target: AssistantPageTarget
        if id == AssistantPage.onboarding.rawValue {
            target = AssistantPageTarget(destination: .onboarding, title: AssistantPresentCopy.onboardingTitle(lang))
        } else if let section = ctx.services.help.section(id) {
            target = AssistantPageTarget(destination: .route(.help(id: id), .keeper),
                                         title: AssistantPresentCopy.clip(section.title.text(lang), 20))
        } else {
            return .failed(AssistantToolError(.notFound, AssistantPresentCopy.noHelp(lang)))
        }
        if let failure = jump(target, ctx: ctx) { return .failed(failure) }
        record(.showHelp, .page, "help", filter: ["id": .string(id)], ctx: ctx)
        return .ok(["shown": true, "surface": "page", "view": "help", "title": .string(target.title)])
    }

    /// 跳过去：没有路由 `unavailable`；手上有活 `busy`（会话流里留一行「等着」）；成了留一条去处条。成了回 nil。
    /// `beforeGo`：确定要跳之后、真跳之前放预填槽（busy 时不放，免得槽里留着上一次没取走的值）。
    private func jump(_ target: AssistantPageTarget, ctx: AssistantToolContext, beforeGo: () -> Void = {}) -> AssistantToolError? {
        let lang = ctx.lang
        guard let router else { return AssistantToolError(.unavailable, AssistantPresentCopy.noRouter(lang)) }
        if isBusy {
            ctx.turn?.add(.stub(KeeperStubModel(stamp: KeeperChatCopy.stampWaiting(lang), title: target.title,
                                                sub: KeeperChatCopy.sheetOpenNotInterrupting(lang), style: .off)))
            return AssistantToolError(.busy, KeeperChatCopy.busy(lang))
        }
        beforeGo()
        go(target.destination, router: router)
        if let link = target.destination.linkTarget {
            ctx.turn?.add(.gostrip(KeeperGoStripModel(title: target.title, sub: KeeperChatCopy.alreadyTookYou(lang), target: link)))
        }
        return nil
    }

    private func go(_ destination: AssistantDestination, router: AppRouter) {
        switch destination {
        case .channel(let ch):
            router.go(ch)
        case .route(let route, let ch):
            router.go(ch)
            router.push(route)
        case .sheet(let sheet):
            router.present(sheet)
        case .onboarding:
            router.startOnboarding(at: .start)
        }
    }

    // MARK: - 用户点了卡上的钮 / 去处条 / 贴纸（`KeeperChatActions.perform` 的导航那一半，F5 接线时转给这里）

    /// `.route` / `.channel` / `.sheet` / `.ledgerDay` 在这里跳（守 busy；⛔ 不走深链）；`.say` / `.retry` / `.consent` 不归这里，回 false。
    /// · 「打开趋势」（`.route(.trend, …)`）：先把会话流里最近那张趋势卡的两个开关放进 `AssistantPrefill.trend`；
    /// · 「打开那天」（`.ledgerDay`）：那天在本期、账本频道停在根页 → 放 `AssistantPrefill.ledgerOpenDay`、切到账本（账本根页展开那一格）；
    ///   不在本期（v7 的日格墙只有本期）或账本频道压着别的页 → 账本频道的搜索页筛到那一天、只看算进花掉的三档（不清栈）。
    @discardableResult
    func follow(_ target: KeeperLinkTarget, now: Date = StreetClock.now()) -> Bool {
        guard let router, !isBusy else { return false }
        switch target {
        case .route(let route, let channel):
            if case .trend = route, let card = latestTrendCard() {
                AssistantPrefill.trend = AssistantPrefill.Trend(share: card.data.share, excludeFixed: card.data.excludeFixed)
            }
            if let channel {
                router.go(channel)
                router.push(route)
            } else {
                router.pushCarried(route)           // 没点名频道 = 会话流里掌柜带去的页：两格时压进掌柜栈、开在 App 格（Duo 契约 §3.2，G1-3）
            }
        case .channel(let ch):
            router.go(ch)
        case .sheet(let sheet):
            router.present(sheet)
        case .ledgerDay(let dayKey):
            guard let day = StreetClock.date(fromDayKey: dayKey) else { return false }
            let inPeriod = PeriodEngine.range(containing: now).contains(day) && day <= now
            if inPeriod && router.path(for: .ledger).isEmpty {
                AssistantPrefill.ledgerOpenDay = dayKey
                router.go(.ledger)
            } else {
                // 与卡上同一份判定（只算「算进花掉的」三档），搜索页的张数才等于卡上的张数（R2-M5）。
                router.go(.ledger)
                router.push(.search(KeeperCardDataBuilder.daySearchFilter(dayKey: dayKey)))
            }
        case .say, .retry, .consent:
            return false
        }
        return true
    }

    private func latestTrendCard() -> KeeperTrendCardModel? {
        for turn in chat.turns.reversed() {
            for block in turn.blocks.reversed() {
                if case .trend(let card) = block { return card }
            }
        }
        return nil
    }

    // MARK: - 读取的 `show: true`

    /// 带 `show: true` 的读取（`get_spending` / `get_budget` / `get_bank`）顺手把答案卡摆出来。不跳页面。
    /// `view` / `filter` / `count` / `totals` 进展示日志。返回摆没摆成（没有这一轮 = 没摆，但日志照记）。
    @discardableResult
    func showAnswer(_ card: KeeperAnswerCardModel, tool: AssistantToolName, view: String, filter: AssistantJSON? = nil,
                    count: Int? = nil, totals: [AssistantMoneyTotal] = [], ctx: AssistantToolContext) -> Bool {
        ctx.turn?.add(.answer(card))
        record(tool, .chat, view, filter: filter, count: count, totals: totals, ctx: ctx)
        return ctx.turn != nil
    }

    /// 同上，问电力时摆街上那一条电力条。
    @discardableResult
    func showPower(currency: String, tool: AssistantToolName, ctx: AssistantToolContext) -> Bool {
        ctx.turn?.add(.power(KeeperPowerBlockModel(currency: currency)))
        record(tool, .chat, "power", filter: ["cur": .string(currency)], ctx: ctx)
        return ctx.turn != nil
    }

    // MARK: - 展示日志

    /// `{tool, surface, view, filter?, count?, totals?, at}`（`at` = 本地时间「2026-11-24 09:41」，同规格回执的写法）。
    /// `byDir`：卡上分开印了几个方向时那一份（`show_receipts`，W12），评测看得到卡上印的是哪几个数；其余出口不给。
    private func record(_ tool: AssistantToolName, _ surface: AssistantSurface, _ view: String, filter: AssistantJSON? = nil,
                        count: Int? = nil, totals: [AssistantMoneyTotal] = [], byDir: AssistantJSON? = nil, ctx: AssistantToolContext) {
        eval?.recordPresented(.compact([("tool", .string(tool.rawValue)),
                                        ("surface", .string(surface.rawValue)),
                                        ("view", .string(view)),
                                        ("filter", filter),
                                        ("count", count.map { .number(Double($0)) }),
                                        ("totals", .array(AssistantPresentJSON.plainTotals(totals))),
                                        ("by_dir", byDir),
                                        ("at", .string(AssistantPresenter.stamp(ctx.now)))]))
    }

    static func stamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = StreetClock.calendar
        formatter.timeZone = StreetClock.calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.string(from: date)
    }
}
