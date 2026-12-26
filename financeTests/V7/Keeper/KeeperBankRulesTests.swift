//
//  KeeperBankRulesTests.swift
//  financeTests · v7 掌柜（R2 修轮：问账接钱庄读口）
//
//  `KeeperBankRules` 的纯判据（零库、零模型）：一句话落到哪一种钱庄问话、哪些句子⛔ 不许被抢（记一笔、问花掉、电力 / 额度）。
//  名字表照 MockupFixture 的钱庄（FIXTURE §5）：中文稿 阿明 / 小周 / Sam / 小李 / 小王，英文稿 Ming / Zhou / Sam / Li / Wang。
//

import Testing
import Foundation
@testable import finance

@Suite(.v7Serial)
struct KeeperBankRulesTests {

    static let zhLex = KeeperBankLexicon(people: ["小王", "小李", "阿明", "小周", "Sam"], claimMerchants: ["Uber"],
                                         goals: ["日本机票", "应急"])
    static let enLex = KeeperBankLexicon(people: ["Wang", "Li", "Ming", "Zhou", "Sam"], claimMerchants: ["Uber"],
                                         goals: ["Japan flights", "Emergency"])

    private func zh(_ text: String) -> KeeperBankAsk? { KeeperBankRules.parse(text, lexicon: { Self.zhLex }) }
    private func en(_ text: String) -> KeeperBankAsk? { KeeperBankRules.parse(text, lexicon: { Self.enLex }) }

    // MARK: - 欠条

    @Test func iouByNameChinese() {
        #expect(zh("阿明还欠我多少") == .iouPerson(name: "阿明", side: .owedToMe))
        #expect(zh("我欠小王多少") == .iouPerson(name: "小王", side: .iOwe))
        #expect(zh("我还欠小王多少钱") == .iouPerson(name: "小王", side: .iOwe))
        #expect(zh("小李还了吗") == .iouPerson(name: "小李", side: nil))
        #expect(zh("借给小李的钱还了吗") == .iouPerson(name: "小李", side: .owedToMe))
        #expect(zh("Sam 还欠我多少") == .iouPerson(name: "Sam", side: .owedToMe))
    }

    @Test func iouByNameEnglish() {
        #expect(en("How much does Ming owe me?") == .iouPerson(name: "Ming", side: .owedToMe))
        #expect(en("How much do I owe Wang?") == .iouPerson(name: "Wang", side: .iOwe))
        #expect(en("has Li paid me back") == .iouPerson(name: "Li", side: .owedToMe))
    }

    /// 查无此人：切出一个账上没有的名字 ⇒ 如实说没有（⛔ 不猜成账上最像的「小王」）。
    @Test func unknownPersonIsNotGuessed() {
        #expect(zh("老王还欠我多少") == .iouUnknown(name: "老王"))
        #expect(zh("这个月老王欠我多少") == .iouUnknown(name: "老王"))
        #expect(zh("我欠老张多少") == .iouUnknown(name: "老张"))
        #expect(en("How much does Bob owe me?") == .iouUnknown(name: "Bob"))
        // 「Li」按整词认，「Lily」不是 Li。
        #expect(en("How much does Lily owe me?") == .iouUnknown(name: "Lily"))
    }

    @Test func iouTotalsBothLanguages() {
        #expect(zh("我欠谁") == .iouTotals(side: .iOwe))
        #expect(zh("谁还欠我钱") == .iouTotals(side: .owedToMe))
        #expect(zh("别人欠我多少") == .iouTotals(side: .owedToMe))
        #expect(zh("欠条") == .iouTotals(side: nil))
        #expect(en("Who owes me?") == .iouTotals(side: .owedToMe))
        #expect(en("Who do I owe?") == .iouTotals(side: .iOwe))
        #expect(en("IOUs") == .iouTotals(side: nil))
    }

    @Test func iouFlowThisPeriod() {
        #expect(zh("这个月收回多少") == .iouFlow(moneyIn: true, period: .thisPeriod))
        #expect(zh("这个月还了多少") == .iouFlow(moneyIn: false, period: .thisPeriod))
        #expect(zh("上个月收回多少") == .iouFlow(moneyIn: true, period: .lastPeriod))
    }

    // MARK: - 报销

    @Test func claimsBothLanguages() {
        #expect(zh("还有多少没报") == .claims(merchant: nil))
        #expect(zh("报销还有多少没到账") == .claims(merchant: nil))
        #expect(zh("Uber 报销到了吗") == .claims(merchant: "Uber"))
        // 20 屏报销那一栏的「谁」是公司。
        #expect(zh("公司还欠我多少") == .claims(merchant: nil))
        #expect(en("What's still to be reimbursed?") == .claims(merchant: nil))
        #expect(en("Any claims outstanding?") == .claims(merchant: nil))
    }

    // MARK: - 金库

    @Test func vaultBothLanguages() {
        #expect(zh("金库有多少") == .vault(goal: nil, period: nil, wantsLeft: false))
        #expect(zh("存了多少钱") == .vault(goal: nil, period: nil, wantsLeft: false))
        #expect(zh("这个月存了多少") == .vault(goal: nil, period: .thisPeriod, wantsLeft: false))
        #expect(zh("日本机票还差多少") == .vault(goal: "日本机票", period: nil, wantsLeft: true))
        #expect(zh("日本机票存了多少") == .vault(goal: "日本机票", period: nil, wantsLeft: false))
        #expect(en("How much is in the vault?") == .vault(goal: nil, period: nil, wantsLeft: false))
        #expect(en("How much have I saved?") == .vault(goal: nil, period: nil, wantsLeft: false))
        #expect(en("Japan flights: how much left?") == .vault(goal: "Japan flights", period: nil, wantsLeft: true))
    }

    // MARK: - 进账

    @Test func incomeBothLanguages() {
        #expect(zh("这个月进账多少") == .income(source: nil, period: .thisPeriod))
        #expect(zh("上个月工资多少") == .income(source: .salary, period: .lastPeriod))
        #expect(zh("利息多少") == .income(source: .interest, period: .thisPeriod))
        #expect(zh("工资什么时候到") == .nextPayday)
        #expect(en("How much income this month?") == .income(source: nil, period: .thisPeriod))
        #expect(en("What was my salary last month?") == .income(source: .salary, period: .lastPeriod))
        #expect(en("When's payday?") == .nextPayday)
        #expect(en("How much did I get paid this month?") == .income(source: .salary, period: .thisPeriod))
        #expect(zh("工资到了没") == .income(source: .salary, period: .thisPeriod))
        #expect(zh("今年进账多少") == .income(source: nil, period: .thisYear))
    }

    @Test func bankOverview() {
        #expect(zh("钱庄怎么样") == .overview)
        #expect(en("What's in the bank?") == .overview)
    }

    // MARK: - ⛔ 不许抢的

    /// 记一笔（带金额的陈述句）、问花掉、电力 / 额度、闲话：一律交回掌柜原来的路。
    @Test func statementsAndSpendingQuestionsPassThrough() {
        let zhLeave = ["工资 3200", "还了 200", "借给小李 200", "小李还了我 200", "问小王借了 500", "Uber 38 公司报销",
                       "这个贴报销", "星巴克 32", "这个月吃饭花了多少", "这个月咖啡多少", "这个月咖啡喝了多少",
                       "电力还剩多少", "额度还差多少", "这个月电力 1200", "工资花了多少", "今天天气怎么样", "上个月呢",
                       "只看星巴克", "删掉刚才那笔", "以后星巴克都记到咖啡"]
        for s in zhLeave where zh(s) != nil { Issue.record("「\(s)」被当成钱庄问话：\(String(describing: zh(s)))") }
        let enLeave = ["lent Li 200", "Ming paid me back 24", "paid Wang back 300", "salary 3200",
                       "how much coffee this month", "how much did I spend on food this month", "power left?",
                       "Starbucks 32", "Nando's 96 split four ways"]
        for s in enLeave where en(s) != nil { Issue.record("\"\(s)\" was taken as a bank question: \(String(describing: en(s)))") }
    }

    /// 前两道闸没过的句子，⛔ 不读库（`lexicon` 一次都不调）。
    @Test func lexiconIsOnlyReadWhenNeeded() {
        var reads = 0
        let lex = { () -> KeeperBankLexicon in reads += 1; return Self.zhLex }
        _ = KeeperBankRules.parse("星巴克 32", lexicon: lex)
        _ = KeeperBankRules.parse("今天天气怎么样", lexicon: lex)
        _ = KeeperBankRules.parse("电力还剩多少", lexicon: lex)
        #expect(reads == 0)
        _ = KeeperBankRules.parse("阿明还欠我多少", lexicon: lex)
        #expect(reads == 1)
    }

    // MARK: - 接着上一个钱庄答案

    @Test func followUpsKeepTheThread() {
        let lex = { Self.zhLex }
        #expect(KeeperBankRules.followUp("上个月呢", last: .income(source: nil, period: .thisPeriod), lexicon: lex)
                == .income(source: nil, period: .lastPeriod))
        #expect(KeeperBankRules.followUp("这个月呢", last: .vault(goal: nil, period: .lastPeriod, wantsLeft: false), lexicon: lex)
                == .vault(goal: nil, period: .thisPeriod, wantsLeft: false))
        // 一共存了多少 → 「上个月呢」= 上个月的存取。
        #expect(KeeperBankRules.followUp("上个月呢", last: .vault(goal: nil, period: nil, wantsLeft: false), lexicon: lex)
                == .vault(goal: nil, period: .lastPeriod, wantsLeft: false))
        #expect(KeeperBankRules.followUp("阿明呢", last: .iouTotals(side: .owedToMe), lexicon: lex)
                == .iouPerson(name: "阿明", side: nil))
        #expect(KeeperBankRules.followUp("利息呢", last: .income(source: nil, period: .lastPeriod), lexicon: lex)
                == .income(source: .interest, period: .lastPeriod))
        #expect(KeeperBankRules.followUp("应急呢", last: .vault(goal: nil, period: nil, wantsLeft: false), lexicon: lex)
                == .vault(goal: "应急", period: nil, wantsLeft: false))
        #expect(KeeperBankRules.followUp("and last month?", last: .income(source: nil, period: .thisPeriod), lexicon: { Self.enLex })
                == .income(source: nil, period: .lastPeriod))
        #expect(KeeperBankRules.followUp("上个月利息呢", last: .income(source: nil, period: .thisPeriod), lexicon: lex)
                == .income(source: .interest, period: .lastPeriod))
        // K1：欠条接「上个月呢」= 按上个月末的状态答（R2 时这里是 nil：欠条只答现在）。不是接着说的照旧不接。
        #expect(KeeperBankRules.followUp("上个月呢", last: .iouTotals(side: .owedToMe), lexicon: lex)
                == .iouTotals(side: .owedToMe, period: .lastPeriod))
        #expect(KeeperBankRules.followUp("星巴克 32", last: .income(source: nil, period: .thisPeriod), lexicon: lex) == nil)
        // 多说了别的就不是「换一样」：上一问是工资，「工资什么时候到」要交回整句重认（= 下次工资）。
        #expect(KeeperBankRules.followUp("工资什么时候到", last: .income(source: .salary, period: .lastPeriod), lexicon: lex) == nil)
        #expect(KeeperBankRules.followUp("阿明还欠我多少", last: .iouTotals(side: .owedToMe), lexicon: lex) == nil)
    }

    // MARK: - K1：按时段问欠条 / 报销、点名的月份

    /// 点名问人、合计、报销带了时段 = 按那个时段末的状态答；金库 / 进账 / 收回认「10 月」「十月」这种点名的月份。
    @Test func periodsOnIOUsClaimsAndNamedMonthsChinese() {
        #expect(zh("上个月阿明欠我多少") == .iouPerson(name: "阿明", side: .owedToMe, period: .lastPeriod))
        #expect(zh("上个月谁欠我钱") == .iouTotals(side: .owedToMe, period: .lastPeriod))
        #expect(zh("上个月还有多少没报") == .claims(merchant: nil, period: .lastPeriod))
        #expect(zh("10 月金库存了多少") == .vault(goal: nil, period: .month(10), wantsLeft: false))
        #expect(zh("十月进账多少") == .income(source: nil, period: .month(10)))
        #expect(zh("去年 12 月进账多少") == .income(source: nil, period: .month(12, lastYear: true)))
        #expect(zh("10 月收回多少") == .iouFlow(moneyIn: true, period: .month(10)))
        // 认不出时段照旧答现在：没说时段 = nil；「近 3 个月」是 1.0 的相对时段（不是 3 月）；点到哪一天的不认月份。
        #expect(zh("阿明还欠我多少") == .iouPerson(name: "阿明", side: .owedToMe, period: nil))
        #expect(zh("近 3 个月进账多少") == .income(source: nil, period: .relative(.last3Months)))
        #expect(zh("10 月 20 号收回多少") == .iouFlow(moneyIn: true, period: .thisPeriod))
        // 查无此人不管时段（账上根本没有这个人）。
        #expect(zh("上个月老王欠我多少") == .iouUnknown(name: "老王"))
    }

    @Test func periodsOnIOUsClaimsAndNamedMonthsEnglish() {
        #expect(en("How much did Ming owe me last month?") == .iouPerson(name: "Ming", side: .owedToMe, period: .lastPeriod))
        #expect(en("Who owed me at the end of last month?") == .iouTotals(side: .owedToMe, period: .lastPeriod))
        #expect(en("Which claims were outstanding last month?") == .claims(merchant: nil, period: .lastPeriod))
        #expect(en("How much went into the vault in October?") == .vault(goal: nil, period: .month(10), wantsLeft: false))
        #expect(en("Income in May?") == .income(source: nil, period: .month(5)))
        // 英文月名要带介词才算月份：叫 Jan 的人、句首的 May 都不是。
        #expect(en("How much does Jan owe me?") == .iouUnknown(name: "Jan"))
        #expect(KeeperBankRules.namedMonth(in: "May I see my IOUs?") == nil)
        let oct = KeeperBankRules.namedMonth(in: "how much did I save in Oct")
        #expect(oct?.month == 10)
        #expect(oct?.lastYear == false)
    }

    /// 「上个月呢」接着欠条点名 / 报销换成按上个月末答，「这个月呢」换回现在；「10 月呢」「And October?」只点一个月；
    /// 换人沿用上一问的时段。
    @Test func followUpsCarryPeriodsToIOUsAndClaims() {
        let lex = { Self.zhLex }
        #expect(KeeperBankRules.followUp("上个月呢", last: .iouPerson(name: "阿明", side: .owedToMe), lexicon: lex)
                == .iouPerson(name: "阿明", side: .owedToMe, period: .lastPeriod))
        #expect(KeeperBankRules.followUp("上个月呢", last: .claims(merchant: nil), lexicon: lex)
                == .claims(merchant: nil, period: .lastPeriod))
        #expect(KeeperBankRules.followUp("这个月呢", last: .iouPerson(name: "阿明", side: .owedToMe, period: .lastPeriod), lexicon: lex)
                == .iouPerson(name: "阿明", side: .owedToMe, period: .thisPeriod))
        #expect(KeeperBankRules.followUp("10 月呢", last: .vault(goal: nil, period: .thisPeriod, wantsLeft: false), lexicon: lex)
                == .vault(goal: nil, period: .month(10), wantsLeft: false))
        #expect(KeeperBankRules.followUp("阿明呢", last: .iouTotals(side: .owedToMe, period: .lastPeriod), lexicon: lex)
                == .iouPerson(name: "阿明", side: nil, period: .lastPeriod))
        // 查无此人、某一个目标没有时段可换。
        #expect(KeeperBankRules.followUp("上个月呢", last: .iouUnknown(name: "老王"), lexicon: lex) == nil)
        #expect(KeeperBankRules.followUp("上个月呢", last: .vault(goal: "日本机票", period: nil, wantsLeft: true), lexicon: lex) == nil)

        let enLex = { Self.enLex }
        #expect(KeeperBankRules.followUp("and last month?", last: .claims(merchant: nil), lexicon: enLex)
                == .claims(merchant: nil, period: .lastPeriod))
        #expect(KeeperBankRules.followUp("And October?", last: .income(source: nil, period: .thisPeriod), lexicon: enLex)
                == .income(source: nil, period: .month(10)))
        // 账上有人叫 June：「June?」是换人，⛔ 不是 6 月。
        let withJune = { KeeperBankLexicon(people: ["June", "Ming"], claimMerchants: [], goals: []) }
        #expect(KeeperBankRules.followUp("June?", last: .iouTotals(side: .owedToMe), lexicon: withJune)
                == .iouPerson(name: "June", side: nil, period: nil))
    }
}
