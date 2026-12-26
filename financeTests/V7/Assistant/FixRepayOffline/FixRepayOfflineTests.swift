//
//  FixRepayOfflineTests.swift
//  financeTests · v7 小修：没联网时借还那几句的币种（`KeeperEngine.loanReply` / `counterpartyDraft`）
//
//  起因（上一轮复核，主币种英镑）：没联网时借还走掌柜的规则引擎，币种只认「元」，别的一律落主币种 ——
//  ① 点了名、没说币种：阿森只欠我 ¥3,000，「阿森还我 3000」/ `Ken paid me back 3000`、「还给阿森 3000」/ `I paid Ken back 3000` 摆英镑卡，
//     按了记 £3,000，日元欠条原样；
//  ② 明说了币种也不认：「阿森还我 3000 日元」「¥3000」`3000 yen`「3000 人民币」都是英镑卡；借入同样（「问阿森借了 3000 日元」摆 £3,000.00）。
//  所有者 / 总控定的新规矩（只改没联网那一段；联网时这一段开头照旧 `cloudRuleOff`）：
//  · 「这句话明说的币种」= 「元」→ 1.0 记账那条路读币种用的 `currencyPrior` → 日本 / 中国地名定下来的裸 ¥ → 「円」；都没有 = 没说（「块」也算没说）。
//  · 借入 / 别人问我借：明说的 ?? 主币种（不跟旧欠条走；说了「块」也是主币种）。
//  · 别人还我 / 我还别人，点了名：明说的；没明说（含说了「块」）⇒ 跟这个人在这一侧的欠条走（有主币种那一组用它，没有就取他最近那一组，
//    一张都没有 = 主币种）。「块」不算明说了币种（所有者 / 总控 11-17 定）：对方只欠外币时把「3000 块」记成主币种，就是这次要修的那种错。
//  · 没点名、恰好一个人：选组的规矩照旧，只是「句子那种币种」改用明说的（「块」在这一支不管）；没点名、两个人以上：先问「谁」，答了之后按问之前明说的币种记
//    （没说、含说了「块」⇒ 跟答的那个人走）。
//  · 裸 ¥ 分不清日元人民币 ⇒ 问「3000 是日元还是人民币？」+ 两颗贴纸，答了照那一种重新走借还；答了别的 = 这一问作废；「算了」照收。
//
//  这份钉：
//  · 点了名没说币种（中 / 英 × 收回 / 还钱）、主币种那组也有 / 两组都是外币 / 没欠条；
//  · 明说了币种（日元 / yen / 人民币 / 元 / 英镑 / £）、明说的赢；点了名说了「块」= 什么都没说、跟欠条走；
//  · 裸 ¥ 先问一句、答了出卡、问了之后说新的一句 / 「算了」；没点名而那一侧没有人时不问；主币种是 CNY / JPY 时裸 ¥ = 主币种；
//  · 借入 / 别人问我借；
//  · 没点名（一个人 / 两个人以上先问谁 / 没有人 / 只有我还的那一侧）；
//  · 借出走 1.0 的「记」那一支不变；联网（`.cloud`）这几句照旧交工具循环（`cloudRuleOff`）；`continuesThread` 认答案。
//  都是端到端：`F5World(consent: .declined)` 走没联网的会话，按卡照 `approve` → `settle`，看按了之后新多出来的交易和欠条还剩多少。
//  夹具里不用真公司名。⛔ 不连网、不出现任何 key、不跑真模型。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct FixRepayOfflineTests {

    // MARK: 小件

    private func world(_ lang: String) throws -> F5World {
        try F5World(lang: lang, consent: .declined, deviceReady: true)
    }

    private func allTx(_ ctx: ModelContext) -> [Transaction] {
        (try? ctx.fetch(FetchDescriptor<Transaction>())) ?? []
    }

    /// 加一张欠条（`hoursAgo` 越大越早，分「最近」用），回那张欠条的 id。
    @discardableResult
    private func addIOU(_ w: F5World, _ direction: IOURow.Direction, _ who: String, _ amount: Double, _ currency: String,
                        hoursAgo: Double = 0) throws -> UUID {
        let at = MockupFixture.now.addingTimeInterval(-3600 * hoursAgo)
        try IOUEngine.addIOU(direction, who: who, amount: amount, currency: currency, context: w.context, now: at)
        let rows = direction == .owedToMe ? IOUEngine.owedToMe(context: w.context) : IOUEngine.iOwe(context: w.context)
        let hit = rows.first { $0.who == who && $0.currency == currency && $0.original == amount }
        return try #require(hit, "前提：加上了 \(who) 的 \(currency) 欠条").iouID
    }

    /// 一张欠条还剩多少（最小单位：¥3,000 = 3000，£100 = 10000；没找到 = -1）。
    private func remainingMinor(_ id: UUID, _ ctx: ModelContext) -> Int {
        guard let row = IOUEngine.row(id, context: ctx) else { return -1 }
        return Int(BankKit.minor(row.remaining, row.currency).rounded())
    }

    /// 清掉某一侧（非报销）的全部欠条（夹具里自带的那几张），并核清空了。
    private func clearSide(_ ctx: ModelContext, owedToMe: Bool) throws {
        let rows = owedToMe ? IOUEngine.owedToMe(context: ctx) : IOUEngine.iOwe(context: ctx)
        for row in rows where row.kind != .claim { try IOUEngine.deleteIOU(row.iouID, context: ctx) }
        let left = (owedToMe ? IOUEngine.owedToMe(context: ctx) : IOUEngine.iOwe(context: ctx)).filter { $0.kind != .claim }
        try #require(left.isEmpty, "前提：清完之后这一侧（非报销）还剩 \(left.count) 张")
    }

    /// 这一轮的贴纸。
    private func chips(_ turn: KeeperChatTurn) -> [String] {
        var out: [String] = []
        for block in turn.blocks {
            if case .picks(let picks) = block { out += picks.items.map { $0.title } }
        }
        return out
    }

    /// 这一轮摆了什么（失败信息里带上）。
    private func shown(_ turn: KeeperChatTurn) -> String {
        var card = "无"
        if let d = turn.draftCard?.draft {
            let amount = d.amount.map { String($0) } ?? "nil"
            let merchant = d.merchant ?? "nil"
            card = "entry \(d.entry.rawValue) / 币种 \(d.currencyCode) / 金额 \(amount) / 商户 \(merchant)"
        }
        let say = turn.say?.text ?? "无"
        return "blockNames \(turn.blockNames) / 掌柜的话「\(say)」/ 贴纸 \(chips(turn)) / 草稿卡 \(card)"
    }

    /// 说一句（`answer` 不为 nil = 先问了一句、再答），核这张草稿卡，要按就按「付款」。回按了之后新多出来的交易（没按 = 空）。
    /// 核的东西：entry / 币种 / 金额 / 商户；卡上大数底下那行币种（主币种不印、外币印那一种）；掌柜那句话里的金额是卡上那种币种；按之前账没变；
    /// 按了之后 `card.state == .applied`、新多出来的交易全是这种币种。`yenQuestion` = 第一轮应该是「日元还是人民币？」那一问。
    /// `home` = 这一局的主币种（默认夹具的 GBP；改过主币种的那条测试传自己的）：卡上币种行只在币种不是主币种时印。
    @discardableResult
    private func run(_ w: F5World, _ sentence: String, answer: String? = nil, yenQuestion: Bool = false, entry: ReceiptEntry,
                     currency: String, amount: Double = 3000, merchant: String, home: String = "GBP",
                     press: Bool) async -> [Transaction] {
        let beforeIDs = Set(allTx(w.context).map(\.id))
        let digestBefore = w.digest
        var turn = await w.say(sentence)
        var tag = "「\(sentence)」"
        if let answer {
            let asked = shown(turn)
            #expect(turn.draftCard == nil, "\(tag)还没问完就摆了草稿卡；\(asked)")
            #expect(w.digest == digestBefore, "\(tag)问的时候账变了；\(asked)")
            if yenQuestion {
                let q = KeeperCopy.yenOrYuan(amount: KeeperOfflineRules.yenAmountText(sentence), w.lang)
                let askedSay = turn.say?.text
                #expect(askedSay == q.question, "\(tag)问的话不对；\(asked)")
                #expect(chips(turn) == q.chips, "\(tag)贴纸不对；\(asked)")
            }
            turn = await w.say(answer)
            tag += "答「\(answer)」"
        }
        guard let card = turn.draftCard else {
            Issue.record("\(tag)没摆草稿卡；\(shown(turn))")
            return []
        }
        let d = card.draft
        let line = turn.say?.text ?? ""
        let there = shown(turn)
        #expect(d.entry == entry, "\(tag)草稿 entry 不对；\(there)")
        #expect(d.currencyCode == currency, "\(tag)草稿币种不对；\(there)")
        #expect(d.amount == amount, "\(tag)草稿金额不对；\(there)")
        #expect(d.merchant == merchant, "\(tag)草稿商户不对；\(there)")
        let faceCode = KeeperDraftCardCopy.face(model: card, context: w.context, now: MockupFixture.now, lang: w.lang).currency?.code
        let expectedFace: String? = currency == home ? nil : currency
        let faceText = faceCode ?? "无"
        let expectedText = expectedFace ?? "无"
        #expect(faceCode == expectedFace, "\(tag)卡上币种那一行是 \(faceText)，预期 \(expectedText)；\(there)")
        let money = KeeperMoney.exact(amount, currency)
        #expect(line.contains(money), "\(tag)掌柜那句话里没有 \(money)；\(there)")
        if currency != home {
            let homeMoney = KeeperMoney.exact(amount, home)
            #expect(!line.contains(homeMoney), "\(tag)掌柜那句话里有主币种金额 \(homeMoney)；\(there)")
        }
        #expect(w.digest == digestBefore, "\(tag)按之前账变了；\(there)")
        guard press else { return [] }
        w.actions.approve(card.previewID)
        await w.settle()
        #expect(card.state == .applied, "\(tag)按了之后 card.state \(card.state)；\(there)")
        let fresh = allTx(w.context).filter { !beforeIDs.contains($0.id) }
        let codes = fresh.map(\.currencyCode)
        let allSame = fresh.allSatisfy { $0.currencyCode == currency }
        #expect(!fresh.isEmpty && allSame, "\(tag)按了之后新多出来的交易币种 \(codes)，预期全是 \(currency)；\(there)")
        return fresh
    }

    // MARK: 点了名、没说币种 ⇒ 跟这个人这一侧的欠条走

    @Test("点了名没说币种：只有一张 ¥3,000 的欠条，「阿森还我 3000」/ \"Ken paid me back 3000\" ⇒ 收回 JPY、按了全是 JPY、日元欠条结清")
    func gotBackWithoutCurrencyFollowsTheOnlyIOU() async throws {
        for (lang, who, sentence) in [("zh-Hans", "阿森", "阿森还我 3000"), ("en", "Ken", "Ken paid me back 3000")] {
            let w = try world(lang)
            let id = try addIOU(w, .owedToMe, who, 3000, "JPY")
            await run(w, sentence, entry: .gotBack, currency: "JPY", merchant: who, press: true)
            let left = remainingMinor(id, w.context)
            #expect(left == 0, "「\(sentence)」之后日元欠条剩 \(left)，预期 0")
        }
    }

    @Test("点了名没说币种：我只欠一张 ¥3,000，「还给阿森 3000」/ \"I paid Ken back 3000\" ⇒ 还钱 JPY、按了全是 JPY、日元欠条结清")
    func repaidWithoutCurrencyFollowsTheOnlyIOU() async throws {
        for (lang, who, sentence) in [("zh-Hans", "阿森", "还给阿森 3000"), ("en", "Ken", "I paid Ken back 3000")] {
            let w = try world(lang)
            let id = try addIOU(w, .iOwe, who, 3000, "JPY")
            await run(w, sentence, entry: .repaid, currency: "JPY", merchant: who, press: true)
            let left = remainingMinor(id, w.context)
            #expect(left == 0, "「\(sentence)」之后日元欠条剩 \(left)，预期 0")
        }
    }

    @Test("点了名没说币种：他这一侧有主币种那一组 ⇒ GBP（阿森欠我 £100 + ¥3,000，两个方向各一遍）")
    func namedPrefersTheHomeGroup() async throws {
        let a = try world("zh-Hans")
        let gbpA = try addIOU(a, .owedToMe, "阿森", 100, "GBP", hoursAgo: 2)
        let jpyA = try addIOU(a, .owedToMe, "阿森", 3000, "JPY", hoursAgo: 1)
        await run(a, "阿森还我 100", entry: .gotBack, currency: "GBP", amount: 100, merchant: "阿森", press: true)
        let gbpLeftA = remainingMinor(gbpA, a.context)
        let jpyLeftA = remainingMinor(jpyA, a.context)
        #expect(gbpLeftA == 0, "英镑那张剩 \(gbpLeftA)，预期 0")
        #expect(jpyLeftA == 3000, "日元那张剩 \(jpyLeftA)，预期 3000（不该动）")

        let b = try world("zh-Hans")
        let gbpB = try addIOU(b, .iOwe, "阿森", 100, "GBP", hoursAgo: 2)
        let jpyB = try addIOU(b, .iOwe, "阿森", 3000, "JPY", hoursAgo: 1)
        await run(b, "还给阿森 100", entry: .repaid, currency: "GBP", amount: 100, merchant: "阿森", press: true)
        let gbpLeftB = remainingMinor(gbpB, b.context)
        let jpyLeftB = remainingMinor(jpyB, b.context)
        #expect(gbpLeftB == 0, "我欠的英镑那张剩 \(gbpLeftB)，预期 0")
        #expect(jpyLeftB == 3000, "我欠的日元那张剩 \(jpyLeftB)，预期 3000（不该动）")
    }

    @Test("点了名没说币种：两组都是外币 ⇒ 取最近那一组（阿森欠我 ¥3,000（早）+ €40（晚），「阿森还我 40」⇒ EUR）")
    func namedTakesTheLatestForeignGroup() async throws {
        let w = try world("zh-Hans")
        let jpy = try addIOU(w, .owedToMe, "阿森", 3000, "JPY", hoursAgo: 3)
        let eur = try addIOU(w, .owedToMe, "阿森", 40, "EUR", hoursAgo: 1)
        await run(w, "阿森还我 40", entry: .gotBack, currency: "EUR", amount: 40, merchant: "阿森", press: true)
        let eurLeft = remainingMinor(eur, w.context)
        let jpyLeft = remainingMinor(jpy, w.context)
        #expect(eurLeft == 0, "欧元那张剩 \(eurLeft)，预期 0")
        #expect(jpyLeft == 3000, "日元那张剩 \(jpyLeft)，预期 3000（不该动）")
    }

    @Test("点了名没说币种：他这一侧一张都没有 ⇒ 主币种 GBP（「路人甲还我 50」「还给路人甲 50」）")
    func namedWithNoIOUIsTheHomeCurrency() async throws {
        let a = try world("zh-Hans")
        await run(a, "路人甲还我 50", entry: .gotBack, currency: "GBP", amount: 50, merchant: "路人甲", press: false)
        let b = try world("zh-Hans")
        await run(b, "还给路人甲 50", entry: .repaid, currency: "GBP", amount: 50, merchant: "路人甲", press: false)
    }

    // MARK: 明说了币种

    @Test("明说了币种：阿森只欠我 ¥3,000，「日元 / 人民币 / 元 / 英镑 / £」各按明说的（日元的按了结清）")
    func saidCurrencyWinsOnGotBack() async throws {
        let said: [(sentence: String, code: String)] = [
            ("阿森还我 3000 日元", "JPY"), ("阿森还我 3000 人民币", "CNY"), ("阿森还我 3000 元", "CNY"),
            ("阿森还我 3000 英镑", "GBP"), ("阿森还我 £3000", "GBP"),
        ]
        for item in said {
            let w = try world("zh-Hans")
            let id = try addIOU(w, .owedToMe, "阿森", 3000, "JPY")
            await run(w, item.sentence, entry: .gotBack, currency: item.code, merchant: "阿森", press: item.code == "JPY")
            let left = remainingMinor(id, w.context)
            let expected = item.code == "JPY" ? 0 : 3000
            #expect(left == expected, "「\(item.sentence)」之后日元欠条剩 \(left)，预期 \(expected)")
        }
    }

    @Test("明说了币种：英文 \"Ken paid me back 3000 yen\" ⇒ JPY、按了结清；\"Ken paid me back 3000 pounds\" ⇒ GBP")
    func saidCurrencyWinsInEnglish() async throws {
        let a = try world("en")
        let idA = try addIOU(a, .owedToMe, "Ken", 3000, "JPY")
        await run(a, "Ken paid me back 3000 yen", entry: .gotBack, currency: "JPY", merchant: "Ken", press: true)
        let leftA = remainingMinor(idA, a.context)
        #expect(leftA == 0, "日元欠条剩 \(leftA)，预期 0")

        let b = try world("en")
        try addIOU(b, .owedToMe, "Ken", 3000, "JPY")
        await run(b, "Ken paid me back 3000 pounds", entry: .gotBack, currency: "GBP", merchant: "Ken", press: false)
    }

    @Test("明说了币种（我还别人）：我欠阿森 ¥3,000，「还给阿森 3000 日元」⇒ JPY、按了结清；「还给阿森 3000 英镑」⇒ GBP")
    func saidCurrencyWinsOnRepaid() async throws {
        let a = try world("zh-Hans")
        let idA = try addIOU(a, .iOwe, "阿森", 3000, "JPY")
        await run(a, "还给阿森 3000 日元", entry: .repaid, currency: "JPY", merchant: "阿森", press: true)
        let leftA = remainingMinor(idA, a.context)
        #expect(leftA == 0, "日元欠条剩 \(leftA)，预期 0")

        let b = try world("zh-Hans")
        try addIOU(b, .iOwe, "阿森", 3000, "JPY")
        await run(b, "还给阿森 3000 英镑", entry: .repaid, currency: "GBP", merchant: "阿森", press: false)
    }

    @Test("点了名说了「块」不算明说币种、照没说办：阿森欠我 £100 + ¥3,000「阿森还我 100 块」⇒ GBP；「路人甲还我 50 块」（没欠条）⇒ GBP；我只欠阿森 ¥3,000「还给阿森 3000 块」⇒ JPY、按了结清")
    func namedSaidKuaiFollowsTheIOUsLikeSayingNothing() async throws {
        let a = try world("zh-Hans")
        let gbp = try addIOU(a, .owedToMe, "阿森", 100, "GBP", hoursAgo: 2)
        let jpy = try addIOU(a, .owedToMe, "阿森", 3000, "JPY", hoursAgo: 1)
        await run(a, "阿森还我 100 块", entry: .gotBack, currency: "GBP", amount: 100, merchant: "阿森", press: true)
        let gbpLeft = remainingMinor(gbp, a.context)
        let jpyLeft = remainingMinor(jpy, a.context)
        #expect(gbpLeft == 0, "英镑那张剩 \(gbpLeft)，预期 0")
        #expect(jpyLeft == 3000, "日元那张剩 \(jpyLeft)，预期 3000（不动）")

        let b = try world("zh-Hans")
        await run(b, "路人甲还我 50 块", entry: .gotBack, currency: "GBP", amount: 50, merchant: "路人甲", press: false)

        let c = try world("zh-Hans")
        let owed = try addIOU(c, .iOwe, "阿森", 3000, "JPY")
        await run(c, "还给阿森 3000 块", entry: .repaid, currency: "JPY", merchant: "阿森", press: true)
        let owedLeft = remainingMinor(owed, c.context)
        #expect(owedLeft == 0, "日元欠条剩 \(owedLeft)，预期 0")
    }

    // MARK: 裸 ¥：先问一句

    @Test("裸 ¥：「阿森还我 ¥3000」⇒ 不摆卡、问「3000 是日元还是人民币？」+ 两颗贴纸、账不动；答「日元」⇒ JPY 收回卡、按了结清")
    func bareYenAsksThenGotBack() async throws {
        let w = try world("zh-Hans")
        let id = try addIOU(w, .owedToMe, "阿森", 3000, "JPY")
        await run(w, "阿森还我 ¥3000", answer: "日元", yenQuestion: true, entry: .gotBack, currency: "JPY", merchant: "阿森", press: true)
        let left = remainingMinor(id, w.context)
        #expect(left == 0, "日元欠条剩 \(left)，预期 0")
    }

    @Test("裸 ¥（英文）：\"Ken paid me back ¥3000\" ⇒ 问 \"Is 3000 yen or yuan?\"；答 \"yen\" ⇒ JPY 收回卡、按了结清")
    func bareYenAsksThenGotBackInEnglish() async throws {
        let w = try world("en")
        let id = try addIOU(w, .owedToMe, "Ken", 3000, "JPY")
        await run(w, "Ken paid me back ¥3000", answer: "yen", yenQuestion: true, entry: .gotBack, currency: "JPY", merchant: "Ken", press: true)
        let left = remainingMinor(id, w.context)
        #expect(left == 0, "日元欠条剩 \(left)，预期 0")
    }

    @Test("裸 ¥（我还别人）：「还给阿森 ¥3000」答贴纸「¥ 日元」⇒ JPY 还钱卡、按了结清；答「人民币」⇒ CNY")
    func bareYenAsksThenRepaid() async throws {
        let a = try world("zh-Hans")
        let idA = try addIOU(a, .iOwe, "阿森", 3000, "JPY")
        await run(a, "还给阿森 ¥3000", answer: "¥ 日元", yenQuestion: true, entry: .repaid, currency: "JPY", merchant: "阿森", press: true)
        let leftA = remainingMinor(idA, a.context)
        #expect(leftA == 0, "日元欠条剩 \(leftA)，预期 0")

        let b = try world("zh-Hans")
        try addIOU(b, .iOwe, "阿森", 3000, "JPY")
        await run(b, "还给阿森 ¥3000", answer: "人民币", yenQuestion: true, entry: .repaid, currency: "CNY", merchant: "阿森", press: false)
    }

    @Test("裸 ¥（借入）：「跟阿森借了 ¥3000」答「人民币」⇒ 借入 CNY 卡、按了多一张 CNY 的「我欠」欠条")
    func bareYenAsksThenBorrowed() async throws {
        let w = try world("zh-Hans")
        await run(w, "跟阿森借了 ¥3000", answer: "人民币", yenQuestion: true, entry: .borrowed, currency: "CNY", merchant: "阿森", press: true)
        let rows = IOUEngine.iOwe(context: w.context).filter { $0.who == "阿森" && $0.currency == "CNY" && $0.original == 3000 }
        #expect(rows.count == 1, "按了之后我欠阿森 CNY 3000 的欠条有 \(rows.count) 张，预期 1")
    }

    @Test("裸 ¥（没点名）：「他还我 ¥3000」先问日元还是人民币，答「日元」⇒ 那一侧只有阿森一个人 ⇒ JPY 收回卡")
    func bareYenWithoutANameAsksThenFindsTheOnlyPerson() async throws {
        let w = try world("zh-Hans")
        try clearSide(w.context, owedToMe: true)
        let id = try addIOU(w, .owedToMe, "阿森", 3000, "JPY")
        await run(w, "他还我 ¥3000", answer: "日元", yenQuestion: true, entry: .gotBack, currency: "JPY", merchant: "阿森", press: true)
        let left = remainingMinor(id, w.context)
        #expect(left == 0, "日元欠条剩 \(left)，预期 0")
    }

    @Test("问了「日元还是人民币？」之后说一句新的花销 ⇒ 那一问作废、照新的一句办（不摆借还卡、日元欠条不动）；「算了」照收")
    func aNewSentenceOrCancelDropsTheYenQuestion() async throws {
        let a = try world("zh-Hans")
        let idA = try addIOU(a, .owedToMe, "阿森", 3000, "JPY")
        let askA = await a.say("阿森还我 ¥3000")
        #expect(askA.draftCard == nil, "不该摆卡；\(shown(askA))")
        let next = await a.say("咖啡 3.5")
        let card = next.draftCard
        let there = shown(next)
        #expect(card != nil, "新的一句没摆草稿卡；\(there)")
        if let d = card?.draft {
            #expect(d.entry == .spend, "新的一句 entry \(d.entry.rawValue)；\(there)")
            #expect(d.amount == 3.5, "新的一句金额；\(there)")
            #expect(d.currencyCode == "GBP", "新的一句币种；\(there)")
        }
        let leftA = remainingMinor(idA, a.context)
        #expect(leftA == 3000, "日元欠条剩 \(leftA)，预期 3000（不动）")

        let b = try world("zh-Hans")
        let idB = try addIOU(b, .owedToMe, "阿森", 3000, "JPY")
        let digestBefore = b.digest
        _ = await b.say("阿森还我 ¥3000")
        let cancelled = await b.say("算了")
        let dropped = KeeperCopy.askDropped("zh-Hans")
        let droppedSay = cancelled.say?.text
        #expect(droppedSay == dropped, "「算了」之后；\(shown(cancelled))")
        #expect(cancelled.draftCard == nil, "「算了」之后不该有卡；\(shown(cancelled))")
        #expect(b.digest == digestBefore, "「算了」之后账变了")
        let leftB = remainingMinor(idB, b.context)
        #expect(leftB == 3000, "日元欠条剩 \(leftB)，预期 3000（不动）")
    }

    @Test("没点名、这一侧一个人都没有时不问日元还是人民币：清空欠我的那一侧后说「他还我 ¥3000」⇒ 直接回「钱庄里没有没还完的欠条。」、没有贴纸、不摆卡、账不动；我欠的那一侧同理")
    func bareYenWithoutANameAndNobodyOwingDoesNotAsk() async throws {
        let a = try world("zh-Hans")
        try clearSide(a.context, owedToMe: true)
        let digestA = a.digest
        let turnA = await a.say("他还我 ¥3000")
        let sayA = turnA.say?.text
        let expected = KeeperCopy.noIOU(nil, "zh-Hans")
        #expect(sayA == expected, "实际 \(shown(turnA))")
        #expect(chips(turnA).isEmpty, "不该有贴纸；\(shown(turnA))")
        #expect(turnA.draftCard == nil, "不该摆卡；\(shown(turnA))")
        #expect(a.digest == digestA, "账变了")

        let b = try world("zh-Hans")
        try clearSide(b.context, owedToMe: false)
        let digestB = b.digest
        let turnB = await b.say("还了 ¥3000")
        let sayB = turnB.say?.text
        #expect(sayB == expected, "实际 \(shown(turnB))")
        #expect(chips(turnB).isEmpty, "不该有贴纸；\(shown(turnB))")
        #expect(turnB.draftCard == nil, "不该摆卡；\(shown(turnB))")
        #expect(b.digest == digestB, "账变了")
    }

    @Test("主币种是 CNY 时贴着数的裸 ¥ 算明说了主币种（同 1.0 记账）：阿森只欠我一张 ¥3,000（JPY），「阿森还我 ¥3000」⇒ 不问、直接摆 CNY 收回卡；主币种 JPY 同理")
    func bareYenIsTheHomeCurrencyWhenHomeIsCNYOrJPY() async throws {
        // `F5World` 的 init 会把主币种重设回夹具的 GBP（`MockupFixture.apply`）⇒ 先建世界、再改主币种；做完照 B3World.tearDown 的写法恢复。
        let savedHome = StreetSettings.homeCurrency
        defer { StreetSettings.homeCurrency = savedHome }
        for home in ["CNY", "JPY"] {
            let w = try world("zh-Hans")
            StreetSettings.homeCurrency = home
            try addIOU(w, .owedToMe, "阿森", 3000, home == "CNY" ? "JPY" : "CNY")
            await run(w, "阿森还我 ¥3000", entry: .gotBack, currency: home, merchant: "阿森", home: home, press: false)
        }
    }

    // MARK: 借入 / 别人问我借：明说的 ?? 主币种

    @Test("借入：「问阿森借了 3000 日元」/ \"Borrowed 3000 yen from Ken\" ⇒ 借入 JPY、按了多一张 JPY 的欠条")
    func borrowedFollowsTheSaidCurrency() async throws {
        for (lang, who, sentence) in [("zh-Hans", "阿森", "问阿森借了 3000 日元"), ("en", "Ken", "Borrowed 3000 yen from Ken")] {
            let w = try world(lang)
            await run(w, sentence, entry: .borrowed, currency: "JPY", merchant: who, press: true)
            let rows = IOUEngine.iOwe(context: w.context).filter { $0.who == who && $0.currency == "JPY" && $0.original == 3000 }
            #expect(rows.count == 1, "「\(sentence)」之后我欠 \(who) JPY 3000 的欠条有 \(rows.count) 张，预期 1")
        }
    }

    @Test("借入不跟旧欠条走：阿森只欠我 ¥3,000 时「问阿森借了 3000」「问阿森借了 3000 块」⇒ GBP；「问小王借了 500 元」⇒ CNY")
    func borrowedWithoutCurrencyIsTheHomeCurrency() async throws {
        let a = try world("zh-Hans")
        let id = try addIOU(a, .owedToMe, "阿森", 3000, "JPY")
        await run(a, "问阿森借了 3000", entry: .borrowed, currency: "GBP", merchant: "阿森", press: true)
        let left = remainingMinor(id, a.context)
        #expect(left == 3000, "阿森欠我的日元那张剩 \(left)，预期 3000（借入不碰它）")

        let kuai = try world("zh-Hans")
        let kuaiID = try addIOU(kuai, .owedToMe, "阿森", 3000, "JPY")
        await run(kuai, "问阿森借了 3000 块", entry: .borrowed, currency: "GBP", merchant: "阿森", press: true)
        let kuaiLeft = remainingMinor(kuaiID, kuai.context)
        #expect(kuaiLeft == 3000, "阿森欠我的日元那张剩 \(kuaiLeft)，预期 3000（借入不碰它）")

        let b = try world("zh-Hans")
        await run(b, "问小王借了 500 元", entry: .borrowed, currency: "CNY", amount: 500, merchant: "小王", press: false)
    }

    @Test("别人问我借：「阿森跟我借了 3000 日元」⇒ 借出 JPY；「小王跟我借了 500 块」⇒ GBP（同现在）")
    func lentToFollowsTheSaidCurrency() async throws {
        let a = try world("zh-Hans")
        await run(a, "阿森跟我借了 3000 日元", entry: .lent, currency: "JPY", merchant: "阿森", press: true)
        let rows = IOUEngine.owedToMe(context: a.context).filter { $0.who == "阿森" && $0.currency == "JPY" && $0.original == 3000 }
        #expect(rows.count == 1, "按了之后阿森欠我 JPY 3000 的欠条有 \(rows.count) 张，预期 1")

        let b = try world("zh-Hans")
        await run(b, "小王跟我借了 500 块", entry: .lent, currency: "GBP", amount: 500, merchant: "小王", press: false)
    }

    // MARK: 没点名

    @Test("没点名、恰好一个人：只有阿森一组 ¥3,000 ⇒ JPY（中 / 英）；阿森 £100 + ¥3,000 ⇒ 主币种那组 GBP；阿森 ¥3,000（早）+ €40（晚）⇒ 最近那组 EUR")
    func unnamedWithOnePerson() async throws {
        for (lang, who, sentence) in [("zh-Hans", "阿森", "他还我 3000"), ("en", "Ken", "He paid me back 3000")] {
            let w = try world(lang)
            try clearSide(w.context, owedToMe: true)
            let id = try addIOU(w, .owedToMe, who, 3000, "JPY")
            await run(w, sentence, entry: .gotBack, currency: "JPY", merchant: who, press: true)
            let left = remainingMinor(id, w.context)
            #expect(left == 0, "「\(sentence)」之后日元欠条剩 \(left)，预期 0")
        }

        let b = try world("zh-Hans")
        try clearSide(b.context, owedToMe: true)
        let gbp = try addIOU(b, .owedToMe, "阿森", 100, "GBP", hoursAgo: 2)
        let jpy = try addIOU(b, .owedToMe, "阿森", 3000, "JPY", hoursAgo: 1)
        await run(b, "他还我 100", entry: .gotBack, currency: "GBP", amount: 100, merchant: "阿森", press: true)
        let gbpLeft = remainingMinor(gbp, b.context)
        let jpyLeft = remainingMinor(jpy, b.context)
        #expect(gbpLeft == 0, "英镑那张剩 \(gbpLeft)，预期 0")
        #expect(jpyLeft == 3000, "日元那张剩 \(jpyLeft)，预期 3000（不动）")

        let c = try world("zh-Hans")
        try clearSide(c.context, owedToMe: true)
        let jpyC = try addIOU(c, .owedToMe, "阿森", 3000, "JPY", hoursAgo: 3)
        let eurC = try addIOU(c, .owedToMe, "阿森", 40, "EUR", hoursAgo: 1)
        await run(c, "他还我 40", entry: .gotBack, currency: "EUR", amount: 40, merchant: "阿森", press: true)
        let eurLeft = remainingMinor(eurC, c.context)
        let jpyLeftC = remainingMinor(jpyC, c.context)
        #expect(eurLeft == 0, "欧元那张剩 \(eurLeft)，预期 0")
        #expect(jpyLeftC == 3000, "日元那张剩 \(jpyLeftC)，预期 3000（不动）")
    }

    @Test("没点名、恰好一个人，句子明说了币种：只有阿森一组 £100，「他还我 3000 日元」⇒ JPY（明说的赢）")
    func unnamedWithOnePersonSaidCurrencyWins() async throws {
        let w = try world("zh-Hans")
        try clearSide(w.context, owedToMe: true)
        try addIOU(w, .owedToMe, "阿森", 100, "GBP")
        await run(w, "他还我 3000 日元", entry: .gotBack, currency: "JPY", merchant: "阿森", press: false)
    }

    @Test("没点名、两个人以上：阿森 ¥3,000 + 小周 £100，「他还我 3000」先问谁（贴纸是这两个人）→ 答「阿森」⇒ JPY、按了阿森的日元欠条结清、小周的不动")
    func unnamedTwoPeopleAsksWhoThenFollowsHim() async throws {
        let asking = try world("zh-Hans")
        try clearSide(asking.context, owedToMe: true)
        try addIOU(asking, .owedToMe, "阿森", 3000, "JPY", hoursAgo: 2)
        try addIOU(asking, .owedToMe, "小周", 100, "GBP", hoursAgo: 1)
        let ask = await asking.say("他还我 3000")
        let asked = shown(ask)
        let askChips = chips(ask)
        #expect(ask.draftCard == nil, "应该先问谁，不摆卡；\(asked)")
        #expect(askChips.contains("阿森") && askChips.contains("小周"), "问谁的贴纸不对；\(asked)")

        let w = try world("zh-Hans")
        try clearSide(w.context, owedToMe: true)
        let senID = try addIOU(w, .owedToMe, "阿森", 3000, "JPY", hoursAgo: 2)
        let zhouID = try addIOU(w, .owedToMe, "小周", 100, "GBP", hoursAgo: 1)
        await run(w, "他还我 3000", answer: "阿森", entry: .gotBack, currency: "JPY", merchant: "阿森", press: true)
        let senLeft = remainingMinor(senID, w.context)
        let zhouLeft = remainingMinor(zhouID, w.context)
        #expect(senLeft == 0, "阿森的日元欠条剩 \(senLeft)，预期 0")
        #expect(zhouLeft == 10000, "小周的英镑欠条剩 \(zhouLeft)，预期 10000（不动）")
    }

    @Test("没点名、两个人以上：「他还我 3000 日元」→ 答「小周」⇒ JPY（明说的赢）；「他还我 3000 块」→ 答「阿森」（阿森只有 ¥3,000）⇒ JPY（块不算明说、跟他的欠条走）、按了结清")
    func unnamedTwoPeopleKeepsWhatWasSaidBeforeAsking() async throws {
        let a = try world("zh-Hans")
        try clearSide(a.context, owedToMe: true)
        try addIOU(a, .owedToMe, "阿森", 3000, "JPY", hoursAgo: 2)
        try addIOU(a, .owedToMe, "小周", 100, "GBP", hoursAgo: 1)
        await run(a, "他还我 3000 日元", answer: "小周", entry: .gotBack, currency: "JPY", merchant: "小周", press: false)

        let b = try world("zh-Hans")
        try clearSide(b.context, owedToMe: true)
        let senID = try addIOU(b, .owedToMe, "阿森", 3000, "JPY", hoursAgo: 2)
        try addIOU(b, .owedToMe, "小周", 100, "GBP", hoursAgo: 1)
        await run(b, "他还我 3000 块", answer: "阿森", entry: .gotBack, currency: "JPY", merchant: "阿森", press: true)
        let senLeft = remainingMinor(senID, b.context)
        #expect(senLeft == 0, "阿森的日元欠条剩 \(senLeft)，预期 0")
    }

    @Test("没点名、这一侧一个人都没有 ⇒ 「钱庄里没有没还完的欠条。」、不摆卡、账不动")
    func unnamedWithNobodyOwing() async throws {
        let w = try world("zh-Hans")
        try clearSide(w.context, owedToMe: true)
        let digestBefore = w.digest
        let turn = await w.say("他还我 3000")
        let said = turn.say?.text
        let expected = KeeperCopy.noIOU(nil, "zh-Hans")
        #expect(said == expected, "实际 \(shown(turn))")
        #expect(expected == "钱庄里没有没还完的欠条。", "文案变了：\(expected)")
        #expect(turn.draftCard == nil, "不该摆卡；\(shown(turn))")
        #expect(w.digest == digestBefore, "账变了")
    }

    @Test("没点名（我还别人）：我这一侧只有阿森 ¥3,000，「还了 3000」⇒ JPY、按了结清；我欠阿森 ¥3,000 + 夹具里小王 £300，「还了 3000」→ 答「阿森」⇒ JPY")
    func unnamedRepaid() async throws {
        let a = try world("zh-Hans")
        try clearSide(a.context, owedToMe: false)
        let idA = try addIOU(a, .iOwe, "阿森", 3000, "JPY")
        await run(a, "还了 3000", entry: .repaid, currency: "JPY", merchant: "阿森", press: true)
        let leftA = remainingMinor(idA, a.context)
        #expect(leftA == 0, "日元欠条剩 \(leftA)，预期 0")

        let b = try world("zh-Hans")
        let idB = try addIOU(b, .iOwe, "阿森", 3000, "JPY")
        await run(b, "还了 3000", answer: "阿森", entry: .repaid, currency: "JPY", merchant: "阿森", press: true)
        let leftB = remainingMinor(idB, b.context)
        #expect(leftB == 0, "日元欠条剩 \(leftB)，预期 0")
    }

    // MARK: 不变的

    @Test("借出走 1.0 的「记」那一支，不变：「借给阿森 3000 日元」/ \"Lent Ken 3000 yen\" ⇒ 借出 JPY")
    func lendingThroughTheLoggingPathIsUnchanged() async throws {
        for (lang, who, sentence) in [("zh-Hans", "阿森", "借给阿森 3000 日元"), ("en", "Ken", "Lent Ken 3000 yen")] {
            let w = try world(lang)
            await run(w, sentence, entry: .lent, currency: "JPY", merchant: who, press: false)
        }
    }

    @Test("联网不变：这几句在 .cloud 档照旧是 cloudRuleOff（整句交工具循环），不摆卡")
    func cloudStillHandsTheseOver() async throws {
        let zh = ["阿森还我 ¥3000", "阿森还我 3000", "问阿森借了 3000 日元", "还给阿森 3000 日元", "阿森跟我借了 3000 日元"]
        for text in zh {
            let w = try KeeperWorld()
            let r = await w.engine.reply(text, context: w.context, scope: .cloud)
            #expect(r.escalation == .cloudRuleOff, "\(text) → \(String(describing: r.escalation)) · \(r.outcome.shape)")
            #expect(r.outcome.draft == nil, "\(text) → \(r.outcome.shape)")
        }
        for text in ["Ken paid me back ¥3000", "Borrowed 3000 yen from Ken"] {
            let w = try KeeperWorld(lang: "en")
            let r = await w.engine.reply(text, context: w.context, scope: .cloud)
            #expect(r.escalation == .cloudRuleOff, "\(text) → \(String(describing: r.escalation)) · \(r.outcome.shape)")
            #expect(r.outcome.draft == nil, "\(text) → \(r.outcome.shape)")
        }
    }

    @Test("`continuesThread`：问了「日元还是人民币？」之后，「¥ 日元」「人民币」算在答，一个数「3000」不算")
    func continuesThreadRecognisesTheYenAnswer() async throws {
        let w = try KeeperWorld()
        let ask = await w.engine.reply("阿森还我 ¥3000", context: w.context)
        let question = ask.outcome.followUpQuestion
        #expect(question == "3000 是日元还是人民币？", "\(ask.outcome.shape)")
        #expect(w.engine.continuesThread("¥ 日元", context: w.context) == true)
        #expect(w.engine.continuesThread("人民币", context: w.context) == true)
        #expect(w.engine.continuesThread("3000", context: w.context) == false)
    }
}
