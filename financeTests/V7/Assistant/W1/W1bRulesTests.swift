//
//  W1bRulesTests.swift
//  financeTests · v7 AI 接口批 · 第四轮 W1b：没联网那条路收紧的规则（纯函数）
//
//  每收紧一条判据，两组例句：「改前办错的，现在不错了」（`fixed…`）与「改前办对的，照旧办对」（`kept…`）。
//  例句原字照审查清单 `docs/v7/ai/win/win-V7-AI-REVIEW-20261113-r2.zh-CN.md` A1 那张表、B5，对方 52 句（`win-routing-expectations-20261113.json`），
//  另加几句同族的说法。改前 / 改后的结果逐句在 docs/v7/ai/W1b-NOTES.md 第 3、4 节。
//  先红后绿：`fixed…` 那几组在基准 302b0f4d 上都会红（改前的读法就是清单说的错法，探针 `W1bProbeTests` 打过一遍）。
//

import Testing
import Foundation
@testable import finance

@Suite(.v7Serial) @MainActor
struct W1bRulesTests {

    // MARK: - 进账要有「钱进来」的形式（清单 A1 改法最后一条 ①）

    static let outgoingNotIncome = [
        "给妈妈转了 200", "昨天转了 300 给弟弟", "发红包 200", "给阿姨发工资 3000", "信用卡利息 23.5", "用工资卡付了 200",
        "payday drinks 45", "发红包给侄子 200", "给妈妈发了个红包 200", "给我妈转了 200", "credit card interest 23.5",
    ]

    @Test(arguments: outgoingNotIncome)
    func fixedMoneyGoingOutIsNotIncome(_ text: String) {
        #expect(KeeperRules.incomeSource(text) == nil, "\(text)")
        #expect(KeeperRules.moneyGoesOut(text), "\(text)")
    }

    static let stillIncome: [(String, IncomeSource)] = [
        ("工资 3200", .salary), ("利息 4.2", .interest), ("妈妈转了 200", .transfer), ("老公转了我 5000", .transfer),
        ("收到工资 3200", .salary), ("工资到账 3200", .salary), ("发工资了 3200", .salary), ("红包 200", .otherIncome),
        ("收到红包 200", .otherIncome), ("抢了个红包 8", .otherIncome), ("奖金 500", .otherIncome), ("卖了旧相机 80", .sale),
        ("salary 3200", .salary), ("got paid 3200", .salary), ("payday 3200", .salary), ("Mum sent me 50", .transfer),
        ("小王转给我 50", .transfer), ("存款利息 4.2", .interest), ("老板给我发了奖金 500", .otherIncome),
    ]

    @Test(arguments: stillIncome)
    func keptIncomeStaysIncome(_ text: String, _ source: IncomeSource) {
        #expect(KeeperRules.incomeSource(text) == source, "\(text)")
    }

    @Test func payerIsNotTheDayWord() {
        // W1a-NOTES §9：「昨天转了 300 给弟弟」改前付款人读成「昨天」—— 那句现在根本不是进账；同形的进账句付款人不带日子。
        #expect(KeeperRules.incomePayer("昨天妈妈转了我 300") == "妈妈")
        #expect(KeeperRules.incomePayer("妈妈转了 200") == "妈妈")
        #expect(KeeperRules.incomePayer("200 from Mum") == "Mum")
    }

    // MARK: - 借入不收「我 / me」（清单 A1 改法最后一条 ②）

    static let lentNotBorrowed: [(String, String)] = [
        ("小李跟我借了 200", "小李"), ("小王跟我借了 500 块", "小王"), ("Tom borrowed 50 from me", "Tom"),
        ("Sam borrowed 20 from me", "Sam"), ("小李问我借了 200", "小李"),
    ]

    @Test(arguments: lentNotBorrowed)
    func fixedSomeoneBorrowingFromMeIsALoanOut(_ text: String, _ who: String) {
        #expect(KeeperRules.borrowedFrom(text) == nil, "\(text)")
        #expect(KeeperRules.lentTo(text) == who, "\(text)")
    }

    static let stillBorrowed: [(String, String)] = [
        ("问小王借了 500", "小王"), ("小王借给我 500", "小王"), ("我欠小李 24", "小李"), ("I borrowed 50 from Tom", "Tom"),
        ("Tom lent me 50", "Tom"), ("我跟小李借了 200", "小李"),
    ]

    @Test(arguments: stillBorrowed)
    func keptBorrowingStaysBorrowing(_ text: String, _ who: String) {
        #expect(KeeperRules.borrowedFrom(text) == who, "\(text)")
        #expect(KeeperRules.lentTo(text) == nil, "\(text)")
    }

    @Test func aPronounIsNotAName() {
        // 对方第 48 句：改前读成一个叫「他」的人；现在 = 没说是谁（钱庄里那一侧只有一个人就是他，否则问「谁还的？」）。
        #expect(KeeperRules.gotBackFrom("他还了我 200") == "")
        #expect(KeeperRules.gotBackFrom("小李还了我 200") == "小李")
        #expect(KeeperRules.gotBackFrom("Li paid me back 20") == "Li")
        #expect(KeeperRules.repaidTo("还了小王 200") == "小王")
        #expect(KeeperRules.repaidTo("还了 200") == "")
    }

    // MARK: - 贴纸要指着一张、不是问句（清单 A1 改法最后一条 ③）

    static let questionsNotStickers = [
        "这个月线上花了多少", "这个月报税的小票有哪些", "Did that refund come through?", "How much did I spend online this month?",
        "刚才那张算报销吗", "这个月报销了多少",
    ]

    @Test(arguments: questionsNotStickers)
    func fixedQuestionsAreNotStickerCommands(_ text: String) {
        #expect(KeeperRules.stickerCommand(text) == nil, "\(text)")
    }

    static let stillStickers: [(String, Sticker)] = [
        ("这个贴税", .tax), ("这张贴税", .tax), ("刚才那笔报销", .claim), ("mark that as tax", .tax), ("that one is tax", .tax),
        ("这笔是线上的", .online), ("这个算线上", .online), ("这个贴报销", .claim), ("mark it as tax", .tax), ("刚才那张贴保修", .warranty),
    ]

    @Test(arguments: stillStickers)
    func keptStickerCommandsStayStickers(_ text: String, _ sticker: Sticker) {
        #expect(KeeperRules.stickerCommand(text) == sticker, "\(text)")
    }

    @Test func askingAboutAStickerIsItsOwnThing() {
        #expect(KeeperRules.asksAboutSticker("Did that refund come through?"))
        #expect(KeeperRules.asksAboutSticker("刚才那张算报销吗"))
        #expect(KeeperRules.asksAboutSticker("这个月线上花了多少") == false)      // 「这个月」不是指着一张：问账那一路
        #expect(KeeperRules.asksAboutSticker("这个贴税") == false)
    }

    // MARK: - 电力：点了店 = 额度；电力不是主语就不认（清单 A1 改法最后一条 ④）

    static let budgetNamesAShop: [(String, String)] = [
        ("咖啡预算 100", "Coffee"), ("Coffee budget 100", "Coffee"), ("不要咖啡预算了", "Coffee"), ("coffee budget left?", "Coffee"),
        ("吃饭预算 300", "Food"), ("Food budget 300", "Food"),
    ]

    @Test(arguments: budgetNamesAShop)
    func fixedABudgetThatNamesAShopIsThatShopsLimit(_ text: String, _ shop: String) {
        #expect(KeeperRules.powerWordNamesShop(text, shops: Self.shops) == shop, "\(text)")
    }

    static let powerNotTheSubject = ["power cable 9.99", "预算内买了双鞋 300", "超预算了 50", "budget airline ticket 89", "bought a power cable 9.99"]

    @Test(arguments: powerNotTheSubject)
    func fixedPowerThatIsNotTheSubjectIsNotPower(_ text: String) {
        #expect(KeeperRules.powerIsNotTheSubject(text), "\(text)")
        #expect(KeeperRules.powerWordNamesShop(text, shops: Self.shops) == nil, "\(text)")
    }

    static let stillPower = ["这个月电力 1200", "电力改成 1500", "预算 100", "每月预算 3000", "电力 1200 就行", "set the budget to 1500",
                             "power 1200 this month", "monthly budget 3000", "不要电力了", "电力还剩多少", "power left?", "how much budget is left?"]

    @Test(arguments: stillPower)
    func keptPowerSentencesStayPower(_ text: String) {
        #expect(KeeperRules.powerIsNotTheSubject(text) == false, "\(text)")
        #expect(KeeperRules.powerWordNamesShop(text, shops: Self.shops) == nil, "\(text)")
    }

    @Test func budgetRemarksAreStrippedBeforeTheSentenceGoesTo1_0() {
        #expect(KeeperRules.budgetRemarkStripped("预算内买了双鞋 300") == "买了双鞋 300")
        #expect(KeeperRules.budgetRemarkStripped("星巴克 32") == "星巴克 32")
    }

    static let shops = [KeeperRules.ShopName(canonical: "Coffee", zh: "咖啡", en: "Coffee"),
                        KeeperRules.ShopName(canonical: "Food", zh: "吃饭", en: "Food")]

    // MARK: - AA：名字里的「AA」、吃的「split」不是分摊（W1a-NOTES §9 · 对方第 46 / 47 句）

    @Test(arguments: ["AA membership 145", "banana split 6.50", "AA batteries 5", "split peas 1.2"])
    func fixedNamesThatContainAAOrSplitAreNotASplit(_ text: String) {
        #expect(KeeperRules.mentionsAA(text) == false, "\(text)")
    }

    @Test(arguments: ["Nando's 96 AA", "AA 120", "AA制 吃饭 120", "Nando's 96 四个人 AA", "Nando's 96 split four ways", "split the bill 60",
                      "Dinner 60 split with Tom and Anna", "lunch 30 split", "我在星巴克付了 32，AA", "AA，小李付的，我欠他 24", "我们平分 60",
                      "AA with Tom 30", "AA between 3 of us 90", "我们AA吧 60"])
    func keptSplitsStaySplits(_ text: String) {
        #expect(KeeperRules.mentionsAA(text), "\(text)")
    }

    @Test func merchantFallbackKeepsNamesThatContainAAOrSplit() {
        // 商户兜底剪「AA」「split」与 mentionsAA 同一个判据：改前「AA membership 145」的店读成「membership」、「banana split 6.50」读成「banana」；
        // 「AA制」改前先被剪掉「AA」、留下「制」（「制 吃饭」）。
        #expect(KeeperRules.merchantFallback("AA membership 145") == "AA membership")
        #expect(KeeperRules.merchantFallback("banana split 6.50") == "banana split")
        #expect(KeeperRules.merchantFallback("AA制 吃饭 120") == "吃饭")
        #expect(KeeperRules.merchantFallback("Nando's 96 AA") == "Nando's")
    }

    @Test func peopleCountDoesNotEatRenminbi() {
        // 改前「200 人民币」被切出「00 人」：人数读成 0、剪完商户是「火锅 民币」。
        #expect(KeeperRules.peopleCount("火锅 200 人民币") == nil)
        #expect(KeeperRules.strippingPeopleCount("火锅 200 人民币") == "火锅 200 人民币")
        #expect(KeeperRules.peopleCount("Nando's 96 四个人 AA") == 4)
        #expect(KeeperRules.peopleCount("4 人 AA 120") == 4)
    }

    // MARK: - 「还……」（清单 B5）与「帮我 / 替我 + 付 / 垫」

    static let fixedNotNamedRepay = ["还买了水 3 块", "还吃了碗面 18", "还房贷 5000", "还信用卡 2000", "还花呗 300", "还车贷 2000",
                                      "还喝了杯奶茶 18", "还打了车 25", "还交了电费 68", "我在星巴克付了 32，AA"]

    @Test(arguments: fixedNotNamedRepay)
    func fixedTheseNoLongerNeedTheCloud(_ text: String) {
        #expect(KeeperIOUPhrases.needsTools(text) == false, "\(text)")
    }

    static let fixedSomeoneElsePaid = ["小李帮我垫了 24", "小李帮我付了 24", "小李替我付了午饭 30", "帮我垫了 24", "我妈帮我付了房租 800"]

    @Test(arguments: fixedSomeoneElsePaid)
    func fixedSomeoneElsePayingForMeIsTheirs(_ text: String) {
        #expect(KeeperIOUPhrases.needsTools(text), "\(text)")
    }

    static let stillNeedsTools = ["还小王 100", "还王明 100", "先还小王 100", "还清小王 300", "还阿明 24", "还Sam 20", "还妈妈 200",
                                  "AA，小李付的，我欠他 24", "I owe Li 24", "我妈付的 AA 120", "我们AA，小李付的", "Pay Wang back 100",
                                  "This month's Tesco → Grocery", "半夜 1 点记的账算哪天"]

    @Test(arguments: stillNeedsTools)
    func keptNamedRepaysStillNeedTheCloud(_ text: String) {
        #expect(KeeperIOUPhrases.needsTools(text), "\(text)")
    }

    static let stillLocal = ["还了 200", "还了小王 200", "还给小王 200", "小李还了我 200", "我帮小李付了 24", "还有咖啡 3", "星巴克 32", "我欠小李 24"]

    @Test(arguments: stillLocal)
    func keptLocalSentencesStayLocal(_ text: String) {
        #expect(KeeperIOUPhrases.needsTools(text) == false, "\(text)")
    }

    // MARK: - 钱庄问句：问怎么办 / 请掌柜记一笔不算（清单 A1「怎么记工资？」「How do I add a savings goal?」「Can you log that I lent Tom 50?」）

    static let lexicon = KeeperBankLexicon(people: ["阿明", "小周", "Sam", "小李", "小王"], claimMerchants: ["Uber"], goals: ["日本机票", "应急"])

    @Test(arguments: ["怎么记工资？", "How do I add a savings goal?", "Can you log that I lent Tom 50?", "how to add a goal", "怎么设金库目标"])
    func fixedHowToAndLogRequestsAreNotBankQuestions(_ text: String) {
        #expect(KeeperBankRules.parse(text, lexicon: { Self.lexicon }) == nil, "\(text)")
    }

    @Test(arguments: ["钱庄怎么样", "阿明还欠我多少", "还有多少没报", "金库有多少", "这个月进账多少", "工资什么时候到", "Who owes me"])
    func keptBankQuestionsStayBankQuestions(_ text: String) {
        #expect(KeeperBankRules.parse(text, lexicon: { Self.lexicon }) != nil, "\(text)")
    }

    // MARK: - 日子

    static let now = MockupFixture.now          // 2026-11-24 周二 09:41

    @Test func namedDaysAreReadBeforeTheSentenceGoesTo1_0() {
        func day(_ s: String) -> String? { KeeperRules.namedDay(s, now: Self.now, rollBack: false)?.dayKey }
        #expect(day("Tesco 12.40 on the 8th") == "2026-11-08")
        #expect(day("8号在 Tesco 花了 32") == "2026-11-08")
        #expect(day("11 月 8 号星巴克 32") == "2026-11-08")
        #expect(day("11月8日 星巴克 32") == "2026-11-08")
        #expect(day("8日 Tesco 32") == "2026-11-08")
        #expect(day("the 8th Tesco 12.40") == "2026-11-08")
        #expect(day("Nov 8 Tesco 12.40") == "2026-11-08")
        #expect(day("8 Nov Tesco 12.40") == "2026-11-08")
        #expect(day("上个月 8 号买了什么") == "2026-10-08")
        #expect(day("上个月8号买了什么") == "2026-10-08")
        #expect(day("去年 11 月 8 号买了什么") == "2025-11-08")
        // 晚于今天：记账不猜（nil）；问「那天买了什么」的照 dayRequest 的老规矩退到上个月 / 去年。
        #expect(day("28号 星巴克 32") == nil)
        #expect(day("这个月 28 号 星巴克 32") == nil)
        #expect(KeeperRules.namedDay("28号 星巴克 32", now: Self.now, rollBack: true)?.dayKey == "2026-10-28")
        // 不是日子的「号 / 日」、月份名长在别的词里的。
        for s in ["8号线地铁 3", "3 号楼 2", "1日游 300", "5号电池 3", "拉面 1200 日元", "Mars 1.5", "May 1.5", "星巴克 32"] {
            #expect(day(s) == nil, "\(s)")
        }
        #expect(KeeperRules.namedDay("8号在 Tesco 花了 32", now: Self.now, rollBack: false)?.remainder == "在 Tesco 花了 32")
        #expect(KeeperRules.namedDay("Tesco 12.40 on the 8th", now: Self.now, rollBack: false)?.remainder == "Tesco 12.40")
    }

    @Test func lastWeekMeansTheCalendarWeekInChinese() throws {
        // 1.0 读「上周三」= 严格早于今天的最近一个周三：周四说会落到本周三。中文「上周三」是上一个日历周（周一起）的周三。
        let thursday = try #require(StreetClock.calendar.date(byAdding: .day, value: 2, to: Self.now))   // 2026-11-26 周四
        let said = LedgerSentenceRules.dayPrior("上周三星巴克 32")
        let fixed = KeeperRules.calendarLastWeek(said.day, said: "上周三星巴克 32", now: thursday)
        #expect(StreetClock.dayKey(LedgerSentenceRules.date(for: said.day, today: thursday, calendar: StreetClock.calendar)) == "2026-11-25")
        #expect(StreetClock.dayKey(LedgerSentenceRules.date(for: fixed, today: thursday, calendar: StreetClock.calendar)) == "2026-11-18")
        // 周二说（稿图那天）两种读法一样；英文 last Wednesday 照 1.0；上周日也一样。
        let tuesday = KeeperRules.calendarLastWeek(LedgerSentenceRules.dayPrior("上周三星巴克 32").day, said: "上周三星巴克 32", now: Self.now)
        #expect(StreetClock.dayKey(LedgerSentenceRules.date(for: tuesday, today: Self.now, calendar: StreetClock.calendar)) == "2026-11-18")
        let english = LedgerSentenceRules.dayPrior("last Wednesday coffee 3").day
        #expect(KeeperRules.calendarLastWeek(english, said: "last Wednesday coffee 3", now: thursday) == english)
    }

    @Test func futureWordsThatModifyAThingAreStripped() {
        #expect(KeeperRules.futureModifierStripped("买了下周的火车票 45") == "买了火车票 45")
        #expect(KeeperRules.futureModifierStripped("明天的电影票 30") == "电影票 30")
        #expect(KeeperRules.futureModifierStripped("next week's train ticket 45") == "train ticket 45")
        #expect(KeeperRules.futureModifierStripped("明天午饭 20") == nil)          // 没有「X 的 + 东西」：照旧「还没发生」
    }

    @Test func spelledOutDaysBecomeWhat1_0Reads() {
        #expect(KeeperRules.spelledOutDaysNormalized("Sat dinner 45") == "Saturday dinner 45")
        #expect(KeeperRules.spelledOutDaysNormalized("two days ago lunch 12") == "2 days ago lunch 12")
        #expect(KeeperRules.spelledOutDaysNormalized("dinner on sat 45") == "dinner on Saturday 45")
        for s in ["Sun 1.2", "sat in traffic 5", "Monzo top up 20", "wedding gift 50"] {
            #expect(KeeperRules.spelledOutDaysNormalized(s) == s, "\(s)")
        }
    }

    // MARK: - 追问

    @Test func cancelIsTheWholeSentence() {
        for s in ["算了", "不要了", "算了吧", "取消", "cancel", "never mind", "Nope"] { #expect(KeeperRules.isCancel(s), "\(s)") }
        for s in ["算了，记 30", "小王", "打车 15", "不要电力了"] { #expect(KeeperRules.isCancel(s) == false, "\(s)") }
    }

    @Test func aBareAmountAnswersHowMuch() {
        for s in ["15", "15 块", "£15", "大概 30 吧", "it was 15", "十五块"] { #expect(KeeperRules.isBareAmount(s), "\(s)") }
        for s in ["打车 15", "星巴克 32", "Coffee 3.5", "15 打车"] { #expect(KeeperRules.isBareAmount(s) == false, "\(s)") }
    }

    @Test func queriesTheEngineCannotFilter() {
        #expect(KeeperRules.namesWeekday("上周三花了多少"))
        #expect(KeeperRules.namesWeekday("上周花了多少") == false)
        #expect(KeeperRules.namesWeekday("周末花了多少") == false)
        #expect(KeeperRules.asksOnlineFilter("这个月线上花了多少"))
        #expect(KeeperRules.asksOnlineFilter("这个月咖啡多少") == false)
        #expect(KeeperRules.saysYenKanji("拉面 1200 円"))
        #expect(KeeperRules.saysYenKanji("拉面 1200 日元") == false)
    }
}
