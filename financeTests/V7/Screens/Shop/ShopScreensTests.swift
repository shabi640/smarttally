//
//  ShopScreensTests.swift
//  financeTests · v7 U5 店（12 / 13 / 24 / 29 / 30 / 32 / 33 / 34 / 36 / 41）的纯逻辑
//
//  · 30 / 34 的后果单子（`ShopConsequences.forMerge / forClose`）：行、顺序、数字，中英两份（对夹具 + 纯函数各种组合）；
//  · 41 常用额度芯片（`LimitChips`）与金额框（`LimitDraft`）；
//  · 36 拖着排的顺序（`ShopReorder`）+ 落到 `ShopsEngine.reorder` 之后街上的顺序；
//  · 12 / 13 店页的数（`ShopPageModel`）、29 每一行的小字（`ShopsPageModel`）；
//  · U5 补的引擎方法：关店连额度作废 + 规则改指向（一次撤销全回来）、默认「并进这家」；
//  · 24 GUESS 拆词 / 默认 PLACE、32 改名写回默认名、金额写法。
//  数据：稿图数据集（MockupFixture，2026-11-24 09:41、结账日 1 号、GBP）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

// MARK: - 世界

@MainActor
final class U5World {
    let container: ModelContainer
    let ctx: ModelContext

    private let savedNow: () -> Date
    private let savedBillingDay: Int
    private let savedHome: String
    private let savedFirstOpen: Date?
    private let savedLang: String?

    init(lang: String = "zh-Hans", afterKeeper: Bool = false, power: Bool = false) throws {
        container = try SharedModelContainer.makeInMemoryContainer()
        ctx = ModelContext(container)
        savedNow = StreetClock.now
        savedBillingDay = StreetSettings.billingDay
        savedHome = StreetSettings.homeCurrency
        savedFirstOpen = StreetSettings.firstOpenAt
        savedLang = AppLanguage.testOverride
        let pinned = MockupFixture.now
        StreetClock.now = { pinned }
        StreetSettings.billingDay = 1
        StreetSettings.homeCurrency = "GBP"
        StreetSettings.firstOpenAt = MockupFixture.firstOpenAt
        AppLanguage.testOverride = lang
        StreetEvents.reset()
        try MockupFixture.seed(into: ctx, lang: lang)
        if afterKeeper { try MockupFixture.seedAfterKeeperEntry(context: ctx, lang: lang) }
        if power { try MockupFixture.seedPowerPlan(context: ctx) }
    }

    func tearDown() {
        StreetClock.now = savedNow
        StreetSettings.billingDay = savedBillingDay
        StreetSettings.homeCurrency = savedHome
        StreetSettings.firstOpenAt = savedFirstOpen
        AppLanguage.testOverride = savedLang
        StreetEvents.reset()
    }

    func shop(_ systemKey: String) throws -> TransactionCategory {
        try #require(ShopsEngine.allShops(context: ctx).first { $0.systemKey == systemKey })
    }

    var gym: TransactionCategory? { ShopsEngine.allShops(context: ctx).first { $0.isUserCreated && !$0.isClosed } }

    /// 这家店名下全部的小票（全部时间、全部币种，含退款）—— 合并会搬走 / 关店会留下的那些。
    func receiptCount(_ shop: TransactionCategory) -> Int {
        TransactionManager(context: ctx).shopReferences(to: shop.name, includeStatements: false).receipts.count
    }

    var rules: [CategoryRule] { (try? ctx.fetch(FetchDescriptor<CategoryRule>())) ?? [] }
}

@MainActor
@Suite(.v7Serial)
struct ShopScreensTests {

    // MARK: - 30 合并的单子

    @Test func mergeConsequencesFromFixtureZh() throws {
        let w = try U5World(lang: "zh-Hans", afterKeeper: true)
        defer { w.tearDown() }
        let coffee = try w.shop("coffee"), food = try w.shop("eat")
        let lines = ShopConsequences.forMerge(coffee, into: food, context: w.ctx, lang: "zh-Hans")
        #expect(lines.map(\.key) == ["小票", "这个月", "额度", "掌柜", "招牌", "目录 · 章"])
        let n = w.receiptCount(coffee)
        #expect(n >= 10)
        #expect(lines[0].value == "\(n) 张搬进吃饭铺，一张不丢")
        #expect(lines[1].value == "吃饭铺变成 £461.80 · 22 次")
        #expect(lines[2].value == "咖啡铺的 £120 作废；吃饭铺没定额度")
        #expect(lines[3].value == "以后「星巴克」「Pret」等 3 个商家归吃饭铺")
        #expect(lines[4].value == "咖啡铺关门，街上少一家")
        #expect(lines[5].value == "一个不动")
    }

    @Test func mergeConsequencesFromFixtureEn() throws {
        let w = try U5World(lang: "en", afterKeeper: true)
        defer { w.tearDown() }
        let coffee = try w.shop("coffee"), food = try w.shop("eat")
        let lines = ShopConsequences.forMerge(coffee, into: food, context: w.ctx, lang: "en")
        #expect(lines.map(\.key) == ["Receipts", "This month", "Limit", "Keeper", "Sign", "Catalog · stamps"])
        #expect(lines[0].value == "\(w.receiptCount(coffee)) move into Food, none lost")
        #expect(lines[1].value == "Food becomes £461.80 · 22 visits")
        #expect(lines[2].value == "Coffee's £120 is dropped; Food has no limit")
        #expect(lines[3].value == "\"Starbucks\", \"Pret\" and 1 more now go to Food")
        #expect(lines[4].value == "Coffee closes, one shop fewer on the street")
        #expect(lines[5].value == "untouched")
    }

    @Test func mergeConsequencesVariants() {
        // 两家都有额度 + 两条规则 + 一条账单
        let a = ShopConsequences.forMerge(source: "咖啡", target: "吃饭", receiptCount: 10, targetPeriodTotal: 400,
                                          targetPeriodVisits: 1, voidedLimit: 120, targetLimit: 150,
                                          merchants: ["星巴克", "Pret"], templateCount: 1, currency: "GBP", lang: "zh-Hans")
        #expect(a.map(\.key) == ["小票", "这个月", "额度", "掌柜", "账单", "招牌", "目录 · 章"])
        #expect(a[1].value == "吃饭铺变成 £400 · 1 次")
        #expect(a[2].value == "咖啡铺的 £120 作废；吃饭铺的 £150 照旧")
        #expect(a[3].value == "以后「星巴克」「Pret」归吃饭铺")
        #expect(a[4].value == "1 条以后打进吃饭铺")
        // 自己开的店（名字以「房」结尾不再接「铺」）、都没额度、没有规则
        let b = ShopConsequences.forMerge(source: "健身房", target: "玩乐", receiptCount: 2, targetPeriodTotal: 0,
                                          targetPeriodVisits: 0, voidedLimit: nil, targetLimit: nil,
                                          merchants: [], templateCount: 0, currency: "GBP", lang: "zh-Hans")
        #expect(b[0].value == "2 张搬进玩乐铺，一张不丢")
        #expect(b[2].value == "两家都没定额度")
        #expect(b[3].value == "没有要改指向的规则")
        #expect(b[4].value == "健身房关门，街上少一家")
        // 英文：一条规则用单数，源店没额度、目标有
        let c = ShopConsequences.forMerge(source: "Gym", target: "Fun", receiptCount: 1, targetPeriodTotal: 12.5,
                                          targetPeriodVisits: 1, voidedLimit: nil, targetLimit: 60,
                                          merchants: ["PureGym"], templateCount: 2, currency: "GBP", lang: "en")
        #expect(c[1].value == "Fun becomes £12.50 · 1 visit")
        #expect(c[2].value == "Gym had no limit; Fun keeps its £60")
        #expect(c[3].value == "\"PureGym\" now goes to Fun")
        #expect(c[4].value == "2 now print into Fun")
    }

    // MARK: - 34 关店的单子

    @Test func closeConsequencesFromFixture() throws {
        let w = try U5World(lang: "zh-Hans")
        defer { w.tearDown() }
        let coffee = try w.shop("coffee"), food = try w.shop("eat")
        let zh = ShopConsequences.forClose(coffee, redirectTo: food, context: w.ctx, lang: "zh-Hans")
        #expect(zh.map(\.key) == ["小票", "额度", "掌柜", "街上", "再开"])
        #expect(zh[0].value == "\(w.receiptCount(coffee)) 张留着，搜得到，月结单里还列")
        #expect(zh[1].value == "£120 作废")
        #expect(zh[2].value == "「星巴克」等 3 个商家以后归吃饭铺（可改）")
        #expect(zh[3].value == "少一家，6 个位置上的东西不动")
        #expect(zh[4].value == "设置 → 店 → 关掉的店，随时")
    }

    @Test func closeConsequencesFromFixtureEn() throws {
        // 商家名按夹具种下时的语言写（FIXTURE §0）：英文稿的规则是「Starbucks」
        let w = try U5World(lang: "en")
        defer { w.tearDown() }
        let coffee = try w.shop("coffee"), food = try w.shop("eat")
        let en = ShopConsequences.forClose(coffee, redirectTo: food, context: w.ctx, lang: "en")
        #expect(en.map(\.key) == ["Receipts", "Limit", "Keeper", "Street", "Reopen"])
        #expect(en[0].value == "\(w.receiptCount(coffee)) kept, searchable, still on statements")
        #expect(en[1].value == "£120 dropped")
        #expect(en[2].value == "\"Starbucks\" and 2 more go to Food from now on (changeable)")
        #expect(en[3].value == "one shop fewer; the 6 spots stay as they are")
        #expect(en[4].value == "Settings → Shops → Closed, any time")
    }

    @Test func closeConsequencesVariants() {
        // 没额度 ⇒ 没有额度那一行；有账单 ⇒ 多一行；一条规则
        let a = ShopConsequences.forClose(shop: "房子", receiptCount: 6, limit: nil, merchants: ["房租"],
                                          redirectTo: "其他", templateCount: 2, slots: 6, currency: "GBP", lang: "zh-Hans")
        #expect(a.map(\.key) == ["小票", "掌柜", "街上", "账单", "再开"])
        #expect(a[1].value == "「房租」以后归其他铺（可改）")
        #expect(a[3].value == "2 条照常打小票，记在房子铺里")
        // 没有规则 / 没有别的店可指
        let b = ShopConsequences.forClose(shop: "Gym", receiptCount: 0, limit: 60, merchants: [],
                                          redirectTo: nil, templateCount: 0, slots: 6, currency: "GBP", lang: "en")
        #expect(b[1].value == "£60 dropped")
        #expect(b[2].value == "no rules point here")
        let c = ShopConsequences.forClose(shop: "Gym", receiptCount: 0, limit: nil, merchants: ["PureGym"],
                                          redirectTo: nil, templateCount: 0, slots: 6, currency: "GBP", lang: "en")
        #expect(c[1].value == "\"PureGym\" gets guessed afresh")
    }

    // MARK: - 41 常用额度芯片 / 金额框

    @Test func limitChipsAroundCurrent() {
        // 稿图 41：现在 £120 ⇒ £100 / £120 · 现在 / £150 / £200
        #expect(LimitChips.amounts(current: 120) == [100, 120, 150, 200])
        // 不在「好记的数」上的额度：照样夹在中间
        #expect(LimitChips.amounts(current: 135) == [120, 135, 150, 200])
        // 没定额度：取不小于本月花销的好记的数（吃饭铺 £388 ⇒ 400）
        #expect(LimitChips.amounts(current: nil, hint: 388) == [300, 400, 500, 600])
        // 开新店：占位「比如 60 / 月」
        #expect(LimitChips.amounts(current: nil, hint: nil, fallback: 60) == [50, 60, 80, 100])
        // 进位到下一个十进位
        #expect(LimitChips.amounts(current: 1000) == [800, 1000, 1200, 1500])
        // 最小一档：下面没有，往上补三档
        #expect(LimitChips.amounts(current: 1) == [1, 1.2, 1.5, 2])
        #expect(LimitChips.niceCeil(388) == 400)
        #expect(LimitChips.niceCeil(120) == 120)
        #expect(LimitChips.above(150) == 200)
        #expect(LimitChips.below(100) == 80)
        #expect(LimitChips.label(120, current: 120, currency: "GBP", lang: "zh-Hans") == "£120 · 现在")
        #expect(LimitChips.label(120, current: 120, currency: "GBP", lang: "en") == "£120 · now")
        #expect(LimitChips.label(150, current: 120, currency: "GBP", lang: "zh-Hans") == "£150")
    }

    @Test func limitDraftEditing() {
        var d = ""
        for k: STNumPad.Key in [.digit(0), .digit(1), .digit(5), .digit(0)] { d = LimitDraft.apply(k, to: d, minorUnits: 2) }
        #expect(d == "150")                                    // 开头的 0 被下一个数字换掉
        d = LimitDraft.apply(.dot, to: d, minorUnits: 2)
        d = LimitDraft.apply(.digit(5), to: d, minorUnits: 2)
        d = LimitDraft.apply(.digit(5), to: d, minorUnits: 2)
        d = LimitDraft.apply(.digit(9), to: d, minorUnits: 2)  // 两位小数满了
        #expect(d == "150.55")
        d = LimitDraft.apply(.dot, to: d, minorUnits: 2)       // 第二个小数点不要
        #expect(d == "150.55")
        d = LimitDraft.apply(.delete, to: d, minorUnits: 2)
        #expect(d == "150.5")
        #expect(LimitDraft.apply(.dot, to: "", minorUnits: 2) == "0.")
        #expect(LimitDraft.apply(.dot, to: "1200", minorUnits: 0) == "1200")   // 日元没有小数
        #expect(LimitDraft.apply(.digit(1), to: "1234567", minorUnits: 2) == "1234567")
        #expect(LimitDraft.value("150") == 150)
        #expect(LimitDraft.value("0.") == nil)
        #expect(LimitDraft.value("") == nil)
        #expect(LimitDraft.display("1200") == "1,200")
        #expect(LimitDraft.display("1234567.5") == "1,234,567.5")
        #expect(LimitDraft.display("") == nil)
        #expect(LimitDraft.text(for: 120, minorUnits: 2) == "120")
        #expect(LimitDraft.text(for: 46.2, minorUnits: 2) == "46.2")
        #expect(LimitDraft.text(for: 46.25, minorUnits: 2) == "46.25")
    }

    /// 金额框左边：有符号的币种照旧「£ GBP / 月」，符号就是三字母代码的（越南盾）只印一次。
    @Test func limitBoxLabelPrintsTheCodeOnceWhenItIsTheSymbol() {
        #expect(LimitBoxLabel.text("GBP", lang: "zh-Hans") == "£ GBP / 月")
        #expect(LimitBoxLabel.text("GBP", lang: "en") == "£ GBP / month")
        #expect(LimitBoxLabel.text("KRW", lang: "en") == "₩ KRW / month")
        #expect(LimitBoxLabel.text("JPY", lang: "zh-Hans") == "¥ JPY / 月")
        #expect(LimitBoxLabel.text("VND", lang: "en") == "VND / month")
        #expect(LimitBoxLabel.text("VND", lang: "zh-Hans") == "VND / 月")
        #expect(LimitBoxLabel.text("CHF", lang: "en") == "CHF / month")
    }

    @Test func limitPurposeAllowsNone() {
        let id = UUID()
        #expect(LimitSheetPurpose.shopLimit(shopID: id).allowsNone(hasCurrent: true))
        #expect(!LimitSheetPurpose.shopLimit(shopID: id).allowsNone(hasCurrent: false))
        #expect(LimitSheetPurpose.newShopLimit(shopName: "健身", current: 60).allowsNone(hasCurrent: true))
        #expect(!LimitSheetPurpose.billAmount(billName: "房租", current: 1200).allowsNone(hasCurrent: true))
    }

    // MARK: - 36 拖着排

    @Test func reorderMoveAndTarget() {
        let ids = (0..<5).map { _ in UUID() }
        // 吃饭（第 3 个）拖到咖啡和日用之间（其余的店里第 1 个位置）
        let moved = ShopReorder.move(ids, id: ids[3], to: 1)
        #expect(moved == [ids[0], ids[3], ids[1], ids[2], ids[4]])
        #expect(ShopReorder.move(ids, id: ids[0], to: 99) == [ids[1], ids[2], ids[3], ids[4], ids[0]])
        #expect(ShopReorder.move(ids, id: ids[4], to: -3) == [ids[4], ids[0], ids[1], ids[2], ids[3]])
        // 每行 60 高：拖第 3 行往上 150 ⇒ 中心 210 − 150 = 60 ⇒ 落在第 0 行之后（插到 1）
        let frames: [(minY: CGFloat, maxY: CGFloat)] = (0..<5).map { (CGFloat($0) * 60, CGFloat($0) * 60 + 60) }
        #expect(ShopReorder.targetIndex(frames: frames, dragged: 3, centerY: 210 - 150) == 1)
        #expect(ShopReorder.targetIndex(frames: frames, dragged: 3, centerY: 210) == 3)      // 没动 = 原位
        #expect(ShopReorder.targetIndex(frames: frames, dragged: 0, centerY: 999) == 4)
    }

    @Test func reorderLandsOnTheStreet() throws {
        let w = try U5World()
        defer { w.tearDown() }
        let before = ShopsPageModel.load(context: w.ctx).open.map(\.id)
        let eat = try w.shop("eat")
        let order = ShopReorder.move(before, id: eat.id, to: 1)
        try ShopsEngine.reorder(order, context: w.ctx)
        let after = StreetEngine.shops(currency: "GBP", context: w.ctx).map(\.category.id)
        #expect(after == order)
        #expect(after[1] == eat.id)
    }

    // MARK: - 12 / 13 店页的数

    @Test func shopPageFood() throws {
        let w = try U5World(lang: "zh-Hans", power: true)
        defer { w.tearDown() }
        let food = try w.shop("eat")
        let m = try #require(ShopPageModel.load(shopID: food.id, context: w.ctx, lang: "zh-Hans"))
        #expect(m.name == "吃饭")
        #expect(abs(m.total - 388) < 0.001)
        #expect(m.visits == 12)
        #expect(m.receipts.count == 12)
        #expect(ShopMoney.average(m.average ?? 0, "GBP") == "£32")
        #expect(abs((m.lastSamePeriod ?? 0) - 402) < 0.001)
        #expect(m.periodLabel == "11 月")
        #expect(m.limit == nil)
        #expect(abs((m.powerLeft ?? 0) - 318.20) < 0.001)
        #expect(m.regulars.map(\.name) == ["Nando's", "Pret", "楼下面馆", "Deliveroo", "Wagamama"])
        #expect(m.regulars.map(\.count) == ["4", "3", "2", "2", "1"])
        #expect(m.receipts.first?.merchant == "Nando's")
        #expect(m.receipts.first?.isLate == true)
    }

    @Test func shopPageCoffeeWithLimit() throws {
        let w = try U5World(lang: "zh-Hans", afterKeeper: true)
        defer { w.tearDown() }
        let coffee = try w.shop("coffee")
        let m = try #require(ShopPageModel.load(shopID: coffee.id, context: w.ctx, lang: "zh-Hans"))
        #expect(abs(m.total - 73.80) < 0.001)
        #expect(m.visits == 10)
        #expect(ShopMoney.average(m.average ?? 0, "GBP") == "£7.4")
        #expect(ShopMoney.trimmed(m.total, "GBP") == "£73.80")
        let l = try #require(m.limit)
        #expect(l.amount == 120)
        #expect(abs(l.left - 46.20) < 0.001)
        #expect(l.daysLeft == 6)
        #expect(l.segmentsOn == 8)
        #expect(l.state == .normal)
        #expect(abs((m.lastSamePeriod ?? 0) - 68) < 0.001)
        #expect(m.powerLeft == nil)
        #expect(m.regulars.map(\.name) == ["星巴克", "Pret", "Costa"])
        #expect(m.regulars.map(\.count) == ["7", "2", "1"])
    }

    // MARK: - 29 每一行的小字

    @Test func shopsPageRowsZh() throws {
        let w = try U5World(lang: "zh-Hans")
        defer { w.tearDown() }
        let m = ShopsPageModel.load(context: w.ctx, lang: "zh-Hans")
        let small = Dictionary(uniqueKeysWithValues: m.open.map { ($0.name, $0.small) })
        #expect(m.open.count == 10)
        #expect(m.open.prefix(4).map(\.name) == ["咖啡", "日用", "出行", "吃饭"])
        #expect(small["咖啡"] == "9 次 · £42 · 额度 £120")
        #expect(small["日用"] == "8 次 · £226")
        #expect(small["出行"] == "15 次 · £88")
        #expect(small["吃饭"] == "12 次 · £388")
        #expect(small["买买"] == "3 次 · £138 · 额度 £150")
        #expect(small["玩乐"] == "本月还没来过")
        #expect(small["健身"] == "本月还没来过 · 自己开的")
        #expect(small["房子"] == "固定账单 · 自动")
        #expect(small["订阅"] == "固定账单 · 自动")
        #expect(m.closed.map(\.name) == ["宠物"])
        #expect(m.closed.first?.small == "9 月关的 · 3 张小票还在 · 搜得到")
    }

    @Test func shopsPageRowsEn() throws {
        let w = try U5World(lang: "en")
        defer { w.tearDown() }
        let m = ShopsPageModel.load(context: w.ctx, lang: "en")
        let small = Dictionary(uniqueKeysWithValues: m.open.map { ($0.name, $0.small) })
        #expect(small["Coffee"] == "9 visits · £42 · limit £120")
        #expect(small["Fun"] == "not yet this month")
        #expect(small["Gym"] == "not yet this month · yours")
        #expect(small["Home"] == "fixed bills · auto")
        #expect(m.closed.first?.small == "closed Sep · 3 receipts kept · searchable")
    }

    // MARK: - U5 补的引擎方法

    @Test func closeShopVoidsLimitRedirectsRulesAndUndoes() throws {
        let w = try U5World()
        defer { w.tearDown() }
        let coffee = try w.shop("coffee"), food = try w.shop("eat")
        let coffeeRules = w.rules.filter { $0.category == "Coffee" }
        #expect(coffeeRules.count == 3)
        let record = try ShopsEngine.closeShop(coffee, voidLimit: true, redirectRulesTo: food, context: w.ctx)
        #expect(record.changeKind == .closeShop)
        #expect(coffee.isClosed)
        #expect(coffee.monthlyLimit == nil)
        #expect(w.rules.filter { $0.category == "Coffee" }.isEmpty)
        #expect(w.rules.filter { $0.category == "Food" }.count == 3 + 3)
        #expect(!StreetEngine.shops(currency: "GBP", context: w.ctx).contains { $0.category.id == coffee.id })
        try HistoryEngine.undo(record, context: w.ctx)
        let back = try w.shop("coffee")
        #expect(!back.isClosed)
        #expect(back.monthlyLimit == 120)
        #expect(w.rules.filter { $0.category == "Coffee" }.count == 3)
        #expect(w.rules.filter { $0.category == "Food" }.count == 3)
    }

    @Test func closeShopWithoutTargetKeepsRules() throws {
        let w = try U5World()
        defer { w.tearDown() }
        let coffee = try w.shop("coffee")
        try ShopsEngine.closeShop(coffee, voidLimit: false, redirectRulesTo: nil, context: w.ctx)
        #expect(coffee.isClosed)
        #expect(coffee.monthlyLimit == 120)
        #expect(w.rules.filter { $0.category == "Coffee" }.count == 3)
        #expect(throws: ShopsEngine.ShopError.alreadyClosed) {
            try ShopsEngine.closeShop(coffee, redirectRulesTo: nil, context: w.ctx)
        }
    }

    @Test func suggestedTargetSharesMerchants() throws {
        let w = try U5World()
        defer { w.tearDown() }
        let coffee = try w.shop("coffee"), food = try w.shop("eat")
        // 咖啡铺和吃饭铺都去过 Pret ⇒ 吃饭铺（稿图 30 / 33 / 34）
        #expect(ShopsEngine.suggestedTarget(for: coffee, context: w.ctx)?.id == food.id)
        // 玩乐本月一张都没有、也没有共有商家 ⇒ 本期金额最多的非固定账单店（吃饭 £388）
        let play = try w.shop("play")
        #expect(ShopsEngine.suggestedTarget(for: play, context: w.ctx)?.id == food.id)
    }

    // MARK: - 24 / 32 的小判定

    @Test func newShopGuessWordsAndPlace() throws {
        #expect(NewShopPage.words("健身房、PureGym, gym；健身房 ，") == ["健身房", "PureGym", "gym"])
        #expect(NewShopPage.words("  ") == [])
        let w = try U5World()
        defer { w.tearDown() }
        let rows = ShopsPageModel.load(context: w.ctx).open
        let gym = try #require(w.gym)
        // 夹具：最后一家不是固定账单、不是「其他」的店 = 健身
        #expect(NewShopPage.defaultPlace(rows, shops: ShopsEngine.openShops(context: w.ctx)) == gym.id)
        // 没有健身的时候（24 稿图那一刻）= 玩乐
        let withoutGym = rows.filter { $0.id != gym.id }
        let play = try w.shop("play")
        #expect(NewShopPage.defaultPlace(withoutGym, shops: ShopsEngine.openShops(context: w.ctx)) == play.id)
    }

    @Test func renameWritesDefaultNamesBackAsCanonical() throws {
        let w = try U5World()
        defer { w.tearDown() }
        let coffee = try w.shop("coffee")
        #expect(RenameSheet.storedName(for: "咖啡", shop: coffee) == "Coffee")
        #expect(RenameSheet.storedName(for: "coffee", shop: coffee) == "Coffee")
        #expect(RenameSheet.storedName(for: "咖啡馆", shop: coffee) == "咖啡馆")
        let gym = try #require(w.gym)
        #expect(RenameSheet.storedName(for: "健身", shop: gym) == "健身")
    }

    // MARK: - 金额写法

    @Test func moneyText() {
        #expect(ShopMoney.trimmed(388, "GBP") == "£388")
        #expect(ShopMoney.trimmed(73.8, "GBP") == "£73.80")
        #expect(ShopMoney.average(388.0 / 12, "GBP") == "£32")
        #expect(ShopMoney.average(73.8 / 10, "GBP") == "£7.4")
        #expect(ShopMoney.average(7.0, "GBP") == "£7")
        #expect(ShopMoney.average(1180, "JPY") == "¥1,180")
        #expect(ShopMoney.number(24.5, "GBP") == "24.50")
        #expect(ShopMoney.number(-35, "GBP") == "35.00")
        #expect(ShopMoney.number(1180, "JPY") == "1,180")
        #expect(ShopsPageModel.closedLine(closedAt: nil, receipts: 1, lang: "en") == "1 receipt kept · searchable")
    }
}
