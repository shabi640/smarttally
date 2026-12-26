//
//  AssistantWriteToolsChat.swift
//  finance · v7 AI 接口批 · 写入预览：在聊天里用确认小票办的五个（单元 C2；规格 §5.4）
//
//  propose_bulk_edit · propose_budget · propose_rule · propose_setting · propose_day_close（P1）
//  （`propose_setting` 的结账日 / 主币种用现有弹层预选好，四个开关用确认小票。）
//
//  五个接口共用契约 §2.12 的标准写法（照 C1 `AssistantWriteToolsReceiptEdit.swift` 的姿势）：
//  1. 校验、解析对象；不合法 → 直接回错误，什么都不摆、不登记；
//  2. `dry_run: true` → 只算「会怎样」，不摆、不登记、不写；
//  3. 否则 `register` → 建确认小票（字全部在这里拼好）→ `attach` → 摆进这一轮 → `wait`，把结果原样返回；
//  4. `apply` 闭包只在用户按了「好」那一刻跑：先比对登记时拍下的样子，变了 ⇒ 抛 `AssistantPreviewFailure`（`failed`，一个字节都不写），
//     再调带校验的写入函数。⛔ 不走 `keeperApply`。
//  写进回执的那几种，回执记成掌柜做的、小字带「掌柜 ·「你那句话」」（52 屏，同 `KeeperEngine.annotate`）。
//

import Foundation
import SwiftData

@MainActor
enum AssistantWriteToolsChat {
    /// 过门（W3 · 清单 D1）：定义之外的键 ⇒ invalid（`AssistantWriteGate`）。
    static var tools: [any AssistantTool] {
        AssistantWriteGate.wrap([ProposeBulkEditTool(), ProposeBudgetTool(), ProposeRuleTool(), ProposeSettingTool(), ProposeDayCloseTool()])
    }

    /// 画在聊天里的那一段：登记 → 建卡（拿到预览 id 才能印号）→ 挂上 → 摆进这一轮 → 等用户按。
    /// `apply` 拿到的第二个参数是按下去那一刻（`applyingAt`；无界面入口里退回 `ctx.now`）。
    static func confirm(_ tool: AssistantToolName, ctx: AssistantToolContext, target: AssistantJSON, changed: AssistantJSON,
                        card: (_ previewID: String) -> KeeperConfirmCardModel,
                        apply: @escaping @MainActor (_ final: AssistantJSON?, _ now: Date) throws -> AssistantPreviewOutcome) async -> AssistantToolResult {
        let previews = ctx.services.previews
        let fallbackNow = ctx.now
        let id = previews.register(tool: tool, surface: .chat, target: target, changed: changed, now: ctx.now,
                                   turn: ctx.turn, lang: ctx.lang) { [weak previews] final in
            try apply(final, previews?.applyingAt ?? fallbackNow)
        }
        let model = card(id)
        previews.attach(id, confirm: model)
        ctx.turn?.add(.confirm(model))
        let outcome = await previews.wait(id)
        return .ok(outcome.json(previewID: id))
    }

    /// `dry_run`（三个接口共用的读法）。
    static func dryRun(_ input: AssistantJSON, lang: String) throws -> Bool {
        try AssistantReceiptInput.bool(input, "dry_run", lang: lang) ?? false
    }

    /// 一格必填的枚举字符串：没给 / 不是字符串 / 不在取值里 → `invalid`。
    static func enumValue<E: RawRepresentable>(_ input: AssistantJSON, _ key: String, lang: String) throws -> E where E.RawValue == String {
        guard input[key] != nil else { throw AssistantReceiptInput.invalid(AssistantWriteToolsChatCopy.missing(key, lang)) }
        guard let raw = input[key]?.stringValue, let value = E(rawValue: raw) else {
            throw AssistantReceiptInput.invalid(AssistantWriteToolsChatCopy.badEnum(key, lang))
        }
        return value
    }

    /// 回执改成掌柜做的、小字补「掌柜 ·「你那句话」」（引擎自己写了小字的，接在后面）。存一次、发 `historyChanged`。
    static func markKeeper(_ record: ChangeRecord, utterance: String, context: ModelContext) {
        record.actor = ChangeActor.keeper.rawValue
        let text = utterance.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty {
            let detail = KeeperCopy.historyDetail(utterance: text)
            record.detailZh = record.detailZh.map { "\($0) · \(detail.zh)" } ?? detail.zh
            record.detailEn = record.detailEn.map { "\($0) · \(detail.en)" } ?? detail.en
        }
        try? context.save()
        StreetEvents.post(.historyChanged, context: context)
    }

    /// 降级容器（库打不开、只在内存里）时什么都不写：写了一退出就没了。
    static func ensureWritable() throws {
        guard !SharedModelContainer.shared.isDegraded else { throw LedgerIntentError.databaseUnavailable }
    }

    /// 金额：整数不带小数、有零头印到分（稿图 92「£120 → £150」「£55.20 → £85.20」）。
    static func money(_ value: Double, _ code: String) -> String { STMoney.compact(value, code) }

    /// 按币种分开印、不相加：「£67.90」「£12.00 · €8.50」。
    static func totalsText(_ totals: [AssistantMoneyTotal], home: String) -> String {
        guard !totals.isEmpty else { return STMoney.exact(0, home) }
        return totals.map { STMoney.exact($0.total, $0.cur) }.joined(separator: " · ")
    }

    /// `effects` 收到不超过 `limit` 字符（`renderedCount`）：从后往前去掉行，至少留一行。
    static func fit(_ make: ([String]) -> AssistantJSON, lines: [String], limit: Int) -> AssistantJSON {
        var kept = lines
        var out = make(kept)
        while out.renderedCount > limit, kept.count > 1 {
            kept.removeLast()
            out = make(kept)
        }
        return out
    }
}
