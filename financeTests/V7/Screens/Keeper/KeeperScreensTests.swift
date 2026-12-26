//
//  KeeperScreensTests.swift
//  financeTests · v7 屏幕组 U6（掌柜频道 15 · 回执 52 · 掌柜的规则 57 / 59 · 掌柜确认弹层）
//
//  两类：
//  · 纯函数（不碰库）：答案块的粗体、哪张贴纸荧光黄、日期 / 金额写法、返回头的字、确认弹层（删除类、行、小字）、
//    回执的筛选与文案、规则页的文案、59 选店的次序与开关上的字。
//  · 稿图数据集（内存库 + `MockupFixture`，时钟钉在 2026-11-24 09:41、结账日 1 号、GBP）：52 屏的 20 条（掌柜 9 · 我 8 · 自动 3、
//    划掉的那条、点一条去哪、撤销之后）、57 屏的 23 条（7 家店、17 / 6、组序与小字、收起的那一节、搜商家）、59 屏 Pret 那一条的选店栏、
//    15 屏的会话流（掌柜条说一句 → 记进会话流、确认弹层按「好」/「算了」、答案块下面那三张小票）。
//  全局状态（StreetClock / StreetSettings / KeeperChat.shared）每条测试自己设、自己还原；套件挂 `.v7Serial`。
//  AI 接口批 A3：会话流从 `KeeperTranscript`（已退掉）换成 `KeeperChat`（契约 docs/v7/ai/AI-CONTRACTS.md §2.5），
//  掌柜频道的开场白与三条示例问法换成 90 屏的招呼与六排例句。因此改写的断言逐条列在 docs/v7/ai/A3-NOTES.md ③。
//  期望里的数要么照 FIXTURE.md 抄（「掌柜 9 · 我 8 · 自动 3」「23 条 · 掌柜学的 17 · 你定的 6」「咖啡 £73.80 · 10 张」），
//  要么在测试里从同一份库现算。
//

import Testing
import Foundation
import SwiftData
@testable import finance

/// 一份种好稿图数据的内存库 + 钉死的时钟 / 设置（用完 `tearDown` 还原）。
@MainActor
private final class KeeperScreensWorld {
    let container: ModelContainer
    let ctx: ModelContext
    let lang: String
    private let savedNow: () -> Date
    private let savedBillingDay: Int
    private let savedHome: String
    private let savedFirstOpen: Date?

    init(lang: String = "zh-Hans", afterKeeperEntry: Bool = false) throws {
        container = try SharedModelContainer.makeInMemoryContainer()
        ctx = ModelContext(container)
        self.lang = lang
        savedNow = StreetClock.now
        savedBillingDay = StreetSettings.billingDay
        savedHome = StreetSettings.homeCurrency
        savedFirstOpen = StreetSettings.firstOpenAt
        let pinned = MockupFixture.now
        StreetClock.now = { pinned }
        StreetSettings.billingDay = 1
        StreetSettings.homeCurrency = "GBP"
        StreetSettings.firstOpenAt = MockupFixture.firstOpenAt
        try MockupFixture.seed(into: ctx, lang: lang)
        if afterKeeperEntry { try MockupFixture.seedAfterKeeperEntry(context: ctx, lang: lang) }
        KeeperChat.shared.reset()
    }

    func tearDown() {
        KeeperChat.shared.reset()
        StreetClock.now = savedNow
        StreetSettings.billingDay = savedBillingDay
        StreetSettings.homeCurrency = savedHome
        StreetSettings.firstOpenAt = savedFirstOpen
    }

    /// 只跑 E7 纯规则层的掌柜（零模型），别的引擎的写入记在 spy 上。
    func keeper(_ spy: SpyKeeperActions? = nil) -> KeeperEngine {
        let lang = self.lang
        return KeeperEngine(model: RulesOnlyKeeperModel(), actions: spy ?? SpyKeeperActions(), readiness: { true },
                            clock: { MockupFixture.now }, lang: { lang })
    }

    func shop(_ systemKey: String) -> TransactionCategory? {
        ((try? ctx.fetch(FetchDescriptor<TransactionCategory>())) ?? []).first { $0.systemKey == systemKey }
    }

    func records() -> [ChangeRecord] {
        HistoryEngine.visible(limit: HistoryModel.limit, context: ctx)
    }

    func record(titleZh: String) -> ChangeRecord? {
        ((try? ctx.fetch(FetchDescriptor<ChangeRecord>())) ?? []).first { $0.titleZh == titleZh }
    }
}

@Suite(.v7Serial)
@MainActor
struct KeeperScreensTests {

    private static func d(_ m: Int, _ day: Int, _ h: Int = 12, _ min: Int = 0) -> Date {
        MockupFixture.date(2026, m, day, h, min)
    }

    // MARK: - 15 · 纯函数

    @Test func answerBoldIsTheLeadingReceiptCount() {
        #expect(KeeperFormat.answerBold("10 张小票，星巴克 7 张。比上月同期多 £6。这家店额度 £120 还剩 £46.20。") == ["10 张小票"])
        #expect(KeeperFormat.answerBold("10 receipts, 7 of them Starbucks. £6 more than the same time last month.") == ["10 receipts"])
        #expect(KeeperFormat.answerBold("1 receipt.") == ["1 receipt"])
        // 别的答案（电力、上次是哪天、几家店的排名）不加粗：句首不是「N 张小票」。
        #expect(KeeperFormat.answerBold("1,200 里还剩 £318，还有 6 天，每天 £53 · 节奏稳。").isEmpty)
        #expect(KeeperFormat.answerBold("上次是今天，星巴克 £4.60。").isEmpty)
        #expect(KeeperFormat.answerBold("这段时间记了 3 张。").isEmpty)
    }

    @Test func onlyChipsThatChangeThingsAreLime() {
        // 15 屏：上个月呢 / 电力还剩多少 白，额度改成 £150 荧光黄。
        #expect(KeeperFormat.isActionChip("额度改成 £150", lang: "zh-Hans"))
        #expect(KeeperFormat.isActionChip(KeeperCopy.chipSetLimit("zh-Hans"), lang: "zh-Hans"))
        #expect(!KeeperFormat.isActionChip("上个月呢", lang: "zh-Hans"))
        #expect(!KeeperFormat.isActionChip("电力还剩多少", lang: "zh-Hans"))
        #expect(!KeeperFormat.isActionChip("只看星巴克", lang: "zh-Hans"))
        #expect(KeeperFormat.isActionChip("Set limit to £150", lang: "en"))
        #expect(!KeeperFormat.isActionChip("And last month?", lang: "en"))
        #expect(!KeeperFormat.isActionChip("Power left?", lang: "en"))
        // A3：空状态的三条示例退掉了（换成 90 屏的六排例句，见 AIA3EmptyStateTests）；那三条里「这个月电力 1200」不再算荧光黄。
        #expect(!KeeperFormat.isActionChip("这个月电力 1200", lang: "zh-Hans"))
    }

    @Test func datesAndMoney() {
        let saved = StreetClock.now
        defer { StreetClock.now = saved }
        StreetClock.now = { MockupFixture.now }
        #expect(KeeperFormat.monthDay(Self.d(8, 3, 20, 0)) == "08.03")
        #expect(KeeperFormat.monthDay(Self.d(11, 24)) == "11.24")
        #expect(KeeperFormat.clock(Self.d(11, 24, 14, 6)) == "14:06")
        #expect(KeeperFormat.youLine(Self.d(11, 24, 14, 6)) == "YOU · 14:06")
        // 回执的时间列：今天写几点，更早写几月几号（52 屏 14:03 / 11.22）。
        #expect(KeeperFormat.logTime(Self.d(11, 24, 14, 3), now: MockupFixture.now) == "14:03")
        #expect(KeeperFormat.logTime(Self.d(11, 22, 19, 40), now: MockupFixture.now) == "11.22")
        // 小票行右边不带符号（15 屏「32.00」），退款不带「−」；日元没有小数。
        #expect(KeeperFormat.plain(32, "GBP") == "32.00")
        #expect(KeeperFormat.plain(-35, "GBP") == "35.00")
        #expect(KeeperFormat.plain(12480, "JPY") == "12,480")
        #expect(KeeperFormat.whole(388, "GBP") == "£388")
    }

    @Test func backLabelFollowsTheStack() {
        // 52 从 15 进来「‹ 掌柜」，从设置进来「‹ 设置」；57 从设置进来「‹ 设置」（UI-SPEC §3.13）。
        #expect(KeeperFormat.backLabel(path: [.history], channel: .keeper, lang: "zh-Hans") == "掌柜")
        #expect(KeeperFormat.backLabel(path: [.settings, .history], channel: .keeper, lang: "zh-Hans") == "设置")
        #expect(KeeperFormat.backLabel(path: [.settings, .rules], channel: .keeper, lang: "zh-Hans") == "设置")
        #expect(KeeperFormat.backLabel(path: [.history], channel: .keeper, lang: "en") == "Keeper")
        #expect(KeeperFormat.backLabel(path: [.settings, .rules], channel: .keeper, lang: "en") == "Settings")
        #expect(KeeperFormat.backLabel(path: [.newShop, .rules], channel: .street, lang: "zh-Hans") == "开新店")
    }

    @Test func headerSubAndEmptyGreeting() {
        // A3：页眉副标题换成稿图 15 / 73–92 的「问账、记账、改设置都在这儿」；原来页顶那段开场白退掉，空的时候是 90 屏的招呼。
        #expect(KeeperFormat.headerSub(lang: "zh-Hans") == "问账、记账、改设置都在这儿")
        #expect(KeeperFormat.headerSub(lang: "en") == "Ask, log, change settings")
        let zh = KeeperFormat.emptyGreeting(lang: "zh-Hans")
        // 2026-11-17 设计 §3.27 第 8 件：后面接「我是 AI，会说错；数以卡上和账本里的为准」，两处加粗。
        #expect(zh.bold == ["要写的，按了卡上的钮才算", "数以卡上和账本里的为准"])
        #expect(zh.text == "问账、记账、改账、改设置，都是一句话。我只说一两句，东西摆在下面的卡上；要写的，按了卡上的钮才算。我是 AI，会说错；数以卡上和账本里的为准。")
        let en = KeeperFormat.emptyGreeting(lang: "en")
        // N5 追加：英文照稿图 c50a46f3（i18n-en-4.js 221–222）
        #expect(en.bold == ["nothing is written until you tap its button", "for numbers, trust the cards and the ledger"])
        #expect(en.text == "Ask, log, fix or change a setting in one sentence. I say a line or two; the rest is on the card; nothing is written until you tap its button. I'm an AI and can be wrong; for numbers, trust the cards and the ledger.")
        // 英文这一侧用直引号（弯引号在打包的 Noto Sans SC 里是全角，实拍撑开一个字宽）。
        let enRows = KeeperFormat.exampleRows(lang: "en").flatMap(\.items)
        #expect(!enRows.joined().contains("’") && !enRows.joined().contains("“"))
    }

    // MARK: - 确认弹层 · 纯函数

    private static func proposal(_ kind: KeeperProposal.Kind, zh: String = "咖啡铺额度改成 £150", en: String = "Coffee limit → £150",
                                 lines: [KeeperLine] = [], consequences: [String] = [], utterance: String = "") -> KeeperProposal {
        KeeperProposal(id: UUID(), summaryZh: zh, summaryEn: en, consequences: consequences, kind: kind,
                       lines: lines, utterance: utterance)
    }

    @Test func destructiveProposalsGetTheOrangeButton() {
        #expect(KeeperConfirmModel.isDestructive(Self.proposal(.delete(receiptID: UUID()))))
        #expect(KeeperConfirmModel.isDestructive(Self.proposal(.removePower)))
        #expect(KeeperConfirmModel.isDestructive(Self.proposal(.removeLimit(shop: "Coffee"))))
        #expect(KeeperConfirmModel.isDestructive(Self.proposal(.batch(count: 3, token: "t"), zh: "删掉 3 张小票", en: "Delete · 3 receipts")))
        #expect(!KeeperConfirmModel.isDestructive(Self.proposal(.batch(count: 3, token: "t"), zh: "换到吃饭铺 3 张小票", en: "Move to Food · 3 receipts")))
        #expect(!KeeperConfirmModel.isDestructive(Self.proposal(.setPower(1200))))
        #expect(!KeeperConfirmModel.isDestructive(Self.proposal(.setLimit(shop: "Coffee", amount: 150))))
        #expect(!KeeperConfirmModel.isDestructive(Self.proposal(.rule(merchant: "Pret", shop: "Coffee"))))
        #expect(!KeeperConfirmModel.isDestructive(Self.proposal(.sticker(receiptID: UUID(), add: .tax))))
    }

    @Test func confirmSlipLinesAndSub() {
        let split = Self.proposal(.setLimit(shop: "Coffee", amount: 150),
                                  lines: [KeeperLine(label: "咖啡铺", value: "本月额度 £150 · 剩 £76.20")],
                                  consequences: ["咖啡铺 · 本月额度 £150 · 剩 £76.20"], utterance: "额度改成 150")
        #expect(KeeperConfirmModel.lines(split).map(\.0) == ["咖啡铺"])
        #expect(KeeperConfirmModel.lines(split).map(\.1) == ["本月额度 £150 · 剩 £76.20"])
        #expect(KeeperConfirmModel.sub(split, lang: "zh-Hans") == "「额度改成 150」")
        #expect(KeeperConfirmModel.sub(split, lang: "en") == "\"额度改成 150\"")
        let whole = Self.proposal(.removePower, consequences: ["电力 · 关掉"], utterance: "  ")
        #expect(KeeperConfirmModel.lines(whole).map(\.0) == [""])
        #expect(KeeperConfirmModel.lines(whole).map(\.1) == ["电力 · 关掉"])
        #expect(KeeperConfirmModel.sub(whole, lang: "zh-Hans") == nil)
    }

    // MARK: - 52 · 纯函数

    @Test func historyFiltersMapToActors() {
        #expect(HistoryModel.Filter.allCases.map { $0.title(lang: "zh-Hans") } == ["全部", "掌柜做的", "我做的", "自动的"])
        #expect(HistoryModel.Filter.allCases.map { $0.title(lang: "en") } == ["All", "Keeper", "Me", "Auto"])
        #expect(HistoryModel.Filter.allCases.map(\.actor) == [nil, .keeper, .me, .auto])
        #expect(HistoryModel.actorTag(.keeper, lang: "zh-Hans") == "掌柜")
        #expect(HistoryModel.actorTag(.me, lang: "zh-Hans") == "我")
        #expect(HistoryModel.actorTag(.auto, lang: "zh-Hans") == "自动")
        #expect(HistoryModel.count(20, lang: "zh-Hans") == "20 条")
        #expect(HistoryModel.count(20, lang: "en") == "20")
    }

    // MARK: - 52 · 稿图数据集

    @Test func historyPageNumbersMatchTheMockup() throws {
        let w = try KeeperScreensWorld(afterKeeperEntry: true)
        defer { w.tearDown() }
        let summary = HistoryEngine.summary(limit: HistoryModel.limit, context: w.ctx)
        // FIXTURE §3：「记了星巴克」变体之后最近 20 条 = 掌柜 9 · 我 8 · 自动 3，最早 11.18。
        let h = HistoryModel.header(summary, lang: "zh-Hans")
        #expect(h.k == "RECEIPTS · 回执")
        #expect(h.tag == "留 20 条")
        #expect(h.big == "20")
        #expect(h.side == "条 · 最早 11.18\n新的进来，老的掉")
        #expect(h.capL == "掌柜做的 9 · 我做的 8 · 自动 3")
        // 后半句「撤销 = 原样退回去 · 章跟着退」用户 11-11 晚删了（RULINGS F3-15，N4）：Header 不再有 capR，哪一格都不带它。
        #expect([h.k, h.tag, h.big, h.side, h.capL].allSatisfy { !$0.contains("原样退回去") })
        let en = HistoryModel.header(summary, lang: "en")
        #expect([en.k, en.tag, en.big, en.side, en.capL].allSatisfy { !$0.contains("back as it was") })
        #expect(en.k == "HISTORY")
        #expect(en.tag == "LAST 20")
        #expect(en.side == "changes · oldest 11.18\nnew ones in, old ones out")
        #expect(en.capL == "Keeper 9 · me 8 · auto 3")
        #expect(HistoryModel.receiptHead(oldest: summary.oldest, now: MockupFixture.now, lang: "zh-Hans") == "LOG · 11.18 → 今天")
        #expect(HistoryModel.receiptHead(oldest: summary.oldest, now: MockupFixture.now, lang: "en") == "LOG · 11.18 → TODAY")
        let total = HistoryModel.total(shown: 20, of: 20, oldest: summary.oldest, lang: "zh-Hans")
        #expect(total.0 == "最早的 11.18")
        #expect(total.1 == "20 / 20")

        let rows = w.records().map { HistoryModel.row($0, now: MockupFixture.now, lang: "zh-Hans") }
        #expect(rows.count == 20)
        // 第一行照 52 屏：14:03 记了 星巴克 £32.00〔掌柜〕咖啡铺 · 掌柜带路「星巴克 32」〔撤销〕
        let first = try #require(rows.first)
        #expect(first.tm == "14:03")
        #expect(first.title == "记了 星巴克 £32.00")
        #expect(first.tag == "掌柜")
        #expect(first.detail == "咖啡铺 · 掌柜带路「星巴克 32」")
        #expect(first.trailing == .undo)
        #expect(!first.struck)
        // 「合并 宠物铺 → 日用铺」当天又撤销了：划掉 +「已撤销」。
        let merged = try #require(rows.first { $0.title == "合并 宠物铺 → 日用铺" })
        #expect(merged.tm == "11.21")
        #expect(merged.tag == "我")
        #expect(merged.struck)
        #expect(merged.trailing == .undone)
        // 排保修提醒、灯串亮段两条不可撤销：右边什么都不放。
        let reminder = try #require(rows.first { $0.title == "排好保修提醒 · 洗衣机" })
        #expect(reminder.trailing == HistoryModel.Trailing.none)
        #expect(reminder.tag == "自动")
        #expect(rows.filter { $0.trailing == HistoryModel.Trailing.none }.count == 2)
        // 筛「掌柜做的」：9 条，都带「掌柜」。
        let keeperRows = w.records().filter { $0.actor == HistoryModel.Filter.keeper.actor?.rawValue }
        #expect(keeperRows.count == 9)
        // 英文行。
        let enFirst = HistoryModel.row(try #require(w.records().first), now: MockupFixture.now, lang: "en")
        #expect(enFirst.title == "Logged Starbucks £32.00")
        #expect(enFirst.tag == "Keeper")
    }

    @Test func undoStrikesTheRowAndKeepsTheWindow() throws {
        let w = try KeeperScreensWorld(afterKeeperEntry: true)
        defer { w.tearDown() }
        let record = try #require(w.records().first)
        try HistoryEngine.undo(record, context: w.ctx)
        let after = w.records()
        // 「撤销了 …」那条不进列表：还是 20 条，被撤销的那条留在原位划掉。
        #expect(after.count == 20)
        let row = HistoryModel.row(try #require(after.first { $0.id == record.id }), now: MockupFixture.now, lang: "zh-Hans")
        #expect(row.struck)
        #expect(row.trailing == .undone)
        #expect(HistoryEngine.summary(limit: HistoryModel.limit, context: w.ctx).undone == 2)
        // 14:03 那张小票没了（撤销 = 原样退回去）。
        let gone = ((try? w.ctx.fetch(FetchDescriptor<Transaction>())) ?? []).contains { $0.id == MockupFixture.IDs.afterStarbucks }
        #expect(!gone)
        #expect(KeeperHistoryCopy.undoFailure(HistoryEngine.UndoError.alreadyUndone) == L("这条已经撤销过了。", "That one is already undone."))
    }

    @Test func tappingARowGoesToWhatItChanged() throws {
        let w = try KeeperScreensWorld(afterKeeperEntry: true)
        defer { w.tearDown() }
        func dest(_ title: String) throws -> HistoryModel.Destination? {
            HistoryModel.destination(for: try #require(w.record(titleZh: title)), context: w.ctx)
        }
        // 52 屏的 go：14-entry / 13-shop-budget / 29-shops / 42-income / 20-bank。
        #expect(try dest("记了 星巴克 £32.00") == .route(.receipt(MockupFixture.IDs.afterStarbucks)))
        #expect(try dest("AA · Nando's £96") == .route(.receipt(MockupFixture.IDs.aaMine)))
        let coffee = try #require(w.shop("coffee"))
        #expect(try dest("改额度 咖啡铺 £100 → £120") == .route(.shop(coffee.shopID)))
        #expect(try dest("合并 宠物铺 → 日用铺") == .route(.shops))
        #expect(try dest("工资 +£3,200 · 存 £300") == .route(.bank(.income)))
        #expect(try dest("报销 Uber £38 → 钱庄") == .route(.bank(.ious)))
        #expect(try dest("借给小李 £200") == .route(.bank(.ious)))
        #expect(try dest("收摊 11.22 · 3 张 · £31.00") == .channel(.ledger))
        #expect(try dest("灯串亮了第 2 段") == .route(.items))
        #expect(try dest("排好保修提醒 · 洗衣机") == .route(.warranties))
        // 删掉的小票（撤销了「记了」）不去 14。
        let record = try #require(w.record(titleZh: "记了 星巴克 £32.00"))
        try HistoryEngine.undo(record, context: w.ctx)
        #expect(HistoryModel.destination(for: record, context: w.ctx) == nil)
    }

    // MARK: - 57 · 稿图数据集

    @Test func rulesPageNumbersMatchTheMockup() throws {
        let w = try KeeperScreensWorld()
        defer { w.tearDown() }
        let groups = RulesEngine.groups(context: w.ctx)
        let rules = groups.flatMap(\.rules)
        let mine = rules.filter(\.isUserDefined).count
        // FIXTURE §3：23 条 · 掌柜学的 17 · 你定的 6；规则指向 7 家店（咖啡 吃饭 + 其他 5 家）。
        let h = RulesModel.header(total: rules.count, shops: groups.count, learned: rules.count - mine, mine: mine, lang: "zh-Hans")
        #expect(h.k == "RULES · 商家 → 店")
        #expect(h.tag == "23 条")
        #expect(h.big == "23")
        #expect(h.side == "条 · 7 家店\n掌柜学的 17 · 你定的 6")
        #expect(h.capL == "没规则的商家掌柜按名字猜，猜错了你换店它就学")
        #expect(h.capR == "合并店，规则跟着搬")
        let en = RulesModel.header(total: rules.count, shops: groups.count, learned: rules.count - mine, mine: mine, lang: "en")
        #expect(en.k == "RULES · PLACE → SHOP")
        #expect(en.tag == "23")
        #expect(en.side == "rules · 7 shops\nlearned 17 · set by you 6")

        // 先摊开的两家：咖啡铺 · 3 条、吃饭铺 · 3 条。
        #expect(groups.prefix(2).map { RulesModel.groupTitle($0, lang: "zh-Hans") } == ["咖啡铺", "吃饭铺"])
        #expect(groups.prefix(2).map { RulesModel.groupTitle($0, lang: "en") } == ["Coffee shop", "Food shop"])
        #expect(RulesModel.count(groups[0].rules.count, lang: "zh-Hans") == "3 条")
        #expect(groups[0].rules.map { RulesModel.ruleSub($0, lang: "zh-Hans") }
                == ["掌柜学的 · 08.03 · 用过 41 次", "掌柜学的 · 09.12 · 用过 6 次", "你定的 · 08.15 · 用过 9 次"])
        #expect(RulesModel.ruleSub(groups[0].rules[0], lang: "en") == "learned · 08.03 · used 41 times")
        // 收起的那一节：其他 5 家店 · 还有 17 条 · 往下翻。
        let hidden = Array(groups.dropFirst(RulesModel.expandedGroups))
        let c = RulesModel.collapsedHeader(hidden, lang: "zh-Hans")
        #expect(c.title == "其他 5 家店")
        #expect(c.right == "还有 17 条 · 往下翻")
        let cEn = RulesModel.collapsedHeader(hidden, lang: "en")
        #expect(cEn.title == "5 other shops")
        #expect(cEn.right == "17 more · scroll")
        // 搜商家：只留命中的那一组那一条。
        let hit = RulesModel.filtered(groups, hits: RulesEngine.search("pre", context: w.ctx))
        #expect(hit.map(\.shopName) == ["Coffee"])
        #expect(hit.flatMap(\.rules).map(\.merchantKeyword) == ["Pret"])
        #expect(RulesModel.filtered(groups, hits: nil).count == groups.count)
    }

    @Test func ruleCopyEdgeCases() {
        #expect(RuleEditModel.used(0, "zh-Hans") == "还没用过")
        #expect(RuleEditModel.used(1, "en") == "used once")
        #expect(RuleEditModel.used(9, "en") == "used 9 times")
        #expect(RuleEditModel.title(merchant: "Pret", lang: "zh-Hans") == "「Pret」记到哪家店？")
        #expect(RuleEditModel.title(merchant: "Pret", lang: "en") == "File \"Pret\" under which shop?")
        #expect(RuleEditModel.title(merchant: nil, lang: "zh-Hans") == "加一条 · 商家 → 店")
        #expect(RuleEditModel.sub(shopName: "咖啡", userDefined: true, hits: 9, lang: "zh-Hans") == "现在 → 咖啡铺 · 你定的 · 用过 9 次")
        #expect(RuleEditModel.sub(shopName: "Coffee", userDefined: true, hits: 9, lang: "en") == "Now → Coffee · set by you · used 9 times")
        #expect(RuleEditModel.deleteLine(merchant: "Pret", lang: "zh-Hans") == "删这条规则 · 以后 Pret 掌柜重新猜")
        #expect(RuleEditModel.deleteLine(merchant: "Pret", lang: "en") == "Delete this rule · the Keeper guesses Pret again")
        let on = RuleEditModel.toggle(count: 9, merchant: "Pret", lang: "zh-Hans")
        #expect(on.label == "过去 9 张 Pret 也搬过去")
        #expect(on.small == "不搬就只管以后的 · 搬了 20 条回执里能撤销")
        #expect(RuleEditModel.toggle(count: 9, merchant: "Pret", lang: "en").label == "Move the 9 past Pret receipts too")
        #expect(RuleEditModel.toggle(count: 0, merchant: "Pret", lang: "zh-Hans").label == "过去没有要搬的 Pret")
        #expect(RuleEditModel.toggle(count: 0, merchant: "", lang: "zh-Hans").label == "过去的小票也搬过去")
        #expect(RuleEditModel.pickSub(isCurrent: true, merchant: "Pret", merchantCount: 9, visits: 0, total: 0, currency: "GBP", lang: "zh-Hans")
                == "现在这家 · 9 张 Pret")
        #expect(RuleEditModel.pickSub(isCurrent: true, merchant: "Pret", merchantCount: 9, visits: 0, total: 0, currency: "GBP", lang: "en")
                == "current · 9 Pret receipts")
        #expect(RuleEditModel.pickSub(isCurrent: false, merchant: "Pret", merchantCount: 0, visits: 12, total: 388, currency: "GBP", lang: "zh-Hans")
                == "12 次 · £388")
        #expect(RuleEditModel.pickSub(isCurrent: false, merchant: "Pret", merchantCount: 0, visits: 12, total: 388, currency: "GBP", lang: "en")
                == "12 visits · £388")
        #expect(RuleEditModel.pickSub(isCurrent: false, merchant: "Pret", merchantCount: 0, visits: 0, total: 0, currency: "GBP", lang: "zh-Hans")
                == "本月还没来过")
    }

    @Test func pickOrderPutsCurrentFirstThenSpendThenFixed() {
        typealias C = RuleEditModel.Candidate
        let ids = (0..<5).map { _ in UUID() }
        let shops = [C(id: ids[0], name: "咖啡", icon: "cup", visits: 9, total: 41.8, isFixed: false, sortOrder: 0),
                     C(id: ids[1], name: "出行", icon: "transport", visits: 15, total: 88, isFixed: false, sortOrder: 2),
                     C(id: ids[2], name: "吃饭", icon: "dining", visits: 12, total: 388, isFixed: false, sortOrder: 3),
                     C(id: ids[3], name: "房子", icon: "bills", visits: 1, total: 1200, isFixed: true, sortOrder: 7),
                     C(id: ids[4], name: "日用", icon: "groceries", visits: 8, total: 226, isFixed: false, sortOrder: 1)]
        // 59 屏：咖啡（现在这家）→ 吃饭 £388 → 日用 £226 → 出行 £88 → 房子（固定账单）
        #expect(RuleEditModel.ordered(shops, current: ids[0]).map(\.name) == ["咖啡", "吃饭", "日用", "出行", "房子"])
        #expect(RuleEditModel.ordered(shops, current: nil).map(\.name) == ["吃饭", "日用", "出行", "咖啡", "房子"])
    }

    @Test func pretRuleSheetFromTheFixture() throws {
        let w = try KeeperScreensWorld()
        defer { w.tearDown() }
        let pret = try #require(RulesEngine.rule(forMerchant: "Pret", context: w.ctx))
        #expect(RulesEngine.rule(id: pret.id, context: w.ctx)?.merchantKeyword == "Pret")
        let coffee = try #require(w.shop("coffee"))
        let list = RuleEditModel.candidates(current: coffee, context: w.ctx, lang: "zh-Hans")
        // 稿图三行：咖啡（现在这家）· 吃饭 12 次 · £388 · 日用 8 次 · £226；固定账单的房子 / 订阅排在后面。
        #expect(list.prefix(3).map(\.name) == ["咖啡", "吃饭", "日用"])
        let food = try #require(list.first { $0.name == "吃饭" })
        #expect(food.visits == 12)
        #expect(Int(food.total.rounded()) == 388)
        #expect(list.suffix(2).allSatisfy { $0.isFixed })
        #expect(list.filter { $0.id == coffee.shopID }.count == 1)
        // 「现在这家 · N 张 Pret」= 咖啡铺里 Pret 的小票张数（库里现数）。
        let rows = (try? w.ctx.fetch(FetchDescriptor<Transaction>())) ?? []
        let expected = rows.filter { $0.entryKind == nil && $0.category == "Coffee" && $0.merchant == "Pret" }.count
        #expect(expected > 0)
        #expect(RulesEngine.receiptCount(merchant: "Pret", inShop: coffee, context: w.ctx) == expected)
        // 开关上的数 = 选中的店定下来之后真会搬几张（E5 historyPreview）：选吃饭 ⇒ 至少是咖啡铺里那些 Pret。
        let foodShop = try #require(w.shop("eat"))
        #expect(RulesEngine.historyPreview(merchant: "Pret", to: foodShop, context: w.ctx).count >= expected)
    }

    // MARK: - 15 · 会话流

    @Test func submittedTurnsLandInTheChat() async throws {
        let w = try KeeperScreensWorld(afterKeeperEntry: true)
        defer { w.tearDown() }
        // V2A：卡上那句由映射按壳的语言拼（老路的壳读 `AppLanguage.current`），掌柜钉的是中文 ⇒ 壳也钉中文（App 里两边同一个语言）。
        let savedLang = AppLanguage.testOverride
        AppLanguage.testOverride = "zh-Hans"
        defer { AppLanguage.testOverride = savedLang }
        let chat = KeeperChat()
        let bridge = KeeperBridge(engine: w.keeper(), chat: chat)
        let router = AppRouter()
        await bridge.submit("这个月咖啡多少", router: router, context: w.ctx)
        // 壳把答案带回 CH·04（老路：没有会话编排）；这一轮记进会话流：你的一句 + 掌柜的事实句 + 答案卡。
        #expect(router.channel == .keeper)
        #expect(chat.turns.count == 1)
        let turn = try #require(chat.turns.first)
        #expect(turn.said == "这个月咖啡多少")
        #expect(turn.scrollsIntoView)
        #expect(turn.isThinking == false)
        // V2A：掌柜那句改成稿图 15 的说法（原来断言以事实句「10 张小票…」开头）；卡上那句「**10 张** · 星巴克 7 张」（原来只印加粗的「10 张小票」）。
        #expect(turn.say?.text == "这个月咖啡 £73.80，10 次，比上月同期多 £6；额度还剩 £46.20。")
        guard case .answer(let card)? = turn.blocks.first else {
            Issue.record("第一块不是答案卡：\(turn.blocks.count) 块")
            return
        }
        #expect(card.big == "£73.80")
        #expect(card.text.text == "10 张 · 星巴克 7 张")
        #expect(card.text.bold == ["10 张"])
        // 答案卡下面那三张：11.24 星巴克 32.00（下午和同事）· 11.24 星巴克 4.60（早上的拿铁）· 11.22 Pret 5.20。
        let rows = KeeperAnswerRows.rows(ids: card.receiptIDs, limit: KeeperAnswerCardModel.collapsedRows, context: w.ctx, lang: "zh-Hans")
        #expect(rows.map(\.tm) == ["11.24", "11.24", "11.22"])
        #expect(rows.map(\.n) == ["星巴克", "星巴克", "Pret"])
        #expect(rows.map(\.amount) == ["32.00", "4.60", "5.20"])
        #expect(rows.first?.s == "下午和同事")
    }

    @Test func mockupQuestionYieldsTheFifteenAnswer() async throws {
        let w = try KeeperScreensWorld(afterKeeperEntry: true)
        defer { w.tearDown() }
        // 15 屏 prepare 的路子：稿图原句先问，纯规则层读不懂就换 E7 单测的问法（屏上照旧印原句）。
        let engine = w.keeper()
        var outcome = await engine.handle("这个月咖啡喝了多少", context: w.ctx)
        if !KeeperMockup.isAnswer(outcome) { outcome = await engine.handle("这个月咖啡多少", context: w.ctx) }
        let answer = try #require(outcome.answer)
        #expect(answer.k == "COFFEE · 11 月到今天")
        #expect(answer.big == "£73.80")
        #expect(answer.text.contains("这家店额度 £120 还剩 £46.20。"))
        #expect(answer.chips.contains("上个月呢"))
        #expect(answer.chips.contains { KeeperFormat.isActionChip($0, lang: "zh-Hans") })
    }

    @Test func confirmOkWritesAndCancelDoesNot() async throws {
        let w = try KeeperScreensWorld(afterKeeperEntry: true)
        defer { w.tearDown() }
        let spy = SpyKeeperActions()
        let chat = KeeperChat()
        let bridge = KeeperBridge(engine: w.keeper(spy), chat: chat)
        let router = AppRouter()
        router.sheetSwapDelay = .milliseconds(1)
        await bridge.submit("咖啡额度 150", router: router, context: w.ctx)
        // 老路：掌柜摆确认小票 → 壳开 keeperConfirm 弹层；按「好」之前什么都没写。
        guard case .keeperConfirm(let p)? = router.sheet else {
            Issue.record("没有开确认弹层：\(String(describing: router.sheet))")
            return
        }
        #expect(p.kind == .setLimit(shop: "Coffee", amount: 150))
        #expect(spy.calls.isEmpty)
        #expect(!KeeperConfirmModel.isDestructive(p))
        #expect(bridge.state(of: p) == .pending)
        // 会话流里这一轮：一句 +「看一眼确认小票」（点了再弹一次）。
        let turn = try #require(chat.turns.first)
        guard case .picks(let picks)? = turn.blocks.first, let chip = picks.items.first else {
            Issue.record("没有「看一眼确认小票」")
            return
        }
        #expect(chip.target == .sheet(.keeperConfirm(p)))
        let record = try bridge.apply(p, router: router, context: w.ctx)
        router.dismissSheet()
        #expect(spy.calls == ["setLimit"])
        #expect(bridge.state(of: p) == .applied(recordID: record.id))
        // 那一颗换成回执行（带回执 id ⇒ 有「撤销」）。
        #expect(chat.turns.map(\.said) == ["咖啡额度 150"])
        guard case .stub(let stub)? = turn.blocks.first else {
            Issue.record("按了「好」之后没有回执行")
            return
        }
        #expect(stub.recordID == record.id)
        #expect(stub.style == .done)
        #expect(turn.blocks.count == 1)
        // 回执那一行：掌柜做的。
        let row = HistoryModel.row(record, now: MockupFixture.now, lang: "zh-Hans")
        #expect(row.tag == "掌柜")

        // 再说一次、按「算了」：不写、会话流那一轮换成「没办」。
        await bridge.submit("咖啡额度 200", router: router, context: w.ctx)
        guard case .keeperConfirm(let p2)? = router.sheet else {
            Issue.record("第二次没有开确认弹层")
            return
        }
        bridge.cancel(p2)
        #expect(chat.turns.map(\.said) == ["咖啡额度 150", "咖啡额度 200"])
        #expect(bridge.state(of: p2) == .cancelled)
        guard case .stub(let off)? = chat.turns.last?.blocks.first else {
            Issue.record("按了「算了」之后没有「没办」那一行")
            return
        }
        #expect(off.style == .off)
        #expect(chat.turns.last?.say?.text == KeeperChatCopy.declined(AppLanguage.current))   // 桥自己的话跟 App 的语言
        #expect(spy.calls == ["setLimit"])
        // 已经写成的那张不会被「算了」改回去。
        bridge.cancel(p)
        #expect(bridge.state(of: p) == .applied(recordID: record.id))
    }

    @Test func applyWithoutEngineFails() throws {
        let w = try KeeperScreensWorld()
        defer { w.tearDown() }
        let bridge = KeeperBridge(chat: KeeperChat())
        let p = Self.proposal(.setPower(1200))
        do {
            try bridge.apply(p, router: AppRouter(), context: w.ctx)
            Issue.record("没有掌柜引擎也写成了")
        } catch is KeeperNotWiredError {
        } catch {
            Issue.record("抛的不是 KeeperNotWiredError：\(error)")
        }
        #expect(bridge.state(of: p) == .failed(KeeperBridge.outLine))
    }

    // MARK: - 确认弹层崩溃的排查（U6-NOTES ⑥-2）

    /// 视图按值存 `KeeperProposal` 时确认弹层实拍必崩（AG 比较时把内存当 STSheet 读、或读环境的 key path 读到空指针）。
    /// 这里核一下 Swift 这一层：编译期的布局与运行时元数据（泛型里读 value witness）一致、枚举经过 Any 来回一趟不走样 ——
    /// 都对得上就说明不是编译器 / 运行时的布局分歧，崩在 SwiftUI 那一层（只能绕：视图里存引用盒子）。
    @Test func keeperValueLayoutsAgreeAtRuntime() {
        func runtime<T>(_: T.Type) -> [Int] { [MemoryLayout<T>.size, MemoryLayout<T>.stride, MemoryLayout<T>.alignment] }
        #expect(runtime(KeeperProposal.self) == [MemoryLayout<KeeperProposal>.size, MemoryLayout<KeeperProposal>.stride, MemoryLayout<KeeperProposal>.alignment])
        #expect(runtime(KeeperProposal.Kind.self) == [MemoryLayout<KeeperProposal.Kind>.size, MemoryLayout<KeeperProposal.Kind>.stride, MemoryLayout<KeeperProposal.Kind>.alignment])
        #expect(runtime(ReceiptPatch.self) == [MemoryLayout<ReceiptPatch>.size, MemoryLayout<ReceiptPatch>.stride, MemoryLayout<ReceiptPatch>.alignment])
        #expect(runtime(STSheet.self) == [MemoryLayout<STSheet>.size, MemoryLayout<STSheet>.stride, MemoryLayout<STSheet>.alignment])
        #expect(runtime(KeeperOutcome.self) == [MemoryLayout<KeeperOutcome>.size, MemoryLayout<KeeperOutcome>.stride, MemoryLayout<KeeperOutcome>.alignment])
        let patch = ReceiptPatch(amount: 26.8, date: Self.d(11, 23), note: "和同事", shopName: "Food", addStickers: [.tax], removeStickers: [.aa],
                                 warrantyUntil: nil)
        let kinds: [KeeperProposal.Kind] = [.edit(receiptID: UUID(), patch: patch), .delete(receiptID: UUID()), .setPower(1200),
                                            .removePower, .rule(merchant: "Pret", shop: "Coffee"), .sticker(receiptID: UUID(), add: .warranty),
                                            .setLimit(shop: "Coffee", amount: 150), .batch(count: 3, token: "t")]
        for k in kinds {
            let sheet = STSheet.keeperConfirm(Self.proposal(k))
            let boxed: Any = sheet
            #expect((boxed as? STSheet) == sheet)
            let opt: STSheet? = sheet
            #expect(opt == sheet)
            #expect(opt != nil)
        }
    }

    @Test func injectedTurnsDoNotScroll() throws {
        let w = try KeeperScreensWorld()
        defer { w.tearDown() }
        let t = KeeperChat.shared.begin(said: "这个月咖啡喝了多少", at: Self.d(11, 24, 14, 6), scrollsIntoView: false)
        t.say = KeeperSay("好")
        #expect(!t.scrollsIntoView)
        #expect(KeeperChat.shared.turns.count == 1)
        KeeperChat.shared.reset()
        #expect(KeeperChat.shared.isEmpty)
    }
}
