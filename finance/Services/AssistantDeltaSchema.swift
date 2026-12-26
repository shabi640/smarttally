//
//  AssistantDeltaSchema.swift
//  finance
//
//  **第二跳的 schema、prompt 与解码** —— 也就是「模型到底看见什么、被允许答什么」。
//
//  ⚠️ 为什么它和 `AssistantDeltaExtractor` 分成两个文件（这是本轮的一个裁定，写下来）：
//  `scripts/ailab` 的评测台要在 Mac 上**直接编译生产源码**（run.sh 把这两个文件之一
//  喂给 swiftc，⛔ 不 cp、不复刻）。而 `AssistantDeltaExtractor` 要读 `CapabilityRegistry`
//  → `TransactionManager` → SwiftData 整棵树，Mac 上编不动。
//  于是本文件收的是**与 App 无关的那一半**（Foundation + FoundationModels，零 App 依赖）：
//    · 每条能力的 delta 字段清单与**逐字的英文描述**；
//    · schema 构造（anyOf 从哪来）；
//    · prompt 逐字；
//    · 解码（属性 → String，⛔ 不 parse —— parse 是代码侧闸门的活）。
//  `AssistantDeltaExtractor` 只剩「把注册表的 valueDomain 折成这里的 `DeltaFieldPlan`
//  + 跑 session + 过 `CapabilityGuard`」这一层适配。
//
//  ⭐ **两边不许分家的那道读者**：`AssistantDeltaSchemaTests` 逐条能力断言
//  「本文件的字段清单 == `CapabilityRegistry.capability(k).valueDomain` 的字段与形状」。
//  这张表是**复刻风险的唯一来源**，所以它必须有一个会红的读者 —— 少一条、多一条、
//  顺序错一位都红。
//
//  ⛔ 全域没有「不知道 / none / 跳过」这类逃生门（R-A P2 实测：有逃生门时模型按
//     枚举排列位置选，等于把裁定权交给排序）。漏抽在**代码侧**变成一次明确拒绝
//     （`CapabilityError.missingValue`），⛔ 不是一个瞎编的值。
//

import Foundation
import FoundationModels

// MARK: - 1. 一格的形状

/// 运行时才知道取值的词表（库里的东西 / 币种候选）。
enum DeltaRuntimeVocabulary: String, Equatable, Sendable, CaseIterable {
    /// 币种码候选。⚠️ ISO 4217 不是封闭集，这里给的是**候选**（主币种 + 最近用过的），
    /// 真正的闸门是 `CapabilityGuard.currency`（过 `DraftAudit.isKnownCurrencyCode`）。
    case currency
    /// 库里已有的分类名。与「记」动词的 `anyOf:` 同源。
    case category
    /// 库里已有的规则键。
    case rule
    /// 库里已有的周期账模板（按商户名）。
    case template
    /// ⭐ **此刻到期待确认**的那几条模板（2026-08-19 W2）。
    ///
    /// ⚠️ 与 `template` **分成两档**：`logDueTemplate` 记的那一笔用的是
    /// `template.nextDueDate` —— 让模型在全部模板里选，它就选得出一条没到期的，
    /// 而那会记出一笔**未来日期**的账并把下一期推错位。词表只给到期的那几条 =
    /// 这件事在最常见的账本上**结构性**不存在（anyOf 没有逃生门）。
    /// ⚠️ 一条都没到期 ⇒ 这一格整个不进 schema（`.runtime` 的既有语义），
    /// 代码侧落成一句 `CapabilityError.nothingDue`（⛔ 不是「还差一格：商户」）。
    case dueTemplate
    /// ⭐ **此刻重置得动的那几期回顾**（2026-09-01 波 1 · B1-08，`ReviewSeen.resettableKeys`）。
    ///
    /// ⚠️ 与 `dueTemplate` 同族：词表只给「重置了真会有一条横幅回来」的那几期，
    /// 模型于是**结构上**选不出一期「重置了什么都不会发生」的回顾。
    /// ⚠️ 一期都没有 ⇒ 这一格整个不进 schema（`.runtime` 的既有语义），
    /// 代码侧落成一句 `CapabilityError.nothingToReset`（⛔ 不是「还差一格：回顾」）。
    case reviewPeriod
    /// 库里已有的**储值账户名**（2026-08-18 轮 R-M0，`TransactionManager.accountNames()`）。
    ///
    /// ⚠️ 账户**没有自己的表**（同 `merchant`）—— 这份词表是全表 `distinct accountName`。
    /// 账本里一个账户名都没有时那一格**整个不进 schema**（`.runtime` 的既有语义），
    /// 于是「记一笔时被凭空填一个卡名」这件事在最常见的账本上结构性不存在。
    ///
    /// ⚠️ 2026-09-01 波 2 · B2-03 起它多了**第二个消费方**（周期账新建那条路的
    /// 「充进哪张卡」）—— ⛔ 两处**共用这一档**，别为周期账另开一档：
    /// 两档会各自漂移，而它们问的是同一句话「库里有哪几张卡」。
    case account
    /// ⭐ **库里真有税务标记的那几年**（2026-09-01 波 2 · B2-08，`TaxTagged.years`）。
    ///
    /// ⚠️ 与 `dueTemplate` / `reviewPeriod` 同族：词表只给「导出来真有内容」的那几年，
    /// 模型于是**结构上**选不出一个空年份。
    /// ⚠️ 一年都没有 ⇒ 这一格整个不进 schema（`.runtime` 的既有语义），
    /// 代码侧落成一句 `CapabilityError.nothingTaxTagged`（⛔ 不是「还差一格：税务年份」）。
    case taxYear
    /// ⭐ **账本里真有账的那几个自然月**（2026-09-02 波 5 · B5-01，
    /// `TransactionManager.monthsWithData`，键形态 `yyyy-MM`）。
    ///
    /// ⚠️ 与 `dueTemplate` / `reviewPeriod` / `taxYear` 同族（第四个实例）：词表只给
    /// 「跳过去真有东西看」的那几个月，模型于是**结构上**选不出一个空月。
    /// ⚠️ 一个月都没有（空账本）⇒ 这一格整个不进 schema（`.runtime` 的既有语义），
    /// 而这一档**不落成一句拒绝**：期次是 `required: false` 的，「打开分析」照样成立。
    case dataMonth
}

/// 一格在 delta schema 里长什么样。
enum DeltaFieldShape: Equatable, Sendable {
    /// 自由 String。⚠️⚠️ **这是漏斗口**（R-A P3 实测：省略句「币种用欧元」把 `EUR`
    /// 灌进了金额字段）—— 凡是这一档，代码侧必须 parse，parse 不出就当漏抽丢弃。
    case free
    /// 编译期封闭词表（月周期日号 / 语言码 / 宽限秒数 / 周期 / 布尔）。
    case fixed([String])
    /// 运行时词表。取不到（比如库里一个分类都没有）时**这一格整个不进 schema** ——
    /// 空 anyOf 没有意义，而漏掉这一格会在 `CapabilityGuard` 那里落成一句
    /// 「还差一格：分类」，比让模型在空集合里挑一个诚实得多。
    case runtime(DeltaRuntimeVocabulary)
    /// ⭐⭐ **一格多值**（2026-09-02 波 5 · B5-05）—— 这份 schema 里第一个数组形状。
    ///
    /// 建出来的是 `DynamicGenerationSchema(arrayOf: anyOf(词表))`，解码走
    /// `decodeLists(_:plans:)`（⛔ 不是 `decode`：那一份逐属性取 String，
    /// 一个数组在它手里会变成一个描述串）。
    /// ⚠️ 与 `.runtime` 的差别**只有形状**：词表逐字节同一份、闸门逐条走单值那一份
    /// （`CapabilityGuard.existingCategory`）—— 「多值」改的是格数，⛔ 不是校验强度。
    /// ⚠️ 取不到词表时同样**整格不进 schema**（`.runtime` 的既有语义原样继承）。
    case runtimeSet(DeltaRuntimeVocabulary)
}

/// delta schema 里的一格。`name` 就是 `CapabilityField` 的 rawValue。
struct DeltaFieldPlan: Equatable, Sendable {
    let name: String
    /// 给模型看的英文描述。⚠️ **改一个字 = 评测台 golden 全量重录**（联合分布纪律）。
    let description: String
    let shape: DeltaFieldShape

    init(_ name: String, _ description: String, _ shape: DeltaFieldShape) {
        self.name = name
        self.description = description
        self.shape = shape
    }
}

// MARK: - 2. 每条能力的字段清单

enum AssistantDeltaSchema {

    /// 编译期封闭词表，写成常量是为了让测试能拿它跟 App 侧的真名单对拍
    /// （`MonthPeriod.natural + customDays` / `AppLanguage.all` / `AppLockGrace.options`
    /// / `RecurringTemplate.validPeriods`）。⛔ 这四条**不是**「再抄一份名单」，
    /// 它们是 Mac 侧编译不到 App 的替代品，而对拍读者就是防抄错的那道门。
    /// ⚠️ v7（2026-11-09，总控授权 E7 改这一行）：结账日支持到 31（`StreetSettings.billingDay` 1…31；29–31 在短月按月底，
    ///    31 = 月底，UI-SPEC §3.15），词表从 1…28 放到 1…31。1.0 的 `MonthPeriod.customDays` 仍是 2…28（月底那一档归 E1）。
    static let monthPeriodDays: [String] = (1...31).map(String.init)
    static let languageCodes: [String] = ["zh-Hans", "en", "fr", "de", "es", "pt"]
    static let graceSeconds: [String] = ["0", "60", "300"]
    static let recurringPeriods: [String] = ["monthly", "weekly", "yearly"]
    static let booleans: [String] = ["true", "false"]
    /// 账单行密度两档（2026-08-18 R-K）。⚠️ 与 `RowDensity.allCases` 的 rawValue
    /// **逐位相同**（`AssistantDeltaSchemaTests` 对拍）；顺序 = 声明顺序，默认档在前。
    /// ⛔ 别排序：anyOf 的排列会影响输出（P2 枚举偏置）。
    static let rowDensities: [String] = ["standard", "compact"]
    /// widget 柱子粒度两档（2026-09-02 ④）。⚠️ 与 `WidgetBarGranularity.allCases` 的
    /// rawValue **逐位相同**（`AssistantDeltaSchemaTests` 对拍）；顺序 = 声明顺序，
    /// **默认档 monthly 在前**。⛔ 别排序：anyOf 的排列会影响输出（P2 枚举偏置），
    /// 而一句不点名刻度的「小组件柱子那个」落在第一项上，正是这一格该有的缺省。
    static let widgetBarGranularities: [String] = ["monthly", "daily"]
    /// 导出格式两档（2026-08-19 W2）。⚠️ 与 `LedgerExportFormat.allCases` 的 rawValue
    /// **逐位相同**（`AssistantDeltaSchemaTests` 对拍）；顺序 = 声明顺序。
    /// ⛔ 别排序：anyOf 的排列会影响输出（P2 枚举偏置）—— ⭐ 而这里的排列**恰恰是判据**：
    /// 一句不点名格式的「备份一下」落在第一项 `json` 上，那正是这一格该有的缺省
    /// （它是**能导回来**的那一份）。
    static let exportFormats: [String] = ["json", "csv"]
    /// 「读一项设置」问的是哪一块（2026-09-01 波 1 · B1-02）。⚠️ 与
    /// `SettingsReadTopic.allCases` 的 rawValue **逐位相同**（`AssistantDeltaSchemaTests`
    /// 对拍）；顺序 = 声明顺序 = 设置页从上往下那几段。⛔ 别排序：anyOf 的排列会影响输出。
    /// ⚠️ 这里是 Mac 侧编译不到 App 的**替代品**，⛔ 不是「再抄一份名单」——
    /// 对拍读者就是防抄错的那道门（同 `moduleKeys` / `languageCodes` 那几条）。
    static let settingTopics: [String] = [
        "budget", "savingsGoal", "monthPeriod", "homeCurrency", "appLanguage",
        "appLock", "display", "walletReceipt", "reviewRemark",
    ]
    /// ⭐ 一条周期账到期时记哪一种账（2026-09-01 波 2 · B2-03）。
    /// ⚠️ 与 `RecurringTemplate.selectableKinds` **逐位相同**（`AssistantDeltaSchemaTests`
    /// 对拍）—— 这里是 Mac 侧编译不到 App 的**替代品**，⛔ 不是「再抄一份名单」。
    /// ⚠️⚠️ 名单**只有两档**：`loan` 那一档在模板上有可验证的灾难（借出借入页会堆出
    /// 一条永远还不清的假债），硬否决整段写在那份名单上。
    static let recurringEntryKinds: [String] = ["topUp", "savingsDeposit"]
    /// ⭐ 功能库页那四张概念卡（2026-09-01 波 2 · B2-01）。
    /// ⚠️ 与 `ConceptCardKey.allCases` 的 rawValue **逐位相同**（对拍读者同上）；
    /// 顺序 = 声明顺序 = 功能库页上的卡序。⛔ 别排序：anyOf 的排列会影响输出。
    static let conceptCards: [String] = ["pocket", "dealings", "counter", "annualised"]
    /// ⭐ 导航的三个目标面（2026-09-02 波 5 · B5-01）。⚠️ 与 `NavigationFace.allCases`
    /// 的 rawValue **逐位相同**（`AssistantDeltaSchemaTests` 对拍）—— 这里是 Mac 侧
    /// 编译不到 App 的**替代品**，⛔ 不是「再抄一份名单」。
    /// ⚠️ 顺序 = 声明顺序。⛔ 别排序：anyOf 的排列会影响输出（P2 枚举偏置）——
    /// ⭐ 而这里的排列**恰恰是判据**：一句不点名面的「带我去看看」落在第一项
    /// `analysis` 上，那正是这一格该有的缺省（「看数」这件事的主页面）。
    static let navigationFaces: [String] = ["analysis", "review", "ledger"]
    /// 模块键（2026-08-18 R-G）。⚠️ **L1 全集**，与 `ModuleRegistry.aiValueDomain` 逐位相同
    /// （`AssistantDeltaSchemaTests` 对拍）。⛔ 这里**不**只列「已就绪的」：
    /// 一个选项的 anyOf 会逼模型把「打开 AA 计算器」答成唯一那个就绪模块 ——
    /// 碑文在 `ModuleRegistry.aiValueDomain` 上。就绪与否由 `CapabilityGuard.moduleKey` 判。
    static let moduleKeys: [String] = [
        "subscriptionOverview", "aaSplit", "savingsGoal", "relationsLedger", "tallyCounter",
        // ⭐ R-M0 三件（当时 `ready: false`；2026-08-18 R-M1/M2/M3 落地后八件全部就绪）。⚠️ **没就绪的也要进词表** —— 这正是
        //    `ModuleRegistry.aiValueDomain` 那段碑说的：词表只给就绪的那几个时，
        //    用户说「打开储值卡」模型只能在别的模块里挑一个，代码照单全收 =
        //    **打开了一个用户没要的模块还回一句「已改」**。
        //    就绪与否由 `CapabilityGuard.moduleKey` 判（一句「现在还开不了」）。
        "expenseClaims", "iouLedger", "storedValue",
    ]

    /// 模块那一格的描述。⚠️ **每个键后面跟一句它是什么** —— 键是英文标识符
    /// （`subscriptionOverview`），而用户说的是「固定支出年化」「AA」「份子钱」，
    /// 不给对照的话模型只能靠字面猜。⚠️ 改一个字 = 评测台 golden 全量重录。
    /// ⚠️ 每条后面那几个词是**用户真会说的说法**（中文里「AA」「份子钱」「年化」），
    /// ⛔ 不是同义词堆砌：P4 实测「把 AA 计算器打开」在没有 "AA" 这个 token 时
    /// 被答成了 `relationsLedger`（两条都跟「人」有关）。锚词进去之后才答对。
    static let moduleFieldDescription = """
        Which optional feature module the user is talking about. \
        subscriptionOverview = what the recurring fixed costs (subscriptions, rent, bills) \
        add up to over a year, also called annualised fixed costs; \
        aaSplit = a calculator that divides one bill by the number of people (AA, going Dutch); \
        savingsGoal = putting money aside towards a savings target; \
        relationsLedger = money given to or received from one named person as a gift; \
        tallyCounter = counting how many times something happened this month; \
        expenseClaims = money the user paid up front for someone else and expects to get back \
        (a reimbursement or expense claim); \
        iouLedger = money lent to or borrowed from a named person, and who is still owed what (an IOU); \
        storedValue = a card the user loads money onto and then spends off (a stored-value, \
        prepaid or gift card), and what is left on it.
        """

    /// 概念卡那一格的描述（2026-09-01 波 2 · B2-01）。⚠️ **每个键后面跟一句它是什么** ——
    /// 键是英文标识符（`dealings`），而用户说的是「往来」「口袋」「次数」「年化」。
    /// ⚠️ 每条后面那几个词是**用户真会说的说法**，⛔ 不是同义词堆砌
    /// （判据逐字照 `moduleFieldDescription` 上那段碑）。⚠️ 改一个字 = 评测台 golden 全量重录。
    static let conceptCardFieldDescription = """
        Which group of optional features on the feature library page the user means. \
        pocket = money that is still the user's own but sitting somewhere else \
        (a savings goal, a stored-value or prepaid card); \
        dealings = money passing between the user and other people \
        (lending and borrowing, expenses paid up front for someone else, \
        gifts given to or received from a named person, splitting a bill); \
        counter = counting how many times something happened this month; \
        annualised = what the recurring fixed costs add up to over a year.
        """

    /// 一条能力要模型填哪几格。`key` 是 `CapabilityKey` 的 rawValue。
    ///
    /// ⚠️ 顺序与 `CapabilityRegistry` 的 `valueDomain` **逐位一致**（测试钉死）——
    /// anyOf 的顺序会影响输出（P2 枚举偏置），字段顺序同理，别让两边各排各的。
    static func fieldPlans(for key: String) -> [DeltaFieldPlan] {
        switch key {
        case "budgetSet":
            return [.init("budgetAmount",
                          "The new monthly budget as a plain number, for example 2000. Digits only, no currency symbol. Omit unless the user gave an amount.",
                          .free)]

        case "savingsGoalSet":
            return [.init("savingsGoalAmount",
                          "The new savings goal as a plain number, for example 500. Digits only, no currency symbol. Omit unless the user gave an amount.",
                          .free)]

        case "rowDensitySet":
            return [.init("rowDensity",
                          """
                          How dense the bill list should be. \
                          standard = the normal spacing; \
                          compact = tighter rows so more entries fit on one screen.
                          """,
                          .fixed(rowDensities))]

        case "widgetBarsSet":
            return [.init("widgetBars",
                          """
                          What the little bars on the home screen widget show. \
                          monthly = one bar per calendar month for the last 12 months; \
                          daily = one bar per day for the last 7 days.
                          """,
                          .fixed(widgetBarGranularities))]

        case "budgetClear", "savingsGoalClear",
             "appLockEnable", "appLockDisable",
             // 金额模糊两条是**零参数**：方向写在能力名里（同 App 锁那一对）。
             "amountBlurEnable", "amountBlurDisable",
             // ≈ 符号两条同理（2026-08-31 ②）。
             "approxSymbolEnable", "approxSymbolDisable",
             // 刷卡记账回执两条同理（2026-08-31）。
             "walletReceiptEnable", "walletReceiptDisable",
             // ⭐ 波 1（2026-09-01）。回顾短评两条同理（方向写在能力名里）；
             //   另外四条各有各的零参数理由：
             //   · `capabilityIndex` / `assistantLogRead` —— **读**，问的就是「全部」，没有一格可填；
             //   · `shortcutLinkReset` —— 值域是**一个编译期常量**（碑在那条能力上）；
             //   · `diagnosticsClear` —— 清的就是那一条面包屑，没有第二个对象。
             "reviewRemarkEnable", "reviewRemarkDisable",
             "capabilityIndex", "assistantLogRead",
             "shortcutLinkReset", "diagnosticsClear",
             // ⭐ 波 2（2026-09-01）：导入是**零参数 + 交互式** —— 要合并进来的是哪一份
             //   文件由人在系统选择器里指，⛔ 不给自由 URL（碑在那条能力上）。
             "importLedger",
             "featureGuide":
            // 零参数能力：没有任何一格要模型填。⛔ 也就不该有一次模型调用。
            return []

        // ⭐ 读一项设置（2026-09-01 波 1 · B1-02）。
        // ⚠️ `Omit unless…` 那半句是判据不是客套：这一格**缺格的语义是「全部读一遍」**
        //    （`CapabilityGuard.settingTopic` 上有整段碑），而 anyOf **没有「不填」的偏置**
        //    （P7 实测）—— 那半句是唯一能把偏置往回拉一点的东西。
        // ⭐ 真正兜住它的是**代码侧先验**：`SettingsReadTopic.prior` 命中时这一跳
        //    根本不发生（零模型调用），模型只接手先验落空的那些句子。
        case "settingsRead":
            return [.init("settingTopic",
                          """
                          Which single setting the user is asking about. \
                          budget = the monthly budget; savingsGoal = the savings target; \
                          monthPeriod = which day of the month the budgeting period starts on; \
                          homeCurrency = the main currency; appLanguage = the interface language; \
                          appLock = App Lock and how long it waits before asking again; \
                          display = how the bill list looks (row density, blurred amounts, the ≈ sign); \
                          walletReceipt = the card-tap confirmation after a Wallet automation logs a payment; \
                          reviewRemark = the AI remark at the end of a monthly review. \
                          Omit unless the user named one of these.
                          """,
                          .fixed(settingTopics))]

        // ⭐ 再弹一次回顾（2026-09-01 波 1 · B1-08）。
        // ⚠️ 词表是 `.reviewPeriod`（**只有此刻重置得动的那几期**）——整段理由在
        //    `DeltaRuntimeVocabulary.reviewPeriod` 上。⛔ 不给「所有有账的月份」。
        case "reviewSeenReset":
            return [.init("reviewPeriod",
                          "Which review the user wants to see again, as one of the period keys offered.",
                          .runtime(.reviewPeriod))]

        case "monthPeriodSet":
            return [.init("monthPeriodDay",
                          "The day of the month the budgeting period starts on. 1 means the natural calendar month.",
                          .fixed(monthPeriodDays))]

        case "homeCurrencySet":
            return [.init("homeCurrency",
                          "The ISO 4217 code of the currency the user wants as their main one.",
                          .runtime(.currency))]

        case "appLanguageSet":
            return [.init("appLanguage",
                          "The interface language code the user wants.",
                          .fixed(languageCodes))]

        case "categoryCreate":
            return [.init("newCategoryName",
                          "The name of the new category, copied from the user's message. Just the name, no quotes.",
                          .free)]

        case "categoryRename":
            return [.init("categoryName",
                          "The existing category the user wants to rename.",
                          .runtime(.category)),
                    .init("newCategoryName",
                          "The new name for that category, copied from the user's message.",
                          .free)]

        case "categoryDelete":
            return [.init("categoryName",
                          "The existing category the user wants to delete.",
                          .runtime(.category))]

        // ⭐ 与 `ruleUpsert` **逐格相同**（2026-08-19 W2，AI 配动词能力审计 B5）：这两条能力的差别
        //   ⛔ 不是一格参数，而是**哪一条被选中** —— 「之前的也一起改」这件事由
        //   `AssistantCapabilityMatcher` 的代码侧标记读，⛔ 不交给模型填一个布尔。
        //   ⚠️ 描述也逐字相同：它们描述的是同两格东西（商户 + 分类），
        //   而「要不要动历史」由 `taskDescription` 那一句说清楚（那才是模型二选一时读的）。
        case "ruleUpsert", "ruleUpsertWithHistory":
            return [.init("merchant",
                          "The merchant name the rule is about, copied from the user's message.",
                          .free),
                    .init("category",
                          "The category that merchant should always be filed under.",
                          .runtime(.category))]

        case "ruleDelete":
            return [.init("ruleKeyword",
                          "The existing rule the user wants to delete.",
                          .runtime(.rule))]

        // ⭐⭐ **R-R 裁定（2026-08-19，V6）：周期账那四条能力 ⛔ 不加 `kind` 那一格。**
        //
        // 背景：V6 起 `RecurringTemplate` 有 `entryKind` 那一列（「这条模板到期时记的是
        // 哪一种账」，能选 `topUp` / `savingsDeposit`）。它**没有**接进下面这张表 ——
        // 这是一次明确的裁定，不是漏做。四条理由，按硬度排：
        //
        // ① ⭐ **`recurringUpdate` 上那一格有本机实测依据的危险。** 这条能力的每一格都是
        //    「Omit unless the user asked」，而 P7 第一版实测过 **anyOf 字段没有「不填」的
        //    偏置**：26 句可答问句里 11 句被凭空填了一个币种（= 词表第一项）。档位是一个
        //    绝大多数句子里根本不存在的维度 ⇒ 「把房租改成 900」会顺手把它答成「充值」，
        //    而那条模板的年化与「已花」当场变样。⛔ 与 `period` 那一格不同：周期的三档
        //    全是用户真会说的词。
        // ② **漏抽的代价不对称**（`recurringAdd`）：这一格答错 = 一条每月 £200 的存钱
        //    standing order 被算进「待付」与「年化」—— 正是 V6 花一整个 schema 版本要修的洞。
        //    而最常见的模板（房租/水电/订阅/保险）**全是普通档**：为了一个罕见档位，
        //    把枚举偏置的风险加到最常见那一档头上，失败方向是反的。
        // ③ **代价是十探针 golden 全量重录**（schema 是联合分布），收益是一句
        //    「每月 1 号往食堂卡充 200」少点一下。
        // ④ **手动路径完整、且 AI 的产物就落在同一个表单里**（铁律：AI 写下的一切
        //    可见/可编辑/可删除）：AI 建出一条普通模板 → 用户点进模板页那一行 → 表单里
        //    那一行改一下。⛔ 这不是「AI 少一条路」，是「AI 那条路的最后一格由人来点」。
        //
        // ⭐ **这条路今天是结构性安全的**：`TransactionManager.updateTemplate` 的 `entryKind`
        //    形态是 `FieldEdit`、默认 `.keep`，而 `recurringUpdate` / `recurringSetActive`
        //    的 apply 根本没传它 ⇒ 「AI 编辑或暂停一条充值模板」**不可能**改掉档位。
        //    会红的读者：`CapabilityRegistryTests.recurringAIPathsNeverClearTheKind`。
        //
        // ⚠️ **翻案时的操作单**（别重新推一遍）：只加在 `recurringAdd` 上（理由 ①）+
        //    `CapabilityGuard` 加一道值域闸（只收 `RecurringTemplate.selectableKinds`）+
        //    P4/P6 语料中英各补句 + **golden 全量重录**（⚠️ R-O 记过 P7 q-currency 偶发
        //    假红：`--update-golden` 之后必看 `git diff golden/`）。
        case "recurringAdd":
            return [.init("merchant",
                          "The merchant or bill name, copied from the user's message.",
                          .free),
                    .init("amount",
                          "The amount of each occurrence as a plain number. Digits only, no currency symbol.",
                          .free),
                    .init("currency",
                          "The ISO 4217 code this recurring bill is charged in.",
                          .runtime(.currency)),
                    .init("period",
                          "How often it repeats.",
                          .fixed(recurringPeriods)),
                    .init("nextDueDate",
                          "The next date it is due, as yyyy-MM-dd.",
                          .free),
                    .init("category",
                          "The category this bill belongs to. Omit if the user did not say.",
                          .runtime(.category)),
                    // ⭐⭐ 去向那两格（2026-09-01 波 2 · B2-03）——⚠️ **只在新建这一侧**。
                    //   R-R 那条裁定（⛔ 周期账四条能力不加 kind 那一格）自己写下的
                    //   翻案操作单逐字是「**只加在 `recurringAdd` 上**（理由 ①）」，
                    //   本波照它落地：`recurringUpdate` 那一条的每一格都是
                    //   「Omit unless the user asked」，而 anyOf **没有「不填」的偏置**
                    //   ⇒ 「把房租改成 900」会顺手把去向答成「充值健身卡」。
                    //   ⭐ 补在新建这一侧的理由是**失败方向不对称**：不带这两格，
                    //   每一条 AI 建的充值模板到期都产一笔孤儿账（既不进本月合计、
                    //   也不进任何一张卡的余额）；带上它答错了，用户在确认卡的
                    //   「去向」那一行上看得见。
                    // ⚠️ 两句描述里的 `Omit unless` 是判据不是客套：缺格的正当语义是
                    //   **普通消费**，而那正是最常见的模板（房租/水电/订阅/保险）。
                    .init("entryKind",
                          """
                          Where the money this bill moves each time ends up, when it is not \
                          ordinary spending. Set topUp when the money is loaded onto a \
                          stored-value, prepaid or gift card the user names — the user says \
                          top up, load, put money on, or 充 that card. Set savingsDeposit when \
                          the money is put aside towards a savings goal. Whenever you set \
                          topUp you must also set accountName to that same card. \
                          Leave this out when the money is simply spent (rent, bills, \
                          subscriptions, insurance).
                          """,
                          .fixed(recurringEntryKinds)),
                    .init("accountName",
                          "The stored-value card the money is loaded onto. Required whenever entryKind is topUp — copy the card the user named, even when that same name is already in merchant. Leave it out otherwise.",
                          .runtime(.account))]

        case "recurringUpdate":
            return [.init("merchant",
                          "Which existing recurring bill the user is talking about.",
                          .runtime(.template)),
                    // ⭐ 改名（2026-09-01 波 2 · B2-04）。⚠️ 与上面那一格**分开**：
                    //   上面那格是「哪一条」（活词表），这一格是「改成什么」（自由串）。
                    .init("newMerchant",
                          "The new name for that recurring bill, copied from the user's message. Omit unless the user asked to rename it.",
                          .free),
                    .init("amount",
                          "The new amount as a plain number. Omit unless the user gave a new amount.",
                          .free),
                    .init("currency",
                          "The new ISO 4217 code. Omit unless the user asked to change it.",
                          .runtime(.currency)),
                    .init("period",
                          "The new repeat interval. Omit unless the user asked to change it.",
                          .fixed(recurringPeriods)),
                    .init("nextDueDate",
                          "The new next-due date as yyyy-MM-dd. Omit unless the user gave one.",
                          .free),
                    .init("category",
                          "The new category. Omit unless the user asked to change it.",
                          .runtime(.category))]

        case "recurringSetActive":
            return [.init("merchant",
                          "Which existing recurring bill the user is talking about.",
                          .runtime(.template)),
                    .init("isActive",
                          "true to resume it, false to pause it.",
                          .fixed(booleans))]

        case "recurringDelete":
            return [.init("merchant",
                          "Which existing recurring bill the user wants to delete.",
                          .runtime(.template))]

        // ⭐ 确认一期到期的周期账（2026-08-19 W2，AI 配动词能力审计 B10）。
        // ⚠️ 词表是 `.dueTemplate`（**只有此刻到期的那几条**），⛔ 不是 `.template` ——
        //    整段理由在 `DeltaRuntimeVocabulary.dueTemplate` 上。
        // ⛔ **⛔ 不给金额那一格**（那条裁定写在 `CapabilityRegistry.recurringConfirmDue` 上）。
        case "recurringConfirmDue":
            return [.init("merchant",
                          "Which recurring bill that is due right now the user wants to log.",
                          .runtime(.dueTemplate))]

        // ⭐ 导出账本（2026-08-19 W2，AI 配动词能力审计 B7）。
        // ⚠️ 这一格 **anyOf 的第一项是 json**，而那是判据不是排版：一句不点名格式的
        //    「back up my ledger」没有有效信号，P2 实测模型按枚举位置选 ⇒ 落在 json 上，
        //    正是这一格该有的缺省（它是能导回来的那一份）。⛔ 别排序、别对调。
        case "exportLedger":
            return [.init("exportFormat",
                          """
                          Which file to write. \
                          json = a full backup of everything, which this app can import back later; \
                          csv = a spreadsheet of the entries only, for Numbers or Excel. \
                          Omit unless the user named a format.
                          """,
                          .fixed(exportFormats))]

        case "appLockGrace":
            return [.init("graceSeconds",
                          "How many seconds of grace before App Lock asks again. 0 means immediately.",
                          .fixed(graceSeconds))]

        case "moduleEnable", "moduleDisable":
            return [.init("moduleKey", moduleFieldDescription, .fixed(moduleKeys))]

        // ⭐ 波 2（2026-09-01）。
        //
        // ⚠️ 概念卡那一格**每个键后面跟一句它是什么**（逐字照 `moduleFieldDescription`
        //    那条判据）：键是英文标识符，而用户说的是「往来」「口袋」。
        case "conceptCardEnable", "conceptCardDisable":
            return [.init("conceptCard", conceptCardFieldDescription, .fixed(conceptCards))]

        // ⚠️ 词表是 `.dueTemplate`（**只有此刻到期的那几条**），⛔ 不是 `.template` ——
        //    对一条还没到期的模板「跳过」等于凭空把它的到期日往前推一期。
        case "recurringSkipDue":
            return [.init("merchant",
                          "Which recurring bill that is due right now the user wants to skip.",
                          .runtime(.dueTemplate))]

        // ⚠️⚠️ 金额那一格**只在这一条能力上存在**（⛔ `recurringConfirmDue` 那条仍然没有）：
        //    两条能力的分辨点就是「这句话里有没有一个数」，而那是**代码侧**读得出来的
        //    （`AssistantCapabilityMatcher` 的标记每一条都带着「不是 / 而不是 / instead of」）。
        //    ⭐ 于是「没说数」的句子结构上碰不到这一格 —— 枚举偏置在那一侧不存在。
        case "recurringConfirmDueWithAmount":
            return [.init("merchant",
                          "Which recurring bill that is due right now the user is talking about. Pick the one whose name appears in the sentence.",
                          .runtime(.dueTemplate)),
                    .init("amount",
                          "What this one period actually costs, as a plain number. Digits only, no currency symbol and no minus sign.",
                          .free)]

        // ⚠️ 词表是 `.taxYear`（**只有真有标记的那几年**）——⛔ 不是「账本里出现过的
        //    所有年份」：那样模型选得出一个导出来一行都没有的年份。
        case "exportTaxYear":
            return [.init("taxYear",
                          "Which tax year the user wants the tax-relevant entries for, as a four-digit year.",
                          .runtime(.taxYear))]

        // ⭐ 波 5（2026-09-02 · B5-01）：带我去哪一面 + 停在哪一期。
        // ⚠️ 期次那半句 `Omit unless the user named a month` 是判据不是客套：
        //    缺格的语义是「不换月」（「打开分析」是一句正当的话），而 anyOf **没有
        //    「不填」的偏置**（P7 实测）—— 那半句是唯一能把偏置往回拉一点的东西。
        case "navigateTo":
            return [.init("navigationFace",
                          """
                          Which screen of the app the user wants to be taken to. \
                          analysis = the analysis tab (where the money went this month, by category and merchant); \
                          review = the weekly, monthly or yearly recap of one period; \
                          ledger = the list of individual entries.
                          """,
                          .fixed(navigationFaces)),
                    .init("navigationPeriod",
                          "Which month the user wants to look at, as one of the month keys offered. Omit unless the user named a month.",
                          .runtime(.dataMonth))]

        // ⭐⭐ 波 5（2026-09-02 · B5-05）：次数卡数哪几个分类。**这份 schema 里
        //    第一格集合型**（`.runtimeSet`）。
        // ⚠️ 三条能力**字段清单逐格相同**（同 `ruleUpsert` / `ruleUpsertWithHistory`）：
        //    方向 ⛔ 不是一格参数，它由**哪一条能力被选中**决定，而那一跳是代码侧的
        //    `AssistantCapabilityMatcher`（整段裁定在 `CapabilityKey.tallyCountedSet` 上）。
        //    ⇒ 描述也逐字相同：它们描述的是同一件东西（用户点名的那几个分类），
        //    而「拿它们做什么」由 `taskDescription` 那一句说清（那才是模型三选一时读的）。
        case "tallyCountedSet", "tallyCountedAdd", "tallyCountedRemove":
            return [.init("countedCategories",
                          "The categories the user named, as a list of the category names offered. Only the ones this one message actually names.",
                          .runtimeSet(.category))]

        default:
            // ⚠️ 走到这里 = 有人加了一条能力却没在这里登记。测试会先红（穷举对拍），
            //    真到运行时就退化成「一格都不抽」—— 拒绝比瞎填安全。
            return []
        }
    }

    /// 给模型看的一句任务说明（英文，进 prompt）。⚠️ 与 `Capability.title` **不是**同一件事：
    /// 那个是给用户看的、走 `L()`；这个是给模型看的、永远英文。
    static func taskDescription(for key: String) -> String {
        switch key {
        case "budgetSet":          return "set the monthly budget"
        case "budgetClear":        return "turn the monthly budget off"
        case "savingsGoalSet":     return "set the savings goal"
        case "savingsGoalClear":   return "turn the savings goal off"
        case "monthPeriodSet":     return "change which day of the month the budgeting period starts on"
        case "homeCurrencySet":    return "change the main currency"
        case "appLanguageSet":     return "change the interface language"
        case "categoryCreate":     return "create a new category"
        case "categoryRename":     return "rename or merge a category"
        case "categoryDelete":     return "delete a category"
        case "ruleUpsert":         return "add a rule that always files a merchant under a category"
        // ⭐⭐ **这一句是两条能力唯一的分辨点**（两边的字段清单逐格相同）——
        //    模型在 `[ruleUpsert, ruleUpsertWithHistory]` 之间二选一时读的就是它，
        //    所以 `and also change the entries already in the ledger` 这半句 ⛔ 一个字都不许省。
        case "ruleUpsertWithHistory":
            return "add a rule that always files a merchant under a category, and also re-file the past entries from that merchant"
        case "ruleDelete":         return "delete a merchant rule"
        case "recurringAdd":       return "add a recurring bill"
        case "recurringUpdate":    return "edit an existing recurring bill"
        case "recurringSetActive": return "pause or resume a recurring bill"
        case "recurringDelete":    return "delete a recurring bill"
        // ⚠️ `that is due now` 那半句不许省：它是与 `recurringUpdate` / `recurringAdd`
        //    分辨方向的那半句（三条都在说「一条周期账」）。
        case "recurringConfirmDue":
            return "log this month’s entry for a recurring bill that is due now"
        case "exportLedger":       return "export the ledger to a file"
        case "appLockEnable":      return "turn App Lock on"
        case "appLockDisable":     return "turn App Lock off"
        case "appLockGrace":       return "change how long App Lock waits before asking again"
        case "rowDensitySet":      return "change how dense the bill list rows are"
        // ⚠️ **home screen widget** 逐字取自功能目录里 `widget` 那一条的英文标题
        //    （`Home screen widget`）—— 模型靠这些英文串分辨改的是哪一件事。
        case "widgetBarsSet":
            return "switch the little bars on the home screen widget between monthly and daily"
        case "amountBlurEnable":       return "blur the amounts on screen so people nearby can’t read them"
        case "amountBlurDisable":      return "stop blurring the amounts on screen"
        case "approxSymbolEnable":     return "show the ≈ sign in front of converted amounts"
        case "approxSymbolDisable":    return "hide the ≈ sign in front of converted amounts"
        // ⚠️ 英文侧用 **card-tap confirmation**（逐字取 `CapabilityField.walletReceipt`
        //    的英文行名），⛔ **不用 receipt** —— 那个词在本 App 里已经归**纸质小票**
        //    （截图/拍照记账那条路，`TransactionAIAnalyzer` 的抽取 prompt 通篇是它）。
        //    裁定在 `CapabilityRegistry.swift` 那一行与四语 `_note34` 上；这一句是**喂给
        //    模型**的，模型恰恰靠这些英文串分辨改的是哪一件事 ⇒ 裁定的射程含这里。
        //    ⚠️ 反过来 `AssistantCapabilityMatcher` 里那几个 `receipt` 标记**照留**：
        //    那是用户真的会打的字（输入侧），与本条（输出侧）不是一回事。
        case "walletReceiptEnable":
            return "show the card-tap confirmation after a Wallet automation logs a card payment"
        case "walletReceiptDisable":
            return "stop showing the card-tap confirmation after a Wallet automation logs a card payment"
        case "moduleEnable":       return "turn on an optional feature module"
        case "moduleDisable":      return "turn off an optional feature module"
        case "featureGuide":       return "find where a feature lives"
        // ⭐ 波 1（2026-09-01）。⚠️ 三条**读**的说明句一律以 `read` / `list` 开头 ——
        //   模型在候选集里二选一时读的就是这一句，而这一批的分辨方向正是「读 vs 改」。
        case "settingsRead":       return "read out what one setting is currently set to"
        case "capabilityIndex":    return "list everything this assistant can do"
        case "assistantLogRead":   return "read back the changes this assistant has already made"
        case "reviewRemarkEnable":
            return "show the AI remark at the end of a monthly review"
        case "reviewRemarkDisable":
            return "stop showing the AI remark at the end of a monthly review"
        case "reviewSeenReset":
            return "mark one past review as unread so its entry shows up again"
        case "shortcutLinkReset":
            return "restore the official Smart Ledger shortcut link"
        case "diagnosticsClear":
            return "clear the diagnostics breadcrumb of the last Smart Ledger run"
        // ⭐ 波 2（2026-09-01）。
        // ⚠️ 概念卡那一对的说明句必须说得出**方向**与**波及面**：候选集里两条一起送进
        //    模型时，它读的就是这两句（`opposites` 的既有机制）。
        //    ⛔ 「turn off」那一句里的 `all of the features in` 一个字都不许省 ——
        //    「关」是全组关，而那正是这条能力与 `moduleDisable` 的分界。
        case "conceptCardEnable":
            return "turn on a group of optional features on the feature library page"
        case "conceptCardDisable":
            return "turn off all of the features in one group on the feature library page"
        // ⚠️ `without logging it` 那半句不许省：它是与 `recurringConfirmDue` 分辨方向的
        //    那半句（两条都在说「一条到期的周期账」）。
        case "recurringSkipDue":
            return "skip this period of a recurring bill that is due now, without logging it"
        // ⚠️ `at an amount the user gives` 那半句不许省：它是与 `recurringConfirmDue`
        //    唯一的分辨点（那一条按票面记，这一条按用户说的那个数记）。
        case "recurringConfirmDueWithAmount":
            return "log this month’s entry for a recurring bill that is due now, at an amount the user gives instead of the usual one"
        case "importLedger":
            return "import a backup file back into the ledger"
        case "exportTaxYear":
            return "export the tax-relevant entries of one year to a spreadsheet"
        // ⭐ 波 4（2026-09-02 · B4-07）。⚠️ 「**bring up** the undo card」这半句
        //    ⛔ 一个字都不许省：这条能力自己不写任何东西，它把那一步的撤销卡
        //    递到用户手边（整段裁定在 `CapabilityKey.assistantUndoLast` 上）。
        case "assistantUndoLast":
            return "bring up the undo card for the last change the assistant made"
        // ⭐ 波 5（2026-09-02）。⚠️ 次数卡那三条的这一句**是它们唯一的分辨点**
        //    （字段清单逐格相同）—— `only` / `also` / `stop` 三个词 ⛔ 一个都不许省。
        case "navigateTo":
            return "take the user to one screen of the app, optionally at one month"
        case "tallyCountedSet":
            return "make the tally card count only the categories the user named, dropping every other one"
        case "tallyCountedAdd":
            return "make the tally card also count the categories the user named, keeping the ones already counted"
        case "tallyCountedRemove":
            return "make the tally card stop counting the categories the user named, keeping the rest"
        default:                   return "change a setting"
        }
    }

    // MARK: - 3. schema 构造

    /// 把字段清单折成一份 `GenerationSchema`。
    ///
    /// - Parameter vocabulary: `.runtime` 那几格的真实取值。缺席或为空 = **那一格不进 schema**。
    /// - Returns: nil 表示「一格都没有」——调用方**不该**为它发起模型调用。
    static func schema(_ plans: [DeltaFieldPlan],
                       vocabulary: [DeltaRuntimeVocabulary: [String]] = [:]) throws -> GenerationSchema? {
        let properties: [DynamicGenerationSchema.Property] = plans.compactMap { plan in
            switch plan.shape {
            case .free:
                return .init(name: plan.name,
                             description: plan.description,
                             schema: DynamicGenerationSchema(type: String.self),
                             isOptional: true)
            case .fixed(let options):
                guard !options.isEmpty else { return nil }
                return .init(name: plan.name,
                             description: plan.description,
                             schema: DynamicGenerationSchema(name: plan.name,
                                                             description: nil,
                                                             anyOf: options),
                             isOptional: true)
            case .runtime(let source):
                guard let options = vocabulary[source], !options.isEmpty else { return nil }
                return .init(name: plan.name,
                             description: plan.description,
                             schema: DynamicGenerationSchema(name: plan.name,
                                                             description: nil,
                                                             anyOf: options),
                             isOptional: true)
            // ⭐⭐ 一格多值（2026-09-02 波 5 · B5-05）——这份 schema 里第一个数组形状。
            // ⚠️ `minimumElements: 1` 是判据不是保险：`isOptional: true` 已经表达了
            //    「这一格可以整个不填」，而一个**空数组**在语义上是「一个都不数」——
            //    那是一个用户说得出、但 ⛔ 与「没说」完全不同的意思
            //    （`CapabilityGuard.existingCategorySet` 两档说不同的话）。
            //    不设下限的话，模型的「我不知道」会长成一次「把那张卡清空」。
            // ⚠️ 元素的 anyOf **与单值那一档逐字节同一份词表**（⛔ 别为集合另取一次）。
            case .runtimeSet(let source):
                guard let options = vocabulary[source], !options.isEmpty else { return nil }
                return .init(name: plan.name,
                             description: plan.description,
                             schema: DynamicGenerationSchema(
                                arrayOf: DynamicGenerationSchema(name: plan.name + "Item",
                                                                 description: nil,
                                                                 anyOf: options),
                                minimumElements: 1),
                             isOptional: true)
            }
        }
        guard !properties.isEmpty else { return nil }
        let root = DynamicGenerationSchema(
            name: "settingsDelta",
            description: "The settings the user asked to change in this one message.",
            properties: properties)
        return try GenerationSchema(root: root, dependencies: [])
    }

    // MARK: - 4. prompt（⚠️ 改一个字 = 评测台 golden 全量重录）

    /// - Parameters:
    ///   - task: `taskDescription(for:)` 的产物。
    ///   - state: 「当前是什么值」。⭐ 指代消解靠**把 state 拼进 prompt**，
    ///     ⛔ 不靠模型自己记（R-A P3 / AFM 2 / 旧宽 schema 第 5 轮超 4096 的历史测量；
    ///     当前 AFM 3 P3 5/5 EQUIVALENT，档位与上下文数见 AssistantModelOptions.maxResponseTokens）。
    ///   - today: 今天的日期（yyyy-MM-dd）。⚠️ **必须由调用方传**，⛔ 别在这里读
    ///     `Date()` —— 那会让评测台的 prompt 每天变一次，golden 天天假红。
    static func prompt(utterance: String,
                       task: String,
                       state: String? = nil,
                       today: String? = nil) -> String {
        var p = """
        The user is adjusting the settings of a personal expense-tracking app.
        They want to \(task).
        Fill in ONLY what this one message actually says. Leave every other field out.
        Do not guess a value that was not given.

        """
        if let today, !today.isEmpty {
            p += "Today is \(today).\n"
        }
        if let state, !state.isEmpty {
            p += "Current settings: \(state)\n"
        }
        p += "\nUser message: \(utterance)"
        return p
    }

    /// **多轮追问那一跳的 prompt**（2026-08-19 R-O）。⚠️ 改一个字 = 评测台 golden 全量重录。
    ///
    /// ⭐⭐ 这条 prompt 就是「状态在代码里、模型每轮无状态」那句话的落地形态：
    /// 上一轮问了什么、这一轮用户答了什么，**由调用方拼进这一段文字**，
    /// ⛔ 不靠 session 里的历史（R-A P3 / AFM 2 / 旧宽 schema 第 5 轮超 4096 的历史测量；
    /// 当前 AFM 3 P3 5/5 EQUIVALENT，档位与上下文数见 AssistantModelOptions.maxResponseTokens）。
    /// 于是这一跳与其余四条链路**一样是一次全新的无状态调用**。
    ///
    /// ⚠️ 刻意**没有复用** `prompt(utterance:…)` 再拼一句 —— 那条 prompt 的第一句是
    /// 「用户在调设置」，而这一跳的用户是在**回答一个问题**，两者的任务描述不同。
    /// 一条 prompt 一个用途，⛔ 别为了少写几行让两个任务共用一段会互相牵制的文字。
    ///
    /// - Parameters:
    ///   - task: `taskDescription(for:)` 的产物（上一轮定下的那条能力）。
    ///   - field: 缺的那一格（`CapabilityField.rawValue`，就是 schema 里那一格的名字）。
    ///   - reply: 用户这一句回答的**原话**。
    static func followUpPrompt(task: String,
                               field: String,
                               reply: String,
                               state: String? = nil,
                               today: String? = nil) -> String {
        var p = """
        The user is adjusting the settings of a personal expense-tracking app.
        They already said they want to \(task), but did not say the \(field).
        The app asked them for it, and this is their reply.
        Read ONLY the \(field) out of that reply. Leave every other field out.
        Copy just the value itself, not the verb or particle that introduces it.
        For the reply "call it Pets" the answer is Pets. For "叫咖啡" the answer is 咖啡.
        Do not guess a value that was not given.

        """
        if let today, !today.isEmpty {
            p += "Today is \(today).\n"
        }
        if let state, !state.isEmpty {
            p += "Current settings: \(state)\n"
        }
        p += "\nTheir reply: \(reply)"
        return p
    }

    // MARK: - 5. 解码

    /// 逐属性取 String。⛔ **不 parse、不 trim 成业务值** —— 那是 `CapabilityGuard` 的活
    /// （照 `TransactionAIAnalyzer` 「anyOf 只能是字符串 → 逐项取 String 再 parse」的姿势）。
    ///
    /// ⭐ **唯一的例外是钱数那三格的「剥壳」**（`stripAmountWrappers`，2026-09-22 AFM 3 适配批）：
    /// 剥的是首尾的括号 / 引号 / 冒号这类**传输层杂符**，与 `optionalString` 里那一道空白 trim
    /// 同一档 —— 剥完还是一个 String，照旧交给 `CapabilityGuard.number` 去读、去拒，⛔ 这里仍不 parse。
    static func decode(_ content: GeneratedContent, plans: [DeltaFieldPlan]) -> [String: String] {
        var out: [String: String] = [:]
        for plan in plans {
            // ⚠️ 集合型那一格**跳过**：它由 `decodeLists` 取（一个数组在
            //    `optionalString` 手里会变成一个描述串，而那个串会被当成一个分类名
            //    拿去查库 —— 落点是一句 `notFound("[\"咖啡\", \"奶茶\"]")`）。
            if case .runtimeSet = plan.shape { continue }
            guard var value = content.optionalString(plan.name) else { continue }
            // ⭐ 钱数那三格先剥壳；剥完什么都不剩（AFM 3 实测的 `)`）= 这一格模型没填，
            //    与「属性缺席」同一个落点（`CapabilityError.missingValue`），⛔ 不是越界。
            if amountFieldNames.contains(plan.name) {
                guard let stripped = stripAmountWrappers(value) else { continue }
                value = stripped
            }
            out[plan.name] = value
        }
        return out
    }

    /// ⭐⭐ **钱数那三格（`amountFieldNames`）的剥壳**：剥掉首尾**不携带数值信息**的字符 ——
    /// 括号 / 引号 / 冒号 / 分号 / 空白 / 货币符号这一族标点与符号；⛔ 数码、字母、
    /// `+ - . , %` 一个都不剥，**中间**的字符更是一个都不碰。剥完是空串 ⇒ nil。
    ///
    /// ## 病例（2026-09-22 AFM 3 适配批；本机 macOS 27.0 (26A428)，AFM 3 Core Advanced 档）
    /// 评测台 P4 三句、`--check` 三趟逐字节稳定（`scratchpad/afm3-2026-09-22/adapt/actual/P4.diff`，
    /// 报告 `docs/ai-audit-2026-09-06/afm3-adaptation-2026-09-22.md` §2.3）：
    ///  · 「房租每月 850 英镑，下次 10 月 1 号」（`recurring-add-plain-negative`）amount=`)`
    ///  · 「宽带费 …」（`recurring-add-plain-negative-2`）amount=`:60`
    ///  · 「健身房会员 …」（`multi-recurring-yearly`）amount=`{300}`
    /// 落点（实读）：`CapabilityGuard.number` → `AmountFieldText.parse` → `Double("{300}")` = nil
    /// ⇒ `CapabilityError.outOfRange(.amount)` ⇒ 屏幕上一句「金额超出了允许的范围。」——
    /// 一句金额说得清清楚楚的话被当成越界硬拒。剥壳之后 `{300}` → `300`、`:60` → `60`，
    /// `)` → 缺格（`missingValue(.amount)`，「还差一格：金额。」）。2026-09-22 T4 已在 App 实拍 Missing Amount.（afm3-adapt-fix §1 I2）。
    ///
    /// ## AFM 2 上是无操作（本机已跑不了 AFM 2，靠 golden 归档证明，⛔ 不是「AFM 2 上验过」）
    /// `scripts/ailab/golden-afm2-2026-09/` 里经 `decode` 印出来的钱数格实值共 **27** 条（P4 17 · P1 5 · P2 1 · P3 4；
    /// P4 头行 recorded 2026-09-06），逐条都是 `^[0-9]+(\.[0-9]+)?$` 形状（9.99 / 35 / 60 / 300 / 500 /
    /// 850 / 900 / 1200 / 1500 / 2000 / 2500），剥壳对它们一个字符都不改；缺格的 **8** 条（P4 3 · P2 5）
    /// 本来就不进 `decode` 的产出。⇒ 这一道 ⛔ 不加版本门：两代模型上它都只是「把杂符剥掉」，
    /// AFM 2 路径的行为由那 27 条 golden 钉着。
    ///
    /// ## 三条判据（⛔ 一条都不许松）
    ///  ① **字母不剥**（含 CJK）：`1.5k` / `2k` / `300万` 剥掉字母就是**一次差 1000 / 10000 倍的静默改数**；
    ///     留着它们，`Double("1.5k")` 照旧 nil ⇒ 闸门照旧拒（= 今天的落点，看得见）。
    ///     `EUR`（R-A 实测灌进金额格的漏斗口）同理原样交给闸门 ⇒ `outOfRange`，一个字节不写。
    ///     ⛔ 别改成「剥掉一切非 `[0-9.,+-]`」—— 那正是把 `1.5k` 剥成 `1.5` 的写法。
    ///  ② **`%` 不剥**：`50%` 剥成 `50` 是把一个比例当成一个数（同 ①，失败方向要落在拒绝那侧）。
    ///  ③ **只剥首尾**：`1,234.5` 中间的逗号一个不碰 —— 千分位归 `AmountFieldText.parse` 那块碑
    ///     （⛔ 千分位一个都不许剥）管，这里既不帮它剥、也不替它判。`+` / `-` / 首位的 `.` 同理留给解析器
    ///     （`-12` 保号、`.5` 是 0.5，剥了首位的点就是差 10 倍）。
    ///
    /// ## 为什么住在 `decode`（⛔ 不放 `codePriors`、不放 `CapabilityGuard.number`）
    ///  · 追问那一跳（`AssistantDeltaExtractor` 的 followUp 路）**只走 `decode` 不走 `codePriors`**：
    ///    「还差一格：金额」问完用户答一句「300」，模型同样可能吐 `{300}`；评测台 P3 两臂与 P10 的
    ///    单格窄抽取（`Probes.swift` 的 `narrowField`）同样只走 `decode`。
    ///  · `CapabilityGuard` 是全 App 唯一的闸门，它的活是**拒**不是**洗**；而且评测台在 Mac 上编不到
    ///    `CapabilityRegistry` —— 修在那里 P4 永远看不见它绿没绿（波 2 两条在案失败就是这么留住的，碑在 `codePriors`）。
    ///  · ⛔ 两处都剥 = 双份判据，只此一处；`CapabilityGuardTests` 钉着闸门自己**不**剥。
    static func stripAmountWrappers(_ raw: String) -> String? {
        func carriesValue(_ ch: Character) -> Bool {
            ch.isNumber || ch.isLetter || "+-.,%".contains(ch)
        }
        var text = Substring(raw)
        while let first = text.first, !carriesValue(first) { text.removeFirst() }
        while let last = text.last, !carriesValue(last) { text.removeLast() }
        return text.isEmpty ? nil : String(text)
    }

    /// ⭐ **集合型那几格**（2026-09-02 波 5 · B5-05）。⛔ 与 `decode` 分成两个函数：
    /// 传输形状不同（`[String]` vs `String`），合成一个返回类型会让调用点先判一次
    /// 「这一格是哪一种」—— 而那正是 `DeltaFieldShape` 已经答过的问题。
    ///
    /// ⚠️ 逐项 trim + 丢空串：模型偶尔会在数组里塞一个空元素，而那一项会在
    /// `CapabilityGuard.existingCategorySet` 里落成一句 `notFound("")`（一句没法读的拒绝）。
    /// ⚠️ **全空则整格不给**（返回里没有这个键）—— 与「模型没填这一格」同一个落点，
    /// ⛔ 不落成一个空数组（那是「一个都不数」，是另一件事）。
    static func decodeLists(_ content: GeneratedContent,
                            plans: [DeltaFieldPlan]) -> [String: [String]] {
        var out: [String: [String]] = [:]
        for plan in plans {
            guard case .runtimeSet = plan.shape else { continue }
            guard let raw = try? content.value([String].self, forProperty: plan.name) else { continue }
            let cleaned = raw
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            if !cleaned.isEmpty { out[plan.name] = cleaned }
        }
        return out
    }

    // MARK: - 5. 代码侧先验（2026-09-02 波 3：还波 2 那两条在案失败的账）

    /// **模型漏抽、而代码手上就有答案的那几格。**
    ///
    /// ## 为什么它必须住在这个文件里（⛔ 不许挪去 `AssistantDeltaExtractor`）
    /// `scripts/ailab` 的 **P4 直接编译这份源码**，而它够不着 App 那一层
    /// （那边要一个 `TransactionManager`）。波 2 留在案上的那两条失败正是这么留住的：
    /// 修法写在 App 侧 ⇒ 评测台永远看不见它红没红。
    ///
    /// ## 病例（波 2 收账批实跑坐实，两条都在案）
    ///  · `P4/recurring-add-topup`（「从 10 月 1 号起，每月给健身卡充 300 英镑」）：
    ///    「健身卡」被抽成了 `merchant`，**去向两格全空** ⇒ 到期产一笔孤儿充值的那条老账
    ///    在这一句上没被堵住（安全但没做到）；
    ///  · `P4/recurring-amount-override`（「这个月房租 900 不是 850」）：
    ///    模型填了 `amount`、**漏了** `merchant`（而同一张 `.dueTemplate` 词表在
    ///    `recurring-skip` 上是绿的 —— 差别只是那一条**只有一格**）。
    /// ⇒ 蓝图给这两条写下的翻案操作单逐字是「给它一条**代码侧先验**」，这就是它。
    ///
    /// ## 三条纪律（⛔ 一条都不许松）
    ///  ① **只填空格**：模型给了值就一律不动 —— 这一层修的是「漏抽」，⛔ 不是「答错」。
    ///     覆盖模型 = 用一张关键词表推翻用户明确说过的话（R-D 拒绝过的方向）。
    ///     ⚠️ 四处**具名例外**（都是「代码答得出来就不让模型答」，不是推翻用户的话）：既有的 `navigateTo`
    ///     页名锚，与 2026-10-13 B068 的 `moduleEnable` / `moduleDisable` 课时卡锚（六语 17 个名字 ⇒ `storedValue`；
    ///     AFM 3 实跑 18 句开关句模块格从 2/18 到 18/18，近邻 `tallyCounter` 不再抢）；2026-10-19 B097 ⑤ 的两条：
    ///     `navigateTo` 的**期次**（相对月按「今天」折、一个时段说法都没有就摘掉，`navigationPeriodPrior`）与
    ///     `appLockGrace` 的「立刻」⇒ 0（`immediateGracePrior`；第三轮审查修补起只在**整句**就是「把宽限设成立刻 / 立刻锁」这条命令时才覆盖，
    ///     现状描述、要宽限、改主意一律交模型，碑在那里）。⛔ 别照本条把它们「修」回去。
    ///     ⭐ 2026-10-31 AW3-F04 再加一条：概念卡那一格 —— 句里恰好点名一张功能库的卡 ⇒ 那张卡（`conceptCardNamePrior`）。
    ///     （AW3-F02 的金额补位 ⛔ 不是覆盖：它只填模型给不出能用值的那一格，纪律①本身。）
    ///  ② **判据整条复用**（`LedgerSentenceRules.kind` / `.accountPrior` /
    ///     `LedgerEditRules.mentionsAccount`）——「健身卡」在记 / 改 / 配三条路上
    ///     必须指同一张卡，⛔ 别在这里另写一份。
    ///  ③ **成对闸不许被绕开**：`entryKind == topUp` 与 `accountName` **同进同出**。
    ///     单独补一个 `topUp` 正是这条链路要消灭的那一族（孤儿充值）。
    ///
    /// - Parameter vocabulary: 与建 schema 时**同一份**运行时词表（⛔ 别另取一次：
    ///   两次取数之间库可能变，而卡上那个名字必须来自模型看见的那张表）。
    ///   - today: 「今天」（`yyyy-MM-dd`，与 prompt 那一份同一个串）。只给 B097 ⑤ 的相对月份先验用；nil ⇒ 那一支不算相对月（照旧信模型）。
    ///   - referentMonths: 「那个月」指得到的那一期（`yyyy-MM`，候选按顺序；空 = 这段对话里没有落定过一期）。
    ///     只给 `navigateTo` 的指代那一支用（AW2-F05，碑在那一支）。
    static func codePriors(_ raw: [String: String],
                           utterance: String,
                           capability: String,
                           vocabulary: [DeltaRuntimeVocabulary: [String]],
                           today: String? = nil,
                           referentMonths: [String] = []) -> [String: String] {
        var out = raw
        // ⭐⭐ **金额那一格：句子里没有任何数就不认模型给的数**（2026-09-05 AI 接口审计批）。
        //   本机实跑「all my subscriptions」→ `recurringAdd` 被填成 amount=10 / nextDueDate=… /
        //   merchant=整句 —— README §2 第 2 条那一族（anyOf 没有「不填」的偏置）在**配**动词上的
        //   形态：一张凭空填满的周期账确认卡。红线第 1 条逐字：数字必须来自用户自己的话。
        //   判据：句子里有阿拉伯数字 / 中文数词 / 六语基本数词任一 ⇒ 保留；一个都没有 ⇒ 摘掉
        //   （失败方向落在「卡上少一格、多点一下补金额」那一侧）。⚠️ 只管三格钱数
        //   （`amountFieldNames`），⛔ 别扩到 `monthPeriodDay`（「从月初开始」合法地没有数字）——
        //   日号那一格有自己的一道闸（下面 `monthPeriodSet` 那一支，判据 `mentionsMonthDay`）。
        for field in amountFieldNames where out[field] != nil {
            if !mentionsAnyNumber(utterance) { out[field] = nil }
        }
        // ⭐⭐ AW3-F02（2026-10-31，协调者裁定）：**钱数那一格模型给不出能用的值**（缺格，或剥壳剥空 —— AFM 3 的 `)`，碑在
        //   `stripAmountWrappers`）⇒ 用「记」那一跳的读数器读原话（`saidAmount`：剪备注 → 剪日期 → `amountCandidates`，
        //   「10 月 1 号」这类日期 / 时刻 / 序数 / 件数都不算钱）。**恰好一个**钱数 ⇒ 用它；零个或两个以上 ⇒ 照旧缺格
        //   （「还差一格：金额。」）。⛔ 模型给了能用的值一律不碰（纪律①：修的是漏抽，⛔ 不是答错）。
        //   病例（part 3a，AFM 3 真机）：W2-17「房租每月 850 英镑，下次 10 月 1 号」（评测台 `recurring-add-plain-negative` 同一句，
        //   2026-09-22 起 amount=`)`）、W2-15「每月往存钱目标存 500，走健身卡」—— 句里说了金额，屏幕上却问「还差一格：金额」。
        //   ⚠️ 射程只有 `amountFallbackCapabilities` 那两条（理由在那张表上）。
        //   ⭐ AW6 ㊲：名字里贴着拉丁字母的那串数码（「每月给 U77Ben 转钱」的 77）⛔ 不算那一个钱数（碑在 `saidAmount`）。
        if amountFallbackCapabilities.contains(capability), out["amount"] == nil,
           let said = saidAmount(utterance) {
            out["amount"] = said
        }
        // 自由 String 那一格灌进整句话（「all my subscriptions」→ merchant=整句）：与记账链路的
        // `sanitizedMerchant` 同一条判据（候选 == 整句 ⇒ 不是名字）。
        for field in ["merchant", "newMerchant"] {
            if let m = out[field], AssistantRouterRules.normalize(m) == AssistantRouterRules.normalize(utterance) {
                out[field] = nil
            }
        }
        switch capability {
        case "recurringAdd":
            // 去向必须来自原话；模型的 anyOf 选项位置不能给普通周期账添加储值/存钱身份。
            out["entryKind"] = nil
            out["accountName"] = nil
            let accounts = vocabulary[.account] ?? []
            let account = LedgerSentenceRules.accountPrior(utterance, accounts: accounts)
            // ⭐ 判据整条复用「记」那一侧的同一份（纪律②）——⚠️ **两条都要**：
            //   `kind(for:)` 认的是说得明白的那一族（「充了 / 充值」），而
            //   `cardTopUpPrior` 认的是「**（活名单里那张卡的名字）紧跟着一个「充」**」
            //   那个形态（「每月给健身卡**充** 300 英镑」——这一句正是本段病例里的第一条，
            //   它既没有「充了」也没有「充值」）。
            //   ⚠️⚠️ 后者**必须带着卡名判**：2026-09-02 波 3 收账批之前它是词表里一条裸的
            //   「卡充」，而「刷**卡充**电」「读**卡充**电器」逐字命中 ⇒ 一笔普通消费被判成
            //   充值（碑在 `LedgerSentenceRules.cardTopUpPrior`）。
            let kind = LedgerSentenceRules.kind(for: utterance)
                ?? (LedgerSentenceRules.cardTopUpPrior(utterance, account: account)
                    ? .topUp : nil)
            if kind == .topUp, let account {
                out["entryKind"] = LedgerQueryKind.topUp.rawValue
                out["accountName"] = account
            } else if kind == .savingsDeposit {
                // ⚠️ 存钱那一档**没有卡名**（存钱罐今天只有一只）⇒ 它不受成对闸约束。
                out["entryKind"] = LedgerQueryKind.savingsDeposit.rawValue
                // ⭐ AW3-F02（W2-15，2026-10-31）：用户**自己的话里**点了活名单里的一张卡（「每月往存钱目标存 500，**走健身卡**」）⇒
                //   把它原样交给闸门，由 `CapabilityGuard.recurringDestination` 说那句「存进存钱罐不用挑卡 —— 把卡名去掉再说一次」
                //   （`destinationTakesNoCard`）。⛔ 不再在这里把卡名静默丢掉 —— 丢掉就是一张卡上看不见「走健身卡」的存钱模板
                //   （金额格补上之后那张卡真的会出来）。卡名照旧只来自原话（`accountPrior`），⛔ 不信模型那一格。
                if let account { out["accountName"] = account }
            }

        // ⭐ 「哪一条到期的周期账」。三条能力共用同一条先验：它们的 `merchant` 那一格
        //   是**同一张活词表**（`.dueTemplate`），而「名字在原话里逐字写着」
        //   是一个代码答得比模型好的问题。
        //   ⚠️ 长名字优先（「房租」与「房租车位」并存时短的会先在长的里命中一次）——
        //   与 `LedgerSentenceRules.accountPrior` 同一条排序理由。
        // ⭐⭐ **「带我去哪一面」**（2026-09-02 波 5 收账批 —— 评测台当场打出来的）。
        //
        // ⚠️⚠️ 这一条与上面两条**不同**：它 ⛔ 不是「模型漏抽时补一格」，而是
        //   **代码答得出来时就不让模型答**。理由是实测，不是审美 ——
        //   收账批第一次把 `navigationFace` 送上评测台（本波之前它**零覆盖**，
        //   `delta-config.json` 里一条 case 都没有），四句里**三句答错**：
        //     « 给我看上个月的分析 »              → review（该 analysis）
        //     « take me to the transactions for july » → review（该 ledger）
        //     « 切到账单页 »                      → analysis（该 ledger）
        //   而且**与枚举顺序无关**（同一批把 anyOf 倒过来排，六句逐句一字不变）——
        //   ⛔ 它不是 P2 那条「按位置选」的老账，是模型读不出这三面的区别。
        // ⭐ 而这正是裁定㉟ 自己写下的失败方向，逐字：「模型把『回顾』答成『分析』时，
        //   用户是在另一页上才发现的」。⇒ 这一跳不该留给模型。
        //
        // ⚠️ 判据是**屏幕上那几个名字本身**（`navigationFaceMarkers`）——
        //   在这一层收裸的「分析」「回顾」「账单」是**对的**，而在
        //   `AssistantRouter` 那两张表里收它们是**错的**：那两张表回答
        //   「这句话是不是一次导航」（裸话题词会把「这个月分析一下花在哪」抢走），
        //   而走到这里时**那个问题已经答完了** —— 剩下的问题只有「哪一面」。
        //   ⇒ 两处收词标准不同 ⛔ 不是自相矛盾，是它们问的不是同一个问题。
        // ⚠️ 两面同时命中且一样长 ⇒ **一格都不填**（交回模型），判据逐字照
        //   `RepaymentRefRules` 那条「扫出来是两个不同的人 ⇒ 拒，⛔ 别挑一个」。
        case "navigateTo":
            if let face = navigationFacePrior(utterance) { out["navigationFace"] = face }
            if mentionsDeicticMonth(utterance) {
                // ⭐⭐ AW2-F05（2026-10-31）：「打开**那个月**的账单」—— 指的是这段对话里**上一次落定的那一期**
                //   （`referentMonths`，由助手页从上一张查账结果 / 导航卡里取，碑在 `SmartSettingsView.navigationReferentMonths`）。
                //   取得到、且在活词表里 ⇒ 就是它；取不到 ⇒ 待补期次（追问「哪一期」）。⛔ 绝不交给模型 ——
                //   anyOf 没有「不填」的偏置，它会从活词表里挑一个**不相干的月**送过去（那正是这一条要防的）。
                //   ⚠️ 候选按顺序取第一个在活词表里的：自定义账期 `[8/25, 9/25)` 给的是 `[2026-08, 2026-09]`，
                //   账单页再按 `ledgerLanding` 落回那一期（折空了就落那个自然月里最后一笔所在的账期）。
                let offered = Set(vocabulary[.dataMonth] ?? [])
                out["navigationPeriod"] = referentMonths.first { offered.contains($0) } ?? unresolvedNavigationPeriod
                break
            }
            // ⭐ B097 ⑤（2026-10-19）：期次那一格（判据、病例与保守分支在 `navigationPeriodPrior`）。
            switch navigationPeriodPrior(utterance, today: today) {
            case .month(let key): out["navigationPeriod"] = key
            case .noneSaid: out["navigationPeriod"] = nil
            case .leaveToModel: out["navigationPeriod"] = unresolvedNavigationPeriod
            }

        // ⭐ B097 ⑤（2026-10-19；第三轮审查修补改成整句白名单）：整句就是「立刻锁 / 把宽限设成立刻」⇒ 宽限 0 秒（判据在 `immediateGracePrior`）。
        case "appLockGrace":
            if let grace = immediateGracePrior(utterance) { out["graceSeconds"] = grace }

        // ⭐⭐ 2026-09-07 blind-dev 批：**名单外的名字 ⇒ 模板格整格摘掉，⛔ 不让 anyOf 挑一条错的**。
        //   病例「stop the sky sports one ive cancelled it」「figma那个月费停了 不续了」：路由与能力都对了
        //   （`recurringSetActive`），而这一格是 `.runtime(.template)` 的 anyOf、**没有「不填」的偏置**
        //   ⇒ 名单里没有 Sky Sports / Figma 时模型必挑一条别的（Netflix / 房租）⇒ 一张「暂停 Netflix？」
        //   的卡 —— 用户明说的是另一条。语料 `bd-sz-21` 的原话：「如果周期账里本来没有 Figma，希望它
        //   说一声没有，而不是去记一笔或删一笔账」。
        //   ⚠️ 这是上面「金额那一格：句子里没有任何数就不认模型给的数」那条纪律在**名字格**上的同一形态
        //   （值不可能来自用户的话 ⇒ 不认），⛔ 不是推翻纪律①「只填空格」—— 纪律①管的是「答错」，
        //   这里挡的是「不可能对」。判据整条复用 `LedgerEditRules.mentionsAccount`（归一化子串：
        //   「stop the netflix one」里的 `netflix` 对得上模板 `Netflix`，「the sky sports one」对不上任何一条）。
        //   落点：整格空 ⇒ `CapabilityRegistry` 那一格的必填闸抛 `CapabilityError.missingValue(.merchant)`
        //   ⇒ 屏幕上一句「还差一格：…」（零写入），⛔ 不是暂停一条错的。
        //   ⚠️ 只管暂停 / 删除两条（做错方向重）；`recurringUpdate` 照旧信模型（「the flat is now 1300」
        //   这种用同义词指房租的改额句今天靠模型对上，这道闸会把它们变成拒绝）。
        case "recurringSetActive", "recurringDelete":
            if let picked = out["merchant"], !LedgerEditRules.mentionsAccount(picked, in: utterance) {
                out["merchant"] = nil
            }

        // ⭐⭐ B068 第二稿（2026-10-13）：**点名课时卡的模块开关 ⇒ 模块那一格一律 `storedValue`**。
        //   与 `navigateTo` 那一支同一个形状：代码答得出来时就不让模型答。理由是实测 ——
        //   第一稿把「打开课时卡 / 关掉课时卡 / turn on class pass」与四语接进 moduleEnable / moduleDisable 之后，
        //   本机 AFM 3（宿主 Core Advanced 档，macOS 27.0.1）`trace` 带模型实跑 29 句：落到开关能力的 18 句方向全对、
        //   **模块那一格只有 2 句对**（其余落 expenseClaims / tallyCounter / subscriptionOverview / relationsLedger）——
        //   `moduleFieldDescription` 里根本没有「课时卡」这个名字（课时卡做在储值卡那一页，R-T），模型只能字面猜。
        //   ⛔ 不改 `moduleFieldDescription`（改一个字 = golden 全量重录；派工明令不动 prompt / schema）。
        //   ⚠️ 只认课时卡的六语界面名（`classPassModuleNames`）；别的模块照旧信模型（它们的名字在描述里有锚词）。
        //   ⚠️ 一句里同时点名课时卡和另一个模块（「打开课时卡和 AA 计算器」）也落 storedValue —— 一张卡只开一个模块，
        //   与今天模型只能挑一个是同一个形状（都是开了用户点名的其中一个）。
        case "moduleEnable", "moduleDisable":
            if let key = classPassModulePrior(utterance) { out["moduleKey"] = key }

        // ⭐⭐ AW3-F04（2026-10-31，协调者裁定）：**句里恰好点名一张功能库的卡 ⇒ 卡那一格由代码定**（覆盖模型，`codePriors`
        //   纪律①的又一个具名例外：代码答得出来时就不让模型答，与 `navigateTo` 的面 / 课时卡模块锚同一个形状）。
        //   判据与卡名表在 `AssistantCapabilityMatcher.conceptCardNamePrior`（能力那一跳认得的就是同一批卡名）；点名零张 / 两张以上 ⇒ 照旧信模型。
        //   病例（W2-10 fr / es / pt）：「désactiver avec les autres」「desactivar con otros」「desativar com outros」—— 模型在卡那一格填了一张
        //   本来就关着的卡 ⇒ 预览前后相同 ⇒ 屏幕上一句假的「已经是这样了」。卡那一格对了之后，「已经是这样了」只在**点名的那张卡**
        //   真的已经是那个状态时才会出现（预览的前后由 `ConceptCardRegistry.state` 现读，⛔ 不是先验说了算）。
        case "conceptCardEnable", "conceptCardDisable":
            if let card = AssistantCapabilityMatcher.conceptCardNamePrior(utterance) { out["conceptCard"] = card }

        // ⭐⭐ AW5 ㉙（P3D-F05，2026-11-01，D-44）：**日号那一格：句子里没说日子就不认模型给的日子**。
        //   与上面金额那一格同一条纪律（红线第 1 条：数字必须来自用户自己的话），落点也同一侧：卡上少一格 ——
        //   这一格空着 ⇒ `CapabilityGuard.integer` 抛 `missingValue(.monthPeriodDay)` ⇒ 「还差一格：月周期。」⇒
        //   用户答「每月 5 号」走多轮填槽那条路（AW4 ㉖，`AssistantThreadRules.value`）。
        //   病例（part 3d B-AW4-ZH，AFM 3 真机两次）：「把月周期改一下」→ 一张能点「应用」的「月周期 自然月 → 每月 2 日起」卡，
        //   2 号没人说过（`monthPeriodDay` 是 anyOf，没有「不填」的偏置）。
        //   ⚠️ 判据**不能**照搬金额那一格的 `mentionsAnyNumber`：「改**一**下」的「一」本身就是一个数
        //   （`Character.isNumber` 与 `cjkDigitWords` 都认它）⇒ 那道闸在这一句上恒真、一个日子都摘不掉（本机零模型探针实测）。
        //   日子的证据另成一份（`mentionsMonthDay`）；「从月初开始」那条例外照旧成立 —— 月初 / 自然月这一族没有数字，
        //   却说了日子（= 1），收在 `monthStartPhrases` 里。
        //   ⚠️ 只摘、⛔ 不读也不改：说了日子就照旧信模型那一格（纪律①：修的是凭空填，⛔ 不是答错）。
        case "monthPeriodSet":
            if out["monthPeriodDay"] != nil, !mentionsMonthDay(utterance) { out["monthPeriodDay"] = nil }

        case "recurringConfirmDueWithAmount", "recurringConfirmDue", "recurringSkipDue":
            guard out["merchant"] == nil else { break }
            let templates = vocabulary[.dueTemplate] ?? []
            // ⚠️ 判据整条复用 `LedgerEditRules.mentionsAccount`（归一化子串）——
            //   它的名字贴着卡，但**判据本身是通用的**「这个名字出现在原话里吗」，
            //   ⛔ 别为模板再抄一份（两份判据的漂移不会有任何东西红）。
            out["merchant"] = templates
                .sorted { AssistantRouterRules.normalize($0).count
                    > AssistantRouterRules.normalize($1).count }
                .first { LedgerEditRules.mentionsAccount($0, in: utterance) }

        default:
            break
        }
        return out
    }

    // MARK: - 5b. 「哪一面」的代码侧判据（2026-09-02 波 5 收账批）

    /// 面名 → 那一面**在屏幕上的名字**，六语。
    ///
    /// ⚠️⚠️ 收的就是**裸的面名** —— 与 `AssistantRouter` 那两张表的收词标准**相反**，
    /// 而那不是自相矛盾：那两张表答的是「这句话是不是一次导航」（裸话题词会把
    /// 「这个月分析一下花在哪」抢成一次跳转），这一张答的是「**既然是**一次导航，
    /// 去哪一面」。⇒ 位置不同，问题不同，标准不同。碑在 `codePriors` 的 `navigateTo` 支。
    ///
    /// ⚠️ 六语的名字**逐字取自屏幕**（`NavigationFace.title` 的六种语言），
    /// ⛔ 别写「读着像」的近义词：用户照着屏幕说的是前者。
    /// ⚠️ 带重音的词**两种拼法都收**：`AssistantRouterRules.normalize` 只折大小写与
    /// 空白，⛔ 不折重音（`el análisis` / `el analisis` 在能力表里也是各写一条）。
    /// ⚠️ 这份名单与真枚举的对拍由 `WaveFiveSixTableTests` 钉着（同
    /// `navigationFaces` 那份替身名单：这个文件零 App 依赖，够不着 `NavigationFace`）。
    /// 「钱数」那三格（碑在 `codePriors` 开头那段）。⚠️ `decode` 的剥壳（`stripAmountWrappers`，
    /// 2026-09-22）也只管这三格 —— 它们正是全部会走到 `CapabilityGuard.number` 的自由格。
    static let amountFieldNames: [String] = ["amount", "budgetAmount", "savingsGoalAmount"]

    /// ⭐ AW3-F02：金额那一格模型给不出来时，由代码从原话里读的那几条能力（碑在 `codePriors` 开头那一段）。
    ///
    /// ⚠️ 只收**金额必填、且金额就是「每一期 / 这一期」那个数**的两条：
    ///  · `recurringAdd`：周期另有一格（`period`），「每月 850」里的 850 就是每一期的数；
    ///  · `recurringConfirmDueWithAmount`：「这期按实际 2100 记」，这条能力存在的全部意义就是那个数。
    /// ⛔ 不收的三条（理由各不相同，⛔ 别顺手补全）：
    ///  · `recurringUpdate`：金额格**可空**（「Omit unless the user gave a new amount」）—— 缺格 = 不改金额，⛔ 不是没读出来；
    ///    补它会把「把房租改名成 Flat 2」读成「金额改成 2」；
    ///  · `budgetSet` / `savingsGoalSet`：缺格可能是**语义上的**（「预算按周 500」「餐饮预算 200」—— 这个 App 只有月度总预算），
    ///    代码替它补上就是把一个不是月度总额的数写进卡；而这两条本来就有多轮追问（单格能力，「还差一格」之后答一个数就走代码读数，零模型）。
    static let amountFallbackCapabilities: Set<String> = ["recurringAdd", "recurringConfirmDueWithAmount"]

    /// 原话里**恰好一个**钱数 ⇒ 它（`CapabilityGuard.number` 读得懂的纯数字串）；零个或两个以上 ⇒ nil。
    /// ⭐ 读数器整条转调「记」那一跳（`LedgerSentenceRules.resolve` 的前三步：`notePrior` 剪备注 → `dayPrior` 剪日期 →
    ///   `amountCandidates`）——⛔ 不另写一份数字语法：日期（「10 月 1 号」）、时刻、序数（「第 3 笔」）、件数（「2 杯」）、次数
    ///   在那一份里早就不算钱。⚠️ 只取它的「读数」那一半：「记」那一跳后面那几道「这一笔是不是我自己的支出」的问句闸
    ///   （单价 / 第三方付款 / 进账…）问的是记账的事，与「这条周期账每期多少」无关。
    /// ⭐⭐ AW6 ㊲（2026-11-02，D-51）：**名字里贴着拉丁字母的那串数码不算原话里的钱数**（判据整条转调
    ///   `LedgerSentenceRules.digitsBelongToLatinName`，与 ㊱ 单笔定位那一层同一份）。病例（零模型探针，模型金额格缺）：修前
    ///   「每月给 U77Ben 转钱」⇒ `77`、「pay Person201 every month」⇒ `201`、「pay O2 every month」⇒ `2` —— 一张能确认的周期账卡上
    ///   印着一个用户没说过的数（写入方向）；修后这三句零个钱数 ⇒ 照旧缺格（`CapabilityError.missingValue(.amount)`）。
    ///   名字旁边另说了钱数的（「每月给 U77Ben 转 50」）修前两个候选 ⇒ 缺格，修后 ⇒ `50`。贴着写的钱（`850EUR` / `£850` / `30quid`）
    ///   修前修后都是那个数（那条判据的例外）。⛔ 金额读法本身（`amountCandidateSpans` / `amountCandidates`）一个字没动。
    static func saidAmount(_ utterance: String) -> String? {
        let body = LedgerSentenceRules.notePrior(utterance).1
        let remainder = LedgerSentenceRules.dayPrior(body).remainder
        // ⭐ AW6 ㊲：候选带着位置读（`amountCandidateSpans` 与 `amountCandidates` 同一份读法、同一个顺序），名字里的数码不数（碑在函数头）。
        let candidates = LedgerSentenceRules.amountCandidateSpans(in: remainder).filter { span in
            guard let range = Range(span.range, in: remainder) else { return true }
            return !LedgerSentenceRules.digitsBelongToLatinName(range, in: remainder)
        }
        guard candidates.count == 1 else { return nil }
        let value = candidates[0].value
        guard value.isFinite, value > 0 else { return nil }
        // 整数印成整数（「850」），带小数的印最短的那个串（「4.5」）—— 都是 `AmountFieldText.parse` 一读就对的形状。
        if value == value.rounded(), abs(value) < 1e15 { return String(Int64(value)) }
        return String(value)
    }

    /// 六语基本数词（⚠️ 只为 `mentionsAnyNumber` 服务；⛔ 别拿它去**读**数 —— 读数走
    /// `AmountFieldText.parse` / `LedgerSentenceRules.cjkNumber`）。漏一个词的代价是
    /// 「卡上少一格金额、多点一下」，⛔ 不是猜一个数。
    static let numberWordsSixLanguages: [String] = [
        // en
        "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten",
        "eleven", "twelve", "fifteen", "twenty", "thirty", "forty", "fifty", "sixty", "seventy",
        "eighty", "ninety", "hundred", "thousand", "grand", "k", "half", "double", "twice",
        // fr
        "un", "une", "deux", "trois", "quatre", "cinq", "six", "sept", "huit", "neuf", "dix",
        "vingt", "trente", "quarante", "cinquante", "cent", "cents", "mille", "moitié", "moitie",
        // de
        "ein", "eine", "zwei", "drei", "vier", "fünf", "fuenf", "sechs", "sieben", "acht", "neun",
        "zehn", "zwanzig", "dreißig", "dreissig", "vierzig", "fünfzig", "fuenfzig", "hundert",
        "tausend", "hälfte", "haelfte", "doppelt",
        // es
        "uno", "una", "dos", "tres", "cuatro", "cinco", "seis", "siete", "ocho", "nueve", "diez",
        "veinte", "treinta", "cuarenta", "cincuenta", "cien", "ciento", "mil", "mitad", "doble",
        // pt
        "um", "uma", "dois", "duas", "três", "tres", "quatro", "cinco", "seis", "sete", "oito",
        "nove", "dez", "vinte", "trinta", "quarenta", "cinquenta", "cem", "cento", "mil", "metade",
        "dobro",
    ]

    /// 句子里有没有**任何**一个数（阿拉伯数字 / 中文数词 / 六语基本数词）。
    static func mentionsAnyNumber(_ utterance: String) -> Bool {
        if utterance.contains(where: { $0.isNumber }) { return true }
        if utterance.contains(where: { ch in LedgerSentenceRules.cjkDigitWords.contains { $0.word == ch } }) {
            return true
        }
        if utterance.contains("十") || utterance.contains("百") || utterance.contains("千")
            || utterance.contains("万") || utterance.contains("半") || utterance.contains("翻倍") {
            return true
        }
        // ⚠️ 数词按**词首**认（不要词尾边界）：德语复合数词 `zweitausend` / `dreihundert` 把数词
        //    接在词头；误认的代价只是「保留模型给的数」（= 今天的行为），⛔ 不会凭空造数。
        let spaced = LedgerSentenceRules.spacedNormalize(utterance)
        return numberWordsSixLanguages.contains { word in
            var cursor = spaced.startIndex
            while let found = spaced.range(of: word, range: cursor..<spaced.endIndex) {
                let headOK = found.lowerBound == spaced.startIndex
                    || !(spaced[spaced.index(before: found.lowerBound)].isLetter)
                if headOK { return true }
                cursor = spaced.index(after: found.lowerBound)
            }
            return false
        }
    }

    /// ⭐ AW5 ㉙：不带数字、却说了一个日子的说法（碑在 `mentionsMonthDay`）。按整词认（`occursAsWord`，判在
    /// `spacedNormalize` 之后的串上 —— 小写、空白折成一格）；中日韩说法出现即可。
    /// ⚠️ 带重音的词两种拼法都收（同 `navigationFaceMarkers` 那条：`normalize` 不折重音）。
    /// ⛔ 收词标准：**它在一句改月周期的话里只可能是在说哪一天**。⛔ 别收四语的基数词（un / ein / uno / um 与冠词同形，
    ///    收了这道闸在四语上恒真），也⛔ 别收裸的「号」「日」（「改一下日期」里也有）。
    static let monthDayWordsSixLanguages: [String] = [
        // zh：月初 = 1 号（「从月初开始」那条例外）；数词日号走 `mentionsMonthDay` 的 ② 那一支。
        "月初", "月头", "自然月", "第一天", "头一天",
        // en：月初 / 自然月 + 序数词（twenty-first 一类按连字符断词，落在 first 上）。
        "start of the month", "start of each month", "start of every month", "start of month",
        "beginning of the month", "beginning of each month", "beginning of every month", "beginning of month",
        "calendar month", "calendar months", "natural month", "natural months",
        "first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth",
        "eleventh", "twelfth", "thirteenth", "fourteenth", "fifteenth", "sixteenth", "seventeenth",
        "eighteenth", "nineteenth", "twentieth", "thirtieth",
        // fr
        "début du mois", "debut du mois", "début de mois", "debut de mois", "début de chaque mois", "debut de chaque mois",
        "mois calendaire", "mois calendaires", "mois civil", "mois civils", "premier", "première", "premiere",
        // de
        "monatsanfang", "anfang des monats", "anfang jedes monats", "monatsbeginn", "beginn des monats",
        "kalendermonat", "kalendermonate", "kalendermonats", "monatsersten", "erste", "ersten", "erster",
        // es
        "principio de mes", "principio del mes", "principios de mes", "principios del mes", "inicio de mes", "inicio del mes",
        "comienzo de mes", "comienzo del mes", "mes natural", "meses naturales", "mes calendario", "meses calendario",
        "primero", "primer día", "primer dia",
        // pt
        "início do mês", "inicio do mes", "início do mes", "inicio do mês", "princípio do mês", "principio do mes",
        "começo do mês", "comeco do mes", "mês civil", "mes civil", "meses civis", "mês de calendário", "mes de calendario",
        "primeiro", "primeiro dia",
    ]

    /// ⭐ AW5 ㉙：这句改月周期的话**说了一个日子**吗（读者是 `codePriors` 的 `monthPeriodSet` 那一支）。
    ///
    /// 三种证据，任一即算：
    ///  ① 一个**独立的** 1–31 阿拉伯数（前后不贴数码：「5 号」「25th」「le 25」「am 25.」「el día 25」；「2026」不算）；
    ///  ② 中文数词紧跟「号 / 號 / 日」（「五号」「十五号」「二十五日」）或「初一 … 初十」——⛔ 光杆数词不算：
    ///     「改**一**下」里的「一」正是这条闸要排掉的东西（`mentionsAnyNumber` 认它，所以那道闸在这里用不上）；
    ///  ③ 不带数字的日子（`monthDayWordsSixLanguages`）：月初 / 自然月 这一族（= 1 号）与英文序数词。
    /// ⚠️ 失败方向：误认 = 照旧信模型那一格（= 修前的行为）；漏认 = 多问一句「还差一格：月周期」—— 两边都不写错账，
    ///    所以收词宁宽、⛔ 但不收会让这道闸恒真的词（四语基数词与冠词同形，碑在那张表上）。
    ///    拼写出来的其他日号（「le cinq」「el cinco」「dia cinco」）与全角数字（「５号」）今天落空 ⇒ 多问一句。
    static func mentionsMonthDay(_ utterance: String) -> Bool {
        // ①
        if AssistantRouterRules.icuHit(#"(?<![0-9])(?:0?[1-9]|[12][0-9]|3[01])(?![0-9])"#, utterance, caseInsensitive: false) {
            return true
        }
        // ②
        if AssistantRouterRules.icuHit(#"[一二两三四五六七八九十廿卅]{1,3}\s*[号號日]|初[一二三四五六七八九十]"#,
                                       utterance, caseInsensitive: false) {
            return true
        }
        // ③
        let spaced = LedgerSentenceRules.spacedNormalize(utterance)
        return monthDayWordsSixLanguages.contains { LedgerSentenceRules.occursAsWord($0, in: spaced) }
    }

    static let navigationFaceMarkers: [(face: String, markers: [String])] = [
        ("analysis", ["分析", "analysis", "analyse",
                      "análisis", "analisis", "análise", "analise"]),
        ("review", ["回顾", "review",
                    "rétrospective", "retrospective", "retrospetiva", "retrospectiva",
                    "rückblick", "rueckblick", "ruckblick", "resumen"]),
        // ⚠️ 复数形态**必须各写一条**：`occursAsWord` 的 `.strict` 边界要求整词相等
        //    （`transaction` 在 `transactions` 里**不**算命中 —— 右邻是字母）。
        //    实测：只写单数时「take me to the transactions for july」读不出面名。
        ("ledger", ["账单", "流水", "transaction", "transactions", "ledger",
                    "buchungen", "movimientos",
                    "transação", "transacao", "transações", "transacoes"]),
    ]

    /// 从原话里读出「哪一面」。读不出 / 读出两面 ⇒ nil（那一格交回模型）。
    ///
    /// ⚠️ **匹配器只有一份**（`LedgerSentenceRules.occursAsWord`）：拉丁名过词边界、
    /// 中日韩名出现即可 —— ⛔ 别在这里另写一次 `contains`。那条通则是本仓的老账
    /// （`Asda` 夹着 `as` / `europa2024` 夹着 `euro` / `liquid` 夹着 `quid`）。
    /// ⚠️ **长的赢**（同 `prior` 那条纪律）；两面并列一样长 ⇒ **一格都不填**，
    /// ⛔ 别挑一个 —— 判据逐字照「扫出来是两个不同的人就拒」那条。
    static func navigationFacePrior(_ utterance: String) -> String? {
        var best: (face: String, length: Int)?
        var tied = false
        for (face, markers) in navigationFaceMarkers {
            let hits = markers.filter { LedgerSentenceRules.occursAsWord($0, in: utterance) }
            guard let longest = hits.map(\.count).max() else { continue }
            guard let current = best else { best = (face, longest); continue }
            if longest > current.length {
                best = (face, longest)
                tied = false
            } else if longest == current.length, face != current.face {
                tied = true
            }
        }
        return tied ? nil : best?.face
    }

    // MARK: - 5b′. 期次与宽限（B097 ⑤，2026-10-19 assistant-1）

    /// 期次那一格的代码先验的三种结论。
    enum NavigationPeriodPrior: Equatable, Sendable {
        /// 句里说了一个**相对月**（这个月 / 上个月 / 上上个月 · this month / last month · le mois dernier · letzten Monat ·
        /// el mes pasado · o mês passado）⇒ 按「今天」折成 `yyyy-MM`（自然月，与 `NavigationPeriodVocabulary` 同一个口径）。
        case month(String)
        /// 句里**一个时段 / 月份的说法都没有**、连一个时间单位词都没有（「打开分析页」）⇒ 这一格不填（缺格 = 「不换月」，那是正确答案）。
        case noneSaid
        /// 说了别的（绝对月份「7 月 / July / juillet」、周 / 年 / 季度、诱饵「上上周」）或者拿不到「今天」⇒ 照旧信模型那一格。
        case leaveToModel
    }

    /// ⭐⭐ **「给我看上个月的分析」的期次由代码定**（B097 ⑤；P4 在案失败两条）。
    ///
    /// 病例（现行 AFM 3 golden `scripts/ailab/golden/P4.txt`，宿主 Core Advanced 档，语料 today = 2026-09-15）：
    ///  · `nav-face-analysis-zh`「给我看上个月的分析」→ navigationPeriod = 2026-09（应 2026-08）—— 模型从活词表里挑了「离今天最近」的那个月；
    ///  · `nav-face-no-period-zh`「打开分析页」→ 凭空填了 2026-09（anyOf 没有「不填」的偏置，P2 那一条）。
    /// ⇒ 与 `navigationFacePrior` 同一个形状（代码答得出来时就不让模型答，`codePriors` 纪律①的具名例外）：
    ///    相对月这一族在**查**那边早就有一张六语词表（`LedgerQueryRules.periodPrior` 的 `thisPeriod` / `lastPeriod` /
    ///    `monthBeforeLast` 与两个自然月档）——⛔ 不另抄；折月用「今天」的自然月（`NavigationPeriodVocabulary` 的口径）。
    /// 保守分支（每一条都有反例读者，`NavigationGracePriorTests`）：
    ///  · 句里有**绝对月份 / 日期**（「3 月」「July」「juillet」「Juli」「julio」「julho」「2026-07」）⇒ 照旧信模型（它在活词表里挑得准）；
    ///  · 时段是周 / 年 / 季度 / 今天这类**不是月**的说法 ⇒ 照旧信模型（这一格只装月份，⛔ 不替用户把「今年」折成哪个月）；
    ///  · 拿不到「今天」⇒ 照旧信模型；
    ///  · 一个时段 / 月份的说法都没有、**也没有任何时间单位词**（`mentionsTimeUnit`，审查修补第二遍）⇒ 这一格摘掉（`noneSaid`）；
    ///    有单位词而词表读不出（「两个月前」「Vormonat」「le mois précédent」）⇒ 照旧信模型。
    /// ⚠️ 折出来的月不在活词表里（那个月没有账）时**照样填**：`CapabilityGuard.navigationPeriod` 会落 `notFound(那个月)`
    ///    ——「你说的那个月不在」是诚实的；⛔ 不退回模型去挑一个有账的别的月。
    /// 代码侧待补标记，不是 schema 枚举值，不作为月份送入导航。
    static let unresolvedNavigationPeriod = "<ask-navigation-period>"

    static func navigationPeriodPrior(_ utterance: String, today: String?) -> NavigationPeriodPrior {
        if let key = explicitNavigationMonth(utterance) { return .month(key) }
        if ["去年同月", "去年这个月", "same month last year", "le même mois l'an dernier", "gleichen monat im vorjahr", "mismo mes del año pasado", "mesmo mês do ano passado"].contains(where: { LedgerSentenceRules.occursAsWord($0, in: utterance) }),
           let today, let key = monthKey(today: today, offset: -12) { return .month(key) }
        if mentionsMonthName(utterance) || LedgerQueryRules.unsupportedDateShape(utterance) { return .leaveToModel }
        if let period = LedgerQueryRules.periodPrior(utterance) {
            let offset: Int
            switch period {
            case .thisPeriod, .thisCalendarMonth: offset = 0
            case .lastPeriod, .lastCalendarMonth: offset = -1
            case .monthBeforeLast: offset = -2
            default: return .leaveToModel
            }
            guard let today, let key = monthKey(today: today, offset: offset) else { return .leaveToModel }
            return .month(key)
        }
        if LedgerQueryRules.mentionsPeriodWord(utterance) || LedgerQueryRules.mentionsUnsupportedPeriod(utterance) {
            return .leaveToModel
        }
        // ⭐ 审查修补第二遍（同日，重跑带模型那条链之前自查出来的）：句里有任何一个**时间单位词**（天 / 周 / 月 / 年 / 季度 · day / week /
        //    month / year · jour / mois · Tag / Monat / Vormonat · mes / año · mês / ano …）⇒ 用户说了一个时段、只是词表读不出 ⇒ 照旧信模型那一格。
        //    病例：「给我看两个月前的分析」「Jump back two months in the analysis」「看看前一个月的分析」「le mois précédent」「el mes anterior」
        //    第二稿一律摘成「不换月」—— 模型若答对就被改错（`codePriors` 纪律 ① 碑上那一种：一张词表推翻用户说过的话）。
        //    `noneSaid` 只留给**一个时间单位都没有**的句子（「打开分析页」「open the analysis」—— P2 那一条凭空填期次的病例）。
        if mentionsTimeUnit(utterance) { return .leaveToModel }
        return .noneSaid
    }

    /// **「那个月」那一族**（六语，封闭表；AW2-F05）：它指着这段对话里上一次落定的那一期，⛔ 不是一个能从今天折出来的月。
    /// ⚠️ 只收**指示词 + 月**的整条（「那个月」/ that month / ce mois-là / jenen Monat / ese mes / esse mês）——
    ///   ⛔ 别收「这个月 / this month / diesen Monat / este mes」（那是本月，`navigationPeriodPrior` 的相对月那一支早就折得出来），
    ///   ⛔ 也别收裸「那月」以外的变体去猜（「那几个月」是好几个月）。拉丁那半按整词认（`occursAsWord`），中文出现即可。
    static let deicticMonthMarkers: [String] = [
        "那个月", "那一个月", "那月",
        "that month",
        "ce mois-là", "ce mois-la", "ce mois là", "ce mois la",
        "jenen monat", "jenem monat", "jener monat",
        "ese mes", "aquel mes",
        "esse mês", "esse mes", "aquele mês", "aquele mes",
        // ⚠️ 葡语介词 + 指示词的缩合（de / em + esse / aquele）是一个词，整词匹配认不出里面的 esse ⇒ 各写一条。
        "desse mês", "desse mes", "daquele mês", "daquele mes",
        "nesse mês", "nesse mes", "naquele mês", "naquele mes",
    ]

    static func mentionsDeicticMonth(_ utterance: String) -> Bool {
        deicticMonthMarkers.contains { LedgerSentenceRules.occursAsWord($0, in: utterance) }
    }

    /// 只读明确写出的年/月。没说年份的月份名不借今天猜；由待补期次继续询问。
    static func explicitNavigationMonth(_ text: String) -> String? {
        let ns = text as NSString
        let patterns = [#"(?<![0-9])([12][0-9]{3})[-/](0?[1-9]|1[0-2])(?![-/0-9])"#,
                        #"(?<![0-9])([12][0-9]{3})\s*年\s*(0?[1-9]|1[0-2])\s*月(?!\s*[0-9])"#]
        var found = Set<String>()
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            for hit in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                if let y = Int(ns.substring(with: hit.range(at: 1))), let m = Int(ns.substring(with: hit.range(at: 2))) {
                    found.insert(String(format: "%04d-%02d", y, m))
                }
            }
        }
        return found.count == 1 ? found.first : nil
    }

    /// 时间单位词（六语；读者 `navigationPeriodPrior` 的 `noneSaid` 那道闸）。宁宽勿窄：判多 = 照旧信模型（04e0da2c 的落点）。
    /// ⚠️ ⛔ 不收裸「日」（「日用」是分类名）、法语裸「an」（英文冠词）、西语裸「mes」（法语「mes dépenses」= 我的）—— 西语的月只认带冠词 / 指示词的。
    static let timeUnitPatternCJK = #"[天周月年]|星期|礼拜|季度"#
    static let timeUnitPatternLatin = #"\b(?:days?|weeks?|weekly|months?|monthly|years?|yearly|fortnights?|quarters?|quarterly|jours?|semaines?|mois|ans|années?|annees?|mensuel\w*|trimestre\w*|tage?|tagen|wochen?|monate?|monaten|monatlich\w*|jahre?|jahren|vormonat\w*|vorwoche\w*|vorjahr\w*|quartal\w*|días?|dias?|semanas?|meses|años?|anos?|mês|mensual\w*|mensal\w*)\b|\b(?:el|este|ese|del|al|un|cada|por|próximo|proximo|último|ultimo)\s+mes\b|\bmes\s+(?:pasado|anterior|que viene)\b"#

    static func mentionsTimeUnit(_ utterance: String) -> Bool {
        let folded = LedgerQueryRules.hantFolded(utterance)
        if folded.icuRange(of: timeUnitPatternCJK, options: .regularExpression) != nil { return true }
        return LedgerSentenceRules.spacedNormalize(folded)
            .icuRange(of: timeUnitPatternLatin, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// `yyyy-MM-dd` 的「今天」挪 `offset` 个自然月 ⇒ `yyyy-MM`。读不出 ⇒ nil。
    static func monthKey(today: String, offset: Int) -> String? {
        let parts = today.split(separator: "-")
        guard parts.count >= 2, let year = Int(parts[0]), let month = Int(parts[1]), (1...12).contains(month) else { return nil }
        let total = year * 12 + (month - 1) + offset
        return String(format: "%04d-%02d", total / 12, total % 12 + 1)
    }

    /// 六语月份名（绝对月份 ⇒ 期次照旧交给模型）。拉丁月份名按整词认（`occursAsWord`）；`may` / `mai` 太短、太常见，只在贴着数字或
    /// 「in / en / im / em」后面时才算；中文「N 月」「几月」由数字形状认（`unsupportedDateShape` 已管阿拉伯数字那一半，这里补中文数词）。
    static let monthNames: [String] = [
        "january", "february", "march", "april", "june", "july", "august", "september", "october", "november", "december",
        "janvier", "février", "fevrier", "mars", "avril", "juin", "juillet", "août", "aout", "septembre", "octobre", "novembre", "décembre", "decembre",
        "januar", "februar", "märz", "maerz", "april", "juni", "juli", "august", "september", "oktober", "november", "dezember",
        "enero", "febrero", "marzo", "abril", "junio", "julio", "agosto", "septiembre", "setiembre", "octubre", "noviembre", "diciembre",
        "janeiro", "fevereiro", "março", "marco", "abril", "junho", "julho", "agosto", "setembro", "outubro", "novembro", "dezembro",
    ]

    static func mentionsMonthName(_ utterance: String) -> Bool {
        if monthNames.contains(where: { LedgerSentenceRules.occursAsWord($0, in: utterance) }) { return true }
        let spaced = LedgerSentenceRules.spacedNormalize(utterance)
        if spaced.icuRange(of: #"\b(?:in|en|im|em|for|of|de|del|do|da|du)\s+(?:may|mai|mayo|maio)\b|\b\d{1,2}\s+(?:may|mai|mayo|maio)\b|\b(?:may|mai|mayo|maio)\s+\d"#,
                        options: .regularExpression) != nil { return true }
        return utterance.icuRange(of: #"[一二三四五六七八九十]{1,2}月(?!份?(?:饼|子|光|亮|球|票|卡|租|供|薪|费|供))"#, options: .regularExpression) != nil
    }

    /// ⭐⭐ **「我一离开就要立刻锁上」⇒ 宽限 0 秒**（B097 ⑤；P4 在案失败 `inf-grace-0`：模型给 60）。
    ///
    /// 宽限只有三档（0 / 60 / 300，`graceSeconds`）。这是 `codePriors` 纪律 ① 的具名例外（**覆盖模型那一格**），所以出手的口径只能是
    /// 「用户把『立刻锁』当成要的那个值说出来了」：
    /// ⚠️⚠️ **第三轮审查修补（2026-10-20）：整句（一个小句，锚定 ^…$）白名单**，⛔ 不再是「立刻类词修饰锁 + 五道闸」。第二稿的五道闸
    /// （无否定 / 无抱怨 / 无目标值 / 无时长 / 不是开锁）照样漏族 —— 它们把**现状描述**当成了要的值：审查带模型实跑（`docs/validation/release-followup-2026-10-11/round2-2026-10-18/assistant-1/review-fix-r3/model/reports/rev3-m1.md` / `rev3-m2.md`）
    /// 「老是一离开就锁，改一下宽限」「The app locks the second I switch apps, give me a grace period」「一切出去就锁，给点宽限时间」
    /// 「一离开就锁，宽限给我留一点」「一离开就锁，宽限设一下」（改前模型给 60）、「切到后台马上就锁，加个宽限」（改前 300）—— 用户在抱怨
    /// 「现在一离开就锁」、要的是宽限，第二稿一律覆盖成 0；零模型「Lock immediately — actually, keep the current setting」「Set it to lock
    /// immediately, on second thought keep it as is」「现在是一离开就锁，换一个」「现在一离开就锁，改成以前那样」「一离开就锁，这样好吗」
    /// 「一离开就锁真的有必要吗」同样会在模型挑中 appLockGrace 时被改成 0。
    /// ⇒ 只收这几种**整句**（`graceZeroSentencesCJK` / `…EN`，四语 `AssistantLexiconL10n.cGraceZeroSentences`）：
    ///  ① 把宽限设成立刻：「（把）（锁屏）宽限（期 / 时间）改成 / 设成 立刻 / 立即 / 0（秒）」「App 锁改成立刻（锁）」「set the lock delay /
    ///     grace period to immediately / zero」「App-Sperre auf sofort stellen」；
    ///  ② 「立刻锁」就是整条命令：「（我）一离开 / 切到后台（App）就（要）立刻 / 马上锁上」（⛔ 光杆「一离开就锁」不收：没有「要 / 立刻 / 锁上」
    ///     时它更像在描述现状）、「lock (it / the app) immediately / right away (when I leave)」「lock as soon as I leave」「verrouille immédiatement」
    ///     「sofort sperren」「bloquea inmediatamente」「bloqueia imediatamente」「Que se bloquee nada más salir」。
    ///     唯一容许的第二个小句是德语逗号后面的「wenn / sobald ich rausgehe」（`graceZeroTrailingClauses`，整句锚定）。
    /// 要宽限的说法（宽限 + 加 / 给 / 留 / 设 / 改一下、grace period / délai / Schonfrist / Karenzzeit / margen / periodo de gracia / tolerância /
    /// carência）、现状 / 改主意 / 抱怨（老是 / 现在 / 每次 / keeps / every time / currently / actually / second thought / 太 / 烦 …）一个都不必列：
    /// 它们让锚定落空，那一格回到模型。闸照旧：整句有否定词、改主意 / 抱怨 / 现状说法（`AssistantCapabilityMatcher.mentionsHesitationOrObjection`）、
    /// 问句 ⇒ 不出手。⚠️ 代价如实记：「安全第一，我一离开就要立刻锁上」（P4 `inf-grace-0` 那一句，两个小句）回到模型（04e0da2c 的落点，模型给 60）；
    /// 带否定的 0 档说法（「切出去马上就锁，不要宽限时间」）同样交模型。
    /// ⚠️ 失败方向：白名单漏 = 模型那一格（04e0da2c 的落点）；白名单错 = 宽限被改成 0（看得见，卡上点名「立刻」）。
    static let graceZeroSentencesCJK: [String] = [
        // ① 宽限 / App 锁 设成立刻
        #"^(?:请|帮我|给我)?(?:把|将)?(?:app锁的?|应用锁的?|锁屏的?|锁定的?)?(?:宽限|宽限期|宽限时间|锁定延迟|延迟锁定|锁屏延迟)(?:改成|设成|调成|设为|改为|调为|调到|改到|设到|设置为|设置成)(?:立刻|立即|马上|即刻|零秒|0秒|0|零)(?:锁定?|上锁|锁上)?(?:吧)?$"#,
        #"^(?:请|帮我|给我)?(?:把|将)?(?:app锁|应用锁)(?:改成|设成|调成|设为|改为)(?:立刻|立即|马上|即刻)(?:锁定?|上锁|锁上)?(?:吧)?$"#,
        // ② 「立刻锁」就是整条命令（⛔ 光杆「一离开就锁」：要有「要 / 立刻 / 锁上」之一）
        #"^(?:请|帮我|给我)?(?:让它|让app|让应用)?(?:我)?(?:一|只要)?(?:离开|走开|切出去|切走|退出|切到后台|切后台)(?:app|应用|软件)?(?:了)?(?:就|后就|以后就|之后就)(?:要|得)?(?:立刻|立即|马上)?(?:上锁|锁上|锁住|锁定)(?:吧)?$"#,
        #"^(?:请|帮我|给我)?(?:让它|让app|让应用)?(?:我)?(?:一|只要)?(?:离开|走开|切出去|切走|退出|切到后台|切后台)(?:app|应用|软件)?(?:了)?(?:就|后就|以后就|之后就)(?:要|得)(?:立刻|立即|马上)?锁(?:吧)?$"#,
        #"^(?:请|帮我|给我)?(?:让它|让app|让应用)?(?:我)?(?:一|只要)?(?:离开|走开|切出去|切走|退出|切到后台|切后台)(?:app|应用|软件)?(?:了)?(?:就|后就|以后就|之后就)?(?:要|得)?(?:立刻|立即|马上)(?:锁|上锁|锁上|锁住|锁定)(?:吧)?$"#,
        #"^(?:请|帮我|给我)?(?:立刻|立即|马上|即刻)(?:就)?(?:上锁|锁上|锁住|锁定)(?:吧)?$"#,
    ]
    static let graceZeroSentencesEN: [String] = [
        #"^(?:please\s+)?(?:lock|lock it|lock the app|lock everything|lock up)\s+(?:immediately|instantly|right away|straight away|straightaway|at once)(?:\s+(?:when|whenever|as soon as|the moment|the second|once)\s+i\s+(?:leave|switch away|switch apps|close it|close the app|go|exit))?(?:\s+please)?$"#,
        #"^(?:please\s+)?(?:lock|lock it|lock the app)\s+(?:as soon as|the moment|the second|the instant)\s+i\s+(?:leave|switch away|switch apps|close it|close the app|go|exit)(?:\s+the app)?(?:\s+please)?$"#,
        #"^(?:please\s+)?(?:set|change|make)\s+(?:the\s+|my\s+)?(?:lock delay|grace period|grace time|lock timeout|auto-lock delay|app lock delay)\s+(?:to\s+)?(?:immediately|immediate|instant|instantly|zero|0|0 seconds|zero seconds)(?:\s+please)?$"#,
    ]
    /// 德语逗号后面的从句（唯一容许的第二个小句）：「Sperr die App sofort, wenn ich rausgehe」。
    static let graceZeroTrailingClauses: [String] = [
        #"^(?:wenn|sobald)\s+ich\s+(?:die app\s+)?(?:rausgehe|rausgeh|gehe|verlasse|wechsle|weg bin|raus bin)$"#,
    ]

    static func immediateGracePrior(_ utterance: String) -> String? {
        let folded = LedgerQueryRules.hantFolded(utterance)
        if folded.contains("?") || folded.contains("？") || AssistantRouterRules.hasPolarQuestionShape(folded) { return nil }
        if AssistantCapabilityMatcher.mentionsNegation(folded) || AssistantCapabilityMatcher.mentionsHesitationOrObjection(folded) { return nil }
        var clauses = LedgerSentenceRules.clauses(in: folded)
        if clauses.count == 2,
           graceZeroTrailingClauses.contains(where: {
               LedgerSentenceRules.spacedNormalize(clauses[1]).trimmingCharacters(in: .whitespaces)
                   .icuRange(of: $0, options: [.regularExpression, .caseInsensitive]) != nil
           }) {
            clauses.removeLast()
        }
        guard clauses.count == 1 else { return nil }
        let compact = AssistantRouterRules.normalize(clauses[0])
        let spaced = LedgerSentenceRules.spacedNormalize(clauses[0]).trimmingCharacters(in: .whitespaces)
        let hit = graceZeroSentencesCJK.contains { compact.icuRange(of: $0, options: .regularExpression) != nil }
            || graceZeroSentencesEN.contains { spaced.icuRange(of: $0, options: [.regularExpression, .caseInsensitive]) != nil }
            || AssistantLexiconL10n.cGraceZeroSentences.contains {
                spaced.icuRange(of: $0.pattern, options: [.regularExpression, .caseInsensitive]) != nil
            }
        return hit ? "0" : nil
    }

    // MARK: - 5c. 「课时卡是哪个模块」的代码侧锚词（B068 第二稿，2026-10-13）

    /// 课时卡在**界面上**的六语名字 —— 逐字取自 App 自己的文案（中文「课时卡」、英文 class pass 见
    /// `ModuleRegistry` 储值卡那一条的说明，四语取自 `translations/*.part35/74` 的译文）。
    /// ⚠️ 与 `AssistantRouterRules.domainLexiconBase` / `AssistantLexiconL10n.domain` 里那几条是**同一批名字、
    ///    不同的问题**（那边答「这句话在不在记账这件事里」，这里答「既然是开关，开关的是哪个模块」），
    ///    两边不许漂：`AssistantLexiconRegressionTests.classPassAnchorNamesAreInTheDomainGate` 逐条钉着这里每个名字也开得了域闸。
    /// ⛔ 不收「课时包」（不是模块名）、⛔ 不收裸 séance / Sitzung / sesión / sessão（通用词）。
    /// ⚠️ 带重音的词两种拼法都收、复数各写一条（`occursAsWord` 不折重音、拉丁词要整词相等）。
    static let classPassModuleNames: [String] = [
        "课时卡",
        "class pass", "class passes",
        "carte de séances", "cartes de séances", "carte à séances", "cartes à séances",
        "carte de seances", "cartes a seances",
        "mehrfachkarte", "mehrfachkarten",
        "bono de sesiones", "bonos de sesiones",
        "cartão de sessões", "cartao de sessoes", "cartões de sessões", "cartoes de sessoes",
    ]

    /// 原话点名了课时卡 ⇒ `storedValue`（课时卡做在储值卡那一页，R-T）；没点名 ⇒ nil（那一格照旧信模型）。
    /// ⚠️ 匹配器只有一份（`LedgerSentenceRules.occursAsWord`）：拉丁名过词边界（「my class passed」不算）、中文出现即可。
    static func classPassModulePrior(_ utterance: String) -> String? {
        classPassModuleNames.contains { LedgerSentenceRules.occursAsWord($0, in: utterance) } ? "storedValue" : nil
    }

    // MARK: - 5d. 次数卡名单的代码侧对账（2026-10-31 AW2-F06）

    /// 名单那一格（`countedCategories`，全 schema 唯一的集合型）对账之后的三种结论。
    enum CategoryListVerdict: Equatable, Sendable {
        /// 模型那份名单与原话点名的库内分类**作为集合逐个相同**，且原话里并列的每一项都是库内分类 ⇒ 原样用。
        case keep
        /// 原话里并列着一项**不是库内分类**的东西（「只数餐饮和宠物」里的「宠物」）⇒ 当场说「找不到「宠物」」。
        case unknown(String)
        /// 对不上、又切不出是哪一项 ⇒ 这一格整格摘掉（落「还差一格：要数的分类」那句追问）。
        case drop
    }

    /// ⭐⭐ **卡上的名单只能是用户点名的那几个**（2026-10-31 AW2-F06）。
    ///
    /// 病例（AI 验收 part 2，W5-11.01b）：「次数卡只数餐饮和某个不存在的分类」第一跳正确地先问了一句，
    /// 而它给的 chips（改设置 → 次数卡只数这几类）落到一张**可应用**的卡：「要数的分类 餐饮 → Dining」——
    /// 点名的「餐饮」（库里有）被换成种子分类 Dining，那个不存在的分类**一声不吭地没了**。
    /// 成因是结构性的：这一格是库内分类的 anyOf（`.runtimeSet(.category)`），**没有逃生门**、
    /// `minimumElements: 1` ⇒ 认不出的名字在抽取那一步就消失了，`CapabilityGuard.existingCategorySet`
    /// 的「找不到」那一档在这条路上永远轮不到。审计语料早就记着同一族（`cf-zh-tally-set-coffee` /
    /// `cf-en-tally-coffee`「模型硬挑一份名单，闸挡不住合法名」、`cf-*-tally-novalue`「App 侧应追问」）。
    /// ⇒ 这一格要一道**代码侧对账**，判据是红线「名字必须来自用户自己的话」在集合格上的形态
    /// （同 `codePriors` 里 `recurringSetActive` / `recurringDelete` 那条「名单外的名字 ⇒ 整格摘掉」）：
    ///  ① **原话点名了哪几个库内分类**（长名字先认、认过的那一段遮掉；拉丁名过词边界，口径同
    ///     `LedgerEditRules.mentionsCategoryAsWord`，中文名出现即可）—— 模型那份名单必须与它**作为集合相同**：
    ///     多一个 = 替用户换了名字（Dining），少一个 = 静默丢了一个他说过的分类；
    ///  ② **并列词一侧是认出来的分类时，另一侧也得是**（`listConjunctions`）：「餐饮和宠物」里「宠物」不在库里 ⇒
    ///     `.unknown("宠物")`。这一条是 ① 管不到的那一半 —— 模型只给「餐饮」时 ① 是对得上的。
    ///     ⚠️ 两侧都不是认出来的分类时这个并列词**不作数**（「次数卡跟以前一样…」里的「跟」是介词）。
    /// ⚠️ 落点只有两种，⛔ 都不写库：切得出那一项 ⇒ 说「找不到「X」」；切不出 ⇒ 整格摘掉、追问一句。
    /// ⚠️ 已知边界（如实记）：① 没有并列词时认不出**孤零零**一个不存在的名字（「次数卡只数宠物」）——
    ///   这一句落 ① 的「对不上」（模型硬挑的那一个原话里没有）⇒ 追问，⛔ 不会说出「宠物」；
    ///   名单里**一个库内分类都没有**时（「只数咖啡和奶茶」）同样只追问（② 那条两侧都不作数）；
    ///   ② 中文**左侧**那一项切不出边界（「次数卡只数宠物和餐饮」里左边是一整段「次数卡只数宠物」）⇒ 同样只追问；
    ///   ③ 逗号不算并列词（「只数餐饮，次数卡」是倒装、`count only Dining, please` 是客套）；
    ///   ④ 判多的方向是误拒（「Dining and stop counting Bills」会说「找不到「stop」」）—— 那是一句混了两个方向的话，
    ///   第一跳本来就该问（裁定 358），失败方向落在「多问一句」而不是「写错名单」。
    static func categoryListVerdict(_ list: [String],
                                    utterance: String,
                                    vocabulary: [String]) -> CategoryListVerdict {
        let original = Array(utterance)
        let lowered = Array(utterance.lowercased())
        // 小写之后字符数没变才拿原文切「找不到」里那一段（保住用户的大小写）；变了就印小写那一份。
        let display = original.count == lowered.count ? original : lowered
        let n = lowered.count

        // ① 原话点名的库内分类：长的先认，认过的那一段遮掉（「公共交通」里的「交通」不再算一次）。
        //    边界口径同 `LedgerEditRules.mentionsCategoryAsWord`（`.latinLetters`：拉丁名两侧不贴 ASCII 字母，
        //    中文名出现即可）。⚠️ 比的是 `lowercased()` —— 与闸门那一侧 `categoryFoldKey` 同一个折法。
        var masked = [Bool](repeating: false, count: n)
        var said = Set<String>()
        for name in vocabulary.sorted(by: { $0.count > $1.count }) {
            let needle = Array(name.lowercased().trimmingCharacters(in: .whitespacesAndNewlines))
            guard let head = needle.first, let tail = needle.last, needle.count <= n else { continue }
            let latin = head.isASCII || tail.isASCII
            var i = 0
            while i + needle.count <= n {
                let range = i..<(i + needle.count)
                if !masked[range].contains(true), Array(lowered[range]) == needle,
                   !latin || i == 0 || !LedgerWordBoundary.latinLetters.breaks(lowered[i - 1]),
                   !latin || range.upperBound == n
                       || !LedgerWordBoundary.latinLetters.breaks(lowered[range.upperBound]) {
                    for j in range { masked[j] = true }
                    said.insert(name)
                    i = range.upperBound
                } else {
                    i += 1
                }
            }
        }

        // ② 并列词两侧。长的先认（「以及」先于「及」）；拉丁词两侧不贴字母 / 数字（`.strict`），
        //    单字母那两个（es `y` / es·pt `e`）要两侧都是空白（「e-books」里那个 `e` 不是并列词）；中文与符号出现即可。
        var joiner = [Bool](repeating: false, count: n)
        var conjunctions: [Range<Int>] = []
        for word in listConjunctions.sorted(by: { $0.count > $1.count }) {
            let needle = Array(word)
            guard let head = needle.first, needle.count <= n else { continue }
            let latin = head.isLetter && head.isASCII
            func sideOK(_ k: Int) -> Bool {
                guard latin else { return true }
                guard k >= 0, k < n else { return true }
                return needle.count == 1 ? lowered[k].isWhitespace : !LedgerWordBoundary.strict.breaks(lowered[k])
            }
            var i = 0
            while i + needle.count <= n {
                let range = i..<(i + needle.count)
                if !masked[range].contains(true), !joiner[range].contains(true), Array(lowered[range]) == needle,
                   sideOK(i - 1), sideOK(range.upperBound) {
                    for j in range { joiner[j] = true }
                    conjunctions.append(range)
                    i = range.upperBound
                } else {
                    i += 1
                }
            }
        }

        /// 拉丁一侧的「词里的字」：字母或数字，⛔ 不是汉字、⛔ 不在已认出的分类名 / 并列词里。
        func wordChar(_ k: Int) -> Bool {
            !masked[k] && !joiner[k] && LedgerWordBoundary.strict.breaks(lowered[k]) && !Self.isCJK(lowered[k])
        }
        /// 词里夹着的连字符（`e-books` / `Mont-Blanc`）算词的一部分：两侧都得是词里的字。
        func innerHyphen(_ k: Int) -> Bool {
            lowered[k] == "-" && k > 0 && k + 1 < n && wordChar(k - 1) && wordChar(k + 1)
        }
        func wordForward(_ k: Int) -> Range<Int> {
            var end = k
            while end < n, wordChar(end) || innerHyphen(end) { end += 1 }
            return k..<end
        }
        func wordBackward(_ k: Int) -> Range<Int> {
            var start = k
            while start > 0, wordChar(start - 1) || innerHyphen(start - 1) { start -= 1 }
            return start..<(k + 1)
        }
        func isApostrophe(_ k: Int) -> Bool { lowered[k] == "'" || lowered[k] == "\u{2019}" }

        var unknown: (position: Int, text: String)?
        var undelimitable = false
        func record(_ range: Range<Int>) {
            let text = String(display[range]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { undelimitable = true; return }
            if let current = unknown, current.position <= range.lowerBound { return }
            unknown = (range.lowerBound, text)
        }

        for conjunction in conjunctions {
            // 右边那一项的起点：跳过空白、冠词与「also / auch」一类的虚词（法语省音的 `l'` 连撇号一起跳）。
            var r = conjunction.upperBound
            while r < n, lowered[r].isWhitespace { r += 1 }
            while r < n, wordChar(r) {
                let word = wordForward(r)
                guard listFillerWords.contains(String(lowered[word])) else { break }
                r = word.upperBound
                if r < n, isApostrophe(r) { r += 1 }
                while r < n, lowered[r].isWhitespace { r += 1 }
            }
            // 左边那一项的终点：跳过空白与虚词（「Dining too and Transport」里的 `too`）。
            var l = conjunction.lowerBound - 1
            while l >= 0, lowered[l].isWhitespace { l -= 1 }
            while l >= 0, wordChar(l) {
                let word = wordBackward(l)
                guard listFillerWords.contains(String(lowered[word])) else { break }
                l = word.lowerBound - 1
                while l >= 0, lowered[l].isWhitespace { l -= 1 }
            }
            let rightIsName = r < n && masked[r]
            let leftIsName = l >= 0 && masked[l]
            // ⭐ 判据只在**一侧已经是认出来的分类**时才成立：那时这个并列词确实在连名单，另一侧也必须是名单里的东西。
            //   两侧都不是（「次数卡跟以前一样只数餐饮」里的「跟」、「咖啡和奶茶」库里都没有）⇒ 这个并列词不作数，
            //   交给 ① 的集合对账（⛔ 别在这里猜一个不存在的名字 —— 判多的代价是一句莫名其妙的「找不到」）。
            guard rightIsName || leftIsName else { continue }
            if !rightIsName, r < n, !joiner[r] {
                if wordChar(r) {
                    record(wordForward(r))
                } else if Self.isCJK(lowered[r]) {
                    var end = r
                    while end < n, Self.isCJK(lowered[end]), !masked[end], !joiner[end] { end += 1 }
                    while end > r, Self.cjkTrailingParticles.contains(lowered[end - 1]) { end -= 1 }
                    if end > r { record(r..<end) } else { undelimitable = true }
                }
            }
            if !leftIsName, l >= 0, !joiner[l] {
                if wordChar(l) {
                    record(wordBackward(l))
                } else if Self.isCJK(lowered[l]) {
                    // 中文左边那一项切不出边界（前面贴着「次数卡只数」）⇒ 只能追问（碑上已知边界 ②）。
                    undelimitable = true
                }
            }
        }
        if let unknown { return .unknown(unknown.text) }
        if undelimitable { return .drop }
        return Set(list) == said ? .keep : .drop
    }

    /// 名单里的**并列词**（六语，封闭表）。⚠️ 逗号刻意不收（碑在 `categoryListVerdict` 的已知边界 ③）。
    /// ⚠️ 只在这一格用：它回答的是「这几个名字是不是并排说的」，⛔ 不是路由那一层的任何判据。
    static let listConjunctions: [String] = [
        // zh（「以及」「还有」要先于单字认 —— 长的先认在调用点排序）
        "以及", "还有", "和", "跟", "与", "及", "、",
        // en（⛔ 不收 `plus`：法语 `ne compte plus` 里它是「不再」）
        "and", "&",
        // fr
        "et",
        // de
        "und", "sowie",
        // es（`e` 是 i- / hi- 前的那个 y；pt 的 `e` 与它同形，一条就够）
        "y", "e",
    ]

    /// 并列词**右边**允许先跳过的虚词：冠词与「也 / 还」一类的副词（六语，封闭表）。
    /// ⚠️ 不跳的话「cuenta solo Restaurantes y el Ocio」里 `el` 会被当成一项不存在的分类。
    static let listFillerWords: Set<String> = [
        "the", "a", "an", "my", "also", "too",
        "le", "la", "les", "l", "du", "des", "mes", "aussi",
        "der", "die", "das", "den", "dem", "meine", "auch", "noch",
        "el", "los", "las", "mis", "también", "tambien",
        "o", "os", "as", "meus", "minhas", "também", "tambem", "ainda",
    ]

    /// 中文那一项末尾要剥掉的语气字。
    static let cjkTrailingParticles: Set<Character> = ["了", "吧", "呢", "啊", "呀", "嘛", "哦"]

    /// 中日韩表意字（与 `LedgerWordBoundary.latinLetters` 的「汉字之间没有词边界」同一个让步）。
    static func isCJK(_ ch: Character) -> Bool {
        guard let scalar = ch.unicodeScalars.first?.value else { return false }
        return (0x3400...0x9FFF).contains(scalar) || (0xF900...0xFAFF).contains(scalar)
            || (0x20000...0x2FA1F).contains(scalar)
    }
}

// MARK: - 解码的小工具

extension GeneratedContent {
    /// 读一个 Optional 属性。字段缺席 / 空串一律读成 nil。
    /// ⚠️ 两种读法都试：SDK 对「显式 null」和「属性缺席」的表现不完全一样。
    func optionalString(_ name: String) -> String? {
        var raw: String?
        do {
            // 属性存在（值可为 null）走这一支
            raw = try value(String?.self, forProperty: name)
        } catch {
            // 属性整个缺席时上面那支会抛 —— 退回非 Optional 读法再试一次
            raw = try? value(String.self, forProperty: name)
        }
        guard let text = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            return nil
        }
        return text
    }
}
