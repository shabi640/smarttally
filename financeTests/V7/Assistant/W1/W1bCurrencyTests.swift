//
//  W1bCurrencyTests.swift
//  financeTests · v7 AI 接口批 · 第四轮 W1b 追加：「元」= 人民币（RULINGS H4-95，2026-11-13：没带币种的「块」跟主币种，「元」按人民币，都不反问；
//  草稿不加换币种的口子）
//
//  判据 `KeeperRules.yuanCurrency`；引擎出草稿时在 1.0 读完币种之后改写（`KeeperEngine.currencyFor` / `incomeDraft` / `counterpartyDraft` /
//  追问「多少钱？」的回答）。电力和店的额度永远按主币种（那两条规则不读币种），联网与没联网一样。
//  先红后绿：`yuan…` / `aRenminbiDraft…` 那几条在改之前都红（「火锅 200 元」改前记成 £200）。模型那一跳是 1.0 规则层替身（⛔ 不跑真模型）。
//
//  W14（RULINGS H4-104「只砍抽取快路」，2026-11-14）之后：联网那一档（`.cloud`）引擎不出草稿，这几句闸一律放手给工具循环
//  （`W1bHandoffTests.homeMoneyAndKuaiYuanDoNotHandOff` 现在钉的是 `.tools(.notKept)`），「元」按人民币、「块」跟主币种由模型照提示词
//  第 3 条给 `propose_receipt` 的币种（那一句由 `AIW5PromptReplayTests` 钉着）。所以出草稿的三条只测没联网那一档，
//  联网那一档另有一条钉「引擎不出草稿、只升级」（`onlineTheEngineDraftsNothing`）。
//
//  第五批 W19（RULINGS H5-111「元」的记忆）：「元」算哪一种 = 用户自己记的四种「元」（CNY / HKD / TWD / MOP）里最近 30 张哪一种多
//  （`KeeperYuanMemory`）；没有或打平照 H4-95 的老办法。没联网的引擎与联网的上下文头 `yuan_cur` 同一处判据。最后一节「元」的记忆是这一批加的；
//  先红后绿：`memory…` / `header…` 里断言「记得多的那一种」的几条改前红（改前「元」恒为人民币 / 主币种，头里没有 `yuan_cur`）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct W1bCurrencyTests {

    static let scopes: [KeeperRulesScope] = [.full, .cloud]

    private func reply(_ w: KeeperWorld, _ text: String, _ scope: KeeperRulesScope) async -> KeeperReply {
        await w.engine.reply(text, context: w.context, scope: scope)
    }

    /// 在主币种 `home` 下说一句、取草稿（夹具默认 GBP；说完放回去）。
    private func draft(_ text: String, home: String = "GBP", _ scope: KeeperRulesScope) async throws -> ReceiptDraft? {
        let w = try KeeperWorld()
        let saved = StreetSettings.homeCurrency
        StreetSettings.homeCurrency = home
        defer { StreetSettings.homeCurrency = saved }
        return (await reply(w, text, scope)).outcome.draft
    }

    // MARK: - 判据

    @Test func theRuleReadsYuanAsRenminbi() {
        for text in ["火锅 200 元", "火锅 200元", "打车花了 35 元钱", "咖啡 3 元 5", "在欧尚买了 200 元的东西", "Dollar Shop 5 元"] {
            #expect(KeeperRules.yuanCurrency(text, home: "GBP") == "CNY", "\(text)")
        }
        #expect(KeeperRules.yuanCurrency("火锅 200 元", home: "JPY") == "CNY")          // 日元用户的「元」也是人民币（日元是「円 / 日元」）
    }

    @Test func theRuleLeavesEverythingElseTo1_0() {
        // 「块」跟主币种；「元」后面又跟了币种名、句子别处点名了币种、裸 ¥：都照 1.0 读出来的（这里给 nil）。
        for text in ["火锅 200 块", "咖啡 3 块 5", "火锅 200 元人民币", "火锅 200 元港币", "200 人民币", "午饭 15 英镑", "拉面 ¥1200",
                     "拉面 1200 日元", "拉面 1200 円", "20 欧 200 元", "元旦买花 30", "两百元"] {
            #expect(KeeperRules.yuanCurrency(text, home: "GBP") == nil, "\(text)")
        }
        // 主币种本身叫「元」：「元」就是主币种。
        for home in ["CNY", "HKD", "TWD", "MOP"] {
            #expect(KeeperRules.yuanCurrency("火锅 200 元", home: home) == nil, "\(home)")
        }
    }

    // MARK: - 引擎出草稿（没联网那一档）

    @Test func yuanIsRenminbi() async throws {
        let d = try #require(try await draft("火锅 200 元", .full))
        #expect(d.currencyCode == "CNY")                                            // 改前：GBP（1.0 把「元」当主币种的说法）
        #expect(d.amount == 200)
        let money = try #require(try await draft("打车花了 35 元钱", .full))
        #expect(money.currencyCode == "CNY")
    }

    @Test func kuaiAndNamedCurrenciesStayAsSaid() async throws {
        for (text, code) in Self.asSaid {
            let d = try #require(try await draft(text, .full), "\(text)")
            #expect(d.currencyCode == code, "\(text) → \(d.currencyCode)")
        }
    }

    @Test func yuanIsTheHomeCurrencyWhenHomeIsAYuan() async throws {
        for home in ["CNY", "HKD"] {
            let d = try #require(try await draft("火锅 200 元", home: home, .full), "\(home)")
            #expect(d.currencyCode == home, "\(home) → \(d.currencyCode)")
        }
    }

    nonisolated static let asSaid: [(String, String)] = [("火锅 200 块", "GBP"), ("火锅 200 元人民币", "CNY"), ("200 人民币", "CNY"), ("午饭 15 英镑", "GBP"),
                                             ("拉面 1200 日元", "JPY"), ("午饭 $15", "USD")]

    // MARK: - 联网那一档：引擎不出草稿（W14）

    /// 上面三条用的每一句，联网那一档引擎都不出草稿、只升级（`cloudNoModel`），币种交给工具循环里的模型。
    @Test(arguments: ["火锅 200 元", "打车花了 35 元钱"] + asSaid.map(\.0))
    func onlineTheEngineDraftsNothing(_ text: String) async throws {
        for home in ["GBP", "CNY", "HKD"] {
            let w = try KeeperWorld()
            let saved = StreetSettings.homeCurrency
            StreetSettings.homeCurrency = home
            defer { StreetSettings.homeCurrency = saved }
            let r = await reply(w, text, .cloud)
            #expect(r.outcome.draft == nil, "\(home) \(text) → \(r.outcome.shape)")
            #expect(r.escalation == .cloudNoModel, "\(home) \(text) → \(String(describing: r.escalation))")
        }
    }

    @Test(arguments: scopes)
    func powerAndShopLimitsStayInTheHomeCurrency(_ scope: KeeperRulesScope) async throws {
        let w = try KeeperWorld()
        let power = await reply(w, "电力 1200 元", scope)
        guard case .proposal(let p) = power.outcome, case .setPower(let amount) = p.kind else {
            Issue.record("\(scope) \(power.outcome.shape)"); return
        }
        #expect(amount == 1200)
        #expect(p.summaryZh.contains("£"), "\(p.summaryZh)")                        // 电力只有主币种这一种
        let limit = await reply(try KeeperWorld(), "咖啡额度 120 元", scope)
        guard case .proposal(let l) = limit.outcome, case .setLimit(let shop, let cap) = l.kind else {
            Issue.record("\(scope) \(limit.outcome.shape)"); return
        }
        #expect(shop == "Coffee")
        #expect(cap == 120)
        #expect(l.summaryZh.contains("£"), "\(l.summaryZh)")
    }

    @Test(arguments: scopes)
    func bareYenIsNeverGuessed(_ scope: KeeperRulesScope) async throws {
        // 裸 ¥ 不猜、也不因为「元」的规矩变成人民币：联网升级到工具循环；没联网问一句「日元还是人民币？」（第五批 W16 · RULINGS H5-110 ③，
        // 稿图 85 的追问贴纸；问话照摆、不带升级原因，同「这一张是多少？」）。W16 之前没联网是回「要联网」。
        let r = await reply(try KeeperWorld(), "拉面 ¥1200", scope)
        #expect(r.outcome.draft == nil, "\(scope) \(r.outcome.shape)")
        if scope == .cloud {
            #expect(r.escalation != nil, "\(scope)")
        } else {
            #expect(r.outcome.followUpQuestion == "1200 是日元还是人民币？", "\(scope) \(String(describing: r.outcome.followUpQuestion))")
            #expect(r.escalation == nil, "\(scope) \(String(describing: r.escalation))")
        }
    }

    // MARK: - 没联网那条路上别的几种草稿（联网时这几种交工具循环）

    @Test func incomeLoansAndTheHowMuchAnswerFollowTheRule() async throws {
        let income = try #require((await reply(try KeeperWorld(), "工资 3000 元", .full)).outcome.draft)
        #expect(income.entry == .income)
        #expect(income.currencyCode == "CNY")
        let loan = try #require((await reply(try KeeperWorld(), "问小王借了 500 元", .full)).outcome.draft)
        #expect(loan.entry == .borrowed)
        #expect(loan.currencyCode == "CNY")
        // 问「多少钱？」时答「30 元」：人民币；答「30 块」：主币种。
        for (answer, code) in [("30 元", "CNY"), ("30 块", "GBP")] {
            let w = try KeeperWorld()
            _ = await reply(w, "买了杯咖啡", .full)
            let d = try #require((await reply(w, answer, .full)).outcome.draft, "\(answer)")
            #expect(d.currencyCode == code, "\(answer) → \(d.currencyCode)")
            #expect(d.amount == 30)
        }
        // 「咖啡 3块5」= 3.5，主币种；「咖啡 3 块 5」（中间有空格）1.0 读成两个数，问「这一张是多少？」，贴纸印的是主币种。
        let kuai = try #require((await reply(try KeeperWorld(), "咖啡 3块5", .full)).outcome.draft)
        #expect(kuai.currencyCode == "GBP")
        #expect(kuai.amount == 3.5)
        let spaced = await reply(try KeeperWorld(), "咖啡 3 块 5", .full)
        #expect(spaced.outcome.followUpChips == ["£3.00", "£5.00"], "\(spaced.outcome.shape)")
        // 「咖啡 3 元 5」「咖啡 3元5」1.0 都读成两个数（「块」不空格时它读得出 3.5，「元」读不出）：贴纸只能印主币种 ⇒ 没联网回「要联网」，
        // ⛔ 不摆印着 £ 的贴纸（点了就是一笔记错币种的账）。「咖啡 3.5 元」读得出 ⇒ 人民币 3.5。
        for text in ["咖啡 3 元 5", "咖啡 3元5"] {
            let r = await reply(try KeeperWorld(), text, .full)
            #expect(r.outcome.draft == nil, "\(text)")
            #expect(r.escalation.map { $0.promptsCloudOnDevice && !$0.keepsOnDeviceLine } == true, "\(text) → \(r.outcome.shape)")
        }
        let yuanDecimal = try #require((await reply(try KeeperWorld(), "咖啡 3.5 元", .full)).outcome.draft)
        #expect(yuanDecimal.currencyCode == "CNY")
        #expect(yuanDecimal.amount == 3.5)
    }

    // MARK: - 下游（总控交代的第 3 条：照现有外币的流程走到哪一步）

    @Test func aRenminbiDraftPaysOntoItsOwnStreet() async throws {
        let w = try KeeperWorld()
        #expect(StreetEngine.currencies(context: w.context).contains("CNY") == false)  // 夹具里还没有人民币那条街
        let r = await reply(w, "火锅 200 元", .full)
        let d = try #require(r.outcome.draft)
        #expect(d.currencyCode == "CNY")
        #expect(r.outcome.keeperLine?.contains("记在人民币街，不和英镑相加。") == true, "\(r.outcome.shape)")
        // 草稿卡上的大号金额与钮（`KeeperDraftCardCopy` 用 `STMoney`）：人民币和日元印的是同一个「¥」，只差小数位。
        #expect(STMoney.exact(200, "CNY") == "¥200.00")
        #expect(STMoney.exact(200, "JPY") == "¥200")
        // 付掉（同草稿卡上的「付款」钮 → `ReceiptWriter.pay`）：落一张人民币的小票，人民币街自己出现（街是按小票现算的）。
        let food = try #require(ShopNaming.resolve("Food", context: w.context))
        var paying = d
        paying.shopID = food.id
        paying.shopName = food.name
        let paid = try ReceiptWriter.pay(paying, shop: food, learn: false, context: w.context, now: KeeperWorld.now)
        #expect(w.transaction(paid.receiptID)?.currencyCode == "CNY")
        #expect(StreetEngine.currencies(context: w.context).contains("CNY"))
    }

    // MARK: - 「元」的记忆（第五批 W19 · RULINGS H5-111）

    /// 记一张店里的小票（商户用品类名；`source` 默认手记）。
    @discardableResult
    private func receipt(_ w: KeeperWorld, _ cur: String, day: Int, source: String? = ReceiptSource.manual,
                         entryKind: String? = nil, billID: UUID? = nil) -> Transaction {
        let date = MockupFixture.date(2026, 11, day, 12, 0)
        let t = Transaction(amount: 30, currencyCode: cur, merchant: "W19 面馆", date: date, category: "Food", createdAt: date,
                            entryKind: entryKind, source: source, billID: billID)
        w.context.insert(t)
        return t
    }

    /// 在主币种 `home` 下、库里先记好 `seed` 再说一句（没联网那一档），取草稿。
    private func draft(_ text: String, home: String, seed: (KeeperWorld) -> Void) async throws -> ReceiptDraft? {
        let w = try KeeperWorld()
        let saved = StreetSettings.homeCurrency
        StreetSettings.homeCurrency = home
        defer { StreetSettings.homeCurrency = saved }
        seed(w)
        try w.context.save()
        return (await reply(w, text, .full)).outcome.draft
    }

    @Test func memoryRuleCountsTheRecentYuanCurrencies() {
        // 记得多的那一种赢
        #expect(KeeperYuanMemory.resolve(recent: ["TWD", "TWD", "CNY"], home: "GBP") == "TWD")
        #expect(KeeperYuanMemory.resolve(recent: ["CNY", "CNY", "TWD"], home: "TWD") == "CNY")
        #expect(KeeperYuanMemory.resolve(recent: ["mop", "MOP", "HKD"], home: "GBP") == "MOP")
        // 打平 / 没有记录 ⇒ 老办法（主币种叫「元」就是主币种，否则人民币）
        #expect(KeeperYuanMemory.resolve(recent: ["TWD", "HKD"], home: "GBP") == "CNY")
        #expect(KeeperYuanMemory.resolve(recent: ["TWD", "CNY"], home: "HKD") == "HKD")
        #expect(KeeperYuanMemory.resolve(recent: [], home: "GBP") == "CNY")
        #expect(KeeperYuanMemory.resolve(recent: [], home: "TWD") == "TWD")
        // 四种之外的币不算
        #expect(KeeperYuanMemory.resolve(recent: ["JPY", "JPY", "USD"], home: "GBP") == "CNY")
        // 只看最近 30 张（调用方已按新到旧排好）：第 31 张起不算
        #expect(KeeperYuanMemory.resolve(recent: Array(repeating: "CNY", count: 15) + Array(repeating: "TWD", count: 15) + ["TWD"], home: "GBP") == "CNY")
    }

    @Test func memoryReadsOnlyReceiptsTheUserAdded() throws {
        let w = try KeeperWorld()
        // 夹具（稿图数据集）里没有四种「元」的小票 ⇒ 老办法
        #expect(KeeperYuanMemory.current(context: w.context, home: "GBP") == "CNY")
        #expect(KeeperYuanMemory.current(context: w.context, home: "HKD") == "HKD")
        receipt(w, "CNY", day: 1)
        // 自动打的（固定账单两种写法、金库自动存、收摊结算）和钱庄的行都不算
        receipt(w, "TWD", day: 2, source: ReceiptSource.bill)
        receipt(w, "TWD", day: 3, source: "bill-power")
        receipt(w, "TWD", day: 4, source: nil, billID: UUID())
        receipt(w, "TWD", day: 5, source: ReceiptSource.autoSave)
        receipt(w, "TWD", day: 6, source: ReceiptSource.settlement)
        receipt(w, "TWD", day: 7, entryKind: LedgerEntryKind.income.rawValue)
        try w.context.save()
        #expect(KeeperYuanMemory.current(context: w.context, home: "GBP") == "CNY")
        // 掌柜记的、快捷指令记的、没写来源的旧行都算
        receipt(w, "TWD", day: 8, source: ReceiptSource.keeper)
        receipt(w, "TWD", day: 9, source: nil)
        try w.context.save()
        #expect(KeeperYuanMemory.current(context: w.context, home: "GBP") == "TWD")
    }

    @Test func memoryWindowIsTheLatestThirty() throws {
        let w = try KeeperWorld()
        for i in 0..<20 { receipt(w, "TWD", day: 1).date = MockupFixture.date(2026, 10, 1 + i, 12, 0) }     // 旧的 20 张台币
        for day in 1...16 { receipt(w, "CNY", day: day) }                                                  // 新的 16 张人民币
        try w.context.save()
        // 最近 30 张 = 16 张人民币 + 14 张台币 ⇒ 人民币（全看的话台币 20 张多）
        #expect(KeeperYuanMemory.current(context: w.context, home: "GBP") == "CNY")
    }

    @Test func memoryMoreTaiwanDollarsMakesYuanTWD() async throws {
        // 主币种英镑，台币记得比人民币多 ⇒「元」= TWD（改前：CNY）
        let seed: (KeeperWorld) -> Void = { w in
            for day in 1...3 { self.receipt(w, "TWD", day: day) }
            self.receipt(w, "CNY", day: 4)
        }
        let d = try #require(try await draft("火锅 200 元", home: "GBP", seed: seed))
        #expect(d.currencyCode == "TWD", "\(d.currencyCode)")
        // 点了名的不受影响；「块」照旧主币种
        for (text, code) in [("火锅 200 人民币", "CNY"), ("火锅 200 元人民币", "CNY"), ("火锅 200 块", "GBP"), ("午饭 15 英镑", "GBP"),
                             ("拉面 1200 日元", "JPY")] {
            let named = try #require(try await draft(text, home: "GBP", seed: seed), "\(text)")
            #expect(named.currencyCode == code, "\(text) → \(named.currencyCode)")
        }
        // 进账也照记忆
        let income = try #require(try await draft("工资 3000 元", home: "GBP", seed: seed))
        #expect(income.currencyCode == "TWD")
    }

    @Test func memoryMoreRenminbiOverridesAYuanHomeCurrency() async throws {
        // 主币种新台币，人民币记得多 ⇒「元」= CNY（改前：TWD，主币种）
        let d = try #require(try await draft("火锅 200 元", home: "TWD") { w in
            for day in 1...2 { self.receipt(w, "CNY", day: day) }
            self.receipt(w, "TWD", day: 3)
        })
        #expect(d.currencyCode == "CNY", "\(d.currencyCode)")
        // 「块」照旧主币种
        let kuai = try #require(try await draft("火锅 200 块", home: "TWD") { w in
            for day in 1...2 { self.receipt(w, "CNY", day: day) }
        })
        #expect(kuai.currencyCode == "TWD", "\(kuai.currencyCode)")
    }

    @Test func memoryTieAndNoRecordsKeepTheOldRule() async throws {
        // 打平（台币 2、人民币 2）⇒ 老办法：主币种英镑 → 人民币，主币种港币 → 港币
        let tie: (KeeperWorld) -> Void = { w in
            for day in 1...2 { self.receipt(w, "TWD", day: day) }
            for day in 3...4 { self.receipt(w, "CNY", day: day) }
        }
        #expect(try await draft("火锅 200 元", home: "GBP", seed: tie)?.currencyCode == "CNY")
        #expect(try await draft("火锅 200 元", home: "HKD", seed: tie)?.currencyCode == "HKD")
        // 只有自动打的账单是台币 ⇒ 不算，照老办法
        let bills: (KeeperWorld) -> Void = { w in
            for day in 1...3 { self.receipt(w, "TWD", day: day, source: ReceiptSource.bill) }
        }
        #expect(try await draft("火锅 200 元", home: "GBP", seed: bills)?.currencyCode == "CNY")
    }

    @Test func memoryDoesNotTouchPower() async throws {
        let w = try KeeperWorld()
        for day in 1...3 { receipt(w, "TWD", day: day) }
        try w.context.save()
        let power = await reply(w, "电力 1200 元", .full)
        guard case .proposal(let p) = power.outcome, case .setPower = p.kind else { Issue.record("\(power.outcome.shape)"); return }
        #expect(p.summaryZh.contains("£"), "\(p.summaryZh)")
    }

    // MARK: 上下文头里的 `yuan_cur`（联网那条路：模型照这一格给币种，App 不另加核对）

    private func header(_ w: KeeperWorld) -> AssistantJSON {
        let services = AssistantServices(presenter: AssistantPresenter(), previews: AssistantPreviewStore(), handles: AssistantHandleStore(),
                                         help: AssistantHelpIndex(sections: []), eval: AssistantEvalState())
        let ctx = AssistantToolContext(modelContext: w.context, now: MockupFixture.now, lang: "zh-Hans", services: services)
        return AssistantContextHeader.make(ctx: ctx, lastReceiptID: nil)
    }

    @Test func headerCarriesYuanCurInEveryCase() throws {
        let saved = StreetSettings.homeCurrency
        defer { StreetSettings.homeCurrency = saved }
        // 没有记录：主币种英镑 / 日元 → CNY；主币种叫「元」的 → 主币种
        for (home, expected) in [("GBP", "CNY"), ("JPY", "CNY"), ("CNY", "CNY"), ("HKD", "HKD"), ("TWD", "TWD"), ("MOP", "MOP")] {
            let w = try KeeperWorld()
            StreetSettings.homeCurrency = home
            #expect(header(w)["yuan_cur"]?.stringValue == expected, "\(home)")
            #expect(header(w)["home_cur"]?.stringValue == home)
        }
        // 记得多的那一种
        let w = try KeeperWorld()
        StreetSettings.homeCurrency = "GBP"
        for day in 1...3 { receipt(w, "TWD", day: day) }
        receipt(w, "CNY", day: 4)
        try w.context.save()
        #expect(header(w)["yuan_cur"]?.stringValue == "TWD")
        StreetSettings.homeCurrency = "TWD"
        for day in 5...9 { receipt(w, "CNY", day: day) }
        try w.context.save()
        #expect(header(w)["yuan_cur"]?.stringValue == "CNY")
        // 打平（台币 6、人民币 6）⇒ 老办法（主币种台币 → TWD）
        for day in 10...12 { receipt(w, "TWD", day: day) }
        try w.context.save()
        #expect(header(w)["yuan_cur"]?.stringValue == "TWD")
        // 自动打的账单不算
        for day in 13...20 { receipt(w, "HKD", day: day, source: ReceiptSource.bill) }
        try w.context.save()
        #expect(header(w)["yuan_cur"]?.stringValue == "TWD")
    }
}
