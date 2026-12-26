//
//  BudgetStoreTests.swift
//  financeTests
//
//  钉住月度预算的存取与比较口径（Services/BudgetStore.swift，轮 7 契约 §1）:
//
//  · compare 边界:**恰好花完 = remaining(0)**(花到预算线不是越过预算线)——
//    这是契约点名的边界,差一分钱各归各档。
//  · 存取约定:「≤0 或不存在 = 未设置」在读写两口都成立;set(nil/0/负数) 一律回到未设置。
//  · lineText:zh/en 双档、≈ 前缀贴金额、金额经 MoneyFormatter.string 跟设备地区。
//    断言用同一格式化契约对拍、不硬编码符号位（SaveInsightTests 同款）。
//  · 文案红线:无「超/该/太/建议」、无感叹号 ——「比预算多 €20」是陈述,不是审判。
//
//  ⚠️ 存取测试动的是真 UserDefaults.standard:进出都恢复原值,不给别的测试留脏状态。
//

import Testing
import Foundation
@testable import finance

struct BudgetStoreTests {

    /// 把 amountKey 清干净跑 body，收尾恢复进来时的值（测试宿主的 UserDefaults 是共享的）。
    private func withCleanDefaults(_ body: () -> Void) {
        let old = UserDefaults.standard.object(forKey: BudgetStore.amountKey)
        UserDefaults.standard.removeObject(forKey: BudgetStore.amountKey)
        body()
        if let old {
            UserDefaults.standard.set(old, forKey: BudgetStore.amountKey)
        } else {
            UserDefaults.standard.removeObject(forKey: BudgetStore.amountKey)
        }
    }

    @Test("存取:不存在 = nil;正数可读回;nil / 0 / 负数 = 关闭(回到未设置)")
    func storageSemantics() {
        withCleanDefaults {
            #expect(BudgetStore.monthlyAmount == nil)          // 键不存在
            BudgetStore.set(800)
            #expect(BudgetStore.monthlyAmount == 800)
            BudgetStore.set(nil)                               // 「关闭预算」
            #expect(BudgetStore.monthlyAmount == nil)
            BudgetStore.set(500)
            BudgetStore.set(0)                                 // 0 = 未设置(契约 §1)
            #expect(BudgetStore.monthlyAmount == nil)
            BudgetStore.set(-10)
            #expect(BudgetStore.monthlyAmount == nil)
        }
    }

    @Test("compare 边界:恰好花完 = remaining(0) 不是 over;差一分钱各归各档")
    func compareBoundaries() {
        #expect(BudgetStore.compare(spent: 800, budget: 800) == .remaining(0))
        // 期望值用与实现同一条算式(budget−spent / spent−budget),浮点位级一致。
        #expect(BudgetStore.compare(spent: 799.99, budget: 800) == .remaining(800 - 799.99))
        #expect(BudgetStore.compare(spent: 800.01, budget: 800) == .over(800.01 - 800))
        #expect(BudgetStore.compare(spent: 0, budget: 800) == .remaining(800))
        // 净退款月(spent < 0):剩得比预算还多 —— 算术如实,不做特判。
        #expect(BudgetStore.compare(spent: -50, budget: 800) == .remaining(850))
    }

    @Test("lineText:zh/en、≈ 前缀贴金额、金额经 MoneyFormatter(全 App 印钱的唯一出口)")
    func lineTextVariants() {
        let eighty = MoneyFormatter.string(80, code: "EUR")
        let twenty = MoneyFormatter.string(20, code: "EUR")
        #expect(BudgetStore.lineText(.remaining(80), currency: "EUR", approx: false, lang: "zh-Hans")
                == "预算还剩 \(eighty)")
        #expect(BudgetStore.lineText(.remaining(80), currency: "EUR", approx: true, lang: "zh-Hans")
                == "预算还剩 ≈\(eighty)")
        #expect(BudgetStore.lineText(.over(20), currency: "EUR", approx: false, lang: "zh-Hans")
                == "比预算多 \(twenty)")
        #expect(BudgetStore.lineText(.over(20), currency: "EUR", approx: true, lang: "zh-Hans")
                == "比预算多 ≈\(twenty)")
        #expect(BudgetStore.lineText(.remaining(80), currency: "EUR", approx: false, lang: "en")
                == "\(eighty) left in budget")
        #expect(BudgetStore.lineText(.over(20), currency: "EUR", approx: true, lang: "en")
                == "≈\(twenty) over budget")
    }

    /// U84(2026-10-18):这一行原来走裸 `.formatted(.currency)`,与同一张概览卡上走 `MoneyFormatter` 的
    /// hero / 存钱目标行分家 —— 负号 U+002D 对 U+2212、en_PT 的千分位 U+00A0 对 U+202F。
    /// ⚠️ 判据只用与宿主地区无关的两件事:负数看真减号,≥1000 看「等于 MoneyFormatter 本身」;
    /// ⛔ 不断言绝对的 U+202F(那会与跑测试那台机的地区耦合,§7-92 同族)。
    /// (`compare` 不会给出负的差额 —— 负数那一格是直接喂进来的判别输入,⛔ 不是生产形态。)
    @Test("lineText:负数是真减号、≥1000 与 MoneyFormatter 同串(判别 U84 迁没迁)")
    func lineTextGoesThroughMoneyFormatter() {
        for lang in ["zh-Hans", "en"] {
            let negative = BudgetStore.lineText(.remaining(-12.5), currency: "EUR", approx: false, lang: lang)
            let scalars = Set(negative.unicodeScalars.map(\.value))
            #expect(scalars.contains(0x2212))
            #expect(!scalars.contains(0x002D))
            let big = MoneyFormatter.string(1234.5, code: "EUR")
            #expect(BudgetStore.lineText(.over(1234.5), currency: "EUR", approx: false, lang: lang)
                    == L("比预算多 \(big)", "\(big) over budget", lang))
        }
    }

    @Test("文案红线:任何档任何语言无「超/该/太/建议」、无感叹号、无红色审判词")
    func noJudgmentWords() {
        for comparison in [BudgetStore.Comparison.remaining(80), .remaining(0), .over(20)] {
            for lang in ["zh-Hans", "en"] {
                for approx in [false, true] {
                    let text = BudgetStore.lineText(comparison, currency: "EUR",
                                                    approx: approx, lang: lang)
                    for banned in ["超", "该", "太", "建议", "!", "!"] {
                        #expect(!text.contains(banned), "「\(banned)」出现在:\(text)")
                    }
                }
            }
        }
    }
}
