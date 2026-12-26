//
//  LedgerEditSchema.swift
//  finance
//
//  「改」动词的第二跳：一句话 → **一次受约束的批量操作请求**。
//
//  ⭐⭐ **模型永远不看数据，也永远不写数据。** 它只在封闭词表里挑几个格子
//     （改还是删 / 哪一段时间 / 哪家店 / 哪个分类 / 改成哪个分类）；
//     选取哪些账、改成什么、写不写得进去，全部在代码侧（`BulkLedgerEdit` + 确认卡）。
//     ⛔ 别让它直接给出「要改的那几笔」—— 那等于把选取判据交给一个没读过账本的东西。
//
//  ⚠️ **这个文件刻意不依赖 App 的任何东西**（只 Foundation + FoundationModels），
//     理由与 `AssistantRouter.swift` / `AssistantDeltaSchema.swift` /
//     `LedgerQuerySchema.swift` 逐字相同：`scripts/ailab` 的评测台**直接编译这份源码**
//     （run.sh 的 `PRODUCTION_SOURCES`，⛔ 不 cp、不复刻）。所以这里
//     ⛔ 不许出现 `L()`（拒绝话术在 `SmartSettingsView`）、⛔ 不许 import SwiftUI/SwiftData、
//     ⛔ 不许引用 `MonthPeriod`/`TransactionManager`（时段解析在 `LedgerPeriodResolver`）。
//
//  ⭐ 复用两件已经在这个编译单元里的东西，⛔ 别再造一套：
//   · `LedgerQueryPeriod`（9 档时段词表）与 `LedgerQueryRules.periodPrior` —— 「上个月」
//     在查和改里必须是**同一段时间**，两份词表迟早会漂；
//   · `DeltaFieldPlan` / `DeltaFieldShape` / `DeltaRuntimeVocabulary`（一格长什么样）。
//
//  ⭐⭐ **本轮与 R-D 的一处根本差别，改这个文件之前必须读懂**：
//     查动词的闸门失败方向是「少过滤 → 答一个更宽的问题」，那一侧屏幕上看得见。
//     **改动词的同一个失败方向是「多改几百笔账」** —— 完全相反。所以：
//       ① 商户那一格被闸门丢掉时，⛔ 不许退化成「这段时间的全部账」，
//          而是 `.needsNarrowerScope` **当场拒绝**（`unsupported` 里那一条）；
//       ② 只有用户**自己说出**「所有账 / all my entries」时，零筛选维度才成立；
//       ③ `action` 那格的 anyOf 顺序把 `recategorize` 排在前面 —— 枚举偏置（P2）的
//          方向被刻意对齐到「猜错了也是猜成可撤销的那一个」，⛔ 不是随手排。
//

import Foundation
import FoundationModels

// MARK: - 1. 封闭词表

/// 这次批量要做的事。⛔ **只有两档，且都不含「改金额/改商户/改日期」** ——
/// 那些是「改一笔账」，账本里有正经入口（详情页的表单），
/// 由 `LedgerEditRefusal.fieldEdit` 当场指路。
///
/// ⭐ **顺序即偏置，而这里的偏置方向是安全而不是频次**（与 `LedgerQueryAggregate`
/// 刻意相反）：`recategorize` 可撤销、`delete` 不可撤销，所以把可撤销的那一档排在
/// 模型没有有效信号时会挑中的位置上。⛔ 别为了「删除更常见」把它挪到前面。
///
/// ⚠️ 2026-08-18 R-M0 加了三档，**`delete` 因此从第 2 位挪到了最后一位** ——
/// 这不是重排，是把同一条纪律贯彻到底：五个选项里唯一不可撤销的那一个，
/// 应当离「模型没信号时会挑中的位置」最远。⛔ 别把它挪回去。
/// ⚠️ 三个新档全部**可撤销**（逐笔旧值进 `BulkRestoreEntry`），所以它们排在哪都安全；
/// 排在 `recategorize` 之后是因为改分类仍是最常见的一次批量。
enum LedgerEditAction: String, CaseIterable, Sendable, Hashable {
    /// 批量改分类。可撤销（逐笔旧分类进操作流水）。
    case recategorize
    /// 批量改**资金流动档**（`Transaction.entryKind`）。可撤销（逐笔旧档进流水）。
    /// 「把这个月带报销字样的都标成垫付」/「这几笔不算垫付了」（后者 = `.plain`）。
    case setKind
    /// 批量**结清**（写 `Transaction.settledAt`）。可撤销（逐笔旧时刻进流水）。
    /// 「星巴克那笔报销回来了」/「跟老王的账结清了」。
    /// ⚠️ 反面（`.unsettle`）**刻意不进模型词表**：撤销条上有它，一个能被模型
    /// 说出口的「把结清标记抹掉」是一条没人会主动要、却很容易被误触发的路。
    ///
    /// ## ⭐⭐ 2026-09-01（用户拍板拆两扇门）：这一档**恒等于门 B**，⛔ 别让它去做门 A
    ///
    /// 借出借入那一行的左滑当天拆成两扇门（`finance/Services/IOUSettleLedger.swift`）：
    /// 门 A「钱到手了」= 记一笔真的还款 + 归档；门 B「算了」= **只**写 `settledAt`。
    /// 这一档写的一直是、也只会是 `settledAt` ⇒ **它就是门 B，语义一个字没改**，
    /// 而门 B 在界面上照旧在（只是那颗按钮改名叫「算了」）——
    /// ⛔ 所以它**没有**变成「一条用户界面上已不存在的语义」。
    ///
    /// **门 A ⛔ 结构上进不了这条路**，三条理由（⛔ 别想着给它开个口子）：
    /// ① `LedgerEditRequest` **没有币种维**，而门 A 绝不跨币种（宪章⑨）——
    ///    一句「跟老王的账结清了」在这条路上圈的是老王**所有币种**的行；
    /// ② 一次 `.settle` 可能同时圈到**报销行与借贷行**（「把上个月的都结清」），
    ///    而「记一笔还款」这件事只在借贷行上有定义；
    /// ③ 那张确认卡的契约是「**改** N 笔」（`bulkTitle`），门 A 会**新增** M 笔 ——
    ///    卡上没有一格能表达它，而「说改 N 笔 = 真改 N 笔」是这条路的地基。
    /// ⇒ 词表里那几个断言钱过手了的说法（「钱回来了」「还清了」「paid me back」…）
    ///   **刻意留着不删**：删了它们那些句子会掉进一次误拒或一次误判成改分类，
    ///   比落在门 B 上更坏。代价由确认卡付 —— `SmartSettingsView.bulkSettleLine`
    ///   在这一档上无条件印一句「只写记号、一分钱不动」，用户看得见就能取消。
    ///
    /// ## ⚠️ 2026-09-12：**它圈到报销行时同样只归档、⛔ 一分钱不记**
    ///
    /// 那一天 `reimbursable` 改判为**计入**当月支出，逐笔那条路（`settleClaim`，C 案）
    /// 会在结清的同时**记一行回款**把它抵回去。这一档⛔ 没有跟着变，理由与上面三条
    /// 逐字相同（无币种维 / 一次圈到两族行 / 卡上表达不了「新增 M 笔」）。
    /// ⇒ 用户对着报销行说「都结清了」，得到的是**门 B 的含义**：
    /// 那笔垫出去的钱**留在支出里**，只是这几笔从待办清单上消失。
    /// ⚠️ 这与改判前的行为**逐字相同**（当时垫付不计入，批量结清同样一分钱不动）——
    /// 变的是那句话今天的**后果**：改判前那笔钱本来就不在合计里，今天它在。
    case settle
    /// 批量改**储值账户名**（`Transaction.accountName`）。可撤销。
    /// 改名 / 合并 / 删除**全部**是这一条（合并 = 改成一个已存在的名字；删除 = 清空）。
    case setAccount
    /// 批量打/摘**共享标**（`Transaction.splitTag`，2026-09-02 波 3 · B3-02）。可撤销。
    ///
    /// ⚠️⚠️ **这一档是布尔，而库里那一格是 String?（值即分组名的位置）** ——
    /// 「把这些标成共享」不许把一行**已经带着分组名**（如 `trip-lisbon`）的账
    /// 抹成 `shared`，「取消共享」更不许把那个名字清掉。判据落在 `bulkCandidates`
    /// 的幂等闸上（值比较，逐字照表单 `commitEdit` 那条：**只有值真的会变的行才算命中**），
    /// ⛔ 别在 apply 那一侧补第二道 —— 那会让卡上的 N 与真改的行数对不上。
    case setSplit
    /// 批量打/摘**税务标**（`Transaction.taxTag`，2026-09-02 波 3 · B3-03）。可撤销。
    ///
    /// ⭐ 与 `.setKind` **逐字同构**（蓝图 §3 波3 表的原话）：一个筛选维 × 一个目标值，
    /// 逐笔旧值进 `BulkRestoreEntry`，落库点 `TransactionManager.setTaxTag` 那一格。
    /// ⚠️ 与 `.setSplit` 共用同一条「值比较闸」：库里那一格的契约值是
    /// `Transaction.taxRelevantTag`，而它的语义位置留给了「税年」——
    /// 「取消报税标」只摘得掉契约值那一种写法，别的串原样保住。
    case setTaxTag
    /// 批量删除。**不可撤销** —— 二次确认 + 卡上明说。
    case delete
}

// MARK: - 2. 一次批量操作请求

/// 一次批量操作的**全部参数**。⭐ 纯值类型：模型产出它、代码执行它、确认卡渲染它。
struct LedgerEditRequest: Equatable, Sendable {
    var action: LedgerEditAction
    /// 动作不能只来自模型猜测；此格仅用于解析后的拒绝，不进入生成契约。
    var hasUnstatedAction = false
    /// 仅代码侧的安全标志，不进入模型 schema 或账本存储。
    var hasCrossClauseScope = false
    /// 仅代码侧的安全标志（B095 ②）：这是一次批量删除，而原话点了一段词表表达不了的时段。
    /// 由 `LedgerEditRules.resolve` 设，`unsupported` 读成 `.unreadableDeletePeriod`。
    var hasUnreadablePeriod = false
    /// 仅代码侧的安全标志（B097 ②，2026-10-19）：**删除以外**的批量动作（改分类 / 改档位 / 结清 / 改账户 / 共享 / 报税标），
    /// 原话点了一段词表表达不了的时段。由 `LedgerEditRules.resolve` 设（判据与删除那一格同一份
    /// `LedgerQueryRules.mentionsUnsupportedPeriod`），`unsupported` 读成 `.unsupportedPeriod`。
    var hasUnsupportedPeriod = false
    /// 时段（9 档，与「查」共用同一张词表）。
    var period: LedgerQueryPeriod
    /// 限定商户（自由串，**按行的档位分岔**：普通/报销/储值行子串匹配、
    /// 借贷行词边界（R-X，同姓不互圈）—— 判据只有 `LedgerRowMatcher` 一份）。
    var merchant: String?
    /// 限定分类（库里真实存在的分类名）。
    var category: String?
    /// 改成哪个分类。`recategorize` 必填、`delete` 必空（`unsupported` 钉着）。
    var targetCategory: String?
    /// 限定**资金流动档**（R-M0）。⚠️ 它既是筛选维度（「把那些垫付都结清」），
    /// 也是 `.setKind` 的**目标值** —— 两个角色由 `action` 分开（见 `targetKind`）。
    var kind: LedgerQueryKind?
    /// 限定**储值账户**（R-M0）。筛选维度：「健身卡那些账」。
    var account: String?
    /// `.setKind` 要改成的那一档。
    var targetKind: LedgerQueryKind?
    /// `.setAccount` 要改成的那个账户名。nil + `clearsAccount == false` = 没说清楚。
    var targetAccount: String?
    /// `.setAccount` 的「清空」档（「这几笔不属于健身卡」）。
    /// ⭐ 单独一格而不是「`targetAccount == nil` 就当清空」：后者会让**漏抽**
    /// （模型没给出账户名）与**明确要求清空**长得一模一样，而前者该拒绝、后者该执行。
    var clearsAccount: Bool
    /// **筛选维：这一批账「一张卡都没归」**（2026-09-02 波 3 · B3-04）。
    ///
    /// ⭐ 门面句「把那批没卡名的归到健身卡」——⛔ 它不是 `account == nil`
    /// （那是「这一维没说」），而是一个**说出口的条件**，所以要单独一格、
    /// 且必须算进 `hasScope`：不算的话这一句会撞上零筛选维那道咽喉被误拒。
    /// ⚠️ 与 `account` **互斥**（`resolve` 里：说了「没卡名」就 ⛔ 不再取卡名）——
    /// 两者同时成立时筛出来恒空，而那种错在卡上表现为「0 笔」，看不出是判据打架。
    var accountIsEmpty: Bool
    /// `.setSplit` 的目标值（true = 标成共享，false = 取消共享）。
    var targetSplit: Bool?
    /// `.setTaxTag` 的目标值（true = 标上报税要用，false = 取消）。
    var targetTaxTag: Bool?
    /// 用户**自己说出**了「所有账 / all my entries」这类全量措辞。
    /// ⭐ 这是唯一允许「零筛选维度」的口子（见文件头 ②）。
    var isExplicitlyEverything: Bool
    /// 金额下界 / 上界（W3，审计缺口⑧）。⚠️ 与查动词**同一份解析器**
    /// （`LedgerQueryRules.amountBounds`）与**同一份判据**（`LedgerRowMatcher`，
    /// 口径 `abs(金额)`）—— 「超过 100 的」在查和改里必须是同一批账。
    var amountAbove: LedgerAmountBound?
    var amountBelow: LedgerAmountBound?
    /// ⭐⭐ 用户在拿一个**金额形容词**当筛选维（「big entries」「大额的」），
    /// 而这个 App 没有「大 / 小」这个维度 —— 落点必须是 `.amountSelection` 那条**点名的**拒绝。
    ///
    /// ⛔⛔ **别把它读成「把商户那一格抹掉就行了」**（2026-09-06 对抗验伪当场打出来的）：
    /// `unsupported` 那道范围咽喉是**合取**的（`!hasScope && !isExplicitlyEverything`）——
    /// 只要句子里还有第二个维，抹掉商户不会触发拒绝，反而让范围**变宽**。实测两条：
    ///  · `delete all my entries with big amounts` —— 抹掉之后 `everything=true` + `allTime`
    ///    ⇒ **一次全表删除**（修前圈的是「店名含 big 的账」，通常 0 笔）；
    ///  · 「把这个月餐饮里大额的都删了」—— 抹掉之后 `category=餐饮` 还在 ⇒ `hasScope` 为真
    ///    ⇒ **删掉这个月所有餐饮**。
    /// ⇒ 判据留在 `merchantStopwords`，落点升成一次点名拒绝。
    var amountAdjectiveScope: Bool

    init(action: LedgerEditAction = .recategorize,
         period: LedgerQueryPeriod = .thisPeriod,
         merchant: String? = nil,
         category: String? = nil,
         targetCategory: String? = nil,
         kind: LedgerQueryKind? = nil,
         account: String? = nil,
         targetKind: LedgerQueryKind? = nil,
         targetAccount: String? = nil,
         clearsAccount: Bool = false,
         accountIsEmpty: Bool = false,
         targetSplit: Bool? = nil,
         targetTaxTag: Bool? = nil,
         isExplicitlyEverything: Bool = false,
         amountAbove: LedgerAmountBound? = nil,
         amountBelow: LedgerAmountBound? = nil,
         amountAdjectiveScope: Bool = false) {
        self.action = action
        self.period = period
        self.merchant = merchant
        self.category = category
        self.targetCategory = targetCategory
        self.kind = kind
        self.account = account
        self.targetKind = targetKind
        self.targetAccount = targetAccount
        self.clearsAccount = clearsAccount
        self.accountIsEmpty = accountIsEmpty
        self.targetSplit = targetSplit
        self.targetTaxTag = targetTaxTag
        self.isExplicitlyEverything = isExplicitlyEverything
        self.amountAbove = amountAbove
        self.amountBelow = amountBelow
        self.amountAdjectiveScope = amountAdjectiveScope
    }

    /// 这次筛选到底有没有把范围收窄。
    ///
    /// ⚠️⚠️ **`kind` / `account` 算收窄，`targetKind` / `targetAccount` 不算** ——
    /// 后两者是「改成什么」，不是「改哪些」。把目标值算进范围会让
    /// 「把账都标成垫付」（零筛选维度）静默通过咽喉，改掉这段时间的每一笔。
    ///
    /// ⭐⭐ **W3：金额两维算收窄，而这是本轮唯一一处真的放宽了咽喉的地方，
    /// 所以理由必须写全（审计缺口⑧的「欠切式风险评估」）**：
    ///  · **为什么必须算**：「把超过 500 的都标成报销」是一句**说清楚了要改哪些账**的话。
    ///    不算 = 一次 `needsNarrowerScope` 误拒，而误拒的下场是用户转头去手动改一百笔。
    ///  · **它比商户那一格更可靠，不是更不可靠**：商户串来自模型、过四道闸；
    ///    金额阈值来自**用户自己打的阿拉伯数字**，且必须**紧跟**在一个比较词后面
    ///    （`LedgerQueryRules.readForward`）。这条链路上没有模型。
    ///  · **残余风险是「阈值太松」**（「超过 1 的都删掉」= 几乎全表）。三道防线：
    ///    ① 确认卡印出金额条件本身（`bulkScopeLine`，与商户名同一行纪律）；
    ///    ② 印 N 笔 + 前几笔样本行（用户一眼看得出圈错了没有）；
    ///    ③ 超过 `BulkEditLimits.safetyCap` 时那句醒目提示照常出现。
    ///    ⛔ **不做的**：不给金额维单独加一条「阈值太小就拒绝」的规则 ——
    ///    「超过 1 的」在一本只有几十笔小额账的账本上是完全正当的一句话，
    ///    而一条按绝对数值判的红线会在别人的账本上变成误拒（同「规模上限只提示、不封顶」）。
    /// ⚠️ **`accountIsEmpty` 算收窄**（波 3 · B3-04）：它与 `account` 一样是一个
    /// **用户说出口的条件**（「那批没卡名的」），只是方向相反。⛔ 不算的话
    /// 门面句「把那批没卡名的归到健身卡」会撞上零筛选维那道咽喉被误拒 ——
    /// 而误拒的下场是用户转头去手动改一百笔。
    /// ⛔ **`targetSplit` / `targetTaxTag` ⛔ 不算**（同 `targetKind` / `targetAccount`
    /// 那条碑）：它们是「改成什么」，不是「改哪些」。
    var hasScope: Bool {
        merchant != nil || category != nil || kind != nil || account != nil
            || accountIsEmpty
            || amountAbove != nil || amountBelow != nil
    }

    /// 金额条件的规范串。⛔ 与查动词共用 `LedgerQueryRules.amountTag`（唯一一份写法）。
    var amountTag: String? { LedgerQueryRules.amountTag(above: amountAbove, below: amountBelow) }
}

// MARK: - 3. 域内拒绝边界

/// **域内、但这条链路做不了 / 不该做**。⭐ 与「域外」是两件事：话术必须点名做不到的是
/// 哪一件，并给一句「这件事在哪儿做」。⛔ 不是一句「我帮不上」。
///
/// ⚠️ 判据（词表）在这里、话术在 `SmartSettingsView`（`L()`）—— 同 R-C/R-D 的分工。
enum LedgerEditRefusal: String, CaseIterable, Sendable, Hashable {
    /// 模型交回了动作，但原话没有可核实的动作证据。
    case actionNotStated
    case draftReceiptChoice
    case crossClauseScope
    /// **说不出要改哪些账**：一个筛选维度都没有，用户也没说「所有账」。
    /// ⭐⭐ 本轮最重要的一条 —— 它挡的是「把这段时间的账全改了」。
    case needsNarrowerScope
    /// 要改分类，却没说改成什么。
    case missingTargetCategory
    /// 要改档位，却没说改成哪一档（R-M0）。
    case missingTargetKind
    /// 要改账户，却既没说改成哪个、也没说要清空（R-M0）。
    case missingTargetAccount
    /// 要动共享标，却说不出是「标上」还是「取消」（波 3 · B3-02）。
    /// ⭐ 与 `.missingTargetKind` 逐字同构：⛔ 别给一个布尔安一个默认方向 ——
    /// 猜反了就是把一批账的分摊状态整体翻过来，而那在账单列表上一个像素都看不出来。
    case missingTargetSplit
    /// 要动税务标，却说不出是「标上」还是「取消」（波 3 · B3-03）。同上。
    case missingTargetTax
    /// 自相矛盾：要删账，句子里却写着「改成 X」。⛔ 静默挑一个执行是这里最贵的一种错。
    case contradictoryTarget
    /// ⭐ B095 ②（2026-10-13）：**批量删除**点了一段词表表达不了的时段（「上上周」「前天」「最近 7 天」「3 月」——
    /// 判据整条复用查这边那一份 `LedgerQueryRules.mentionsUnsupportedPeriod`，⛔ 不另抄词表）。
    /// 修前：删除档的时段只信代码先验，先验读不出就落默认 `thisPeriod` —— 删除确认卡把用户说的「上上周」换成了
    /// 「本期」，只能靠他自己读卡拦下来，而删除不可撤销。⇒ 读不出就拒，⛔ 不猜一段。
    /// ⚠️ 只管 `.delete`：改分类 / 打标记这些可撤销的档维持现状（落本期、卡上印着时段 —— 已裁定的边界）。
    /// ⚠️ 判在 `unsupported` 里（动作定成删除之后），⛔ 不进前置的 `refusalMarkers`：那张表跑在单笔分岔之前，
    ///    会把「这台冰箱保修到 2029 年 3 月」这类保修句（单笔 `.setWarranty`）一起拒掉。
    case unreadableDeletePeriod
    /// ⭐ B097 ②（2026-10-19 assistant-1）：**删除以外**的批量动作点了一段词表表达不了的时段（「把上上周所有 Tesco 改成日用」
    /// 「跟老王的账上上周的都结清」「mark everything at Pret from the last 10 days as shared」「classe les dépenses Tesco d'avant-hier
    /// en Groceries」）—— 与查这边的 `LedgerQueryRefusal.unsupportedPeriod` **同一张词表、同一处繁简折叠**
    /// （`LedgerQueryRules.mentionsUnsupportedPeriod`，⛔ 不另抄）。
    /// 修前（B095 ② 时裁定「可撤销的档维持现状」）：改分类 / 打标落默认本期（卡上印着「本期」），结清 / 改账户落默认全部时间 ——
    /// 用户说的是「上上周」，卡上那一段不是他说的那一段，一按就改掉另一段时间的账（结清那一档还会放大到全部时间）。
    /// ⇒ 读不出就拒（话术点名能用的八个说法，与删除那一句同形），⛔ 不猜一段。⚠️ 位置与删除那一格同理：判在 `unsupported` 里
    /// （动作定了之后），⛔ 不进前置的 `refusalMarkers`（保修句要先走单笔层）。
    case unsupportedPeriod
    /// 按金额挑账里**读不出阈值**的那一半（「贵的那几笔都删掉」）。
    ///
    /// ⚠️⚠️ **2026-08-19 W3（审计缺口⑧）把这条边界收窄了，⛔ 但没有整条撤掉**：
    /// 「超过 100 的都标成报销」现在**执行**（阈值由 `LedgerQueryRules.amountBounds`
    /// 在代码侧从原话里读，金额维进 `hasScope` —— 那段碑在 `LedgerEditRequest.hasScope`）。
    /// 留在这里的是**说不出一个数**的那一族：「贵的」「大额的」「超过一万」（没有阿拉伯数字）。
    /// ⛔ 话术也换了 —— 「我不会按金额挑账」从今天起是假的。
    case amountSelection
    /// 「删掉重复的那几笔」—— 全 App 没有任何一份「谁和谁是重复」的判据
    /// （`save` 的 60 秒幂等守卫是**记账那一刻**的事，不是事后查重）。
    case duplicateDetection
    /// 改金额 / 商户 / 日期 / 备注 / 币种 —— 那是「改一笔账」，详情页的表单里全都能改。
    ///
    /// ⚠️⚠️ **2026-08-18 R-M0 把这条边界收窄了，⛔ 但没有把它整条放开**：
    /// 「改档位 / 结清 / 改账户名」这**三个具名字段**从此走 `.setKind` / `.settle` /
    /// `.setAccount`，其余字段照旧拒。判据落在 `refusalMarkers` 那张表的**词**上
    ///（那三件事的说法都不含「改金额」「改商户」这类标记），
    /// 而不是「凡是改字段都放行」—— 后者会让「把上个月的账都改成 50」当场落库。
    /// 一条会红的读者：`LedgerEditRulesTests` 里那句「改金额照旧拒」。
    case fieldEdit
}

// MARK: - 4. 判据（纯函数，零模型 —— 穷举测试钉在这一层）

enum LedgerEditRules {

    // MARK: 4.1 拒绝词表（⚠️ 有序：从上往下先命中的赢）

    /// ⚠️⚠️ **收词标准与 R-D 逐字相同：这个词出现时，句子几乎一定在要一件做不到的事。**
    /// ⛔ 通用词一个都不许进 —— 它们会把正常的批量请求顶回去，而「域内被误拒」
    /// 在改动词上尤其伤（用户会转头去手动改一百笔）。
    ///
    /// 顺序理由：
    /// ① `fieldEdit` 最前 —— 「把那笔金额改成 68」里也有「改成」，不先拦就会被
    ///    当成一次批量改分类（而 `68` 根本不是分类，`targetCategory` 只会是空）；
    /// ② `duplicateDetection` 次之 —— 「删掉重复的」里有「删掉」；
    /// ③ `amountSelection` 垫底。
    static let refusalMarkers: [(refusal: LedgerEditRefusal, markers: [String])] = [
        (.fieldEdit, AssistantLexiconL10n.merge(base: [
            "金额改", "改金额", "改成本", "商户改", "改商户", "店名改", "改店名",
            "日期改", "改日期", "改时间", "备注改", "改备注", "改成负", "改成退款",
            "币种改", "改币种", "改货币",
            "wrong amount", "change the amount", "fix the amount", "amount to",
            "change the merchant", "rename the merchant", "change the date",
            "change the note", "fix the date",
        ], AssistantLexiconL10n.eRefusalFieldEdit)),
        (.duplicateDetection, AssistantLexiconL10n.merge(base: [
            "重复", "重了", "记了两遍", "记了两次", "两笔一样", "同一笔记了",
            "duplicate", "duplicates", "logged twice", "double entry",
        ], AssistantLexiconL10n.eRefusalDuplicate)),
        (.amountSelection, AssistantLexiconL10n.merge(base: [
            "超过", "大于", "小于", "以上的", "以下的", "多于", "少于",
            "more than", "less than", "greater than", "over £", "over $", "over €",
            "above", "below", "between",
        ], AssistantLexiconL10n.eRefusalAmountSelection)),
    ]

    /// 代码侧拒绝边界。⛔ **零模型调用** —— 这一跳跑在模型前面（确定性、免费）。
    static func refusal(for utterance: String) -> LedgerEditRefusal? {
        if AssistantRouterRules.amountAmendmentInPeriod(utterance) { return .fieldEdit }
        if AssistantThreadRules.merchantAmendmentCandidate(utterance) != nil { return .fieldEdit }
        if LedgerSentenceRules.dateEditRequest(utterance) { return .fieldEdit }
        let text = AssistantRouterRules.normalize(utterance)
        // ⭐ W3：阈值读得出来就不是「做不到」了（与查动词 `LedgerQueryRules.refusal`
        //   里那一行逐字同构 —— 两条路对「金额区间」的判据必须是同一条）。
        let hasParsedBounds = !LedgerQueryRules.amountBounds(utterance).isEmpty
        for entry in refusalMarkers {
            if entry.refusal == .amountSelection, hasParsedBounds { continue }
            for marker in entry.markers where text.contains(AssistantRouterRules.normalize(marker)) {
                return entry.refusal
            }
        }
        // ⭐⭐ **改币种那一族的英文半边**（2026-09-06 AI 接口审计 · 修复批）。
        //   病例：`that entry should be in euros not pounds`（本机实跑
        //   `traces/proto/edit.en.jsonl` · `ed-en-field-currency`）——`.fieldEdit` 那张表的
        //   中文半边有「币种改 / 改币种 / 改货币」三条，**英文半边一条都没有** ⇒ 整句
        //   走到批量那条路上落成一次 `.recategorize`，而 `euros` 不是分类
        //   ⇒ 一句「这笔记错币种了」被答成「改成哪个分类？」（答非所问，红线 §2.5 那个形状）。
        //   ⛔ **修法不是往英文半边塞词**（`in euros not` / `should be in dollars` 这种条目
        //     写多少条都漏，而每一条都是一次拉丁短词赌博）；判据是**机制**：
        //     一句话里点了**两支不同的币种** ⇒ 他说的一定是「这笔应该是另一支币」。
        //   ⭐ 中英（以及四语）由此**同时**成立，⛔ 不再有半边表。
        //   ⚠️ 判据整条转调查动词那份币种词表 + 全仓唯一那份词边界
        //     （`currencyWordOccurs` → `occursAsWord`，`euro` ⊄ `Europa` 靠它）。
        //   ⚠️ 代价如实记：`LedgerEditRequest` **没有币种维**，所以「把欧元的账都改成日用」
        //     这种带两支币的批量本来就执行不了 —— 落一次点名的 `.fieldEdit`
        //     （「那是改一笔账，详情页表单里能改」）比落一次 `missingTargetCategory` 准。
        if mentionsCurrencyChange(utterance) { return .fieldEdit }
        return nil
    }

    /// 这句话点了**两支不同的币种**吗（碑在 `refusal(for:)`）。
    ///
    /// ⚠️ 与普通词同形的那四个码（`ambiguousCurrencyCodes` = TRY/ILS/RUB/HUF）
    /// **码本身不参加**（别名照旧参加）—— 逐字照 `LedgerQueryRules.startsWithCurrencyWord`
    /// 那道闸：`try` 是英语里最普通的动词之一，收了它「try deleting all my Uber entries」
    /// 会凭空多出一支币种。⛔ 别在这里放宽成「码一律算」。
    static func mentionsCurrencyChange(_ utterance: String) -> Bool {
        var seen = 0
        for (code, aliases) in LedgerQueryRules.currencyMentions {
            let words = LedgerQueryRules.ambiguousCurrencyCodes.contains(code)
                ? aliases : [code] + aliases
            if words.contains(where: { LedgerQueryRules.currencyWordOccurs($0, in: utterance) }) {
                seen += 1
                if seen >= 2 { return true }
            }
        }
        return false
    }

    /// 参数落定之后的能力边界（⚠️ 不是措辞边界）。⭐ **本轮的安全咽喉。**
    static func unsupported(_ request: LedgerEditRequest) -> LedgerEditRefusal? {
        if request.hasUnstatedAction { return .actionNotStated }
        if request.hasCrossClauseScope { return .crossClauseScope }
        switch request.action {
        case .recategorize:
            if request.targetCategory == nil { return .missingTargetCategory }
        case .setKind:
            if request.targetKind == nil { return .missingTargetKind }
        case .settle:
            // ⭐ 无参：作用于筛出来的那批行。范围咽喉在下面（与其余四档共用一条）。
            break
        case .setAccount:
            if request.targetAccount == nil && !request.clearsAccount {
                return .missingTargetAccount
            }
        case .setSplit:
            if request.targetSplit == nil { return .missingTargetSplit }
        case .setTaxTag:
            if request.targetTaxTag == nil { return .missingTargetTax }
        case .delete:
            // 抽取自相矛盾：要删账、又说了改成什么。⛔ 别挑一个执行。
            // ⚠️ 五个目标格一并检查：「删掉这些并标成垫付」同样是自相矛盾的一句话。
            //    ⭐ 波 3 补上两个布尔目标格（`targetSplit` / `targetTaxTag`）——
            //    漏掉它们就等于让「把这些删掉，顺便标上报税」静默走成一次删除。
            if request.targetCategory != nil || request.targetKind != nil
                || request.targetAccount != nil || request.clearsAccount
                || request.targetSplit != nil || request.targetTaxTag != nil {
                return .contradictoryTarget
            }
            // ⭐ B095 ②：时段读不出就拒（碑在 `LedgerEditRefusal.unreadableDeletePeriod`）。
            //   排在范围咽喉前面：「把上上周的账都删掉」该听到的是「这段时间读不出来」，⛔ 不是「说清楚是哪家店」。
            if request.hasUnreadablePeriod { return .unreadableDeletePeriod }
        }
        // ⭐ B097 ②：删除以外的批量动作点了一段读不出的时段 ⇒ 拒（碑在 `LedgerEditRefusal.unsupportedPeriod`）。
        //   位置与删除那一格同理：各档自己的「没说改成什么」先说（那一句更具体），排在金额形容词与范围咽喉**前面** ——
        //   「把上上周的账都标成共享」该听到的是「这段时间读不出来」，⛔ 不是「说清楚是哪家店」。
        if request.hasUnsupportedPeriod { return .unsupportedPeriod }
        // ⭐⭐ **金额形容词排在范围咽喉前面**（2026-09-06 第二跳参数批）：
        //    「delete all my big entries」说的是「按金额挑账」，而这个 App 没有那个维度。
        //    ⛔ 位置就在这一行**之前** —— 排在后面就会被下面那道合取闸放过去
        //    （句里还有别的维时 `hasScope` 为真），碑在 `amountAdjectiveScope` 上。
        if request.amountAdjectiveScope { return .amountSelection }
        // ⭐⭐ 零筛选维度 —— 除非用户自己说了「所有账」。
        //    ⛔ 别把这一条读成「保守一点」：闸门丢掉商户那一格时，
        //    不拒绝就等于把这段时间的**全部**账改掉/删掉。
        if !request.hasScope && !request.isExplicitlyEverything { return .needsNarrowerScope }
        return nil
    }

    // MARK: 4.2 动作先验（⚠️ 有序，顺序本身是判据）

    /// ⭐ `delete` 排在前面：一句同时含「删掉」与「改成 X」的话是**自相矛盾**的，
    /// 判成 delete 之后 `unsupported` 会因为 `targetCategory` 非空而拒绝掉整句 ——
    /// 这正是想要的收场。反过来排就会静默执行成一次批量改分类。
    static let actionMarkers: [(action: LedgerEditAction, markers: [String])] = [
        (.delete, AssistantLexiconL10n.merge(base: [
            "删掉", "删除", "删了", "都删", "全删", "清掉", "清空", "去掉这些", "抹掉",
            "delete", "remove", "wipe", "clear out", "get rid of",
            // ⭐ 2026-09-07 blind-dev 批：`delet`（漏字母的 delete，语料 `bd-yyz-18` kind=typo）。这张表按归一化子串认，
            //   `delet` ⊂ delete / deleted / deleting，英文里没有别的词含着它 ⇒ 射程只多出错字本身；
            //   路由那一跳的 `bareDeleteSentences` 收了同一批错字形态 —— 两跳必须一起认（只认一跳会落成
            //   一次答非所问的 `missingTargetCategory`，本机实跑坐实）。单笔层 `EntryEditRules.actionPrior`
            //   整条转调这张表 ⇒ 同批生效。
            "delet",
        ], AssistantLexiconL10n.eActionDelete)),
        // ⭐ R-M0 三档**全部排在 `recategorize` 之前**，理由与 `delete` 排第一同构：
        //   它们的说法里都夹着 `recategorize` 那张宽表里的词 ——
        //   「标成垫付」里有「标成」（在 `targetMarkers` 里）、「结清」里没有冲突，
        //   但「改名成健身年卡」里明晃晃写着「改」，排在后面就会被当成一次批量改分类
        //   （而 `健身年卡` 根本不是分类，`targetCategory` 只会是空 → 一次误拒）。
        (.settle, AssistantLexiconL10n.merge(base: [
            // ⚠️ 每一条都**带着一个完成体的词**（「了」/「回来」/「清」）：
            //    ⛔ 裸的「结」「还」一个都不许进 —— 「还有多少」「结果」全会命中。
            "结清了", "结清", "已结清", "报销回来了", "回款了", "已回款", "收到报销",
            "报销到账", "钱回来了", "还清了", "已还清", "账清了", "两清了",
            "got reimbursed", "was reimbursed", "has been reimbursed", "came back",
            "paid me back", "settled up", "mark.*settled", "mark.*as settled",
            // ⭐ 2026-09-08：门 A 的转账说法（路由表 `verbMarkers[.edit]` 同批 —— 两张表的接缝）。
            "sent me back", "transferred me back", "sent me the money", "sent me my money",
            "转给我了", "转我了", "转回来了",
            // ⭐ v28.1：路由表同批补的「转回给我了」（两张表的接缝）。
            "转回给我了", "转回给我", "转还给我了",
        ], AssistantLexiconL10n.eActionSettle)),
        // ⭐⭐ 波 3 两档**必须排在 `.setKind` 之前**（2026-09-02，表序即判据）：
        //   它们的说法里逐字夹着 `.setKind` 的宽条目 —— 「标上报税要用」里有「标」、
        //   「标成共享」里明晃晃写着 `.setKind` 收着的「标成」。排在后面就是
        //   一句「都标上报税要用」被判成一次批量改档，而 `targetKind` 只会是空
        //   ⇒ 一次 `missingTargetKind` 误拒（与 R-M0 三档排在 `recategorize` 之前
        //   逐字同一条理由）。
        // ⚠️ 两档的标记都**自带方向**（标上 / 取消），因为目标值是布尔而不是词表 ——
        //   方向词不进标记表的话，`targetTaxPrior` 只能靠一个默认值，而猜反一个布尔
        //   就是把一批账的状态整体翻过来（在账单列表上一个像素都看不出来）。
        (.setTaxTag, AssistantLexiconL10n.merge(base: [
            "报税要用", "标上报税", "标成报税", "标记成报税", "标为报税", "标上税务",
            "算报税", "都报税", "取消报税", "不用报税", "不报税了", "去掉报税",
            "不算报税", "税务标",
            "for tax", "tax-relevant", "tax relevant", "for my tax return",
            "not for tax", "no longer for tax", "remove the tax",
            // ⭐ 2026-09-07 blind-dev 批：「all them shell ones this month are for the tax man」——
            //   英式口语里 the tax man / the taxman = HMRC。`normalize` 删空白 ⇒ 一条 `taxman` 两种写法都盖住。
            "taxman",
        ], AssistantLexiconL10n.eActionSetTaxTag)
            // ⭐⭐ **并上反面表**（2026-09-02 波 3 收账批）——⛔ 别只并正面那一张：
            //   「能判方向的词」必须是「能选中这一档的词」的子集，否则一句方向说得
            //   清清楚楚的话连这一档都进不来。本机实跑（并之前）：
            //   «as despesas em Nando's já não são partilhadas» 落 `.recategorize`
            //   ⇒ 一次答非所问的 `missingTargetCategory`。
            //   ⚠️ 中英那一半本来就在上面的 base 里（「取消报税」/`not for tax`），
            //   这一并补的是**四语半边**；`merge` 会去重。
            + AssistantLexiconL10n.eTaxOff.all),
        (.setSplit, AssistantLexiconL10n.merge(base: [
            // ⛔ 裸的「共享」不收（「共享单车」——同 `LedgerSentenceRules.splitMarkers`
            //    那块碑），⛔ 裸的 `split` 也不收（`split the difference`）。
            "标成共享", "标为共享", "标记成共享", "标上共享", "算共享", "都是共享",
            "标成分摊", "算分摊", "都算aa", "都是aa", "都均摊", "算均摊",
            "取消共享", "不是共享", "不算共享", "去掉共享", "不共享了",
            "mark.*as shared", "flag.*as shared", "mark them shared",
            // ⭐ `as split`（2026-09-05 AI 接口审计批）：「flag all my Wagamama entries as split」
            //    本机实跑落 `missingTargetSplit` —— 裸 `split` 刻意不收（碑在上面），但
            //    「as split」是一个只可能指分摊的**词组**（与「标成分摊」逐字对称）。
            "mark.*as split", "flag.*as split", "as split",
            // ⚠️ 缩合形态要单列：`normalize` 删空白、折弯撇号，但**不动撇号本身** ——
            //    「aren't shared」归一化成 `aren'tshared`，与 `not shared` 对不上
            //    （本机实跑照出来的 —— 那一句当时落成一次 `missingTargetCategory` 误拒）。
            //    ⭐ 2026-09-02 收账批：`normalize` 现在把 `’` 折成 `'` ⇒ 这一行
            //    **同时盖住智能标点那种写法**（iOS 默认把键入的 `'` 换成 `’`，
            //    而 App 自己在拒绝卡上印的正是弯撇号那一版）。⛔ 别再写第二份弯撇号条目。
            "not shared", "aren't shared", "isn't shared", "no longer shared",
            "remove the shared",
            // ⚠️ 2026-09-06：`unshare` 只在 `splitOffMarkers`（判方向那张表）里，
            //   **动作表里没有** ⇒ 「unshare all the Pizza Express entries」选不中这一档、
            //   动作整格交给模型；模型答 `delete` 时商户范围俱全 ⇒ 屏幕上出来一张**删除卡**。
            //   ⭐ 同一条纪律的又一次：「能判方向的词」必须是「能选中这一档的词」的子集。
            "unshare",
        ], AssistantLexiconL10n.eActionSetSplit)
            // ⭐⭐ **并上「记」那一侧的同一张表**（`LedgerSentenceRules.splitMarkers`）——
            //   ⛔ 别在这里另抄一份：「AA / 均摊 / on partage / wir teilen / a medias /
            //   meio a meio」在**记**和**改**里说的是同一件事，两份表迟早会漂
            //   （与 `targetKindPrior` 整条转调查动词那张词表逐字同一条理由）。
            //   ⚠️ 本机实跑：不并的话「toutes mes dépenses Nando's, on partage」
            //   落 `.recategorize` ⇒ 一次 `missingTargetCategory` 误拒（四语全中）。
            //   ⚠️ 它同时喂 `containsControlMarker`（动作表的并集）——代价是
            //   一个叫「均摊」的店进不了商户格，那种店不存在。
            + LedgerSentenceRules.splitMarkers
            // ⭐⭐ 反面表同并（理由逐字同 `.setTaxTag` 那一档上那段碑）。
            + AssistantLexiconL10n.eSplitOff.all),
        (.setKind, AssistantLexiconL10n.merge(base: [
            // 「标成 / 算成 / 标记为」+ 一个档位词。⚠️ 这些标记**不带档位词就不算**
            //   （判据在 `resolve`：`.setKind` 落定还要 `targetKind` 非空才活得下来，
            //    否则一次 `missingTargetKind` 拒绝）。
            "标成", "标记成", "标记为", "标为", "算成垫付", "算作垫付", "不算垫付",
            "不算报销", "不是垫付", "算成借出", "算成充值", "算成存入", "算是垫付",
            "改成垫付", "改成借出", "改成充值", "改成存入", "改成普通",
            "mark as", "mark them as", "flag as", "flag them as", "count as",
            "not reimbursable", "not a claim", "not a loan",
            // ⭐ 2026-09-06：英文最自然的语序是**省略号形态**（"mark all my Uber entries
            //   this month **as** expense claims"）—— 表里那条 `mark as` 要求紧邻，接不住它。
            //   ⛔ 不写裸的 `mark.*as`（那会把 `.setTaxTag` / `.setSplit` / `.setAccount`
            //   的句子一起吞掉，而它们**排在这一档前面**只是今天恰好如此）；
            //   收的是**带档位词**的整段，与上面「算成垫付 / 改成充值」那一族逐字对称。
            "as expense claim", "as expense claims", "as reimbursable", "as a claim",
            "aren't expense claims", "no longer expense claims", "no longer reimbursable",
        ], AssistantLexiconL10n.eActionSetKind)),
        (.setAccount, AssistantLexiconL10n.merge(base: [
            // 账户改名 / 合并 / 清空。⚠️ 「改名成」必须整条收（⛔ 别只收「改名」：
            //   「把商户改名」是 `fieldEdit` 那条拒绝，两者不能撞在一起）。
            // ⚠️⚠️ **每一条的「头」都必须 ≥2 个字**（`.*` 那几条按前半段参与
            //    `containsControlMarker` 的并集）：单字头会把一整族真店名从商户格里划掉。
            //    ⛔ 别写 `"从.*卡里"` —— 那个 `从` 会让「从容咖啡」当场被判成控制词，
            //    落点是一次 `needsNarrowerScope` 误拒（同 `Asda` 夹着 `as` 那块碑）。
            "改名成", "改名为", "改名叫", "重命名成", "重命名为",
            "合并到", "合并进", "并进", "算到这张卡", "算进这张卡",
            "不属于", "不算这张卡", "卡里去掉", "移出这张卡",
            // ⭐ 「把卡名清掉 / clear the card」（2026-09-05 AI 接口审计批）：清空那一档的第三种说法，
            //    与 `clearAccountMarkers` 同批加（选中这一档的词必须同时判得出「清空」）。
            //    ⚠️ 「清掉」躺在 delete 表里，靠 `deleteMarkerIsShadowed` 让位。
            "卡名清掉", "清掉卡名", "去掉卡名", "卡名去掉",
            "rename.*to", "rename the card", "merge.*into", "move.*onto",
            "not on the card", "off the card", "clear the card",
        ], AssistantLexiconL10n.eActionSetAccount)),
        (.recategorize, AssistantLexiconL10n.merge(base: [
            // ⛔⛔ **`should all be` /「都该是」一族刻意不进这张表**（2026-09-06 AI 接口审计批，
            //   语料 `ed-en-recat-should`）。它确实是那一句的动词，但它**动词中立** ——
            //   本机 `--no-model` 实跑，同一个词组在四个动作下逐字成立：
            //     · 「the Tesco entries … should all be **tax-relevant**」→ `.setTaxTag`（表序在前，接住了）
            //     · 「the Amazon entries should all be **on the Gym card**」→ `.setAccount`（B3-04 分岔接住了）
            //     · 「the Wagamama entries should all be **shared**」→ 落 `.recategorize`（靠默认档，`.setSplit` 没收这个说法）
            //     · 「… should all be **expense claims**」→ 落 `.recategorize`（`.setKind` 只收带 `as` 的那几条）
            //   ⇒ 收进来看着「没坏」（后两句今天本来就落在这一档），代价却在别处：
            //   `wantsModelTarget` 读的**就是这张表** —— 一个动词中立的词组进来，等于替后两句
            //   把模型的 `targetCategory` 格打开，模型随手填一个分类就活了下来
            //   ⇒ **静默把一批账改成用户没说过的分类**（红线里唯一不可接受的方向；
            //   今天它们落 `missingTargetCategory` 误拒，方向是安全的那一边）。
            //   ⭐ 正确修法在**带值的那张表**：`targetMarkers` 只在词组**紧挨着一个分类名**时
            //   才响（整段碑在那张表上）——「should all be shared」后面没有分类名，一次都不响。
            //   逐字同 `.setKind` 收 `as expense claims` 而**不收**裸 `mark.*as` 的那条判据。
            "改成", "换成", "归到", "改为", "算成", "都算", "归类到", "归为", "改分类",
            "算作", "计入", "移到",
            // ⭐ 2026-09-08：「saas那些全归订阅」——「全归 / 都归」直接接分类名，中间没有「到」。
            "全归", "都归",
            // ⭐ 2026-09-07 blind-dev 批：「算到 / 全算」与「归到 / 都算」同一族（分配到某一类）。
            //   ⚠️ 「算到」也在 `.setAccount` 的「算到这张卡」里 —— 表序让 `.setAccount` 先判，B3-04 那道分岔照旧接住「把这几笔算到健身卡」。
            "算到", "全算",
            // ⭐ AW3-F01（2026-10-31，协调者裁定）：「这笔账**记成**餐饮而不是咖啡」—— 「记成 X」在改账的话里就是「改成 X」。
            //   补之前它落 `actionNotStated`（「想对这些账做什么？」），改账 chip 上那张「把 1 笔账改成「餐饮」」永远出不来。
            //   ⚠️ 两道收口（碑在 `recordAsMarker`）：① 「记成了 X / 记成 X 了」是**旧值叙述**（当时记成了什么），⛔ 不算；
            //   ② 它**动词中立**（记成垫付 / 记成共享 / 记成 50 / 记成昨天 都说得通）⇒ 只靠它选中这一档时⛔ 不替模型打开
            //   目标格（`wantsModelTarget`），落点只从代码先验来（`targetMarkers` 里同批收了它）。
            //   四语 / 英文的对应说法逐条查过、一条都没收（都是动词中立的，理由在 AW3 证据 README），⛔ 别照中文半边补。
            "记成",
            "recategorise", "recategorize", "change.*to", "move.*to", "file.*as",
            "file.*under", "categorise", "categorize", "reclassify", "put.*under",
        ], AssistantLexiconL10n.eActionRecategorize)),
    ]

    /// ⭐ AW3-F01（2026-10-31）：「记成」那一条的判据（动作表 `.recategorize` 与目标标记表 `targetMarkers` 共用）。
    ///
    /// ⚠️ 「记成」有两个读法，只有一个是「改成」：
    ///  · **改账指令**：「这笔账记成餐饮而不是咖啡」「把这几笔记成日用」—— 「记成」后面紧跟的是**新**值；
    ///  · **旧值叙述**：「这笔记成餐饮了，其实是日用」「上周那几笔记成了交通，实际是购物」—— 说的是**当时记成了什么**，
    ///    与 `AssistantThreadRules.oldReportHeads`（「记成 45 了，其实是 4.5」）同一个读法。
    ///  判据：这一小句里「记成」**后面还有「了」** ⇒ 叙述（`recordAsIsNarrative`）。
    ///  ⚠️ 叙述那一档的落点逐字照旧（`AiAuditBlindDevTests.singularDeicticShutsTheCopulaBranch` 钉着「这笔记成餐饮了，其实是日用」
    ///  落 `actionNotStated`）—— 收进来却不收口，那一句就会凭空拿到一个动作、把旧值当成落点。
    static let recordAsMarker = "记成"

    /// 一小句到这里为止（归一化串上；归一化只删空白，标点都在）。
    static let clauseBreakCharacters: Set<Character> = ["，", ",", "。", "！", "!", "？", "?", "；", ";", "、", "\n"]

    /// 归一化串上，从 `start` 往后到这一小句结束之间有没有「了」（碑在 `recordAsMarker`）。
    static func recordAsIsNarrative(_ normalizedText: String, from start: String.Index) -> Bool {
        for ch in normalizedText[start...] {
            if clauseBreakCharacters.contains(ch) { return false }
            if ch == "了" { return true }
        }
        return false
    }

    /// 「记成」在这句话里有没有**一处**是改账指令（不是旧值叙述）。
    static func saysRecordAsCommand(_ normalizedText: String) -> Bool {
        allRanges(of: recordAsMarker, in: normalizedText).contains {
            !recordAsIsNarrative(normalizedText, from: $0.upperBound)
        }
    }

    static func actionPrior(_ utterance: String) -> LedgerEditAction? {
        actionPrior(utterance, ignoringRecordAs: false)
    }

    /// - Parameter ignoringRecordAs: true ⇒ 「记成」那一条当它不在（只给 `wantsModelTarget` 用，碑在 `recordAsMarker`）。
    static func actionPrior(_ utterance: String, ignoringRecordAs: Bool) -> LedgerEditAction? {
        let text = AssistantRouterRules.normalize(utterance)
        for entry in actionMarkers {
            for marker in entry.markers where contains(text, marker) {
                if entry.action == .recategorize, marker == recordAsMarker,
                   ignoringRecordAs || !saysRecordAsCommand(text) { continue }
                // ⭐⭐ 删除词被别的表里**更长**的条目盖住时不算数（2026-09-05 AI 接口审计批）。
                //   「remove the tax mark from all the Amazon entries」「remove the shared flag from
                //   all my Nando's entries」本机实跑（baseline `traces/baseline/edit.en.jsonl`）
                //   落成 **`delete`**：表序让 delete 先判，而它收着裸的 `remove` ——
                //   于是一句摘标被答成一张删除卡（失败方向是**不可撤销地删错一批**）。
                //   ⛔ 修法不是把 delete 挪到后面（碑在这张表头上：删在前是为了让
                //   「删掉 + 改成 X」落 `contradictoryTarget`），也不是从 delete 表里删 `remove`
                //   （「remove all my Uber entries」是一句货真价实的删除）；判据是**位置**：
                //   这个删除词的**每一次**出现都被另一张表里含着它的更长条目整个盖住
                //   （`remove` ⊂ `remove the tax` / `remove the shared` / `remove from the card`，
                //   「清掉」⊂「卡名清掉」）⇒ 它只是那个词组的一部分，不是一个动作。
                //   ⚠️ 有一次出现没被盖住（「remove the tax mark and remove the entries」）
                //   ⇒ 照旧 delete ⇒ 照旧走自相矛盾那道闸。
                if entry.action == .delete, deleteMarkerIsShadowed(marker, in: text) { continue }
                // ⭐ v31：拉丁字母的单词删词只在**一个词里**出现才算 —— 归一化删掉了空白，「me ha pagado」→ mehapagado 里夹着葡语的 apaga，
                //   修前「Mi compi me ha pagado su parte de la factura, 15 €」（门 A）在这一跳读成删除（v31 把这类门 A 句送来改动词时实测撞到）。
                //   ⚠️ 只管这一跳的动作先验；单笔层 `EntryEditRules` 自己的删除判据一个字没动。
                if entry.action == .delete, deleteMarkerOnlyStraddlesWords(marker, in: utterance) { continue }
                // ⭐ AW2-F09（2026-10-31）：再严一档 —— 拉丁字母的删词还得是**一个词的开头**（`deleteMarkerNeverStartsAWord`）。
                //   补德语短祈使「lösch」之后它也夹在「gelöscht / Löschung」里；词头判据挡住这一族，上面那道跨词判据是它的子集。
                if entry.action == .delete, deleteMarkerNeverStartsAWord(marker, in: utterance) { continue }
                return entry.action
            }
        }
        return nil
    }

    /// 拉丁字母单词形态的删词在原话（保留空白）里一次都没出现、只在删掉空白之后才凑出来 ⇒ 是跨词拼出来的（碑在 `actionPrior`）。
    static func deleteMarkerOnlyStraddlesWords(_ marker: String, in utterance: String) -> Bool {
        let needle = marker.lowercased()
        guard !needle.isEmpty, needle.allSatisfy({ $0.isLetter && $0.isASCII }) else { return false }
        return !LedgerSentenceRules.spacedNormalize(utterance).contains(needle)
    }

    /// ⭐ AW2-F09（2026-10-31）：拉丁字母单词形态的删词在原话里**没有一处是词头** ⇒ 它只是夹在别的词中间
    /// （「gelöscht / Löschung」里的 `lösch`、「emborrachar」里的 `borra`），或者是跨词拼出来的（`deleteMarkerOnlyStraddlesWords` 那一族，
    /// 这一条是它的超集）。⚠️ 与上面那条不同，带变音符的词（`lösch` / `löschen`）也管 —— 判的是「词头」，⛔ 不是「ASCII」。
    /// ⚠️ 只管**单个拉丁词**（全是字母、至少一个 ASCII）：中文删词（「删掉」）与多词词组（`get rid of` / `quita todos`）照旧按子串。
    /// 失败方向：判多 = 一句真的删除落不到删除（掉回别的动作 / 追问，看得见）；判漏 = 修前的落点。
    static func deleteMarkerNeverStartsAWord(_ marker: String, in utterance: String) -> Bool {
        let lowered = marker.lowercased()
        let needle = Array(lowered)
        guard !needle.isEmpty, needle.allSatisfy({ $0.isLetter }), needle.contains(where: { $0.isASCII }) else { return false }
        let wholeWord = wholeWordDeleteMarkers.contains(lowered)
        let text = Array(LedgerSentenceRules.spacedNormalize(utterance))
        guard needle.count <= text.count else { return true }
        for start in 0...(text.count - needle.count) where Array(text[start..<(start + needle.count)]) == needle {
            let end = start + needle.count
            let headOK = start == 0 || !text[start - 1].isLetter
            let tailOK = !wholeWord || end == text.count || !text[end].isLetter
            if headOK && tailOK { return false }
        }
        return true
    }

    /// 只在**整词**时才算的删词（AW2-F09 补的德语短祈使）：它们同时是别的词的词头（「Löschung」「Streichholz」），
    /// 词头判据挡不住。⚠️ 长形态（`lösche` / `löschen` / `streiche` / `streichen`）照旧只要词头。
    static let wholeWordDeleteMarkers: Set<String> = ["lösch", "loesch", "streich"]

    /// 这个删除词在这句话里是不是**只**作为别的表里某个更长条目的一部分出现（碑在 `actionPrior`）。
    ///
    /// ⚠️ 只看**平写**条目（`A.*B` 那几条按前半段参与不了「盖住」的判断）；
    /// 盖住 = 更长条目的某一次出现在归一化串上的区间**包含**删除词的这一次出现。
    static func deleteMarkerIsShadowed(_ marker: String, in normalizedText: String) -> Bool {
        let needle = AssistantRouterRules.normalize(marker)
        guard !needle.isEmpty, !needle.contains(".*") else { return false }
        var longer: [String] = []
        for entry in actionMarkers where entry.action != .delete {
            longer.append(contentsOf: entry.markers)
        }
        longer.append(contentsOf: taxOffMarkers + splitOffMarkers + clearAccountMarkers)
        let covers: [Range<String.Index>] = longer
            .map(AssistantRouterRules.normalize)
            .filter { !$0.contains(".*") && $0.count > needle.count && $0.contains(needle) }
            .flatMap { allRanges(of: $0, in: normalizedText) }
        guard !covers.isEmpty else { return false }
        let hits = allRanges(of: needle, in: normalizedText)
        guard !hits.isEmpty else { return false }
        return hits.allSatisfy { hit in
            covers.contains { $0.lowerBound <= hit.lowerBound && hit.upperBound <= $0.upperBound }
        }
    }

    /// `needle` 在 `text` 里的每一次出现（可重叠）。
    static func allRanges(of needle: String, in text: String) -> [Range<String.Index>] {
        guard !needle.isEmpty else { return [] }
        var out: [Range<String.Index>] = []
        var cursor = text.startIndex
        while cursor < text.endIndex, let found = text.range(of: needle, range: cursor..<text.endIndex) {
            out.append(found)
            cursor = text.index(after: found.lowerBound)
        }
        return out
    }

    /// 「A.*B」= 两段都在且有先后。⚠️ 不是正则，是**字面量里的省略号写法**
    /// （与 `AssistantCapabilityMatcher.candidates` 同一份写法，⛔ 别引入正则表）。
    static func contains(_ normalizedText: String, _ marker: String) -> Bool {
        let needle = AssistantRouterRules.normalize(marker)
        guard let range = needle.range(of: ".*") else { return normalizedText.contains(needle) }
        let head = String(needle[needle.startIndex..<range.lowerBound])
        let tail = String(needle[range.upperBound...])
        guard let headRange = normalizedText.range(of: head) else { return false }
        return normalizedText[headRange.upperBound...].contains(tail)
    }

    // MARK: 4.3 「所有账」——唯一允许零筛选维度的口子

    /// ⚠️ 每一条都**带着账本单位词**（账 / 记录 / entries / transactions）：
    /// 光一个「所有」不算 —— 「所有 Tesco」里的「所有」修饰的是商户，不是账本。
    /// ⛔ 别把裸的「全部」「all」加进来，那会让「全部 Tesco 删掉」变成「删掉全部账」。
    static let everythingMarkers: [String] = AssistantLexiconL10n.merge(base: [
        "所有账", "全部账", "所有的账", "全部的账", "所有记录", "全部记录",
        "整个账本", "清空账本", "账本清空", "账本全清", "所有交易", "全部交易", "所有流水", "全部流水",
        "all my entries", "all entries", "all my transactions", "all transactions",
        "all my records", "everything in my ledger", "the whole ledger", "entire ledger",
        "all of my entries", "every entry", "every transaction",
    ], AssistantLexiconL10n.eEverything)

    /// ⭐ 两支，**第二支按整句相等认**（2026-09-06 AI 接口审计 · 第二跳参数批）：
    ///  ① 上面那张表 —— 按归一化**子串**认，每一条都自带账本名词（碑在表上）；
    ///  ② `AssistantRouterRules.isBareWipeSentence` —— 整句就是「清除动词 + 全量词」
    ///     （「delete everything」「全删了」），⛔ 按 `==` 认，射程钉死在 11 个字符串上。
    /// ⚠️⚠️ 第二支**只能**是 `==`：裸的 `everything` 在仓内 3673 条语料里
    ///    整句命中只有 1 条，含子串的另有 9 条 ——「delete everything from last month」
    ///    的在案期望就是 `needsNarrowerScope`，写成 `contains` 就是把那 9 句一起
    ///    翻成全表删除。整段碑在 `bareWipeSentences` 上。
    /// ⚠️ 第二支为真时 `LedgerEditRequest.hasScope` **结构上必然为假**：商户 / 分类 /
    ///    账户三维的闸都要求「这个串出现在原话里」、金额维要求原话里有阿拉伯数字，
    ///    而原话只有一个动词加一个全量词（本机实跑坐实：模型给「delete everything」
    ///    凭空填了 `merchant=Uber`、`category=Entertainment`、`account=Gym card`，
    ///    三格被既有闸**全部**丢掉）⇒ 落点恒为 `BulkEditPlan.isWholeLedger` 且
    ///    `coversEntireLedger` ⇒ 那张**要用户一个数字一个数字打出笔数**的确认框恒出现
    ///    （`SmartSettingsView` 的 `wholeLedgerConfirm`，数字不对按钮按不下去），
    ///    ⛔ 没有任何一条「静默删掉一部分账」的路。
    /// ⚠️ 时段那一格**不用另加规则**：`resolve` 里 `periodPrior` 先判、落空才看这一格，
    ///    而这 11 个字符串里一个时间词都没有 ⇒ 恒走 `everything ? .allTime` 那一支。
    ///    （实测修前 `per=thisPeriod` 来自 `?? .thisPeriod` 兜底，⛔ 不是模型填的 ——
    ///     `.delete` 档 `modelPeriod` 恒 nil，碑在 `resolve` 里 R-Q 那一段。）
    /// ⚠️ 第二个读者是 `EntryEditRules.mentionsBatch`（单笔层的批量哨兵）——
    ///    「delete everything」从此也被它判成一批，正是它该有的值。
    static func mentionsEverything(_ utterance: String) -> Bool {
        let text = AssistantRouterRules.normalize(utterance)
        if everythingMarkers.contains(where: { text.contains(AssistantRouterRules.normalize($0)) }) {
            return true
        }
        return AssistantRouterRules.isBareWipeSentence(utterance)
    }

    // MARK: 4.4 目标分类：「改成 X」里的那个 X

    /// 「接下来那个词是要改成的分类」的标记。⚠️ **必须紧挨着**分类名
    /// （`precededByMarker` 判的是「头部以它结尾」）—— 隔着半句话的「to」引的多半是别的东西。
    ///
    /// ⭐⭐ **系动词那一族**（2026-09-06 AI 接口审计批 · 语料 `ed-en-recat-should`）。
    ///   病例：「Tesco entries from last month **should all be** Groceries」。带模型实跑
    ///   （`traces/hop2/edit.en.jsonl`）里**模型那一格答对了**（`raw.targetCategory = "Groceries"`）——
    ///   是代码把它丢的：`Groceries` 紧挨着的 `should all be` 不在这张表里 ⇒ `targetCategoryPrior`
    ///   落空 ⇒ 同一个分类名被 `filterCategoryPrior` 顺手收进**筛选维**（本机 `--no-model` 实跑：
    ///   `cat=Groceries→<null> UNSUPPORTED=missingTargetCategory`）。
    ///   ⚠️⚠️ 落错的这一维**不是「少填一格」**：`category` 是**收窄**维（只圈本来就已经在
    ///   Groceries 里的那批，改完卡上印「改了 0 笔」看起来完全正常），而 `hasScope` 把它
    ///   算作一个筛选维 ⇒ 它还会**替一句没有商户的同形句打开 `needsNarrowerScope` 那道咽喉**。
    ///   ⛔ 别读成「反正会被 `missingTargetCategory` 兜住」——`unsupported` 只查**目标**格，
    ///   筛选维填错没有任何一道闸；这一句只是恰好撞在目标格那条上。
    ///   ⭐ 中文那半**同病、同一天实测**：「上个月 Tesco 的账都该是日用」→ `cat=日用→<null>`、
    ///   「这个月所有星巴克的账都应该是餐饮」→ `cat=餐饮→<null>`（表里有「都算」，没有系动词）
    ///   ⇒ 中英各补一半，⛔ 不许只补英文。
    ///   ⭐ 顺带治好**两维同时错**那个形状：「this month's Dining entries should all be Groceries」
    ///   实跑 `cat=Groceries→<null>` —— `filterCategoryPrior` 长名优先，9 个字母的 `Groceries`
    ///   抢在 6 个字母的 `Dining` 前面，**真正的筛选维被整个丢掉**。同一句把 `should all be`
    ///   换成表里已有的 `under` 实跑即 `cat=Dining→Groceries`（无 UNSUPPORTED）—— 两维一次都对。
    ///
    /// ⭐ **收词判据**（⛔ 别顺手补全，三关缺一条都不收）：
    ///   ① 整条词组能**紧挨着分类名**站着（这张表判紧邻 ⇒ 长词组在这里结构上误伤不了别人）；
    ///   ② **只在后面真跟着分类名时才响** —— 这正是它比 `actionMarkers` 安全的地方，
    ///      碑写在 `.recategorize` 那一档上（`should all be` 是**动词中立**的，⛔ 不许进动作表）；
    ///   ③ 得**真的救到句子**：本机 `--no-model` 实跑，「the Tesco entries **should be**
    ///      Groceries」「all my Tesco entries **ought to be** Groceries」「上个月 Tesco 的账
    ///      **应该都是**日用」三句整句 `route=unclear`（router 的 `.edit` 锚是 `should all be` /
    ///      「的账都」，接不住它们）—— 根本走不到这一跳 ⇒ **三条全部不收**（碑在 §5.2 第 3 条）。
    ///      ⛔ `should be` 更要留在门外：`AssistantRouter` 那段碑上它是**已裁定撤回**的
    ///      （草稿卡在场时「that one should be 8.99」是填这张卡）。
    /// ⛔ 中文裸的「应该是」「该是」不收：少了「都」它是**改一笔**的更正头
    ///   （`EntryEditRules.amountCorrectionHeads`）——「那笔应该是 4.5」实跑不含「都」，
    ///   这张表一次都不响，那一族行为逐字不变。
    /// ⛔ 裸的「都是」不收：那是**陈述**不是指令（「这些都是餐饮」），收了它
    ///   「这些都是餐饮的，删掉」会凭空拿到一个目标格 ⇒ 一次 `contradictoryTarget` 误拒。
    /// 四语目标标记由已注册的 `eTargetMarkers` 合入；仍沿用紧挨分类名的定位判据。
    static let targetMarkers: [String] = AssistantLexiconL10n.merge(base: [
        "改成", "换成", "归到", "改为", "算成", "都算", "归类到", "归为", "算作",
        "计入", "移到", "变成", "设成", "标成", "归入",
        // ⭐ 2026-09-08：「全归订阅」——「归」直接贴着分类名（这张表只在词组**紧挨着一个分类名**时才响，碑在上面）。
        "归",
        // ⭐ 系动词那一族（碑在上面）：中英各一半，两边都带着**批量量词**（都 / all）。
        "都该是", "都应该是",
        // ⭐ 2026-09-07 blind-dev 批：与 `.recategorize` 动作表同批补的四条分配词（碑在那张表上）。
        "算到", "都归", "全归", "全算",
        // ⭐ AW3-F01（2026-10-31）：与 `.recategorize` 动作表同批（碑在 `LedgerEditRules.recordAsMarker`）。
        //   ⚠️ 旧值叙述（「记成餐饮了」）在 `precededByMarker` 里单独收口 —— 不收口它会把**旧**值当成落点。
        "记成",
        "to", "as", "into", "under", "should all be",
    ], AssistantLexiconL10n.eTargetMarkers)

    /// ⭐⭐ **系动词当目标标记 —— 只在句里没有任何动作词时**（2026-09-07 blind-dev 批）。
    ///
    /// 病例（本机 `--no-model` 实跑，补之前）：「盒马那几笔别算吃的了 算日用」路由是对的（`edit/那几笔`），
    /// 第二跳却 `cat=日用→<null> UNSUPPORTED=missingTargetCategory` —— 「算」不在 `targetMarkers` 里，
    /// 于是「日用」被 `filterCategoryPrior` 顺手收进**筛选维**，一句说清了落点的话被答成「改成哪个分类？」。
    /// 「滴滴那几笔全算交通」「京东那些是购物」「all the tesco stuff is groceries」同病（带模型时
    /// `raw.targetCategory` 是对的，是代码把它丢的 —— 与 `should all be` 那次逐字同形）。
    ///
    /// ⛔⛔ **为什么不把「是 / 都是 / is / are」直接写进 `targetMarkers`**（那张表上的碑逐字写着
    /// 「裸的『都是』不收：『这些都是餐饮的，删掉』会凭空拿到一个目标格 ⇒ `contradictoryTarget` 误拒」）：
    /// 判据是**句里有没有动作词**（`actionPrior == nil`）——「…删掉」有动作词 ⇒ 系动词不算目标标记，
    /// 那一句照旧是「删掉筛出来的餐饮账」（本机实跑改前改后逐字相同）；「京东那些是购物」没有任何动作词，
    /// 系动词就是这句话唯一的谓语 ⇒ 它后面紧挨着的分类名就是落点。
    /// ⚠️ 英文半边按**词边界**判（`this` / `his` 的尾巴都是 `is`，归一化删空白之后 `precededByMarker`
    ///    结构上挡不住 ⇒ 走 `spacedNormalize` + 正则）。中文按归一化子串（同 `targetMarkers`）。
    static let copulaTargetMarkersCJK: [String] = ["全都是", "都是", "全是", "就是", "是", "算", "归"]
    static let copulaTargetPatternLatin = #"(?:^|[^a-z'])(?:is|are|were)(?:\s+(?:all|just|really|basically|actually|now|mostly|only))?\s+"#

    /// ⛔⛔ **否定的系动词不算**（对抗验伪打出来的）：「这些**不是**餐饮是日用」「盒马那几笔**别算**吃的了」——
    /// 「是 / 算」前面贴着「不 / 别 / 没 / 非 / 莫」时，它后面那个分类名是**被否定的旧值**，⛔ 不是落点。
    /// 英文半边结构上不需要这道闸：正则要求系动词后面紧跟垫词或落点，`isn't` / `is not` / `aren't` 一次都对不上。
    static let negationBeforeCopulaCJK: Set<Character> = ["不", "别", "没", "非", "莫"]

    static func copulaPrecedes(_ name: String, in utterance: String) -> Bool {
        if AssistantRouterRules.isLatinMarker(name) {
            let spaced = LedgerSentenceRules.spacedNormalize(utterance)
            let escaped = NSRegularExpression.escapedPattern(for: LedgerSentenceRules.spacedNormalize(name))
            return spaced.icuRange(of: copulaTargetPatternLatin + escaped + #"(?:[^a-z]|$)"#,
                                options: .regularExpression) != nil
        }
        return affirmativeCopulaPrecedes(AssistantRouterRules.normalize(utterance),
                                         AssistantRouterRules.normalize(name))
    }

    /// 归一化串上 `needle` 的**任意一次**出现前面紧跟着一个**没被否定**的系动词（碑在 `negationBeforeCopulaCJK`）。
    static func affirmativeCopulaPrecedes(_ text: String, _ needle: String) -> Bool {
        guard !needle.isEmpty else { return false }
        var cursor = text.startIndex
        while let found = text.range(of: needle, range: cursor..<text.endIndex) {
            let head = text[text.startIndex..<found.lowerBound]
            for marker in copulaTargetMarkersCJK where head.hasSuffix(marker) {
                let beforeMarker = head.dropLast(marker.count)
                if let last = beforeMarker.last, negationBeforeCopulaCJK.contains(last) { continue }
                return true
            }
            cursor = text.index(after: found.lowerBound)
            if cursor >= text.endIndex { break }
        }
        return false
    }

    /// ⭐ **口语类目 → 种子分类名**（2026-09-07 blind-dev 批）。
    ///
    /// ## 要不要映射、映射表放哪、谁维护（用户问的三件事，答在这里）
    /// · **放哪**：这里。它只服务「改成什么」那一格（`targetCategoryPrior` 的别名支）与路由那一跳的
    ///   落点候选（`AssistantRouterRules.colloquialBatchTails`）；⛔ 不喂筛选维（`filterCategoryPrior`），
    ///   ⛔ 不喂记账 / 查账的分类格（那两条路的分类由模型在封闭词表里选）。
    /// · **谁维护**：与 `targetMarkers` 同一条纪律 —— 每一条都要 ① 对**种子名**（`TransactionManager
    ///   .defaultCategoryNames` 里的那几个）**无歧义**，② 真救到一句语料。别名只在那个种子名**真在运行时
    ///   名单里**时才成立（用户改了名 / 删了那个分类 ⇒ 这一条自动失效 ⇒ 落 `missingTargetCategory` 追问）。
    /// · **英文半边刻意为空**（红线②要求明写缺口）：`food` 在英文种子集里横跨 Dining 与 Groceries
    ///   （「all the tesco stuff is food」= Groceries，「all the greggs stuff is food」= Dining），
    ///   映射它就是替用户挑一个 ⇒ 按红线选**追问**（`missingTargetCategory` 那张卡列着分类）。
    ///   其余英文口语（transport / shopping / health）本身就是种子名，不需要别名。
    /// · 中文的三族都不横跨：「吃的」只可能是餐饮（日用是日用品）、「看病 / 买药」只可能是医疗、
    ///   「坐车 / 打车」只可能是交通。
    static let colloquialCategoryAliases: [(alias: String, seed: String?)] = [
        ("吃的", "餐饮"), ("吃喝", "餐饮"), ("吃饭", "餐饮"),
        ("看病", "医疗"), ("买药", "医疗"),
        ("坐车", "交通"), ("打车", "交通"),
        // ⭐ `food`：**只认、不映射**（seed = nil）。路由那一跳靠它认出「all the greggs stuff is just food」
        //   是一句批量改分类（补之前带模型 ⇒ 标签票 log ⇒ 一张没金额的草稿卡）；第二跳不替用户挑
        //   Dining / Groceries ⇒ 落 `missingTargetCategory`（卡上列着分类，用户点一下）。
        ("food", nil),
    ]

    /// 别名支：句里紧挨着目标标记（或无动作词时的系动词）的口语类目，落到**运行时名单里的那个种子名**。
    static func aliasedTargetCategory(_ utterance: String, categories: [String], copula: Bool) -> String? {
        let text = AssistantRouterRules.normalize(utterance)
        for (alias, seed) in colloquialCategoryAliases {
            guard let seed else { continue }   // 只认不映射的词（`food`）在这一跳什么都不填
            let needle = AssistantRouterRules.normalize(alias)
            guard text.contains(needle) else { continue }
            guard let runtimeName = categories.first(where: { AssistantRouterRules.normalize($0) == AssistantRouterRules.normalize(seed) }) else { continue }
            if precededByMarker(text, needle, markers: targetMarkers) { return runtimeName }
            if copula, affirmativeCopulaPrecedes(text, needle) { return runtimeName }
        }
        return nil
    }

    /// ⭐ **模型那一格（`targetCategory`）的开关**：只有**用户自己的措辞**说了「要改分类」
    /// 时才让它进来。
    ///
    /// ⚠️⚠️ 判据是 `actionPrior == .recategorize`，⛔ **不是**「句子里出现过某个目标标记」。
    /// 第一版正是后者，评测台 P8 第一次跑就把它打穿了：`targetMarkers` 里有 `as`，
    /// 而归一化删空格之后 **`last month` 里就夹着 `as`** —— 于是
    /// 「delete all my Deliveroo entries from **last** month」被判成「说了要改成什么」，
    /// 模型那一格凭空填的 `餐饮` 活了下来，整句话落成 `contradictoryTarget` 被误拒。
    /// 这与 `containsControlMarker` 里 `Asda` 那条是**同一个两字母陷阱**，一天之内咬了两次。
    ///
    /// 换成动作先验之后判据变强了：删除句永远拿不到目标（先验说它是 delete），
    /// 而「所有 Tesco 都算生活用品」这种语义推理照样成立（`都算` 在 recategorize 那张表里）。
    /// 先验落空时一律丢掉模型那一格 —— 落点是一次明确的 `missingTargetCategory`，
    /// ⛔ 不是给一次批量改分类安上一个用户没说过的落点。
    static func wantsModelTarget(_ utterance: String) -> Bool {
        // ⭐ AW3-F01：只靠「记成」选中改分类时⛔ 不开模型那一格 —— 「记成」动词中立（记成垫付 / 记成共享 / 记成 50），
        //   与 `should all be` ⛔ 不进动作表的那条理由同一个（碑在 `.recategorize` 那一档）：开了它，「星巴克那几笔记成垫付」
        //   会拿到一个模型随手挑的分类。落点只从代码先验来（`targetMarkers` 收了「记成」+ 紧挨着的分类名）。
        actionPrior(utterance, ignoringRecordAs: true) == .recategorize
    }

    /// 代码侧先验：**紧跟在「改成」这类标记后面**的那个分类名。
    /// 命中即定案（对用户自己打的字做严格匹配，精度最高）。
    static func targetCategoryPrior(_ utterance: String, categories: [String]) -> String? {
        let text = AssistantRouterRules.normalize(utterance)
        // 系动词只在句里**没有任何动作词**时当目标标记（碑在 `copulaTargetMarkersCJK`）。
        let copula = actionPrior(utterance) == nil
        // 长名字优先：「日用品」与「日用」并存时，短的会先在长的里命中一次。
        let ordered = categories.sorted(by: { $0.count > $1.count })
            .filter { !AssistantRouterRules.normalize($0).isEmpty && mentionsCategoryAsWord($0, in: utterance) }
        // ⭐⭐ 2026-09-06（第二跳参数批的对抗验伪打出来的）：**这一半 2026-09-02 漏了。**
        //   `filterCategoryPrior` 那一支当天补了 `mentionsCategoryAsWord`（词边界），
        //   目标那一支**一直是裸子串** —— 一个分类叫 `Expense` 时「the Uber entries should all be **expense claims**」
        //   里 `Expense` ⊂ `expenseclaims` ⇒ 目标格被填成 `Expense`、`Claims` 又掉进筛选维，一句话被劈成两维照常执行。
        //   ⛔ 别只在新加的标记上加这道闸：既有标记（`改成` / `as` / `into`）同病。
        // ⭐⭐ **两遍走**（2026-09-08 对抗验伪）：先对**全部**分类跑显式标记（显式标记赢），一个都没命中才进系动词支 ——
        //   ⛔ 名字长度顺序不许决定落点：「the ones that are **groceries** should all be **dining**」一遍走时
        //   `Groceries` 排在前面、先被 `are` 命中 ⇒ 落点反向（Dining→Groceries）并照常执行。
        for name in ordered where precededByMarker(text, AssistantRouterRules.normalize(name), markers: targetMarkers) {
            return name
        }
        // 系动词支再加两道闸：① 句里有**单数指示语**（那笔 / 这笔 / that entry / the one i just…）时不认 ——
        //   单笔层没有改分类动作，掉回批量路时筛选维会圈中**整类**（「刚才那笔是日用不是餐饮」修前是安全误拒，
        //   放开就变成把所有餐饮改成日用）；② 被系动词修饰的分类**只能有一个**，第二个出现（否定后 / 关系从句里）⇒ 整格 nil。
        if copula, !mentionsSingularDeictic(utterance) {
            let hits = ordered.filter { copulaPrecedes($0, in: utterance) }
            if hits.count == 1 { return hits[0] }
            if hits.count > 1 { return nil }
        }
        return copula && !mentionsSingularDeictic(utterance)
            ? aliasedTargetCategory(utterance, categories: categories, copula: copula)
            : aliasedTargetCategory(utterance, categories: categories, copula: false)
    }

    /// 单数指示语（碑在 `targetCategoryPrior` 的系动词支）。⚠️ 与 `EntryEditRules.singularMarkers` 同族但**各自一份**：
    /// 那个文件引用 SwiftData 那棵树，Mac 上的 trace 探针编不到它（BRIEF §3.1）；这里只收最短的那几条。
    static let singularDeicticWords: [String] = [
        "那笔", "这笔", "那一笔", "这一笔", "刚才那", "刚刚那", "上一笔", "最后一笔", "刚记的",
        "that entry", "last entry", "that one", "this one", "the one i just", "the last one", "the one i logged",
    ]
    static func mentionsSingularDeictic(_ utterance: String) -> Bool {
        let text = AssistantRouterRules.normalize(utterance)
        let spaced = LedgerSentenceRules.spacedNormalize(utterance)
        return singularDeicticWords.contains { AssistantRouterRules.markerHit($0, normalizedText: text, spacedText: spaced) }
    }

    /// 代码侧先验：句子里提到、但**不是**目标分类的那个分类名 = 筛选维度。
    static func filterCategoryPrior(_ utterance: String,
                                    categories: [String],
                                    excluding target: String?) -> String? {
        let text = AssistantRouterRules.normalize(utterance)
        for name in categories.sorted(by: { $0.count > $1.count }) where name != target {
            let needle = AssistantRouterRules.normalize(name)
            guard !needle.isEmpty, text.contains(needle) else { continue }
            guard mentionsCategoryAsWord(name, in: utterance) else { continue }
            // 目标分类的那一次出现不算（「餐饮改成餐饮」这种同名档由零命中兜住）。
            if let target, AssistantRouterRules.normalize(target) == needle { continue }
            return name
        }
        return nil
    }

    /// 这个**分类名**作为一个词出现在原话里吗（2026-09-06 AI 接口审计 · 修复批）。
    ///
    /// ⚠️⚠️ 病例是本机实跑当场打出来的（探针 `scratchpad` 里那份，句子是语料的
    /// `ed-en-del-uber`）：`delete all my Uber entries this month` 拿到了
    /// **`category = Rent`** —— 归一化把空格删光之后 `ube**rent**ries` 里正夹着 `rent`
    /// （逐字就是碑上那个 `rent` ⊂ `different` 的例子，只是这一次它落在**删除**那条路上）。
    /// ⇒ 一句「删掉这个月所有 Uber 的账」被静默加上一个用户没说过的筛选维，
    ///   而收窄之后卡上「删掉 0 笔」看起来完全正常（那正是 `resolve` 里
    ///   「模型给的筛选分类必须在原话里出现过」那段碑说的同一件事，
    ///   只是这一次凭空多出来的那一维来自**代码先验自己**）。
    ///
    /// ⭐ 判据整条委托全仓唯一那份词边界（`LedgerSentenceRules.occursAsWord`，
    ///   口径 `.latinLetters`：数字与汉字都算边界）⇒ 中文分类名（「餐饮」「日用」）
    ///   走它的子串那一支，行为**逐字不变**；变的只有拉丁分类名。
    /// ⚠️ 判在**原话**上而不是归一化串上 —— 归一化删空白正是这个坑的成因。
    /// ⚠️ 失败方向：这一维被丢掉 = 范围**变宽**（危险方向），所以这道闸只在
    ///   「这个名字在原话里一次都没有作为词出现」时才丢 —— 那种情况下它本来就不是
    ///   用户说的那个分类。⛔ 别把它放宽成「模糊匹配」。
    static func mentionsCategoryAsWord(_ name: String, in utterance: String) -> Bool {
        LedgerSentenceRules.occursAsWord(name, in: utterance, boundary: .latinLetters)
    }

    // MARK: 4.4b 三个新动作的目标值（R-M0）

    /// `.setKind` 要改成的那一档。⭐ **判据整条走查动词那张词表**
    /// （`LedgerQueryRules.kindPrior`）—— 「垫付」在查和改里必须是**同一档**，
    /// 两份词表迟早会漂（与 `periodPrior` 共用同一条理由）。
    ///
    /// ⚠️ 先验落空时**不看模型那一格**：`.setKind` 落定却说不出改成哪一档，
    /// 落点是一次明确的 `missingTargetKind`，⛔ 不是给一次批量改档安上一个用户没说过的落点。
    static func targetKindPrior(_ utterance: String) -> LedgerQueryKind? {
        guard let kind = LedgerQueryRules.kindPrior(utterance) ?? targetOnlyKindPrior(utterance) else {
            return nil
        }
        guard kind != .plain else { return .plain }
        // ⭐⭐ 方向走窗口扫描（2026-09-05 AI 接口审计批；碑在 `LedgerSentenceRules` 的 4.5c 段）：
        //   「the Uber ones aren't expense claims any more」—— 反面表（`.plain` 那一族）只收
        //   `not a claim / not reimbursable`，而这句的否定词是 `aren't` ⇒ `kindPrior` 命中
        //   `expense claims` ⇒ 目标档 **reimbursable**：一句「不再是报销了」被标成报销 ——
        //   猜反一个档位是静默改口径（那一批从报销合计里整体挪进或挪出，列表上只是一个小箭头）。
        //   判据：这一档的**每一处**提及都紧挨着否定词 ⇒ 目标是普通（`.plain`）；
        //   有任何一处正面提及（「把没报销的都标成垫付」里「垫付」是正面的）⇒ 照旧那一档。
        //   ⛔ 别退回「反面表没命中就是正面」—— 那正是「这几笔取消分摊」栽过的形状。
        if kindMentionsAreAllNegated(kind, in: utterance) { return .plain }
        return kind
    }

    /// **改这一侧才有的目标语法**（2026-09-05 AI 接口审计批）：「mark them as **a loan**」。
    ///
    /// ⚠️ 与「判据整条走查动词那张词表」那块碑**不冲突**：查那张表收的是「这笔账是哪种钱」的
    /// **陈述**（`lent to` / `owes me`），而 `as a loan` / `as claims` 是「标成哪一档」的**目标**说法，
    /// 查账句里不出现。⚠️ 中文那半（「标成借出 / 标成借款 / 标成垫付」）靠查那张表就够
    /// （「借出」「借款」「垫付」本身就在表里），所以这里只有英文条目 —— 这是补对称，不是破对称。
    /// ⛔ 裸的 `loan` / `claim` 不收（`loan` ⊂ `Sloane Square`，`claim` 是查账的词）。
    /// ⭐ 2026-09-06 补 `.savingsDeposit` 那一档（本机实跑 `traces/proto/edit.en.jsonl`
    ///   `ed-en-kind-savings`：「mark them as savings, all the Monzo ones」→ `targetKind` nil
    ///   ⇒ 一次 `missingTargetKind` 误拒）。⚠️ 那一句是 **heldout**，⛔ 不是「对着它调」——
    ///   补的理由是**这张表自身的对称**：`as a loan` / `as claims` 在表里，
    ///   查那张表的 `.savingsDeposit` 只有「存入 / into savings / savings deposit」
    ///   （「标成哪一档」的目标说法在查账句里不出现，碑就在这个属性上）。
    ///   ⛔ `.topUp` 不补：查那张表的 `top up` 归一化后就是 `topup`，
    ///   「as top ups」已经命中（本机核过），再补一条就是同一个判据两份。
    static let targetOnlyKindMarkers: [(kind: LedgerQueryKind, markers: [String])] = [
        (.loan, ["as a loan", "as loans", "into a loan"]),
        (.reimbursable, ["as a claim", "as claims", "as an expense claim"]),
        (.savingsDeposit, ["as savings", "as a saving", "into a savings deposit"]),
    ]

    static func targetOnlyKindPrior(_ utterance: String) -> LedgerQueryKind? {
        let text = AssistantRouterRules.normalize(utterance)
        for entry in targetOnlyKindMarkers {
            for marker in entry.markers where text.contains(AssistantRouterRules.normalize(marker)) {
                return entry.kind
            }
        }
        return nil
    }

    /// 这一档的每一处提及都紧挨着否定词吗（碑在 `targetKindPrior`）。
    /// ⚠️ 一处提及都没有 ⇒ false（不是「全被否定」，是「没提」—— 调用方已经确认提过了）。
    static func kindMentionsAreAllNegated(_ kind: LedgerQueryKind, in utterance: String) -> Bool {
        let markers = (LedgerQueryRules.kindMarkers.first { $0.kind == kind }?.markers ?? [])
            + (targetOnlyKindMarkers.first { $0.kind == kind }?.markers ?? [])
        var mentioned = false
        for marker in markers {
            guard let polarity = LedgerSentenceRules.markerPolarity(utterance, markers: [marker]) else {
                continue
            }
            mentioned = true
            if polarity { return false }
        }
        return mentioned
    }

    /// `.setAccount` 的「清空」档：「这几笔不属于健身卡 / not on the card」。
    ///
    /// ⚠️ 与「改名成 X」**互斥**：`resolve` 里先取名字，取到了就不是清空
    ///（「把健身卡改名成健身年卡」里也有「卡」，光看清空标记会两条都成立）。
    static let clearAccountMarkers: [String] = AssistantLexiconL10n.merge(base: [
        "不属于", "不算这张卡", "卡里去掉", "移出这张卡", "不在卡里", "不是卡里的",
        "卡名清掉", "清掉卡名", "去掉卡名", "卡名去掉",   // 2026-09-05：与 `.setAccount` 动作表同批
        "not on the card", "off the card", "no longer on the card", "remove from the card",
        "clear the card",
    ], AssistantLexiconL10n.eClearAccount)

    static func mentionsClearAccount(_ utterance: String) -> Bool {
        let text = AssistantRouterRules.normalize(utterance)
        return clearAccountMarkers.contains { text.contains(AssistantRouterRules.normalize($0)) }
    }

    // MARK: 4.4c 波 3 的三张表（2026-09-02 · B3-02 / B3-03 / B3-04）

    /// **筛选维「一张卡都没归」**（B3-04 的「把那批没卡名的归到健身卡」）。
    ///
    /// ⚠️ 与 `clearAccountMarkers` **是两件事，⛔ 别合并**：那一张说的是
    /// 「把这几笔从卡上摘下来」（一个**动作**），这一张说的是「那批本来就没归卡的」
    /// （一个**筛选条件**）。合并之后「把那批没卡名的归到健身卡」会同时被判成
    /// 「清空账户」与「归到健身卡」——`unsupported` 那条自相矛盾的闸都接不住它
    /// （两者在 `.setAccount` 一档里是互斥赋值，先算的那个赢，而「先算哪个」不是判据）。
    /// ⛔ 裸的「没有」「no card」一个不收（通用词 / `no card needed` 这类）。
    static let emptyAccountMarkers: [String] = AssistantLexiconL10n.merge(base: [
        "没卡名", "没有卡名", "没写卡名", "没归卡", "没归到卡", "没标卡", "没填卡",
        // ⚠️⚠️ ⛔ **「不属于任何卡」「不在任何卡」刻意不收**（实读这两张表时抓到的）：
        //   它们是**清空那一族**的说法（`clearAccountMarkers` 收着「不属于」）——
        //   两边都收的话「这几笔不属于任何卡」会同时点亮「清空」与「只挑没归卡的」，
        //   而那两个条件的交集恒空 ⇒ 一句用户明确说了要做的事落成「没有匹配的账」。
        //   ⇒ 这一张只收**筛选**的说法（「那批没卡名的」），动作留给那一张。
        "没有卡的那些", "没卡的那些",
        "without a card", "with no card", "no card name", "not on any card",
        "without a card name", "no card yet",
    ], AssistantLexiconL10n.eEmptyAccount)

    static func mentionsEmptyAccount(_ utterance: String) -> Bool {
        let text = AssistantRouterRules.normalize(utterance)
        return emptyAccountMarkers.contains { text.contains(AssistantRouterRules.normalize($0)) }
    }

    /// 「归到 X」里那个 X 是**活名单里的一张卡**吗（B3-04 的分岔判据）。
    ///
    /// ⭐⭐ **它回答的是一句话里最贵的一个歧义：「归到 X」到底是改分类还是改账户。**
    /// 判据是**X 在哪张表里**：在分类表里 ⇒ 改分类（`targetCategoryPrior` 先答）；
    /// 在活卡名单里 ⇒ 改账户（这一条）；两张表都查不到 ⇒ 照旧落
    /// `missingTargetCategory`（一次明确拒绝，⛔ 不是给一次批量安一个用户没说过的落点）。
    ///
    /// ⚠️ 标记表刻意**只有「进到某个容器里」那一族**（归到 / 算到 / 移到 / into…）——
    /// ⛔ 别把 `targetMarkers` 整张搬过来：那里有 `to` / `as` 两字母词，
    /// 而归一化删空白之后 `Asda` 里就夹着 `as`（碑在 `containsControlMarker`）。
    /// ⭐ `shortMarkerBlocks` 之一（同 `eTargetMarkers` / `eScopeMarkers`）：
    /// `precededByMarker` 判的是「候选**紧挨着**的那一段」，短词在这里结构上误伤不了
    /// 别的词 —— 而落地卡本来就必须是**活名单里的一张**，值域已经被锁死一次。
    static let accountTargetMarkers: [String] = AssistantLexiconL10n.merge(base: [
        "归到", "归入", "归进", "算到", "算进", "移到", "放到", "转到", "挪到",
        "合并到", "合并进", "并进", "改名成", "改名为", "改名叫",
        "move to", "move onto", "put on", "onto the", "into the card", "merge into",
        "onto", "on the",
        // ⭐ 「merge the Oyster card **into the** Gym card」（2026-09-06 AI 接口审计 · 修复批）：
        //   英文的合并语序把**源卡**夹在动词与落地卡中间 ⇒ 表里那条连写的 `merge into`
        //   （归一化后 `mergeinto`）永远对不上，而 `into the card` 要求落地卡叫「the card」。
        //   本机实跑（补之前）：`merge the Oyster card into the Gym card` → `targetAccount` nil
        //   ⇒ 一次 `missingTargetAccount` 误拒，而用户两张卡都点了名。
        //   ⚠️ 中文那半早就有「合并到 / 合并进 / 并进」（语序天然把落地卡放在最后），
        //     这是**补对称**，不是新开一族。
        //   ⛔ 裸的 `into` 不收：这张表按 `head.hasSuffix` 判，而值域已经被活卡名单锁死一次，
        //     再短就要靠运气了（同 `Asda` 夹着 `as` 那块碑）。
        "into the",
    ], AssistantLexiconL10n.eAccountTarget)

    /// 活名单里那张被点名当**落地卡**的卡（长名字优先，同 `targetCategoryPrior`）。
    static func accountTargetPrior(_ utterance: String, accounts: [String]) -> String? {
        let text = AssistantRouterRules.normalize(utterance)
        for name in accounts.sorted(by: {
            AssistantRouterRules.normalize($0).count > AssistantRouterRules.normalize($1).count
        }) {
            let needle = AssistantRouterRules.normalize(name)
            guard !needle.isEmpty else { continue }
            if precededByMarker(text, needle, markers: accountTargetMarkers) { return name }
        }
        return nil
    }

    // MARK: 4.2b 目标证据（U-3 · E-b，主会话 2026-10-31）

    /// 原话里**用户自己点了落点**吗：目标标记紧挨着一个已有分类名（「改成 / 归到 … X」「to / as / en / zu / a / para X」），
    /// 或落地标记紧挨着活名单里的一张卡（「sur la / auf die / a la / para o Gym card」）。
    /// ⭐ 用途只有一个：没有动作词时，它是动作证据 —— 而动作只可能是可撤销的改分类 / 改账户（`resolvedSlots` 强制）。
    /// ⛔ 系动词支（「京东那些是购物」「Tesco 属于日用这一类」）不算：那是陈述，A2 `BulkActionEvidenceTests` 那一族照旧先问。
    /// ⚠️ 拉丁标记必须是名字前面**独立的一个词**（在保留空白的串上判）：`precededByMarker` 在删光空白的串上做后缀比对，
    ///   短标记（es a / fr en / pt em / de zu）会和词尾撞上（「categori**a** Compras」）—— 作「动作证据」太松。
    static func hasTargetOnlyEvidence(_ utterance: String, categories: [String], accounts: [String]) -> Bool {
        // ⛔ 删账指令永远不借这份证据改成改分类 / 改账户（合并 v28 时补，2026-10-31；主会话：删账句必须保住删的动作）——
        //   「scrap the £35 coffee on the Gym card」「quita el gasto de 35 € en Transporte」里 on the / en 后面是那一笔**所在**的卡 / 分类，
        //   不是落点。删账动词由批量动作表（`actionPrior`）与 v28 的单笔删账指令（`AssistantRouterRules.entryCommand`）认；
        //   这里只拦后者认出、前者没收的那几种说法（scrap / quita / tira / enlève / streich …）—— 落点照旧 `hasUnstatedAction`，问一句。
        if let command = AssistantRouterRules.entryCommand(utterance), command.kind == .delete { return false }
        let named = categories.sorted { $0.count > $1.count }
            .filter { !AssistantRouterRules.normalize($0).isEmpty && mentionsCategoryAsWord($0, in: utterance) }
        if named.contains(where: { markerStandsBefore($0, in: utterance, markers: targetMarkers) }) { return true }
        return accounts.contains { name in
            !AssistantRouterRules.normalize(name).isEmpty && markerStandsBefore(name, in: utterance, markers: accountTargetMarkers)
        }
    }

    /// 标记紧挨在名字前面：拉丁标记要是独立的词（保留空白的串上判），中日韩标记照 `precededByMarker` 的后缀口径。
    static func markerStandsBefore(_ name: String, in utterance: String, markers: [String]) -> Bool {
        let compact = AssistantRouterRules.normalize(utterance)
        let needle = AssistantRouterRules.normalize(name)
        let spaced = LedgerSentenceRules.spacedNormalize(utterance)
        let spacedName = NSRegularExpression.escapedPattern(for: LedgerSentenceRules.spacedNormalize(name))
        for marker in markers {
            if AssistantRouterRules.isLatinMarker(marker) {
                let m = NSRegularExpression.escapedPattern(for: LedgerSentenceRules.spacedNormalize(marker))
                if AssistantRouterRules.icuHit(#"(?<![\p{L}\p{N}])"# + m + #"\s+"# + spacedName + #"(?![\p{L}\p{N}])"#, spaced) {
                    return true
                }
            } else if precededByMarker(compact, needle, markers: [marker]) {
                return true
            }
        }
        return false
    }

    /// `.setSplit` 的目标值。nil = 这一句说不出方向（落一次 `missingTargetSplit`）。
    /// ⚠️ **反面先判**：「不算共享」里逐字含着「共享」。
    static let splitOffMarkers: [String] = AssistantLexiconL10n.merge(base: [
        "取消共享", "不是共享", "不算共享", "去掉共享", "不共享了", "取消aa", "不是aa",
        "取消分摊", "取消均摊", "不分摊了", "不是分摊",   // 2026-09-05：「这几笔取消分摊」（简报原句）
        // ⚠️ 缩合形态单列，理由见 `actionMarkers` 里 `.setSplit` 那一段。
        "not shared", "aren't shared", "isn't shared", "no longer shared",
        "remove the shared", "unshare",
    ], AssistantLexiconL10n.eSplitOff)

    /// `.setSplit` 的**正面**（动作词自带方向的那一族）。
    ///
    /// ⭐⭐ **与 `actionMarkers` 里 `.setSplit` 那一档读同一份 l10n 块**
    /// （`eActionSetSplit`）—— ⛔ 别再把它写成函数体里的一个中英数组
    /// （2026-09-02 波 3 收账批修的就是这个）：能把句子**选中**这一档的词，
    /// 必须同时能**判方向**，否则那几条词恒落一次 `missingTargetSplit`，而拒绝卡
    /// 印给用户照着说的例句逐字就是它们 —— 用户照着说一遍，拿到一模一样的拒绝。
    /// 本机实跑（改之前）：fr/de/es/pt 四语的「标成共享」全部 `targetSplit = nil`。
    /// ⚠️ 块里那三条反向条目（`plus partagé` 等）逐字在 `eSplitOff` 里，而反面**先判**
    ///    ⇒ 并进来不会把反面句子判成正面。
    static let splitOnMarkers: [String] = AssistantLexiconL10n.merge(base: [
        "标成共享", "标为共享", "标记成共享", "标上共享", "算共享",
        "都是共享", "标成分摊", "算分摊", "都算aa", "都是aa",
        "都均摊", "算均摊", "as shared", "them shared",
        "as split",   // 2026-09-05：与 `.setSplit` 动作表同批（能选中这一档的词必须能判方向）
    ], AssistantLexiconL10n.eActionSetSplit)

    static func targetSplitPrior(_ utterance: String) -> Bool? {
        let text = AssistantRouterRules.normalize(utterance)
        if splitOffMarkers.contains(where: { text.contains(AssistantRouterRules.normalize($0)) }) {
            return false
        }
        // ⭐⭐ **方向整条走窗口扫描**（碑在 `LedgerSentenceRules` 的 4.5c 段）：
        //   正面词命中处的紧邻窗口里有否定词 ⇒ 反面。⛔ 别退回「反面表没命中就是正面」——
        //   那正是「这几笔取消分摊」被判成「标上共享」的成因。
        //   ⚠️ 两张正面表要**一起**喂进去（记那一侧的 `splitMarkers` + 改这一侧的
        //   `splitOnMarkers`），否则「märcalos como compartidos」这一族又只剩半个方向。
        return LedgerSentenceRules.markerPolarity(
            utterance, markers: LedgerSentenceRules.splitMarkers + splitOnMarkers,
            wordMarkers: (LedgerSentenceRules.bareSplitWordApplies(utterance)
                ? LedgerSentenceRules.splitWordMarkers : []) + LedgerSentenceRules.splitLatinWordMarkers)
    }

    /// `.setTaxTag` 的目标值。nil = 说不出方向（落一次 `missingTargetTax`）。
    /// ⚠️ **反面先判**：「不用报税」里逐字含着「报税」。
    static let taxOffMarkers: [String] = AssistantLexiconL10n.merge(base: [
        "取消报税", "不用报税", "不报税了", "去掉报税", "不算报税", "不要报税",
        "not for tax", "no longer for tax", "remove the tax", "untag the tax",
    ], AssistantLexiconL10n.eTaxOff)

    /// `.setTaxTag` 的**正面**。⭐ 与 `splitOnMarkers` 同一条纪律（读 `eActionSetTaxTag`）。
    static let taxOnMarkers: [String] = AssistantLexiconL10n.merge(base: [
        "标上报税", "标成报税", "标记成报税", "标为报税", "标上税务",
        "算报税", "都报税", "税务标",
        // ⭐ 2026-09-07：`for the tax man`（碑在 `.setTaxTag` 那一档）。`markerPolarity` 忽略空白比对 ⇒ 一条盖两种写法。
        "taxman",
    ], AssistantLexiconL10n.eActionSetTaxTag)

    static func targetTaxPrior(_ utterance: String) -> Bool? {
        let text = AssistantRouterRules.normalize(utterance)
        if taxOffMarkers.contains(where: { text.contains(AssistantRouterRules.normalize($0)) }) {
            return false
        }
        // ⭐ 正面整条走**记账那一侧的同一张表**（`LedgerSentenceRules.taxMarkers`）——
        //   ⛔ 别在这里另抄一份：「报税要用」在记和改里必须指同一件事。
        // ⭐⭐ 方向走窗口扫描（同 `targetSplitPrior`）。改之前这一支的病例是
        //   「把这些的**税务标去掉**」→ true（否定词在词组后面，反面表结构上接不住）。
        return LedgerSentenceRules.markerPolarity(
            utterance, markers: LedgerSentenceRules.taxMarkers + taxOnMarkers,
            wordMarkers: LedgerSentenceRules.taxWordMarkers)
    }

    /// 「改名成 X」里的那个 X —— **紧跟在改名标记后面**的那一段。
    ///
    /// ⚠️⚠️ 它与 `targetCategoryPrior` 有一处根本不同：**账户名不在任何一张词表里**
    /// （账户没有自己的表，名单是全表 `distinct accountName`，而这个文件够不着库）。
    /// 所以这里只能从原话里**切**一段出来，判据因此必须保守：
    ///  ① 只认紧跟在标记后面的那一段（到句末或到下一个标点/空白为止）；
    ///  ② 长度 2…40；③ 不许是纯数字；④ 不许夹控制词。
    /// ⚠️ 已知代价（接受）：带空格的账户名（`Gym Card`）只切得到第一个词。
    ///    落点是**确认卡上印着切出来的那个名字**，用户一眼看得见改错了 ——
    ///    而反方向（切太多）会把半句话写进一百笔账的账户名里。
    static let renameTargetMarkers: [String] = AssistantLexiconL10n.merge(base: [
        "改名成", "改名为", "改名叫", "重命名成", "重命名为", "合并到", "合并进", "并进",
        "rename to", "renamed to", "merge into", "merged into",
    ], AssistantLexiconL10n.eRenameTarget)

    static func targetAccountPrior(_ utterance: String) -> String? {
        // ⚠️ 判在**原文**上而不是归一化串上：归一化删空白之后切不出「到句末」。
        // ⚠️⚠️ **而且只在原串上找**（2026-09-05 修）：此前是 `utterance.lowercased().range(of:)`
        //    拿到的 index 去切 `utterance` —— 两个串的存储可以不同（快捷指令 / JSON 递进来的是
        //    NSString 桥接串，UTF-16 存储；`lowercased()` 出来的是原生 UTF-8 串），index 一跨串
        //    就是 SIGTRAP。本机实撞：「把健身卡改名成健身年卡」以桥接串喂进来当场崩
        //    （`NSString(string:) as String`），原生串则正常 —— 会红的读者在
        //    `BridgedStringSafetyTests`。`notePrior` 早在波 3 就为同一个坑立过碑。
        for marker in renameTargetMarkers.sorted(by: { $0.count > $1.count }) {
            guard let range = utterance.range(of: marker, options: [.caseInsensitive]) else { continue }
            // ⚠️ 先吃掉标记后面的空白（2026-09-05 修）：拉丁标记后面**必然**跟一个空格
            //    （`merge into Fitness`），此前 `prefix { !isWhitespace }` 在第一个字符就停 ⇒
            //    候选恒为空串 ⇒ 英文的 `rename to X` / `merge into X` 从来没切出过东西。
            //    中文标记贴着名字（「改名成健身年卡」）所以从没露馅。`loanCounterparty` 同款写法。
            let tail = utterance[range.upperBound...].drop { $0.isWhitespace }
            let candidate = tail
                .prefix { !$0.isWhitespace && !$0.isPunctuation && $0 != "，" && $0 != "。" }
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard candidate.count >= 2, candidate.count <= 40 else { continue }
            guard candidate.contains(where: { !$0.isNumber }) else { continue }
            guard !containsControlMarker(AssistantRouterRules.normalize(candidate)) else { continue }
            return candidate
        }
        // ⭐ 英文的「rename X **to** Y」（2026-09-05 AI 接口审计批）：上面那张表只收**连写**的
        //    `rename to`，而英文把旧名夹在中间 —— 「Rename Gym card to Fitness」本机实跑 → nil
        //    ⇒ 一次 `missingTargetAccount` 误拒（用户明明说了新名字）。判据：句子里有 rename /
        //    renamed / call it / change the name，取**最后一个** ` to ` 之后到句末（或标点）那一段，
        //    其余四道闸（长度 / 非纯数字 / 无控制词）照旧。⛔ 中文那半不走这里（中文没有这个语序）。
        if let range = utterance.icuRange(of: #"\b(rename|renamed|renaming|call it|change the name|change its name)\b"#,
                                       options: [.regularExpression, .caseInsensitive]),
           let toRange = utterance.range(of: " to ", options: [.backwards, .caseInsensitive],
                                         range: range.upperBound..<utterance.endIndex) {
            let candidate = utterance[toRange.upperBound...]
                .prefix { !$0.isPunctuation && $0 != "，" && $0 != "。" }
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if candidate.count >= 2, candidate.count <= 40,
               candidate.contains(where: { !$0.isNumber }),
               !containsControlMarker(AssistantRouterRules.normalize(candidate)) {
                return candidate
            }
        }
        return nil
    }

    // MARK: 4.5 商户那一格的闸门

    /// ⚠️⚠️ **四条闸与 R-D 只有第 ④ 条不同，而那一条正是本轮的活**：
    /// R-D 的 ④ 要求商户前面有一个**地点介词**（在/去/从/at/from），因为查账的句子
    /// 会把商户标成一个地方。改账的句子不长这样 —— 「上个月**所有** Tesco 改成日用」
    /// 里 `Tesco` 前面是「所有」，「Change **all my** Tesco entries」前面是「my」。
    /// 照抄 R-D 的表会把本轮的门面句整句废掉（商户被丢 → `needsNarrowerScope` 拒绝）。
    ///
    /// 所以这里的 ④ 收的是**范围词 ∪ 地点介词**：两族都在，一个都不能少
    /// （「把在 Tesco 的账都改成日用」两种都出现过）。
    ///
    /// ⚠️ 已知代价与 R-D 同向但**后果相反**：闸门放过一个错的商户串 = 改错账
    /// （查那边只是过滤错一个数）。兜底不在这一层 ——
    /// ⭐ **确认卡必须印出商户名 + 前几笔样本行**（`BulkEditPlan.samples`），
    ///   那是用户唯一能发现「它抓错了店」的地方，而这一步（删除档）不可撤销。
    static let scopeMarkers: [String] = AssistantLexiconL10n.merge(base: [
        // 范围词（改账的句子长这样）
        "所有", "全部", "把", "所有的", "全部的", "这些", "那些", "凡是", "凡", "所有在",
        // ⭐⭐ `these` / `those` 是 2026-09-02 波 3 补的，而它是**「中英两张表不对称」
        //    这个形状的第 N 次复发**：中文半边从 R-E 起就有「这些」「那些」，
        //    英文半边**一个都没有** —— 实跑（补之前）「these Nando's ones aren't shared
        //    any more」的商户格被第 ④ 条整格丢掉 ⇒ 一次 `needsNarrowerScope` 误拒，
        //    而用户明明点了名。⚠️ 它按 `head.hasSuffix` 判（只看商户**紧挨着**的那一段），
        //    所以短词在这张表上结构上误伤不了别的词（碑在 `shortMarkerBlocks`）。
        "all", "every", "allmy", "my", "the", "these", "those", "of", "any",
        // ⭐⭐ 时段词（2026-09-05 AI 接口审计批）：「把这个月 Tesco 的账都改成日用」「上个月 Waterstones
        //    的都标成报税要用」（closure §二③ 自己举的门面句）「mark last month's Waterstones entries…」——
        //    商户前面紧挨的是**时段词**，此前不在这张表里 ⇒ 商户整格被丢 ⇒ `needsNarrowerScope` 误拒，
        //    而用户明明点了店名。⚠️ 加时段词是把范围**收窄**（多一个商户维），不是放宽；
        //    ⛔ 「刚才 / 刚刚 / just」**刻意不加**：那一族要让商户落空、ref 退成 `.justLogged`
        //    （波 4 收波批注②的裁定，碑在 `EntryRef.justLogged`）。
        "这个月", "上个月", "本月", "今年", "去年", "这周", "上周", "本周", "这星期", "上星期", "昨天", "今天",
        "thismonth's", "lastmonth's", "thisyear's", "lastyear's", "thisweek's", "lastweek's",
        "today's", "yesterday's", "month's", "year's", "week's",
        // 地点介词（与 R-D 同一族，「把在 Tesco 的账…」用得到）
        // ⭐ R-M4 补「跟 / with」：借贷把对手方放进 merchant 格，「跟老王的账结清了」
        //   里 `老王` 前面是「跟」—— 此前整格被 ④ 丢掉，落点是一次 needsNarrowerScope
        //   误拒（用户明明点名了人）。查那边同一批（`LedgerQueryRules.placeMarkers`）。
        "在", "去", "从", "跟", "at", "from", "with",
    ], AssistantLexiconL10n.eScopeMarkers)

    /// **账本单位词**。它们从来不是店名，但句法位置和店名一模一样
    /// （「删掉所有**账**」里的「账」前面正好跟着「所有」，四道闸全过）。
    ///
    /// ⚠️ 2026-08-18 R-E（评测台 P8 实测）：「删掉所有账」拿到了 `merchant=账` ——
    /// 一句「删掉全部账本」被悄悄收窄成「删掉商户名里带『账』的那几笔」。
    /// 收窄型的错**在卡上看不出异常**（卡照样印 N 笔和样本行），所以只能在这里挡。
    static let ledgerNouns: [String] = AssistantLexiconL10n.merge(base: [
        "账", "笔", "条", "的账", "账单", "记录", "流水", "交易", "账本", "台账",
        "entry", "entries", "transaction", "transactions", "record", "records",
    ], AssistantLexiconL10n.eLedgerNouns)

    /// **商户后缀位**：候选**后面**紧跟着这一段时，候选站的就是店名位
    /// （2026-09-06 AI 接口审计 · 修复批；INVENTORY `inv-zh-061` 点名的那条修法）。
    ///
    /// ⚠️⚠️ 与 `scopeMarkers` 的分工是**句法位置**（⛔ 别合成一张表）：那一张判的是
    /// 「候选**前面**是什么」，这一张判的是「候选**后面**是什么」。中文的领属结构把
    /// 店名放在最前面（「老王**的都**结清了」「Waterstones **那笔**只报回来 30」），
    /// 前面那一张结构上接不住 —— 本机实跑：两句的 merchant 整格被丢 ⇒
    /// `needsNarrowerScope` / `.noReceipt` 误拒，而用户明明点了名。
    ///
    /// ⛔ **裸的「的」不收**：那是中文里最常见的一个字，收了等于把 ④ 整条废掉
    ///   （「便宜的那些」里的「便宜」会当场变成店名）。收的是「的 + 一个账本位置词」。
    /// ⛔ 英文半边**只有 `ones` / `one`**：`entry` / `entries` / `transaction(s)` /
    ///   `record(s)` 早在 `ledgerNouns` 里（那张表两处都参加），这里补的是
    ///   「the Tesco **ones**」那一族的句首形态 —— 这是补对称，不是新开一族。
    /// ⚠️ 「那几笔 / 这几笔」在这里是**后缀**（合法的店名位），在
    ///   `deicticPhrases` 里是**候选自身**（永远不是店名）—— 同一个词两个角色，
    ///   而角色由位置决定（同 `LedgerEditRequest.kind` 身兼两职那块碑）。
    /// 四语后缀位置词由 `eTrailingScopeMarkers` 合入；不扩大回执指代的批量范围。
    static let trailingScopeMarkers: [String] = AssistantLexiconL10n.merge(base: [
        "的账", "的都", "的全", "的那些", "的这些", "的账单", "的记录", "的流水", "的交易",
        "那笔", "这笔", "那一笔", "这一笔", "那几笔", "这几笔", "那条", "这条",
        "那些账", "这些账", "那批", "这批",
        "ones", "one",
    ], AssistantLexiconL10n.eTrailingScopeMarkers)

    /// **指代短语**：一个模型可能整段灌进商户格、而它永远不是一个店名的说法。
    ///
    /// ⚠️ 病例（本机实跑，`traces/proto/edit.zh.jsonl` · `ed-zh-amt-expensive`）：
    /// 「把**贵的那几笔**都删了」—— 模型把整段 `贵的那几笔` 灌进 merchant，
    /// 而它前面紧跟着「把」（`scopeMarkers` 第一条）⇒ 四道闸全过 ⇒ `hasScope` 为真
    /// ⇒ 那一句**说不出一个数**的按金额挑账**绕过了**范围咽喉，落成一次删除请求
    /// （删掉「商户名里带『贵的那几笔』的账」= 通常 0 笔，卡上却是一次删除确认）。
    /// 期望的落点是 `needsNarrowerScope`（语料逐字写着），而拒绝话术里那句
    /// 「说清楚是哪家店」正是这一族该听到的话。
    ///
    /// ⛔ 收词标准：**这个词组出现在一个候选里时，那个候选一定不是店名**。
    ///   ⛔ 裸的 `the ones` 不收 —— `The One Stop`（英国便利店连锁）里正夹着它，
    ///     而误伤一个真店名的落点是一次 `needsNarrowerScope` 误拒（§2.8 最该盯的一格）。
    ///   ⛔ 裸的「几笔」不收 —— 它是查动词的词（`aggregateMarkers`），
    ///     而那张表刻意不参加 `containsControlMarker`（碑就在那个函数上）。
    /// 四语由已注册的 `eDeicticPhrases` 合入，同样只会否决候选。
    static let deicticPhrases: [String] = AssistantLexiconL10n.merge(base: [
        "这几笔", "那几笔", "这些账", "那些账", "这笔账", "那笔账", "这些", "那些",
        "这批", "那批", "这几条", "那几条",
        "these ones", "those ones", "these entries", "those entries",
        "this one", "that one", "these transactions", "those transactions",
    ], AssistantLexiconL10n.eDeicticPhrases)

    /// **商户格停用词**：一族**形容词 / 量级词** —— 它们命名的是一笔账的**属性**
    /// （大小 / 新旧 / 贵贱），不是一个经营主体，所以它们**永远**不是店名。
    ///
    /// ⚠️ 病例（本机实跑，`traces/hop2/edit.en.jsonl` · `ed-en-amt-big`）：
    /// 「delete all my **big** entries from last month」—— 模型把 `big` 灌进 merchant，
    /// 而它前面紧跟着 `my`（`scopeMarkers` 里那一条）⇒ 闸 ④ 放行 ⇒ `hasScope` 为真
    /// ⇒ 一句**说不出一个数**的按金额挑账**绕过了**范围咽喉，落成一次删除请求。
    /// 本机只读探针直调判据坐实：`sanitizedMerchant("big", in: "delete all my big
    /// entries from last month")` == `"big"`，`unsupported` 从此为 nil；
    /// 商户格空掉之后同一句 `scripts/ailab/trace/run.sh --no-model` 实跑落
    /// `UNSUPPORTED=needsNarrowerScope` —— 语料逐字要的就是那个落点。
    ///
    /// ⭐ 与 `deicticPhrases` **同一族判据、两种词性**：那一张收**指代词**
    /// （这几笔 / these ones），这一张收**形容词**。中文半边今天是**靠运气绿的** ——
    /// `ed-zh-amt-expensive` 只是碰巧模型把整段「贵的那几笔」灌了回来被 ②b 吃掉；
    /// 本机实测模型只要回「贵的」，`sanitizedMerchant("贵的", in: "把贵的账都删了")`
    /// 就是 `"贵的"`（同一个病，中英各一半）。
    ///
    /// ⛔⛔ **消费口径必须换成「整串相等」，⛔ 不是 `deicticPhrases` 那种 contains**：
    ///   这一族全是短词，子串口径会当场毁掉真店名。本机实测这些今天全都活着，
    ///   而它们每一个都夹着一条停用词：`Bigos` ⊃ big、`Goldsmiths` ⊃ old、
    ///   `Cheapside Coffee` ⊃ cheap、`Smallbone` ⊃ small、`Old Spitalfields` ⊃ old、
    ///   `Big Yellow` ⊃ big、`便宜坊` ⊃ 便宜、`大润发` ⊃ 大、`贵州茅台` ⊃ 贵。
    ///   判据见 `isMerchantStopword`：33 个真店名对照实测**0 变化**。
    ///
    /// ⛔ 收词标准（三条都要过）：
    ///   ① 它命名的是**一笔账的属性**，不是一个经营主体；
    ///   ② **世界上没有一家店整个名字就叫它**（`Big Yellow` / `Old Spitalfields` /
    ///     `便宜坊` 都是**词组**，在「整串相等」口径下一个字都不掉）；
    ///   ③ 它**没有更好的落点**。
    /// ⛔ `duplicate` / 「重复」**刻意不收**：本机实测 `LedgerEditRules.refusal(for:)`
    ///   已经在模型之前就返回 `.duplicateDetection`（三句实测全部命中：`delete the
    ///   duplicate entries from last week` / `delete all my duplicate entries from last
    ///   week` / 「把重复的账都删了」），那是一句**点名的**拒绝，比 `needsNarrowerScope`
    ///   准；收进来是死条目 ——「别往表里加没救到任何句子的词」。
    /// ⛔ `random` / 「随便的」不收：想不出一句真人会说的批量请求（同一条理由）。
    ///
    /// ⚠️⚠️ **中文半边写的是「剥完『的』之后」的进闸形态，⛔ 不是词典形态**：
    ///   `sanitizedMerchant` 顶上那条剥离循环只在**剩下 ≥ 2 个字**时才剥，本机逐条实测：
    ///   `便宜的→便宜`、`最近的→最近`、`大额的→大额`、`小额的→小额`（剥了），
    ///   而 `贵的→贵的`、`大的→大的`、`小的→小的`、`旧的→旧的`、`老的→老的`（剩 1 个字，没剥）。
    ///   ⛔ 别「顺手补齐」成 `便宜的`：那一条永远匹配不上。
    /// ⚠️ **只补「改」这一支**：查那一支（`LedgerQueryRules.sanitizedMerchant`）的闸 ④
    ///   要求候选**紧跟在地点介词后面**（`at` / `from` / `with` / 在 / 去 / 从 / 跟），
    ///   形容词从不站那个位置 —— 本机实测「how much did I spend on my big entries last
    ///   month」整格已经是 nil ⇒ 那一支**结构上够不着**，不是遗漏。
    /// 四语由 `eMerchantStopwords` 合入；候选必须整串耗尽，店名的子串不算。
    static let merchantStopwords: [String] = AssistantLexiconL10n.merge(base: [
        "big", "small", "large", "old", "recent", "expensive", "cheap",
        "贵的", "大的", "小的", "旧的", "老的", "便宜", "最近", "大额", "小额",
    ], AssistantLexiconL10n.eMerchantStopwords)

    /// 候选**整串**就是一个停用词吗（闸 ②c）。
    ///
    /// 两种形态，**都要求整串用完** —— 剩下的那一截必须自己也恰好是一条已知的账本词，
    /// ⛔ 所以这不是「前缀匹配」：
    ///  · 停用词本身：`big` / 「贵的」；
    ///  · 停用词 + **一个**账本单位词或指代量词：`big entries` / 「贵的账」/
    ///    「便宜的账」（`的账` 就在 `ledgerNouns` 里）/ `big ones`（`ones` 在
    ///    `trailingScopeMarkers` 里）—— 本机实测这四种形态**修前全部活着**。
    ///
    /// ⚠️ 真店名一律不掉，因为剩下那一截不是账本词：`便宜坊` 剩「坊」、
    ///   `Cheapside Coffee` 剩 `sidecoffee`、`Bigos` 剩 `os`、`大润发` 连前缀都不匹配。
    /// ⚠️ 已知代价（**接受**，方向安全）：一家真叫「形容词 + 账本名词」的店
    ///   （`Old Records` 这种）会被误拒。落点是一次 `needsNarrowerScope`（「说清楚是哪家店」），
    ///   ⛔ 不是一次删错一批账 —— 这一格上后者才是唯一不可接受的方向。
    static func isMerchantStopword(_ normalizedCandidate: String) -> Bool {
        for word in merchantStopwords {
            let stop = AssistantRouterRules.normalize(word)
            guard !stop.isEmpty, normalizedCandidate.hasPrefix(stop) else { continue }
            let tail = String(normalizedCandidate.dropFirst(stop.count))
            if tail.isEmpty { return true }
            if ledgerNouns.contains(where: { AssistantRouterRules.normalize($0) == tail }) { return true }
            if trailingScopeMarkers.contains(where: { AssistantRouterRules.normalize($0) == tail }) { return true }
        }
        return false
    }

    static func sanitizedMerchant(_ raw: String?,
                                  in utterance: String,
                                  categories: [String] = []) -> String? {
        guard let raw else { return nil }
        var clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // ⭐ 中文领属助词「的」不是名字的一部分（2026-09-06 修）：本机实跑
        //   「老王的都结清了」模型给的是 `老王的` —— 带着它，第 ④ 条闸看到的后缀是
        //   「都结清了」（不在任何一张表里）⇒ 整格被丢 ⇒ 一次 `needsNarrowerScope` 误拒。
        //   ⛔ 英文的所有格 `'s` **不许照做**：`Nando's` / `Sainsbury's` 里那两个字符
        //   就是店名本身（同一条纪律的两半，⛔ 别「顺手对称」）。
        while clean.hasSuffix("的"), clean.dropLast().count >= 2 { clean = String(clean.dropLast()) }
        // ⭐ **前缀吸附**（2026-09-06 AI 接口审计 · 第二跳参数批）：模型把用户写的店名
        //   **截短**了 —— 把候选换成原话里以它开头的那个整词。病例、方向分析与四条护栏
        //   在 `snappedMerchant` 上（⛔ 改之前先读完，那是一次扩大匹配面的改动）。
        //   ⚠️⚠️ **摆在闸链最前面是判据的一部分**：吸出来的词必须重走 ⓪②②b③④⑤ 一遍。
        //   本机实测 `sanitizedMerchant("entri", in: "delete all my entries this month")`：
        //   吸成 `entries` 之后被 ⓪ 那道账本单位词照旧掉格 ⇒ 仍然 nil。
        //   ⇒ 挪到闸 ⑤ 那一行去吸附就绕过了前面几道，⛔ 别挪。
        //   ⚠️ 也刻意摆在 40 字上限**之前**：上限要判在吸附之后的值上（吸附只会变长）。
        if let snapped = snappedMerchant(clean, in: utterance) { clean = snapped }
        guard !clean.isEmpty, clean.count <= 40 else { return nil }
        // 纯数字不是商户名（多半是被灌进来的金额）。
        guard clean.contains(where: { !$0.isNumber && $0 != "." && $0 != "," }) else { return nil }
        // ②d **候选自己就是一句金额条件**（2026-09-22，AFM 3 适配批）。AFM 3 在「把超过 100 的账都删掉」
        //    上给的商户格是 `超过 100 的账`、在「把这个月超过 500 的都标成垫付」上是 `超过 500`
        //    （`scratchpad/afm3-2026-09-22/adapt/actual/P8.diff`：`r-amount` / `e-amount-setkind`）——
        //    两个串都是原话的真子串、后面都紧跟着「都」（范围位），下面每一道闸都放行。
        //    判据照一句话记账那条链路的闸 ③（`LedgerSentenceRules.sanitizedMerchant`：候选含着金额
        //    token 就不是店名）的口径；这里没有金额 token 表，拿的是查 / 改共用的金额解析器本身：
        //    **候选自己能被 `amountBounds` 读出一个阈值 ⇒ 它是金额短语**（`looksLikeAmountClause`）。
        //    ⚠️ 方向：丢掉这一格不会把范围放宽 —— 金额维由 `amountBounds(utterance)` 另外读出，
        //    `hasScope` 仍为真；丢掉的只是一个「商户名里含『超过 100 的账』」的假条件（那会让命中恒为
        //    0 笔，卡上却印着一次删除）。已知代价（推演，未见实例）：店名里含「比较词 + 紧跟数字」的店
        //    会掉格 ⇒ 一次 `needsNarrowerScope` 误拒，⛔ 不是删错账。
        //    AFM 2 golden（P7 + P8）里出现过的 16 个商户串没有一个读得出阈值 ⇒ 零变化。
        guard !LedgerQueryRules.looksLikeAmountClause(clean) else { return nil }

        let haystack = AssistantRouterRules.normalize(utterance)
        if LedgerSentenceRules.merchantIsOnlyContext(clean, in: utterance) { return nil }
        let needle = AssistantRouterRules.normalize(clean)
        guard !needle.isEmpty, needle.count < haystack.count else { return nil }   // ① 真子串
        // ⓪ 一个字的候选不是店名。⚠️ 方向安全：丢掉它落在一次明确拒绝上，
        //    而放过它落在「悄悄改了另一批账」上。
        guard needle.count > 1 else { return nil }
        guard !ledgerNouns.contains(where: {                                       // ⓪ 账本单位词
            AssistantRouterRules.normalize($0) == needle
        }) else { return nil }
        guard haystack.contains(needle) else { return nil }
        guard !containsControlMarker(needle) else { return nil }                   // ② 不夹控制词
        guard !deicticPhrases.contains(where: {                                    // ②b 不是指代短语
            needle.contains(AssistantRouterRules.normalize($0))
        }) else { return nil }
        // ②c 不是形容词 / 量级词（碑在 `merchantStopwords`）。
        // ⚠️ 这里只负责**不让它进商户格**；「这句话该拒绝」那一半由 `resolve` 记进
        //    `LedgerEditRequest.amountAdjectiveScope` ——⛔ 光抹掉这一格会让范围变宽，
        //    整段理由在那一格的碑上（对抗验伪打出来的两条反例逐字在那儿）。
        guard !isMerchantStopword(needle) else { return nil }

        guard !categories.contains(where: {                                        // ③ 不是分类名
            AssistantRouterRules.normalize($0) == needle
        }) else { return nil }
        // ⑤ **拉丁候选要过词边界**（2026-09-06 AI 接口审计 · 修复批）。
        //   ⚠️⚠️ 上面那道 ① 是**裸 `contains`** —— 而本仓为这件事栽过 11 次
        //   （`rent` ⊂ `different`、`as` ⊂ `Asda`、`tax` ⊂ `taxi`）。这一格上的病例
        //   本机实跑坐实（`traces/proto/edit.en.jsonl` · `ed-en-del-nospace`）：
        //   「delete all my **ubereats** entries this month」模型只抄回了 `Uber`，
        //   而 `uber` 确实是 `ubereats` 的子串 ⇒ ① 放行 ⇒ 圈出来的是**真正的 Uber 那批账
        //   加上 ubereats 那批**（`LedgerRowMatcher` 当时也按子串认；AW3 ⑱ 起批量写入对拉丁店名按整词）⇒ **删掉的比他说的多**，
        //   而那正是红线里唯一不可接受的方向。
        //   ⭐ 判据整条委托全仓唯一那份词边界（`LedgerSentenceRules.occursAsWord`，
        //     口径 `.latinLetters`：数字与汉字都算边界）——⛔ 别在这里抄第二份。
        //   ⚠️ **判在原话上而不是归一化串上**：归一化把空格删光了，
        //     「these Nando's ones」里 `nando's` 两边就都成了字母（那一句会当场误伤）。
        //   ⚠️ **只在候选真的出现在原话里时才判**：模型常常回一个换了写法的串
        //     （原话 `ubereats`、它回 `Uber Eats`）—— 那种一次都对不上，
        //     交给 ① 那道归一化子串闸照旧放行，⛔ 别把它当成「每一次出现都被夹住」。
        //   ⭐ 2026-09-06 补：**「候选是原话某个整词的开头」那一支已经在闸链最前面被
        //     `snappedMerchant` 吸附走了**（`Uber` → `ubereats`、`Waterston` → `Waterstons`）。
        //     走到这一行还被拒的，是**中缀 / 后缀**那一族（`rent` ⊂ `parent`、`as` ⊂ `Asda`）
        //     和「以它开头的整词不唯一」那一族 —— 那两族照旧整格丢掉，一个字没放松。
        let occursInRaw = utterance.lowercased().contains(clean.lowercased())
        if occursInRaw,
           !LedgerSentenceRules.occursAsWord(clean, in: utterance, boundary: .latinLetters) {
            return nil
        }
        guard merchantScopeSatisfied(haystack, needle) else { return nil }          // ④
        return clean
    }

    /// **第一人称并列剪枝**：候选是「X and I」/「我和 X」这种把说话人自己也算进去的
    /// 并列结构时，剪掉自己那一半，回剩下的名字（剪不动就回 nil）。
    ///
    /// ⚠️ 病例（本机实跑，`traces/hop2/edit.en.jsonl` · `ed-en-settle-tom-2`）：
    /// 「Tom and I are all settled up now」—— 模型 `merchant = "Tom and I"`，闸 ④ **正确地**
    /// 拒掉它（那本来就不是一个名字）⇒ 商户整格空。而 `结清 / settled up` 让
    /// `kind = .loan` 非空 ⇒ `hasScope` 恒真 ⇒ **走不到** `needsNarrowerScope` 那道咽喉
    /// ⇒ 落点是「结清**所有人**的欠款」，⛔ 不是一次误拒。
    ///
    /// ⛔⛔ **判据只看候选串本身，⛔ 一个字都不许去原话里扫**（理由在调用点那段碑上）。
    /// ⚠️ 剪完必须过长度闸：拉丁 ≥3 个字母（`Me and Em` 里的 `Em` 只有两个字母 ⇒ 回 nil
    ///   ⇒ 保持今天的行为；⛔ 别让两字母串进按子串判的商户维）、中文 ≥2 个字。
    /// ⚠️ 剪完的串**照旧重走整条闸链**（⓪②②b②c③⑤④）—— 这里只负责剪。
    static func prunedFirstPersonPair(_ candidate: String) -> String? {
        let lower = candidate.lowercased()
        var out: String?
        for tail in [" and i", " and me", " & i"] where lower.hasSuffix(tail) {
            out = String(candidate.dropLast(tail.count)); break
        }
        if out == nil {
            for head in ["me and ", "i and "] where lower.hasPrefix(head) {
                out = String(candidate.dropFirst(head.count)); break
            }
        }
        if out == nil {
            for head in ["我和", "我跟", "我与"] where candidate.hasPrefix(head) {
                out = String(candidate.dropFirst(head.count)); break
            }
        }
        if out == nil {
            for tail in ["和我", "跟我", "与我"] where candidate.hasSuffix(tail) {
                out = String(candidate.dropLast(tail.count)); break
            }
        }
        guard var name = out?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty
        else { return nil }
        while name.hasSuffix("的"), name.dropLast().count >= 2 { name = String(name.dropLast()) }
        let latinLetters = name.filter { $0.isLetter && $0.isASCII }.count
        let cjk = name.filter { $0.unicodeScalars.first.map { s in s.value >= 0x4E00 && s.value <= 0x9FFF } ?? false }.count
        guard latinLetters >= 3 || cjk >= 2 else { return nil }
        return name
    }

    /// **前缀吸附**：模型把用户写的店名截短了 ⇒ 换回原话里那个整词（否则回 nil）。
    ///
    /// ⚠️⚠️ 这是一次**扩大匹配面**的改动。改之前把方向分析和四条护栏读完。
    ///
    /// **病例**（本机实跑，`scratchpad/ai-audit-2026-09-05/traces/hop2/edit.en.jsonl`）：
    ///  · `ed-en-tax-nohyphen`「mark all my **Waterstons** entries as tax relevant」→ 模型回 `Waterston`；
    ///  · `ed-en-del-nospace`「delete all my **ubereats** entries this month」→ 模型回 `Uber`。
    ///  两条都被闸 ⑤ 按整词边界掉格（实测 `merchant=<nil>` + `unsupported=needsNarrowerScope`），
    ///  而用户原话里明明白白写着那个词 —— **这一格上有比模型更可信的信源，代码却没去取**。
    ///
    /// **方向分析（这条改动唯一值得怕的地方，⛔ 别跳过）**：
    ///  · 吸出来的词比模型给的**更长**，而 `LedgerRowMatcher` 的商户维对普通/报销/储值行按
    ///    **子串**认（AW3 ⑱ 起批量写入对拉丁店名按整词 —— 只会更窄）⇒ 相对**模型那个串**，圈中的行只会更少
    ///    （「名字里含 ubereats」⊆「名字里含 uber」）。
    ///  · ⚠️⚠️ **但要紧的基准不是模型那个串，是用户点名的那家店** —— 对**多词店名**，
    ///    吸附只能吸到其中一个 token，那比用户点的店**更宽**。实测两条（`after_probe`）：
    ///    `Pizza Express` + 模型 `expres` → `Express`（圈进所有叫 Express 的行）、
    ///    `Everyman Cinema` + 模型 `cine` → `Cinema`（圈进账本里每一家影院）。
    ///    ⇒ 护栏 ⑤ 就是为它写的；15,645 条实跑里模型**一次都没吐过**这种词中间切断的候选
    ///    （它只切在词首语素或整名减一字母上），⇒ 接受为潜伏风险 + 一条反向哨兵钉着。
    ///  · ⚠️ 借贷行（`loanOut`/`loanRepay`）那一支按**词边界**认，不是子串 ⇒ 吸附后的集合
    ///    并不是原候选集合的子集（`ubereats` 那行原本 `Uber` 命不中）。但吸出来的是
    ///    **用户自己打的那个名字**，⇒ 圈的正是他点名的那个人/那家店。
    ///  · ⇒ 剩下的风险不是「圈得更宽」，是「**吸到了另一个词**」。四条护栏对的就是它：
    ///    ① **只在闸 ⑤ 会拒的那一格上动手**（候选真的出现在原话里、又不是一个整词）：
    ///       本来就是整词的（`Uber` in「delete all my Uber entries」）一个字不改；
    ///       压根没出现的（模型回 `Uber Eats`、原话 `ubereats`）交给闸 ① 照旧判。
    ///    ② **只认纯 ASCII 字母的候选**：带空格 / 撇号 / 数字的（`Uber Eats`、`Nando's`、
    ///       `Next 45`）切不出一个能对齐的词首。
    ///    ③ **≤ 3 个字母不吸附**：两条病例的候选各是 **4**（`Uber`）/ **9**（`Waterston`）个
    ///       字母，4 是实测到的下限。三个字母在英文里能当几十个词的词首，而吸错的落点是
    ///       改错一批账。⛔ 这个 4 与 `AssistantRouterRules.latinShortWordMax` **不是同一件事**
    ///       （那一条说的是「短词要两侧边界」），别合并、别互相引用。
    ///    ④ **以它开头的整词必须唯一**（`LedgerSentenceRules.uniqueWordStartingWith`）：
    ///       「delete my Waterstons and Waterstone entries」两个都对得上 ⇒ 回 nil ⇒ 照旧落
    ///       `needsNarrowerScope`（红线：误拒可以接受，静默改错一批账不可以）。
    ///
    /// ⚠️ **中英对称**（⛔ 别读成「只补了英文」—— 这是**一条**语言中立的规则，两边都吃）：
    ///  · 纯中日韩候选在 `occursAsWord` 那里**根本走不到拒绝分支**（非拉丁候选「出现即算」）——
    ///    本机实测「星巴」在「把所有星巴克的账都改成餐饮」里 `occursAsWord=true`、
    ///    `sanitizedMerchant` 照旧回 `星巴` ⇒ 这条规则对它们**结构上无事可做**；
    ///  · 中文半边的病灶是**中文句子里的拉丁店名被截短**，那一半是真会犯：本机实测
    ///    「把上个月所有 Tescos 的账都改成日用」+ 模型回 `Tesco` ⇒ 修前 `merchant=<nil>`
    ///    ⇒ 一次 `needsNarrowerScope` 误拒；这条规则把它吸回 `Tescos`。
    ///  · ⛔ **不给纯中文加一条「猜词尾」**：汉字之间没有词边界，吸到哪儿全靠猜，而
    ///    en 102 + zh 105 条实跑里这样的句子**一条都没有**（红线：别加没救到任何句子的东西）。
    ///
    /// ⚠️ **实测射程**：那 207 条实跑里有 **186** 条模型给了商户格，这条规则只改动其中
    ///    **2** 条（就是上面两条病例），其余 **184** 条逐字不动。
    static func snappedMerchant(_ candidate: String, in utterance: String) -> String? {
        // ③ 短前缀不吸附；② 只认纯 ASCII 字母的候选（有词首可言的只有它们）。
        guard candidate.count >= 4,
              candidate.allSatisfy({ $0.isLetter && $0.isASCII }) else { return nil }
        // ① 只接闸 ⑤ 会拒的那一格：出现在原话里、但不是一个整词。
        guard utterance.lowercased().contains(candidate.lowercased()),
              !LedgerSentenceRules.occursAsWord(candidate, in: utterance, boundary: .latinLetters)
        else { return nil }
        // ④ 唯一性交给全仓唯一那份词边界（⛔ 别在这里另抄一份切词）。
        guard let word = LedgerSentenceRules.uniqueWordStartingWith(candidate, in: utterance)
        else { return nil }
        // ⑤ ⛔⛔ **多词店名不许被吸成其中一个 token**（碑在上面的方向分析里）。
        //   判据：吸到的那个整词在原话里**紧邻**着另一个首字母大写的 ASCII 词（前或后，
        //   跨一个空格）⇒ 它多半是一个多词专名的一半，一律回 nil ⇒ 照旧落误拒。
        //   实测：`cine`→`Cinema`（前面是 `Everyman`）挡住 · `expres`→`Express`
        //   （前面是 `Pizza`）挡住 · `pizz`→`Pizza`（后面是 `Express`）挡住；
        //   而两条病例照旧（`Uber`→`ubereats` 前面是 `my`、`Waterston`→`Waterstons`
        //   前面是 `my`、`Tesco`→`Tescos` 前面是「所有 」）。
        guard !adjoinsProperNounWord(word, in: utterance) else { return nil }
        return word
    }

    /// `word` 在原话里是不是紧挨着另一个**首字母大写的 ASCII 词**（前或后，中间恰好空白）。
    /// ⚠️ 只给 `snappedMerchant` 的护栏 ⑤ 用；⛔ 别拿它当通用的「专名检测」。
    static func adjoinsProperNounWord(_ word: String, in utterance: String) -> Bool {
        let boundary = LedgerWordBoundary.latinLetters
        var tokens: [String] = []
        var current = ""
        for ch in utterance {
            if boundary.breaks(ch) { current.append(ch) }
            else if !current.isEmpty { tokens.append(current); current = "" }
        }
        if !current.isEmpty { tokens.append(current) }
        func isProperNoun(_ t: String) -> Bool {
            guard let first = t.first, t.count >= 2 else { return false }
            return first.isUppercase && t.dropFirst().contains(where: { $0.isLowercase })
        }
        for (i, t) in tokens.enumerated() where t.lowercased() == word.lowercased() {
            if i > 0, isProperNoun(tokens[i - 1]) { return true }
            if i + 1 < tokens.count, isProperNoun(tokens[i + 1]) { return true }
        }
        return false
    }

    /// 候选里夹着一个「这是句控制词」的标记吗 —— **动作 / 全量 / 时段**三张表的并集。
    ///
    /// ⛔ **`targetMarkers` 刻意不收**（这一条是本机推演出来的，别「顺手补全」）：
    ///    那张表里有 `to` / `as` 这种两字母词，而归一化把空格删光了 ——
    ///    `Asda` 里就夹着 `as`，`Autogrill` 里就夹着 `to`。收进来等于把英国最常见的
    ///    几家超市从商户格里整个划掉，而被划掉的后果是 `needsNarrowerScope` 拒绝
    ///    （用户看到「说清楚要改哪些账」，而他明明说了 Asda）。
    ///    真需要挡的形态（模型把「Tesco改成日用」整条灌进来）由 `actionMarkers` 兜住
    ///    ——「改成 / 换成 / 归到」在那张表里各有一份。
    /// ⛔ 聚合标记（`LedgerQueryRules.aggregateMarkers`）同样不收：那是问句的词
    ///    （「多少」「几笔」），改账的句子里不该有，收进来只会误伤真店名。
    ///
    /// ⚠️ 已知残余代价（**接受**，方向安全）：时段表里有 `ever`，于是
    ///    `Everyman Cinema` 这类店名会被判成控制词而丢掉 —— 落点是一次明确拒绝，
    ///    ⛔ 不是一次改错账。R-D 的 `containsQuestionMarker` 有同族的代价。
    static func containsControlMarker(_ normalizedCandidate: String) -> Bool {
        var tokens: [String] = everythingMarkers
        for entry in actionMarkers { tokens.append(contentsOf: entry.markers) }
        for entry in LedgerQueryRules.periodMarkers { tokens.append(contentsOf: entry.markers) }
        for token in tokens {
            // 「A.*B」那几条按前半段判（后半段是分类名，不该拿它误伤商户）。
            let needle = AssistantRouterRules.normalize(token)
            let head = needle.range(of: ".*").map { String(needle[needle.startIndex..<$0.lowerBound]) } ?? needle
            if !head.isEmpty, normalizedCandidate.contains(head) { return true }
        }
        return false
    }

    /// 归一化之后，`needle` 的**任意一次**出现前面是不是紧跟着表里的某个标记。
    /// （与 `LedgerQueryRules.precededByPlaceMarker` 同一个形状，只是表可换。）
    static func precededByMarker(_ text: String, _ needle: String, markers: [String]) -> Bool {
        guard !needle.isEmpty else { return false }
        var cursor = text.startIndex
        while let found = text.range(of: needle, range: cursor..<text.endIndex) {
            let head = text[text.startIndex..<found.lowerBound]
            if markers.contains(where: { marker in
                let m = AssistantRouterRules.normalize(marker)
                guard head.hasSuffix(m) else { return false }
                // ⭐ AW3-F01：「记成餐饮了」是旧值叙述，紧挨着的那个名字是**旧**值（碑在 `recordAsMarker`）。
                return m != recordAsMarker || !recordAsIsNarrative(text, from: found.lowerBound)
            }) {
                return true
            }
            cursor = text.index(after: found.lowerBound)
            if cursor >= text.endIndex { break }
        }
        return false
    }

    /// **商户那一格的第 ④ 条闸**：这个候选站在一个「店名位」上吗。
    ///
    /// 三条判据，或的关系（⛔ 别合成一条 —— 它们回答的是三个不同的句法位置）：
    ///  · **前面**紧跟范围词 / 地点介词（`scopeMarkers`，原来的那一条）；
    ///  · **后面**紧跟账本单位词 / 指代量词（`trailingScopeMarkers` ∪ `ledgerNouns`）——
    ///    「老王**的都**结清了」「Waterstones **那笔**只报回来 30」「Tesco **entries** …」；
    ///  · **句首主语位** + 后面紧跟一个报销差额谓语（`leadingPredicateMarkers`）——
    ///    「**Waterstones** only reimbursed 30 of the 60」「**星巴克**只报回来 30」。
    ///
    /// ⭐ 句首（`head` 为空）时**额外**放宽一档：紧跟的那一段以 `scopeMarkers` 里的词开头
    /// 也算（「Tesco **这个月**的账都改成日用」）—— ⛔ 这一档只在句首成立，
    /// 因为 `scopeMarkers` 里有 `at` / `from` / `the` / `my` 这些两三字母词，
    /// 放到句中就会把「delete everything **from** last month」里的 `everything`
    /// 认成店名（本机推演的反例，落点是把一次明确的 `needsNarrowerScope` 变成
    /// 「删掉商户名里带 everything 的那几笔」）。
    /// **回执指示词**：句子里说了「刚才 / 刚刚 / just」时，商户那一格**刻意仍然落空** ——
    /// 这是波 4 的在案裁定（碑在 `EntryRef.justLogged` 与 `WaveFourCoverageTests
    /// .adverbBeforeMerchantDegradesToTheReceipt`）：`EntryRef` 结构上**没有复合指法**
    /// （先按回执再按筛选维），只能二选一；而「刚才」是这句话里最强的定位词 ——
    /// 退成 `.justLogged` 删的是**用户刚记的那一笔**，走商户维反而会把「刚才」丢掉、
    /// 落成「本期所有星巴克」（命中 >1 就是一次多余的误拒）。
    /// ⚠️ 2026-09-06 实撞：给闸 ④ 加「后缀位」之后「把刚才星巴克那笔删掉」的商户被留住了，
    /// 那条波 4 的读者当场红 —— **判据是对的、射程错了**，这里把射程收回去。
    /// ⛔ 只挡新加的**后缀位**那一支：前缀位（「把所有星巴克…」）一个字没动。
    /// ⚠️ 收的是**回执指示词**本身（归一化形态，判在归一化串上）。中英同批；
    /// 四语由 `eReceiptDeicticWords` 合入，按同一个 normalize 口径判断。
    static let receiptDeicticWords: [String] = AssistantLexiconL10n.merge(base: [
        "刚才", "刚刚", "刚记", "刚加", "justlogged", "ijust", "justnow", "justadded",
    ], AssistantLexiconL10n.eReceiptDeicticWords).map(AssistantRouterRules.normalize)

    static func mentionsReceiptDeictic(_ normalizedText: String) -> Bool {
        receiptDeicticWords.contains { normalizedText.contains($0) }
    }

    /// **句首主语位的谓语表**：候选就站在句首、而它**后面紧跟着一个报销差额谓语**时，
    /// 候选站的就是店名位（2026-09-06 AI 接口审计 · 商户闸 ④ 的第三支）。
    ///
    /// ⚠️ 病例（本机实跑，`traces/hop2/edit.en.jsonl` · `ed-en-single-shortfall-2`）：
    /// 「Waterstones only reimbursed 30 of the 60」—— 模型**原样吐回了** `merchant=Waterstones`，
    /// 而闸 ④ 此前两支一支都不认：前面什么都没有（`head` 为空串 ⇒ `head.hasSuffix` 恒 false
    /// ⇒ 前缀位落空）、后面是 `only reimbursed`（既不在 `trailingScopeMarkers` 也不在
    /// `ledgerNouns`，句首那一档要的 `scopeMarkers` 也接不住）⇒ 商户整格被丢 ⇒ 单笔层
    /// 一维筛选都没有，只能按「还没报完的垫付」去指，指中 >1 笔就是一次多余的误拒。
    ///
    /// ⛔⛔ **这一支只收「报销差额」那一族，⛔ 绝不许放宽成「句首第一个词都算商户」**：
    ///   判据是**紧邻**（`tail.hasPrefix`）而不是「句子里有这个词」—— 后者在一句改账里恒真，
    ///   等于把第一个词无条件当店名。⚠️ 本机实测的两条反例：
    ///   · 「delete everything from last month」候选 `delete` —— 闸 ④ **今天就已经放行**了它
    ///     （句首 + `everything` 恰好以 `scopeMarkers` 里的 `every` 开头）；真正挡住它的是
    ///     闸 ② `containsControlMarker`（`delete` 逐字躺在 `actionMarkers` 里）。
    ///     这一支一个字没碰那条路 —— 实测修前修后同为 nil。
    ///   · 「they only paid back 30 of that claim」候选 `they` —— 谓语**真的**紧跟在后面，
    ///     全靠 `leadingSubjectPronouns` 挡住（那一句在 `WaveFourCoverageTests` 里有读者）。
    /// ⛔ **`paid me back` / 「还我了」/「把欠我的还了」刻意不收**（推演过，当场撤回）：
    ///   门 A 的活名单扫描（`RepaymentRefRules` · `WaveFourCoverageTests
    ///   .doorAResolvesFromTheLiveRosterAlone`）正是**靠商户格在这里落空**才成为主力那一条；
    ///   收了它，「Anna paid me back」的人名会被从门 A 手里抢到批量商户维上，
    ///   而那两句的语料期望里**根本没有 merchant 这一格**（`ed-en-settle-anna` /
    ///   `ed-en-settle-tom-300`，note 逐字写着 the bulk layer loses the sentence-initial name）。
    /// ⚠️ 中英同批（⛔ 别只补一半）：这七条在 `AssistantRouterRules.verbMarkers[.edit]` 里
    ///   本来就是同一族的两半。英文那半由 `ed-en-single-shortfall-2` 实测坐实；中文那半是
    ///   结构对称件 —— 中文句里商户后面通常还挂着「那笔 / 的账」（「Waterstones 那笔只报回来 30」
    ///   走的是后缀位那一支，`AiAuditEditTests` 有读者），但**裸主语形态**（「星巴克只报回来 30」）
    ///   此前同样丢格，本机实测修后留住。
    /// 四语谓语由 `eLeadingPredicateMarkers` 合入；已有动作/回执/代词护栏照旧先行。
    static let leadingPredicateMarkers: [String] = AssistantLexiconL10n.merge(base: [
        "only reimbursed", "only paid back", "only got back",
        "只报回来", "只报了", "只报销回来", "才报回来",
    ], AssistantLexiconL10n.eLeadingPredicateMarkers)

    /// **主语代词**：能站在句首谓语位前面、而它永远不是一个店名 / 人名的那一族。
    ///
    /// ⛔ **只给上面那一支用**（⛔ 别提到 `sanitizedMerchant` 的通用链上去）：
    ///   另外两支各有各的碑，这里不顺手放宽射程。
    /// ⚠️ 按**整串相等**判，⛔ 不是 `contains` —— `we` ⊂ `Wetherspoons`、`it` ⊂ `Itsu`、
    ///   `us` ⊂ `Asus`、`he` ⊂ `Waitrose`… 子串判法会把一整族真店名从商户格里划掉
    ///   （同闸 ⑤ 那块词边界碑）。本机实测：`Itsu` / `Wetherspoons` 两句修后照常留住商户。
    /// ⚠️ 这是一个**闭合词类**，逐条列全比逐条实测更安全（红线：拿不准时选拒绝）——
    ///   语料里实际打中的只有 `they` 一条，其余是同类项。
    /// ⭐⭐ **这一支只在句子里一个批量动作词都没有的时候开口**（2026-09-06 对抗验伪打出来的）。
    ///
    /// 病例：「**公司**只报了 30，剩下的账都删掉」/「**星巴克**只报回来 30，剩下的账都删掉」——
    /// `X only reimbursed / X 只报了` 里句首那个 X 是**把钱报回来的那一方**（公司 / HR / 保险 /
    /// 老板 / 某个人），⛔ 不是钱花出去的那家店。不加这道闸，实测
    /// `merchant=公司` ⇒ `hasScope` 为真 ⇒ `needsNarrowerScope` 那道范围咽喉被顶开 ⇒
    /// **一次明确的拒绝变成一张真的批量删除卡**，而商户维在 `LedgerQueryEngine` 里按**子串**判
    /// ⇒「公司」会连坐「公司食堂 / 公司团建 / ××公司」。红线④ 唯一不可接受的那个方向。
    /// ⇒ `actionPrior != nil`（这句话在说删/结清/改档…）时这一支闭嘴，照旧落误拒。
    /// 实测：`Waterstones only reimbursed 30 of the 60` 与 `Waterstones only paid back 30`
    /// 的 `actionPrior` 都是 nil ⇒ 照修；上面两条反例 `actionPrior` 是 `.delete` ⇒ 挡住。
    ///
    /// ⚠️ **候选自己以指代量词收尾时也不算店名**（位置纪律同 `trailingScopeMarkers`：
    ///   指代做后缀合法、做候选自身永远不是店名）。⛔⛔ 别写成
    ///   `trailingScopeMarkers.contains { needle.hasSuffix(...) }` —— 那张表里有 `ones`，
    ///   而 `Waterstones`.hasSuffix(`ones`) 为真 ⇒ 要救的那句当场又被丢掉（验伪的第一版护栏
    ///   就是这么栽的）。所以这里另立一张**只收汉字**的表。
    static let deicticTails: [String] = [
        "那笔", "这笔", "那一笔", "这一笔", "那几笔", "这几笔", "那条", "这条", "的账", "的都",
    ]

    static let leadingSubjectPronouns: [String] = AssistantLexiconL10n.merge(base: [
        "they", "he", "she", "it", "we", "i", "you", "me", "us", "them",
        "someone", "somebody", "everyone", "everybody", "nobody",
        "他", "她", "它", "他们", "她们", "它们", "我", "我们", "咱们", "对方", "人家", "别人",
    ], AssistantLexiconL10n.eLeadingSubjectPronouns)

    static func merchantScopeSatisfied(_ text: String, _ needle: String) -> Bool {
        guard !needle.isEmpty else { return false }
        if precededByMarker(text, needle, markers: scopeMarkers) { return true }
        // 碑在 `receiptDeicticWords`：说了「刚才」就把商户让给回执那一笔。
        guard !mentionsReceiptDeictic(text) else { return false }
        var cursor = text.startIndex
        while let found = text.range(of: needle, range: cursor..<text.endIndex) {
            let tail = text[found.upperBound...]
            func startsWith(_ table: [String]) -> Bool {
                table.contains { tail.hasPrefix(AssistantRouterRules.normalize($0)) }
            }
            if startsWith(trailingScopeMarkers) || startsWith(ledgerNouns) { return true }
            if found.lowerBound == text.startIndex, startsWith(scopeMarkers) { return true }
            // ⭐ 第三支：句首主语位 + 紧跟报销差额谓语（碑在 `leadingPredicateMarkers`）。
            //   ⚠️ 位置就在这里 —— 在 `mentionsReceiptDeictic` 那道 guard **后面**：
            //   「Waterstones only reimbursed 30, the one I just logged」照旧把商户让给
            //   回执那一笔（实测：修后仍是 nil），⛔ 别把这一支挪到 guard 前面去。
            if found.lowerBound == text.startIndex,
               actionPrior(text) == nil,
               !deicticTails.contains(where: { needle.hasSuffix(AssistantRouterRules.normalize($0)) }),
               !leadingSubjectPronouns.contains(where: { AssistantRouterRules.normalize($0) == needle }),
               startsWith(leadingPredicateMarkers) { return true }
            cursor = text.index(after: found.lowerBound)
            if cursor >= text.endIndex { break }
        }
        return false
    }

    // MARK: 4.6 合成（⭐ 全 App 唯一一处「一句话 → 批量操作参数」的裁定）

    /// 判定顺序（⛔ 别在调用点重排）：
    ///   1. **代码先验优先**（对用户自己打的字做严格匹配，精度最高）；
    ///   2. 先验落空才看模型那一格；
    ///   3. 目标分类那一格**多一道开关**：句子里没有「改成」这类标记时，
    ///      模型给的值一律丢掉（见 `mentionsTargetMarker` 的碑）。
    ///   4. 时段默认档 `thisPeriod`；⛔ **没有「全部时间」默认档** ——
    ///      一次没说时段的批量操作落在本期，是这两条里危害最小的那一个。
    ///      ⚠️ 2026-09-22 起句里一个时段词都没有时**直接**落这一档（模型那一格不看，
    ///      碑在下面 `modelPeriod` 那一段与 `LedgerQueryRules.mentionsPeriodWord`）。
    static func resolve(utterance: String,
                        raw: [String: String],
                        categories: [String] = [],
                        accounts: [String] = [],
                        merchants: [String] = []) -> LedgerEditRequest {
        var request = resolvedSlots(utterance: utterance, raw: raw, categories: categories,
                                    accounts: accounts, merchants: merchants)
        // 模型负责抽槽，不能替用户发出动作。尤其不能把分类请求猜成不可撤销删除。
        // 所有动作共用同一门；词表读不出的合法改写先问一句，不用模型猜一个动作放行。
        // ⭐ U-3（E-b，主会话 2026-10-31）：用户自己点了落点（目标标记 + 分类名 / 活名单里的卡）也算动作证据 ——
        //   动作只可能是可撤销的改分类 / 改账户，`resolvedSlots` 据此强制，⛔ 不看模型那一格（碑在 `hasTargetOnlyEvidence`）。
        request.hasUnstatedAction = actionPrior(utterance) == nil
            && !hasTargetOnlyEvidence(utterance, categories: categories, accounts: accounts)
        // ⭐ B095 ②：批量删除点了一段词表表达不了的时段 ⇒ 记一格，`unsupported` 读成一次点名的拒绝。
        //   判据整条是查这边那一份（`LedgerQueryRules.mentionsUnsupportedPeriod`），⛔ 别在这里另抄。
        // ⭐ B097 ②（2026-10-19）：删除以外的批量动作同一条判据（碑在 `LedgerEditRefusal.unsupportedPeriod`）——
        //   两格分开记，删除那一格（B095 ②）的语义与话术逐字不变。
        let unreadablePeriod = LedgerQueryRules.mentionsUnsupportedPeriod(utterance)
        request.hasUnreadablePeriod = request.action == .delete && unreadablePeriod
        request.hasUnsupportedPeriod = request.action != .delete && unreadablePeriod
        let clauses = LedgerSentenceRules.clauses(in: utterance)
        guard request.action == .delete, clauses.count > 1 else { return request }
        let actionClauses = clauses.filter { actionPrior($0) == .delete }
        guard actionClauses.count == 1 else {
            request.hasCrossClauseScope = true
            return request
        }
        // 空 raw：全句抽出的模型槽不能流进动作子句，掩盖另一句借来的条件。
        let local = resolvedSlots(utterance: actionClauses[0], raw: [:], categories: categories,
                                  accounts: accounts, merchants: merchants)
        request.hasCrossClauseScope = DeleteScope(request) != DeleteScope(local)
        return request
    }

    private struct DeleteScope: Equatable {
        let period: LedgerQueryPeriod
        let merchant: String?
        let category: String?
        let kind: LedgerQueryKind?
        let account: String?
        let accountIsEmpty: Bool
        let everything: Bool
        let above: LedgerAmountBound?
        let below: LedgerAmountBound?
        let amountAdjectiveScope: Bool

        init(_ request: LedgerEditRequest) {
            period = request.period
            merchant = request.merchant
            category = request.category
            kind = request.kind
            account = request.account
            accountIsEmpty = request.accountIsEmpty
            everything = request.isExplicitlyEverything
            above = request.amountAbove
            below = request.amountBelow
            amountAdjectiveScope = request.amountAdjectiveScope
        }
    }

    private static func resolvedSlots(utterance: String,
                        raw: [String: String],
                        categories: [String] = [],
                        /// 库里真实存在的储值账户名（`accountNames()`）。空 = 那一格根本没进 schema。
                        accounts: [String] = [],
                        /// 账本里出现过的商户名（`LedgerQueryExtractor.merchantCandidates`），
                        /// 给 `LedgerQueryRules.knownMerchantPrior` 用（2026-09-22）。空 = 那条先验恒 nil。
                        merchants: [String] = []) -> LedgerEditRequest {
        // ⚠️ U-3（E-b）：没有动作词、只有用户点的落点时，动作**强制**为改分类（下面 B3-04 那道分岔再分出改账户）——
        //   ⛔ 不看模型给的 action（模型独自给出的动作不许授权任何东西，ROOT-A2-01）。两样都没有时照旧取模型那一格，
        //   但那份请求带着 `hasUnstatedAction`，`unsupported` 与落库侧都会拒。
        let priorAction = actionPrior(utterance)
            ?? (hasTargetOnlyEvidence(utterance, categories: categories, accounts: accounts) ? .recategorize : nil)
            ?? raw["action"].flatMap(LedgerEditAction.init(rawValue:))
            ?? .recategorize
        // ⭐⭐ **B3-04 的分岔：「归到 X」是改分类还是改账户**（2026-09-02 波 3）。
        //   门面句「把那批没卡名的归到健身卡」里的「归到」逐字躺在 `.recategorize`
        //   的标记表里 ⇒ 补这一条之前它确定性落成一次批量**改分类**，而「健身卡」
        //   根本不是分类 ⇒ `targetCategory` 恒空 ⇒ 一次 `missingTargetCategory` 误拒。
        //   判据是 **X 在哪张表里**（⛔ 不是「句子里有没有卡这个字」）：
        //   分类先验答得出 ⇒ 照旧改分类；答不出而活名单里有这张卡 ⇒ 改账户。
        //   ⚠️ 只在 `.recategorize` 这一档上改判：别的档都是用户自己说出口的动作
        //   （删 / 结清 / 改档 / 改名），⛔ 不许被一个名词把动作换掉。
        let listedAccountTarget = accountTargetPrior(utterance, accounts: accounts)
        let categoryTargetHit = targetCategoryPrior(utterance, categories: categories)
        let action: LedgerEditAction = (priorAction == .recategorize
                                        && categoryTargetHit == nil
                                        && listedAccountTarget != nil)
            ? .setAccount : priorAction
        let everything = mentionsEverything(utterance)
        // ⭐ 时段的三级判定，顺序即判据：
        //   1. 代码先验（用户自己打的字，精度最高）；
        //   2. **说了「所有账 / all my entries」→ 全部时间，⛔ 这一档不看模型那一格**。
        //      两条理由：① 「所有账」本身就是一句时段声明，模型给的值只可能是 anyOf
        //      的位置偏置（P8 实测：`delete all my entries` 被模型填成 `thisPeriod`，
        //      于是一句「删掉全部」变成「删掉本期」）；② 它同时消掉一处**中英不对称** ——
        //      中文的「所有账」在 `periodMarkers` 里就是 `.allTime`，英文那半不在表里
        //      （中英两张表不对称的形状 R-C/R-D 各被咬过一次）。
        //      ⛔ 修法刻意不动 R-D 的时段表：那张表服务查动词，往里加会波及 P7 全部句子。
        //   3. 模型那一格 → 默认 `thisPeriod`（一次没说时段的批量要落在最小的那一段）。
        //   ⭐ R-M4 补第 2.5 级：**`.settle` / `.setAccount` 没说时段 ⇒ 全部时间**
        //      （代码侧，⛔ 不让模型选）。理由与查动词的规则 G 同向：
        //      · 「跟老王的账结清了」说的是**整段关系**，一笔三个月前借出的钱
        //        不因为今天才结清就不算 —— 默认本期会静默漏掉旧账；
        //      · 「把健身卡改名成健身年卡」是**身份操作**：只改本期会把一张卡
        //        劈成两个名字（先例：分类改名 `recategorizeMerchantHistory` 就是全表）。
        //      `.setKind` / `.recategorize` 照旧默认本期（标记/归类常常就是最近那批）。
        //   ⭐⭐ R-Q 补第 3 级的一个例外：**`.delete` 档的时段⛔ 不看模型那一格。**
        //      病例是评测台 P8 的四语语料当场打出来的：「reclasse toutes les dépenses
        //      chez Tesco en Groceries」（一句没有任何时间词的话）被模型凭空填成
        //      `lastPeriod` —— 那是 anyOf「没有『不填』的偏置」在这一格上的第 N 次显形。
        //      ⚠️ 在改分类档上代价有界（可撤销、卡上印着范围）；在**删除**档上
        //      代价是**不可撤销地删错一整段时间的账**（「这一步不可撤销」的碑
        //      就写在本文件商户闸门那一段上）。
        //      ⇒ 与 R-D 的「差额问句的时段只信代码先验」同一条判据、同一个理由：
        //         模型分不清「他说了哪一段」和「我猜一段」，而这一格猜错是灾难。
        //      ⚠️ 实测零行为改动：既有语料里**没有一条删除句是靠模型定时段的**
        //         （`en-delete` 的 `last month`、`d-uber` 的「这个月」都走先验）。
        //      ⛔ 刻意**不**推广到 `.recategorize`：那一档可撤销，而整格不信模型会
        //         把「先验漏认的时段」静默压成本期 —— 那是另一种静默收窄。
        //   ⭐⭐ W3 补第 3 级的**第二个**例外：句子里有**诱饵时段**（「上上周」这种
        //      用户点了名、而词表表达不了的一段）时，模型那一格同样整格不看。
        //      理由与上面 `.delete` 那条同构、但更强：那一条说的是「模型分不清他说了哪一段
        //      和我猜一段」，这一条我们**已经知道**他说了一段、也**已经知道**那一段不在词表里
        //      —— 模型给的只可能是「离得最近的那一档」。P8 `e-period-decoy` 实测：
        //      「把上上周所有 Tesco 改成日用」被填成 `lastPeriod`（= 上个月的账）。
        //      ⇒ 落回默认档本期，而确认卡上印着时段，用户一眼看得出不是他说的那一段。
        //   ⭐⭐ 2026-09-22（AFM 3 适配批）改判 R-Q 那条「⛔ 刻意不推广到 `.recategorize`」：
        //      句里**一个时段词都没有**时，**所有**档都不看模型那一格（判据与病例整段在
        //      `LedgerQueryRules.mentionsPeriodWord` 上：评测台 P8 十句没有任何时间词的话
        //      —— 「所有 Costa 改成餐饮」`Change all my Asda entries to Groceries` 及 fr / es / pt / de
        //      同形 —— 在 AFM 3 上被填成 `lastPeriod`，落成一张错范围的 `.bulkProposal` 卡）。
        //      R-Q 当时担心的「先验漏认的时段被静默压成本期」在这条判据下**结构上不会发生**：
        //      漏认的前提是句里有一个时段词，而有时段词的句子这条判据不碰。
        //      `.delete` 那一支与诱饵那一支照旧（它们连有时段词的句子都不信模型，比这一条更严）。
        //      这一行之后模型的 `period` 格只剩「有词表认得的时段词、`periodPrior` 仍落空、
        //      不是诱饵、不是删除」这一条路 —— 今天结构上不可达（有词表词就有 `periodPrior`）；
        //      留着它只为让判据读起来是「没有时段词才不信」，⛔ 别把 `period` 从 schema 里拿掉
        //      （联合分布，改一格 = golden 全量重录）。
        //      ⚠️ AFM 2 golden 离线回放（把 golden 每一行的各格当模型原样喂回 `resolve`）：
        //      P8 79 行里只有 `e-de-recat` / `e-pt-recat` / `e-tax-off-es` 三行变了 —— 全是
        //      AFM 2 自己把无时段词的句子填成 `lastPeriod` 的 `[FAIL]` 行，改后落回语料期望的
        //      `thisPeriod`；`[PASS]` 行零变化。
        //   ⭐ 2026-09-22（U1）：下面三支时段判据查表前都先繁 → 简折叠（`LedgerQueryRules.periodLookupText`，
        //      病例与实测数在那儿）——「把上週所有 Tesco 改成日用」从此与「上周」同落 `lastWeek`、
        //      繁体诱饵「上上週」照旧整格不看模型。⛔ 这里不另折：三支共用一处，改这边就是改那边。
        let modelPeriod = (action == .delete
                           || LedgerQueryRules.mentionsPeriodDecoy(utterance)
                           || !LedgerQueryRules.mentionsPeriodWord(utterance))
            ? nil : raw["period"].flatMap(LedgerQueryPeriod.init(rawValue:))
        let period = LedgerQueryRules.periodPrior(utterance)
            ?? (everything ? .allTime
                : (action == .settle || action == .setAccount ? .allTime
                    : (modelPeriod ?? .thisPeriod)))

        // ⭐⭐ W3 补**对手方切段先验**（评测台 P8 `e-settle-iou` 连着两趟打出来的）：
        //   「跟老王的账结清了」里模型**整格漏抽**了商户，于是一句明明点了名的话
        //   落成一次 `needsNarrowerScope` 误拒 —— 而查动词那边 R-M4 早就为**同一种句子**
        //   补过同一条先验（`LedgerQueryRules.counterpartyPrior`）。⛔ 这里不许另写一份切法：
        //   「跟老王的账」在查和改里必须切出同一个人。
        //   ⚠️ 只在**结清档**与**借贷筛选档**下启用（那两档的 merchant 格装的才是「人」），
        //   且只在模型那一格落空时兜底。方向安全：切错 = 圈到一个不存在的对手方 = 命中 0 笔
        //   （确认卡上印着名字与笔数），⛔ 而不是把范围放大。
        // ⭐ 模型把一个**金额形容词**（big / 大额的）灌进了商户格 ⇒ 记一格，
        //   落点由 `unsupported` 升成 `.amountSelection` 那条点名的拒绝（碑在那一格上）。
        let amountAdjective = raw["merchant"].map { cand -> Bool in
            // ⚠️ 要和 `sanitizedMerchant` 走**同一个**进闸形态：那里顶上有一条
            //   「剩下 ≥2 个字才剥尾巴『的』」的循环（`大额的`→`大额`、`贵的`→`贵的`）。
            //   ⛔ 少这一步的话「把所有账里**大额的**都删了」这一句就漏（实测过）。
            var needle = AssistantRouterRules.normalize(cand)
            while needle.hasSuffix("的"), needle.dropLast().count >= 2 {
                needle = String(needle.dropLast())
            }
            return !needle.isEmpty && isMerchantStopword(needle)
        } ?? false
        // ⭐ **第一人称并列剪枝，只在结清那一档上重试**（2026-09-06 第二跳参数批）。
        //   模型把「Tom and I」/「我和小李在帝豪饭店」整段当成商户交回来，闸链**正确地**
        //   拒掉它（那本来就不是一个名字）—— 剪掉并列的自己之后那一半再走一遍整条闸链。
        //   ⛔⛔ 三条边界，缺一条这条改动就会变成「静默改错一批账」：
        //   ① **只剪模型自己交回来的那一格，⛔ 不许去扫原话**（对抗验伪打穿的就是那一版：
        //      中文锚点「我和」会跨成分命中 ——「老王欠**我和**小李的钱」里一半来自「欠我」、
        //      一半来自「和小李」⇒ 商户从**老王**变成**小李**，`LedgerQueryEngineTests` 有读者）；
        //   ② **只在 `.settle` 一档重试**：`我和小李这几笔都标成借出` 是 `.setKind`，
        //      用户用「这几笔」点了具体几行 —— 剪出一个 `小李` 会把它放宽成「所有小李的账」
        //      （实测：不加这道闸，`UNS` 从 `needsNarrowerScope` 变成空）；
        //   ③ **剪完重走整条闸链**：过不了就照旧 nil（`Tom and I` 剪出的 `Tom` 站在句首、
        //      后面没有任何范围词 ⇒ 闸 ④ 照旧拒 ⇒ 那一句仍然红，逐条记在报告的「仍开着」里）。
        let modelMerchant = sanitizedMerchant(raw["merchant"], in: utterance, categories: categories)
        let prunedMerchant: String? = {
            guard modelMerchant == nil, priorAction == .settle, let cand = raw["merchant"],
                  let pruned = prunedFirstPersonPair(cand) else { return nil }
            return sanitizedMerchant(pruned, in: utterance, categories: categories)
        }()
        // ⭐ 2026-09-22（AFM 3 适配批）：**已知商户先验**，排在模型那一格与第一人称剪枝之后、
        //   对手方切段之前。AFM 3 实测把「把这个月所有星巴克都标成垫付」「把这个月所有星巴克的账都
        //   不算垫付了」「remove everything I logged at Starbucks this month」的商户格整格留空
        //   （`scratchpad/afm3-2026-09-22/adapt/actual/P8.diff`：`e-mark-claim` / `e-unmark-scoped` /
        //   `en-delete-at`，`shop=· ⇒ REFUSED needsNarrowerScope`）—— 三次域内误拒，而用户明明点了名。
        //   成因两边都看过：prompt 里三句示例都带着商户、字段描述写着 "copied word for word …
        //   Omit unless the user named a shop"，而这一格是自由串（没有 anyOf 可挑）——
        //   这一代模型对「可空」的偏置换了方向。判据整条走 `LedgerQueryRules.knownMerchantPrior`
        //   （查 / 改同一份），命中的串**再走一遍本文件的 `sanitizedMerchant`**（含闸 ④ 范围位）——
        //   ⛔ 先验没有放松任何一道闸；只在模型那一格落空时兜底。方向：多一个商户维 = 范围**收窄**；
        //   命中不了 ⇒ 照旧落 `needsNarrowerScope`。
        //   AFM 2 golden 离线回放（模型那一格先于先验；已知商户 = 两份语料里期望商户的并集）：
        //   P8 79 行里商户格零变化；先验单独跑（raw 清空）命中 48 行，47 行等于 golden 那一格，
        //   唯一不同的 `e-split-off-de` 给的是语料期望的 `Nando's`，而 golden 记的是 AFM 2 的
        //   `[FAIL]` 值 `die Nando's` —— 模型那一格非空时先验不参与，该行照旧。
        let knownMerchant = LedgerQueryRules.knownMerchantPrior(utterance, merchants: merchants)
            .flatMap { sanitizedMerchant($0, in: utterance, categories: categories) }
        let merchant = modelMerchant ?? prunedMerchant ?? knownMerchant
            ?? ((action == .settle || LedgerQueryRules.kindPrior(utterance) == .loan)
                ? LedgerQueryRules.counterpartyPrior(utterance) : nil)

        // 目标分类：先验 → 模型（但要用户的措辞本身说了「要改分类」，见 `wantsModelTarget`）。
        // ⚠️ 先验那一半上面已经算过一次（`categoryTargetHit`，B3-04 的分岔要用它）——
        //    ⛔ 别在这里再调一次 `targetCategoryPrior`：同一个判据算两遍就是两个副本。
        // ⚠️⚠️ **这一格照旧无条件算**（⛔ 别改成「只有 `.recategorize` 才算」）：
        //    `unsupported` 的 `.delete` 那道自相矛盾闸读的就是它 ——
        //    「删掉这些并改成日用」必须被拒，而不是静默走成一次删除。
        //    B3-04 改判成 `.setAccount` 的那一支单独摘掉它（下面那一行），
        //    因为那一句的落点是账户不是分类。
        let rawTarget = categoryTargetHit
            ?? (wantsModelTarget(utterance)
                ? LedgerQueryRules.picked(raw["targetCategory"], from: categories) : nil)
        let target = (action == .setAccount && priorAction == .recategorize) ? nil : rawTarget

        // 筛选分类：先验（句子里提到、且不是目标的那个）→ 模型（同样不许等于目标）。
        let filter = filterCategoryPrior(utterance, categories: categories, excluding: target)
            ?? LedgerQueryRules.picked(raw["category"], from: categories)
                .flatMap { $0 == target ? nil : $0 }
                // ⭐ 模型给的筛选分类必须**在原话里出现过**：它是一个会把范围
                //    悄悄收窄的维度，而收窄之后「说改 3 笔」看起来完全正常 ——
                //    没有任何东西提示用户「另外 9 笔被一个他没说过的条件挡掉了」。
                // ⭐ 2026-09-06：这道「原话里出现过」的闸补上**词边界**那一半
                //   （`mentionsAnyCategory` 是裸 `contains`，而 `Rent` 夹在 `uber entries` 里 ——
                //    整段碑在 `mentionsCategoryAsWord` 上）。两条一起判，⛔ 不替换掉原来那条。
                .flatMap { LedgerQueryRules.mentionsAnyCategory(utterance, [$0])
                    && mentionsCategoryAsWord($0, in: utterance) ? $0 : nil }

        // ⭐ R-M0 三档的目标值与两个新筛选维度。
        //
        // ⚠️⚠️ **`kind` 这一格身兼两职，而分工必须由 `action` 说了算**：
        //   · `.setKind` 时它是**目标值**（「都标成垫付」→ 改成 reimbursable）；
        //   · 其余档时它是**筛选维度**（「把那些垫付都结清」→ 只动垫付行）。
        //   ⛔ 两个角色同时成立是灾难：一句「把垫付都标成普通」会变成
        //   「筛出垫付行、改成垫付」（什么都没发生）或「筛出全部、改成普通」（改爆）。
        //   判据落在这里，一处，⛔ 别在调用点再判一次。
        let kindHint = LedgerQueryRules.kindPrior(utterance)
        let targetKind = (action == .setKind) ? targetKindPrior(utterance) : nil
        let filterKind = (action == .setKind) ? nil : kindHint

        // ⭐ B3-04：活名单里点名的那张落地卡**压过**切段先验 —— 名单里的拼写才是
        //   余额的分桶键（切段切出来的是用户句子里的写法，可能差一个空格）。
        let renamed = listedAccountTarget ?? targetAccountPrior(utterance)
        let targetAccount = (action == .setAccount) ? renamed : nil
        // 「清空」只在 `.setAccount` 且**没切到新名字**时成立（两者互斥，见 `mentionsClearAccount`）。
        let clears = action == .setAccount && renamed == nil && mentionsClearAccount(utterance)

        // ⭐ B3-02 / B3-03 两个布尔目标值（形状逐字照 `targetKind`：只在自己那一档上算）。
        let targetSplit = (action == .setSplit) ? targetSplitPrior(utterance) : nil
        let targetTaxTag = (action == .setTaxTag) ? targetTaxPrior(utterance) : nil

        // ⭐ B3-04 筛选维「没卡名的」。⚠️ 它与下面那一维**互斥**：说了「那批没卡名的」
        //   就 ⛔ 不再取任何卡名 —— 两者同时成立时筛出来恒空，而「0 笔」这种错
        //   在卡上看不出是判据打架。
        let emptyAccount = mentionsEmptyAccount(utterance)

        // 账户筛选维：模型那一格（过「原话里真的出现过」的闸）→ ⭐ R-M4 补**代码先验**：
        // 直接拿词表在原话里扫（确定性；P8 实测「这几笔不属于健身卡」模型整格漏抽，
        // 落点是一次 needsNarrowerScope 误拒 —— 用户明明点名了卡）。
        // 两条路的判据是同一个 `mentionsAccount`，⛔ 先验没有放松任何闸。
        // ⚠️⚠️ **长名字优先**（2026-09-02 波 3 收账批补 —— 波 3 给记（`accountPrior`）、
        //   查（`LedgerQueryRules.resolve`）、落地卡（`accountTargetPrior`）三处都写了这条，
        //   唯独**筛选**这一维漏了）：`LedgerKindFootprint.accountNames` 按 `foldKey`
        //   升序返回 ⇒ 短名字是长名字的前缀时，短的必然先命中。
        //   病例：「把 Gym Annual 合并到 Gym」筛出来的是 **Gym 自己**，而落地卡也是 Gym
        //   ⇒ `bulkCandidates` 的幂等闸把这一批全滤掉，卡上写着「把 **0** 笔账归到「Gym」」，
        //   `Gym Annual` 上那批账一笔没动（本机实跑坐实）。
        //   ⚠️ 那两张卡的余额是两回事（同 `accountPrior` 那块碑）。
        // ⭐⭐ **落地卡⛔ 不许同时当筛选维**（2026-09-06 AI 接口审计 · 修复批）。
        //   病例三句，本机实跑坐实（`traces/proto/edit.zh.jsonl` + 本文件的会红读者）：
        //    · 「把这个月所有 Keep 的账都归到健身卡」—— 落地卡 `健身卡` 同时被这一维认走
        //      ⇒ 筛选条件变成「已经在健身卡里的那些」，而 `bulkCandidates` 的幂等闸
        //      （只有值真的会变的行才算命中）把这一批**整个滤空** ⇒ 卡上「改 0 笔」，
        //      而用户点了名的 `Keep` 那批账一笔没动；
        //    · 「把地铁卡合并到健身卡」/「merge the Oyster card into the Gym card」——
        //      合并这件事**天生两张卡**：源卡是筛选维、目标卡是落地卡。两张卡都过
        //      `mentionsAccount`，而长名字优先只保证「短名不抢长名」，⛔ 保证不了
        //      「源卡不被落地卡抢走」（两张同长时排序甚至不稳定）⇒ 一次合并落成
        //      「把已经在健身卡里的那些归到健身卡」= 0 笔。
        //   ⇒ 判据一行：**这一维不许取到 `targetAccount` 那一张**。
        //   ⚠️ 它与上面 merchant 那一条（`cardNames` 去重）是同一条纪律的两半：
        //     「改成什么」绝不同时是「改哪些」（碑逐字在 `hasScope` 上）。
        //   ⚠️ 失败方向：排掉之后这一维可能整个落空（「把健身卡改名成健身年卡」——
        //     那一句本来就该零筛选维走全表改名，`.setAccount` 的时段先验是 `.allTime`），
        //     落点是一次 `needsNarrowerScope` 明确拒绝或一次全表改名，
        //     ⛔ 而不是一次「说改 N 笔、其实 0 笔」的静默空操作。
        let landedCard = targetAccount.map(AssistantRouterRules.normalize)
        let filterAccounts = accounts.filter {
            AssistantRouterRules.normalize($0) != landedCard
        }
        let account = emptyAccount ? nil
            : (LedgerQueryRules.picked(raw["account"], from: filterAccounts)
                .flatMap { mentionsAccount($0, in: utterance) ? $0 : nil }
                ?? filterAccounts.sorted {
                    AssistantRouterRules.normalize($0).count
                        > AssistantRouterRules.normalize($1).count
                }.first { mentionsAccount($0, in: utterance) })

        // ⭐ R-M4：同一个串同时被灌进 merchant 与 account 两格时，账户维赢
        //   （它是对着词表验过的那一个）—— 否则「把健身卡改名成健身年卡」会带着
        //   `merchant=健身卡` 去筛行，商户里不含这仨字的卡内消费一笔都圈不进来，
        //   一次改名静默变成「改了 0 笔」。
        // ⭐⭐ 波 3 把这一条**扩到落地卡**（2026-09-02，评测台 P8 `e-empty-account-en`
        //   当场打出来的）：「move the entries without a card name **onto the Gym card**」
        //   里模型把 `Gym card` 灌进了 merchant，而这一句的筛选维是「没归卡」——
        //   留着它就是「筛出商户名里含 Gym card 的、且没归卡的那几笔」= 通常 0 笔，
        //   一次改户静默变成「改了 0 笔」。⚠️ 落地卡是**改成什么**、不是**改哪些**，
        //   它出现在句子里天经地义 ⇒ 它绝不该同时当筛选维。
        let cardNames = [account, targetAccount].compactMap { $0 }
            .map(AssistantRouterRules.normalize)
        let dedupedMerchant = merchant.flatMap {
            cardNames.contains(AssistantRouterRules.normalize($0)) ? nil : $0
        }

        // ⭐ W3 金额两维：**整条转调查动词那份解析器**，⛔ 别在这里另写一份
        //   （「超过 100 的」在查和改里必须圈出同一批账 —— 与 `periodPrior` 共用同一条理由）。
        let bounds = LedgerQueryRules.amountBounds(utterance)

        return LedgerEditRequest(action: action,
                                 period: period,
                                 merchant: dedupedMerchant,
                                 category: filter,
                                 targetCategory: target,
                                 kind: filterKind,
                                 account: account,
                                 targetKind: targetKind,
                                 targetAccount: targetAccount,
                                 clearsAccount: clears,
                                 accountIsEmpty: emptyAccount,
                                 targetSplit: targetSplit,
                                 targetTaxTag: targetTaxTag,
                                 isExplicitlyEverything: everything,
                                 amountAbove: bounds.above,
                                 amountBelow: bounds.below,
                                 amountAdjectiveScope: amountAdjective)
    }

    /// ⭐⭐ **账户那一格的闸门**：这个账户名真的出现在原话里吗（R-M0）。
    ///
    /// ⚠️ 理由与币种/档位那两道逐字相同（P7 实测）：`account` 是 anyOf，
    /// 而 anyOf **没有「不填」的偏置** —— 一句「这个月花了多少」会被填上词表第一项，
    /// 于是答案被静默收窄成「健身卡里花了多少」。
    /// ⛔ 这一格上**不许**退化成「模型说了就算」：它是一个会把范围悄悄收窄的维度，
    /// 而收窄之后「说改 3 笔」在卡上看起来完全正常。
    static func mentionsAccount(_ name: String, in utterance: String) -> Bool {
        let needle = AssistantRouterRules.normalize(name)
        guard !needle.isEmpty else { return false }
        return AssistantRouterRules.normalize(utterance).contains(needle)
    }
}

// MARK: - 5. schema / prompt / 解码

enum LedgerEditSchema {

    static let actionOptions: [String] = LedgerEditAction.allCases.map(\.rawValue)
    /// ⚠️ 与查动词**同一份子集**（`modelVocabulary`，⛔ 不是 `allCases`）：
    /// 七个新档只走代码先验（碑在那个属性上，含七趟实测）。两条路的候选表必须逐位相同 ——
    /// 一边给模型 16 档、一边给 9 档，等于让「上周」在查和改里落在两段时间上。
    static let periodOptions: [String] = LedgerQueryPeriod.modelVocabulary.map(\.rawValue)

    /// 五格。⚠️ **改一个字 = 评测台 golden 全量重录**（约束解码是联合分布）。
    ///
    /// ⚠️ 全格 Optional：漏抽在代码侧落成默认档或一次**明确拒绝**，
    /// ⛔ 不是一个逃生门枚举值（P2：有「不知道」这一档时模型按排列位置选）。
    static let fieldPlans: [DeltaFieldPlan] = [
        .init("action",
              "What to do with the entries that match. recategorize = move them to a different category. setKind = change what kind of money movement they are (a claim the user fronted, a loan, a card top-up, a savings deposit, or an ordinary purchase). settle = mark them as paid back or squared up. setAccount = change which stored-value card they belong to, or take them off a card. setSplit = mark them as shared or split with someone, or take that mark off. setTaxTag = mark them as needed for the tax return, or take that mark off. delete = remove them from the ledger for good.",
              .fixed(actionOptions)),
        .init("period",
              "Which stretch of time the entries are in. thisPeriod means the current budgeting month, which is what \"this month\" normally means. thisCalendarMonth means the 1st to the end of the calendar month. allTime means the whole ledger.",
              .fixed(periodOptions)),
        .init("merchant",
              "The shop or merchant name that picks out which entries to change, copied word for word from the user's sentence. Omit unless the user named a shop.",
              .free),
        .init("category",
              "The category the entries are in right now, used to pick them out. Omit unless the user said which category the entries are already in.",
              .runtime(.category)),
        .init("targetCategory",
              "The category the entries should end up in. Only for recategorize. Omit for delete, and omit unless the user said what to change them to.",
              .runtime(.category)),
        // ⭐ R-M0 一格。⚠️ **只有筛选那一半给模型**：`.setKind` 的目标档由
        //   `LedgerEditRules.targetKindPrior` 从原话里判（代码侧词表，与查动词共用一份），
        //   ⛔ 不给模型 —— 「改成哪一档」猜错等于把一批账从合计里整体挪走或挪回，
        //   而那种错在账单列表上只表现为一个小箭头出现或消失。
        .init("account",
              "The stored-value card whose entries are being changed, picked from the user's existing cards. Omit unless the user named a card.",
              .runtime(.account)),
    ]

    /// 把字段清单折成一份 `GenerationSchema`。
    ///
    /// - Parameter vocabulary: `.runtime` 那两格的真实取值。取不到（空账本没有分类）时
    ///   **那一格整个不进 schema** —— 空 anyOf 没有意义（同 `LedgerQuerySchema.schema`）。
    static func schema(vocabulary: [DeltaRuntimeVocabulary: [String]] = [:]) throws -> GenerationSchema? {
        let properties: [DynamicGenerationSchema.Property] = fieldPlans.compactMap { plan in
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
            // ⭐ 集合型那一格（2026-09-02 波 5 · B5-05）。⚠️ **这张表里今天一格都没有**
            //   （这条路的字段清单是**编译期静态**的，`.runtimeSet` 一条都不在里面）——
            //   写这一支只为让 `switch` 保持穷举，⛔ 不是死代码：哪天这条路真长出
            //   一格多值，编译器会先把人带到这里问一句「它在这条路上长什么样」。
            //   ⚠️ 会红的读者：`WaveFiveCoverageTests.onlyTheConfigPathHasASetField`
            //   （三张静态表逐条断言没有 `.runtimeSet`）—— 少了它，这一行 `return nil`
            //   会把一格真参数静默丢掉。
            case .runtimeSet:
                return nil
            }
        }
        guard !properties.isEmpty else { return nil }
        let root = DynamicGenerationSchema(
            name: "ledgerEdit",
            description: "The one bulk change the user is asking for in their own expense ledger.",
            properties: properties)
        return try GenerationSchema(root: root, dependencies: [])
    }

    /// ⚠️ 改一个字 = 评测台 golden 全量重录。
    /// ⚠️ `today` **必须由调用方传**（⛔ 别在这里读 `Date()`，那会让 golden 天天假红）。
    static func prompt(utterance: String, today: String? = nil) -> String {
        var p = """
        The user wants to change a batch of entries that are already recorded in their personal expense-tracking app.
        Fill in ONLY what this one sentence actually says. Leave every other field out.
        merchant is the shop whose entries are being changed. category is the category those entries are in already. targetCategory is the category they should end up in.
        For "change all my Tesco entries last month to Groceries" the answer is action recategorize, period lastPeriod, merchant Tesco, targetCategory Groceries, and no category.
        For "delete everything I logged at Uber this month" the answer is action delete, period thisPeriod, merchant Uber, and no category and no targetCategory.
        For "the Starbucks one got reimbursed" the answer is action settle, merchant Starbucks, and nothing else.

        """
        if let today, !today.isEmpty {
            p += "Today is \(today).\n"
        }
        p += "\nUser sentence: \(utterance)"
        return p
    }

    /// 逐属性取 String。⛔ **不 parse、不映射成枚举** —— 那是 `LedgerEditRules.resolve` 的活。
    static func decode(_ content: GeneratedContent) -> [String: String] {
        var out: [String: String] = [:]
        for plan in fieldPlans {
            if let value = content.optionalString(plan.name) { out[plan.name] = value }
        }
        return out
    }
}
