//
//  AIW12AnswerAndDraftTests.swift
//  financeTests · v7 AI 接口批 · 第四轮 W12：174 那两样（RULINGS H4-97；稿图 174-chat-both-ways；UI-SPEC §3.23「一张建议稿（174）」）
//
//  先红后绿：这一份只用改之前就有的接口，在没改的代码上编得过、跑得出红（红测那一趟见 docs/v7/ai/W12-NOTES.md）。
//  要新接口才写得出的（卡上几栏各是什么字、几个方向、几个币种）在 `AIW12SplitColumnsTests.swift`。
//  世界：B1（`show_receipts` 的真出口；`source = .live` 时走真查询）与 C1（草稿卡、预览存储）；稿图数据集（2026-11-24 周二 09:41）：
//  本期 11 月有「我还小王 £200」「Sam 还我 £24」两笔还款；金库「日本机票」每次发工资自动存 £300、还差 £400（只有它设了自动存）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIW12AnswerAndDraftTests {

    // MARK: - ① 答案卡里钱两个方向都有时

    /// 「这个月的还款」：改之前黑块印的是相减出来的 £176.00，外加「搜索口径：…退款会抵减」的小字；H4-97：两个方向分开印，
    /// 不印带符号相加的那个数，也不印那行口径小字。返回里的 `by_dir` 照旧（两栏的数从它来）。
    @Test func repaymentsCardNoLongerPrintsTheNet() async throws {
        let w = try B1World()
        w.presenter.source = .live
        let value = try #require(await w.call(.showReceipts, ["kinds": ["repayment"], "period": "this_period"]).b1OK)
        #expect(value["by_dir"]?["GBP"]?["out"]?.doubleValue == 200, "\(value.rendered())")
        #expect(value["by_dir"]?["GBP"]?["in"]?.doubleValue == 24, "\(value.rendered())")
        guard case .answer(let card)? = w.blocks.first else { Issue.record("不是答案卡"); return }
        #expect(card.big == nil, "不该再印相减出来的数：\(card.big ?? "nil")")
        #expect(card.note == nil, "分开印的卡上不出原来那行口径小字：\(card.note ?? "nil")")
    }

    /// 卡上分开印了两个方向，返回里就一定带着 `by_dir`（模型照它说，话才和卡对得上）。改之前：带着它放不下 3 行时宁可不带
    /// （B1 夹具「这个月」那一次），卡上要是分开印、模型却只拿到净额。
    @Test func theReplyKeepsByDirWheneverTheCardSplits() async throws {
        let w = try B1World()
        let value = try #require(await w.call(.showReceipts, ["period": "this_month"]).b1OK)
        #expect(value["by_dir"] != nil, "\(value.rendered())")
        #expect(value.renderedCount <= AssistantToolName.showReceipts.maxResultChars)
        #expect((value["rows"]?.arrayValue ?? []).isEmpty == false)
        guard case .answer(let card)? = w.blocks.first else { Issue.record("不是答案卡"); return }
        #expect(card.big == nil)
    }

    /// 正常用法照过：只有一个方向（只看花销）的卡照旧 —— 大数、那一句（79 / 84 的样子）。
    @Test func oneDirectionCardIsUnchanged() async throws {
        let w = try B1World()
        w.presenter.source = .live
        let value = try #require(await w.call(.showReceipts, ["kinds": ["spend"], "period": "this_period"]).b1OK)
        #expect(value["by_dir"] == nil)
        guard case .answer(let card)? = w.blocks.first else { Issue.record("不是答案卡"); return }
        let total = try #require(value["totals"]?.arrayValue?.first?["total"]?.doubleValue)
        #expect(card.big == STMoney.exact(total, "GBP"))
        #expect(card.text.text.contains("张"))
    }

    // MARK: - ② 工资的草稿卡印自动存

    static func income(_ amount: Double = 3200, currency: String = "GBP", source: IncomeSource = .salary) -> ReceiptDraft {
        ReceiptDraft(amount: amount, currencyCode: currency, date: MockupFixture.date(2026, 11, 24, 15, 5),
                     source: ReceiptSource.keeper, entry: .income, incomeSource: source)
    }

    static func lines(_ w: AIC1World, _ draft: ReceiptDraft) -> [KeeperDraftCardFace.Line] {
        KeeperDraftCardCopy.face(model: KeeperDraftCardModel(previewID: "p_w12", draft: draft, utterance: "工资 3200"),
                                 context: w.context, now: w.clock.now, lang: w.lang).lines
    }

    /// 稿图 174：「工资 3200」的草稿卡多一行「发工资后｜自动存 £300 → 日本机票」（按「记上」之前就看得见这一下还会动金库）。
    @Test func salaryDraftShowsTheAutoSave() throws {
        let w = try AIC1World()
        let lines = Self.lines(w, Self.income())
        let line = lines.first { $0.label == "发工资后" }
        #expect(line?.value == "自动存 £300 → 日本机票", "\(lines.map { "\($0.label)｜\($0.value)" })")
    }

    /// 英文稿（i18n-en-8.js）：After payday ｜ auto-save £300 → Japan flights。
    @Test func englishSalaryDraftShowsTheAutoSave() throws {
        let w = try AIC1World(lang: "en")
        let lines = Self.lines(w, Self.income())
        let line = lines.first { $0.label == "After payday" }
        #expect(line?.value == "auto-save £300 → Japan flights", "\(lines.map { "\($0.label)｜\($0.value)" })")
    }

    /// 稿图 174 的进账草稿：「来源 工资」「时间 今天 15:05」分两行，再一行发工资后（原来来源和时间并成一行「工资 · 今天 15:05」）。
    @Test func incomeDraftPutsSourceAndTimeOnTwoLines() throws {
        let w = try AIC1World()
        let lines = Self.lines(w, Self.income())
        #expect(lines.map(\.label) == ["来源", "时间", "发工资后"])
        #expect(lines.first?.value == "工资")
        #expect(lines.dropFirst().first?.value == "今天 15:05")
    }

    /// 照引擎实际会做的（`IncomeEngine.applyPayday`）：还差的比自动存少就只存还差的、存满为止；几个目标都设了自动存就都列，顺序同引擎。
    @Test func theLineFollowsWhatTheEngineWillDo() throws {
        let w = try AIC1World()
        let japan = try #require(VaultEngine.goal(id: MockupFixture.IDs.goalJapan, context: w.context))
        japan.target = VaultEngine.have(japan, context: w.context) + 120          // 还差 £120 < 自动存 £300
        try VaultEngine.addGoal(name: "W12 新电脑", target: 800, currency: "GBP", autoSaveAmount: 50, context: w.context, now: w.clock.now)
        try w.context.save()
        let line = Self.lines(w, Self.income()).first { $0.label == "发工资后" }
        #expect(line?.value == "自动存 £120 → 日本机票、£50 → W12 新电脑", "\(line?.value ?? "nil")")
    }

    /// 正常用法照过：不会自动存就没有这一行 —— 不是工资（转账）、别的币种的工资（没有欧元的目标）、花销的草稿。
    @Test func noLineWhenNothingWillBeSaved() throws {
        let w = try AIC1World()
        for draft in [Self.income(source: .transfer), Self.income(currency: "EUR"),
                      ReceiptDraft(merchant: "Pret", amount: 8, currencyCode: "GBP", date: w.clock.now)] {
            #expect(Self.lines(w, draft).contains { $0.label == "发工资后" } == false, "\(draft.entry) \(draft.currencyCode)")
        }
    }

    /// 卡上那一行和记上之后真存的是同一份：经 `propose_receipt` 摆出草稿卡，按「记上」，返回里的 `auto_saved` 与卡上那一行对得上。
    @Test func theLineMatchesWhatIsSavedOnceLogged() async throws {
        let saved = StreetSettings.lastPaydayAt
        defer { StreetSettings.lastPaydayAt = saved }
        let w = try AIC1World()
        let (task, turn) = await w.start(ProposeReceiptTool(), ["entry": "income", "income_source": "salary", "amount": 3200],
                                         said: "工资 3200")
        let card = try #require(AIC1World.draftCard(turn))
        let face = KeeperDraftCardCopy.face(model: card, context: w.context, now: w.clock.now, lang: w.lang)
        let line = face.lines.first { $0.label == "发工资后" }
        #expect(line?.value == "自动存 £300 → 日本机票", "\(face.lines.map { "\($0.label)｜\($0.value)" })")
        w.previews.approve(card.previewID)
        let json = try #require(await task.value.value)
        let auto = json["auto_saved"]?.arrayValue ?? []
        #expect(auto.compactMap { $0["amount"]?.doubleValue } == [300])
        #expect(auto.compactMap { $0["goal"]?.stringValue } == ["日本机票"])
    }
}
