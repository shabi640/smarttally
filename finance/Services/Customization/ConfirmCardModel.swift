//
//  ConfirmCardModel.swift
//  finance
//
//  确认卡上那两块行的构造 —— **纯函数**，零 SwiftUI、零模型。
//
//  ⭐ 为什么「保持不变的」必须和「要改的」同屏：
//  全 Optional 的 delta 是会漏抽的（R-A P4 实测：一句多字段的场景里模型会只填一半）。
//  漏抽在这个 App 里有两种收场：
//    ① 必填格漏了 → `CapabilityGuard` 当场拒绝，用户看到「还差一格：分类」；
//    ② **可选格漏了 → 沿用旧值**（`recurringDraft` 的 `fallback` 那一段）——
//       这一种不会报错、不会拦，它会安安静静地把「你以为改了的东西」留在原地。
//  所以第二种必须**被看见**：把没动的那几行摆在旁边，漏抽就从「静默」变成
//  「用户读到『周期：每月（没动）』，多点一下就能补」。⛔ 别把这一段折叠成一句
//  「其余不变」—— 那句话读起来像保证，而它恰恰是漏抽的藏身处。
//
//  ⚠️ 这个文件**不判断**任何值域，也不读库。它只做「哪几行进哪一块」。
//

import Foundation

enum ConfirmCardModel {

    /// 「这些设置这次一个都不碰」里可以点名的那几项。**顺序即呈现顺序**。
    ///
    /// ⚠️ 只收**有当前值可以印出来的用户可见设置**：`newCategoryName` 这类
    /// 「参数而非状态」的格⛔ 不在这里（它没有「当前值」，印出来只会是一行「未设置」）。
    static let ambientFields: [CapabilityField] = [
        .budgetAmount, .monthPeriodDay, .homeCurrency, .appLanguage,
        .appLockEnabled, .graceSeconds,
    ]

    /// 「要改的」：真的会变的那几行。
    static func changedRows(_ plan: ConfigChangePlan) -> [ConfigChange] {
        plan.changes.filter { !$0.isNoOp }
    }

    /// 卡片默认可见的对象身份；它不是一项变更，也不能折进「没有动的设置」。
    /// 只移动恒等行：对象本身真的改名时仍由 changedRows 显示前后值。
    static func identityRows(_ plan: ConfigChangePlan) -> [ConfigChange] {
        plan.changes.filter { $0.isNoOp && isIdentityField($0.field, for: plan.key) }
    }

    private static func isIdentityField(_ field: CapabilityField, for key: CapabilityKey) -> Bool {
        switch key {
        case .moduleEnable, .moduleDisable:
            return field == .moduleKey
        case .conceptCardEnable, .conceptCardDisable:
            return field == .conceptCard
        case .reviewSeenReset:
            return field == .reviewPeriod
        case .recurringAdd, .recurringUpdate, .recurringSetActive, .recurringDelete,
             .recurringConfirmDue, .recurringSkipDue, .recurringConfirmDueWithAmount:
            return field == .merchant
        default:
            return false
        }
    }

    /// 「保持不变的」：
    ///   ① plan 自己带的 no-op 行（周期账那种「五格里只改了一格」的其余四格 ——
    ///      **漏抽就藏在这里**）；
    ///   ② 这次根本没被碰到的其它设置（`ambientFields` 减去 plan 提到过的字段），
    ///      值取 `current`。⚠️ `current` 里没有的字段直接跳过，⛔ 不补「未设置」占位。
    ///
    /// - Parameter current: 字段 → 当前值。由调用方从 `CapabilityContext` 现读
    ///   （⛔ 别在这里读 UserDefaults：那会让这个函数测不了）。
    static func unchangedRows(_ plan: ConfigChangePlan,
                              current: [CapabilityField: ConfigValue]) -> [ConfigChange] {
        let touched = Set(plan.changes.map(\.field))
        var rows = plan.changes.filter { $0.isNoOp && !isIdentityField($0.field, for: plan.key) }
        for field in ambientFields where !touched.contains(field) {
            guard let value = current[field] else { continue }
            rows.append(ConfigChange(field: field, before: value, after: value))
        }
        return rows
    }

    /// 一张卡上要不要问第二次。判据只有 `reversibility`，⛔ 别在调用点另写一套。
    static func needsSecondConfirmation(_ key: CapabilityKey) -> Bool {
        CapabilityRegistry.capability(key).reversibility == .confirmTwice
    }

    /// 这条能力能不能走「一键应用」。App 锁那两条**不能**（要用户当场过系统本人验证）。
    static func isInteractiveOnly(_ key: CapabilityKey) -> Bool {
        CapabilityRegistry.capability(key).reversibility == .interactive
    }
}
