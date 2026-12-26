//
//  ExampleSentencesNoBrandTests.swift
//  financeTests · v7（1.1 · 文133–文144 换掉真店名，RULINGS 第 225 条）
//
//  App 里写给用户看的例句不再用真店名（星巴克 / Tesco / Nando's…），换成「咖啡 32」「晚饭 96 四个人 AA」这种普通词。
//  这里钉：每个例句点下去 / 说出口，**没联网**走到原来那个地方（记一笔 → 咖啡那家店的草稿；AA → AA 草稿；列出来 → 那张答案卡；
//  这个月……都改成日用 → 要联网的那一块），**联网**照旧整句交工具循环（只发 tools 一跳）。
//  删（「把咖啡那笔删了」/ "Delete the coffee one"）也换了：没联网两边进同一个入口（`KeeperRules.deletesNamedEntry`；英文原来被 1.0 的路由判成设置类、答「Settings are behind the gear」），联网整句交工具循环。
//  ⚠️ 挂 `.v7Serial`：「删」那一条读 `KeeperLastReceipt`（进程级的「刚才那笔」），整套测试一起跑时别的套件记下的那一笔会串进来、把「删咖啡那笔」答成别的；与 V7 套件互斥才稳。
//
import Foundation
import SwiftData
import Testing
@testable import finance

@MainActor
@Suite(.v7Serial)
struct ExampleSentencesNoBrandTests {

    /// 一句话没联网点下去的那一轮 + 联网时发了哪几跳。
    private static func run(_ said: String, lang: String) async throws -> (offline: KeeperChatTurn, online: [AssistantCloudRequest.Route]) {
        let off = try F5World(lang: lang, consent: .declined, deviceReady: true, steps: [])
        let turn = await off.say(said)
        let on = try F5World(lang: lang, consent: .granted, steps: [AIN5PhraseGateTests.toolsText("ok")])
        _ = await on.say(said)
        return (turn, on.transport.requests.map(\.route))
    }

    @Test("记一笔：落到咖啡那家店（草稿、商户 = 例句里的词、店 = Coffee）", arguments: [
        ("zh-Hans", "咖啡 32", 32.0), ("en", "Coffee 32", 32.0), ("zh-Hans", "咖啡 4.6", 4.6), ("en", "Coffee 4.6", 4.6),
    ])
    func logOneLandsAtTheCoffeeShop(_ lang: String, _ said: String, _ amount: Double) async throws {
        let r = try await Self.run(said, lang: lang)
        let d = r.offline.draftCard?.draft
        #expect(d != nil, "\(said)：\(r.offline.blockNames)")
        #expect(d?.shopName == "Coffee" && d?.amount == amount, "\(said)")
        #expect(d?.merchant == said.split(separator: " ").first.map(String.init), "\(said)")
        #expect(r.online == [.tools], "\(said)")
    }

    @Test("AA：出 AA 草稿（四个人、一共 96）", arguments: [("zh-Hans", "晚饭 96 四个人 AA"), ("en", "Dinner 96 split four ways")])
    func splitMakesAnAADraft(_ lang: String, _ said: String) async throws {
        let r = try await Self.run(said, lang: lang)
        let d = r.offline.draftCard?.draft
        #expect(d != nil, "\(said)：\(r.offline.blockNames)")
        #expect(d?.aa?.people == 4 && d?.amount == 96, "\(said)")
        #expect(r.online == [.tools], "\(said)")
    }

    @Test("列出来 / 问这个月：出那张答案卡", arguments: [
        ("zh-Hans", "今年的咖啡都列出来"), ("en", "All of this year's coffee"), ("zh-Hans", "咖啡这个月"), ("en", "Coffee this month"),
    ])
    func askListsOntoAnAnswerCard(_ lang: String, _ said: String) async throws {
        let r = try await Self.run(said, lang: lang)
        #expect(r.offline.answerCard != nil, "\(said)：\(r.offline.blockNames)")
        #expect(r.online == [.tools], "\(said)")
    }

    @Test("批量改：没联网照旧是「要联网」那一块（和换名前同一块），联网整句交工具循环", arguments: [
        ("zh-Hans", "这个月超市都改成日用"), ("en", "This month's supermarkets → Grocery"),
    ])
    func batchEditNeedsTheKeeperOnline(_ lang: String, _ said: String) async throws {
        let r = try await Self.run(said, lang: lang)
        #expect(r.offline.needsCloudBlock != nil, "\(said)：\(r.offline.blockNames)")
        #expect(r.offline.draftCard == nil && r.offline.confirmCard == nil, "\(said)：没联网不替它办")
        #expect(r.online == [.tools], "\(said)")
    }

    @Test("删：没联网中文答「今天还没记过」；英文进同一个入口、不再答「设置在齿轮里」（按 1.0 的单笔规则答，不写账）；联网整句交工具循环", arguments: [
        ("zh-Hans", "把咖啡那笔删了"), ("en", "Delete the coffee one"), ("en", "Remove that coffee receipt"),
    ])
    func deleteOneIsNoLongerAnsweredWithSettings(_ lang: String, _ said: String) async throws {
        let r = try await Self.run(said, lang: lang)
        let text = r.offline.say?.text ?? ""
        #expect(!text.contains("Settings are behind") && !text.contains("设置在掌柜页"), "\(said)：\(r.offline.blockNames) \(text)")
        #expect(!r.offline.blockNames.isEmpty || !text.isEmpty, "\(said)：什么都没答")
        #expect(r.offline.draftCard == nil, "\(said)：不是记一笔")
        if lang == "zh-Hans" { #expect(text == KeeperCopy.noLastReceipt(lang), "\(said)：\(text)") }
        #expect(r.online == [.tools], "\(said)")
    }

    @Test("删的反例：「Delete the coffee shop」「Delete my coffee limit」不走删笔那条路", arguments: [
        "Delete the coffee shop", "Delete my coffee limit", "Delete the last one", "Delete the coffee one 12",
    ])
    func deleteCounterExamples(_ said: String) {
        #expect(!KeeperRules.deletesNamedEntry(said), "\(said)")
    }

    // MARK: Siri / 快捷指令的例句（1.0 的规则层读得出）

    @Test("Siri 的例句读得出金额，确认框起得来", arguments: [
        ("咖啡 32", 32.0, "today"), ("Coffee 4.50", 4.5, "today"), ("Groceries 12.40 yesterday", 12.4, "daysAgo:1"),
    ])
    func siriExamplesAreReadable(_ said: String, _ amount: Double, _ day: String) {
        let d = LedgerSentenceRules.resolve(utterance: said, raw: [:], categories: ["Coffee", "Grocery", "Other"], currencies: ["GBP"], accounts: [], homeCurrency: "GBP")
        #expect(d.amount == amount && d.canConfirm, "\(said)")
        #expect(d.day.token == day, "\(said)")
    }

    @Test("拒绝话术里的提示句（EntryRefusalCopy）：「上个月咖啡那笔」「that coffee last month」读成上个月的查询")
    func refusalHintsAreQueries() {
        for said in ["上个月咖啡那笔", "that coffee last month"] {
            let q = LedgerQueryRules.resolve(utterance: said, raw: [:], categories: ["Coffee", "Grocery"], currencies: ["GBP"], accounts: [], merchants: [])
            #expect(q.period == .lastPeriod, "\(said)")
        }
    }
}
