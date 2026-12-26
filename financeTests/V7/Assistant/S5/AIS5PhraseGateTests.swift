//
//  AIS5PhraseGateTests.swift
//  financeTests · v7 第三轮 · 单元 S5：英文例句「This month's Tesco → Grocery」规则放手（RULINGS F9-48，做法同 F7-28）
//
//  ① 判据 `KeeperIOUPhrases.needsTools` 多认的那一种（`arrowOrMove`）：箭头连起两段字、英文句首 "move … to …"（不带金额、不是指着一张的）；
//     现有规则答得了的句子一条都不带走 —— 掌柜引擎单测（KeeperEngineTests / KeeperBankQueryTests）里说过的每一句、
//     S1 那 29 句不该接的、90 屏其余的例句、指着一张的 / 带金额的 move、「4.50 → 45」「budget → 1000」、中文那句。
//  ② 会话编排：没联网 =「这句要联网才答得了」+「让掌柜联网」，端侧一跳都不调、不再摆问账的答案卡；
//     联网 = 不发抽取那一跳、直接到工具循环，脚本化的假上游摆出批量换店的确认小票，按「好」才搬。旧字那句同样。
//  ③ 中文「这个月 Tesco 都改成日用」的行为不变（没联网：「按你说的一张都没对上。」+ 钮；联网：抽取 → 升级）；问账句照旧被规则答。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIS5PhraseGateTests {

    // MARK: ① 判据

    nonisolated static let handOver: [String] = [
        "This month's Tesco → Grocery", "This month’s Tesco → Grocery", "Move this month's Tesco to Grocery",
        "this month's Tesco→Grocery", "Tesco -> Grocery", "Tesco => Grocery", "这个月 Tesco → 日用",
        "Move Tesco to Grocery", "move all of this month's Tesco to Grocery", "Please move last month's Tesco to Food",
    ]

    /// 掌柜引擎单测里说过的句子（KeeperEngineTests / KeeperBankQueryTests 的 `say("…")`，逐句抄来）+ S1 那 29 句不该接的
    /// + 90 屏其余例句 + 这一刀特意不收的几种。都是规则（或规则后面那一跳）照旧办的，⛔ 一条都不许被新判据带走。
    nonisolated static let keepOnRules: [String] = [
        // KeeperEngineTests / KeeperBankQueryTests
        "星巴克 32", "Starbucks 32", "Nando's 96 四个人 AA", "Nando's 96 split four ways", "Nando's 96 AA", "4 个人", "工资 3200",
        "借给小李 200", "问小王借了 500", "还了 200", "小李还了我 200", "Nando's 24.5 报税", "Uber 38 公司报销", "Zara 退款 35",
        "洗衣机 449 保两年", "一兰 1180", "明天午饭 20", "每月房租 800", "今天天气怎么样", "换成法语", "开 App 锁", "打开金额模糊",
        "星巴克", "记一笔", "32", "改成 35", "算了", "这个月咖啡多少", "上个月呢", "只看星巴克", "how much coffee this month",
        "星巴克这个月", "电力还剩多少", "这个月电力 1200", "不要电力了", "咖啡额度 120", "额度改成 150", "咖啡", "额度改成 £150",
        "这家店额度不要了", "电费 68", "删掉刚才那笔", "刚才那笔改成 30", "这个贴税", "以后星巴克都记到咖啡", "把上个月所有 Tesco 改成吃饭",
        "阿明还欠我多少", "How much does Ming owe me?", "我欠小王多少", "小王欠我多少", "Sam 还欠我多少", "Does Sam owe me anything?",
        "老王还欠我多少", "How much does Bob owe me?", "我欠谁", "Who do I owe?", "谁还欠我钱", "Who owes me?", "欠条", "这个月收回多少",
        "这个月还了多少", "还有多少没报", "公司还欠我多少", "Any claims outstanding?", "金库有多少", "How much is in the vault?",
        "日本机票还差多少", "Japan flights: how much left?", "这个月存了多少", "这个月进账多少", "How much income this month?",
        "And last month?", "上个月工资多少", "工资什么时候到", "When's payday?", "钱庄怎么样", "阿明还了我 24", "还了小王 300",
        "Claims outstanding?", "Vault total?", "Income this month?", "Ming paid me back 24", "小王", "阿明呢",
        "How much did I get back this month?", "上个月阿明欠我多少", "这个月呢", "上个月谁欠我钱", "How much did Ming owe me last month?",
        "Who owed me at the end of last month?", "And this month?", "上个月还有多少没报", "Which claims were outstanding last month?",
        "10 月金库存了多少", "9 月金库存了多少", "八月金库存了多少", "10 月呢", "How much went into the vault in October?",
        // S1SubscriptionRulesTests.doesNotCaptureShopOrLedgerSentences 那 29 句
        "订阅花了多少", "这个月订阅多少钱", "订阅铺这个月花了多少", "订阅一共多少", "上个月订阅花了多少钱", "订阅铺还剩多少",
        "订阅铺的额度改成 30", "把订阅的额度取消", "取消订阅铺的额度", "订阅店定个额度", "订阅 9.99", "Netflix 订阅 15.99",
        "how much did I spend on subscriptions", "subscriptions this month", "Netflix 15.99",
        "这个月咖啡多少", "电力还剩多少", "收摊", "看上个月的月结单", "8 号那天买了什么", "看趋势",
        "阿明还欠我多少", "工资 3200", "这个贴税", "撤销", "续费房租", "退订", "",
        // 90 屏其余的例句（中英）
        "All of this year's Tesco", "How much coffee this month", "What did I buy on the 8th", "Who owes me", "Who do I owe",
        "Last month's statement", "Where most money goes", "Delete the Starbucks one", "Undo", "Set coffee limit to 150",
        "Close up for me", "Open a pet shop", "Where are fixed bills", "Why is 1 am yesterday", "Why is this month higher",
        "这个月咖啡喝了多少", "今年的 Tesco 都列出来", "上个月的月结单", "钱主要花在哪几类", "把星巴克那笔删了", "咖啡额度改成 150",
        "帮我收摊", "开一家宠物店", "固定账单在哪改", "半夜记的账为什么算昨天", "这个月为什么比上月多",
        // 中文那句（行为不变）、问账的说法
        "这个月 Tesco 都改成日用", "Grocery this month", "This month's Tesco", "How much at Tesco this month",
        // 这一刀特意不收的：指着一张的 move（规则的换店 / 改日子）、带金额的 move、挨着箭头有一头是数（改数 / 设额度）、move 的问句
        "move that one to Food", "Move the last one to yesterday", "move this one to Coffee", "Move the £18.40 Uber to Transport",
        "move 50 to savings", "4.50 → 45", "3.60 -> 360", "budget → 1000", "monthly budget: 900", "How do I move a receipt to another shop?",
    ]

    @Test(arguments: handOver)
    func handsOver(_ said: String) {
        #expect(KeeperIOUPhrases.needsTools(said), "应放手：\(said)")
    }

    @Test(arguments: keepOnRules)
    func newCutTakesNoneOfTheRuleSentences(_ said: String) {
        // 只问这一刀（`arrowOrMove`）：F7-28 那几种（「我欠他 24」之类）不归这里管，AIN5PhraseGateTests 钉着。
        let s = said.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "’", with: "'")
        #expect(KeeperIOUPhrases.arrowOrMove(s) == false, "应照旧走掌柜引擎：\(said)")
    }

    @Test func theNinetyScreenEnglishExampleIsTheArrowOne() {
        // 90 屏「改」那一排的英文例句就是这一句（KeeperFormat 的例句表归 S4，这里只读）。
        let fix = KeeperFormat.exampleRows(lang: "en").first { $0.label == "Fix" }?.items ?? []
        #expect(fix.contains("This month's supermarkets → Grocery"))
        #expect(fix.filter { KeeperIOUPhrases.needsTools($0) } == ["This month's supermarkets → Grocery"])
        // 中文那一排的同一句不放手（没联网照旧「按你说的一张都没对上」，联网走抽取 → 升级）。
        let zh = KeeperFormat.exampleRows(lang: "zh-Hans").first { $0.label == "改" }?.items ?? []
        #expect(zh.contains("这个月超市都改成日用"))
        #expect(zh.allSatisfy { KeeperIOUPhrases.needsTools($0) == false })
    }

    // MARK: ② 会话编排

    nonisolated static let englishLines: [String] = ["This month's Tesco → Grocery", "This month's supermarkets → Grocery", "Move this month's Tesco to Grocery"]

    @Test(arguments: englishLines)
    func offlineSaysItNeedsTheKeeperOnline(_ said: String) async throws {
        let w = try F5World(lang: "en", consent: .declined, deviceReady: true, steps: [])
        let before = w.digest
        let turn = await w.say(said)
        #expect(turn.needsCloudBlock != nil)
        #expect(turn.say?.text == AssistantConsentCopy.needsCloud("en"))
        #expect(turn.answerCard == nil)                                         // 不再被问账接走（原来回「Grocery this month is £…」）
        #expect(turn.confirmCard == nil)
        #expect(w.device.calls.isEmpty)                                         // 规则、端侧一跳都不调
        #expect(w.transport.requests.isEmpty)
        #expect(w.digest == before)
    }

    @Test(arguments: englishLines)
    func onlineTheBulkMoveSlipComesUpAndOnlyOKMoves(_ said: String) async throws {
        let steps: [ScriptedAssistantTransport.Step] = [
            ScriptedAssistantTransport.toolUse([(id: "b1", name: "propose_bulk_edit",
                                                 input: ["action": "move_shop", "merchant": "Tesco", "period": "this_month", "to_shop": "Grocery"])]),
            ScriptedAssistantTransport.text("Done: this month's Tesco is all in Grocery."),
        ]
        let w = try F5World(lang: "en", consent: .granted, steps: steps)
        // 夹具里的 Tesco 本来全在日用（Grocery）铺：先把今天 12:40 那张挪去吃饭，批量换店才有一张要搬。
        let tesco = try #require(w.transaction(MockupFixture.IDs.todayTesco))
        let food = try #require(ShopNaming.resolve("Food", context: w.context))
        _ = try ReceiptWriter.editShop(tesco, to: food, remember: false, context: w.context)
        let before = w.digest
        let turn = await w.submitOnly(said)
        #expect(w.transport.requests.map(\.route) == [.tools])                 // 不发抽取那一跳，规则也不接
        #expect(turn.answerCard == nil)
        let card = try #require(turn.confirmCard)
        #expect(card.state == .pending)
        #expect(w.digest == before)                                             // 按钮之前库没变
        #expect(ReceiptRules.sameShop(w.transaction(MockupFixture.IDs.todayTesco)?.category ?? "", "Food"))
        w.actions.approve(card.previewID)
        await w.settle()
        #expect(card.state == .applied)
        #expect(ReceiptRules.sameShop(w.transaction(MockupFixture.IDs.todayTesco)?.category ?? "", "Grocery"))
        #expect(turn.say?.text == "Done: this month's Tesco is all in Grocery.")
        #expect(w.transport.requests.map(\.route) == [.tools, .tools])
    }

    // MARK: ④ 94 那两颗追问贴纸的英文（总控 11-12 第二次插话：新稿 "Pay Wang £300 in full"，原来 "Pay off Wang £300"）

    @Test func theNinetyFourChipsSayInFullAndStillGoToTheOnlineKeeper() async throws {
        #expect(KeeperIOUOweCard.payOffChip("Wang", amount: "£300", "en") == "Pay Wang £300 in full")
        #expect(KeeperIOUOweCard.payOffChip("小王", amount: "£300", "zh-Hans") == "还清小王 £300")          // 中文不动
        // 判据：新说法认、pay off 的旧说法照样认；不是要办的（记一笔已经还了的 / 不带数 / 指自己）不认。
        for said in ["Pay Wang £300 in full", "Pay Li £24 in full", "pay li 24.50 in full", "Please pay Ming £24 in full",
                     "Pay Wang CHF 24 in full", "Pay Wang HK$300 in full", "Pay off Wang £300", "Pay off Li £24"] {
            #expect(KeeperIOUPhrases.needsTools(said), "应放手：\(said)")
        }
        for said in ["paid Wang £300 in full", "Pay me £300 in full", "Pay Wang in full", "Paid in full"] {
            #expect(KeeperIOUPhrases.needsTools(said) == false, "不该被这一条带走：\(said)")
        }
        // 夹具里真的那张卡（94）：英文贴纸就是新说法，而且每一颗都放手。
        let w = try F5World(lang: "en", consent: .declined, deviceReady: true, steps: [])
        let chips = KeeperIOUOweCard.chips(IOUEngine.iOwe(context: w.context), code: "GBP", home: "GBP", lang: "en")
        #expect(!chips.isEmpty)
        #expect(chips.allSatisfy { $0.hasPrefix("Pay ") && $0.hasSuffix(" in full") && KeeperIOUPhrases.needsTools($0) })
        // 点下去 = 说这句话。没联网：「这句要联网才答得了」，端侧一跳都不调、库不动。
        let said = try #require(chips.first)
        let before = w.digest
        let off = await w.say(said)
        #expect(off.needsCloudBlock != nil)
        #expect(off.say?.text == AssistantConsentCopy.needsCloud("en"))
        #expect(w.device.calls.isEmpty)
        #expect(w.transport.requests.isEmpty)
        #expect(w.digest == before)
        // 联网：不发抽取那一跳、规则也不接，直接到工具循环（同中文「还清小王 £300」）。
        let on = try F5World(lang: "en", consent: .granted, steps: [ScriptedAssistantTransport.text("Opening the IOU.")])
        let turn = await on.say(said)
        #expect(on.transport.requests.map(\.route) == [.tools])
        #expect(on.device.calls.isEmpty)
        #expect(turn.draftCard == nil)
        #expect(turn.say?.text == "Opening the IOU.")
    }

    // MARK: ⑤ 收尾一轮：「I owe + 名字 + 数」（RULINGS F10-76）、问日子归属（照同类推）

    nonisolated static let finalHandOver: [String] = [
        "I owe Li 24", "I owe Wang £300", "i owe li 24.50", "Please I owe Ming £24 for lunch", "I owe Li CHF 24",
        "半夜 1 点记的账算哪天", "1 am receipt: which day", "这笔算哪一天", "凌晨两点记的算在哪天", "Which day does a 1 am receipt count for",
    ]
    nonisolated static let finalKeepOnRules: [String] = [
        "I owe 24", "Li owes me 24", "I owed Li 24", "I owe him 24", "I owe Mr Li 24", "I owe Li", "我欠小李 24", "Who do I owe",
        "星巴克 32 算昨天的", "半夜记的账为什么算昨天", "Why is 1 am yesterday", "哪天发工资", "工资什么时候到", "Starbucks 32 yesterday", "算了",
    ]

    @Test(arguments: finalHandOver)
    func finalRoundHandsOver(_ said: String) {
        #expect(KeeperIOUPhrases.needsTools(said), "应放手：\(said)")
    }

    @Test(arguments: finalKeepOnRules)
    func finalRoundKeepsTheseOnRules(_ said: String) {
        #expect(KeeperIOUPhrases.needsTools(said) == false, "应照旧走掌柜引擎：\(said)")
    }

    /// 聊天空页那两颗英文例句点下去：没联网 =「这句要联网才答得了」（不再被记成借入 / 不再先问「记一笔，还是问一下？」），联网 = 直接到工具循环；
    /// 中文「我欠小李 24」照旧由规则记成借入。
    @Test func theNinetyScreenExamplesNowNeedTheKeeperOnline() async throws {
        for (lang, said) in [("en", "I owe Li 24"), ("en", "1 am receipt: which day"), ("zh-Hans", "半夜 1 点记的账算哪天")] {
            let off = try F5World(lang: lang, consent: .declined, deviceReady: true, steps: [])
            let turn = await off.say(said)
            #expect(turn.needsCloudBlock != nil, "\(said)")
            #expect(turn.say?.text == AssistantConsentCopy.needsCloud(lang), "\(said)")
            #expect(turn.draftCard == nil, "\(said)")
            #expect(off.device.calls.isEmpty, "端侧一跳都不调：\(said)")
            let on = try F5World(lang: lang, consent: .granted, steps: [ScriptedAssistantTransport.text("ok")])
            _ = await on.say(said)
            #expect(on.transport.requests.map(\.route) == [.tools], "联网直接走工具循环：\(said)")
        }
        let zh = try F5World(consent: .declined, deviceReady: true, steps: [])
        #expect(await zh.say("我欠小李 24").draftCard?.draft.entry == .borrowed)
        #expect(KeeperFormat.exampleRows(lang: "en").flatMap(\.items).contains("I owe Li 24"))
        #expect(KeeperFormat.exampleRows(lang: "en").flatMap(\.items).contains("1 am receipt: which day"))
    }

    // MARK: ④ 题 529 A：没联网时「别人替你付」答「在钱庄 · 借还记一张欠条…」

    /// 所有者 2026-12-18「都按推荐」批的两句，一个字、一个标点都不许改。
    @Test func paidByOtherLinesAreTheApprovedWords() {
        #expect(KeeperCopy.paidByOther("zh-Hans") == "别人替你付的，在钱庄 · 借还记一张欠条，选「AA 一顿饭」，谁付的选「别人付的」。")
        #expect(KeeperCopy.paidByOther("en") == "Log what someone paid for you in Bank · IOUs: start a New IOU, pick Split a meal, then set Paid by to someone else.")
    }

    @Test(arguments: [("zh-Hans", "小王帮我垫了 24"), ("zh-Hans", "小王给我垫了 24，我们 AA"), ("en", "Sam covered 12 for me"),
                      ("en", "Tom paid £20 for me"), ("zh-Hans", "朋友替我墊付了 50")])
    func offlinePaidByOtherSaysWhereToLogIt(_ lang: String, _ said: String) async throws {
        let off = try F5World(lang: lang, consent: .declined, deviceReady: true, steps: [])
        let before = off.digest
        let turn = await off.say(said)
        #expect(turn.say?.text == KeeperCopy.paidByOther(lang), "\(said)")
        #expect(turn.needsCloudBlock == nil, "不再摆「让掌柜联网」：\(said)")
        #expect(turn.draftCard == nil, "\(said)")
        #expect(turn.confirmCard == nil, "\(said)")
        #expect(off.transport.requests.isEmpty)
        #expect(off.digest == before, "库不动：\(said)")
    }

    /// 联网时一个字不动：「小王帮我垫了 24」照旧整句交工具循环。
    @Test func onlinePaidByOtherStillGoesToTheToolLoop() async throws {
        let on = try F5World(consent: .granted, steps: [ScriptedAssistantTransport.text("好。")])
        let turn = await on.say("小王帮我垫了 24")
        #expect(on.transport.requests.map(\.route) == [.tools])
        #expect(turn.say?.text == "好。")
    }

    /// 我替别人垫的、「我先垫了」这些不是「别人替你付」：照旧。
    @Test func paidByMeIsNotPaidByOther() {
        for said in ["我帮小王垫了 50", "替小王垫付了 120", "AA，小李付的，我欠他 24", "我在星巴克付了 32，AA", "I paid, split 4 ways", "Starbucks 32"] {
            #expect(KeeperIOUPhrases.paidByOther(said) == false, "\(said)")
        }
    }

    // MARK: ③ 中文那句、问账句照旧

    @Test func theChineseLineBehavesAsBefore() async throws {
        let off = try F5World(consent: .declined, deviceReady: true, steps: [])
        let offTurn = await off.say("这个月 Tesco 都改成日用")
        #expect(offTurn.say?.text == "按你说的一张都没对上。")
        #expect(offTurn.needsCloudBlock != nil)
        // 第四轮 W1a（RULINGS H1-78）改了联网那一半：句子带「这个月」（今天 / 昨天 / 前天之外的时段）⇒ 放手的闸直接交工具循环，
        // 不再先过一次抽取（原来是 [.extract, .tools]）。这一刀（F9-48 的箭头 / move）照旧没截它 —— 截它的是 W1a 的日子那一条。
        #expect(KeeperIOUPhrases.needsTools("这个月 Tesco 都改成日用") == false)
        #expect(KeeperHandoff.route("这个月 Tesco 都改成日用") == .tools(.date))
        let on = try F5World(consent: .granted, steps: [ScriptedAssistantTransport.text("好。")])
        _ = await on.say("这个月 Tesco 都改成日用")
        #expect(on.transport.requests.map(\.route) == [.tools])
    }

    @Test func queriesAreStillAnsweredByTheRules() async throws {
        let w = try F5World(lang: "en", consent: .declined, deviceReady: true, steps: [])
        let turn = await w.say("How much coffee this month")
        #expect(turn.answerCard != nil)
        #expect(turn.needsCloudBlock == nil)
        let zh = try F5World(consent: .declined, deviceReady: true, steps: [])
        let zhTurn = await zh.say("这个月咖啡喝了多少")
        #expect(zhTurn.answerCard != nil)
    }
}
