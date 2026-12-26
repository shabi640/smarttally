// ⚠️ 纯搬运（P0-A，2026-11-09）：整份搬自 `finance/Services/ReviewDigest.swift`（那个路径在删除清单里）。
// 周回顾 / 月度回顾 / 年度回顾这个**功能**已砍（ReviewView、ReviewReminders、ReviewRemark、
// ReviewPromptStore 都删了），但这份纯 Foundation 的聚合口径还被掌柜问账在用：
// `LedgerQueryEngine`（查动词的分类榜 / 商户榜）与 `SplitSummary` 读 `ReviewDigest` / `ReviewRow`。
// 删了它掌柜就答不出「这个月花在哪儿最多」，所以整份保留，代码一个字节没改。
//
// 文件名: ReviewDigest.swift
//
// 月度回顾 / 周报 / 年度回顾的**数据引擎**：一段区间的行进来，一份可直接渲染的摘要出去。
//
// **纯 Foundation**：零 SwiftUI、零 SwiftData（对齐 CurrencyConversion / DraftAudit
// 的可单测约定）。视图层（ReviewView）负责查库并把 `Transaction` map 成 `ReviewRow`，
// 这里只做口径 —— 于是「回顾页的每个数字对不对」可以在单测里被逐位钉死。
//
// ⚠️ 三条结构性纪律（与概览卡同源，别在这里打破）：
// · **钱学一律转调 `CurrencyConversion` / `OverviewConversion`**，本文件不出现任何
//   「自己乘汇率」的代码路径 —— 全 App 唯一的求和合并点在 CurrencyConversion.swift。
// · **分类桶口径只有这一份**（`categoryNetTotals` / `topCategories`）：概览卡与回顾页
//   当年共用它，防止「回顾页 Top3 ≠ 概览卡 Top3」；2026-10-22 订正：概览卡分类胶囊带
//   已于 2026-09-03 删除，当前消费者是回顾页榜单与查动词分类榜，口径仍须一致
//   （契约 §2-12；分桶语义 = 原 `TransactionListView.swift:1178-1204` 逐字复刻。
//   **排序**在 2026-08-24 改过一次：折算档下按折算值排，见 `displayValues`／§7-77；
//   2026-08-25 又补了撞平那一级：同币种折算撞平时退回原币金额，见 `topCategories`）。
// · ⭐⭐ **「算不算进花了多少」由 `LedgerEntryKind.counts` 一处说了算**（D-F，2026-08-18
//   轮 R-L）。本文件里每一个**钱的**聚合都在自己内部接这道判据，⛔ 不要求调用方先筛 ——
//   两处各筛一次迟早有一处忘了（同 `TallyCounter.lines` / `RelationsLedger.buckets`
//   那条约定）。所以 `ReviewRow` 与 `categoryNetTotals` 的入参元组都**必须**带上
//   `entryKind` 那一格，而且**刻意没有默认值**：忘了传的新调用点当场编译报错。
//   ⚠️ 例外两个（都是「记账动作」而不是「花销」，裁定见 `compose`）：
//   `count` / `daysLogged`。（原来还有第三个 `sameDayCount`，2026-09-28 删了，墓碑在字段表里。）

import Foundation

/// 回顾区间里的一行（调用方从 `Transaction` map 过来的纯值类型）。
///
/// 为什么不直接吃 `Transaction`：它是 `@Model`，进了引擎就把 SwiftData 拖进来了；
/// 而且 sheet 开着的时候原对象可能被删掉 —— 值类型快照天然免疫悬空引用
/// （`breakdownSnapshot` 教训的延伸）。
struct ReviewRow: Equatable {
    /// 金额。正 = 支出，负 = 退款/入账（`Transaction.amount` 的约定，原样带符号）。
    let amount: Double
    let currencyCode: String
    let merchant: String
    let category: String
    /// 交易日期（小票上印的那天）。
    let date: Date
    /// 记账时刻（按下保存那一刻）。`daysLogged` 以它为准。
    let createdAt: Date
    /// 资金流动档位（`Transaction.entryKind` 原样那一格，V5）。nil = 普通消费/退款。
    ///
    /// ⚠️ **刻意没有默认值**：给它 `= nil` 就等于让任何一个忘了传的新调用点
    /// 静默地把充值 / 存入行算进「花了多少」—— 而那正是 D-F 要修的那个数。
    /// （⚠️ 这份名单被用户分两批砍短过：原文还列着「借出」与「等报销的垫付」，
    /// 2026-09-09 翻了借贷两档、2026-09-12 翻了报销 —— 传 nil 对那三档不再改变答案，
    /// 但对**口袋族那两档**照旧是那次事故，所以默认值仍然⛔ 不给。）
    /// 让它编译报错，是唯一能挡住那件事的东西（同 `updateTransaction(note:)` 的判据）。
    let entryKind: String?

    /// 共享标（`Transaction.splitTag` 原样那一格，V7 / R-AB）。nil = 非共享。
    ///
    /// ⚠️ **刻意没有默认值**（与 `entryKind` 同一条纪律）：给它 `= nil` 就等于让任何
    /// 一个忘了传的新调用点静默地把共享行从分摊小结里丢掉 —— 编译报错是唯一挡得住的。
    let splitTag: String?

    /// ⭐ 这一行进不进「花了多少」。判据转调 `LedgerEntryKind.counts`，本处零逻辑。
    var countsTowardSpending: Bool { LedgerEntryKind.counts(entryKind) }
}

/// 一段回顾区间的全部派生数字。字段之间的口径关系见 `make` 的注释。
struct ReviewDigest {

    /// 按币种的**净额**（退款负数天然抵消，⛔ 别加 abs）。
    /// 排序同 `TransactionManager.monthTotals`：金额降序、并列按币种码升序。
    let totals: [(currency: String, total: Double)]

    /// 折算档的「总支出」算式。nil = 堆叠档（单币种月 / 没有表 / 有币种查不到汇率）。
    /// 三档裁定完全出自 `OverviewConversion.resolve`（upcoming 传空）—— 与概览卡逐字同口径。
    let converted: CurrencyBreakdown?

    /// 花得最多的 ≤limit 个「分类 × 币种」桶。
    /// 口径见 `topCategories(rows:limit:resolvedTier:target:table:)`。
    let topCategories: [CategoryBucket]

    /// 花得最多的 ≤3 个「商户桶 × 币种」（年度「最常商户」section 用）。
    /// **只在年度 digest（`makeYear`）里有值，月/周 digest 恒为空数组**（契约 §1）——
    /// 月/周页面没有这一节，空数组让「零行为变化」在数据层就成立。
    /// 口径见 `topMerchants(rows:limit:resolvedTier:target:table:)`。
    let topMerchants: [MerchantBucket]

    /// 最大一笔（三档规则，见 `make`）。`converted` 是折算档下的目标币金额，
    /// 单币种档为 nil（原币本身就是答案）。整月折算不了且多币种 → 整个为 nil（不跨币种比大小）。
    let largest: (row: ReviewRow, converted: Double?)?

    /// 恒定汇率差额（本期 − 上期，同一张今天的表）。
    /// nil = 上期无账 / 上期折算不了 / 本期就是堆叠档 —— 假基线护栏，语义同概览卡。
    let delta: Double?

    /// 堆叠档的按币种差额（本期 − 上期）。只含**上期真有过**的币种（假基线护栏）、
    /// 且差额 ≠ 0；排序按绝对值降序、并列币种码升序 —— 逐字复刻
    /// `monthOverMonthDelta` + 概览卡 `stackedSpentCaption` 的过滤。
    let stackedDeltas: [(currency: String, delta: Double)]

    /// 上期有没有账（任意币种）。堆叠档区分「和上期持平」与「没得比」要用它：
    /// `stackedDeltas` 为空时，上期有账 = 每个可比币种差额都是 0（持平），
    /// 上期没账 = 没有参照系（回退「记了 N 天账」）。
    let hasPreviousData: Bool

    /// 笔数。
    let count: Int

    /// 记账天数：`createdAt` 落在几个不同的自然日上。
    /// 用记账时刻不用交易日期 —— 这行字说的是「你动手记了几天」，不是「账落在几天上」。
    let daysLogged: Int

    // ⛔ 墓碑：这里原来还有 `sameDayCount`（当天记账的笔数：`createdAt` 与 `date` 同一天）。
    //    它唯一的读者是第一份周报 hero 下那句「8 笔里 7 笔是当天记下的」（`ReviewView.sameDayLine`），
    //    那句 2026-09-23 小字收口批撤了；2026-09-28 UI 简化第三轮把只剩单测在读的这一格连同它的
    //    计算一起删了。⛔ 别照旧句子来这儿找它。

    /// 净额为负的分类桶按币种汇总（负数）。口径见 `negativeBucketAmounts`：
    /// 分子必须是**桶**不是「所有负数行」，`Σ正桶 + Σ负桶` 才恰好等于 totals 的净额。
    /// 排序：负得越多越靠前（total 升序）、并列按币种码升序。
    let refundTotals: [(currency: String, total: Double)]

    // MARK: - 分类桶（概览卡 / 回顾页共用的那一份口径）

    /// 一个「分类 × 币种」桶。
    ///
    /// ⭐ **桶里存的是每一笔，不是一个加好的合计**（轮 17，§7-22）：折算档下
    /// 一枚胶囊 / 一行榜单显示的是 `Σ round(每一笔 × 汇率)`（显示基准），
    /// 而不是 `round(桶合计 × 汇率)`。差别是一分钱，但它让「Σ 胶囊 = hero」
    /// 从巧合变成结构性成立 —— 而那正是这套桶存在的理由（正桶 + 负桶 = hero）。
    struct CategoryBucket: Equatable, Identifiable {
        let category: String
        let currency: String
        /// 桶里每一笔的**原始**金额（未取整、带符号）。
        let amounts: [Double]
        /// 原币净额（= 堆叠档屏幕上那个数）。存起来：**非折算档**的排序判据要反复读它
        /// （折算档的排序**首**键改走 `displayValues`，2026-08-24 修 §7-77；
        /// 2026-08-25 起它在折算档里还是**同币种撞平**那一级的判据，见 `topCategories`）。
        ///
        /// ⭐ 与 `CurrencyAmounts.total` **同一条口径、同一个实现**（显示基准
        /// `Σ round(aᵢ)`，2026-08-15 轮 18 修 §7-42）。两处必须一起走 ——
        /// hero 走 `CurrencyAmounts.total`、胶囊与 Top3 走这一份，只改一边就等于
        /// 在亚最小单位金额上重造一次「Σ 胶囊 ≠ hero」。
    /// （2026-10-19 注：「胶囊」那一处 —— 账单页概览卡的分类胶囊 —— 2026-09-03 版式重排整族删了；今天走这一份的
    ///  是回顾页 Top3 与查动词的分类榜（`SmartSettingsView` 的 `amountRow` 印 `bucket.total`），「只改一边」的风险照旧。）
        let total: Double
        /// **必须是 `"\(currency)|\(category)"`** —— 与轮 12 之前
        /// `TransactionListView.CategoryBucket.id` 逐字相同，
        /// 换成别的拼法会让并列桶换位置。它同时是确定性并列序键。
        var id: String { "\(currency)|\(category)" }
        /// 折算档的入参形态。
        var currencyAmounts: CurrencyAmounts {
            CurrencyAmounts(currency: currency, amounts: amounts)
        }

        // spending-basis: 分子是 `[Double]`，桶怎么分是 `categoryNetTotals` 的事（判据在那里）。
        init(category: String, currency: String, amounts: [Double]) {
            self.category = category
            self.currency = currency
            self.amounts = amounts
            self.total = MoneyRounding.displaySum(amounts, times: 1, to: currency)
        }
    }

    /// 「分类 × 币种」净额桶。**语义 = 概览卡 `categoryBuckets` 零变化**：
    /// 键里带币种（一个欧洲账本里同时有 EUR 和 CHF 的餐饮时，「餐饮 420」得说清楚
    /// 是 420 什么，合并成一个数就是在猜汇率）；净额 = 直接求和（退款是负数，天然抵消）。
    ///
    /// 返回**全部**桶（含净额 ≤ 0 的）：正的那半进 Top3，负的那半是退款胶囊的分子 ——
    /// 两处必须分自同一份桶，各分一次组迟早漂移成两个口径。
    /// 顺序确定（金额降序、并列按 "币种|分类" 升序）—— 字典遍历顺序每次都不一样。
    ///
    /// ⚠️ 桶内每一笔按**入参顺序**排（`rows` 是调用方的行顺序）。求和与逐笔取整
    /// 都与顺序无关，定序只为让同一批数据每次得到同一个数组。
    ///
    /// ⭐⭐ **入参元组带 `entryKind` 且这里自己筛**（D-F，2026-08-18 轮 R-L）：
    /// 不计入合计的行**一个桶都不进** —— 否则概览卡的三枚胶囊 + 退款胶囊加起来
    /// 会大于头上那个 hero（正是「Σ 胶囊 = hero」这条本函数存在理由的反面）。
    /// ⛔ 判据不许上提到调用方：三个调用点（概览卡 / 回顾页 / 查动词 byCategory）
    /// 各筛一次，迟早有一处忘了。
    /// ⚠️ 2026-10-19 注：上面说的「概览卡的三枚胶囊 + 退款胶囊」2026-09-03 版式重排整族删了；今天的三个调用点是
    /// 本文件 `topCategories` 与 `compose`（回顾页 Top3 / `refundTotals`）、`LedgerQueryEngine`（查动词 byCategory）——
    /// 「正的那半进 Top3、负的那半是退款分子」与「判据不上提」两条照旧。
    static func categoryNetTotals(
        rows: [(category: String, currency: String, amount: Double, entryKind: String?)]
    ) -> [CategoryBucket] {
        struct Key: Hashable { let category: String; let currency: String }
        var buckets: [Key: [Double]] = [:]
        for row in rows where LedgerEntryKind.counts(row.entryKind) {
            buckets[Key(category: row.category, currency: row.currency), default: []]
                .append(row.amount)
        }
        return buckets
            .map { CategoryBucket(category: $0.key.category,
                                  currency: $0.key.currency,
                                  amounts: $0.value) }
            .sorted { a, b in
                a.total != b.total ? a.total > b.total : a.id < b.id
            }
    }

    /// **净额为负的那些桶**，按币种汇总（退款胶囊的分子 —— 那枚胶囊 2026-09-03 随概览卡胶囊带删了，
    /// 今天唯一的生产调用点是本文件 `compose` 里回顾页那份 `refundTotals`）。
    ///
    /// ⚠️ 分子必须是「桶」而不是「所有负数**行**」：桶是 Top3 的同一套单位，
    /// 两者一正一负正好把 hero 拆完（`hero = Σ正桶 + Σ负桶`）—— 那正是
    /// 「让 hero 与明细可加」的意思。拿「所有负数行」当分子会把**已经在正桶里净掉**
    /// 的那部分退款再算一遍（餐饮 +€20 / −€5 时，胶囊报净额 €15，再补一枚
    /// 「退款 −€5」= 少算 €5）。
    ///
    /// ⚠️ 返回 `CurrencyAmounts`（带上负桶里的**每一笔**）而不是一组合计：
    /// 折算档下退款胶囊要走显示基准（§7-22），拿一个桶合计去折算就等于把
    /// 被否决的口径偷偷放回来。⛔ 只做**同币种分组**，跨币种合并一律交给
    /// `CurrencyConversion`（全 App 唯一的求和合并点）。
    ///
    /// ⚠️ 负桶里**也可能有正数行**（餐饮 +€2 / −€9 净 −€7）——它们照样进
    /// `amounts`：`Σ 各桶 = hero` 这条恒等式要求一笔都不能漏。
    ///
    /// 定序：负得越多越靠前（total 升序）、并列按币种码升序。
    /// 这份口径原来住在 `TransactionListView.negativeBucketTotals`，轮 17 搬进来 ——
    /// 概览卡与回顾页各持一份「哪些桶算退款」的判据迟早漂移（同 `topCategories` 的理由）。
    static func negativeBucketAmounts(_ buckets: [CategoryBucket]) -> [CurrencyAmounts] {
        var negatives: [String: [Double]] = [:]
        for bucket in buckets where bucket.total < 0 {
            negatives[bucket.currency, default: []].append(contentsOf: bucket.amounts)
        }
        return negatives
            .map { CurrencyAmounts(currency: $0.key, amounts: $0.value) }
            .sorted { a, b in a.total != b.total ? a.total < b.total : a.currency < b.currency }
    }

    /// 花得最多的 ≤limit 个桶。**分桶语义沿用概览卡原 `topCategories`**：
    /// （2026-10-22 注：概览卡分类胶囊带 2026-09-03 已删；这里保留其分桶契约，供回顾页与查动词分类榜使用。）
    /// 净额 ≤ 0 的桶不进（那个月那一类退回来的比花出去的多，它不是「钱花在哪」的答案）。
    ///
    /// **排序 = 屏幕上那个数**（2026-08-24 修 §7-77，三档见 `displayValues`）：
    /// · 折算档（调用方传 `resolvedTier: true` + 表）→ 按折算到 `target` 的值降序；
    ///   ⭐ **截断也在重排之后**：先按原币截前三再折算，等于把折算后真正的第一名
    ///   整个丢掉（G4 屏读：漏掉的那个是屏幕第一名的 8.4 倍）。
    /// · 单币种档 / 无表 / 多币种折不出来 → 原币金额降序，**与 2026-08-24 之前逐字相同**。
    ///
    /// **撞平的三级键**（2026-08-25 补第二级，与 `topMerchants` 同构）：折算值 →
    /// **同币种**原币金额降序 → `"\(currency)|\(category)"` 升序（原实现的
    /// `CategoryBucket.id` 就是这个串）。
    /// · 折算取整到目标币最小单位，撞平的概率比原币还高：本机纯函数探针实测
    ///   ¥8,999 与 ¥9,000 折到 GBP 都是 £30.00（1 GBP = 300 JPY）—— 只剩字典序时
    ///   「Aeon ¥8,999」会印在「Lawson ¥9,000」上面。
    /// · ⛔ **第二级只在同币种内比**：跨币种撞平（30 EUR 与 30 CHF 折到 EUR 都是 30）
    ///   仍旧只看第三级 —— 拿两个不同币种的面额比大小就是跨币种比钱（地基）。
    ///   ⚠️ 这仍是良定义的严格弱序：`id` 以币种码打头 ⇒ 同币种的桶在字典序里天然连续，
    ///   整体等价于「折算值降序 → 币种码升序 → 原币金额降序 → 分类名升序」。
    /// · 第三级是「三枚胶囊每次刷新不互换位置」的全部依据，⛔ 不许连着排序一起改掉。
    ///
    /// ⚠️ 三个折算形参**必须与调用方那一次裁定同源**（概览卡的 `resolved` / `compose`
    /// 里那一份）：排序的档与屏幕上金额的档一旦分家，就是本条要修的那个 bug 本身。
    /// ⚠️ 默认实参 = 无表档，只有单测的分桶用例依赖它。唯一生产调用点 compose
    /// 显式传 resolvedTier 和表；单币种或无表时也是 compose 判出的无表档。
    /// ⛔ **别再照旧句子把「查动词 `LedgerQueryEngine` 手上没有汇率表」写进来**
    /// （2026-08-24 批四起已成假话）：引擎有第 4 个注入格 `LedgerQueryEngine.ConversionContext`
    /// —— 只是它**压根不调这个函数**，`run(_:)` 里 `.byCategory` 那支直接返回
    /// `categoryNetTotals`，表只喂给商户榜（`LedgerQueryEngine.rankedMerchants`）。
    /// ⛔ 分类榜维持原币排序是裁定过的，别顺手把表接进 `.byCategory`。
    static func topCategories(
        rows: [(category: String, currency: String, amount: Double, entryKind: String?)],
        limit: Int,
        resolvedTier: Bool = false,
        target: String = "",
        table: ExchangeRateTable? = nil
    ) -> [CategoryBucket] {
        let ranked = categoryNetTotals(rows: rows).filter { $0.total > 0 }
        //（写成显式循环 + 显式中间数组：链式 map/sort 配带标签元组有类型检查器超时前科。）
        var groups: [CurrencyAmounts] = []
        for bucket in ranked { groups.append(bucket.currencyAmounts) }
        guard let values = displayValues(groups, resolvedTier: resolvedTier,
                                         target: target, table: table) else {
            // 非折算档：`categoryNetTotals` 的排序判据（total 降序、并列 id 升序）与原
            // `topCategories` 的 sort 完全同构，这里只需截前 limit 个。
            return Array(ranked.prefix(max(0, limit)))
        }
        var keyed: [(bucket: CategoryBucket, value: Double)] = []
        keyed.reserveCapacity(ranked.count)
        for (index, bucket) in ranked.enumerated() {
            keyed.append((bucket: bucket, value: values[index]))
        }
        // 三级键（2026-08-25 补中间那级，与 `topMerchants` 逐字同构）：折算值 →
        // 同币种原币金额 → `id`。⛔ 中间那级的 `currency` 判据不许去掉：没有它就是
        // 拿两个币种的面额比大小。
        keyed.sort { a, b in
            if a.value != b.value { return a.value > b.value }
            if a.bucket.currency == b.bucket.currency,
               a.bucket.total != b.bucket.total { return a.bucket.total > b.bucket.total }
            return a.bucket.id < b.bucket.id
        }
        var top: [CategoryBucket] = []
        for entry in keyed.prefix(max(0, limit)) { top.append(entry.bucket) }
        return top
    }

    /// 折算档下每个桶**屏幕上那个数**（折算到目标币、走显示基准）。
    /// `topCategories` / `topMerchants` 的排序键统一由它给（2026-08-24 修 §7-77 与它的
    /// 商户同族）—— 排序与展示各算各的，就是那两条 bug 的成因。
    ///
    /// 三档与 `largestRow` 逐字同姿势：
    /// · 折算档（整页/整卡 resolve 成功**且**有表）→ 逐桶折算，返回一组可比的数；
    /// · 单币种档 / 无表 → nil；调用方按原币排 —— 同一种币里原值与折算值同序，无差别；
    /// · 多币种且折不出来 → nil；调用方**维持现状**（⛔ 不猜、不跨币种比大小）。
    ///
    /// ⚠️ 折算走 `CurrencyConversion.breakdown(of:)` 且喂**桶里的每一笔**：与胶囊 /
    /// 榜单行屏幕上那个数逐分同一条数学（显示基准，§7-22）。拿桶合计折算一次会与屏幕
    /// 差一分，而那一分足够把并列打散成另一个名次 —— 排序键必须是屏幕上那个数本身。
    /// ⚠️ 任何一个桶折不出来 → 整组 nil（全有或全无，同 `CurrencyConversion` 裁定③）：
    /// 半折半不折的一组数排出来的名次没有任何意义。
    private static func displayValues(_ groups: [CurrencyAmounts],
                                      resolvedTier: Bool,
                                      target: String,
                                      table: ExchangeRateTable?) -> [Double]? {
        guard resolvedTier, let table, !groups.isEmpty else { return nil }
        var values: [Double] = []
        values.reserveCapacity(groups.count)
        for group in groups {
            guard let converted = CurrencyConversion.breakdown(of: [group], to: target,
                                                               using: table)?.total
            else { return nil }
            values.append(converted)
        }
        return values
    }

    // MARK: - 商户桶（年度「最常商户」的那份口径）

    /// 一个「商户桶 × 币种」。存每一笔的理由逐字同 `CategoryBucket`。
    struct MerchantBucket: Equatable, Identifiable {
        /// 桶里出现次数最多的**原始拼写**（并列取字典序小的）。
        let merchant: String
        let currency: String
        /// 桶里每一笔的原始金额（这一节只吃正支出，所以全是正数）。
        let amounts: [Double]
        /// 原币合计，**显示基准**（`Σ round(aᵢ)`）。
        ///
        /// ⚠️⚠️ ⛔ **别退回裸 `amounts.reduce(0, +)`**（2026-08-16 修）：它与 20 行之上
        /// `CategoryBucket.total` 是同一条口径的两半，而那条注释逐字写着「两处必须一起走」——
        /// 只改一边就等于在亚最小单位金额上重造一次「Σ 胶囊 ≠ hero」。
        /// 这个数上屏（回顾页「最常商户」那一栏，堆叠档直接交给 `MoneyFormatter.string`；
        /// **查动词结果卡恒印它**，两档都印），并且是**非折算档**的排序键（折算档的排序
        /// **首**键改走 `displayValues`，2026-08-24 修 §7-77 的商户同族；2026-08-25 起
        /// 它在折算档里还是**同币种撞平**那一级的判据，见 `topMerchants`）。
        /// 本机实测 GBP：`[0.005, 0.005]`
        /// 裸求和印 `£0.01`、显示基准印 `£0.02`。
        let total: Double
        var id: String { "\(currency)|\(merchant)" }
        /// 折算档的入参形态。
        var currencyAmounts: CurrencyAmounts {
            CurrencyAmounts(currency: currency, amounts: amounts)
        }

        // spending-basis: 同 `CategoryBucket.init` —— 分子是 `[Double]`，判据在 `topMerchants`。
        init(merchant: String, currency: String, amounts: [Double]) {
            self.merchant = merchant
            self.currency = currency
            self.amounts = amounts
            self.total = MoneyRounding.displaySum(amounts, times: 1, to: currency)
        }
    }

    /// 花得最多的 ≤limit 个「商户桶 × 币种」。
    ///
    /// · **只吃正支出**（契约 §1）：这一节回答「钱花给了谁」，与 `largest` 同理 ——
    ///   退款行既不进合计也不抵减（净额对账是 `totals` 的职责，别混进来）。
    ///   ⭐ **同一句话的 D-F 版本（R-L）**：不计入合计的行也不进这一节 ——
    ///   「钱花给了谁」的答案里不该出现「星巴克卡」（那是把钱**挪**给了自己）。
    /// · 分桶语义**必须**委托 `TransactionManager.merchantBuckets`（词边界前缀合并：
    ///   `amazon.co.uk` 与 `Amazon` 是同一家）；归一化后为空的商户（纯符号/空串）不进桶。
    /// · 币种是键的一维：同一家店的 EUR 和 CHF 分开列，**永不跨币种求和**（仓库地基）。
    /// · 显示名回显**桶里出现次数最多的原始拼写**（并列取字典序小的）——
    ///   桶键是归一化产物（"amazon"），不是用户写下的名字（`SaveInsight` 回显原始拼写
    ///   的同款哲学）；拼写计数跨币种共享（同一家店只该有一个名字）。
    /// · **排序 = 屏幕上那个数**（2026-08-24，§7-77 的商户同族；三档见 `displayValues`）：
    ///   折算档按折算到 `target` 的值降序、**截断也在重排之后**（先按原币截前三，会把
    ///   折算后真正的第一名整个丢掉：5000 JPY ≈ £26 却压在 £300 上面）；
    ///   其余两档原币金额降序，与 2026-08-24 之前逐字相同。
    /// · **撞平的三级键**（2026-08-25 补第二级）：折算值 → **同币种**原币金额降序 →
    ///   `"\(currency)|\(桶键)"` 升序。⭐ 第二级是这一支非补不可的那一级：**结果卡的商户行
    ///   恒印原币**（`SmartSettingsView.amountRow(amount: bucket.total, code: bucket.currency)`，
    ///   无「≈」无汇率脚注），而折算取整到目标币最小单位后同一支币里的相邻桶会撞平 ——
    ///   本机纯函数探针实测 ¥8,999 与 ¥9,000 折到 GBP 都是 £30.00（1 GBP = 300 JPY），
    ///   只剩字典序时屏幕上就是「aeon JP¥8,999」印在「lawson JP¥9,000」上面（宪章⑨）。
    ///   ⛔ 第二级只在同币种内比（跨币种撞平仍走第三级）—— 跨币种比面额就是跨币种比钱。
    ///   ⚠️ 仍是良定义的严格弱序（同币种的桶在 `sortKey` 字典序里天然连续，理由写在
    ///   `topCategories` 的同一段碑上）。
    ///   第三级是「三行商户每次打开不互换位置」的全部依据（确定性理由同 `topCategories`）。
    /// · ⚠️ 三个折算形参必须与**调用方那一次裁定**同源，⛔ 这里不另起一次：回顾页那一份是
    ///   `compose` 里的 `OverviewConversion.resolve`（这一节只有年度要，经 `makeYear`）；
    ///   查动词那一份是引擎的币种数闸（`rankedMerchants` 先用默认实参跑一遍拿桶、
    ///   再判 `needsRates`，碑在 `LedgerQueryEngine.merchantRanking`）。
    /// · ⚠️ 默认实参 = 无表档，**但「查动词手上没有汇率表」已经是假话**（2026-08-24 批四起）：
    ///   引擎带第 4 个注入格 `LedgerQueryEngine.ConversionContext`（生产喂点是
    ///   `SmartSettingsView.runQuery` 那次 `ExchangeRateService().readCache()`），
    ///   有表且桶跨 ≥2 币种时 `rankedMerchants` 会用折算档**再跑一遍本函数**。
    ///   ⭐ 那一支**刻意让排序档 ≠ 展示档**：名次按折算值定，结果卡商户行恒印原币、不带「≈」
    ///   （碑在 `LedgerQueryEngine.ConversionContext` 头上）。⛔ 别把这里写回「两边同档才叫一致」——
    ///   那句话正好把这条刻意裁定说反了。
    /// · 无表档今天还有谁在走：单测的分桶用例；`rankedMerchants` 每次都先用默认实参跑一遍
    ///   （只为拿那道闸的判据 —— 无表 / 单币种时那一遍的结果就是最终答案）；以及「一次网都
    ///   没打过 / 缓存被清」的新装机（`ExchangeRateService.readCache()` 没有新鲜度判断，
    ///   只在无缓存、或表里 < 2 个币种时返 nil）。
    ///   它**仍然继承**「跨币种裸截断可能挤掉真第一名」那一半（实测数在
    ///   `LedgerQueryEngine.merchantRanking` 那块碑上）—— ⛔ 别当成已修的东西删掉。
    ///   要挂条目就挂「📗 已裁定记录」⑨；⛔ 别再挂 §7-77 / §7-80，两条都已从 PROJECT.md §7 删除。
    static func topMerchants(rows: [ReviewRow], limit: Int = 3,
                             resolvedTier: Bool = false,
                             target: String = "",
                             table: ExchangeRateTable? = nil) -> [MerchantBucket] {
        var positives: [ReviewRow] = []
        for row in rows where row.amount > 0 && row.countsTowardSpending { positives.append(row) }
        guard !positives.isEmpty else { return [] }

        var names: [String] = []
        for row in positives { names.append(row.merchant) }
        let buckets = TransactionManager.merchantBuckets(names)

        struct Key: Hashable { let bucket: String; let currency: String }
        var totals: [Key: [Double]] = [:]
        var spellings: [String: [String: Int]] = [:]      // 桶键 → 原始拼写 → 出现次数
        for row in positives {
            guard let bucket = buckets[row.merchant] else { continue }   // 归一化后为空：不进桶
            totals[Key(bucket: bucket, currency: row.currencyCode), default: []]
                .append(row.amount)
            spellings[bucket, default: [:]][row.merchant, default: 0] += 1
        }

        // 桶的显示名：最常拼写，并列取字典序小的（顺序必须确定 —— 字典遍历序每次都不同）。
        var displayName: [String: String] = [:]
        for (bucket, counts) in spellings {
            var best: (name: String, count: Int)?
            for (name, count) in counts {
                if let current = best {
                    if count > current.count || (count == current.count && name < current.name) {
                        best = (name, count)
                    }
                } else {
                    best = (name, count)
                }
            }
            displayName[bucket] = best?.name
        }

        //（写成显式循环 + 显式中间数组：链式 map/sort 配带标签元组有类型检查器超时前科。）
        // ⚠️ 并列序键用**桶键**（归一化产物）而不是 `MerchantBucket.id` 里的显示名 ——
        // 显示名是「最常拼写」，两个桶可能拼写相同而桶键不同，换成显示名会让并列桶换位置。
        var ranked: [(bucket: MerchantBucket, sortKey: String)] = []
        for (key, amounts) in totals {
            ranked.append((bucket: MerchantBucket(merchant: displayName[key.bucket] ?? key.bucket,
                                                  currency: key.currency,
                                                  amounts: amounts),
                           sortKey: "\(key.currency)|\(key.bucket)"))
        }
        // 排序键：折算档 = 折算到 `target` 的显示值，其余两档 = 原币合计（三档见 `displayValues`）。
        // ⛔ `prefix` 必须排在这一步**之后** —— 先截后折就是 §7-77 那条 bug 本身。
        var groups: [CurrencyAmounts] = []
        for entry in ranked { groups.append(entry.bucket.currencyAmounts) }
        let values = displayValues(groups, resolvedTier: resolvedTier,
                                   target: target, table: table)
        var keyed: [(bucket: MerchantBucket, sortKey: String, value: Double)] = []
        keyed.reserveCapacity(ranked.count)
        for (index, entry) in ranked.enumerated() {
            keyed.append((bucket: entry.bucket, sortKey: entry.sortKey,
                          value: values?[index] ?? entry.bucket.total))
        }
        // 三级键（2026-08-25 补中间那级）：折算值 → 同币种原币金额 → `sortKey`。
        // ⭐ 中间那级就是「排序的档 ≠ 展示的档」这一支的兜底：撞平之后**屏幕上唯一那一列**
        // 是原币，名次只好按它定，否则同一支币里小的会印在大的上面。
        // ⛔ `currency` 判据不许去掉：没有它就是拿两个币种的面额比大小。
        // 无表档下 `value` 恒等于 `bucket.total` ⇒ 撞平时中间那级必然也相等，那一档零变化。
        keyed.sort { a, b in
            if a.value != b.value { return a.value > b.value }
            if a.bucket.currency == b.bucket.currency,
               a.bucket.total != b.bucket.total { return a.bucket.total > b.bucket.total }
            return a.sortKey < b.sortKey
        }

        var top: [MerchantBucket] = []
        for entry in keyed.prefix(max(0, limit)) { top.append(entry.bucket) }
        return top
    }

    // MARK: - 主入口

    /// 把一段区间的行揉成一份摘要（月 / 周）。
    ///
    /// - Parameter rows: 被回顾区间的行。
    /// - Parameter previousRows: 上一个同长区间的行（上月 / 上一 ISO 周）。
    ///   第一份周报没有上期，传空 —— `delta` 自然为 nil（假基线护栏）。
    /// - Parameter target: 显示币种（设置里的主要币种）。
    /// - Parameter table: 汇率表。nil = 堆叠档。
    /// - Parameter calendar: 只用于把记账时刻归到自然日（daysLogged）。
    ///   契约签名不含它，默认 `.current`；单测传固定时区的日历钉死跨时区行为。
    ///
    /// `topMerchants` 恒为空数组（年度专属，见 `makeYear`）—— 除此之外与年度共用
    /// `compose` 的同一条算法，月/周路径**零行为变化**。
    static func make(rows: [ReviewRow], previousRows: [ReviewRow],
                     target: String, table: ExchangeRateTable?,
                     calendar: Calendar = .current) -> ReviewDigest {
        compose(rows: rows, previousRows: previousRows, target: target, table: table,
                calendar: calendar, wantsMerchants: false)
    }

    /// 年度摘要（契约 §1）：= `make` 的同一条算法 + 「最常商户」Top3。
    ///
    /// · 年度 delta「上一年该币种有账才给」**不需要任何新逻辑** ——
    ///   `OverviewConversion.resolve` 的 `previous` 空 → delta nil、堆叠差额的
    ///   假基线护栏按币种过滤，月度那套语义对「上一年」原样成立
    ///   （账本年轻时多半为 nil，页面兜底「记了 N 天账」，契约 §2-ENGINE-1）。
    /// · `previousYearRows` = 上一个自然年的全部行；年界切分是调用方（ReviewView）
    ///   的事，这里不碰日历边界。
    /// · 与 `make` 的唯一差异是 `topMerchants` 有值 —— 别让两条入口各长各的算法。
    ///   ⛔ **那一节的算法不在这里，在 `compose`**（2026-08-24）：它的排序要吃
    ///   `OverviewConversion.resolve` 的裁定结果，而那次裁定在 `compose` 里；
    ///   在这一层自己再 `resolve` 一遍就是「两个判官」——「一次裁定」正是 `compose` 存在的理由。
    static func makeYear(rows: [ReviewRow], previousYearRows: [ReviewRow],
                         target: String, table: ExchangeRateTable?,
                         calendar: Calendar) -> ReviewDigest {
        compose(rows: rows, previousRows: previousYearRows, target: target, table: table,
                calendar: calendar, wantsMerchants: true)
    }

    /// `make` / `makeYear` 的**唯一**实现（两条入口只许差 `topMerchants` 一个字段）。
    ///
    /// 折算三档完全交给 `OverviewConversion.resolve`（`upcoming` 传空 ——
    /// 已封存区间没有「待付」，`upcomingRecurringTotal` 对过去月份本来就返回空）：
    /// 全有或全无、恒定汇率、`previous` 空 → delta nil，三条裁定与概览卡共用同一份实现。
    ///
    /// - Parameter wantsMerchants: 要不要「最常商户」那一节（= 年度专属，`makeYear` 传 true）。
    ///   ⚠️ 传的是**开关**而不是算好的数组（2026-08-24）：那一节的排序要吃下面那一次
    ///   `resolve` 的结果，调用方手上没有它。⛔ 别把它挪回入口层。
    private static func compose(rows: [ReviewRow], previousRows: [ReviewRow],
                                target: String, table: ExchangeRateTable?,
                                calendar: Calendar,
                                wantsMerchants: Bool)
            -> ReviewDigest {
        // ⭐ 折算档从**每一笔**出发（轮 17，§7-22）：`netAmounts` 保留原始金额，
        // `totals` 只是它的一次 map —— 于是回顾页 hero 与概览卡 hero 是同一条算式，
        // 「逐字同口径」那条 parity 契约在新口径下继续结构性成立。
        let amounts = netAmounts(rows)
        let previousAmounts = netAmounts(previousRows)
        let totals = TransactionManager.asTotals(amounts)
        let previousTotals = TransactionManager.asTotals(previousAmounts)

        // ⭐ 一次裁定（与概览卡同一个判官）。upcoming 传空：见函数注释。
        let resolved = OverviewConversion.resolve(spent: amounts,
                                                  upcoming: [],
                                                  previous: previousAmounts,
                                                  target: target,
                                                  table: table)

        // 堆叠档差额：币种取两期**并集**、差额 = 本期 − 上期，
        // 再套概览卡的两道过滤（≠0、上期真有过这个币种）。
        // 复刻 `monthOverMonthDelta` 而不是调它 —— 它长在 manager 上（要 ModelContext）。
        //（写成显式循环：链式 map/filter 配带标签元组曾把类型检查器拖进超时，本仓有前科。）
        var thisByCurrency: [String: Double] = [:]
        for entry in totals { thisByCurrency[entry.currency, default: 0] += entry.total }
        var prevByCurrency: [String: Double] = [:]
        for entry in previousTotals { prevByCurrency[entry.currency, default: 0] += entry.total }
        var stackedDeltas: [(currency: String, delta: Double)] = []
        for currency in Set(thisByCurrency.keys).union(prevByCurrency.keys) {
            let delta = (thisByCurrency[currency] ?? 0) - (prevByCurrency[currency] ?? 0)
            // 上期完全没有这个币种时不报差额（假基线护栏）；差额为 0 的不进这行字。
            guard delta != 0, prevByCurrency[currency] != nil else { continue }
            stackedDeltas.append((currency: currency, delta: delta))
        }
        stackedDeltas.sort { a, b in
            abs(a.delta) != abs(b.delta) ? abs(a.delta) > abs(b.delta) : a.currency < b.currency
        }

        let bucketRows = rows.map { (category: $0.category, currency: $0.currencyCode,
                                     amount: $0.amount, entryKind: $0.entryKind) }
        let buckets = categoryNetTotals(rows: bucketRows)

        // ⭐ 两组榜单的**排序档**取自上面那一次裁定（2026-08-24 修 §7-77 与它的商户同族）：
        // 屏幕上这两组数走的是折算值，名次就得按折算值排 —— 一个「≈£26 排在 £300 上面」
        // 的榜单同时违反宪章⑨的两句（同口径 / 数据不说谎）。
        // ⛔ 别把这两个调用挪回 `make` / `makeYear`：那里拿不到 `resolved`，自己再判一次
        // 就是第二个判官（「一次裁定」正是本函数存在的理由）。
        var merchants: [MerchantBucket] = []
        if wantsMerchants {
            merchants = topMerchants(rows: rows, limit: 3, resolvedTier: resolved != nil,
                                     target: target, table: table)
        }

        // 退款分子 = 净额为负的**桶**按币种汇总（口径见 `negativeBucketAmounts`）。
        let refundTotals = TransactionManager.asTotals(negativeBucketAmounts(buckets))

        // 记账天数。
        // ⭐ **D-F 裁定（R-L）：这两个数（笔数 `count` 与这里的记账天数）含全部行，⛔ 不接判据。**
        // 它们回答的是「你**记**了多少」（笔数 / 记了几天），
        // 而一笔充值同样是用户亲手记下的一笔账 —— 判据与 `milestoneFact` 那条
        //「第 100 笔账数的是记账动作」逐字相同。⛔ 别顺手接上：那会让回顾页那句
        //「32 笔」与账单页数得出来的行数对不上，而用户能一行一行数。
        // （原来是「这三个数」—— 第三个「当天记的占几笔」`sameDayCount` 2026-09-28 删了，墓碑在字段表里。）
        var loggedDays = Set<Date>()
        for row in rows {
            loggedDays.insert(calendar.startOfDay(for: row.createdAt))
        }

        return ReviewDigest(
            totals: totals,
            converted: resolved?.spent,
            topCategories: topCategories(rows: bucketRows, limit: 3,
                                         resolvedTier: resolved != nil,
                                         target: target, table: table),
            topMerchants: merchants,
            largest: largestRow(rows, resolvedTier: resolved != nil, target: target, table: table),
            delta: resolved?.delta,
            stackedDeltas: stackedDeltas,
            hasPreviousData: !previousTotals.isEmpty,
            count: rows.count,
            daysLogged: loggedDays.count,
            refundTotals: refundTotals)
    }

    // MARK: - 最大一笔（三档）

    /// 只在**正支出**里取（退款的绝对值再大也不是「最大一笔消费」）。三档：
    /// · 折算档（整卡 resolve 成功）：按**折算值**比大小，`converted` 给出目标币金额
    ///   （显示原币 + ≈折算）。折算走 `CurrencyConversion.breakdown` 的单元素形式 ——
    ///   与回顾页 Top3 的桶金额（`ReviewView.convertedAmountText`）逐分共用同一条数学，取整到目标币最小单位后再比
    ///   （当年写的是「与概览卡分类胶囊」—— 那条胶囊 2026-09-03 版式重排整族删了）。
    /// · 单币种档（正支出只有一种币）：按原值比，`converted` = nil。
    /// · 多币种且折算不了：**整行省略**（返回 nil）—— 不跨币种比大小，
    ///   少显示一个数好过显示一个要解释的数。
    ///
    /// 并列时取日期早的、再并列按商户名升序 —— 顺序必须确定（同 Top3 的理由）。
    ///
    /// ⭐ **D-F（R-L）：不计入合计的行不参选** —— 一笔 £500 的**充值**几乎必然是
    /// 当月绝对值最大的一行，而「最大一笔**消费**」这句话里那两个字是承重的。
    ///
    /// ⚠️⚠️ **2026-09-09 改判后这段碑收窄了一格（⛔ 别照旧句子读）**：原文写的是
    /// 「一笔 £500 的**充值/借出**几乎必然是…」。借出那半句今天是假的 ——
    /// 用户改判之后借贷两档 `countsTowardSpending == true`，于是**一笔 £500 的借出
    /// 完全可以是「本月最大一笔」，而且那句话是真的**：那 £500 确实出了手
    /// （收付实现制，整段裁定在 `LedgerEntryKind` 文件头）。
    /// ⛔ **别给 `largestRow` 加 entryKind 闸把借贷行挡回去** —— 那是把唯一判据抄成第二份，
    /// 而且会让回顾页那句「最大一笔」与 hero 那个数出自两批行（宪章⑨）。
    /// ⇒ 这个函数**一个字都不用改**：它读的是 `countsTowardSpending`，判据翻了它就跟着翻。
    private static func largestRow(_ rows: [ReviewRow],
                                   resolvedTier: Bool,
                                   target: String,
                                   table: ExchangeRateTable?) -> (row: ReviewRow, converted: Double?)? {
        let positives = rows.filter { $0.amount > 0 && $0.countsTowardSpending }
        guard !positives.isEmpty else { return nil }

        if resolvedTier, let table {
            // 逐行折算。resolve 成功时区间里的每个币种都在表里（结构上必然），
            // 万一有一行折不出来还是整行放弃 —— 不猜。
            var best: (row: ReviewRow, converted: Double)?
            for row in positives {
                guard let value = CurrencyConversion.breakdown(
                    single: row.amount, in: row.currencyCode,
                    to: target, using: table)?.total else { return nil }
                if let current = best {
                    if value > current.converted
                        || (value == current.converted && isEarlierTie(row, than: current.row)) {
                        best = (row, value)
                    }
                } else {
                    best = (row, value)
                }
            }
            return best.map { (row: $0.row, converted: $0.converted) }
        }

        let currencies = Set(positives.map(\.currencyCode))
        guard currencies.count <= 1 else { return nil }   // 多币种、无表：不跨币种比大小
        let best = positives.reduce(positives[0]) { current, row in
            if row.amount > current.amount { return row }
            if row.amount == current.amount, isEarlierTie(row, than: current) { return row }
            return current
        }
        return (row: best, converted: nil)
    }

    /// 并列判据：日期早的赢，再并列按商户名升序。
    private static func isEarlierTie(_ a: ReviewRow, than b: ReviewRow) -> Bool {
        a.date != b.date ? a.date < b.date : a.merchant < b.merchant
    }

    // MARK: - 小工具

    /// 按币种分组的**每一笔**，排序同 `TransactionManager.periodAmounts`
    /// （净额降序、并列币种码升序）。折算档要逐笔取整，所以这里不许先加起来。
    ///
    /// ⭐ **D-F（R-L）**：与 `TransactionManager.amounts(in:)` 那道咽喉逐字同判据 ——
    /// 回顾页 hero 与概览卡 hero 的 parity 契约（`compose` 的注释）要求两条路
    /// 排除同一批行，否则「同一个月两页两个数」当场成立。
    private static func netAmounts(_ rows: [ReviewRow]) -> [CurrencyAmounts] {
        var groups: [String: [Double]] = [:]
        for row in rows where row.countsTowardSpending {
            groups[row.currencyCode, default: []].append(row.amount)
        }
        return groups.map { CurrencyAmounts(currency: $0.key, amounts: $0.value) }
            .sorted { a, b in
                a.total != b.total ? a.total > b.total : a.currency < b.currency
            }
    }
}
