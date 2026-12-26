//
//  R6ABillIncomeTests.swift
//  financeTests · v7 第六轮 R6A —— 固定账单 28「加一条」的进账档（稿图 192–196）
//
//  钉的：两档草稿各记各的 · 进账档整页的字（中英逐字，含每个加粗段第一次出现的位置）· 掌柜那一句（没填齐 / 撞上各一句，填齐了按四样事实「拼」，八种搭配）·
//  DAY 一格写明第一张哪天 · 「撞上」的判据与掌柜那头同一个（三处同 id）· 「加上」只设日程、不记账（小票数不变）、回执 / 撤销 ·
//  撞上那一行点进去时返回钮写「加一条」· 稿图屏登记（含自检屏 28-bill-income）· 英文标题 Add one · 格子的字号（新建页中 15 / 英 14，改一条中英 15）。
//  夹具「现在」= 2026-11-24 09:41（`U9World`），主币种 GBP；夹具里有一条在跑的「工资 · 公司 / Work · 20 号 · 自动」，金库「日本机票」设了自动存 £300。
//

import Testing
import Foundation
import SwiftData
@testable import finance

private typealias IDs = MockupFixture.IDs

@Suite(.v7Serial) @MainActor
struct R6ABillIncomeTests {

    // MARK: - 小帮手

    private func draft(_ source: IncomeSource, day: Int?, amount: Double? = nil, auto: Bool = true,
                       from: String = "", note: String = "") -> IncomeDraft {
        IncomeDraft(source: source, from: from, amount: amount, day: day, note: note, auto: auto)
    }

    private func form(_ d: IncomeDraft, _ w: U9World, lang: String = "zh-Hans") -> BillIncomeForm {
        BillIncomeForm.load(d, context: w.ctx, now: MockupFixture.now, lang: lang)
    }

    /// 把掌柜那一句里加粗的段用 [] 框出来：核「每个加粗段第一次出现的位置就是要加粗的那一处」。
    private func marked(_ part: STStripPart) -> String {
        STRich.runs(part.text, bold: part.bold).map { $0.bold ? "[" + $0.text + "]" : $0.text }.joined()
    }

    // MARK: - 192 / 193：空草稿

    @Test("空草稿（193）：店招换钱庄、四格是占位、「加上」灰、掌柜说只设日程（中）")
    func emptyDraftChinese() throws {
        let w = try U9World()
        defer { w.tearDown() }
        let f = form(IncomeDraft(), w)
        #expect(f.title == "加一条")
        #expect(f.signIcon == "swap")
        #expect(f.signName == "钱庄")
        #expect(f.signSmall == "IN · 加一条")
        #expect(f.source == .salary)
        #expect(f.from == nil)
        #expect(f.amount == nil)
        #expect(f.day == nil)
        #expect(f.note == nil)
        #expect(f.auto)
        #expect(f.duplicate == nil)
        #expect(f.canAdd == false)
        #expect(f.say == .empty)
        #expect(f.bubble.text == "这里只设日程，现在不记账，第一张到日子才进。今天这一笔也要记，去钱庄「记一笔进账」，把「每月重复」打开。")
        #expect(f.bubble.bold == ["现在不记账"])
        #expect(marked(f.bubble) == "这里只设日程，[现在不记账]，第一张到日子才进。今天这一笔也要记，去钱庄「记一笔进账」，把「每月重复」打开。")
    }

    @Test("空草稿（193）：英文")
    func emptyDraftEnglish() throws {
        let w = try U9World(lang: "en")
        defer { w.tearDown() }
        let f = form(IncomeDraft(), w, lang: "en")
        #expect(f.title == "Add one")
        #expect(f.signName == "Bank")
        #expect(f.signSmall == "IN · NEW")
        #expect(f.signIcon == "swap")
        #expect(f.canAdd == false)
        #expect(f.bubble.text == "This only sets the schedule; nothing is logged now. The first one comes in on its day. To log today's too, use Log income in the Bank and turn on Repeat monthly.")
        #expect(marked(f.bubble) == "This only sets the schedule; [nothing is logged now]. The first one comes in on its day. To log today's too, use Log income in the Bank and turn on Repeat monthly.")
    }

    @Test("英文标题是 Add one，两档开关与几个固定字（中英）")
    func fixedCopy() {
        #expect(BillCopy.newTitle("en") == "Add one")
        #expect(BillCopy.newTitle("zh-Hans") == "加一条")
        #expect(BillCopy.modeBill("zh-Hans") == "账单 · 每月付的")
        #expect(BillCopy.modeIncome("zh-Hans") == "进账 · 每月进的")
        #expect(BillCopy.modeBill("en") == "BILL · OUT EACH MONTH")
        #expect(BillCopy.modeIncome("en") == "INCOME · IN EACH MONTH")
        #expect(BillCopy.incomeFromLabel("zh-Hans") == "来源")
        #expect(BillCopy.incomeFromLabel("en") == "From")
        #expect(BillCopy.incomeFromPlaceholder("zh-Hans") == "谁给的（可不写）")
        #expect(BillCopy.incomeFromPlaceholder("en") == "Who it's from (optional)")
        #expect(BillCopy.incomeAutoLabel("zh-Hans") == "到日子自动进")
        #expect(BillCopy.incomeAutoLabel("en") == "Auto-log on the day")
        #expect(BillCopy.incomeAutoSmall("zh-Hans") == "关掉就变成到日子先问我一句，确认了再进")
        #expect(BillCopy.incomeAutoSmall("en") == "Off = the Keeper asks on the day and logs it once you confirm")
        #expect(BillCopy.fromSheetTitle("zh-Hans") == "谁给的")
        #expect(BillCopy.fromSheetSub("zh-Hans") == "进账那一行上写这个名字")
        #expect(BillCopy.fromSheetTitle("en") == "Who it's from")
        #expect(BillCopy.fromSheetSub("en") == "The income row shows this name")
        #expect(BillCopy.incomeAmountSheetSub("zh-Hans") == "先问我的进账，到日子还能改这一回的数")
        #expect(BillCopy.incomeAmountSheetSub("en") == "Ask-me income can still change on the day")
        #expect(BillCopy.incomeDaySheetSub("zh-Hans") == "第一张从下一个那天起进 · 今天不进")
        #expect(BillCopy.incomeDaySheetSub("en") == "The first one comes in on the next such day, not today")
        #expect(BillCopy.amountSheetTitle(name: nil, lang: "zh-Hans") == "每月金额")
    }

    // MARK: - 掌柜那一句：取法与先后（纯函数）

    @Test("pick：撞上压过一切、没齐 = empty、齐了 = compose 带对的四样（第一张 / 开关 / 自动存 / 过没过）")
    func sayPick() {
        func pick(dup: Bool = false, complete: Bool = true, first: String? = "11.28", auto: Bool = true,
                  saves: [String] = [], passed: Bool = false) -> BillIncomeSay {
            BillIncomeSay.pick(duplicate: dup, complete: complete, first: first, auto: auto, saves: saves, passed: passed)
        }
        // 撞上：不论齐没齐、过没过、开关、自动存，都是 .duplicate
        #expect(pick(dup: true, complete: false, first: "12.20") == .duplicate)
        #expect(pick(dup: true, auto: false, saves: ["£300 → A"], passed: true) == .duplicate)
        // 没齐（含「几号选了、金额没填」「几号还没选」）
        #expect(pick(complete: false) == .empty)
        #expect(pick(complete: false, auto: false, saves: ["£300 → A"], passed: true) == .empty)
        #expect(pick(complete: true, first: nil) == .empty)
        // 齐了：拼，四样事实原样带上
        #expect(pick() == .compose(first: "11.28", auto: true, saves: [], passed: false))
        #expect(pick(auto: false, passed: true) == .compose(first: "11.28", auto: false, saves: [], passed: true))
        #expect(pick(saves: ["£300 → A", "£50 → B"]) == .compose(first: "11.28", auto: true, saves: ["£300 → A", "£50 → B"], passed: false))
    }

    @Test("「这个月那天已经过了」：第一张的年月 ≠ 现在的年月（今天正好是那天也算）")
    func monthPassedRule() {
        let now = MockupFixture.now                                                     // 11.24 09:41
        #expect(BillsModel.monthPassed(first: BankKit.firstDue(day: 28, after: now), now: now) == false)   // 11.28
        #expect(BillsModel.monthPassed(first: BankKit.firstDue(day: 25, after: now), now: now) == false)   // 11.25
        #expect(BillsModel.monthPassed(first: BankKit.firstDue(day: 24, after: now), now: now))            // 今天 ⇒ 12.24
        #expect(BillsModel.monthPassed(first: BankKit.firstDue(day: 1, after: now), now: now))             // 12.01
        // 跨年：12 月下旬加「1 号」⇒ 第一张是明年 1 月
        let late = MockupFixture.date(2026, 12, 28, 9, 0)
        #expect(BillsModel.monthPassed(first: BankKit.firstDue(day: 1, after: late), now: late))
    }

    // MARK: - 八种搭配（夹具：11.24，GBP，工资模板 20 号，日本机票自动存 £300）

    /// 一种搭配：来源 · 几号 · 开关，和期望的整句（[] 框出加粗段；中文句与句之间没有空格、英文一个空格）。
    private struct Mix {
        var name: String
        var source: IncomeSource
        var day: Int
        var auto: Bool
        var first: String
        var saves: Bool
        var passed: Bool
        var zh: String
        var en: String
    }

    private static let mixes: [Mix] = [
        // 1 只有 ①③
        Mix(name: "只有①③", source: .transfer, day: 28, auto: true, first: "11.28", saves: false, passed: false,
            zh: "加上之后，第一张 [11.28] 自动进钱庄，不算花掉、不进电力。[现在不记账。]",
            en: "Once added, the first one auto-logs on [11.28] into the Bank; not spending, not power. [Nothing is logged now.]"),
        // 2 多 ②（196 第二种；工资 25 号不撞 20 号那条）
        Mix(name: "多②", source: .salary, day: 25, auto: true, first: "11.25", saves: true, passed: false,
            zh: "加上之后，第一张 [11.25] 自动进钱庄，不算花掉、不进电力。工资一到，照金库设的自动存 [£300 → 日本机票]。[现在不记账。]",
            en: "Once added, the first one auto-logs on [11.25] into the Bank; not spending, not power. On payday the Vault auto-saves [£300 → Japan flights]. [Nothing is logged now.]"),
        // 3 先问我（196 第三种）
        Mix(name: "先问我", source: .transfer, day: 28, auto: false, first: "11.28", saves: false, passed: false,
            zh: "加上之后，[11.28] 那天我贴一张纸条问你，填了这一回的数再进。[现在不记账。]",
            en: "Once added, on [11.28] I'll ask with a note; it logs once you fill in the amount. [Nothing is logged now.]"),
        // 4 多 ④（= 194）
        Mix(name: "多④", source: .transfer, day: 1, auto: true, first: "12.01", saves: false, passed: true,
            zh: "加上之后，第一张 [12.01] 自动进钱庄，不算花掉、不进电力。[现在不记账。]这个月那一笔要记，去钱庄「记一笔进账」。",
            en: "Once added, the first one auto-logs on [12.01] into the Bank; not spending, not power. [Nothing is logged now.] To log this month's, use Log income in the Bank."),
        // 5 ②④
        Mix(name: "②④", source: .salary, day: 15, auto: true, first: "12.15", saves: true, passed: true,
            zh: "加上之后，第一张 [12.15] 自动进钱庄，不算花掉、不进电力。工资一到，照金库设的自动存 [£300 → 日本机票]。[现在不记账。]这个月那一笔要记，去钱庄「记一笔进账」。",
            en: "Once added, the first one auto-logs on [12.15] into the Bank; not spending, not power. On payday the Vault auto-saves [£300 → Japan flights]. [Nothing is logged now.] To log this month's, use Log income in the Bank."),
        // 6 先问我 + ④
        Mix(name: "先问我+④", source: .transfer, day: 3, auto: false, first: "12.03", saves: false, passed: true,
            zh: "加上之后，[12.03] 那天我贴一张纸条问你，填了这一回的数再进。[现在不记账。]这个月那一笔要记，去钱庄「记一笔进账」。",
            en: "Once added, on [12.03] I'll ask with a note; it logs once you fill in the amount. [Nothing is logged now.] To log this month's, use Log income in the Bank."),
        // 7 先问我 + ②
        Mix(name: "先问我+②", source: .salary, day: 25, auto: false, first: "11.25", saves: true, passed: false,
            zh: "加上之后，[11.25] 那天我贴一张纸条问你，填了这一回的数再进。工资一到，照金库设的自动存 [£300 → 日本机票]。[现在不记账。]",
            en: "Once added, on [11.25] I'll ask with a note; it logs once you fill in the amount. On payday the Vault auto-saves [£300 → Japan flights]. [Nothing is logged now.]"),
        // 8 三样都有
        Mix(name: "三样都有", source: .salary, day: 15, auto: false, first: "12.15", saves: true, passed: true,
            zh: "加上之后，[12.15] 那天我贴一张纸条问你，填了这一回的数再进。工资一到，照金库设的自动存 [£300 → 日本机票]。[现在不记账。]这个月那一笔要记，去钱庄「记一笔进账」。",
            en: "Once added, on [12.15] I'll ask with a note; it logs once you fill in the amount. On payday the Vault auto-saves [£300 → Japan flights]. [Nothing is logged now.] To log this month's, use Log income in the Bank."),
    ]

    private func plain(_ marked: String) -> String {
        marked.replacingOccurrences(of: "[", with: "").replacingOccurrences(of: "]", with: "")
    }

    private func checkMix(_ m: Mix, lang: String, in w: U9World) {
        let f = form(draft(m.source, day: m.day, amount: 200, auto: m.auto), w, lang: lang)
        let want = lang == "en" ? m.en : m.zh
        let japan = lang == "en" ? "£300 → Japan flights" : "£300 → 日本机票"
        // 整句逐字（text）+ 加粗段第一次出现的位置（marked）
        if f.bubble.text != plain(want) { Issue.record("\(m.name) \(lang) 句子不对：\(f.bubble.text)") }
        if marked(f.bubble) != want { Issue.record("\(m.name) \(lang) 加粗不对：\(marked(f.bubble))") }
        // 带的四样事实
        let say = BillIncomeSay.compose(first: m.first, auto: m.auto, saves: m.saves ? [japan] : [], passed: m.passed)
        if f.say != say { Issue.record("\(m.name) \(lang) 事实不对：\(f.say)") }
        #expect(f.canAdd)
        #expect(f.duplicate == nil)
    }

    @Test("八种搭配（中）：整句逐字 + 加粗位置 + 带的四样事实")
    func eightMixesChinese() throws {
        let w = try U9World()
        defer { w.tearDown() }
        for m in Self.mixes { checkMix(m, lang: "zh-Hans", in: w) }
    }

    @Test("八种搭配（英）：整句逐字 + 加粗位置 + 带的四样事实")
    func eightMixesEnglish() throws {
        let w = try U9World(lang: "en")
        defer { w.tearDown() }
        for m in Self.mixes { checkMix(m, lang: "en", in: w) }
    }

    @Test("今天正好是那天（24 号）算过了：第一张 12.24，带 ④")
    func todayCountsAsPassed() throws {
        let w = try U9World()
        defer { w.tearDown() }
        let f = form(draft(.transfer, day: 24, amount: 200), w)
        #expect(f.say == .compose(first: "12.24", auto: true, saves: [], passed: true))
        #expect(marked(f.bubble) == "加上之后，第一张 [12.24] 自动进钱庄，不算花掉、不进电力。[现在不记账。]这个月那一笔要记，去钱庄「记一笔进账」。")
    }

    @Test("工资没设自动存 = 只有 ①③（过了再加 ④），开关开着关着一样；金额没填齐就还是 193 那句")
    func salaryWithoutAutoSave() throws {
        let w = try U9World()
        defer { w.tearDown() }
        try #require(VaultEngine.goal(id: IDs.goalJapan, context: w.ctx)).autoSaveAmount = nil
        try w.ctx.save()
        let open = form(draft(.salary, day: 25, amount: 3200), w)
        #expect(open.say == .compose(first: "11.25", auto: true, saves: [], passed: false))
        #expect(marked(open.bubble) == "加上之后，第一张 [11.25] 自动进钱庄，不算花掉、不进电力。[现在不记账。]")
        let past = form(draft(.salary, day: 15, amount: 3200), w)
        #expect(marked(past.bubble) == "加上之后，第一张 [12.15] 自动进钱庄，不算花掉、不进电力。[现在不记账。]这个月那一笔要记，去钱庄「记一笔进账」。")
        let ask = form(draft(.salary, day: 25, amount: 3200, auto: false), w)
        #expect(marked(ask.bubble) == "加上之后，[11.25] 那天我贴一张纸条问你，填了这一回的数再进。[现在不记账。]")
        // 没填金额：不齐，还是只设日程那一句
        #expect(form(draft(.salary, day: 25), w).say == .empty)
    }

    @Test("几个目标时每一项各自加粗，分隔符不加粗：中文「、」连、英文「, 」连")
    func severalSaves() {
        let zh = BillCopy.incomeBubble(.compose(first: "11.25", auto: true, saves: ["£300 → 日本机票", "£100 → 应急"], passed: false), lang: "zh-Hans")
        #expect(zh.bold == ["11.25", "£300 → 日本机票", "£100 → 应急", "现在不记账。"])
        #expect(marked(zh) == "加上之后，第一张 [11.25] 自动进钱庄，不算花掉、不进电力。工资一到，照金库设的自动存 [£300 → 日本机票]、[£100 → 应急]。[现在不记账。]")
        let en = BillCopy.incomeBubble(.compose(first: "11.25", auto: true, saves: ["£300 → Japan flights", "£100 → Rainy day"], passed: false), lang: "en")
        #expect(marked(en) == "Once added, the first one auto-logs on [11.25] into the Bank; not spending, not power. On payday the Vault auto-saves [£300 → Japan flights], [£100 → Rainy day]. [Nothing is logged now.]")
    }

    // MARK: - DAY 与其余几格的值

    @Test("DAY 的值写明第一张哪天；金额带 +，备注走 normalizedNote，FROM 去首尾空白")
    func fieldValues() throws {
        let w = try U9World()
        defer { w.tearDown() }
        let one = form(draft(.transfer, day: 1, amount: 200, from: "  妈妈 ", note: " 生活费 "), w)
        #expect(one.day == "每月 1 号 · 第一张 12.01")
        #expect(one.amount == "+£200.00")
        #expect(one.from == "妈妈")
        #expect(one.note == "生活费")
        #expect(form(draft(.transfer, day: 28), w).day == "每月 28 号 · 第一张 11.28")
        #expect(form(draft(.transfer, day: 24), w).day == "每月 24 号 · 第一张 12.24")
        #expect(form(draft(.transfer, day: nil, amount: 200), w).day == nil)
        // 只有几号、金额还没填：DAY 照写，「加上」灰，掌柜那一句还是「只设日程」
        let dayOnly = form(draft(.transfer, day: 1), w)
        #expect(dayOnly.canAdd == false)
        #expect(dayOnly.say == .empty)

        let en = try U9World(lang: "en")
        defer { en.tearDown() }
        let f = form(draft(.transfer, day: 1, amount: 200, from: "Mum", note: "allowance"), en, lang: "en")
        #expect(f.day == "1st monthly · first 12.01")
        #expect(f.amount == "+£200.00")
        #expect(f.from == "Mum")
        #expect(f.note == "allowance")
    }

    // MARK: - 195：撞上

    @Test("撞上（195）：工资 · 20 号（没填金额也判），label / small 逐字，齐了也不能加（中）")
    func duplicateChinese() throws {
        let w = try U9World()
        defer { w.tearDown() }
        let empty = form(draft(.salary, day: 20), w)
        let dup = try #require(empty.duplicate)
        #expect(dup.id == IDs.incomeSalaryTemplate)
        #expect(dup.label == "工资 · 公司 · 每月 20 号")
        #expect(dup.small == "自动进 · 下一张 12.20 · 点这儿去改这一条")
        #expect(empty.say == .duplicate)
        #expect(empty.canAdd == false)
        #expect(empty.bubble.text == "已经有一条一样的在跑了：同一个来源、同一天只留一条。要改金额、日子，去改下面那一条。")
        #expect(empty.bubble.bold == [])
        // 194 稿图那样齐了（金额 3200、FROM 公司）：照样撞、照样灰
        let full = form(draft(.salary, day: 20, amount: 3200, from: "公司"), w)
        #expect(full.duplicate?.id == IDs.incomeSalaryTemplate)
        #expect(full.canAdd == false)
        #expect(full.day == "每月 20 号 · 第一张 12.20")
        #expect(full.amount == "+£3,200.00")
        // 不撞：工资 · 21 号；转账 · 20 号
        #expect(form(draft(.salary, day: 21, amount: 3200), w).duplicate == nil)
        #expect(form(draft(.salary, day: 21, amount: 3200), w).canAdd)
        #expect(form(draft(.transfer, day: 20, amount: 200), w).duplicate == nil)
        // 先问我的那一条小字写「先问我」
        try BillActions.setAuto(IDs.incomeSalaryTemplate, false, context: w.ctx)
        #expect(form(draft(.salary, day: 20), w).duplicate?.small == "先问我 · 下一张 12.20 · 点这儿去改这一条")
        // 停掉的不拦
        try BillActions.stop(IDs.incomeSalaryTemplate, context: w.ctx)
        let stopped = form(draft(.salary, day: 20, amount: 3200), w)
        #expect(stopped.duplicate == nil)
        #expect(stopped.canAdd)
    }

    @Test("撞上（195）：英文")
    func duplicateEnglish() throws {
        let w = try U9World(lang: "en")
        defer { w.tearDown() }
        let f = form(draft(.salary, day: 20), w, lang: "en")
        let dup = try #require(f.duplicate)
        #expect(dup.label == "Salary · Work · 20th monthly")
        #expect(dup.small == "auto-log · next 12.20 · tap to edit this one")
        #expect(f.bubble.text == "One like this is already running: same source, same day, only one is kept. To change the amount or day, edit the one below.")
    }

    @Test("撞上那一行：谁给的是空的、或和来源名一样就不印那一段")
    func duplicateLabelOmitsSameName() {
        #expect(BillCopy.incomeDupLabel(source: "工资", from: "公司", day: 20, lang: "zh-Hans") == "工资 · 公司 · 每月 20 号")
        #expect(BillCopy.incomeDupLabel(source: "工资", from: "工资", day: 20, lang: "zh-Hans") == "工资 · 每月 20 号")
        #expect(BillCopy.incomeDupLabel(source: "转账", from: "  ", day: 3, lang: "zh-Hans") == "转账 · 每月 3 号")
        #expect(BillCopy.incomeDupLabel(source: "Transfer", from: "Mum", day: 3, lang: "en") == "Transfer · Mum · 3rd monthly")
        #expect(BillCopy.incomeDupLabel(source: "Transfer", from: "Transfer", day: 22, lang: "en") == "Transfer · 22nd monthly")
    }

    @Test("两边同一个判据：掌柜的 duplicate、引擎的 runningFixedIncome、页面的 duplicate 三者同 id")
    func oneCriterionEverywhere() throws {
        let w = try U9World()
        defer { w.tearDown() }
        // 再备几条：一条在跑的转账 · 1 号、一条停着的利息 · 15 号
        _ = try BillsEngine.add(name: "妈妈", amount: 200, day: 1, shop: nil, income: .transfer, context: w.ctx)
        let interest = try BillsEngine.add(name: "银行", amount: 5, day: 15, shop: nil, income: .interest, context: w.ctx)
        try BillActions.stop(try #require(interest.entityIDs.first), context: w.ctx)
        var hits = 0
        for source in IncomeSource.allCases {
            for day in [1, 15, 20, 21, 31] {
                let keeper = AssistantFixedIncome.duplicate(source: source, day: day, context: w.ctx)?.id
                let engine = IncomeEngine.runningFixedIncome(source: source, day: day, context: w.ctx)?.id
                let page = form(draft(source, day: day, amount: 100), w).duplicate?.id
                #expect(keeper == engine)
                #expect(engine == page)
                if engine != nil { hits += 1 }
            }
        }
        #expect(hits == 2)    // 工资 · 20 号、转账 · 1 号；停着的利息 · 15 号不拦
    }

    // MARK: - 写入：加上

    @Test("加上：只设日程，不写任何小票；模板、回执、撤销（中）")
    func addIncomeWritesTemplateOnly() throws {
        let w = try U9World()
        defer { w.tearDown() }
        let before = w.transactions.count
        let templatesBefore = BillsEngine.all(context: w.ctx).count
        let id = try BillActions.addIncome(draft(.transfer, day: 1, amount: 200, auto: true, from: "  妈妈 ", note: "生活费"),
                                           context: w.ctx, now: MockupFixture.now, lang: "zh-Hans")
        let t = try w.bill(id)
        #expect(BillsEngine.isIncome(t))
        #expect(t.categoryName == "transfer")
        #expect(t.amount == -200)
        #expect(t.anchorDay == 1)
        #expect(t.askFirst == false)
        #expect(t.merchant == "妈妈")
        #expect(t.note == "生活费")
        #expect(t.currency == "GBP")
        #expect(t.countsInPower == false)
        #expect(BillFormat.dot(t.nextDueDate) == "12.01")
        #expect(w.transactions.count == before)                                   // 现在不记账
        #expect(BillsEngine.all(context: w.ctx).count == templatesBefore + 1)
        // 27 的「固定进账」那一组多了一行
        let page = w.page("zh-Hans")
        #expect(page.income.map(\.tm).contains("1 号"))
        // 回执：addBill、「我」、标题照引擎现成的写法
        let records = (try? w.ctx.fetch(FetchDescriptor<ChangeRecord>())) ?? []
        let record = try #require(records.first { $0.entityIDs.contains(id) })
        #expect(record.changeKind == .addBill)
        #expect(record.changeActor == .me)
        // 标题是引擎现成的写法（金额带两位小数「+£200.00」）；稿图 196 画的是「+£200」，没改引擎的写法。
        #expect(record.titleZh == "加了固定进账 妈妈 +£200.00 · 1 号")
        #expect(record.titleEn == "Added fixed income 妈妈 +£200.00 · 1st")
        // 撤销：日程没了，小票还是那么多
        try HistoryEngine.undo(record, context: w.ctx)
        #expect(BillsEngine.bill(id: id, context: w.ctx) == nil)
        #expect(w.transactions.count == before)
        #expect(BillsEngine.all(context: w.ctx).count == templatesBefore)
    }

    @Test("加上：FROM 空着用来源名；关自动 = 先问我；没齐 invalid；撞上 duplicate 一个字节不写")
    func addIncomeEdgeCases() throws {
        let w = try U9World()
        defer { w.tearDown() }
        let blank = try w.bill(try BillActions.addIncome(draft(.transfer, day: 3, amount: 50, from: "  "), context: w.ctx,
                                                         now: MockupFixture.now, lang: "zh-Hans"))
        #expect(blank.merchant == "转账")
        let en = try w.bill(try BillActions.addIncome(draft(.interest, day: 4, amount: 5), context: w.ctx,
                                                      now: MockupFixture.now, lang: "en"))
        #expect(en.merchant == "Interest")
        let ask = try w.bill(try BillActions.addIncome(draft(.sale, day: 5, amount: 80, auto: false, from: "二手书"),
                                                       context: w.ctx, now: MockupFixture.now, lang: "zh-Hans"))
        #expect(ask.askFirst)
        #expect(ask.note == nil)
        #expect(ask.categoryName == "sale")

        let templates = BillsEngine.all(context: w.ctx).count
        let records = ((try? w.ctx.fetch(FetchDescriptor<ChangeRecord>())) ?? []).count
        #expect(throws: BillActions.Failure.invalid) { try BillActions.addIncome(draft(.transfer, day: 3), context: w.ctx) }
        #expect(throws: BillActions.Failure.invalid) { try BillActions.addIncome(draft(.transfer, day: nil, amount: 10), context: w.ctx) }
        #expect(throws: BillActions.Failure.invalid) { try BillActions.addIncome(draft(.transfer, day: 3, amount: 0), context: w.ctx) }
        #expect(throws: BillActions.Failure.duplicate) { try BillActions.addIncome(draft(.salary, day: 20, amount: 3200, from: "公司"), context: w.ctx) }
        #expect(BillsEngine.all(context: w.ctx).count == templates)
        #expect(((try? w.ctx.fetch(FetchDescriptor<ChangeRecord>())) ?? []).count == records)
        // 停掉那条之后同来源同一天可以加
        try BillActions.stop(IDs.incomeSalaryTemplate, context: w.ctx)
        _ = try BillActions.addIncome(draft(.salary, day: 20, amount: 3300, from: "新公司"), context: w.ctx)
        #expect(BillsEngine.all(context: w.ctx).count == templates + 1)
    }

    // MARK: - 两份草稿各记各的

    @Test("两份草稿各记各的：改了进账档、切回账单档再切回来，两边都还在")
    func draftsKeepEachOther() {
        var d = BillNewDrafts()
        #expect(d.mode == .bill)
        d.bill.name = "健身"
        d.bill.amount = 40
        d.mode = .income
        d.income.source = .transfer
        d.income.from = "妈妈"
        d.income.amount = 200
        d.income.day = 1
        d.income.auto = false
        // 切回账单档：账单草稿一格没动
        d.mode = .bill
        #expect(d.bill.name == "健身")
        #expect(d.bill.amount == 40)
        d.bill.day = 28
        // 再切到进账档：进账草稿还在
        d.mode = .income
        #expect(d.income.source == .transfer)
        #expect(d.income.from == "妈妈")
        #expect(d.income.amount == 200)
        #expect(d.income.day == 1)
        #expect(d.income.auto == false)
        #expect(d.bill.day == 28)
        // 默认值
        let fresh = IncomeDraft()
        #expect(fresh.source == .salary)
        #expect(fresh.auto)
        #expect(fresh.isComplete == false)
        #expect(fresh.currency == StreetSettings.homeCurrency)
        #expect(IncomeDraft(source: .salary, from: " ", amount: 1, day: 5).isComplete)
        #expect(IncomeDraft(source: .salary, from: "", amount: 0, day: 5).isComplete == false)
        #expect(IncomeDraft(source: .salary, from: "", amount: 1, day: nil).isComplete == false)
    }

    // MARK: - 返回钮

    @Test("撞上那一行点进去：返回钮写「加一条」；现有几种照旧")
    func backLabelFromDuplicate() {
        let salary = IDs.incomeSalaryTemplate
        let new = BillPage.newID
        let rent = IDs.billRent
        // 设置 → 固定账单 → 加一条 → 撞上的那一条（掌柜频道）
        let path: [STRoute] = [.settings, .bills, .bill(new), .bill(salary)]
        #expect(BillCopy.backLabel(path: path, channel: .keeper, billID: salary, lang: "zh-Hans") == "加一条")
        #expect(BillCopy.backLabel(path: path, channel: .keeper, billID: salary, lang: "en") == "Add one")
        // 这条判断在频道判断之前：别的频道也一样
        #expect(BillCopy.backLabel(path: path, channel: .street, billID: salary, lang: "zh-Hans") == "加一条")
        // 掌柜带去加一条、再点进撞上的那条：栈 = [.bill(new), .bill(salary)]
        #expect(BillCopy.backLabel(path: [.bill(new), .bill(salary)], channel: .keeper, billID: salary, lang: "zh-Hans") == "加一条")
        // 退场那一拍：那一页已经不在栈里，栈顶是加一条的页
        #expect(BillCopy.backLabel(path: [.settings, .bills, .bill(new)], channel: .keeper, billID: salary, lang: "en") == "Add one")
        // 现有几种照旧
        #expect(BillCopy.backLabel(path: [.bill(rent)], channel: .keeper, billID: rent, lang: "zh-Hans") == "掌柜")
        #expect(BillCopy.backLabel(path: [.settings, .bills, .bill(rent)], channel: .keeper, billID: rent, lang: "zh-Hans") == "固定账单")
        #expect(BillCopy.backLabel(path: [.settings, .bills, .bill(new)], channel: .keeper, billID: new, lang: "en") == "Fixed bills")
        #expect(BillCopy.backLabel(path: [.settings, .bills], channel: .keeper, billID: rent, lang: "zh-Hans") == "固定账单")
        #expect(BillCopy.backLabel(path: [.bill(rent)], channel: .street, billID: rent, lang: "zh-Hans") == "固定账单")
        // 压在别的页上的改一条（紧下面不是加一条）：照旧
        #expect(BillCopy.backLabel(path: [.settings, .bills, .bill(rent), .bill(salary)], channel: .keeper, billID: salary, lang: "zh-Hans") == "固定账单")
    }

    // MARK: - 稿图屏

    @Test("稿图屏登记：192–195 在 U9 里、全部屏的 id 没有重复；196 留在 not-built")
    func mockupScreensRegistered() {
        let ids = MockupScreensU9.screens.map(\.id)
        for id in ["192-bill-new", "193-bill-new-income", "194-bill-new-income-filled", "195-bill-new-income-dup", "28-bill-new", "28-bill-income"] {
            #expect(ids.contains(id), "U9 缺屏")
        }
        let all = MockupScreenRegistry.all().map(\.id)
        #expect(Set(all).count == all.count)
        #expect(all.contains("196-bill-new-income-more") == false)
    }

    @Test("格子的字号：新建页中 15 / 英 14，改一条那页中英都是 15（英文 DAY 那一格「20th monthly · first 12.20」放得下，不被裁）")
    func fieldValueSize() {
        #expect(BillNewField.valueSize(english: false, newPage: true) == 15)
        #expect(BillNewField.valueSize(english: true, newPage: true) == 14)
        #expect(BillNewField.valueSize(english: false, newPage: false) == 15)
        #expect(BillNewField.valueSize(english: true, newPage: false) == 15)
    }

    @Test("稿图屏预置：取一次就清")
    func mockupPresetIsTakenOnce() {
        BillMockupPresets.newPage = (.income, IncomeDraft(source: .transfer, from: "妈妈", amount: 200, day: 1))
        let first = BillMockupPresets.takeNewPage()
        #expect(first?.mode == .income)
        #expect(first?.income.from == "妈妈")
        #expect(BillMockupPresets.takeNewPage() == nil)
    }
}
