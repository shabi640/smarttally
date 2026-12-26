//
//  FixRepayCurrencyTests.swift
//  financeTests · v7 小修：「记一笔还款」没说币种、这个人只挂着别的币种的欠条时，别当主币种记
//
//  起因（第六轮复核直接调工具层实测，主币种英镑）：我只欠阿森一张 ¥3,000（日元），模型调 `propose_receipt`、`entry: "repaid"`、
//  `merchant: "阿森"`、`amount: 3000`、没给 `currency` ⇒ 币种落成主币种英镑，摆出「还给阿森 £3,000.00」的草稿卡；用户一按就记下一笔
//  £3,000 的英镑还款，那张 ¥3,000 的日元欠条照旧挂着。
//  修法（`AssistantReceiptProposal.make`）：`entry == .repaid`、模型没给 `currency`、有 `merchant`，而且这个人（我欠他的）挂着的欠条
//  主币种一张都没有、别的币种有 ⇒ `invalid`，不摆卡、不写；话在 `AssistantWriteToolsReceiptCopy.repayOnlyOtherCurrencies`。
//
//  第二个提交（镜像）：「别人还我」（`entry: "got_back"`）同一个洞 —— 阿森欠我 ¥3,000，`got_back` 不带币种 3000 摆英镑草稿卡、按了记 £3,000、
//  日元欠条还剩 ¥3,000。现在 `.gotBack` 也拦（认欠用户的那一侧 `IOUEngine.owedToMe`），话在 `gotBackOnlyOtherCurrencies`；
//  `.repaid` 那一支一个字不变。下面「got_back」那一段与 repaid 那几条一一对称（拒的中 / 英逐字、空串、`dry_run`、两种别的币种排序、同币种几张加起来；
//  不拦的明说 JPY、小额、超额回 `repayOverIOU`、这个人没欠条），再加「方向不串」四条：单侧欠条不拦反方向的那句（两条）；同一个人两侧都有欠条时
//  各看各的一侧（两条）—— 拒的话只列这一侧别的币种，另一侧的英镑欠条不能让它放行、另一侧的欧元欠条不进列表。
//
//  这份钉三头（共 32 条测试）：
//  · 该拒的：阿森只有 ¥3,000（中 / 英两句逐字）、两种别的币种都有（按币种码字母序、同币种几张加起来）、`dry_run` 同样拒、`currency` 给空串 = 没给；
//    repaid / got_back 两个方向各一套。
//  · 不许变的：没联网 ⇒ 要联网；小王同时挂着 £300 和 ¥3,000：`propose_receipt` 不带币种 3000 ⇒ 仍回 `repayOverIOU` 那句、`propose_iou`
//    settle ⇒ 仍拒「对得上 2 个」；阿森那张走 `propose_iou` settle ⇒ 照旧开那张日元欠条的页、记成日元、结清；明说了币种的、
//    主币种有欠条的、这个人一张欠条都没有的 ⇒ 照旧摆草稿卡。
//  · 现状（这次不改、只钉住）：明说了币种、可这个人这一侧没有那种币种的欠条（`currency: "GBP"`，repaid / got_back 各一条）⇒ 照摆草稿卡，
//    按了「另记一笔」英镑，原来那张日元欠条不动。
//  · 没联网时「阿森还我 3000」「还给阿森 3000」（中英各一句）不走 `propose_receipt`，走掌柜的闸和规则引擎（`KeeperEngine` 借还那一段）：不回「要联网」、
//    摆草稿卡。原来钉的是「币种落主币种 GBP、按了另记一笔英镑、日元欠条不动」（联网那条路修之前的毛病）；所有者定了新规矩（借还没说币种就跟这个人这一侧的欠条走，
//    见 `FixRepayOfflineTests`），现在钉的是：摆 JPY 卡、按了新交易全是 JPY、日元欠条结清（剩 0）。
//  夹具里不用真公司名。⛔ 不连网、不出现任何 key、不跑真模型。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct FixRepayCurrencyTests {

    // MARK: 小件

    private func allTx(_ ctx: ModelContext) -> [Transaction] {
        (try? ctx.fetch(FetchDescriptor<Transaction>())) ?? []
    }

    /// 加一张「我欠 who」的欠条，回那张欠条的 id。
    @discardableResult
    private func addIOwe(_ ctx: ModelContext, who: String, amount: Double, currency: String) throws -> UUID {
        try IOUEngine.addIOU(.iOwe, who: who, amount: amount, currency: currency, context: ctx)
        let hit = IOUEngine.iOwe(context: ctx).first { $0.who == who && $0.currency == currency && $0.original == amount }
        return try #require(hit, "前提：加上了 \(who) 的 \(currency) 欠条").iouID
    }

    /// 加一张「who 欠我」的欠条（别人欠用户），回那张欠条的 id。
    @discardableResult
    private func addOwedToMe(_ ctx: ModelContext, who: String, amount: Double, currency: String) throws -> UUID {
        try IOUEngine.addIOU(.owedToMe, who: who, amount: amount, currency: currency, context: ctx)
        let hit = IOUEngine.owedToMe(context: ctx).first { $0.who == who && $0.currency == currency && $0.original == amount }
        return try #require(hit, "前提：加上了 \(who) 欠我的 \(currency) 欠条").iouID
    }

    /// 一张欠条还剩多少（最小单位：¥3,000 = 3000，£300 = 30000；没找到 = -1）。
    private func remainingMinor(_ id: UUID, _ ctx: ModelContext) -> Int {
        guard let row = IOUEngine.row(id, context: ctx) else { return -1 }
        return Int(BankKit.minor(row.remaining, row.currency).rounded())
    }

    // MARK: 逐字的话

    /// 阿森只有 ¥3,000、主币种英镑：中文。
    private static let zhOnlyYen = "阿森挂着的欠条没有英镑的，只有 ¥3,000（JPY）。这笔没写币种，会按主币种记成 £3,000.00；先问用户是不是还那一张，再带上 currency 记。"
    /// 同上，英文（人名 Ken）。
    private static let enOnlyYen = "Ken has no open IOU in GBP; only ¥3,000 (JPY). This repayment has no currency and would be logged as £3,000.00: ask the user whether it pays that one, then log it with currency."

    /// 「别人还我」：阿森欠用户只有 ¥3,000、主币种英镑：中文。
    private static let zhGotBackOnlyYen = "阿森欠用户的欠条没有英镑的，只有 ¥3,000（JPY）。这笔没写币种，会按主币种记成 £3,000.00；先问用户是不是阿森还的那一张，再带上 currency 记。"
    /// 同上，英文（人名 Ken）。
    private static let enGotBackOnlyYen = "Ken has no open IOU to the user in GBP; only ¥3,000 (JPY). This repayment has no currency and would be logged as £3,000.00: ask the user whether it pays back that one, then log it with currency."

    // MARK: 没联网（照旧）

    private func offlineCheck(lang: String, sentence: String, setup: (F5World) throws -> Void) async throws {
        let w = try F5World(lang: lang, consent: .declined, deviceReady: true)
        try setup(w)
        let before = w.digest
        let turn = await w.say(sentence)
        let after = w.digest
        let draft = turn.draftCard?.draft
        #expect(turn.needsCloudBlock != nil, "没联网「\(sentence)」（\(lang)）没回「要联网」；blockNames \(turn.blockNames)")
        #expect(draft == nil, "没联网「\(sentence)」（\(lang)）摆出了草稿卡；blockNames \(turn.blockNames)")
        #expect(turn.confirmCard == nil, "没联网「\(sentence)」（\(lang)）摆出了确认小票；blockNames \(turn.blockNames)")
        #expect(after == before, "没联网「\(sentence)」（\(lang)）之后账变了")
    }

    @Test("没联网：小王挂着 £300 又借了 ¥3,000，「还小王 3000」/ \"pay Wang back 3000\" ⇒ 要联网、不摆卡、账不动")
    func offlineWangStillNeedsInternet() async throws {
        try await offlineCheck(lang: "zh-Hans", sentence: "还小王 3000") { w in
            try IOUEngine.addIOU(.iOwe, who: "小王", amount: 3000, currency: "JPY", context: w.context, now: MockupFixture.now)
        }
        try await offlineCheck(lang: "en", sentence: "pay Wang back 3000") { w in
            try IOUEngine.addIOU(.iOwe, who: "Wang", amount: 3000, currency: "JPY", context: w.context, now: MockupFixture.now)
        }
    }

    @Test("没联网：只欠阿森一张 ¥3,000，「还阿森 3000」/ \"pay Ken back 3000\" ⇒ 要联网、不摆卡、账不动")
    func offlineOnlyYenStillNeedsInternet() async throws {
        try await offlineCheck(lang: "zh-Hans", sentence: "还阿森 3000") { w in
            try IOUEngine.addIOU(.iOwe, who: "阿森", amount: 3000, currency: "JPY", context: w.context, now: MockupFixture.now)
        }
        try await offlineCheck(lang: "en", sentence: "pay Ken back 3000") { w in
            try IOUEngine.addIOU(.iOwe, who: "Ken", amount: 3000, currency: "JPY", context: w.context, now: MockupFixture.now)
        }
    }

    // MARK: 小王同时挂着 £300 和 ¥3,000（照旧）

    @Test("小王挂着 £300 和 ¥3,000：propose_iou settle 3000 不带币种 ⇒ 照旧拒（对得上 2 个），一个字节不写、不开页")
    func wangBothSettleStillAmbiguous() async throws {
        let w = try AIC3World()
        let jpyID = try addIOwe(w.context, who: "小王", amount: 3000, currency: "JPY")
        let before = w.digest()
        let (result, _) = await w.call(ProposeIOUTool(), ["action": "settle", "person": "小王", "amount": 3000], said: "还小王 3000")
        let error = try #require(result.error, "应该拒；实际 \(result.json.rendered())")
        #expect(error.code == .ambiguous, "实际 \(error.code.rawValue)")
        let message = error.message
        #expect(message.contains("对得上 2 个"), "实际 \(message)")
        #expect(w.digest() == before, "账变了")
        #expect(w.router.sheet == nil, "不该开页")
        #expect(AssistantPagePrefill.takeIOU(id: jpyID) == nil, "不该给日元那张留预填")
        #expect(AssistantPagePrefill.takeIOU(id: MockupFixture.IDs.iouWangBorrowed) == nil, "不该给英镑那张留预填")
        #expect(remainingMinor(jpyID, w.context) == 3000)
        #expect(remainingMinor(MockupFixture.IDs.iouWangBorrowed, w.context) == 30000)
    }

    @Test("小王挂着 £300 和 ¥3,000：propose_receipt repaid 3000 不带币种 ⇒ 照旧回 repayOverIOU 那句（invalid），不摆卡、不写（中 / 英逐字）")
    func wangBothRepayStillOverIOU() async throws {
        let w = try AIC3World()
        let jpyID = try addIOwe(w.context, who: "小王", amount: 3000, currency: "JPY")
        let before = w.digest()
        let (result, turn) = await w.call(ProposeReceiptTool(), ["entry": "repaid", "merchant": "小王", "amount": 3000], said: "还小王 3000")
        let error = try #require(result.error, "应该拒；实际 \(result.json.rendered())")
        #expect(error.code == .invalid, "实际 \(error.code.rawValue)")
        let expected = "小王挂着的欠条加起来只剩 £300.00，这笔 £3,000.00 比它多。还清就记 £300.00；多出来的 £2,700.00 是什么钱，先问用户再另记。"
        let message = error.message
        #expect(message == expected, "实际 \(message)")
        #expect(turn.draftCard == nil, "不该摆卡；blockNames \(turn.blockNames)")
        #expect(w.digest() == before, "账变了")
        #expect(remainingMinor(jpyID, w.context) == 3000)
        #expect(remainingMinor(MockupFixture.IDs.iouWangBorrowed, w.context) == 30000)

        let en = try AIC3World(lang: "en")
        try addIOwe(en.context, who: "Wang", amount: 3000, currency: "JPY")
        let (enResult, enTurn) = await en.call(ProposeReceiptTool(), ["entry": "repaid", "merchant": "Wang", "amount": 3000], said: "pay Wang back 3000")
        let enError = try #require(enResult.error, "应该拒；实际 \(enResult.json.rendered())")
        let enExpected = "Wang's open IOUs come to £300.00 in all; £3,000.00 is more. To settle them, log £300.00; ask the user what the extra £2,700.00 is before logging it separately."
        let enMessage = enError.message
        #expect(enMessage == enExpected, "实际 \(enMessage)")
        #expect(enTurn.draftCard == nil, "不该摆卡；blockNames \(enTurn.blockNames)")
    }

    @Test("小王挂着 £300 和 ¥3,000：propose_receipt repaid 100 不带币种（没超过 £300）⇒ 照旧摆 GBP 草稿卡")
    func wangBothSmallRepayStillGBPCard() async throws {
        let w = try AIC3World()
        try addIOwe(w.context, who: "小王", amount: 3000, currency: "JPY")
        let (task, turn) = await w.start(ProposeReceiptTool(), ["entry": "repaid", "merchant": "小王", "amount": 100], said: "还小王 100")
        let card = try #require(turn.draftCard, "应该摆卡；blockNames \(turn.blockNames)")
        #expect(card.draft.entry == .repaid)
        #expect(card.draft.currencyCode == "GBP", "实际 \(card.draft.currencyCode)")
        #expect(card.draft.amount == 100)
        #expect(card.draft.merchant == "小王")
        _ = w.previews.decline(card.previewID)
        _ = await task.value
    }

    // MARK: 阿森只有一张 ¥3,000

    @Test("阿森只有 ¥3,000：propose_iou settle 3000 不带币种 ⇒ 照旧开那张日元欠条的页，按「还了」记成日元、结清")
    func onlyYenSettleStillOpensTheYenIOU() async throws {
        let w = try AIC3World()
        let jpyID = try addIOwe(w.context, who: "阿森", amount: 3000, currency: "JPY")
        let beforeIDs = Set(allTx(w.context).map(\.id))
        let (result, _) = await w.call(ProposeIOUTool(), ["action": "settle", "person": "阿森", "amount": 3000], said: "还阿森 3000")
        #expect(result.error == nil, "不该拒；实际 \(result.json.rendered())")
        let prefill = try #require(AssistantPagePrefill.takeIOU(id: jpyID), "该给那张日元欠条留预填")
        // 模拟用户在页上按了「还了」：用预填的数（没有就还清）。
        let left = IOUEngine.row(jpyID, context: w.context)?.remaining ?? 3000
        _ = try IOUEngine.settle(jpyID, amount: prefill.amount ?? left, context: w.context)
        let fresh = allTx(w.context).filter { !beforeIDs.contains($0.id) }
        let allYen = fresh.allSatisfy { $0.currencyCode == "JPY" }
        #expect(!fresh.isEmpty, "按了之后该多一笔还款")
        #expect(allYen, "还款该是日元；实际 \(fresh.map(\.currencyCode))")
        #expect(remainingMinor(jpyID, w.context) == 0, "该结清；实际剩 \(remainingMinor(jpyID, w.context))")
    }

    @Test("阿森只有 ¥3,000：propose_receipt repaid 3000 不带币种 ⇒ 拒（invalid），话逐字（中文），不摆卡、账不动")
    func onlyYenRepayWithoutCurrencyIsRejectedZh() async throws {
        let w = try AIC3World()
        let jpyID = try addIOwe(w.context, who: "阿森", amount: 3000, currency: "JPY")
        let before = w.digest()
        let (result, turn) = await w.call(ProposeReceiptTool(), ["entry": "repaid", "merchant": "阿森", "amount": 3000], said: "还阿森 3000")
        let error = try #require(result.error, "应该拒；实际 \(result.json.rendered())")
        #expect(error.code == .invalid, "实际 \(error.code.rawValue)")
        #expect(error.json["error"]?.stringValue == "invalid")
        let message = error.message
        #expect(message == Self.zhOnlyYen, "实际 \(message)")
        #expect(turn.draftCard == nil, "不该摆卡；blockNames \(turn.blockNames)")
        #expect(w.digest() == before, "账变了")
        #expect(remainingMinor(jpyID, w.context) == 3000)
    }

    @Test("阿森（英文 Ken）只有 ¥3,000：propose_receipt repaid 3000 不带币种 ⇒ 拒（invalid），话逐字（英文），不摆卡、账不动")
    func onlyYenRepayWithoutCurrencyIsRejectedEn() async throws {
        let w = try AIC3World(lang: "en")
        let jpyID = try addIOwe(w.context, who: "Ken", amount: 3000, currency: "JPY")
        let before = w.digest()
        let (result, turn) = await w.call(ProposeReceiptTool(), ["entry": "repaid", "merchant": "Ken", "amount": 3000], said: "pay Ken back 3000")
        let error = try #require(result.error, "应该拒；实际 \(result.json.rendered())")
        #expect(error.code == .invalid, "实际 \(error.code.rawValue)")
        let message = error.message
        #expect(message == Self.enOnlyYen, "实际 \(message)")
        #expect(turn.draftCard == nil, "不该摆卡；blockNames \(turn.blockNames)")
        #expect(w.digest() == before, "账变了")
        #expect(remainingMinor(jpyID, w.context) == 3000)
    }

    @Test("currency 给了空串 = 没给：阿森只有 ¥3,000 ⇒ 同样拒")
    func emptyCurrencyCountsAsNotGiven() async throws {
        let w = try AIC3World()
        try addIOwe(w.context, who: "阿森", amount: 3000, currency: "JPY")
        let before = w.digest()
        let (result, turn) = await w.call(ProposeReceiptTool(), ["entry": "repaid", "merchant": "阿森", "amount": 3000, "currency": ""], said: "还阿森 3000")
        let error = try #require(result.error, "应该拒；实际 \(result.json.rendered())")
        let message = error.message
        #expect(message == Self.zhOnlyYen, "实际 \(message)")
        #expect(turn.draftCard == nil, "不该摆卡；blockNames \(turn.blockNames)")
        #expect(w.digest() == before, "账变了")
    }

    @Test("dry_run：阿森只有 ¥3,000、repaid 3000 不带币种 ⇒ 同样拒，不摆卡、账不动")
    func dryRunIsRejectedToo() async throws {
        let w = try AIC3World()
        try addIOwe(w.context, who: "阿森", amount: 3000, currency: "JPY")
        let before = w.digest()
        let (result, turn) = await w.call(ProposeReceiptTool(), ["entry": "repaid", "merchant": "阿森", "amount": 3000, "dry_run": true], said: "还阿森 3000")
        let error = try #require(result.error, "应该拒；实际 \(result.json.rendered())")
        #expect(error.code == .invalid, "实际 \(error.code.rawValue)")
        let message = error.message
        #expect(message == Self.zhOnlyYen, "实际 \(message)")
        #expect(turn.draftCard == nil, "不该摆卡；blockNames \(turn.blockNames)")
        #expect(w.digest() == before, "账变了")
    }

    // MARK: 明说了币种（照旧）

    @Test("阿森只有 ¥3,000：repaid 3000 + currency JPY ⇒ 照旧摆 JPY 草稿卡，按「付款」结清那张日元欠条")
    func onlyYenWithJPYStillCardAndSettles() async throws {
        let w = try AIC3World()
        let jpyID = try addIOwe(w.context, who: "阿森", amount: 3000, currency: "JPY")
        let beforeIDs = Set(allTx(w.context).map(\.id))
        let before = w.digest()
        let (task, turn) = await w.start(ProposeReceiptTool(), ["entry": "repaid", "merchant": "阿森", "amount": 3000, "currency": "JPY"], said: "还阿森 3000 日元")
        let card = try #require(turn.draftCard, "应该摆卡；blockNames \(turn.blockNames)")
        #expect(card.draft.entry == .repaid)
        #expect(card.draft.currencyCode == "JPY", "实际 \(card.draft.currencyCode)")
        #expect(card.draft.amount == 3000)
        #expect(card.draft.merchant == "阿森")
        #expect(w.digest() == before, "按之前账变了")
        let outcome = w.previews.approve(card.previewID)
        #expect(outcome.status == .applied, "实际 \(outcome.status.rawValue)")
        _ = await task.value
        let fresh = allTx(w.context).filter { !beforeIDs.contains($0.id) }
        let allYen = fresh.allSatisfy { $0.currencyCode == "JPY" }
        #expect(!fresh.isEmpty && allYen, "还款该是日元；实际 \(fresh.map(\.currencyCode))")
        #expect(remainingMinor(jpyID, w.context) == 0, "该结清；实际剩 \(remainingMinor(jpyID, w.context))")
    }

    @Test("现状，这次不改：阿森只有 ¥3,000，repaid 3000 + currency GBP（明说了、只是没这种欠条）⇒ 照摆 GBP 草稿卡；按了「付款」另记一笔英镑还款，日元欠条不动")
    func onlyYenWithGBPStillCardAndApprovingLogsASeparateGBPRepay() async throws {
        let w = try AIC3World()
        let jpyID = try addIOwe(w.context, who: "阿森", amount: 3000, currency: "JPY")
        let beforeIDs = Set(allTx(w.context).map(\.id))
        let before = w.digest()
        let (task, turn) = await w.start(ProposeReceiptTool(), ["entry": "repaid", "merchant": "阿森", "amount": 3000, "currency": "GBP"], said: "还阿森 3000 英镑")
        let card = try #require(turn.draftCard, "应该摆卡；blockNames \(turn.blockNames)")
        #expect(card.draft.entry == .repaid)
        #expect(card.draft.currencyCode == "GBP", "实际 \(card.draft.currencyCode)")
        #expect(card.draft.amount == 3000)
        #expect(w.digest() == before, "按之前账变了")
        let outcome = w.previews.approve(card.previewID)
        #expect(outcome.status == .applied, "实际 \(outcome.status.rawValue)")
        _ = await task.value
        let fresh = allTx(w.context).filter { !beforeIDs.contains($0.id) }
        let allGBP = fresh.allSatisfy { $0.currencyCode == "GBP" }
        #expect(!fresh.isEmpty && allGBP, "另记的该是英镑；实际 \(fresh.map(\.currencyCode))")
        #expect(remainingMinor(jpyID, w.context) == 3000, "日元那张不该动；实际剩 \(remainingMinor(jpyID, w.context))")
    }

    // MARK: 这个人一张欠条都没有（照旧）

    @Test("这个人一张欠条都没有：repaid 50 不带币种 ⇒ 照旧摆 GBP 草稿卡（单记一张还款）")
    func nobodyWithNoIOUStillCard() async throws {
        let w = try AIC3World()
        let before = w.digest()
        let (task, turn) = await w.start(ProposeReceiptTool(), ["entry": "repaid", "merchant": "路人甲", "amount": 50], said: "还路人甲 50")
        let card = try #require(turn.draftCard, "应该摆卡；blockNames \(turn.blockNames)")
        #expect(card.draft.entry == .repaid)
        #expect(card.draft.currencyCode == "GBP", "实际 \(card.draft.currencyCode)")
        #expect(card.draft.amount == 50)
        #expect(w.digest() == before, "按之前账变了")
        _ = w.previews.decline(card.previewID)
        _ = await task.value
    }

    // MARK: 别的币种不止一种

    @Test("阿森挂着 ¥3,000 和 €40：repaid 3000 不带币种 ⇒ 拒，others 两项按币种码字母序（EUR 在前），中 / 英逐字")
    func twoOtherCurrenciesAreSortedByCode() async throws {
        let w = try AIC3World()
        let jpyID = try addIOwe(w.context, who: "阿森", amount: 3000, currency: "JPY")
        let eurID = try addIOwe(w.context, who: "阿森", amount: 40, currency: "EUR")
        let before = w.digest()
        let (result, turn) = await w.call(ProposeReceiptTool(), ["entry": "repaid", "merchant": "阿森", "amount": 3000], said: "还阿森 3000")
        let error = try #require(result.error, "应该拒；实际 \(result.json.rendered())")
        #expect(error.code == .invalid, "实际 \(error.code.rawValue)")
        let expected = "阿森挂着的欠条没有英镑的，只有 €40.00（EUR）、¥3,000（JPY）。这笔没写币种，会按主币种记成 £3,000.00；先问用户是不是还那一张，再带上 currency 记。"
        let message = error.message
        #expect(message == expected, "实际 \(message)")
        #expect(turn.draftCard == nil, "不该摆卡；blockNames \(turn.blockNames)")
        #expect(w.digest() == before, "账变了")
        #expect(remainingMinor(jpyID, w.context) == 3000)
        #expect(remainingMinor(eurID, w.context) == 4000)

        let en = try AIC3World(lang: "en")
        try addIOwe(en.context, who: "Ken", amount: 3000, currency: "JPY")
        try addIOwe(en.context, who: "Ken", amount: 40, currency: "EUR")
        let (enResult, enTurn) = await en.call(ProposeReceiptTool(), ["entry": "repaid", "merchant": "Ken", "amount": 3000], said: "pay Ken back 3000")
        let enError = try #require(enResult.error, "应该拒；实际 \(enResult.json.rendered())")
        let enExpected = "Ken has no open IOU in GBP; only €40.00 (EUR), ¥3,000 (JPY). This repayment has no currency and would be logged as £3,000.00: ask the user whether it pays that one, then log it with currency."
        let enMessage = enError.message
        #expect(enMessage == enExpected, "实际 \(enMessage)")
        #expect(enTurn.draftCard == nil, "不该摆卡；blockNames \(enTurn.blockNames)")
    }

    @Test("同一种别的币种挂着两张（¥3,000 + ¥1,000）⇒ 那一项是剩下的合计 ¥4,000")
    func sameOtherCurrencyIsSummed() async throws {
        let w = try AIC3World()
        try addIOwe(w.context, who: "阿森", amount: 3000, currency: "JPY")
        try addIOwe(w.context, who: "阿森", amount: 1000, currency: "JPY")
        let (result, _) = await w.call(ProposeReceiptTool(), ["entry": "repaid", "merchant": "阿森", "amount": 500], said: "还阿森 500")
        let error = try #require(result.error, "应该拒；实际 \(result.json.rendered())")
        let expected = "阿森挂着的欠条没有英镑的，只有 ¥4,000（JPY）。这笔没写币种，会按主币种记成 £500.00；先问用户是不是还那一张，再带上 currency 记。"
        let message = error.message
        #expect(message == expected, "实际 \(message)")
    }

    // MARK: - 「别人还我」（got_back）：镜像

    @Test("got_back：阿森欠用户只有 ¥3,000，got_back 3000 不带币种 ⇒ 拒（invalid），话逐字（中文），不摆卡、账不动、欠条还剩 3000")
    func gotBackOnlyYenWithoutCurrencyIsRejectedZh() async throws {
        let w = try AIC3World()
        let jpyID = try addOwedToMe(w.context, who: "阿森", amount: 3000, currency: "JPY")
        let before = w.digest()
        let (result, turn) = await w.call(ProposeReceiptTool(), ["entry": "got_back", "merchant": "阿森", "amount": 3000], said: "阿森还我 3000")
        let error = try #require(result.error, "应该拒；实际 \(result.json.rendered())")
        #expect(error.code == .invalid, "实际 \(error.code.rawValue)")
        let message = error.message
        #expect(message == Self.zhGotBackOnlyYen, "实际 \(message)")
        #expect(turn.draftCard == nil, "不该摆卡；blockNames \(turn.blockNames)")
        #expect(w.digest() == before, "账变了")
        #expect(remainingMinor(jpyID, w.context) == 3000)
    }

    @Test("got_back：阿森（英文 Ken）欠用户只有 ¥3,000，got_back 3000 不带币种 ⇒ 拒（invalid），话逐字（英文），不摆卡、账不动")
    func gotBackOnlyYenWithoutCurrencyIsRejectedEn() async throws {
        let w = try AIC3World(lang: "en")
        let jpyID = try addOwedToMe(w.context, who: "Ken", amount: 3000, currency: "JPY")
        let before = w.digest()
        let (result, turn) = await w.call(ProposeReceiptTool(), ["entry": "got_back", "merchant": "Ken", "amount": 3000], said: "Ken paid me back 3000")
        let error = try #require(result.error, "应该拒；实际 \(result.json.rendered())")
        #expect(error.code == .invalid, "实际 \(error.code.rawValue)")
        let message = error.message
        #expect(message == Self.enGotBackOnlyYen, "实际 \(message)")
        #expect(turn.draftCard == nil, "不该摆卡；blockNames \(turn.blockNames)")
        #expect(w.digest() == before, "账变了")
        #expect(remainingMinor(jpyID, w.context) == 3000)
    }

    @Test("got_back：currency 给了空串 = 没给，阿森欠用户只有 ¥3,000 ⇒ 同样拒")
    func gotBackEmptyCurrencyCountsAsNotGiven() async throws {
        let w = try AIC3World()
        try addOwedToMe(w.context, who: "阿森", amount: 3000, currency: "JPY")
        let before = w.digest()
        let (result, turn) = await w.call(ProposeReceiptTool(), ["entry": "got_back", "merchant": "阿森", "amount": 3000, "currency": ""], said: "阿森还我 3000")
        let error = try #require(result.error, "应该拒；实际 \(result.json.rendered())")
        let message = error.message
        #expect(message == Self.zhGotBackOnlyYen, "实际 \(message)")
        #expect(turn.draftCard == nil, "不该摆卡；blockNames \(turn.blockNames)")
        #expect(w.digest() == before, "账变了")
    }

    @Test("got_back + dry_run：阿森欠用户只有 ¥3,000、不带币种 ⇒ 同样拒，不摆卡、账不动")
    func gotBackDryRunIsRejectedToo() async throws {
        let w = try AIC3World()
        try addOwedToMe(w.context, who: "阿森", amount: 3000, currency: "JPY")
        let before = w.digest()
        let (result, turn) = await w.call(ProposeReceiptTool(), ["entry": "got_back", "merchant": "阿森", "amount": 3000, "dry_run": true], said: "阿森还我 3000")
        let error = try #require(result.error, "应该拒；实际 \(result.json.rendered())")
        #expect(error.code == .invalid, "实际 \(error.code.rawValue)")
        let message = error.message
        #expect(message == Self.zhGotBackOnlyYen, "实际 \(message)")
        #expect(turn.draftCard == nil, "不该摆卡；blockNames \(turn.blockNames)")
        #expect(w.digest() == before, "账变了")
    }

    @Test("got_back，明说了币种的照旧：阿森欠用户只有 ¥3,000，currency JPY ⇒ 照旧摆 JPY 草稿卡，按「收到」结清那张日元欠条")
    func gotBackWithJPYStaysAsBefore() async throws {
        let w = try AIC3World()
        let jpyID = try addOwedToMe(w.context, who: "阿森", amount: 3000, currency: "JPY")
        let beforeIDs = Set(allTx(w.context).map(\.id))
        let before = w.digest()
        let (task, turn) = await w.start(ProposeReceiptTool(), ["entry": "got_back", "merchant": "阿森", "amount": 3000, "currency": "JPY"], said: "阿森还我 3000 日元")
        let card = try #require(turn.draftCard, "应该摆卡；blockNames \(turn.blockNames)")
        #expect(card.draft.entry == .gotBack)
        #expect(card.draft.currencyCode == "JPY", "实际 \(card.draft.currencyCode)")
        #expect(card.draft.amount == 3000)
        #expect(card.draft.merchant == "阿森")
        #expect(w.digest() == before, "按之前账变了")
        let outcome = w.previews.approve(card.previewID)
        #expect(outcome.status == .applied, "实际 \(outcome.status.rawValue)")
        _ = await task.value
        let fresh = allTx(w.context).filter { !beforeIDs.contains($0.id) }
        let allYen = fresh.allSatisfy { $0.currencyCode == "JPY" }
        #expect(!fresh.isEmpty && allYen, "收回的该是日元；实际 \(fresh.map(\.currencyCode))")
        #expect(remainingMinor(jpyID, w.context) == 0, "该结清；实际剩 \(remainingMinor(jpyID, w.context))")
    }

    @Test("got_back，明说了币种（现状，这次不改）：阿森欠用户只有 ¥3,000，currency GBP ⇒ 照摆 GBP 草稿卡；按了「收到」另记一笔英镑收款，日元欠条不动")
    func gotBackWithGBPStillCardAndApprovingLogsASeparateGBPReceipt() async throws {
        let w = try AIC3World()
        let jpyID = try addOwedToMe(w.context, who: "阿森", amount: 3000, currency: "JPY")
        let beforeIDs = Set(allTx(w.context).map(\.id))
        let before = w.digest()
        let (task, turn) = await w.start(ProposeReceiptTool(), ["entry": "got_back", "merchant": "阿森", "amount": 3000, "currency": "GBP"], said: "阿森还我 3000 英镑")
        let card = try #require(turn.draftCard, "应该摆卡；blockNames \(turn.blockNames)")
        #expect(card.draft.entry == .gotBack)
        #expect(card.draft.currencyCode == "GBP", "实际 \(card.draft.currencyCode)")
        #expect(card.draft.amount == 3000)
        #expect(w.digest() == before, "按之前账变了")
        let outcome = w.previews.approve(card.previewID)
        #expect(outcome.status == .applied, "实际 \(outcome.status.rawValue)")
        _ = await task.value
        let fresh = allTx(w.context).filter { !beforeIDs.contains($0.id) }
        let allGBP = fresh.allSatisfy { $0.currencyCode == "GBP" }
        #expect(!fresh.isEmpty && allGBP, "另记的该是英镑；实际 \(fresh.map(\.currencyCode))")
        #expect(remainingMinor(jpyID, w.context) == 3000, "日元那张不该动；实际剩 \(remainingMinor(jpyID, w.context))")
    }

    @Test("got_back：阿森欠用户 £300 和 ¥3,000，got_back 100 不带币种（没超过 £300）⇒ 照旧摆 GBP 草稿卡")
    func gotBackBothSmallStillGBPCard() async throws {
        let w = try AIC3World()
        try addOwedToMe(w.context, who: "阿森", amount: 300, currency: "GBP")
        try addOwedToMe(w.context, who: "阿森", amount: 3000, currency: "JPY")
        let (task, turn) = await w.start(ProposeReceiptTool(), ["entry": "got_back", "merchant": "阿森", "amount": 100], said: "阿森还我 100")
        let card = try #require(turn.draftCard, "应该摆卡；blockNames \(turn.blockNames)")
        #expect(card.draft.entry == .gotBack)
        #expect(card.draft.currencyCode == "GBP", "实际 \(card.draft.currencyCode)")
        #expect(card.draft.amount == 100)
        _ = w.previews.decline(card.previewID)
        _ = await task.value
    }

    @Test("got_back：阿森欠用户 £300 和 ¥3,000，got_back 3000 不带币种（超过 £300）⇒ 照旧回 repayOverIOU 那句（invalid，两个方向共用同一句），不摆卡、不写")
    func gotBackBothOverStillOverIOU() async throws {
        let w = try AIC3World()
        let gbpID = try addOwedToMe(w.context, who: "阿森", amount: 300, currency: "GBP")
        let jpyID = try addOwedToMe(w.context, who: "阿森", amount: 3000, currency: "JPY")
        let before = w.digest()
        let (result, turn) = await w.call(ProposeReceiptTool(), ["entry": "got_back", "merchant": "阿森", "amount": 3000], said: "阿森还我 3000")
        let error = try #require(result.error, "应该拒；实际 \(result.json.rendered())")
        #expect(error.code == .invalid, "实际 \(error.code.rawValue)")
        let expected = "阿森挂着的欠条加起来只剩 £300.00，这笔 £3,000.00 比它多。还清就记 £300.00；多出来的 £2,700.00 是什么钱，先问用户再另记。"
        let message = error.message
        #expect(message == expected, "实际 \(message)")
        #expect(turn.draftCard == nil, "不该摆卡；blockNames \(turn.blockNames)")
        #expect(w.digest() == before, "账变了")
        #expect(remainingMinor(gbpID, w.context) == 30000)
        #expect(remainingMinor(jpyID, w.context) == 3000)

        let en = try AIC3World(lang: "en")
        try addOwedToMe(en.context, who: "Ken", amount: 300, currency: "GBP")
        try addOwedToMe(en.context, who: "Ken", amount: 3000, currency: "JPY")
        let (enResult, enTurn) = await en.call(ProposeReceiptTool(), ["entry": "got_back", "merchant": "Ken", "amount": 3000], said: "Ken paid me back 3000")
        let enError = try #require(enResult.error, "应该拒；实际 \(enResult.json.rendered())")
        let enExpected = "Ken's open IOUs come to £300.00 in all; £3,000.00 is more. To settle them, log £300.00; ask the user what the extra £2,700.00 is before logging it separately."
        let enMessage = enError.message
        #expect(enMessage == enExpected, "实际 \(enMessage)")
        #expect(enTurn.draftCard == nil, "不该摆卡；blockNames \(enTurn.blockNames)")
    }

    @Test("got_back：这个人一张欠条都没有，got_back 50 不带币种 ⇒ 照旧摆 GBP 草稿卡（单记一张收回）")
    func gotBackFromNobodyStillCard() async throws {
        let w = try AIC3World()
        let before = w.digest()
        let (task, turn) = await w.start(ProposeReceiptTool(), ["entry": "got_back", "merchant": "路人甲", "amount": 50], said: "路人甲还我 50")
        let card = try #require(turn.draftCard, "应该摆卡；blockNames \(turn.blockNames)")
        #expect(card.draft.entry == .gotBack)
        #expect(card.draft.currencyCode == "GBP", "实际 \(card.draft.currencyCode)")
        #expect(card.draft.amount == 50)
        #expect(w.digest() == before, "按之前账变了")
        _ = w.previews.decline(card.previewID)
        _ = await task.value
    }

    @Test("got_back：阿森欠用户 ¥3,000 和 €40，got_back 3000 不带币种 ⇒ 拒，others 两项按币种码字母序（EUR 在前），中 / 英逐字")
    func gotBackTwoOtherCurrenciesAreSortedByCode() async throws {
        let w = try AIC3World()
        let jpyID = try addOwedToMe(w.context, who: "阿森", amount: 3000, currency: "JPY")
        let eurID = try addOwedToMe(w.context, who: "阿森", amount: 40, currency: "EUR")
        let before = w.digest()
        let (result, turn) = await w.call(ProposeReceiptTool(), ["entry": "got_back", "merchant": "阿森", "amount": 3000], said: "阿森还我 3000")
        let error = try #require(result.error, "应该拒；实际 \(result.json.rendered())")
        #expect(error.code == .invalid, "实际 \(error.code.rawValue)")
        let expected = "阿森欠用户的欠条没有英镑的，只有 €40.00（EUR）、¥3,000（JPY）。这笔没写币种，会按主币种记成 £3,000.00；先问用户是不是阿森还的那一张，再带上 currency 记。"
        let message = error.message
        #expect(message == expected, "实际 \(message)")
        #expect(turn.draftCard == nil, "不该摆卡；blockNames \(turn.blockNames)")
        #expect(w.digest() == before, "账变了")
        #expect(remainingMinor(jpyID, w.context) == 3000)
        #expect(remainingMinor(eurID, w.context) == 4000)

        let en = try AIC3World(lang: "en")
        try addOwedToMe(en.context, who: "Ken", amount: 3000, currency: "JPY")
        try addOwedToMe(en.context, who: "Ken", amount: 40, currency: "EUR")
        let (enResult, enTurn) = await en.call(ProposeReceiptTool(), ["entry": "got_back", "merchant": "Ken", "amount": 3000], said: "Ken paid me back 3000")
        let enError = try #require(enResult.error, "应该拒；实际 \(enResult.json.rendered())")
        let enExpected = "Ken has no open IOU to the user in GBP; only €40.00 (EUR), ¥3,000 (JPY). This repayment has no currency and would be logged as £3,000.00: ask the user whether it pays back that one, then log it with currency."
        let enMessage = enError.message
        #expect(enMessage == enExpected, "实际 \(enMessage)")
        #expect(enTurn.draftCard == nil, "不该摆卡；blockNames \(enTurn.blockNames)")
    }

    @Test("got_back：同一种别的币种欠用户两张（¥3,000 + ¥1,000）⇒ 那一项是剩下的合计 ¥4,000")
    func gotBackSameOtherCurrencyIsSummed() async throws {
        let w = try AIC3World()
        try addOwedToMe(w.context, who: "阿森", amount: 3000, currency: "JPY")
        try addOwedToMe(w.context, who: "阿森", amount: 1000, currency: "JPY")
        let (result, _) = await w.call(ProposeReceiptTool(), ["entry": "got_back", "merchant": "阿森", "amount": 500], said: "阿森还我 500")
        let error = try #require(result.error, "应该拒；实际 \(result.json.rendered())")
        let expected = "阿森欠用户的欠条没有英镑的，只有 ¥4,000（JPY）。这笔没写币种，会按主币种记成 £500.00；先问用户是不是阿森还的那一张，再带上 currency 记。"
        let message = error.message
        #expect(message == expected, "实际 \(message)")
    }

    // MARK: 方向不串

    @Test("方向不串：阿森只欠用户 ¥3,000、用户却说 repaid（我还他）不带币种 ⇒ 他在我欠的那一侧没有欠条，照旧摆 GBP 草稿卡，不拦")
    func owedToMeIOUDoesNotBlockARepaid() async throws {
        let w = try AIC3World()
        let jpyID = try addOwedToMe(w.context, who: "阿森", amount: 3000, currency: "JPY")
        let before = w.digest()
        let (task, turn) = await w.start(ProposeReceiptTool(), ["entry": "repaid", "merchant": "阿森", "amount": 3000], said: "还阿森 3000")
        let card = try #require(turn.draftCard, "应该摆卡；blockNames \(turn.blockNames)")
        #expect(card.draft.entry == .repaid)
        #expect(card.draft.currencyCode == "GBP", "实际 \(card.draft.currencyCode)")
        #expect(card.draft.amount == 3000)
        #expect(w.digest() == before, "按之前账变了")
        _ = w.previews.decline(card.previewID)
        _ = await task.value
        #expect(remainingMinor(jpyID, w.context) == 3000, "欠用户的日元那张不该动")
    }

    @Test("方向不串：用户只欠阿森 ¥3,000、却说 got_back（他还我）不带币种 ⇒ 他在欠我的那一侧没有欠条，照旧摆 GBP 草稿卡，不拦")
    func iOweIOUDoesNotBlockAGotBack() async throws {
        let w = try AIC3World()
        let jpyID = try addIOwe(w.context, who: "阿森", amount: 3000, currency: "JPY")
        let before = w.digest()
        let (task, turn) = await w.start(ProposeReceiptTool(), ["entry": "got_back", "merchant": "阿森", "amount": 3000], said: "阿森还我 3000")
        let card = try #require(turn.draftCard, "应该摆卡；blockNames \(turn.blockNames)")
        #expect(card.draft.entry == .gotBack)
        #expect(card.draft.currencyCode == "GBP", "实际 \(card.draft.currencyCode)")
        #expect(card.draft.amount == 3000)
        #expect(w.digest() == before, "按之前账变了")
        _ = w.previews.decline(card.previewID)
        _ = await task.value
        #expect(remainingMinor(jpyID, w.context) == 3000, "我欠的日元那张不该动")
    }

    @Test("方向不串（同一个人两侧都有欠条）：阿森欠用户 ¥3,000、用户欠阿森 £100 和 €40，got_back 3000 不带币种 ⇒ 拒，话只认欠用户那一侧（我欠他的英镑不放行、欧元不进列表）")
    func gotBackIgnoresTheIOweSideOfTheSamePerson() async throws {
        let w = try AIC3World()
        let jpyID = try addOwedToMe(w.context, who: "阿森", amount: 3000, currency: "JPY")
        let gbpID = try addIOwe(w.context, who: "阿森", amount: 100, currency: "GBP")
        let eurID = try addIOwe(w.context, who: "阿森", amount: 40, currency: "EUR")
        let before = w.digest()
        let (result, turn) = await w.call(ProposeReceiptTool(), ["entry": "got_back", "merchant": "阿森", "amount": 3000], said: "阿森还我 3000")
        let error = try #require(result.error, "应该拒；实际 \(result.json.rendered())")
        #expect(error.code == .invalid, "实际 \(error.code.rawValue)")
        let message = error.message
        #expect(message == Self.zhGotBackOnlyYen, "实际 \(message)")
        #expect(turn.draftCard == nil, "不该摆卡；blockNames \(turn.blockNames)")
        #expect(w.digest() == before, "账变了")
        #expect(remainingMinor(jpyID, w.context) == 3000, "欠用户的日元那张；实际剩 \(remainingMinor(jpyID, w.context))")
        #expect(remainingMinor(gbpID, w.context) == 10000, "我欠的英镑那张；实际剩 \(remainingMinor(gbpID, w.context))")
        #expect(remainingMinor(eurID, w.context) == 4000, "我欠的欧元那张；实际剩 \(remainingMinor(eurID, w.context))")
    }

    @Test("方向不串（同一个人两侧都有欠条）：用户欠阿森 ¥3,000、阿森欠用户 £100 和 €40，repaid 3000 不带币种 ⇒ 拒，话只认用户欠他的那一侧（他欠我的英镑不放行、欧元不进列表）")
    func repaidIgnoresTheOwedToMeSideOfTheSamePerson() async throws {
        let w = try AIC3World()
        let jpyID = try addIOwe(w.context, who: "阿森", amount: 3000, currency: "JPY")
        let gbpID = try addOwedToMe(w.context, who: "阿森", amount: 100, currency: "GBP")
        let eurID = try addOwedToMe(w.context, who: "阿森", amount: 40, currency: "EUR")
        let before = w.digest()
        let (result, turn) = await w.call(ProposeReceiptTool(), ["entry": "repaid", "merchant": "阿森", "amount": 3000], said: "还阿森 3000")
        let error = try #require(result.error, "应该拒；实际 \(result.json.rendered())")
        #expect(error.code == .invalid, "实际 \(error.code.rawValue)")
        let message = error.message
        #expect(message == Self.zhOnlyYen, "实际 \(message)")
        #expect(turn.draftCard == nil, "不该摆卡；blockNames \(turn.blockNames)")
        #expect(w.digest() == before, "账变了")
        #expect(remainingMinor(jpyID, w.context) == 3000, "我欠的日元那张；实际剩 \(remainingMinor(jpyID, w.context))")
        #expect(remainingMinor(gbpID, w.context) == 10000, "欠用户的英镑那张；实际剩 \(remainingMinor(gbpID, w.context))")
        #expect(remainingMinor(eurID, w.context) == 4000, "欠用户的欧元那张；实际剩 \(remainingMinor(eurID, w.context))")
    }

    // MARK: 没联网：规则引擎（借还没说币种 ⇒ 跟这个人这一侧的欠条走，所有者定的新规矩；更多的句子见 FixRepayOfflineTests）

    /// 没联网时「阿森还我 3000」/「还给阿森 3000」不走 `propose_receipt`，走掌柜的闸（`KeeperIOUPhrases.needsTools`）和规则引擎
    /// （`KeeperEngine` 借还那一段 → `loanReply` → `counterpartyDraft` → `bankDraft`）。闸不拦、不回「要联网」，规则引擎摆一张草稿卡；
    /// 币种没说 ⇒ 跟这个人在这一侧的欠条走（他这一侧只有 ¥3,000 ⇒ JPY）；按了之后新多出来的交易全是 JPY，那张日元欠条结清（剩 0）。
    /// （这几句原来钉的是「币种落主币种 GBP、日元欠条不动」，那是联网那条路修之前的毛病；规则引擎这一段现在和联网那条路修后的落点一致。）
    private func offlineRepayDraftCheck(lang: String, direction: IOURow.Direction, who: String, sentence: String, entry: ReceiptEntry) async throws {
        let w = try F5World(lang: lang, consent: .declined, deviceReady: true)
        try IOUEngine.addIOU(direction, who: who, amount: 3000, currency: "JPY", context: w.context, now: MockupFixture.now)
        let side = direction == .owedToMe ? IOUEngine.owedToMe(context: w.context) : IOUEngine.iOwe(context: w.context)
        let jpyID = try #require(side.first { $0.who == who && $0.currency == "JPY" }?.iouID, "前提：加上了 \(who) 的日元欠条")
        let beforeIDs = Set(allTx(w.context).map(\.id))
        let before = w.digest
        let turn = await w.say(sentence)
        let after = w.digest
        let tag = "没联网「\(sentence)」（\(lang)）"
        #expect(turn.needsCloudBlock == nil, "\(tag)回了「要联网」；blockNames \(turn.blockNames)")
        guard let card = turn.draftCard else {
            Issue.record("\(tag)没摆草稿卡；blockNames \(turn.blockNames)")
            return
        }
        let shown = "entry \(card.draft.entry.rawValue) / currencyCode \(card.draft.currencyCode) / amount \(card.draft.amount ?? -1) / merchant \(card.draft.merchant ?? "nil")"
        #expect(card.draft.entry == entry, "\(tag)草稿 entry 不对；\(shown)；blockNames \(turn.blockNames)")
        #expect(card.draft.currencyCode == "JPY", "\(tag)草稿币种不对；\(shown)")
        #expect(card.draft.amount == 3000, "\(tag)草稿金额不对；\(shown)")
        #expect(card.draft.merchant == who, "\(tag)草稿商户不对；\(shown)")
        #expect(after == before, "\(tag)按之前账变了；\(shown)")
        w.actions.approve(card.previewID)
        await w.settle()
        #expect(card.state == .applied, "\(tag)按了之后 card.state \(card.state)；\(shown)")
        let fresh = allTx(w.context).filter { !beforeIDs.contains($0.id) }
        let allJPY = fresh.allSatisfy { $0.currencyCode == "JPY" }
        #expect(!fresh.isEmpty && allJPY, "\(tag)按了之后新多出来的交易币种 \(fresh.map(\.currencyCode))；\(shown)")
        #expect(remainingMinor(jpyID, w.context) == 0, "\(tag)日元那张欠条该结清；实际剩 \(remainingMinor(jpyID, w.context))")
    }

    @Test("没联网（规则引擎）：阿森只欠用户 ¥3,000，「阿森还我 3000」/ \"Ken paid me back 3000\" ⇒ 不回要联网，摆 got_back 的 JPY 草稿卡，按了新交易全是 JPY、日元欠条结清")
    func offlineGotBackWithoutCurrencyFollowsTheIOU() async throws {
        try await offlineRepayDraftCheck(lang: "zh-Hans", direction: .owedToMe, who: "阿森", sentence: "阿森还我 3000", entry: .gotBack)
        try await offlineRepayDraftCheck(lang: "en", direction: .owedToMe, who: "Ken", sentence: "Ken paid me back 3000", entry: .gotBack)
    }

    @Test("没联网（规则引擎）：用户只欠阿森 ¥3,000，「还给阿森 3000」/ \"I paid Ken back 3000\" ⇒ 不回要联网，摆 repaid 的 JPY 草稿卡，按了新交易全是 JPY、日元欠条结清")
    func offlineRepaidWithoutCurrencyFollowsTheIOU() async throws {
        try await offlineRepayDraftCheck(lang: "zh-Hans", direction: .iOwe, who: "阿森", sentence: "还给阿森 3000", entry: .repaid)
        try await offlineRepayDraftCheck(lang: "en", direction: .iOwe, who: "Ken", sentence: "I paid Ken back 3000", entry: .repaid)
    }
}
