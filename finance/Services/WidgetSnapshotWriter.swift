// 文件名: WidgetSnapshotWriter.swift
//
// 快照的**写入侧**（只在主 App target）。
// 与概览卡完全同口径：同一批 `monthTotals`、同一个 `OverviewConversion.resolve`、
// 同一张（缓存的）汇率表 —— 唯一区别是这里**绝不打网**（写入路径可能跑在
// 后台 intent 里，网络与延迟都不可接受；readCache() 是同步纯本地读）。

import Foundation
import SwiftData
import WidgetKit

enum WidgetSnapshotWriter {

    /// 重算当前自然月的快照并通知 widget 刷新。
    /// 调用点：`LedgerAutoBackup.write`（一切数据变动的既有收口）+ App 进前台
    /// + 汇率到达（`TransactionListView.refreshRates` 尾部，LIST-UI 分区挂）。
    static func refresh(context: ModelContext) {
        // 与 LedgerAutoBackup.write 同两条守卫（那里的 isRunningTests 是 private，这里留一份拷贝）：
        // 降级容器的数据不是真账本；测试进程不许污染宿主的 widget 快照。
        guard !SharedModelContainer.shared.isDegraded else { return }
        guard NSClassFromString("XCTestCase") == nil,
              ProcessInfo.processInfo.environment["XCTestSessionIdentifier"] == nil else { return }
        let now = Date()
        // 窗口跟随月周期设置（B10）：概览卡与 widget 显示的必须是**同一个数**，
        // 于是它们必须是同一个窗。自然月档与改动前逐字节相同。
        let range = MonthPeriod.range(of: now)
        let manager = TransactionManager(context: context)
        // ⚠️ 取**带每一笔**的那一份（轮 17）：折算档要走显示基准（§7-22）。
        // widget 上那个数与概览卡 hero 必须逐分相同，所以它们的入参形态也必须相同。
        let amounts = manager.periodAmounts(containing: now)
        let totals = TransactionManager.asTotals(amounts)
        let target = HomeCurrency.current

        // 与卡片同一个判官：单币种月份 resolve 必然返回 nil（needsRates=false）。
        let table = ExchangeRateService().readCache()
        let resolved = OverviewConversion.resolve(spent: amounts,
                                                  upcoming: [],
                                                  previous: [],
                                                  target: target,
                                                  table: table)

        let state: OverviewWidgetSnapshot.DisplayState
        if totals.isEmpty {
            state = .empty
        } else if let _ = resolved {
            state = .converted
        } else if Set(totals.map(\.currency)).count <= 1 {
            state = .single
        } else {
            state = .stacked
        }

        // 笔数两格。⛔ 两个数**语义不同，别合并** —— 判据与理由的碑在
        // `counts(context:periodAmounts:)`。
        let txCounts = Self.counts(context: context, periodAmounts: amounts)

        // ⭐⭐ **右列那排柱子从此有两档**（2026-09-02 用户拍板，键 = `WidgetBarGranularity`）。
        //   **写入侧按粒度分岔、一次只算一档**，⛔ 不两档都算：
        //   按月那一趟是**近 12 个自然月**的限窗 fetch，比按天那趟（14 天）大一个量级，
        //   而这条路跑在「每次写库 / 回前台 / 汇率到达」的收口上。
        //   ⚠️ 代价如实记：拨那颗设置必须顺手 `refresh`（设置页那颗 Picker 与
        //   `approxSymbolEnable` 那条能力的 `.refreshWidgetSnapshot` 都接了）——
        //   否则会出现「键说按月、快照里只有日柱」，而 widget 侧⛔ 不许互相回落。
        let granularity = WidgetBarGranularity.current()

        // ① 多币种月的迷你柱（2026-08-31 用户拍板）：折算档（resolved 非 nil）把表递下去，
        //   窗内逐笔折算到主币种再装桶；其余档递 nil = 原路（单币种直通 / 折不动不画）。
        //   闸门钉在 `resolved != nil` 上：柱子的 ≈ 语义由左列那个「≈ 合计」承载，
        //   所以**只有**左列真的印着 ≈ 的月份才画折算柱（裁定全文在 `recentDailySpan`）。
        let span = granularity == .daily
            ? recentDailySpan(context: context, now: now, target: target,
                              convertingWith: resolved != nil ? table : nil)
            : nil
        // ⭐ 快照那一份 `totals`（`[CurrencyTotal]`）先落定，两个理由：
        //   ① 下面那道折算闸门吃的就是这个类型（它问的是「左列主数字印的那枚币是不是主币种」，
        //      而 widget 侧 `primaryText` 读的正是**这个数组**的 `first`）；
        //   ② 只 map 一次 —— 下面构造快照时直接复用它。
        // ⚠️⚠️ **这里原来写着「⛔ 别拿上面那份元组数组去问，两份的 `first` 不保证同一枚」，
        //   那句话是假的**（2026-09-09 审查轮订正）：这一行是一次**保序** `map`，
        //   两份的 `first` 结构上必然是同一枚币。⛔ 别照那句假理由去推别的结论。
        let snapshotTotals = totals.map {
            OverviewWidgetSnapshot.CurrencyTotal(currency: $0.currency, total: $0.total)
        }

        // ② 按月档（2026-09-02，默认档）：近 `spanMonths` 个自然月的月度合计。
        //   ⛔ 这里**一个加号都不写** —— 算术整趟走 `TransactionManager`
        //   （分析页那排 12 月柱读的是同一份分桶），碑在 `recentMonthlySpan`。
        //   ⚠️ 它返回的是「柱子」或「**画不出来的理由**」（2026-09-02 审查轮 P1）：
        //   理由要跟着进快照，widget 侧才知道该不该印那句「多币种」——
        //   ⛔ 别让 widget 拿 `state`（当期口径）去猜一个整窗口径的判据。
        //
        // ⭐⭐ **2026-09-09（用户拍板「显示折算成主币种后的表」）：多币种窗从此也画柱子。**
        //   闸门就是下面这个三元里的 `convertingWith` 实参，两条合取（整段裁定在
        //   `recentMonthlySpan` 那块碑上）：
        //   ① 手里真有一张缓存汇率表（`readCache()` 拿到了）；
        //   ② **左列主数字印的那枚币就是主币种** —— 否则左列印欧元、右列一排英镑柱，
        //      同一张卡两半各说各的（宪章⑨末句）。判据是
        //      `OverviewWidgetSnapshot.heroPrintsHomeCurrency`（两 target 共编 ⇒ 测得到），
        //      ⛔ 别在这里就地写第二份 switch。
        //   ⚠️ 闸门里**没有** `resolved != nil` —— 那是按天档那道闸门，两档故意不同：
        //      按月档最常见的形态恰恰是「当期单币种（`resolved == nil`）、窗内混着外币」，
        //      拿按天档那道闸门来判，用户抱怨的那一格一个像素都不会变。
        let monthlyTable = OverviewWidgetSnapshot.heroPrintsHomeCurrency(
            state: state, totals: snapshotTotals, target: target) ? table : nil
        let monthly = granularity == .monthly
            ? recentMonthlySpan(context: context, manager: manager, now: now, target: target,
                                convertingWith: monthlyTable)
            : nil
        let months: [Double]?
        let suppression: OverviewWidgetSnapshot.BarSuppression?
        let barsApprox: Bool?
        switch monthly {
        case .bars(let values, let approx):
            months = values; suppression = nil; barsApprox = approx
        case .suppressed(let reason):
            months = nil;    suppression = reason; barsApprox = nil
        // 按天档（这一趟压根没跑）与取数失败：都**说不出**理由 ⇒ 留 nil，
        // widget 侧退回改动前那条 `state` 判据（碑在 `showsMultiCurrencyNote`）。
        case .unavailable, nil:
            months = nil;    suppression = nil;   barsApprox = nil
        }

        // 自定义月周期档才写标签；自然月档留 nil，widget 走它自己那份「8月 / Aug」——
        // 于是默认档的顶行与改动前逐字节相同（结构性保证）。
        let language = AppLanguage.current
        let periodLabel = MonthPeriod.isNatural
            ? nil
            : MonthPeriod.label(of: now, lang: language)

        // 模块状态两格（R-S）。判据全在 `WidgetModuleSnapshot.fields`（含「模块关着 = nil」
        // 那道闸），这里只负责取数 —— ⛔ 别在这里再判一次开关。
        let modules = moduleFields(context: context, totals: totals, resolved: resolved,
                                   target: target)

        let snapshot = OverviewWidgetSnapshot(
            monthStart: range.start,
            monthEnd: range.end,
            writtenAt: now,
            language: language,
            displayCurrency: target,
            state: state,
            totals: snapshotTotals,
            convertedTotal: resolved?.spent.total,
            rateDay: resolved?.spent.rateDay,
            txCount: txCounts.spending,
            ledgerTxCount: txCounts.ledger,
            last7Days: span?.days,
            previousSameSpanTotal: span?.previousTotal,
            // 预算住在 `UserDefaults.standard`，widget 进程读不到自己域外的东西 ——
            // 不在这里搭过去，锁屏那个 Gauge 就永远没有分母。
            monthlyBudget: BudgetStore.monthlyAmount,
            periodLabel: periodLabel,
            savingsGoalLine: nil,
            savingsGoal: modules.savingsGoal,
            outstandingClaimCount: modules.outstandingClaimCount,
            recentMonths: months,
            barSuppression: suppression,
            barsApprox: barsApprox)

        WidgetSnapshotStore.write(snapshot)
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshotStore.widgetKind)
    }

    // MARK: - 笔数两格（口径）

    /// 快照里那两个笔数。⛔ **语义不同，别合并成一个数、也别互相顶替**：
    ///
    /// · `spending` = 这一期**计入「已花」**的行数 —— widget 那句「N 笔 / N items」
    ///   （`MonthSpendWidget` 的 `countText`）印的就是它。它数的是 `periodAmounts`
    ///   已经分好组的**同一批行**（D-F 那道咽喉在 `TransactionManager.amounts(in:)`），
    ///   于是笔数与它上面那个金额出自**同一次取数、同一批行** —— 与概览卡
    ///   「已花 · N 笔」（`TransactionListView.spendingRows`）结构上不可能漂成两个数。
    ///   ⚠️ **2026-08-25 之前这里是一趟只带日期谓词的 `fetchCount`（含全部行）**：
    ///   批二把概览卡那一侧改成已滤计数之后，两屏就成了同一句译文（唯一 key `%@ 笔`）
    ///   印两个数 —— 一期记 9 笔普通消费 + 1 笔储值卡充值，卡上「已花 · 9 笔」、
    ///   主屏 widget「10 笔」（命令行探针逐场景实证，含「全是计入行 ⇒ 两侧本来就相等」
    ///   的阴性对照）。⛔ 别改回自己 fetch：`countsTowardSpending` 是 computed var，
    ///   `#Predicate` 穿不透它，照字面拼 `entryKind == "topUp" || …` 就是把唯一判据
    ///   抄成第二份（`LedgerEntryKind` 文件头那条「一处都不许自己写字符串比较」）。
    ///   ⚠️ 随之而来的**唯一**行为变化：一期只记了**充值 / 存入**时
    ///   （`LedgerEntryKind` 里不计入的那 2 档 —— ⚠️ 这个数被用户分两批砍过：
    ///   原来是 5 档，2026-09-09 翻了 loanOut / loanRepay、2026-09-12 翻了 reimbursable，
    ///   那三档的行今天都会把这个数顶起来），
    ///   这个数是 0 ⇒ widget 不印笔数行，
    ///   那一屏成了「已花 · 8月 / €0」（币种符号跟下面那段碑同口径，不是同一组夹具）。
    ///   它与卡上 `spentLabel` 的 `guard count > 0`
    ///   逐字同款 —— 是收敛，不是丢信息。
    ///
    /// · `ledger` = **整本账**的全部行数（跨期），⛔ **永不接判据**（D-F 裁定，R-L）：
    ///   它是「有没有账」的**存在性判据** —— widget 用它区分「本月还没记（€0）」与
    ///   「整本账为空（—）」（`MonthSpendWidget` 的 `getSnapshot` 与 `display` 读的
    ///   都是它）。一个整月只充过值的用户确实记了账、只是没花钱，那一格该显示
    ///   「€0」而不是「—」。⛔ 别顺手给它也接上判据，那会让「只充值的那一个月」
    ///   在主屏上变成一个破折号。
    ///
    /// ⚠️ 这两个数**都不是金额**：`spending` 数的是行数（`amounts` 里每组保留了每一笔），
    /// `ledger` 数的是整表行数 —— 这里一分钱都没有被加起来。
    static func counts(context: ModelContext,
                       periodAmounts groups: [CurrencyAmounts]) -> (spending: Int, ledger: Int) {
        let spending = groups.reduce(0) { $0 + $1.amounts.count }
        let ledger = (try? context.fetchCount(FetchDescriptor<Transaction>())) ?? 0
        return (spending, ledger)
    }

    // MARK: - 模块状态两格（2026-08-19 轮 R-S）

    /// 取数 + 转交裁定。**这里一个判据都不写** —— 两格该是什么由
    /// `WidgetModuleSnapshot.fields` 说了算（含「模块关着 = nil」那道闸）。
    ///
    /// ⚠️ **开关关着时仍然会跑这两趟 fetch**，是刻意的：闸放在纯函数里才测得到
    ///（`refresh` 自带「测试进程不写快照」的守卫，从外面验不了它）。代价是两趟
    /// 谓词下推的 fetch —— 而这条路本来就跑在「数据变动 / 回前台」那种低频收口上，
    /// 与「让常态是零成本」那条纪律（说的是**每次 body 求值**的 `@Query`）不是同一笔账。
    ///
    /// ⚠️ 两条谓词与各自那一页**逐字相同**（`SavingsGoalCardRow.init` /
    /// `ExpenseClaimOverviewRow.init`）：谓词各写一版迟早有一版忘了跟着改。
    private static func moduleFields(context: ModelContext,
                                     totals: [(currency: String, total: Double)],
                                     resolved: OverviewConversion.Resolved?,
                                     target: String) -> WidgetModuleSnapshot.Fields {
        // 存入行（全时段）。⚠️ 谓词里只能用简单常量（同那两页的碑）。
        let depositKind: String? = LedgerEntryKind.savingsDeposit.rawValue
        let depositRows = (try? context.fetch(FetchDescriptor<Transaction>(
            predicate: #Predicate<Transaction> { $0.entryKind == depositKind }))) ?? []
        // 垫付行（全时段）。待回款那道判据在 `ExpenseClaimLedger.outstanding`（垫付 且 未结清）。
        let claimKind: String? = LedgerEntryKind.reimbursable.rawValue
        let claimRows = (try? context.fetch(FetchDescriptor<Transaction>(
            predicate: #Predicate<Transaction> { $0.entryKind == claimKind }))) ?? []

        // 镜像档的分子：预算 − 这一期已花。「拿哪个数比」那三档判定与概览卡的预算行
        // **共用** `BudgetStore.comparableSpent`（⛔ 别在这里重判）。
        var basis: WidgetModuleSnapshot.BudgetBasis?
        if let budget = BudgetStore.monthlyAmount,
           let spent = BudgetStore.comparableSpent(totals: totals, resolved: resolved,
                                                   displayCurrency: target) {
            basis = .init(surplus: budget - spent.spent,
                          currency: spent.currency,
                          approx: spent.approx)
        }

        return WidgetModuleSnapshot.fields(
            savingsGoalOn: ModuleToggle.isOn(.savingsGoal),
            goal: SavingsGoalStore.amount,
            deposits: SavingsGoalStore.deposited(depositRows.map { ($0.currencyCode, $0.amount) }),
            mainCurrency: target,
            budget: basis,
            expenseClaimsOn: ModuleToggle.isOn(.expenseClaims),
            outstandingClaimCount: ExpenseClaimLedger.outstanding(claimRows).count)
    }

    // MARK: - 近 N 个自然月（systemMedium 迷你柱的**按月档**，2026-09-02）

    /// 按月档那一趟的结果：**柱子，或者画不出来的理由**（2026-09-02 审查轮 P1）。
    ///
    /// ⛔ 别把它压回 `[Double]?`：那样「为什么没有」这件事就只剩 widget 侧拿 `state`
    /// 去猜 —— 而 `state` 是当期口径、守卫是整窗口径，两者中间那片空档就是那个
    /// 「右半张一个像素都没有」的 P1（整段裁定在 `recentMonthlySpan` 上）。
    enum MonthlySpan: Equatable {
        /// 画得出来（长度 = `spanMonths`，旧 → 新，末位 = 当月）。
        /// ⭐ `approx` = **这排数是逐笔折算出来的吗**（2026-09-09）——
        /// 它跟着进快照那一格 `barsApprox`，widget 侧据它决定右列印不印那枚 `≈`。
        /// ⛔ 别把它读成「≈ 开关」：开关是显示偏好、住 App Group、widget 直读。
        case bars([Double], approx: Bool)
        /// 画不出来，而且**知道为什么** —— 这个理由会进快照，widget 侧据它决定印不印那句话。
        case suppressed(OverviewWidgetSnapshot.BarSuppression)
        /// 画不出来，而且**说不出为什么**（`fetchCount` 抛了）。
        /// ⛔ 别在屏幕上替它编一个理由：进快照时留 nil，widget 侧退回老判据。
        case unavailable
    }

    /// 月柱的根数。**实测定的，⛔ 不是拍脑袋**（2026-09-02，iPhone 17 Pro / iOS 26.2 模拟器，
    /// 402×874pt，**真把一张中号 widget 装到主屏上**再逐像素量渲染结果 ——
    /// 量具：`simctl io … screenshot` 出来的 @3x 全屏 PNG，按**柱色掩膜**
    /// （`#0E6244` 常规档 / `#005639` 当月档，容差 ±12）逐行取行程，取行程数 = N 的那一行；
    /// 本批 **8 张 widget 实截**在案：两档 × 单/多币种 × 浅/暗 **八格全覆盖**，另加设置页 3 张）
    /// （实截在 `scratchpad/EVIDENCE-WBG/`：01/02 按月单币种 浅暗、03/04 按天单币种 浅暗、
    ///   05/05b 按月多币种 浅暗、06b/06 按天多币种 浅暗；设置页 07/08/09。
    ///   ⚠️ 多币种那四格右列**整排不画**，逐根数柱子只能在 01–04 这四张上做。
    ///   ⚠️ 这个数 2026-09-02 审查轮订正过一次：原写「7 张」，而同一句的枚举
    ///   （2×2×2）与盘上的文件都是 8 —— 05b/06b 是初版 01–06 之后补截的，碑上的数没跟着改）：
    /// · 中号那一格实测 **345.3 × 164.3pt**；
    /// · 右列图表区（第一根柱左沿 → 最后一根柱右沿）实测 **213.3pt**，**两档完全相同**；
    /// · ⭐⭐ **柱宽两档也完全相同：7.3–8.0pt** —— Swift Charts 在这一档给的是**固定柱宽**，
    ///   ⛔ **不随根数缩**（这是实测改判：动手前以为柱宽 ∝ 1/N，量出来不是）。
    ///   变的只有**柱心间距**：`pitch = (213.3 − 7.7) / (N − 1)`
    ///   —— 按天 N=7 实测 **34.2pt**，按月 N=12 实测 **18.7pt**（两组都对得上这个式子）。
    /// ⇒ 判据于是不是「柱子会不会太细」，而是**柱间空隙**：`WidgetMetrics.barCorner` 是 2pt，
    ///   相邻两根各吃 2pt 圆角 ⇒ **空隙 < 4pt 时两根柱的圆角合拢成一条锯齿带**，读不出是几根
    ///   （同 `WidgetMetrics` 上那段「`DS.Radius.pill` 6 会把 6pt 宽的柱子削成胶囊」的判据）。
    ///   代进式子：空隙 = 205.6/(N−1) − 7.7 ≥ 4 ⇒ **N ≤ 18**。
    ///   N=12 的空隙实测 **11.0pt**，是那条 4pt 地板的 **2.75×**；浅/暗两档实截逐根数得出来。
    ///
    /// ## ⚠️⚠️⚠️ 2026-09-21：这排柱子**重画了**（裁定 282）—— 本碑里**所有**柱宽 / 空隙 / 柱高 / 根数上限都是 Swift Charts 那一代的
    ///
    /// （含下面「`≈` 的版式代价」那一节的 128.3 → 111.0，与 `spanMonths` 头上那句 N=24 —— 两处已就地标注。）
    ///
    /// 右列不再是 Swift Charts：画法在 `PayLogWidget/MonthSpendWidget.swift` 的 `SpanBars`，几何在共编的
    /// `WidgetSpanBarsGeometry`（有单测）。⇒ 「柱宽固定 7.3–8.0pt、不随根数缩」「空隙 < 4pt 圆角合拢」
    /// 「N ≤ 18 / N ≤ 16」这三句**只描述改动前那张图**，⛔ 别再当现役几何引用。今天的规则：
    /// 柱宽 = 柱距 × 0.6（⇒ 柱永远比缝宽）、柱距封顶 22pt、柱宽封顶 12pt、柱宽不足 3pt 整排不画、整排贴右缘。
    /// **N = 12 这个决定本身不受影响**（理由从来不是版式放不下，是「近 12 个自然月」这个窗）。
    /// 模拟器主屏实截（iPhone 17 / iOS 26.5 @3x，`scratchpad/EVIDENCE-WBARS/10`–`13`，种子账本 `perf1000`，
    /// 左列 `≈ €6 773,23` ⇒ 带 `≈` 的窄槽那一档）：
    /// · 按月 12 根：柱宽 **8.67pt**（26px）/ 柱距 **14.33**（43px）/ 缝 **5.67** / 柱组宽 **166.33pt**；
    /// · 按天 7 根：柱宽 **12.00pt**（36px，封顶）/ 柱距 **22.00**（66px，封顶）/ 缝 **10.00** / 柱组宽 **144.00pt**，
    ///   最右一根的右沿与按月档同为 px **1073**（「现在」永远在同一个位置）；
    /// · 浅 / 暗两档逐项同值。
    /// · 左列**不带** `≈` 的宽槽那一档（单币种窗，`ApproxMarkedBars` 的 `marked == false`）—— **实截数**（402pt /
    ///   iOS 27.0 模拟器主屏，地区 en_PT，左列 `£97,00`，逐图数出 12 根）：默认字号槽 **220.3pt**、柱宽 **34px（11⅓pt）**、
    ///   柱距 **57px（19pt）**；AX5 槽 **197.3pt**、柱宽 **31px（10⅓pt）**、柱距 **51px（17pt）** —— 两档都与几何算式
    ///   逐像素对得上（槽宽按 @3x 整像素：661px ⇒ 柱距 57px / 柱宽 34px；592px ⇒ 51px / 31px）。
    ///   出处：2026-10-02 首拍 `docs/validation/widget-final-1.0-2026-10-02/pixel-geometry.json`；2026-10-18 money 单元 N-W3
    ///   在 2cc6bc70（B047 改前）/ cd017f03 / 本单元改后三个构建上同机复拍，六项读数逐项相同、组件区两档各 0 像素差
    ///   （`docs/validation/release-followup-2026-10-11/round2-2026-10-18/money/nw3/`）。
    ///   （历史：2026-09-21 重画那一批这一档没有实截，只有宿主 Mac 渲染台的图 —— 柱宽 10.67 / 柱距 18.00，
    ///   以及按改动前量到的 213.3pt 槽代公式推出的柱宽 11 / 柱距 18.33（槽 ≥ 212.67pt 才成立）；都已被上面的实截取代。）
    ///
    /// ## ⚠️⚠️ 上面那个 213.3 是**左列没有 `≈` 的那一档** —— 带 `≈` 的月份图表区更窄（2026-09-09 实测补）
    ///
    /// 本轮拿**同一个柱色掩膜脚本、同一个取样窗**把 2026-09-02 那批实截重量了一遍，
    /// 两个数在**那一批自己的图上**就都在，只是当时碑上只写了其中一个：
    /// · `EVIDENCE-WBG/01`、`02`（按月**单币种**，左列 `€123,40`）—— 图表区 **213.3pt** /
    ///   pitch **18.7** / 空隙 **10.7**；`03`、`04`（按天单币种）同样 **213.3**。
    /// · `EVIDENCE-WBG/06b`、`06`（按天**多币种折算档**，左列 `≈ €166,87`）—— 图表区 **194.3pt** /
    ///   pitch 31.3 / 空隙 23.3。
    /// ⇒ **左列那个 `≈ ` 前缀吃掉 19.0pt**，右列就窄 19.0pt（HStack 里左列 `layoutPriority(1)`
    ///   按自己的理想宽度先拿地方，剩下的才归右列 —— 这不是 bug，是那条布局纪律的直接后果）。
    /// ⇒ 带 `≈` 那一档代进同一条式子：空隙 = 186.3/(N−1) − 8.0 ≥ 4 ⇒ **N ≤ 16**。
    ///   N=12 时空隙 **9.0pt**（代表柱宽取 8.0；取区间另一端 7.7 是 9.3）—— 仍是 4pt 地板的 2.25×。
    ///   ⚠️ 它与上面那个 **11.0** 不是「两个互相矛盾的实测」：柱宽在这块碑上从一开始就是
    ///   **区间 7.3–8.0**（@3x 逐行取行程，柱与柱本来就不等宽），空隙 = pitch − 柱宽 于是也是区间
    ///   （213.3 档：18.7 − 8.0 = 10.7 … 18.7 − 7.7 = 11.0）。⛔ 引用时连代表柱宽一起写。
    ///
    /// ## ⭐ 折算月柱那枚 `≈` 的版式代价（2026-09-09 实测，⛔ 别改成横排）
    ///
    /// ⚠️⚠️ **先读这一条，否则会把下面那组数用错档**（2026-09-09 审查轮打出来的）：
    /// 右列那枚 `≈` 只在**左列没有 `≈`** 时出现（`barsNeedApproxMark` 的条件②）⇒
    /// 生产里「右列带记号」与「左列带 `≈ ` 前缀」是**互斥**的，右列真带记号的那一屏，
    /// 图表区是**宽的那一档 213.3pt**（根数上限照旧 N ≤ 18），⛔ **不是**下面那个 194.3。
    /// 下面这组数是拿一个**探针二进制**（临时去掉条件②、让两者强行同框）量的，
    /// 它只回答**一个**问题：「这枚记号竖排吃不吃宽度」。⛔ 别拿它当生产版式的实测。
    ///
    /// 同一台机（iPhone 17 Pro / iOS 26.2 / 402×874pt）、同一份账本、只换二进制，逐根量出来：
    /// · **宽度零影响**：有 `≈` / 无 `≈` 两张图的图表区都是 **194.3pt**、pitch 都是 **17.0**、
    ///   空隙都是 **9.0**、柱宽都是 **7.7–8.0** —— 逐格相同。⇒ 竖排不动横向版式，
    ///   而这条性质与在哪一档量的无关（它吃的是高度）。
    /// · **只吃高度 17.3pt**：最高那根从 **128.3pt** 变 **111.0pt**（同一根、同一份数据）。
    ///   ⚠️ 这一条是 **Swift Charts 那一代**的：2026-09-21 起 `SpanBars` 自己给 `≈` 留着上格，记号出现与否
    ///   图带同高同位（柱高**零**损失）。「竖排不吃宽度、⛔ 别改横排 / `.overlay`」这条结论照旧。
    /// ⇒ 横排会削掉图表区宽度、把根数上限往下压；而这一列唯一要表达的是**形状**，
    ///   少 17pt 高不影响它。⛔ 也别改成 `.overlay`（那会把记号压在柱子上，
    ///   撞画稿 Numerals 那条「条与数字连成一片」的同族判据）。
    /// ⚠️ **仍欠一张实截**：「生产里右列真带 ≈ 的那一屏」（213.3 档 + 记号）没有拍到 ——
    ///   造那一档要改脏机的账本，本轮没改。⛔ 别把上面那组探针数当成它。
    /// 实截在 `scratchpad/EVIDENCE-CONVBARS/`（`A1`/`A2` 最终二进制浅暗、
    /// `P1`/`P2` **探针**二进制浅暗 —— 探针只为量版式，它临时去掉了「左列已印 ≈ 就不重复印」
    /// 那道判据；`B0`/`B1` 是改动前与 HEAD 二进制的同刻对照）。
    /// ⭐ **取 12 而不是取上限 18**：12 = 分析页那排柱子的根数，两处于是画的是
    /// **同一个窗的同一批数**（`monthlyNetTotals(months: 12)`）—— 用户在 widget 上看见的形状
    /// 与他点进分析页看见的**逐根对得上**（宪章⑨）。
    /// ⛔ 别为了「再多塞几根」把它调大。⚠️ 原来这里写的理由「N=24 时空隙只剩 **1.2pt**、N=27 起柱子相接」
    /// 是 Swift Charts 固定柱宽那一代的；2026-09-21 重画后同一个 213.3pt 槽里 N=24 代公式是 柱 5.33 / 缝 3.67pt、
    /// 并不相接 ⇒ 今天不加根数的理由只剩上面那一条：**与分析页同一个 12 月窗**。
    static let spanMonths = 12

    /// 近 `spanMonths` 个自然月的月度合计（旧 → 新，末位 = 当月）。
    ///
    /// ⭐⭐⭐ **这里一个加号都没有：月度合计的算术全仓只有
    /// `TransactionManager.monthlyNetTotals` 一份**（宪章⑨「同一数据两处显示必须同口径」）。
    /// 那一份的**两个读者**是：① 分析页 hero 卡那排 12 月柱（`AnalysisView.reloadMonthlyBars`）、
    /// ② 这里。⛔ 谁也不许在自己这一侧另写一遍「按月分桶再求和」——
    /// 那个函数自己的碑文里已经钉着三条容易漂掉的东西（**没有账的月份必须出现**、
    /// `countsTowardSpending` 手接、桶出口走 `MoneyRounding.displaySum`），
    /// 抄第二份就是把这三条一起再赌一次。
    ///
    /// ## ⭐⭐⭐ 多币种月的裁定 —— **2026-09-09 用户拍板整条推翻了 2026-09-02 那次**
    ///
    /// ⚠️ 先把旧裁定原样记下来（⛔ 别当它没存在过）：2026-09-02 在 (a) 每根柱用**该月自己的
    /// 汇率**折算 / (b) 多币种月退回占位「多币种」之间**选了 (b)**，理由是 (a) 在本仓结构上
    /// 做不到 —— `ExchangeRateService` 全仓只缓存**一张表、一个 `day`**（`Stored{base, day, rates}`，
    /// `readCache()` 返回的就是它），仓里**没有任何历史汇率存储**，而这条写入路径按设计
    /// **绝不打网**（本文件头那句）。⇒ 「该月自己的汇率」这个数在这台设备上根本不存在。
    ///
    /// ⭐⭐ **今天成立的是 (c)：拿今天这一张表折整窗，并在屏幕上把它披露出来。**
    /// 用户 2026-09-09 逐字裁定：宽 widget 右侧只显示「多币种」的问题要修，
    /// **「显示转换成主币种后的表」**。⇒ 逐条说清这次改的是什么、没改的是什么：
    /// · **「历史汇率不存在」这个事实一个字没变** —— 所以这排柱子确实是**恒定汇率**折出来的，
    ///   每根柱静默混着汇率漂移。⭐ 改的是「静默」二字：那排柱子按宪章⑨带一枚 `≈`
    ///   （判据 `OverviewWidgetSnapshot.barsNeedApproxMark`；左列已经印着「≈ 合计」的月份
    ///   不重复印）。⇒ **不是否认漂移，是披露它**。
    /// · **「静默少算钱」仍然不可接受** —— 全有或全无那条一个字没松（见下）。
    /// · **旧裁定挡下来的东西里，只有「不画」这个结论被推翻**；它列的两条理由
    ///   （没有历史汇率、这条路不打网）今天照旧成立，只是不再蕴含那个结论。
    ///
    /// ### ⭐ 分析页那一头 2026-09-20 **跟上了**（两处重新同口径）
    ///
    /// 2026-09-09 这里写的是「分析页那一头没有跟着动……待拍板项」—— 用户当时拍的只是 widget 那一格。
    /// **2026-09-20 用户把另一格也拍了**（逐字：「为什么折算档默认不花柱，我觉得可以按照折算完的画」，
    /// 「花」是「画」的笔误；裁定 **278**）⇒ 分析页折算档那排柱走
    /// `TransactionManager.monthlyConvertedSpan` —— 与这里的 `monthlyConvertedTotals`
    /// **同一趟 fetch、同一份算术**（后者现在就是前者摘掉逐月那一格），全有或全无、≈ 披露一条不少。
    /// ⚠️ 仍然不同的只有**披露的粒度**，而那是宿主决定的、⛔ 不是口径分家：
    ///    这里整排只盖一枚 `≈`（窗口级那一格）；分析页当月柱头直标 + 十二格 VoiceOver 各念一个数，
    ///    所以它逐月判（碑在 `monthlyConvertedSpan`）。
    ///
    /// ## 单币种守卫（它今天只是**第一条**路，不再是唯一一条）
    ///
    /// 「一排没有坐标轴的柱子只能表达**一种钱**的相对高低」这句话一个字没变，
    /// 并且**刻意仍然看全部行**（一笔外币充值同样让那句话不成立）。
    /// ⭐ 变的是它不成立时怎么办：**先试着把整窗折成一种钱**（下面那条折算路），
    /// 折得动就照画 —— 折算之后全窗都是 `target`，那句话重新成立。折不动才退回理由。
    /// ⚠️ ⛔ **仍然别照分析页那道松守卫**（它按「当前 active 币种」画，外币月画成矮柱）：
    /// 那是**静默少算**（外币行整条不进桶），与这里的折算路是两件事 ——
    /// 折算路一分钱都不丢，丢不起（缺一对汇率）就整排不画。
    ///
    /// ⚠️ 判存在性走 `fetchCount` 而不是 fetch 一遍再取 `Set`：它不材料化任何一行，
    /// 谓词与按天档那道 `currencies == [target]` 是同一个意思的两种写法。
    ///
    /// ## ⭐⭐ 画不出来时**必须说出为什么**（2026-09-02 审查轮 P1，本函数的返回类型因此不是 `[Double]?`）
    ///
    /// 原来这里返回 nil、widget 侧拿 `state` 去判该不该印那句「多币种」——
    /// 而 `state` 是**当期**（本月）口径、这道守卫是**近 12 个自然月整窗**口径。
    /// 两个口径中间那片空档（**窗内有外币、当期却是单币种**）既不画柱子也不印那句话：
    /// 中号卡右半张一个像素都没有，而它正是默认档翻成按月之后最常见的形态
    ///（主币种 GBP、10 个月前出差记过一笔 EUR、此后全是 GBP —— 最长持续到那笔外币
    /// 滑出 12 个月窗）。⇒ 理由跟着快照过河（`OverviewWidgetSnapshot.barSuppression`），
    /// 判据落在两 target 共编的 `showsMultiCurrencyNote(for:)`（那里有会红的读者）。
    ///
    /// ⚠️ **两档理由分开，⛔ 别合并**：窗内**一笔本币都没有**时（最常见的形态是
    /// 「主币种 GBP、整窗全是 EUR」那种误配）那个窗里其实只有一种钱，印「多币种」是假话
    /// —— 那一档给 `.foreignOnly`，widget 侧不印任何字（维持现状，判据碑在那个枚举上）。
    /// ⚠️ **2026-09-09 起这两档都排在折算路后面**：折得动就画柱子，两个理由都不会出现；
    /// 它们只在「没递表 / 闸门没开 / 任一笔折不动」时才登场。
    ///
    /// ⚠️⚠️ **`.foreignOnly` 那一档要分两半读，⛔ 别再照旧句子写成「它维持现状」**
    /// （2026-09-09 审查轮订正：本函数原来的碑只写了 `.single` 那一半，那句话对另一半是假的）：
    /// · **当期有账**（`.single`，左列印的是那枚**外币**：整窗全 EUR、主币种 GBP ⇒ 左列 €……）
    ///   ⇒ 闸门 `heroPrintsHomeCurrency` 关，不递表 ⇒ `.suppressed(.foreignOnly)` ⇒
    ///   右列空着，**与改动前逐字节相同**；
    /// · ⭐ **当期一笔计入行都没有**（`.empty`，左列印的是 `£0` = **主币种**）⇒ 闸门**开着**
    ///   （`heroPrintsHomeCurrency` 对 `.empty` 恒真，理由就是「左列那个数是主币种」）⇒
    ///   递表 ⇒ **右列画出 12 根折算柱 + 一枚 ≈**。⚠️ 这一档**不撒谎**（左 `£0`、右一排 £ 柱，
    ///   同一种钱，记号已披露折算），但它**是本批新造的一个显示跳变**，如实记：
    ///   主币种设错（整窗全外币）的用户，每个月月初右列长出 12 根柱，
    ///   **记下当月第一笔外币的那一刻整排消失**（`state` 翻成 `.single`/外币 ⇒ 闸门关）。
    ///   ⛔ 别顺手去「修」它：消掉跳变要动的是 `.single`/外币 那一档（让它也画柱），
    ///   而那一档左列印的是外币。⇒ 这一条已经裁定：2026-10-01 用户按 PLAN-decisions M1 定为
    ///   **维持、记为已知边界**（正解是把主币种改对：设置 → 主币种；裁定 270 同一段）。
    ///
    /// ⚠️ `.stacked` / `.converted` 档的当期就是多币种，窗（含当期）自然也是：
    /// · `.converted` ⇒ 有表、左列印主币种 ⇒ **闸门开**，走折算路画柱子（这正是用户
    ///   2026-09-09 指着的那一格：左列 `≈ €166,87`、右列整片空白只有「Multi-currency」）；
    /// · `.stacked` ⇒ 当期就折不动（没表 / 缺汇率对）⇒ 折算路必然也折不动 ⇒
    ///   照旧落 `.suppressed(.multiCurrency)`，widget 侧那句兜底一个字没改。
    ///
    /// ## 成本（如实记，2026-09-09 改后）
    ///
    /// 改动前：多币种窗**两趟零行材料化的 `fetchCount`** 就退出，比画得出来那条路便宜。
    /// 改动后：闸门开着时多币种窗要跑一趟 `monthlyConvertedTotals` ——
    /// **整窗全部币种**的行材料化 + 逐笔折算，比单币种那条路（整窗单币种）更重。
    /// 这条路跑在「每次写库 / 回前台 / 汇率到达」的收口上（成本全表在 `LedgerExport.write`
    /// 那块碑上）。⭐ 两条便宜的短路仍在最前面，⚠️ **逐字读准它们省掉的是哪一趟**：
    /// · **窗内没有外币** ⇒ 第一趟 `fetchCount` 就短路，走的还是原来那条单币种路
    ///   （整窗单币种 fetch），折算那趟压根不存在；
    /// · **闸门关着**（调用方递的 `table` 是 nil）⇒ **省掉的是折算那一趟**（整窗全币种
    ///   fetch + 逐笔折算），而那两趟**零行材料化**的 `fetchCount`（外币存在性 + 本币存在性）
    ///   **照旧跑**，与改动前逐字节相同 —— ⛔ 别把这一条读成「一趟都不跑」。
    ///
    /// - Parameter convertingWith: 折算用的汇率表。**nil = 今天行为逐字节不变**
    ///   （多币种窗照旧退回理由）。⛔ 这里**不许**自己去 `ExchangeRateService()` 取表 ——
    ///   那会让每一条读者变成「跑在哪台机器上、那台机器有没有留下汇率缓存」决定结果的
    ///   非确定性测试（本仓因为同一族毛病红过一次）。表在 `refresh` 里读一次、递下来，
    ///   与按天档 `recentDailySpan(convertingWith:)` 的形状逐字同款。
    static func recentMonthlySpan(context: ModelContext,
                                  manager: TransactionManager,
                                  now: Date,
                                  target: String,
                                  calendar: Calendar = .current,
                                  convertingWith table: ExchangeRateTable? = nil) -> MonthlySpan {
        // ⚠️⚠️ 窗口端点走 `TransactionManager.monthWindow` —— **与下面 `monthlyNetTotals`
        // 取数用的是同一份加减法**（2026-09-02 审查轮 P3）。在此之前这里自己算了一遍
        // 逐字同形的第二份：两份漂开的那一天，守卫窗会比数据窗短 ⇒ 守卫放行、
        // 柱子里却混着第二种钱，屏幕上是一排「只算了其中一种钱」的柱子。
        // 会红的读者：`WidgetBarGranularityTests` 的「守卫窗与数据窗逐秒相同」。
        let window = TransactionManager.monthWindow(endingIn: now, months: spanMonths,
                                                    calendar: calendar)
        // ⚠️ #Predicate 捕获的必须是局部常量（同 `recentDailySpan` 那处的坑）。
        let lower = window.start
        let upper = window.end
        let code = target
        let foreign = FetchDescriptor<Transaction>(
            predicate: #Predicate<Transaction> {
                $0.date >= lower && $0.date < upper && $0.currencyCode != code
            })
        // 取数失败（try? 吞掉的那一档）⇒ 说不出理由，⛔ 别替它编一个。
        guard let others = try? context.fetchCount(foreign) else { return .unavailable }
        guard others == 0 else {
            // ⭐⭐ **窗里有外币 ⇒ 先试折算**（2026-09-09 用户拍板，⛔ 别删回去）。
            //   闸门在调用点（`table` 递没递进来），这里只负责「折得动吗」：
            //   折得动 ⇒ 一排主币种的柱子 + `approx: true`（右列据它印那枚 ≈）；
            //   折不动（缺哪一对汇率）⇒ 掉进下面那两档理由，与改动前逐字节相同。
            // ⛔ 别把这一段挪到 `others == 0` 那条判断之前：单币种窗走原路（零折算、
            //   零取整、与 2026-09-09 之前逐字节相同）是**结构性**的零回归保证。
            if let table,
               let span = manager.monthlyConvertedTotals(endingIn: now, target: target,
                                                         table: table, months: spanMonths,
                                                         calendar: calendar) {
                // ⚠️⚠️ `approx` 取的是**真的折算过吗**，⛔ 不是写死的 true
                //（2026-09-09 审查轮打出来的）：守卫那趟 `fetchCount` 数的是**全部行**，
                //  而折算那一趟按 `countsTowardSpending` 筛 —— 于是「窗内唯一那笔外币
                //  是储值卡充值」时，柱子一分钱都没折过、是**原币精确值**，
                //  那时盖一枚 `≈` 就是撤回一个从没做出的承诺。
                return .bars(span.bars.map(\.total), approx: span.converted)
            }
            // 窗里确实有非本币的行、而且折不动。是「本币 + 外币两种钱」还是「一笔本币都没有」？——
            // 再数一趟本币（零行材料化），⛔ 别把两档说成同一句话。
            // ⚠️ 判据是**本币在不在**，⛔ 不是「一共几种币」：一笔本币都没有时，
            //    窗里可能只有一种外币、也可能好几种，而那两种形态没有一句共同的真话可印。
            let home = FetchDescriptor<Transaction>(
                predicate: #Predicate<Transaction> {
                    $0.date >= lower && $0.date < upper && $0.currencyCode == code
                })
            guard let mine = try? context.fetchCount(home) else { return .unavailable }
            return .suppressed(mine > 0 ? .multiCurrency : .foreignOnly)
        }

        // 单币种窗：原币直通，⛔ 零折算、零取整 —— 与 2026-09-09 之前逐字节相同。
        return .bars(manager.monthlyNetTotals(endingIn: now, currency: target,
                                              months: spanMonths, calendar: calendar)
            .map(\.total), approx: false)
    }

    // MARK: - 近 7 天（systemMedium 的迷你柱）

    /// 一个滚动 7 天窗口的按日合计 + 上一个等长窗口的合计。
    private struct RecentSpan {
        /// 索引 0 = 6 天前 … 6 = 今天。
        let days: [Double]
        /// 第 8~14 天的合计。
        let previousTotal: Double
    }

    /// 迷你柱的天数。改这一个数，桶数组与「上一个等长区间」一起跟着变。
    private static let spanDays = 7

    /// 近 `spanDays` 天按自然日合计。两条路，一个装桶：
    ///
    /// · **单币种窗**（窗内只有 `target` 一种币，或一笔都没有）：原币直通，
    ///   与 2026-08-31 之前**逐字节相同**（零折算、零取整）。
    /// · **多币种窗 + 折算档**（2026-08-31 ①，用户拍板「多币种月也要柱子」）：
    ///   `convertingWith` 非 nil 时逐笔折算到 `target` 再装桶 —— 口径与**账单页日头那串
    ///   折算合计同源**：同一个 `TransactionRowView.rowValue`（逐笔折算）+ 同一步逐笔
    ///   `MoneyRounding.round`（⚠️ 这一步是**桥自己补的**，`rowValue` 只对真折算过的行
    ///   取整）、同一张缓存汇率表，⛔ 不是第二份算法（细节在 `convertedDailySpan`）。
    ///   任一笔折不动（表里查不到那一对）→ 整排 nil ——
    ///   「多币种」那句话从此只在**折算做不了**时出现（widget 侧 `trailingSpan` 的兜底）。
    ///
    /// ⭐ **按天档 `convertingWith` 的闸门是「这个月走折算档」（`resolved != nil`）**，裁定：
    /// 柱子上没有数字，≈ 语义由左列主数字承载 —— `.converted` 档左列印「≈ 合计」，
    /// 柱子与它同一套折算，语义闭合；`.stacked` 档（没表）折算做不了，柱子照旧不画、
    /// 「多币种」兜底照旧；`.single`/`.empty` 档左列**没有 ≈**，若窗里混着外币也折出柱子，
    /// 就是一排折算值挨着一个精确数 —— 所以那两档不递表，维持原判（不画）。
    ///
    /// ⚠️⚠️ **两档的闸门 2026-09-09 起故意不同，⛔ 别「顺手统一」**（那会把两边各撞坏一次）：
    /// · **按天档**（这里）照旧 `resolved != nil` —— 它的窗只有 14 天，「当期多币种」与
    ///   「窗内多币种」几乎总是同一件事，收在这道闸门上零成本，而且它靠左列那枚 ≈ 披露。
    /// · **按月档**（`recentMonthlySpan`）的闸门是「**左列印的那枚币 == 主币种**」——
    ///   它的窗有 12 个月，最常见的形态恰恰是「当期单币种（`resolved == nil`）、窗内混着外币」；
    ///   拿这里这道闸门去判，用户 2026-09-09 指着的那一格一个像素都不会变。
    ///   那一档由**右列自己那枚 ≈** 披露（判据 `OverviewWidgetSnapshot.barsNeedApproxMark`），
    ///   于是上面那句「一排折算值挨着一个精确数」在那边不再成立 —— 它有记号了。
    /// ⇒ ⛔ 谁哪天想把按天档也改成按月档那道闸门：先给按天档右列也接上那枚 ≈，两处一起动。
    ///
    /// ⚠️ 窗口是**滚动 14 天**，与快照里那组自然月合计不同口径 —— 两组数据，不是同一个数两处显示。
    /// ⚠️ 空账本 / 这 14 天一笔没有 → 币种集合为空，同样算「单币种」，返回一排 0
    /// （0 是真数据，与「本月还没记显示 €0」同一条约定）。
    private static func recentDailySpan(context: ModelContext,
                                        now: Date,
                                        target: String,
                                        convertingWith table: ExchangeRateTable?) -> RecentSpan? {
        let calendar = Calendar.current
        let todayStart = calendar.startOfDay(for: now)
        guard let windowStart = calendar.date(byAdding: .day, value: -(spanDays - 1), to: todayStart),
              let windowEnd = calendar.date(byAdding: .day, value: 1, to: todayStart),
              let previousStart = calendar.date(byAdding: .day, value: -spanDays, to: windowStart)
        else { return nil }

        // ⚠️ 同 monthTotals 那处的坑：#Predicate 捕获的必须是局部常量，不能是属性/元组成员。
        let lower = previousStart
        let upper = windowEnd
        let predicate = #Predicate<Transaction> { $0.date >= lower && $0.date < upper }
        guard let rows = try? context.fetch(FetchDescriptor<Transaction>(predicate: predicate))
        else { return nil }

        let currencies = Set(rows.map(\.currencyCode))
        // ⚠️ 单币种守卫刻意仍看**全部行**：一笔外币充值同样会让「同一种钱的相对高低」
        // 这句话不成立 —— 那种窗走下面的折算路（折算后全窗同一种钱，这句话重新成立）。
        guard currencies.isEmpty || currencies == [target] else {
            // 多币种窗：折算档才画（闸门在调用点，理由见文档注释）。
            guard let table else { return nil }
            return convertedDailySpan(
                rows: rows.map { (date: $0.date, amount: $0.amount,
                                  currency: $0.currencyCode, counts: $0.countsTowardSpending) },
                target: target, table: table, now: now, calendar: calendar)
                .map { RecentSpan(days: $0.days, previousTotal: $0.previousTotal) }
        }

        // ⭐ D-F（2026-08-18 轮 R-L）：迷你柱与快照里那个大数字必须同口径 ——
        // 它们并排印在同一张 widget 上（宪章⑨）。上面那个大数走
        // `periodAmounts` → `amounts(in:)` 那道咽喉自动继承判据，**这一趟是自己的
        // fetch，够不着咽喉**，所以必须手接（判据在 `bucketed` 的 `where row.counts`）。
        return bucketed(rows.map { (date: $0.date, amount: $0.amount,
                                    counts: $0.countsTowardSpending) },
                        todayStart: todayStart, windowStart: windowStart, calendar: calendar)
    }

    /// **多币种窗的折算装桶**（2026-08-31 ①）。内部而非 private：它是这条路上唯一的
    /// 新口径拼装点，单测要钉「任一笔缺汇率 ⇒ 整排不画」与「逐笔先折算取整再进桶」。
    ///
    /// 口径三步，每一步都指回账单页日头那份（⛔ 别在这里长出第二份）：
    /// ① 逐笔落地走 `TransactionRowView.rowValue`（**同一个函数**）**再逐笔取一次整** ——
    ///    合起来才是日头「逐笔先取整再求和」的前半。⚠️ `rowValue` 自带的那半步
    ///    只对**真折算过**的行生效（同 target 币的行整条早退、原样直通），而日头对
    ///    每一行无条件取整 —— 所以那一次 `MoneyRounding.round` 必须在这里自己补，
    ///    ⛔ 别读成「rowValue 一个函数就等于日头的前半」（那正是它漂过的地方）；
    /// ② **全有或全无**：任一笔计入行折不动（`rowValue` 原样退回原币）→ 返回 nil，
    ///    与 `CurrencyConversion.breakdown` 的裁定③同一条 —— 静默少算钱比不画糟得多；
    /// ③ 桶合计再过一次 `MoneyRounding.round`：抹掉浮点加法的尾巴，
    ///    与 `TransactionListView.dayTotals` 收尾那一步同款（不改任何一个最小单位）。
    ///
    /// ⚠️ 不计入合计的行在**折算前**就跳过（`where row.counts`）：日头那串合计根本
    /// 不看它们，一笔折不动的外币充值不该把整排柱子拖没。
    static func convertedDailySpan(
        rows: [(date: Date, amount: Double, currency: String, counts: Bool)],
        target: String,
        table: ExchangeRateTable,
        now: Date,
        calendar: Calendar = .current
    ) -> (days: [Double], previousTotal: Double)? {
        let todayStart = calendar.startOfDay(for: now)
        guard let windowStart = calendar.date(byAdding: .day, value: -(spanDays - 1), to: todayStart)
        else { return nil }

        var landed: [(date: Date, amount: Double, counts: Bool)] = []
        for row in rows where row.counts {
            let shown = TransactionRowView.rowValue(amount: row.amount,
                                                    currency: row.currency,
                                                    displayCurrency: target,
                                                    rateTable: table)
            // ② 全有或全无：这一笔落不到 target（缺那一对汇率）就整排作废。
            guard shown.code == target else { return nil }
            // ⚠️⚠️ **再对每一笔取一次整，这一步不能省**：`rowValue` 只在**真的发生折算**时
            // 取整（`currency == displayCurrency` 的行整条早退、原样直通），而日头那份对
            // **每一行**无条件 `MoneyRounding.round(entry.amount, to: entry.code)` 再求和。
            // 折算档的多币种窗里必然混着 target 币种的行 —— 少这一步两边就不是同一份口径：
            // 同一天两笔 £12.125，日头 = 12,13 + 12,13 = £24,26，柱子会是
            // round(24.25) = £24,25。同币种同最小单位下，这一步对已折算过的行是恒等的。
            landed.append((date: row.date,
                           amount: MoneyRounding.round(shown.amount, to: target),
                           counts: true))
        }
        let span = bucketed(landed, todayStart: todayStart,
                            windowStart: windowStart, calendar: calendar)
        // ③ 抹浮点尾巴（同 `dayTotals` 对桶合计再取一次整的理由）。
        return (days: span.days.map { MoneyRounding.round($0, to: target) },
                previousTotal: MoneyRounding.round(span.previousTotal, to: target))
    }

    /// 装桶本体（两条路共用，2026-08-31 从 `recentDailySpan` 原样提出，算术一字没动）。
    /// 入参金额是**已落地**的（原币直通或折算取整后），这里只分日、不再碰币种。
    private static func bucketed(_ rows: [(date: Date, amount: Double, counts: Bool)],
                                 todayStart: Date,
                                 windowStart: Date,
                                 calendar: Calendar) -> RecentSpan {
        var buckets = [Double](repeating: 0, count: spanDays)
        var previousTotal: Double = 0
        for row in rows where row.counts {
            guard row.date >= windowStart else {
                // spending-basis: `counts` 就是 `countsTowardSpending`（两个调用方 map 时接的，判据碑在 `recentDailySpan`）——本循环的 where 按它筛。
                previousTotal += row.amount
                continue
            }
            // 「几天前」按自然日差算，不按 86400 秒 —— 夏令时那两天一天不是 24 小时。
            let back = calendar.dateComponents([.day],
                                               from: calendar.startOfDay(for: row.date),
                                               to: todayStart).day ?? 0
            let slot = spanDays - 1 - back
            guard slot >= 0, slot < spanDays else { continue }
            // spending-basis: 同上一处（`where row.counts` 已筛，`counts` = `countsTowardSpending`）。
            buckets[slot] += row.amount
        }
        return RecentSpan(days: buckets, previousTotal: previousTotal)
    }
}
