//
//  W1bWin028Tests.swift
//  financeTests · v7 AI 接口批 · 第四轮 W1b 跟进二（对方 WIN-028）：闸的三处收紧 —— 都是让实现贴回 RULINGS H1-78 的原话
//  第四轮 W14（RULINGS H4-104「只砍抽取快路」）：改前断言「交引擎 · plain」的地方一律改成 `.tools(.notKept)`（放手的条件一条没中、照旧不是放手的那几种理由；走的路从引擎变工具循环）。
//  （联网时规则只留「撤销、收摊、精确句式、单句『商户 + 金额』、原样的钱庄和订阅问句（另有接话）」，「带转 / 借 / 还 / 退这类方向词的、带日期的、
//  有多个数的、别的问句，直接交给带工具的 Claude」）。失败方向照旧：拿不准的倾向放手。
//
//  一、钱庄的原样问句（RULINGS H4-100）：整句等于 App 印出来的那几句问法才留（`KeeperHandoff.isBankAsk`）——
//      对方附件里真模型第一步是帮助的 104 句一句不留；45 句查数题只留整句是印出来的那 5 句（「谁还欠我钱」2 句、「这个月进账多少」3 句）；
//      订阅照 F8-44 不变（H4-100 09:5x 更正）：订阅规则认得的照旧留，对方认错的两句在订阅规则那一头挡掉。45 句规则当场答的话照旧打出来（`W1B_BANK_OUT`）。
//      先前「只留问数 / 人 / 时间、答得到点上的」那一版留在提交 4e1ed3e6。
//  二、句里一个像钱的数都没有、又不在那一小撮里 ⇒ 交工具循环（新理由 `noAmount`）。
//  三、往金库存 / 从金库取（「往旅行基金存 200」「Take £200 out of my holiday fund」）算钱的方向词 ⇒ 交工具循环；没联网时规则不记成开销（回「要联网」）。
//  先红后绿：一、二、三的放手那几条在改之前都红（改前：`.engine(.bank)` / `.engine(.plain)`）。句子原字照抄对方附件
//  `docs/v7/ai/win/data/win-gate-compare-2901-20261114.jsonl`。⛔ 模型那一跳是规则层替身（抽取回话照附件里真抽取的那几格脚本化）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

/// 抽取那一跳照对方附件里真抽取的回话（`extraction.log` 只给了商户 / 分类；金额、币种照 `ClaudeKeeperModel.sentence` 的做法由 1.0 从原话读）。
@MainActor struct W1bExtractedLogModel: KeeperModelPort {
    let log: [String: String]
    private let inner = RulesOnlyKeeperModel()

    func route(_ text: String, names: [String], runtime: AssistantRouterRules.RuntimeNames) async -> AssistantRoute {
        await inner.route(text, names: names, runtime: runtime)
    }

    func sentence(_ text: String, manager: TransactionManager, homeCurrency: String) async throws -> LedgerSentenceDraft {
        LedgerSentenceRules.resolve(utterance: text, raw: log, categories: manager.getAllCategoryNames(),
                                    currencies: manager.recentCurrencies(limit: 6), accounts: [], homeCurrency: homeCurrency)
    }

    func query(_ text: String, manager: TransactionManager, today: String) async throws -> LedgerQuery {
        try await inner.query(text, manager: manager, today: today)
    }

    func edit(_ text: String, manager: TransactionManager, today: String) async throws -> LedgerEditRequest {
        try await inner.edit(text, manager: manager, today: today)
    }

    func capability(_ text: String, allKeys: [String], runtime: AssistantRouterRules.RuntimeNames) async -> String? {
        await inner.capability(text, allKeys: allKeys, runtime: runtime)
    }
}

@Suite(.v7Serial) @MainActor
struct W1bWin028Tests {

    static let lexicon = KeeperBankLexicon(people: ["阿明", "小周", "Sam", "小李", "小王"], claimMerchants: ["Uber"], goals: ["日本机票", "应急"])
    static let names = ["Coffee", "咖啡", "Food", "吃饭", "Travel", "出行", "Pret", "Uber", "Tesco", "Netflix", "Spotify"]

    static func facts() -> KeeperHandoff.Facts {
        KeeperHandoff.Facts(lexicon: { Self.lexicon }, home: "GBP", names: { Self.names })
    }

    static func route(_ s: String) -> KeeperHandoff.Decision { KeeperHandoff.route(s, facts: facts()) }

    /// 只记、不判的那几句的落点：印出来；设了 `W1B_NOTE_OUT`（测试跑法前缀 `TEST_RUNNER_`）就另追加一行到那个文件（-quiet 下印的看不到）。
    static func note(_ line: String) {
        print(line)
        guard let path = ProcessInfo.processInfo.environment["W1B_NOTE_OUT"] else { return }
        let data = Data((line + "\n").utf8)
        if let handle = FileHandle(forWritingAtPath: path) {
            handle.seekToEndOfFile()
            handle.write(data)
            handle.closeFile()
        } else {
            FileManager.default.createFile(atPath: path, contents: data)
        }
    }

    // MARK: - 一、钱庄的原样问句（H4-100：整句等于 App 印出来的那一句才留）· 订阅照 F8-44

    @Test func bankHelpQuestionsAllHandOff() {
        var kept: [String] = []
        for c in Self.bankHelp where !Self.route(c.said).handsOff { kept.append("\(c.id) \(c.said) → \(Self.route(c.said))") }
        #expect(kept.isEmpty, "改前全部是 .engine(.bank)；还留着的：\(kept)")
    }

    /// 订阅：第四轮 W14 第四件（RULINGS H4-105）起同钱庄 —— 联网时只有整句等于 App 印出来的那一句（「订阅到哪天」/ "My subscription"）留给规则；
    /// 订阅规则认得的别的问法（改前照 F8-44 也留）联网时交工具循环，没联网照旧由规则答。
    /// 对方实测认错的两句说的是固定账单 —— 挡在订阅规则认问句的那一头（`KeeperSubscriptionRules.ask` 不认），之后照别的条件放手。
    @Test func subscriptionAsksStayWithTheRulesButTheTwoBillQuestionsDoNot() {
        for s in ["订阅到哪天", "订阅到哪天？", "My subscription"] {
            #expect(Self.route(s) == .engine(.subscription), "\(s) → \(Self.route(s))")
        }
        for s in ["怎么订阅", "怎么取消订阅", "我有个优惠码", "When does my subscription renew?"] {
            #expect(KeeperSubscriptionRules.ask(s) != nil, "\(s)")                       // 订阅规则照旧认得（没联网时它答）
            #expect(Self.route(s).handsOff, "\(s) → \(Self.route(s))")                 // 改前 .engine(.subscription)（W14 第四件）
        }
        for s in ["停掉的订阅在哪？", "How do I stop a subscription from printing?"] {
            #expect(KeeperSubscriptionRules.ask(s) == nil, "\(s)")                       // 改前认成「取消订阅」
            #expect(Self.route(s).handsOff, "\(s) → \(Self.route(s))")                 // 改前 .engine(.subscription)
        }
    }

    /// 印出来的钱庄问法从哪几处取（`KeeperHandoff.printedBankAsks` / `bankExamples`）：挑法钉在这里。
    @Test func printedAsksArePickedFromWhereTheAppPrintsThem() {
        #expect(KeeperHandoff.bankExamples("zh-Hans") == ["谁还欠我钱", "我还欠谁钱"])
        #expect(KeeperHandoff.bankExamples("en") == ["Who owes me", "Who do I owe"])
        let all = KeeperHandoff.printedBankAsks(goals: ["日本机票"])
        #expect(all == ["谁还欠我钱", "我欠谁", "还有多少没报", "金库有多少", "这个月进账多少", "谁还欠我钱", "我还欠谁钱",
                        "Who owes me?", "Who do I owe?", "Claims outstanding?", "Vault total?", "Income this month?", "Who owes me", "Who do I owe",
                        "日本机票还差多少", "日本机票: how much left?"], "\(all)")
        // 印出来的每一句（两种语言）都留给钱庄规则；记还款的贴纸带数、不是问句，不在这里。
        for s in all { #expect(Self.route(s) == .engine(.bank), "\(s) → \(Self.route(s))") }
    }

    /// 整句对上：句末标点、首尾空白、大小写不算；多一个字少一个字都不算。目标名得是账上真有的。
    @Test func bankKeepsOnlyTheWholePrintedSentence() {
        for s in ["谁还欠我钱", "谁还欠我钱？", "  谁还欠我钱。", "谁还欠我钱?!", "WHO OWES ME?", "who owes me", "这个月进账多少？",
                  "Income this month", "日本机票还差多少", "日本机票还差多少？", "应急: how much left?"] {
            #expect(Self.route(s) == .engine(.bank), "\(s) → \(Self.route(s))")
        }
        // 改前留给钱庄规则（问数 / 人 / 时间）的几句、多一个字的、目标名账上没有的 ⇒ 交工具循环。
        for s in ["阿明还欠我多少", "Who owes me money?", "Who still owes me money?", "谁还欠我钱呢", "现在谁还欠我钱", "我还欠谁", "我欠谁钱",
                  "这个月进账多少钱", "上个月进账多少", "How much is in my vault?", "金库一共存了多少", "Japan trip: how much left?", "笔记本还差多少",
                  "上个月呢", "还差多少"] {
            #expect(Self.route(s).handsOff, "\(s) → \(Self.route(s))")
        }
        // 接上一句的「上个月呢」照旧归「接上一句」管、排在最前。
        let thread = KeeperHandoff.Facts(continuesThread: true, lexicon: { Self.lexicon }, home: "GBP")
        #expect(KeeperHandoff.route("上个月呢", facts: thread) == .engine(.thread))
    }

    /// 45 句查数题：规则当场答的话打出来（设了 `W1B_BANK_OUT` 就写一份到那个路径，测试跑法前缀 `TEST_RUNNER_`）—— 新判法下不再逐句判，只留记录。
    @Test func bankReadQuestionsPrintTheRulesAnswer() async throws {
        var lines = ["W1B-BANK|编号|原句|闸（改后）|规则当场答的（联网那一份引擎）"]
        let all: [(String, String, String)] = Self.bankHelp.map { ($0.id, $0.said, "help") } + Self.bankRead.map { ($0.id, $0.said, "read") }
        for c in all {
            let w = try KeeperWorld()
            let r = await w.engine.reply(c.1, context: w.context, scope: .cloud)
            lines.append("W1B-BANK|\(c.0)|\(c.2)|\(c.1)|\(Self.route(c.1))|\(r.escalation.map { "升级 \($0)" } ?? "")\(r.outcome.shape)")
        }
        let text = lines.joined(separator: "\n") + "\n"
        print(text)
        Attachment.record(text, named: "w1b-bank.tsv")
        if let path = ProcessInfo.processInfo.environment["W1B_BANK_OUT"] { try? text.write(toFile: path, atomically: true, encoding: .utf8) }
        #expect(lines.count == Self.bankHelp.count + Self.bankRead.count + 1)
    }

    /// 45 句查数题里整句是印出来的问法的 5 句（「谁还欠我钱」2 句、「这个月进账多少」3 句）留给钱庄规则，其余 40 句交工具循环。
    static let bankReadKept: Set<String> = ["cat-0347", "cat-1520", "cat-0370", "cat-1088", "cat-1440"]

    @Test func bankReadQuestionsKeepOnlyThePrintedOnes() {
        var wrong: [String] = []
        for c in Self.bankRead {
            let d = Self.route(c.said)
            let kept = d == .engine(.bank)
            if kept != Self.bankReadKept.contains(c.id) { wrong.append("\(c.id) \(c.said) → \(d)") }
        }
        #expect(wrong.isEmpty, "\(wrong)")
        #expect(Self.bankRead.count == 45)
        #expect(Self.bankReadKept.count == 5)
    }

    // MARK: - 二、一个像钱的数都没有 ⇒ 交工具循环

    @Test func noMoneyNumberHandsOff() {
        // 对方附件 path == rules · reason == plain 的 9 句里不带数的 7 句，和走抽取、不带数的几句（抽取读成配 / 教 / 改 / 问 / 记）。
        for s in ["Move this receipt to Food", "让掌柜把那笔挪到出行", "以后 Pret 都记到吃饭铺", "Always put Uber in Travel", "Show my last statement",
                  "Show my coffee spending trend", "把昨天那笔 Uber 改成出行", "Show me today's receipts", "Add a Gym category", "Merge Coffee into Food",
                  "刚才改的金额想改回去", "Change my main currency to euros", "买了杯咖啡", "删掉刚才那笔", "咖啡三十五", "打车花了五十"] {
            let d = Self.route(s)
            #expect(d.handsOff, "\(s) → \(d)")
        }
        #expect(Self.route("买了杯咖啡") == .tools(.noAmount))
        #expect(Self.route("以后 Pret 都记到吃饭铺") == .tools(.noAmount))
    }

    @Test func sentencesWithAMoneyNumberAndTheKeptFewAreUnchanged() {
        // corpus-0277「Picked up the whole box at a fiver」数得到（a fiver = 5）、又不是单价的说法 ⇒ 照旧交引擎；
        // corpus-0276「three scarves at a tenner」、0234「pints at a fiver each」是单价的说法 ⇒ 见下面 B5（`.unitPrice`）。
        for s in ["星巴克 32", "Set a £120 limit for Coffee", "Set a £150 limit on shopping", "午饭二十块", "coffee five pounds", "lunch twenty quid",
                  "Picked up the whole box at a fiver"] {
            #expect(Self.route(s) == .tools(.notKept), "\(s) → \(Self.route(s))")
        }
        // 留给规则的那一小撮不带数也照旧留（撤销 / 收摊 / 精确句式 / 钱庄 / 订阅；接上一句、改备注见 W1aHandoffTests）。
        #expect(Self.route("撤销") == .engine(.undo))
        #expect(Self.route("收摊") == .engine(.closeDay))
        #expect(Self.route("电力还剩多少") == .engine(.budget))
        #expect(Self.route("谁还欠我钱") == .engine(.bank))                           // 印出来的那一句（「阿明还欠我多少」从此交工具循环）
        #expect(Self.route("订阅到哪天") == .engine(.subscription))
    }

    // MARK: - 三、往金库存 / 从金库取

    static let vaultMoves = ["往旅行基金存 200", "从金库取 100 出来", "Put £50 into my emergency fund", "Take £200 out of my holiday fund"]

    @Test func vaultMovesHandOffAsADirection() {
        for s in Self.vaultMoves {
            #expect(Self.route(s) == .tools(.direction), "\(s) → \(Self.route(s))")   // 改前 .engine(.plain)
        }
        // 反例：总控点名的四种不算钱的方向；另几种只核新加的那条（「从快递柜取了个包裹 2」的「取了」是 W1a 起就在的方向词，不归这一条）。
        for s in ["存包 5 块", "取快递 3 块", "put petrol in the car 40", "take the bus 2.80"] {
            #expect(KeeperHandoff.mentionsDirection(s) == false, "\(s)")
        }
        for s in ["寄存 5 块", "存放行李 8 块", "从快递柜取了个包裹 2", "take away 12", "put it on the card 30", "Took the train 15", "add milk 1.20"] {
            #expect(KeeperHandoff.movesVaultMoney(s) == false, "\(s)")
        }
    }

    @Test func onlineTheEngineNoLongerLogsASpendEvenIfReached() async throws {
        // 改前重现的是（联网那条路）：闸留给引擎 → 抽取照附件里的真回话（商户「旅行基金」）→ 引擎摆出一张 £200 的开销草稿。闸放手，到不了这里。
        // 第四轮 W14（RULINGS H4-104）：就算到了引擎，联网那一档也不再问模型（那一跳原来就是抽取）⇒ 升级，⛔ 不出草稿。
        let w = try KeeperWorld()
        let engine = KeeperEngine(model: W1bExtractedLogModel(log: ["merchant": "旅行基金", "category": "Travel"]), actions: SpyKeeperActions(),
                                  readiness: { true }, clock: { MockupFixture.now }, lang: { "zh-Hans" })
        let r = await engine.reply("往旅行基金存 200", context: w.context, scope: .cloud)
        #expect(r.outcome.draft == nil, "\(r.outcome.shape)")
        #expect(r.escalation != nil)
        #expect(Self.route("往旅行基金存 200") == .tools(.direction))
    }

    // MARK: - A1（跟进二追加）：被动的 "was I owed" 是别人欠我（规则的真错；两条路都改）

    @Test func passiveOwedMeansOwedToMe() async throws {
        for s in ["How much was I owed at the end of October?", "how much am I owed", "I was owed 50 by Tom?", "what is owed to me"] {
            #expect(KeeperBankRules.side(of: s) == .owedToMe, "\(s)")              // 改前 .iOwe（「I owed」那一条先读成我欠别人）
        }
        #expect(KeeperBankRules.side(of: "what did I owe Wang") == .iOwe)            // 照旧
        #expect(KeeperBankRules.side(of: "who owed me at the end of last month") == .owedToMe)
        for scope in [KeeperRulesScope.full, .cloud] {
            let w = try KeeperWorld()
            let r = await w.engine.reply("How much was I owed at the end of October?", context: w.context, scope: scope)
            let k = r.outcome.answer?.k ?? ""
            #expect(k.contains("别人欠我"), "\(scope) \(r.outcome.shape)")         // 改前「IOU · 我欠别人 · 10 月」「到 10.31，你不欠谁的钱。」
        }
    }

    // MARK: - B2：改口给一个新数、手里却没有要改的那一张

    @Test func correctionsWithoutATargetHandOff() {
        for s in ["Change Netflix to £17.99", "Change Spotify to £11.99", "Change the coffee to 4.50", "Update Spotify to 11.99",
                  "把咖啡改成 4.5", "Netflix 改成 17.99", "改成 35", "make it 35"] {
            #expect(Self.route(s) == .tools(.correction), "\(s) → \(Self.route(s))")   // 改前 .engine(.plain)（「改成 35」「make it 35」改前是引擎升级）
        }
        // 反例：指着一张的、电力 / 额度、不是改口形状的、接上一句的。
        #expect(Self.route("刚才那笔改成 23") == .tools(.notKept))
        #expect(Self.route("电力改成 1500") == .engine(.budget))
        #expect(Self.route("额度改成 £150") == .engine(.budget))
        for s in ["change oil 40", "fix my bike 30", "Set a £120 limit for Coffee", "换成现金付的 30"] {
            #expect(Self.route(s) == .tools(.notKept), "\(s) → \(Self.route(s))")
        }
        let thread = KeeperHandoff.Facts(continuesThread: true, lexicon: { Self.lexicon }, home: "GBP")
        #expect(KeeperHandoff.route("改成 35", facts: thread) == .engine(.thread))
    }

    @Test func offlineACorrectionWithoutATargetIsNotLoggedAsASpend() async throws {
        // 没联网（规则层替身）：1.0 的路由把这几句读成「记一笔」，改前新出一张开销草稿（Netflix £17.99 / 咖啡 £4.50）⇒ 改后回「要联网」、不摆草稿。
        for s in ["Change Netflix to £17.99", "把咖啡改成 4.5", "Netflix 改成 17.99"] {
            let w = try KeeperWorld()
            let r = await w.engine.reply(s, context: w.context)
            #expect(r.outcome.draft == nil, "\(s) → \(r.outcome.shape)")
            #expect(r.escalation.map { $0.promptsCloudOnDevice && !$0.keepsOnDeviceLine } == true, "\(s) → \(String(describing: r.escalation))")
        }
        // 挂着草稿卡时「改成 35」照旧是改那张（`followUpReply`）。
        let w = try KeeperWorld()
        _ = await w.engine.reply("星巴克 32", context: w.context)
        let patched = await w.engine.reply("改成 35", context: w.context)
        #expect(patched.outcome.draft?.amount == 35, "\(patched.outcome.shape)")
    }

    // MARK: - B3：相对说法的日子

    @Test func relativeDaysHandOffAndAreNotLoggedAsTodayOffline() async throws {
        for s in ["Lunch £15 the day after", "taxi 12 the next day", "the following morning breakfast 8", "第二天打车 20", "隔天 午饭 15", "次日 早餐 25", "前一天 咖啡 3", "头一天 晚饭 40"] {
            #expect(Self.route(s) == .tools(.date), "\(s) → \(Self.route(s))")         // 改前 .engine(.plain)
        }
        #expect(Self.route("coffee 3 the day before yesterday") == .tools(.notKept))  // 前天照旧
        let w = try KeeperWorld()
        let r = await w.engine.reply("Lunch £15 the day after", context: w.context)
        #expect(r.outcome.draft == nil, "\(r.outcome.shape)")                        // 改前：今天、商户「Lunch the day after」
        #expect(r.escalation.map { $0.promptsCloudOnDevice && !$0.keepsOnDeviceLine } == true)
    }

    // MARK: - B4：明确的钟点

    @Test func clockTimesHandOff() async throws {
        for s in ["coffee at 3pm 4.50", "3:30pm taxi 12", "15:00 lunch 12", "下午三点 咖啡 4.5", "三点半 打车 20", "8点 早餐 5", "Pret 4.50 at 9am"] {
            #expect(Self.route(s) == .tools(.time), "\(s) → \(Self.route(s))")         // 改前 .engine(.plain)
        }
        for s in ["lunch 12.30", "差一点 30", "点了杯咖啡 4", "有点贵 50", "一点儿零食 3", "早上那杯拿铁 4.6 帮我记上"] {
            #expect(KeeperHandoff.mentionsClockTime(s) == false, "\(s)")
        }
        // 没联网时同一句落在哪（只记，不改）：一笔 £4.50 的开销，商户里带着钟点。
        let w = try KeeperWorld()
        let d = try #require((await w.engine.reply("coffee at 3pm 4.50", context: w.context)).outcome.draft)
        #expect(d.amount == 4.5)
        Self.note("W1B-OFFLINE|coffee at 3pm 4.50|\(d.merchant ?? "-")|\(StreetClock.dayKey(d.date))")
    }

    // MARK: - B5：单价的说法直接放手

    /// 对方回放里单价没说数量、抽取之后升级的 23 句（`mac-extract-replay-44-20261114.jsonl`，引擎本来要问「这一张是多少？」）。
    static let unitPriceSentences: [String] = [
        "苹果每斤 8 块", "taxi £1.80 per mile", "petrol £1.45 a litre", "pints at a fiver each",
        "汽油每升 8 块", "停车每小时 10 块", "苹果一斤 8 块", "Cab fare was £1.90 per km",
        "Olives £12 the kilo at the deli", "Diesel £1.52 the litre at Morrisons", "Taxi was £2.40 every mile", "Car park £3 for every hour",
        "Boat hire £15 for each hour", "Cheese £14 every kilo at the market", "Fuel 152.9p every litre", "打车 2.5 元一公里",
        "Tutor £30 per hrs", "Diesel £1.52 a ltr", "Dog walker £12 ph", "Parking £3 an hr",
        "dinner £12pp", "tickets £15 each", "coffees @ £3",
    ]

    @Test func unitPricesHandOffDirectly() async throws {
        for s in Self.unitPriceSentences {
            #expect(Self.route(s) == .tools(.unitPrice), "\(s) → \(Self.route(s))")    // 改前 .engine(.plain)（抽取之后升级）
        }
        #expect(Self.route("three scarves at a tenner") == .tools(.unitPrice))        // corpus-0276
        #expect(Self.route("pints at a fiver each") == .tools(.unitPrice))            // corpus-0234
        // 没联网时「奶茶 15 一杯」「tickets £15 each」落在哪（只报）：1.0 的单价守卫问「一句里有好几个数，这一张是多少？」+ 一颗贴纸。
        for s in ["奶茶 15 一杯", "tickets £15 each"] {
            let w = try KeeperWorld()
            let r = await w.engine.reply(s, context: w.context)
            Self.note("W1B-OFFLINE|\(s)|\(r.outcome.shape)")
            #expect(r.outcome.draft == nil, "\(s) → \(r.outcome.shape)")
        }
    }

    // MARK: - B6：刚才那笔改备注，引擎手里真有「刚才那笔」才留

    @Test func noteEditsStayOnlyWhenTheEngineHasARecentReceipt() {
        let without = KeeperHandoff.Facts(lexicon: { Self.lexicon }, home: "GBP")
        let with = KeeperHandoff.Facts(lexicon: { Self.lexicon }, home: "GBP", hasRecentReceipt: { true })
        #expect(KeeperHandoff.route("Remove the note from that receipt", facts: without).handsOff)   // 改前 .engine(.noteEdit)
        #expect(KeeperHandoff.route("Remove the note from that receipt", facts: with) == .engine(.noteEdit))
        #expect(KeeperHandoff.route("刚才那笔备注写上 给妈妈带的", facts: with) == .engine(.noteEdit))
        #expect(KeeperHandoff.route("刚才那笔备注写上 给妈妈带的", facts: without).handsOff)
    }

    @Test func offlineVaultMovesAreNotLoggedAsSpends() async throws {
        // 没联网（规则层替身）：改前「往旅行基金存 200」「从金库取 100 出来」「Take £200 out of my holiday fund」都是开销草稿（办错）⇒ W1b 改成回「要联网」、不写库；
        // 第五批 W16（RULINGS H5-110 ⑦）改成指去金库那一页（`elsewhere`，同 1.0 认出存钱时的落点），照样不写库。
        // 「Put £50 into my emergency fund」1.0 认得是存钱（savingsDeposit）⇒ 照旧指到金库那一页。
        for s in ["往旅行基金存 200", "从金库取 100 出来", "Take £200 out of my holiday fund"] {
            let w = try KeeperWorld()
            let r = await w.engine.reply(s, context: w.context)
            #expect(r.outcome.draft == nil, "\(s) → \(r.outcome.shape)")
            #expect(r.escalation == .elsewhere, "\(s) → \(String(describing: r.escalation))")
        }
        let w = try KeeperWorld()
        let put = await w.engine.reply("Put £50 into my emergency fund", context: w.context)
        #expect(put.outcome.draft == nil, "\(put.outcome.shape)")
        #expect(put.escalation == .elsewhere, "\(String(describing: put.escalation))")
    }

    // MARK: - 跟进二第三条（对方 WIN-033 / WIN-034）

    /// 对方 102 句（`win-replay-request-102-20261114.jsonl`）里真模型记成进账的 15 句：改前闸留给引擎（抽取 → 记成一笔开销）。
    static let incomeSaidPlainly = [
        "客户那边 3200 刚打过来", "I was paid 250 by the agency for the shoot", "we were paid £600 for the wedding gig", "£450 in from the client today",
        "the client's payment of 220 came in", "客户那边今天打过来 1200", "租客的房租到了 2600", "Rent from my tenant came in, £850",
        "My tenant's rent of £850 arrived", "I've just been paid for the job: £450", "I was paid £300 for the gig, so I'm happy",
        "Yesterday I was paid £120 for tutoring", "I was paid £95 for the shift and then went home", "客户付了我 3000 的尾款",
        "I was paid 2000 today for 3 weeks of work",
    ]

    @Test func incomeSaidPlainlyHandsOffAsADirection() {
        for s in Self.incomeSaidPlainly {
            #expect(Self.route(s) == .tools(.direction), "\(s) → \(Self.route(s))")       // 改前 .engine(.plain)
        }
        // 反例：自己付钱的、"came in at"（花了多少）、「打车过来」「外卖到了」。
        for s in ["I paid 30 for lunch", "paid the plumber's invoice 180", "we each paid £20 for the cinema", "dinner came in at £45",
                  "the bill came in under 40", "跟客户吃饭付了 300", "我付了 300", "打车过来 30", "外卖到了 30", "the garage charged me £85 for the MOT"] {
            #expect(KeeperHandoff.saysMoneyCameIn(s) == false, "\(s)")
        }
    }

    /// 单价：对方 102 句里的写法 —— 1.0 `quotesUnitPrice` 认得的照旧 `.unitPrice`（两个数以上的先落 `.numbers`），乘号在前的是 W1b 补的。
    @Test func unitPriceFormsFromTheReplayHandOff() {
        for s in ["咖啡 4.2 镑 x3", "奶茶 18 元 x2", "8 块一斤的苹果买了两斤", "奶茶 15 一杯", "瑜伽课 ×2 300 块", "bowling was £8 a go", "snooker 6 quid a game",
                  "停车 10 块一小时", "酒店一晚 400", "Van hire £60 per diem", "dinner for 4 £12/head", "hotel £80/night for 3", "4 pints at £5.20",
                  "coffee £3.20 ea", "hotel £95 a night", "3 cups of coffee £3.20 each", "pizzas for 3 people £12 each", "住了 3 晚 80/晚", "3 杯咖啡 15元/杯",
                  "买了 3 个，单价 15", "shirt at £30", "pints at £6", "梨 3 块一个，买了 8 个", "樱桃 60 一公斤，买了 2 公斤", "网约车一公里 2.2，跑了 18 公里"] {
            #expect(Self.route(s).handsOff, "\(s) → \(Self.route(s))")
        }
        #expect(Self.route("瑜伽课 ×2 300 块") == .tools(.unitPrice))                   // 改前 .engine(.plain)（1.0 的判据不认乘号在前）
        #expect(Self.route("x3 coffee 9") == .tools(.unitPrice))
        // 一件东西、总价已经说了的，照旧交引擎（真模型记的也是句里那个数）。
        for s in ["星巴克 32 一杯拿铁", "一杯咖啡 30", "西瓜一个 25", "买了一斤苹果 8 块", "停车 2 小时 20 块", "bowling £24 for two games", "Parking £4 for an hour"] {
            #expect(Self.route(s) == .tools(.notKept), "\(s) → \(Self.route(s))")
        }
        for s in ["Xbox 30", "tax 3", "max 5", "box 30", "xmas tree 30"] {
            #expect(KeeperHandoff.mentionsMultiplier(s) == false, "\(s)")
        }
    }

    @Test func trendCardOnlyForTheWholeLedgerOffline() async throws {
        // 改前「Show my coffee spending trend」「看咖啡的趋势」摆整本账的趋势卡（答错）⇒ 改后回「要联网」、不摆卡；没点店的照旧摆。
        for s in ["Show my coffee spending trend", "看咖啡的趋势"] {
            let w = try KeeperWorld()
            let r = await w.engine.reply(s, context: w.context)
            if case .present = r.outcome { Issue.record("\(s) 还在摆卡：\(r.outcome.shape)") }
            #expect(r.escalation.map { $0.promptsCloudOnDevice && !$0.keepsOnDeviceLine } == true, "\(s) → \(r.outcome.shape)")
        }
        for s in ["看趋势", "Show my spending trend"] {
            let w = try KeeperWorld()
            let r = await w.engine.reply(s, context: w.context)
            guard case .present(let request) = r.outcome, case .trend = request else { Issue.record("\(s) → \(r.outcome.shape)"); continue }
        }
    }

    @Test func decimalPenceIsNotPrintedAsPoundsOnASticker() async throws {
        // 重现（改前那条路的做法）：贴纸 = 1.0 的候选原样印成主币种 ⇒ 「Fuel 152.9p every litre」印出一颗 £152.90（对方回放的 engine_probe 同）。
        let before = KeeperCopy.multipleAmounts(KeeperRules.amounts("Fuel 152.9p every litre"), code: "GBP", "zh-Hans")
        #expect(before.chips == ["£152.90"], "\(before.chips)")
        // 改后：小数便士不印；没联网 / 联网（抽取那一跳是脚本化的替身）都只问「这一张是多少？」。
        let w = try KeeperWorld()
        let offline = await w.engine.reply("Fuel 152.9p every litre", context: w.context)
        Self.note("W1B-OFFLINE|Fuel 152.9p every litre|\(offline.outcome.shape)")
        #expect(!offline.outcome.followUpChips.contains { $0.contains("152") }, "\(offline.outcome.shape)")
        let w2 = try KeeperWorld()
        let cloudEngine = KeeperEngine(model: W1bExtractedLogModel(log: ["merchant": "Fuel", "category": "Travel"]), actions: SpyKeeperActions(),
                                       readiness: { true }, clock: { MockupFixture.now }, lang: { "zh-Hans" })
        let cloud = await cloudEngine.reply("Fuel 152.9p every litre", context: w2.context, scope: .cloud)
        Self.note("W1B-CLOUD|Fuel 152.9p every litre|\(cloud.outcome.shape)|\(String(describing: cloud.escalation))")
        #expect(!cloud.outcome.followUpChips.contains { $0.contains("152") }, "\(cloud.outcome.shape)")
        #expect(KeeperRules.stickerAmounts("coffee 30p") == [0.3])                   // 整数便士 1.0 换算过，照印
        #expect(KeeperRules.stickerAmounts("taxi 12.50 and 3.5p tip") == [12.5])
    }
}

extension W1bWin028Tests {
    /// 对方附件里 `reason == bank && model_first_step == help` 的 104 句（真模型第一步是帮助）：改后全部放手。
    static let bankHelp: [(id: String, said: String)] = [
        ("cat-0019", "钱庄招牌上的数字是什么意思？"),
        ("cat-0077", "AA 后别人欠我的钱在哪看？"),
        ("cat-0217", "钱庄能删掉吗？"),
        ("cat-0231", "Can I rename the Bank?"),
        ("cat-0351", "借出去的钱算支出吗？"),
        ("cat-0352", "欠条在哪里看？"),
        ("cat-0356", "欠条能写备注吗？"),
        ("cat-0360", "怎么提醒朋友还钱？"),
        ("cat-0362", "删掉欠条会删掉相关账吗？"),
        ("cat-0372", "工资记在哪？"),
        ("cat-0379", "进账能选更早的日期吗？"),
        ("cat-0385", "金库里的钱算支出吗？"),
        ("cat-0389", "存钱会盖章吗？"),
        ("cat-0390", "金库的钱从哪个账户来？"),
        ("cat-0395", "目标存到了会怎样？"),
        ("cat-0461", "主屏能看到存了多少钱吗？"),
        ("cat-0462", "Widget showing who owes me"),
        ("cat-0464", "点小组件的金库会打开哪里？"),
        ("cat-0465", "钱庄小组件有小号吗？"),
        ("cat-0498", "Can I make a shortcut that opens the vault?"),
        ("cat-0527", "Can I ask how much I owe someone?"),
        ("cat-0654", "借给朋友的钱算不算这个月花的？"),
        ("cat-0680", "If I record a repayment and there's no matching IOU what happens?"),
        ("cat-0681", "工资进账会算进花销吗？"),
        ("cat-0683", "Can I log a loan to a friend from the same pay screen?"),
        ("cat-0724", "删了 AA 那笔，朋友的欠条也会删吗？"),
        ("cat-0727", "删掉会收回几个章？"),
        ("cat-0733", "删 AA 那笔会把朋友欠我的也删掉吗？"),
        ("cat-0797", "Can I change the currency of a saved receipt?"),
        ("cat-0804", "改了 AA 那笔的日期，欠条日期会跟着变吗？"),
        ("cat-0805", "If I change the date of an AA receipt, do the IOUs move too?"),
        ("cat-0806", "删掉 AA 支出后朋友的欠条还在吗？"),
        ("cat-0807", "Can I restore IOUs I deleted with the expense?"),
        ("cat-0808", "AA 那笔改了币种，欠条币种会变吗？"),
        ("cat-0813", "存进存钱罐算花销吗？"),
        ("cat-0890", "Will it learn a rule from my friend's name when I lend money?"),
        ("cat-0940", "Can I mark an income as refund?"),
        ("cat-0964", "给这笔标 AA 会自动生成欠条吗？"),
        ("cat-0967", "Can I put the AA sticker on an income?"),
        ("cat-0968", "撕掉 AA 贴纸会删欠条吗？"),
        ("cat-0977", "Can I put a refund sticker on a salary entry?"),
        ("cat-1003", "撤销改备注会收回那个章吗？"),
        ("cat-1085", "牌子上的1318张包括工资吗？"),
        ("cat-1115", "Is the suggestion based on last month's salary?"),
        ("cat-1192", "Do income entries earn stamps?"),
        ("cat-1193", "AA的欠条算章吗？"),
        ("cat-1199", "Do refunds with a note earn a note stamp?"),
        ("cat-1217", "Will imported history earn stamps?"),
        ("cat-1221", "存到了章怎么拿？"),
        ("cat-1240", "Do notes on income entries count toward the 10-note task?"),
        ("cat-1261", "删账以后章少了东西会收回吗？"),
        ("cat-1304", "Does the yearly total include my savings auto-transfers?"),
        ("cat-1381", "工资到账是自动记的吗"),
        ("cat-1421", "进账会算在花费里吗"),
        ("cat-1427", "Can I stop the automatic salary entry?"),
        ("cat-1431", "利息到账会自动存吗"),
        ("cat-1433", "补记上个月的工资也会自动存吗"),
        ("cat-1438", "Auto-save after payday manually?"),
        ("cat-1439", "工资到了掌柜会提醒存钱吗"),
        ("cat-1448", "金库下次自动存是什么时候"),
        ("cat-1450", "没设固定工资会显示吗"),
        ("cat-1453", "金库目标能设截止日期吗"),
        ("cat-1455", "Can a goal be in euros?"),
        ("cat-1458", "目标调高后还算存到了吗"),
        ("cat-1460", "目标币种能改吗"),
        ("cat-1462", "If I delete a goal where does the money go?"),
        ("cat-1463", "删了目标金库总数变吗"),
        ("cat-1465", "删目标会把存的钱取出来吗"),
        ("cat-1468", "存钱算花销吗"),
        ("cat-1471", "存钱能补记昨天的吗"),
        ("cat-1474", "取钱会算收入吗"),
        ("cat-1476", "取出来以后目标还显示存到了吗"),
        ("cat-1483", "存完的目标能收起来吗"),
        ("cat-1486", "Hide old goals?"),
        ("cat-1487", "目标能归档吗"),
        ("cat-1488", "旧版的存钱目标还在吗"),
        ("cat-1489", "Where did my old savings goal go?"),
        ("cat-1490", "小组件显示的存钱进度是哪个"),
        ("cat-1491", "Old app savings target?"),
        ("cat-1492", "升级后存钱目标迁移了吗"),
        ("cat-1498", "能记上个月借的吗"),
        ("cat-1504", "收回来的钱记在哪天"),
        ("cat-1507", "还钱没对上欠条会怎样"),
        ("cat-1513", "Edit a settled IOU?"),
        ("cat-1517", "删欠条会把还款也删掉吗"),
        ("cat-1534", "What does the IOU image show?"),
        ("cat-1588", "撕掉 AA 欠条会没吗"),
        ("cat-1589", "删了 AA 的小票，欠条还在吗"),
        ("cat-1590", "I changed the dinner total, do the IOUs update?"),
        ("cat-1636", "Can I filter by the Bank (钱庄)?"),
        ("cat-1646", "退款筛选会把工资进账也算进去吗？"),
        ("cat-1648", "Can I filter receipts waiting for reimbursement in search?"),
        ("cat-1677", "搜索合计包含工资进账吗？"),
        ("cat-1710", "Does the total include money I lent out?"),
        ("cat-1714", "工资进账会让本月合计变少吗？"),
        ("cat-1831", "这笔借款利息多少？"),
        ("cat-1957", "借入的钱读屏会怎么念？"),
        ("cat-2077", "Can I tag income as tax?"),
        ("cat-2224", "能用 Siri 记一笔收入吗？"),
        ("cat-2254", "Can I turn off the extra insight line after saving?"),
        ("cat-2274", "钱庄小组件上的'欠我'包括报销吗？"),
        ("cat-2275", "When is 'next payday' on the widget taken from?"),
        ("cat-2277", "金库小组件显示的是哪个存钱目标？"),
        ("cat-2279", "钱庄小组件上的进账是本月还是本期？"),
    ]

    /// `reason == bank && model_first_step != help` 的 45 句查数题（真模型第一步是读数）。
    static let bankRead: [(id: String, said: String)] = [
        ("cat-0250", "Who owes me money?"),
        ("cat-0347", "谁还欠我钱？"),
        ("cat-0348", "How much do I owe people?"),
        ("cat-0349", "阿明还欠我多少？"),
        ("cat-0350", "这个月收回了多少钱？"),
        ("cat-0369", "还没报销的有多少？"),
        ("cat-0370", "这个月进账多少？"),
        ("cat-0371", "How much income did I get this month?"),
        ("cat-0380", "我存了多少钱？"),
        ("cat-0381", "How close am I to my Japan trip goal?"),
        ("cat-0382", "这个月存了多少？"),
        ("cat-1088", "这个月进账多少？"),
        ("cat-1089", "How much is in my vault?"),
        ("cat-1090", "别人一共欠我多少钱？"),
        ("cat-1091", "How many IOUs are open?"),
        ("cat-1092", "我欠别人多少？"),
        ("cat-1318", "Show me my fixed income"),
        ("cat-1428", "每月重复的进账下次什么时候"),
        ("cat-1440", "这个月进账多少"),
        ("cat-1441", "How much income did I get last month?"),
        ("cat-1442", "工资和利息分别多少"),
        ("cat-1445", "income from transfers this month?"),
        ("cat-1446", "下次发工资是哪天"),
        ("cat-1447", "When is my next payday?"),
        ("cat-1449", "Next salary date?"),
        ("cat-1477", "金库一共存了多少"),
        ("cat-1478", "How far am I from my laptop goal?"),
        ("cat-1481", "这个月存了多少取了多少"),
        ("cat-1482", "Which goals are complete?"),
        ("cat-1520", "谁还欠我钱"),
        ("cat-1521", "How much do I owe people?"),
        ("cat-1522", "这个月收回了多少"),
        ("cat-1523", "Sam 还欠我多少"),
        ("cat-1524", "Show IOUs in euros"),
        ("cat-1525", "哪些欠条已经结清了"),
        ("cat-1526", "上个月阿明欠我多少"),
        ("cat-1527", "How much was I owed at the end of October?"),
        ("cat-1528", "上个月收回了多少钱"),
        ("cat-1529", "Who have I ever lent money to?"),
        ("cat-1581", "别人付的我欠多少"),
        ("cat-1611", "搜索能搜到工资进账那张吗？"),
        ("cat-1802", "还有多少报销没回来？"),
        ("cat-1803", "Who still owes me money?"),
        ("cat-1804", "借出去的钱一共多少？"),
        ("cat-1806", "我今年往存钱目标里存了几次？"),
    ]
}
