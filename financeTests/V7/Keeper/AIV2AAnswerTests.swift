//
//  AIV2AAnswerTests.swift
//  financeTests · v7 AI 接口批 · V2A —— 聊天卡的内容对稿图（15 / 84）
//
//  · `AIV2AAnswerTests`：15 屏「这个月咖啡喝了多少」那一轮 —— 掌柜那句（`KeeperCopy.answerSay`，每一段缺一样时长什么样）、
//    卡上那句 / 口径小字 /「去咖啡铺 ›」（`KeeperChatMapper.answerParts`）、第二颗贴纸的先后（设了电力先问电力），
//    以及同一个函数的别的问法（上个月、点商户、不分店）从引擎出来读着通不通、数和卡上对不对。
//  · `AIV2AIOUNoteTests`：84 屏欠条行的小字（`KeeperIOUNote`）—— 只去「把标签再说一遍」的那一段，不该去的不去。
//  库：内存库 + 稿图数据集（`KeeperWorld`），时间显式传 `MockupFixture.now`。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIV2AAnswerTests {

    private func afterEntry(lang: String = "zh-Hans", power: Bool = false) throws -> KeeperWorld {
        let w = try KeeperWorld(lang: lang)
        try MockupFixture.seedAfterKeeperEntry(context: w.context, lang: lang)
        if power { try MockupFixture.seedPowerPlan(context: w.context) }
        return w
    }

    private func coffeeID(_ w: KeeperWorld) -> UUID? {
        KeeperFacts.shop(named: "Coffee", context: w.context)?.id
    }

    // MARK: - 掌柜那句：每一段有才说（纯函数）

    private func say(_ lang: String, subject: String? = "咖啡", period: LedgerQueryPeriod = .thisPeriod, total: Double = 73.80,
                     count: Int = 10, delta: Double? = 6, billingDay: Int = 1, limit: Double? = 120, left: Double? = 46.20) -> String {
        KeeperCopy.answerSay(subject: subject, period: period, total: total, count: count, delta: delta, billingDay: billingDay,
                             limit: limit, left: left, code: "GBP", lang)
    }

    @Test func sayChineseEachPartOnlyWhenThere() {
        // 稿图 15 原句（screens.html）
        #expect(say("zh-Hans") == "这个月咖啡 £73.80，10 次，比上月同期多 £6；额度还剩 £46.20。")
        // 没有上期可比
        #expect(say("zh-Hans", delta: nil) == "这个月咖啡 £73.80，10 次；额度还剩 £46.20。")
        // 这家店没定额度
        #expect(say("zh-Hans", limit: nil, left: nil) == "这个月咖啡 £73.80，10 次，比上月同期多 £6。")
        // 两样都没有
        #expect(say("zh-Hans", delta: nil, limit: nil, left: nil) == "这个月咖啡 £73.80，10 次。")
        // 比上期少 / 差不多（比上期取整）
        #expect(say("zh-Hans", delta: -6.4) == "这个月咖啡 £73.80，10 次，比上月同期少 £6；额度还剩 £46.20。")
        #expect(say("zh-Hans", delta: 0.3) == "这个月咖啡 £73.80，10 次，和上月同期差不多；额度还剩 £46.20。")
        // 额度刚好用完 / 多出
        #expect(say("zh-Hans", total: 120, count: 11, left: 0) == "这个月咖啡 £120.00，11 次，比上月同期多 £6；额度 £120 用完了。")
        #expect(say("zh-Hans", total: 133.80, count: 12, delta: nil, left: -13.80) == "这个月咖啡 £133.80，12 次；额度 £120 用完了，多出 £13.80。")
        // 不分店：数「张」
        #expect(say("zh-Hans", subject: nil, total: 2129.79, count: 87, delta: 118, limit: nil, left: nil)
                == "这个月一共 £2,129.79，87 张，比上月同期多 £118。")
        // 过完的时段（不比上期、不说额度：引擎只给本期算这两样）
        #expect(say("zh-Hans", subject: "星巴克", period: .lastPeriod, total: 60, count: 15, delta: nil, limit: nil, left: nil)
                == "上个月星巴克 £60.00，15 次。")
        // 拉丁名字两边留空格
        #expect(say("zh-Hans", subject: "Tesco", period: .thisYear, total: 1063.93, count: 39, delta: nil, limit: nil, left: nil)
                == "今年 Tesco £1,063.93，39 次。")
        // 一张都没有：不说次数；有可比、有额度照说
        #expect(say("zh-Hans", total: 0, count: 0, delta: -40, left: 120) == "这个月咖啡一张都没有，比上月同期少 £40；额度还剩 £120.00。")
        // 结账日不是 1 号：按期说
        #expect(say("zh-Hans", billingDay: 20) == "这一期咖啡 £73.80，10 次，比上期同期多 £6；额度还剩 £46.20。")
        // 全部
        #expect(say("zh-Hans", period: .allTime, total: 1234.5, count: 120, delta: nil, limit: nil, left: nil) == "咖啡到现在一共 £1,234.50，120 次。")
        #expect(say("zh-Hans", subject: nil, period: .allTime, total: 1234.5, count: 120, delta: nil, limit: nil, left: nil) == "到现在一共 £1,234.50，120 张。")
        #expect(say("zh-Hans", period: .allTime, total: 0, count: 0, delta: nil, limit: nil, left: nil) == "咖啡还一张都没有。")
    }

    @Test func sayEnglishEachPartOnlyWhenThere() {
        // 稿图 15 原句（i18n-en-4.js）
        #expect(say("en", subject: "Coffee") == "Coffee this month is £73.80, 10 visits, £6 more than this time last month; £46.20 of the limit left.")
        #expect(say("en", subject: "Coffee", delta: nil) == "Coffee this month is £73.80, 10 visits; £46.20 of the limit left.")
        #expect(say("en", subject: "Coffee", limit: nil, left: nil) == "Coffee this month is £73.80, 10 visits, £6 more than this time last month.")
        #expect(say("en", subject: "Coffee", delta: nil, limit: nil, left: nil) == "Coffee this month is £73.80, 10 visits.")
        #expect(say("en", subject: "Coffee", delta: -6.4) == "Coffee this month is £73.80, 10 visits, £6 less than this time last month; £46.20 of the limit left.")
        #expect(say("en", subject: "Coffee", delta: 0.3) == "Coffee this month is £73.80, 10 visits, about the same as this time last month; £46.20 of the limit left.")
        #expect(say("en", subject: "Coffee", total: 120, count: 11, left: 0)
                == "Coffee this month is £120.00, 11 visits, £6 more than this time last month; the £120 limit is used up.")
        #expect(say("en", subject: "Coffee", total: 133.80, count: 12, delta: nil, left: -13.80)
                == "Coffee this month is £133.80, 12 visits; the £120 limit is used up, £13.80 over.")
        #expect(say("en", subject: nil, total: 2129.79, count: 87, delta: 118, limit: nil, left: nil)
                == "Spending this month is £2,129.79, 87 receipts, £118 more than this time last month.")
        // 过完的时段用过去时
        #expect(say("en", subject: "Starbucks", period: .lastPeriod, total: 60, count: 15, delta: nil, limit: nil, left: nil)
                == "Starbucks last month was £60.00, 15 visits.")
        #expect(say("en", subject: "Tesco", period: .thisYear, total: 1063.93, count: 39, delta: nil, limit: nil, left: nil)
                == "Tesco this year is £1,063.93, 39 visits.")
        #expect(say("en", subject: "Coffee", total: 0, count: 0, delta: -40, left: 120)
                == "Nothing for Coffee this month, £40 less than this time last month; £120.00 of the limit left.")
        #expect(say("en", subject: "Coffee", billingDay: 20)
                == "Coffee this period is £73.80, 10 visits, £6 more than this time last period; £46.20 of the limit left.")
        #expect(say("en", subject: "Coffee", period: .allTime, total: 1234.5, count: 120, delta: nil, limit: nil, left: nil)
                == "Coffee so far is £1,234.50, 120 visits.")
        #expect(say("en", subject: nil, period: .allTime, total: 1234.5, count: 120, delta: nil, limit: nil, left: nil)
                == "Spending so far is £1,234.50, 120 receipts.")
        #expect(say("en", subject: "Coffee", period: .allTime, total: 0, count: 0, delta: nil, limit: nil, left: nil) == "Nothing for Coffee yet.")
        #expect(say("en", subject: "Coffee", period: .today, total: 4.60, count: 1, delta: nil, limit: nil, left: nil) == "Coffee today is £4.60, 1 visit.")
    }

    // MARK: - 卡上：「10 张 · 星巴克 7 张」、口径、「去咖啡铺 ›」（映射，纯函数）

    @Test func cardShowsEachPieceOnlyWhenGiven() {
        let ids = (0..<10).map { _ in UUID() }
        let shopID = UUID()
        let full = KeeperAnswer(k: "COFFEE · 11 月到今天", big: "£73.80", text: "事实句（不上屏）", receiptIDs: ids,
                                chips: ["上个月呢", "电力还剩多少", "额度改成 £150"],
                                say: "这个月咖啡 £73.80，10 次，比上月同期多 £6；额度还剩 £46.20。", count: 10,
                                top: KeeperAnswerTop(name: "星巴克", count: 7), note: "只算店里的小票，退款抵减",
                                shop: KeeperAnswerShop(id: shopID, name: "咖啡"))
        let p = KeeperChatMapper.answerParts(full, lang: "zh-Hans")
        #expect(p.say == KeeperSay("这个月咖啡 £73.80，10 次，比上月同期多 £6；额度还剩 £46.20。"))
        #expect(p.card.text == KeeperSay("10 张 · 星巴克 7 张", bold: ["10 张"]))
        #expect(p.card.note == "只算店里的小票，退款抵减")
        #expect(p.card.more == KeeperCardLink("去咖啡铺 ›", .route(.shop(shopID), channel: .street)))
        #expect(p.card.k == "COFFEE · 11 月到今天")
        #expect(p.card.big == "£73.80")
        #expect(p.card.receiptIDs == ids)
        #expect(p.card.chips.map(\.title) == ["上个月呢", "电力还剩多少", "额度改成 £150"])
        #expect(p.card.chips.map(\.lime) == [false, false, true])

        // 没有突出的一家：只印「10 张」；不是问店：没有右边那颗；没有口径：不印小字
        var bare = full
        bare.top = nil
        bare.shop = nil
        bare.note = nil
        let b = KeeperChatMapper.answerParts(bare, lang: "zh-Hans")
        #expect(b.card.text == KeeperSay("10 张", bold: ["10 张"]))
        #expect(b.card.more == nil)
        #expect(b.card.note == nil)
        #expect(b.say == p.say)

        // 英文（i18n-en-1.js「# 张」/ i18n-en-4.js「· 星巴克 # 张」「去咖啡铺 ›」）
        var en = full
        en.top = KeeperAnswerTop(name: "Starbucks", count: 7)
        en.shop = KeeperAnswerShop(id: shopID, name: "Coffee")
        let e = KeeperChatMapper.answerParts(en, lang: "en")
        #expect(e.card.text == KeeperSay("10 receipts · 7 Starbucks", bold: ["10 receipts"]))
        #expect(e.card.more?.title == "To the Coffee shop ›")
        var one = en
        one.count = 1
        one.top = nil
        #expect(KeeperChatMapper.answerParts(one, lang: "en").card.text == KeeperSay("1 receipt", bold: ["1 receipt"]))

        // 一共几张按 `count`：引擎只带前 20 张的 id，51 张时卡底左边是「展开到 20 张」（不是「展开 · 还有 17 张」）
        var many = full
        many.count = 51
        many.receiptIDs = (0..<20).map { _ in UUID() }
        let m = KeeperChatMapper.answerParts(many, lang: "zh-Hans").card
        #expect(m.total == 51)
        #expect(KeeperCardFootCopy.left(listed: m.receiptIDs.count, total: m.total, expanded: false, lang: "zh-Hans") == "展开到 20 张")
        #expect(p.card.total == 10)                                                   // 15：10 张 →「展开 · 还有 7 张」
        #expect(KeeperCardFootCopy.left(listed: 10, total: p.card.total, expanded: false, lang: "zh-Hans") == "展开 · 还有 7 张")
    }

    @Test func shopLinkFollowsTheShopNameRule() {
        #expect(KeeperChatMapper.shopLink("咖啡", lang: "zh-Hans") == "去咖啡铺 ›")
        #expect(KeeperChatMapper.shopLink("宠物店", lang: "zh-Hans") == "去宠物店 ›")      // 已经以「店」结尾不再接「铺」（`ShopCopy.pu`）
        #expect(KeeperChatMapper.shopLink("Gym", lang: "en") == "To the Gym shop ›")
    }

    @Test func sanitizeCoversTheNewLines() {
        let a = KeeperAnswer(k: "K", big: nil, text: "t", receiptIDs: [], chips: [], say: "这个月超支 £5", count: 1, note: "又一句")
        guard case .answer(let out) = KeeperWords.sanitize(.answer(a)) else {
            Issue.record("sanitize 换了回法")
            return
        }
        #expect(out.say == "这个月多出 £5")
        #expect(out.note == "一句")
    }

    // MARK: - 引擎：15 屏那一问（稿图 15）

    @Test func coffeeThisMonthChineseLooksLikeTheMockup() async throws {
        let w = try afterEntry()
        let a = try #require(await w.say("这个月咖啡多少").answer)
        #expect(a.say == "这个月咖啡 £73.80，10 次，比上月同期多 £6；额度还剩 £46.20。")
        #expect(a.count == 10)
        #expect(a.top == KeeperAnswerTop(name: "星巴克", count: 7))
        #expect(a.note == "只算店里的小票，退款抵减")
        #expect(a.shop == coffeeID(w).map { KeeperAnswerShop(id: $0, name: "咖啡") })
        #expect(a.shop != nil)
        // 没设电力：第二颗是「只看星巴克」
        #expect(a.chips == ["上个月呢", "只看星巴克", "额度改成 £150"])
        // 卡：「**10 张** · 星巴克 7 张」+ 口径 +「去咖啡铺 ›」
        let card = KeeperChatMapper.answerParts(a, lang: "zh-Hans").card
        #expect(card.text == KeeperSay("10 张 · 星巴克 7 张", bold: ["10 张"]))
        #expect(card.more?.title == "去咖啡铺 ›")
        #expect(card.note == "只算店里的小票，退款抵减")
    }

    @Test func powerSetPutsPowerLeftSecond() async throws {
        let w = try afterEntry(power: true)
        let a = try #require(await w.say("这个月咖啡多少").answer)
        #expect(a.chips == ["上个月呢", "电力还剩多少", "额度改成 £150"])          // 稿图 15 的三颗
        #expect(a.say == "这个月咖啡 £73.80，10 次，比上月同期多 £6；额度还剩 £46.20。")  // 那句不因电力变
    }

    @Test func coffeeThisMonthEnglishLooksLikeTheMockup() async throws {
        let w = try afterEntry(lang: "en", power: true)
        let a = try #require(await w.say("how much coffee this month").answer)
        #expect(a.say == "Coffee this month is £73.80, 10 visits, £6 more than this time last month; £46.20 of the limit left.")
        #expect(a.top == KeeperAnswerTop(name: "Starbucks", count: 7))
        #expect(a.note == "Shop receipts only; refunds reduce it")
        #expect(a.shop?.name == "Coffee")
        #expect(a.chips == ["And last month?", "Power left?", "Set limit to £150"])
        let card = KeeperChatMapper.answerParts(a, lang: "en").card
        #expect(card.text == KeeperSay("10 receipts · 7 Starbucks", bold: ["10 receipts"]))
        #expect(card.more?.title == "To the Coffee shop ›")
    }

    // MARK: - 引擎：同一个函数的别的问法（逐个看过读着通、数和卡上一致）

    @Test func lastMonthFollowUpHasNoComparisonNorLimitLine() async throws {
        let w = try afterEntry()
        _ = await w.say("这个月咖啡多少")
        let a = try #require(await w.say("上个月呢").answer)
        // FIXTURE §2：10 月咖啡 £96.00 · 19 张（星巴克 15）；10 月东京那周还有日元的咖啡，另起一句、⛔ 不和英镑相加
        #expect(a.say == "上个月咖啡 £96.00，19 次。另有 ¥1,840，不和英镑相加。")
        #expect(a.big == "£96.00")
        #expect(a.count == 19)
        #expect(a.top == KeeperAnswerTop(name: "星巴克", count: 15))
        #expect(a.shop?.name == "咖啡")
        // 定了额度的店问上个月也给「额度改成」（原来给「这家店定个额度」）
        #expect(a.chips == ["这个月呢", "只看星巴克", "额度改成 £150"])
        // 英文同一问
        let en = try afterEntry(lang: "en")
        _ = await en.say("how much coffee this month")
        let b = try #require(await en.say("and last month?").answer)
        #expect(b.say == "Coffee last month was £96.00, 19 visits. Plus ¥1,840, kept apart from pounds.")
    }

    @Test func merchantAnswerHasNoTopNoShopLinkNoLimit() async throws {
        let w = try afterEntry()
        let a = try #require(await w.say("星巴克这个月").answer)
        #expect(a.top == nil)
        #expect(a.shop == nil)
        #expect(a.count == a.receiptIDs.count)
        let say = try #require(a.say)
        #expect(say.hasPrefix("这个月星巴克 \(a.big ?? "?")，\(a.count ?? -1) 次"))
        #expect(!say.contains("额度"))
        #expect(say == "这个月星巴克 £59.90，7 次，比上月同期多 £8。")
        #expect(KeeperChatMapper.answerParts(a, lang: "zh-Hans").card.more == nil)
        let en = try afterEntry(lang: "en")
        let b = try #require(await en.say("Starbucks this month").answer)
        #expect(b.say == "Starbucks this month is £59.90, 7 visits, £8 more than this time last month.")
    }

    @Test func wholeMonthAnswerCountsReceipts() async throws {
        let w = try afterEntry()
        let a = try #require(await w.say("这个月花了多少").answer)
        #expect(a.top == nil)
        #expect(a.shop == nil)
        let say = try #require(a.say)
        #expect(say.hasPrefix("这个月一共 \(a.big ?? "?")，\(a.count ?? -1) 张"))
        #expect(!say.contains("额度"))
        #expect(say == "这个月一共 £2,129.79，51 张，比上月同期多 £118。")
        let en = try afterEntry(lang: "en")
        let b = try #require(await en.say("how much did I spend this month").answer)
        let enSay = try #require(b.say)
        #expect(enSay.hasPrefix("Spending this month is \(b.big ?? "?"), \(b.count ?? -1) receipts"))
        #expect(enSay == "Spending this month is £2,129.79, 51 receipts, £118 more than this time last month.")
        // 别的时段：今年 / 今天
        let year = try #require(await w.say("今年咖啡多少").answer)
        #expect(year.say == "今年咖啡 £625.04，105 次。另有 ¥1,840，不和英镑相加。")
        let today = try #require(await w.say("今天花了多少").answer)
        #expect(today.say == "今天一共 £81.50，4 张。")                  // UI-SPEC §4：记了星巴克 32 之后今天 £81.50 · 4 张
        let enYear = try #require(await en.say("how much coffee this year").answer)
        #expect(enYear.say == "Coffee this year is £625.04, 105 visits. Plus ¥1,840, kept apart from pounds.")
        let enToday = try #require(await en.say("how much did I spend today").answer)
        #expect(enToday.say == "Spending today is £81.50, 4 receipts.")
        let lastMonth = try #require(await w.say("上个月花了多少").answer)
        #expect(lastMonth.say == "上个月一共 £2,140.00，84 张。另有 ¥58,900，不和英镑相加。")   // = 10 月月结单 £2,140 · 84 张（AIB3：手写的 86 是稿图数据）+ 东京那周
        let enLastMonth = try #require(await en.say("how much did I spend last month").answer)
        #expect(enLastMonth.say == "Spending last month was £2,140.00, 84 receipts. Plus ¥58,900, kept apart from pounds.")
    }
}

// MARK: - 84 欠条行的小字

@Suite(.v7Serial) @MainActor
struct AIV2AIOUNoteTests {

    private func t(_ note: String?, _ kind: IOURow.Kind) -> String? { KeeperIOUNote.trimmed(note, kind: kind) }

    @Test func stripsOnlyTheSegmentThatRepeatsTheTag() {
        // 稿图 84 的两行
        #expect(t("借给他的 · 说月底还", .lent) == "说月底还")
        #expect(t("Nando's 晚饭 · 四人平分", .split) == "Nando's 晚饭")
        #expect(t("Lent · back by month end, he says", .lent) == "back by month end, he says")
        #expect(t("Nando's dinner · split four ways", .split) == "Nando's dinner")
        // 复述的那段在后面 / 中间
        #expect(t("说月底还 · 借出", .lent) == "说月底还")
        #expect(t("Nando's 晚饭 · AA · 转账给我", .split) == "Nando's 晚饭 · 转账给我")
        #expect(t("借的 · 下月发工资还", .borrowed) == "下月发工资还")
        #expect(t("Borrowed · for the deposit", .borrowed) == "for the deposit")
        // 各类认的几种写法（整段）
        #expect(t("借给她的", .lent) == nil)
        #expect(t("借出", .lent) == nil)
        #expect(t("lent", .lent) == nil)
        #expect(t("4 人平分", .split) == nil)
        #expect(t("4人均摊", .split) == nil)
        #expect(t("两人平分", .split) == nil)
        #expect(t("均摊", .split) == nil)
        #expect(t("AA", .split) == nil)
        #expect(t("aa 制", .split) == nil)
        #expect(t("split 3 ways", .split) == nil)
        #expect(t("Split Two Ways", .split) == nil)
        #expect(t("借入", .borrowed) == nil)
        #expect(t("借的", .borrowed) == nil)
        #expect(t("borrowed", .borrowed) == nil)
        // 去完一段都不剩 = 不印
        #expect(t("四人平分 · AA", .split) == nil)
        #expect(t(nil, .lent) == nil)
        #expect(t("   ", .lent) == nil)
    }

    @Test func leavesEverythingElseAlone() {
        // 用户自己写的别的备注原样
        #expect(t("说月底还", .lent) == "说月底还")
        #expect(t("借出去买菜", .lent) == "借出去买菜")
        #expect(t("借给小王的", .lent) == "借给小王的")
        #expect(t("Lent money for rent", .lent) == "Lent money for rent")
        #expect(t("AA 晚饭", .split) == "AA 晚饭")
        #expect(t("平分了", .split) == "平分了")
        #expect(t("均摊了", .split) == "均摊了")
        #expect(t("四人平分的饭钱", .split) == "四人平分的饭钱")
        #expect(t("split the bill", .split) == "split the bill")
        #expect(t("split evenly", .split) == "split evenly")
        #expect(t("借的钱", .borrowed) == "借的钱")
        // 种类对不上的不去
        #expect(t("借的", .lent) == "借的")
        #expect(t("借出", .borrowed) == "借出")
        #expect(t("四人平分", .lent) == "四人平分")
        #expect(t("Lent", .split) == "Lent")
        // 报销不走这条规矩
        #expect(t("出差", .claim) == "出差")
        #expect(t("借出 · 出差", .claim) == "借出 · 出差")
        // 没按「 · 」分段的整条当一段（不拆）
        #expect(t("借出·说月底还", .lent) == "借出·说月底还")
        // 多余的空白收掉
        #expect(t("  说月底还  ", .lent) == "说月底还")
    }

    /// M3：稿图 0a10f38d 的 20 / 84 —— 同一张欠条，钱庄页印整条「借给小李的 · 说月底还」，聊天卡只印「说月底还」（F7-31 写名字之后）。
    /// 只认这一行自己的名字：备注里写的是别人的名字、或者没给名字，照旧原样。
    @Test func stripsLentToThisRowsName() {
        #expect(KeeperIOUNote.trimmed("借给小李的 · 说月底还", kind: .lent, who: "小李") == "说月底还")
        #expect(KeeperIOUNote.trimmed("Lent to Li · back by month end", kind: .lent, who: "Li") == "back by month end")
        #expect(KeeperIOUNote.trimmed("lent to li", kind: .lent, who: "Li") == nil)
        #expect(KeeperIOUNote.trimmed("借给小王的 · 说月底还", kind: .lent, who: "小李") == "借给小王的 · 说月底还")
        #expect(KeeperIOUNote.trimmed("借给小李的 · 说月底还", kind: .lent) == "借给小李的 · 说月底还")
        #expect(KeeperIOUNote.trimmed("借给小李的", kind: .borrowed, who: "小李") == "借给小李的")
        #expect(KeeperIOUNote.trimmed("借给他的 · 说月底还", kind: .lent, who: "小李") == "说月底还")   // 原来认的照认
    }

    @Test func claimLineIsWhereFromAndWaiting() {
        #expect(KeeperIOUNote.claimSub(merchant: "Uber", note: "出差", settled: false, lang: "zh-Hans") == "Uber 出差 · 等打款")
        #expect(KeeperIOUNote.claimSub(merchant: "Uber", note: "work trip", settled: false, lang: "en") == "Uber work trip · awaiting payment")
        #expect(KeeperIOUNote.claimSub(merchant: "Uber", note: "出差", settled: true, lang: "zh-Hans") == "Uber 出差 · 报销到账")
        #expect(KeeperIOUNote.claimSub(merchant: "Uber", note: nil, settled: false, lang: "zh-Hans") == "Uber · 等打款")
        #expect(KeeperIOUNote.claimSub(merchant: " ", note: "", settled: false, lang: "en") == "awaiting payment")
    }
}
