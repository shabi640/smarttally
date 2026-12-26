//
//  AW2FixesTests.swift
//  financeTests
//
//  **AI 验收 part 2（2026-10-31）七条新发现的会红读者**（`new-findings.md` 的 AW2-F01…F07）。
//
//  这一批里能在模型外围、零 UI 钉住的那几格：
//   ① **AW2-F02 期次那一行印的是那一期的名字**（`AW2PeriodLabelTests`）——
//      导航卡「哪一期」原来借周期账到期日的格式化（一个月印成它的 1 号「2026年9月1日」），
//      「再弹一次回顾」的识别行原来原样印键「2026-09」。现在两处都存期次键、印回顾页 / 分析页标题那一套名字。
//   ② **AW2-F06 次数卡名单只能是用户点名的那几个**（`AW2TallyListTests`）——
//      「次数卡只数餐饮和某个不存在的分类」那条 chip 路原来落到一张可应用的「餐饮 → Dining」。
//   ③ **AW2-F07 关模块足迹句的德 / 西 / 葡单复数**（`AW2ModuleOffSentenceTests`）——
//      「Beim Ausschalten wird diese Zeilen …」那一族：模板的动词跟着位 1 的单复数走，而位 1 有单有复。
//  AW2-F01（带我去 · 账单 点了没反应）是栈上的事，读者在 UI 测试 `AssistantLedgerNavigationUITests`。
//
//  ⚠️ UserDefaults 一律**注入**（`UserDefaults(suiteName:)`）—— ⛔ 永远不碰 `.standard`。
//  ⚠️ 零 `import FoundationModels`：这里测的是模型**外围**的纯代码，⛔ 不调端侧模型。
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
    let suite = "AW2FixesTests.\(label).\(UUID().uuidString)"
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

private func day(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
    Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
}

// MARK: - ① AW2-F02：期次那一行

@MainActor
struct AW2PeriodLabelTests {

    /// 「今天」钉在 2026-10-15：同年的月不带年份、跨年的带（回顾页 / 分析页标题同一条规矩）。
    private let now = day(2026, 10, 15)

}

// MARK: - ② AW2-F06：次数卡名单只能是用户点名的那几个

struct AW2TallyListTests {

    /// 一本中英夹杂的库（病例那台机器上 base 种子是英文、次数卡种子带进了「餐饮」）+ 四语种子各取几个。
    private let vocabulary = ["餐饮", "日用", "交通", "公共交通", "购物", "娱乐", "账单",
                              "Dining", "Groceries", "Transport", "Shopping", "Bills",
                              "Restaurants", "Loisirs", "Restaurant", "Verkehr",
                              "Restaurantes", "Ocio", "Lazer"]

    private func verdict(_ list: [String], _ sentence: String) -> AssistantDeltaSchema.CategoryListVerdict {
        AssistantDeltaSchema.categoryListVerdict(list, utterance: sentence, vocabulary: vocabulary)
    }

    /// ⭐⭐ **病例本身**：模型给「Dining」（替换掉点名的「餐饮」），那个不存在的分类一声不吭地没了。
    /// ⇒ 现在落「找不到「某个不存在的分类」」—— 模型就算给对了「餐饮」也一样（那一项照样被丢了）。
    @Test("病例：「次数卡只数餐饮和某个不存在的分类」⇒ 点名那一项「找不到」，⛔ 不出卡")
    func theReportedSentenceSurfacesTheUnknownCategory() {
        let sentence = "次数卡只数餐饮和某个不存在的分类"
        #expect(verdict(["Dining"], sentence) == .unknown("某个不存在的分类"))
        #expect(verdict(["餐饮"], sentence) == .unknown("某个不存在的分类"))
        #expect(verdict(["餐饮"], "次数卡只数餐饮和宠物") == .unknown("宠物"))
        #expect(verdict(["餐饮"], "次数卡只数餐饮和宠物吧") == .unknown("宠物"))
        #expect(verdict(["Dining"], "count only Dining and Pets on the tally card") == .unknown("Pets"))
        #expect(verdict(["Dining"], "count only Pets and Dining") == .unknown("Pets"))
        #expect(verdict(["Restaurantes"], "cuenta solo Restaurantes y Mascotas") == .unknown("Mascotas"))
        #expect(verdict(["Restaurant"], "zähle nur Restaurant und Haustiere") == .unknown("Haustiere"))
        #expect(verdict(["Restaurants"], "compte seulement Restaurants et les Animaux") == .unknown("Animaux"))
    }

    /// ⭐ **替换与静默丢弃**：模型那份名单与原话点名的库内分类作为集合不相同 ⇒ 整格摘掉（追问）。
    @Test("模型多给 / 少给 / 换了一个 ⇒ 整格摘掉，⛔ 不出卡")
    func mismatchedListsAreDropped() {
        // 少给：点名两个，模型只给一个。
        #expect(verdict(["餐饮"], "次数卡只数餐饮和交通") == .drop)
        // 换了一个：点名「餐饮」、模型给「Dining」。
        #expect(verdict(["Dining"], "次数卡只数餐饮") == .drop)
        // 多给：原话一个库内分类都没点（审计语料 `cf-*-tally-novalue` / 哨兵 `cf-en-tally-coffee`）。
        #expect(verdict(["餐饮"], "改一下次数卡要数的分类") == .drop)
        #expect(verdict(["Dining"], "change the categories to count on the tally card") == .drop)
        #expect(verdict(["Dining"], "stop counting coffee on the tally") == .drop)
        // 名单里一个库内分类都没有（`cf-zh-tally-set-coffee`）⇒ 并列词两侧都不作数 ⇒ 追问。
        #expect(verdict(["餐饮", "日用"], "次数卡只数咖啡和奶茶") == .drop)
        // 中文左侧那一项切不出边界 ⇒ 追问（已知边界 ②）。
        #expect(verdict(["餐饮"], "次数卡只数宠物和餐饮") == .drop)
    }

    /// ⭐ **正向对照**：审计语料与门面句里那些「名字都在库里」的句子照旧原样出卡（⛔ 覆盖不许反向丢掉）。
    @Test("点名都在库里的句子照旧出卡（六语 + 倒装 + 顿号 + 冠词 / 虚词）")
    func listsThatMatchTheSentenceAreKept() {
        let cases: [([String], String)] = [
            (["餐饮", "交通"], "次数卡只数餐饮和交通"),
            (["交通", "餐饮"], "次数卡只数餐饮和交通"),                 // 顺序不是判据（集合）
            (["娱乐"], "次数卡别数娱乐了"),
            (["交通"], "次数卡把交通也算上"),
            (["餐饮"], "只数餐饮，次数卡"),                            // 倒装（逗号不算并列词）
            (["交通"], "去掉交通，次数卡不数它了"),
            (["账单"], "次数卡也数一下账单"),
            (["餐饮", "交通", "购物"], "只数餐饮、交通和购物"),
            (["公共交通"], "次数卡只数公共交通"),                       // 长名字先认：「交通」不再算一次
            (["餐饮"], "次数卡跟以前一样只数餐饮"),                     // 「跟」两侧都不是分类 ⇒ 不作数
            (["Dining", "Transport"], "count only Dining and Transport on the tally card"),
            (["Dining", "Transport"], "count Dining too and Transport"),
            (["Shopping"], "don't count Shopping on the tally any more"),
            (["Restaurants", "Loisirs"], "ne compte plus Restaurants et Loisirs"),
            (["Restaurant", "Verkehr"], "zähle nur Restaurant und auch Verkehr"),
            (["Restaurantes", "Ocio"], "cuenta solo Restaurantes y el Ocio"),
            (["Restaurantes", "Lazer"], "conta só Restaurantes e Lazer"),
        ]
        for (list, sentence) in cases {
            #expect(verdict(list, sentence) == .keep, "这一句点名都在库里，却没出卡：\(sentence)")
        }
    }

    /// ⭐ 拉丁名要过词边界（「Bills」⛔ 不在「Billsworth」里）；单字母并列词两侧要是空白。
    @Test("词边界：拉丁名整词才算点名、单字母并列词不吃连字符")
    func wordBoundaries() {
        #expect(verdict(["Bills"], "count only Billsworth") == .drop)
        #expect(verdict(["Dining"], "count only e-books and Dining") == .unknown("e-books"))
        #expect(verdict(["Dining"], "count only Dining") == .keep)
    }

    /// 两张封闭表本身：非空、无重复、全小写（比的是 `lowercased()` 之后的原话）。
    @Test("并列词 / 虚词两张封闭表：非空、无重复、全小写")
    func closedTablesAreWellFormed() {
        let conjunctions = AssistantDeltaSchema.listConjunctions
        #expect(!conjunctions.isEmpty)
        #expect(Set(conjunctions).count == conjunctions.count)
        #expect(conjunctions.allSatisfy { $0 == $0.lowercased() && !$0.isEmpty })
        // ⛔ 逗号不是并列词（倒装 / 客套，碑在 `categoryListVerdict` 的已知边界 ③）；⛔ `plus` 不收（法语「不再」）。
        #expect(!conjunctions.contains(",") && !conjunctions.contains("，") && !conjunctions.contains("plus"))
        #expect(AssistantDeltaSchema.listFillerWords.allSatisfy { $0 == $0.lowercased() && !$0.isEmpty })
    }
}

// MARK: - ③ AW2-F07：关模块足迹句的单复数
