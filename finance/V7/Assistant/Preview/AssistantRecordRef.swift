//
//  AssistantRecordRef.swift
//  finance · v7 AI 接口批 · 回执 id 的短写法（单元 C1；规格 §5.4 / §5.5 的 `record_id`）
//
//  规格的例子写 `"record_id": "r_5514"`，没定格式；契约也没定。C1 定为 `r_` + 回执 UUID 去掉连字符、小写的前 8 位
//  （同小票短 id `AssistantShortID` 的口径，前缀 `r_` 让模型分得清这是回执不是小票）。
//  `propose_undo.target` 认三种写法：`r_xxxxxxxx`、≥ 8 位十六进制前缀、完整 UUID。
//  ⚠️ `get_history`（B4）、`get_receipt.last_change`（B2）、C2 / C3 的写入返回的 `record_id` 要用同一个函数，
//     否则模型拿着一种写法来撤销会对不上 —— 写进了 C1-NOTES 的「需要总控裁定」。
//

import Foundation
import SwiftData

enum AssistantRecordRef {

    static let prefix = "r_"

    /// 回执 id 的短写法：`r_` + 8 位。实现只留一处（`AssistantShortID.record`，B2 的 `last_change` 也用它），这里转调（FX-E）。
    static func short(_ id: UUID) -> String { AssistantShortID.record(id) }

    /// 按短写法 / 完整 UUID 找一条回执（只在最近 200 条里找：更老的已经被裁掉，规格 §5.5「超过 200 条被裁掉的回执撤不了」）。
    /// 找不到 `not_found`；前缀撞了两条以上 `ambiguous`（附候选）。
    @MainActor
    static func record(_ text: String, context: ModelContext, lang: String) -> Result<ChangeRecord, AssistantToolError> {
        var raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.lowercased().hasPrefix(prefix) { raw = String(raw.dropFirst(prefix.count)) }
        if let full = UUID(uuidString: raw) {
            if let hit = HistoryEngine.record(id: full, context: context) { return .success(hit) }
            return .failure(AssistantToolError(.notFound, AssistantWriteToolsReceiptCopy.recordNotFound(lang)))
        }
        let recent = HistoryEngine.recent(limit: 200, context: context)
        let hits = recent.filter { AssistantShortID.matches(raw, $0.id) }
        switch hits.count {
        case 0:
            return .failure(AssistantToolError(.notFound, AssistantWriteToolsReceiptCopy.recordNotFound(lang)))
        case 1:
            return .success(hits[0])
        default:
            return .failure(AssistantToolError(.ambiguous, AssistantWriteToolsReceiptCopy.recordAmbiguous(hits.count, lang),
                                               candidates: hits.prefix(AssistantLimits.maxCandidates).map { json($0, lang: lang) }))
        }
    }

    /// 一条回执给模型看的样子：`{record_id, title}`（`propose_undo` 的 `undone`、候选）。
    static func json(_ record: ChangeRecord, lang: String) -> AssistantJSON {
        ["record_id": .string(short(record.id)), "title": .string(L(zh: record.titleZh, en: record.titleEn, lang))]
    }
}
