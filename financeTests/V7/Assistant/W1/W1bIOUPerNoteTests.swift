//
//  W1bIOUPerNoteTests.swift
//  financeTests · v7 AI 接口批 · 第四轮 W1b 追加（总控 11-14）：掌柜规则层挑「还谁 / 谁还的」、回话里的「还剩」逐张算（RULINGS H3-91：欠条逐张算、两个方向永远不相抵）
//
//  改前 `KeeperFacts.openIOUs` 是 1.0 `IOULedger.buckets` 按人 × 币种轧净的旧分桶：小明欠我 50、我欠小明 30 ⇒ 一桶 +20 ——
//  「还给小明 10」在「我欠」那一侧找不到小明（回话不说还剩）、「小明还了我 20」说「两清了」（其实他还欠 30）、「还了 10」不问是还谁的。
//  改后与钱庄页同一份账（`IOUEngine.owedToMe` / `iOwe`，逐张），找人、算还剩都从它来。联网时这几句交工具循环（工具那一路本来就逐张）。
//  先红后绿：还给小明 / 小明还了我 / 还了 10 / 先借先还那四条在改之前红（W1b-NOTES 第 13 节记了改前的回话与红的那一趟）；
//  问还剩多少、联网交工具循环那两条改前改后都绿（钉住两条路与钱庄问句读的是同一份账）。模型那一跳是 1.0 规则层替身。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct W1bIOUPerNoteTests {

    private func reply(_ w: KeeperWorld, _ text: String) async -> KeeperReply {
        await w.engine.reply(text, context: w.context)
    }

    private func day(_ n: Int) -> Date { KeeperWorld.now.addingTimeInterval(-Double(n) * 86_400) }

    /// 小明欠我 50（23 天前借给他的）、我欠小明 30（19 天前问他借的）。
    private func xiaoMing() throws -> KeeperWorld {
        let w = try KeeperWorld()
        try IOUEngine.addIOU(.owedToMe, who: "小明", amount: 50, currency: "GBP", date: day(23), context: w.context, now: KeeperWorld.now)
        try IOUEngine.addIOU(.iOwe, who: "小明", amount: 30, currency: "GBP", date: day(19), context: w.context, now: KeeperWorld.now)
        return w
    }

    private func open(_ direction: IOURow.Direction, _ who: String, _ w: KeeperWorld) -> [IOURow] {
        (direction == .owedToMe ? IOUEngine.owedToMe(context: w.context) : IOUEngine.iOwe(context: w.context))
            .filter { BankKit.personKey($0.who) == BankKit.personKey(who) && $0.kind != .claim }
    }

    // MARK: - 两个方向都有欠条的同一个人

    @Test func repayingSomeoneWhoAlsoOwesMeCountsOnlyWhatIOweHim() async throws {
        let w = try xiaoMing()
        let r = await reply(w, "还给小明 10")
        let d = try #require(r.outcome.draft, "\(r.outcome.shape)")
        #expect(d.entry == .repaid)
        #expect(d.merchant == "小明")
        // 我欠小明 30，还 10 ⇒ 还欠 20（改前：「钱庄里记一笔。」—— 一桶 +20 不在「我欠」那一侧）。
        #expect(r.outcome.keeperLine == KeeperCopy.repaidLine(who: "小明", amount: 10, remaining: 20, code: "GBP", "zh-Hans"),
                "\(r.outcome.shape)")
    }

    @Test func gettingBackFromSomeoneIAlsoOweCountsOnlyWhatHeOwesMe() async throws {
        let w = try xiaoMing()
        let r = await reply(w, "小明还了我 20")
        let d = try #require(r.outcome.draft, "\(r.outcome.shape)")
        #expect(d.entry == .gotBack)
        // 小明欠我 50，还了 20 ⇒ 还欠你 30（改前：「两清了。」—— 拿轧净的 +20 去减）。
        #expect(r.outcome.keeperLine == KeeperCopy.gotBackLine(who: "小明", amount: 20, remaining: 30, code: "GBP", "zh-Hans"),
                "\(r.outcome.shape)")
    }

    @Test func repayingWithoutANameAsksWhenSomeoneElseIsAlsoOwed() async throws {
        // 夹具里我只欠小王；再加上我欠小明 30 ⇒「还了 10」该问还给谁（改前小明那一桶轧成 +20 不在「我欠」那一侧，直接认成小王）。
        let w = try xiaoMing()
        let r = await reply(w, "还了 10")
        #expect(r.outcome.draft == nil, "\(r.outcome.shape)")
        #expect(r.outcome.followUpChips.contains("小明"), "\(r.outcome.shape)")
        #expect(r.outcome.followUpChips.contains("小王"), "\(r.outcome.shape)")
    }

    @Test func askingHowMuchIsLeftReadsTheSameBook() async throws {
        // 问还剩多少：钱庄问句那一路本来就逐张（`KeeperBankAnswers.person`）—— 钉住它与上面两句回话同一个数。
        let w = try xiaoMing()
        let owed = await reply(w, "小明还欠我多少")
        #expect(owed.outcome.answer?.big == "£50.00", "\(owed.outcome.shape)")
        let owe = await reply(w, "我还欠小明多少")
        #expect(owe.outcome.answer?.big == "£30.00", "\(owe.outcome.shape)")
    }

    @Test func onlineTheseGoToTheToolLoop() async throws {
        // 联网时这几句规则不接（W1a），整句交工具循环 —— 工具那一路（`propose_receipt` 的还钱、`ReceiptWriter.payRepayment`）本来就读
        // `IOUEngine.owedToMe` / `iOwe`（逐张）。两条路于是同一份账。
        let w = try xiaoMing()
        for text in ["还给小明 10", "小明还了我 20", "还了 10"] {
            let r = await w.engine.reply(text, context: w.context, scope: .cloud)
            #expect(r.outcome.draft == nil, "\(text) → \(r.outcome.shape)")
            #expect(r.escalation == .cloudRuleOff, "\(text) → \(String(describing: r.escalation))")
        }
    }

    // MARK: - 多张欠条、先借先还

    @Test func severalNotesFirstInFirstOutAndTheLineMatchesTheBankPage() async throws {
        // 我欠小红两张（20 天前 £20、14 天前 £30），小红也欠我一张 £15（12 天前）。
        let w = try KeeperWorld()
        try IOUEngine.addIOU(.iOwe, who: "小红", amount: 20, currency: "GBP", date: day(20), context: w.context, now: KeeperWorld.now)
        try IOUEngine.addIOU(.iOwe, who: "小红", amount: 30, currency: "GBP", date: day(14), context: w.context, now: KeeperWorld.now)
        try IOUEngine.addIOU(.owedToMe, who: "小红", amount: 15, currency: "GBP", date: day(12), context: w.context, now: KeeperWorld.now)
        let r = await reply(w, "还给小红 40")
        let d = try #require(r.outcome.draft, "\(r.outcome.shape)")
        // 我欠的两张一共 50，还 40 ⇒ 还欠 10（改前：一桶 −50 + 15 = −35，35 − 40 < 0 ⇒「两清了。」）。
        #expect(r.outcome.keeperLine == KeeperCopy.repaidLine(who: "小红", amount: 40, remaining: 10, code: "GBP", "zh-Hans"),
                "\(r.outcome.shape)")
        // 付掉（同草稿卡上的钮 → `ReceiptWriter.pay`）：钱庄页那一份账（逐张）也是还欠 10，先借的那张（£20）先还清。
        _ = try ReceiptWriter.pay(d, shop: nil, learn: false, context: w.context, now: KeeperWorld.now)
        let left = open(.iOwe, "小红", w)
        #expect(left.count == 1)
        #expect(abs((left.first?.remaining ?? -1) - 10) < 0.001, "\(left.map(\.remaining))")
        #expect(left.first.map { abs($0.original - 30) < 0.001 } == true, "先借的 £20 那张应先还清")
        // 小红欠我的那张一分没动（两个方向不相抵）。
        #expect(open(.owedToMe, "小红", w).map(\.remaining) == [15])
    }
}
