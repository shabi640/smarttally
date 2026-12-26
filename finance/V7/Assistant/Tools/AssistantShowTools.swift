//
//  AssistantShowTools.swift
//  finance · v7 AI 接口批 · 展示类接口 9 个（单元 B1；规格 §4.4）
//
//  show_receipts · show_receipt · show_page（P0）/ show_statement · show_trend · show_day · show_export · ask_choice（P1）/ show_help（P2）
//  每个接口 = 一个 `AssistantTool`：解析并校验入参 → 调 `ctx.services.presenter` 的对应方法 → 原样返回展示回执。
//  工具本身不碰路由、不碰会话流、不写库。
//  入参校验（契约 §2.2 第 2 条：工具定义没开 `strict`，模型给的入参不保证合规）：类型不对、取值不在枚举里、该给没给 → `invalid`；
//  定义里没有的参数 → `invalid`（FX-D 起由 `AssistantReadGate` 统一拦，`tools` 数组里的每个接口都过它；以前是忽略）。
//

import Foundation

@MainActor
enum AssistantShowTools {
    static var tools: [any AssistantTool] {
        // 过门（FX-D）：多余的键 / 枚举外的值 → invalid，库降级 → unavailable（`AssistantReadGate`）。
        // 门外再套一层（第四轮 W2，T6）：`show_receipts` 带的 `limit` 先拿掉、照常摆卡（`AssistantHarmlessExtras`）。
        AssistantHarmlessExtras.wrap(AssistantReadGate.wrap([ShowReceiptsTool(), ShowReceiptTool(), ShowPageTool(), ShowStatementTool(),
                                                             ShowTrendTool(), ShowDayTool(), ShowExportTool(), AskChoiceTool(), ShowHelpTool()]))
    }
}

// MARK: - 入参

/// 从入参里取一格，类型不对抛 `invalid`。
@MainActor
struct AssistantShowInput {
    let input: AssistantJSON
    let lang: String

    func object() throws -> [String: AssistantJSON] {
        guard let fields = input.objectValue else { throw AssistantToolError(.invalid, AssistantPresentCopy.badInput("input", lang)) }
        return fields
    }

    /// 字符串；没给 / null = nil；给了别的类型 = `invalid`。空白去掉后为空也算没给。
    func string(_ key: String) throws -> String? {
        guard let value = input[key] else { return nil }
        guard let text = value.stringValue else { throw AssistantToolError(.invalid, AssistantPresentCopy.badInput(key, lang)) }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    func required(_ key: String) throws -> String {
        guard let text = try string(key) else { throw AssistantToolError(.invalid, AssistantPresentCopy.missing(key, lang)) }
        return text
    }

    /// 枚举：取值不在 `allowed` 里 = `invalid`。
    func choice(_ key: String, _ allowed: [String]) throws -> String? {
        guard let text = try string(key) else { return nil }
        guard allowed.contains(text) else { throw AssistantToolError(.invalid, AssistantPresentCopy.badInput(key, lang)) }
        return text
    }

    func bool(_ key: String) throws -> Bool? {
        guard let value = input[key] else { return nil }
        guard let flag = value.boolValue else { throw AssistantToolError(.invalid, AssistantPresentCopy.badInput(key, lang)) }
        return flag
    }

    func int(_ key: String) throws -> Int? {
        guard let value = input[key] else { return nil }
        guard let n = value.intValue else { throw AssistantToolError(.invalid, AssistantPresentCopy.badInput(key, lang)) }
        return n
    }

    /// 币种：三个字母（大小写都认）→ 大写；别的写法 `invalid`。
    func currency(_ key: String = "currency") throws -> String? {
        guard let text = try string(key) else { return nil }
        guard let code = AssistantPageTargets.currencyCode(text) else {
            throw AssistantToolError(.invalid, AssistantPresentCopy.badCurrency(lang))
        }
        return code
    }
}

extension AssistantShowInput {
    /// 校验阶段抛出来的 `AssistantToolError` 原样回给模型；别的错（不该有）当 `invalid`。
    /// （放在自己的类型上而不是 `extension AssistantTool`：别的单元也可能给协议加扩展，同名会撞。）
    static func run(_ input: AssistantJSON, _ ctx: AssistantToolContext,
                    _ body: (AssistantShowInput) throws -> AssistantToolResult) -> AssistantToolResult {
        let reader = AssistantShowInput(input: input, lang: ctx.lang)
        do {
            _ = try reader.object()
            return try body(reader)
        } catch let error as AssistantToolError {
            return .failed(error)
        } catch {
            return .failed(AssistantToolError(.invalid, AssistantPresentCopy.badInput("input", ctx.lang)))
        }
    }
}

// MARK: - 九个接口

/// `show_receipts`：筛选交给 `AssistantFilter.parse`（12 个参数 + `handle` + `sort`，校验与 `not_found` / `expired` 都在那里，B2；
/// 第 12 个 `tags_all` 是 WIN-029 加进定义的，`parse` 本来就认）。
struct ShowReceiptsTool: AssistantTool {
    let name = AssistantToolName.showReceipts
    func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult {
        AssistantShowInput.run(input, ctx) { reader in
            // `parse` 三档排序都认（`find_receipts` 有 `created_desc`）；show_receipts 的定义只有两档，定义外的照办不得（R2-L3）。
            _ = try reader.choice("sort", ["date_desc", "amount_desc"])
            switch AssistantFilter.parse(input, ctx: ctx) {
            case .failure(let error): return .failed(error)
            case .success(let filter): return ctx.services.presenter.showReceipts(filter, ctx: ctx)
            }
        }
    }
}

/// `show_receipt`：`id`（短 id / 完整 UUID）或 `ref: last | on_screen`，二选一（都给时以 `id` 为准）。
struct ShowReceiptTool: AssistantTool {
    let name = AssistantToolName.showReceipt
    func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult {
        AssistantShowInput.run(input, ctx) { reader in
            _ = try reader.string("id")
            _ = try reader.choice("ref", ["last", "on_screen"])
            guard let target = AssistantTargets.receipt(input, ctx: ctx) else {
                return .failed(AssistantToolError(.invalid, AssistantPresentCopy.needsTarget(ctx.lang)))
            }
            switch target {
            case .failure(let error): return .failed(error)
            case .success(let receipt): return ctx.services.presenter.showReceipt(receipt, ctx: ctx)
            }
        }
    }
}

/// `show_page`：`page`（35 选一，必填）+ `id`（九个要对象的）+ `currency`（另一条街）。
struct ShowPageTool: AssistantTool {
    let name = AssistantToolName.showPage
    func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult {
        AssistantShowInput.run(input, ctx) { reader in
            let raw = try reader.required("page")
            guard let page = AssistantPage(rawValue: raw) else {
                throw AssistantToolError(.invalid, AssistantPresentCopy.badInput("page", ctx.lang))
            }
            let id = try reader.string("id")
            let currency = try reader.string("currency")
            return ctx.services.presenter.showPage(page, id: id, currency: currency, ctx: ctx)
        }
    }
}

/// `show_statement`：`period`（默认本期；`this_period` | `last_period` | 账期键）+ `currency`（默认主币种）。
struct ShowStatementTool: AssistantTool {
    let name = AssistantToolName.showStatement
    func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult {
        AssistantShowInput.run(input, ctx) { reader in
            let period = try reader.string("period")
            let currency = try reader.currency()
            return ctx.services.presenter.showStatement(period: period, currency: currency, ctx: ctx)
        }
    }
}

/// `show_trend`：`currency`、`share`（`full` 默认 | `current`）、`exclude_fixed`（默认 false）。
struct ShowTrendTool: AssistantTool {
    let name = AssistantToolName.showTrend
    func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult {
        AssistantShowInput.run(input, ctx) { reader in
            let currency = try reader.currency()
            let share = try reader.choice("share", ["full", "current"]).flatMap(TrendShareMode.init(rawValue:)) ?? .full
            let excludeFixed = try reader.bool("exclude_fixed") ?? false
            return ctx.services.presenter.showTrend(currency: currency, share: share, excludeFixed: excludeFixed, ctx: ctx)
        }
    }
}

/// `show_day`：`date`（必填）+ `view`（`receipts` 默认 | `route`）。
struct ShowDayTool: AssistantTool {
    let name = AssistantToolName.showDay
    func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult {
        AssistantShowInput.run(input, ctx) { reader in
            let date = try reader.required("date")
            let view = try reader.choice("view", ["receipts", "route"]) ?? "receipts"
            return ctx.services.presenter.showDay(date: date, route: view == "route", ctx: ctx)
        }
    }
}

/// `show_export`：`kind`（必填，四选一）+ `tax_year`（只对鞋盒那两种有效；给了别的种类也不报错，忽略）。
struct ShowExportTool: AssistantTool {
    let name = AssistantToolName.showExport
    /// 税年的合理范围（起始年）：早于 2000、晚于 2100 的当成写错了（B1 定的边界，不是量出来的）。
    static let taxYears = 2000...2100

    func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult {
        AssistantShowInput.run(input, ctx) { reader in
            let raw = try reader.required("kind")
            guard let kind = AssistantExportKind(rawValue: raw) else {
                throw AssistantToolError(.invalid, AssistantPresentCopy.badInput("kind", ctx.lang))
            }
            var taxYear: Int?
            if kind == .taxCSV || kind == .taxPDF {
                taxYear = try reader.int("tax_year")
                if let year = taxYear, !Self.taxYears.contains(year) {
                    throw AssistantToolError(.invalid, AssistantPresentCopy.badTaxYear(ctx.lang))
                }
            }
            return ctx.services.presenter.showExport(kind, taxYear: taxYear, ctx: ctx)
        }
    }
}

/// `ask_choice`：`question`（≤ 60 字）+ `options`（2–4 个，每个字宽 ≤ 32、不重复）。⛔ 不能当确认用（规格 §6）：它只摆贴纸，点了 = 下一句话。
/// 第五批 W18（总控追加）：选项的上限从「16 个字符、中英一样」改成按字宽算 —— 中日韩文字（和全角符号、emoji）一个算 2，
/// 别的（英文字母、数字、空格、半角标点）一个算 1，合计 ≤ 32：纯汉字照旧 16 个，纯英文 32 个，混排按比例。
/// （第一版是 1.5 / 24；评测那边真模型量过：「店名 + 日期 + 金额」的选项第一次给出最宽 25–33，24 遍里 0 遍在 24 以内，放到 32 后 21 / 24。）
/// 超了照旧拒（不截断：点贴纸 = 把贴纸上的字当下一句话发出去），报错点名第几个选项、多宽、上限多少（`AssistantPresentCopy.optionTooWide`）。
struct AskChoiceTool: AssistantTool {
    let name = AssistantToolName.askChoice
    static let maxQuestion = 60
    /// 选项的字宽上限（见 `optionWidth`）。
    static let maxOptionWidth = 32.0
    static let optionCount = 2...4

    /// 一个选项的字宽：中日韩文字 / 全角 / emoji 一个算 2，其余一个算 1（按用户看到的字，一个 emoji 序列算一个）。
    static func optionWidth(_ text: String) -> Double {
        text.reduce(0) { sum, ch in sum + (isWide(ch) ? 2 : 1) }
    }

    /// 宽字：中日韩统一表意文字（含扩展）、中日韩符号与标点、假名、注音、韩文、全角形式、emoji。
    static func isWide(_ ch: Character) -> Bool {
        guard let s = ch.unicodeScalars.first else { return false }
        if s.properties.isEmojiPresentation || ch.unicodeScalars.count > 1 && s.properties.isEmoji { return true }
        switch s.value {
        case 0x1100...0x115F, 0x2E80...0x303F, 0x3040...0x33FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xA960...0xA97F,
             0xAC00...0xD7AF, 0xF900...0xFAFF, 0xFE30...0xFE4F, 0xFF00...0xFF60, 0xFFE0...0xFFE6, 0x20000...0x3FFFD:
            return true
        default:
            return false
        }
    }

    func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult {
        AssistantShowInput.run(input, ctx) { reader in
            let bad = AssistantToolError(.invalid, AssistantPresentCopy.badChoice(ctx.lang))
            let question = try reader.required("question")
            guard question.count <= Self.maxQuestion else { throw bad }
            guard let raw = input["options"]?.arrayValue else { throw AssistantToolError(.invalid, AssistantPresentCopy.missing("options", ctx.lang)) }
            let options = raw.map { $0.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
            guard Self.optionCount.contains(options.count), options.allSatisfy({ !$0.isEmpty }),
                  Set(options).count == options.count else { throw bad }
            if let (i, option) = options.enumerated().first(where: { Self.optionWidth($0.element) > Self.maxOptionWidth }) {
                throw AssistantToolError(.invalid, AssistantPresentCopy.optionTooWide(index: i + 1, width: Self.optionWidth(option),
                                                                                      max: Self.maxOptionWidth))
            }
            return ctx.services.presenter.askChoice(question: question, options: options, ctx: ctx)
        }
    }
}

/// `show_help`：`id`（`help_search` 回的那一节；`onboarding` = 新手引导再走一遍）。
struct ShowHelpTool: AssistantTool {
    let name = AssistantToolName.showHelp
    func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult {
        AssistantShowInput.run(input, ctx) { reader in
            let id = try reader.required("id")
            return ctx.services.presenter.showHelp(id: id, ctx: ctx)
        }
    }
}
