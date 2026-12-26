//
//  AssistantToolRegistry.swift
//  finance · v7 AI 接口批 · 地基（契约 docs/v7/ai/AI-CONTRACTS.md §2.2；归属：总控）
//
//  名字 → 实现。各单元在自己的文件里交一个数组（`AssistantShowTools.tools`、`AssistantReadToolsLedger.tools` …），
//  `standard()` 把它们拼起来；还没人实现的接口回 `unsupported`（一句「这个还没接上」），不崩、不装成功。
//  ⚠️ 各单元⛔ 不改这份：往自己那份数组里加就行。
//
//  `call` 是工具循环（F4）和无界面入口（F5）唯一该走的口子：它数返回的字符数（评测出口
//  `/assistant/tool_result_chars`，规格 §8.1）、超过接口上限时在调试构建里报出来（规格 §7.3 第 10 条）。
//

import Foundation

@MainActor
final class AssistantToolRegistry {

    private var tools: [AssistantToolName: any AssistantTool] = [:]

    init(tools: [any AssistantTool] = []) {
        for tool in tools { register(tool) }
    }

    /// 生产用的那一套：各单元的数组拼起来（同名的后来者覆盖先来者，DEBUG 下打一行）。
    static func standard() -> AssistantToolRegistry {
        AssistantToolRegistry(tools: AssistantShowTools.tools            // B1：展示 9
                                   + AssistantReadToolsLedger.tools      // B2：find_receipts / get_receipt / get_day
                                   + AssistantReadToolsNumbers.tools     // B3：get_overview / get_spending / get_budget
                                   + AssistantReadToolsMore.tools        // B4：其余九个读取
                                   + AssistantWriteToolsReceipt.tools    // C1：propose_receipt / propose_receipt_edit / propose_undo
                                   + AssistantWriteToolsChat.tools       // C2：bulk_edit / budget / rule / setting / day_close
                                   + AssistantWriteToolsPages.tools      // C3：bill / iou / shop / vault / warranty
                                   + AssistantHelpTools.tools)           // E1：help_search / help_get
    }

    func register(_ tool: any AssistantTool) {
        #if DEBUG
        if tools[tool.name] != nil { print("⚠️ AssistantToolRegistry：\(tool.name.rawValue) 注册了两次，用后来的") }
        #endif
        tools[tool.name] = tool
    }

    /// 有真实现的接口名（单测：P0 的 12 个都在不在）。
    var implemented: Set<AssistantToolName> { Set(tools.keys) }

    /// 调一个接口。名字不认识回 `invalid`；认识但没实现回 `unsupported`。
    func call(name: String, input: AssistantJSON, ctx: AssistantToolContext) async -> AssistantToolResult {
        guard let toolName = AssistantToolName(rawValue: name) else {
            return .failed(AssistantToolError(.invalid, "unknown tool: \(name)"))
        }
        let result: AssistantToolResult
        if let tool = tools[toolName] {
            result = await tool.call(input, ctx)
        } else {
            result = .failed(AssistantToolError(.unsupported, AssistantToolRegistry.unwiredLine(ctx.lang)))
        }
        let chars = result.json.renderedCount
        ctx.services.eval.addToolResult(tool: toolName, chars: chars)
        #if DEBUG
        if chars > toolName.maxResultChars {
            print("⚠️ \(toolName.rawValue) 返回 \(chars) 字符，超过规格的上限 \(toolName.maxResultChars)（规格 §7.3 第 10 条）")
        }
        #endif
        return result
    }

    static func unwiredLine(_ lang: String) -> String {
        L("这个还没接上。", "That isn't wired up yet.", lang)
    }
}

// MARK: - 工具定义（给模型看的那一份）

/// `Resources/AssistantTools.json`：40 个工具定义，按名字排序，由 `scripts/v7/ai/build-tools.py` 从规格的机读版生成。
/// 请求体里的 `tools` 就是这份文件解析后的值、再用 `AssistantJSON.rendered()` 写回去 —— 键序固定，所以对所有用户、
/// 每次请求都是同一串字节（规格 §7.4）。⛔ 别在运行时增删工具或改描述（改了缓存作废）。
enum AssistantToolCatalog {

    static let resourceName = "AssistantTools"

    /// 解析后的工具定义数组；读不到 / 解析不了 ⇒ nil（云端那条路按「没接上」处理，不带半份工具表上路）。
    static let definitions: AssistantJSON? = {
        guard let url = Bundle(for: AssistantServices.self).url(forResource: resourceName, withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let value = try? AssistantJSON.parse(data), value.arrayValue != nil else { return nil }
        return value
    }()

    /// 工具名，按文件里的顺序。
    static var names: [String] {
        (definitions?.arrayValue ?? []).compactMap { $0["name"]?.stringValue }
    }
}
