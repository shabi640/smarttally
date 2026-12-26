//
//  AssistantReadToolsNumbers.swift
//  finance · v7 AI 接口批 · 读取：P0 的三个数字接口（单元 B3；规格 §5.3）
//
//  get_overview · get_spending · get_budget —— 三个接口各在一份 `AssistantReadToolsNumbers+<名字>.swift` 里，这里是共用的零件。
//  第四轮 W8 在规格之外加的 get_exchange_rate（`AssistantReadToolsFX.swift`）也挂在这份名单上（同是「现成的数」，同一道读取的门）。
//  数字一律带口径名 `basis`（`AssistantBasis`），按币种分开；引擎拒答的组合照实回 `unsupported`，⛔ 不替引擎算。
//  `show: true` 时调 `ctx.services.presenter.showAnswer` / `showPower` 顺手摆卡（经 `AssistantAnswerPresenting` 这一层，单测可换替身）。
//
//  ⭐ 一个数只有一个出处：每个数都直接调界面上那一格用的同一个引擎函数（街区首页 `StreetHomeModel.load`、电力条 `PowerEngine.status`、
//    店页 `PowerEngine.shopStatus`、钱庄招牌 `StreetEngine.bank` …），⛔ 不在这里另写一份求和 / 区间 / 口径。
//  ⭐ 那几个读口自己读全局时钟（`StreetClock.now()`），没有 `now` 参数；接口的「现在」是 `ctx.now`（契约 §2.2 第 6 条）。
//    所以整次调用在 `AssistantNumbers.reading(at: ctx.now)` 里跑：把全局时钟钉在 `ctx.now`、跑完原样放回。
//    生产里 `ctx.now` 就是建上下文那一刻的 `StreetClock.now()`，钉住只是让这一次的十几个读口看同一个「现在」（不会有一半落在 0 点前、一半落在后）；
//    评测 / 单测里它让引擎在给定的那一刻读数。全程同步、在主 actor 上，没有 await 夹在中间。
//  三个接口都只读：⛔ 不写库、不发事件、不调 `renewIfNeeded` / `runDue` / `generateIfDue` / 收摊这类会写的函数。
//

import Foundation
import SwiftData

@MainActor
enum AssistantReadToolsNumbers {
    static var tools: [any AssistantTool] {
        AssistantReadGate.wrap([AssistantToolGetOverview(), AssistantToolGetSpending(), AssistantToolGetBudget(), AssistantToolGetExchangeRate()])
    }
}

// MARK: - show: true 的出口

/// 读取的 `show: true` 要用的两个展示方法（契约 §2.8，展示出口归 B1）。生产 = `ctx.services.presenter`；
/// 单测换成记录调用的替身（B1 合流前展示出口是骨架、恒回 false，接口照样回 `shown: false`）。
@MainActor
protocol AssistantAnswerPresenting: AnyObject {
    func showAnswer(_ card: KeeperAnswerCardModel, tool: AssistantToolName, view: String, filter: AssistantJSON?,
                    count: Int?, totals: [AssistantMoneyTotal], ctx: AssistantToolContext) -> Bool
    func showPower(currency: String, tool: AssistantToolName, ctx: AssistantToolContext) -> Bool
}

extension AssistantPresenter: AssistantAnswerPresenting {}

// MARK: - 共用零件

@MainActor
enum AssistantNumbers {

    /// 在 `now` 这一刻读引擎（见文件头）。嵌套调用也安全：里层放回的是外层钉的那个。
    static func reading<T>(at now: Date, _ body: () -> T) -> T {
        let saved = StreetClock.now
        StreetClock.now = { now }
        defer { StreetClock.now = saved }
        return body()
    }

    /// 一句 `invalid`。
    static func invalid(_ zh: String, _ en: String, _ lang: String) -> AssistantToolResult {
        .failed(AssistantToolError(.invalid, L(zh: zh, en: en, lang)))
    }

    /// 入参必须是对象。
    static func requireObject(_ input: AssistantJSON, _ lang: String) -> AssistantToolResult? {
        input.objectValue == nil ? invalid("入参要是一个对象。", "Input must be an object.", lang) : nil
    }

    /// `show` 参数：没给 = false；给了不是布尔 ⇒ nil（调用方回 `invalid`）。
    static func showFlag(_ input: AssistantJSON) -> Bool? {
        guard let raw = input["show"] else { return false }
        return raw.boolValue
    }

    /// `currency` 参数：三个字母、大写；没给 ⇒ `.success(nil)`。
    static func currency(_ input: AssistantJSON, _ lang: String) -> Result<String?, AssistantToolError> {
        guard let raw = input["currency"] else { return .success(nil) }
        let code = (raw.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard code.count == 3, code.allSatisfy({ $0.isASCII && $0.isLetter }) else {
            return .failure(AssistantToolError(.invalid, L("currency 要是三个字母的币种码。", "currency must be a 3-letter code.", lang)))
        }
        return .success(code)
    }

    /// `shop` 参数 → 库里那家店（中 / 英 / 规范名都认，同 `AssistantFilter.parse`）；没给 ⇒ `.success(nil)`；
    /// 认不出 ⇒ `not_found` + ≤ 3 个候选店。
    static func shop(_ input: AssistantJSON, ctx: AssistantToolContext) -> Result<TransactionCategory?, AssistantToolError> {
        guard let raw = input["shop"] else { return .success(nil) }
        guard let s = raw.stringValue else {
            return .failure(AssistantToolError(.invalid, L("shop 要是一串字。", "shop must be a string.", ctx.lang)))
        }
        let text = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return .success(nil) }
        guard let hit = ShopNaming.resolve(text, context: ctx.modelContext) else {
            return .failure(AssistantToolError(.notFound, L("没有叫「\(text)」的店。", "There's no shop called \"\(text)\".", ctx.lang),
                                               candidates: AssistantFilter.shopCandidates(text, ctx: ctx)))
        }
        return .success(hit)
    }

    /// 金额进 JSON：按币种的最小单位取整（`rendered()` 只管不印出 73.80000000000001）。
    static func money(_ value: Double, _ code: String) -> AssistantJSON {
        .number(MoneyRounding.round(value, to: code))
    }

    /// 屏上「每天还能 £53」那种整数写法（`STMoney.whole` 四舍五入到整数单位）。
    static func wholeMoney(_ value: Double) -> AssistantJSON {
        .number(value.rounded())
    }

    /// 一组店里的小票按币种合计：`[{cur, total, count}]`，主币种在前、其余按币种码。
    /// 求和走 `MoneyRounding.displaySum`（全 App 唯一的金额聚合口径：先逐笔取整再相加，账本 / 首页 / 掌柜同一个写法）。
    static func totals(_ rows: [Transaction], home: String) -> [AssistantMoneyTotal] {
        let homeCode = E2Ledger.code(home)
        let grouped = Dictionary(grouping: rows) { E2Ledger.code($0.currencyCode) }
        return grouped.keys.sorted { a, b in
            if (a == homeCode) != (b == homeCode) { return a == homeCode }
            return a < b
        }.map { code in
            let group = grouped[code] ?? []
            return AssistantMoneyTotal(cur: code, total: E2Ledger.sum(group, currency: code), count: group.count)
        }
    }

    /// 本地日历日键（`YYYY-MM-DD`）。
    static func day(_ date: Date) -> AssistantJSON { .string(StreetClock.dayKey(date)) }

    /// 返回裁到上限以内：`trim` 每次去掉一点（返回 false = 没得去了），直到 `make()` 的字符数不超过 `cap`。
    static func fit(_ cap: Int, make: () -> AssistantJSON, trim: () -> Bool) -> AssistantJSON {
        var value = make()
        while value.renderedCount > cap, trim() { value = make() }
        return value
    }
}
