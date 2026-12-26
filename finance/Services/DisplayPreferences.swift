// 文件名: DisplayPreferences.swift
//
// ⚠️ v7（P0-A，2026-11-09）精简：1.0 的设置页、账单行、`MoneyBlur.swift` 都删了，
// 本文件只留**保留下来的服务还在引用**的四个键，供它们编译：
//   · `RowDensity` / `AmountPrivacy` —— 掌柜的「改设置」管线（AssistantDelta* / AssistantActionLog）还认这两个能力键；
//   · `ApproxSymbol` —— widget 快照与 Apple Pay intent 回执的 ≈ 记号；
//   · `WidgetBarGranularity` —— widget 快照与导出。
// 删掉的是 `RowDensity.metrics` 与 `RowLayoutMetrics`（账单行版式参数，读 `DS`，纯 UI）。
// v7 没有这四个开关的界面（金额模糊在 v7 是砍掉的功能）；下面的 1.0 碑文原样保留作出处。
//
// **显示变体**的两份口径（2026-08-18 轮 R-K）：账单行密度 `RowDensity` 与
// 金额隐私模糊 `AmountPrivacy`。**零 SwiftUI、零 SwiftData**（对齐 BudgetStore /
// SavingsGoalStore / AppLockGrace 的可单测约定）—— 版式那几个数值取自 `DS`，
// 那是同一 module 里的 `CGFloat` 常量，取它不会把 SwiftUI 依赖带进本文件。
// 真正要 SwiftUI 的那半（`moneyBlur()` 修饰符）住在 `finance/MoneyBlur.swift`。
//
// ## ⭐ 为什么只有这两个变体（`docs/ai-omni-map-research.md` §3.5 判定表）
//
// 变体的准入判据只有一条：**填得出「当我___的时候会切到它」这句话**。
// 采用率证据跨两个数量级 —— 暗色模式 81.9%（有生理场景理由）vs iOS 染色图标 1%
//（只有「好看」）。判定表逐个过了六个候选，只有这两个填得出场景句：
// · 行密度 = 「小屏想一屏看更多」；
// · 金额模糊 = 「公共场合亮屏」。
// 其余四个各有各的否决理由（概览卡紧凑档跨币种结构上不存在、分组方式要推翻旧裁定、
// 图表互换要重跑 16 格极端形状矩阵、按分类上色是明文否决项）—— ⛔ 别顺手加第三个。
//
// ⚠️ **2026-08-31 起本文件有了第三个键（`ApproxSymbol`，≈ 符号显示开关），
// 它不是走判定表进来的，是用户逐条拍板的功能** —— 上面那句「⛔ 别顺手加第三个」
// 拦的是「顺手」，拦不住一次明确的产品裁定。它与前两个不同的一格：
// **存 App Group**（widget 进程要读得到，见它自己那段）。
//
// ## ⛔ 「剩一档的选择器」判例（本仓唯一一次显示变体实验的结局是**下架**）
//
// `ConfirmStyle` 三档 → 过滤完只剩一档 → 2026-08-14 整行删除。教训写成两条纪律：
// ① **提议任何变体前先问：有没有一档是「明显更差、只是听起来像选项」？** 有就不给选。
// ② 密度**只有两档**（默认 / 紧凑）。⛔ 别加第三档 —— Gmail 的三档（default/comfortable/
//    compact）里中间那档在本仓的行结构上与默认档只差 2pt，那不是层级，是噪音
//    （同 `DS.Font` 废掉 `.caption` 的理由：差 1pt 的两档不构成层级）。
//
// ## 两个键的分工（⛔ 别合成一个「显示模式」枚举）
//
// 它们是**正交**的：一个人可以要紧凑排列而不要模糊，反之亦然。合成一个枚举就等于
// 造出 4 个组合档的笛卡尔积选择器 —— 而用户想的是两件独立的事。
//
// ⚠️ 两个键都要过 `scripts/check-capability-registry.py`：加键就必须同时加能力
//（`rowDensitySet` / `amountBlurOn` + `amountBlurOff`），否则那道机检红。

import Foundation

// MARK: - ① 账单行密度

/// 账单行的排布密度。**两档**，默认「默认档」。
///
/// ⚠️ 这是一个**参数**，不是第二条渲染路径（`docs/ai-omni-map-research.md` §3.5 的
/// 「显示变体做成正交参数」）。`TransactionRowView` 的 body 一个 `if compact` 分支都没有：
/// 它读 `RowDensity.metrics(_:isAccessibilitySize:)` 给出的那组数，一套排布画两档。
/// ⛔ 别为紧凑档复制一份 body —— 那样每加一个字段就要改两处，而两处迟早会分家
///（本仓「同一个数的第 N 个出口」那一族缺陷的标准起手式）。
/// ⚠️ `Codable` 是给 `AssistantActionLog` 用的（AI 操作流水要存 before/after 的**原始值**，
/// 读的时候再按当时的界面语言渲染 —— 同 `ConfigValue` 那段碑）。rawValue 是 String，
/// 合成实现即可；⛔ 别手写 `init(from:)`。
enum RowDensity: String, CaseIterable, Sendable, Codable {
    /// 默认档 —— 与 R-K 之前**逐像素相同**。
    case standard
    /// 紧凑档：金额降一档字号、行的上下留白收一档、分类符号圆缩一圈。
    case compact

    /// UserDefaults 键。**只在这里定义一次**（同 `AppLockGrace.storageKey` 的纪律）。
    static let storageKey = "rowDensity"

    /// 默认档。⚠️ 与 `AppLockGrace` 那次「默认值本身是一次行为变化」不同：
    /// 这里的默认档就是改动前的现状，老用户升上来**一个像素都不会变**。
    static let defaultDensity: RowDensity = .standard

    /// 当前档。名单外的脏值（老版本写过、或手改过 plist）一律退回默认档，
    /// 同 `HomeCurrency.current` / `AppLockGrace.current` 的脏码校验。
    ///
    /// ⚠️ 形参默认值写成 `UserDefaults.standard` 的全称：这个类型自己有一个 `.standard`
    /// 成员（默认档），写 `.standard` 虽然能靠类型推断编过，但读的人要停一下才知道
    /// 那是哪个 standard。
    static func current(_ defaults: UserDefaults = UserDefaults.standard) -> RowDensity {
        guard let raw = defaults.string(forKey: storageKey),
              let density = RowDensity(rawValue: raw) else { return defaultDensity }
        return density
    }

    /// 唯一写入点（同 `AppLockGrace.set` / `BudgetStore.set` 的纪律）。
    ///
    /// ⚠️ 参数类型就是枚举 = 值域校验由**编译期**承担，运行时不需要白名单比对。
    /// AI 那条路进来的是字符串，闸门在 `CapabilityGuard.rowDensity`（认不出就拒）。
    static func set(_ density: RowDensity, _ defaults: UserDefaults = UserDefaults.standard) {
        defaults.set(density.rawValue, forKey: storageKey)
    }

    /// 设置页那一行右边印的值。**两档各一句字面量**（同 `AppLockGrace.settingsValueText`）。
    func settingsValueText(_ lang: String) -> String {
        switch self {
        case .standard: return L("默认", "Default", lang)
        case .compact:  return L("紧凑", "Compact", lang)
        }
    }

}

// MARK: - ② 金额隐私模糊

/// 「把屏幕上的钱糊掉」。**一个布尔，默认关。**
///
/// ## 场景句（准入判据，见文件头）
///
/// 「公共场合亮屏」—— 地铁上、会议桌对面、把手机递给别人看照片的那三秒。
/// ⭐ 它挡的是**肩后偷瞄**，⛔ 不是设备失窃、不是他人拿到解锁后的手机：
/// 那两件事归 App 锁（`AppLock`），而 App 锁挡不住「屏幕正亮着、你正在看账单」这一秒。
/// 两个功能的关系是互补，不是替代 —— 所以⛔ 别把它并进 App 锁那一段。
///
/// ## ⚠️⚠️ 为什么不用 `.privacySensitive()`
///
/// 那个修饰符**只是一个标记**，真正打码的是 `\.redactionReasons` 里的 `.privacy`，
/// 而 `.privacy` 在 iOS 上只由 **WidgetKit** 挂（且只在用户关掉「锁定时允许访问 →
/// 锁屏小组件」时才挂，Apple 平台安全指南明文）。App 进程里没有任何东西会挂它 ——
/// 本仓已经为此栽过一次（`AppLock.swift:39-41` 那段「原来这里写的是假的」的碑）。
///
/// ⭐ 于是 App 内这一份**自己写**（`View.moneyBlur()`，见 `finance/MoneyBlur.swift`），
/// 且刻意做成**自足**的：修饰符自己读这个键，不需要在根部再挂一次
/// `.redacted(reason:)`。少了「两半，漏一半就静默失效」这个失败形状。
///
/// ⚠️⚠️ **widget 那一侧一个字都不动**：`PayLogWidget` 的 `.privacySensitive()` 说的是
/// **系统锁屏语义**（谁在锁屏上能看到），本键说的是**App 内当前这一屏**。两套语义、
/// 两个进程、两份判据 —— ⛔ 别把它们接到一起（widget 进程压根读不到 App 的 @AppStorage，
/// 接起来的第一步就是往快照里加字段，那是一笔完全没必要的钱）。
/// 归属机检各管各的：本键归 `check-money-locale.py` 断言③，widget 归 `check-widget-privacy.py`。
enum AmountPrivacy {

    /// UserDefaults / @AppStorage 共用键。**只在这里定义一次。**
    /// ⚠️ 它同时是 `scripts/check-capability-registry.py` 认的那个键：
    /// 加它就必须同时加 `amountBlurOn` / `amountBlurOff` 两条能力，否则那道机检红。
    static let storageKey = "amountPrivacyBlur"

    /// 默认关。⭐ **默认关是这个功能的正确默认**：糊掉的账本是一个**看不见的**账本，
    /// 而这个 App 的全部意义就是让人看见那几个数。开着它的人是**知道自己在什么场合**的人。
    static let defaultOn = false

    /// 现在糊不糊。
    ///
    /// `bool(forKey:)` 对不存在的键返回 false —— 正好落在默认档上，
    /// 所以这里**不需要** `AppLockGrace.current` 那道「先问键在不在」的手续
    ///（那道手续存在是因为它的默认档不是 0；这里的默认档就是 false）。
    static func isOn(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: storageKey)
    }

    /// 唯一写入点。
    static func set(_ on: Bool, _ defaults: UserDefaults = .standard) {
        defaults.set(on, forKey: storageKey)
    }

    // ⚠️ **刻意没有 `settingsValueText`**（`RowDensity` 有一个）：这个键在界面上是一颗
    // Toggle，右边不印任何值；AI 确认卡那一行走 `ConfigValue.flag` 的既有渲染
    //（开/关）。再写一份 = 同一句话两个实现，而它们迟早分家。
}

// MARK: - ③ ≈ 符号显示（2026-08-31 用户拍板）

/// 「折算/近似的数字前面那个 ≈ 印不印」。**一个布尔，默认开（= 改动前现状）。**
///
/// ## 范围纪律（拍板原文，⛔ 别扩大也别缩小）
///
/// 关掉后**只摘符号**：全 App + widget 不再在数字前印「≈」。
/// 「按 X 日汇率折算」口径句、「汇率今天没能更新」警示句**一字不动** ——
/// 撤回精度承诺的话还在，只是不再逐个数字贴标。修宪记录在 CLAUDE.md 宪章第 9 条
/// （折算值默认必带 ≈，唯一例外就是这颗带披露 footer 的开关）。
///
/// ## ⭐ 为什么存 **App Group** 而不是 `UserDefaults.standard`
///
/// widget 也印 ≈（中号/单行/圆形的折算档、预算百分比），而 widget 是**另一个进程**，
/// 读不到主 App 的 `UserDefaults.standard`（`WidgetSnapshotStore` 文件头那条老账）。
/// 存 App Group suite（与快照同一个 `group.personal.finance`），两边读同一个键 ——
/// ⛔ 别往快照里加字段：这是显示偏好不是账本数据，快照契约不该为它升版。
/// ⚠️ 设置页拨这颗开关时要顺手 `WidgetSnapshotWriter.refresh`：键 widget 读得到，
/// 但时间线不重载它就不重画。目标行从原始金额现渲染，也在 widget 进程现读这个键。
///
/// ## 实现形态：**渲染层按开关裁剪前缀**
///
/// 判据（`isApproximate` 那些布尔）一个不动 —— 它们还管着口径句、脚注、测试；
/// 开关只在「把 ≈ 拼进字符串」那一层生效（各消费点 `X && 开关`）。
/// ⛔ 别把开关塞进 `CurrencyBreakdown.isApproximate` 这类**语义**判据里 ——
/// 那会让「这个数折算过吗」这个事实跟着一颗显示开关变来变去。
///
/// ⚠️ 能力注册表：**正式登记**（派工原文「值域/预览/回滚照现有条目范式」）——
/// `approxSymbolEnable` / `approxSymbolDisable` 两条零参数成对能力，形状逐字照
/// `amountBlurEnable`/`Disable`（含 assistant 链全家：schema 键表 / 现值行 / 话题 /
/// 词表 / 撤销 spec / catalogID）。唯一与金额模糊不同的一格：**store 是 App Group
/// suite 不是 `context.defaults`**（widget 要读），capability 的读写按注入判档
/// （见 `CapabilityRegistry.approxSymbolPlan` 上那句）。
enum ApproxSymbol {

    /// UserDefaults / @AppStorage 共用键。**只在这里定义一次。**
    static let storageKey = "approxSymbolShown"

    /// App Group suite（widget 进程也读它）。ID 走 `WidgetSnapshotStore.appGroupID`
    /// （两份 .entitlements 的那串，⛔ 不抄第二份字面量）；建不出 suite 时退回
    /// `.standard` —— 那时 widget 读不到，但主 App 自己仍然自洽。
    static let suite: UserDefaults =
        UserDefaults(suiteName: WidgetSnapshotStore.appGroupID) ?? .standard

    /// 默认**显示 ≈**：改动前的现状，老用户升上来一个字符都不变。
    static let defaultOn = true

    /// 记号本身：**U+2248 ALMOST EQUAL TO**，⛔ 不是 `~`、也不是「约」字。
    /// 住在这个非泛型的命名空间里（2026-09-03 验收轮 1）：`ApproxSlot<Content>.mark` 从
    /// 组件外面引用时编译器推不出 `Content`（`SectionHeader` 那句 accessibilityLabel 当场红）。
    static let mark = "\u{2248}"

    /// 现在印不印。
    ///
    /// ⚠️ 默认档是 true，所以要走 `AppLockGrace.current` 那道「先问键在不在」的手续
    /// （`bool(forKey:)` 对不存在的键返回 false，直接读会把「没设过」错当「关掉了」；
    /// `AmountPrivacy` 不需要这道手续正是因为它的默认档是 false）。
    static func isOn(_ defaults: UserDefaults = suite) -> Bool {
        guard defaults.object(forKey: storageKey) != nil else { return defaultOn }
        return defaults.bool(forKey: storageKey)
    }

    /// 唯一写入点。
    static func set(_ on: Bool, _ defaults: UserDefaults = suite) {
        defaults.set(on, forKey: storageKey)
    }

    /// **L() 模板串专用**的摘符号器：把一句已经拼好的话里的「≈」摘掉（前缀带一个
    /// 普通/不换行空格的连它一起摘，免得句首多出一个孤零零的空格）。
    ///
    /// 只给两类点用：① ≈ 长在 L() 模板**中间**（「每人 ≈ %@」）—— 拆 key 要动四语，
    /// 裁剪改动面最小且不破翻译门；② ≈ 是模板**前缀**但句尾还挂着必须一字不动的
    /// 口径从句（`SmartSettingsView.convertedLine`）。⛔ 纯口径句
    /// （「≈ 按X日汇率折算」那一族）**别过这个函数** —— 那些句子按拍板一字不动。
    /// ⚠️ 代码里 `bool ? "≈ " : ""` 拼出来的点也别用它：直接 `&& 开关` 更便宜也更直白。
    static func strippingMarks(_ text: String) -> String {
        text.replacingOccurrences(of: "≈\u{00A0}", with: "")
            .replacingOccurrences(of: "≈ ", with: "")
            .replacingOccurrences(of: "≈", with: "")
    }
}

// MARK: - ④ widget 柱子粒度（2026-09-02 用户拍板）

/// 「主屏中号 widget 右列那排迷你柱画的是哪一档时间」。**两档，默认按月。**
///
/// ## 两档是什么
///
/// · `.monthly`（**默认**，本批新增）—— 近 N 个自然月的**月度合计**柱，
///   口径与分析页 hero 卡那排 12 月柱**同源**（同一个
///   `TransactionManager.monthlyNetTotals`，⛔ 全仓只有那一份月度合计算术）；
/// · `.daily` —— 近 7 天按自然日的净额柱（2026-08-13 起的现状，本批**一个字没动**：
///   `OverviewWidgetSnapshot.last7Days` + 折算档的 `convertedDailySpan` + 「多币种」兜底）。
///
/// ## ⭐ 为什么默认改成按月（用户 2026-09-02 主动要，本条是核实结论）
///
/// 派工要求核实「按月柱与左列标题『已花 · 9月』同屏会不会读着打架」。**不打架，
/// 而且比按天档更闭合** —— 判据是**最右那根柱子就是左列那个数**：
/// 自然月档下左列走 `MonthPeriod.range`（= `monthRange`）、右列最后一根走
/// `monthlyNetTotals` 的末月锚点，同一个窗、同一道 `countsTowardSpending` 判据、
/// 同一个 `MoneyRounding.displaySum` 出口 ⇒ 单币种月两者逐分相同。
/// 而按天档那排柱子是**滚动 7 天**，与「已花 · 9月」既不同窗也对不上任何一个数
///（那条「两组数据、不是同一个数两处显示」的碑就写在 `last7Days` 那一格上）。
/// ⇒ 换句话说：这次改动是把右列从「与左列无关的另一组数」换成「左列那个数的历史」。
///
/// ⚠️ **自定义月周期档（B10）下最右那根柱与左列不重合，这是已知且刻意的**：
/// 左列此时印的是「7月28日至8月27日」那个区间，而柱子是自然月。
/// ⛔ 不为此另造一份「按账期分桶的合计」—— 那正是第二份月度合计（宪章⑨），
/// 而分析页那排 12 月柱同样只认自然月。两处口径因此仍然是一份。
///
/// ## ⭐ 为什么存 **App Group**（与 `ApproxSymbol` 逐字同款的理由）
///
/// 读它的是 **widget 进程**（`MonthSpendWidget.trailingSpan` 每次渲染现读），
/// 而 widget 读不到主 App 的 `UserDefaults.standard`（`WidgetSnapshotStore`
/// 文件头那条老账）。⛔ 不进快照：它是显示偏好不是账本数据。
/// ⚠️ 设置页拨它时要顺手 `WidgetSnapshotWriter.refresh` —— 键 widget 读得是活的，
/// 但**快照里两档的数组是分开写的**（按月写 `recentMonths`、按天写 `last7Days`，
/// 写入侧按这个键分岔），不重写快照就会出现「键说按月、快照里只有日柱」。
///
/// ## ⚠️ 存量用户第一次升级读到什么
///
/// 键不存在 ⇒ `.monthly`（`current` 那道「先问键在不在」的手续，同 `ApproxSymbol`）。
/// 而那一刻磁盘上还躺着 v6 老快照（只有 `last7Days`、没有 `recentMonths`）⇒
/// **右列先空着**，等下一次 `WidgetSnapshotWriter.refresh`（回前台 / 写库 / 汇率到达）
/// 就长出月柱。⛔ **这一档刻意不回落到日柱** —— 那是拿另一个口径的形状冒充这个口径
///（宪章⑨），而这次空窗最长只到用户下次打开 App。
enum WidgetBarGranularity: String, CaseIterable, Sendable, Codable {
    /// 近 N 个自然月的月度合计（**默认档**）。
    case monthly
    /// 近 7 天按自然日的净额（2026-08-13 起的现状）。
    case daily

    /// UserDefaults / @AppStorage 共用键。**只在这里定义一次**（同 `RowDensity.storageKey`）。
    static let storageKey = "widgetBarGranularity"

    /// App Group suite（widget 进程也读它）。ID 走 `WidgetSnapshotStore.appGroupID`
    /// （两份 .entitlements 的那串，⛔ 不抄第二份字面量）；建不出 suite 时退回
    /// `.standard` —— 那时 widget 读不到，但主 App 自己仍然自洽。同 `ApproxSymbol.suite`。
    static let suite: UserDefaults =
        UserDefaults(suiteName: WidgetSnapshotStore.appGroupID) ?? .standard

    /// 默认**按月**。⚠️ 与 `RowDensity.defaultDensity` 那条「默认档就是改动前的现状」
    /// **不同**：这一档是一次**有意的行为变化**（用户 2026-09-02 主动拍板），
    /// 老用户升上来右列会从日柱换成月柱 —— 换回去在设置「显示」段一行之内。
    static let defaultGranularity: WidgetBarGranularity = .monthly

    /// 当前档。名单外的脏值（老版本写过、或手改过 plist）一律退回默认档，
    /// 同 `RowDensity.current` / `HomeCurrency.current` 的脏码校验。
    ///
    /// ⚠️ 形参默认值是 **suite**（不是 `.standard`）：这个键的家在 App Group，
    /// 裸读 `.standard` 会恒答默认档（同 `ApproxSymbol.isOn` 那条判档的理由）。
    static func current(_ defaults: UserDefaults = suite) -> WidgetBarGranularity {
        guard let raw = defaults.string(forKey: storageKey),
              let granularity = WidgetBarGranularity(rawValue: raw) else {
            return defaultGranularity
        }
        return granularity
    }

    /// 唯一写入点（同 `RowDensity.set` / `ApproxSymbol.set` 的纪律）。
    ///
    /// ⚠️ 参数类型就是枚举 = 值域校验由**编译期**承担；AI 那条路进来的是字符串，
    /// 闸门在 `CapabilityGuard.widgetBars`（认不出就拒）。
    static func set(_ granularity: WidgetBarGranularity, _ defaults: UserDefaults = suite) {
        defaults.set(granularity.rawValue, forKey: storageKey)
    }

    /// 设置页那一行右边印的值（同 `RowDensity.settingsValueText`：**两档各一句字面量**）。
    ///
    /// ⚠️ 「按月 / 按天」是**时间刻度**不是「月度/每日」—— 与账单页日头、分析页月刻度
    /// 那两套既有说法同一族词（⛔ 别造「月视图 / 日视图」这种新词）。
    func settingsValueText(_ lang: String) -> String {
        switch self {
        case .monthly: return L("按月", "By month", lang)
        case .daily:   return L("按天", "By day", lang)
        }
    }
}
