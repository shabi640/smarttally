//
//  W1aSupport.swift
//  financeTests · v7 AI 接口批 · 第四轮 W1a（联网时的路由）的夹具与例句
//
//  例句一律照审查清单 `docs/v7/ai/win/win-V7-AI-REVIEW-20261113.zh-CN.md` 的原字（A1 那张表拆到每一句、A2、B5、B2），
//  加上 RULINGS H1-78「留给规则的那一小撮」的对照句（K 组）。编号进交付说明 `docs/v7/ai/W1a-NOTES.md` 的逐条表。
//
//  一句话落在哪条路（联网时）：
//  · 规则 —— 掌柜引擎自己办完，抽取那一跳没调、传输一次没发；
//  · 抽取 —— 掌柜引擎调了模型那一跳（单测里云端那只模型换成只跑 1.0 规则层的替身 `F5SpyModel`，⛔ 不跑真 Claude），之后引擎自己办完；
//  · 工具循环 —— 第一发就是带工具的那条路（放手的闸直接交过去，抽取那一跳没调）；
//  · 抽取→工具循环 —— 先调了模型那一跳，引擎回了升级原因，再交工具循环（W1a 之前办不了的句子都这么走）。
//  ⚠️ 第四轮 W14（RULINGS H4-104「只砍抽取快路」）起联网时不再有「抽取」「抽取→工具循环」：引擎在 `.cloud` 一次模型都不问（两档留着，旧表还读得了）。
//  传输脚本是空的：工具循环那一发拿到的是「脚本用完」的错（落「连不上」那一句）—— 这里只看第一跳落在哪，工具循环之后模型怎么办不归 W1a 验。
//

import Testing
import Foundation
import SwiftData
@testable import finance

/// 一条例句：编号、之前先说的几句（同一个世界里）、要看的那一句。
struct W1aCase: Sendable, CustomTestStringConvertible {
    let id: String
    let setup: [String]
    let said: String
    /// 先在账上多记一张「我欠小赵 £100」（钱庄里我欠的人有两个，才问得出「还给谁的？」）。
    var extraIOU = false
    /// 「刚才那笔」先指着今天那张星巴克（`MockupFixture.IDs.todayStarbucks`）。
    var pointAtStarbucks = false

    init(_ id: String, _ said: String, setup: [String] = [], extraIOU: Bool = false, pointAtStarbucks: Bool = false) {
        self.id = id
        self.said = said
        self.setup = setup
        self.extraIOU = extraIOU
        self.pointAtStarbucks = pointAtStarbucks
    }

    var testDescription: String { "\(id) \(said)" }
}

enum W1aCorpus {

    /// 清单 A1 那张表，拆到每一句（「问还给谁的时答算了」「问多少钱时说打车 15」两行带前一句）。
    static let a1: [W1aCase] = [
        W1aCase("A1-01", "给妈妈转了 200"),
        W1aCase("A1-02", "昨天转了 300 给弟弟"),
        W1aCase("A1-03", "发红包 200"),
        W1aCase("A1-04", "给阿姨发工资 3000"),
        W1aCase("A1-05", "信用卡利息 23.5"),
        W1aCase("A1-06", "用工资卡付了 200"),
        W1aCase("A1-07", "payday drinks 45"),
        W1aCase("A1-08", "小李跟我借了 200"),
        W1aCase("A1-09", "Tom borrowed 50 from me"),
        W1aCase("A1-10", "got 20 back from Amazon"),
        W1aCase("A1-11", "这个月线上花了多少"),
        W1aCase("A1-12", "这个月报销了多少"),
        W1aCase("A1-13", "这个月报税的小票有哪些"),
        W1aCase("A1-14", "Did that refund come through?"),
        W1aCase("A1-15", "咖啡预算 100"),
        W1aCase("A1-16", "Coffee budget 100"),
        W1aCase("A1-17", "power cable 9.99"),
        W1aCase("A1-18", "预算内买了双鞋 300"),
        W1aCase("A1-19", "Tesco 12.40 on the 8th"),
        W1aCase("A1-20", "8号在 Tesco 花了 32"),
        W1aCase("A1-21", "买了下周的火车票 45"),
        W1aCase("A1-22", "上周三星巴克 32"),
        W1aCase("A1-23", "拉面 ¥1200"),
        W1aCase("A1-24", "1200", setup: ["拉面 ¥1200"]),
        W1aCase("A1-25", "火锅 200 元"),
        W1aCase("A1-26", "午饭 15，咖啡 3.5"),
        W1aCase("A1-27", "算了", setup: ["还了 200"], extraIOU: true),
        W1aCase("A1-28", "打车 15", setup: ["买了杯咖啡"]),
        W1aCase("A1-29", "Can you log that I lent Tom 50?"),
        W1aCase("A1-30", "怎么记工资？"),
        W1aCase("A1-31", "How do I add a savings goal?"),
        W1aCase("A1-32", "把 11 月 8 号的摊补收了"),
    ]

    /// 清单 A2（前五句【已核】、后三句【未核】）。
    static let a2: [W1aCase] = [
        W1aCase("A2-1", "10 月花了多少"),
        W1aCase("A2-2", "最近一周花了多少"),
        W1aCase("A2-3", "前天花了多少"),
        W1aCase("A2-4", "How much did I spend on the 8th"),
        W1aCase("A2-5", "这个月平均每天花多少"),
        W1aCase("A2-6", "上周三花了多少"),
        W1aCase("A2-7", "今年 3 月花了多少"),
        W1aCase("A2-8", "上个月 8 号买了什么"),
    ]

    /// 清单 B5（修法归 W1b；这里只看联网时落在哪）。
    static let b5: [W1aCase] = [
        W1aCase("B5-1", "还买了水 3 块"),
        W1aCase("B5-2", "还吃了碗面 18"),
        W1aCase("B5-3", "还房贷 5000"),
        W1aCase("B5-4", "还信用卡 2000"),
        W1aCase("B5-5", "小李帮我垫了 24"),
    ]

    /// 清单 B2 的例句。
    static let b2: [W1aCase] = [
        W1aCase("B2-1", "怎么设置预算"),
    ]

    /// RULINGS H1-78「留给规则的那一小撮」与「都不是 ⇒ 照旧交引擎」的对照句。
    static let kept: [W1aCase] = [
        W1aCase("K-01", "撤销"),
        W1aCase("K-02", "收摊"),
        W1aCase("K-03", "帮我收摊"),
        W1aCase("K-04", "把昨天的补收了"),
        W1aCase("K-05", "这个月电力 1200"),
        W1aCase("K-06", "电力改成 1500"),
        W1aCase("K-07", "咖啡额度 120"),
        W1aCase("K-08", "Coffee limit 120"),
        W1aCase("K-09", "电力还剩多少"),
        W1aCase("K-10", "power left?"),
        W1aCase("K-11", "阿明还欠我多少"),
        W1aCase("K-12", "还有多少没报"),
        W1aCase("K-13", "金库有多少"),
        W1aCase("K-14", "这个月进账多少"),
        W1aCase("K-15", "订阅到哪天"),
        W1aCase("K-16", "怎么取消订阅"),
        W1aCase("K-17", "上个月呢", setup: ["阿明还欠我多少"]),
        W1aCase("K-18", "星巴克 32"),
        W1aCase("K-19", "昨天星巴克 32"),
        W1aCase("K-20", "Starbucks 32"),
        W1aCase("K-21", "改成 35", setup: ["星巴克 32"]),
        W1aCase("K-22", "刚才那笔改成 23", pointAtStarbucks: true),
        W1aCase("K-23", "Nando's 96 四个人 AA"),
        W1aCase("K-24", "以后星巴克都记到咖啡"),
        W1aCase("K-25", "看趋势"),
        W1aCase("K-26", "这个贴税", pointAtStarbucks: true),
        W1aCase("K-27", "这个贴报销", setup: ["星巴克 32"]),
        W1aCase("K-28", "是昨天的", setup: ["星巴克 32"]),
    ]

    /// 清单和对照句（交付说明逐条表、`W1aDeviceUnchangedTests` 的改前表都只认这 74 条）。
    static var all: [W1aCase] { a1 + a2 + b5 + b2 + kept }

    /// 对方（WIN）给的例句表 `docs/v7/ai/win/win-routing-expectations-20261113.json`（52 句，原字照抄；放在集成 worktree，2026-11-13 总控转来）。
    /// 第 49–51 句带上文（照 `state` 那一格先说一句）；第 52 句（工具路线刚摆了一张草稿卡）要脚本化的上游，单独一条测试（`W1aWinCasesTests`）。
    static let win: [W1aCase] = [
        W1aCase("W-01", "给妈妈转了 200"), W1aCase("W-02", "昨天转了 300 给弟弟"), W1aCase("W-03", "发红包 200"),
        W1aCase("W-04", "给阿姨发工资 3000"), W1aCase("W-05", "信用卡利息 23.5"), W1aCase("W-06", "用工资卡付了 200"),
        W1aCase("W-07", "payday drinks 45"), W1aCase("W-08", "小李跟我借了 200"), W1aCase("W-09", "Tom borrowed 50 from me"),
        W1aCase("W-10", "got 20 back from Amazon"), W1aCase("W-11", "这个月线上花了多少"),
        W1aCase("W-12", "How much did I spend online this month?"), W1aCase("W-13", "这个月报销了多少"),
        W1aCase("W-14", "这个月报税的小票有哪些"), W1aCase("W-15", "Did that refund come through?"), W1aCase("W-16", "咖啡预算 100"),
        W1aCase("W-17", "Coffee budget 100"), W1aCase("W-18", "power cable 9.99"), W1aCase("W-19", "预算内买了双鞋 300"),
        W1aCase("W-20", "Tesco 12.40 on the 8th"), W1aCase("W-21", "8号在 Tesco 花了 32"), W1aCase("W-22", "买了下周的火车票 45"),
        W1aCase("W-23", "上周三星巴克 32"), W1aCase("W-24", "拉面 ¥1200"), W1aCase("W-25", "火锅 200 元"),
        W1aCase("W-26", "午饭 15，咖啡 3.5"), W1aCase("W-27", "Can you log that I lent Tom 50?"), W1aCase("W-28", "怎么记工资？"),
        W1aCase("W-29", "How do I add a savings goal?"), W1aCase("W-30", "把 11 月 8 号的摊补收了"), W1aCase("W-31", "10 月花了多少"),
        W1aCase("W-32", "最近一周花了多少"), W1aCase("W-33", "前天花了多少"), W1aCase("W-34", "How much did I spend on the 8th?"),
        W1aCase("W-35", "上周三花了多少"), W1aCase("W-36", "今年3月花了多少"), W1aCase("W-37", "上个月 8 号买了什么"),
        W1aCase("W-38", "还买了水 3 块"), W1aCase("W-39", "还房贷 5000"), W1aCase("W-40", "还信用卡 2000"),
        W1aCase("W-41", "小李帮我垫了 24"), W1aCase("W-42", "我在星巴克付了 32，AA"), W1aCase("W-43", "Sat dinner 45"),
        W1aCase("W-44", "two days ago lunch 12"), W1aCase("W-45", "Dinner 60 split with Tom and Anna"),
        W1aCase("W-46", "AA membership 145"), W1aCase("W-47", "banana split 6.50"), W1aCase("W-48", "他还了我 200"),
        W1aCase("W-49", "算了", setup: ["还了 200"], extraIOU: true),          // state：引擎刚问过「还给谁的？」
        W1aCase("W-50", "打车 15", setup: ["买了杯咖啡"]),                       // state：引擎刚问过「多少钱？」
        W1aCase("W-51", "Coffee 3.5", setup: ["Tesco 12.40"]),                   // state：有一张没付的草稿卡「Tesco 12.40」
    ]

    /// W1a 改过的现有测试里说的句子（交付说明第 5 节；改前 / 改后第一跳进第 11 节的「动了哪些句子的路由」）。
    static let existingTests: [W1aCase] = [
        W1aCase("T-01", "这个月 Tesco 都改成日用"),                 // AIS5PhraseGateTests
        W1aCase("T-02", "把 Tesco 的小票都翻出来"),                  // AISmoke2DebugScriptTests / AICloudPathSmokeUITests C1
        W1aCase("T-03", "早上那杯燕麦拿铁帮我记上"),                 // C3 第一句
        W1aCase("T-04", "帮我记一下昨天那顿饭"),                     // C4
        W1aCase("T-05", "以后咖啡每个月别超过一百五"),               // C2 / C7
        W1aCase("T-06", "以后咖啡每个月别超过两百"),                 // C2
        W1aCase("T-07", "刚才那杯算我记错了，帮我收回来"),           // C3 第二句
        W1aCase("T-08", "健身房每个月扣三十五，帮我加上"),           // C5
        W1aCase("T-09", "再加一条游泳，每个月二十"),                 // C5
        W1aCase("T-10", "帮我看看最近钱都花哪了"),                   // C6
        W1aCase("T-11", "今年的 Tesco 都列出来"),                    // AISmoke2DebugScriptTests（原 answeredAfterExtract）
        W1aCase("T-12", "咖啡额度改成 150"),                         // AISmoke2DebugScriptTests.rulesOnly
        W1aCase("T-13", "AA，小李付的，我欠他 24"),                  // C8
        W1aCase("T-14", "先还小王 100"),                             // C9
        W1aCase("T-15", "This month's Tesco → Grocery"),             // C10
    ]

    /// 改完后联网时仍然先走抽取的例句（交付说明第 12 节；中英各半；对方拿去在真 API 上比抽取那一跳的 high / low 两档）。
    /// ⚠️ 第四轮 W14（RULINGS H4-104）起这一批联网时直接交工具循环（`W1aWinCasesTests.theseNowGoStraightToTheToolLoop`）；表留着当回归例句。
    /// 判据：没有任何一条放手的条件、也不是留给规则的那一小撮、引擎的规则也没接住 —— 典型是单句「商户 / 东西 + 金额」，
    /// 可带今天 / 昨天 / 前天 / 一天里的钟点段、店名、AA 带人数、保几年、报税 / 线上这类贴纸词；以及不带日子的简单改。
    static let extracting: [W1aCase] = [
        W1aCase("E-01", "星巴克 32"), W1aCase("E-02", "昨天打车 23"), W1aCase("E-03", "前天午饭 15"), W1aCase("E-04", "超市 86.5"),
        W1aCase("E-05", "地铁 2.8"), W1aCase("E-06", "水果 23.5"), W1aCase("E-07", "淘宝买了件衣服 199"), W1aCase("E-08", "早上那杯拿铁 4.6"),
        W1aCase("E-09", "给猫买猫粮 80"), W1aCase("E-10", "理发 35"), W1aCase("E-11", "电影票 45"), W1aCase("E-12", "晚饭海底捞 268"),
        W1aCase("E-13", "加油 300"), W1aCase("E-14", "健身房 30"), W1aCase("E-15", "买了本书 25"), W1aCase("E-16", "停车费 12"),
        W1aCase("E-17", "外卖 38.5"), W1aCase("E-18", "咖啡豆 68"), W1aCase("E-19", "奶茶 18"), W1aCase("E-20", "洗衣机 3000 保两年"),
        W1aCase("E-21", "Nando's 96 四个人 AA"), W1aCase("E-22", "星巴克 32 报税"),
        W1aCase("E-23", "Starbucks 32"), W1aCase("E-24", "Tesco 45.60"), W1aCase("E-25", "Uber 12"), W1aCase("E-26", "coffee 3.20"),
        W1aCase("E-27", "lunch 12 yesterday"), W1aCase("E-28", "Pret 5 this morning"), W1aCase("E-29", "groceries 86.50"),
        W1aCase("E-30", "train ticket 23.40"), W1aCase("E-31", "haircut 25"), W1aCase("E-32", "cinema 15"), W1aCase("E-33", "gym 30"),
        W1aCase("E-34", "petrol 60"), W1aCase("E-35", "book 9.99"), W1aCase("E-36", "parking 6"), W1aCase("E-37", "takeaway 22"),
        W1aCase("E-38", "bubble tea 5.50"), W1aCase("E-39", "Nando's 96 split four ways"), W1aCase("E-40", "Amazon 34.99"),
        W1aCase("E-41", "dinner at Wagamama 42"), W1aCase("E-42", "coffee 3.5 the day before yesterday"), W1aCase("E-43", "sandwich 4.20"),
        W1aCase("E-44", "flowers 18"),
    ]
}

/// 一句话联网时第一跳落在哪。
enum W1aPath: String, Sendable {
    case rules = "规则"
    case extract = "抽取"
    case tools = "工具循环"
    case extractThenTools = "抽取→工具循环"
}

/// 跑一条例句的结果。
@MainActor
struct W1aRun {
    let path: W1aPath?
    let summary: String
    let turn: KeeperChatTurn
    let world: F5World
}

@MainActor
enum W1aHarness {

    /// 联网（同意 + 订阅着）跑一条：云端那只模型是只跑 1.0 规则层的替身（`F5SpyModel`），传输脚本是空的。
    static func cloud(_ c: W1aCase) async throws -> W1aRun {
        let spy = F5SpyModel()
        let w = try F5World(consent: .granted, steps: [], cloud: spy)
        w.conversation.entitledReader = { true }
        prepare(w, c)
        for s in c.setup { await w.say(s) }
        let callsBefore = spy.calls.count
        let requestsBefore = w.transport.requests.count
        let turn = await w.say(c.said)
        let calls = spy.calls.count - callsBefore
        let routes = w.transport.requests.dropFirst(requestsBefore).map(\.route)
        let path: W1aPath?
        switch (calls > 0, routes.first) {
        case (false, nil): path = .rules
        case (true, nil): path = .extract
        case (false, .tools?): path = .tools
        case (true, .tools?): path = .extractThenTools
        default: path = nil
        }
        return W1aRun(path: path, summary: summary(turn), turn: turn, world: w)
    }

    /// W1a 之前联网时第一跳落在哪 —— 照搬 W1a 之前 `KeeperConversation.handleCloud` 的分法（逐行对过 c00cdfff）：
    /// `KeeperIOUPhrases.needsTools` ⇒ 工具循环；否则 `cloudEngine.reply`（默认那套规则，即 W1a 之前的引擎），回了升级原因 ⇒ 丢掉这一轮、工具循环；
    /// 都不是 ⇒ 规则 / 抽取（看模型那一跳调没调）。只看第一跳、不跑工具循环。给对方那 52 句、仍走抽取的那一批算「改前」用（它们不在基准那张表里）；
    /// 拿基准那张表的 74 条对过：复刻出来的「改前」与真的基准逐条相同（W1a-NOTES 第 11 节）。
    static func cloudBefore(_ c: W1aCase) async throws -> W1aPath {
        let spy = F5SpyModel()
        let w = try F5World(consent: .granted, steps: [], cloud: spy)
        prepare(w, c)
        let engine = w.conversation.cloudEngine
        var last = W1aPath.rules
        for s in c.setup + [c.said] {
            if KeeperIOUPhrases.needsTools(s) {
                last = .tools
                continue
            }
            let before = spy.calls.count
            let reply = await engine.reply(s, context: w.context)
            let used = spy.calls.count > before
            if reply.escalation != nil {
                engine.discardLastReply()
                last = used ? .extractThenTools : .tools
            } else {
                last = used ? .extract : .rules
            }
        }
        return last
    }

    /// 没联网（不同意，手机有 Apple 智能 —— 端侧那只模型同样换成规则层替身）跑一条。
    static func device(_ c: W1aCase) async throws -> W1aRun {
        let w = try F5World(consent: .declined, deviceReady: true, steps: [])
        prepare(w, c)
        for s in c.setup { await w.say(s) }
        let turn = await w.say(c.said)
        return W1aRun(path: nil, summary: summary(turn), turn: turn, world: w)
    }

    private static func prepare(_ w: F5World, _ c: W1aCase) {
        if c.extraIOU {
            let tx = Transaction(amount: -100, currencyCode: "GBP", merchant: "小赵", date: MockupFixture.now.addingTimeInterval(-86_400 * 3),
                                 category: DefaultShops.bankCategoryName, entryKind: LedgerEntryKind.loanOut.rawValue, source: ReceiptSource.keeper)
            w.context.insert(tx)
            try? w.context.save()
        }
        if c.pointAtStarbucks { w.pointAt(MockupFixture.IDs.todayStarbucks) }
    }

    /// 这一轮摆了什么（交付说明那张表的「结果」一格）。
    static func summary(_ turn: KeeperChatTurn) -> String {
        var parts: [String] = []
        if let say = turn.say?.text { parts.append("说「\(say.prefix(48))」") }
        for block in turn.blocks {
            switch block {
            case .draft(let card):
                let d = card.draft
                let amount = d.amount.map { String(format: "%.2f", $0) } ?? "-"
                let stickers = d.stickers.map(\.rawValue).sorted().joined(separator: ",")
                parts.append("草稿卡[\(d.entry.rawValue) \(d.currencyCode) \(amount) \(d.merchant ?? "-") \(StreetClock.dayKey(d.date))\(stickers.isEmpty ? "" : " +\(stickers)")]")
            case .day(let card):
                parts.append("某一天[\(card.data.dayKey)]")
            case .confirm(let card):
                parts.append("确认小票[\(card.title)]")
            case .answer(let card):
                parts.append("答案卡[\(card.k) \(card.big ?? "")]")
            case .picks(let picks):
                parts.append("贴纸[\(picks.items.map(\.title).joined(separator: " / "))]")
            case .needsCloud:
                parts.append("「让掌柜联网」钮")
            default:
                parts.append(KeeperHeadless.blockName(block))
            }
        }
        return parts.isEmpty ? "（空）" : parts.joined(separator: " ")
    }
}
