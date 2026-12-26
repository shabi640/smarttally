//
//  BankScreensTests.swift
//  financeTests · v7 屏幕组 U8 钱庄（20 / 37 / 42 / 43 / 44 / 45 / 46 / 48）
//
//  简报点名的四样：钱庄黑块三行文案 · 目标卡「几个月到」句 · 报销差额单子 · 欠条图的文案字段；
//  另加：20 / 42 / 43 每一行底下那句小字、数字键盘打出来的金额、写完之后「打哪一张小票」（`entityIDs.first` 的口径）、欠条图尺寸。
//  数据 = 稿图数据集（FIXTURE §5），时钟钉在 2026-11-24 09:41、结账日 1 号、主币种 GBP、语言钉中文（英文的几条显式传 "en"）。
//
//  跑法：bash scripts/v7/test.sh financeTests/BankScreensTests
//

import Testing
import Foundation
import SwiftData
import UIKit
@testable import finance

@MainActor
@Suite(.v7Serial)
struct BankScreensTests {

    private let zh = "zh-Hans"
    private let I = MockupFixture.IDs.self

    /// 稿图数据集 + 钉住时钟 / 结账日 / 主币种 / 语言；跑完复原（这几样是进程级的，`.v7Serial` 管住别的套件）。
    private func withFixture(_ body: (ModelContext) throws -> Void) throws {
        let container = try SharedModelContainer.makeInMemoryContainer()
        let ctx = ModelContext(container)
        let savedNow = StreetClock.now
        let savedDay = StreetSettings.billingDay
        let savedHome = StreetSettings.homeCurrency
        let savedLang = AppLanguage.testOverride
        StreetClock.now = { MockupFixture.now }
        StreetSettings.billingDay = 1
        StreetSettings.homeCurrency = "GBP"
        AppLanguage.testOverride = zh
        defer {
            StreetClock.now = savedNow
            StreetSettings.billingDay = savedDay
            StreetSettings.homeCurrency = savedHome
            AppLanguage.testOverride = savedLang
            StreetEvents.reset()
        }
        StreetEvents.reset()
        try MockupFixture.seed(into: ctx, lang: zh)
        try body(ctx)
        withExtendedLifetime(container) {}
    }

    private func date(_ m: Int, _ d: Int, _ h: Int = 12, _ min: Int = 0) -> Date { MockupFixture.date(2026, m, d, h, min) }

    // MARK: - 钱庄黑块三行文案（20 / 42 / 43）

    @Test func iouBlockMatchesScreen20() throws {
        try withFixture { ctx in
            let b = BankIOUsModel.make(context: ctx, lang: zh).block
            #expect(b.k == "IOU · 欠条")
            #expect(b.right == "不算花掉 · 不算电力")
            #expect(b.big == "£286")
            #expect(b.bigPlaceholder == false)
            #expect(b.side == "别人欠我\n4 张欠条")
            #expect(b.capL == "我欠别人 £300 · 1 张")
            #expect(b.capR == "本月收回 £24 · 还了 £200")
            // 英文照词典 i18n-en-1.js（20 段）
            let s = IOUEngine.summary(currency: "GBP", context: ctx)
            let en = BankCopy.iouBlock(s, lang: "en")
            #expect(en.k == "IOUs")
            #expect(en.right == "NOT SPENDING · NOT POWER")
            #expect(en.side == "owed to me\n4 IOUs")
            #expect(en.capL == "I owe £300 · 1 IOU")
            #expect(en.capR == "Got back £24 · repaid £200 this month")
        }
    }

    @Test func incomeBlockMatchesScreen42() throws {
        try withFixture { ctx in
            let b = BankIncomeModel.make(context: ctx, lang: zh).block
            #expect(b.k == "INCOME · 本月进账")
            #expect(b.right == "不算花掉 · 不进电力")
            #expect(b.big == "£3,404")
            #expect(b.side == "3 张\n工资 1 · 转账 1 · 利息 1")
            #expect(b.capL == "工资 20 号 · 自动 · 下一张 12.20")
            #expect(b.capR == "上月 £3,204")
            let en = BankIncomeModel.make(context: ctx, lang: "en").block
            #expect(en.k == "INCOME · THIS MONTH")
            #expect(en.side == "3 receipts\nsalary 1 · transfer 1 · interest 1")
            #expect(en.capL == "Salary on the 20th · auto · next 12.20")
            #expect(en.capR == "last month £3,204")
        }
    }

    @Test func vaultBlockMatchesScreen43() throws {
        try withFixture { ctx in
            let b = BankVaultModel.make(context: ctx, lang: zh).block
            #expect(b.k == "VAULT · 金库")
            #expect(b.right == "存着的 · 不算花掉")
            #expect(b.big == "£2,150")
            #expect(b.side == "2 个目标\n本月存了 £600")
            #expect(b.capL == "发工资后自动存 £300 · 下次 12.20")
            #expect(b.capR == "上月存 £300 · 取 £150")
            let en = BankVaultModel.make(context: ctx, lang: "en").block
            #expect(en.side == "2 goals\nsaved £600 this month")
            #expect(en.capL == "Auto-save £300 after payday · next 12.20")
            #expect(en.capR == "last month: saved £300 · took out £150")
        }
    }

    @Test func emptyBlocksStayHonest() {
        let iou = BankCopy.iouBlock(IOUSummary(currency: "GBP"), lang: zh)
        #expect(iou.big == "£0")
        #expect(iou.bigPlaceholder)
        #expect(iou.capL == "我不欠别人")
        let income = BankCopy.incomeBlock(.init(currency: "GBP", total: 0, previousTotal: 0, countBySource: [:]), lang: zh)
        #expect(income.side == "这个月还没有进账")
        #expect(income.capL == nil)
        let vault = BankCopy.vaultBlock(.init(currency: "GBP", total: 0, goalCount: 0, savedThisMonth: 0, autoSave: 0,
                                              nextPayday: nil, previousSaved: 0, previousWithdrawn: 0), lang: zh)
        #expect(vault.capL == nil)
        #expect(vault.bigPlaceholder)
    }

    // MARK: - 目标卡「几个月到」（43 / 46）

    @Test func goalCardsFollowTheEngine() throws {
        try withFixture { ctx in
            let goals = BankVaultModel.make(context: ctx, lang: zh).goals
            #expect(goals.map(\.id) == [I.goalJapan, I.goalEmergency])
            let japan = goals[0].card
            #expect(japan.name == "日本机票")
            #expect(japan.by == "12.15 前")
            #expect(japan.have == "£800")
            #expect(japan.want == "£1,200")
            #expect(japan.on == 13)
            #expect(japan.left == "还差 £400")
            // 最近三个月净存 £800 ÷ 3 = £266.67 → 「£267」；400 ÷ 266.67 → 2 个月；12.15 前没有发工资日 → 再存 £400
            #expect(japan.pace == "按每月 £267 · 2 个月到 · 想赶上再存 £400")
            #expect(japan.done == false)
            let emergency = goals[1].card
            #expect(emergency.by == "不急")
            #expect(emergency.on == 9)
            #expect(emergency.left == "还差 £1,650")
            // 稿图写「按每月 £300 · 6 个月到」；引擎按最近三个月净存 £350 ÷ 3 算出 15 个月（E3 回报：照引擎的数）
            #expect(emergency.pace == "按每月 £117 · 15 个月到")
        }
    }

    @Test func goalPaceSentences() {
        let base = BankCopy.GoalFacts(name: "日本机票", currency: "GBP", target: 1200, have: 800, left: 400, deadline: nil,
                                      monthsToGo: 2, monthlyPace: 300, catchUp: nil, segmentsOn: 13, completed: false)
        #expect(BankCopy.goalPace(base, lang: zh) == "按每月 £300 · 2 个月到")
        #expect(BankCopy.goalPace(base, lang: "en") == "at £300 a month · 2 months")
        var catchUp = base
        catchUp.catchUp = 400
        #expect(BankCopy.goalPace(catchUp, lang: "en") == "at £300 a month · 2 months · add £400 to make it")
        var one = base
        one.monthsToGo = 1
        #expect(BankCopy.goalPace(one, lang: "en") == "at £300 a month · 1 month")
        var stalled = base
        stalled.monthsToGo = nil
        stalled.monthlyPace = 0
        #expect(BankCopy.goalPace(stalled, lang: zh) == "最近三个月没存进去")
        var done = base
        done.left = 0
        done.have = 1200
        done.segmentsOn = 20
        let card = BankCopy.goalCard(done, lang: zh)
        #expect(card.done)
        #expect(card.left == "存到了")
        #expect(card.pace == "月结单盖「存到了」章")
    }

    @Test func newGoalNoteCountsMonths() {
        // 46 屏：要 £1,500、每月自动存 £200 → 7.5 → 8 个月；另一个目标设了自动存就提一句先把它存完
        #expect(BankCopy.newGoalNote(target: 1500, autoSave: 200, currency: "GBP", other: "日本机票", lang: zh)
                == "按每月 £200，8 个月到。想快点就多存一点，或者先把日本机票存完再开。")
        #expect(BankCopy.newGoalNote(target: 1500, autoSave: 200, currency: "GBP", other: "Japan flights", lang: "en")
                == "At £200 a month, 8 months. Save more to get there sooner, or finish Japan flights first.")
        #expect(BankCopy.newGoalNote(target: 1500, autoSave: nil, currency: "GBP", other: nil, lang: zh)
                == "不设自动存也行，想存的时候点「往金库存」。")
        #expect(BankCopy.newGoalNote(target: 0, autoSave: 200, currency: "GBP", other: nil, lang: zh)
                == "先写要多少。存到了月结单盖「存到了」章。")
    }

    // MARK: - 报销差额单子（48）

    @Test func claimLinesForAShortPayment() {
        let lines = BankCopy.claimLines(claimed: 38, received: 32, currency: "GBP", shop: "出行", paidOn: date(11, 19, 9, 10), lang: zh)
        #expect(lines.map(\.0) == ["到账", "差的 £6", "这张欠条"])
        #expect(lines.map(\.1) == ["+£32 · 绿色小票 · +1 章", "记回出行铺 · 算 11.19 那天 · 进电力", "结清 · 从钱庄摘下"])
        // 英文照 png-en/48：Received / Missing £6 / This IOU
        let en = BankCopy.claimLines(claimed: 38, received: 32, currency: "GBP", shop: "Travel", paidOn: date(11, 19, 9, 10), lang: "en")
        #expect(en.map(\.0) == ["Received", "Missing £6", "This IOU"])
        #expect(en.map(\.1) == ["+£32 · green receipt · +1 stamp", "back to Travel · dated 11.19 · counts toward power", "settled · off the Bank"])
    }

    @Test func claimLinesFullZeroAndOver() {
        let full = BankCopy.claimLines(claimed: 38, received: nil, currency: "GBP", shop: "出行", paidOn: date(11, 19), lang: zh)
        #expect(full.map(\.0) == ["到账", "这张欠条"])
        #expect(full.first?.1 == "+£38 · 绿色小票 · +1 章")
        let pennies = BankCopy.claimLines(claimed: 38, received: 31.5, currency: "GBP", shop: "出行", paidOn: date(11, 19), lang: zh)
        #expect(pennies.map(\.0) == ["到账", "差的 £6.50", "这张欠条"])
        #expect(pennies.first?.1 == "+£31.50 · 绿色小票 · +1 章")
        let zero = BankCopy.claimLines(claimed: 38, received: 0, currency: "GBP", shop: "出行", paidOn: date(11, 19), lang: zh)
        #expect(zero.map(\.0) == ["到账", "差的 £38", "这张欠条"])
        #expect(zero.first?.1 == "没到账 · 不打绿色小票")
        let over = BankCopy.claimLines(claimed: 38, received: 40, currency: "GBP", shop: "出行", paidOn: date(11, 19), lang: zh)
        #expect(over.count == 1)
        #expect(over.first?.1 == "比垫的多 · 收不了")
    }

    @Test func claimTitleAndSubFromFixture() throws {
        try withFixture { ctx in
            let row = try #require(IOUEngine.row(I.claimUber, context: ctx))
            #expect(BankCopy.claimTitle(row, lang: zh) == "公司 · 报销 Uber £38.00")
            // 11.19 垫的 → 11.24 = 5 天（稿图写 12 天，相对时间 UI 现算）
            #expect(BankCopy.claimSub(row, shop: "出行", now: MockupFixture.now, lang: zh)
                    == "11.19 垫的 · 出差 · 提交 5 天了 · 当时从出行铺挪进了钱庄")
        }
    }

    // MARK: - 欠条图的文案字段（37）

    @Test func iouCardFieldsForMing() throws {
        try withFixture { ctx in
            let row = try #require(IOUEngine.row(I.iouMing, context: ctx))
            let number = BankIOUsModel.number(of: row.iouID, context: ctx)
            // 全部欠条按日子排：小王 11.02 · 公司 11.19 · 小李 11.20 · 阿明 / 小周 / Sam 11.22（同一刻按 id）⇒ 阿明第 4 张
            #expect(number == 4)
            let f = BankCopy.cardFields(row, number: number, lang: zh)
            #expect(f.who == "阿明")
            #expect(f.amount == "£24.00")
            #expect(f.what == "Nando's 晚饭 · 四人平分 · 11.22 · 还了点「还了」，我这边自动收")
            #expect(f.no == "No.IOU-0004")
            #expect(BankCopy.iouTitle(row, lang: zh) == "阿明 · 欠你 £24.00")
            #expect(BankCopy.iouSub(row, now: MockupFixture.now, lang: zh) == "AA · 11.22 Nando's 晚饭 · 四人平分 · 2 天了")
            let en = BankCopy.cardFields(row, number: number, lang: "en")
            #expect(en.what == "Nando's 晚饭 · 四人平分 · 11.22 · tap \"paid\" when done and I'll record it")   // L() 英文直引号（D2 ⑤-1）
            #expect(BankCopy.iouTitle(row, lang: "en") == "阿明 · owes you £24.00")
        }
    }

    @Test func iOweSheetUsesAReceiptNotACard() throws {
        try withFixture { ctx in
            let row = try #require(IOUEngine.row(I.iouWangBorrowed, context: ctx))
            // N3：标题照稿图 96「你欠小王 £300.00」（原来「小王 · 你欠 £300.00」）；还挂着的这张弹层走 96（`IOUOweSheet`），
            // 下面这份「借的 / 还了 / 还剩」小票留给结清了的那张（只有「好」）。
            #expect(BankCopy.iouTitle(row, lang: zh) == "你欠小王 £300.00")
            let lines = BankCopy.oweLines(row, lang: zh)
            #expect(lines.map(\.0) == ["借的", "还了", "还剩"])
            #expect(lines.map(\.1) == ["11.02 · £500.00", "11.15 · £200.00", "£300.00"])
        }
    }

    @Test func nudgeImageKeepsTheCanvas() throws {
        try withFixture { ctx in
            let image = IOUEngine.nudgeImage(I.iouMing, context: ctx)
            #expect(image.size == CGSize(width: 360, height: 460))
            #expect(image.scale == 3)
            #expect(IOUEngine.nudgeImage(UUID(), context: ctx).size == CGSize(width: 360, height: 460))
        }
    }

    @Test func dayCounts() {
        #expect(BankDates.daysBetween(date(11, 22, 19, 40), MockupFixture.now) == 2)
        #expect(BankDates.daysBetween(date(11, 24, 8, 0), MockupFixture.now) == 0)
        #expect(BankDates.ago(0, lang: zh) == "今天")
        #expect(BankDates.ago(11, lang: zh) == "11 天了")
        #expect(BankDates.ago(1, lang: "en") == "1 day ago")
        #expect(BankDates.ago(11, lang: "en") == "11 days ago")
        #expect(BankCopy.iouNumber(12) == "No.IOU-0012")
    }

    // MARK: - 每一行底下那句小字（20 / 42 / 43）

    @Test func iouRowsMatchScreen20() throws {
        try withFixture { ctx in
            let m = BankIOUsModel.make(context: ctx, lang: zh)
            let owed = try #require(m.owed.first)
            #expect(owed.rows.map(\.n) == ["阿明", "小周", "小李", "公司"])
            #expect(owed.rows.map(\.tag) == ["AA", "AA", "借出", "报销"])
            #expect(owed.rows.map(\.s) == ["Nando's 晚饭 · 四人平分", "Nando's 晚饭 · 四人平分", "借给小李的 · 说月底还",
                                         "Uber 出差 · 已提交，等打款 · 点开：到账了"])
            #expect(owed.rows.map(\.amount) == ["24.00", "24.00", "200.00", "38.00"])
            #expect(owed.total.0 == "OWED TO ME")
            #expect(owed.total.1 == "£286.00")
            #expect(owed.targets[I.claimUber.uuidString] == .claim(I.claimUber))
            #expect(owed.targets[I.iouMing.uuidString] == .iou(I.iouMing))
            let owe = try #require(m.owe.first)
            #expect(owe.rows.map(\.s) == ["借的 £500 · 11.15 还了 £200"])
            #expect(owe.total.1 == "£300.00")
            let received = try #require(m.received.first)
            #expect(received.rows.map(\.n) == ["Sam"])
            #expect(received.rows.map(\.s) == ["Nando's 晚饭 · 转账收到了"])
            #expect(received.rows.first?.kind == .income)
            #expect(received.total.1 == "+£24.00")
            #expect(received.stamp == "已 记")
            #expect((m.owedCount, m.oweCount, m.receivedCount) == (4, 1, 1))
        }
    }

    @Test func incomeRowsMatchScreen42() throws {
        try withFixture { ctx in
            try MockupFixture.powerOn(context: ctx)
            let m = BankIncomeModel.make(context: ctx, lang: zh)
            let r = try #require(m.receipt)
            #expect(r.head == "INCOME · 11 月")
            #expect(r.rows.map(\.n) == ["工资", "转账 · 妈妈", "利息"])
            #expect(r.rows.map(\.s) == ["公司 · 每月 20 号 · 到了掌柜提了句电力建议", "「生日快乐」", "Monzo · 活期"])
            #expect(r.rows.map(\.tag) == ["自动", nil, nil])
            #expect(r.rows.map(\.amount) == ["3,200.00", "200.00", "4.20"])
            #expect(r.total.1 == "+£3,404.20")
            // 工资那一行点了去 28（那条固定进账），别的去 14
            #expect(r.targets[I.incomeSalaryNov.uuidString] == .bill(I.incomeSalaryTemplate))
            #expect(r.targets[I.incomeTransferMum.uuidString] == .receipt(I.incomeTransferMum))
            // 掌柜那句：E2 的建议 £1,540，算式按工资（3,200；10 月的利息 £4 不进）⇒ 印「工资」—— 稿图 42 原句；本期电力 £1,200
            let k = try #require(m.keeper)
            #expect(k.text == "工资到了。这个月电力建议 £1,540：工资 3,200 − 固定账单 1,278 − 存 300 − 留点余地。你设了 £1,200。退款还是算店里的绿色 +，不算进账。")
            #expect(k.bold == ["£1,540"])
        }
    }

    @Test func suggestionLineVariants() {
        var s = BankCopy.SuggestionFacts(currency: "GBP", amount: 1200, income: 3200, fixedBills: 1277.99, autoSave: 300,
                                         incomeIsAllSalary: true, plan: 1200)
        #expect(BankCopy.suggestionLine(s, lang: zh).text
                == "工资到了。这个月电力建议 £1,200：工资 3,200 − 固定账单 1,278 − 存 300 − 留点余地。你设了 £1,200，正好。退款还是算店里的绿色 +，不算进账。")
        #expect(BankCopy.suggestionLine(s, lang: "en").text
                == "Payday. Suggested power for this month: £1,200 = salary 3,200 − fixed bills 1,278 − savings 300 − a little slack. You set £1,200, spot on. Refunds stay as a green + in the shop, not income.")
        s.plan = nil
        #expect(BankCopy.suggestionLine(s, lang: zh).text.contains("只是建议，不设也一样记。"))
    }

    @Test func vaultRowsMatchScreen43() throws {
        try withFixture { ctx in
            let r = try #require(BankVaultModel.make(context: ctx, lang: zh).receipt)
            #expect(r.rows.map(\.n) == ["存 · 日本机票", "存 · 日本机票", "取 · 应急"])
            #expect(r.rows.map(\.s) == ["发工资后 · 每月 £300", "「省下的外卖钱」", "「修车」· 取出来就回到街上花"])
            #expect(r.rows.map(\.tag) == ["自动", nil, nil])
            #expect(r.rows.map(\.amount) == ["300.00", "300.00", "−150.00"])
            #expect(r.rows.map(\.kind) == [.income, .income, .out])
            #expect(r.total.0 == "本月净存")
            #expect(r.total.1 == "+£450.00")
        }
    }

    // MARK: - 数字键盘打出来的金额

    @Test func amountTextFromKeys() {
        var a = BankAmountText(currency: "GBP")
        #expect(a.display == nil)
        for k: STNumPad.Key in [.digit(3), .digit(2), .digit(0), .digit(0)] { a.apply(k) }
        #expect(a.display == "3,200")
        #expect(a.value == 3200)
        a.apply(.dot); a.apply(.digit(5)); a.apply(.digit(0)); a.apply(.digit(9))   // 第三位小数不收
        #expect(a.display == "3,200.50")
        a.apply(.dot)                                                             // 第二个点不收
        #expect(a.raw == "3200.50")
        a.apply(.delete); a.apply(.delete); a.apply(.delete)
        #expect(a.display == "3,200")
        var z = BankAmountText(currency: "GBP")
        z.apply(.dot)
        #expect(z.raw == "0.")
        #expect(z.value == 0)
        z.apply(.delete)
        #expect(z.raw == "0")
        var yen = BankAmountText(currency: "JPY")
        yen.apply(.digit(1)); yen.apply(.dot); yen.apply(.digit(5))               // 日元没有小数
        #expect(yen.raw == "15")
        #expect(BankAmountText(value: 200, currency: "GBP").raw == "200")
        #expect(BankAmountText(value: 68.4, currency: "GBP").raw == "68.40")
        #expect(BankAmountText("3,200", currency: "GBP").display == "3,200")
    }

    @Test func moneyFormats() {
        #expect(BankMoney.whole(2150, "GBP") == "£2,150")
        #expect(BankMoney.exact(24, "GBP") == "£24.00")
        #expect(BankMoney.bare(3200, "GBP") == "3,200.00")
        #expect(BankMoney.compact(500, "GBP") == "£500")
        #expect(BankMoney.compact(31.5, "GBP") == "£31.50")
        #expect(BankMoney.signedExact(-150, "GBP") == "−£150.00")
        #expect(BankMoney.signedCompact(32, "GBP") == "+£32")
        #expect(BankMoney.whole(1180, "JPY") == "¥1,180")
        #expect(BankCopy.currencyLabel("GBP") == "£ GBP")
    }

    // MARK: - 写完之后打哪一张小票（`router.show(.printed(entityIDs.first))` 的口径）

    @Test func printedReceiptIsTheNewRow() throws {
        try withFixture { ctx in
            // 37 收到了：第一张是还款（loanRepay，挂在阿明那张上）
            let settle = try IOUEngine.settle(I.iouMing, amount: 24, context: ctx)
            let repayID = try #require(settle.entityIDs.first)
            let repay = try #require(BankKit.transaction(repayID, context: ctx))
            #expect(repay.kind == .loanRepay)
            #expect(repay.splitSourceID == I.iouMing)
            // 44 往金库存：第一张是存取小票（目标 id 排在后面）
            let save = try VaultEngine.save(goalID: I.goalJapan, amount: 200, context: ctx)
            let depositID = try #require(save.entityIDs.first)
            let deposit = try #require(BankKit.transaction(depositID, context: ctx))
            #expect(deposit.kind == .savingsDeposit)
            #expect(deposit.vaultGoalID == I.goalJapan)
            // 45 记一笔进账（工资 → 顺带自动存）：第一张是进账那张
            let income = try IncomeEngine.add(source: .salary, amount: 3200, from: "公司", date: MockupFixture.now,
                                              repeatMonthly: false, context: ctx)
            let payID = try #require(income.entityIDs.first)
            let pay = try #require(BankKit.transaction(payID, context: ctx))
            #expect(pay.kind == .income)
            #expect(pay.amount == -3200)
            // 48 实收 32：跳过报销那张本身，第一张是绿色回款行（−32）
            let claim = try IOUEngine.claimPaid(I.claimUber, received: 32, context: ctx)
            let greenID = try #require(claim.entityIDs.first { $0 != I.claimUber })
            let green = try #require(BankKit.transaction(greenID, context: ctx))
            #expect(green.kind == .reimbursable)
            #expect(green.amount == -32)
            // ＋ 记一张欠条：第一张是那张欠条
            let add = try IOUEngine.addIOU(.owedToMe, who: "小陈", amount: 50, context: ctx)
            let lentID = try #require(add.entityIDs.first)
            let lent = try #require(BankKit.transaction(lentID, context: ctx))
            #expect(lent.kind == .loanOut)
            #expect(lent.amount == 50)
        }
    }
}
