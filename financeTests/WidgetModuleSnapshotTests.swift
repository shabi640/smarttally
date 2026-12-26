//
//  WidgetModuleSnapshotTests.swift
//  financeTests
//
//  钉住 R-S 的两件事（2026-08-19）：
//  ① **「模块关闭时快照里那两格必须是 nil」** —— widget 不许显示一块已经被关掉的
//     模块的数据。这条契约在真机上的坏法是：用户在 App 里把模块关了、主屏上那一行
//     还在 —— 而它**编译过、typecheck 过、机检也过**（机检只管「挂没挂打码」）。
//     ⭐ 闸放在纯函数 `WidgetModuleSnapshot.fields` 里正是为了让这条测得到：
//     `WidgetSnapshotWriter.refresh` 自带「测试进程一律不写快照」的守卫，
//     从外面根本验不了它（⛔ 别为了可测把那条守卫拆掉）。
//  ② **「拿哪个数跟预算比」只有一份判据**（`BudgetStore.comparableSpent`）——
//     概览卡的预算行与 widget 快照里那句存钱目标共用它。两处各判一遍的下场是
//     「App 里那一行在、主屏上那一行不在」（宪章⑨）。
//
//  ⚠️ 全部是**纯函数**测试：零 `UserDefaults`（两个开关是入参）、零 SwiftData
//     （存入行/垫付行折成入参）、零 `import FoundationModels`。
//  ⚠️ 文案断言一律**对着 `SavingsGoalStore` 现算的那一串比**，⛔ 不写死中文字面量：
//     写死的话，哪天有人改了措辞，这里会红在「文案变了」而不是「口径变了」——
//     而这个文件要盯的是后者。
//

import Testing
import Foundation
@testable import finance

// MARK: - 脚手架

private let lang = "zh-Hans"

/// 一份折算结果（`OverviewConversion.resolve` 的产物形状）。
///
/// `isApproximate` 是**推导值**（至少一个分量的原币不是目标币），所以这里给分量而不是
/// 直接给一个布尔 —— 与线上那条判据同源（§7-17）。
private func resolved(target: String,
                      total: Double,
                      components: [(String, Double)]) -> OverviewConversion.Resolved {
    OverviewConversion.Resolved(
        spent: CurrencyBreakdown(
            target: target,
            total: total,
            components: components.map {
                .init(currency: $0.0, original: $0.1, converted: $0.1, rate: 1)
            },
            shares: nil,
            rateDay: "2026-08-19"),
        upcoming: nil,
        delta: nil)
}

// MARK: - ① 「拿哪个数跟预算比」的单一判据

struct BudgetComparableSpentTests {

    @Test("折算档：取折算合计、折算目标币，且有异币分量时带 ≈")
    func convertedTier() throws {
        let r = resolved(target: "EUR", total: 431.20, components: [("EUR", 300), ("GBP", 131.20)])
        let basis = try #require(BudgetStore.comparableSpent(
            totals: [("EUR", 300), ("GBP", 131.20)], resolved: r, displayCurrency: "EUR"))
        #expect(basis.spent == 431.20)
        #expect(basis.currency == "EUR")
        #expect(basis.approx)
    }

    /// 折算档但**每一个分量都是目标币**（待付那一格就出现过这种相）——
    /// 这个数没有折算过，⛔ 不许贴「≈」（§7-17）。
    @Test("折算档、但分量全是目标币：不带 ≈")
    func convertedTierWithoutForeignComponents() throws {
        let r = resolved(target: "EUR", total: 300, components: [("EUR", 300)])
        let basis = try #require(BudgetStore.comparableSpent(
            totals: [("EUR", 300)], resolved: r, displayCurrency: "EUR"))
        #expect(!basis.approx)
    }

    @Test("单币种直比档：就是那一枚币的净额，不带 ≈")
    func singleCurrencyTier() throws {
        let basis = try #require(BudgetStore.comparableSpent(
            totals: [("GBP", 812.40)], resolved: nil, displayCurrency: "GBP"))
        #expect(basis.spent == 812.40)
        #expect(basis.currency == "GBP")
        #expect(!basis.approx)
    }

    /// 三档「比不了」。⛔ 别顺手给它们编一个 0 —— 预算行本来就整行不渲染。
    @Test("比不了的三种月份一律 nil：非主币种 / 多币种堆叠 / 这一期没有账")
    func incomparableTiers() {
        // 单币种、但不是主币种（预算记的是主币种）。
        #expect(BudgetStore.comparableSpent(totals: [("USD", 500)], resolved: nil,
                                            displayCurrency: "GBP") == nil)
        // 多币种、没有表（堆叠档）。
        #expect(BudgetStore.comparableSpent(totals: [("GBP", 500), ("EUR", 20)], resolved: nil,
                                            displayCurrency: "GBP") == nil)
        // 这一期一笔账都没有。
        #expect(BudgetStore.comparableSpent(totals: [], resolved: nil,
                                            displayCurrency: "GBP") == nil)
    }
}

// MARK: - ② 模块关闭 = 快照那两格置 nil（这一轮最该有的那条读者）

struct WidgetModuleSnapshotOffTests {

    /// 一份「什么都齐了」的入参：模块只要开着就一定有话说。
    private func allPresent(savingsGoalOn: Bool,
                            expenseClaimsOn: Bool) -> WidgetModuleSnapshot.Fields {
        WidgetModuleSnapshot.fields(
            savingsGoalOn: savingsGoalOn,
            goal: 2000,
            deposits: [(currency: "GBP", total: 300)],
            mainCurrency: "GBP",
            budget: .init(surplus: 640, currency: "GBP", approx: false),
            expenseClaimsOn: expenseClaimsOn,
            outstandingClaimCount: 5)
    }

    /// ⭐⭐ 本轮的核心契约：**目标设了、预算设了、存入行也有 —— 只要模块关着，
    /// 快照里那一格就是 nil。** 红掉时该做的事是把闸修好，⛔ 不是改断言。
    @Test("存钱目标模块关着：数据齐全也一律 nil")
    func savingsGoalOffIsNil() {
        #expect(allPresent(savingsGoalOn: false, expenseClaimsOn: true).savingsGoal == nil)
    }

    @Test("报销账模块关着：待回款 5 笔也一律 nil（⛔ 不是 0）")
    func expenseClaimsOffIsNil() {
        let fields = allPresent(savingsGoalOn: true, expenseClaimsOn: false)
        #expect(fields.outstandingClaimCount == nil)
    }

    @Test("两个模块都关着：两格都是 nil")
    func bothOffAreNil() {
        let fields = allPresent(savingsGoalOn: false, expenseClaimsOn: false)
        #expect(fields.savingsGoal == nil)
        #expect(fields.outstandingClaimCount == nil)
    }

    @Test("两个模块都开着：两格都有值")
    func bothOnHaveValues() {
        let fields = allPresent(savingsGoalOn: true, expenseClaimsOn: true)
        #expect(fields.savingsGoal != nil)
        #expect(fields.outstandingClaimCount == 5)
    }

    /// **`0` 与 `nil` 不是同一件事**：前者是「开着、但一笔待回款都没有」，
    /// 后者是「模块关着」。屏幕上都不显示，契约上必须分得开
    /// （编解码那一半由 `OverviewWidgetSnapshotCodecTests` 钉）。
    @Test("报销账开着但零笔待回款：写 0，不写 nil")
    func zeroClaimsIsZeroNotNil() {
        let fields = WidgetModuleSnapshot.fields(
            savingsGoalOn: false, goal: nil, deposits: [], mainCurrency: "GBP",
            budget: nil, expenseClaimsOn: true, outstandingClaimCount: 0)
        #expect(fields.outstandingClaimCount == 0)
    }
}

// MARK: - ③ 存钱目标那一行的两档：与 App 内**逐字**同源

struct WidgetModuleSnapshotSavingsLineTests {

    private func line(goal: Double?,
                      deposits: [(currency: String, total: Double)],
                      mainCurrency: String = "GBP",
                      budget: WidgetModuleSnapshot.BudgetBasis?) -> String? {
        WidgetModuleSnapshot.fields(
            savingsGoalOn: true, goal: goal, deposits: deposits,
            mainCurrency: mainCurrency, budget: budget,
            expenseClaimsOn: false, outstandingClaimCount: 0).savingsGoal?.text(lang: lang)
    }

    /// 主币种有真存入 → 真存入档，且那句话与 `SavingsGoalStore.depositedLineText`
    /// **逐字相同**（widget 与概览卡是同一句话，不是两句意思相近的话）。
    @Test("真存入档：与 depositedLineText 逐字相同")
    func depositedTier() {
        let text = line(goal: 2000,
                        deposits: [(currency: "GBP", total: 300)],
                        budget: .init(surplus: 640, currency: "GBP", approx: false))
        #expect(text == SavingsGoalStore.depositedLineText(total: 300, goal: 2000,
                                                           currency: "GBP", lang: lang))
    }

    /// 零存入 + 有预算分子 → 镜像档，且与 `lineText(compare(...))` 逐字相同。
    @Test("镜像档：与 lineText(compare(surplus:goal:)) 逐字相同")
    func mirrorTier() {
        let text = line(goal: 2000, deposits: [],
                        budget: .init(surplus: 640, currency: "GBP", approx: false))
        #expect(text == SavingsGoalStore.lineText(
            SavingsGoalStore.compare(surplus: 640, goal: 2000),
            currency: "GBP", approx: false, lang: lang))
    }

    /// hero 带「≈」的月份这一行也带 —— `approx` 是从预算行那次裁定继承下来的，
    /// ⛔ 别在 widget 侧重新判一次「这个月折没折算」。
    @Test("折算档：≈ 跟着预算行的裁定一起传下来")
    func mirrorTierInheritsApprox() {
        let text = line(goal: 2000, deposits: [],
                        budget: .init(surplus: 640, currency: "EUR", approx: true))
        #expect(text == SavingsGoalStore.lineText(
            SavingsGoalStore.compare(surplus: 640, goal: 2000),
            currency: "EUR", approx: true, lang: lang))
        #expect(text?.contains("≈") == true)
    }

    /// ⭐ 币种坑（`SavingsGoalStore` 文件头那一段）：**非主币种的存入行不进进度**。
    /// 只有 USD 存入时该落回镜像档，⛔ 不许把 USD 当成 GBP 报「已存入 £500」。
    @Test("非主币种存入不进进度：落回镜像档")
    func foreignDepositsFallBackToMirror() {
        let text = line(goal: 2000,
                        deposits: [(currency: "USD", total: 500)],
                        budget: .init(surplus: 640, currency: "GBP", approx: false))
        #expect(text == SavingsGoalStore.lineText(
            SavingsGoalStore.compare(surplus: 640, goal: 2000),
            currency: "GBP", approx: false, lang: lang))
    }

    /// ⭐ 2026-08-31（⑥）改判：原「零存入 + 没预算 → 整行不渲染」那一档，在
    /// **全部币种都为零**时改走零态 ——「已存入 [0] · 目标 Y」（用户拍板：设了
    /// 目标就该看得见）。widget 与概览卡同一个 `goalLine` 单点，这里钉快照那一格
    /// 跟着它走。防说谎护栏（存过外币不走零态）在下一条。
    @Test("零存入 + 没有预算分子：零态（已存入 0 · 目标 Y）")
    func zeroStateTier() {
        #expect(line(goal: 2000, deposits: [], budget: nil)
                == SavingsGoalStore.depositedLineText(total: 0, goal: 2000,
                                                      currency: "GBP", lang: lang))
    }

    /// ⭐⭐ 防说谎护栏（⑥）：主币 0 但存过别的币种 → **不许**印「已存入 £0」——
    /// 没预算时维持 `.hidden`（这一格 nil）。
    @Test("主币 0 他币有 + 没预算：不走零态（nil）")
    func foreignDepositsBlockZeroState() {
        #expect(line(goal: 2000,
                     deposits: [(currency: "USD", total: 500)],
                     budget: nil) == nil)
    }

    /// 目标没设 —— 模块开着也没有话可说。
    @Test("目标没设：nil")
    func noGoalIsNil() {
        #expect(line(goal: nil, deposits: [(currency: "GBP", total: 300)],
                     budget: .init(surplus: 640, currency: "GBP", approx: false)) == nil)
    }

    /// 存入被负数行冲平（合计 ≤ 0）→ 回镜像档，⛔ 不印一条负进度
    /// （判据在 `SavingsGoalStore.goalLine`，这里只钉「快照那一格跟着它走」）。
    @Test("主币种存入合计 ≤ 0：回镜像档")
    func nonPositiveDepositsFallBackToMirror() {
        let text = line(goal: 2000,
                        deposits: [(currency: "GBP", total: -40)],
                        budget: .init(surplus: 640, currency: "GBP", approx: false))
        #expect(text == SavingsGoalStore.lineText(
            SavingsGoalStore.compare(surplus: 640, goal: 2000),
            currency: "GBP", approx: false, lang: lang))
    }
}

// MARK: - ⑤′ ≈ 开关的镜像档裁剪（2026-08-31 ②）

/// `marksApprox`（渲染时刻的 ≈ 全局开关）只在**镜像档那句成品串**上生效：
/// 关掉 = 只摘符号（`lineText` 收到 `approx && 开关`），语义布尔 `budget.approx`
/// 一个字不动；真存入档（含零态）本来就无 ≈ —— 开关对它是无操作。
struct WidgetModuleSnapshotApproxTests {

    private func mirrorLine(marksApprox: Bool) -> String? {
        WidgetModuleSnapshot.fields(
            savingsGoalOn: true, goal: 2000, deposits: [],
            mainCurrency: "GBP",
            budget: .init(surplus: 640, currency: "GBP", approx: true),
            expenseClaimsOn: false, outstandingClaimCount: 0)
            .savingsGoal?.text(lang: lang, marksApprox: marksApprox)
    }

    @Test("镜像档：开关关着只摘 ≈，句子其余逐字相同")
    func mirrorLineDropsOnlyTheMark() throws {
        let on = try #require(mirrorLine(marksApprox: true))
        let off = try #require(mirrorLine(marksApprox: false))
        #expect(on.contains("≈"))
        #expect(!off.contains("≈"))
        // 只差那一个符号：把 on 里的 ≈ 摘掉就是 off。
        #expect(ApproxSymbol.strippingMarks(on) == off)
        // 与 `lineText` 的渲染层裁剪逐字同源（⛔ 不是第二份实现）。
        #expect(off == SavingsGoalStore.lineText(
            SavingsGoalStore.compare(surplus: 640, goal: 2000),
            currency: "GBP", approx: false, lang: lang))
    }

    @Test("真存入档（含 2026-08-31 的零态）与开关无关：那个数精确、本就无 ≈")
    func depositedTierIgnoresTheSwitch() {
        for marks in [true, false] {
            let text = WidgetModuleSnapshot.fields(
                savingsGoalOn: true, goal: 2000,
                deposits: [(currency: "GBP", total: 0)],
                mainCurrency: "GBP", budget: nil,
                expenseClaimsOn: false, outstandingClaimCount: 0)
                .savingsGoal?.text(lang: lang, marksApprox: marks)
            #expect(text == SavingsGoalStore.depositedLineText(
                total: 0, goal: 2000, currency: "GBP", lang: lang))
        }
    }
}
