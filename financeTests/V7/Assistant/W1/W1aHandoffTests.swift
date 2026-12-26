//
//  W1aHandoffTests.swift
//  financeTests · v7 AI 接口批 · 第四轮 W1a：放手的闸（`KeeperHandoff`，纯函数）
//  第四轮 W14（RULINGS H4-104「只砍抽取快路」）：改前断言「交引擎 · plain」的地方一律改成 `.tools(.notKept)`（放手的条件一条没中、照旧不是放手的那几种理由；走的路从引擎变工具循环）。
//
//  ① 该放手的：审查清单 A1 那张表、A2、B5、B2 的原句（中英），逐句钉放手的理由；
//  ② 留给规则的那一小撮（RULINGS H1-78）：撤销、不带别的日子的收摊、电力 / 额度的精确句式、钱庄 / 订阅的原样问句、接上一句；
//  ③ 都不是 ⇒ 照旧交引擎（单句「商户 + 金额」，最多带今天 / 昨天 / 前天；简单的改）；
//  ④ 几个容易判反的边：「这个月报销了多少」（钱庄认得、问的却是到账）、「怎么记工资」（钱庄认得、问的却是怎么办）、
//    「把 11 月 8 号的摊补收了」（收摊带了别的日子）、草稿卡挂着时「这个贴报销」（接上一句压过方向词）。
//

import Testing
import Foundation
@testable import finance

@Suite(.v7Serial) @MainActor
struct W1aHandoffTests {

    /// 稿图数据集里钱庄的名字（`MockupBuilder`：阿明 / 小周 / Sam / 小李 / 小王；报销 Uber；金库 日本机票 / 应急）。
    static let lexicon = KeeperBankLexicon(people: ["阿明", "小周", "Sam", "小李", "小王"], claimMerchants: ["Uber"],
                                           goals: ["日本机票", "应急"])
    static let facts = KeeperHandoff.Facts(lexicon: { W1aHandoffTests.lexicon })

    // MARK: ① 该放手的（编号同 W1a-NOTES 的逐条表）

    static let handOff: [(String, KeeperHandoff.Reason)] = [
        ("给妈妈转了 200", .direction), ("昨天转了 300 给弟弟", .direction), ("发红包 200", .direction),
        ("给阿姨发工资 3000", .direction), ("信用卡利息 23.5", .direction), ("用工资卡付了 200", .direction),
        ("payday drinks 45", .direction), ("小李跟我借了 200", .direction), ("Tom borrowed 50 from me", .direction),
        ("got 20 back from Amazon", .direction), ("这个月线上花了多少", .date), ("这个月报销了多少", .direction),
        ("这个月报税的小票有哪些", .date), ("Did that refund come through?", .direction),
        ("Tesco 12.40 on the 8th", .date), ("8号在 Tesco 花了 32", .date), ("买了下周的火车票 45", .date),
        ("上周三星巴克 32", .date), ("午饭 15，咖啡 3.5", .numbers), ("Can you log that I lent Tom 50?", .direction),
        ("怎么记工资？", .direction), ("How do I add a savings goal?", .question), ("把 11 月 8 号的摊补收了", .date),
        // A2
        ("10 月花了多少", .date), ("最近一周花了多少", .date), ("前天花了多少", .question),
        ("How much did I spend on the 8th", .date), ("这个月平均每天花多少", .date), ("上周三花了多少", .date),
        ("今年 3 月花了多少", .date), ("上个月 8 号买了什么", .date),
        // B5（第四轮 W1b 改过：`KeeperIOUPhrases.namedRepay` 不再收「还 + 又那类动词 / 贷款 / 卡」⇒ 还房贷 / 还信用卡照方向词「还」放手；
        // 「还买了水」「还吃了碗面」不再放手（挪到下面 ③ —— W1a 时是 .phrase）；「帮我垫了」算别人付的 ⇒ .phrase（W1a 时是 .direction））
        ("还房贷 5000", .direction), ("还信用卡 2000", .direction), ("还花呗 300", .direction),
        ("小李帮我垫了 24", .phrase),
        // B2
        ("怎么设置预算", .question),
        // 换几种说法
        ("和小王吃饭 80", .person), ("lunch with Tom 15", .person), ("给我妈买了束花 30", .person),
        ("Sam 32", .person), ("电力从 1000 改成 1200", .numbers), ("每个月房租 800", .date),
        ("退了一件衬衫 25", .direction), ("Oyster top up 20", .direction), ("教我记一笔", .question),
        ("AA，小李付的，我欠他 24", .phrase), ("I owe Li 24", .phrase),
    ]

    @Test(arguments: handOff)
    func handsOff(_ said: String, _ reason: KeeperHandoff.Reason) {
        #expect(KeeperHandoff.route(said, facts: Self.facts) == .tools(reason), "\(said)")
    }

    // MARK: ② 留给规则的那一小撮

    static let kept: [(String, KeeperHandoff.Keep)] = [
        ("撤销", .undo), ("撤销刚才那笔", .undo), ("undo", .undo),
        ("收摊", .closeDay), ("帮我收摊", .closeDay), ("今天收摊吧", .closeDay), ("把昨天的补收了", .closeDay), ("close up", .closeDay),
        // 电力 / 额度的精确句式（设 / 撤 / 问；中英）
        ("这个月电力 1200", .budget), ("电力改成 1500", .budget), ("预算 100", .budget), ("每月预算 3000", .budget),
        ("power 1200 this month", .budget), ("set the budget to 1500", .budget), ("monthly budget 3000", .budget),
        ("不要电力了", .budget), ("电力不要了", .budget), ("remove the budget", .budget), ("power off", .budget),
        ("电力还剩多少", .budget), ("预算还有多少", .budget), ("power left?", .budget), ("how much budget is left?", .budget),
        ("咖啡额度 120", .budget), ("额度改成 £150", .budget), ("这家店额度改成 150", .budget), ("Coffee limit 120", .budget),
        ("Set limit to £150", .budget), ("set the coffee limit to 120", .budget), ("取消咖啡的额度", .budget), ("remove the coffee limit", .budget),
        // 钱庄的原样问句（用户 11-14 定：整句等于 App 印出来的那几句 —— 钱庄答案卡的追问贴纸、聊天空页例句；W1b-NOTES 第 14.1 节）
        ("谁还欠我钱", .bank), ("我还欠谁钱", .bank), ("我欠谁", .bank), ("还有多少没报", .bank), ("金库有多少", .bank),
        ("日本机票还差多少", .bank), ("这个月进账多少", .bank), ("Who owes me", .bank), ("Who do I owe?", .bank),
        // 订阅的原样问句（第四轮 W14 第四件 · RULINGS H4-105：同钱庄，整句等于 App 印出来的那几句 —— 今天是聊天空页例句里的那一句）。
        // 「怎么取消订阅」「我有个优惠码」「When does my subscription renew?」改前也留在这里（F8-44），现在联网时交工具循环（见 W14SubscriptionAskTests）。
        ("订阅到哪天", .subscription), ("My subscription", .subscription), ("订阅到哪天？", .subscription), ("my subscription.", .subscription),
    ]

    @Test(arguments: kept)
    func keepsForTheEngine(_ said: String, _ keep: KeeperHandoff.Keep) {
        #expect(KeeperHandoff.route(said, facts: Self.facts) == .engine(keep), "\(said)")
    }

    // MARK: ③ 都不是 ⇒ W14 起交工具循环（理由 notKept）

    static let plain = [
        "星巴克 32", "昨天星巴克 32", "前天打车 23", "Starbucks 32", "早上那杯拿铁 4.6 帮我记上", "Nando's 96 四个人 AA",
        "Nando's 96 split four ways", "刚才那笔改成 23", "洗衣机 3000 保两年", "火锅 200 元", "咖啡预算 100", "Coffee budget 100",
        "power cable 9.99", "预算内买了双鞋 300",
        // 第四轮 W1b：「还买了水 3 块」「还吃了碗面 18」的「还」是「又」⇒ 不再放手（W1a 时是 .phrase）。
        // 「拉面 ¥1200」挪到 W1bHandoffTests（点了别的币种 ⇒ 放手，理由 .currency；W1a 时在这里）。
        "还买了水 3 块", "还吃了碗面 18",
    ]

    @Test(arguments: plain)
    func plainNowGoesToTheToolLoop(_ said: String) {
        #expect(KeeperHandoff.route(said, facts: Self.facts) == .tools(.notKept), "\(said)")
    }

    /// 第四轮 W1b · WIN-028 二：一个像钱的数都没有、又不在那一小撮里 ⇒ 交工具循环（理由 `.noAmount`）。这几句 W1a 时在上面 ③ 里（交引擎）。
    static let noAmount = ["刚才那笔是昨天的", "以后星巴克都记到咖啡", "看趋势", "洗衣机保两年", "这个贴税", "算了", "帮我看看这个", "那张是昨天的"]

    @Test(arguments: noAmount)
    func noMoneyNumberGoesToTheToolLoop(_ said: String) {
        #expect(KeeperHandoff.route(said, facts: Self.facts) == .tools(.noAmount), "\(said)")
    }

    // MARK: ④ 容易判反的边

    @Test func continuingTheEnginesThreadBeatsEveryTrigger() {
        let facts = KeeperHandoff.Facts(continuesThread: true, lexicon: { Self.lexicon })
        // 「上个月呢」本身是问句、「这个贴报销」带方向词 —— 引擎手里有上一问 / 草稿卡时都交引擎。
        for said in ["上个月呢", "这个贴报销", "只看星巴克", "是昨天的"] {
            #expect(KeeperHandoff.route(said, facts: facts) == .engine(.thread), "\(said)")
        }
        // 没有上一问时，「上个月呢」就是一句问句（交工具循环）。
        #expect(KeeperHandoff.route("上个月呢", facts: Self.facts) == .tools(.date))
    }

    @Test func bankAsksOnlyCountWhenTheBankCanAnswerThemExactly() {
        // 用户 11-14 定：整句等于印出来的那几句才算 —— 钱庄认得、答得对的说法（「上个月阿明欠我多少」）也不算了（改前算）。
        #expect(KeeperHandoff.isBankAsk("还有多少没报", lexicon: { Self.lexicon }))
        #expect(KeeperHandoff.isBankAsk("这个月报销了多少", lexicon: { Self.lexicon }) == false)
        #expect(KeeperHandoff.isBankAsk("怎么记工资？", lexicon: { Self.lexicon }) == false)
        #expect(KeeperHandoff.isBankAsk("How do I add a savings goal?", lexicon: { Self.lexicon }) == false)
        #expect(KeeperHandoff.isBankAsk("Can you log that I lent Tom 50?", lexicon: { Self.lexicon }) == false)
        #expect(KeeperHandoff.isBankAsk("前天收回多少", lexicon: { Self.lexicon }) == false)
        #expect(KeeperHandoff.isBankAsk("上个月阿明欠我多少", lexicon: { Self.lexicon }) == false)
    }

    /// W1a 时留给钱庄规则、RULINGS H4-100 之后交工具循环的几句（整句不是印出来的问法）。订阅照 F8-44 不变，不在这里。
    static let notPrinted = ["阿明还欠我多少", "Uber 报销到了吗", "公司还欠我多少", "上个月工资多少", "工资什么时候到", "10 月金库存了多少"]

    @Test(arguments: notPrinted)
    func bankAsksThatAreNotPrintedHandOff(_ said: String) {
        #expect(KeeperHandoff.route(said, facts: Self.facts).handsOff, "\(said)")
    }

    @Test func otherDaysButNotTodayYesterdayOrTheDayBefore() {
        for said in ["昨天星巴克 32", "前天打车 23", "今天午饭 15", "刚才那杯咖啡 4", "早上地铁 2.8", "yesterday Uber 12", "Pret 5 this morning"] {
            #expect(KeeperHandoff.mentionsOtherDay(said) == false, "\(said)")
        }
        for said in ["大前天打车 23", "明天的电影票 30", "周五聚餐 60", "上周三星巴克 32", "8号在 Tesco 花了 32", "11 月 8 号",
                     "Tesco 12.40 on the 8th", "last Friday 20", "3 days ago 12", "这个月咖啡", "上个月呢", "Sat dinner 45",
                     "two days ago lunch 12"] {
            #expect(KeeperHandoff.mentionsOtherDay(said), "\(said)")
        }
    }

    @Test func theToolLoopsOwnCardTakesItsFollowUps() {
        // 工具循环这一段里还摆着它提的卡：指着一张 / 改口 / 不要了 ⇒ 交回工具循环（引擎不知道那张卡）。
        let card = KeeperHandoff.Facts(toolsHoldCard: true, lexicon: { Self.lexicon })
        for said in ["那张是昨天的", "改成 35", "是昨天的", "换到吃饭", "算了", "make it 35", "cancel that", "刚才那笔改成 23"] {
            #expect(KeeperHandoff.route(said, facts: card) == .tools(.toolThread), "\(said)")
        }
        // 一句新的「商户 + 金额」不是在说那张卡（交引擎记一笔新的）；留给规则的那一小撮照旧交引擎。
        #expect(KeeperHandoff.route("Coffee 3.5", facts: card) == .tools(.notKept))
        #expect(KeeperHandoff.route("撤销", facts: card) == .engine(.undo))
        #expect(KeeperHandoff.route("电力还剩多少", facts: card) == .engine(.budget))
        // 还在等 ask_choice 的回答：12 个字以内的短回话都交回去（「3 个」「小王吧」「算了」）。
        let choice = KeeperHandoff.Facts(toolsAwaitChoice: true, lexicon: { Self.lexicon })
        for said in ["3 个", "小王吧", "算了", "second one"] {
            #expect(KeeperHandoff.route(said, facts: choice) == .tools(.toolThread), "\(said)")
        }
        // 没有工具循环的上一句时，「那张是昨天的」不带数 ⇒ 交工具循环（第四轮 W1b · WIN-028 二；W1a 时交引擎的改日子规则）。
        #expect(KeeperHandoff.route("那张是昨天的", facts: Self.facts) == .tools(.noAmount))
    }

    @Test func aNoteEditKeepsItsFreeTextOutOfTheTriggers() {
        // 备注里有「妈妈」（点了人）、「转」（方向词）、「8 号」（日子）都不算 —— 刚才那张改备注是简单的改（F5HeadlessTests 的原句）。
        // 第四轮 W1b · WIN-028 B6：只在引擎手里真有「刚才那笔」时留（`Facts.hasRecentReceipt`）；没有就照放手的条件走（见 W1bWin028Tests）。
        let facts = KeeperHandoff.Facts(lexicon: { Self.lexicon }, hasRecentReceipt: { true })
        for said in ["刚才那笔备注写上 给妈妈带的", "刚才那笔备注写上 转给弟弟的", "这张备注改成 8 号那天的聚餐"] {
            #expect(KeeperHandoff.route(said, facts: facts) == .engine(.noteEdit), "\(said)")
        }
    }

    @Test func peopleCountsAndWarrantyYearsAreNotMoney() {
        #expect(KeeperHandoff.numberCount("Nando's 96 四个人 AA") == 1)
        #expect(KeeperHandoff.numberCount("Nando's 96 split four ways") == 1)
        #expect(KeeperHandoff.numberCount("洗衣机 3000 保两年") == 1)
        #expect(KeeperHandoff.numberCount("午饭 15，咖啡 3.5") == 2)
    }

    @Test func preciseBudgetIsTheWholeSentence() {
        for said in ["咖啡预算 100", "Coffee budget 100", "power cable 9.99", "预算内买了双鞋 300", "电力从 1000 改成 1200",
                     "这个月电力 1200 吗", "speed limit fine 60"] {
            #expect(KeeperHandoff.isPreciseBudget(said) == false, "\(said)")
        }
    }
}
