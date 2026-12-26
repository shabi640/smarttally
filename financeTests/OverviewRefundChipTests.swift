//
//  OverviewRefundChipTests.swift
//  financeTests
//
//  钉住首屏概览卡尾部那枚**退款胶囊**的口径。
//  ⚠️ 2026-10-19 注：那枚退款胶囊 2026-09-03 随概览卡胶囊带整族删了；它的口径 `ReviewDigest.negativeBucketAmounts`
//  今天唯一的生产调用点是回顾页那份 `refundTotals`（`ReviewDigest.compose`）—— 下面的断言照留，文中「胶囊」读成那份分子。
//
//  它修的是一条静默漏数：Top3 分类胶囊只收净额 > 0 的桶
//  （`MonthOverviewCard.topCategories` 那句 `where total > 0`），
//  于是「本月唯一一笔购物是 −€5,40 的退款」时那个桶**整个消失、零提示** ——
//  实测相（`04-refund-overview-mismatch.png`）：hero「已花 €7,10 · 2 笔」+
//  唯一胶囊「交通 €12,50」，差出来的 €5,40 在这张卡上没有任何痕迹。
//
//  这个文件钉的是那枚胶囊的**分子**：必须是「净额为负的**桶**」，
//  不是「所有负数的**行**」。差别在于「餐饮 +€20 / −€5」这种桶 ——
//  它的胶囊报的是净额 €15，再补一枚「退款 −€5」就把同一笔退款算了两遍，
//  hero 与明细当场对不上（而「让 hero 与明细可加」正是这枚胶囊存在的理由）。
//
//  ⚠️ 另一条硬约束：**绝不跨币种相加**。跨币种合并只允许发生在
//  `CurrencyConversion`（全 App 唯一的求和合并点）。
//
//  ⚠️ 2026-08-14 轮 17：这份口径从 `TransactionListView.negativeBucketTotals` 搬到了
//  `ReviewDigest.negativeBucketAmounts`（概览卡与回顾页各持一份判据迟早漂移），
//  并从「一组合计」改成「带上负桶里的**每一笔**」—— 折算档下这枚胶囊也要走显示基准
//  （§7-22：逐笔折算取整再求和）。桶因此写成 `CategoryBucket(…, amounts:)`。
//

import Testing
import Foundation
@testable import finance

struct OverviewRefundChipTests {

    /// 造一个桶。分类名只影响并列序，这个文件里的断言都不看它。
    private func bucket(_ category: String, _ currency: String,
                        _ amounts: [Double]) -> ReviewDigest.CategoryBucket {
        ReviewDigest.CategoryBucket(category: category, currency: currency, amounts: amounts)
    }

    @Test("净额为负的桶被汇总出来 —— 那正是从 Top3 里消失的那一个")
    func negativeBucketsSurface() {
        let totals = ReviewDigest.negativeBucketAmounts([
            bucket("交通", "EUR", [12.50]),
            bucket("购物", "EUR", [-5.40])       // 整桶净退
        ])
        #expect(totals.count == 1)
        #expect(totals[0].currency == "EUR")
        #expect(totals[0].total == -5.40)
    }

    @Test("正桶与负桶加起来等于 hero 的净额 —— 这枚胶囊存在的全部理由")
    func positiveAndNegativeBucketsAddUpToTheHero() {
        let buckets = [
            bucket("交通", "EUR", [12.50]),
            bucket("购物", "EUR", [-5.40]),
            bucket("餐饮", "EUR", [30.00])
        ]
        let positives = buckets.filter { $0.total > 0 }.reduce(0) { $0 + $1.total }
        let negatives = ReviewDigest.negativeBucketAmounts(buckets)
            .reduce(0) { $0 + $1.total }
        // hero = 本月净额 = 所有桶之和。
        let hero = buckets.reduce(0) { $0 + $1.total }
        #expect(abs((positives + negatives) - hero) < 0.0001)
    }

    @Test("一个桶已经净成正数时不再单列 —— 否则同一笔退款被算两遍")
    func nettedBucketsAreNotCountedTwice() {
        // 「餐饮 +€20 / −€5」在分桶阶段就已经净成 €15，进的是 Top3 那一半。
        let totals = ReviewDigest.negativeBucketAmounts([
            bucket("餐饮", "EUR", [20.00, -5.00])
        ])
        #expect(totals.isEmpty)
    }

    @Test("净额恰好为 0 的桶不进 —— 那不是一笔可以说出口的退款")
    func zeroBucketsAreIgnored() {
        #expect(ReviewDigest.negativeBucketAmounts([
            bucket("餐饮", "EUR", [5.00, -5.00])
        ]).isEmpty)
    }

    @Test("多币种：一个币种一项，**绝不相加**")
    func currenciesAreNeverMerged() {
        let totals = ReviewDigest.negativeBucketAmounts([
            bucket("购物", "EUR", [-5.40]),
            bucket("购物", "GBP", [-12.00]),
            bucket("日用", "EUR", [-1.60])
        ])
        #expect(totals.count == 2)
        // 定序：绝对值大的在前（total 升序），并列按币种码升序。
        #expect(totals[0].currency == "GBP")
        #expect(totals[0].total == -12.00)
        #expect(totals[1].currency == "EUR")
        #expect(abs(totals[1].total - (-7.00)) < 0.0001)
    }

    @Test("顺序是确定的 —— 字典遍历顺序每次都不一样，不定序会让胶囊每次刷新换位置")
    func orderIsDeterministic() {
        let input = [
            bucket("购物", "CHF", [-3.00]),
            bucket("购物", "EUR", [-3.00]),
            bucket("购物", "GBP", [-9.00])
        ]
        let first = ReviewDigest.negativeBucketAmounts(input).map(\.currency)
        let again = ReviewDigest.negativeBucketAmounts(input.reversed()).map(\.currency)
        #expect(first == ["GBP", "CHF", "EUR"])
        #expect(again == first)
    }

    @Test("一个负桶都没有时一枚胶囊都不占")
    func noRefundsNoChip() {
        #expect(ReviewDigest.negativeBucketAmounts([
            bucket("交通", "EUR", [12.50]),
            bucket("交通", "GBP", [26.40])
        ]).isEmpty)
    }

    @Test("⭐ 负桶里的**每一笔**都带出来（含桶内那几笔正数）—— 折算档要逐笔取整")
    func negativeBucketsCarryEveryRow() throws {
        // 「餐饮 +€2 / −€9」净 −€7 是个负桶。折算档下这枚胶囊的值必须是
        // `round(2×r) + round(-9×r)`，而不是 `round(-7×r)` —— 只有前者能让
        // 「Σ 各桶 = hero」在折算之后仍然成立（§7-22）。漏掉那笔 +€2 就漏了一行账。
        let out = ReviewDigest.negativeBucketAmounts([bucket("餐饮", "EUR", [2.00, -9.00])])
        let group = try #require(out.first)
        #expect(group.amounts.sorted() == [-9.00, 2.00])
        #expect(abs(group.total - (-7.00)) < 1e-9)
    }
}
