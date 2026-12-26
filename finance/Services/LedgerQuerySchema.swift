//
//  LedgerQuerySchema.swift
//  finance
//
//  「查」动词的第二跳：一句话 → **一组受约束的查询参数**。
//
//  ⭐⭐ **模型永远不看数据。** 它只在封闭词表里挑几个格子（问什么 / 哪一段时间 /
//     限定在哪个分类·币种·商户），取数、聚合、渲染全部在代码侧
//     （`LedgerQueryEngine` + 结果卡）。这条不是性能考虑而是结构约束：
//     一个读过账本的模型，说出来的任何一个数字都要有人去核对，而没有人会核对。
//     ⛔ 别把「让模型总结一下这个月」加回来 —— 那正是这套设计要绕开的东西。
//
//  ⚠️ **这个文件刻意不依赖 App 的任何东西**（只 Foundation + FoundationModels），
//     理由与 `AssistantRouter.swift` / `AssistantDeltaSchema.swift` 逐字相同：
//     `scripts/ailab` 的评测台**直接编译这份源码**（run.sh 的 `PRODUCTION_SOURCES`，
//     ⛔ 不 cp、不复刻）。所以这里⛔ 不许出现 `L()`（拒绝话术在 `SmartSettingsView`）、
//     ⛔ 不许 import SwiftUI/SwiftData、⛔ 不许引用 `MonthPeriod`/`TransactionManager`
//     （周期解析在 `LedgerQueryEngine.LedgerPeriodResolver`）。
//
//  ⭐ 复用 `AssistantDeltaSchema` 的 `DeltaFieldPlan` / `DeltaFieldShape` /
//     `DeltaRuntimeVocabulary` 三件（同一个编译单元里已经有了）—— 再造一套「一格长什么样」
//     等于把同一条判据抄两份，而两份判据的漂移不会有任何东西红。
//
//  ⭐ 三条形状来源（R-A/R-C 本机实测，不是从调研抄的）：
//   ① **anyOf 有排列偏置**（P2）：没有有效信号时模型按枚举位置选。所以这里两张封闭词表
//      都把**最常见的那一档排在第一位**（`total` / `thisPeriod`）—— 偏置的方向被
//      刻意对齐到「答错了也是答成最普通的那个问题」，⛔ 而不是随手排。
//   ② **自由 String 字段会被凭空填**（P2-B：域外句平均填 5 格；P4：预算格被造出一个 2000）。
//      这里只有 `merchant` 一格是自由的，于是它有两道闸：`sanitizedMerchant` 要求
//      **这个串真的出现在用户原话里**，且结果卡必须印一行「按商户 X 过滤」——
//      看不见的过滤条件比抽错还危险（用户会拿一个被过滤过的数当全量的数）。
//   ③ **代码侧关键词先验排在模型前面**（R-C 三票合成的同一条纪律）：对用户自己打的字
//      做严格匹配，命中即高精度；模型那一跳只负责先验落空的句子。
//

import Foundation
import FoundationModels

// MARK: - 1. 两张封闭词表

/// 查询覆盖的时间段。**固定相对词表** —— ⛔ 不接受「2026 年 3 月」这种绝对日期
/// （那是另一套解析器，且模型给日期这件事在 P4 上就翻过车）。
///
/// ⭐ **顺序即偏置**（P2）：`thisPeriod` 排第一，因为「这个月」是绝大多数问句的默认时段。
///
/// ⭐⭐ **`thisPeriod` 与 `thisCalendarMonth` 是两档，不是一档**（kickoff §9-Q1 拍板）：
/// 用户开了发薪日档（`MonthPeriod` 自定义起始日）时，账单页/概览卡看到的「本月」是
/// **账单周期**，而分析页/回顾的「8 月」是**自然月** —— 两个数不一样。查动词的默认口径
/// 跟**用户天天看的那个数**（账单周期），自然月单独一档；两档在结果卡上都必须标出来
/// （宪章⑨：同一数据两处显示必须同口径）。自然月档下两者逐字节相同。
///
/// ⭐⭐ **2026-08-19 W3（审计缺口⑥）从 9 档补到 16 档，三条纪律必须一起读**：
///
/// ① **新档一律追加在表尾，既有九档的位置一格没动。** 顺序即偏置（P2 本机实测）——
///    `LedgerQuerySchema.periodOptions` 就是 anyOf 的候选顺序，挪动任何一个既有取值
///    都会改变**所有**没有强信号的句子落在哪一档。追加式扩表是对一个联合分布最小的扰动，
///    而新档全是「更窄、更少被问到」的时段，落在偏置的远端正是想要的方向。
///    ⛔ 别为了「按时间长短排好看」重排这张表。
///
/// ② **每加一档「本 X」就必须同时加它的「上 X」。** 两条判据：
///    · `.delta` 聚合结构上需要一段**紧邻的上一期**（`LedgerPeriodResolver.previousRange`
///      每一档都要答得出来），否则新档在 delta 上只能落一次 `.deltaNeedsBoundedPeriod`
///      —— 那是把「补了一档时段」变成「补了一档一半能用的时段」；
///    · 会问「这周花了多少」的人下一句就是「上周呢」。只补一半等于把拒绝话术
///      变成一张记不住的名单。
///    ⇒ 今天/昨天、本周/上周、本季/上季 **三对成对进表**。
///    `monthBeforeLast`（上上个月）是这条规则的**唯一例外**：它是同一族的第三步而不是一对，
///    收它是因为「上上个月」在中文里是一个高频独立说法（此前它就明晃晃躺在
///    `.unsupportedPeriod` 的词表里），它的上一期由 `previousRange` 结构性算出来
///    （= 再往前一期），⛔ 不再往前铺第四档。
///
/// ③ **16 档之后 `unsupported` 仍然只有一格做不到**（`.delta` × `.allTime`）——
///    新档全部有界、全部有紧邻上一期。`LedgerQueryBoundaryTests` 里那句
///    `refusedCount == 1`（现在跑的是 7 × 16 = 112 格）是这条设计的会红读者。
enum LedgerQueryPeriod: String, CaseIterable, Sendable, Hashable {
    /// 本月 / 本期 —— **账单周期口径**（跟随 `MonthPeriod`）。默认档。
    case thisPeriod
    /// 上月 / 上期 —— 账单周期口径。
    case lastPeriod
    /// 本自然月（1 号到月底），⛔ 不跟随发薪日设置。
    case thisCalendarMonth
    /// 上一个自然月。
    case lastCalendarMonth
    /// 近 3 个自然月（含本月）。
    case last3Months
    /// 近 12 个自然月（含本月）。
    case last12Months
    /// 今年（1 月 1 日起）。
    case thisYear
    /// 去年整年。
    case lastYear
    /// 全部（整个账本，无下界）。
    case allTime
    // —— ⬇️⬇️ W3 追加七档。⛔ 新档一律加在这条线**以下**（碑见类型头①）。
    /// 上上个月 / 上上期 —— **账单周期口径**（与 `thisPeriod` / `lastPeriod` 同一族）。
    case monthBeforeLast
    /// 本周 —— 自然周，周起始日跟随系统地区（碑在 `MonthPeriod.weekRange`）。
    case thisWeek
    /// 上周 —— 自然周。
    case lastWeek
    /// 今天 —— 自然日。
    case today
    /// 昨天 —— 自然日。
    case yesterday
    /// 本季度 —— 自然季度（1–3 / 4–6 / 7–9 / 10–12 月）。
    case thisQuarter
    /// 上季度 —— 自然季度。
    case lastQuarter
    /// 近 6 个自然月（含本月）；只走代码先验，不改变生成候选。
    case last6Months

    /// ⭐⭐⭐ **进 anyOf 的那几档 —— 它不是全集，而这是 W3 最贵的一条实测结论。**
    ///
    /// **病例（本机连跑七趟量出来的）**：把 `period` 的 anyOf 从 9 个取值加到 16 个之后，
    /// 端侧模型开始**间歇性抛 `guardrailViolation`** —— 每趟 0–2 句，落在**随机**的句子上
    /// （`q-last-merchant`「上次在星巴克花了多少」、`en-merchant-filter`、`no-amount-range` 都中过），
    /// 而那几句一个字都没改。逐项排除：
    ///  · HEAD 那份代码 + 老语料：连跑 4 趟 **0 次**；
    ///  · 新代码 + **老语料**（59 句）：2 趟里 1 趟有 2 次 ⇒ **不是语料变长**；
    ///  · 新代码 + 去掉字段描述里新加的那句话：3 趟 1/2/1 次 ⇒ **不是 prompt 文字**；
    ///  · 新代码 + **anyOf 只放前 9 档**：2 趟 **0 次**，且 case-level **一分没掉**（86/87）。
    /// ⇒ 判据落在**候选表的长度**上。⚠️ 后果比「答错一档」重得多：`guardrailViolation`
    ///   会把**整句话**打成一次错误（用户看到的是「AI 拒绝了这句话」），而它命中的是
    ///   与新档毫无关系的老问句 —— 也就是说，这一格的代价由**别的句子**付。
    ///
    /// ⭐ 所以七个新档**只走代码先验**（`LedgerQueryRules.periodMarkers` 的六语词表），
    /// ⛔ 不进模型词表。这与本仓最深的那条纪律逐字同源（评测台 §2 第 9 条：
    /// **凡是代码读得准的就别给模型**）—— 「今天 / 本周 / 上季度」是一张**封闭词表**上的字面匹配，
    /// 代码做得比模型好，而模型那一跳本来就只负责「先验落空」的句子。
    /// 实测支持这条：anyOf 收回 9 档之后，15 条新时段语料**一条都没掉**（全靠先验命中）。
    ///
    /// ⚠️ 先验落空又没进 anyOf 的后果是**落到默认档 `thisPeriod`**（结果卡上写着它答的是哪一段）——
    /// 那是「答一个最普通的问题」，与本文件通篇的失败方向一致。
    /// ⛔ **别把七个新档「顺手补进」这张表**：补之前先把上面那七趟重做一遍。
    static let modelVocabulary: [LedgerQueryPeriod] = [
        .thisPeriod, .lastPeriod, .thisCalendarMonth, .lastCalendarMonth,
        .last3Months, .last12Months, .thisYear, .lastYear, .allTime,
    ]
}

/// **这一行是哪一种资金流动** —— 查与改共用的那张 AI 侧词表（2026-08-18 轮 R-M0）。
///
/// ⭐⭐ **它刻意与库里那个 `LedgerEntryKind` 不是同一个枚举**，两条理由：
///  ① 这个文件要能被 `scripts/ailab` 的 Mac 评测台**单独编译**（只 Foundation +
///     FoundationModels），而 `LedgerEntryKind.swift` 尾部挂着 `extension Transaction`
///     —— 把它拉进评测台就等于把整个 SwiftData 模型层拉进去；
///  ② 库里那五档里有一档在 UI/AI 上**不该单独出现**：`loanRepay`（对方还钱）与
///     `loanOut`（借出去）在用户嘴里是**同一件事**（「跟老王的账」），方向由
///     **金额符号**表达（负数 = 钱回来了，沿用全仓退款语义）。给模型两个几乎同义的
///     枚举值 = 让它在一个用户根本没表达过的区分上掷骰子。
///     ⇒ 这里坍缩成一个 `.loan`，映射在 `LedgerKindBridge`（**全 App 唯一一处**）。
///
/// ⭐ 还多一档 `.plain`：它是「普通消费」，在库里是 `entryKind == nil`。
/// 「这几笔不算垫付了」要说得出这一档，否则用户没有回头路。
///
/// ⚠️ rawValue 进 anyOf 词表与评测台 golden —— **改名 = 全量重录**。
/// ⭐ 顺序即偏置（P2）：把最常被问到的 `.reimbursable` 排第一。
/// ⚠️⚠️ 但偏置在这一格上**不是主要防线** —— anyOf 没有「不填」的偏置（P7 实测：
/// 26 句里 11 句被凭空填了币种、8 句被填了分类），所以这一维必须过
/// `LedgerQueryRules.mentionsKind` / `kindPrior` 那道「用户真的说了吗」的闸。
enum LedgerQueryKind: String, CaseIterable, Sendable, Hashable {
    /// 垫付待报销。
    case reimbursable
    /// 借出 / 回款（**一档**，方向由金额符号表达 —— 见上面那段碑）。
    case loan
    /// 储值卡充值。
    case topUp
    /// 存入存钱目标。
    case savingsDeposit
    /// 普通消费 / 退款（库里 `entryKind == nil`）。
    case plain
}

/// **结清了没有** —— 只对 `.reimbursable` / `.loan` 两档有意义（代码侧再验一次）。
///
/// ⭐ 判据是 `Transaction.settledAt` 的 nil / 非 nil，**没有第三种状态**
/// （碑在 `Transaction.settledAt`：「⛔ 别再加 `settleState` 字符串列」）。
/// ⚠️ 它是**归档标记**不是余额判据（本轮铁律②）：「还有多少没报」= 用它过滤出待办那批，
/// 而每一笔的金额仍然来自 `amount` 那一格。
enum LedgerQuerySettleState: String, CaseIterable, Sendable, Hashable {
    /// 还没回来（`settledAt == nil`）。⭐ 排第一 —— 「还有多少没报」是这一维的门面问句。
    case outstanding
    /// 已经回来了（`settledAt != nil`）。
    case settled
}

/// 结果卡上「按 … 过滤」那一行的**维度清单**（顺序即印法）。
///
/// ⭐⭐ 它是 `LedgerQuery.activeFilters` / `hasFilters` 与 `SmartSettingsView.filterLine`
/// 之间**唯一**的那条结构联系 —— 加一维就要在视图里加一行，靠的是穷举 `switch`
/// 编译期变红，⛔ 不是靠人记住（碑在 `activeFilters` 上，那里写着这条纪律是怎么漏掉的）。
enum LedgerQueryFilter: CaseIterable, Sendable, Hashable {
    case category
    case merchant
    case currency
    case kind
    case settleState
    case account
    /// 金额上下界**合成一维**：卡上是一句话（`amountScopeText`），⛔ 别拆成两行。
    case amount
}

/// 问的是**哪一种数**。⛔ 每一个取值都必须对应 `LedgerQueryEngine` 里一段真实实现 ——
/// 加枚举值不加实现时，引擎那边的穷举 `switch` 编译期就红，`LedgerQueryEngineTests`
/// 的 inventory 对拍再红一次（判据碑写在那条测试上）。
///
/// ⭐ 顺序即偏置：`total` 第一（「花了多少」是最普通的问法）。
enum LedgerQueryAggregate: String, CaseIterable, Sendable, Hashable {
    /// 一个合计（按币种分列，⛔ 永不跨币种求和）。
    case total
    /// 按分类拆开。
    case byCategory
    /// 花得最多的几家商户。
    case topMerchants
    /// 与**相邻上一期**的差额。
    case delta
    /// 逐月走势（近 12 个自然月，单一币种）。
    case trend
    /// 笔数。
    case count
    /// 最近的那一笔（日期 / 商户 / 金额）。
    case lastOccurrence
}

// MARK: - 2. 一次查询

/// 金额区间的**一个边界**（2026-08-19 W3，审计缺口⑧）。
///
/// ⭐⭐ **这一格结构上不给模型** —— 它由 `LedgerQueryRules.amountBounds` 从原话里读。
/// 理由是本仓最贵的那条教训的直接推论（评测台 §2 第 9 条 / 审计 B1 的碑 / R-A 的账）：
/// **自由数值字段会被凭空填**（P4 实测「预算按周算行不行」被造出一个 `budget=2000`）。
/// 在查动词上一个凭空的阈值会把答案静默砍掉一大半，在**改动词**上它会决定
/// 哪几百笔账被改掉/删掉。而这半边代码真的做得到：用户自己打的阿拉伯数字是无歧义的。
/// ⛔ 别为了「让模型多帮一点忙」把 amountAbove / amountBelow 加进 schema 的 fieldPlans。
///
/// ⚠️ **含不含端点是判据的一半，不是细节**：「超过 100」不含 100、「至少 100」含 100、
/// 中文的「100 以上」按惯例**含** 100。一笔正好 100 的账在这三种问法下的去留不一样，
/// 而用户看得见那一笔（结果卡印着条件、确认卡印着样本行）——
/// `LedgerAmountBoundTests.exactlyOnTheBoundary` 是它会红的读者。
struct LedgerAmountBound: Equatable, Sendable {
    /// 阈值（正数，**已经是绝对值口径** —— 见 `LedgerRowMatcher` 上那段碑）。
    let value: Double
    /// 「至少 100」/「100 以上」= true（含 100）；「超过 100」= false（不含 100）。
    let isInclusive: Bool

    init(_ value: Double, inclusive: Bool) {
        self.value = value
        self.isInclusive = inclusive
    }
}

/// 一次查询的**全部参数**。⭐ 它是纯值类型：模型产出它、代码执行它、卡片渲染它，
/// 三者之间不传任何自由文本。
struct LedgerQuery: Equatable, Sendable {
    var aggregate: LedgerQueryAggregate
    var period: LedgerQueryPeriod
    /// 限定分类（库里真实存在的分类名，anyOf 约束 + 代码侧再验一次）。
    var category: String?
    /// 限定币种（ISO 4217，取自 `recentCurrencies` 候选 + 代码侧再验一次）。
    var currency: String?
    /// 限定商户（自由串，只做**子串匹配**）。⚠️ 见文件头②：它必须在结果卡上被看见。
    var merchant: String?
    /// 限定资金流动档（R-M0）。⚠️ 与下面那一维一样，**必须印在结果卡上** ——
    /// 一个看不见的过滤条件会把一个正常问题的答案静默砍掉一大半。
    var kind: LedgerQueryKind?
    /// 限定结清状态（R-M0）。⚠️ 只在 `kind ∈ {.reimbursable, .loan}` 时有意义
    /// （`resolve` 里代码侧再验一次 —— 「这个月充值结清了吗」不是一个问题）。
    var settleState: LedgerQuerySettleState?
    /// 限定**储值账户**（2026-09-02 波 3 · B3-04）——「健身卡这个月花了多少」。
    ///
    /// ⭐⭐ **它只有代码先验这一条路，schema 里根本没有这一格**（与金额两维同一档处置）。
    /// 理由是 P7 那条实测：anyOf **没有「不填」的偏置**，26 句里 11 句被填了词表第一项 ——
    /// 而账户是一个会把答案**静默砍掉一大半**的过滤维（「这个月花了多少」被答成
    /// 「健身卡里花了多少」）。⛔ 别为了「让模型多帮一点忙」把它加进 `fieldPlans`：
    /// 那一格加回去的同时还要付一次 anyOf 变长的账（W3 实测：`period` 从 9 档加到
    /// 16 档之后端侧模型开始间歇性抛 `guardrailViolation`）。
    /// ⚠️ 判据整条走 `LedgerEditRules.mentionsAccount`（改动词那一侧的同一份）——
    /// 「健身卡」在查和改里必须指同一张卡。
    /// ⚠️ 它**必须印在结果卡上** —— 真正的读者是 `SmartSettingsView.filterLine`
    /// （经 `activeFilters` 那张穷举枚举，⛔ 别照旧句子去找 `hasFilters`：
    ///  那一格今天只回答「要不要印这一行」，印哪几维由枚举说了算）：
    /// 看不见的过滤条件比抽错更危险。
    /// ⛔ **它不是「卡里还剩多少」**：那一问照旧被 `.cardBalance` 当场拒
    /// （波 3 · B3-08，碑在那个 case 上）—— 这一维答的是「从这张卡里花掉了多少」，
    /// 是一个**求和**；余额是 `Σ充值 − Σ卡内消费`，那是另一份口径，全 App 只在储值卡页上有。
    var account: String?
    /// 金额下界（W3）。⭐ 代码侧从原话里读，⛔ 不在 schema 里（碑见 `LedgerAmountBound`）。
    var amountAbove: LedgerAmountBound?
    /// 金额上界（W3）。
    var amountBelow: LedgerAmountBound?

    init(aggregate: LedgerQueryAggregate = .total,
         period: LedgerQueryPeriod = .thisPeriod,
         category: String? = nil,
         currency: String? = nil,
         merchant: String? = nil,
         kind: LedgerQueryKind? = nil,
         settleState: LedgerQuerySettleState? = nil,
         account: String? = nil,
         amountAbove: LedgerAmountBound? = nil,
         amountBelow: LedgerAmountBound? = nil) {
        self.aggregate = aggregate
        self.period = period
        self.category = category
        self.currency = currency
        self.merchant = merchant
        self.kind = kind
        self.settleState = settleState
        self.account = account
        self.amountAbove = amountAbove
        self.amountBelow = amountBelow
    }

    /// 这一问真正生效的那几维过滤（**顺序即结果卡上的印法**）。
    ///
    /// ⭐⭐ **它是「加一维就要加一行」这条纪律的结构件**（2026-09-02 波 3 收账批）：
    /// 原来 `hasFilters` 是一串手写的 `!= nil` OR，而真正把过滤条件**印上屏**的是
    /// `SmartSettingsView.filterLine` —— 两者之间没有任何结构联系，`hasFilters`
    /// 全仓**只有测试在读**。⇒ 那条纪律全靠人记住，而 `kind` / `settleState`
    /// 两维就是这么漏印了一整轮（本机实读坐实：`filterLine` 只印五维）。
    /// ⇒ 现在 `filterLine` 是对这张枚举的**穷举 switch**：加一个 case，视图当场编译红。
    /// ⛔ 别把这里改成 `Set` —— 顺序是卡上那行字的顺序，是判据的一部分。
    var activeFilters: [LedgerQueryFilter] {
        LedgerQueryFilter.allCases.filter { filter in
            switch filter {
            case .category:    return category != nil
            case .merchant:    return merchant != nil
            case .currency:    return currency != nil
            case .kind:        return kind != nil
            case .settleState: return settleState != nil
            case .account:     return account != nil
            case .amount:      return amountAbove != nil || amountBelow != nil
            }
        }
    }

    /// 有没有任何一维过滤 —— 结果卡靠它决定要不要印那行「按 … 过滤」。
    /// ⚠️ 金额两维**必须算进来**：一个看不见的金额条件与一个看不见的商户条件
    /// 一样会把答案静默砍掉一大半（文件头②的同一条）。
    var hasFilters: Bool { !activeFilters.isEmpty }

    /// 金额条件的**规范串**（`">100"` / `">=20,<=50"` / `"<50"`，没有条件 = nil）。
    /// ⭐ 全 App 唯一一份写法 —— 结果卡、确认卡、评测台判分、单测**共用它**，
    /// ⛔ 别在任何一处另拼一次（两份写法漂了就没人看得出评测台在判什么）。
    var amountTag: String? { LedgerQueryRules.amountTag(above: amountAbove, below: amountBelow) }
}

// MARK: - 3. 域内拒绝边界

/// **域内、但今天的引擎做不了**。⭐ 这是一族与「域外」完全不同的答复：
/// 用户问的确实是他的账本，只是这一问超出了引擎的能力面 —— 所以话术必须
/// **点名做不到的是哪一件事**，并给一句「试试这样问」，⛔ 不是一句「我帮不上」。
///
/// ⚠️ 判据（词表）在这里、话术在 `SmartSettingsView`（`L()`）—— 与路由那一层同样的分工，
/// 理由见文件头（这份源码要能被 Mac 评测台单独编译）。
enum LedgerQueryRefusal: String, CaseIterable, Sendable, Hashable {
    case mixedActions
    /// 助手不按税务标记过滤；不能返回没有过滤的全量冒充答案。按标记的清单与合计在「税务标记」页上
    /// （话术指过去，B098 F1，2026-10-13）。
    case taxDimension
    /// 助手不读固定支出年化；那个数在周期账页，且只在「固定支出年化」模块开着时才显示（模块默认关，
    /// 话术点名先去功能库打开它，B098 F2，2026-10-13）。
    case fixedCosts
    /// 金额开区间（「超过多少的」「50 到 100 之间」）里**读不出阈值**的那一半。
    ///
    /// ⚠️⚠️ **2026-08-19 W3（审计缺口⑧）把这条边界收窄了，⛔ 但没有整条撤掉**：
    /// 阈值现在由 `LedgerQueryRules.amountBounds` **在代码侧从原话里读**（纯函数、零模型），
    /// 读得出就执行（`LedgerQuery.amountAbove/amountBelow` → `LedgerRowMatcher` 内存过滤）。
    /// 读不出的才落到这里 —— 那是「超过一万」（没有阿拉伯数字）、「贵的那几笔」
    /// （根本没有阈值）这一族。话术因此也换了：⛔ 别再说「我不会按金额挑账」，
    /// 那句话从今天起是假的。
    case amountFilter
    /// 非相邻期对比（「比去年这个月」「同比」）。引擎的 delta 只有「本期 vs 紧邻上一期」。
    case nonAdjacentComparison
    /// 平均 / 中位数 / 预测。
    case averageOrForecast
    /// 预算还剩多少 / 还能花多少 —— 账单页概览卡上就有，⛔ 不在这条链路上重算一份。
    case budgetRemaining
    /// **某张储值卡里还剩多少**（「健身卡还剩多少」）—— 那个数在储值卡页上，
    /// ⛔ 不在这条链路上重算一份（2026-08-18 轮 R-M0）。
    ///
    /// ⭐ 与上面那条 `budgetRemaining` **逐字同构**，复用先例、零新机制：
    /// 话术点名做不到的是哪一件、给一句「这个数在哪一页」，⛔ 不是「我帮不上」、
    /// ⛔ 不新增深链（全仓深链只有 4 条，没有一条通向设置页里的功能页）。
    /// ⚠️ 为什么不做：卡余额是 `Σ充值 − Σ卡内消费`，那是**一个减法**，
    /// 而这条链路的 `LedgerQueryAggregate` 每加一个值都要在引擎里加一段实现 +
    /// 与 inventory 对拍再红一次。储值卡页上那个数已经是唯一一份口径了，
    /// 在这里重算第二份正是宪章⑨「同一数据两处显示必须同口径」要挡的东西。
    case cardBalance
    /// 位置 / 卡片 / 支付方式维度：字段在库里，但没有任何一份按它们分组的口径。
    case otherDimension
    /// 商户**净额**榜 / 退款榜：`ReviewDigest.topMerchants` 只吃正支出（契约 §1）。
    case merchantNetRanking
    /// 词表覆盖不到的时段。
    ///
    /// ⚠️ 2026-08-19 W3（审计缺口⑥）**大幅收窄**：今天 / 昨天 / 本周 / 上周 / 上上个月 /
    /// 本季 / 上季 七档已经进了 `LedgerQueryPeriod`，从这张表里摘掉了。
    /// 今天还留在这里的是三族：**滚动天窗**（前天、这几天、近 7 天、past week ——
    /// 它们不是自然日/自然周，映射过去就是静默答了另一段时间）、**再往前一步**
    /// （上上周、上上季度、大前年）、**绝对日期**（某年某月，那是另一套解析器）。
    case unsupportedPeriod
    /// 「全部」时段没有「上一期」—— delta 需要一个有界的时段。
    /// ⚠️ 这一条**不是**词表判出来的，是 `LedgerQueryRules.unsupported(_:)` 在
    /// 参数落定之后判的（引擎能力边界，不是措辞边界）。
    case deltaNeedsBoundedPeriod
}

// MARK: - 4. 判据（纯函数，零模型 —— 穷举测试钉在这一层）

enum LedgerQueryRules {

    // MARK: 4.1 拒绝词表（⚠️ 有序：从上往下先命中的赢）

    /// ⚠️⚠️ **收词标准：这个词出现时，句子几乎一定在要一件引擎做不到的事。**
    /// ⛔ 通用词一个都不许进 —— 误拒的代价是「我明明问的是很普通的问题却被顶回来」，
    /// 而那比答成另一个问题伤得多（R-C P5 那格「域内被误拒 0/58」是同一条纪律）。
    ///
    /// ⚠️ 英文那一半是必需品不是锦上添花（R-C 模拟器实测碑：目标市场是英国/德国/瑞士）。
    /// ⛔ 英文里的 `over` / `under` **刻意不收**：`over the last 3 months` 是一句
    /// 完全正常的时间状语，收了它等于把一大片正常问句判成金额开区间。
    static let refusalMarkers: [(refusal: LedgerQueryRefusal, markers: [String])] = [
        // —— 卡余额档排在**预算档之前**（R-M0）：「健身卡还剩多少」里有「还剩多少」，
        //    而那正是 `budgetRemaining` 的一个标记 —— 排在后面的话，一句关于储值卡的
        //    问句会被答成「预算还剩多少在概览卡上」，那是**指错了一页**。
        //    ⚠️ 每一条都**带着「卡」这个词**：⛔ 裸的「还剩多少」不许进这一族
        //    （那是预算那一条的），否则一句「预算还剩多少」会被这一条先吃掉。
        (.cardBalance, AssistantLexiconL10n.merge(base: [
            "卡里还剩", "卡还剩", "卡里有多少", "卡余额", "储值卡还剩", "次卡还剩",
            "卡上还有", "卡里还有", "余额还剩", "还剩几次", "卡还有多少",
            "card balance", "left on the card", "left on my card",
            "balance on the card", "balance on my card", "how much is on the card",
            // 2026-09-05：卡名夹在中间的说法（「what's left on my gym card」）—— 在案拒绝要拒得到。
            "left on my", "left on the", "still on my", "balance left",
        ], AssistantLexiconL10n.qRefusalCardBalance)),
        // —— 预算档排在最前：「还能花多少」里有「多少」，落到别处就成了一个假答案
        (.budgetRemaining, AssistantLexiconL10n.merge(base: [
            "还能花", "还剩多少", "预算还剩", "预算剩", "剩下多少", "超预算了吗", "超支了吗",
            "还有多少可以花", "预算用了多少", "超过预算",
            "budget left", "left in my budget", "how much can i still",
            "remaining budget", "over budget",
            // 2026-09-05：「how much budget do I have left」此前不拒 ⇒ 答成本期支出合计（把「还剩」答成「花了」）。
            "budget do i have left", "budget have i got left", "budget remaining", "left of my budget",
            "left to spend", "can i still spend",
        ], AssistantLexiconL10n.qRefusalBudgetRemaining)),
        (.averageOrForecast, AssistantLexiconL10n.merge(base: [
            "平均", "均值", "中位数", "日均", "月均", "预测", "预计会", "照这样下去",
            "按这个速度", "估计要花", "推算",
            "average", "median", "forecast", "predict", "projection", "run rate",
            // ⭐ 2026-09-06：「at this rate how much will I spend this month」原型不拒 ⇒ 被答成
            //    **本期已花的合计**，而用户问的是月底会花到多少 —— 一个看起来完全正常的假答案
            //    （红线 §2-7 查询侧「静默错答」）。中文半边「照这样下去 / 按这个速度」早在。
            "at this rate", "at that rate", "will i spend", "am i on track",
            "on track to", "projected", "end up spending", "by the end of the month",
        ], AssistantLexiconL10n.qRefusalAverage)),
        (.nonAdjacentComparison, AssistantLexiconL10n.merge(base: [
            "去年同期", "去年这个月", "去年同月", "同比", "比前年", "跟前年", "和前年",
            "比上上", "跟上上", "和上上", "上上个月比",
            "same month last year", "same period last year", "year on year",
            "year-on-year", "two months ago compared",
        ], AssistantLexiconL10n.qRefusalNonAdjacent)),
        (.amountFilter, AssistantLexiconL10n.merge(base: [
            // ⚠️ 前 13 条是**比较词**，它们多一道闸（见 `amountComparators`）。
            "超过", "大于", "多于", "少于", "小于", "低于", "高于",
            "more than", "less than", "at least", "at most", "greater than", "cheaper than",
            // 下面这些自带单位/结构，单独出现就已经是金额区间了。
            "以上的", "以下的", "之间的", "块以上", "块以下", "元以上", "元以下",
            "between £", "between €", "between $",
            // ⭐ 2026-09-06：**「根本没有阈值」那一族**（碑上写着这一档收的就是它，但表里一条都没有）。
            //    「这个月最贵的一笔是哪个」原型答成「本期合计 + 凭空一个分类『餐饮』」——
            //    用户要的是一笔，拿到的是一个被过滤过的总额（红线 §2-7 查询侧最坏的那一侧）。
            //    ⚠️ ⛔ 「花得最多」一个字都不许进：那是 `topMerchants` 的门面说法
            //    （「哪家店花得最多」），收了它整族商户榜会被判成拒绝。
            "最贵的一笔", "最贵的那笔", "最贵的几笔", "最贵那笔", "贵的那几笔", "最大的一笔",
            "金额最大的", "最大那笔", "最小的一笔",
            "most expensive", "biggest purchase", "biggest single", "largest entry",
            "largest transaction", "priciest",
        ], AssistantLexiconL10n.qRefusalAmountFilter)),
        (.otherDimension, AssistantLexiconL10n.merge(base: [
            "在哪儿花的", "在哪里花的", "哪个地方", "什么地方", "地点", "位置维度",
            "哪张卡", "哪一张卡", "用哪张", "信用卡花了", "借记卡花了", "支付方式", "付款方式",
            "which card", "payment method", "by location", "where did i spend it",
            // ⭐ R-M4：利息（借贷模块的硬边界 ——「⛔ 不做利息」碑在 `IOUView` 文件头；
            //   这本账没有费率维度）。不拒的下场是「这笔借款利息多少」被答成
            //   借款总额 —— 一个答非所问的数比拒绝糟。⚠️ 英文收裸 `interest`：
            //   记账问句里它几乎只出现在这一种问题里（"interesting" 的误伤面
            //   是一句本来也答不了的闲聊）。
            "利息", "interest",
        ], AssistantLexiconL10n.qRefusalOtherDimension)),
        (.merchantNetRanking, AssistantLexiconL10n.merge(base: [
            "退款最多", "退得最多", "哪家退", "商户净额", "净额榜", "退款排行",
            "refunded the most", "net by merchant", "refund ranking",
            // ⭐ 2026-09-06：「which shop refunded me the most」原型不拒（表里只有连写的
            //    `refunded the most`，英文常态是中间夹一个 `me`）⇒ 落成一次**只吃正支出**的
            //    商户榜，答的是「哪家花得最多」而不是「哪家退得最多」—— 静默换了一个问题。
            "refunded me", "refunds by shop", "refunds by merchant", "who refunded",
        ], AssistantLexiconL10n.qRefusalMerchantNet)),
        // ⚠️⚠️ **2026-08-19 W3 收窄**：七档时段（今天/昨天/本周/上周/上上个月/本季/上季）
        //    已经进了 `LedgerQueryPeriod`，从这张表里整族摘掉。剩下的三族每一条都还
        //    **真的做不到**，且每一条都与某个新档差着一步 —— ⛔ 别顺手把它们也「补齐」：
        //    · **滚动天窗**（前天 / 这几天 / 近 7 天 / past week）：它们不是自然日、
        //      也不是自然周。把 `past week` 映射到 `.lastWeek` 就是**静默答了另一段时间**
        //      （滚动 7 天 vs 上一个自然周，交集通常只有几天）——宪章⑨。
        //    · **再往前一步**（上上周 / 上上季度 / 大前年）：这一族同时是**诱饵**
        //      （「上上周」里夹着「上周」），所以它们还要在 `periodDecoyClauses` 里
        //      被剪一次 —— 改动词那条路不过这张拒绝表，只有那道剪刀护得住。
        //    · **绝对日期**（某年某月）：那是另一套解析器，词表档从来不接（碑在类型头）。
        (.unsupportedPeriod, AssistantLexiconL10n.merge(base: [
            "前天", "这几天", "最近几天", "近几天", "大前年",
            "上上周", "上上星期", "上上个星期", "上上礼拜", "上上个礼拜",
            "上上季度", "上上个季度", "上上上个月",
            "day before yesterday", "week before last", "quarter before last",
            "last 7 days", "past 7 days", "last 30 days", "past week", "past few days",
            // ⭐ 2026-09-06（修复路 query）：**滚动天窗的中文半边整族缺**（红线 §2-5 中英对称
            //    第 N 次复发）——「最近 30 天花了多少」原型上一个字都不拒，被答成本期合计。
            //    数字形态的天窗（「最近 30 天」「近 7 天」）走下面的 `unsupportedDateShape`，
            //    这里收的是**不带数字**的那几种写法。
            "最近两周", "过去两周", "这两周", "近两周", "半个月", "两个星期", "上半月", "下半月",
            "fortnight", "fortnightly", "last couple of weeks", "past couple of weeks",
            // ⭐ 绝对日期（2026-09-05 原型加，2026-09-06 修复路**换实现、裁定不变**）：
            //    在案不收绝对日期（P-01），但此前查询链路**也不拒** ——「3 月 5 日那天花了多少」
            //    被答成本期合计 + 凭空一个分类。拒绝是安全方向；话术已有。
            //
            //    ⚠️⚠️ 原型把它铺成了 62 条「月N日/月N号」+ 31 条**裸序数**（`1st`…`31st`）。
            //    裸序数在这张**按归一化子串认**的表里是一个真缺陷：归一化删空白后
            //    「£30 this month」= `£30thismonth`，里面夹着 `30th` ⇒ 一句最普通的金额区间问句
            //    被判成「这段时间我查不了」（`qe-amt-between-symbols` 实测：
            //    `how much did I spend on things between £10 and £30 this month` → REFUSED）。
            //    同一个坑对 `£7 this…`（`7th`）、`£13 this…`（`13th`）、`£21 this…`（`21st`）全都成立
            //    —— 正是红线 §2-4 点名的「拉丁裸词按子串认」那一族（`rent`⊂`different` 的同胞）。
            //    ⇒ 整族搬进 `unsupportedDateShape`（**形状 + 词边界**，判在原文上）：
            //    裁定一个字没变，覆盖面反而更宽（「3 月」「in March」「on 5 March」「Q3」原型都漏）。
            //    ⛔ 别把裸序数加回这张表。
            "那天花", "那一天", "on that day",
        ], AssistantLexiconL10n.qRefusalUnsupportedPeriod)),
    ]

    /// ⚠️⚠️ **比较词多一道闸：后面必须紧跟一个数（或货币符号）。**
    ///
    /// 这条闸是本轮**实测红出来**的（`LedgerQueryBoundaryTests.normalQuestionsAreNeverRefused`
    /// 第一次跑就炸）：英文的 `more than` 在「how much **more than** last month」里是
    /// **比较**而不是金额区间 —— 而那正是查动词最常见的问法之一，把它判成拒绝就是
    /// 「我明明在问一个最普通的问题却被顶回来」。
    ///
    /// ⭐ 判据本身很简单：**一个没有数字的金额区间不是金额区间。**
    /// ⛔ 别退化成「整句里有数字就算」——「in the last 3 months, how much more than last month」
    /// 会再红一次（那个 3 是月份数，不是金额）。数字必须**紧跟在比较词后面**。
    /// ⚠️ 四语的四条（`plus de` / `mehr als` / `más de` / `mais de`，2026-08-19 R-Q）
    /// **必须**跟着进这个集合：它们在自己的语言里同样既是「比较」又是「金额区间」，
    /// 少了这道数字闸，「combien de **plus de** que le mois dernier」会被判成金额区间拒掉。
    static let amountComparators: Set<String> = Set(
        ["超过", "大于", "多于", "少于", "小于", "低于", "高于",
         "more than", "less than", "at least", "at most", "greater than", "cheaper than"]
        + AssistantLexiconL10n.qRefusalAmountFilter.all)

    /// 归一化之后（空白已被删光），`needle` 的**任意一次**出现后面是不是紧跟一个数或货币符号。
    static func followedByAmount(_ text: String, _ needle: String) -> Bool {
        guard !needle.isEmpty else { return false }
        var cursor = text.startIndex
        while let found = text.range(of: needle, range: cursor..<text.endIndex) {
            if found.upperBound < text.endIndex {
                let next = text[found.upperBound]
                if next.isNumber || "¥￥$£€".contains(next) { return true }
            }
            cursor = text.index(after: found.lowerBound)
            if cursor >= text.endIndex { break }
        }
        return false
    }

    /// **写出来的阈值**（不是阿拉伯数字的那一半）。⚠️ 只在紧跟着一个比较词/区间词时才算数
    /// （见 `mentionsUnreadableThreshold`）—— 裸的「一百」在「一百块的咖啡」里不是区间。
    ///
    /// ⛔ 别往这里塞「几」「some」这种模糊量词：它们不是阈值，收了会把
    /// 「这个月超市花了多少」这类句子拖进拒绝。
    static let spelledAmountWords: [String] = [
        "一百", "两百", "三百", "五百", "一千", "两千", "五千", "一万", "几百", "几千", "上百", "上千",
        "a tenner", "a fiver", "a hundred", "a grand", "a thousand", "one hundred", "one thousand",
        "twenty", "thirty", "fifty", "hundred", "thousand",
    ]

    /// 「用户点了一个阈值，但它不是阿拉伯数字」⇒ `amountBounds` 读不出来 ⇒ 该拒。
    ///
    /// ⭐ 判据形状与 `followedByAmount` 逐字同构（同一条「一个没有数字的金额区间不是金额区间」），
    /// 只是把「紧跟一个数」换成「紧跟一个写出来的数」。⛔ 不许退化成「整句里有 `hundred` 就算」：
    /// 「how much did I spend at Poundland」里那个 `pound` 不是阈值。
    /// 失败方向：这里多判一次 = 一次**明确的拒绝**（话术会说「阈值请写成数字」），
    /// 比今天的「把『over a hundred』整条忽略、答一个没过滤的总额」诚实。
    static func mentionsUnreadableThreshold(_ text: String) -> Bool {
        var heads: [String] = amountLowerExclusiveMarkers + amountLowerInclusiveMarkers
        heads += amountUpperExclusiveMarkers + amountUpperInclusiveMarkers
        heads += amountBetweenHeads
        for head in heads {
            let needle = AssistantRouterRules.normalize(head)
            guard !needle.isEmpty else { continue }
            var cursor = text.startIndex
            while let found = text.range(of: needle, range: cursor..<text.endIndex) {
                let tail = text[found.upperBound...]
                if spelledAmountWords.contains(where: {
                    tail.hasPrefix(AssistantRouterRules.normalize($0))
                }) { return true }
                cursor = text.index(after: found.lowerBound)
                if cursor >= text.endIndex { break }
            }
        }
        return false
    }

    /// **绝对日期 / 数字天窗的形状**（⛔ 不是词表 —— 判在**原文**上，拉丁词走词边界）。
    ///
    /// ⚠️⚠️ 为什么不进 `refusalMarkers`：那张表按**归一化子串**认，而归一化把空白删光了 ——
    /// 裸序数 `30th` 会在「£30 this month」里命中（原型实测的那个回归，碑在那张表上）。
    /// 拉丁侧一律走 `LedgerSentenceRules.occursAsWord`（全仓唯一一份词边界，红线 §2-4），
    /// 数字侧走形状正则。
    ///
    /// 收的四族（每一族都对着一个实跑失败）：
    ///  · **绝对日期**：`3 月 5 日` / `3月` / `2025 年` / `March 5th` / `5th of March` / `on 5 March` / `5/3`；
    ///  · **绝对季度**：`第三季度` / `3 季度` / `Q3`（⛔ 「上一季度」不算 —— 那一档引擎有，
    ///    所以中文只认带「第」的或阿拉伯数字的，⛔ 不认裸的「一季度」，否则「上**一季度**」当场误伤）；
    ///  · **数字天窗**：`最近 30 天` / `last 14 days`（滚动窗不是自然日/自然周，映射过去就是静默答了另一段时间）；
    ///  · **五月与三字母缩写只在贴着日号时才算**：`may` ⊂ `maybe`、`mar` ⊂ `supermarket`、
    ///    `sep` ⊂ `separate` —— 它们**单独**出现时不许判成月份（红线 §2-4）。
    ///
    /// ⭐ `since January`（= 年初到现在）**刻意放行**：它在任何一个月问出来都等于「今年以来」，
    /// 引擎有这一档（`.thisYear`），拒掉它是一次域内误拒（§2-8）。所以先把 `since <月>` 剪掉再判。
    static let latinMonthWords: [String] = [
        "january", "february", "march", "april", "june", "july",
        "august", "september", "october", "november", "december",
    ]

    /// 只在贴着日号时才算月份的那一族（见上面碑的第四条）。
    static let ambiguousMonthWords: [String] = [
        "may", "jan", "feb", "mar", "apr", "jun", "jul", "aug", "sep", "sept", "oct", "nov", "dec",
    ]

    /// `AssistantDeltaSchema.monthNames` 里与常用词 / 人名同形的四语月名（Mars 巧克力 / 行星、Marco、Julio、Abril）。
    /// `unsupportedDateShape` 只在月份介词（en / em / de / in）后面认它们（v30，2026-10-31）。
    static let foreignMonthHomographs: [String] = ["mars", "marco", "julio", "abril"]

    /// 这句话点了一段**词表表达不了**的时段吗 —— `.unsupportedPeriod` 那一族的词（滚动天窗 / 再往前一步 /
    /// 「那天」）∪ 日期形状（`unsupportedDateShape`）。全 App 唯一一份「点了名、而我们读不出那一段」的判据，
    /// 两个读者：查这边的 `refusal(for:)`（这一族排在其余各族之后）与改动词批量删除档（B095 ②，
    /// `LedgerEditRules.resolve` 设 `hasUnreadablePeriod`）。⛔ 别在改动词那边另抄一份词表。
    ///
    /// ⭐ B069 cc-07（2026-10-13）：**两路都另读一份繁 → 简折叠串**（`periodLookupText` / `hantFolded`，与三支
    ///   时段判据同一份口径）。病例：繁体诱饵「上上週花了多少」此前不拒（表里只有简体「上上周」），走到 `resolve`
    ///   的诱饵闸落默认本期 —— 答了这一期的合计（卡上印着时段）。折叠之后与简体同句同一个落点：说得出理由的拒绝。
    ///   ⚠️ 只给时段这一族加这一路、而且是**析取**（原文命中照旧算）：ICU 折叠在简体上不是恒等（「份子」→「分子」），
    ///   别的族换成折叠串可能丢掉原文命中；这一族的每条标记是折叠的不动点
    ///   （`AiAuditQueryTests.unsupportedPeriodMarkersAreFixedPointsOfTheFold` 钉着）⇒ 只会多认繁体写法。
    static func mentionsUnsupportedPeriod(_ utterance: String) -> Bool {
        let text = AssistantRouterRules.normalize(utterance)
        let periodText = periodLookupText(utterance)
        for entry in refusalMarkers where entry.refusal == .unsupportedPeriod {
            for marker in entry.markers {
                let needle = AssistantRouterRules.normalize(marker)
                if text.contains(needle) || periodText.contains(needle) { return true }
            }
        }
        return unsupportedDateShape(utterance) || unsupportedDateShape(hantFolded(utterance))
            || spelledRelativePeriodShape(utterance) || spelledRelativePeriodShape(hantFolded(utterance))
    }

    /// ⭐⭐ **AW3-F06（2026-10-31，协调者裁定：自己一句话，⛔ 不映射）**：这一问点了的「读不出的时段」**只是**一个绝对日期 / 月份 /
    /// 年份 / 季度（`absoluteDateShape`：「2026年8月」「3 月 5 日」「2025 年」「in March」「Q3」「the 21st」「5/3」），
    /// 句里**没有**滚动天窗 / 再往前一步 / 写成字的相对说法（`.unsupportedPeriod` 那一族的词、`numericDayWindowShape`、
    /// `spelledRelativePeriodShape`）。读者：查询拒绝那一句话术（`SmartSettingsView.unsupportedPeriodText`）。
    /// ⚠️ 拒绝本身一个字不变（`refusal(for:)` 照旧落 `.unsupportedPeriod`，语料 / 评测台的期望不动）—— 变的只是**说哪一句**：
    ///   病例（part 3a W5-7 set-up）「2026年8月花了多少」被答成「不支持「最近 7 天」这类按天滚动的时段，请按整天、整周、整月…问」——
    ///   用户刚刚按整月问的。把「2026年8月」映射到某一档月份是 1.0 在案的已知限制（⛔ 本批不做）。
    /// ⚠️ 两族都沾的句子（「3 月和最近 7 天」）落滚动天窗那一句（判多 = 照旧那句话）。
    static func unsupportedPeriodIsAbsoluteDate(_ utterance: String) -> Bool {
        let folded = hantFolded(utterance)
        guard absoluteDateShape(utterance) || absoluteDateShape(folded) else { return false }
        // 「3 月 5 日那天」里的「那天」指的就是前面那个日子 —— 那一截归绝对日期（⛔ 不是「说不出边界的那天」）。
        let rest = dateAnchoredThatDayStripped(utterance)
        let restFolded = hantFolded(rest)
        if numericDayWindowShape(rest) || numericDayWindowShape(restFolded) { return false }
        // ⚠️ 「写成字的相对说法」那张表里有一支是「介词 + 月份名」（「in August」「en agosto」「im Mai」，四语表
        //   `qUnsupportedPeriodCountShapes` 的碑）—— 那一支本身就是绝对月份，⛔ 不算相对说法；别的命中才算。
        if (spelledRelativePeriodHits(rest) + spelledRelativePeriodHits(restFolded)).contains(where: { !absoluteDateShape($0) }) {
            return false
        }
        let text = AssistantRouterRules.normalize(rest)
        let periodText = periodLookupText(rest)
        for entry in refusalMarkers where entry.refusal == .unsupportedPeriod {
            for marker in entry.markers {
                let needle = AssistantRouterRules.normalize(marker)
                if text.contains(needle) || periodText.contains(needle) { return false }
            }
        }
        return true
    }

    /// 「N 日 / N 号」后面紧跟的「那天 / 那一天」剪掉（碑在 `unsupportedPeriodIsAbsoluteDate`）。
    static func dateAnchoredThatDayStripped(_ utterance: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"([0-9一二三四五六七八九十]{1,3}\s*[日号])\s*(?:那一天|那天)"#) else {
            return utterance
        }
        let ns = utterance as NSString
        return regex.stringByReplacingMatches(in: utterance, range: NSRange(location: 0, length: ns.length),
                                              withTemplate: "$1")
    }

    /// ⭐⭐ **B097 ②（审查修补，2026-10-19 assistant-1）：写成字的数 / 相对说法的时段**（六语；四语半边 `AssistantLexiconL10n.qUnsupportedPeriodCountShapes` / `qUnsupportedPeriodPartShapes`）。
    ///
    /// 病例（审查 harness 直接调 `mentionsUnsupportedPeriod` 与 `LedgerEditRules.resolve`，raw 给 merchant=Uber）：「move my Uber rides from
    /// three weeks ago to Transport」「… from the past ten days …」「recategorise the Uber ones from the first half of the month as Transport」
    /// 判 false ⇒ edit `per=thisPeriod shop=Uber` 一张**范围错了**的批量写卡；中文「前两周 / 三周前 / 过去十天 / 国庆那几天 / 月初」同样漏
    /// （上面那张表与 `unsupportedDateShape` 只收阿拉伯数字的天窗和几个固定说法）。查询那边共用这张表 ⇒「three weeks ago」类问句同样答本期。
    /// ⇒ 按**形状**收（⛔ 不逐句补词）：N（阿拉伯数字或写成字的数）+ 天 / 周 / 月 / 年 + 前 / ago；过去 / 最近 / 前 / past / last + N + 天 / 周；
    ///    上半 / 下半 / 月初 / 月底 / 上旬 · the first half of / beginning of / end of the month；节日（国庆 / 春节 / 中秋 …）与「那几天 / 那段时间」。
    /// ⚠️ 每一处命中都再过一道「这一截是不是词表读得出的时段」（`periodPrior` 对着命中的那一截）：「two months ago」「last three months」
    ///    「past 12 months」「过去三个月」「上一周」是 `monthBeforeLast` / `last3Months` / `last12Months` / `lastWeek`，⛔ 不许拒。
    /// ⚠️ 失败方向：判多 = 一次说得出理由的拒绝（查：「这段时间我查不了」；改：`unsupportedPeriod`）；判漏 = 第二稿的落点（默认本期）。
    static let spelledCountWordsEN = "one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen|twenty|thirty|a few|few|several|a couple of|couple of"
    /// 「N 天 / 周 / 月以前」「最近 N 天」这一族：每一处命中再过一道「这一截是不是词表读得出的时段」（碑见上）。
    /// ⭐ 审查修补第二遍（同日，重跑带模型那条链之前自查出来的）：**中文的「月」这个单位整族漏了** ——「两个月前」「3 个月前」「一个月前」
    ///    「几个月前」「半年前」「前一个月」「最近两个月」「前三个月」判 false ⇒ 查询静默答本期、导航先验（`AssistantDeltaSchema.navigationPeriodPrior`）
    ///    把模型给的期次摘掉（「给我看两个月前的分析」）；英文与四语的**单数**（「one month ago」「il y a un mois」「vor einem Monat」
    ///    「hace un mes」「há um mês」）与「jump back two months」同样漏。⇒ 中文单位补「月 / 季度」（「个」可有可无）、「半年前 / 半个月前」的「半」；
    ///    「这」开头的只认 ≥ 2 的数（「这一个月」「这一年」说的是这个月 / 今年 ——⛔ 不拒）；英文数词补 a / an / half a 与单数单位、补
    ///    「(go / jump …) back + N + 单位」；四语补「一」与单数单位、补「N + 单位 + en arrière / zurück / atrás」（`AssistantLexiconL10n.qUnsupportedPeriodCountShapes`）。
    ///    每一处命中照旧过「读得出吗」：「两个月前」`periodPrior` 读不出 ⇒ 拒；「two months ago」「过去三个月」「这三个月」「上一个月」「近一年」读得出 ⇒ ⛔ 不拒。
    static let spelledRelativePeriodPatterns: [String] = {
        let num = #"(?:\d{1,3}|"# + spelledCountWordsEN + #")"#
        let numOrA = #"(?:\d{1,3}|"# + spelledCountWordsEN + #"|half an|half a|an|a)"#
        let cjkNum = #"(?:[0-9]{1,3}|[一二两三四五六七八九十几]{1,3})"#
        let cjkUnit = #"(?:个\s*)?(?:天|日|周|星期|礼拜|月|年|季度)"#
        return [
            #"\b"# + numOrA + #"\s+(?:days?|weeks?|months?|years?|nights?|fortnights?)\s+(?:ago|back|before|earlier)\b"#,
            #"\b(?:past|last|previous|recent|first|final)\s+"# + num + #"\s+(?:days|weeks|months)\b"#,
            // 「jump back two months」—— 只认挪动类动词后面的 back（⛔ 裸 back：「I paid it back two weeks later」是还钱）。
            #"\b(?:go|goes|going|went|jump|jumps|jumping|skip|scroll|step|look|flip|take me|bring me)\s+back\s+"# + numOrA + #"\s+(?:days?|weeks?|months?|years?)\b"#,
            // 「半年前」= 六个月前那个时间点（读不出）；⚠️ 「近半年 / 最近半年 / 这半年」是一段六个月的窗口 —— 那是 B097「半年时段桶」子项的事
            //  （评测语料 `qz-trend-halfyear`「最近半年的消费趋势」写明 trend 不判时段），本单元⛔ 不碰 ⇒ 「半」只进「…前」这一条。
            #"(?:"# + cjkNum + #"|半)\s*"# + cjkUnit + #"\s*(?:前|之前|以前)"#,
            #"(?:过去|最近|近|前|头|上|最后)\s*"# + cjkNum + #"\s*"# + cjkUnit,
            #"这\s*(?!一)"# + cjkNum + #"\s*"# + cjkUnit,
        ] + AssistantLexiconL10n.qUnsupportedPeriodCountShapes.map(\.pattern)
    }()
    /// 「月初 / 月底 / 上半月 / the end of last month / early this month」这一族：**一段时间里的一截** —— 那一截读不出，⛔ 不过「读得出吗」
    /// 那道检查（「the end of last month」里的「last month」读得出，可用户说的不是整个上个月）。节日与「那几天」同族。
    static let periodPartPatterns: [String] = [
        #"\b(?:first|second|last|latter|1st|2nd)\s+half\s+of\s+(?:the|this|last|that)?\s*(?:month|week|year)\b"#,
        #"\b(?:beginning|start|middle|end)\s+of\s+(?:the|this|last|that)\s+(?:month|week)\b"#,
        #"\b(?:early|mid|late)[\s-]+(?:this\s+|last\s+|the\s+)?month\b"#,
        // ⚠️ 「三个月中」（三个月当中）⛔ 不算月中；「从年初 / 年初到现在」是 thisYear（词表读得出）；「中秋 / 中午」⛔ 不算年中 / 月中。
        #"(?:月初|(?<!个)月中(?![午旬])|月底|月末|上旬|中旬|下旬|(?<!从)年初(?!到|至|以来|开始)|年中(?!秋)|年底|年末|前半个月|后半个月|上半个月|下半个月|上半年|下半年)"#,
        // ⚠️ 「五一 / 十一」只在不贴着数字与量词时算节日（「第十一笔」「十一点」「十一块」「二十一号」⛔ 不算）。
        #"(?:国庆|春节|过年|除夕|元宵|中秋|端午|元旦|清明|七夕|劳动节|圣诞|双十一|双11|(?<![0-9一二三四五六七八九十第])(?:五一|十一)(?![0-9一二三四五六七八九十月号日点块元个岁次笔张件分秒斤人天周年期]))(?:那几天|那天|期间|假期|长假|那周|那段时间|前后|的时候)?"#,
        #"那几天|那段时间|那阵子|那一阵"#,
        // ⭐ 第三轮审查修补（2026-10-20；审查零模型 `docs/validation/release-followup-2026-10-11/round2-2026-10-18/assistant-1/review-fix-r3/named.md` 的 `rv-per1` 组 与带模型 `m3`：这些说法判「读得出 / 没说时段」⇒ 改账落
        //   `per=thisPeriod` 的批量卡 ——「mark all the Uber rides from the Lisbon trip as shared」「move the Uber rides from the weekend before last
        //   to Transport」带模型起了一张**范围错了**的批量写卡）：**事件 / 那一回**当时段锚。它们没有一条读得出（⛔ 不过「读得出吗」）：
        //   ① 「X 那天 / 那周 / 那几周 / 期间」（生日那天 / 搬家那周 / 住院那几周 / 出差期间 / 旅游期间）、「周一以来」（⚠️ 「今年以来 / 本月以来 /
        //      这周以来 / 年初以来 / 有史以来」读得出 ⇒ ⛔ 不收：「以来」前一个字是年 / 月 / 周 / 天 / 初 / 史时不算）；② 说不出边界的近几天（这阵子 / 前阵子 /
        //      前些天 / 前几天 / 这几天 / 那天）；③ 节日补双十二 / 黑五 / 618；④ 「发工资 / 开学 / 放假 / 搬家 / 出差 / 回国 + 以后 / 之后 / 以前 / 之前」。
        #"[\u4e00-\u9fa5]{1,8}?(?:那天|那周|那几周|那几天|那两天|那个月|那一周|那一天|那会儿|期间)|(?<![年月周天初史])以来"#,
        #"这阵子|前阵子|前些天|前些日子|前几天|这几天|这些天|最近几天|头几天|(?<![今昨前明后每当])那天"#,
        #"双十二|双12|黑五|黑色星期五|(?<![0-9])618(?!\s*[0-9号房室楼栋路])"#,
        #"(?:发工资|发薪|开学|放假|搬家|出差|回国|结婚|旅游|旅行)(?:以后|之后|以前|之前)"#,
        // 英文：事件名词当时段（from / during / since … + my / the + 事件）、命名的日子、说不出边界的近几天、星期几起止。
        //   ⚠️ 命名的日子前面⛔ 不收 on（「how much did I spend on Christmas presents」是在说一类东西）；⛔ 不收裸 holiday（Holiday Inn）。
        #"\b(?:from|during|over|around|since|before|after)\s+(?:my|the|our|his|her|their)\s+(?:[a-z'-]+\s+){0,2}(?:trip|holidays|vacation|birthday|wedding|honeymoon|move|half-term|half term|getaway|staycation|festival|conference)\b|\bon\s+(?:my|our|his|her|their)\s+(?:birthday|wedding day|anniversary)\b"#,
        #"\b(?:from|during|over|around|since|before|after|at|in)\s+(?:the\s+)?(?:black friday|cyber monday|boxing day|christmas|xmas|easter|new year's|new years|halloween|bank holiday|half-term|half term|the holidays)\b"#,
        #"\bthe other day\b|\b(?:the\s+)?weekend before last\b|\b(?:from|since|over)\s+recently\b"#,
        #"\bsince\s+(?:last\s+)?(?:monday|tuesday|wednesday|thursday|friday|saturday|sunday)\b|\b(?:monday|tuesday|wednesday|thursday|friday|saturday|sunday)\s+(?:to|till|until|through|-)\s+(?:monday|tuesday|wednesday|thursday|friday|saturday|sunday)\b"#,
    ] + AssistantLexiconL10n.qUnsupportedPeriodPartShapes.map(\.pattern)
    static let spelledRelativePeriodRegexes: [NSRegularExpression] = spelledRelativePeriodPatterns.compactMap {
        try? NSRegularExpression(pattern: $0, options: [.caseInsensitive])
    }
    static let periodPartRegexes: [NSRegularExpression] = periodPartPatterns.compactMap {
        try? NSRegularExpression(pattern: $0, options: [.caseInsensitive])
    }

    /// 这句话里有没有一段「写成字的数 / 相对说法 / 一段时间里的一截」的时段、而那一截不是词表读得出的时段（碑见上）。
    static func spelledRelativePeriodShape(_ utterance: String) -> Bool {
        !spelledRelativePeriodHits(utterance).isEmpty
    }

    /// 同 `spelledRelativePeriodShape`，带上每一处命中的那一截（⭐ AW3-F06 拆出来的，判据逐条同一份：
    /// 「一段时间里的一截」那几条命中即算；「N 天以前 / 最近 N 天 / 介词 + 月份名」那几条再过「词表读不出」）。
    static func spelledRelativePeriodHits(_ utterance: String) -> [String] {
        let text = LedgerSentenceRules.spacedNormalize(utterance)
        let range = NSRange(text.startIndex..., in: text)
        var out: [String] = []
        for regex in periodPartRegexes {
            for m in regex.matches(in: text, range: range) {
                if let r = Range(m.range, in: text) { out.append(String(text[r])) }
            }
        }
        for regex in spelledRelativePeriodRegexes {
            for m in regex.matches(in: text, range: range) {
                guard let r = Range(m.range, in: text) else { continue }
                if periodPrior(String(text[r])) == nil { out.append(String(text[r])) }
            }
        }
        return out
    }

    static func unsupportedDateShape(_ utterance: String) -> Bool {
        // ⭐ AW3-F06（2026-10-31）：拆成两半（绝对日期 / 数字天窗），并集与拆之前逐条同一份判据 —— 拆开只为让
        //   `unsupportedPeriodIsAbsoluteDate` 分得清「点了一个具体的年 / 月 / 日」与「最近 N 天」（两句拒绝话术不同）。
        absoluteDateShape(utterance) || numericDayWindowShape(utterance)
    }

    /// 剪掉 `since <月名>`（唯一一族「说了月名却不是绝对日期」的写法，碑在 `unsupportedDateShape` 上面那段）。
    static func sinceMonthStripped(_ utterance: String) -> String {
        var text = utterance
        for month in latinMonthWords + ambiguousMonthWords {
            for prefix in ["since ", "since the start of "] {
                text = text.replacingOccurrences(of: prefix + month, with: " ",
                                                 options: [.caseInsensitive])
            }
        }
        return text
    }

    /// 数字天窗那一半（「最近 30 天」「7 天」「last 14 days」）—— 滚动窗不是自然日 / 自然周。
    static func numericDayWindowShape(_ utterance: String) -> Bool {
        let text = sinceMonthStripped(utterance)
        let patterns = [
            // 数字天窗：「最近 30 天」「7 天」。
            "[0-9]{1,3}\\s*天",
            // 数字天窗（英文）：`last 14 days`。
            "(?i)\\b[0-9]{1,3}\\s*days\\b",
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let range = NSRange(text.startIndex..., in: text)
            if regex.firstMatch(in: text, range: range) != nil { return true }
        }
        return false
    }

    /// 绝对日期那一半：具体的某年 / 某月 / 某天 / 某个季度（`3 月 5 日` / `2025 年` / `March` / `Q3` / `the 21st` / `5/3` …）。
    static func absoluteDateShape(_ utterance: String) -> Bool {
        if !LedgerSentenceRules.absoluteDateRanges(in: utterance).isEmpty { return true }
        // ⭐ 先剪掉 `since <月名>`（唯一一族「说了月名却不是绝对日期」的写法）。
        let text = sinceMonthStripped(utterance)
        // ① 拉丁月名（整词）—— 歧义的那一族不在这里。
        // ⚠️ v30（2026-10-31）：四语月名里与常用词 / 人名同形的几个（`foreignMonthHomographs`）照歧义那一族的口径 ——
        //   只在月份介词后面才算（贴着日号的写法上面 `absoluteDateRanges` 已经接住）。整词照收时
        //   「how much on my mars bar habit」「how much did I lend Marco this month」被拒成 unsupportedPeriod。
        if (latinMonthWords + AssistantDeltaSchema.monthNames.filter { !foreignMonthHomographs.contains($0) })
            .contains(where: { LedgerSentenceRules.occursAsWord($0, in: text) }) {
            return true
        }
        let homographs = foreignMonthHomographs.joined(separator: "|")
        if AssistantRouterRules.icuHit(#"\b(?:en|em|de|in)\s+(?:"# + homographs + #")\b"#, LedgerSentenceRules.spacedNormalize(text)) {
            return true
        }
        // ② 形状。⚠️ 每一条都要么带汉字锚（月/日/号/年/天/季度），要么带词边界 `\b`。
        let patterns = [
            // 「3 月 5 日」「3月5号」「3 月」「3月份」——「3 个月」里那个「个」隔开了，天然不命中。
            "[0-9]{1,2}\\s*月",
            // ⭐ B097 ②（2026-10-19，反例面「把三月所有餐饮改成娱乐」：改动词与查两路都漏）：中文数词写的月份（「三月」「十二月份」）。
            //   ⚠️ 「月」后面接着别的词时不算（月饼 / 坐月子 / 月光 / 月亮 / 月球 / 月票 / 月卡 / 月租 / 月供 / 月薪 / 月费 / 月嫂 / 月度 / 月均）；
            //   「一个月 / 两个月」中间隔着「个」，天然不命中；「上个月」同理。
            "(?<![一二三四五六七八九十两])(?:[一二三四五六七八九十]|十[一二])\\s*月(?![饼子光亮球票卡租供薪费嫂度均])",
            // 「2025 年」（四位数才算，⛔ 三位以内是「近 1 年」那种相对说法）。
            "[0-9]{4}\\s*年",
            // （数字天窗「最近 30 天」那一条在 `numericDayWindowShape`。）
            // 绝对季度：中文只认带「第」的或阿拉伯数字（碑见上）；英文认 `Q1`…`Q4`。
            "第\\s*[一二三四1-4]\\s*季度",
            "[1-4]\\s*季度",
            "(?i)\\bq[1-4]\\b",
            // 英文序数日：`5th` / `21st`（⚠️ 必须紧贴数字 —— 「£30 this」中间隔着空格，不命中）。
            "(?i)\\b[0-9]{1,2}(st|nd|rd|th)\\b",
            // `5/3` / `5/3/2026`。
            "\\b[0-9]{1,2}/[0-9]{1,2}(/[0-9]{2,4})?\\b",
            // （数字天窗（英文）`last 14 days` 那一条在 `numericDayWindowShape`。）
            // 歧义月名只在贴着日号时才算：`may 5` / `5 may` / `Sept 12th`。
            "(?i)\\b(\(ambiguousMonthWords.joined(separator: "|")))\\.?\\s+[0-9]{1,2}\\b",
            "(?i)\\b[0-9]{1,2}(st|nd|rd|th)?\\s+(\(ambiguousMonthWords.joined(separator: "|")))\\b",
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let range = NSRange(text.startIndex..., in: text)
            if regex.firstMatch(in: text, range: range) != nil { return true }
        }
        return false
    }

    /// 这一问有没有踩到引擎的边界（**措辞档**，零模型调用，跑在模型前面）。
    static let unavailableDimensionMarkers: [(refusal: LedgerQueryRefusal, phrases: [String])] = [
        (.taxDimension, ["报税", "税务标记", "抵税", "税务相关", "tax-deductible", "tax deductible",
                         "tax-relevant", "tax relevant", "for tax", "tax purposes", "tax return", "for my taxes",
                         "déductible fiscalement", "déductibles fiscalement", "déductibles des impôts",
                         "steuerlich absetzbar", "steuerlich absetzbare", "steuerlich absetzbaren",
                         "steuerlich absetzbarer", "steuerlich absetzbares", "steuerrelevant", "Steuererklärung",
                         "deducible de impuestos", "deducibles de impuestos", "dedutível fiscalmente",
                         "dedutíveis fiscalmente", "para efeitos fiscais"]),
        (.fixedCosts, ["固定支出", "固定开支", "fixed costs", "fixed expenses", "fixed spending",
                      "dépenses fixes", "frais fixes", "Fixkosten", "feste Ausgaben", "festen Ausgaben",
                      "gastos fijos", "despesas fixas", "gastos fixos"])
    ]

    static func unavailableDimension(_ utterance: String) -> LedgerQueryRefusal? {
        unavailableDimensionMarkers.first { entry in
            entry.phrases.contains { LedgerSentenceRules.occursAsWord($0, in: utterance) }
        }?.refusal
    }

    /// 不让「固定支出多少钱」被配置词组带去新建周期账；普通陈述仍照原路由。
    static func unavailableDimensionQuestion(_ utterance: String) -> LedgerQueryRefusal? {
        let questionPhrases = ["多少", "几笔", "几项", "how much", "how many", "what are", "what is",
                               "combien", "wie viel", "wie hoch",
                               "cuánto", "cuanto", "cuántos", "cuantos", "quanto", "quantos"]
        let asks = questionPhrases.contains { LedgerSentenceRules.occursAsWord($0, in: utterance) }
        let aggregateWithoutAmount = !AssistantRouterRules.hasAmountShape(utterance)
            && ["total", "sum", "gesamt"].contains { LedgerSentenceRules.occursAsWord($0, in: utterance) }
        guard asks || aggregateWithoutAmount else {
            return nil
        }
        return unavailableDimension(utterance)
    }

    static func refusal(for utterance: String) -> LedgerQueryRefusal? {
        let clauses = LedgerSentenceRules.clauses(in: utterance)
        if clauses.count > 1, clauses.contains(where: { clause in
            if LedgerEditRules.actionPrior(clause) != nil { return true }
            guard let prior = AssistantRouterRules.prior(clause) else { return false }
            return prior.verb == .configure || (prior.verb == .log && !prior.marker.hasPrefix("<"))
        }) { return .mixedActions }
        if let refusal = unavailableDimension(utterance) { return refusal }
        let text = AssistantRouterRules.normalize(utterance)
        // ⭐ W3：阈值读得出来就不是「做不到」了 —— 整族 `.amountFilter` 让位给执行。
        //   ⚠️ 判在循环外算一次：这个判据与具体命中哪个标记无关（每条标记的答案都一样），
        //   放进循环里逐条重算只会让下一个读者以为它是逐标记的。
        let hasParsedBounds = !amountBounds(utterance).isEmpty
        // ⚠️ `.unsupportedPeriod` 是这张表的**最后一族**，它连同日期形状一起挪进 `mentionsUnsupportedPeriod`
        //   （B069 cc-07 / B095 ②，2026-10-13）—— 位置仍在其余各族之后、阈值闸之前，先后次序逐条照旧。
        for entry in refusalMarkers where entry.refusal != .unsupportedPeriod {
            if entry.refusal == .amountFilter, hasParsedBounds { continue }
            for marker in entry.markers {
                let needle = AssistantRouterRules.normalize(marker)
                guard text.contains(needle) else { continue }
                // 比较词那一族：没有紧跟的数字就不是金额区间（见上面那段碑）。
                if amountComparators.contains(marker), !followedByAmount(text, needle) { continue }
                return entry.refusal
            }
        }
        // ⭐ 2026-09-06：两族**形状**判据排在词表之后（词表先命中的赢，⛔ 别插到前面 ——
        //   「上个月比上上个月」那种句子要先落到它自己的那一档）。
        if mentionsUnsupportedPeriod(utterance) { return .unsupportedPeriod }
        if !hasParsedBounds, mentionsUnreadableThreshold(text) { return .amountFilter }
        return nil
    }

    // MARK: 4.1b 金额区间（W3 —— ⭐ 全部代码侧，模型一个字都不给）

    /// 一次问句里读出来的金额区间。
    struct AmountBounds: Equatable, Sendable {
        var above: LedgerAmountBound?
        var below: LedgerAmountBound?
        var isEmpty: Bool { above == nil && below == nil }
    }

    /// **前置式**比较词（数字在词的后面）。⚠️ 四张表**按标记长度倒序统一扫**，
    /// ⛔ 别指望表内顺序 —— 「不超过 100」里夹着「超过 100」，判反一个方向
    /// 就是把「≤100」执行成「>100」（同一句话，完全相反的两批账）。
    ///
    /// ⭐⭐ **英文的 `over` / `above` / `under` / `below` 收在这里、⛔ 仍然不进
    /// `refusalMarkers`**（那张表的碑写着「`over the last 3 months` 是一句完全正常的
    /// 时间状语」）。两张表的判据强弱不同才是关键：这里每一条都要过
    /// 「**紧跟着一个数**」的闸（`readForward`），而 `over the last 3 months` 的 `over`
    /// 后面跟的是 `t` —— 于是它在这里天然读不出阈值，一个字的误伤都没有。
    /// ⇒ 收进来是**净增能力**（「over 50」从此答得出），⛔ 别把它们回填进拒绝表。
    static let amountLowerExclusiveMarkers: [String] = AssistantLexiconL10n.merge(base: [
        "超过", "大于", "多于", "高于", "超出", "贵过",
        "more than", "greater than", "larger than", "bigger than", "over", "above",
    ], AssistantLexiconL10n.qAmountLowerExclusive)

    static let amountLowerInclusiveMarkers: [String] = AssistantLexiconL10n.merge(base: [
        "至少", "不少于", "不低于", "最少",
        "at least", "no less than", "minimum of", ">=", "≥",
    ], AssistantLexiconL10n.qAmountLowerInclusive)

    static let amountUpperExclusiveMarkers: [String] = AssistantLexiconL10n.merge(base: [
        "少于", "小于", "低于", "不到", "便宜过",
        "less than", "cheaper than", "fewer than", "under", "below",
    ], AssistantLexiconL10n.qAmountUpperExclusive)

    static let amountUpperInclusiveMarkers: [String] = AssistantLexiconL10n.merge(base: [
        "至多", "不超过", "不多于", "不高于", "最多",
        "at most", "no more than", "up to", "<=", "≤",
    ], AssistantLexiconL10n.qAmountUpperInclusive)

    /// **后置式**（数字在词的前面）。⭐ 中文特有：「100 以上的」「50 块以下的」。
    /// ⚠️ 端点按中文惯例**含**：「100 元以上」在中文里包含正好 100 的那一笔
    ///（与「超过 100」刻意不同 —— 那两句话在中文里就是两个意思）。
    static let amountSuffixLowerMarkers: [String] = ["以上", "往上", "起跳"]
    static let amountSuffixUpperMarkers: [String] = ["以下", "以内", "往下"]

    /// **区间式**：「50 到 100 之间」/「between 20 and 50」。两端一律**含**
    ///（一个人说出来的区间包含它自己的两个端点）。
    /// ⭐ 中英两种形状**都要收**（本仓「中英不对称」翻过七次车）：英文的标记在**前**
    /// （`between …`），中文的在**后**（「… 之间」）——两条各一段扫描，⛔ 别只做一半。
    static let amountBetweenHeads: [String] = AssistantLexiconL10n.merge(base: [
        "between", "从",
    ], AssistantLexiconL10n.qAmountBetween)
    static let amountBetweenTails: [String] = ["之间", "之内", "中间"]
    static let amountBetweenJoiners: [String] = ["到", "至", "~", "～", "-", "–", "—", "and", "und", "et"]

    /// ⭐⭐ **一句话 → 金额区间**（纯函数、确定性、零模型）。
    ///
    /// ⚠️⚠️ **这一层跑在「小写但 `\u{200b}`**保留空白**」的原文上，⛔ 不走
    /// `AssistantRouterRules.normalize`** —— 这是本轮实测红出来的（第一版就用了 normalize）：
    /// 那个函数把空白删光，于是 `show me entries more than 50` 里的 `more than`
    /// 前面紧挨着 `entries` 的 `s`，**词边界判据当场失效**（要么整族读不出阈值、
    /// 要么把 `recover 50` 读成「超过 50」）。空白本身就是最好的词边界，⛔ 别删掉它。
    ///
    /// 判定顺序（⛔ 别在调用点重排）：
    ///  ① **区间式先扫**（「50 到 100 之间」两个数一次读完）：反过来的话
    ///     「between 20 and 50」里的 `20` 会先被别的规则吃掉半边；
    ///  ② **前置式按标记长度倒序**（「不超过」赢「超过」，见上面那段碑），
    ///     每命中一次就把 `[标记, 数字]` 整段标记为已消费；
    ///  ③ **后置式**在剩下的文本里扫（「100 以上」）。
    ///
    /// 同一侧只取**第一个**读到的边界（「超过 100 超过 200」是一句病句，
    /// 取第一个至少是可预期的；⛔ 别取交集/并集 —— 那是在替用户猜）。
    static func amountBounds(_ utterance: String) -> AmountBounds {
        let text = Array(utterance.lowercased())
        guard !text.isEmpty else { return AmountBounds() }
        var consumed = [Bool](repeating: false, count: text.count)
        var out = AmountBounds()

        // ① 区间式 · 标记在前（`between 20 and 50` / `entre 20 et 50`）
        for head in amountBetweenHeads.map({ $0.lowercased() }) where !head.isEmpty {
            guard out.isEmpty, let at = index(of: head, in: text, consumed: consumed) else { continue }
            guard let low = readForward(text, from: at + head.count) else { continue }
            guard let joiner = joinerLength(text, at: low.end),
                  let high = readForward(text, from: low.end + joiner) else { continue }
            out.above = LedgerAmountBound(low.value, inclusive: true)
            out.below = LedgerAmountBound(high.value, inclusive: true)
            mark(&consumed, at..<high.end)
            break
        }
        // ① 区间式 · 标记在后（「50 到 100 之间」）
        for tail in amountBetweenTails.map({ $0.lowercased() }) where !tail.isEmpty {
            guard out.isEmpty, let at = index(of: tail, in: text, consumed: consumed) else { continue }
            guard let high = readBackward(text, before: at),
                  let joiner = joinerLengthBackward(text, before: high.start),
                  let low = readBackward(text, before: high.start - joiner) else { continue }
            out.above = LedgerAmountBound(low.value, inclusive: true)
            out.below = LedgerAmountBound(high.value, inclusive: true)
            mark(&consumed, low.start..<(at + tail.count))
            break
        }

        // ② 前置式（长标记先扫）
        var prefixed: [(marker: String, lower: Bool, inclusive: Bool)] = []
        for m in amountLowerExclusiveMarkers { prefixed.append((m, true, false)) }
        for m in amountLowerInclusiveMarkers { prefixed.append((m, true, true)) }
        for m in amountUpperExclusiveMarkers { prefixed.append((m, false, false)) }
        for m in amountUpperInclusiveMarkers { prefixed.append((m, false, true)) }
        let lowered: [(marker: String, lower: Bool, inclusive: Bool)] = prefixed
            .map { ($0.marker.lowercased(), $0.lower, $0.inclusive) }
            .filter { !$0.0.isEmpty }
            .sorted { $0.0.count > $1.0.count }
        for entry in lowered {
            if entry.lower ? (out.above != nil) : (out.below != nil) { continue }
            var from = 0
            while let at = index(of: entry.marker, in: text, consumed: consumed, from: from) {
                from = at + 1
                guard let hit = readForward(text, from: at + entry.marker.count) else { continue }
                let bound = LedgerAmountBound(hit.value, inclusive: entry.inclusive)
                if entry.lower { out.above = bound } else { out.below = bound }
                mark(&consumed, at..<hit.end)
                break
            }
        }

        // ③ 后置式
        for (markers, lower) in [(amountSuffixLowerMarkers, true), (amountSuffixUpperMarkers, false)] {
            if lower ? (out.above != nil) : (out.below != nil) { continue }
            for marker in markers.map({ $0.lowercased() }) where !marker.isEmpty {
                guard let at = index(of: marker, in: text, consumed: consumed),
                      let hit = readBackward(text, before: at) else { continue }
                // 中文惯例：「以上 / 以下」含端点（碑见 `amountSuffixLowerMarkers`）。
                let bound = LedgerAmountBound(hit.value, inclusive: true)
                if lower { out.above = bound } else { out.below = bound }
                mark(&consumed, hit.start..<(at + marker.count))
                break
            }
        }

        // 区间读反了（「小于 100 大于 500」这种病句）：⛔ 别自作主张换个方向，
        // 整条丢掉 —— 落点是一次明确的 `.amountFilter` 拒绝，而不是一批错的账。
        if let a = out.above, let b = out.below, a.value > b.value { return AmountBounds() }
        return out
    }

    /// 规范串（`">100"` / `">=20,<=50"` / `"<50"`）。⛔ 全 App 只许有这一份写法。
    static func amountTag(above: LedgerAmountBound?, below: LedgerAmountBound?) -> String? {
        var parts: [String] = []
        if let above { parts.append((above.isInclusive ? ">=" : ">") + amountText(above.value)) }
        if let below { parts.append((below.isInclusive ? "<=" : "<") + amountText(below.value)) }
        return parts.isEmpty ? nil : parts.joined(separator: ",")
    }

    /// 阈值的**技术写法**（规范串与日志用；⚠️ 上屏的金额一律走 `MoneyFormatter`，
    /// ⛔ 别拿这个函数去印卡片上的钱）。
    static func amountText(_ value: Double) -> String {
        guard value.isFinite else { return "0" }
        if value == value.rounded(), abs(value) < 1e15 { return String(Int(value)) }
        return String(value)
    }

    /// ⭐⭐ **「这个标记后面**紧跟着**的那个数」——全 App 唯一一份**
    /// （2026-09-02 波 4 · B4-03/B4-04/B4-05 抬出来的，⛔ 别在调用点另写一个数字扫描器）。
    ///
    /// ## 为什么它长在这个文件里
    /// 「紧跟着一个数」这条闸的全部实现（跳空白 / 跳至多一个钱的记号 / 量词与时间单位
    /// 不算钱 / `4,50` 这种德法写法怎么读）都在下面 `readForward` 那一段上，而它是
    /// **private**。单笔那一层（`EntryEditRules` 的更正头、实收额、保修年限）要的
    /// 恰恰是同一件事 —— 再写一个就是「两份判据各自漂移」的第一步，而漂的表现是
    /// 「查动词认得出 3 个月不是钱、改一笔账把它读成金额 3」。
    ///
    /// ## 判据与安全边界（逐字继承 `amountBounds` 那一族）
    ///  · **标记与数字之间只许有空白与至多一个钱的记号** —— ⛔ 不许放宽成
    ///    「标记后面某处有个数」（`over the last 3 months` 会当场变成「超过 3」）；
    ///  · 数字后面跟着量词/时间单位（「3 个月」/「3 months」）⇒ **不是钱**，整条落空；
    ///  · 标记按**长度倒序**试（长的赢：「其实应该是」赢「应该是」），
    ///    命中第一个读得出数的标记就返回 —— ⛔ 不取交集、不取最大值（那是替用户猜）。
    ///  · 拉丁标记按**词边界**起手（`index(of:)` 里那道 `needsWordStart`）。
    ///
    /// ## ⭐⭐ 省略号形态「A.*B」（2026-09-02 补，⚠️ 这一格是德语的生死线）
    /// 同一张标记表在 `EntryEditRules.actionPrior` 那一跳走的是**认省略号**的
    /// `LedgerEditRules.contains`，在这一跳走的却是**裸字面量** ——
    /// 一张表两个匹配器，而德语正好卡在那条缝里：可分动词/完成体把分词甩到句尾，
    /// **用户说的那个数必然坐在词组中间**（「sollte **4.5** sein」/
    /// 「nur **30** erstattet」），平写形态在真实句子里**结构上**不可能出现。
    /// ⇒ 本机实跑坐实的三处后果：① B4-03 德语改额整条不可达（而
    /// `Localization+Translations.swift` 的德语拒绝卡逐字教用户说的就是那一句）；
    /// ② B4-05 德语实收额恒 nil；③ `claimShortfallMarkers` 里那批省略号条目
    /// 在这个函数里从来没起过作用。
    ///
    /// ⛔ **三条安全边界一寸不许放宽**（放宽了这一格就从「假拒绝」翻成「写错一个数」）：
    ///  · 数字仍必须**紧跟** head（`readForward` 原样）——⛔ 不是「head 后面某处有个数」；
    ///  · `followedByQuantifier` 那道量词闸原样（`nur 30 % erstattet` 照旧落 nil）；
    ///  · **tail 必须出现在这个数结束位置之后** —— 这道闸把 `nur` / `sollte` 这种
    ///    短头锁在「右半有一个具体动词」的形状里（同 `eClaimShortfall` 那块碑），
    ///    也正是它让「das sollte **nicht** 45 sein」照旧读不出数
    ///    （head 后面紧跟的是 `nicht` 而不是数 ⇒ `readForward` 当场落空）。
    ///
    /// - Parameter markers: 标记表（大小写不敏感；⚠️ 传进来的是**原样**的词，
    ///   这里自己 `lowercased()`，⛔ 别先过 `AssistantRouterRules.normalize`
    ///   —— 那个函数删空白，词边界当场失效，碑在 `amountBounds` 上）。
    /// - Returns: 读得出的那个数；⛔ 读不出一律 nil（**不猜**）。
    static func numberRightAfter(_ utterance: String, markers: [String]) -> Double? {
        let text = Array(utterance.lowercased())
        guard !text.isEmpty else { return nil }
        let consumed = [Bool](repeating: false, count: text.count)
        for marker in markers.map({ $0.lowercased() })
            .sorted(by: { $0.count > $1.count }) where !marker.isEmpty {
            // ⭐ 劈头尾的写法与 `LedgerEditRules.contains` 同一份（⛔ 别引入正则表）。
            let head: String
            let tail: String
            if let dots = marker.range(of: ".*") {
                head = String(marker[..<dots.lowerBound])
                tail = String(marker[dots.upperBound...])
            } else {
                head = marker
                tail = ""
            }
            guard !head.isEmpty else { continue }
            var from = 0
            while let at = index(of: head, in: text, consumed: consumed, from: from) {
                if let hit = readForward(text, from: at + head.count),
                   tail.isEmpty || String(text[hit.end...]).contains(tail) {
                    return hit.value
                }
                from = at + 1
            }
        }
        return nil
    }

    // MARK: 4.1c 金额区间的读数件（⚠️ 全是纯函数，判据各自写在函数上）

    /// 从 `start` 往后读一个数（先跳过**至多一个**钱的记号）。
    ///
    /// ⚠️⚠️ 「紧跟着一个数」这条闸是整族比较词的安全边界（见
    /// `amountLowerExclusiveMarkers` 那段碑）：⛔ 别放宽成「后面某处有个数」，
    /// 「over the last 3 months」会当场变成「金额超过 3」。
    private static func readForward(_ text: [Character],
                                    from start: Int) -> (value: Double, end: Int)? {
        var i = skipMoneyMark(text, at: skipSpace(text, from: start))
        i = skipSpace(text, from: i)
        guard i < text.count, text[i].isNumber else { return nil }
        let numberStart = i
        while i < text.count, text[i].isNumber || text[i] == "." || text[i] == "," { i += 1 }
        guard !followedByQuantifier(text, from: i),
              let value = amountValue(String(text[numberStart..<i])) else { return nil }
        return (value, i)
    }

    /// 从 `end`（不含）往前读一个数（先往前跳过**至多一个**钱的记号：「100 块以上」）。
    private static func readBackward(_ text: [Character],
                                     before end: Int) -> (value: Double, start: Int)? {
        var i = skipMoneyMarkBackward(text, before: skipSpaceBackward(text, before: end))
        i = skipSpaceBackward(text, before: i)
        guard i > 0, text[i - 1].isNumber else { return nil }
        let numberEnd = i
        while i > 0, text[i - 1].isNumber || text[i - 1] == "." || text[i - 1] == "," { i -= 1 }
        guard !followedByQuantifier(text, from: numberEnd),
              let value = amountValue(String(text[i..<numberEnd])) else { return nil }
        return (value, i)
    }

    /// 这个数后面跟着的是**量词/时间单位**吗（「超过 3 **个月**」「over 3 **months**」）。
    ///
    /// ⭐⭐ 判据**整条转调** `LedgerSentenceRules`（`nonMoneySuffixes` + `quantifierHit` +
    /// 币种全名压过量词那道口子）—— **全 App 唯一一份**「数字后面那个字到底是量词还是钱」。
    /// ⛔ 别在这里另写一张单位词表：两份表漂了就会出现「一句话记账认得出 3 个月不是钱、
    /// 查动词把它读成阈值 3」，而 `over 3 months` 是英文里最常见的时间状语之一
    ///（`refusalMarkers` 上那段「⛔ `over` 不许进拒绝表」的碑说的就是同一句话）。
    private static func followedByQuantifier(_ text: [Character], from index: Int) -> Bool {
        guard index < text.count else { return false }
        let tail = String(text[index...]).trimmingCharacters(in: .whitespaces).lowercased()
        guard !tail.isEmpty else { return false }
        // ⭐ 2026-09-07：三道豁免（币种全名 / 钱的说法 / 以单位字开头的别的词）合成一份，碑在那个函数上。
        return LedgerSentenceRules.tailStartsWithQuantifier(tail)
    }

    private static func skipSpace(_ text: [Character], from start: Int) -> Int {
        var i = start
        while i < text.count, text[i].isWhitespace { i += 1 }
        return i
    }

    private static func skipSpaceBackward(_ text: [Character], before end: Int) -> Int {
        var i = end
        while i > 0, text[i - 1].isWhitespace { i -= 1 }
        return i
    }

    /// `index` 处（跳过空白后）是不是一个区间连接词；是则返回**从 `index` 起要跨过的长度**。
    private static func joinerLength(_ text: [Character], at index: Int) -> Int? {
        let start = skipSpace(text, from: index)
        for joiner in amountBetweenJoiners.map({ Array($0.lowercased()) }) where !joiner.isEmpty {
            guard start + joiner.count <= text.count,
                  Array(text[start..<(start + joiner.count)]) == joiner else { continue }
            return (start - index) + joiner.count
        }
        return nil
    }

    /// 同上，往前看（「50 **到** 100 之间」里那个「到」）。
    private static func joinerLengthBackward(_ text: [Character], before end: Int) -> Int? {
        let stop = skipSpaceBackward(text, before: end)
        for joiner in amountBetweenJoiners.map({ Array($0.lowercased()) }) where !joiner.isEmpty {
            guard stop - joiner.count >= 0,
                  Array(text[(stop - joiner.count)..<stop]) == joiner else { continue }
            return (end - stop) + joiner.count
        }
        return nil
    }

    /// 数字串 → 金额。
    ///
    /// ⭐ 读数本体转调 `AmountFieldText.parse` —— **全 App 唯一一份**「一串字怎么读回一个数」
    /// （run.sh 的碑：⛔ 别在任何地方另写一个金额解析器）。
    /// ⚠️ 这里只多做**一件** `AmountFieldText` 做不了的事：**分组逗号**。
    /// `parse` 把 `,` 一律当小数点（de/fr 的「12,50」＝ 12.5，那是它的正业），
    /// 于是「超过 1,000」会读成 **1.0** —— 一句「超过一千」变成「超过一块」，
    /// 而在**删除**档上那是把整本账扫进一次批量。⇒ 只有「逗号后面恰好跟着 3 位数字
    /// 且再后面不是数字」这一种形状才当分组符删掉（`1,000` / `12,345,678` 命中，
    /// `12,50` / `0,5` 不命中）。⛔ 别把这个判据搬进 `AmountFieldText`：
    /// 那是记账输入框的读数口径，一个输入框里没有分组逗号。
    // 更正判据也读原始数字 token；共用既有解析口径，避免另造小数/千位分隔规则。
    static func amountValue(_ raw: String) -> Double? {
        var token = raw
        while token.hasSuffix(".") || token.hasSuffix(",") { token.removeLast() }
        guard !token.isEmpty else { return nil }
        let chars = Array(token)
        var stripped = ""
        for (i, ch) in chars.enumerated() {
            // 分组逗号 = 「逗号后面**恰好** 3 位数字」（`1,000` / `12,345,678` 命中；
            // `12,50` / `0,5` 不命中 —— 那是 de/fr 的小数点，交给 `AmountFieldText`）。
            if ch == ",", i > 0, chars.count >= i + 4,
               chars[(i + 1)...(i + 3)].allSatisfy(\.isNumber),
               i + 4 >= chars.count || !chars[i + 4].isNumber {
                continue
            }
            stripped.append(ch)
        }
        guard let value = AmountFieldText.parse(stripped), value.isFinite,
              value > 0, value <= LedgerSentenceRules.maxAmount else { return nil }
        return value
    }

    /// 钱的记号（符号或币种说法）—— 往后跳至多一个。
    private static func skipMoneyMark(_ text: [Character], at start: Int) -> Int {
        let i = start
        guard i < text.count else { return i }
        if "£€$¥￥".contains(text[i]) { return i + 1 }
        let tail = String(text[i...])
        for (code, aliases) in currencyMentions {
            for word in ([code] + aliases).map({ $0.lowercased() })
            where !word.isEmpty && tail.hasPrefix(word) {
                return i + word.count
            }
        }
        return i
    }

    /// 钱的记号 —— 往前跳至多一个（「100 块以上」的「块」、「100 pounds 以上」的 `pounds`）。
    private static func skipMoneyMarkBackward(_ text: [Character], before end: Int) -> Int {
        let i = end
        guard i > 0 else { return i }
        if "£€$¥￥元块镑欧圆円".contains(text[i - 1]) { return i - 1 }
        let head = String(text[..<i])
        for (code, aliases) in currencyMentions {
            for word in ([code] + aliases).map({ $0.lowercased() })
            where !word.isEmpty && head.hasSuffix(word) {
                return i - word.count
            }
        }
        return i
    }

    /// `needle` 在 `text` 里**第一次**落在未消费区上的位置。
    ///
    /// ⚠️⚠️ **拉丁字母开头的标记要过前词边界**（前一个字符不许是 ASCII 字母）——
    /// 这是本仓「字母词夹在真词里」那一族的**第六次**（前五次：`Asda`⊃`as`、
    /// `laptop upgrade`⊃`top up`、`Europa 2024`⊃`euro`、`liquid`⊃`quid`、
    /// `Franco Manca`⊃`franc`）。这里的病例是 **`recover 50` ⊃ `over`** ——
    /// 一句话被读成「金额超过 50」，而在改动词上那是一次范围完全错了的批量。
    /// ⛔ 后边界不必判：`readForward` 要求后面**紧跟**数字或钱记号，那本身就是最强的边界。
    /// ⚠️ 中日韩标记不判（汉字本身就是边界，同 `LedgerSentenceRules.quantifierHit` 的口径）。
    private static func index(of needle: String, in text: [Character],
                              consumed: [Bool], from: Int = 0) -> Int? {
        let n = Array(needle)
        guard !n.isEmpty, text.count >= n.count else { return nil }
        let needsWordStart = isLatinLetter(n[0])
        var i = max(0, from)
        while i + n.count <= text.count {
            if !consumed[i], Array(text[i..<(i + n.count)]) == n {
                let brokenBoundary = needsWordStart && i > 0 && isLatinLetter(text[i - 1])
                if !brokenBoundary { return i }
            }
            i += 1
        }
        return nil
    }

    /// 拉丁字母（含 `ü` / `á` 这些带音符的）。⚠️ 判据是**码位段**而不是 `isASCII` ——
    /// 德语的 `über` 以 `ü` 起手，只判 ASCII 会让 `gegenüber 50` 蒙混过关，
    /// 而把 CJK 也算进来则会让「这个月**超过**100」自己把自己判掉（汉字本来就是边界）。
    private static func isLatinLetter(_ ch: Character) -> Bool {
        guard ch.isLetter, let value = ch.unicodeScalars.first?.value else { return false }
        return value < 0x0250          // Basic Latin + Latin-1 Supplement + Latin Extended-A/B
    }

    private static func mark(_ consumed: inout [Bool], _ range: Range<Int>) {
        for i in range where i >= 0 && i < consumed.count { consumed[i] = true }
    }

    /// 参数落定之后的能力边界（**参数档**）。⛔ 引擎的 `run` 必须先过它 ——
    /// 这是「引擎不会静默给出一个说不通的答案」的唯一咽喉。
    static func unsupported(_ query: LedgerQuery) -> LedgerQueryRefusal? {
        // 「全部」没有上一期。⛔ 别退化成「拿本期跟上期比」—— 那是答非所问。
        if query.aggregate == .delta, query.period == .allTime {
            return .deltaNeedsBoundedPeriod
        }
        return nil
    }

    // MARK: 4.2 聚合先验（⚠️ 有序，顺序本身是判据）

    /// ① `lastOccurrence` 最前：「上次在星巴克花了多少」里的「多少」会被 `total` 抢走。
    /// ② `delta` next：「比上个月多花了多少」同理。
    /// ③ `trend` / `topMerchants` / `byCategory` 在 `count` `total` 之前。
    /// ④ `count` 在 `total` 之前：「几笔」「多少笔」里都有 `total` 的标记。
    /// ⑤ `total` 垫底：它是默认档，标记最泛。
    static let aggregateMarkers: [(aggregate: LedgerQueryAggregate, markers: [String])] = [
        (.lastOccurrence, AssistantLexiconL10n.merge(base: [
            "上次", "上一次", "最近一次", "最后一次", "最近一笔", "最后一笔", "上一笔是",
            "什么时候买的", "什么时候花的", "哪天买的",
            // ⭐ 2026-09-07 blind-dev：「上回」= 上次（川渝 / 北方口语，「我上回去伊藤是啥子时候」）；
            //    `when was i last` 与 `when did i last` 同一句话的两种时态（`qe-last-at`）。
            //    ⚠️ 这张表还是路由域闸 `hasLastOccurrenceShape` 的一半（碑在那里）—— 收词只能更长更专。
            "上回", "上一回", "when was i last",
            "last time", "most recent", "when did i last", "latest entry",
        ], AssistantLexiconL10n.qAggLastOccurrence)),
        (.delta, AssistantLexiconL10n.merge(base: [
            "比上个月", "比上月", "比上期", "比上一期", "比去年", "跟上个月", "和上个月",
            "多花了", "少花了", "多还是少", "变化", "增加了多少", "减少了多少", "涨了", "降了",
            "compared to last", "vs last", "more than last month", "than last month",
            "than last period", "change from last",
            // ⭐ 2026-09-06：与 `deltaBaselineClauses` **同批**补周/季/年那三对（⛔ 只补一半
            //   就会出现「剪掉了参照从句却没判成 delta」或反过来）。实测两句：
            //   `how much more did I spend this week than last week` / `… this year than last year`
            //   原型都落 `total` —— 用户问的是「多花了多少」，拿到的是一个绝对值。
            "than last week", "than last quarter", "than last year", "than yesterday",
            "比上周", "比上季度", "比昨天", "比上一周",
        ], AssistantLexiconL10n.qAggDelta)),
        (.trend, AssistantLexiconL10n.merge(base: [
            "走势", "趋势", "每个月", "逐月", "这一年每月", "月度变化", "曲线",
            "trend", "month by month", "monthly breakdown", "over time",
        ], AssistantLexiconL10n.qAggTrend)),
        (.topMerchants, AssistantLexiconL10n.merge(base: [
            "哪家店", "哪家商户", "哪几家", "商户排行", "商家排行", "最常去", "花得最多的店",
            "在谁那儿花", "哪个商户",
            "which shop", "which merchant", "top merchant", "top shop", "which store",
        ], AssistantLexiconL10n.qAggTopMerchants)),
        (.byCategory, AssistantLexiconL10n.merge(base: [
            "哪个分类", "各分类", "按分类", "分类占比", "分类排行", "钱花在哪", "花在哪儿了",
            "花在哪些", "都花在", "占比多少", "哪一类",
            // ⭐ 2026-09-07 blind-dev：「钱都去哪了」「where did all my money go」问的是钱**去了哪几类**
            //    （blind-dev 两句期望写的 `topCategories` 不是本枚举的档 —— 语料该改成 `byCategory`）。
            "钱都去哪", "钱去哪", "钱花哪", "钱都花哪",
            "money go", "money going",
            "by category", "which category", "category breakdown", "what did i spend it on",
        ], AssistantLexiconL10n.qAggByCategory)),
        (.count, AssistantLexiconL10n.merge(base: [
            "几笔", "多少笔", "笔数", "记了几次", "多少次", "几次",
            // ⭐ 2026-09-07 blind-dev：「几回」= 几次（「我这个月去了几回药店」此前落 `total`：问次数答金额）。
            //    ⛔ 「多少回」不收（对抗验伪）：一句语料没救到，却是「多少回来 / 多少回款 / 多少回头客」的子串 ——
            //    「这个月垫付的有多少回来了」会从 total+settled 翻成 count。
            "几回",
            "how many entries", "how many times", "entry count",
            // ⭐ 2026-09-06：`how many purchases last week` 原型落 `total` —— 问「几笔」答「多少钱」。
            //   ⚠️⚠️ ⛔ **裸 `how many` 一个字都不许收**：「how many **dollars** did I spend」
            //   问的是一个金额而不是笔数（`qe-cur-dollars` 就是这一句），收了它当场把
            //   一族币种问句答成笔数。⇒ 只收后面跟着「一笔账」的名词的那几种写法。
            "how many purchases", "how many transactions", "how many payments",
            "how many receipts", "how many orders", "how many visits", "how many trips",
            "number of entries", "number of transactions",
        ], AssistantLexiconL10n.qAggCount)),
        (.total, AssistantLexiconL10n.merge(base: [
            "花了多少", "一共", "总共", "合计", "总额", "共花", "花了几多", "总支出",
            // ⭐ AW5 ㉟（2026-11-01）：「加起来」= 一共 / 合计（「上个月全部的账**加起来**多少」修前剪完剩「加」「起」两个字 ⇒
            //   残余闸判「多说了一个词」⇒ 模型编的分类放行）。它排在表尾这一档：句里另有排在前面的档（各分类 / 比上个月 / 几笔 …）照旧那一档赢。
            "加起来",
            "how much", "total", "altogether", "sum",
        ], AssistantLexiconL10n.qAggTotal)),
    ]

    /// 时段先验。⚠️ 有序：`lastCalendarMonth` 要排在 `lastPeriod` 前面
    ///（「上个自然月」里含着「上个月」），`last12Months` 要排在 `thisYear` 前面
    ///（「近一年」不是「今年」）。
    ///
    /// ⚠️⚠️ **W3 新增七档，顺序上有三处必须钉死的先后（每一处都是一个真会翻的车）**：
    ///  ① **「周期」那一族排在最前** —— 「本**周期**」里夹着「本周」，「上**周期**」里
    ///     夹着「上周」。不排在前面的话，一句问账单周期的话会被答成一个自然周
    ///     （在发薪日档下这两段时间毫无关系）。⭐ 这一族与表尾的 `thisPeriod` /
    ///     `lastPeriod` 是同一个落点，重复列在这里**只为定序**，⛔ 别去表尾删掉它们。
    ///  ② **`monthBeforeLast` 排在 `lastPeriod` 之前** —— 「上上个月」里夹着「上个月」、
    ///     「上上期」里夹着「上期」。排反了，「上上个月花了多少」会答成上个月。
    ///  ③ **季/周/日三族排在 `thisPeriod` 之前**（表尾那一条是默认档、标记最泛）。
    ///
    /// ⭐ 「今天 / 昨天」两族的四语词**直接引 `sDayToday` / `sDayYesterday`**
    ///（一句话记账那条链路的同一份表）—— ⛔ 别新建第二份「昨天怎么写」。
    static let periodMarkers: [(period: LedgerQueryPeriod, markers: [String])] = [
        // ① 「周期」族（定序用，见上面碑①）。
        (.lastPeriod, ["上个周期", "上一个周期", "上周期", "上一周期",
                       "last billing period", "previous billing period"]),
        (.thisPeriod, ["这个周期", "本周期", "这一周期", "当前周期", "这个账单周期",
                       "this billing period", "current billing period"]),
        // ② 上上个月（见碑②）。
        (.monthBeforeLast, AssistantLexiconL10n.merge(base: [
            "上上个月", "上上月", "上上期", "上上一期", "上上个周期", "前两个月",
            // ⭐ 2026-09-06：「大前月 / 大前个月」是「上上个月」的北方口语写法（同「大前天」的
            //    构词）。原型上先验落空 ⇒ 模型填 `lastPeriod` ⇒ 静默答了上个月（`qz-total-monthbeforelast-colloq`）。
            //    ⚠️ 「大前年」仍在 `.unsupportedPeriod`（再往前一步那一族），⛔ 别顺手也收进来。
            "大前月", "大前个月",
            "month before last", "two months back", "two months ago",
        ], AssistantLexiconL10n.qPeriodMonthBeforeLast)),
        (.lastCalendarMonth, AssistantLexiconL10n.merge(base: [
            "上个自然月", "上一个自然月", "上月自然月",
            "last calendar month", "previous calendar month",
        ], AssistantLexiconL10n.qPeriodLastCalendarMonth)),
        (.thisCalendarMonth, AssistantLexiconL10n.merge(base: [
            "本自然月", "这个自然月", "自然月", "按自然月", "整个月份",
            "calendar month", "natural month",
        ], AssistantLexiconL10n.qPeriodThisCalendarMonth)),
        (.lastPeriod, AssistantLexiconL10n.merge(base: [
            "上个月", "上月", "上一个月", "上期", "上一期", "上个周期", "上一个周期",
            "last month", "previous month", "last period", "previous period", "the month before", "the past month",
        ], AssistantLexiconL10n.qPeriodLastPeriod)),
        (.last3Months, AssistantLexiconL10n.merge(base: [
            "近三个月", "近 3 个月", "最近三个月", "最近 3 个月", "过去三个月", "过去 3 个月",
            "这三个月", "三个月内",
            "last 3 months", "past 3 months", "last three months", "past three months",
        ], AssistantLexiconL10n.qPeriodLast3Months)),
        (.last6Months, AssistantLexiconL10n.merge(base: [
            "近半年", "最近半年", "过去半年", "这半年", "半年", "六个月", "6个月",
            "past six months", "last six months", "past 6 months", "last 6 months",
        ], AssistantLexiconL10n.qPeriodLast6Months)),
        (.last12Months, AssistantLexiconL10n.merge(base: [
            "近十二个月", "近 12 个月", "最近十二个月", "最近 12 个月", "近一年", "最近一年",
            "过去一年", "过去十二个月", "过去 12 个月", "这一年来",
            "last 12 months", "past 12 months", "last year's 12", "past twelve months",
            "last twelve months", "trailing year",
        ], AssistantLexiconL10n.qPeriodLast12Months)),
        (.lastYear, AssistantLexiconL10n.merge(base: [
            "去年", "上一年", "前一年",
            // ⚠️ `last year` 必须排在 `last12Months` **之后**（它在上面）——
            //    「last 12 months」「last twelve months」先被那一族吃掉，剩下的
            //    裸「last year」才是真的「去年」。评测台 `en-merchant-filter` 红过一次。
            "last year", "last calendar year", "previous year",
        ], AssistantLexiconL10n.qPeriodLastYear)),
        (.thisYear, AssistantLexiconL10n.merge(base: [
            "今年", "本年", "这一年", "今年以来", "年初到现在", "这一年里", "从年初", "年初至今",
            "this year", "year to date", "so far this year",
            // ⭐ 2026-09-06：`since January` = 「年初到现在」。⚠️ 它是**唯一**一个说了月名却
            //   不该落到「绝对日期」拒绝上的写法（`unsupportedDateShape` 专门把 `since <月名>`
            //   先剪掉，碑在那儿）——「一月以来」在任何一个月问出来都等于「今年以来」，
            //   而引擎正好有这一档；拒掉它是一次域内误拒（§2-8）。
            //   ⛔ 别顺手补 `since March` 那一族：那才是真的绝对日期。
            "since january", "since jan", "since the start of the year", "since new year",
        ], AssistantLexiconL10n.qPeriodThisYear)),
        (.allTime, AssistantLexiconL10n.merge(base: [
            "全部时间", "所有时间", "有史以来", "从开始到现在", "开始记账到现在", "整个账本",
            "历史上", "所有账", "全部的账", "一直以来",
            // ⚠️⚠️ 2026-08-18 R-E（评测台 P8 实测）：这里原来有一个**裸的 `ever`**，
            //    而归一化把空格删光了 —— `everything` / `every` / `whenever` 里全都夹着它。
            //    「remove everything I logged at Starbucks **this month**」于是被判成
            //    **全部时间**（`.allTime` 在这张表里排在 `.thisPeriod` 前面）：一句
            //    「删掉这个月的」变成「删掉有史以来的」。改动词上这是灾难级的，
            //    查动词上也只是答错一段时间。
            //    ⭐ 换成 `i ever`（「have I ever …」的那个 ever）—— 它是同一个意思里
            //    **唯一**不会夹在别的词中间的写法。⛔ 别把裸 `ever` 加回来。
            "all time", "of all time", "i ever", "since i started", "whole ledger",
        ], AssistantLexiconL10n.qPeriodAllTime)),
        // —— ③ W3 的季 / 周 / 日三族。全部排在默认档 `thisPeriod` 之前（碑③）。
        (.lastQuarter, AssistantLexiconL10n.merge(base: [
            "上个季度", "上一季度", "上一个季度", "上季度", "上季",
            "last quarter", "previous quarter", "the quarter before",
        ], AssistantLexiconL10n.qPeriodLastQuarter)),
        (.thisQuarter, AssistantLexiconL10n.merge(base: [
            "这个季度", "本季度", "这一季度", "本季", "这季度",
            "this quarter", "current quarter",
        ], AssistantLexiconL10n.qPeriodThisQuarter)),
        (.lastWeek, AssistantLexiconL10n.merge(base: [
            "上周", "上一周", "上个星期", "上星期", "上个礼拜", "上礼拜",
            // ⭐ 2026-09-06：`last wk` 是英国用户手打的常态缩写（blind-user `bu-ldn-13`
            //    「how much did i spend last wk」原型先验落空 ⇒ 模型给了 `last3Months`
            //    —— 静默答了一段长十几倍的时间）。⛔ 裸 `wk` 不收（`wkly`/店名里都可能夹着）。
            "last week", "previous week", "last wk", "lastwk",
        ], AssistantLexiconL10n.qPeriodLastWeek)),
        (.thisWeek, AssistantLexiconL10n.merge(base: [
            "本周", "这周", "这一周", "这个星期", "本星期", "这星期", "这个礼拜", "本礼拜",
            "this week", "current week", "this wk", "thiswk",
        ], AssistantLexiconL10n.qPeriodThisWeek)),
        // ⭐ 「昨天」排在「今天」之前只为可读性（两者互不夹带）。四语引一句话记账那份表。
        (.yesterday, AssistantLexiconL10n.merge(base: [
            "昨天", "昨儿", "昨日", "yesterday",
        ], AssistantLexiconL10n.sDayYesterday)),
        (.today, AssistantLexiconL10n.merge(base: [
            "今天", "今儿", "今日", "today",
        ], AssistantLexiconL10n.sDayToday)),
        (.thisPeriod, AssistantLexiconL10n.merge(base: [
            "这个月", "这一个月", "本月", "这月", "当月", "本期", "这一期", "这个周期", "这个账单周期",
            "this month", "this period", "current month", "this billing period",
        ], AssistantLexiconL10n.qPeriodThisPeriod)),
    ]

    /// 「前 N 名商户」的**形状**（⛔ 不是词表）：`top 5 merchants` / `top 10 shops` /
    /// 「前 5 家店」。⚠️ 词表这条路走不通 —— 归一化只删空白不删数字，`top5merchants`
    /// 里夹不出 `top merchant`（blind-user `bu-us-15` 原型落 `total`：问「哪几家」答「一共多少」）。
    /// ⛔ 裸 `merchants` / 裸「家店」不收（「how many merchants」问的是笔数那一族）。
    static let topRankingShapes: [String] = [
        "(?i)\\btop\\s*[0-9]*\\s*(merchants?|shops?|stores?|retailers?|places)\\b",
        "前\\s*[0-9]+\\s*(名|家|个)?\\s*(店|商户|商家)",
    ]

    static func matchesTopRankingShape(_ utterance: String) -> Bool {
        for pattern in topRankingShapes {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let range = NSRange(utterance.startIndex..., in: utterance)
            if regex.firstMatch(in: utterance, range: range) != nil { return true }
        }
        return false
    }

    /// ⛔⛔ 「上回」的假朋友（2026-09-08 对抗验伪打出来的）：`.lastOccurrence` 收了「上回 / 上一回」（川渝口语）之后，
    /// 「这个月**晚上回**家打车花了多少」「**路上回**来顺便买菜这周花了多少」「账**上回**款了多少」全被 2 字裸子串
    /// 命中 ⇒ 问月合计答最近一笔（在案写着的「静默错答」方向）。照 `ledgerNounFalseFriends` 的先例：
    /// 先把这一族换成一个空格再判（⛔ 不是删掉 —— 删掉会把左右两截接成一条新命中）。
    static let lastOccurrenceFalseFriends: [String] = [
        "晚上回", "早上回", "中午回", "马上回", "路上回", "账上回", "卡上回", "网上回", "身上回", "车上回", "楼上回",
        "晚上一回", "早上一回", "马上一回",
    ]

    static func aggregatePrior(_ utterance: String) -> LedgerQueryAggregate? {
        var text = AssistantRouterRules.normalize(utterance)
        for friend in lastOccurrenceFalseFriends {
            text = text.replacingOccurrences(of: AssistantRouterRules.normalize(friend), with: " ")
        }
        for entry in aggregateMarkers {
            // ⭐ 形状判据**站在它自己那一档的位置上**（⛔ 不是排在整张表之后）：
            //   有序表里 `.topMerchants` 本来就压过 `.total`，而「前 5 家店**花了多少**」
            //   里夹着 `.total` 的「花了多少」—— 把形状挪到表尾等于让最泛的那一档先赢。
            //   ⚠️ 同理它仍然让位给排在前面的 `.lastOccurrence` / `.delta` / `.trend`。
            if entry.aggregate == .topMerchants, matchesTopRankingShape(utterance) {
                return .topMerchants
            }
            for marker in entry.markers where text.contains(AssistantRouterRules.normalize(marker)) {
                return entry.aggregate
            }
        }
        return nil
    }

    /// 差额问句里的**参照物从句**。⚠️ 它必须在时段判定之前被剪掉：
    /// 「这个月**比上个月**多花了多少」问的时段是**这个月**，「上个月」只是基线，
    /// 而基线在引擎里是「紧邻上一期」自动给的（`LedgerPeriodResolver.previousRange`）。
    /// ⛔ 不剪就会答成「上个月 vs 上上个月」—— 评测台 `q-delta` 真的红过一次。
    static let deltaBaselineClauses: [String] = AssistantLexiconL10n.merge(base: [
        "比上个月", "比上月", "比上一个月", "比上期", "比上一期", "跟上个月", "和上个月",
        "跟上期", "和上期", "比去年", "跟去年", "和去年",
        // ⭐ 2026-09-06：**周 / 季 / 年那三对的参照从句整族缺**（W3 把七档时段补进枚举时，
        //   这张剪刀表没跟着补 —— 同一批改动的两半只落了一半）。实测：「这周比上周多花了多少」
        //   剪不掉「比上周」⇒ `periodMarkers` 里 `lastWeek` 排在 `thisWeek` 之前 ⇒
        //   答成**上周 vs 上上周**（`qz-delta-week`）；英文 `than last week` 同形（`qe-delta-week`）。
        "比上周", "比上星期", "比上礼拜", "跟上周", "和上周",
        "比上季度", "比上个季度", "跟上季度", "比昨天", "跟昨天",
        "than last month", "than last period", "than last year",
        "than last week", "than last quarter", "than yesterday", "than the previous",
        "vs last month", "vs last period", "compared to last month", "compared to last period",
        "vs last week", "vs last year", "compared to last week", "compared to last year",
    ], AssistantLexiconL10n.qDeltaBaseline)

    /// **时段诱饵**：这些说法里**夹着一个真档的标记，意思却是另一段（做不到的）时间**。
    ///
    /// ⚠️⚠️ 为什么必须在 `periodPrior` 里剪、而不是只写进 `refusalMarkers`（W3 的裁定）：
    /// 拒绝表只在**查**动词那条路上跑；**改**动词（`LedgerEditRules.resolve`）直接调
    /// `periodPrior`，一次都不过那张表。于是「删掉上上周的账」在改那边会命中「上周」——
    /// **删错一整周的账，不可撤销**。⇒ 剪刀放在两条路共用的这一层，是唯一护得住的位置。
    ///
    /// ⭐ 判据只有一条，⛔ 别往里塞别的：**候选串里夹着某个真档的标记，而它自己不是那一档。**
    /// 「上上周」⊃「上周」、「上上个季度」⊃「上个季度」、「上上上个月」⊃「上上个月」、
    /// `day before yesterday` ⊃ `yesterday`、`avant-hier` ⊃ `hier`（法语「昨天」）。
    /// ⚠️ 剪掉之后这些句子在查那边落到 `.unsupportedPeriod`（那张表里有它们），
    ///    在改那边落到默认档 `thisPeriod` —— 后者是「一次没说时段的批量落在本期」，
    ///    是这两条里危害最小的那个（同 `LedgerEditRules.resolve` 的碑）。
    static let periodDecoyClauses: [String] = AssistantLexiconL10n.merge(base: [
        "半年前", "六个月前", "6个月前", "六个月之前", "6个月之前", "上半年", "下半年",
        "上上周", "上上星期", "上上个星期", "上上礼拜", "上上个礼拜",
        "上上季度", "上上个季度", "上上上个月", "上上上月",
        "day before yesterday", "week before last", "quarter before last",
    ], AssistantLexiconL10n.sDayBeforeYesterday)

    /// **时段判据查表用的归一化** —— 先把句子繁 → 简折叠（ICU `Hant-Hans`），再走
    /// `AssistantRouterRules.normalize`。⚠️ 三支时段判据（`periodPrior` / `mentionsPeriodWord` /
    /// `mentionsPeriodDecoy`）**只准从这一处**拿归一化文本，⛔ 别在哪一支里单独改回 `normalize`：
    /// 三支对同一句话的「有没有 / 是哪一档 / 是不是诱饵」必须是同一个答案（改动词那条路
    /// `LedgerEditRules.resolve` 调的就是这三支，⛔ 那边不另折）。
    ///
    /// ⭐ 病例（2026-09-22 T3 实测，`scratchpad/afm3-2026-09-22/adapt/t3/field-changes.txt`）：
    /// I3 加的「句里一个时段词都没有 ⇒ 不看模型时段格」让繁体句退化 ——
    /// `qz-total-trad-lastmonth`「上個月花了多少錢」改前模型给 `lastCalendarMonth`、改后落默认
    /// `thisPeriod`（期望 `lastPeriod`）；同族 `qz-total-trad-month`「這個月花了多少錢」
    /// `thisCalendarMonth → thisPeriod` 反而变对。根子是 `periodMarkers` / `periodDecoyClauses` /
    /// `deltaBaselineClauses` 全是简体，而 zh-Hant-HK / zh-Hant-TW 是端侧模型支持的 locale。
    /// ⛔ 不把繁体词一条条抄进表（那是第二份判据，迟早漂）—— 折叠一处，三张表照旧只写简体。
    ///
    /// ⚠️ **折叠只喂查表**，⛔ 不改写用户原话、不进任何输出 / 持久化的键：商户格「誠品」照旧是「誠品」。
    /// ⚠️ 折叠不是简体上的恒等（ICU 的词级规则会把简体「份子」折成「分子」），所以判据是
    ///    「时段词表逐条恒等」而不是「整句恒等」：本文件时段表区 229 条 + `AssistantLexiconL10n`
    ///    2822 条字面量 round-trip 零变化（2026-09-22 本机 `xcrun swift` 实测；单测
    ///    `periodTablesAreFixedPointsOfTheFold` 钉着）。
    /// ⚠️ AFM 2 保留证明：golden P7（124 行）/ P8（121 行）与 ailab corpus `ledger-query.json`
    ///    （950 行）/ `ledger-edit.json`（945 行）逐行 round-trip 零命中 ⇒ 折叠在那批句子上是恒等，
    ///    输入不变则三支判据不变，golden 离线回放零变化。
    /// ⚠️ 代价：本机实测 ≈ 2.5 µs/句（8 字中文）、≈ 15 µs（70 字英文），5000 次均值；
    ///    `applyingTransform` 拿不到转换器时返回 nil ⇒ 退回原话（与折叠前逐字相同）。
    /// ⭐ B069 cc-07（2026-10-13）：原来这里登记的「已知残余」（`refusalMarkers` / `unsupportedDateShape` 不折，
    ///    繁体诱饵「上上週花了多少」不拒、落默认本期）已修 —— `refusal(for:)` 给 `.unsupportedPeriod` 那一族
    ///    和日期形状各加了一路折叠串（析取），碑在那里。
    static func periodLookupText(_ utterance: String) -> String {
        AssistantRouterRules.normalize(hantFolded(utterance))
    }

    /// 繁 → 简折叠（ICU `Hant-Hans`）后的原话 —— 只喂时段查表（`periodLookupText` 与 `refusal(for:)` 的
    /// 时段那一路），⛔ 不改写用户原话、不进任何输出。拿不到转换器时退回原话。
    static func hantFolded(_ utterance: String) -> String {
        utterance.applyingTransform(StringTransform("Hant-Hans"), reverse: false) ?? utterance
    }

    /// 这句话里有没有一个**诱饵时段**（用户点了名，而那一段我们表达不了）。
    ///
    /// ⭐⭐ 它存在的唯一理由是**改动词那一格**（W3 裁定，评测台 P8 `e-period-decoy` 打出来的）：
    /// 剪掉诱饵之后 `periodPrior` 落空，而 `.recategorize` 那一档**是信模型的时段格的**
    /// （R-Q 的碑刻意只把 `.delete` 排除在外）—— 于是「把**上上周**所有 Tesco 改成日用」
    /// 被模型填成 `lastPeriod`，一句关于上上周的话落在了上个月的账上。
    /// ⇒ 判据：**我们已经知道用户点了名、也已经知道那一段不在词表里**，
    ///   此时模型给的任何一个值都只是「离得最近的那一档」，不是他说的那一段。整格丢掉。
    /// ⚠️ 查动词那条路用不着它（诱饵在 `refusalMarkers` 里就落成一次说得出理由的拒绝），
    ///   但判据仍然只写这一处 —— 两条路对「上上周」的理解必须是同一个。
    /// ⭐ 2026-09-22 改判（AFM 3 适配批）：上面那句「`.recategorize` 那一档是信模型的时段格的」
    ///   从这天起只对**句里有词表认得的时段词**的句子成立 —— 句里一个时段词都没有时，
    ///   查 / 改两条路都不再看模型那一格（判据、病例与 golden 回放数在 `mentionsPeriodWord` 上）。
    ///   这条诱饵规则本身一字不动：诱饵句里**有**时段词（「上上周」⊃「上周」），走的仍是这一支。
    static func mentionsPeriodDecoy(_ utterance: String) -> Bool {
        let text = periodLookupText(utterance)
        return periodDecoyClauses.contains {
            let needle = AssistantRouterRules.normalize($0)
            return !needle.isEmpty && text.contains(needle)
        }
    }

    /// 「自然月」这个**口径修饰语**在不在（⛔ 不是一档时段 —— 见 `periodPrior` 里那段碑）。
    static func calendarMonthQualifierHit(_ normalizedText: String) -> Bool {
        guard let entry = periodMarkers.first(where: { $0.period == .thisCalendarMonth })
        else { return false }
        return entry.markers.contains { normalizedText.contains(AssistantRouterRules.normalize($0)) }
    }

    /// 「上个月」那一族（⚠️ 只列**月**的说法：「上期」是账单周期口径，
    /// 与「自然月」这个修饰语拼在一起没有意义）。
    static let lastMonthWords: [String] = [
        "上个月", "上月", "上一个月", "上一月", "last month", "previous month",
    ]

    static func lastMonthWordHit(_ normalizedText: String) -> Bool {
        lastMonthWords.contains { normalizedText.contains(AssistantRouterRules.normalize($0)) }
    }

    /// - Parameter aggregate: 已经定案的聚合。`.delta` 时先剪掉参照物从句（见上）。
    static func periodPrior(_ utterance: String,
                            aggregate: LedgerQueryAggregate? = nil) -> LedgerQueryPeriod? {
        var text = periodLookupText(utterance)
        // ⭐ 诱饵先剪（碑见 `periodDecoyClauses`）。长的先剪 —— 「上上上个月」必须整条走掉，
        //   不能被「上上个月」先咬一口（咬完剩下的「上」什么都不是，方向仍然安全，
        //   但落点会从「答不出」变成「答本期」，而前者才是诚实的那一个）。
        for clause in periodDecoyClauses.sorted(by: { $0.count > $1.count }) {
            let needle = AssistantRouterRules.normalize(clause)
            guard !needle.isEmpty else { continue }
            text = text.replacingOccurrences(of: needle, with: " ")
        }
        if aggregate == .delta {
            for clause in deltaBaselineClauses {
                let needle = AssistantRouterRules.normalize(clause)
                text = text.replacingOccurrences(of: needle, with: "")
            }
        }
        // ⭐⭐ 2026-09-06：**「自然月」是口径修饰语，不是时段本身。**
        //   「按自然月算上个月花了多少」里两个信号同时在：`按自然月`（口径）+ `上个月`（哪一段）。
        //   有序表从上往下扫，`lastCalendarMonth` 的词条全是连写的（「上个自然月」），
        //   于是这句话落到 `thisCalendarMonth` —— **静默答了本月**（`qz-total-calendar-last` 实测）。
        //   ⚠️ 判据只此一条、⛔ 不铺词组组合：修饰语命中 ∧ 「上个月」族命中 ⇒ 上一个自然月。
        //   失败方向：两个信号都是用户亲口说的，合成一档不会凭空多出任何东西。
        if calendarMonthQualifierHit(text), lastMonthWordHit(text) { return .lastCalendarMonth }
        for entry in periodMarkers {
            for marker in entry.markers where text.contains(AssistantRouterRules.normalize(marker)) {
                return entry.period
            }
        }
        return nil
    }

    /// 这句话里有没有**任何一个**时段词 —— 与 `periodPrior` 扫的是**同一批表**
    /// （`periodMarkers` 全部 16 档的词条、`periodDecoyClauses`、`deltaBaselineClauses`），
    /// 只是不剪、不定序、不问「哪一档」，只问「有没有」。⛔ 别为它另写一张表。
    ///
    /// ⭐⭐ 它存在的唯一理由：**模型的时段格从此只在句里真有时段词时才被看**（2026-09-22，
    /// AFM 3 适配批）。病例是评测台在 AFM 3（本机 Core Advanced 档）上的实测
    /// （`scratchpad/afm3-2026-09-22/adapt/actual/P7.diff` / `P8.diff`）：句里**一个时段词都没有**的话，
    /// 模型把 `period` 填成 `lastPeriod` / `last12Months` —— P7 5 句（「钱都花在哪些分类了」
    /// 「哪家店花得最多」`thisPeriod → lastPeriod`、「超过 100 块的都有哪些」`→ last12Months`、
    /// 「上次在星巴克花了多少」`allTime → lastPeriod`、`what's still outstanding on my expenses`），
    /// P8 10 句（「所有 Costa 改成餐饮」`Change all my Asda entries to Groceries` 及 fr / es / pt / de
    /// 同形全部 `→ lastPeriod`）。AFM 2 的 golden 里同一批句子全是 `thisPeriod`（或 `allTime`）——
    /// 也就是说那一格在 AFM 2 上「答对」靠的是 anyOf 第一位的位置偏置（P2），不是理解；
    /// 换一代模型偏置换了方向，整批句子静默答成了**另一个月**（查的结果直接上屏、改的落成一张错范围的卡）。
    /// ⇒ 判据回到本文件通篇的那一条：**凡是代码读得准的就别给模型** —— 「这句话有没有说时段」
    ///   正是一张封闭词表上的字面匹配。没有 ⇒ 默认档由代码定（查：`thisPeriod`，
    ///   `lastOccurrence` / 档位句 `allTime`；改：`thisPeriod`，`settle` / `setAccount` / 「所有账」`allTime`）。
    /// ⚠️ 有时段词而 `periodPrior` 仍落空的句子（今天只有诱饵句「上上周」那一族）**照旧**走它们
    ///   各自的碑：改那边诱饵整格不看模型、查那边诱饵先被 `refusalMarkers` 拒掉。
    /// ⚠️ 代价如实记：词表不认识的时段说法（「上半年」「3 月」）从「模型猜一档」变成「默认本期」——
    ///   两者都不是用户说的那一段，而后者印在卡上的时段一眼看得出不是他说的（同 W3 诱饵那条的方向）；
    ///   查那边这一族本来就在 `unsupportedPeriod` 里被拒。
    /// ⚠️ AFM 2 golden 离线回放（把 golden 每一行的各格当模型原样喂回 `resolve`，不跑模型）：
    ///   P7 90 行零变化；P8 79 行里变的只有 `e-de-recat` / `e-pt-recat` / `e-tax-off-es` 三行 ——
    ///   全是 AFM 2 自己把无时段词的句子填成 `lastPeriod` 的 `[FAIL]` 行，改后落回语料期望的 `thisPeriod`。
    static func mentionsPeriodWord(_ utterance: String) -> Bool {
        let text = periodLookupText(utterance)
        func hit(_ marker: String) -> Bool {
            let needle = AssistantRouterRules.normalize(marker)
            return !needle.isEmpty && text.contains(needle)
        }
        for entry in periodMarkers where entry.markers.contains(where: hit) { return true }
        if periodDecoyClauses.contains(where: hit) { return true }
        return deltaBaselineClauses.contains(where: hit)
    }

    // MARK: 4.2b 两个新维度（R-M0）：资金流动档 + 结清状态

    /// 「这句话在问哪一档资金流动」。⚠️ **有序：从上往下先命中的赢。**
    ///
    /// ⚠️⚠️ **收词标准比别处更严，理由是这一维会静默把答案砍掉一大半**：
    /// 每一条都必须是「这个词出现时，句子几乎一定在问这一档」。
    /// ⛔ 裸的「借」一个都不许进（「借书」「借用」「借口」全会命中，而记账句里
    ///    「借」几乎从不单独出现）；⛔ 裸的「充」也不进（「充电」「充分」）；
    /// ⛔ 「还」更不许（「还有多少」「还款日」全中）——它是这张表最危险的一个字。
    ///
    /// ⭐ `.plain` 那一族收的是**「不算 / 不是那种」**的说法：它服务的是
    ///    「这几笔不算垫付了」这条回头路（改动词那边同一张表）。
    static let kindMarkers: [(kind: LedgerQueryKind, markers: [String])] = [
        // ⭐⭐ **`.plain` 排第一，这是有序表里最要紧的一条**（实跑红出来的）：
        //   「这几笔**不算垫付**」里含着「垫付」，而 `.reimbursable` 收「垫付」——
        //   排在后面的话，一句明确的**否定**会被判成「问的是垫付那一档」，
        //   落点是把一次「改回普通」变成「筛出垫付行、什么都不改」。
        //   ⛔ 别把它挪回去：否定档在任何一张有序词表里都必须排在被否定的那一档之前
        //  （同 `LedgerQueryRules.refusalMarkers` 里 `budgetClear` 排在 `budgetSet` 之前）。
        (.plain, AssistantLexiconL10n.merge(base: [
            "不算垫付", "不算报销", "不是垫付", "不是报销", "不算借", "不是借",
            "不算充值", "不是充值", "不算存入", "不是存入", "普通消费", "正常消费",
            // ⭐ R-M4 补肯定式的「改回普通」三种说法：「把垫付都标成普通」里
            //   否定表一个都不命中、`垫付` 却会命中 reimbursable —— 于是一次
            //   「改回普通」被读成「标成垫付」（方向反了，静默改口径）。
            //   英文那半 `not a claim` 一族早就有，这里补的是中文缺的那半。
            "标成普通", "改成普通", "标为普通",
            "not a claim", "not reimbursable", "not a loan", "not a top up",
            "just a normal expense", "ordinary expense",
            // ⚠️ 2026-09-06：缩合与复数形态要单列（同 `aren't shared` 那块碑）——
            //   `normalize` 删空白、折弯撇号但**不动撇号本身**，而 `.reimbursable`
            //   那一族收着 `expense claims` ⇒ 「the Uber ones **aren't expense claims**
            //   any more」此前整句命中肯定档，**方向反过来**（一次「改回普通」被
            //   静默写成「标成垫付」，账单列表上一个像素都看不出来）。
            "aren't expense claims", "are not expense claims", "not expense claims",
            "no longer expense claims", "no longer a claim", "no longer reimbursable",
        ], AssistantLexiconL10n.qKindPlain)),
        (.reimbursable, AssistantLexiconL10n.merge(base: [
            "报销", "垫付", "先垫", "我垫", "实报实销", "公司报", "走公账", "回款", "没报",
            "未报销", "待报销",
            "reimburse", "reimbursed", "reimbursement", "expense claim", "expense claims",
            "expensed", "claimed back", "claim back",
            // ⭐ 2026-09-06：`how much is still unclaimed` 原型 `kind` 整格空 ⇒
            //   `settleStateApplies(nil) == false` ⇒ 结清那一维也跟着丢 ⇒ 答成**本期合计**。
            //   ⚠️ `unclaimed` 里虽然夹着 `claimed`，但表里那条是词组 `claimed back`，认不到它。
            //   ⛔ 裸 `claim` 仍然不收（`reclaim`/`claim` 在别的语境里太泛）。
            "unclaimed", "not claimed yet", "yet to claim",
        ], AssistantLexiconL10n.qKindReimbursable)),
        (.loan, AssistantLexiconL10n.merge(base: [
            "借给", "借了", "借出", "借入", "还我", "欠我", "我欠", "打欠条", "借款", "借还款",
            // ⚠️⚠️ R-M4 收词修正（评测台 P8 实测红出来的，与 `Asda` 夹着 `as` 同一个坑）：
            //   ⛔ 裸 `lent` 不许收 —— 归一化删空格后「Lidl entries」= `lidlentries`，
            //   里面夹着 `lent`，一句普通的改分类被凭空加了借贷筛选维（静默收窄批量）；
            //   ⛔ 裸 `iou` 同理不许收 —— `previous` / `curious` / `serious` 全夹着它。
            //   两个都换成词组形态（词组够长，归一化后不会被真词夹出来）。
            "lent to", "lent out", "i lent", "owes me", "owe me", "i owe",
            "paid me back", "an iou",
            // ⭐⭐ 2026-09-06：**「结清」这个词在本 App 里只属于借贷那一档**
            //   （BRIEF §6：还款/结清走单笔 `settleWithRepayment` 或批量 `settle`；
            //   报销那一档用户说的是「回款 / 报销回来了」）。
            //   不收它的下场实测两条：「还有多少没结清」`kind` 空 ⇒ 结清维被
            //   `settleStateApplies(nil)` 整格丢掉 ⇒ 答成**本期合计**（`qz-settle-no-kind`）；
            //   「跟小李的账还有多少没结清」连对手方切段（只在 `.loan` 档启用）都走不到
            //   （`qz-loan-person-gen`：kind/merchant/period/settleState 四格全丢）。
            //   ⚠️ 安全靠**表序**：`.reimbursable` 排在本档之前 ——「垫付的结清了吗」
            //   先被「垫付」吃掉，⛔ 别把这一族挪到 reimbursable 前面。
            //   ⚠️ 失败方向：档位维会印在结果卡的过滤行上（用户看得见收窄了），
            //   比今天「不印任何过滤、答一个更大的错数」诚实。
            "结清", "unsettled", "settle up", "settled up",
        ], AssistantLexiconL10n.qKindLoan)),
        (.topUp, AssistantLexiconL10n.merge(base: [
            "充值", "充了", "储值", "次卡", "会员卡", "预付", "充卡", "储值卡",
            "topped up", "top up", "topup", "prepaid", "gift card", "giftcard",
        ], AssistantLexiconL10n.qKindTopUp)),
        (.savingsDeposit, AssistantLexiconL10n.merge(base: [
            "存入", "存了", "攒了", "存进", "挪进", "存钱目标",
            "put aside", "set aside", "saved up", "into savings", "savings deposit",
        ], AssistantLexiconL10n.qKindSavings)),
    ]

    /// 「这句话在问『还没结清的』还是『已经结清的』」。⚠️ 有序，`outstanding` 在前。
    ///
    /// ⚠️ 「还没」「没回来」这类词**只在 `kind` 已经落定时才被采信**（见 `resolve`）——
    /// 否则「这个月还没花完的预算」会凭空拿到一个 `settleState`。
    static let settleStateMarkers: [(state: LedgerQuerySettleState, markers: [String])] = [
        (.outstanding, AssistantLexiconL10n.merge(base: [
            "没报", "还没报", "没回来", "还没回来", "未回款", "没收到", "还没还",
            "没还", "还欠", "未结清", "没结清", "还没结清", "欠着", "待回款", "待收",
            "outstanding", "not yet reimbursed", "not reimbursed", "still owed",
            "still owes", "still owe", "unpaid", "unsettled", "not settled", "still out",
            "haven't been paid back", "hasn't paid me back", "not paid back", "unclaimed",
            // ⭐⭐ 2026-09-06：**否定式必须排在这一档（它整族排在 `.settled` 之前）**，
            //   否则下面新收的 `been reimbursed` 会把「haven't been reimbursed」判成**已结清**
            //   —— 一个把「还没回来的」答成「已经回来的」的反向错（红线 §2-7 猜反一个布尔）。
            "not been reimbursed", "haven't been reimbursed", "havent been reimbursed",
            "never been reimbursed", "not been settled", "haven't settled",
            // ⭐ 「who owes me money」原型 `settleState` 空 ⇒ 答的是**含已还清**的全部借出
            //   （`qe-loan-who-owes`）。现在时的 `owes me` 语义就是「还欠着」。
            "owes me", "owe me", "who owes", "还欠我", "没还我",
        ], AssistantLexiconL10n.qSettleOutstanding)),
        (.settled, AssistantLexiconL10n.merge(base: [
            "已报销", "报销回来了", "已回款", "回来了", "已结清", "结清了", "已还清", "还清了",
            "reimbursed already", "already reimbursed", "settled", "paid back", "cleared",
            // ⭐ 2026-09-06：「how much have I been reimbursed this year」原型 `settleState` 空
            //   ⇒ 答成**全部垫付**（含还没回来的那些）—— 用户问的是「回来了多少」。
            //   ⚠️ 否定形态在上面那一档先被吃掉（有序表，`.outstanding` 在前）。
            "been reimbursed", "got reimbursed", "was reimbursed", "were reimbursed",
        ], AssistantLexiconL10n.qSettleSettled)),
    ]

    /// **排除式**说法（「不算 X」「excluding X」）。⚠️⚠️ ⛔ **`not` / 「没」/「还没」一个都不许进**：
    /// 那些是**结清状态**的否定（「not reimbursed」= 垫付了但还没回来），
    /// 收了它们会把一句「还没报销的有多少」判成 `.plain` —— 把整族垫付问句答成普通消费。
    /// 这里收的只有「把这一桶从答案里去掉」那一种意思。
    static let kindExclusionMarkers: [String] = [
        "不算", "不含", "不包括", "除了", "去掉", "刨掉", "排除",
        "excluding", "except", "other than", "apart from", "not counting", "leaving out",
    ]

    /// 排除窗口：排除词与档位词之间最多隔这么多个（归一化后的）字。
    /// ⚠️ 12 是校准值：「excluding expense claims」中间隔 0 个，
    /// 「不算这个月的垫付」隔 5 个；再宽就会把两个不相干的从句拼到一起。
    static let kindExclusionWindow = 12

    /// 「这句话是在**排除**某一档吗」。命中 ⇒ `.plain`（碑见 `kindMarkers` 的 `.plain` 那一族）。
    static func excludesKind(_ text: String) -> Bool {
        for entry in kindMarkers where entry.kind != .plain {
            for marker in entry.markers {
                let needle = AssistantRouterRules.normalize(marker)
                guard !needle.isEmpty else { continue }
                var cursor = text.startIndex
                while let found = text.range(of: needle, range: cursor..<text.endIndex) {
                    let head = text[text.startIndex..<found.lowerBound].suffix(kindExclusionWindow)
                    if kindExclusionMarkers.contains(where: {
                        head.contains(AssistantRouterRules.normalize($0))
                    }) { return true }
                    cursor = text.index(after: found.lowerBound)
                    if cursor >= text.endIndex { break }
                }
            }
        }
        return false
    }

    static func kindPrior(_ utterance: String) -> LedgerQueryKind? {
        let text = AssistantRouterRules.normalize(utterance)
        // ⭐⭐ 2026-09-06：**排除式先判**（与 `.plain` 排在有序表第一位是同一条纪律）。
        //   `.plain` 那一族收的是**写死的**否定词组（「不算垫付」），而英文的排除从句是
        //   自由组合的：`excluding expense claims, how much did I spend this month` 原型
        //   落 `kind=reimbursable` —— 用户说「**别算**报销的」，答的却是「**只**算报销的」
        //   （`qe-plain-excluding`）。这是红线 §2-7 点名的「猜反一个布尔」，
        //   在查询侧的形态是「把答案换成了它的补集」。
        if excludesKind(text) { return .plain }
        for entry in kindMarkers {
            for marker in entry.markers where text.contains(AssistantRouterRules.normalize(marker)) {
                return entry.kind
            }
        }
        return nil
    }

    static func settleStatePrior(_ utterance: String) -> LedgerQuerySettleState? {
        let text = AssistantRouterRules.normalize(utterance)
        for entry in settleStateMarkers {
            for marker in entry.markers where text.contains(AssistantRouterRules.normalize(marker)) {
                return entry.state
            }
        }
        return nil
    }

    /// ⭐⭐ **`kind` 那一格的闸门**：用户真的说了这一档吗。
    ///
    /// ⚠️⚠️ 这是本轮最重要的一道闸，理由与币种那道**逐字相同**（P7 实测）：
    /// `kind` 是 anyOf，而 anyOf **没有「不填」的偏置** —— 「这个月花了多少」这种
    /// 一个字都没提档位的句子会被填上词表第一项（`reimbursable`），
    /// 于是一句最普通的问句被静默过滤成「这个月的垫付花了多少」= 通常是 0。
    /// ⛔ 别指望 prompt 里那句「Omit unless…」顶得住，P7 已经证明它顶不住。
    ///
    /// ⭐ 判据：模型给的那一档，必须在 `kindMarkers` 里**有一个词真的出现在原话里**。
    /// 这比查动词分类那一格的闸（`hasContentBeyondMarkers`）严得多，而这里严得起 ——
    /// 分类要靠语义推理（「吃饭」→ 餐饮），档位不用：说「充值」的人就是打了「充值」两个字。
    static func mentionsKind(_ kind: LedgerQueryKind, in utterance: String) -> Bool {
        let text = AssistantRouterRules.normalize(utterance)
        guard let entry = kindMarkers.first(where: { $0.kind == kind }) else { return false }
        return entry.markers.contains { text.contains(AssistantRouterRules.normalize($0)) }
    }

    /// 结清状态这一维**只对这两档有意义**。代码侧再验一次（⛔ 别只写在 prompt 里）。
    static func settleStateApplies(to kind: LedgerQueryKind?) -> Bool {
        switch kind {
        case .reimbursable, .loan: return true
        case .topUp, .savingsDeposit, .plain, nil: return false
        }
    }

    // MARK: 4.3 自由字段的闸门

    /// 商户串的闸门。
    ///
    /// ⚠️⚠️ **第一版只有「这个串出现在原话里」一条，评测台 P7 第一次跑就把它打穿了**：
    /// 整句话平凡地「出现在自己里面」，于是 26 句里有 20 句拿到
    /// `merchant=这个月吃饭花了多少` 这种东西 —— 而那会把一个正常问题的答案静默过滤成 0。
    /// 这就是 R-A/R-C 反复实测的那条：**自由 String 字段不是可选项，是漏斗口。**
    ///
    /// 所以判据现在有四条，每一条各挡一种实测出来的失败形态：
    /// ① **真子串**：候选必须比原话短（挡「整句话灌进来」）；
    /// ② **不含任何问句标记**：候选里出现聚合/时段标记词就不是店名（挡「这个月…」「哪家店…」）；
    /// ③ **不是一个分类名**：分类不是商户（挡 `merchant=Dining`）；
    /// ④ **前面必须有一个「地点介词」**（在/去/从/at/from）——⭐ 商户是「钱花在谁那儿」，
    ///    句子必须把它标成一个地方。这一条挡掉的是「上个月**坐车**花了多少」里那个
    ///    `merchant=坐车`（它是分类线索，不是店名）。
    ///    ⚠️ 已知代价：「星巴克这个月花了多少」（没有「在」）不会被过滤 ——
    ///    方向是**少过滤**（答一个更宽的数，且卡上不会印一行假的过滤条件），
    ///    比多过滤安全。⛔ 英文的 `on` 刻意不收：`spend on Dining` 里它引的是分类。
    ///    ⭐ AW3 ⑲：**账本里真有的店名**另认范围词 / 「的账」两个位置（`merchantInScopePosition`，只给 `knownMerchantPrior` 那一路）。
    ///
    /// ⛔ 这四条**仍然不能**代替「结果卡印一行按商户 X 过滤」：模型完全可能挑错一段
    /// 真的在原话里的字，那种错只有用户看得见。
    /// ⭐ R-M4 补「跟 / with」：借贷把**对手方**放进 merchant 格（R-M2 的有意例外），
    /// 而人前面的介词是「跟」不是「在」——「跟老王的账还欠多少」此前整格被 ④ 丢掉。
    /// ⚠️ 收词标准没放松：两个都是介词，且候选仍要过其余三道闸。
    static let placeMarkers: [String] = AssistantLexiconL10n.merge(base: ["在", "去", "从", "跟", "at", "from", "with"], AssistantLexiconL10n.qPlaceMarkers)

    /// - Parameter scopePositionAllowed: ⭐ AW3 ⑲（AW4-F02）—— 只给 `knownMerchantPrior` 那一路传 true：账本里真有的店名
    ///   紧跟在封闭的范围词后面（所有 / 全部 / all / every / tous les / alle / todos los / todos os …，AW5 ㉟ 起中间可隔一个「花钱」名词）、
    ///   或紧挨着「的账」/「的 + 花钱名词」（`spendingNouns`，修前只有 的支出 / 的消费）前面，
    ///   闸 ④ 也算过（`merchantInScopePosition`）。⛔ 模型那一格（`raw["merchant"]`）永远不传 —— 没在账本里的名字照旧要地点介词。
    static func sanitizedMerchant(_ raw: String?,
                                  in utterance: String,
                                  categories: [String] = [],
                                  scopePositionAllowed: Bool = false) -> String? {
        guard let raw else { return nil }
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean.count <= 40 else { return nil }
        // 纯数字不是商户名（那多半是被灌进来的金额）。
        guard clean.contains(where: { !$0.isNumber && $0 != "." && $0 != "," }) else { return nil }
        // ①b 候选自己就是一句金额条件（2026-09-22，AFM 3 适配批）—— 判据与病例在改那边
        //    `LedgerEditRules.sanitizedMerchant` 的 ②d 上。查这边闸 ④ 本来就拦得住
        //    「超过 100 块的都有哪些」（前面没有地点介词），加这一道只为两条路对
        //    「金额短语不是店名」的理解是同一个（「超过 100 的」在查和改里必须圈出同一批账）。
        guard !looksLikeAmountClause(clean) else { return nil }

        let haystack = AssistantRouterRules.normalize(utterance)
        if LedgerSentenceRules.merchantIsOnlyContext(clean, in: utterance) { return nil }
        let needle = AssistantRouterRules.normalize(clean)
        guard !needle.isEmpty, needle.count < haystack.count else { return nil }   // ①
        guard haystack.contains(needle) else { return nil }
        guard !containsQuestionMarker(needle) else { return nil }                  // ②
        guard !categories.contains(where: {                                        // ③
            AssistantRouterRules.normalize($0) == needle
        }) else { return nil }
        guard precededByPlaceMarker(haystack, needle)                              // ④
                || (scopePositionAllowed && merchantInScopePosition(clean, in: utterance)) else { return nil }
        return clean
    }

    /// ⭐ AW3 ⑲（2026-11-01，AW4-F02）：「上个月所有 Nando's 的账」修前答的是 9 月**全部商户**的合计、卡上没有过滤行 ——
    /// 闸 ④ 只认地点介词，而改动词那一侧早就认范围词（`eScopeMarkers`：所有 …），同一个说法两条路读出两批账。
    /// ⇒ **已知商户**（`knownMerchantPrior` 命中的、账本里的拼写）在这两个位置上也算过闸 ④：
    ///  · 紧跟在一个封闭的范围词后面：所有 / 全部（可带「的」）· all（可带 the / my）/ every · tous les / toutes les · alle ·
    ///    todos los / todas las · todos os / todas as；
    ///  · 紧挨着「的账 / 的支出 / 的消费」前面（AW5 ㉟ 起扩成「的账」+「的 + `spendingNouns` 的中文那几个」）。
    /// 拉丁名两头过词边界（判在折过撇号的原文上，同 `knownMerchantPrior` ②）；中日韩的名字没有词边界可言，⛔ 不加。
    /// ⭐ AW5 ㉚：范围词收成一张表（`scopeQuantifiers`），这里与残余闸读同一份；正则逐位照旧（`all` 后面可带 the / my、
    ///   拉丁词组里的空格认任意空白、中文那两个可带「的」）。
    /// ⭐ AW5 ㉟：「花钱」名词（`spendingNouns`）也入这两个位置 —— 范围词后面可以隔一个、「的账」那一档扩成「的 + 这一族」（碑在函数体里）。
    static func merchantInScopePosition(_ name: String, in utterance: String) -> Bool {
        let text = foldingApostrophes(utterance)
        let folded = foldingApostrophes(name.trimmingCharacters(in: .whitespacesAndNewlines))
        guard let first = folded.first, let last = folded.last else { return false }
        let escaped = NSRegularExpression.escapedPattern(for: folded)
        let latinStart = first.isASCII && (first.isLetter || first.isNumber)
        let latinEnd = last.isASCII && (last.isLetter || last.isNumber)
        let left = latinStart ? #"(?<![\p{L}\p{N}])"# : ""
        let right = latinEnd ? #"(?![\p{L}\p{N}])"# : ""
        let cjkScope = scopeQuantifiers.filter { $0.first?.isASCII == false }
        let latinScope = scopeQuantifiers.filter { $0.first?.isASCII == true }
            .map { $0.split(separator: " ").joined(separator: #"\s+"#) }
        // ⭐ AW5 ㉟：「花钱」名词（`spendingNouns`）两处入位 —— ① 拉丁范围词与店名之间可以隔一个（「toutes les dépenses Tesco」
        //   「todas as despesas Tesco」：法 / 葡把名词放在店名前面，修前店名认不出来、自己成了残余闸眼里「多说的那个词」）；
        //   ② 店名后面「的 + 这一族」都算尾巴位（修前只有 的账 / 的支出 / 的消费，「星巴克的开销」「Tesco 的花费」认不出店名）。
        //   ⚠️ 两处都只给**账本里真有的店名**（同 ⑲：这个函数只在 `knownMerchantPrior` 那一路被问到）。
        let latinNouns = spendingNouns.filter { $0.first?.isASCII == true }
        let cjkNouns = spendingNouns.filter { $0.first?.isASCII == false }
        let scopeLead = "(?:(?:" + cjkScope.joined(separator: "|") + #")(?:的)?\s*|(?<![\p{L}\p{N}])(?:"#
            + latinScope.joined(separator: "|") + #")\s+(?:(?:"# + latinNouns.joined(separator: "|") + #")\s+)?)"#
        let ledgerTail = #"\s*的(?:"# + (["账"] + cjkNouns).joined(separator: "|") + ")"
        return AssistantRouterRules.icuHit(scopeLead + escaped + right, text)
            || AssistantRouterRules.icuHit(left + escaped + ledgerTail, text)
    }

    /// ⭐ AW3 ⑲ 的范围词（「所有 / 全部 / all / every / tous les / alle / todos los / todos os …」）—— **一张表两个读者**：
    ///  · `merchantInScopePosition`：已知商户紧跟在它后面也算过闸 ④（⑲，AW4-F02）；
    ///  · `residualHasContent`（AW5 ㉚，P3D-F07）：它是「认得出来的东西」，⛔ 不是用户多说的一个词 ——
    ///    修前「上个月**所有** Nando's 的账」剪完只剩一个「所」（不在 `cjkFunctionCharacters` 里）⇒ 残余闸判「多说了一个词」⇒
    ///    模型凭空填的分类 Dining 被放行 ⇒ 结果卡「这段时间没有账 · 按分类 Dining 过滤」（实有三笔 £63，part 3d W3-2.01 三次）。
    /// ⚠️ 拉丁词组里的空格在正则那一侧认任意空白；`all the` / `all my` 排在 `all` 前面只为读起来是「长的先列」——
    ///    正则的回溯本来就会试到它们（与修前 `all(?:\s+(?:the|my))?` 逐位等价）。
    /// ⛔ 往这里加词 = 两个读者同时变：闸 ④ 多认一个位置、残余闸多剪一个词。加之前两边的读者都要过。
    static let scopeQuantifiers: [String] = [
        "所有", "全部",
        "all the", "all my", "all", "every", "tous les", "toutes les", "alle",
        "todos los", "todas las", "todos os", "todas as",
    ]

    /// 候选里有没有夹着一个「这是个问句」的标记词（聚合 / 时段两张表的并集）。
    static func containsQuestionMarker(_ normalizedCandidate: String) -> Bool {
        for entry in aggregateMarkers {
            for marker in entry.markers
            where normalizedCandidate.contains(AssistantRouterRules.normalize(marker)) {
                return true
            }
        }
        for entry in periodMarkers {
            for marker in entry.markers
            where normalizedCandidate.contains(AssistantRouterRules.normalize(marker)) {
                return true
            }
        }
        return false
    }

    /// 归一化之后，`needle` 的**任意一次**出现前面是不是紧跟着一个地点介词。
    static func precededByPlaceMarker(_ text: String, _ needle: String) -> Bool {
        guard !needle.isEmpty else { return false }
        var cursor = text.startIndex
        while let found = text.range(of: needle, range: cursor..<text.endIndex) {
            let head = text[text.startIndex..<found.lowerBound]
            if placeMarkers.contains(where: { head.hasSuffix(AssistantRouterRules.normalize($0)) }) {
                return true
            }
            cursor = text.index(after: found.lowerBound)
            if cursor >= text.endIndex { break }
        }
        return false
    }

    /// 商户候选**自己**能被金额解析器读出一个阈值吗（「超过 100 的账」「超过 500」）——
    /// 能 ⇒ 它是句子里的金额短语，不是店名。⭐ 查 / 改两条商户闸共用这一份判据
    /// （病例与方向分析在 `LedgerEditRules.sanitizedMerchant` 的 ②d 上），⛔ 别各自再写一遍
    /// 「候选里有没有比较词」—— 那就是第二份金额解析器。
    static func looksLikeAmountClause(_ candidate: String) -> Bool {
        !amountBounds(candidate).isEmpty
    }

    // MARK: 4.3c 已知商户先验（2026-09-22，查 / 改共用 —— ⛔ 改那边别另抄一份）

    /// 句里点了名的**已知商户**（账本里真实存在的店名）—— 恰好一家时回它，否则 nil。
    ///
    /// ⭐ 病例与理由在 `resolve` 里 merchant 那一格的碑上（AFM 3 把「在 Tesco」的商户格整格留空）。
    /// 四条判据，⛔ 每一条都是「宁可不填」的方向：
    ///  ① **归一化子串**命中（同 `LedgerEditRules.mentionsAccount` 那道闸）；一个字的名字不算
    ///     （同改那边商户闸 ⓪：一个字的候选不是店名）；同一个归一化键只算一次；
    ///  ② **拉丁名必须以整词出现在原话里**（`LedgerSentenceRules.occursAsWord`，口径 `.latinLetters`，
    ///     ⛔ 别在这里抄第二份切词）：`Uber` 夹在 `ubereats` 里不算、`Boots` 夹在 `Bootsale` 里不算。
    ///     ⚠️⚠️ 这一条**无条件**判（⛔ 别照改那边闸 ⑤ 写成「只在名字真的出现在原话里时才判」）——
    ///     那边的候选是模型从原话里抄的一个真 token，这边的候选是**整本账的名单逐个去撞**：
    ///     归一化删空白之后 `Asda` 会从「despes**as da** Waterstones」（P8 `e-tax-on-pt`）的词缝里
    ///     撞出来，本机离线回放坐实（修前那一行先验落空：两家「命中」⇒ ④ 一家都不填）。
    ///     判在**折过撇号的原文**上（三个弯撇号折成直撇号，与 `AssistantRouterRules.normalize` 同一条折法；
    ///     ⛔ 不能直接用 normalize —— 它把空白删光，词边界就没了）：`Nando’s` 与 `Nando's` 互通，
    ///     空白差异（`TescoExpress` vs `Tesco Express`）则**不**互通 ⇒ 落空（宁可不填）；
    ///  ③ **长名吃短名**：`Tesco` 与 `Tesco Express` 同时在账本里、句里说的是 `Tesco Express`
    ///     ⇒ 只留长的（同 `resolve` 里分类先验「日用」⊂「日用百货」那一条）；
    ///  ④ **恰好一家**：说了两家 ⇒ 一家都不填（⛔ 别挑第一家 —— 那正是 anyOf 位置偏置的形状）。
    /// ⚠️ 回的是**账本里的拼写**（不是用户句子里的写法）：它是 `LedgerRowMatcher` 那一维的筛选串，
    ///    与 B3-04 落地卡「名单里的拼写才是分桶键」同一条理由。
    /// ⚠️ 这里**不过**闸 ④（查的地点介词 / 改的范围位）：调用方拿到之后必须再走各自的
    ///    `sanitizedMerchant` —— 两条路的闸链不同，判据只能各自那一份说了算。
    /// ⚠️ `merchants` 为空（评测台老语料、空账本、既有测试）时恒 nil ⇒ 零行为改动是结构性的。
    static func knownMerchantPrior(_ utterance: String, merchants: [String]) -> String? {
        guard !merchants.isEmpty else { return nil }
        let haystack = AssistantRouterRules.normalize(utterance)
        let foldedUtterance = foldingApostrophes(utterance)
        var seen = Set<String>()
        var hits: [String] = []
        for raw in merchants {
            let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let needle = AssistantRouterRules.normalize(name)
            guard needle.count > 1, seen.insert(needle).inserted else { continue }           // ①
            guard haystack.contains(needle) else { continue }
            guard LedgerSentenceRules.occursAsWord(foldingApostrophes(name), in: foldedUtterance,   // ②
                                                   boundary: .latinLetters) else { continue }
            hits.append(name)
        }
        let longest = hits.filter { candidate in                                              // ③
            let short = AssistantRouterRules.normalize(candidate)
            return !hits.contains { other in
                let long = AssistantRouterRules.normalize(other)
                return long != short && long.contains(short)
            }
        }
        return longest.count == 1 ? longest.first : nil                                       // ④
    }

    /// 三个弯撇号折成直撇号，**空白与大小写原样保留**（词边界要靠它们）。
    /// ⚠️ 折的是与 `AssistantRouterRules.normalize` 同一批码点（U+2019 / U+2018 / U+02BC），
    ///    ⛔ 别多折一个 —— 那边的碑说了折叠只让同一个字符的两种写法互通、不放宽任何值域。
    static func foldingApostrophes(_ raw: String) -> String {
        String(raw.map { ch -> Character in
            (ch == "\u{2019}" || ch == "\u{2018}" || ch == "\u{02BC}") ? "'" : ch
        })
    }

    // MARK: 4.3b 「用户到底多说了一个词吗」——分类那一格的闸门

    /// ⚠️⚠️ **分类那一格是本轮最后一个漏斗口，也是最难堵的一个**（P7 实测）。
    ///
    /// 现象：`category` 是 anyOf，而 anyOf **没有「不填」的偏置**（P2 的同一条）——
    /// 「上个月一共花了多少」这种一个字都没提分类的句子，26 句里有 8 句被填上了词表的
    /// **第一项**。后果不是「多一个标签」，是**把一个正常问题的答案静默过滤掉一大半**。
    ///
    /// ⛔ 币种那道「用户真的说了吗」的闸在这里用不了：语义推理正是这一格最值钱的地方
    /// （「这个月**吃饭**花了多少」→ 分类 `餐饮`，那是本轮的门面句），要求字面命中等于把它废掉。
    ///
    /// ⭐ 所以判据换成一句更弱、但方向正确的话：
    /// **「用户一个多余的词都没说的时候，不许有任何过滤维度。」**
    /// 做法是把句子里**所有**认得出来的东西剪掉 —— 聚合标记、时段标记、差额参照从句、
    /// 已认定的商户、以及一小撮功能词 —— 看还剩不剩内容。剩不下 = 这句话里没有地方
    /// 藏着一个分类，模型给的那一个必然是位置偏置的产物。
    ///
    /// 这道闸是**保守**的：它只会**丢掉**过滤条件，永远不会凭空造一个。失败方向落在
    /// 「答了一个更宽的问题」那一侧，而那一侧屏幕上是看得见的（结果卡不会印过滤行）。
    ///
    /// ⚠️ 显式说出分类名时**直接放行**（`mentionsAnyCategory`）——那条路上没有猜。
    /// ⚠️ R-M4 补「按」「算」「跟」：「**按**自然月**算**这个月花了多少」「**跟**老王的账」
    /// 剪掉时段/聚合/档位标记与对手方之后只剩这几个功能字，此前它们会被当成
    /// 「用户多说了一个词」—— 于是模型凭空填的分类拿到了放行（P7 实测红过）。
    /// ⭐ W3 补三个字（评测台 P7 当场打出来的，`q-amount-*` 一族）：
    ///  · **哪** —— 「都有**哪**些」里的问句词（`些` 早就在表里，`哪` 一直漏着）；
    ///  · **块 / 元** —— 钱的量词（「100 **块**的」「500 **元**以上」）；
    ///  · **还** —— 「跟老王的账**还**欠我多少」里剪掉「欠我」之后剩下的那一个字。
    ///    ⚠️ 它正是 `kindMarkers` 碑上点名「这张表最危险的一个字」的那一个 ——
    ///    在**那里**它危险（裸收会把「还有多少」判成借贷档），在**这里**它安全
    ///    （这张表只回答「这个字算不算用户多说了一个词」，而它从来不是品类名）。
    /// ⚠️ 往这张表里加字**只会让残余闸更保守**（更少放行模型凭空填的分类），
    /// 而显式说出分类名那条路走的是 `mentionsAnyCategory`，一个字都不受影响 ——
    /// 所以这三个字的失败方向是「答一个更宽的问题」，屏幕上看得见。
    /// ⛔ 但别拿这条当许可证往里塞真名词：一个真品类字进了这张表，
    ///    「吃饭花了多少」那条语义推理的路就废了。
    /// ⭐ 2026-09-06 补两族（实跑打出来的，`qz-total-lastmonth-tail` / `qz-total-thisyear`）：
    ///  · **句末语气词**「啊呀吧嘛呗哦噢喔咯嘞哈」——「上个月总共花了多少钱**啊**」剪完只剩这一个字，
    ///    而它不在表里 ⇒ 残余闸判「用户多说了一个词」⇒ 模型凭空填的「餐饮」被放行 ⇒
    ///    一句最普通的问句被**静默过滤成餐饮合计**。语气词永远不是品类名，收它零风险；
    ///  · 「**现**」（「今年到**现**在花了多少」）—— 同一形状；
    ///  · 「**去**」「**从**」—— `placeMarkers` 里的两个介词（「在/去/从/跟」四个里只有两个在表上）。
    ///    「**借出去**的钱一共多少」剪掉「借出」之后剩一个「去」⇒ 模型凭空填的分类被放行
    ///    （本机 `--text` 实测拿到 `Dining`）。介词永远不是品类名。
    /// ⛔ 收词标准没变：一个真品类字（餐/饮/衣/食/住/行）进了这张表，
    ///    「吃饭花了多少」那条语义推理的路就废了。
    static let cjkFunctionCharacters: Set<Character> = Set(
        "钱的了呢吗我们都是在有些那这个和与把用共记账一下大概花得最少多几次笔以来上到底请问分类别单本么什怎又就也给帮看想知道说按算跟哪块元还啊呀吧嘛呗哦噢喔咯嘞哈现去从")

    /// 英文功能词。⚠️ **只收 ≥3 字母的**：归一化把空格删光了，按子串剪 `i`/`at`/`on`
    /// 这种两字母词会把 `dining` 剪成 `dnng`（真会发生）。短词留给下面的「字母数」阈值兜。
    static let latinFunctionWords: [String] = AssistantLexiconL10n.merge(base: [
        "how", "much", "many", "did", "does", "spend", "spent", "spending", "show", "tell",
        "what", "entries", "entry", "total", "category", "categories", "please", "logged",
        "log", "the", "most", "all", "and", "for", "with", "was", "were", "have", "has",
        "give", "about", "money", "cost", "costs", "far",
        // ⭐ 2026-09-06：`breakdown by category this month` 剪完只剩 `breakdown`（9 个字母）
        //   ⇒ 残余闸放行 ⇒ 模型凭空填的 `Shopping` 把一张分类饼**静默切成一格**
        //   （`qe-bycat-breakdown`）。下面这些都是「问句的架子」而不是品类名。
        "breakdown", "trend", "trends", "summary", "overview", "report",
        "purchases", "transactions", "payments", "receipts", "orders",
        "things", "stuff", "anything", "everything", "overall",
    ], AssistantLexiconL10n.qFunctionWords)

    /// ⭐ AW5 ㉟（2026-11-01，P3D-F07 同族）：**「花钱 / 开销 / 购买」那一族名词**（六语，单复数）—— 一张表两个读者（同 ㉚ 的 `scopeQuantifiers`）：
    ///  · `residualHasContent`：它们是「认得出来的东西」，⛔ 不是用户多说的一个词；
    ///  · `merchantInScopePosition`：中文「店名 + 的 + 这一族」也算 ⑲ 的尾巴位（修前只认「的账 / 的支出 / 的消费」）；
    ///    拉丁「范围词 + 这一族 + 店名」也算 ⑲ 的范围位（「toutes les dépenses Tesco」「todas as despesas Tesco」）。
    ///
    /// 病例（零模型探针，模型分类手填 Dining）：㉚ 剪掉范围词之后，「这个月所有星巴克的**消费**」「所有 Tesco 的**支出**上个月有多少」
    /// 「every Nando's **purchase** last month」「todas las **compras** de Tesco …」还剩这一个词 ⇒ 残余闸判「多说了一个词」⇒ Dining 放行 ⇒
    /// 答案被一个没人说过的分类静默切掉一刀（同 P3D-F07「这段时间没有账」那一族）；法 / 葡把名词放在店名前面
    /// （「toutes les dépenses Tesco」）时连店名都认不出来，店名本身于是成了「多说的那个词」。
    /// ⚠️ 中文**收整词**、⛔ 不往 `cjkFunctionCharacters` 里加单字：那张字表还是 `counterpartyPriorCJK` 切人名的边界
    ///    （「跟老**费**的账」里的「费」是姓），单字进去会把人名切断。
    /// ⚠️ 与 `activityFrameWordsCJK` 有交集（消费 / 支出 / 开销 / 花销 / 花费）但职能不同：那一张是口语类目先验的**白名单**
    ///    （多收一个词 = 多填一次分类），这一张是残余闸的**剪刀**（多收一个词 = 少放行一次模型的分类）。⛔ 别为了「一份」把两张并起来。
    /// ⛔ 收词标准：只收「花了钱 / 买了东西」这件事本身的名字，⛔ 不收能当类目的词（「话费」「车费」的类目在前面那个字上，剪掉「费用」照样剩下）。
    /// ⚠️ 已知代价（与英文 `purchases` 早就在 `latinFunctionWords` 里同一个取舍）：西葡的 compras 也可以指「购物」这件事本身 ——
    ///    「¿cuánto gasté en compras?」没点名账本里的分类时，模型给的「购物」类不再被放行 ⇒ 答全部花销（结果卡上不印分类那一行，看得见）。
    ///    ⚠️ 法 / 西 / 葡的**默认账本**里购物类就叫 Achats / Compras（`TransactionManager.defaultCategoryNames`）⇒ 在那几本账上这两个词
    ///    算「点名了分类」（`mentionsAnyCategory` 先放行，句里点到的那个类名照旧当过滤）—— 这笔代价与这一刀都够不着它们（零模型探针实测：修前修后同一个落点）。
    ///    ⛔ 德语的 Kauf / Käufe / Einkauf 没收：「Einkäufe」多半就是「买菜 / 购物」那个类目，`kauf` 按子串还会咬进 Kaufland。
    ///    ⛔ 德语介词 `bei` 也没收（「alle Ausgaben **bei** Tesco im letzten Monat」剪完剩 bei + im 五个字母，照旧放行）：能剪它的那张表
    ///    （`AssistantLexiconL10n.qFunctionWords` → `latinFunctionWords`）同时是拉丁对手方先验的停用表 —— 收了它，
    ///    「Bei还欠我多少」「how much does Bei owe me」就认不出叫 Bei 的人、答成所有人的欠款（零模型探针实测）。
    static let spendingNouns: [String] = [
        // zh
        "消费", "支出", "开支", "开销", "花销", "花费", "费用",
        // en
        "spending", "purchase", "purchases", "expense", "expenses",
        // fr
        "dépense", "dépenses", "depense", "depenses", "achat", "achats",
        // de
        "ausgabe", "ausgaben",
        // es / pt（gasto(s) / compra(s) 两门语言同形，只写一遍）
        "gasto", "gastos", "compra", "compras", "despesa", "despesas",
    ]

    /// **两个字母以内的英文功能词**（⚠️ 与上面那张表分开，因为它们**只能按整词剪**）。
    ///
    /// ⚠️⚠️ 上面那张表的碑写着「只收 ≥3 字母的：按子串剪 `i`/`at`/`on` 会把 `dining` 剪成 `dnng`」——
    /// 那条限制的真正来源是「剪在归一化串上」（空白已经没了，词边界不存在）。
    /// 这里换一条路：**剪在原文上、按词边界剪**（红线 §2-4，口径同
    /// `LedgerSentenceRules.occursAsWord(.strict)`），于是短词也能安全地剪掉。
    ///
    /// 实测病例：`how much did I spend on my Gym card last month` 剪掉时段/聚合/卡名之后
    /// 还剩 `i` + `on` + `my` = 5 个字母 ≥ 阈值 4 ⇒ 残余闸放行 ⇒ 模型凭空填的 `Health`
    /// 把「这张卡上花了多少」**静默过滤成「这张卡上花在医疗上的钱」**（`qe-account-spend`）。
    static let shortLatinFunctionWords: [String] = [
        "i", "a", "an", "at", "on", "in", "of", "to", "my", "me", "is", "it",
        "do", "so", "up", "or", "by", "us", "we", "be", "as", "if", "am",
    ]

    /// 把 `shortLatinFunctionWords` 从**原文**里按整词换成空格。
    ///
    /// ⚠️ 边界口径与 `LedgerSentenceRules.occursAsWord(.strict)` 逐字相同（字母与数字都破边界），
    /// ⛔ 别在这里另写一套「什么算一个词」：那正是本仓复发过五次的那一族缺陷。
    /// ⚠️ 只替换成**空格**、⛔ 不删标点 —— 后面还要靠归一化后的串去剪长标记词组
    /// （`haven't been paid back` 里的撇号得留着）。
    static func strippingShortLatinWords(_ utterance: String) -> String {
        var text = utterance
        for word in shortLatinFunctionWords {
            guard LedgerSentenceRules.occursAsWord(word, in: text) else { continue }
            var rebuilt = ""
            var cursor = text.startIndex
            while let found = text.range(of: word, options: [.caseInsensitive],
                                         range: cursor..<text.endIndex) {
                let beforeOK = found.lowerBound == text.startIndex
                    || !isWordCharacter(text[text.index(before: found.lowerBound)])
                let afterOK = found.upperBound == text.endIndex
                    || !isWordCharacter(text[found.upperBound])
                rebuilt += text[cursor..<found.lowerBound]
                rebuilt += (beforeOK && afterOK) ? " " : text[found]
                cursor = found.upperBound
            }
            rebuilt += text[cursor...]
            text = rebuilt
        }
        return text
    }

    /// 「这个字算不算词的一部分」——`.strict` 口径（字母与数字都算）。
    static func isWordCharacter(_ ch: Character) -> Bool { ch.isLetter || ch.isNumber }

    /// 剪完之后还剩多少字母才算「用户多说了一个词」。
    /// ⚠️ 4 是**校准值**：剪不干净的短渣（`iat` / `ii` / `eur`）都在 3 个字母以内，
    /// 而任何一个真的品类词（`dining` / `grocery`）都在 4 个以上。改它要重跑 P7。
    static let contentLetterThreshold = 4

    static func mentionsAnyCategory(_ utterance: String, _ categories: [String]) -> Bool {
        let text = AssistantRouterRules.normalize(utterance)
        return categories.contains {
            let needle = AssistantRouterRules.normalize($0)
            return !needle.isEmpty && text.contains(needle)
        }
    }

    /// 「跟老王的账」里的「老王」（R-M4）：借贷档的**对手方切段先验**。
    ///
    /// ⚠️ 判据保守到只认这一种形状 ——「跟」与其后**第一个**「的」之间那一段：
    ///  · 段长 1…10、不含数字、不含空白（人名/称呼的量级；一段十个字以上的「对手方」
    ///    多半是把半句话切了进来）；
    ///  · 判在**原文**上（归一化删了空白就切不出边界）。
    /// 失败方向：切不出 = merchant 空 = 答一个更宽的问题（结果卡上看得见）。
    static func counterpartyPrior(_ utterance: String) -> String? {
        guard let start = utterance.range(of: "跟") else { return nil }
        let tail = utterance[start.upperBound...]
        guard let end = tail.range(of: "的") else { return nil }
        let candidate = String(tail[tail.startIndex..<end.lowerBound])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard candidate.count >= 1, candidate.count <= 10,
              !candidate.contains(where: { $0.isNumber || $0.isWhitespace }) else { return nil }
        return candidate
    }

    /// 「老王还欠我多少」里的「老王」（2026-09-06）：**「X 欠我」形态**的对手方切段。
    ///
    /// ⚠️ 与上面那条同一条纪律 —— 借贷档的对手方在 `merchant` 格（R-M2 的有意例外），
    /// 而模型在这种句子上整格漏抽（`qz-loan-person-head` 实测 merchant 空 ⇒ 答成**所有人**的欠款）。
    /// 判据保守到只认「锚点前面紧挨着的 2…4 个非功能汉字」：
    ///  · 先跳过功能字（「老王**还**欠我」里的「还」）；
    ///  · 收够 2 个字才算数 ——「这个**月**还欠我」只收得到一个「月」⇒ 整条落空（正是想要的）；
    ///  · ⛔ 不跨数字、不跨标点、不跨空白。
    /// 失败方向：切不出 = merchant 空 = 答一个更宽的问题（结果卡上看得见）。
    /// ⭐ AW4 ㉕（2026-11-01，AW5-F06）：锚点前面紧挨着的**拉丁字母 / 数字名字**同样认
    ///   （「Person201还欠我多少」「Tom还欠我多少」，判据在 `latinCounterpartyBeforeAnchor`）——
    ///   修前上面那道 `!last.isASCII` 把中文句子里的拉丁名整个挡在外面 ⇒ 答成**所有人**的欠款、
    ///   过滤行一个人名都不印（part 3c 实拍的 W4-18.01 set-up）。中日韩那一支一个字没动、照旧先跑。
    static let counterpartyAnchorsCJK: [String] = ["欠我", "还我钱", "没还我"]

    static func counterpartyPriorCJK(_ utterance: String) -> String? {
        for anchor in counterpartyAnchorsCJK {
            guard let found = utterance.range(of: anchor) else { continue }
            let head = Array(utterance[utterance.startIndex..<found.lowerBound])
            var chars = head
            // ① 跳掉紧挨着锚点的功能字。
            while let last = chars.last, cjkFunctionCharacters.contains(last) { chars.removeLast() }
            // ② 往回收非功能字，最多 4 个。
            var name: [Character] = []
            while let last = chars.last, name.count < 4 {
                guard last.isLetter, !last.isASCII, !cjkFunctionCharacters.contains(last)
                else { break }
                name.insert(last, at: 0)
                chars.removeLast()
            }
            if name.count >= 2 { return String(name) }
            // ③ ⭐ AW4 ㉕：中日韩名切不出时，再看锚点前面是不是一个拉丁字母 / 数字的名字（碑在下面那个函数上）。
            if let latin = latinCounterpartyBeforeAnchor(head) { return latin }
        }
        return nil
    }

    /// 「Person201还欠我多少」里的「Person201」（AW4 ㉕，AW5-F06）：锚点前面那一整段**拉丁字母 / 数字**。
    ///
    /// ⭐ 与 AW3 ⑲（AW4-F02）同一族、同一条边界口径：**拉丁名两头过词边界**（这里收的是一整段 ——
    ///   往回收到第一个不是拉丁字母 / 数字 / 撇号的字为止，左边因此必然是边界），中日韩名照旧不加边界（上面那一支）。
    /// 收法：先跳过功能字（同上面那一支的 ①）与**空白**（「Tom 还欠我」是中英混排的常见写法 ——
    ///   ⚠️ 只有这一支跨空白，中日韩那一支照旧不跨）。
    /// 闸（每一条都是「宁可不填」的方向，失败落点同函数头那句：答一个更宽的问题，结果卡上看得见）：
    ///  · 首字必须是字母 ——「300还欠我多少」「300GBP还欠我」说的是金额，不是人；
    ///  · 2…20 个字符（同 `counterpartyPriorLatin` 那道长度闸）；
    ///  · 三个字母以内的全大写串不算 —— AA / GBP / EUR / USD / CNY 这一类缩写与币种码
    ///    （「AA的钱还欠我多少」问的是 AA 分摊那几笔，⛔ 不是一个叫 AA 的人）；
    ///  · 不是币种说法 —— 码与名字都算，判据整条走 `mentionsCurrency` × `currencyMentions` 那张人手选过的表
    ///    （gbp / pounds / quid / euros / rmb / yen …；⛔ 不用 `Locale` 的 ISO 全表：那张表里躺着 BOB / ALL / TOP，
    ///    碑在 `extraCurrencyMentions`）；
    ///  · 不是英文停用词 / 功能词（同 `counterpartyPriorLatin` 那两张表）。
    static func latinCounterpartyBeforeAnchor(_ head: [Character]) -> String? {
        var chars = head
        while let last = chars.last, last.isWhitespace || cjkFunctionCharacters.contains(last) {
            chars.removeLast()
        }
        var run: [Character] = []
        while let last = chars.last, last.isASCII, last.isLetter || last.isNumber || last == "'" {
            run.insert(last, at: 0)
            chars.removeLast()
        }
        // 撇号只许夹在中间（O'Brien）。
        while run.first == "'" { run.removeFirst() }
        while run.last == "'" { run.removeLast() }
        let candidate = String(run)
        guard let first = candidate.first, first.isLetter,
              candidate.count >= 2, candidate.count <= 20 else { return nil }
        if candidate.count <= 3, candidate.allSatisfy({ $0.isUppercase }) { return nil }
        let lowered = candidate.lowercased()
        guard !counterpartyStopWordsLatin.contains(lowered),
              !latinFunctionWords.contains(lowered),
              !currencyMentions.keys.contains(where: { mentionsCurrency($0, in: candidate) })
        else { return nil }
        return candidate
    }

    /// 英文半边的对手方（2026-09-06）：`how much does Tom owe me` / `Tom still owes me`。
    ///
    /// ⚠️⚠️ 判在**原文**上并按**词**切 —— 红线 §2-4：归一化把空白删光之后，
    /// `doestomowe` 里根本切不出 `tom`。
    /// ⛔ 停用词表里每一个都是「它出现在 owe 前面时这句话没点名任何人」
    ///（`who owes me` / `how much do I owe`），⛔ 别往里加真名词。
    static let counterpartyStopWordsLatin: Set<String> = [
        "i", "you", "he", "she", "they", "we", "who", "someone", "anyone", "people",
        "everyone", "everybody", "somebody", "does", "do", "did", "much", "many",
        "still", "yet", "me", "my", "and", "the", "that", "this", "how", "what",
        "total", "anybody", "else", "one", "all",
    ]

    /// 往回最多跳几个停用词（⚠️ 3 是校准值：`how much does Tom still owe me` 只需要跳 1 个；
    /// 放宽会把半句话之外的一个真名词拽进过滤维）。
    static let counterpartySkipLimit = 3

    static func counterpartyPriorLatin(_ utterance: String) -> String? {
        let words = utterance.split(whereSeparator: { !$0.isLetter && $0 != "'" }).map(String.init)
        guard let anchor = words.firstIndex(where: {
            ["owe", "owes", "owed"].contains($0.lowercased())
        }) else { return nil }
        var index = anchor - 1
        var skipped = 0
        while index >= 0, counterpartyStopWordsLatin.contains(words[index].lowercased()) {
            skipped += 1
            if skipped > counterpartySkipLimit { return nil }
            index -= 1
        }
        guard index >= 0 else { return nil }
        let candidate = words[index]
        guard candidate.count >= 2, candidate.count <= 20,
              !latinFunctionWords.contains(candidate.lowercased()) else { return nil }
        return candidate
    }

    /// 把认得出来的东西全剪掉之后，句子里还剩内容吗。
    static func hasContentBeyondMarkers(_ utterance: String,
                                        merchant: String? = nil,
                                        categories: [String] = [],
                                        /// ⭐⭐ **B3-04 补的那一族**（2026-09-02 波 3，评测台 P7 当场打出来的）：
                                        /// 「健身卡这个月花了多少」剪掉时段/聚合标记之后还剩「健身卡」——
                                        /// 那是**账户信号**，不是分类信号。不剪掉它，残余闸判
                                        /// 「用户多说了一个词」，于是模型凭空填的分类（实测 zh `娱乐` /
                                        /// en `Groceries`）被放行 ⇒ 一句按卡的求和被**静默过滤**成
                                        /// 「健身卡里花在娱乐上的钱」。
                                        /// ⚠️ 与 R-M4 补档位/结清、W3 补金额区间是**同一条**：
                                        /// 残余闸剪的是「这句话里我已经认出来的每一样东西」，
                                        /// 新加一维判据就要往这里加一族。
                                        account: String? = nil) -> Bool {
        if mentionsAnyCategory(utterance, categories) { return true }

        // ⭐⭐ 2026-09-06：**两趟都说「还剩内容」才算数**（⛔ 不是换一趟）。
        //   第二趟先在**原文**上按词边界剪掉短功能词（`i` / `on` / `my`，碑在
        //   `shortLatinFunctionWords`），第一趟是原样行为。两趟取**合取**的理由是纯结构的：
        //   短词一剪，多词标记就对不上了（`at least` 剪成 ` least`、`year to date` 剪成
        //   `year  date`），那些标记于是剪不掉、残渣反而变多 —— 单靠第二趟会比今天**更松**。
        //   合取保证这道闸只可能比今天**更保守**（更少放行模型凭空填的分类），
        //   而更保守的方向就是「答一个更宽的问题」，屏幕上看得见（碑见函数头）。
        return residualHasContent(utterance, merchant: merchant, account: account)
            && residualHasContent(strippingShortLatinWords(utterance),
                                  merchant: merchant, account: account)
    }

    /// 一趟残渣计算（`hasContentBeyondMarkers` 的内核，⛔ 别单独调用 ——
    /// 它不含「显式说出分类名就放行」那一行，也不含上面那条两趟合取）。
    static func residualHasContent(_ utterance: String,
                                   merchant: String? = nil,
                                   account: String? = nil) -> Bool {
        var text = AssistantRouterRules.normalize(utterance)
        // 长的先剪 —— 「近 12 个月」必须整条走掉，不能被「个月」先咬一口。
        var tokens: [String] = deltaBaselineClauses
        for entry in aggregateMarkers { tokens.append(contentsOf: entry.markers) }
        for entry in periodMarkers { tokens.append(contentsOf: entry.markers) }
        // ⭐ R-M4：档位与结清两维的标记也是「认得出来的东西」——「今年一共**充了**多少」
        //   剪掉时段/聚合标记后只剩「充了」，它是档位信号不是分类信号，
        //   不剪掉它，模型凭空填的分类（P7 实测 `q-topup-year` 拿到 `Dining`）会被放行。
        for entry in kindMarkers { tokens.append(contentsOf: entry.markers) }
        for entry in settleStateMarkers { tokens.append(contentsOf: entry.markers) }
        // ⭐ 2026-09-06：**排除词也是「认得出来的东西」**（新加一维判据就往这里加一族 ——
        //   函数头那条纪律的第 N 次执行）。`excluding expense claims, how much did I spend
        //   this month` 剪掉档位词与功能词之后还剩 `excluding` 九个字母 ⇒ 残余闸放行 ⇒
        //   模型凭空填的分类（本机 `--text` 实测拿到 `Dining`）把答案又静默切了一刀。
        tokens.append(contentsOf: kindExclusionMarkers)
        // ⭐⭐ W3：**金额区间的标记也是「认得出来的东西」**，⛔ 别漏掉这一族。
        //   评测台 P7 当场打出来的（`q-amount-above` 一族 6 句连着红）：
        //   「这个月**超过 50 的**有几笔」剪掉时段/聚合标记之后还剩「超过」两个汉字 ——
        //   而它们不在 `cjkFunctionCharacters` 里，于是残余闸判「用户多说了一个词」，
        //   模型凭空填的分类（实测 `购物` / `餐饮`）就此放行，答案被静默过滤掉一大半。
        //   ⚠️ 这与 R-M4 补档位/结清两族标记是**同一条**：残余闸剪的是「这句话里
        //   我已经认出来的每一样东西」，新加一维判据就要往这里加一族。
        tokens.append(contentsOf: amountLowerExclusiveMarkers)
        tokens.append(contentsOf: amountLowerInclusiveMarkers)
        tokens.append(contentsOf: amountUpperExclusiveMarkers)
        tokens.append(contentsOf: amountUpperInclusiveMarkers)
        tokens.append(contentsOf: amountSuffixLowerMarkers)
        tokens.append(contentsOf: amountSuffixUpperMarkers)
        tokens.append(contentsOf: amountBetweenHeads)
        tokens.append(contentsOf: amountBetweenTails)
        // ⭐ AW5 ㉚（P3D-F07，2026-11-01，D-44）：**⑲ 的范围词也是「认得出来的东西」**（新加一维判据就往这里加一族 ——
        //   函数头那条纪律的又一次执行：⑲ 教会了闸 ④ 认它，这道闸当时没跟上）。病例与表在 `scopeQuantifiers` 上。
        //   ⚠️ 只会让这道闸更保守（更少放行模型凭空填的分类）；说出分类名的句子走 `mentionsAnyCategory` 那一行，一个字不受影响。
        tokens.append(contentsOf: scopeQuantifiers)
        // ⭐ AW5 ㉟：「花钱 / 开销 / 购买」那一族名词同样是认得出来的东西（表与病例在 `spendingNouns`）。
        tokens.append(contentsOf: spendingNouns)
        if let merchant { tokens.append(merchant) }
        if let account { tokens.append(account) }
        tokens.append(contentsOf: latinFunctionWords)
        for token in tokens.map(AssistantRouterRules.normalize).sorted(by: { $0.count > $1.count })
        where !token.isEmpty {
            text = text.replacingOccurrences(of: token, with: " ")
        }

        var latinLetters = 0
        for ch in text {
            if ch.isLetter, ch.isASCII { latinLetters += 1; continue }
            // 非 ASCII 字母（中日韩）：只要有一个不是功能字，就算用户多说了一个词。
            if ch.isLetter, !cjkFunctionCharacters.contains(ch) { return true }
        }
        return latinLetters >= contentLetterThreshold
    }

    /// 币种码 → 用户可能写出来的说法（**除了码本身**）。
    ///
    /// ⚠️⚠️ 为什么币种也要一道「用户真的说了」的闸（P7 实测）：币种那一格是 anyOf，
    /// 而 anyOf **没有「不填」的偏置**（P2：没有有效信号时模型按排列位置选）——
    /// 26 句里有 11 句拿到了一个凭空来的 `currency=CNY`，而那会把一个正常问题的答案
    /// 静默过滤成 0。⛔ 别指望「Omit unless…」那句 prompt 顶得住，它顶不住。
    ///
    /// ⛔ `¥`/`￥` 刻意**不收**（CNY 与 JPY 共用它，猜错就是换了一支币种），
    /// 裸的「元」「块」也不收（那是量词不是币种）。
    /// ⚠️ 四语的说法（2026-08-19 R-Q）追加在各币种末尾。⛔ CNY/JPY 没补四语词 ——
    /// 那两支在法/德/西/葡里的写法（`yuan` / `yen`）与英文半边逐字相同，已经在表里。
    static let currencyMentions: [String: [String]] = [
        "GBP": AssistantLexiconL10n.merge(
            // ⚠️ 「镑」（2026-09-05）：域闸的 `currencyMarkersBase` 早有裸「镑」，这张表没有 ⇒
            //    「在 Tesco 买菜花了 12 镑」静默落回主币种 —— R-V 那块碑点名的坏方向。EUR 那一行早收了裸「欧」。
            base: ["£", "英镑", "镑", "pounds", "pound", "quid", "sterling"],
            AssistantLexiconL10n.qCurrencyGBP),
        "EUR": AssistantLexiconL10n.merge(
            base: ["€", "欧元", "欧", "euros", "euro"],
            AssistantLexiconL10n.qCurrencyEUR),
        "USD": AssistantLexiconL10n.merge(
            base: ["$", "美元", "美金", "美刀", "dollars", "dollar", "bucks"],
            AssistantLexiconL10n.qCurrencyUSD),
        "CNY": ["人民币", "rmb", "yuan"],
        "JPY": ["日元", "日圆", "yen"],
        "CHF": AssistantLexiconL10n.merge(
            base: ["瑞郎", "瑞士法郎", "法郎", "francs", "franc"],
            AssistantLexiconL10n.qCurrencyCHF),
    ].merging(extraCurrencyMentions) { a, _ in a }

    /// ⭐⭐ **第七支币种起（2026-09-02 波 3 · B3-07）——「在曼谷刷了 1200 泰铢」那一族。**
    ///
    /// ## 缺陷（补之前实跑）
    /// 记账链路认得出的币种 = **账本里出现过的那几支 ∪ 上面那六支**
    /// （`LedgerSentenceRules.detectableCurrencies`）。⇒ 一支**第一次出现**的币种
    /// 结构上说不出来：一个英国用户在曼谷打「1200 泰铢」，草稿静默落回主币种 GBP，
    /// 而屏幕上那一行写着 `£1,200.00` —— **记错一笔钱**，且列表里长得完全正常。
    ///
    /// ## 值域（⛔ 不是 ISO 全表，理由是本条最贵的一句）
    /// ⛔ **不用 `Locale` 的 ISO 全表**：那张表里躺着 `ALL`（阿尔巴尼亚列克）、
    /// `CUP`（古巴比索）、`BOB`、`TOP`、`ANG`、`GEL`、`MOP`…… 每一个都是英语里
    /// 一个普通的词，而这张表按**词**匹配 ⇒ 「3 cups of coffee 15」会被读成
    /// 三杯古巴比索。⇒ 收的是一张**人手选过的常用币种表**（下面这批 + 上面六支 = 33 支），
    /// 每一支都要么有货币符号、要么有一个只可能指它的名字。
    ///
    /// ## 消歧策略（三条，⛔ 缺一条这张表就会记错钱）
    /// ① **共用符号一律不收别名，只认 ISO 码本身**：
    ///    · `¥`/`￥` —— CNY 与 JPY 共用（这一条从 R-D 起就在，本批**一个字没松**）；
    ///    · `kr` —— SEK/NOK/DKK/ISK 四支共用 ⇒ 只收「swedish krona」这类**带国名的词组**；
    ///    · `$` —— 今天恒指 USD（AUD/CAD/HKD/SGD/NZD/TWD 只收带国名的词组），
    ///      ⛔ 别把 `A$`/`R$`/`NT$` 加进来：`currencyPrior` 是**先命中者赢**，
    ///      而 `$` 在 USD 那一行上早就命中了；
    ///    · `peso` —— 墨西哥/菲律宾/智利/哥伦比亚/阿根廷共用 ⇒ 同样只收带国名的词组。
    /// ② **与普通词同形的 ISO 码只认全大写写法**（`ambiguousCurrencyCodes`）。
    /// ③ **四语名一律不收**（与 CNY/JPY 那条同一条判据的延伸）：拉丁语系的币种名
    ///    是「形容词 + 货币通名」的词组（`couronne suédoise` / `schwedische Krone`），
    ///    而通名（`couronne` / `Krone` / `corona`）单独出现时句子完全可能与账本无关 ——
    ///    收词标准第二关（碑在 `AssistantRouter.domainLexiconBase`）在它们身上不成立。
    ///    ⇒ 这一批的四语用户走**ISO 码**那条路（欧陆键盘上 `THB` 与中文用户打的一样）。
    ///    ⭐ **例外：美元一族（AUD / CAD / NZD / HKD / SGD / TWD）的四语长名照收**（AW2.2，2026-10-31）。
    ///    ③ 挡的是「通名单独出现时句子可能与账本无关」，而美元的通名（dollars / Dollar / dólares）早就作为 USD 收在表里
    ///    （`AssistantLexiconL10n.qCurrencyUSD`）⇒ 不收长名的代价不是「不认币种」，是**认成美元**：修前「50 kanadische Dollar」
    ///    「20 dollars canadiens」「20 HK dollars」「20 aussie dollars」落成 USD 的可确认草稿。长名是通名带上国名的整个词组，
    ///    与 `swedish krona` 同一种只可能指它的写法；进表之后最长说法赢那条（`currencyShadowingSayings`）自动把夹在里面的美元词遮掉。
    ///    四语半边在 `AssistantLexiconL10n.qCurrencyAUD` 起那六块。⛔ 有歧义的写法一个不收（裸 kiwi / aussie、法语 au dollar
    ///    「indexé au dollar」指的是美元、魁北克的 piastre / piasse、单独的 NT / HK / CDN），名单在证据目录 `aw2-2-aliases-20261031`。
    ///
    /// ⚠️ 这一格**不影响查动词**：那一侧的候选来自 `recentCurrencies`（账本里真有的），
    /// 一支从没记过的币种本来就不该出现在「上个月泰铢花了多少」的答案里。
    static let extraCurrencyMentions: [String: [String]] = [
        "THB": ["泰铢", "฿", "baht"],
        "SEK": ["瑞典克朗", "swedish krona", "swedish kronor"],
        "NOK": ["挪威克朗", "norwegian krone", "norwegian kroner"],
        "DKK": ["丹麦克朗", "danish krone", "danish kroner"],
        "PLN": ["波兰兹罗提", "zloty", "złoty", "zł"],
        "CZK": ["捷克克朗", "koruna"],
        "HUF": ["匈牙利福林", "forint"],
        // ⭐ AW2.2（2026-10-31）：美元一族六支补名（碑在上面策略③的例外）。中英半边写在 base 里，四语半边在各自的词块；
        //   中文补的是正式全称（澳大利亚元 / 加拿大元）与常见别称（纽元 / 纽西兰元 / 新加坡币）；英文补的是口语与缩写
        //   （aussie / kiwi / Sing / NZ / HK / H.K. / NT / NTD）、另一种拼法（Hongkong / singaporean / taiwanese）与 bucks 那一档
        //   （只收 bucks 真有人这么说的三国：澳 / 加 / 新西兰）。
        "AUD": AssistantLexiconL10n.merge(
            base: ["澳元", "澳币", "澳大利亚元", "australian dollar", "australian dollars",
                   "aussie dollar", "aussie dollars", "aussie bucks", "australian bucks"],
            AssistantLexiconL10n.qCurrencyAUD),
        // ⭐ 2026-09-07：toonie（2 加元硬币）/ loonie（1 加元硬币）—— 只可能是加元；金额那一半在
        //   `LedgerSentenceRules.latinMoneyNouns`（「spent a toonie at timmies」实跑 amount=nil、currency=主币种）。
        "CAD": AssistantLexiconL10n.merge(
            base: ["加元", "加币", "加拿大元", "toonie", "toonies", "loonie", "loonies", "canadian dollar", "canadian dollars",
                   "canadian bucks"],
            AssistantLexiconL10n.qCurrencyCAD),
        "NZD": AssistantLexiconL10n.merge(
            base: ["纽币", "新西兰元", "纽元", "纽西兰元", "new zealand dollar", "new zealand dollars",
                   "nz dollar", "nz dollars", "kiwi dollar", "kiwi dollars", "kiwi bucks"],
            AssistantLexiconL10n.qCurrencyNZD),
        // ⚠️⚠️ ⛔ **「新币」刻意不收**（本机实读这张表时抓到的，⛔ 别顺手加回来）：
        //   中日韩说法按**子串**认，而「新**台币**」里正夹着它 —— 而候选是按 ISO 码
        //   字典序遍历的（SGD 排在 TWD 前面）⇒「1000 新台币」会被读成新加坡元。
        //   这与 `Asda` 夹着 `as`、`Europa` 夹着 `euro` 是**同一个坑**在中文上的形态。
        //   ⛔ 「新元」同理不收（AW2.2）：「买了全新元器件 200」「新元素」里夹着它。
        "SGD": AssistantLexiconL10n.merge(
            base: ["新加坡元", "新加坡币", "singapore dollar", "singapore dollars",
                   "singaporean dollar", "singaporean dollars", "sing dollar", "sing dollars"],
            AssistantLexiconL10n.qCurrencySGD),
        // ⭐ 2026-09-07 盲写 dev 批：「港纸」（粤语口语，「hk同客户饮茶 港纸380」实跑 currency 落回主币种）。
        //   ⚠️ 「蚊」刻意不收：港币 / 人民币 / 澳门元三支共用 ⇒ 与 ¥ 同一条裁定（只认钱、不认币种，
        //   碑在 `LedgerSentenceRules.cjkMoneyUnits`）。
        // ⚠️ `hongkong dollar` 连写那一式写在 base（英文也有这种拼法）：德语的「Hongkong Dollar」若写进词块，会被 `merge`
        //   当成 `hong kong dollar` 的重复删掉（去重按 `normalize` 删空白比，命中却按原样的空格比）。
        "HKD": AssistantLexiconL10n.merge(
            base: ["港币", "港元", "港纸", "hong kong dollar", "hong kong dollars", "hongkong dollar", "hongkong dollars",
                   "hk dollar", "hk dollars", "h.k. dollar", "h.k. dollars"],
            AssistantLexiconL10n.qCurrencyHKD),
        "KRW": ["韩元", "韩币", "₩", "korean won"],
        // ⚠️⚠️ 下面三支的拉丁别名**必须带国名**（2026-09-02 波 3 收账批订正 ——
        //   它们原来写的是裸的 `rupees` / `dirham` / `rand`，逐条违反上面策略③ 的
        //   同一条收词标准）：
        //    · `rupee` 同时是巴基斯坦/斯里兰卡/尼泊尔/毛里求斯的卢比（量级差 ~3 倍，
        //      一个在科伦坡的用户说「dinner 2500 rupees」会被记成印度卢比）；
        //    · `dirham` 同时是摩洛哥迪拉姆；
        //    · `rand` 逐字是德语的 Rand（边缘）。
        //   ⇒ 与同表的 `swedish krona` / `mexican peso` **逐字同款**的写法。
        //   CJK 半边不动（「印度卢比」「迪拉姆」「南非兰特」本来就带国名/唯一）。
        "INR": ["印度卢比", "₹", "indian rupee", "indian rupees"],
        "TRY": ["土耳其里拉", "₺", "turkish lira"],
        "ZAR": ["南非兰特", "south african rand"],
        "MXN": ["墨西哥比索", "mexican peso", "mexican pesos"],
        "BRL": ["巴西雷亚尔", "brazilian real", "brazilian reais"],
        "AED": ["迪拉姆", "uae dirham", "emirati dirham"],
        "ILS": ["以色列谢克尔", "₪", "shekel", "shekels"],
        "RUB": ["卢布", "₽", "rouble", "roubles", "ruble", "rubles"],
        // ⭐ AW2.2：修前只有中文两条 ⇒「20 taiwan dollars」落 USD（国名形容词闭集收着 taiwan，表里却没有 TWD 的英文名）。
        //   `ntd` 是台湾通行的缩写（ISO 码是 TWD），与 CNY 那一行的 `rmb` 同一档。
        "TWD": AssistantLexiconL10n.merge(
            base: ["新台币", "台币", "taiwan dollar", "taiwan dollars", "taiwanese dollar", "taiwanese dollars",
                   "nt dollar", "nt dollars", "ntd"],
            AssistantLexiconL10n.qCurrencyTWD),
        "MYR": ["马币", "林吉特", "ringgit"],
        "PHP": ["菲律宾比索", "philippine peso", "philippine pesos"],
        "IDR": ["印尼盾", "rupiah"],
        "VND": ["越南盾", "₫", "vietnamese dong"],
        "SAR": ["沙特里亚尔", "saudi riyal"],
    ]

    /// ⭐⭐ **与普通词同形的 ISO 码 —— 只认全大写写法**（2026-09-02 波 3 · B3-07）。
    ///
    /// 这张表按**词**匹配码本身（`currencyWordOccurs(code, …)`），而下面这四个码
    /// 逐个都是六语里的一个普通词：
    ///  · `TRY` = 英语的 try（"I'll try 20 of them"）；
    ///  · `ILS` = **法语的 ils**（"ils ont payé 20" —— 法语第三人称复数代词，
    ///    在一句关于账的法语句子里出现的概率极高）；
    ///  · `RUB` = 英语的 rub；
    ///  · `HUF` = 德语的 Huf（马蹄）。
    /// ⇒ 这四支**只在原话里写成全大写时**才算数（用户真要说一支币种的代码时写的就是
    /// 大写，那是 ISO 4217 的写法本身）。⛔ 别把这条豁免推广到别的码：
    /// 其余 29 支没有一支与六语里的常用词同形，而这条规则每多一支就多一次
    /// 「小写写的币种码读不出来」。
    ///
    /// ⚠️ 别名那一半**不受这条规则约束**（`turkish lira` / `shekel` / `卢布` 与任何
    /// 普通词都不同形）—— 判据只挡码本身。
    static let ambiguousCurrencyCodes: Set<String> = ["TRY", "ILS", "RUB", "HUF"]

    /// ⭐ **只有贴着一个数才算币种的口语字**（2026-09-07 盲写 dev 批）。病例「aws扣了1,203.5刀」实跑
    /// currency=主币种 —— 「刀」= 美元是中文互联网最常见的美元说法，而它进不了上面那张表：那张表对
    /// 中日韩说法按**子串**认，裸「刀」会把「刀削面 15」「买了把菜刀 30」整笔记成美元（记错币种 = 记错
    /// 一笔钱，`LedgerSentenceRules.currencyPrior` 的碑）。⇒ 判据是**形状**：数码或中文数词 + 至多空白 +
    /// 该字（「1200刀」「1,203.5刀」「三百刀」「80 刀」）。
    /// ⚠️ 单独一个「一」不算数（「帮我砍一刀」「一刀切」是习语，不是一美元 —— 补之前「帮我砍一刀」
    ///    本机实跑已被读成一笔 ¥1，同一条护栏写在 `LedgerSentenceRules.amountCandidates` 的数词半边）。
    /// ⛔ 别把「蚊」放进来：它不指向任何一支币种（碑在 HKD 那一行）。
    static let numberBoundCurrencyMentions: [String: [String]] = ["USD": ["刀"]]

    /// 「数 + 该字」在原话里出现过吗（碑在 `numberBoundCurrencyMentions`）。
    static func numberBoundCurrencyOccurs(for code: String, in utterance: String) -> Bool {
        guard let marks = numberBoundCurrencyMentions[code] else { return false }
        for mark in marks {
            let pattern = "(?<=[\\d两三四五六七八九十百千万])\\s*" + NSRegularExpression.escapedPattern(for: mark)
            if utterance.icuRange(of: pattern, options: .regularExpression) != nil { return true }
        }
        return false
    }

    /// 币种表里的**中日韩说法**（港币 / 港纸 / 泰铢 / 新台币…）：一支币种的名字天然也是「钱的单位」
    /// （`LedgerSentenceRules.cjkMoneyUnitsAll` 拿它补中文数词那一半：「五十港元」此前读不出）。
    /// 长的在前：「新台币」先于「台币」被咬掉。
    static let cjkCurrencyAliases: [String] = Array(Set(currencyMentions.values.flatMap { $0 }
        .filter { $0.first.map { !$0.isASCII && $0.isLetter } ?? false }))
        .sorted { $0.count != $1.count ? $0.count > $1.count : $0 < $1 }

    /// 币种表里的**拉丁说法**（小写）：两段式金额「3 pound 60」中间那个词、英文数词后面那个词都拿它认
    /// （`LedgerSentenceRules.amountCandidates`）。⚠️ 只收全字母（带空格的多词说法也在，符号与 ISO 码不在）。
    static let latinCurrencyWords: Set<String> = Set(currencyMentions.values.flatMap { $0 }
        .filter { $0.first?.isASCII == true && $0.allSatisfy { $0.isLetter || $0 == " " } }
        .map { $0.lowercased() })

    /// ⭐⭐ **AW2.1（2026-10-31）：最长的说法赢 —— 一个币种说法整个落在另一支币种更长的名字里，那一段就不算这支币种。**
    ///
    /// 病例：「20 australian dollars」在账本用过美元（USD 排进运行时候选）时记成 **USD 20**。记账那一格是「候选按序、先命中者赢」
    /// （`LedgerSentenceRules.currencyPrior`），而 USD 的 `dollars` 也贴着这一笔的数（中间那个 `australian` 恰好在国名形容词闭集里，
    /// `LedgerSentenceRules.currencyNationalityPattern`），于是先于 AUD 的 `australian dollars` 命中。账本里没有美元时 AUD 按字典序先到、
    /// 落点碰巧对 —— 所以只在「用过美元」的账本上复现。查询那一格同病：两支都算「说了」⇒「恰好一支」不成立，币种维落回模型那一格。
    ///
    /// ⇒ 判在**说法这一层**：这支币种的某个说法（码 / 词 / 符号）若整个落在**另一支**币种更长的说法里（`dollars` ⊂ `australian dollars`），
    /// 那一段对这支币种来说不存在 —— 先遮掉（`maskingShadowedSayings`），再照旧判「说了没有 / 贴没贴着数」。
    /// ⚠️ 只遮**真的写出来的**那一段长名（拉丁说法过词边界，口径同 `currencyWordOccurs`）：同一句里别处独立说的那一支照旧算
    ///   （「20 australian dollars and 5 US dollars」两支都在 ⇒ 照旧按候选顺序 —— 那句本来就是两笔钱）。
    /// ⚠️ 账本用过哪几支（候选顺序）只在**同样具体**的说法之间断胜负：被长名吞掉的那一支压根不进比较。
    /// 今天的表里只有一组跨币种包含：USD 的 `dollar(s)` / `dólar(es)` / `dolar(es)` / `bucks` ⊂ AUD / CAD / NZD / HKD / SGD / TWD 的长名
    /// （AW2.1 时只有五种英文名、单复数共 10 条；AW2.2 补了英法德西葡的写法；AW3 ⑪ 给美元补了西葡单数 `dólar / dolar` 之后，
    /// 西葡的单数长名（`dólar australiano` / `dolar de hong kong` …共 22 条）也进了这一组 —— 逐条由 `AW21CurrencyLongestSayingTests.shadowTableIsTheDollarFamilies` 钉着）；
    /// 中日韩说法、四语 CHF 词组（`francs suisses` ⊃ `francs`）的长短两档同属一支，遮不遮落点都一样。表是现算的：往表里加一个长名
    /// （例如 `dólares canadienses`），它自动压过 `dólares`。
    /// ⚠️ 管不到表里没有的长名：AW2.2 只补「只可能指一支」的写法；刻意不收的（碑在 `extraCurrencyMentions` 策略③的例外）照旧按表里已有的
    ///   说法读 —— 夹着 dollar 的就还是 USD（法语「au dollar」本来就指美元）。
    static let currencyShadowingSayings: [String: [String]] = {
        var out: [String: [String]] = [:]
        for (code, aliases) in currencyMentions {
            let own = ([code] + aliases).filter { !$0.isEmpty }
            var shadows: Set<String> = []
            for (other, longerSayings) in currencyMentions where other != code {
                for longer in longerSayings where own.contains(where: {
                    $0.count < longer.count && LedgerSentenceRules.occursAsWord($0, in: longer, boundary: .latinLetters)
                }) {
                    shadows.insert(longer)
                }
            }
            // 长的在前：同一处先被最长的那一条整段遮掉。
            if !shadows.isEmpty { out[code] = shadows.sorted { $0.count != $1.count ? $0.count > $1.count : $0 < $1 } }
        }
        return out
    }()

    /// `currencyShadowingSayings` 每一支一条预编译的正则（拉丁说法两侧不贴 ASCII 字母，同 `LedgerWordBoundary.latinLetters`）。
    private static let currencyShadowRegexes: [String: NSRegularExpression] = currencyShadowingSayings.compactMapValues { sayings in
        let alternatives = sayings.map { (saying: String) -> String in
            let escaped = NSRegularExpression.escapedPattern(for: saying)
            return saying.contains { $0.isASCII && $0.isLetter } ? #"(?<![A-Za-z])"# + escaped + #"(?![A-Za-z])"# : escaped
        }
        return try? NSRegularExpression(pattern: "(?:" + alternatives.joined(separator: "|") + ")", options: [.caseInsensitive])
    }

    /// 把 `code` 被别的币种长名吞掉的那几段遮掉（碑在 `currencyShadowingSayings`）；没有可遮的 ⇒ 原样返回。
    /// 遮成等长的「·」：不是字母也不是数字，词边界与「贴着数」两道判据都把它当空隙（同 `LedgerSentenceRules.brandEuroMasked`）。
    static func maskingShadowedSayings(of code: String, in text: String) -> String {
        guard let regex = currencyShadowRegexes[code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()] else { return text }
        let hits = regex.matches(in: text, range: NSRange(location: 0, length: (text as NSString).length))
        guard !hits.isEmpty else { return text }
        let masked = NSMutableString(string: text)
        for hit in hits.reversed() {
            masked.replaceCharacters(in: hit.range, with: String(repeating: "·", count: hit.range.length))
        }
        return masked as String
    }

    /// 用户在这句话里真的提到这支币种了吗（码本身，或上表里的说法）。
    ///
    /// ⭐⭐ **字母型的币种说法要过词边界**（2026-08-19 R-V 补，多笔探针 round2 §7-② 打出来的）。
    /// 病例是「**Franco Manca 22**」（伦敦的披萨店）：`normalize` 删掉空白之后
    /// `francomanca22` 里夹着 `franc` ⇒ 这一笔被静默记成**瑞士法郎**。
    /// ⚠️ 这与 `Asda` 夹着 `as`、`laptop upgrade` 夹着 `top up`、`Europa 2024` 夹着 `euro`
    /// 是**同一个坑**（R-Q 在域闸上修过一次，见 `AssistantRouterRules.currencyMarkerHit`）——
    /// 那一轮只修了路由那半，**这张表一直没修**。本机同一趟扫出的还有两种，⚠️ **只有前一种是同族**
    /// （2026-10-18 订正：原句把两种一起叫「同族」）：
    /// · **子串**（词边界修得掉，本修法管的就是它）：`Eurospar`→EUR、`Poundland`→GBP，
    ///   以及 R-Q 碑上点名过、当时只在路由侧修掉的 `3 liquid ounces`→GBP；
    /// · **整词相同**（词边界帮不上，那是真歧义、不是子串）：`Dollar Tree`→USD、`Yen Sushi`→JPY、
    ///   `Franken Bar`→CHF —— ⛔ **刻意不修**（2026-08-19 R-V 裁定，原文在归档
    ///   `docs/archive/project-s7-history-2026-10-18.md` 的 §7-61）：落点是「币种猜错、金额对」，
    ///   确认表单上那一格用户可改；要修得有一张商户词表，或改成「币种词必须贴着数字」——
    ///   后者会当场判掉「这个月 EUR 花了多少」（P7 的 `q-currency`）。⛔ 别顺手加。
    ///   2026-10-18 `scripts/ailab/trace/run.sh --no-model`（主币种 GBP）复跑仍是这个落点：
    ///   `Dollar Tree 5` → USD、`Yen Sushi 12` → JPY、`Franken Bar 9` → CHF；
    ///   `Eurospar 4` / `Franco Manca 22` 落主币种（证据在 round2 comments 单元目录 `trace/`）。
    /// ⚠️ 在**记账**链路上代价比查询链路重一档：查错币种是答案被静默过滤，
    /// 记错币种是**账本里多了一笔别的钱**（`LedgerSentenceRules.currencyPrior` 的碑）。
    static func mentionsCurrency(_ code: String, in utterance: String) -> Bool {
        let clean = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return false }
        // ⭐ AW2.1：落在别的币种长名里的那一段先遮掉 ——「australian dollars」里那个 dollars ⛔ 不算美元（碑在 `currencyShadowingSayings`）。
        let utterance = maskingShadowedSayings(of: clean, in: utterance)
        // ⭐ B3-07：与普通词同形的四个码只认**全大写**写法（碑在 `ambiguousCurrencyCodes`）。
        //   ⚠️ 判在**原话**上（⛔ 不是归一化串：`normalize` 只删空白、不改大小写，
        //   但 `currencyWordOccurs` 内部会 lowercase 两侧 —— 大小写这一维只有在这里才看得见）。
        if ambiguousCurrencyCodes.contains(clean.uppercased()) {
            guard utteranceHasUppercaseCode(clean.uppercased(), in: utterance) else {
                // 码本身不算数，别名照旧（「土耳其里拉」与 try 不同形）。
                guard let aliases = currencyMentions[clean.uppercased()] else { return false }
                return aliases.contains { currencyWordOccurs($0, in: utterance) }
            }
            return true
        }
        if currencyWordOccurs(clean, in: utterance) { return true }
        if let aliases = currencyMentions[clean.uppercased()],
           aliases.contains(where: { currencyWordOccurs($0, in: utterance) }) { return true }
        // ⭐ 2026-09-07：贴着数才算的口语字（「1200刀」），碑在 `numberBoundCurrencyMentions`。
        return numberBoundCurrencyOccurs(for: clean.uppercased(), in: utterance)
    }

    /// 原话里**逐字大写**地出现过这个码吗（词边界口径与 `currencyWordOccurs` 同一份）。
    /// ⭐ 只有 `ambiguousCurrencyCodes` 那四支走这条路。
    static func utteranceHasUppercaseCode(_ code: String, in utterance: String) -> Bool {
        guard utterance.contains(code) else { return false }
        // 词边界：两侧不许贴 ASCII 字母（`.latinLetters` 口径 —— `12.40TRY` 要认得出）。
        var cursor = utterance.startIndex
        while let found = utterance.range(of: code, range: cursor..<utterance.endIndex) {
            let beforeOK = found.lowerBound == utterance.startIndex
                || !(utterance[utterance.index(before: found.lowerBound)].isLetter
                     && utterance[utterance.index(before: found.lowerBound)].isASCII)
            let afterOK = found.upperBound == utterance.endIndex
                || !(utterance[found.upperBound].isLetter && utterance[found.upperBound].isASCII)
            if beforeOK && afterOK { return true }
            cursor = utterance.index(after: found.lowerBound)
            if cursor >= utterance.endIndex { break }
        }
        return false
    }

    /// 一个币种说法（ISO 码或上表里的词）是不是**作为一个词**出现在原话里。
    ///
    /// ⚠️ 判据整条委托 `LedgerSentenceRules.occursAsWord`，⛔ 别在这里另抄一份词边界
    /// （全 App 第三处引用同一份，前两处是商户闸与 `currencyMarkerHit`）。
    /// 分档由那个函数自己完成：符号（`£`/`€`/`¥`）与中日韩说法（人民币/瑞郎）**按子串**，
    /// 拉丁词按整词；口径取 `.latinLetters`（数字与汉字都算边界，理由在那个枚举上）。
    static func currencyWordOccurs(_ word: String, in utterance: String) -> Bool {
        LedgerSentenceRules.occursAsWord(word, in: utterance, boundary: .latinLetters)
    }

    /// `tail`（一个数字**后面**紧跟的那一段，已 trim + lowercase）是不是**以一个币种说法开头**。
    ///
    /// ⭐ 只有一个调用点：`LedgerSentenceRules.amountTokens` 的量词闸（那里有完整的碑）。
    /// 它回答的是「数字后面那个字到底是量词还是钱的记号」——「26 **人民币**」的「人」是钱，
    /// 「3 **个人**」的「个」不是。
    /// ⚠️ 拉丁词仍要过字母边界：`3 pounds` 是钱，`3 poundstone road` 不是。
    static func startsWithCurrencyWord(_ tail: String) -> Bool {
        guard !tail.isEmpty else { return false }
        for (code, aliases) in currencyMentions {
            // ⭐ B3-07：与普通词同形的那四个码在这里**不参与**（`tail` 已经被调用方
            //   lowercase 过，大小写这一维在这一层结构上看不见）——⛔ 别让「买了 3 个 rub…」
            //   这种句子靠一个码的巧合把量词那道防线撬开。别名照旧参加。
            let words = ambiguousCurrencyCodes.contains(code) ? aliases : [code] + aliases
            for word in words.map({ $0.lowercased() }) where !word.isEmpty {
                guard tail.hasPrefix(word) else { continue }
                // 拉丁词：后面不许再接一个 ASCII 字母（同 `currencyWordOccurs` 的边界口径）。
                let isLatinWord = word.contains { $0.isASCII && $0.isLetter }
                if isLatinWord, let next = tail.dropFirst(word.count).first,
                   next.isLetter, next.isASCII {
                    continue
                }
                return true
            }
        }
        return false
    }

    /// 词表命中才算数（anyOf 保证了模型只能吐候选里的串，但「只可能」不是判据 ——
    /// 同 `AssistantRouter.pickOne` 里那句「代码侧再验一次」）。
    static func picked(_ raw: String?, from vocabulary: [String]) -> String? {
        guard let raw else { return nil }
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return nil }
        if let exact = vocabulary.first(where: { $0 == clean }) { return exact }
        // 大小写/空白差异容忍一档（币种码尤其常见：`gbp` vs `GBP`）。
        let needle = AssistantRouterRules.normalize(clean)
        return vocabulary.first { AssistantRouterRules.normalize($0) == needle }
    }

    // MARK: 4.3c 口语类目 → 分类（B097 ③，2026-10-19 assistant-1）

    /// ⭐⭐ **查询那一格的分类代码先验：口语里的活动词 → 账本里那个播种分类**。
    ///
    /// 病例（现行 AFM 3 golden `scripts/ailab/golden/P7.txt` 三条 FAIL，宿主 Core Advanced 档；`afm3-adapt-fix-2026-09-22.md` §4「分类漏读」）：
    /// 「这个月吃饭花了多少」（q-total-dining）、「上个月坐车花了多少」（q-cat-transport）、「上个月打车花了多少」（q-kind-neg-taxi）——
    /// 模型把 `category` 整格留空 ⇒ 答成**全部分类**的合计（卡上没有过滤行，数字看起来完全正常）。AFM 2 时这三句是对的。
    /// ⇒ 一张**不进模型**的小表（⛔ 不碰 schema / anyOf 词表）：活动词 → 播种分类的「槽位」（餐饮 / 交通 / 医疗），
    ///    运行时只落到**账本里真有**的那个名字上。⚠️ 这张表与 `LedgerEditRules.colloquialCategoryAliases`（改动词「改成 X」那一格）
    ///    问的不是同一个问题：那张答「目标是哪个分类」，这张答「问的是哪一桶」—— 分开放，收词各自对着自己的病例。
    /// 「证据不明就不填」六条（每一条都有反例读者，`QueryActivityCategoryTests`；第 ⑥ 条并列连词写在 `activityCategoryPrior` 里）：
    ///  ① 句里**点了商户或卡**（「上个月在 Uber 打车花了多少」「地铁卡上个月花了多少」—— 后一句的「地铁」夹在卡名里）⇒ 不填
    ///     （那一维已经够窄；再加一维分类可能把记在别的分类下的账静默砍掉）；
    ///  ② 命中**两个槽位**（「吃饭和打车一共多少」）⇒ 不填（⛔ 别挑一个）；
    ///  ③ 活动词前面有**排除**说法（「除了吃饭花了多少」「not counting taxis」「sauf les taxis」）⇒ 不填（那是要把这一桶去掉）；
    ///  ④ 槽位在运行时对上**不止一个**名字（账本里同时有「交通」和「Transport」）时，只有活动词本身属于某一门语言、而那门语言的
    ///     播种名正好在名单里才填（「打车」⇒「交通」）；跨语言同形的词（taxi / bus / metro）⇒ 不填；对不上任何名字 ⇒ 不填；
    ///  ⑤ 「按分类」的聚合（`.byCategory`）⇒ 不填（问的就是各分类，加一维过滤答非所问）。
    /// ⚠️ 只收**不横跨**的活动词：「吃的 / food / coffee / lunch」可以是餐饮也可以是日用 / 超市 ⇒ ⛔ 不收（交给模型，与改动词那张表的英文半边同一条理由）。
    /// ⚠️ 失败方向：填错 = 卡上多一行「分类：交通」、数字只算那一桶（看得见，再问一句就好）；不填 = 模型那一格（今天的落点）。
    static let activityCategorySlots: [(slot: String, seeds: [String])] = [
        // ⚠️ 播种名：v7 账本的默认店是规范英文名（`DefaultShops`：Food / Travel …），1.0 的六语播种名留着给旧账本 / 用户自己开的同名店
        //    （`seedSlotsMirrorDefaults` 那条对拍测试随 1.0 播种一起删了 —— T-NOTES ⑤-3，总控 11-09 补 Food / Travel）。
        ("dining", ["Food", "餐饮", "Dining", "Restaurants", "Restaurant", "Restaurantes"]),
        ("transport", ["Travel", "交通", "Transport", "Transports", "Verkehr", "Transporte", "Transportes"]),
        // 医疗不是播种分类：只在账本里真有一个叫「医疗」的分类时才落（同改动词那张表的 `("看病", "医疗")`）。
        ("medical", ["医疗"]),
    ]

    /// 活动词 → 槽位（中英两半；四语在 `AssistantLexiconL10n.qActivityDining` / `qActivityTransport`）。
    static let activityCategoryAliasesBase: [(word: String, slot: String, lang: String)] = [
        ("吃饭", "dining", "zh"), ("吃喝", "dining", "zh"), ("下馆子", "dining", "zh"), ("聚餐", "dining", "zh"),
        ("外卖", "dining", "zh"),
        ("坐车", "transport", "zh"), ("打车", "transport", "zh"), ("打的", "transport", "zh"), ("坐地铁", "transport", "zh"),
        ("坐公交", "transport", "zh"), ("坐出租", "transport", "zh"), ("打出租", "transport", "zh"), ("地铁", "transport", "zh"),
        ("公交", "transport", "zh"), ("出租车", "transport", "zh"), ("网约车", "transport", "zh"), ("火车票", "transport", "zh"),
        ("高铁票", "transport", "zh"), ("车费", "transport", "zh"),
        ("看病", "medical", "zh"), ("买药", "medical", "zh"),
        ("eating out", "dining", "en"), ("dining out", "dining", "en"), ("takeaway", "dining", "en"),
        ("takeaways", "dining", "en"), ("takeout", "dining", "en"), ("takeouts", "dining", "en"),
        ("restaurants", "dining", "en"), ("restaurant", "dining", "en"),
        ("taxi", "transport", "en"), ("taxis", "transport", "en"), ("cab", "transport", "en"), ("cabs", "transport", "en"),
        ("bus", "transport", "en"), ("buses", "transport", "en"), ("bus fare", "transport", "en"), ("bus fares", "transport", "en"),
        ("train", "transport", "en"), ("trains", "transport", "en"), ("train tickets", "transport", "en"),
        ("the tube", "transport", "en"), ("subway", "transport", "en"), ("metro", "transport", "en"),
        ("public transport", "transport", "en"),
    ]

    /// 合成表：中英基表 + 四语词块（语言按词块的格子记）；同一个词出现在两门语言里 ⇒ 记成跨语言（`lang == nil`，碑 ④）。
    static let activityCategoryAliases: [(word: String, slot: String, lang: String?)] = {
        var raw: [(String, String, String)] = activityCategoryAliasesBase.map { ($0.word, $0.slot, $0.lang) }
        for (slot, block) in [("dining", AssistantLexiconL10n.qActivityDining), ("transport", AssistantLexiconL10n.qActivityTransport)] {
            for lang in AssistantLexiconLanguage.allCases {
                for word in block.words(lang) { raw.append((word, slot, lang.rawValue)) }
            }
        }
        var langs: [String: Set<String>] = [:]
        for (word, _, lang) in raw { langs[AssistantRouterRules.normalize(word), default: []].insert(lang) }
        var seen = Set<String>()
        var out: [(word: String, slot: String, lang: String?)] = []
        for (word, slot, lang) in raw {
            let key = AssistantRouterRules.normalize(word)
            guard seen.insert(key).inserted else { continue }
            out.append((word, slot, (langs[key]?.count ?? 0) > 1 ? nil : lang))
        }
        return out
    }()

    /// 槽位的播种名属于哪门语言（④ 的同语言优先用）。
    static func activitySeedLanguage(_ name: String) -> String? {
        switch name {
        case "餐饮", "交通", "医疗": return "zh"
        case "Dining", "Transport", "Food", "Travel": return "en"   // Food / Travel = v7 默认店的规范名（T-NOTES ⑤-3）
        case "Restaurants", "Transports": return "fr"
        case "Restaurant", "Verkehr": return "de"
        case "Transporte": return "es"
        case "Transportes": return "pt"
        default: return nil   // 「Restaurantes」es / pt 同形 ⇒ 不归任何一门
        }
    }

    /// 排除说法（③）：`kindExclusionMarkers` 那一份 + 中文「以外 / 之外 / 除外」+ 英文「not including / excluded …」+ 四语 `qActivityExclusions`。
    /// ⭐ 审查修补（同日）：句里**任何位置**有排除说法就不填。第二稿只看活动词**前面**的窗口 ——「这个月吃饭以外花了多少」
    ///    「上个月打车之外还花了多少」「how much did I spend this month not including eating out」「this month's spending, takeaways excluded」
    ///    排除词在活动词后面 / 表里没有，被答成那一桶本身（cat=餐饮 / 交通 / Dining，**问法反转**，卡上印着分类行、数字与问法正好相反 —— 宪章⑨）。
    ///    整句看是最保守的口径：判多 = 交回模型那一格（今天的落点）。
    static let activityExclusionMarkers: [String] = AssistantLexiconL10n.merge(
        base: kindExclusionMarkers + ["除去", "除开", "扣除", "刨去", "刨除", "不计", "不包含", "以外", "之外", "除外",
                                      "besides", "without", "minus", "not including", "excluded", "exclude", "aside from",
                                      "except for", "save for", "outside of",
                                      // ⭐ 审查修补第二遍（带模型量出来的，同日）：后置的排除说法（「takeaways not included」第三稿被答成 Dining）。
                                      "not included", "not counted", "left out", "excepted"],
        AssistantLexiconL10n.qActivityExclusions)

    /// 并列 / 选择连词（⑥）。拉丁那一半按整词认（`occursAsWord`）。
    static let activityConjunctionsCJK: [String] = ["和", "跟", "与", "及", "以及", "还有", "加上", "或者", "或"]
    static let activityConjunctionsLatin: [String] = ["and", "or", "plus", "as well as", "&", "et", "ou", "und", "oder", "sowie",
                                                      "y", "e"]   // ⛔ 不收 es「o」：它也是葡语冠词

    /// ⭐⭐ **第三轮审查修补（2026-10-20）：整句白名单 —— 去掉活动词之后，句子里只许剩「问数的框架词 + 时段」**（读者 `activityCategoryPrior`）。
    ///
    /// 前两稿的判据是「活动词命中 + 一张排除词表 + 一张并列连词表」，审查独立反例面（`docs/validation/release-followup-2026-10-11/round2-2026-10-18/assistant-1/review-fix-r3/named.md` 的 `rv-qc1` / `rv-qc3` 组，零模型）与带模型实跑
    /// （`docs/validation/release-followup-2026-10-11/round2-2026-10-18/assistant-1/review-fix-r3/model/reports/rev3-m4.md`：改前模型把这一格留空）证明两张表天生漏族 —— 漏掉的每一句都被答成**被排除的那一桶本身**（问法反转，宪章⑨）：
    /// 「how much this month ignoring takeaways」「bar takeaways」「excl. takeaways」「less takeaways」「这个月抛开外卖花了多少」「撇开打车」「不看外卖」
    /// 「外卖先不管」「扣掉打车」「减去吃饭」⇒ 餐饮 / 交通 / Dining；并列与比较「这个月外卖、超市一共花了多少」「外卖/超市」「takeaways + groceries」
    /// 「how much more on takeaways than groceries」⇒ 只剩一桶。
    /// ⇒ 不再列「哪些词让它不填」，改成列「只有这些词时才填」：把命中的活动词剪掉，再剪掉问数的框架词与时段词（中文按子串、长的先剪；
    ///    拉丁按整词，`activityFrameWordsLatin` 六语一张并集表），**剩下的必须是空的**。剩下任何一个词（抛开 / 以外 / 超市 / ignoring / bar / than /
    ///    sans / ohne / menos / tirando / 2 / Uber …）⇒ 不填，交回模型那一格（今天的落点）。
    /// ⚠️ 失败方向：白名单漏 = 不填（模型那一格，04e0da2c 的落点）；白名单错 = 一张多了「分类」行的查询卡（看得见）——
    ///    所以框架词表⛔ 不收任何会改变「问哪一桶」的词（except / other / more / only / just / 以外 / 除了 / 不算 / 也 / 还 …）。
    static let activityFrameWordsCJK: [String] = [
        "上上个月", "这个月", "上个月", "本月", "这月", "上月", "当月", "今天", "昨天", "前天", "这周", "上周", "本周", "这星期", "上星期",
        "这个星期", "上个星期", "这礼拜", "上礼拜", "今年", "去年", "前年", "到目前为止", "目前为止", "一共", "总共", "总计", "合计", "加起来",
        "花了", "花掉", "用了", "用掉", "消费了", "消费", "开销", "支出", "花销", "花费", "多少块钱", "多少钱", "多少块", "多少", "几块钱", "几块",
        "一下", "帮我", "给我", "看看", "查查", "查一下", "查下", "算算", "告诉我", "请问", "我们", "共", "花", "用", "钱",
        "大概", "大约", "差不多", "到底", "究竟", "哈哈", "我", "在", "上", "的", "了", "是", "有", "呢", "啊", "呀", "吧", "吗", "嘛", "请",
        "哈", "哇", "唉", "哦", "喔", "嗯",
        // 「出去吃饭 / 在外面吃饭」的出去 / 外面（反例面 qc-zh-002「上个月出去吃饭一共多少钱」）—— 不改「问哪一桶」。
        "在外面", "外面", "出去",
        // 差额问句里比的是**时段**（「这个月打车花得比上个月多吗」）—— 比 / 得 / 多 / 更 ⛔ 不改「问哪一桶」；比的若是另一桶（「外卖比超市多吗」），
        // 「超市」本身剩下 ⇒ 照样不填。⚠️ ⛔ 不收「少」（「少算打车」= 排除）。
        "比", "得", "多", "更",
    ].sorted { $0.count > $1.count }
    static let activityFrameWordsLatin: Set<String> = [
        // en
        "how", "much", "what", "what's", "did", "do", "does", "have", "has", "had", "i", "i've", "ive", "we", "we've", "spend", "spent",
        "spending", "on", "for", "in", "this", "last", "month", "month's", "week", "week's", "year", "year's", "today", "yesterday", "so", "far",
        "altogether", "total", "the", "my", "our", "money", "cost", "costs", "me", "us", "was", "is", "it", "been", "overall", "all", "tell",
        "show", "please", "can", "you", "could", "went", "go", "gone", "a", "an",
        // 「付了多少」那一族的动词（反例面 qc-pt-004「Quanto paguei de autocarro no mês passado?」）。
        "payé", "paye", "pagado", "pagué", "pague", "paguei", "pagou", "pagamos", "pago",
        // 差额问句里比的是时段（「did I spend more on taxis than last month」）。⚠️ ⛔ 不收 less（「less takeaways」= 排除）。
        "more", "than", "compared", "versus", "vs",
        // fr
        "combien", "j'ai", "j", "ai", "je", "tu", "as", "dépensé", "depense", "dépensée", "dépensés", "en", "pour", "ce", "cette", "mois",
        "mois-ci", "ci", "le", "la", "les", "l'", "l", "dernier", "dernière", "derniere", "semaine", "année", "annee", "au", "aux", "du", "des",
        "de", "d'", "ça", "ca", "m'a", "coûté", "coute", "coûte", "ai-je",
        // de
        "wie", "viel", "viele", "habe", "hab", "ich", "hast", "du", "haben", "wir", "für", "fur", "fuer", "fürs", "furs", "diesen", "dieses",
        "diese", "letzten", "letzte", "letztes", "vorigen", "monat", "woche", "jahr", "ausgegeben", "insgesamt", "im", "der", "die", "das",
        "den", "dem", "bisher", "schon", "gezahlt", "bezahlt", "kostet", "gekostet", "hat", "mich", "mir", "ging", "drauf",
        // es
        "cuánto", "cuanto", "cuánta", "cuanta", "he", "gastado", "gasté", "gaste", "gastamos", "este", "esta", "ese", "esa", "mes", "año", "ano",
        "pasado", "pasada", "el", "los", "las", "del", "al", "ha", "costado", "costó", "costo", "han", "hasta", "ahora", "lo", "que", "llevo",
        // pt
        "quanto", "quanta", "gastei", "gastámos", "tenho", "gasto", "em", "com", "o", "os", "no", "na", "nos", "nas", "neste", "nesta",
        "deste", "desta", "mês", "passado", "passada", "custou", "custaram", "até", "ate", "do", "da", "foi",
    ]

    static func activityQueryIsBare(_ utterance: String, activityWords: [String]) -> Bool {
        var text = LedgerSentenceRules.spacedNormalize(utterance)
        for word in activityWords.sorted(by: { $0.count > $1.count }) {
            let needle = word.lowercased()
            if needle.unicodeScalars.contains(where: { $0.properties.isIdeographic }) {
                text = text.replacingOccurrences(of: needle, with: " ")
            } else {
                let escaped = NSRegularExpression.escapedPattern(for: needle)
                text = text.icuReplacingOccurrences(of: #"(?<![\p{L}\p{N}])"# + escaped + #"(?![\p{L}\p{N}])"#, with: " ",
                                                 options: [.regularExpression, .caseInsensitive])
            }
        }
        for word in activityFrameWordsCJK { text = text.replacingOccurrences(of: word, with: " ") }
        // 表情与符号不算词（句尾的 😅 / 🚕 这一类）。
        text = String(String.UnicodeScalarView(text.unicodeScalars.map {
            $0.properties.isEmojiPresentation || $0.properties.generalCategory == .otherSymbol ? " " : $0
        }))
        if text.unicodeScalars.contains(where: { $0.properties.isIdeographic }) { return false }
        let tokens = text.components(separatedBy: CharacterSet(charactersIn: " ,.;:!?¿¡\"“”()[]、，。；：！？「」\u{00A0}"))
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "'’-")) }
            .filter { !$0.isEmpty }
        return tokens.allSatisfy { activityFrameWordsLatin.contains($0) }
    }

    /// 口语类目的代码先验（判据六条见上）。读不出 / 证据不明 ⇒ nil。
    static func activityCategoryPrior(_ utterance: String, categories: [String], merchant: String?, account: String? = nil,
                                      aggregate: LedgerQueryAggregate) -> String? {
        guard merchant == nil, account == nil, aggregate != .byCategory, !categories.isEmpty else { return nil }
        let text = AssistantRouterRules.normalize(utterance)
        // ⑥ 句里有并列 / 选择连词（和 / 跟 / 还有 / and / or / plus / et / und / y / e …）⇒ 不填：问的可能是两桶的合计，
        //    而另一桶未必在这张表里（反例面「这个月外卖和超市一共花了多少」—— 只认出外卖一桶、填了餐饮，超市那一半被静默砍掉）。
        //    ⚠️ 中文「和 / 跟」也是「同…一起」（「和同事吃饭」）—— 一并不填，交给模型那一格（今天的落点）。
        if activityConjunctionsCJK.contains(where: { text.contains($0) })
            || activityConjunctionsLatin.contains(where: { LedgerSentenceRules.occursAsWord($0, in: utterance) }) {
            return nil
        }
        // ③ 排除（审查修补：整句任何位置，碑在 `activityExclusionMarkers`）。拉丁说法按整词认（sin / sem ⊄ single / semana）。
        if activityExclusionMarkers.contains(where: { marker in
            marker.unicodeScalars.contains(where: { $0.properties.isAlphabetic && $0.value < 0x0250 })
                ? LedgerSentenceRules.occursAsWord(marker, in: utterance)
                : text.contains(AssistantRouterRules.normalize(marker))
        }) {
            return nil
        }
        // ⭐ 审查修补第二遍（同日自查）：「这个月除打车外花了多少」—— 光杆的「除 … 外」（没有「了」、表里只有「除了 / 除外 / 以外」）
        //    被答成交通那一桶本身。按形状认：「除」与「外」之间隔着至多八个字（⛔ 不收「删除 / 扣除 / 除夕」里的除 —— 前者另有表，后者不是排除）。
        if text.icuRange(of: #"(?<![删扣清排剔免])除(?!夕)[^，。！？；,.!?]{1,8}?外"#, options: .regularExpression) != nil {
            return nil
        }
        var hits: [(slot: String, lang: String?, word: String)] = []
        for alias in activityCategoryAliases {
            let needle = AssistantRouterRules.normalize(alias.word)
            let isLatin = alias.word.first?.isASCII == true || alias.word.unicodeScalars.allSatisfy { $0.value < 0x2E80 }
            let occurs = isLatin ? LedgerSentenceRules.occursAsWord(alias.word, in: utterance) : text.contains(needle)
            guard occurs else { continue }
            hits.append((alias.slot, alias.lang, alias.word))
        }
        let slots = Set(hits.map(\.slot))
        guard slots.count == 1, let slot = slots.first,
              let seeds = activityCategorySlots.first(where: { $0.slot == slot })?.seeds else { return nil }
        // ⭐ 第三轮审查修补：整句只剩「活动词 + 问数的框架词 + 时段」才填（`activityQueryIsBare`）。
        guard activityQueryIsBare(utterance, activityWords: hits.map(\.word)) else { return nil }
        let runtime = categories.filter { name in
            seeds.contains { AssistantRouterRules.normalize($0) == AssistantRouterRules.normalize(name) }
        }
        if runtime.count == 1 { return runtime[0] }
        guard runtime.count > 1 else { return nil }
        let langs = Set(hits.compactMap(\.lang))
        guard langs.count == 1, let lang = langs.first, hits.allSatisfy({ $0.lang != nil }) else { return nil }
        let same = runtime.filter { activitySeedLanguage($0) == lang }
        return same.count == 1 ? same[0] : nil
    }

    // MARK: 4.4 合成（⭐ 全 App 唯一一处「一句话 → 查询参数」的裁定）

    /// - Parameters:
    ///   - utterance: 用户原话。
    ///   - raw: 模型给的原样串（`LedgerQuerySchema.decode` 的产物）。拿不到就传 `[:]`。
    ///   - categories: 库里真实存在的分类名（anyOf 的同一份）。
    ///   - currencies: 币种候选（anyOf 的同一份）。
    ///
    /// 判定顺序（⛔ 别在调用点重排）：
    ///   1. **代码先验优先**（对用户自己打的字做严格匹配，精度最高）；
    ///   2. 先验落空才看模型那一格 —— ⚠️ 时段那一格多一道门：句里一个时段词都没有时
    ///      **不看**（2026-09-22，碑在 `mentionsPeriodWord`）；
    ///   3. 两个都落空 → 默认档（`total` / `thisPeriod`）。默认档必须是**最普通的那个问题**，
    ///      因为答错时的代价最小、且结果卡上写着它到底答了哪一段时间。
    static func resolve(utterance: String,
                        raw: [String: String],
                        categories: [String] = [],
                        currencies: [String] = [],
                        /// 库里真实存在的储值账户名（`LedgerKindFootprint.accountNames`）。
                        /// 空 = 这个账本一张卡都没有 ⇒ 账户那一维恒 nil（波 3 · B3-04）。
                        accounts: [String] = [],
                        /// 账本里出现过的商户名（`LedgerQueryExtractor.merchantCandidates`），
                        /// 给 `knownMerchantPrior` 用（2026-09-22）。空 = 那条先验恒 nil。
                        merchants: [String] = []) -> LedgerQuery {
        let aggregate = aggregatePrior(utterance)
            ?? raw["aggregate"].flatMap(LedgerQueryAggregate.init(rawValue:))
            ?? .total
        // ⭐ **差额问句的时段只信代码先验，⛔ 不信模型那一格。**
        //    模型看到的「上个月」是**基线**，而基线在引擎里是结构性给的（紧邻上一期）——
        //    它分不清这两件事，于是「How much more than last month did I spend」被答成
        //    「上期 vs 上上期」（P7 `en-delta` 实测）。先验剪掉参照从句之后仍然落空，
        //    就说明用户没点名时段，那就是默认档。
        // ⭐⭐ 2026-09-22（AFM 3 适配批）：**句里一个时段词都没有时，同样不看模型那一格**
        //    （判据、病例与 golden 回放数整段在 `mentionsPeriodWord` 上）。这一行之后，模型的
        //    `period` 格只剩「句里有词表认得的时段词、而 `periodPrior` 仍落空」这一条路 ——
        //    今天它在查这条路上结构上不可达（那一族是诱饵句，先在 `refusal(for:)` 落
        //    `unsupportedPeriod`），留着它只为让判据读起来是「没有时段词才不信」而不是「一律不信」。
        //    ⛔ 别顺手把 `period` 从 schema 里拿掉：约束解码是联合分布，少一格会把其余格一起搅动
        //    （`LedgerQuerySchema.fieldPlans` 上那条「改一个字 = golden 全量重录」）。
        // ⭐ 2026-09-22（U1 繁体折叠）：**诱饵句同样整格不看**（与改动词 `LedgerEditRules.resolve` 同一条闸）。
        //    上面那句「结构上不可达」在简体上仍成立（诱饵先在 `refusal(for:)` 落 `unsupportedPeriod`），
        //    而 2026-09-22 那时繁体诱饵「上上週花了多少」能走到这里（`refusalMarkers` 当时不折）——
        //    没这一闸就会拿模型那格「离得最近的一档」当他说的那一段。
        //    ⭐ B069 cc-07（2026-10-13）之后 `refusal(for:)` 的时段那一路也读折叠串，繁体诱饵在查这条路上
        //    同样先被拒、到不了这里；这一闸留着当第二道（`resolve` 自己不调 `refusal(for:)`，单测会直接调它）。
        let modelPeriod = (aggregate == .delta
                           || mentionsPeriodDecoy(utterance)
                           || !mentionsPeriodWord(utterance))
            ? nil : raw["period"].flatMap(LedgerQueryPeriod.init(rawValue:))

        // ⭐ 档位（R-M0）：先验优先 → 模型那一格，且模型给的必须过「用户真的说了吗」的闸。
        let kind = kindPrior(utterance)
            ?? picked(raw["kind"], from: LedgerQueryKind.allCases.map(\.rawValue))
                .flatMap(LedgerQueryKind.init(rawValue:))
                .flatMap { mentionsKind($0, in: utterance) ? $0 : nil }
        // ⭐ 结清状态：**只在 `kind` 落在报销/借贷两档时才成立**（代码侧再验一次），
        //    且 **R-M4 起只信代码先验、⛔ 不看模型那一格**：P7 实测
        //    「how much have I lent out in total」被模型凭空填了 `outstanding`
        //    （anyOf 无「不填」偏置，与币种/分类那两道闸同一个形状）——
        //    用户没说「还没还」就不许把已结清的那批从答案里静默剔掉。
        let settleState = settleStateApplies(to: kind) ? settleStatePrior(utterance) : nil

        let period = periodPrior(utterance, aggregate: aggregate)
            // ⭐⭐ **R-M0 的第三条默认档排在模型那一格之前**（2026-09-06 修复路 query 改的顺序）：
            //    `kind` / `settleState` 落定 ⇒ `.allTime`。它原来排在 `modelPeriod` 后面，
            //    而 `period` 是全 schema **唯一没有「用户真的说了吗」闸**的一格 ——
            //    模型永远会填一个（anyOf 无「不填」偏置，P2），于是这条代码判据**从来没生效过**。
            //    实测三句：「借出去的钱一共多少」被答成**上个月**的借出（`qz-loan-out-total`）、
            //    「how much is still unclaimed」被答成**本期**未回款（`qe-claim-unclaimed`）、
            //    「跟小李的账还有多少没结清」同上。⚠️ 一笔三个月前垫的钱今天照样没回来 ——
            //    把它压在本期里答出来的是一个恒等于「这个月垫的」的数，而屏幕上它长得完全正常。
            //    ⛔ 别把这一条挪回模型后面；碑上原本就写着「判据必须在代码侧、⛔ 别让模型来选这一格」。
            ?? ((kind != nil || settleState != nil) ? .allTime : nil)
            ?? modelPeriod
            // ⭐ `lastOccurrence` 的默认档是**全部时间**而不是本期：「上次在星巴克花了多少」
            //    问的是「有史以来最近的那一次」，把它压在本期里会在「这个月没去过」时
            //    给出一句「这段时间没有账」—— 那是个技术上正确、实际上没用的答案。
            //    其余聚合的默认档仍是 `thisPeriod`（最普通的那个问题）。
            //
            //    （R-M0 的第三条默认档 `kind`/`settleState` ⇒ `.allTime` 已经上移到
            //     `modelPeriod` 之前，碑见上面那一段。）
            ?? (aggregate == .lastOccurrence ? .allTime : .thisPeriod)
        // 币种：先过词表，再过「用户真的说了吗」那道闸（见 `currencyMentions` 的碑）。
        //
        // ⭐⭐ 2026-09-06：**补一条代码先验，排在模型那一格之前**（红线 §1「凡代码读得准的
        //    就别给模型」—— 币种正是代码读得最准的一格，那道闸本来就是逐字匹配的）。
        //    原型实测 `how many dollars did I spend this year`：模型 `currency` 格**整格没给**
        //    ⇒ 币种维丢失 ⇒ 一句「我今年花了多少**美元**」被答成**全币种**合计
        //    （`qe-cur-dollars`）。同一形状在中文半边是「花了 12 镑」。
        //    ⚠️ 只在**恰好一支**币种被说出来时才成立：「how much is 5 EUR in USD」两支都命中
        //    ⇒ 一支都不填（换汇不是这条链路的事），⛔ 别挑第一支。
        let mentionedCurrencies = currencies.filter { mentionsCurrency($0, in: utterance) }
        let currency = (mentionedCurrencies.count == 1 ? mentionedCurrencies.first : nil)
            ?? picked(raw["currency"], from: currencies)
                .flatMap { mentionsCurrency($0, in: utterance) ? $0 : nil }
        // ⭐ R-M4：借贷档补一条**对手方切段先验**（「跟老王的账还欠我多少」——
        //   对手方在 merchant 格是 R-M2 的有意例外，而模型在这种句子上常常整格漏抽；
        //   切段是确定性的，先验照旧压过模型）。只在 `.loan` 档下启用。
        //   ⭐ 2026-09-06 补两种形态：中文「老王**欠我**多少」、英文 `does Tom owe me`
        //   （切段函数各自的碑写在它们头上）。三条都只在 `.loan` 档下启用。
        // ⭐ 2026-09-22（AFM 3 适配批）：**已知商户先验，排在模型那一格之后、对手方切段之前。**
        //   AFM 3 实测把「这个月在 Tesco 花了多少」「how much at Tesco last year」的 `merchant` 整格留空
        //   （`scratchpad/afm3-2026-09-22/adapt/actual/P7.diff`：`q-merchant-filter` / `en-merchant-filter`
        //   `shop=Tesco → ·`）⇒ 查询漏筛：答的是全部商户的合计，而卡上不印过滤行。
        //   成因两边都看过：prompt 与字段描述都写着 "Omit unless the user named a shop"，而这一格是
        //   自由串（没有 anyOf 可挑）—— 这一代模型对「可空」的偏置换了方向，说了名字也空着。
        //   店名来自**用户自己的账本**（`merchants`），命中判据整条走 `knownMerchantPrior`
        //   （词边界 / 长名吃短名 / 恰好一家），命中的串**再走一遍 `sanitizedMerchant`**（含闸 ④
        //   地点介词）—— 先验没有放松任何一道闸，它只补「用户说了名字、而模型整格没给」那一半
        //   （形状同下面分类那条 2026-09-06 的先验）。
        //   AFM 2 golden 离线回放（模型那一格先于先验；已知商户 = 两份语料里期望商户的并集）：
        //   P7 90 行零变化；先验单独跑（raw 清空）在 P7 命中 4 行，4 行全等于 golden 那一格。
        // ⭐ AW3 ⑲（AW4-F02）：已知商户那一路另认「范围词 + 店名」「店名 + 的账」两个位置（碑在 `merchantInScopePosition`）；模型那一格照旧。
        let merchant = sanitizedMerchant(raw["merchant"], in: utterance, categories: categories)
            ?? knownMerchantPrior(utterance, merchants: merchants)
                .flatMap { sanitizedMerchant($0, in: utterance, categories: categories, scopePositionAllowed: true) }
            ?? (kind == .loan
                ? (counterpartyPrior(utterance)
                    ?? counterpartyPriorCJK(utterance)
                    ?? counterpartyPriorLatin(utterance))
                : nil)
        // ⭐ B3-04 账户维：**同样只有代码先验这一条路**（schema 里没有这一格，
        //   碑在 `LedgerQuery.account`）。判据整条走改动词那一份 `mentionsAccount`。
        //   ⚠️ 长名字优先（「健身卡」与「健身年卡」并存时短的会先在长的里命中一次），
        //   ⛔ 与 `LedgerSentenceRules.accountPrior` 同一条排序理由。
        let account = accounts
            .sorted { AssistantRouterRules.normalize($0).count
                > AssistantRouterRules.normalize($1).count }
            .first { LedgerEditRules.mentionsAccount($0, in: utterance) }

        // ⚠️ 账户维必须算在**分类之前**：分类那道残余闸要把卡名当成
        //    「已经认出来的东西」剪掉（碑在 `hasContentBeyondMarkers` 的 `account:` 那一格）。
        // 分类：过「用户多说了一个词吗」那道闸（见 `hasContentBeyondMarkers` 的碑）。
        //
        // ⭐⭐ 2026-09-06：**分类名被逐字说出来时走代码先验，排在模型那一格之前。**
        //    这不是给这一格放水 —— 残余闸的第一行本来就是
        //    `if mentionsAnyCategory(...) { return true }`（说出名字就整格放行），
        //    这里补的只是「说了名字**而模型整格没给**」那一半：
        //    「餐饮里哪家店花得最多」模型 `category` 空 ⇒ 商户榜跨全部分类
        //    （`qz-shop-cat`）；`which shop did I spend the most at for Dining last month`
        //    同形（`qe-shop-cat`）。分类名来自**用户自己的账本**，不是字面量词表（不撞红线 §2-4）。
        //    ⚠️ 只在**恰好一个**分类名被说出来时才成立（多个 ⇒ 一个都不填），
        //    且长名字吃掉短名字（「日用」⊂「日用百货」时取长的那个）——
        //    ⛔ 别在这里挑第一个：那正是 anyOf 位置偏置的形状。
        let literalCategories: [String] = {
            let text = AssistantRouterRules.normalize(utterance)
            let hits = categories.filter {
                let needle = AssistantRouterRules.normalize($0)
                return !needle.isEmpty && text.contains(needle)
            }
            // 短名字是长名字的真子串时只留长的（「日用」被「日用百货」吃掉）。
            return hits.filter { candidate in
                let short = AssistantRouterRules.normalize(candidate)
                return !hits.contains { other in
                    let long = AssistantRouterRules.normalize(other)
                    return long != short && long.contains(short)
                }
            }
        }()
        // ⭐ B097 ③（2026-10-19）：口语类目的代码先验（「这个月吃饭花了多少」「上个月打车花了多少」—— AFM 3 把分类整格留空，
        //   P7 在案失败三条；判据、保守分支与反例在 `activityCategoryPrior`）。排在字面量之后、模型那一格之前（代码答得准的先答）。
        let category = (literalCategories.count == 1 ? literalCategories.first : nil)
            ?? (literalCategories.isEmpty
                ? activityCategoryPrior(utterance, categories: categories, merchant: merchant, account: account,
                                        aggregate: aggregate)
                : nil)
            ?? picked(raw["category"], from: categories)
                .flatMap {
                    hasContentBeyondMarkers(utterance, merchant: merchant,
                                            categories: categories, account: account)
                        ? $0 : nil
                }

        // ⭐ W3：金额两维**只有代码先验这一条路**（schema 里根本没有这两格）。
        //   ⛔ 别在这里加任何一句「模型没给就…」的兜底 —— 那句话会变成把
        //   `amountAbove` 加回 schema 的第一步，而那正是 `LedgerAmountBound` 那段碑挡的事。
        let bounds = amountBounds(utterance)

        return LedgerQuery(aggregate: aggregate,
                           period: period,
                           category: category,
                           currency: currency,
                           merchant: merchant,
                           kind: kind,
                           settleState: settleState,
                           account: account,
                           amountAbove: bounds.above,
                           amountBelow: bounds.below)
    }
}

// MARK: - 5. schema / prompt / 解码

enum LedgerQuerySchema {

    static let aggregateOptions: [String] = LedgerQueryAggregate.allCases.map(\.rawValue)
    /// ⚠️⚠️ **这是 `modelVocabulary` 而不是 `allCases`** —— 七个新档只走代码先验，
    /// 理由（含七趟实测）写在 `LedgerQueryPeriod.modelVocabulary` 上。⛔ 别改回 `allCases`。
    static let periodOptions: [String] = LedgerQueryPeriod.modelVocabulary.map(\.rawValue)
    static let kindOptions: [String] = LedgerQueryKind.allCases.map(\.rawValue)
    static let settleStateOptions: [String] = LedgerQuerySettleState.allCases.map(\.rawValue)

    /// 五格。⚠️ **改一个字 = 评测台 golden 全量重录**（约束解码是联合分布，
    /// 动任何一格的取值集合都会把其余格一起搅动 —— 那是本仓最贵的一条教训）。
    ///
    /// ⚠️ 全格 Optional：漏抽在代码侧落成**默认档 + 卡上写明**，⛔ 不是一个逃生门枚举值
    /// （P2：有「不知道」这一档时模型按排列位置选，等于把裁定权交给排序）。
    static let fieldPlans: [DeltaFieldPlan] = [
        .init("aggregate",
              "What kind of answer the question needs. total = one sum of money. byCategory = the same money split by category. topMerchants = which shops they spent the most at. delta = the change against the period right before. trend = month by month over a year. count = how many entries. lastOccurrence = the single most recent entry.",
              .fixed(aggregateOptions)),
        .init("period",
              "Which stretch of time the question is about. thisPeriod means the current budgeting month, which is what \"this month\" normally means. thisCalendarMonth means the 1st to the end of the calendar month. allTime means the whole ledger.",
              .fixed(periodOptions)),
        .init("category",
              "The one category the question is limited to. Omit unless the user named a category.",
              .runtime(.category)),
        .init("currency",
              "The ISO 4217 code the question is limited to. Omit unless the user named a currency.",
              .runtime(.currency)),
        .init("merchant",
              "The shop or merchant name the question is limited to, copied word for word from the user's question. Omit unless the user named a shop.",
              .free),
        // ⭐ R-M0 两维。⚠️ 描述里那句 "Omit unless the user said so" 顶不住 anyOf 的
        //    位置偏置（P7 实测），真正的防线是 `LedgerQueryRules.mentionsKind` 那道闸 ——
        //    这两行只是让模型有机会答对，⛔ 不是安全边界。
        .init("kind",
              "Which kind of money movement the question is limited to. reimbursable = money the user fronted for someone else and expects back. loan = money lent to or borrowed from a person. topUp = money loaded onto a stored-value card. savingsDeposit = money moved into savings. plain = an ordinary purchase. Omit unless the user's question names one of these.",
              .fixed(kindOptions)),
        .init("settleState",
              "Whether the question is about money that has come back yet. outstanding = not settled yet. settled = already came back. Only meaningful together with kind reimbursable or loan. Omit unless the user asked about it.",
              .fixed(settleStateOptions)),
    ]

    /// 把字段清单折成一份 `GenerationSchema`。
    ///
    /// - Parameter vocabulary: `.runtime` 那两格的真实取值。取不到（空账本没有分类 /
    ///   没有币种）时**那一格整个不进 schema** —— 空 anyOf 没有意义，而少一格
    ///   只是少一维过滤，比让模型在空集合里挑一个诚实（同 `AssistantDeltaSchema.schema`）。
    static func schema(vocabulary: [DeltaRuntimeVocabulary: [String]] = [:]) throws -> GenerationSchema? {
        let properties: [DynamicGenerationSchema.Property] = fieldPlans.compactMap { plan in
            switch plan.shape {
            case .free:
                return .init(name: plan.name,
                             description: plan.description,
                             schema: DynamicGenerationSchema(type: String.self),
                             isOptional: true)
            case .fixed(let options):
                guard !options.isEmpty else { return nil }
                return .init(name: plan.name,
                             description: plan.description,
                             schema: DynamicGenerationSchema(name: plan.name,
                                                             description: nil,
                                                             anyOf: options),
                             isOptional: true)
            case .runtime(let source):
                guard let options = vocabulary[source], !options.isEmpty else { return nil }
                return .init(name: plan.name,
                             description: plan.description,
                             schema: DynamicGenerationSchema(name: plan.name,
                                                             description: nil,
                                                             anyOf: options),
                             isOptional: true)
            // ⭐ 集合型那一格（2026-09-02 波 5 · B5-05）。⚠️ **这张表里今天一格都没有**
            //   （这条路的字段清单是**编译期静态**的，`.runtimeSet` 一条都不在里面）——
            //   写这一支只为让 `switch` 保持穷举，⛔ 不是死代码：哪天这条路真长出
            //   一格多值，编译器会先把人带到这里问一句「它在这条路上长什么样」。
            //   ⚠️ 会红的读者：`WaveFiveCoverageTests.onlyTheConfigPathHasASetField`
            //   （三张静态表逐条断言没有 `.runtimeSet`）—— 少了它，这一行 `return nil`
            //   会把一格真参数静默丢掉。
            case .runtimeSet:
                return nil
            }
        }
        guard !properties.isEmpty else { return nil }
        let root = DynamicGenerationSchema(
            name: "ledgerQuery",
            description: "The parameters of the one question the user is asking about their own ledger.",
            properties: properties)
        return try GenerationSchema(root: root, dependencies: [])
    }

    /// ⚠️ 改一个字 = 评测台 golden 全量重录。
    /// ⚠️ `today` **必须由调用方传**，⛔ 别在这里读 `Date()` —— 那会让评测台的 prompt
    ///    每天变一次，golden 天天假红（同 `AssistantDeltaSchema.prompt` 的碑）。
    static func prompt(utterance: String, today: String? = nil) -> String {
        var p = """
        The user is asking one question about their own spending, recorded in a personal expense-tracking app.
        Fill in ONLY what this one question actually says. Leave every other field out.
        Most questions are about all of their spending: leave category, currency and merchant out unless the question names one.
        For "How much did I spend last month" the answer is aggregate and period only, with no category, no currency and no merchant.

        """
        if let today, !today.isEmpty {
            p += "Today is \(today).\n"
        }
        p += "\nUser question: \(utterance)"
        return p
    }

    /// 逐属性取 String。⛔ **不 parse、不映射成枚举** —— 那是 `LedgerQueryRules.resolve` 的活
    /// （照 `AssistantDeltaSchema.decode` 的同一姿势）。
    static func decode(_ content: GeneratedContent) -> [String: String] {
        var out: [String: String] = [:]
        for plan in fieldPlans {
            if let value = content.optionalString(plan.name) { out[plan.name] = value }
        }
        return out
    }
}
