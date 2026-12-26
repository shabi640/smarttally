//
//  ReceiptScreensTests.swift
//  financeTests · v7 屏幕组 U2（进店与小票）
//
//  简报点名的四样：47 后果单的数字与中英文行、60 金额三选项（24.5 → 2.45 / 245）、18 AA 分摊（96 / 4、自定）、40 七天标签；
//  另加：数字键盘、大额口径、本月第几次、08 / 19 打出来的小票上的字、写入姿势（付款 / 学规则 / AA / 删 / 改 / 撤销）。
//  全局状态（StreetClock / StreetSettings / StreetEvents）钉死后复原；套件挂 `.v7Serial`（进程级的门）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@MainActor
final class U2World {
    let container: ModelContainer
    let ctx: ModelContext

    private let savedNow: () -> Date
    private let savedBillingDay: Int
    private let savedHome: String
    private let savedFirstOpen: Date?
    private let savedLate: Bool

    init(power: Bool = false, afterKeeper: Bool = false, lang: String = "zh-Hans") throws {
        container = try SharedModelContainer.makeInMemoryContainer()
        ctx = ModelContext(container)
        savedNow = StreetClock.now
        savedBillingDay = StreetSettings.billingDay
        savedHome = StreetSettings.homeCurrency
        savedFirstOpen = StreetSettings.firstOpenAt
        savedLate = StreetSettings.lateEntryStamps
        let pinned = MockupFixture.now
        StreetClock.now = { pinned }
        StreetSettings.billingDay = 1
        StreetSettings.homeCurrency = "GBP"
        StreetSettings.firstOpenAt = MockupFixture.firstOpenAt
        StreetSettings.lateEntryStamps = true
        StreetEvents.reset()
        StreetEvents.on { event, context in StampEngine.handle(event, context: context) }
        ReceiptWriter.lastPayment = nil
        try MockupFixture.seed(into: ctx, lang: lang)
        if power { try MockupFixture.seedPowerPlan(context: ctx) }
        if afterKeeper { try MockupFixture.seedAfterKeeperEntry(context: ctx, lang: lang) }
    }

    func tearDown() {
        StreetClock.now = savedNow
        StreetSettings.billingDay = savedBillingDay
        StreetSettings.homeCurrency = savedHome
        StreetSettings.firstOpenAt = savedFirstOpen
        StreetSettings.lateEntryStamps = savedLate
        StreetEvents.reset()
        ReceiptWriter.lastPayment = nil
    }

    var transactions: [Transaction] { (try? ctx.fetch(FetchDescriptor<Transaction>())) ?? [] }
    var rules: [CategoryRule] { (try? ctx.fetch(FetchDescriptor<CategoryRule>())) ?? [] }
    func tx(_ id: UUID) -> Transaction? { transactions.first { $0.id == id } }
    func shop(_ key: String) throws -> TransactionCategory {
        try #require(ShopsEngine.allShops(context: ctx).first { $0.systemKey == key })
    }
    func activeAwards(_ id: UUID) -> [Award] {
        StampEngine.awards(sourceID: id, context: ctx).filter { $0.revokedAt == nil }
    }
}

@Suite(.v7Serial)
struct ReceiptScreensTests {

    // MARK: - 60 改金额：三个选项

    @Test func amountOptionsForTwentyFourFifty() {
        let o = AmountSuggestions.options(for: 24.5, currency: "GBP")
        #expect(o.map(\.value) == [24.50, 2.45, 245.00])
        #expect(o.map(\.kind) == [.current, .missingDot, .extraZero])
        #expect(o.map { AmountSuggestions.label($0, currency: "GBP", lang: "zh-Hans") }
                == ["£24.50 · 现在", "£2.45 · 少了小数点？", "£245.00 · 多了个 0？"])
        #expect(o.map { AmountSuggestions.label($0, currency: "GBP", lang: "en") }
                == ["£24.50 · now", "£2.45 · missing a decimal?", "£245.00 · an extra 0?"])
        // 退款（负数）按绝对值给；太小的除不下去就不给那一项；日元没有小数。
        #expect(AmountSuggestions.options(for: -35, currency: "GBP").map(\.value) == [35, 3.5, 350])
        #expect(AmountSuggestions.options(for: 0.01, currency: "GBP").map(\.value) == [0.01, 0.1])
        #expect(AmountSuggestions.options(for: 1180, currency: "JPY").map(\.value) == [1180, 118, 11800])
    }

    // MARK: - 数字键盘

    @Test func amountInputKeys() {
        var a = AmountInput(currency: "GBP")
        #expect(a.display == nil)
        for k: STNumPad.Key in [.digit(0), .digit(3), .digit(2), .dot, .digit(5), .digit(0), .digit(9)] { a.press(k) }
        #expect(a.text == "32.50")
        a.press(.delete)
        #expect(a.text == "32.5")
        #expect(a.value == 32.5)

        // 预填的（掌柜带来的 32）：按第一个数字整个换掉；退格清空。
        var p = AmountInput(currency: "GBP", prefill: 32)
        #expect(p.text == "32")
        p.press(.digit(7))
        #expect(p.text == "7")
        var q = AmountInput(currency: "GBP", prefill: 24.5)
        #expect(q.text == "24.50")
        q.press(.delete)
        #expect(q.text.isEmpty)
        #expect(q.isPositive == false)

        // 「.」打头补 0；日元按不出小数点。
        var d = AmountInput(currency: "GBP")
        d.press(.dot)
        #expect(d.text == "0.")
        var y = AmountInput(currency: "JPY")
        for k: STNumPad.Key in [.digit(1), .dot, .digit(1), .digit(8), .digit(0)] { y.press(k) }
        #expect(y.text == "1180")
    }

    // MARK: - 18 AA 分摊

    @Test func aaSplitEvenCustomAndOthersPaid() throws {
        let even = try #require(AAMath.split(total: 96, people: 4, currency: "GBP"))
        #expect(even.mine == 24)
        #expect(even.others == [24, 24, 24])
        #expect(even.owedToMe == 72)

        let custom = try #require(AAMath.split(total: 96, people: 4, mine: 30, currency: "GBP"))
        #expect(custom.mine == 30)
        #expect(custom.others == [22, 22, 22])

        // 除不尽：平分的零头归垫钱的我。
        let odd = try #require(AAMath.split(total: 100, people: 3, currency: "GBP"))
        #expect(odd.mine == 33.34)
        #expect(odd.others == [33.33, 33.33])

        // 别人付的：我欠付钱的那个人我的那份，没有欠我的。
        let theyPaid = try #require(AAMath.split(total: 96, people: 4, payerIsMe: false, currency: "GBP"))
        #expect(theyPaid.mine == 24)
        #expect(theyPaid.others.isEmpty)

        // 我的那份 ≥ 一共 / 只有一个人：分不开。
        #expect(AAMath.split(total: 96, people: 4, mine: 96, currency: "GBP") == nil)
        #expect(AAMath.split(total: 96, people: 1, currency: "GBP") == nil)

        // 名单里写明了「我」的那一项不当欠条的名字。
        #expect(AAMath.otherNames(["我", " 阿明 ", "", "小周", "Me"]) == ["阿明", "小周"])

        let split = AAMath.Split(mine: 24, others: [24, 24, 24])
        #expect(ReceiptCopy.mineRow(split, payerIsMe: true, payer: nil, currency: "GBP", lang: "zh-Hans") == "我的 £24 · 别人欠我 £72")
        #expect(ReceiptCopy.mineRow(split, payerIsMe: true, payer: nil, currency: "GBP", lang: "en") == "Mine £24 · owed to me £72")
        #expect(ReceiptCopy.aaRow(people: 4, custom: false, payerIsMe: true, payer: nil, lang: "zh-Hans") == "4 人 · 平分 · 我付的")
        #expect(ReceiptCopy.aaRow(people: 4, custom: false, payerIsMe: true, payer: nil, lang: "en") == "4 people · equal · I paid")
    }

    // MARK: - 40 最近七天

    @Test func timeSheetSevenDayLabels() {
        let now = MockupFixture.date(2026, 11, 24, 9, 41)
        let days = TimeSheetDays.lastSeven(endingAt: now)
        #expect(days.map(\.strip.day) == ["18", "19", "20", "21", "22", "23", "24"])
        #expect(days.map(\.strip.weekday) == ["WED", "THU", "FRI", "SAT", "SUN", "MON", "TUE"])
        // 跨月：12.02 往前七天。
        let dec = TimeSheetDays.lastSeven(endingAt: MockupFixture.date(2026, 12, 2, 8, 0))
        #expect(dec.map(\.strip.day) == ["26", "27", "28", "29", "30", "1", "2"])
        // 快捷：刚才（抹掉秒）/ 昨晚 20:00。
        #expect(ReceiptFormat.hm(TimeSheetDays.lastNight(now)) == "20:00")
        #expect(StreetClock.dayKey(TimeSheetDays.lastNight(now)) == "2026-11-23")
        #expect(TimeSheetDays.justNow(now) == now)
        #expect(ReceiptFormat.relative(MockupFixture.date(2026, 11, 22, 19, 40), now: now, lang: "zh-Hans") == "11.22 周日 19:40")
        #expect(ReceiptFormat.relative(MockupFixture.date(2026, 11, 22, 19, 40), now: now, lang: "en") == "11.22 Sun 19:40")
        #expect(ReceiptFormat.relative(MockupFixture.date(2026, 11, 24, 14, 3), now: now, lang: "zh-Hans") == "今天 14:03")
        #expect(ReceiptFormat.monthDayTime(MockupFixture.date(2026, 11, 23, 12, 30), lang: "zh-Hans") == "11 月 23 日 12:30")
        #expect(ReceiptFormat.monthDayTime(MockupFixture.date(2026, 11, 23, 12, 30), lang: "en") == "23 Nov · 12:30")
    }

    // MARK: - 47 后果单

    @Test @MainActor func deleteConsequencesNumbersAndLines() throws {
        let w = try U2World(power: true)
        defer { w.tearDown() }
        let nandos = try #require(w.tx(MockupFixture.IDs.yesterdayNandos))

        let zh = ReceiptConsequences.forDelete(nandos, context: w.ctx, lang: "zh-Hans")
        #expect(zh.shopTotalAfter == 363.5)
        #expect(zh.visitsAfter == 11)
        #expect(zh.dayTotalAfter == 24)
        #expect(zh.stampsTaken == 2)
        #expect(zh.powerReturned == 24.5)
        #expect(zh.powerLeftAfter.map { ($0 * 100).rounded() } == 34270)
        #expect(zh.lines.map(\.k) == ["吃饭铺", "账本", "章", "电力", "后悔了"])
        #expect(zh.lines.map(\.v) == ["本月变成 £363.50 · 11 次",
                                     "11.23 那格变成 £24.00 · 封不动",
                                     "这张的 2 个收回（写了一句的）",
                                     "退回 £24.50 · 剩 £342.70",
                                     "20 条回执里能撤销 · 原样回来"])

        let en = ReceiptConsequences.forDelete(nandos, context: w.ctx, lang: "en")
        #expect(en.lines.map(\.k) == ["Food shop", "Ledger", "Stamps", "Power", "Changed your mind?"])
        #expect(en.lines.map(\.v) == ["this month becomes £363.50 · 11 visits",
                                     "the 11.23 cell becomes £24.00 · seal stays",
                                     "2 stamps taken back (it had a note)",
                                     "£24.50 returned · £342.70 left",
                                     "undo from the last 20 history items · comes back as it was"])
    }

    @Test @MainActor func deleteConsequencesWithoutPowerAndForBankRows() throws {
        let w = try U2World()
        defer { w.tearDown() }
        // 看看派：没有电力那一行。
        let nandos = try #require(w.tx(MockupFixture.IDs.yesterdayNandos))
        let watch = ReceiptConsequences.forDelete(nandos, context: w.ctx, lang: "zh-Hans")
        #expect(watch.lines.map(\.k) == ["吃饭铺", "账本", "章", "后悔了"])
        #expect(watch.powerReturned == nil)
        // 钱庄的行（AA 的欠条）：不算花掉 ⇒ 没有店 / 账本 / 电力；欠条伴行没有章。
        let ming = try #require(w.tx(MockupFixture.IDs.iouMing))
        let bank = ReceiptConsequences.forDelete(ming, context: w.ctx, lang: "zh-Hans")
        #expect(bank.lines.map(\.k) == ["章", "后悔了"])
        #expect(bank.lines.first?.v == "这张没有章，不收")
    }

    // MARK: - 大额 / 本月第几次

    @Test @MainActor func bigReceiptRuleAndVisitIndex() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let threshold = try #require(ReceiptRules.bigThreshold(currency: "GBP", periodContaining: MockupFixture.now, context: w.ctx))
        #expect(threshold == 51)
        let amazon = try #require(w.tx(MockupFixture.IDs.yesterdayAmazon))
        let nandos = try #require(w.tx(MockupFixture.IDs.yesterdayNandos))
        let zara = try #require(w.tx(MockupFixture.IDs.yesterdayZara))
        #expect(ReceiptRules.isBig(amazon, context: w.ctx))
        #expect(!ReceiptRules.isBig(nandos, context: w.ctx))
        #expect(!ReceiptRules.isBig(zara, context: w.ctx))
        // 14「本月第 12 次来吃饭铺」；退款不算一次。
        #expect(ReceiptRules.visitIndex(of: nandos, context: w.ctx) == 12)
        #expect(ReceiptRules.visitIndex(of: zara, context: w.ctx) == nil)
        // 小票号按时间排：后记的比先记的大。
        #expect(ReceiptRules.receiptNumber(of: amazon, context: w.ctx) > ReceiptRules.receiptNumber(of: nandos, context: w.ctx))
    }

    // MARK: - 08 / 19 打出来的小票

    @Test @MainActor func printedReceiptAfterKeeperEntry() throws {
        let w = try U2World(power: true, afterKeeper: true)
        defer { w.tearDown() }
        let tx = try #require(w.tx(MockupFixture.IDs.afterStarbucks))
        let m = PrintedReceiptModel(tx: tx, context: w.ctx, lang: "zh-Hans")
        #expect(m.head == "RECEIPT · 11.24")
        #expect(m.rows.map(\.n) == ["星巴克"])
        #expect(m.rows.first?.s == "咖啡 · 下午和同事")
        #expect(m.rows.first?.amount == "32.00")
        #expect(m.total.0 == "PAID")
        #expect(m.total.1 == "£32.00")
        #expect(m.meta.first?.0 == "咖啡铺本月 £73.80 · 10 次")
        #expect(m.meta.first?.1 == "今天第 4 张 · £81.50")
        #expect(m.extra.first?.0 == "这家店额度 £120 · 剩 £46.20")
        #expect(m.extra.first?.1 == "本月电力 剩 £286")
        #expect(m.offersNote == false)
        #expect(m.gain == "+2 章")

        let en = PrintedReceiptModel(tx: tx, context: w.ctx, lang: "en")
        #expect(en.meta.first?.0 == "Coffee this month £73.80 · 10 visits")
        #expect(en.meta.first?.1 == "Today's no. 4 · £81.50")
        #expect(en.extra.first?.0 == "Shop limit £120 · £46.20 left")
        #expect(en.extra.first?.1 == "Monthly power £286 left")
    }

    @Test @MainActor func printedAAReceiptHasThreeParts() throws {
        let w = try U2World(power: true)
        defer { w.tearDown() }
        let mine = try #require(w.tx(MockupFixture.IDs.aaMine))
        let m = PrintedReceiptModel(tx: mine, context: w.ctx, lang: "zh-Hans")
        #expect(m.head == "RECEIPT · 11.22")
        #expect(m.rows.map(\.n) == ["Nando's", "我的那份", "欠条 ×3"])
        #expect(m.rows.map(\.amount) == ["96.00", "24.00", "72.00"])
        #expect(m.rows.map(\.kind) == [.normal, .normal, .income])
        #expect(m.rows[0].s == "吃饭 · 和同事 · AA 4 人")
        #expect(m.rows[1].s == "记进吃饭铺 · 电力扣这个")
        #expect(m.rows[2].s == "阿明 · 小周 · Sam · 每人 £24")
        #expect(m.total.1 == "£96.00")
        #expect(m.meta.first?.0 == "吃饭铺本月 +£24")
        #expect(m.meta.first?.1 == "钱庄 · 别人欠我 +£72")
        #expect(m.extra.first?.0 == "谁还了去钱庄点一下")
    }

    // MARK: - 06 / 07 / 18 掌柜那一句

    @Test @MainActor func keeperLinesOnShopPay() throws {
        let w = try U2World(power: true)
        defer { w.tearDown() }
        let eat = try w.shop("eat")
        let zh = ReceiptCopy.shopInLine(shop: eat, currency: "GBP", context: w.ctx, lang: "zh-Hans")
        #expect(zh.text == "吃饭铺本月 £388 · 12 次，上次是昨天 Nando's。这家店没定额度，本月电力还剩 £318。付完我给你打小票。")
        #expect(zh.bold == ["£388", "£318"])
        let en = ReceiptCopy.shopInLine(shop: eat, currency: "GBP", context: w.ctx, lang: "en")
        #expect(en.text == "Food shop this month: £388 · 12 visits, last one yesterday at Nando's. No limit on this shop; monthly power left: £318. Pay and I'll print your receipt.")

        let coffee = try w.shop("coffee")
        let line07 = ReceiptCopy.draftLine(merchant: "星巴克", amount: 32, currency: "GBP", shop: coffee, aa: nil,
                                           powerOn: false, fromShortcut: false, lang: "zh-Hans")
        #expect(line07.text == "「星巴克 32」—— 带你去咖啡铺，店名和时间我填好了，看一眼就付。")
        #expect(line07.bold == ["咖啡铺"])
        let aa = AASplitDraft(total: 96, mine: 24, people: 4)
        let line18 = ReceiptCopy.draftLine(merchant: "Nando's", amount: 96, currency: "GBP", shop: eat, aa: aa,
                                           powerOn: true, fromShortcut: false, lang: "zh-Hans")
        #expect(line18.text == "「Nando's 96，四个人 AA」—— 一共 £96，你的那份 £24 记进吃饭铺，电力也只扣 £24；另外三份记成 3 张欠条放进钱庄，谁还了点一下。")
        let line18en = ReceiptCopy.draftLine(merchant: "Nando's", amount: 96, currency: "GBP", shop: eat, aa: aa,
                                             powerOn: true, fromShortcut: false, lang: "en")
        #expect(line18en.text == "\"Nando's 96, split four ways\": total £96, your share £24 goes to Food and power only takes £24; the other three become 3 IOUs in the Bank. Tap when someone pays you back.")
        // 没认出店。
        #expect(ReceiptCopy.draftLine(merchant: "星巴克", amount: 32, currency: "GBP", shop: nil, aa: nil,
                                      powerOn: false, fromShortcut: false, lang: "zh-Hans").text == "金额我填了，店你选。")
        // 付款钮。
        #expect(ReceiptCopy.payTitle(amount: 32, currency: "GBP", shop: coffee, entry: .spend, split: nil, payerIsMe: true,
                                     payer: nil, lang: "zh-Hans") == "付款 £32.00 → 咖啡")
        #expect(ReceiptCopy.payTitle(amount: 96, currency: "GBP", shop: eat, entry: .spend,
                                     split: AAMath.Split(mine: 24, others: [24, 24, 24]), payerIsMe: true, payer: nil,
                                     lang: "en") == "Pay £96 → Food £24 · IOU ×3")
    }

    // MARK: - 写入姿势

    @Test @MainActor func manualPaymentWritesStampsRecordAndUndoes() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let eat = try w.shop("eat")
        let draft = ReceiptDraft(shopID: eat.id, merchant: "Pret", amount: 12.5, currencyCode: "GBP",
                                 date: MockupFixture.now, source: ReceiptSource.manual)
        let p = try ReceiptWriter.pay(draft, shop: eat, learn: false, context: w.ctx)
        let tx = try #require(w.tx(p.receiptID))
        #expect(tx.category == "Food")
        #expect(tx.amount == 12.5)
        #expect(tx.source == ReceiptSource.manual)
        #expect(tx.createdAt == MockupFixture.now)
        #expect(w.activeAwards(tx.id).count == 1)
        let record = try #require(HistoryEngine.record(id: p.recordIDs[0], context: w.ctx))
        #expect(record.changeKind == .addReceipt)
        #expect(record.changeActor == .me)
        #expect(record.titleZh == "记了 Pret £12.50")
        #expect(record.awardIDs == w.activeAwards(tx.id).map(\.id))

        try ReceiptWriter.undoPayment(receiptID: p.receiptID, context: w.ctx)
        #expect(w.tx(p.receiptID) == nil)
        #expect(w.activeAwards(p.receiptID).isEmpty)
    }

    @Test @MainActor func keeperPaymentLearnsRuleAndUndoTakesBothBack() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let coffee = try w.shop("coffee")
        let draft = ReceiptDraft(shopID: coffee.id, merchant: "Gail's", amount: 4.2, currencyCode: "GBP",
                                 date: MockupFixture.now, note: "和同事", source: ReceiptSource.keeper)
        let before = w.rules.count
        let p = try ReceiptWriter.pay(draft, shop: coffee, learn: true, context: w.ctx)
        #expect(p.recordIDs.count == 2)
        #expect(p.learnedMerchant == "Gail's")
        #expect(w.rules.count == before + 1)
        let tx = try #require(w.tx(p.receiptID))
        #expect(tx.source == ReceiptSource.keeper)
        #expect(w.activeAwards(tx.id).count == 2)                  // 一个章 + 写了一句的章
        #expect(HistoryEngine.record(id: p.recordIDs[0], context: w.ctx)?.changeActor == .keeper)

        try ReceiptWriter.undoPayment(receiptID: p.receiptID, context: w.ctx)
        #expect(w.tx(p.receiptID) == nil)
        #expect(w.rules.count == before)
    }

    @Test @MainActor func aaPaymentWritesMineAndThreeIOUs() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let eat = try w.shop("eat")
        let draft = ReceiptDraft(shopID: eat.id, merchant: "Nando's", amount: 96, currencyCode: "GBP",
                                 date: MockupFixture.now, stickers: [.aa], source: ReceiptSource.keeper,
                                 aa: AASplitDraft(total: 96, mine: 24, people: 4, names: ["阿明", "小周", "Sam"]))
        let p = try ReceiptWriter.pay(draft, shop: eat, learn: false, context: w.ctx)
        let mine = try #require(w.tx(p.receiptID))
        #expect(mine.amount == 24)
        #expect(mine.isAA)
        #expect(p.debtIDs.count == 3)
        let debts = p.debtIDs.compactMap { w.tx($0) }
        #expect(debts.map(\.merchant) == ["阿明", "小周", "Sam"])
        #expect(debts.allSatisfy { $0.kind == .loanOut && $0.amount == 24 && $0.splitSourceID == mine.id })

        try ReceiptWriter.undoPayment(receiptID: p.receiptID, context: w.ctx)
        #expect(w.tx(p.receiptID) == nil)
        #expect(p.debtIDs.allSatisfy { w.tx($0) == nil })
    }

    @Test @MainActor func deleteThenUndoBringsReceiptAndStampsBack() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let id = MockupFixture.IDs.yesterdayNandos
        let nandos = try #require(w.tx(id))
        let awards = w.activeAwards(id).map(\.id)
        #expect(awards.count == 2)
        let record = try ReceiptWriter.delete(nandos, context: w.ctx)
        #expect(w.tx(id) == nil)
        #expect(w.activeAwards(id).isEmpty)
        #expect(record.changeKind == .deleteReceipt)
        #expect(Set(record.awardIDs) == Set(awards))

        try ReceiptWriter.undo(record, context: w.ctx)
        #expect(w.tx(id)?.amount == 24.5)
        #expect(Set(w.activeAwards(id).map(\.id)) == Set(awards))
    }

    @Test @MainActor func editsKeepStampsAndUndo() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let nandos = try #require(w.tx(MockupFixture.IDs.yesterdayNandos))
        let stampsBefore = w.activeAwards(nandos.id).count

        // 60 改金额：章不动，可撤销。
        let amount = try #require(try ReceiptWriter.editAmount(nandos, to: 26.8, context: w.ctx))
        #expect(nandos.amount == 26.8)
        #expect(amount.changeKind == .editAmount)
        #expect(w.activeAwards(nandos.id).count == stampsBefore)
        try ReceiptWriter.undo(amount, context: w.ctx)
        #expect(w.tx(nandos.id)?.amount == 24.5)
        // 同一个数不写回执。
        #expect(try ReceiptWriter.editAmount(nandos, to: 24.5, context: w.ctx) == nil)

        // 40 改时间：章跟着小票那天走。
        let newDate = MockupFixture.date(2026, 11, 22, 13, 0)
        let time = try #require(try ReceiptWriter.editTime(nandos, to: newDate, context: w.ctx))
        #expect(time.changeKind == .editTime)
        #expect(w.activeAwards(nandos.id).allSatisfy { $0.dayKey == "2026-11-22" })

        // 39 改备注：原来没备注的小票写一句 → 多一枚「写了一句」的章，进回执。
        let tesco = try #require(w.tx(MockupFixture.IDs.todayTesco))
        try ReceiptWriter.editNote(tesco, to: nil, context: w.ctx)
        let note = try #require(try ReceiptWriter.editNote(tesco, to: "周末的菜", context: w.ctx))
        #expect(note.changeKind == .editNote)
        #expect(note.awardIDs.count == 1)
        #expect(tesco.note == "周末的菜")
    }

    // MARK: - 64 贴纸：REASON = 报税备注（R3：写 taxNote，和小票备注分开）

    @Test @MainActor func tagsSheetReasonGoesToTaxNote() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let nandos = try #require(w.tx(MockupFixture.IDs.yesterdayNandos))
        #expect(StickerEngine.stickers(of: nandos) == [.tax])          // 夹具：Nando's 贴着税（稿图 14 / 64）
        #expect(nandos.taxNote == "和客户吃饭")                       // 64 的 REASON 预填 taxNote（夹具种的「和客户吃饭」），不是小票备注「和同事」
        let stampsBefore = w.activeAwards(nandos.id).count
        // 「贴好」（`TagsSheetBody.save` → `StickerEngine.applyStickers`）：税照旧 + REASON 改成「和客户吃饭 · 谈合同」
        // ⇒ 一条 editNote（改报税备注）；小票备注、章都不动。
        let records = try StickerEngine.applyStickers([.tax], on: nandos, taxNote: "和客户吃饭 · 谈合同", context: w.ctx)
        #expect(records.map(\.changeKind) == [.editNote])
        #expect(nandos.taxNote == "和客户吃饭 · 谈合同")
        #expect(nandos.note == "和同事")
        #expect(w.activeAwards(nandos.id).count == stampsBefore)
        // REASON 写成和小票备注同一句：照样写进报税备注（U2 的 `ReceiptWriter.applyStickers` 拿小票备注比，会漏写 —— 64 不再走它）。
        let same = try StickerEngine.applyStickers([.tax], on: nandos, taxNote: "和同事", context: w.ctx)
        #expect(same.map(\.changeKind) == [.editNote])
        #expect(nandos.taxNote == "和同事")
        // 撤销（真执行器）：一条一条退回去，报税备注回到没写；小票备注一直是「和同事」。
        try ReceiptWriter.undo(try #require(same.first), context: w.ctx)
        #expect(nandos.taxNote == "和客户吃饭 · 谈合同")
        try ReceiptWriter.undo(try #require(records.first), context: w.ctx)
        #expect(nandos.taxNote == "和客户吃饭")                       // 回到夹具种的那句
        #expect(nandos.note == "和同事")
    }

    @Test @MainActor func moveShopRemembersRule() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let nandos = try #require(w.tx(MockupFixture.IDs.yesterdayNandos))
        let coffee = try w.shop("coffee")
        let records = try ReceiptWriter.editShop(nandos, to: coffee, remember: true, context: w.ctx)
        #expect(records.map(\.changeKind) == [.editShop, .editRule])
        #expect(nandos.category == "Coffee")
        let rule = try #require(w.rules.first { $0.merchantKeyword == "Nando's" })
        #expect(rule.category == "Coffee")
        #expect(rule.isUserDefined)
    }
}
