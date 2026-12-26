//
//  ConfirmCardModelTests.swift
//  financeTests
//
//  钉住确认卡两块行的构造（`Services/Customization/ConfirmCardModel.swift`）
//  与 delta schema 对注册表的对拍（`Services/AssistantDeltaSchema.swift`）。
//
//  ⭐ 「保持不变的」那一块是**漏抽的显形处**：全 Optional delta 的可选格漏抽时会
//     沿用旧值 —— 不报错、不拦。它必须和「要改的」同屏，漏抽才从「静默」变成
//     「用户读到『周期：每月（没动）』，多点一下就能补」。
//
//  ⭐ `AssistantDeltaSchema` 那张字段表是**复刻风险的唯一来源**（Mac 上的评测台编译不到
//     `CapabilityRegistry`，所以字段清单在那边有一份）。这里逐条能力对拍：
//     少一格、多一格、顺序错一位、封闭词表抄错一个值 —— 都红。
//
//  ⚠️ 零 `import FoundationModels`：只碰 `DeltaFieldPlan` / `DeltaFieldShape` 这些普通类型，
//     ⛔ 不调 `AssistantDeltaSchema.schema(...)`（那个返回 `GenerationSchema`）。
//

import Testing
import Foundation
@testable import finance

// MARK: - ① 确认卡的两块行

struct ConfirmCardRowTests {

    private func plan(_ changes: [ConfigChange]) -> ConfigChangePlan {
        ConfigChangePlan(key: .recurringUpdate, argument: .none, changes: changes)
    }

    @Test("「要改的」只留 before != after 的行")
    func changedRowsFilterNoOps() {
        let changed = ConfigChange(field: .amount,
                                   before: .money(9.99, code: "GBP"),
                                   after: .money(12.99, code: "GBP"))
        let same = ConfigChange(field: .period,
                                before: .recurringPeriod("monthly"),
                                after: .recurringPeriod("monthly"))
        let rows = ConfirmCardModel.changedRows(plan([changed, same]))
        #expect(rows == [changed])
    }

    /// ⭐ 漏抽的可选格在 plan 里就是一条 no-op 行 —— 它必须出现在「没动的」里。
    @Test("「保持不变的」包含 plan 自己的 no-op 行（漏抽就藏在这里）")
    func unchangedRowsKeepPlanNoOps() {
        let changed = ConfigChange(field: .amount,
                                   before: .money(9.99, code: "GBP"),
                                   after: .money(12.99, code: "GBP"))
        let untouched = ConfigChange(field: .period,
                                     before: .recurringPeriod("monthly"),
                                     after: .recurringPeriod("monthly"))
        let rows = ConfirmCardModel.unchangedRows(plan([changed, untouched]), current: [:])
        #expect(rows.contains(untouched))
        #expect(!rows.contains(changed))
    }

    @Test("「保持不变的」补上这次没被碰到的其它设置")
    func unchangedRowsAppendAmbientSettings() {
        let current: [CapabilityField: ConfigValue] = [
            .budgetAmount: .money(400, code: "GBP"),
            .monthPeriodDay: .periodDay(15),
            .homeCurrency: .code("GBP"),
        ]
        let budgetChange = ConfigChange(field: .budgetAmount,
                                        before: .money(400, code: "GBP"),
                                        after: .money(500, code: "GBP"))
        let rows = ConfirmCardModel.unchangedRows(
            ConfigChangePlan(key: .budgetSet, argument: .amount(500), changes: [budgetChange]),
            current: current)
        let fields = rows.map(\.field)
        // 被改的那一格⛔ 不出现在「没动的」里
        #expect(!fields.contains(.budgetAmount))
        #expect(fields.contains(.monthPeriodDay))
        #expect(fields.contains(.homeCurrency))
        // 补上来的行 before == after（它就是「没动」）
        // ⚠️ 写成闭包不写 `\.isNoOp`：key-path-as-function 在 `#expect` 宏里会撞上
        //    throwing 重载，编译器报「call can throw」——本轮真撞过一次。
        #expect(rows.allSatisfy { $0.isNoOp })
    }

    /// `current` 里没有的字段直接跳过 —— ⛔ 不补「未设置」占位：
    /// 那会在确认卡上凭空长出一行读起来像「有个东西被关掉了」的字。
    @Test("current 里没有的字段跳过，不补占位")
    func unchangedRowsSkipUnknownCurrentValues() {
        let rows = ConfirmCardModel.unchangedRows(
            ConfigChangePlan(key: .budgetSet, argument: .amount(500)),
            current: [:])
        #expect(rows.isEmpty)
    }

    /// 「参数而非状态」的格不该出现在环境字段里（它没有当前值）。
    @Test("环境字段名单只收有当前值的用户可见设置")
    func ambientFieldsAreStateOnly() {
        #expect(ConfirmCardModel.ambientFields == [
            .budgetAmount, .monthPeriodDay, .homeCurrency, .appLanguage,
            .appLockEnabled, .graceSeconds,
        ])
        #expect(!ConfirmCardModel.ambientFields.contains(.newCategoryName))
        #expect(!ConfirmCardModel.ambientFields.contains(.merchant))
    }

    @Test("功能/概念卡/周期账对象恒等行默认显示，折叠区不重复；改名仍保留前后值",
          arguments: ["zh-Hans", "en", "de", "fr", "es", "pt"])
    func objectIdentityIsVisibleWithoutExpanding(_ lang: String) {
        let module = ConfigChange(field: .moduleKey, before: .module(.tallyCounter), after: .module(.tallyCounter))
        let concept = ConfigChange(field: .conceptCard, before: .conceptCard(.pocket), after: .conceptCard(.pocket))
        let merchant = ConfigChange(field: .merchant, before: .text("UITest Long Merchant"), after: .text("UITest Long Merchant"))
        let toggle = ConfigChange(field: .moduleShown, before: .flag(false), after: .flag(true))
        let cases: [(CapabilityKey, ConfigChange)] = [
            (.moduleEnable, module), (.moduleDisable, module),
            (.conceptCardEnable, concept), (.conceptCardDisable, concept),
            (.recurringAdd, merchant), (.recurringUpdate, merchant), (.recurringSetActive, merchant),
            (.recurringDelete, merchant), (.recurringConfirmDue, merchant),
            (.recurringSkipDue, merchant), (.recurringConfirmDueWithAmount, merchant),
        ]
        for (key, identity) in cases {
            let p = ConfigChangePlan(key: key, argument: .none, changes: [identity, toggle])
            #expect(ConfirmCardModel.identityRows(p) == [identity])
            #expect(ConfirmCardModel.changedRows(p) == [toggle])
            #expect(!ConfirmCardModel.unchangedRows(p, current: [:]).contains(identity))
            #expect(!identity.field.label(lang).isEmpty)
            #expect(!identity.after.text(lang).isEmpty)
        }
        let rename = ConfigChange(field: .merchant, before: .text("Old merchant"), after: .text("New merchant"))
        let p = plan([rename])
        #expect(ConfirmCardModel.identityRows(p).isEmpty)
        #expect(ConfirmCardModel.changedRows(p) == [rename])
    }

    @Test("回顾重置默认点名期次，变更与流水仍只有已读状态",
          arguments: ["zh-Hans", "en", "de", "fr", "es", "pt"])
    func reviewPeriodIdentityIsVisibleWithoutExpanding(_ lang: String) {
        let period = ConfigChange(field: .reviewPeriod, before: .text("2026-10"), after: .text("2026-10"))
        let seen = ConfigChange(field: .reviewSeen, before: .flag(true), after: .flag(false))
        let p = ConfigChangePlan(key: .reviewSeenReset, argument: .reviewPeriod("2026-10"),
                                 changes: [period, seen])
        #expect(ConfirmCardModel.identityRows(p) == [period])
        #expect(ConfirmCardModel.unchangedRows(p, current: [:]).isEmpty)
        #expect(ConfirmCardModel.changedRows(p) == [seen])
        let record = AssistantActionRecord(key: p.key.rawValue, changes: ConfirmCardModel.changedRows(p))
        #expect(record.changes == [seen])
        #expect(!period.field.label(lang).isEmpty)
        #expect(period.after.text(lang) == "2026-10")

        // 同名字段不扩展其他能力的身份范围；真实可重置期次仍由注册表闸门决定。
        let other = ConfigChangePlan(key: .budgetSet, argument: .none, changes: [period])
        #expect(ConfirmCardModel.identityRows(other).isEmpty)
        #expect(ConfirmCardModel.unchangedRows(other, current: [:]) == [period])
    }

}

// MARK: - ② delta schema ↔ 注册表 对拍

struct AssistantDeltaSchemaTests {

    /// ⚠️ `validPeriods` 是 `Set` —— 顺序不确定。anyOf 的排列会影响输出（P2 枚举偏置），
    /// 所以形状里那一份必须是**固定顺序**的数组。
    @Test("周期词表是固定顺序，不是 Set 的遍历顺序")
    func recurringPeriodOrderIsFixed() {
        #expect(AssistantDeltaExtractor.shape(for: .recurringPeriod)
                == .fixed([RecurringTemplate.periodMonthly,
                           RecurringTemplate.periodWeekly,
                           RecurringTemplate.periodYearly]))
    }

    @Test("零参数能力没有字段（也就不该有一次模型调用）")
    func zeroParameterCapabilitiesHaveNoFields() {
        for key: CapabilityKey in [.budgetClear, .appLockEnable, .appLockDisable, .featureGuide,
                                   // ⭐ 波 1（2026-09-01）：六条零参数。
                                   //   ⚠️ `settingsRead` **不在**这份名单里 —— 它有一格
                                   //   话题（封闭 anyOf），只是**先走代码侧先验**、
                                   //   先验落空才发那一次模型调用。
                                   .capabilityIndex, .assistantLogRead,
                                   .reviewRemarkEnable, .reviewRemarkDisable,
                                   .shortcutLinkReset, .diagnosticsClear] {
            #expect(AssistantDeltaSchema.fieldPlans(for: key.rawValue).isEmpty)
            #expect(CapabilityRegistry.capability(key).valueDomain.isEmpty)
        }
    }

    @Test("每条能力都有给模型的一句任务说明")
    func everyCapabilityHasTaskDescription() {
        for key in CapabilityKey.allCases {
            let task = AssistantDeltaSchema.taskDescription(for: key.rawValue)
            #expect(!task.isEmpty)
            #expect(task != "change a setting", "\(key.rawValue) 掉进了兜底文案")
        }
    }

    @Test("值域形状映射：自由 String 只给金额/日期/新名字这三类")
    func freeShapesAreOnlyTheFunnelFields() {
        #expect(AssistantDeltaExtractor.shape(for: .decimal(min: 0, max: 1)) == .free)
        #expect(AssistantDeltaExtractor.shape(for: .date) == .free)
        #expect(AssistantDeltaExtractor.shape(for: .freeText(maxLength: 40)) == .free)
        #expect(AssistantDeltaExtractor.shape(for: .currencyCode) == .runtime(.currency))
        #expect(AssistantDeltaExtractor.shape(for: .entity(.existingCategory)) == .runtime(.category))
        #expect(AssistantDeltaExtractor.shape(for: .entity(.existingRule)) == .runtime(.rule))
        #expect(AssistantDeltaExtractor.shape(for: .entity(.existingTemplate)) == .runtime(.template))
        // ⭐ W2：到期那一档是**另一份**运行时词表（⛔ 不是 `.template`）。
        #expect(AssistantDeltaExtractor.shape(for: .entity(.dueTemplate)) == .runtime(.dueTemplate))
        #expect(AssistantDeltaExtractor.shape(for: .exportFormat)
                == .fixed(LedgerExportFormat.allCases.map(\.rawValue)))
        #expect(AssistantDeltaExtractor.shape(for: .languageCode) == .fixed(AppLanguage.all))
        #expect(AssistantDeltaExtractor.shape(for: .flag) == .fixed(["true", "false"]))
        #expect(AssistantDeltaExtractor.shape(for: .integers([1, 2, 3])) == .fixed(["1", "2", "3"]))
    }

    @Test("模型输出 → CapabilityInput：认不出的字段名直接丢")
    func inputMappingDropsUnknownFields() {
        let input = AssistantDeltaExtractor.input(from: ["budgetAmount": "2000",
                                                          "notAField": "x"])
        #expect(input[.budgetAmount] == "2000")
        #expect(input.filledFields == [.budgetAmount])
    }

    /// prompt 里那句 `Today is …` 必须落在**本地**日上 ——
    /// `CapabilityGuard.date` 认的就是本地日历那一天（差一天 = 周期账锚日差一天，
    /// 那正是 V3 花一整轮修的坑）。
    @Test("日期锚点串按本地日历取，格式 yyyy-MM-dd")
    func dateStampUsesLocalCalendar() {
        let date = Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: 1))!
        #expect(AssistantDeltaExtractor.dateStamp(date) == "2026-09-01")
    }
}
