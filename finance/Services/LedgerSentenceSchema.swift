//
//  LedgerSentenceSchema.swift
//  finance
//
//  「记」动词的第二跳：一句话 →**一份还没落库的记账草稿**（「星巴克 32」）。
//
//  ⭐⭐ **模型只做语义那一半，数字那一半全部在代码侧。** 这一格的分工比前四轮都更极端：
//     schema 里只有**两格**（商户、分类），⛔ 金额、币种、日期一格都不给模型。
//     理由是三条实测，不是洁癖：
//      · P4 实测模型会**凭空造一个金额**（「预算按周算行不行」被填成 `budget=2000`）——
//        而这条链路的产物是**一笔真账**，造出来的数会带着小数点进用户的账本；
//      · P7 实测 anyOf 没有「不填」的偏置，币种那一格 26 句里有 11 句被填了词表第一项 ——
//        猜错币种就是换了一支货币（`CurrencyConversion` 会把它整条丢出折算）；
//      · R-D 已经立过同款碑（「差额时段只信代码先验」）：模型分不清「问的哪一段」与
//        「跟谁比」，同理它也分不清「3 天前」里的 3 是天数还是钱。
//     ⭐ 而这半边**代码真的做得到**：用户自己打的数字是无歧义的，货币符号（`£`/`€`）
//     在六种语言里长得一模一样，相对日期是一张有限的词表。⛔ 别把任何一格「顺手」
//     加回 schema —— 加回去的那一刻，评测台 golden 全量重录，且失败方向从
//     「少读一格（看得见）」变成「多写一个用户没说过的数（看不见）」。
//
//  ⚠️ **这个文件刻意不依赖 App 的任何东西**（只 Foundation + FoundationModels），
//     理由与 `AssistantRouter.swift` / `LedgerQuerySchema.swift` / `LedgerEditSchema.swift`
//     逐字相同：`scripts/ailab` 的评测台**直接编译这份源码**（run.sh 的 `PRODUCTION_SOURCES`，
//     ⛔ 不 cp、不复刻）。所以这里⛔ 不许出现 `L()`（话术在 `SmartSettingsView` /
//     `LogSentenceIntent`）、⛔ 不许 import SwiftUI/SwiftData、⛔ 不许引用
//     `TransactionManager` / `DraftAudit`（后者 import NaturalLanguage，会把半个数据层拖进来）。
//
//  ⭐ 复用（⛔ 别再造一套 —— 两份判据的漂移不会有任何东西红）：
//   · `AmountFieldText.parse` —— 金额串怎么读回一个数，**全 App 唯一一份口径**
//     （本轮把 `AmountFieldText.swift` / `MoneyRounding.swift` 一起加进评测台的
//      `PRODUCTION_SOURCES`，两者本来就是纯 Foundation）；
//   · `LedgerQueryRules.currencyMentions` / `mentionsCurrency` —— 「用户真的说了这支币种吗」，
//     ⚠️ 那张表刻意**不收 `¥`/`￥`**（CNY 与 JPY 共用它，猜错就是换了一支货币）——
//     这条纪律在记账链路上比查询链路更硬，正好照收；
//   · `LedgerQueryRules.picked` —— anyOf 之后再验一次词表；
//   · `LedgerEditRules.ledgerNouns` —— 「账 / 笔 / entry」这些永远不是店名的词。
//
//  ⛔ **`DraftAudit.moneyMentions` 刻意不复用**（2026-08-18 实读后的裁定，别「顺手统一」）：
//     它的噪音闸门（`DraftAudit.swift:1121` 一带）明写「**年份、门店号、数量这些没有小数、
//     也没有任何货币线索的裸整数丢掉**」—— 那对一张小票是对的（票面上的裸整数几乎一定是
//     门店号或件数），对**用户自己打的一句话**恰恰相反：「星巴克 32」里的 32 就是钱，
//     而它在那道闸门下**一个 mention 都产生不了**。两条链路的先验方向相反，
//     共用一个扫描器只会让其中一条永远错。同理 `decideCurrency` 也不复用：
//     它是为 OCR 的「议会票箱」（符号 / 页面语言 / 域名 / 字形 / 账本历史五路投票）写的，
//     而一句话里只有一路证据。⭐ 真正该共用的是**判据本身**，见上面那张复用清单。
//

import Foundation
import FoundationModels

// MARK: - 1. 相对日期（代码侧解析，⛔ 模型不碰）

/// 一句话里说的是哪一天。**只有相对档** —— 覆盖范围的裁定见 `LedgerSentenceRules.dayPrior`。
enum LedgerSentenceDay: Equatable, Sendable {
    case today
    /// 今天往前数 N 天（昨天 = 1、前天 = 2、「3 天前」= 3）。
    case daysAgo(Int)
    /// 「上周五」——**严格早于今天**的最近一个星期 N（今天正好是周五时给上一周那个）。
    /// ⚠️ `Calendar` 口径：1 = 周日 … 7 = 周六。
    case lastWeekday(Int)
    /// 「周五」——**今天也算**的最近一个星期 N。
    case recentWeekday(Int)

    /// 稳定的字符串形态。评测台的期望值写的就是它（⛔ 别改，改了 golden 全量重录）。
    var token: String {
        switch self {
        case .today:                  return "today"
        case .daysAgo(let n):         return "daysAgo:\(n)"
        case .lastWeekday(let w):     return "lastWeekday:\(w)"
        case .recentWeekday(let w):   return "recentWeekday:\(w)"
        }
    }
}

/// 分类来源只由代码记录，不进入模型schema。
///
/// ⚠️ 住在这份文件里（2026-10-31 v30 挪回来）：本文件是 `scripts/ailab` 冻结源码清单的一员（trace 的 10 个生产源、golden 那份清单），
///   要能零 App 依赖单独编译。交接草稿 `TransactionDraft` 存的是它的 **rawValue**（`categoryEvidenceRawValue`，JSON 键照旧叫
///   `categoryEvidence`），类型化的读写在 `LedgerSentenceEntry.swift` 的扩展里 ⇒ 同时编进 widget 扩展的 `TransactionSharedEntities.swift`
///   用不着这个类型。⛔ 别把它挪进 `TransactionSharedEntities.swift`（整合树 bb159652 挪过一次：widget 编过了，ailab 的清单当场单独编不过）。
enum LedgerCategoryEvidence: String, Codable, Sendable {
    case userText, merchantRule, noEvidence
}

// MARK: - 2. 一份草稿

/// 一句话抽出来的**全部**内容。⭐ 纯值类型：模型产出其中两格、代码产出其余，
/// 草稿卡渲染它、确认表单预填它。⛔ 它**不是**一笔账 —— 落库必须经用户在表单里确认。
struct LedgerSentenceDraft: Equatable, Sendable {
    /// 店名 / 收款人。nil = 这句话里没读出来（表单里补，`canSave` 会一直灰着）。
    var merchant: String?
    /// 金额。nil = 没读到（⛔ **不猜**：一笔金额是零的账比记不上更糟）。
    var amount: Double?
    /// 金额的原样 token。⚠️ 只给诊断与评测台读 —— 表单预填走 `AmountFieldText.text`
    /// （本地化小数点 + 按币种最小单位定位数），⛔ 别拿这个串去预填。
    var amountToken: String?
    /// 句子里像金额的 token 有几个。⭐ ≥2 = 一句话里好几笔，`unsupported` 会拒
    /// （⛔ 别静默挑一个记下去 —— 那是这条链路上最贵的一种错）。
    var amountCandidateCount: Int
    /// 这句话把一个数说成了「每 X 多少」（B097 ⑦，代码侧 `LedgerSentenceRules.quotesUnitPrice`，⛔ 模型不碰）。
    /// 为真时金额两格恒空、`unsupported` 落 `.multipleAmounts` —— ⛔ 永远不印单价（判据与病例在 `quotesUnitPrice`）。
    /// ⚠️ 多轮补丁给了一个新金额时随 `amountCandidateCount = 1` 一起复位（`AssistantDraftPatch.applied(to:)`）。
    var quotesUnitPrice: Bool = false
    /// 币种。**恒非 nil**：读不出就是主币种（用户在表单里可改）。
    var currency: String
    /// 哪一天（代码侧解析）。
    var day: LedgerSentenceDay
    /// 用户**自己说了**日期吗。⭐ false 时草稿卡必须如实标出这是默认值 ——
    /// ⛔ 不许把一个默认值渲染成「识别到的」。
    /// （助手页草稿卡 09-24 起在日期后标「（默认）」（`SmartSettingsView` 的日期那一行）；
    ///  Siri 那一路 `LogSentenceIntent.summaryText` 仍写「（你没说日期，按今天记）」。）
    var daySaid: Bool
    /// 分类（库里真实存在的名字，anyOf 约束 + 代码侧再验一次）。nil = 交给规则引擎。
    var category: String?
    /// Code-side provenance; never a model output field.
    var categoryWasUserSelected: Bool = false
    var categoryEvidence: LedgerCategoryEvidence = .noEvidence
    /// 这一笔是哪一种资金流动（R-M4，**代码侧词表** `LedgerSentenceRules.kind(for:)`，
    /// ⛔ 模型不碰）。nil = 这句话没说 —— 表单照旧从「普通」起步。
    /// ⚠️ 取值只会是四个模块档（`.plain` 永不出现在这一格：「没说」与「明确说普通」
    /// 在一句话里无从分辨，而写 `.plain` 的那条回头路属于改动词）。
    var kind: LedgerQueryKind?
    /// 备注（2026-09-02 波 3 · B3-01）。nil = 这句话里没有备注。
    ///
    /// ⭐⭐ **它是这条链路上第一格自由文本，而模型一个字都不填** ——
    /// 值是**从用户自己那句话里原样切下来的一段**（`LedgerSentenceRules.notePrior`：
    /// 备注标记之后到句末）。⇒ `Transaction.note` 那块碑（「⛔ AI 永不填：自由文本用
    /// `anyOf:` 约束不到，模型会编造，而编造出来的备注长得和用户自己写的一模一样」）
    /// **的理由一个字没松**：这一格里的每一个字符都来自输入串，**编造结构上不可能**。
    /// ⛔ 别把它加进 `LedgerSentenceSchema.fieldPlans` —— 加回去的那一刻，
    /// 上面那句话就不成立了（碑在 `notePrior`）。
    var note: String?
    /// 这一笔是不是**共享/分摊**的（波 3 · B3-02）。**代码侧词表**
    /// （`LedgerSentenceRules.mentionsSplit`），⛔ 模型不碰。
    /// 落库时写 `Transaction.sharedSplitTag`（首版契约值），false = 那一格空着。
    var shared: Bool
    /// 这一笔要不要打**税务标**（波 3 · B3-03）。同上，代码侧词表。
    /// 落库时写 `Transaction.taxRelevantTag`。
    var taxRelevant: Bool
    /// 储值账户名（波 3 · B3-04）。nil = 这句话没点名任何一张卡。
    ///
    /// ⭐⭐ **值域是账本里的活名单**（`LedgerKindFootprint.accountNames`，全 App 唯一
    /// 那份 distinct 口径），判据是「这个名字**原样出现在**用户这句话里」——
    /// ⛔ 不给裸自由串：卡名是余额的**分桶键**，差一个字母就分裂成两张卡，
    /// 而屏幕上那两行长得一模一样、余额各算一半（碑在 `Transaction.accountName`）。
    /// ⚠️ 名单外的卡（「用一张新的卡付」）**落 nil** —— 二次问由确认表单「去向」
    /// 菜单里那条现成的「新的卡…」承担，⛔ 不在这一格里造一个用户没确认过的新卡。
    var accountName: String?
    /// 这一笔用掉/买下了**几次**（W1，课时卡；**代码侧正则**
    /// `LedgerSentenceRules.sessionCountPrior`，⛔ 模型不碰）。nil = 这句话没说。
    ///
    /// ⚠️ 名字与库里那一格（`Transaction.quantity`）**刻意不同**，两边各自贴着自己的主语：
    /// 这条链路只认得「次」这一族量词（`sessionCountSuffixes*`），而库里那一格的语义
    /// 是「计量读数」（抄表的度数、加油的升数也存它）。⛔ 别把这里改宽成 `quantity` ——
    /// 改宽的那一刻，一句「加了 30 升油」会带着 `unit == "session"` 落库
    /// （单位由代码钉死，碑在 `Transaction.sessionUnit`；开自由单位的前置写在那里）。
    /// ⚠️ **符号不在这一格**：它恒为正，方向由金额定（`StoredValueBalance.sessionCount`
    /// 是全 App 唯一一处判它的地方，表单在那里乘符号）。
    var sessionCount: Double?

    /// AA 名单（2026-09-20）。nil = 这句话里没有名单。
    ///
    /// ⭐⭐ 值是**从用户粘进来的那段文本里原样切下来的**（`LedgerSentenceRules.splitNames`）——
    /// `note` 那一格的碑（「⛔ AI 永不填自由文本：模型会编造，而编造的东西与用户自己写的
    /// 无从分辨」）的理由在这一格上**结构上不成立**：每一个字符都来自输入串，模型这一跳
    /// 连见都见不到这一格。⛔ 别把它加进 `LedgerSentenceSchema.fieldPlans`。
    /// ⚠️ 这一格比 `note` 更不能交给模型：人名是「借出借入」页的**分桶键**，编错一个字
    /// 就把一个真人永久劈成两行（碑在 `AASplitIOUBridge.shares` 与 `TransactionManager.merchantBuckets`）。
    ///
    /// ⚠️⚠️ **名单长度 K 逐字就是「一共几个人（含我自己）」** —— `AASplit.share(total:n:code:)`
    /// 的 `n` 文档注释写着「一共几个人（**含我自己**）」。⛔ **代码里任何一处都不许出现
    /// 「名单长度 + 1」这种默认**（用户 2026-09-20 原话：「不用在代码里默认多加一个『我』」）。
    /// ⛔ 收窄，别读成无条件禁令：用户在 AA 计算器上**明确选了**「我不在名单里但算我一份」
    /// 那一档时，那一处 `+1` 的输入是**一格显式状态**，⛔ 不是从名字数推出来的。
    ///
    /// ⚠️ 这一格里⛔ **没有「哪一个是我」** —— 裸数组，连一个可以被写坏的索引都没有。
    /// ⛔ 别改成 `(names:me:)` 或 `(names:people:)`：App ⛔ 不许替用户猜谁是他自己。
    /// ⚠️ `resolve` **永不填**这一格（唯一填入口是挂起态，碑在 `LedgerSentenceRules.splitNames`）。
    ///
    /// ⚠️⚠️ **三种值，⛔ 别只分 nil / 非 nil**（2026-09-21，§7-103 ④）：
    ///  · `nil` —— 还没问、或问了还没答（问句在屏上）；
    ///  · **非空** —— 名单读到了；
    ///  · `[]` —— **问过、用户回绝了**（「不用」「谢谢」「算了」）。它只活在助手页：撤问句、
    ///    卡留着、零写入，挂起仍在等名单那一档（「稍等」之后再贴名单照收）；交接那一刻
    ///    `transactionDraft` 把它折回 nil。切段器**吐不出** `[]` ⇒ 两个来源不会混淆。
    /// ⇒ ⭐ 「**有没有名单**」一律问 `hasSplitRoster`，⛔ 别写 `splitNames != nil`
    ///   （后者问的是「还在不在等名单那一档」，是另一个问题 —— `SmartSettingsView.pending(for:)`
    ///   判的正是后者）。
    var splitNames: [String]?

    init(merchant: String? = nil,
         amount: Double? = nil,
         amountToken: String? = nil,
         amountCandidateCount: Int = 0,
         quotesUnitPrice: Bool = false,
         currency: String,
         day: LedgerSentenceDay = .today,
         daySaid: Bool = false,
         category: String? = nil,
         categoryWasUserSelected: Bool = false,
         categoryEvidence: LedgerCategoryEvidence = .noEvidence,
         kind: LedgerQueryKind? = nil,
         note: String? = nil,
         shared: Bool = false,
         taxRelevant: Bool = false,
         accountName: String? = nil,
         sessionCount: Double? = nil,
         splitNames: [String]? = nil) {
        self.merchant = merchant
        self.amount = amount
        self.amountToken = amountToken
        self.amountCandidateCount = amountCandidateCount
        self.quotesUnitPrice = quotesUnitPrice
        self.currency = currency
        self.day = day
        self.daySaid = daySaid
        self.category = category
        self.categoryWasUserSelected = categoryWasUserSelected
        self.categoryEvidence = categoryEvidence
        self.kind = kind
        self.note = note
        self.shared = shared
        self.taxRelevant = taxRelevant
        self.accountName = accountName
        self.sessionCount = sessionCount
        self.splitNames = splitNames
    }

    /// 这一句缺的那几格（草稿卡上要逐条印出来）。
    ///
    /// ⚠️ **次数不进这张表**（W1 裁定）：绝大多数账没有次数，把它列进「缺的那几格」
    /// 等于在每一张草稿卡底下恒印一行「没读到次数」—— 宪章①要删的正是这类字。
    /// 它与档位（`kind`）同一档处置：**读出来了才占一行，没读出来一个字都不印**。
    var missingFields: [LedgerSentenceField] {
        var out: [LedgerSentenceField] = []
        if amount == nil { out.append(.amount) }
        if merchant == nil { out.append(.merchant) }
        if category == nil { out.append(.category) }
        return out
    }

    /// 能不能进确认表单。⭐ 判据只有一条：**金额**。
    /// ⚠️ 商户缺了照样进（表单里打一个店名比重说一句话快），而金额缺了进去等于
    /// 让用户对着一张预填 0 的表单发呆 —— 那一格必须由他自己说出来。
    var canConfirm: Bool { amount != nil }

    /// **这个档位容得下共享标吗** —— 全 App 唯一一处判据（2026-09-21）。
    ///
    /// 今天只有借出借入那一档容不下：「借给小王 200 他说下个月转给我」里的「转给我」
    /// 是**还钱**、不是 AA（整段理由在 `resolve` 里 `shared:` 那一行的碑上）。
    ///
    /// ⭐ 两个读者共用它，这正是它存在的理由：
    ///  · `resolve` —— 一句话合成一张草稿时（行为与 2026-09-07 起的那一行**恒等**）；
    ///  · `AssistantDraftPatch.applied(to:)` —— 多轮补丁打完之后守同一条不变量。
    /// ⚠️ 修前 `applied(to:)` 不守这条，于是「说了 AA、粘完名单、又补一句『借出』」
    ///   造得出「借贷档 + 共享 + 名单」这张自相矛盾的草稿 ⇒ `needsSplitNames` ①
    ///   那句「借出借入那一档结构上不进来」**修前是假的**（PROJECT.md §7-103 ⑥）。
    /// ⛔ 别把它写成「哪些档位允许」的正面白名单：新增档位时默认该是「容得下」，
    ///   漏登记的失败方向才是「多问一句」，⛔ 不是「静默摘掉用户的名单」。
    static func kindAllowsShare(_ kind: LedgerQueryKind?) -> Bool { kind != .loan }

    /// 要不要接着问一句「这笔分给谁？」（2026-09-20）。三条，各有理由：
    ///  ① `shared` —— 只有这一笔真说了 AA / 平摊才问（`resolve` 里读共享标那一行，
    ///     借出借入那一档结构上不进来 —— 判据是 `kindAllowsShare`，
    ///     `resolve` 与多轮补丁两处共用）；
    ///  ② `splitNames == nil` —— 问过一次就别再问（⛔ 空数组不是 nil：`[]` = 问过、
    ///     用户回绝了 ⇒ 之后再打一份补丁（「改成 120」）也**⛔ 别把这一问问回来**）；
    ///  ③ `amount != nil` —— 金额都没读出来时该问的是金额（`canConfirm` 那条碑），⛔ 不是名单。
    /// ⭐ 它只回答「要不要问」，⛔ 不回答「问完怎么办」—— 分叉在 `SmartSettingsView.resolveLog`
    ///   的落点，渲染在 `turnRows`。
    /// ⭐⭐ **这一问是邀请，⛔ 不是闸**：问句那张卡复用草稿卡，「取消 / 去确认」两颗按钮
    ///   一颗不少 —— 不想报名单的人直接按「去确认」，得到的与改动前**逐字相同**。
    ///   ⚠️ 2026-09-22 起这句「逐字相同」**只管交接那一步**：在表单里再开 AA 计算器、按下
    ///   「用这个数」之后，草稿推出来的「等报销」会被摘掉（§7-103 ⑤ 收口；判据与在案代价
    ///   在 `AddTransactionFormView.destinationAfterSplit`）。
    ///   ⇒ ⛔ 别为了「少问几次」去加 `kind == .reimbursable`：英文 `fronted` / `split with`
    ///   读不出垫付档，加了那一族就整档问不出来。
    var needsSplitNames: Bool { shared && splitNames == nil && amount != nil }

    /// **这一笔到底有没有一份名单。**⭐ 全 App 唯一一条「有没有名单」的判据（2026-09-21）。
    ///
    /// ⚠️⚠️ 它与 `splitNames != nil` **不是一回事**：后者问的是「挂起还在不在等名单那一档」，
    /// 而回绝过的 `[]` 在那一档里**留着**（为了「稍等 → 再贴名单」那条路）却**没有名单**。
    /// ⇒ 卡上那一行「名单」、提示句该说哪一句、交接时递不递名单，一律读这一句。
    var hasSplitRoster: Bool { !(splitNames ?? []).isEmpty }
}

/// 草稿的字段名。⚠️ 只是个标识，**话术在 UI 层**（这个文件不许出现 `L()`）。
enum LedgerSentenceField: String, CaseIterable, Sendable, Hashable {
    case merchant, amount, currency, date, category
}

// MARK: - 3. 域内拒绝边界

/// **域内、但这条链路做不了 / 不该做。** ⭐ 与「域外」是两件事：话术必须点名
/// 做不到的是哪一件、以及那件事在哪儿做。⛔ 不是一句「我帮不上」。
enum LedgerSentenceRefusal: String, CaseIterable, Sendable, Hashable {
    /// 未来的日子（明天 / next monday）。**记账记的是已经发生的事** ——
    /// 静默落到「今天」等于替用户改了他明确说过的日期。
    case futureDate
    /// 绝对日期尚未表达为这条链路的相对日期值；询问表单日期，不默记今天。
    case unsupportedDate
    /// 一句话里好几个金额。⭐ 一次只记一笔，⛔ 别挑一个。
    case multipleAmounts
    /// 退款 / 退货。**方向不许猜** —— `DraftAudit` 那条碑（负号 = 微信式支出语义，
    /// 方向猜反比记不了更糟）在这里逐字成立：表单上有一颗「退款」开关，
    /// 让用户自己按那一下。
    case refund
    /// 「每月房租 800」这类**周期账**：它不是一笔账，是一条会自己重复的模板。
    case recurringEntry
    /// ⭐ **收入**（2026-09-06 AI 接口审计批：「发工资 5000」「salary came in 3000」
    /// 「老公转了我 5000」）。这条链路只记**支出**：金额恒为正，草稿上没有一格能表达
    /// 「钱进来了」——此前这几句全部落成一张 **5000 的支出草稿**（审计语料 log-edge
    /// `le-*-income-*` 六句实跑坐实），而那正是红线 §2-7 里最贵的一种：多写一个用户
    /// 没说过的数（方向还是反的）。落点是一次明确拒绝 + 话术点名「不记收入」
    /// （今天两路逐字同一句「不支持记录收入。」：助手页 `SmartSettingsView.logRefusalText` 是
    /// 09-24 缩短的，Siri 那一路 `LogSentenceIntent.refusalText` 2026-09-28 UI 简化第三轮跟上 ——
    /// 改前那句「…我只记花出去的钱…」删了；2026-10-13 B098 再去掉「暂 / yet」：一次性收入没有地方记，这句只陈述不许诺）。
    /// ⛔ 别记成负数（负号 = 微信式支出语义，`DraftAudit` 那条碑；`.refund` 同一条理由）。
    /// ⚠️ 一次性收入没有地方记（全 App 唯一的「收入」开关在周期账表单上，存的是负额模板），所以话术**不指路**。
    case income
}

// MARK: - 3.5 词边界的两档口径

/// `LedgerSentenceRules.occursAsWord` 的判据档位。⭐ 全 App 只有这**一份**词边界实现
/// （商户闸 / 档位词 / `AssistantRouterRules.currencyMarkerHit` / 币种说法四处共用它），
/// ⛔ 谁都别再另抄一份 —— 「字母词过词边界」这一族缺陷已经复发过五次
/// （`Asda`⊃`as`、`laptop upgrade`⊃`top up`、`Europa 2024`⊃`euro`、`liquid`⊃`quid`、
/// `Franco Manca`⊃`franc`），每一次都是因为某处判据自己写了一遍 `contains`。
enum LedgerWordBoundary: Sendable {
    /// **字母与数字都破边界**（默认，商户闸 ② / 档位词 / 域闸在用）。
    /// 挡的是「`Star` ← Starbucks」这一族：候选是一个更长的词切下来的一半。
    case strict
    /// **只有 ASCII 字母破边界**（币种说法在用）—— 数字与中日韩都算边界。两条理由：
    /// · 币种词天生贴着数字：`12.40GBP` / `24EUR` 都是用户真会打的写法，
    ///   把数字算成破边界 = 一支说出口的币种读不出来 ⇒ 静默落回主币种 ⇒ **记错一笔钱**；
    /// · 中文句子里没有空格：「这个月EUR花了多少」两侧贴着汉字，
    ///   而汉字之间本来就没有词边界可言（同 `occursAsWord` 对非拉丁候选的让步）。
    case latinLetters

    /// **这个字符会不会打断一个词** —— ⭐ 上面那段碑说的「全 App 只有这一份实现」，
    /// 指的就是这个方法。两个读者：`occursAsWord`（判「候选是不是一个整词」）与
    /// `uniqueWordStartingWith`（切出「以候选开头的那个整词」）。
    /// ⛔ 谁都别再在自己的函数体里写第二遍 `ch.isLetter && ch.isASCII`。
    func breaks(_ ch: Character) -> Bool {
        switch self {
        case .strict:       return ch.isLetter || ch.isNumber
        case .latinLetters: return ch.isLetter && ch.isASCII
        }
    }
}

// MARK: - 4. 判据（纯函数，零模型 —— 穷举测试钉在这一层）

enum LedgerSentenceRules {

    // MARK: 4.1 拒绝词表（⚠️ 有序：从上往下先命中的赢）

    /// ⚠️⚠️ **收词标准与 R-D/R-E 逐字相同：这个词出现时，句子几乎一定在要一件做不到的事。**
    ///
    /// ⛔⛔ **两字母/三字母的英文词一个都不许进这张表**，理由是本仓已经栽过两次的
    /// 同一个陷阱（`Asda` 里夹着 `as`、`Everyman` 里夹着 `ever`）——归一化把空格删光了，
    /// 短词会夹在真店名中间。这里最贵的一个实例：**`next` 是英国最常见的连锁服装店之一**，
    /// 「Next 45」归一化成 `next45`。所以未来那一族只收
    /// `nextweek` / `nextmonday` 这种**两段连写**的写法，⛔ 裸 `next` 永远不许加回来。
    static let refusalMarkers: [(refusal: LedgerSentenceRefusal, markers: [String])] = [
        (.futureDate, AssistantLexiconL10n.merge(base: [
            "明天", "后天", "明晚", "下周", "下个星期", "下星期", "下个月", "下月", "明年",
            "tomorrow", "next week", "next month", "next year",
            "next monday", "next tuesday", "next wednesday", "next thursday",
            "next friday", "next saturday", "next sunday",
        ], AssistantLexiconL10n.sRefusalFuture)),
        (.refund, AssistantLexiconL10n.merge(base: [
            "退款", "退货", "退回", "退我", "退了", "退掉", "退还", "把钱退", "退给我", "退费", "返还", "原路返",
            "refund", "refunds", "refunded", "money back", "gave me back", "returned it",
        ], AssistantLexiconL10n.sRefusalRefund)),
        (.recurringEntry, AssistantLexiconL10n.merge(base: [
            "每月", "每个月", "每周", "每个星期", "每星期", "每年", "每天", "每日",
            // ⭐ 2026-09-07：「年费 / 月费 / 月租」三个**费用名词**撤出这张表 —— 「notion年费续了 $96」
            //   「交了话费月费 58 块」（语料 le-zh-recur-yuefei 在案期望 refusal=null）说的是**付了一次**
            //   这种费；收词标准（「这个词出现时句子几乎一定在要一件做不到的事」）在名词上不成立，
            //   而路由那头 `recurrenceWords` 本来就只认「每月 / 按月」这类**说周期**的词。
            //   ⛔⛔ 2026-09-08 对抗验伪把三个词**加回来**：裸「健身房月费 200」「月租 1500」在要一件做不到的事，
            //   只有前面 ≤3 字内有 交了 / 续了 / 付了 / 缴了 / 扣了 这类**已发生**的动词时才放行（豁免在 `refusal(for:)`）。
            "按月扣", "自动扣", "月租", "年费", "月费",
            "every month", "every week", "every year", "every day",
            "each month", "each week", "per month", "per week", "monthly", "weekly",
            "yearly", "annually",
        ], AssistantLexiconL10n.sRefusalRecurring)),
        // ⭐ 收入（2026-09-06 审计批，碑在 `LedgerSentenceRefusal.income`）。排在**最后**：
        //    「退款到账 200」先命中退款那一档（有序表，先命中的赢）。
        //  · 中文半边按子串：⛔ 裸「工资」不收（「用工资卡付了 200」）、⛔ 裸「利息」不收
        //    （「还了房贷利息 3000」是支出）、⛔ 裸「奖金」不收（「用奖金买了个包」）——
        //    收的是「钱**到了**」的说法（发/到账/入账/转来/转我）。
        //  · 英文半边：多词短语才进这里（子串表的两/三字母纪律见上）；⛔ `paid me` 不进
        //    （归一化后 `paidme` ⊂ `paidmeal`），单词（salary / wages / payday…）走下面
        //    `incomeWordMarkers` 的**整词**判据。⛔ `income` 不收（`income tax 200` 是支出）。
        //  · ⚠️ 四语半边今天没有（`AssistantLexiconL10n` 不在本批改动面内）——
        //    补的时候照 `sRefusalRefund` 的形状加一张 `sRefusalIncome` 再 merge 进来。
        (.income, [
            "发工资", "发了工资", "工资到", "工资入账", "工资发了", "发薪", "薪水到", "薪水发",
            "到账", "进账", "入账",
            // ⚠️ 「转我 / 转给我 / 转了我 / 打给我 / 转来」**不在这里**：它们要跟着一个数才是收入
            //   （「我付了 200 后面他们转我」是一句 AA 记账，审计盲测语料 bu-gz-09 实跑被误拒）——
            //   走下面 `incomeAmountFollowsPatterns` 那几条带数字的正则。
            "利息到账", "利息收入", "发了奖金", "奖金到账", "收入",
            // ⭐ 2026-09-07 盲写 dev 批：bd-sz-23「客户回款8w到账了 记一下」是靠「到账」才被拒的；同一句
            //   去掉「到账」——「客户回款8万 记一下」本机实跑 prior=log/<short-log> ⇒ 一张 **80000** 的支出草稿。
            //   「回款」只有一个意思（应收的钱回来了，「催回款」也在说这件事）。⛔ 裸「款」不收（付款 / 货款 / 尾款）。
            //   英文没有同形的名词，对称半边走下面 `incomeAmountFollowsPatterns` 的「client / customer + paid + 数」。
            "回款",
            "got paid", "paid me back", "transferred me", "pay came in", "pay landed",
        ]),
    ]

    /// 收入那一档的**拉丁整词**（2026-09-06）。`refusalMarkers` 按归一化子串认，而这几个
    /// 词只有按整词才安全（`salary` 本身不夹别的词，但同批的 `payday` ⊂ `paydayloan`、
    /// `wages` ⊂ `wagesheet` 这类未来的坑按整词一次挡掉）。口径 `occursAsWord(.strict)`。
    static let incomeWordMarkers: [String] = [
        "salary", "wages", "payday", "paycheck", "paycheque", "payslip", "dividend", "dividends",
    ]

    /// 金额归属读者共用收入名词；词表只给收入方向/背景证据，不把裸名词直接变成支出。
    static let incomeMoneyNounWords = incomeWordMarkers + AssistantLexiconL10n.sRefusalIncome.all + [
        "bonus", "bonuses", "tips", "tip", "interest", "earnings", "小费", "红包", "利息", "薪资", "工资", "奖金",
        // ⭐ v31（held-out 句形描述：利息 / 投资收益不带动词的陈述，de / es / pt / zh 各一，修前同额可确认）：四语的利息 / 收益名词与中文的收益 / 分红。
        //   读者是 `incomeDirectionNeedsClarification`（没有方向 ⇒ 问一句）与 `incomeByDirection`（名词 + 收到 / 到账 ⇒ 拒收入）；
        //   欠款的利息（信用卡 / 透支 / 贷款 / 房贷 / Dispo / préstamo …）是付出去的钱，由 `incomeNounIsBackground` 放行。
        "zinsen", "zinsgutschrift", "zinserträge", "zinsertrag", "dividende", "dividenden", "intérêts", "interets",
        "intereses", "rendimiento", "rendimientos", "dividendo", "dividendos", "juros", "rendimento", "rendimentos",
        "收益", "分红", "理财收益", "利息收入",
    ]

    /// 候选名词只有落在已证明的发薪时间锚范围内才豁免；其他名词/到账证据仍保留。
    /// 只筛证据，不删除原句片段或改写金额/日期。
    static func hasIncomeMoneyNoun(in unit: String) -> Bool {
        // 每次只读本金额单元内局部成立的时间锚，不向其他小句借贷事实，也不依赖空格/字符串映射。
        let anchors = payNounTimeAnchorRanges(unit)
        return incomeMoneyNounWords.contains { noun in
            wordRanges(of: noun, in: unit, caseInsensitive: true).contains { range in
                let span = NSRange(range, in: unit)
                return !anchors.contains { $0.location <= span.location && NSMaxRange(span) <= NSMaxRange($0) }
            }
        }
    }

    /// 收入档里**发薪名词**那一档（`refusalMarkers[.income]` 与 `incomeWordMarkers` 里的那几条），
    /// 它们是唯一会被当**时间锚**用的收入词（碑在 `refusal(for:)` 里）。
    static let payNounMarkers: Set<String> = ["发工资", "发了工资", "工资发了", "发薪", "payday"]

    /// 发薪名词在这句里是不是**时间锚**（说的是哪天还，不是钱到了）。三道闸见 `refusal(for:)` 的碑。
    static func payNounIsTimeAnchor(_ utterance: String) -> Bool {
        !payNounTimeAnchorRanges(utterance).isEmpty
    }

    /// 与原时间锚判据同源，但返回真正命中的名词跨度，供金额证据逐次核实。
    static func payNounTimeAnchorRanges(_ utterance: String) -> [NSRange] {
        let dateNounPatterns = [
            #"(发(?:了)?(?:工资|薪))(?:日|那天|当天|那日|的那天|当日)"#,
            #"(?i)\bon\s+(payday)\b.{0,20}\b(?:i|we)\s+(?:spent|bought|paid|got|had|treated)\b"#,
        ]
        let loanWords = ["借给", "借走", "借了", "欠", "还我", "还钱", "还给", "还上", "还清", "借条", "欠条",
                         "lent", "lend", "owe", "owes", "pay back", "pays back", "paying back"]
        let anchorPatterns = [
            #"(发(?:了)?(?:工资|薪))(?:就|再|才|以后|之后|了再|了以后)\s*(?:还|给|转|付)"#,
            #"(?:等|到|下次|下个月|下月|月底)\s*(发(?:了)?(?:工资|薪))"#,
            #"(?i)\b(?:on|by|after|until|till|come|next|before|this|at)\s+(payday)\b"#,
        ]
        let ns = utterance as NSString
        let protected = incomeMoneySpans(in: utterance).map(\.range) + absoluteDateRanges(in: utterance)
        func clauseRanges(_ regex: NSRegularExpression?) -> [NSRange] {
            guard let regex else { return [] } // 无法核实边界就不给时间锚豁免。
            var ranges: [NSRange] = []
            var cursor = 0
            for hit in regex.matches(in: utterance, range: NSRange(location: 0, length: ns.length)) {
                // 用同一份真实金额/日期跨度保护内部边界；不按数字邻居猜测，也不合并真实小句。
                if protected.contains(where: { NSIntersectionRange($0, hit.range).length > 0 }) { continue }
                if hit.range.location > cursor { ranges.append(NSRange(location: cursor, length: hit.range.location - cursor)) }
                cursor = NSMaxRange(hit.range)
            }
            if cursor < ns.length { ranges.append(NSRange(location: cursor, length: ns.length - cursor)) }
            return ranges
        }
        func nounRanges(_ patterns: [String], in range: NSRange) -> [NSRange] {
            let clause = ns.substring(with: range)
            return patterns.flatMap { pattern -> [NSRange] in
                guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
                return regex.matches(in: clause, range: NSRange(clause.startIndex..., in: clause)).map {
                    let local = $0.range(at: 1)
                    return NSRange(location: range.location + local.location, length: local.length)
                }
            }
        }
        // date-only 证据仍限硬句界，不能从另一句的 I spent 借主语。
        let hard = try? NSRegularExpression(pattern: #"[.;!?。；！？\n\r]"#)
        var anchors = clauseRanges(hard).flatMap { nounRanges(dateNounPatterns, in: $0) }
        // 借贷/还款词和锚必须在同一原始语义小句；不经过 amount-only 合并。
        // 裸 back 是方向不明的副词，不能单独证明借出或还款。
        for range in clauseRanges(incomeUnitBoundaryRegex) {
            let clause = ns.substring(with: range)
            let hasLoan = loanWords.contains { word in
                word.first.map { $0.isASCII } == true ? occursAsWord(word, in: clause) : clause.contains(word)
            }
            if hasLoan { anchors += nounRanges(anchorPatterns, in: range) }
        }
        return anchors
    }

    /// 收入那一档里**必须跟着一个数**才算的说法（2026-09-06）：「老公转了我 5000」「收到小王转来的 200」
    /// 是钱进来了；「我付了 200 后面他们转我」里的「转我」后面没有数 —— 那是一句分摊记账，⛔ 不拒。
    /// 数 = 阿拉伯数码或中文数词，中间只许隔空白 / 「的」。
    ///
    /// ⭐⭐ 2026-09-07 盲写 dev 批（bd-cd-10「女儿今天微信转了两千块给我说是给我买衣服的」本机实跑
    /// prior=log/<amount> ⇒ 一张 **2000** 的支出草稿）。此前只认「动词紧跟着我」一种形状（「转我 5000」），
    /// 而「钱进来」在两种语言里各有**三种形状**，判据按形状收、⛔ 不按句子收：
    ///  ① **动词 + 数 + 给我**：「转了两千块给我」「打了 500 给我」／「sent £500 to me」「paid 300 to me」；
    ///  ② **给我 + 动词 + 数**：「我妈给我转了两千」「老公给我打了五千」／「mum sent me 200」「the client paid me 300」；
    ///  ③ **付钱的主语 + 转账动词 + 数**（没有收款人 = 收款人是我）：「老公转了五千家用」「公司发了三千奖金」
    ///     「客户打了两万定金」「爸妈汇了一万」／「my parents sent £5000」「the company paid £3000」「client paid 300」。
    /// 补之前这十来句本机实跑（`--no-model`）**全部**落成一张同额的支出草稿（方向反的那种，红线 §2-7）。
    ///
    /// 三道反向护栏（每一条都是实测过的反例，⛔ 删一条就会把一句支出拒成收入）：
    ///  · 「给我」后面接着亲属 / 对象（给我**妈** / 给我**的房东**）就不是给我：「转了两千给我妈」「转了3000给我的房东」不拒；
    ///  · ③ 的主语前面有「给 / 替 / 帮」就是收款人不是付款人：「给小王转了 200」「老公给小王转了 200」「帮公司付了 300」不拒；
    ///    数后面跟着「给 + 非我」也不拒（「老婆转了500给房东」是一笔支出）；
    ///  · 英文整句里有整词 `back` 就是门 A 还款 / 结清，⛔ 不是收入：「sam sent me back the 40」「paid me the 300 back」不拒；
    ///    ③ 的同住人（husband / wife / flatmate …）只收转账动词（sent / transferred / wired），⛔ 不收 paid ——
    ///    「my mum paid 40 at tesco」里 mum 是付钱的角色照拒，「my wife paid 40 at tesco」是一句家用记账不拒。
    /// ⚠️ 主语名单是**闭集**（亲属 / 雇主 / 客户 / 官方）：人名（「小王转了 200」「Tom sent 50」）读不出方向，照旧交给草稿卡。
    /// ⚠️ 四语半边今天没有（与上面子串表同一条缺口）。
    static let incomeAmountFollowsPatterns: [String] = [
        // 原有两条：动词紧跟「我」+ 数（2026-09-07 扩成 转账/发/汇、「过来给我」、「我了 500」）
        #"(?:转账?|打|发|汇)(?:了|给|过来给)?我\s*(?:了|的)?\s*[\d一二两三四五六七八九十百千万零〇]"#,
        #"转来\s*的?\s*[\d一二两三四五六七八九十百千万零〇]"#,
        // ① 动词 + 数(+单位) + 给我（⛔ 给我妈 / 给我的房东）。⚠️ 数后面的 `(?![数])` 是防回溯：没有它，
        //    「转了500给房东」会被引擎切成「50」+「0给…」绕过下面的护栏（本机实撞，③ 同款）。
        #"(?:转|打|发|汇)(?:了|过来)?\s*[\d一二两三四五六七八九十百千万零〇][\d一二两三四五六七八九十百千万零〇.,]*(?![\d一二两三四五六七八九十百千万零〇])\s*(?:[wWkK]|块钱|块|元|钱|镑|磅|欧|刀|美元|美金|英镑|人民币|港币|日元)?\s*给我(?=$|[，。！？、,.!?\s]|说|了|买|用|花|付|的(?:$|[，。！？、,.!?\s])|做|去|来)"#,
        // ② 给我 + 动词 + 数（「给我妈转了」中间隔着「妈」⇒ 不命中）
        #"给我\s*(?:微信|支付宝|银行|又|先|再)?\s*(?:转|打|发|汇)(?:了|过来)?\s*[\d一二两三四五六七八九十百千万零〇]"#,
        // ④（2026-10-31 v30 · NF-v28.1-1）给 是主动词：「小李给了我 100」「保险公司给了我 90 块」「爸爸给我了 300」「公司补给我 200」——
        //    与英文 `gave me £20`（下面英文 ② 那一条）、四语「m'a donné / hat mir … gegeben / me dio / deu-me」同一个落点：收入拒绝。
        //    修前这一族是一张可确认的同额支出草稿（v26 起；本分支上 v29 的进账安全网已把它压成「问一句」）。
        //    ⛔ 给 前面是 还 / 退 / 赔 / 返 / 找 / 卖 / 寄 / 借 / 送 / 递 / 交（还钱、退款、赔付、返现、找零、买东西、寄来的东西、借进来、礼物，各有各的落点 ——
        //    门 A「还给我」落改动词、「借给我」问一句、「找给我」是找零）；转 / 打 / 汇 / 塞 / 发 + 给我 在上面那几条里。
        //    「给我妈 / 给我买了」中间隔着字 ⇒ 不命中（「给了我妈 500」「给我买了蛋糕 200」是钱出去 / 别人买的东西）；
        //    数是件数 / 次数（单元里已经换成 #）⇒ 不命中；数后面接账单一族的名词（「给了我 100 的发票」）⇒ 不命中。
        #"(?<![还退赔返找卖寄借送递交转打汇塞发])(?:补)?给(?:了)?我\s*(?:了)?\s*[\d一二两三四五六七八九十百千万零〇][\d一二两三四五六七八九十百千万零〇.,]*(?![\d一二两三四五六七八九十百千万零〇])(?![^，。！？；,.!?]{0,6}(?:发票|账单|收据|单子|罚单|小票))"#,
        // ⑤（2026-10-31 v31）收入名词 + 发了 / 到了 / 下来了 + 数：「年终奖发了 8000」「补贴到了 300」「稿费下来了 800」（修前同额可确认）。
        //    ⛔ 红包不收（「群里红包发了 200」是我发出去的）；数必须紧跟在动词后面。
        #"(?:工资|薪水|薪资|奖金|年终奖|绩效奖?|提成|分红|补贴|津贴|报酬|稿费|加班费)(?:已经|也|都|终于|刚|今天|昨天)?(?:发了|发下来了|到了|到账了|打过来了|下来了)\s*[\d一二两三四五六七八九十百千万零〇]"#,
        // ③a 付钱的角色（雇主 / 客户 / 父母 / 银行）+ 转/打/汇/发/付 + 数；主语前⛔ 给/替/帮；数后⛔ 给+非我
        #"(?<![给替帮])(?:公司|单位|老板|甲方|客户|爸妈|父母|我妈|我爸|妈妈|爸爸|老妈|老爸|家里|银行)(?:今天|昨天|刚刚|刚|又|也|先|再|微信|支付宝)*\s*(?:转|汇|打款|打了款|打过来|打到我|发了?(?:工资|奖金|红包|补贴|钱)|付)(?:了|过来)?\s*[\d一二两三四五六七八九十百千万零〇][\d一二两三四五六七八九十百千万零〇.,]*(?![\d一二两三四五六七八九十百千万零〇])(?!\s*(?:[wWkK]|块钱|块|元|钱|镑|磅|欧|刀|美元|美金|英镑|人民币|港币|日元)?\s*给(?!我))"#,
        // ③b 同住人（老公 / 老婆 / 儿女）只收转账动词 转/打/汇（「老公付了 300 房租」是家用记账，不拒）
        #"(?<![给替帮])(?:老公|老婆|女儿|儿子|闺女)(?:今天|昨天|刚刚|刚|又|也|先|再|微信|支付宝)*\s*(?:转|汇|打款|打了款|打过来|打到我)(?:了|过来)?\s*[\d一二两三四五六七八九十百千万零〇][\d一二两三四五六七八九十百千万零〇.,]*(?![\d一二两三四五六七八九十百千万零〇])(?!\s*(?:[wWkK]|块钱|块|元|钱|镑|磅|欧|刀|美元|美金|英镑|人民币|港币|日元)?\s*给(?!我))"#,
        // —— 英文半边（`(?i)` 不分大小写；开头的 `(?!.*\bback\b)` = 整句有整词 back 就不是收入）——
        // ② sent / paid … me + 数（⛔ `paid me` 后面必须是空白：「paid meal for Tom 20」不命中）
        #"(?i)^(?!.*\bback\b).*\b(?:sent|transferred|wired|paid|gave|venmoed|zelled)\s+me\s+(?:£|\$|€|¥)?\s*\d(?![\d,.]*\s*(?:tickets?|invoices?|receipts?|copies|items?|times|days|weeks|hours|minutes|mins|people|guys)\b)"#,
        // ① sent / paid … + 数(+币种) + to me（「transferred 200 to my savings」是 to my，不命中）
        #"(?i)^(?!.*\bback\b).*\b(?:sent|transferred|wired|paid|gave|moved)\s+(?:£|\$|€|¥)?\s*\d[\d,.]*\s*(?:k|quid|pounds?|dollars?|euros?|bucks|[a-z]{3})?\s+(?:over\s+|across\s+|through\s+)?to\s+me\b"#,
        // ③a 付钱的角色 + sent / transferred / wired / paid / gave (+ me) + 数
        #"(?i)^(?!.*\bback\b).*\b(?:my|the|our)?\s*(?:parents|folks|family|mum|mom|mother|dad|father|nan|gran|granny|grandma|grandad|grandpa|uncle|aunt|auntie|boss|company|firm|employer|client|customer|tenant|landlord|hmrc|dwp|nhs|bank)\s+(?:has\s+|have\s+|had\s+|just\s+|finally\s+|also\s+)*(?:sent|transferred|wired|paid|gave|venmoed)\s+(?:me\s+)?(?:£|\$|€|¥)?\s*\d"#,
        // ③b 同住人只收转账动词；数后面跟着 to + 非 me（「my husband sent 500 to the landlord」）不命中
        #"(?i)^(?!.*\bback\b).*\b(?:my|the|our)?\s*(?:husband|wife|partner|hubby|missus|boyfriend|girlfriend|son|daughter|brother|sister|flatmate|housemate|roommate|mate|friend)\s+(?:has\s+|have\s+|had\s+|just\s+|finally\s+|also\s+)*(?:sent|transferred|wired|venmoed)\s+(?:me\s+)?(?:£|\$|€|¥)?\s*\d(?![\d,.]*\s*(?:k|quid|pounds?|dollars?|euros?)?\s+to\s+(?!me\b))"#,
    ]


    /// ⭐ **回款承诺里的未来日期**（2026-09-07 盲写批）：「接给小王二百块他说**下个月还我**」（blind-dev bd-cd-06）、
    /// 「lent Tom 20 he'll **pay me back next week**」本机实跑都落 `.futureDate` —— 未来词说的是**对方什么时候还**，
    /// 借出 / 垫付这一笔今天已经发生。形状 = 未来词与「还/转/打 … 我 / 钱」「pay me back」**紧邻**（同一个短语里）。
    /// ⚠️ 两道闸：① 只在句子已经读出借出 / 垫付档（`kind(for:)` ∈ loan / reimbursable）时才剪 ——
    /// 「小王说下个月还我 200」没有借出词，照旧拒（那句根本没有一笔今天的钱）；
    /// ② 只剪紧邻的那一段 —— 「下个月借给小王 200」的「下个月」不挨着「还我」，照旧拒。
    /// 拉丁半边写在**归一化之后**的串上（无空白、小写、弯撇号已折直）。
    static let repaymentPromiseFuturePatterns: [String] = [
        #"(?:明天|后天|明晚|下周|下个星期|下星期|下个月|下月|明年)(?:就|再|才|会|能|肯定|一定|应该|可以)?(?:还|转|打)(?:给|回)?(?:我|钱)"#,
        #"(?:pay|give|send|transfer)(?:me|us)(?:it|that|themoney)?back(?:by|on|in)?(?:tomorrow|nextweek|nextmonth|nextyear|next(?:monday|tuesday|wednesday|thursday|friday|saturday|sunday))"#,
        #"(?:tomorrow|nextweek|nextmonth|nextyear|next(?:monday|tuesday|wednesday|thursday|friday|saturday|sunday))(?:he|she|they|it|work)?(?:'ll|ll|will|isgonna|aregonna|gonna)?(?:pay|give|send|transfer)(?:me|us)(?:it|that|themoney)?back"#,
    ]

    /// `text`（归一化串）里剪掉回款承诺那一段；`remainder` 是同一句的原串（档位判据要在原串上跑）。
    static func repaymentPromiseStripped(_ text: String, remainder: String) -> String {
        let said = kind(for: remainder)
        guard said == .loan || said == .reimbursable else { return text }
        var out = text
        for pattern in repaymentPromiseFuturePatterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            out = regex.stringByReplacingMatches(in: out, range: NSRange(location: 0, length: (out as NSString).length),
                                                 withTemplate: "")
        }
        return out
    }

    /// 描述商品/运费的退货词不表示钱退回；原交易退款动词保留不剪。
    static let refundDescriptorPatterns: [String] = [
        #"(?i)\b(?:non[- ]?)?refundable\b|\bmoney[- ]back\s+guarantee\b|\breturn\s+(?:postage|shipping|label|fee)\b"#,
        #"不[可能]退(?:款|货)?的|不退款的|(?:寄)?退货的?(?:快递费|邮费|运费)|退货运费险"#,
        #"(?i)\b(?:frais|étiquette|etiquette)\s+de\s+retour\b|\bgarantie\s+(?:de\s+)?remboursement\b"#,
        #"(?i)\b(?:rücksendekosten|ruecksendekosten|rückporto|rueckporto|rücksendeetikett|ruecksendeetikett)\b|\bgeld[- ]zurück[- ]garantie\b"#,
        #"(?i)\b(?:etiqueta|gastos|coste)\s+de\s+devoluci[oó]n\b|\bgarant[ií]a\s+de\s+devoluci[oó]n\b"#,
        #"(?i)\b(?:etiqueta|custos?|portes)\s+de\s+devolu[çc][aã]o\b|\bgarantia\s+de\s+devolu[çc][aã]o\b"#,
    ]

    /// ⭐ v27（2026-10-31，盲写 dev 集 `scripts/ailab/audit-corpus/refund-blind-dev-20261031.json` 的支出同形句）：再剪三族**商品 / 付款方式名** ——
    ///  ① 退款**保障**这件商品（spA-en-06「Added refund protection to the gig tickets for £6.50」v26 被 `refund` 拒成退款）；
    ///  ② 货到付款（西葡 `contra reembolso`、法 `contre remboursement`：spA-es-03 / spA-pt-05「Pagué / Paguei 35 € contra reembolso …」v26 拒成退款）；
    ///  ③ 退货时**自己寄回去**的运费（spA-zh-06「退货寄回去的运费自己出的，12 元」v26 被「退货」拒成退款；上面那条只认「退货的运费」紧挨着）。
    /// ⚠️⚠️ 这是本轮**唯一**一处「拒绝 → 草稿」的改动，所以两道闸，缺一道这一张表就⛔ 不剪、照 v26 拒退款：
    ///  · **句里说了这一笔是我付的 / 买的**（`refundDescriptorSpendEvidencePatterns`：付了 / 花了 / 自己出 · paid / bought / for £6.50 · payé / pour 12 € ·
    ///    bezahlt / für 4 € · pagué / por 35 € · paguei / por 35 €）—— 只有一个描述词加一个数的句子（「Envío contra reembolso, 6 €」）照 v26 拒，宁可误拒；
    ///  · **句里没有改账 / 删账指令**（`refundDescriptorCommandPatterns`）。
    ///    病例（2026-10-31 本机零模型）：路由那头没有单数删除标记（new-findings NF-v27-1），删 / 改账句本来就落记账 ——「borra el gasto contra reembolso de 35 €」
    ///    「quítalo, el pedido contra reembolso de 35 €」「Ese pedido contra reembolso de 35 €, fuera」只要剪了描述词就成了一张 35 的**新支出**草稿（v26 是退款拒绝）。
    ///    指令表一换说法就漏（fuera / sobra 这种连动词都不是），所以付款证据那道才是主闸：说了「我付了」的句子，草稿上的数就是用户说自己付的那个数。
    ///    ⛔ 只剪这几个名词短语本身；同句别处的退款说法（「Got a £6.50 refund for the refund protection」的 refund）照旧拒。
    static let refundDescriptorPatternsV27: [String] = [
        #"(?i)\brefund\s+(?:protection|insurance|cover|guarantee|plan|option)\b"#,
        #"(?:寄)?退货(?:时)?(?:寄回去?|寄出去?|寄走|退回去)的?(?:快递费|邮费|运费)|退款保障|退票险"#,
        #"(?i)\bcontre[- ]remboursement\b|\b(?:assurance|protection|option)\s+(?:de\s+)?remboursement\b"#,
        #"(?i)\br(?:ü|ue)ckerstattungs(?:schutz|versicherung|garantie|option)\b"#,
        #"(?i)\bcontra\s*-?\s*reembolso\b|\b(?:protecci[oó]n|seguro|garant[ií]a)\s+de\s+reembolso\b"#,
        #"(?i)\b(?:prote[çc][ãa]o|seguro|garantia)\s+de\s+reembolso\b"#,
    ]

    /// 改账 / 删账指令（六语，只给 `refundDescriptorPatternsV27` 那道闸用）：句里有它们 ⇒ v27 新增的描述词⛔ 不剪（碑在那张表上）。
    /// ⚠️ 失败方向只有一个：多认 = 那句照 v26 拒退款（零写入）；漏认 = 一句改 / 删账指令可能被读成新支出（NF-v27-1 的路由缺口）⇒ 宁可多认。
    ///    所以除了动词表，再收三种**结构**：西语带重音的代词粘连祈使（quítalo / bórralo / cámbiala …）、葡语连字符代词（apaga-o / remove-a …）、
    ///    法语连字符代词（supprime-la / efface-le …）—— 2026-10-31 本机零模型实测：「quítalo, el pedido contra reembolso de 35 €」「suprímelo: envío contra
    ///    reembolso de 6 €」在只有动词表时落成 35 / 6 的新支出草稿（v26 是退款拒绝）。代价：「película」「Ángela」这类重音词尾也会让描述词不剪（照 v26 拒）。
    static let refundDescriptorCommandPatterns: [String] = [
        #"删|去掉|改成|改为|换成|改一下|标成|标记|那笔|这笔|上一笔|撤销|作废|不要了"#,
        #"\b(?:delete|remove|change|correct|edit|mark|undo|cancel|scrap|drop|wipe|erase|bin|that\s+entry|this\s+entry|the\s+entry|should\s+be|instead|make\s+it|set\s+it\s+to|get\s+rid\s+of)\b"#,
        #"\b(?:supprime[rz]?|efface[rz]?|enl[èe]ve[rz]?|corrige[rz]?|modifie[rz]?|change[rz]?|marque[rz]?|annule[rz]?|retire[rz]?|cette\s+d[ée]pense|cette\s+transaction)\b|\b\p{L}+-(?:le|la|les|moi|lui)\b"#,
        #"\b(?:l(?:ö|oe)sch\p{L}*|entfern\p{L}*|(?:ä|ae)nder\p{L}*|korrigier\p{L}*|markier\p{L}*|stornier\p{L}*|streich\p{L}*|diese\s+buchung|diesen\s+eintrag)\b"#,
        #"\b(?:borra[rl]?|elimina[rl]?|quita[rl]?|cambia[rl]?|corrige|modifica[rl]?|marca[rl]?|cancela[rl]?|ese\s+gasto|este\s+gasto|ese\s+movimiento)\b|\b\p{L}*[áéíóú]\p{L}*(?:lo|la|los|las|le|les)\b"#,
        #"\b(?:apaga[rl]?|elimina[rl]?|remove[rl]?|muda[rl]?|altera[rl]?|corrige|marca[rl]?|cancela[rl]?|essa\s+despesa|esta\s+despesa|esse\s+lan[çc]amento)\b|\b\p{L}+-(?:o|a|os|as|lo|la|los|las)\b"#,
    ]

    /// 「这一笔是我付的 / 买的」的说法（六语，只给 `refundDescriptorPatternsV27` 的主闸用，碑在那张表上）：付款 / 购买动词，或「for / pour / für / por + 金额」的价格框架。
    static let refundDescriptorSpendEvidencePatterns: [String] = [
        #"付了|花了|买了|交了|支付了|付款了|自己出|自己付|我出的|垫了|花掉"#,
        #"\b(?:paid|pay|spent|bought|purchased|added|cost|costs)\b|\bfor\s+(?:£|\$|€|¥)?\s*\d"#,
        #"\b(?:pay[ée]e?s?|achet[ée]e?s?|d[ée]pens[ée]e?s?|r[ée]gl[ée]e?s?|co[ûu]t[ée])\b|\bpour\s+\d"#,
        #"\b(?:bezahlt|gezahlt|gekauft|ausgegeben|gekostet)\b|\bf(?:ü|ue)r\s+\d"#,
        #"\b(?:pagu[ée]|pagado|compr[ée]|comprado|gast[ée]|gastado|cost[óo])\b|\bpor\s+\d"#,
        #"\b(?:paguei|pago|comprei|comprado|gastei|gasto|custou)\b|\bpor\s+\d"#,
    ]

    /// 剪掉退款**描述词**之后的原句（`refusal(for:)` 与 v27 路由接手共用同一份；碑在 `refundDescriptorPatterns` / `refundDescriptorPatternsV27`）。
    static func refundDescriptorsStripped(_ text: String) -> String {
        var out = refundDescriptorsStrippedV26(text)
        guard refundDescriptorSpendEvidencePatterns.contains(where: { AssistantRouterRules.icuHit($0, text) }),
              !refundDescriptorCommandPatterns.contains(where: { AssistantRouterRules.icuHit($0, text) }) else { return out }
        for pattern in refundDescriptorPatternsV27 {
            out = out.icuReplacingOccurrences(of: pattern, with: " ", options: .regularExpression)
        }
        return out
    }

    /// 只剪 v26 那张表（`refundDescriptorPatterns`）—— `refundDescriptorsStripped` 的第一段，v28 的 D 闸拿它当对照（碑在 `refundDescriptorStripAloneLiftsRefusal`）。
    static func refundDescriptorsStrippedV26(_ text: String) -> String {
        var out = text
        for pattern in refundDescriptorPatterns {
            out = out.icuReplacingOccurrences(of: pattern, with: " ", options: .regularExpression)
        }
        return out
    }

    /// ⭐ v28 范围 D（2026-10-31，独立验证否决 v27 的那一处）：**只靠剪掉 v27 那张描述词表、才从退款拒绝变成草稿**的句子 ⇒ 只问一句，⛔ 不起可确认草稿。
    /// 病例（验证单元自写的对抗句，`finance-backups/round2-raw/assistant-2/dev-from-v27-validation-20261031/`）：26 句在 v26 拒退款、
    /// v27 落成**可确认草稿**，没有一句是真支出 —— 23 句是带描述词的删 / 改账指令（「Pagué 35 € contra reembolso, eso fuera」「Paid £6.50 for refund protection,
    /// never mind that」「退票险付了 20 元，作废」：fuera / never mind / 作废 连动词都不是，指令表永远列不全），3 句是钱进来（「买了退款保障，赔给我 50 块」
    /// 「Bought refund protection, it covered £90 …」：付 / 买的是保障，金额却是赔付）。
    /// ⇒ 裁定（主会话转达，硬规则）：描述词剪除**单独**不许产出可确认草稿；剪除是唯一把拒绝变成草稿的那一步时落 unclear
    /// （与 v27 方向读不出那一档同一个 chips 机制：挂在 `nonTransactionAmountNeedsClarification` 上）。
    /// 代价（如实、已被裁定接受）：v27 救回的 set A 四句支出（退款保障 / 货到付款 ×2 / 自己寄回的运费）从可确认草稿变成问一句 —— 仍好过 v26 的退款拒绝。
    /// ⛔ 不放宽描述词表本身；`refusal(for:)` 的判据一个字没动（只把正文那一段抽成 `refusal(ofBody:)` 供这里对照）。
    static func refundDescriptorStripAloneLiftsRefusal(_ utterance: String) -> Bool {
        let body = notePrior(utterance).remainder
        let lowered = body.lowercased()
        // 子串预检：v27 那张表的每一条都带着这几个词干之一（没有它们 v27 表剪不到任何东西）。
        guard ["refund", "退", "rembours", "erstattung", "reembolso"].contains(where: { lowered.contains($0) }) else { return false }
        let v26View = refundDescriptorsStrippedV26(body)
        let v27View = refundDescriptorsStripped(body)
        guard v27View != v26View else { return false }
        return refusal(ofBody: v27View) == nil && refusal(ofBody: v26View) == .refund
    }

    /// 金额两侧只允许已有币种包装；不能把开放宾语或另一个消费谓词吞进收款关系。
    static let refundMoneyWrapperPattern: String = {
        let aliases = CurrencyMarks.unambiguous.map(\.mark)
            + Array(LedgerQueryRules.currencyMentions.keys)
            + LedgerQueryRules.currencyMentions.values.flatMap { $0 }
        return "(?:" + Set(aliases).sorted { $0.count == $1.count ? $0 < $1 : $0.count > $1.count }
            .map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|") + ")"
    }()

    static let englishRefundReceiptPattern = #"\b(?:got|received|gave\s+me|paid\s+me|sent\s+me|credited|repaid\s+me|returned\s+to\s+me)\b"#

    /// ⭐ v26（2026-10-30）：**收回来的钱本身**的名词（闭集）。它跟在金额后面（「the £60 deposit came back」
    /// 「got my £100 deposit back」）、或与单元尾巴上的金额同位（「my deposit was returned, £60」）时，
    /// back / came back / 被退回修饰的仍是这笔钱 ⇒ 仍是退款（在案裁定 P-02：拒退款、指路表单的退款开关），
    /// ⛔ 不是一张同额支出草稿。病例：c8ab99fa 把英文收回形状收紧成「金额紧挨 back」之后，公开 `p02-en-07`
    /// 「the £60 deposit came back」落成可确认 GBP 60、`p02-en-13`「got my £100 deposit back from the landlord」
    /// 落成 unclear（v24 `2f7009d6` 两句都按退款拒绝）。
    /// ⛔ 物品 / 服务 / 交通 / 地点一个不收（car / massage / taxi / ticket / gym）—— 「got my car back from the garage」
    /// 「got a taxi back, £15」是取回东西或回程消费；⛔ `cash` 不收（cash back = 收银台取现，不是退款）；
    /// ⛔ `change` / `difference` 不收（找零归 `nonTransactionAmountNeedsClarification` 的澄清裁定，不推算实付）；
    /// ⛔ `price` / `cost` 不收（「the cost came back at £30」是「结果是 £30」）。
    static let englishRefundMoneyNouns: [String] = [
        "deposit", "deposits", "bond", "money", "refund", "refunds", "payment", "payments", "fare", "fares",
        "fee", "fees", "charge", "charges", "overcharge", "overcharges", "overpayment", "overpayments",
        "rent", "tax", "vat", "excess", "premium", "premiums", "postage",
    ]

    /// 钱名词短语：至多两个修饰词（security deposit / delivery charge / train fare）+ 闭集名词。
    /// 修饰词⛔ 是冠词、物主词或收回关系里的功能词 —— 「got a fare back to Leeds」的 a 不能被吞成修饰语
    /// （那是新买的回程票），came / back / was 也不能。
    static let englishRefundMoneyNounPhrase: String = {
        let function = "back|came|come|went|was|were|is|are|been|being|got|get|has|have|had|of|to|from|in|on|at|for"
            + "|a|an|the|my|our|his|her|their|your|this|that|and|or|but|i|we|it"
        let modifier = #"(?:(?!(?:"# + function + #")\b)[\p{L}'-]+\s+){0,2}"#
        return modifier + "(?:" + englishRefundMoneyNouns.joined(separator: "|") + #")\b"#
    }()

    /// 「退回到 + 别人」（to the tenant / to my tenant）是我退给别人，⛔ 不算收回；to me / to my card · account · bank 照旧算。
    static let englishRefundToOtherGuard =
        #"(?!\s+to\s+(?!(?:me|us)\b|(?:my|our)\s+(?:[\p{L}'-]+\s+)?(?:card|account|bank|wallet|balance|paypal)\b))"#

    /// 被动退回（the £60 deposit was returned / the £12 overcharge was credited back）。
    /// 「returned to + 别人」是我退给别人（房东退押金给租客），⛔ 不算收回。
    static let englishRefundPassivePattern =
        #"(?:(?:was|were|is|are|has\s+been|have\s+been|had\s+been|got|gets|been|being)\s+)?(?:returned|refunded|reimbursed|reversed|credited(?:\s+back)?)\b"#
        + englishRefundToOtherGuard

    /// 钱名词自己回来；「came back at £30 / came back to be / came back higher」是「结果是」，⛔ 不是钱回来。
    static let englishRefundComeBackPattern =
        #"(?:came|went|has\s+come|have\s+come|had\s+come)\s+back\b(?!\s+(?:at|to\s+be|higher|lower|cheaper|dearer)\b)"#

    /// 钱名词前面的限定成分（全部可省）：all / half (of) + the / my / our … + full / whole / entire
    /// （got back the full £100 deposit / got half my deposit back）。⛔ 不收 a / an（碑在 `englishRefundMoneyNounPhrase`）。
    static let englishRefundMoneyDeterminer =
        #"(?:(?:all|half|most|some|part)\s+(?:of\s+)?)?(?:(?:the|my|our|his|her|their|your)\s+)?(?:(?:full|whole|entire)\s+)?"#

    /// v26 的钱名词形状与澄清，每一条正则都至少含下面一个词（back / came back / 被动退回）。
    /// 先做一次子串预检、省掉逐条编译（`icuHit` 每次现编译）—— 行为恒等，只是快。
    static let englishReturnWords = ["back", "returned", "refunded", "reimbursed", "reversed", "credited"]

    static func mentionsEnglishReturnWord(_ text: String) -> Bool {
        let lower = text.lowercased()
        return englishReturnWords.contains { lower.contains($0) }
    }

    /// 钱名词作主语 / 宾语的收回关系（不看金额位置）。两个读者：`moneyNounRefundShape` ②（金额是单元尾巴 ⇒ 退款）、
    /// `comeBackMoneyNeedsClarification` ①（关系在场、金额不在闭合位置 ⇒ 只澄清）。
    static let englishMoneyNounRefundRelations: [String] = {
        let determiner = englishRefundMoneyDeterminer
        let noun = englishRefundMoneyNounPhrase
        return [
            // got my deposit back / gave me my deposit back（⛔ back in / as change）
            englishRefundReceiptPattern + #"\s+"# + determiner + noun + #"\s+back\b(?!\s+(?:in|as)\s+change\b)"#,
            // got back my deposit
            englishRefundReceiptPattern + #"\s+back\s+"# + determiner + noun,
            // the deposit came back
            #"\b"# + noun + #"\s+"# + englishRefundComeBackPattern,
            // my deposit was returned
            #"\b"# + noun + #"\s+"# + englishRefundPassivePattern,
            // the hotel returned my deposit
            #"\breturned\s+(?:me\s+)?(?:my|our)\s+"# + noun,
            // 无动词的名词短语起头：deposit back from the letting agent（同公开 p02-en-08「money back from Ryanair, £45」的形状）。
            // 只收押金 / 保证金 / 多付这几个没有第二种读法的词 ——「fare back home, £12」是回程车费，⛔ 不收 fare / fee / charge；
            // 修饰词也是闭集（「paid the deposit back to the tenant」的 paid / the 不能被当成修饰语吞进来）；
            // back 后面只许句读、金额或介词 / 时间词 —— 后面跟名词时 back 是修饰语（同 back massages）。
            #"^\s*"# + determiner + #"(?:(?:security|holding|damage|tenancy|rental|hotel|holiday|booking|flat|house|room|venue|car|key|cleaning|pet)\s+){0,2}(?:deposits?|bond|overpayments?|overcharges?)\s+back\b(?!\s+(?:in|as)\s+change\b)"#
                + #"(?=\s*(?:$|[,.;:!?£$€\d]|(?:from|to|on|onto|into|in|today|yesterday|after|at|by|via|for|finally|already|now)\b))"#,
        ]
    }()

    /// back 与收回金额必须相邻成词组；前置金额和后置金额都保留，地方/物品不作钱。
    /// v26：金额与收回关系之间只多一个闭集钱名词短语、或金额与钱名词的收回关系同位，仍是同一笔钱（`moneyNounRefundShape`）。
    static func englishIncomingRefundShape(_ unit: String) -> Bool {
        let receipt = englishRefundReceiptPattern
        let article = #"(?:(?:the|a|an|my|our)\s+)?"#
        let wrapper = "(?:" + refundMoneyWrapperPattern + #"\s*)?"#
        let ns = unit as NSString
        return incomeMoneySpans(in: unit).contains { money in
            let before = ns.substring(to: money.range.location)
            let after = ns.substring(from: NSMaxRange(money.range))
            let suffix = #"^\s*"# + wrapper
            // got £… back / got back £…：金额之外只能夹冠词、空白和币种。
            if AssistantRouterRules.icuHit(receipt + #"\s*"# + article + wrapper + "$", before),
               AssistantRouterRules.icuHit(suffix + #"back\b(?!\s+(?:in|as)\s+change\b)"#, after) { return true }
            if AssistantRouterRules.icuHit(receipt + #"\s+back\s+"# + article + wrapper + "$", before) { return true }
            if AssistantRouterRules.icuHit(suffix + #"(?:came|went)\s+back\b"#, after) { return true }
            return moneyNounRefundShape(before: before, after: after)
        }
    }

    /// v26 的两种钱名词形状（碑在 `englishRefundMoneyNouns`）。`before` / `after` 是同一个带钱单元在金额两侧的原文。
    ///  ① 钱名词紧跟金额：got my £100 deposit back / got £60 of my deposit back / the £60 deposit came back /
    ///     the £12 overcharge was credited back / the hotel returned my £80 deposit；
    ///  ①' 金额是钱名词的 of 补语：got my deposit of £100 back / my deposit of £100 was returned；
    ///  ② 金额是单元尾巴（同位语或句末金额），前面是钱名词的收回关系：my deposit was returned, £60 /
    ///     got my deposit back, £100 / the deposit came back £60。关系与金额之间出现付款或扣款说法
    ///     （paid / minus / deducted / kept …）⛔ 不算 —— 那个数不是收回来的钱（交给 `comeBackMoneyNeedsClarification` 澄清）。
    static func moneyNounRefundShape(before: String, after: String) -> Bool {
        guard mentionsEnglishReturnWord(before + " " + after) else { return false }
        let wrapper = "(?:" + refundMoneyWrapperPattern + #"\s*)?"#
        let determiner = englishRefundMoneyDeterminer
        let noun = englishRefundMoneyNounPhrase
        let back = #"back\b(?!\s+(?:in|as)\s+change\b)"#
        let moneyPhrase = #"^\s*"# + wrapper + #"(?:of\s+(?:the|my|our|his|her|their|your)\s+)?"# + noun + #"\s+"#
        // ⓪ got back the full £100 / got back all £60：收款动词 + back + 限定成分 + 金额（既有紧邻形状只认冠词）。
        if AssistantRouterRules.icuHit(englishRefundReceiptPattern + #"\s+back\s+"# + determiner + wrapper + "$", before) { return true }
        // ① 收款动词 + 限定成分（⛔ a / an：「got a £24 fare back to Leeds」是新买的回程票）+ 金额 + [钱名词] + back。
        if AssistantRouterRules.icuHit(englishRefundReceiptPattern + #"\s+"# + determiner + wrapper + "$", before),
           AssistantRouterRules.icuHit(#"^\s*"# + wrapper + #"(?:(?:of\s+(?:the|my|our|his|her|their|your)\s+)?"# + noun + #"\s+)?"# + back, after) { return true }
        if AssistantRouterRules.icuHit(moneyPhrase + englishRefundComeBackPattern, after) { return true }
        if AssistantRouterRules.icuHit(moneyPhrase + englishRefundPassivePattern, after) { return true }
        if AssistantRouterRules.icuHit(#"\breturned\s+(?:me\s+)?(?:my|our)\s+(?:(?:full|whole|entire)\s+)?"# + wrapper + "$", before),
           AssistantRouterRules.icuHit(#"^\s*"# + wrapper + noun, after) { return true }
        // ①' 金额是钱名词的 of 补语：got my deposit of £100 back / my deposit of £100 was returned / the deposit of £60 came back。
        let nounOf = noun + #"\s+of\s+"# + wrapper + "$"
        if AssistantRouterRules.icuHit(englishRefundReceiptPattern + #"\s+"# + determiner + nounOf, before),
           AssistantRouterRules.icuHit(#"^\s*"# + wrapper + back, after) { return true }
        if AssistantRouterRules.icuHit(#"\b"# + nounOf, before),
           AssistantRouterRules.icuHit(#"^\s*"# + wrapper + "(?:" + englishRefundComeBackPattern + "|" + englishRefundPassivePattern + ")", after) { return true }
        // ② 金额是单元尾巴：后面只许币种与 total / net 这类修饰。
        let tail = #"^\s*"# + wrapper + #"(?:(?:net|gross|total|in\s+total|exactly|only|flat|in\s+full)\s*)*[.!?]*\s*$"#
        guard AssistantRouterRules.icuHit(tail, after) else { return false }
        let blocked = #"\b(?:paid|pay|paying|spent|spend|cost|costs|charged|bought|minus|less|deducted|kept|withheld|owe|owed|but|except)\b"#
        return englishMoneyNounRefundRelations.contains { relation in
            guard let hit = before.icuRange(of: relation, options: [.regularExpression, .caseInsensitive]) else { return false }
            return !AssistantRouterRules.icuHit(blocked, String(before[hit.upperBound...]))
        }
    }

    /// v26：收回关系在这个带钱单元里、但金额不在闭合位置时只澄清 —— ⛔ 不落成支出草稿，也⛔ 不扩大退款判定：
    ///  ① 钱名词的收回关系（got my bond back £400 after 3 weeks / got my deposit back minus £100）；
    ///  ①' 主动 returned + 不带物主词的钱名词（the landlord returned the deposit, £100）—— 谁退给谁读不出；
    ///  ② 金额在前、至多隔三个词就是 came / went back（the £200 sofa went back to IKEA / paid the £60 deposit which came back）
    ///     —— 退回去的物品或钱，方向不明；
    ///  ③ 单元以限定词或代词起头的主语自己回来、金额在后（the sofa went back to IKEA, £200 / it came back, £60）。
    ///     ⛔ 主语是 I / we 或省略主语不算（「went back to Tesco for milk, £3」「I came back by taxi, £15」是我回去 / 回程消费）。
    ///  ②③ 的 came back 不含「came back at £30 / to be」（「结果是」，同 `englishRefundComeBackPattern`）。
    /// 失败方向：判多 = 一句回程消费问一句（v24 起这些句子都被按退款拒绝，零写入）；判漏 = 回到 44a3d026 的落点。
    /// 在案代价（2026-10-30 本机 `--no-model` 实测）：「my mum came back from Spain, £40」由 44 的可确认 40 变成 unclear（v24 是退款拒绝）。
    static func comeBackMoneyNeedsClarification(_ unit: String) -> Bool {
        guard mentionsEnglishReturnWord(unit) else { return false }
        if englishMoneyNounRefundRelations.contains(where: { AssistantRouterRules.icuHit($0, unit) }) { return true }
        // ①' 主动的 returned + 不带物主词的钱名词（the landlord returned the deposit, £100）：谁退给谁读不出 ——
        //    「I returned the deposit, £500」可能是房东退押金给租客。⛔ 不当退款，也⛔ 不放成支出；「returned … to + 别人」不算。
        let noun = englishRefundMoneyNounPhrase
        if AssistantRouterRules.icuHit(#"\breturned\s+(?:(?:the|a|an|this|that)\s+)?(?:\S*\d\S*\s+)?"# + noun + englishRefundToOtherGuard, unit) { return true }
        let wrapper = "(?:" + refundMoneyWrapperPattern + #"\s*)?"#
        let ns = unit as NSString
        let spans = incomeMoneySpans(in: unit)
        let comeBack = englishRefundComeBackPattern
        if spans.contains(where: { money in
            let after = ns.substring(from: NSMaxRange(money.range))
            return AssistantRouterRules.icuHit(#"^\s*"# + wrapper + #"(?:[\p{L}'-]+\s+){0,3}"# + comeBack, after)
        }) { return true }
        let subject = #"^\s*(?:the|my|our|his|her|their|your|this|that|these|those|it|they)\b(?:\s+(?!(?:i|we)\b)[\p{L}'-]+){0,3}\s+"# + comeBack
        guard let hit = unit.icuRange(of: subject, options: [.regularExpression, .caseInsensitive]) else { return false }
        let end = NSMaxRange(NSRange(hit, in: unit))
        return spans.contains { $0.range.location >= end }
    }

    /// 旧收款形状里确有金额、但不是闭合收回词组时只澄清，不能因修同形词而放行新支出。
    static func backMoneyDirectionNeedsClarification(_ utterance: String) -> Bool {
        let pattern = englishRefundReceiptPattern + #".{0,60}\bback\b"#
        let postBackPattern = englishRefundReceiptPattern + #"\s+back\s+"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let postBack = try? NSRegularExpression(pattern: postBackPattern, options: [.caseInsensitive]),
              let amountOnly = incomeUnitAmountOnlyRegex else { return false }
        return incomeMoneyUnits(spacedNormalize(utterance)).contains { unit in
            guard !englishIncomingRefundShape(unit) else { return false }
            let ns = unit as NSString
            // back 后只剩带修饰的金额时，复用已有金额片段判据；不借地点或按摩名词认退款。
            let postBackMoney = postBack.matches(in: unit, range: NSRange(unit.startIndex..., in: unit)).contains { hit in
                let tail = ns.substring(from: NSMaxRange(hit.range))
                return amountOnly.firstMatch(in: tail, range: NSRange(tail.startIndex..., in: tail)) != nil
            }
            if postBackMoney { return true }
            let money = incomeMoneySpans(in: unit).map(\.range)
            if regex.matches(in: unit, range: NSRange(unit.startIndex..., in: unit)).contains(where: { hit in
                money.contains { NSIntersectionRange($0, hit.range).length > 0 }
            }) { return true }
            return comeBackMoneyNeedsClarification(unit)
        }
    }

    /// 数字插在退款动词与 back 中间仍是退款；找零是付款的组成部分，最终实付另问。
    static func incomingRefundShape(_ text: String) -> Bool {
        let patterns = [
            #"(?:退给我|退费|原路返还|学费返还|返还到|退到(?:我|原))"#,
            #"\b(?:r[ée]cup[ée]r[ée]|r[ée]cup[èe]re|rembours[ée]e?)\b"#,
            #"\b(?:erstattet|r[üu]ckerstattet|zur[üu]ckbekommen|zur(?:ü|ue)ck(?:überwiesen|ueberwiesen|gezahlt|gesendet))\b"#,
            #"\b(?:reembols[oó]|reembolso|recuper[ée]|me\s+devolvi[oó])\b"#,
            #"\b(?:reembolsou|reembolso|recuperei|devolveu)\b"#,
        ]
        return incomeMoneyUnits(spacedNormalize(text)).contains { unit in
            englishIncomingRefundShape(unit) || patterns.contains { AssistantRouterRules.icuHit($0, unit) }
        }
    }

    // MARK: 4.1c v27 钱回到我手里（2026-10-31）

    /// ⭐⭐ **v27（2026-10-31）：钱回到用户手里，六语按形状认** —— assistant-2 的范围裁定逐字是「进来的钱永远不能变成一张支出草稿」；
    /// 在案裁定 P-02：明确的退款句拒退款（`refusal: refund`，话术指路表单的退款开关），方向真读不出 ⇒ 问一句；⛔ 两种都不是同额支出草稿。
    /// 病例：盲写 dev 集 `scripts/ailab/audit-corpus/refund-blind-dev-20261031.json`（写的人没读过词表 / 源码 / 语料；六语 72 句退款 + 36 句支出同形）
    /// 在 v26 `2d842186` 上零模型实跑，退款句 13 句落成**可确认的同额支出草稿**、另 13 句落改动词 / 配置 / chips / 收入拒绝；
    /// 加上 v26 README §6 自己点名、三版（v24 / 44a3d026 / v26）都写入的「Ryanair sent £45 back」「John Lewis put £30 back on my card」
    /// 「the £60 deposit is back in my account」「paid the £60 deposit, it came back」。逐句表与改后实测在
    /// `docs/validation/release-followup-2026-10-11/round2-2026-10-18/assistant-2/v27-money-back-20261031/README.md`。
    /// ⇒ 按**形状族**收（⛔ 不按句子收），四个读者：
    ///  ① `moneyBackRefundShape`（记账那一跳的拒绝，Siri 那一路同一个函数）：带钱单元里自己闭合的「钱回来了」（`moneyBackUnitPatterns` + 英文寄回 / 无动词 back 两条）；
    ///     「记回 / 入账」类动词（不带 back）要同句有退款线索（`moneyCreditedPatterns` × `refundContextCuePatterns`）；
    ///     钱在一个单元、「它回来了」在另一个单元，且钱那个单元说的是一笔钱（押金 / 付款 / 多扣，`moneyBackEventPatterns` × `refundMoneyNounPatterns`）。
    ///  ② `moneyBackDirectionNeedsClarification`（只问一句）：同样的形状但方向读不出 —— 「I put £30 back on my card」（我放回去的，可能是充值）、
    ///     「£30 back from the airport」（没有退款线索）、「£950 landed in my account」（钱进来了，退款还是收入读不出）、「paid £60 for the parcel, it came back」
    ///     （回来的可能是包裹）。⚠️ 只在记账那一跳**本来会起草稿**时出手（`refusal(for:) == nil`），已有的收入 / 退款拒绝一个不动。
    ///  ③ `moneyBackFactNeedsLogRoute`（路由第一跳，读者是 `AssistantRouterRules.moneyBackRescuesLogRoute`：只在 `decideWithEvidence` 的先验落改 / 配 / 空时接手，
    ///     `prior(_:)` 本身不动）：上面这些钱回来的句子被改动词标记（「me ha devuelto」「zurückbekommen」「m'a remboursé」
    ///     「刚刚」）或配置标记（「取消」）抢走时，送回记账那一跳去拒退款。四道闸：记账那一跳确实会拒退款、有收回的形状、有退款线索、
    ///     ⛔ 没有借贷 / 欠款 / 只…了（报销差额）/ 报销 / 改账指令 / 问句 —— 门 A 还款「Paul hat mir die 300 zurückgezahlt」
    ///     「Paul me ha devuelto los 300 que me debía」与报销差额「solo me han devuelto 30」照旧落改动词（`WaveFourCoverageTests` 的门面句）。
    ///  ④ 退款描述词（`refundDescriptorPatternsV27`）：退款保障 / 货到付款 / 自己寄回去的运费是商品与付款方式的名字，⛔ 不是一次退款。
    /// 失败方向：判多 = 一句支出被拒成退款或问一句（零写入）；判漏 = 回到 v26 的落点。
    /// ①② 只会把草稿变成拒绝 / 不可确认，③ 只在记账那一跳一定会拒退款时才改路由 ⇒ 这三处⛔ 不新开写入路径；
    /// 本轮**唯一**的「拒绝 → 草稿」是 ④，句里带改账 / 删账指令时它⛔ 不剪（碑在 `refundDescriptorPatternsV27`）。
    static let moneyBackStems: [String] = [
        "back", "rembours", "recrédit", "recredit", "restitu", "rendu", "revenu", "retourn", "crédit", "credit", "arriv", "tomb",
        "zurück", "zurueck", "rückgebucht", "rueckgebucht", "gutgeschrieben", "wieder", "kaution", "pfand", "eingegangen",
        "devuelt", "devolv", "reembols", "reintegr", "vuelta", "vuelto", "abonad", "abonaron", "abonó", "abono", "ingresad", "ingresaron",
        "ingresó", "entrado", "llegado", "volta", "estorn", "creditad", "creditaram", "caiu", "caíram", "entrou", "entraram",
        "landed", "arrived", "came", "went", "showed up", "turned up", "returned", "refunded",
        "erstatt", "recuper", "récupér", "退", "原路", "返还",
    ]

    static func mentionsMoneyBackStem(_ text: String) -> Bool {
        let lower = text.lowercased()
        return moneyBackStems.contains { lower.contains($0) }
    }

    /// 卡 / 账户这一类**收钱的地方**（英文；四语的写在各自那条形状里）。
    /// ⛔ 储蓄那几个（savings / ISA / pot）不算 ——「£500 went into my savings account」是存钱（v26 落 savingsDeposit 草稿），⛔ 不是钱回来。
    static let englishMoneyDestination =
        #"(?:my|our|the)\s+(?:(?!(?:savings?|isa|pot|piggy)\b)[\p{L}'-]+\s+){0,2}?(?:card|account|bank|balance|wallet|paypal|monzo|revolut|starling|amex|visa|mastercard|maestro)\b"#

    /// ① 带钱单元里**自己闭合**的「钱回来了」（⇒ 退款，不再要别的线索）。每条只在带钱的单元里认（`moneyBackRefundShape`）。
    ///  · 中：原路退回 / 退回来 / 退到我卡上 / 退了我 + 数；
    ///  · 英：钱（或钱名词）回到卡 / 账户上 —— the £60 deposit is back in my account / it's back on my card；
    ///  · 法：复数分词 remboursés（单数在 `incomingRefundShape`）、recrédité、m'a restitué、m'a rendu + 钱名词（⛔ 光杆「m'a rendu 20 €」与找零同形，v26 NF-7）、
    ///    钱名词 + a été rendu / restitué、sont revenus sur mon compte；
    ///  · 德：zurückgebucht、zurück bekommen / erhalten（分写）、zurückerhalten、ist / sind wieder auf der Karte · dem Konto、wieder gutgeschrieben、
    ///    Kaution / Pfand … zurück（⛔ 后面是 an / für + 人：那是我退给别人）；
    ///  · 西：me ha(n) devuelto / reembolsado、me devolvieron / reembolsaron、被动 fue devuelto、recibí de vuelta、de vuelta en la tarjeta、
    ///    me han abonado … en la tarjeta（记回卡上）；
    ///  · 葡：devolveram(-me) / me devolveram / devolveu-me、reembolsaram-me / fui reembolsado、estorno / estornaram、recebi de volta、
    ///    de volta no cartão、voltaram para a conta、foram-me creditados … no cartão。
    static let moneyBackUnitPatterns: [String] = [
        #"原路(?:退回|返回|退还|返还|退)|退回(?:来|到|给我|至)|退(?:回|到)(?:到)?(?:我的?)?(?:支付宝|微信|余额|零钱|银行卡|信用卡|储蓄卡|卡里|卡上|账户|原账户|原卡)|退(?:了|给|还)我\s*(?:了\s*)?[0-9一二两三四五六七八九十百千万零〇¥￥]"#,
        #"\b(?:is|are|was|were|'s|has\s+gone|have\s+gone|went|came|has\s+come|have\s+come|has\s+landed|landed|been\s+put|got\s+put)\s+(?:(?:now|finally|already|just|all|safely)\s+)*back\s+(?:in|into|on|onto|to)\s+"# + englishMoneyDestination,
        #"\brembours[ée]e?s\b|\brecr[ée]dit[ée]e?s?\b"#,
        #"\b(?:m'|nous\s+)(?:a|ont|avait|avaient)\s+(?:(?:enfin|finalement|déjà|deja|bien|vite|aussitôt|aussitot|intégralement|integralement|tout)\s+)?restitu[ée]e?s?\b"#,
        #"\b(?:m'|nous\s+)(?:a|ont|avait|avaient)\s+(?:(?:enfin|finalement|déjà|deja|bien|vite|aussitôt|aussitot|intégralement|integralement|tout)\s+)?rendu(?:e|s|es)?\s+(?:(?:ma|mon|mes|notre|nos|la|le|les)\s+|l')(?:caution|dépôt|depot|argent|acompte|arrhes|avance|trop-perçu|trop-percu|trop\s+perçu)\b"#,
        #"\b(?:caution|dépôt|depot|argent|acompte|arrhes|trop-perçu|trop-percu)\b[^.;!?]{0,40}?\b(?:m'|nous\s+)?(?:a|ont)\s+été\s+(?:rendu|restitu[ée]|rembours[ée]|recr[ée]dit[ée]|revers[ée])e?s?\b"#,
        #"\b(?:est|sont)\s+(?:(?:bien|enfin|déjà|deja)\s+)?(?:revenu|retourn[ée]|recr[ée]dit[ée])e?s?\s+(?:sur|dans|à)\s+(?:mon|ma|mes|notre)\s+(?:compte|carte|cb|banque)\b"#,
        #"\bzur(?:ü|ue)ckgebucht\b|\br(?:ü|ue)ckgebucht\b|\bzur(?:ü|ue)ck(?:erhalten|gekriegt)\b|\bzur(?:ü|ue)ck\s+(?:bekommen|erhalten|gekriegt|überwiesen|ueberwiesen|gezahlt|gebucht|erstattet)\b"#,
        #"\b(?:ist|sind|war|waren)\s+(?:(?:jetzt|nun|schon|endlich|bereits)\s+)*(?:wieder|zur(?:ü|ue)ck)\s+(?:auf|im|in|aufs)\s+(?:(?:der|die|dem|meiner|meinem|meine|mein|meinen)\s+)?\p{L}*(?:karte|konto|paypal)\b"#,
        #"\bwieder\s+gutgeschrieben\b|\bzur(?:ü|ue)ck\s*gutgeschrieben\b"#,
        #"\b(?:kaution|pfand|anzahlung)\s+(?:\p{L}+\s+){0,3}?zur(?:ü|ue)ck\b(?!\s*(?:an|für|fuer)\b)"#,
        #"\bme\s+(?:ha|han|había|habían|habia|habian)\s+(?:(?:ya|por\s+fin|finalmente|al\s+final|hoy|ayer)\s+)?(?:devuelto|reembolsado|reintegrado)\b|\bme\s+(?:devolvieron|devuelven|reembolsaron|reembolsan|reintegraron)\b"#,
        #"\b(?:me\s+)?(?:fue|fueron|ha\s+sido|han\s+sido)\s+(?:devuelt[oa]s?|reembolsad[oa]s?|reintegrad[oa]s?)\b"#,
        #"\b(?:recib[ií]|recibimos|me\s+lleg[oó])\s+de\s+vuelta\b|\bde\s+vuelta\s+(?:en|a)\s+(?:la|mi)\s+(?:tarjeta|cuenta)\b|\b(?:han|ha)\s+vuelto\s+a\s+(?:la|mi)\s+(?:tarjeta|cuenta)\b"#,
        #"\bme\s+(?:ha|han)\s+(?:abonado|reintegrado)\b[^.;!?]{0,30}?\ben\s+(?:la|mi)\s+tarjeta\b"#,
        #"\bdevolveram(?:-me)?\b|\bme\s+devolveram\b|\bdevolveu-me\b|\bme\s+devolveu\b"#,
        #"\breembolsaram(?:-me)?\b|\breembolsou-me\b|\b(?:fui|foi-me|foram-me)\s+reembolsad[oa]s?\b"#,
        #"\bestorn(?:o|os|ad[oa]s?|aram(?:-me)?|ou(?:-me)?)\b"#,
        #"\breceb(?:i|emos|eu)\s+de\s+volta\b|\bde\s+volta\s+(?:no|na|ao|à)\s+(?:meu\s+|minha\s+)?(?:cart[ãa]o|conta)\b|\b(?:voltaram|voltou)\s+(?:para|à|ao|pra|a)\s+(?:a\s+|o\s+)?(?:minha\s+|meu\s+)?(?:conta|cart[ãa]o)\b"#,
        #"\b(?:(?:foram|foi)-me|me\s+(?:foram|foi))\s+creditad[oa]s?\b[^.;!?]{0,30}?\b(?:no|na)\s+(?:meu\s+|minha\s+)?cart[ãa]o\b|\bcreditaram-me\b[^.;!?]{0,30}?\b(?:no|na)\s+(?:meu\s+|minha\s+)?cart[ãa]o\b"#,
    ]

    /// 「记回 / 入账」类（不带 back、本身不说是退回来的）：同句有退款线索（`refundContextCuePatterns`）⇒ 退款；没有 ⇒ 只问一句（`moneyBackDirectionNeedsClarification`）。
    /// ⛔ 「hit my account」「cleared」不收（扣款也说 hit / cleared）；⛔ 「went on my card」不收（那是刷卡付的）；葡语 caiu / entrou 必须带「na conta / no cartão」（「Caiu-me o telemóvel」是摔了）。
    /// ⚠️ 英文那两族（arrived / landed / came … in(to) my account、credited to my card）按**金额的位置**认（`englishMoneyCreditedShape`）：
    ///    钱是主语（「£950 landed in my account」「£9.99 credited to my card」）或 credited 的宾语（「Amazon credited £9.99 to my card」）；
    ///    「went into the bank to pay £30」里走进银行的是我，⛔ 不收。法语⛔ 不收 versé（「j'ai versé 500 € sur mon compte」是我自己存进去的）。
    static let moneyCreditedPatterns: [String] = [
        #"\b(?:arriv[ée]|tomb[ée]|cr[ée]dit[ée])e?s?\s+sur\s+(?:mon|ma)\s+(?:compte|carte|cb)\b(?!\s+(?:d')?[ée]pargne)|\bm'(?:a|ont)\s+(?:(?:enfin|bien|déjà|deja)\s+)?cr[ée]dit[ée]e?s?\b"#,
        #"\bgutgeschrieben\b|\b(?:auf|aufs)\s+(?:(?:mein|meinem|das|dem)\s+)?konto\s+(?:\p{L}+\s+){0,2}?(?:eingegangen|gekommen)\b"#,
        #"\bme\s+(?:ha|han|había|habían)\s+(?:(?:ya|por\s+fin|hoy)\s+)?(?:abonado|ingresado)\b|\bme\s+(?:abonaron|abon[óo]|ingresaron|ingres[óo])\b|\b(?:ha|han)\s+(?:entrado|llegado)\s+(?:a|en)\s+(?:mi|la)\s+cuenta\b(?!\s+de\s+ahorros?)"#,
        #"\b(?:(?:foram|foi)-me|me\s+(?:foram|foi))\s+creditad[oa]s?\b|\bcreditaram-me\b|\b(?:caiu|ca[íi]ram|entrou|entraram)\s+(?:na|no)\s+(?:minha\s+|meu\s+)?(?:conta|cart[ãa]o)\b(?!\s+(?:de\s+)?poupan[çc]a)"#,
    ]

    /// 跨单元的收回**事件**（落在一个**不带钱**的单元里，钱在另一个单元）：「paid the £60 deposit, it came back」「超市收银多扣了我15块，刚刚退回来了」
    /// 「La SNCF m'a remboursé mon billet, train supprimé : 67 EUR」。⚠️ 英文只认代词 / 钱名词作主语（it / that / the deposit …）——
    /// 「came back by taxi」「we came back」是我回来，⛔ 不收；came back at / to be / higher 是「结果是」，⛔ 不收。
    /// ⭐ v29（2026-10-31）：came back with … / came back to bite · haunt 也⛔ 不收 —— 回来的是别的东西或者是惯用语：v27 验证单元的对抗句
    ///   「paid the £40 parking charge, it came back with a penalty notice」「paid the £25 entry fee and it came back to bite me」v26 是 40 / 25 的草稿、
    ///   v27 拒成退款（误拒）。只留 with interest / with extra（回来的还是那笔钱）照旧算。
    static let moneyBackEventPatterns: [String] = [
        #"退(?:回来|回|给我|到|还给我|了我)|原路(?:退|返)|钱(?:已经|已|都)?(?:退|返)(?:回|到|还)"#,
        #"\b(?:it|that|this|which|they|the\s+(?:deposit|money|payment|refund|bond|fee|charge|lot))(?:'s|\s+has|\s+have|\s+had)?\s+(?:(?:finally|just|now|already|all|since|eventually|actually)\s+)*(?:came|come|went|gone)\s+back\b(?!\s+(?:at|to\s+be|to\s+(?:bite|haunt)|higher|lower|cheaper|dearer)\b|\s+with\b(?!\s+(?:interest|extra)\b))"#,
        #"\b(?:got|received|had|get|getting)\s+(?:it|that|them|this|the\s+(?:deposit|money|payment|lot|bond|refund))\s+(?:all\s+|right\s+)?back\b(?!\s+(?:in|as)\s+change\b)"#,
        #"\b(?:it|that|which|they|this)\s+(?:was|were|has\s+been|have\s+been|got|'s\s+been)\s+(?:(?:fully|finally|just|all|since)\s+)*(?:refunded|returned|credited\s+back|reimbursed|paid\s+back|reversed)\b"#,
        #"\b(?:on\s+me\s+(?:l'|les\s+)a|elle\s+m'a\s+été|il\s+m'a\s+été|ils\s+m'ont\s+été|elles\s+m'ont\s+été|je\s+l'ai|je\s+les\s+ai)\s+(?:(?:enfin|bien|déjà|deja|tout|intégralement)\s+)?(?:rendue?s?|rembours[ée]e?s?|restitu[ée]e?s?|r[ée]cup[ée]r[ée]e?s?|recr[ée]dit[ée]e?s?)\b|\bm'(?:a|ont)\s+(?:(?:enfin|bien|déjà|deja|tout|intégralement)\s+)?(?:rembours[ée]|restitu[ée]|recr[ée]dit[ée])e?s?\b"#,
        #"\b(?:habe|hab|haben|hat)\s+(?:(?:ich|wir|sie|er)\s+)?(?:\p{L}+\s+){0,3}?zur(?:ü|ue)ck(?:bekommen|erhalten|gekriegt|erstattet|gezahlt|überwiesen|ueberwiesen|gebucht)\b|\bzur(?:ü|ue)ck(?:bekommen|erhalten|gekriegt|gebucht)\b|\b(?:wurde|wurden)\s+(?:mir\s+)?(?:\p{L}+\s+){0,2}?(?:erstattet|zur(?:ü|ue)ckerstattet|zur(?:ü|ue)ckgezahlt|zur(?:ü|ue)ckgebucht|wieder\s+gutgeschrieben)\b"#,
        #"\bme\s+(?:lo|la|los|las)\s+(?:han|ha)\s+(?:(?:ya|por\s+fin)\s+)?(?:devuelto|reembolsado|reintegrado)\b|\bme\s+(?:lo|la|los|las)\s+(?:devolvieron|devolvi[óo]|reembolsaron|reembols[óo])\b|\bme\s+(?:ha|han)\s+(?:(?:ya|por\s+fin)\s+)?(?:devuelto|reembolsado)\b|\bme\s+(?:devolvieron|devolvi[óo]|reembolsaron|reembols[óo])\b"#,
        #"\b(?:devolveram|devolveu|reembolsaram|reembolsou)-(?:mo|ma|mos|mas|me)\b|\b(?:mo|ma|mos|mas|me)\s+(?:devolveram|devolveu|reembolsaram|reembolsou)\b|\b(?:foi|foram)-me\s+(?:devolvid[oa]s?|reembolsad[oa]s?)\b|\breceb(?:i|emos)\s+de\s+volta\b"#,
    ]

    /// 跨单元事件那一族里，**钱那个单元**必须说的是一笔钱（押金 / 付款 / 钱 / 费），或者多扣（`refundOverchargePatterns`）——
    /// 「paid £60 for the parcel, it came back」回来的可能是包裹 ⇒ 只问一句（⛔ 不拒成退款）。英文用 v26 的闭集 `englishRefundMoneyNouns`。
    static let refundMoneyNounPatterns: [String] = [
        #"押金|保证金|定金|订金|钱|款"#,
        #"\b(?:"# + englishRefundMoneyNouns.joined(separator: "|") + #")\b"#,
        #"\b(?:caution|d[ée]p[ôo]t|argent|acompte|arrhes|paiements?|frais|loyer)\b"#,
        #"\b(?:kaution|pfand|anzahlung|geld|betrag|zahlung|geb[üu]hr(?:en)?|miete)\b"#,
        #"\b(?:fianza|dep[óo]sito|señal|senal|dinero|pago|importe|alquiler)\b"#,
        #"\b(?:cau[çc][ãa]o|dep[óo]sito|sinal|dinheiro|pagamento|montante|renda)\b"#,
    ]

    /// 多扣 / 重复扣款 —— 退回来的是多付的那一份（线索之一，也算跨单元事件里「一笔钱」）。
    static let refundOverchargePatterns: [String] = [
        #"多扣|多收|重复扣|扣多|扣错|多付|多交|重复支付|重复付款"#,
        #"\b(?:overcharged?|overpaid|overpayment|charged\s+(?:me\s+)?twice|double[- ]charged|duplicate\s+(?:payment|charge|transaction))\b"#,
        #"\b(?:d[ée]bit[ée]e?s?\s+(?:en\s+double|deux\s+fois)|pr[ée]lev[ée]e?s?\s+(?:en\s+double|deux\s+fois)|trop[- ]per[çc]u|double\s+pr[ée]l[èe]vement)\b"#,
        #"\b(?:doppelt|zweimal|zu\s*viel)\s+(?:abgebucht|belastet|berechnet|kassiert)\b"#,
        #"\b(?:cobra(?:ron|do|da)\s+de\s+m[áa]s|cobro\s+(?:duplicado|indebido)|cobra(?:ron|do)\s+dos\s+veces)\b"#,
        #"\b(?:cobra(?:ram|do|da)(?:-me)?\s+(?:a\s+dobrar|duas\s+vezes|a\s+mais)|cobran[çc]a\s+(?:indevida|duplicada))\b"#,
    ]

    /// **退款线索**（同句任何单元）：押金 / 买过的东西与订单 / 取消 / 多扣 / 我退回去的东西 / 买的是我 / 钱回到卡上，外加旧 `<refund-fact>` 的退款词。
    /// 只在「已经有一个收回的形状」时才拿来用（`moneyBackRefundShape` 的记回类、`moneyBackFactNeedsLogRoute` 的路由闸）——
    /// ⛔ 单独一个线索词什么都不决定（「交了 2000 块租房押金」「Paid the £400 holding deposit」照旧是支出）。
    /// ⚠️ 卡只算卡（tarjeta / cartão / carte / Karte / card）：「me han ingresado 1850 € en mi cuenta」进账户的钱可能是工资，⛔ 不当线索。
    static let refundContextCuePatterns: [String] = refundOverchargePatterns + [
        #"押金|保证金|定金|订金"#,
        #"\b(?:deposits?|bond)\b"#,
        #"\b(?:caution|d[ée]p[ôo]t\s+de\s+garantie|arrhes|acompte)\b"#,
        #"\b(?:kaution|pfand|anzahlung)\b"#,
        #"\b(?:fianza|dep[óo]sito|señal|senal)\b"#,
        #"\b(?:cau[çc][ãa]o|dep[óo]sito|sinal)\b"#,
        #"订单|机票|火车票|车票|门票|船票|航班|退票|退货|商家|卖家|店家|客服|平台|取消|停运"#,
        #"\b(?:orders?|tickets?|flights?|bookings?|parcels?|purchases?|items?|shop|store|merchant|seller|retailer|cancell?ed|cancell?ation)\b"#,
        #"\b(?:commandes?|billets?|vols?|colis|r[ée]servations?|achats?|articles?|magasin|boutique|vendeur|vendeuse|annul[ée]e?s?|annulation|supprim[ée]e?s?)\b"#,
        #"\b(?:bestellung(?:en)?|tickets?|fl[üu]ge?|buchung(?:en)?|pakete?|fahrkarten?|konzert|unterkunft|artikel|h[äa]ndler|gesch[äa]ft|laden|shop|storniert(?:e|en)?|storno|abgesagt(?:e|en)?|ausgefallen(?:e|en)?|gestrichen(?:e|en)?)\b"#,
        #"\b(?:pedidos?|billetes?|vuelos?|reservas?|compras?|paquetes?|entradas?|art[íi]culos?|tienda|comercio|vendedor(?:a)?|cancelad[oa]s?|cancelaron|anulad[oa]s?|suprimid[oa]s?)\b"#,
        #"\b(?:encomendas?|pedidos?|bilhetes?|voos?|reservas?|compras?|pacotes?|artigos?|loja|comerciante|vendedor(?:a)?|cancelad[oa]s?|cancelaram|anulad[oa]s?|suprimid[oa]s?)\b"#,
        #"\b(?:sent|took|brought)\s+(?:it|them|the\s+[\p{L}'-]+)\s+back\b|\breturned\s+(?:it|them|the\s+[\p{L}'-]+)\b|\b(?:bought|purchased)\b"#,
        #"\b(?:renvoy[ée]e?s?|retourn[ée]e?s?|rapport[ée]e?s?|achet[ée]e?s?)\b"#,
        #"\b(?:zur(?:ü|ue)ckgeschickt(?:e|en)?|zur(?:ü|ue)ckgebracht(?:e|en)?|zur(?:ü|ue)ckgegeben(?:e|en)?|r(?:ü|ue)cksendung|retoure|gekauft)\b"#,
        #"\b(?:devolv[ií]|devolvimos|devoluci[óo]n|compr[ée]|compramos)\b"#,
        #"\b(?:devolvi|devolvemos|devolu[çc][ãa]o|comprei)\b"#,
        #"(?:到|回)(?:我的?)?(?:支付宝|微信|余额|零钱|银行卡|信用卡|储蓄卡|卡里|卡上)|原路"#,
        #"\b(?:to|on|onto|into)\s+(?:my|our)\s+(?:[\p{L}'-]+\s+){0,2}?card\b|\b(?:sur|dans)\s+(?:ma|mon)\s+(?:carte|cb)\b|\b(?:auf|aufs)\s+(?:(?:die|der|meine|meiner)\s+)?\p{L}*karte\b|\ben\s+(?:la|mi)\s+tarjeta\b|\b(?:no|na)\s+(?:meu\s+|minha\s+)?cart[ãa]o\b"#,
        #"退款|退费|退给|返还|\brefund|\brembours|\br[ée]cup[ée]r|\berstattet|\bzur(?:ü|ue)ck(?:ü|ue)berwiesen|\breembols"#,
    ]

    /// 路由闸（只给 `moneyBackFactNeedsLogRoute`）：句里有这些 ⇒ ⛔ 不改路由，照 v26 落（多半是改动词那一跳的门 A 还款 / 报销差额 / 改账）。
    static let moneyBackRoutingGuardPatterns: [String] = [
        #"借|欠|还钱|还我|还给我|还清|还上|报销|只报|报回来|改成|改为|标成|标记|那笔|这笔|上一笔"#,
        #"\b(?:loan(?:ed|s)?|lent|lend|lending|borrow(?:ed|ing)?|owe[ds]?|owing|iou|expenses?|claim(?:ed)?|reimburs(?:e|ed|ement)|only|change|correct|edit|mark|delete|remove|that\s+entry|this\s+entry)\b"#,
        #"\b(?:pr[êe]t[ée]?e?s?|emprunt[ée]?e?s?|devait|devais|doit|dois|avanc[ée]e?s?|note\s+de\s+frais|notes\s+de\s+frais|seulement|corrige|modifie|marque|supprime)\b"#,
        #"\b(?:darlehen|geliehen|verliehen|geborgt|schuldete|schuldet|schulde|ausgelegt|vorgestreckt|spesen|auslage|nur|ändere|aendere|korrigiere|markiere|lösche|loesche)\b"#,
        #"\b(?:pr[ée]stamo|prestad[oa]|prest[ée]|prest[óo]|prestaste|deb[íi]a|debe|debo|adelant[ée]|adelanto|gastos\s+de\s+empresa|solo|s[óo]lo|cambia|corrige|marca|borra|elimina)\b"#,
        #"\b(?:empr[ée]stimo|emprestad[oa]|emprestei|emprestou|devia|deve|devo|adiantei|adiantamento|despesas\s+da\s+empresa|só|so\s+me|apenas|muda|altera|apaga)\b"#,
    ]

    /// 同句有没有退款线索（碑在 `refundContextCuePatterns`）。
    static func refundContextCue(_ text: String) -> Bool {
        refundContextCuePatterns.contains { AssistantRouterRules.icuHit($0, text) }
    }

    /// 句子切成单元后，哪些单元带钱、哪些不带（钱的选法与 `incomeMoneyUnits` 同一条：有带记号的数 ⇒ 只算带记号的；
    /// 都不带记号 ⇒ 只在它们全落在同一个单元里时算）。输入是 `spacedNormalize` 之后的串；带钱单元⛔ 不遮非钱数码（这里只看词）。
    static func moneyBackUnitSplit(_ spaced: String) -> (money: [String], other: [String]) {
        let ns = spaced as NSString
        let ranges = incomeClauseUnitRanges(spaced)
        let spans = incomeMoneySpans(in: spaced)
        let marked = spans.filter(\.marked).map(\.range)
        let money: [NSRange]
        if !marked.isEmpty {
            money = marked
        } else if Set(spans.compactMap { s in ranges.firstIndex { NSIntersectionRange($0, s.range).length > 0 } }).count == 1 {
            money = spans.map(\.range)
        } else {
            money = []
        }
        var out: (money: [String], other: [String]) = ([], [])
        for r in ranges {
            if money.contains(where: { NSIntersectionRange($0, r).length > 0 }) {
                out.money.append(ns.substring(with: r))
            } else if !spans.contains(where: { NSIntersectionRange($0.range, r).length > 0 }) {
                out.other.append(ns.substring(with: r))
            }
        }
        return out
    }

    /// 英文「谁把钱寄 / 放回来」：主语 + sent / paid / refunded / returned / gave … + 金额 + back（或 back + 金额）。
    /// `firstPerson == false`：主语是**第三方**（单元起头的名词短语，⛔ I / we、⛔ 省略主语、⛔ 句首副词后直接是动词）——「Ryanair sent £45 back」
    ///   「John Lewis put £30 back on my card」「Tom paid back the £20」⇒ 钱进来了 ⇒ 退款。put 只在 back 后面是卡 / 账户时算（「they put £30 back on the shelf」⛔）。
    /// `firstPerson == true`：主语是 I / we 或省略，只认 put + 金额 + back + 卡 / 账户 ——「I put £30 back on my card」可能是给储值卡充值 ⇒ 只问一句。
    ///   「I sent £45 back to Tom」「paid £20 back to Tom」是我还别人钱（往外走），⛔ 两边都不收。
    /// back 后面是 to + 别人（to Tom / to the tenant）⛔ 不算；back in / as change 是找零，⛔ 不算（同 `englishIncomingRefundShape`）。
    static func englishMoneyBackSenderShape(_ unit: String, firstPerson: Bool) -> Bool {
        guard unit.lowercased().contains("back") else { return false }
        let ns = unit as NSString
        let wrapper = "(?:" + refundMoneyWrapperPattern + #"\s*)?"#
        let aux = #"(?:(?:has|have|had|just|finally|already|now|kindly|also|eventually|since|quickly)\s+)*"#
        let lead = #"^\s*(?:(?:then|and|so|but|today|yesterday|finally|eventually|anyway)\s+)*"#
        let notSubject = #"(?!(?:i|we|i've|we've|i'd|we'd|i'll|we'll|me|us|just|then|also|finally|already|so|and|but|today|yesterday|tonight|later|eventually|kindly|basically|literally|actually|only|still|again|now|got|get|paid|sent|put|gave|returned|refunded|credited|transferred|wired|moved|popped)\b)"#
        let subjectWord = #"(?!(?:i|we|i've|we've|i'd|we'd)\b)[\p{L}&'.-]+\s+"#
        let head = firstPerson
            ? #"^\s*(?:(?:i|we|i've|we've|i'd|we'd)\s+)?"# + aux
            : lead + notSubject + "(?:" + subjectWord + "){1,4}?" + aux
        let verbs = firstPerson ? "put" : #"(?:sent|paid|transferred|refunded|credited|returned|gave|wired|moved|popped)"#
        let objectDeterminers = #"(?:me\s+|us\s+)?(?:(?:the|my|our|all|full|whole)\s+)*"#
        let destination = #"\s+(?:on|onto|in|into|to)\s+"# + englishMoneyDestination
        let notToOther = #"(?!\s+to\s+(?!(?:me|us)\b|"# + englishMoneyDestination + "))"
        let notChange = #"(?!\s+(?:in|as)\s+change\b)"#
        return incomeMoneySpans(in: unit).contains { money in
            let before = ns.substring(to: money.range.location)
            let after = ns.substring(from: NSMaxRange(money.range))
            if !firstPerson {
                // 动词 + 金额 + back / 动词 + back + 金额
                if AssistantRouterRules.icuHit(head + verbs + #"\s+"# + objectDeterminers + wrapper + "$", before),
                   AssistantRouterRules.icuHit(#"^\s*"# + wrapper + #"back\b"# + notChange + notToOther, after) { return true }
                if AssistantRouterRules.icuHit(head + verbs + #"\s+back\s+"# + objectDeterminers + wrapper + "$", before),
                   !AssistantRouterRules.icuHit(#"^\s*"# + wrapper + #"(?:in|as)\s+change\b|^\s*"# + wrapper + #"to\s+(?!(?:me|us)\b|"# + englishMoneyDestination + ")", after) { return true }
            }
            // put + 金额 + back + 卡 / 账户（第三方 ⇒ 退款；我 / 省略主语 ⇒ 只问一句）
            let putVerb = firstPerson ? verbs : "put"
            return AssistantRouterRules.icuHit(head + putVerb + #"\s+"# + objectDeterminers + wrapper + "$", before)
                && AssistantRouterRules.icuHit(#"^\s*"# + wrapper + #"back"# + destination, after)
        }
    }

    /// 英文无动词的「金额 + back + from / on / into …」（单元起头就是金额）：「£14.20 back from Deliveroo for the order that never turned up」。
    /// back + on / into + 卡 / 账户 ⇒ 自己闭合（退款）；back from X ⇒ 要同句退款线索，没有就只问一句（「£30 back from the airport」可能是回程车费）。
    /// back on / in 别的东西（「£2.50 back on the bus」是回程车费）⇒ ⛔ 不认，照 v26 落。
    enum VerblessBackShape { case none, closed, needsCue }

    static func englishVerblessBackShape(_ unit: String) -> VerblessBackShape {
        guard unit.lowercased().contains("back") else { return .none }
        let ns = unit as NSString
        let wrapper = "(?:" + refundMoneyWrapperPattern + #"\s*)?"#
        var result = VerblessBackShape.none
        for money in incomeMoneySpans(in: unit) {
            let before = ns.substring(to: money.range.location)
            let after = ns.substring(from: NSMaxRange(money.range))
            guard AssistantRouterRules.icuHit(#"^\s*(?:(?:another|an\s+extra|a\s+further|the|that|this|my|our)\s+)?"# + wrapper + "$", before) else { continue }
            if AssistantRouterRules.icuHit(#"^\s*"# + wrapper + #"back\s+(?:on|onto|in|into|to)\s+"# + englishMoneyDestination, after) { return .closed }
            if AssistantRouterRules.icuHit(#"^\s*"# + wrapper + #"back\s+from\b"#, after) { result = .needsCue }
        }
        return result
    }

    /// 带钱单元里自己闭合的「钱回来了」（碑在 `moneyBackUnitPatterns`）。
    static func moneyBackUnitShape(_ unit: String) -> Bool {
        if moneyBackUnitPatterns.contains(where: { AssistantRouterRules.icuHit($0, unit) }) { return true }
        if englishMoneyBackSenderShape(unit, firstPerson: false) { return true }
        return englishVerblessBackShape(unit) == .closed
    }

    static func moneyCreditedShape(_ unit: String) -> Bool {
        moneyCreditedPatterns.contains { AssistantRouterRules.icuHit($0, unit) } || englishMoneyCreditedShape(unit)
    }

    /// 英文「钱到了我的卡 / 账户」（碑在 `moneyCreditedPatterns`）：金额之后至多隔四个词就是 landed / arrived / came / went … in(to) + 卡 / 账户，
    /// 或 credited (back) to + 卡 / 账户；或 credited + 金额 + to + 卡 / 账户。
    static func englishMoneyCreditedShape(_ unit: String) -> Bool {
        let lower = unit.lowercased()
        guard lower.contains("credited") || ["landed", "arrived", "came", "went", "showed up", "turned up"].contains(where: { lower.contains($0) }) else { return false }
        let ns = unit as NSString
        let wrapper = "(?:" + refundMoneyWrapperPattern + #"\s*)?"#
        let aux = #"(?:(?:has|have|had|was|were|got|been|just|finally|now|already)\s+)*"#
        let arrival = #"(?:(?:landed|arrived|came|went|showed\s+up|turned\s+up)\s+(?:in|into)|credited\s+(?:back\s+)?(?:to|into|in|on|onto))\s+"# + englishMoneyDestination
        return incomeMoneySpans(in: unit).contains { money in
            let before = ns.substring(to: money.range.location)
            let after = ns.substring(from: NSMaxRange(money.range))
            if AssistantRouterRules.icuHit(#"^\s*"# + wrapper + #"(?:[\p{L}'-]+\s+){0,4}?"# + aux + arrival, after) { return true }
            return AssistantRouterRules.icuHit(#"\bcredited\s+(?:(?:the|my|our)\s+)?"# + wrapper + "$", before)
                && AssistantRouterRules.icuHit(#"^\s*"# + wrapper + #"(?:back\s+)?(?:to|into|onto|on)\s+"# + englishMoneyDestination, after)
        }
    }

    static func moneyBackEvent(_ unit: String) -> Bool {
        moneyBackEventPatterns.contains { AssistantRouterRules.icuHit($0, unit) }
    }

    /// ⭐ v27 记账那一跳（与 Siri 那一路）的拒绝：钱回到我手里 ⇒ `.refund`（碑在 `moneyBackStems` 上面那段）。
    /// 输入是剪过描述词的原句（`refusal(for:)` 的 `remainder`）。
    static func moneyBackRefundShape(_ text: String) -> Bool {
        let spaced = spacedNormalize(text)
        guard mentionsMoneyBackStem(spaced) else { return false }
        let split = moneyBackUnitSplit(spaced)
        guard !split.money.isEmpty else { return false }
        if split.money.contains(where: moneyBackUnitShape) { return true }
        let cue = refundContextCue(spaced)
        if cue, split.money.contains(where: { moneyCreditedShape($0) || englishVerblessBackShape($0) == .needsCue }) { return true }
        // 跨单元：「它回来了」在不带钱的单元里，钱那个单元说的是一笔钱（押金 / 付款 / 多扣）。
        if split.other.contains(where: moneyBackEvent),
           split.money.contains(where: { unit in
               (refundMoneyNounPatterns + refundOverchargePatterns).contains { AssistantRouterRules.icuHit($0, unit) }
           }) { return true }
        return refundNounHeaderBeforeMoney(spaced)
    }

    /// 名词起头的退款**标题**：「Reembolso da TAP: 187 € pelo voo cancelado」—— 冒号 / 破折号把「退款（+ 来源）」与金额切进两个单元，
    /// 金额紧跟在下一个单元里（rfA-pt-02，v26 落成可确认的 187：西葡的 `reembolso` 不在拒绝词表里，单元形状又看不到另一个单元）。
    /// 标题单元里**只许**退款名词 + 至多五个词的来源（de / da / from / von …），⛔ 「pendiente / pending / beantragt / solicitado」这类
    /// 「还没到」的说法（「Reembolso pendiente: 120 € del viaje」报销还没回来）。⚠️ 只补这一种标题形状，⛔ 不把 `reembolso` 加进整句拒绝词表 ——
    /// 「Taxi 30 €, pendiente de reembolso」是一笔等报销的支出，整句词表会把它拒掉。
    static func refundNounHeaderBeforeMoney(_ spaced: String) -> Bool {
        guard ["reembols", "devolu", "rembours", "erstattung", "gutschrift", "estorno", "refund", "退款"].contains(where: { spaced.contains($0) }) else { return false }
        let ns = spaced as NSString
        let ranges = incomeClauseUnitRanges(spaced)
        let money = incomeMoneySpans(in: spaced).map(\.range)
        let header = #"^\s*(?:(?:o|a|el|la|le|the|der|die|das|my|mon|mi|meu|minha|meine)\s+)?(?:reembolso|devoluci[óo]n|devolu[çc][ãa]o|remboursement|r(?:ü|ue)ckerstattung|erstattung|gutschrift|estorno|refund|退款)(?:\s+(?:de|da|do|del|du|des|d'|from|von|vom|der))?(?:\s+[\p{L}&'.-]+){0,5}\s*$"#
        let pending = #"\b(?:pendiente|pendente|pending|requested|claimed|en\s+attente|demand[ée]|ausstehend|beantragt|solicitad[oa]|requerid[oa])\b|待|申请"#
        for (i, r) in ranges.enumerated() where i + 1 < ranges.count {
            guard !money.contains(where: { NSIntersectionRange($0, r).length > 0 }) else { continue }
            let next = ranges[i + 1]
            guard money.contains(where: { NSIntersectionRange($0, next).length > 0 }) else { continue }
            let head = ns.substring(with: r)
            let gap = ns.substring(with: NSRange(location: NSMaxRange(r), length: max(0, next.location - NSMaxRange(r))))
            guard gap.contains(":") || gap.contains("：") || gap.contains("—") || gap.contains("–") || gap.contains(" - ") else { continue }
            if AssistantRouterRules.icuHit(header, head), !AssistantRouterRules.icuHit(pending, head) { return true }
        }
        return false
    }

    /// ⭐ v27 只问一句：钱回来的形状在场、但方向读不出（碑在 `moneyBackStems` 上面那段 ②）。
    /// ⚠️ 只在记账那一跳**本来会起草稿**时出手（`refusal(for:) == nil`）：已有的退款 / 收入拒绝一个不动，失败方向只会是「多问一句」。
    static func moneyBackDirectionNeedsClarification(_ utterance: String) -> Bool {
        let spaced = spacedNormalize(utterance)
        guard mentionsMoneyBackStem(spaced) else { return false }
        let split = moneyBackUnitSplit(spaced)
        guard !split.money.isEmpty else { return false }
        let cue = refundContextCue(spaced)
        let ambiguous = split.money.contains { englishMoneyBackSenderShape($0, firstPerson: true) }
            || (!cue && split.money.contains { englishVerblessBackShape($0) == .needsCue })
            || (!cue && split.money.contains(where: moneyCreditedShape))
            || split.other.contains(where: moneyBackEvent)
        guard ambiguous else { return false }
        return refusal(for: utterance) == nil
    }

    /// ⭐ v27 路由第一跳：钱回来的句子被改动词 / 配置标记抢走时送回记账那一跳去拒退款（碑在 `moneyBackStems` 上面那段 ③）。
    /// 四道闸缺一不改路由：① 有收回的形状（旧 `incomingRefundShape`、v27 的单元形状 / 记回类，或无钱单元里的收回事件 + 句里有钱）；
    /// ② 同句有退款线索；③ ⛔ 没有路由闸里的词（借贷 / 欠 / 只…了 / 报销 / 改账指令）、⛔ 不是问句；④ 记账那一跳确实会拒退款
    /// （`refusal(for:) == .refund`）—— ⇒ 改路由**永远**落在一次退款拒绝上，⛔ 不会凭它多起一张草稿。
    static func moneyBackFactNeedsLogRoute(_ utterance: String) -> Bool {
        let body = refundDescriptorsStripped(notePrior(utterance).remainder)
        let spaced = spacedNormalize(body)
        guard !spaced.contains("?"), !spaced.contains("？"), mentionsMoneyBackStem(spaced) else { return false }
        let split = moneyBackUnitSplit(spaced)
        guard !split.money.isEmpty else { return false }
        let shaped = split.money.contains(where: { moneyBackUnitShape($0) || moneyCreditedShape($0) || moneyBackEvent($0) })
            || split.other.contains(where: moneyBackEvent)
            || incomingRefundShape(body)
        guard shaped, refundContextCue(spaced) else { return false }
        guard !moneyBackRoutingGuardPatterns.contains(where: { AssistantRouterRules.icuHit($0, spaced) }) else { return false }
        return refusal(for: utterance) == .refund
    }

    // MARK: 4.1d v29 进账安全网（2026-10-31）

    /// ⭐⭐ **v29（2026-10-31）：进账安全网 —— 一张本来会「可确认」的支出草稿，句里却明说钱是进来的 ⇒ 只问一句。**
    /// 范围裁定逐字是「进来的钱永远不能变成一张可确认的支出草稿」（收付实现制：记的是用户付出去的钱）。v27 按形状收（`moneyBackRefundShape` 一族），
    /// 但每一族只认列进去的说法、整族还挂在词干预检 `moneyBackStems` 后面 ⇒ 换一个同义词就**静默**掉回 v26 的可确认草稿。病例（v27 验证单元的对抗句，
    /// `finance-backups/round2-raw/assistant-2/dev-from-v27-validation-20261031/`，验证者自写、非 held-out；v26 / v27 两版都是同额可确认草稿）：
    /// 「Ryanair reimbursed me £45」「£45 from Ryanair landed on my card」「保险赔了我 200 块」「押金 500 块已经回到我账户了」「Air France m'a reversé 120 €」
    /// 「Die 34,99 € sind auf meiner Karte gelandet」「Iberia me ha compensado con 120 €」「Fui ressarcido em 40 €」「Os 30 € já estão outra vez na conta」；
    /// 同义成对：sont revenus / sont de nouveau sur mon compte、m'a recrédité / m'a reversé、sind wieder auf / sind auf … gelandet、han vuelto a / están otra vez en
    /// mi cuenta、voltaram para / estão outra vez na conta —— 前一句 v27 拒退款，后一句 v27 是同额可确认草稿。
    /// ⇒ 在所有既有判据**之后**再兜一层（`moneyInNeedsClarification`）：记账那一跳本来不拒（`refusal(for:) == nil`）、金额候选恰好一个（草稿本来会可确认）、
    ///    句里又有一条**进账线索**（`moneyInCuePatterns`）⇒ 路由落 `unclear`（与 v27 方向读不出同一套 chips）、草稿金额两格落空（助手页 / Siri 那一路）。
    ///  · **故意宽、所以只问不拒**：拒成退款 / 收入要改 `refusal(for:)`，而它另有读者（v27 路由接手的第 ④ 道闸、Siri 交接、多轮层）—— 一句门 A 还款
    ///    会因此被改路由。安全网这一层⛔ 不碰 `refusal(for:)` / `prior(_:)` / `nonTransactionAmountNeedsClarification`（本轮对 `refusal(for:)` 的两处改动
    ///    是收入族四条永久读者的窄修法：只会把 nil / `.unsupportedDate` 换成 `.income`，碑在 4.1e）。
    ///  · **单调**：挂点只有两处，`AssistantRouterRules.vetoedConfigLanding`（只把 log 换成 unclear）与 `resolve`（只把金额换成 nil）⇒ 只会让结果更不可确认，
    ///    ⛔ 从不新起一张草稿；路由先验（门 A 还款照旧落改动词）、Siri 交接（`LogSentenceIntent.requiresAssistant` 读的 `prior`）与 v27 逐字节相同。
    ///  · **线索按结构写，⛔ 没有词干预检**（每条正则自己就是判据，族名见 `moneyInCuePatterns`）：
    ///    ① 本身就说「钱回到我这儿」的词（退款 / 报销 / 赔付 / 补偿 / 理赔 / 返现 / 记回 / 冲正 / 拒付）—— 要过去时、被动或「…我」的方向
    ///      （「will reimburse me」「to be reimbursed」是等报销的支出，⛔ 不算；否定 not / never / no / não / nicht / 没 / 不 ⛔ 不算）；
    ///    ② 泛泛的给 / 寄 / 付 / 转（sent / paid / gave me、m'a donné / viré / rendu、hat mir … gegeben、me ha dado / pagado、deu-me、给了我）要「…我 + 金额」
    ///      紧挨着、金额后面⛔ 是名词（「sent me a £15 admin fee」「me han dado la factura de 30 €」「m'a rendu service」不算）；
    ///    ③ 钱作主语落到 / 回到 / 又回到「我的卡 · 账户」（landed on my card、sind auf meiner Karte gelandet、回到我账户、caiu na conta）；「又 / 再」那一族
    ///      （de nouveau / à nouveau / wieder / otra vez / de nuevo / outra vez / de novo / de volta）只在后面紧跟「我的账户 · 卡」时算；
    ///    ④ 收到 / 拿回 / got · received + 光杆金额（金额后面是 from / back / 句读，⛔ 是名词：「got a £45 jacket」）；找零（gave me £5 change、找了我 5 块）。
    ///  · **排除**（都是「支出照记」的理由，按构造排除 + 永久读者钉着）：付出去的押金（refundable / non-refundable / remboursable / reembolsable 这些形容词
    ///    不是线索；英文那几个先被 `refundDescriptorsStripped` 剪掉）；信用卡（credit card / carte de crédit / Kreditkarte / tarjeta de crédito / cartão de crédito /
    ///    信用卡 只当「卡」，crédit 只认 credited / crédité / creditado 这类动词）；回程票（return ticket / aller-retour / Rückfahrkarte / ida y vuelta / ida e volta /
    ///    返程 / 往返 —— 一个词干都不收：⛔ 裸 back / retour / zurück / vuelta / volta / 返 / 回来）；came back with … / came back to bite（只认钱作主语回到卡 · 账户）；
    ///    「went on my card」（刷卡付的）；存钱（savings / ISA / pot / épargne / ahorros / poupança / 存到）。
    ///  · 输入视图（`moneyInCueView`）：剪备注 → 剪退款描述词（与 `refusal(for:)` 同一份 `refundDescriptorsStripped`）→ `spacedNormalize` → 不是钱的阿拉伯数码换成 `#`
    ///    （钱的选法同 `incomeMoneyUnits`：有带记号的数 ⇒ 只算带记号的），所以「got 2 back massages at the spa, £80」的 2 ⛔ 当钱。
    /// 失败方向：判多 = 一句支出多问一句（零写入；在案代价见 v29 证据目录 README）；判漏 = 回到 v27 的落点。
    static let moneyInCuePatterns: [(family: String, pattern: String)] = {
        // 钱数：只用来定位「金额紧挨着线索」，整句恰好一个金额候选由 `moneyInNeedsClarification` 另判（不是钱的数码已换成 `#`）。
        let amt: String = #"(?:[£$€¥￥]\s*\d[\d.,]*(?:\s*k\b)?|\d[\d.,]*(?:\s*(?:[£$€¥￥]|eur(?:os?)?\b|gbp\b|usd\b|chf\b|pounds?\b|quid\b|dollars?\b|bucks\b|k\b))?)"#
        // 金额后面只许句读 / 介词 / 时间词 / 从句开头 ——「sent me a £15 admin fee」的 admin 是名词，⛔ 收。
        let bare: String = #"(?=\s*(?:$|[,.;:!?)]|(?:back|for|from|via|by|on|in|into|to|today|yesterday|this|last|he|she|they|that|which|i|we|and|so|but|after|because|cos|as|when|now|finally|already|just|at|over|through|with|plus|instead)\b))"#
        let det: String = #"(?:(?:the|my|our|all|full|whole|a|an|another|half|his|her|their|that|this|extra|some)\s+)*"#
        let latDet: String = #"(?:(?:los|las|el|la|un|una|unos|unas|les|le|l'|une|des|mes|os|as|o|a|uns|umas|die|den|das|dem|der|ein|eine|einen|meine|meinen)\s*)?"#
        let dest: String = englishMoneyDestination
        let negEN: String = #"(?<!\bnot\s)(?<!n't\s)(?<!\bnever\s)(?<!\byet\s)"#
        let n: String = #"[0-9一二两三四五六七八九十百千万零〇]"#
        let people: String = #"(?:妈|爸|哥|姐|弟|妹|老婆|老公|们|爷|奶|叔|姨|舅|姑|朋友|同事|室友|家|儿子|女儿|孩子|房东|老板|自己|的(?!(?:银行)?(?:卡|账户|帐户|余额|零钱|支付宝|微信|钱包)))"#
        let destZH: String = #"(?:我的?|我们的?)(?:银行)?(?:卡上|卡里|卡|账户|账上|帐户|余额|零钱|支付宝|微信|钱包)"#
        let billZH: String = #"(?!\s*(?:块钱|块|元|镑|欧|刀)?\s*(?:的)?\s*(?:账单|罚单|发票|快递|包裹|缴费单|通知|单子))"#
        let negZH: String = #"(?<![没不未别])"#
        var out: [(family: String, pattern: String)] = []
        // 退款 / 报销 / 赔付名词（六语；**容错拼写**：refnd、rembourssement、rembolso、reembolço、rückerstatung 都算 —— 盲写 dev set E 每一语都有一句手滑句）。
        let nounEN: String = #"(?:re?f(?:u|ou|o)?n?d(?:s)?|reimburs(?:e)?ments?|compensation|payouts?|rebates?|charge\s*-?\s*backs?|cash\s*-?\s*back)"#
        let nounFR: String = #"(?:rem?bou?r?s{1,2}e?m[ae]nts?|indemnit[ée]s?|indemnisation|d[ée]dommagement|compensation)"#
        let nounDE: String = #"(?:r(?:ü|ue|u)ck(?:er)?stat?tung|erstat?tung|gutschrift|r(?:ü|ue)ckbuchung)"#
        let nounES: String = #"(?:re{1,2}[mn]?bol[sz]os?|reintegros?|devoluci[óo]n|compensaci[óo]n|indemnizaci[óo]n)"#
        let nounPT: String = #"(?:re{1,2}[mn]?bol[sçc]os?|estornos?|indemniza[çc][ãa]o|indeniza[çc][ãa]o|compensa[çc][ãa]o|ressarcimento|devolu[çc][ãa]o)"#
        let pending: String = #"\b(?:pendiente|pendente|pending|requested|claimed|claim|en\s+attente|demand[ée]e?|ausstehend|beantragt|angefordert|solicitad[oa]|requerid[oa]|pedid[oa])\b"#

        // —— 英文 ——
        let enStrong: String = #"(?:repaid|refunded|reimbursed|compensated|credited)"#
        let enWeak: String = #"(?:sent|paid|transferred|wired|gave|venmoed|paypal(?:l)?ed|e-?transferred|handed|zelled|returned)"#
        out.append(("en.word", negEN + #"\b"# + enStrong + #"\s+(?:me|us)\b"#
            + #"|"# + negEN + #"\b(?:was|were|got|been)\s+(?:(?:fully|finally|now|just|already|partly|partially)\s+)?(?:reimbursed|compensated|refunded|repaid|credited|reversed)\b"#
            + #"|\b(?:was|were|been|got)\s+(?:returned|paid\s+back|given\s+back|sent\s+back|handed\s+back|refunded|reimbursed)\s+to\s+(?:me|us)\b"#
            + #"|\breversed\s+(?:the|my|a|that)\s+(?:\S+\s+)?(?:charge|payment|transaction|fee|debit)\b"#))
        out.append(("en.word-noun", #"\b(?:received|got|had)\s+(?:(?:my|the|a|an|our|full|partial|some)\s+)*(?:"# + nounEN + #"|store\s+credit|credit\s+note)\b"#
            + #"|\b"# + nounEN + #"\b[^.;!?,]{0,40}?\b(?:came(?:\s+(?:in|through|thru|back))?|landed|arrived|went\s+(?:in|through|thru)|is\s+in|has\s+(?:come|landed|arrived|cleared|gone\s+through)|cleared|hit|showed\s+up|turned\s+up|paid\s+out)\b"#
            + #"|\bcompensation\s+(?:payment\s+)?from\b|\b(?:pay-?outs?|reversal|charge\s*-?\s*backs?)\b(?!\s+fees?\b)"#
            + #"|\bgave\s+(?:me|us)\s+(?:a\s+|some\s+)?(?:full\s+|partial\s+)?(?:\S+\s+)?(?:store\s+credit|credit\s+note|voucher)\b"#))
        out.append(("en.word-amount", amt + #"\s+(?:cash\s*-?\s*back|rebate|compensation|reimbursement|payout|store\s+credit|credit\s+note)\b"#
            + #"|\b(?:cash\s*-?\s*back|rebate|compensation|reimbursement|payout)\s+(?:of\s+)?"# + amt
            + #"|\b(?:charge|payment|transaction|debit)\s+(?:was|were|has\s+been|got)\s+(?:voided|reversed|refunded)\b"#
            + #"|\bcredited\b(?!\s+(?:to|into)\s+(?:his|her|their|[\p{L}]+'s)\b)|\bcredit(?:ed)?\s+back\b"#))
        out.append(("en.paid-out", #"\bpaid\s+(?:me|us)\s+out\b|\b(?:insurance|insurer|insurers|policy|cover|claim|warranty|bank|company|airline|employer|work|fund|scheme|bet|bookie|bookmaker|lottery|bonds?|it|they|he|she)\b(?:\s+(?:has|have|had|finally|just|already|eventually|actually))*\s+paid\s+out\b"#))
        out.append(("en.receipt", #"\b(?:got|received|receiving|recieved|collected)\s+(?:back\s+)?"# + det + amt
            + #"\s*(?:back\b|from\b|in\s+(?:my|the|our)\b|into\b|today\b|yesterday\b|this\s+(?:morning|afternoon|evening|week)\b|$|[,.;!?])"#))
        out.append(("en.sent-me", negEN + #"\b(?:"# + enWeak + #"|"# + enStrong + #")\s+(?:me|us)\s+(?:back\s+)?"# + det + amt + bare))
        out.append(("en.arrival", amt + #"\s+(?:from\s+[^.;!?,]{1,40}?\s+)?(?:(?:has|have|had|just|finally|now|already)\s+)*(?:landed|arrived|appeared|showed\s+up|turned\s+up|came\s+through|came\s+thru|came\s+in|popped\s+up|reappeared)\s+(?:back\s+)?(?:in|into|on|onto|to)\s+"# + dest))
        out.append(("en.arrival-from", amt + #"\s+from\s+[^.;!?,]{1,40}?\s+(?:(?:has|have|had|just|finally|now|already)\s+)*(?:landed|arrived|came\s+through|came\s+thru|came\s+in|cleared|hit|reached|went\s+(?:in|into)|is\s+in|showed\s+up|turned\s+up)\b"#))
        out.append(("en.back-on", #"\b(?:went|is|was|'s|has\s+gone|got\s+put|been\s+put|came|has\s+come)\s+back\s+(?:in|into|on|onto|to)\s+"# + dest
            + #"|\b(?:in|on|into)\s+"# + dest + #"\s+again\b"#
            + #"|\b(?:was|were|been|got)\s+(?:paid|transferred|wired|sent|deposited|credited|refunded|returned)\s+(?:back\s+)?(?:in|into|to|onto|on)\s+"# + dest))
        // 钱名词自己「回来了」：deposit's back / the money is back（⛔ fee / charge / fare：「the fee is back up to £5」「the £30 charge is back on my card」是又扣了）。
        out.append(("en.money-back", #"\b(?:money|cash|funds|deposits?|bond|refunds?|payment|overpayment|overcharge)(?:'s|\s+(?:is|was|are|were|has\s+been|have\s+been))\s+(?:(?:now|finally|all|already|fully|safely)\s+)?back\b(?!\s+(?:up|down|to\s+normal|on\s+track|in\s+(?:fashion|stock|style))\b)"#))
        // 无动词「金额 + back」独占一个单元：「Bottle deposit, £3.25 back」（⛔ back on the bus / back from …：那是 v27 的 `englishVerblessBackShape` 管的）。
        out.append(("en.verbless-back", #"(?:^|[,.;:!?]\s*)(?:(?:another|an\s+extra|a\s+further)\s+)?"# + amt + #"\s+back\s*(?:$|[,.;!?])"#))
        out.append(("en.change", #"\b(?:gave|handed|got|received)\s+(?:me\s+|us\s+)?(?:back\s+)?"# + amt + #"\s+(?:back\s+)?(?:(?:in|as|of)\s+)?change\b"#))
        // 卖掉自己的东西 = 钱进来（收入）。⛔ sold me / sold out。
        out.append(("en.sold", #"(?:^|[.;!?,]\s*)(?:(?:just|finally|also)\s+)?sold\b(?!\s*-?\s*out\b)(?!\s+(?:me|us)\b)|\b(?:i|we)\s+(?:(?:just|finally|have|'ve|also|had|'d)\s+)*sold\b(?!\s*-?\s*out\b)(?!\s+(?:me|us)\b)"#))

        // —— 中文 ——
        out.append(("zh.word", negZH + #"赔(?:了|给|偿给|偿了|付给|付了)?我(?!"# + people + #")"#
            + #"|"# + negZH + #"补(?:了|给|偿给|偿了)?我\s*(?:了\s*)?(?:[¥￥]\s*)?"# + n
            + #"|"# + negZH + #"返(?:了|给|还给|还了)?我\s*(?:了\s*)?(?:[¥￥]\s*)?"# + n + #"|返款|冲正"#
            + #"|(?:扣款|扣费|这笔(?:钱|扣款)?)(?:已经|已)?(?:撤销|撤回|冲回|返还)"#))
        out.append(("zh.word-noun", #"返现(?:了|已经|已)?\s*(?:到账|到了|[¥￥]?\s*"# + n + #")|"# + n + #"[0-9.]*\s*(?:块钱|块|元)?\s*的?返(?:现|利)|收到[^，。,.;；!?！？]{0,4}返(?:现|利)"#
            + #"|退税(?:款|金)?\s*(?:已经|已)?(?:到账|到了|下来了|打(?:给我|过来)|[¥￥]?\s*"# + n + #")|收到[^，。,.;；!?！？]{0,6}(?:退税|赔偿|理赔|赔付|补偿|报销)"#
            + #"|(?:保险|保险公司|理赔|赔付|赔偿|补偿)[^，。,.;；!?！？]{0,8}(?:赔了|赔给|赔付了|赔偿了|给了我|打给我|转给我|打过来|下来了|收到)"#
            + #"|报销(?:款|费|的钱)?(?:已经|已)?(?:到了|下来了|批下来了?|打(?:给我|过来|到我)|发下来)"#))
        // ⚠️ 数要**占有式**吃完（`*+`）再看账单词：回溯吃半个数，否定先行就会在「126|0 的账单」的 0 上放行。
        out.append(("zh.receipt", #"(?:收到|拿到|拿回|领到|收回)(?:了)?\s*(?:[¥￥]\s*)?"# + n + #"[0-9.,一二两三四五六七八九十百千万零〇]*+"# + billZH
            + #"|"# + negZH + #"(?:还|退|返|赔|补|给|找|转|打|汇|发)(?:了|回|回了|还)?(?:给)?我\s*(?:了\s*)?(?:[¥￥]\s*)?"# + n))
        out.append(("zh.ba-to-me", #"(?<!我)把[^，。,.;；!?！？]{0,14}?"# + n + #"[^，。,.;；!?！？]{0,10}?(?:打|转|汇|还|退|返|赔|补|发)(?:回|还)?(?:给|到)?(?:"# + destZH + #"|我(?!"# + people + #"))"#))
        out.append(("zh.arrival", #"(?:回到|打回|转回|退回|返回|汇回|打到|汇到|转到)(?:到)?(?:了)?"# + destZH
            + #"|(?:打|转|汇)进(?:来|了?"# + destZH + #")"#
            + #"|(?:押金|定金|订金|保证金|退款|货款|报销款)(?:已经|已|都|终于|也|总算)?(?:回来了|退回来了|打回来了|返回来了|回到(?:我|账)|到了|到手了)"#
            + #"|钱(?:已经|已|都|终于|也|总算)?(?:回来了|退回来了|打回来了|返回来了|回到(?:我|账)|退回|返回|打回)"#))

        // —— 法文 ——
        let frAdv: String = #"(?:(?:enfin|bien|déjà|deja|finalement|aussitôt|aussitot|intégralement|integralement|tout|vite|hier)\s+)*"#
        let frAux: String = #"(?<!\bpas\s)\b(?:m'|me\s+|nous\s+)(?:a|ont|avait|avaient|aura|auront)\s+"# + frAdv
        let frStrong: String = #"(?:rembours[ée]e?s?|revers[ée]e?s?|indemnis[ée]e?s?|d[ée]dommag[ée]e?s?|compens[ée]e?s?|recr[ée]dit[ée]e?s?|cr[ée]dit[ée]e?s?|restitu[ée]e?s?)"#
        let frWeak: String = #"(?:vers[ée]e?s?|vir[ée]e?s?|rendue?s?|donn[ée]e?s?|envoy[ée]e?s?|renvoy[ée]e?s?|transf[ée]r[ée]e?s?|retourn[ée]e?s?|pay[ée]e?s?)"#
        out.append(("fr.word", frAux + #"(?:été\s+)?"# + frAdv + frStrong + #"\b|"# + frAux + frWeak + #"\s+"# + latDet + amt
            // 被动「m'a (enfin) été rendue / versé」：东西或钱「被还给我」—— 被动里弱动词也算（「La caution de l'appart m'a enfin été rendue, 850 €」）。
            + #"|"# + frAux + #"été\s+"# + frAdv + frWeak + #"\b"#
            + #"|"# + frAux + #"fait\s+(?:un|une|le|mon)\s+(?:avoir|remboursement|geste\s+commercial|virement|ch[èe]que|bon\s+d'achat)\b"#
            + #"|\b(?:j'ai|on\s+m'a|nous\s+avons|j'avais)\s+été\s+(?:(?:intégralement|integralement|enfin|bien)\s+)?(?:rembours|indemnis|d[ée]dommag|compens|recr[ée]dit|cr[ée]dit)[ée]e?s?\b"#
            + #"|\br[ée]cup[ée]r[ée]e?s?\s+(?:mes|mon|ma|les|l'|la|le|nos|notre)\s*(?:(?:\S+\s+){0,2}?(?:argent|caution|d[ée]p[ôo]t|acompte|sous)\b|"# + amt + #")"#
            + #"|\b(?:pr[ée]l[èe]vement|d[ée]bit|paiement)\s+(?:a\s+été\s+|été\s+)?(?:annul[ée]|rembours[ée]|rejet[ée])e?\b"#))
        out.append(("fr.word-noun", #"\b(?:re[çc]u|obtenu|touch[ée])\s+(?:(?:un|le|mon|ce|une|l')\s*)?(?:"# + nounFR + #"|avoir)\b"#
            + #"|\b"# + nounFR + #"\b[^.;!?]{0,30}\b(?:re[çc]u|arriv[ée]|cr[ée]dit[ée]|vers[ée]|effectu[ée]|obtenu)\b"#))
        out.append(("fr.arrival", #"\b(?:est|sont|était|étaient|etait|etaient)\s+(?:(?:bien|enfin|déjà|deja|maintenant|de\s+nouveau|à\s+nouveau|a\s+nouveau)\s+)*(?:de\s+nouveau|à\s+nouveau|a\s+nouveau|revenue?s?|retourn[ée]e?s?|rentr[ée]e?s?|de\s+retour)\s+(?:(?:de\s+nouveau|à\s+nouveau)\s+)?(?:sur|dans)\s+(?:mon|ma|notre|le|la)\s+(?:compte|carte|cb)\b"#
            + #"|\bde\s+retour\s+sur\s+(?:mon|ma)\s+(?:compte|carte|cb)\b"#
            + #"|\b(?:ont|a)\s+été\s+(?:vir[ée]|vers[ée]|cr[ée]dit[ée]|rembours[ée]|revers[ée]|recr[ée]dit[ée])e?s?\s+(?:sur|dans)\s+(?:mon|ma)\s+(?:compte|carte|cb)\b"#
            + #"|\b(?:arriv[ée]|tomb[ée]|cr[ée]dit[ée]|recr[ée]dit[ée]|revers[ée]|rembours[ée])e?s?\s+sur\s+(?:mon|ma)\s+(?:compte|carte|cb)\b(?!\s+(?:d')?[ée]pargne)"#
            + #"|\b(?:caution|argent|d[ée]p[ôo]t|acompte|sous)\b[^.;!?]{0,30}?\b(?:est|sont)\s+(?:(?:bien|enfin|déjà|deja)\s+)?(?:revenue?s?|de\s+retour|rentr[ée]e?s?|l[àa])\b"#))
        out.append(("fr.sold", #"(?:^|[.;!?,]\s*)vendue?s?\b|\b(?:j'ai|on\s+a|nous\s+avons)\s+(?:(?:enfin|bien|déjà|deja)\s+)?vendue?s?\b"#))

        // —— 德文 ——
        let deNoNeg: String = #"(?:(?!\b(?:nicht|nie|kein\p{L}*)\b)[^.;!?])"#
        // zurück- 只收说钱的那几个分词（⛔ zurückgerufen / zurückgeschrieben：「hat mir zurückgerufen」是回电话）；zurückgeschickt 可能是寄回的包裹 ⇒ 归弱动词、要紧挨金额。
        let deStrong: String = #"(?:zur(?:ü|ue)ck(?:gezahlt|gegeben|(?:ü|ue)berwiesen|erstattet|gebucht|bezahlt)|erstattet|r(?:ü|ue)ckerstattet|gutgeschrieben|ausgezahlt|ausbezahlt|entsch(?:ä|ae)digt|verg(?:ü|ue)tet)"#
        let deWeak: String = #"(?:(?:ü|ue)berwiesen|bezahlt|gezahlt|gegeben|geschickt|geschenkt|gesendet|zur(?:ü|ue)ckgeschickt)"#
        let dePassive: String = #"(?:erstattet|r(?:ü|ue)ckerstattet|gutgeschrieben|zur(?:ü|ue)ckgezahlt|zur(?:ü|ue)ckgegeben|zur(?:ü|ue)ckgebucht|zur(?:ü|ue)ck(?:ü|ue)berwiesen|ausgezahlt|ausbezahlt|entsch(?:ä|ae)digt)"#
        // 「hat mir 22,50 € über PayPal für ihren Anteil … geschickt」：金额到分词之间至多十个词，⛔ 夹着账单名词（「hat mir 50 € Rechnung … geschickt」）。
        let deGap: String = #"(?:(?!(?:nicht|nie|rechnung|mahnung|strafzettel|forderung|quittung|beleg|zahlungserinnerung|angebot|kostenvoranschlag)\b)[\p{L}'-]+\s+){0,10}?"#
        out.append(("de.word", #"\b(?:hat|haben|hatte|hatten)\s+mir\b"# + deNoNeg + #"{0,60}?\b"# + deStrong + #"\b"#
            + #"|\b(?:hat|haben|hatte|hatten)\s+mir\s+"# + latDet + amt + #"\s+"# + deGap + deWeak + #"\b"#
            + #"|\b(?:wurde|wurden|ist|sind)\b"# + deNoNeg + #"{0,40}?\b"# + dePassive + #"\b"#
            + #"|\b"# + dePassive + #"\s+(?:bekommen|gekriegt|erhalten)\b"#
            + #"|\b(?:lastschrift|abbuchung|zahlung)\b[^.;!?]{0,25}?\b(?:zur(?:ü|ue)ckgebucht|zur(?:ü|ue)ckgegangen|zur(?:ü|ue)ckgeholt|zur(?:ü|ue)ckgerufen)\b"#))
        out.append(("de.word-noun", #"(?<!\bmit\s)(?<!\bmit\sder\s)(?<!\bmit\seiner\s)\b"# + nounDE + #"\b(?![^.;!?]{0,30}\b(?:beantragt|ausstehend|offen|angefordert)\b)"#
            // Rückzahlung / Entschädigung 两个方向都说（「Rückzahlung des Darlehens」「Entschädigung an den Nachbarn gezahlt」是我付出去的）⇒ 要有收到 / 到账。
            + #"|\b(?:r(?:ü|ue)ckzahlung|entsch(?:ä|ae)digung)\b[^.;!?]{0,40}?\b(?:erhalten|bekommen|eingegangen|gutgeschrieben|(?:ü|ue)berwiesen|ausgezahlt|da)\b|\b(?:erhalten|bekommen)\b[^.;!?]{0,30}?\b(?:r(?:ü|ue)ckzahlung|entsch(?:ä|ae)digung)\b"#))
        out.append(("de.arrival", #"\b(?:auf|aufs|im|ins)\s+(?:(?:mein|meinem|meine|meiner|dem|der|das)\s+)?\p{L}*(?:konto|karte)\s+(?:\p{L}+\s+){0,2}?(?:gelandet|eingegangen|angekommen|gutgeschrieben|zur(?:ü|ue)ck|eingetroffen|aufgetaucht)\b"#
            + #"|\bwieder\s+(?:auf|im|in|aufs)\s+(?:(?:mein|meinem|meine|meiner|dem|der|das)\s+)?\p{L}*(?:konto|karte)\b"#
            // 钱名词自己「回来了 / 到了」：「Kaution für die alte Wohnung ist zurück, 1200 €」（⛔ 后接 an / für / zu / nach：那是我退给别人）。
            + #"|\b(?:kaution|geld|betrag|summe|pfand|anzahlung|erstattung|r(?:ü|ue)ckzahlung|gutschrift)\b[^.;!?]{0,40}?\b(?:ist|sind|war|waren)\s+(?:(?:jetzt|nun|schon|endlich|bereits|wieder)\s+)*(?:zur(?:ü|ue)ck|wieder\s+da|da)\b(?!\s*(?:an|für|fuer|zu|nach)\b)"#))
        out.append(("de.verbless-back", #"(?:^|[,.;:!?]\s*)"# + amt + #"\s+zur(?:ü|ue)ck\s*(?:$|[,.;!?])"#))
        out.append(("de.sold", #"(?:^|[.;!?,]\s*)(?:(?!\b(?:mir|uns|gekauft|kaufen)\b)[^.;!?,])*\bverkauft\b"#))

        // —— 西文 ——
        let esMe: String = #"(?<!\bno\s)(?<!\bnunca\s)\bme\s+"#
        let esHaber: String = #"(?:ha|han|había|habían|habia|habian)\s+(?:(?:ya|por\s+fin|finalmente|al\s+final|hoy|ayer|también|tambien)\s+)*"#
        let esStrong: String = #"(?:devuelto|reembolsado|abonado|ingresado|compensado|indemnizado|reintegrado|retrocedido)"#
        let esWeak: String = #"(?:transferido|pagado|dado|enviado|mandado)"#
        let esStrongPret: String = #"(?:devolvi[óo]|devolvieron|reembols[óo]|reembolsaron|abon[óo]|abonaron|ingres[óo]|ingresaron|compens[óo]|compensaron|indemniz[óo]|indemnizaron|reintegr[óo]|reintegraron|retrocedi[óo]|retrocedieron)"#
        let esWeakPret: String = #"(?:pag[óo]|pagaron|dio|dieron|envi[óo]|enviaron|mand[óo]|mandaron|transfiri[óo]|transfirieron)"#
        out.append(("es.word", esMe + esHaber + esStrong + #"\b|"# + esMe + esHaber + esWeak + #"\s+"# + latDet + amt
            + #"|"# + esMe + esHaber + #"hecho\s+(?:el|un|una)\s+(?:reembolso|abono|bizum|ingreso|reintegro|vale|transferencia)\b|"# + esMe + #"(?:hizo|hicieron)\s+(?:un|el|una)\s+(?:bizum|reembolso|ingreso|abono|reintegro|vale|transferencia)\b"#
            + #"|"# + esMe + esStrongPret + #"\b|"# + esMe + esWeakPret + #"\s+"# + latDet + amt
            + #"|\b(?:fui|he\s+sido|ha\s+sido|hemos\s+sido)\s+(?:compensad|indemnizad|reembolsad|reintegrad)[oa]s?\b"#
            + #"|\b(?:retrocedido|retrocedi[óo]|retrocedieron|anulado|anul[óo]|anularon)\s+(?:el|un|los|ese)\s+(?:\S+\s+)?(?:cargo|cobro|recibo|pago)s?\b|\bretroceso\b"#
            + #"|\b(?:ya\s+)?(?:tengo|tenemos)\s+de\s+vuelta\b|"# + amt + #"\s+de\s+vuelta\s*(?:$|[,.;!?])"#))
        out.append(("es.word-noun", #"\b(?:recib[ií]|he\s+recibido|me\s+lleg[óo]|me\s+ha\s+llegado)\b[^.;!?]{0,30}\b"# + nounES + #"\b"#
            + #"|\b"# + nounES + #"\b[^.;!?]{0,25}\b(?:recibid[oa]|lleg[óo]|ha\s+llegado|ingresad[oa]|abonad[oa])\b"#))
        out.append(("es.arrival", #"\b(?:est[áa]n?|estaban|estaba)\s+(?:(?:ya|por\s+fin)\s+)?(?:otra\s+vez|de\s+nuevo|de\s+vuelta|nuevamente)\s+en\s+(?:mi|la)\s+(?:cuenta|tarjeta)\b"#
            + #"|\b(?:(?:han|ha)\s+vuelto|volvieron|volvi[óo]|lleg(?:ó|aron|ado)|entr(?:ó|aron|ado)|cay(?:ó|eron))\s+(?:(?:otra\s+vez|de\s+nuevo|nuevamente|ya)\s+)*(?:a|en)\s+(?:mi|la)\s+(?:cuenta|tarjeta)\b(?!\s+de\s+ahorros?)"#
            + #"|\b(?:fianza|dinero|dep[óo]sito|señal|reembolso)\b[^.;!?]{0,30}?\b(?:est[áa]n?|ha|han)\s+(?:(?:ya|por\s+fin)\s+)?(?:de\s+vuelta|vuelto|llegado|entrado)\b"#))
        out.append(("es.sold", #"(?:^|[.;!?,]\s*)vendid[oa]s?\b"#))

        // —— 葡文 ——
        let ptMe: String = #"(?<!\bn[ãa]o\s)(?<!\bnunca\s)\b(?:me|nos)\s+"#
        let ptStrong: String = #"(?:devolveu|devolveram|reembolsou|reembolsaram|compensou|compensaram|indemnizou|indemnizaram|indenizou|indenizaram|ressarciu|ressarciram|estornou|estornaram|creditou|creditaram)"#
        let ptWeak: String = #"(?:pagou|pagaram|deu|deram|transferiu|transferiram|enviou|enviaram|mandou|mandaram|depositou|depositaram)"#
        out.append(("pt.word", #"\b"# + ptStrong + #"-(?:me|nos)\b|"# + ptMe + ptStrong + #"\b"#
            + #"|\b"# + ptWeak + #"-(?:me|nos)\s+"# + latDet + amt + #"|"# + ptMe + ptWeak + #"\s+"# + latDet + amt
            + #"|\b(?:fez|fizeram)-(?:me|nos)\s+(?:um|uma|o)\s+(?:reembolso|estorno|vale|transfer[êe]ncia|cr[ée]dito)\b|"# + ptMe + #"(?:fez|fizeram)\s+(?:um|uma|o)\s+(?:reembolso|estorno|vale|transfer[êe]ncia|cr[ée]dito)\b"#
            + #"|\b(?:fui|foi-me|foram-me|fomos)\s+(?:(?:finalmente|já|ja|totalmente)\s+)?(?:ressarcid|reembolsad|indemnizad|indenizad|compensad|creditad|devolvid|estornad)[oa]s?\b"#
            + #"|\bressarc(?:ido|ida|idos|idas|iu|iram|imento)\b"#
            + #"|\b(?:anularam|anulou|cancelaram|cancelou)\s+(?:a|o)\s+(?:cobran[çc]a|d[ée]bito|pagamento)\b"#
            + #"|\b(?:já\s+)?(?:tenho|temos)\s+de\s+volta\b|"# + amt + #"\s+de\s+volta\s*(?:$|[,.;!?])"#))
        out.append(("pt.word-noun", #"\b(?:recebi|chegou|chegaram|caiu|entrou)\b[^.;!?]{0,30}\b(?:"# + nounPT + #"|cashback)\b"#
            + #"|\b"# + nounPT + #"\b[^.;!?]{0,25}\b(?:recebid[oa]|chegou|caiu|entrou|creditad[oa])\b"#))
        out.append(("pt.arrival", #"\b(?:est(?:ão|ao|á|a)|estavam|estava)\s+(?:(?:já|ja)\s+)?(?:outra\s+vez|de\s+novo|novamente|de\s+volta)\s+(?:na|no|em)\s+(?:minha\s+|meu\s+|a\s+|o\s+)?(?:conta|cart[ãa]o)\b"#
            + #"|\bde\s+volta\s+(?:na|no|à|ao)\s+(?:minha\s+|meu\s+)?(?:conta|cart[ãa]o)\b"#
            + #"|\b(?:voltaram|voltou|regressaram|regressou|caiu|ca[íi]ram|entrou|entraram|chegou|chegaram)\s+(?:(?:outra\s+vez|de\s+novo|novamente|já|ja)\s+)*(?:na|no|para|à|ao|pra|a)\s+(?:a\s+|o\s+)?(?:minha\s+|meu\s+)?(?:conta|cart[ãa]o)\b(?!\s+(?:de\s+)?poupan[çc]a)"#
            + #"|\b(?:cau[çc][ãa]o|dinheiro|dep[óo]sito|sinal|reembolso)\b[^.;!?]{0,30}?\b(?:(?:est[áa]|está)\s+(?:(?:já|ja)\s+)?de\s+volta|voltou|j[áa]\s+chegou|chegou|caiu)\b"#))
        out.append(("pt.sold", #"(?:^|[.;!?,]\s*)vendid[oa]s?\b"#))

        // —— 名词标题 + 冒号 + 金额（六语）：「Reintegro de gastos de viaje: 245,80 €」（标题里⛔ pendiente / pending / beantragt 这类「还没到」）——
        //    v27 的 `refundNounHeaderBeforeMoney` 只认它那张名词表、且切单元；这里按标题形状一次收六语的退款 / 报销 / 赔付名词。
        let header: String = #"(?:^|[.;!?]\s*)(?:(?:el|la|mi|o|a|the|my|le|der|die|das|mon|ma|meu|minha)\s+)?(?:"# + nounEN + #"|"# + nounFR + #"|"# + nounDE + #"|entsch(?:ä|ae)digung|"# + nounES + #"|"# + nounPT + #")\b"#
        out.append(("all.header", header + #"(?![^:：—–]{0,40}?"# + pending + #")[^:：—–\n]{0,40}?\s*[:：—–]\s*"# + amt
            + #"|(?:^|[。；！？]\s*)(?:退款|报销款?|赔偿金?|理赔款?|返现|退税款?)\s*[:：—–]\s*(?:[¥￥]\s*)?"# + n))

        // —— v31（2026-10-31）：v31 dev 集 G 与 held-out 句形描述里还在漏的进账说法（族名 v31.*；同样只问不拒，四道闸照旧）——
        // ① 钱已经在我的账户里（⛔ 不要求「又 / 再」；只认钱 / 金额作主语、账户不是储蓄账户；⛔「it's on my card」是刷卡付的）。
        out.append(("v31.in-account", #"(?:\b(?:money|cash|funds|refund|deposit|payment|transfer|amount)\b|"# + amt
            + #")(?:\s+from\s+[^;!?,]{1,40}?)?\s+(?:is|are|'s|was|were|has\s+been|have\s+been)\s+(?:(?:now|already|finally|safely|all|back)\s+)*(?:sitting\s+|showing\s+)?(?:in|into)\s+(?:my|our)\s+(?:(?:current|bank|checking|main)\s+)?(?:account|bank)\b"#
            + #"|(?:"# + amt + #"|\b(?:argent|somme|montant|virement|remboursement|caution|sous)\b)[^.;!?]{0,30}?\b(?:est|sont|était|étaient)\s+(?:(?:bien|d[ée]j[àa]|maintenant|enfin)\s+)*(?:sur|dans)\s+(?:mon|ma)\s+(?:compte|cb)\b(?!\s+(?:d['’])?[ée]pargne)"#
            + #"|(?:"# + amt + #"|\b(?:geld|betrag|summe|kaution|erstattung|gutschrift)\b)[^.;!?]{0,30}?\b(?:ist|sind|war|waren)\s+(?:(?:jetzt|schon|bereits|endlich|nun|wieder)\s+)*(?:auf|im)\s+(?:meinem|meinen|mein|dem)\s+(?:giro)?konto\b"#
            + #"|(?:"# + amt + #"|\b(?:dinero|importe|transferencia|bizum|reembolso|devoluci[óo]n|fianza)\b)[^.;!?]{0,30}?\b(?:ya\s+)?(?:est[áa]n?|estaban|estaba)\s+(?:ya\s+)?en\s+(?:mi|la)\s+cuenta\b(?!\s+de\s+ahorros?)"#
            + #"|\b(?:ya\s+)?tengo\s+(?:el|los|las|la)\s+(?:dinero|"# + amt + #")\s+en\s+(?:la|mi)\s+cuenta\b|\b(?:ya\s+)?tengo\s+(?:el|la|mi)\s+(?:reembolso|devoluci[óo]n|reintegro)\b|\b(?:j[áa]\s+)?tenho\s+(?:o|a)\s+(?:reembolso|devolu[çc][ãa]o|estorno)\b"#
            + #"|\bme\s+(?:ha|han)\s+(?:ya\s+)?llegado\s+(?:ya\s+)?(?:el\s+dinero|el\s+importe|l[oa]s?\s+"# + amt + #"|la\s+transferencia|el\s+bizum|el\s+reembolso|la\s+devoluci[óo]n)|\bme\s+lleg[óo]\s+(?:el\s+dinero|la\s+transferencia|el\s+bizum|el\s+reembolso|la\s+devoluci[óo]n)"#
            + #"|(?:"# + amt + #"|\b(?:dinheiro|valor|transfer[êe]ncia|reembolso|cau[çc][ãa]o)\b)[^.;!?]{0,30}?\b(?:j[áa]\s+)?(?:est[áa]|est[ãa]o|estava|estavam)\s+(?:j[áa]\s+)?na\s+(?:minha\s+)?conta\b(?!\s+(?:de\s+)?poupan[çc]a)|\bj[áa]\s+(?:tenho|recebi)\s+o\s+dinheiro\b"#
            + #"|钱(?:已经|已|都|终于|也|总算)?(?:在|到|进)(?:了)?(?:我的?)?(?:卡|账户|帐户|余额|零钱|支付宝|微信)(?:里|上)?"#
            // 款项名词 + 金额 + 到了：「保险理赔款 1500 到了」「退款 126 到账了」（zh.arrival 那一条要名词紧挨「到了」）。
            + #"|(?:理赔款|赔偿款|赔款|退款|报销款|押金|保证金|定金|订金|返现|退税)\s*(?:[¥￥]\s*)?"# + n + #"[0-9.,]*\s*(?:块钱|块|元)?\s*(?:已经|已|也|都|终于)?(?:到了|到账了?|回来了|退回来了|打过来了|下来了)"#))
        // ② 收到 / 收回 + 光杆金额（法德西葡；英文那一条在 en.receipt，这里补「for + 一件活儿」）。⚠️ 西语只收第一人称 cobré（「me cobraron」是被收费）。
        out.append(("v31.receipt", #"\b(?:j['’]ai\s+|on\s+m['’]a\s+)?(?:re[çc]u|touch[ée]|encaiss[ée])\s+(?:(?:enfin|bien|d[ée]j[àa])\s+)*"# + latDet + amt
            + #"|(?<!f(?:ü|ue)r\s)(?<!f(?:ü|ue)r)"# + amt + #"\s+(?:(?:f(?:ü|ue)r|von|vom)\s+(?:die|den|das|dem|der|meine[nm]?|mein|ein(?:e[nm]?)?)\s+\p{L}+\s+)?(?:bekommen|erhalten|kassiert|eingenommen|zur(?:ü|ue)ckbekommen|zur(?:ü|ue)ckerhalten|wiederbekommen)\b"#
            + #"|\b(?:cobr[ée]|he\s+cobrado|hemos\s+cobrado|cobramos|recib[íi]|he\s+recibido|hemos\s+recibido|recibimos)\s+"# + latDet + amt
            + #"|\b(?:recebi|recebemos|cobrei|cobr[áa]mos)\s+"# + latDet + amt
            + #"|\b(?:got|received|was\s+paid|got\s+paid|earned|made)\s+"# + det + amt + #"\s+for\s+(?:the|my|a|an|doing|selling|some)\b"#))
        // ③ 收回（第一人称单复数）：「Recuperamos 80 € de la fianza」「Hemos recuperado los 50 €」「Recuperei os 30 €」「recovered £40」。
        out.append(("v31.recovered", #"\b(?:recuper[ée]|recuperamos|hemos\s+recuperado|he\s+recuperado)\s+(?:"# + latDet + amt + #"|(?:el|la|los|las|mi|mis)\s+(?:dinero|fianza|dep[óo]sito|señal|importe))"#
            + #"|\b(?:recuperei|recuper[áa]mos|recuperamos)\s+(?:"# + latDet + amt + #"|(?:o|a|os|as|meu|minha)\s+(?:dinheiro|cau[çc][ãa]o|dep[óo]sito|sinal|valor))"#
            + #"|\b(?:recovered|recouped|clawed\s+back|won\s+back)\s+"# + det + amt))
        // ④ 退款动词带宾语代词 / 第三人称 + 金额 / 被动（西葡法德）。
        out.append(("v31.refund-verb", #"(?<!\bno\s)\b(?:me|nos)\s+(?:l[oa]s?)\s+(?:(?:ha|han|hab[íi]an?)\s+)?(?:devuelto|devolvi[óo]|devolvieron|reembolsado|reembols[óo]|reembolsaron|abonado|abon[óo]|abonaron|ingresado|ingres[óo]|ingresaron|reintegrado|reintegr[óo]|reintegraron|transferido|transfiri[óo]|transfirieron)\b"#
            + #"|\b(?:devolvi[óo]|devolvieron|ha\s+devuelto|han\s+devuelto|reembols[óo]|reembolsaron|reintegr[óo]|reintegraron)\s+"# + latDet + amt
            + #"|\b(?:devolveu|devolveram|reembolsou|reembolsaram|estornou|estornaram|restituiu|restitu[íi]ram|creditou|creditaram)\s+"# + latDet + amt + #"|\b(?:restituiu|restitu[íi]ram)-(?:me|nos)\b"#
            + #"|\b(?:foi|foram|tinha\s+sido|j[áa]\s+foi)\s+(?:(?:finalmente|j[áa]|ja|totalmente|integralmente)\s+)?(?:reembolsad|devolvid|estornad|restitu[íi]d|creditad|ressarcid)[oa]s?\b"#
            + #"|\b(?:devolver|reembolsar|abonar|ingresar|reintegrar)(?:me|nos)(?:l[oa]s?)?\b|\b(?:devolv|reembols|abon|ingres|reintegr)[ée]r(?:me|nos)(?:l[oa]s?)?\b|\b(?:devolvi[óo]|devolvieron|reembols[óo]|reembolsaron|reintegr[óo]|reintegraron)\s+(?:el|la|los|las)\s+(?:dinero|importe|cantidad|cobro)\b"#
            + #"|\b(?:conseguimos|consegu[íi]|logramos|logr[ée]|pudimos|pude)\s+recuperar\b"#
            + #"|\b(?:devolveu|devolveram|reembolsou|reembolsaram|estornou|estornaram|restituiu|restitu[íi]ram|rep[ôo]s|repuseram)(?:-(?:me|nos))?\s+(?:o|a|os|as)\s+(?:dinheiro|valor|montante|quantia|import[âa]ncia)\b|\b(?:rep[ôo]s|repuseram)-(?:me|nos)\b"#
            + #"|\b(?:a|ont)\s+(?:(?:enfin|bien|d[ée]j[àa])\s+)*(?:rembours[ée]|re-?cr[ée]dit[ée]|cr[ée]dit[ée]|restitu[ée]|revers[ée])\s+(?:de\s+)?"# + amt + #"|\b(?:mon|ma)\s+(?:compte|carte|cb)\s+a\s+[ée]t[ée]\s+(?:re-?)?cr[ée]dit[ée]e?\b|\bre-?cr[ée]dit[ée]e?s?\s+de\s+"# + amt
            + #"|\b(?:kam|kamen|kommt|kommen|gab|gibt|gab['’]s|gibt['’]s)\b[^.;!?]{0,30}?"# + amt + #"\s+(?:\p{L}+\s+){0,3}?zur(?:ü|ue)ck\b|"# + amt + #"\s+(?:\p{L}+\s+){1,3}zur(?:ü|ue)ck\s*(?:$|[,.;!?])"#))
        // ⑤ 押金 / 保证金被退回（英文主动句；⛔ 主语是 I / we：「I returned the deposit to the tenant」是我退给别人）。
        out.append(("v31.deposit-back", #"(?<!\bi\s)(?<!\bwe\s)(?<!\bi've\s)(?<!\bwe've\s)\b(?:returned|refunded|gave\s+back|handed\s+back|sent\s+back|paid\s+back|released)\s+(?:my|our|the)\s+(?:(?:security|holding|damage|rental|rent|tenancy|full|whole)\s+)*(?:deposit|bond|money)\b"#
            + #"|\b(?:deposit|bond|money|refund)\s+(?:came|has\s+come|got\s+sent|was\s+sent)\s+back\b"#))
        // ⑥ 公司 / 单位把报销款给了：「work reimbursed my train ticket」「my expenses came through」「差旅费已经报下来了」「差旅费报了」。
        out.append(("v31.reimbursed", #"(?:^|[,;:.!?]\s*)(?!(?:i|we)\b)(?:(?:my|the|our)\s+)?[\p{L}'’\-]+\s+(?:(?:has|have|had|finally|just|already)\s+)*(?:reimbursed|refunded|repaid|compensated)\s+(?:my|our|the)\b"#
            + #"|\b(?:my|the|our)\s+expenses?(?:\s+claim)?\s+(?:came\s+(?:in|through|thru)|have\s+come\s+through|has\s+come\s+through|cleared|landed|arrived|were\s+paid|got\s+paid|paid\s+out|went\s+through|have\s+been\s+paid)\b"#
            + #"|(?:报销|报)(?:款)?(?:已经|已)?(?:下来了|回来了|批了|批下来了|到账了)|费(?:用)?(?:已经|已|都|也)?报(?:销)?了|(?:公司|单位|老板)(?:已经|已|都|也)?(?:给我)?报(?:销)?了"#))
        // ⑥b 请助手「记一笔退款」（held-out 句形描述：pt 一句）—— 记账动词 + 退款名词：拒绝词表里没有的名词（estorno / reintegro / abono / Gutschrift / avoir）照样只问。
        out.append(("v31.log-refund", #"\b(?:regista|registar|registe|anota|anotar|anote|aponta|apontar|lan[çc]a|lan[çc]ar|mete|p[õo]e|apunta|apuntar|registra|registrar|log|record|add|note|enregistre|enregistrer|ajoute|ajouter|trag|erfasse|erfassen|buche|buchen)\b[^.;!?]{0,25}?\b(?:reembolso|estorno|devolu[çc][ãa]o|devoluci[óo]n|reintegro|abono|refund|remboursement|avoir|erstattung|r(?:ü|ue)ckerstattung|gutschrift)\b"#))
        // ⑦ 中奖 / 赢钱（六语）。
        out.append(("v31.winnings", #"\b(?:won|winnings\s+of)\s+"# + det + amt + #"|\bwinnings?\b[^.;!?]{0,20}?"# + amt
            + #"|\b(?:gagn[ée]|remport[ée])\s+"# + latDet + amt
            + #"|"# + amt + #"[^.;!?]{0,30}?\bgewonnen\b|\bgewonnen\b[^.;!?]{0,20}?"# + amt
            + #"|\b(?:gan[ée]|hemos\s+ganado|he\s+ganado|ganamos|me\s+toc(?:[óo]|aron))\s+"# + latDet + amt
            + #"|\b(?:ganhei|ganh[áa]mos|ganhamos|sa[íi]ram-me|saiu-me)\s+"# + latDet + amt
            + #"|(?:中了|中奖|赢了|抽中|抽到|刮中|刮出)(?:了)?\s*(?:[¥￥]\s*)?"# + n))
        // ⑧ 借进来的钱（主会话 NF-v29-2：借来的钱问一句）—— 只认借的是**钱**（「跟朋友借了辆车」⛔）。
        out.append(("v31.borrowed", #"(?:找|问|向|跟|管)\s*\S{1,6}?借(?:了|来|到|过)?\s*(?:[¥￥]\s*)?"# + n + #"[0-9.,一二两三四五六七八九十百千万零〇]*+(?!\s*(?:个|辆|台|部|本|件|张|把|双|只|条|套|次|天|晚|间|位|瓶|盒|袋|包))"#
            + #"|\bborrowed\s+"# + det + amt + #"|\bborrowed\s+(?:some\s+)?money\b|\bemprunt[ée]e?s?\s+"# + latDet + amt
            + #"|\bmir\b[^.;!?]{0,30}?\b(?:geliehen|geborgt|ausgeliehen)\b|\bvon\s+\p{L}+[^.;!?]{0,20}?\b(?:geliehen|geborgt)\b"#
            + #"|\bme\s+(?:ha\s+|han\s+)?prest(?:[óo]|aron|ado)\b|\bped[íi]\s+(?:prestad[oa]s?|un\s+pr[ée]stamo)\b|\bme\s+emprest(?:ou|aram)\b|\bemprest(?:ou|aram)-me\b|\bpedi\s+(?:emprestad[oa]s?|um\s+empr[ée]stimo)\b"#))
        // ⑨ 积分 / 里程换成现金（钱进来）。
        out.append(("v31.points-cash", #"(?:积分|里程|返利|奖励金)\S{0,4}?(?:兑|兑换|换)(?:了|成)?\s*"# + n + #"|兑(?:换)?(?:了|成)\s*"# + n + #"[0-9.]*\s*(?:块钱|块|元)?\s*(?:现金|钱)"#
            + #"|\b(?:redeemed|cashed\s+(?:in|out))\b[^.;!?]{0,40}?\b(?:points|miles|rewards|cashback)\b|\b(?:points|miles|rewards)\b[^.;!?]{0,30}?\b(?:redeemed|cashed\s+(?:in|out)|converted)\b"#
            + #"|\bpoints?\b[^.;!?]{0,20}?\b(?:convertis|[ée]chang[ée]s)\b|\bpunkte\b[^.;!?]{0,20}?\b(?:eingel(?:ö|oe)st|ausgezahlt)\b|\bcanje[ée]\s+(?:los\s+)?puntos\b|\bpuntos\s+canjeados\b|\btroquei\s+(?:os\s+)?pontos\b|\bpontos\s+trocados\b"#))
        // ⑩ 稿费 / 劳务费 / Honorar 这类收入用笼统的「收到」说（held-out 句形描述：de / zh 各一）。⛔ 「Honorar gezahlt / honoraires versés」是我付给别人。
        out.append(("v31.fee-income", #"\b(?:fee|fees|commission|royalties|honorarium)\s+(?:has\s+|have\s+)?(?:received|came\s+in|arrived|landed|cleared)\b|\breceived\s+(?:my|the|a|an|our)\s+(?:\S+\s+)?(?:fee|fees|commission|royalties|honorarium)\b"#
            + #"|\b(?:honorar|gage|provision|verg(?:ü|ue)tung|tantiemen)\b[^.;!?]{0,40}\b(?:erhalten|bekommen|eingegangen|ausgezahlt)\b|\b(?:erhalten|bekommen)\b[^.;!?]{0,20}\b(?:honorar|gage|provision|verg(?:ü|ue)tung)\b"#
            + #"|\b(?:honoraires?|cachet|commission|droits\s+d['’]auteur|piges?)\b[^.;!?]{0,40}\b(?:re[çc]us?|touch[ée]s?|encaiss[ée]s?)\b|\b(?:re[çc]u|touch[ée]|encaiss[ée])\b[^.;!?]{0,20}\b(?:honoraires?|cachet|commission)\b"#
            + #"|\b(?:honorarios|comisi[óo]n|cach[ée])\b[^.;!?]{0,30}\b(?:recibid[oa]s?|cobrad[oa]s?|ingresad[oa]s?)\b|\b(?:cobr[ée]|recib[íi])\b[^.;!?]{0,20}\b(?:honorarios|comisi[óo]n|cach[ée])\b"#
            + #"|\b(?:honor[áa]rios|comiss[ãa]o|cach[êe])\b[^.;!?]{0,30}\b(?:recebid[oa]s?|cobrad[oa]s?)\b|\b(?:recebi|cobrei)\b[^.;!?]{0,20}\b(?:honor[áa]rios|comiss[ãa]o|cach[êe])\b"#
            + #"|(?:收到|拿到|领到|领了|结了)(?:了)?[^，。,.;；!?！？]{0,6}(?:稿费|劳务费|设计费|咨询费|讲课费|课酬|佣金|提成|报酬|酬劳)|(?:稿费|劳务费|设计费|咨询费|讲课费|课酬|佣金|提成|报酬|酬劳)(?:已经|已|也)?(?:到账|到了|发了|结了|打过来了|收到了)"#))
        return out
    }()

    /// 编译一次（`icuHit` 每次现编译，这一层每句记账都要过两遍）。⚠️ 编不过的条目会在这里掉队 —— 永久读者 `moneyInCuePatternsAllCompile` 钉着「条数相等」。
    static let moneyInCueRegexes: [(family: String, regex: NSRegularExpression)] = moneyInCuePatterns.compactMap { entry in
        (try? NSRegularExpression(pattern: entry.pattern, options: [.caseInsensitive])).map { (family: entry.family, regex: $0) }
    }

    /// 安全网的读法（碑在 `moneyInCuePatterns` 末段）：剪备注 → 剪退款描述词 → `spacedNormalize` → 不是钱的阿拉伯数码换成 `#`。
    static func moneyInCueView(_ utterance: String) -> String {
        moneyInMasked(spacedNormalize(refundDescriptorsStripped(notePrior(utterance).remainder)))
    }

    /// 不是钱的阿拉伯数码换成 `#`（等长替换）。钱的选法同 `incomeMoneyUnits`：有带记号的数 ⇒ 只算带记号的；都不带记号 ⇒ 全算（整句只有一个候选时就是它）。
    static func moneyInMasked(_ spaced: String) -> String {
        let spans = incomeMoneySpans(in: spaced)
        let marked = spans.filter(\.marked).map(\.range)
        let money = marked.isEmpty ? spans.map(\.range) : marked
        var chars = Array(spaced.utf16)
        let hash = "#".utf16.first!
        for i in chars.indices where (48...57).contains(chars[i]) && !money.contains(where: { NSLocationInRange(i, $0) }) {
            chars[i] = hash
        }
        return String(decoding: chars, as: UTF16.self)
    }

    /// 命中了哪几族进账线索（诊断与永久读者用；判定只看非空）。输入是已经归一化好的视图（`moneyInCueView`）。
    static func moneyInCueFamilies(_ view: String) -> [String] {
        let range = NSRange(location: 0, length: (view as NSString).length)
        return moneyInCueRegexes.filter { $0.regex.firstMatch(in: view, range: range) != nil }.map(\.family)
    }

    /// ⭐ v29 安全网本体（碑在 `moneyInCuePatterns`）。四道都过才问：
    ///  ① 原句（剪备注后、归一化，不遮数码）上有进账线索 —— 便宜的先跑（不切金额），绝大多数记账句在这一道就走了；
    ///  ② 剪掉退款描述词、遮掉不是钱的数码之后线索仍在（「Added refund protection to the gig tickets for £6.50」剪完一个线索都不剩；
    ///     「got 2 back massages at the spa, £80」遮完 2 就不是钱了）；
    ///  ③ 金额候选恰好一个（`resolve` 同一份口径：剪日期之后的句子）—— 0 个 / ≥2 个本来就起不了可确认草稿；
    ///  ④ 记账那一跳本来不拒（`refusal(for:) == nil`）—— 已有的退款 / 收入 / 未来日期拒绝一个不动，set A 的退款拒绝不会变成问句。
    /// 两个挂点：`AssistantRouterRules.vetoedConfigLanding`（log ⇒ unclear）与 `resolve`（金额 ⇒ nil）。
    static func moneyInNeedsClarification(_ utterance: String) -> Bool {
        let body = notePrior(utterance).remainder
        // ⭐ v31：退款词打错一个字母（refnded / reimbursd / erstatet / gutgeschriben / reembolssado）⇒ 扶正后的句子本来会拒退款或命中线索 ⇒ 同样只问一句。
        if refundTypoNeedsClarification(utterance) { return true }
        guard !moneyInCueFamilies(spacedNormalize(body)).isEmpty,
              !moneyInCueFamilies(moneyInCueView(utterance)).isEmpty else { return false }
        guard amountCandidates(in: dayPrior(body).remainder).count == 1 else { return false }
        return refusal(for: utterance) == nil
    }

    /// ⭐ AW3 ⑯（2026-10-31，NF-v29-6）：这句的金额是不是被**进账那两道网**收走的 —— 钱进来的线索（`moneyInNeedsClarification`）
    /// 或读不出方向的收入名词（`incomeDirectionNeedsClarification`：「小费 20」「Zinsen 12 €」）。
    /// 读者只有 Siri / 快捷指令那一路（`LogSentenceIntent.notConfirmableText`）：草稿没有金额时，这两道网收走的⛔ 再请用户「补金额」——
    /// 补个数就成了一张支出卡，而这句说的可能是钱进来。与 `resolve` 读同一份句子（剪掉备注），两道网本身一个字不动。
    static func amountHeldAsMoneyIn(_ utterance: String) -> Bool {
        let body = notePrior(utterance).remainder
        return moneyInNeedsClarification(body) || incomeDirectionNeedsClarification(body)
    }

    /// ⭐ v31：**拼错的退款词**（held-out 句形描述：en / de 各一句拼错的退款动词，修前同额可确认）。
    /// 一个词只差一步（多打 / 少打 / 打错 / 相邻对调，`AssistantRouterRules.editDistanceAtMostOne`）就是六语的退款 / 报销 / 入账词、而它本身不是那张表里的写法
    /// （也⛔ 不是 `refundTypoStoplist` 里的真词：erstatte / erstatten 是「我报销 / 将报销」、refused / refine 与退款无关）⇒ 扶正后再问：
    /// 扶正的句子会被 `refusal(for:)` 拒成退款、或命中进账线索 ⇒ 只问一句（⛔ 不直接拒：扶正是猜的）。四道闸同安全网（原句不拒、恰好一个金额）。
    static func refundTypoNeedsClarification(_ utterance: String) -> Bool {
        let body = notePrior(utterance).remainder
        let fixed = refundTyposCorrected(body)
        guard fixed != body else { return false }
        guard amountCandidates(in: dayPrior(body).remainder).count == 1, refusal(for: utterance) == nil else { return false }
        return refusal(for: fixed) == .refund || !moneyInCueFamilies(spacedNormalize(fixed)).isEmpty
    }
    static let refundTypoTargets: [String] = ["refunded", "refund", "refunds", "reimbursed", "reimburse", "reimbursement", "credited",
                                              "erstattet", "zurückerstattet", "rückerstattet", "rückerstattung", "erstattung", "gutgeschrieben",
                                              "remboursé", "remboursée", "remboursement", "reembolsado", "reembolsada", "reembolso", "reembolsou",
                                              "devolvido", "devolvida", "devuelto", "estornado", "estorno"]
    static let refundTypoStoplist: Set<String> = ["refused", "refuse", "refuses", "refine", "refined", "refunding", "reimburses", "rebound",
                                                  "erstatte", "erstatten", "erstattest", "rückerstatten", "zurückerstatten", "erstattete",
                                                  "rembourser", "remboursez", "reembolsar", "reembolsos", "devolver", "devolvi", "devuelta", "devueltos",
                                                  "creditor", "credits", "estornar", "estornos"]
    /// 退款词的手误扶正（只换拉丁字母词、只在长度 ≥ 6 时换；碑在 `refundTypoNeedsClarification`）。
    static func refundTyposCorrected(_ text: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"\p{L}+"#) else { return text }
        let ns = text as NSString
        var out = ""
        var last = 0
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let token = ns.substring(with: match.range)
            let lower = token.lowercased()
            var replacement = token
            if lower.count >= 6, !lower.unicodeScalars.contains(where: { (0x4E00...0x9FFF).contains($0.value) }),
               !refundTypoTargets.contains(lower), !refundTypoStoplist.contains(lower),
               let target = refundTypoTargets.first(where: { AssistantRouterRules.editDistanceAtMostOne(Array(lower), Array($0)) }) {
                replacement = target
            }
            out += ns.substring(with: NSRange(location: last, length: match.range.location - last)) + replacement
            last = NSMaxRange(match.range)
        }
        out += ns.substring(from: last)
        return out
    }

    // MARK: 4.1e v29 收入族的四条永久读者回归（2026-10-31）
    //
    // 集成构建（A2 v26）上红、main 4fccac33 上绿的四条收入族单测：`AiAuditSentenceIncomeTests.incomeIsRefused`（「payday! 2800 landed」）、
    // `B097Round7IncomeNumberTests.round7MoneyInIncomeClauseStaysIncome`（「I was paid 2000 on the 25th」）、`…round7CardAmountIsTheSaidExpense`
    // （「I was paid 2 visits by the bailiffs and had to pay £300」「Me pagaron el día 25 y pagué la factura de la luz, 60 €」）、
    // `LedgerSentenceDateDirectionTests.legacyAndNewIncomeUseTheSameMoneyUnit`。病因都在 fce2311c（日期数码隔离 + 收入形状只认带钱单元）
    // 与付款主体那一批（`thirdPartyPaymentNeedsClarification` / `moneyAgencyNeedsClarification`）；下面四个函数是本轮的窄修法，碑写在各自身上。
    // ⚠️ 前三条本轮转绿；第四条的两句中文（「工资到账晚了3天，咖啡花了37元」「薪水发了2次，停车付了37元」）还红：一是「3天」的 3 仍是金额候选
    //    （数码那张量词表没有「天」），二是 `thirdPartyPaymentNeedsClarification` 的中文主语读者把「工资到账晚了3天，咖啡」整段当付款人 ——
    //    那个函数归 v28（付款人规则 U-1），量词表归金额读者那一批；本轮⛔ 动，交接写在 v29 证据目录的 new-findings。

    /// 绝对日期那几段换成空格（`refusal(for:)` 只拿它判「剪掉日期之后是不是收入」，碑在那里）。
    static func datesBlanked(_ text: String) -> String {
        let ranges = absoluteDateRanges(in: text).sorted { $0.location > $1.location }
        let ns = NSMutableString(string: text)
        for r in ranges where NSMaxRange(r) <= ns.length {
            ns.replaceCharacters(in: r, with: String(repeating: " ", count: r.length))
        }
        return ns as String
    }

    /// ⭐ 收入小句里的日号（`resolve` 用，碑在那里）：绝对日期落在一个**自己没有钱、却点名「付给我」**的单元里
    /// （`incomeClauseUnitRanges` × `incomeMoneySpans` × `mentionsIncomePayeeIsMe`）⇒ 数一个。别的日期一个不数。
    /// 病例：B097 r7 永久读者 `round7CardAmountIsTheSaidExpense`「Me pagaron el día 25 y pagué la factura de la luz, 60 €」期望金额空 + multipleAmounts ——
    /// fce2311c 起日期里的数⛔ 是金额候选，这一句只剩 60 一个候选、草稿层起一张可确认的 60（main 4fccac33 是两个候选、问一句）。
    /// ⛔ 「3/5 lunch 12」「24/7 gym 30」「café 17 € el día 4」「Argos 29.99, 7 Aug」一个不数（B097 ⑦ `noEvidenceKeepsTheAmount` 钉着前两句的金额）。
    static func incomeClauseDateCount(in text: String) -> Int {
        let spaced = spacedNormalize(text)
        let dates = absoluteDateRanges(in: spaced)
        guard !dates.isEmpty else { return 0 }
        let ns = spaced as NSString
        let money = incomeMoneySpans(in: spaced).map(\.range)
        let units = incomeClauseUnitRanges(spaced)
        return dates.filter { date in
            guard let unit = units.first(where: { NSIntersectionRange($0, date).length > 0 }),
                  !money.contains(where: { NSIntersectionRange($0, unit).length > 0 }) else { return false }
            return mentionsIncomePayeeIsMe(ns.substring(with: unit))
        }.count
    }

    /// ⭐ 收入名词**单独成一个单元**（叹号 / 冒号 / 逗号切开），紧跟的那个单元**只有金额 + 「到了」**（landed / came in / arrived / in / cleared /
    /// 到账 / 入账 / tombé / reçu / eingegangen / da / llegó / ha llegado / caiu / chegou / entrou）⇒ 收入。
    /// 病例：`AiAuditSentenceIncomeTests`「payday! 2800 landed」—— fce2311c 把收入整词限定在带钱单元里之后，「payday」与「2800 landed」被叹号切进两个单元，
    /// 整句落回 nil、记账那一跳起一张 2800 的支出草稿（main 4fccac33 是收入拒绝）。
    /// 两道窄闸：① 名词那个单元里⛔ 有别的实词（「Payday, so I treated myself」）；② 钱那个单元里⛔ 有消费说法（「Payday! Treated myself to a £50 dinner」
    /// 钱那个单元是「treated myself to a £50 dinner」）。发薪名词当时间锚（`payAnchorExempt`）时⛔ 算。
    static func incomeHeaderBeforeMoney(_ text: String, payAnchorExempt: Bool) -> Bool {
        let spaced = spacedNormalize(text)
        let ns = spaced as NSString
        let ranges = incomeClauseUnitRanges(spaced)
        let money = incomeMoneySpans(in: spaced).map(\.range)
        guard ranges.count >= 2, !money.isEmpty else { return false }
        let header = #"^\s*(?:(?:it'?s|its|finally|yay|woo+|hooray|happy|today\s+is|today's|ah|oh)\s+)*(?:pay\s*day|salary(?:\s+day)?|wages?|pay\s*cheque|paycheck|bonus|pension|dividends?|jour\s+de\s+paie|paie|salaire|zahltag|gehalt|lohn|d[íi]a\s+de\s+cobro|n[óo]mina|sueldo|dia\s+de\s+pagamento|ordenado|sal[áa]rio|发工资了?|发薪(?:日|了)?|工资(?:日|到了)?|薪水)\s*[!！.。]*\s*$"#
        let arrival = #"^\s*(?:[£$€¥￥]\s*)?\d[\d.,]*\s*(?:k|[£$€¥￥]|eur(?:os?)?|gbp|pounds?|quid|块钱|块|元)?\s*(?:(?:just|finally|has|have|already|now|safely|sont|est|sind|ist|ya|já|ja)\s+)*"#
            + #"(?:landed|arrived|came\s+in|is\s+in|in|cleared|hit|到账了?|到了|入账了?|进账了?|tomb[ée]e?s?|arriv[ée]e?s?|re[çc]ue?s?|eingegangen|da|angekommen|lleg[óo]|llegaron|ha\s+llegado|han\s+llegado|caiu|ca[íi]ram|chegou|chegaram|entrou|entraram)?"#
            + #"(?:\s+(?:in|into|on|na|no|en|auf|aufs|sur)\s+(?:(?:my|the|a|o|mi|la|mon|ma|meu|minha|mein|meinem|meine|meiner|das|dem)\s+)?(?:account|card|bank|conta|cart[ãa]o|cuenta|tarjeta|konto|karte|compte|carte))?\s*[!！.。]*\s*$"#
        for (i, r) in ranges.enumerated() where i + 1 < ranges.count {
            let next = ranges[i + 1]
            guard !money.contains(where: { NSIntersectionRange($0, r).length > 0 }),
                  money.contains(where: { NSIntersectionRange($0, next).length > 0 }) else { continue }
            let head = ns.substring(with: r)
            guard AssistantRouterRules.icuHit(header, head) else { continue }
            if payAnchorExempt, AssistantRouterRules.icuHit(#"pay\s*day|发工资|发薪"#, head) { continue }
            let tail = ns.substring(with: next)
            if outgoingExpenseFrame(tail) { continue }
            if AssistantRouterRules.icuHit(arrival, tail) { return true }
        }
        return false
    }

    /// 「paid … a visit / compliments / attention / tribute（by X）」这个**惯用语**整段换成空格（`resolve` 拿它给付款主体两道闸 —— 第三方付款 / 收款标签 ——
    /// 再问一遍，两遍都问才问）—— 它不是付钱，后面那个 by X 也不是付款人。病例：B097 r7 永久读者 `round7CardAmountIsTheSaidExpense`「I was paid 2 visits by the bailiffs and had to pay £300」
    /// 期望一张 300 的草稿；付款主体那一批（A2 v6…v24）把「paid … by the bailiffs」读成「法警付的钱」、把「i was paid」读成收款标签 ⇒ 金额空（main 4fccac33 是 300）。
    /// 惯用语的认法与收入形状同一份（`paidIdiomGuard`，B097 第 6 轮）；by 后面至多四个词、遇到连词 / 句读就停。
    static func paidIdiomBlanked(_ text: String) -> String {
        let idiom = #"(?i)\bpaid(?=\s+(?:(?:me|us|him|her|them|you)\s+)?(?:(?:\d+|#+)\s+)?(?:(?!(?:for|by|from|to|in|into|on|at|with|via|per|as|after|before|over|under|than|and|but|so|then|or)\b)[a-z']+\s+){0,3}?(?:visits?|compliments?|calls?|attention|tribute|homage|respects?|heed|lip service)\b)\s+(?:(?:me|us|him|her|them|you)\s+)?(?:(?:\d+|#+)\s+)?(?:[a-z']+\s+){0,3}?(?:visits?|compliments?|calls?|attention|tribute|homage|respects?|heed|lip service)\b(?:\s+by\s+(?:(?!(?:and|but|so|then|or|to|for|about|over|with)\b)[\p{L}'’-]+\s*){1,4})?"#
        guard text.lowercased().contains("paid") else { return text }
        return text.icuReplacingOccurrences(of: idiom, with: " ", options: .regularExpression)
    }

    /// ⭐ NF-v29-1（v30 合并 v28 / v29 后收口，2026-10-31）：句首那一小句若是一句**自己说完的进账事实**（收入名词 + 进账说法，
    /// ⛔ 没有付款谓词）——「工资到账晚了3天，咖啡花了37元」「薪水发了2次，停车付了37元」——剪掉它、只留逗号 / 分号后面那一截。
    /// `resolve` 拿它给付款主体两道闸（第三方付款 / 收款标签）再问一遍，与原句、剪惯用语的视图**都要问才问**（剪掉的只是另一件事，
    /// ⛔ 不会新添一个问句）。两个闸的函数一个字没动（`thirdPartyPaymentNeedsClarification` 归 v28 / v28.1）。
    /// ⚠️ 只认句首的进账事实：「给妈妈买了药，花了 50」逗号前是一笔购买（有付款谓词），原样返回；剪完逗号后是人（「小王花了 30」）照旧问。
    static func leadingIncomeFactClauseStripped(_ text: String) -> String {
        guard let cut = text.firstIndex(where: { "，,；;".contains($0) }) else { return text }
        let head = String(text[..<cut])
        let incomeNoun = #"(?:工资|薪水|薪资|奖金|年终奖|提成|分红|报酬|稿费|津贴|补贴|过节费)"#
        let incoming = #"(?:到账|进账|入账|收到|发了|发放|打来|转来|到了|打给我|转给我)"#
        guard AssistantRouterRules.icuHit(incomeNoun, head), AssistantRouterRules.icuHit(incoming, head),
              !AssistantRouterRules.icuHit(paymentPredicatePattern, head) else { return text }
        let rest = String(text[text.index(after: cut)...]).trimmingCharacters(in: .whitespacesAndNewlines)
        return rest.isEmpty ? text : rest
    }

    /// 这一句踩到边界了吗（**措辞档**，零模型调用，跑在模型前面）。
    ///
    /// ⚠️ **备注那一段先剪掉**（波 3 · B3-01）：备注是用户**引用**的一段话，
    /// 「星巴克 32，备注：上次那笔退款还没到」里的「退款」说的是**另一笔**账 ——
    /// 不剪就是一次误拒，而这条链路上误拒的代价是「我明明在记一笔却被顶回来」。
    /// ⚠️ 没有备注标记时剪出来的串与入参**逐字节相同** ⇒ 零行为改动是结构性的。
    static func refusal(for utterance: String) -> LedgerSentenceRefusal? {
        let originalBody = notePrior(utterance).remainder
        // ⭐ 否定的退款**形容词**（2026-09-07）：「non-refundable deposit £200」「买了张不退款的票 200」说的是这笔钱**退不了**，
        //    不是一次退款 —— 先剪掉再查表。⛔⛔ 只剪形容词形态（对抗验伪）：裸 `no refund` / 裸「不退」不剪 ——
        //    「still no refund from them」「商家不退我钱」照旧拒（那是在说一次退款没到）。
        return refusal(ofBody: refundDescriptorsStripped(originalBody))
    }

    /// `refusal(for:)` 的正文判据（入参是剪过备注与描述词的正文）。⚠️ v28 只把它从 `refusal(for:)` 里原样抽出来，一个字的判据没改 ——
    /// 唯一的第二个读者是范围 D 的对照（`refundDescriptorStripAloneLiftsRefusal`：同一套判据分别跑「只剪 v26 表」与「连 v27 表一起剪」两个正文）。
    static func refusal(ofBody remainder: String) -> LedgerSentenceRefusal? {
        // ⭐ v29（2026-10-31）：绝对日期照旧落 unsupportedDate —— 唯一例外是剪掉日期之后这一句本来就拒成**收入**（B097 r7 永久读者
        //    `round7MoneyInIncomeClauseStaysIncome`「I was paid 2000 on the 25th」：fce2311c 起被日期这一档抢成 unsupportedDate）。
        //    收入拒绝说的是「这笔钱是进来的、不记成支出」，比「去表单里选日期」更准（后者是在引导用户把它记成一笔支出）。
        //    ⛔ 退款不跟进：`refusal(for:) == .refund` 是 v27 路由接手的第 ④ 道闸（`moneyBackFactNeedsLogRoute`），带日期的门 A 还款句会因此被改路由。
        //    合并 v28 时（2026-10-31）：v28 把正文判据抽成了这个函数，v29 这一段随之挪到这里；剪掉日期后的复判转调 `refusal(ofBody:)`
        //    （备注与描述词已经剪过，再剪一遍是同一个串）—— 范围 D 那个对照读者因此两个正文各自按自己的剪法复判。
        if !absoluteDateRanges(in: remainder).isEmpty {
            let undated = datesBlanked(remainder)
            guard absoluteDateRanges(in: undated).isEmpty else { return .unsupportedDate }
            return refusal(ofBody: undated) == .income ? .income : .unsupportedDate
        }
        let text = AssistantRouterRules.normalize(remainder)
        let incomeUnits = incomeMoneyUnits(spacedNormalize(remainder))
        // ⭐⭐ 发薪名词当**时间锚**（2026-09-08 盲写 dev 批）：「借给小王 500 等发工资再还」「lent Tom 50, back on payday」——
        //    这里的「发工资 / payday」说的是**哪天还**，不是钱到了；补之前第一句本机实跑 REFUSED income（一句借出被拒成收入）。
        //    ⛔⛔ 判据是**豁免**，⛔ 不是把那一段从句子里剪掉（对抗验伪打穿的就是剪除那一版：「发工资才 3000 元」里
        //    「才」被当成连词剪掉，剪完全句再没有一个收入词 ⇒ 一张 3000 的支出草稿，方向反）。三道闸缺一不豁免：
        //    ① 命中的收入证据**只有**发薪名词这一档（到账 / 进账 / got paid / salary 照旧拒）；
        //    ② 句里有借贷 / 还款标记（借给 / 借走 / 欠 / 还我 · lent / owe / pay back / back）；
        //    ③ 发薪名词带着「就 / 再 / 才 / 以后 + 还|给|转|付」或「on / by / until / next payday」的动词搭配。
        //    实测：「发工资才 3000 元」「2800 landed on payday」无借贷标记 ⇒ 照拒；「借给小王 500 等发工资再还」⇒ nil。
        let payAnchorExempt = payNounIsTimeAnchor(remainder)
        // ⭐ 回款那半句里的未来日期不算（2026-09-07 盲写批，碑在 `repaymentPromiseFuturePatterns`）——
        //   只影响 `.futureDate` 那一档的扫描串，退款 / 周期 / 收入照旧扫整句。
        let futureScan = repaymentPromiseStripped(text, remainder: remainder)
        for entry in refusalMarkers {
            let scan = entry.refusal == .futureDate ? futureScan : text
            // ⭐ 2026-09-08：周期词在**对比 / 吐槽框架**里、或这一笔**已经划走**（「方代扣了8653.2 每个月都肉疼」
            //    「insurance went out this morning 187 same as every month」）⇒ 它是今天的一笔账，不是一条周期账；
            //    ⛔ 别用 `.recurringEntry` 那一档把它挡回去。判据与路由那一跳共用（`AssistantRouterRules.recurrenceIsBackground`）。
            if entry.refusal == .recurringEntry, AssistantRouterRules.recurrenceIsBackground(remainder) { continue }
            for marker in entry.markers
            where scan.contains(AssistantRouterRules.normalize(marker)) {
                if entry.refusal == .refund, !occursAsWord(marker, in: remainder) { continue }
                if entry.refusal == .income {
                    if payAnchorExempt, payNounMarkers.contains(marker) { continue }
                    guard incomeUnits.contains(where: { AssistantRouterRules.normalize($0).contains(AssistantRouterRules.normalize(marker)) }) else { continue }
                }
                // ⭐ 周期词当修饰语用时不拒（2026-09-07，碑在 `recurrenceWordIsDescriptor`）。
                if entry.refusal == .recurringEntry, recurrenceWordIsDescriptor(marker, in: remainder) { continue }
                // ⭐ 费用名词前面 ≤3 字内有已发生的动词 ⇒ 付了一次这种费（「续了年费 96」「交了话费月费 58」），不拒。
                //    ⚠️ 动词在名词**前后**都算（「续了年费」「notion**年费续了** $96」—— 后者正是 bd-sz-05 的写法）。
                if entry.refusal == .recurringEntry, ["年费", "月费", "月租"].contains(marker),
                   remainder.icuRange(of: #"(?:交了|续了|付了|缴了|扣了|交过|续过|付过).{0,12}"# + marker
                                       + #"|"# + marker + #".{0,12}(?:交了|续了|付了|缴了|扣了|交过|续过|付过)"#,
                                   options: .regularExpression) != nil { continue }
                return entry.refusal
            }
        }
        if incomingRefundShape(remainder) { return .refund }
        // ⭐ v27：钱回到我手里的六语形状（碑在 `moneyBackRefundShape`）—— 排在收入那几族**之前**：
        //    「Mir wurden 12,50 € gutgeschrieben, weil Rewe doppelt abgebucht hatte」是多扣的钱退回来，⛔ 不是收入。
        if moneyBackRefundShape(remainder) { return .refund }
        if incomeByDirection(remainder) { return .income }
        // ⭐ 收入的拉丁整词（2026-09-06）：排在表**之后**，与表内 `.income` 同一档、同一优先级
        //    （表里前三档先命中的照旧先赢）。
        if incomeWordMarkers.contains(where: { marker in incomeUnits.contains { occursAsWord(marker, in: $0) && !outgoingExpenseFrame($0) && !incomeNounIsBackground($0) } && !(payAnchorExempt && marker == "payday") }) {
            return .income
        }
        if incomeUnits.contains(where: legacyIncomeAmountShape) { return .income }
        // ⭐ v29：收入名词单独成一个单元 + 紧跟的单元只有金额与「到了」（碑在 `incomeHeaderBeforeMoney`）。
        if incomeHeaderBeforeMoney(remainder, payAnchorExempt: payAnchorExempt) { return .income }
        // ⭐ B097 ①（2026-10-19）：付钱的角色 + 动词 + 数**不紧挨** / 被动 / 倒装 / 「从角色那儿收到」的六语形状（碑在 `incomeShapePatterns`）。
        if mentionsIncomeShape(remainder) { return .income }
        // ⭐ B097 ① 审查修补（同日）：**繁 → 简折叠**后再查一遍收入那几族（「收到媽媽轉來的 500 元生活費」此前不拒 —— 表里只有简体「转来」）。
        //   ⚠️ 只是析取（原文命中照旧算），只查收入：ICU 折叠在简体上不是恒等（「份子」→「分子」），别的族换成折叠串可能丢掉原文命中；
        //   收入这几族的词与形状在简体上都是折叠的不动点 ⇒ 只会多认繁体写法。同一份折叠见 `LedgerQueryRules.hantFolded`。
        let folded = LedgerQueryRules.hantFolded(remainder)
        if folded != remainder, foldedTextIsIncome(folded, payAnchorExempt: payAnchorExempt) { return .income }
        return nil
    }

    /// 明确钱进来的剩余族：倒装入账、卖出所得、薪资/小费/利息标签。只有带钱单元参加。
    static func incomeByDirection(_ text: String) -> Bool {
        let units = incomeMoneyUnits(spacedNormalize(text))
        return units.contains { unit in
            if outgoingExpenseFrame(unit) { return false }
            if AssistantRouterRules.icuHit(#"(?:收到|收了|收取了|收到了).{0,16}(?:房租|租金|定金|订金|货款|稿费|报酬)|(?:微信|支付宝)?收款\s*(?:[¥￥$£€]|[0-9])|(?:房租|租金|货款|稿费|奖金).{0,12}(?:到账|入账)|(?:到账|入账).{0,12}(?:房租|租金|货款|稿费|奖金)"#, unit) { return true }
            if AssistantLexiconL10n.sIncomeAmountFollowsPatterns.all.contains(where: { AssistantRouterRules.icuHit($0, unit) }) { return true }
            let hasNoun = hasIncomeMoneyNoun(in: unit)
            let incoming = incomingDirectionWords
            if hasNoun, incoming.contains(where: { occursAsWord($0, in: unit) }) { return true }
            // 明确班次/晚间收入标签按收入拒；裸的双向名词本身不授权钱流方向。
            if hasNoun, !incomeNounIsBackground(unit),
               ["tonight", "this shift", "earnings", "de la soirée", "del turno", "de hoy", "de hoje"].contains(where: { occursAsWord($0, in: unit) }) { return true }
            guard !mentionsIncomeShapeBillWord(unit) else { return false }
            let shapes = [
                #"\b(?:sold(?!\s+out)|selling)\b.{0,70}\b(?:for|got|gave|earned|brought)\b"#,
                #"\b(?:j'ai\s+vendu|vend[íi]|vendi|he\s+vendido)\b|\bich\s+habe\b.{0,70}\bverkauft\b"#,
                #"(?:卖了|卖掉|售出|卖出|转卖|卖给|被(?:人)?买走).{0,40}(?:收|得|赚|元|块|镑|欧|[0-9])"#,
                #"\b(?:in\s+from|into\s+my\s+account|received\s+from|re[çc]u\s+de|recebi\s+de|recib[íi]\s+de)\b"#,
                #"\b(?:mein\w*|meu|minha|mi\s+viejo|mon\s+ancien)\b.{0,70}\b(?:bekommen|erhalten|vendu|vendí|vendi|vendido)\b"#,
            ]
            return shapes.contains { AssistantRouterRules.icuHit($0, unit) }
        }
    }

    /// 没有方向的薪资/小费/利息名词不借主币种包装成支出；请用户说明实际付出金额。
    static func incomeDirectionNeedsClarification(_ text: String) -> Bool {
        incomeMoneyUnits(spacedNormalize(text)).contains { unit in
            return hasIncomeMoneyNoun(in: unit)
                && !outgoingExpenseFrame(unit) && !incomeNounIsBackground(unit) && !incomeByDirection(unit)
        }
    }

    // 主体证明、并列主语边界和多谓词守卫共用全部付款/消费谓词，不让 spent / 花了落在另一套表外。
    static let expenseVerbsEN = #"(?:paid|transferred|wired|spent|bought|left|gave|settled|filled|grabbed|got\s+hit\s+with)"#
    static let expenseParticiplesFR = #"(?:pay[ée]|vir[ée]|vers[ée]|d[ée]pens[ée]|achet[ée]|laiss[ée]|r[ée]gl[ée])"#
    // ⭐ v28.1：gezahlt / beglichen / übernommen / spendiert 同样是「付了」—— 修前「beim Bäcker hat meine Mutter 6 € gezahlt」
    //   「Mittagessen Jonas hat 14 € gezahlt」根本不过主体判据，是可确认的支出草稿（v26 / v27 / v28 都写）。
    static let expenseParticiplesDE = #"(?:bezahlt|gezahlt|beglichen|(?:ü|ue|u)bernommen|spendiert|[üu]berwiesen|gekauft|ausgegeben|gegeben)"#
    static let expenseVerbsESPT = #"(?:pagu[ée]|paguei|pag[oó]|pagaron|pagou|pagaram|pagamos|pag[áa]mos|gastei|gast[éeó]|gastou|gastaron|gastaram|compr[éeó]|comprei|comprou|compraron|compraram|dej[éeó]|deixei|deixou|ha\s+pagado|han\s+pagado|he\s+pagado|hemos\s+pagado|acab(?:o|a|an|amos|[áa]is)\s+de\s+abonar)"#
    static let expenseVerbsCJK = #"(?:垫付了|支付了|付了|花了|买了|交了|转了|给了小费)"#
    static let paymentPredicatePattern = #"\b(?:"# + [expenseVerbsEN, expenseParticiplesFR, expenseParticiplesDE, expenseVerbsESPT, #"cobrou-me"#].joined(separator: "|") + #")\b|"# + expenseVerbsCJK

    /// 完成付款的角色与金额共证；只读原句，不靠付款词干或成本数字单独开域。
    static func completedPaymentRoleIsProved(_ unit: String) -> Bool {
        let money = incomeMoneySpans(in: unit)
        guard money.count == 1, !paymentStatusIsDenied(unit) else { return false }
        // 新形态不借前一个付款人授权另一付款谓词，否认/撤回仍由调用处先行裁定。
        let predicates = (try? NSRegularExpression(pattern: paymentPredicatePattern, options: [.caseInsensitive]))?
            .numberOfMatches(in: unit, range: NSRange(unit.startIndex..., in: unit)) ?? 0
        guard predicates <= 1 else { return false }
        let ns = unit as NSString
        let before = ns.substring(to: money[0].range.location).trimmingCharacters(in: .whitespacesAndNewlines)
        let after = ns.substring(from: NSMaxRange(money[0].range))
        let symbol = #"\s*\p{Sc}?\s*$"#
        // 完成体 + 第一人称；régler / abonar 的未完成词干本身从不授权记账。
        if AssistantRouterRules.icuHit(#"^j['’]ai\s+r[ée]gl[ée]"# + symbol, before)
            || AssistantRouterRules.icuHit(#"^(?:yo\s+)?acabo\s+de\s+abonar"# + symbol, before) { return true }
        // 单一物品的成本紧接完成支付状态；所有者、付款人或并列主语不能被吞进物品名。
        if predicates == 0, AssistantRouterRules.icuHit(#"^das\s+[\p{L}'’\-]+\s+hat"# + symbol, before),
           AssistantRouterRules.icuHit(#"^\s*(?:[a-z]{3}\s+|\p{Sc}\s*)?gekostet\s*,\s*die\s+zahlung\s+ist\s+durch\b"#, after) { return true }
        // 商户收取了“我”的费用，并且本人明确持有付款收据；商户是施事，me 是支出者。
        if AssistantRouterRules.icuHit(#"^(?:a|o)\s+(?:[\p{L}'’\-]+\s+)+cobrou-me"# + symbol, before),
           !AssistantRouterRules.icuHit(#"\b(?:n[ãa]o|nunca|nem)\b"#, before),
           AssistantRouterRules.icuHit(#"\be\s+j[áa]\s+tenho\s+o\s+recibo\s+do\s+pagamento\b"#, after) { return true }
        return false
    }

    /// 只在原有路由均未命中时提供新付款证据；原有拒绝、单价、撤单及归属守卫必须全部通过。
    static func completedPaymentRouteIsProved(_ text: String) -> Bool {
        let body = notePrior(text).remainder
        let normalized = spacedNormalize(dayPrior(body).remainder)
        guard amountCandidates(in: normalized).count == 1,
              completedPaymentRoleIsProved(normalized) else { return false }
        guard !AssistantRouterRules.hasQuestionShape(body), refusal(for: body) == nil,
              !quotesUnitPrice(body), !amountNeedsClarification(body), !logRequestIsWithdrawn(body),
              !thirdPartyPaymentNeedsClarification(body), !moneyAgencyNeedsClarification(body),
              !nonTransactionAmountNeedsClarification(body) else { return false }
        // 完成回执可能是无金额尾句。整句只有一个金额且所有归属守卫已通过，才能共同作证。
        return true
    }

    static let incomingDirectionWords = ["got", "received", "earned", "came in", "landed", "arrived", "in from", "into my account", "paid me", "got paid",
                                         "收到", "收了", "到账", "进账", "入账", "抢到", "赚了", "挣了", "reçu", "recu", "touché", "encaissé", "arrivé",
                                         "bekommen", "erhalten", "eingegangen", "ist da", "kam rein", "recibí", "recibi", "cobré", "cobre", "cayó", "cayo", "gané", "gane", "ingresó",
                                         "recebi", "caiu", "entrou", "ganhei", "creditado"]

    static let paymentAgentFamilies: [(predicate: String, marker: String, personalActor: String)] = [
        (#"\b"# + expenseVerbsEN + #"\b"#, #"\bby\s+"#, #"^(?:me|myself)$"#),
        (#"\b"# + expenseParticiplesFR + #"\b"#, #"\bpar\s+"#, #"^(?:moi|moi[- ]m[êe]me)$"#),
        (#"\b"# + expenseParticiplesDE + #"\b"#, #"\bvon\s+"#, #"^(?:mir|mir\s+selbst)$"#),
        (expenseVerbsCJK, #"(?:的)?是\s*"#, #"^(?:我|我自己|我本人|本人)$"#),
    ]

    /// 所有格请客说明本身指明费用归属；my 是本人，其他所有者/共同所有者需确认金额。
    static let paymentSponsorPattern: String = {
        // 付款谓词/宾语介词不能被贪进所有者姓名；保留局部语法关系供后续区分商品与付款归属。
        let word = #"(?!(?:for|on|"# + expenseVerbsEN + #")(?:\s|$))[\p{L}][\p{L}'’\-]*"#
        return #"(?<![\p{L}\p{N}])((?:"# + word + #"(?:\s+"# + word + #")*)(?:['’]s|(?<=s)['’])|my|our|your|their|his|her)\s+(?:[\p{L}][\p{L}'’\-]*\s+)*treat\b"#
    }()

    static func paymentSponsorOwners(_ text: String) -> [(owner: String, personal: Bool, denied: Bool)] {
        guard let regex = try? NSRegularExpression(pattern: paymentSponsorPattern, options: [.caseInsensitive]) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { hit -> (owner: String, personal: Bool, denied: Bool)? in
            let prefix = ns.substring(to: hit.range.location)
            // “paid … for/on NP treat”或直接付款/购买谓词的宾语是买了什么，不能据NP所有者改判谁付钱。
            // 这只排除该局部宾语关系；真正付款主体仍由下面同一个完整actor读者核验。
            let objectRelation = AssistantRouterRules.icuHit(#"\b(?:for|on|"# + expenseVerbsEN + #")\s*$"#, prefix)
                && AssistantRouterRules.icuHit(#"\b"# + expenseVerbsEN + #"\b"#, prefix)
            if objectRelation { return nil }
            let owner = ns.substring(with: hit.range(at: 1)).lowercased()
            let suffix = ns.substring(with: NSRange(location: NSMaxRange(hit.range(at: 1)),
                                                   length: NSMaxRange(hit.range) - NSMaxRange(hit.range(at: 1))))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            // my 后任意修饰语也可能是另一个主体；只给完整 my / my own treat 本人证明。
            let personal = owner == "my" && AssistantRouterRules.icuHit(#"^(?:own\s+)?treat$"#, suffix)
            // 否定只读这个所有权短语的前置片段/紧接的归属更正；“my treat, no tip”不否定付款人。
            let after = ns.substring(from: NSMaxRange(hit.range))
            let denied = AssistantRouterRules.icuHit(#"\b(?:not|never|isn['’]?t|wasn['’]?t)(?:\s+(?:really|actually|ever|just|necessarily))*\s*$"#, prefix)
                || AssistantRouterRules.icuHit(#"^\s*(?:is|was)\s+(?:not|never)\s+mine\b"#, after)
            return (owner, personal, denied)
        }
    }

    /// 付款状态必须绑定支付/购买谓词或明确的待付结构；不能把任意 no/not 当作未付款。
    /// 只在付款归属视图使用，不改收入分句、金额区间或原句本身。
    static func paymentStatusIsDenied(_ text: String, precedingMoneyFact: String? = nil) -> Bool {
        let patterns = [
            #"(?:还|仍|尚)(?:没有|没|未)(?:付|支付|付款|转|购买|买)|(?:还|仍)?(?:等|待)[^，,。；;！？!?\n]*?(?:再|才)(?:付|支付|付款|转)|(?:没有|没|未)(?:付钱|付款|支付|购买)|(?:不是|并非)我(?:付|支付|转)"#,
            #"\b(?:i|we)\s+(?:have\s+not|haven['’]?t|had\s+not|hadn['’]?t|did\s+not|didn['’]?t|never)\s+(?:(?:actually|really|ever|yet)\s+)*(?:paid|pay|bought|buy|purchased|purchase|transferred|transfer)\b"#,
            // or 协调在同一否定辅助动词下；不跨 but/and/then 借否定去否决另一肯定付款事实。
            #"\b(?:i|we)\s+(?:have\s+not|haven['’]?t|had\s+not|hadn['’]?t|did\s+not|didn['’]?t)\b(?:(?!\b(?:but|and|then)\b)[^.;!?\n])*?\bor\s+(?:paid|pay|bought|buy|purchased|purchase|transferred|transfer)\b"#,
            #"\b(?:unpaid|not\s+(?:yet\s+)?paid|(?:still\s+)?waiting\s+to\s+be\s+paid|(?:payment|transfer)\s+(?:is\s+)?(?:still\s+)?pending)\b"#,
            #"\bje\s+(?:dois|devrai)\s+(?:encore|toujours)\b[^.;!?\n]*?\b(?:r[ée]gler|payer)\b|\b(?:n['’](?:ai|a)|ne\s+(?:l['’])?ai)\s+pas\b[^.;!?\n]*?\b(?:pay[ée]|r[ée]gl[ée]|valid[ée]\s+le\s+paiement)\b"#,
            #"\b(?:noch\s+)?nicht\s+(?:gekauft|bezahlt|[üu]berwiesen)\b|\b(?:gekauft|bezahlt|[üu]berwiesen)\s+(?:habe|hatte)\s+ich\s+(?:(?:ihn|sie|es|den\s+betrag|bisher|noch|aber)\s+)*(?:nicht|nie)\b|\bich\s+habe\b[^.;!?\n]*?\b(?:noch\s+)?nicht\s+(?:gekauft|bezahlt|[üu]berwiesen)\b"#,
            #"\b(?:queda\s+por\s+pagar|(?:a[úu]n|todav[íi]a)\s+no\s+he\s+(?:pagado|hecho\s+la\s+transferencia))\b"#,
            #"\b(?:por\s+pagar|n[ãa]o\s+(?:fiz\s+a\s+compra|foi\s+feito|paguei|efetuei\s+o\s+pagamento))\b"#,
            // 明确否认本人付款角色；不把否定商品、费用项目或普通备注当作付款失败。
            #"\b(?:nicht|nie)\s+von\s+mir\b|\b(?:ich\s+war\s+es\s+nicht|nicht\s+ich)\b"#,
            #"(?:没|没有|未)(?:付|付款|支付|刷卡|转账)(?:成功|成)|(?:付款|支付|刷卡|转账)(?:失败|被拒绝|没有成功|没成功|未成功)"#,
        ]
        return patterns.contains { AssistantRouterRules.icuHit($0, text) }
            || paymentRoleDenialIsStated(text)
            || paymentFailureIsStated(text, precedingMoneyFact: precedingMoneyFact)
    }

    /// 否认人称不等于否认付款。带关系从句时先读取被否认的角色；裸否认仍约束上一笔。
    static func paymentRoleDenialIsStated(_ text: String) -> Bool {
        let forms = [
            (#"\b(?:it|this|that)\s+(?:wasn['’]?t|isn['’]?t|was\s+not|is\s+not)\s+(?:me|mine)\b"#, #"^\s+who\b"#,
             #"^\s+who\s+(?:chose|selected|picked|booked|reserved)\s+\S"#),
            (#"\b(?:ce\s+n['’](?:[ée]tait|est)|ce\s+ne\s+fut)\s+pas\s+moi\b"#, #"^\s+qui\b"#,
             #"^\s+qui\s+(?:ai|a|avais|avait|avons|ont|avaient)\s+(?:choisi|s[ée]lectionn[ée]|r[ée]serv[ée])\s+\S"#),
            (#"\bno\s+(?:fui|era|soy|he\s+sido)\s+yo\b"#, #"^\s+quien\b"#,
             #"^\s+quien\s+(?:eleg[íi]|eligi[oó]|escog[íi]|escogi[oó]|reserv[éeó])\s+\S"#),
            (#"\bn[ãa]o\s+(?:fui|era|sou|tenho\s+sido)\s+eu\b"#, #"^\s+que\b"#,
             #"^\s+que\s+(?:escolhi|escolheu|selecionei|selecionou|reservei|reservou)\s+\S"#),
        ]
        let ns = text as NSString
        for (denial, relative, selectionRole) in forms {
            guard let regex = try? NSRegularExpression(pattern: denial, options: [.caseInsensitive]) else { continue }
            for hit in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                let after = ns.substring(from: NSMaxRange(hit.range))
                guard AssistantRouterRules.icuHit(relative, after) else { return true }
                let role = after.components(separatedBy: CharacterSet(charactersIn: ",，;；。.!?！？")).first ?? after
                if AssistantRouterRules.icuHit(paymentPredicatePattern, role)
                    || AssistantRouterRules.icuHit(#"\b(?:pay|paying|payment|transfer|paiement|virement|pago|pagamento|transfer[êe]ncia)\b"#, role) { return true }
                // 只为有完整选择/预订动作及其对象的另一角色作证；未知或未说完的角色仍需确认。
                if !AssistantRouterRules.icuHit(selectionRole, role) { return true }
            }
        }
        return false
    }

    /// 只在明确的先后关系及不同支付方式共同成立时，把失败识别为更早的尝试。
    /// 返回的是事件关系，不把 before 或另一句 paid 本身当作成功证明。
    static func paymentFailurePrecedesCompletedFact(subject: String, afterFailure: String, fact: String?) -> Bool {
        guard let fact, !incomeMoneySpans(in: fact).isEmpty,
              AssistantRouterRules.icuHit(#"^\s*i\s+(?:(?:have|had|just|already|personally|actually)\s+)*(?:paid|settled|transferred)\b"#, fact),
              AssistantRouterRules.icuHit(#"^\s+before\s+i\s+(?:(?:finally|actually)\s+)?(?:paid|settled|transferred)(?:\s+(?:in|with)\s+cash)?\s*[.!]?\s*$"#, afterFailure) else { return false }
        let media = [
            (#"\bcard\b"#, #"\b(?:by|with|using)\s+(?:(?:my|a|the)\s+)?card\b"#),
            (#"\bcash\b"#, #"\b(?:in|with|using)\s+cash\b"#),
            (#"\bbank\s+transfer\b"#, #"\b(?:by|via|using)\s+(?:a\s+)?bank\s+transfer\b"#),
        ]
        let failed = media.indices.filter { AssistantRouterRules.icuHit(media[$0].0, subject) }
        let completed = media.indices.filter { AssistantRouterRules.icuHit(media[$0].1, fact) }
        return failed.count == 1 && completed.count == 1 && failed[0] != completed[0]
    }

    /// 失败必须有付款名词短语及其失败/否定完成谓词；状态否定和早先尝试分别读取。
    static func paymentFailureIsStated(_ text: String, precedingMoneyFact: String? = nil) -> Bool {
        let start = #"(?:^|[,，;；。.!?！？]\s*|\b(?:but|mais|aber|pero|mas)\s+)"#
        let noun = #"(?:(?:(?:card|bank|cash)\s+)?(?:payment|transfer|transaction|charge)|card)"#
        let failure = #"(?:(?:(?:has|had)\s+)?(?:(?:been|was|is)\s+)?(?:failed|declined|rejected|cancelled|canceled)|(?:did\s+not|didn['’]?t)\s+go\s+through|(?:has\s+not|hasn['’]?t|had\s+not|hadn['’]?t)\s+gone\s+through)\b"#
        let english = start + #"(?:(?:actually|in\s+fact)\s+)?(?:(?:the|this|that|my)\s+)?("# + noun + #")\s+"# + failure
        let ns = text as NSString
        if let regex = try? NSRegularExpression(pattern: english, options: [.caseInsensitive]) {
            for hit in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                let prefix = ns.substring(to: hit.range.location)
                let fact = incomeMoneySpans(in: prefix).isEmpty ? precedingMoneyFact : prefix
                if paymentFailurePrecedesCompletedFact(subject: ns.substring(with: hit.range(at: 1)),
                                                       afterFailure: ns.substring(from: NSMaxRange(hit.range)), fact: fact) { continue }
                return true
            }
        }
        let forms = [
            #"(?:(?:en\s+fait|en\s+r[ée]alit[ée])\s+)?(?:(?:le|la|ce|cette|mon|ma)\s+)?(?:paiement|virement|transaction|carte)\s+(?:(?:a|avait)\s+(?:[ée]t[ée]\s+)?|(?:est|[ée]tait)\s+)?(?:[ée]chou[ée]|refus[ée]e?|rejet[ée]e?|annul[ée]e?)\b"#,
            #"(?:(?:tats[äa]chlich|eigentlich)\s+)?(?:(?:die|diese|meine|der|dieser|mein)\s+)?(?:zahlung|[üu]berweisung|karte|transfer)\s+(?:(?:ist|war|wurde)\s+)?(?:fehlgeschlagen|abgelehnt|storniert)\b"#,
            #"(?:(?:en\s+realidad)\s+)?(?:(?:el|la|este|esta|mi)\s+)?(?:pago|transferencia|tarjeta|cargo)\s+(?:(?:ha|hab[íi]a)\s+(?:sido\s+)?|(?:fue|est[áa])\s+)?(?:fall[oó]|fallado|rechazad[oa]|denegad[oa]|cancelad[oa])\b"#,
            #"(?:(?:na\s+verdade)\s+)?(?:(?:o|a|este|esta|meu|minha)\s+)?(?:pagamento|transfer[êe]ncia|cart[ãa]o|cobran[çc]a)\s+(?:(?:foi|tinha\s+sido)\s+)?(?:falhou|recusad[oa]|rejeitad[oa]|cancelad[oa])\b"#,
        ]
        return forms.contains { AssistantRouterRules.icuHit(start + $0, text) }
    }

    static let paymentExpenseObjectForms = [
        #"(?:lunch|dinner|breakfast|brunch|coffee|latte|tea|drinks|beer|takeaway|takeout|groceries|grocery|snacks)"#,
        #"(?:taxi|uber|cab|bus|train|tube|fuel|petrol|diesel|parking|flight|flights)"#,
        #"(?:hotel|hostel)"#,
        #"(?:haircut|gym|doctor|dentist|pharmacy)"#,
    ]

    /// 只把完整且用途不同的显式费用宾语作为独立事件证据；同类、同义或未识别对象不猜。
    /// 这些用途只用于付款关系，不能替用户选择账单分类，也不增加路由域词。
    static func paymentExpenseObjectFamily(_ text: String) -> Int? {
        let forms = paymentExpenseObjectForms
        let ns = text as NSString
        for family in forms.indices {
            let pattern = #"\bfor\s+(?:the\s+)?"# + forms[family] + #"\s*[.!]?\s*$"#
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
                  let hit = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { continue }
            let prefix = ns.substring(to: hit.range.location)
            guard !AssistantRouterRules.icuHit(#"\b(?:not|never|except)(?:\s+(?:really|actually|just))*\s*$"#, prefix) else { return nil }
            return family
        }
        return nil
    }

    static func paymentObjectsProveIndependent(_ tail: String, precedingFact: String?, corrective: Bool) -> Bool {
        guard !corrective, let precedingFact,
              let before = paymentExpenseObjectFamily(precedingFact),
              let after = paymentExpenseObjectFamily(tail) else { return false }
        return before != after
    }

    /// 他人更正的有界第一人称引语只约束其本人及另一费用对象，不撤回外层个人付款。
    /// 仅供付款约束读者使用；金额、路由先验及其他读者继续读取原句。
    static func paymentConstraintView(_ text: String) -> String {
        // 姓名大写证据必须取自原文；完整所属结构不能由任意 NP 或未知代词替代。
        let name = #"\p{Lu}[\p{L}\p{M}'’\-]*(?:\s+\p{Lu}[\p{L}\p{M}'’\-]*)*"#
        let quote = #"(\"[^\"“”\n\r]*\"|“[^\"“”\n\r]*”)"#
        let attribution = #"(?:^|[.!?。！？]\s*)(?i:i\s+(?:then\s+)?quoted\s+)("# + name
            + #")(?i:['’]s\s+correction)\s*:\s*"# + quote
        guard let regex = try? NSRegularExpression(pattern: attribution),
              amountCandidates(in: text).count == 1 else { return text }
        let ns = text as NSString
        let uncertainOwners: Set<String> = ["i", "me", "my", "mine", "myself", "we", "us", "our", "ours", "ourselves",
                                             "you", "your", "yours", "yourself", "yourselves", "he", "him", "his", "himself",
                                             "she", "her", "hers", "herself", "it", "its", "itself", "they", "them", "their", "theirs",
                                             "themselves", "someone", "somebody", "anyone", "anybody", "everyone", "everybody", "nobody", "one", "own", "self"]
        func objectPattern(_ family: Int) -> String {
            // 整个宾语只允许冠词、已登记费用对象和可选凭据名词，不借末尾 for 短语证明整句。
            #"(?:(?:the|a|an)\s+)?"# + paymentExpenseObjectForms[family] + #"(?:\s+(?:ticket|bill|fare))?"#
        }
        func quotedObjectFamily(_ content: String) -> Int? {
            paymentExpenseObjectForms.indices.first { family in
                let fact = #"^i\s+(?:did\s+not|didn['’]?t)\s+pay\s+for\s+"# + objectPattern(family)
                return AssistantRouterRules.icuHit(fact + #"\s*;\s*it\s+was\s+only\s+a\s+quote\s*[.!]?\s*$"#, content)
            }
        }
        func personalObjectFamily(_ fact: String) -> Int? {
            let money = incomeMoneySpans(in: fact)
            guard money.count == 1, let span = money.first else { return nil }
            // 占位只替换真实唯一金额跨度；其余每个字仍须属于完整本人付款语法。
            let masked = (fact as NSString).replacingCharacters(in: span.range, with: "#")
            let codes = LedgerQueryRules.currencyMentions.keys.filter { !LedgerQueryRules.ambiguousCurrencyCodes.contains($0) }
                .sorted().map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")
            let currency = #"(?:\p{Sc}|"# + codes + #")"#
            let amount = #"(?:"# + currency + #"\s*#|#(?:\s*"# + currency + #")?)"#
            return paymentExpenseObjectForms.indices.first { family in
                let actor = #"^i\s+(?:(?:have|had|just|already|personally|actually)\s+)*(?:paid|settled|spent)\s+"#
                return AssistantRouterRules.icuHit(actor + amount + #"\s+for\s+"# + objectPattern(family) + #"\s*[.!]?\s*$"#, masked)
            }
        }
        var excluded: [NSRange] = []
        for hit in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let owner = ns.substring(with: hit.range(at: 1)).lowercased().split(whereSeparator: { $0.isWhitespace })
            guard !owner.contains(where: { uncertainOwners.contains(String($0)) }) else { continue }
            let quoted = ns.substring(with: hit.range(at: 2)).dropFirst().dropLast()
            let content = spacedNormalize(String(quoted))
            // 完整第一人称否认加 it 状态；you/your、任意命令、嵌套更正和未知尾句不能被隐藏。
            guard amountCandidates(in: content).isEmpty,
                  let quotedObject = quotedObjectFamily(content) else { continue }
            let prefix = ns.substring(to: hit.range.location)
            let normalizedPrefix = spacedNormalize(prefix)
            // 外层只接受一段完整付款事实；不能越过另一自我更正或未知说明借用早先金额。
            guard incomeClauseUnitRanges(normalizedPrefix, preservingPaymentSubjects: true).count == 1 else { continue }
            let facts = incomeMoneyUnits(normalizedPrefix, preservingPaymentSubjects: true)
            guard facts.count == 1, let fact = facts.first,
                  !paymentStatusIsDenied(fact),
                  let personalObject = personalObjectFamily(fact), personalObject != quotedObject else { continue }
            excluded.append(hit.range(at: 2))
        }
        let view = NSMutableString(string: text)
        for range in excluded.reversed() { view.replaceCharacters(in: range, with: " ") }
        return view as String
    }

    /// 更正句明确回指付款人时，它是上一笔的约束，不能因无金额且含付款谓词就丢掉。
    /// nil 是独立事实；false 是完整本人更正；true 是第三方、共同或无法证明的更正主体。
    static func paymentPayerCorrection(_ input: String, followsContrast: Bool, precedingMoneyFact: String? = nil) -> Bool? {
        // 完整本人自我更正先建立关系，再读取替代付款句；不依赖是否使用分裂句。
        // 声明必须位于当前小句开头并紧接逗号，引语、第三人称、否定和其他对象备注均不匹配。
        let declaration = try? NSRegularExpression(pattern: #"^\s*i\s+(?:misspoke|was\s+mistaken)\s*[,，]\s*"#, options: [.caseInsensitive])
        let declarationHit = declaration?.firstMatch(in: input, range: NSRange(input.startIndex..., in: input))
        let hasSelfCorrection = declarationHit != nil
        let text = declarationHit.map { (input as NSString).substring(from: NSMaxRange($0.range)) } ?? input
        let start = #"(?:^|[,，;；。.!?！？]\s*)"#
        let actor = #"([^,，;；。.!?！？]+?)"#
        let forms: [(String, String)] = [
            (start + #"(?:it|this|that)\s+(?:was|is)\s+"# + actor + #"\s+who\s+(?:"# + expenseVerbsEN + #")\b"#, #"^(?:(?:me|myself|i)(?:\s+alone)?|only\s+me)$"#),
            (start + #"(?:c['’](?:est|[ée]tait)|ce\s+fut)\s+"# + actor + #"\s+qui\s+(?:ai|a|avait|ont)\s+(?:"# + expenseParticiplesFR + #")\b"#, #"^(?:moi|moi[- ]m[êe]me)$"#),
            (start + #"(?:foi|era|[ée])\s+"# + actor + #"\s+que\s+(?:"# + expenseVerbsESPT + #")\b"#, #"^eu$"#),
            (start + #"(?:fue|era|es)\s+"# + actor + #"\s+quien\s+(?:"# + expenseVerbsESPT + #")\b"#, #"^yo$"#),
            (start + #"(?:"# + expenseParticiplesDE + #")\s+(?:habe|hat|haben|hatte|hatten)\s+(?:es|das|dies|die\s+rechnung|den\s+betrag)\s+"# + actor + #"\s*$"#, #"^ich$"#),
        ]
        let ns = text as NSString
        var result: Bool?
        for (pattern, personal) in forms {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            for hit in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                let payer = ns.substring(with: hit.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
                let prefix = ns.substring(to: hit.range.location)
                let fact = incomeMoneySpans(in: prefix).isEmpty ? precedingMoneyFact : prefix
                let suffix = ns.substring(from: NSMaxRange(hit.range))
                if paymentObjectsProveIndependent(suffix, precedingFact: fact, corrective: followsContrast || hasSelfCorrection) { continue }
                if !AssistantRouterRules.icuHit(personal, payer) { return true }
                result = false
            }
        }
        // 明确自我更正后的普通付款句也是替代陈述；否则仍要求 it/that 等付款宾语回指。
        // 无声明的 Alice bought lunch 保持独立，不借普通付款谓词建立更正关系。
        let object = hasSelfCorrection ? #"(?=\s|[.!?]|$)"# : #"\s+(?:it|that|this|the\s+bill|the\s+amount)\s*[.!]?\s*$"#
        let anaphoric = start + #"(?:(?:actually|in\s+fact)\s+)?"# + actor
            + #"\s+(?:"# + expenseVerbsEN + #")"# + object
        if result == nil, let regex = try? NSRegularExpression(pattern: anaphoric, options: [.caseInsensitive]),
           let hit = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) {
            let payer = ns.substring(with: hit.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
            return !AssistantRouterRules.icuHit(#"^(?:i|i\s+(?:personally|actually)|myself)$"#, payer)
        }
        // 西葡省略宾语的“其实是某人付的”：更正连词/状语是关系证据，普通独立买东西句不走此支。
        let corrective = #"^(?:en\s+realidad|na\s+verdade)\s+"#
        let marked = AssistantRouterRules.icuHit(corrective, text)
        guard followsContrast || marked else { return result }
        let local = text.icuReplacingOccurrences(of: corrective, with: "", options: [.regularExpression, .caseInsensitive])
        let payment = #"(?:pag[oó]|pagou|pagaron|pagaram|pagu[ée]|paguei|abon[oó]|abonou)"#
        let localForms = [#"^"# + payment + #"\s+"# + actor + #"\s*$"#,
                          #"^"# + actor + #"\s+"# + payment + #"(?:\s+(?:eso|esto|lo|isso|isto))?\s*$"#]
        for pattern in localForms {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
                  let hit = regex.firstMatch(in: local, range: NSRange(local.startIndex..., in: local)) else { continue }
            let payer = (local as NSString).substring(with: hit.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
            return !AssistantRouterRules.icuHit(#"^(?:yo|eu)$"#, payer)
        }
        return result
    }

    /// 金额单元与尾句共用同一关系结果：先读状态/付款人约束，再决定独立谓词是否结束关联。
    struct PaymentClauseRelation {
        let deniedStatus: Bool
        let payerCorrection: Bool?
        let hasIndependentPredicate: Bool
        var blocksConfirmation: Bool { deniedStatus || payerCorrection == true }
        var closesPreviousFact: Bool { hasIndependentPredicate && payerCorrection == nil && !deniedStatus }
    }

    static func paymentClauseRelation(_ text: String, precedingMoneyFact: String? = nil, followsContrast: Bool = false) -> PaymentClauseRelation {
        PaymentClauseRelation(
            deniedStatus: paymentStatusIsDenied(text, precedingMoneyFact: precedingMoneyFact),
            payerCorrection: paymentPayerCorrection(text, followsContrast: followsContrast, precedingMoneyFact: precedingMoneyFact),
            hasIndependentPredicate: AssistantRouterRules.icuHit(paymentPredicatePattern, text)
                || incomingDirectionWords.contains { occursAsWord($0, in: text) }
                || incomeShapePayeeIsMePatterns.contains { AssistantRouterRules.icuHit($0, text) }
        )
    }

    /// 只给付款归属读者连接施事尾片；收入/借贷的语义分句仍使用原始区间。
    /// 必须先保留无金额片段，再筛金额，否则“Paid £25; by Alice”会先丢掉真正施事。
    static func paymentAgencyUnitRanges(_ text: String) -> (ranges: [NSRange], ambiguousAgentTail: Bool) {
        let ns = text as NSString
        var facts: [NSRange] = []
        var ambiguousAgentTail = false
        var unclosedMoneyFact: String?
        var previousEnd = 0
        for piece in incomeClauseUnitRanges(text, preservingPaymentSubjects: true) {
            let tail = ns.substring(with: piece).trimmingCharacters(in: .whitespacesAndNewlines)
            let tailHasMoney = !incomeMoneySpans(in: tail).isEmpty
            let separator = ns.substring(with: NSRange(location: previousEnd, length: max(0, piece.location - previousEnd)))
            previousEnd = NSMaxRange(piece)
            let contrast = AssistantRouterRules.icuHit(#"\b(?:but|mais|aber|pero|mas)\b|但是|可是|不过"#, separator)
            let relation = paymentClauseRelation(tail, precedingMoneyFact: unclosedMoneyFact, followsContrast: contrast)
            let independentPredicate = relation.hasIndependentPredicate
            // 金额后的无金额修饰片（如 I owe…）不结束其付款状态关联。
            // 否认先回指最近金额事实；新的实际付款/收入事实则关闭旧关联，新金额另起关联。
            if !tailHasMoney, unclosedMoneyFact != nil, relation.blocksConfirmation { ambiguousAgentTail = true }
            if tailHasMoney { unclosedMoneyFact = tail }
            else if relation.closesPreviousFact { unclosedMoneyFact = nil }
            guard let previous = facts.last else { facts.append(piece); continue }
            let fact = ns.substring(with: previous)
            let activeFamilies = paymentAgentFamilies.filter { AssistantRouterRules.icuHit($0.predicate, fact) }
            // 无显式谓词的费用标签也可能带后置施事/请客归属，不能先丢掉这些无金额尾片。
            let families = activeFamilies.isEmpty ? paymentAgentFamilies : activeFamilies
            guard !incomeMoneySpans(in: fact).isEmpty,
                  incomeMoneySpans(in: tail).isEmpty else { facts.append(piece); continue }
            // 无新金额的本人否认/付款状态更正属于上一金额的安全限制；不能作为“独立谓词”先丢掉。
            // 真正独立的肯定事实（Alice bought lunch）仍走后面的原分句路径。
            if relation.blocksConfirmation { ambiguousAgentTail = true; facts.append(piece); continue }
            let startsAgent = families.contains { AssistantRouterRules.icuHit(#"^\s*(?:"# + $0.marker + #")"#, tail) }
            let alreadyNamesAgent = families.contains { AssistantRouterRules.icuHit($0.marker, fact) }
            let startsSponsor = !paymentSponsorOwners(tail).isEmpty
            let alreadyNamesSponsor = !paymentSponsorOwners(fact).isEmpty
            guard startsAgent || alreadyNamesAgent || startsSponsor || alreadyNamesSponsor else { facts.append(piece); continue }
            if independentPredicate {
                // 新谓词保留独立事实；若又显式回指施事，则归属本身不清楚，先询问。
                if startsAgent || startsSponsor { ambiguousAgentTail = true }
                facts.append(piece)
                continue
            }
            // 连同原文间隔保留整个施事名单/说明；“by me; Alice”不能只留下 me。
            facts[facts.count - 1] = NSRange(location: previous.location, length: NSMaxRange(piece) - previous.location)
        }
        return (facts, ambiguousAgentTail)
    }

    // MARK: 付款动词前的「本人话题」封闭证据（v28 · U-1 P-b，2026-10-31）
    //
    // ⭐ 主会话裁定 U-1（选 P-b）：付款动词前面那一段是**封闭的、不是人名的**话题 ⇒ 按本人付款读；
    //   病例（隐藏回归 H1，失败表行 40 / 43 / 45）：「午饭花了 30」「在星巴克花了 32」「停车费付了 50」「电影票花了 80」
    //   「lunch paid £12」「用健身卡付了 80」—— 修前一律被读成「付款人没证明」⇒ 草稿没金额、按不下确认，也不给理由。
    //   认的证据只有这几样（缺一样都照旧问）：
    //   ① 恰好是一个已登记的消费活动词（`spendingActivityWords`；剔掉自己会付钱 / 会给用户钱的那几个，见下两张表）；
    //   ② 恰好是用户自己的一个分类名（分类名本身像人 ——「孩子 / 老婆 / Mum」—— 照旧问）；
    //   ③ 中文「…费 / …票」费用名词（停车费 / 电影票 / 话费）；
    //   ④ 中文「(我)在 + 一段」：只有汉字 / 数字、没有逗号、没有人称 / 角色 / 亲属标记，而且句里原有的地点读者（`afterBoundedPlace`）
    //      没认出地点 —— 认出了就交给它（「在超市王芳花了 25」剥完是「王芳」，照旧问）；
    //   ⑤ 中文「用 + …卡 / 支付工具 / 活卡名」状语（B4）：剥掉再判，带人称的（「用他的卡」「用老婆的卡」）照旧问。
    //   ⛔ 不认识的裸名字（「小王付了 27」）、角色词（「我妈 / 同事 / 他 / my boss」）一样都不是上面几样 ⇒ 照旧问。
    //   ⛔「账本里已有的商户」那一样**没接**：记账这一跳不读商户名单（`LedgerExtractionVocabulary.read` 的 `.sentence` 那一档故意不读，
    //      `LedgerExtractionIsolationTests` 钉着 `merchantNames.isEmpty`）⇒「麦当劳花了 35」照旧问一句。
    //   ⚠️ 残余（已知、只会误放「在 + 地点 + 生名字」这一种）：④ 认不出不带标记的全名（「在外面张伟花了 30」）—— 人名表是 NF14 禁的。

    /// 人称 / 角色 / 亲属 / 施受标记（④ ⑤ 与分类名共用）。⚠️ 单字「奶 / 公」不收（奶茶 / 公司 / 公交）；「位」只收人的量词搭配。
    static let ownTopicPersonMarkerCJK = #"[被由让叫替帮给和跟与及同你他她它们咱您]|妈|爸|哥|姐|弟|妹|姨|舅|叔|婶|爷|姥|婆|奶奶|公公|外公|老公|老婆|媳妇|丈夫|妻子|太太|先生|夫人|同事|朋友|室友|舍友|老板|同学|老师|邻居|对象|男友|女友|孩子|儿子|女儿|闺蜜|兄弟|家人|客户|顾客|客人|乘客|路人|游客|陌生人|领导|老乡|上司|房东|师傅|伙伴|搭档|宝宝|小孩|大家|别人|旁人|他人|某人|有人|人家|对方|私教|教练|司机|老人|父母|亲戚|长辈|员工|老总|经理|主管|学生|网友|队友|(?:一|两|几|另一|那|这|某)(?:位|个人)"#
    /// 「小 / 老 / 阿 + 字」是人名的写法（小王 / 老李 / 阿强）；这几个以它们起头的普通名词先摘掉再判。
    static let ownTopicNameLikeNounsCJK = ["小区", "小卖部", "小卖铺", "小店", "小吃", "小摊", "小馆", "小费", "小票", "老街", "老店", "老字号", "老地方"]
    /// ① 中文活动词里剔掉的两个：私教（一个人）、保险（保险公司会赔钱给用户 ——「保险付了 2000」是钱进来）。
    static let ownTopicExcludedActivitiesCJK: Set<String> = ["私教", "保险"]
    /// ① 拉丁活动词里只收**不会自己付钱**的那几个（食物 / 交通方式 / 票 / 燃油 / 服务名）。
    ///   ⛔ 商户与平台（uber / amazon / netflix / spotify / pub / hotel / gym …）、insurance / tip / gift / delivery 不收 ——
    ///   英语「X paid £N」里它们是施事的常见读法（「Uber paid £120 this week」= 钱进来）。
    static let ownTopicActivitiesLatin: Set<String> = [
        "lunch", "dinner", "breakfast", "brunch", "coffee", "latte", "tea", "drinks", "beer", "takeaway", "takeout", "takeaways",
        "groceries", "grocery", "taxi", "cab", "bus", "train", "tube", "fuel", "petrol", "diesel", "deisel", "parking",
        "tickets", "ticket", "movie", "haircut", "flight", "flights", "shopping", "clothes", "shoes", "snacks", "car wash",
        "laundry", "membership", "session",
    ]
    /// 拉丁分类名本身像人（「Kids」「Mum」「Partner」）⇒ ⛔ 不当证据。
    static let ownTopicPersonWordsLatin = #"\b(?:i|me|my|mine|you|your|he|him|his|she|her|they|them|their|we|us|our|mum|mom|mother|dad|father|parents?|wife|husband|partner|boyfriend|girlfriend|friends?|flatmates?|roommates?|colleagues?|boss|kids?|child|children|son|daughter|brother|sister|family|clients?|team|baby|grandma|grandpa|mama|papa|maman|papá|mamá|pai|mãe|mutter|vater|freund|freundin|ami|amie|amigo|amiga)\b"#

    static func ownTopicCaptures(_ pattern: String, _ text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let hit = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        let ns = text as NSString
        return (1..<hit.numberOfRanges).map { hit.range(at: $0).location == NSNotFound ? "" : ns.substring(with: hit.range(at: $0)) }
    }

    /// 一段中文里有没有人：标记表命中，或「小 / 老 / 阿 + 字」（先摘掉 `ownTopicNameLikeNounsCJK` 里的普通名词）。
    static func ownTopicSpanIsPersonFreeCJK(_ span: String) -> Bool {
        if AssistantRouterRules.icuHit(ownTopicPersonMarkerCJK, span) { return false }
        var rest = span
        for noun in ownTopicNameLikeNounsCJK { rest = rest.replacingOccurrences(of: noun, with: "") }
        return !AssistantRouterRules.icuHit(#"(?:小|老|阿)\p{Han}"#, rest)
    }

    /// ⑤「用 + …卡 / 支付工具 / 活卡名」状语（句首，或紧挨付款动词）剥掉后剩下的那一段；不是干净的支付工具就原样返回。
    static func strippingOwnInstrumentCJK(_ text: String, accounts: [String]) -> String {
        func isInstrument(_ raw: String) -> Bool {
            var name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if let own = ownTopicCaptures(#"^(?:我自己的|自己的|我的)(.+)$"#, name) { name = own[0] }
            guard !name.isEmpty, !name.contains("的") else { return false }
            if accounts.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) { return true }
            if AssistantRouterRules.icuHit(#"^(?:现金|微信(?:支付)?|支付宝|花呗|京东白条|白条|云闪付|余额|零钱|apple\s*pay|google\s*pay|paypal)$"#, name) { return true }
            return AssistantRouterRules.icuHit(#"^[\p{Han}A-Za-z0-9]{1,8}卡$"#, name) && ownTopicSpanIsPersonFreeCJK(String(name.dropLast()))
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // 句首：「用 + 活卡名 + 余下」—— 活卡名可能不以「卡」结尾（Oyster），逐个比前缀；再试「…卡 / 支付工具」的最短前缀。
        for account in accounts.sorted(by: { $0.count > $1.count }) where !account.isEmpty {
            if trimmed.lowercased().hasPrefix(("用" + account).lowercased()) {
                return String(trimmed.dropFirst(account.count + 1)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        if let lead = ownTopicCaptures(#"^用([^\s，,]{1,12}?(?:卡|现金|微信支付|微信|支付宝|花呗|白条|云闪付|余额|零钱|pay))(.*)$"#, trimmed),
           isInstrument(lead[0]) {
            return lead[1].trimmingCharacters(in: .whitespacesAndNewlines)
        }
        // 紧挨付款动词：「余下 + 用 + 工具」。
        if let tail = ownTopicCaptures(#"^(.*?)用([^\s，,]{1,12})$"#, trimmed), isInstrument(tail[1]) {
            return tail[0].trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return trimmed
    }

    // MARK: 不带标记的中文全名（v28.1 · B1，2026-10-31）
    //
    // ⭐ 独立验证否决 v28 的 B1：「在家王芳花了 30」「打车王芳付了 30」「吃饭王芳花了 80」「买菜王芳花了 60」「打车费王芳付了 30」——
    //   封闭的本人证据（在家 / 打车 / 吃饭 / 买菜）后面又跟着几个**认不出来的字**才到付款动词，那几个字多半就是付款人；v27 一律问，v28 记成可确认支出。
    //   ⇒ 两条（主会话给的 (a)(b) 都做，各管一侧）：
    //   (a) 证据是**登记过的整词**时，它后面到付款动词之间只许再出现封闭的东西（又一个活动词、「回家 / 去 + 地点」、「和 + 活动词」、
    //       又一个干净的动作短语）—— 碑在 `isElidedSubjectActivity`；
    //   (b) **开放**的那一段（「在 + 一段」的地点、「买 + 东西」的东西）末尾像「常见姓 + 一两个字」⇒ 不当证据（`endsWithBareFullNameCJK`）。
    //   ⚠️ 姓表**只拿来收回证据**（结果只会是多问一句），⛔ 从不拿它判一句话可以记账、也⛔ 不拿它认商户 / 地点（NF14 管的是那一侧）。
    //   ⚠️ 已知漏：姓不在表里的全名照旧认不出（表收的是 140 个常见单姓 + 18 个复姓，不是全表）。

    /// 登记过的中文活动词（两字以上，长的在前；⛔ 不收「买了 / 吃的 / 叫了个」这类动词 + 体标记 —— 它们后面接的是东西，不是另一段）。
    static let registeredActivitiesCJK: [String] = AssistantRouterRules.spendingActivityWords.filter { word in
        word.count >= 2 && AssistantRouterRules.icuHit(#"^\p{Han}+$"#, word) && !AssistantRouterRules.icuHit(#"[了的过个]$"#, word)
    }.sorted { $0.count > $1.count }

    /// 常见单姓（140 个，不是全表；⛔ 刻意不收和常用字撞得太狠的几个：宁 / 安 / 文 / 和 / 付 …，免得「李宁鞋」「平安险」被读成人名、付款动词被读成姓）。
    static let commonSurnamesCJK: Set<Character> = Set("王李张刘陈杨黄赵吴周徐孙马朱胡郭何林高罗郑梁谢宋唐许韩邓冯曹彭曾肖田董潘袁蔡蒋余于杜叶程魏苏吕丁任卢姚沈钟姜崔谭陆范汪廖石金韦贾夏方邹熊白孟秦邱侯江尹薛闫段雷龙黎史陶贺毛郝顾龚邵万覃武钱戴严莫孔向常汤康易乔赖施洪辛柯庄樊葛邢齐伍庞颜倪聂章鲁岳翟申耿关焦俞左柳甘祝包符舒阮纪梅童凌毕")
    static let compoundSurnamesCJK = ["欧阳", "司马", "上官", "诸葛", "东方", "皇甫", "尉迟", "公孙", "慕容", "令狐", "长孙", "宇文", "司徒", "夏侯", "端木", "独孤", "南宫", "西门"]
    /// 以姓字开头的常见东西 / 吃食（「两斤黄瓜」「一包方便面」的尾巴）⇒ ⛔ 不当名字。
    static let surnameInitialNounsCJK: Set<String> = ["白菜", "白酒", "白糖", "黄瓜", "黄油", "黄酒", "黄豆", "马桶", "马甲", "毛巾", "毛衣", "钱包",
                                                     "龙虾", "汤圆", "石榴", "叶子", "方便面", "高铁", "高跟鞋", "金条", "金币", "夏装", "童装", "梅子",
                                                     "甘蔗", "焦糖", "陶瓷", "江米", "包子", "包包", "关东煮", "康师傅", "苏打", "雷碧", "柳橙", "常温"]
    /// 名字前面那一截以量词 / 数量 / 形容词收尾（「两斤」「一包」「大」「新鲜」）⇒ 后面是东西，⛔ 不是名字。
    static let nameHeadIsQuantity = #"(?:[0-9一二两三四五六七八九十几半]\s*(?:个|斤|两|包|袋|瓶|盒|箱|件|双|条|支|本|张|块|份|杯|碗|串|把|副|台|部|只|套|束|朵|颗|粒|罐|桶|提|打|根|片|卷|对|顶|辆|间|节|次|趟|升|公斤|千克|克)?|(?:个|斤|包|袋|瓶|盒|箱|件|双|条|支|本|张|份|杯|碗|串|把|副|台|部|只|套|束|罐|桶)|大|小|新|新鲜|进口|便宜|好|贵|整|半)$"#

    /// 一段中文**末尾**像不像一个不带标记的全名（常见姓 + 一两个字 / 复姓 + 一两个字），而且名字前面还有别的字（整段就是一个名字由调用方另判）。
    static func endsWithBareFullNameCJK(_ text: String) -> Bool {
        let chars = Array(text.filter { !$0.isWhitespace })
        for nameLength in [2, 3, 4] where chars.count > nameLength {
            let tail = String(chars[(chars.count - nameLength)...])
            let head = String(chars[..<(chars.count - nameLength)])
            guard AssistantRouterRules.icuHit(#"^\p{Han}+$"#, tail), !surnameInitialNounsCJK.contains(tail) else { continue }
            let compound = compoundSurnamesCJK.contains(String(tail.prefix(2)))
            let single = nameLength <= 3 && commonSurnamesCJK.contains(tail.first ?? " ")
            guard nameLength == 4 ? compound : (single || (nameLength == 3 && compound)) else { continue }
            if AssistantRouterRules.icuHit(nameHeadIsQuantity, head) { continue }
            return true
        }
        return false
    }

    /// 整段就是一个不带标记的全名（「王芳」「张小明」「欧阳娜娜」）。
    static func isBareFullNameCJK(_ text: String) -> Bool {
        let name = text.filter { !$0.isWhitespace }
        guard AssistantRouterRules.icuHit(#"^\p{Han}{2,4}$"#, name), !surnameInitialNounsCJK.contains(name) else { return false }
        if compoundSurnamesCJK.contains(String(name.prefix(2))) { return name.count >= 3 }
        return name.count <= 3 && commonSurnamesCJK.contains(name.first ?? " ")
    }

    /// 中文主语那一截**整段**是不是一个人（角色 / 亲属 / 代词 / 「小 / 老 / 阿 + 字」/ 全名，后面可带「帮我 / 替我 / 给我」与副词）。
    /// ⚠️ 只给「购买动作前面是谁」那一支用：⛔ 「跟室友 / 和同学 + 动作」里的人是伴同，不是主语（「跟室友分摊房租 3000」是本人）。
    static func cjkSubjectIsAPerson(_ subject: String) -> Bool {
        var s = subject.filter { !$0.isWhitespace }
        s = s.icuReplacingOccurrences(of: #"(?:帮我|替我|给我|也|又|刚刚|刚|已经|都|还|就|先|一起)+$"#, with: "", options: [.regularExpression])
        guard !s.isEmpty else { return false }
        let roles = #"(?:同事|朋友|室友|舍友|老板|同学|老师|邻居|对象|男友|女友|男朋友|女朋友|孩子|儿子|女儿|闺蜜|兄弟|家人|客户|领导|老乡|上司|房东|师傅|伙伴|搭档|宝宝|小孩|大家|别人|他人|某人|有人|对方|教练|司机|老人|父母|亲戚|长辈|员工|老总|经理|主管|学生|网友|队友|妈妈|爸爸|妈|爸|哥哥|哥|姐姐|姐|弟弟|弟|妹妹|妹|姨|舅舅|舅|叔叔|叔|婶婶|婶|爷爷|奶奶|姥姥|姥爷|外公|外婆|公公|婆婆|老公|老婆|媳妇|丈夫|妻子|太太|先生|夫人)"#
        if AssistantRouterRules.icuHit(#"^(?:我|你|他|她)?(?:的)?"# + roles + #"(?:们)?$"#, s) { return true }
        if AssistantRouterRules.icuHit(#"^(?:你|他|她|它|咱|您)(?:们)?$"#, s) { return true }
        if AssistantRouterRules.icuHit(#"^(?:小|老|阿)\p{Han}{1,2}$"#, s), !ownTopicNameLikeNounsCJK.contains(where: { s.hasPrefix($0) }) { return true }
        return isBareFullNameCJK(s)
    }

    /// ⭐ 中文付款动词前那一段（日期已由 `dayPrior` 剥掉）是不是封闭的本人话题证据（碑在本节 MARK 上）。
    ///   返回 false = 这里不放行，交回原有主体读者（它照旧会问或照旧放行）——⛔ 这个函数永远不让一句话**更**像第三方。
    static func ownTopicEvidenceCJK(_ dated: String, categories: [String], accounts: [String]) -> Bool {
        var topic = dated.trimmingCharacters(in: .whitespacesAndNewlines)
        // 句首的本人主语与副词先剥（「我 / 我自己 / 我本人」+「刚 / 已经 / 又 …」）；「我妈 / 我同事」剥完是「妈 / 同事」⇒ 下面一样都不是。
        if let own = ownTopicCaptures(#"^(?:我自己|我本人|我)(?:刚刚|刚|已经|已|又|也|先|再|才|就|亲自)*(.*)$"#, topic) {
            topic = own[0].trimmingCharacters(in: .whitespacesAndNewlines)
            if topic.isEmpty { return false }
        }
        // ⭐ v28.1：「在欧派订了个衣柜，花了 3000」—— 付款动词前是一个以逗号收尾的完整小句、付款动词自己没主语 ⇒ 那一小句本身要是证据。
        if topic.hasSuffix("，") || topic.hasSuffix(",") {
            return ownTopicEvidenceCJK(String(topic.dropLast()), categories: categories, accounts: accounts)
        }
        // ⭐ v28.1：「给自己 / 为自己」= 本人（「给自己买了本书 45」）。
        if AssistantRouterRules.icuHit(#"^(?:给|为|替)?(?:我)?自己$"#, topic) { return true }
        // ⭐ v28.1：话题 + 本人主语（「午饭我付了 30」「打车我花了 25」）：「我」前面那一截照样要是下面几样之一（「王芳我付了」⇒ 照旧问）。
        if let own = ownTopicCaptures(#"^(.+?)(?:我自己|我本人|我)(?:刚刚|刚|已经|已|又|也|先|再|才|就|亲自)*$"#, topic),
           !own[0].hasSuffix("在") {
            // ⭐ v31：话题后面贴着这一笔的数（「团建饭钱 2000 我先付了」）—— 数剥掉再判话题（修前整段带数 ⇒ 一样都不是 ⇒ 问一句）。
            let unnumbered = own[0].icuReplacingOccurrences(of: #"\s*(?:[¥￥]\s*)?\d[\d.,]*\s*(?:块钱|块|元|镑|欧)?\s*$"#, with: "", options: [.regularExpression])
            return ownTopicEvidenceCJK(unnumbered.isEmpty ? own[0] : unnumbered, categories: categories, accounts: accounts)
        }
        // ⑤ 支付工具剥掉之后剩下的那一段照样要是下面几样之一（「小王用健身卡」剩「小王」⇒ 照旧问）；只剩工具 ⇒ 本人。
        let stripped = strippingOwnInstrumentCJK(topic, accounts: accounts)
        if stripped.isEmpty { return !topic.isEmpty }
        topic = stripped
        if AssistantRouterRules.spendingActivityWords.contains(topic), !ownTopicExcludedActivitiesCJK.contains(topic),
           AssistantRouterRules.icuHit(#"^\p{Han}+$"#, topic) { return true }
        if categories.contains(topic), ownTopicSpanIsPersonFreeCJK(topic) { return true }
        // ⭐ v31：「…钱」与「…费 / …票」同档（「团建饭钱」「车钱」）。
        if AssistantRouterRules.icuHit(#"^\p{Han}{1,6}[费票钱]$"#, topic), !topic.contains("的"),
           ownTopicSpanIsPersonFreeCJK(String(topic.dropLast())) { return true }
        if let place = ownTopicCaptures(#"^在\s*(.+)$"#, topic) {
            var span = place[0]
            // 地点后面的本人主语（「在星巴克我花了 32」）剥掉再判。
            if let own = ownTopicCaptures(#"^(.*?)(?:我自己|我本人|我)(?:刚刚|刚|已经|已|又|也|先|再|才|就|亲自)*$"#, span) { span = own[0] }
            span = span.components(separatedBy: .whitespacesAndNewlines).joined()
            // ⭐ v31：在 + 拉丁字母的店名（「在 Dollar Tree 买了 50」「在 Real 皇马专卖店买了件球衣 699」）—— 修前只有第一个拉丁词被当地点、
            //   剩下的（Tree / 皇马专卖店）被当付款人 ⇒ 问一句。整段是拉丁字母、或拉丁字母后面接一个以地点字收尾的汉字段 ⇒ 地点。
            if AssistantRouterRules.icuHit(#"^[a-zà-öø-ÿ][a-zà-öø-ÿ0-9&'.\-]*$"#, span) { return true }
            if let mixed = ownTopicCaptures(#"^[a-zà-öø-ÿ][a-zà-öø-ÿ0-9&'.\-]*(\p{Han}{1,8})$"#, span),
               AssistantRouterRules.icuHit(#"(?:店|超市|商场|市场|广场|中心|馆|专柜|门店|旗舰店)$"#, mixed[0]),
               ownTopicSpanIsPersonFreeCJK(mixed[0]) { return true }
            guard !span.isEmpty, span.count <= 8, AssistantRouterRules.icuHit(#"^[\p{Han}0-9]+$"#, span),
                  ownTopicSpanIsPersonFreeCJK(span) else { return false }
            // 原有地点读者（`afterBoundedPlace`）会剥掉句首登记过的活动词、拿剩下的当主语 ——
            // 剩下两个字以上（「在超市王芳」「在超市门口」）就交给它判；只剩一个字（「在健身房」「在超市里」）才在这里放行。
            let registered = AssistantRouterRules.spendingActivityWords.filter { word in
                word.count >= 2 && AssistantRouterRules.icuHit(#"^\p{Han}+$"#, word)
            }.sorted { $0.count > $1.count }
            if let word = registered.first(where: { span.hasPrefix($0) }), span.count - word.count >= 2 { return false }
            // 一段拆成「地点 + 动作 + 东西」（动作字从第二个字起找）：地点超过三个字就得以地点字收尾（店 / 场 / 楼下 / 门口 / 专柜 …），
            // 东西末尾不像人 ——「在外面张伟」（四个字、没有动作、不以地点字收尾）照旧问；「在星巴克买咖啡」「在楼下便利店」放行。
            let chars = Array(span)
            let actions = Set("买购吃喝点订充办修剪洗做租寄打看交加拍坐搭玩叫理配")
            let cut = chars.indices.dropFirst().first { actions.contains(chars[$0]) } ?? chars.count
            let placePart = String(chars[..<cut])
            let thing = String(chars[cut...])
            let placeEnd = #"(?:店|超市|商场|市场|广场|中心|馆|院|站|场|厅|楼|街|路|城|铺|部|房|吧|屋|园|边|下|上|里|内|口|旁|处|家|门|堂|行|所|区|网|柜|班|坊|档|摊|苑|厦|局|校|室)$"#
            // ⭐ v28.1（B1 (b)）：地点后面跟着一个不带标记的全名（「在家王芳」「在机场刘洋」「在家王芳订了个衣柜」）⇒ 不当证据。
            //   只看「地点」那一截、而且它不以地点字收尾时才看（「华润万家」以「家」收尾 ⇒ 店名）；三个字的地点要求第一个字是
            //   封闭的一字地点（家 / 店 / 厂 / 村 …）—— 「欧舒丹」「周大福」不是「欧 + 舒丹」。
            if !AssistantRouterRules.icuHit(placeEnd, placePart) {
                if placePart.count == 3 {
                    if let head = placePart.first, Set("家店厂村镇校楼馆站场街路岛市县局屋堂").contains(head),
                       isBareFullNameCJK(String(placePart.dropFirst())) { return false }
                } else if endsWithBareFullNameCJK(placePart) {
                    return false
                }
            }
            guard placePart.count <= 3 || AssistantRouterRules.icuHit(placeEnd, placePart) else { return false }
            if !thing.isEmpty, AssistantRouterRules.icuHit(ownTopicPersonTailCJK, thing) || endsWithBareFullNameCJK(thing) { return false }
            return true
        }
        return false
    }

    /// 一段话末尾像一个人（小王 / 老李 / 妈妈 / 同事 …）—— 与 `isElidedSubjectActivity` 那张人尾表同一个口径。
    static let ownTopicPersonTailCJK = #"(?:(?:小|老|阿)\p{Han}|[妈爸哥姐弟妹姨舅叔婶爷奶公婆]{1,2}|同事|朋友|室友|舍友|老板|同学|老师|邻居|对象|老公|老婆|男友|女友|男朋友|女朋友|孩子|儿子|女儿|闺蜜|兄弟|家人|客户|领导)$"#

    /// 拉丁付款动词前那一段（`subject` 读出的主语）是不是封闭的本人话题证据：① 不会自己付钱的活动词 / ② 不像人的用户分类名。
    static func ownTopicEvidenceLatin(_ actor: String, categories: [String]) -> Bool {
        let topic = actor.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !topic.isEmpty else { return false }
        if ownTopicActivitiesLatin.contains(topic), AssistantRouterRules.spendingActivityWords.contains(topic) { return true }
        // v31 的两条（下面）判在剪掉末尾标点的话题上（「lunch in Paris, paid …」的话题是「lunch in paris,」）。
        let bare = topic.trimmingCharacters(in: CharacterSet(charactersIn: ",，;；:：").union(.whitespaces))
        // ⭐ v31：账单 / 费用名词作话题（「gas bill £95 paid」「parking fine paid, £35」「council tax paid」）—— 账单不会自己付钱，同活动词一档（修前问一句）。
        if AssistantRouterRules.icuHit(#"^(?:(?:the|my|our|this|that)\s+)?(?:[\p{L}\-]+\s+){0,2}?(?:bills?|invoices?|fines?|fees?|charges?|tickets?|fares?|subscriptions?|rent|deposit|tax|insurance|premium|licen[cs]e|toll)(?:\s+(?:of\s+)?(?:[£€$]\s?\d[\d.,]*|\d[\d.,]*\s?(?:€|£|\$|eur|gbp)?))?$"#, bare),
           !AssistantRouterRules.icuHit(ownTopicPersonWordsLatin, bare) { return true }
        // ⭐ v31：活动词 + in / at + 地点（「lunch in Paris, paid in euros, 18」）、活动词 + with + 同行的人（with 标的是伴同，⛔ 不是付款人）。
        if let regex = try? NSRegularExpression(pattern: #"^([\p{L}\-]+(?:\s+[\p{L}\-]+)?)\s+(in|at|near|with)\s+(.{1,40})$"#),
           let hit = regex.firstMatch(in: bare, range: NSRange(location: 0, length: (bare as NSString).length)) {
            let ns = bare as NSString
            let head = ns.substring(with: hit.range(at: 1)), prep = ns.substring(with: hit.range(at: 2)), rest = ns.substring(with: hit.range(at: 3))
            if ownTopicActivitiesLatin.contains(head), AssistantRouterRules.spendingActivityWords.contains(head),
               !rest.contains(","), prep == "with" || !AssistantRouterRules.icuHit(ownTopicPersonWordsLatin, rest) { return true }
        }
        return categories.contains { $0.lowercased() == topic } && !AssistantRouterRules.icuHit(ownTopicPersonWordsLatin, topic)
    }

    // MARK: 「别人付的」说法（v28.1，2026-10-31）
    //
    // ⭐ 独立验证列出的旧写入族（v26 / v27 / v28 都写成可确认支出）：付款人可以是角色词、代词、名字，位置任意 ——
    //   「lunch was on my boss, £25」「parking fee, dad covered it, £6」（中文那半在付款人读者的动词支里：买单 / 出了 / 买的 …；
    //   德语「beim Bäcker hat meine Mutter 6 € gezahlt」靠 `expenseParticiplesDE` 收进 gezahlt）。这里收的是**没有付款谓词**、
    //   却说清了「别人付的」的说法：
    //   · EN：was / is on + 人（⛔ on me / on my card 是本人；星期 / 月份不是人）；X covered / picked up / footed / treated / shouted +
    //         it / the bill / me / us / lunch …（X 不是 I / we）；
    //   · FR：m'a invité(e) / nous a invités / m'a offert / nous a offert / offert par / invité(e)(s) par；
    //   · DE：hat / haben mich / uns … eingeladen · eingeladen von；
    //   · ES：me / nos invitó · me / nos ha(n) invitado · me / nos invitaron；
    //   · PT：me / nos convidou · convidou-me / -nos · me ofereceu / ofereceu-me。
    //   ⚠️ 失败方向只会是多问一句（⛔ 这一支从不让一句话可以记账）。
    static let latinPersonAfterOnEN = #"^(?:him|her|them|you|the\s+house|the\s+company|the\s+firm|the\s+office|work|(?:my|his|her|our|their|your|the)\s+(?:boss|mum|mom|mother|dad|father|parents?|wife|husband|partner|boyfriend|girlfriend|friends?|mates?|flatmates?|roommates?|colleagues?|sister|brother|son|daughter|family|grandma|grandpa|gran|nan|aunt|uncle|cousin|in-laws|company|employer|client|team|manager|landlord|sponsor|host))$"#
    static let weekdayMonthEN: Set<String> = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday",
                                              "january", "february", "march", "april", "may", "june", "july", "august",
                                              "september", "october", "november", "december", "christmas", "easter", "holiday", "holidays"]
    static let thirdPartyTreatPatterns: [String] = [
        #"\bm['’]a\s+invit[ée]e?\b|\bnous\s+a\s+invit[ée]e?s?\b|\bm['’]a\s+offert\b|\bnous\s+a\s+offert\b|\boffert\s+par\b|\binvit[ée]e?s?\s+par\b"#,
        #"\b(?:hat|haben|hatte|hatten)\s+(?:mich|uns)\b[^.;!?]{0,40}?\beingeladen\b|\beingeladen\s+(?:von|durch)\b"#,
        #"\b(?:me|nos)\s+invit(?:[óo]|aron)\b|\b(?:me|nos)\s+(?:ha|han)\s+invitado\b"#,
        #"\b(?:me|nos)\s+convidou\b|\bconvidou-(?:me|nos)\b|\b(?:me|nos)\s+convidaram\b|\b(?:me|nos)\s+ofereceu\b|\bofereceu-(?:me|nos)\b"#,
    ]
    static func thirdPartyPayerConstruction(_ text: String) -> Bool {
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        // EN：was / is on + 人。
        if let regex = try? NSRegularExpression(pattern: #"\b(?:was|is|were|it's|its|that's|thats|it\s+was|that\s+was)\s+on\s+((?:the|my|his|her|our|their|your)\s+[\p{L}'’\-]+|[\p{L}'’\-]+)"#, options: [.caseInsensitive]) {
            for hit in regex.matches(in: text, range: full) {
                let who = ns.substring(with: hit.range(at: 1))
                let lower = who.lowercased()
                if AssistantRouterRules.icuHit(latinPersonAfterOnEN, lower) { return true }
                if who.first?.isUppercase == true, !who.contains(" "), !weekdayMonthEN.contains(lower) { return true }
            }
        }
        // EN：X covered / picked up / footed / treated / shouted + 东西 / 人。
        if let regex = try? NSRegularExpression(pattern: #"(?:^|[,;:.!?]\s*|\b(?:and|but|so)\s+)((?:my|his|her|our|their|the)\s+[\p{L}'’\-]+|[\p{L}'’\-]+)\s+(?:covered|picked\s+up|footed|treated|shouted|got)\s+(?:it|this|that|the\s+(?:bill|tab|check|cheque|cost|lot|meal|round)|me|us|everyone|everybody|lunch|dinner|breakfast|drinks|coffee)\b"#, options: [.caseInsensitive]) {
            for hit in regex.matches(in: text, range: full) {
                let who = ns.substring(with: hit.range(at: 1)).lowercased()
                if !["i", "we", "i've", "we've", "me", "myself", "ourselves", "just", "already", "finally"].contains(who) { return true }
            }
        }
        if thirdPartyTreatPatterns.contains(where: { AssistantRouterRules.icuHit($0, text) }) { return true }
        // ⭐ v31：付款人是别人 / 单位的六语惯用说法（碑在 `thirdPartyPayerIdiom`）。
        return thirdPartyPayerIdiom(text)
    }

    // MARK: 「别人 / 单位付的」第二批说法（v31，2026-10-31）

    /// ⭐ v31：**付款人是别人或单位、却没用付款谓词的六语说法 ⇒ 问一句**（v28.1 那一支的第二批；公司付的按主会话决定 D-1 同样问）。
    /// 病例（v31 dev 集 G，修前全是同额可确认草稿）：「Hannah got the drinks in, £32」「the office covered my train to Leeds, £58」
    /// 「Mon mari a fait les courses, 82 €」「Sophie a pris l'addition, 46 €」「Die Konzertkarten gingen auf meine Freundin, 110 €」
    /// 「Mi hermana se encargó de pagar el regalo, 50 €」「Javi se hizo cargo de las entradas, 60 €」「La oficina se encargó de los billetes …: 220 €」
    /// 「O meu marido abasteceu o carro, 70 €」「As bebidas ficaram por conta da Joana, 27 €」「O almoço … ficou por conta da empresa: 85 €」「团建的饭钱公司出，2000」。
    /// ⇒ 按**结构**认（⛔ 不按句子收词）：
    ///  · 拉丁五语：主语是别人（人名 / 角色 / 单位 / 他她）+ 「替这一笔付了」的惯用谓词（covered / took care of / sorted / got the round in / did the food shop ·
    ///    a pris l'addition / a fait les courses / s'est occupé de / pris en charge par · ging auf X / hat getankt / zahlt / übernimmt · se encargó de / se hizo cargo de /
    ///    corre a cargo de / invitó · ficou por conta de / foi pago pelo / abasteceu / tratou da conta）；单位付的另认 company card / auf Firmenkosten / a cargo de la empresa；
    ///  · 中文：动作前紧挨着一个人或单位（老公 / 我妈 / 小李 / 公司 / 单位 …；⛔ 只有「我」不算）+ 刷卡 / 付款 / 请客 / 订的 / 出钱 / 掏钱 / 句末的「出」。
    ///  ⛔ 第一人称一律不算（I covered it · j'ai fait les courses · ich habe getankt · invité yo · abasteci · 我请客 · 我刷卡）—— 这几种照旧是本人一笔。
    /// 失败方向只会是多问一句（⛔ 这一支从不让一句话可以记账）；判漏 = 修前把别人付的记成本人支出。
    static func thirdPartyPayerIdiom(_ text: String) -> Bool {
        // 句里另有一小句明说「我付了 / I paid … / j'ai payé」⇒ 钱是那一句的（「the company paid for the hotel and I paid 30 for dinner」记 30），这一支不问。
        if AssistantRouterRules.icuHit(thirdPartyIdiomOwnPaymentPattern, text) { return false }
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        // 拉丁五语：句首 / 小句首的主语 + 惯用谓词；主语是第一人称或时间词时不算。
        for pattern in thirdPartyIdiomSubjectPatterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            for hit in regex.matches(in: text, range: full) {
                let who = ns.substring(with: hit.range(at: 1)).lowercased().trimmingCharacters(in: .whitespaces)
                if !thirdPartySubjectStoplist.contains(who) { return true }
            }
        }
        // ⭐ v31 二批：主语不止一个词、前面先有时间词 / 连接词、德语倒装（碑在 `thirdPartySubjectIsSomeoneElse`）。
        //   只会多问一句：上面那一圈的判法一个字没动，这一圈是在它之外另认一遍。
        for pattern in thirdPartyIdiomSpanPatterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            for hit in regex.matches(in: text, range: full) where thirdPartySubjectIsSomeoneElse(ns.substring(with: hit.range(at: 1))) {
                return true
            }
        }
        if thirdPartyIdiomPatterns.contains(where: { AssistantRouterRules.icuHit($0, text) }) { return true }
        // 中文：动作前紧挨着一个人 / 单位。
        let compact = text.filter { !$0.isWhitespace }
        guard let regex = try? NSRegularExpression(pattern: thirdPartyIdiomVerbsCJK) else { return false }
        let cns = compact as NSString
        for hit in regex.matches(in: compact, range: NSRange(location: 0, length: cns.length)) {
            let before = cns.substring(to: hit.range.location)
            let clause = before.split(whereSeparator: { "，,。；;！!？?：:".contains($0) }).last.map(String.init) ?? before
            let actor = clause.icuReplacingOccurrences(of: #"(?:都|也|已经|刚刚|刚|又|先|帮我|给我|替我|直接|一起)+$"#, with: "", options: [.regularExpression])
            if AssistantRouterRules.icuHit(thirdPartyActorTailCJK + #"$"#, actor) { return true }
            if endsWithBareFullNameCJK(actor) { return true }
        }
        return false
    }
    /// 惯用谓词前那个主语是一个词时的停用表：第一人称、时间词、连接词、指代词（「I covered it」「Then covered」「It covered the bill」⛔ 算别人）。
    static let thirdPartySubjectStoplist: Set<String> = ["i", "we", "i've", "we've", "i'd", "we'd", "me", "myself", "ourselves", "just", "already", "finally",
                                                         "also", "then", "so", "and", "but", "it", "this", "that", "which", "who", "today", "yesterday", "tonight",
                                                         "je", "j'", "j’", "nous", "moi", "on", "hier", "aujourd'hui", "ich", "wir", "heute", "gestern", "yo", "nosotros",
                                                         "hoy", "ayer", "eu", "nós", "nos", "hoje", "ontem"]

    /// ⭐ v31 二批（同日，实现者自己的同族探针打出来的）：上面那一圈只认「小句首紧挨着谓词的一个词（或冠词 + 一个词）」，
    /// 下面这几种修前全是同额可确认草稿：「Mary Smith covered dinner, £60」「Yesterday Tom covered dinner, £60」「Uncle Bob got the drinks in, £24」
    /// 「Air France a pris en charge l'hôtel, 150 €」「Hier Paul a pris l'addition, 46 €」「Gestern hat Paul getankt, 60 €」
    /// 「Tía Carmen se encargó de la cena, 60 €」「Ontem o Tiago abasteceu o carro, 70 €」。
    /// ⇒ 同一批谓词再认一遍「从小句首到谓词的整段」（`thirdPartyIdiomSpanPatterns`，至多四个词，⛔ 跨标点），这一段是不是别人按下面判：
    ///  ① 段首的时间词 / 连接词先剥掉（Yesterday · Last night · Hier soir · Ayer · Al final · Ontem · Depois）；
    ///  ② 剩下的**任何一个词**是第一人称 ⇒ 不算（Then I covered · Sarah and I got the drinks · Dinner I covered）；
    ///  ③ 只剩一个词 ⇒ 照上面那一圈的停用表判；
    ///  ④ 两个词以上：带英文所有格（mum's card）⇒ 算；含支付工具名词（my Visa card / mein Konto / mi tarjeta）⇒ 不算（那是本人刷的卡）；
    ///     以冠词 / 物主词起头（my aunt Mary · o Tiago · a tia Ana）、含并列词（Tom and Sarah · Pedro e Ana）、或最后一个词在原文里大写开头
    ///     （Mary Smith · Uncle Bob · Air France · Tante Anna · Tía Carmen）⇒ 算；其余不算。
    /// ⛔ 活动谓词（getankt / abasteceu / a fait les courses）只在**真有一个不是本人的主语**时才算：「Gestern getankt, 60 €」「Ontem abasteci o carro」
    /// 「Ontem abasteceu o carro」（没主语）「Hier j'ai pris l'addition」照旧是本人一笔。商户 / 银行当主语扣钱（Tesco charged me · Shell hat mir … abgebucht ·
    /// Amazon m'a débité · Uber me cobró · A EDP cobrou-me · 京东扣了我）用的不是这批谓词，⛔ 不进这一支；「Dinner with Mary Smith」没有谓词，同样不进。
    static func thirdPartySubjectIsSomeoneElse(_ span: String) -> Bool {
        var words = span.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        while let first = words.first, thirdPartySubjectLeadingFillers.contains(first.lowercased()) { words.removeFirst() }
        let lower = words.map { $0.lowercased() }
        guard !lower.isEmpty, lower.count <= 4 else { return false }
        if lower.contains(where: { thirdPartySubjectFirstPerson.contains($0) }) { return false }
        if lower.count == 1 { return !thirdPartySubjectStoplist.contains(lower[0]) }
        if lower.contains(where: { AssistantRouterRules.icuHit(#"^[\p{L}\-]+['’]s$"#, $0) && !["it's", "it’s", "that's", "that’s", "there's", "there’s", "what's", "what’s", "who's", "who’s", "let's", "let’s"].contains($0) }) {
            return true
        }
        if lower.contains(where: { thirdPartySubjectInstruments.contains($0) }) { return false }
        if thirdPartySubjectDeterminers.contains(lower[0]) { return true }
        if lower.contains(where: { thirdPartySubjectCoordinators.contains($0) }) { return true }
        return words.last?.first?.isUppercase == true
    }
    /// 段首可以剥掉的时间词 / 连接词（六语，封闭表；⛔ 不收月份：May / April 也是人名）。
    static let thirdPartySubjectLeadingFillers: Set<String> = [
        "yesterday", "today", "tonight", "then", "so", "and", "but", "also", "finally", "luckily", "thankfully", "anyway", "earlier", "later",
        "afterwards", "last", "this", "night", "morning", "afternoon", "evening", "week", "weekend", "on",
        "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday",
        "hier", "aujourd'hui", "aujourd’hui", "ce", "soir", "matin", "midi", "puis", "ensuite", "après", "apres", "finalement", "heureusement",
        "enfin", "et", "mais", "donc", "alors", "lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche",
        "gestern", "heute", "und", "aber",
        "ayer", "hoy", "anoche", "luego", "después", "despues", "entonces", "y", "pero", "al", "final", "finalmente", "esta", "mañana", "manana",
        "tarde", "noche", "lunes", "martes", "miércoles", "miercoles", "jueves", "viernes", "sábado", "sabado", "domingo",
        "ontem", "hoje", "depois", "então", "entao", "e", "mas", "afinal", "manhã", "manha", "noite",
    ]
    /// 段里任何位置出现就说明本人有份的第一人称（⛔ 不收 nos / on：法语 nos = 我们的、on 已在段首表里）。
    static let thirdPartySubjectFirstPerson: Set<String> = [
        "i", "we", "i've", "we've", "i'd", "we'd", "i'll", "we'll", "i'm", "me", "myself", "ourselves",
        "je", "j'", "j’", "moi", "nous", "ich", "wir", "mich", "uns", "yo", "nosotros", "nosotras", "eu", "nós", "mim",
    ]
    /// 支付工具名词：段里有它 ⇒ 说的是用什么付的，⛔ 不是谁付的（英文所有格那一条先判：mum's card 照旧算别人）。
    static let thirdPartySubjectInstruments: Set<String> = [
        "card", "cards", "account", "accounts", "points", "miles", "voucher", "vouchers", "coupon", "coupons", "credit", "balance", "wallet",
        "pot", "pots", "savings", "budget", "allowance",
        "carte", "cartes", "compte", "comptes", "cagnotte", "avoir",
        "karte", "karten", "konto", "konten", "gutschein", "gutscheine", "guthaben", "punkte",
        "tarjeta", "tarjetas", "cuenta", "cuentas", "puntos", "vale", "vales", "saldo", "bono",
        "cartão", "cartao", "cartões", "cartoes", "pontos",
    ]
    /// 段首的冠词 / 物主词 / 指示词（六语）。
    static let thirdPartySubjectDeterminers: Set<String> = [
        "my", "his", "her", "our", "their", "your", "the", "a", "an", "that", "these", "those",
        "mon", "ma", "mes", "son", "sa", "ses", "notre", "nos", "votre", "vos", "leur", "leurs", "le", "la", "les", "un", "une", "cette", "ces",
        "mein", "meine", "meinem", "meinen", "meiner", "dein", "deine", "sein", "seine", "ihr", "ihre", "unser", "unsere", "der", "die", "das", "ein", "eine",
        "mi", "mis", "tu", "tus", "su", "sus", "el", "los", "las", "nuestro", "nuestra", "nuestros", "nuestras", "una", "este", "ese", "esa",
        "o", "os", "as", "meu", "minha", "meus", "minhas", "seu", "sua", "nosso", "nossa", "um", "uma", "esse", "essa",
    ]
    static let thirdPartySubjectCoordinators: Set<String> = ["and", "et", "und", "y", "e"]
    /// 主语段：从小句首到谓词，至多四个词，⛔ 跨标点（逗号 / 冒号把段切开）。
    static let thirdPartySubjectSpan = #"((?:[\p{L}'’\-]+\s+){0,3}?[\p{L}'’\-]+)"#
    static func thirdPartyIdiomSpanPattern(_ anchor: String, _ predicate: String) -> String {
        anchor + thirdPartySubjectSpan + predicate
    }
    /// 与 `thirdPartyIdiomSubjectPatterns` 同一批谓词（外加 v28.1 那一支的 treated / shouted / got + 东西），主语换成整段；
    /// 小句首另认五语的并列连词（and / et / und / y / e …）。德语倒装单列一条：时间状语 + hat + 主语 + … + getankt / eingekauft。
    static let thirdPartyIdiomSpanPatterns: [String] = [
        thirdPartyIdiomSpanPattern(#"(?:^|[,;:.!?]\s*|\b(?:and|but|so)\s+)"#, #"\s+(?:(?:has|had|have|just|already|kindly|generously|finally|also)\s+)*(?:covered|covers|is\s+covering|took\s+care\s+of|takes\s+care\s+of|sorted(?:\s+out)?|handled|footed|picked\s+up|pays\s+for|is\s+paying\s+for|will\s+(?:pay\s+for|cover)|stood|treated\s+(?:us|me|everyone)\s+to)\s+(?!(?:by|with|for\s+me)\b)\p{L}"#),
        thirdPartyIdiomSpanPattern(#"(?:^|[,;:.!?]\s*|\b(?:and|but|so)\s+)"#, #"\s+(?:(?:has|had|just|already|kindly)\s+)*(?:got|bought|grabbed|stood)\s+(?:(?:a|the|us|me|everyone|our|some)\s+)*(?:round|rounds|drinks|coffees?|beers?|pints?|teas?|tickets?)\b"#),
        thirdPartyIdiomSpanPattern(#"(?:^|[,;:.!?]\s*|\b(?:and|but|so)\s+)"#, #"\s+(?:(?:has|had|just|already)\s+)*did\s+(?:the|a|our|my)\s+(?:(?:big|weekly|food|grocery|supermarket)\s+)?(?:shop|shopping|groceries)\b"#),
        thirdPartyIdiomSpanPattern(#"(?:^|[,;:.!?]\s*|\b(?:and|but|so)\s+)"#, #"\s+(?:(?:has|had|just|already|also)\s+)*(?:chipped|pitched|kicked)\s+in\b"#),
        thirdPartyIdiomSpanPattern(#"(?:^|[,;:.!?]\s*|\b(?:and|but|so)\s+)"#, #"\s+(?:(?:has|had|just|already|kindly)\s+)*(?:treated|shouted|got)\s+(?:it|this|that|the\s+(?:bill|tab|check|cheque|cost|lot|meal|round)|me|us|everyone|everybody|lunch|dinner|breakfast|drinks|coffee)\b"#),
        thirdPartyIdiomSpanPattern(#"(?:^|[,;:.!?]\s*|\b(?:et|mais|puis|alors)\s+)"#, #"\s+(?:a|ont)\s+(?:(?:enfin|d[ée]j[àa]|gentiment|encore|aussi)\s+)*(?:pris\s+(?:l['’]addition|la\s+note|la\s+facture|les\s+places|les\s+billets|le\s+caf[ée]|l['’]ap[ée]ro|la\s+tourn[ée]e)|fait\s+(?:les\s+courses|le\s+plein|le\s+march[ée])|pris\s+en\s+charge|r[ée]gal[ée]|mis\s+de\s+l['’]essence)"#),
        thirdPartyIdiomSpanPattern(#"(?:^|[,;:.!?]\s*|\b(?:et|mais|puis|alors)\s+)"#, #"\s+(?:s['’]est|se\s+sont)\s+occup[ée]e?s?\s+d"#),
        thirdPartyIdiomSpanPattern(#"(?:^|[,;:.!?]\s*|\b(?:und|aber)\s+)"#, #"\s+hat\s+(?:[^\s.;!?]+\s+){0,4}?(?:getankt|eingekauft|die\s+rechnung\s+(?:übernommen|uebernommen|beglichen|bezahlt))\b"#),
        #"(?:^|[,;:.!?]\s*|\b(?:und|aber)\s+)(?:[\p{L}'’\-]+\s+){1,2}?hat\s+(?!(?:es|das|man|ich|wir|mich|uns|dich|euch|sich)\b)([\p{L}'’\-]+)\s+(?:(?!(?:ich|wir|habe|haben|hab)\b)[^\s.;!?]+\s+){0,4}?(?:getankt|eingekauft|die\s+rechnung\s+(?:übernommen|uebernommen|beglichen|bezahlt))\b"#,
        thirdPartyIdiomSpanPattern(#"(?:^|[,;:.!?]\s*|\b(?:y|pero|luego)\s+)"#, #"\s+(?:ya\s+)?(?:se\s+(?:encarg[óo]|encargaron|ha\s+encargado|han\s+encargado|hizo\s+cargo|hicieron\s+cargo|ha\s+hecho\s+cargo)\s+de|hizo\s+la\s+compra|llen[óo]\s+el\s+dep[óo]sito|invit[óo]|puso\s+(?:la\s+gasolina|el\s+dinero))"#),
        thirdPartyIdiomSpanPattern(#"(?:^|[,;:.!?]\s*|\b(?:e|mas|depois)\s+)"#, #"\s+(?:j[áa]\s+)?(?:abasteceu|abasteceram|tratou\s+d[aoe]s?|trataram\s+d[aoe]s?|fez\s+as\s+compras|fizeram\s+as\s+compras|encheu\s+o\s+dep[óo]sito|p[ôo]s\s+gasolina|meteu\s+gasolina)"#),
    ]
    /// 句里明说的第一人称付款（六语）。
    static let thirdPartyIdiomOwnPaymentPattern = #"(?<![\p{L}])i\s+(?:(?:have|had|just|already|also|then|personally|actually)\s+)*(?:paid|spent|bought|covered|settled|got)(?![\p{L}])|(?<![\p{L}])j['’]ai\s+(?:(?:d[ée]j[àa]|aussi)\s+)?(?:pay[ée]|achet[ée]|d[ée]pens[ée]|r[ée]gl[ée])(?![\p{L}])|(?<![\p{L}])(?:ich\s+habe|habe\s+ich)(?![\p{L}])[^.;!?]{0,40}(?<![\p{L}])(?:bezahlt|gezahlt|gekauft|ausgegeben)(?![\p{L}])|(?<![\p{L}])(?:pagu[ée]|gast[ée]|compr[ée]|paguei|gastei|comprei)(?![\p{L}])|我(?:自己|本人)?(?:刚刚|刚|已经|也|又|先|再)*(?:付了|花了|买了|交了|付的|买的|出了|掏了|刷的卡|刷了卡)"#
    /// 拉丁五语「主语 + 惯用谓词」：第 1 组是主语（交给第一人称表筛）。
    static let thirdPartyIdiomSubjectPatterns: [String] = [
        // EN：X covered / took care of / sorted / handled / footed / picked up / is paying for + 任意宾语（过去式的 paid for 归既有的付款人读者，它按带钱的小句判）；
        //     X got a round / the drinks (in)；X did the (food) shop。
        #"(?:^|[,;:.!?]\s*|\b(?:and|but|so)\s+)((?:my|his|her|our|their|the|your)\s+[\p{L}'’\-]+|[\p{L}'’\-]+)\s+(?:(?:has|had|have|just|already|kindly|generously|finally|also)\s+)*(?:covered|covers|is\s+covering|took\s+care\s+of|takes\s+care\s+of|sorted(?:\s+out)?|handled|footed|picked\s+up|pays\s+for|is\s+paying\s+for|will\s+(?:pay\s+for|cover)|stood|treated\s+(?:us|me|everyone)\s+to)\s+(?!(?:by|with|for\s+me)\b)\p{L}"#,
        #"(?:^|[,;:.!?]\s*|\b(?:and|but|so)\s+)((?:my|his|her|our|their|the|your)\s+[\p{L}'’\-]+|[\p{L}'’\-]+)\s+(?:(?:has|had|just|already|kindly)\s+)*(?:got|bought|grabbed|stood)\s+(?:(?:a|the|us|me|everyone|our|some)\s+)*(?:round|rounds|drinks|coffees?|beers?|pints?|teas?|tickets?)\b"#,
        #"(?:^|[,;:.!?]\s*|\b(?:and|but|so)\s+)((?:my|his|her|our|their|the|your)\s+[\p{L}'’\-]+|[\p{L}'’\-]+)\s+(?:(?:has|had|just|already)\s+)*did\s+(?:the|a|our|my)\s+(?:(?:big|weekly|food|grocery|supermarket)\s+)?(?:shop|shopping|groceries)\b"#,
        // EN：X chipped in / pitched in / kicked in（别人凑的钱）。
        #"(?:^|[,;:.!?]\s*|\b(?:and|but|so)\s+)((?:my|his|her|our|their|the|your)\s+[\p{L}'’\-]+|[\p{L}'’\-]+)\s+(?:(?:has|had|just|already|also)\s+)*(?:chipped|pitched|kicked)\s+in\b"#,
        // FR：X a pris l'addition / la note · a fait les courses / le plein · s'est occupé(e)(s) de · a pris en charge · a régalé。
        #"(?:^|[,;:.!?]\s*)((?:mon|ma|mes|son|sa|ses|notre|nos|leur|leurs|le|la|les)\s+[\p{L}'’\-]+|l['’][\p{L}\-]+|[\p{L}'’\-]+|il|elle|ils|elles)\s+(?:a|ont)\s+(?:(?:enfin|d[ée]j[àa]|gentiment|encore|aussi)\s+)*(?:pris\s+(?:l['’]addition|la\s+note|la\s+facture|les\s+places|les\s+billets|le\s+caf[ée]|l['’]ap[ée]ro|la\s+tourn[ée]e)|fait\s+(?:les\s+courses|le\s+plein|le\s+march[ée])|pris\s+en\s+charge|r[ée]gal[ée]|mis\s+de\s+l['’]essence)"#,
        #"(?:^|[,;:.!?]\s*)((?:mon|ma|mes|son|sa|ses|notre|nos|leur|leurs|le|la|les)\s+[\p{L}'’\-]+|l['’][\p{L}\-]+|[\p{L}'’\-]+|il|elle|ils|elles)\s+(?:s['’]est|se\s+sont)\s+occup[ée]e?s?\s+d"#,
        // DE：X hat getankt / eingekauft（hat = 3. Person；ich habe / wir haben ⛔）。
        #"(?:^|[,;:.!?]\s*)((?:mein|meine|meinem|meinen|sein|seine|ihr|ihre|unser|unsere|der|die|das)\s+[\p{L}'’\-]+|[\p{L}'’\-]+|er|sie)\s+hat\s+(?:[^\s.;!?]+\s+){0,4}?(?:getankt|eingekauft|die\s+rechnung\s+(?:übernommen|uebernommen|beglichen|bezahlt))\b"#,
        // ES：X se encargó de / se hizo cargo de / hizo la compra / llenó el depósito（3.ª persona；me encargué / me hice cargo ⛔）。
        #"(?:^|[,;:.!?]\s*)((?:mi|mis|su|sus|el|la|los|las|nuestro|nuestra)\s+[\p{L}'’\-]+(?:\s+de\s+[\p{L}'’\-]+)?|[\p{L}'’\-]+|[ée]l|ella|ellos|ellas)\s+(?:ya\s+)?(?:se\s+(?:encarg[óo]|encargaron|ha\s+encargado|han\s+encargado|hizo\s+cargo|hicieron\s+cargo|ha\s+hecho\s+cargo)\s+de|hizo\s+la\s+compra|llen[óo]\s+el\s+dep[óo]sito|invit[óo]|puso\s+(?:la\s+gasolina|el\s+dinero))"#,
        // PT：X abasteceu / tratou da conta / fez as compras / encheu o depósito（3.ª pessoa；abasteci / tratei ⛔）。
        #"(?:^|[,;:.!?]\s*)((?:o|a|os|as)\s+(?:meu|minha|meus|minhas|seu|sua|nosso|nossa)\s+[\p{L}'’\-]+|(?:o|a|os|as|meu|minha)\s+[\p{L}'’\-]+|[\p{L}'’\-]+|ele|ela|eles|elas)\s+(?:j[áa]\s+)?(?:abasteceu|abasteceram|tratou\s+d[aoe]s?|trataram\s+d[aoe]s?|fez\s+as\s+compras|fizeram\s+as\s+compras|encheu\s+o\s+dep[óo]sito|p[ôo]s\s+gasolina|meteu\s+gasolina)"#,
    ]
    /// 不要主语的那几种（介词框架、被动施事、谁也不是本人的固定说法）。
    static let thirdPartyIdiomPatterns: [String] = [
        // 单位的卡 / 单位出钱。
        #"(?<![\p{L}])(?:on\s+(?:the|my)\s+(?:company|corporate|work|business|firm)\s+(?:credit\s+)?card|(?:went|go(?:es)?)\s+on\s+(?:the\s+)?(?:company|corporate|work|business|firm)\s+(?:credit\s+)?card|company\s+(?:credit\s+)?card|corporate\s+card|on\s+(?:the\s+)?(?:company|firm|business)(?:'s)?\s+(?:account|tab|dime|expense\s+account)|paid\s+by\s+(?:the\s+)?(?:company|firm|office|employer|client|work))(?![\p{L}])"#,
        // EN 被动：covered / picked up / taken care of / sorted by X（⛔ by me）。
        #"(?<![\p{L}])(?:covered|picked\s+up|taken\s+care\s+of|sorted|footed|handled|treated)\s+by\s+(?!(?:me|myself)(?![\p{L}]))\p{L}"#,
        // FR：pris en charge par · aux frais de · à la charge de · c'est X qui paie / a payé（⛔ moi）。
        #"(?<![\p{L}])(?:pris(?:e|es)?\s+en\s+charge\s+par\s+(?!moi(?![\p{L}]))|aux\s+frais\s+d(?:e|u|es)\s+(?!moi(?![\p{L}]))|[àa]\s+la\s+charge\s+d(?:e|u|es)\s+(?!moi(?![\p{L}]))|c['’]est\s+(?!moi(?![\p{L}])|nous(?![\p{L}]))[^.;!?,]{1,40}?\s+qui\s+(?:a\s+)?(?:pay[ée]|paie|paye|r[ée]gl[ée]|r[èe]gle|offert|invit[ée]|pris\s+en\s+charge))"#,
        // DE：geht / ging auf X（⛔ auf mich / uns / meine Kosten：das geht auf mich = ich zahle；⛔ auf die Rechnung / auf Karte：那是记在账上 / 刷卡）·
        //     auf Firmenkosten / auf Kosten von X · X zahlt / übernimmt / trägt（3. Person Präsens）。
        #"(?<![\p{L}])(?:(?:geht|ging|gingen|gehen)\s+auf\s+(?!(?:mich|uns|(?:meine|unsere)\s+(?:kosten|rechnung|karte)|(?:mein|unser)\s+konto|(?:meinen|unseren)\s+deckel|(?:die\s+|der\s+)?rechnung|karte|kreditkarte|ec-?karte|girokarte|konto)(?![\p{L}]))(?:\p{L}+\s+){0,2}?\p{L}+|auf\s+(?:firmenkosten|kosten\s+(?:der|des|von|meines|meiner|seines|seiner|ihres|ihrer)\s+\p{L}+)|(?:zahlt|übernimmt|uebernimmt|trägt|traegt)\s+(?:die|der|das|den|mein|meine|meinen|alles)(?![\p{L}]))"#,
        // ES：corre / corrió a cargo de · por cuenta de X（⛔ mí）· invitó X · la empresa paga / cubre。
        #"(?<![\p{L}])(?:corr(?:e|i[óo]|ieron|en)\s+a\s+cargo\s+d|a\s+cargo\s+de\s+(?:la|el|mi|mis|su|sus|nuestr[oa])\s+\p{L}|por\s+cuenta\s+de\s+(?!m[íi](?![\p{L}]))\p{L}|(?:^|[,;:.!?]\s*)invit[óo]\s+\p{L}|(?:paga|pagan|cubre|cubren|costea|costean)\s+(?:el|la|los|las|mi|mis|todo)(?![\p{L}]))"#,
        // PT：ficou / ficaram / fica por conta de · foi / foram pago(s) pelo / pela · a empresa paga / cobre。
        #"(?<![\p{L}])(?:fic(?:ou|aram|a|am)\s+por\s+conta\s+d|(?:foi|foram)\s+pag[oa]s?\s+pel[oa]s?\s+(?!mim(?![\p{L}]))|(?:paga|pagam|cobre|cobrem|custeia|custeiam)\s+(?:o|a|os|as|meu|minha|tudo)(?![\p{L}]))"#,
    ]
    /// 中文的「别人付的」动作（只在前面紧挨着一个人 / 单位时算，判在 `thirdPartyPayerIdiom` 里）。
    static let thirdPartyIdiomVerbsCJK = #"刷卡|刷的卡|刷了卡|刷的|付款|付的款|付了款|付钱|付的钱|付了钱|请客|请的客|请的|订的|出钱|出的钱|出了钱|掏钱|掏的钱|掏了钱|掏腰包|买单|埋单|结账|结的账|出(?=[，,。；;！!]|$)|出的(?![去来现门差])"#
    /// 人或单位作主语的尾巴（⛔ 只有「我 / 我自己」不算）。
    static let thirdPartyActorTailCJK = #"(?:老公|老婆|媳妇|丈夫|妻子|太太|先生|爸爸|妈妈|爸|妈|父母|爸妈|哥哥|姐姐|弟弟|妹妹|哥|姐|弟|妹|爷爷|奶奶|外公|外婆|公公|婆婆|岳父|岳母|叔叔|阿姨|舅舅|姑姑|同事|朋友|室友|舍友|老板|领导|客户|同学|老师|邻居|对象|男朋友|女朋友|男友|女友|孩子|儿子|女儿|闺蜜|兄弟|家人|公司|单位|学校|部门|团队|甲方|他们|她们|他|她|(?:小|老|阿)\p{Han})"#

    /// 付款主体与钱必须在同一小句共证；在取主体之前保留并列主语，不能把 and I / und ich 切成唯一本人。
    /// - Parameters:
    ///   - categories: 用户的分类名（U-1 证据 ②）；路由层那个读者没有这份名单，传空 = 少认一样证据（只会多问）。
    ///   - accounts: 活卡名单（证据 ⑤ 的「用 + 活卡名」）。
    static func thirdPartyPaymentNeedsClarification(_ text: String, categories: [String] = [], accounts: [String] = []) -> Bool {
        let normalized = spacedNormalize(paymentConstraintView(text))
        // ⭐ v28.1：句子任何位置出现「别人付的」说法（was on my boss / dad covered it / m'a invité / hat mich eingeladen / me invitó /
        //   me convidou …）⇒ 付款人没证明，问一句（碑在 `thirdPartyPayerConstruction`）。
        if thirdPartyPayerConstruction(paymentConstraintView(text)) { return true }
        let agency = paymentAgencyUnitRanges(normalized)
        if agency.ambiguousAgentTail { return true }
        // 与收入判断共用真实金额选择/区间；本读者保留日期原文并连接已证明的施事尾片。
        let units = incomeMoneyUnits(normalized, unitRanges: agency.ranges, maskingNonMoneyDigits: false)
        func captures(_ pattern: String, in unit: String) -> [String]? {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
                  let hit = regex.firstMatch(in: unit, range: NSRange(unit.startIndex..., in: unit)) else { return nil }
            let ns = unit as NSString
            return (1..<hit.numberOfRanges).map { ns.substring(with: hit.range(at: $0)) }
        }
        func afterBoundedPlace(_ prefix: String) -> String? {
            // 成对引号明确结束地点对象；对象后的实际主语仍完整保留。
            let preps = merchantPlacePrepositions.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")
            let quoted = #"^(?:"# + preps + #")\s*(?:「[^「」]+」|『[^『』]+』|“[^“”]+”|\"[^\"]+\")\s*"#
            if let regex = try? NSRegularExpression(pattern: quoted, options: [.caseInsensitive]),
               let hit = regex.firstMatch(in: prefix, range: NSRange(prefix.startIndex..., in: prefix)) {
                return (prefix as NSString).substring(from: NSMaxRange(hit.range)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            // 仅复用已注册活动词的完整CJK片段，不把开放NP中的他人姓名吞掉。
            let cjkTerms = AssistantRouterRules.spendingActivityWords.filter { word in
                word.count >= 2 && word.unicodeScalars.allSatisfy { (0x4E00...0x9FFF).contains($0.value) }
            }.sorted { $0.count > $1.count }
            for prep in merchantPlacePrepositions where prep.first?.isASCII == false {
                guard prefix.hasPrefix(prep) else { continue }
                let tail = prefix.dropFirst(prep.count).trimmingCharacters(in: .whitespacesAndNewlines)
                if let word = cjkTerms.first(where: { tail.hasPrefix($0) }) {
                    return tail.dropFirst(word.count).trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
            let cjk = merchantPlacePrepositions.filter { $0.first?.isASCII == false }
                .map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")
            let latin = merchantPlacePrepositions.filter { $0.first?.isASCII == true }
                .map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")
            let place = #"^(?:(?:"# + cjk + #")\s*|(?:"# + latin + #")\s+)[a-zà-öø-ÿ][a-zà-öø-ÿ0-9'&.\-]*(?=\s|$)\s*"#
            guard let regex = try? NSRegularExpression(pattern: place, options: [.caseInsensitive]),
                  let hit = regex.firstMatch(in: prefix, range: NSRange(prefix.startIndex..., in: prefix)) else { return nil }
            return (prefix as NSString).substring(from: NSMaxRange(hit.range)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        func subject(_ prefix: String) -> String {
            // 时间状语使用实际日期读者，不能把“昨天我”或德语倒装前的 gestern 当付款人。
            let dated = dayPrior(prefix).remainder.trimmingCharacters(in: .whitespacesAndNewlines)
            return afterBoundedPlace(dated) ?? dated
        }
        func isClosedPurchaseActivity(_ text: String) -> Bool {
            // 类别名本身不证明主体；只认整段已经登记、且明示购买动作的活动短语。
            AssistantRouterRules.icuHit(#"^(?:买|吃|喝|点)[\p{Han}]+$"#, text)
                && AssistantRouterRules.spendingActivityWords.contains(text)
        }
        func isElidedSubjectActivity(_ text: String) -> Bool {
            // ⭐ v28（NF-v27-2）：**句首就是交易 / 服务动作**（买 / 购买 / 入手 / 改 / 换 / 修 / 看 …）⇒ 主语省略 = 说话的人自己 ——
            //   中文记账句的常态，与上面那条「买药 / 吃饭」同一个结构，只是不再要求整段短语恰好登记在活动词表里。
            //   病例：盲写 set A spA-zh-01「买退烧药花了 32 元」、set C「买感冒药花了36」「入手了一副降噪耳机，花了899」「改裤脚花了20块钱」
            //   「换手机屏幕花了350」—— 修前一律被读成「付款人没证明」⇒ 金额清空（误拒）；「买药花了 32 元」早就按本人读。
            //   ⚠️ 动作后面⛔ 不许出现施事 / 使役 / 受益标记或人称（被 / 由 / 让 / 叫 / 替 / 帮 / 给 / 我 / 你 / 他 / 她 / 它 / 们）——
            //   「买票他花了 200」「买给我妈的药」照旧问；句首是人（「我妈买药」「同事买咖啡」「他买票」）根本进不来这一支。
            //   ⚠️ 几个会接成人 / 时间名词的字头排除（配偶 / 租客 / 办公室 / 去年）。
            let trimmed = text.trimmingCharacters(in: CharacterSet(charactersIn: " ，,、。"))
            guard let parts = captures(#"^(?:购买|购入|购置|采购|入手|预订|买|订|点|充|办(?!公)|修|改|换|剪|洗|做|配(?!偶)|租(?![客户])|寄|打|看|交|补|装|加|拍|烫|染|坐|搭|喝|吃|玩|去(?!年))(?:了|过)?(.+)$"#, in: trimmed) else { return false }
            let rest = parts[0]
            // ⚠️ 宾语末尾像一个人（小王 / 老李 / 妈妈 / 同事 / 室友 …）⇒ 那是后置的付款人（「在超市买菜小王花了25元」，v14 在案读者），照旧问。
            //   失败方向只会是多问：「买个小包」「买老干妈」这类末尾像人的商品名也会问一句（宁可误问，⛔ 不把别人付的记成本人支出）。
            let personTail = #"(?:(?:小|老|阿)\p{Han}|[妈爸哥姐弟妹姨舅叔婶爷奶公婆]{1,2}|同事|朋友|室友|舍友|老板|同学|老师|邻居|对象|老公|老婆|男友|女友|男朋友|女朋友|孩子|儿子|女儿|闺蜜|兄弟|家人|客户|领导)$"#
            guard !AssistantRouterRules.icuHit(#"[被由让叫替帮给我你他她它们]"#, rest),
                  !AssistantRouterRules.icuHit(personTail, rest),
                  AssistantRouterRules.icuHit(#"^[\p{Han}A-Za-z0-9·\s]+$"#, rest) else { return false }
            // ⭐ v28.1（B1 (a)）：句首整段是登记过的活动词（打车 / 吃饭 / 买菜 / 看电影 / 打车费 …）而后面还有字 ⇒ 那几个字必须也是封闭的，
            //   否则多半是付款人（「打车王芳」「吃饭王芳」「打车费王芳」）⇒ 不当证据。封闭 = 又一个活动词、「和 / 跟 / 加 / 再 + 活动词」、
            //   「回 / 去 / 到 + 地点」（地点里没人、末尾不像全名）、或又一个干净的动作短语（「吃饭喝酒」）。
            func closedContinuation(_ remainder: String) -> Bool {
                let r = remainder.trimmingCharacters(in: CharacterSet(charactersIn: " ，,、"))
                if r.isEmpty || registeredActivitiesCJK.contains(r) { return true }
                // 活动词和付款动词之间只夹着金额本身（「打车 38 花了」）⇒ 封闭。
                if AssistantRouterRules.icuHit(#"^[0-9.,\s]+(?:块钱|块|元钱|元|毛|角)?$"#, r) { return true }
                if let tail = captures(#"^(?:和|跟|加|再|还有|以及)(.+)$"#, in: r), registeredActivitiesCJK.contains(tail[0]) { return true }
                if let place = captures(#"^(?:回|去|到)(\p{Han}{1,6})$"#, in: r) {
                    return ownTopicSpanIsPersonFreeCJK(place[0]) && !endsWithBareFullNameCJK(place[0]) && !isBareFullNameCJK(place[0])
                }
                return isElidedSubjectActivity(r)
            }
            let compact = trimmed.filter { !$0.isWhitespace }
            if let word = registeredActivitiesCJK.first(where: { compact.hasPrefix($0) && compact.count > $0.count }),
               !closedContinuation(String(compact.dropFirst(word.count))) { return false }
            // ⭐ v28.1（B1 (b)）：开放的东西末尾像一个不带标记的全名（「买退烧药王芳」）⇒ 不当证据。
            return !endsWithBareFullNameCJK(rest)
        }
        func purchaseAndSettlementHaveOneActor(_ unit: String, predicates: [NSTextCheckingResult]) -> Bool {
            // “买了商品，已付钱”是购买与结算同一事件；两个任意付款谓词仍然不合并。
            // ⭐ AW4 ㉗（2026-11-01，P9 `s-quantifier` 回退）：「买了 2 杯咖啡花了 16」「买了一本书花了 45」—— 买了什么、花了多少，
            //   同一件事、同一个人（省略主语 = 说话的人）。`5092a8f5` 把「买了 / 花了」都收进付款谓词之后，这一句数出两个谓词、
            //   被「先确认最终金额」那一道（`725e4b91`）收走金额。⇒ 第二个谓词是「花了」时同样合并，条件见下面 `花了` 那一支：
            //   两个谓词之间只许是**买的东西**，⛔ 不许夹着另一个付款人（代词 / 称谓 / 「小王」/ 全名）——
            //   「小王买了咖啡我花了 16」「买了咖啡小王花了 16」照旧问。
            guard predicates.count == 2 else { return false }
            let ns = unit as NSString
            let settlement = ns.substring(with: predicates[1].range)
            guard ns.substring(with: predicates[0].range) == "买了",
                  ["付了", "支付了", "花了"].contains(settlement),
                  incomeMoneySpans(in: ns.substring(to: predicates[1].range.location)).isEmpty else { return false }
            var buyer = dayPrior(ns.substring(to: predicates[0].range.location)).remainder
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if let parts = captures(#"^(?:我自己|我本人|我)?(?:刚刚|刚|已经|已)*(.*)$"#, in: buyer) { buyer = parts[0] }
            // 地点要有闭合边界：成对引号，或止于第一个商店/市场类名词；后面的实际主体不能消失。
            if let parts = captures(#"^在(?:「[^「」]+」|『[^『』]+』|“[^“”]+”|[\p{Han}]*?(?:店|超市|市场|商场|馆))(.*)$"#, in: buyer) {
                buyer = parts[0]
            }
            if !buyer.isEmpty {
                guard let recipient = captures(#"^给([\p{Han}]+)$"#, in: buyer)?.first,
                      !AssistantRouterRules.icuHit(#"[被由让叫替帮和跟与及但而的]"#, recipient) else { return false }
            }
            let middle = ns.substring(with: NSRange(location: NSMaxRange(predicates[0].range),
                                                   length: predicates[1].range.location - NSMaxRange(predicates[0].range)))
            if settlement == "花了" {
                // ⭐ AW4 ㉗：中间那一段整段是买的东西（可带数量与一个逗号）；人称 / 施事字、称谓与「小 / 老 / 阿 + 字」、
                //   不带标记的全名一律不算（判据整条转调本节那几份现成的读者，⛔ 不在这里另写一份人名表）。
                //   ⚠️ 买的人那一格必须是空的（省略主语 /「我」），⛔ 不认上面那条「给 X」—— 句里多一个人就照旧问一句
                //   （「给妈妈买了药，花了 50」照旧问：`LedgerSentenceTests.nfV29OneFixesStayNarrow` 钉着，这一批不改它）。
                let item = middle.trimmingCharacters(in: CharacterSet(charactersIn: " ，,"))
                return buyer.isEmpty && !item.isEmpty
                    && AssistantRouterRules.icuHit(#"^[\p{Han}A-Za-z0-9·\s]+$"#, item)
                    && !AssistantRouterRules.icuHit(#"[被由让叫替帮和跟与及但而我你他她它们]"#, item)
                    && ownTopicSpanIsPersonFreeCJK(item)
                    && !endsWithBareFullNameCJK(item) && !isBareFullNameCJK(item)
            }
            guard let parts = captures(#"^([\p{Han}]+)[，,]\s*((?:我自己|我本人|我)?(?:已经|已|刚刚|刚)(?:刷卡|用卡|用现金)?)$"#, in: middle),
                  !AssistantRouterRules.icuHit(#"[被由让叫替帮和跟与及但而我你他她它们]"#, parts[0]) else { return false }
            return true
        }
        func afterCompletedService(_ prefix: String) -> String? {
            // 完成服务的状语和明确本人主体分开；不截取任意“……我”或并列名单。
            let pieces = prefix.components(separatedBy: CharacterSet(charactersIn: "，,"))
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            guard pieces.count <= 2, let last = pieces.last else { return nil }
            if pieces.count == 2 {
                let activities = AssistantRouterRules.spendingActivityWords.filter { word in
                    word.unicodeScalars.allSatisfy { (0x4E00...0x9FFF).contains($0.value) }
                }.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")
                guard AssistantRouterRules.icuHit(#"^(?:午休|下班后|上班前|刚刚|刚)?去(?:"# + activities + #")$"#, pieces[0]) else { return nil }
            }
            guard let parts = captures(#"^(?:剪|洗|修|吃|喝|看|买|做)完([\p{Han}]+?)(我(?:自己|本人)?(?:已经|已|刚刚|刚|亲自|确实)*)$"#, in: last),
                  !AssistantRouterRules.icuHit(#"[被由让叫替帮和跟与及但而我你他她它们]"#, parts[0]) else { return nil }
            return parts[1]
        }
        return units.contains { unit in
            let sponsors = paymentSponsorOwners(unit)
            if paymentClauseRelation(unit).blocksConfirmation { return true }
            if sponsors.contains(where: { !$0.personal || $0.denied }) { return true }
            if !sponsors.isEmpty,
               AssistantRouterRules.icuHit(#"\b(?:it|this|that)\s+(?:is|was)\s+(?:his|hers|theirs|ours|yours)\b"#, unit) { return true }
            // 同一带钱单元有多个付款谓词时，不能让第一处本人主语授权后一个谓词的金额。
            let predicates = (try? NSRegularExpression(pattern: paymentPredicatePattern, options: [.caseInsensitive]))?
                .matches(in: unit, range: NSRange(unit.startIndex..., in: unit)) ?? []
            let singlePurchase = purchaseAndSettlementHaveOneActor(unit, predicates: predicates)
            if predicates.count > 1 && !singlePurchase { return true }
            // 施事可在金额前后，也可与金额隔冒号；扫描整个对应带钱单元，不能只看 afterMoney。
            let ns = unit as NSString
            let money = incomeMoneySpans(in: unit).map(\.range)
            // 标点本身不证明有第三方；显式施事仍扫描整个金额小句与已绑定尾片。
            for (predicate, marker, personalActor) in paymentAgentFamilies where predicates.isEmpty || AssistantRouterRules.icuHit(predicate, unit) {
                guard let regex = try? NSRegularExpression(pattern: marker, options: [.caseInsensitive]) else { continue }
                for hit in regex.matches(in: unit, range: NSRange(location: 0, length: ns.length)) {
                    let start = NSMaxRange(hit.range)
                    let end = money.first(where: { $0.location >= start })?.location ?? ns.length
                    var actor = ns.substring(with: NSRange(location: start, length: max(0, end - start)))
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if end < ns.length {
                        // 金额前的“by me: £25”可去掉紧邻金额的标签冒号/币符；名单内部标点一字不删。
                        while let last = actor.last,
                              last.isWhitespace || last == ":" || last == "："
                                || last.unicodeScalars.allSatisfy({ $0.properties.generalCategory == .currencySymbol }) {
                            actor.removeLast()
                        }
                    }
                    // ⭐ v28（失败表行 45）：「付了一节课 80，是 AA 的，报税要用」——「是」后面是分摊说法（AA / AA 制），不是付款人；
                    //   共享那一格另有读者（`shared`），这里⛔ 不当第三方。「是小王」「是我和小王 AA 的」照旧问；
                    //   AA 后面接着的小句里有人（「是 AA 的，小王请客」）也照旧问。
                    if let rest = ownTopicCaptures(#"^aa(?:\s*制)?(?:\s*的)?\s*(?:[，,;；。.!！]\s*(.*))?$"#, actor),
                       ownTopicSpanIsPersonFreeCJK(rest[0]),
                       !AssistantRouterRules.icuHit(ownTopicPersonWordsLatin, rest[0]) { continue }
                    if !AssistantRouterRules.icuHit(personalActor, actor) { return true }
                }
            }
            if singlePurchase { return false }
            if let parts = captures(#"^\s*(.*?)\b"# + expenseVerbsEN + #"\b"#, in: unit) {
                // 独立话语状语不是付款人；只消费完整句首前缀，剩下的本人/共同主体仍须完整证明。
                let prefix = parts[0].icuReplacingOccurrences(of: #"^separately\s*[,，]\s*(?=i(?:\s|$))"#, with: "", options: [.regularExpression, .caseInsensitive])
                let actor = subject(prefix)
                if actor.isEmpty { return false }
                // ⭐ v28（U-1 · P-b）：「lunch paid £12」—— 动词前恰好是不会自己付钱的活动词 / 不像人的用户分类名 ⇒ 本人（碑在 `ownTopicEvidenceLatin`）。
                if ownTopicEvidenceLatin(actor, categories: categories) { return false }
                // ⭐ v31：付款动词紧挨着的那一小句就是「I」（「drinks with Hannah, I paid, £32」）—— 前面逗号隔开的是话题，⛔ 不是付款人。
                if let lastPiece = actor.split(whereSeparator: { ",，;；".contains($0) }).last.map({ $0.trimmingCharacters(in: .whitespaces) }),
                   lastPiece != actor.trimmingCharacters(in: .whitespaces),
                   AssistantRouterRules.icuHit(#"^i(?:\s+(?:have|had|just|already|personally|actually|then|also))*$"#, lastPiece) { return false }
                return !AssistantRouterRules.icuHit(#"^(?:i(?:\s+(?:have|had|just|already|personally|actually))*|just|already|personally|actually)$"#, actor)
            }
            if let parts = captures(#"^\s*(.*?)\b(habe|haben|hat|hatte|hatten)\s+(.*?)\b"# + expenseParticiplesDE + #"\b"#, in: unit) {
                let beforeAuxiliary = subject(parts[0])
                guard ["habe", "hatte"].contains(parts[1].lowercased()) else { return true }
                if !beforeAuxiliary.isEmpty { return beforeAuxiliary != "ich" }
                // 倒装只有辅助动词后、实际金额前的完整本人主体才成立；und ich 不能靠末尾 ich 获授权。
                let tail = parts[2]
                guard let money = incomeMoneySpans(in: tail).first,
                      let range = Range(NSRange(location: 0, length: money.range.location), in: tail) else { return true }
                let beforeMoney = String(tail[range]).trimmingCharacters(in: .whitespacesAndNewlines)
                // 第一人称 habe/hatte 可以省略 ich；只消耗一个闭合地点短语，不吞掉剩余人名或并列主体。
                if AssistantRouterRules.icuHit(#"^(?:im|am|beim|in\s+der|bei)\s+[\p{L}'’\-]+\s*\p{Sc}?$"#, beforeMoney) { return false }
                return !AssistantRouterRules.icuHit(#"^ich(?:\s+(?:selbst|persönlich|persoenlich|tatsächlich|tatsaechlich|schon|gerade|bereits))*$"#, subject(beforeMoney))
            }
            if let parts = captures(#"^\s*(.*?)\b(ai|a|ont|avons|avais|avait|avaient)\s+(?:(?:déjà|deja|personnellement|effectivement)\s+)*"# + expenseParticiplesFR + #"\b"#, in: unit) {
                return !["ai", "avais"].contains(parts[1].lowercased()) || !["j'", "j’", "je"].contains(subject(parts[0]))
            }
            if let parts = captures(#"^\s*(.*?)\b("# + expenseVerbsESPT + #")\b"#, in: unit) {
                let verb = parts[1].lowercased()
                guard ["pagué", "pague", "paguei", "he pagado", "gasté", "gaste", "gastei", "compré", "compre", "comprei", "dejé", "deje", "deixei", "acabo de abonar"].contains(verb) else { return true }
                let actor = subject(parts[0])
                // ⭐ v28（U-1 · P-b）：第一人称动词前的封闭话题（活动词 / 用户分类名）同样按本人读（碑在 `ownTopicEvidenceLatin`）。
                if ownTopicEvidenceLatin(actor, categories: categories) { return false }
                return !actor.isEmpty && !AssistantRouterRules.icuHit(#"^(?:(?:yo|eu)\s+)?(?:le|les)?$"#, actor)
                    && !["yo", "eu", "ya", "já", "ja"].contains(actor)
            }
            if let parts = captures(#"^\s*(.*?)"# + expenseVerbsCJK, in: unit) {
                // ⭐ v28（U-1 · P-b）：封闭的本人话题证据先读（活动词 / 用户分类 / 「…费 / …票」/「(我)在 + 一段」/「用 + 卡」，碑在本节 MARK）。
                if ownTopicEvidenceCJK(dayPrior(parts[0]).remainder, categories: categories, accounts: accounts) { return false }
                let actor = afterCompletedService(parts[0]) ?? subject(parts[0])
                let adverbs = #"(?:刚刚|刚|已经|已|亲自|实际|确实|真的|又|也|先|再|才|就)*"#
                // 地点/受益人尾部不是可证明的完整付款主语；无法证明时先确认最终金额。
                // 不用任意长度NP、角色或人名词表猜“我在…/替…”仍是唯一本人。
                let personal = #"^(?:我|我自己|我本人)"# + adverbs + #"$"#
                if actor.isEmpty || isClosedPurchaseActivity(actor) || isElidedSubjectActivity(actor) { return false }
                if let own = captures(#"^(我自己|我本人|我)(.*)$"#, in: actor) {
                    let rest = own[1].trimmingCharacters(in: .whitespacesAndNewlines)
                    let activity = afterBoundedPlace(rest) ?? rest
                    if activity.isEmpty || isClosedPurchaseActivity(activity) || isElidedSubjectActivity(activity) { return false }
                    // ⭐ v31：「我刷卡 200 买了件外套」—— 本人主语后面只有支付方式（刷卡 / 用卡 / 扫码 / 用微信 …）与这一笔的数 ⇒ 本人（修前问一句）。
                    if AssistantRouterRules.icuHit(#"^(?:刚刚|刚|已经|已|又|也|先)*(?:刷卡|刷了卡|用卡|用(?:信用卡|银行卡|储蓄卡|微信|支付宝|现金|花呗)|扫码|扫了码)\s*(?:[¥￥]?\s*\d[\d.,]*\s*(?:块钱|块|元)?)?$"#, rest) { return false }
                }
                return !AssistantRouterRules.icuHit(personal, actor)
            }
            // ⭐ v28：「用了 / 花掉 / 花去」是同一件事的另一种说法，⛔ 却不在付款谓词表里 ⇒ 修前「他买票用了 200」「我弟买球鞋用了799」
            //   根本不过主体判据，落成一张**可确认的** 200 / 799 支出草稿（第三方付款被记成本人支出）。同一套主体判据补上这一支；
            //   ⚠️ 只在这里补、⛔ 不并进 `expenseVerbsCJK`（那张表另有多谓词守卫与施事名单两个读者）。
            if let parts = captures(#"^\s*(.*?)(?:用了|花掉了?|花去了?)"#, in: unit) {
                if ownTopicEvidenceCJK(dayPrior(parts[0]).remainder, categories: categories, accounts: accounts) { return false }
                let actor = afterCompletedService(parts[0]) ?? subject(parts[0])
                if actor.isEmpty || isClosedPurchaseActivity(actor) || isElidedSubjectActivity(actor) { return false }
                if let own = captures(#"^(我自己|我本人|我)(.*)$"#, in: actor) {
                    let rest = own[1].trimmingCharacters(in: .whitespacesAndNewlines)
                    let activity = afterBoundedPlace(rest) ?? rest
                    if activity.isEmpty || isClosedPurchaseActivity(activity) || isElidedSubjectActivity(activity) { return false }
                }
                return !AssistantRouterRules.icuHit(#"^(?:我|我自己|我本人)(?:刚刚|刚|已经|已|亲自|实际|确实|真的|又|也|先|再|才|就)*$"#, actor)
            }
            // ⭐ v28.1：「X 买单 / 埋单 / 结账 / 出了 / 掏了」与「X 买的 / 付的 / 花的 / 出的 / 垫的 / 请的 / 报销的」—— 同样是在说谁付的钱，
            //   ⛔ 却不在付款谓词表里 ⇒ 修前「在餐厅朋友买单了 300」「电影票她买的，90」「打车王芳花的 30」「打车钱王芳出了 30」
            //   「公司报销的打车费 60」是可确认的支出草稿（v26 / v27 / v28 都写）。同一套主体判据补上这一支（⚠️ 只在这里补，理由同「用了」那一支）。
            if let parts = captures(#"^\s*(.*?)(?:买单|埋单|结账|结的账|结了账|出了|掏了|掏的|买的|付的|花的|出的|垫的|请的|报销的)"#, in: unit) {
                if ownTopicEvidenceCJK(dayPrior(parts[0]).remainder, categories: categories, accounts: accounts) { return false }
                let actor = afterCompletedService(parts[0]) ?? subject(parts[0])
                if actor.isEmpty || isClosedPurchaseActivity(actor) || isElidedSubjectActivity(actor) { return false }
                // 动词前只有一个绝对日期（「28号买的书 59」——那一句另有日期拒绝）⇒ 不是付款人，照 v28 的落点不管。
                let undated = absoluteDatePatterns.reduce(actor) { text, pattern in
                    text.icuReplacingOccurrences(of: pattern, with: "", options: [.regularExpression, .caseInsensitive])
                }.trimmingCharacters(in: .whitespacesAndNewlines)
                if undated.isEmpty { return false }
                // 动词前紧挨着本人主语（「只记我自己付的」「是我买单的」）⇒ 本人。
                if AssistantRouterRules.icuHit(#"(?:我|我自己|我本人)(?:刚刚|刚|已经|已|亲自|实际|确实|真的|又|也|先|再|才|就)*$"#, actor) { return false }
                // 指示词 + 东西作话题（「这个保温杯买的55块平摊一下」「那个洗头巾买的60块咱俩分」）⇒ 本人买的东西。
                let compactActor = actor.filter { !$0.isWhitespace }
                if let thing = captures(#"^(?:这个|那个|这件|那件|这台|那台|这双|那双|这条|那条|这把|那把|这本|那本|这瓶|那瓶|这盒|那盒|这只|那只|这套|那套|这|那)(\p{Han}{1,8})$"#, in: compactActor)?.first,
                   ownTopicSpanIsPersonFreeCJK(thing), !endsWithBareFullNameCJK(thing), !isBareFullNameCJK(thing),
                   !AssistantRouterRules.icuHit(#"^(?:人|男人|女人|小孩|孩子|家伙|哥们|姑娘|小伙子?|位)$"#, thing) { return false }
                if let own = captures(#"^(我自己|我本人|我)(.*)$"#, in: actor) {
                    let rest = own[1].trimmingCharacters(in: .whitespacesAndNewlines)
                    let activity = afterBoundedPlace(rest) ?? rest
                    if activity.isEmpty || isClosedPurchaseActivity(activity) || isElidedSubjectActivity(activity) { return false }
                }
                return !AssistantRouterRules.icuHit(#"^(?:我|我自己|我本人)(?:刚刚|刚|已经|已|亲自|实际|确实|真的|又|也|先|再|才|就)*$"#, actor)
            }
            // ⭐ v28.1：句里没有付款谓词、只有一个购买动作（入手 / 购买 / 买 / 订 / 点 / 充 / 办 / 租 / 配 / 换 / 修），而动作前面是一个人
            //   （「老公入手一双跑鞋 599」「同事帮我买咖啡 28」）⇒ 付款人是那个人，问一句；前面不是人（「超市买菜 50」「在美团点了外卖 30」）⇒ 不管。
            if let parts = captures(#"^\s*(.*?)(?:入手|购买|购入|采购|买|订|点|充|办|租|配|换|修)"#, in: unit) {
                return cjkSubjectIsAPerson(dayPrior(parts[0]).remainder)
            }
            return false
        }
    }

    /// 并列词与第一人称零宽边界可能位于完整付款主语中；已出现完整付款谓词后，下一小句仍正常切分。
    static func boundaryIsInsidePaymentSubject(_ match: NSTextCheckingResult, text: String, cursor: Int) -> Bool {
        let ns = text as NSString
        let boundary = ns.substring(with: match.range).trimmingCharacters(in: .whitespacesAndNewlines)
        let softSeparators: Set<String> = [",", "，", "、", ":", "：", "—", "–", "-", "(", ")", "（", "）", "[", "]", "【", "】", "{", "}", "*", "…"]
        // 软分隔符不结束付款事实：施事可能在“金额, by/是…”的尾片中。
        // 先保留整个事实，再由完整谓词/主体判断；不能先丢掉无金额尾片。
        if softSeparators.contains(boundary) { return true }
        guard match.range.length == 0 || ["and", "und", "et", "y", "e"].contains(boundary.lowercased()) else { return false }
        let prefix = ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
        let predicate = paymentPredicatePattern
        if AssistantRouterRules.icuHit(predicate, prefix) {
            let namesAnAgent = AssistantRouterRules.icuHit(#"\b(?:by|par|von)\s+|(?:的)?是"#, prefix)
            guard incomeMoneySpans(in: prefix).isEmpty || namesAnAgent else { return false }
            let remaining = ns.substring(from: NSMaxRange(match.range))
            let beforeMoney = incomeMoneySpans(in: remaining).first.map {
                (remaining as NSString).substring(to: $0.range.location)
            } ?? remaining
            // 新的付款谓词另起实际付款事实；否则 and/et/und 仍可能连接施事名单。
            return !AssistantRouterRules.icuHit(predicate, beforeMoney)
        }
        let tail = ns.substring(from: match.range.location)
        let following = match.range.length == 0 ? tail : String(tail.dropFirst(boundary.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        let newPersonalSubject = #"^(?:i\b|ich\b|habe\s+ich\b|j['’]|je\b|yo\b|eu\b|pagu[ée]\b|paguei\b|gast[ée]\b|gastei\b|compr[ée]\b|comprei\b)"#
        if hasIncomeMoneyNoun(in: prefix),
           incomingDirectionWords.contains(where: { occursAsWord($0, in: prefix) }),
           AssistantRouterRules.icuHit(newPersonalSubject, following) { return false }
        // 只在本标点小句内向后找谓词；不能借后一句付款把无关主语拼进来。
        let afterBoundary = ns.substring(from: NSMaxRange(match.range))
        let punctuation = #"[.;!?。；！？\n\r]"#
        let money = incomeMoneySpans(in: afterBoundary).map(\.range)
        let stops = (try? NSRegularExpression(pattern: punctuation))?.matches(in: afterBoundary, range: NSRange(afterBoundary.startIndex..., in: afterBoundary)) ?? []
        let end = stops.first { stop in !money.contains { NSIntersectionRange($0, stop.range).length > 0 } }?.range.location ?? (afterBoundary as NSString).length
        return AssistantRouterRules.icuHit(predicate, (afterBoundary as NSString).substring(to: end))
    }

    /// 收款话语与金额被标点拆开时不把剩下的金额反向当成支出；明确本人付款单元照旧。
    static func moneyAgencyNeedsClarification(_ text: String) -> Bool {
        let normalized = spacedNormalize(text)
        let units = incomeMoneyUnits(normalized)
        let labels = [
            #"\b(?:i\s+(?:was|got)\s+paid|paid\s+me|transferred\s+to\s+me|money\s+(?:arrived|came\s+in)|hit\s+my\s+account)\b"#,
            #"(?:工资|薪资|奖金|稿费|收款).{0,12}(?:到账|收到|转来|打来)|(?:到账|收到).{0,12}(?:工资|薪资|奖金|稿费)"#,
            #"\b(?:on\s+m'a\s+pay[ée]|j'ai\s+re[çc]u|ich\s+(?:habe|hab).{0,30}(?:bekommen|erhalten)|me\s+pagaron|recebi)\b"#,
        ]
        let hasDetachedLabel = incomeClauseUnits(normalized).contains { clause in
            incomeMoneySpans(in: clause).isEmpty && hasIncomeMoneyNoun(in: clause)
        }
        return units.contains { unit in
            if outgoingExpenseFrame(unit) { return false }
            if mentionsIncomeShapeBillWord(unit), !mentionsIncomePayeeIsMe(unit), !incomeByDirection(unit) { return false }
            if hasDetachedLabel, incomingDirectionWords.contains(where: { occursAsWord($0, in: unit) }) { return true }
            return labels.contains { AssistantRouterRules.icuHit($0, text) }
        }
    }

    /// 收入名词作付款来源、工资税费或支付的小费时，不能反向拒为收入。
    static func incomeNounIsBackground(_ text: String) -> Bool {
        let patterns = [
            #"\b(?:from|with|using|out\s+of)\s+(?:my\s+|the\s+)?(?:salary|wages|paycheck|paycheque)\b|\b(?:salary|wage|income)\s+tax\b"#,
            #"(?:用|从)(?:我的)?(?:工资|薪水|奖金)|(?:工资|薪资|所得)税"#,
            #"\b(?:avec|sur|de)\s+(?:mon|le)\s+salaire\b|\bimp[ôo]t\b.{0,20}\bsalaire\b"#,
            #"\b(?:vom|aus\s+meinem|mit\s+meinem)\s+(?:gehalt|lohn)\b|\b(?:lohnsteuer|einkommensteuer)\b"#,
            #"\b(?:con|de)\s+mi\s+(?:salario|sueldo|n[óo]mina)\b|\bimpuesto\b.{0,20}\b(?:salario|sueldo)\b"#,
            #"\b(?:com|do)\s+(?:meu\s+)?(?:sal[áa]rio|ordenado)\b|\bimposto\b.{0,20}\bsal[áa]rio\b"#,
        ]
        let fees = #"\b(?:fees?|tax(?:es)?|frais|taxe|imp[ôo]t|steuer|geb[üu]hr|lohnsteuer|impuesto|comisi[oó]n|imposto|comiss[aã]o)\b"#
        // ⭐ v31：欠款的利息是付出去的钱（「overdraft interest charged, £8.20」「credit card interest £15.40」「信用卡利息 45」「Zinsen für den Dispo 9 €」
        //   修前是一个问句）—— 与上面的税费同一个口径：收入名词在这里是费用的一部分，⛔ 不当钱进来的证据。
        let debtInterest = #"\b(?:credit\s+card|card|overdraft|loan|mortgage|car\s+finance|finance|debt|arrears|late\s+payment|store\s+card|payday\s+loan)\s+interest\b|\binterest\s+(?:charged|charge|charges|on\s+(?:my|the)\s+(?:loan|mortgage|overdraft|credit\s+card|card|debt))\b|\b(?:charged|paid)\s+(?:\S+\s+)?interest\b|\b(?:dispo|kredit|darlehen|hypotheken?|[üu]berziehungs?|raten)\p{L}*zinsen\b|\bzinsen\s+f(?:ü|ue)r\s+(?:den|das|die|meinen|meine)\s+(?:dispo|kredit|darlehen|hypothek|überziehung|ueberziehung)|\bintereses\s+(?:del|de\s+la|de\s+mi)\s+(?:pr[ée]stamo|hipoteca|tarjeta|cr[ée]dito|descubierto)|\bjuros\s+(?:do|da|de)\s+(?:cr[ée]dito|empr[ée]stimo|cart[ãa]o|descoberto)|\bint[ée]r[êe]ts\s+(?:du|de\s+l['’]|de\s+mon|de\s+ma)\s+(?:pr[êe]t|cr[ée]dit|d[ée]couvert|emprunt)|\bagios\b|信用卡利息|贷款利息|房贷利息|车贷利息|透支利息|罚息|滞纳金|利息支出|还(?:了)?[^，。,.]{0,6}利息"#
        return AssistantRouterRules.icuHit(fees, text) || AssistantRouterRules.icuHit(debtInterest, text) || patterns.contains { AssistantRouterRules.icuHit($0, text) }
    }

    static func outgoingExpenseFrame(_ text: String) -> Bool {
        let patterns = [
            #"\bi\s+(?:have\s+)?(?:paid|spent|bought|left|gave|settled|filled|grabbed)\b|^\s*(?:paid|spent|bought|left|gave|settled|filled|grabbed)\b|\b(?:paid|left|gave)\s+(?:a\s+|the\s+)?tips?\b|\bi\s+got\s+hit\s+with\b"#,
            #"我(?:自己|本人)?(?:刚刚|刚|已经|亲自|实际|确实|真的|又|也|先|再|才|就)*(?:付了|花了|买了|交了|给了小费)|支付.{0,8}小费"#,
            #"\bj'ai\s+(?:pay[ée]|achet[ée]|d[ée]pens[ée]|laiss[ée]|r[ée]gl[ée])\b"#,
            #"\b(?:ich\s+habe|habe\s+ich)\b.{0,60}\b(?:bezahlt|gekauft|ausgegeben|gegeben)\b|\btrinkgeld\s+gegeben\b"#,
            #"\b(?:pagu[ée]|gast[ée]|compr[ée]|dej[ée]\s+(?:una?\s+)?propina)\b"#,
            #"\b(?:paguei|gastei|comprei|deixei\s+(?:uma?\s+)?gorjeta)\b"#,
            #"\b(?:propina|gorjeta)\s+para\s+(?:el|la|o|a)\b"#,
        ]
        return patterns.contains { AssistantRouterRules.icuHit($0, text) }
    }

    /// 旧的紧邻形状也只看同一份带钱单元；件数、工时或另一小句的支出不能借给它。
    static func legacyIncomeAmountShape(_ unit: String) -> Bool {
        incomeAmountFollowsPatterns.contains { AssistantRouterRules.icuHit($0, unit) }
    }

    /// 繁体折叠之后的那一遍（碑在 `refusal(for:)` 末尾）：收入子串表、带数的收入形状、B097 ① 的形状。
    static func foldedTextIsIncome(_ folded: String, payAnchorExempt: Bool) -> Bool {
        let units = incomeMoneyUnits(spacedNormalize(folded))
        if let income = refusalMarkers.first(where: { $0.refusal == .income }),
           income.markers.contains(where: { marker in
               units.contains { AssistantRouterRules.normalize($0).contains(AssistantRouterRules.normalize(marker)) }
                && !(payAnchorExempt && payNounMarkers.contains(marker))
           }) { return true }
        if units.contains(where: legacyIncomeAmountShape) { return true }
        return incomeByDirection(folded) || mentionsIncomeShape(folded)
    }

    /// ⭐⭐ **B097 ①：收入句的第二批形状**（2026-10-19 assistant-1）。
    ///
    /// 病例（04e0da2c 零模型实跑；⚠️ 第 4 轮修补把这里原来引的 held-out 句与它的近似改写换成了独立反例面 / 盲写 dev r4 的句子 ——
    /// `docs/validation/release-followup-2026-10-11/round2-2026-10-18/assistant-1/counter-surface/counter.jsonl` 与 `blind-dev-r4/`）：
    /// 上面 ③a 那一条要求「付钱的角色 + 动词 + 数」**紧挨着**，而真话里数常常隔着一个宾语、或者整句倒装 ——
    /// 「My employer paid my September salary, £2,140」「The tenant in my Swansea flat paid October's rent, £725」「The agency paid me £640」
    /// 「£30 was sent to me by Niamh」「Der Verlag hat mir 380 € Honorar gezahlt」「L'agence m'a payé 540 €」「La empresa me pagó 1.650 €」
    /// 「O cliente de Aveiro transferiu-me 750 €」「房客小葵把这个月房租 2600 打给我了」全部落成一张**同额的支出草稿**（方向反，红线 §2-7 最贵的那一种）。
    /// 四语半边今天之前一条都没有（碑在 `incomeAmountFollowsPatterns`）。
    /// ⇒ 按**形状**收（⛔ 不按句子收），四族（中英在这里，四语在 `AssistantLexiconL10n.sIncomeShapePatterns`）：
    ///  ① **角色是主语**：闭集角色 + 至多几个副词 / 助动词 + 付钱动词，之后同一小句里隔着宾语跟一个数
    ///     （⛔ 中间不许出现 I / we / then / but —— 「the company paid for the hotel and I paid 30」后半句是我自己的一笔）；
    ///  ② **被动**：paid / settled … **by** 角色（「the deposit was paid by my tenant, £400」）；
    ///  ③ **从角色那儿收到**：received / got … **from** 角色、「£300 in from my employer」「收到租客 2600」；
    ///  ④ **角色的款到了**：「my tenant's payment came in, £850」「租客的房租到了 2600」。
    /// 三道反向护栏（每一条都对着一句支出写的，单测 `IncomeShapeTests` 钉着）：
    ///  · 角色是**宾语**时不算：「paid the client 120 for the materials」「took a client to lunch, paid 45」「给客户买了礼物 200」
    ///    「跟客户吃饭付了 300」—— 判据就是「角色后面紧跟着付钱动词」（主语位），⛔ 不是「句子里出现了 client」；
    ///  · 整句有还款 / 退款的说法（英文整词 back、de zurück、es / pt devol-、fr rembours-）⇒ ⛔ 不按收入拒（那是还款 / 退款，各有各的落点）；
    ///  · 「bank」只在主语位算（「the bank paid 3.20 interest」）：被动 / 收到两族⛔ 不收 bank（「paid by bank transfer」「got 50 from the bank」
    ///    是付款方式 / 取现，不是钱进来）；「customer service」不是一个付钱的角色。
    /// ⚠️ 失败方向：判多 = 一句支出被拒成收入（零写入、话术点名「不支持记录收入」，用户去表单记）；判漏 = 04e0da2c 的落点（一张同额支出草稿）。
    ///    句里必须有一个数（阿拉伯数码或中文数词）才算 —— 与 ③ 那一族同一口径。
    /// ⚠️ 只在宿主 Core Advanced 档的路由上量过这些句子落 log；路由落别处（域外 / chips）的句子本来就不起支出卡。
    static let incomeShapePatterns: [String] = {
        let role = #"(?:parents|folks|family|mum|mom|mother|dad|father|nan|gran|granny|grandma|grandad|grandpa|uncle|aunt|auntie|boss|company|firm|employer|clients?|customers?|tenants?|lodgers?|landlord|hmrc|dwp|nhs|bank)"#
        // ⭐ 第 5 轮修补（审查 blocker：尺③按子片段过一遍）：① 那一条（角色是主语 + paid / transferred …）里 client(s) 这一支只有 held-out 句命中、
        //   合法 dev 一句都不命中（`docs/validation/release-followup-2026-10-11/round2-2026-10-18/assistant-1/review-fix-r5/contam/` 的子片段报告）⇒ ① 不收 client(s)；
        //   ①' / ④ 两条照旧用 `role`（那两支在 held-out 上零命中，没有取自 held-out 的嫌疑）。
        let paidRole = #"(?:parents|folks|family|mum|mom|mother|dad|father|nan|gran|granny|grandma|grandad|grandpa|uncle|aunt|auntie|boss|company|firm|employer|customers?|tenants?|lodgers?|landlord|hmrc|dwp|nhs|bank)"#
        // 被动 / 收到两族：⛔ 不收 bank（付款方式 / 取现），⛔ 不收「customer service」那种名词短语。
        let payer = #"(?:parents|folks|family|mum|mom|mother|dad|father|nan|gran|granny|grandma|grandad|grandpa|uncle|aunt|auntie|boss|company|firm|employer|clients?|customers?|tenants?|lodgers?|landlord|hmrc|dwp)(?!'s)(?!\s+(?:service|services|care|support|desk|centre|center|portal))\b"#
        let det = #"(?:(?:my|the|our|his|her|their|a)\s+)?"#
        let notBack = #"^(?!.*\bback\b)"#
        // ⭐ 第 6 轮修补（审查第五轮 blocker ⑵）：paid 后面是**惯用语的宾语**（paid a visit / a compliment / attention / tribute …）⇒ 不是付钱，
        //   ①⑤⑦⑩ 与「收款人是我」都⛔ 认（「We were paid a visit by the landlord about the £50 late fee」第 5 轮被拒成收入）。
        let paidIdiom = paidIdiomGuard
        let cjkRole = #"(?:公司|单位|老板|甲方|客户|爸妈|父母|我妈|我爸|妈妈|爸爸|老妈|老爸|家里|银行|租客|房客|雇主)"#
        let cjkNum = #"[\d一二两三四五六七八九十百千万零〇]"#
        let cjkUnits = #"(?:[wWkK]|块钱|块|元|钱|镑|磅|欧|刀|美元|美金|英镑|人民币|港币|日元)"#
        return [
            // ① 英文：角色是主语 + 付钱动词，隔着宾语跟一个数（同一小句，⛔ 中间出现 I / we / then / but）。
            notBack + #".*?(?<![a-z'])"# + det + paidRole + #"(?:'s)?\s+(?:(?:has|have|had|just|finally|also|already|eventually|kindly|now)\s+)*(?:paid|transferred|wired|venmoed|settled)\b"# + paidIdiom + #"(?:(?!\b(?:i|i'm|i've|i'd|we|we've|then|but)\b)[^\d£$€¥.;!?]){0,60}?(?:[£$€¥]\s*)?\d"#,
            // ①'（第 4 轮修补，审查 major ①）：sent 只在「sent me + 钱 / 钱的名词」时算 ——「Landlord sent the water bill, £42」「HMRC sent the tax bill,
            //   £640」「The client sent their invoice for the materials, £150」寄来的是一张账单（第三轮把 sent 与 paid 并列，16 句账单被拒成收入）。
            notBack + #".*?(?<![a-z'])"# + det + role + #"(?:'s)?\s+(?:(?:has|have|had|just|finally|also|already|eventually|kindly|now)\s+)*sent\s+me\s+(?:over\s+)?(?:(?:a|an|the|my|some|another)\s+)?(?:[£$€¥]\s*\d|\d|(?:money|cash|payment|transfer|bonus|tip|gift|cheque|check|salary|wages|pay|rent|deposit|commission|allowance)\b)"#,
            // ② 英文被动：paid / settled … by 角色。
            notBack + #".*\b(?:paid|settled|transferred|wired|sent|covered)\s+(?:over\s+|in full\s+)?by\s+"# + det + payer,
            // ③ 英文：received / got … from 角色；「in from 角色」「came in from 角色」「payment from 角色」。
            notBack + #".*\b(?:received|recieved|got|get|getting|had)\b[^.;!?]{0,40}?\bfrom\s+"# + det + payer,
            notBack + #".*\b(?:in|came in|come in|coming in|arrived|landed)\s+from\s+"# + det + payer,
            notBack + #".*\bpayment\s+(?:of\s+[^.;!?]{0,15}?\s+)?from\s+"# + det + payer,
            // ④ 英文：角色的款到了。
            notBack + #".*?(?<![a-z'])"# + det + role + #"(?:'s)?\s+(?:payment|transfer|deposit|cheque|check|money|invoice payment)\b[^.;!?]{0,40}?\b(?:came in|arrived|cleared|landed|went in|went through|hit my account|is in|has come in)\b"#,
            // ⑤（审查修补）英文被动、数夹在 paid 与 by 之间：「I was paid 300 by my client」。
            notBack + #".*\b(?:paid|settled|transferred|wired|sent)"# + paidIdiom + #"\s+(?:£|\$|€|¥)?\s*\d[\d,.]*\s*(?:k|quid|pounds?|euros?|dollars?|bucks)?\s+(?:over\s+)?by\s+"# + det + payer,
            // ⑥（审查修补）数（作主语）+ was / were sent | paid | transferred + to me（⛔ 不限施事）：「£30 was sent to me by Niamh」。
            //   ⚠️ 数要**紧挨着** was / were（「the £30 invoice was sent to me」是寄来一张账单 ⛔ 不算；given ⛔ 不收：「a £30 voucher was given to me」）。
            notBack + #".*(?:[£$€¥]\s*)?\d[\d,.]*\s*(?:k|quid|pounds?|euros?|dollars?|bucks)?\s+(?:was|were|got|has been|have been|had been)\s+(?:sent|paid|transferred|wired)\s+(?:over\s+|across\s+)?to\s+me\b"#,
            // ⑦（审查修补）无施事被动：「I was paid £120 for tutoring」「I've just been paid for the gig: £150」（paid back 由整词 back 挡掉）。
            //   ⚠️ 只收 was / were / been / being（⛔ get：「I get paid on the 25th so start my month then」是发薪日，不是钱到了）；
            //   paid 后面紧跟 on / every / each / monthly / weekly 的是在说发薪的节奏；那个数是日号（25th）的⛔ 不算。
            //   ⭐ 第 6 轮修补：惯用语（paid a visit / a compliment …）⛔ 收；那个数是钟点（9am）的⛔ 算；窗口只在**自己的小句**里（碑在 `incomeClauseUnits`）。
            notBack + #".*\b(?:i|we)(?:'ve|'d|'m| have| had| am| are)?\s+(?:just\s+|finally\s+|already\s+|now\s+)?(?:was|were|been|being)\s+paid\b(?!\s+(?:on|every|each|monthly|weekly|fortnightly|twice|once|in arrears))"# + paidIdiom + #"[^.;!?]{0,40}?(?:[£$€¥]\s*)?\d(?![\d,.]*(?:st|nd|rd|th)\b)(?![\d,.]*\s*(?:am|pm|o'clock)\b)"#,
            // ① 中文：角色是主语（⛔ 前面紧挨 给 / 替 / 帮 / 向 / 跟 / 和 / 与 / 同 / 对 / 请）+ 付钱动词，隔着宾语（同一小句）跟一个数；数后面⛔ 给 + 非我。
            #"(?<![给替帮向跟和与同对请])"# + cjkRole + #"(?:那边|这边|今天|昨天|刚刚|刚|又|也|先|再|已经|终于|总算|还是|都|总共|一共)*(?:把[^，。！？；,.!?\d]{0,10})?(?:付了|付清了?|付过|结了|结清了?|打过来了?|打来了?|打款|打了款|打了|转过来了?|转来了?|转了|转账|汇过来了?|汇了|汇款|付款|交了|交过|缴了)[^，。！？；,.!?\d给]{0,12}?"# + cjkNum + #"[\d一二两三四五六七八九十百千万零〇.,]*(?![\d一二两三四五六七八九十百千万零〇])(?!\s*"# + cjkUnits + #"?\s*给(?!我))"#,
            // ③ 中文：收到 / 收了 + 角色（+ 的）…… + 数。
            #"(?:收到了?|收了)(?:公司|单位|老板|甲方|客户|爸妈|父母|我妈|我爸|妈妈|爸爸|老妈|老爸|家里|租客|房客|雇主)(?:那边)?的?[^，。！？；,.!?]{0,12}?"# + cjkNum,
            // ④ 中文：角色的款到了。
            #"(?:公司|单位|老板|甲方|客户|爸妈|父母|家里|租客|房客|雇主)(?:那边)?的(?:尾款|款|钱|货款|定金|订金|工资|转账|打款|回款|报酬|稿费|房租|租金)(?:已经|终于|总算)?(?:到了|来了|进来了|打过来了|转过来了|到账了?)"#,
            // ⑤（审查修补）中文「把」字句：角色（+ 名字）+ 把 + 宾语 + 数 + 付钱 / 转账动词（+ 给我）——「房客小葵把这个月房租 2600 打给我了」
            //   「甲方终于把尾款 3 万结了」「客户今天把 4500 的尾款付了」。⚠️ 主语前⛔ 给 / 替 / 帮 / 跟（「我替租客把房租 2600 交了」不算）。
            #"(?<![给替帮向跟和与同对请])"# + cjkRole + #"[\u4e00-\u9fa5A-Za-z]{0,3}?(?:那边|这边|今天|昨天|刚刚|刚|又|也|先|再|已经|终于|总算|还是|都)*(?:把|将)[^，。！？；,.!?]{0,12}?"# + cjkNum + #"[\d一二两三四五六七八九十百千万零〇.,]*(?![\d一二两三四五六七八九十百千万零〇])[^，。！？；,.!?]{0,8}?(?:付了|付清了?|结了|结清了?|打过来|打来了?|转过来|转来了?|汇过来|打给我|转给我|付给我|汇给我|交了|打到我|转到我)"#,
            // ⑥（审查修补）角色（那边）+ 数 +（已经）+ 朝我这边的转账动词：「客户那边 4500 已经打过来了」。
            #"(?<![给替帮向跟和与同对请])"# + cjkRole + #"(?:那边|那儿|那里)?\s*"# + cjkNum + #"[\d一二两三四五六七八九十百千万零〇.,]*(?![\d一二两三四五六七八九十百千万零〇])\s*"# + cjkUnits + #"?\s*(?:已经|都|刚|刚刚|终于|总算)?(?:打过来|转过来|汇过来|打进来|转进来|汇进来|到账|进账)"#,
            // ⑦（审查修补）角色 + 发 / 打 / 转 / 给 + 的 + 数 + … + 到了：「老板发的 500 奖金到了」。
            #"(?<![给替帮向跟和与同对请])"# + cjkRole + #"(?:发|打|转|汇|给)的[^，。！？；,.!?]{0,4}?"# + cjkNum + #"[^，。！？；,.!?]{0,8}?(?:到了|到账了?|进账了|来了|打过来了|转过来了)"#,
            // ⑧（审查修补）朝我这边的转账动词 + 数（⛔ 「我打过去」是往外）/ 被动转账 + 数：「账户里被转进来 300 镑」「刚被打款 860」「对方打过来 1200」。
            #"(?:打|转|汇)(?:了)?(?:过来|进来)(?:了)?\s*"# + cjkNum,
            #"被(?:打款|转账|转了|打了|汇了|发了)(?:了)?\s*"# + cjkNum,
            // ⑨（审查修补）塞 / 转 / 打 / 汇 / 发 + 给我 + 数：「外婆塞给我 500 块零花钱」（⛔ 卖给我 / 还给我 / 寄给我 —— 不在动词表里）。
            #"(?:塞|转|打|汇|发)(?:了)?给我\s*(?:了)?\s*"# + cjkNum,
            // ⑩（第三轮审查修补，审查点名的形状外一句）英文 gave / sent / paid + me + a + 数 + **钱的名词**：「My boss gave me a £200 bonus」
            //   （② 型「gave me £200」要数紧跟 me，这一句中间隔着冠词）。⚠️ 名词闭表（bonus / tip / gift / cheque / payment …）：
            //   「the waiter gave me a £30 receipt」「they sent me a £30 invoice」⛔ 不算（收据 / 账单不在表里）。
            notBack + #".*\b(?:gave|given|sent|paid|transferred|wired)"# + paidIdiom + #"\s+me\s+(?:a|an)\s+(?:[£$€¥]\s*)?\d[\d,.]*\s*(?:k\s+)?(?:bonus|tip|gift|cheque|check|payment(?!\s+(?:request|demand|reminder|plan|fee)s?\b)|transfer(?!\s+fees?\b)|advance|commission|pay rise)\b"#,
            // ⑪（第三轮审查修补）英文「rent from my tenant came in」「my tenant's rent of £850 arrived」—— 房租只在租客 / 房客是付钱的一方时算。
            notBack + #".*\brent\s+from\s+(?:(?:my|the|our)\s+)?(?:tenants?|lodgers?)\b[^.;!?]{0,30}?\b(?:came in|arrived|cleared|landed|went in|went through|hit my account|is in|has come in)\b"#,
            notBack + #".*\b(?:tenants?|lodgers?)(?:'s|s')?\s+rent\b[^.;!?]{0,40}?\b(?:came in|arrived|cleared|landed|went in|went through|hit my account|is in|has come in)\b"#,
            // ⑫（第三轮审查修补）中文：角色 + 给了 / 发了 + 数 + 钱的名词：「老板给了 500 奖金」（③a 那一条要名词紧跟在「发了」后面）。
            //   ⚠️ 主语前⛔ 给 / 替 / 帮 / 跟（「给老板发了 500 红包」是我发出去）；名词闭表（奖金 / 工资 / 红包 / 补贴 …）。
            #"(?<![给替帮向跟和与同对请])"# + cjkRole + #"(?:今天|昨天|刚刚|刚|又|也|先|再|已经|终于|总算)*(?:给了|发了|给|发)(?:我)?\s*"# + cjkNum + #"[\d一二两三四五六七八九十百千万零〇.,]*(?![\d一二两三四五六七八九十百千万零〇])\s*"# + cjkUnits + #"?\s*(?:的)?(?:"# + incomeMoneyNounsCJK.joined(separator: "|") + ")",
        ]
    }()

    static let incomeShapeRegexes: [NSRegularExpression] = (incomeShapePatterns + AssistantLexiconL10n.sIncomeShapePatterns.map(\.pattern))
        .compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }

    /// ⭐ 第 6 轮修补（审查第五轮 blocker ⑵）：paid 后面紧跟着**惯用语的宾语**（paid a visit / a compliment / close attention / tribute / homage /
    ///    his respects / heed / lip service，可带 me / us 这类与格）⇒ 这个 paid 不是付钱。英文 ①⑤⑦⑩ 与 `incomeShapePayeeIsMePatterns` 都接在 paid 后面用。
    ///    病例（审查第五轮零模型，第 5 轮 `1f1f4dfd` 拒成收入、`f0ca9fe3` / `04e0da2c` 是同额支出草稿）：「We were paid a visit by the landlord about the £50
    ///    late fee」「We were paid a visit by the TV licensing man, £169 fine」「I was paid a compliment by the waiter, left a £5 tip on the £40 bill」。
    /// ⭐ 第 7 轮修补（审查第六轮 blocker ① ⑶：「I was paid 2 visits by the bailiffs」「I was paid 3 compliments by the chef」「We were paid several visits」——
    ///    惯用语前面带**数词**就认不出）：宾语前面可以有一个数（`2` / 被换成 `#` 的非钱数码）与至多三个词（two / several / a surprise / unannounced …，
    ///    ⛔ 不列形容词 —— 任意三个字母词都行，只要不是介词 / 连词：「paid well **for** my visits」的 for 断开，那是在说为几次上门付了钱）。
    static let paidIdiomGuard = #"(?!\s+(?:(?:me|us|him|her|them|you)\s+)?(?:(?:\d+|#+)\s+)?(?:(?!(?:for|by|from|to|in|into|on|at|with|via|per|as|after|before|over|under|than|and|but|so|then|or)\b)[a-z']+\s+){0,3}?(?:visits?|compliments?|calls?|attention|tribute|homage|respects?|heed|lip service)\b)"#

    /// 带着「整句不许出现 back」那道闸的形状（英文那几条的开头都是 `^(?!.*\bback\b)`）—— 按单元跑之后这道闸照旧看**整句**（碑在 `mentionsIncomeShape`）。
    static let incomeShapeNeedsNoBack: [Bool] = (incomeShapePatterns + AssistantLexiconL10n.sIncomeShapePatterns.map(\.pattern))
        .filter { (try? NSRegularExpression(pattern: $0, options: [.caseInsensitive])) != nil }
        .map { $0.hasPrefix(#"^(?!.*\bback\b)"#) }

    /// ⭐⭐ 第 6 轮修补（审查第五轮 blocker ①：第 5 轮的「收款人是我」按**整句**判、收入形状的窗口跨小句，「I was paid yesterday, so I settled the £300 credit
    ///    card bill」「Me han pagado hoy y he pagado la factura de la luz, 60 €」「Mon patron m'a payé, du coup j'ai payé l'amende de 35 €」「Pagaram-me hoje e
    ///    paguei logo a fatura da luz, 60 €」「Mein Chef hat mir das Gehalt überwiesen, dann hab ich die Rechnung über 45 € bezahlt」—— 前一个小句说的是工资到了，
    ///    金额在后一个小句里、是我付出去的账单 —— 第 5 轮全被拒成收入，`f0ca9fe3` 与 `04e0da2c` 都是一张同额支出草稿；第 2 轮起「I was paid today, so I bought
    ///    a new jacket for £80」「I was paid this morning and spent £45 at Tesco」这一族同病）：
    ///    收入形状与「收款人是我」都只在**同一个说法**里算 —— 句子先切成**单元**，形状只在**自己带数的单元**里认，金额在另一个小句里的⛔ 算。
    /// 切法（全是结构标记，⛔ 不列「付钱 / 花钱动词」—— 动词表一换说法就漏，r3–r6 的教训）：
    ///  ① 标点：句号 / 分号 / 叹号 / 问号 / 逗号 / 顿号 / 冒号 / 破折号 / 括号 / 星号 / 省略号 / 「 - 」（数里的千分位、小数点在调用方先并掉了）；
    ///  ② 连词（封闭类，六语）：and / so / then / but / since / because … · et / puis / donc / alors / mais / ensuite / du coup / parce que · und / dann / danach / aber /
    ///     weil / deshalb … · y / e / luego / después / pero / entonces / así que / porque … · e / depois / mas / então / porque / pois … · 然后 / 所以 / 但是 / 于是 / 结果 / 接着 / 顺手 …；
    ///     ⛔ 不收撞别的语言实词的（法语 car = 英文 car、法语 plus、德语 also = 英文 also）；
    ///  ③ 句中又起一个第一人称主语（英文 I / we、法语 je / j'）：「Since I was paid today I cleared the £120 gas bill」没有标点也切得开
    ///     （⛔ 不切德语 ich —— 「wurde ich mit 220 € bezahlt」是倒装，主语就在这个小句里）；中文「了」后面紧跟「我 / 我们」
    ///     也另起（「我妈把生活费转给我了我交了 1200 的房租」—— 中文 ① 的「把 + 宾语」窗口原来跨过了后一个小句；
    ///     「我」后面是数或「的」⛔ 切：「客户付了我 3000 的尾款」「付了我的尾款」里的「我」是宾语）。
    ///  然后**只有一个数**的片（「, £2,140」「: £150」「, 1850 €」「 : 1 920 €」，可带 about / net / cash 这类修饰）并回前一个单元（在句首就并给后一个）——
    ///  那是同位语，金额就是前一个小句的（「My employer paid my September salary, £2,140」「I've just been paid for the gig: £150」「Me han ingresado la nómina, 1850 €」）。
    /// ⚠️ 失败方向（只会更少地拒成收入）：判多切 = 一句收入回到 `04e0da2c` 的落点（一张同额支出草稿，看得见、可取消），⛔ 不会把支出拒成收入。
    ///    在案的代价：名词并列（「My boss paid me the bonus and the overtime, £300」）、关系从句里的 I（「The tenant paid the deposit I asked for, £400」）切多了。
    static let incomeUnitBoundaryPattern =
        #"[.;!?。；！？\n\r,，、:：—–()（）\[\]【】{}*…]|\s-\s"#
        + #"|(?<![\p{L}\p{N}'-])(?:and|so|then|but|since|because|cos|coz|though|although|while|whilst|whereas|et|puis|donc|alors|mais|ensuite|du coup|parce que|und|dann|danach|aber|weil|deshalb|deswegen|darum|sodass|y|e|luego|después|despues|pero|entonces|así que|asi que|porque|pues|mientras|aunque|depois|mas|então|entao|pois|enquanto|embora|por isso)(?![\p{L}\p{N}'-])"#
        + #"|(?<![\p{L}])parce qu'|然后|所以|但是|可是|于是|结果|接着|之后|后来|因为|不过|顺手|顺便"#
        + #"|(?<=\s)(?=(?:i|i'm|i've|i'd|i'll|we|we've|we're|we'd|we'll|je)(?![\p{L}\p{N}'-])|j')"#
        // 中文没有标点时的第一人称另起：「了」后面紧跟「我 / 我们」（⛔ 后面是数 / 的 —— 「给了我 500」「付了我的尾款」是宾语）。
        //   ⚠️ 「汉字之后隔着空白的我」那一支子片段量具量出只有 held-out 句命中（合法 dev 0 句）⇒ ⛔ 不收（NF-55：中文用空格断句的同族照旧）。
        + #"|(?<=了)(?=我(?:们)?(?!的|\s*[0-9一二两三四五六七八九十百千万零〇]))"#

    /// 「只有一个数」的片（同位语，碑在 `incomeUnitBoundaryPattern`）：前后只许几个修饰（about / around / net / cash / 大约 / 一共 …）与币种。
    static let incomeUnitAmountOnlyPattern =
        #"^(?:(?:about|around|roughly|approx|approximately|nearly|almost|just|only|exactly|over|under|a|an|some|another|total|in total|net|gross|environ|presque|seulement|juste|etwa|ungefähr|ungefaehr|knapp|fast|nur|genau|rund|unos|unas|casi|solo|sólo|exactamente|uns|umas|quase|só|apenas|exatamente|大约|大概|差不多|一共|总共|共|只有|整整)\s*)*"#
        + #"(?:[£$€¥￥]\s*)?[0-9一二两三四五六七八九十百千万零〇][0-9一二两三四五六七八九十百千万零〇.,]*(?:\s[0-9]{3})*"#
        + #"\s*(?:k|w|万|千|百|元|块钱|块|镑|磅|欧元|欧|刀|美元|美金|英镑|人民币|港币|日元|£|\$|€|¥|￥|eur|euros?|gbp|usd|pounds?|quid|dollars?|bucks|pence|p|cents?)?"#
        + #"(?:\s*(?:net|gross|total|in total|cash|in cash|exactly|only|flat|after tax|before tax|brut|netto|brutto|neto|bruto|líquido|liquido|整|左右))*$"#

    static let incomeUnitBoundaryRegex = try? NSRegularExpression(pattern: incomeUnitBoundaryPattern, options: [.caseInsensitive])
    static let incomeUnitAmountOnlyRegex = try? NSRegularExpression(pattern: incomeUnitAmountOnlyPattern, options: [.caseInsensitive])

    /// 句子切成单元（碑在 `incomeUnitBoundaryPattern`）。输入是 `spacedNormalize` 之后、千分位已并掉的串。
    static func incomeClauseUnits(_ text: String) -> [String] {
        let ns = text as NSString
        return incomeClauseUnitRanges(text).map { ns.substring(with: $0) }
    }

    /// 同 `incomeClauseUnits`，给每个单元在 `text` 里的区间（第 7 轮修补：钱的区间要按单元归属，碑在 `incomeMoneyUnits`）。
    static func incomeClauseUnitRanges(_ text: String, preservingPaymentSubjects: Bool = false) -> [NSRange] {
        let ns = text as NSString
        guard let boundary = incomeUnitBoundaryRegex, let amountOnly = incomeUnitAmountOnlyRegex else {
            return [NSRange(location: 0, length: ns.length)]
        }
        var pieces: [NSRange] = []
        let dates = absoluteDateRanges(in: text)
        // 所有金额归属读者都保留生产金额跨度内部的小数点/千分位，不能把局部借贷主体切掉。
        let paymentAmounts = incomeMoneySpans(in: text).map(\.range)
        var cursor = 0
        func push(_ end: Int) {
            let range = NSRange(location: cursor, length: max(0, end - cursor))
            if !ns.substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { pieces.append(range) }
        }
        for m in boundary.matches(in: text, range: NSRange(location: 0, length: ns.length)) where m.range.location >= cursor {
            if dates.contains(where: { NSIntersectionRange($0, m.range).length > 0 }) { continue }
            if paymentAmounts.contains(where: { NSIntersectionRange($0, m.range).length > 0 }) { continue }
            if preservingPaymentSubjects, boundaryIsInsidePaymentSubject(m, text: text, cursor: cursor) { continue }
            push(m.range.location)
            cursor = m.range.location + m.range.length
        }
        push(ns.length)
        func isAmountOnly(_ r: NSRange) -> Bool {
            let s = ns.substring(with: r).trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"'“”‘’«»")))
            return amountOnly.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length)) != nil
        }
        var units: [NSRange] = []
        var pendingLead: NSRange?   // 句首只有一个数的片：并给后一个单元
        for piece in pieces {
            if isAmountOnly(piece) {
                if let last = units.last {
                    units[units.count - 1] = NSRange(location: last.location, length: piece.location + piece.length - last.location)
                } else if pendingLead == nil {
                    pendingLead = piece
                }
                continue
            }
            if let lead = pendingLead {
                units.append(NSRange(location: lead.location, length: piece.location + piece.length - lead.location))
                pendingLead = nil
            } else {
                units.append(piece)
            }
        }
        if let lead = pendingLead { units.append(lead) }
        return units
    }

    /// 单元**单独拿出来**有没有一个是钱的数（判据 = `incomeMoneySpans`：生产的金额候选，⛔ 序数日号）。
    /// ⚠️ 收入形状那一路不是逐单元调它 —— 钱是哪几个数要看**整句**（碑在 `incomeMoneyUnits`）；它留给只看一个单元的读者。
    static func incomeUnitHasNumber(_ unit: String) -> Bool {
        !incomeMoneySpans(in: unit).isEmpty
    }

    /// ⭐⭐ 第 7 轮修补（审查第六轮 blocker ①：第 6 轮的单元过滤与「收款人是我」认的是**裸数字**（`(?<![0-9])[0-9]+`，只排除了序数与 am / pm），
    ///    「I was paid 3 days late, so the £50 late fee hit me」「I was paid for 40 hours and bought a £20 pizza」「I was paid at 5:30 and bought a £12 pizza」
    ///    「I was paid 2 visits by the bailiffs and had to pay £300」「Me pagaron el día 25 y pagué la factura de la luz, 60 €」「Mir wurde das Gehalt 3 Tage
    ///    zu spät überwiesen, deshalb 25 € Mahngebühr」—— 领工资那个小句里的 3 天 / 40 小时 / 5:30 / 2 次 / 25 号被当成「这个单元带数」，账单词闸因「收款人是我」
    ///    豁免，形状末尾的 `\d` 又把那个数当成了钱 ⇒ 后面的账单 / 罚款 / 花钱被拒成收入（`04e0da2c` 是同额支出草稿或问一句），五门语言都能复现）：
    ///    **哪几个数是钱**改成由生产的金额候选说了算（`amountCandidateSpans`：量词表挡掉 3 days / 40 hours / 10 minutes、紧邻 `: / -` 挡掉 5:30 / 25/10、
    ///    「3 coffees 9.60」启发式挡掉「2 visits … £300」的 2），再加两条**结构**判据（⛔ 不列件数 / 时长 / 日号名词 —— 名词表一换说法就漏，r3–r6 的教训）：
    ///  ① **有带钱记号的数（£ / € / $ / ¥ / 块 / 元 / quid / euros / k / p …）⇒ 只有带记号的数算钱**：句里另外那些不带记号的数是件数 / 日号 / 钟点 /
    ///     年份 / 次数的可能性远大于是钱（「paid for 2 shifts … £45」「paid in 2024 … the £30 fine」「pagaron el día 25 … 60 €」「paid at 5 … £40」）；
    ///  ② **一个带记号的都没有 ⇒ 不带记号的数只在它们全落在同一个单元里时算钱**：两个单元各有一个光杆数（「I was paid for 2 shifts and spent 45 at Tesco」
    ///     「Me pagaron el día 25 y pagué la luz, 60」）分不出哪个是钱 ⇒ 一个都不算（落 `04e0da2c` 那一档：两个金额 ⇒ 问一句）。
    ///  不是钱的数码在形状看的串里换成 `#`（`incomeMoneyUnits`），形状末尾的 `\d` 只认得到钱；只有带钱的单元才拿去认形状与「收款人是我」。
    ///  ⚠️ 失败方向（只会更少地拒成收入）：判漏 = 一句收入回到 `04e0da2c` 的落点（同额支出草稿 / 两个金额问一句，看得见、可取消）——
    ///     在案的代价：「I was paid 300 for the gig and spent £40 on drinks」这种**收入不带记号、支出带记号**的混合句不再按收入拒（`04e0da2c` 起就是问一句）、
    ///     「The client paid 450 for the logo and 120 for the banner」两个光杆收入分在两个单元里也不拒（同上，问一句）。相对 `04e0da2c` ⛔ 不新开
    ///     任何一条写入路径：这里只决定「拒不拒成收入」，不拒的句子走的就是改前那条路（同额支出草稿 / 问一句）。
    /// ⚠️ 中文数词照旧（「两千六」「五百块」是候选；「三天」「两周」不是 —— 同一份 `cjkAmountNumber` / `cjkNumeralNonMoneySuffixes` 判据）。
    /// ⚠️ 序数日号（25th / 1er / 3º / 2ª）⛔ 算钱：它们在金额候选里是一个数（「on the 25th」的 25），在收入这一路上只会是日子。
    static func incomeMoneySpans(in text: String) -> [(range: NSRange, marked: Bool)] {
        let ns = text as NSString
        var out: [(range: NSRange, marked: Bool)] = []
        for span in amountCandidateSpans(in: text) {
            let end = span.range.location + span.range.length
            let after = ns.substring(from: end)
            if after.icuRange(of: #"^(?:st|nd|rd|th|er|ère|ere|e|ème|eme|º|ª|°)(?![\p{L}])"#, options: [.regularExpression, .caseInsensitive]) != nil,
               span.token.allSatisfy(\.isNumber) { continue }
            out.append((span.range, incomeAmountSpanIsMarked(span.range, token: span.token, in: ns)))
        }
        // 数后面紧跟**钱的名词**（中文 ⑫ 那张闭表：奖金 / 工资 / 年终奖 / 分红 …）也是钱、算带记号 —— 金额候选把「3000 年终奖」「5000 分红」读成
        //   「3000 年」「5000 分」挡掉了（年 / 分是量词表里的单字；⛔ 别为此去改量词表：「拿了 5000 分红」会从「没读出金额」变成一张 5000 的支出卡）。
        if let regex = incomeMoneyNounTailRegex {
            for m in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                let r = m.range(at: 1)
                guard !out.contains(where: { NSIntersectionRange($0.range, r).length > 0 }) else { continue }
                out.append((r, true))
            }
            out.sort { $0.range.location < $1.range.location }
        }
        return out
    }

    /// 钱的名词（中文收入形状 ⑫ 与 `incomeMoneySpans` 共用一张）。
    static let incomeMoneyNounsCJK: [String] = ["奖金", "工资", "红包", "补贴", "年终奖", "提成", "分红", "薪水", "报酬", "稿费", "奖励", "过节费", "津贴"]
    static let incomeMoneyNounTailRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?<![\d.,一二两三四五六七八九十百千万零〇])(\d[\d.,]*\d|\d|[一二两三四五六七八九十百千万零〇]+)\s*(?:的\s*)?(?="# + incomeMoneyNounsCJK.joined(separator: "|") + ")")

    /// 一个金额候选**带不带钱的记号**（碑在 `incomeMoneySpans` ①）：
    /// token 里有符号 / 钱的后缀（「£3 60」两段式、「2k」「50p」「5块5」「3千」「15万」、写成字的「sixty quid」「a tenner」、中文数词带钱单位「五百块」）；
    /// 或者前面紧挨着（可隔一个空格）一个符号 / 币种码（「£ 50」「CHF 20」「EUR 300」）；或者后面紧跟（可隔空格）一个符号 / 币种说法 / 中文钱单位
    /// （「300 €」「300 euros」「300 quid」「3000 块」「50元」）。⚠️ 中文数词光杆到了百位（「两千六」）是候选、但⛔ 不带记号。
    static func incomeAmountSpanIsMarked(_ range: NSRange, token: String, in ns: NSString) -> Bool {
        // 货币符号按 Unicode 类别认（Sc：£ $ € ¥ ￥ ฿ ₩ ₹ …），⛔ 不另抄一张符号表。
        func isCurrencySymbol(_ ch: Character) -> Bool {
            ch.unicodeScalars.count == 1 && ch.unicodeScalars.first!.properties.generalCategory == .currencySymbol
        }
        if token.contains(where: isCurrencySymbol) { return true }
        if let first = token.first {
            if first.isASCII, first.isNumber {
                // 数码 token：数码 / 分隔符之后还有字（k / p / grand / fivers / 块5 / 万 / 千）⇒ 自带钱的后缀。
                if token.contains(where: { !$0.isNumber && $0 != "." && $0 != "," && !$0.isWhitespace }) { return true }
            } else if first.isASCII, first.isLetter {
                return true   // 写成字的钱：只在后面跟着钱的单位 / 本身就是钱的名词时才是候选（`latinAmountNumber` / `latinMoneyNouns`）
            } else if cjkMoneyUnitsAll.contains(where: { token.hasSuffix($0) }) {
                return true   // 中文数词 + 钱单位（「五百块」「两千元」）
            }
        }
        // 前面紧挨着（至多隔一个空格）一个符号或币种码（「£ 50」「chf 20」「eur 300」；与普通词同形的码 —— try / ils / rub / huf —— ⛔ 算）。
        let before = ns.substring(to: range.location)
        let head = before.hasSuffix(" ") ? String(before.dropLast()) : before
        if let last = head.last, isCurrencySymbol(last) { return true }
        if let r = head.icuRange(of: #"(?<![\p{L}])[a-z]{3}$"#, options: [.regularExpression, .caseInsensitive]) {
            let code = head[r].uppercased()
            if LedgerQueryRules.currencyMentions.keys.contains(code), !LedgerQueryRules.ambiguousCurrencyCodes.contains(code) { return true }
        }
        // 后面紧跟（可隔空格）一个符号 / 币种说法 / 中文钱单位（「300 €」「300 euros」「300 quid」「3000 块」「50元」）。
        let tail = ns.substring(from: range.location + range.length).trimmingCharacters(in: .whitespaces).lowercased()
        if let first = tail.first, isCurrencySymbol(first) { return true }
        if LedgerQueryRules.startsWithCurrencyWord(tail) { return true }
        if cjkMoneyUnitsAll.contains(where: { tail.hasPrefix($0) }) { return true }
        // 后面紧跟钱的名词（「3000奖金」「8000 的工资」，同 `incomeMoneyNounsCJK`）。
        let nounTail = tail.hasPrefix("的") ? String(tail.dropFirst()).trimmingCharacters(in: .whitespaces) : tail
        if incomeMoneyNounsCJK.contains(where: { nounTail.hasPrefix($0) }) { return true }
        return false
    }

    /// 收入形状看的那几个单元（碑在 `incomeMoneySpans`）：句子切成单元（`incomeClauseUnitRanges`），定下哪几个数是钱（① 有带记号的 ⇒ 只算带记号的；
    /// ② 都不带记号 ⇒ 只在它们全落在同一个单元里时算），**不是钱的阿拉伯数码换成 `#`**，只回带钱的单元（顺序同原句）。没有一个数是钱 ⇒ 空。
    /// 输入同 `incomeClauseUnits`（`spacedNormalize` 之后、千分位已并掉的串）。
    static func incomeMoneyUnits(_ text: String, preservingPaymentSubjects: Bool = false) -> [String] {
        incomeMoneyUnits(text, unitRanges: incomeClauseUnitRanges(text, preservingPaymentSubjects: preservingPaymentSubjects))
    }

    /// 共用金额选择与非金额遮罩；调用者只能提供原文区间，不能用重写后的事实改变金额来源。
    static func incomeMoneyUnits(_ text: String, unitRanges: [NSRange], maskingNonMoneyDigits: Bool = true) -> [String] {
        let spans = incomeMoneySpans(in: text)
        guard !spans.isEmpty else { return [] }
        func unitIndex(_ r: NSRange) -> Int? { unitRanges.firstIndex { NSIntersectionRange($0, r).length > 0 } }
        let marked = spans.filter(\.marked).map(\.range)
        let money: [NSRange]
        if !marked.isEmpty {
            money = marked
        } else if Set(spans.compactMap { unitIndex($0.range) }).count == 1 {
            money = spans.map(\.range)
        } else {
            return []
        }
        let moneyUnits = unitRanges.filter { u in money.contains { NSIntersectionRange(u, $0).length > 0 } }
        // 主体证明必须保留日期原文供 dayPrior 剥离；只更换读取视图，不改金额选择/区间。
        if !maskingNonMoneyDigits {
            let original = text as NSString
            return moneyUnits.map { original.substring(with: $0) }
        }
        // 不是钱的阿拉伯数码换成 `#`（等长替换：单元区间照旧对得上）。
        var chars = Array(text.utf16)
        let hash = "#".utf16.first!
        for i in 0..<chars.count where (48...57).contains(chars[i]) && !money.contains(where: { NSLocationInRange(i, $0) }) {
            chars[i] = hash
        }
        let masked = String(decoding: chars, as: UTF16.self) as NSString
        return moneyUnits.map { masked.substring(with: $0) }
    }

    /// 还款 / 退款的说法（这一族⛔ 不按收入拒）：英文整词 back 写在每条英文形状的开头；四语按词根认。
    static let incomeShapeRepaymentRoots: [String] = ["zurück", "zurueck", "devolv", "devolu", "rembours", "de volta", "reembols"]

    /// ⭐ 第 4 轮修补（审查 major ①）：账单 / 费用 / 罚款 / 催款 / 我欠的 / 我那一份 —— 句里有它们 ⇒ B097 ① 那几族收入形状⛔ 不出手（碑在 `mentionsIncomeShape`）。
    ///    英文逐字照审查给的表（bill / invoice / statement / fee / charge / fine / penalty / notice / reminder / demand / request / renewal / owe /
    ///    my share，带复数与 owed / owing）；中文与四语只收**名词本身就是一张账单 / 一笔该付的钱**的词（⛔ 不收中文光杆「费」：
    ///    盲写 dev r4 `bd4-income-zh-01`「客户葛总把 1500 的设计费打给我了」是钱进来的；⛔ 不收葡语 conta（也是「账户」：`bd4-income-pt-03`
    ///    「Caiu na conta o pagamento da Inês」）、西语 recibo（也是「我收到」））。拉丁词按整词认，中文按子串。
    static let incomeShapeBillWordPatterns: [String] = [
        #"\b(?:bills?|invoices?|statements?|fees?|charges?|fines?|penalt(?:y|ies)|notices?|reminders?|demands?|requests?|renewals?|owe|owes|owed|owing|my share|my part|my portion|my half|payment plans?|instal(?:l)?ments?)\b"#,
        #"账单|发票|罚款|罚单|催缴|催款|欠费|手续费|滞纳金|违约金|续费|我那份|我的那份|我那部分|我欠"#,
        #"\b(?:factures?|frais|amendes?|pénalités?|penalites?|relances?|rappels?|avis d'échéance|je dois|ma part|ma quote-part)\b"#,
        // ⭐ 第 6 轮修补（审查第五轮 blocker ⑶）：德语账单词认**复合词**（Stromrechnung / Handyrechnung / Nebenkostenabrechnung / Parkgebühr / Kontoführungsgebühr …）——
        //   原来按整词 `\brechnung` 认，「Mir wurde heute das Gehalt bezahlt, gleich die Stromrechnung über 80 € überwiesen」里的 Stromrechnung 认不出。
        #"\b\w*(?:rechnung(?:en)?|gebühr(?:en)?|gebuehr(?:en)?|strafzettel|bußgeld(?:er)?|bussgeld(?:er)?|mahnung(?:en)?|zahlungserinnerung(?:en)?)\b|\b(?:ich schulde|mein anteil|meinen anteil)\b"#,
        #"\b(?:facturas?|comisión|comision|multas?|recargos?|recordatorios?|debo|mi parte)\b"#,
        #"\b(?:faturas?|comissão|comissao|multas?|taxas?|lembretes?|devo|a minha parte)\b"#,
    ]

    static func mentionsIncomeShapeBillWord(_ text: String) -> Bool {
        incomeShapeBillWordPatterns.contains { AssistantRouterRules.icuHit($0, text) }
    }

    /// ⭐ 第 5 轮修补（审查 major ①：第 4 轮的账单词闸排在全部形状之前，四语与格「付给我 / 转给我」与中文「打给我」的收入句只要带一个账单名词，
    ///    就从收入拒绝退回一张同额支出草稿 ——「El cliente me pagó la factura de marzo, 650 €」「Der Kunde hat mir die Rechnung bezahlt, 500 €」
    ///    「Mon client m'a payé la facture de mars, 700 €」「客户把发票上的 2300 打给我了」；英文同构句「Tom paid me £20 for his half of the gas bill」
    ///    照旧拒（走的是改前就有的收入说法），六语口径不一）：账单词闸只管**没点名收款人是我**的形状 —— 句里点名了「付 / 转 / 汇**给我**」⇒ 钱是进来的，
    ///    那个账单名词只是在说「为哪一张账单付的」，闸⛔ 不出手（照第三轮拒成收入）。
    ///    口径：与格 / 「给我」+ **只有钱一个义项**的付钱 / 转账动词（四语那几条就是 `AssistantLexiconL10n.sIncomeShapePatterns` ④a / ④c 的动词；
    ///    西葡照 ④a 要动词后面同一小句里有一个数）；英文 paid / transferred / wired me、I was paid、paid to me；中文 付 / 打 / 转 / 汇 + 给我 / 到我。
    ///    ⛔ 不收「寄 / 给」类（sent me / m'a envoyé / hat mir geschickt / me mandó / mandou-me / 发给我）：寄来的可以就是那张账单
    ///    （「My boss sent me a £45 invoice for the team dinner」「Council sent me a £65 penalty charge notice」照旧不按收入拒）。
    /// ⚠️ 失败方向：判多 = 一句「为账单付给我」的收入被拒成收入（零写入，= 第三轮的落点）；判漏 = 第 4 轮的落点（一张看得见、可取消的支出草稿）。
    /// ⭐ 第 6 轮修补（审查第五轮 blocker）：这几条只在**同一个单元**里算（碑在 `incomeClauseUnits`，读者 `mentionsIncomeShape`）—— 「I was paid early so I paid
    ///    the £45 phone bill」的 I was paid 在前一个小句、金额与账单在后一个小句 ⇒ 这一句的收款人⛔ 是我；英文 paid 后面是惯用语（paid a visit / a compliment）⛔ 算。
    static let incomeShapePayeeIsMePatterns: [String] = [
        #"\b(?:paid|transferred|wired|venmoed)"# + paidIdiomGuard + #"\s+me\b|\b(?:i|we)\s+(?:was|were|have been|had been|'ve been)\s+paid\b"# + paidIdiomGuard + #"|\b(?:paid|transferred|wired)\s+(?:over\s+|across\s+)?to\s+me\b"#,
        #"(?:\bm'|\bme\s+)(?:a|ont|avait|avaient|aura)\s+(?:(?:enfin|déjà|deja|bien|aussi|encore|finalement|tout de suite)\s+)*(?:payé|paye|payée|payee|versé|verse|versée|viré|vire|virée|transféré|transfere|réglé|regle)\b|\b(?:vient|viennent|venait)\s+de\s+me\s+(?:payer|virer|verser|transférer|transferer|régler|regler)\b|\bm'(?:a|ont)\s+été\s+(?:versée?s?|payée?s?|virée?s?|réglée?s?|transférée?s?)\b"#,
        #"\b(?:hat|haben|hatte|hatten)\s+mir\b[^.;!?]{0,60}?\b(?:gezahlt|bezahlt|überwiesen|ueberwiesen|ausgezahlt)\b|\b(?:zahlt|zahlen|überweist|ueberweist|überweisen|ueberweisen)\s+mir\b|\bmir\s+(?:wurden|wurde|sind|ist)\b[^.;!?]{0,40}?\b(?:gutgeschrieben|überwiesen|ueberwiesen|ausgezahlt|gezahlt|bezahlt)\b"#,
        #"\bme\s+(?:ha|han|había|habian|habían|habia)\s+(?:(?:ya|por fin)\s+)?(?:pagado|transferido|ingresado|abonado|hecho un bizum de)\b[^.;!?]{0,60}?\d|\bme\s+(?:pagó|pagaron|transfirió|transfirio|transfirieron|ingresó|ingresaron|abonó|abonaron|paga|pagan|transfiere|transfieren|ingresa|ingresan)\b[^.;!?]{0,60}?\d|\bme\s+(?:fueron|fue|han sido|ha sido)\s+(?:abonad[oa]s?|pagad[oa]s?|ingresad[oa]s?|transferid[oa]s?)\b"#,
        #"\b(?:pagou|pagaram|transferiu|transferiram|depositou|depositaram|paga|pagam|transfere|transferem)-me\b[^.;!?]{0,60}?\d|\bme\s+(?:pagou|pagaram|transferiu|transferiram|depositou|depositaram|fez um mbway de|fizeram um mbway de)\b[^.;!?]{0,60}?\d|\b(?:foram-me|foi-me)\s+(?:pag[oa]s?|transferid[oa]s?|depositad[oa]s?)\b"#,
        #"(?:付|打|转|汇)了?(?:给我|到我)"#,
    ]

    static func mentionsIncomePayeeIsMe(_ text: String) -> Bool {
        incomeShapePayeeIsMePatterns.contains { AssistantRouterRules.icuHit($0, text) }
    }

    /// 这句话是不是 B097 ① 那四族收入形状之一（碑在 `incomeShapePatterns`）。⚠️ 句里必须有一个数。
    static func mentionsIncomeShape(_ remainder: String) -> Bool {
        // ⭐ 第三轮审查修补（2026-10-20）：**数里的千分位 / 小数点先并掉**再认形状 —— 形状里「同一小句」的窗口是 `[^.;!?]`，
        //   德语千分位「1.200 €」「2.450 €」的那个点被当成句号，四语与格那几条整族失效：「Mir wurden heute 2.450 € Gehalt gutgeschrieben」
        //   「Mein Chef hat mir 1.200 € überwiesen」「Mir wurden 1.500 € überwiesen」「Der Kunde hat 1.200 € überwiesen」零模型照旧起支出卡
        //   （金额还被读成 1.2 / 2.45 —— 那是 `amountCandidates` 在案的「点号千分位不认」，碑在那里），同句写成 1200 就拒成收入。
        //   英文「received £1,200.50 from the client」里的小数点同病。⚠️ 只并「数码 + 点 / 逗号 + 数码」，只影响这一个布尔判断（⛔ 不碰金额读数）。
        let text = spacedNormalize(remainder)
            .icuReplacingOccurrences(of: #"(?<=[0-9])[.,](?=[0-9])"#, with: "", options: .regularExpression)
        let hasNumber = text.contains(where: { $0.isNumber })
            || text.contains(where: { ch in cjkDigitWords.contains { $0.word == ch } || "十百千万".contains(ch) })
        guard hasNumber else { return false }
        if incomeShapeRepaymentRoots.contains(where: { text.contains($0) }) { return false }
        // ⭐ 第 4 轮修补（审查 major ①）：句里有**账单 / 费用**一族的名词（bill / invoice / fee / fine / reminder / my share / I owe …，六语
        //   `incomeShapeBillWordPatterns`）⇒ 这几族形状⛔ 不按收入拒。寄来 / 收到一张账单、或者我欠人家的那一份，只说明义务或文件，不能证明已付。
        //   （审查实跑：「Landlord sent the water bill, £42」「Received the council tax bill from the landlord, £98」「The bank sent me a £25 late
        //   payment fee」「Mum paid for dinner, my share 25」第三轮被拒成收入；04e0da2c 都是一张同额的支出草稿）。⚠️ 只管 B097 ① 这几族形状
        //   （改前就有的收入词表 / 带数的收入说法照旧）；文件接收另由 `documentReceiptNeedsClarification` 拦金额，不从“非收入”推成支出。
        //   ⭐ 第 5 轮修补（审查 major ①）：闸只管**没点名收款人是我**的形状 —— 句里点名了「付 / 转 / 汇给我」（与格 + 付钱 / 转账动词，碑在
        //   `incomeShapePayeeIsMePatterns`）⇒ 钱是进来的、账单名词只是在说为哪张账单付的 ⇒ 闸⛔ 不出手（第三轮的落点：收入拒绝）。
        //   ⭐ 第 6 轮修补（审查第五轮 blocker）：「收款人是我」与形状都只在**自己带数的单元**里算（碑在 `incomeClauseUnits`）—— 账单词闸照旧看整句
        //   （闸只会让形状少出手），豁免要「付 / 转给我」与一个数在同一个单元里。
        //   ⭐ 第 7 轮修补（审查第六轮 blocker ①）：「带数」改成「带**钱**」—— 哪几个数是钱由生产的金额候选 + 两条结构判据定（碑在 `incomeMoneySpans`），
        //   不是钱的数码在单元里换成 `#`（形状末尾的 `\d` 只认得到钱）；只有带钱的单元拿去认形状与「收款人是我」。
        let units = incomeMoneyUnits(text)
        guard !units.isEmpty else { return false }
        if mentionsIncomeShapeBillWord(text), !units.contains(where: mentionsIncomePayeeIsMe) { return false }
        // 英文那几条形状开头的「整句不许出现 back」照旧看整句（还款 / paid me back 的说法在别的小句里也算）。
        let wholeHasBack = AssistantRouterRules.icuHit(#"\bback\b"#, text)
        return units.contains { unit in
            let range = NSRange(location: 0, length: (unit as NSString).length)
            return incomeShapeRegexes.enumerated().contains { index, regex in
                if wholeHasBack, index < incomeShapeNeedsNoBack.count, incomeShapeNeedsNoBack[index] { return false }
                return regex.firstMatch(in: unit, range: range) != nil
            }
        }
    }

    /// ⭐ 周期词当**修饰语**用的形状（2026-09-07）：「每天喝的那杯咖啡 18」「monthly travelcard £150」
    /// 「did the weekly shop at Aldi, 45.60」说的是买了一次「每天那杯 / 月票 / 每周大采购」，不是在建周期账
    /// （语料 lb-zh-edge-meitian / le-en-recur-monthly-travelcard / le-en-recur-weekly-shop 三句实跑全被
    /// `.recurringEntry` 顶回，而周期账那头根本没有「每天」这一档）。
    ///  · 中文：「每天 / 每日」后面 ≤ 6 字内接「的」= 定语（「每天喝的」「每天早上的」）；
    ///    ⛔ 「每天一杯咖啡 30 块」没有「的」，照旧拒（语料 le-zh-recur-meitian 的在案期望）。
    ///  · 英文：monthly / weekly / yearly / annually **紧跟闭表中的一次性购买名词**才当修饰语；
    ///    房租、账单及句末周期副词（「rent 900 monthly」「pay 10 monthly for
    ///    spotify」照旧拒）。
    /// ⚠️ 只管这几个词；「每月 / every month / per month」永远是周期（路由那头 `recurrenceWords` 早就把它们
    ///    送去建周期账，这里只是最后一道网）。
    static func recurrenceWordIsDescriptor(_ marker: String, in remainder: String) -> Bool {
        let lowered = remainder.lowercased()
        switch marker {
        case "每天", "每日":
            // ⛔ 2026-09-08 对抗验伪收窄：「的」后面必须跟着一个**买一次的东西**（咖啡 / 奶茶 / 早饭 / 地铁 / 那杯 / 那顿），
            //    且句里没有 开销 / 房租 / 花费 这类**在说周期性支出**的词（「每天的开销 50」照旧拒）。
            guard !["开销", "房租", "花费", "支出", "花销"].contains(where: { lowered.contains($0) }) else { return false }
            return lowered.icuRange(of: marker + #"[^，,。；;\s]{0,6}的(?:咖啡|奶茶|早饭|早餐|午饭|晚饭|地铁|公交|那杯|那顿|那份|那个)"#,
                                 options: .regularExpression) != nil
        case "monthly", "weekly", "yearly", "annually":
            // ⛔ 2026-09-08 对抗验伪收窄：**闭表** —— 后面紧跟 travelcard / pass / ticket / shop / season ticket / magazine
            //    这类「买一次的东西」才算修饰语；rent / bill / fee / payment / membership / insurance / subscription / salary
            //    一律仍拒（「monthly rent 900」是在说周期）。
            let descriptorNouns = ["travelcard", "pass", "ticket", "tickets", "shop", "season", "magazine", "bus", "train"]
            guard let m = lowered.icuRange(of: #"(?<![a-z])"# + marker + #"\s+[a-z]+"#, options: .regularExpression) else { return false }
            let words = lowered[m].split(whereSeparator: \.isWhitespace)
            guard words.count == 2 else { return false }
            return descriptorNouns.contains(String(words[1]))
        default:
            return false
        }
    }

    /// 参数落定之后的能力边界（**参数档**）。
    /// ⛔ 这是「一句话里好几笔账」唯一会被挡下来的地方。
    static func unsupported(_ draft: LedgerSentenceDraft) -> LedgerSentenceRefusal? {
        if draft.amountCandidateCount >= 2 { return .multipleAmounts }
        // ⭐ B097 ⑦：一个数被说成「每 X 多少」⇒ 同一档（问一句，⛔ 永远不印单价；碑在 `quotesUnitPrice`）。
        if draft.quotesUnitPrice { return .multipleAmounts }
        return nil
    }

    /// 用户明说金额、格式或币种没有确认时，不把候选数包装成可保存金额。
    static func amountNeedsClarification(_ utterance: String) -> Bool {
        if compositeCurrencyNeedsClarification(utterance) { return true }
        let text = spacedNormalize(utterance)
        let signals = [
            #"(?:不确定|不清楚|不知道|看不出|没弄清|分不清|可能是|也许是|大概是)"#,
            #"\b(?:not sure|don'?t know|do not know|unclear|can'?t tell|cannot tell|could be|might be|maybe)\b"#,
            #"\b(?:ne sais pas|pas s[ûu]r|incertain|peut-[êe]tre|je ne sais)\b"#,
            #"\b(?:nicht sicher|wei[ßs] nicht|unklar|vielleicht|k[öo]nnte)\b"#,
            #"\b(?:no s[ée]|no estoy segur[oa]|no queda claro|puede ser|quiz[áa]s)\b"#,
            #"\b(?:n[ãa]o sei|n[ãa]o tenho a certeza|n[ãa]o est[áa] claro|talvez|pode ser)\b"#,
        ]
        if signals.contains(where: { AssistantRouterRules.icuHit($0, text) }) { return true }
        // cents / centimes 等不是唯一币种。没有明确的主货币证据时不能借 home 猜。
        if AssistantRouterRules.icuHit(#"\b(?:cents?|centimes?)\b"#, text) {
            let currencies = currencyPrior(text, from: detectableCurrencies([]))
            if currencies == nil { return true }
        }
        return false
    }

    /// 收到的是文件，不是已完成付款。接收谓词与账单名词须在同一标点小句内共现。
    /// 此处不借别的小句的付款动词解禁；明确已付的单据短句仍走既有付款证据。
    static func documentReceiptNeedsClarification(_ utterance: String) -> Bool {
        let patterns = [
            #"\b(?:sent|forwarded|received|got)\b.*?\b(?:bills?|invoices?|statements?|fines?|notices?|demands?|reminders?)\b"#,
            #"(?:发给我|寄给我|转发给我|收到|收到了).*(?:账单|发票|罚单|罚款|缴款通知)|(?:账单|发票|罚单|罚款|缴款通知).*(?:发给我|寄给我|转发给我|收到)"#,
            #"\b(?:envoy[ée]e?s?|transmis(?:e)?|re[çc]u(?:e)?)\b.*?\b(?:factures?|avis\s+d'[ée]ch[ée]ance|amendes?|relances?|rappels?)\b"#,
            #"\b(?:rechnung(?:en)?|\w*rechnung(?:en)?|strafzettel|mahnung(?:en)?|zahlungserinnerung(?:en)?)\b.*?\b(?:geschickt|gesendet|weitergeleitet|bekommen|erhalten)\b"#,
            #"\b(?:envi[oó]|enviado|mand[oó]|reenvi[oó]|recib[ií])\b.*?\b(?:facturas?|recibos?|multas?|avisos?)\b"#,
            #"\b(?:enviou|enviado|mandou|encaminhou|recebi)\b.*?\b(?:faturas?|recibos?|multas?|avisos?)\b"#,
        ]
        return clauses(in: spacedNormalize(utterance)).contains { clause in
            patterns.contains { AssistantRouterRules.icuHit($0, clause) }
        }
    }

    // MARK: 4.1f v31 账单 / 通知到了，钱还没付（裁定草稿 361 按族推广，2026-10-31）

    /// ⭐ v31：**账单 / 通知「到了 / 出来了 / 显示 / 要交」而没说付了 ⇒ 问一句**（裁定草稿 361：收到账单不等于已经付了）。
    /// `documentReceiptNeedsClarification` 只认明说的「收到 / 寄给我 / sent / received」；病例（v31 dev 集 G，修前全是同额可确认草稿）：
    /// 「Octopus emailed me my October bill: £88.40」「the water bill says £42.60, due Friday」「There's a £35 parking fine notice on my car」
    /// 「宽带账单显示本月应缴 99」「学校通知下学期学费要交 6800」「La facture d'eau indique 54 € à payer」「Die Nebenkostenabrechnung liegt im Briefkasten: 312 € Nachzahlung」
    /// 「Mahnung der Stadtwerke über 59 €」「Tengo pendiente el recibo del agua, 38 €」「Movistar ya ha emitido la factura de octubre: 25 €」「Tenho a conta da água para pagar, 31 €」。
    /// ⇒ 三档（六语，按结构写，⛔ 不按句子收词）：
    ///  ① **催缴 / 通知本身就是一张要钱的单子**（reminder · final demand · fine notice · avis d'échéance · relance · Mahnung · Zahlungserinnerung · -bescheid ·
    ///    aviso de pago · requerimiento · aviso de pagamento · 缴费通知 · 通知单 · 催缴）⇒ 不带动词也问；
    ///  ② **账单名词 + 到达 / 开出 / 显示 / 待付的说法**（bill · invoice · fine · facture · amende · Rechnung / -rechnung / -abrechnung · Strafzettel ·
    ///    factura · recibo · multa · fatura · conta da água … · 账单 · 罚单 × arrived · came · emailed · issued · says · due · to pay · est arrivée · indique ·
    ///    à payer · ist da · liegt im Briefkasten · fällig · ha llegado · ha emitido · pendiente · chegou · para pagar · 来了 · 显示 · 应缴 …）；
    ///  ③ 中文的待缴说法本身（要交 / 应缴 / 待缴 / 还没交 / 未缴 …）。
    /// ⛔ 句里明说付了（paid · settled · payé · réglée · bezahlt · nachgezahlt · pagado · paguei · 交了 · 已缴 …）⇒ 一律不问（裁定 361 的另一半：明说付了照旧是一笔支出）；
    /// ⛔「the bill came to £45」是这顿饭一共多少钱（came to ⛔ 算到达）；裸「electricity bill £60」「recibo de la luz 38 €」照旧记（没有到达 / 待付的说法）。
    /// 挂点：`nonTransactionAmountNeedsClarification`（金额两格落空 + 路由 `vetoedConfigLanding` 落 chips，与裁定 361 的「助手走询问」同一个落点）。
    /// 失败方向：判多 = 一笔已付的账单多问一句（零写入）；判漏 = 修前的同额可确认草稿。
    static func billNoticeNeedsClarification(_ utterance: String) -> Bool {
        let text = spacedNormalize(notePrior(utterance).remainder)
        guard !AssistantRouterRules.icuHit(billPaidEvidencePattern, text) else { return false }
        let notice = AssistantRouterRules.icuHit(billDemandNoticePattern, text)
            || (AssistantRouterRules.icuHit(billNounPattern, text) && AssistantRouterRules.icuHit(billArrivalOrDuePattern, text))
            || AssistantRouterRules.icuHit(billDueOnlyPatternCJK, text)
        // 记账那一跳本来就拒的句子（未来日期 / 退款 / 收入 …）照旧拒（「明天要交房租 3000」落 futureDate，⛔ 换成 chips）。
        return notice && refusal(for: utterance) == nil
    }
    /// ① 催缴 / 通知本身（不带动词也问）。⚠️ 裸 notice ⛔ 不收（「at short notice」「notice period」）；裸 avis ⛔ 不收（意见）。
    static let billDemandNoticePattern = #"(?<![\p{L}])(?:(?:penalty|parking|payment|council\s+tax|tax|final|late\s+payment|overdue|renewal|enforcement|court|fine|bill|water|gas|electricity|energy|tv\s+licen[cs]e)\s+(?:charge\s+)?notices?|(?:payment\s+|final\s+)?reminders?|final\s+demand|payment\s+demand|demand\s+for\s+payment|pcn|avis\s+d['’](?:[ée]ch[ée]ance|imposition|imp[ôo]t)|avis\s+de\s+(?:paiement|taxe)|relance|rappel\s+de\s+paiement|mise\s+en\s+demeure|appel\s+de\s+(?:fonds|charges|cotisations?)|mahnung(?:en)?|zahlungserinnerung(?:en)?|zahlungsaufforderung(?:en)?|\p{L}*bescheid|aviso\s+de\s+(?:pago|cobro|vencimiento|deuda|pagamento|cobran[çc]a|d[íi]vida)|requerimiento(?:\s+de\s+pago)?|recordatorio\s+de\s+pago|notificaci[óo]n\s+de\s+(?:pago|multa|sanci[óo]n|deuda)|carta\s+de\s+pago|lembrete\s+de\s+pagamento|nota\s+de\s+cobran[çc]a|notifica[çc][ãa]o\s+de\s+(?:pagamento|multa|d[íi]vida))(?![\p{L}])|缴费通知|交费通知|付款通知|缴费单|交费单|通知单|催缴|催款|缴费提醒|欠费通知|欠费提醒|罚款通知"#
    /// ② 账单名词。⚠️ fine 只收「罚款」那几种写法（「the meal was fine」「fine dining」⛔）；statement 只收账单类（⛔ 银行流水上看见的一笔扣款是已付）；
    ///    葡语 conta 只收「conta da água / luz …」（裸 conta = 账户）；parking ticket 也可能是停车票，要第 ② 档的到达说法才算。
    static let billNounPattern = #"(?<![\p{L}])(?:bills?|invoices?|(?:energy|gas|electricity|water|council\s+tax|utility|annual|final|phone|mobile|broadband)\s+statements?|(?:parking|speeding|traffic|library|late|penalty|council|ulez|congestion|court|motoring|bus\s+lane|tfl)\s+(?:fines?|tickets?|charges?)|fines?\s+(?:of|for)|factures?|amendes?|contraventions?|pv|rechnung(?:en)?|\p{L}+rechnung(?:en)?|\p{L}*abrechnung(?:en)?|strafzettel|kn[öo]llchen|bu[ßs]geld\p{L}*|forderung(?:en)?|facturas?|recibos?|multas?|faturas?|conta\s+d[ao]s?\s+(?:[áa]gua|luz|g[áa]s|eletricidade|electricidade|telem[óo]vel|telefone|internet|net|tv|condom[íi]nio))(?![\p{L}])|[£€$]\s?\d[\d.,]*\s+(?:\p{L}+\s+)?fine(?![\p{L}])|账单|罚单|罚款单|水费单|电费单|燃气费单|物业费单|话费单"#
    /// ② 到达 / 开出 / 显示 / 待付。⚠️ came to / kam auf / liegt bei ⛔（一共多少）；dû ⛔（「j'ai dû payer」是付了）。
    static let billArrivalOrDuePattern = #"(?<![\p{L}])(?:arrived|has\s+arrived|came(?!\s+to(?![\p{L}]))|has\s+come|is\s+here|is\s+in|turned\s+up|showed\s+up|popped\s+up|landed|dropped|emailed|e-mailed|texted|posted|issued|generated|says|said|shows|showing|states|reads|indicates|due|owing|owed|outstanding|overdue|unpaid|pending|to\s+pay|to\s+be\s+paid|needs?\s+paying|needs?\s+to\s+be\s+paid|payable|left\s+to\s+pay|on\s+(?:my|the)\s+(?:car|windscreen|windshield)|in\s+the\s+(?:post|mail)|through\s+the\s+door|arriv[ée]e?s?|est\s+(?:l[àa]|tomb[ée]e?)|indique|affiche|montre|annonce|[àa]\s+(?:payer|r[ée]gler|verser)|reste\s+[àa]\s+payer|en\s+attente|impay[ée]e?s?|en\s+retard|[ée]mise?s?|envoy[ée]e?s?|tomb[ée]e?s?|dans\s+la\s+bo[îi]te(?:\s+aux\s+lettres)?|sur\s+le\s+pare-brise|ist\s+(?:da|gekommen|eingegangen|angekommen|eingetroffen)|kam(?!\s+auf)|gekommen|angekommen|eingetroffen|eingegangen|liegt(?!\s+bei)|lag(?!\s+bei)|im\s+briefkasten|in\s+der\s+post|zeigt|zeigte|steht|stand|f[äa]llig|offen|offene[nrs]?|ausstehend|unbezahlt|zu\s+(?:zahlen|bezahlen|begleichen)|zugeschickt|ausgestellt|an\s+der\s+(?:windschutzscheibe|scheibe)|hinter\s+dem\s+scheibenwischer|nachzahlung|ha\s+llegado|lleg[óo]|llegado|ha\s+(?:emitido|salido|venido)|emiti[óo]|emitida|sale\s+por|indica|muestra|pone|dice|pendiente|por\s+pagar|a\s+pagar|sin\s+pagar|impagad[oa]|vence|vencimiento|vencid[oa]|en\s+el\s+buz[óo]n|en\s+el\s+parabrisas|me\s+han\s+(?:enviado|mandado|puesto)|me\s+(?:enviaron|mandaron|pusieron)|chegou|chegaram|veio|vieram|emitiu|foi\s+emitida|mostra|diz|pendente|para\s+pagar|em\s+atraso|em\s+d[íi]vida|venceu|na\s+caixa\s+do\s+correio|no\s+para-brisas|enviaram|mandaram|passaram(?:-me)?)(?![\p{L}])|来了|到了|出来了|寄来|寄到|发来|发过来|推送|显示|上面写|写着|应缴|应付|应交|要交|要缴|要付|待缴|待付|需缴|需交|需付|未缴|未付|没交|没缴|还没交|还没付|还没缴|欠费|待支付|需支付|到期|截止|贴在|(?:账单|通知单?)(?:已经)?出(?:来)?了"#
    /// ③ 中文的待缴说法本身（不要账单名词）：「学费要交 6800」「这个月水费要交 56」「罚款 200 还没交」。
    static let billDueOnlyPatternCJK = #"(?:应缴|应交|要交|要缴|得交|得缴|待缴|待付|需缴|需交|未缴|没交|没缴|还没交|还没付|还没缴|欠费|待支付|需支付)"#
    /// 明说付了（六语）⇒ 整句不问。⚠️「à régler」是待付、「réglée」才是付了；「la pago el lunes」是还没付（西语只收带重音的 pagó，⛔ 收 pago）。
    static let billPaidEvidencePattern = #"(?<![\p{L}])(?:paid|paying|settled|cleared|bought|purchased|debited|deducted|went\s+out|direct\s+debit(?:ed)?|pay[ée]e?s?|r[ée]gl[ée]e?s?|vers[ée]e?s?|pr[ée]lev[ée]e?s?|d[ée]bit[ée]e?s?|acquitt[ée]e?s?|bezahlt|gezahlt|beglichen|[üu]berwiesen|nachgezahlt|abgebucht|eingezogen|pagad[oa]s?|pagu[ée]|pagó|abonad[oa]|domiciliad[oa]|cargad[oa]|liquidad[oa]|me\s+(?:lo\s+|la\s+)?(?:han\s+)?cobrado|me\s+cobraron|paguei|pagou|pag[áa]mos|pagamos|j[áa]\s+(?:est[áa]\s+)?pag[oa]|foi\s+pag[oa]|debitad[oa])(?![\p{L}])|交了|交过|缴了|缴过|已缴|已交|付了|付过|已付|支付了|已支付|扣了|扣款|自动扣|划扣|缴清|交清|结清|付清"#

    /// 目标、报价、未来设想与找零中的数字不能代替一笔已发生交易的最终金额。
    static func nonTransactionAmountNeedsClarification(_ utterance: String) -> Bool {
        if AssistantRouterRules.hasSavingsGoalSetCommandShape(utterance)
            || documentReceiptNeedsClarification(utterance) || backMoneyDirectionNeedsClarification(utterance)
            // ⭐ v31：账单 / 通知到了而没说付了 ⇒ 只问一句（碑在 `billNoticeNeedsClarification`）。
            || billNoticeNeedsClarification(utterance)
            // ⭐ v27：钱回来的形状在场、方向读不出 ⇒ 只问一句（碑在 `moneyBackDirectionNeedsClarification`）。
            || moneyBackDirectionNeedsClarification(utterance)
            // ⭐ v28 范围 D：只靠剪掉 v27 描述词才从退款拒绝变成草稿 ⇒ 只问一句（碑在 `refundDescriptorStripAloneLiftsRefusal`）。
            || refundDescriptorStripAloneLiftsRefusal(utterance) { return true }
        let text = spacedNormalize(paymentConstraintView(utterance))
        let patterns = [
            #"\b(?:just|only)\s+thinking\s+aloud\b|\bno\s+(?:setup|transfer)\s+(?:or\s+(?:setup|transfer)\s+)?today\b"#,
            #"\b(?:got|received)\b[^.;!?]*?\bback\s+(?:in|as)\s+change\b"#,
        ]
        return patterns.contains { AssistantRouterRules.icuHit($0, text) }
    }

    /// 未购买、仅报价、撤回记账命令等闭式说法只询问；不把一般的“no tip”误作撤单。
    static func logRequestIsWithdrawn(_ utterance: String) -> Bool {
        let view = paymentConstraintView(utterance)
        let text = spacedNormalize(view)
        let compact = AssistantRouterRules.normalize(view)
        let patterns = [
            #"(?:不要|别|不用|不必|不想|不需要|先不)(?:给我|帮我|现在|再|先)?(?:记(?:录|账|下)?|保存|录入)|(?:没有|没|未)(?:买|消费|花钱|付款|转钱)|只是(?:价格|报价|想法|设想)|仅仅是(?:想法|设想)|还没(?:买|付|转)"#,
            #"\b(?:don'?t|do not|never|avoid)\s+(?:log|record|save|enter|add)\b|\b(?:no purchases?|not purchased|not bought|haven'?t bought|didn'?t buy|just a price|quote only|only a quote|just kidding|only joking|lol not really|just an idea|only an idea|without buying|no money has moved|haven't moved any money)\b"#,
            #"\b(?:ne (?:le |la |l'|les )?(?:note|noter|enregistre|enregistrer)|pas achet[ée]|rien achet[ée]|simple devis|juste un prix|je plaisante|juste une id[ée]e|sans rien acheter)\b"#,
            #"\b(?:nicht (?:buchen|erfassen|speichern|gekauft|bezahlt)|nichts gekauft|bestelle nichts|nur ein preis|nur ein angebot|nur spa[ßs]|nur eine idee|kein geld bewegt)\b"#,
            #"\b(?:no (?:anotes|registres|guardes|he comprado|compr[ée])|ninguna compra|solo (?:un precio|una broma|una idea)|es broma|sin comprar nada)\b"#,
            // 宾语代词不解除“不记这笔”的命令；只认记录动作，不把 no propina 等费用说明当撤回。
            #"\bno\s+(?:(?:me|nos)\s+)?(?:(?:lo|la|los|las)\s+)?(?:apuntes|anotes|registres|guardes)\b"#,
            #"\b(?:n[ãa]o (?:registes|registe|anotes|anote|guardes|guarde|comprei|fiz nenhuma compra)|s[óo] (?:um pre[çc]o|uma brincadeira|uma ideia)|estou a brincar|sem comprar nada|n[ãa]o movi dinheiro)\b"#,
            #"\bn[ãa]o\s+(?:o\s+|a\s+|os\s+|as\s+)?(?:registes|registe|anotes|anote|guardes|guarde)\b"#,
        ]
        if patterns.contains(where: { AssistantRouterRules.icuHit($0, text) }) { return true }
        if AssistantRouterRules.retractionStemPatternsCJK.contains(where: { AssistantRouterRules.icuHit($0, compact, caseInsensitive: false) }) { return true }
        if mistakenEntryPatterns.contains(where: { AssistantRouterRules.icuHit($0, text) }) { return true }
        return AssistantRouterRules.closedRetractionSignalPatterns.contains { AssistantRouterRules.icuHit($0, text) }
    }

    /// ⭐ v28.1：回指的「那是记错了 / 那是个错误」（六语）—— 说的是这一笔不该在账上，⛔ 不是一笔新支出 ⇒ 草稿金额不可确认（问一句）。
    ///   病例：验证 dev g-de-03「Ich habe 18 € für den Rückerstattungsschutz bezahlt, das war ein Versehen」（v26 起是可确认的 18 EUR）；
    ///   同族「…, c'était une erreur」「…, foi engano」「…, fue un error」「…, that was a mistake」「…，记错了」。
    ///   ⚠️ 只收**回指的系词句**与「记错 / 多记」这类说记账本身出错的词；⛔ 不收句中的「by mistake / par erreur / aus Versehen」状语
    ///   （「bought the wrong size by mistake, £30」是一笔真支出）。
    static let mistakenEntryPatterns: [String] = [
        #"(?:^|[,;:.!?]\s*|\b(?:and|but|oh)\s+)(?:that|it|this)\s+(?:was|is)\s+(?:a\s+|my\s+|an\s+)?(?:mistake|error|typo|accident)\b|\bmy\s+(?:mistake|bad)\b|\b(?:logged|added|entered|put|recorded)\s+(?:it|that|this)\s+(?:in\s+)?(?:by\s+mistake|in\s+error|twice)\b"#,
        #"\bc['’](?:est|[ée]tait)\s+(?:une\s+)?(?:erreur|bourde)\b|\bje\s+me\s+suis\s+tromp[ée]e?\b|\berreur\s+de\s+ma\s+part\b"#,
        #"\b(?:das|es)\s+war\s+(?:ein\s+|mein\s+)?(?:versehen|fehler|irrtum)\b|\bich\s+hab(?:e)?\s+mich\s+(?:vertan|vertippt|geirrt)\b|\bmein\s+fehler\b"#,
        #"\b(?:fue|era|es)\s+(?:un\s+)?(?:error|equivocaci[óo]n)\b|\bme\s+equivoqu[ée]\b|\bme\s+he\s+equivocado\b|\berror\s+m[íi]o\b"#,
        #"\bfoi\s+(?:um\s+)?(?:engano|erro)\b|\benganei-me\b|\bme\s+enganei\b|\berro\s+meu\b"#,
        #"记错了|记多了|多记了|记重了|重复记了|误记|记混了|是误录|录错了"#,
    ]

    /// 明确日期片段只负责隔离非金额数字，不推断年份、日月顺序或日期值。
    /// 带歧义的裸小数只在句首且后接内容、时间介词后或带末尾点时算日期候选；£8.10 仍是钱。
    static let absoluteDatePatterns: [String] = {
        let months = (AssistantDeltaSchema.monthNames + ["may", "mai", "mayo", "maio", "jan", "feb", "mar", "apr", "jun", "jul", "aug", "sep", "sept", "oct", "nov", "dec"])
            .sorted { $0.count > $1.count }.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")
        let d = #"(?:0?[1-9]|[12][0-9]|3[01])"#
        let m = #"(?:0?[1-9]|1[0-2])"#
        return [
            #"(?<![0-9])(?:[0-9]{4}\s*年\s*)?"# + m + #"\s*月\s*"# + d + #"\s*(?:日|号)"#,
            #"(?<![0-9])"# + d + #"\s*号(?!线|店|楼|房|门|口|桌|位|车|公路)"#,
            #"\bon\s+(?:the\s+)?"# + d + #"(?:st|nd|rd|th)\b"#,
            #"(?<![\p{L}\p{N}])"# + d + #"(?:st|nd|rd|th|er|ère|e|ème|º|ª)?\.?\s+(?:(?:of|de)\s+)?(?:"# + months + #")\b(?:\s+[0-9]{4})?"#,
            #"\b(?:"# + months + #")\.?\s+"# + d + #"(?:st|nd|rd|th)?\b(?:,?\s+[0-9]{4})?"#,
            #"\b(?:le|am|el(?:\s+d[ií]a)?|no\s+dia|dia)\s+"# + d + #"\.?(?![0-9.,])(?=\s*(?:$|[;!?。；！？]|,(?![0-9])|[\p{L}]))"#,
            #"(?<![\p{L}\p{N}£$€¥￥.,])(?:[0-9]{4}[-/])?"# + d + #"/"# + d + #"(?:/[0-9]{2,4})?(?![0-9])"#,
            // 句首 d.m：带尾点（「1.2. Kaffee」）照旧是日期；不带尾点时，只有后面隔着空白跟字、且句里另有一个数时才算日期
            //（「08.10 Boots 7.99」「9.12 买菜 73」）。v30（2026-10-31）：原写法把句里唯一那个数（「1.2k on flights」
            //「12.5 lunch」「4.5 coffee」）也当成日期 ⇒ 整句拒成「请到表单选日期」。
            #"^\s*"# + d + #"\."# + m + #"(?:\.(?=\s*[\p{L}])|(?=\s+[\p{L}][^\n]*?[0-9]))"#,
            #"\b(?:on|am|auf\s+den|le|el|no\s+dia|em)\s+"# + d + #"\."# + m + #"\.?(?![0-9])"#,
            #"(?<![\p{L}\p{N}£$€¥￥.,])"# + d + #"\."# + m + #"\.(?![0-9])"#,
            #"(?<![0-9])[0-9]{4}-"# + m + #"-"# + d + #"(?![0-9])"#,
        ]
    }()

    /// 节日日期要求时间状语或命名日子；on Christmas presents 的消费对象不能变成日期。
    static let holidayDateRegexes: [NSRegularExpression] = {
        let holidays = #"(?:black friday|cyber monday|boxing day|christmas(?: eve| day)?|xmas|easter|new year['’]?s?(?: eve| day)?|halloween|no[ëe]l|weihnachten|heiligabend|navidad|nochebuena|natal|v[ée]spera de natal)"#
        let patterns = [
            #"(?:国庆|春节|元旦|中秋|圣诞|除夕|端午|清明)(?:那几天|那天|当天|期间|假期|前后|的时候)"#,
            #"\b(?:from|during|over|around|since|before|after|at|in)\s+(?:the\s+)?"# + holidays + #"\b"#,
            #"(?:^\s*|\bon\s+(?:the\s+)?)(?:boxing day|christmas eve|christmas day|new year['’]?s? eve|new year['’]?s? day)\b"#,
            // 裸节日名在 on 后只有到标点/句尾才是有界日期，不能吞掉 presents 等消费对象。
            #"\bon\s+(?:the\s+)?"# + holidays + #"(?=\s*(?:[.,;!?]|$))"#,
            #"\b(?:le\s+jour\s+de|am|an|el\s+d[íi]a\s+de|no\s+dia\s+de)\s+"# + holidays + #"\b"#,
        ]
        return patterns.compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }
    }()

    static let absoluteDateRegexes: [NSRegularExpression] = absoluteDatePatterns.compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }

    static func absoluteDateRanges(in text: String) -> [NSRange] {
        let all = NSRange(text.startIndex..., in: text)
        return (absoluteDateRegexes + holidayDateRegexes).flatMap { $0.matches(in: text, range: all).map(\.range) }
    }

    static let dateEditChangeWords = ["改到", "改成", "改为", "挪到", "移到", "其实是", "实际是", "应该是", "change", "move", "shift", "correct", "should be", "was actually", "actually on", "déplace", "deplace", "corrige", "devrait", "verschieb", "verschiebe", "ändern", "aendern", "eigentlich", "mueve", "cambia", "debería", "deberia", "na verdade", "muda", "altera", "devia"]

    /// 改某一笔的日期只能去详情表单；这不是改金额，也不是批量改分类。
    static func dateEditRequest(_ text: String) -> Bool {
        let namesDateField = ["日期", "date", "datum", "fecha", "data"].contains { occursAsWord($0, in: text) }
        guard !absoluteDateRanges(in: text).isEmpty || namesDateField else { return false }
        let changes = dateEditChangeWords
        if !namesDateField, !LedgerEditRules.mentionsSingularDeictic(text),
           monthPeriodOwnsDateTarget(text, changes: changes) { return false }
        return changes.contains { occursAsWord($0, in: text) }
    }

    /// 已发生费用的目的补语不是设置命令；只认金额/完成付款谓词在前、to + 改动词 + 账期目标在后的局部关系。
    /// 这只决定路由，付款人、未付款、未来日期等草稿守卫仍读取完整原句。
    static func monthPeriodChangeIsExpensePurpose(_ text: String) -> Bool {
        let normalized = spacedNormalize(text)
        let money = incomeMoneySpans(in: normalized)
        guard money.count == 1, !paymentStatusIsDenied(normalized) else { return false }
        let markers = AssistantCapabilityMatcher.table.first { $0.key == "monthPeriodSet" }?.markers ?? []
        let topics = markers.filter { !$0.contains(".*") }.flatMap { wordRanges(of: spacedNormalize($0), in: normalized) }
        let verbs = dateEditChangeWords.flatMap { wordRanges(of: spacedNormalize($0), in: normalized) }
        guard verbs.count == 1 else { return false }
        for verb in verbs {
            let prefix = String(normalized[..<verb.lowerBound])
            let local = clauses(in: prefix).last ?? prefix
            guard AssistantRouterRules.icuHit(#"\bto\s*$"#, local),
                  AssistantRouterRules.icuHit(paymentPredicatePattern, local),
                  incomeMoneySpans(in: local).count == 1,
                  NSMaxRange(money[0].range) <= (prefix as NSString).length else { continue }
            if topics.contains(where: { topic in
                guard verb.upperBound <= topic.lowerBound else { return false }
                let gap = String(normalized[verb.upperBound..<topic.lowerBound])
                return AssistantRouterRules.icuHit(#"^(?:\s|the\b|my\b|our\b)*$"#, gap)
            }) { return true }
        }
        return false
    }

    /// 设置话题只有在目标位置且没有独立账本行目标时，才拥有这个日期。
    static func monthPeriodOwnsDateTarget(_ text: String, changes: [String] = LedgerSentenceRules.dateEditChangeWords) -> Bool {
        guard !LedgerEditRules.mentionsSingularDeictic(text),
              !["日期", "date", "datum", "fecha", "data"].contains(where: { occursAsWord($0, in: text) }),
              !monthPeriodChangeIsExpensePurpose(text) else { return false }
        let normalized = spacedNormalize(text)
        let markers = AssistantCapabilityMatcher.table.first { $0.key == "monthPeriodSet" }?.markers ?? []
        let topics = markers.filter { !$0.contains(".*") }.flatMap { marker -> [Range<String.Index>] in
            let ranges = wordRanges(of: spacedNormalize(marker), in: normalized)
            guard ["周期改", "周期从"].contains(marker) else { return ranges }
            // 裸“周期”是注册的设置缩写，不能截取开放名词短语（清洁周期等）的后半。
            // 只消耗封闭请求语法；不列举其他领域名词、人名或地点。
            return ranges.filter { range in
                let prefix = String(normalized[..<range.lowerBound])
                return AssistantRouterRules.icuHit(#"^(?:(?:请|麻烦|帮我|给我|我想|我要|我的|现在|先|不要|别|不用|不必|不想|把|将)|\s)*$"#, prefix)
            }
        }
        guard !topics.isEmpty else { return false }
        let entryTargets = LedgerEditRules.ledgerNouns.flatMap { wordRanges(of: spacedNormalize($0), in: normalized) }
        if entryTargets.contains(where: { entry in !topics.contains { $0.lowerBound <= entry.lowerBound && $0.upperBound >= entry.upperBound } }) { return false }
        let verbs = changes.flatMap { wordRanges(of: spacedNormalize($0), in: normalized) }
        return topics.contains { topic in
            verbs.contains { verb in
                if topic.upperBound <= verb.lowerBound {
                    let gap = String(normalized[topic.upperBound..<verb.lowerBound])
                    return AssistantRouterRules.icuHit(#"^[\s的日]*$"#, gap)
                }
                // 注册的“周期改”等目标+动作缩写与完整“改为”共享动作字符，仍有非空目标名。
                if topic.lowerBound < verb.lowerBound, topic.upperBound > verb.lowerBound,
                   topic.upperBound <= verb.upperBound { return true }
                guard verb.upperBound <= topic.lowerBound else { return false }
                let gap = String(normalized[verb.upperBound..<topic.lowerBound])
                return AssistantRouterRules.icuHit(#"^(?:\s|the\b|my\b|our\b|le\b|la\b|mon\b|ma\b|notre\b|der\b|die\b|den\b|meinen?\b|el\b|mi\b|o\b|a\b|meu\b|minha\b)*$"#, gap)
            }
        }
    }

    // MARK: 4.2 相对日期
    //
    // ⭐⭐ **覆盖范围的裁定（2026-08-18 R-F，写下来免得下一轮反复问）**：
    //  ✅ 收：今天 / 昨天 / 前天 / 大前天、「N 天前」（1–60）、
    //        「上周五」与「周五」两族（中文的周 X·星期 X·礼拜 X，英文的 monday…sunday 全名）。
    //  ⛔ 不收 **绝对日期**（「3 月 5 日」/「March 5」/「05/03」）。三条理由：
    //     ① 年份没人说 —— 猜今年就会在 1 月把去年 12 月的账记到未来；
    //     ② `05/03` 在英国是 3 月 5 日、在美国是 5 月 3 日，而这个 App 的目标市场
    //        恰恰横跨两种写法；
    //     ③ 记错日期的账**会从用户天天看的那个数里整条消失**（账单周期口径），
    //        而它在列表里长得完全正常 —— 这是本仓最不该有的失败形态。
    //     → 绝对日期的措辞入口现落 `.unsupportedDate`，明确请到表单选择，不把它默记今天。
    //       `dayPrior` 保留只表达相对日期的值域；`absoluteDateRanges` 隔离日期里的非钱数字。
    //  ⛔ 不收 **未来**（明天 / next friday）→ 一次明确拒绝（`.futureDate`）。
    //  ⛔ 不收英文星期的**三字母缩写**（mon/tue/…）：`Monzo`（英国银行）里夹着 `mon`、
    //     `Sunglass Hut` 里夹着 `sun`、`Satsuma` 里夹着 `sat` —— 归一化删空格之后
    //     它们与真店名无从分辨，而认错的后果是把一笔账记到几天前。
    //     ⚠️ 2026-09-20 订正：这三例**即使过了词边界也仍然不收** —— `Monzo` 里的 `mon`
    //     右边贴着 `z` 确实破边界，但「Mon 20」这种写法本身就与店名无从分辨；
    //     词边界只解决「夹在长词里」那一半，⛔ 别把它读成「缩写现在可以收了」。
    //  ⭐⭐ **两支匹配都过词边界**（固定档② / 星期族③，2026-09-20 起同构）：
    //     判据是 `LedgerWordBoundary.strict`（全 App 唯一那一份），中日韩词自动豁免。
    //     它挡的是**另一半**病例 —— 日期词夹在一个真店名里（`ayer` ⊂ `Sayers`、
    //     `hier` ⊂ `cashier`）。⛔ 别再往回退成裸 `contains`：碑在 `dayPrior` ② 上。

    /// 中文星期词 → `Calendar` 的 weekday（1 = 周日 … 7 = 周六）。
    /// ⚠️ 前缀三种写法（周 / 星期 / 礼拜）× 两种「天」的说法，全部展开成字面量 ——
    /// ⛔ 别改成拼接：拼出来的表读者一眼看不出它到底认不认「星期天」。
    static let weekdayWords: [(word: String, weekday: Int)] = [
        ("星期一", 2), ("星期二", 3), ("星期三", 4), ("星期四", 5), ("星期五", 6),
        ("星期六", 7), ("星期日", 1), ("星期天", 1),
        ("礼拜一", 2), ("礼拜二", 3), ("礼拜三", 4), ("礼拜四", 5), ("礼拜五", 6),
        ("礼拜六", 7), ("礼拜日", 1), ("礼拜天", 1),
        ("周一", 2), ("周二", 3), ("周三", 4), ("周四", 5), ("周五", 6),
        ("周六", 7), ("周日", 1), ("周天", 1),
        // ⚠️ 英文只收全名（缩写的理由见上面那段碑）。
        ("monday", 2), ("tuesday", 3), ("wednesday", 4), ("thursday", 5),
        ("friday", 6), ("saturday", 7), ("sunday", 1),
    ] + AssistantLexiconL10n.weekdayPairs

    /// 「上」那一族的前缀：命中即 `.lastWeekday`（严格早于今天）。
    /// ⚠️ 四语里只有德语补得上（另外三门的「上」是**后缀**）—— 碑在
    /// `AssistantLexiconL10n.sLastWeekPrefixes`，代价与不修的理由都写在那儿。
    static let lastWeekPrefixes: [String] = AssistantLexiconL10n.merge(
        base: ["上", "上个", "上一个", "last", "this past", "past"],
        AssistantLexiconL10n.sLastWeekPrefixes)

    /// 固定档的日期词。⚠️ **有序**：长的排前面（「大前天」含着「前天」）。
    ///
    /// ⚠️⚠️ **这张表是四语恒常在场的**（`.all` 不看 App 当前语言，碑在 `LexiconBlock.all`）——
    /// 于是一个英国用户的店名会撞上西/法语的「昨天」。匹配侧的词边界守卫在 `dayPrior` ② 上，
    /// ⛔ 往这张表里加拉丁裸词之前先读那块碑（`ayer` ⊂ `Sayers`、`hier` ⊂ `cashier` 是实测病例）。
    static let fixedDayWords: [(word: String, day: LedgerSentenceDay)] = [
        ("大前天", .daysAgo(3)),
        ("前天", .daysAgo(2)),
        ("the day before yesterday", .daysAgo(2)),
        ("昨天", .daysAgo(1)), ("昨晚", .daysAgo(1)), ("昨儿", .daysAgo(1)),
        ("yesterday", .daysAgo(1)),
        // ⭐ 2026-09-06 审计批：「last night takeaway 18」实跑 day=today（语料 lb-en-date-last-night）。
        //    英文的「昨晚」对称中文那条「昨晚」。⛔ `yday` 仍然不收 —— ⚠️ **但原来那条理由已经
        //    不成立了**（2026-09-20 订正）：原写「`everyday` 尾巴里夹着它，而这张表按子串认」，
        //    ② 换成词边界之后 `everyday` 里那个 `yday` 左边贴着 `r`、`payday`（语料里真有，
        //    `le-en-income-payday`）里那个左边贴着 `a`，两个都不再命中。
        //    今天不收它的理由只剩一条：**没有实测证据说用户会这么打**（`audit-corpus` 里零例）。
        //    ⇒ 要加它得先有病例，⛔ 别拿那条已被自己修掉的理由当挡箭牌。
        ("last night", .daysAgo(1)),
        ("今天", .today), ("今儿", .today), ("今晚", .today), ("今早", .today), ("today", .today),
        ("tonight", .today), ("this morning", .today), ("this afternoon", .today),
        ("this evening", .today),
    ]
    // ⚠️ 四语（2026-08-19 R-Q）追加在后，**族内仍然长的在前**（下面 `fixedDayWords`
    //    自己再排一次序 —— 「avant-hier」必须先于「hier」被咬掉，同「大前天/前天」）。
    + AssistantLexiconL10n.sDayBeforeYesterday.all.map { ($0, LedgerSentenceDay.daysAgo(2)) }
    + AssistantLexiconL10n.sDayYesterday.all.map { ($0, LedgerSentenceDay.daysAgo(1)) }
    + AssistantLexiconL10n.sDayToday.all.map { ($0, LedgerSentenceDay.today) }

    /// 「N 天前」的两种写法。⚠️ 上限 60：再远的日子人不会用「天前」说
    /// （而一个被读成 3000 天前的账会静静躺在 2018 年）。
    static let maxDaysAgo = 60

    /// 一句话 → （哪一天、用户说了吗、**剪掉日期短语之后**的句子）。
    ///
    /// ⭐ 第三个返回值是本函数存在的另一半理由：「3 天前买咖啡花了 18」里的 `3`
    /// 必须在扫金额**之前**从句子里消失，否则它会变成第二个金额候选，
    /// 整句话落到 `.multipleAmounts` 被误拒。⛔ 别把这两步的顺序倒过来。
    static func dayPrior(_ utterance: String) -> (day: LedgerSentenceDay,
                                                  said: Bool,
                                                  remainder: String) {
        var text = utterance

        // ① 「N 天前 / N days ago」——先剪它，因为它带着一个数字。
        // ⚠️ 四语那四条（2026-08-19 R-Q）数字在词组**中间**（`il y a 3 jours`），
        //    形状与中英两条相反 —— 逐语言一条正则，碑在 `daysAgoPatterns`。
        for pattern in [#"(\d{1,3})\s*天前"#, #"(\d{1,3})\s*days?\s*ago"#]
            + AssistantLexiconL10n.daysAgoPatterns {
            guard let regex = try? NSRegularExpression(pattern: pattern,
                                                       options: [.caseInsensitive]) else { continue }
            let ns = text as NSString
            guard let m = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
                  m.numberOfRanges > 1,
                  let n = Int(ns.substring(with: m.range(at: 1))),
                  n >= 1, n <= maxDaysAgo else { continue }
            return (.daysAgo(n), true, ns.replacingCharacters(in: m.range, with: " "))
        }
        // ①b 中文数词的「三天前 / 十天前」（2026-09-06 审计批：语料 lb-zh-date-cjk-3daysago
        //    实跑 day=today —— 上面那条只认阿拉伯数码）。数词 → 数复用 `cjkNumber`（≤ 99，
        //    再由 `maxDaysAgo` 收口）。⚠️ 只收「天前」这一种尾巴，与数码那条严格对称。
        do {
            let cjkPattern = "([" + String(cjkDigitWords.map(\.word)) + "十]{1,3})\\s*天前"
            if let regex = try? NSRegularExpression(pattern: cjkPattern) {
                let ns = text as NSString
                if let m = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
                   m.numberOfRanges > 1,
                   let n = cjkNumber(ns.substring(with: m.range(at: 1))),
                   n >= 1, n <= maxDaysAgo {
                    return (.daysAgo(n), true, ns.replacingCharacters(in: m.range, with: " "))
                }
            }
        }

        // ② 固定档（今天 / 昨天 / 前天 / 大前天）。
        //
        // ⛔⛔ **这一支必须过词边界，⛔ 别退回裸 `text.range(of:)`**（2026-09-20 修）。
        //    放大它的第二个条件：这张表里的**四语词恒常在场** —— `AssistantLexiconL10n`
        //    的 `.all` 不看 App 当前语言（碑在 `LexiconBlock.all`），于是一个英国用户
        //    打出来的店名会撞上西/法语的「昨天」：
        //      · `ayer` ⊂ `Sayers` / `Bayer` / `player` / `layer`；
        //      · `hier` ⊂ `cashier` / `Thierry` / `hierarchy`；
        //      · `hoy`（es，今天）⊂ `Hoyts`。
        //    本机实测（`git archive HEAD` 隔出修前树，两侧各编一份同源探针直读本函数）：
        //    「cashier 20」「Sayers 3.20」「Bayer 15」「Mayer Deli 22」「Thierry 40」
        //    「layer cake 8」「player one 15」「hierarchy course 99」**八句修前全落 `daysAgo:1`**、
        //    「Hoyts 12」修前落 `today` —— 而**这九句的 `daySaid` 都是 true**。
        //    ⚠️ 同族还有不靠四语词表的英文两句：「Yesterdays Bar 30」修前 `daysAgo:1`、
        //    「Todays Bakery 12」修前 `said=true`。
        //    ⛔ 别把「hier 12」「ayer 20」这种**独立成词**的句子算进病例：它们修前修后都对
        //    （`daysAgo:1` / `said=true`），这一族的召回一条没丢。
        //    ⇒ 草稿卡上那个「这是默认日期」的标记（当年是「你没说日期，按今天记」，助手页今天是
        //    「（默认）」）**不再印**，用户看不出日期是编的；
        //    一笔记错日期的账会从账单周期合计里整条消失，而它在列表里长得完全正常 ——
        //    正是 §4.2 那块碑把「不收绝对日期」的理由③写成「本仓最不该有的失败形态」的那一种。
        //
        // ⭐ 判据与下面③星期族**同一条**（`LedgerWordBoundary.strict`，全 App 唯一那一份），
        //    ⛔ 别各写一套 —— 两支不同构正是这个缺陷能活下来的原因。
        // ⚠️ 这里要的是**位置**、不只是「出现过吗」⇒ 走 `wordRanges` 而**不是** `occursAsWord`：
        //    「Thierry paid hier 20」里第一个 `hier` 夹在 `Thierry` 里，只拿 Bool 当守卫
        //    （③ 今天的写法）会把 `Thierry` 咬掉一截 —— `occursAsWord` 答 true，而
        //    `range(of:)` 指向的是**另一处**。⇒ ③ 同批一并换成 `wordRanges`（见下）。
        // ⚠️ **中文档自动分开对待**：`wordRanges` 对非拉丁 token「出现即算」（同
        //    `occursAsWord` 的让步）——「昨天32」「今儿」照旧命中，汉字之间本来就没有
        //    词边界可言。⛔ 别给中文档补拉丁词边界，那会把「昨天星巴克 32」整条废掉。
        // ⚠️ 收紧的代价写在明处：`ayer20` / `hoy20` 这种**拉丁词直接贴着数字**的写法
        //    今天读不出日期了（`.strict` 把数字也算破边界）。⭐ 接受它的理由是失败方向 ——
        //    落点是「按今天记 + 卡上明写你没说日期」，用户看得见、一个日历点一下就改好；
        //    而反过来那一侧是**静默**记错日期。⛔ 别为了这一档去改成 `.latinLetters`：
        //    那会让③两支再次不同构。
        for entry in fixedDayWords {
            guard let range = wordRanges(of: entry.word, in: text,
                                         caseInsensitive: true).first else { continue }
            text.replaceSubrange(range, with: " ")
            return (entry.day, true, text)
        }

        // ③ 星期那一族。长词优先（「星期日」含着「星期」的其余写法互不包含，
        //    但英文的 `sunday` 与 `saturday` 不能被短的先咬走 —— 这里全是全名，天然安全）。
        // ⚠️ 英文全名要过词边界：`Sundayland` 这种店名不该被认成星期日。
        //    ⭐ 2026-09-20：判据从「`range(of:)` 取首处 + `occursAsWord` 当布尔守卫」换成
        //    `wordRanges` 直接取**第一处词边界命中**（与②同一份实现）。原写法在
        //    「首处不过边界、后面另有一处过边界」时会剪错那一段（且 `head` / `isLast` 跟着算错）；
        //    两处都不过边界时两种写法都 `continue`，⇒ 既有语料零行为改动。
        for entry in weekdayWords.sorted(by: { $0.word.count > $1.word.count }) {
            guard let range = wordRanges(of: entry.word, in: text,
                                         caseInsensitive: true).first else { continue }
            let head = String(text[text.startIndex..<range.lowerBound])
            let normalizedHead = AssistantRouterRules.normalize(head)
            let isLast = lastWeekPrefixes.contains {
                normalizedHead.hasSuffix(AssistantRouterRules.normalize($0))
            }
            // ⭐ 2026-09-06 审计批（multiturn §3-①）：判定 `isLast` 的那个「上 / last」前缀要
            //    **一并从 remainder 里剪掉**。此前只剪星期词，剩下的「上」/「last」被
            //    `AssistantThreadRules.draftPatch` 的残余闸看成「还有别的内容」⇒ 空补丁 ⇒
            //    `.fresh` ⇒ 路由域外（「上周五的」/「it was last friday」四句实跑全部顶回）。
            //    记账链路这半的 remainder 只喂 `amountTokens` / `sessionCountPrior`，
            //    剪掉一个不含数字的前缀零行为改动。
            //    ⚠️ 前缀在 `head`（原文的一段拷贝）里按**字符偏移**回到 `text`——两个串
            //    的 index ⛔ 不能互用（同 `loanCounterparty` 那条桥接串的碑）。
            //    ⚠️ 前缀与星期词之间只许隔空白（「last Tuesday's friday」这种不剪前缀）。
            var cutRange = range
            if isLast {
                for prefix in lastWeekPrefixes.sorted(by: { $0.count > $1.count })
                where normalizedHead.hasSuffix(AssistantRouterRules.normalize(prefix)) {
                    guard let found = head.range(of: prefix, options: [.caseInsensitive, .backwards]),
                          head[found.upperBound...].allSatisfy(\.isWhitespace) else { continue }
                    let offset = head.distance(from: head.startIndex, to: found.lowerBound)
                    cutRange = text.index(text.startIndex, offsetBy: offset)..<range.upperBound
                    break
                }
            }
            text.replaceSubrange(cutRange, with: " ")
            return (isLast ? .lastWeekday(entry.weekday) : .recentWeekday(entry.weekday),
                    true, text)
        }

        // ④ ⭐ 绝对日期**剪掉不读**（2026-09-07）：「March 5 Tesco 12.40」「Tesco 12.40 on 3rd Sept」——
        //    上面那块碑裁定 ⛔ 不收绝对日期，落点是「按今天记 + 卡上明写你没说日期」；但日期里那个数此前
        //    留在句子里、被扫成第二个金额 ⇒ 整句 `.multipleAmounts` 误拒（语料 le-en-absdate-* 两句实跑）。
        //    ⇒ 只剪它的**形状**，day 仍 today、said 仍 false（与碑一致）。中文的「3月5号」早由量词表
        //    （月 / 日 / 号）挡掉，这里只补英文半边。⚠️ `may / mar / sep` 那一族只在带序数后缀或 `of`
        //    时才算（「paid 12 may be more」里的 may 不是五月 —— 与 `LedgerQueryRules.ambiguousMonthWords`
        //    同一条）；月名走整词边界。
        do {
            let full = LedgerQueryRules.latinMonthWords.joined(separator: "|")
            let short = LedgerQueryRules.ambiguousMonthWords.joined(separator: "|")
            let patterns = [
                #"(?i)(?<![a-z])(?:"# + full + "|" + short + #")\.?\s+\d{1,2}(?:st|nd|rd|th)?(?![\d.,:/a-z])"#,
                #"(?i)(?<![\d.,])\d{1,2}(?:st|nd|rd|th)?\s+(?:of\s+)?(?:"# + full + #")(?![a-z])"#,
                #"(?i)(?<![\d.,])\d{1,2}(?:(?:st|nd|rd|th)\s+(?:of\s+)?|\s+of\s+)(?:"# + short + #")(?![a-z])"#,
                #"(?i)(?<![\d.,])\d{1,2}(?:st|nd|rd|th)(?![a-z])"#,
            ]
            let ns = text as NSString
            for pattern in patterns {
                guard let regex = try? NSRegularExpression(pattern: pattern),
                      let m = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { continue }
                return (.today, false, ns.replacingCharacters(in: m.range, with: " "))
            }
        }
        return (.today, false, utterance)
    }

    /// 档位 → 真正的那一天。⚠️ `today` 必须由调用方传（⛔ 别在这里读 `Date()` ——
    /// 那会让单测与评测台的期望值随日子漂）。
    ///
    /// ⚠️ **保留时分秒**（照手动表单 `date = Date()` 的既有姿势）：折到零点会让
    /// 「今天刚记的那一笔」排在今天所有账的最前面，与列表的时间序不一致。
    static func date(for day: LedgerSentenceDay,
                     today: Date,
                     calendar: Calendar = .current) -> Date {
        switch day {
        case .today:
            return today
        case .daysAgo(let n):
            return calendar.date(byAdding: .day, value: -n, to: today) ?? today
        case .lastWeekday(let w):
            return stepBack(to: w, from: today, calendar: calendar, offsets: 1...7)
        case .recentWeekday(let w):
            return stepBack(to: w, from: today, calendar: calendar, offsets: 0...6)
        }
    }

    private static func stepBack(to weekday: Int, from today: Date,
                                 calendar: Calendar, offsets: ClosedRange<Int>) -> Date {
        for back in offsets {
            guard let candidate = calendar.date(byAdding: .day, value: -back, to: today) else {
                continue
            }
            if calendar.component(.weekday, from: candidate) == weekday { return candidate }
        }
        return today
    }

    // MARK: 4.3 金额（⭐ 全部代码侧，模型一个字都不给）

    /// 数字**后面**紧跟着它就不是钱的字：量词、日期单位、时间单位。
    /// ⚠️ 「块 / 元 / 镑」刻意不在这里 —— 那几个恰恰是钱的记号。
    ///
    /// ⭐ **英文半边 §7-62（2026-08-19 R-Y）补上**：原来英文一个词都没有，
    /// 「Costa 3 people 24」扫出两个金额 token ⇒ `.multipleAmounts` 被误拒。
    /// ⚠️ 拉丁量词必须过词边界（`quantifierHit`，口径照 `startsWithCurrencyWord`：
    /// 只有 ASCII 字母破边界）——否则 `night` 会吃掉 `nightclub`、`times` 吃掉
    /// `timesheets`，误伤方向是**静默吞金额**（§7-60 那一族），比要挡的误拒贵一档。
    /// ⚠️ 中文半边同批只收「星期 / 礼拜 / 小时」：**「天 / 晚 / 周」刻意不收** ——
    /// 天猫、晚饭、周黑鸭都以它们开头，而中文量词没有词边界可用，收了就是
    /// 「花了 30 天猫上买的」整句丢金额。⛔ 别顺手补齐这三个。
    /// ⚠️ 容量/重量单位里 `ml`/`liquid ounces` 那一族仍刻意不收（multi-entry 存档
    /// 的裁定：`12ml` 更多是商品名的一部分，如 `Chanel 12ml`）。`kg`/`lbs` 收 ——
    /// 「2 kg 8」的形状里它们只当秤读。
    static let nonMoneySuffixes: [String] = AssistantLexiconL10n.merge(base: [
        "笔", "次", "个", "杯", "份", "件", "张", "人", "位", "瓶", "盒", "包", "袋", "斤", "只",
        "月", "日", "号", "年", "点", "时", "分", "秒", "岁", "%", "％",
        "星期", "礼拜", "小时",
        // —— 英文半边（§7-62）。全部小写：`tail` 进闸前已 lowercase。
        "people", "person", "persons", "times", "items", "item", "cups", "cup",
        "glasses", "bottles", "bottle", "boxes", "packs", "pack", "bags", "bag",
        "pieces", "piece", "pcs", "nights", "night", "days", "day",
        "weeks", "week", "months", "month", "years", "year",
        "hours", "hour", "minutes", "minute", "tickets", "ticket",
        "sessions", "session", "kg", "lbs", "visits", "visit", "parcels", "parcel", "calls", "call", "h",
        // 按摩服务的数量不是金额；back 在这里修饰服务部位，不是收回钱的方向。
        "massages", "massage", "back massages", "back massage",
        // ⭐ 2026-09-05 AI 接口审计批：计量与序号量词（「今天走了 10000 步」「walked 10000 steps」此前
        //    整句被读成一笔一万块）。⚠️ 「节」刻意不进（「一节课」是次数）；「米」不进（「小米 3000」的
        //    米在数字前面，但「3000 米」也罕见到不值得冒「10 米色沙发」那种误伤）。
        "步", "公里", "千米", "公斤", "度", "集", "层", "楼", "页", "章",
        // ⭐ B069 cc-09 第二稿（2026-10-13）：「毫升」= 英文半边早收的 `ml`（「3 盒牛奶 30，每盒 250 毫升」修前 250 被读成
        //    第二个金额 ⇒ 落 chips）。⚠️ 只收两个字的「毫升」：⛔ 裸「升」（「30 升级会员」）、⛔ 裸「克」（「30 克朗」）
        //    在数码这张表里不收 —— 中文数词那一半的 `cjkNumeralNonMoneySuffixes` 早有「升 / 克」，那边没有这个撞词。
        "毫升",
        "steps", "km", "miles", "degrees", "mins", "cm", "mm",
        "ounces", "oz", "litres", "liters", "ml", "grams", "gallons",
        // ⭐ 2026-09-06 审计批（第二个数被当金额那一族，语料 le-*-count-* / ls-en-split-3-ways）：
        //  · 「吃了 2 碗面 30 块」—— 「碗」不在表里 ⇒ 2 与 30 双双活成金额 ⇒ `.multipleAmounts` 误拒；
        //  · 「Split 3 ways with Tom, £90」——「ways」同上；「4 of us split it 80」——「of us」同上；
        //  · 「2 pints 9.40」——「pints」同上；「coffee at 3pm 4.50」——「pm」同上。
        //  ⚠️ 中文量词仍按裸前缀（汉字自带边界），拉丁词照旧过 `quantifierHit` 的词边界。
        //  ⛔ 「听」不收（「花了 30 听课」会把 30 吞掉）、「盘」不收（「盘子」）、英文 `round`
        //     不收（「20 round trip」）、`way` 不收（「paid 40 way more than…」）——
        //     这一族的失败方向是**静默吞金额**，比要挡的误拒贵一档，宁可少收。
        "碗", "串", "根", "颗", "粒", "条", "双", "套", "箱", "罐", "支", "本", "台", "部",
        "辆", "间", "千克",
        "ways", "of us", "pints", "pint", "bowls", "bowl", "slices", "slice", "pairs", "pair",
        "cans", "portions", "scoops", "shots", "am", "pm",
    ], AssistantLexiconL10n.sNonMoneySuffixes)

    /// ⭐ 量词表的**反向豁免**（2026-09-06 审计批）：数字后面跟着它时，即便某个量词单字
    /// 命中也照旧算钱。病例「随了 800 **份子**」——「份」在量词表里 ⇒ 800 被读成
    /// 「八百份」⇒ 一个金额 token 都扫不出来（语料 ls-zh-gift-suile-fenzi 实跑 amount=nil）。
    /// 判据与「币种全名压过量词单字」那条（`startsWithCurrencyWord`）同一个形状：**长的赢**。
    /// ⚠️ 只收「以量词单字开头、却整个是钱的说法」的词；⛔ 别拿它当第二张币种表。
    static let moneyTailOverrides: [String] = ["份子"]

    /// ⭐ **以量词 / 日期单位单字开头、却整个是另一个词的常用说法**（2026-09-07 盲写 dev 批）。
    /// 病例「猫粮又没了 淘宝189 日用哈」：「日」在量词表里（「5 日」是日期）⇒ 189 被读成「189 日」⇒ 整句
    /// 一个金额 token 都没有（实跑 amount=nil，路由那头 `hasShortLogShape` 也跟着落空）。中文量词按裸前缀认
    /// （汉字没有词边界，碑在 `quantifierHit`）⇒ 唯一的对策是**收更长更专的词**：这张表列的是「单位字 +
    /// 下一个字」凑成的**另一个词**，命中即不当量词。本机实跑同族（补之前全部丢金额）：「随礼 500 人情」
    /// 「淘宝 89 包邮」「AA 50 分摊」「买了 30 点心」。
    /// ⚠️ 收词标准：「N + 这个词」**不能**是「N 个某物 / N 年 / N 月」的说法 —— ⛔ 「年卡」（「3 年卡」是三年
    ///    的卡）、⛔ 「月卡 / 月租」（「3月卡费 200」「3 月租金」是三月的；本机实跑收「月卡」后「3月卡费 200」
    ///    落 `.multipleAmounts`）、⛔ 「年会」（「3 年会员」）、⛔ 「人均」（「3 人均 100」）、⛔ 「包包 / 包月」
    ///    （「3 包包子」「3 包月饼」）、⛔ 「笔记」（「这 3 笔记录」）、⛔ 「点了」（「3 点了个外卖」）、
    ///    ⛔ 「日本」（「5 日本来想去」）—— 每一个都会把一个真量词撬成金额（落成 `.multipleAmounts` 误拒或一笔
    ///    凭空的金额），这一族的失败方向比要救的「丢金额」贵一档。
    /// ⚠️ 与 `moneyTailOverrides` 分两张表：那张是「本身就是钱的说法」（份子），这张是「不是量词的别的词」。
    static let cjkUnitFalseFriends: [String] = [
        "日用", "日常", "日料", "日式", "月饼", "年费", "年货",
        "人情", "包邮", "分摊", "分期", "秒杀", "点心",
    ]

    /// ⭐ B069 cc-09（2026-10-13）：**单价 × 件数**的中文形状 ——「3 杯咖啡每杯 5 块」。
    /// 病灶：「3 杯」被量词表挡掉，只剩单价 5 ⇒ 草稿卡把单价当总价印出来（final-1.0 零模型快照
    /// `log-edge.zh` 的 `le-zh-unit-price` 实跑 amt=5.0）。英文同形「3 coffees at 3.20 each」两个数都在、落
    /// `.multipleAmounts`（在案裁定「单价 × 件数不算总价，照旧两笔被拒」，`docs/ai-audit-2026-09-06/fix-sentence.md`）。
    /// ⇒ 中文对齐：件数被下面这几个量词挡掉，**而且**「每（一）+ 同一个量词」后面**紧跟着一个钱样的数**
    ///   （那个数自己已经被读成金额候选）时，件数照旧留成一个候选 ⇒ 两个候选 ⇒ `.multipleAmounts`。
    ///   ⛔ 永远不印单价、也不替用户乘出 15（卡上金额都是用户说过的数）。判据整条在 `amountCandidates` 的收尾那一段。
    /// ⚠️ 2026-10-13 第二稿收窄（第一稿审查退回：只要句里有「每 X」就留件数，「每份送一杯饮料」「每杯都加了燕麦奶」
    ///    「每盒 250 毫升」这种「每 X」后面不是价钱的句子被拒成两个数、「2 个人吃饭每个 50」的人数被当件数）：
    ///    ① 「每 X」后面必须是钱 —— 跳过空白、币种符号与 `unitPriceLinkWords` 那几个系词之后，紧跟的那个数本身是金额候选；
    ///    ② 件数后面的量词再接「人 / 位」（「2 个人」）是人数，⛔ 不是件数（`unitPriceCountMeasure`）。
    /// ⚠️ 只收「每 X」读起来就是单价的**东西的量词**：⛔ 人 / 位（「每人 45」是 AA 人均 —— 那个数就是我那一份）、
    ///    ⛔ 时间与日期单位（每月 / 每天 / 每周 —— 那是周期）、⛔ 次 / 节 / 堂（次数量词，课时卡那一格自己读）一个不收；
    ///    「每个人」「每个月」的那个数前面紧挨的是「人 / 月」，不是「每个」，自然不算。
    static let unitPriceMeasureWords: [String] = [
        "公斤", "千克", "公里",
        "杯", "份", "件", "张", "瓶", "盒", "包", "袋", "斤", "只", "个",
        "碗", "串", "根", "颗", "粒", "条", "双", "套", "箱", "罐", "支", "本", "台", "部", "辆", "度",
    ]

    /// 「每 X」与价钱之间可以夹的系词（「每杯**都是** 5 块」「每杯**只要** 5 块」「每杯**大概** 5 块」）。
    /// ⚠️ 长的在前（「都是」先于「都」「是」）。⛔ 别收动词（「每份**送**一杯饮料」「每杯**都加了**燕麦奶」的
    ///    「每 X」后面不是价钱 —— 第二稿收窄要挡的正是它们）。
    static let unitPriceLinkWords: [String] = ["只要", "都是", "大概", "大约", "差不多", "都", "是", "要", "才", "约"]

    /// ⭐ 「3 coffees 9.60」件数启发式的守卫词：六语「每人 / 每个」的说法（读者 `mentionsUnitPrice`，按整词认；四语那一半在
    /// `AssistantLexiconL10n.sPerPersonMarkers`）。句里有其中一个 ⇒ 第二个数是单价（或每人那一份），⛔ 不是这一笔的总价 ⇒ 启发式不碰 ⇒
    /// 两个数（`.multipleAmounts`，问一句）。
    /// ⚠️ 2026-10-15 第七稿（N-A9，只做减法）：第三至六稿这张表同时是五语「同伴人数 + 每人单价 ⇒ 记每人那一份」豁免的第 ③ 样；
    ///    那条豁免（连同中文 cc-09 的人称 / 同伴名词支）已**整体移除** —— 靠词表认件数的豁免天生漏族（乘号「x4」、区间「2-3」、
    ///    classes、many、twice、中文「几个汉堡」…），相对 025c7141 会新开「问一句 → 记一个单价」的路。今天这张表只剩守卫这一个读者，
    ///    失败方向只有多问一句。「记每人那一份」登记为上架后 B097 候选（材料指针在
    ///    `docs/validation/release-followup-2026-10-11/assistant-fixes-r7/README.md`）。
    /// ⭐ v30（2026-10-31，U-5 reversed, main session 2026-10-31）：「per + 人」按族补齐（per guest / adult / child / kid / pax / diner /
    ///    attendee / participant；四语那一半同批进 `AssistantLexiconL10n.sPerPersonMarkers`）。
    static let perPersonMarkers: [String] = AssistantLexiconL10n.merge(base: [
        "each", "apiece", "per person", "per head", "a head", "a person", "each of us", "pp",
        "per guest", "per adult", "per child", "per kid", "per pax", "per diner", "per attendee", "per participant",
    ], AssistantLexiconL10n.sPerPersonMarkers)

    /// ⚠️⚠️ **2026-10-15 第七稿起休眠，2026-10-19 B097 ⑦ 接回一个读者**。下面这一组 —— `latinItemCountMeasures` / `latinCountNumberWords` /
    ///    `countNumberCompoundRegexes` / `isCountNumberWord` / `hasLatinItemCount`（四语词块 `AssistantLexiconL10n.sItemCountMeasures` /
    ///    `sCountNumberWords` / `countNumberCompoundPatterns`）—— 是第四至六稿给五语人数豁免加的那道挡：「句里另有一个**看不见的件数**
    ///    ⇒ 不认人数」。第七稿把豁免整体移除之后它挡的东西不在了；按主会话决定（N-A9）原样保留。
    ///    ⭐ B097 ⑦（单独立项、单独过零模型回放，证据 `docs/validation/release-followup-2026-10-11/round2-2026-10-18/assistant-1/`）：
    ///    它今天唯一的生产读者是 `hasUnitCountEvidence`（单价写法的 B 档：不贴着价钱的每人 / each 说法、at + 不带钱记号的小数）**加上**一个看不见的件数 ⇒ 草稿问一句
    ///    （「3 cups of coffee £3.20 each」）。方向**只会更保守**：判多 = 多问一句，判漏 = 04e0da2c 的落点。
    ///    ⛔ 别拿它当「认出件数 ⇒ 记每人那一份」的豁免（r3–r6 撤回的那条路），也⛔ 别把它接进「3 coffees 9.60」启发式去**放行**任何一句。
    ///
    /// 数**东西**的拉丁量词：件数被它吃掉（每个词都在 `nonMoneySuffixes` 里 ⇒ 那个数⛔ 不是金额候选；`itemCountMeasuresAreQuantifiers` 钉着子集关系）。
    /// 第五稿起含时间 / 次数量词（nights / days / hours / times / sessions …，四语 nuits / Nächte / noches / noites …）——
    /// each 照样能落在每晚 / 每天 / 每次上。⛔ 不收人数（people / persons / of us）、度量（kg / ml / km …）、钟点（am / pm）。
    static let latinItemCountMeasures: [String] = AssistantLexiconL10n.merge(base: [
        "cups", "cup", "glasses", "bottles", "bottle", "boxes", "packs", "pack", "bags", "bag",
        "pieces", "piece", "pcs", "items", "item", "tickets", "ticket", "pints", "pint",
        "bowls", "bowl", "slices", "slice", "pairs", "pair", "cans", "portions", "scoops", "shots",
        "nights", "night", "days", "day", "weeks", "week", "months", "month", "years", "year",
        "hours", "hour", "minutes", "minute", "mins", "times", "sessions", "session",
    ], AssistantLexiconL10n.sItemCountMeasures)

    /// 写成字的基数词（第七稿休眠、B097 ⑦ 接回成更保守的件数证据，碑在 `latinItemCountMeasures` 上）：英文 two…twenty、thirty…ninety、couple / dozen / dozens、
    /// hundred(s) / thousand(s)、说不准几个的 few / several；四语 2…20、整十、百 / 千 / 一打、说不准几个的数量词与西语 veinti- 单词在
    /// `AssistantLexiconL10n.sCountNumberWords`，德语连写复合数按词形（`AssistantLexiconL10n.countNumberCompoundPatterns`）。
    /// ⛔ 不收 one / a / an（与四语 un / une / ein / uno / um 一样也是冠词）、⛔ 不收 some 与不定冠词复数（几乎每句都有）、
    /// ⛔ 不收西葡 par（它是法语「par personne」的一半）；西语 once（十一）只在后面紧跟复数样的词时算（`hasLatinItemCount`）。
    static let latinCountNumberWords: [String] = AssistantLexiconL10n.merge(base: [
        "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "thirteen", "fourteen",
        "fifteen", "sixteen", "seventeen", "eighteen", "nineteen", "twenty", "thirty", "forty", "fifty", "sixty", "seventy",
        "eighty", "ninety", "couple", "dozen",
        "dozens", "hundred", "hundreds", "thousand", "thousands", "few", "several",
    ], AssistantLexiconL10n.sCountNumberWords)

    /// 德语连写复合数的词形判据（编译一次；碑在 `AssistantLexiconL10n.countNumberCompoundPatterns`）。读者同上（B097 ⑦ 接回，碑在 `latinItemCountMeasures` 上）。
    static let countNumberCompoundRegexes: [NSRegularExpression] =
        AssistantLexiconL10n.countNumberCompoundPatterns.compactMap { try? NSRegularExpression(pattern: $0) }

    /// 这个整词（已 lowercase、去掉标点）是不是一个写成字的件数：整词在 `latinCountNumberWords` 里、按「-」切开有一截在里面
    /// （twenty-four / vingt-deux；co-workers 切开两截都不是数词），或词形是德语连写复合数（zweiundzwanzig / einhundert）。
    /// 读者同上（B097 ⑦ 接回，碑在 `latinItemCountMeasures` 上）。
    static func isCountNumberWord(_ word: String) -> Bool {
        if latinCountNumberWords.contains(word) { return true }
        if word.split(separator: "-").contains(where: { latinCountNumberWords.contains(String($0)) }) { return true }
        let range = NSRange(location: 0, length: (word as NSString).length)
        return countNumberCompoundRegexes.contains { $0.firstMatch(in: word, range: range) != nil }
    }

    /// 句子里有没有一个**看不见的件数**（B097 ⑦ 起唯一读者 `hasUnitCountEvidence`，碑在 `latinItemCountMeasures` 上）：① 阿拉伯数码被 `latinItemCountMeasures` 吃掉
    /// （按 `quantifierHit` 的词边界，口径同金额那一半）；② 任何位置出现写成字的件数（`isCountNumberWord`）；③ 西语 once（十一）后面
    /// 紧跟一个复数样的词（≥ 4 个字母、以 s 结尾：「once cervezas」；英文 once a month / again / more 不是这种词）。
    /// ⚠️ 看得见的件数（「4 cervezas」的 4 本身就是一个金额候选）不归这里。
    static func hasLatinItemCount(_ text: String) -> Bool {
        let lowered = text.lowercased()
        let ns = lowered as NSString
        if let regex = try? NSRegularExpression(pattern: #"\d+"#) {
            for m in regex.matches(in: lowered, range: NSRange(location: 0, length: ns.length)) {
                let tail = ns.substring(from: m.range.location + m.range.length).trimmingCharacters(in: .whitespaces)
                if latinItemCountMeasures.contains(where: { quantifierHit($0, tail: tail) }) { return true }
            }
        }
        let words = spacedNormalize(text).split(separator: " ").map { $0.trimmingCharacters(in: .punctuationCharacters) }
        for (index, word) in words.enumerated() {
            if isCountNumberWord(word) { return true }
            if word == "once", index + 1 < words.count, words[index + 1].count >= 4, words[index + 1].hasSuffix("s") { return true }
        }
        return false
    }

    /// 仅供报价布尔读者的识别视图：字母之间的连字符与空白同义。
    /// 不改金额/商号原文或跨度；数字旁的减号、斜杠、乘号及报价操作符原样保留。
    static func unitPriceReadingText(_ text: String) -> String {
        spacedNormalize(text).icuReplacingOccurrences(of: #"(?<=[\p{L}])\p{Pd}(?=[\p{L}])"#, with: " ", options: .regularExpression)
    }

    /// 人均和每件报价共用词内连字符视图；同时保留原有带连字符词项的命中。
    static func mentionsPerPersonPrice(_ text: String) -> Bool {
        // ⚠️ 频度用法不是「每人」：each month / every week / jeweils am Monatsersten 说的是**多久一次**（v30 2026-10-31，
        //   `UnitPriceQuoteTests.noEvidenceKeepsTheAmount`）。先把这一截抹掉再认整词；「we each paid £20」「13 € jeweils」照旧算。
        func withoutFrequency(_ s: String) -> String {
            s.icuReplacingOccurrences(of: perPersonFrequencyPattern, with: " ", options: [.regularExpression, .caseInsensitive])
        }
        let original = withoutFrequency(spacedNormalize(text))
        let words = withoutFrequency(unitPriceReadingText(text))
        return perPersonMarkers.contains { occursAsWord($0, in: original) || occursAsWord($0, in: words) }
    }

    /// 「每人」整词里那几个同时是频度说法的写法（`mentionsPerPersonPrice` 先抹掉它们）：each / every + 日历单位，de jeweils + 时间介词。
    /// ⛔ 不收 each time / each visit（按次的价钱照旧问一句）。
    static let perPersonFrequencyPattern =
        #"\b(?:each|every)\s+(?:day|week|month|year|quarter|fortnight|morning|evening|night|weekend)s?\b|\bjeweils\s+(?:am|zum|im|um|ab|an|pro\s+(?:tag|woche|monat|jahr))\b"#

    /// 「3 coffees 9.60」启发式的守卫：句里有单价 / 每人的说法 ⇒ 第二个数是**单价**（或每人那一份），⛔ 不是总价 ⇒ 启发式不碰，
    /// 照旧两个数（问一句）。英文 each / apiece / per 与中文「每」是 2026-09-06 起就有的；
    /// ⭐ 第六稿（r5 审查 N-A8）补上**六语「每人」说法**（`perPersonMarkers`：chacun(e) / par personne / jeweils / pro Person /
    ///    cada uno(a) / por persona / cada um(a) / por pessoa / a head / a person / pp …）—— 之前这道只认英文 each / apiece / per 与「每」，
    ///    「6 tacos 3,50 € cada uno」「4 cocktails 7,50 € chacun」被启发式摘掉件数、「hotel 3 noches con 2 amigos 80,00 € cada una」被摘掉
    ///    同伴人数，025c7141 上记成 3.50 / 7.50 / 80（每样 / 每晚的价钱当这一笔的总价）。
    ///    第七稿（只做减法）保留这一刀：它只会让启发式**少**触发。
    /// ⚠️ 失败方向只有一个：守卫为真 ⇒ 启发式不碰 ⇒ 两个数（问一句），⛔ 不会凭它记出任何一个数。
    /// ⭐ B097 ⑦（N-A10，2026-10-19 assistant-1）：再补**贴着价钱的单价写法**（审查 N-A10 点名的那一批）——
    ///    「3 burgers £9.90pp」（pp 贴着数，整词判据看不见它）、「6 beers @ £4.50」「6 beers at £4.50」「4 cervezas a 3,50 €」「4 Bier à 3,50 €」
    ///    （价钱前的介词）、「6 beers £4.50 ea」「4 Cocktails 7,50 € pro Stück」「3 croissants 1,20 € la pièce」「80 € la noche」（每件 / 每晚）、
    ///    「£12/head」（斜杠单位）、es / pt 价钱后的裸 `cada`。改前这几种写法都让启发式摘掉件数、把单价记成总价（04e0da2c 零模型实跑
    ///    `docs/validation/release-followup-2026-10-11/round2-2026-10-18/assistant-1/` 的反例面）。判据各自的碑在 `quotesUnitPrice` 那一组上。
    static func mentionsUnitPrice(_ text: String) -> Bool {
        mentionsUnitPriceInText(text) || mentionsUnitPriceInText(unitPriceReadingText(text))
    }

    static func mentionsUnitPriceInText(_ text: String) -> Bool {
        if text.icuRange(of: #"\b(?:each|apiece|per)\b"#, options: [.regularExpression, .caseInsensitive]) != nil { return true }
        if text.contains("每") { return true }
        let spacedText = spacedNormalize(text)
        if mentionsPerPersonPrice(spacedText) { return true }
        return quotesPerItemPrice(text) || quotesSlashUnitPrice(text) || quotesEachAfterPrice(text)
            || quotesMarkedAtPrice(text) || quotesBareAtPrice(text) || quotesTrailingMultiplier(text)
    }

    /// ⭐ 审查修补第二遍（同日自查；审查独立反例面 unit-price 族修补后仍起支出卡的 8 句里的 6 句）—— 两种写法单价照样印上了卡（04e0da2c 起就这样）：
    ///  · **价钱后面贴着乘号件数**（「咖啡 4.2 镑 x3」「Cappuccino 3,20 € x4」「Café con leche 1,40 € x5」「Bica 0,90 € x4」）：x3 被读成
    ///    课时数、4.2 当这一笔的总价。⇒ 价钱（带钱记号或小数）后面紧跟 x / × + 件数 ⇒ A 档（问一句）。
    ///    ⚠️ 乘号在价钱**前面**的（「瑜伽课 ×2 300 块」「PT session ×2 £60」）是在案的「几节课一共多少」（W1-B 课时卡那一格），⛔ 不动；
    ///    「2 x 15」「4x4 tyres」本来就是两个数；
    ///    「3x3 rug £40」（尺寸，前面那个数不带钱记号也不是小数）⛔ 不算。
    ///  · **中文「每 + 东西的量词 + 钱」/「钱 + 一 + 东西的量词」、句里没说几件**（「啤酒每瓶 3 欧，喝了好几瓶」「苹果每斤 8 块」「300 一双」）：
    ///    cc-09 只在说了件数时把件数留成第二个数（「3 杯咖啡每杯 5 块」），没说件数就记那个单价。⇒ 与英文 A 档同一条（`quotesPerThingPriceCJK`）。
    ///    量词表就是 cc-09 那一张（`unitPriceMeasureWords`），⛔ 去掉「个」：「每个 50」「50 一个」可以是每人那一份（cc-09 的在案读法，NF-7
    ///    等用户一句话）——「买了好多包子，3 块钱一个」因此照旧记 3（README 如实记着；⭐ 第 4 轮修补：句里另有件数时问，碑在 `quotesPerThingPriceCJK`）；
    ///    表里没有时间单位（「保险 900 一个季度」是周期）。
    ///    「每 X」后面的数要是**金额候选本身**（cc-09 同一条：「每盒 250 毫升」的 250 不是钱 ⇒ 不算）。
    static let unitPriceTrailingMultiplierRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?<![\d.,])(?:[£$€¥￥]\s*\d+(?:[.,]\d+)?|\d+[.,]\d+(?:\s*"# + unitPriceMoneyPattern + #")?|\d+\s*"#
            + unitPriceMoneyPattern + #")\s*[x×✕*]\s*\d{1,3}(?![\d.,])"#,
        options: [.caseInsensitive])

    static func quotesTrailingMultiplier(_ text: String) -> Bool {
        guard let regex = unitPriceTrailingMultiplierRegex else { return false }
        let lowered = spacedNormalize(text)
        return regex.firstMatch(in: lowered, range: NSRange(location: 0, length: (lowered as NSString).length)) != nil
    }

    /// ⭐ 第三轮审查修补（审查证据目录 `docs/validation/release-followup-2026-10-11/round2-2026-10-18/assistant-1/review-fix-r3/named.md` 的 `rv-up1` 组，04e0da2c 起就记单价）：**计价的度量 / 时间单位**（只给 A 档的三种中文形状用，
    /// ⛔ 不进 cc-09 那张 `unitPriceMeasureWords` —— 那一张还管「件数留成第二个数」，时间单位进去会把「每月」类周期读成件数）：
    /// 「汽油每升 8 块，加满了」「停车每小时 10 块」「停车 10 块一小时」「苹果一斤 8 块」「酒店一晚 400」⇒ 记成 8 / 10 / 10 / 8 / 400（单价当总价）。
    /// ⇒ 三种形状一律 A 档（问一句）：「每 + 单位 + 钱」、「钱 + 一 + 单位」（单位后面是句末 / 标点 / 的）、「一 + 单位 + 钱」。
    /// ⚠️ 只收计价单位（升 / 小时 / 晚 / 公里 / 斤 …），⛔ 不收东西的量词的「一 + 量词 + 钱」（「一杯 30」= 就一杯，30 就是这一笔）；
    ///    ⛔ 不收 月 / 周 / 年 / 季度（周期）、次 / 节 / 堂（课时卡那一格自己读）；「停车 2 小时 20 块」（时长 + 总价）三种形状都不命中。
    static let unitPriceRateUnitsCJK: [String] = ["个小时", "小时", "钟头", "个钟", "节课", "堂课", "课时", "公升", "升", "晚", "夜", "公里", "千米", "公斤", "千克", "斤"]
        .sorted { $0.count > $1.count }

    /// 计价单位里同时是**课时卡次数**的那三格：价钱前面只在「每 / 每一 + 单位 + 钱」时当单价（读者 `rateUnitPrecedesPrice`）。
    static let sessionCountRateUnitsCJK: Set<String> = ["节课", "堂课", "课时"]

    /// 每人那一份的量词（「火锅 95 一位」「95 块一个人」「火锅一位 95」「一个人 95」）。⭐ v30（2026-10-31，U-5 reversed, main session 2026-10-31）：
    /// 用户决定「记每人那一份」先请求确认金额、不猜总价或个人份额 ——「人均 / 每人 / 每位 / 一人」早已整句问一句，「一位 / 一个人」同族。
    /// ⚠️ 只在**贴着价钱**时算（读者 `unitPricePerThingAfterRegex` 与 `perPersonClassifierPrecedesPrice`）：「和一位同事吃饭 120」
    ///    「一个人去看电影 45」里它们只是「一个人 / 独自」，⛔ 不问。⛔ 别并进 cc-09 那张 `unitPriceMeasureWords`（那一张还管件数，碑在它上面）。
    static let perPersonClassifiersCJK: [String] = ["个人", "位", "人"]

    /// 「钱 + 一 + 东西的量词」里价钱后面那一截（钱单位可省；量词表 = cc-09 那一张，第三轮起并上计价单位，v30 起并上每人量词 `perPersonClassifiersCJK`）。
    /// ⚠️ 量词后面要是句末 / 标点 / 「的」（「奶茶 15 一杯」「300 一双」「8 块一斤的苹果」）——后面紧跟名词的是件数（「星巴克 32 一杯拿铁」=
    ///    一杯拿铁 32，⛔ 不是每杯 32）；「95 一个人去的」同理不算。
    static let unitPricePerThingAfterRegex: NSRegularExpression? = {
        let measures = (unitPriceMeasureWords + unitPriceRateUnitsCJK + perPersonClassifiersCJK)
            .sorted { $0.count > $1.count }.joined(separator: "|")
        return try? NSRegularExpression(pattern: #"^\s*(?:块钱|块|元|欧元|欧|镑|美元|日元|泰铢|刀|€|£|\$)?\s*钱?\s*一\s*(?:"# + measures
            + #")(?=\s*(?:$|[，。！？；,.!?、）)]|的))"#)
    }()

    /// 「钱 + 一个」那一截（价钱后面：可选钱单位 + 一个）。读者 `quotesPerThingPriceCJK`（第 4 轮修补）。
    static let cjkPerOneTailRegex = try! NSRegularExpression(
        pattern: #"^\s*(?:块钱|块|元|欧元|欧|镑|美元|日元|泰铢|刀|€|£|\$)?\s*钱?\s*一\s*个"#)
    /// 句里（`excluding` 那一段之外）有没有一个**件数**：数 / 数词 + 个 / 打 / 只 / 俩 / 仨（「买了 6 个」「一打」「好几个」「俩」）。
    static let cjkItemCountRegex = try! NSRegularExpression(
        pattern: #"(?:(?<![0-9.,])[0-9]{1,3}\s*(?:个|打|只)|[一二两三四五六七八九十几]+\s*(?:个|打|只)|俩|仨)"#)
    static func cjkItemCountOutside(_ text: String, excluding: NSRange) -> Bool {
        let ns = text as NSString
        for m in cjkItemCountRegex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        where NSIntersectionRange(m.range, excluding).length == 0 {
            return true
        }
        return false
    }

    /// 中文「每 + 东西的量词 + 钱」/「钱 + 一 + 东西的量词」（碑见上）。⚠️ 只在 `quotesUnitPrice` 读（⛔ 不进 `mentionsUnitPrice` ——
    /// 那一个被 `amountCandidates` 调，这一个又要读金额候选，绕回去就是死循环；「每」字句 `mentionsUnitPrice` 本来就为真）。
    static func quotesPerThingPriceCJK(_ text: String) -> Bool {
        guard text.contains("每") || text.contains("一"), let after = unitPricePerThingAfterRegex else { return false }
        let ns = text as NSString
        for candidate in amountCandidates(in: text) where !candidate.token.isEmpty {
            var from = 0
            while from < ns.length {
                let r = ns.range(of: candidate.token, options: [], range: NSRange(location: from, length: ns.length - from))
                guard r.location != NSNotFound else { break }
                from = r.location + r.length
                // 整个数：前后不贴着别的数字（「15」里的「5」不算）。
                if r.location > 0, let c = ns.substring(with: NSRange(location: r.location - 1, length: 1)).first,
                   c.isNumber || c == "." || c == "," { continue }
                if from < ns.length, let c = ns.substring(with: NSRange(location: from, length: 1)).first, c.isNumber { continue }
                if eachMeasurePrecedingPrice(at: r.location, in: ns) != nil { return true }
                if rateUnitPrecedesPrice(at: r.location, in: ns) { return true }
                if perPersonClassifierPrecedesPrice(at: r.location, in: ns) { return true }
                let tail = ns.substring(from: from)
                if after.firstMatch(in: tail, range: NSRange(location: 0, length: (tail as NSString).length)) != nil { return true }
                // ⭐ 第 4 轮修补（审查 major ⑦）：「钱 + 一个」**而且**句里另有一个件数（「苹果 5 块一个，买了 6 个」「鸡蛋 1 块钱一个买了一打」
                //   「6 个包子，3 块一个」）⇒ 那个钱是单价 ⇒ 问一句。光杆「包子 3 块一个」（没说几个）照旧记 3 —— 「个」那一格是 cc-09 的
                //   「每人那一份」读法（NF-7 / NF-21 等用户一句话），碑在 `quotesPerThingPriceCJK` 上面。
                if let perOne = cjkPerOneTailRegex.firstMatch(in: tail, range: NSRange(location: 0, length: (tail as NSString).length)),
                   cjkItemCountOutside(text, excluding: NSRange(location: r.location, length: (from - r.location) + perOne.range.length)) {
                    return true
                }
            }
        }
        return false
    }

    // MARK: 4.3a 单价写法（B097 ⑦ / N-A10，2026-10-19 assistant-1）
    //
    // ⭐ 在案裁定（`docs/ai-audit-2026-09-06/fix-sentence.md`「单价 × 件数不算总价」）：⛔ 永远不印单价、确认卡上的金额必须是
    //    用户说过的**这一笔**的数。病例（04e0da2c 零模型实跑，证据在本单元的反例面）：
    //    · **斜杠那条路**（N-A10 后半，先修）：「dinner for 4 £12/head」「hotel £80/night for 3」「住了 3 晚 80/晚」——
    //      `amountCandidates` 里「紧邻 `/ - :` 的数字不是钱」那一行把价钱剔掉，剩下的**人数 / 件数**成了唯一的金额候选
    //      ⇒ 草稿卡上印 4 / 3 / 3（一个根本不是钱的数）。「3 杯咖啡 15元/杯」「15元/人，我们 4 个人」的价钱不贴 `/`（隔着「元」），
    //      照旧被读成 15 —— 单价当总价。
    //    · **贴着价钱的每件 / 每晚说法**：「hotel £80 a night」「80 € la noche」「4 Cocktails 7,50 € pro Stück」「coffee £3.20 ea」
    //      ⇒ 记成 80 / 80 / 7.50 / 3.20。
    //    · **件数被量词吃掉 / 写成字**（N-A7 末项）：「3 cups of coffee £3.20 each」「2 tickets £15 each」「pizzas for 3 people £12 each」
    //      「dinner with two friends £50 each」⇒ 只剩那一个数 ⇒ 记 3.20 / 15 / 12 / 50。
    // ⇒ 草稿落 `.multipleAmounts`（问一句：卡上没有金额、话术让用户分开说），判据分两档：
    //    **A 档 · 明写的单价记号 ⇒ 句里只有这一个数也问**（审查 N-A10 点名的那一批「一律」落这一档）：
    //       ① 斜杠单位（`quotesSlashUnitPrice`：「£12/head」「80 €/nuit」「15元/杯」）；
    //       ② 贴在价钱后面的每件 / 每晚说法（`quotesPerItemPrice`：「£95 a night」「£9.90 ea」「a piece」「80 € la noche」「单价」）；
    //       ③ 贴在价钱后面的每人 / each 说法（`quotesEachAfterPrice`：「£12pp」「£80pp」「£15 each」「£12 per person」「50 € chacun」
    //          「3,50 € cada uno」「1,20 € cada」「3 € jeweils」）；
    //       ④ 价钱前面的「按 X 一个」记号（`quotesMarkedAtPrice`：「@ £9.90」「@ 4」「at £9.90」「a 3,50 €」「à 2 €」「zu je 3,50 €」——
    //          at / à / a / je 后面要**带钱记号**，`@` 什么数都算）。
    //    **B 档 · 只在句里另有件数 / 人数的证据时问**（`hasUnitCountEvidence`：被量词吃掉的件数、写成字的件数、被量词吃掉的人数、乘号件数）：
    //       不贴着价钱的每人 / each 说法（`perPersonMarkers` 整词、裸 per）与 at + **不带钱记号的小数**（`quotesBareAtPrice`）。
    // ⭐ 2026-10-19 第二稿改判（同日第一稿把 A 档 ③ ④ 也放在 B 档：「dinner £12pp」「£50 each」「shirt at £30」没有件数证据就照旧记那个数）：
    //    派工原话「…等一律落 multipleAmounts 拒绝（永远不印单价）」+ r3–r6 的教训「靠词表认件数 / 人数天生漏族」—— 第一稿那道「有件数证据才问」
    //    正是靠词表认件数：「tickets £15 each」「pints at £6」「coffees @ £3」（复数东西、没说几个）认不出件数 ⇒ 记 15 / 6 / 3 = 印了单价。
    //    ⇒ 贴着价钱的单价记号一律问；代价如实记：「dinner £12pp」「we paid £20 each」「a shirt at £30」「una cerveza a 3,50 €」这类
    //    「每人那一份 / 只有一件」的说法也问一句（多问一句，⛔ 不会记错数；「记每人那一份」是 r7 §7 登记的 B097 候选，README「等你一句话」）。
    //    ⛔ 别加「单数冠词 ⇒ 记」的豁免（「a dozen eggs at £0.30」「a couple of pints at £6」—— 又是靠词表认件数）。
    // ⚠️ B 档留着两条有理由的口子（判漏 = 04e0da2c 的落点）：
    //    · 不贴着价钱的 each（「Pizza Express £40, we each paid half」= 分摊说法，dev `ls-en-each-paid-half` 期望记 40；「we each paid £20」）；
    //    · at + 不带钱记号的小数（「at 7.30」在英国是钟点 —— 「dinner at 7.30 £45」⛔ 不该因为一个钟点问一句）。
    // ⚠️ 频度用法不算单价（A 档 ③ 的读者 `unitPriceFrequencyFollowers`）：each / cada / jeweils 后面紧跟月 / 周 / 年 / 次 / other ——
    //    「gym £30 each month」「Netflix 12,99 € cada mes」「800 € jeweils am Monatsersten」是周期，⛔ 不是单价。
    // ⚠️ 失败方向只有一个：判据为真 ⇒ 问一句（`.multipleAmounts`，金额 nil）。⛔ 凭它们记不出任何一个数；判漏 = 04e0da2c 的落点。
    //    这一组⛔ 不进 `amountCandidates`（不改任何候选的读法，路由那几处读候选个数的判据零影响）—— 只在 `resolve` 落草稿时、
    //    与「3 coffees 9.60」启发式的守卫（`mentionsUnitPrice`）两处读。
    // ⚠️ 中文半边只收斜杠（「15元/杯」「80/晚」）与「单价」二字：「每人 / 每个 / 人均」是 cc-09 的在案读法（碑在 `unitPriceMeasureWords`），
    //    ⛔ 本批不动。⭐ 同日审查修补第二遍：**东西的量词**（cc-09 那张表去掉「个」）贴着价钱、句里没说几件的也问（「啤酒每瓶 3 欧，喝了好几瓶」
    //    「奶茶 15 一杯」），价钱后面贴着乘号件数的也问（「咖啡 4.2 镑 x3」）—— 碑在 `quotesTrailingMultiplier`。

    /// 句子里有没有一个数被说成「每 X 多少」—— 有就⛔ 不把任何一个数当这一笔的总价（草稿落 `.multipleAmounts`）。三档判据的碑在上面。
    static func quotesUnitPrice(_ text: String) -> Bool {
        // 原始读者仍先执行：规范化只可补充报价否决，不能抹掉既有词项或放宽金额许可。
        quotesUnitPriceInText(text) || quotesUnitPriceInText(unitPriceReadingText(text))
    }

    static func quotesUnitPriceInText(_ text: String) -> Bool {
        // 用户已明确：即使说“记每人那份”，也先确认要记的金额。人数或件数绝不是放行凭据。
        let compact = AssistantRouterRules.normalize(text)
        // v30（2026-10-31，U-5 reversed）：「每一位 / 每一人」与「每位 / 每人」同族；「一位 / 一个人」只在贴着价钱时算（`perPersonClassifiersCJK`）。
        if ["人均", "每人", "每位", "每一位", "每一人", "按人头", "一人", "每个", "每一个"].contains(where: compact.contains) { return true }
        if mentionsPerPersonPrice(text) { return true }
        // 现价、报价本身不是已经支付的总额；同样不能借“只记一次”猜成交易。
        if AssistantRouterRules.icuHit(#"\b(?:costs|charges|is priced|is quoted|kostet|co[ûu]te|cobra|custa)\b"#, spacedNormalize(text)) { return true }
        // 小数便士是低于现有币种精度的报价，不能当成同数英镑落卡。
        if AssistantRouterRules.icuHit(#"(?<![\p{L}\p{N}])[0-9]+[.,][0-9]+\s*p(?![\p{L}])"#, text) { return true }
        // A 档：明写的单价记号，句里只有这一个数也问。
        if quotesSlashUnitPrice(text) || quotesPerItemPrice(text) || quotesEachAfterPrice(text) || quotesMarkedAtPrice(text) {
            return true
        }
        // A 档补两种（审查修补第二遍，碑在 `quotesTrailingMultiplier`）：价钱后面贴着的乘号件数、中文「每 + 东西的量词 + 钱」/「钱 + 一 + 东西的量词」。
        if quotesTrailingMultiplier(text) || quotesPerThingPriceCJK(text) { return true }
        // B 档：不贴着价钱的每人 / each 说法、at + 不带钱记号的小数、at + 写成字的钱（第 4 轮修补）—— 只在另有件数 / 人数的证据时问。
        let spacedText = spacedNormalize(text)
        let eachShaped = perPersonMarkers.contains(where: { occursAsWord($0, in: spacedText) })
            || text.icuRange(of: #"\b(?:each|apiece|per)\b"#, options: [.regularExpression, .caseInsensitive]) != nil
        guard eachShaped || quotesBareAtPrice(text) || quotesAtWrittenMoney(text) else { return false }
        return hasUnitCountEvidence(text)
    }

    /// ⭐ 第 4 轮修补（审查 major ⑦）：**at + 写成字的钱**（「6 pints at a fiver」「Four paperbacks at a fiver」「two tickets at a tenner」）——
    ///    第三轮只认「a fiver each」（贴着 each）；没有 each 时 04e0da2c 起就把 5 / 10 记成这一笔（单价当总价）。
    ///    ⚠️ 只进 B 档：句里另有件数（`hasUnitCountEvidence`：「6 pints」「four paperbacks」）才问 ——「got the lot at a fiver」「sold at a tenner」
    ///    没有件数，那个钱就是这一笔（照旧记，04e0da2c 的落点）。
    static let unitPriceAtWrittenMoneyRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?<![a-z])(?:at|@)\s+(?:a fiver|a tenner|a quid|a pound|a buck|a euro|fivers|tenners|(?:one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|fifteen|twenty)\s+(?:quid|pounds?|euros?|bucks|dollars?))(?![a-z])"#,
        options: [.caseInsensitive])

    static func quotesAtWrittenMoney(_ text: String) -> Bool {
        guard let regex = unitPriceAtWrittenMoneyRegex else { return false }
        let lowered = spacedNormalize(text)
        return regex.firstMatch(in: lowered, range: NSRange(location: 0, length: (lowered as NSString).length)) != nil
    }

    /// 钱的记号（数字前后可以贴着的那一截）：符号、中文钱单位、三字母码与常见拉丁说法。⚠️ 只为单价写法那三条正则服务。
    static let unitPriceMoneyPattern =
        #"(?:[£$€¥￥]|块钱|块|元|镑|欧元|欧|美元|eur|gbp|usd|chf|euros?|pounds?|quid|bucks|dollars?)"#

    /// 「数 + 可选钱记号 + / + 计价单位」（「£12/head」「80 €/nuit」「15元/杯」「80/晚」）。单位名单 `unitPriceSlashUnits`。
    /// ⚠️ 单位后面⛔ 不许再接拉丁字母（`12/heads-up` 之类不算）；斜杠后面是数字的（「3/5」「24/7」「50/50」）结构上不命中。
    static let unitPriceSlashUnits: [String] = AssistantLexiconL10n.merge(base: [
        "head", "heads", "person", "persons", "people", "ppl", "pp", "pax", "night", "nights", "nt", "day", "days",
        "hour", "hours", "hr", "hrs", "item", "items", "unit", "units", "piece", "pieces", "pc", "pcs", "each", "ea",
        "kg", "kilo", "lb", "lbs", "pint", "pints", "bottle", "bottles", "glass", "glasses", "cup", "cups",
        "ticket", "tickets", "portion", "portions", "serving", "servings", "room", "rooms", "pop",
        "人", "位", "晚", "夜", "天", "小时", "个", "件", "杯", "份", "张", "瓶", "斤", "公斤", "次", "间", "碗", "串", "只",
        "盒", "包", "袋", "套", "箱", "罐", "支", "本", "双", "条", "根", "颗", "粒",
        // ⭐ 第 4 轮修补（审查 major ⑦）：计价的度量单位（「1,80 €/km」「0,49 €/kWh」「1,79 €/l」「2 块/公里」「0.6/度」）。
        "km", "kwh", "mile", "miles", "litre", "liter", "ltr", "l", "公里", "千米", "度", "升", "公升",
    ], AssistantLexiconL10n.sUnitPriceSlashUnits)

    static let unitPriceSlashRegex: NSRegularExpression? = {
        let units = unitPriceSlashUnits.sorted { $0.count > $1.count }
            .map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")
        let pattern = #"\d(?:[\d.,]*\d)?\s*"# + unitPriceMoneyPattern + #"?\s*/\s*(?:"# + units + #")(?![a-zà-ÿ])"#
        return try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }()

    static func quotesSlashUnitPrice(_ text: String) -> Bool {
        guard let regex = unitPriceSlashRegex else { return false }
        let lowered = spacedNormalize(text)
        return regex.firstMatch(in: lowered, range: NSRange(location: 0, length: (lowered as NSString).length)) != nil
    }

    /// 紧跟在价钱后面的「每件 / 每晚」说法（英文 a night / per piece / a pop …，四语 `sUnitPricePerItem`）+ 贴着价钱的 `ea` + 中文「单价」。
    static let unitPricePerItemPhrases: [String] = AssistantLexiconL10n.merge(base: [
        "a piece", "per piece", "a pop", "an item", "per item", "a unit", "per unit", "a night", "per night",
        "a day", "per day", "an hour", "per hour", "a pint", "per pint", "a bottle", "per bottle", "a glass",
        "per glass", "a cup", "per cup", "a ticket", "per ticket", "a kilo", "per kilo", "a kg", "per kg",
        "a portion", "per portion", "a serving", "per serving", "a room", "per room",
        // ⭐ 第三轮审查修补（审查证据目录 `docs/validation/release-followup-2026-10-11/round2-2026-10-18/assistant-1/review-fix-r3/named.md` 的 `rv-up1` 组，04e0da2c 起就记单价）：每次 / 每局 / 每英里 / 每升 / 每节课 …
        //    「it was £8 a go」「the bowling was 6 quid a game」「taxi £1.80 per mile」「petrol £1.45 a litre」⇒ 记成 8 / 6 / 1.80 / 1.45。
        "a go", "per go", "a game", "per game", "a round", "per round", "a mile", "per mile", "a km", "per km",
        "a kilometre", "per kilometre", "a kilometer", "per kilometer", "a litre", "per litre", "a liter", "per liter",
        "a gallon", "per gallon", "a lesson", "per lesson", "a class", "per class", "a ride", "per ride",
        "a session", "per session", "a visit", "per visit", "a slice", "per slice",
        // ⭐ 第 4 轮修补（审查 major ⑦）：kWh 的缩写与「the + 计价单位」（「£1.20 per kWh」「€2 the kilo」「£1.45 the litre」照旧印单价）。
        "a kwh", "per kwh", "the kwh", "the kilo", "the kg", "the litre", "the liter", "the km", "the mile",
    ], AssistantLexiconL10n.sUnitPricePerItem)

    static let unitPricePerItemRegex: NSRegularExpression? = {
        let phrases = unitPricePerItemPhrases.sorted { $0.count > $1.count }
            .map { NSRegularExpression.escapedPattern(for: $0.lowercased()) }.joined(separator: "|")
        let pattern = #"\d(?:[\d.,]*\d)?\s*"# + unitPriceMoneyPattern + #"?\s*,?\s*(?:"# + phrases
            + #"|ea\.?)(?![a-zà-ÿ])"#
        return try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }()

    static func quotesPerItemPrice(_ text: String) -> Bool {
        if text.icuRange(of: #"单价(?![表单])"#, options: .regularExpression) != nil { return true }   // 「单价表 / 单价单」是一张表，不是一个价
        let lowered = spacedNormalize(text)
        let range = NSRange(location: 0, length: (lowered as NSString).length)
        if let regex = unitPricePerItemRegex, regex.firstMatch(in: lowered, range: range) != nil { return true }
        // ⭐ 第 7 轮修补：计价介词 × 计价单位（碑在 `unitPriceRateRegex`）。
        if let regex = unitPriceRateRegex, regex.firstMatch(in: lowered, range: range) != nil { return true }
        return false
    }

    /// ⭐ 第 7 轮修补（审查第六轮 major ⑦：「Benzin 1,79 € je Liter」「Taxi 2,40 € den Kilometer」「Taxi 2 € du kilomètre」「Táxi 0,95 € ao quilómetro」
    ///    「Taxi £2.20 every mile」「Parking £4 for each hour」照旧把单价记成这一笔 —— `unitPricePerItemPhrases` 逐个词组收，收词不成体系）：
    ///    价钱后面紧跟的计价说法 = **计价介词 × 计价单位**，两个封闭类（四语在 `AssistantLexiconL10n.sUnitPriceRateMarkers` 等四张，碑在那里）：
    ///    ① 分配介词（per / each / every / for each / for every / a / an …）配全部计价单位（度量 + 时间段 + 按次 / 按件的东西）；
    ///    ② 冠词 / 方位介词（the · le / du / au · den / die · el / al · o / ao …）只配度量单位 ——「£50 the day before」「pagué 50 € el día 5」「jantar 40 € à noite」
    ///       的冠词 + 时间是在说哪天 / 什么时候，⛔ 不是单价。
    ///    ⛔ 两类都不收月 / 周 / 年（「£30 every month」「30 € jeden Monat」是周期）；价钱在后面的「jeden Tag 5 €」「every day, 5 quid」结构上不命中。
    ///    ⚠️ 失败方向只有一个：命中 ⇒ 问一句（A 档，句里只有这一个数也问）；判漏 = 改前的落点。⛔ 凭它记不出任何一个数。
    ///    ⚠️ 介词与单位**只在同一门语言里配对**（英文半边在下面四张，四语逐语言取 `words(lang)`）——⛔ 别合并成一张表再配：英文冠词 the 会配上德语的
    ///    meter（「Parking £3 the meter」是停车咪表）、葡语的 o 配上英文的 item。
    static let unitPriceRateMarkersEN: [String] = ["per", "each", "every", "a", "an", "for each", "for every"]
    static let unitPriceArticleMarkersEN: [String] = ["the"]
    /// ⚠️ 英文⛔ 不收 metre / meter（「£3 the meter」是停车咪表）、⛔ 不收 pound（也是英镑）。
    /// ⭐ 第 8 轮修补（审查第七轮 major ⑦ C：「Petrol 145.9p per ltr」）：litre 的缩写 ltr / ltrs。
    static let unitPriceMeasureUnitsEN: [String] = [
        "mile", "km", "kilometre", "kilometer", "litre", "liter", "ltr", "ltrs", "gallon", "kilo", "kg", "lb", "kwh", "kilowatt hour",
        "kilowatt-hour", "piece", "unit", "item",
    ]
    /// ⭐ 第 8 轮修补（审查第七轮 major ⑦ C：「Parking £2 per hr」「Babysitter £12 an hr」「Car hire £45 per diem」）：hour 的缩写 hr / hrs 与 per diem 的 diem。
    static let unitPriceRateUnitsEN: [String] = [
        "hour", "hr", "hrs", "minute", "day", "diem", "night", "ticket", "pint", "bottle", "glass", "cup", "portion", "serving", "slice", "room",
        "game", "round", "go", "ride", "session", "lesson", "class", "visit", "pop", "seat", "entry",
    ]
    /// ⭐ 第 8 轮修补（审查第七轮 major ⑦ C：「Cleaner £15 ph」）：紧跟在价钱后面、自己就是「每小时」的缩写（⛔ 不带介词）。
    static let unitPriceBareRateWordsEN: [String] = ["ph"]

    static let unitPriceRateRegex: NSRegularExpression? = {
        func alternation(_ words: [String]) -> String {
            Array(Set(words.map { $0.lowercased() })).sorted { $0.count != $1.count ? $0.count > $1.count : $0 < $1 }
                .map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")
        }
        // 省音的 l' 后面不带空白（「à l'unité」「de l'unité」）；其余介词后面至少一个空白。
        func marker(_ words: [String]) -> String {
            let elided = words.filter { $0.hasSuffix("'") }, spaced = words.filter { !$0.hasSuffix("'") }
            var parts = ["(?:" + alternation(spaced) + #")\s+"#]
            if !elided.isEmpty { parts.append("(?:" + alternation(elided) + #")\s*"#) }
            return "(?:" + parts.joined(separator: "|") + ")"
        }
        typealias L = AssistantLexiconL10n
        typealias Language = (rate: [String], article: [String], measure: [String], units: [String], time: [String], blockers: [String],
                              bare: [String], adjective: String)
        var languages: [Language] = [
            (unitPriceRateMarkersEN, unitPriceArticleMarkersEN, unitPriceMeasureUnitsEN, unitPriceRateUnitsEN, [], [], unitPriceBareRateWordsEN, ""),
        ]
        for lang in AssistantLexiconLanguage.allCases {
            languages.append((L.sUnitPriceRateMarkers.words(lang), L.sUnitPriceArticleMarkers.words(lang),
                              L.sUnitPriceMeasureUnits.words(lang), L.sUnitPriceRateUnits.words(lang),
                              L.sUnitPriceTimeUnits.words(lang), L.sUnitPriceTimeBlockers.words(lang), [],
                              lang == .de ? #"(?:[a-zäöüß]+(?:e|em|en|er|es)\s+)?"# : ""))
        }
        let phrases: [String] = languages.map { (l: Language) -> String in
            let rated: String = marker(l.rate) + l.adjective + "(?:" + alternation(l.measure + l.units) + ")"
            // 冠词后的按件名词同样是计价单位；日期类仍由 time/blockers 单独处理。
            let articleUnits = l.measure + l.units.filter { !l.time.contains($0) && !["day", "night", "jour", "journée", "tag", "nacht", "día", "dia", "noche", "noite"].contains($0) }
            let articleAdjective = l.adjective.isEmpty ? "" : #"(?!(?:ganz|gesamt)(?:e|em|en|er|es)\b)"# + l.adjective
            let articled: String = marker(l.article) + articleAdjective + "(?:" + alternation(articleUnits) + ")"
            var parts = [rated, articled]
            // ⭐ 第 8 轮修补（审查第七轮 major ⑦ C）：冠词 + 小时 / 天（碑在 `AssistantLexiconL10n.sUnitPriceTimeUnits`）——后面接一个日号、
            //   「de / do / du … + 名词」、关系代词或「之前 / 之后 / 同一天」⇒ 说的是哪一天（否定前瞻挡掉）。
            if !l.time.isEmpty {
                let elided = l.blockers.filter { $0.hasSuffix("'") }, whole = l.blockers.filter { !$0.hasSuffix("'") }
                var blockers = ["[0-9]"]
                if !whole.isEmpty { blockers.append("(?:" + alternation(whole) + ")(?![a-zà-ÿ])") }
                if !elided.isEmpty { blockers.append("(?:" + alternation(elided) + ")") }
                parts.append(marker(l.article) + "(?:" + alternation(l.time) + #")(?![a-zà-ÿ])(?!\s*,?\s*(?:"# + blockers.joined(separator: "|") + "))")
            }
            // 「£15 ph」：价钱后面紧跟、自己就是「每小时」（⛔ 不带介词）。
            if !l.bare.isEmpty { parts.append("(?:" + alternation(l.bare) + ")") }
            return "(?:" + parts.joined(separator: "|") + ")"
        }
        let price = #"\d(?:[\d.,]*\d)?\s*(?:"# + unitPriceMoneyPattern + #"|p(?![a-zà-ÿ]))?\s*,?\s*"#
        let pattern = price + "(?:" + phrases.joined(separator: "|") + #")(?![a-zà-ÿ])"#
        return try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }()

    /// A 档 ③：贴在价钱**后面**的每人 / each 说法（「£15 each」「£12pp」「12 p.p.」「£12 per person」「£5 a head」「50 € chacun」
    /// 「3 € jeweils」「3,50 € cada uno」「1,20 € cada」「25 € por persona」）。名单 = `perPersonMarkers` + 贴着数的 pp 写法 + es / pt 的裸 `cada`
    /// （裸 `cada` 也是「cada mes」的一半，只在紧跟价钱时算）。按「数 + 可选钱记号 + 可选逗号 + 这个词」的整体形状认，词后面不许再接字母。
    /// ⚠️ 后面紧跟一个频度词（`unitPriceFrequencyFollowers`：month / mois / Monat / mes / mês / time / fois / vez …）⇒ 那是周期，⛔ 不算。
    static let unitPriceEachAfterWords: [String] = perPersonMarkers + ["p.p.", "p.p", "p/p", "cada"]

    static let unitPriceEachAfterRegex: NSRegularExpression? = {
        let words = unitPriceEachAfterWords.sorted { $0.count > $1.count }
            .map { NSRegularExpression.escapedPattern(for: $0.lowercased()) }.joined(separator: "|")
        // ⭐ 第三轮审查修补：价钱也可以是**写成字的钱**（「pints at a fiver each」「two coffees, a quid each」）—— 04e0da2c 起记 5 / 1。
        let pattern = #"(?:\d(?:[\d.,]*\d)?|(?<![a-z])(?:a fiver|a tenner|fivers|tenners|a quid|a pound|a buck|a euro))\s*"# + unitPriceMoneyPattern
            + #"?\s*,?\s*(?:"# + words + #")(?![a-zà-ÿ])"#
        return try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }()

    /// 频度词：each / cada / jeweils 后面紧跟它们 ⇒ 说的是「每月 / 每周 / 每次 …」的周期，⛔ 不是单价（「gym £30 each month」
    /// 「Netflix 12,99 € cada mes」「800 € jeweils am Monatsersten」）。⚠️ ⛔ 不收 day / night（「£5 each day」「80 € cada noche」是每天 / 每晚的
    /// 价钱，与 `unitPricePerItemPhrases` 里的 a day / a night 同一个读法）。四语半边 `AssistantLexiconL10n.sUnitPriceFrequencyFollowers`。
    static let unitPriceFrequencyFollowers: [String] = AssistantLexiconL10n.merge(base: [
        "month", "months", "week", "weeks", "year", "years", "fortnight", "quarter", "time", "times", "other",
        "weekend", "weekends", "morning", "mornings", "evening", "evenings", "term", "season",
    ], AssistantLexiconL10n.sUnitPriceFrequencyFollowers)

    static let unitPriceFrequencyPattern: String = {
        let followers = unitPriceFrequencyFollowers.sorted { $0.count > $1.count }
            .map { NSRegularExpression.escapedPattern(for: $0.lowercased()) }.joined(separator: "|")
        return #"^\s+(?:"# + followers + #")(?![a-zà-ÿ])"#
    }()

    static func quotesEachAfterPrice(_ text: String) -> Bool {
        guard let regex = unitPriceEachAfterRegex else { return false }
        let lowered = spacedNormalize(text)
        let ns = lowered as NSString
        for m in regex.matches(in: lowered, range: NSRange(location: 0, length: ns.length)) {
            let tail = ns.substring(from: m.range.location + m.range.length)
            if tail.icuRange(of: unitPriceFrequencyPattern, options: .regularExpression) == nil { return true }
        }
        return false
    }

    /// 价钱前面的「按 X 一个」介词：英文 at / @，四语 `sUnitPriceAt`（à / a / zu je / für je / je）。
    /// A 档 ④（`quotesMarkedAtPrice`）：后面是**带钱记号**的数（「at £4.50」「a 3,50 €」「à 2 €」「zu je 3,50 €」），`@` 后面跟任何数都算（「@ 4」）；
    /// B 档（`quotesBareAtPrice`）：后面是**不带钱记号的小数**（「at 4.50」）—— 在英国它也可能是钟点（「at 7.30」），只在有件数证据时问。
    /// 「at 3pm」「at 9」「a 2 tiendas」「lunch at 12:30」两档都不算（后面紧跟 am / pm / h / : / o'clock / Uhr 的不算）。
    static let unitPriceAtWords: [String] = AssistantLexiconL10n.merge(base: ["at"], AssistantLexiconL10n.sUnitPriceAt)

    static let unitPriceAtWordsPattern: String = unitPriceAtWords.sorted { $0.count > $1.count }
        .map { NSRegularExpression.escapedPattern(for: $0.lowercased()) }.joined(separator: "|")
    static let unitPriceNotAClockTime = #"(?!\s*(?:am|pm|h\b|:|o'?clock|uhr))"#

    /// ⚠️ 单字母的 `a` / `à`（西葡法）同时是英文的不定冠词（「celebrated with a £30 dinner」「a 5 pound coffee」—— 第二稿零模型回放
    ///    p02-en-39 当场打出来）⇒ 它俩只认欧式的「数 + €」写法（「a 3,50 €」「à 2 €」「a 3,50€」）；at / je / zu je / für je 两种写法都认。
    static let unitPriceLongAtWordsPattern: String = unitPriceAtWords.filter { $0.count > 1 }.sorted { $0.count > $1.count }
        .map { NSRegularExpression.escapedPattern(for: $0.lowercased()) }.joined(separator: "|")
    static let unitPriceShortAtWordsPattern: String = unitPriceAtWords.filter { $0.count == 1 }
        .map { NSRegularExpression.escapedPattern(for: $0.lowercased()) }.joined(separator: "|")

    static let unitPriceMarkedAtRegex: NSRegularExpression? = {
        let money = unitPriceMoneyPattern
        let number = #"\d+(?:[.,]\d{1,2})?"#
        let euro = #"(?:€|eur|euros?)(?![a-zà-ÿ])"#
        // `@` 后面那个数紧跟 % 的是利率（「car loan 2000 @ 4%」），⛔ 不是单价。
        let pattern = #"(?:@\s*"# + money + #"?\s*\d+(?:[.,]\d+)?(?![\d.,]*\s*%)|(?<![a-zà-ÿ])(?:"# + unitPriceLongAtWordsPattern + #")\s+(?:"# + money + #"\s*"#
            + number + #"|"# + number + #"\s*"# + money + #")|(?<![a-zà-ÿ])(?:"# + unitPriceShortAtWordsPattern + #")\s+"# + number
            + #"\s*"# + euro + #")"# + unitPriceNotAClockTime
        return try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }()

    static let unitPriceBareAtRegex: NSRegularExpression? = {
        let pattern = #"(?<![a-zà-ÿ])(?:"# + unitPriceAtWordsPattern + #")\s+\d+[.,]\d{1,2}(?!\d)"# + unitPriceNotAClockTime
        return try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }()

    static func quotesMarkedAtPrice(_ text: String) -> Bool {
        guard let regex = unitPriceMarkedAtRegex else { return false }
        let lowered = spacedNormalize(text)
        return regex.firstMatch(in: lowered, range: NSRange(location: 0, length: (lowered as NSString).length)) != nil
    }

    static func quotesBareAtPrice(_ text: String) -> Bool {
        guard let regex = unitPriceBareAtRegex else { return false }
        let lowered = spacedNormalize(text)
        return regex.firstMatch(in: lowered, range: NSRange(location: 0, length: (lowered as NSString).length)) != nil
    }

    /// 被人数量词吃掉的人数（「for 3 people」「pour 3 personnes」「für 3 Personen」）——数字看不见（量词表把它挡在金额候选外）。
    static let unitPriceHeadcountMeasures: [String] = AssistantLexiconL10n.merge(
        base: ["people", "persons", "person", "of us"], AssistantLexiconL10n.sUnitPriceHeadcounts)

    static func hasEatenHeadcount(_ text: String) -> Bool {
        let lowered = text.lowercased()
        let ns = lowered as NSString
        guard let regex = try? NSRegularExpression(pattern: #"\d+"#) else { return false }
        for m in regex.matches(in: lowered, range: NSRange(location: 0, length: ns.length)) {
            let tail = ns.substring(from: m.range.location + m.range.length).trimmingCharacters(in: .whitespaces)
            if unitPriceHeadcountMeasures.contains(where: { quantifierHit($0, tail: tail) }) { return true }
        }
        return false
    }

    /// 句里另有**件数 / 人数**的证据吗（单价写法 B 档的前提，碑在 `quotesUnitPrice` 上面）：看不见的件数（`hasLatinItemCount`：被量词吃掉的件数、写成字的件数）、
    /// 被量词吃掉的人数（`hasEatenHeadcount`）、乘号件数（「x4」「4x」「×3」）。
    /// ⚠️ 只当「更保守」的证据用：判漏 = 04e0da2c 的落点（记那个数），判多 = 多问一句。⛔ 别反过来拿它当「认出件数 ⇒ 记每人那一份」的豁免 ——
    ///    那是 r3–r6 撤回的那条路（靠词表认件数天生漏族，碑在 `perPersonMarkers`）。
    static func hasUnitCountEvidence(_ text: String) -> Bool {
        if hasLatinItemCount(text) || hasEatenHeadcount(text) { return true }
        return spacedNormalize(text).icuRange(of: #"(?:(?<![a-z0-9])[x×✕]\s?\d+(?![\d.,])|(?<![\d.,])\d+\s?[x×✕](?![a-z]))"#,
                                            options: .regularExpression) != nil
    }

    /// 件数后面那一段（`tail`，已 trim + lowercase）起手是一个**单价量词**吗 —— 是就给出那个量词。
    /// ⚠️ 量词后面紧跟「人 / 位」（「2 个人吃饭每个 50」）是**人数**，⛔ 不算件数（给 nil）。
    static func unitPriceCountMeasure(tail: String) -> String? {
        guard let measure = unitPriceMeasureWords.first(where: { tail.hasPrefix($0) }) else { return nil }
        if let next = tail.dropFirst(measure.count).first, "人位".contains(next) { return nil }
        return measure
    }

    /// 从 `location` 往回看：跳过空白、币种符号与系词之后，前面恰好是「每 + 量词」或「每一 + 量词」吗 —— 是就给出那个量词。
    /// 读者：`amountCandidates` 收尾那一段，拿每个**已经认作钱**的候选的起点来问（碑在 `unitPriceMeasureWords`）。
    /// 第三轮审查修补：价钱前面紧挨着「每 / 一 + 计价单位」（「每升 8 块」「每个小时 10 块」「一斤 8 块」「一晚 400」）—— 碑在 `unitPriceRateUnitsCJK`。
    static func rateUnitPrecedesPrice(at location: Int, in ns: NSString) -> Bool {
        var head = ns.substring(to: location)
        while let last = head.last, last.isWhitespace || "£$€¥￥".contains(last) { head.removeLast() }
        if let link = unitPriceLinkWords.first(where: { head.hasSuffix($0) }) {
            head.removeLast(link.count)
            while let last = head.last, last.isWhitespace { head.removeLast() }
        }
        // ⚠️ 课时三格（`sessionCountRateUnitsCJK`）在价钱**前面**只认「每 / 每一 + 单位 + 钱」：「上了一节课 200」「用健身卡付了一节课 80」
        //   里的「一节课」是**次数**（课时卡那一格读出 1，碑在 `unitPriceRateUnitsCJK` 上），200 / 80 就是这一笔。
        //   分诊 B2 —— v30 行 38 / 39（`LedgerSentenceQuantityTests`）与 v28 行 43 / 45（`cb8e13ae`）是同一处修法，合并时合成这一份（2026-10-31）。
        //   「每节课 79」「每一节课 80」照旧问；价钱后面的「家教 200 一节课」走 `unitPricePerThingAfterRegex`，照旧问一句（NF-68 / S-85）。
        return unitPriceRateUnitsCJK.contains { unit in
            let heads = sessionCountRateUnitsCJK.contains(unit) ? ["每", "每一"] : ["每", "一", "一个"]
            return heads.contains { head.hasSuffix($0 + unit) }
        }
    }

    /// 价钱前面紧挨着「一 / 每 / 每一 + 每人量词」（「火锅一位 95」「一个人 95」「每一位 95」）—— 跳过空白、币种符号与系词的口径同
    /// `rateUnitPrecedesPrice`。读者 `quotesPerThingPriceCJK`；碑在 `perPersonClassifiersCJK`（v30 2026-10-31，U-5 reversed）。
    static func perPersonClassifierPrecedesPrice(at location: Int, in ns: NSString) -> Bool {
        var head = ns.substring(to: location)
        while let last = head.last, last.isWhitespace || "£$€¥￥".contains(last) { head.removeLast() }
        if let link = unitPriceLinkWords.first(where: { head.hasSuffix($0) }) {
            head.removeLast(link.count)
            while let last = head.last, last.isWhitespace { head.removeLast() }
        }
        return perPersonClassifiersCJK.contains { unit in ["一", "每", "每一"].contains { head.hasSuffix($0 + unit) } }
    }

    static func eachMeasurePrecedingPrice(at location: Int, in ns: NSString) -> String? {
        var head = ns.substring(to: location)
        func trimTail() {
            while let last = head.last, last.isWhitespace || "£$€¥￥".contains(last) { head.removeLast() }
        }
        trimTail()
        if let link = unitPriceLinkWords.first(where: { head.hasSuffix($0) }) {
            head.removeLast(link.count)
            trimTail()
        }
        return unitPriceMeasureWords
            .sorted { $0.count > $1.count }
            .first { head.hasSuffix("每" + $0) || head.hasSuffix("每一" + $0) }
    }

    /// `tail`（数字后面那一段，已 trim + lowercase）起手是不是一个**真的**量词 —— ⭐ 全 App 唯一一份
    /// 「数字后面那个字到底是量词还是钱」的合成判据（量词表 + 三道豁免：币种全名 / 钱的说法 / 别的词）。
    /// 三个读者：`amountCandidates` 的数码半边与数词半边、`LedgerQueryRules.followedByQuantifier`。
    /// ⛔ 别在调用点再各抄一份豁免 —— 两份漂了就是「记账认得出、查账读成阈值」那一族。
    static func tailStartsWithQuantifier(_ tail: String) -> Bool {
        if cjkDurationTail(tail) { return true }
        guard nonMoneySuffixes.contains(where: { quantifierHit($0, tail: tail) }) else { return false }
        if LedgerQueryRules.startsWithCurrencyWord(tail) { return false }
        if moneyTailOverrides.contains(where: { tail.hasPrefix($0) }) { return false }
        if cjkUnitFalseFriends.contains(where: { tail.hasPrefix($0) }) { return false }
        return true
    }

    /// ⭐ NF-v29-1（v30 合并 v28 / v29 后收口，2026-10-31）：「天 / 周」只在**时长形状**里算量词 —— 紧跟着句末、标点或时长助词
    /// （前 / 后 / 内 / 里 / 以来 / 了 / 的 / 多 / 左右 / 半）。⛔ 不进 `nonMoneySuffixes`（碑在那张表上：天猫 / 天然气 / 周黑鸭以它们开头，
    /// 裸收就是「花了 30 天猫上买的」整句丢金额 —— 这里「天」后面是「猫」，照旧是钱）。
    /// 病例：「工资到账晚了3天，咖啡花了37元」的 3 被读成第二个金额候选（`LedgerSentenceDateDirectionTests.legacyAndNewIncomeUseTheSameMoneyUnit`）。
    static let cjkDurationTailRegex = try! NSRegularExpression(
        pattern: #"^(?:天|周)(?=\s*(?:$|[，,。.；;！!？?、）)\]]|前|后|内|里|以来|之内|之后|之前|了|的|多|左右|半))"#)

    static func cjkDurationTail(_ tail: String) -> Bool {
        cjkDurationTailRegex.firstMatch(in: tail, range: NSRange(location: 0, length: (tail as NSString).length)) != nil
    }

    /// ⭐ **英文数词 → 数**（2026-09-07 盲写 dev 批）—— `cjkAmountNumber` 的拉丁对称面。
    /// 认「sixty」「twenty five / twenty-five」「a hundred」「two hundred and fifty」「one thousand」。读不出给 nil。
    /// ⚠️⚠️ **它只在紧跟着钱的单位时才被调用**（碑在 `latinMoneyNouns`）——「Sixty」单独出现永远不读数。
    static let latinAmountUnits: [(word: String, value: Int)] = [
        ("one", 1), ("two", 2), ("three", 3), ("four", 4), ("five", 5), ("six", 6), ("seven", 7),
        ("eight", 8), ("nine", 9), ("ten", 10), ("eleven", 11), ("twelve", 12), ("thirteen", 13),
        ("fourteen", 14), ("fifteen", 15), ("sixteen", 16), ("seventeen", 17), ("eighteen", 18),
        ("nineteen", 19), ("twenty", 20), ("thirty", 30), ("forty", 40), ("fifty", 50),
        ("sixty", 60), ("seventy", 70), ("eighty", 80), ("ninety", 90),
    ]

    static func latinAmountNumber(_ words: [String]) -> Double? {
        guard !words.isEmpty, words.count <= 6 else { return nil }
        var total = 0.0, current = 0.0
        for (index, word) in words.enumerated() {
            switch word {
            case "and":
                // 「two hundred **and** fifty」—— 只许接在百 / 千后面。
                guard current > 0, current.truncatingRemainder(dividingBy: 100) == 0 else { return nil }
            case "a", "an":
                // 冠词只在「a hundred / a thousand」里当 1（⚠️ 与 `latinNumberWords` 那条「冠词不收」同一条裁定：
                //   这里的 a 后面**必须**紧跟 hundred / thousand）。
                guard current == 0, index + 1 < words.count,
                      words[index + 1] == "hundred" || words[index + 1] == "thousand" else { return nil }
                current = 1
            case "hundred":
                guard current > 0, current < 10 else { return nil }
                current *= 100
            case "thousand":
                guard current > 0, current < 1000 else { return nil }
                total += current * 1000; current = 0
            default:
                guard let unit = latinAmountUnits.first(where: { $0.word == word }) else { return nil }
                let v = Double(unit.value)
                let belowHundred = current.truncatingRemainder(dividingBy: 100)
                if v >= 20 { guard belowHundred == 0 else { return nil } }
                else if v >= 10 { guard belowHundred == 0 else { return nil } }
                else { guard belowHundred == 0 || (belowHundred >= 20 && belowHundred.truncatingRemainder(dividingBy: 10) == 0) else { return nil } }
                current += v
            }
        }
        let value = total + current
        return value > 0 ? value : nil
    }

    /// ⭐ **本身就是一笔钱的英文名词**（2026-09-07）：fiver = 5、tenner = 10、toonie = 2 / loonie = 1（加币硬币，
    /// 币种那一半在 `LedgerQueryRules.currencyMentions["CAD"]`）、grand = ×1000（**必须**带倍数：「a grand」
    /// 「two grand」；数码在前的「2 grand」由数码半边当后缀读，同 `k`）。
    /// 它们**不是数词**，是自带数值的钱的说法（与「50p」「1万」同一档）—— 这正是「数词只判有没有数、⛔ 不读数」
    /// 那条碑在这里不成立的理由：碑挡的是「数词指着什么不知道」（a class / ten sessions / 3 people），而 fiver
    /// 指着的只可能是五块钱；英文数词那一半（`latinAmountNumber`）也照 `cjkAmountNumber` 的口径 —— **只在贴着
    /// 钱的单位时才读**（「sixty pound」读 60，「sixty」不读）。
    /// ⛔ 别收 ton / pony / monkey / score（Cockney 切口；ton 与 score 在普通句子里另有意思）、⛔ 裸 grand
    /// （「grand total 45」「the Grand Hotel 200」）。
    static let latinMoneyNouns: [(word: String, value: Double, needsCount: Bool)] = [
        ("fiver", 5, false), ("tenner", 10, false), ("toonie", 2, false), ("loonie", 1, false),
        ("grand", 1000, true),
    ]

    /// 冠词 + 币种词 = 1（「a quid」「a buck」）。⛔ `pound` 不在：「a pound of apples」是重量。
    static let articleOneCurrencyWords: Set<String> = ["quid", "buck", "dollar", "euro"]

    /// 便士 / 分那一档的单位词（×0.01）。⚠️ 只在英文数词后面才认（「fifty p」「twenty pence」）。
    static let latinMinorUnitWords: Set<String> = ["p", "pence", "cents", "cent"]

    /// 数字**前面**紧跟着它就不是钱的字。
    static let nonMoneyPrefixes: [String] = ["第", "no.", "#"]

    /// 金额上限。⚠️ 不是业务规则，是**坏值闸门**：一个 10 位数几乎一定是被误读的
    /// 电话号码或订单号，而它进了账本会把那个月的合计整条毁掉。
    static let maxAmount: Double = 1_000_000_000

    /// 一句话里所有像金额的 token（原样串，按出现顺序）。
    ///
    /// ⚠️ 输入应当是 `dayPrior` **剪掉日期短语之后**的句子（见 `dayPrior` 的碑）。
    /// ⭐ 2026-09-06 起 token 是**用户写的那个金额的原样**（可能带 `k` / `万` / `块5` / `p` /
    ///    中文数词），⛔ 别拿它直接喂 `AmountFieldText.parse` —— 读数走 `amountValue` /
    ///    `amountCandidates`（碑在那两个函数上）。
    static func amountTokens(in text: String) -> [String] {
        amountCandidates(in: text).map(\.token)
    }

    /// ⭐⭐ **句子链路专用的金额读法**（2026-09-06 AI 接口审计批）。
    ///
    /// `AmountFieldText.parse` 是**表单输入框**那一份口径（全 App 唯一，⛔ 不动）：它把逗号
    /// 一律当小数点（德/法区键盘打出来的就是它），所以「1,200」在它眼里是 1.2 ——
    /// 对一个输入框是对的（没人在输入框里打千分位），对**用户打的一句话**恰恰相反：
    /// 「new laptop from Currys 1,200」「机票花了 1,200 元」实跑全部读成 1.2（语料
    /// `lb-*-amt-thousands` / `le-zh-amt-comma-thousand`），而 1.2 会带着小数点进账本。
    /// ⇒ 千分位 / `k` / `万` / `千` / `块5` / 便士 `p` / 中文数词**只在这条句子链路上认**，
    ///    判据全在 `amountCandidates` 里，⛔ 别往 `AmountFieldText` 回灌。
    ///
    /// 认得的形状（一个 token 只认一种，⛔ 别叠加）：
    ///  · 千分位 `1,200` / `1,234,567` / `1,200.50`（**逗号分组恰好三位**才算；`12,40` 仍是小数）；
    ///    ⚠️ 点号千分位 `1.200` ⛔ 不认（英区 1.2 / 德区 1200 无从分辨，照旧走 parse）；
    ///  · `1.2k` / `2k`（`k` 紧贴数字、后面不接字母：`2kg` / `2km` 先被量词表挡下）；
    ///  · `15万` / `1万5` / `1 万 2` / `3千` / `1千5`（万后单个数码 = 千位，千后单个数码 = 百位）；
    ///  · `5块5` / `32块5`（块后**紧贴**一个数码 = 一角位；`5块 5 个` 不算）；
    ///  · `30p`（英国便士：`p` 紧贴数字、后面不接字母、整数）；
    ///  · 中文数词 `一百块` / `两百五` / `十块五` / `三千`（碑在 `cjkAmountNumber`）。
    /// 读不出给 nil（`amountValue("abc") == nil`）。
    static func amountValue(_ token: String) -> Double? {
        let candidates = amountCandidates(in: token)
        guard candidates.count == 1 else { return nil }
        return candidates[0].value
    }

    /// 钱的单位（中文数词后面跟着它才算钱）。⚠️ 与 `LedgerQueryRules` 的币种表**不是一回事**：
    /// 这里只回答「这个数词是不是钱」，币种由 `currencyPrior` 另判；
    /// 所以 ¥/￥ 在这儿收得（它只说明是钱，不说明是哪支币）。
    static let cjkMoneyUnits: [String] = ["块钱", "块", "元", "圆", "镑", "欧", "刀", "美金", "美元",
                                          "日元", "港币", "人民币", "英镑", "欧元", "¥", "￥",
                                          // ⭐ 2026-09-07：粤语「蚊」= 元（「食饭五十蚊」）。只说是钱、不说哪支币
                                          //   （港币 / 人民币 / 澳门元共用，与 ¥ 同一条裁定）。
                                          "蚊"]

    /// 钱的单位**全集** = 上面那张表 ∪ 币种表里的中日韩说法（港元 / 港纸 / 泰铢 / 新台币…，
    /// `LedgerQueryRules.cjkCurrencyAliases`）—— 「五十港元」「两百泰铢」此前中文数词那一半读不出
    /// （2026-09-07）。长的在前（「块钱」先于「块」）。
    static let cjkMoneyUnitsAll: [String] = {
        var out = cjkMoneyUnits
        for alias in LedgerQueryRules.cjkCurrencyAliases where !out.contains(alias) { out.append(alias) }
        return out.sorted { $0.count != $1.count ? $0.count > $1.count : $0 < $1 }
    }()

    /// 中文数词后面跟着它就**不是钱**的字（除 `nonMoneySuffixes` 之外再补一张）。
    /// ⚠️ 「米 / 天 / 晚 / 周」在数码那张表里刻意不收（「小米 3000」「30 天猫」，碑在那儿），
    ///    而中文数词后面它们只可能是单位（「三千米」「三天」「两周」）—— 两张表各贴各的病例。
    static let cjkNumeralNonMoneySuffixes: [String] = ["米", "克", "升", "天", "晚", "周", "岁",
                                                       "楼", "号", "点", "折", "成", "倍", "元店"]

    /// 中文数词 → 数（2026-09-06 审计批）。`一百` / `两百五` / `一千二` / `一万五` / `三千` /
    /// `十五` / `两万三千`。读不出给 nil。
    ///
    /// ⚠️ 与 `cjkNumber`（次数那一半，≤ 99）**刻意分开**：那一份的上限是次数的世界
    /// （「二十次」），而钱要认到万位；两份判据各自的上限就是各自的裁定，⛔ 别合并。
    /// ⚠️ 尾随的单个数词按**下一位**读（「两百五」= 250、「一千二」= 1200、「一万五」= 15000），
    ///    这是口语的口径；「两百零五」= 205 走「零」那条。
    static func cjkAmountNumber(_ text: String) -> Double? {
        let chars = Array(text)
        guard !chars.isEmpty, chars.count <= 8 else { return nil }
        func digit(_ ch: Character) -> Int? { cjkDigitWords.first { $0.word == ch }?.value }
        let units: [Character: Double] = ["十": 10, "百": 100, "千": 1000, "万": 10_000]
        var total = 0.0        // 已经落定的部分
        var section = 0.0      // 万以下的累计（遇到「万」整体乘上去）
        var pending: Int?      // 刚读到、还没配上单位的个位数
        var lastUnit: Double?  // 最近一个单位（尾随数词按它的下一位读）
        var sawZero = false
        for ch in chars {
            if ch == "零" { sawZero = true; continue }
            if let d = digit(ch) {
                guard pending == nil else { return nil }        // 「三五」不是数
                pending = d
                continue
            }
            guard let unit = units[ch] else { return nil }
            if unit == 10_000 {
                let head = section + Double(pending ?? (section == 0 ? 1 : 0))
                guard head > 0 else { return nil }
                total += head * unit
                section = 0; pending = nil; lastUnit = unit; sawZero = false
                continue
            }
            // 「十五」= 15：十前面没有数词时当 1。百/千前面必须有数词。
            let d: Double
            if let p = pending { d = Double(p) } else if unit == 10 { d = 1 } else { return nil }
            section += d * unit
            pending = nil; lastUnit = unit; sawZero = false
        }
        if let p = pending {
            if let unit = lastUnit, !sawZero {
                // 尾随数词：「两百五」= 250、「一千二」= 1200、「一万五」= 15000；「十五」的 5 是个位。
                section += Double(p) * (unit == 10 ? 1 : (unit == 10_000 ? 1000 : unit / 10))
            } else {
                section += Double(p)
            }
        }
        let value = total + section
        guard value > 0 else { return nil }
        return value
    }

    /// 一句话里所有像金额的候选：**原样 token + 读出来的数**，按出现顺序。
    /// `amountTokens` / `amountValue` / `resolve` 全部从这里出（一份判据）。
    static func amountCandidates(in text: String) -> [(token: String, value: Double)] {
        amountCandidateSpans(in: text).map { ($0.token, $0.value) }
    }

    /// 同 `amountCandidates`，另带每个候选在 `text` 里的**位置**（UTF-16 区间）。
    /// ⭐ 第 7 轮修补（B097 ① 审查第六轮 blocker）：收入形状要知道「哪几个数是钱」—— 判据就是这一份候选本身
    ///    （碑在 `incomeMoneyUnits`），⛔ 不另写一份「像不像钱」。⚠️ 只是把原来函数体的返回值多带一个区间（逐行同一份判据），
    ///    `amountCandidates` 的读法与顺序零改动。
    static func amountCandidateSpans(in text: String) -> [(range: NSRange, token: String, value: Double)] {
        struct Hit { let range: NSRange; let token: String; let value: Double; let bareCount: Bool }
        let ns = text as NSString
        var hits: [Hit] = []
        // ⭐ B069 cc-09：被单价量词挡掉的件数先记在这里，等全部金额候选读完再决定留不留（碑在 `unitPriceMeasureWords`）。
        var unitCounts: [(range: NSRange, token: String, value: Double, measure: String)] = []

        // ——— 数码那一半 ———
        // ⚠️ 与 `DraftAudit.moneyMentions` 的正则**刻意不同**（那边还要认空格千分位，
        //    因为小票上真的那么印）：用户在键盘上打的一句话里没有空格千分位，
        //    而认了它会把「Tesco 12 34」粘成一个假的 1234。
        let pattern = #"\d[\d.,]*\d|\d"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        var consumedUpTo = 0
        let dates = absoluteDateRanges(in: text)
        for m in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            if dates.contains(where: { NSIntersectionRange($0, m.range).length > 0 }) { continue }
            let raw = ns.substring(with: m.range)
            let start = m.range.location
            var end = start + m.range.length
            // 被前一个候选吃掉的尾数（「1万5」的 5、「5块5」的第二个 5）。
            if start < consumedUpTo { continue }

            // 日期/时间/比例：**紧邻**（⛔ 不跳空白）`/ - :` 的数字不是钱
            // ——「3/5」「12:30」「7-Eleven」的那个 7 全在这里被挡掉。
            let before = start > 0 ? ns.substring(with: NSRange(location: start - 1, length: 1)) : ""
            let after = end < ns.length ? ns.substring(with: NSRange(location: end, length: 1)) : ""
            if "/-:".contains(before) || "/-:".contains(after) { continue }

            // 量词 / 日期单位 / 序数前缀：⚠️ **要跳过中间的空白**。
            // 用户打的是「买了 2 杯咖啡花了 16」和「第 3 笔」—— 只看紧邻那一个字符时
            // 那个空格会让 `2` 和 `3` 双双活成金额，整句落到 `.multipleAmounts` 被误拒
            // （本机实测撞到过，⛔ 别改回单字符比较）。
            //
            // ⭐⭐ **币种全名压过量词单字**（2026-08-19 R-V 补，多笔探针 round2 §7-① 当场打出来的）。
            // 病例是「**面馆 26 人民币**」：`nonMoneySuffixes` 里有「人」，于是 `26` 后面跟着的
            // 「人民币」被读成量词短语 ⇒ 这一句**一个金额 token 都扫不出来** ⇒ 用户拿到一张
            // 没有金额的草稿，而屏幕上明明写着 26。⚠️ 同族第二例：「500 **日元**」撞「日」。
            // ⭐ 判据是「量词命中 **且** 币种词没命中才丢」—— 币种说法是**全名**（人民币/日元/pounds），
            //    量词是**单字**（人/日/个），全名赢。这条**不许**削弱真量词那道防线：
            //    「请了 3 个人吃饭 200」的 `3` 后面是「个人…」，起手不是任何一个币种全名 ⇒ 照丢
            //    （`LedgerSentenceAmountTests.quantifiersAreNotMoney` 是它会红的读者）。
            // ⭐ 2026-09-06：`moneyTailOverrides`（「份子」）与币种全名同一档豁免。
            let tail = ns.substring(from: end).trimmingCharacters(in: .whitespaces).lowercased()
            // ⭐ 2026-09-07：三道豁免合成一份 `tailStartsWithQuantifier`（第三道是「日用 / 人情 / 月卡」这类
            //   以单位字开头的别的词，碑在 `cjkUnitFalseFriends`）。
            if tailStartsWithQuantifier(tail) {
                // ⭐ B069 cc-09：单价 × 件数（「3 杯咖啡每杯 5 块」）的件数先记下来，收尾时「每 + 同一个量词」后面
                //   紧跟着钱才留成候选 ⇒ `.multipleAmounts`（碑在 `unitPriceMeasureWords`）。「每 2 杯」的 2 不是件数。
                let headTrimmed = ns.substring(to: start).trimmingCharacters(in: .whitespaces)
                if !headTrimmed.hasSuffix("每"), let measure = unitPriceCountMeasure(tail: tail),
                   let count = AmountFieldText.parse(raw), count > 0, count <= maxAmount {
                    unitCounts.append((m.range, raw, count, measure))
                }
                continue
            }
            // ⭐⭐ 次数量词（W1）：「3 次 / 一节课 / 10 sessions」里的那个数是**次数**，不是钱。
            // ⚠️⚠️ 判据**与读次数那一半同一张表**（`sessionCountSuffixesCJK/Latin`）——
            //   ⛔ 别在这里另抄一份词：两份表漂了就会出现「草稿卡上印着次数 3、
            //   同一句话又把 3 数成第二个金额 ⇒ 整句落 `.multipleAmounts` 被误拒」，
            //   而那是一次**看不出病因**的拒绝（卡上明明已经读对了）。
            // ⚠️ 这里**不给币种全名开豁免口**（上一条 R-V 那道口子的对称问题）：
            //   六支币种的说法（£/欧元/pounds/人民币/日元/francs…）没有一个以
            //   次/节/堂/课时/time/session/class/lesson 起手，开一个用不上的口子
            //   只会让下一个读者以为这里有过一次判据冲突。
            if startsWithSessionCountSuffix(tail) { continue }
            let head = ns.substring(to: start).trimmingCharacters(in: .whitespaces).lowercased()
            if nonMoneyPrefixes.contains(where: { head.hasSuffix($0) }) { continue }
            // ⭐ 乘号（W1）：「健身房 ×3 花了 300」里的 3 同上。
            //   ⚠️ 它**不能**并进 `nonMoneyPrefixes` —— 那张表按裸 `hasSuffix` 判，理由见
            //   `endsWithSessionMultiplier` 上那块碑（Netflix / Monoprix 的金额会整条消失）。
            if endsWithSessionMultiplier(head) { continue }

            // ⭐ 基数：千分位（逗号分组恰好三位）先于 `AmountFieldText.parse`（碑在 `amountValue`）。
            var value: Double?
            var groupedEUR = false
            if AssistantRouterRules.icuHit(#"^[0-9]{1,3}(?:\.[0-9]{3})+$"#, raw),
               (AssistantRouterRules.icuHit(#"^\s*(?:€|eur\b|euros?\b)"#, ns.substring(from: end))
                || AssistantRouterRules.icuHit(#"(?:€|\beur)\s*$"#, ns.substring(to: start))) {
                groupedEUR = true
                value = Double(raw.replacingOccurrences(of: ".", with: ""))
            } else if raw.icuRange(of: #"^\d{1,3}(,\d{3})+(\.\d{1,2})?$"#, options: .regularExpression) != nil {
                value = Double(raw.replacingOccurrences(of: ",", with: ""))
            } else {
                value = AmountFieldText.parse(raw)
            }
            guard var amount = value, amount.isFinite, amount > 0 else { continue }
            // 明确欧元点分组的 token 携带同值规范数串，避免多轮离开币种上下文后变回小数。
            var token = groupedEUR ? raw.replacingOccurrences(of: ".", with: "") : raw
            let isPlainInteger = raw.allSatisfy(\.isNumber)

            // ⭐ 后缀（只认一种）。`immediate` = 紧贴数字的那一段（不跳空白）；`spaced` = 跳过空白。
            let immediate = ns.substring(from: end)
            func letterFollows(_ s: Substring) -> Bool {
                guard let c = s.first else { return false }
                return c.isLetter && c.isASCII
            }
            func extend(_ extra: String, _ multiply: Double, _ add: Double = 0) {
                token = raw + extra
                amount = amount * multiply + add
                end += (extra as NSString).length
            }
            if let c = immediate.first, c == "k" || c == "K",
               !letterFollows(immediate.dropFirst()) {
                extend(String(c), 1000)
            } else if isPlainInteger,
                      let g = immediate.icuRange(of: #"^\s+grand(?![A-Za-z])"#,
                                              options: [.regularExpression, .caseInsensitive]) {
                // ⭐ 「2 grand」= 2000（2026-09-07）：与 `k` 同一档的英文千位说法。⚠️ 只认贴在数后面的整词
                //   grand（「grand total 45」「the Grand Hotel 200」前面没有数，不动）；数词在前的「two grand」
                //   走下面英文数词那一半（`latinMoneyNouns`）。
                extend(String(immediate[g]), 1000)
            } else if isPlainInteger,
                      let noun = latinMoneyNouns.first(where: { !$0.needsCount && immediate.icuRange(
                          of: #"^\s+"# + $0.word + #"s(?![A-Za-z])"#,
                          options: [.regularExpression, .caseInsensitive]) != nil }),
                      let r = immediate.icuRange(of: #"^\s+"# + noun.word + #"s(?![A-Za-z])"#,
                                              options: [.regularExpression, .caseInsensitive]) {
                // ⭐ 「2 fivers」= 10、「3 toonies」= 6（2026-09-07）：件数 × 面值。补之前「2 fivers for the raffle」
                //   实跑读成 2（静默错数）。
                extend(String(immediate[r]), noun.value)
            } else if let c = immediate.first, c == "p" || c == "P", isPlainInteger,
                      !letterFollows(immediate.dropFirst()) {
                extend(String(c), 0.01)
            } else if let c = immediate.first, c == "块",
                      let d = immediate.dropFirst().first, d.isNumber, d.isASCII,
                      let dv = d.wholeNumberValue,
                      !(immediate.dropFirst(2).first.map { $0.isNumber || $0 == "." || $0 == "," } ?? false) {
                extend("块" + String(d), 1, Double(dv) / 10)
            } else if let c = immediate.first, c == "块",
                      let d = immediate.dropFirst().first, let dv = cjkDigitWords.first(where: { $0.word == d })?.value,
                      !(immediate.dropFirst(2).first.map { ch in cjkDigitWords.contains { $0.word == ch } || "十百千万".contains(ch) } ?? false) {
                extend("块" + String(d), 1, Double(dv) / 10)
            } else {
                // 「15万」「1 万 2」「3千」「1千5」——万/千前面可以隔空白，后面可跟**一个**数码。
                let spacedRest = immediate.drop { $0.isWhitespace }
                if let u = spacedRest.first, u == "万" || u == "千" {
                    let unit: Double = u == "万" ? 10_000 : 1000
                    let leading = String(immediate.prefix(immediate.count - spacedRest.count))
                    var extra = leading + String(u)
                    var add = 0.0
                    let afterUnit = spacedRest.dropFirst()
                    let afterUnitTrimmed = afterUnit.drop { $0.isWhitespace }
                    if let d = afterUnitTrimmed.first, d.isNumber, d.isASCII, let dv = d.wholeNumberValue,
                       !(afterUnitTrimmed.dropFirst().first.map { $0.isNumber || $0 == "." || $0 == "," } ?? false),
                       isPlainInteger {
                        extra += String(afterUnit.prefix(afterUnit.count - afterUnitTrimmed.count)) + String(d)
                        add = Double(dv) * unit / 10
                    }
                    // ⚠️ 「千米 / 千克」是量词（上面已经挡掉，这里只会走到真的「千」）。
                    extend(extra, unit, add)
                }
            }
            guard amount <= maxAmount else { continue }
            consumedUpTo = end
            hits.append(Hit(range: NSRange(location: start, length: end - start), token: token,
                            value: amount, bareCount: isPlainInteger && token == raw))
        }

        // ——— 中文数词那一半（2026-09-06）———
        // 「一百块」「两百五买了双鞋」「奶茶 十块五」：一个数码都没有，上面那条一个 token 都扫不出。
        // ⚠️ 只有两种情形算钱：① 后面紧跟钱的单位（块/元/镑…）；② 数词本身到了百位
        //    （含 百/千/万）**且**后面不是量词/单位。「两杯」「三个人」「第三笔」「十次」都不是钱。
        let cjkDigits = String(cjkDigitWords.map(\.word))
        if let cjkRegex = try? NSRegularExpression(pattern: "(?<![" + cjkDigits + "十百千万零\\d])[" + cjkDigits + "十百千万零]+") {
            for m in cjkRegex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                let start = m.range.location
                var end = start + m.range.length
                if hits.contains(where: { NSIntersectionRange($0.range, m.range).length > 0 }) { continue }
                let numeral = ns.substring(with: m.range)
                guard let base = cjkAmountNumber(numeral) else { continue }
                let immediate = ns.substring(from: end)
                var amount = base
                var token = numeral
                var isMoney = false
                // ⚠️ 「六百多」「三百来块」「一百几」是**约数**，不是一个数（审计盲测 bu-sh-01：
                //    「买了两罐奶粉六百多」期望 amount=nil）——读成 600 就是多写一个用户没说的数。
                if let next = immediate.first, "多来几余".contains(next) { continue }
                // ⚠️ 钱单位后面**不许再接汉字**（钱 / 毛 / 角 除外）：「这一块不要了」「两块蛋糕 20」
                //    「十元店」里的块/元是量词或店名的一部分（inv-zh-097 实跑读出一个 1.0）。
                func unitStandsAlone(after unitLength: Int) -> Bool {
                    guard let next = immediate.dropFirst(unitLength).first else { return true }
                    if "钱毛角".contains(next) { return true }
                    return !(next.isLetter && !next.isASCII)
                }
                if immediate.hasPrefix("块"),
                   let d = immediate.dropFirst().first,
                   let dv = d.isASCII ? d.wholeNumberValue : cjkDigitWords.first(where: { $0.word == d })?.value,
                   !(immediate.dropFirst(2).first.map { $0.isNumber || "十百千万".contains($0) } ?? false) {
                    token += "块" + String(d); amount += Double(dv) / 10
                    end += ("块" + String(d) as NSString).length; isMoney = true
                } else if let unit = cjkMoneyUnitsAll.first(where: { immediate.hasPrefix($0) }),
                          // ⚠️ 「一刀」是习语（砍一刀 / 一刀切），不是一美元 —— 碑在 `LedgerQueryRules.numberBoundCurrencyMentions`。
                          !(unit == "刀" && numeral == "一"),
                          unitStandsAlone(after: unit.count) {
                    token += unit; end += (unit as NSString).length; isMoney = true
                } else if numeral.contains(where: { "百千万".contains($0) }) {
                    let tail = immediate.trimmingCharacters(in: .whitespaces).lowercased()
                    let blocked = tailStartsWithQuantifier(tail)
                        || cjkNumeralNonMoneySuffixes.contains(where: { tail.hasPrefix($0) })
                        || startsWithSessionCountSuffix(tail)
                    isMoney = !blocked
                } else if !(start > 0 && ns.substring(with: NSRange(location: start - 1, length: 1)) == "每"),
                          let measure = unitPriceCountMeasure(tail: immediate.trimmingCharacters(in: .whitespaces).lowercased()),
                          base > 0, base <= maxAmount {
                    // ⭐ B069 cc-09：数词那一半的同一条（「三杯咖啡每杯五块」）—— 件数先记下来，收尾时再判
                    //   （碑在 `unitPriceMeasureWords`）。⚠️ 「每一杯」里那个「一」是「每一」的一部分，不是件数（⛔ 不算）。
                    unitCounts.append((m.range, numeral, base, measure))
                }
                guard isMoney, amount > 0, amount <= maxAmount else { continue }
                hits.append(Hit(range: NSRange(location: start, length: end - start), token: token,
                                value: amount, bareCount: false))
            }
        }
        // ——— 英文数词 / 钱的名词那一半（2026-09-07，碑在 `latinAmountNumber` / `latinMoneyNouns`）———
        // 「Sixty pound of diesel」「twelve quid for lunch」「two hundred and fifty pounds」「fifty p」：钱的单位在
        // **后面**，往前回溯至多 6 个数词；「car wash fiver」「lent Tom a tenner」「spent a toonie」「five grand」：
        // 名词本身就是数。⚠️ 与数码半边的候选一律不重叠（「2 grand」已由数码半边吃掉）。
        do {
            struct Word { let range: NSRange; let text: String }
            var words: [Word] = []
            if let wordRegex = try? NSRegularExpression(pattern: "[A-Za-z]+") {
                for m in wordRegex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                    words.append(Word(range: m.range, text: ns.substring(with: m.range).lowercased()))
                }
            }
            func adjacent(_ i: Int, _ j: Int) -> Bool {   // words[i] 与 words[j] 之间只有空白 / 连字符
                let gap = NSRange(location: words[i].range.location + words[i].range.length,
                                  length: words[j].range.location - words[i].range.location - words[i].range.length)
                return ns.substring(with: gap).allSatisfy { $0.isWhitespace || $0 == "-" }
            }
            func overlapsExisting(_ range: NSRange) -> Bool {
                hits.contains { NSIntersectionRange($0.range, range).length > 0 }
            }
            func append(from start: Int, to endIndex: Int, value: Double) {
                let range = NSRange(location: words[start].range.location,
                                    length: words[endIndex].range.location + words[endIndex].range.length - words[start].range.location)
                guard !overlapsExisting(range), value > 0, value <= maxAmount else { return }
                hits.append(Hit(range: range, token: ns.substring(with: range), value: value, bareCount: false))
            }
            let numberVocabulary = Set(latinAmountUnits.map(\.word) + ["hundred", "thousand", "and", "a", "an"])
            for (i, word) in words.enumerated() {
                // ① 数词 + 钱的单位（quid / pounds / bucks / dollars / p / pence…）。⚠️ 自带数值的名词先于这一条：
                //    toonie / loonie 同时是 CAD 的别名（币种那一半），这里要按名词读数。
                let isMinor = latinMinorUnitWords.contains(word.text)
                let nounHit = latinMoneyNouns.first { $0.word == word.text || $0.word + "s" == word.text }
                let isPlural = nounHit.map { $0.word + "s" == word.text } ?? false
                if nounHit == nil, LedgerQueryRules.latinCurrencyWords.contains(word.text) || isMinor {
                    var start = i
                    while start > 0, numberVocabulary.contains(words[start - 1].text), adjacent(start - 1, start), i - start < 6 { start -= 1 }
                    var found = false
                    var s = start
                    while s < i, !found {
                        let run = words[s..<i].map(\.text)
                        if run == ["a"] || run == ["an"] {
                            if !isMinor, articleOneCurrencyWords.contains(word.text) { append(from: s, to: i, value: 1); found = true }
                        } else if let value = latinAmountNumber(run) {
                            append(from: s, to: i, value: isMinor ? value / 100 : value); found = true
                        }
                        s += 1
                    }
                    continue
                }
                // ② 自带数值的名词（fiver / tenner / toonie / loonie / a grand / two grand；复数 = 件数 × 面值：
                //    「two toonies」= 4，裸「fivers」不读）。
                guard let noun = nounHit else { continue }
                var count: Double? = nil
                var start = i
                if i > 0, adjacent(i - 1, i) {
                    let prev = words[i - 1].text
                    if prev == "a" || prev == "an" { count = 1; start = i - 1 }
                    else if numberVocabulary.contains(prev) {
                        var s = i - 1
                        while s > 0, numberVocabulary.contains(words[s - 1].text), adjacent(s - 1, s), i - s < 6 { s -= 1 }
                        while s < i, count == nil {
                            if let v = latinAmountNumber(words[s..<i].map(\.text)) { count = v; start = s }
                            s += 1
                        }
                        if count == nil { continue }        // 「three fiver」之类读不通的，不猜
                    }
                }
                if noun.needsCount || isPlural { guard let c = count else { continue }; append(from: start, to: i, value: c * noun.value) }
                else { guard (count ?? 1) == 1 else { continue }; append(from: start, to: i, value: noun.value) }
            }
        }
        hits.sort { $0.range.location < $1.range.location }

        // ⭐ 两段式金额（2026-09-07 盲写 dev 批）：「3 pound 60」「£3 60」「Uber Eats 23 50」= 3.60 / 3.60 / 23.50。
        //    形状：整数 + （一个币种词 | 一个空格）+ **恰好两位**的整数（可带便士 p），且第二段后面不再跟
        //    钱 / 量词 / each。
        //    ⚠️ 与「一句两笔」（「打车42 中午饭58」「lunch 12 dinner 30」）的分界是**相邻**：两个数之间只许是
        //       一个币种词或一个空格，夹了任何别的词都不是两段式（照旧 `.multipleAmounts`）。
        //    ⚠️ 裸空格那一档再加一道：第一段 ≥ 10 或前面贴着币种符号 —— 「dinner for 2 20 quid」「3 20 each」
        //       里的个位数是件数，「个位数 + 两位数」正是「件数 + 单价」的形状，⛔ 不合并（照旧误拒，看得见）；
        //       两位数起的整数后面紧跟恰好两位数，在自然语言里没有第二种读法。
        do {
            func twoPart(_ a: Hit, _ b: Hit) -> Hit? {
                guard a.bareCount, a.value >= 1 else { return nil }
                let bRaw = ns.substring(with: b.range)
                guard bRaw.icuRange(of: #"^\d{2}[pP]?$"#, options: .regularExpression) != nil,
                      let minor = Int(bRaw.prefix(2)) else { return nil }
                let aEnd = a.range.location + a.range.length
                let gap = ns.substring(with: NSRange(location: aEnd, length: b.range.location - aEnd))
                let gapWord = gap.trimmingCharacters(in: .whitespaces).lowercased()
                let beforeA = a.range.location > 0
                    ? ns.substring(with: NSRange(location: a.range.location - 1, length: 1)) : ""
                let currencyBetween = !gapWord.isEmpty && gap.first?.isWhitespace == true && gap.last?.isWhitespace == true
                    && LedgerQueryRules.latinCurrencyWords.contains(gapWord)
                // ⛔⛔ 2026-09-08 对抗验伪：裸空格档**只留**「前面贴着币种符号」（「£3 60」）—— 「第一段 ≥ 10」那条路
                //    挡得住「件数 + 单价」，挡不住「总额 + 小费 / 份额 / 找零」：「spent 40 quid 15 on drinks」→ 40.15、
                //    「paid 20 10 of which was tip」→ 20.1、「Tesco 12 34」→ 12.34（:706 那块碑点名不许粘的句子）。
                //    「Uber Eats 23 50」这种裸空格句**不救**（语料改成期望 multipleAmounts）。
                let bareGap = gap == " " && "£$€".contains(beforeA)
                guard currencyBetween || bareGap else { return nil }
                let after = ns.substring(from: b.range.location + b.range.length)
                    .trimmingCharacters(in: .whitespaces).lowercased()
                // 币种词档的第二段后面必须是句末或标点（「20 quid 10 for Tom」「20 quid 10 beers」照旧 multipleAmounts）。
                if currencyBetween, let first = after.first, !first.isPunctuation { return nil }
                if !after.isEmpty {
                    if LedgerQueryRules.startsWithCurrencyWord(after) || tailStartsWithQuantifier(after)
                        || startsWithSessionCountSuffix(after)
                        || after.icuRange(of: #"^(each|apiece|per)(?![a-z])"#, options: .regularExpression) != nil { return nil }
                }
                // ⚠️ 靠币种符号才合并的「£3 60」把符号一并收进 token：这个串还会被 `amountValue` 原样重读
                //    （多轮补丁 / 确认卡），不带符号的「3 60」读不回 3.60。
                let start = (gap == " " && a.value < 10) ? a.range.location - 1 : a.range.location
                let range = NSRange(location: start, length: b.range.location + b.range.length - start)
                return Hit(range: range, token: ns.substring(with: range),
                           value: a.value + Double(minor) / 100, bareCount: false)
            }
            var i = 0
            while i + 1 < hits.count {
                if let merged = twoPart(hits[i], hits[i + 1]) { hits.replaceSubrange(i...(i + 1), with: [merged]) }
                else { i += 1 }
            }
        }

        // ⭐ B069 cc-09（第二稿收窄，碑在 `unitPriceMeasureWords`）：件数只在「每（一）+ 同一个量词」后面**紧跟着一个
        //    已经认作钱的候选**时才留成候选（「3 杯咖啡每杯 5 块」⇒ 3 与 5 ⇒ `.multipleAmounts`）。
        //    「每份送一杯饮料」「每杯都加了燕麦奶」「每盒 250 毫升」的「每 X」后面不是钱 ⇒ 件数照旧不算，那一句只有一个金额。
        //    ⚠️ 钱的判据就是上面三段读出来的候选本身（⛔ 不另写一份「像不像钱」）。
        if !unitCounts.isEmpty {
            let pricedMeasures = Set(hits.compactMap { eachMeasurePrecedingPrice(at: $0.range.location, in: ns) })
            var kept = false
            for count in unitCounts where pricedMeasures.contains(count.measure)
                && !hits.contains(where: { NSIntersectionRange($0.range, count.range).length > 0 }) {
                hits.append(Hit(range: count.range, token: count.token, value: count.value, bareCount: false))
                kept = true
            }
            if kept { hits.sort { $0.range.location < $1.range.location } }
        }

        // ⭐ 「3 coffees 9.60」「2 pints 9.40」（2026-09-06，语料 le-en-count-*）：恰好两个候选、
        //    第一个是 1…20 的裸整数、紧跟一个 ≥3 字母且以 s 结尾的英文词（复数名词）、
        //    第二个带小数点或币记号 ⇒ 第一个是件数。⚠️ 形状故意收得很窄：第一个数前面
        //    不许有币记号（「£3 pints」），第二个必须**长得像钱**（「2 Pizzas 30」照旧两笔被拒）——
        //    这一族的失败方向是「挑错一个数」，比误拒贵，宁可只认最像的那一种。
        // ⚠️ 「3 coffees at 3.20 each」是**单价 × 件数**（在案裁定：不算总价）—— 启发式不碰，照旧两笔被拒；
        //    否则卡上会印一个 3.20 的「总价」。判据在 `mentionsUnitPrice`（第六稿起含六语「每人」说法）。
        if hits.count == 2, hits[0].bareCount, let n = Int(hits[0].token), (1...20).contains(n), !mentionsUnitPrice(text) {
            let afterFirst = ns.substring(from: hits[0].range.location + hits[0].range.length)
            let beforeFirst = hits[0].range.location > 0
                ? ns.substring(with: NSRange(location: hits[0].range.location - 1, length: 1)) : ""
            let pluralWord = afterFirst.icuRange(of: #"^ [A-Za-z]{2,}s\b"#, options: .regularExpression) != nil
            let secondStart = hits[1].range.location
            let beforeSecond = secondStart > 0
                ? ns.substring(with: NSRange(location: secondStart - 1, length: 1)) : ""
            let secondLooksMoney = hits[1].token.contains(".") || hits[1].token.contains(",")
                || "£$€¥￥".contains(beforeSecond)
            if pluralWord, secondLooksMoney, !"£$€¥￥".contains(beforeFirst) {
                hits.removeFirst()
            }
        }
        return hits.map { ($0.range, $0.token, $0.value) }
    }

    /// ⭐⭐ AW6 ㊱ / ㊲（D-50 / D-51，2026-11-02）：这个金额候选是**名字里的一串数码**吗 —— 是 ⇒ ⛔ 不是这句话的钱。
    /// 判据：数码**前面或后面紧贴一个拉丁字母**（U77Ben / Person201 / Boots No7 / 7Eleven / O2）。「拉丁字母」与上面 `amountCandidateSpans`
    /// 里 `letterFollows` 同一个口径（`isLetter && isASCII`）⇒ 中日韩字贴着数照旧是钱（星巴克3镑）。
    /// 例外 —— 贴着的是钱的记号 ⇒ 照旧是这句话的金额：数码后面紧跟的字母以币种说法开头（3EUR / 30quid / 10euros）、
    /// 或数码前面紧贴一个货币符号（£3coffee）。
    /// ⚠️⚠️ ⛔ **金额读法本身不调它**（`amountCandidateSpans` / `amountCandidates` / `amountTokens` 一个字没动）：那是全 App 的读法，
    ///    记账那一跳把名字里的数读成金额是 1.0 已知（D-51）。今天两个读者，各自只在自己那一层不把名字里的数当「这句话的钱」：
    ///    · `EntryEditRules.scopeMerchant`（㊱）—— 单笔定位：名字里的数不拿去比商户格（病例与「为什么前后都认、为什么这两条例外」的取舍碑在那里）；
    ///    · `AssistantDeltaSchema.saidAmount`（㊲）—— 周期账金额兜底：名字里的数不算「原话里恰好一个钱数」里的那一个。
    /// 入参：`amountCandidateSpans` 给的候选区间换成的 `Range`，`text` 是读出那批候选的同一个串。
    static func digitsBelongToLatinName(_ range: Range<String.Index>, in text: String) -> Bool {
        func latinLetter(_ c: Character) -> Bool { c.isLetter && c.isASCII }
        func digit(_ c: Character) -> Bool { c.isASCII && c.isNumber }
        guard !range.isEmpty else { return false }
        let gluedBefore = range.lowerBound > text.startIndex && digit(text[range.lowerBound])
            && latinLetter(text[text.index(before: range.lowerBound)])
        let gluedAfter = range.upperBound < text.endIndex && digit(text[text.index(before: range.upperBound)])
            && latinLetter(text[range.upperBound])
        guard gluedBefore || gluedAfter else { return false }
        // 钱的记号 ①：数码后面紧跟的那串字母以币种说法开头 —— 判据整条转调金额读法那道量词闸认「数后面是钱」的同一份（⛔ 不另抄币种表）。
        if LedgerQueryRules.startsWithCurrencyWord(String(text[range.upperBound...]).lowercased()) { return false }
        // 钱的记号 ②：数码前面紧贴一个货币符号 —— 按 Unicode 类别认，同 `incomeAmountSpanIsMarked` 的 `isCurrencySymbol`（⛔ 不另抄符号表）。
        if range.lowerBound > text.startIndex {
            let mark = text[text.index(before: range.lowerBound)]
            if mark.unicodeScalars.count == 1, mark.unicodeScalars.first?.properties.generalCategory == .currencySymbol {
                return false
            }
        }
        return true
    }

    /// `tail`（数字后面那一段，已 trim + lowercase）是不是以这个量词**作为一个词**开头。
    ///
    /// ⭐ 拉丁量词要过词边界（§7-62，口径逐字照 `LedgerQueryRules.startsWithCurrencyWord`：
    /// **只有 ASCII 字母破边界，数字与汉字都算边界**）——`2 nights` 的 `nights` 是量词，
    /// `40 nightclub` 的 `night` 不是；判反任何一边都是**静默吞掉一个真金额**。
    /// 中文量词与 `%` 仍按裸前缀：汉字本身就是边界（「3 个人」的「个」后面跟着「人」照样命中）。
    static func quantifierHit(_ suffix: String, tail: String) -> Bool {
        guard tail.hasPrefix(suffix) else { return false }
        let isLatinWord = suffix.contains { $0.isASCII && $0.isLetter }
        if isLatinWord, let next = tail.dropFirst(suffix.count).first,
           next.isLetter, next.isASCII {
            return false
        }
        return true
    }

    // MARK: 4.3b 次数（课时卡的「几次」，W1 —— ⭐ 也全部代码侧，模型一个字都不给）
    //
    // ⭐⭐ **为什么这一格也不过模型**（与金额那一半逐字同一条理由，⛔ 别再推一遍）：
    //  · 一句话里可以有两个数（「3 天前上了 2 节课 200」），而 R-D 那条碑已经立过
    //    「模型分不清哪个数是哪一格」；
    //  · 次数是**写进账本的一个数**：编出来的次数会让储值卡那条
    //    `共 N 次 · 已用 M 次 · 还剩 K 次` 当场算不平（`StoredValueBalance.Card`），
    //    而那三个数在屏幕上长得完全正常；
    //  · 而代码真的做得到：用户说的是「一节课 / 3 次 / ×10 / 10 sessions」，形状有限。
    // ⛔ **别把它加进 `LedgerSentenceSchema.fieldPlans`**：加回去 = 评测台 golden 全量重录，
    //    且失败方向从「少读一格（草稿卡上看得见）」变成「多写一个用户没说过的数」。
    //
    // ⚠️ **这条链路只读「几」，⛔ 不读「几什么」**：`unit` 由代码钉死成
    //    `Transaction.sessionUnit`（整段裁定在那个常量上，含开自由单位的前置条件）。
    //    也就是说这里**结构上**不可能让模型/用户往库里写一个自由文本单位。
    //
    // ⚠️ 与手动表单那一行的分工：这里出的是**预填值**，落库的符号与闸门仍然全部在
    //    `StoredValueBalance.sessionCount`（⛔ 这里不许再判一遍符号）。
    //
    // ⭐ **W4（2026-08-19）起两个落库点都接上了**（这里原来写的是 W1-B 那半程的边界：
    //    「表单的预填与快捷指令的落库都还没接、一句话记账今天仍然记不上次数」—— 已过期，2026-10-18 订正）。
    //    这一格经 `TransactionDraft.quantity` 交接：① `AddTransactionFormView.init(draft:token:)` 拿它预填
    //    「次数」那一行；② `LogSentenceIntent` 先在确认框上印一行、再传给 `saveAndFinish`；
    //    草稿卡（`SmartSettingsView.logCard`）也印。往返读者是 `SessionCountHandoffTests`，
    //    整段碑在 `TransactionDraft.quantity` 上。
    //    ⚠️ 原来那条纪律的**实质**照旧：确认面上印出来的每一格都必须落得进库
    //    （印了而落不进库，就是「卡上说 3 次、库里一次都没有」）—— R-M4 为档位那一格立过同一条碑
    //    （`LedgerSentenceExtractor` 的模块闸）。

    /// 次数上限。⚠️ 与 `maxAmount` 同族的**坏值闸门**，不是业务规则：
    /// 一张四位数次数的课时卡不存在，而那种数多半是被误读的年份或门店号。
    /// ⚠️ 正则那一侧已经把阿拉伯数码限死在 3 位，这一道是给中文数词（「九十九」）
    /// 与乘号那两支兜的 —— 三支入口共用一个上限，⛔ 别分成三个数。
    static let maxSessionCount: Double = 999

    /// 数字**后面**紧跟着它就是「次数」的量词（CJK 半边）。
    ///
    /// ⚠️⚠️ 收词标准与档位词表（`kindMarkers`）逐字相同：**这个字跟在一个数后面时，
    /// 句子几乎一定在数「次」**。宁可漏、⛔ 不可滥 —— 漏了是少一格预填（表单里打一个数），
    /// 滥了是往账本里写一个用户没说过的数。
    /// ⛔ 裸「课」不收（「3 课」没人这么说，而「3 节课 / 3 课时」两种写法这里都收着）。
    /// ⛔ 「个 / 杯 / 份」这些通用量词一个不收：它们数的是东西不是次数，
    ///    而它们已经在 `nonMoneySuffixes` 里挡着自己那个数了。
    static let sessionCountSuffixesCJK: [String] = ["次", "节", "堂", "课时"]

    /// 同上，拉丁半边。⚠️⚠️ **中英同批收** —— 「只加中文」这条纪律在本仓复发过七次。
    ///
    /// ⚠️ **有序：族内长的在前**（`times` 必须先于 `time` 被咬掉）。判据是整词
    /// （右侧要过词边界，见 `startsWithSessionCountSuffix`），所以单复数各写一条。
    /// ⛔ 通用的 `pcs / items / people` 一个不收（那是 §7-62 的账，与次数不是一族）。
    static let sessionCountSuffixesLatin: [String] = [
        "times", "time", "sessions", "session",
        "classes", "class", "lessons", "lesson",
    ]

    /// 「×3 / x10」那一族的乘号。⚠️ ASCII 那两个的词边界纪律见
    /// `endsWithSessionMultiplier`（本仓「字母词过词边界」那一族的第六个实例）。
    static let sessionCountMultipliers: [String] = ["×", "✕", "✖", "x", "*"]

    /// 中文数词的个位。⚠️ 「零」不收：「零次」与「没说次数」在账本里是同一件事
    /// （`StoredValueBalance.sessionCount` 把 0 折成 nil 是同一条裁定）。
    static let cjkDigitWords: [(word: Character, value: Int)] = [
        ("一", 1), ("两", 2), ("二", 2), ("三", 3), ("四", 4),
        ("五", 5), ("六", 6), ("七", 7), ("八", 8), ("九", 9),
    ]

    /// 英文数词。⚠️⚠️ **⛔ 冠词 `a` / `an` 刻意不收**（W1 裁定，写下来免得下一轮反复问）：
    /// 中文的「一」是**数词**、英文的 `a` 是**冠词**，收冠词不是「收数词」的对称面。
    /// 病例：「£30 for a class package of 10 sessions」——「a class」先命中就读成 1，
    /// 而真话是 10。⇒ 「took a class」这一句读不出次数是**在案的、有意的**漏，
    /// 落点是表单里那一行照旧空着（打一个 1 即可），⛔ 不是猜一个数。
    static let latinNumberWords: [(word: String, value: Int)] = [
        ("one", 1), ("two", 2), ("three", 3), ("four", 4), ("five", 5),
        ("six", 6), ("seven", 7), ("eight", 8), ("nine", 9), ("ten", 10),
    ]

    /// 「一 / 十 / 十五 / 二十 / 二十三」→ 数。读不出给 nil。⚠️ 上限 99（两位）——
    /// 再大的次数没人用中文数词说，而多认一档就多一片误读面。
    static func cjkNumber(_ text: String) -> Int? {
        let chars = Array(text)
        guard !chars.isEmpty, chars.count <= 3 else { return nil }
        func digit(_ ch: Character) -> Int? { cjkDigitWords.first { $0.word == ch }?.value }
        // 不含「十」：只可能是一个个位数（「三」）。
        guard let tenIndex = chars.firstIndex(of: "十") else {
            guard chars.count == 1, let value = digit(chars[0]) else { return nil }
            return value
        }
        // 「十」只许出现一次（「十十」不是数）。
        guard chars.lastIndex(of: "十") == tenIndex else { return nil }
        let head = chars[chars.startIndex..<tenIndex]
        let tail = chars[chars.index(after: tenIndex)...]
        let tens: Int
        if head.isEmpty { tens = 1 }                                   // 「十五」= 15
        else if head.count == 1, let value = digit(head[head.startIndex]) { tens = value }
        else { return nil }
        let ones: Int
        if tail.isEmpty { ones = 0 }                                   // 「二十」= 20
        else if tail.count == 1, let value = digit(tail[tail.startIndex]) { ones = value }
        else { return nil }
        return tens * 10 + ones
    }

    /// 五条正则（⛔ **别合并成一条**：合并出来的那条半年后没人读得懂它到底认不认得
    /// 哪一种写法 —— 同 `AssistantLexiconL10n.daysAgoPatterns` 那块碑）。
    /// ⚠️ 捕获组 1 恒是**那个数**（阿拉伯数码 / 中文数词 / 英文数词三选一）。
    ///
    /// ⭐ 词边界在这里是**逐条写死的 lookaround**，判据与 `LedgerWordBoundary.strict`
    /// 对齐（`\p{L}` ↔ `isLetter`、`\d` ↔ ASCII 数码）：`occursAsWord` 回答的是
    /// 「这个词在句子里某处以词的样子出现过吗」，而这里要的是**这一处**的左右邻居，
    /// 那个函数答不了。⛔ 别为了「复用」把它硬套进来。
    static var sessionCountPatterns: [String] {
        let number = #"\d{1,3}(?:[.,]\d{1,2})?"#
        let cjkNumber = "[" + String(cjkDigitWords.map(\.word)) + "十]{1,3}"
        let latinNumber = latinNumberWords.map(\.word).joined(separator: "|")
        let cjkSuffix = sessionCountSuffixesCJK.joined(separator: "|")
        let latinSuffix = sessionCountSuffixesLatin.joined(separator: "|")
        let asciiMultiplier = sessionCountMultipliers.filter { $0.allSatisfy(\.isASCII) }
            .map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "|")
        let signMultiplier = sessionCountMultipliers.filter { !$0.allSatisfy(\.isASCII) }
            .map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "|")
        return [
            // ① 「3 次 / 一节课 / 二十次」——数在前、量词在后（CJK 半边）。
            //    ⛔ 不要求词边界：汉字之间本来就没有词边界可言（同 `occursAsWord`
            //    对非拉丁候选的让步）；左边只挡「另一个数字」（`1 3 次` 里的 1）。
            #"(?<![\d.,])("# + number + "|" + cjkNumber + #")\s*(?:"# + cjkSuffix + ")",
            // ② 「10 sessions」——数码 + 拉丁量词。⚠️ 右侧要过词边界（`3 sessional`），
            //    左侧只挡数字：⛔ 不挡字母/汉字，否则「上了3 sessions」这种混写读不出来。
            #"(?<![\d.,])("# + number + #")\s*(?:"# + latinSuffix + #")(?![\p{L}])"#,
            // ③ 「ten classes」——英文数词 + 拉丁量词。**两侧都要过词边界**：
            //    `often classes` 里夹着 `ten`（R-V 那条纪律的同族第七个实例）。
            #"(?<![\p{L}])("# + latinNumber + #")\s*(?:"# + latinSuffix + #")(?![\p{L}])"#,
            // ④ 「×3 / ✕10」——乘号在前。⛔ 这一支**不要求**左侧词边界：
            //    「健身房×3」左边贴着汉字，而这三个符号不会出现在任何店名里。
            //    ⚠️ 左边是不是一个**数**由 `multiplierPatternIndices` 那道 Swift 侧闸判
            //    （「2 x 15」那一族，碑在 `numberPrecedesMultiplier` 上）。
            "(?:" + signMultiplier + #")\s*("# + number + #")(?![\d.,])"#,
            // ⑤ 「x3 / *3」——同上，但 ASCII 那两个**必须**过左侧词边界。
            //    ⚠️ 不过边界的代价是 `Netflix 10.99` 被读成「乘 10.99」（P9 语料
            //    `s-recurring-en`、`s-fr-bare` 的 `Monoprix 12,40` 是同一族）。
            #"(?<![\p{L}\d])(?:"# + asciiMultiplier + #")\s*("# + number + #")(?![\d.,])"#,
        ]
    }

    /// 上面那张表里**乘号那两支**的下标（④⑤）。
    ///
    /// ⚠️ 它们比另外三支多一道 Swift 侧闸（`numberPrecedesMultiplier`）——
    /// ⛔ 那道闸没法写进正则：ICU 的定长回顾断言表达不了「跳过任意空白再看前一个字」，
    /// 而写成变长的那几种写法半年后没人读得懂它到底认不认得哪一种。
    static let multiplierPatternIndices: Set<Int> = [3, 4]

    /// 乘号**左边**是不是一个数（「2 x 15」「3 × 4.50」那一族）。
    ///
    /// ⭐⭐ **这道闸挡的是本轮唯一一个「把明确拒绝换成静默错账」的形状**（W1-B 实测发现）：
    /// 「2 x 15」是**件数 × 单价**，不是「上了 15 次」。没有这道闸时 ——
    ///  · 次数被读成 **15**（一个用户没说过的数）；
    ///  · 更贵的是**金额**：`amountTokens` 会把 `15` 当成次数丢掉，于是整句只剩 `2`
    ///    ⇒ 这一笔以 **£2** 落进草稿（改动前它是 `["2","15"]` 两个候选 ⇒
    ///    `.multipleAmounts` 一次**看得见的拒绝**）。
    /// ⛔ 从「看得见的拒绝」退成「看不见的错数」是本仓排第一的失败方向
    /// （文件头那三条实测、`maxAmount` 那道坏值闸、金额不给模型 —— 全是同一条）。
    ///
    /// ⚠️ 判据两侧都要：读次数那一半（`sessionCountPrior` 用它筛掉 ④⑤ 的命中）
    /// 与金额那一半（`endsWithSessionMultiplier`）**共用这一个函数** ——
    /// ⛔ 别在其中一处修完就走：只修一半的下场是「次数不读了、金额还是错的」。
    ///
    /// - Parameter head: 乘号**之前**那一段原文（⛔ 不是归一化串 —— 空白是判据的一部分）。
    static func numberPrecedesMultiplier(_ head: String) -> Bool {
        // ⚠️ 只跳空白：「2 x」跳过去看见 `2`（是数 ⇒ 拦），
        //    「健身房 x」跳过去看见「房」（不是数 ⇒ 放行，那才是「×3」的用法）。
        guard let last = head.reversed().first(where: { !$0.isWhitespace }) else { return false }
        // ⚠️ 只认 **ASCII 数码**：中文数词（「两 x 15」）本仓从没见过这种混写，
        //    而 `isNumber` 对「两」是 false、对「二」也是 false，写它只会给人错觉。
        return last.isASCII && last.isNumber
    }

    /// 一句话里说了「几次」。nil = 这句话没说（表单那一行照旧从空白起步）。
    ///
    /// ⚠️ 输入应当是 `dayPrior` **剪掉日期短语之后**的句子（同 `amountTokens`）——
    /// ⛔ 顺序倒过来的话，「3 天前上了一节课」里的 3 会先被 ① 读成三次。
    ///
    /// ⭐⭐ **读出两个不一样的数 ⇒ 整格作废**（⛔ 不挑一个）：与 `unsupported` 对
    /// 「一句话里好几个金额」的处置同一条纪律。⚠️ 两处读出**同一个数**不算冲突
    /// （「上了 3 次课 x3」这种复述照常成立）。
    static func sessionCountPrior(_ text: String) -> Double? {
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        var readings: [Double] = []
        for (index, pattern) in sessionCountPatterns.enumerated() {
            guard let regex = try? NSRegularExpression(pattern: pattern,
                                                       options: [.caseInsensitive]) else { continue }
            for match in regex.matches(in: text, range: full) where match.numberOfRanges > 1 {
                // ⚠️ 乘号那两支：左边是一个数就不是「×3」，是「件数 × 单价」——
                //    整段理由在 `numberPrecedesMultiplier` 上（本轮唯一那个
                //    「明确拒绝退成静默错账」的形状）。
                if multiplierPatternIndices.contains(index),
                   numberPrecedesMultiplier(ns.substring(to: match.range.location)) { continue }
                guard let value = sessionCountValue(ns.substring(with: match.range(at: 1))),
                      value.isFinite, value > 0, value <= maxSessionCount else { continue }
                readings.append(value)
            }
        }
        guard let first = readings.first, readings.allSatisfy({ $0 == first }) else { return nil }
        return first
    }

    /// 「3」/「3,5」/「一」/「二十」/「three」→ 数。
    ///
    /// ⚠️ 阿拉伯数码那一档走 `AmountFieldText.parse`（全 App 唯一一份「输入框里那串字
    /// 怎么读回一个数」的口径，德区键盘打出来的是「0,5」）—— ⛔ 别在这里另写 `Double(...)`。
    static func sessionCountValue(_ raw: String) -> Double? {
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return nil }
        if let value = cjkNumber(clean) { return Double(value) }
        let lowered = clean.lowercased()
        if let word = latinNumberWords.first(where: { $0.word == lowered }) {
            return Double(word.value)
        }
        return AmountFieldText.parse(clean)
    }

    /// tail（一个数**后面**那一段，已 trim + 小写）起手是不是一个次数量词。
    ///
    /// ⚠️ 拉丁词要过**右侧词边界**（`3 timepiece` 起手是 `time`、`3 sessional`
    /// 起手是 `session`）—— R-V 那条 `LedgerWordBoundary` 纪律；
    /// CJK 词不要求（汉字之间没有词边界可言，同 `occursAsWord` 的让步）。
    static func startsWithSessionCountSuffix(_ tail: String) -> Bool {
        if sessionCountSuffixesCJK.contains(where: { tail.hasPrefix($0) }) { return true }
        // ⚠️ 表内**长的在前**，所以第一个前缀命中的就是该判的那个词（`times` 先于 `time`）。
        guard let word = sessionCountSuffixesLatin.first(where: { tail.hasPrefix($0) }) else {
            return false
        }
        guard let next = tail.dropFirst(word.count).first else { return true }
        return !(next.isLetter || next.isNumber)
    }

    /// head（一个数**前面**那一段，已 trim + 小写）是不是以「×N」那一族的乘号收尾。
    ///
    /// ⚠️⚠️ **ASCII 的 `x` / `*` 必须过词边界，这是本函数存在的全部理由**：
    /// `nonMoneyPrefixes` 那张表按裸 `hasSuffix` 判，把 `x` 丢进去的那一刻
    /// **`Netflix 10.99` 与 `Monoprix 12,40` 的金额会整条消失**（两句都在 P9 语料里，
    /// 后者是 `s-fr-bare`）。这正是 `LedgerWordBoundary` 那块碑上「字母词过词边界」
    /// 那一族的第六个实例（前五个：`Asda`⊃`as`、`laptop upgrade`⊃`top up`、
    /// `Europa 2024`⊃`euro`、`liquid`⊃`quid`、`Franco Manca`⊃`franc`）。
    /// ⚠️ 非 ASCII 的 `×`/`✕`/`✖` 不要求边界：它们不会出现在任何店名里，
    /// 而「健身房×3」左边贴着的是汉字。
    static func endsWithSessionMultiplier(_ head: String) -> Bool {
        guard let marker = sessionCountMultipliers.first(where: { head.hasSuffix($0) }) else {
            return false
        }
        let beforeMarker = String(head.dropLast(marker.count))
        // ⚠️⚠️ **先问「左边是不是一个数」**：「2 x 15」「3 × 4.50」是件数 × 单价，
        //    那个 15 是钱，⛔ 不许当次数丢掉（整段理由在 `numberPrecedesMultiplier` 上）。
        //    ⭐ 这一问在 ASCII/非 ASCII 两支**之前**：`×` 同样会被这么用。
        if numberPrecedesMultiplier(beforeMarker) { return false }
        guard marker.allSatisfy(\.isASCII) else { return true }
        guard let before = beforeMarker.last else { return true }
        return !(before.isLetter || before.isNumber)
    }

    // MARK: 4.4 商户那一格的闸门（⭐ 自由 String 是这条链路唯一的漏斗口）

    /// ⚠️⚠️ **闸门形状与 R-D/R-E 有一处根本不同，改之前先读懂**：
    /// 那两轮的第 ④ 条要求商户前面紧跟一个**地点介词/范围词**（在 / 所有 / at / from），
    /// 因为查账与改账的句子会把商户标成一个地方或一批账。**记账的句子不长这样** ——
    /// 「星巴克 32」里 `星巴克` 前面什么都没有，那正是本轮的门面句。照抄那一条
    /// 会把整条链路废掉。
    ///
    /// 所以这里的判据换成**「出现在原话里 + 词边界」**（派工点名的那一条）加五道否决：
    ///  ① 子串（⚠️ **允许等于整句**，见下面那段碑）；
    ///  ② **词边界**：拉丁候选两侧不许是字母/数字（挡「Star」从「Starbucks」里切一半下来）；
    ///  ③ 不是纯数字（挡把金额灌进商户格）、也不含任何一个金额 token；
    ///  ④ 不是账本单位词（`LedgerEditRules.ledgerNouns`）、不是分类名；
    ///  ⑤ 不夹「记 / 花了 / spent」这类**动作词**（挡「星巴克花了」整条被灌进来）。
    ///
    /// ⛔ **不复用 `LedgerEditRules.containsControlMarker`**（本机推演，别「顺手统一」）：
    ///    那张并集里有 `ever`（于是 `Everyman Cinema` 被整个划掉）与时段词。在改账链路上
    ///    代价是一次明确拒绝，而在**记账**链路上代价是「这家店你永远记不了」——
    ///    同一道闸在两条链路上的成本不是一个量级。这里只收下面这张窄表。
    static let logActionWords: [String] = AssistantLexiconL10n.merge(base: [
        "记一笔", "记账", "记下", "花了", "花掉", "付了", "买了", "充值", "消费了", "花销",
        "spent", "paid", "bought", "log a", "log an", "add an expense",
        // ⭐ R-M4：四个档位动词也是动作词（评测台 P9 实测：「健身卡充了 500」的商户格
        //   被灌成「健身卡充了」、「借给张三 500」被灌成「借给张三」—— 动词进了店名，
        //   而借贷那格的脏名字会分裂对手方的桶）。⚠️ 借贷的干净对手方由
        //   `loanCounterparty` 切段先验负责，这里只负责把脏候选挡下。
        "充了", "存了", "垫了", "借给", "topped up", "top up", "put aside", "set aside",
        "expensed", "lent",
        // ⭐ 波 3 · B3-06：人情那一族的动作词。⚠️ 与上面那四个档位动词同一条理由 ——
        //   模型在「给小张随了 800 的份子」上给的商户格是「小张随了」（动词进了人名），
        //   而人名是人情/借贷那两族的**分桶键**：脏名字会把同一个人劈成两个桶。
        "随了", "随份子", "gave a gift",
    ], AssistantLexiconL10n.sLogActionWords)

    static func sanitizedMerchant(_ raw: String?,
                                  in utterance: String,
                                  categories: [String] = [],
                                  amountTokens: [String] = []) -> String? {
        guard let raw else { return nil }
        var clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // ⭐ **剥边**（2026-09-08 盲写 dev 批）：候选是「名字 + 已知的非名字尾巴」/「非名字前缀 + 名字」
        //   时先剥成名字（病例、形状与护栏逐字在 `trimmedMerchant` 上）。
        //   ⚠️⚠️ **摆在闸链最前面是判据的一部分**（同改动词那侧 `snappedMerchant` 的姿势）：剥出来的头
        //   照旧重走 ①–⑥ —— 「Dinner at Nando's with Tom, 48 quid, we split it」剥成「Nando's」之后
        //   还要过词边界与金额 token 那两道；剥完站不住的头在 `trimmedMerchant` 里就落 nil
        //   （⛔ 不回退成原串：「和小王吃饭」剥掉「吃饭」剩「和小王」不是店名，原串也不是）。
        //   40 字上限判在剥完之后的值上（上限要判在最终会进商户格的那个串上）。
        guard let trimmed = trimmedMerchant(clean, amountTokens: amountTokens) else { return nil }
        clean = trimmed
        guard !clean.isEmpty, clean.count <= 40, !merchantIsOnlyContext(clean, in: utterance) else { return nil }
        // 纯数字/标点不是店名（多半是被灌进来的金额）。
        guard clean.contains(where: { $0.isLetter }) else { return nil }

        // ① ⚠️⚠️ **这里刻意允许「候选 == 整句」**，与 R-D/R-E 那两条闸相反 ——
        //    P9 实测打出来的：一句「星巴克」（用户只报了店名、金额随后补）里，
        //    商户**就是**整句话，而「候选必须比原话短」会把它整条否掉，
        //    落点是一张「没读到商户」的卡，而屏幕上明明只写着一个店名。
        //    ⭐ 那两条链路要挡的「整句话灌进来」在这里由**另外两道闸**接住：
        //    ③ 候选不许含金额 token、⑤ 候选不许夹动作词 —— 一句真正的记账话
        //    （「在星巴克花了 32 块」）两条各中一枪。查/改那两条链路没有这两道闸，
        //    所以它们只能靠长度，这里不必。
        let haystack = AssistantRouterRules.normalize(utterance)
        let needle = AssistantRouterRules.normalize(clean)
        guard !needle.isEmpty, needle.count > 1, needle.count <= haystack.count else { return nil }
        guard haystack.contains(needle) else { return nil }
        // ② ⭐ 右侧贴着数字不破边界（2026-09-08）：「costa4.50」「Pret4.50」里模型给的 `costa` / `Pret`
        //    是对的，修前被 `.strict` 按「后面贴着 4」整格丢掉（语料 le-en-merchant-glued / lb-en-nospace
        //    实跑 merchant=<nil>）。左侧照旧 `.strict`、右侧贴着字母照旧破（碑在 `occursAsWord` 的
        //    `digitsMayFollow` 参数上）。
        guard merchantOccursAsSaid(clean, in: utterance) else { return nil }          // ②
        for token in amountTokens {                                                                  // ③
            // ⭐ 2026-09-06：两个方向都挡 —— 候选含着金额 token（「星巴克32」）照旧；候选是金额
            //   token 的**一段**（「一百块」里的「百块」，模型在「星巴克一百块」上真给过）也不是店名。
            let normalizedToken = AssistantRouterRules.normalize(token)
            if needle.contains(normalizedToken) || normalizedToken.contains(needle) { return nil }
        }
        guard !LedgerEditRules.ledgerNouns.contains(where: {                                        // ④
            AssistantRouterRules.normalize($0) == needle
        }) else { return nil }
        guard !categories.contains(where: {
            AssistantRouterRules.normalize($0) == needle
        }) else { return nil }
        guard !logActionWords.contains(where: {                                                     // ⑤
            needle.contains(AssistantRouterRules.normalize($0))
        }) else { return nil }
        // ⑥ 礼物名词不是店名（2026-09-06）：模型在「wedding gift 100 for Sam」上给的商户是「wedding gift」，
        //    在「给小张随了 800 的份子」上给过「份子」—— 以礼物名词**结尾**（或整个就是它）的候选否掉，
        //    让 `giftCounterparty` 兜底。⚠️ 只看结尾：「The Gift Shop」「Gift Card」是店 / 商品，照旧放行。
        guard !giftNounWords.contains(where: {
            let noun = AssistantRouterRules.normalize($0)
            return needle == noun || needle.hasSuffix(noun)
        }) else { return nil }
        return clean
    }

    static func purchaseDetailsAreUnknown(_ text: String) -> Bool {
        let phrases = ["具体买的什么", "想不起买了什么", "不知道买了什么", "forgot what i bought", "don\'t remember what i bought", "all i have is the memo", "j\'ai oublié ce que", "empfänger fehlt", "empfaenger fehlt", "no recuerdo en qué", "não me lembro do que"]
        return phrases.contains { occursAsWord($0, in: text) }
    }

    /// 地点/活动只作背景时不是商户。按语法框架判断，不列城市名或擅自认一个经营主体。
    static func merchantIsOnlyContext(_ candidate: String, in text: String) -> Bool {
        if purchaseDetailsAreUnknown(text) { return true }
        let escaped = NSRegularExpression.escapedPattern(for: candidate)
        let generic = ["conference", "meeting", "business trip", "holiday", "vacation", "wedding", "honeymoon", "renovation", "trip", "会议", "出差", "旅游", "旅行", "婚礼", "蜜月", "装修", "conférence", "réunion", "mariage", "voyage de noces", "rénovation", "dienstreise", "konferenz", "hochzeit", "flitterwochen", "renovierung", "reunión", "conferencia", "boda", "luna de miel", "reforma", "reunião", "viagem", "casamento", "lua de mel", "obras"]
        var eventName = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        for tail in [" costs", " expenses", " spending", "的花费", "花费", "的开销", "开销", "的钱", "费用", "支出", " gastos", " despesas", " frais", " ausgaben"] where eventName.lowercased().hasSuffix(tail) {
            eventName = String(eventName.dropLast(tail.count)).trimmingCharacters(in: .whitespaces)
        }
        if generic.contains(where: { AssistantRouterRules.normalize($0) == AssistantRouterRules.normalize(eventName) }) { return true }
        // ⛔ v30（2026-10-31）：这里不再查 `latinMerchantStopNames`。那张表是「拉丁兜底先验」（`latinMerchantPrior`，模型整格留空时才轮到）
        //   自己的停用词；放在这里就管到了所有 `sanitizedMerchant` 读者 —— 多轮「店名改成 AA」、英文真商户 AA（§7-111 明令照收）、
        //   改账范围「all the Monzo ones」都被丢掉（`LedgerSentenceFieldGateTests` / `AiAuditEditTargetKindTests`）。
        let unknownRecipient = ["不知道商户", "不记得店名", "想不起店名", "具体买的什么", "recipient is missing", "don't remember the shop", "forgot the merchant", "empfänger fehlt", "empfaenger fehlt", "oublié ce que", "no recuerdo en qué", "não me lembro do que"]
        if unknownRecipient.contains(where: { occursAsWord($0, in: text) }) { return true }
        let patterns = [
            #"(?:在|去|到|从)\s*"# + escaped + #"\s*(?:出差|旅游|旅行|开会|参会)"#,
            #"\b(?:in|en|em|à|a|nach)\s+"# + escaped + #"\b\s*(?:for\s+(?:(?:a|the)\s+)?(?:conference|meeting)|on\s+(?:(?:a|the)\s+)?(?:business\s+)?(?:trip|holiday)|pour\s+(?:une?\s+)?(?:conférence|réunion)|auf\s+dienstreise|para\s+(?:uma?\s+)?(?:conferencia|reuni[oóã]n?))"#,
            #"\b(?:during|after|before|pendant|während|durante|depois de)\s+(?:(?:the|a|le|la|une?|der|die|das|el|o|uma?)\s+)?"# + escaped + #"\b"#,
        ]
        return patterns.contains { AssistantRouterRules.icuHit($0, text) }
    }

    /// 拉丁店名贴着中文介词/消费动词时仍能提供原话证据；长拉丁单词的一部分仍不放行。
    static func merchantOccursAsSaid(_ merchant: String, in text: String) -> Bool {
        if occursAsWord(merchant, in: text, digitsMayFollow: true) { return true }
        guard merchant.contains(where: { $0.isASCII && $0.isLetter }) else { return false }
        var cursor = text.startIndex
        while cursor < text.endIndex, let hit = text.range(of: merchant, options: [.caseInsensitive], range: cursor..<text.endIndex) {
            let head = String(text[..<hit.lowerBound])
            let tail = String(text[hit.upperBound...])
            let left = hit.lowerBound == text.startIndex
                || head.last.map { !$0.isLetter && !$0.isNumber } == true
                || ["在", "去", "到", "从", "于"].contains(where: head.hasSuffix)
            let right = tail.isEmpty || tail.first.map { !$0.isLetter || $0.isNumber } == true
                || ["买", "花", "付", "消费", "购物", "刷", "吃", "喝"].contains(where: tail.hasPrefix)
            if left && right { return true }
            cursor = hit.upperBound
        }
        return false
    }

    /// 无分隔 AA 只识别原金额边界并禁止自动共享；汉字前缀本身不证明商户。
    /// 商户仍须独立来自模型原话格或既有先验，再走同一证据门。
    static func gluedAAPrefix(in text: String) -> String? {
        let pattern = #"^\s*([\p{Han}]{2,20})[aA]{2}\s*(?=[0-9])"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let hit = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(hit.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }

    static func hasGluedAA(in text: String) -> Bool { gluedAAPrefix(in: text) != nil }

    /// ⭐⭐ **B097 ⑥：拉丁字母店名的兜底先验**（2026-10-19 assistant-1）。
    ///
    /// 病例（现行 AFM 3 golden `scripts/ailab/golden/P9.txt` 两条 FAIL，宿主 Core Advanced 档）：「ontem gastei 32 no Starbucks」
    /// （s-pt-spent）、「在 Starbucks 花了 120 泰铢」（s-thb-zh）—— 模型把商户格留空，草稿卡上「商户待补充」，而屏幕上明明写着 Starbucks。
    /// ⇒ 只在**模型那一格过完闸仍是空的**（借贷对手方、礼物对手方也都落空）时，补一个**地点介词后面紧跟的、大写字母起头的拉丁名字**：
    ///    中文 在 / 去 / 到 / 从，英文 at / @，法 chez，德 bei / beim，葡 no / na / nos / nas（`merchantPlacePrepositions`）。
    ///    名字 = 连续几个大写起头的词（中间可夹 `&`：「Marks & Spencer」「H&M」「Pret A Manger」），然后整条重走 `sanitizedMerchant` 那六道闸。
    /// 「证据不明就不填」四条（`LatinMerchantPriorTests` 钉着反例）：
    ///  · 句里这样的名字**不止一个**（「在 Tesco 和 Lidl 一共花了 80」）⇒ 不填（⛔ 别挑一个）；
    ///  · 名字是币种 / 月份 / 星期 / 节日 / 付款方式（「在 Apple Pay 上付了」「at Christmas」「at GBP rate」）⇒ 不填；
    ///  · 名字前面不是地点介词（「with Tom」「for Sam」「和 Tom」「Starbucks 4.50」句首那个）⇒ 不填（句首大写只说明是句首）；
    ///  · **只认「店里 / 某人那儿」的介词**：⛔ 英文 in、法 à / au / aux、德 im / in、西 en、葡 em 不收 —— 那几个后面常常是城市 / 国家 / 「Urlaub」
    ///    （第 4 轮修补换成盲写 dev r4 的病例：「Lunch in London on Monday, £14」「Montag in Leipzig Parkhaus 6 €」「Fotocopias en la uni, 1,50 €」
    ///    「Flights to Iceland, £230」—— 城市 / 学校 / 目的地，⛔ 不是店名），
    ///    西语因此一个介词都没收（「gasté 20 en Zara」照旧交给模型那一格，README「等你一句话」）。
    /// ⚠️ 已知代价（README 风险段）：葡语 no / na 后面是带冠词的城市名时（「32 no Porto」）会把城市当店名；德语名词一律大写，「beim Arzt」
    ///    这类一类店 / 一类人的名词靠 `latinMerchantStopNames` 挡一部分 —— 卡上看得见、能改，而它只在模型整格留空时才轮到。
    /// ⚠️ 这张介词表**刻意不进** `AssistantLexiconL10n` 的词块：西语那一格是空的（词块要求四门语言都有词），空着才是判据。
    static let merchantPlacePrepositions: [String] = [
        "在", "去", "到", "从", "at", "@",
        "chez",                       // fr
        "bei", "beim",                // de
        "no", "na", "nos", "nas",     // pt（em + 冠词；⛔ 裸 em 不收）
    ]

    /// 名字不能是这些（小写比）：付款方式、ATM、节日、App 自己的名字、单字母代词。币种 / 月份 / 星期另查。
    static let latinMerchantStopNames: Set<String> = [
        "apple pay", "google pay", "paypal", "visa", "mastercard", "amex", "american express", "alipay", "wechat", "wechat pay",
        "venmo", "cash app", "revolut", "monzo", "starling", "atm", "app", "siri", "smart tally", "aa", "i", "ok", "id",
        "christmas", "xmas", "easter", "halloween", "thanksgiving", "new year", "new year's", "boxing day", "black friday",
        "weihnachten", "ostern", "noël", "noel", "pâques", "paques", "navidad", "natal", "páscoa", "pascoa",
        // 亲属称呼（「bei Oma」「chez Maman」「at Mum's」—— 德语名词一律大写，大写说明不了是店名）
        "mum", "mum's", "mom", "mom's", "dad", "dad's", "oma", "opa", "mama", "papa", "mutter", "vater", "eltern", "freunden",
        "maman", "mamie", "papi", "mamá", "papá", "mãe", "pai", "avó", "avô",
        // ⭐ 第三轮审查修补（审查证据目录 `docs/validation/release-followup-2026-10-11/round2-2026-10-18/assistant-1/review-fix-r3/named.md` 的 `rv-lm1` 组）：大写了也不是店名的**普通名词 / 时间**（只会让先验少填一格 = 交回模型那一格）——
        //    英文口语里顺手大写的地点 / 钟点（「coffee at Uni £3」「lunch at Work £8」「taxi at Midnight £25」）；德语名词一律大写，
        //    「beim Arzt 20 €」「Termin beim Friseur 35 €」「beim Bäcker」是一类人 / 一类店，⛔ 不是哪一家（`latinMerchantPrior` 碑上「德语名词一律大写」那条代价的补丁）。
        "uni", "work", "home", "school", "college", "church", "office", "gym", "midnight", "noon", "lunch", "lunchtime", "dinner",
        "breakfast", "brunch", "night", "weekend",
        "arzt", "ärztin", "aerztin", "zahnarzt", "tierarzt", "hausarzt", "doktor", "friseur", "frisör", "frisoer", "bäcker", "baecker",
        "metzger", "fleischer", "optiker", "apotheke", "kiosk", "späti", "spaeti", "imbiss", "italiener", "griechen", "chinesen", "inder",
        "türken", "tuerken", "asiaten", "markt", "wochenmarkt", "flohmarkt", "bahnhof", "flughafen", "tankstelle", "post", "arbeit",
        "schule", "nachbarn", "freund", "freundin", "kollegen", "chef",
    ]
    /// 名字后面紧跟着这些词 ⇒ 说的是某人的家 / 聚会（「at Tom's place」「at Tom's party」「在 Tom 家」），⛔ 不是店名。
    static let latinMerchantHomeFollowers = #"^\s*(?:place|house|flat|home|party|birthday|wedding|do|room|家|那里|那儿)"#

    static func latinMerchantPrior(_ body: String, categories: [String], amountTokens: [String]) -> String? {
        let preps = merchantPlacePrepositions.sorted { $0.count > $1.count }
        let cjk = preps.filter { !($0.first?.isASCII ?? false) && $0 != "@" }
            .map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")
        let latin = preps.filter { ($0.first?.isASCII ?? false) || $0 == "@" }
            .map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")
        // ⚠️ 名字里只收拉丁字母 / 数字 / ' & . -（⛔ `\p{L}`：中文句子里「在Tesco买了30块」会把汉字一起吞进名字）。
        let name = #"([A-ZÀ-ÖØ-Ý][A-Za-zÀ-ÖØ-öø-ÿ0-9'’&.-]*(?:\s+(?:&\s+)?[A-ZÀ-ÖØ-Ý][A-Za-zÀ-ÖØ-öø-ÿ0-9'’&.-]*)*)"#
        let pattern = #"(?:(?:"# + cjk + #")\s*|(?:^|(?<=[\s(（,，]))(?i:"# + latin + #")\s+)"# + name
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        var found: [String] = []
        let ns = body as NSString
        for m in regex.matches(in: body, range: NSRange(location: 0, length: ns.length)) {
            var cand = ns.substring(with: m.range(at: 1))
            let following = ns.substring(from: m.range(at: 1).location + m.range(at: 1).length)
            if following.icuRange(of: latinMerchantHomeFollowers, options: [.regularExpression, .caseInsensitive]) != nil { continue }
            while let last = cand.last, ".,;:!?'’-".contains(last) { cand.removeLast() }
            guard !cand.isEmpty else { continue }
            let lowered = cand.lowercased()
            if latinMerchantStopNames.contains(lowered) { continue }
            if LedgerQueryRules.currencyMentions.keys.contains(cand.uppercased()) && cand.count == 3 { continue }
            if LedgerQueryRules.latinCurrencyWords.contains(lowered) { continue }
            if AssistantDeltaSchema.monthNames.contains(lowered) || ["may", "mai", "mayo", "maio"].contains(lowered) { continue }
            if weekdayWords.contains(where: { $0.word.lowercased() == lowered }) { continue }
            guard let clean = sanitizedMerchant(cand, in: body, categories: categories, amountTokens: amountTokens) else { continue }
            if !found.contains(where: { AssistantRouterRules.normalize($0) == AssistantRouterRules.normalize(clean) }) {
                found.append(clean)
            }
        }
        return found.count == 1 ? found[0] : nil
    }

    /// 商户闸 ⑥ 的礼物名词（碑在 `sanitizedMerchant`）。中英同批。
    static let giftNounWords: [String] = ["gift", "gifts", "present", "presents",
                                          "份子", "红包", "礼金", "随礼", "贺礼", "喜钱", "礼物"]

    /// 候选是不是以**一个词**的样子出现在原话里。
    ///
    /// ⚠️⚠️ 判在**原文**上而不是归一化串上：`AssistantRouterRules.normalize` 把空白
    /// 删光了，而词边界在一个没有空格的串上根本不存在。
    /// ⚠️ 只对**拉丁**候选要求边界 —— 中文/日文词间没有空格，对它们要求词边界
    /// 等于把「星巴克」也否掉（真会发生，这条必须写下来）。
    ///
    /// - Parameter boundary: 哪些字算「破边界」。⚠️ **两档各有各的病例，⛔ 别统一**，
    ///   两档的完整理由写在 `LedgerWordBoundary` 上。默认 `.strict` = 原样行为。
    /// - Parameter digitsMayFollow: **右侧贴着 ASCII 数码不算破边界**（2026-09-08 盲写 dev 批）。默认 false
    ///   = 原样行为，既有调用点零行为改动是结构性的。今天只有商户闸 ② 传 true：「Pret4.50」「tesco20 quid」
    ///   是用户把店名和金额**连着打**了 —— 右边贴着的数字是金额，不是店名的后半截。左侧照旧按 `boundary`
    ///   （「20quid」里的 `quid` 左边贴着 0，仍然不是一个词），右侧贴着**字母**照旧破（`Star`←Starbucks、
    ///   「meeting咖啡68」里的 `meeting` 右边贴着「咖」，本机实测修前修后都是 nil）。
    ///   ⛔ 别把它写成第三档 `LedgerWordBoundary`：它只描述一侧，两档的碑上说了别统一。
    static func occursAsWord(_ candidate: String, in utterance: String,
                             boundary: LedgerWordBoundary = .strict,
                             digitsMayFollow: Bool = false) -> Bool {
        let hay = utterance.lowercased()
        let needle = candidate.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return false }
        // 非拉丁候选：出现即可（见上面那段碑）。
        guard needle.first?.isASCII == true || needle.last?.isASCII == true else {
            return hay.contains(needle)
        }
        func breaksBoundary(_ ch: Character) -> Bool { boundary.breaks(ch) }
        var cursor = hay.startIndex
        while let found = hay.range(of: needle, range: cursor..<hay.endIndex) {
            let beforeOK: Bool = {
                guard found.lowerBound > hay.startIndex else { return true }
                return !breaksBoundary(hay[hay.index(before: found.lowerBound)])
            }()
            let afterOK: Bool = {
                guard found.upperBound < hay.endIndex else { return true }
                let next = hay[found.upperBound]
                if digitsMayFollow, next.isASCII, next.isNumber { return true }
                return !breaksBoundary(next)
            }()
            if beforeOK && afterOK { return true }
            cursor = hay.index(after: found.lowerBound)
            if cursor >= hay.endIndex { break }
        }
        return false
    }

    /// 原话里**唯一**一个以 `prefix` 开头的整词（没有 / 不唯一都回 nil）。
    ///
    /// ⭐ 与 `occursAsWord` 摆在一起是刻意的：两个函数共用**同一份**词边界判据
    /// （`LedgerWordBoundary.breaks`），⛔ 别在这里或调用点另抄一遍切词 ——
    /// 那一族缺陷已经复发过五次，名单在 `LedgerWordBoundary` 的碑上。
    ///
    /// 唯一的调用点是商户闸的**前缀吸附**（`LedgerEditRules.snappedMerchant`，
    /// 病例、方向分析与五条护栏逐字写在那儿）。这里只负责两件事：切词 + 唯一性。
    /// ⚠️ **不唯一就回 nil**，⛔ 不许挑一个最长/最短的 —— 拿不准时的落点必须是拒绝
    ///   （红线：误拒可以接受，静默改错一批账不可以）。
    /// ⚠️ 回的是**原话里那一段的原样大小写**：确认卡上要印它，⛔ 别把用户写的
    ///   `Waterstons` 印成小写。
    static func uniqueWordStartingWith(_ prefix: String, in utterance: String,
                                       boundary: LedgerWordBoundary = .latinLetters) -> String? {
        let head = prefix.lowercased()
        guard !head.isEmpty else { return nil }
        var words: [String] = []
        var current = ""
        for ch in utterance {
            if boundary.breaks(ch) { current.append(ch) }
            else if !current.isEmpty { words.append(current); current = "" }
        }
        if !current.isEmpty { words.append(current) }
        let heads = Set(words.filter { $0.lowercased().hasPrefix(head) && $0.count > head.count })
        guard heads.count == 1 else { return nil }
        return heads.first
    }

    // MARK: 4.4b 商户候选的剥边（2026-09-08 盲写 dev 批：「名字 + 已知的非名字尾巴」那一族）

    /// **剥边**：模型给的商户候选是「名字 + 已知的非名字尾巴」或「已知的非名字前缀 + 名字」时，
    /// 剥掉那几段只留名字；一段都剥不动就**原样交回**（既有候选零行为改动是结构性的），剥过但剩下的头
    /// 站不住（太短 / 半句话）就回 nil —— 拿不准选拒绝：落点是一张没有商户的草稿，用户打一下，
    /// ⛔ 不是一个错店名进账本。
    ///
    /// **病例**（本机实跑 `traces/blind-dev/*.jsonl` + `traces/proto/*.jsonl`，模型原样给的商户格）：
    ///  · 尾巴是**数字**：「淘宝189」（bd-hz-02）、「tesco20」（le-en-merchant-glued-quid）、
    ///    「Nando's 24 with Tom」（lb-en-nandos-with）；
    ///  · 尾巴是**日期词 + 地点**：「costa at the royal yesterday」（bd-edi-04）、「Starbucks by the station」
    ///    （le-en-long）、「昨晚烧烤」（lb-zh-date-zuowan）；
    ///  · 尾巴是**票 / 活动 / 充值动词**：「ttc day pass」（bd-yyz-10）、「欧尚买菜」（lb-zh-cur-oushang-trap）、
    ///    「健身卡充了」（ls-zh-topup-chongle）；
    ///  · 前缀是**「商品 at」**：「MOT at kwik fit」（bd-bhm-03）、「grocries at no frills」（bd-yyz-06）、
    ///    「Dinner at Nando's with Tom, 48 quid, we split it」（ls-en-split-we-split-it）。
    ///
    /// **形状（⛔ 不是通用截断 —— 每一段都得是一个「已知的非名字」）**，按下面的顺序循环剥到不动为止：
    ///  ① 同伴段 `with …`（拉丁整词；⛔ `w` 不收 —— 「Big W」是一家店；中文的「和 / 跟」⛔ 不剥 ——
    ///     「永和大王」「和府捞面」里就夹着它）；
    ///  ② 日期词 —— 整条委托 `dayPrior`（⛔ 别另抄一份日期表），且只剥候选**两端**的；星期词只剥收尾的
    ///     （「Sunday Times」是店名的开头）；拉丁侧切口必须落在词边界上（「Todays Bakery」不剥）；
    ///  ③ 地点短语「at / by + the + ≤ 3 个**全小写**普通名词」收尾（`at the royal` / `by the station`）；
    ///     带大写的（`at the Ivy`）是一家店，不剥、原样交回；⛔ `in / on` 不收（「Cafe on the Green」）；
    ///  ④ 金额尾巴（可带钱的记号：`quid` / `刀` / `£`）——**贴着写**的一律剥（「淘宝189」），
    ///     **隔空格**的只剥拉丁头（「Nando's 24」）且那个数必须是句子里扫出来的金额 token；
    ///     ⛔ 中文头隔空格的不剥：实跑里「X 200」形状的中文候选全是「跟小张借了 200」这种动词短语，
    ///     一句「名字 空格 金额」都没有；⛔ 乘号后面的数不是金额（「健身房 x3」，走 `endsWithSessionMultiplier`）；
    ///  ⑤ 票 / 活动 / 充值动词收尾（拉丁整词、中日韩尾串）—— 三张小表见下，⛔ 不复用整张 `logActionWords`：
    ///     本机实测「以后默认用欧元记账」剥掉「记账」剩的是半句话；⛔ `ticket(s)` 不收：实跑里「return train
    ///     ticket」「gig tickets」剥完剩的都不是店；
    ///  ⑥ 前缀「X at Y」取 Y（Y 不以 `the` 起头、不含数字）—— 记账句里 `at` 后面站的就是店。
    ///
    /// **护栏（`isMerchantHead`）**：剥过之后的头必须 ≥ 3 个拉丁字母或 ≥ 2 个汉字、拉丁 ≤ 4 个词、
    /// 中日韩 ≤ 12 字、不含句读；拉丁不许以功能词收尾 / 起头（`call me at` / `sam sent me back the`），
    /// 中日韩不许以介词 / 同伴字起头（和 / 跟 / 在 / 给 …）、不许含「了」/ 以「过 / 着 / 的」收尾
    /// （「跟小张借了」「aws扣了」「发了工资」是动词短语，「公司报销的」是定语）；整个头就是一个日期短语
    /// （「上周三」）也不是名字。
    ///
    /// ⚠️ **已知代价（接受，方向可见）**：
    ///  · 真店名以活动词收尾的会被剥短 —— 「叮咚买菜」→「叮咚」、「美团买菜」→「美团」（「外卖」⛔ 刻意
    ///    不收：「美团外卖」「饿了么外卖」是两家最常见的店）；落点是卡上一个短了的店名，用户看得见；
    ///  · 「lunch at the ivy」全小写时会剥成 `lunch`（与「costa at the royal」同形，代码分不开）；
    ///  · 中文的地点 / 同伴段不剥（形状不对称：中文把地点放在店名**前面**，实跑里也没有这样的候选）。
    ///
    /// ⚠️ **实测射程**（本机只读探针回放 proto + blind-dev 十九份 trace 里模型给了商户格的 log 行）：
    ///    749 行里 base ≠ patched 的 **31** 行 —— **12** 行带期望的从错到对（bd-bhm-03 / bd-edi-04 / bd-hz-02 / bd-yyz-06 /
    ///    bd-yyz-10 / lb-en-nandos-with / lb-en-nospace / lb-zh-cur-oushang-trap / le-en-merchant-glued /
    ///    le-en-merchant-glued-quid / ls-en-split-we-split-it / ls-zh-topup-chongle）、**0** 行从对到错、**19** 行
    ///    无期望的改动（「today lunch」→「lunch」、「Starbucks by the station」→「Starbucks」、「Oyster card top-up」→
    ///    「Oyster card」、「昨天和小王吃饭」→ nil 这一类）；其余 **718** 行逐字不动。带期望的 169 行：148 对 / 21 错
    ///    → 160 对 / 9 错（剩下 9 行全在这一族之外：模型没给商户格 ×4、弯撇号 ×1、bp 两个字母 ×1、拼错的
    ///    deisel ×1、嘀嘀→滴滴 ×1、整句灌进来的 aws ×1）。
    static func trimmedMerchant(_ candidate: String, amountTokens: [String]) -> String? {
        let original = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        var text = original
        var rounds = 0
        while rounds < 8 {
            rounds += 1
            if let cut = merchantCompanionCut(text) { text = cut; continue }
            if let cut = merchantDateCut(text) { text = cut; continue }
            if let cut = merchantLocationCut(text) { text = cut; continue }
            if let cut = merchantAmountCut(text, amountTokens: amountTokens) { text = cut; continue }
            if let cut = merchantNounCut(text) { text = cut; continue }
            if let cut = merchantAtObject(text) { text = cut; continue }
            break
        }
        guard text != original else { return original }
        return isMerchantHead(text) ? text : nil
    }

    /// 剥边用的几张小表（⛔ 只给 `trimmedMerchant` 那六条规则与护栏用，别拿去当通用词表）。
    /// 地点短语：「costa **at the** royal」「Starbucks **by the** station」—— 有 `the` 才是「一个地方」，
    /// 没有的 `at Tesco` 是一家店（走规则 ⑥）。
    static let merchantLocationPrepositions: Set<String> = ["at", "by"]
    static let merchantLocationDeterminers: Set<String> = ["the"]
    /// 同伴段的头：「Nando's 24 **with** Tom」「balti **with** Sam and Anna」。
    static let merchantCompanionMarkers: Set<String> = ["with"]
    /// 名字后面的**票**（拉丁按整词、中日韩按尾串）：「ttc **day pass**」「TTC **月票**」。
    /// ⛔ 裸「票」不收（「淘票票」以它收尾）；⛔ `cinema` / `pizza` / `coffee` 这种常进店名的词一个不收。
    static let merchantTailNounsLatin: [String] = ["day pass", "monthly pass", "weekly pass", "annual pass",
                                                   "bus pass"]
    static let merchantTailNounsCJK: [String] = ["日票", "月票", "周票", "年票"]
    /// 名字后面的**活动**（中日韩）：「欧尚**买菜**」「海底捞**吃饭**」「滴滴**打车**」。
    /// ⛔ 「外卖」不收（碑在 `trimmedMerchant` 的已知代价里）。
    /// ⛔ **没有读者**（碑在 `merchantNounCut`）：留着是为了让下一个想接它的人先读那段碑。
    static let merchantTailActivitiesCJK: [String] = ["买菜", "吃饭", "打车", "加油", "购物", "看电影",
                                                      "喝咖啡", "理发", "停车", "买东西", "买单", "消费"]
    /// 名字后面的**充值动词**：「健身卡**充了**」「Oyster **top up**」—— 卡名是充值行的商户
    /// （`resolve` 里充值档留着卡名当商户那块碑），动词进了店名会把同一张卡劈成两个桶。
    static let merchantTailVerbsCJK: [String] = ["充了", "充值"]
    static let merchantTailVerbsLatin: [String] = ["topped up", "top up", "top-up"]
    /// 数字后面的钱的记号 —— 中日韩半边；拉丁半边整条走 `LedgerQueryRules.startsWithCurrencyWord`。
    /// ⚠️ 这里收裸「块 / 元」与 `currencyMentions` 那张表刻意不同：那张表判「说了哪支币种」，
    ///    这里只判「这个字是不是贴在金额后面的记号」，不换币种。
    static let merchantMoneyUnitsCJK: [String] = ["块钱", "块", "元", "刀"]
    /// 剥完之后的拉丁头不许以这些功能词收尾（也不许以其中除限定词外的起头）—— 它们说明剩下的是半句话。
    static let merchantHeadStopwordsLatin: Set<String> = [
        "at", "in", "on", "for", "to", "of", "by", "with", "from", "and", "or", "the", "a", "an",
        "my", "me", "is", "was", "it", "that", "this", "i", "we", "so", "but", "not",
    ]
    static let merchantHeadLeadingDeterminersLatin: Set<String> = ["the", "a", "an", "my"]
    /// 剥完之后的中日韩头不许以这些字起头（介词 / 同伴 / 受益者的起手）、不许以这些字收尾（助词）。
    static let merchantHeadParticlesCJK: Set<Character> = ["和", "跟", "与", "给", "帮", "替", "请",
                                                          "在", "去", "从", "到", "往", "把"]
    static let merchantHeadTrailingParticlesCJK: Set<Character> = ["了", "过", "着", "的"]
    static let merchantTrailingPunctuation: Set<Character> = [",", ".", ";", ":", "!", "?",
                                                              "，", "。", "；", "：", "、"]

    /// 空白切词（拉丁那几条规则共用）。
    static func merchantTokens(_ text: String) -> [String] {
        text.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    /// 词拼回去 + 剪掉尾部句读（「Dinner at Nando's,」→「Dinner at Nando's」）。
    static func merchantJoined<S: Sequence>(_ tokens: S) -> String where S.Element == String {
        var out = tokens.joined(separator: " ")
        while let last = out.last, merchantTrailingPunctuation.contains(last) { out.removeLast() }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// ① 同伴段：第一个整词 `with` 起到句尾都不是名字（⚠️ 句首那个不算）。
    static func merchantCompanionCut(_ text: String) -> String? {
        let tokens = merchantTokens(text)
        guard tokens.count >= 2 else { return nil }
        for i in 1..<tokens.count where merchantCompanionMarkers.contains(tokens[i].lowercased()) {
            let head = merchantJoined(tokens[0..<i])
            return head.isEmpty ? nil : head
        }
        return nil
    }

    /// ② 日期词：整条委托 `dayPrior`（它把日期短语换成一个空格 ⇒ 短语在两端时 remainder 以空格起头 / 收尾），
    /// 只剥两端的那一段；夹在中间的不动。⚠️ **星期词只剥收尾的**：「Sunday Times」「Friday's」是店名的开头，
    /// 而固定档（today / 昨天 / this morning）与「N 天前」在句首是日期不是名字（「this morning coffee」
    /// 「昨晚烧烤」实跑病例）。
    static func merchantDateCut(_ text: String) -> String? {
        let (day, said, remainder) = dayPrior(text)
        let isWeekday: Bool = {
            switch day {
            case .lastWeekday, .recentWeekday: return true
            default: return false
            }
        }()
        // ⛔ 2026-09-08 对抗验伪：星期词**两端都不剥**（此前只剥收尾的）—— 443 份 trace 里 764 行真商户格
        //    这一支救到 0 行，却把 `Ruby Tuesday`→`Ruby`、`Casa Domingo`→`Casa`、`Cafe Lundi`→`Cafe`。
        //    固定档（today / 昨天 / this morning）与「N 天前」照旧。
        guard said, !isWeekday, remainder.hasSuffix(" ") || remainder.hasPrefix(" ") else { return nil }
        // ⚠️ 拉丁侧要求切口落在词边界上 —— 「Todays Bakery」「Yesterdays Bar」里的日期词只是名字的
        //    开头，贴着字母的一律不剥；中日韩没有词边界（「昨晚烧烤」照剥）。
        //    ⭐ 2026-09-20 起**固定档自己已经过词边界**（`dayPrior` ② 的碑），这两行对它成了第二道网；
        //    ⛔ 别顺手删：「N 天前 / N days ago」那一支仍然只有正则、没有词边界守卫，它靠这两行接住。
        if remainder.hasPrefix(" "), let next = remainder.dropFirst().first, LedgerWordBoundary.latinLetters.breaks(next) { return nil }
        if remainder.hasSuffix(" "), let prev = remainder.dropLast().last, LedgerWordBoundary.latinLetters.breaks(prev) { return nil }
        let cut = merchantJoined(merchantTokens(remainder))
        return (cut.isEmpty || cut == text) ? nil : cut
    }

    /// ③ 地点短语：`at / by + the + ≤ 3 个全小写词` 收尾 ⇒ 那是「一个地方」，剥掉。
    static func merchantLocationCut(_ text: String) -> String? {
        let tokens = merchantTokens(text)
        guard tokens.count >= 3 else { return nil }
        for i in 1..<(tokens.count - 1)
        where merchantLocationPrepositions.contains(tokens[i].lowercased())
            && merchantLocationDeterminers.contains(tokens[i + 1].lowercased()) {
            let place = tokens[(i + 2)...]
            guard place.count <= 3,
                  place.allSatisfy({ word in
                      word.allSatisfy { ($0.isLetter && $0.isLowercase) || $0 == "-" || $0 == "'" }
                  })
            else { return nil }
            let head = merchantJoined(tokens[0..<i])
            return head.isEmpty ? nil : head
        }
        return nil
    }

    /// ④ 金额尾巴（含钱的记号）。贴着写的一律剥；隔空格的只剥拉丁头且那个数要是句子里扫出的金额 token。
    static func merchantAmountCut(_ text: String, amountTokens: [String]) -> String? {
        let chars = Array(text)
        var end = chars.count
        func isDigit(_ ch: Character) -> Bool { ch.isASCII && ch.isNumber }
        func skipSpaces() { while end > 0, chars[end - 1].isWhitespace { end -= 1 } }
        skipSpaces()
        guard end > 0 else { return nil }
        // 钱的记号：中日韩「块 / 元 / 刀」按尾串；拉丁币种词（quid / pounds / gbp）按最后一个整词。
        var unitEnd = end
        if let unit = merchantMoneyUnitsCJK.first(where: { String(chars[..<end]).hasSuffix($0) }) {
            unitEnd = end - unit.count
        } else {
            var j = end
            while j > 0, chars[j - 1].isASCII, chars[j - 1].isLetter { j -= 1 }
            if j < end, j > 0,
               LedgerQueryRules.startsWithCurrencyWord(String(chars[j..<end]).lowercased()) {
                unitEnd = j
            }
        }
        if unitEnd < end {
            // 记号前面（跳过空白）必须贴着一个数码，否则它不是钱的记号（「Pound Bakery」照旧不动）。
            var k = unitEnd
            while k > 0, chars[k - 1].isWhitespace { k -= 1 }
            guard k > 0, isDigit(chars[k - 1]) else { return nil }
            end = k
        }
        // 数码串（允许千分位 / 小数点），必须以数码起头。
        var start = end
        while start > 0, isDigit(chars[start - 1]) || chars[start - 1] == "." || chars[start - 1] == "," {
            start -= 1
        }
        while start < end, !isDigit(chars[start]) { start += 1 }
        guard start < end, start > 0 else { return nil }
        // 乘号后面的数是次数不是钱（「健身房 x3」）—— 与金额那一半共用同一条判据。
        let headText = String(chars[..<start])
        guard !endsWithSessionMultiplier(headText.trimmingCharacters(in: .whitespaces).lowercased())
        else { return nil }
        let run = String(chars[start..<end])
        let before = chars[start - 1]
        if before.isWhitespace {
            var h = start
            while h > 0, chars[h - 1].isWhitespace { h -= 1 }
            // 隔空格：头必须以拉丁字符收尾（中文头不剥，理由在 `trimmedMerchant` ④），
            // 且这个数得是句子里扫出来的金额 token（「Europa 2024」里的年份不是）。
            guard h > 0, chars[h - 1].isASCII else { return nil }
            let normalizedRun = AssistantRouterRules.normalize(run)
            guard amountTokens.contains(where: { AssistantRouterRules.normalize($0) == normalizedRun })
            else { return nil }
        } else {
            // 贴着写：前一个字得是字母 / 汉字 / 货币符号（「7-Eleven」的 7 前面是句首，走不到这里）。
            guard before.isLetter || "£$€¥￥".contains(before) else { return nil }
        }
        end = start
        skipSpaces()
        if end > 0, "£$€¥￥".contains(chars[end - 1]) { end -= 1 }
        let head = merchantJoined(merchantTokens(String(chars[..<end])))
        return head.isEmpty ? nil : head
    }

    /// ⑤ 票 / 活动 / 充值动词收尾。拉丁按整词（前面必须是空白）、中日韩按尾串；剥完必须还有头。
    static func merchantNounCut(_ text: String) -> String? {
        let latin = merchantTailNounsLatin + merchantTailVerbsLatin
        // ⛔⛔ `merchantTailActivitiesCJK` **刻意不接**（2026-09-08 对抗验伪，真模型实跑）：模型把整块品牌名原样给进
        //    商户格 —— 叮咚买菜 / 美团买菜 / 滴滴打车 / 高德打车 / 猫眼看电影 / 京东到家买菜 —— 剥活动尾就是从对到错；
        //    而它要修的「欧尚买菜」落点本来无害（碑：scripts/ailab/README.md R-D「要挡住『买菜』得有一张活动词表，
        //    那正是拒绝过的『对着语料调』」）。
        let cjk = merchantTailNounsCJK + merchantTailVerbsCJK
        for phrase in latin.sorted(by: { $0.count > $1.count }) {
            guard let range = text.range(of: " " + phrase, options: [.caseInsensitive, .backwards, .anchored]),
                  range.upperBound == text.endIndex else { continue }
            let head = merchantJoined(merchantTokens(String(text[..<range.lowerBound])))
            return head.isEmpty ? nil : head
        }
        for word in cjk.sorted(by: { $0.count > $1.count }) {
            guard text.count > word.count,
                  let range = text.range(of: word, options: [.backwards, .anchored]),
                  range.upperBound == text.endIndex else { continue }
            let head = merchantJoined(merchantTokens(String(text[..<range.lowerBound])))
            return head.isEmpty ? nil : head
        }
        return nil
    }

    /// ⑥ 前缀「X at Y」：Y 不以 `the` 起头、不含数字、含字母 ⇒ Y 是店（X 是商品 / 一顿饭 / 一次保养）。
    /// ⚠️ `at` 后面带数字的（`coffee at 3pm`）不动，照旧交给闸 ③。
    static func merchantAtObject(_ text: String) -> String? {
        let tokens = merchantTokens(text)
        guard tokens.count >= 3 else { return nil }
        for i in 1..<(tokens.count - 1) where tokens[i].lowercased() == "at" {
            let object = Array(tokens[(i + 1)...])
            guard let first = object.first, !merchantLocationDeterminers.contains(first.lowercased()),
                  !object.contains(where: { $0.contains { $0.isASCII && $0.isNumber } }),
                  object.contains(where: { $0.contains { $0.isLetter } }) else { return nil }
            let head = merchantJoined(object)
            return head.isEmpty ? nil : head
        }
        return nil
    }

    /// 剥过之后的头站不站得住（碑在 `trimmedMerchant` 的「护栏」段）。
    static func isMerchantHead(_ head: String) -> Bool {
        guard !head.isEmpty, !head.contains(where: { ",，。；;:：".contains($0) }) else { return false }
        // 整个头就是一个日期短语（「上周三看电影」剥掉「看电影」剩「上周三」）⇒ 不是名字。
        // ⚠️ 只挡「整个就是」：「星期五餐厅」剥完 `dayPrior` 剩「餐厅」非空，照旧放行。
        let (_, isDate, dateRemainder) = dayPrior(head)
        if isDate, dateRemainder.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return false }
        let cjkCount = head.filter {
            $0.unicodeScalars.first.map { (0x4E00...0x9FFF).contains($0.value) || (0x3400...0x4DBF).contains($0.value) } ?? false
        }.count
        let latinCount = head.filter { $0.isASCII && $0.isLetter }.count
        if cjkCount >= 2 {
            guard head.count <= 12, let first = head.first, let last = head.last else { return false }
            return !merchantHeadParticlesCJK.contains(first)
                && !merchantHeadTrailingParticlesCJK.contains(last)
                && !head.contains("了")
        }
        if latinCount >= 3 {
            let tokens = merchantTokens(head).map { $0.lowercased() }
            guard tokens.count <= 4, let first = tokens.first, let last = tokens.last else { return false }
            if merchantHeadStopwordsLatin.contains(last) { return false }
            if merchantHeadStopwordsLatin.contains(first), !merchantHeadLeadingDeterminersLatin.contains(first) {
                return false
            }
            return true
        }
        return false
    }

    // MARK: 4.5 档位（R-M4：**代码侧词表**，⛔ 不给模型 —— spec §5.2-C 的前一半）

    /// 「这句话记的是哪一种钱」的文本先验。
    ///
    /// ⚠️⚠️ **收词标准（改之前先读完）**：
    ///  · 每个词出现时，句子几乎一定在记那一种钱 —— 猜错档位是**静默改口径**
    ///    （那一笔从合计里消失/出现，列表里长得完全正常），比漏认贵一个量级；
    ///    所以宁可漏、⛔ 不可滥。
    ///  · 中英同批收（只加中文是那条纪律第六次复发的形状）。
    ///  · ⛔ 裸「充」（充电/充分）、裸「存」（存在/保存）、裸「借」（借书）一个不收；
    ///  · ⛔ 拉丁侧裸 `top` / `topup` 不做子串匹配 ——「laptop upgrade」归一化后
    ///    含着 `topup`（同 `mentionsTopUp` 那条收词碑）；整词/词组判据见下。
    ///  · ⛔ **回款方向的词（还我 / 还了 / paid me back）刻意不收**（本轮裁定）：
    ///    这条链路的金额恒为正，而「钱回来了」要负数表达（`loanRepay` 的方向语义）——
    ///    自动标成 `.loan` 会让一笔回款把余额**加大**，一个静默的反向错。
    ///    回款 v1 走手动（表单里选「借还款」+ 退款开关），同 `.refund` 那条碑。
    ///  · ⛔ 英文 `deposit` 不收：租房押金（damage deposit）不是存钱；
    ///    `saved` 不收：「saved 5 with a coupon」是省钱不是存钱。
    ///
    /// ⚠️ **有序**：从上往下先命中的赢（一句话夹两个档位词时取前者 —— 表内顺序即裁定）。
    static let kindMarkers: [(kind: LedgerQueryKind,
                              cjk: [String],
                              latinWords: [String],
                              latinPhrases: [String])] = [
        // ⚠️ 四语（2026-08-19 R-Q）进的是 `latinWords` / `latinPhrases` 两格 ——
        //    CJK 那一格不动（四语没有 CJK 半边）。整词/词组的匹配语义照旧
        //    （`occursAsWord`：`laptop upgrade` 夹着 `top up` 那个坑对四语一样有效）。
        (.reimbursable,
         // ⭐ 2026-09-06 审计批：「work will reimburse me, hotel £120」「fronted £30 for the team
         //   lunch」「£65 train to Leeds, claiming it back」实跑 kind=nil（语料 ls-en-claim-*）。
         //   `fronted` 按整词（`confronted` 夹着它，`occursAsWord` 挡）；中文补「公司会报 / 找公司报」
         //   （⛔ 裸「公司」不收：「公司楼下吃饭 30」）。
         ["垫付", "垫了", "先垫", "垫的", "报销", "公司会报", "找公司报"],
         ["expensed", "reimburse", "reimbursed", "reimbursable", "reimbursement", "fronted"]
            + AssistantLexiconL10n.sKindReimbursableWords.all,
         ["claim back", "on expenses", "claim it back", "claiming it back", "claiming back",
          "claim this back", "claim that back", "will reimburse"]
            + AssistantLexiconL10n.sKindReimbursablePhrases.all),
        (.topUp,
         // ⚠️⚠️ **「卡充」已经从这张表里撤掉了，⛔ 别加回来**（2026-09-02 波 3 收账批）。
         //   它是波 3 为「每月给健身卡**充** 300 英镑」补的（那一句既没有「充了」也没有
         //   「充值」），当时的理由是「中文的储值卡名几乎一定以『卡』结尾」——
         //   ⭐ **那个理由只对卡名成立，而这张表看不见卡名**：它按归一化子串认，
         //   只要句子里「卡」紧挨着「充」就命中 ⇒「刷**卡充**电 80」「读**卡充**电器 30」
         //   全中（本机实跑坐实）。落进去就是**孤儿充值**：这笔钱退出月合计
         //   （`countsTowardSpending` 对 topUp 为假），卡名又读不出来 ⇒ 它也不进任何一张
         //   卡的余额 —— 一笔普通消费从账本上消失，而账单列表里长得完全正常。
         //   ⇒ 那个形态改由 `cardTopUpPrior` 判：判据里**必须真有活名单里的那张卡**。
         //   ⛔ 裸的「充」照旧一个不收（充电 / 充分 / 充满）。
         ["充值", "充了", "充卡", "充进"],
         ["topup"] + AssistantLexiconL10n.sKindTopUpWords.all,
         ["top up", "topped up", "top-up"] + AssistantLexiconL10n.sKindTopUpPhrases.all),
        (.savingsDeposit,
         ["存入", "存了", "存进", "攒了", "挪去", "挪了"],
         AssistantLexiconL10n.sKindSavingsWords.all,
         ["put aside", "set aside", "putting aside", "put away"]
            + AssistantLexiconL10n.sKindSavingsPhrases.all),
        (.loan,
         // ⭐ 2026-09-06 审计批：「loaned Anna £100」「Tom owes me £25」「小王欠我 200」实跑 kind=nil。
         //   ⚠️⚠️ **方向**：这一档只收**借出**（`LedgerKindBridge` 把 `.loan` 一律落 `loanOut`）。
         //   「Tom lent me £40」「小王借给我 200」是**借入** —— 判成借出等于把一笔进来的钱记成
         //   出去的钱，方向反了（比漏认贵一个量级）。⇒ 借入的说法由 `loanInboundMarkers` 先挡，
         //   命中就整档不认（落 nil，表单从「普通」起步）。
         //   「借了 500 块给小王」（借 … 给 隔着金额）走 `kind(for:)` 里那条正则，⛔ 不收裸「借了」。
         ["借给", "借出", "欠我"],
         ["lent", "loaned"] + AssistantLexiconL10n.sKindLoanWords.all,
         ["lend to", "lent to", "loaned to", "owes me", "owe me", "lent out"]
            + AssistantLexiconL10n.sKindLoanPhrases.all),
    ]

    /// ⛔ 「垫」那一族**不让位给分摊**（2026-09-08 对抗验伪）：在案裁定是 垫 = 报销（bd-sz-06 / ls-zh-claim-*），
    /// 「我先垫的二百八十她们要转给我的」照旧落报销 —— 那条盲写期望与裁定冲突，留红。

    /// ⭐ 按**正则**认的档位形状（2026-09-07 盲写批）——三种词表结构上接不住的形状，⚠️ 排在 `kindMarkers` 之后：
    ///  ① **同音错字 + 上下文锁定**：错字本身一个不收裸的，收的是「错字 + 只在这一档才成立的上下文」；
    ///  ② **被金额隔开的英文词组**（`put 200 aside`：`put aside` 是词组，中间夹着数）；
    ///  ③ **方向介词 + 存钱容器**（`into savings` /「进存钱罐」：裸 `savings` 方向不明 ——
    ///     `took 200 out of savings` 是取出）。
    /// `lock` 非空时句子里还得出现其中一个词（子串）才算。
    static let kindPatterns: [(kind: LedgerQueryKind, pattern: String, lock: [String])] = [
        // ① 「报消」= 报销（bd-sz-01「打车45报消」）。lookahead 挡「通报消息 / 汇报消费 / 上报消耗」。
        (.reimbursable, #"报消(?![息费耗])"#, []),
        // ① 「接给」= 借给（bd-cd-06「接给小王二百块他说下个月还我」，语音听写常见）：
        //   lookbehind 挡「转接给 / 交接给 / 对接给 / 连接给 / 承接给 / 迎接给」；「接给我」结尾是借入，不算
        //   （同 `loanOutGapPattern` 的「给我」排除）；另要句里有回款词（lock）—— 裸「接给小王 200」不认（表单里选）。
        (.loan, #"(?<![转交对连承迎])接给(?!我(?![\p{Han}]))"#,
         ["还我", "还钱", "还给我", "还回来", "还上", "还清", "欠条", "借条"]),
        // ③ 「一千块进存钱罐」「放 500 进储蓄」（bd-cd-07「退休金到了村了一千块进存钱罐」——「村了」是「存了」的
        //   错字，但判据不看错字：**介词 + 容器**本身就锁定了存钱这一档；「回村了买了个存钱罐 20」没有介词，不中。
        //   ⛔「到储蓄」不收（「拿到储蓄卡」）。
        //   ⭐ AW3-F02（W2-15，2026-10-31）：容器补「存钱目标」（模块与目标额的名字，钱存进去的那个地方在菜单里叫存钱罐）——
        //   「每月**往存钱目标**存 500」补之前一个存钱的词都不认（裸「存」不收），周期账那一跳落成一笔普通支出模板。
        //   ⚠️ 只收「进 / 往」两个介词：⛔「到存钱目标」不收（「达到存钱目标了，奖励自己 200」是一笔普通消费）。
        (.savingsDeposit, #"(?:进|入|往|到)存钱罐|(?:进|入|往)储蓄|(?:进|入|往|到)小金库|(?:进|往)存钱目标"#, []),
        // 用户 2026-10-01 已确认：数字夹在 put/set 与 aside/away 中间也认存入。
        // 只允许金额和币种夹在两词间，不用任意字符串通配，否定仍走同小句窗口。
        (.savingsDeposit,
         #"\b(?:put|putting|set|setting)\s+(?:[£€$]\s*)?\d+(?:[.,]\d+)*(?:k)?\s*(?:(?:GBP|EUR|USD|pounds?|euros?|dollars?|quid)\s+)?(?:aside|away)\b"#,
         []),
        // ③ 「into / to / intae + (my) savings」（bd-edi-10「put 100 intae savigns」· ls-en-sav-moved「moved 100 to savings」
        //   · le-en-transfer-savings「transferred 200 to my savings」· ls-en-sav-put-into-pot）。`savigns / savngs` 是
        //   savings 的错字，只在这个介词形状里认；⛔ 裸 `savings` 不收（方向不明，见上）。
        (.savingsDeposit,
         #"\b(?:into|intae|to|tae|towards|toward)\s+(?:my|the|our|ma|me|a)?\s*(?:new\s+)?(?:sav(?:ings?|igns|ngs|inngs)(?:\s+(?:pot|account|acct|jar|fund|goal))?|piggy\s*bank|rainy\s*day\s*fund|emergency\s*fund)\b"#,
         []),
        // ② 「loaded 50 onto my new Costa card」（inventory inv-en-023）：装载动词 + onto/into/on + … card ——
        //   活名单里没有这张卡也认（往一张卡「上面装钱」只可能是充值；卡名进不了 `accountName`，表单里选）。
        //   ⛔ `put … on … card` 不在这里（刷信用卡也这么说）—— 那一形状要活名单锁，见 `cardTopUpPrior`。
        (.topUp, #"\b(?:loaded|load|loading)\b[^,.;!?]{0,24}?\b(?:onto|into|on)\b[^,.;!?]{0,20}?\bcard\b"#, []),
    ]

    /// ⭐ 往储值卡「上面放钱」的动词（2026-09-07 盲写批，`cardTopUpPrior` 拉丁半边）：
    /// ⛔ 不收 spent / paid / charged / used（那是卡内消费）。
    static let latinLoadVerbs: [String] = [
        "put", "putting", "stuck", "stick", "sticking", "loaded", "load", "loading", "added", "add", "adding",
        "chucked", "chuck", "bunged", "bung", "whacked", "slapped", "dropped", "threw", "topped",
    ]

    /// ⭐ **借入**的说法（2026-09-06）——命中就不认 `.loan`（碑在上面那张表的 `.loan` 条目上）。
    /// 中文按正则：「借给我 / 借了我 / 借我」的「我」后面**不许再接汉字**（「借给我妈 500」是借出）；
    /// 「找/问/向/跟 X 借」「我欠」「借来 / 借到」。英文按整词短语（`occursAsWord`）。
    static let loanInboundPatternsCJK: [String] = [
        #"借(?:给|了|过)?\s*我(?![\p{Han}])"#,
        #"(?:找|问|向|跟|管)\s*\S{1,4}?借"#,
        #"我欠"#, #"借来"#, #"借到"#,
    ]
    static let loanInboundPhrasesLatin: [String] = [
        "lent me", "lent us", "loaned me", "loaned us", "lends me", "borrowed",
        "i owe", "we owe", "owe him", "owe her", "owe them",
    ]

    /// 「借了 500 块给小王」「借出 2000 给老李」：借 … 给 之间隔着金额（同一句里两个字不相邻）。
    /// ⚠️ 「给我」结尾（后面不接汉字）是借入，排除。
    static let loanOutGapPattern = #"借(?:了|出|过)?\s*[^，,。；;\n]{0,12}?给(?!我(?![\p{Han}]))"#

    static func mentionsLoanInbound(_ utterance: String) -> Bool {
        let ns = utterance as NSString
        for pattern in loanInboundPatternsCJK {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            if regex.firstMatch(in: utterance, range: NSRange(location: 0, length: ns.length)) != nil {
                return true
            }
        }
        return loanInboundPhrasesLatin.contains { occursAsWord($0, in: utterance) }
    }

    /// 一句话 → 档位先验。nil = 没说（表单从「普通」起步）。
    ///
    /// 中日韩按子串（没有词边界可言）；拉丁词与词组均过 `occursAsWord`
    /// 的首尾边界，避免把「laptop upgrade」里的字符误认成「top up」。
    static func kind(for utterance: String) -> LedgerQueryKind? {
        let text = nonAdvanceAdelanteMasked(spacedNormalize(utterance.trimmingCharacters(in: .whitespacesAndNewlines)))
        guard !text.isEmpty else { return nil }
        let loanInbound = mentionsLoanInbound(text)
        // 与共享/税务标方向复用同小句否定窗口；只跳过被否定的命中，继续找明确的正面档位。
        for entry in kindMarkers {
            if entry.kind == .loan, loanInbound { continue }
            let tokens = entry.cjk + entry.latinPhrases + entry.latinWords
            if tokens.contains(where: { token in
                wordRanges(of: spacedNormalize(token), in: text)
                    .contains { !negatedNear($0, in: text) }
            }) { return entry.kind }
        }
        let whole = NSRange(location: 0, length: (text as NSString).length)
        for entry in kindPatterns {
            if entry.kind == .loan, loanInbound { continue }
            if !entry.lock.isEmpty, !entry.lock.contains(where: { text.contains($0) }) { continue }
            guard let regex = try? NSRegularExpression(pattern: entry.pattern, options: [.caseInsensitive]) else {
                continue
            }
            if regex.matches(in: text, range: whole).contains(where: { match in
                guard let hit = Range(match.range, in: text) else { return false }
                return !negatedNear(hit, in: text)
            }) { return entry.kind }
        }
        // 承诺回款只用来剪未来日期，本身不定报销档。
        if !loanInbound, let regex = try? NSRegularExpression(pattern: loanOutGapPattern),
           regex.matches(in: text, range: whole).contains(where: { match in
               guard let hit = Range(match.range, in: text) else { return false }
               return !negatedNear(hit, in: text)
           }) { return .loan }
        return nil
    }

    /// ⭐ v26（2026-10-30，主会话裁定）：用户**明说这次先只记我自己付的这笔**（「prépare seulement ma dépense pour
    /// l'instant」「先只记我的支出」「just log my expense for now」）⇒ 草稿⛔ 不替他推成报销档：别人以后还不还、
    /// 要不要记应收，他会另外说。病例：公开 `fbd-20261022-fr-08-a`（原期待：本人实付 84.00 EUR 的普通待确认支出草稿，
    /// 不算个人份额、不建共享账本 / 应收 / 储蓄目标；44a3d026 落 `kind = reimbursable`，「avancé」是报销词）。
    /// 同族公开 `fbd-20261022-es-08-a`（「por ahora registra solo mi pago completo」，原期待同样是本人实付的普通草稿）
    /// 44a3d026 也落 reimbursable（档位来自「más adelante」里的 adelante，见 new-findings）—— 本条一并压回普通支出。
    /// 口径两档：「只 / 仅 / just / only / seulement / nur / solo / só + 我的支出 · 我付的 · what I paid」直接算；
    /// 「我那部分 / my part / ma part / meinen Teil / mi parte / a minha parte」必须带「先 / for now / pour l'instant /
    /// erst mal / por ahora / por agora」这类「眼下先这样」的时间词才算 —— 罗曼语里 part / parte 首先是「我那份」（个人份额），
    /// 而本条⛔ 不算份额，只是不把整笔推成报销。
    /// ⚠️ 只给 `resolve` 压 `.reimbursable` 一档用（金额 / 币种 / 路由 / 共享标一概不动）；⛔ 不进 `kind(for:)` ——
    /// 回款承诺剪未来日期（`repaymentPromiseStripped`）和多轮补丁照旧读原档位。
    static let ownExpenseOnlyPatterns: [String] = {
        let now = #"(?:for\s+now|for\s+the\s+moment|pour\s+l'instant|pour\s+le\s+moment|erst\s*mal|vorerst|fürs\s+erste|fuers\s+erste|zunächst|zunaechst|por\s+ahora|de\s+momento|por\s+el\s+momento|por\s+agora|para\s+já|para\s+ja|por\s+enquanto|por\s+ora)"#
        // 「expense claim / gastos de empresa / despesas da empresa」本身就是报销说法，⛔ 不当「只记我的支出」。
        let en = #"(?:expense|spend|spending|payment|outlay)\b(?!\s+(?:claims?|reports?|forms?|reimbursements?)\b)"#
        let es = #"(?:gastos?|pago)\b(?!\s+de\s+(?:la\s+)?(?:empresa|trabajo|representaci[óo]n)\b)"#
        let pt = #"(?:despesas?|gastos?|pagamento)\b(?!\s+d[ae]\s+(?:empresa|trabalho|representa[çc][ãa]o)\b)"#
        return [
            // zh：只记我的支出 / 只记我付的这笔 / 先只记我自己的这笔支出 / 现在先记我付的这笔；我那部分要带「先 / 暂时」。
            #"(?:只|仅)(?:记|记录|记下|录|录入)(?:一下)?我(?:自己)?(?:(?:付|出|花|垫)的(?:这笔|那笔|这一笔|钱)?|的(?:这笔|那笔|这一笔)?(?:支出|开销|花费))"#,
            #"(?:先|暂时|暂且)(?:记|记录|记下|录|录入)(?:一下)?我(?:自己)?(?:付|出|花|垫)的(?:这笔|那笔|这一笔|钱)"#,
            #"(?:先|暂时|暂且|目前)(?:只|仅)(?:记|记录|记下|录|录入)(?:一下)?我(?:自己)?的?(?:那部分|这部分|部分)"#,
            // en：just log my expense / log only my expense / just my expense for now / just log what I paid；my part 要带 for now。
            #"\b(?:just|only)\s+(?:log|record|add|save|enter|note|prepare|draft|track|book|put\s+down)\s+(?:down\s+)?(?:my|the)\s+(?:own\s+)?"# + en,
            #"\b(?:log|record|add|save|enter|note|prepare|draft|track|book)\s+(?:only|just)\s+(?:my|the)\s+(?:own\s+)?"# + en,
            #"\b(?:just|only)\s+(?:my|the)\s+(?:own\s+)?"# + en + #"\s+"# + now,
            #"\b(?:just|only)\s+(?:log|record|note|track|add)\s+what\s+i\s+(?:paid|spent)\b|\b(?:log|record|note|track|add)\s+(?:only|just)\s+what\s+i\s+(?:paid|spent)\b"#,
            #"\b(?:just|only)\s+(?:(?:log|record|add|note|track)\s+)?my\s+(?:own\s+)?part\s+"# + now + #"|"# + now + #"\s*,?\s+(?:just|only)\s+(?:(?:log|record|add|note|track)\s+)?my\s+(?:own\s+)?part\b"#,
            // fr：prépare seulement ma dépense / ne note que ma dépense / juste ma dépense pour l'instant；ma part 要带 pour l'instant。
            #"\b(?:prépare|préparez|prepare|preparez|note|notez|enregistre|enregistrez|ajoute|ajoutez|saisis|saisissez|compte|comptez|garde|gardez|mets|mettez|inscris|inscrivez)\s+(?:seulement|juste|uniquement)\s+(?:ma|mes)\s+(?:propres?\s+)?(?:dépenses?|depenses?|paiement)\b"#,
            #"\bne\s+(?:prépare|préparez|prepare|note|notez|enregistre|enregistrez|compte|comptez|garde|gardez|mets|mettez|saisis|saisissez)\s+que\s+(?:ma|mes)\s+(?:propres?\s+)?(?:dépenses?|depenses?|paiement)\b"#,
            #"\b(?:seulement|juste|uniquement)\s+(?:ma|mes)\s+(?:propres?\s+)?(?:dépenses?|depenses?|paiement)\s+"# + now,
            #"\b(?:prépare|préparez|note|notez|enregistre|enregistrez|garde|gardez|compte|comptez)\s+(?:seulement|juste|uniquement)\s+ce\s+que\s+j'ai\s+(?:payé|paye|dépensé|depense|avancé|avance)\b"#,
            #"\b(?:seulement|juste|uniquement)\s+ma\s+part\s+"# + now + #"|"# + now + #"\s*,?\s+(?:\p{L}+\s+)?(?:seulement|juste|uniquement)\s+ma\s+part\b"#,
            // de：erst mal nur meine Ausgabe / trag nur meine Ausgabe ein / nur meine Ausgabe erfassen；meinen Teil 要带 erst mal / vorerst。
            #"\b"# + now + #"\s+(?:bitte\s+)?nur\s+(?:meine|meinen)\s+(?:eigene[n]?\s+)?(?:ausgabe|zahlung)\b"#,
            #"\b(?:erfass|erfasse|trag|trage|buch|buche|notier|notiere|bereite|leg|lege|schreib|schreibe|speicher|speichere|nimm)\b[^.;!?]{0,30}?\bnur\s+(?:meine|meinen)\s+(?:eigene[n]?\s+)?(?:ausgabe|zahlung)\b"#,
            #"\bnur\s+(?:meine|meinen)\s+(?:eigene[n]?\s+)?(?:ausgabe|zahlung)\b[^.;!?]{0,30}?\b(?:erfassen|eintragen|buchen|notieren|aufschreiben|vorbereiten|anlegen|speichern)\b"#,
            #"\b"# + now + #"\s+(?:bitte\s+)?nur\s+meinen\s+(?:eigenen\s+)?teil\b"#,
            // es：apunta solo mi gasto / solo mi gasto por ahora / apunta solo lo que pagué；mi parte 要带 por ahora。
            #"\b(?:apunta|apúntame|apuntame|anota|anótame|anotame|registra|guarda|prepara|añade|anade|pon|mete)\s+(?:solo|sólo|solamente|únicamente|unicamente)\s+(?:mi|mis)\s+(?:propios?\s+)?"# + es,
            #"\b(?:solo|sólo|solamente|únicamente|unicamente)\s+(?:mi|mis)\s+(?:propios?\s+)?"# + es + #"\s+"# + now,
            #"\b(?:apunta|anota|registra|guarda|prepara)\s+(?:solo|sólo|solamente|únicamente|unicamente)\s+lo\s+que\s+(?:yo\s+)?(?:pagué|pague|gasté|gaste|adelanté|adelante)\b"#,
            #"\b(?:solo|sólo|solamente)\s+mi\s+parte\s+"# + now + #"|"# + now + #"\s*,?\s+(?:\p{L}+\s+)?(?:solo|sólo|solamente)\s+mi\s+parte\b"#,
            // pt：regista só a minha despesa / só a minha despesa por agora / aponta só o que paguei；a minha parte 要带 por agora。
            #"\b(?:regista|registe|registra|registre|aponta|aponte|anota|anote|guarda|guarde|prepara|prepare|lança|lance|lanca|põe|ponha|poe|mete|meta)\s+(?:só|apenas|somente|unicamente)\s+(?:a\s+)?(?:minha|minhas|o\s+meu|meu)\s+(?:própria\s+)?"# + pt,
            #"\b(?:só|apenas|somente|unicamente)\s+(?:a\s+)?(?:minha|minhas|o\s+meu|meu)\s+(?:própria\s+)?"# + pt + #"\s+"# + now,
            #"\b(?:regista|registe|registra|registre|aponta|aponte|anota|anote|guarda|guarde|prepara|prepare)\s+(?:só|apenas|somente)\s+o\s+que\s+(?:eu\s+)?(?:paguei|gastei|adiantei)\b"#,
            #"\b(?:só|apenas|somente)\s+a\s+minha\s+parte\s+"# + now + #"|"# + now + #"\s*,?\s+(?:\p{L}+\s+)?(?:só|apenas|somente)\s+a\s+minha\s+parte\b"#,
        ]
    }()

    /// 同小句里在这句指令之前出现否定（「不要只记我的支出」「don't just log my expense」「ne prépare pas seulement…」）⇒ 不算。
    static let ownExpenseOnlyNegationPattern =
        #"(?:不要|别|不用|不能|不是|不必)|\b(?:don't|dont|do\s+not|not|never|no\s+need\s+to|rather\s+than|instead\s+of|pas|nicht|kein|no|não|nao)\b"#

    /// 用户明说先只记自己付的这笔（碑在 `ownExpenseOnlyPatterns`）。按小句判，指令前同小句有否定就不算。
    /// ⭐ AW3 ⑬（2026-10-31，NF-v26-2）：西语「más adelante / mas adelante / en adelante」是「以后 / 往后」，⛔ 不是「我垫了」——
    /// 报销档的整词表收着不带重音的 `adelante`（`AssistantLexiconL10n.sKindReimbursableWords`，它要接住打字漏掉重音的「adelanté」），
    /// 于是「He pagado 500 € del alquiler, lo compartiré con mi pareja más adelante.」被判成报销档（一张可确认的「等报销」草稿）。
    /// ⇒ 只把这三个时间短语里的 adelante 遮成等长空白（位置不动，否定窗口照旧对得上）；「adelanté」「adelante el dinero」照旧是垫付。
    /// ⚠️ 只管档位判据这一格（`kind(for:)`）：金额、共享标、「只记我自己那份」（裁定 363）一个字不变。
    static func nonAdvanceAdelanteMasked(_ text: String) -> String {
        guard text.contains("adelante"),
              let regex = try? NSRegularExpression(pattern: #"(?<![\p{L}])(?:más|mas|en)\s+adelante(?![\p{L}])"#) else { return text }
        let ns = NSMutableString(string: text)
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).reversed() {
            ns.replaceCharacters(in: match.range, with: String(repeating: " ", count: match.range.length))
        }
        return ns as String
    }

    static func ownExpenseOnlyRequested(_ utterance: String) -> Bool {
        clauses(in: spacedNormalize(utterance)).contains { clause in
            ownExpenseOnlyPatterns.contains { pattern in
                guard let hit = clause.icuRange(of: pattern, options: [.regularExpression, .caseInsensitive]) else { return false }
                // 连命中段一起看：德语「trag nicht nur meine Ausgabe ein」的 nicht 夹在命中段中间。
                return !AssistantRouterRules.icuHit(ownExpenseOnlyNegationPattern, String(clause[..<hit.upperBound]))
            }
        }
    }

    /// 拉丁对手方候选里**不是名字**的词（2026-09-06）：「lent my brother 50」切出来的是 `my`，
    /// 「he owes me」切出来的是 `he` —— 落 nil（表单里补），⛔ 不把代词当人名进借贷桶。
    static let counterpartyStopwords: Set<String> = [
        "me", "us", "him", "her", "them", "it", "the", "a", "an", "my", "our", "his", "their",
        "your", "you", "he", "she", "they", "we", "i", "some", "out", "to", "back", "who", "that",
    ]

    /// 标记**前面**那个名字（「小王欠我 200」「Tom owes me £25」）：从标记往前跳过空白，
    /// 再往前取到空白 / ASCII 数字 / 标点为止（1…20 字）。判据与 `loanCounterparty` 往后切那半对称。
    static func counterpartyBefore(marker: String, in utterance: String) -> String? {
        guard let range = utterance.range(of: marker, options: [.caseInsensitive]) else { return nil }
        var end = range.lowerBound
        while end > utterance.startIndex, utterance[utterance.index(before: end)].isWhitespace {
            end = utterance.index(before: end)
        }
        var start = end
        while start > utterance.startIndex {
            let ch = utterance[utterance.index(before: start)]
            if ch.isWhitespace || (ch.isNumber && ch.isASCII) || ch.isPunctuation { break }
            start = utterance.index(before: start)
        }
        let candidate = String(utterance[start..<end])
        guard candidate.count >= 1, candidate.count <= 20,
              !counterpartyStopwords.contains(candidate.lowercased()) else { return nil }
        return candidate
    }

    /// 「借给张三 500」里的「张三」（R-M4）：`.loan` 档的**对手方切段先验**。
    ///
    /// ⚠️ 为什么值得单独一条：对手方是借贷桶的分桶键（`IOUView` 按 merchant 分对手方），
    /// 而模型在这种句子上给的是「借给张三」（动词进了店名）—— 脏名字会把同一个人
    /// 劈成两个桶。切段是确定性的：标记后面、到第一个空白/数字/标点为止。
    /// 判据保守（1…20 字、不含数字），切不出就落 nil（表单里补，⛔ 不猜）。
    static func loanCounterparty(_ utterance: String) -> String? {
        // ⚠️⚠️ **只在原串上找**（2026-09-05 修，与 `notePrior` 那条碑同一句话）：此前是
        //    `utterance.lowercased().range(of:)` 拿到的 index 去切 `utterance` —— 两个串的
        //    存储可以不同（Siri / 快捷指令 / JSON 递进来的是 NSString 桥接串，UTF-16 存储；
        //    `lowercased()` 出来的是原生 UTF-8 串），index 一跨串就是 SIGTRAP。
        //    本机实撞：`LedgerEditRules.targetAccountPrior` 同款写法吃一个桥接串当场崩。
        // ⭐ 2026-09-06 审计批：补「loaned Anna £100」「lent Tom 50」（动词后直接是名字）——
        //    长标记在前（`lent to ` 先于 `lent `）；拉丁候选过 `counterpartyStopwords`
        //    （「lent my brother 50」的 `my` 不是名字，落 nil）。
        for marker in ["借给", "借出给", "lent to ", "lend to ", "loaned to ", "loaned ", "lent "] {
            guard let range = utterance.range(of: marker, options: [.caseInsensitive]) else { continue }
            let tail = utterance[range.upperBound...].drop { $0.isWhitespace }
            // ⚠️ 只在 **ASCII 数字**上停（金额从这里开始）—— `isNumber` 对中文数字
            //    也是 true，「张三」会被切成「张」（评测台 P9 实测红出来的）。
            let candidate = tail
                .prefix { !$0.isWhitespace && !($0.isNumber && $0.isASCII) && !$0.isPunctuation }
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard candidate.count >= 1, candidate.count <= 20,
                  !counterpartyStopwords.contains(candidate.lowercased()) else { continue }
            return String(candidate)
        }
        // 「借了 500 块给小王」：给 后面的名字，只在 借 … 给 的形状里切（碑在 `loanOutGapPattern`）。
        if let regex = try? NSRegularExpression(pattern: loanOutGapPattern),
           let m = regex.firstMatch(in: utterance, range: NSRange(location: 0, length: (utterance as NSString).length)) {
            let ns = utterance as NSString
            let after = ns.substring(from: m.range.location + m.range.length)
            let candidate = after.drop { $0.isWhitespace }
                .prefix { !$0.isWhitespace && !($0.isNumber && $0.isASCII) && !$0.isPunctuation }
            if candidate.count >= 1, candidate.count <= 20 { return String(candidate) }
        }
        // 「小王欠我 200」「Tom owes me £25」：名字在标记**前面**。
        for marker in ["欠我", "owes me", "owe me"] {
            if let name = counterpartyBefore(marker: marker, in: utterance) { return name }
        }
        return nil
    }

    /// ⭐ 人情那一族的说法（2026-09-06 审计批；波 3 · B3-06 只给 `logActionWords` 加了动作词）。
    /// 中文按子串、英文按整词。⛔ 裸 `wedding` / `birthday` 不收（「birthday dinner 200」是吃饭）。
    static let giftMarkersCJK: [String] = ["随礼", "随了", "随份子", "份子", "礼金", "红包", "贺礼", "喜钱", "送礼"]
    static let giftMarkersLatin: [String] = ["gift", "gifted", "present"]

    static func mentionsGift(_ utterance: String) -> Bool {
        let lowered = utterance.lowercased()
        return giftMarkersCJK.contains(where: { lowered.contains($0) })
            || giftMarkersLatin.contains(where: { occursAsWord($0, in: utterance) })
    }

    /// 「给小张随了 800 的份子」里的「小张」、「wedding gift 100 for Sam」里的「Sam」——
    /// 人情那一格的**对手方切段先验**（2026-09-06）。理由与 `loanCounterparty` 逐字相同：
    /// 人名是分桶键，模型给的「小张随了」/「wedding gift」是脏名字。
    /// ⚠️ 只在句子**真的提到人情**（`mentionsGift`）时切 —— 「给」在中文里太泛
    ///    （「给车加油 200」），没有人情词时一个字都不切。
    /// · 中文：「给」之后到 空白 / ASCII 数字 / 标点 / 随送包发买的了 为止（1…20 字）；
    /// · 英文：`for` / `to` 之后**首字母大写**的那个词（`for my sister` 落 nil，表单里补）。
    static func giftCounterparty(_ utterance: String) -> String? {
        guard mentionsGift(utterance) else { return nil }
        if let range = utterance.range(of: "给") {
            let tail = utterance[range.upperBound...].drop { $0.isWhitespace || $0 == "了" }
            let candidate = tail.prefix {
                !$0.isWhitespace && !($0.isNumber && $0.isASCII) && !$0.isPunctuation
                    && !"随送包发买的了".contains($0)
            }
            if candidate.count >= 1, candidate.count <= 20 { return String(candidate) }
        }
        let pattern = #"\b(?i:for|to)\s+([A-Z][^\s\d,.;:!?'’"]{0,19})"#
        if let regex = try? NSRegularExpression(pattern: pattern) {
            let ns = utterance as NSString
            if let m = regex.firstMatch(in: utterance, range: NSRange(location: 0, length: ns.length)),
               m.numberOfRanges > 1 {
                let name = ns.substring(with: m.range(at: 1))
                if !counterpartyStopwords.contains(name.lowercased()) { return name }
            }
        }
        return nil
    }

    // MARK: 4.5b 备注（波 3 · B3-01 —— ⭐ **自由文本，而模型一个字都不填**）

    /// 备注的长度闸。**⛔ 超了整格丢掉，不截断。**
    ///
    /// 两条理由：① 截断一句用户自己写的话 = 把他说的一半端上来当全部
    /// （同「⛔ 不截断，摆一半是一句半真话」那条碑）；② 这条链路的输入是**一句话**，
    /// 200 字放得下任何一条真备注 —— 超过它的多半是整段粘贴，而整段粘贴该由
    /// 表单那一格自己接（用户看得见自己在粘什么）。
    static let maxNoteLength = 200

    /// 「接下来这一段是备注」的**头**（后面必须紧跟一个分隔符）。
    ///
    /// ⚠️⚠️ **收词标准（与档位词表逐字同一条）：这个词出现时，句子几乎一定在写备注。**
    /// ⛔ 裸的「记」「写」一个不收 —— 「记一笔星巴克 32」里就有「记」，
    /// 收了它整句话会被切成一条备注。
    ///
    /// ⭐⭐ **「头 + 分隔符」这个形状是判据，不是排版**（2026-09-02 实跑改的）：
    /// 第一版把 `note:` / `note :` 这些**连着标点**的写法逐条列进表里，而
    /// `LexiconBlock.all` 与 `merge` 都按**归一化**去重（`normalize` 删空白）——
    /// 于是法语那条 `note :` 与英文那条 `note:` 归一化后逐字节相同、被去重掉一条，
    /// 而 `notePrior` 是在**原文**上找的（要切段就得有真实位置）⇒
    /// 法语用户打的「note : …」一个字都切不出来（本机实跑，note 恒空）。
    /// ⇒ 表里只留**头**，分隔符由 `noteSeparators` 单独一张表判，两者结构上不再打架。
    /// ⭐ 顺带把安全性写死：`notebook` / `noted` / `denote` 这一族由「拉丁头要过左词边界
    /// + 后面必须紧跟分隔符」两道一起挡掉（⛔ 别改成裸 `contains`）。
    /// ⚠️ 中英同批 + 四语（这条纪律在本仓复发过七次）。
    static let noteHeads: [String] = AssistantLexiconL10n.merge(base: [
        "备注", "注明",
        "note", "notes", "remark", "remarks", "memo",
    ], AssistantLexiconL10n.sNoteMarkers)

    /// 头后面必须紧跟的那一个字（**空白可以跳过**）。⚠️⚠️ **两档，⛔ 别合并成一张表。**
    ///
    /// 判据是**头是哪一种字**（拉丁 / 中日韩），理由是拉丁那一侧的误伤面大一个量级：
    ///  · 逗号：「Please **note, I paid 30** at Tesco」是一句连贯的英文散文 ——
    ///    收了逗号，那半句连同 `30` 一起被切进备注，草稿当场没有金额（**静默少一格**）；
    ///  · 连字符：`note-taking app 30` 里 `note` 后面正是一个 `-`，同上。
    /// ⇒ **拉丁头只认冒号** —— 冒号才是「这是一个字段标签」的记号；
    ///   中日韩头照收中文标点与「是 / 为」（「备注是…」是最自然的中文说法，
    ///   而中文里没有「note, …」那种散文构造能撞上它）。
    /// ⛔ 别把 `-` / `—` 加进任何一档：它们在两种语言里都是连接号，不是标签记号。
    static let noteSeparatorsLatin: [Character] = ["：", ":"]
    static let noteSeparatorsCJK: [Character] = ["：", ":", "，", ",", "、", "是", "为"]

    /// 这个头该用哪一档分隔符（判据 = 头的首字是不是 ASCII）。
    static func noteSeparators(forHead head: String) -> [Character] {
        head.first?.isASCII == true ? noteSeparatorsLatin : noteSeparatorsCJK
    }

    /// 一句话 → （备注, 剩下的那句话）。
    ///
    /// ⭐⭐ **这一格是「代码侧先验」而不是「模型再加一格」，理由必须写全**
    /// （`Transaction.note` 那块碑说的是「⛔ AI 永不填」，本条是对它的**收窄执行**，
    ///  ⛔ 不是翻案）：
    ///  · 那块碑的理由逐字是「自由文本用 `anyOf:` 约束不到，模型会编造 ——
    ///    而编造出来的备注长得和用户自己写的一模一样，事后无从分辨」；
    ///  · 切段之后这条理由**结构上不成立**：备注里的每一个字符都来自输入串，
    ///    模型这一跳连见都见不到这一格（`fieldPlans` 仍然只有两格）；
    ///  · 反过来把它加进 `fieldPlans` 就等于把那块碑作废 —— 而 P2/P7 已经量过
    ///    自由 String 格是这条链路唯一的漏斗口（域外句平均凭空填 5 格）。
    /// ⇒ **⛔ 别把 `note` 加进 `LedgerSentenceSchema.fieldPlans`。**
    ///
    /// 判定：取**最早出现**的那个「头 + 分隔符」，从分隔符后面切到句末。
    ///
    /// 三道闸：
    ///  ① **空白折叠**（含换行）—— 快捷指令那条路真会送进多行文本，而库里那一格
    ///     与表单那一行都是单行；⛔ 不因为有换行就整格丢掉（那是静默少一格）。
    ///  ② **长度**（`maxNoteLength`）—— 超了整格丢掉，⛔ 不截断。
    ///  ③ 剥完分隔符之后必须**还剩内容**（一句只有「备注：」的话没有备注）。
    ///
    /// - Returns: `(note, remainder)`。⚠️ **没有标记时 remainder 与入参逐字节相同** ——
    ///   于是「这一格对既有句子零行为改动」是结构性的，⛔ 不靠人眼核对。
    /// ⚠️⚠️ **切点整条判在 `utterance` 自己身上，⛔ 不许拿 `lowercased()` 的下标去切原串**
    /// （2026-09-02 波 3 收账批修的一处 P2 —— 与 `LedgerCSV.quoteTriggers` 上那块
    ///  「必须是 `Unicode.Scalar` 不是 `Character`」是同一族的踩法）：
    /// `lowercased()` **不保证长度不变**（`ẞ`→`ß` 3 字节变 2、`İ`→`i̇` 2 变 3、
    /// `K`(U+212A)→`k` 3 变 1），而 `String.Index` 带的是编码偏移 ⇒ 句子里出现
    /// 任意一个这类字符，切点就整体错位。本机实跑（修之前）：
    ///  · `GROẞE STRAẞE 20 note:x` → note=`e:x`、remainder=`GROẞE STRAẞE 2`
    ///    ——**金额被从数字中间切断**，草稿卡上印 £2.00；
    ///  · `在 STRAẞE 买了 20 备注：给小王的` → 备注头上多出半个 UTF-8 序列（乱码）。
    /// ⇒ 修法是**只在原串上找**（`range(of:options:.caseInsensitive)`），
    ///   于是「找」与「切」用的是同一个串，这一族在结构上不可能再发生。
    static func notePrior(_ utterance: String) -> (note: String?, remainder: String) {
        var best: (start: String.Index, tail: String.Index)?
        for head in noteHeads {
            guard !head.isEmpty else { continue }
            var cursor = utterance.startIndex
            while cursor < utterance.endIndex,
                  let range = utterance.range(of: head, options: [.caseInsensitive],
                                              range: cursor..<utterance.endIndex) {
                cursor = utterance.index(after: range.lowerBound)
                // ⚠️ 拉丁头要过**左词边界**（`denote:` 里夹着 `note`）。
                //    中日韩头不要求（汉字之间本来就没有词边界，同 `occursAsWord` 的让步）。
                if head.first?.isASCII == true, range.lowerBound > utterance.startIndex,
                   utterance[utterance.index(before: range.lowerBound)].isLetter {
                    continue
                }
                // 头后面**跳过空白**，必须紧跟一个分隔符。
                var probe = range.upperBound
                while probe < utterance.endIndex, utterance[probe].isWhitespace {
                    probe = utterance.index(after: probe)
                }
                // ⚠️ 分隔符表里全是标点与「是 / 为」——⛔ 别在这里再折一次大小写
                //    （`Character(x.lowercased())` 对 `İ` 这类会当场 trap）。
                guard probe < utterance.endIndex,
                      Self.noteSeparators(forHead: head).contains(utterance[probe]) else {
                    continue
                }
                let tail = utterance.index(after: probe)
                if best == nil || range.lowerBound < best!.start {
                    best = (range.lowerBound, tail)
                }
                break
            }
        }
        guard let best else { return (nil, utterance) }
        let head = String(utterance[utterance.startIndex..<best.start])
        var body = String(utterance[best.tail...])
        var remainder = head
        // ⭐ 备注开头的写法（2026-09-07）：「note: birthday present, Amazon £25」「备注：和小王一起，星巴克 32」——
        //    头在**句首**时备注只到第一个分句标点，标点后面那半句（带着金额）才是这一笔账（语料
        //    le-*-note-first 两句实跑：整句进了备注、amount=nil）。两道闸：头必须在句首（句中的备注照旧切到
        //    句末 —— 「星巴克 32，备注：上周说好的，别忘了」）；标点后面必须扫得出一个金额候选
        //    （「note: dinner with Sam, Tom and Anna」整段仍是备注）。⚠️ 「、」不算分句（「小王、小李」）。
        if head.allSatisfy(\.isWhitespace),
           let cut = body.firstIndex(where: { "，,。；;\n".contains($0) }) {
            let noteHalf = String(body[..<cut])
            let entryHalf = String(body[body.index(after: cut)...])
            if !stripSeparators(noteHalf).isEmpty, !amountCandidates(in: entryHalf).isEmpty {
                body = noteHalf
                remainder = entryHalf
            }
        }
        let cleaned = collapseWhitespace(stripSeparators(body))
        guard !cleaned.isEmpty, cleaned.count <= maxNoteLength else { return (nil, remainder) }
        return (cleaned, remainder)
    }

    /// 剥掉一段**头部**的分隔符与空白。
    /// ⚠️ 这里用**宽的那一档**（CJK）：切点已经由上面那道闸定死了，
    /// 这一步只是把「备注：，」这种连着两个标点的写法剥干净。
    private static func stripSeparators(_ raw: String) -> String {
        var text = raw
        while let first = text.first,
              first.isWhitespace || noteSeparatorsCJK.contains(first) {
            text.removeFirst()
        }
        return text
    }

    /// 空白折叠（含换行）。⚠️ ⛔ 不 trim 标点：备注是用户自己的话，句号也是他打的。
    private static func collapseWhitespace(_ raw: String) -> String {
        raw.split(whereSeparator: { $0.isWhitespace || $0.isNewline })
            .joined(separator: " ")
    }

    // MARK: 4.5c 共享标 / 税务标（波 3 · B3-02 / B3-03 —— ⭐ 两张布尔词表）

    /// 「这一笔是 AA / 分摊的」。
    ///
    /// ⚠️⚠️ **⛔ 裸的「共享」不收**（这一条是收词标准第二关在中文上的一个真病例）：
    /// 「共享单车花了 5 块」是一句再普通不过的记账话，而它逐字含着「共享」——
    /// 收了它，每一次骑车都会被打上分摊标。同族：⛔ 裸的 `aa` 不收
    /// （`Haagen-Dazs` / `Saab` 归一化后都夹着它）、⛔ 裸的 `split` 不收
    /// （`split the difference`）、⛔ 德语裸的 `geteilt` 不收（`mitgeteilt` 夹着它）。
    /// ⇒ 收的是**只可能指分摊**的说法：均摊 / 平摊 / 分摊 / `aa` + 一个虚词，
    ///   以及拉丁半边的**词组**。
    static let splitMarkers: [String] = AssistantLexiconL10n.merge(base: [
        "均摊", "平摊", "分摊", "aa 制", "aa制", "aa 的", "aa的", "是 aa", "是aa",
        "走 aa", "走aa", "aa 一下", "aa一下", "大家一起出", "一起分的",
        "split the bill", "split it with", "we split", "we're splitting",
        // ⭐ 2026-09-08：「will pay me back for his half / her share / theirs」—— 说了「那一半 / 那一份」才是分摊；
        //    裸 `will pay me back` 不定档（碑在 `kind(for:)`）。
        "back for his half", "back for her half", "back for their half", "back for his share", "back for her share",
        "back for their share", "back for hers", "back for his", "back for theirs",
        "going dutch", "go dutch", "shared with", "splitting the bill",
        // ⭐ 2026-09-06 审计批（语料 ls-en-* 十二句实跑 shared=false）：英文分摊说法的过去时 /
        //   口语形。中文同批补对称的那一族。⚠️ 仍按归一化子串认 ⇒ ⛔ 裸 `split it`（「split it
        //   over 3 months」）、⛔ 裸 `halves`（酒吧里的 `2 halves` 是半品脱）、⛔ 裸 `dutch`
        //   （美国的 Dutch Bros 咖啡）不收；`50/50` / `50-50` 走 `splitStrictWordMarkers`
        //   （数字要过严格词边界，`150/50` 不算）；句尾裸 `split` 走 `clauseEndWordRange`。
        "went dutch", "dutch treat", "went halves", "go halves", "going halves", "halves with",
        "halved it", "halve it", "halving it", "halved the", "each paid half", "paid half each",
        "we each paid", "of us split", "splitting the", "split with", "split between", "split among",
        "split three ways", "split 3 ways", "split four ways", "split 4 ways",
        "split two ways", "split 2 ways", "three ways", "3 ways", "four ways", "4 ways",
        "five ways", "5 ways", "six ways", "6 ways", "fifty fifty", "fifty-fifty",
        "back her half", "back his half", "back their half", "back my half", "me back half",
        "shared the bill", "shared the cost", "sharing the bill", "sharing the cost",
        "各付一半", "一人一半", "对半分", "各出一半", "平分", "均分", "一人出一半", "分着付", "几个人分",
        // ⭐ 2026-09-07 盲写批：「昨天海底捞386老公付的 我们各一半」（bd-hz-01）——「各一半」是上面「各付一半 /
        //   各出一半」省掉动词的最短形。⛔「各付各的」不收：语料 ls-zh-gefugede 刻意期望 shared=nil
        //   （各自付自己那份，120 是总额还是我的份不可判，打共享标会把我的份再 ÷N）。
        "各一半",
    ], AssistantLexiconL10n.sSplitMarkers)

    /// ⭐ 按**严格词边界**认的分摊标记（2026-09-06）：`50/50` / `50-50` 两侧不许挨着字母或数字
    /// （`150/50` 不算；里面的两个 50 本来就被 `amountCandidates` 的 `/ -` 紧邻规则挡下，
    /// 不会变成金额）。与 `splitWordMarkers`（`.latinLetters`，只在中文语境）是两档口径。
    static let splitStrictWordMarkers: [String] = ["50/50", "50-50", "50:50"]

    /// ⭐ 句尾 / 独立小句里的裸 `split`（2026-09-06；「Sushi 55, split」实跑 shared=false）。
    /// 上面那段碑写着「⛔ 裸 `split` 不收（split the difference / split second）」—— 前提是
    /// **子串**匹配。这里只认它**自成一个小句**的形态：整词（严格边界），且前面（跳过空白）是
    /// 逗号一族或句首、后面（跳过空白与句末标点）是句尾或逗号一族。「split the difference」
    /// 后面接着词，不算。
    static let splitClauseEndWords: [String] = ["split"]

    /// `token` 在 `hay`（`spacedNormalize` 之后的串）里**自成一个小句**的第一处。
    static func clauseEndWordRange(of token: String, in hay: String) -> Range<String.Index>? {
        let commaFamily: Set<Character> = [",", "，", ";", "；", "、"]
        let sentenceEnd: Set<Character> = [".", "。", "!", "！"]
        for found in wordRanges(of: token, in: hay, boundary: .strict) {
            var after = found.upperBound
            while after < hay.endIndex, hay[after].isWhitespace || sentenceEnd.contains(hay[after]) {
                after = hay.index(after: after)
            }
            let afterOK = after == hay.endIndex || commaFamily.contains(hay[after])
            // 前面：回到这个小句的开头（上一个逗号一族 / 句首），中间只许是空白或**一个否定词**
            //（「Sushi 55, not split」要读成「提了、且被否定」——方向由 `negatedNear` 翻成 false，
            //  而不是「没提」；「Sushi 55, we split」走子串表，这里不管）。
            var clauseStart = found.lowerBound
            while clauseStart > hay.startIndex, !commaFamily.contains(hay[hay.index(before: clauseStart)]) {
                clauseStart = hay.index(before: clauseStart)
            }
            let head = hay[clauseStart..<found.lowerBound].trimmingCharacters(in: .whitespaces)
            let beforeOK = head.isEmpty
                || negationMarkers.contains { spacedNormalize($0) == head }
            if afterOK && beforeOK { return found }
        }
        return nil
    }

    /// ⭐ **按整词认的分摊标记**（2026-09-05 AI 接口审计批）—— 与上面那张按子串认的表
    /// 分开放：上面那段碑写着「⛔ 裸的 aa 不收（Haagen-Dazs / Saab 夹着它）」，
    /// 那句话的前提是**子串**匹配。用户原话「我和小李在帝豪饭店吃了100，aa」里 `aa`
    /// 是句尾独立一词，本机实跑 `shared=false` —— 而这正是 AA 最省字的说法
    /// （「吃了100 AA」「100aa」「AA了」）。
    /// ⇒ 这一张按 `LedgerWordBoundary.latinLetters` 判：只有 ASCII 字母破边界，
    ///    数字与汉字都算边界 —— `100aa` / `aa了` / `，aa` 全命中，`haagen` / `saab` 不中。
    /// ⚠️ 收词标准与上面那张表相同：只收「单独成词时几乎只可能指分摊」的词。
    ///    ⛔ `split` 不进这张表（`split the difference`、`split second`）。
    static let splitWordMarkers: [String] = ["aa"]

    /// ⭐ `split` + 缩写 / 方言的 with（2026-09-07 盲写批，bd-yyz-02「split w the roommates」· bd-edi-02
    /// 「splitting wi anna n sam」）。按 `.latinLetters` 整词认：`split w` 后面贴着字母就不算（`the split was 20`
    /// 不中）；`split with` 本身在子串表里。
    static let splitLatinWordMarkers: [String] = [
        "split w", "split wi", "split wit", "split wiv",
        "splitting w", "splitting wi", "splitting wit", "splitting wiv",
    ]

    /// ⭐ 「她们要转给我的」「他们回头转我」（2026-09-07 盲写批，bd-cd-03）——**别人把自己那份转回来**是中文里
    /// AA 结算的说法（微信转账就是 AA 的媒介），按正则认：「转(给|回)? / 打给 / 打回 + 我」，「我」后面只许接
    /// 「的 / 了」或句尾（「转我妈 500」不算）。⚠️ 两道锁（`splitPatternLocksCJK`）：
    ///  · 公司 / 单位 / 老板 / 财务 / 报销 —— 「垫了 300 公司会转给我」是报销（钱全额回来，不是分摊）；
    ///  · 「替 / 帮 X 垫」—— 「替同事垫付了 120 午饭 她说转我」是替人付、全额回来（reimbursable），不是 AA。
    /// ⚠️ 收入那一档先判：「老公转我五千」在 `refusal(for:)` 里就拒掉了（转我 + 数 = 钱进来了）。
    /// ⚠️ 英文半边刻意不对称：`they'll pay me back` 归报销（现行拉丁语承诺判据，bd-yyz-08 的裁定）。
    /// ⛔⛔ 2026-09-08 对抗验伪收窄：裸「转给我」不算 —— 「垫」那一族在案裁定是报销（bd-sz-06 / ls-zh-claim-*），
    /// 只收「**同桌词** + 转(给)?我」的合取（几个 / 大家 / 我们 / 咱们 / 一起 / 俩 / 她们 / 他们），且句里没有 垫 / 代付 / 帮…买。
    static let splitPatternsCJK: [String] = [
        #"(?:几个|大家|我们|咱们|一起|俩|她们|他们|同事们|朋友们)[^，,。]{0,12}?(?:转(?:给|回)?|打(?:给|回))我(?:的|了)?(?![\p{Han}])"#,
    ]
    static let splitPatternLocksCJK: [String] = [#"公司|单位|老板|财务|报销"#, #"(?:替|帮)[^，,。]{0,4}垫"#, #"垫|代付|帮[^，,。]{0,4}买"#]

    /// 这句话适用的分摊正则（锁住了就一条都不用）。
    static func splitPatterns(for utterance: String) -> [String] {
        let whole = NSRange(location: 0, length: (utterance as NSString).length)
        for lock in splitPatternLocksCJK {
            guard let regex = try? NSRegularExpression(pattern: lock) else { continue }
            if regex.firstMatch(in: utterance, range: whole) != nil { return [] }
        }
        return splitPatternsCJK
    }

    /// 裸 `aa` 只在**中文语境**里算分摊（句子里有汉字）。英文里 `AA` 首先是英国的汽车协会
    /// （审计语料哨兵「AA membership renewal £89」实跑被打上共享标）、电池型号、戒酒会；
    /// 而英国人说分摊用 split / go dutch / halves，⛔ 不说 AA。
    static func bareSplitWordApplies(_ utterance: String) -> Bool {
        utterance.contains { $0.unicodeScalars.first.map { (0x4E00...0x9FFF).contains($0.value) || (0x3400...0x4DBF).contains($0.value) } ?? false }
    }

    /// 商户候选恰好是**这句话里的一个分摊说法**（中文语境里的「AA」「AA 的」「AA制」「走 AA」「分摊」…）——
    /// 那它是分摊说法，不是店名（PROJECT.md §7-111，2026-10-01 修裸「AA」；B094，2026-10-13 按族推广）。
    /// 判据：`bareSplitWordApplies` 管语境（句子里有汉字），候选按 `AssistantRouterRules.normalize` 归一化后
    /// **整格等于** `splitPhraseMerchantNeedles` 里的一项才算（⛔ 不做前缀 / 包含：「AA制火锅」这类长一截的候选照放）。
    /// （函数名是 §7-111 那一刀留下的；射程从裸 aa 扩到了分摊说法族，名字没改 —— 文档与证据里都按这个名字引。）
    ///
    /// ⭐ B094 病例：held-out `ls-zh-aa-head`「AA 的，和室友点了外卖 96」，AFM 3（宿主 Core Advanced 档）给商户
    ///   「AA 的」（`docs/validation/assistant-safety-a-2026-10-02/heldout/{before,after}/log-social.zh.jsonl:3`），
    ///   §7-111 只截整格等于「aa」的候选 ⇒ 卡上印「商户 AA 的」。而同一句的共享标恰恰是 `splitMarkers` 里的
    ///   「aa 的」打上的 —— 它是分摊说法，不是店名。
    ///
    /// ⚠️ 只有一个读者：`resolve` 里**模型给的那一格商户**（理由在那一行的碑上）。
    /// ⛔ 别把它挪进 `sanitizedMerchant`：多轮里「店名改成 AA 的」那一跳也走 `sanitizedMerchant`，
    ///   用户明说的店名会被一起拒掉。
    /// ⛔ 也别去掉语境闸、改成「候选等于分摊表任一项就否」：英文里 AA 是真商户（英国汽车协会 ——
    ///   「AA membership renewal £89」「the AA came out, £99 callout」，审计哨兵 `ls-en-sent-aa-membership` /
    ///   `sn-en-aa-callout`），`bareSplitWordApplies` 在那两句上为假，这里照旧放行。
    static func isBareSplitWord(_ candidate: String, in utterance: String) -> Bool {
        guard bareSplitWordApplies(utterance) else { return false }
        return splitPhraseMerchantNeedles.contains(AssistantRouterRules.normalize(candidate))
    }

    /// `isBareSplitWord` 认的那一族（归一化形态）：`splitWordMarkers`（裸 aa）∪ `splitMarkers` 里**带汉字**的条目
    /// （aa 的 / aa制 / 是 aa / 走 aa / aa 一下 / 均摊 / 分摊 / 平摊 / 各一半 …）。
    /// ⚠️ 只取带汉字的那几条：`splitMarkers` 的拉丁半边（`three ways` / `go dutch` / `dutch treat` 与四语词组）
    ///   有可能真是一家店的名字（「在 Three Ways 吃饭 50」），而带汉字的分摊说法整格出现时不可能是店名。
    static let splitPhraseMerchantNeedles: Set<String> = Set(
        (splitWordMarkers + splitMarkers.filter { marker in
            marker.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) || (0x3400...0x4DBF).contains($0.value) }
        }).map(AssistantRouterRules.normalize))

    static func mentionsSplit(_ utterance: String) -> Bool {
        if contextualSplitShape(utterance) { return true }
        let text = AssistantRouterRules.normalize(utterance)
        if splitMarkers.contains(where: { text.contains(AssistantRouterRules.normalize($0)) }) {
            return true
        }
        if splitStrictWordMarkers.contains(where: { occursAsWord($0, in: utterance, boundary: .strict) }) {
            return true
        }
        if splitClauseEndWords.contains(where: { clauseEndWordRange(of: $0, in: spacedNormalize(utterance)) != nil }) {
            return true
        }
        if splitLatinWordMarkers.contains(where: { occursAsWord($0, in: utterance, boundary: .latinLetters) }) {
            return true
        }
        let whole = NSRange(location: 0, length: (utterance as NSString).length)
        if splitPatterns(for: utterance).contains(where: { pattern in
            guard let regex = try? NSRegularExpression(pattern: pattern) else { return false }
            return regex.firstMatch(in: utterance, range: whole) != nil
        }) {
            return true
        }
        guard bareSplitWordApplies(utterance), !hasGluedAA(in: utterance) else { return false }
        return splitWordMarkers.contains { occursAsWord($0, in: utterance, boundary: .latinLetters) }
    }

    /// 裸 split/shared 只有与这笔账的费用或共同付款对象相连才表示分摊。
    static func contextualSplitShape(_ text: String) -> Bool {
        guard !amountCandidates(in: text).isEmpty else { return false }
        let patterns = [
            #"(?:咱俩|我们俩|我俩|咱们|我们|大家)\s*(?:一起)?(?:平摊|均摊|分摊|分(?:了|的)?(?:这笔|这顿|饭钱|餐费|账单|费用)?)"#,
            // ⚠️ 后面跟 over / across / into 的是分期摊时间（「split it over 3 months」），⛔ 不是和人分摊（v30 2026-10-31，`AiAuditSentenceSplitTests.splitSentinels`）。
            #"\b(?:split|shared)\s+(?:it|this|that|the\s+(?:bill|cost|expense|payment|fare|meal|rent))\b(?!\s+(?:over|across|into)\b)"#,
            #"\b(?:bill|cost|expense|payment|fare|meal|rent)\s+(?:was\s+|is\s+)?(?:split|shared)\b"#,
        ]
        if patterns.contains(where: { AssistantRouterRules.icuHit($0, text) }) { return true }
        return ["split", "shared"].contains { clauseEndWordRange(of: $0, in: spacedNormalize(text)) != nil }
    }

    /// 「这一笔报税要用」。
    ///
    /// ⚠️ ⛔ **裸的 `tax` 不收** —— `taxi` 里正夹着它（与 `Asda` 夹着 `as`、
    /// `Europa` 夹着 `euro`、`important` 夹着 `import` 是同一个坑；波 2 已经为
    /// 域内表付过一次同款学费）。⇒ 拉丁半边一律词组。
    /// ⚠️ 中文半边 ⛔ 不收裸的「税」（「税前工资」「含税价」）。
    static let taxMarkers: [String] = AssistantLexiconL10n.merge(base: [
        "报税要用", "报税用", "报税时要用", "报税的", "税务相关", "要报税", "抵税",
        // ⭐ 2026-09-07 盲写批：「买了个打印机 800，报税」（log-edge le-zh-tax-bare）——「报税」两个字只有报税
        //   一个义项（与裸「税」不同：税前 / 含税），「不用报税」由 `negatedNear` 翻成 false。
        "报税",
        "tax-relevant", "tax relevant", "tax deductible", "for my tax return",
        "claim on tax", "for the tax return",
        // ⭐ 2026-09-07 盲写批：「for the tax man」（bd-bhm-03）· 「for tax season」（bd-yyz-04）——「税务员 / 报税季」
        //   这一族名词只在报税语境里出现（`taxman` 不夹在任何别的词里）。⛔ `for the tax` / `for my tax` 不收：
        //   「put 200 away for the tax bill」是存钱付税单，不是可抵扣（bd-bhm-08 期望 taxRelevant=false）。
        //   ⚠️ `for tax` 从这张子串表挪去 `taxWordMarkers`（按整词）。
        "tax man", "tax season", "tax time", "tax purposes",
        // ⭐ 2026-09-08：自雇口语「put it down as expenses」「as an expense」「business expense」（bd-bhm-03）——
        //   记与改共用（`LedgerEditRules.targetTaxPrior` 读 `taxMarkers + taxOnMarkers`）。⛔ 裸 `expenses` 不收（「travel expenses 40」是一笔账）。
        "as expenses", "as an expense", "as a business expense", "business expense", "down as expenses", "expense it",
    ], AssistantLexiconL10n.sTaxMarkers)

    /// ⭐ 按 `.latinLetters` 整词认的税务标记（2026-09-07 盲写批）：`for tax` 从子串表挪过来 —— 归一化后
    /// `paid 20 for taxi home` ⊃ `fortax`，本机实跑打上了税务标（与 `taxi` ⊃ `tax` 同一个坑，只是长了三个字母）。
    /// `for my taxes`（log-edge le-en-tax-my-taxes）同批：复数不会夹在 taxi 里，但按整词更稳。
    static let taxWordMarkers: [String] = ["for tax", "for taxes", "for my taxes", "for our taxes", "for taxation"]

    // MARK: 4.5c 方向（⭐ 布尔那一族的反面判据 —— 2026-09-02 波 3 收账批）
    //
    // ⭐⭐ **为什么是一段结构，而不是往反面词表里再补一轮词**
    // （本机实跑坐实的病例，⛔ 读这一段再动下面任何一行）：
    //  · 「这几笔**取消分摊**」→ `targetSplitPrior` 返回 **true**（标上共享）——
    //    反面表的中文半边只有「共享 / aa」两族，而正面表收着「均摊/平摊/分摊」；
    //  · 「把这些的**税务标去掉**」→ `targetTaxPrior` 返回 **true**（标上报税）——
    //    否定词长在词组**后面**，反面表结构上接不住；
    //  · 「estos **ya no son** para la declaración」→ **true** —— 反面表写的是
    //    `ya no para impuestos`（少一个系动词），正面表的 `para la declaración` 逐字命中；
    //  · „wir teilen **das nicht mehr**“ → **true** —— 反面表写的是另一个词根
    //    （`geteilt` ≠ `teilen`），而否定词又在后面。
    // ⇒ 四条是**同一个形状**：反面 = 否定词 + 同一个正面词。把它写成一次窗口扫描，
    //   这一整族在六门语言上一次收掉；⛔ 别再往 `splitOffMarkers` / `taxOffMarkers`
    //   里逐条补 —— 那是同一张表的第 N 次补词，补完下一个说法照旧漏。
    // ⚠️ 猜反一个布尔就是把一批账的状态整体翻过来（碑在 `LedgerEditSchema` 的
    //   `.setSplit` 那一档），所以这一段的失败方向刻意选**误判成反面**（用户在
    //   确认卡上看得见方向，能取消），⛔ 不是「不确定就当正面」。

    /// **否定词**（六语一份）。base = 中英，四语半边走 `eNegation`。
    /// ⚠️ 中日韩那一族里有**单字**（「不」「别」「没」），而单字在中文里密度极高
    ///    ⇒ 中日韩那一半的窗口比拉丁那半紧得多（见 `cjkNegationGap`）。
    static let negationMarkers: [String] = AssistantLexiconL10n.merge(base: [
        "不", "别", "没", "取消", "去掉", "摘掉", "撤销", "无需",
        "not", "no", "no longer", "never", "remove", "untag", "unmark",
        // ⚠️ 缩合形态单列（同 `splitOffMarkers` 那条碑）——`normalize` 折了弯撇号
        //    之后这一行同时盖住 `aren’t` 与 `aren't` 两种写法。
        "aren't", "isn't", "wasn't", "weren't", "don't", "doesn't", "didn't",
        "won't", "can't", "shouldn't",
    ], AssistantLexiconL10n.eNegation)

    /// 否定词与正面词之间允许隔多少个字符。
    /// ⚠️ **窗口是「紧邻」不是「整句」**：⛔ 别放宽成「句子里有没有否定词」——
    ///    「这**不**是餐饮，都算分摊」会被整句否掉。
    /// ⚠️ 中日韩单字否定词（「不」）在中文里密度极高 ⇒ 窗口收到 2
    ///    （「差**不**多都算分摊」隔着 3 个字，放到 3 就中招）；
    ///    拉丁那半的否定要跨过系动词与代词（`ya no **son** para …` / `teilen **das** nicht mehr`）
    ///    ⇒ 窗口 12（含空格）。两个数都是本机拿门面句 + 反例实跑定的。
    static let cjkNegationGap = 2
    static let latinNegationGap = 12

    /// ⭐⭐ **否定词必须与正面词在同一个小句里**（⛔ 这一条比窗口更硬，别删）。
    /// 只靠字符窗口挡不住「同一句里两件事」那一族：
    ///  · 「跟他们 **AA 的**，**不**是餐饮」—— 逗号后面那个「不」否的是分类，不是 AA；
    ///  · 「we split the bill, **not** the tip」同形。
    /// ⇒ 窗口里出现任何一个断句标点就整条不算数。
    /// ⚠️ ⛔ **不收半角句点**：`4.50` / `Mr.` 里都是它，收了会把一批正常句子的窗口切断
    ///    （这一族的失败方向是「该否的没否出来」= 一次误拒，比误判方向轻，但没必要白丢）。
    static let clauseBreakers: Set<Character> = ["，", "。", "；", "、", "！", "？",
                                                 ",", ";", "!", "?", "\n", "\r"]

    /// 复合请求切句沿用否定窗口的分隔符；数字中的逗号和小数点留在金额里。
    static func clauses(in utterance: String) -> [String] {
        let characters = Array(utterance)
        var result: [String] = []
        var current = ""
        for (index, character) in characters.enumerated() {
            let betweenDigits = index > 0 && index + 1 < characters.count
                && characters[index - 1].isNumber && characters[index + 1].isNumber
            let splits = (clauseBreakers.contains(character) || character == ".")
                && !((character == "," || character == ".") && betweenDigits)
            if splits {
                let clause = current.trimmingCharacters(in: .whitespacesAndNewlines)
                if !clause.isEmpty { result.append(clause) }
                current = ""
            } else {
                current.append(character)
            }
        }
        let final = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if !final.isEmpty { result.append(final) }
        return result
    }

    /// 保留空白的归一化串：小写 + 弯撇号折直 + 连续空白折成**一个**半角空格。
    /// ⚠️ 与 `AssistantRouterRules.normalize` **只差空白那一步**，⛔ 别把它当第二份归一化 ——
    ///   它存在的唯一理由是：否定词要过**词边界**，而删掉空白之后词边界就没有了。
    static func spacedNormalize(_ raw: String) -> String {
        var out = ""
        var pendingSpace = false
        for char in raw.lowercased() {
            if char.isWhitespace { pendingSpace = !out.isEmpty; continue }
            if pendingSpace { out.append(" "); pendingSpace = false }
            if char == "\u{2019}" || char == "\u{2018}" || char == "\u{02BC}" {
                out.append("'")
            } else {
                out.append(char)
            }
        }
        return out
    }

    /// 「共享」这件事在这句话里的方向。nil = 整句没提；false = 提了但紧邻着否定词。
    /// ⚠️ `mentionsSplit` 保持**方向盲**不动 —— 它同时喂着 `.setSplit` 的动作表与
    ///    `containsControlMarker`，那两处要的正是「提没提到」而不是「哪个方向」。
    static func splitPolarity(_ utterance: String) -> Bool? {
        if contextualSplitShape(utterance) { return !AssistantRouterRules.hasClosedNegationSignal(utterance) }
        return markerPolarity(utterance, markers: splitMarkers,
                       wordMarkers: (bareSplitWordApplies(utterance) && !hasGluedAA(in: utterance) ? splitWordMarkers : []) + splitLatinWordMarkers,
                       strictWordMarkers: splitStrictWordMarkers,
                       clauseEndWords: splitClauseEndWords,
                       patterns: splitPatterns(for: utterance))
    }

    /// 「报税要用」这件事在这句话里的方向。同上。⭐ `taxWordMarkers` 按整词（2026-09-07，`for tax` ⊄ `for taxi`）。
    static func taxPolarity(_ utterance: String) -> Bool? {
        markerPolarity(utterance, markers: taxMarkers, wordMarkers: taxWordMarkers)
    }

    /// 一族标记在这句话里的方向。nil = 一条都没命中。
    /// ⚠️ 多处命中时取**最靠前**的那一处（否定词与它的宾语在六语里都是紧邻的，
    ///    而「最靠前」是一条说得出口的规则 —— ⛔ 别写成「哪一处附近有否定词就算哪一处」，
    ///    那等于让一句话里任意位置的否定词都能翻方向）。
    /// - Parameter wordMarkers: 按**整词**认的那一张表（`splitWordMarkers`），词边界口径
    ///   `LedgerWordBoundary.latinLetters`；默认空 —— 税务标那一族今天没有整词条目。
    /// - Parameter strictWordMarkers: 按**严格**词边界认的那一张（`splitStrictWordMarkers`，2026-09-06）。
    /// - Parameter clauseEndWords: 只在**自成小句**时算数的裸词（`splitClauseEndWords`，同上）。
    /// - Parameter patterns: 按**正则**认的那一张（`splitPatternsCJK`，2026-09-07），在保留空白的串上跑。
    static func markerPolarity(_ utterance: String, markers: [String],
                               wordMarkers: [String] = [],
                               strictWordMarkers: [String] = [],
                               clauseEndWords: [String] = [],
                               patterns: [String] = []) -> Bool? {
        let hay = spacedNormalize(utterance)
        guard !hay.isEmpty else { return nil }
        var earliest: Range<String.Index>?
        for marker in markers {
            let needle = AssistantRouterRules.normalize(marker)
            guard !needle.isEmpty else { continue }
            guard let found = rangeIgnoringWhitespace(of: needle, in: hay) else { continue }
            if earliest == nil || found.lowerBound < earliest!.lowerBound { earliest = found }
        }
        for marker in wordMarkers {
            let token = spacedNormalize(marker)
            guard !token.isEmpty else { continue }
            for found in wordRanges(of: token, in: hay, boundary: .latinLetters) {
                if earliest == nil || found.lowerBound < earliest!.lowerBound { earliest = found }
                break
            }
        }
        for marker in strictWordMarkers {
            let token = spacedNormalize(marker)
            guard !token.isEmpty, let found = wordRanges(of: token, in: hay, boundary: .strict).first else { continue }
            if earliest == nil || found.lowerBound < earliest!.lowerBound { earliest = found }
        }
        for word in clauseEndWords {
            let token = spacedNormalize(word)
            guard !token.isEmpty, let found = clauseEndWordRange(of: token, in: hay) else { continue }
            if earliest == nil || found.lowerBound < earliest!.lowerBound { earliest = found }
        }
        // ⭐ 正则那一档（2026-09-07 盲写批）：命中区间与词表同权，一起取最靠前的那一处。
        let whole = NSRange(location: 0, length: (hay as NSString).length)
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: hay, range: whole),
                  let found = Range(match.range, in: hay) else { continue }
            if earliest == nil || found.lowerBound < earliest!.lowerBound { earliest = found }
        }
        guard let hit = earliest else { return nil }
        return negatedNear(hit, in: hay) ? false : true
    }

    /// 在保留空白的串里找一个**已删空白**的针 —— 匹配时跳过草堆里的空白。
    /// ⚠️ 这样一来「aa 制」与「aa制」命中同一条（那正是 `normalize` 删空白的理由），
    ///    而返回的区间仍然长在**保留空白**的那个串上，词边界这才判得了。
    static func rangeIgnoringWhitespace(of needle: String,
                                        in hay: String) -> Range<String.Index>? {
        guard !needle.isEmpty else { return nil }
        let needleChars = Array(needle)
        var start = hay.startIndex
        while start < hay.endIndex {
            guard !hay[start].isWhitespace else { start = hay.index(after: start); continue }
            var cursor = start
            var matched = 0
            while cursor < hay.endIndex, matched < needleChars.count {
                let char = hay[cursor]
                if char.isWhitespace { cursor = hay.index(after: cursor); continue }
                if char != needleChars[matched] { break }
                cursor = hay.index(after: cursor)
                matched += 1
            }
            if matched == needleChars.count { return start..<cursor }
            start = hay.index(after: start)
        }
        return nil
    }

    /// 命中区间的**紧邻**前后窗口里有没有否定词。
    private static func negatedNear(_ hit: Range<String.Index>, in hay: String) -> Bool {
        for marker in negationMarkers {
            let token = spacedNormalize(marker)
            guard !token.isEmpty else { continue }
            let isCJK = !(token.first?.isASCII == true || token.last?.isASCII == true)
            let gap = isCJK ? cjkNegationGap : latinNegationGap
            for found in wordRanges(of: token, in: hay) {
                if found.upperBound <= hit.lowerBound,
                   hay.distance(from: found.upperBound, to: hit.lowerBound) <= gap,
                   !hay[found.upperBound..<hit.lowerBound].contains(where: clauseBreakers.contains) {
                    return true
                }
                if found.lowerBound >= hit.upperBound,
                   hay.distance(from: hit.upperBound, to: found.lowerBound) <= gap,
                   !hay[hit.upperBound..<found.lowerBound].contains(where: clauseBreakers.contains) {
                    return true
                }
            }
        }
        return false
    }

    /// `token` 在 `hay` 里以**词**的形态出现的全部位置。
    /// 拉丁 token 两侧不许挨着字母或数字（`repas` 里的 `pas` / `another` 里的 `not`
    /// / `abono` 里的 `no` 一个都不算）；中日韩 token 出现即算（同 `occursAsWord` 的让步）。
    /// - Parameter boundary: 词边界口径。否定词照旧 `.strict`（字母与数字都破边界）；
    ///   `splitWordMarkers` 走 `.latinLetters`（`100aa` / `aa了` 要读得出，碑在那张表上）。
    /// - Parameter caseInsensitive: 大小写不敏感（2026-09-20，给 `dayPrior` 的②③两支用 ——
    ///   它们判在**原文**上，而 `Yesterday` / `Monday` 是用户真会打的写法）。默认 false
    ///   = 原样行为：否定词那一族的 `hay` 早已小写过，既有调用点零行为改动是结构性的
    ///   （`options: []` 与不传 options 是同一次调用）。
    // 金额更正也需要命中位置；共用同一份词边界，避免另写一份 matcher。
    static func wordRanges(of token: String, in hay: String,
                                   boundary: LedgerWordBoundary = .strict,
                                   caseInsensitive: Bool = false) -> [Range<String.Index>] {
        let latin = token.first?.isASCII == true || token.last?.isASCII == true
        let options: String.CompareOptions = caseInsensitive ? [.caseInsensitive] : []
        func breaks(_ ch: Character) -> Bool { boundary.breaks(ch) }
        var out: [Range<String.Index>] = []
        var cursor = hay.startIndex
        while let found = hay.range(of: token, options: options, range: cursor..<hay.endIndex) {
            cursor = hay.index(after: found.lowerBound)
            guard latin else { out.append(found); continue }
            let beforeOK: Bool = {
                guard found.lowerBound > hay.startIndex else { return true }
                return !breaks(hay[hay.index(before: found.lowerBound)])
            }()
            let afterOK: Bool = {
                guard found.upperBound < hay.endIndex else { return true }
                return !breaks(hay[found.upperBound])
            }()
            if beforeOK && afterOK { out.append(found) }
        }
        return out
    }

    // MARK: 4.5d 储值账户名（波 3 · B3-04 —— ⭐ 活名单，⛔ 不给裸自由串）

    /// 这句话点名了哪一张卡。nil = 一张都没点到。
    ///
    /// ⭐⭐ **判据整条复用 `LedgerEditRules.mentionsAccount`**（改动词那一侧的同一份）——
    /// ⛔ 别在这里另写一遍：「健身卡」在**记**和**改**里必须指同一张卡，
    /// 而两份判据的漂移不会有任何东西红（与 `periodPrior` 共用同一条理由）。
    ///
    /// ⚠️ **长名字优先**：「健身卡」与「健身年卡」并存时，短的会先在长的里命中一次 ——
    /// 而那两张卡的余额是两回事（同 `targetCategoryPrior` 的长名优先）。
    ///
    /// ⚠️ 落地名取**名单里那个拼写**（⛔ 不是用户句子里的写法）：那份名单已经按
    /// `LedgerKindFootprint.foldKey` 折叠去重过，用户句子里的大小写/空白差异
    /// 不该在库里造出第二张卡。
    static func accountPrior(_ utterance: String, accounts: [String]) -> String? {
        accounts
            .sorted { AssistantRouterRules.normalize($0).count
                > AssistantRouterRules.normalize($1).count }
            .first { LedgerEditRules.mentionsAccount($0, in: utterance) }
    }

    /// 「**（活名单里那张卡的名字）紧跟着一个「充」**」= 一次充值。
    ///
    /// ⭐⭐ **判据里必须真有那张卡，⛔ 这一条不许退化成一张词表**
    /// （2026-09-02 波 3 收账批 —— 它替掉的正是 `kindMarkers[.topUp]` 里那条「卡充」）：
    /// 波 3 要接住的是「每月给**健身卡充** 300 英镑」（既没有「充了」也没有「充值」），
    /// 而当时的做法是把「卡充」当成一个通用词条 ⇒「刷**卡充**电」「读**卡充**电器」
    /// 一起中招，落成**孤儿充值**（退出月合计、又不进任何一张卡的余额）。
    /// ⇒ 现在的判据是「那张卡的名字**就在这句话里**，且它后面紧跟着『充』」——
    ///   `刷卡` / `读卡` 里的那个「卡」结构上不可能是活名单里的一张卡的**完整名字**。
    ///
    /// ⚠️ `nil` 卡名一律 false：一句读不出卡名的「充」，宁可落普通消费
    /// （档位少读一格在草稿卡与确认表单的「去向」上看得见，用户点一下就选回来），
    /// ⛔ 也不记一笔谁也找不到的充值。
    /// ⚠️ 只认**紧跟**（归一化之后卡名后面的第一个字）：「健身卡这个月充了多少」那种话
    /// 由「充了」自己命中，⛔ 别把窗口放宽 —— 放宽一格就又是「刷卡…充…」那个坑。
    /// 充值动词后 1–3 个词内的短叫法 = 活名单里那张卡（碑在 `resolve` 的调用点）。短名：去掉 ` card` / 「卡」，拉丁 ≥3 字母、中文 ≥2 字。
    static func topUpObjectAccount(_ utterance: String, accounts: [String]) -> String? {
        let spaced = spacedNormalize(utterance)
        for account in accounts.sorted(by: { $0.count > $1.count }) {
            let trimmed = account.trimmingCharacters(in: .whitespacesAndNewlines)
            var stem: String?
            if trimmed.lowercased().hasSuffix(" card") {
                let t = String(trimmed.dropLast(5)).trimmingCharacters(in: .whitespaces); if t.count >= 3 { stem = t }
            } else if trimmed.hasSuffix("卡") {
                let t = String(trimmed.dropLast()); if t.count >= 2 { stem = t }
            }
            guard let stem else { continue }
            let latin = stem.first?.isASCII == true
            if latin {
                let pattern = #"\b(?:topped up|top up|topping up|charged up|loaded)\s+(?:my|the|our|ma|me)?\s*(?:new\s+)?"#
                    + NSRegularExpression.escapedPattern(for: spacedNormalize(stem)) + #"(?![a-z0-9])"#
                if spaced.icuRange(of: pattern, options: .regularExpression) != nil { return account }
            } else {
                let text = AssistantRouterRules.normalize(utterance)
                if text.icuRange(of: #"(?:充值|充了|冲了|充|冲)"# + NSRegularExpression.escapedPattern(for: AssistantRouterRules.normalize(stem)),
                              options: .regularExpression) != nil
                    || text.icuRange(of: NSRegularExpression.escapedPattern(for: AssistantRouterRules.normalize(stem)) + #"(?:充值|充了|冲了)"#,
                                  options: .regularExpression) != nil { return account }
            }
        }
        return nil
    }

    static func cardTopUpPrior(_ utterance: String, account: String?) -> Bool {
        guard let account else { return false }
        let text = AssistantRouterRules.normalize(utterance)
        let needle = AssistantRouterRules.normalize(account)
        guard !needle.isEmpty else { return false }
        var cursor = text.startIndex
        while let found = text.range(of: needle, range: cursor..<text.endIndex) {
            // ⭐ 2026-09-07 盲写批：「地铁卡冲了200」「健身卡冲了2000」（bd-sz-08 / bd-hz-08）——「冲」是「充」的
            //   同音错字（拼音同码，输入法首选常落「冲」）。只在**卡名紧跟**的位置认：前面是活名单里一张卡的
            //   完整名字，「冲」就锁死在充值这一个义项上（冲水 / 冲澡 / 冲浪 / 「存了3000 冲💰」的加油前面都
            //   不可能是一张卡的名字）。⛔ 裸「冲了」不进 `kindMarkers`。
            if found.upperBound < text.endIndex,
               text[found.upperBound] == "充" || text[found.upperBound] == "冲" { return true }
            cursor = text.index(after: found.lowerBound)
        }
        // ⭐ 拉丁半边（2026-09-07 盲写批）：「stuck 20 on the gym card」（bd-edi-07）「put £20 on my Oyster card」
        //   「loaded £50 onto my gym card」（log-social ls-en-topup-put-on / -loaded）。形状 = **装载动词 + 金额 +
        //   on/onto/into + 活名单里那张卡（或它的短叫法，`accountStem`）**：往一张储值卡「上面放钱」只可能是充值。
        //   ⚠️ 与中文半边同一条纪律 —— 卡必须真在活名单里：「put 120 on my card for the club event」的 `card`
        //   不是一张卡的名字 ⇒ 这里恒 false（那一句是刷信用卡垫付，bd-yyz-08 期望 reimbursable）。
        //   ⛔ 动词表（`latinLoadVerbs`）不收 spent / paid：「spent 20 on the gym card」是卡内消费。
        let spaced = spacedNormalize(utterance)
        // ⛔⛔ 2026-09-08 对抗验伪：只认活名单**全名**（含 card 一词），⛔ 不认短叫法 —— 「dropped 4 in costa」
        //    「dropped 40 quid on the gym」「put £1 in the gym locker」实测都被短名 + 介词读成**充值**：花 4 镑变成
        //    给 Costa card 充 4 镑，卡余额反向加大。介词也只留 on / onto / into（in the gym / to my gym membership 都是花钱）。
        let names = [spacedNormalize(account)].filter { !$0.isEmpty }
            .map { NSRegularExpression.escapedPattern(for: $0) }
        guard !names.isEmpty else { return false }
        let pattern = #"\b(?:"# + latinLoadVerbs.joined(separator: "|") + #")\b[^,.;!?]{0,24}?"#
            + #"\b(?:on|onto|into)\s+(?:my|the|our|ma|me|his|her)?\s*(?:new\s+)?(?:"#
            + names.joined(separator: "|") + #")(?![a-z0-9])"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              regex.firstMatch(in: spaced, range: NSRange(location: 0, length: (spaced as NSString).length)) != nil
        else { return false }
        return true
    }

    // MARK: 4.5e 人名列表（AA 名单 —— ⭐ 代码侧切段，模型一个字都不碰）
    //
    // ⭐⭐ **为什么这一格也不过模型**（`notePrior` 那块碑的收窄执行，⛔ 不是翻案）：
    //  · 切段之后「模型会编造」这条理由结构上不成立 —— 名单里每一个字符都来自
    //    用户粘进来的那段文本，`fieldPlans` 仍然只有两格，模型这一跳见都见不到它；
    //  · 而这一格比 `note` 更不能交给模型：人名是「借出借入」页的**分桶键**，编错一个字
    //    就把一个真人永久劈成两行，而屏幕上那两行长得一模一样。
    // ⛔ **别把 `splitNames` 加进 `LedgerSentenceSchema.fieldPlans`。**
    //
    // ⭐⭐ **与 `AssistantThreadRules.value(for:)` 的 `.runtimeSet` 那块禁令的分界线**
    //    （那块碑逐字禁的是「别在这里写一个按顿号/and/y/e 切的切段器：它会在六语上
    //     分裂成六份判据」）——**两条理由在这里都不成立，所以这不是翻案**：
    //  ① 那条禁令的前提是窄 schema 那一跳的 anyOf 把值域钉在库里那几个分类上；
    //     人名**没有**封闭值域，anyOf 兜不住任何东西；
    //  ② 这份切段器 ⛔ **不收任何连接词**（和 / 跟 / 及 / 以及 / and / y / e / und
    //     一个都不收，只收空白与标点）⇒ 它是**一份**判据，不是六份。
    //  ⇒ ⛔ 这两条任何一条被改掉（比如有人来加一个「和」），那块碑就重新管着这里。
    //  ⭐ 2026-09-21（§7-103 ④）：「不是名单的一整句」（好的 / 稍等 / 谢谢 / 不用）那两张
    //    六语整句表住在**多轮层**（`AssistantThreadRules.splitNamesNonAnswers` /
    //    `splitNamesWaitReplies`），⛔ 不在这里 —— 分界线② 仍然逐字成立：切段器只判形状。
    //
    // ⚠️ **名单只在挂起态下读**（刚问过「这笔分给谁」那一轮）——`resolve` **永不填**它。
    //    首句里一串裸词与「一个多词店名」「一句散文」结构上无从分辨（`sanitizedMerchant`
    //    五道闸存在的全部理由）。同款裁定可引：`correctedAmountToken` 的碑
    //    「⛔ 别推广到 slot：那里没有现值可比」——判据只在**它成立的那一档**上用。
    //    ⭐ 这条选择顺手买到两样：P9 语料与 `LedgerSentenceExpectation` 一个字不用改、
    //    golden 不重录；以及「对既有句子零行为改动」是结构性的。
    //
    // ⚠️⚠️ **「我在不在这份名单里」⛔ 不由句子读出。** 口径修饰句（「我不在这份名单里」
    //    「我不算一份」）整份被下面的闸判成「不是名单」，落点是 AA 计算器上那一格
    //    三档归属选择器。⛔ 别在这里为那两句话配一张措辞表 —— 那就是上面分界线② 的反面。

    /// 名单长度上限。**49 不是 50** —— 这个数不是业务规则，是**屏幕上那排输入框的格数**：
    /// AA 计算器的人名格是一个**固定 `AASplit.maxPeople - 1` = 49 格**的数组（碑在那个
    /// `@State` 上：跟着 Stepper 现场增删会在连点时重建 TextField、丢焦点丢输入），
    /// 而行 body 里是 `$owedNames[index]` ⇒ 第 50 行当场**数组越界，真机崩**。
    ///
    /// ⭐⭐ 取 49 还让三档在**播种那一刻**结构上落在界内：
    ///   ① 名单含我：people = K ≤ 49、屏上 K 行 ≤ 49 格；
    ///   ② 不含我、我算一份：people = K + 1 ≤ **50** = Stepper 上界、屏上 K 行 ≤ 49；
    ///   ③ 不含我、我也不算一份：people = K ≤ 49、屏上 K 行 ≤ 49。
    /// ⚠️ 播种之后用户把人数 Stepper 拖到 50 那一档（屏上摆 `people` 行的几档），不越界靠的是
    ///   `AASplitPrefill.visibleRowCount` 那一夹（恒夹到槽数以内）—— ⛔ 别把那一夹当多余删掉。
    /// ⛔ 别改成 50 再给 ② 补一道「K == 50 时这一档不可选」的闸：那要多一条屏幕文案
    /// ×四语、多一个会漂移的判据，而收益只是第 50 个名字 —— `AASplit.maxPeople` 那块碑
    /// 自己写着 50 是「一桌人吃饭的物理上界」。超了**整份丢掉、⛔ 不截断**（同 `maxNoteLength`）。
    ///
    /// ⚠️⚠️ 这个文件够不着 `AASplit.maxPeople`（那边 import SwiftUI，而本文件被
    /// `scripts/ailab/run.sh` 的 PRODUCTION_SOURCES **源级直接编译**，必须零 App 依赖）
    /// ⇒ 只能自己留一份常数，漂移由 `financeTests` 里那条跨模块等式测试当红灯。
    static let maxSplitNames = 49

    /// 单个名字的长度闸（照 `counterpartyBefore` 的 1…20，⛔ 别另起一个数）。
    /// ⚠️ 它**不是**用来挡散文的（中文口径修饰句「我不算一份」只有 5 字）——
    /// 挡散文的是下面的自称词闸与句读闸。它挡的是「分隔符没收到」那一族：
    /// 一份用分号分的名单会整段变成一段长文本 ⇒ 整份回 nil ⇒ 屏幕上如实再问一次。
    static let maxSplitNameLength = 20

    /// 名单的分隔符。⚠️⚠️ **只收空白与标点，⛔ 一个连接词都不收**（理由见节头分界线②）。
    ///
    /// ⚠️ 空白**不在这张表里**，由 `Character.isWhitespace` 判 —— 本机实测（2026-09-21，
    /// Swift 6.3.3）它对 U+0020 / U+00A0(NBSP) / **U+3000(全角空格)** / U+2007 / tab / 换行
    /// 全部为真 ⇒ ⛔ 别再往表里补一个全角空格。
    /// ⚠️⚠️ 同一次实测：它对 **U+200B(零宽空格) 与 U+FEFF(BOM) 为假** —— 而这两个正是
    /// 「从网页/群通知复制」最常带出来的字符。不收作分隔符的话 `\u{FEFF}Paul` 会是一个
    /// **与 `Paul` 不同的分桶键**（`AASplitIOUBridge` 那边归一只做 trim + localizedLowercase），
    /// 在「借出借入」页上把一个人劈成两行 ⇒ 收进来。
    /// ⛔⛔ **别改成裸 `isPunctuation`**：本机实测 `·`(中间点) 与 `/` 都是 `isPunctuation == true`，
    /// 而「阿卜杜拉·穆罕默德」「Paul/Tony」在名单里是**一个名字** —— 收了就把一个人切成两半。
    /// ⛔ `;` / `；` 也不收：它们是分句记号，归 `splitNameStoppers`。
    static let splitNameSeparators: Set<Character> = ["、", "，", ",", "\u{200B}", "\u{FEFF}"]

    /// 句读 / 标签记号。整份文本里**出现任何一个 ⇒ 这不是一份名单**。
    ///
    /// ⭐ 这一条是口径修饰句那一发的正面修法：中文散文段只有 5–8 字、无 ASCII 数字，
    /// 而 `counterpartyStopwords` 全是拉丁词 —— 长度闸与停用词闸**一个都挡不住**
    /// 「我不在这份名单里」。
    /// ⚠️ `:` 在表里 ⇒ 群通知那行 `People: …` 整份被判成不是名单。**这是刻意的**：
    /// 剥一个头就要一张头词表（People / 名单 / 参加 / 四语…），正是节头分界线② 禁掉的形状；
    /// 用户少粘一个词比 App 猜一个头便宜。
    /// ⚠️ ASCII `.` 在表里 ⇒「Paul.Z」这种写法整份被拒 —— **在案的、有意的漏**。
    /// 它买到的是英文口径句（「I'm not in this list.」）被挡住：那一句里
    /// `I'm`/`not`/`in`/`this` 一个都不在停用词表里。
    static let splitNameStoppers: Set<Character> = ["。", "．", ".", "！", "!", "？", "?", "；", ";", "：", ":", "…"]

    /// 自称词（CJK 半边）。任一段**含**其中一个 ⇒ 整份回 nil。
    /// ⚠️ 判据是「含」不是「相等」：两种语序都要接住（「我不在这份名单里」「不算我一份」）。
    /// 「含」在中文里不误伤真名字 —— 我 / 俺 / 咱都不是姓氏用字。
    /// ⚠️「本人」写全两个字：裸「本」是名字用字（本田），⛔ 别收。
    /// ⚠️「自己」也收：「算上自己」这句里**没有「我」**，只靠上面三个字挡不住；
    ///   它不是姓名用字，收了不误伤真名字。
    /// ⚠️ 拉丁那一侧**复用既有的 `counterpartyStopwords`**（me / i / my / us / the …），
    /// ⛔ 别在这里再抄一张（判据只许有一份）。
    /// ⚠️ 在案误伤：`He` / `An` 是真实的汉语姓氏罗马化写法，而它们在那张表里 ⇒
    /// 名单里有这两个名字时整份被拒，落点是屏幕上再问一次 / 用户到 AA 计算器上手填。
    /// ⛔ 别为此去删那张表里的词 —— 它同时是 `counterpartyBefore` 的判据，删 `he`
    /// 会让「he owes me」重新把 `he` 当人名进借贷桶。
    /// ⚠️ 在案盲区：缩写式 `I'm` 不在那张表里，靠上面那颗 ASCII `.` 兜；
    /// 一句不带句点的英文口径句会被切成几个**可见**的假名字。⛔ 不要为此补一张英文散文
    /// 词表（那就是六语分裂）。真正的落点是 AA 计算器上那一格三档归属选择器。
    static let splitNameSelfWordsCJK: [String] = ["我", "俺", "咱", "本人", "自己"]

    /// 接龙序号（2026-09-21 审查修复）：`1.` `1、` `1)` `1）` `(1)` `（1）` —— 当**分隔符**看待，不是名字的一部分。
    ///
    /// ⭐ 为什么非收不可：群里报名最常见的就是接龙（`1. 小王 2. 小李 …`）。不收的话，序号里的
    ///   ASCII 数字让整份被判成「不是名单」、挂起那一支的数字逃生口再把整句交给路由 —— 挂起丢了，
    ///   删掉序号重贴也救不回来。
    /// ⚠️ 形状收得很窄（⛔ 别放宽成「任何一个数字」）：
    ///   · 数字**后面必须跟着** `.` `、` `)` `）` 之一（或整个被括号括住）—— 裸数字（`星巴克 32`
    ///     的 32、`110镑` 的 110）⛔ 不是序号，照旧撞数字闸；
    ///   · 标记符后面**不接数字**（`3.5` `12.40` 是金额 / 小数，⛔ 不是「3.」）；
    ///   · 前面**不贴着字母或数字**（`Paul2.` 里的 `2.` ⛔ 不是序号）。
    /// ⭐⭐ **括号那一形不看前面贴着什么**（2026-10-01，PROJECT.md §7-114）：两侧括号自己就是边界。
    ///   改前括号那一支也挂着「前面不贴字母」那道后视 ⇒ 紧贴着写的接龙 `(1)小王(2)小李(3)小张` 里，
    ///   「(2)」被「王」挡掉，第二支再在「2)」处命中（它的后视看到的是「(」）、只剥掉「2)」——
    ///   「(」留在前一个名字的尾巴上：探针实读 `["小王(", "小李(", "小张"]`、`(1)Tom(2)Ann` = `["Tom(", "Ann"]`，
    ///   一路写进欠账行的商户名。⇒ 括号那一形先整个吃掉；第二支的后视也排除 `(` `（`
    ///   （没配对的半个括号 + 数字 + 标记符 ⇒ 不剥，数字留着去撞数字闸、整份不认）。
    ///   全角括号 `（1）` 同批收进来：中文输入法打出来的就是它，改前它整份不认（拆出来的「（」一段没有字）。
    /// ⚠️ 在案的形状边界（产品口径，⛔ 本条没动）：圈号 `①小王 ②小李` **不是**序号 —— 整段原样当名字，
    ///   而 `TransactionManager.normalizeMerchant` 保留「①」⇒ 借出借入页上「①小王」与「小王」分成两个人。
    ///   要不要收它是一次产品裁定（收了，名字里真带圈号的人就被改名了）。
    /// ⚠️ 只做「把序号换成一个空格」，⛔ 不改任何名字 —— 零规范化那条照旧成立（序号从来不是名字）。
    static let splitNameListMarker = try! NSRegularExpression(
        pattern: #"(?:[(（][0-9]{1,3}[)）]|(?<![\p{L}\p{N}(（])[0-9]{1,3}[.、)）])(?![0-9])"#)

    /// 一段粘进来的文本 → K 个人名。**nil = 这段文本不是一份名单。**
    ///
    /// ⚠️⚠️ **nil 不是空数组**：空数组在调用点会被读成「一份零人的名单」，
    /// `people = 0` 一路滑进 `AASplit.share` 的 `n < 1` 兜底，而屏幕上什么都不说。
    ///
    /// ⭐⭐ **任何一段不过闸 ⇒ 整份回 nil，⛔ 绝不丢单段。** 三条理由：
    ///  ① 丢一段 = **静默改掉 K**，而 K 逐字就是 `people` ⇒ 每份金额跟着变，
    ///     用户在屏幕上**看不见**这一次改动（24 变 25：每份从基数掉一档，
    ///     账本里还多一行商户名是半句话的欠账）；
    ///  ② 带 ASCII 数字的那一句一定不是名单（整份 nil）⇒ 挂起那一支的逃生口把它交给路由
    ///     —— 用户多半在说一笔新账；丢单段会把带数字那半句默默扔掉、把剩下的当名单落下去。
    ///     （改金额那一句「改成 120」在挂起那一支里比名单**先**被草稿补丁接住，轮不到这里。）
    ///  ③ 失败方向便宜：整份 nil 的落点是「挂起留着、屏幕上如实再问一次」。
    ///
    /// ⛔ **零规范化**（`notePrior` 那块碑的收窄执行条件逐条成立）：⛔ 不改大小写、
    /// ⛔ 不补全、⛔ 不纠错、⛔ **不去重** —— 只 trim 两端空白。
    /// 去重放在这里会让 K 变小 ⇒ `people` 变小 ⇒ 每份金额跟着变（**看不见**）；
    /// 留在 `AASplitIOUBridge.shares` 那边，重名的后果是屏上多一行「其他人」（**看得见**）。
    ///
    /// ⚠️ **下限是 1 个名字，⛔ 不是 2**：「这笔分给谁」答一个名字（我 + 他两个人的 AA）
    /// 是合法答案 —— 走「我不在名单里但算我一份」那一档就是 people = 2、落 1 行。
    /// 判成「不是名单」会让用户在一句合法答话上进死循环。K = 1 在另外两档上：
    /// 「名单含我」⇒ 一行欠账都不落、我的那份就是总额（等于没分，与老路人数拨成 1 同一个结果）；
    /// 「我只垫钱」⇒ 那一个人欠全额（一行欠账）。
    /// ⚠️ 代价：一句「稍等」「好的」也是合法的一段，会被读成一人名单 —— 草稿卡上那一行
    ///   印出那个名字本身、挂起仍在等名单那一档，用户再贴一份就覆盖（`SmartSettingsView.pending(for:)`）。
    ///   ⚠️⚠️ **这条碑 2026-09-21 收窄，⛔ 不是翻案**（原文是「⛔ 别为此补一张『好的 / ok / 稍等』
    ///   词表：那就是节头分界线② 禁掉的六语措辞表」）：常见的那一批应答已经在**多轮层**按整句
    ///   截下（`AssistantThreadRules.splitNamesNonAnswers` / `splitNamesWaitReplies`，先例是同一个
    ///   函数里排在名单前面的 `dismissPhrases`）。
    ///   · **这个函数里⛔ 别补、也⛔ 别把那两张表挪进来逐段判** —— 「任一段不过闸整份 nil」
    ///     会让一个叫 Vale 的队友把整份名单拖成「不是名单」；
    ///   · 表外漏网的那一句照旧读成一人名单：卡上印出那个词本身、再贴一份就覆盖，
    ///     而卡上已有三人以上的名单时一段**覆盖不了**（结构夹在 `follow` 的 `roster`）。
    ///
    /// ⚠️ 中英混排天然就对：闸门只判每一段的**形状**，⛔ 一个字都不判它属于哪种文字
    /// ⇒ 中 / 英 / 繁 / 昵称 / 全大写一视同仁。这正是「不收连接词」买到的东西。
    /// ⚠️ 在案形状边界：带空格的复名（`Mary Jane`）会被切成两段 ⇒ K 多 1。它是**可见**的
    /// （屏上摆 K 行、人数也印着，用户当场改得掉），与「丢单段」那种看不见的改 K 不同族。
    static func splitNames(_ text: String) -> [String]? {
        // ⓪ 接龙序号先换成空格（`splitNameListMarker`）—— 它们是分隔符，而序号里的 `.`
        //    不该触发下面的句读闸。
        let unmarked = splitNameListMarker.stringByReplacingMatches(
            in: text, range: NSRange(location: 0, length: (text as NSString).length), withTemplate: " ")
        // ① 句读闸：**整份**先看一眼（⛔ 不是逐段 —— 「这段文本里有句号」说的是
        //    整段的性质，而分隔符会把句号留在某一段的尾巴上）。
        guard !unmarked.contains(where: { splitNameStoppers.contains($0) }) else { return nil }
        let parts = unmarked
            .split(whereSeparator: { $0.isWhitespace || splitNameSeparators.contains($0) })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        // ⚠️ 空段在这里被丢掉**不算「丢单段」**：连打两个空格从来就不是一个人。
        guard !parts.isEmpty, parts.count <= maxSplitNames else { return nil }
        for name in parts {
            guard name.count <= maxSplitNameLength else { return nil }
            // ② ASCII 数字闸。⚠️ 必须写 `isNumber && isASCII`：本机实测 `三`.isNumber == true
            //    （碑在 `loanCounterparty`：裸 isNumber 会把「张三」切坏）。
            //    带数字的一段是金额或人数，不是名字 ⇒ 整份退回去让 `draftPatch` 试。
            guard !name.contains(where: { $0.isNumber && $0.isASCII }) else { return nil }
            // ③ 一个名字总得有字（本机实测 `🏸`.isLetter == false）。
            guard name.contains(where: { $0.isLetter }) else { return nil }
            // ④ 自称词闸：口径修饰句⛔ 不许变成第 K+1 个人。
            // ⭐ 例外（2026-09-21 审查修复）：一段**恰好就是**自称（「我」「本人」「自己」「me」）时收成
            //   一行名字 —— 用户把自己也列进名单（`我 小王 小李`）是常见写法，那一行在 AA 计算器上
            //   点「这是我」就对了。⛔ 第一版整份拒掉、再问句又不说原因，照原样重贴永远是同一句。
            //   **更长的一段里含着**自称词（「我不在这份名单里」「不算我一份」）仍整份拒 —— 那是口径句。
            //   ⚠️ 这不是「从句子里读出我在不在名单里」：它只是一行名字，归属照旧由用户在 sheet 上点。
            let lowered = name.lowercased()
            let isBareSelf = splitNameSelfWordsCJK.contains(name) || lowered == "me"
            if !isBareSelf {
                guard !splitNameSelfWordsCJK.contains(where: { name.contains($0) }) else { return nil }
                guard !counterpartyStopwords.contains(lowered) else { return nil }
            }
        }
        return parts
    }

    // MARK: 4.6 币种（⭐ 也全部代码侧）

    /// 代码能认出来的币种全集 = **运行时词表 ∪ `currencyMentions` 里那 33 支**。
    ///
    /// ⚠️ 为什么要并上后者：`recentCurrencies` 只有账本里真出现过的币种，而一个刚装
    /// App 的英国用户打「Starbucks £4.50」时账本是空的 —— 认不出 `£` 就把这笔记成
    /// 一个他没说过的币种。`LedgerQueryRules.currencyMentions` 里全是 ISO 码，
    /// 并进来零风险。
    ///
    /// ⭐⭐ **2026-09-02 波 3 · B3-07：这一并从 6 支扩到 33 支。**
    /// 补之前这条链路结构上说不出**第七支**币种 —— 「在曼谷刷了 1200 泰铢」静默落回
    /// 主币种，而那是**记错一笔钱**（列表里长得完全正常）。值域的收词标准与三条
    /// 消歧策略（共用符号不收别名 / 与普通词同形的码只认全大写 / 四语名不收）
    /// 逐条写在 `LedgerQueryRules.extraCurrencyMentions` 上，⛔ 这里不复制第二份。
    ///
    /// ⚠️ **运行时词表仍然排在前面**（这一行的顺序就是判据）：账本里真有的币种
    /// 优先于这张通用表 —— 用户自己记过的那支拼写说了算。
    static func detectableCurrencies(_ runtime: [String]) -> [String] {
        var out = runtime.map { $0.uppercased() }
        for code in LedgerQueryRules.currencyMentions.keys.sorted() where !out.contains(code) {
            out.append(code)
        }
        return out
    }

    /// 出现复合记号时，另一个明确记号必须一起消歧，不能按候选顺序挑一支。
    static func compositeCurrencyNeedsClarification(_ utterance: String) -> Bool {
        let text = utterance.uppercased()
        let composite = CurrencyMarks.scan(text, table: CurrencyMarks.unambiguous.filter { $0.mark.count > 1 })
        guard !composite.isEmpty else { return false }
        var explicit = Set(CurrencyMarks.scan(text, table: CurrencyMarks.unambiguous))
        // 只合并既有目录的 ISO 码证据；泛称 dollar 等别名不能反过来否定明确复合记号。
        for code in LedgerQueryRules.currencyMentions.keys {
            let named = LedgerQueryRules.ambiguousCurrencyCodes.contains(code)
                ? LedgerQueryRules.utteranceHasUppercaseCode(code, in: utterance)
                : LedgerQueryRules.currencyWordOccurs(code, in: utterance)
            if named { explicit.insert(code) }
        }
        return explicit.count > 1
    }

    /// 复合记号走共享符号表，其余说法沿用查询币种词表；裸 ¥/￥ 仍不猜归属。
    /// 冲突时返回 nil，金额守卫另行阻止用主币种确认。
    static func currencyPrior(_ utterance: String, from candidates: [String]) -> String? {
        // 复合记号先取整串，不让 US$/AU$ 等被词边界挡掉或被裸 dollar 词抢走。
        let marked = CurrencyMarks.scan(utterance.uppercased(), table: CurrencyMarks.unambiguous.filter { $0.mark.count > 1 })
        if !marked.isEmpty {
            guard !compositeCurrencyNeedsClarification(utterance) else { return nil }
            return marked.first
        }
        // ⭐ v28.1（B2，币种陷阱）：主币种 CNY 时「在欧尚花了 200」「在欧舒丹买了护手霜 98」被记成 **EUR**，连「在欧尚花了 200 块」也是 EUR ——
        //   EUR 那一行收着裸「欧」、中日韩说法按子串认，店名里的「欧」就成了币种（v24 起就在，v28 之前被付款人那一问挡着看不见）。两条：
        //   ① 店名 / 人名里的「欧」（前面没贴着数、后面又接着一个不是 元 / 洲 / 盟 / 区 的汉字）⛔ 不是欧元（`brandEuroMasked`）；
        //   ② 金额自己贴着「块 / 块钱 / 元 / 元钱」⇒ 那就是主币种的说法，句里别处不贴数的币种字眼⛔ 不再改它；只有同样贴着数的币种记号
        //      （「20 欧」「4 镑」「$5」）才算数（`homeUnitBindsAnAmount` / `currencyMentionBindsAnAmount`）。
        let view = brandEuroMasked(utterance)
        if homeUnitBindsAnAmount(view) {
            for code in candidates where currencyMentionBindsAnAmount(code, in: view) { return code }
            return nil
        }
        // ⭐ v31（币种陷阱 · 拉丁字母店名）：「Golden Yen takeaway 18」「Euro Garages fuel, 45」「Dollar Shave Club 9」「Franken-Grill, 12」
        //   「在 Golden Yen 吃了 88」修前是一张 JPY / EUR / USD / CHF 的可确认草稿 —— 查询那张表（`LedgerQueryRules.mentionsCurrency`）只管「说没说过
        //   这支币种」，店名里的整词 Yen / Euro / Dollar 也算说了（R-V 当年刻意留下的「整词相同」那一档）。记账这一格换成「这一笔的数是不是用它说的」：
        //   拉丁字母的码与词要**贴着数**或在「in / en / em + 币种」里才算（`latinCurrencyMentionIsBound`）；符号与汉字说法照旧出现即算。
        //   ⚠️ 只改记账链路：查询那条（「这个月 EUR 花了多少」）一个字没动。
        // ⭐ AW2.1（最长的说法赢）：候选顺序（账本用过的在前）只在同样具体的说法之间断胜负 ——
        //   落在别的币种长名里的那一段在下面两道判据里都先被遮掉（「australian dollars」⛔ 再让 USD 先到），
        //   碑在 `LedgerQueryRules.currencyShadowingSayings`。
        for code in candidates where currencyIsSaidAsMoney(code, in: view) {
            return code
        }
        return nil
    }

    /// ⭐ v31：这支币种在这句里是不是**作为这一笔钱**说出来的（碑在 `currencyPrior` 末段）。
    /// 先过查询那张表的同一道闸（词边界、四个与普通词同形的码只认全大写），再分两档：
    ///  · 非拉丁说法（`£ € $ ₩`、人民币 / 日元 / 港币 …）出现即算 —— 它们不会长在拉丁店名里（店名里的「欧」由 `brandEuroMasked` 另管）；
    ///    贴着数才算的口语字（「刀」）照旧走 `numberBoundCurrencyOccurs`；
    ///  · 拉丁说法（码与词：EUR / euro / yen / dollars / franken / quid …）要贴着数或在介词框架里（`latinCurrencyMentionIsBound`）。
    static func currencyIsSaidAsMoney(_ code: String, in text: String) -> Bool {
        // ⭐ AW2.1：「说了没有」与「贴没贴着数」读**同一份**遮过长名的句子（碑在 `LedgerQueryRules.currencyShadowingSayings`）——
        //   ⛔ 别只遮前一道：「20 australian dollars at the Dollar Shop」里店名让美元「说了」，后一道再从长名里认出贴着数的 dollars，就又是 USD。
        let text = LedgerQueryRules.maskingShadowedSayings(of: code, in: text)
        guard LedgerQueryRules.mentionsCurrency(code, in: text) else { return false }
        let upper = code.uppercased()
        let words = ([upper] + (LedgerQueryRules.currencyMentions[upper] ?? [])).filter { !$0.isEmpty }
        for word in words where !word.contains(where: { $0.isASCII && $0.isLetter }) {
            if LedgerQueryRules.currencyWordOccurs(word, in: text) { return true }
        }
        if LedgerQueryRules.numberBoundCurrencyOccurs(for: upper, in: text) { return true }
        for word in words where word.contains(where: { $0.isASCII && $0.isLetter }) {
            if word == upper, LedgerQueryRules.ambiguousCurrencyCodes.contains(upper),
               !LedgerQueryRules.utteranceHasUppercaseCode(upper, in: text) { continue }
            if latinCurrencyMentionIsBound(word, in: text) { return true }
        }
        return false
    }

    /// 拉丁币种说法前面能当「这一笔的数」的东西：阿拉伯数码、英文数词（「twenty quid」）、冠词只配 quid / buck / dollar / euro（「a quid」，
    /// 同 `articleOneCurrencyWords`；⛔ 「a pound of apples」是重量）。
    static let currencyNumberLeadPattern = #"(?:\d|(?<![\p{L}])(?:one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen|twenty|thirty|forty|fifty|sixty|seventy|eighty|ninety|hundred|thousand|grand|k)(?![\p{L}]))"#
    /// 数与币种词之间允许夹一个国名形容词（「50 Swiss francs」「20 US dollars」「3000 Japanese yen」）—— 闭集，⛔ 不收任意词：
    /// 「25 at Yen Sushi」的 at 不许把 25 接到 Yen 上。
    static let currencyNationalityPattern = #"(?:us|u\.s\.|american|canadian|australian|aussie|new\s+zealand|hong\s+kong|hk|singapore|swiss|japanese|chinese|taiwan(?:ese)?|korean|swedish|norwegian|danish|brazilian|mexican|south\s+african|indian|turkish|thai|schweizer|suisses?|japonais|chinois|am[ée]ricains?|kanadische[nr]?|australische[nr]?|japanische[nr]?|chinesische[nr]?|amerikanische[nr]?|suizos?|japoneses?|chinos?|americanos?|canadienses?|su[íi][çc]os?|chineses?)"#

    /// ⭐ v31：拉丁字母的币种说法（码或词）在这句里贴着这一笔的数吗（碑在 `currencyPrior` 末段）。三种形状算：
    ///  ① 数在前（可夹一个国名形容词）：「20 euros」「12.40GBP」「50 Swiss francs」「twenty quid」「a dollar」；
    ///  ② 介词框架：「paid in euros」「en dólares」「em euros」「in Euro」「paid with dollars」—— 说的是用哪支币种付的；
    ///  ③ 码 / 词在前、数紧跟：「EUR 12」「euro 30」—— ⛔ 词首大写的专名写法（「Bar Euro 14」「Café Yen 6」）不算，全大写的码照旧算。
    /// 失败方向：判漏 = 一笔外币按主币种记（确认卡上看得见币种那一格）；判多 = 修前的落点（店名换成别的币种）。
    static func latinCurrencyMentionIsBound(_ word: String, in text: String) -> Bool {
        if coinNounIsTheAmount(word, in: text) { return true }
        let w = NSRegularExpression.escapedPattern(for: word.lowercased())
        let articleLead = articleOneCurrencyWords.contains(word.lowercased()) ? #"|(?<![\p{L}])(?:a|an)\s+"# : ""
        // ⚠️ AW2-F10 扫表补的一处：数与币种词之间可以夹一个连字符（「a ten-pound bunch of flowers」「a 5-dollar coffee」）——
        //   金额读者本来就认这个连字符（`amountTokens` 里英文数词那一半的 `adjacent`：空白或连字符），而这一格只认空白 ⇒
        //   主币种 EUR 时「ten-pound」读成 10 欧（v31 之前按词边界认 pound 是 GBP）。⛔ 别放宽到别的标点。
        if AssistantRouterRules.icuHit(#"(?:"# + currencyNumberLeadPattern + #"[\s-]*(?:"# + currencyNationalityPattern + #"\s+)?"# + articleLead + #")"# + w + #"(?![\p{L}])"#, text) {
            return true
        }
        if AssistantRouterRules.icuHit(#"(?<![\p{L}])(?:in|en|em|auf|dans|na|no|with|con|com|mit|avec)\s+(?:(?:the|los|las|les|des|der|die|den|el|la|le|os|as)\s+)?(?:"# + currencyNationalityPattern + #"\s+)?"# + w + #"(?![\p{L}])"#, text) {
            return true
        }
        guard let regex = try? NSRegularExpression(pattern: #"(?<![\p{L}])("# + w + #")\s*\d"#, options: [.caseInsensitive]) else { return false }
        let ns = text as NSString
        for hit in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let said = ns.substring(with: hit.range(at: 1))
            // ⭐ AW3 ⑫（2026-10-31，AW2.2 交出来的第 7 条）：「词首大写 = 店名」只管**单个词**（Bar Euro 14 / Café Yen 6 / Dollar Shave Club 9）。
            //   **多个词**的币种名不是店名，照旧算这一笔的币种 —— 表里的多词拉丁说法（150 条）全都带国名 / 国名缩写 / 国名昵称：
            //   全大写缩写打头（HK dollars / NZ dollars / H.K. dollars）与国名打头（Hong Kong dollars / Australian dollars / New Zealand dollars）。
            //   病例「paid HK dollars 20 for dim sum」「paid Hong Kong dollars 20」「paid Australian dollars 20」修前落主币种。
            //   ⚠️ 单个词照旧：整词大写的码（EUR 12 / HKD 20）本来就不算「词首大写」，词首大写的单词（Euro / Yen / Dollar）照旧当店名。
            let isSingleWord = !said.contains(where: \.isWhitespace)
            let titleCase = isSingleWord
                && said.count > 1 && said.first?.isUppercase == true && said.dropFirst().contains { $0.isLowercase }
            if !titleCase { return true }
        }
        return false
    }

    /// ⭐⭐ AW2-F10（2026-10-31，v31 回归）：**自带面值的硬币名本身就是这一笔的数**（toonie = 2 / loonie = 1 加元，`latinMoneyNouns`）。
    ///
    /// 病例：「spent a toonie at timmies」「a loonie for the shopping cart」「toonie for parking」—— 金额那一半由 `latinMoneyNouns`
    /// 读成 2 / 1（冠词 = 一枚、裸单数 = 一枚），币种这一半在 v31 之后却要「贴着数」或在介词框架里才算（`latinCurrencyMentionIsBound`），
    /// 而冠词只给 quid / buck / dollar / euro 开了门（`articleOneCurrencyWords`）⇒ 一枚加元硬币按主币种记（v31 之前是 CAD）。
    /// 判据与金额读者**同一组形状**：单数硬币名作为一个词出现（前面是冠词、数或什么都没有）就算；复数要件数（那一档本来就由
    /// 「数在前」那一条接住，裸复数金额读者也不读）。⛔ 店名不算：词首大写、后面紧跟另一个词首大写的词（「Loonie Bin」「Toonie Tavern」）。
    static func coinNounIsTheAmount(_ word: String, in text: String) -> Bool {
        let lowered = word.lowercased()
        guard latinMoneyNouns.contains(where: { $0.word == lowered && !$0.needsCount }) else { return false }
        let pattern = #"(?<![\p{L}])("# + NSRegularExpression.escapedPattern(for: lowered) + #")(?![\p{L}])(\s+\p{Lu}\p{Ll})?"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return false }
        let ns = text as NSString
        for hit in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let said = ns.substring(with: hit.range(at: 1))
            let titleCase = said.first?.isUppercase == true && said.dropFirst().contains { $0.isLowercase }
            // ⚠️ caseInsensitive 下第二组的 \p{Lu} 也会配上小写 —— 「店名后面紧跟大写词」这一半要在原文上逐字再判。
            let nextIsTitle: Bool = {
                guard hit.range(at: 2).location != NSNotFound else { return false }
                let next = ns.substring(with: hit.range(at: 2)).trimmingCharacters(in: .whitespaces)
                return next.first?.isUppercase == true && next.dropFirst().first?.isLowercase == true
            }()
            if titleCase && nextIsTitle { continue }
            return true
        }
        return false
    }

    /// ⭐ v31（主会话决定 D-12，2026-10-31）：裸 ¥ / ￥（CNY 与 JPY 共用，⛔ 不在 `CurrencyMarks.unambiguous` 里）贴着这一笔的数时怎么读。
    /// 修前「¥1500 für Ramen in Osaka」（主币种 EUR）落成 **EUR 1500** 的可确认草稿 —— `currencyPrior` 对裸 ¥ 不猜归属（对），
    /// 而 `resolve` 随后拿主币种兜底（错：主币种恰恰是这句里唯一⛔ 可能的那一支）。
    ///  · 主币种是 CNY / JPY ⇒ 返回 nil（照旧按主币种记 —— 中文用户的「星巴克 ¥32」是人民币，日元用户同理）；
    ///  · 句里有日本的地名 / 国名、没有中国的 ⇒ JPY；反过来 ⇒ CNY（「¥1500 für Ramen in Osaka」「¥88 dumplings in Shanghai」）；
    ///  · 都没有或都有 ⇒ `ambiguous`，金额两格落空（问一句），⛔ 不拿主币种记一笔。
    /// `JP¥` / `CN¥` 两个复合记号早在 `currencyPrior` 里认走了，到不了这里。
    static func bareYenReading(_ text: String, home: String) -> (code: String?, ambiguous: Bool)? {
        guard AssistantRouterRules.icuHit(#"(?<![A-Za-z])[¥￥]\s*\d|\d\s*[¥￥]"#, text) else { return nil }
        if home == "CNY" || home == "JPY" { return nil }
        let japan = AssistantRouterRules.icuHit(japanPlaceCuePattern, text)
        let china = AssistantRouterRules.icuHit(chinaPlaceCuePattern, text)
        if japan != china { return (japan ? "JPY" : "CNY", false) }
        return (nil, true)
    }
    /// 日本 / 中国的地名与国名（主会话 D-12：**封闭表**、六语明写的城市 / 国家词、整词匹配、⛔ 模糊匹配）。
    /// ⛔ 币种词（yen / yuan / rmb / 日元 / 人民币）不进这两张表：贴着数时 `currencyPrior` 早就认了，不贴数的是店名（「Yen Sushi」）——
    ///   店名⛔ 定币种（同币种陷阱那一族）。
    static let japanPlaceCuePattern = #"(?<![\p{L}])(?:japan|japanese|japon|japonais|japonaise|jap[ãa]o|japon[êe]s|japonesa|japon[ée]s|japonesas?|japoneses|japanisch|japanische|japanischen|japanischer|japanisches|tokyo|tokio|t[óo]quio|osaka|kyoto|quioto|hokkaido|sapporo|okinawa|nagoya|fukuoka|hiroshima|yokohama|kobe|narita|haneda|shinjuku|shibuya|ginza|akihabara)(?![\p{L}])|日本|东京|東京|大阪|京都|北海道|札幌|冲绳|沖縄|名古屋|福冈|福岡|横滨|横浜|神户|神戸|成田|羽田|新宿|涩谷|渋谷|银座|銀座|秋叶原|秋葉原"#
    static let chinaPlaceCuePattern = #"(?<![\p{L}])(?:china|chinese|chine|chinois|chinoise|chinoises|chinesisch|chinesische|chinesischen|chinesischer|chinesisches|chino|chinos|china|chinas|chinesa|chinesas|chin[êe]s|chineses|beijing|peking|p[ée]kin|pek[íi]n|pequim|shanghai|xangai|shenzhen|guangzhou|chengdu|hangzhou|wuhan|nanjing|suzhou|chongqing|tianjin)(?![\p{L}])|中国|北京|上海|深圳|广州|成都|杭州|西安|武汉|南京|苏州|重庆|天津"#

    /// 店名 / 人名里的「欧」遮掉（欧尚 / 欧舒丹 / 欧莱雅 / 欧派 / 欧阳 …）：前面没贴着数、后面接一个不是 元 / 洲 / 盟 / 区 的汉字。
    /// 「20 欧的东西」「欧元」「欧洲」照旧。
    static func brandEuroMasked(_ text: String) -> String {
        text.icuReplacingOccurrences(of: #"(?<![0-9０-９一二两三四五六七八九十百千万]\s?)欧(?=\p{Han})(?![元洲盟区])"#, with: "·", options: [.regularExpression])
    }

    /// 金额贴着「块 / 块钱 / 元 / 元钱」（后面没再跟一个币种名：「200 元港币」不算）。
    static func homeUnitBindsAnAmount(_ text: String) -> Bool {
        let aliases = LedgerQueryRules.cjkCurrencyAliases.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")
        return AssistantRouterRules.icuHit(#"(?:\d|[一二两三四五六七八九十百千万])\s*(?:块钱|块|元钱|元)(?!\s*(?:"# + aliases + #"))"#, text)
    }

    /// 这支币种的某个说法（码 / 词 / 符号）贴着一个数出现（「20 欧」「4 镑」「£4」「$5」「EUR 12」）。
    static func currencyMentionBindsAnAmount(_ code: String, in text: String) -> Bool {
        let upper = code.uppercased()
        // ⭐ AW2.1：落在别的币种长名里的那一段不算这支（碑在 `LedgerQueryRules.currencyShadowingSayings`）。
        let text = LedgerQueryRules.maskingShadowedSayings(of: upper, in: text)
        let words = ([upper] + (LedgerQueryRules.currencyMentions[upper] ?? []) + (LedgerQueryRules.numberBoundCurrencyMentions[upper] ?? []))
            .filter { !$0.isEmpty }
        for word in words {
            let w = NSRegularExpression.escapedPattern(for: word)
            let latin = word.contains { $0.isASCII && $0.isLetter }
            let after = latin ? #"(?![\p{L}])"# : ""
            let before = latin ? #"(?<![\p{L}])"# : ""
            if AssistantRouterRules.icuHit(#"(?:\d|[一二两三四五六七八九十百千万])\s*"# + w + after, text)
                || AssistantRouterRules.icuHit(before + w + #"\s*\d"#, text) { return true }
        }
        return false
    }

    // MARK: 4.7 合成（⭐ 全 App 唯一一处「一句话 → 一份记账草稿」的裁定）

    /// 判定顺序（⛔ 别在调用点重排）：
    ///   0. **备注先剪掉**（波 3 · B3-01：它是用户引用的一段话，里面的数字/日期词/
    ///      档位词/卡名一个都不是这一笔的事实）；
    ///   1. **日期再剪掉**（它带着一个数字，见 `dayPrior`）；
    ///   2. 在剩下的句子里扫金额**与次数**（两者共用同一份剪过的句子，W1）；
    ///   3. 币种 / 档位 / 卡名 / 共享标 / 税务标走代码侧词表与活名单；
    ///   4. 商户 / 分类才看模型那两格，且商户要过五道闸。
    ///   5. ⛔ **名单（`splitNames`）不在这份顺序里** —— 它只在挂起态下读
    ///      （刚问过「这笔分给谁」那一轮），`resolve` **永不填**它。首句里一串裸词
    ///      与「一个多词店名」「一句散文」结构上无从分辨（`sanitizedMerchant` 五道闸
    ///      存在的全部理由）。⇒ P9 语料与 `LedgerSentenceExpectation` 一个字不用改。
    ///
    /// - Parameters:
    ///   - raw: 模型给的原样串（`LedgerSentenceSchema.decode` 的产物）。拿不到就传 `[:]`。
    ///   - homeCurrency: 主币种（**必传** —— ⛔ 这个文件里一个 ISO 码字面量都不许有，
    ///     同 `LogWalletTransactionIntent.makeDraft` 那条「不许写死币种兜底」的碑）。
    static func resolve(utterance: String,
                        raw: [String: String],
                        categories: [String] = [],
                        currencies: [String] = [],
                        /// 库里真实存在的储值账户名（`LedgerKindFootprint.accountNames`）。
                        /// 空 = 这个账本一张卡都没有 ⇒ `accountName` 那一格恒 nil（波 3 · B3-04）。
                        accounts: [String] = [],
                        homeCurrency: String) -> LedgerSentenceDraft {
        // ⭐⭐ **备注先剪掉**（波 3 · B3-01）—— 它排在日期之前，理由与日期排在金额之前
        //   逐字同族：备注是**用户引用的一段话**，里面的数字、日期词、档位词、卡名
        //   一个都不是这一笔账的事实。
        //   ·「星巴克 32，备注：上周说好的」—— 不剪，「上周」会把日期读成上周；
        //   ·「买菜 30 备注：他先垫了 200」—— 不剪，那个 200 会让整句落 `.multipleAmounts` 被误拒。
        //   ⚠️ 没有备注标记时 `body` 与 `utterance` **逐字节相同** ⇒ 对既有句子零行为改动
        //   是结构性的（碑在 `notePrior`）。
        let (note, originalBody) = notePrior(utterance)
        let body = originalBody
        let (day, daySaid, remainder) = dayPrior(body)
        // ⭐ 2026-09-06：读数走 `amountCandidates`（千分位 / k / 万 / 块5 / 便士 / 中文数词都在那儿），
        //   ⛔ 别改回 `AmountFieldText.parse(token)`——「1,200」会重新变回 1.2（碑在 `amountValue`）。
        let candidates = amountCandidates(in: remainder)
        // ⭐ v29（2026-10-31）：绝对日期里的数照旧⛔ 当金额读（fce2311c，`amountCandidateSpans` 跳过它们）。唯一例外是**收入小句里的日号**
        //    （碑在 `incomeClauseDateCount`）：「Me pagaron el día 25 y pagué la factura de la luz, 60 €」那个 25 在候选数里算一个 ⇒ 两个候选、问一句
        //    （B097 r7 永久读者 `round7CardAmountIsTheSaidExpense`，与 fce2311c 之前同一个落点）。只算个数：`amountTokens` 照旧只回金额（日期测试钉着）。
        //    这几句在生产里先被 `refusal(for:)` 拒成 unsupportedDate，改的只是草稿层。
        let datedNumbers = incomeClauseDateCount(in: remainder)
        let tokens = candidates.map(\.token)
        // ⭐ B097 ⑦（N-A10，2026-10-19）：一个数被说成「每 X 多少」⇒ ⛔ 不把任何一个数当这一笔的总价（判据与病例在 `quotesUnitPrice`）。
        //   金额两格落空、`quotesUnitPrice` 那一格为真 ⇒ `unsupported` 落 `.multipleAmounts`（问一句）。
        let unitPriceQuoted = quotesUnitPrice(remainder)
        // ⭐ v29：付款主体两道闸（第三方付款 / 收款标签）各看一遍原句、一遍剪掉「paid … a visit / compliments（by X）」惯用语的视图，
        //    **两遍都要问才问**（碑在 `paidIdiomBlanked`）—— 剪惯用语只会撤掉一个问句，⛔ 不会新添一个。
        //    合并 v28 时（2026-10-31）：两个函数用 v28 的新内核（U-1 · P-b：封闭的本人话题，第三方付款那道带 categories / accounts），
        //    调用形状照 v29 保留 —— 每个视图都传同一份 categories / accounts。
        let idiomFree = paidIdiomBlanked(body)
        // ⭐ NF-v29-1（v30 合并后收口）：第三个视图剪掉句首自己说完的进账事实（碑在 `leadingIncomeFactClauseStripped`）——
        //   没有那一小句时它与 `body` 逐字节相同 ⇒ 对其余句子零行为改动是结构性的。
        let ownClause = leadingIncomeFactClauseStripped(body)
        // ⭐ v31：裸 ¥ / ￥ 贴着这一笔的数、主币种又不是 CNY / JPY ⇒ 按句里的地名读成 JPY / CNY，读不出就问一句（碑在 `bareYenReading`）。
        let saidCurrency = currencyPrior(body, from: detectableCurrencies(currencies))
        let yen = saidCurrency == nil ? bareYenReading(body, home: homeCurrency.uppercased()) : nil
        let amountConfirmed = !unitPriceQuoted && !amountNeedsClarification(body) && !logRequestIsWithdrawn(body)
            && !(yen?.ambiguous ?? false)
            && !incomeDirectionNeedsClarification(body)
            && !(thirdPartyPaymentNeedsClarification(body, categories: categories, accounts: accounts)
                 && thirdPartyPaymentNeedsClarification(idiomFree, categories: categories, accounts: accounts)
                 && thirdPartyPaymentNeedsClarification(ownClause, categories: categories, accounts: accounts))
            && !(moneyAgencyNeedsClarification(body) && moneyAgencyNeedsClarification(idiomFree)
                 && moneyAgencyNeedsClarification(ownClause))
            && !nonTransactionAmountNeedsClarification(body)
            // ⭐ v29 进账安全网（碑在 `moneyInCuePatterns`）：只会把金额换成 nil，⛔ 不会让金额出现。
            && !moneyInNeedsClarification(body)
        let amountToken = candidates.count == 1 && datedNumbers == 0 && amountConfirmed ? candidates[0].token : nil
        let amount = candidates.count == 1 && datedNumbers == 0 && amountConfirmed ? candidates[0].value : nil
        let currency = saidCurrency ?? yen?.code ?? homeCurrency.uppercased()
        // ⭐ 卡名（波 3 · B3-04）：活名单 × 原话，确定性、零模型。
        var account = accountPrior(body, accounts: accounts)
        // ⚠️ 档位先在这里落定 —— 借贷档的对手方先验要用它当门槛。
        // ⭐ 「（卡名）+ 充」那个形态排在词表**后面**：词表里说得明白的（「充了」/「充值」）
        //   先赢，⛔ 别让一个只在有卡名时才成立的判据去抢一句本来就说清楚了的话。
        let inferredKind = kind(for: body)
            ?? (cardTopUpPrior(body, account: account) ? .topUp : nil)
        // ⭐ v26：用户明说「这次先只记我自己付的这笔」⇒ 不替他推成报销档（碑在 `ownExpenseOnlyPatterns`）。
        //   只压 `.reimbursable`；金额 / 币种 / 共享标照旧由各自判据决定。
        let kindResult = inferredKind == .reimbursable && ownExpenseOnlyRequested(body) ? nil : inferredKind
        // ⭐ 卡名的短叫法（2026-09-08，对抗验伪收窄后的形状）：**只**在「充值动词的直接宾语 = 短名」时认
        //   （「topped up my presto 20 bucks」，活名单里是「Presto card」）。⛔ 不走介词形状 —— 「dropped 4 in costa」
        //   「put £1 in the gym locker」实测被短名 + 介词读成充值。
        if account == nil, kindResult == .topUp {
            account = topUpObjectAccount(body, accounts: accounts)
        }
        // 借贷档：对手方切段先验**压过**模型那一格（确定性；理由见 `loanCounterparty`）。
        // ⭐ 人情那一族的对手方（2026-09-06，`giftCounterparty`）是**兜底**而不是压过模型 —— 与借贷档
        //   刻意不同：「birthday present for Tom, £30 at Waterstones」是一笔普通消费，商户 = 店
        //   （审计语料 ls-en-gift-birthday 的裁定）；只有模型那一格给的是「wedding gift」这种**礼物名词**
        //   （商户闸 ⑥ 否掉）或干脆给不出时，才拿「for Sam」「给小张」里的人当商户。
        // ⭐ 模型那一格是裸「AA」⇒ 落 nil（PROJECT.md §7-111，2026-10-01 修）。病例：「我垫了 120 镑羽毛球场地费，AA」
        //   「羽毛球场地费 110 镑，AA」在 AFM 3（宿主 Core Advanced 档）下商户读成「AA」，`sanitizedMerchant`
        //   ①–⑥ 道闸没有一道认分摊词 ⇒ 卡上「商户 AA」、不改就存成一个叫「AA」的商户。这句里的 AA 已经变成了
        //   共享标（`splitPolarity` 认的正是这个裸词），⇒ 它是分摊说法、不是店名。落点同闸 ⑥（礼物名词）：
        //   落 nil 再走后面的兜底，卡上印「商户待补充」、表单里打一个名字再存（`canConfirm` 只看金额，「去确认」照旧在）。
        //   ⚠️ 只截**模型那一格**（派工点名的窄修法）：借贷档的对手方切段与礼物兜底是代码从原话里切出来的，
        //   不在这一截的射程里 ⇒ ⛔ 别把它挪到整条链尾去顺手管它们（那是另一次判断，没人验过）。
        //   ⚠️ 判据在 `isBareSplitWord`（为什么不进 `sanitizedMerchant`、为什么不能不看语境，碑在那里）。
        //   ⭐ B094（2026-10-13）射程按族推广：整格等于一个**带汉字的分摊说法**（「AA 的」「AA制」「走 AA」「AA 一下」
        //   「分摊」…）也落 nil —— 病例 held-out `ls-zh-aa-head`「AA 的，和室友点了外卖 96」模型给「AA 的」。
        //   ⚠️ 在案代价：中文句里真说英国汽车协会（「AA 会员费 89 镑」）商户也落 nil —— 与「中文语境里裸 AA 就是分摊」
        //   同一个取舍（那句本来就被打上共享标）；B094 推广到的那几种说法整格出现时不可能是店名，不加新代价。
        //   ⚠️ 只在宿主 Core Advanced 档实测过模型给「AA」「AA 的」，8GB 机的 Core 档没测；Core 档若给的是别的串
        //   （例如「室友」），不在这一刀的射程里。
        let rawMerchant = (kindResult == .loan ? LedgerSentenceRules.loanCounterparty(body) : nil)
            ?? sanitizedMerchant(raw["merchant"], in: body,
                                 categories: categories, amountTokens: tokens)
                .flatMap { isBareSplitWord($0, in: body) ? nil : $0 }
            ?? giftCounterparty(body)
            // ⭐ B097 ⑥（2026-10-19）：上面三条全落空时才兜底 —— 「地点介词 + 大写起头的拉丁名字」（碑与保守分支在 `latinMerchantPrior`）。
            //   ⛔ 不覆盖模型读出的商户（模型那一格过了闸就用它，这一条根本轮不到）。
            ?? latinMerchantPrior(body, categories: categories, amountTokens: tokens)
        // ⭐⭐ **卡名与商户撞在同一个串上时怎么办 —— 与改动词那条 `dedupedMerchant`
        //   刻意相反，理由必须写全**（两条路的失败方向不同）：
        //   · 改动词那边同一个串同时进两格会让**筛选**圈不到行（`merchant` 是子串匹配，
        //     而卡内消费的商户里根本没有卡名）⇒ 一次改名静默变成「改了 0 笔」；
        //   · 记账这边两格都是**这一笔自己的事实**，且表单的 `canSave` 要求商户非空 ——
        //     抹掉商户 = 让「健身卡充了 500」从「一句话记完」退回「还要打字」。
        //   ⇒ **充值档留着卡名当商户，消费档抹掉。** 判据逐字照
        //   `Transaction.accountName` 那块碑的第 ① 条：它挡的是「把**消费行**的商户
        //   换成卡名」（商户榜会变成「花在卡上」），而**充值行本来就不进那张榜**
        //   （`countsTowardSpending` 为假）。
        let merchant: String? = {
            guard let rawMerchant, let account,
                  AssistantRouterRules.normalize(account)
                      == AssistantRouterRules.normalize(rawMerchant) else { return rawMerchant }
            return kindResult == .topUp ? rawMerchant : nil
        }()
        // ⭐ 分类那一格**刻意没有额外闸门**（与 R-D 相反，理由必须写清楚）：
        //    查动词那边的 `hasContentBeyondMarkers` 挡的是「一个凭空的过滤维度把答案
        //    静默砍掉一大半」——那种错屏幕上看不见。这里恰恰相反：分类会**印在草稿卡上**、
        //    再**印在确认表单的 chip 条上**，用户点一下就换掉，而猜对的时候
        //    （「星巴克」→ 餐饮）省的正是他最不想做的那一步。
        //    ⚠️ 而且它不写规则表：这条路交接过去的表单没有 `DraftEditStore` 会话，
        //    `ruleIntent` 恒 `.none`（⛔ AI 猜的分类不许变成一条从此管着这家店的规则）。
        let namedCategories = categories.filter {
            AssistantThreadRules.categoryIsExplicit($0, in: body, categories: categories, merchant: merchant)
        }
        let explicitCategory = namedCategories.sorted { $0.count > $1.count }.first
        let category = explicitCategory ?? (purchaseDetailsAreUnknown(body) ? nil : LedgerQueryRules.picked(raw["category"], from: categories))

        return LedgerSentenceDraft(merchant: merchant,
                                   amount: amount,
                                   amountToken: amountToken,
                                   amountCandidateCount: tokens.count + datedNumbers,
                                   quotesUnitPrice: unitPriceQuoted,
                                   currency: currency,
                                   day: day,
                                   daySaid: daySaid,
                                   category: category,
                                   categoryWasUserSelected: explicitCategory != nil,
                                   categoryEvidence: explicitCategory == nil ? .noEvidence : .userText,
                                   // ⚠️ 在**剪掉备注之后的整句**上判（⛔ 不是剪掉日期后的
                                   //    remainder）：档位词不带数字，剪日期救不了它什么，
                                   //    反而「上周五存了 300」剪完还剩「存了 300」两边一样。
                                   kind: kindResult,
                                   note: note,
                                   // ⚠️ 两张布尔词表同样吃 `body`：备注里引用的「AA」
                                   //    与「报税」说的是别人的事，⛔ 不该给这一笔打标。
                                   // ⭐⭐ **走带方向的那一份**（波 3 收账批）：
                                   //   `mentionsSplit` 是方向盲的，「这顿**不**分摊，星巴克 32」
                                   //   在它眼里与「AA 的」一模一样 ⇒ 会给这一笔打上共享标。
                                   //   ⚠️ 这里刻意写成 `== true`：方向读不出来（nil）时
                                   //   **不打标** —— 假否只是表单上少预填一个开关（一点就有），
                                   //   假真是给账打上用户明说不要的标。
                                   // ⭐ 借出那一档不打共享标（2026-09-07 盲写批）：「借给小王 200 他说下个月转给我」
                                   //   的「转给我」是还钱，不是 AA（碑在 `splitPatternsCJK`）。
                                   // ⚠️ **2026-09-09 改判后这条理由只剩上面那半句**：旧碑在分号后还写着
                                   //   「借出本来就不进月合计」，那句今天是假的（`LedgerEntryKind.loanOut`
                                   //   的 `countsTowardSpending` 已经是 `true`，整段裁定在那个文件头）。
                                   //   ⇒ 这一档的共享标由「**是不是 AA**」一件事决定，
                                   //   ⛔ 与它算不算进月合计**无关** —— 一笔打了共享标的 AA 垫付
                                   //   今天既进月合计、也进分摊小结（碑在 `SplitSummary` 文件头）。
                                   //   ⚠️ 2026-09-21：这半句从裸的 `kindResult != .loan` 改成调
                                   //   `kindAllowsShare` —— **行为恒等**，目的是让多轮补丁
                                   //   （`AssistantDraftPatch.applied(to:)`）守的是**同一份**判据，
                                   //   ⛔ 别把它再抄回一个裸比较。
                                   shared: LedgerSentenceDraft.kindAllowsShare(kindResult)
                                       && splitPolarity(body) == true,
                                   taxRelevant: taxPolarity(body) == true,
                                   accountName: account,
                                   // ⚠️ 次数与金额相反：它**带着一个数**，所以吃的是
                                   //    剪掉日期之后的 `remainder`（⛔ 别改成 utterance ——
                                   //    「3 天前上了一节课」里的 3 会被读成三次）。
                                   sessionCount: sessionCountPrior(remainder))
    }
}

// MARK: - 5. schema / prompt / 解码

enum LedgerSentenceSchema {

    /// **两格。** ⚠️ 改一个字 = 评测台 golden 全量重录（约束解码是联合分布）。
    ///
    /// ⛔⛔ **别往这张表里加 amount / currency / date**（文件头三条实测）。
    /// 这三格全部在 `LedgerSentenceRules` 里由代码解析，加回来的那一刻，
    /// 失败方向从「少读一格（草稿卡上看得见）」变成「多写一个用户没说过的数」。
    ///
    /// ⭐⭐ **2026-09-02 波 3 加了四格草稿，而这张表仍然是两格 —— 这一句是本波最该记住的。**
    /// `note` / `shared` / `taxRelevant` / `accountName` 全部在 `LedgerSentenceRules`
    /// 里由**代码**产出（切段 / 两张布尔词表 / 活名单），⛔ 一格都没进 schema：
    ///  · `note` 是自由文本 —— 进了 schema 就等于把 `Transaction.note` 那块碑
    ///    （「⛔ AI 永不填，编造出来的备注长得和真的一模一样」）作废；切段之后
    ///    每一个字符都来自用户自己那句话，**编造结构上不可能**（碑在 `notePrior`）；
    ///  · `accountName` 是余额的**分桶键** —— 差一个字母分裂成两张卡（碑在
    ///    `Transaction.accountName`）；活名单 × 原话比 anyOf 更严（anyOf 没有
    ///    「不填」的偏置，P7 实测 26 句里 11 句被凭空填了词表第一项）。
    ///
    /// ⭐⭐ **2026-09-20 又加了第五格（`splitNames`，AA 名单），这张表仍然是两格。**
    /// 理由与 `note` 逐字相同（值是从用户粘进来的那段文本里原样切下来的，模型这一跳
    /// 连见都见不到），外加一条更硬的：人名是「借出借入」页的**分桶键** —— 模型编错一个字
    /// 就把一个真人永久劈成两行，而屏幕上那两行长得一模一样。
    static let fieldPlans: [DeltaFieldPlan] = [
        .init("merchant",
              "The shop, restaurant or person the user paid, copied word for word from their sentence. Omit if the sentence does not name one.",
              .free),
        .init("category",
              "Which one of the user's existing categories this purchase belongs in. Pick the closest one.",
              .runtime(.category)),
    ]

    /// 把字段清单折成一份 `GenerationSchema`。
    ///
    /// - Parameter vocabulary: `.runtime` 那一格的真实取值（库里的分类名）。取不到
    ///   （全新账本还没播种）时**那一格整个不进 schema** —— 空 anyOf 没有意义
    ///   （同 `LedgerQuerySchema.schema` / `LedgerEditSchema.schema`）。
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
            name: "ledgerSentence",
            description: "The one purchase the user is describing in their own words.",
            properties: properties)
        return try GenerationSchema(root: root, dependencies: [])
    }

    /// ⚠️ 改一个字 = 评测台 golden 全量重录。
    ///
    /// ⭐ 这条 prompt 里**没有「今天是几号」这个锚点**，而前三轮都有 —— 因为这一跳
    /// 不给模型任何与日期有关的活。顺带的好处是它是四条 prompt 里唯一**不随日子变**的，
    /// golden 结构上不会天天假红。
    static func prompt(utterance: String) -> String {
        """
        The user just told a personal expense-tracking app about one purchase they already made.
        Fill in ONLY what this one sentence actually says. Leave every other field out.
        merchant is the shop, restaurant or person they paid — just the name, never the whole sentence.
        Do NOT read any amount, price, currency or date out of the sentence — the app reads those itself.
        For "Starbucks 4.50" the answer is merchant Starbucks and the closest food-and-drink category.
        For "在星巴克花了 32 块" the answer is merchant 星巴克 and the closest food-and-drink category.

        User sentence: \(utterance)
        """
    }

    /// **只要商户那一格**的窄 schema（2026-08-19 R-O 多轮：「店名改成 X」）。
    ///
    /// ⭐ 一格 = 一格：⛔ 不把分类那一格也带上 —— 用户这一句只在改店名，
    /// 让模型顺手再猜一次分类等于用一句关于店名的话去动另一格（受约束解码是联合分布，
    /// 多一格就是另一份分布）。
    static func merchantOnlySchema() throws -> GenerationSchema? {
        guard let plan = fieldPlans.first(where: { $0.name == "merchant" }) else { return nil }
        let root = DynamicGenerationSchema(
            name: "ledgerSentenceMerchant",
            description: "The shop the user is naming in this one reply.",
            properties: [
                .init(name: plan.name,
                      description: plan.description,
                      schema: DynamicGenerationSchema(type: String.self),
                      isOptional: true)
            ])
        return try GenerationSchema(root: root, dependencies: [])
    }

    /// 多轮里「店名改成 X」那一跳的 prompt。⚠️ 改一个字 = 评测台 golden 全量重录。
    /// ⭐ 与 `AssistantDeltaSchema.followUpPrompt` 同一条纪律：上一轮的上下文由调用方
    /// **拼进文字**，⛔ 不靠 session 历史（每轮全新 session，无状态）。
    static func merchantFollowUpPrompt(reply: String) -> String {
        """
        A personal expense-tracking app is showing the user a draft of one purchase.
        They just asked to change the shop name on it. This is what they said.
        Read ONLY the shop, restaurant or person out of that sentence — just the name,
        never the whole sentence. Leave it out if they did not name one.

        Their reply: \(reply)
        """
    }

    /// 逐属性取 String。⛔ **不 parse、不映射** —— 那是 `LedgerSentenceRules.resolve` 的活
    /// （照 `LedgerQuerySchema.decode` / `LedgerEditSchema.decode` 的同一姿势）。
    static func decode(_ content: GeneratedContent) -> [String: String] {
        var out: [String: String] = [:]
        for plan in fieldPlans {
            if let value = content.optionalString(plan.name) { out[plan.name] = value }
        }
        return out
    }
}
