//
//  KeeperEngineTests.swift
//  financeTests · v7 掌柜（P1-E7）
//
//  路由分派：十几句中英文例句各落到正确的 `KeeperOutcome` 形状 —— 用 1.0 的**规则层**（`RulesOnlyKeeperModel`，
//  零模型调用；用户决策 21：掌柜链路不在模拟器上验，单测验规则层）+ v7 的 `KeeperRules`。
//  数据：稿图数据集（MockupFixture，FIXTURE.md），时间钉 2026-11-24 09:41。
//  期望里的钱数要么照 FIXTURE 抄（「咖啡 £73.80 · 10 次（星巴克 7）」「欠我 £286」…），要么在测试里从同一份库现算。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial)
@MainActor
struct KeeperEngineTests {

    private func draft(_ out: KeeperOutcome) -> ReceiptDraft? {
        guard let d = out.draft else { Issue.record("不是草稿：\(out.shape)"); return nil }
        return d
    }

    private func proposal(_ out: KeeperOutcome) -> KeeperProposal? {
        guard let p = out.proposal else { Issue.record("不是确认小票：\(out.shape)"); return nil }
        return p
    }

    private func answer(_ out: KeeperOutcome) -> KeeperAnswer? {
        guard let a = out.answer else { Issue.record("不是答案：\(out.shape)"); return nil }
        return a
    }

    // MARK: - 记 → 07 掌柜带路（不落库）

    @Test func starbucksGoesToCoffeeWithFacts() async throws {
        let w = try KeeperWorld()
        let before = (try? w.context.fetchCount(FetchDescriptor<Transaction>())) ?? 0
        let out = await w.say("星巴克 32")
        guard let d = draft(out) else { return }
        #expect(d.merchant == "星巴克")
        #expect(d.amount == 32)
        #expect(d.currencyCode == "GBP")
        #expect(d.shopName == "Coffee")
        #expect(d.shopID == KeeperFacts.shop(named: "Coffee", context: w.context)?.id)
        #expect(d.entry == .spend)
        #expect(d.source == ReceiptSource.keeper)
        let line = out.keeperLine ?? ""
        #expect(line.contains("带你去咖啡铺"))
        // FIXTURE §1：咖啡 £41.80 · 9 次（整数显示 £42），今天 08:12 来过。
        #expect(line.contains("咖啡铺本月 £42 · 9 次，上次是今天"))
        // 掌柜不落库。
        #expect(((try? w.context.fetchCount(FetchDescriptor<Transaction>())) ?? 0) == before)
    }

    @Test func englishStarbucksGoesToCoffee() async throws {
        let w = try KeeperWorld(lang: "en")
        let out = await w.say("Starbucks 32")
        guard let d = draft(out) else { return }
        #expect(d.shopName == "Coffee")
        #expect(d.amount == 32)
        #expect((out.keeperLine ?? "").contains("taking you to the Coffee shop"))
    }

    @Test func aaFourWaysSplitsTheBill() async throws {
        let w = try KeeperWorld()
        let out = await w.say("Nando's 96 四个人 AA")
        guard let d = draft(out) else { return }
        #expect(d.shopName == "Food")
        #expect(d.stickers.contains(.aa))
        #expect(d.aa?.total == 96)
        #expect(d.aa?.people == 4)
        #expect(d.aa?.mine == 24)
        #expect(d.aa?.iouCount == 3)
        #expect(d.signedAmount == 24)
        let line = out.keeperLine ?? ""
        #expect(line.contains("你的那份 £24.00 记进吃饭铺"))
        #expect(line.contains("3 张欠条放进钱庄"))
    }

    @Test func englishSplitFourWays() async throws {
        let w = try KeeperWorld(lang: "en")
        let out = await w.say("Nando's 96 split four ways")
        guard let d = draft(out) else { return }
        #expect(d.aa?.people == 4)
        #expect(d.aa?.mine == 24)
    }

    @Test func aaWithoutHeadcountAsksThenFills() async throws {
        let w = try KeeperWorld()
        let first = await w.say("Nando's 96 AA")
        #expect(first.followUpQuestion == KeeperCopy.howManyPeople("zh-Hans").question)
        let second = await w.say("4 个人")
        guard let d = draft(second) else { return }
        #expect(d.aa?.people == 4)
        #expect(d.aa?.mine == 24)
    }

    @Test func salaryIsIncome() async throws {
        let w = try KeeperWorld()
        let out = await w.say("工资 3200")
        guard let d = draft(out) else { return }
        #expect(d.entry == .income)
        #expect(d.incomeSource == .salary)
        #expect(d.merchant == "公司")
        #expect(d.signedAmount == -3200)
        #expect(d.ledgerEntryKind == .income)
        // FIXTURE §5：11 月进账 £3,404.20 · 3 张。
        #expect((out.keeperLine ?? "").contains("进账本月 £3,404.20 · 3 张"))
    }

    @Test func lentIsAnIOU() async throws {
        let w = try KeeperWorld()
        let out = await w.say("借给小李 200")
        guard let d = draft(out) else { return }
        #expect(d.entry == .lent)
        #expect(d.merchant == "小李")
        #expect(d.signedAmount == 200)
        #expect(d.ledgerEntryKind == .loanOut)
    }

    /// 1.1（RULINGS 第 202–204 条）：没联网时「帮 / 替 X 垫」读出 X ⇒ 走借出草稿（和 Siri 同一个函数 `SiriSentenceJudge`）。
    @Test func frontedForAPersonIsAnIOUOwedToMe() async throws {
        let w = try KeeperWorld()
        for (said, who, amount) in [("帮同事垫了 50", "同事", 50.0), ("替小王垫了 120", "小王", 120.0)] {
            let out = await w.say(said)
            guard let d = draft(out) else { return }
            #expect(d.entry == .lent, "\(said)")
            #expect(d.merchant == who, "\(said)")
            #expect(d.signedAmount == amount, "\(said)")
            #expect(d.ledgerEntryKind == .loanOut, "\(said)")
            #expect(!d.stickers.contains(.claim), "\(said)")
        }
        let en = try KeeperWorld(lang: "en")
        let out = await en.say("fronted 50 for Sam")
        guard let d = draft(out) else { return }
        #expect(d.entry == .lent && d.merchant == "Sam" && d.signedAmount == 50)
    }

    /// 1.1：「替 / 帮 X 垫付了 120」（带「付」字）改前被 1.0 收走金额、回「多少钱？」；现在和「垫了」一样读出金额、走借出。
    @Test func frontedPayForAPersonReadsTheAmount() async throws {
        let w = try KeeperWorld()
        for said in ["替小王垫付了 120", "帮小王垫付了 120", "帮忙给小王垫付了 120", "幫小王墊付了 120"] {
            let out = await w.say(said)
            guard let d = draft(out) else { return }
            #expect(d.entry == .lent, "\(said)")
            #expect(d.merchant == "小王", "\(said)")
            #expect(d.signedAmount == 120, "\(said)")
            #expect(d.ledgerEntryKind == .loanOut, "\(said)")
        }
    }

    /// 戊 1（2026-12-16 补，RULINGS 203）：没联网时「别人替你付」的句子不出草稿（1.0 的「垫」= 报销、方向记反），走「读不出就说要联网」。
    @Test func paidForYouOfflineSaysItNeedsTheCloud() async throws {
        let w = try KeeperWorld()
        for said in ["小王给我垫了 24", "同事帮我们垫了 300", "室友垫了 60", "朋友替我墊付了 50", "我老公垫的 800", "老婆替我们付了 80"] {
            let out = await w.say(said)
            #expect(out.sayText == KeeperCopy.outOfScope("zh-Hans"), "\(said) → \(out.shape)")
        }
        let en = try KeeperWorld(lang: "en")
        for said in ["Tom paid £20 for me", "Sam covered 12 for me", "My sister picked up the bill for us 80", "Tom fronted me 30"] {
            let out = await en.say(said)
            #expect(out.sayText == KeeperCopy.outOfScope("en"), "\(said) → \(out.shape)")
        }
    }

    /// 我替别人垫的、名字读得出来的，照旧走借出（和上面那族分开）；名字只读到动作之前。
    @Test func frontedNameStopsBeforeTheAction() async throws {
        let w = try KeeperWorld()
        for (said, who) in [("替同事买咖啡垫了 30", "同事"), ("帮小王买奶茶垫了 18", "小王"), ("给小王垫了 24", "小王"), ("替 Tom 垫了 30", "Tom"), ("我帮小王垫了 50", "小王")] {
            let out = await w.say(said)
            guard let d = draft(out) else { Issue.record("\(said) → \(out.shape)"); continue }
            #expect(d.entry == .lent && d.merchant == who, "\(said) → \(out.shape)")
        }
    }

    /// 句子里同时说了 AA：没联网的 AA 那条路本来就不认「别人付的」（路由先把它落成 `outOfScope`），所以也照样走「要联网」，不出草稿（2026-12-16 实测）。
    @Test func paidForYouWithAAOfflineStillNeedsTheCloud() async throws {
        let w = try KeeperWorld()
        for said in ["小王垫了 96，四个人 AA", "小王给我垫了 96，我们 4 个人 AA"] {
            let out = await w.say(said)
            #expect(out.sayText == KeeperCopy.outOfScope("zh-Hans"), "\(said) → \(out.shape)")
        }
    }

    /// 只说「垫了」、或说到公司 / 老板 / 报销 ⇒ 照旧等公司报销（贴「报销」、不是借出）。
    @Test func frontedWithoutAPersonOrForTheCompanyStaysAClaim() async throws {
        let w = try KeeperWorld()
        for said in ["我先垫了 120", "帮老板垫了 200", "帮同事垫了 50，找公司报销"] {
            let out = await w.say(said)
            guard let d = draft(out) else { return }
            #expect(d.stickers.contains(.claim), "\(said)")
            #expect(d.entry != .lent, "\(said)")
        }
        let en = try KeeperWorld(lang: "en")
        guard let d = draft(await en.say("fronted 50 for work")) else { return }
        #expect(d.stickers.contains(.claim) && d.entry != .lent)
    }

    @Test func borrowedIsAnIOUTheOtherWay() async throws {
        let w = try KeeperWorld()
        let out = await w.say("问小王借了 500")
        guard let d = draft(out) else { return }
        #expect(d.entry == .borrowed)
        #expect(d.merchant == "小王")
        #expect(d.signedAmount == -500)
        #expect(d.ledgerEntryKind == .loanOut)
    }

    @Test func repaidFindsTheOnlyPersonIOwe() async throws {
        let w = try KeeperWorld()
        let out = await w.say("还了 200")
        guard let d = draft(out) else { return }
        // FIXTURE §5：我欠小王 £300（借 500 还了 200）——钱庄里我欠的只有他一个。
        #expect(d.entry == .repaid)
        #expect(d.merchant == "小王")
        #expect(d.signedAmount == 200)
        #expect((out.keeperLine ?? "").contains("还欠 £100.00"))
    }

    @Test func gotBackSettlesLi() async throws {
        let w = try KeeperWorld()
        let out = await w.say("小李还了我 200")
        guard let d = draft(out) else { return }
        #expect(d.entry == .gotBack)
        #expect(d.merchant == "小李")
        #expect(d.signedAmount == -200)
        #expect((out.keeperLine ?? "").contains("两清了"))
    }

    @Test func stickersFromTheSentence() async throws {
        let w = try KeeperWorld()
        let tax = await w.say("Nando's 24.5 报税")
        #expect(draft(tax)?.stickers.contains(.tax) == true)
        #expect(draft(tax)?.amount == 24.5)
        let claim = await w.say("Uber 38 公司报销")
        #expect(draft(claim)?.stickers.contains(.claim) == true)
        #expect(draft(claim)?.ledgerEntryKind == .reimbursable)
        #expect(draft(claim)?.merchant == "Uber")
        let refund = await w.say("Zara 退款 35")
        #expect(draft(refund)?.stickers.contains(.refund) == true)
        #expect(draft(refund)?.signedAmount == -35)
        #expect(draft(refund)?.shopName == "Shopping")
    }

    @Test func warrantyYearsOnANewPurchase() async throws {
        let w = try KeeperWorld()
        let out = await w.say("洗衣机 449 保两年")
        guard let d = draft(out) else { return }
        #expect(d.stickers.contains(.warranty))
        #expect(d.amount == 449)
        let years = d.warrantyUntil.map { StreetClock.calendar.dateComponents([.year], from: d.date, to: $0).year ?? 0 }
        #expect(years == 2)
    }

    @Test func ichiranIsYenFromHistory() async throws {
        let w = try KeeperWorld()
        let out = await w.say("一兰 1180")
        guard let d = draft(out) else { return }
        // FIXTURE §6：日元街 10.07 一兰 ¥1,180（吃饭铺）。
        #expect(d.currencyCode == "JPY")
        #expect(d.shopName == "Food")
        #expect((out.keeperLine ?? "").contains("日元街"))
    }

    @Test func refusalsAndPointers() async throws {
        let w = try KeeperWorld()
        #expect((await w.say("明天午饭 20")).sayText == KeeperCopy.futureDate("zh-Hans"))
        #expect((await w.say("每月房租 800")).sayText == KeeperCopy.elsewhere(.bills, "zh-Hans"))
        #expect((await w.say("今天天气怎么样")).sayText == KeeperCopy.outOfScope("zh-Hans"))
        #expect((await w.say("换成法语")).sayText == KeeperCopy.languageSwitch("zh-Hans"))
    }

    @Test func cutSettingsAreRefusedNotThrown() async throws {
        let w = try KeeperWorld()
        // 简报补充 1：1.0 的 App 锁 / 金额模糊这类键映射成一句拒绝，⛔ 不让 `.notInV7` 冒到 UI。
        #expect((await w.say("开 App 锁")).sayText == KeeperCopy.cutFeature("zh-Hans"))
        #expect((await w.say("打开金额模糊")).sayText == KeeperCopy.cutFeature("zh-Hans"))
    }

    @Test func unclearAsksThenLogs() async throws {
        let w = try KeeperWorld()
        let first = await w.say("星巴克")
        #expect(first.followUpChips == KeeperCopy.unclear("zh-Hans").chips)
        let second = await w.say("记一笔")
        #expect(second.followUpQuestion == KeeperCopy.howMuch("zh-Hans"))
        let third = await w.say("32")
        guard let d = draft(third) else { return }
        #expect(d.merchant == "星巴克")
        #expect(d.amount == 32)
        #expect(d.shopName == "Coffee")
    }

    @Test func draftFollowUpPatchesAndDismisses() async throws {
        let w = try KeeperWorld()
        _ = await w.say("星巴克 32")
        let patched = await w.say("改成 35")
        #expect(draft(patched)?.amount == 35)
        #expect(draft(patched)?.shopName == "Coffee")
        let dropped = await w.say("算了")
        #expect(dropped.sayText == KeeperCopy.draftDropped("zh-Hans"))
    }

    @Test func unavailableAndEmpty() async throws {
        let w = try KeeperWorld(available: false)
        #expect((await w.say("星巴克 32")).isUnavailable)
        #expect((await w.say("   ")).sayText == KeeperCopy.emptyPrompt("zh-Hans"))
        #expect(w.engine.turns.count == 2)
    }

    // MARK: - 问 → 15 答案块

    /// 「记了星巴克 32 之后」（03 / 08 / 13 / 15）：咖啡 £73.80 · 10 次（星巴克 7）。
    private func afterKeeperEntry(lang: String = "zh-Hans") throws -> KeeperWorld {
        let w = try KeeperWorld(lang: lang)
        try MockupFixture.seedAfterKeeperEntry(context: w.context, lang: lang)
        return w
    }

    @Test func coffeeThisMonthAnswer() async throws {
        let w = try afterKeeperEntry()
        let out = await w.say("这个月咖啡多少")
        guard let a = answer(out) else { return }
        #expect(a.k == "COFFEE · 11 月到今天")
        #expect(a.big == "£73.80")
        #expect(a.text.hasPrefix("10 张小票，星巴克 7 张。"))
        #expect(a.text.contains("这家店额度 £120 还剩 £46.20。"))
        #expect(a.receiptIDs.count == 10)
        #expect(a.chips.contains("上个月呢"))
        #expect(a.chips.contains("只看星巴克"))
        #expect(!a.text.contains("%"))
        // 上月同期（10.01 → 10.24 当天结束）的咖啡从同一份库里现算。
        let rows = (try? w.context.fetch(FetchDescriptor<Transaction>())) ?? []
        let oct = rows.filter { $0.entryKind == nil && $0.category == "Coffee" && $0.currencyCode == "GBP"
            && $0.date >= MockupFixture.date(2026, 10, 1, 0, 0) && $0.date < MockupFixture.date(2026, 10, 25, 0, 0) }
        let delta = 73.80 - oct.reduce(0) { $0 + $1.amount }
        let phrase = delta >= 0.5 ? "比上月同期多 \(KeeperMoney.whole(delta, "GBP"))"
            : (delta <= -0.5 ? "比上月同期少 \(KeeperMoney.whole(-delta, "GBP"))" : "和上月同期差不多")
        #expect(a.text.contains(phrase))
    }

    @Test func coffeeFollowUps() async throws {
        let w = try afterKeeperEntry()
        _ = await w.say("这个月咖啡多少")
        let last = await w.say("上个月呢")
        guard let a = answer(last) else { return }
        // FIXTURE §2：10 月咖啡 96 · 19。
        #expect(a.k == "COFFEE · 10 月")
        #expect(a.big == "£96.00")
        // 追问接着上一问（现在是 10 月）：FIXTURE §2「咖啡 19 张里星巴克 15」。
        let only = await w.say("只看星巴克")
        guard let b = answer(only) else { return }
        #expect(b.k == "星巴克 · 10 月")
        // 第五轮 R5A（UI-SPEC §3.24「别的币种」第 1–5 条，对所有答案卡都一样）：张数只算英镑（那一句「15 张小票」），
        // 卡上的行在英镑那 15 张后面接着别的币种的那几张（这份夹具 10 月有 1 张），所以一共 16 行。
        let rows = (try? w.context.fetch(FetchDescriptor<Transaction>())) ?? []
        let codeByID = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0.currencyCode.uppercased()) })
        let codes: [String] = b.receiptIDs.compactMap { codeByID[$0] }
        #expect(b.receiptIDs.count == 16)
        #expect(codes.prefix(15).allSatisfy { $0 == "GBP" })
        #expect(codes.dropFirst(15).allSatisfy { $0 != "GBP" })
        #expect(b.text.hasPrefix("15 张小票"))
    }

    @Test func englishCoffeeAnswer() async throws {
        let w = try afterKeeperEntry(lang: "en")
        let out = await w.say("how much coffee this month")
        guard let a = answer(out) else { return }
        #expect(a.big == "£73.80")
        #expect(a.text.hasPrefix("10 receipts, 7 of them Starbucks."))
        #expect(a.text.contains("Limit on this shop is £120, £46.20 left."))
        #expect(a.chips.contains("And last month?"))
    }

    @Test func merchantAndPeriodWithoutVerbIsAQuery() async throws {
        let w = try afterKeeperEntry()
        let out = await w.say("星巴克这个月")
        guard let a = answer(out) else { return }
        #expect(a.k.hasPrefix("星巴克"))
        #expect(a.receiptIDs.count == 7)
    }

    // MARK: - 电力

    @Test func powerAskWithoutAndWithPlan() async throws {
        let w = try KeeperWorld()
        #expect((await w.say("电力还剩多少")).sayText == KeeperCopy.noPower("zh-Hans"))
        try MockupFixture.seedPowerPlan(context: w.context)
        let out = await w.say("电力还剩多少")
        guard let a = answer(out) else { return }
        // 69 屏：剩 £318 / 1,200 · 还有 6 天 · 每天 £53 · 节奏稳。
        #expect(a.big == "£318")
        #expect(a.text == "1,200 里还剩 £318，还有 6 天，每天 £53 · 节奏稳。")
    }

    @Test func setPowerIsAProposalThenApplies() async throws {
        let w = try KeeperWorld()
        let out = await w.say("这个月电力 1200")
        guard let p = proposal(out) else { return }
        #expect(p.kind == .setPower(1200))
        #expect(p.summaryZh == "设本月电力 £1,200")
        // 本月花了 £2,097.79 − 房租 £1,200 − Netflix £15.99 = £881.80；剩 £318.20。
        #expect(p.consequences.contains("本月花了 · £881.80 · 不含房租订阅"))
        #expect(p.consequences.contains("剩 · £318.20 · 还有 6 天 · 每天 £53"))
        let record = try w.engine.apply(p, context: w.context)
        #expect(w.spy.lastPower == 1200)
        #expect(record.detailZh == "掌柜 ·「这个月电力 1200」")
    }

    @Test func removePowerNeedsAPlan() async throws {
        let w = try KeeperWorld()
        #expect((await w.say("不要电力了")).sayText == KeeperCopy.noPower("zh-Hans"))
        try MockupFixture.seedPowerPlan(context: w.context)
        let out = await w.say("不要电力了")
        #expect(proposal(out)?.kind == .removePower)
    }

    @Test func unwiredActionsThrow() async throws {
        let w = try KeeperWorld()
        let engine = KeeperEngine(model: RulesOnlyKeeperModel(), actions: UnwiredKeeperActions(), readiness: { true },
                                  clock: { MockupFixture.now }, lang: { "zh-Hans" })
        let out = await engine.handle("这个月电力 1200", context: w.context)
        guard let p = proposal(out) else { return }
        #expect(throws: KeeperUnwiredError.self) { try engine.apply(p, context: w.context) }
    }

    // MARK: - 额度 / 先问我账单

    @Test func limitsByShop() async throws {
        let w = try KeeperWorld()
        let named = await w.say("咖啡额度 120")
        #expect(proposal(named)?.kind == .setLimit(shop: "Coffee", amount: 120))
        let fresh = try KeeperWorld()
        let unnamed = await fresh.say("额度改成 150")
        #expect(unnamed.followUpQuestion == KeeperCopy.whichShop([], "zh-Hans").question)
        let picked = await fresh.say("咖啡")
        #expect(proposal(picked)?.kind == .setLimit(shop: "Coffee", amount: 150))
    }

    @Test func limitAfterAnAnswerMeansThatShop() async throws {
        let w = try afterKeeperEntry()
        _ = await w.say("这个月咖啡多少")
        let set = await w.say("额度改成 £150")
        #expect(proposal(set)?.kind == .setLimit(shop: "Coffee", amount: 150))
        let off = await w.say("这家店额度不要了")
        #expect(proposal(off)?.kind == .removeLimit(shop: "Coffee"))
        if let p = proposal(set) {
            _ = try w.engine.apply(p, context: w.context)
            #expect(w.spy.lastLimit?.shop == "Coffee")
            #expect(w.spy.lastLimit?.amount == 150)
        }
    }

    @Test func dueBillAnswerOnlyWhenDue() async throws {
        let w = try KeeperWorld()
        // 基础状态：电费 11 月这期已跳过、下一张 12.24（FIXTURE §5）⇒ 一张普通草稿。
        #expect((await w.say("电费 68")).draft != nil)
        try MockupFixture.makeBillDue(context: w.context)
        let out = await w.say("电费 68")
        guard let p = proposal(out) else { return }
        #expect(p.kind == .postDueBill(name: "电费", amount: 68))   // 夹具账单改叫「电费」（用户 11-09）
        #expect(p.consequences.contains("电力 · 不算（固定账单）"))
        _ = try w.engine.apply(p, context: w.context)
        #expect(w.spy.lastBill?.amount == 68)
    }

    // MARK: - 改 / 删 → 确认小票 → apply 写 + 回执

    @Test func deleteTheLastReceipt() async throws {
        let w = try afterKeeperEntry()
        w.engine.lastReceiptID = MockupFixture.IDs.afterStarbucks
        let out = await w.say("删掉刚才那笔")
        guard let p = proposal(out) else { return }
        #expect(p.kind == .delete(receiptID: MockupFixture.IDs.afterStarbucks))
        // 47 屏的后果单：店本月、账本那格、章、后悔了。
        #expect(p.consequences.contains("咖啡铺 · 本月变成 £41.80 · 9 次"))
        #expect(p.consequences.contains("账本 · 11.24 那格变成 £49.50 · 封不动"))
        #expect(p.consequences.contains("章 · 这张的 2 个收回"))
        let record = try w.engine.apply(p, context: w.context)
        #expect(w.transaction(MockupFixture.IDs.afterStarbucks) == nil)
        #expect(record.changeKind == .deleteReceipt)
        #expect(record.changeActor == .keeper)
        #expect(record.detailZh == "掌柜 ·「删掉刚才那笔」")
        #expect(record.undoable)
        let ops = record.undoPlan?.ops ?? []
        #expect(ops.contains { if case .restoreTransaction(let s) = $0 { return s.id == MockupFixture.IDs.afterStarbucks }; return false })
        let awards = ops.compactMap { op -> [UUID]? in if case .restoreAwards(let ids) = op { return ids }; return nil }.first
        #expect(awards?.count == 2)
        // 写入姿势：删之前取了章 id（KeeperActions.activeAwardIDs），回执的 awardIDs 带着它们。
        #expect(w.spy.calls.contains("activeAwardIDs"))
        #expect(Set(record.awardIDs) == Set(awards ?? []))
    }

    @Test func changeTheLastAmount() async throws {
        let w = try afterKeeperEntry()
        w.engine.lastReceiptID = MockupFixture.IDs.afterStarbucks
        let out = await w.say("刚才那笔改成 30")
        guard let p = proposal(out) else { return }
        #expect(p.kind == .edit(receiptID: MockupFixture.IDs.afterStarbucks, patch: ReceiptPatch(amount: 30)))
        let record = try w.engine.apply(p, context: w.context)
        #expect(w.transaction(MockupFixture.IDs.afterStarbucks)?.amount == 30)
        #expect(record.changeKind == .editAmount)
        let before = record.undoPlan?.ops.compactMap { op -> TransactionSnapshot? in
            if case .patchTransaction(let s) = op { return s }; return nil }.first
        #expect(before?.amount == 32)
    }

    @Test func stickOnTheLastReceipt() async throws {
        let w = try afterKeeperEntry()
        w.engine.lastReceiptID = MockupFixture.IDs.afterStarbucks
        let out = await w.say("这个贴税")
        guard let p = proposal(out) else { return }
        #expect(p.kind == .sticker(receiptID: MockupFixture.IDs.afterStarbucks, add: .tax))
        let record = try w.engine.apply(p, context: w.context)
        #expect(w.transaction(MockupFixture.IDs.afterStarbucks)?.isTax == true)
        #expect(record.changeKind == .addSticker)
    }

    @Test func ruleFromASentence() async throws {
        let w = try KeeperWorld()
        let out = await w.say("以后星巴克都记到咖啡")
        guard let p = proposal(out) else { return }
        #expect(p.kind == .rule(merchant: "星巴克", shop: "Coffee"))
        let record = try w.engine.apply(p, context: w.context)
        let rule = (try? w.context.fetch(FetchDescriptor<CategoryRule>()))?.first { $0.merchantKeyword == "星巴克" }
        #expect(rule?.category == "Coffee")
        #expect(rule?.isUserDefined == true)
        // 夹具里星巴克 → 咖啡本来就有一条（掌柜学的）⇒ 这次是改它，撤销 = 回到原样。
        #expect(record.changeKind == .editRule)
        #expect(record.undoPlan?.ops.contains { if case .patchRule = $0 { return true }; return false } == true)
    }

    @Test func batchRecategorize() async throws {
        let w = try KeeperWorld()
        let out = await w.say("把上个月所有 Tesco 改成吃饭")
        guard let p = proposal(out), case .batch(let count, _) = p.kind else { Issue.record("\(out.shape)"); return }
        #expect(count > 0)
        let record = try w.engine.apply(p, context: w.context)
        let rows = (try? w.context.fetch(FetchDescriptor<Transaction>())) ?? []
        let october = rows.filter { $0.merchant == "Tesco" && $0.date >= MockupFixture.date(2026, 10, 1, 0, 0)
            && $0.date < MockupFixture.date(2026, 11, 1, 0, 0) }
        #expect(october.count == count)
        #expect(october.allSatisfy { $0.category == "Food" })
        let patches = record.undoPlan?.ops.filter { if case .patchTransaction = $0 { return true }; return false } ?? []
        #expect(patches.count == count)
        #expect(record.changeKind == .editShop)
    }

    // MARK: - 禁词兜底：掌柜说的每一句都干净

    @Test func everythingTheKeeperSaysIsClean() async throws {
        let w = try afterKeeperEntry()
        try MockupFixture.seedPowerPlan(context: w.context)
        w.engine.lastReceiptID = MockupFixture.IDs.afterStarbucks
        let sentences = ["星巴克 32", "这个月咖啡多少", "上个月呢", "电力还剩多少", "这个月电力 1500", "删掉刚才那笔",
                         "工资 3200", "还了 200", "Nando's 96 四个人 AA", "开 App 锁", "今天天气怎么样", "一兰 1180"]
        for s in sentences {
            let out = await w.say(s)
            var texts: [String] = []
            switch out {
            case .draft(_, let line): texts = [line]
            case .answer(let a): texts = [a.k, a.text] + a.chips
            case .proposal(let p): texts = [p.summaryZh, p.summaryEn] + p.consequences
            case .followUp(let q, let c): texts = [q] + c
            case .say(let t): texts = [t]
            case .unavailable: texts = []
            case .present: texts = []
            }
            for t in texts where KeeperWords.containsForbidden(t) { Issue.record("「\(s)」→ 禁词：\(t)") }
            for t in texts where t.contains("%") { Issue.record("「\(s)」→ 百分比：\(t)") }
        }
    }

    // MARK: - 交接草稿 → v7 草稿

    @Test func legacyDraftConverts() throws {
        let w = try KeeperWorld()
        var legacy = TransactionDraft(amount: -35, currency: "gbp", merchant: "Zara", categoryName: "Shopping")
        legacy.taxTag = Transaction.taxRelevantTag
        let d = ReceiptDraft(legacy: legacy, context: w.context)
        #expect(d.shopID == KeeperFacts.shop(named: "Shopping", context: w.context)?.id)
        #expect(d.amount == 35)
        #expect(d.stickers == [.refund, .tax])
        #expect(d.signedAmount == -35)
        #expect(d.currencyCode == "GBP")
        #expect(d.source == ReceiptSource.shortcut)
        var loan = TransactionDraft(amount: -500, currency: "GBP", merchant: "小王", categoryName: "Bank")
        loan.entryKind = LedgerEntryKind.loanOut.rawValue
        #expect(ReceiptDraft(legacy: loan).entry == .borrowed)
        let bare = ReceiptDraft(legacy: TransactionDraft(amount: 4.6, currency: "GBP", merchant: "星巴克", categoryName: "Uncategorized"))
        #expect(bare.shopID == nil)
        #expect(bare.shopName == nil)
    }
}
