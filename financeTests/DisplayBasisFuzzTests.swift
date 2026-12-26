//
//  DisplayBasisFuzzTests.swift
//  financeTests
//
//  §7-22 的**收口**：随机多币种账本压 10000 组，钉住「一屏之内加得起来」这件事。
//
//  裁定（2026-08-14 轮 17）：全 App 统一**显示基准** —— 每一笔先折算取整到显示币种，
//  再求和（`MoneyRounding.displaySum`）。判据只有一句：
//  **任何屏幕上的合计必须等于它可见组成部分之和。**
//
//  被否决的那条口径是「按币种先合计 → 折算 → 取整」，它在仓库里活了 16 轮，
//  因为**一币一笔的语料压不出它**：两套口径只有在「同一个币种有多笔」时才分家。
//  轮 16 的随机压测量到 3000 个多币种月份里 **56.9%** 不一致、最大差 £0.05。
//  所以这个文件的语料一律是**多笔**，而且都是合法的两位/零位/三位小数金额 ——
//  这些差一分不需要任何异常输入，就是欧洲用户一天喝三杯咖啡的样子。
//
//  三条不变量（每组账本全跑一遍）：
//  ① 卡合计 = Σ 日段头 = Σ 行显示值      —— 概览卡 / 段头 / 账单行三处同源
//  ② Σ sheet 分量行 = 卡合计，且屏幕上的百分比加起来 = 100%
//  ③ 回顾页 hero = 卡合计                —— 「逐字同口径」那条契约的数值面
//
//  ⚠️ 判据刻意**不去解析屏幕上那串字**（小数点写法跟地区走，解析会把测试变脆）：
//  比的是 `rowValue` / `dayTotals` / `breakdown` 这几个**渲染前的纯函数**产出的 Double，
//  而它们各自与渲染的一致性由 `AdversarialDataTests` 那三条钉着。
//
//  ⚠️ 全程在**最小货币单位的整数**上比较：浮点里 `1177.3999999999999 == 1177.40` 为假，
//  而用户能看见的只有最小单位（同 `CurrencyConversionTests.minorUnitGap` 的理由）。
//

import Testing
import Foundation
@testable import finance

struct DisplayBasisFuzzTests {

    // MARK: 夹具

    /// 本机实测那一组汇率（3 位有效数字，和生产里拿到的一样粗）。
    /// 目标币刻意覆盖三档小数位：GBP/EUR = 2、JPY/ISK = 0、KWD/BHD = 3。
    private static let table = ExchangeRateTable.sanitized(
        base: "GBP", day: "2026-08-14", quoteDate: "2026-08-14",
        rawRates: ["GBP": 1, "EUR": 1.17, "CNY": 9.11, "JPY": 214.7, "CHF": 1.09,
                   "USD": 1.35, "KWD": 0.413, "BHD": 0.377, "ISK": 168.0, "SEK": 13.0])

    private static let pool = ["GBP", "EUR", "CNY", "JPY", "CHF", "USD", "KWD", "BHD", "ISK", "SEK"]
    private static let targets = ["GBP", "EUR", "JPY", "KWD", "BHD", "ISK"]

    /// 一笔账（只留口径关心的三样）。
    private struct Row {
        let day: Int
        let currency: String
        let amount: Double
    }

    /// 把 Double 换算成「几个最小货币单位」—— 一切比较都在这上面做。
    private func units(_ value: Double, _ code: String) -> Int {
        Int((value * pow(10.0, Double(MoneyRounding.minorUnits(code)))).rounded())
    }

    /// 随机一本账。金额一律先取整到该币种的最小单位 —— 语料必须是**合法输入**，
    /// 否则这条测试会被人当成「你喂了脏数据」而不是「口径不对」。
    private func makeLedger(rng: inout SeededRNG) -> [Row] {
        var rows: [Row] = []
        var codes = Set<String>()
        while codes.count < Int.random(in: 2...4, using: &rng) {
            codes.insert(Self.pool.randomElement(using: &rng)!)
        }
        for _ in 0..<Int.random(in: 3...25, using: &rng) {
            let code = codes.randomElement(using: &rng)!
            // 含退款（负数）：负分量会让 shares 变 nil，那一支也要覆盖到。
            let raw = Double.random(in: -80...(code == "JPY" || code == "ISK" ? 9000 : 90),
                                    using: &rng)
            rows.append(Row(day: Int.random(in: 1...28, using: &rng),
                            currency: code,
                            amount: MoneyRounding.round(raw, to: code)))
        }
        return rows
    }

    /// 账本 → 折算档入参（按币种分组，**保留每一笔**）。
    private func groups(_ rows: [Row]) -> [CurrencyAmounts] {
        var byCode: [String: [Double]] = [:]
        for row in rows { byCode[row.currency, default: []].append(row.amount) }
        return byCode.map { CurrencyAmounts(currency: $0.key, amounts: $0.value) }
            .sorted { a, b in a.total != b.total ? a.total > b.total : a.currency < b.currency }
    }

    // MARK: 三条不变量

    @Test("⭐ Σ 分类桶 = 概览卡 hero（正桶 + 负桶把 hero 拆完，折算之后仍然成立）")
    func categoryBucketsAddUpToHero() {
        // 这是「让 hero 与明细可加」那条设计承诺的**折算档**版本：
        // 桶值走显示基准（逐笔取整再求和）时，`Σ 桶 = hero` 是结构性成立的；
        // 走旧口径（`round(桶合计 × 汇率)`）时每个桶各带一次舍入误差，加起来就散了。
        var rng = SeededRNG(seed: 0xB0CE_7)
        let categories = ["餐饮", "交通", "购物", "日用"]
        var checked = 0

        for iteration in 0..<2_000 {
            let rows = makeLedger(rng: &rng)
            let target = Self.targets.randomElement(using: &rng)!
            guard let resolved = OverviewConversion.resolve(
                spent: groups(rows), upcoming: [], previous: [],
                target: target, table: Self.table) else { continue }
            checked += 1

            // 给每一行随机安一个分类，然后按契约函数分桶。
            let tagged = rows.map { (category: categories.randomElement(using: &rng)!,
                                     currency: $0.currency, amount: $0.amount,
                                     entryKind: String?.none) }
            let buckets = ReviewDigest.categoryNetTotals(rows: tagged)

            var bucketSum = 0
            for bucket in buckets {
                guard let b = CurrencyConversion.breakdown(of: [bucket.currencyAmounts],
                                                           to: target, using: Self.table) else {
                    Issue.record("第 \(iteration) 组：桶折算不了，但整卡折算成功了")
                    continue
                }
                bucketSum += units(b.total, target)
            }
            #expect(bucketSum == units(resolved.spent.total, target),
                    "第 \(iteration) 组：Σ 分类桶 \(bucketSum) ≠ hero \(units(resolved.spent.total, target))")
        }
        #expect(checked > 1_600, "只有 \(checked) 组走进折算档 —— 语料退化了")
    }

    // MARK: §7-42 —— 堆叠档（不折算）那一半

    /// §7-42：**堆叠档的合计也走显示基准**（2026-08-15 轮 18）。
    ///
    /// 轮 17 统一口径时只覆盖了折算档：`CurrencyAmounts.total` / `CategoryBucket.total`
    /// 当时还是裸 `amounts.reduce(0,+)`，于是**单币种账本**（根本没有折算这回事）上，
    /// 概览卡与日期段头在亚最小单位金额下仍然差一分 —— 段头从轮 16 起就是 `Σ round(aᵢ)`。
    /// ⭐ 语料形状是这条测试的全部价值（§0.25-④ 新模式 A）：必须是
    /// **同一个币种有多笔、且每一笔都带亚最小单位的尾巴**，否则两套口径压不出分家。
    @Test("⭐ 堆叠档：卡合计 = Σ 段头 = Σ 行显示值（亚最小单位金额，单币种账本）")
    func stackedTotalsUseDisplayBasis() {
        // £0.005 × 4：逐笔取整 → 0.01 × 4 = £0.04；裸求和 → £0.02（渲染成 £0.02）。
        let amounts = CurrencyAmounts(currency: "GBP", amounts: [0.005, 0.005, 0.005, 0.005])
        #expect(units(amounts.total, "GBP") == 4, "堆叠档卡合计没走显示基准：\(amounts.total)")
        let rowSum = amounts.amounts.reduce(0) { $0 + MoneyRounding.round($1, to: "GBP") }
        #expect(units(amounts.total, "GBP") == units(rowSum, "GBP"))

        // 分类桶那一份必须与它**同口径**：hero 走 CurrencyAmounts、胶囊与 Top3 走 CategoryBucket，
        // 只改一边就是在亚最小单位上重造一次「Σ 胶囊 ≠ hero」。
        //（「胶囊」那一处 —— 账单页概览卡的分类胶囊 —— 2026-09-03 已删；今天走 CategoryBucket 的是回顾页 Top3 与查动词分类榜。）
        let bucket = ReviewDigest.categoryNetTotals(
            rows: (0..<4).map { _ in (category: "日用", currency: "GBP", amount: 0.005,
                                       entryKind: String?.none) })
        #expect(bucket.count == 1)
        #expect(units(bucket[0].total, "GBP") == 4, "分类桶没走显示基准：\(bucket[0].total)")

        // ⭐ **商户桶那一份（2026-08-16 补）**：它是分类桶的同胞，`CategoryBucket.total`
        // 的注释逐字写着「两处必须一起走」—— 而它一直是裸 `amounts.reduce(0, +)`，
        // 20 行之下的那另一边。这个数上屏，并作为非折算档的排序键（回顾页「消费最多」）。
        // 折算档排序键由 ReviewDigest.displayValues 给，堆叠档金额走 MoneyFormatter.string。
        // ⛔ 谁把它改回裸求和，这一句当场红。
        let day = Date(timeIntervalSince1970: 1_785_000_000)
        let merchants = ReviewDigest.topMerchants(rows: (0..<4).map { _ in
            ReviewRow(amount: 0.005, currencyCode: "GBP", merchant: "Tesco",
                      category: "日用", date: day, createdAt: day, entryKind: nil,
                      splitTag: nil)
        })
        #expect(merchants.count == 1)
        #expect(units(merchants[0].total, "GBP") == 4, "商户桶没走显示基准：\(merchants[0].total)")
        // ⚠️ 如实记一条**够不着**的：回顾页的 `ReviewView.RankedRow.total` 是同一条口径的
        // 第四个副本，但那是 `private struct`，单测结构上摸不到它。它现在与上面两处
        // **同一个表达式**（`MoneyRounding.displaySum(amounts, times: 1, to: currency)`），
        // 且它的 `amounts` 就是这些桶的 `amounts` —— 两处一致时它必然一致。

        // JPY（0 位小数）：半日元这一族在「一日元」的粒度上同样成立。
        let yen = CurrencyAmounts(currency: "JPY", amounts: [0.5, 0.5, 0.5, 0.5])
        #expect(yen.total == 4)
    }

    /// ⭐ 与上一条配对的**回归护栏**：合法输入（已在最小单位上）时新口径
    /// 与裸求和**逐最小单位相同** —— 这条改动对真实账本零行为变化。
    /// 对照组是「真的被采用过的那条路」（裸 `reduce`），不是编出来的稻草人（§0.25-④ 新模式 B）。
    @Test("⭐ 3000 组合法账本：堆叠档新口径与裸求和逐最小单位相同（零行为变化）")
    func stackedTotalsUnchangedOnLegalInput() {
        var rng = SeededRNG(seed: 0xF6_5742)
        var checked = 0
        for _ in 0..<3_000 {
            let rows = makeLedger(rng: &rng)
            var byCode: [String: [Double]] = [:]
            for row in rows { byCode[row.currency, default: []].append(row.amount) }
            for (code, values) in byCode {
                let now = CurrencyAmounts(currency: code, amounts: values).total
                let legacy = values.reduce(0, +)          // 轮 17 之前真的在跑的那一份
                #expect(units(now, code) == units(legacy, code),
                        "\(code) 合法输入上口径变了：\(now) vs \(legacy)")
                checked += 1
            }
        }
        #expect(checked > 6_000, "只比了 \(checked) 组 —— 语料退化了")
    }
}

/// 锁屏 `accessoryCircular` 的 `≈` 判据（§7-37 定的规矩、§7-49 搬出来才可测）。
///
/// 从前它是 `MonthSpendWidget.circularMoney` 里的一段私有表达式 —— `private func` +
/// widget target = 单测够不着，于是「屏幕上那个数是不是在撒谎」这条规矩
/// **在全仓没有一个会变红的读者**。搬进 `MoneyRounding` 之后由下面这几档钉住。
///
/// ⚠️ 如实记：这几条钉的是**判据**，不是版式 —— 那个圆里到底渲成什么样，
/// 由 `financeTests/CircularApproximationRenderTests.swift` 的 A/B/C/D 四层钉着
/// （2026-08-25 R-AJ 搭的 `ImageRenderer` 台；⚠️ 上一版这里还写着「至今一个像素都没验过」，
/// 那句话从那天起就过期了）。
///
/// ⭐⭐ **2026-09-20：判据的第一半改了** —— 圆形档恒带一位小数（用户拍板，落点
/// `MoneyRounding.compactFractionDigits`），于是「是不是整数」变成「在一位小数上精不精确」。
/// 实测翻转的两个值：`292.90` 与 `-0.5` 从「带 ≈」变成「不带 ≈」（它们在一位小数上精确）。
struct CircularApproximationTests {

    @Test("在一位小数上精确且 <1000 → 不带 ≈（本机实测六语印 `£999.0` 一族，数位一位没丢）")
    func exactAtOneDecimalSmallValuesArePrinted() {
        // ⭐ 后三个是 2026-09-20 那一刀**新进来**的：它们不是整数，但在一位小数上精确，
        //    于是圆里印的就是屏幕上那一位本身（`£292.9` / `£12.5` / `-£0.5`），没撒谎 ⇒ 不带 ≈。
        //    0 位档时它们全都带 ≈（印成 `£293` / `£13` / `-£1`）。
        for v in [0.0, 1.0, 12.0, 293.0, 999.0, -999.0, 292.90, 12.50, -0.5] {
            #expect(!MoneyRounding.compactPrintIsApproximate(v), "\(v) 不该带 ≈")
        }
    }

    @Test("在一位小数上不精确 → 带 ≈（£292,94 印成 £292,9，那 4 便士丢了）")
    func valuesThatDoNotFitOneDecimalAreApproximate() {
        // ⚠️ 语料里**不许**再出现 292.90 / -0.5 —— 它们 2026-09-20 起归上面那条。
        //    这里要的是「第二位小数真有货」的值。
        for v in [292.94, 292.95, 0.01, 12.125, -0.55, 999.99] {
            #expect(MoneyRounding.compactPrintIsApproximate(v), "\(v) 该带 ≈")
        }
    }

    @Test("|v| ≥ 1000 一律带 ≈ —— 含 zh 那段刻意的假阳（1000–9999 其实还没被压）")
    func largeValuesAreAlwaysApproximate() {
        for v in [1000.0, 2500.0, -2500.0, 9999.0, 12345.0] {
            #expect(MoneyRounding.compactPrintIsApproximate(v), "\(v) 该带 ≈")
        }
    }

    @Test("⛔ 阈值刻意早一档：999 精确 / 1000 起带 ≈，失败方向是「多标一个 ≈」")
    func thresholdSitsAtOneThousand() {
        #expect(!MoneyRounding.compactPrintIsApproximate(999))
        #expect(MoneyRounding.compactPrintIsApproximate(1000))
        // §7-48 那条残留就落在这一侧：`.compactName` 内部的半偶当年把 2500 压成 £2k，
        // 这里够不着它 —— 但 ≈ 一定在场，屏幕上不会出现「一个看着精确的错数」。
        // ⚠️ 那个串是 0 位档的历史相；一位小数档下 2500 印 `≈£2.5k`（本机实测），
        //    ≈ 仍然在场（`|v| >= 1000`），这条断言的理由一个字没变。
        #expect(MoneyRounding.compactPrintIsApproximate(2500))
    }
}
