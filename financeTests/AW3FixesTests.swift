//
//  AW3FixesTests.swift
//  financeTests
//
//  **AI 验收 part 3a（2026-10-31）六条新发现 + 两条遗留的会红读者**（协调者已逐条裁定，证据目录
//  `docs/validation/release-followup-2026-10-11/round2-2026-10-18/ai-waves/aw3-fixes-20261031/`）。
//
//  ⭐ 这个文件**只用 5dee23f0 上已经有的入口**（`LedgerEditRules.resolve` / `AssistantDeltaSchema.codePriors` /
//  `AssistantCapabilityMatcher.options` / `AssistantRouterRules.decideWithEvidence` / `CapabilityError.message` /
//  `CapabilityRegistry` 的预览）—— 修前那棵树上它编得过、每一条都红在断言上（红绿对照在证据 README）。
//  用到本批新入口的读者（报税导出那条零模型路、查询拒绝那句话术的挑选、界面名表对拍）在 `AW3FixesNewAPITests.swift`。
//
//  ① AW3-F01「记成 X」是改分类的动作词（`AW3RecordAsTests`）
//  ② AW3-F02 金额那一格模型给不出来 ⇒ 读原话（`AW3AmountFallbackTests`）
//  ③ AW3-F04 概念卡那一格的代码先验（`AW3ConceptCardPriorTests`）
//  ④ AW3-F05 界面名里夹着别族的标记不算数（`AW3FeatureNameShadowTests`）
//  ⑤ W5-9.02 导航缺期次的追问话术（`AW3NavigationPeriodAskTests`）
//  ⑥ AW1-F01 闸门只靠标签票打开 ⇒ 问一句（`AW3TagOnlyGateTests`）
//
//  ⚠️ UserDefaults 一律**注入**（`UserDefaults(suiteName:)`）—— ⛔ 永远不碰 `.standard`。
//  ⚠️ 零 `import FoundationModels`：这里测的是模型**外围**的纯代码；「模型那一格」由测试按真机那一次的形状注入（⛔ 不调端侧模型）。
//  ⚠️ `#expect` 第二参只收单个字面量（本仓碑）—— 要带上下文一律走 `Issue.record("…\(x)…")`。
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
    let suite = "AW3FixesTests.\(label).\(UUID().uuidString)"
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

/// 伦敦时区、公历：账单周期从 1 号起（`bulkEditPlan` 的 `startDay` 显式传 1）。
private var londonCalendar: Calendar {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "Europe/London")!
    return cal
}

private func londonDay(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
    londonCalendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
}

/// 配动词第二跳的候选全集（同 `SmartSettingsView.resolveConfigure`：⛔ featureGuide 不进这一跳）。
private let allCapabilityKeys = CapabilityKey.allCases.filter { $0 != .featureGuide }.map(\.rawValue)

// MARK: - ① AW3-F01：「记成 X」

@MainActor
struct AW3RecordAsTests {

    private let zhCats = ["餐饮", "咖啡", "日用", "交通", "购物", "娱乐", "账单", "订阅"]

    /// 门面句（W2-2.01）：第一跳照旧摆动词 chips（否定「不是」），用户点「改账」⇒ 同一句话钉住改动词重发
    /// （`SmartSettingsView.resolveEdit`）。⇒ 这里把那条路逐步走一遍：措辞拒绝那一跳放行 → 抽参数（模型一格都不给）→
    /// 单笔那一层不接手 → 能力边界放行 → 预览是「把 1 笔账改成「餐饮」」。⛔ 不是一次静默写入：预览零写库。
    @Test("W2-2：改账 chip 上「这笔账记成餐饮而不是咖啡」⇒ 一张「把 1 笔账改成「餐饮」」的预览卡（路由那一跳照旧问一句）")
    func facadeSentenceBuildsTheOneEntryCard() throws {
        let text = "这笔账记成餐饮而不是咖啡"
        // 第一跳：照旧落 chips（路由一个字没变）。
        #expect(AssistantRouterRules.decideWithEvidence(utterance: text).route == .unclear)

        #expect(LedgerEditRules.refusal(for: text) == nil)
        #expect(LedgerEditRules.actionPrior(text) == .recategorize)
        let request = LedgerEditRules.resolve(utterance: text, raw: [:], categories: zhCats)
        #expect(!request.hasUnstatedAction)
        #expect(request.action == .recategorize)
        #expect(request.targetCategory == "餐饮")
        #expect(request.category == "咖啡")
        #expect(EntryEditRules.resolve(utterance: text, request: request, receiptID: UUID()) == nil)
        #expect(LedgerEditRules.unsupported(request) == nil)

        // 账本：刚记的那一笔「WaveRuntimeTarget 45 · 咖啡」（W2-2 的 set-up），再加一笔上个月的餐饮。
        let manager = try makeManager()
        let now = londonDay(2026, 10, 31)
        _ = try manager.save(amount: 45, currency: "GBP", merchant: "WaveRuntimeTarget",
                             date: londonDay(2026, 10, 31, hour: 11), category: "咖啡")
        _ = try manager.save(amount: 12, currency: "GBP", merchant: "Lunch",
                             date: londonDay(2026, 9, 15), category: "餐饮")
        let plan = try #require(manager.bulkEditPlan(request, now: now, calendar: londonCalendar, startDay: 1))
        #expect(plan.matchedCount == 1)
        #expect(plan.targetCategory == "餐饮")
    }

    /// 「记成」的两个读法：指令（后面紧跟新值）算；**旧值叙述**（这一小句里「记成」后面还有「了」）不算 ——
    /// 后一族的落点逐字照旧（`AiAuditBlindDevTests.singularDeicticShutsTheCopulaBranch` 钉着同一句）。
    @Test("「记成」：改账指令算动作，旧值叙述（记成餐饮了 / 记成了交通）照旧不算")
    func commandCountsNarrativeDoesNot() {
        for text in ["把这几笔记成日用", "星巴克那几笔都记成餐饮", "这笔账记成餐饮而不是咖啡"] {
            if LedgerEditRules.actionPrior(text) != .recategorize {
                Issue.record("「\(text)」没读成改分类")
            }
        }
        for text in ["这笔记成餐饮了，其实是日用", "上周那几笔记成了交通，实际是购物", "刚才那笔日期记成昨天了"] {
            if LedgerEditRules.actionPrior(text) != nil {
                Issue.record("旧值叙述「\(text)」被读成了一个动作")
            }
            let request = LedgerEditRules.resolve(utterance: text, raw: [:], categories: zhCats)
            // ⛔ 叙述里紧挨着「记成」的那个名字是**旧**值，⛔ 不许当成落点。
            if request.targetCategory == "餐饮" || request.targetCategory == "交通" {
                Issue.record("旧值叙述「\(text)」把旧值当成了落点 \(request.targetCategory ?? "-")")
            }
        }
    }

    /// 「记成」动词中立（记成垫付 / 记成共享 / 记成 50）⇒ 只靠它选中改分类时⛔ 不开模型的目标格：
    /// 模型随手挑的一个分类不许活下来变成一张「改成 X」的卡（碑在 `LedgerEditRules.wantsModelTarget`）。
    @Test("「星巴克那几笔记成垫付」：动作是改分类，但模型挑的分类不许当落点（落点只从原话来）")
    func recordAsNeverOpensTheModelTarget() throws {
        let text = "星巴克那几笔记成垫付"
        #expect(LedgerEditRules.actionPrior(text) == .recategorize)
        #expect(!LedgerEditRules.wantsModelTarget(text))
        let request = LedgerEditRules.resolve(utterance: text,
                                              raw: ["action": "recategorize", "targetCategory": "餐饮", "merchant": "星巴克"],
                                              categories: zhCats)
        #expect(request.targetCategory == nil)
        #expect(LedgerEditRules.unsupported(request) != nil)
        let manager = try makeManager()
        #expect(manager.bulkEditPlan(request, now: londonDay(2026, 10, 31), calendar: londonCalendar, startDay: 1) == nil)
    }
}

// MARK: - ② AW3-F02：金额补位

@MainActor
struct AW3AmountFallbackTests {

    /// 真机那一次的形状：模型的金额格是 `)`（评测台 `recurring-add-plain-negative` 同一句，2026-09-22 起）——
    /// `decode` 剥壳剥空 ⇒ 这一格**缺席**。⛔ 这里不另造一条路：照 `decode` 那一步的判据（`stripAmountWrappers`）放进 raw。
    private func modelRaw(_ other: [String: String], amount: String?) -> [String: String] {
        var raw = other
        if let amount, let stripped = AssistantDeltaSchema.stripAmountWrappers(amount) { raw["amount"] = stripped }
        return raw
    }

    /// 读不出恰好一个钱数（零个 / 两个以上）⇒ 照旧缺格（「还差一格：金额。」）；模型给了能用的值 ⇒ 一律不碰；
    /// 射程外的能力（编辑周期账 / 预算 / 存钱目标）⇒ 一律不补（理由在 `amountFallbackCapabilities`）。
    @Test("只在「恰好一个钱数 ∧ 模型那一格缺席 ∧ 能力在射程里」时补；按实际金额确认那一条同样补")
    func fallbackOnlyWhenExactlyOneAmount() {
        let base: [String: String] = ["merchant": "房租", "currency": "GBP", "period": "monthly", "nextDueDate": "2026-11-01"]
        func amount(_ text: String, _ raw: [String: String] = [:], _ capability: String = "recurringAdd") -> String? {
            AssistantDeltaSchema.codePriors(base.merging(raw) { $1 }, utterance: text, capability: capability,
                                            vocabulary: [:])["amount"]
        }
        // 按实际金额确认一期（必填、就是那一个数）。
        #expect(AssistantDeltaSchema.codePriors([:], utterance: "这期房租按实际 2100 记",
                                                capability: "recurringConfirmDueWithAmount", vocabulary: [:])["amount"] == "2100")
        // 零个：
        #expect(amount("房租每个月都要交，下次 11 月 1 号") == nil)
        // 两个以上：
        #expect(amount("房租每月 850 英镑，押金 1700") == nil)
        #expect(AssistantDeltaSchema.codePriors([:], utterance: "这个月房租 900 不是 850",
                                                capability: "recurringConfirmDueWithAmount", vocabulary: [:])["amount"] == nil)
        // 模型给了能用的值 ⇒ 不碰（覆盖模型不在本批射程里）。
        #expect(amount("房租每月 850 英镑", ["amount": "900"]) == "900")
        // 射程外：
        #expect(AssistantDeltaSchema.codePriors(["merchant": "房租"], utterance: "把房租改名成 Flat 2",
                                                capability: "recurringUpdate", vocabulary: [:])["amount"] == nil)
        #expect(AssistantDeltaSchema.codePriors([:], utterance: "预算按周 500",
                                                capability: "budgetSet", vocabulary: [:])["budgetAmount"] == nil)
    }
}

// MARK: - ③ AW3-F04：概念卡那一格

@MainActor
struct AW3ConceptCardPriorTests {

    /// W2-10 fr / es / pt 的门面句，加英文对照（英文 W2-10.01 当时就是对的）与中文。
    @Test("「désactiver avec les autres」一族：模型那一格填什么都不算 ⇒ 卡那一格由代码定成「往来」", arguments: [
        "désactiver avec les autres", "desactivar con otros", "desativar com outros",
        "turn off with others", "把往来这一块关掉",
    ])
    func namedCardWinsOverTheModel(_ text: String) {
        for model in ["counter", "annualised", "pocket", nil] as [String?] {
            var raw: [String: String] = [:]
            if let model { raw["conceptCard"] = model }
            for capability in ["conceptCardDisable", "conceptCardEnable"] {
                let out = AssistantDeltaSchema.codePriors(raw, utterance: text, capability: capability, vocabulary: [:])
                if out["conceptCard"] != "dealings" {
                    Issue.record("「\(text)」\(capability) 模型给 \(model ?? "∅") ⇒ \(out["conceptCard"] ?? "∅")")
                }
            }
        }
    }

    /// 点名零张 / 两张以上 ⇒ 照旧信模型；「人情往来」里的「往来」不是卡名（那是一个模块）。
    @Test("点名零张 / 两张 / 卡名夹在模块名里 ⇒ 照旧信模型那一格；点名恰好一张 ⇒ 代码定")
    func onlyExactlyOneNamedCard() {
        func card(_ text: String, model: String = "counter") -> String? {
            AssistantDeltaSchema.codePriors(["conceptCard": model], utterance: text,
                                            capability: "conceptCardDisable", vocabulary: [:])["conceptCard"]
        }
        #expect(card("关掉这一块") == "counter")
        #expect(card("turn off pockets and with others") == "counter")
        #expect(card("把人情往来这一块关掉", model: "pocket") == "pocket")
        #expect(card("把口袋这一块关掉", model: "dealings") == "pocket")
    }
}

// MARK: - ④ AW3-F05：界面名里夹着的别族标记

struct AW3FeatureNameShadowTests {

    @Test("W2-12：「把固定支出年化这一块关掉」候选只剩模块开关那一对（新建周期账、概念卡都不在）")
    func annualisedModuleOffLandsOnTheModulePair() {
        #expect(AssistantCapabilityMatcher.options(for: "把固定支出年化这一块关掉", allKeys: allCapabilityKeys)
                == ["moduleDisable", "moduleEnable"])
        // 路由那一跳照旧是配动词。
        #expect(AssistantRouterRules.decideWithEvidence(utterance: "把固定支出年化这一块关掉").route == .verb(.configure))
    }

    /// 同族（模块名里夹着别族的标记）：「固定支出」⊂「固定支出年化」、「往来」⊂「人情往来」。
    @Test("模块名里夹着的「固定支出 / 往来」对周期账 / 概念卡不算数；单独说的时候照旧算", arguments: [
        ("关掉固定支出年化", ["moduleDisable", "moduleEnable"]),
        ("把固定支出年化那个模块关掉", ["moduleDisable", "moduleEnable"]),
        ("打开固定支出年化", ["moduleEnable", "moduleDisable"]),
        ("把人情往来关掉", ["moduleDisable", "moduleEnable"]),
        ("把人情往来这一块关掉", ["moduleDisable", "moduleEnable"]),
    ])
    func namesShadowForeignMarkers(_ text: String, _ expected: [String]) {
        let options = AssistantCapabilityMatcher.options(for: text, allKeys: allCapabilityKeys)
        if options != expected {
            Issue.record("「\(text)」候选是 \(options)，应是 \(expected)")
        }
    }

    /// 反面：名字不在场时一条都不动（「加一个固定支出」是周期账、「往来这一块」是概念卡）。
    @Test("名字不在场时照旧：「加一个固定支出」仍是周期账，「把往来这一块关掉」仍是概念卡那一对")
    func unchangedWithoutTheName() {
        #expect(AssistantCapabilityMatcher.candidates(for: "加一个固定支出：房租每月 800") == ["recurringAdd"])
        #expect(AssistantCapabilityMatcher.options(for: "把往来这一块关掉", allKeys: allCapabilityKeys)
                == ["conceptCardDisable", "conceptCardEnable"])
        // 名字在场的那一句（修前多一条 recurringAdd）—— 这一条才是会红的那一半。
        #expect(!AssistantCapabilityMatcher.candidates(for: "打开固定支出年化").contains("recurringAdd"))
    }
}

// MARK: - ⑤ W5-9.02：导航缺期次的追问

@MainActor
struct AW3NavigationPeriodAskTests {

    /// 每门语言：一句**真会被路由到导航**的话（零模型实测）、带上提示里的年份写法、带上提示里的相对说法、提示里该出现的两样东西。
    private static let languages: [(lang: String, bare: String, withYear: String, relative: String, hints: [String])] = [
        ("zh-Hans", "打开7月的回顾", "打开2026年7月的回顾", "打开上个月的回顾", ["2026年7月", "上个月"]),
        ("en", "take me to the review for July", "take me to the review for 2026-07",
         "take me to the review for last month", ["2026-07", "last month"]),
        ("fr", "montre-moi l'analyse de juillet", "montre-moi l'analyse de 2026-07",
         "montre-moi l'analyse du mois dernier", ["2026-07", "le mois dernier"]),
        ("de", "zeig mir die Analyse vom Juli", "zeig mir die Analyse für 2026-07",
         "zeig mir die Analyse vom letzten Monat", ["2026-07", "letzten Monat"]),
        ("es", "muéstrame el análisis de julio", "muéstrame el análisis de 2026-07",
         "muéstrame el análisis del mes pasado", ["2026-07", "el mes pasado"]),
        ("pt", "mostra-me a análise de julho", "mostra-me a análise de 2026-07",
         "mostra-me a análise do mês passado", ["2026-07", "o mês passado"]),
    ]

    private func period(_ text: String) -> String? {
        AssistantDeltaSchema.codePriors(["navigationPeriod": "2026-10"], utterance: text, capability: "navigateTo",
                                        vocabulary: [:], today: "2026-10-31")["navigationPeriod"]
    }

    @Test("其余各格照旧走通用模板（只改「哪一期」那一句）")
    func otherFieldsKeepTheGenericTemplate() {
        #expect(CapabilityError.missingValue(.amount).message("zh-Hans") == "还差一格：金额。")
        #expect(CapabilityError.missingValue(.amount).message("en") == "Missing Amount.")
        #expect(CapabilityError.missingValue(.navigationPeriod).message("en")
                == "Which month? Say it again with the year in numbers, like 2026-07, or say \"last month\".")   // L() 英文直引号
    }
}

// MARK: - ⑥ AW1-F01：闸门只靠标签票打开

struct AW3TagOnlyGateTests {

    /// part 1 A-21 三句：词表、金额形状、先验一样都没有（零模型 trace 落 `outOfScope`），真机上标签票把闸门打开。
    /// ⚠️ 标签取两代表里都有的词（`restaurant` / `设置` / `settings`）——26 与 27 运行时都投出一票。
    @Test("A-21：闸门只靠标签票打开 ⇒ 摆动词 chips，⛔ 不按模型 / 标签那一票落动词（不跑查账引擎、不出可确认的卡）", arguments: [
        ("did you see the review of that restaurant", ["restaurant", "review"], AssistantVerb.query),
        ("帮我设置一个闹钟", ["设置", "闹钟"], AssistantVerb.log),
        ("change the settings on my camera", ["settings", "camera"], AssistantVerb.log),
    ])
    func tagOnlyGateAsks(_ text: String, _ tags: [String], _ model: AssistantVerb) {
        let voted = AssistantRouterRules.decideWithEvidence(utterance: text, tags: tags, modelVerb: model)
        // 前提：开闸的只有标签那一票。
        #expect(voted.evidence.tagVerb != nil)
        #expect(!voted.evidence.domainSignal)
        #expect(voted.evidence.prior == nil)
        #expect(voted.route == .unclear)
        #expect(AssistantRouterRules.decideWithEvidence(utterance: text, tags: tags, modelVerb: nil).route == .unclear)
        // 没有标签票时照旧域外（这一条修前修后一样）。
        #expect(AssistantRouterRules.decideWithEvidence(utterance: text, tags: [], modelVerb: model).route == .outOfScope)
    }

    /// 反面：句里有词表证据 / 金额形状 / 先验的句子一个字不变（标签票照旧能投）。
    @Test("有词表证据的句子照旧（标签票照旧参与）；只有标签票的句子改成问一句")
    func lexiconEvidenceUnchanged() {
        let restaurant = AssistantRouterRules.decideWithEvidence(utterance: "how much did I spend at the restaurant",
                                                                 tags: ["restaurant"], modelVerb: .query)
        #expect(restaurant.evidence.domainSignal)
        #expect(restaurant.route == .verb(.query))
        let coffee = AssistantRouterRules.decideWithEvidence(utterance: "Starbucks 4.50", tags: ["coffee"], modelVerb: .log)
        #expect(coffee.route == .verb(.log))
        // 会红的那一半：只有标签票。
        #expect(AssistantRouterRules.decideWithEvidence(utterance: "did you see the review of that restaurant",
                                                        tags: ["restaurant"], modelVerb: nil).route == .unclear)
    }
}
