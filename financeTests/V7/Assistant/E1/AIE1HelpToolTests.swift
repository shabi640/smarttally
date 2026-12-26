//
//  AIE1HelpToolTests.swift
//  financeTests · v7 AI 接口批 · 单元 E1：help_search · help_get（规格 §5.6）
//
//  走注册表那个口子调（数返回字符，和工具循环一样）。每个接口：规格的例子、每个参数、每种出错、字符上限、不碰库。
//  跑法：`bash scripts/v7/test.sh financeTests/AIE1HelpToolTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

@MainActor
private struct E1World {
    let container: ModelContainer
    let context: ModelContext
    let services: AssistantServices
    let registry: AssistantToolRegistry

    init(help: AssistantHelpIndex = .bundled) throws {
        container = try SharedModelContainer.makeInMemoryContainer()
        context = ModelContext(container)
        services = AssistantServices(handles: AssistantHandleStore(), help: help, eval: AssistantEvalState())
        registry = AssistantToolRegistry(tools: AssistantHelpTools.tools)
    }

    func call(_ name: AssistantToolName, _ input: AssistantJSON, lang: String = "zh-Hans") async -> AssistantToolResult {
        let ctx = AssistantToolContext(modelContext: context, now: Date(timeIntervalSince1970: 1_800_000_000), lang: lang,
                                       services: services)
        return await registry.call(name: name.rawValue, input: input, ctx: ctx)
    }
}

// 总控合流（11-11）：这里原有一份 `private extension AssistantToolResult { var value }`，与 C1 测试支持里同名同义的那一份
// （`AIC1TestSupport.swift`，同一个测试 target）撞了，删掉、共用 C1 那一份。

@Suite(.v7Serial) @MainActor
struct AIE1HelpToolTests {

    // MARK: 注册

    @Test func bothToolsAreRegisteredAndMatchTheToolDefinition() throws {
        let registry = AssistantToolRegistry.standard()
        #expect(registry.implemented.contains(.helpSearch))
        #expect(registry.implemented.contains(.helpGet))
        let definitions = try #require(AssistantToolCatalog.definitions?.arrayValue)
        let search = try #require(definitions.first { $0["name"]?.stringValue == "help_search" })
        // 第四轮 W5（对方 H2）：area 从工具定义里拿掉了（原来断言它的取值 == AssistantHelpTools.areas）；各节的 area 仍在数据里（帮助页用）。
        let properties = search["input_schema"]?["properties"]?.objectValue ?? [:]
        #expect(properties["area"] == nil)
        #expect(Set(properties.keys) == ["query", "limit"])
    }

    // MARK: help_search

    /// 规格的例子：「为什么半夜 1 点记的账算到昨天？」→ 营业日。
    @Test func searchExampleShape() async throws {
        let w = try E1World()
        let result = await w.call(.helpSearch, ["query": "半夜记的账算昨天"])
        let value = try #require(result.value)
        let hits = try #require(value["hits"]?.arrayValue)
        // 第四轮 W5：没给 limit 回 3 节（对方 H5；原来断言 == 1）、每节给整节（H1；原来断言 text ≤ 600 字的第一段）。
        #expect(hits.count >= 1 && hits.count <= 3)
        let hit = hits[0]
        #expect(Set(hit.keys).isSubset(of: ["id", "title", "text", "page", "removed", "next_part"]))
        #expect(hit["id"]?.stringValue == "num.business_day_key")
        #expect(hit["page"]?.stringValue == "street")
        #expect(hit["removed"] == nil)                                // 没砍掉的不出 removed
        let section = try #require(AssistantHelpIndex.bundled.section("num.business_day_key"))
        #expect(hit["text"]?.stringValue == section.paras.map(\.body.zh).joined(separator: "\n"))
        #expect(value.renderedCount <= AssistantHelpIndex.searchCharLimit)
    }

    @Test func searchEnglishAndLimitAndArea() async throws {
        let w = try E1World()
        let english = await w.call(.helpSearch, ["query": "how do I change the month start", "limit": 3], lang: "en")
        let hits = try #require(english.value?["hits"]?.arrayValue)
        #expect(hits.count >= 1 && hits.count <= 3)
        #expect(hits.first?["id"]?.stringValue == "period.set_billing_day")
        #expect((hits.first?["title"]?.stringValue ?? "").contains("Month start"))
        // 第四轮 W5（对方 H2）：area 不再收窄（原来断言在 removed 里找不到结账日）—— 带上了也照常在全部节里找。
        let ignored = await w.call(.helpSearch, ["query": "结账日", "area": "removed"])
        #expect(ignored.value?["hits"]?.arrayValue?.contains { $0["id"]?.stringValue == "period.set_billing_day" } == true)
    }

    @Test func removedFeatureIsFlagged() async throws {
        let w = try E1World()
        let result = await w.call(.helpSearch, ["query": "怎么设个 App 锁"])
        let hit = try #require(result.value?["hits"]?.arrayValue?.first)
        #expect(hit["id"]?.stringValue == "removed.app_lock")
        #expect(hit["removed"]?.boolValue == true)
    }

    @Test func noMatchIsAnEmptyArrayNotAnError() async throws {
        let w = try E1World()
        let result = await w.call(.helpSearch, ["query": "怎么做红烧肉"])
        #expect(result.isError == false)
        #expect(result.value == .object(["hits": .array([])]))
        #expect(result.json.rendered() == "{\"hits\":[]}")
        let english = await w.call(.helpSearch, ["query": "how do I bake bread"], lang: "en")
        #expect(english.value == .object(["hits": .array([])]))
    }

    @Test func searchValidatesInput() async throws {
        let w = try E1World()
        #expect(await w.call(.helpSearch, [:]).error?.code == .invalid)
        #expect(await w.call(.helpSearch, ["query": 3]).error?.code == .invalid)
        #expect(await w.call(.helpSearch, ["query": "   "]).error?.code == .invalid)
        #expect(await w.call(.helpSearch, ["query": "结账日", "limit": "二"]).error?.code == .invalid)
        #expect(await w.call(.helpSearch, ["query": "结账日", "limit": 1.5]).error?.code == .invalid)
        // 第四轮 W5（对方 H2）：area 拿掉了，带上什么值都摘掉照常查（原来断言 area: nope → invalid）
        #expect(await w.call(.helpSearch, ["query": "结账日", "area": "nope"]).isError == false)
        // 定义外的参数 → invalid（FX-D 起 26 个只读接口统一过 `AssistantReadGate`；原来是忽略）；limit 超界夹进 1–3
        #expect(await w.call(.helpSearch, ["query": "结账日", "extra": true]).error?.code == .invalid)
        let loose = await w.call(.helpSearch, ["query": "结账日", "limit": 99])
        #expect(loose.isError == false)
        #expect((loose.value?["hits"]?.arrayValue?.count ?? 0) <= 3)
        let low = await w.call(.helpSearch, ["query": "结账日", "limit": 0])
        #expect(low.value?["hits"]?.arrayValue?.count == 1)
    }

    @Test func longQueryIsCutTo80CharactersNotRejected() async throws {
        let w = try E1World()
        let long = "结账日在哪里设置" + String(repeating: "啊", count: 200)
        let result = await w.call(.helpSearch, ["query": .string(long)])
        #expect(result.isError == false)
        #expect(result.value?["hits"]?.arrayValue?.first?["id"]?.stringValue == "period.set_billing_day")
    }

    /// 一次最多 3 条、合计 ≤ 3,000 字符（第四轮 W5 起整节返回，上限从 1,500 放到 3,000）：拿抽样问法逐条试（中英都有），一条都不能超。
    @Test func searchNeverExceedsTheCharacterCap() async throws {
        let w = try E1World()
        var checked = 0
        for query in ["结账日", "怎么记一笔", "电力", "导出", "App 锁", "收摊", "月结单", "固定账单", "保修", "快捷指令",
                      "how do I log a receipt", "what is power", "export", "month start", "warranty", "statement", "widgets", "undo"] {
            for lang in ["zh-Hans", "en"] {
                let result = await w.call(.helpSearch, ["query": .string(query), "limit": 3], lang: lang)
                let value = try #require(result.value)
                #expect(value.renderedCount <= AssistantHelpIndex.searchCharLimit, "\(query)：\(value.renderedCount)")
                checked += 1
            }
        }
        #expect(checked == 36)
    }

    @Test func searchAndGetNeverWrite() async throws {
        let w = try E1World()
        _ = await w.call(.helpSearch, ["query": "结账日", "limit": 3])
        _ = await w.call(.helpGet, ["id": "period.set_billing_day", "part": 2])
        #expect(w.context.hasChanges == false)
        #expect(((try? w.context.fetchCount(FetchDescriptor<Transaction>())) ?? -1) == 0)
        #expect(((try? w.context.fetchCount(FetchDescriptor<ChangeRecord>())) ?? -1) == 0)
    }

    // MARK: help_get

    @Test func getReturnsOnePartWithPartsAndPage() async throws {
        let w = try E1World()
        let section = try #require(AssistantHelpIndex.bundled.section("period.set_billing_day"))
        let first = await w.call(.helpGet, ["id": "period.set_billing_day"])
        let value = try #require(first.value)
        #expect(Set(value.keys).isSubset(of: ["id", "title", "text", "part", "parts", "page", "removed"]))
        #expect(value["id"]?.stringValue == "period.set_billing_day")
        #expect(value["part"]?.intValue == 1)
        #expect(value["parts"]?.intValue == section.paras.count)
        #expect(value["page"]?.stringValue == "sheet_billing_day")
        #expect(value["text"]?.stringValue == section.paras[0].body.zh)
        #expect(value["title"]?.stringValue == section.title.zh)
        // 规格的例子：part 2
        let second = await w.call(.helpGet, ["id": "period.set_billing_day", "part": 2], lang: "en")
        #expect(second.value?["part"]?.intValue == 2)
        #expect(second.value?["text"]?.stringValue == section.paras[1].body.en)
    }

    @Test func getErrors() async throws {
        let w = try E1World()
        #expect(await w.call(.helpGet, ["id": "no.such.section"]).error?.code == .notFound)
        #expect(await w.call(.helpGet, ["id": "period.set_billing_day", "part": 99]).error?.code == .notFound)
        #expect(await w.call(.helpGet, ["id": "period.set_billing_day", "part": 0]).error?.code == .invalid)
        #expect(await w.call(.helpGet, ["id": "period.set_billing_day", "part": "x"]).error?.code == .invalid)
        #expect(await w.call(.helpGet, [:]).error?.code == .invalid)
        #expect(await w.call(.helpGet, ["id": 7]).error?.code == .invalid)
    }

    @Test func getRemovedSectionIsFlagged() async throws {
        let w = try E1World()
        let result = await w.call(.helpGet, ["id": "removed.app_lock", "part": 2])
        #expect(result.value?["removed"]?.boolValue == true)
        #expect(result.value?["page"] == nil)
    }

    /// 打包的每一节、每一段、两种语言：help_get 一次 ≤ 950 字符、help_search 的一条 ≤ 600 字（第一段）。
    @Test func everyBundledPartFitsTheCaps() async throws {
        let w = try E1World()
        var parts = 0
        for section in AssistantHelpIndex.bundled.sections {
            for lang in ["zh-Hans", "en"] {
                for part in 1...section.paras.count {
                    let result = await w.call(.helpGet, ["id": .string(section.id), "part": .number(Double(part))], lang: lang)
                    let value = try #require(result.value, "\(section.id) \(part)")
                    #expect(value.renderedCount <= 950, "\(section.id) 第 \(part) 段 \(lang)：\(value.renderedCount)")
                    parts += 1
                }
            }
        }
        #expect(parts >= 600)
    }
}
