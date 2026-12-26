//
//  KeeperBankQueryTests.swift
//  financeTests · v7 掌柜（R2 修轮：问账接钱庄读口）
//
//  掌柜问钱庄：一句话 → 15 屏的答案卡（k + 大数 + 一句 + 几行小票 + 贴纸），数从 E3 的钱庄读口来。
//  数据：稿图数据集（MockupFixture，FIXTURE §5），时间钉 2026-11-24 09:41：
//  别人欠我 4 张 £286（阿明 24 · 小周 24 · 小李 200 · 公司 Uber 38）；我欠小王 £300（借 500 · 11.15 还 200）；
//  本月收回 Sam £24；进账 11 月 £3,404.20（工资 3,200 · 转账 200 · 利息 4.20）/ 10 月 £3,204；
//  金库 £2,150（日本机票 800 / 1,200 · 12.15 前 · 自动存 300；应急 1,350 / 3,000）；本月存 £600 · 取 £150，上月存 £300 · 取 £150。
//  「按每月 £267」= `VaultEngine.monthlyPace`（最近三个月净存 £800 ÷ 3，U8 43 屏同一个数）；「12.15 前想赶上再存 £400」= `catchUp`。
//  ⛔ 不调模型：掌柜用 `RulesOnlyKeeperModel`；钱庄问话连它都不该碰（`CountingKeeperModel` 数着）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

/// 数着掌柜调了模型那几跳几次（包着 1.0 的纯规则层，零模型）。钱庄问话一次都不该调。
@MainActor
final class CountingKeeperModel: KeeperModelPort {
    private let inner = RulesOnlyKeeperModel()
    var calls: [String] = []

    func route(_ text: String, names: [String], runtime: AssistantRouterRules.RuntimeNames) async -> AssistantRoute {
        calls.append("route")
        return await inner.route(text, names: names, runtime: runtime)
    }
    func sentence(_ text: String, manager: TransactionManager, homeCurrency: String) async throws -> LedgerSentenceDraft {
        calls.append("sentence")
        return try await inner.sentence(text, manager: manager, homeCurrency: homeCurrency)
    }
    func query(_ text: String, manager: TransactionManager, today: String) async throws -> LedgerQuery {
        calls.append("query")
        return try await inner.query(text, manager: manager, today: today)
    }
    func edit(_ text: String, manager: TransactionManager, today: String) async throws -> LedgerEditRequest {
        calls.append("edit")
        return try await inner.edit(text, manager: manager, today: today)
    }
    func capability(_ text: String, allKeys: [String], runtime: AssistantRouterRules.RuntimeNames) async -> String? {
        calls.append("capability")
        return await inner.capability(text, allKeys: allKeys, runtime: runtime)
    }
}

@Suite(.v7Serial)
@MainActor
struct KeeperBankQueryTests {

    typealias IDs = MockupFixture.IDs

    private func answer(_ out: KeeperOutcome) -> KeeperAnswer? {
        guard let a = out.answer else { Issue.record("不是答案：\(out.shape)"); return nil }
        return a
    }

    /// 一个数着模型调用的掌柜（其余同 `KeeperWorld.engine`）。
    private func countingEngine(_ w: KeeperWorld) -> (KeeperEngine, CountingKeeperModel) {
        let model = CountingKeeperModel()
        let lang = w.lang
        let engine = KeeperEngine(model: model, actions: w.spy, readiness: { true },
                                  clock: { MockupFixture.now }, lang: { lang })
        return (engine, model)
    }

    private func rows(_ w: KeeperWorld) -> [Transaction] {
        (try? w.context.fetch(FetchDescriptor<Transaction>())) ?? []
    }

    /// 答案块下面印的那几行（U6 `KeeperAnswerRows`，屏上印前三张）。
    private func cardRows(_ a: KeeperAnswer, _ w: KeeperWorld) -> [STReceiptRowModel] {
        KeeperAnswerRows.rows(ids: a.receiptIDs, limit: KeeperAnswerRows.shown, context: w.context, lang: w.lang)
    }

    /// 10 月的一张欠条（夹具里的欠条都在 11 月，K1 按时段末答要一张跨月的）：10.05 借给 `name` £100，10.12 还 £30，
    /// 11.03 还清 £70（结清那一刻在 11 月）。
    private func lendInOctober(_ w: KeeperWorld, to name: String) throws -> (iou: UUID, firstRepay: UUID) {
        let lentAt = MockupFixture.date(2026, 10, 5, 12, 0)
        let lent = try IOUEngine.addIOU(.owedToMe, who: name, amount: 100, date: lentAt, context: w.context, now: lentAt)
        let iou = try #require(lent.entityIDs.first)
        let part = try IOUEngine.settle(iou, amount: 30, context: w.context, now: MockupFixture.date(2026, 10, 12, 18, 0))
        try IOUEngine.settle(iou, amount: 70, context: w.context, now: MockupFixture.date(2026, 11, 3, 9, 0))
        return (iou, try #require(part.entityIDs.first))
    }

    /// 10 月垫的一张报销（Trainline £56，10.28 垫、11.05 全额到账）：10 月底那时候它还等着打款。
    private func claimInOctober(_ w: KeeperWorld) throws -> UUID {
        let paidAt = MockupFixture.date(2026, 10, 28, 8, 30)
        let tx = try TransactionManager(context: w.context).insertBankRow(
            .init(amount: 56, currency: "GBP", merchant: "Trainline", date: paidAt, category: "Travel",
                  note: L("出差", "work trip", w.lang), entryKind: .reimbursable), now: paidAt)
        try w.context.save()
        try IOUEngine.claimPaid(tx.id, received: nil, context: w.context, now: MockupFixture.date(2026, 11, 5, 10, 0))
        return tx.id
    }

    // MARK: - 欠条 · 点名

    @Test func mingOwesMeChinese() async throws {
        let w = try KeeperWorld()
        guard let a = answer(await w.say("阿明还欠我多少")) else { return }
        #expect(a.k == "IOU · 阿明")
        #expect(a.big == "£24.00")
        #expect(a.text == "阿明欠你 1 张欠条（AA），11.22 记的。")
        #expect(a.receiptIDs == [IDs.iouMing])
        #expect(a.chips == ["阿明还了我 24", "谁还欠我钱"])
    }

    /// 简报的例子：阿明两张 AA 欠条一共 £48（夹具里他只有 11.22 那一张，这里照 E3 的 `createAA` 再记一顿 AA）。
    @Test func mingWithTwoSplitsIsFortyEight() async throws {
        let w = try KeeperWorld()
        let made = try IOUEngine.createAA(from: AASplitInput(total: 48, currencyCode: "GBP", people: 2, names: ["阿明"],
                                                             shopName: "Food", merchant: "Wagamama",
                                                             date: MockupFixture.date(2026, 11, 23, 20, 0),
                                                             source: ReceiptSource.manual),
                                          context: w.context, now: MockupFixture.now)
        guard let a = answer(await w.say("阿明还欠我多少")) else { return }
        #expect(a.k == "IOU · 阿明")
        #expect(a.big == "£48.00")
        #expect(a.text == "阿明欠你 2 张欠条，都是 AA，最早一张 11.22。")
        #expect(a.receiptIDs == [made.debts[0].id, IDs.iouMing])
        #expect(a.chips.first == "阿明还了我 48")
    }

    @Test func mingOwesMeEnglish() async throws {
        let w = try KeeperWorld(lang: "en")
        guard let a = answer(await w.say("How much does Ming owe me?")) else { return }
        #expect(a.k == "IOU · MING")
        #expect(a.big == "£24.00")
        #expect(a.text == "Ming owes you: 1 IOU (split), logged 22 Nov.")
        #expect(a.chips == ["Ming paid me back 24", "Who owes me?"])
    }

    @Test func whatIOweWangChinese() async throws {
        let w = try KeeperWorld()
        guard let a = answer(await w.say("我欠小王多少")) else { return }
        #expect(a.k == "IOU · 小王")
        #expect(a.big == "£300.00")
        #expect(a.text == "你欠小王 1 张欠条（借入），11.02 记的。原来 £500.00，还了 £200.00。")
        // 下面印的小票：借的那张 + 11.15 还的那张（新 → 旧）。
        #expect(a.receiptIDs == [IDs.iouWangRepaid, IDs.iouWangBorrowed])
        #expect(a.chips == ["还了小王 300", "我欠谁"])
    }

    /// 问反了：「小王欠我多少」—— 其实是我欠小王，照实答那一边，句首先说一句。
    @Test func askedTheWrongWayRound() async throws {
        let w = try KeeperWorld()
        guard let a = answer(await w.say("小王欠我多少")) else { return }
        #expect(a.k == "IOU · 小王")
        #expect(a.big == "£300.00")
        #expect(a.text.hasPrefix("小王不欠你的。你欠小王 1 张欠条（借入）"))
    }

    /// 账上有这个人、欠条都结清了：⛔ 不是查无此人。
    @Test func samIsAllSquare() async throws {
        let zh = try KeeperWorld()
        guard let a = answer(await zh.say("Sam 还欠我多少")) else { return }
        #expect(a.k == "IOU · Sam")
        #expect(a.big == "£0.00")
        #expect(a.chips == ["谁还欠我钱"])
        #expect(a.text == "Sam 的欠条都结清了，11.23 还清的。")
        #expect(a.receiptIDs == [IDs.iouSamRepaid, IDs.iouSam])
        let en = try KeeperWorld(lang: "en")
        guard let b = answer(await en.say("Does Sam owe me anything?")) else { return }
        #expect(b.text == "All square with Sam: settled 23 Nov.")
    }

    // MARK: - 欠条 · 查无此人

    @Test func unknownPersonSaysSoChinese() async throws {
        let w = try KeeperWorld()
        let out = await w.say("老王还欠我多少")
        #expect(out.sayText == KeeperCopy.noIOU("老王", "zh-Hans"))
        #expect(out.sayText == "钱庄里没有跟老王的欠条。要记一张新的，说「借给老王 200」。")
    }

    @Test func unknownPersonSaysSoEnglish() async throws {
        let w = try KeeperWorld(lang: "en")
        let out = await w.say("How much does Bob owe me?")
        #expect(out.sayText == "No IOU with Bob in the Bank. To log a new one, say \"lent Bob 200\".")
    }

    // MARK: - 欠条 · 合计

    @Test func whoDoIOweChinese() async throws {
        let w = try KeeperWorld()
        guard let a = answer(await w.say("我欠谁")) else { return }
        #expect(a.k == "IOU · 我欠别人")
        #expect(a.big == "£300.00")
        #expect(a.text == "1 张欠条：小王 £300.00。本月还了 £200.00。")
        #expect(a.chips == ["还了小王 300", "谁还欠我钱"])
    }

    @Test func whoDoIOweEnglish() async throws {
        let w = try KeeperWorld(lang: "en")
        guard let a = answer(await w.say("Who do I owe?")) else { return }
        #expect(a.k == "IOU · I OWE")
        #expect(a.big == "£300.00")
        #expect(a.text == "1 IOU: Wang £300.00. Repaid £200.00 this month.")
    }

    /// 20 屏「别人欠我 · 4 张 £286」：按人并起来、多的在前；报销那一栏的「谁」是公司。
    @Test func whoOwesMeChinese() async throws {
        let w = try KeeperWorld()
        guard let a = answer(await w.say("谁还欠我钱")) else { return }
        #expect(a.k == "IOU · 别人欠我")
        #expect(a.big == "£286.00")
        #expect(a.text == "4 张欠条：小李 £200.00 · 公司 £38.00 · 阿明 £24.00 · 小周 £24.00。本月收回 £24.00。")
        #expect(a.receiptIDs == [IDs.iouMing, IDs.iouZhou, IDs.iouLi, IDs.claimUber])
        #expect(a.chips == ["我欠谁", "还有多少没报"])
    }

    @Test func whoOwesMeEnglish() async throws {
        let w = try KeeperWorld(lang: "en")
        guard let a = answer(await w.say("Who owes me?")) else { return }
        #expect(a.k == "IOU · OWED TO ME")
        #expect(a.big == "£286.00")
        #expect(a.text == "4 IOUs: Li £200.00 · Work £38.00 · Ming £24.00 · Zhou £24.00. Got back £24.00 this month.")
    }

    @Test func allIOUsAndThisMonthsFlow() async throws {
        let w = try KeeperWorld()
        guard let a = answer(await w.say("欠条")) else { return }
        #expect(a.k == "IOU · 欠条")
        #expect(a.big == "£286.00")
        #expect(a.text == "别人欠你 £286.00 · 4 张；你欠别人 £300.00 · 1 张。本月收回 £24.00 · 还了 £200.00。")
        guard let got = answer(await w.say("这个月收回多少")) else { return }
        #expect(got.k == "IOU · 收回 · 11 月到今天")
        #expect(got.big == "£24.00")
        #expect(got.text == "1 笔：Sam £24.00 · 11.23。")
        #expect(got.receiptIDs == [IDs.iouSamRepaid])
        #expect(got.chips == ["上个月呢"])
        guard let paid = answer(await w.say("这个月还了多少")) else { return }
        #expect(paid.k == "IOU · 还了 · 11 月到今天")
        #expect(paid.big == "£200.00")
        #expect(paid.text == "1 笔：小王 £200.00 · 11.15。")
    }

    /// ⛔ 不跨币种求和：阿明另有一张日元欠条，大数照旧是英镑那一张，日元另起一句。
    @Test func otherCurrenciesAreNeverAdded() async throws {
        let w = try KeeperWorld()
        try IOUEngine.addIOU(.owedToMe, who: "阿明", amount: 5000, currency: "JPY",
                             date: MockupFixture.date(2026, 11, 23, 12, 0), context: w.context, now: MockupFixture.now)
        guard let a = answer(await w.say("阿明还欠我多少")) else { return }
        #expect(a.big == "£24.00")
        #expect(a.text == "阿明欠你 1 张欠条（AA），11.22 记的。另有 ¥5,000，不和英镑相加。")
        guard let b = answer(await w.say("谁还欠我钱")) else { return }
        #expect(b.big == "£286.00")
        // W10 跟进：问「谁」时别的币种也点名（人名 + 那个币种的数），照旧不相加；点名问一个人（上面那句）照旧只给合计。
        #expect(b.text.hasSuffix("另有阿明 ¥5,000，不和英镑相加。"))
    }

    // MARK: - 报销

    @Test func claimsOutstandingChinese() async throws {
        let w = try KeeperWorld()
        guard let a = answer(await w.say("还有多少没报")) else { return }
        #expect(a.k == "CLAIM · 等打款")
        #expect(a.big == "£38.00")
        #expect(a.text == "1 张等公司打款：Uber £38.00，11.19 垫的。")
        #expect(a.receiptIDs == [IDs.claimUber])
        #expect(a.chips == ["谁还欠我钱"])
        // 20 屏报销那一栏写的是「公司」：问公司欠我多少 = 同一张。
        #expect(answer(await w.say("公司还欠我多少"))?.text == a.text)
    }

    @Test func claimsOutstandingEnglish() async throws {
        let w = try KeeperWorld(lang: "en")
        guard let a = answer(await w.say("Any claims outstanding?")) else { return }
        #expect(a.k == "CLAIMS · AWAITING PAYMENT")
        #expect(a.big == "£38.00")
        #expect(a.text == "1 claim waiting on Work: Uber £38.00, paid 19 Nov.")
    }

    // MARK: - 金库

    @Test func vaultTotalChinese() async throws {
        let w = try KeeperWorld()
        guard let a = answer(await w.say("金库有多少")) else { return }
        #expect(a.k == "VAULT · 金库")
        #expect(a.big == "£2,150.00")
        #expect(a.text == "2 个目标：日本机票 £800 / £1,200 · 还差 £400；应急 £1,350 / £3,000 · 还差 £1,650。本月存了 £600 · 取 £150。")
        // 下面印本月的存取（11.20 自动存 · 11.08 存 · 11.02 取）。
        let byID = Dictionary(uniqueKeysWithValues: rows(w).map { ($0.id, $0) })
        let shown = a.receiptIDs.compactMap { byID[$0] }
        #expect(shown.count == 3)
        #expect(shown.allSatisfy { $0.kind == .savingsDeposit })
        #expect(shown.map(\.amount) == [300, 300, -150])
        #expect(a.chips == ["日本机票还差多少", "上个月呢"])
    }

    @Test func vaultTotalEnglish() async throws {
        let w = try KeeperWorld(lang: "en")
        guard let a = answer(await w.say("How much is in the vault?")) else { return }
        #expect(a.k == "VAULT")
        #expect(a.big == "£2,150.00")
        #expect(a.text == "2 goals: Japan flights £800 / £1,200 · £400 to go; Emergency £1,350 / £3,000 · £1,650 to go. Saved £600 · took out £150 this month.")
    }

    /// 43 屏目标卡：日本机票 £800 / £1,200 · 还差 £400 · 按每月 £267 · 2 个月到 · 想赶上再存 £400。
    @Test func goalProgressBothLanguages() async throws {
        let w = try KeeperWorld()
        guard let a = answer(await w.say("日本机票还差多少")) else { return }
        #expect(a.k == "VAULT · 日本机票")
        #expect(a.big == "£400.00")
        #expect(a.text == "日本机票 £800 / £1,200 · 还差 £400，按每月 £267 · 2 个月到，12.15 前想赶上再存 £400。")
        #expect(a.receiptIDs.count == 5)
        #expect(a.chips == ["金库有多少"])
        let en = try KeeperWorld(lang: "en")
        guard let b = answer(await en.say("Japan flights: how much left?")) else { return }
        #expect(b.k == "VAULT · JAPAN FLIGHTS")
        #expect(b.big == "£400.00")
        #expect(b.text == "Japan flights £800 / £1,200 · £400 to go, at £267 a month · 2 months; add £400 to make it by 15 Dec.")
    }

    @Test func vaultFlowAndLastMonth() async throws {
        let w = try KeeperWorld()
        guard let a = answer(await w.say("这个月存了多少")) else { return }
        #expect(a.k == "VAULT · 11 月到今天")
        #expect(a.big == "£600.00")
        #expect(a.text == "3 张存取：存 £600.00 · 取 £150.00，净存 +\u{2060}£450.00。金库一共 £2,150.00。")
        #expect(a.chips == ["上个月呢"])
        guard let b = answer(await w.say("上个月呢")) else { return }
        #expect(b.k == "VAULT · 10 月")
        #expect(b.big == "£300.00")
        #expect(b.text == "2 张存取：存 £300.00 · 取 £150.00，净存 +\u{2060}£150.00。金库一共 £2,150.00。")
        #expect(b.chips == ["这个月呢"])
    }

    // MARK: - 进账

    @Test func incomeThisMonthThenLastChinese() async throws {
        let w = try KeeperWorld()
        guard let a = answer(await w.say("这个月进账多少")) else { return }
        #expect(a.k == "INCOME · 11 月到今天")
        #expect(a.big == "£3,404.20")
        #expect(a.text == "3 张：工资 £3,200.00 · 转账 £200.00 · 利息 £4.20。上月 £3,204.00。下次工资 12.20。")
        #expect(a.receiptIDs == [IDs.incomeSalaryNov, IDs.incomeTransferMum, IDs.incomeInterestNov])
        #expect(a.chips == ["上个月呢", "金库有多少"])
        guard let b = answer(await w.say("上个月呢")) else { return }
        #expect(b.k == "INCOME · 10 月")
        #expect(b.big == "£3,204.00")
        #expect(b.text == "2 张：工资 £3,200.00 · 利息 £4.00。")
    }

    @Test func incomeThisMonthEnglish() async throws {
        let w = try KeeperWorld(lang: "en")
        guard let a = answer(await w.say("How much income this month?")) else { return }
        #expect(a.k == "INCOME · NOV TO DATE")
        #expect(a.big == "£3,404.20")
        #expect(a.text == "3 entries: salary £3,200.00 · transfer £200.00 · interest £4.20. Last month £3,204.00. Next payday 20 Dec.")
        guard let b = answer(await w.say("And last month?")) else { return }
        #expect(b.big == "£3,204.00")
    }

    @Test func salaryOnlyAndNextPayday() async throws {
        let w = try KeeperWorld()
        guard let a = answer(await w.say("上个月工资多少")) else { return }
        #expect(a.k == "INCOME · 工资 · 10 月")
        #expect(a.big == "£3,200.00")
        #expect(a.text == "1 张：10.20 公司 £3,200.00。")
        #expect(a.receiptIDs == [IDs.incomeSalaryOct])
        guard let p = answer(await w.say("工资什么时候到")) else { return }
        #expect(p.k == "INCOME · 下次工资")
        #expect(p.big == "£3,200.00")
        #expect(p.text == "12.20 · 公司 · 每月 20 号自动进。上一笔 11.20 到的。")
        #expect(p.chips == ["这个月进账多少"])
        let en = try KeeperWorld(lang: "en")
        guard let q = answer(await en.say("When's payday?")) else { return }
        #expect(q.text == "20 Dec · Work · in automatically on the 20th. The last one came on 20 Nov.")
    }

    @Test func bankOverview() async throws {
        let w = try KeeperWorld()
        guard let a = answer(await w.say("钱庄怎么样")) else { return }
        #expect(a.k == "BANK · 钱庄")
        #expect(a.big == nil)
        #expect(a.text == "金库 £2,150.00 · 本月进账 £3,404.20 · 别人欠你 £286.00 · 你欠别人 £300.00。")
        #expect(a.chips == ["谁还欠我钱", "金库有多少", "这个月进账多少"])
    }

    // MARK: - 不走模型；花掉的问句仍走原来的路

    /// 钱庄问话一次都不碰模型那几跳（规则识别在进模型之前）；也不写库。
    @Test func bankQuestionsNeverReachTheModel() async throws {
        let w = try KeeperWorld()
        let (engine, model) = countingEngine(w)
        let before = rows(w).count
        for s in ["阿明还欠我多少", "老王还欠我多少", "我欠谁", "还有多少没报", "金库有多少", "日本机票还差多少",
                  "这个月进账多少", "上个月呢", "工资什么时候到", "钱庄怎么样"] {
            _ = await engine.handle(s, context: w.context)
        }
        #expect(model.calls.isEmpty)
        #expect(rows(w).count == before)
        let en = try KeeperWorld(lang: "en")
        let (enEngine, enModel) = countingEngine(en)
        for s in ["How much does Ming owe me?", "Who do I owe?", "Any claims outstanding?", "How much is in the vault?",
                  "How much income this month?"] {
            _ = await enEngine.handle(s, context: en.context)
        }
        #expect(enModel.calls.isEmpty)
    }

    /// 回归：「这个月吃饭花了多少」这类花掉问句照旧走 1.0 路由 → `LedgerQueryEngine`（模型那一跳照常调用）。
    @Test func spendingQuestionsStillGoTheOldWay() async throws {
        let w = try KeeperWorld()
        let (engine, model) = countingEngine(w)
        let out = await engine.handle("这个月吃饭花了多少", context: w.context)
        guard let a = answer(out) else { return }
        #expect(model.calls.contains("route"))
        #expect(model.calls.contains("query"))
        #expect(a.k == "FOOD · 11 月到今天")
        let food = rows(w).filter { $0.entryKind == nil && $0.category == "Food" && $0.currencyCode == "GBP"
            && $0.date >= MockupFixture.date(2026, 11, 1, 0, 0) && $0.date < MockupFixture.date(2026, 11, 25, 0, 0) }
        #expect(a.big == KeeperMoney.exact(KeeperFacts.sum(food, currency: "GBP"), "GBP"))

        let en = try KeeperWorld(lang: "en")
        let (enEngine, enModel) = countingEngine(en)
        guard let b = answer(await enEngine.handle("how much food this month", context: en.context)) else { return }
        #expect(enModel.calls.contains("query"))
        #expect(b.k == "FOOD · NOV TO DATE")
        #expect(b.big == a.big)
    }

    /// 回归：记一笔的句子（带金额、不是问句）照旧是草稿，⛔ 不被钱庄问话抢走。
    @Test func bankStatementsStillMakeDrafts() async throws {
        let w = try KeeperWorld()
        // 每句之间清掉会话（草稿卡挂着时下一句会先被当成改这张草稿 —— 那是 1.0 多轮的事，不是这里要验的）。
        func fresh(_ text: String) async -> KeeperOutcome {
            w.engine.reset()
            return await w.say(text)
        }
        #expect((await fresh("工资 3200")).draft?.entry == .income)
        #expect((await fresh("借给小李 200")).draft?.entry == .lent)
        #expect((await fresh("问小王借了 500")).draft?.entry == .borrowed)
        #expect((await fresh("还了 200")).draft?.entry == .repaid)
        #expect((await fresh("小李还了我 200")).draft?.entry == .gotBack)
        #expect((await fresh("Uber 38 公司报销")).draft?.stickers.contains(.claim) == true)
    }

    // MARK: - 贴纸点回去

    /// 答案下面的贴纸点一下 = 当作一句话发回掌柜：每一张都落到该落的地方。
    @Test func chipsRouteBack() async throws {
        let w = try KeeperWorld()
        _ = await w.say("谁还欠我钱")
        #expect(answer(await w.say("我欠谁"))?.k == "IOU · 我欠别人")
        #expect(answer(await w.say("还有多少没报"))?.k == "CLAIM · 等打款")
        #expect(answer(await w.say("金库有多少"))?.k == "VAULT · 金库")
        #expect(answer(await w.say("日本机票还差多少"))?.k == "VAULT · 日本机票")
        #expect(answer(await w.say("这个月进账多少"))?.k == "INCOME · 11 月到今天")
        // 动作贴纸 = 一张钱庄草稿（不落库，付款那一下才写）。
        let got = await w.say("阿明还了我 24")
        #expect(got.draft?.entry == .gotBack)
        #expect(got.draft?.merchant == "阿明")
        #expect(got.draft?.amount == 24)
        w.engine.reset()   // 草稿卡挂着时下一句先被当成改这张草稿（1.0 多轮），这里只验贴纸本身的落点
        let repay = await w.say("还了小王 300")
        #expect(repay.draft?.entry == .repaid)
        #expect(repay.draft?.merchant == "小王")
        #expect((repay.keeperLine ?? "").contains("两清了"))

        let en = try KeeperWorld(lang: "en")
        #expect(answer(await en.say("Who owes me?"))?.k == "IOU · OWED TO ME")
        #expect(answer(await en.say("Claims outstanding?"))?.k == "CLAIMS · AWAITING PAYMENT")
        #expect(answer(await en.say("Vault total?"))?.k == "VAULT")
        #expect(answer(await en.say("Income this month?"))?.k == "INCOME · NOV TO DATE")
        let back = await en.say("Ming paid me back 24")
        #expect(back.draft?.entry == .gotBack)
        #expect(back.draft?.merchant == "Ming")
    }

    /// 挂着「还给谁的？」时问一句「我欠谁」：先答名单（钱庄这一步排在「接上一句」之前，⛔ 不被当成名字吃掉），
    /// 挂起照旧留着，下一句报名字照样接得住。夹具里我只欠小王，这里另记一张欠老张的，让「还了 200」要问是谁。
    @Test func pendingRepayWhoSurvivesABankQuestion() async throws {
        let w = try KeeperWorld()
        try IOUEngine.addIOU(.iOwe, who: "老张", amount: 100, date: MockupFixture.date(2026, 11, 20, 12, 0),
                             context: w.context, now: MockupFixture.now)
        let asked = await w.say("还了 200")
        #expect(asked.followUpQuestion == KeeperCopy.repaidWho([], "zh-Hans").question)
        guard let a = answer(await w.say("我欠谁")) else { return }
        #expect(a.big == "£400.00")
        #expect(a.text == "2 张欠条：小王 £300.00 · 老张 £100.00。本月还了 £200.00。")
        let d = await w.say("小王")
        #expect(d.draft?.entry == .repaid)
        #expect(d.draft?.merchant == "小王")
        #expect(d.draft?.amount == 200)
    }

    /// 换人接着问：「谁还欠我钱」→「阿明呢」。钱庄答案之后的「上个月呢」接钱庄，⛔ 不接更早那一问。
    @Test func followUpsStayOnTheBank() async throws {
        let w = try KeeperWorld()
        _ = await w.say("谁还欠我钱")
        #expect(answer(await w.say("阿明呢"))?.k == "IOU · 阿明")
        _ = await w.say("这个月咖啡多少")
        _ = await w.say("这个月进账多少")
        #expect(answer(await w.say("上个月呢"))?.k == "INCOME · 10 月")
    }

    // MARK: - 掌柜说的每一句都干净

    @Test func everyBankAnswerIsClean() async throws {
        for lang in ["zh-Hans", "en"] {
            let w = try KeeperWorld(lang: lang)
            let sentences = lang == "en"
                ? ["How much does Ming owe me?", "How much does Bob owe me?", "Who owes me?", "Who do I owe?", "IOUs",
                   "Any claims outstanding?", "How much is in the vault?", "Japan flights: how much left?",
                   "How much income this month?", "When's payday?", "What's in the bank?"]
                : ["阿明还欠我多少", "老王还欠我多少", "Sam 还欠我多少", "谁还欠我钱", "我欠谁", "欠条", "这个月收回多少",
                   "还有多少没报", "金库有多少", "日本机票还差多少", "这个月存了多少", "这个月进账多少", "上个月工资多少",
                   "工资什么时候到", "钱庄怎么样"]
            for s in sentences {
                let out = await w.say(s)
                var texts: [String] = []
                switch out {
                case .answer(let a): texts = [a.k, a.text] + a.chips
                case .say(let t): texts = [t]
                default: Issue.record("「\(s)」→ \(out.shape)")
                }
                for t in texts where KeeperWords.containsForbidden(t) { Issue.record("「\(s)」→ 禁词：\(t)") }
                for t in texts where t.contains("%") { Issue.record("「\(s)」→ 百分比：\(t)") }
            }
        }
    }

    // MARK: - K1 ①：答案卡下面的钱庄行照钱庄页同一套规矩（U8 `BankCopy` / `BankModels` 的判断）

    @Test func answerCardRowsFollowTheBankPageChinese() async throws {
        let w = try KeeperWorld()
        // 43 屏：存 = 绿「+」，取 = 黑字「−150.00」（稿图 43 `amt: '−150.00', kind: 'out'`），名字「存 · / 取 ·」，自动存标「自动」。
        guard let vault = answer(await w.say("金库有多少")) else { return }
        let v = cardRows(vault, w)
        #expect(v.map(\.n) == ["存 · 日本机票", "存 · 日本机票", "取 · 应急"])
        #expect(v.map(\.s) == ["发工资后 · 每月 £300", "「省下的外卖钱」", "「修车」· 取出来就回到街上花"])
        #expect(v.map(\.amount) == ["300.00", "300.00", "−150.00"])
        #expect(v.map(\.kind) == [.income, .income, .out])
        #expect(v.map(\.tag) == ["自动", nil, nil])
        // 20 屏：借入那张（小王 −£500）和我还出去的那张都是黑字、不带号，标「借入」（R2 时印成绿色「+500.00」）。
        guard let wang = answer(await w.say("我欠小王多少")) else { return }
        let r = cardRows(wang, w)
        #expect(r.map(\.tm) == ["11.15", "11.02"])
        #expect(r.map(\.n) == ["小王", "小王"])
        // 还款那一行说清是还款，不然读着像借了两回；第四轮 W12 跟进（稿图 174）：欠条还没还清就接上还剩多少、名字后面一颗「我欠」。
        #expect(r.map(\.s) == ["还了 £200 · 还剩 £300", nil])
        #expect(r.map(\.dir) == [.iOwe, nil])
        #expect(r.map(\.amount) == ["200.00", "500.00"])
        #expect(r.map(\.kind) == [.normal, .normal])
        #expect(r.map(\.tag) == ["借入", "借入"])
        // 收回来的（Sam 还我）= 20 屏「收回来的」那一行：绿「+」，标它挂的那张欠条的种类（AA）。
        guard let back = answer(await w.say("这个月收回多少")) else { return }
        let b = cardRows(back, w)
        #expect(b.map(\.n) == ["Sam"])
        #expect(b.map(\.s) == ["Nando's 晚饭 · 转账收到了"])   // = 20 屏「收回来的」那一行（`BankCopy.receivedRowSub`）
        #expect(b.map(\.kind) == [.income])
        #expect(b.map(\.tag) == ["AA"])
        // 欠我的 AA、报销：黑字，标「AA」「报销」。
        guard let ming = answer(await w.say("阿明还欠我多少")) else { return }
        #expect(cardRows(ming, w).map(\.tag) == ["AA"])
        #expect(cardRows(ming, w).map(\.kind) == [.normal])
        guard let claim = answer(await w.say("还有多少没报")) else { return }
        #expect(cardRows(claim, w).map(\.tag) == ["报销"])
        #expect(cardRows(claim, w).map(\.kind) == [.normal])
        // 42 屏：进账绿「+」；自动进的工资标「自动」、小字「公司 · 每月 20 号」；转账「转账 · 妈妈」「「生日快乐」」。
        guard let income = answer(await w.say("这个月进账多少")) else { return }
        let i = cardRows(income, w)
        #expect(i.map(\.n) == ["工资", "转账 · 妈妈", "利息"])
        #expect(i.map(\.s) == ["公司 · 每月 20 号", "「生日快乐」", "Monzo · 活期"])
        #expect(i.map(\.amount) == ["3,200.00", "200.00", "4.20"])
        #expect(i.map(\.kind) == [.income, .income, .income])
        #expect(i.map(\.tag) == ["自动", nil, nil])
    }

    @Test func answerCardRowsFollowTheBankPageEnglish() async throws {
        let w = try KeeperWorld(lang: "en")
        guard let vault = answer(await w.say("How much is in the vault?")) else { return }
        let v = cardRows(vault, w)
        #expect(v.map(\.n) == ["Save · Japan flights", "Save · Japan flights", "Take out · Emergency"])
        #expect(v.map(\.amount) == ["300.00", "300.00", "−150.00"])
        #expect(v.map(\.kind) == [.income, .income, .out])
        #expect(v.map(\.tag) == ["AUTO", nil, nil])
        guard let owe = answer(await w.say("Who do I owe?")) else { return }
        let o = cardRows(owe, w)
        #expect(o.map(\.n) == ["Wang", "Wang"])
        #expect(o.map(\.s) == ["repaid £200 · £300 left", nil])      // 第四轮 W12 跟进（稿图 174）
        #expect(o.map(\.dir) == [.iOwe, nil])
        #expect(o.map(\.amount) == ["200.00", "500.00"])
        #expect(o.map(\.kind) == [.normal, .normal])
        #expect(o.map(\.tag) == ["BORROWED", "BORROWED"])
        guard let back = answer(await w.say("How much did I get back this month?")) else { return }
        #expect(cardRows(back, w).map(\.kind) == [.income])
        #expect(cardRows(back, w).map(\.tag) == ["AA"])
        #expect(cardRows(back, w).map(\.s) == ["Nando's dinner · transfer received"])
        guard let claim = answer(await w.say("Any claims outstanding?")) else { return }
        #expect(cardRows(claim, w).map(\.tag) == ["CLAIM"])
        guard let income = answer(await w.say("How much income this month?")) else { return }
        let i = cardRows(income, w)
        #expect(i.map(\.n) == ["Salary", "Transfer · Mum", "Interest"])
        #expect(i.map(\.kind) == [.income, .income, .income])
        #expect(i.map(\.tag) == ["AUTO", nil, nil])
    }

    // MARK: - K1 ②：按时间问 —— 欠条 / 报销按那个时段末的状态答，金库 / 进账认点名的月份

    @Test func lastMonthIOUIsTheStateAtMonthEndChinese() async throws {
        let w = try KeeperWorld()
        // 夹具里阿明只有 11.22 那一张 AA：10 月底那时候还没有跟他的欠条。
        guard let none = answer(await w.say("上个月阿明欠我多少")) else { return }
        #expect(none.k == "IOU · 阿明 · 10 月")
        #expect(none.big == "£0.00")
        #expect(none.text == "到 10.31，还没有跟阿明的欠条；第一张是 11.22 记的。")
        #expect(none.receiptIDs.isEmpty)
        #expect(none.chips == ["这个月呢", "谁还欠我钱"])

        // 另记 10 月的一张：10.05 借给阿明 £100，10.12 还 £30，11.03 还清 £70 ⇒ 10 月底还欠 £70。
        let ids = try lendInOctober(w, to: "阿明")
        guard let a = answer(await w.say("上个月阿明欠我多少")) else { return }
        #expect(a.k == "IOU · 阿明 · 10 月")
        #expect(a.big == "£70.00")
        #expect(a.text == "到 10.31，阿明欠你 1 张欠条（借出），10.05 记的。原来 £100.00，还了 £30.00。")
        #expect(a.receiptIDs == [ids.firstRepay, ids.iou])
        #expect(a.chips == ["这个月呢", "谁还欠我钱"])
        // 那时候的两张小票：还的 £30 绿「+」、借出的 £100 黑字，都标「借出」。
        let rows = cardRows(a, w)
        #expect(rows.map(\.amount) == ["30.00", "100.00"])
        #expect(rows.map(\.s) == ["阿明 · 收到了", nil])
        #expect(rows.map(\.kind) == [.income, .normal])
        #expect(rows.map(\.tag) == ["借出", "借出"])

        // 「这个月呢」= 现在：10 月那张 11.03 还清了，只剩 11.22 的 AA；再「上个月呢」又回到 10 月底。
        guard let now = answer(await w.say("这个月呢")) else { return }
        #expect(now.k == "IOU · 阿明")
        #expect(now.big == "£24.00")
        #expect(now.text == "阿明欠你 1 张欠条（AA），11.22 记的。")
        #expect(answer(await w.say("上个月呢"))?.big == "£70.00")

        // 合计也按 10 月底：只有这一张；收回的是 10 月里还的那 £30。
        guard let t = answer(await w.say("上个月谁欠我钱")) else { return }
        #expect(t.k == "IOU · 别人欠我 · 10 月")
        #expect(t.big == "£70.00")
        #expect(t.text == "到 10.31，1 张欠条：阿明 £70.00。这段时间收回 £30.00。")
        #expect(t.chips == ["这个月呢", "我欠谁"])
    }

    @Test func lastMonthIOUIsTheStateAtMonthEndEnglish() async throws {
        let w = try KeeperWorld(lang: "en")
        guard let none = answer(await w.say("How much did Ming owe me last month?")) else { return }
        #expect(none.text == "As of 31 Oct, no IOU with Ming yet; the first was logged 22 Nov.")
        _ = try lendInOctober(w, to: "Ming")
        guard let a = answer(await w.say("How much did Ming owe me last month?")) else { return }
        #expect(a.k == "IOU · MING · OCT")
        #expect(a.big == "£70.00")
        #expect(a.text == "As of 31 Oct, Ming owed you: 1 IOU (lent), logged 5 Oct. Originally £100.00, £30.00 paid back.")
        #expect(a.chips == ["And this month?", "Who owes me?"])
        guard let t = answer(await w.say("Who owed me at the end of last month?")) else { return }
        #expect(t.k == "IOU · OWED TO ME · OCT")
        #expect(t.big == "£70.00")
        #expect(t.text == "As of 31 Oct, 1 IOU: Ming £70.00. Got back £30.00 in that stretch.")
        guard let now = answer(await w.say("And this month?")) else { return }
        #expect(now.k == "IOU · OWED TO ME")
        #expect(now.big == "£286.00")
    }

    @Test func lastMonthClaimsChinese() async throws {
        let w = try KeeperWorld()
        // 夹具里的报销是 11.19 那张 Uber：10 月底那时候没有等打款的。
        guard let none = answer(await w.say("上个月还有多少没报")) else { return }
        #expect(none.k == "CLAIM · 等打款 · 10 月")
        #expect(none.big == "£0.00")
        #expect(none.text == "到 10.31，没有等打款的报销。")
        #expect(none.chips == ["这个月呢", "谁还欠我钱"])

        let trainline = try claimInOctober(w)
        guard let a = answer(await w.say("上个月还有多少没报")) else { return }
        #expect(a.big == "£56.00")
        #expect(a.text == "到 10.31，1 张等公司打款：Trainline £56.00，10.28 垫的。")
        #expect(a.receiptIDs == [trainline])
        #expect(cardRows(a, w).map(\.tag) == ["报销"])
        // 「这个月呢」= 现在：Trainline 11.05 到账了，只剩 Uber；本月到账那一句是 Trainline 的 £56。
        guard let now = answer(await w.say("这个月呢")) else { return }
        #expect(now.k == "CLAIM · 等打款")
        #expect(now.text == "1 张等公司打款：Uber £38.00，11.19 垫的。本月到账 £56.00。")
    }

    @Test func lastMonthClaimsEnglish() async throws {
        let w = try KeeperWorld(lang: "en")
        guard let none = answer(await w.say("Which claims were outstanding last month?")) else { return }
        #expect(none.k == "CLAIMS · AWAITING PAYMENT · OCT")
        #expect(none.text == "As of 31 Oct, no claims were waiting to be paid.")
        _ = try claimInOctober(w)
        guard let a = answer(await w.say("Which claims were outstanding last month?")) else { return }
        #expect(a.big == "£56.00")
        #expect(a.text == "As of 31 Oct, 1 claim waiting on Work: Trainline £56.00, paid 28 Oct.")
    }

    /// 「10 月金库存了多少」= 10 月的存取（43 屏「上月存 £300 · 取 £150」那一段）；不挨着这个月的月份照自然月。
    @Test func namedMonthVaultFlowBothLanguages() async throws {
        let w = try KeeperWorld()
        guard let oct = answer(await w.say("10 月金库存了多少")) else { return }
        #expect(oct.k == "VAULT · 10 月")
        #expect(oct.big == "£300.00")
        #expect(oct.text == "2 张存取：存 £300.00 · 取 £150.00，净存 +\u{2060}£150.00。金库一共 £2,150.00。")
        #expect(oct.chips == ["这个月呢"])
        // 9 月：9.20 应急 +500、9.30 日本机票 +50；八月：8.20 应急 +1,000（FIXTURE §5）。
        guard let sep = answer(await w.say("9 月金库存了多少")) else { return }
        #expect(sep.k == "VAULT · 9 月")
        #expect(sep.big == "£550.00")
        #expect(sep.text == "2 张存取：存 £550.00 · 取 £0.00，净存 +\u{2060}£550.00。金库一共 £2,150.00。")
        guard let aug = answer(await w.say("八月金库存了多少")) else { return }
        #expect(aug.k == "VAULT · 8 月")
        #expect(aug.big == "£1,000.00")
        // 接着问只点一个月。
        #expect(answer(await w.say("10 月呢"))?.big == "£300.00")

        let en = try KeeperWorld(lang: "en")
        guard let e = answer(await en.say("How much went into the vault in October?")) else { return }
        #expect(e.k == "VAULT · OCT")
        #expect(e.big == "£300.00")
        #expect(e.text == "2 entries: saved £300.00 · took out £150.00, net +\u{2060}£150.00. Vault total £2,150.00.")
        #expect(e.chips == ["And this month?"])
    }

    // MARK: - K1 ③：钱庄答句的开头加粗（U6 `KeeperFormat.answerBold`）

    @Test func bankAnswersBoldTheirLeadChinese() async throws {
        let w = try KeeperWorld()
        let cases: [(say: String, bold: [String])] = [
            ("阿明还欠我多少", ["阿明欠你 1 张欠条"]),
            ("我欠小王多少", ["你欠小王 1 张欠条"]),
            ("小王欠我多少", ["你欠小王 1 张欠条"]),
            ("Sam 还欠我多少", ["Sam 的欠条都结清了"]),
            ("谁还欠我钱", ["4 张欠条"]),
            ("我欠谁", ["1 张欠条"]),
            ("欠条", ["别人欠你 £286.00 · 4 张"]),
            ("这个月收回多少", ["1 笔"]),
            ("还有多少没报", ["1 张等公司打款"]),
            ("金库有多少", ["2 个目标"]),
            ("日本机票还差多少", ["日本机票 £800 / £1,200"]),
            ("这个月存了多少", ["3 张存取"]),
            ("这个月进账多少", ["3 张"]),
            ("工资什么时候到", ["12.20"]),
            ("钱庄怎么样", ["金库 £2,150.00"]),
            ("上个月阿明欠我多少", []),   // 那时候还没有欠条：空的不加粗
        ]
        for c in cases {
            guard let a = answer(await w.say(c.say)) else { continue }
            let bold = KeeperFormat.answerBold(a.text)
            if bold != c.bold { Issue.record("「\(c.say)」→「\(a.text)」加粗了 \(bold)，应为 \(c.bold)") }
        }
        // 按时段末答：句首「到 10.31，」不加粗，加粗后面那一截。
        _ = try lendInOctober(w, to: "阿明")
        guard let a = answer(await w.say("上个月阿明欠我多少")) else { return }
        #expect(KeeperFormat.answerBold(a.text) == ["阿明欠你 1 张欠条"])
        // 问反了 + 按时段末（模板直接拼）：「到 10.31，你不欠阿明的。」跳过，加粗后面那一截。
        let wrongWay = KeeperBankCopy.personText(name: "阿明", side: .owedToMe, kinds: [.lent],
                                                 oldest: MockupFixture.date(2026, 10, 5, 12, 0), original: 100, repaid: 30,
                                                 otherSide: nil, notThatWay: true, code: "GBP",
                                                 asOf: MockupFixture.date(2026, 10, 31, 23, 59), "zh-Hans")
        #expect(wrongWay == "到 10.31，你不欠阿明的。阿明欠你 1 张欠条（借出），10.05 记的。原来 £100.00，还了 £30.00。")
        #expect(KeeperFormat.answerBold(wrongWay) == ["阿明欠你 1 张欠条"])
    }

    @Test func bankAnswersBoldTheirLeadEnglish() async throws {
        let w = try KeeperWorld(lang: "en")
        let cases: [(say: String, bold: [String])] = [
            ("How much does Ming owe me?", ["Ming owes you: 1 IOU"]),
            ("How much do I owe Wang?", ["You owe Wang: 1 IOU"]),
            ("Does Sam owe me anything?", ["All square with Sam"]),
            ("Who owes me?", ["4 IOUs"]),
            ("Who do I owe?", ["1 IOU"]),
            ("IOUs", ["Owed to you £286.00 · 4 IOUs"]),
            ("How much did I get back this month?", ["1 payment"]),
            ("Any claims outstanding?", ["1 claim waiting on Work"]),
            ("How much is in the vault?", ["2 goals"]),
            ("Japan flights: how much left?", ["Japan flights £800 / £1,200"]),
            ("How much income this month?", ["3 entries"]),
            ("When's payday?", ["20 Dec"]),
            ("What's in the bank?", ["Vault £2,150.00"]),
        ]
        for c in cases {
            guard let a = answer(await w.say(c.say)) else { continue }
            let bold = KeeperFormat.answerBold(a.text)
            if bold != c.bold { Issue.record("\"\(c.say)\" → \"\(a.text)\" bolded \(bold), want \(c.bold)") }
        }
        _ = try lendInOctober(w, to: "Ming")
        guard let a = answer(await w.say("How much did Ming owe me last month?")) else { return }
        #expect(KeeperFormat.answerBold(a.text) == ["Ming owed you: 1 IOU"])
        // 问反了 + 按时段末：句首小写的「you didn't owe Ming.」跳过。
        let wrongWay = KeeperBankCopy.personText(name: "Ming", side: .owedToMe, kinds: [.lent],
                                                 oldest: MockupFixture.date(2026, 10, 5, 12, 0), original: 100, repaid: 30,
                                                 otherSide: nil, notThatWay: true, code: "GBP",
                                                 asOf: MockupFixture.date(2026, 10, 31, 23, 59), "en")
        #expect(wrongWay == "As of 31 Oct, you didn't owe Ming. Ming owed you: 1 IOU (lent), logged 5 Oct. Originally £100.00, £30.00 paid back.")
        #expect(KeeperFormat.answerBold(wrongWay) == ["Ming owed you: 1 IOU"])
    }

    // MARK: - K1 ④：E3 的正式读口（原来掌柜自己扩展的 `BankEngines+Keeper.swift` 搬进引擎本体）

    @Test func bankEngineReadsMatchTheFixture() throws {
        for lang in ["zh-Hans", "en"] {
            let w = try KeeperWorld(lang: lang)
            let ctx = w.context
            // 全部欠条（含结清的）：小王 · Uber 报销 · 小李 · 阿明 · 小周 · Sam = 6 张；Sam 那张结清了（11.23 18:05）、金额 0。
            let all = IOUEngine.allRows(context: ctx)
            #expect(all.count == 6)
            let sam = try #require(all.first { $0.id == IDs.iouSam })
            #expect(sam.amount == 0)
            #expect(sam.settledAt == MockupFixture.date(2026, 11, 23, 18, 5))
            // 11.23 零点那一刻的账：Sam 还没还（18:05 才还），那时候还欠 £24、没有挂着的还款。
            let then = try #require(IOUEngine.allRows(asOf: MockupFixture.date(2026, 11, 23, 0, 0), context: ctx)
                .first { $0.id == IDs.iouSam })
            #expect(then.settledAt == nil)
            #expect(then.amount == 24)
            #expect(then.repayments.isEmpty)
            // 欠条上的人（⛔ 不含报销那一栏的公司）。
            let people = lang == "en" ? ["Wang", "Li", "Ming", "Zhou", "Sam"] : ["小王", "小李", "阿明", "小周", "Sam"]
            #expect(Set(IOUEngine.people(context: ctx)) == Set(people))
            // 本月收回 / 还出（20 屏黑块「本月收回 £24 · 还了 £200」）。
            let nov = MockupFixture.date(2026, 11, 1, 0, 0)..<MockupFixture.date(2026, 12, 1, 0, 0)
            #expect(IOUEngine.repayments(moneyIn: true, in: nov, context: ctx).map(\.id) == [IDs.iouSamRepaid])
            #expect(IOUEngine.repayments(moneyIn: false, in: nov, context: ctx).map(\.id) == [IDs.iouWangRepaid])
            // 一笔还款那一行：Sam 还的挂在 AA 那张上，我还小王的挂在借入那张上；欠条本身不是还款。
            #expect(IOUEngine.repayment(IDs.iouSamRepaid, context: ctx)?.kind == .split)
            #expect(IOUEngine.repayment(IDs.iouWangRepaid, context: ctx)?.kind == .borrowed)
            #expect(IOUEngine.repayment(IDs.iouWangRepaid, context: ctx)?.amount == 200)
            #expect(IOUEngine.repayment(IDs.iouMing, context: ctx) == nil)
            // 进账合计 = 42 屏本月 £3,404.20；任意时段的存取 = 43 屏「上月存 £300 · 取 £150」。
            let income = IncomeEngine.rows(currency: "GBP", in: nov, context: ctx)
            #expect(w.cents(IncomeEngine.total(income, currency: "GBP")) == 340420)
            let flow = VaultEngine.flow(currency: "GBP", in: MockupFixture.date(2026, 10, 1, 0, 0)..<nov.lowerBound, context: ctx)
            #expect(w.cents(flow.saved) == 30000)
            #expect(w.cents(flow.withdrawn) == 15000)
            #expect(flow.rows.count == 2)
        }
    }
}
