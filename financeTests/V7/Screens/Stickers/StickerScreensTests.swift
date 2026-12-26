//
//  StickerScreensTests.swift
//  financeTests · v7 屏幕组 U10（鞋盒与保修柜：65 / 66 / 67 / 68）
//
//  两类：
//  · 纯函数（不碰库）：税年标签与区间文案、导出单子、保修「还有多久」与橙色阈值、保到芯片 → 日期、常写报税备注。
//  · 稿图数据集（内存库 + `MockupFixture`，时钟钉在 2026-11-24 09:41、GBP）：65 黑块 / 按店小计 / 露 5 行 + 小计、66 副标题与范围、
//    67 六行逐行、68 副标题与字段、保存只传变了的格（没变不记回执）、放回保修柜、报税备注写进小票。
//  全局状态（StreetClock / StreetSettings / StreetEvents）每条测试自己设、自己还原；套件挂 `.v7Serial`。
//

import Testing
import Foundation
import SwiftData
@testable import finance

/// 一份种好稿图数据的内存库 + 钉死的时钟 / 设置（用完 `tearDown` 还原）。
@MainActor
private final class StickerWorld {
    let container: ModelContainer
    let ctx: ModelContext
    private let savedNow: () -> Date
    private let savedHome: String
    private let savedBillingDay: Int

    init(lang: String = "zh-Hans", seed: Bool = true) throws {
        container = try SharedModelContainer.makeInMemoryContainer()
        ctx = ModelContext(container)
        savedNow = StreetClock.now
        savedHome = StreetSettings.homeCurrency
        savedBillingDay = StreetSettings.billingDay
        let pinned = MockupFixture.now
        StreetClock.now = { pinned }
        StreetSettings.homeCurrency = "GBP"
        StreetSettings.billingDay = 1
        if seed { try MockupFixture.seed(into: ctx, lang: lang) }
    }

    func tearDown() {
        StreetClock.now = savedNow
        StreetSettings.homeCurrency = savedHome
        StreetSettings.billingDay = savedBillingDay
        StreetEvents.reset()
    }

    func warranty(_ id: UUID) throws -> WarrantyItem {
        try #require(StickerEngine.warranty(id: id, context: ctx))
    }

    func historyCount() -> Int {
        (try? ctx.fetchCount(FetchDescriptor<ChangeRecord>())) ?? 0
    }
}

@Suite(.v7Serial)
@MainActor
struct StickerScreensTests {

    private static func d(_ y: Int, _ m: Int, _ day: Int, _ h: Int = 12, _ min: Int = 0) -> Date {
        MockupFixture.date(y, m, day, h, min)
    }

    private static let now = MockupFixture.date(2026, 11, 24, 9, 41)

    // MARK: - 税年标签与区间文案

    @Test func taxYearLabelsAndSpans() {
        #expect(StickerCopy.yearLabel(2026) == "2026 / 27")
        #expect(StickerCopy.yearLabel(2099) == "2099 / 00")
        #expect(StickerCopy.taxKey(2026, lang: "zh-Hans") == "TAX · 2026 / 27 税年")
        #expect(StickerCopy.taxKey(2026, lang: "en") == "TAX · 2026 / 27 TAX YEAR")
        #expect(StickerCopy.taxSpan(2026) == "4.6 → 4.5")
        #expect(StickerCopy.shoeboxHead(2026) == "SHOEBOX · 2026 / 27")
        #expect(StickerCopy.shoeboxHeadR(count: 23, lang: "zh-Hans") == "23 张 · 新的在上")
        #expect(StickerCopy.shoeboxHeadR(count: 23, lang: "en") == "23 · newest first")
        #expect(StickerCopy.taxSide(count: 23, lang: "zh-Hans") == "23 张\n贴了「税」的小票")
        #expect(StickerCopy.taxSide(count: 1, lang: "en") == "1 receipt\nreceipts stickered Tax")

        // 66 副标题里的起止：还没过完的税年「4.6 → 今天」，过去的「4.6 → 4.5」。
        let this = TaxExportRange.year(2026)
        #expect(StickerCopy.exportSpan(from: this.interval.lowerBound, lastDay: this.lastDay, now: Self.now, lang: "zh-Hans") == "4.6 → 今天")
        #expect(StickerCopy.exportSpan(from: this.interval.lowerBound, lastDay: this.lastDay, now: Self.now, lang: "en") == "4.6 → today")
        let last = TaxExportRange.year(2025)
        #expect(StickerCopy.exportSpan(from: last.interval.lowerBound, lastDay: last.lastDay, now: Self.now, lang: "zh-Hans") == "4.6 → 4.5")
        #expect(StickerFormat.dot(last.lastDay) == "2026.04.05")

        // 自己选的两天含首尾：[07-01 00:00, 11-25 00:00)。
        let custom = TaxExportRange.custom(from: Self.d(2026, 7, 1, 15), to: Self.d(2026, 11, 24, 9))
        #expect(custom.interval.lowerBound == StreetClock.startOfDay(Self.d(2026, 7, 1)))
        #expect(custom.interval.upperBound == StreetClock.startOfDay(Self.d(2026, 11, 25)))
        #expect(StickerFormat.dot(custom.lastDay) == "2026.11.24")
        #expect(TaxExportRunner.fileName(custom, ext: "csv") == "shoebox-20260701-20261124.csv")
    }

    @Test func yearStatusLine() throws {
        var s = StickerEngine.ShoeboxSummary(taxYear: 2026, count: 23, totals: [], shops: [], claimedCount: 1,
                                             onlineCount: 0, monthsLeft: 4, previousTotals: [])
        #expect(StickerCopy.yearStatus(s, now: Self.now, lang: "zh-Hans") == "还有 4 个月")
        s.previousTotals = [CurrencyTotal(currency: "GBP", total: 3960)]
        #expect(StickerCopy.yearStatus(s, now: Self.now, lang: "zh-Hans") == "还有 4 个月 · 上税年 £3,960")
        #expect(StickerCopy.yearStatus(s, now: Self.now, lang: "en") == "4 months to go · last year £3,960")
        s.monthsLeft = 1
        s.previousTotals = []
        #expect(StickerCopy.yearStatus(s, now: Self.now, lang: "en") == "1 month to go")
        // 过去的税年。
        let past = StickerEngine.ShoeboxSummary(taxYear: 2025, count: 0, totals: [], shops: [], claimedCount: 0,
                                                onlineCount: 0, monthsLeft: 0, previousTotals: [])
        #expect(StickerCopy.yearStatus(past, now: Self.now, lang: "zh-Hans") == "这个税年已经结束")
    }

    // MARK: - 按店小计（65 黑块）· 露 5 行 + 小计

    @Test func taxboxFixtureZH() throws {
        let w = try StickerWorld(lang: "zh-Hans")
        defer { w.tearDown() }
        #expect(TaxboxModel.years(context: w.ctx, now: Self.now) == [2026])

        let m = TaxboxModel.load(year: 2026, onlyClaimed: false, onlyOnline: false, expanded: false,
                                 context: w.ctx, now: Self.now, lang: "zh-Hans")
        #expect(m.key == "TAX · 2026 / 27 税年")
        #expect(m.span == "4.6 → 4.5")
        #expect(m.big == "£1,842")
        #expect(m.bigPlaceholder == false)
        #expect(m.side == "23 张\n贴了「税」的小票")
        #expect(m.capL == "吃饭 £612 · 出行 £488 · 买买 £420 · 订阅 £322")
        #expect(m.capR == "还有 4 个月")
        #expect(m.headR == "23 张 · 新的在上")
        #expect(m.rows.count == 5)
        #expect(m.hiddenCount == 18)
        #expect(m.totalLabel == "SUBTOTAL · 还有 18 张")
        // 露出来的五张：11.23 Nando's 24.50 · 11.19 Uber 38.00 · 07.22 Currys 90.00 · 07.15 Dishoom 98.00 · 07.12 Adobe 52.99。
        #expect(m.totalValue == "£303.49")
        #expect(m.rows.map(\.model.tm) == ["11.23", "11.19", "07.22", "07.15", "07.12"])
        #expect(m.rows[0].model.n == "Nando's")
        // 行的小字读报税备注（R3：`taxNote`）；夹具把报税备注种进了 taxNote（总控 11-09），三行回到稿图 65 的原句。
        #expect(m.rows[0].model.s == "吃饭 · 和客户吃饭")
        #expect(m.rows[0].model.amount == "24.50")
        #expect(m.rows[0].model.tag == "税")
        #expect(m.rows[1].model.s == "出行 · 出差 · 报销了，导出时单列")
        #expect(m.rows[4].model.s == "订阅 · 软件 · 线上")

        // 全展开：23 张、合计和黑块一样。
        let all = TaxboxModel.load(year: 2026, onlyClaimed: false, onlyOnline: false, expanded: true,
                                   context: w.ctx, now: Self.now, lang: "zh-Hans")
        #expect(all.rows.count == 23)
        #expect(all.hiddenCount == 0)
        #expect(all.totalLabel == "TOTAL · 23 张")
        #expect(all.totalValue == "£1,842.00")

        // 只看报销了的：Uber 一张。
        let claimed = TaxboxModel.load(year: 2026, onlyClaimed: true, onlyOnline: false, expanded: false,
                                       context: w.ctx, now: Self.now, lang: "zh-Hans")
        #expect(claimed.rows.map(\.model.n) == ["Uber"])
        #expect(claimed.headR == "1 张 · 新的在上")
        #expect(claimed.totalLabel == "TOTAL · 1 张")
        #expect(claimed.totalValue == "£38.00")
        #expect(claimed.big == "£1,842")
        #expect(claimed.selectedFilters == [TaxboxModel.yearID(2026), TaxboxModel.claimedID])

        // 只看线上：订阅的六张（Adobe）。
        let online = TaxboxModel.load(year: 2026, onlyClaimed: false, onlyOnline: true, expanded: true,
                                      context: w.ctx, now: Self.now, lang: "zh-Hans")
        #expect(online.rows.count == 6)
        #expect(online.rows.allSatisfy { $0.model.n == "Adobe" })
        #expect(online.totalValue == "£322.00")

        // 上一个税年：空的，灰的 £0。
        let empty = TaxboxModel.load(year: 2025, onlyClaimed: false, onlyOnline: false, expanded: false,
                                     context: w.ctx, now: Self.now, lang: "zh-Hans")
        #expect(empty.isEmpty)
        #expect(empty.big == "£0")
        #expect(empty.bigPlaceholder)
        #expect(empty.capL == "在小票上贴「税」就进来")
        #expect(empty.capR == "这个税年已经结束")
        #expect(empty.emptyLine.1 == "在一张小票上贴「税」就进来")

        // 两样都只看：报销了的 Uber 不是线上的 ⇒ 筛完没有（和「一张都没有」说法不同）。
        let none = TaxboxModel.load(year: 2026, onlyClaimed: true, onlyOnline: true, expanded: false,
                                    context: w.ctx, now: Self.now, lang: "zh-Hans")
        #expect(none.isEmpty)
        #expect(none.emptyLine.1 == "这个税年没有这样的小票")
        #expect(none.big == "£1,842")
    }

    @Test func taxboxFixtureEN() throws {
        let w = try StickerWorld(lang: "en")
        defer { w.tearDown() }
        let m = TaxboxModel.load(year: 2026, onlyClaimed: false, onlyOnline: false, expanded: false,
                                 context: w.ctx, now: Self.now, lang: "en")
        #expect(m.key == "TAX · 2026 / 27 TAX YEAR")
        #expect(m.side == "23 receipts\nreceipts stickered Tax")
        #expect(m.capL == "Food £612 · Travel £488 · Shopping £420 · Subs £322")
        #expect(m.capR == "4 months to go")
        #expect(m.headR == "23 · newest first")
        #expect(m.totalLabel == "SUBTOTAL · 18 more")
        #expect(m.rows[0].model.s == "Food · client dinner")                       // 报税备注读 taxNote（夹具英文稿同句）
        #expect(m.rows[1].model.s == "Travel · work trip · claimed, listed separately on export")
        #expect(m.rows[0].model.tag == "Tax")
    }

    /// 按店小计按币种分开：同一家店的英镑和日元各算各的（⛔ 不相加）。
    @Test func shopSubtotalsNeverMixCurrencies() throws {
        let shops = [StickerEngine.ShopSubtotal(shop: "Food", currency: "GBP", total: 612, count: 7),
                     StickerEngine.ShopSubtotal(shop: "Food", currency: "JPY", total: 1180, count: 1)]
        #expect(StickerCopy.shopLine(shops, lang: "zh-Hans") == "吃饭 £612 · 吃饭 ¥1,180")
        #expect(StickerFormat.wholeList([CurrencyTotal(currency: "GBP", total: 1842), CurrencyTotal(currency: "JPY", total: 1180)])
                == "£1,842 · ¥1,180")
    }

    // MARK: - 66 导出

    @Test func exportSheetFixture() throws {
        let w = try StickerWorld(lang: "zh-Hans")
        defer { w.tearDown() }
        let m = TaxExportModel.load(taxYear: 2026, format: .csv, range: .year(2026), context: w.ctx, now: Self.now, lang: "zh-Hans")
        #expect(m.title == "导出 · 鞋盒 2026 / 27")
        #expect(m.sub == "23 张 · £1,842 · 4.6 → 今天 · 只导贴了「税」的")
        #expect(m.count == 23)
        #expect(m.confirm == "导出 CSV")
        #expect(m.lines.map { $0.0 } == ["一行一张", "最后", "发给"])
        #expect(m.lines.map { $0.1 } == ["日期 · 商家 · 店 · 金额 · 币种 · 报税备注 · 报销了没", "按店小计 4 行 · 合计", "邮件 · 存到文件 · AirDrop"])
        #expect(m.formatItems.map(\.title) == ["格式", "CSV · 表格", "PDF · 小票合集", "附小票照片"])
        #expect(m.rangeItems.map(\.title) == ["范围", "2026 / 27 税年", "上税年", "自己选日期"])
        #expect(TaxExportModel.rangeID(.year(2026), taxYear: 2026) == TaxExportModel.thisYearID)
        #expect(TaxExportModel.rangeID(.year(2025), taxYear: 2026) == TaxExportModel.lastYearID)

        let pdf = TaxExportModel.load(taxYear: 2026, format: .pdf, range: .year(2026), context: w.ctx, now: Self.now, lang: "en")
        #expect(pdf.confirm == "Export PDF")
        #expect(pdf.lines.map { $0.1 } == ["overview · count · by shop · total", "one receipt per page · 23 pages", "Mail · Files · AirDrop"])
        let photos = TaxExportModel.load(taxYear: 2026, format: .pdfPhotos, range: .year(2026), context: w.ctx, now: Self.now, lang: "zh-Hans")
        #expect(photos.lines.map { $0.0 } == ["第一页", "之后", "照片", "发给"])
        #expect(photos.lines[2].1 == "这些小票都没拍照片")

        // 上税年：一张都没有。
        let last = TaxExportModel.load(taxYear: 2026, format: .csv, range: .year(2025), context: w.ctx, now: Self.now, lang: "zh-Hans")
        #expect(last.count == 0)
        #expect(last.title == "导出 · 鞋盒 2025 / 26")

        // 自己选日期 7.1 → 11.24：七月四张 + Uber + Nando's。
        let custom = TaxExportModel.load(taxYear: 2026, format: .csv,
                                         range: .custom(from: Self.d(2026, 7, 1), to: Self.d(2026, 11, 24)),
                                         context: w.ctx, now: Self.now, lang: "en")
        #expect(custom.count == 6)
        #expect(custom.title == "Export · Shoebox · picked dates")
        #expect(custom.sub.hasPrefix("6 receipts · £"))
        #expect(custom.sub.hasSuffix("· 2026.07.01 → 2026.11.24 · Tax stickers only"))

        // CSV 真的写得出来（导出之前的那一步）。
        let csv = ExportEngine.shoeboxCSV(taxYear: 2026, context: w.ctx, lang: "zh-Hans")
        let text = String(decoding: csv, as: UTF8.self)
        #expect(text.contains("日期,商家,店,金额,币种,报税备注,报销了没"))
        #expect(text.contains("报销了"))
    }

    // MARK: - 保修剩余天数与橙色阈值

    @Test func warrantyLeftAndOrangeThreshold() {
        let now = Self.now
        func phrase(_ until: Date, _ lang: String = "zh-Hans") -> String { StickerCopy.leftPhrase(until: until, now: now, lang: lang) }
        // 67 屏六行（夹具的到期日）。
        #expect(phrase(Self.d(2027, 1, 14)) == "还有 51 天")
        #expect(phrase(Self.d(2027, 9, 5)) == "还有 9 个月")
        #expect(phrase(Self.d(2027, 11, 3)) == "还有 11 个月")
        #expect(phrase(Self.d(2028, 3, 12)) == "1 年 4 个月")
        #expect(phrase(Self.d(2028, 6, 20)) == "1 年 7 个月")
        #expect(phrase(Self.d(2029, 8, 30)) == "2 年 9 个月")
        #expect(phrase(Self.d(2027, 1, 14), "en") == "51 days left")
        #expect(phrase(Self.d(2027, 9, 5), "en") == "9 months left")
        #expect(phrase(Self.d(2028, 3, 12), "en") == "1 yr 4 mo")
        #expect(StickerCopy.compactLeft(until: Self.d(2027, 1, 14), now: now, lang: "en") == "51 days")

        // 橙色 = 两个月以内（E6 `dueSoonMonths`，67 屏 51 天是橙的）：两个月整还是橙、多一天就不是；按天写。
        let edge = StreetClock.calendar.date(byAdding: .month, value: 2, to: now)!
        #expect(StickerEngine.isDueSoon(until: edge, now: now))
        #expect(phrase(edge) == "还有 \(StickerEngine.daysLeft(until: edge, now: now)) 天")
        let after = StreetClock.calendar.date(byAdding: .day, value: 1, to: edge)!
        #expect(StickerEngine.isDueSoon(until: after, now: now) == false)
        #expect(phrase(after) == "还有 2 个月")
        // 一天 / 今天 / 过了。
        #expect(phrase(StreetClock.calendar.date(byAdding: .day, value: 1, to: now)!, "en") == "1 day left")
        #expect(phrase(now) == "今天到期")
        #expect(phrase(Self.d(2026, 11, 1)) == "过保了")
        // 整年：「还有 2 年」/ "2 yr left"。
        #expect(phrase(StreetClock.calendar.date(byAdding: .year, value: 2, to: now)!) == "还有 2 年")
        #expect(phrase(StreetClock.calendar.date(byAdding: .year, value: 1, to: now)!, "en") == "1 yr left")
    }

    @Test func warrantiesFixture() throws {
        let w = try StickerWorld(lang: "zh-Hans")
        defer { w.tearDown() }
        let m = WarrantiesModel.load(context: w.ctx, now: Self.now, lang: "zh-Hans")
        #expect(m.key == "WARRANTY · 保修柜")
        #expect(m.nudge == "到期前一个月提一句")
        #expect(m.big == "6")
        #expect(m.side == "件在保\n一共 £1,689")
        #expect(m.capL == "最近到期 · 洗衣机 · 还有 51 天")
        #expect(m.capR == "过保 2 件 · 收在底下")
        #expect(m.rows.map(\.label) == ["洗衣机 · Bosch", "吸尘器 · Dyson", "键盘 · Apple", "耳机 · Sony", "电饭煲", "显示器 · Dell"])
        #expect(m.rows.map(\.value) == ["还有 51 天", "还有 9 个月", "还有 11 个月", "1 年 4 个月", "1 年 7 个月", "2 年 9 个月"])
        #expect(m.rows.map(\.warn) == [true, false, false, false, false, false])
        #expect(m.rows[0].small == "房子铺 · 2025.01.14 买 · £449 · 保到 2027.01.14")
        #expect(m.rows[2].small == "买买铺 · 2026.11.03 买 · £89 · 保到 2027.11.03")
        #expect(m.archived.count == 2)
        #expect(m.expiredRight == "2 件 · 旧手机 · 旧耳机 · 收着")

        let en = WarrantiesModel.load(context: w.ctx, now: Self.now, lang: "en")
        #expect(en.key == "WARRANTIES")
        #expect(en.side == "under warranty\nworth £1,689")
        #expect(en.capR == "2 expired · below")
        #expect(en.rows[0].small == "Home shop · bought 2025.01.14 · £449 · until 2027.01.14")
        #expect(en.rows[2].small == "Shopping · bought 2026.11.03 · £89 · until 2027.11.03")
    }

    @Test func warrantyItemSheetCopy() throws {
        let w = try StickerWorld(lang: "zh-Hans")
        defer { w.tearDown() }
        let bosch = try w.warranty(MockupFixture.IDs.warrantyBosch)
        let sub = StickerCopy.itemSub(shop: bosch.shopName, boughtOn: bosch.boughtOn, price: bosch.price, currency: bosch.currencyCode,
                                      receiptNo: nil, until: bosch.until, archivedAt: nil, now: Self.now, lang: "zh-Hans")
        #expect(sub == "房子铺 · 2025.01.14 · £449.00 · 还有 51 天过保")
        let subEN = StickerCopy.itemSub(shop: bosch.shopName, boughtOn: bosch.boughtOn, price: bosch.price, currency: bosch.currencyCode,
                                        receiptNo: 133, until: bosch.until, archivedAt: nil, now: Self.now, lang: "en")
        #expect(subEN == "Home shop · 2025.01.14 · £449.00 · receipt No.0133 · 51 days left")
        #expect(StickerFormat.long(bosch.boughtOn, lang: "zh-Hans") == "2025 年 1 月 14 日")
        #expect(StickerCopy.untilValue(bosch.until, now: Self.now, lang: "zh-Hans") == "2027 年 1 月 14 日 · 还有 51 天")
        #expect(StickerCopy.untilValue(bosch.until, now: Self.now, lang: "en") == "14 Jan 2027 · 51 days left")
        #expect(StickerCopy.nudgeSmall(on: true, until: bosch.until, lang: "zh-Hans") == "2026.12.14 掌柜在街上贴纸条 · 过了就收进「过保的」")
        #expect(StickerCopy.subLeft(until: Self.d(2028, 3, 12), archivedAt: nil, now: Self.now, lang: "zh-Hans") == "1 年 4 个月后过保")
        #expect(StickerCopy.subLeft(until: Self.d(2025, 9, 22), archivedAt: Self.d(2025, 9, 22), now: Self.now, lang: "zh-Hans")
                == "2025.09.22 过保 · 收着")
        #expect(StickerCopy.repairNote(bosch.name, lang: "zh-Hans") == "洗衣机维修")
        #expect(StickerCopy.shopLabel(canonical: "Shopping", lang: "en") == "Shopping")
        #expect(StickerCopy.shopLabel(canonical: "Home", lang: "en") == "Home shop")
    }

    // MARK: - 保到芯片 → 日期

    @Test func yearChipsToDates() {
        var draft = WarrantyDraft(name: "洗衣机 · Bosch", boughtOn: Self.d(2025, 1, 14), until: Self.d(2027, 1, 14))
        #expect(draft.yearsChip == 2)
        draft.setYears(5)
        #expect(StickerFormat.dot(draft.until) == "2030.01.14")
        #expect(draft.yearsChip == 5)
        // 改买的日子：亮着的芯片跟着挪（5 年还是 5 年）。
        draft.setBought(Self.d(2025, 3, 1))
        #expect(StickerFormat.dot(draft.until) == "2030.03.01")
        #expect(draft.yearsChip == 5)
        // 自己填的日子：不对应芯片 ⇒「自己填」亮；改买的日子不动它。
        draft.until = Self.d(2026, 6, 30)
        #expect(draft.yearsChip == nil)
        draft.setBought(Self.d(2025, 4, 1))
        #expect(StickerFormat.dot(draft.until) == "2026.06.30")
        // 闰日买的 + 1 年 = 次年 2 月 28 日，芯片照样认。
        var leap = WarrantyDraft(name: "x", boughtOn: Self.d(2024, 2, 29), until: Self.d(2024, 2, 29))
        leap.setYears(1)
        #expect(StickerFormat.dot(leap.until) == "2025.02.28")
        #expect(leap.yearsChip == 1)
        // 日子不对：保到早于买的那天。
        leap.until = Self.d(2024, 2, 1)
        #expect(leap.datesValid == false)
        // 新登记：今天买、一年后到、提醒开。
        let blank = WarrantyDraft.blank(now: Self.now)
        #expect(blank.yearsChip == 1)
        #expect(blank.remind)
        #expect(blank.trimmedName.isEmpty)
        #expect(WarrantyDraft(name: "a", boughtOn: Self.now, until: Self.now, price: "1,299.50").priceValue == 1299.5)
        #expect(WarrantyDraft(name: "a", boughtOn: Self.now, until: Self.now, price: "abc").priceValue == nil)
    }

    // MARK: - 写：保存只传变了的格 · 放回保修柜 · 报税备注

    @Test func savingWarrantyDraft() throws {
        let w = try StickerWorld(lang: "zh-Hans")
        defer { w.tearDown() }
        let bosch = try w.warranty(MockupFixture.IDs.warrantyBosch)
        let before = w.historyCount()

        // 什么都没改：不记回执。
        #expect(try WarrantyWriter.save(WarrantyDraft(bosch), item: bosch, context: w.ctx) == .unchanged)
        #expect(w.historyCount() == before)

        // 2 年 → 3 年：保到 2028.01.14、提醒跟着挪到 2027.12.14、一条回执。
        var draft = WarrantyDraft(bosch)
        draft.setYears(3)
        #expect(try WarrantyWriter.save(draft, item: bosch, context: w.ctx) == .saved)
        #expect(StickerFormat.dot(bosch.until) == "2028.01.14")
        #expect(bosch.remindAt.map(StickerFormat.dot) == "2027.12.14")
        #expect(w.historyCount() == before + 1)

        // 关提醒 + 填序列号。
        var draft2 = WarrantyDraft(bosch)
        draft2.remind = false
        draft2.serial = "  WAT28400GB-2  "
        #expect(try WarrantyWriter.save(draft2, item: bosch, context: w.ctx) == .saved)
        #expect(bosch.remindAt == nil)
        #expect(bosch.serialNumber == "WAT28400GB-2")

        // 新登记一件（没小票）：名字、价钱、默认一年。
        var fresh = WarrantyDraft.blank(now: Self.now)
        fresh.name = "  咖啡机 · De'Longhi "
        fresh.price = "189"
        #expect(try WarrantyWriter.save(fresh, item: nil, context: w.ctx) == .saved)
        let added = try #require(StickerEngine.warranties(context: w.ctx).first { $0.name == "咖啡机 · De'Longhi" })
        #expect(added.price == 189)
        #expect(added.currencyCode == "GBP")
        #expect(added.transactionID == nil)
        #expect(StickerFormat.dot(added.until) == "2027.11.24")

        // 没名字：拒。
        #expect(throws: StickerEngine.Refusal.emptyName) {
            try WarrantyWriter.save(WarrantyDraft.blank(now: Self.now), item: nil, context: w.ctx)
        }
    }

    @Test func putAwayAndBack() throws {
        let w = try StickerWorld(lang: "zh-Hans")
        defer { w.tearDown() }
        let dyson = try w.warranty(MockupFixture.IDs.warrantyDyson)
        try StickerEngine.archiveWarranty(dyson, context: w.ctx)
        #expect(dyson.archivedAt != nil)
        #expect(StickerEngine.canUnarchive(dyson, now: Self.now))
        let record = try StickerEngine.unarchiveWarranty(dyson, context: w.ctx)
        #expect(dyson.archivedAt == nil)
        #expect(record.undoable)
        #expect(record.titleZh == "放回保修柜 · 吸尘器 · Dyson")
        #expect(throws: StickerEngine.Refusal.unchanged) { try StickerEngine.unarchiveWarranty(dyson, context: w.ctx) }
        // 早就过了保的（旧手机）不给放回去。
        let oldPhone = try w.warranty(MockupFixture.IDs.warrantyOldPhone)
        #expect(StickerEngine.canUnarchive(oldPhone, now: Self.now) == false)
    }

    @Test func taxNoteWritesTaxNoteAndLeavesTheReceiptNote() throws {
        let w = try StickerWorld(lang: "zh-Hans")
        defer { w.tearDown() }
        let nandos = try #require(StickerEngine.receipt(MockupFixture.IDs.yesterdayNandos, context: w.ctx))
        #expect(nandos.note == "和同事")
        #expect(nandos.taxNote == "和客户吃饭")               // 夹具种的报税备注（稿图 14 / 64 / 65）
        let record = try StickerEngine.setTaxNote("和客户吃饭 · 谈合同", on: nandos, context: w.ctx)
        #expect(record.kind == ChangeKind.editNote.rawValue)
        #expect(record.undoable)
        #expect(nandos.taxNote == "和客户吃饭 · 谈合同")
        #expect(nandos.note == "和同事")                      // 14 屏 NOTE 那一行照旧是小票备注（稿图 14「和同事」）
        let m = TaxboxModel.load(year: 2026, onlyClaimed: false, onlyOnline: false, expanded: false,
                                 context: w.ctx, now: Self.now, lang: "zh-Hans")
        #expect(m.rows[0].model.s == "吃饭 · 和客户吃饭 · 谈合同")
        #expect(throws: StickerEngine.Refusal.unchanged) { try StickerEngine.setTaxNote("和客户吃饭 · 谈合同", on: nandos, context: w.ctx) }
        // 「常写」读报税备注（不读小票备注）：两张写了「见客户」⇒ 它排第一；「和客户吃饭」只写过一次，从常见说法里补进来。
        let box = StickerEngine.shoebox(taxYear: 2026, context: w.ctx)
        let dishoom = try #require(box.first { $0.merchant == "Dishoom" })
        let hawksmoor = try #require(box.first { $0.merchant == "Hawksmoor" })
        try StickerEngine.setTaxNote("见客户", on: dishoom, context: w.ctx)
        try StickerEngine.setTaxNote("见客户", on: hawksmoor, context: w.ctx)
        // 夹具种了报税备注后按次数排：软件 ×7（Adobe）、出差 ×4（Trainline 3 + Uber）、键盘 ×4（Apple / Currys）、和客户吃饭 ×4
        // （Dishoom 3 + Hawksmoor 1；上面把一张 Dishoom、一张 Hawksmoor 改成了「见客户」，Nando's 改成了「谈合同」）；「见客户」只 2 张，进不了前四。
        #expect(TaxNoteOften.notes(context: w.ctx, lang: "zh-Hans") == ["软件", "出差", "键盘", "和客户吃饭"])
    }

    @Test func oftenTaxNotes() {
        let t = Self.now
        let notes: [(String, Date)] = [("和客户吃饭", t), ("和客户吃饭", t), ("和客户吃饭", t),
                                       ("出差", t), ("出差", t), ("软件", t), ("一句很长很长很长很长很长的备注啊", t)]
        #expect(TaxNoteOften.pick(notes, lang: "zh-Hans") == ["和客户吃饭", "出差", "软件", "办公用品"])
        #expect(TaxNoteOften.pick([], lang: "en") == ["client dinner", "work trip", "software", "office supplies"])
    }
}
