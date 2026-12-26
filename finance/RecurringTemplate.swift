//
//  RecurringTemplate.swift
//  finance
//
//  周期账模板。
//
//  为什么必须有：主链路「截屏 → OCR → AI → 确认」优化的是有支付完成页的消费，
//  但金额占比最大的那一块 —— 房租、水电账单、订阅这类 Direct Debit 固定扣款 ——
//  根本不存在可截屏的页面，主链路对它们结构性失明（OPTIMIZATION.md §0.8）。
//  周期账模板就是给「没有屏幕的世界」补的入口：把固定支出登记成模板，
//  到期后由用户**逐期确认**补记进账本。
//
//  设计约束（和主链路同一条哲学）：
//  · **不做静默入账** —— 无确认不进账本。到期只是「可以记了」，不是「已经记了」。
//  · 错过多期时每确认一次只前进一期（`TransactionManager.logDueTemplate`），
//    让用户逐期过目，而不是一口气静默补完 N 笔。
//  · 模板本身不是账 —— 它只在被确认时经由 TransactionManager 的统一保存入口
//    生成一笔普通 Transaction（date = 该期到期日），此后与手记的账毫无区别。
//
//  period 用字符串而不是枚举：与「分类是数据行不是枚举」同一个理由 ——
//  @Model 存枚举要么靠 rawValue 要么靠 Codable，迁移时都比一个受校验的字符串脆。
//  合法取值钉死在 `RecurringTemplate.validPeriods`，写入口（add/update）负责校验。
//

import Foundation
import SwiftData

@Model
final class RecurringTemplate {
    var id: UUID
    /// 商户/收款方（例如 "Netflix"、"房东"）。
    var merchant: String
    /// 每期金额。正数 = 支出，负数 = 周期性入账（例如退税），0 非法。
    var amount: Double
    /// 币种（ISO 代码，例如 "GBP"）。
    var currency: String
    /// 分类。nil = 到期入账时按规则表推断。
    var categoryName: String?
    /// 周期："monthly" / "weekly" / "yearly"。合法值见 `validPeriods`。
    var period: String
    /// 下一次到期日。每确认（或跳过）一期就用 Calendar 前进一个周期。
    var nextDueDate: Date
    /// 暂停开关：关掉后不再出现在到期列表里，但模板保留（比如暂停中的订阅）。
    var isActive: Bool

    /// 这一档周期账的**日号**（1...31）。0 = 没有锚日，按旧行为走。
    ///
    /// **为什么必须持久化**（V3 的全部理由）：`nextDueDate` 加一个月遇到短月会被
    /// Calendar **钳位**（1/31 + 1 月 = 2/28），而钳位结果又被写回 `nextDueDate`
    /// 当成下一期的锚点 —— 日号只降不升，一次短月就**永久**掉一级：
    /// 1/31 → 2/28 → 3/28 → 4/28…。不必等二月：3/31 → 4/30 → 5/30 同样掉。
    /// 原始日号在第一次钳位时就丢了，表里没有第二个地方留着它，
    /// 所以这不是「算法写错了」，是**信息缺失** —— 只能加一列存下来。
    ///
    /// 写入口（`addTemplate` / `updateTemplate`）自动按所存 `nextDueDate` 的日号设置它，
    /// 视图层零改动；推进时由 `TransactionManager.advanceDueDate(_:period:anchorDay:)`
    /// 把它钳到目标月的实际天数（1/31 → 2/28 → **3/31**）。
    /// weekly 档不看它（周期是 7 天，没有「日号」这回事）。
    ///
    /// 默认值 0 只服务于 V2→V3 轻量迁移的占位；迁移的 didMigrate 会把存量行
    /// 回填成各自 `nextDueDate` 的日号。
    var anchorDay: Int = 0

    /// 这一档周期账到期入账时，那一笔账是**哪一种资金流动**（V6，2026-08-19 轮 R-R）。
    ///
    /// 值域 = `LedgerEntryKind` 的 rawValue，nil = 普通消费（房租/水电/订阅，也是全部
    /// 存量模板的真值）。`logDueTemplate` 原样把它带进落库的那一笔 —— ⛔ 这一列**不参与
    /// 任何判据**，它只是「到期时该给那一笔账写什么」的载体，「算不算进合计」的唯一入口
    /// 永远是 `LedgerEntryKind.counts(_:)`。
    ///
    /// **为什么必须持久化在模板上**（V6 的全部理由）：没有这一列，一条「每月 1 号自动存
    /// £200 进存钱目标」的 standing order 只能落成一笔普通消费 —— 于是这个 App 会报
    /// 「你这个月花了 £200 在存钱上」，正是 R-L 花一整个 schema 版本修掉的那句谎话，
    /// 只不过换到了周期账这条入口上。而它**没有零 schema 的正确解**：`upcomingRecurringTotal`
    /// 那块碑在 R-L 当时就写死了「⛔ 别用『在这里 filter 一下』糊过去 —— 模板上没有那一格，
    /// filter 无从判起」。
    ///
    /// ⭐⭐ **能选的档位是 `selectableKinds` 那个子集，⛔ 不是 `LedgerEntryKind.allCases`**
    /// （裁定与逐档理由写在那个常量上）。但这一列的**值域不做校验** —— 与
    /// `Transaction.entryKind` 逐字同一条纪律：一份来自更新版本的备份可能带着这里还
    /// 不认识的档位串，抹掉它才是真丢数据（碑在 `LedgerEntryKind.normalized`）。
    var entryKind: String?

    /// 到期入账那一笔属于**哪一张储值卡**（V8，2026-09-01 方案三 P2 W2）。
    ///
    /// 值域 = `Transaction.accountName`（用户自己给那张卡起的名字），nil = 不属于任何卡
    /// ——**也是全部存量模板的真值**（V8 之前这张表根本没有这一格，所以「用户从没说过
    /// 是哪张卡」是唯一诚实的读法；轻量迁移的判据逐字写在 `migrateV7toV8` 上）。
    ///
    /// **为什么必须持久化在模板上**（V8 的全部理由 —— 它是「孤儿充值黑洞」的病根本身）：
    /// V6 给了模板一格「这一笔是哪一种资金流动」，于是一条「每月给交通卡充 £30」的
    /// standing order 落库时带着 `topUp`、正确地退出了本月合计 —— 但那一笔**没有卡名**。
    /// 而储值卡那一页的余额是按 `accountName` 分桶算的（`StoredValueBalance.cards`），
    /// 于是这笔钱**既不进「已花」、也不进任何一张卡的余额**：它从两个屏幕上同时消失，
    /// 而 App 里没有任何东西解释它去了哪儿。⇒ 这不是实现 bug，是「档位不携带对端身份」
    /// 的必然产物（提案 §一），而它**没有零 schema 的正确解** —— 模板上没有那一格，
    /// 落账时就无从写起。
    ///
    /// ⚠️ 与 `entryKind` 同一条纪律：`logDueTemplate` **原样**把它带进落库的那一笔
    /// （走 `TransactionManager.save` 的 `accountName:` 形参 = 手记那一格的同一个入口），
    /// ⛔ 这一列**不参与任何判据** —— 「算不算进合计」的唯一入口永远是
    /// `LedgerEntryKind.counts(_:)`，「算进哪张卡」的唯一入口永远是 `StoredValueBalance`。
    /// ⚠️ 值域同样**不做校验**（trim + 空串折 nil 走 `LedgerEntryKind.normalized`，
    /// 与 `Transaction.accountName` 逐字同款）。
    ///
    /// ⭐ 表单侧它与 `entryKind` 是**同一次选择**的两半（那一行如今是「去向」，
    /// 控件与菜单构造见 `DestinationRow.swift`；落库计划走 `LedgerKindEdit.jointPlan`
    /// 那份联合计划 —— ⛔ 别在视图里给这两格各写一份 `.keep` 判据）。
    /// ⚠️ 今天菜单只给它**充值**那一档（`DestinationMenu.build` 的 `cardModes` 传
    /// `[.topUp]`），理由见下面 `selectableKinds` 末尾那段。
    var accountName: String?

    // MARK: - v7（StreetSchemaV1，契约 §1.2）—— 固定账单 / 自动进账，纯加法、全部带默认值
    //
    // 口径（C1 核对 `TransactionManager.advanceDueDate(_:period:anchorDay:)` 的现有实现后写下）：
    // · `isActive == false` = 「停掉」（27 屏「停掉的」一节；停掉的留着、随时再开）。
    // · `period` 在 v7 只用 `periodMonthly`（其余两档保留给导入 / 旧代码，不再有 UI 产生）。
    // · `anchorDay` 1…31：`advanceDueDate` 推进时把日号钳到 `min(anchorDay, 目标月天数)`，
    //   所以 29 / 30 / 31 在短月都落在月底；**31 = 每月最后一天**（1/31 → 2/28 → 3/31 → 4/30），
    //   这正是 35 屏「选 29、30、31 的月份不够长时，那个月按月底算」。0 = 没有锚日（旧行为）。
    // · 自动进账（工资 20 号自动进）= `entryKind == LedgerEntryKind.income.rawValue` 的模板。

    /// 先问我：到日子不自动打，掌柜贴纸条（49 / 50 屏）。false = 到日子自动打小票。
    var askFirst: Bool = false
    /// 上一次真的打出小票的时刻（自动打或「打这张」）。
    var lastPostedAt: Date? = nil
    /// 「这月没有就跳过」：被跳过的那一期的账期键（`PeriodEngine.key(for:)` 的格式）。nil = 没跳过。
    var skippedPeriodKey: String? = nil
    /// 账单备注（28 屏 NOTE「房东 · 自动缴」）。
    var note: String? = nil
    /// 算进电力（28 屏开关，默认不算：电力 = 预算减固定账单）。true ⇒ 到日子打出来的小票 `source = "bill-power"`
    /// （E2 的电力只排除 `source == "bill"`，这一张于是算进电力）。总控 11-09 拍板，主分支同名同默认值。
    var countsInPower: Bool = false

    /// 三种合法周期。
    static let periodMonthly = "monthly"
    static let periodWeekly = "weekly"
    static let periodYearly = "yearly"
    static let validPeriods: Set<String> = [periodMonthly, periodWeekly, periodYearly]

    /// ⭐⭐ **模板能选的资金流动档位 —— 全 App 唯一一份名单**（R-R 裁定，2026-08-19）。
    ///
    /// ⛔ **不是 `LedgerEntryKind.allCases`**，也不是「四个 S1 模块各给一档」。
    /// 分界线**不是「常不常见」，是「这一档的语义在一条模板上是不是完整的」**：
    ///
    /// ✅ **`topUp` / `savingsDeposit`（本名单）**：这两档只要「金额 + 收款方」就说完了 ——
    ///    钱进了**我自己名下的另一个格子**，那个格子由 `Transaction.accountName`（储值卡）
    ///    或存钱目标（单例）承载；而 standing order 的定义本身就是「每期金额固定」，
    ///    与周期账模板的形状严丝合缝。这也正是欧洲最常见的两条自动扣款：
    ///    每月定额转进存钱账户 / 交通卡·食堂卡自动充值。
    ///
    /// ❌ **`loan`（借还款）—— 硬否决，有可验证的灾难**：这一档的语义核心是**方向**，
    ///    而 `LedgerKindBridge` 的写侧**一律落 `loanOut`**（文件头 ①：方向由金额符号表达）。
    ///    模板上的符号已经被表单那颗「这是周期性收入」开关占走（支出/入账），
    ///    **没有第二格能表达方向**。后果不是「少一点信息」：`IOULedger` 的余额 = Σ amount，
    ///    于是一条最常见的周期性借贷 ——「每月还房贷 +£800」—— 会在借出借入页堆出
    ///    「银行欠我 £800 × N」，一条永远在增长、永远还不清的假债。
    ///
    /// ❌ **`reimbursable`（垫付）—— 软否决，可翻案**：这一档的语义核心是**结清**
    ///    （`Transaction.settledAt`），而「这一期回来了没有」与「下一期什么时候到」是两条
    ///    互不相干的时间线 —— 周期账的整条设计（逐期推进、错过多期就逐期补）没有一处
    ///    对得上它。更实的一条：垫付**每期金额都不同**，而那正是 `logDueTemplate` 的
    ///    `amountOverride` 存在的全部理由（「水电燃气这类账单每期金额都在变」）——
    ///    一条「金额每期都要改」的模板已经不是模板了。
    ///    ⭐ **翻案成本是零 schema**：`entryKind` 这一列的值域本来就不校验，
    ///    要加就是「这个名单里多一项 + 门控多认一个模块」，⛔ 不需要 V7。
    ///
    /// ⚠️ 顺序 = 上屏顺序（`LedgerQueryKind.allCases` 的声明序），**「普通」不在里面** ——
    /// 它由选择器自己排在第一位（同记账表单那一行的默认档「花掉」，P1 之前那颗选择器
    /// 叫 `LedgerKindRow`：默认档藏在最后会让每一次
    /// 「其实我不用改」都要先滚一遍）。
    ///
    /// ## ⚠️⚠️ 2026-09-01 P2 W2：**这份名单一个字没改，但它的表层换了**（⛔ 别照旧句子找 `Picker`）
    ///
    /// 周期账那一行已经和记账表单一样换成了「**去向**」（`LedgerDestination`，
    /// 菜单构造 `DestinationMenu.build`）：过滤的对象从「**档**」变成「**组与实例**」，
    /// 而这份名单正是那两个模块名单的来源 —— `DestinationMenu.ModuleFlags.recurring`
    /// 只开 `storedValue` / `savingsGoal` 两格，逐字对应这里的 `topUp` / `savingsDeposit`。
    /// ⇒ 「能选哪几档」这条裁定**被继承并升维**，⛔ 没有被推翻。
    ///
    /// ⭐⭐ **卡族只给「充进去」一个动作**（`cardModes: [.topUp]`，2026-09-01 W2 裁定）：
    /// 记账表单那边一张卡点开是两件事（充进去 / 用它付），而**「用它付」在一条模板上
    /// 不成立** —— 它落库是 `entryKind = nil` + 卡名，也就是一笔**普通消费**，
    /// 于是它与这份名单的判据（「这一档的语义在一条模板上是不是完整的」）无关，
    /// 却会静默地把一个**新的资金流动形态**塞进周期账（「每月从健身卡扣一次课时」）。
    /// 那是一个产品决定，本批⛔ 不替用户做；而且加它是**零 schema、零判据**的
    /// （`cardModes` 多一格而已），要做随时能做。
    /// ⇒ 今天模板上 `accountName != nil` ⟺ 那条模板是**充值**档（除非来自导入的备份 ——
    ///   那种组合**原样显示**（「用 X 付」）、保存不动时库内**零字节变化**，但机制随模块姿势
    ///   分两条：储值卡**关**着时 `DestinationMenu.derive` 落 `LedgerDestination.legacy`
    ///   兜底格（`jointPlan` 的 ②③ 让那两格 `.keep`）；**开**着时 `.plain` 分支派生成
    ///   `.card(_, .spend)`，而本菜单 `cardModes: [.topUp]` 的名单里没有这一格，
    ///   由 `Model.fallback`「名单外当前值兜一格」接住，保存走正路 `.set`、
    ///   写回与库内**相同的字节**。⛔ 别照旧句子只去 `.legacy` 那条路上找保护点）。
    ///
    /// ## ⭐⭐ v7（2026-11-09，契约 §1.2）：名单换成 **`[.income]`**（⛔ 别照上面的旧碑找 `topUp`）
    ///
    /// v7 砍掉了储值卡 / 课时卡（用户决策 #3），`topUp` 这一档**保留 case 但不再可选**
    /// （旧备份里的串原样保住，碑在 `LedgerEntryKind.normalized`）；存钱目标换成了金库
    /// （`VaultGoal` + 发工资后自动存，由 `VaultEngine` 打 `savingsDeposit` 小票，不走模板档位）。
    /// 模板上能选的只剩「**自动进账**」一档（27 屏「固定进账 · 工资 20 号」）——
    /// 普通固定账单（房租 / 订阅 / 电费）仍是 `entryKind == nil`，不在这个名单里，由选择器自己排第一。
    static let selectableKinds: [LedgerEntryKind] = [.income]

    init(merchant: String,
         amount: Double,
         currency: String,
         categoryName: String? = nil,
         period: String,
         nextDueDate: Date,
         isActive: Bool = true,
         anchorDay: Int = 0,
         entryKind: String? = nil,
         accountName: String? = nil,
         askFirst: Bool = false,
         lastPostedAt: Date? = nil,
         skippedPeriodKey: String? = nil,
         countsInPower: Bool = false,
         note: String? = nil) {
        self.id = UUID()
        self.merchant = merchant
        self.amount = amount
        self.currency = currency
        self.categoryName = categoryName
        self.period = period
        self.nextDueDate = nextDueDate
        self.isActive = isActive
        self.anchorDay = anchorDay
        self.entryKind = entryKind
        self.accountName = accountName
        self.askFirst = askFirst
        self.lastPostedAt = lastPostedAt
        self.skippedPeriodKey = skippedPeriodKey
        self.countsInPower = countsInPower
        self.note = note
    }
}
