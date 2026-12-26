//
//  AssistantActionLogTests.swift
//  financeTests
//
//  钉住「AI 替我改过什么」这份流水的**编解码与撤销语义**
//  （`Services/Customization/AssistantActionLog.swift`）。
//
//  这里的每一条都对应一次会静默出事的形状：
//   ① **撤销参数必须在 apply 之前算**：设置那一族的旧值是现读 UserDefaults 的，
//      落库之后再读就只剩新值 —— 那时候「撤销」会把新值再写一遍，看起来像没反应。
//   ② **语言那一行不能从 plan 反解**：plan 里存的是语言**自称**（「中文 (简体)」），
//      不是 `zh-Hans` 这个码；反解出来的串过不了 `CapabilityGuard.language`。
//   ③ **坏 JSON 不许让页面打不开**：解不出来当空，⛔ 不抛。
//   ④ 上限是**丢最老的**，不是丢最新的。
//
//  ⚠️ UserDefaults 一律注入（`UserDefaults(suiteName:)` + 收尾清理）——
//     ⛔ 测试永远不碰 `.standard`（本仓三处碑文）。
//  ⚠️ 零 `import FoundationModels`。
//

import Testing
import Foundation
@testable import finance

// MARK: - 脚手架

private func makeDefaults(_ label: String = #function) -> UserDefaults {
    let suite = "AssistantActionLogTests.\(label).\(UUID().uuidString)"
    UserDefaults.standard.removePersistentDomain(forName: suite)
    return UserDefaults(suiteName: suite)!
}

private func settingsContext(_ defaults: UserDefaults) -> CapabilityContext {
    CapabilityContext(manager: nil,
                      defaults: defaults,
                      environment: CapabilityEnvironment(isDatabaseDegraded: false))
}

private func record(_ key: CapabilityKey,
                    _ field: CapabilityField = .budgetAmount,
                    _ date: Date = Date()) -> AssistantActionRecord {
    AssistantActionRecord(date: date,
                          key: key.rawValue,
                          changes: [ConfigChange(field: field, before: .unset, after: .text("x"))],
                          undo: nil)
}

// MARK: - ① 存取

struct AssistantActionLogStoreTests {

    @Test("追加 → 读出来是同一条，最新的排最前")
    func appendAndRead() {
        let defaults = makeDefaults()
        let first = record(.budgetSet)
        let second = record(.monthPeriodSet, .monthPeriodDay)
        AssistantActionLog.append(first, defaults)
        AssistantActionLog.append(second, defaults)

        let read = AssistantActionLog.records(defaults)
        #expect(read.count == 2)
        #expect(read.first?.id == second.id)
        #expect(read.last?.id == first.id)
        #expect(read.first?.key == CapabilityKey.monthPeriodSet.rawValue)
    }

    @Test("编解码往返：字段与 before/after 逐格不变")
    func codableRoundTrip() {
        let defaults = makeDefaults()
        let original = AssistantActionRecord(
            key: CapabilityKey.budgetSet.rawValue,
            changes: [ConfigChange(field: .budgetAmount,
                                   before: .money(400, code: "GBP"),
                                   after: .money(500, code: "GBP"))],
            undo: AssistantActionRecord.UndoSpec(key: CapabilityKey.budgetSet.rawValue,
                                                 fields: ["budgetAmount": "400.00"]))
        AssistantActionLog.append(original, defaults)

        let read = AssistantActionLog.records(defaults).first
        #expect(read?.id == original.id)
        #expect(read?.changes == original.changes)
        #expect(read?.undo == original.undo)
        // ⭐ 存的是**原始值**不是渲染好的串 —— 于是读出来还能按当时的语言重新渲染。
        #expect(read?.changes.first?.after == .money(500, code: "GBP"))
    }

    @Test("上限：超出时丢**最老**的那一条")
    func capacityDropsOldest() {
        let defaults = makeDefaults()
        var ids: [UUID] = []
        for _ in 0..<(AssistantActionLog.capacity + 3) {
            let entry = record(.budgetSet)
            ids.append(entry.id)
            AssistantActionLog.append(entry, defaults)
        }
        let read = AssistantActionLog.records(defaults)
        #expect(read.count == AssistantActionLog.capacity)
        #expect(read.first?.id == ids.last)
        #expect(!read.contains { $0.id == ids.first })
    }

    @Test("删一条 / 清空")
    func removeAndClear() {
        let defaults = makeDefaults()
        let keep = record(.budgetSet)
        let drop = record(.appLanguageSet, .appLanguage)
        AssistantActionLog.append(keep, defaults)
        AssistantActionLog.append(drop, defaults)

        AssistantActionLog.remove(id: drop.id, defaults)
        #expect(AssistantActionLog.records(defaults).map(\.id) == [keep.id])

        AssistantActionLog.clear(defaults)
        #expect(AssistantActionLog.records(defaults).isEmpty)
    }

    /// ⭐ 坏 JSON 当空。一份坏掉的流水不该让设置页打不开。
    @Test("坏 JSON 读成空，不抛")
    func corruptStorageReadsAsEmpty() {
        let defaults = makeDefaults()
        defaults.set("{ this is not json", forKey: AssistantActionLog.storageKey)
        #expect(AssistantActionLog.records(defaults).isEmpty)
    }

    @Test("没写过 = 空")
    func emptyByDefault() {
        #expect(AssistantActionLog.records(makeDefaults()).isEmpty)
    }

    /// 旧版本写下的日志里可能有这一版已经改名的 case ——
    /// 该做的是**这一条不给撤销按钮**，⛔ 不是整份 JSON 解码失败。
    @Test("认不出的能力键：整份日志照常读出，那一条的 capability 是 nil、标题印 rawValue")
    func unknownCapabilityKeySurvives() {
        let defaults = makeDefaults()
        let alien = AssistantActionRecord(key: "somethingFromAnotherVersion",
                                          changes: [],
                                          undo: nil)
        AssistantActionLog.append(alien, defaults)
        AssistantActionLog.append(record(.budgetSet), defaults)

        let read = AssistantActionLog.records(defaults)
        #expect(read.count == 2)
        let alienRead = read.first { $0.key == "somethingFromAnotherVersion" }
        #expect(alienRead?.capability == nil)
        #expect(alienRead?.title("zh-Hans") == "somethingFromAnotherVersion")
    }

    @Test("UndoSpec.input：字段名折回 CapabilityField，认不出的直接丢")
    func undoSpecInputMapsFields() {
        let spec = AssistantActionRecord.UndoSpec(
            key: CapabilityKey.budgetSet.rawValue,
            fields: ["budgetAmount": "400.00", "notAField": "x"])
        let input = spec.input
        #expect(input[.budgetAmount] == "400.00")
        #expect(input.filledFields == [.budgetAmount])
        #expect(spec.capability == .budgetSet)
    }

    @Test("金额回填串固定两位小数，且能被 AmountFieldText.parse 读回来")
    func amountTokenRoundTrips() {
        #expect(AssistantActionLog.amountToken(400) == "400.00")
        #expect(AmountFieldText.parse(AssistantActionLog.amountToken(1234.5)) == 1234.5)
    }
}

// MARK: - ② 撤销参数

struct AssistantActionLogUndoTests {

    /// ⭐ 设置族的旧值现读 defaults —— 这条同时钉住「必须在 apply 之前调」。
    @Test("预算：旧值存在 → 反向是把它写回去")
    func budgetUndoRestoresOldAmount() throws {
        let defaults = makeDefaults()
        BudgetStore.set(400, defaults)
        let context = settingsContext(defaults)

        var input = CapabilityInput()
        input[.budgetAmount] = "500"
        let plan = try CapabilityRegistry.capability(.budgetSet).preview(input, context)
        let undo = try #require(AssistantActionLog.undoSpec(for: plan, context: context))

        #expect(undo.capability == .budgetSet)
        #expect(undo.fields[CapabilityField.budgetAmount.rawValue] == "400.00")
    }

    /// 旧值是「关着」时，反向不是 `budgetSet(0)`（那条能力拒绝 ≤0），是**另一条能力**。
    @Test("预算：旧值是关着 → 反向是「关闭预算」这条能力")
    func budgetUndoFallsBackToClear() throws {
        let defaults = makeDefaults()
        let context = settingsContext(defaults)

        var input = CapabilityInput()
        input[.budgetAmount] = "500"
        let plan = try CapabilityRegistry.capability(.budgetSet).preview(input, context)
        let undo = try #require(AssistantActionLog.undoSpec(for: plan, context: context))

        #expect(undo.capability == .budgetClear)
        #expect(undo.fields.isEmpty)
    }

    @Test("关闭预算：旧值存在 → 反向把它写回去；本来就关着 → 不给撤销")
    func budgetClearUndo() throws {
        let defaults = makeDefaults()
        BudgetStore.set(250, defaults)
        let context = settingsContext(defaults)
        let plan = try CapabilityRegistry.capability(.budgetClear).preview(CapabilityInput(), context)
        let undo = try #require(AssistantActionLog.undoSpec(for: plan, context: context))
        #expect(undo.capability == .budgetSet)
        #expect(undo.fields[CapabilityField.budgetAmount.rawValue] == "250.00")

        let empty = makeDefaults("clearEmpty")
        let emptyContext = settingsContext(empty)
        let emptyPlan = try CapabilityRegistry.capability(.budgetClear)
            .preview(CapabilityInput(), emptyContext)
        #expect(AssistantActionLog.undoSpec(for: emptyPlan, context: emptyContext) == nil)
    }

    @Test("主币种：反向写回旧码，且过得了闸门")
    func currencyUndo() throws {
        let defaults = makeDefaults()
        _ = HomeCurrency.set("GBP", defaults)
        let context = settingsContext(defaults)

        var input = CapabilityInput()
        input[.homeCurrency] = "EUR"
        let plan = try CapabilityRegistry.capability(.homeCurrencySet).preview(input, context)
        let undo = try #require(AssistantActionLog.undoSpec(for: plan, context: context))
        #expect(undo.fields[CapabilityField.homeCurrency.rawValue] == "GBP")
        #expect(throws: Never.self) {
            _ = try CapabilityRegistry.capability(.homeCurrencySet).preview(undo.input, context)
        }
    }

    /// 规则覆盖：旧分类在 plan 的 before 里 —— 反向是把它写回去，不是删掉这条规则。
    @Test("规则：覆盖旧规则 → 反向写回旧分类；新建 → 反向是删掉它")
    func ruleUndoBranches() {
        let defaults = makeDefaults()
        let context = settingsContext(defaults)

        let overwrite = ConfigChangePlan(
            key: .ruleUpsert,
            argument: .rule(merchant: "Pret", category: "日用"),
            changes: [ConfigChange(field: .merchant, before: .text("Pret"), after: .text("Pret")),
                      ConfigChange(field: .category, before: .text("餐饮"), after: .text("日用"))])
        let overwriteUndo = AssistantActionLog.undoSpec(for: overwrite, context: context)
        #expect(overwriteUndo?.capability == .ruleUpsert)
        #expect(overwriteUndo?.fields[CapabilityField.category.rawValue] == "餐饮")
        #expect(overwriteUndo?.fields[CapabilityField.merchant.rawValue] == "Pret")

        let fresh = ConfigChangePlan(
            key: .ruleUpsert,
            argument: .rule(merchant: "Lidl", category: "日用"),
            changes: [ConfigChange(field: .merchant, before: .text("Lidl"), after: .text("Lidl")),
                      ConfigChange(field: .category, before: .unset, after: .text("日用"))])
        let freshUndo = AssistantActionLog.undoSpec(for: fresh, context: context)
        #expect(freshUndo?.capability == .ruleDelete)
        #expect(freshUndo?.fields[CapabilityField.ruleKeyword.rawValue] == "Lidl")
    }

    @Test("删规则：反向是把它建回来（带旧分类）")
    func ruleDeleteUndo() {
        let context = settingsContext(makeDefaults())
        let plan = ConfigChangePlan(
            key: .ruleDelete,
            argument: .ruleKeyword("Pret"),
            changes: [ConfigChange(field: .ruleKeyword, before: .text("Pret"), after: .unset),
                      ConfigChange(field: .category, before: .text("餐饮"), after: .unset)])
        let undo = AssistantActionLog.undoSpec(for: plan, context: context)
        #expect(undo?.capability == .ruleUpsert)
        #expect(undo?.fields[CapabilityField.merchant.rawValue] == "Pret")
        #expect(undo?.fields[CapabilityField.category.rawValue] == "餐饮")
    }

    @Test("新建分类 / 新建周期账：反向是删掉它（走确认卡，所以安全）")
    func createUndoIsDelete() {
        let context = settingsContext(makeDefaults())
        let category = ConfigChangePlan(key: .categoryCreate, argument: .name("宠物"))
        #expect(AssistantActionLog.undoSpec(for: category, context: context)?.capability
                == .categoryDelete)

        let recurring = ConfigChangePlan(
            key: .recurringAdd,
            argument: .recurring(RecurringArgument(merchant: "Netflix",
                                                   amount: 10.99,
                                                   currency: "GBP",
                                                   categoryName: nil,
                                                   period: RecurringTemplate.periodMonthly,
                                                   nextDueDate: Date())))
        #expect(AssistantActionLog.undoSpec(for: recurring, context: context)?.capability
                == .recurringDelete)
    }

    @Test("暂停/恢复周期账：反向是翻回去")
    func setActiveUndoFlips() {
        let context = settingsContext(makeDefaults())
        let plan = ConfigChangePlan(key: .recurringSetActive,
                                    argument: .templateActive(merchant: "Netflix", isActive: false))
        let undo = AssistantActionLog.undoSpec(for: plan, context: context)
        #expect(undo?.capability == .recurringSetActive)
        #expect(undo?.fields[CapabilityField.isActive.rawValue] == "true")
    }

    /// ⭐ inventory：**每一条能力**要么给得出反向参数、要么在这里写下「为什么不给」。
    /// 加第 19 条能力时这里会红，红了只需回答一句：它撤得回去吗？
    @Test("不给撤销的那几条，逐条写下理由")
    func capabilitiesWithoutUndoAreAccountedFor() {
        let reasons: [CapabilityKey: String] = [
            .categoryRename: "改名/合并跨四张表原子改写，旧状态库里没有第二份，撤销只能靠猜",
            .categoryDelete: "同上：删掉的规则与分类归属重建不出来",
            .recurringUpdate: "六格全改，旧模板落库后已被覆盖；要撤只能整份快照，那是另一件事",
            .recurringDelete: "模板一删，金额/周期/锚日全 App 没有第二份",
            .appLockEnable: "交互式：开关要用户当场过系统本人验证，⛔ 不进任何批处理",
            .appLockDisable: "同上（disable 也是 @MainActor，要动 isLocked/遮罩）",
            .featureGuide: "零写入，没有可撤的东西",
            // ⭐ W2 两条 `.noUndo`（整段判据在 `CapabilityReversibility.noUndo` 上）。
            .recurringConfirmDue: "记的是一笔新账；撤销 = 删那一笔 + 把到期日拨回去，"
                + "而删一笔账不在这份目录里，且那一笔的身份是 PersistentIdentifier，进不了 UndoSpec",
            .exportLedger: "写的是一份新文件，账本一个字节没动；「撤销一次导出」不是一件事",
        ]
        let context = settingsContext(makeDefaults())
        for key in CapabilityKey.allCases {
            let plan = ConfigChangePlan(key: key, argument: .none)
            let undo = AssistantActionLog.undoSpec(for: plan, context: context)
            if reasons[key] != nil {
                #expect(undo == nil, "\(key.rawValue) 在豁免名单里却给出了反向参数")
            }
        }
        // 名单里的键必须都是真的能力（改了 case 名这里红）。
        for key in reasons.keys {
            #expect(CapabilityKey.allCases.contains(key))
        }
    }
}
