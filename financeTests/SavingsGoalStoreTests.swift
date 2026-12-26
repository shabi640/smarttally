//
//  SavingsGoalStoreTests.swift
//  financeTests
//
//  钉住模块「存钱目标」的存取、比较口径与文案（Services/SavingsGoalStore.swift，R-I）。
//  **`BudgetStoreTests` 的镜像** —— 连断言的分节都照它排，两个 store 是同一个形状。
//
//  额外多钉三件（都是这个模块特有的、会静默出错的地方）：
//  · **进度口径的纯函数**：`compare(surplus:goal:)` 的边界与净额为负那一档；
//  · **文案红线**：⛔ 无评价词、⛔ 无感叹号 —— 存钱目标是最容易长出「加油！」的地方；
//  · **两条能力的 preview == apply**，以及「≤0 一律拒绝」（那是关闭，另有一条能力）。
//
//  ⚠️ 存取测试一律走**注入的 defaults**（碑：测试绝不碰 `UserDefaults.standard`）；
//     只有一条对着 `.standard` 的用例（验默认读口），它进出恢复原值。
//  ⚠️ 零 `import FoundationModels`：这里测的是模型**外围**的纯代码。
//

import Testing
import Foundation
@testable import finance

// MARK: - 脚手架

private func makeDefaults(_ label: String = #function) -> UserDefaults {
    let suite = "SavingsGoalStoreTests.\(label).\(UUID().uuidString)"
    UserDefaults.standard.removePersistentDomain(forName: suite)
    return UserDefaults(suiteName: suite)!
}

/// ⚠️ `.serialized` 是 2026-08-24（R-AI 批二）挂的 —— **§7-78 那条账自己写的修法，一行**。
///
/// 缺陷（🟠 P2，2026-08-22 修 §7-76 那一轮实测撞见，⛔ 不是那次改动引入的）：
/// 本 suite 里两条测试**在同一个键上**互相踩，而 Swift Testing 默认并行 ——
/// · `injectedDefaultsAreIsolated()` 读一次 `before`、写完注入档再读一次，判据是**前后不变**；
/// · `defaultReaderUsesStandard()` 往 **`.standard` 的同一个键**写 `250.0`，再由 `defer` 删掉。
/// 第二条的写/删窗口正好套在第一条的两次读之间时，第一条的 `before` 抓到 `250.0`、
/// 复读拿到 `nil` ⇒ 一跑绿一跑红。
/// **实证（同一份二进制、同一个 `derivedDataPath`，三台目的机各跑一遍全量）**：
/// `2A2CC785` Passed / `4F430A5F` **Failed**（失败文本里那个 `250.0` 就是隔壁那条的字面量）
/// / `0C3ECAD5` Passed 且全量 1977 / 0 / 0 / 0 ⇒ 是**竞态**，不是回归（回归会稳定红）。
///
/// ⭐ 这一味药在这里是**对症**的：两条测试同属这一个 suite，`.serialized` 让它们不再重叠。
///（⚠️ 它只序列化**本 suite 自己的**测试 —— 跨 suite 的争用要靠读者侧注入解决，
/// 见 `MonthPeriodTests` 上那段同批的碑。这里不留缺口：全 `financeTests/` 里碰
/// **`.standard` 上**那个键的只有本文件这两条，别处（`SavingsDepositTests` /
/// `CapabilityRegistryTests`）碰的都是注入档 —— 2026-08-24 逐条 grep 过。）
/// ⛔ 别改成「断言它是 nil」—— `injectedDefaultsAreIsolated` 里那句碑写着判据必须是
/// **前后不变**：这台模拟器上跑过 UI 测试，`.standard` 里本来就可能有这个键。
@Suite(.serialized)
struct SavingsGoalStoreTests {

    // MARK: 存取

    @Test("存取：不存在 = nil；正数可读回；nil / 0 / 负数 = 关闭（回到未设置）")
    func storageSemantics() {
        let defaults = makeDefaults()
        defer { defaults.removeObject(forKey: SavingsGoalStore.amountKey) }

        #expect(SavingsGoalStore.amount(defaults) == nil)      // 键不存在
        SavingsGoalStore.set(500, defaults)
        #expect(SavingsGoalStore.amount(defaults) == 500)
        SavingsGoalStore.set(nil, defaults)                    // 「关闭目标」
        #expect(SavingsGoalStore.amount(defaults) == nil)
        SavingsGoalStore.set(300, defaults)
        SavingsGoalStore.set(0, defaults)                      // 0 = 未设置
        #expect(SavingsGoalStore.amount(defaults) == nil)
        SavingsGoalStore.set(-10, defaults)
        #expect(SavingsGoalStore.amount(defaults) == nil)
        // 「读是关、键还在」那种半状态不许出现。
        #expect(defaults.object(forKey: SavingsGoalStore.amountKey) == nil)
    }

    @Test("非有限值当未设置处理（别让 NaN/∞ 流进比较）")
    func nonFiniteIsTreatedAsOff() {
        let defaults = makeDefaults()
        defer { defaults.removeObject(forKey: SavingsGoalStore.amountKey) }

        SavingsGoalStore.set(Double.nan, defaults)
        #expect(SavingsGoalStore.amount(defaults) == nil)
        SavingsGoalStore.set(Double.infinity, defaults)
        #expect(SavingsGoalStore.amount(defaults) == nil)
        // 别的路径把 NaN 直接写进键里时，**读口**也要挡住。
        defaults.set(Double.nan, forKey: SavingsGoalStore.amountKey)
        #expect(SavingsGoalStore.amount(defaults) == nil)
    }

    @Test("注入的 defaults 真的拦得住（⛔ 不许写到 .standard 上）")
    func injectedDefaultsAreIsolated() {
        let defaults = makeDefaults()
        defer { defaults.removeObject(forKey: SavingsGoalStore.amountKey) }
        // 判据是**前后不变**，⛔ 不是「它是 nil」—— 这台模拟器上跑过 UI 测试，
        // `.standard` 里本来就可能有这个键（同 `ModuleRegistryTests` 那条碑）。
        let before = UserDefaults.standard.object(forKey: SavingsGoalStore.amountKey) as? Double
        SavingsGoalStore.set(777, defaults)
        #expect(UserDefaults.standard.object(forKey: SavingsGoalStore.amountKey) as? Double == before)
    }

    @Test("默认读口读的是 .standard（进出恢复原值）")
    func defaultReaderUsesStandard() {
        let key = SavingsGoalStore.amountKey
        let old = UserDefaults.standard.object(forKey: key)
        defer {
            if let old { UserDefaults.standard.set(old, forKey: key) }
            else { UserDefaults.standard.removeObject(forKey: key) }
        }
        UserDefaults.standard.removeObject(forKey: key)
        #expect(SavingsGoalStore.amount == nil)
        UserDefaults.standard.set(250.0, forKey: key)
        #expect(SavingsGoalStore.amount == 250)
    }

    // MARK: 进度口径（纯函数）

    /// ⭐ **边界与 `BudgetStore.compare` 是同一条纪律**：够到线不是没够到线。
    @Test("compare 边界：恰好够 = covered(0) 不是 toGo；差一分钱各归各档")
    func compareBoundaries() {
        #expect(SavingsGoalStore.compare(surplus: 200, goal: 200) == .covered(0))
        // 期望值用与实现同一条算式，浮点位级一致。
        #expect(SavingsGoalStore.compare(surplus: 199.99, goal: 200) == .toGo(200 - 199.99))
        #expect(SavingsGoalStore.compare(surplus: 200.01, goal: 200) == .covered(200.01 - 200))
        #expect(SavingsGoalStore.compare(surplus: 0, goal: 200) == .toGo(200))
    }

    /// 这一期花超了（结余为负）：还差的比目标本身还多 —— **算术如实，⛔ 不钳到目标**。
    /// 钳一下会说出「离目标还差 £200」而其实差 £250，那是一句好听的假话。
    @Test("结余为负：差额大于目标本身，不做特判")
    func negativeSurplusIsHonest() {
        #expect(SavingsGoalStore.compare(surplus: -50, goal: 200) == .toGo(250))
    }

    // MARK: 文案

    @Test("lineText：zh/en、≈ 前缀贴金额、金额经 MoneyFormatter（全 App 印钱的唯一出口）")
    func lineTextVariants() {
        let oneTwenty = MoneyFormatter.string(120, code: "GBP")
        let thirty = MoneyFormatter.string(30, code: "GBP")
        #expect(SavingsGoalStore.lineText(.toGo(120), currency: "GBP",
                                          approx: false, lang: "zh-Hans")
                == "离存钱目标还差 \(oneTwenty)")
        #expect(SavingsGoalStore.lineText(.toGo(120), currency: "GBP",
                                          approx: true, lang: "zh-Hans")
                == "离存钱目标还差 ≈\(oneTwenty)")
        #expect(SavingsGoalStore.lineText(.covered(30), currency: "GBP",
                                          approx: false, lang: "zh-Hans")
                == "存钱目标够了，还多 \(thirty)")
        #expect(SavingsGoalStore.lineText(.toGo(120), currency: "GBP",
                                          approx: false, lang: "en")
                == "\(oneTwenty) to go on your savings goal")
        #expect(SavingsGoalStore.lineText(.covered(30), currency: "GBP",
                                          approx: true, lang: "en")
                == "Savings goal covered, ≈\(thirty) spare")
    }

    /// U84（2026-10-18）：镜像档与真存入档两句原来都走裸 `.formatted(.currency)`，
    /// 与同一张卡上走 `MoneyFormatter` 的 hero 分家（负号 U+002D 对 U+2212、en_PT 千分位 U+00A0 对 U+202F）。
    /// 判据同 `BudgetStoreTests.lineTextGoesThroughMoneyFormatter`：负数看真减号、≥1000 看与 `MoneyFormatter` 同串，
    /// ⛔ 不断言绝对的 U+202F。（负的差额是直接喂进来的判别输入，⛔ 不是 `compare` 的生产形态。）
    @Test("lineText / depositedLineText：负数是真减号、≥1000 与 MoneyFormatter 同串")
    func linesGoThroughMoneyFormatter() {
        for lang in ["zh-Hans", "en"] {
            let negative = SavingsGoalStore.lineText(.toGo(-12.5), currency: "GBP", approx: false, lang: lang)
            let scalars = Set(negative.unicodeScalars.map(\.value))
            #expect(scalars.contains(0x2212))
            #expect(!scalars.contains(0x002D))
            let big = MoneyFormatter.string(1234.5, code: "GBP")
            #expect(SavingsGoalStore.lineText(.covered(1234.5), currency: "GBP", approx: false, lang: lang)
                    == L("存钱目标够了，还多 \(big)", "Savings goal covered, \(big) spare", lang))
            let saved = MoneyFormatter.string(2500, code: "GBP")
            let goal = MoneyFormatter.string(12_000, code: "GBP")
            #expect(SavingsGoalStore.depositedLineText(total: 2500, goal: 12_000, currency: "GBP", lang: lang)
                    == L("已存入 \(saved) · 目标 \(goal)", "\(saved) put aside · goal \(goal)", lang))
            let withdrawn = SavingsGoalStore.depositedLineText(total: -40, goal: 2000, currency: "GBP", lang: lang)
            #expect(Set(withdrawn.unicodeScalars.map(\.value)).contains(0x2212))
            #expect(!Set(withdrawn.unicodeScalars.map(\.value)).contains(0x002D))
        }
    }

    /// ⭐ **文案红线**（继承 `BudgetStore` 那条）：存钱目标是全 App 最容易长出
    /// 「加油！」「太棒了」的地方 —— 这个 App 只回显事实，不当裁判。
    @Test("文案红线：任何档任何语言无评价词、无感叹号")
    func noJudgmentWords() {
        for progress in [SavingsGoalStore.Progress.toGo(120), .toGo(0), .covered(0), .covered(30)] {
            for lang in ["zh-Hans", "en"] {
                for approx in [false, true] {
                    let text = SavingsGoalStore.lineText(progress, currency: "GBP",
                                                         approx: approx, lang: lang)
                    for banned in ["超", "该", "太", "建议", "加油", "棒", "!", "！",
                                   "well done", "great", "keep it up"] {
                        #expect(!text.lowercased().contains(banned.lowercased()),
                                "「\(banned)」出现在：\(text)")
                    }
                }
            }
        }
    }

    /// 六种语言都出得来（模块名与能力标题走 `L()`，⛔ 不许有一档是空的）。
    @Test("两条能力的标题在六种语言下都非空")
    func capabilityTitlesRenderEverywhere() {
        for key in [CapabilityKey.savingsGoalSet, .savingsGoalClear] {
            for lang in AppLanguage.all {
                #expect(!CapabilityRegistry.capability(key).title(lang).isEmpty)
            }
        }
    }
}

// MARK: - 两条能力（预览 == 落库；≤0 一律拒绝）
