//
//  BillsScreensTests.swift
//  financeTests · v7 屏幕组 U9（固定账单）
//
//  简报点名的三样：27 黑块与行的文案（中英，含 6th / 24th 序数）、49 纸条（DueNote）文案、38 删单子的行；
//  另加：28 字段与掌柜那句（打过 / 先问我没打过 / 停着 / 固定进账 / 新建态）、50 弹层（标题 · 副标题 · 快捷数 · 单子，含有历史时的平均）、
//  写入（打这张记今天 · 跳过 · 几条同一天到接下一张 · 加一条 · 改名 / 金额 / 备注 / 开关 / 换店同值不写 · 停 / 再开 / 删 + 撤销）、
//  别的币种单列一张、备注取第一段。
//  全局状态（StreetClock / StreetSettings / StreetEvents）钉死后复原；套件挂 `.v7Serial`（进程级的门）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@MainActor
final class U9World {
    let container: ModelContainer
    let ctx: ModelContext

    private let savedNow: () -> Date
    private let savedBillingDay: Int
    private let savedHome: String
    private let savedFirstOpen: Date?
    private let savedLate: Bool

    /// `due`：49 / 50 的状态（电费今天 09:00 到日子，`MockupFixture.makeBillDue`）。
    init(lang: String = "zh-Hans", due: Bool = false) throws {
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
        try MockupFixture.seed(into: ctx, lang: lang)
        if due { try MockupFixture.makeBillDue(context: ctx) }
    }

    func tearDown() {
        StreetClock.now = savedNow
        StreetSettings.billingDay = savedBillingDay
        StreetSettings.homeCurrency = savedHome
        StreetSettings.firstOpenAt = savedFirstOpen
        StreetSettings.lateEntryStamps = savedLate
        StreetEvents.reset()
    }

    var transactions: [Transaction] { (try? ctx.fetch(FetchDescriptor<Transaction>())) ?? [] }
    func tx(_ id: UUID) -> Transaction? { transactions.first { $0.id == id } }
    func bill(_ id: UUID) throws -> RecurringTemplate { try #require(BillsEngine.bill(id: id, context: ctx)) }
    func page(_ lang: String) -> BillsPageModel {
        BillsPageModel.load(context: ctx, lang: lang, now: MockupFixture.now, home: "GBP")
    }
}

private typealias IDs = MockupFixture.IDs

@Suite(.v7Serial)
struct BillsScreensTests {

    // MARK: - 写法：序数、几号、金额

    @Test func ordinalsDaysAndMoney() {
        #expect([1, 2, 3, 4, 6, 11, 12, 13, 21, 22, 23, 24, 31].map(BillFormat.ordinal)
                == ["1st", "2nd", "3rd", "4th", "6th", "11th", "12th", "13th", "21st", "22nd", "23rd", "24th", "31st"])
        #expect(BillFormat.day(6, lang: "zh-Hans") == "6 号")
        #expect(BillFormat.day(24, lang: "en") == "24th")
        #expect(BillCopy.dayValue(day: 6, next: "12.06", lang: "zh-Hans") == "每月 6 号 · 下一张 12.06")
        #expect(BillCopy.dayValue(day: 6, next: "12.06", lang: "en") == "6th monthly · next 12.06")
        #expect(BillCopy.dayValue(day: 24, next: nil, lang: "en") == "24th monthly")
        #expect(BillFormat.plain(1200, "GBP") == "1,200.00")
        #expect(BillFormat.plain(-3200, "GBP") == "3,200.00")
        #expect(BillFormat.plain(1180, "JPY") == "1,180")
        #expect(BillFormat.whole(1277.99, "GBP") == "£1,278")
        #expect(BillFormat.compact(62, "GBP") == "£62")
        #expect(BillFormat.compact(61.37, "GBP") == "£61.37")
        #expect(BillFormat.exact(1200, "GBP") == "£1,200.00")
        #expect(BillFormat.boxCurrency("gbp") == "£ GBP")
        #expect(BillCopy.shortNote("房东 · 自动缴") == "房东")
        #expect(BillCopy.shortNote("电费") == "电费")
        #expect(BillCopy.shortNote("  ") == nil)
        #expect(BillCopy.shortNote(nil) == nil)
        #expect(BillCopy.dayConfirm(6, lang: "zh-Hans") == "就 6 号")
        #expect(BillCopy.dayConfirm(31, lang: "zh-Hans") == "就月底")
        #expect(BillCopy.dayConfirm(22, lang: "en") == "The 22nd")
    }

    // MARK: - 27 黑块与行（中文）

    @Test @MainActor func billsPageChinese() throws {
        let w = try U9World()
        defer { w.tearDown() }
        let m = w.page("zh-Hans")
        #expect(m.big == "£1,278")
        #expect(m.tag == "出 3 条 · 进 1 条 · 停 1 条")
        #expect(m.side == "每月出 3 条\n进 £3,200 · 1 条")
        #expect(m.capL == "下一张 12.06 · 房租 £1,200 · 自动")
        #expect(m.capR == "自动打 2 · 先问我 1")
        #expect(m.year == "2026")
        #expect(m.runningRight == "3 条 · 点一行改")
        #expect(m.groups.count == 1)
        let g = try #require(m.groups.first)
        #expect(g.head == "BILLS · 每月")
        #expect(g.total == "£1,277.99")
        #expect(g.rows.map(\.tm) == ["6 号", "6 号", "24 号"])
        #expect(g.rows.map(\.n) == ["房租", "Netflix", "电费"])
        #expect(g.rows.map(\.tag) == ["自动", "自动", "先问我"])
        #expect(g.rows.map(\.s) == ["房子铺 · 房东 · 下一张 12.06",
                                    "订阅铺 · 下一张 12.06",
                                    "房子铺 · 金额会变，到日子掌柜贴纸条问一句再打 · 下一张 12.24"])   // 账单就叫「电费」、备注空，小字不再重复它
        #expect(g.rows.map(\.amount) == ["1,200.00", "15.99", "62.00"])
        #expect(g.rows.map { BillsPageModel.billID(of: $0) } == [IDs.billRent, IDs.billNetflix, IDs.billElectricity])

        #expect(m.incomeRight == "1 条 · 进钱庄，不算花掉")
        let salary = try #require(m.income.first)
        #expect(salary.tm == "20 号")
        #expect(salary.n == "工资")
        #expect(salary.tag == "自动")
        #expect(salary.s == "钱庄 · 公司 · 下一张 12.20 · 到了掌柜提一句电力建议")
        #expect(salary.amount == "3,200.00")
        #expect(salary.kind == .income)

        #expect(m.stoppedRight == "1 条 · 随时再开")
        let spotify = try #require(m.stopped.first)
        #expect(spotify.tm == "停了")
        #expect(spotify.n == "Spotify")
        #expect(spotify.tag == "停")
        #expect(spotify.s == "订阅铺 · 10.01 停的 · 之前打过 2 张")
        #expect(spotify.amount == "10.99")
    }

    // MARK: - 27 黑块与行（英文：6th / 24th）

    @Test @MainActor func billsPageEnglish() throws {
        let w = try U9World(lang: "en")
        defer { w.tearDown() }
        let m = w.page("en")
        #expect(m.big == "£1,278")
        #expect(m.tag == "3 OUT · 1 IN · 1 PAUSED")
        #expect(m.side == "3 out each month\nin £3,200 · 1")
        #expect(m.capL == "Next 12.06 · Rent £1,200 · auto")
        #expect(m.capR == "auto 2 · ask me 1")
        #expect(m.runningRight == "3 · tap a row to edit")
        let g = try #require(m.groups.first)
        #expect(g.head == "BILLS · MONTHLY")
        #expect(g.rows.map(\.tm) == ["6th", "6th", "24th"])
        #expect(g.rows.map(\.n) == ["Rent", "Netflix", "Electricity"])
        #expect(g.rows.map(\.tag) == ["AUTO", "AUTO", "ASK ME"])
        #expect(g.rows.map(\.s) == ["Home shop · landlord · next 12.06",
                                    "Subs shop · next 12.06",
                                    "Home shop · varies, so the Keeper asks on the day · next 12.24"])
        #expect(m.incomeRight == "1 · goes to the Bank, not spending")
        #expect(m.income.first?.n == "Salary")
        #expect(m.income.first?.tm == "20th")
        #expect(m.income.first?.s == "Bank · Work · next 12.20 · the Keeper suggests a power figure when it lands")
        #expect(m.stoppedRight == "1 · resume any time")
        #expect(m.stopped.first?.tm == "paused")
        #expect(m.stopped.first?.tag == "PAUSED")
        #expect(m.stopped.first?.s == "Subs shop · paused 10.01 · 2 printed before")
        #expect(BillCopy.totalLabel("en") == "MONTHLY")
        #expect(BillCopy.addOne("en") == "Add one")
    }

    // MARK: - 28 字段与掌柜那一句

    @Test @MainActor func billFormRent() throws {
        let w = try U9World()
        defer { w.tearDown() }
        let rent = try w.bill(IDs.billRent)
        let f = BillForm.load(rent, context: w.ctx, lang: "zh-Hans")
        #expect(f.title == "房租")
        #expect(f.signIcon == "bills")
        #expect(f.signName == "房子")
        #expect(f.signSmall == "BILL · 固定账单")
        #expect(f.name == "房租")
        #expect(f.amount == "£1,200.00")
        #expect(f.day == "每月 6 号 · 下一张 12.06")
        #expect(f.shop == "房子铺")
        #expect(f.note == "房东 · 自动缴")
        #expect(f.auto)
        #expect(f.countsInPower == false)
        #expect(f.printed == 4)
        #expect(f.bubble.text == "从 08.06 起打过 \u{2060}4 张，都在房子铺里。改了日期下个月生效；停掉只是不再自动打，已打的小票一张不动。")
        #expect(f.bubble.bold == ["\u{2060}4"])

        let en = BillForm.load(rent, context: w.ctx, lang: "en")
        #expect(en.signSmall == "BILL · FIXED")
        #expect(en.signName == "Home")
        #expect(en.day == "6th monthly · next 12.06")
        #expect(en.shop == "Home shop")
        #expect(en.bubble.text == "Printed since 08.06: \u{2060}4 receipts, all in the Home shop. A new day applies next month; pausing only stops the auto receipts, nothing already printed changes.")

        // 加粗只认那一处：日子里的数撞上也不会加粗错（U+2060 垫在前面）。
        let runs = STRich.runs(f.bubble.text, bold: f.bubble.bold)
        #expect(runs.filter(\.bold).map(\.text) == ["\u{2060}4"])
    }

    @Test @MainActor func billFormOtherStates() throws {
        let w = try U9World()
        defer { w.tearDown() }
        // 先问我、还没打过（电费：夹具没种历史，FIXTURE §8-8）。
        let power = BillForm.load(try w.bill(IDs.billElectricity), context: w.ctx, lang: "zh-Hans")
        #expect(power.auto == false)
        #expect(power.printed == 3)   // 夹具给电费种了 5 / 6 / 7 月三张（50 的芯片）
        #expect(power.bubble.text == "从 05.24 起打过 \u{2060}3 张，都在房子铺里。改了日期下个月生效；停掉就不再到日子问你，已打的小票一张不动。")   // 夹具 5 / 6 / 7 月各一张电费
        // 停着的（Spotify）：「停掉」换「再开」，DAY 写停着。
        let spotify = BillForm.load(try w.bill(IDs.billSpotify), context: w.ctx, lang: "zh-Hans")
        #expect(spotify.isActive == false)
        #expect(spotify.day == "每月 1 号 · 停着")
        #expect(spotify.bubble.text == "停着：不自动打、也不问。之前打过 \u{2060}2 张，一张不动；「再开」从下一个日子接着打，停着的那几期不补。")
        // 固定进账（工资）：钱庄、不给换店。
        let salary = BillForm.load(try w.bill(IDs.incomeSalaryTemplate), context: w.ctx, lang: "zh-Hans")
        #expect(salary.isIncome)
        #expect(salary.shopChangeable == false)
        #expect(salary.shop == "钱庄 · 工资")
        #expect(salary.amount == "+£3,200.00")
        #expect(salary.signIcon == "swap")
        #expect(salary.signSmall == "IN · 固定进账")
        #expect(salary.bubble.text.hasPrefix("从 08.20 起打过 \u{2060}4 张，都在钱庄里。"))
        // 新建态：全是占位、不齐不能加。
        var draft = BillDraft()
        let empty = BillForm.draft(draft, context: w.ctx, lang: "zh-Hans")
        #expect(empty.isNew)
        #expect(empty.title == "加一条")
        #expect(empty.name == nil)
        #expect(empty.amount == nil)
        #expect(empty.day == nil)
        #expect(empty.shop == nil)
        #expect(empty.signName == "哪家店？")
        #expect(empty.canAdd == false)
        draft.name = "健身"
        draft.amount = 40
        draft.day = 28
        draft.shopName = "Home"
        let full = BillForm.draft(draft, context: w.ctx, lang: "zh-Hans")
        #expect(full.canAdd)
        #expect(full.amount == "£40.00")
        #expect(full.day == "每月 28 号")
        #expect(full.shop == "房子铺")
        #expect(full.signName == "房子")
    }

    // MARK: - 38 删单子

    @Test @MainActor func deleteLines() throws {
        let w = try U9World()
        defer { w.tearDown() }
        let zh = DeleteBillModel.load(try w.bill(IDs.billRent), context: w.ctx, lang: "zh-Hans")
        #expect(zh.title == "删除「房租」这条？")
        #expect(zh.sub == "删的是日程，不是小票")
        #expect(zh.lines.map(\.k) == ["已打的小票", "以后", "电力", "后悔了"])
        #expect(zh.lines.map(\.v) == ["4 张留着，房子铺里照样有", "6 号不再自动打，也不问", "不变（本来就不算）", "20 条回执里能撤销"])

        let wEn = try U9World(lang: "en")
        defer { wEn.tearDown() }
        let en = DeleteBillModel.load(try wEn.bill(IDs.billRent), context: wEn.ctx, lang: "en")
        #expect(en.title == "Delete the \"Rent\" bill?")
        #expect(en.sub == "This deletes the schedule, not the receipts")
        #expect(en.lines.map(\.k) == ["Printed receipts", "From now on", "Power", "Changed your mind?"])
        #expect(en.lines.map(\.v) == ["4 kept, still in the Home shop", "nothing on the 6th, no asking either",
                                      "unchanged (never counted)", "undo from the last 20 history items"])
    }

    @Test @MainActor func deleteLinesEdgeCases() throws {
        let w = try U9World()
        defer { w.tearDown() }
        // 没打过的（电费）
        let power = DeleteBillModel.load(try w.bill(IDs.billElectricity), context: w.ctx, lang: "zh-Hans")
        #expect(power.lines[0].v == "3 张留着，房子铺里照样有")
        #expect(power.lines[1].v == "24 号不再自动打，也不问")
        // 开了「算进电力」的（Netflix）
        try BillActions.setCountsInPower(IDs.billNetflix, true, context: w.ctx)
        let netflix = DeleteBillModel.load(try w.bill(IDs.billNetflix), context: w.ctx, lang: "zh-Hans")
        #expect(netflix.lines[2].v == "不变（已打的照算）")
        #expect(netflix.lines[0].v == "4 张留着，订阅铺里照样有")
        // 固定进账（工资）
        let salary = DeleteBillModel.load(try w.bill(IDs.incomeSalaryTemplate), context: w.ctx, lang: "zh-Hans")
        #expect(salary.lines[0].v == "4 张留着，钱庄里照样有")
        #expect(salary.lines[2].v == "不变（进账本来就不算）")
    }

    // MARK: - 49 纸条（DueNote → 文案，U1 调）

    @Test @MainActor func dueNoteTextForStreet() throws {
        let w = try U9World(due: true)
        defer { w.tearDown() }
        let notes = BillsEngine.dueNotes(context: w.ctx)
        #expect(notes.count == 1)
        let note = try #require(notes.first)
        let zh = BillCopy.dueNoteText(note, lang: "zh-Hans")
        #expect(zh.small == "FIXED · 到日子了 · 每月 24 号 · 先问我")
        #expect(zh.text.text == "电费 上回 £62，这回多少？说一句「电费 62」也行；没有就跳过。")   // 账单就叫「电费」，备注空（用户 11-09）
        #expect(zh.text.bold == ["电费"])
        #expect(zh.button == "打这张")
        let one = try #require(BillCopy.dueNotesText(notes, lang: "zh-Hans"))
        #expect(one.text.text == zh.text.text)
        #expect(BillCopy.dueNotesText([], lang: "zh-Hans") == nil)

        let wEn = try U9World(lang: "en", due: true)
        defer { wEn.tearDown() }
        let en = BillCopy.dueNoteText(try #require(BillsEngine.dueNotes(context: wEn.ctx).first), lang: "en")
        #expect(en.small == "FIXED · DUE TODAY · MONTHLY ON THE 24TH · ASK ME")
        #expect(en.text.text == "Electricity Last time £62. How much this time? Just saying \"Electricity 62\" works too; nothing this month? Skip it.")
        #expect(en.button == "Print it")

        let many = BillCopy.dueManyText(names: ["Octopus Energy 电费", "Thames Water 水费"], lang: "zh-Hans")
        #expect(many.small == "FIXED · 2 条到日子了 · 先问我")
        #expect(many.text.text == "Octopus Energy 电费、Thames Water 水费 到日子了，一张一张打；这月没有的就跳过。")
    }

    // MARK: - 50 打这张

    @Test @MainActor func dueSheetFixture() throws {
        let w = try U9World(due: true)
        defer { w.tearDown() }
        let bill = try w.bill(IDs.billElectricity)
        let zh = DueBillModel.load(bill, context: w.ctx, lang: "zh-Hans")
        #expect(zh.title == "电费")   // 备注空，标题只有名字
        #expect(zh.sub == "每月 24 号 · 先问我 · 房子铺 · 上回 £62.00")
        #expect(zh.box == "£ GBP · 这回")
        #expect(zh.chips.map(\.label) == ["£62 · 上回", "£58 · 6 月", "£71 · 5 月", "平均 £64"])   // 夹具 7 / 6 / 5 月的电费
        #expect(zh.prefill == 62)
        #expect(zh.lines.map(\.k) == ["小票", "电力", "下一张"])
        #expect(zh.lines.map(\.v) == ["记在今天 · 房子铺 · 标「固定」· +1 章", "不算（固定账单）", "12.24 再问 · 想改成自动去固定账单"])
        #expect(BillCopy.skipButton("zh-Hans") == "这月没有 · 跳过")
        #expect(BillCopy.printButton("£68.40", lang: "zh-Hans") == "就 £68.40 · 打小票")
        #expect(zh.chips.selected(for: 62, currency: "GBP")?.id == "last")
        #expect(zh.chips.selected(for: 68.4, currency: "GBP") == nil)

        let en = DueBillModel.load(bill, context: w.ctx, lang: "en")
        #expect(en.sub == "Monthly on the 24th · ask me · Home shop · last time £62.00")
        #expect(en.box == "£ GBP · THIS TIME")
        #expect(en.chips.map(\.label) == ["£62 · last time", "£58 · Jun", "£71 · May", "avg £64"])
        #expect(en.lines.map(\.k) == ["Receipts", "Power", "Next"])
        #expect(en.lines.map(\.v) == ["dated today · Home shop · marked FIXED · +1 stamp", "not counted (fixed bill)",
                                      "asks again 12.24 · switch to auto under Fixed bills"])
        #expect(BillCopy.printButton("£68.40", lang: "en") == "£68.40 · print")
        #expect(BillCopy.skipButton("en") == "None this month · skip")
    }

    @Test @MainActor func dueSheetChipsFromHistory() throws {
        let w = try U9World()
        defer { w.tearDown() }
        let bill = try w.bill(IDs.billElectricity)
        // 9.24 打了 71、10.24 打了 58、11.20 打了 62（直接调引擎钉日子），再让它今天到日子。
        try BillsEngine.post(bill, amount: 71, context: w.ctx, now: MockupFixture.date(2026, 9, 24, 9, 0))
        try BillsEngine.post(bill, amount: 58, context: w.ctx, now: MockupFixture.date(2026, 10, 24, 9, 0))
        try BillsEngine.post(bill, amount: 62, context: w.ctx, now: MockupFixture.date(2026, 11, 20, 9, 0))
        try MockupFixture.makeBillDue(context: w.ctx)
        let zh = DueBillModel.load(bill, context: w.ctx, lang: "zh-Hans")
        #expect(zh.chips.map(\.label) == ["£62 · 上回", "£58 · 10 月", "£71 · 9 月", "平均 £64"])
        #expect(zh.chips.map(\.value) == [62, 58, 71, 64])
        #expect(zh.prefill == 62)
        let en = DueBillModel.load(bill, context: w.ctx, lang: "en")
        #expect(en.chips.map(\.label) == ["£62 · last time", "£58 · Oct", "£71 · Sep", "avg £64"])
        // 28 AMOUNT 弹层的快捷数：现在的 + 打过的别的数（按月）。
        let netflix = BillsModel.amountChips(try w.bill(IDs.billNetflix), context: w.ctx, lang: "zh-Hans")
        #expect(netflix.map(\.label) == ["£15.99 · 现在", "£28 · 10 月", "£17.01 · 9 月"])
    }

    // MARK: - 写入：打这张 / 跳过 / 一张接一张

    @Test @MainActor func postDatesTodayAndAdvances() throws {
        let w = try U9World(due: true)
        defer { w.tearDown() }
        let receiptID = try #require(try BillActions.post(IDs.billElectricity, amount: 68.4, context: w.ctx))
        let tx = try #require(w.tx(receiptID))
        #expect(tx.amount == 68.4)
        #expect(tx.date == MockupFixture.now)
        #expect(tx.source == "bill")
        #expect(tx.merchant == "电费")
        #expect(tx.category == "Home")
        let bill = try w.bill(IDs.billElectricity)
        #expect(BillFormat.dot(bill.nextDueDate) == "12.24")
        #expect(BillsEngine.dueNotes(context: w.ctx).isEmpty)
        #expect(StampEngine.awards(sourceID: receiptID, context: w.ctx).filter { $0.revokedAt == nil }.count == 1)
        #expect(BillActions.nextDue(after: IDs.billElectricity, context: w.ctx) == nil)
        #expect(throws: BillActions.Failure.invalid) { try BillActions.post(IDs.billElectricity, amount: 0, context: w.ctx) }
    }

    @Test @MainActor func skipAndChainToNextDue() throws {
        let w = try U9World(due: true)
        defer { w.tearDown() }
        // 再来一条先问我、今天也到日子的水费 ⇒ 两条同一天到。
        let added = try BillsEngine.add(name: "Thames Water", amount: 30, day: 24, shop: "Home", askFirst: true, context: w.ctx)
        let water = try w.bill(try #require(added.entityIDs.first))
        water.nextDueDate = MockupFixture.date(2026, 11, 24, 9, 30)
        try w.ctx.save()
        #expect(BillsEngine.dueNotes(context: w.ctx).count == 2)
        let both = try #require(BillCopy.dueNotesText(BillsEngine.dueNotes(context: w.ctx), lang: "zh-Hans"))
        #expect(both.small == "FIXED · 2 条到日子了 · 先问我")
        #expect(BillActions.nextDue(after: IDs.billElectricity, context: w.ctx) == water.id)

        try BillActions.skip(IDs.billElectricity, context: w.ctx)
        let power = try w.bill(IDs.billElectricity)
        #expect(power.skippedPeriodKey == "2026-11")
        #expect(BillFormat.dot(power.nextDueDate) == "12.24")
        #expect(BillActions.nextDue(after: IDs.billElectricity, context: w.ctx) == water.id)
        #expect(BillsEngine.dueNotes(context: w.ctx).map(\.bill.id) == [water.id])
    }

    // MARK: - 写入：加一条

    @Test @MainActor func addFromDraft() throws {
        let w = try U9World()
        defer { w.tearDown() }
        var d = BillDraft()
        #expect(throws: BillActions.Failure.invalid) { try BillActions.add(d, context: w.ctx) }
        d.name = "  健身  "
        d.amount = 40
        d.day = 28
        d.shopName = "Home"
        d.auto = false
        let id = try BillActions.add(d, context: w.ctx)
        let gym = try w.bill(id)
        #expect(gym.merchant == "健身")
        #expect(gym.amount == 40)
        #expect(gym.anchorDay == 28)
        #expect(gym.askFirst)
        #expect(gym.categoryName == "Home")
        #expect(gym.currency == "GBP")
        // 第一张 = 从明天起第一个 28 号（11.28），今天不打。
        #expect(BillFormat.dot(gym.nextDueDate) == "11.28")
        let m = w.page("zh-Hans")
        #expect(m.groups.first?.rows.first?.n == "健身")
        #expect(m.capL == "下一张 11.28 · 健身 £40 · 先问我")
        #expect(m.big == "£1,318")
        #expect(m.tag == "出 4 条 · 进 1 条 · 停 1 条")
    }

    @Test @MainActor func otherCurrencyGetsItsOwnReceipt() throws {
        let w = try U9World()
        defer { w.tearDown() }
        try BillsEngine.add(name: "ジム", amount: 8000, currency: "JPY", day: 10, shop: "Other", context: w.ctx)
        let m = w.page("zh-Hans")
        #expect(m.groups.map(\.currency) == ["GBP", "JPY"])
        #expect(m.groups.last?.head == "BILLS · 每月 · JPY")
        #expect(m.groups.last?.total == "¥8,000")
        #expect(m.groups.last?.rows.first?.amount == "8,000")
        #expect(m.big == "£1,278")                         // 不跨币种求和
    }

    // MARK: - 写入：28 每一格（同一个值不写）+ 撤销

    @Test @MainActor func editsWriteOnceAndUndo() throws {
        let w = try U9World()
        defer { w.tearDown() }
        let id = IDs.billRent
        let bill = try w.bill(id)
        #expect(try BillActions.rename(id, to: "  房租  ", context: w.ctx) == nil)
        let renamed = try #require(try BillActions.rename(id, to: "公寓房租", context: w.ctx))
        #expect(renamed.changeKind == .editBill)
        #expect(bill.merchant == "公寓房租")
        // R3：改名不让 28「打过 N 张」归零（夹具那 4 张房租小票没有 billID，改名前按旧名字认领下来）；38「N 张留着」同口径。
        let afterRename = BillForm.load(bill, context: w.ctx, lang: "zh-Hans")
        #expect(afterRename.printed == 4)
        #expect(afterRename.bubble.text == "从 08.06 起打过 \u{2060}4 张，都在房子铺里。改了日期下个月生效；停掉只是不再自动打，已打的小票一张不动。")
        #expect(DeleteBillModel.load(bill, context: w.ctx, lang: "zh-Hans").lines.first?.v == "4 张留着，房子铺里照样有")
        #expect(throws: BillActions.Failure.invalid) { try BillActions.rename(id, to: " ", context: w.ctx) }

        #expect(try BillActions.setAmount(id, 1200, context: w.ctx) == nil)
        _ = try #require(try BillActions.setAmount(id, 1250.5, context: w.ctx))
        #expect(bill.amount == 1250.5)

        #expect(try BillActions.setNote(id, "房东 · 自动缴", context: w.ctx) == nil)
        _ = try #require(try BillActions.setNote(id, "", context: w.ctx))
        #expect(bill.note == nil)

        #expect(try BillActions.setAuto(id, true, context: w.ctx) == nil)
        let autoOff = try #require(try BillActions.setAuto(id, false, context: w.ctx))
        #expect(bill.askFirst)

        #expect(try BillActions.setCountsInPower(id, false, context: w.ctx) == nil)
        let powerOn = try #require(try BillActions.setCountsInPower(id, true, context: w.ctx))
        #expect(bill.countsInPower)
        // 固定进账：不算电力、没有店，这两格不改。
        #expect(try BillActions.setCountsInPower(IDs.incomeSalaryTemplate, true, context: w.ctx) == nil)

        // 撤销「到日子自动打」那一条：回到自动。W4（审查清单 A5）：之后又改过同一条账单（「算进电力」）⇒ 先撤后面那条 ——
        // 撤销是拿整条账单的旧样子写回去的，改前这里会把之后开的「算进电力」也悄悄关回去（原来只看了 askFirst 这一格）。
        #expect(HistoryEngine.canUndo(autoOff, context: w.ctx) == false)
        try HistoryEngine.undo(powerOn, context: w.ctx)
        #expect(try w.bill(id).countsInPower == false)
        try HistoryEngine.undo(autoOff, context: w.ctx)
        #expect(try w.bill(id).askFirst == false)
    }

    @Test @MainActor func moveShopFromPick() throws {
        let w = try U9World()
        defer { w.tearDown() }
        let home = try #require(ShopsEngine.allShops(context: w.ctx).first { $0.systemKey == "home" })
        _ = try #require(try BillActions.setShop(IDs.billNetflix, shopID: home.id, context: w.ctx))
        #expect(try w.bill(IDs.billNetflix).categoryName == "Home")
        #expect(try BillActions.setShop(IDs.billNetflix, shopID: home.id, context: w.ctx) == nil)
        #expect(try BillActions.setShop(IDs.incomeSalaryTemplate, shopID: home.id, context: w.ctx) == nil)
    }

    // MARK: - 写入：停 / 再开 / 删 + 撤销

    @Test @MainActor func stopResumeDeleteAndUndo() throws {
        let w = try U9World()
        defer { w.tearDown() }
        let id = IDs.billRent
        _ = try #require(try BillActions.stop(id, context: w.ctx))
        #expect(try BillActions.stop(id, context: w.ctx) == nil)
        let m = w.page("zh-Hans")
        #expect(m.stopped.map(\.n) == ["Spotify", "房租"])
        #expect(m.stopped.last?.s == "房子铺 · 11.24 停的 · 之前打过 4 张")       // 停的那天来自「停掉」那条回执
        #expect(m.capL == "下一张 12.06 · Netflix £16 · 自动")
        #expect(m.big == "£78")
        #expect(BillForm.load(try w.bill(id), context: w.ctx, lang: "zh-Hans").day == "每月 6 号 · 停着")

        _ = try #require(try BillActions.resume(id, context: w.ctx))
        #expect(try w.bill(id).isActive)
        #expect(BillFormat.dot(try w.bill(id).nextDueDate) == "12.06")

        let rentReceipts = { w.transactions.filter { $0.merchant == "房租" && $0.source == "bill" }.count }
        let deleted = try BillActions.delete(id, context: w.ctx)
        #expect(BillsEngine.bill(id: id, context: w.ctx) == nil)
        #expect(rentReceipts() == 4)                                              // 删的是日程，小票一张不动
        try HistoryEngine.undo(deleted, context: w.ctx)
        #expect(BillsEngine.bill(id: id, context: w.ctx) != nil)
        #expect(throws: BillActions.Failure.gone) { try BillActions.stop(UUID(), context: w.ctx) }
    }
}
