//
//  AssistantFoundationTests.swift
//  financeTests · v7 AI 接口批 · 地基（契约 docs/v7/ai/AI-CONTRACTS.md §2；归属：总控）
//
//  骨架里已经有真实现的那几样：JSON 的规范写法、工具定义目录与名字对拍、注册表对没实现的接口怎么回、短 id、handle、
//  大脑选择那张表、同意的存取、预览号、按脚本回放的传输、评测出口的路径。
//  各单元的测试放 `financeTests/V7/Assistant/<单元>/`，套件名带单元前缀（`AIB2…Tests`），都挂 `.v7Serial`。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AssistantFoundationTests {

    // MARK: JSON

    @Test func jsonRendersWithSortedKeysAndPlainNumbers() throws {
        let value: AssistantJSON = ["total": 612.4, "count": 7, "cur": "GBP", "more": true, "rows": [["id": "3f2a9c1e", "amount": 189.0]]]
        #expect(value.rendered() == #"{"count":7,"cur":"GBP","more":true,"rows":[{"amount":189,"id":"3f2a9c1e"}],"total":612.4}"#)
        #expect(AssistantJSON.numberText(73.80000000000001) == "73.8")
        #expect(AssistantJSON.numberText(1180) == "1180")
        #expect(AssistantJSON.numberText(-0.00001) == "0")
        #expect(AssistantJSON.string("a\"b\n「好」").rendered() == #""a\"b\n「好」""#)
    }

    @Test func jsonParsesBooleansAsBooleansAndRoundTrips() throws {
        let parsed = try AssistantJSON.parse(#"{"show": true, "limit": 3, "note": null, "tags": ["tax"], "amount": 4.5}"#)
        #expect(parsed["show"]?.boolValue == true)
        #expect(parsed["limit"]?.intValue == 3)
        #expect(parsed["limit"]?.boolValue == nil)
        #expect(parsed["note"] == nil)
        #expect(parsed["amount"]?.intValue == nil)
        #expect(try AssistantJSON.parse(parsed.rendered()) == parsed)
        #expect(throws: AssistantJSON.ParseError.self) { try AssistantJSON.parse("not json") }
    }

    @Test func compactDropsNullsEmptyStringsAndEmptyArrays() {
        let value = AssistantJSON.compact([("id", "a81f03c2"), ("note", .string("")), ("tags", .array([])), ("kind", nil), ("amount", 5.2)])
        #expect(value.keys == ["id", "amount"])
    }

    // MARK: 工具定义

    /// 规格的 39 个 + 第四轮 W8 在规格之外加的 1 个（`get_exchange_rate`，定义在 `scripts/v7/ai/tool-extras.json`）。
    @Test func toolCatalogHasExactlyTheFortyCallableToolsSortedByName() throws {
        let names = AssistantToolCatalog.names
        #expect(names.count == 40)
        #expect(names == names.sorted())
        #expect(Set(names) == Set(AssistantToolName.allCases.map(\.rawValue)))
        #expect(!names.contains("app.resolve_preview"))
        for definition in AssistantToolCatalog.definitions?.arrayValue ?? [] {
            let schema = try #require(definition["input_schema"])
            #expect(schema["type"]?.stringValue == "object")
            #expect(schema["additionalProperties"]?.boolValue == false)
            let toolName = definition["name"]?.stringValue ?? "?"
            let toolDescription = definition["description"]?.stringValue ?? ""
            #expect(toolDescription.isEmpty == false, "工具 \(toolName) 的 description 是空的")
        }
    }

    @Test func showPageDestinationsMatchTheToolDefinition() throws {
        let showPage = try #require(AssistantToolCatalog.definitions?.arrayValue?.first { $0["name"]?.stringValue == "show_page" })
        let pages = showPage["input_schema"]?["properties"]?["page"]?["enum"]?.arrayValue?.compactMap(\.stringValue) ?? []
        #expect(Set(pages) == Set(AssistantPage.allCases.map(\.rawValue)))
        #expect(pages.count == 35)
    }

    @Test func periodsAndKindsMatchTheToolDefinition() throws {
        let showReceipts = try #require(AssistantToolCatalog.definitions?.arrayValue?.first { $0["name"]?.stringValue == "show_receipts" })
        let props = try #require(showReceipts["input_schema"]?["properties"])
        #expect(props["period"]?["enum"]?.arrayValue?.compactMap(\.stringValue) == AssistantPeriod.allCases.map(\.rawValue))
        #expect(Set(props["kinds"]?["items"]?["enum"]?.arrayValue?.compactMap(\.stringValue) ?? []) == Set(SearchEngine.Kind.allCases.map(\.rawValue)))
        #expect(Set(props["tags"]?["items"]?["enum"]?.arrayValue?.compactMap(\.stringValue) ?? []) == Set(SearchEngine.Mark.allCases.map(\.rawValue)))
    }

    @Test func prioritiesMatchTheSpecCounts() {
        let byPriority = Dictionary(grouping: AssistantToolName.allCases, by: \.priority).mapValues(\.count)
        // 规格 §1：P0 是 13 个，其中 `app.resolve_preview` 不是工具 ⇒ 这里 12 个。
        #expect(byPriority[.p0] == 12)
        #expect(byPriority[.p1] == 18)
        #expect(byPriority[.p2] == 10)                // 规格 9 个 + W8 的 get_exchange_rate
        let byKind = Dictionary(grouping: AssistantToolName.allCases, by: \.kind).mapValues(\.count)
        #expect(byKind[.present] == 9 && byKind[.read] == 16 && byKind[.preview] == 12 && byKind[.undo] == 1 && byKind[.help] == 2)
    }

    // MARK: 注册表

    @Test func registryAnswersUnknownAndUnimplementedToolsWithErrorsAndCountsTheirSize() async throws {
        let container = try SharedModelContainer.makeInMemoryContainer()
        let services = AssistantServices(presenter: AssistantPresenter(), previews: AssistantPreviewStore(),
                                         handles: AssistantHandleStore(), help: AssistantHelpIndex(sections: []), eval: AssistantEvalState())
        let ctx = AssistantToolContext(modelContext: ModelContext(container), lang: "en", services: services)
        let registry = AssistantToolRegistry()

        let unknown = await registry.call(name: "delete_everything", input: .object([:]), ctx: ctx)
        #expect(unknown.error?.code == .invalid)

        let unimplemented = await registry.call(name: "get_overview", input: .object([:]), ctx: ctx)
        #expect(unimplemented.error?.code == .unsupported)
        #expect(services.eval.toolResultChars == unimplemented.json.renderedCount)
        #expect(services.eval.overBudget.isEmpty)
    }

    // MARK: 短 id

    @Test func shortIDsAreEightHexDigitsAndGrowWhenTheyCollide() throws {
        let a = try #require(UUID(uuidString: "3F2A9C1E-0000-4000-8000-000000000001"))
        let b = try #require(UUID(uuidString: "3F2A9C1E-1111-4000-8000-000000000002"))
        let c = try #require(UUID(uuidString: "A81F03C2-0000-4000-8000-000000000003"))
        #expect(AssistantShortID.short(a) == "3f2a9c1e")
        let shorts = AssistantShortID.short([a, b, c])
        #expect(shorts[a] == "3f2a9c1e0000")
        #expect(shorts[b] == "3f2a9c1e1111")
        #expect(shorts[c] == "a81f03c2")
        #expect(AssistantShortID.matches("3f2a9c1e", a))
        #expect(AssistantShortID.matches("3F2A9C1E-0000", a))
        #expect(!AssistantShortID.matches("3f2a9c1e1", a))
        #expect(!AssistantShortID.matches("3f2a", a))          // 少于 8 位不认
        #expect(!AssistantShortID.matches("星巴克那笔", a))
    }

    // MARK: handle

    @Test func handleStoreKeepsTheLastEightForTenMinutes() {
        let store = AssistantHandleStore()
        let start = Date(timeIntervalSince1970: 1_795_000_000)
        var first = AssistantFilter()
        first.merchant = "Tesco"
        let firstHandle = store.put(first, now: start)
        #expect(firstHandle == "h_001")
        #expect(store.get(firstHandle, now: start.addingTimeInterval(599))?.merchant == "Tesco")
        #expect(store.get(firstHandle, now: start.addingTimeInterval(601)) == nil)

        let second = AssistantHandleStore()
        let handles = (0..<9).map { _ in second.put(AssistantFilter(), now: start) }
        #expect(second.get(handles[0], now: start) == nil)      // 第 9 个把第 1 个挤掉
        #expect(second.get(handles[8], now: start) != nil)
        #expect(second.get("h_zzz", now: start) == nil)
    }

    // MARK: 大脑与同意

    @Test func brainFollowsConsentThenOnDeviceReadiness() {
        #expect(AssistantBrainPolicy.brain(consent: .granted, onDeviceReady: true) == .cloud)
        #expect(AssistantBrainPolicy.brain(consent: .granted, onDeviceReady: false) == .cloud)
        #expect(AssistantBrainPolicy.brain(consent: .declined, onDeviceReady: true) == .onDevice)
        #expect(AssistantBrainPolicy.brain(consent: .declined, onDeviceReady: false) == .rulesOnly)
        #expect(AssistantBrainPolicy.brain(consent: .undecided, onDeviceReady: true) == .onDevice)
    }

    @Test func consentIsUndecidedUntilAnsweredAndCanBeTakenBack() {
        AssistantConsentStore.reset()
        defer { AssistantConsentStore.reset() }
        #expect(AssistantConsentStore.current == .undecided)
        #expect(AssistantConsentStore.decidedAt == nil)
        let now = Date(timeIntervalSince1970: 1_795_000_000)
        AssistantConsentStore.set(.granted, now: now)
        #expect(AssistantConsentStore.current == .granted)
        #expect(AssistantConsentStore.decidedAt == now)
        AssistantConsentStore.set(.declined, now: now.addingTimeInterval(60))
        #expect(AssistantConsentStore.current == .declined)
        AssistantConsentStore.set(.undecided, now: now)
        #expect(AssistantConsentStore.current == .undecided)
    }

    @Test func onDeviceEscalationPromptsForCloudOnlyWhereTheRulingSays() {
        #expect(KeeperEscalationReason.teach.promptsCloudOnDevice)
        #expect(KeeperEscalationReason.elsewhere.promptsCloudOnDevice && KeeperEscalationReason.elsewhere.keepsOnDeviceLine)
        #expect(!KeeperEscalationReason.unclear.promptsCloudOnDevice)
        #expect(!KeeperEscalationReason.cutFeature.promptsCloudOnDevice)
    }

    // MARK: 预览 / 传输 / 评测出口

    @Test func previewNumbersPrintLikeTheMockup() {
        #expect(AssistantPreviewStore.number("p_82") == "P-82")
        #expect(AssistantPreviewOutcome(.applied, fields: ["changed": ["amount": [4.5, 5.2]]]).json(previewID: "p_82").rendered()
                == #"{"changed":{"amount":[4.5,5.2]},"preview_id":"p_82","status":"applied"}"#)
    }

    @Test func scriptedTransportReplaysItsStepsAndRecordsRequests() async throws {
        let transport = ScriptedAssistantTransport([
            ScriptedAssistantTransport.toolUse([(id: "t1", name: "get_overview", input: .object([:]))]),
            ScriptedAssistantTransport.text("本期花了 £640。"),
            .fail(.offline),
        ])
        let request = AssistantCloudRequest(route: .tools, system: [["type": "text", "text": "rules"]],
                                            messages: [["role": "user", "content": [["type": "text", "text": "这个月到现在什么情况"]]]])
        let first = try await transport.send(request)
        #expect(first.stopReason == .toolUse)
        #expect(first.toolUses.map(\.name) == ["get_overview"])
        let second = try await transport.send(request)
        #expect(second.text == "本期花了 £640。")
        await #expect(throws: AssistantTransportError.offline) { try await transport.send(request) }
        await #expect(throws: AssistantTransportError.malformed) { try await transport.send(request) }   // 脚本用完了
        #expect(transport.requests.count == 4)
        #expect(request.body.rendered().hasPrefix(#"{"messages":"#))    // 键序固定；被转发服务钉死的字段不在里面
        #expect(request.body["model"] == nil && request.body["max_tokens"] == nil)
    }

    @Test func evalStateExposesTheFourPathsFromTheSpec() {
        let eval = AssistantEvalState()
        eval.recordPresented(["tool": "show_receipts", "surface": "chat", "view": "receipts", "count": 7])
        eval.recordPreview(["preview_id": "p_82", "tool": "propose_receipt_edit", "status": "awaiting_user"])
        eval.recordPreview(["preview_id": "p_82", "tool": "propose_receipt_edit", "status": "applied"])
        eval.addToolResult(tool: .askChoice, chars: 30)
        eval.addModelCall(AssistantUsage(inputTokens: 10, cacheReadTokens: 8_000, cacheWriteTokens: 300, outputTokens: 120))
        let snapshot = eval.snapshot()
        #expect(snapshot["assistant"]?["presented"]?.arrayValue?.count == 1)
        #expect(snapshot["assistant"]?["previews"]?.arrayValue?.count == 1)
        #expect(snapshot["assistant"]?["previews"]?.arrayValue?.first?["status"]?.stringValue == "applied")
        #expect(snapshot["assistant"]?["tool_result_chars"]?.intValue == 30)
        #expect(snapshot["assistant"]?["model_calls"]?.intValue == 1)
        #expect(eval.overBudget == ["ask_choice": 30])
        #expect(eval.usage.promptTokens == 8_310 && eval.usage.contextTokensAfter == 8_430)
    }

    @Test func screenNamesDropTheMockupNumber() {
        #expect(AssistantPresenter.screenName(.settings) == "settings")
        #expect(AssistantPresenter.screenName(.search(nil)) == "search")
        #expect(AssistantPresenter.screenName(.help(id: "num.business_day_key")) == "help")
        #expect(AssistantPresenter().screenState() == .idle)
    }
}
