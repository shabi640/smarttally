//
//  AssistantHelpTools.swift
//  finance · v7 AI 接口批 · 帮助 2 个（单元 E1；规格 §5.6；第四轮 W5 改了 help_search）
//
//  help_search（P0）· help_get（P1）
//  只读 `AssistantHelpIndex`（随 App 打包的 `AssistantHelp.json`），不碰账本、不写库、不碰界面。
//  入参校验（契约 §2.2 第 2 条：工具定义没开 `strict`）：类型不对 → `invalid`；定义外的键由门（`AssistantReadGate`）拦；
//  `query` 超过 80 字就截到 80 字（模型常把整句话塞进来，截断比拒绝有用）；`limit` 超出 1–3 夹进去。找不到回空数组，不编；砍掉的功能带 `removed: true`。
//
//  第四轮 W5（对方帮助整轮测试 H1–H5，`docs/v7/ai/win/win-help-path-20261113.zh-CN.md`；审查清单 A7）：
//  · help_search 不看 area，工具定义里也拿掉了（H2）；模型万一还带上，`HelpSearchEntry` 在门前摘掉、照常查（不回 invalid）；
//  · 查询与用户这句原话（`ctx.utterance`）各按自己的文字选索引、交替合并（H3 / H4）；没给 limit 就 3 节（H5）；
//  · 每节给整节，合计 ≤ 3,000 字符（`AssistantHelpIndex.searchCharLimit`，H1），放不下按段截、标 `next_part`，`help_get` 取后面的段；
//  · 返回的字用用户说话的那种语言（答句也是它，静态规则第 10 条）；没有原话（单测、无界面入口）时 help_search 看查询的文字、help_get 看手机语言。
//  help_get 一次 ≤ 950 字符（规格 §5.6）不变。
//

import Foundation

@MainActor
enum AssistantHelpTools {
    /// `help_search` 先过 `HelpSearchEntry`（摘掉退役的 area）再过门；`help_get` 照旧直接过门。
    static var tools: [any AssistantTool] {
        [HelpSearchEntry(inner: AssistantReadGate(inner: HelpSearchTool(), readsStore: false))]
            + AssistantReadGate.wrap([HelpGetTool()], readsStore: false)
    }

    /// 帮助各节的 area 取值（帮助页没有分组名时退回它）。第四轮 W5 起不再是 help_search 的参数；⚠️ 与 build-help.py 的 `AREAS` 逐项相同
    /// （`AIE1HelpDataTests` 拿打包的各节对拍）。
    static let areas = ["receipts", "query", "budget", "shops", "rules", "bills", "bank", "tax", "warranty", "currency",
                        "export", "settings", "widgets", "shortcuts", "rewards", "keeper", "removed"]
    static let maxQueryLength = AssistantHelpIndex.queryCharLimit
    /// `limit` 没给时回几节（对方 H5：第一名命中 65%，前三 87%）。
    static let defaultLimit = 3
    /// 从工具定义里拿掉了、模型万一还带上就摘掉的键（对方 H2；`build-tools.py` 的 `DROPPED`）。
    static let retiredKeys: Set<String> = ["area"]

    /// 一句「没有这一节」之类的话（用户的语言；⛔ 不带内部类型名）。
    static func invalid(_ key: String, _ lang: String) -> AssistantToolError {
        AssistantToolError(.invalid, L("参数 \(key) 不对。", "The \(key) argument isn't valid.", lang))
    }

    /// 返回的字用哪种语言：用户这句原话的文字（有中文字 = 中文）；没有原话就用 `fallback`。
    static func textLang(said: String, fallback: String) -> String {
        let s = said.trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? fallback : AssistantHelpIndex.textTag(s)
    }
}

// MARK: - help_search

/// 第四轮 W5 · 对方 H2：`area` 从工具定义里拿掉了（724 次带 area 的调用里 215 次选的区里没有该题那一节）。模型万一还带上
/// （老对话里学的），在门前摘掉、照常查 —— 门（`AssistantReadGate`）只认定义里的键，不摘就回 `invalid`。别的定义外的键照旧由门拦。
struct HelpSearchEntry: AssistantTool {
    let inner: any AssistantTool
    var name: AssistantToolName { inner.name }

    func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult {
        guard var fields = input.objectValue, fields.keys.contains(where: AssistantHelpTools.retiredKeys.contains) else {
            return await inner.call(input, ctx)
        }
        for key in AssistantHelpTools.retiredKeys { fields[key] = nil }
        return await inner.call(.object(fields), ctx)
    }
}

/// `help_search`：按问题找 1–3 节说明，每节整节。返回 `{"hits": [{id, title, text, page?, removed?, next_part?}]}`；找不到 `{"hits": []}`。
struct HelpSearchTool: AssistantTool {
    let name = AssistantToolName.helpSearch

    func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult {
        let lang = ctx.lang
        guard let rawQuery = input["query"]?.stringValue else {
            return .failed(AssistantToolError(.invalid, L("要给 query：用户的原话。", "query is required: the user's own words.", lang)))
        }
        let query = AssistantHelpIndex.clipQuery(rawQuery)
        guard query.isEmpty == false else {
            return .failed(AssistantToolError(.invalid, L("query 不能是空的。", "query can't be empty.", lang)))
        }
        var limit = AssistantHelpTools.defaultLimit
        if let value = input["limit"] {
            guard let n = value.intValue else { return .failed(AssistantHelpTools.invalid("limit", lang)) }
            limit = min(3, max(1, n))
        }
        // area：入口已经摘掉；直接调这个工具（单测）带上了也不看。
        let help = ctx.services.help
        var ids = help.toolSearch(query: query, said: ctx.utterance, limit: limit)
        // 同一步里并行的第二次查询不再回第一次回过的节（第四轮 W7b 接上 W5 留的那一条；步号由工具循环给，不在工具循环里调时不去重）。
        if let step = ctx.step {
            ids = ids.filter { !step.helpSections.contains($0) }
            step.helpSections.formUnion(ids)
        }
        let textLang = AssistantHelpTools.textLang(said: ctx.utterance, fallback: AssistantHelpIndex.textTag(query))
        return .ok(help.toolResult(ids, lang: textLang))
    }
}

// MARK: - help_get

/// `help_get`：取一节的第 `part` 段（默认第 1 段；help_search 截掉的那几段看它给的 `next_part`）。返回 `{id, title, text, part, parts, page?, removed?}`。
/// 没有这一节 / 这一段 → `not_found`（一句话说清是哪种）。字的语言与 help_search 同一条规矩（没有原话就用手机语言）。
struct HelpGetTool: AssistantTool {
    let name = AssistantToolName.helpGet

    func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult {
        let lang = ctx.lang
        guard let rawID = input["id"]?.stringValue,
              case let id = rawID.trimmingCharacters(in: .whitespacesAndNewlines), id.isEmpty == false else {
            return .failed(AssistantToolError(.invalid, L("要给 id：help_search 回的那一节。", "id is required: a section id from help_search.", lang)))
        }
        var part = 1
        if let value = input["part"] {
            guard let n = value.intValue, n >= 1 else { return .failed(AssistantHelpTools.invalid("part", lang)) }
            part = n
        }
        let help = ctx.services.help
        guard let section = help.section(id) else {
            return .failed(AssistantToolError(.notFound, L("没有这一节说明。", "No help section with that id.", lang)))
        }
        let textLang = AssistantHelpTools.textLang(said: ctx.utterance, fallback: lang)
        guard let found = help.part(id, part, lang: textLang) else {
            let parts = section.paras.count
            return .failed(AssistantToolError(.notFound, L("这一节只有 \(parts) 段。", "That section only has \(parts) part(s).", lang)))
        }
        return .ok(.compact([("id", .string(section.id)),
                             ("title", .string(found.title)),
                             ("text", .string(found.text)),
                             ("part", .number(Double(part))),
                             ("parts", .number(Double(found.parts))),
                             ("page", section.page.map(AssistantJSON.string)),
                             ("removed", section.removed ? .bool(true) : nil)]))
    }
}
