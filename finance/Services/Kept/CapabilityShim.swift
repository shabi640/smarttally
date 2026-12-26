//
//  CapabilityShim.swift
//  finance
//
//  ⚠️ 这是 shim（P0-A，2026-11-09）。1.0 的 `Services/Customization/CapabilityRegistry.swift`
//  （「AI 能改这个 App 的哪些设置」的能力目录，四千多行）已删除 —— 它的实现绑着 1.0 的设置页、
//  App 锁、模块库、概念卡、回顾、打赏这些被砍掉的东西。但掌柜全家（`AssistantDeltaExtractor`、
//  `Customization/AssistantActionLog`、`ConfirmCardModel`、`SingleEntryEdit`…）还在引用它的
//  **类型词表**，所以这里留下：
//
//  ① 原文件 §1–§9 的类型**原样搬来**（`CapabilityKey` 全部 case、`SettingsReadTopic`、
//     `CapabilityField`、`CapabilityDomainKind`、`CapabilityEntity`、`CapabilityFieldDomain`、
//     回滚档 / 副作用 / 可用性、`CapabilityInput`、`CapabilityArgument`、`RecurringArgument`、
//     `ConfigValue`、`ConfigChange`、`CapabilityNote`、`ConfigChangePlan`、`CapabilityError`、
//     `CapabilityContext`、`Capability`），只删了整行注释。改动只有这几处：
//       · 渲染里调到已删页面 / 模块库 / 概念卡的地方（`RecurringTemplatesView.dueDateText`、
//         `ModuleRegistry.module(_:).title`、`ConceptCardRegistry`、`ReviewView.periodLabel`、
//         `ModuleSwitch`）换成就地写法或 rawValue；
//       · `CapabilityError` 加一档 `.notInV7`。
//  ② §10 闸门 `CapabilityGuard` 只留保留代码还在读的 `amountCeiling`。
//  ③ §11 注册表换成下面的 `CapabilityRegistry` 桩，语义是「**全部能力开启**」：
//       · `availability`：只看数据库降不降级（与 1.0 的 `needsDatabase` 同一条），其余一律可用；
//       · `preview`：**只回显**模型填好的原始字符串（每格一行 `ConfigChange(before: .unset,
//         after: .text / .categoryList)`，`argument` 恒 `.none`）—— 不做 1.0 的值域校验与前后对比；
//       · `apply`：一律抛 `CapabilityError.notInV7`（1.0 的写入实现都删了）；
//       · `title`：key 的 rawValue（1.0 的标题文案随实现一起删了）。
//     ⇒ 掌柜（E7）要接哪一条（例：`budgetSet` → v7 的「设电力」），由 KeeperEngine 自己落到 v7 引擎上。
//  原文件（含全部实现与碑文）：`git show 9c66e34b:finance/Services/Customization/CapabilityRegistry.swift`。
//

import Foundation
import SwiftData

enum CapabilityKey: String, CaseIterable, Sendable {
    case budgetSet
    case budgetClear
    case savingsGoalSet
    case savingsGoalClear
    case monthPeriodSet
    case homeCurrencySet
    case appLanguageSet
    case categoryCreate
    case categoryRename
    case categoryDelete
    case ruleUpsert
    case ruleUpsertWithHistory
    case ruleDelete
    case recurringAdd
    case recurringUpdate
    case recurringSetActive
    case recurringConfirmDue
    case recurringDelete
    case appLockEnable
    case appLockDisable
    case appLockGrace

    case moduleEnable
    case moduleDisable
    case rowDensitySet
    case amountBlurEnable
    case amountBlurDisable
    case approxSymbolEnable
    case approxSymbolDisable
    case widgetBarsSet
    case walletReceiptEnable
    case walletReceiptDisable

    case exportLedger

    case featureGuide

    case settingsRead
    case capabilityIndex
    case assistantLogRead

    case reviewRemarkEnable
    case reviewRemarkDisable

    case reviewSeenReset
    case shortcutLinkReset
    case diagnosticsClear

    case conceptCardEnable
    case conceptCardDisable

    case recurringSkipDue

    case recurringConfirmDueWithAmount

    case importLedger

    case exportTaxYear

    case assistantUndoLast

    case navigateTo

    case tallyCountedSet
    case tallyCountedAdd
    case tallyCountedRemove
}

enum SettingsReadTopic: String, CaseIterable, Sendable {
    case budget
    case savingsGoal
    case monthPeriod
    case homeCurrency
    case appLanguage
    case appLock
    case display
    case walletReceipt
    case reviewRemark

    static func prior(_ utterance: String) -> SettingsReadTopic? {
        AssistantThreadRules.topicPrior(utterance).flatMap(SettingsReadTopic.init(rawValue:))
    }
}

enum CapabilityField: String, CaseIterable, Sendable, Hashable, Codable {
    case budgetAmount
    case savingsGoalAmount
    case monthPeriodDay
    case homeCurrency
    case appLanguage
    case categoryName
    case newCategoryName
    case merchant
    case category
    case amount
    case currency
    case period
    case nextDueDate
    case isActive
    case ruleKeyword
    case appLockEnabled
    case graceSeconds
    case moduleKey
    case rowDensity
    case amountBlurred
    case approxSymbol
    case widgetBars
    case walletReceipt
    case moduleShown
    case exportFormat

    case settingTopic
    case reviewRemark
    case reviewPeriod
    case reviewSeen
    case shortcutLink
    case diagnosticsRun

    case conceptCard
    case entryKind
    case accountName
    case newMerchant
    case taxYear
    case taxEntries

    case navigationFace
    case navigationPeriod
    case countedCategories

    func label(_ lang: String) -> String {
        switch self {
        case .budgetAmount:     return L("月度预算", "Monthly budget", lang)
        case .savingsGoalAmount: return L("存钱目标", "Savings goal", lang)
        case .monthPeriodDay:   return L("月周期", "Month cycle", lang)
        case .homeCurrency:     return L("主要币种", "Main currency", lang)
        case .appLanguage:      return L("语言", "Language", lang)
        case .categoryName:     return L("分类", "Category", lang)
        case .newCategoryName:  return L("分类名", "Category", lang)
        case .merchant:         return L("商户", "Merchant", lang)
        case .category:         return L("分类", "Category", lang)
        case .amount:           return L("金额", "Amount", lang)
        case .currency:         return L("币种", "Currency", lang)
        case .period:           return L("周期", "Repeat", lang)
        case .nextDueDate:      return L("下次到期日", "Next due", lang)
        case .isActive:         return L("暂停", "Paused", lang)
        case .ruleKeyword:      return L("商户", "Merchant", lang)
        case .appLockEnabled:   return L("App 锁", "App Lock", lang)
        case .graceSeconds:     return L("重新验证", "Require unlock", lang)
        case .rowDensity:       return L("账单行", "Bill rows", lang)
        case .amountBlurred:    return L("金额模糊", "Blur amounts", lang)
        case .approxSymbol:     return L("显示 ≈ 符号", "Show the ≈ sign", lang)
        case .widgetBars:       return L("小组件柱子", "Widget bars", lang)
        case .walletReceipt:    return L("刷卡记账回执", "Card-tap confirmation", lang)
        case .moduleKey:        return L("功能", "Feature", lang)
        case .moduleShown:      return L("显示状态", "Shown", lang)
        case .exportFormat:     return L("格式", "Format", lang)
        case .settingTopic:     return L("设置项", "Setting", lang)
        case .reviewRemark:     return L("回顾 AI 短评", "AI remark in reviews", lang)
        case .reviewPeriod:     return L("回顾", "Review", lang)
        case .reviewSeen:       return L("已读", "Seen", lang)
        case .shortcutLink:     return L("快捷指令链接", "Shortcut link", lang)
        case .diagnosticsRun:   return L("诊断信息", "Diagnostics", lang)
        case .conceptCard:      return L("功能库", "Feature library", lang)
        case .entryKind:        return L("去向", "Destination", lang)
        case .accountName:      return L("储值卡", "Stored-value card", lang)
        case .newMerchant:      return L("新名字", "New name", lang)
        case .taxYear:          return L("税务年份", "Tax year", lang)
        case .taxEntries:       return L("笔数", "Entries", lang)
        case .navigationFace:   return L("去哪儿", "Where to", lang)
        case .navigationPeriod: return L("哪一期", "Which period", lang)
        case .countedCategories: return L("要数的分类", "Categories to count", lang)
        }
    }
}

enum CapabilityDomainKind: Equatable, Sendable {
    case decimal(min: Double, max: Double)
    case integers([Int])
    case currencyCode
    case languageCode
    case recurringPeriod
    case moduleKey
    case rowDensity
    case widgetBars
    case exportFormat
    case settingTopic
    case entryKind
    case conceptCard
    case navigationFace
    case entity(CapabilityEntity)
    case entitySet(CapabilityEntity)
    case freeText(maxLength: Int)
    case flag
    case date
}

enum CapabilityEntity: String, Equatable, Sendable, CaseIterable {
    case existingCategory
    case existingRule
    case existingTemplate
    case dueTemplate
    case reviewPeriod
    case accountName
    case taxYear
    case dataMonth
}

struct CapabilityFieldDomain: Equatable, Sendable {
    let field: CapabilityField
    let kind: CapabilityDomainKind
    let isRequired: Bool

    init(_ field: CapabilityField, _ kind: CapabilityDomainKind, required: Bool = true) {
        self.field = field
        self.kind = kind
        self.isRequired = required
    }
}

enum CapabilityReversibility: String, Equatable, Sendable {
    case undoable
    case confirmTwice
    case interactive
    case noWrite
    case noUndo
}

enum CapabilitySideEffect: String, Equatable, Sendable {
    case refreshWidgetSnapshot
    case syncRecurringReminders
}

enum CapabilityUnavailableReason: String, Equatable, Sendable {
    case databaseUnavailable
}

enum CapabilityAvailability: Equatable, Sendable {
    case available
    case unavailable(CapabilityUnavailableReason)
}

struct CapabilityEnvironment: Equatable, Sendable {
    let isDatabaseDegraded: Bool
    init(isDatabaseDegraded: Bool) { self.isDatabaseDegraded = isDatabaseDegraded }
}

struct CapabilityInput: Equatable, Sendable {
    private var storage: [CapabilityField: String]
    private var lists: [CapabilityField: [String]]

    init(_ storage: [CapabilityField: String] = [:],
         lists: [CapabilityField: [String]] = [:]) {
        self.storage = storage
        self.lists = lists
    }

    subscript(field: CapabilityField) -> String? {
        get { storage[field] }
        set { storage[field] = newValue }
    }

    subscript(list field: CapabilityField) -> [String]? {
        get { lists[field] }
        set { lists[field] = newValue }
    }

    var filledFields: Set<CapabilityField> {
        Set(storage.filter { !$0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.keys)
            .union(lists.filter { !$0.value.isEmpty }.keys)
    }
}

enum CapabilityArgument: Equatable, Sendable {
    case none
    case amount(Double)
    case day(Int)
    case code(String)
    case name(String)
    case rename(from: String, to: String)
    case rule(merchant: String, category: String)
    case ruleKeyword(String)
    case recurring(RecurringArgument)
    case templateRef(merchant: String)
    case templateActive(merchant: String, isActive: Bool)
    case seconds(Int)
    case flag(Bool)
    case rowDensity(RowDensity)
    case widgetBars(WidgetBarGranularity)
    case module(ModuleKey, shown: Bool)
    case exportFormat(LedgerExportFormat)
    case ruleWithHistory(merchant: String, category: String)
    case settingTopic(SettingsReadTopic?)
    case reviewPeriod(String)
    case conceptCard(ConceptCardKey, shown: Bool)
    case templateAmount(merchant: String, amount: Double)
    case taxYear(Int)
    case navigation(face: NavigationFace, month: Date?)
    case categorySet([String])
}

struct RecurringArgument: Equatable, Sendable {
    let merchant: String
    let amount: Double
    let currency: String
    let categoryName: String?
    let period: String
    let nextDueDate: Date
    let entryKind: String?
    let accountName: String?
    let renameTo: String?

    init(merchant: String,
         amount: Double,
         currency: String,
         categoryName: String?,
         period: String,
         nextDueDate: Date,
         entryKind: String? = nil,
         accountName: String? = nil,
         renameTo: String? = nil) {
        self.merchant = merchant
        self.amount = amount
        self.currency = currency
        self.categoryName = categoryName
        self.period = period
        self.nextDueDate = nextDueDate
        self.entryKind = entryKind
        self.accountName = accountName
        self.renameTo = renameTo
    }

    var landingMerchant: String { renameTo ?? merchant }
}

enum ConfigValue: Equatable, Sendable, Codable {
    case unset
    case money(Double, code: String)
    case periodDay(Int)
    case code(String)
    case text(String)
    case seconds(Int)
    case flag(Bool)
    case date(Date)
    case rowDensity(RowDensity)
    case widgetBars(WidgetBarGranularity)
    case recurringPeriod(String)
    case module(ModuleKey)
    case exportFormat(LedgerExportFormat)
    case stepCount(Int)
    case conceptCard(ConceptCardKey)
    case entryKind(String?)
    case taxYear(Int)
    case entryCount(Int)
    case navigationFace(NavigationFace)
    case categoryList([String])
    case periodKey(String)

    func text(_ lang: String) -> String {
        switch self {
        case .unset:
            return L("未设置", "Off", lang)
        case .money(let amount, let code):
            return MoneyFormatter.string(amount, code: code)
        case .periodDay(let day):
            return MonthPeriod.settingsValueText(day, lang: lang)
        case .code(let code):
            return code
        case .text(let value):
            return value
        case .seconds(let seconds):
            return AppLockGrace.settingsValueText(seconds, lang: lang)
        case .flag(let on):
            return on ? L("开", "On", lang) : L("关", "Off", lang)
        case .date(let date):
            return date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(appLocale(lang)))
        case .recurringPeriod(let period):
            switch period {
            case RecurringTemplate.periodWeekly: return L("每周", "Weekly", lang)
            case RecurringTemplate.periodYearly: return L("每年", "Yearly", lang)
            default:                             return L("每月", "Monthly", lang)
            }
        case .rowDensity(let density):
            return density.settingsValueText(lang)
        case .widgetBars(let granularity):
            return granularity.settingsValueText(lang)
        case .module(let key):
            return key.rawValue
        case .exportFormat(let format):
            switch format {
            case .json: return L("完整备份（JSON）", "Full backup (JSON)", lang)
            case .csv:  return L("表格（CSV）", "Spreadsheet (CSV)", lang)
            }
        case .stepCount(let count):
            return L("\(count) 步", "\(Self.stepCountEN(count))", lang)
        case .conceptCard(let key):
            return key.rawValue
        case .entryKind(let raw):
            return DestinationLabel.phrase(kindRaw: raw, accountName: nil, lang: lang)
        case .taxYear(let year):
            return String(year)
        case .entryCount(let count):
            return L("\(count) 笔", AssistantActionRecord.entryCountEN(count), lang)
        case .navigationFace(let face):
            return face.title(lang)
        case .categoryList(let names):
            guard !names.isEmpty else { return ConfigValue.unset.text(lang) }
            return names.joined(separator: " · ")
        case .periodKey(let key):
            return key
        }
    }

    static func stepCountEN(_ count: Int) -> String {
        count == 1 ? "1 step" : "\(count) steps"
    }
}

struct ConfigChange: Equatable, Sendable, Codable {
    let field: CapabilityField
    let before: ConfigValue
    let after: ConfigValue

    var isNoOp: Bool { before == after }
}

enum CapabilityNote: Equatable, Sendable {
    case widgetSnapshotRefresh
    case recurringRemindersResync
    case monthPeriodFollowers
    case irreversible
    case ruleWillRewrite(keyword: String)
    case moduleScene(ModuleKey)
    case moduleDisableIsClean(ModuleKey)
    case savingsGoalNeedsBudget
    case savingsGoalCountsBudget

    case historyWillFollow(count: Int, merchants: [String])
    case exportIsTemporaryFile
    case recurringAdvancesTo(Date)

    case homeCurrencyIsGlobal

    case reviewWillReappear
    case shortcutLinkWasCustom

    case conceptCardScene(ConceptCardKey)
    case conceptCardWillOpen([ModuleKey])
    case conceptCardWillClose([ModuleKey])
    case conceptCardMixed(on: Int, total: Int)
    case conceptDisableItem(ModuleKey, footprint: Int)
    case conceptDisableTail(touchesSchema: Bool)

    case moduleDisableFootprint(ModuleKey, footprint: Int)

    case recurringSkipDropsOnePeriod

    case importKeepsLocal
    case importNeedsFilePick

    case taxExportIsDataRows

    case assistantUndoHandsBackTheCard

    func text(_ lang: String) -> String {
        switch self {
        case .assistantUndoHandsBackTheCard:
            return L("我把那一步的撤销卡放上来，你再确认一次。",
                     "I’ll bring up the undo card for that step — you confirm it.", lang)
        case .widgetSnapshotRefresh:
            return L("主屏小组件会立刻跟着更新。", "The home screen widget updates right away.", lang)
        case .recurringRemindersResync:
            return L("到期提醒会重新排一次。", "Due reminders get rescheduled.", lang)
        case .monthPeriodFollowers:
            return L("账单页、概览卡、周期账待付和小组件跟着走；日历、回顾、分析和到期提醒仍按自然月。",
                     "Transactions, the overview card, upcoming recurring and the widget follow it; calendar, reviews, analysis and due dates stay on calendar months.",
                     lang)
        case .irreversible:
            return L("这一步不能撤销。", "This can’t be undone.", lang)
        case .ruleWillRewrite(let keyword):
            return L("改的是已有规则「\(keyword)」，不会新建一条。",
                     "This edits the existing rule \u{201C}\(keyword)\u{201D} instead of adding one.",
                     lang)
        case .moduleScene(let key):
            return key.rawValue
        case .moduleDisableIsClean(let key):
            let shortWhere = key.rawValue
            return L("关闭后将隐藏\(shortWhere)，数据照常在原来的地方。",
                     "Turning it off hides \(shortWhere); the data stays where it is.",
                     lang)
        case .savingsGoalNeedsBudget:
            return L("账单页那一行算的是「预算还剩多少没花」，没设预算就不显示。",
                     "The line on Transactions counts what’s left of your budget — it stays hidden until a budget is set.",
                     lang)
        case .savingsGoalCountsBudget:
            return L("账单页那一行算的是「预算还剩多少没花」。",
                     "The line on Transactions counts what’s left of your budget.",
                     lang)
        case .historyWillFollow(let count, let merchants):
            let names = merchants.joined(separator: L("、", ", ", lang))
            return L("过去的 \(count) 笔也一起改：\(names)。",
                     "\(count) past entries change too: \(names).", lang)
        case .exportIsTemporaryFile:
            return L("会写出一份临时文件，分享或存到「文件」才留得住。",
                     "This writes a temporary file — share it or save it to Files to keep it.", lang)
        case .recurringAdvancesTo(let date):
            return L("下一期跳到 \(date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(appLocale(lang))))。",
                     "The next one moves to \(date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(appLocale(lang)))).", lang)
        case .homeCurrencyIsGlobal:
            return L("这会改全 App 的口径：预算、折算和小组件都跟着换。",
                     "This changes the whole app: your budget, converted amounts and the widget all follow.",
                     lang)
        case .reviewWillReappear:
            return L("那份回顾会重新标成没看过，账单页顶上的入口会再出现一次。",
                     "That review goes back to unread, and its entry reappears at the top of Transactions.",
                     lang)
        case .shortcutLinkWasCustom:
            return L("你自己粘过的那条链接会被换掉，这个 App 没有存第二份。",
                     "The link you pasted in yourself gets replaced — the app keeps no second copy.",
                     lang)
        case .conceptCardScene(let key):
            return key.rawValue
        case .conceptCardWillOpen(let keys):
            let names = keys.map(\.rawValue)
                .joined(separator: L("、", ", ", lang))
            return L("这一下会打开：\(names)。", "This turns on: \(names).", lang)
        case .conceptCardWillClose(let keys):
            let names = keys.map(\.rawValue)
                .joined(separator: L("、", ", ", lang))
            return L("关掉这一块 = 这几项一起关：\(names)。",
                     "Turning this off turns all of these off: \(names).", lang)
        case .conceptCardMixed(let on, let total):
            return "\(on)/\(total)"
        case .conceptDisableItem(let key, let footprint):
            return "\(key.rawValue) · \(footprint)"
        case .conceptDisableTail(let touchesSchema):
            return touchesSchema ? "schema" : ""
        case .moduleDisableFootprint(let key, let footprint):
            return "\(key.rawValue) · \(footprint)"
        case .recurringSkipDropsOnePeriod:
            return L("这一期不会记进账本，到期日直接跳到下一期。",
                     "This period is not logged at all — the due date just moves on to the next one.",
                     lang)
        case .importKeepsLocal:
            return L("已经在账本里的不会被盖掉，重复的会跳过。",
                     "Nothing already in your ledger gets overwritten — duplicates are skipped.",
                     lang)
        case .importNeedsFilePick:
            return L("按下去会打开「文件」，由你自己挑那份备份。",
                     "This opens Files so you can pick the backup yourself.", lang)
        case .taxExportIsDataRows:
            return L("导出的是那几笔账的数据行，一份表格。",
                     "What comes out is a spreadsheet of those entries.", lang)
        }
    }
}

struct ConfigChangePlan: Equatable, Sendable {
    let key: CapabilityKey
    let argument: CapabilityArgument
    let changes: [ConfigChange]
    let notes: [CapabilityNote]
    let renamePlan: TransactionManager.CategoryRenamePlan?
    let deletePlan: TransactionManager.CategoryDeletePlan?

    let exportedFileURL: URL?
    let historyRestore: BulkActionPayload?

    init(key: CapabilityKey,
         argument: CapabilityArgument,
         changes: [ConfigChange] = [],
         notes: [CapabilityNote] = [],
         renamePlan: TransactionManager.CategoryRenamePlan? = nil,
         deletePlan: TransactionManager.CategoryDeletePlan? = nil,
         exportedFileURL: URL? = nil,
         historyRestore: BulkActionPayload? = nil) {
        self.key = key
        self.argument = argument
        self.changes = changes
        self.notes = notes
        self.renamePlan = renamePlan
        self.deletePlan = deletePlan
        self.exportedFileURL = exportedFileURL
        self.historyRestore = historyRestore
    }

    func landed(exportedFileURL: URL? = nil,
                historyRestore: BulkActionPayload? = nil) -> ConfigChangePlan {
        ConfigChangePlan(key: key, argument: argument, changes: changes, notes: notes,
                         renamePlan: renamePlan, deletePlan: deletePlan,
                         exportedFileURL: exportedFileURL ?? self.exportedFileURL,
                         historyRestore: historyRestore ?? self.historyRestore)
    }

    var changesNothing: Bool {
        !changes.isEmpty && changes.allSatisfy(\.isNoOp)
            && renamePlan?.changesNothing != false && deletePlan == nil
    }
}

enum CapabilityError: Error, Equatable {
    case missingValue(CapabilityField)
    case outOfRange(CapabilityField)
    case unknownCurrency(String)
    case unknownLanguage(String)
    case unknownPeriod(String)
    case notFound(String)
    case invalidName(String)
    case unavailable(CapabilityUnavailableReason)
    case interactiveOnly
    case moduleUnavailable(String)
    case nothingDue
    case nothingToReset
    case nothingTaxTagged
    case reviewNotStarted(String)
    case incompleteDestination
    case destinationTakesNoCard
    case nothingToUndo
    case exportFailed
    /// v7 shim 新增：1.0 的能力实现已随 CapabilityRegistry 删除，`apply` 一律抛这一档。
    case notInV7

    func message(_ lang: String) -> String {
        switch self {
        case .missingValue(.navigationPeriod):
            return L("要看哪个月？请连年份一起再说一次，比如「2026年7月」，或者说「上个月」。",
                     "Which month? Say it again with the year in numbers, like 2026-07, or say “last month”.", lang)
        case .missingValue(let field):
            return L("还差一格：\(field.label(lang))。", "Missing \(field.label(lang)).", lang)
        case .outOfRange(let field):
            return L("\(field.label(lang))超出了允许的范围。",
                     "\(field.label(lang)) is outside the allowed range.", lang)
        case .unknownCurrency(let code):
            return L("不认识币种「\(code)」。", "Currency \u{201C}\(code)\u{201D} isn’t recognised.", lang)
        case .unknownLanguage(let code):
            return L("不支持语言「\(code)」。", "Language \u{201C}\(code)\u{201D} isn’t supported.", lang)
        case .unknownPeriod(let value):
            return L("不认识周期「\(value)」。", "Repeat \u{201C}\(value)\u{201D} isn’t recognised.", lang)
        case .notFound(let name):
            return L("找不到「\(name)」。", "Couldn’t find \u{201C}\(name)\u{201D}.", lang)
        case .invalidName(let name):
            return L("「\(name)」不能当名字用。", "\u{201C}\(name)\u{201D} can’t be used as a name.", lang)
        case .unavailable:
            return L("数据库这会儿用不了，改不了这一项。",
                     "The database is unavailable right now, so this can’t be changed.", lang)
        case .interactiveOnly:
            return L("这一步要你在 App 里当场验证一次。",
                     "This step needs you to verify in the app.", lang)
        case .moduleUnavailable(let raw):
            let name = raw
            return L("「\(name)」现在还开不了。",
                     "\u{201C}\(name)\u{201D} can’t be turned on yet.", lang)
        case .nothingDue:
            return L("这会儿没有到期待确认的周期账。",
                     "No recurring bills are due right now.", lang)
        case .nothingToReset:
            return L("这会儿没有可以重新弹一次的回顾。",
                     "There’s no review that can be brought back right now.", lang)
        case .nothingTaxTagged:
            return L("还没有哪一笔标成「报税时要用」，没有可以导出的年份。",
                     "No entry is marked as tax-relevant yet, so there’s no year to export.", lang)
        case .reviewNotStarted(let key):
            return L("「\(key)」还没到，那一期还没有回顾。",
                     "\u{201C}\(key)\u{201D} hasn’t started yet, so there’s no review for it.", lang)
        case .nothingToUndo:
            return L("我这会儿没有可以撤回的改动。",
                     "There’s nothing I can undo right now.", lang)
        case .incompleteDestination:
            return L("充进哪张卡没说清 —— 「充值」和卡名要一起说。",
                     "Which card to top up wasn’t clear — say the destination and the card together.",
                     lang)
        case .destinationTakesNoCard:
            return L("存进存钱罐不用挑卡 —— 把卡名去掉再说一次。",
                     "Money put in the savings jar doesn’t go on a card — say it again without the card name.",
                     lang)
        case .notInV7:
            return L("这件事掌柜现在还办不了。", "The Keeper can’t do that yet.", lang)
        case .exportFailed:
            return L("没能写出这个文件，请再试一次。",
                     "Couldn’t write the file — please try again.", lang)
        }
    }
}

struct CapabilityContext {
    let manager: TransactionManager?
    let defaults: UserDefaults
    let environment: CapabilityEnvironment

    init(manager: TransactionManager? = nil,
         defaults: UserDefaults = .standard,
         environment: CapabilityEnvironment? = nil) {
        self.manager = manager
        self.defaults = defaults
        self.environment = environment
            ?? CapabilityEnvironment(isDatabaseDegraded: SharedModelContainer.shared.isDegraded)
    }

    func requireManager() throws -> TransactionManager {
        guard let manager else { throw CapabilityError.unavailable(.databaseUnavailable) }
        return manager
    }
}

struct Capability {
    let key: CapabilityKey
    let title: (String) -> String
    let valueDomain: [CapabilityFieldDomain]
    let reversibility: CapabilityReversibility
    let sideEffects: [CapabilitySideEffect]
    let availability: (CapabilityEnvironment) -> CapabilityAvailability
    let preview: (CapabilityInput, CapabilityContext) throws -> ConfigChangePlan
    let apply: (ConfigChangePlan, CapabilityContext) throws -> ConfigChangePlan

    var counterpart: CapabilityKey? = nil
}


// MARK: - 10. 校验闸门（shim：只留保留代码在读的那一条）

enum CapabilityGuard {
    /// 金额上界。与 `TransactionManager.save` / `updateTransaction` 的 `abs(amount) < 1e12` 同一条线。
    static let amountCeiling: Double = 1e12
}

// MARK: - 11. 注册表（shim：全部能力开启，preview 只回显，apply 抛 notInV7）

enum CapabilityRegistry {

    static func capability(_ key: CapabilityKey) -> Capability {
        Capability(
            key: key,
            title: { _ in key.rawValue },
            valueDomain: [],
            reversibility: .noWrite,
            sideEffects: [],
            availability: { env in
                env.isDatabaseDegraded ? .unavailable(.databaseUnavailable) : .available
            },
            preview: { input, _ in echoPlan(key, input) },
            apply: { _, _ in throw CapabilityError.notInV7 })
    }

    static func availability(_ key: CapabilityKey,
                             _ environment: CapabilityEnvironment) -> CapabilityAvailability {
        capability(key).availability(environment)
    }

    /// 回显：模型填了哪几格，就原样列成哪几行（字段按 rawValue 排序，结果稳定）。
    static func echoPlan(_ key: CapabilityKey, _ input: CapabilityInput) -> ConfigChangePlan {
        let fields = input.filledFields.sorted { $0.rawValue < $1.rawValue }
        let changes: [ConfigChange] = fields.map { field in
            if let list = input[list: field], !list.isEmpty {
                return ConfigChange(field: field, before: .unset, after: .categoryList(list))
            }
            return ConfigChange(field: field, before: .unset, after: .text(input[field] ?? ""))
        }
        return ConfigChangePlan(key: key, argument: .none, changes: changes)
    }

    /// 运行时词表（纯读，原样搬自 1.0；回顾期与「有账的月份」两档的数据源随回顾 / 导航删了，给空表）。
    static func entityOptions(_ entity: CapabilityEntity,
                              in manager: TransactionManager,
                              defaults: UserDefaults = .standard) -> [String] {
        switch entity {
        case .existingCategory: return manager.getAllCategoryNames()
        case .existingRule:     return manager.allRules().map(\.merchantKeyword)
        case .existingTemplate: return manager.allTemplates().map(\.merchant)
        case .dueTemplate:      return manager.dueTemplates().map(\.merchant)
        case .reviewPeriod:     return []
        case .accountName:      return LedgerKindFootprint.accountNames(in: manager)
        case .taxYear:          return taxYears(in: manager).map(String.init)
        case .dataMonth:        return []
        }
    }

    /// 真有税务标记的那几年（原样搬自 1.0）。
    static func taxYears(in manager: TransactionManager) -> [Int] {
        let descriptor = FetchDescriptor<Transaction>(predicate: #Predicate { $0.taxTag != nil })
        let rows = (try? manager.context.fetch(descriptor)) ?? []
        return TaxTagged.years(rows)
    }

    /// widget 柱子粒度存 App Group（原样搬自 1.0：注入了测试用 defaults 就用注入的）。
    static func widgetBarsDefaults(_ context: CapabilityContext) -> UserDefaults {
        context.defaults === UserDefaults.standard ? WidgetBarGranularity.suite : context.defaults
    }

    /// ≈ 记号开关存 App Group（同上）。
    static func approxDefaults(_ context: CapabilityContext) -> UserDefaults {
        context.defaults === UserDefaults.standard ? ApproxSymbol.suite : context.defaults
    }
}
