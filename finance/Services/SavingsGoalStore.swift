// 文件名: SavingsGoalStore.swift
//
// 模块「存钱目标」（S0 ③，2026-08-18 轮 R-I）的**存取 + 比较 + 文案**，
// 全 App 唯一的一份口径 —— `BudgetStore` 的镜像（连注释的分节都照它排）。
//
// **纯 Foundation + UserDefaults**：零 SwiftUI、零 SwiftData（对齐 BudgetStore /
// CurrencyConversion / SaveInsight 的可单测约定）。目标是一个「用户偏好」量级的单值，
// 不值得一张表 —— 理由与 `BudgetStore` 那段逐字相同。
//
// ## ⭐⭐ 口径裁定（2026-08-18 R-I 拍板，⛔ 改它之前先读完这一段）
//
// **进度 = 本期净结余 vs 目标，而「本期净结余」= 预算 − 本期已花。**
//
// 为什么只能是这个：这本账**只记花出去的钱**（正数 = 支出、负数 = 退款），
// 库里根本没有「收入」这回事。于是「存下了多少」在这个 App 里唯一算得出来的形态，
// 就是「这一期的预算还剩多少没花掉」——⛔ 任何别的口径都要靠编一个不存在的数
// （宪章⑨「数据不说谎」）。
//
// 由此得到三条硬性后果，一条都别绕过去：
// · **没设预算 ⇒ 概览卡那一行整行不渲染**（算不出结余就不猜一个数）。
//   这不是「功能没做完」，是「这个问题在没有预算时无解」。⚠️ 于是设置目标的那张 sheet
//   在预算关着时会多一句实话 —— 那是全模块唯一一句解释，⛔ 别再加第二句。
// · **与预算行同屏时两行的口径差异必须自明**（宪章⑨）：两行的分子是**同一个数**
//   （预算还剩 X），预算行说「预算还剩 X」，这一行说「离存钱目标还差 目标−X」。
//   两句话是同一个事实的两种问法，结构上不可能互相矛盾。
// · **⛔ 不做游戏化的 3D 罐子 / 进度动物 / 里程碑庆祝**（omni-map §2.2 第 5 行点名
//   「专用 App 大量，⚠️ 游戏化与宪章冲突需裁决」—— 这里就是那次裁决）：
//   宪章①极简不解释、④单一强调色、⑧动效四类语义，三条一起挡着它。
//   这一行的形态与预算行**逐像素同款**（6pt 进度条 + 右端一句陈述）。
//
// ## 文案红线（继承 `BudgetStore` 那一条，⛔ 别放松）
//
// **无红色语义、无评价词**。「离存钱目标还差 €120」是陈述，「你存得太少了」是审判 ——
// 这个 App 只回显事实，不当裁判（永不出现「该 / 超 / 太 / 建议」）。
// 「够了」那一档同理：它是一句**事实**（这一期剩下的钱够这个目标了），
// 不是一句表扬，所以⛔ 没有感叹号、没有「棒」「终于」这类词。
//
// 金额格式化走 `MoneyFormatter.string` 跟设备地区，不套 appLocale
// （Localization.swift 明令：appLocale 只管日期；`scripts/check-money-locale.py` 钉着它）。
// 2026-10-18 U84 之前这里三句走的是裸 `.formatted(.currency(code:))`，与同一张概览卡上的 hero 分家
// （负号 U+002D 对 U+2212、en_PT 千分位 U+00A0 对 U+202F）。
//
// ⭐ **上 widget 了（2026-08-19 轮 R-S）** —— R-I 那句「v1 不上 widget」到此作废。
// 落地形态与当时预告的一字不差：快照 v4 的可选字段 `savingsGoalLine`
// （`decodeIfPresent` 范式）+ `check-widget-privacy.py` 第 5 条断言 +
// 手改那条（⚠️ 2026-09-01 P2 起是 `WalletSavingsRow.commitGoal` / `turnOffGoal`，
// 原 `SettingsView.commitSavingsGoal` / `turnOffSavingsGoal` 随设置页那一行迁进钱包，
// 搬家时那句「快照必须跟着刷」一个字没改）与
// `savingsGoalSet` / `savingsGoalClear` 两条能力**一起**补上刷新（订正⑥ 的对称）。
// ⚠️ **widget 上那一行是下面 `goalLine` 现算出来的**（判据单点在
// `WidgetModuleSnapshot.fields`）：⛔ 别在 widget target 里另写一份两档判定 ——
// 这个文件根本不在 widget target 的编译源里，那份判定只可能是抄的。
//
// ## ⭐⭐ 第二档：真存入（2026-08-18 轮 R-M4，D-H「存钱真存入」）
//
// R-L 的 V5 给了库一格 `entryKind == .savingsDeposit`（真存入行，⛔ 不计入消费合计），
// 于是「存下了多少」第一次有了**真实数据**可算 —— 上面那段「别的算法都要编一个
// 不存在的数」的前提**部分失效了**。两档的关系（R-M 拍板，spec §4.2 (c)）：
//
// **两档共存，判据是数据不是设置**（`goalLine(...)` 单点两分支）：
//   · 主币种存入合计 == 0 → **镜像档**（上面那套口径逐字节不变，存量用户零感知）；
//   · 主币种存入合计  > 0 → **真存入档**（进度 = Σ主币种存入 vs 目标），
//     且镜像那一行**消失**（⛔ 不是并存两行 —— 宪章⑨：同一数据两处显示必须同口径）。
// ⛔ 不做「要不要切档」的询问（只有一个正确答案的问题 = 噪音）；
// ⛔ 不留开关 —— **回退由算术保证**：把存入行删光就回到镜像档。
// ⚠️ 合计 ≤ 0 也归镜像档（存入被负数行冲平 = 实际没存下东西；边界与「删光」同向）。
//
// ## ⚠️ 币种坑（真存入档，一条会红的测试钉着）
//
// 目标额是一个**没有币种的 Double**（`BudgetStore` 同款）—— 镜像档拿「预算 − 已花」比，
// 预算也没有币种，隐含用主币种。所以真存入档**只统计主币种的存入行**；
// 其他币种的存入行在流水页里**在场**（页头 `StatBlock` 按币种堆叠），但**不进进度条**。
// ⛔ 不折算（折算出来的进度带着 3 位有效数字的汇率噪声，而目标是一个精确数）。

import Foundation

enum SavingsGoalStore {

    /// UserDefaults / @AppStorage 共用键。**Double；≤0 或不存在 = 未设置。**
    /// 语义与 `BudgetStore.amountKey` 逐字相同 —— 键只许有这一处定义。
    /// ⚠️ 它同时是 `scripts/check-capability-registry.py` 认的那个键：
    /// 加它就必须同时加 `savingsGoalSet` / `savingsGoalClear` 两条能力，否则那道机检红。
    static let amountKey = "savingsGoalAmount"

    /// 当前的存钱目标。nil = 未设置（关闭）。
    ///
    /// `double(forKey:)` 对不存在的键返回 0 —— 正好落进「≤0 = 未设置」的约定。
    /// `isFinite` 兜底：万一键被别的路径写进 NaN/∞，当未设置处理，别让它流进比较。
    static var amount: Double? { amount(.standard) }

    /// 带 defaults 注入的读口。**测试一律走它**（碑：新 UserDefaults 型 store 必须带
    /// `(defaults:)` 注入参数；同 `BudgetStore.monthlyAmount(_:)`）。
    static func amount(_ defaults: UserDefaults = .standard) -> Double? {
        let value = defaults.double(forKey: amountKey)
        return (value.isFinite && value > 0) ? value : nil
    }

    /// 写入。nil / ≤0 / 非有限 一律 = 关闭目标（移除键，回到「未设置」）——
    /// 写入口和读出口必须是同一条约定，不然会出现「读是关、键还在」的半状态。
    ///
    /// ⚠️ 上界由调用方管（同 `BudgetStore.set` 那段碑）：「大到荒谬」是**语境**判断，
    /// 闸门在 `CapabilityRegistry` 的值域校验里，⛔ 别下沉到这里。
    static func set(_ amount: Double?, _ defaults: UserDefaults = .standard) {
        if let amount, amount.isFinite, amount > 0 {
            defaults.set(amount, forKey: amountKey)
        } else {
            defaults.removeObject(forKey: amountKey)
        }
    }

    // MARK: - 比较（纯函数）

    /// 「离目标还有多远」的两种答案。刻意不叫 saved/missing —— 值是**差额的绝对量**，
    /// 方向语义在 case 名里，别再给 payload 带符号（同 `BudgetStore.Comparison`）。
    enum Progress: Equatable {
        /// 还没到目标：payload = 还差多少（> 0）。
        case toGo(Double)
        /// 这一期剩下的钱**够**这个目标了：payload = 还多出多少（≥ 0）。
        case covered(Double)
    }

    /// 差额裁定。**恰好够 = `covered(0)`** —— 与 `BudgetStore.compare` 的
    /// 「恰好花完 = remaining(0)」是同一条边界纪律：够到线不是没够到线，
    /// 边界必须归「够了」档（0 也是一个如实的答案）。
    ///
    /// - Parameter surplus: 本期净结余 = **预算 − 本期已花**（可为负：花超了）。
    ///   ⚠️ 负数不做特判：`toGo` 会大于目标本身 —— 算术如实（同 `BudgetStore` 的净退款月）。
    /// - Parameter goal: 目标金额（调用方保证 > 0；`amount` 的读口已经保证了）。
    static func compare(surplus: Double, goal: Double) -> Progress {
        surplus >= goal ? .covered(surplus - goal) : .toGo(goal - surplus)
    }

    // MARK: - 文案（双语就地写）

    /// 镜像档屏幕上那一行拆成「行名 + 右值」的那一份（2026-09-03 验收轮 1，总指挥点名 c；
    /// 存钱目标行是预算行的镜像 —— 与 `BudgetStore.LineParts` 同构）。
    /// ⚠️ `lineText` 没有退役：仍是 VoiceOver 的整句与 widget 那句。右值是绝对量，方向在 `title`。
    struct LineParts: Equatable {
        let title: String
        let amount: Double
    }

    /// 见 `LineParts`。措辞纪律同 `lineText`：陈述，无评价词。
    static func lineParts(_ progress: Progress, lang: String) -> LineParts {
        switch progress {
        case .toGo(let amount):
            return LineParts(title: L("离存钱目标还差", "Savings goal · to go", lang), amount: amount)
        case .covered(let amount):
            return LineParts(title: L("存钱目标够了，还多", "Savings goal · spare", lang), amount: amount)
        }
    }

    /// 一行存钱目标陈述：「离存钱目标还差 €120」/「存钱目标够了，还多 €30」。
    ///
    /// - Parameter approx: 差额是折算合计比出来的（概览卡折算档）时传 true ——
    ///   hero 的「已花」带「≈」的月份，这一行继承同一条精度上限，如实带「≈」。
    ///   写法与 `BudgetStore.lineText` 逐字同款（前缀贴在金额前）。
    /// - Parameter lang: 视图传自己的 @AppStorage("appLanguage")（切语言即刷新）。
    ///
    /// 灰色中性由消费方负责（`.secondary`，永不红/绿）；这里只保证词面中性。
    static func lineText(_ progress: Progress, currency: String,
                         approx: Bool, lang: String) -> String {
        switch progress {
        case .toGo(let amount):
            return OverviewWidgetSnapshot.SavingsGoalState
                .toGo(amount: amount, currency: currency, approximate: approx).text(lang: lang)
        case .covered(let amount):
            return OverviewWidgetSnapshot.SavingsGoalState
                .covered(amount: amount, currency: currency, approximate: approx).text(lang: lang)
        }
    }

    // MARK: - 真存入档（纯函数，2026-08-18 轮 R-M4）

    /// 概览卡那一行此刻该是哪一档（**两档的判据单点**，⛔ 别在任何视图里再判一遍）。
    enum GoalLine: Equatable {
        /// 镜像档 + 预算在：沿用 `compare(surplus:goal:)` 的产物（今天的行为逐字节不变）。
        case mirror(Progress)
        /// 镜像档 + 预算不在/口径比不了：整行不渲染（今天的行为，同样逐字节不变）。
        case hidden
        /// 真存入档：payload = **主币种**存入合计。
        ///
        /// ⚠️ **0 是合法值**（2026-08-31 零态改判，判据见 `goalLine`）——
        /// ⛔ 别拿 `case .deposited` 当「真有存入」的存在性探针用：
        /// 要判存在性请看 `total > 0`。
        case deposited(total: Double)
    }

    /// 存入行按币种折桶（真存入档的取数下半段；上半段是视图的 `@Query`）。
    ///
    /// - Parameter rows: `(币种码, 金额)` —— 刻意**不吃 `Transaction`**：这个文件的
    ///   契约是纯 Foundation（文件头第一段），把模型类型递进来就把 SwiftData 拉进来了。
    ///   调用方 `map { ($0.currencyCode, $0.amount) }` 一句就够。
    /// - Returns: 币种码归一（trim + 大写）后的合计，**按币种码升序**（顺序确定，
    ///   `StatBlock` 每次重绘同一个序）。⚠️ 负数行（存入被撤回/记反）如实参与求和 ——
    ///   算术不撒谎；合计因此可能 ≤ 0，那一档的处置见 `goalLine`。
    static func deposited(_ rows: [(currency: String, amount: Double)])
        -> [(currency: String, total: Double)] {
        var buckets: [String: [Double]] = [:]
        for row in rows {
            let code = row.currency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            guard !code.isEmpty else { continue }
            buckets[code, default: []].append(row.amount)
        }
        return buckets.keys.sorted().map { code in
            // 求和走显示基准（全 App 唯一合法的金额聚合口径），⛔ 不裸 `reduce(0,+)`。
            // spending-basis: 这里**刻意不接**「算不算进花了多少」那道判据 ——
            //   存入行本来就全员不计入合计（`savingsDeposit` 档），这里求的是
            //   「存进去多少」，与消费合计是两个问题（同 `StoredValueBalance` 那条裁定）。
            (currency: code, total: MoneyRounding.displaySum(buckets[code] ?? [],
                                                             times: 1, to: code))
        }
    }

    /// **两档判据**（spec §4.2 (c) 的那个单点）。
    ///
    /// - Parameter deposits: `deposited(_:)` 的产物。
    /// - Parameter mainCurrency: 主币种（`HomeCurrency.current`）。目标额没有币种，
    ///   镜像档隐含拿主币种比 —— 真存入档继承同一条隐含（文件头「币种坑」）。
    /// - Parameter budgetSurplus: 镜像档的分子（预算 − 本期已花）。nil = 没设预算 /
    ///   口径比不了 —— 镜像档整行不渲染（判据在调用方，这里只接收结论）。
    /// - Parameter goal: 目标额（调用方保证 > 0，`amount` 的读口已经保证了）。
    ///
    /// ⚠️ 主币种合计 **≤ 0 归镜像档**：`== 0` 是 spec 原文（删光回退），`< 0` 与它
    /// 同向（存入被负数行冲平 = 实际没存下东西，印一条负进度不如回到镜像档诚实）。
    ///
    /// ⭐ **零态（2026-08-31 用户拍板：设了目标就该看得见）**：原第三支 `.hidden`
    /// （主币种没存入 && 没预算）在**全部币种的存入合计都为 0** 时改判
    /// `.deposited(total: 0)` —— 消费点自动渲染「已存入 [0] · 目标 Y」+ 0% 进度条
    /// （`depositedLineText` / `depositedFilled` 原样复用，0 走同一条：数字精确、无 ≈，
    /// 「不带 approx 是刻意的」那块碑继续成立）。
    /// ⚠️⚠️ **防说谎护栏**：判据是「全部币种都为零」，⛔ 不是「主币种为零」——
    /// 主币种 0 但存过 £100 别的币种时印「已存入 €0」就是撒谎，那种形状维持现行判据
    /// （有预算走镜像、没预算保持 `.hidden`）。净合计为 0 的桶（+20/−20）算「为零」：
    /// 此刻确实一分都没存着，「已存入 0」是实话（算术如实，同「删光回退」的边界方向）。
    /// ⚠️ 镜像档**不让位**：有预算时零存入照旧走镜像（那一行本来就看得见，
    /// 零态只救「什么都不渲染」那一档）。
    /// ⚠️ 所有消费点自动一致（goalLine 单点）：概览卡 `SavingsGoalCardRow`、
    /// widget 快照 `WidgetModuleSnapshot.savingsState`、存入流水页、钱包存钱罐行
    /// （`WalletView`）、助手改存钱目标的预览（`CapabilityRegistry`）—— ⛔ 别在任何一处
    /// 再判一遍。
    static func goalLine(deposits: [(currency: String, total: Double)],
                         mainCurrency: String,
                         budgetSurplus: Double?,
                         goal: Double) -> GoalLine {
        let code = mainCurrency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let main = deposits.first { $0.currency == code }?.total ?? 0
        if main > 0 { return .deposited(total: main) }
        guard let budgetSurplus else {
            // 零态：一分都没存过（任何币种）才敢印「已存入 0」。
            return deposits.allSatisfy({ $0.total == 0 }) ? .deposited(total: 0) : .hidden
        }
        return .mirror(compare(surplus: budgetSurplus, goal: goal))
    }

    /// 真存入档那一行的陈述：「已存入 £300 · 目标 £2,000」。
    ///
    /// ⚠️ **没有 `approx` 参数是刻意的**：真存入档只统计主币种（零折算），
    /// 数字是精确的 —— 给它带「≈」反而是在撤回一个从没做出的承诺。
    /// 措辞纪律同 `lineText`：陈述，无评价词（⛔ 没有「加油」「继续」）。
    /// money-blur: 只造串，糊在消费点 —— 概览卡与流水页的进度行。
    static func depositedLineText(total: Double, goal: Double,
                                  currency: String, lang: String) -> String {
        OverviewWidgetSnapshot.SavingsGoalState
            .deposited(total: total, goal: goal, currency: currency).text(lang: lang)
    }

    /// 真存入档进度条的实心比例（0...1）。**够了就是满格，⛔ 没有「超出段」**
    /// （与镜像档那条 `filled` 同一条纪律：「多存了」不是一件要拆成第二种颜色去说的事）。
    static func depositedFilled(total: Double, goal: Double) -> Double {
        guard goal > 0 else { return 0 }
        return max(0, min(1, total / goal))
    }
}
