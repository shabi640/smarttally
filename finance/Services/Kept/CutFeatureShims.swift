//
//  CutFeatureShims.swift
//  finance
//
//  ⚠️ 这是 shim（P0-A，2026-11-09）。下面四个 1.0 服务文件随被砍的功能删除了，
//  保留下来的服务只剩几处读口还在引用它们，这里给出固定的 v7 语义：
//
//    · `AppLockGrace`（原 `Services/AppLock.swift`，App 锁已砍）——
//      `current` 恒 0（没有锁就没有宽限期）；`settingsValueText` 原样（能力 shim 渲染秒数用）。
//    · `ReviewRemark`（原 `Services/ReviewRemark.swift`，周回顾的 AI 评语已砍）—— `isEnabled` 恒 false。
//    · `LedgerBackupLocation`（原 `Services/LedgerBackupLocation.swift`，自动备份的 iCloud 镜像）——
//      `prepare` 什么都不做，`mirror` 恒 `.noContainer`。1.0 主 App 本来就没有 iCloud 容器
//      entitlement，那条镜像在 1.0 里也恒是 `.noContainer`（碑在 `LedgerAutoBackup.write`），
//      所以本地那份自动备份（Documents/SmartTally-LatestBackup.json）的行为一字不变。
//    · `LedgerBackupSettings`（原 `Services/LedgerBackupSettings.swift`，备份里捎带的 1.0 偏好）——
//      字段与解码原样保留（老备份读得回来）；`capture` 只抓 v7 还在的四项（预算、存钱目标、
//      主币种、月起始日），模块开关与计次名单写空；`restore` 只写回那四项
//      （语言 v7 跟系统、不再写；模块 / 计次已砍）。⚠️ v7 的备份格式由 E6 的 ExportEngine 重做
//      （「不兼容 1.0 的备份」），这份只为让 `LedgerExport` / `LedgerImportFlow` 编译并保持原行为。
//  原文件：`git show 9c66e34b:finance/Services/<文件名>.swift`。
//

import Foundation

enum AppLockGrace {
    /// 见文件头：恒 0。
    static func current(_ defaults: UserDefaults = .standard) -> Int { 0 }

    /// 原样搬自 1.0。
    static func settingsValueText(_ seconds: Int, lang: String) -> String {
        switch seconds {
        case 0:   return L("立即", "Immediately", lang)
        case 300: return L("5 分钟后", "After 5 minutes", lang)
        default:  return L("1 分钟后", "After 1 minute", lang)
        }
    }
}

enum ReviewRemark {
    /// 见文件头：恒 false。
    static func isEnabled(_ defaults: UserDefaults = .standard) -> Bool { false }
}

enum LedgerBackupLocation {
    /// 原样搬自 1.0 的三档（shim 只会给 `.noContainer`）。
    enum MirrorOutcome: Equatable, Sendable {
        case wrote
        case notSignedIn
        case noContainer
    }

    /// 见文件头：什么都不做。
    static func prepare() {}

    /// 1.0 的测试钩子（装了假容器才镜像）。shim 恒 nil。
    static var testContainer: URL? { nil }

    /// 见文件头：恒 `.noContainer`。
    @discardableResult
    static func mirror(_ data: Data, fileName: String) -> MirrorOutcome { .noContainer }
}

/// Portable, non-security preferences（字段与 1.0 相同，见文件头）。
struct LedgerBackupSettings: Codable, Equatable {
    struct Module: Codable, Equatable {
        var key: String
        var enabled: Bool
        var seeded: Bool
        var seededCategoryNames: [String]
    }

    var version: Int = 1
    var monthlyBudget: Double
    var savingsGoal: Double
    var homeCurrency: String
    var appLanguage: String
    var monthStartDay: Int
    var modules: [Module]
    /// nil = automatic seed categories; [] = the user explicitly selected none.
    var tallyCategories: [String]? = nil

    /// 原样搬自 1.0（语言名单现在只有 zh-Hans / en：1.0 备份里存的 fr/de/es/pt 会被判无效，
    /// 整块偏好不恢复 —— 账照样恢复，见 `LedgerSnapshot.init(from:)`）。
    var isValid: Bool {
        version == 1 && monthlyBudget.isFinite && monthlyBudget >= 0 && monthlyBudget < 1e12
            && savingsGoal.isFinite && savingsGoal >= 0 && savingsGoal < 1e12
            && DraftAudit.isKnownCurrencyCode(homeCurrency)
            && AppLanguage.all.contains(appLanguage) && (1...28).contains(monthStartDay)
            && modules.count <= 256 && Set(modules.map(\.key)).count == modules.count
            && modules.allSatisfy {
                $0.key.count <= 128 && $0.seededCategoryNames.count <= 512
                    && $0.seededCategoryNames.allSatisfy { !$0.isEmpty && $0.count <= 256 }
            }
            && (tallyCategories?.count ?? 0) <= 512
            && (tallyCategories?.allSatisfy { !$0.isEmpty && $0.count <= 256 } ?? true)
    }

    /// 见文件头：只抓 v7 还在的四项，模块 / 计次写空。
    static func capture(_ defaults: UserDefaults = .standard) -> Self {
        Self(monthlyBudget: BudgetStore.monthlyAmount(defaults) ?? 0,
             savingsGoal: SavingsGoalStore.amount(defaults) ?? 0,
             homeCurrency: HomeCurrency.current(defaults),
             appLanguage: AppLanguage.current,
             monthStartDay: MonthPeriod.current(defaults),
             modules: [], tallyCategories: nil)
    }

    /// 见文件头：只写回四项。Called only after a successful ledger merge and the user's explicit opt-in.
    func restore(_ defaults: UserDefaults = .standard) {
        guard isValid else { return }
        BudgetStore.set(monthlyBudget, defaults)
        SavingsGoalStore.set(savingsGoal, defaults)
        HomeCurrency.set(homeCurrency, defaults)
        MonthPeriod.set(monthStartDay, defaults)
    }
}
