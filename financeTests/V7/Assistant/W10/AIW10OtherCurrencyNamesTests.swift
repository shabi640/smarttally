//
//  AIW10OtherCurrencyNamesTests.swift
//  financeTests · v7 AI 接口批第四轮 · 单元 W10 跟进：问「谁」的钱庄问句，别的币种的欠条也点名、也上卡
//
//  对方评测会话（`docs/v7/ai/win/data/mac-rules-replies-188-20261114.jsonl`，cat-0250 / 0347 / 1520 / 1803）：
//  账上另有一张 Lucas €40，「谁还欠我钱」回「…另有 €40.00，不和 GBP 相加。」—— 只有合计、没点名，卡上的行里也没有他。
//  改后：问「谁 / 哪几张」（别人欠我、我欠别人、等打款的报销）时别的币种按人点名（人名 + 那个币种的金额），照旧不相加；
//  卡上的行带上那几张（行数上限、截法照旧），别的币种的行金额带币种符号（「€40.00」），主币种的行照旧不带。
//  问「一共多少」的（点名问一个人、收回 / 还出、金库、两边总览）照旧只给合计，不在这里。
//  数据：稿图数据集（MockupFixture，「现在」= 2026-11-24 09:41）+ 在这里加的欧元 / 日元欠条与报销。
//  跑法：`bash scripts/v7/test.sh financeTests/AIW10OtherCurrencyNamesTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial)
@MainActor
struct AIW10OtherCurrencyNamesTests {

    typealias IDs = MockupFixture.IDs

    private func answer(_ out: KeeperOutcome) -> KeeperAnswer? {
        guard let a = out.answer else { Issue.record("不是答案：\(out.shape)"); return nil }
        return a
    }

    /// 夹具 + Lucas 欠我 €40（评测会话那一张）。返回那张欠条的 id。
    @discardableResult
    private func lucasOwesMe(_ w: KeeperWorld, amount: Double = 40) throws -> UUID {
        let record = try IOUEngine.addIOU(.owedToMe, who: "Lucas", amount: amount, currency: "EUR",
                                          date: MockupFixture.date(2026, 11, 21, 12, 0), context: w.context, now: MockupFixture.now)
        let id = try #require(record.entityIDs.first)
        return id
    }

    // MARK: - 别人欠我

    @Test func whoOwesMeNamesTheEuroIOUChinese() async throws {
        let w = try KeeperWorld()
        let lucas = try lucasOwesMe(w)
        guard let a = answer(await w.say("谁还欠我钱")) else { return }
        #expect(a.big == "£286.00")
        #expect(a.text == "4 张欠条：小李 £200.00 · 公司 £38.00 · 阿明 £24.00 · 小周 £24.00。本月收回 £24.00。另有 Lucas €40.00，不和英镑相加。")
        #expect(a.receiptIDs.contains(lucas), "卡上的行里没有 Lucas 那张：\(a.receiptIDs)")
        #expect(Set(a.receiptIDs) == Set([IDs.iouMing, IDs.iouZhou, IDs.iouLi, IDs.claimUber, lucas]))
    }

    @Test func whoOwesMeNamesTheEuroIOUEnglish() async throws {
        let w = try KeeperWorld(lang: "en")
        let lucas = try lucasOwesMe(w)
        for say in ["Who owes me money?", "Who still owes me money?"] {
            guard let a = answer(await w.say(say)) else { return }
            #expect(a.big == "£286.00")
            #expect(a.text.hasSuffix("Got back £24.00 this month. Plus Lucas €40.00, kept apart from pounds."), "\(say) → \(a.text)")
            #expect(a.receiptIDs.contains(lucas))
        }
    }

    /// 别的币种不止一个人、不止一个币种：每个币种一组，组里按人（多的在前），币种按代码排；照旧不相加。
    @Test func severalPeopleInSeveralCurrencies() async throws {
        let w = try KeeperWorld()
        try lucasOwesMe(w)
        try IOUEngine.addIOU(.owedToMe, who: "Marie", amount: 65, currency: "EUR",
                             date: MockupFixture.date(2026, 11, 21, 13, 0), context: w.context, now: MockupFixture.now)
        try IOUEngine.addIOU(.owedToMe, who: "阿明", amount: 5000, currency: "JPY",
                             date: MockupFixture.date(2026, 11, 23, 12, 0), context: w.context, now: MockupFixture.now)
        guard let a = answer(await w.say("谁还欠我钱")) else { return }
        #expect(a.big == "£286.00")
        #expect(a.text.hasSuffix("本月收回 £24.00。另有 Marie €65.00 · Lucas €40.00 · 阿明 ¥5,000，不和英镑相加。"), "\(a.text)")
    }

    // MARK: - 我欠别人

    @Test func whoDoIOweNamesTheEuroIOU() async throws {
        let w = try KeeperWorld()
        let record = try IOUEngine.addIOU(.iOwe, who: "Lucas", amount: 15, currency: "EUR",
                                          date: MockupFixture.date(2026, 11, 21, 12, 0), context: w.context, now: MockupFixture.now)
        let lucas = try #require(record.entityIDs.first)
        guard let a = answer(await w.say("我欠谁")) else { return }
        #expect(a.big == "£300.00")
        #expect(a.text == "1 张欠条：小王 £300.00。本月还了 £200.00。另有 Lucas €15.00，不和英镑相加。")
        #expect(a.receiptIDs.contains(lucas))

        let en = try KeeperWorld(lang: "en")
        try IOUEngine.addIOU(.iOwe, who: "Lucas", amount: 15, currency: "EUR",
                             date: MockupFixture.date(2026, 11, 21, 12, 0), context: en.context, now: MockupFixture.now)
        guard let b = answer(await en.say("Who do I owe?")) else { return }
        #expect(b.text == "1 IOU: Wang £300.00. Repaid £200.00 this month. Plus Lucas €15.00, kept apart from pounds.")
    }

    // MARK: - 等打款的报销（问「哪几张」）

    /// 东京那周的一张日元小票点了报销：等打款那一句点得出是哪一家（垫付那家的名字 + 日元金额），卡上有那一张。
    @Test func claimsNameTheYenClaim() async throws {
        let w = try KeeperWorld()
        let yen = try #require(((try? w.context.fetch(FetchDescriptor<Transaction>())) ?? [])
            .filter { $0.currencyCode == "JPY" && $0.entryKind == nil && $0.amount > 0 }
            .sorted { $0.date > $1.date }.first)
        try IOUEngine.markClaim(yen.id, context: w.context)
        let money = KeeperMoney.exact(yen.amount, "JPY")
        guard let a = answer(await w.say("还有多少没报")) else { return }
        #expect(a.big == "£38.00")
        #expect(a.text == "1 张等公司打款：Uber £38.00，11.19 垫的。另有\(KeeperBankCopy.n(yen.merchant, "zh-Hans")) \(money)，不和英镑相加。"
                    .replacingOccurrences(of: "  ", with: " "), "\(a.text)")
        #expect(a.receiptIDs.contains(yen.id))
    }

    // MARK: - 问「一共多少」的照旧只给合计

    /// 点名问一个人：问的就是他，别的币种照旧只说那个币种的合计（不重复他的名字）。
    @Test func namedPersonStillGivesTheTotalOnly() async throws {
        let w = try KeeperWorld()
        try IOUEngine.addIOU(.owedToMe, who: "阿明", amount: 5000, currency: "JPY",
                             date: MockupFixture.date(2026, 11, 23, 12, 0), context: w.context, now: MockupFixture.now)
        guard let a = answer(await w.say("阿明还欠我多少")) else { return }
        #expect(a.text == "阿明欠你 1 张欠条（AA），11.22 记的。另有 ¥5,000，不和英镑相加。")
    }

    // MARK: - 卡上的行

    /// 卡上别的币种那一行的金额带币种符号（大数是英镑，不带符号的「40.00」读起来像 £40）；主币种的行照旧不带。
    @Test func foreignRowsOnTheCardCarryTheirSymbol() throws {
        let w = try KeeperWorld()
        let lucas = try lucasOwesMe(w)
        let euro = try #require(w.transaction(lucas))
        #expect(KeeperAnswerRows.row(euro, lang: "zh-Hans", context: w.context).amount == "€40.00")
        let li = try #require(w.transaction(IDs.iouLi))
        #expect(KeeperAnswerRows.row(li, lang: "zh-Hans", context: w.context).amount == "200.00")
    }
}
