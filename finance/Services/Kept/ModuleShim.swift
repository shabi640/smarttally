//
//  ModuleShim.swift
//  finance
//
//  ⚠️ 这是 shim（P0-A，2026-11-09）。1.0 的「模块库 / 能力目录」被砍了：
//  `Customization/ModuleRegistry.swift`、`ConceptCardRegistry.swift`、`AssistantNavigation.swift`
//  已删除。保留下来的服务（一句话记账、掌柜问账、widget 快照写入、去向菜单、能力 shim）
//  还在问「某某模块开没开」，这里只留它们读的那几个名字。
//
//  语义（v7 没有模块开关）：
//    · `ModuleToggle.isOn` —— v7 里有的功能一律**开**（AA、金库 / 存钱、报销、欠条、人情往来、
//      固定支出年化）；v7 **砍掉**的两件一律**关**：`storedValue`（储值卡 / 课时卡 / 计次读数）与
//      `tallyCounter`（计次）。1.0 的默认是全关、由用户在模块库里开 —— v7 没有模块库，
//      不能再让这些核心功能停在「关」。⇒ 契约 §1.2「topUp 保留但 v7 不再产生」由这里的
//      `storedValue = 关` 兑现（`selectableKinds` 不给 topUp）。
//    · `ModuleRegistry.aiValueDomain` —— 空表：没有模块库，掌柜没有模块可开关。
//    · `ModuleRegistry.suppressesRuleLearning` —— 恒 false：1.0 只对「模块播种的分类」压住
//      商户规则学习，v7 是全新库、没有模块播种，1.0 在这种库上也恒为 false。
//    · `ModuleRegistry.seededCategoryNames` —— 恒空表（同一个理由：没有模块播种）。
//    · `ModuleKey` / `ConceptCardKey` / `NavigationFace` —— case 原样搬自 1.0（rawValue 是存储与
//      AI 词表的契约），只当类型用（`CapabilityArgument` / `ConfigValue` 的关联值）。
//  原文件：`git show 9c66e34b:finance/Services/Customization/ModuleRegistry.swift`（及同目录另两份）。
//

import Foundation

/// 1.0 模块的键（case 原样）。
enum ModuleKey: String, CaseIterable, Sendable, Hashable, Codable {
    case subscriptionOverview
    case aaSplit
    case savingsGoal
    case relationsLedger
    case tallyCounter
    case expenseClaims
    case iouLedger
    case storedValue
}

enum ModuleToggle {

    /// v7 砍掉的两件（见文件头）。
    static let cutInV7: Set<ModuleKey> = [.storedValue, .tallyCounter]

    /// 见文件头：v7 里有的一律开，砍掉的两件一律关。`defaults` 不再参与（保留签名给调用点）。
    static func isOn(_ key: ModuleKey, _ defaults: UserDefaults = .standard) -> Bool {
        !cutInV7.contains(key)
    }

    // ↓ 以下四个函数体原样搬自 1.0（只是读的 `isOn` 换成了上面那条）。

    static func moduleKey(forKind kind: LedgerQueryKind) -> ModuleKey? {
        switch kind {
        case .reimbursable:   return .expenseClaims
        case .loan:           return .iouLedger
        case .topUp:          return .storedValue
        case .savingsDeposit: return .savingsGoal
        case .plain:          return nil
        }
    }

    static func selectableKinds(_ defaults: UserDefaults = .standard) -> [LedgerQueryKind] {
        var kinds: [LedgerQueryKind] = [.plain]
        for kind in LedgerQueryKind.allCases {
            guard let key = moduleKey(forKind: kind), isOn(key, defaults) else { continue }
            kinds.append(kind)
        }
        return kinds
    }

    static func ledgerKindRowVisible(_ defaults: UserDefaults = .standard) -> Bool {
        selectableKinds(defaults).count > 1
    }

    static func sessionCountRowVisible(_ defaults: UserDefaults = .standard) -> Bool {
        isOn(.storedValue, defaults)
    }

    static func recurringKindRowVisible(_ defaults: UserDefaults = .standard) -> Bool {
        isOn(.storedValue, defaults) || isOn(.savingsGoal, defaults)
    }
}

enum ModuleRegistry {
    /// 见文件头：没有模块库 ⇒ 掌柜可开关的模块词表为空。
    static var aiValueDomain: [String] { [] }

    static func key(forRawValue raw: String) -> ModuleKey? { ModuleKey(rawValue: raw) }

    /// 见文件头：恒 false。
    static func suppressesRuleLearning(forCategory name: String,
                                       _ defaults: UserDefaults = .standard) -> Bool {
        false
    }

    /// 1.0：某个模块播种的分类此刻在库里叫什么。v7 没有模块播种 ⇒ 恒空表
    /// （`AASplitIOUBridge` 取「借还款」分类用它；空表 = 不指定分类，走 `save` 的既有规则链）。
    static func seededCategoryNames(_ key: ModuleKey, in manager: TransactionManager) -> [String] {
        []
    }
}

/// 1.0 概念卡的键（case 原样；概念卡随模块库删除）。
enum ConceptCardKey: String, CaseIterable, Sendable, Hashable, Codable {
    case pocket
    case dealings
    case counter
    case annualised
}

/// 1.0「带我去某一页」的目的地（case 与标题原样；那三页随 1.0 UI 删除）。
enum NavigationFace: String, CaseIterable, Sendable, Codable {
    case analysis
    case review
    case ledger

    func title(_ lang: String) -> String {
        switch self {
        case .analysis: return L("分析", "Analysis", lang)
        case .review:   return L("回顾", "Review", lang)
        case .ledger:   return L("账单", "Transactions", lang)
        }
    }

    var takesPeriod: Bool { true }
}
