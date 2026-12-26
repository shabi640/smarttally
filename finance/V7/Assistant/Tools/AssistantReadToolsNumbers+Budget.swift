//
//  AssistantReadToolsNumbers+Budget.swift
//  finance · v7 AI 接口批 · get_budget（单元 B3；规格 1211–1263 行）
//
//  电力和按店额度的状态。数全部出自界面上那一格用的引擎函数：
//  · `power`：`PowerEngine.status` —— 街区首页的电力条、账本页「电力剩」、掌柜问电力都读它；
//  · `limits`：`PowerEngine.shopStatus` —— 店页（13 屏）「额度 £120 · 剩 £46.20 · 还有 6 天」、招牌上的「剩 £x」读它；
//  · `suggestion`：`PowerEngine.suggestionBreakdown` —— 设电力弹层（61 屏）「掌柜算的」那张小单。
//  口径 `basis: "power"`：本期、主币种、店里小票，退款抵回，不含固定账单打出的小票（勾了「算进电力」的除外）。
//  「还有 N 天」不含今天（照 App 的数）。⛔ 不写库：不调 `renewIfNeeded` 这类会续期写行的函数。
//

import Foundation
import SwiftData

struct AssistantToolGetBudget: AssistantTool {
    let name = AssistantToolName.getBudget

    enum Scope: String { case all, power, limits }

    /// 规格：`limits` 只列定了额度的店，≤ 10。
    static let maxLimits = 10

    /// `show: true` 走哪个出口；nil = `ctx.services.presenter`（单测换替身）。
    var presenter: (any AssistantAnswerPresenting)? = nil

    func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult {
        let lang = ctx.lang
        if let bad = AssistantNumbers.requireObject(input, lang) { return bad }
        guard let show = AssistantNumbers.showFlag(input) else {
            return AssistantNumbers.invalid("show 要是 true 或 false。", "show must be true or false.", lang)
        }
        let shop: TransactionCategory?
        switch AssistantNumbers.shop(input, ctx: ctx) {
        case .failure(let e): return .failed(e)
        case .success(let s): shop = s
        }
        var scope = shop == nil ? Scope.all : .limits      // 点了店 = 只看那家店的额度
        let scopeGiven = input["scope"] != nil
        if let raw = input["scope"] {
            guard let s = raw.stringValue, let parsed = Scope(rawValue: s) else {
                return AssistantNumbers.invalid("scope 的取值不对。", "scope isn't one of the allowed values.", lang)
            }
            scope = parsed
        }
        if shop != nil, scope == .power {
            return AssistantNumbers.invalid("shop 只能配 limits 用。", "shop only goes with scope limits.", lang)
        }

        let snapshot = AssistantNumbers.reading(at: ctx.now) {
            Self.snapshot(scope: scope, suggestion: scopeGiven && scope == .power, shop: shop, context: ctx.modelContext, lang: lang)
        }
        var shown: Bool?
        if show {
            let out = presenter ?? ctx.services.presenter
            shown = AssistantNumbers.reading(at: ctx.now) { Self.present(snapshot, out: out, ctx: ctx) }
        }
        var limits = snapshot.limits
        var dropped = 0
        let value = AssistantNumbers.fit(name.maxResultChars, make: {
            Self.json(snapshot, limits: limits, dropped: dropped, shown: shown)
        }, trim: {
            guard !limits.isEmpty else { return false }
            limits.removeLast()
            dropped += 1
            return true
        })
        return .ok(value)
    }

    // MARK: 取数

    struct Snapshot {
        var home: String
        /// nil = 没问电力（`scope: limits`）；`.some(nil)` = 问了、本期没设。
        var power: PowerEngine.PowerStatus??
        var suggestion: PowerEngine.Suggestion?
        var wantsLimits: Bool
        /// 定了额度的店（按街上的顺序）。
        var limits: [PowerEngine.ShopLimitStatus]
        /// 点名的那家店没定额度。
        var shopWithoutLimit: TransactionCategory?
        var lang: String
    }

    /// 读数（调用方已经把全局时钟钉在 `ctx.now`）。
    @MainActor
    static func snapshot(scope: Scope, suggestion wantsSuggestion: Bool, shop: TransactionCategory?, context: ModelContext,
                         lang: String) -> Snapshot {
        var s = Snapshot(home: E2Ledger.homeCurrency, power: nil, suggestion: nil, wantsLimits: scope != .power,
                         limits: [], shopWithoutLimit: nil, lang: lang)
        if scope != .limits { s.power = .some(PowerEngine.status(context: context)) }
        if wantsSuggestion { s.suggestion = PowerEngine.suggestionBreakdown(context: context) }
        if scope != .power {
            let shops = shop.map { [$0] } ?? ShopsEngine.openShops(context: context)
            s.limits = shops.compactMap { PowerEngine.shopStatus($0, context: context) }
            if let shop, s.limits.isEmpty { s.shopWithoutLimit = shop }
        }
        return s
    }

    // MARK: 返回

    @MainActor
    static func json(_ s: Snapshot, limits: [PowerEngine.ShopLimitStatus], dropped: Int, shown: Bool?) -> AssistantJSON {
        var pairs: [(String, AssistantJSON?)] = [("cur", .string(s.home)), ("basis", .string(AssistantBasis.power.rawValue))]
        if let power = s.power {
            pairs.append(("power", power.map { powerJSON($0, withBasis: false, home: s.home) } ?? ["none": true]))
        }
        if let g = s.suggestion {
            let code = E2Ledger.code(g.currencyCode)
            pairs.append(("suggestion", ["amount": AssistantNumbers.money(g.plainAmount, code),
                                         "income": AssistantNumbers.money(g.basis, code),
                                         "fixed": AssistantNumbers.money(g.fixedBills, code),
                                         "auto_save": AssistantNumbers.money(g.autoSave, code)]))
        }
        var rows: [AssistantJSON] = []
        if s.wantsLimits {
            rows = limits.prefix(maxLimits).map { limitJSON($0, lang: s.lang) }
            if let shop = s.shopWithoutLimit {
                rows = [["shop": .string(ShopNaming.displayName(shop, lang: s.lang)), "none": true]]
            }
            let more = dropped + max(0, limits.count - maxLimits)
            if more > 0 { pairs.append(("more_limits", .number(Double(more)))) }
        }
        if let shown { pairs.append(("shown", .bool(shown))) }
        guard case .object(var out) = AssistantJSON.compact(pairs) else { return .null }
        // 问了额度而一家都没定：空数组照样给（`compact` 会丢空数组，模型要看得出「问过了、没有」）。
        if s.wantsLimits { out["limits"] = .array(rows) }
        return .object(out)
    }

    /// 电力那一格：`{amount, spent, left, per_day, days_left, state, cur?, basis?}`（`get_overview` 共用，那边每一块各带口径名）。
    /// `per_day` 是屏上那个整数（「每天还能 £53」= 318.20 / 6 四舍五入）；其余按币种最小单位。
    /// `cur`：电力是按设它那一刻的主币种记的（`PowerPlan.currencyCode`），中途换了主币种它不跟着变 —— 和外层 `cur`（现在的主币种）
    /// 不一样时这一格写出自己的币种（第四轮 W2，审查清单 B10-3：原来外层写 JPY、里面是按 GBP 设的 1,200，读成 ¥1,200）。
    /// `home` 不给 = 不比（`get_overview` 只在电力的币种就是那条街的币种时才给这一块，用不着）。
    static func powerJSON(_ p: PowerEngine.PowerStatus, withBasis: Bool, home: String? = nil) -> AssistantJSON {
        let code = E2Ledger.code(p.currencyCode)
        let ownCurrency = home.map { E2Ledger.code($0) != code } ?? false
        return .compact([("amount", AssistantNumbers.money(p.amount, code)),
                         ("spent", AssistantNumbers.money(p.spent, code)),
                         ("left", AssistantNumbers.money(p.left, code)),
                         ("per_day", AssistantNumbers.wholeMoney(p.perDayLeft)),
                         ("days_left", .number(Double(p.daysLeft))),
                         ("state", .string(stateValue(p.state))),
                         ("cur", ownCurrency ? .string(code) : nil),
                         ("basis", withBasis ? .string(AssistantBasis.power.rawValue) : nil)])
    }

    /// 一家店的额度：`{shop, limit, spent, left, state}`。`shop` 用店的显示名。
    /// `state` 一直带（取值同电力那一格，`stateValue`：normal / fast / out）—— 第五批 W19 追加（总控 11-15）：原来节奏稳的店不带，
    /// 真模型问「花得快不快」时只好说「光看这几个数看不出来」，而卡上写着「稳」。
    @MainActor
    static func limitJSON(_ l: PowerEngine.ShopLimitStatus, lang: String) -> AssistantJSON {
        let code = E2Ledger.code(l.currencyCode)
        return .compact([("shop", .string(ShopNaming.displayName(canonical: l.shopName, lang: lang))),
                         ("limit", AssistantNumbers.money(l.limit, code)),
                         ("spent", AssistantNumbers.money(l.spent, code)),
                         ("left", AssistantNumbers.money(l.left, code)),
                         ("state", .string(stateValue(l.state)))])
    }

    /// 给模型的 `state` 取值（W10 跟进三 ③）：`PowerEngine` 的 `low` 在工具边界上换成 `fast` —— `low` 的意思是「剩的比按天平摊的少」，
    /// 卡上印「有点快」/ "A bit fast"，模型却照字面说成 "the pace is low"，正好读反。引擎的枚举不改名。
    static func stateValue(_ state: PowerEngine.PowerStatus.State) -> String {
        switch state {
        case .normal: return "normal"
        case .low: return "fast"
        case .out: return "out"
        }
    }

    // MARK: show: true

    /// 问了电力且设了 ⇒ 街上那一条电力条；只问一家店的额度 ⇒ 一张答案卡（「COFFEE · 额度」· 剩多少 ·「额度 £120 · 还有 6 天 · 节奏稳」）。
    /// 别的情况没有对应的卡 ⇒ 不摆、回 false。
    @MainActor
    static func present(_ s: Snapshot, out: any AssistantAnswerPresenting, ctx: AssistantToolContext) -> Bool {
        if let p = s.power, let power = p {
            return out.showPower(currency: E2Ledger.code(power.currencyCode), tool: .getBudget, ctx: ctx)
        }
        guard s.limits.count == 1, let l = s.limits.first else { return false }
        let lang = ctx.lang
        let code = E2Ledger.code(l.currencyCode)
        let limit = KeeperMoney.whole(l.limit, code)
        let text = l.state == .out
            ? L("额度 \(limit) 见底了 · 多出 \(KeeperMoney.exact(l.over, code))，还有 \(l.daysLeft) 天。",
                "Limit \(limit) has run out · \(KeeperMoney.exact(l.over, code)) over, \(l.daysLeft) days to go.", lang)
            : L("额度 \(limit) · 还有 \(l.daysLeft) 天 · \(l.paceLabel(lang: lang))。",
                "Limit \(limit) · \(l.daysLeft) days to go · \(l.paceLabel(lang: lang)).", lang)
        let card = KeeperAnswerCardModel(k: KeeperCopy.answerTitle(subject: l.shopName, periodLabel: L("额度", "LIMIT", lang)),
                                         big: KeeperMoney.exact(max(0, l.left), code),
                                         text: KeeperSay(text, bold: [limit]))
        return out.showAnswer(card, tool: .getBudget, view: "limit", filter: nil, count: nil,
                              totals: [AssistantMoneyTotal(cur: code, total: MoneyRounding.round(l.left, to: code))], ctx: ctx)
    }
}
