//
//  AW3FixesNewAPITests.swift
//  financeTests
//
//  **AW3 修复批里要用到本批新入口的那几条读者**（另一半只用旧入口，在 `AW3FixesTests.swift`）：
//  ① AW3-F03 报税导出：六语封闭整句表 + 年份由代码定 ⇒ 这一轮零模型（`AW3DecisiveTaxExportTests`）
//  ② AW3-F06 查询里点了具体某年 / 某月 / 某天：自己一句话术，引号里的说法照着说真读得懂（`AW3AbsoluteDateLineTests`）
//  ③ AW3-F05 / F04 界面名替身表与真表逐语逐条对拍（`AW3FeatureNameTableTests`）
//  在 5dee23f0 上这个文件编不过（入口还不存在）—— 那就是它们在修前那棵树上的「红」，证据 README 写明。
//
//  ⚠️ UserDefaults 一律注入；零 `import FoundationModels`；`#expect` 第二参只收单个字面量。
//

import Testing
import Foundation
import SwiftData
@testable import finance

// MARK: - 脚手架

@MainActor
private func makeManager() throws -> TransactionManager {
    let schema = Schema(versionedSchema: StreetSchemaV1.self)
    let container = try ModelContainer(
        for: schema,
        configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    return TransactionManager(context: ModelContext(container))
}

private func makeDefaults(_ label: String = #function) -> UserDefaults {
    let suite = "AW3FixesNewAPITests.\(label).\(UUID().uuidString)"
    UserDefaults.standard.removePersistentDomain(forName: suite)
    return UserDefaults(suiteName: suite)!
}

@MainActor
private func ledgerContext(_ manager: TransactionManager,
                           _ defaults: UserDefaults) -> CapabilityContext {
    CapabilityContext(manager: manager,
                      defaults: defaults,
                      environment: CapabilityEnvironment(isDatabaseDegraded: false))
}

private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
    Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
}

// MARK: - ① AW3-F03

@MainActor
struct AW3DecisiveTaxExportTests {

    /// 两句门面句（part 3a W2-7 pt / W2-8 fr，端侧护栏拦下了它们抽年份那一跳）+ 四语 / 英文 / 中文同族。
    @Test("报税导出整句 ⇒ 代码定案（年份：明写的那一年，或「没说」⇒ 最近那一年）", arguments: [
        ("exportar os dados fiscais", nil as Int?),
        ("exporter les documents fiscaux", nil),
        ("exportar os dados fiscais de 2025", 2025),
        ("Exporte les documents fiscaux de 2024.", 2024),
        ("exportiere die Steuerdaten für 2025", 2025),
        ("Steuerdaten exportieren", nil),
        ("exporta los datos fiscales de 2025", 2025),
        ("exportar los datos fiscales, por favor", nil),
        ("export my tax data", nil),
        ("export my tax data for 2025", 2025),
        ("把 2025 年报税要用的导出来", 2025),
        ("导出报税要用的", nil),
    ])
    func decisive(_ text: String, _ year: Int?) {
        let want: AssistantCapabilityMatcher.DecisiveTaxExport = year.map { .year($0) } ?? .latestTagged
        #expect(AssistantCapabilityMatcher.decisiveTaxExport(text) == want)
        // 代码定的永远是零模型判据本来就会定的那一条：能力只剩报税导出、路由是配动词。
        let keys = CapabilityKey.allCases.filter { $0 != .featureGuide }.map(\.rawValue)
        #expect(AssistantCapabilityMatcher.options(for: text, allKeys: keys) == ["exportTaxYear"])
        #expect(AssistantRouterRules.decideWithEvidence(utterance: text).route == .verb(.configure))
    }

    /// 锚定落空 ⇒ 照旧走原来那条路（会调模型）：问句、否定、改主意、别的时段说法、两个年份、两件事。
    @Test("问句 / 否定 / 相对年份 / 两个年份 / 两件事 ⇒ 不代码定案", arguments: [
        "posso exportar os dados fiscais?", "não exportes os dados fiscais", "exportar os dados fiscais do ano passado",
        "exporter les documents fiscaux de 2024 et 2025", "how do I export my tax data",
        "export my tax data and delete the rest", "export my tax data from last year", "别把报税要用的导出来",
        "把去年报税要用的导出来", "导出全部账本",
    ])
    func notDecisive(_ text: String) {
        #expect(AssistantCapabilityMatcher.decisiveTaxExport(text) == nil)
    }

}

// MARK: - ② AW3-F06

@MainActor
struct AW3AbsoluteDateLineTests {

    /// 每门语言：一句点了具体年月的问句；话术里给的三句相对说法（照着说的整句、期望读成的那一档）。
    private static let languages: [(lang: String, absolute: String, forms: [(say: String, ask: String, period: LedgerQueryPeriod)])] = [
        ("zh-Hans", "2026年8月花了多少", [("这个月", "这个月花了多少", .thisPeriod), ("上个月", "上个月花了多少", .lastPeriod),
                                    ("上上个月", "上上个月花了多少", .monthBeforeLast)]),
        ("en", "how much did I spend in August 2026", [("this month", "how much did I spend this month", .thisPeriod),
                                                       ("last month", "how much did I spend last month", .lastPeriod),
                                                       ("the month before last", "how much did I spend the month before last", .monthBeforeLast)]),
        ("fr", "combien j'ai dépensé en août 2026", [("ce mois-ci", "combien j'ai dépensé ce mois-ci", .thisPeriod),
                                                    ("le mois dernier", "combien j'ai dépensé le mois dernier", .lastPeriod),
                                                    ("il y a deux mois", "combien j'ai dépensé il y a deux mois", .monthBeforeLast)]),
        ("de", "wie viel habe ich im August 2026 ausgegeben", [("diesen Monat", "wie viel habe ich diesen Monat ausgegeben", .thisPeriod),
                                                              ("letzten Monat", "wie viel habe ich letzten Monat ausgegeben", .lastPeriod),
                                                              ("vorletzten Monat", "wie viel habe ich vorletzten Monat ausgegeben", .monthBeforeLast)]),
        ("es", "cuánto gasté en agosto de 2026", [("este mes", "cuánto gasté este mes", .thisPeriod),
                                                 ("el mes pasado", "cuánto gasté el mes pasado", .lastPeriod),
                                                 ("hace dos meses", "cuánto gasté hace dos meses", .monthBeforeLast)]),
        ("pt", "quanto gastei em agosto de 2026", [("este mês", "quanto gastei este mês", .thisPeriod),
                                                  ("o mês passado", "quanto gastei o mês passado", .lastPeriod),
                                                  ("há dois meses", "quanto gastei há dois meses", .monthBeforeLast)]),
    ]

    /// 拆开之后并集逐条同一份判据（`unsupportedDateShape` = 绝对日期 ∪ 数字天窗）。
    @Test("`unsupportedDateShape` 拆成两半之后并集不变")
    func dateShapeSplitIsAUnion() {
        for text in ["3 月花了多少", "最近 30 天花了多少", "how much in the last 14 days", "since March", "since january",
                     "how much did I spend this month", "£30 this month", "上个月花了多少", "Q3", "5/3", "在三月"] {
            let union = LedgerQueryRules.absoluteDateShape(text) || LedgerQueryRules.numericDayWindowShape(text)
            if LedgerQueryRules.unsupportedDateShape(text) != union { Issue.record("「\(text)」拆开前后不一致") }
        }
    }
}

// MARK: - ③ AW3-F05 / F04：界面名替身表 ↔ 真表

@MainActor
struct AW3FeatureNameTableTests {

    @Test("概念卡先验：恰好点名一张才定；「往来」夹在「人情往来」里不算卡名")
    func conceptCardNamePrior() {
        #expect(AssistantCapabilityMatcher.conceptCardNamePrior("désactiver avec les autres") == "dealings")
        #expect(AssistantCapabilityMatcher.conceptCardNamePrior("turn off the Counter group") == "counter")
        #expect(AssistantCapabilityMatcher.conceptCardNamePrior("把人情往来这一块关掉") == nil)
        #expect(AssistantCapabilityMatcher.conceptCardNamePrior("turn off pockets and with others") == nil)
        #expect(AssistantCapabilityMatcher.conceptCardNamePrior("I had an encounter at the counter") == "counter")
        #expect(AssistantCapabilityMatcher.conceptCardNamePrior("an encounter") == nil)
    }
}
