//
//  SavingsDepositTests.swift
//  financeTests
//
//  钉住「存钱真存入」（`SavingsGoalStore` 的真存入档 + `finance/SavingsDepositView.swift`
//  + `ModuleRegistry.savingsGoal` 的 S1 翻档，2026-08-18 轮 R-M4，spec §4）。
//
//  ## 这一族测试真正在守什么
//
//  两档切换是**静默**的（没有开关、没有询问）—— 于是每一条都对着一次会静默说谎的形状：
//
//  ① **两档判据单点**（`goalLine`）：零存入 + 预算在 = 镜像档逐字节照旧（存量用户
//     零感知）；主币种存入 > 0 = 真存入档且**镜像行消失**（⛔ 不并存两行，宪章⑨）；
//     删光/冲平回镜像档（**回退由算术保证**，⛔ 不留开关）。
//     ⭐ 2026-08-31（⑥）多一支**零态**：全部币种都为零 + 预算不在 →
//     `.deposited(total: 0)`（「已存入 0 · 目标 Y」+ 0% 条，防说谎护栏见那组新测试）。
//  ② **币种坑**：目标额是无币种 Double（隐含主币种）—— 真存入档**只统计主币种**；
//     外币存入在流水页在场（分桶里有它）、**不进进度条**。⛔ 不折算。
//  ③ **迁移读者**：存量用户（零存入行）拿到的 `Progress` 与文案和 R-K **逐字节相同**。
//  ④ **合计口径铁律**：存入行 ⛔ 不进消费合计；开关两侧合计逐字相同。
//  ⑤ **注册表翻档**：`.none → .fields` 带着 `schemaFields` 与真 footprint 一起翻
//     （那条「恒为 0」的注释当年写着「⛔ 不是『回头再补』的 0」—— 这一天到了）。
//
//  ⚠️ UserDefaults 一律注入；⚠️ 零 `import FoundationModels`。
//

import Testing
import Foundation
import SwiftData
@testable import finance

// MARK: - 脚手架

private func makeDefaults(_ label: String = #function) -> UserDefaults {
    let suite = "SavingsDepositTests.\(label).\(UUID().uuidString)"
    UserDefaults.standard.removePersistentDomain(forName: suite)
    return UserDefaults(suiteName: suite)!
}

private func dropDefaults(_ defaults: UserDefaults) {
    // v7（T）：模块开关是 shim（不读 defaults）、语言跟系统 —— 1.0 那几个键都不存在了；这一份套件整份清掉。
    for name in defaults.dictionaryRepresentation().keys { defaults.removeObject(forKey: name) }
}

@MainActor
private func makeManager(_ defaults: UserDefaults) throws -> TransactionManager {
    let schema = Schema(versionedSchema: StreetSchemaV1.self)
    let container = try ModelContainer(
        for: schema,
        configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    return TransactionManager(context: ModelContext(container), defaults: defaults)
}

/// 「当月某一天」（⛔ 别用 `Date()`，跨月那一秒会把账分进两个月 ——
/// 照 `ExpenseClaimTests.anchorDay` 那条）。
@MainActor
private func anchorDay(_ offset: Int = 0) -> Date {
    let monthStart = TransactionManager.monthRange(of: Date()).start
    return Calendar.current.date(byAdding: .day, value: offset, to: monthStart)!
}

/// 记一笔真存入。
@MainActor
@discardableResult
private func putDeposit(_ m: TransactionManager,
                        _ amount: Double,
                        _ currency: String = "GBP",
                        merchant: String = "转去储蓄账户",
                        offset: Int = 0) throws -> Transaction {
    try m.save(amount: amount, currency: currency, merchant: merchant,
               date: anchorDay(offset), category: "存钱",
               allowDuplicate: true,
               entryKind: LedgerEntryKind.savingsDeposit.rawValue).transaction
}

/// 记一笔普通消费（对照组）。
@MainActor
@discardableResult
private func putPlain(_ m: TransactionManager,
                      _ amount: Double,
                      _ currency: String = "GBP",
                      offset: Int = 0) throws -> Transaction {
    try m.save(amount: amount, currency: currency, merchant: "Pret",
               date: anchorDay(offset), category: "餐饮",
               allowDuplicate: true).transaction
}

/// 库里的存入行折成 `deposited` 的入参（视图那一句 `map` 的测试版）。
@MainActor
private func depositTuples(_ m: TransactionManager) -> [(currency: String, amount: Double)] {
    m.rangeTransactions(from: .distantPast, to: .distantFuture)
        .filter { LedgerQueryKind.savingsDeposit.matches(stored: $0.entryKind) }
        .map { ($0.currencyCode, $0.amount) }
}

// MARK: - ① 分桶（deposited）

struct SavingsDepositBucketTests {

    @Test("按币种分桶：归一化（trim+大写）、码升序、负数如实参与")
    func bucketsAreNormalizedAndSorted() {
        let buckets = SavingsGoalStore.deposited([
            ("GBP", 100), ("gbp ", 50), ("EUR", 20), ("GBP", -30), ("eur", 5),
        ])
        #expect(buckets.count == 2)
        #expect(buckets[0].currency == "EUR")
        #expect(buckets[0].total == 25)
        #expect(buckets[1].currency == "GBP")
        #expect(buckets[1].total == 120)
    }

    @Test("空入参 = 空桶；空币种码整行跳过")
    func emptyAndBlankRows() {
        #expect(SavingsGoalStore.deposited([]).isEmpty)
        #expect(SavingsGoalStore.deposited([("  ", 100)]).isEmpty)
    }

    /// 求和走显示基准（最小单位取整）：0.1 + 0.2 必须**恰好** 0.3，
    /// ⛔ 不许留浮点尾巴 —— 尾巴会让「删光存入行」的回退判据（== 0）失灵。
    @Test("求和走显示基准：无浮点尾巴")
    func sumsAreMinorUnitExact() {
        let buckets = SavingsGoalStore.deposited([("GBP", 0.1), ("GBP", 0.2)])
        #expect(buckets.count == 1)
        #expect(buckets[0].currency == "GBP")
        #expect(buckets[0].total == 0.3)
        // 恰好冲平：100 − 60 − 40 == 0（回退判据吃这一位）。
        let flat = SavingsGoalStore.deposited([("GBP", 100), ("GBP", -60), ("GBP", -40)])
        #expect(flat[0].total == 0)
    }
}

// MARK: - ② 两档判据（goalLine —— 单点）

struct SavingsGoalLineTests {

    private let gbp300: [(currency: String, total: Double)] = [(currency: "GBP", total: 300)]

    /// ⭐⭐ **迁移读者**：存量用户（零存入行）拿到的与 R-K 逐字节相同 ——
    /// `.mirror(compare(...))`，连 payload 都是同一条算式的产物。
    @Test("零存入 + 预算在：镜像档，产物与 R-K 的 compare 逐字节相同")
    func zeroDepositsIsMirrorTier() {
        let line = SavingsGoalStore.goalLine(deposits: [], mainCurrency: "GBP",
                                             budgetSurplus: 80, goal: 200)
        #expect(line == .mirror(SavingsGoalStore.compare(surplus: 80, goal: 200)))
        #expect(line == .mirror(.toGo(120)))
    }

    /// ⭐ 零态（2026-08-31 ⑥，用户拍板「设了目标就该看得见」）：原第三支 `.hidden`
    /// 在**全部币种的存入都为零**时改判 `.deposited(total: 0)` ——
    /// 消费点自动渲染「已存入 [0] · 目标 Y」+ 0% 进度条。三分支各钉一遍：
    @Test("零态三分支①：一分都没存过（任何币种）+ 预算不在 → 零态")
    func zeroEverywhereWithoutBudgetIsZeroState() {
        #expect(SavingsGoalStore.goalLine(deposits: [], mainCurrency: "GBP",
                                          budgetSurplus: nil, goal: 200)
                == .deposited(total: 0))
        // 净合计为 0 的桶（+20/−20 冲平）算「为零」：此刻确实一分都没存着。
        #expect(SavingsGoalStore.goalLine(deposits: [(currency: "GBP", total: 0)],
                                          mainCurrency: "GBP",
                                          budgetSurplus: nil, goal: 200)
                == .deposited(total: 0))
        // 零态的渲染件：0% 进度条 + 文案里印着 0（复用 depositedLineText，无 ≈）。
        #expect(SavingsGoalStore.depositedFilled(total: 0, goal: 200) == 0)
    }

    /// ⭐⭐ 防说谎护栏：主币种 0 但存过别的币种 ⇒ **不走零态**（印「已存入 €0」
    /// 而人家存了 £100 就是撒谎）—— 维持现行档位判据（见下面 foreign 那条：
    /// 有预算走镜像、没预算保持 `.hidden`）。负净合计同理不算「为零」。
    @Test("零态三分支②：主币 0 他币有 → 非零态（护栏）")
    func foreignDepositsBlockTheZeroState() {
        let eurOnly: [(currency: String, total: Double)] = [(currency: "EUR", total: 500)]
        #expect(SavingsGoalStore.goalLine(deposits: eurOnly, mainCurrency: "GBP",
                                          budgetSurplus: nil, goal: 200) == .hidden)
        // 净合计为负（冲平过头）也不算「为零」：`.hidden` 照旧。
        #expect(SavingsGoalStore.goalLine(deposits: [(currency: "GBP", total: -20)],
                                          mainCurrency: "GBP",
                                          budgetSurplus: nil, goal: 200) == .hidden)
    }

    @Test("零态三分支③：有主币种存入 → 存入档（零态不抢）")
    func realDepositsStillWin() {
        #expect(SavingsGoalStore.goalLine(deposits: gbp300, mainCurrency: "GBP",
                                          budgetSurplus: nil, goal: 200)
                == .deposited(total: 300))
    }

    /// ⚠️ 镜像档**不让位**：有预算时零存入照旧走镜像（那一行本来就看得见，
    /// 零态只救「什么都不渲染」那一档）—— 这条与上面 `zeroDepositsIsMirrorTier`
    /// 是同一句话的两个方向，这里点名钉住「零态没有偷走镜像」。
    @Test("零态不动镜像档：预算在时空桶仍是 mirror")
    func zeroStateDoesNotStealTheMirrorTier() {
        #expect(SavingsGoalStore.goalLine(deposits: [], mainCurrency: "GBP",
                                          budgetSurplus: 80, goal: 200)
                == .mirror(.toGo(120)))
    }

    @Test("主币种存入 > 0：真存入档 —— 预算在不在都一样（镜像行消失，⛔ 不并存）")
    func depositsWinRegardlessOfBudget() {
        for surplus in [Double?.none, 80, -50] {
            #expect(SavingsGoalStore.goalLine(deposits: gbp300, mainCurrency: "GBP",
                                              budgetSurplus: surplus, goal: 2000)
                    == .deposited(total: 300))
        }
    }

    /// ⭐ **币种坑**（spec §4.2 那条会红的测试）：外币存入不进进度条。
    @Test("只有外币存入：仍是镜像档（目标额无币种，隐含主币种）")
    func foreignDepositsDoNotFlipTheTier() {
        let eurOnly: [(currency: String, total: Double)] = [(currency: "EUR", total: 500)]
        #expect(SavingsGoalStore.goalLine(deposits: eurOnly, mainCurrency: "GBP",
                                          budgetSurplus: 80, goal: 200)
                == .mirror(.toGo(120)))
        #expect(SavingsGoalStore.goalLine(deposits: eurOnly, mainCurrency: "GBP",
                                          budgetSurplus: nil, goal: 200) == .hidden)
        // 主币种码归一化：外面传小写也认得。
        #expect(SavingsGoalStore.goalLine(deposits: gbp300, mainCurrency: "gbp ",
                                          budgetSurplus: nil, goal: 200)
                == .deposited(total: 300))
    }

    /// ⭐ **回退由算术保证**：删光（空桶）与冲平（合计 0 / 负）都回镜像档，⛔ 没有开关。
    @Test("合计 ≤ 0 回镜像档（删光 / 冲平 / 负合计同向）")
    func nonPositiveTotalsFallBackToMirror() {
        for total in [0.0, -20] {
            let buckets = [(currency: "GBP", total: total)]
            #expect(SavingsGoalStore.goalLine(deposits: buckets, mainCurrency: "GBP",
                                              budgetSurplus: 80, goal: 200)
                    == .mirror(.toGo(120)))
        }
    }

    @Test("存入超过目标：仍是真存入档，条子满格但不越界")
    func overshootIsStillDeposited() {
        #expect(SavingsGoalStore.goalLine(deposits: [(currency: "GBP", total: 2500)],
                                          mainCurrency: "GBP",
                                          budgetSurplus: nil, goal: 2000)
                == .deposited(total: 2500))
        #expect(SavingsGoalStore.depositedFilled(total: 2500, goal: 2000) == 1)
    }

    @Test("filled：边界（0 目标 / 半程 / 负合计）")
    func filledBoundaries() {
        #expect(SavingsGoalStore.depositedFilled(total: 300, goal: 0) == 0)
        #expect(SavingsGoalStore.depositedFilled(total: 100, goal: 200) == 0.5)
        #expect(SavingsGoalStore.depositedFilled(total: -10, goal: 200) == 0)
    }
}

// MARK: - ③ 文案（真存入档）

struct SavingsDepositTextTests {

    /// ⚠️ U84（2026-10-18）：期望串改成 `MoneyFormatter.string` —— 原来拿 `.formatted(.currency)` 同源对拍，
    /// 迁移之后 2000 这一格在 en_PT 一类地区会因千分位 U+00A0 / U+202F 分家（那正是迁移要统一的东西）。
    @Test("depositedLineText：zh/en 两个金额都经 MoneyFormatter，且永不带 ≈")
    func depositedLineTextVariants() {
        let saved = MoneyFormatter.string(300, code: "GBP")
        let target = MoneyFormatter.string(2000, code: "GBP")
        #expect(SavingsGoalStore.depositedLineText(total: 300, goal: 2000,
                                                   currency: "GBP", lang: "zh-Hans")
                == "已存入 \(saved) · 目标 \(target)")
        #expect(SavingsGoalStore.depositedLineText(total: 300, goal: 2000,
                                                   currency: "GBP", lang: "en")
                == "\(saved) put aside · goal \(target)")
        // 真存入档零折算：任何入参都不该长出「≈」。
        #expect(!SavingsGoalStore.depositedLineText(total: 300.5, goal: 2000,
                                                    currency: "GBP", lang: "zh-Hans")
                    .contains("≈"))
    }

    /// 文案红线（继承镜像档那条）：陈述，无评价词、无感叹号。
    @Test("真存入档文案：无评价词、无感叹号")
    func depositedTextHasNoJudgment() {
        for lang in ["zh-Hans", "en"] {
            let text = SavingsGoalStore.depositedLineText(total: 300, goal: 2000,
                                                          currency: "GBP", lang: lang)
            for banned in ["超", "该", "太", "建议", "加油", "棒", "!", "！",
                           "well done", "great", "keep it up"] {
                #expect(!text.lowercased().contains(banned.lowercased()),
                        "「\(banned)」出现在：\(text)")
            }
        }
    }

    // ⚠️ 这里原来还有一条 `entryCountEN`（流水页英文笔数单复数）：页头那行笔数 2026-09-23 删了，
    //    `SavingsDepositView.entryCountEN` 2026-09-28 UI 简化第三轮收尾批随之删除，这条测试一起删。

}

// MARK: - ④ 合计口径（铁律①）+ 库端到端

@MainActor
struct SavingsDepositLedgerTests {

    /// 库 → 分桶 → 判据的整条路（视图那两句 map/filter 的等价物）。
    @Test("端到端：记两笔存入 + 一笔外币存入 → 桶与档位都对")
    func endToEndTierSwitch() throws {
        let defaults = makeDefaults()
        defer { dropDefaults(defaults) }
        let m = try makeManager(defaults)

        // 起点：零存入 = 镜像档。
        #expect(SavingsGoalStore.goalLine(deposits: SavingsGoalStore.deposited(depositTuples(m)),
                                          mainCurrency: "GBP", budgetSurplus: 80, goal: 200)
                == .mirror(.toGo(120)))

        try putDeposit(m, 50)
        try putDeposit(m, 30, offset: 1)
        try putDeposit(m, 20, "EUR", offset: 2)
        let buckets = SavingsGoalStore.deposited(depositTuples(m))
        #expect(buckets.map(\.currency) == ["EUR", "GBP"])
        #expect(buckets.first { $0.currency == "GBP" }?.total == 80)
        #expect(SavingsGoalStore.goalLine(deposits: buckets, mainCurrency: "GBP",
                                          budgetSurplus: 80, goal: 200)
                == .deposited(total: 80))

        // 删光主币种存入 → 回镜像档（外币那一笔仍在桶里，但翻不动档）。
        for row in m.rangeTransactions(from: .distantPast, to: .distantFuture)
            where LedgerQueryKind.savingsDeposit.matches(stored: row.entryKind)
                && row.currencyCode == "GBP" {
            try m.delete(row)
        }
        let after = SavingsGoalStore.deposited(depositTuples(m))
        #expect(after.map(\.currency) == ["EUR"])
        #expect(SavingsGoalStore.goalLine(deposits: after, mainCurrency: "GBP",
                                          budgetSurplus: 80, goal: 200)
                == .mirror(.toGo(120)))
    }
}

// v7（T）：1.0 的「⑤ 注册表翻档」（模块注册表 / 首开播种「存钱」）随模块库删了；v7 的存钱是金库（E3 `VaultEngine`）。
