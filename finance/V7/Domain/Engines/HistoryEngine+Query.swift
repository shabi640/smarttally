//
//  HistoryEngine+Query.swift
//  finance · v7 引擎 E5（契约 §5.5；UI-SPEC §3.14「回执（52）」）
//
//  52 屏的读口：留 20 条、筛「全部 / 掌柜做的 / 我做的 / 自动的」、黑块上的计数、点一条跳到它改的东西。
//  ⛔ 不改 C1 的 `HistoryEngine.swift` 核心（`recent` / `record` / `trim` 在那边）。
//
//  口径：
//  · 列表**不含**「撤销了 …」那种回执（kind == undo）：被撤销的那条留在原位、`undoneAt` 有值，UI 划掉、标「已撤销」——
//    52 屏「合并 宠物铺 → 日用铺 · 当天又撤销了〔已撤销〕」就是这样，稿里没有单独一行「撤销了 合并 …」。
//  · 筛选是在**这 20 条里**筛：52 屏黑块「掌柜做的 9 · 我做的 8 · 自动 3」加起来正好 20（夹具「记了星巴克」变体之后）。
//

import Foundation
import SwiftData

extension HistoryEngine {

    /// 52 屏的列表：最近 `limit` 条（新的在前），不含「撤销了 …」。`limit ≤ 0` = 全部。
    static func visible(limit: Int = 20, context: ModelContext) -> [ChangeRecord] {
        let undoKind = ChangeKind.undo.rawValue
        var descriptor = FetchDescriptor<ChangeRecord>(predicate: #Predicate { $0.kind != undoKind },
                                                       sortBy: [SortDescriptor(\.at, order: .reverse)])
        if limit > 0 { descriptor.fetchLimit = limit }
        return (try? context.fetch(descriptor)) ?? []
    }

    /// 筛选胶囊：`nil` = 全部；否则只留这个操作者做的（在最近 `limit` 条里筛）。
    static func filter(actor: ChangeActor?, limit: Int = 20, context: ModelContext) -> [ChangeRecord] {
        let rows = visible(limit: limit, context: context)
        guard let actor else { return rows }
        return rows.filter { $0.actor == actor.rawValue }
    }

    /// 52 屏黑块：几条、最早哪天、三种操作者各几条、撤销过几条。
    struct Summary: Equatable {
        var count: Int
        var oldest: Date?
        var keeper: Int
        var me: Int
        var auto: Int
        var undone: Int
    }

    static func summary(limit: Int = 20, context: ModelContext) -> Summary {
        let rows = visible(limit: limit, context: context)
        return Summary(count: rows.count,
                       oldest: rows.map(\.at).min(),
                       keeper: rows.filter { $0.actor == ChangeActor.keeper.rawValue }.count,
                       me: rows.filter { $0.actor == ChangeActor.me.rawValue }.count,
                       auto: rows.filter { $0.actor == ChangeActor.auto.rawValue }.count,
                       undone: rows.filter { $0.undoneAt != nil }.count)
    }

    /// 点一条跳到它改的那样东西：(改了什么, 第一个涉及的 id)。
    /// kind 认不出（库里有新版本写的串）→ nil；没有涉及 id 的（结账日、排序以外的设置）→ `entityID == nil`，UI 按 kind 去对应页。
    /// 「撤销了 …」那条的第一个 id 是被撤销的那条回执自己的 id。
    static func entityRoute(for record: ChangeRecord) -> (kind: ChangeKind, entityID: UUID?)? {
        guard let kind = record.changeKind else { return nil }
        return (kind, record.entityIDs.first)
    }

    /// 按 id 找一条回执（UI 点「撤销」时手里只有 id 的情形）。
    static func record(id: UUID, context: ModelContext) -> ChangeRecord? {
        let descriptor = FetchDescriptor<ChangeRecord>(predicate: #Predicate { $0.id == id })
        return (try? context.fetch(descriptor))?.first
    }
}
