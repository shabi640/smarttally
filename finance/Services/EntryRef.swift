//
//  EntryRef.swift
//  finance
//
//  **单笔身份的定位层**（AI 全功能覆盖 · 波 4 · B4-01，蓝图
//  `docs/ai-coverage-blueprint-2026-09-01.md` §3 波4 表那一行）。
//
//  ⭐⭐ **这一层只回答一个问题：「你说的是哪一笔？」——
//     答不出唯一一笔就当场拒，⛔ 绝不静默挑一个。**
//     它不改任何一笔账、不写任何一个字节、不认识任何一条能力
//     （`deleteOne` / `setField` / 保修 / 报销差额 / 门 A 是 B4-02…B4-06 的活）。
//
//  ## ⚠️⚠️ 与 `needsNarrowerScope` 的失败方向**相反** —— 改这个文件之前先读懂这一段
//
//  两条闸都长得像「范围不够清楚就别动手」，但它们挡的是**两种相反的错**：
//
//  | | `LedgerEditRules.unsupported` → `.needsNarrowerScope` | 本文件 `EntryRefRules.resolve` |
//  |---|---|---|
//  | 挡的错 | **改太多**（一句话改掉这段时间的每一笔） | **改错那一个**（一句话改掉不是他说的那一笔） |
//  | 判据 | `LedgerEditRequest.hasScope` —— 「一维筛选都没有」 | **命中数 ≠ 1** |
//  | 输入 | 只有请求参数，**签名里没有账本**（结构上读不到数据） | **必须读账本**（数不出来就答不了） |
//  | 越宽越 | 危险 | 安全（宽 ⇒ 命中多 ⇒ 拒） |
//  | 越窄越 | 安全 | **危险**（窄 ⇒ 恰好命中 1 笔 ⇒ 放行，而那一笔可能不是他说的） |
//
//  ⛔⛔ **两条闸不许共用判据**，三条具体的禁令（每一条都有一个反面例子）：
//   ① ⛔ 别把 `hasScope` 抄进这一层当前置闸。反例：账本里**只有一笔**账、用户说
//      「把那笔删掉」——`hasScope == false`（那一层拒），而这一层命中恰好 1 笔
//      ⇒ **放行是对的**，抄过来就是一次误拒。
//   ② ⛔ 别把「命中数」抄进 `unsupported`。反例：商户 = `Tesco` 是一个货真价实的
//      筛选维（那一层放行，也**应该**放行 —— 批量改 12 笔 Tesco 是正当请求），
//      而这一层在同一句话上命中 12 笔 ⇒ **拒**。两条闸在同一句话上给相反的答案，
//      这正是「不共用判据」的可测形态（`EntryRefGateSeparationTests` 逐条钉着）。
//   ③ ⛔ 拒绝话术也不许共用：那一层说「说清楚是哪家店或哪个分类」（**加一个条件**），
//      这一层说「对上了这 N 笔，说个金额或日期把它缩到一笔」（**把已有条件收到唯一**）。
//      用户必须能从话里读出自己踩的是哪一条。
//
//  ## ⭐ 四件现成的件，⛔ 一件都别造第二份
//
//   · **筛选维** —— `EntryScope` 的每一维都直接落进 `LedgerRowMatcher`
//     （与「查」「改」两条路**同一份过滤实现**）；
//   · **`LedgerRowMatcher`** —— 商户子串 / 借贷行词边界 / 账户折叠键 / 金额 `abs` 口径，
//     一行代码都不重写；
//   · **确认卡** —— 预览行是 `BulkSampleRow`（确认卡样本行那一份），
//     ⛔ 不为「印那一笔」另造一个行类型；
//   · **`BulkRestoreEntry` 的身份口径** —— 这一层交出去的是 `Transaction.id`（UUID），
//     与 `LoggedEntryPayload.transactionID` 是同一格；⛔ 不是 `PersistentIdentifier`
//     （理由逐字在 `BulkRestoreEntry` 那块碑上：进 JSON 太长、换容器整批失效）。
//
//  ## ⚠️ 这一层**没有**的东西（⛔ 别顺手加）
//
//   · ⛔ 没有 `hasScope` / `isExplicitlyEverything`：见上表；
//   · ⛔ 没有「零筛选维直接拒」的前置闸：见禁令 ①；
//   · ⛔ 没有默认时段（`EntryScope.period` 默认 `.allTime`，与 `LedgerEditRequest`
//     默认 `.thisPeriod` **刻意相反**，理由写在那一格上）；
//   · ⛔ 没有复合指法（「先按回执再按筛选维」）：见 `EntryRef` 那段碑。
//

import Foundation

// MARK: - 1. 三种指法

/// 用户在一句话里**指一笔账**的三种说法。
///
/// ⚠️⚠️ **三条互斥，⛔ 不许复合。** 一句「把刚才星巴克那笔删掉」只能造出**一个** ref：
/// 说得出筛选维就走 `.byFilter`（「刚才」在那句话里是**修饰语不是判据**）。
/// ⛔ 别做成「先按回执定位、再拿筛选维验一次」—— 那是同一句话上的两个判据，
/// 而两个判据必然漂（本仓已经为这件事立过四次碑：`MerchantHistoryPreview` /
/// `CategoryRenamePlan` / `historyRecategorizeCandidates` / `BulkLedgerEdit`）。
/// 2026-10-01（20:34Z 答复，拍板单 11e）用户同意增加回执校验：原话点名的商户（eca416e3 落地）或时段
/// （2026-10-13 B095 ③ 落地，`EntryEditRules.receiptPeriodVetoes`）与回执行对不上就拒绝；物品那半不做（碑在那里）。
/// 校验位于 TransactionManager.singleEntryPlan，只能否决；不预筛行、不改成 byFilter/latest。
enum EntryRef: Equatable, Sendable {

    /// 「刚才那笔」——**本次会话的回执上那一笔**（`LoggedEntryPayload.transactionID`）。
    ///
    /// ## ⭐⭐ 裁定（2026-09-02 · B4-01）：「刚才那笔」= 回执那一笔，⛔ 不是「账本里 createdAt 最新的那一笔」
    ///
    /// 蓝图把这两种读法摆出来要实装批裁定。实读之后取**回执**，三条理由：
    ///  ① **仓里已经有一份在案的「刚才」**：`AssistantThread` 那条「撤销刚才那个」
    ///     只对**已落库的回执**成立，对着别的卡一律「算了」（`AssistantThreadTests`
    ///     那张输入类 B 的表逐行钉着）。再给「刚才」造第二种口径 = 同一个词在同一条
    ///     对话里指两样东西。
    ///  ② **失败方向不对称**：回执那条路只会**拒**（这次会话没记过账 ⇒ 说不出来）；
    ///     createdAt 那条路会**中**——中在一笔 AI 从没碰过的账上。本仓的头号入口
    ///     恰恰是控制中心那颗一键记账，用户完全可能在两句话之间从 widget 记一笔，
    ///     那时「账本里最新的那一笔」与他嘴里的「刚才那笔」不是同一笔。
    ///  ③ **凭据是现成的**：`AssistantActionRecord.entry` 那一格里就存着
    ///     `transactionID`，零新持久化。
    ///
    /// ⭐ 但**不是**只认回执就完了 —— 还要过一道**校验**：回执那一笔必须**仍然是**
    /// 账本里最后写进去的那一笔（`createdAt` 最大）。不是的话说明这中间又有别的写入
    /// ⇒ 「刚才」在这本账上指不出唯一一笔 ⇒ `.staleReceipt` 当场拒，**把两笔都印出来**
    /// 让用户挑。⇒ 这条裁定的完整形态是：**回执当判据、账本当校验，两者不一致就拒。**
    ///
    /// ⚠️ 关联值是 `UUID?` 而不是 `UUID`，⛔ 别把它改成非 Optional：
    /// 「这次会话还没有回执」是一个**必须答得出的输入**（落 `.noReceipt`），
    /// 而不是一个让上层去猜的空档 —— 上层拿不到回执时若允许它静默降级成
    /// `.latest(1)`，那正是「改错那一个」的入口。
    ///
    /// ⚠️ 这一档**不管流水页那颗撤销按钮**：用户在那儿点的是一条**具名记录**，
    /// 没有「刚才」的歧义，那条路照旧走 `SmartSettingsView.deleteLoggedEntry`。
    case justLogged(UUID?)

    /// 「最新一笔 / 最后那笔」——**按记账时刻倒数第 n 笔**（`n` 从 1 起）。
    ///
    /// ## ⭐ 裁定：顺序判据取 `createdAt`（记账时刻），⛔ 不取 `date`（交易日期）
    ///
    ///  ① `createdAt` 是**写入侧唯一设定**的一格，用户改不了；`date` 是账单上印的
    ///     那个日子，用户在表单里随手就能改成任何一天；
    ///  ② 仓里已有的两支「最新的一行」探针 —— 账单页的 `TransactionListView.newestProbe`
    ///     与照它写的 `SettingsView.newestProbe` —— **都**按 `createdAt` 倒序。
    ///     取 `date` 就是造第三份口径；
    ///     ⚠️ 2026-09-21 订正：这里原来点的是「记」动词回执那一支
    ///     （`SmartSettingsView.newestLedgerEntry()`）—— 它**已经撤了**（回执改成按交接
    ///     token 认领，墓碑在那个文件里）。⭐ 论证不受影响：设置页那一支当时没点到，
    ///     同口径的探针数目仍是两支。
    ///  ③ `date` 是**日粒度**：同一天记 5 笔，`date` 上就有 5 个并列，
    ///     「最新」在那一档上根本说不出是哪一笔。
    ///
    /// ⚠️ **代价如实记（⛔ 别偷偷补一道闸把它盖住）**：账单页那一列按 `date` 排，
    /// 所以一笔**补记的旧账**（date 是上周、createdAt 是刚才）在屏幕上不在最上面，
    /// 而 `.latest(1)` 指的就是它。这一处不对称由**预览行**兜住 ——
    /// 确认卡上印着商户/金额/日期，用户一眼看得出指错了没有
    /// （逐字照 `BulkSampleRow` 那块碑：「样本行不是装饰，是这张卡的安全底座」）。
    /// ⛔ 别为此引入「屏幕序」当第二判据：那就是第三份口径。
    ///
    /// ⚠️ 并列同刻算**多笔命中**（`.tooMany`）：批量写入（导入 / 逐期确认周期账）
    /// 能造出 `createdAt` 完全相同的行，那时「最后那一笔」本身就不唯一。
    case latest(Int)

    /// 「星巴克那笔 / 上个月那笔 250 欧的」——**现有筛选维圈出来的那一笔**。
    case byFilter(EntryScope)
}

// MARK: - 2. 筛选维

/// 一次单笔定位的筛选条件。
///
/// ⭐⭐ **每一维都直接落进 `LedgerRowMatcher`**（`matcher` 那个属性就是全部实现）——
/// 与「查」「改」两条路**同一份过滤**。⛔ 别在这里加一维 matcher 没有的东西：
/// 那一刻起「上个月在 Tesco 花了多少」与「上个月 Tesco 那笔」就会圈到不同的账。
///
/// ⭐ 它比 `LedgerEditRequest` **多两维**，两维都是 matcher 本来就有的：
///  · **`currency`** —— `LedgerEditRequest` 没有币种维，而那正是门 A
///    （`settleWithRepayment`）进不了「改」动词的**第一条在案理由**
///    （`LedgerEditAction.settle` 那块碑）。单笔/单桶的身份天然含币种 ⇒ 这一层给它；
///  · **`settleState`** —— 「还没报回来的那笔星巴克」是一句正当的单笔话，
///    而 B4-05（报销差额）定位的正是一笔**未结清**的垫付。
///
/// ⛔ 它**没有** `hasScope` / `isExplicitlyEverything`：见文件头禁令 ①。
/// 「一维都没说」在这一层**不是**拒绝理由 —— 账本里只有一笔账时，
/// 「把那笔删掉」命中恰好 1 笔，放行是对的。
struct EntryScope: Equatable, Sendable {

    /// 时段。
    ///
    /// ⚠️⚠️ **默认 `.allTime`，与 `LedgerEditRequest.period` 默认 `.thisPeriod`
    /// 刻意相反**，⛔ 别为了「两处一致」把它改成 `.thisPeriod`：
    /// 在那一层时段是**保护**（收窄 = 少改几笔 = 更安全）；
    /// 在这一层时段是**选中判据**（收窄 = 更容易恰好命中 1 笔 = 更容易改错那一个）。
    /// 替用户默认加一个他没说出口的时段，等于把一次安全的「命中 12 笔 ⇒ 拒」
    /// 偷偷换成一次「命中 1 笔 ⇒ 改」。⇒ 这是「两条闸不共用判据」的第三个面。
    var period: LedgerQueryPeriod

    /// 限定商户（自由串，按行的档位分岔：普通行子串 / 借贷行词边界 —— 判据在 matcher）。
    var merchant: String?
    /// 限定分类（库里真实存在的分类名）。
    var category: String?
    /// 限定币种（ISO 4217）。⚠️ 归一化**逐字照 `LedgerRowMatcher.init(_ query:)`**
    /// （trim + 大写），⛔ 别只在这里做一半 —— matcher 里那道比较是全大写相等。
    var currency: String?
    /// 限定资金流动档。
    var kind: LedgerQueryKind?
    /// 限定结清状态（只对 `.reimbursable` / `.loan` 两档有意义，判据在 matcher）。
    var settleState: LedgerQuerySettleState?
    /// 限定储值账户（判据是**折叠键相等**，⛔ 不是子串 —— 碑在 matcher 那一格）。
    var account: String?
    /// **一张卡都没归**（与 `account` 互斥，两者同时给出时筛出来恒空）。
    var accountIsEmpty: Bool
    /// 金额下界 / 上界（口径 `abs(金额)`，与查/改两条路同一份）。
    var amountAbove: LedgerAmountBound?
    var amountBelow: LedgerAmountBound?

    init(period: LedgerQueryPeriod = .allTime,
         merchant: String? = nil,
         category: String? = nil,
         currency: String? = nil,
         kind: LedgerQueryKind? = nil,
         settleState: LedgerQuerySettleState? = nil,
         account: String? = nil,
         accountIsEmpty: Bool = false,
         amountAbove: LedgerAmountBound? = nil,
         amountBelow: LedgerAmountBound? = nil) {
        self.period = period
        self.merchant = merchant
        self.category = category
        self.currency = currency
        self.kind = kind
        self.settleState = settleState
        self.account = account
        self.accountIsEmpty = accountIsEmpty
        self.amountAbove = amountAbove
        self.amountBelow = amountBelow
    }

    /// ⭐ **这一维到那一维的全部实现就是这一段** —— ⛔ 别在任何调用点另写一次过滤。
    var matcher: LedgerRowMatcher {
        LedgerRowMatcher(category: category,
                         currency: currency?
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                            .uppercased(),
                         merchant: merchant,
                         kind: kind,
                         settleState: settleState,
                         account: account,
                         accountIsEmpty: accountIsEmpty,
                         amountAbove: amountAbove,
                         amountBelow: amountBelow)
    }
}

// MARK: - 3. 一行候选账

/// 定位层看得见的**一行账**（值类型快照）。
///
/// ⚠️ 值类型而不是 `Transaction`：判据要能在零 SwiftData 的情况下穷举测试，
/// 而卡片挂在对话流里时原对象可能已经被删掉（同 `BulkSampleRow` / `LedgerQueryEntry`
/// 那条理由）。⛔ 别让这一层直接吃 `[Transaction]`。
///
/// ⚠️ 这里的每一格**都是判据的输入**（`matches` 那七个参数 + 两个排序键），
/// ⛔ 别顺手加展示用的格子（备注 / 共享标 / 税务标 …）——
/// 那些是「改那一笔」的事，属于 B4-03 的入参，不属于「指哪一笔」。
struct EntryCandidate: Equatable, Sendable, Identifiable {
    /// `Transaction.id`。⭐ 这一层交出去的身份就是它（与
    /// `LoggedEntryPayload.transactionID` 同一格），⛔ 不是 `PersistentIdentifier`。
    let id: UUID
    /// 交易日期（账单上印的那个日子）。⚠️ ⛔ 不是排序判据 —— 碑在 `EntryRef.latest`。
    let date: Date
    /// 记账时刻。⭐ `.latest` / `.justLogged` 的**唯一**排序判据。
    let createdAt: Date
    let merchant: String
    let category: String
    let currency: String
    /// **带符号**（退款是负数）。matcher 的金额两维口径是 `abs`，那道 `abs` 在 matcher 里。
    let amount: Double
    /// `Transaction.entryKind` **原样那一格**（⛔ 别先折成枚举）。
    let entryKind: String?
    let settledAt: Date?
    let accountName: String?

    init(id: UUID,
         date: Date,
         createdAt: Date,
         merchant: String,
         category: String,
         currency: String,
         amount: Double,
         entryKind: String? = nil,
         settledAt: Date? = nil,
         accountName: String? = nil) {
        self.id = id
        self.date = date
        self.createdAt = createdAt
        self.merchant = merchant
        self.category = category
        self.currency = currency
        self.amount = amount
        self.entryKind = entryKind
        self.settledAt = settledAt
        self.accountName = accountName
    }

    /// 卡上印的那一行。⭐ **复用确认卡的样本行类型**，⛔ 不为「印那一笔」另造一个。
    /// ⚠️ `id` 原样传下去（`BulkSampleRow.id` 默认是一个新 UUID）——
    /// 这一层印出来的那一行必须能指回它说的那一笔。
    var preview: BulkSampleRow {
        BulkSampleRow(id: id, date: date, merchant: merchant, category: category,
                      currency: currency, amount: amount)
    }
}

extension EntryCandidate {
    /// 从库里那一行取快照。⚠️ **逐格照抄，⛔ 不在这里做任何折算/归一化** ——
    /// 归一化全在 `LedgerRowMatcher` 里（那是唯一一份）。
    init(_ txn: Transaction) {
        self.init(id: txn.id,
                  date: txn.date,
                  createdAt: txn.createdAt,
                  merchant: txn.merchant,
                  category: txn.category,
                  currency: txn.currencyCode,
                  amount: txn.amount,
                  entryKind: txn.entryKind,
                  settledAt: txn.settledAt,
                  accountName: txn.accountName)
    }
}

// MARK: - 4. 拒绝边界

/// 这一层**指不出唯一一笔**的十种收场（波 4 落地时八种；2026-10-02 加回执商户校验、2026-10-13 加回执时段否决）。
///
/// ⭐ 判据（这张枚举）在这里、**话术在 `SmartSettingsView`**（`L()`）——
/// 与 `LedgerEditRefusal` / `LedgerQueryRefusal` 的分工逐字相同。
///
/// ⚠️⚠️ **每一条话术都必须给出路**（照仓里既有拒绝卡的形态：说清为什么拒 +
/// 用户该怎么再说一次）。⛔ 「我不确定」这种把问题原样退回去的话一条都不许有。
/// 每一档该说什么写在它自己的注释里 —— 那是给 B4-02 写话术的人看的**派工书**。
///
/// ⚠️ `String` + `CaseIterable`：话术那一侧靠穷举 `switch` 保证「加一档就编译期红」
/// （同 `LedgerEditRefusal`）。证据（印哪几行）在 `EntryRefRejection`，⛔ 不塞进枚举关联值。
/// ⚠️ 2026-09-28 UI 简化第三轮（规格：拒绝话术 = 限制事实 + 下一步，⛔ 不自我辩解、不拟人）：
///   助手页那一族话术整批缩短了（`SmartSettingsView` 的 `EntryRefusalCopy.entryRef`）。下面各档「出路」里
///   引号中的字是当年的**派工稿**，今天屏幕上的字以 `EntryRefusalCopy` 为准 —— 给哪一条下一步没变。
enum EntryRefRefusal: String, CaseIterable, Sendable, Hashable {

    /// 账本里一笔账都没有。
    /// **出路**：先记一笔（「说一句『星巴克 32』我就替你记下」）。
    case emptyLedger

    /// 筛选维一笔都没对上。
    /// **出路**：说清是哪家店 / 换个时段（「上个月的星巴克那笔」）。
    /// ⚠️ ⛔ 别把这一句写成 `needsNarrowerScope` 那句「说清楚是哪家店或哪个分类」——
    /// 用户在这里**已经说了**条件，只是没对上；照抄那句会让他以为自己什么都没说。
    case noMatch

    /// 回执存在，但原话点名的商户与这一行不匹配；不能改为选中其他行。
    case receiptMerchantMismatch

    /// ⭐ B095 ③（2026-10-13，2026-10-01 用户批的 11e 时段那一半）：回执存在，但原话点的时段与这一行的日期对不上，
    /// 或那段时间读不出来（诱饵「上上周」/ 滚动天窗 / 具体日期）。⛔ 只拒、不改为选中其他行（与上一档同一条纪律）。
    /// **出路**：打开要改的那一笔再试（同上一档）。
    case receiptPeriodMismatch

    /// ⭐⭐ **本层的核心闸：对上了不止一笔。**
    /// **出路**：把命中的前几笔**印出来**（`EntryRefRejection.samples`），
    /// 然后说「说个金额或日期把它缩到一笔」——⛔ 不是「说清楚是哪家店」（他说了）。
    /// ⚠️ 「同刻并列」也落这一档（两笔账的 `createdAt` 一模一样，见 `EntryRef.latest`）。
    case tooMany

    /// 「倒数第 n 笔」，而账本一共不到 n 笔。
    /// **出路**：如实说账本里一共几笔。
    case notEnoughEntries

    /// `.latest(n)` 的 `n < 1`。
    /// ⚠️ 上层正常构造不出来 —— 但纯函数必须答得出，⛔ 不许静默折成 1
    /// （那就是「静默挑一个」）。**出路**：让上层修参数，卡上说「这句话我没读懂」。
    case badIndex

    /// 说了「刚才那笔」，而这次会话还没有回执。
    /// **出路**：「这次对话里我还没替你记过账；你说的那一笔是哪家店？」
    /// ⚠️ ⛔ 绝不静默降级成 `.latest(1)` —— 碑在 `EntryRef.justLogged`。
    case noReceipt

    /// 回执指的那一笔已经不在账本里了（被删掉 / 换了容器）。
    /// **出路**：照 `SmartSettingsView.deleteLoggedEntry` 里那句现成的
    /// 「那一笔已经不在账本里了。」——⛔ 别另写一句。
    case receiptGone

    /// 回执之后又有别的写入 ⇒ 「刚才」指不出唯一一笔。
    /// **出路**：`samples` 里**恰好两行**（回执那一笔 + 最后写进去的那一笔），
    /// 印出来让用户挑：「你说的是这一笔还是这一笔？」
    case staleReceipt
}

/// 一次拒绝的**全部证据**。⛔ 卡上印的每一个数都来自这里，别在视图层重算。
struct EntryRefRejection: Equatable, Sendable {
    let refusal: EntryRefRefusal
    /// 对上了几笔。⚠️ `.tooMany` 是真实命中数（可能远大于 `samples.count`）；
    /// 其余档为 0（`.staleReceipt` 记 2 —— 那是「两个候选」）。
    let matchedCount: Int
    /// 卡上印的那几行。**语义按档固定，逐档由测试钉着**：
    ///  · `.tooMany` —— 命中里最靠前的 ≤ `BulkEditLimits.sampleCount` 行
    ///    （⭐ 顺序与确认卡样本行同一条，见 `EntryRefRules.previewOrder`）；
    ///  · `.staleReceipt` —— **恰好两行**：`[0]` = 回执那一笔，`[1]` = 最后写进去的那一笔；
    ///  · 其余档 —— 空。
    let samples: [BulkSampleRow]
    /// 账本里一共几笔（`.emptyLedger` / `.notEnoughEntries` 那两句话要用）。
    let ledgerCount: Int
}

/// 定位的结果。
enum EntryRefOutcome: Equatable, Sendable {
    /// ⭐ 只有**恰好一笔**才走这一支。
    case resolved(EntryRefMatch)
    case refused(EntryRefRejection)
}

/// 指到的那一笔。
struct EntryRefMatch: Equatable, Sendable {
    /// `Transaction.id` —— 下一步（删 / 改 / 补一行）拿它去库里找那一行。
    let id: UUID
    /// 卡上印的那一行（商户 / 金额 / 日期 / 分类 / 币种）。
    /// ⭐ **它不是装饰**：这一层唯一的兜底就是「让用户看得见 AI 指的是哪一笔」。
    let preview: BulkSampleRow
}

// MARK: - 5. 判据（纯函数，零模型、零 SwiftData —— 穷举测试钉在这一层）

enum EntryRefRules {

    /// **选中判据的排序**：记账时刻倒序。
    ///
    /// ⚠️ ⛔ 不带任何兜底 tiebreak（id / 商户名 …）：`createdAt` 并列时
    /// 「最后那一笔」本身就不唯一，那时该做的是**拒**（`.tooMany`），
    /// ⛔ 不是用一个用户看不见的键把并列悄悄排开 —— 那就是「静默挑一个」。
    /// ⇒ 这里只需要一个**稳定**排序（Swift 的 `sorted(by:)` 不保证稳定，
    /// 所以并列的先后**不许被任何判据依赖**，见 `resolve` 里那道并列闸）。
    static func recordOrder(_ rows: [EntryCandidate]) -> [EntryCandidate] {
        rows.sorted { $0.createdAt > $1.createdAt }
    }

    /// **印法的排序**：交易日期倒序、同日再按记账时刻倒序。
    ///
    /// ⭐ 与 `TransactionManager.bulkCandidates` 共用 `previewPrecedes`
    /// （确认卡样本行的在案口径：「样本行要印**最近的几笔**」）——
    /// 两处印的是同一种东西（「这是哪几笔」），必须同一个顺序。
    /// ⚠️ `EntryRefOrderParityTests` 拿同一组行对拍这两条路，改一处另一处就红。
    /// ⛔ 别把它与 `recordOrder` 合成一条：一个是**选中判据**、一个是**印法**，
    /// 合并之后 `.latest` 的语义会被样本行的排版需求牵着走。
    static func previewOrder(_ rows: [EntryCandidate]) -> [EntryCandidate] {
        rows.sorted { a, b in
            previewPrecedes(date: a.date, createdAt: a.createdAt, id: a.id,
                            otherDate: b.date, otherCreatedAt: b.createdAt, otherID: b.id)
        }
    }

    /// 展示顺序需要在两个时刻都并列时仍可复现。UUID 只参与印法，
    /// 不参与 `recordOrder` 或 `.latest` 的选中判据。
    static func previewPrecedes(date: Date, createdAt: Date, id: UUID,
                                otherDate: Date, otherCreatedAt: Date, otherID: UUID) -> Bool {
        if date != otherDate { return date > otherDate }
        if createdAt != otherCreatedAt { return createdAt > otherCreatedAt }
        return id.uuidString < otherID.uuidString
    }

    /// 指一笔账。⭐ **这一层唯一的出口。**
    ///
    /// - Parameters:
    ///   - rows: 账本快照。⚠️ 传**全量**（`.latest` 那一档要数遍整本账）——
    ///     调用方若要预先按时段收窄，必须用 `LedgerPeriodResolver.range` 那一份
    ///     （⛔ 不许第二份口径），且 `.latest` / `.justLogged` 两档不许预收窄。
    static func resolve(_ ref: EntryRef,
                        in rows: [EntryCandidate],
                        now: Date = Date(),
                        calendar: Calendar = .current,
                        startDay: Int = MonthPeriod.current) -> EntryRefOutcome {
        // 账本空 —— 三种指法一律先落这一档。⛔ 别让它掉进 `.noMatch`：
        // 「一笔都没对上，换个说法」对一本空账说是句废话。
        guard !rows.isEmpty else {
            return .refused(EntryRefRejection(refusal: .emptyLedger, matchedCount: 0,
                                              samples: [], ledgerCount: 0))
        }
        switch ref {
        case .justLogged(let id):   return resolveReceipt(id, in: rows)
        case .latest(let n):        return resolveLatest(n, in: rows)
        case .byFilter(let scope):
            return resolveFilter(scope, in: rows, now: now,
                                 calendar: calendar, startDay: startDay)
        }
    }

    // MARK: 5.1 「刚才那笔」

    private static func resolveReceipt(_ id: UUID?,
                                       in rows: [EntryCandidate]) -> EntryRefOutcome {
        func refuse(_ refusal: EntryRefRefusal,
                    matched: Int = 0,
                    samples: [BulkSampleRow] = []) -> EntryRefOutcome {
            .refused(EntryRefRejection(refusal: refusal, matchedCount: matched,
                                       samples: samples, ledgerCount: rows.count))
        }
        // ⛔ 拿不到回执时**不许**降级成 `.latest(1)`（碑在 `EntryRef.justLogged`）。
        guard let id else { return refuse(.noReceipt) }
        guard let receipt = rows.first(where: { $0.id == id }) else {
            return refuse(.receiptGone)
        }
        // 「最后写进去的那一笔」—— 与 `.latest(1)` **同一份**判据。
        let newest = newestRows(in: rows)
        // 并列同刻：连「最后写进去的」本身都不唯一。
        guard newest.count == 1, let last = newest.first else {
            return refuse(.tooMany, matched: newest.count,
                          samples: samplesFor(newest))
        }
        // ⭐ 回执当判据、账本当校验，两者不一致就拒（碑在 `EntryRef.justLogged`）。
        guard last.id == receipt.id else {
            return refuse(.staleReceipt, matched: 2,
                          samples: [receipt.preview, last.preview])
        }
        return .resolved(EntryRefMatch(id: receipt.id, preview: receipt.preview))
    }

    /// 记账时刻最大的那些行（⚠️ 复数 —— 并列是真实可达的，见 `EntryRef.latest`）。
    private static func newestRows(in rows: [EntryCandidate]) -> [EntryCandidate] {
        guard let top = rows.map(\.createdAt).max() else { return [] }
        return rows.filter { $0.createdAt == top }
    }

    // MARK: 5.2 「最新一笔 / 倒数第 n 笔」

    private static func resolveLatest(_ n: Int,
                                      in rows: [EntryCandidate]) -> EntryRefOutcome {
        func refuse(_ refusal: EntryRefRefusal,
                    matched: Int = 0,
                    samples: [BulkSampleRow] = []) -> EntryRefOutcome {
            .refused(EntryRefRejection(refusal: refusal, matchedCount: matched,
                                       samples: samples, ledgerCount: rows.count))
        }
        // ⛔ 不许把 0 / 负数静默折成 1。
        guard n >= 1 else { return refuse(.badIndex) }
        guard rows.count >= n else { return refuse(.notEnoughEntries) }
        let ordered = recordOrder(rows)
        // ⚠️ 判据是「与第 n 名**同刻**的行有几行」，⛔ 不是「排序之后取第 n 个」——
        //    后者会让并列的先后（一个用户看不见的、连稳定性都不保证的顺序）
        //    决定改哪一笔账。
        let anchor = ordered[n - 1].createdAt
        let tied = rows.filter { $0.createdAt == anchor }
        guard tied.count == 1, let hit = tied.first else {
            return refuse(.tooMany, matched: tied.count, samples: samplesFor(tied))
        }
        return .resolved(EntryRefMatch(id: hit.id, preview: hit.preview))
    }

    // MARK: 5.3 「星巴克那笔」

    private static func resolveFilter(_ scope: EntryScope,
                                      in rows: [EntryCandidate],
                                      now: Date,
                                      calendar: Calendar,
                                      startDay: Int) -> EntryRefOutcome {
        // ⭐ 时段走**唯一那份**解析器（与查/改两条路同一份）。
        let range = LedgerPeriodResolver.range(scope.period, now: now,
                                               calendar: calendar, startDay: startDay)
        let matcher = scope.matcher
        let hits = rows.filter { (row: EntryCandidate) -> Bool in
            if let range, row.date < range.start || row.date >= range.end { return false }
            return matcher.matches(merchant: row.merchant,
                                   category: row.category,
                                   currency: row.currency,
                                   amount: row.amount,
                                   entryKind: row.entryKind,
                                   settledAt: row.settledAt,
                                   accountName: row.accountName)
        }
        // ⭐⭐ 本层的闸：**命中数 ≠ 1 一律拒**。
        //    ⛔ 这里没有、也不许有一道「零筛选维就拒」的前置闸（文件头禁令 ①）。
        switch hits.count {
        case 0:
            return .refused(EntryRefRejection(refusal: .noMatch, matchedCount: 0,
                                              samples: [], ledgerCount: rows.count))
        case 1:
            let hit = hits[0]
            return .resolved(EntryRefMatch(id: hit.id, preview: hit.preview))
        default:
            return .refused(EntryRefRejection(refusal: .tooMany,
                                              matchedCount: hits.count,
                                              samples: samplesFor(hits),
                                              ledgerCount: rows.count))
        }
    }

    // MARK: 5.4 样本行

    /// 卡上印哪几行。⭐ 条数取 `BulkEditLimits.sampleCount`（确认卡那一份上限），
    /// ⛔ 别在这里另写一个 3。
    private static func samplesFor(_ rows: [EntryCandidate]) -> [BulkSampleRow] {
        previewOrder(rows).prefix(BulkEditLimits.sampleCount).map(\.preview)
    }
}
