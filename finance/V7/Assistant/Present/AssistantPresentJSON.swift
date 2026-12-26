//
//  AssistantPresentJSON.swift
//  finance · v7 AI 接口批 · 展示回执里的数（单元 B1；契约 docs/v7/ai/AI-CONTRACTS.md §2.6 / §2.8）
//
//  月结单卡 / 趋势卡 / 某一天的卡的数只有一个出处（A2 的 `KeeperCardDataBuilder`）；这里只把它**编**成返回给模型的 JSON，
//  字段名逐格照规格 §4.4（`period{key, from, to}` `final` `total{cur,total}` `count` `lines[{shop,total,count}]` `vs_previous`
//  `power_left` `closed_days` `flags`；`cur` `points[[key,total]]` `top[{shop,total}]`；`date` `status` `count` `totals` `rows` `more` `km`）。
//  ⛔ 不另算：金额只做「按币种最小单位取整」（`MoneyRounding.round`），趋势的数照卡上印的取整到元（稿图 82 印「£14,590」）。
//
//  另有一个「守上限」的小工具：返回超过规格的字符上限时，从后往前去掉行（行是最长、最可省的那一格），不截半个对象。
//

import Foundation
import SwiftData

@MainActor
enum AssistantPresentJSON {

    // MARK: 月结单

    static func statement(_ d: KeeperStatementCardData) -> [(String, AssistantJSON?)] {
        let cur = d.currency
        let flags = [KeeperStatementCardData.Flag.full, .held, .saved].filter { d.flags.contains($0) }.map { AssistantJSON.string($0.rawValue) }
        let lines: [AssistantJSON] = d.lines.prefix(AssistantLimits.readDefaultRows).map {
            ["shop": .string($0.name), "total": .number(MoneyRounding.round($0.total, to: cur)), "count": .number(Double($0.count))]
        }
        return [("period", ["key": .string(d.periodKey), "from": .string(d.from), "to": .string(d.to)]),
                ("final", .bool(d.isFinal)),
                ("total", ["cur": .string(cur), "total": .number(MoneyRounding.round(d.total, to: cur))]),
                ("count", .number(Double(d.count))),
                ("lines", .array(lines)),
                ("vs_previous", d.vsPrevious.map { .number(MoneyRounding.round($0, to: cur)) }),
                ("power_left", d.powerLeft.map { .number(MoneyRounding.round($0, to: cur)) }),
                ("closed_days", .string("\(d.closedDays)/\(d.days)")),
                ("flags", .array(flags))]
    }

    // MARK: 趋势

    static func trend(_ d: KeeperTrendCardData) -> [(String, AssistantJSON?)] {
        let points: [AssistantJSON] = d.points.map { .array([.string($0.key), .number($0.total.rounded())]) }
        let top: [AssistantJSON] = d.top.prefix(AssistantLimits.readDefaultRows).map {
            ["shop": .string($0.name), "total": .number($0.total.rounded())]
        }
        return [("cur", .string(d.currency)), ("points", .array(points)), ("top", .array(top))]
    }

    // MARK: 某一天

    /// `rows` 是那天新的在上的前 3 张（卡上先印的就是这 3 行）。`km` 只在路线那一种给。
    /// `more` 不在这里定：调用方把 `total: d.count` 交给 `fit`，裁完行再按实际给了几行算（R2-L2）。
    static func day(_ d: KeeperDayCardData, withKm: Bool, ctx: AssistantToolContext) -> [(String, AssistantJSON?)] {
        let shown = receipts(Array(d.receiptIDs.prefix(AssistantLimits.readDefaultRows)), context: ctx.modelContext)
        return [("date", .string(d.dayKey)),
                ("status", .string(d.status.rawValue)),
                ("count", .number(Double(d.count))),
                ("totals", .array(plainTotals(d.totals))),
                ("rows", .array(AssistantRow.json(shown, lang: ctx.lang))),
                ("km", withKm ? d.routeKm.map { .number(($0 * 10).rounded() / 10) } : nil)]
    }

    // MARK: 共用

    /// 每张展示回执开头那三格：`shown: true`、`surface`、`view`。
    static func head(_ surface: AssistantSurface, _ view: String) -> [(String, AssistantJSON?)] {
        [("shown", .bool(true)), ("surface", .string(surface.rawValue)), ("view", .string(view))]
    }

    /// 按币种的合计只出 `{cur, total}`（规格 §4.4 的 `totals`；张数不进）。
    static func plainTotals(_ totals: [AssistantMoneyTotal]) -> [AssistantJSON] {
        totals.map { AssistantMoneyTotal(cur: $0.cur, total: $0.total).json }
    }

    /// 按 id 取小票，保持给的先后；库里已经没有的跳过。
    static func receipts(_ ids: [UUID], context: ModelContext) -> [Transaction] {
        ids.compactMap { id in
            var descriptor = FetchDescriptor<Transaction>(predicate: #Predicate { $0.id == id })
            descriptor.fetchLimit = 1
            return (try? context.fetch(descriptor))?.first
        }
    }

    /// 守上限：超了就从 `rowsKey` 那个数组的末尾一行行去掉（还超就去掉 `optionalKeys` 里的格），直到放得下。
    /// 放不下也不崩：回最后那一版（注册表在 DEBUG 下会报超限）。
    /// `total`：一共有几行（给了就由这里定 `more` 格）—— `more` 在裁行**之后**按「实际给了几行 < 一共几行」算（R2-L2：
    /// 正好 3 张、商户 / 备注长，裁到 1–2 行时以前还说 `more: false`）。`more: true` 那一格本身也算进上限。
    static func fit(_ pairs: [(String, AssistantJSON?)], limit: Int, rowsKey: String? = nil, optionalKeys: [String] = [],
                    total: Int? = nil) -> AssistantJSON {
        var pairs = pairs
        func syncMore() {
            guard let total, let rowsKey, let rows = pairs.first(where: { $0.0 == rowsKey })?.1?.arrayValue else { return }
            let more = AssistantJSON.bool(rows.count < total)
            if let i = pairs.firstIndex(where: { $0.0 == "more" }) { pairs[i].1 = more } else { pairs.append(("more", more)) }
        }
        syncMore()
        var value = AssistantJSON.compact(pairs)
        if let rowsKey, let index = pairs.firstIndex(where: { $0.0 == rowsKey }) {
            while value.renderedCount > limit, var rows = pairs[index].1?.arrayValue, !rows.isEmpty {
                rows.removeLast()
                pairs[index].1 = .array(rows)
                syncMore()
                value = .compact(pairs)
            }
        }
        for key in optionalKeys where value.renderedCount > limit {
            pairs.removeAll { $0.0 == key }
            value = .compact(pairs)
        }
        return value
    }
}
