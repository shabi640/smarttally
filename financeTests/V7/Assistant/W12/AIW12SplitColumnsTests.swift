//
//  AIW12SplitColumnsTests.swift
//  financeTests · v7 AI 接口批 · 第四轮 W12：答案卡分开印的那几栏各是什么字（RULINGS H4-97；稿图 174；`AssistantAnswerSplit`）
//
//  这一份要新接口（`KeeperAnswerCardModel.split`、`AssistantAnswerSplit`）才编得过：改之前编不过（红在编译）。只用旧接口、在没改的代码上
//  跑出红的那几条在 `AIW12AnswerAndDraftTests.swift`。
//  稿图数据集（2026-11-24 周二 09:41）。几类钱的行从夹具里按资金类型取（`SearchEngine.kind(of:)`），用 B1 的假查询结果摆进卡里。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIW12SplitColumnsTests {

    private func card(_ w: B1World, _ input: AssistantJSON = [:]) async throws -> (card: KeeperAnswerCardModel, value: AssistantJSON) {
        let value = try #require(await w.call(.showReceipts, input).b1OK)
        guard case .answer(let card)? = w.blocks.last else { throw W12Missing.card }
        return (card, value)
    }

    private enum W12Missing: Error { case card, row(String) }

    /// 夹具里第一张某类钱（按资金类型、方向）。
    private func row(_ w: B1World, _ kind: SearchEngine.Kind, _ dir: AssistantDir) throws -> Transaction {
        guard let t = B1World.allReceipts(w.context).first(where: { SearchEngine.kind(of: $0) == kind && AssistantDir.flow(of: $0) == dir }) else {
            throw W12Missing.row("\(kind) \(dir)")
        }
        return t
    }

    private func columns(_ split: KeeperAnswerSplit?) -> [String] {
        (split?.columns ?? []).map { "\($0.title)｜\($0.big)｜\($0.sub)" }
    }

    // MARK: - 稿图 174

    /// 「这个月的还款」：还出去 £200 · 1 笔 · 我欠的 ｜ 收回来 £24 · 1 笔 · 欠我的；底下「两个方向各算各的，不相加也不相抵」。
    /// 两栏的数就是返回里 `by_dir` 的那一份（同一次 `hits.byDir`）。
    @Test func repaymentsMatchMockup174() async throws {
        let w = try B1World()
        w.presenter.source = .live
        let (card, value) = try await card(w, ["kinds": ["repayment"], "period": "this_period"])
        let split = try #require(card.split)
        #expect(columns(split) == ["还出去｜£200｜1 笔 · 我欠的", "收回来｜£24｜1 笔 · 欠我的"])
        #expect(split.note == "两个方向各算各的，不相加也不相抵")
        let out = try #require(value["by_dir"]?["GBP"]?["out"]?.doubleValue)
        let back = try #require(value["by_dir"]?["GBP"]?["in"]?.doubleValue)
        #expect(split.columns.map(\.big) == [STMoney.compact(out, "GBP"), STMoney.compact(back, "GBP")])
        #expect(card.big == nil && card.note == nil)
        #expect(card.receiptIDs.count == 2)                 // 下面照旧贴两张还款
    }

    /// 英文（i18n-en-8.js）：Paid back £200 · 1 payment · I owed ｜ Got back £24 · 1 payment · owed me；Kept apart · never added, never netted。
    @Test func repaymentsInEnglish() async throws {
        let w = try B1World(lang: "en")
        w.presenter.source = .live
        let (card, _) = try await card(w, ["kinds": ["repayment"], "period": "this_period"])
        #expect(columns(card.split) == ["Paid back｜£200｜1 payment · I owed", "Got back｜£24｜1 payment · owed me"])
        #expect(card.split?.note == "Kept apart · never added, never netted")
    }

    // MARK: - 别的几类钱的两个方向（问法表见 `AssistantAnswerSplit` 文件头）

    /// 借出 + 借入（「这个月的欠条」）：第五轮 R5A 照稿图 190 改叫「欠我的 ｜ 我欠的」，栏下写是哪一类（RULINGS H5-116；
    /// 改之前是「借出去 · 1 笔 · 欠我的 ｜ 借进来 · 1 笔 · 我欠的」）。夹具里最新的一张「借出」档是 AA 带出来的，所以栏下写「AA」。
    @Test func loansNameBothSides() async throws {
        let w = try B1World()
        let lent = try row(w, .lent, .out), borrowed = try row(w, .borrowed, .in)
        w.presenter.source = B1World.fakeSource(rows: { [lent, borrowed] })
        let (card, _) = try await card(w)
        #expect(columns(card.split) == ["欠我的｜\(STMoney.compact(lent.amount, lent.currencyCode))｜1 张 · \(KeeperBankCopy.kind(IOUEngine.kind(of: lent), "zh-Hans"))",
                                        "我欠的｜\(STMoney.compact(abs(borrowed.amount), borrowed.currencyCode))｜1 张 · 借入"])
    }

    /// 店里的小票带退款（「这个月的 Tesco」）：花出去 ｜ 退回来；不印原来那行「搜索口径：…退款会抵减」。
    @Test func spendingWithARefundSplitsToo() async throws {
        let w = try B1World()
        let spend = try row(w, .spend, .out)
        let refund = try row(w, .refund, .in)
        w.presenter.source = B1World.fakeSource(rows: { [spend, refund] })
        let (card, value) = try await card(w)
        #expect(card.split?.columns.map(\.title) == ["花出去", "退回来"])
        #expect(card.split?.columns.map(\.sub) == ["1 张", "1 张"])      // 第五轮 R5A（稿图 189）：小票论「张」（改之前一律「笔」）
        #expect(card.note == nil)
        #expect(value["by_dir"] != nil)
    }

    /// 金库（存 + 取）：存进金库 ｜ 从金库取。
    @Test func vaultMovesNameBothSides() async throws {
        let w = try B1World()
        let into = try row(w, .vault, .toVault), out = try row(w, .vault, .fromVault)
        w.presenter.source = B1World.fakeSource(rows: { [into, out] })
        let (card, _) = try await card(w)
        #expect(card.split?.columns.map(\.title) == ["存进金库", "从金库取"])
    }

    /// 一个方向上混着几类（不筛资金类型）：出去的 ｜ 进来的；四个方向都有时四栏、两栏一排，底下说「几个方向」。
    @Test func mixedKindsUseThePlainWordsAndFourColumnsWrap() async throws {
        let w = try B1World()
        let spend = try row(w, .spend, .out), lent = try row(w, .lent, .out)
        let income = try row(w, .income, .in), refund = try row(w, .refund, .in)
        let into = try row(w, .vault, .toVault), out = try row(w, .vault, .fromVault)
        w.presenter.source = B1World.fakeSource(rows: { [spend, lent, income, refund, into, out] })
        let (card, value) = try await card(w)
        let split = try #require(card.split)
        #expect(split.columns.map(\.title) == ["出去的", "进来的", "存进金库", "从金库取"])
        #expect(split.columns.map(\.sub).prefix(2) == ["2 笔", "2 笔"])
        #expect(split.note == "几个方向各算各的，不相加也不相抵")
        #expect(value["by_dir"]?["GBP"]?["to_vault"] != nil)
    }

    /// 多币种：一栏的大数是这个方向排第一的币种（主币种在前，同 `by_dir`）。第五轮 R5A（稿图 188）：栏下那行只数大数那个币种的，
    /// 别的币种另起一行「另有 ¥… · 1 张」（改之前并成一句「2 笔 · 另有 ¥…」，读起来像 £… 是两笔）。
    @Test func otherCurrenciesGoUnderTheColumn() async throws {
        let w = try B1World()
        let gbp = try row(w, .spend, .out)
        let jpy = try #require(B1World.allReceipts(w.context).first { $0.currencyCode.uppercased() == "JPY" && AssistantDir.flow(of: $0) == .out },
                               "夹具要有日元出去的小票")
        let refund = try row(w, .refund, .in)
        w.presenter.source = B1World.fakeSource(rows: { [gbp, jpy, refund] })
        let (card, value) = try await card(w)
        let first = try #require(card.split?.columns.first)
        #expect(first.big == STMoney.compact(gbp.amount, "GBP"))
        let yen = try #require(value["by_dir"]?["JPY"]?["out"]?.doubleValue)
        #expect(first.sub == "1 张", "\(first.sub)")
        #expect(first.also == ["另有 \(STMoney.compact(yen, "JPY")) · 1 张"], "\(first.also)")
    }

    /// 只有一个方向：没有几栏，照旧大数 + 那一句（79 / 84）；有负数的照旧印口径小字。
    @Test func oneDirectionHasNoColumns() async throws {
        let w = try B1World()
        let refund = try row(w, .refund, .in)
        w.presenter.source = B1World.fakeSource(rows: { [refund] })
        let (card, value) = try await card(w)
        #expect(card.split == nil)
        #expect(card.big != nil)
        #expect(card.note == AssistantPresentCopy.searchBasisNote("zh-Hans"))
        #expect(value["by_dir"] == nil)
    }

    /// 放不下 3 行时少给行、`by_dir` 照旧带着（卡上分开印了，模型要拿到同一份）。
    @Test func longRowsGiveWayToByDir() async throws {
        let w = try B1World()
        let long = String(repeating: "很长的备注", count: 12)
        let spend = try row(w, .spend, .out), refund = try row(w, .refund, .in), income = try row(w, .income, .in)
        for t in [spend, refund, income] { t.note = long }
        try w.context.save()
        w.presenter.source = B1World.fakeSource(rows: { [spend, refund, income] })
        let (card, value) = try await card(w)
        #expect(card.split != nil)
        #expect(value["by_dir"] != nil, "\(value.rendered())")
        #expect(value.renderedCount <= AssistantToolName.showReceipts.maxResultChars)
        #expect((value["rows"]?.arrayValue ?? []).count < 3)
        #expect(value["more"]?.boolValue == true)
    }
}
