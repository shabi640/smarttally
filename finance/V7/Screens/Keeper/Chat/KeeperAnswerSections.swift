//
//  KeeperAnswerSections.swift
//  finance · v7 AI 接口批 · 第五轮新稿 R5A：答案卡下面那张小票的行怎么分两截（稿图 187 / 188；UI-SPEC §3.24「钱庄答案卡上别的币种的欠条」2–4）
//
//  · 主币种的行在前（保持出卡的一方给的先后：新的在上 / 大的在上），别的币种排在后面、一个币种一组（照 `KeeperAnswerOthers.items` 的先后 = 币种码升序）；
//  · 每个别的币种第一行前面一道小标题（`.rc .curhead`：「EUR · 欧元 · 另算 ｜ 1 张欠条 · €40」，`KeeperAnswerCurrencyCopy.head`），⛔ 不按日期混着排；
//  · 别的币种的行金额带自己的符号（「€40.00」「¥5,000」；退款 / 收回来的绿「+」照旧由行自己画）；主币种的行照旧不带；
//  · 收起时先印的 3 行就是这个先后的前 3 行（主币种的先印）。
//  卡上没有 `others`（只有一个币种）= 原样，不动行。行的写法本身照旧：小票 `KeeperCardRows`、我欠别人的欠条 `KeeperIOUOweCard`。
//  · 分栏的卡（钱两个方向都有，`split`）里欠条本身那几行也带方向标（§3.24「下面贴的小票：两个方向都有时，每一行名字后面带一颗方向标」，190）。
//

import Foundation
import SwiftData

@MainActor
enum KeeperAnswerSections {

    struct Result {
        /// 排好的行（主币种在前），收起 / 展开都从它切。
        var rows: [STReceiptRowModel]
        /// 小标题：键 = 它下面那一行（这个币种的第一行）的 id。
        var heads: [String: KeeperSlipCurHeadModel]
    }

    static func make(_ model: KeeperAnswerCardModel, context: ModelContext, lang: String) -> Result {
        let ids = model.receiptIDs
        var codes: [String: String] = [:]
        let rows: [STReceiptRowModel]
        switch model.rowKind {
        case .iOweIOUs:
            // 一张欠条一行（94）：同 `KeeperIOUOweCard.rows`，这里顺手记下每一行的币种（`IOUEngine.row` 每次都要折一遍账，只取一次）。
            let ious = ids.compactMap { IOUEngine.row($0, context: context) }
            rows = ious.map { KeeperIOUOweCard.row($0, lang: lang) }
            for r in ious { codes[r.iouID.uuidString] = r.currency }
        case .receipts:
            rows = KeeperCardRows.rows(ids: ids, clock: .date, iouDirTags: model.split != nil, context: context, lang: lang)
            guard model.others != nil else { return Result(rows: rows, heads: [:]) }
            let fetched = (try? context.fetch(FetchDescriptor<Transaction>(predicate: #Predicate { ids.contains($0.id) }))) ?? []
            for t in fetched { codes[t.id.uuidString] = t.currencyCode }
        }
        guard let others = model.others else { return Result(rows: rows, heads: [:]) }
        return arrange(rows, codes: codes, others: others, lang: lang)
    }

    /// 分两截（纯函数，单测直接调）。`codes`：行 id → 币种码（取不到的当主币种）。
    static func arrange(_ rows: [STReceiptRowModel], codes: [String: String], others: KeeperAnswerOthers,
                        lang: String) -> Result {
        let main = AssistantAnswerCurrencies.code(others.main)
        func code(_ r: STReceiptRowModel) -> String { AssistantAnswerCurrencies.code(codes[r.id] ?? main) }
        var out = rows.filter { code($0) == main }
        let rest = rows.filter { code($0) != main }
        let listed = others.items.map(\.code)
        let order = listed + Set(rest.map(code)).subtracting(listed).sorted()
        var heads: [String: KeeperSlipCurHeadModel] = [:]
        for c in order {
            let group = rest.filter { code($0) == c }
            guard let first = group.first else { continue }
            let item = others.items.first { $0.code == c } ?? KeeperAnswerOthers.Item(code: c, total: nil, count: group.count)
            let h = KeeperAnswerCurrencyCopy.head(item, unit: others.unit(of: item), lang)
            heads[first.id] = KeeperSlipCurHeadModel(left: h.left, right: h.right)
            out += group.map { withSymbol($0, code: c) }
        }
        return Result(rows: out, heads: heads)
    }

    /// 别的币种的行金额带上自己的符号（187 第 3 条）：「40.00」→「€40.00」、「−150.00」→「−€150.00」；已经带了的（钱庄行 W10 起就带）不重复。
    static func withSymbol(_ row: STReceiptRowModel, code: String) -> STReceiptRowModel {
        let symbol = STMoney.symbol(code)
        guard !row.amount.contains(symbol.trimmingCharacters(in: .whitespaces)) else { return row }
        var r = row
        r.amount = row.amount.hasPrefix("−") ? "−" + symbol + row.amount.dropFirst() : symbol + row.amount
        return r
    }
}
