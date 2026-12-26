//
//  AssistantWriteToolsReceipt.swift
//  finance · v7 AI 接口批 · 写入预览：记一笔 / 改删一张 / 撤销（单元 C1；规格 §5.4、§5.5、§6）
//
//  propose_receipt · propose_receipt_edit · propose_undo（P0）
//  C1 同时拥有预览存储 `Preview/AssistantPreviewStore.swift`（规格的 `app.resolve_preview`）。
//  写入一律走带校验的写入函数：`ReceiptWriter.pay / editAmount / editTime / editNote / editShop / delete`、
//  `StickerEngine.set / remove / setTaxNote / updateWarranty`、`HistoryEngine.undo`；⛔ 不走 `TransactionManager.keeperApply`。
//
//  三个接口同一个姿势（契约 §2.12「一个 propose_* 的标准写法」）：
//  1. 校验、解析对象：不合法 → 直接回错误（`invalid` / `not_found` / `ambiguous` + 候选 / `unsupported`），什么都不摆、不登记、不写；
//  2. `dry_run: true`（propose_receipt / propose_receipt_edit）→ 只算会怎样，回 `effects`，不摆、不登记、不写；
//  3. 否则登记预览、把卡摆进这一轮，`await previews.wait(id)` 等用户按，结果原样回给模型。
//  本文件：注册表的数组、`propose_receipt` 与几个接口共用的入参校验；改删一张在 `AssistantWriteToolsReceiptEdit.swift`，
//  撤销在 `AssistantWriteToolsReceiptUndo.swift`。
//

import Foundation
import SwiftData

@MainActor
enum AssistantWriteToolsReceipt {
    /// 过门（W3 · 清单 D1）：定义之外的键 ⇒ invalid（`AssistantWriteGate`）。`propose_undo` 归第四轮 W4（清单 D1 说的 `dry_run`），
    /// 这里先不包它，免得两路各包一层；合流时由 W4 / 总控决定挂在哪。
    static var tools: [any AssistantTool] {
        AssistantWriteGate.wrap([ProposeReceiptTool(), ProposeReceiptEditTool()]) + [ProposeUndoTool()]
    }
}

// MARK: - 入参校验（三个接口共用）

/// 工具定义没开 `strict`，模型给的入参不保证合规：每一格自己查（契约 §2.2 第 2 条）。查不过抛 `AssistantToolError`。
@MainActor
enum AssistantReceiptInput {

    static func invalid(_ message: String) -> AssistantToolError { AssistantToolError(.invalid, message) }

    /// 可选的字符串参数：没给 = nil；给了但不是字符串 = invalid；去掉首尾空白；超过 `max` 个字 = invalid。
    static func string(_ input: AssistantJSON, _ key: String, max: Int? = nil, lang: String) throws -> String? {
        guard let value = input[key] else { return nil }
        guard let text = value.stringValue else { throw invalid(L("\(key) 要是一段字。", "\(key) must be a string.", lang)) }
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let max, clean.count > max { throw invalid(AssistantWriteToolsReceiptCopy.tooLong(key, max, lang)) }
        return clean
    }

    static func bool(_ input: AssistantJSON, _ key: String, lang: String) throws -> Bool? {
        guard let value = input[key] else { return nil }
        guard let flag = value.boolValue else { throw invalid(AssistantWriteToolsReceiptCopy.badBool(key, lang)) }
        return flag
    }

    /// 大于 0 的金额（用户说出口的那个数；符号由档位定）。
    static func amount(_ value: AssistantJSON?, lang: String) throws -> Double {
        guard let n = value?.doubleValue, n.isFinite, n > 0, n < 1e12 else { throw invalid(AssistantWriteToolsReceiptCopy.amountInvalid(lang)) }
        return n
    }

    /// 同上，再按币种的最小单位取整（`MoneyRounding.round`，全 App 唯一的那种舍入；£12.346 → £12.35、¥1200.4 → ¥1200）。
    /// 取整后是 0 ⇒ `invalid`（W3 · 清单 D2：原来 0.004 会摆出一张「£0.00」，12.345 原样存下）。
    static func amount(_ value: AssistantJSON?, currency: String, lang: String) throws -> Double {
        try rounded(try amount(value, lang: lang), currency: currency, lang: lang)
    }

    /// 已经查过 > 0 的数按币种取整；取整后是 0 ⇒ `invalid`。
    static func rounded(_ n: Double, currency: String, lang: String) throws -> Double {
        let value = MoneyRounding.round(n, to: currency)
        guard value > 0 else { throw invalid(AssistantWriteToolsReceiptCopy.amountRoundsToZero(currency.uppercased(), lang)) }
        return value
    }

    /// `YYYY-MM-DD` → 那一天本地的第一时刻。
    static func day(_ text: String, lang: String) throws -> Date {
        guard let date = StreetClock.date(fromDayKey: text) else { throw invalid(AssistantWriteToolsReceiptCopy.badDate(text, lang)) }
        return date
    }

    /// `aa.names`（FX-B · R1-9）：没给 = 空；要是一组字符串；每个 ≤ `maxAANameLength` 字；去掉空的和「我」之后
    /// 最多 `people − 1` 个（名字是另外几个人的，每人一张欠条、名字印在欠条上）。超了 `invalid`。
    static func aaNames(_ value: AssistantJSON?, people: Int, lang: String) throws -> [String] {
        guard let value else { return [] }
        guard let items = value.arrayValue else { throw invalid(AssistantWriteToolsReceiptCopy.aaNamesNotStrings(lang)) }
        var names: [String] = []
        for item in items {
            guard let raw = item.stringValue else { throw invalid(AssistantWriteToolsReceiptCopy.aaNamesNotStrings(lang)) }
            let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard name.count <= maxAANameLength else {
                throw invalid(AssistantWriteToolsReceiptCopy.tooLong("aa.names", maxAANameLength, lang))
            }
            if !name.isEmpty { names.append(name) }
        }
        guard AAMath.otherNames(names).count <= people - 1 else {
            throw invalid(AssistantWriteToolsReceiptCopy.aaTooManyNames(people - 1, lang))
        }
        return names
    }

    /// `HH:mm` → (时, 分)。
    static func time(_ text: String, lang: String) throws -> (hour: Int, minute: Int) {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, (1...2).contains(parts[0].count), parts[1].count == 2,
              let h = Int(parts[0]), let m = Int(parts[1]), (0...23).contains(h), (0...59).contains(m) else {
            throw invalid(AssistantWriteToolsReceiptCopy.badTime(text, lang))
        }
        return (h, m)
    }

    /// 一组贴纸（只认 `allowed` 里的取值；顺序照给的）。没给 = 空。
    static func stickers(_ input: AssistantJSON, _ key: String, allowed: Set<Sticker>, lang: String) throws -> [Sticker] {
        guard let value = input[key] else { return [] }
        guard let items = value.arrayValue else { throw invalid(L("\(key) 要是一组取值。", "\(key) must be an array.", lang)) }
        var out: [Sticker] = []
        for item in items {
            guard let raw = item.stringValue, let sticker = Sticker(rawValue: raw), allowed.contains(sticker) else {
                throw invalid(AssistantWriteToolsReceiptCopy.unknownTag(item.stringValue ?? item.rendered(), lang))
            }
            if !out.contains(sticker) { out.append(sticker) }
        }
        return out
    }

    /// 日子 + 时间 → 一刻。只给日子：那天、现在这个钟点（同掌柜「昨天 32」的口径 `LedgerSentenceRules.date`）；
    /// 只给时间：`base` 那天的那个钟点。不能在今天之后（与 fix10 `keeperCheck` 同一判据：早于今天结束）。
    /// 给了日子时也不能早于 `earliestDay`（FX-B · R1-9：规格只写了「不能是未来」、手动页面的日历往前不设限 —— 下限是本单元定的，见 FXB-NOTES）。
    static func moment(day: String?, time: String?, base: Date, now: Date, lang: String) throws -> Date? {
        guard day != nil || time != nil else { return nil }
        let dayStart = try day.map { try self.day($0, lang: lang) } ?? StreetClock.startOfDay(base)
        if day != nil, let floor = StreetClock.date(fromDayKey: earliestDay), dayStart < floor {
            throw invalid(AssistantWriteToolsReceiptCopy.tooEarly(earliestDay, lang))
        }
        let clock: (hour: Int, minute: Int)
        if let time {
            clock = try self.time(time, lang: lang)
        } else {
            let c = StreetClock.calendar.dateComponents([.hour, .minute], from: base)
            clock = (c.hour ?? 12, c.minute ?? 0)
        }
        let at = TimeSheetDays.combine(day: dayStart, hour: clock.hour, minute: clock.minute)
        guard at < KeeperFacts.endOfToday(now) else { throw invalid(AssistantWriteToolsReceiptCopy.futureDate(lang)) }
        return at
    }

    /// 模型给的日子最早到哪一天（`YYYY-MM-DD`）。拦的是 `0001-01-01` 这类脏数据，不是限制补记：早于它的老账请用户在页上记。
    static let earliestDay = "2000-01-01"

    /// AA 每个名字最多几个字（名字就是欠条上的「谁」，同 `merchant` 的 40 字）。
    static let maxAANameLength = 40

    /// 按名字找一家开着的店。找不到 `not_found` + ≤ 3 家候选；关了 `invalid`。
    static func shop(_ name: String, ctx: AssistantToolContext) throws -> TransactionCategory {
        guard let shop = ShopNaming.resolve(name, context: ctx.modelContext), ShopsEngine.isStreetShop(shop) else {
            let names = suggestedShops(ctx: ctx).map { AssistantJSON.string(ShopNaming.displayName($0, lang: ctx.lang)) }
            throw AssistantToolError(.notFound, AssistantWriteToolsReceiptCopy.shopNotFound(name, ctx.lang), candidates: names)
        }
        guard !shop.isClosed else { throw invalid(AssistantWriteToolsReceiptCopy.shopClosed(ReceiptCopy.shopLabel(shop, lang: ctx.lang), ctx.lang)) }
        return shop
    }

    /// 候选店：街上开着的店，按这一期去过几次排（多的在前），最多 3 家。
    static func suggestedShops(ctx: AssistantToolContext) -> [TransactionCategory] {
        suggestedShops(context: ctx.modelContext, now: ctx.now)
    }

    /// 同上，不要调用现场（A3 的 `KeeperChatMapper` 给掌柜引擎的缺店草稿配候选店用）。
    static func suggestedShops(context: ModelContext, now: Date) -> [TransactionCategory] {
        let home = StreetSettings.homeCurrency
        let shops = ShopsEngine.openShops(context: context)
        let visits = shops.map { KeeperFacts.shopMonth(shopName: $0.name, currency: home, now: now, context: context).visits }
        return zip(shops, visits).enumerated()
            .sorted { a, b in a.element.1 != b.element.1 ? a.element.1 > b.element.1 : a.offset < b.offset }
            .prefix(AssistantLimits.maxCandidates)
            .map(\.element.0)
    }

    /// 一张小票印在确认小票上的那一行（稿图 75：「08:12 · 星巴克 · 咖啡 · 早上的拿铁 · 4.60」）。
    static func row(_ tx: Transaction, now: Date, lang: String) -> STReceiptRowModel {
        let sameDay = StreetClock.dayKey(tx.date) == StreetClock.dayKey(now)
        let note = (tx.note ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let shop = ReceiptRules.isShopReceipt(tx) ? ShopNaming.displayName(canonical: tx.category, lang: lang) : nil
        let sub = [shop, note.isEmpty ? nil : note].compactMap { $0 }.joined(separator: " · ")
        let merchant = tx.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        return STReceiptRowModel(id: tx.id.uuidString, tm: sameDay ? STDates.hm(tx.date) : STDates.md(tx.date),
                                 n: merchant.isEmpty ? (shop ?? "") : merchant, s: sub.isEmpty ? nil : sub,
                                 amount: STMoney.bare(abs(tx.amount), tx.currencyCode),
                                 kind: tx.amount < 0 ? .income : .normal)
    }
}

// MARK: - propose_receipt

/// 记一笔：在聊天里摆草稿卡，用户按「付款」才写（规格 §5.4 `propose_receipt`）。
@MainActor
struct ProposeReceiptTool: AssistantTool {
    let name = AssistantToolName.proposeReceipt

    func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult {
        let plan: AssistantReceiptProposal
        let dryRun: Bool
        do {
            dryRun = try AssistantReceiptInput.bool(input, "dry_run", lang: ctx.lang) ?? false
            plan = try AssistantReceiptProposal.make(input, ctx: ctx)
        } catch let error as AssistantToolError {
            return .failed(error)
        } catch {
            return .failed(AssistantToolError(.invalid, AssistantPreviewCopy.notWritten(ctx.lang)))
        }
        if dryRun { return .ok(Self.markShopChanged(plan.dryRunJSON(ctx: ctx), input: input, ctx: ctx)) }
        if plan.repeatMonthly { return AssistantFixedIncome.handoff(plan, ctx: ctx) }   // W11：带去 45，「每月重复」开着
        // 同一句话不摆两张一样的草稿（规格「不许做的」第 2 条）。
        if let turn = ctx.turn, turn.blocks.contains(where: { block in
            if case .draft(let card) = block { return card.draft == plan.draft }
            return false
        }) {
            return .failed(AssistantToolError(.invalid, AssistantWriteToolsReceiptCopy.sameDraftTwice(ctx.lang)))
        }
        let previews = ctx.services.previews
        let card = previews.registerDraft(plan.draft, learnRule: plan.learnRule, candidateShopIDs: plan.candidates,
                                          utterance: ctx.utterance, context: ctx.modelContext, now: ctx.now, lang: ctx.lang,
                                          turn: ctx.turn)
        let outcome = await previews.wait(card.previewID)
        return .ok(Self.markShopChanged(outcome.json(previewID: card.previewID), input: input, ctx: ctx))
    }

    /// 第四轮 W11 追加（总控 11-15）：模型给的 `shop` 和最后落的那家（结果里 `receipt.shop`：卡上 App 按规则 / 上次的店换过、
    /// 或用户在卡上自己换过）不一样 ⇒ 多一格 `shop_changed: true`，好让回话照结果里的店说；一样 / 没给 `shop` / 没写下去 ⇒ 不给。
    /// 第五批 W18 跟进二（总控 11-15 晚）：卡还摆着没按、回 `awaiting_user` 时（单张到点 / 让路，或工具循环里几张一起等）结果里没有 `receipt`，
    /// 改看卡上现在那家（`KeeperChatDraftPay.shop`，卡片视图画的同一家；用户在卡上点了候选店也算）：和模型给的不一样 ⇒ 多 `shop`（显示名，
    /// 同 `receipt.shop` 的写法；没写下去所以不放进 `receipt`）+ `shop_changed: true`；一样 / 没给 `shop` / 卡上还没有店 / 钱庄那几种 ⇒ 不带，逐字照旧。
    static func markShopChanged(_ result: AssistantJSON, input: AssistantJSON, ctx: AssistantToolContext) -> AssistantJSON {
        guard case .object(var fields) = result,
              let given = input["shop"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !given.isEmpty,
              let named = ShopNaming.resolve(given, context: ctx.modelContext) else { return result }
        let givenName = ShopNaming.displayName(named, lang: ctx.lang)
        if fields["receipt"] == nil, fields["status"]?.stringValue == AssistantPreviewStatus.awaitingUser.rawValue {
            guard let id = fields["preview_id"]?.stringValue, let card = ctx.services.previews.draftCard(id),
                  !card.draft.entry.isBank,
                  let shop = KeeperChatDraftPay.shop(for: card.draft, context: ctx.modelContext) else { return result }
            let onCard = ShopNaming.displayName(shop, lang: ctx.lang)
            guard onCard != givenName else { return result }
            fields["shop"] = .string(onCard)
            fields["shop_changed"] = true
            return .object(fields)
        }
        guard fields["receipt"]?["kind"] == nil,            // 只看店里的小票（钱庄的行「店」是来源 / Bank，不比）
              let final = fields["receipt"]?["shop"]?.stringValue,
              final != givenName else { return result }
        fields["shop_changed"] = true
        return .object(fields)
    }
}

/// 一张合法的草稿（`propose_receipt` 校验完的样子）。
@MainActor
struct AssistantReceiptProposal {
    var draft: ReceiptDraft
    /// 「以后 X 都记到这家店」：nil = 不印这一行。
    var learnRule: Bool?
    /// 缺店时的候选店。
    var candidates: [UUID]
    var shop: TransactionCategory?
    /// 第四轮 W11（RULINGS H5-108 ①）：进账顺带「每月这一天重复」⇒ 不摆草稿卡，带去 45（`AssistantFixedIncome.handoff`）。
    var repeatMonthly = false

    /// `entry` 的取值 → v7 的档位（`refund` = 普通小票加「退款」）。
    private static let entries: [String: ReceiptEntry] = ["spend": .spend, "refund": .spend, "income": .income, "lent": .lent,
                                                          "borrowed": .borrowed, "repaid": .repaid, "got_back": .gotBack]
    private static let incomeSources: [String: IncomeSource] = ["salary": .salary, "transfer": .transfer, "interest": .interest,
                                                                "sale": .sale, "other": .otherIncome]

    static func make(_ input: AssistantJSON, ctx: AssistantToolContext) throws -> AssistantReceiptProposal {
        let lang = ctx.lang
        guard input.objectValue != nil else { throw AssistantReceiptInput.invalid(AssistantWriteToolsReceiptCopy.notObject(lang)) }
        let said = try AssistantReceiptInput.amount(input["amount"], lang: lang)

        // 档位
        let entryText = try AssistantReceiptInput.string(input, "entry", lang: lang) ?? "spend"
        guard let entry = entries[entryText.lowercased()] else {
            let key = entryText.lowercased()
            if ["top", "stored", "prepaid", "card", "充值", "储值"].contains(where: { key.contains($0) }) {
                throw AssistantToolError(.unsupported, AssistantWriteToolsReceiptCopy.topUpUnsupported(lang))
            }
            throw AssistantReceiptInput.invalid(AssistantWriteToolsReceiptCopy.unknownEntry(entryText, lang))
        }

        // 币种（`currencyGiven` = 模型有没有给；没给 = 落主币种，下面「还钱」那一段要认这件事）
        let currency: String
        let currencyGiven: Bool
        if let code = try AssistantReceiptInput.string(input, "currency", lang: lang), !code.isEmpty {
            guard DraftAudit.isKnownCurrencyCode(code) else {
                throw AssistantReceiptInput.invalid(AssistantWriteToolsReceiptCopy.unknownCurrency(code, lang))
            }
            currency = code.uppercased()
            currencyGiven = true
        } else {
            currency = StreetSettings.homeCurrency.uppercased()
            currencyGiven = false
        }
        // 按币种的最小单位取整，取整后是 0 的拒（W3 · 清单 D2）；草稿卡、dry_run、写下去的都是这个数。
        let amount = try AssistantReceiptInput.rounded(said, currency: currency, lang: lang)

        let merchant = try AssistantReceiptInput.string(input, "merchant", max: 40, lang: lang).flatMap { $0.isEmpty ? nil : $0 }
        let note = try AssistantReceiptInput.string(input, "note", max: 80, lang: lang).flatMap { $0.isEmpty ? nil : $0 }
        let date = try AssistantReceiptInput.moment(day: try AssistantReceiptInput.string(input, "date", lang: lang),
                                                    time: try AssistantReceiptInput.string(input, "time", lang: lang),
                                                    base: ctx.now, now: ctx.now, lang: lang) ?? ctx.now

        // 还钱比这个人挂着的欠条加起来还多（W3 · 清单 D4；`propose_iou` 同样的情况回「比欠的多了」）：`ReceiptWriter.payRepayment`
        // 对不上单张就另记一张还款，`IOUEngine.ledger` 再按人先借先还分给他的欠条 —— 几张一起还清是对的，可多出来的那一截
        // 「挂在最后一张上（剩余照样是 0）」，记的时候一个字都不提。这里只拦「超过加起来」的；没超过的（单张够就结那张、不够就分着结）、
        // 这个人没有挂着的欠条（单记一张还款）照旧。同一个人 = 同方向、同币种、不算报销（同 `payRepayment` 与 ledger 的认法）。
        if entry == .repaid || entry == .gotBack, let who = merchant {
            let open = (entry == .gotBack ? IOUEngine.owedToMe(context: ctx.modelContext) : IOUEngine.iOwe(context: ctx.modelContext))
                .filter { ShopNaming.foldKey($0.who) == ShopNaming.foldKey(who) && ReceiptRules.code($0.currency) == ReceiptRules.code(currency)
                          && $0.kind != .claim }
            let owed = BankKit.sum(open.map(\.remaining), currency)
            if !open.isEmpty, BankKit.minor(amount, currency) > BankKit.minor(owed, currency) {
                throw AssistantToolError(.invalid, AssistantWriteToolsReceiptCopy.repayOverIOU(
                    who: who, owed: STMoney.exact(owed, currency), amount: STMoney.exact(amount, currency),
                    extra: STMoney.exact(BankKit.fromMinor(BankKit.minor(amount, currency) - BankKit.minor(owed, currency), currency), currency),
                    lang))
            }
            // 复核实测（主币种英镑）：我只欠阿森一张 ¥3,000，模型调 `propose_receipt(repaid, 阿森, 3000)` 没给 `currency` ⇒ 币种落成主币种，
            // 摆出「还给阿森 £3,000.00」，用户一按就记下一笔 £3,000 的英镑还款，那张日元欠条照旧挂着。「别人还我」（`.gotBack`）是同一个洞的镜像：
            // 阿森欠我 ¥3,000，`got_back` 不带币种 3000 ⇒ 摆英镑草稿卡、按了记 £3,000，日元欠条还剩 ¥3,000。两个方向都管，各认各的一侧
            // （`.repaid` = 我欠他的 `iOwe`，`.gotBack` = 他欠我的 `owedToMe`，同上面 `open`）：没给币种、这个人在这一侧挂着的欠条主币种一张都没有、
            // 别的币种有 ⇒ 拒（不摆卡、不写），告诉模型他只有哪几种、先问用户是不是那一张。
            // 明说了币种的（哪怕这个人这一侧没有那种币种的欠条）、主币种有欠条的（两种币种都有也算）、这个人这一侧一张欠条都没有的（含方向说反）⇒ 不拦，行为照旧。
            // `dry_run` 也走这里（`make` 在先）。
            if !currencyGiven, open.isEmpty {
                let home = ReceiptRules.code(currency)
                let key = ShopNaming.foldKey(who)
                var left: [String: [Double]] = [:]
                let side = entry == .gotBack ? IOUEngine.owedToMe(context: ctx.modelContext) : IOUEngine.iOwe(context: ctx.modelContext)
                for row in side where ShopNaming.foldKey(row.who) == key && row.kind != .claim {
                    let code = ReceiptRules.code(row.currency)
                    if code != home { left[code, default: []].append(row.remaining) }
                }
                if !left.isEmpty {
                    let others: [(code: String, total: Double)] = left.keys.sorted().map { (code: $0, total: BankKit.sum(left[$0] ?? [], $0)) }
                    let amountText = STMoney.exact(amount, currency)
                    let message = entry == .gotBack
                        ? AssistantWriteToolsReceiptCopy.gotBackOnlyOtherCurrencies(who: who, home: currency, amount: amountText, others: others, lang)
                        : AssistantWriteToolsReceiptCopy.repayOnlyOtherCurrencies(who: who, home: currency, amount: amountText, others: others, lang)
                    throw AssistantToolError(.invalid, message)
                }
            }
        }

        // 贴纸
        var stickers = Set(try AssistantReceiptInput.stickers(input, "tags", allowed: [.tax, .online, .claim, .warranty, .aa], lang: lang))
        if entryText.lowercased() == "refund" { stickers.insert(.refund) }
        if entry != .spend, !stickers.subtracting([.online]).isEmpty {
            throw AssistantReceiptInput.invalid(AssistantWriteToolsReceiptCopy.tagsNotForBank(lang))
        }
        if stickers.contains(.claim), stickers.contains(.refund) {
            throw AssistantReceiptInput.invalid(AssistantWriteToolsReceiptCopy.claimRefundConflict(lang))
        }

        // 保修
        var warrantyUntil: Date?
        if let value = input["warranty_years"] {
            guard entry == .spend else { throw AssistantReceiptInput.invalid(AssistantWriteToolsReceiptCopy.tagsNotForBank(lang)) }
            guard let years = value.intValue, (1...10).contains(years) else {
                throw AssistantReceiptInput.invalid(AssistantWriteToolsReceiptCopy.warrantyYears(lang))
            }
            stickers.insert(.warranty)
            warrantyUntil = StickerEngine.until(boughtOn: date, years: years)
        }

        // 进账来源
        var incomeSource: IncomeSource?
        if let raw = try AssistantReceiptInput.string(input, "income_source", lang: lang) {
            guard entry == .income else { throw AssistantReceiptInput.invalid(AssistantWriteToolsReceiptCopy.incomeSourceNeedsIncome(lang)) }
            guard let source = incomeSources[raw.lowercased()] else {
                throw AssistantReceiptInput.invalid(AssistantWriteToolsReceiptCopy.unknownEntry(raw, lang))
            }
            incomeSource = source
        }

        // 每月重复（W11）：只配进账，且只在 45 收得下的时候（主币种、最近 7 天、没有备注 / 贴纸；同一来源同一天没有在跑的那条）。
        let repeatMonthly = try AssistantReceiptInput.bool(input, "repeat_monthly", lang: lang) ?? false
        if repeatMonthly {
            try AssistantFixedIncome.checkRepeat(entry: entry, currency: currency, date: date, note: note, stickers: stickers,
                                                 source: incomeSource, ctx: ctx)
        }

        // AA
        var aa: AASplitDraft?
        var amountToWrite = amount
        if let split = input["aa"] {
            guard split.objectValue != nil else { throw AssistantReceiptInput.invalid(AssistantWriteToolsReceiptCopy.notObject(lang)) }
            guard entry == .spend, !stickers.contains(.refund), !stickers.contains(.claim) else {
                throw AssistantReceiptInput.invalid(AssistantWriteToolsReceiptCopy.aaNotForThis(lang))
            }
            let plan = try AssistantReceiptAA.make(split, amount: amount, currency: currency, lang: lang)
            stickers.insert(.aa)
            aa = plan.aa
            amountToWrite = plan.amount
        }

        // 店（只有店里的小票要）：用户点名的 > 规则 > 这家商户上次的店；都没有 ⇒ 卡上给候选店。
        // 第四轮 W3 · T1（对方第一步审计）：模型给的 `shop` 和 App 自己会选的那家（不给 `shop` 时走的同一条线：规则 → 上次去的店）
        // 不一样、而用户这句原话里没点这家店时，不算数 —— 照 App 自己选的，「以后都记到这家店」不勾。原来模型猜的店一律盖过
        // 用户教过的规则、卡上还默认勾着学规则（对方在真 Claude 上量的：148 张草稿里 81 张带了 shop，45 张同时有商户）。
        var shop: TransactionCategory?
        var viaRule = false
        var overruled = false
        var candidates: [UUID] = []
        if entry == .spend {
            // 这家商户已有的规则指向哪家店（点名的店和它一样 ⇒ 不再印「以后都记到这家店」）。
            let ruleShop = merchant.flatMap { TransactionManager(context: ctx.modelContext).matchingRule(for: $0) }
                .flatMap { ShopNaming.resolve($0.category, context: ctx.modelContext) }
            // App 自己会选的那家（街上开着的）：规则 → 这家商户上次的店。
            var usual: TransactionCategory?
            var usualViaRule = false
            if let hit = ruleShop, ShopsEngine.isStreetShop(hit), !hit.isClosed {
                usual = hit
                usualViaRule = true
            } else if let merchant, let last = KeeperFacts.historyShop(merchant: merchant, context: ctx.modelContext),
                      let hit = ShopNaming.resolve(last, context: ctx.modelContext), ShopsEngine.isStreetShop(hit), !hit.isClosed {
                usual = hit
            }
            // 第四轮 W13 第二条补充：用户这句原话明说了记到哪家店（`KeeperCloudDraftRules.explicitShop`，与掌柜引擎同一个判法）⇒ 听用户的，
            // 不管模型给的是哪家、商户有没有规则（「以后都记到这家店」照点名的店照旧勾）。
            let saidShop = KeeperCloudDraftRules.explicitShop(ctx.utterance, shops: KeeperFacts.shopNames(context: ctx.modelContext),
                                                              merchant: merchant)
                .flatMap { ShopNaming.resolve($0, context: ctx.modelContext) }
                .flatMap { ShopsEngine.isStreetShop($0) && !$0.isClosed ? $0 : nil }
            if let saidShop {
                shop = saidShop
                viaRule = ruleShop.map { ReceiptRules.sameShop($0.name, saidShop.name) } ?? false
            } else if let name = try AssistantReceiptInput.string(input, "shop", lang: lang), !name.isEmpty {
                let named = try AssistantReceiptInput.shop(name, ctx: ctx)
                if let usual, !ReceiptRules.sameShop(usual.name, named.name),
                   !AssistantReceiptProposal.userNamed(named, in: ctx.utterance, merchant: merchant) {
                    shop = usual
                    viaRule = usualViaRule
                    overruled = true
                } else {
                    shop = named
                    viaRule = ruleShop.map { ReceiptRules.sameShop($0.name, named.name) } ?? false
                }
            } else {
                shop = usual
                viaRule = usualViaRule
            }
            if shop == nil { candidates = AssistantReceiptInput.suggestedShops(ctx: ctx).map(\.id) }
        }

        let draft = ReceiptDraft(shopID: shop?.id, merchant: merchant, amount: amountToWrite, currencyCode: currency, date: date,
                                 note: note, stickers: stickers, source: ReceiptSource.keeper, aa: aa, entry: entry,
                                 incomeSource: incomeSource, warrantyUntil: warrantyUntil, shopName: shop?.name)
        // 「以后 X 都记到这家店」：店里的普通小票、有商户、店不是按规则认出来的才印（默认开，同 07 的 LEARN）；
        // 模型给的店被 App 自己选的那家顶掉时（T1）印出来但不勾。
        let learnRule: Bool? = (entry == .spend && aa == nil && merchant != nil && shop != nil && !viaRule) ? !overruled : nil
        return AssistantReceiptProposal(draft: draft, learnRule: learnRule, candidates: candidates, shop: shop, repeatMonthly: repeatMonthly)
    }

    /// 用户这句原话里点没点这家店（W3 · T1）。第四轮 W13 第二条补充收紧成**只认明说的**（「记到买买」「put it in Other」「咖啡铺 35」），
    /// 判法与掌柜引擎联网出草稿那头共用 `KeeperCloudDraftRules.explicitShop`；句里只是出现了店名那个词（「coffee at Pret 3」的 coffee）不算 ——
    /// 改前用 `KeeperRules.mentionedShop`（出现任何一种叫法就算），模型几乎每张都给店之后，它会让猜的店盖过商户的规则 / 上次的店。
    /// 商户名里带出来的不算（「W3 Coffee Club」里的 Coffee）：先把原话里的商户名抹掉再找（在 `explicitShop` 里）。
    static func userNamed(_ shop: TransactionCategory, in utterance: String, merchant: String?) -> Bool {
        let name = KeeperRules.ShopName(canonical: shop.name, zh: ShopNaming.displayName(shop, lang: "zh-Hans"),
                                        en: ShopNaming.displayName(shop, lang: "en"))
        return KeeperCloudDraftRules.explicitShop(utterance, shops: [name], merchant: merchant) != nil
    }

    /// `dry_run`：写下去会是什么样、店和电力会怎么变（≤ 4 行）；⛔ 不登记、不摆、不写。
    func dryRunJSON(ctx: AssistantToolContext) -> AssistantJSON {
        let lang = ctx.lang
        let cur = draft.currencyCode
        let mine = draft.aa?.mine ?? draft.amount ?? 0
        let signed = draft.signedAmount ?? mine
        var effects: [String] = []
        if draft.entry != .spend {
            effects.append(AssistantWriteToolsReceiptCopy.bankNotSpend(lang))
            // 工资进账顺带发工资后自动存（W3 · 清单 D5）：dry_run 照实说会存进哪几个目标、各多少。
            if draft.entry == .income, (draft.incomeSource ?? .otherIncome) == .salary {
                let saves = AssistantPaydayPreview.saves(currency: cur, context: ctx.modelContext)
                if !saves.isEmpty {
                    effects.append(AssistantWriteToolsReceiptCopy.autoSaveEffect(saves.map { ($0.goal, STMoney.exact($0.amount, cur)) }, lang))
                }
            }
        } else if let shop {
            let period = KeeperFacts.period(containing: ctx.now)
            if draft.date >= period.start && draft.date < period.end {
                let month = KeeperFacts.shopMonth(shopName: shop.name, currency: cur, now: ctx.now, context: ctx.modelContext)
                let visits = month.visits + (signed > 0 ? 1 : 0)
                effects.append("\(AssistantWriteToolsReceiptCopy.shopMonthLabel(shop.name, lang)) · "
                               + AssistantWriteToolsReceiptCopy.totalVisits(STMoney.exact(month.total, cur),
                                                                           STMoney.exact(month.total + signed, cur), visits: visits, lang))
                if let limit = month.limit, limit > 0, cur == StreetSettings.homeCurrency.uppercased() {
                    effects.append("\(AssistantWriteToolsReceiptCopy.limitLabel(lang)) · "
                                   + AssistantWriteToolsReceiptCopy.leftChange(STMoney.exact(limit - month.total, cur),
                                                                              STMoney.exact(limit - month.total - signed, cur), lang))
                }
                if !draft.stickers.contains(.claim), let power = KeeperFacts.power(now: ctx.now, context: ctx.modelContext),
                   cur == StreetSettings.homeCurrency.uppercased() {
                    effects.append("\(AssistantWriteToolsReceiptCopy.powerLabel(lang)) · "
                                   + AssistantWriteToolsReceiptCopy.leftChange(STMoney.exact(power.left, cur),
                                                                              STMoney.exact(power.left - signed, cur), lang))
                }
            }
        } else {
            effects.append(AssistantWriteToolsReceiptCopy.noShopYet(lang))
        }
        if let aa = draft.aa {
            if let payer = aa.payerName {
                effects.append(AssistantWriteToolsReceiptCopy.aaOwedEffect(mine: STMoney.exact(aa.mine, cur), payer: payer, lang))
            } else {
                effects.append(AssistantWriteToolsReceiptCopy.aaEffect(mine: STMoney.exact(aa.mine, cur), debts: aa.iouCount, lang))
            }
        }
        let receipt = AssistantJSON.compact([("date", .string(StreetClock.dayKey(draft.date))),
                                             ("merchant", draft.merchant.map(AssistantJSON.string)),
                                             ("amount", .number(signed)),
                                             ("cur", .string(cur)),
                                             ("shop", shop.map { .string(ShopNaming.displayName($0, lang: lang)) })])
        if repeatMonthly { effects += AssistantFixedIncome.repeatEffects(draft, now: ctx.now, lang: lang) }   // W11
        return .compact([("dry_run", true), ("receipt", receipt),
                         ("effects", .array(effects.prefix(4).map(AssistantJSON.string)))])
    }
}

// MARK: - 工资进账顺带的自动存（W3 · 清单 D5）

/// 记一笔工资会顺带存进金库的那几笔（只算、⛔ 不写）。口径照 `IncomeEngine.applyPayday`：没存满、同币种、设了自动存的目标，
/// 存 min(自动存, 还差多少)，都在最小单位上算。办成之后返回里的 `auto_saved` 读的是真写下的那几张（`AssistantPreviewDraftPay.autoSaved`），
/// 两边对得上由单测 `AIW3NewBehaviorTests.paydayPreviewMatchesWhatTheEngineSaves` 钉着。
@MainActor
enum AssistantPaydayPreview {
    static func saves(currency code: String, context: ModelContext) -> [(goal: String, amount: Double)] {
        var out: [(goal: String, amount: Double)] = []
        for goal in VaultEngine.goals(context: context)
        where goal.completedAt == nil && goal.currencyCode.uppercased() == code.uppercased() {
            guard let auto = goal.autoSaveAmount, BankKit.minor(auto, code) > 0 else { continue }
            let left = BankKit.minor(goal.target, code) - BankKit.minor(VaultEngine.have(goal, context: context), code)
            guard left > 0 else { continue }
            out.append((goal.name, BankKit.fromMinor(min(BankKit.minor(auto, code), left), code)))
        }
        return out
    }
}

// MARK: - propose_receipt 的 aa（N5：谁付的）

/// `propose_receipt.aa` 的三种说法（RULINGS F3-11 / F3-12；工具说明见 `scripts/v7/ai/build-tools.py` 的 OVERRIDES）：
/// | 用户说的 | 入参 | 草稿 |
/// |---|---|---|
/// | 「Nando's 96 四个人 AA，小李付的」（一共 + 人数） | `amount: 96, aa: {people: 4, paid_by: "小李"}` | 一共 96、4 人、我的那份 24，付钱的人小李 |
/// | 「四个人 AA，小李付的，我欠他 24」（人数 + 我的那份，稿图 93） | `amount: 24, aa: {people: 4, paid_by: "小李", amount_is: "mine"}` | 按平分算出一共 24 × 4 = 96 |
/// | 「小李付的，我欠他 24」（只知道我的那份，F3-12） | `amount: 24, aa: {paid_by: "小李", amount_is: "mine"}` | `AASplitDraft.shareOnly`，不印一共和人数 |
/// `paid_by` 没给 / 是我 = 我付的（原来的样子）：`amount` 是一共，`people` 必给。
/// 宽容一处：`mine` 和 `amount` 一样、又是别人付的 ⇒ 当成 `amount_is: "mine"`（原来这样填会判 invalid，没有别的读法）。
@MainActor
enum AssistantReceiptAA {
    typealias C = AssistantWriteToolsReceiptCopy

    /// 「我」的几种写法：`paid_by` 是这些 = 我付的。
    static let meWords: Set<String> = ["me", "i", "myself", "我", "我自己"]

    struct Plan {
        var aa: AASplitDraft
        /// 草稿的 `amount`（`ReceiptWriter.pay` 要的：AA 是一共；只知道我的那份 = 我的那份）。
        var amount: Double
    }

    static func make(_ split: AssistantJSON, amount: Double, currency: String, lang: String) throws -> Plan {
        // 谁付的
        var payer: String?
        if let raw = try AssistantReceiptInput.string(split, "paid_by", lang: lang), !raw.isEmpty, !meWords.contains(raw.lowercased()) {
            guard raw.count <= AssistantReceiptInput.maxAANameLength else {
                throw AssistantReceiptInput.invalid(C.tooLong("aa.paid_by", AssistantReceiptInput.maxAANameLength, lang))
            }
            payer = raw
        }
        // amount 说的是一共还是我的那份
        let amountIs = try AssistantReceiptInput.string(split, "amount_is", lang: lang)?.lowercased() ?? "total"
        guard ["total", "mine"].contains(amountIs) else { throw AssistantReceiptInput.invalid(C.aaAmountIs(amountIs, lang)) }
        let mineValue: Double? = try split["mine"].map { value in
            guard let n = value.doubleValue, n.isFinite, n > 0 else { throw AssistantReceiptInput.invalid(AssistantPreviewCopy.aaInvalid(lang)) }
            return try AssistantReceiptInput.rounded(n, currency: currency, lang: lang)      // 取整后是 0 的拒（W3 · 清单 D2）
        }
        let saidMine = amountIs == "mine" || (payer != nil && mineValue.map { abs($0 - amount) < 0.005 } == true)
        // 人数：说的是一共时必给；说的是我的那份时，别人付的可以不给（= 只知道我的那份）
        var people: Int?
        if let value = split["people"] {
            guard let n = value.intValue, (2...AASplit.maxPeople).contains(n) else { throw AssistantReceiptInput.invalid(C.aaPeople(lang)) }
            people = n
        }

        if saidMine {
            let mine = MoneyRounding.round(amount, to: currency)
            if let people {
                // 稿图 93：四个人、我欠 24 → 按平分算出一共 £96。
                let total = MoneyRounding.round(mine * Double(people), to: currency)
                let names = payer == nil ? try AssistantReceiptInput.aaNames(split["names"], people: people, lang: lang) : []
                var draftAA = AASplitDraft.even(total: total, people: people, currency: currency, names: names, payer: payer)
                draftAA.mine = mine
                guard draftAA.isWritable(currency: currency) else { throw AssistantReceiptInput.invalid(AssistantPreviewCopy.aaInvalid(lang)) }
                return Plan(aa: draftAA, amount: total)
            }
            guard let payer else { throw AssistantReceiptInput.invalid(C.aaPeople(lang)) }
            let draftAA = AASplitDraft.shareOnly(mine: mine, payer: payer)
            guard draftAA.isWritable(currency: currency) else { throw AssistantReceiptInput.invalid(AssistantPreviewCopy.aaInvalid(lang)) }
            return Plan(aa: draftAA, amount: mine)
        }

        guard let people else { throw AssistantReceiptInput.invalid(C.aaPeople(lang)) }
        // 别人付的：名字是另外几个人的、欠条只有一张（我欠付钱的人），名单不进欠条 —— 不收。
        let names = payer == nil ? try AssistantReceiptInput.aaNames(split["names"], people: people, lang: lang) : []
        var draftAA = AASplitDraft.even(total: amount, people: people, currency: currency, names: names, payer: payer)
        if let mineValue {
            guard mineValue < amount else { throw AssistantReceiptInput.invalid(AssistantPreviewCopy.aaInvalid(lang)) }
            draftAA.mine = mineValue
        }
        guard draftAA.isWritable(currency: currency) else { throw AssistantReceiptInput.invalid(AssistantPreviewCopy.aaInvalid(lang)) }
        return Plan(aa: draftAA, amount: amount)
    }
}
