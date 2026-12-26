//
//  AssistantReadGate.swift
//  finance · v7 AI 接口批 · 读取 / 展示 / 帮助 26 个接口共用的一道门（FX-D：R2-L3、R2-M7）
//
//  模型给的入参先对一遍工具定义（`Resources/AssistantTools.json`，40 个工具的 `input_schema` 都写着
//  `additionalProperties: false`），再看库是不是降级了，都过了才交给真正的实现：
//  · 定义里没有的键 ⇒ `invalid`（以前各接口静默忽略，`show_receipts` 的 `sort: created_desc` 还会照办，R2-L3）；
//  · 定义里是枚举的格（字符串，或字符串数组的每一项）给了枚举外的值 ⇒ `invalid`。显式的 `null` 当没给（同 `AssistantJSON` 的下标）；
//    类型、范围、互斥这些仍由各接口自己判（门只管「定义里有没有这个键 / 这个取值」）；
//  · 库降级（磁盘库打不开、退成空的内存库，`SharedModelContainer.isDegraded`）⇒ `unavailable`：降级库是空的，
//    照常读会把「£0」「0 张」当真数交给模型（R2-M7）。写入那边早就在看同一个判据（`AssistantWriteToolsChat.ensureWritable`）。
//    不读库的三个（`ask_choice`、`show_help`、`help_search` / `help_get`）不看这一条。
//
//  门挂在各单元交出来的数组上（`AssistantShowTools.tools` 等，`AssistantToolRegistry.standard()` 拼的就是它们）；
//  单测里直接 new 出来的工具（`ShowReceiptsTool()` 等）不过门。
//
//  第四轮 W3（审查清单 D1）：写入工具也过一道门 —— `AssistantWriteGate`，只对「定义里有没有这个键」，连嵌套对象
//  （`propose_receipt.aa`、`propose_receipt_edit.set` / `match`）里的键一起对。以前定义外的键静默丢掉：`aa.payer`（该写 `paid_by`）
//  被丢掉时「小李付的」变成「我付的」，卡上印出三张别人欠我的欠条（拒绝变成写入的那一族）。
//  枚举外的值、类型、范围不在这道门里判：写入工具各自有一句带指路的话（`propose_shop` 的 delete、`propose_receipt` 的 top_up、
//  `propose_setting` 的 language……），门要是先拦，那几句就换成一句泛泛的「只认 …」。写入不看库降级（落库那一下各自会抛）。
//

import Foundation

/// 库是不是降级了。单测换掉 `probe`（默认读 `LedgerStoreHealth`：App 里就是 `SharedModelContainer.shared.isDegraded`，
/// 单测里还认 `LedgerStoreHealth.$forcedDegraded` 那个 task-local，一个开关读写两边都看得见），不碰磁盘库也能测「降级 ⇒ unavailable」。
@MainActor
enum AssistantStoreHealth {
    static let liveProbe: @MainActor () -> Bool = { LedgerStoreHealth.isDegraded }
    static var probe: @MainActor () -> Bool = liveProbe
    static var isDegraded: Bool { probe() }
}

@MainActor
struct AssistantReadGate: AssistantTool {
    let inner: any AssistantTool
    /// 这个接口读库（降级时回 `unavailable`）。
    let readsStore: Bool

    var name: AssistantToolName { inner.name }

    func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult {
        if let error = Self.check(input, against: name, lang: ctx.lang) { return .failed(error) }
        if readsStore, AssistantStoreHealth.isDegraded {
            return .failed(AssistantToolError(.unavailable, Self.storeDown(ctx.lang)))
        }
        return await inner.call(input, ctx)
    }

    /// 一组工具都过门。`readsStore == false` 的只对定义、不看库。
    static func wrap(_ tools: [any AssistantTool], readsStore: Bool = true) -> [any AssistantTool] {
        tools.map { AssistantReadGate(inner: $0, readsStore: readsStore && !storeFree.contains($0.name)) }
    }

    /// 不读库的接口。
    static let storeFree: Set<AssistantToolName> = [.askChoice, .showHelp, .helpSearch, .helpGet]

    static func storeDown(_ lang: String) -> String {
        L("账本现在打不开，查不了，也画不出卡。", "The ledger can't be opened right now, so nothing can be looked up or shown.", lang)
    }

    // MARK: 对定义

    /// 工具名 → `input_schema.properties`（读不到工具定义 ⇒ 空表，门只看库）。
    static let schemas: [String: [String: AssistantJSON]] = {
        var out: [String: [String: AssistantJSON]] = [:]
        for tool in AssistantToolCatalog.definitions?.arrayValue ?? [] {
            guard let name = tool["name"]?.stringValue else { continue }
            out[name] = tool["input_schema"]?["properties"]?.objectValue ?? [:]
        }
        return out
    }()

    /// 入参对定义：不是对象、多余的键、枚举外的值 ⇒ `invalid`；对得上 ⇒ nil。没有这个工具的定义 ⇒ nil（不拦）。
    static func check(_ input: AssistantJSON, against name: AssistantToolName, lang: String) -> AssistantToolError? {
        guard let properties = schemas[name.rawValue] else { return nil }
        guard let fields = input.objectValue else {
            return AssistantToolError(.invalid, L("入参要是一个对象。", "Input must be an object.", lang))
        }
        for key in fields.keys.sorted() {
            guard let value = fields[key], !value.isNull else { continue }
            guard let schema = properties[key] else {
                let known = properties.keys.sorted().joined(separator: ", ")
                return AssistantToolError(.invalid, known.isEmpty
                    ? L("\(name.rawValue) 不收参数（多了 \(key)）。", "\(name.rawValue) takes no parameters (got \(key)).", lang)
                    : L("\(name.rawValue) 没有 \(key) 这个参数；能给的是：\(known)。",
                        "\(name.rawValue) has no \(key) parameter; it takes: \(known).", lang))
            }
            if let allowed = enumValues(schema["enum"]) {
                guard let text = value.stringValue, allowed.contains(text) else { return badValue(key, allowed, lang) }
            } else if let allowed = enumValues(schema["items"]?["enum"]), let list = value.arrayValue {
                for item in list {
                    guard let text = item.stringValue, allowed.contains(text) else { return badValue(key, allowed, lang) }
                }
            }
        }
        return nil
    }

    private static func enumValues(_ raw: AssistantJSON?) -> [String]? {
        guard let list = raw?.arrayValue else { return nil }
        let values = list.compactMap(\.stringValue)
        return values.isEmpty ? nil : values
    }

    private static func badValue(_ key: String, _ allowed: [String], _ lang: String) -> AssistantToolError {
        let list = allowed.count <= 8 ? allowed.joined(separator: " | ") : nil
        return AssistantToolError(.invalid, list.map {
            L("\(key) 只认 \($0)。", "\(key) must be one of \($0).", lang)
        } ?? L("\(key) 的取值不在定义里。", "\(key) has a value outside its definition.", lang))
    }

    // MARK: 只对键（写入工具用，W3 · 清单 D1）

    /// 入参的键对定义：不是对象、多余的键 ⇒ `invalid`；定义里是嵌套对象（有 `properties`）的格，里面的键同样对（`aa.payer`）。
    /// 显式的 `null` 当没给。`answered` 里的路径（「键」或「对象.键」）放过去，由工具自己答。没有这个工具的定义 ⇒ nil（不拦）。
    static func checkKeys(_ input: AssistantJSON, against name: AssistantToolName, answered: Set<String> = [], lang: String) -> AssistantToolError? {
        guard let properties = schemas[name.rawValue] else { return nil }
        guard let fields = input.objectValue else {
            return AssistantToolError(.invalid, L("入参要是一个对象。", "Input must be an object.", lang))
        }
        return unknownKey(fields, properties: properties, path: nil, tool: name.rawValue, answered: answered, lang: lang)
    }

    private static func unknownKey(_ fields: [String: AssistantJSON], properties: [String: AssistantJSON], path: String?, tool: String,
                                   answered: Set<String>, lang: String) -> AssistantToolError? {
        for key in fields.keys.sorted() {
            guard let value = fields[key], !value.isNull else { continue }
            let full = path.map { "\($0).\(key)" } ?? key
            guard let schema = properties[key] else {
                if answered.contains(full) { continue }
                let known = properties.keys.sorted().joined(separator: ", ")
                guard let path else {
                    return AssistantToolError(.invalid, known.isEmpty
                        ? L("\(tool) 不收参数（多了 \(key)）。", "\(tool) takes no parameters (got \(key)).", lang)
                        : L("\(tool) 没有 \(key) 这个参数；能给的是：\(known)。", "\(tool) has no \(key) parameter; it takes: \(known).", lang))
                }
                return AssistantToolError(.invalid, L("\(path) 里没有 \(key) 这一格；能给的是：\(known)。",
                                                      "\(path) has no \(key) field; it takes: \(known).", lang))
            }
            if let nested = schema["properties"]?.objectValue, let inner = value.objectValue,
               let error = unknownKey(inner, properties: nested, path: full, tool: tool, answered: answered, lang: lang) {
                return error
            }
        }
        return nil
    }
}

/// 写入工具的门（W3 · 清单 D1；见文件头）：入参里定义之外的键 ⇒ `invalid`、说出是哪个键，什么都不摆、不登记。
/// 挂在 `AssistantWriteToolsReceipt.tools` / `AssistantWriteToolsChat.tools` / `AssistantWriteToolsPages.tools` 上；
/// `propose_undo` 归第四轮 W4（它那一个由 W4 接，见 `AssistantWriteToolsReceipt.tools`）。
@MainActor
struct AssistantWriteGate: AssistantTool {
    let inner: any AssistantTool

    var name: AssistantToolName { inner.name }

    func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult {
        if let error = AssistantReadGate.checkKeys(input, against: name, answered: Self.answeredByTool[name] ?? [], lang: ctx.lang) {
            return .failed(error)
        }
        return await inner.call(input, ctx)
    }

    static func wrap(_ tools: [any AssistantTool]) -> [any AssistantTool] {
        tools.map { AssistantWriteGate(inner: $0) }
    }

    /// 定义之外、工具自己专门答一句的说法：放过去，让模型拿到那句带指路的话（拦下来只剩一句「没有这个参数」）。
    /// `propose_receipt_edit` 的改币种 → unsupported「小票的币种改不了」；`propose_bill` 的每周 / 每年 → unsupported「只有每月一次」。
    static let answeredByTool: [AssistantToolName: Set<String>] = [
        .proposeReceiptEdit: ["currency", "set.currency"],
        .proposeBill: ["frequency", "period", "every", "interval", "repeat"],
    ]
}
