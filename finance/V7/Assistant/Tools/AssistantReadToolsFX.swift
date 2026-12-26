//
//  AssistantReadToolsFX.swift
//  finance · v7 AI 接口批第四轮 · 单元 W8：get_exchange_rate（规格之外新增的只读工具；定义在 `scripts/v7/ai/tool-extras.json`）
//
//  外币街（25 屏）印着「这条街 5 天 · ¥58,900 · 23 张」「≈ £310 只是参考」和每行小字里的「≈ £2.6」，工具原来一个都不给 ——
//  模型只能回「应用不换算」，或者自己乘（审查清单 B3）。
//  ⭐ 每个数的出处都是界面上那一处的同一个函数：
//  · 汇率表 = `ExchangeRateService().readCache()`：外币街 `StreetHome.loadRate` 第一步读的就是这张缓存，换算用同一个 `rate(from:to:)`
//    （1 个外币 = 多少主币种）。`per_home`（1 个主币种 = 多少外币）是同一张表反过来查的那一格。
//  · 那条街的数 = `StreetEngine.streetTotals(currency:)`（25 屏「这条街 N 天 · 合计 · N 张」同一个函数：全部时间、只算店里的小票）。
//  · 折算 = 金额 × 汇率，取整照 `STMoney.approx`（≥ 100 取整，否则一位小数）—— 25 屏那句「≈ £310」与每行的「≈ £2.6」就是这么印的。
//  ⛔ 不打网：这里不调 `status(currencies:target:)`。取汇率的那一下只在用户打开外币街时发生（已有的那条路，请求里只有一个币种码，
//    `ExchangeRateService` 文件头），工具不多出一种联网。缓存不是今天按主币种取的那张（`status` 判「今天的」那一条：
//    `day == 今天 && base == 主币种`）⇒ `stale: true`；报价日 `rate_day`（`rateDay`：供应方报的日子，没有就是抓到那天）永远给。
//  · 手机上一张表都没有 ⇒ `unavailable`（外币街那时也一个 ≈ 都不印）；表里没有点名的那个币种 ⇒ `unavailable`。
//  只读：⛔ 不写库、不写缓存。⛔ 折算出来的数永远不和主币种的数相加（说明里写着，`basis: fx_approx`）。
//

import Foundation
import SwiftData

struct AssistantToolGetExchangeRate: AssistantTool {
    let name = AssistantToolName.getExchangeRate

    /// 没点名币种时最多列几条外币街（街的顺序 = `StreetEngine.currencies`：第一次出现的先后）。
    static let maxCurrencies = 4

    /// 汇率表从哪读：nil = 外币街那一处的同一份（`ExchangeRateService()`，`UserDefaults.standard` 里那张缓存）。
    /// 单测换一个带假抓取的服务，证明这里一次都不抓。
    var service: ExchangeRateService? = nil

    func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult {
        let lang = ctx.lang
        if let bad = AssistantNumbers.requireObject(input, lang) { return bad }
        let requested: String?
        switch AssistantNumbers.currency(input, lang) {
        case .failure(let e): return .failed(e)
        case .success(let c): requested = c
        }
        var amount: Double?
        if let raw = input["amount"] {
            guard let v = raw.doubleValue, v.isFinite, v >= 0 else {
                return AssistantNumbers.invalid("amount 要是不小于 0 的数。", "amount must be a number of 0 or more.", lang)
            }
            guard requested != nil else {
                return AssistantNumbers.invalid("amount 要和 currency 一起给（说明是哪个币种的钱）。", "amount needs currency (the currency it is in).", lang)
            }
            amount = v
        }
        let home = E2Ledger.homeCurrency
        if let requested, requested == home {
            return AssistantNumbers.invalid("\(requested) 就是主币种，不用折算。", "\(requested) is the home currency; there's nothing to convert.", lang)
        }
        guard let table = (service ?? ExchangeRateService()).readCache() else {
            return .failed(AssistantToolError(.unavailable, Self.noRatesLine(lang)))
        }

        // 列哪几个币种：点名了就那一个；没点名 = 账上的外币街（主币种那条不算）。
        let codes: [String]
        if let requested {
            codes = [requested]
        } else {
            codes = AssistantNumbers.reading(at: ctx.now) { StreetEngine.currencies(context: ctx.modelContext) }.filter { $0 != home }
            guard !codes.isEmpty else {
                return .failed(AssistantToolError(.notFound, L("账上没有别的币种的街；要折算哪个币种，就给 currency。",
                                                               "There's no foreign-currency street; pass currency to convert one.", lang)))
            }
        }
        var entries: [AssistantJSON] = []
        var missing = 0
        for code in codes {
            guard let rate = table.rate(from: code, to: home), let back = table.rate(from: home, to: code) else {
                if requested != nil {
                    return .failed(AssistantToolError(.unavailable, L("手机上的汇率表里没有 \(code)，折算不了。",
                                                                      "The exchange rates on this phone don't include \(code).", lang)))
                }
                missing += 1
                continue
            }
            let street = AssistantNumbers.reading(at: ctx.now) { StreetEngine.streetTotals(currency: code, context: ctx.modelContext) }
            let streetJSON: AssistantJSON? = street.count > 0 ? .compact([
                ("since", street.since.map(AssistantNumbers.day)),
                ("days", .number(Double(street.days))),
                ("total", AssistantNumbers.money(street.total, code)),
                ("count", .number(Double(street.count))),
                ("approx", .number(Self.approx(street.total * rate))),
            ]) : nil
            entries.append(.compact([
                ("cur", .string(code)),
                ("rate", Self.rateNumber(rate)),
                ("per_home", Self.rateNumber(back)),
                ("street", streetJSON),
                ("amount", amount.map { (v: Double) -> AssistantJSON in
                    ["value": AssistantNumbers.money(v, code), "approx": .number(Self.approx(v * rate))]
                }),
            ]))
        }
        guard !entries.isEmpty else {
            return .failed(AssistantToolError(.unavailable, L("手机上的汇率表里没有这几条街的币种，折算不了。",
                                                              "The exchange rates on this phone don't cover these streets' currencies.", lang)))
        }
        let stale = !(table.day == ExchangeRateService.dayString(ctx.now) && table.base == home)
        var shown = Array(entries.prefix(Self.maxCurrencies))
        let total = entries.count
        let value = AssistantNumbers.fit(name.maxResultChars, make: {
            .compact([("basis", .string(AssistantBasis.fxApprox.rawValue)),
                      ("home", .string(home)),
                      ("rate_day", .string(table.rateDay)),
                      ("stale", stale ? .bool(true) : nil),
                      ("rates", .array(shown)),
                      ("more", total > shown.count ? .number(Double(total - shown.count)) : nil),
                      ("not_in_table", missing > 0 ? .number(Double(missing)) : nil)])
        }, trim: {
            guard shown.count > 1 else { return false }
            shown.removeLast()
            return true
        })
        return .ok(value)
    }

    /// 25 屏「≈ £310」「≈ £2.6」的那个数：≥ 100 取整，否则一位小数（`STMoney.approx` 的取整，四舍五入远离 0）。
    static func approx(_ value: Double) -> Double {
        let a = abs(value)
        let rounded = a >= 100 ? a.rounded() : (a * 10).rounded() / 10
        return value < 0 ? -rounded : rounded
    }

    /// 汇率进 JSON：6 位有效数字。⚠️ `AssistantJSON.numberText` 只留 4 位小数：1 日元 = 0.00526 英镑会印成 0.0053，
    /// 1 越南盾直接印成 0 —— 所以这一格用原样写回的十进制原文（`.verbatimNumber`）。整数或 4 位小数以内写得下的照旧是 `.number`。
    static func rateNumber(_ rate: Double) -> AssistantJSON {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.numberStyle = .decimal
        f.usesGroupingSeparator = false
        f.usesSignificantDigits = true
        f.minimumSignificantDigits = 1
        f.maximumSignificantDigits = 6
        guard let text = f.string(from: NSNumber(value: rate)), let value = Double(text), value.isFinite, value > 0 else {
            return .number(rate)
        }
        return AssistantJSON.numberText(value) == text ? .number(value) : .verbatimNumber(text)
    }

    /// 手机上一张汇率表都没有时回给模型的那句。「怎么到那条街」说成屏上的入口，叫法照帮助 `street.multi_currency` 现成的
    /// （街区顶上币种的胶囊 / a currency pill at the top of the Street；本期有那个币种的小票才有那颗胶囊，`StreetHomeModel` 摆胶囊那一段）。
    /// WIN-030：原来只说「打开那条外币街时会去取」，模型不知道那一页在屏上叫什么，29 次里 1 次把 `show_page` 的页面 id 写进了回话。
    /// ⛔ 这里不写任何带下划线的内部名字（`AIW8Win029Tests.exchangeRateLinesCarryNoInternalNames`）。
    static func noRatesLine(_ lang: String) -> String {
        L("手机上还没有汇率（本期有外币小票时，点街区顶上那个币种的胶囊就会去取），现在折算不了。",
          "No exchange rates on this phone yet, so nothing can be converted; tapping a currency pill at the top of the Street (one per currency with receipts this period) fetches them.", lang)
    }
}
