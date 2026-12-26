//
//  CurrencyConversionTests.swift
//  financeTests
//
//  钉住「账单页把多币种折算成主币种」这条链路上**每一个会静默算错钱的地方**。
//
//  三组：
//  ① `ExchangeRateTable` / `MoneyRounding` / `CurrencyConversion` —— 纯换算数学。
//     期望值全部来自本机命令行实测（当时的命令行探针，已不在仓内 把这几个文件
//     逐字编译进去跑），不是凭直觉写的。
//  ② `OverviewConversion.resolve` —— 「整卡一次裁定」的五步顺序，每一步都对应一条设计裁定。
//  ③ `ExchangeRateService` —— 缓存/迁移/三态，**全部零网络**（fetcher 是注入的假货，
//     而且会数自己被调了几次）。
//
//  ⚠️ swift-testing 是并行跑的，所以这里**没有任何全局可变状态**：
//  每条测试自己造 `UserDefaults(suiteName:)` 和自己的假 fetcher。
//  一个 `static var fetcher` 会让两条测试互相踩，那种 flake 极难查。
//

import Testing
import Foundation
@testable import finance

// MARK: - 共用夹具

/// 本机 `curl https://api.exchangerate-api.com/v4/latest/GBP` 拿回来的真实值
/// （2026-08-11，166 个币种里挑出用得上的几个）。
private let liveRates: [String: Double] = [
    "GBP": 1, "CNY": 9.11, "EUR": 1.17, "JPY": 214.7,
    "CHF": 1.09, "USD": 1.35, "KWD": 0.413, "ISK": 168.0, "SEK": 13.0, "PLN": 4.94
]

private func makeTable(base: String = "GBP",
                       day: String = "2026-08-11",
                       quoteDate: String? = "2026-08-11",
                       rates: [String: Double] = liveRates) -> ExchangeRateTable {
    ExchangeRateTable.sanitized(base: base, day: day, quoteDate: quoteDate, rawRates: rates)
}

/// 把「一个币种一笔」的简写摊成折算档的入参形态。
///
/// ⚠️ 只在「这条测试关心的不是逐笔聚合」时用（定序 / 全有或全无 / rateDay / ≈ 判据…）。
/// 涉及**口径本身**的那几条必须显式写出每一笔 —— 一笔和多笔正是 §7-22 的分水岭。
func groups(_ pairs: [(String, Double)]) -> [CurrencyAmounts] {
    pairs.map { CurrencyAmounts(currency: $0.0, amounts: [$0.1]) }
}

/// 可复现的伪随机数（压测要能在 CI 上重跑出同一批数据）。
struct SeededRNG: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed &* 6364136223846793005 &+ 1442695040888963407 }
    mutating func next() -> UInt64 {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return state
    }
}

// MARK: - ① 汇率表

struct ExchangeRateTableTests {

    @Test("脏币种码进不了表：非有限 / ≤0 / 非 ISO 一律筛掉")
    func sanitizedDropsGarbage() {
        let table = makeTable(rates: ["GBP": 1, "CNY": 9.11, "EUR": 1.17,
                                      "XYZ": 0,                 // ≤0
                                      "BAD": Double.nan,        // 非有限
                                      "TOOLONG": 5,             // 不是 3 位
                                      "ZZZ": 4])                // 3 位但不是 ISO
        #expect(table.rates.count == 3)
        #expect(table.rates["XYZ"] == nil)
        #expect(table.rates["BAD"] == nil)
        #expect(table.rates["TOOLONG"] == nil)
        #expect(table.rates["ZZZ"] == nil)
    }

    @Test("base 自身恒为 1.0 —— 就算供应方忘了带")
    func baseIsAlwaysOne() {
        // 供应方实测**确实**带了 "GBP": 1，但不能依赖「对方每次都记得」：
        // 它一旦缺席，base 参与的每一次换算都返回 nil，整卡无声回退堆叠。
        let table = makeTable(base: "EUR", rates: ["GBP": 0.855, "CNY": 7.79])
        #expect(table.rates["EUR"] == 1.0)
        #expect(table.rate(from: "EUR", to: "GBP") == 0.855)
    }

    @Test("同币恒 1.0，且不查表")
    func sameCurrencyIsOne() {
        let empty = ExchangeRateTable(base: "GBP", day: "d", quoteDate: nil, rates: [:])
        #expect(empty.rate(from: "EUR", to: "EUR") == 1.0)
    }

    @Test("交叉三角：EUR→CNY 与手算 9.11/1.17 逐位相同")
    func crossTriangleMatchesHandCalculation() {
        let table = makeTable()
        #expect(table.rate(from: "EUR", to: "CNY") == 9.11 / 1.17)
    }

    @Test("往返精确等于 1.0（不是「约等于」）")
    func roundTripIsExactlyOne() throws {
        let table = makeTable()
        let there = try #require(table.rate(from: "EUR", to: "GBP"))
        let back = try #require(table.rate(from: "GBP", to: "EUR"))
        #expect(there * back == 1.0)
    }

    @Test("查不到就是 nil —— 绝不回落成 1.0")
    func unknownCurrencyIsNil() {
        // 这条是本设计最重要的一条。回落 1.0 的话，€12.50 会显示成 £12.50，
        // 而同一行下面还写着「原价 €12.50」—— 一行里两个矛盾数字且大号那个是错的。
        let table = makeTable()
        #expect(table.rate(from: "ZWL", to: "GBP") == nil)
        #expect(table.rate(from: "GBP", to: "ZWL") == nil)
    }

    @Test("大小写与空白照收")
    func normalizesInput() {
        let table = makeTable()
        #expect(table.rate(from: " eur ", to: "cny") == 9.11 / 1.17)
    }

    @Test("rateDay 优先用供应方报价日，没有才退回抓取日")
    func rateDayPrefersQuoteDate() {
        // ⚠️ 这两者不是一回事：供应方今天还没更新时，缓存 key 是今天、
        // 脚注上写的是昨天的报价日 —— 那才叫诚实。
        #expect(makeTable(day: "2026-08-11", quoteDate: "2026-08-10").rateDay == "2026-08-10")
        #expect(makeTable(day: "2026-08-11", quoteDate: nil).rateDay == "2026-08-11")
    }
}

// MARK: - ① 取整

struct MoneyRoundingTests {

    @Test("最小货币单位位数（本机 NumberFormatter 实测值）")
    func minorUnitsMatchMeasuredValues() {
        #expect(MoneyRounding.minorUnits("JPY") == 0)
        #expect(MoneyRounding.minorUnits("ISK") == 0)
        #expect(MoneyRounding.minorUnits("CLP") == 0)
        #expect(MoneyRounding.minorUnits("EUR") == 2)
        #expect(MoneyRounding.minorUnits("GBP") == 2)
        #expect(MoneyRounding.minorUnits("CNY") == 2)
        #expect(MoneyRounding.minorUnits("CHF") == 2)
        #expect(MoneyRounding.minorUnits("KWD") == 3)
    }

    @Test("认不出的币种码回落 2 位，不炸")
    func unknownCodeFallsBackToTwo() {
        #expect(MoneyRounding.minorUnits("ZZZ") == 2)
        #expect(MoneyRounding.minorUnits("") == 2)
    }

    @Test("按币种取整：日元不留小数、第纳尔留三位")
    func roundsToCurrencyMinorUnit() {
        #expect(MoneyRounding.round(1234.567, to: "JPY") == 1235)
        #expect(MoneyRounding.round(1234.567, to: "GBP") == 1234.57)
        #expect(MoneyRounding.round(1234.5674, to: "KWD") == 1234.567)
    }

    @Test("负数按绝对值就近取整，符号保留（退款折算后还是退款）")
    func roundingKeepsSign() {
        #expect(MoneyRounding.round(-12.345, to: "GBP") == -12.35)
        #expect(MoneyRounding.round(-1234.6, to: "JPY") == -1235)
    }

    /// §7-38：锁屏 `accessoryCircular` 的紧凑金额要把两位小数砍掉，而
    /// `.formatted(.currency).precision(.fractionLength(0))` 自己那一道是**半偶**
    /// （本机实测 en_GB `£12.50 → £12`），与全 App 的 `.toNearestOrAwayFromZero` 分家。
    /// ⭐ 这四条就是「半偶 vs 就近远离零」的分界点，改错舍入模式必红。
    @Test("按指定小数位取整：仍是就近远离零，不是格式化器的半偶")
    func roundsToDecimalsAwayFromZero() {
        #expect(MoneyRounding.round(12.50, decimals: 0) == 13)     // 半偶会给 12
        #expect(MoneyRounding.round(13.50, decimals: 0) == 14)     // 半偶也给 14（同侧，钉住不是巧合）
        #expect(MoneyRounding.round(-12.50, decimals: 0) == -13)
        #expect(MoneyRounding.round(292.94, decimals: 0) == 293)
        // 0 位以外的位数（留着给以后的槽用，判据与 `round(_:to:)` 共用同一个算式）。
        // ⚠️ 取值刻意用 **1.25**（二进制里精确可表示）：`1.005` 那种十进制半值在
        // double 里本来就是 `1.00499999999…`，拿它测「半值往哪边倒」测的是浮点表示、
        // 不是舍入模式 —— 这条测试第一版就是这么红的。
        // ⭐ `decimals: 1` 就是锁屏圆形档 2026-09-20 起的**生产路径**
        //   （`MoneyRounding.compactPrint` 的预取整，位数由 `compactFractionDigits` 给）——
        //   ⛔ 别当它是个没人用的备用槽删掉。
        #expect(MoneyRounding.round(1.25, decimals: 1) == 1.3)    // 半偶会给 1.2
        #expect(MoneyRounding.round(.infinity, decimals: 0) == 0)
    }

    /// §7-42：显示基准求和的**同币种档**（`times: 1`）。
    /// ⭐ 这是「堆叠档卡与日段头差一分」那条的最小复现：段头从轮 16 起就是
    /// `Σ round(aᵢ)`，而堆叠档的卡合计当时还是裸 `Σ aᵢ`。
    @Test("同币种求和也走显示基准：Σ round(aᵢ) 而不是 round(Σ aᵢ)")
    func displaySumWithoutConversion() {
        // 两笔 £0.005：逐笔取整 → 0.01 + 0.01 = £0.02；先合计再取整 → £0.01。
        #expect(MoneyRounding.displaySum([0.005, 0.005], times: 1, to: "GBP") == 0.02)
        // JPY 是 0 位小数币种，同一条数学在「一日元」这个粒度上成立。
        #expect(MoneyRounding.displaySum([0.5, 0.5], times: 1, to: "JPY") == 2)
        // ⭐ **合法输入零行为变化**：金额已经在最小单位上时它就是普通求和。
        #expect(MoneyRounding.displaySum([12.34, 5.66, -3.00], times: 1, to: "GBP") == 15.0)
    }
}

// MARK: - ① 换算与「全有或全无」

struct CurrencyBreakdownTests {

    /// 「屏幕上的合计」与「屏幕上各分量之和」相差几个最小货币单位。0 = 完全对得上。
    ///
    /// ⚠️ **绝不能写成 `total == 分量之和` 的裸 `==`。** 那个更强的说法在浮点里不成立：
    /// 三个已取整的分量加起来是 `1177.3999999999999`，而 `1177.40` 最近的那个 double
    /// 是另一个位模式 —— 本机实测当场为假（第一版断言就是这么写错的）。
    /// 用户能看见的是**最小单位**，所以断言也该在最小单位上做。
    /// 这条断言仍然有牙：改成「不取整求和」时，同一批数据会偏出 2 个最小单位。
    private func minorUnitGap(_ b: CurrencyBreakdown) -> Int {
        let scale = pow(10.0, Double(MoneyRounding.minorUnits(b.target)))
        let sum = b.components.reduce(0) { $0 + $1.converted }
        return Int((b.total * scale).rounded()) - Int((sum * scale).rounded())
    }

    @Test("⭐ 不变量：合计与分量之和逐最小单位相等（固定样本）")
    func totalEqualsSumOfRoundedComponents() throws {
        let table = makeTable()
        let b = try #require(CurrencyConversion.breakdown(
            of: groups([("EUR", 1006.32), ("CNY", 903.45), ("CHF", 212.10)]),
            to: "GBP", using: table))
        #expect(minorUnitGap(b) == 0)
    }

    @Test("⭐ 不变量：0 位小数（JPY）与 3 位小数（KWD）两档同样成立")
    func invariantHoldsAtOtherMinorUnits() throws {
        let table = makeTable()
        let input = [("EUR", 1006.32), ("CNY", 903.45), ("CHF", 212.10), ("GBP", 148.75)]
        for target in ["JPY", "KWD", "ISK"] {
            let b = try #require(CurrencyConversion.breakdown(of: groups(input), to: target, using: table))
            #expect(minorUnitGap(b) == 0)
        }
    }

    @Test("⭐ 不变量：20000 组随机**多笔**账本下，合计恒等于分量之和，零违例")
    func totalEqualsSumUnderRandomStress() {
        // ⚠️ 2026-08-14 轮 17 改了语料：每个币种现在是 1~8 **笔**，不再是一个合计。
        // 旧语料（一币一笔）在两种口径下给出同一个数，压不出 §7-22 那条 —— 那正是
        // 「按币种合计再折算」能在仓库里活到第 17 轮的原因。
        let table = makeTable()
        var rng = SeededRNG(seed: 20260811)
        let pool = ["GBP", "CNY", "EUR", "JPY", "CHF", "USD", "KWD", "ISK", "SEK", "PLN"]
        let targets = ["GBP", "JPY", "KWD", "EUR"]
        var violations = 0
        for _ in 0..<20_000 {
            var codes = Set<String>()
            let n = Int.random(in: 2...5, using: &rng)
            while codes.count < n { codes.insert(pool.randomElement(using: &rng)!) }
            let input = codes.map { code -> CurrencyAmounts in
                var amounts: [Double] = []
                for _ in 0..<Int.random(in: 1...8, using: &rng) {
                    amounts.append(Double.random(in: -500...4000, using: &rng))
                }
                return CurrencyAmounts(currency: code, amounts: amounts)
            }
            let target = targets.randomElement(using: &rng)!
            guard let b = CurrencyConversion.breakdown(of: input, to: target, using: table) else {
                violations += 1     // 池子里全是表里有的币，不该失败
                continue
            }
            if minorUnitGap(b) != 0 { violations += 1 }
            // 分量本身也必须是「逐笔取整之和」——否则上面那条 gap==0 只是在说
            // 「合计等于我自己算出来的分量」，压不到口径本身。
            for component in b.components {
                guard let group = input.first(where: { $0.currency == component.currency }) else {
                    violations += 1
                    continue
                }
                let expected = group.amounts.reduce(0.0) {
                    $0 + MoneyRounding.round($1 * component.rate, to: target)
                }
                if MoneyRounding.round(expected, to: target) != component.converted {
                    violations += 1
                }
            }
        }
        #expect(violations == 0)
    }

    @Test("⭐ 对照组：旧口径（按币种先合计再折算）与显示基准**当场分家**（证明断言有牙）")
    func aggregateThenConvertDivergesFromDisplayBasis() {
        // ⚠️ 2026-08-14 轮 17 重写：这条对照组以前拿的是「不取整求和」，
        // 那是一个从来没被采用过的稻草人。现在拿的是**真的在仓库里跑了 16 轮的那条口径**
        // （`round(桶合计 × 汇率)`，§7-22 的病灶），于是这条测试同时是：
        //   ① 显示基准断言有牙的证明；
        //   ② §7-22 的复现器 —— 它一旦不再分家，说明有人把口径改回去了。
        //
        // 本机实测（下面这批语料）：分家 **56.9%**，最大差 5 个最小单位。
        let table = makeTable()
        var rng = SeededRNG(seed: 424242)
        var divergences = 0
        var maxGap = 0
        let scale = 100.0                                   // GBP 两位小数
        for _ in 0..<5_000 {
            // 一天三杯咖啡那种语料：同币种多笔小额，正是 §7-22 的最小复现形状。
            var input: [CurrencyAmounts] = []
            for code in ["EUR", "CNY", "CHF", "JPY"] {
                var amounts: [Double] = []
                for _ in 0..<Int.random(in: 2...6, using: &rng) {
                    let raw = Double.random(in: 0...(code == "JPY" ? 4000 : 60), using: &rng)
                    amounts.append(MoneyRounding.round(raw, to: code))   // 全是合法的两位/零位小数
                }
                input.append(CurrencyAmounts(currency: code, amounts: amounts))
            }
            guard let b = CurrencyConversion.breakdown(of: input, to: "GBP", using: table) else { continue }
            // 被否决的那条：每个币种先把自己那几笔加起来，再折算，再取整。
            let legacy = MoneyRounding.round(input.reduce(0.0) {
                $0 + MoneyRounding.round($1.total * table.rate(from: $1.currency, to: "GBP")!, to: "GBP")
            }, to: "GBP")
            let gap = abs(Int((legacy * scale).rounded()) - Int((b.total * scale).rounded()))
            if gap != 0 { divergences += 1 }
            maxGap = max(maxGap, gap)
        }
        #expect(divergences > 0, "两套口径给出同一个数 —— 要么语料没覆盖到，要么口径被改回去了")
        #expect(maxGap > 0)
    }

    @Test("⭐ 全有或全无：一个币种查不到汇率，整个 breakdown 作废")
    func oneMissingRateVoidsEverything() {
        // ⛔ 绝不允许「换算了三种、漏掉第四种」的合计 —— 那是**静默少算钱**，
        // 用户看到一个像模像样的数字，而它是错的且没有任何迹象。
        let table = makeTable()
        #expect(CurrencyConversion.breakdown(of: groups([("EUR", 100), ("ZWL", 50)]),
                                             to: "GBP", using: table) == nil)
    }

    @Test("空输入 / 脏目标币 → nil")
    func emptyAndBadTargetAreNil() {
        let table = makeTable()
        #expect(CurrencyConversion.breakdown(of: [], to: "GBP", using: table) == nil)
        #expect(CurrencyConversion.breakdown(of: groups([("EUR", 100)]), to: "XX", using: table) == nil)
        #expect(CurrencyConversion.breakdown(of: groups([("EUR", 100)]), to: "ZZZ", using: table) == nil)
    }

    @Test("顺序确定：|折算值| 降序，并列按币种码升序")
    func orderingIsDeterministic() throws {
        // 字典遍历顺序每次都不一样，不定序会让 sheet 里的几行每次打开都换位置。
        let table = makeTable()
        let input = [("EUR", 100.0), ("CNY", 900.0), ("JPY", 10000.0), ("CHF", 100.0)]
        let first = try #require(CurrencyConversion.breakdown(of: groups(input), to: "GBP", using: table))
        for _ in 0..<20 {
            let again = try #require(CurrencyConversion.breakdown(of: groups(input.shuffled()),
                                                                  to: "GBP", using: table))
            #expect(again.components.map(\.currency) == first.components.map(\.currency))
        }
        let converted = first.components.map { abs($0.converted) }
        #expect(converted == converted.sorted(by: >))
    }

    @Test("并列时按币种码升序")
    func tiesBreakByCurrencyCode() throws {
        // 两个 ISO 币种给同一个汇率 → 折算值完全相同，只能靠币种码定序。
        let flat = makeTable(rates: ["GBP": 1, "EUR": 2, "CHF": 2])
        let b = try #require(CurrencyConversion.breakdown(of: groups([("CHF", 10), ("EUR", 10)]),
                                                          to: "GBP", using: flat))
        #expect(b.components.map(\.currency) == ["CHF", "EUR"])
    }

    @Test("⭐ 占比配平：屏幕上那几个整百分数加起来恒等于 100%（三个 33.33% 的老相）")
    func sharesAreApportionedToExactly100Percent() throws {
        // 改动前存的是精确比值，界面渲染成 `.fractionLength(0)` ——
        // 三个各占 33.33% 的分量在屏幕上印出 33% + 33% + 33% = **99%**。
        // 一张「解释这个数字怎么来的」的 sheet 自己印一组加不到 100 的百分比，
        // 正好把它存在的理由拆掉（§7-22 同一条纪律的百分比通道版）。
        let flat = makeTable(rates: ["GBP": 1, "EUR": 1, "CHF": 1, "USD": 1])
        let b = try #require(CurrencyConversion.breakdown(
            of: groups([("EUR", 100), ("CHF", 100), ("USD", 100)]), to: "GBP", using: flat))
        let shares = try #require(b.shares)
        // 屏幕上真正印出来的是这几个整数百分点。
        let printed = shares.map { Int(($0 * 100).rounded()) }
        #expect(printed.reduce(0, +) == 100, "屏幕上的百分比加起来是 \(printed.reduce(0, +))%")
        // 最大余数法：并列时索引小的先拿那一点（components 已定序 → 结果确定）。
        #expect(printed == [34, 33, 33])
    }

    @Test("占比配平：1000 组随机分量下恒等于 100%，且每一项都不离精确值超过 1 个百分点")
    func sharesApportionmentIsStable() throws {
        let table = makeTable()
        var rng = SeededRNG(seed: 970101)
        let pool = ["GBP", "CNY", "EUR", "JPY", "CHF", "USD"]
        for _ in 0..<1_000 {
            var codes = Set<String>()
            while codes.count < Int.random(in: 2...5, using: &rng) {
                codes.insert(pool.randomElement(using: &rng)!)
            }
            let input = codes.map { code -> CurrencyAmounts in
                var amounts: [Double] = []
                for _ in 0..<Int.random(in: 1...6, using: &rng) {
                    amounts.append(Double.random(in: 1...3000, using: &rng))
                }
                return CurrencyAmounts(currency: code, amounts: amounts)
            }
            let b = try #require(CurrencyConversion.breakdown(of: input, to: "GBP", using: table))
            let shares = try #require(b.shares)          // 全正分量 → 一定有值
            let printed = shares.map { Int(($0 * 100).rounded()) }
            #expect(printed.reduce(0, +) == 100)
            for (index, component) in b.components.enumerated() {
                let exact = component.converted / b.total * 100
                #expect(abs(Double(printed[index]) - exact) < 1.0,
                        "配平把 \(exact)% 印成了 \(printed[index])%")
            }
        }
    }

    @Test("占比：全正分量才给，含负分量或合计 ≤0 一律 nil")
    func sharesOnlyWhenMeaningful() throws {
        // 「占 -37%」「占 320%」只会让人以为 App 算错了。少显示一个数远好过
        // 显示一个需要解释的数。
        let table = makeTable()
        let positive = try #require(CurrencyConversion.breakdown(
            of: groups([("EUR", 1000), ("CNY", 500)]), to: "GBP", using: table))
        let shares = try #require(positive.shares)
        #expect(abs(shares.reduce(0, +) - 1.0) < 1e-9)

        let mixed = try #require(CurrencyConversion.breakdown(
            of: groups([("EUR", 1000), ("CNY", -500)]), to: "GBP", using: table))
        #expect(mixed.shares == nil)

        let zero = try #require(CurrencyConversion.breakdown(
            of: groups([("EUR", 0), ("CNY", 0)]), to: "GBP", using: table))
        #expect(zero.shares == nil)
        #expect(zero.total == 0)
    }

    @Test("退款（负数）折算后仍是负数")
    func refundsStayNegative() throws {
        let table = makeTable()
        let b = try #require(CurrencyConversion.breakdown(of: groups([("EUR", -42.28), ("CNY", 100)]),
                                                          to: "GBP", using: table))
        let eur = try #require(b.components.first { $0.currency == "EUR" })
        #expect(eur.converted < 0)
    }

    @Test("分量携带的 rate 与表里查出来的一致（sheet 上写的算式必须能对上）")
    func componentCarriesTheRateItUsed() throws {
        let table = makeTable()
        let b = try #require(CurrencyConversion.breakdown(of: groups([("EUR", 100), ("CNY", 100)]),
                                                          to: "GBP", using: table))
        for component in b.components {
            #expect(component.rate == table.rate(from: component.currency, to: "GBP"))
            // 一个币种只有一笔时两套口径重合 —— 所以这条**不能**当成口径的判据，
            // 口径本身钉在下面 `componentIsPerRowSumNotConvertedTotal` 那条上。
            #expect(component.converted
                    == MoneyRounding.round(component.original * component.rate, to: "GBP"))
        }
    }

    @Test("⭐ 分量 = 逐笔折算取整之和，不是 round(原币合计 × 汇率)（§7-22 的最小复现）")
    func componentIsPerRowSumNotConvertedTotal() throws {
        // 欧洲用户的一天：主币种 GBP，同一天三杯 €2,45，1 EUR = 0.855 GBP。
        //   · 显示基准（现在）：2.45×0.855 = 2.09475 → £2,09，×3 = **£6,27**
        //     —— 正是屏幕上那三行加起来的数。
        //   · 旧口径：(2.45×3)×0.855 = 6.28425 → **£6,28**，与同屏的日期段头差一分。
        let table = ExchangeRateTable.sanitized(base: "EUR", day: "2026-08-14", quoteDate: nil,
                                                rawRates: ["EUR": 1.0, "GBP": 0.855])
        let b = try #require(CurrencyConversion.breakdown(
            of: [CurrencyAmounts(currency: "EUR", amounts: [2.45, 2.45, 2.45])],
            to: "GBP", using: table))
        #expect(b.total == 6.27)
        #expect(b.components[0].converted == 6.27)
        // 原币净额照旧是原始和（sheet 上那行「€7,35 · 1 EUR ≈ 0.855 GBP」要用它）。
        #expect(abs(b.components[0].original - 7.35) < 1e-9)
        // ⛔ 别让它变回这个数。
        #expect(MoneyRounding.round(7.35 * 0.855, to: "GBP") == 6.28)
    }

    @Test("3 位小数币种（BHD/KWD）在逐笔取整下同样成立")
    func perRowRoundingHoldsAtThreeDecimals() throws {
        // A2 的语料：3 位小数的目标币，逐笔取整的粒度比两位小数细十倍，
        // 「合计 = 分量之和 = 逐笔之和」这三条必须原样成立。
        let table = makeTable(rates: ["GBP": 1, "KWD": 0.413, "BHD": 0.377, "EUR": 1.17])
        for target in ["KWD", "BHD"] {
            let rate = try #require(table.rate(from: "EUR", to: target))
            let amounts = [2.45, 12.125, 0.005, 999.99, 33.33]
            let b = try #require(CurrencyConversion.breakdown(
                of: [CurrencyAmounts(currency: "EUR", amounts: amounts)],
                to: target, using: table))
            #expect(MoneyRounding.minorUnits(target) == 3)
            let byRow = amounts.reduce(0.0) { $0 + MoneyRounding.round($1 * rate, to: target) }
            #expect(b.total == MoneyRounding.round(byRow, to: target))
        }
    }

    @Test("目标币自己那一行汇率恒为 1，原值不变")
    func targetCurrencyComponentIsIdentity() throws {
        let table = makeTable()
        let b = try #require(CurrencyConversion.breakdown(of: groups([("GBP", 250.5), ("EUR", 100)]),
                                                          to: "GBP", using: table))
        let gbp = try #require(b.components.first { $0.currency == "GBP" })
        #expect(gbp.rate == 1.0)
        #expect(gbp.converted == 250.5)
    }

    @Test("rateDay 从表上带过来")
    func breakdownCarriesRateDay() throws {
        let table = makeTable(day: "2026-08-11", quoteDate: "2026-08-10")
        let b = try #require(CurrencyConversion.breakdown(of: groups([("EUR", 10), ("CNY", 10)]),
                                                          to: "GBP", using: table))
        #expect(b.rateDay == "2026-08-10")
    }
}

// MARK: - ② 整卡一次裁定

struct OverviewConversionTests {

    @Test("触发判据：恰好 ≥2 个不同币种")
    func needsRatesCountsDistinctCurrencies() {
        #expect(OverviewConversion.needsRates(spent: []) == false)
        #expect(OverviewConversion.needsRates(spent: groups([("EUR", 100)])) == false)
        #expect(OverviewConversion.needsRates(spent: groups([("EUR", 100), ("GBP", 50)])) == true)
        // 大小写不同的同一个币种**不算两种**
        #expect(OverviewConversion.needsRates(spent: groups([("EUR", 100), ("eur", 50)])) == false)
        // 空币种码不计数
        #expect(OverviewConversion.needsRates(spent: groups([("EUR", 100), ("", 50)])) == false)
        // 两个入口必须落到同一段判定（打网那一侧手里只有一组码）。
        #expect(OverviewConversion.needsRates(currencies: ["EUR", "eur"]) == false)
        #expect(OverviewConversion.needsRates(currencies: ["EUR", "GBP"]) == true)
    }

    @Test("没有表 → 回退堆叠")
    func noTableFallsBack() {
        #expect(OverviewConversion.resolve(spent: groups([("EUR", 100), ("GBP", 50)]),
                                           upcoming: [], previous: [],
                                           target: "GBP", table: nil) == nil)
    }

    @Test("单币种 → 回退堆叠（就算表在手上）")
    func singleCurrencyFallsBackEvenWithTable() {
        // 折算判据与网络判据是**同一个函数**，所以这里回退与「零请求」是一件事。
        #expect(OverviewConversion.resolve(spent: groups([("EUR", 100)]),
                                           upcoming: groups([("GBP", 20)]),
                                           previous: groups([("EUR", 90)]),
                                           target: "GBP", table: makeTable()) == nil)
    }

    @Test("⭐ 裁定④：待付里有一个币种折算不了 → **整卡**回退，不是只丢待付")
    func upcomingFailureCollapsesWholeCard() {
        // 一张卡上一个数合并了、另一个数堆叠着，用户无法判断哪个能横向比较。
        #expect(OverviewConversion.resolve(spent: groups([("EUR", 100), ("GBP", 50)]),
                                           upcoming: groups([("ZWL", 20)]),
                                           previous: [],
                                           target: "GBP", table: makeTable()) == nil)
    }

    @Test("⭐ 裁定④的例外：上月折算不了只丢差额，本月合计照给")
    func previousFailureOnlyDropsDelta() throws {
        // 上个月的问题不该毁掉这个月的数字。
        let r = try #require(OverviewConversion.resolve(spent: groups([("EUR", 100), ("GBP", 50)]),
                                                        upcoming: [],
                                                        previous: groups([("ZWL", 999)]),
                                                        target: "GBP", table: makeTable()))
        #expect(r.delta == nil)
        #expect(r.spent.total > 0)
    }

    @Test("⭐ 裁定⑥：上月一笔账都没有 → 不报差额（假基线比没有基线更糟）")
    func emptyPreviousMonthReportsNoDelta() throws {
        let r = try #require(OverviewConversion.resolve(spent: groups([("EUR", 100), ("GBP", 50)]),
                                                        upcoming: [], previous: [],
                                                        target: "GBP", table: makeTable()))
        #expect(r.delta == nil)
    }

    @Test("⭐ 裁定⑤：差额 = 本月折算合计 − 上月折算合计（同一张表 = 恒定汇率）")
    func deltaUsesConstantCurrency() throws {
        let table = makeTable()
        let spent = groups([("EUR", 1000), ("GBP", 100)])
        let previous = groups([("EUR", 800), ("GBP", 100)])
        let r = try #require(OverviewConversion.resolve(spent: spent, upcoming: [],
                                                        previous: previous,
                                                        target: "GBP", table: table))
        let a = try #require(CurrencyConversion.breakdown(of: spent, to: "GBP", using: table))
        let b = try #require(CurrencyConversion.breakdown(of: previous, to: "GBP", using: table))
        #expect(r.delta == MoneyRounding.round(a.total - b.total, to: "GBP"))
        // 两边用的是同一张表：差额里没有汇率变动，只有消费变化。
        #expect((r.delta ?? 0) > 0)
    }

    @Test("待付为空 → upcoming 是 nil，但**不是**失败")
    func emptyUpcomingIsNotAFailure() throws {
        let r = try #require(OverviewConversion.resolve(spent: groups([("EUR", 100), ("GBP", 50)]),
                                                        upcoming: [], previous: [],
                                                        target: "GBP", table: makeTable()))
        #expect(r.upcoming == nil)
    }

    @Test("已花与待付同时折算成同一个目标币")
    func bothBlocksConvertTogether() throws {
        let r = try #require(OverviewConversion.resolve(spent: groups([("EUR", 100), ("GBP", 50)]),
                                                        upcoming: groups([("CHF", 200)]),
                                                        previous: [],
                                                        target: "GBP", table: makeTable()))
        #expect(r.spent.target == "GBP")
        #expect(r.upcoming?.target == "GBP")
    }

    @Test("本月有脏币种码 → 整卡回退（不是把那一项悄悄丢掉）")
    func dirtyCurrencyInSpentFallsBack() {
        #expect(OverviewConversion.resolve(spent: groups([("EUR", 100), ("ZWL", 50)]),
                                           upcoming: [], previous: [],
                                           target: "GBP", table: makeTable()) == nil)
    }
}

// MARK: - ③ 汇率服务（全部零网络）

/// 假 fetcher。**会数自己被调了几次** —— 「单币种零请求」那条硬约束靠它证明。
private final class CountingFetcher: ExchangeRateFetching {
    /// nil = 这次抓取要失败。
    let result: ExchangeRateTable?
    private(set) var calls = 0

    init(result: ExchangeRateTable?) { self.result = result }

    func fetch(base: String) async throws -> ExchangeRateTable {
        calls += 1
        guard let result else { throw URLError(.notConnectedToInternet) }
        // base 换了就给一张以新 base 为中心的表（真实实现就是这样）。
        return ExchangeRateTable.sanitized(base: base, day: result.day,
                                           quoteDate: result.quoteDate, rawRates: result.rates)
    }
}

/// 每条测试一个独立 suite —— swift-testing 并行跑，共用 `.standard` 会互相踩。
private func makeDefaults() -> UserDefaults {
    let name = "fx-test-\(UUID().uuidString)"
    return UserDefaults(suiteName: name)!
}

/// 收尾：把这条测试自己那份 suite 清空。
/// ⚠️ 只清自己的 —— 别去碰 `.standard`，那是用户真实的偏好存储。
private func destroy(_ defaults: UserDefaults) {
    for key in defaults.dictionaryRepresentation().keys { defaults.removeObject(forKey: key) }
}

struct ExchangeRateServiceTests {

    private let fixedToday = { Date(timeIntervalSince1970: 1_786_000_000) }   // 固定的「今天」

    private var todayString: String { ExchangeRateService.dayString(fixedToday()) }

    @Test("⭐ 硬约束：单币种月份一次网络请求都不打")
    func singleCurrencyMakesZeroRequests() async {
        // 这是用户点名的硬约束。判据与「卡片走不走折算档」是同一个函数
        // （`OverviewConversion.needsRates`），所以不可能出现「打了网却不换算」。
        let defaults = makeDefaults()
        defer { destroy(defaults) }
        let fetcher = CountingFetcher(result: makeTable())
        let service = ExchangeRateService(fetcher: fetcher, defaults: defaults, today: fixedToday)

        let status = await service.status(currencies: ["EUR"], target: "GBP")

        #expect(fetcher.calls == 0)
        #expect(status == .unavailable)
        #expect(status.table == nil)
    }

    @Test("⭐ 零币种（空月份）同样零请求")
    func emptyMonthMakesZeroRequests() async {
        let defaults = makeDefaults()
        defer { destroy(defaults) }
        let fetcher = CountingFetcher(result: makeTable())
        let service = ExchangeRateService(fetcher: fetcher, defaults: defaults, today: fixedToday)

        _ = await service.status(currencies: [], target: "GBP")
        #expect(fetcher.calls == 0)
    }

    @Test("⭐ 同一个币种的大小写变体不算两种 —— 仍然零请求")
    func caseVariantsOfOneCurrencyStillZeroRequests() async {
        let defaults = makeDefaults()
        defer { destroy(defaults) }
        let fetcher = CountingFetcher(result: makeTable())
        let service = ExchangeRateService(fetcher: fetcher, defaults: defaults, today: fixedToday)

        _ = await service.status(currencies: ["eur", "EUR", " EUR "], target: "GBP")
        #expect(fetcher.calls == 0)
    }

    @Test("多币种 → 打一次网、写缓存、返回 fresh")
    func multiCurrencyFetchesOnceAndCaches() async throws {
        let defaults = makeDefaults()
        defer { destroy(defaults) }
        let fetcher = CountingFetcher(result: makeTable(day: todayString))
        let service = ExchangeRateService(fetcher: fetcher, defaults: defaults, today: fixedToday)

        let status = await service.status(currencies: ["EUR", "GBP"], target: "GBP")

        #expect(fetcher.calls == 1)
        #expect(status.isStale == false)
        let table = try #require(status.table)
        #expect(table.rates["EUR"] == 1.17)
        #expect(service.readCache() != nil)
    }

    @Test("今天已经取到过 → 第二次不打网")
    func sameDayCacheHitSkipsNetwork() async {
        let defaults = makeDefaults()
        defer { destroy(defaults) }
        let fetcher = CountingFetcher(result: makeTable(day: todayString))
        let service = ExchangeRateService(fetcher: fetcher, defaults: defaults, today: fixedToday)

        _ = await service.status(currencies: ["EUR", "GBP"], target: "GBP")
        _ = await service.status(currencies: ["EUR", "GBP"], target: "GBP")
        _ = await service.status(currencies: ["EUR", "CHF", "GBP"], target: "GBP")

        #expect(fetcher.calls == 1)
    }

    @Test("⭐ 主币种变了 → 缓存失效，按新 base 重抓")
    func changingHomeCurrencyInvalidatesCache() async throws {
        // 判据是 `cached.day == today && cached.base == target`。少了 base 那一半，
        // 用户在设置里换了主币种之后，表的中心会一整天停在旧币种上。
        let defaults = makeDefaults()
        defer { destroy(defaults) }
        let fetcher = CountingFetcher(result: makeTable(day: todayString))
        let service = ExchangeRateService(fetcher: fetcher, defaults: defaults, today: fixedToday)

        _ = await service.status(currencies: ["EUR", "GBP"], target: "GBP")
        let second = await service.status(currencies: ["EUR", "GBP"], target: "EUR")

        #expect(fetcher.calls == 2)
        #expect(try #require(second.table).base == "EUR")
    }

    @Test("网络失败 + 有旧表 → stale（且**不覆盖**缓存）")
    func failureWithCacheGivesStale() async throws {
        let defaults = makeDefaults()
        defer { destroy(defaults) }

        // 先用昨天的日期把一张表种进缓存。
        let seeded = ExchangeRateService(fetcher: CountingFetcher(result: makeTable(day: "2026-08-10")),
                                         defaults: defaults, today: fixedToday)
        _ = await seeded.status(currencies: ["EUR", "GBP"], target: "GBP")

        // 今天断网。
        let offline = CountingFetcher(result: nil)
        let service = ExchangeRateService(fetcher: offline, defaults: defaults, today: fixedToday)
        let status = await service.status(currencies: ["EUR", "GBP"], target: "GBP")

        #expect(offline.calls == 1)          // 缓存是昨天的 → 确实试了一次
        #expect(status.isStale)
        #expect(try #require(status.table).rates["EUR"] == 1.17)
        // ⚠️ 失败不许写缓存，否则今天就再也不会重试了。
        #expect(try #require(service.readCache()).day == "2026-08-10")
    }

    @Test("网络失败 + 一点缓存都没有 → unavailable（绝不编一个汇率）")
    func failureWithoutCacheGivesUnavailable() async {
        let defaults = makeDefaults()
        defer { destroy(defaults) }
        let service = ExchangeRateService(fetcher: CountingFetcher(result: nil),
                                          defaults: defaults, today: fixedToday)
        let status = await service.status(currencies: ["EUR", "GBP"], target: "GBP")
        #expect(status == .unavailable)
        #expect(status.table == nil)
    }

    @Test("脏的主币种码不会被拼进请求 —— 回落设备地区币，仍然只打一次")
    func dirtyTargetFallsBackToSystemDefault() async throws {
        let defaults = makeDefaults()
        defer { destroy(defaults) }
        let fetcher = CountingFetcher(result: makeTable(day: todayString))
        let service = ExchangeRateService(fetcher: fetcher, defaults: defaults, today: fixedToday)

        let status = await service.status(currencies: ["EUR", "GBP"], target: "NOTACODE")
        #expect(fetcher.calls == 1)
        #expect(try #require(status.table).base == HomeCurrency.systemDefault)
    }

    @Test("只剩 base 一条的表当没有 —— 那种表换算不了任何东西")
    func degenerateTableIsTreatedAsMissing() async {
        let defaults = makeDefaults()
        defer { destroy(defaults) }
        let lonely = ExchangeRateTable.sanitized(base: "GBP", day: "2026-08-11",
                                                 quoteDate: nil, rawRates: ["GBP": 1])
        let service = ExchangeRateService(fetcher: CountingFetcher(result: lonely),
                                          defaults: defaults, today: fixedToday)
        // 假 fetcher 会原样交出这张退化表（真实 fetcher 会抛错），
        // 缓存层的第二道闸把它挡掉。
        _ = await service.status(currencies: ["EUR", "GBP"], target: "GBP")
        #expect(service.readCache() == nil)
    }

    // MARK: 存量迁移

    @Test("⭐ 存量迁移：旧的单汇率缓存变成一张两条目的表，旧 key 删掉")
    func migratesLegacySingleRateCache() throws {
        // 不迁移的话，**升级当天正好断网的老用户会从「有旧汇率」掉到「完全没有」** ——
        // 一次纯粹由重构造成的功能倒退。
        let defaults = makeDefaults()
        defer { destroy(defaults) }
        defaults.set(["rate": 9.12, "day": "2026-07-19"], forKey: ExchangeRateService.legacyCacheKey)

        ExchangeRateService.migrateLegacyCacheIfNeeded(defaults)

        #expect(defaults.object(forKey: ExchangeRateService.legacyCacheKey) == nil)
        let service = ExchangeRateService(fetcher: CountingFetcher(result: nil), defaults: defaults)
        let table = try #require(service.readCache())
        #expect(table.base == "GBP")
        #expect(table.day == "2026-07-19")
        #expect(table.rates["CNY"] == 9.12)
        #expect(table.rates["GBP"] == 1.0)
        // quoteDate 刻意留 nil：旧缓存里那个日期是**我们抓取的那天**，不是供应方报价日。
        // rateDay 回落到 day，屏幕上的字与填 day 逐字相同，但没在存储里记一句我们并不知道的事。
        #expect(table.quoteDate == nil)
        #expect(table.rateDay == "2026-07-19")
    }

    @Test("迁移是幂等的，跑几次都一样")
    func migrationIsIdempotent() throws {
        let defaults = makeDefaults()
        defer { destroy(defaults) }
        defaults.set(["rate": 9.12, "day": "2026-07-19"], forKey: ExchangeRateService.legacyCacheKey)

        ExchangeRateService.migrateLegacyCacheIfNeeded(defaults)
        ExchangeRateService.migrateLegacyCacheIfNeeded(defaults)
        ExchangeRateService.migrateLegacyCacheIfNeeded(defaults)

        let service = ExchangeRateService(fetcher: CountingFetcher(result: nil), defaults: defaults)
        #expect(try #require(service.readCache()).rates["CNY"] == 9.12)
    }

    @Test("新表已经在了 → 旧 key 直接丢掉，不覆盖新表")
    func migrationNeverOverwritesANewerTable() async throws {
        let defaults = makeDefaults()
        defer { destroy(defaults) }
        let service = ExchangeRateService(fetcher: CountingFetcher(result: makeTable(day: "2026-08-11")),
                                          defaults: defaults, today: fixedToday)
        _ = await service.status(currencies: ["EUR", "GBP"], target: "GBP")
        defaults.set(["rate": 1.0, "day": "2020-01-01"], forKey: ExchangeRateService.legacyCacheKey)

        ExchangeRateService.migrateLegacyCacheIfNeeded(defaults)

        #expect(defaults.object(forKey: ExchangeRateService.legacyCacheKey) == nil)
        #expect(try #require(service.readCache()).rates["EUR"] == 1.17)
    }

    @Test("坏的旧缓存（负汇率 / 缺字段）不迁移，也不崩")
    func brokenLegacyCacheIsDropped() {
        let defaults = makeDefaults()
        defer { destroy(defaults) }
        let service = ExchangeRateService(fetcher: CountingFetcher(result: nil), defaults: defaults)

        defaults.set(["rate": -3.0, "day": "2026-07-19"], forKey: ExchangeRateService.legacyCacheKey)
        ExchangeRateService.migrateLegacyCacheIfNeeded(defaults)
        #expect(service.readCache() == nil)

        defaults.set(["day": "2026-07-19"], forKey: ExchangeRateService.legacyCacheKey)
        ExchangeRateService.migrateLegacyCacheIfNeeded(defaults)
        #expect(service.readCache() == nil)
    }

    @Test("历史 Rate_* 垃圾 key 顺手清掉")
    func purgesLegacyDatedKeys() async {
        let defaults = makeDefaults()
        defer { destroy(defaults) }
        defaults.set(9.0, forKey: "Rate_08/08/2026")
        defaults.set(9.1, forKey: "Rate_08/09/2026")
        let service = ExchangeRateService(fetcher: CountingFetcher(result: makeTable(day: todayString)),
                                          defaults: defaults, today: fixedToday)

        _ = await service.status(currencies: ["EUR", "GBP"], target: "GBP")

        #expect(defaults.object(forKey: "Rate_08/08/2026") == nil)
        #expect(defaults.object(forKey: "Rate_08/09/2026") == nil)
    }

    // MARK: 日期

    @Test("dayString 固定 POSIX，不随地区变")
    func dayStringIsPosix() {
        let date = Date(timeIntervalSince1970: 1_786_000_000)
        let s = ExchangeRateService.dayString(date)
        #expect(s.count == 10)
        #expect(s.filter { $0 == "-" }.count == 2)
    }

    @Test("dayLabel 认不出的输入原样返回，不炸")
    func dayLabelPassesThroughGarbage() {
        #expect(ExchangeRateService.dayLabel("not-a-date", lang: "en") == "not-a-date")
    }
}
