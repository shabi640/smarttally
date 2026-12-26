//
//  AIF5HeadlessTests.swift
//  financeTests · v7 AI 接口批 · F5 无界面入口（契约 §2.14、RULINGS A9）
//
//  三条：「记一笔 → 按好」「改 → 按算了」「问一个数」，各给出评测状态快照（`eval.snapshot()`）；外加「不动」「改一格再付款」。
//  走的是与掌柜条同一套代码（`KeeperConversation`）；会话流、服务、路由都是这一次自己的，⛔ 不碰 `.shared`、⛔ 不碰用户的联网同意。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial)
@MainActor
struct AIF5HeadlessTests {

    private struct Ledger {
        let container: ModelContainer
        let context: ModelContext
        init(afterKeeperEntry: Bool = false) throws {
            MockupFixture.apply(settings: ())
            container = try SharedModelContainer.makeInMemoryContainer()
            context = ModelContext(container)
            try MockupFixture.seed(into: context, lang: "zh-Hans")
            if afterKeeperEntry { try MockupFixture.seedAfterKeeperEntry(context: context, lang: "zh-Hans") }
        }
    }

    private func modelCalls(_ r: KeeperHeadless.Result) -> Int? { r.snapshot["assistant"]?["model_calls"]?.intValue }
    private func previews(_ r: KeeperHeadless.Result) -> [AssistantJSON] { r.snapshot["assistant"]?["previews"]?.arrayValue ?? [] }

    // MARK: 记一笔 → 按好

    @Test func logOneThenTapOK() async throws {
        let l = try Ledger()
        // 第四轮 W14：联网时不再先发抽取、由引擎出草稿；卡由工具摆（`propose_receipt`），按了之后模型说那一句。
        let r = await KeeperHeadless.run("星巴克 32", tap: .approve,
                                         transport: ScriptedAssistantTransport([f5StarbucksPropose(), ScriptedAssistantTransport.text("记好了，星巴克 £32.00，在咖啡铺。")]),
                                         deviceModel: RulesOnlyKeeperModel(), actions: SpyKeeperActions(),
                                         context: l.context, now: MockupFixture.now, lang: "zh-Hans")
        #expect(r.blocks == ["draft"])
        #expect(r.previews.values.first == .applied)
        #expect(r.turn.draftCard?.state == .applied)
        #expect(r.say?.contains("星巴克") == true)                       // 办成之后那一句（W14 起是模型说的，脚本里给的）
        let rows = (try? l.context.fetch(FetchDescriptor<Transaction>())) ?? []
        #expect(rows.contains { $0.merchant == "星巴克" && abs($0.amount - 32) < 0.001 })
        #expect(modelCalls(r) == 2)                                       // W14：摆卡一次 + 按了之后一次（改前抽取一次）
        #expect(previews(r).first?["tool"]?.stringValue == "propose_receipt")
        #expect(previews(r).first?["status"]?.stringValue == "applied")
    }

    @Test func logOneAndDoNothingWritesNothing() async throws {
        let l = try Ledger()
        let before = f5Digest(l.context)
        let r = await KeeperHeadless.run("星巴克 32", tap: .none, transport: ScriptedAssistantTransport([f5StarbucksPropose()]),
                                         deviceModel: RulesOnlyKeeperModel(), actions: SpyKeeperActions(),
                                         context: l.context, now: MockupFixture.now, lang: "zh-Hans")
        #expect(r.previews.values.first == .awaitingUser)
        #expect(f5Digest(l.context) == before)                            // 按钮之前库没变
    }

    /// 走工具路线的「记一笔 → 按好」：工具调用停在卡上，按了之后模型写完那一句。
    @Test func logOneThroughTheToolLoopThenTapOK() async throws {
        let l = try Ledger()
        let transport = ScriptedAssistantTransport([
            ScriptedAssistantTransport.toolUse([(id: "p1", name: "propose_receipt", input: ["amount": 4.6, "merchant": "Pret", "shop": "咖啡"])]),
            ScriptedAssistantTransport.text("记好了，在咖啡铺。"),
        ])
        let r = await KeeperHeadless.run("早上那杯拿铁 4.6 帮我记上", tap: .approve, transport: transport,
                                         cloudModel: F5SpyModel(route: .outOfScope), deviceModel: RulesOnlyKeeperModel(),
                                         actions: SpyKeeperActions(), context: l.context, now: MockupFixture.now, lang: "zh-Hans")
        #expect(r.say == "记好了，在咖啡铺。")
        #expect(r.previews.values.first == .applied)
        #expect(transport.requests.map(\.route) == [.tools, .tools])
        #expect(modelCalls(r) == 2)
        let chars = r.snapshot["assistant"]?["tool_result_chars"]?.intValue ?? 0
        #expect(chars > 0)
    }

    @Test func editOneFieldThenPay() async throws {
        let l = try Ledger()
        let r = await KeeperHeadless.run("星巴克 32", tap: .editAmountThenPay(23),
                                         transport: ScriptedAssistantTransport([f5StarbucksPropose(), ScriptedAssistantTransport.text("记好了。")]),
                                         deviceModel: RulesOnlyKeeperModel(), actions: SpyKeeperActions(),
                                         context: l.context, now: MockupFixture.now, lang: "zh-Hans")
        #expect(r.previews.values.first == .editedApplied)
        let rows = (try? l.context.fetch(FetchDescriptor<Transaction>())) ?? []
        #expect(rows.contains { $0.merchant == "星巴克" && abs($0.amount - 23) < 0.001 })      // 写的是页上改过的那个数
    }

    // MARK: 改 → 按算了

    @Test func editThenTapCancel() async throws {
        let l = try Ledger()
        let before = f5Digest(l.context)
        let r = await KeeperHeadless.run("刚才那笔备注写上 给妈妈带的", tap: .decline, transport: ScriptedAssistantTransport([]),
                                         deviceModel: RulesOnlyKeeperModel(), actions: SpyKeeperActions(),
                                         context: l.context, now: MockupFixture.now, lang: "zh-Hans",
                                         lastReceiptID: MockupFixture.IDs.todayStarbucks)
        #expect(r.blocks == ["confirm"])
        #expect(r.previews.values.first == .declined)
        #expect(r.say == KeeperChatCopy.declined("zh-Hans"))
        #expect(f5Digest(l.context) == before)
        #expect(modelCalls(r) == 0)                                       // 规则认的：一次模型都不调
    }

    // MARK: 问一个数

    /// 第四轮 W1a（RULINGS H1-78）改了联网那一半：「这个月咖啡多少」是问句、带「这个月」⇒ 放手的闸直接交工具循环，⛔ 不再先发一次抽取
    ///（原来：抽取一次 → 规则层算出答案卡，`model_calls == 1`）。现在是工具循环里模型调 `get_spending(show: true)` 摆答案卡、再说一句。
    @Test func askANumber() async throws {
        let l = try Ledger(afterKeeperEntry: true)
        let before = f5Digest(l.context)
        let transport = ScriptedAssistantTransport([
            ScriptedAssistantTransport.toolUse([(id: "g1", name: "get_spending", input: ["period": "this_period", "shop": "咖啡", "show": true])]),
            ScriptedAssistantTransport.text("这个月咖啡 £73.80。"),
        ])
        let r = await KeeperHeadless.run("这个月咖啡多少", transport: transport,
                                         deviceModel: RulesOnlyKeeperModel(), actions: SpyKeeperActions(),
                                         context: l.context, now: MockupFixture.now, lang: "zh-Hans")
        #expect(transport.requests.map(\.route) == [.tools, .tools])     // 抽取那一跳一次都没发
        #expect(r.blocks == ["answer"])
        #expect(r.turn.answerCard?.big == "£73.80")
        #expect(r.say == "这个月咖啡 £73.80。")
        #expect(modelCalls(r) == 2)
        #expect(previews(r).isEmpty)
        #expect(f5Digest(l.context) == before)
    }
}
