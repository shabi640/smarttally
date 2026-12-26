//
//  W1bHandoffTests.swift
//  financeTests · v7 AI 接口批 · 第四轮 W1b：放手的闸补的两处（UNITS「W1b 的补充」第 3 条；联网那一半）
//  第四轮 W14（RULINGS H4-104「只砍抽取快路」）：改前断言「交引擎 · plain」的地方一律改成 `.tools(.notKept)`（放手的条件一条没中、照旧不是放手的那几种理由；走的路从引擎变工具循环）。
//
//  ① 点了主币种之外的币种 ⇒ 放手，理由 `currency`；「块 / 元」不算（RULINGS H4-95：「块」跟主币种、「元」按人民币，都不反问 ——
//    「元」在引擎出草稿时改成人民币，见 W1bCurrencyTests；⛔ 不为它放手）。
//  ② 英文「for / from / with + 大写词」那个词是账上的商户名或店名 ⇒ ⛔ 不算点了人（名单调用方放进 `Facts.names`，闸不读库）。
//  另钉：W1b 收紧 `KeeperIOUPhrases` / `KeeperRules` 之后这道闸跟着变了的几句（逐句在 W1b-NOTES 第 6 节）。
//

import Testing
import Foundation
@testable import finance

@Suite(.v7Serial) @MainActor
struct W1bHandoffTests {

    static let lexicon = KeeperBankLexicon(people: ["阿明", "小周", "Sam", "小李", "小王"], claimMerchants: ["Uber"], goals: ["日本机票", "应急"])
    static let names = ["Costa", "Costa Coffee", "Netflix", "Tesco", "Pret", "Coffee", "咖啡", "Food", "吃饭"]
    static func facts(home: String = "GBP", names: [String]? = nil) -> KeeperHandoff.Facts {
        let list = names ?? Self.names
        return KeeperHandoff.Facts(lexicon: { Self.lexicon }, home: home, names: { list })
    }

    // MARK: ① 别的币种

    static let foreign = ["拉面 ¥1200", "Ramen ¥1200", "午饭 $15", "午饭 15 美元", "晚饭 €30", "拉面 1200 日元", "火锅 200 人民币",
                          "火锅 200 RMB", "taxi 20 USD", "dinner 45 EUR", "coffee 3 dollars", "拉面 1200 円", "HK$ 80 dim sum"]

    @Test(arguments: foreign)
    func aForeignCurrencyHandsOff(_ said: String) {
        #expect(KeeperHandoff.route(said, facts: Self.facts()) == .tools(.currency), "\(said)")
    }

    static let homeMoney = ["火锅 200 元", "午饭 15 块", "咖啡 3.5 镑", "taxi 15 quid", "星巴克 32", "Tesco £12.40", "lunch 12 pounds"]

    @Test(arguments: homeMoney)
    func homeMoneyAndKuaiYuanDoNotHandOff(_ said: String) {
        #expect(KeeperHandoff.route(said, facts: Self.facts()) == .tools(.notKept), "\(said)")
    }

    @Test func theHomeCurrencyIsNotForeign() {
        // 主币种是人民币的人说「火锅 200 人民币」「拉面 ¥1200」：裸 ¥ 那一档 1.0 自己就不当外币（主币种是人民币 / 日元时）。
        #expect(KeeperHandoff.route("火锅 200 人民币", facts: Self.facts(home: "CNY")) == .tools(.notKept))
        #expect(KeeperHandoff.route("拉面 ¥1200", facts: Self.facts(home: "CNY")) == .tools(.notKept))
        #expect(KeeperHandoff.route("午饭 $15", facts: Self.facts(home: "USD")) == .tools(.notKept))
        #expect(KeeperHandoff.route("咖啡 3.5 镑", facts: Self.facts(home: "EUR")) == .tools(.currency))
    }

    @Test func otherTriggersStillWinInOrder() {
        // 理由只记先中的那一条：方向词、别的日子排在币种前面。
        #expect(KeeperHandoff.route("给妈妈转了 $200", facts: Self.facts()) == .tools(.direction))
        #expect(KeeperHandoff.route("上周三 ¥1200 拉面", facts: Self.facts()) == .tools(.date))
    }

    // MARK: ② for / from / with + 账上的商户 / 店名不算人

    @Test(arguments: ["Coffee from Costa 3.2", "Paid 12 for Netflix", "lunch from Pret 5", "dinner with Tesco 12"])
    func aKnownShopAfterForFromWithIsNotAPerson(_ said: String) {
        #expect(KeeperHandoff.route(said, facts: Self.facts()) == .tools(.notKept), "\(said)")
    }

    @Test(arguments: ["lunch with Tom 15", "Coffee from Anna 3.2", "dinner for Sam 20"])
    func anUnknownNameAfterForFromWithIsStillAPerson(_ said: String) {
        #expect(KeeperHandoff.route(said, facts: Self.facts()) == .tools(.person), "\(said)")
    }

    @Test func withoutTheNamesItBehavesAsInW1a() {
        // 调用方没给名单（默认空）：照 W1a 的老判法 —— 一律算点了人（多等一会儿，不会办错）。
        #expect(KeeperHandoff.route("Coffee from Costa 3.2", facts: KeeperHandoff.Facts(lexicon: { Self.lexicon }, home: "GBP")) == .tools(.person))
    }

    @Test func theNameListIsOnlyReadWhenNeeded() {
        var reads = 0
        let facts = KeeperHandoff.Facts(lexicon: { Self.lexicon }, home: "GBP", names: { reads += 1; return Self.names })
        _ = KeeperHandoff.route("星巴克 32", facts: facts)
        _ = KeeperHandoff.route("lunch 12 yesterday", facts: facts)
        #expect(reads == 0)
        _ = KeeperHandoff.route("Coffee from Costa 3.2", facts: facts)
        #expect(reads == 1)
    }

    // MARK: W1b 收紧之后这道闸跟着变了的几句（联网时第一跳；W1b-NOTES 第 6 节逐句）

    @Test func theRoutesW1bMoved() {
        let f = Self.facts()
        #expect(KeeperHandoff.route("还买了水 3 块", facts: f) == .tools(.notKept))         // W1a：.tools(.phrase)
        #expect(KeeperHandoff.route("还吃了碗面 18", facts: f) == .tools(.notKept))         // W1a：.tools(.phrase)
        #expect(KeeperHandoff.route("还房贷 5000", facts: f) == .tools(.direction))        // W1a：.tools(.phrase)
        #expect(KeeperHandoff.route("还信用卡 2000", facts: f) == .tools(.direction))      // W1a：.tools(.phrase)
        #expect(KeeperHandoff.route("还花呗 300", facts: f) == .tools(.direction))         // W1a：.tools(.phrase)（「花」不算方向词，补了「还花呗」）
        #expect(KeeperHandoff.route("小李帮我垫了 24", facts: f) == .tools(.phrase))       // W1a：.tools(.direction)
        #expect(KeeperHandoff.route("我在星巴克付了 32，AA", facts: f) == .tools(.notKept))  // W1a：.tools(.phrase)
        #expect(KeeperHandoff.route("拉面 ¥1200", facts: f) == .tools(.currency))          // W1a：.engine(.plain)
        // 照旧：
        #expect(KeeperHandoff.route("还小王 100", facts: f) == .tools(.phrase))
        #expect(KeeperHandoff.route("还了 200", facts: f) == .tools(.direction))
        #expect(KeeperHandoff.route("AA，小李付的，我欠他 24", facts: f) == .tools(.phrase))
        #expect(KeeperHandoff.route("Did that refund come through?", facts: f) == .tools(.direction))
        #expect(KeeperHandoff.route("怎么记工资？", facts: f) == .tools(.direction))
    }
}
