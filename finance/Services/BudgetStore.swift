// 文件名: BudgetStore.swift
//
// 月度预算的**存取 + 比较 + 文案**，全 App 唯一的一份口径（轮 7 契约 §1）。
//
// **纯 Foundation + UserDefaults**：零 SwiftUI、零 SwiftData（对齐 CurrencyConversion /
// SaveInsight 的可单测约定）。预算是一个「用户偏好」量级的单值，不值得一张表 ——
// 规则表已经是这个 App 唯一「成本随时间增长」的地方，第二张会腐烂的表坚决不加
// （`merchantCurrencyHistory` 那块碑的同一条理由）。
//
// 口径（PM 裁定，契约 §2-LIST-2）：
// · 预算按**主要币种**理解（SettingsView 输入时用它的符号）；和什么数比、
//   什么时候整行隐藏是消费方（概览卡）的裁定 —— 本文件只管「差多少」和「怎么说」。
// · ⛔ 文案红线：**无红色语义、无「超支」字样**。「比预算多 €20」是陈述，
//   「超支了!」是审判 —— 这个 App 只回显事实，不当裁判（评价词红线延续：
//   永不出现「该 / 超 / 太 / 建议」）。
// · 金额格式化走 `MoneyFormatter.string` 跟设备地区，不套 appLocale
//   （Localization.swift 明令：appLocale 只管日期；2026-10-18 U84 之前是裸 `.formatted(.currency(code:))`）。

import Foundation

enum BudgetStore {

    /// UserDefaults / @AppStorage 共用键（契约 §1）。**Double；≤0 或不存在 = 未设置。**
    /// LIST 在概览卡挂 `@AppStorage(amountKey)` 当刷新依赖（值本身走 `monthlyAmount`），
    /// PAGES 在 SettingsView 经 `set(_:)` 写 —— 键只许有这一处定义。
    static let amountKey = "monthlyBudgetAmount"

    /// 当前月度预算。nil = 未设置（关闭）。
    ///
    /// `double(forKey:)` 对不存在的键返回 0 —— 正好落进「≤0 = 未设置」的约定，
    /// 不需要区分「没设过」和「设成 0」（设成 0 的语义就是关闭）。
    /// `isFinite` 兜底：万一键被别的路径写进 NaN/∞，当未设置处理，别让它流进比较。
    static var monthlyAmount: Double? { monthlyAmount(.standard) }

    /// 带 defaults 注入的读口。**测试一律走它**（碑：新 UserDefaults 型 store 必须带
    /// `(defaults:)` 注入参数；同 `AppLockGrace.current(_:)`）。语义与上面逐字相同。
    static func monthlyAmount(_ defaults: UserDefaults = .standard) -> Double? {
        let value = defaults.double(forKey: amountKey)
        return (value.isFinite && value > 0) ? value : nil
    }

    /// 写入。nil / ≤0 / 非有限 一律 = 关闭预算（移除键，回到「未设置」）——
    /// 写入口和读出口必须是同一条约定，不然会出现「读是关、键还在」的半状态。
    ///
    /// ⚠️ 上界由调用方管：这里对 `1e12` 这种数照写不误（它是合法的 Double、也确实 >0）。
    /// 「大到荒谬」是**语境**判断不是存储判断，闸门在 `CapabilityRegistry` 的值域校验里
    /// （与 `saveTransaction` 的 `abs(amount) < 1e12` 同一条线），⛔ 别下沉到这里 ——
    /// 那会让「读写同一条约定」这句话多出一个例外。
    static func set(_ amount: Double?, _ defaults: UserDefaults = .standard) {
        if let amount, amount.isFinite, amount > 0 {
            defaults.set(amount, forKey: amountKey)
        } else {
            defaults.removeObject(forKey: amountKey)
        }
    }

    // MARK: - 比较（纯函数）

    /// 「这一期拿哪个数跟预算比」的**唯一判据**（2026-08-19 轮 R-S 抽出来的）。
    ///
    /// nil = **比不了**，于是预算行整行不渲染。三档判完，⛔ 别在任何调用点重判一遍：
    /// · 折算档（`resolved != nil`）→ 折算合计，币种 = 折算目标币，**带「≈」**；
    /// · 单币种直比档（这一期只有一枚币、且正好是主币种）→ 那一枚的净额，不带「≈」；
    /// · 其余（多币种堆叠 / 单币种但不是主币种 / **这一期一笔账都没有**）→ nil。
    ///
    /// ⭐ **为什么它必须是一处而不是两处**：R-S 起 widget 快照里那句存钱目标
    /// （`WidgetModuleSnapshot`）的分子就是「预算 − 这个数」，而概览卡的预算行
    /// （`TransactionListView.MonthOverviewCard.budgetState`）用的也是它。
    /// 两处各判一遍的下场是「App 里那一行在、widget 上那一行不在」——
    /// 同一个事实两块屏幕两种答案（宪章⑨）。抽出来之后**两个调用点共用同一段判定**。
    ///
    /// ⚠️ **「这一期一笔账都没有」落 nil 是既有行为，⛔ 别顺手改成 0**：
    /// `totals` 为空时 `count == 1` 不成立 —— 空月份的概览卡本来就不画预算行。
    /// （widget 自己那个 `budgetFraction` 在 `.empty` 档给 0，那是**表盘**的口径，
    /// 两者刻意不同：一个环画 0% 是有意义的，一句「预算还剩全部」不是。）
    ///
    /// - Parameter totals: 这一期按币种的净额（`TransactionManager.asTotals` 的产物）。
    /// - Parameter resolved: 整卡的一次性折算裁定（`OverviewConversion.resolve`）。
    /// - Parameter displayCurrency: 主币种。
    static func comparableSpent(totals: [(currency: String, total: Double)],
                                resolved: OverviewConversion.Resolved?,
                                displayCurrency: String)
        -> (spent: Double, currency: String, approx: Bool)? {
        if let resolved {
            return (resolved.spent.total, resolved.spent.target, resolved.spent.isApproximate)
        }
        guard totals.count == 1, let only = totals.first,
              only.currency == displayCurrency else { return nil }
        return (only.total, only.currency, false)
    }

    /// 「花到哪了」的两种答案。刻意不叫 under/over spent —— 值是**差额的绝对量**，
    /// 正负语义在 case 名里，别再给 payload 带符号。
    enum Comparison: Equatable {
        /// 还没到预算线：payload = 还剩多少（≥ 0）。
        case remaining(Double)
        /// 过了预算线：payload = 多了多少（> 0）。
        case over(Double)
    }

    /// 差额裁定。**恰好花完 = `remaining(0)`**（契约 §2-ENGINE-4）——
    /// 花到预算线不是越过预算线，边界必须归「还剩」档（0 也是一个如实的答案）。
    /// 净退款月（spent < 0）不做特判：`remaining` 会大于预算本身 —— 算术如实。
    static func compare(spent: Double, budget: Double) -> Comparison {
        spent <= budget ? .remaining(budget - spent) : .over(spent - budget)
    }

    // MARK: - 文案（双语就地写）

    /// 屏幕上那一行拆成「行名 + 右值」的那一份（2026-09-03 验收轮 1，总指挥点名 c；
    /// 定稿组件表 ③「行名 17pt 左、右值 15pt semibold 落右轨 350，超支只有数字取 caution」）。
    ///
    /// ⚠️ `lineText` **没有退役**：它仍是 VoiceOver 念的整句（宿主行的 `accessibilityLabel`）
    /// 与 widget 快照那句（`WidgetModuleSnapshot`）—— 同一个数、同一个口径，只是屏幕上拆开印。
    /// 右值是**绝对量**（差额本身，≥ 0），方向在 `title` 里：「预算还剩」/「比预算多」。
    /// ≈ 不在这里：由消费点的 `ApproxSlot` 画（简报 §4.2-9 ⛔ 不把 ≈ 拼进金额串）。
    struct LineParts: Equatable {
        /// 行名。
        let title: String
        /// 右值（差额的绝对量）。
        let amount: Double
        /// 过了预算线（右值染 `caution`，条走满）。
        let isOverBudget: Bool
    }

    /// 见 `LineParts`。措辞与 `lineText` 同源：陈述、无评价词（契约 §1「无超支审判」）。
    static func lineParts(_ c: Comparison, lang: String) -> LineParts {
        switch c {
        case .remaining(let amount):
            return LineParts(title: L("预算还剩", "Budget left", lang),
                             amount: amount, isOverBudget: false)
        case .over(let amount):
            return LineParts(title: L("比预算多", "Over budget", lang),
                             amount: amount, isOverBudget: true)
        }
    }

    /// 一行预算陈述：「预算还剩 €80」/「预算还剩 ≈€80」/「比预算多 €20」（契约 §1）。
    ///
    /// - Parameter approx: 差额是折算合计比出来的（概览卡折算档）时传 true ——
    ///   hero 的「已花」带「≈」的月份，这一行继承同一条精度上限，如实带「≈」。
    ///   前缀贴在金额前（「≈€80」），与概览卡 `CurrencyBreakdown` 的既有写法同款。
    /// - Parameter lang: 视图传自己的 @AppStorage("appLanguage")（切语言即刷新）。
    ///
    /// 灰色中性由消费方负责（`.secondary`，永不红）；这里只保证词面中性。
    static func lineText(_ c: Comparison, currency: String, approx: Bool, lang: String) -> String {
        let prefix = approx ? "≈" : ""
        switch c {
        case .remaining(let amount):
            let money = prefix + MoneyFormatter.string(amount, code: currency)
            return L("预算还剩 \(money)", "\(money) left in budget", lang)
        case .over(let amount):
            let money = prefix + MoneyFormatter.string(amount, code: currency)
            return L("比预算多 \(money)", "\(money) over budget", lang)
        }
    }
}
