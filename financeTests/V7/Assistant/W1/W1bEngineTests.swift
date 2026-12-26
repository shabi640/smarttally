//
//  W1bEngineTests.swift
//  financeTests · v7 AI 接口批 · 第四轮 W1b：没联网那条路的掌柜引擎（`reply` 默认的 `.full`；端侧 / 只有规则的人唯一的大脑）
//
//  清单 A1 那张表（改法最后一条 + 追问那几行 + 日期 / 币种 / 多笔那几行）、A2 的没联网那一半、B5、对方 52 句里 W1a-NOTES §9 点名的几句。
//  每组两半：「改前办错的现在不错了」与「改前办对的照旧办对」。模型那一跳是只跑 1.0 规则层的替身（`RulesOnlyKeeperModel`，⛔ 不跑 Apple 智能）。
//  先红后绿：`fixed…` 那几条在基准 302b0f4d 上都红（改前的回法见 W1a-NOTES §4 最后一列、W1b-NOTES 第 4 节）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct W1bEngineTests {

    private func reply(_ w: KeeperWorld, _ text: String) async -> KeeperReply {
        await w.engine.reply(text, context: w.context)
    }

    private func day(_ d: Date?) -> String { d.map(StreetClock.dayKey) ?? "-" }

    /// 没联网时回「这句要联网才答得了」的那几种原因（`handleOnDevice` 照它换成那句话 + 钮）。
    private func asksForTheCloud(_ r: KeeperReply) -> Bool {
        guard let reason = r.escalation else { return false }
        return reason.promptsCloudOnDevice && !reason.keepsOnDeviceLine
    }

    // MARK: - 进账：钱往外走的记一笔开销（清单 A1 第 1–2 行）

    static let outgoing: [(String, Double, String)] = [
        ("给妈妈转了 200", 200, "2026-11-24"), ("昨天转了 300 给弟弟", 300, "2026-11-23"), ("发红包 200", 200, "2026-11-24"),
        ("给阿姨发工资 3000", 3000, "2026-11-24"), ("信用卡利息 23.5", 23.5, "2026-11-24"), ("用工资卡付了 200", 200, "2026-11-24"),
        ("payday drinks 45", 45, "2026-11-24"),
    ]

    @Test(arguments: outgoing)
    func fixedMoneyGoingOutIsASpendNotIncome(_ text: String, _ amount: Double, _ dayKey: String) async throws {
        let w = try KeeperWorld()
        let r = await reply(w, text)
        #expect(r.escalation == nil, "\(text) → \(String(describing: r.escalation))")
        let d = try #require(r.outcome.draft, "\(text) → \(r.outcome.shape)")
        #expect(d.entry == .spend, "\(text) → \(r.outcome.shape)")
        #expect(d.amount == amount, "\(text)")
        #expect(day(d.date) == dayKey, "\(text)")
    }

    @Test(arguments: ["工资 3200", "妈妈转了 200", "利息 4.2", "收到红包 200", "老公转了我 5000"])
    func keptIncomeIsStillIncome(_ text: String) async throws {
        let w = try KeeperWorld()
        let d = try #require((await reply(w, text)).outcome.draft, "\(text)")
        #expect(d.entry == .income, "\(text)")
    }

    // MARK: - 借：别人问我借 = 借出；got … back from 商户 = 退款（清单 A1 第 3–4 行）

    @Test func fixedSomeoneBorrowingFromMeIsALoanOut() async throws {
        for (text, who, amount) in [("小李跟我借了 200", "小李", 200.0), ("Tom borrowed 50 from me", "Tom", 50.0)] {
            let w = try KeeperWorld()
            let d = try #require((await reply(w, text)).outcome.draft, "\(text)")
            #expect(d.entry == .lent, "\(text)")
            #expect(d.merchant == who, "\(text)")
            #expect(d.amount == amount, "\(text)")
        }
        // 「Can you log that I lent Tom 50?」：请掌柜记一笔，⛔ 不再当成问钱庄（改前答「钱庄里没有跟 Tom 的欠条」）。
        let w = try KeeperWorld()
        let d = try #require((await reply(w, "Can you log that I lent Tom 50?")).outcome.draft)
        #expect(d.entry == .lent)
        #expect(d.merchant == "Tom")
        #expect(d.amount == 50)
    }

    @Test func keptBorrowingAndRepayingStayAsTheyWere() async throws {
        for (text, entry, who) in [("问小王借了 500", ReceiptEntry.borrowed, "小王"), ("小李还了我 200", .gotBack, "小李"),
                                   ("还了小王 200", .repaid, "小王"), ("借给小李 200", .lent, "小李")] {
            let w = try KeeperWorld()
            let d = try #require((await reply(w, text)).outcome.draft, "\(text)")
            #expect(d.entry == entry, "\(text)")
            #expect(d.merchant == who, "\(text)")
        }
    }

    @Test func fixedGotMoneyBackFromAShopIsARefund() async throws {
        let w = try KeeperWorld()
        let d = try #require((await reply(w, "got 20 back from Amazon")).outcome.draft)
        #expect(d.entry == .spend)                       // 改前：gotBack，一个叫 Amazon 的人还了我 £20
        #expect(d.stickers.contains(.refund))
        #expect(d.merchant == "Amazon")
        #expect(d.signedAmount == -20)
    }

    @Test func fixedAPronounIsNotSomebody() async throws {
        let w = try KeeperWorld()
        let r = await reply(w, "他还了我 200")
        // 改前：一张「他还了 £200」的草稿；现在钱庄里欠我钱的不止一个人 ⇒ 问「谁还的？」。
        #expect(r.outcome.draft == nil, "\(r.outcome.shape)")
        #expect(r.outcome.followUpQuestion != nil, "\(r.outcome.shape)")
    }

    // MARK: - 问句不是贴纸（清单 A1 第 5 行）、问账答不了的回「要联网」（A2 的没联网那一半）

    @Test(arguments: ["这个月线上花了多少", "How much did I spend online this month?", "这个月报税的小票有哪些", "Did that refund come through?",
                      "10 月花了多少", "最近一周花了多少", "前天花了多少", "How much did I spend on the 8th", "这个月平均每天花多少",
                      "上周三花了多少", "今年 3 月花了多少"])
    func fixedQuestionsTheEngineCannotAnswerAskForTheCloud(_ text: String) async throws {
        let w = try KeeperWorld()
        w.engine.lastReceiptID = MockupFixture.IDs.todayStarbucks
        let r = await reply(w, text)
        #expect(asksForTheCloud(r), "\(text) → \(r.outcome.shape) · \(String(describing: r.escalation))")
        #expect(r.outcome.proposal == nil, "\(text)")
        #expect(r.outcome.answer == nil, "\(text)")
    }

    @Test(arguments: ["这个月咖啡喝了多少", "这个月咖啡多少", "咖啡额度还剩多少", "咖啡还剩多少", "上个月花了多少", "今天花了多少", "昨天花了多少",
                      "上周花了多少"])
    func keptQuestionsTheEngineCanAnswerStillAnswer(_ text: String) async throws {
        let w = try KeeperWorld()
        let r = await reply(w, text)
        #expect(r.escalation == nil, "\(text) → \(String(describing: r.escalation))")
        #expect(r.outcome.answer != nil, "\(text) → \(r.outcome.shape)")
    }

    @Test func keptStickerCommandsStillPropose() async throws {
        let w = try KeeperWorld()
        w.engine.lastReceiptID = MockupFixture.IDs.todayStarbucks
        let r = await reply(w, "这个贴税")
        #expect(r.outcome.proposal?.kind == .sticker(receiptID: MockupFixture.IDs.todayStarbucks, add: .tax), "\(r.outcome.shape)")
    }

    @Test func fixedLastMonthsEighthIsLastMonth() async throws {
        let w = try KeeperWorld()
        let r = await reply(w, "上个月 8 号买了什么")
        guard case .present(.day(let dayKey, _)) = r.outcome else { Issue.record("\(r.outcome.shape)"); return }
        #expect(dayKey == "2026-10-08")                                   // 改前：2026-11-08（本月 8 号）
        let this = await reply(try KeeperWorld(), "8 号那天买了什么")
        guard case .present(.day(let thisKey, _)) = this.outcome else { Issue.record("\(this.outcome.shape)"); return }
        #expect(thisKey == "2026-11-08")
    }

    // MARK: - 电力（清单 A1 第 6–7 行）

    @Test func fixedABudgetThatNamesAShopIsThatShopsLimit() async throws {
        for text in ["咖啡预算 100", "Coffee budget 100"] {
            let w = try KeeperWorld()
            let p = try #require((await reply(w, text)).outcome.proposal, "\(text)")
            #expect(p.kind == .setLimit(shop: "Coffee", amount: 100), "\(text) → \(p.kind)")     // 改前：setPower(100)
        }
        let w = try KeeperWorld()
        let left = await reply(w, "coffee budget left?")
        #expect(left.outcome.answer != nil, "\(left.outcome.shape)")                               // 改前：电力那一句
    }

    @Test func fixedPowerThatIsNotTheSubjectIsASpend() async throws {
        for (text, amount) in [("power cable 9.99", 9.99), ("预算内买了双鞋 300", 300.0), ("budget airline ticket 89", 89.0)] {
            let w = try KeeperWorld()
            let r = await reply(w, text)
            let d = try #require(r.outcome.draft, "\(text) → \(r.outcome.shape)")                   // 改前：设本月电力
            #expect(d.amount == amount, "\(text)")
        }
    }

    @Test func keptPowerSentencesStayPower() async throws {
        let w = try KeeperWorld()
        #expect((await reply(w, "这个月电力 1200")).outcome.proposal?.kind == .setPower(1200))
        #expect((await reply(w, "预算 100")).outcome.proposal?.kind == .setPower(100))
        #expect((await reply(w, "电力还剩多少")).outcome.sayText == KeeperCopy.noPower("zh-Hans"))
        #expect((await reply(w, "咖啡额度 120")).outcome.proposal?.kind == .setLimit(shop: "Coffee", amount: 120))
    }

    // MARK: - 日子（清单 A1 第 8–10 行、对方第 43 / 44 句）

    @Test func fixedNamedDaysAreKept() async throws {
        for (text, amount, dayKey) in [("Tesco 12.40 on the 8th", 12.4, "2026-11-08"), ("8号在 Tesco 花了 32", 32.0, "2026-11-08"),
                                       ("11 月 8 号星巴克 32", 32.0, "2026-11-08"), ("8日 Tesco 32", 32.0, "2026-11-08"),
                                       ("Sat dinner 45", 45.0, "2026-11-21"), ("two days ago lunch 12", 12.0, "2026-11-22"),
                                       ("买了下周的火车票 45", 45.0, "2026-11-24")] {
            let w = try KeeperWorld()
            let r = await reply(w, text)
            let d = try #require(r.outcome.draft, "\(text) → \(r.outcome.shape)")
            #expect(d.amount == amount, "\(text)")
            #expect(day(d.date) == dayKey, "\(text)")
        }
        // 「8号在 Tesco 花了 32」：商户照旧读得出（日子剪掉之后再交 1.0）。
        let w = try KeeperWorld()
        #expect((await reply(w, "8号在 Tesco 花了 32")).outcome.draft?.merchant == "Tesco")
    }

    @Test func fixedLastWeeksWednesdayOnAThursday() async throws {
        let w = try KeeperWorld()
        let thursday = try #require(StreetClock.calendar.date(byAdding: .day, value: 2, to: MockupFixture.now))
        let engine = KeeperEngine(model: RulesOnlyKeeperModel(), actions: SpyKeeperActions(), readiness: { true },
                                  clock: { thursday }, lang: { "zh-Hans" })
        let d = try #require((await engine.reply("上周三星巴克 32", context: w.context)).outcome.draft)
        #expect(day(d.date) == "2026-11-18")                     // 改前：2026-11-25（本周三）
        #expect(d.merchant == "星巴克")                            // 改前：「上周三星巴克」
    }

    @Test func fixedDaysTheRulesCannotReadAskForTheCloud() async throws {
        // 「28日」「the 28th」1.0 不报 unsupportedDate（改前静静记成今天）；「28号」「11/30」改前「哪一天的？」。
        for text in ["28号 星巴克 32", "这个月 28 号 星巴克 32", "Tesco 12.40 on 11/30", "28日 Tesco 32", "Tesco 12 on the 28th"] {
            let w = try KeeperWorld()
            let r = await reply(w, text)
            #expect(asksForTheCloud(r), "\(text) → \(r.outcome.shape)")             // 改前：「哪一天的？」+ 今天 / 昨天（答了也接不回）
        }
        // 「the 28th Tesco 12」句首是日子：1.0 的路由判「说不清」，先问「记一笔，还是问一下？」（改前改后一样）；点「记一笔」才落到这一条 ——
        // 照样回「要联网」，⛔ 不记成今天（改前点了「记一笔」记成今天的 £12）。
        let w = try KeeperWorld()
        let first = await reply(w, "the 28th Tesco 12")
        #expect(first.outcome.followUpQuestion != nil, "\(first.outcome.shape)")
        let picked = await reply(w, "记一笔")
        #expect(asksForTheCloud(picked), "\(picked.outcome.shape)")
    }

    @Test func keptPlainDaysAndFutureRefusals() async throws {
        let w = try KeeperWorld()
        #expect(day((await reply(w, "昨天星巴克 32")).outcome.draft?.date) == "2026-11-23")
        #expect((await reply(w, "明天午饭 20")).outcome.sayText == KeeperCopy.futureDate("zh-Hans"))
        // 没说买没买的「下个月的房租 800」「明天的电影票 30」照旧「还没发生的先不记」（只有「买了 / 订了…」才剪掉修饰）。
        for text in ["下个月的房租 800", "明天的电影票 30"] {
            #expect((await reply(try KeeperWorld(), text)).outcome.sayText == KeeperCopy.futureDate("zh-Hans"), "\(text)")
        }
        #expect(day((await reply(try KeeperWorld(), "8号线地铁 3")).outcome.draft?.date) == "2026-11-24")   // 「8号线」不是 8 号
    }

    // MARK: - 币种（清单 A1 第 11–12 行）

    @Test func fixedBareYenAsksForTheCloudAndKanjiYenIsYen() async throws {
        let w = try KeeperWorld()
        let yen = await reply(w, "拉面 ¥1200")
        // 第五批 W16（RULINGS H5-110 ③）：W1b 时回「要联网」，现在问「日元还是人民币？」+ 两颗贴纸（`W16OfflineEngineTests`）。
        #expect(yen.outcome.followUpQuestion == "1200 是日元还是人民币？", "\(yen.outcome.shape)")   // W1b 之前：「多少钱？」，答 1200 记成 £1,200
        #expect(w.engine.continuesThread("1200", context: w.context) == false)       // 没挂着「多少钱？」
        let kanji = try #require((await reply(try KeeperWorld(), "拉面 1200 円")).outcome.draft)
        #expect(kanji.currencyCode == "JPY")                                         // 改前：GBP
    }

    @Test func keptCurrenciesThatWereReadRight() async throws {
        #expect((await reply(try KeeperWorld(), "拉面 1200 日元")).outcome.draft?.currencyCode == "JPY")
        #expect((await reply(try KeeperWorld(), "午饭 $15")).outcome.draft?.currencyCode == "USD")
        #expect((await reply(try KeeperWorld(), "一兰 1180")).outcome.draft?.currencyCode == "JPY")       // 跟历史走
        // 「块」照旧主币种；「元」= 人民币（RULINGS H4-95）的那一组在 W1bCurrencyTests。
        #expect((await reply(try KeeperWorld(), "火锅 200 块")).outcome.draft?.currencyCode == "GBP")
    }

    // MARK: - 追问（清单 A1 第 14–15 行）

    @Test func fixedCancelDropsTheQuestion() async throws {
        let w = try KeeperWorld()
        let tx = Transaction(amount: -100, currencyCode: "GBP", merchant: "小赵", date: MockupFixture.now.addingTimeInterval(-86_400 * 3),
                             category: DefaultShops.bankCategoryName, entryKind: LedgerEntryKind.loanOut.rawValue, source: ReceiptSource.keeper)
        w.context.insert(tx)
        try w.context.save()
        let asked = await reply(w, "还了 200")
        #expect(asked.outcome.followUpQuestion != nil, "\(asked.outcome.shape)")     // 还给谁的？
        let cancel = await reply(w, "算了")
        #expect(cancel.outcome.draft == nil, "\(cancel.outcome.shape)")             // 改前：一张「还算了 £200」的草稿
        #expect(cancel.outcome.sayText == KeeperCopy.askDropped("zh-Hans"))
        #expect(w.engine.continuesThread("小王", context: w.context) == false)       // 那一问作废了
    }

    @Test func keptAnsweringWhoStillWorks() async throws {
        let w = try KeeperWorld()
        let tx = Transaction(amount: -100, currencyCode: "GBP", merchant: "小赵", date: MockupFixture.now.addingTimeInterval(-86_400 * 3),
                             category: DefaultShops.bankCategoryName, entryKind: LedgerEntryKind.loanOut.rawValue, source: ReceiptSource.keeper)
        w.context.insert(tx)
        try w.context.save()
        _ = await reply(w, "还了 200")
        let d = try #require((await reply(w, "小王")).outcome.draft)
        #expect(d.entry == .repaid)
        #expect(d.merchant == "小王")
    }

    @Test func fixedANewReceiptIsNotTheAnswerToHowMuch() async throws {
        let w = try KeeperWorld()
        #expect((await reply(w, "买了杯咖啡")).outcome.followUpQuestion == KeeperCopy.howMuch("zh-Hans"))
        let d = try #require((await reply(w, "打车 15")).outcome.draft)
        #expect(d.amount == 15)
        #expect(d.merchant == "打车")                       // 改前：咖啡那一笔记成 £15
        // 照旧：光答一个数就是那一笔。
        let k = try KeeperWorld()
        _ = await reply(k, "买了杯咖啡")
        let coffee = try #require((await reply(k, "15 块")).outcome.draft)
        #expect(coffee.amount == 15)
        #expect(coffee.merchant != "打车")
    }

    @Test func fixedANewMerchantAndAmountIsNotAPatchOffline() async throws {
        let w = try KeeperWorld()
        _ = await reply(w, "Tesco 12.40")
        let d = try #require((await reply(w, "Coffee 3.5")).outcome.draft)
        #expect(d.amount == 3.5)
        #expect(d.merchant != "Tesco")                      // 改前（对方第 51 句）：把 Tesco 那张改成 £3.50、挪进咖啡铺
        let p = try KeeperWorld()
        _ = await reply(p, "Tesco 12.40")
        let fix = try #require((await reply(p, "改成 35")).outcome.draft)
        #expect(fix.merchant == "Tesco")                    // 改口照旧是补丁
        #expect(fix.amount == 35)
    }

    @Test func keptANamedDayThroughAPatch() async throws {
        let w = try KeeperWorld()
        _ = await reply(w, "8号在 Tesco 花了 32")
        let fix = try #require((await reply(w, "改成 35")).outcome.draft)
        #expect(fix.amount == 35)
        #expect(day(fix.date) == "2026-11-08")              // 改金额不把规则读出来的日子打回今天
    }

    // MARK: - 收摊点名日子（清单 A1 最后一行）

    @Test func fixedClosingANamedDay() async throws {
        let w = try KeeperWorld()
        let r = await reply(w, "把 11 月 8 号的摊补收了")
        switch r.outcome {
        case .proposal(let p):
            #expect(p.kind == .closeDay(dayKey: "2026-11-08"), "\(p.kind)")         // 改前：补收摊 · 11.23
        case .say(let line):
            let nov8 = try #require(StreetClock.date(fromDayKey: "2026-11-08"))
            #expect(line == KeeperCopy.alreadyClosed(nov8, "zh-Hans"), "\(line)")
        default:
            Issue.record("\(r.outcome.shape)")
        }
        let k = try KeeperWorld()
        guard case .proposal(let p) = (await reply(k, "收摊")).outcome else { Issue.record("收摊"); return }
        #expect(p.kind == .closeDay(dayKey: "2026-11-23"))                          // 照旧：没收的昨天先补收
    }

    // MARK: - 钱庄：问怎么办不是问钱庄（清单 A1 倒数第 2 行）

    @Test(arguments: ["怎么记工资？", "How do I add a savings goal?"])
    func fixedHowToIsNotABankAnswer(_ text: String) async throws {
        let w = try KeeperWorld()
        let r = await reply(w, text)
        #expect(r.outcome.answer == nil, "\(text) → \(r.outcome.shape)")             // 改前：进账卡 / 金库卡
        #expect(asksForTheCloud(r), "\(text) → \(String(describing: r.escalation))")
    }

    // MARK: - B5 与对方第 42 / 46 / 47 句

    @Test func fixedAgainIsNotRepaying() async throws {
        for (text, amount) in [("还买了水 3 块", 3.0), ("还吃了碗面 18", 18.0), ("还喝了杯奶茶 18", 18.0)] {
            let w = try KeeperWorld()
            let r = await reply(w, text)
            let d = try #require(r.outcome.draft, "\(text) → \(r.outcome.shape)")
            #expect(d.entry == .spend, "\(text)")
            #expect(d.amount == amount, "\(text)")
        }
        let w = try KeeperWorld()
        #expect((await reply(w, "还买了水 3 块")).outcome.draft?.merchant == "水")
    }

    @Test func fixedRepayingALoanOrACardIsASpendOffline() async throws {
        // 清单 B5：还的是贷款 / 卡，不是还人钱 —— 没联网时当一笔开销记（店你选）。改前（会话那一层）一律「这句要联网才答得了」。
        // 第五批 W16（RULINGS H5-110 ①）：还信用卡 / 花呗 / 白条 / 借呗改回「要联网」（`W16OfflineEngineTests`），这里只剩房贷车贷。
        for (text, amount) in [("还房贷 5000", 5000.0), ("还车贷 2000", 2000.0)] {
            let w = try KeeperWorld()
            let r = await reply(w, text)
            #expect(r.escalation == nil, "\(text) → \(String(describing: r.escalation))")
            let d = try #require(r.outcome.draft, "\(text) → \(r.outcome.shape)")
            #expect(d.entry == .spend, "\(text)")
            #expect(d.amount == amount, "\(text)")
        }
    }

    @Test func fixedNamesWithAAOrSplitAreNotSplits() async throws {
        for (text, amount) in [("AA membership 145", 145.0), ("banana split 6.50", 6.5)] {
            let w = try KeeperWorld()
            let d = try #require((await reply(w, text)).outcome.draft, "\(text)")
            #expect(d.amount == amount, "\(text)")
            #expect(d.aa == nil, "\(text)")
            #expect(d.stickers.contains(.aa) == false, "\(text)")                   // 改前：「几个人分？」
        }
        let w = try KeeperWorld()
        #expect((await reply(w, "我在星巴克付了 32，AA")).outcome.followUpQuestion == KeeperCopy.howManyPeople("zh-Hans").question)
        let n = try KeeperWorld()
        #expect((await reply(n, "Nando's 96 四个人 AA")).outcome.draft?.aa?.people == 4)   // 照旧
    }
}
