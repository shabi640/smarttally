// 文件名: WidgetSnapshotStore.swift
//
// 概览卡「已花」的跨进程快照 —— App 写、Widget 读。
//
// ⚠️ 这个文件同时是主 App 与 PayLogWidgetExtension 两个 target 的成员。
// 因此**只许 import Foundation** —— 不碰 SwiftData / SwiftUI / WidgetKit，
// 保证 widget 进程永远不需要打开数据库。
//
// 同批共享给 widget target 的成员以 **pbxproj 的 exception set 为权威清单**（共 12 项，
// 同口径的枚举在 `DesignSystem.swift` 顶部那条注释）。⛔ 别在这里手抄一份文件名单 ——
// 这段注释曾抄过 9/12 项、漏的三个（MoneyBlur / DisplayPreferences / MoneyRounding）
// 恰好都是 widget 侧编译必需，照它组的文件集编不过（2026-08-24 R-AI 探针实证后缩句）。
// 几条当年的入编理由留档：**DesignSystem.swift**（widget 的间距字号颜色全走 DS.*，
// 不许有第二份 token）、**TransactionCategory.swift**（CategoryPickerStrip 引它）、
// **Assets.xcassets**（`DS.Palette.accent` 读 `Color("AccentColor")`，而 `.appex` 的
// `Bundle.main` 就是扩展自己 —— 不把资产编进去会**静默解析成黑色**）。
//
// 口径：快照里的数字必须与账单页月合计 完全同源
//（写入侧用同一批 `monthTotals` + `OverviewConversion.resolve`），
// widget 显示的永远是「上次 App 进程活着时算出的口径」。
// ⚠️ 「数字」含**笔数**（2026-08-25 补齐）：`txCount` 与卡上「已花 · N 笔」的 N
// 出自同一批行 —— 它俩印的本来就是同一条译文（唯一 key `%@ 笔`）。
// （2026-09-23 小字收口批起 App 里那张卡**不再印**「· N 笔」；widget 那一格照旧印 `txCount`，
//  「同一批行」这条口径仍是它的判据 —— 只是 App 这一侧今天没有一个可见的数与它对账。）
// ⛔ 唯一不同源的是 `ledgerTxCount`（存在性判据，跨期且不接判据），理由见它那一格。

import Foundation

/// 落进 App Group UserDefaults 的快照。存 JSON 而不是散 key ——
/// 字段将来会变，解不出来时得到干净的 nil（widget 显示占位态），
/// 而不是一组半新半旧的散值。
struct OverviewWidgetSnapshot: Codable, Equatable {

    /// 概览卡三态在一个数字里的投影。
    enum DisplayState: String, Codable {
        /// 这个月还没有账。
        case empty
        /// 单币种月份：直接显示唯一那个币种的净额（无 ≈）。
        case single
        /// 多币种且汇率可用：显示 ≈ 折算合计（与卡上那个数同源）。
        case converted
        /// 多币种但汇率不可用：卡上是纵向堆叠 —— widget 退化为
        /// 「最大一个币种 + 『+N 币种』标注」，绝不求和。
        case stacked
    }

    /// App 已裁定的存钱目标档位；金额保持原值，读取进程按自己的地区渲染。
    /// 这里只负责文案与格式化，不重算存入合计或预算比较。
    enum SavingsGoalState: Codable, Equatable {
        case deposited(total: Double, goal: Double, currency: String)
        case toGo(amount: Double, currency: String, approximate: Bool)
        case covered(amount: Double, currency: String, approximate: Bool)

        func text(lang: String, marksApprox: Bool = true,
                  using money: (Double, String) -> String = { MoneyFormatter.string($0, code: $1) }) -> String {
            switch self {
            case .deposited(let total, let goal, let currency):
                let saved = money(total, currency)
                let target = money(goal, currency)
                return L("已存入 \(saved) · 目标 \(target)", "\(saved) put aside · goal \(target)", lang)
            case .toGo(let amount, let currency, let approximate):
                let formatted = (approximate && marksApprox ? "≈" : "") + money(amount, currency)
                return L("离存钱目标还差 \(formatted)", "\(formatted) to go on your savings goal", lang)
            case .covered(let amount, let currency, let approximate):
                let formatted = (approximate && marksApprox ? "≈" : "") + money(amount, currency)
                return L("存钱目标够了，还多 \(formatted)", "Savings goal covered, \(formatted) spare", lang)
            }
        }
    }

    /// **右列那排柱子画不出来的理由**（v8，2026-09-02 审查轮 P1）。
    ///
    /// ⚠️ 只在柱子那一格确实是 nil 时才有意义，而且**只有按月档那一趟会填它**
    ///（写入侧 `WidgetSnapshotWriter.recentMonthlySpan`）—— 按天档一个字没动，
    /// 它的 nil 仍然走 `showsMultiCurrencyNote` 里那条老判据（`state`）。
    ///
    /// ⭐ **为什么非要分两档、不许合并成一个 Bool**：两档在屏幕上要的是**不同的话**。
    /// 最常见的 `foreignOnly` 形态（主币种 GBP、整窗全是 EUR）里**只有一种钱**，
    /// 那时印「多币种」就是**假话**，而宪章⑨的第一句就是数据不说谎。
    enum BarSuppression: String, Codable {
        /// 窗内**同时**有主币种与第二种币 ⇒ 一排没有坐标轴的柱子表达不了两种钱。
        /// widget 侧印那句既有的「多币种 / Multi-currency」。
        case multiCurrency
        /// 窗内**一笔主币种都没有** —— ⚠️ 判据就是这一句，⛔ **不是**「整窗只有一种币」：
        /// 最常见的形态是「主币种 GBP、整窗全是 EUR」那种误配（真的只有一种钱），
        /// 但「整窗好几种外币、一笔本币没有」也落在这一档。
        /// 同样不画，而 widget 侧⛔ **不印任何字**：没有一句话对**两种**形态都成立，
        /// 而不印字对两种都不说谎。与改动前逐字节相同
        ///（如实记：右列在这一档是空的，这是**已知**状态，不是漏）。
        case foreignOnly
    }

    /// 快照结构版本。**10 = 存钱目标改存原始金额及已裁定档位 `savingsGoal`**。
    /// widget 以自己的当前地区格式化，避免 App 与 widget 地区不同导致一张卡两种数位。
    /// 老快照仍可读；缺原始字段时只隐藏目标行，直到 App 刷新，不解析旧金额串或伪造零。
    /// **9 = 多一格 `barsApprox` + `recentMonths` 换口径**
    /// （2026-09-09 用户拍板「宽 widget 右侧显示折算成主币种后的那排柱子」）：
    /// `recentMonths` 那一格从「**窗内只有主币种**才有值」扩成「窗内只有主币种，
    /// **或者整窗每一笔计入行都折得到主币种**」——⇒ 号必须升，因为「这一格是什么意思」
    /// 变了（同 5/6 那两次「不加字段只改含义」的先例）。新那一格 `barsApprox` 答的是
    /// 「上面那排柱子是折出来的吗」，widget 侧据它决定右列印不印那枚 `≈`（宪章⑨）。
    /// ⚠️ 老快照（≤8）解出 `barsApprox == nil` = **「不知道」**，那一档逐字维持改动前的
    /// 行为（右列不印 ≈）—— 老快照里能有柱子的月份本来就都是单币种窗，不印是对的。
    /// **8 = 多一格 `barSuppression`**（2026-09-02 审查轮 P1，同一天的第二版）：
    /// 右列画不出柱子时**为什么画不出来**从此写进快照，而不是让 widget 侧拿 `state`
    /// （**当期**口径）去猜一个窗口口径的判据 —— 那正是 P1 那个「窗内多币种、当期单币种 ⇒
    /// 右半张一个像素都没有、连『多币种』三个字都不印」的空白态的成因。
    /// 判据搬进 `showsMultiCurrencyNote(for:)`（本文件，两 target 共编 ⇒ 有会红的读者）。
    /// ⚠️ 老快照（≤7）解出 `barSuppression == nil` = **「不知道为什么」**，那一档
    /// 逐字维持改动前的行为（回到 `state == .stacked || .converted` 那条老判据）。
    /// ⚠️ 7 从未 commit 过（同一批未提交），但号**不回收** —— 开发机的模拟器里躺着 v7 的
    /// 快照，把两种含义压进同一个号会让「这一格是什么意思」这条契约当场作废。
    /// **7 = 多一格 `recentMonths`**（2026-09-02，widget 柱子粒度可切）：
    /// 右列那排柱子从此有两档，**两档的数组是分开的两格**（按天 `last7Days` /
    /// 按月 `recentMonths`），写入侧按 `WidgetBarGranularity` 分岔、一次只写一格。
    /// ⛔ **别把月柱塞进 `last7Days`** —— 那一格的名字、注释、以及 widget 侧
    /// 「`days.count == 7`」那道长度校验说的都是日；两个口径共用一格的下场是
    /// 屏幕上分不出画的是哪一档（宪章⑨）。老快照（≤6）解出 `recentMonths == nil`：
    /// 默认档（按月）下右列**先空着**，等下一次 `refresh` 就长出来
    /// —— ⛔ 不回落到日柱（判据碑在 `WidgetBarGranularity` 那段「存量用户」）。
    /// **6 = `last7Days` 扩口径**（2026-08-31 ①）：那一格从「只在单币种
    /// 窗有值」扩成「折算档的多币种窗也有值（逐笔折算到 `displayCurrency`，口径 =
    /// 账单页日头那串折算合计）」—— 结构没动、老含义是新含义的子集，老快照照样解得出，
    /// 等下一次 `WidgetSnapshotWriter.refresh` 就带上新的一格（判据碑在
    /// `WidgetSnapshotWriter.recentDailySpan` / `convertedDailySpan`）。
    /// 5 = `txCount` 换口径（2026-08-25）：那一格从「这一期的**全部行**」
    /// 改成「这一期**计入「已花」**的行」，与概览卡「已花 · N 笔」拉齐（碑在
    /// `WidgetSnapshotWriter.counts(context:periodAmounts:)`）。
    /// ⚠️ 5 是这张表里**第一个不加字段、只改一格含义**的版本 —— 结构没动，
    /// 所以升级上来的老快照（≤4）照样解得出，只是那一格还带着旧口径，
    /// 等下一次 `WidgetSnapshotWriter.refresh`（写库 / 回前台 / 汇率到达）就换成新的。
    /// ⇒ 这个号从此答的是「**这一格是什么意思**」，不只是「有没有这一格」。
    /// 4 = 补了 `savingsGoalLine` / `outstandingClaimCount`
    /// （2026-08-19 轮 R-S，模块状态上 widget）；
    /// 3 = 补了 `periodLabel`（2026-08-14，B10 月周期可选项）；
    /// 2 = 补了 `last7Days` / `previousSameSpanTotal` / `monthlyBudget` 三个可选字段
    /// （2026-08-13，widget 补 systemMedium 迷你柱 + accessoryCircular 预算表盘）。
    /// 只是个诊断标记 —— 没有任何显示逻辑读它。真正让新旧共存的是那几个字段都是
    /// `Optional` + 下面那个**手写的** `init(from:)` 逐个 `decodeIfPresent`。
    ///
    /// ⛔ **别指望合成 Codable 的默认值救旧快照**：`var version: Int = 2` 这种默认值只在
    /// 合成 init 里生效，一旦类型有了自定义 `init(from:)`，缺字段就是 `decodeIfPresent ?? 默认`
    /// —— 本仓 `LedgerSnapshot`（Services/LedgerExport.swift:86）实测过同一件事，照它写。
    /// ⚠️ 存储键 `WidgetSnapshotStore.key` **不跟着改** —— 改键 = 老快照一次性作废，
    /// 而它们本来是能读的。
    var version: Int = 10
    /// 快照周期（概览口径：`MonthPeriod.range` —— 自然月档就是 `monthRange`）。
    /// ⚠️ 字段名里的 `month` 是历史；自定义月周期档下它是「每月 N 日」那个区间的两端，
    /// widget 的「过期」判定（`monthStart ≤ now < monthEnd`）照旧成立。
    let monthStart: Date
    let monthEnd: Date
    /// 写入时刻 —— 「上次打开 App」的诚实标注。
    let writtenAt: Date
    /// 写入时的 App 语言（widget 进程读不到主 App 的 UserDefaults.standard）。
    let language: String
    /// 写入时的主要币种。
    let displayCurrency: String
    let state: DisplayState
    /// 按币种净额，排序与 `monthTotals` 相同（金额降序、并列按币种码升序）。
    let totals: [CurrencyTotal]
    /// `state == .converted` 时的折算合计（其余为 nil）。
    let convertedTotal: Double?
    /// 折算用表的报价日（"2026-08-11"），`state == .converted` 时非 nil。
    let rateDay: String?
    /// 本月**计入「已花」**的笔数（判据 = `countsTowardSpending`，与概览卡
    /// 「已花 · N 笔」是同一批行）。widget 那句「N 笔 / N items」印的就是它。
    /// ⚠️ **2026-08-25 之前它是「本月的全部行」** —— 口径、改动理由与那一档
    /// 行为变化（一期只记了充值时这个数是 0 ⇒ widget 不印笔数行）的碑写在写入侧：
    /// `WidgetSnapshotWriter.counts(context:periodAmounts:)`。
    /// ⚠️ 老快照（v≤4）解出来的这一格还是旧口径，下一次 `refresh` 才换过来。
    let txCount: Int
    /// 整本账的总笔数（不只本月）**含全部行，⛔ 永不接判据**。
    /// 用来区分「本月还没记」与「整本账为空」：前者显示 €0（0 是真数据），
    /// 后者显示「—」占位（契约 §2-16 拍板）。
    /// ⚠️ 它与上面那一格**不是同一个口径**，⛔ 别拿一个去顶另一个 ——
    /// 一个整月只充过值的用户确实记了账，那一屏该是「€0」而不是「—」。
    let ledgerTxCount: Int

    // MARK: - v2 追加字段（全部可选：老快照解出 nil，widget 自然不显示）

    /// 近 7 天（含今天）按**自然日**的净额合计，索引 0 = 6 天前 … 6 = 今天。
    /// systemMedium 右列那排迷你柱读的就是它。
    ///
    /// 有值的两档（v6 起，判定全在写入侧 `WidgetSnapshotWriter.recentDailySpan`）：
    /// · **单币种窗**（窗内只有 `displayCurrency` 一种，或一笔都没有）：原币直通，
    ///   与 v5 及以前逐字节相同；
    /// · **折算档的多币种窗**（2026-08-31 ①）：逐笔折算到 `displayCurrency` 的净额
    ///   （口径 = 账单页日头那串折算合计，同一个 `rowValue` + 同一张缓存表）。
    ///   柱子无数字，≈ 语义由左列那个「≈ 合计」承载 —— 所以只有 `.converted` 档才有这一档。
    /// 其余一律 `nil`（`.stacked` 没表折不动、某币种缺汇率折一半 —— 静默少算是红线）：
    /// 一排没有坐标轴的柱子只能表达「一种钱的相对高低」，折算不齐就不画。
    ///
    /// ⚠️ 与 `totals` **不同口径**（滚动 7 天 vs 自然月），所以它们不是「同一数据两处显示」，
    /// 而是两组数据 —— 别拿柱子的和去对本月合计。
    let last7Days: [Double]?
    /// 上一个等长区间（第 8~14 天）的合计，与 `last7Days` 同一条单币种守卫。
    /// ⚠️ **按月档下这一格是 nil**（2026-09-02）：它是**按天那一趟**的副产品，
    /// 而写入侧按 `WidgetBarGranularity` 分岔、按月档根本不跑那一趟。
    /// ⛔ 别为它另算一次「上一个 12 个月」—— 它今天没有任何显示调用点（见下一句）。
    /// ⚠️ 目前**没有显示调用点**：留给概览卡那种「比上一周多/少」的 delta。
    /// 之所以现在就写进去，是因为它和 `last7Days` 是同一次 fetch 里顺手得到的，
    /// 将来要用时不必再改一次快照契约。
    let previousSameSpanTotal: Double?
    /// 写入时的月度预算（`BudgetStore.monthlyAmount`，币种 = `displayCurrency`）。
    /// nil = 未设预算。accessoryCircular 的 Gauge 靠它；widget 进程读不到
    /// `UserDefaults.standard`，不放进快照就永远拿不到。
    let monthlyBudget: Double?

    // MARK: - v3 追加字段

    /// **自定义月周期档**下这个区间的标签（写入时按快照的 `language` 渲染好，
    /// 例如「7月28日至8月27日」/「28 Jul – 27 Aug」）。
    ///
    /// **自然月档一律 nil** —— widget 那边回退到它自己的 `monthText(monthStart)`，
    /// 于是自然月档的顶行与改动前**逐字节相同**（结构性保证，不靠比对）。
    ///
    /// ⚠️ 为什么存**渲染好的字符串**而不是存起始日让 widget 自己算：`MonthPeriod`
    /// 是主 App target 的文件，widget 进程要用它就得改 pbxproj 的 membership
    /// （那份 exception set 是硬清单，Localization.swift 里有整段血泪注释）。
    /// 而这条标签的语言本来就取自快照的 `language` 字段（widget 读不到主 App 的
    /// `UserDefaults.standard`），写入侧渲染与 widget 侧渲染的**新鲜度完全一样** ——
    /// 换语言/换档都要等下一次 `WidgetSnapshotWriter.refresh`，这一点没有变差。
    let periodLabel: String?

    // MARK: - v4 追加字段（模块状态，2026-08-19 轮 R-S）
    //
    // ⭐⭐ **为什么模块状态非得进快照**：模块的开关是 `@AppStorage`（`module.<key>`），
    // 而 widget 是**另一个进程**，读不到主 App 的 `UserDefaults.standard` ——
    // 不在这里搭过去，widget 那边**永远不知道用户关没关这个模块**。
    // 而「widget 上印着一块已经被关掉的模块的数据」是这条路上最坏的形状：
    // 用户在 App 里把它关了、主屏上它还在，那不是延迟，那是这个开关不作数。
    // ⇒ **模块关闭时这两格一律写 nil**（判据单点在 `WidgetModuleSnapshot.fields`，
    //   `WidgetModuleSnapshotTests` 有两条会红的读者钉着）。
    //
    // ⚠️ 两格的 nil 语义**不一样**，⛔ 别统一：
    // · `savingsGoal`：nil = 模块关 / 目标没设 / 这一期口径比不了或旧快照。
    //   `savingsGoalLine` 仅保留旧缓存内容，不作为新 widget 的金额来源。
    // · `outstandingClaimCount`：nil = 模块关（或老快照）；**0 = 模块开着、但一笔
    //   待回款都没有**。两者在 widget 上都不显示，但它们不是同一件事 ——
    //   把「关掉了」写成 0 会让「模块关闭时置 nil」这条契约变得没法验。

    /// 旧快照的预渲染目标句，仅作兼容保留；新写入侧填 nil。
    /// 不从这里猜测金额或地区。缺少原始状态时 widget 隐藏此行，其余快照仍可显示。
    let savingsGoalLine: String?

    /// App 通过 SavingsGoalStore.goalLine 唯一裁定的原始金额及状态。
    /// Optional 默认值只服务现有构造点；旧缓存回落由 decodeIfPresent 明确处理。
    var savingsGoal: SavingsGoalState? = nil

    /// 待回款笔数（报销账模块）。**nil = 模块关着或老快照；0 = 开着但没有待回款。**
    ///
    /// ⛔ **只有笔数、没有金额** —— 与 App 里那一行（`ExpenseClaimOverviewRow`）
    /// 逐条同款：一行放不下多币种堆叠，而跨币种求和是结构性禁止的（宪章⑨）。
    let outstandingClaimCount: Int?

    // MARK: - v7 追加字段（widget 柱子粒度，2026-09-02 用户拍板）

    /// 近 N 个**自然月**的月度合计，索引 0 = 最早 … 末位 = 当月。
    /// systemMedium 右列在**按月档**（`WidgetBarGranularity.monthly`，默认）读的就是它。
    ///
    /// ⭐⭐ **口径 = 分析页 hero 卡那排 12 月柱，同一份算术、同一个函数**
    /// （`TransactionManager.monthlyNetTotals`，全仓唯一一份月度合计 ——
    /// ⛔ 绝不许在写入侧或 widget 侧长出第二份）。也就是说：**最右那根柱子就是
    /// `totals` 里那个数**（自然月档、单币种月下逐分相同：同一个窗、同一道
    /// `countsTowardSpending` 判据、同一个 `MoneyRounding.displaySum` 出口）。
    /// ⚠️ 这一点与 `last7Days` **正好相反** —— 那一格是滚动 7 天，与 `totals` 不同口径。
    ///
    /// 有值的两档（判定在写入侧 `WidgetSnapshotWriter.recentMonthlySpan`）：
    /// ① **窗内只有 `displayCurrency` 一种币**（或一笔都没有）—— 原币直通，`barsApprox` 为 false；
    /// ② ⭐ **窗内混着外币、但整窗每一笔计入行都折得到 `displayCurrency`**
    ///    （2026-09-09 用户拍板）—— 逐笔折算后的净额，`barsApprox` 为 true。
    /// 其余一律 `nil`：任一笔折不动（全有或全无）、闸门没开（左列印的不是主币种）、
    /// 或者压根没表 —— 那些落到 widget 侧那句「多币种」兜底。
    ///
    /// ⚠️⚠️ **这一格的口径 2026-09-09 换过一次，⛔ 别照旧句子读它**：改动前它自陈
    /// 「多币种窗折不动……那正是分析页『折算档不画 12 月柱』挡下来的东西」。今天成立的是
    /// 「折得动就折，屏幕上带 ≈ 披露」；**汇率漂移这件事没有被否认，是被披露了**。
    /// 整段裁定（含分析页那一头为什么没跟着动）在 `WidgetSnapshotWriter.recentMonthlySpan`。
    ///
    /// ⚠️ 长度 = 写入时那一档的 N（`WidgetSnapshotWriter.spanMonths`）；
    /// widget 侧只校验「非空」，⛔ 不写死一个数 —— N 改了老快照还在磁盘上。
    let recentMonths: [Double]?

    // MARK: - v8 追加字段（柱子画不出来的理由，2026-09-02 审查轮 P1）

    /// **上面那一格为什么是 nil**（只在按月档那一趟填；画得出来时一律 nil）。
    /// ⚠️ 它描述的是**近 12 个自然月那个窗** —— ⛔ 别拿它去答按天档（滚动 14 天）的问题，
    /// 那道闸写在 `showsMultiCurrencyNote(for:)` 里。
    ///
    /// ⚠️ nil 有**两种**含义，⛔ 别把它们读成一件事：
    /// ① 柱子画得出来（那时这一格无意义）；
    /// ② 老快照（v≤7）/ 按天档那一趟 / 取数失败 —— **说不出为什么**，
    ///    此时 `showsMultiCurrencyNote` 退回改动前那条 `state` 判据。
    /// ⛔ 别在屏幕上替 ② 编一个理由。
    ///
    /// ⭐ 为什么这一格非得进快照（而不是让 widget 侧自己判）：widget 进程**没有数据库**，
    /// 它手里只有 `state` —— 而 `state` 是**当期**（本月）口径，柱子的守卫是**近 12 个自然月
    /// 整窗**口径。两个口径中间那片「窗内多币种、当期单币种」正是 P1 那个空白态。
    ///
    /// ⚠️ 有默认值 `nil` 是为了**别去动那 7 个既有构造点**（同 `version` 那一格的理由），
    /// ⛔ 不是解码回落 —— 解码那一侧照旧走 `decodeIfPresent`。
    var barSuppression: BarSuppression? = nil

    // MARK: - v9 追加字段（那排月柱是折出来的吗，2026-09-09）

    /// **`recentMonths` 那排柱子是逐笔折算出来的吗**（只在按月档那一趟填）。
    ///
    /// ⚠️ 三种值，⛔ 别把后两种读成一件事：
    /// · `true`  —— 折算路（窗内混着外币、整窗折得动）⇒ 屏幕上那排柱子是**近似值**；
    /// · `false` —— 单币种路（原币直通）⇒ 精确；
    /// · `nil`   —— 老快照（v≤8）/ 按天档那一趟 / 柱子压根画不出来 ⇒ **不知道**，
    ///   widget 侧按「不印 ≈」处理（老快照里有柱子的月份本来就都是单币种窗）。
    ///
    /// ⭐ 为什么它非得进快照、而不是让 widget 自己判：widget 进程**没有数据库**，
    /// 「这一窗折没折过」这件事只有写入侧知道 —— `state` 答不了它（`state` 是**当期**口径：
    /// 当期单币种、窗内却混着外币，正是最常见的那一档）。
    ///
    /// ⚠️ 它**不是** ≈ 开关（`ApproxSymbol`）—— 那是显示偏好、住 App Group、widget 直读，
    /// ⛔ 永远不进快照。这一格答的是「这个数是不是折出来的」（事实），
    /// 开关答的是「印不印那个记号」（偏好）。两个问题，判据合流在
    /// `barsNeedApproxMark(for:)` 与 widget 侧的 `marksApprox`。
    ///
    /// ⚠️ 有默认值 `nil` 是为了**别去动既有构造点**（同 `barSuppression` 那一格的理由）——
    /// 实数：本批之前全仓 **8** 个构造点，其中写入侧那一个本批亲手改了（它要填这一格），
    /// ⇒ 真正被这个默认值省下的是**另外 7 个**（三个 `#Preview` / `sample` / 三处测试夹具）。
    /// ⛔ 不是解码回落 —— 解码那一侧照旧走 `decodeIfPresent`。
    var barsApprox: Bool? = nil

    struct CurrencyTotal: Codable, Equatable {
        let currency: String
        let total: Double
    }
}

// MARK: - 容错解码

extension OverviewWidgetSnapshot {
    private enum CodingKeys: String, CodingKey {
        case version, monthStart, monthEnd, writtenAt, language, displayCurrency, state
        case totals, convertedTotal, rateDay, txCount, ledgerTxCount
        case last7Days, previousSameSpanTotal, monthlyBudget
        case periodLabel
        case savingsGoalLine, savingsGoal, outstandingClaimCount
        case recentMonths
        case barSuppression
        case barsApprox
    }

    /// 老快照（v1/v2）照样解得出：新加的字段一律 `decodeIfPresent`。
    ///
    /// ⚠️ 解码放在 extension 里 —— 类型体内不写 init 才能保住**合成的逐字段 init**
    /// 给 `WidgetSnapshotWriter` 和 `sample` 用（同 `LedgerSnapshot` 的写法）；
    /// `encode(to:)` 仍由编译器合成。
    /// ⚠️ 必需字段（v1 就有的那批）仍用 `decode` —— 它们缺了就说明这份数据不是快照，
    /// 解不出来正是我们要的（`read()` 会得到 nil → widget 显示占位态）。
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        monthStart = try c.decode(Date.self, forKey: .monthStart)
        monthEnd = try c.decode(Date.self, forKey: .monthEnd)
        writtenAt = try c.decode(Date.self, forKey: .writtenAt)
        language = try c.decode(String.self, forKey: .language)
        displayCurrency = try c.decode(String.self, forKey: .displayCurrency)
        state = try c.decode(DisplayState.self, forKey: .state)
        totals = try c.decodeIfPresent([CurrencyTotal].self, forKey: .totals) ?? []
        convertedTotal = try c.decodeIfPresent(Double.self, forKey: .convertedTotal)
        rateDay = try c.decodeIfPresent(String.self, forKey: .rateDay)
        txCount = try c.decodeIfPresent(Int.self, forKey: .txCount) ?? 0
        ledgerTxCount = try c.decodeIfPresent(Int.self, forKey: .ledgerTxCount) ?? 0
        last7Days = try c.decodeIfPresent([Double].self, forKey: .last7Days)
        previousSameSpanTotal = try c.decodeIfPresent(Double.self, forKey: .previousSameSpanTotal)
        monthlyBudget = try c.decodeIfPresent(Double.self, forKey: .monthlyBudget)
        periodLabel = try c.decodeIfPresent(String.self, forKey: .periodLabel)
        savingsGoalLine = try c.decodeIfPresent(String.self, forKey: .savingsGoalLine)
        // 新状态未知、部分缺字段或类型损坏，只舍掉这一行，不能废掉整份旧缓存。
        savingsGoal = try? c.decodeIfPresent(SavingsGoalState.self, forKey: .savingsGoal)
        outstandingClaimCount = try c.decodeIfPresent(Int.self, forKey: .outstandingClaimCount)
        recentMonths = try c.decodeIfPresent([Double].self, forKey: .recentMonths)
        // ⚠️ 脏值（将来多一档、而这个版本的 widget 还不认识它）解成 nil 而不是抛：
        // 抛出去整份快照就作废了（widget 退回占位态），而这一格只决定印不印一句话。
        barSuppression = try? c.decodeIfPresent(BarSuppression.self, forKey: .barSuppression)
        // 同上一格的理由：这一格只决定印不印一枚记号，脏值不该让整份快照作废。
        barsApprox = try? c.decodeIfPresent(Bool.self, forKey: .barsApprox)
    }
}

extension OverviewWidgetSnapshot {
    /// 目标句与主金额使用同一读取进程的格式化器；旧预渲染句不作为回落。
    func savingsGoalText(marksApprox: Bool = true,
                         using money: (Double, String) -> String = { MoneyFormatter.string($0, code: $1) }) -> String? {
        savingsGoal?.text(lang: language, marksApprox: marksApprox, using: money)
    }
}

// MARK: - 右列那排柱子读哪一格（两档共用的**唯一**判据）

extension OverviewWidgetSnapshot {

    /// 这一档粒度下 systemMedium 右列该画的那排数（画不了 = nil）。
    ///
    /// ⭐⭐ **判据住在这里而不是 widget 视图里，是为了让它有一个会红的读者**：
    /// `MonthSpendWidgetView.barValues` 是 widget target 的 `private var`，
    /// financeTests 够不着（同 `circularMoney` 那条「判据搬进 `MoneyRounding` 才测得到」
    /// 的老账，§7-49 前半段）。这个文件两个 target 都编 ⇒ 视图调它、单测也调它。
    ///
    /// 三条规矩，逐条有测试钉着：
    /// ① **两档各读各的那一格**（`.monthly` → `recentMonths` / `.daily` → `last7Days`）；
    /// ② ⛔ **不许互相回落** —— 升级后还没 refresh 过的老快照（v≤6）在按月档下
    ///    只有日柱，那时**右列空着**，⛔ 不拿另一个口径的形状冒充这一档（宪章⑨）；
    /// ③ 长度校验两档**不同**：按天档卡死 7（那个 7 是**口径的一部分**「近 7 天」），
    ///    按月档只要非空（那里的 N 是版式常量 `WidgetSnapshotWriter.spanMonths`，
    ///    按中号卡宽实测定的 —— 拿新常量去卡老快照等于让一次纯版式调整把柱子清空）。
    ///
    /// ⚠️ 这里**不判显示态**（`display == .live`）：那是视图那一层的事，
    /// 而这一层只回答「快照里有没有这一档的数」。
    func bars(for granularity: WidgetBarGranularity) -> [Double]? {
        switch granularity {
        case .monthly:
            guard let months = recentMonths, !months.isEmpty else { return nil }
            return months
        case .daily:
            guard let days = last7Days, days.count == 7 else { return nil }
            return days
        }
    }

    /// 柱图的一句朗读摘要。日期锚定写快照的时刻，月柱是自然月，日柱包含当天。
    /// 两种柱图均以 displayCurrency 落地；没有这一粒度的数据就不冒称趋势。
    func barsSpoken(for granularity: WidgetBarGranularity, marksApprox: Bool,
                    calendar: Calendar = .current) -> String? {
        guard let values = bars(for: granularity), values.allSatisfy(\.isFinite),
              let highest = values.indices.max(by: { values[$0] < values[$1] }),
              let last = values.last else { return nil }
        let monthly = granularity == .monthly
        let component: Calendar.Component = monthly ? .month : .day
        guard let anchor = calendar.dateInterval(of: component, for: writtenAt)?.start,
              let first = calendar.date(byAdding: component, value: 1 - values.count, to: anchor),
              let highDate = calendar.date(byAdding: component, value: highest, to: first) else { return nil }
        let formatter = DateFormatter()
        formatter.locale = appLocale(language)
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate(monthly ? "yMMM" : "MMMd")
        let highLabel = formatter.string(from: highDate)
        let approximate = marksApprox && (monthly ? barsApprox == true : state == .converted)
        let prefix = approximate ? "≈ " : ""
        let highAmount = prefix + SignedAmountText.spoken(values[highest], code: displayCurrency, lang: language)
        let lastAmount = prefix + SignedAmountText.spoken(last, code: displayCurrency, lang: language)
        if monthly {
            let firstLabel = formatter.string(from: first)
            let lastLabel = formatter.string(from: anchor)
            return L("月度趋势：\(firstLabel)至\(lastLabel)。最高 \(highLabel) \(highAmount)，本月 \(lastAmount)。",
                     "Monthly trend: \(firstLabel) to \(lastLabel). Highest: \(highLabel), \(highAmount). This month: \(lastAmount).", language)
        }
        return L("近 7 天，最高 \(highLabel) \(highAmount)，今天 \(lastAmount)。",
                 "Last 7 days. Highest: \(highLabel), \(highAmount). Today: \(lastAmount).", language)
    }

    /// 画不出柱子时，右列该不该印那句「多币种 / Multi-currency」。
    ///
    /// ⭐⭐ **2026-09-02 审查轮 P1：这道判据在此之前读的是 `state`，而 `state` 是
    /// **当期**（本月）口径** —— 按月档的守卫却是**近 12 个自然月整窗**口径。
    /// 两个口径中间那片空档（**窗内有外币、当期却是单币种**）既不画柱子、也不印那句话：
    /// 中号卡右半张一个像素都没有，而它正是默认档翻成按月之后最常见的形态
    /// （主币种 GBP、10 个月前出差记过一笔 EUR、此后全是 GBP —— 这一状态最长持续到
    /// 那笔外币滑出 12 个月窗）。⇒ 判据改成读**写入侧给出的理由**（`barSuppression`）。
    ///
    /// 三条路，逐条有会红的读者（`WidgetBarSelectionTests`）：
    /// ① 柱子画得出来 ⇒ `false`（这句话是柱子的**兜底**，⛔ 不与柱子同框）；
    /// ② 写入侧给了理由 ⇒ 只有 `.multiCurrency` 印那句话；
    ///    `.foreignOnly`（整窗只有一种**非主**币种）⛔ 不印 —— 那个窗里只有一种钱，
    ///    印「多币种」是假话（宪章⑨），这一档右列空着，与改动前逐字节相同；
    /// ③ 没有理由（老快照 v≤7 / 取数失败）⇒ 退回**改动前那条**
    ///    `state == .stacked || .converted`。⚠️ 这一条同时保住了「升级空窗」那一档：
    ///    v≤6 老快照在按月档下右列空着（单币种账本 `state == .single` ⇒ 不印字），
    ///    ⛔ 那一档刻意不印任何话（判据碑在 `WidgetBarGranularity` 那段「存量用户」）。
    ///
    /// ⚠️⚠️ **`granularity == .monthly` 这道闸不是多余的**：`barSuppression` 描述的是
    /// **近 12 个自然月那个窗**，而按天档问的是**滚动 14 天**那个窗 —— 一年里混着两种钱
    /// 不等于最近两周也混着。拿前者答后者就是过度声称（宪章⑨）。
    /// ⇒ 按天档在这里**逐字走改动前那条老判据**，本批对它一个字都没动（结构性保证）。
    ///
    /// ⚠️ 这里同样**不判显示态**（`display == .live`）—— 那是视图那一层的事（同 `bars(for:)`）。
    func showsMultiCurrencyNote(for granularity: WidgetBarGranularity) -> Bool {
        guard bars(for: granularity) == nil else { return false }
        if granularity == .monthly, let reason = barSuppression { return reason == .multiCurrency }
        return state == .stacked || state == .converted
    }

    /// 右列那排柱子该不该**自己**带一枚 `≈`（2026-09-09，折算月柱那一批）。
    ///
    /// ⭐⭐ **宪章⑨「折算值默认必带 ≈」在 widget 上没有第二个载体**：App 内那句
    /// 「按 X 日汇率折算」的口径句在 widget 上**结构上不存在**（`rateDay` 那一格进了快照，
    /// 但 widget 侧一个渲染点都没读它）。⇒ 一排折算出来的柱子若不带记号，
    /// 「这是折出来的」这件事在那张卡上**一个像素都没有**。
    ///
    /// 两个合取条件，⛔ 缺一不可：
    /// ① `barsApprox == true` —— 这排柱子确实是折出来的（写入侧给的事实，
    ///    ⛔ 不是拿 `state` 猜：`state` 是**当期**口径，而柱子是**整窗**口径）；
    /// ② `state != .converted` —— **左列那个数没有 ≈**。折算档左列印的就是「≈ 合计」，
    ///    同屏第二枚记号是把同一句话说两遍（画稿 Numerals 第 10 条那条「同一个币种
    ///    在一屏里被写出来的次数」同族判据）。
    ///    ⚠️⚠️ **这里原来写的「这一档右列与改动前逐字节相同」是假话**（2026-09-09 审查轮
    ///    订正）：`.converted` 恰恰是本批**唯一改掉**的那一格 —— 它的右列从「多币种」三个字
    ///    变成了 12 根柱子（用户指着的就是它）。这条判据说的只是「**那一档不印第二枚 ≈**」，
    ///    ⛔ 别把它读成「那一档什么都没变」。
    ///
    /// ⚠️ 这里**不看 ≈ 开关**（`ApproxSymbol.isOn()`）：那是显示偏好、住 App Group、
    /// widget 进程现读现用，⛔ 不进快照（同 `marksApprox` 那一格的碑）。
    /// 两者在 widget 侧那一句 `&&` 里合流 —— 这个函数只答「事实上该不该有」。
    /// ⚠️⚠️ **`granularity == .monthly` 这道闸不是多余的**（同 `showsMultiCurrencyNote` 那道）：
    /// `barsApprox` 描述的是**按月档那一趟**折没折过，而按天档问的是另一个窗、另一条路
    ///（那条路的 ≈ 由左列承载，判据在 `WidgetSnapshotWriter.recentDailySpan`）。
    /// 拿前者答后者就是过度声称（宪章⑨）。⇒ 按天档在这里**恒为 false**，
    /// 本批对它一个字都没动（结构性保证）。
    /// ⚠️ 同样**不判显示态**（`display == .live`）—— 那是视图那一层的事（同 `bars(for:)`）。
    func barsNeedApproxMark(for granularity: WidgetBarGranularity) -> Bool {
        guard granularity == .monthly, bars(for: granularity) != nil, barsApprox == true else {
            return false
        }
        return state != .converted
    }

    /// **中号左列主数字印的那枚币，就是主币种（`displayCurrency`）吗** ——
    /// 折算月柱那道闸门的唯一判据（2026-09-09）。
    ///
    /// ⭐⭐ 判据住这里而不是写入侧或 widget 视图里，理由两条：
    /// ① 写入侧要在**构造快照之前**问它（所以是 `static`、吃三个散值）；
    /// ② widget 那一侧的对应实现是 `MonthSpendWidgetView.primaryText` 的四档 switch，
    ///    而那是 widget target 的 `private var` —— financeTests 一个断言都够不着
    ///    （同 `bars(for:)` 那条老账）。⇒ 闸门与它必须逐档对齐，而**只有这一份测得到**。
    ///
    /// 四档逐条对着 `primaryText` 抄（⛔ 谁改了那边，这里当场跟）：
    /// · `.empty`     → `zeroMoney(displayCurrency)` ⇒ **是**主币种；
    /// · `.converted` → `≈ money(convertedTotal, displayCurrency)` ⇒ **是**；
    /// · `.single`    → `money(totals.first…, totals.first?.currency ?? displayCurrency)`
    ///                  ⇒ 只有当期那一枚**就是**主币种时才是；
    /// · `.stacked`   → 印的是 `totals` 里的第一枚（未必是主币种）⇒ 同 `.single` 那条判。
    ///
    /// ⭐ 闸门存在的理由一句话：**同屏两个数必须是同一种钱**。左列印着 €166,87、
    /// 右列却是一排折算成 £ 的柱子，那张卡上两半各说各的（宪章⑨末句）。
    /// ⚠️ 它答的**不是**「这个月要不要折算」（那是 `OverviewConversion.resolve` 的事），
    /// ⛔ 别把这两个判据合并 —— 按天档的闸门恰恰是后者，两档故意不同，
    /// 理由在 `WidgetSnapshotWriter.recentMonthlySpan` 那块碑上。
    /// ⚠️ 入参是**快照那一份** `[CurrencyTotal]`（写入侧先 map 一次再问它）——
    /// 与 widget 侧 `primaryText` 读的是同一个数组、同一个 `first`。
    /// ⚠️⚠️ 这里原来还跟着一句「⛔ 别拿另一份没排过序的元组数组来问，两份的 `first`
    /// 不一定是同一枚币」，**那句话是假的**（2026-09-09 审查轮订正）：写入侧那一步是
    /// 一次**保序** `map`，两份的 `first` 结构上必然相同。⛔ 别照那句假理由去推别的结论。
    static func heroPrintsHomeCurrency(state: DisplayState,
                                       totals: [CurrencyTotal],
                                       target: String) -> Bool {
        switch state {
        case .empty, .converted:
            return true
        case .single, .stacked:
            return (totals.first?.currency ?? target) == target
        }
    }
}

// MARK: - 锁屏圆形档（无预算支）印什么串

extension OverviewWidgetSnapshot {

    /// 锁屏 `accessoryCircular` 无预算支的**一个候选串**（2026-10-13 B048 从 widget 侧搬来）。
    ///
    /// widget 侧 `circularBody` 交两个候选给共享的 `CircularMoneyLabel`：`fractionDigits == nil`
    /// （币种默认的一位小数档，`MoneyRounding.compactFractionDigits`）与 `0`（整数兜底）——
    /// 小数串放得下就印小数串、放不下才退整数串，读屏永远念小数串。
    /// 这里只造串；显示态那道闸（占位 / 过期一律「—」）仍在 widget 侧，⛔ 别搬进来。
    ///
    /// ⭐ **四档同一条口径**（裁定 280「显示的时候带一位小数点」），**空月也不例外**：
    /// 改前 `.empty` 走 widget 侧的 `zeroMoney`（小数候选印 `£0`），而同一个圆里有账但净额正好为 0 的
    /// `.single` 印 `£0.0` —— 同一个圆两种写零（2026-09-20 有意留下的分家，碑原在 `zeroMoney` 上）。
    /// 今天两档都走 `MoneyRounding.compactPrint`：小数候选 `£0.0`，整数候选 `£0`（en_GB）；
    /// 0 位币两候选相同、一个字符不变（iOS 27.0 模拟器 en_GB 实测：`JP¥0`、`₫0`，以及 `minorUnits` 在这台上
    /// 也给 0 的 IDR：`IDR 0`）。改前改后对照图在 `docs/validation/release-followup-2026-10-11/widgets/`。
    /// ⚠️ 只改这一个圆：小号 / 中号 / 矩形 / 单行那几档的空月仍印 `zeroMoney` 的 `£0`（设计稿 §3.2）。
    ///
    /// ⭐ **负零归零**：净额由退款恰好抵平时，`MoneyRounding.displaySum` 曾给出 `-0.0`
    /// （`[0.30, -0.10, -0.20]` → `-0.0`，2cc6bc70 / cd017f03 上 iOS 27.0 与 26.1 模拟器、macOS 27 宿主都实测符号位为负；
    /// 快照 JSON 往返仍是 `{"total":-0}`、解回来还是 `-0.0`，宿主实测），
    /// 格式化器照印负号 ⇒ 同一个圆的第三种零 `-£0.0`（整数候选 `-£0`，宿主实测）。
    /// 这里进格式化前把 ±0 归成 +0；⛔ 只归**恰好为零**的值 ——
    /// `-0.04` 这种「一位小数放不下」的真负数照旧带 `≈` 与负号（判据在 `compactPrintIsApproximate`）。
    /// ⚠️ 2026-10-18 起它是**第二道**：`MoneyRounding.round(_:scale:)` 在根上把 −0 收成 +0（N-W1），新写的快照
    /// 不会再有 `-0`；这一句留着兜旧版本写下、还没被刷新的快照。其它档的同一个 `-0.0` 也在同一批收口 ——
    /// 小号 / 中号 / 矩形 / 单行的 `money()` 走 `MoneyFormatter`（它自己再归一次零），设了预算的表盘走下面的
    /// `budgetFraction`（`ratio > 0 ? ratio : 0`）；读者在 `NegativeZeroRootTests` / `WidgetBudgetGaugeTests`。
    /// 探针证据：`docs/validation/release-followup-2026-10-11/round2-2026-10-18/money/probe/`。
    ///
    /// - Parameter locale: 只给单测钉地区；生产调用点⛔ 别传（`check-money-locale.py` 规则②）。
    func circularAmountText(fractionDigits: Int?, marksApprox: Bool, locale: Locale? = nil) -> String {
        switch state {
        case .empty:
            return MoneyRounding.compactPrint(0, code: displayCurrency, locale: locale,
                                              fractionDigits: fractionDigits)
        case .single:
            return Self.circularPrint(totals.first?.total ?? 0, totals.first?.currency ?? displayCurrency,
                                      fractionDigits: fractionDigits, marksApprox: marksApprox, locale: locale)
        case .converted:
            // 折算档恒带 ≈：那个数是按 3 位有效数字的汇率折出来的，与精度损失无关。
            // （② 的开关照裁 —— §7-37 与宪章⑨ 两条加 ≈ 的理由都属「符号」，一起摘。）
            return (marksApprox ? "≈" : "")
                + MoneyRounding.compactPrint(Self.unsignedZero(convertedTotal ?? 0), code: displayCurrency,
                                             locale: locale, fractionDigits: fractionDigits)
        case .stacked:
            return Self.circularPrint(totals.first?.total ?? 0, totals.first?.currency ?? displayCurrency,
                                      fractionDigits: fractionDigits, marksApprox: marksApprox, locale: locale) + "+"
        }
    }

    /// 圆里一个数的成品串：**印出来的数不等于真值就带 `≈`**（§7-37，判据 `compactPrintIsApproximate`）。
    /// ② 开关关着时退回不带记号的 `compactPrint`（判据 / 取整一个字不差，差的只有串首那个 ≈）。
    /// 这是全仓**唯一**一份「圆里按判据拼串」的实现；widget 侧 `circularMoney` 只剩一层转发
    /// （它身上那块碑 —— ≈ 判据为什么搬家、圆里实拍过什么、长写法的截断账 —— 原位保留）。
    static func circularPrint(_ value: Double, _ code: String, fractionDigits: Int?,
                              marksApprox: Bool, locale: Locale? = nil) -> String {
        let value = unsignedZero(value)
        return marksApprox
            ? MoneyRounding.compactPrintMarked(value, code: code, locale: locale, fractionDigits: fractionDigits)
            : MoneyRounding.compactPrint(value, code: code, locale: locale, fractionDigits: fractionDigits)
    }

    /// `-0.0` → `+0.0`；其余值原样（`-0.0 == 0` 在 IEEE 754 下为真）。
    private static func unsignedZero(_ value: Double) -> Double {
        value == 0 ? 0 : value
    }
}

// MARK: - 锁屏圆形档（有预算支）：表盘的分子与百分比

extension OverviewWidgetSnapshot {

    /// 本月已花 / 月度预算（锁屏 `accessoryCircular` 有预算那一支的表盘）。**只在能诚实相除时有值**：
    /// 预算与花费必须是同一种钱 —— stacked（多币种无汇率）一律 nil（那种月份连一个合计都没有）；
    /// 单币种但不是主要币种时也不比（预算记的是 `displayCurrency`）。
    /// 2026-10-18 从 widget 侧 `budgetFraction` 搬来（四档判据逐字未变），理由同 B048 `circularAmountText`：
    /// widget 侧的 `private` 成员 financeTests 一个断言都够不着；显示态那道闸（占位 / 过期）仍在 widget 侧。
    ///
    /// ⭐ **净退款月夹到 0，且 −0 归 +0**（N-W1）：改前写的是 `max(0, spent / budget)`，而 Swift 的 `max`
    /// 两参相等时返回**第二参** ⇒ `max(0, -0.0)` 仍是 −0.0，表盘中间印 `-0%`（iOS 27.0 / 26.1 模拟器实测
    /// `(-0.0).formatted(.percent.precision(.fractionLength(0)))` = `-0%`，探针见
    /// `docs/validation/release-followup-2026-10-11/round2-2026-10-18/money/probe/`）。
    /// −0 的来路：退款恰好抵平的月份（`displaySum` 曾给 −0.0，根上已在 `MoneyRounding` 归零）与旧版本写下的快照。
    /// ⇒ 判据写成 `ratio > 0 ? ratio : 0`：负数与 −0 都落在 +0，NaN 也落在 0（与 `max(0, .nan)` 同答）。
    /// 读者 `financeTests/WidgetBudgetGaugeTests.swift`。
    var budgetFraction: Double? {
        guard let budget = monthlyBudget, budget > 0 else { return nil }
        let spent: Double
        switch state {
        case .empty:
            spent = 0
        case .single:
            guard let first = totals.first, first.currency == displayCurrency else { return nil }
            spent = first.total
        case .converted:
            guard let converted = convertedTotal else { return nil }
            spent = converted
        case .stacked:
            return nil
        }
        // 净退款月（spent < 0）夹到 0：表盘没有「负容量」这回事，而「用掉了 -3%」不是一句人话。
        let ratio = spent / budget
        return ratio > 0 ? ratio : 0
    }

    /// 表盘中间那个百分比。折算档（`approximate`）带 ≈ —— 分子本身就是估算值，撤回精度承诺的规矩对它同样成立；
    /// ② 的全局开关（`marksApprox`）照裁。2026-10-18 随 `budgetFraction` 一起从 widget 侧搬来，串一个字没变。
    static func budgetPercentText(_ fraction: Double, approximate: Bool, marksApprox: Bool) -> String {
        let text = fraction.formatted(.percent.precision(.fractionLength(0)))
        return (approximate && marksApprox) ? "≈" + text : text
    }
}

// MARK: - 画廊 / 占位用的样例

extension OverviewWidgetSnapshot {

    /// 小组件库（画廊）与 `placeholder(in:)` 用的样例快照。
    ///
    /// 为什么必须有：画廊里那一格是用户**决定装不装**的唯一依据，而 `nil` 快照渲染出来是
    /// 「PayLog —」一个破折号 —— 等于让人凭一个空盒子决定要不要它。样例给的是
    /// 「装上以后长这样」：一个欧元月份 + 37 笔 + 一排有起伏的近 7 天。
    ///
    /// ⚠️ 月份区间**按取用时的当月**算（不是硬编码日期）：widget 视图靠
    /// `monthStart ≤ now < monthEnd` 判「过期」，写死日期的样例过一个月就会在画廊里
    /// 显示成「打开 PayLog 更新」。
    /// ⚠️ 只服务于**预览语境**（`context.isPreview` / `placeholder`）—— 真实时间线永远不许用它，
    /// 那会是在用户主屏上摆假数字。
    static let sample: OverviewWidgetSnapshot = {
        let calendar = Calendar.current
        let now = Date()
        let start = calendar.date(from: calendar.dateComponents([.year, .month], from: now)) ?? now
        let end = calendar.date(byAdding: .month, value: 1, to: start) ?? now
        return OverviewWidgetSnapshot(
            monthStart: start,
            monthEnd: end,
            writtenAt: now,
            language: AppLanguage.current,
            displayCurrency: "EUR",
            state: .single,
            totals: [.init(currency: "EUR", total: 1284.50)],
            convertedTotal: nil,
            rateDay: nil,
            txCount: 37,
            ledgerTxCount: 412,
            // 一周里有高有低、有一天几乎没花 —— 平坦的样例会让人以为这排柱子不会动。
            last7Days: [38.20, 12.40, 96.75, 5.00, 61.30, 24.90, 47.60],
            previousSameSpanTotal: 302.15,
            monthlyBudget: 2000,
            // 样例永远是自然月形态：画廊那一格该长成默认档的样子。
            periodLabel: nil,
            // ⭐ 同一条理由的第二个实例（R-S）：**L1 功能库默认全关**
            //（`ModuleRegistry` 的硬约定），所以「装上以后长这样」里⛔ 不该出现
            // 任何一块模块的数据 —— 那会让画廊里那一格承诺一件默认不会发生的事。
            savingsGoalLine: nil,
            outstandingClaimCount: nil,
            // ⭐⭐ **样例是全表唯一一份两格都填的快照，这是刻意的**（2026-09-02）：
            // 写入侧按 `WidgetBarGranularity` 分岔、一次只写一格，而这份样例的读者是
            // **画廊与 `placeholder(in:)`** —— 它要在用户**还没见过那颗设置**的时候
            // 就把「装上以后长这样」画出来，两档都得有东西可画。
            // ⚠️ 12 根有起伏的月柱（与上面那 7 天同一条理由：平坦的样例会让人以为它不会动）。
            // ⛔ 别据此以为「写入侧也该两格都写」—— 那是两个完全不同的读者。
            recentMonths: [812.40, 1_130.05, 968.70, 1_402.15, 743.60, 1_058.90,
                           1_264.30, 899.75, 1_530.20, 1_012.45, 1_187.60, 1_284.50])
    }()
}

/// 读写快照的唯一通道。
enum WidgetSnapshotStore {
    /// App Group ID —— 与两份 .entitlements 里的字符串逐字相同。
    static let appGroupID = "group.personal.finance"
    static let key = "overviewWidgetSnapshot.v1"
    /// 主屏/锁屏数字 widget 的 kind（reloadTimelines 用）。
    static let widgetKind = "personal.finance.monthSpend"

    static func read() -> OverviewWidgetSnapshot? {
        guard let defaults = UserDefaults(suiteName: appGroupID),
              let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(OverviewWidgetSnapshot.self, from: data)
    }

    static func write(_ snapshot: OverviewWidgetSnapshot) {
        guard let defaults = UserDefaults(suiteName: appGroupID),
              let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults.set(data, forKey: key)
    }
}
