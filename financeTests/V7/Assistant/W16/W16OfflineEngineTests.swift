//
//  W16OfflineEngineTests.swift
//  financeTests · v7 AI 接口批 · 第五批 W16：没联网规则十件 + 一句措辞（RULINGS H5-110 ①–⑩、H5-109 第一样）
//
//  只测没联网那条路（`KeeperEngine.reply` 默认的 `.full`；端侧模型是只跑 1.0 规则层的替身 `RulesOnlyKeeperModel`，⛔ 不跑 Apple 智能 / Claude）。
//  这一份只用改前就有的接口（引擎的 `reply`、`install`、`BillsEngine`、`ReceiptWriter`），好拿同一份放到改前的树上跑出「红」；
//  ⑧ 的落盘 / 当天有效要新口子，在 `W16LastReceiptTests`。
//  「这句要联网才答得了」= 引擎回 `outOfScope` / `queryRefused` 这类原因（`handleOnDevice` 照它换成那句话 +「让掌柜联网」钮）。
//  跑法：`bash scripts/v7/test.sh financeTests/W16OfflineEngineTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct W16OfflineEngineTests {

    private func reply(_ w: KeeperWorld, _ text: String) async -> KeeperReply {
        await w.engine.reply(text, context: w.context)
    }

    /// 没联网时回「这句要联网才答得了」（同 `W1bEngineTests.asksForTheCloud`）。
    private func asksForTheCloud(_ r: KeeperReply) -> Bool {
        guard let reason = r.escalation else { return false }
        return reason.promptsCloudOnDevice && !reason.keepsOnDeviceLine
    }

    // MARK: - ① 还信用卡 / 花呗 / 白条 / 借呗 ⇒ 要联网；房贷车贷照旧记开销

    @Test func repayingACardNeedsTheCloudOffline() async throws {
        for text in ["还信用卡 2000", "还花呗 300", "还了白条 500", "还借呗 1000", "还了招行信用卡 2000", "花呗还款 300",
                     "paid off my credit card 500", "Credit card repayment 200"] {
            let r = await reply(try KeeperWorld(), text)
            #expect(r.outcome.draft == nil, "\(text) → \(r.outcome.shape)")             // 改前：一张「还信用卡」的开销草稿
            #expect(asksForTheCloud(r), "\(text) → \(String(describing: r.escalation))")
        }
    }

    @Test func mortgagesAndCarLoansAreStillSpends() async throws {
        for (text, amount) in [("还房贷 5000", 5000.0), ("还车贷 2000", 2000.0)] {
            let r = await reply(try KeeperWorld(), text)
            let d = try #require(r.outcome.draft, "\(text) → \(r.outcome.shape)")
            #expect(d.entry == .spend && d.amount == amount, "\(text)")
            #expect(r.escalation == nil, "\(text)")
        }
        // 反例：说到卡、却不是还卡的（「信用卡利息 23.5」照 W1b 记一笔开销）。
        let interest = await reply(try KeeperWorld(), "信用卡利息 23.5")
        #expect(interest.outcome.draft?.amount == 23.5, "\(interest.outcome.shape)")
    }

    // MARK: - ② 一句话里两笔：点了贴纸接回原句、记那一笔，另一笔请他再说一次

    @Test func tappingAStickerLogsThatOneWithItsShopName() async throws {
        for (tap, merchant, amount) in [("£15.00", "午饭", 15.0), ("£3.50", "咖啡", 3.5)] {
            let w = try KeeperWorld()
            let ask = await reply(w, "午饭 15，咖啡 3.5")
            #expect(ask.outcome.followUpQuestion == "一句里有好几个数，这一张是多少？", "\(ask.outcome.shape)")   // 照旧问
            #expect(ask.outcome.followUpChips == ["£15.00", "£3.50"])
            let picked = await reply(w, tap)
            let d = try #require(picked.outcome.draft, "\(tap) → \(picked.outcome.shape)")
            #expect(d.amount == amount, "\(tap)")
            #expect(d.merchant == merchant, "\(tap) → \(picked.outcome.shape)")        // 改前：「£15.00」当一句新话，商户丢了
            #expect(d.currencyCode == "GBP")
            #expect(picked.outcome.keeperLine?.hasSuffix("另一笔再说一次，我再记。") == true, "\(picked.outcome.shape)")
        }
    }

    @Test func tappingAStickerInEnglish() async throws {
        let w = try KeeperWorld(lang: "en")
        let ask = await reply(w, "Lunch 15, coffee 3.5")
        #expect(ask.outcome.followUpChips == ["£15.00", "£3.50"], "\(ask.outcome.shape)")
        let picked = await reply(w, "£3.50")
        let d = try #require(picked.outcome.draft, "\(picked.outcome.shape)")
        #expect(d.amount == 3.5)
        #expect(d.merchant?.lowercased() == "coffee", "\(picked.outcome.shape)")
        #expect(picked.outcome.keeperLine?.hasSuffix(" Tell me the other one too and I'll log it.") == true, "\(picked.outcome.shape)")
    }

    @Test func oneThingWithSeveralNumbersTakesTheTappedNumber() async throws {
        // 「奶茶 15 一杯」不是两笔（1.0 的单价守卫问一句）：点了那颗就用原句的商户记这个数，⛔ 不说「另一笔」。
        let w = try KeeperWorld()
        let ask = await reply(w, "奶茶 15 一杯")
        let chip = try #require(ask.outcome.followUpChips.first, "\(ask.outcome.shape)")
        let picked = await reply(w, chip)
        let d = try #require(picked.outcome.draft, "\(picked.outcome.shape)")
        #expect(d.amount == 15)
        #expect(d.merchant?.contains("奶茶") == true, "\(picked.outcome.shape)")
        #expect(picked.outcome.keeperLine?.contains("另一笔") == false, "\(picked.outcome.shape)")
    }

    @Test func somethingElseAfterTheQuestionIsANewSentence() async throws {
        let w = try KeeperWorld()
        _ = await reply(w, "午饭 15，咖啡 3.5")
        let next = await reply(w, "打车 23")
        let d = try #require(next.outcome.draft, "\(next.outcome.shape)")
        #expect(d.amount == 23 && d.merchant == "打车", "\(next.outcome.shape)")
        // 那一问作废：「打车」那张草稿挂着时说「15」改的是打车那张（1.0 的多轮判据），⛔ 不再接回「午饭 15，咖啡 3.5」。
        let patched = await reply(w, "15")
        #expect(patched.outcome.draft?.merchant == "打车", "\(patched.outcome.shape)")
    }

    // MARK: - ③ 只写了 ¥：问「日元还是人民币？」+ 两颗贴纸（照稿图 85）

    @Test func bareYenAsksYenOrYuanAndLogsTheOneTapped() async throws {
        for (tap, code) in [("¥ 日元", "JPY"), ("¥ 人民币", "CNY")] {
            let w = try KeeperWorld()
            let ask = await reply(w, "拉面 ¥1200")
            #expect(ask.outcome.followUpQuestion == "1200 是日元还是人民币？", "\(ask.outcome.shape)")   // 改前：「这句要联网才答得了」
            #expect(ask.outcome.followUpChips == ["¥ 日元", "¥ 人民币"])
            #expect(asksForTheCloud(ask) == false)
            let picked = await reply(w, tap)
            let d = try #require(picked.outcome.draft, "\(tap) → \(picked.outcome.shape)")
            #expect(d.currencyCode == code, "\(tap)")
            #expect(d.amount == 1200, "\(tap)")
            #expect(d.merchant == "拉面", "\(tap) → \(picked.outcome.shape)")
        }
    }

    @Test func bareYenInEnglish() async throws {
        let w = try KeeperWorld(lang: "en")
        let ask = await reply(w, "Ramen ¥1200")
        #expect(ask.outcome.followUpQuestion == "Is 1200 yen or yuan?", "\(ask.outcome.shape)")
        #expect(ask.outcome.followUpChips == ["¥ Yen", "¥ Yuan"])
        let picked = await reply(w, "¥ Yen")
        #expect(picked.outcome.draft?.currencyCode == "JPY", "\(picked.outcome.shape)")
        #expect(picked.outcome.draft?.merchant?.lowercased() == "ramen", "\(picked.outcome.shape)")
    }

    @Test func aNumberAfterTheYenQuestionIsNotAnAnswer() async throws {
        // 问「日元还是人民币？」时说「1200」：不是在答它，⛔ 不当成主币种的 £1,200 记到拉面上。
        let w = try KeeperWorld()
        _ = await reply(w, "拉面 ¥1200")
        #expect(w.engine.continuesThread("1200", context: w.context) == false)
        #expect(w.engine.continuesThread("¥ 日元", context: w.context) == true)
    }

    // MARK: - ④ ⑥ 照现在（钉住）

    @Test func transfersToFamilyStayASpend() async throws {
        let d = try #require((await reply(try KeeperWorld(), "给妈妈转了 200")).outcome.draft)
        #expect(d.entry == .spend && d.amount == 200 && d.currencyCode == "GBP")
    }

    @Test func undatedFuturePurchasesStayNotLogged() async throws {
        for text in ["明天的电影票 30", "下个月的房租 800"] {
            let r = await reply(try KeeperWorld(), text)
            #expect(r.outcome.draft == nil, "\(text) → \(r.outcome.shape)")
            #expect(r.outcome.sayText == "还没发生的先不记，到那天再说一声。", "\(text) → \(r.outcome.shape)")
        }
    }

    // MARK: - ⑤ 「from + 人」⇒ 要联网，不加进账的认法

    @Test func moneyFromAPersonNeedsTheCloudOffline() async throws {
        for text in ["200 from Mum", "£50 from my brother", "got 30 from Dad", "£20 from Ming"] {     // Ming：英文夹具里钱庄欠条上的人
            let r = await reply(try KeeperWorld(lang: "en"), text)
            #expect(r.outcome.draft == nil, "\(text) → \(r.outcome.shape)")             // 改前：一笔 £200 的开销
            #expect(asksForTheCloud(r), "\(text) → \(String(describing: r.escalation))")
        }
        // 反例：from 后面是店（照常记一笔）。
        for text in ["coffee from Starbucks 4.5", "Lunch from Pret 8"] {
            let r = await reply(try KeeperWorld(lang: "en"), text)
            #expect(r.outcome.draft != nil, "\(text) → \(r.outcome.shape)")
        }
    }

    // MARK: - ⑦ 往金库存 / 从金库取 ⇒ 指去金库那一页

    @Test func vaultMovesPointToTheVaultPage() async throws {
        for text in ["往旅行基金存 200", "从金库取 100 出来", "Take £200 out of my holiday fund"] {
            let w = try KeeperWorld()
            let r = await reply(w, text)
            #expect(r.outcome.draft == nil, "\(text) → \(r.outcome.shape)")
            #expect(r.escalation == .elsewhere, "\(text) → \(String(describing: r.escalation))")   // 改前：outOfScope（要联网）
            #expect(r.outcome.sayText == "存钱目标在钱庄 · 金库里设。", "\(text) → \(r.outcome.shape)")
        }
    }

    // MARK: - ⑨ 后台自动打的固定账单不算「刚才那笔」；「先问我」按了才打的算

    @Test func autoPrintedBillsAreNotTheLastReceipt() async throws {
        let w = try KeeperWorld()
        KeeperEngine.install()
        let coffee = try #require(ShopNaming.resolve("Coffee", context: w.context))
        let mine = try ReceiptWriter.pay(ReceiptDraft(shopID: coffee.id, merchant: "星巴克", amount: 4.6, currencyCode: "GBP",
                                                      date: KeeperWorld.now, source: ReceiptSource.manual),
                                         shop: coffee, learn: false, context: w.context, now: KeeperWorld.now)
        #expect(KeeperEngine.lastWrittenReceiptID == mine.receiptID)
        let added = try BillsEngine.add(name: "健身房", amount: 35, day: 5, shop: nil, context: w.context, now: KeeperWorld.now)
        let bill = try #require(added.entityIDs.lazy.compactMap { BillsEngine.bill(id: $0, context: w.context) }.first)
        bill.nextDueDate = KeeperWorld.now.addingTimeInterval(-86_400)
        let records = try BillsEngine.runDue(context: w.context, now: KeeperWorld.now)
        #expect(records.isEmpty == false)                                              // 真打出来了一张
        #expect(KeeperEngine.lastWrittenReceiptID == mine.receiptID)                   // 改前：自动打的那张健身房
    }

    @Test func anAskFirstBillThePersonPrintedIsTheLastReceipt() async throws {
        let w = try KeeperWorld()
        KeeperEngine.install()
        let added = try BillsEngine.add(name: "电费", amount: 60, day: 5, shop: nil, askFirst: true, context: w.context, now: KeeperWorld.now)
        let bill = try #require(added.entityIDs.lazy.compactMap { BillsEngine.bill(id: $0, context: w.context) }.first)
        let record = try BillsEngine.post(bill, amount: 68.4, context: w.context, now: KeeperWorld.now)
        let printed = try #require(record.entityIDs.first { w.transaction($0) != nil })
        #expect(KeeperEngine.lastWrittenReceiptID == printed)
    }

    // MARK: - ⑩ 带钱庄字眼的帮助题 ⇒ 要联网；问数 / 人 / 时间的照旧答

    @Test func bankHelpQuestionsNeedTheCloudOffline() async throws {
        var answered: [String] = []
        for (id, said) in W1bWin028Tests.bankHelp {
            let w = try KeeperWorld()
            let r = await reply(w, said)
            if r.outcome.answer != nil { answered.append("\(id) \(said) → \(r.outcome.shape)") }
        }
        // 改前：104 句里 101 句摆出钱庄 / 欠条 / 进账 / 金库的数（W1b-NOTES §9 第 11 条）。
        #expect(answered.isEmpty, "\(answered.count) 句还在摆数：\(answered.prefix(12).joined(separator: "\n"))")
    }

    @Test func theThreeThatReadAWordAsAPersonNeedTheCloud() async throws {
        for text in ["删掉 AA 支出后朋友的欠条还在吗？", "AA的欠条算章吗？", "Does the total include money I lent out?"] {
            let r = await reply(try KeeperWorld(), text)
            #expect(asksForTheCloud(r), "\(text) → \(r.outcome.shape)")                 // 改前：「钱庄里没有跟…的欠条」
        }
    }

    @Test func theFivePrintedReadQuestionsAreStillAnswered() async throws {
        // 对方 45 句查数题里整句等于 App 印出来的那 5 句（`W1bWin028Tests.bankReadKept`）没联网照旧答。
        for (id, said) in W1bWin028Tests.bankRead where W1bWin028Tests.bankReadKept.contains(id) {
            let r = await reply(try KeeperWorld(), said)
            #expect(r.outcome.answer != nil, "\(id) \(said) → \(r.outcome.shape)")
        }
    }

    @Test func bankFigureQuestionsAreStillAnswered() async throws {
        for text in ["谁还欠我钱", "我欠谁", "金库有多少", "这个月进账多少", "还有多少没报", "阿明还欠我多少",
                     "Who owes me?", "Who do I owe?", "Vault total?", "Income this month?", "Claims outstanding?"] {
            let r = await reply(try KeeperWorld(), text)
            #expect(r.escalation == nil, "\(text) → \(String(describing: r.escalation)) \(r.outcome.shape)")
            #expect(r.outcome.answer != nil || r.outcome.sayText != nil, "\(text) → \(r.outcome.shape)")
        }
    }

    // MARK: - 措辞（H5-109 第一样）

    @Test func noLastReceiptSaysToday() async throws {
        let zh = await reply(try KeeperWorld(), "刚才那笔改成 30")
        #expect(zh.outcome.sayText == "今天还没记过。你说的是哪家店的那张？", "\(zh.outcome.shape)")
        // 英文：同一句 KeeperCopy（「change that last one to 30」英文走的是批量改那条、回「Didn't catch which ones…」，不是这一句，没改）。
        #expect(KeeperCopy.noLastReceipt("en") == "Nothing logged today yet. Which shop was it?")
    }
}
