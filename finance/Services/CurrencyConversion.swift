// 文件名: CurrencyConversion.swift
//
// 汇率表 + 换算数学 + 「概览卡这一张卡到底折不折算」的裁定。
//
// **纯 Foundation**：零 SwiftUI、零 SwiftData、零网络。这不是洁癖 ——
// 这一层是「屏幕上那个合计到底对不对」的唯一答案，它必须能在命令行里
// 用几万组随机数据压测，而 SwiftData / URLSession 一旦进来这件事就做不成了。
// 网络与缓存在隔壁 `ExchangeRateService.swift`，界面在 `CurrencyBreakdownSheet.swift`。
//
// ⚠️ 全 App 唯一的求和合并点就在这个文件里。`DesignSystem.StatBlock` 内部
// **没有任何 reduce 路径**（那是结构性约束，见它的类型注释）—— 换算与求和只在这里发生，
// 组件永远只拿到**一个**已经算好的 `Value`。

import Foundation

/// One conversion tier for the whole calendar month; missing any rate preserves original currencies.
enum CalendarMonthConversion {
    static func resolve(currencies: [String], target: String,
                        table: ExchangeRateTable?) -> (target: String, table: ExchangeRateTable)? {
        guard OverviewConversion.needsRates(currencies: currencies),
              let table,
              currencies.allSatisfy({ table.rate(from: $0, to: target) != nil })
        else { return nil }
        return (target, table)
    }
}

// MARK: - 汇率表

/// 一次抓取拿回来的整张汇率表。
///
/// 以前这一层是**一个 Double**（写死的 GBP→CNY）。换成表之后：
/// 供应方一次返回 166 个币种（本机实测 `latest/GBP`：EUR/CHF/SEK/NOK/DKK/PLN/CZK/HUF/
/// RON/TRY/ISK 欧洲档一个不缺），任意两币之间都能交叉换算，不再有「维护中的币种对」这回事。
struct ExchangeRateTable: Equatable {

    /// 抓取时用的 base（= 抓取那一刻的主币种）。
    /// 主币种变了就要重抓 —— 判据在 `ExchangeRateService.status`。
    let base: String

    /// **我们抓到它的那一天**（"yyyy-MM-dd"，POSIX）。缓存有效期用它。
    let day: String

    /// **供应方自报的报价日**（响应里的 `date` 字段）。脚注上写给用户看的是它。
    ///
    /// ⚠️ 和 `day` 不是一回事，这个区分是刻意的：供应方今天还没更新报价时，
    /// `day` 是今天（缓存有效）、`quoteDate` 是昨天 —— 脚注上如实写昨天，**这才叫诚实**。
    /// 老版本迁移过来的表没有这个字段（那时候压根没存），所以是 optional。
    let quoteDate: String?

    /// `1 base = rates[X] 个 X`。**已过滤**：非有限 / ≤0 / 非 ISO 的条目一律不收。
    let rates: [String: Double]

    /// 脚注上该写哪一天。有供应方报价日就用它，没有就退回抓取日。
    var rateDay: String { quoteDate ?? day }

    /// 从 `from` 换到 `to` 的汇率（`1 from = 返回值 个 to`）。查不到返回 nil。
    ///
    /// 三条路径：
    /// · 同币 → 恒 1.0（**不查表**：即使表被清空也该成立）；
    /// · base ↔ 他币 → 直接取（`rates[base]` 由 `sanitized` 保证为 1.0）；
    /// · 他币 ↔ 他币 → 交叉三角 `rates[to] / rates[from]`。
    ///
    /// 本机实测（`Probe.swift`）：`EUR→CNY` 与手算 `9.11/1.17` 逐位相同，
    /// `EUR→GBP→EUR` 往返**精确等于 1.0**。
    func rate(from: String, to: String) -> Double? {
        let f = from.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let t = to.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if f == t { return 1.0 }
        guard let rf = rates[f], let rt = rates[t], rf.isFinite, rt.isFinite, rf > 0, rt > 0 else {
            return nil
        }
        let r = rt / rf
        return (r.isFinite && r > 0) ? r : nil
    }

    /// 建表的唯一入口。**别用逐字段的 memberwise init 绕过它** —— 脏码筛选在这里。
    ///
    /// 供应方的 `rates` 里混着 App 认不出的代码（旧的、地区性的、加密货币），
    /// 让它们进表的后果不是「多几行」而是**静默算错钱**：一个 `0` 或 `NaN` 的汇率
    /// 会让某个分量变成 0 或 NaN，而合计照样算得出来。
    static func sanitized(base: String,
                          day: String,
                          quoteDate: String?,
                          rawRates: [String: Double]) -> ExchangeRateTable {
        let b = base.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        var clean: [String: Double] = [:]
        clean.reserveCapacity(rawRates.count)
        for (code, value) in rawRates {
            let c = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            guard value.isFinite, value > 0, DraftAudit.isKnownCurrencyCode(c) else { continue }
            clean[c] = value
        }
        // base 自身必须是 1.0。供应方实测**确实**带了 `"GBP": 1`，但一个只依赖
        // 「对方每次都记得带」的不变量不值得依赖 —— 它一旦缺席，base 参与的每一次
        // 换算都会直接返回 nil，整卡无声回退堆叠。
        if DraftAudit.isKnownCurrencyCode(b) { clean[b] = 1.0 }
        return ExchangeRateTable(base: b, day: day, quoteDate: quoteDate, rates: clean)
    }
}

// MARK: - 取整

// ⚠️ `MoneyRounding` 已于 2026-08-14 轮 17 搬到 `Services/MoneyRounding.swift`
// （逐字未改 + 新增 `displaySum`）。搬的理由：widget 扩展要编同一套取整（§7-27），
// 而本文件依赖 `DraftAudit`，整文件进 widget target 会把半个数据层拖进去。

// MARK: - 折算档的入参形态

/// 「一个币种 + 它在这一组里的**每一笔**原始金额」。
///
/// ⭐ **折算档唯一合法的入参形态**（2026-08-14 轮 17 裁定，修 §7-22）。
/// 以前这一层吃的是 `[(currency, total)]`——一个**已经加好的合计**，
/// 而显示基准（`MoneyRounding.displaySum`）要求折算与取整发生在**每一笔**上。
/// 一个加好的合计再也拆不回来，于是「按币种合计→折算→取整」与屏幕上
/// 「逐笔折算取整→求和」在 56.9% 的多币种月份上差一分（§7-22）。
///
/// ⛔ **别在构造它之前先把金额加起来**。要一个合计时读 `total`，
/// 而不是反过来拿合计去构造一个只有一笔的 `CurrencyAmounts`——
/// 那正是被否决的那条路径（唯一的例外是 `single(_:_:)`，见它的注释）。
struct CurrencyAmounts: Equatable {

    /// 原币种码。
    let currency: String

    /// 每一笔的**原始**金额（未取整、带符号：退款是负数）。
    let amounts: [Double]

    /// 原币净额（= 堆叠档屏幕上那个数）。存起来而不是每次 `reduce`：
    /// 排序判据要读它，一万笔的桶在比较里反复求和会把纯函数拖成瓶颈。
    ///
    /// ⭐ **它也走显示基准**（`Σ round(aᵢ)`，2026-08-15 轮 18 修 §7-42）：折算档从轮 17
    /// 起就是 `MoneyRounding.displaySum(…, times: rate)`，而堆叠档这一支当时留着裸
    /// `reduce(0,+)` —— 于是**单币种账本**上亚最小单位金额（£0.005 × 2）会让概览卡
    /// 与日期段头差一分（段头从轮 16 起就是逐笔取整再求和，见
    /// `TransactionListView.dayTotals`）。`times: 1` = 不折算、只按本币最小单位逐笔取整。
    /// ⚠️ **对合法输入零行为变化**：金额已经在最小单位上时 `round` 是恒等映射
    /// （`DisplayBasisFuzzTests` 有一条压测钉着这句话）。
    let total: Double

    init(currency: String, amounts: [Double]) {
        self.currency = currency
        self.amounts = amounts
        self.total = MoneyRounding.displaySum(amounts, times: 1, to: currency)
    }

    /// **真的只有一笔**时的便捷形态：详情页那一笔、榜单里的一行、最大一笔。
    ///
    /// ⛔ 别拿它包一个**桶合计**（分类胶囊 / Top3 / 退款胶囊；两种胶囊 2026-09-03 随概览卡胶囊带删了，
    /// 今天的桶合计在回顾页 Top3、退款分子与分析页的分类桶）——那等于把
    /// 被否决的「先合计再折算」偷偷放回来。那些地方要传桶里的每一笔
    /// （`ReviewDigest.CategoryBucket.amounts`）。
    static func single(_ currency: String, _ amount: Double) -> CurrencyAmounts {
        CurrencyAmounts(currency: currency, amounts: [amount])
    }
}

// MARK: - 分币种明细

/// 「已花 ≈ £1,177.40」这个数字背后的**算式**：每个原币分量、它的汇率、折算后的值。
///
/// 明细 sheet 直接渲染它；概览卡只用 `total`。
struct CurrencyBreakdown: Equatable {

    /// 一个原币分量。
    struct Component: Equatable, Identifiable {
        /// 原币种码。
        let currency: String
        /// 该币种的原始净额（退款是负数，原样带着）。
        let original: Double
        /// **显示基准**下折算到目标币的值：`Σ round(每一笔 × rate)`
        /// —— 就是屏幕上这个币种那几行加起来的数（`MoneyRounding.displaySum`）。
        /// ⛔ 不是 `round(original × rate)`：那两个数在 56.9% 的多币种月份上差一分（§7-22）。
        let converted: Double
        /// `1 currency = rate 个 target`。
        let rate: Double
        var id: String { currency }
    }

    /// 折算到哪个币种。
    let target: String

    /// 合计。
    ///
    /// **不变量（有单测钉着）**：`total` 与 `components.map(\.converted).reduce(0,+)`
    /// **逐最小货币单位相等** —— 屏幕上的合计恒等于屏幕上各分量之和。
    ///
    /// ⚠️ 刻意**不是**「二进制逐位相等」，那个更强的说法在浮点里根本不成立：
    /// 三个已取整的分量加起来是 `1177.3999999999999`，而 `1177.40` 最近的那个 double
    /// 是另一个位模式，`==` 当场为假（本机实测抓到的，第一版断言就写错在这里）。
    /// 把加法尾巴抹掉正是这里对和再取一次整的理由 —— 它不改变任何一个最小单位的值，
    /// 只保证存下来的是「£1,177.40 最近的那个 double」而不是「差半个 ULP 的那个」。
    let total: Double

    /// 分量，`|converted|` 降序、并列按币种码升序。
    ///
    /// **顺序必须是确定的**：字典遍历顺序每次都不一样，不定序会让 sheet 里的几行
    /// 每次打开都换位置，看着像 bug（同款理由见 `TransactionManager.monthTotals`）。
    let components: [Component]

    /// 每个分量占合计的比例，与 `components` 同序。
    ///
    /// **nil = 占比这件事在这组数据上没有意义**，界面就不显示占比：
    /// 含负分量（某个币种整月净退款）或合计 ≤ 0 时，「占 -37%」「占 320%」这种数字
    /// 只会让人以为 App 算错了。少显示一个数远好过显示一个需要解释的数。
    ///
    /// ⭐ **这里存的已经是「屏幕上那个整百分点 ÷ 100」，和恒等于 1**（轮 17）。
    /// 界面用 `.percent.precision(.fractionLength(0))` 渲染它，于是 sheet 上那几个
    /// 百分数**加起来一定是 100%**。以前存的是精确比值，三个各 33.33% 的分量
    /// 会在屏幕上印出 33+33+33 = **99%** —— 与 §7-22 同一类「屏幕上的合计
    /// 不等于可见组成部分之和」，只是发生在百分比通道上。
    /// 配平走**最大余数法**（Hare quota），见 `apportion`。
    let shares: [Double]?

    /// 脚注上该写的汇率日期（供应方报价日，退化时是抓取日）。
    let rateDay: String

    /// 这个数**真的折算过**吗 —— 至少有一个分量的原币不是目标币。
    ///
    /// ⭐ **全 App「≈」的唯一判据**（§7-17 裁定：≈ 只标真折算过的数）。
    /// 修的是一屏两套口径：概览卡的分类胶囊、分币种 sheet 的本币行原来只要**整卡走了
    /// 折算档**就一律贴「≈」，于是根本没换过算的 GBP 桶印着「≈ £180,10」，而同一屏
    /// 的日期段头（判据是 `shown.code != item.currencyCode`）印的是没有「≈」的
    /// 「£10,99」—— 宪章⑨「同一数据两处显示必须同口径」在那一屏上不成立。
    ///
    /// ⚠️ 方向是「把精确值说成近似」，安全侧，所以是口径问题不是事实错误；
    /// 但「≈」是**撤回精度承诺**的那一笔，到处乱贴等于把它贬值成装饰。
    ///
    /// ⛔ 判据必须建在**分量**上而不是「合计的币种数 ≥ 2」：`upcoming` 完全可能只有
    /// 一个 GBP 分量、却挂在一张走了折算档的卡上（本轮实测相：待付 £148,00）。
    /// 两个分量的码在 `breakdown` 里已经统一 trim + 大写过，和 `target` 可直接比。
    var isApproximate: Bool { components.contains { $0.currency != target } }
}

// MARK: - 换算

enum CurrencyConversion {

    /// 把「按币种分组的**每一笔**」折算成一个目标币的数字 + 完整算式。
    ///
    /// **全有或全无**（裁定③）：任一币种在表里查不到汇率就返回 nil，整个折算作废。
    /// ⛔ 绝不允许「换算了三种、漏掉第四种」的合计 —— 那是**静默少算钱**，
    /// 比不换算糟得多：用户看到一个像模像样的数字，而它是错的，且没有任何迹象。
    ///
    /// ⚠️⚠️ **口径 = 显示基准**（轮 17 裁定，修 §7-22）：分量是
    /// `MoneyRounding.displaySum`（逐笔折算取整再求和）、合计是取整后分量之和。
    /// 于是三条不变量同时成立，且是**结构性**成立而不是巧合：
    ///   卡合计 = Σ 日段头 = Σ 行显示值 = Σ sheet 分量行。
    /// ⛔ 别把入参换回「一个已经加好的合计」——那正是被否决的口径
    /// （3000 组随机多币种月份实测 56.9% 差一分，最大 £0.05）。
    ///
    /// - Parameter groups: 按币种分好组的原始金额。
    ///   空数组返回 nil（一个空的算式没有可显示的内容，调用方自己判空）。
    static func breakdown(of groups: [CurrencyAmounts],
                          to target: String,
                          using table: ExchangeRateTable) -> CurrencyBreakdown? {
        guard !groups.isEmpty else { return nil }
        let t = target.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard DraftAudit.isKnownCurrencyCode(t) else { return nil }

        var components: [CurrencyBreakdown.Component] = []
        components.reserveCapacity(groups.count)
        for group in groups {
            let code = group.currency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            // 查不到就整体作废 —— 见上面那条「全有或全无」。
            guard let rate = table.rate(from: code, to: t), group.total.isFinite else { return nil }
            // ⭐ 显示基准：逐笔 `round(amount × rate)` 再求和。
            let converted = MoneyRounding.displaySum(group.amounts, times: rate, to: t)
            components.append(.init(currency: code,
                                    original: group.total,
                                    converted: converted,
                                    rate: rate))
        }

        components.sort { a, b in
            abs(a.converted) != abs(b.converted)
                ? abs(a.converted) > abs(b.converted)
                : a.currency < b.currency
        }

        // 合计 = 取整后分量之和。再对合计取一次整只是抹掉浮点加法的尾巴
        // （0.1+0.2 那一族），不改变任何一个最小单位的值。
        let total = MoneyRounding.round(components.reduce(0) { $0 + $1.converted }, to: t)

        // 占比只在「全是非负分量且合计为正」时才有意义 —— 见 `shares` 的注释。
        let shares: [Double]?
        if total > 0, components.allSatisfy({ $0.converted >= 0 }) {
            shares = apportion(components.map(\.converted), total: total, code: t)
        } else {
            shares = nil
        }

        return CurrencyBreakdown(target: t,
                                 total: total,
                                 components: components,
                                 shares: shares,
                                 rateDay: table.rateDay)
    }

    /// **单笔**折算（详情页那一笔、榜单里的一行、最大一笔）。
    /// ⛔ 别拿它折算一个桶合计 —— 理由见 `CurrencyAmounts.single`。
    static func breakdown(single amount: Double,
                          in currency: String,
                          to target: String,
                          using table: ExchangeRateTable) -> CurrencyBreakdown? {
        breakdown(of: [.single(currency, amount)], to: target, using: table)
    }

    /// 把几个分量的占比配平成**整百分点**，和恒等于 100%（返回值是 `百分点 / 100`）。
    ///
    /// **为什么要配平**：界面把占比渲染成 `.percent.precision(.fractionLength(0))`，
    /// 三个各占 33.33% 的分量在屏幕上印出 33% + 33% + 33% = **99%**。
    /// 这与 §7-22 是同一条纪律（屏幕上的合计必须等于可见组成部分之和），
    /// 只是发生在百分比通道上 —— 一张「解释这个数字怎么来的」的 sheet
    /// 自己印一组加不到 100 的百分比，正好把它存在的理由拆掉。
    ///
    /// 算法是**最大余数法**（Hare quota）：先给每个分量 `floor`，
    /// 剩下的点数按余数从大到小各补一点。并列时**索引小的先拿**，
    /// 而 `components` 已经定序（|折算值| 降序、并列币种码升序）——
    /// 于是同一批数据每次都配平出同一组数字（不定序会让 sheet 每次打开换一组百分比）。
    ///
    /// ⚠️ 全程走**最小货币单位的整数**，不碰浮点比例：`converted` 本来就是最小单位的
    /// 整数倍，用整数除法算商与余数没有「33.333…% 到底算 33 还是 34」这种边界。
    private static func apportion(_ values: [Double], total: Double, code: String) -> [Double] {
        let scale = pow(10.0, Double(MoneyRounding.minorUnits(code)))
        let units = values.map { Int(($0 * scale).rounded()) }
        let totalUnits = Int((total * scale).rounded())
        // 结构上不该发生（total = Σ converted，且这一支已经守过 total > 0）；
        // 真发生时退回精确比值 —— 少一条配平好过在这里崩。
        guard totalUnits > 0, units.reduce(0, +) == totalUnits else {
            return values.map { $0 / total }
        }

        var points = units.map { $0 * 100 / totalUnits }
        // 余数 = 被整数除法丢掉的那部分，越大越该先补。
        let remainders = units.map { $0 * 100 % totalUnits }
        var spare = 100 - points.reduce(0, +)
        // Σ floor ≥ 100 − n，所以 spare ∈ [0, n] —— 排序后从头补即可。
        let order = remainders.indices.sorted { a, b in
            remainders[a] != remainders[b] ? remainders[a] > remainders[b] : a < b
        }
        for index in order where spare > 0 {
            points[index] += 1
            spare -= 1
        }
        return points.map { Double($0) / 100.0 }
    }
}

// MARK: - 概览卡的一次性裁定

/// 「这个月的概览卡走不走折算档」的唯一判官。
///
/// 它同时决定**要不要打网**和**卡片走不走折算档** —— 写成两个判据一定会漂移成
/// 「打了网却不换算」或者更糟的「换算了却没有表」。
enum OverviewConversion {

    /// 这个月需不需要汇率。**≥ 2 个不同币种才需要。**
    ///
    /// 这一条同时是「要不要打网」的判据（`ExchangeRateService.status` 用同一条），
    /// 于是**单币种月份一次网络请求都不打** —— 一个欧洲用户整月只花 EUR 时，
    /// 这个 App 的网络行为是「完全没有」。
    ///
    /// ⚠️ 已知连带后果（刻意接受）：单币种月份里，行级换算也随之退回原币
    /// （没有表就换不了）。受影响的只有「主币种 = CNY 且整月全是 GBP」这一类人，
    /// 目标用户是欧洲用户，这个集合近乎为空。要否决就把判据换成
    /// `count >= 2 || spent.first?.currency != target` —— 一行，但那样单币种也会打网。
    static func needsRates(spent: [CurrencyAmounts]) -> Bool {
        needsRates(currencies: spent.map(\.currency))
    }

    /// 同上，但只要币种码 —— 打网那一侧手里往往只有一组码（回顾页 / `refreshRates`）。
    /// ⚠️ 两个入口**必须落到同一段判定**：这是「打不打网」与「折不折算」的同一个判据，
    /// 各写一遍会漂成「打了网却不换算」或者更糟的「换算了却没有表」。
    static func needsRates(currencies: [String]) -> Bool {
        var seen = Set<String>()
        for code in currencies {
            let c = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            guard !c.isEmpty else { continue }
            seen.insert(c)
            if seen.count >= 2 { return true }
        }
        return false
    }

    /// 整张卡的折算结果。
    struct Resolved: Equatable {
        /// 「已花」的折算合计与算式。
        let spent: CurrencyBreakdown
        /// 「待付」的折算合计与算式。nil = 这个月没有待付（**不是**折算失败）。
        let upcoming: CurrencyBreakdown?
        /// 已折算的「比上月」差额（本月合计 − 上月合计，都按今天这张表）。
        /// nil = 不报差额（上月没账 / 上月折算不了）。
        let delta: Double?
    }

    /// 整张卡**一次**裁定：要么已花与待付同时折算、同时带「≈」、共用一条汇率脚注，
    /// 要么整卡回退到今天的纵向堆叠。返回 nil = 回退。
    ///
    /// **为什么是整卡一次而不是各算各的**（裁定④）：一张卡上一个数合并了、
    /// 另一个数堆叠着，用户无法判断哪个能横向比较。而两块用的是**同一张 166 币种的表**，
    /// 覆盖失败在现实中几乎只可能是脏币种码 —— 一致性比那个边角更值钱。
    ///
    /// ⚠️ **唯一的例外是「比上月」**：上月的币种查不到汇率时**只丢掉差额**
    /// （当年文案退回「38 笔」；2026-09-23 起卡上不印笔数，那一行附注整行不出），不拖垮本月的合计。
    /// 上个月的问题不该毁掉这个月的数字。
    ///
    /// 「比上月」用**恒定汇率**（constant currency，裁定⑤）：本月与上月都按同一张
    /// 今天的表折算后相减。这是唯一诚实且不需要历史汇率的做法 —— 它把「花得多了」
    /// 与「汇率变了」分开。代价是汇率波动会算进差额，这句话写在 sheet 的页脚。
    static func resolve(spent: [CurrencyAmounts],
                        upcoming: [CurrencyAmounts],
                        previous: [CurrencyAmounts],
                        target: String,
                        table: ExchangeRateTable?) -> Resolved? {
        // ① 没表、或这个月压根不需要折算 → 回退（裁定②③）
        guard let table, needsRates(spent: spent) else { return nil }

        // ② 本月已花折算不了 → 整卡回退
        guard let spentBreakdown = breakdownOrNil(spent, target, table) else { return nil }

        // ③ 待付**非空**却折算不了 → 整卡回退（裁定④：口径一致性）
        var upcomingBreakdown: CurrencyBreakdown?
        if !upcoming.isEmpty {
            guard let b = breakdownOrNil(upcoming, target, table) else { return nil }
            upcomingBreakdown = b
        }

        // ④ 上月：折算不了只丢差额，**不**回退整卡（裁定④的例外）
        var delta: Double?
        if !previous.isEmpty, let previousBreakdown = breakdownOrNil(previous, target, table) {
            // ⑤ 恒定汇率差额
            delta = MoneyRounding.round(spentBreakdown.total - previousBreakdown.total, to: target)
        }

        return Resolved(spent: spentBreakdown, upcoming: upcomingBreakdown, delta: delta)
    }

    private static func breakdownOrNil(_ groups: [CurrencyAmounts],
                                       _ target: String,
                                       _ table: ExchangeRateTable) -> CurrencyBreakdown? {
        CurrencyConversion.breakdown(of: groups, to: target, using: table)
    }
}
