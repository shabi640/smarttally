//
//  AssistantDeltaExtractor.swift
//  finance
//
//  **第二跳**：路由已经挑好一条能力，这里让模型把参数填成字符串，再过代码侧闸门，
//  最后拿到一份 `ConfigChangePlan`（确认卡上那些行）。
//
//  ⭐ **这个文件一个字节都不写库。** 它的出口是 `capability.preview(...)` —— 纯查询。
//     落库要等用户在确认卡上按下去，由调用方走 `capability.apply(plan, ctx)`。
//     （FoundationModels 的 AUR 把 finance 列为 high-risk domain，「无人监督的重大
//     影响决定」是禁的 —— 这是协议义务，不只是好设计。）
//
//  ⭐ **模型只填字符串，代码侧才把它变成值。** 中间隔着两道：
//     ① schema 层：能封闭的一律 anyOf（月周期日号 / 语言 / 周期 / 布尔 / 库里已有的
//        分类·规则·模板），只有金额、日期、新名字是自由 String；
//     ② `CapabilityGuard`：⛔ **不许绕过** —— R-A 实测「币种用欧元」这种省略句会把
//        `EUR` 灌进金额字段，而 `Double("EUR")` 是 nil、`Double("1e999")` 是 +∞。
//
//  ⚠️ 姿势三条（前篇实测，⛔ 别顺手改）：温度 0；`maximumResponseTokens` 必设；
//     **每轮全新 session 无状态**（「保留历史第 5 轮就 `exceededContextWindowSize`」是 R-A P3 在 AFM 2 + 旧宽 schema
//     上的历史测量；归档的 AFM 2 golden（2026-09-06 录）与现行 AFM 3 golden（2026-09-22 录）的 P3 都是 5/5
//     EQUIVALENT、保留历史那一臂不报错 ⇒ 无状态是更简单的等价做法；`AssistantThread` 文件头 ① 同此结论
//     （它只记现行 AFM 3 那一份），2026-10-18 订正）。
//     指代消解靠把当前值拼进 prompt（`stateSummary`），不靠模型自己记。
//
//  ⚠️ schema/prompt/解码那一半在 `AssistantDeltaSchema.swift`（零 App 依赖，
//     `scripts/ailab` 直接编译它）。本文件只做**注册表 → 那一半**的适配。
//

import Foundation
import FoundationModels

enum AssistantDeltaExtractor {

    // MARK: - 1. 注册表值域 → schema 形状（对拍读者用的就是这一份映射）

    /// ⭐ `CapabilityDomainKind` → `DeltaFieldShape`。
    ///
    /// `AssistantDeltaSchemaTests` 拿它逐条能力对拍：
    /// `AssistantDeltaSchema.fieldPlans(for: k.rawValue)` 的字段名与形状，必须与
    /// `CapabilityRegistry.capability(k).valueDomain` 经这个函数折出来的**逐位相同**。
    /// 少一格、多一格、顺序错一位、词表抄错一个值 —— 都红。
    static func shape(for kind: CapabilityDomainKind) -> DeltaFieldShape {
        switch kind {
        case .decimal:
            // ⚠️ 金额没有封闭词表 —— 这一格就是那个漏斗口，解析走 `AmountFieldText.parse`。
            return .free
        case .integers(let allowed):
            return .fixed(allowed.map(String.init))
        case .currencyCode:
            // ISO 4217 不是封闭集：给候选、由 `CapabilityGuard.currency` 兜底。
            return .runtime(.currency)
        case .languageCode:
            return .fixed(AppLanguage.all)
        case .recurringPeriod:
            // ⚠️ `RecurringTemplate.validPeriods` 是 `Set` —— **顺序不确定**。
            //    anyOf 的排列会影响输出（P2 枚举偏置），所以这里按固定顺序列出，
            //    ⛔ 别写成 `validPeriods.sorted()` 之外的任何「碰巧稳定」的写法。
            return .fixed([RecurringTemplate.periodMonthly,
                           RecurringTemplate.periodWeekly,
                           RecurringTemplate.periodYearly])
        case .entity(let entity):
            switch entity {
            case .existingCategory: return .runtime(.category)
            case .existingRule:     return .runtime(.rule)
            case .existingTemplate: return .runtime(.template)
            // ⭐ 到期待确认的那几条（W2）。⚠️ 与 `.existingTemplate` **分成两档**的
            //   整段理由在 `CapabilityEntity.dueTemplate` 上，⛔ 别在这里合并。
            case .dueTemplate:      return .runtime(.dueTemplate)
            // ⭐ 此刻重置得动的那几期回顾（2026-09-01 波 1 · B1-08）。同 `.dueTemplate`：
            //   它是**另一份**运行时词表，⛔ 别并进别的（并了模型就选得出一期
            //   「重置了什么都不会发生」的回顾）。
            case .reviewPeriod:     return .runtime(.reviewPeriod)
            // ⭐ 账本里已有的储值卡名（2026-09-01 波 2 · B2-03）。
            //   ⚠️ **复用 `.account` 这一档运行时词表**（「改」动词那条路早就在用它）——
            //   ⛔ 别另开一档：两档会各自漂移，而它们问的是同一句话「库里有哪几张卡」。
            case .accountName:      return .runtime(.account)
            // ⭐ 真有税务标记的那几年（2026-09-01 波 2 · B2-08）。同 `.dueTemplate`：
            //   它是**另一份**运行时词表，⛔ 别并进别的（并了模型就选得出一个空年份）。
            case .taxYear:          return .runtime(.taxYear)
            // ⭐ 真有账的那几个月（2026-09-02 波 5 · B5-01）。同 `.dueTemplate`：
            //   它是**另一份**运行时词表，⛔ 别并进别的（并了模型就选得出一个空月）。
            case .dataMonth:        return .runtime(.dataMonth)
            }
        // ⭐⭐ 一格多值（2026-09-02 波 5 · B5-05）。⚠️ **词表逐条转调单值那一支**
        //   （`shape(for: .entity(entity))` 拆出来的那一格）—— ⛔ 别在这里另写一份
        //   entity → vocabulary 的映射：那就是「一个判据两个副本」，而漏掉一档的
        //   表现是「集合那一格拿到的是另一张表的词」。
        case .entitySet(let entity):
            guard case .runtime(let source) = shape(for: .entity(entity)) else {
                // ⚠️ 走不到（`.entity` 的每一支都是 `.runtime`）—— 兜底仍然给一个
                //    **不会进 schema** 的形状，⛔ 不 fatalError、⛔ 不退回 `.free`
                //    （那一档是自由文本，正是这条能力刻意不提供的东西）。
                return .runtimeSet(.category)
            }
            return .runtimeSet(source)
        case .navigationFace:
            // ⭐ 编译期封闭三档（2026-09-02 波 5 · B5-01），同 `.rowDensity` / `.settingTopic`。
            return .fixed(NavigationFace.allCases.map(\.rawValue))
        case .entryKind:
            // ⭐ 编译期封闭两档（2026-09-01 波 2 · B2-03）。⚠️ 名单只有
            //   `RecurringTemplate.selectableKinds`（`topUp` / `savingsDeposit`）——
            //   ⛔ 不是 `LedgerEntryKind.allCases`：`loan` 那一档在模板上有可验证的灾难，
            //   硬否决整段写在那份名单上。顺序 = 声明顺序（P2 枚举偏置）。
            return .fixed(RecurringTemplate.selectableKinds.map(\.rawValue))
        case .conceptCard:
            // ⭐ 编译期封闭四档（2026-09-01 波 2 · B2-01）。⚠️ 顺序 = `ConceptCardKey.allCases`
            //   的声明顺序（= 功能库页上的卡序），⛔ 别改成 `.sorted()`。
            return .fixed(ConceptCardKey.allCases.map(\.rawValue))
        case .moduleKey:
            // ⭐ **就绪的 L1 模块**（`ModuleRegistry.aiValueDomain`）—— 编译期封闭词表，
            //   不读库，所以 Mac 评测台上是同一份（`AssistantDeltaSchema.moduleKeys`
            //   有对拍读者：那边是给不到 App 的替代品，两边不许分家）。
            //   ⛔ L2 实验室条目**结构上进不了这个词表**（真正的闸仍在
            //   `CapabilityGuard.moduleKey`：词表是建议，闸门是义务）。
            return .fixed(ModuleRegistry.aiValueDomain)
        case .rowDensity:
            // ⭐ 编译期封闭两档。⚠️ 顺序 = `RowDensity.allCases`（声明顺序：默认在前）。
            //   anyOf 的排列会影响输出（P2 枚举偏置），⛔ 别改成 `.sorted()`。
            return .fixed(RowDensity.allCases.map(\.rawValue))
        case .widgetBars:
            // ⭐ 编译期封闭两档（2026-09-02 ④）。⚠️ 顺序 = `WidgetBarGranularity.allCases`
            //   （声明顺序：**默认档 monthly 在前**，同 `rowDensity` 那条 P2 枚举偏置
            //   的理由）—— ⛔ 别改成 `.sorted()`（那会把 daily 排到前面）。
            return .fixed(WidgetBarGranularity.allCases.map(\.rawValue))
        case .exportFormat:
            // ⭐ 同上两档（W2）。⚠️ 顺序 = `LedgerExportFormat.allCases`（json 在前），
            //   而这里的排列**恰恰是判据**（碑在 `AssistantDeltaSchema.exportFormats` 上）。
            return .fixed(LedgerExportFormat.allCases.map(\.rawValue))
        case .settingTopic:
            // ⭐ 编译期封闭词表（2026-09-01 波 1）。⚠️ 顺序 = `SettingsReadTopic.allCases`
            //   的声明顺序（= 设置页从上往下那几段），⛔ 别改成 `.sorted()`：
            //   anyOf 的排列会影响输出（P2 枚举偏置）。
            return .fixed(SettingsReadTopic.allCases.map(\.rawValue))
        case .freeText:
            return .free
        case .flag:
            return .fixed(AssistantDeltaSchema.booleans)
        case .date:
            // yyyy-MM-dd 自由串。⚠️ `CapabilityGuard.date` **不吃自然语言** ——
            //    「下个月 5 号」由模型折成日期（prompt 里给了今天），折不出就落拒绝。
            return .free
        }
    }

    // MARK: - 2. 运行时词表

    /// `.runtime` 那几格的真实取值。⚠️ 只取用得上的那几种（每一种都是一次库查询）。
    @MainActor
    static func vocabulary(for plans: [DeltaFieldPlan],
                           context: CapabilityContext) -> [DeltaRuntimeVocabulary: [String]] {
        var needed = Set<DeltaRuntimeVocabulary>()
        for plan in plans {
            // ⚠️ **两种形状都要收**（2026-09-02 波 5）：集合型那一格用的是同一份词表，
            //    漏了它 ⇒ `schema` 那一侧拿不到 options ⇒ 整格不进 schema ⇒
            //    这条能力永远落成一句「还差一格：要数的分类」。
            switch plan.shape {
            case .runtime(let source), .runtimeSet(let source): needed.insert(source)
            case .free, .fixed:                                 break
            }
        }
        guard !needed.isEmpty else { return [:] }

        var out: [DeltaRuntimeVocabulary: [String]] = [:]
        if needed.contains(.currency) {
            // 与设置页那颗 Picker 同一份候选（主币种 + 最近用过 + 六个常用）。
            out[.currency] = HomeCurrency.options(
                recentlyUsed: context.manager?.recentCurrencies() ?? [])
        }
        guard let manager = context.manager else { return out }
        if needed.contains(.category) {
            out[.category] = CapabilityRegistry.entityOptions(.existingCategory, in: manager)
        }
        if needed.contains(.rule) {
            out[.rule] = CapabilityRegistry.entityOptions(.existingRule, in: manager)
        }
        if needed.contains(.template) {
            out[.template] = CapabilityRegistry.entityOptions(.existingTemplate, in: manager)
        }
        if needed.contains(.dueTemplate) {
            out[.dueTemplate] = CapabilityRegistry.entityOptions(.dueTemplate, in: manager)
        }
        if needed.contains(.account) {
            // ⚠️ 全 App 唯一那份 distinct 口径（碑在 `LedgerKindFootprint.accountNames`）——
            //    与记账表单、模板表单那两颗「去向」菜单同源。
            out[.account] = CapabilityRegistry.entityOptions(.accountName, in: manager)
        }
        if needed.contains(.taxYear) {
            out[.taxYear] = CapabilityRegistry.entityOptions(.taxYear, in: manager)
        }
        if needed.contains(.dataMonth) {
            // ⚠️ 与分析页那颗月份菜单**同一份实现**（碑在 `CapabilityEntity.dataMonth` 上）。
            out[.dataMonth] = CapabilityRegistry.entityOptions(.dataMonth, in: manager)
        }
        if needed.contains(.reviewPeriod) {
            // ⚠️ `defaults` 要一路传下去：这一格的判据里有「那一期此刻算已读吗」
            //    （碑在 `ReviewSeen.resettableKeys` 上），读的是三把游标。
            out[.reviewPeriod] = CapabilityRegistry.entityOptions(.reviewPeriod, in: manager,
                                                                 defaults: context.defaults)
        }
        return out
    }

    /// 一格都建不出 schema 时该说哪句话。⭐ **判据只有这一处**（两个抽取入口共用）。
    ///
    /// ## 为什么它必须存在（W4 在模拟器上实拍出来的）
    ///
    /// 「记一下到期的房租那一期」在一本**一条周期账都没到期**的账本上，屏幕上出现的是
    /// **「找不到「记这一期」。」** —— 也就是拿**能力自己的名字**当成「你点名的那个东西」
    /// 回给了用户。而 `CapabilityError.nothingDue` 那块碑（`CapabilityRegistry.swift` 上
    /// `case nothingDue` 的注释）逐字写着这两句话该说的下一步完全不同：
    /// 听完「找不到 X」用户会**去改自己说的名字**（永远改不对，因为问题不在名字上），
    /// 听完「这会儿没有到期待确认的周期账」他才知道该等到期。
    ///
    /// ⚠️⚠️ **`CapabilityRegistry.dueTemplate` 里那句 `.nothingDue` 一直在，但走不到** ——
    /// 它在 `apply` 那一层，而这一层（建 schema）先短路了：词表空 ⇒ 那一格整个不进 schema
    /// （`DeltaFieldShape.runtime` 的既有语义）⇒ 一格都不剩 ⇒ `schema(_:vocabulary:)` 返回 nil。
    /// ⭐ 一句「写在正确的地方、却在更早一层被短路掉」的错误消息 —— 它编译得过、测试不红、
    /// 六道机检看不见，只有真的把话说给屏幕看才发现。
    ///
    /// ## 判据
    ///
    /// 按 `plans` 的顺序找**第一张空掉的运行时词表**，由它决定说哪句话
    /// （`plans` 的顺序就是字段在 schema 里的顺序 = 这条能力最主要的那一格排在前面）。
    /// ⭐ **封闭 switch，⛔ 别加 `default:`**：新增一档运行时词表就必须回答
    /// 「这本账里它是空的时候，用户该听到什么」——那正是最容易漏掉的一句话。
    /// ⚠️ 其余五档落 `.notFound(能力名)` 是**在案的现状**，不是「懒得分」：
    /// 「一个分类都没有还要删分类」这种句子里，用户听到「找不到『删掉分类』」之后
    /// 该做的确实是先去建一个分类 —— 与「等到期」不是同一种下一步，所以⛔ 别顺手统一。
    static func emptyVocabularyError(plans: [DeltaFieldPlan],
                                     vocabulary: [DeltaRuntimeVocabulary: [String]],
                                     capabilityTitle: String) -> CapabilityError {
        for plan in plans {
            // ⚠️ **两种形状都要看**（2026-09-02 波 5）：集合型那一格空掉时同样
            //    整格不进 schema，而它同样得有一句该说的话。
            let source: DeltaRuntimeVocabulary
            switch plan.shape {
            case .runtime(let one), .runtimeSet(let one): source = one
            case .free, .fixed:                           continue
            }
            guard (vocabulary[source] ?? []).isEmpty else { continue }
            switch source {
            case .dueTemplate:
                return .nothingDue
            // ⭐ 2026-09-01 B1-08：与 `.dueTemplate` 逐字同构 —— 「一期都没得重置」
            //   与「你说的那一期不在」该说的下一步完全不同（听完前者用户才知道
            //   那几期本来就没标成已读、或者那几段时间根本没有账）。
            case .reviewPeriod:
                return .nothingToReset
            // ⭐ 2026-09-01 波 2 · B2-08：与 `.dueTemplate` / `.reviewPeriod` 逐字同构 ——
            //   「一年打过标的账都没有」与「你说的那一年不在」该说的下一步完全不同
            //   （听完前者用户才知道要先去某一笔上打标）。
            case .taxYear:
                return .nothingTaxTagged
            // ⭐ 2026-09-02 波 5 · B5-01：**空账本上一个月都没有**。
            //   ⚠️ 它落 `.notFound(能力名)` 而 ⛔ 不是一句「没得跳」——理由与那五档
            //   逐字同构：这一格是 `required: false` 的，走到这里说明**整条能力
            //   一格都建不出来**（面那一格是编译期封闭的，永远建得出来）⇒
            //   结构上走不到；写在这里只为让这个 switch 保持穷举。
            case .currency, .category, .rule, .template, .account, .dataMonth:
                return .notFound(capabilityTitle)
            }
        }
        // 一张空词表都找不到 ⇒ 走不到这里（schema 只在「一格都建不出来」时返回 nil），
        // 但兜底仍然给一句实话，⛔ 不 fatalError。
        return .notFound(capabilityTitle)
    }

    // MARK: - 3. 当前值（拼进 prompt 做指代消解）

    /// 「现在是什么值」。⚠️ 英文 —— 它进的是 prompt，不是屏幕。
    /// ⛔ 只给**这一条能力**相关的那一格：多给等于给模型多几个可以照抄的错答案。
    static func stateSummary(for key: CapabilityKey, context: CapabilityContext) -> String? {
        switch key {
        case .budgetSet, .budgetClear:
            guard let amount = BudgetStore.monthlyAmount(context.defaults) else {
                return "monthly budget is off"
            }
            return "monthly budget = \(amount) \(HomeCurrency.current(context.defaults))"
        case .savingsGoalSet, .savingsGoalClear:
            // 与预算那两条同形（目标与预算是同一枚币 —— 它们比的是同一个窗口里的钱）。
            guard let amount = SavingsGoalStore.amount(context.defaults) else {
                return "savings goal is off"
            }
            return "savings goal = \(amount) \(HomeCurrency.current(context.defaults))"
        case .monthPeriodSet:
            return "period starts on day \(MonthPeriod.current(context.defaults))"
        case .homeCurrencySet:
            return "main currency = \(HomeCurrency.current(context.defaults))"
        case .appLanguageSet:
            return "interface language = \(AppLanguage.current(context.defaults))"
        case .appLockGrace:
            return "grace = \(AppLockGrace.current(context.defaults)) seconds"
        case .rowDensitySet:
            return "bill row density = \(RowDensity.current(context.defaults).rawValue)"
        case .widgetBarsSet:
            // ⚠️ 现值读 App Group 那份（键住 suite，判档走
            //   `CapabilityRegistry.widgetBarsDefaults`，⛔ 别裸读 `context.defaults`：
            //   生产档那里永远没有这个键，会恒答默认档）—— 同 ≈ 那一条。
            return "widget bars = \(WidgetBarGranularity.current(CapabilityRegistry.widgetBarsDefaults(context)).rawValue)"
        case .amountBlurEnable, .amountBlurDisable:
            // ⭐ 这一格**要给**（与模块两条不同）：用户说「关掉模糊」时，模型要认得出
            //   那是一次「已经开着 → 关掉」还是一次空操作。⚠️ 它同时喂着确认卡上
            //   那条 before→after（before 已经等于 after 时会被折进「没有动的」）。
            return "amounts are \(AmountPrivacy.isOn(context.defaults) ? "blurred" : "shown")"
        case .approxSymbolEnable, .approxSymbolDisable:
            // 同上。⚠️ 现值读 App Group 那份（键住 suite，判档走
            //   `CapabilityRegistry.approxDefaults`，⛔ 别裸读 `context.defaults`：
            //   生产档那里永远没有这个键，会恒答默认档）。
            return "the ≈ sign is \(ApproxSymbol.isOn(CapabilityRegistry.approxDefaults(context)) ? "shown" : "hidden")"
        case .walletReceiptEnable, .walletReceiptDisable:
            // 同上。⚠️ 这个键住 `UserDefaults.standard`（钱包 intent 与设置页同进程），
            //   所以裸读 `context.defaults` 就是对的 —— ⛔ 别照 ≈ 那条加一道判档。
            // ⚠️ 英文侧用 `card-tap confirmation`（同 `taskDescription` 那两句上的碑）——
            //   ⛔ 不用 receipt，那个词在本 App 里已经归纸质小票。
            return "the card-tap confirmation is \(WalletReceipt.isOn(context.defaults) ? "shown" : "hidden")"
        // ⭐ 回顾 AI 短评（2026-09-01 B1-06）：同上面三对开关 —— 用户说「别写短评了」时，
        //   模型要认得出那是一次「已经开着 → 关掉」还是一次空操作。
        case .reviewRemarkEnable, .reviewRemarkDisable:
            return "the AI remark in reviews is \(ReviewRemark.isEnabled(context.defaults) ? "on" : "off")"
        case .categoryCreate, .categoryRename, .categoryDelete,
             .ruleUpsert, .ruleUpsertWithHistory, .ruleDelete,
             .recurringAdd, .recurringUpdate, .recurringSetActive,
             .recurringConfirmDue, .recurringDelete,
             .appLockEnable, .appLockDisable,
             // ⭐ 导出（W2）：这一格的「当前值」不存在 —— 上一次导出成什么格式既没存过，
             //    也不该影响这一次。拼一句进 prompt 只会给模型一个可以照抄的错答案。
             .exportLedger,
             // 模块两条同理：「当前值」就是 anyOf 词表本身（就绪的那几个模块）。
             // ⚠️ 刻意**不**把「哪些已经开着」拼进 prompt —— 那会让模型倾向于
             //    「用户说的多半是还没开的那个」，而这是一条没有依据的先验。
             .moduleEnable, .moduleDisable,
             .featureGuide,
             // ⭐ 波 1 的三条**读**（2026-09-01）：它们要模型做的事就是「说出现在是什么」——
             //   把现值拼进 prompt 等于**先把答案告诉它再让它答**，而真正的现值由
             //   `preview` 从 defaults 现读（那才是上屏的那一份）。
             .settingsRead, .capabilityIndex, .assistantLogRead,
             // ⭐ 再弹一次回顾：这一格的「当前值」就是 anyOf 词表本身（重置得动的那几期）。
             .reviewSeenReset,
             // ⭐ 恢复官方链接 / 清诊断：零参数，且它们的「当前值」在确认卡上印着
             //   （前后两串 / 面包屑几步）——拼进 prompt 只会给模型一个可以照抄的错答案。
             .shortcutLinkReset, .diagnosticsClear,
             // ⭐⭐ 波 2 六条（2026-09-01），三组理由：
             //  · **概念卡一对**：「当前值」就是 anyOf 词表本身（四张卡）。
             //    ⚠️ 刻意**不**把「哪几张已经开着」拼进 prompt —— 逐字照模块那两条：
             //    那会让模型倾向于「用户说的多半是还没开的那张」，而这是一条没有依据的先验。
             //    ⭐ 方向（开还是关）由**能力名自己**说出来（`taskDescription`），
             //    候选集里两条成对能力一起送进去让模型读方向词（`opposites`）。
             .conceptCardEnable, .conceptCardDisable,
             //  · **跳过一期 / 按金额确认一期**：同 `recurringConfirmDue` —— 「当前值」
             //    就是 anyOf 词表本身（此刻到期的那几条模板）。
             .recurringSkipDue, .recurringConfirmDueWithAmount,
             //  · **导入**：零参数，且它的「当前值」在此刻**结构上不可知**
             //    （要合并进来的是哪一份文件，用户还没选）。
             .importLedger,
             //  · **报税导出**：同 `exportLedger` —— 上一次导的是哪一年既没存过，
             //    也不该影响这一次；而「有哪几年」就是 anyOf 词表本身。
             .exportTaxYear,
             // ⭐ 波 4（2026-09-02 · B4-07）：**零参数，且它压根不走这一跳** ——
             //   `SmartSettingsView` 在 `extract` 之前就把它分岔走了（同 App 锁那一对
             //   的形状）。更要紧的一句：把「最近那一条是什么」拼进 prompt 等于
             //   **先把答案告诉模型再让它答**，而真正的那一条由 `preview` 现读流水。
             .assistantUndoLast,
             // ⭐⭐ 波 5（2026-09-02）：
             //  · **导航**：它一个字节都不写，「当前值」（此刻停在哪一面哪一月）
             //    与用户想去哪儿无关 —— 拼进 prompt 只会给模型一个可以照抄的错答案。
             .navigateTo,
             //  · **次数卡三条**：「当前值」（此刻在数哪几个）**刻意不给** ——
             //    逐字照模块那两条：拼进去会让模型倾向于「用户说的多半是还没数的那几个」，
             //    而这是一条没有依据的先验；⭐ 更实的一层：`tallyCountedRemove`
             //    要的恰恰是**已经在数的那几个**，同一句先验对三条能力方向相反。
             //    ⚠️ 真正的现值由 `preview` 从 `TallySelection` 现读并印在卡上。
             .tallyCountedSet, .tallyCountedAdd, .tallyCountedRemove:
            // 这几条的「当前值」就是 anyOf 词表本身（库里已有的分类/规则/模板），
            // 再拼一遍进 prompt 是重复喂同一份信息。
            return nil
        }
    }

    // MARK: - 4. 一次抽取

    /// 一句话 + 一条能力 → 一份可以摆上确认卡的 `ConfigChangePlan`。
    ///
    /// 抛的两族错误都由调用方直接上屏：
    /// · `LedgerIntentError` —— 模型层（走 `FMErrorMapping`，与旧链路同一份判据）；
    /// · `CapabilityError` —— 代码侧闸门（每一档都说得出人话）。
    ///
    /// - Parameter today: 日期解析的锚点。⚠️ 有默认值但**评测台会显式传**，
    ///   否则 prompt 每天变一次、golden 天天假红。
    @MainActor
    ///   - referentMonths: 「那个月」指得到的那一期（`yyyy-MM` 候选，AW2-F05）；只有 `navigateTo` 的指代那一支读它，
    ///     由助手页从这段对话里取（`SmartSettingsView.navigationReferentMonths`）。空 = 没有可指的一期 ⇒ 追问。
    static func extract(utterance: String,
                        key: CapabilityKey,
                        context: CapabilityContext,
                        today: Date = Date(),
                        referentMonths: [String] = []) async throws -> ConfigChangePlan {
        let capability = CapabilityRegistry.capability(key)

        // per-capability 可用性先问一次：降级容器下分类三件套写了留不住，
        // 而确认卡刚要当着用户说「已改」（注册表那段碑）。
        if case .unavailable(let reason) = capability.availability(context.environment) {
            throw CapabilityError.unavailable(reason)
        }

        let plans = AssistantDeltaSchema.fieldPlans(for: key.rawValue)
        var input = CapabilityInput()

        if !plans.isEmpty {
            // ⚠️ 模型可用性走**旧链路那一份**判据（`checkModelAvailability`）——
            //    ⛔ 别在这里另写一次四态翻译，那就是「一个判据两个副本」。
            try TransactionAIAnalyzer().checkModelAvailability()

            let vocabulary = vocabulary(for: plans, context: context)
            guard let schema = try AssistantDeltaSchema.schema(plans, vocabulary: vocabulary) else {
                // 一格都建不出来 = 这条能力需要的词表在这个库里是空的
                //（比如一个分类都没有还要「删掉分类」）。⭐ **说哪句话由空掉的那张词表定**，
                // ⛔ 不再一律落 `notFound`（W4 在模拟器上打出来的，见 `emptyVocabularyError`）。
                throw Self.emptyVocabularyError(
                    plans: plans, vocabulary: vocabulary,
                    capabilityTitle: capability.title(AppLanguage.current(context.defaults)))
            }

            let prompt = AssistantDeltaSchema.prompt(
                utterance: utterance,
                task: AssistantDeltaSchema.taskDescription(for: key.rawValue),
                state: stateSummary(for: key, context: context),
                today: Self.dateStamp(today))

            let raw: [String: String]
            var lists: [String: [String]] = [:]
            do {
                // ⭐ 每轮**全新 session**，无状态（P3：保留历史结构上走不通）。
                let session = LanguageModelSession()
                let response = try await session.respond(to: prompt,
                                                         schema: schema,
                                                         options: AssistantModelOptions.standard)
                raw = AssistantDeltaSchema.decode(response.content, plans: plans)
                // ⭐ 集合型那几格（2026-09-02 波 5）。⛔ 与 `decode` 分成两趟：
                //   传输形状不同（`[String]` vs `String`）。
                lists = AssistantDeltaSchema.decodeLists(response.content, plans: plans)
            } catch {
                throw FMErrorMapping.map(error)
            }
            // ⭐⭐ **代码侧先验**（2026-09-02 波 3：还波 2 那两条在案失败的账）。
            //   判据整条住在 `AssistantDeltaSchema.codePriors`（**零 App 依赖**）——
            //   ⛔ 别把它挪回这里：那一层的读者除了生产链路还有**评测台 P4**
            //   （`scripts/ailab` 直接编译那份源码），写在这个文件里等于让那两条
            //   在案失败**在评测台上永远修不掉**（波 2 就是这么留在案上的）。
            // ⭐ B097 ⑤（2026-10-19）：「今天」与 prompt 那一份同一个串（相对月份先验折月用，碑在 `navigationPeriodPrior`）。
            input = Self.input(from: AssistantDeltaSchema.codePriors(
                raw, utterance: utterance, capability: key.rawValue, vocabulary: vocabulary,
                today: Self.dateStamp(today), referentMonths: referentMonths),
                               lists: try Self.checkedLists(lists, utterance: utterance,
                                                            plans: plans, vocabulary: vocabulary))
        }

        // ⛔ 唯一的落地路径：闸门 + 预览都在 `preview` 里，⛔ 别在这里先自己 parse 一遍。
        return try capability.preview(input, context)
    }

    // MARK: - 5. 多轮追问那一跳（R-O）

    /// 缺槽追问的**下一句**：只对缺的那一格抽一次（`AssistantThreadRules` 判定这一句
    /// 是在填槽之后才会走到这里）。
    ///
    /// ⭐ 三条纪律与主路逐字相同，⛔ 一条都没放松：
    ///   · **窄 schema 只有那一格**（受约束解码是联合分布，多一格就是另一份分布）；
    ///   · **每轮全新 session**，上一轮的上下文由 prompt 拼进去（P3：历史撑爆窗口）；
    ///   · 出口仍然是 `capability.preview` —— ⛔ 这一跳一个字节都不写库。
    ///
    /// ⚠️ **只支持单格能力**（`AssistantThreadRules.soleField` 非 nil 的那些）。
    /// 多格能力（周期账那几条）不进多轮：一个追问补不齐六格，而「问一格答一格」问六轮
    /// 是把一张表单拆成六句话 —— 那条路上真正该走的是表单本身（每条能力都还有手动入口）。
    @MainActor
    static func followUp(reply: String,
                         key: CapabilityKey,
                         field: CapabilityField,
                         context: CapabilityContext,
                         today: Date = Date()) async throws -> ConfigChangePlan {
        let capability = CapabilityRegistry.capability(key)
        if case .unavailable(let reason) = capability.availability(context.environment) {
            throw CapabilityError.unavailable(reason)
        }
        let plans = AssistantDeltaSchema.fieldPlans(for: key.rawValue)
            .filter { $0.name == field.rawValue }
        guard !plans.isEmpty else { throw CapabilityError.missingValue(field) }

        try TransactionAIAnalyzer().checkModelAvailability()
        let vocabulary = vocabulary(for: plans, context: context)
        guard let schema = try AssistantDeltaSchema.schema(plans, vocabulary: vocabulary) else {
            // 同上：追问那一跳也要说对话（多轮里说错一次，用户会照着改一个永远改不对的名字）。
            throw Self.emptyVocabularyError(
                plans: plans, vocabulary: vocabulary,
                capabilityTitle: capability.title(AppLanguage.current(context.defaults)))
        }
        let prompt = AssistantDeltaSchema.followUpPrompt(
            task: AssistantDeltaSchema.taskDescription(for: key.rawValue),
            field: field.rawValue,
            reply: reply,
            state: stateSummary(for: key, context: context),
            today: Self.dateStamp(today))

        let raw: [String: String]
        var lists: [String: [String]] = [:]
        do {
            let session = LanguageModelSession()
            let response = try await session.respond(to: prompt,
                                                     schema: schema,
                                                     options: AssistantModelOptions.standard)
            raw = AssistantDeltaSchema.decode(response.content, plans: plans)
            // ⭐ 集合型那一格（2026-09-02 波 5）：追问那一跳同样要收
            //   ——「还差一格：要数的分类」问完之后，用户答的「咖啡和奶茶」
            //   是一份名单，⛔ 不是一个串（漏了这一行，那一格恒空、第二次追问
            //   照样问同一句 = 一个死循环）。
            lists = AssistantDeltaSchema.decodeLists(response.content, plans: plans)
        } catch {
            throw FMErrorMapping.map(error)
        }
        // ⭐ AW2-F06：追问那一跳同样对账 —— 判据对的是**这一句回答**（「咖啡和奶茶」库里都没有时，
        //   模型照样会硬挑一份库内名单；不对账的话，第二轮就把第一轮挡下来的那张卡原样放出去）。
        return try capability.preview(
            Self.input(from: raw, lists: try Self.checkedLists(lists, utterance: reply,
                                                               plans: plans, vocabulary: vocabulary)),
            context)
    }

    /// ⭐⭐ **集合型那一格的代码侧对账**（2026-10-31 AW2-F06；判据整条在
    /// `AssistantDeltaSchema.categoryListVerdict`，零 App 依赖、单测直调）。
    ///
    /// ⚠️ 落点两种，⛔ 都不写库：原话里并列着一项不在库里的名字 ⇒ 当场说「找不到「X」」
    /// （与 `CapabilityGuard.existingCategorySet` 那一档同一句话 —— 那一档在这条路上原来永远轮不到）；
    /// 模型那份名单与原话点名的对不上 ⇒ 整格摘掉，`preview` 落「还差一格：要数的分类」那句追问。
    /// ⚠️ 只管**分类**那一种集合格（今天全 schema 只有 `countedCategories` 一格）。
    static func checkedLists(_ lists: [String: [String]],
                             utterance: String,
                             plans: [DeltaFieldPlan],
                             vocabulary: [DeltaRuntimeVocabulary: [String]]) throws -> [String: [String]] {
        var out = lists
        for plan in plans {
            guard case .runtimeSet(.category) = plan.shape, let list = out[plan.name] else { continue }
            switch AssistantDeltaSchema.categoryListVerdict(list, utterance: utterance,
                                                            vocabulary: vocabulary[.category] ?? []) {
            case .keep: continue
            case .unknown(let name): throw CapabilityError.notFound(name)
            case .drop: out[plan.name] = nil
            }
        }
        return out
    }

    /// ⭐ AW3-F03（2026-10-31）：报税导出那一句的卡，**年份由代码定、零模型调用**（判据在
    /// `AssistantCapabilityMatcher.decisiveTaxExport`；病例是端侧护栏拦下 fr / pt 两句抽年份的那一跳）。
    /// · 句里明写了一年 ⇒ 就是那一年（不在有标记的那几年里 ⇒ 闸门照旧落 `notFound`，「你说的那一年不在」）；
    /// · 一年都没说 ⇒ 最近那一年 —— 税务标记页打开时停的就是它（`TaxTagged.activeYear(nil, …)`，⛔ 不另立一个默认）；
    ///   一年打过标的都没有 ⇒ 闸门先抛 `nothingTaxTagged`（与模型那条路空词表时同一句话）。
    /// ⛔ 仍然走 `capability.preview`：可用性、活词表闸、卡上那个笔数一道都不绕。
    @MainActor
    static func taxExportPlan(_ decision: AssistantCapabilityMatcher.DecisiveTaxExport,
                              context: CapabilityContext) throws -> ConfigChangePlan {
        let capability = CapabilityRegistry.capability(.exportTaxYear)
        if case .unavailable(let reason) = capability.availability(context.environment) {
            throw CapabilityError.unavailable(reason)
        }
        var input = CapabilityInput()
        switch decision {
        case .year(let year):
            input[.taxYear] = String(year)
        case .latestTagged:
            let years = CapabilityRegistry.taxYears(in: try context.requireManager())
            if let year = TaxTagged.activeYear(nil, in: years) { input[.taxYear] = String(year) }
        }
        return try capability.preview(input, context)
    }

    /// 值已经由**代码**读出来了（金额/日号那一族）——零模型调用，直接预览。
    /// ⛔ 仍然走 `capability.preview`：闸门（`CapabilityGuard`）一道都不许绕。
    @MainActor
    static func plan(value: String,
                     key: CapabilityKey,
                     field: CapabilityField,
                     context: CapabilityContext) throws -> ConfigChangePlan {
        var input = CapabilityInput()
        input[field] = value
        return try CapabilityRegistry.capability(key).preview(input, context)
    }

    /// 模型吐回来的 `[字段名: 串]` → `CapabilityInput`。
    /// 认不出的字段名**直接丢**（那说明 schema 与注册表分家了，而分家有它自己的读者）。
    static func input(from raw: [String: String],
                      lists: [String: [String]] = [:]) -> CapabilityInput {
        var input = CapabilityInput()
        for (name, value) in raw {
            guard let field = CapabilityField(rawValue: name) else { continue }
            input[field] = value
        }
        // ⭐ 集合型那几格（2026-09-02 波 5 · B5-05）。⚠️ 与上面那一趟**分开写进两张表**
        //   （`CapabilityInput` 上那段碑：⛔ 不许把多值拼成一个串塞回单值那张表）。
        for (name, value) in lists {
            guard let field = CapabilityField(rawValue: name) else { continue }
            input[list: field] = value
        }
        return input
    }

    /// prompt 里那句 `Today is …`。⚠️ 固定 `en_US_POSIX` + UTC-free 的本地日历：
    /// 它要与 `CapabilityGuard.date` 认的那套 yyyy-MM-dd **落在同一个本地日**上。
    static func dateStamp(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d",
                      parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
