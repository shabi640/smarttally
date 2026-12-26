//
//  SingleEntryEdit.swift
//  finance
//
//  **单笔那一层的预览与落库**（AI 全功能覆盖 · 波 4 · B4-02…B4-06）。
//
//  ⭐⭐ 三层分工，⛔ 一层都不许越界：
//   · `EntryRef.swift`        —— 「你说的是哪一笔」（B4-01，零写入、零 fetch）
//   · `EntryEditSchema.swift` —— 「对它做什么、新值多少」（零写入、零 fetch）
//   · **本文件**              —— 「查出来、算出来、写下去、记下还原凭据」
//   · `SmartSettingsView`     —— 话术与那张卡
//
//  ## ⭐ 为什么这些函数长在这里、而不是 `TransactionManager.swift` 里
//  逐字照 `BulkLedgerEdit.swift` / `ExpenseClaimLedger.swift` / `IOUSettleLedger.swift`
//  立下的那条先例（「写入路径按主题分文件、以 `extension TransactionManager` 落地」）——
//  `TransactionManager.swift` 已经 168K，再往里塞一段就是下一次并行波次的必然冲突。
//
//  ## ⚠️⚠️ 本文件**一份算术都不新造**，五档各自转调一个已经在案的实现
//
//  | 档 | 落库走谁 | 撤销走谁 |
//  |---|---|---|
//  | `.deleteOne` | `TransactionManager.delete` | **照快照再写一行**（本文件，见 `EntryRowSnapshot`）|
//  | `.setAmount` | 本文件那一格写入（⛔ 不走 `updateTransaction`，理由见 `writeAmount`）| 同上，写回旧值 |
//  | `.setWarranty` | `TransactionManager.setWarranty` + `WarrantyReminders.sync` | 同上 |
//  | `.claimShortfall` | **`TransactionManager.settleClaim`**（C 案唯一那份算术）| `unsettleClaim` |
//  | `.settleWithRepayment` | **`TransactionManager.settleIOU`**（门 A 唯一那条写入路）| `undoIOUSettle` |
//
//  ⇒ 「回款额怎么算」「余额抵平写多少」「归档走 `.settle`」「写入顺序与失败态」
//    这四件事的判据**一个字都不在这个文件里**。⛔ 别在这里补一句「顺手算一下」。
//
//  ## ⚠️ 降级容器
//  五档**全部**先过 `SharedModelContainer.shared.isDegraded` 那道闸
//  （逐字照三位前辈）：改掉的东西一退出就没了，而这一步是当着一句「已经删掉了 /
//  已经改成 4.5 了」说给用户听的。
//

import Foundation
import SwiftData

// MARK: - 1. 还原凭据（一整行的快照）

/// 一行账的**逐格快照** —— `.deleteOne` / `.setAmount` 两档的还原凭据。
///
/// ## ⚠️⚠️ 为什么这里存的是**整行**，而 `BulkRestoreEntry` 只存四格身份 + 几格旧值
///
/// 那一份的判据逐字是「进 JSON 太长 / 200 条撑爆 `UserDefaults`」——⭐ 而这一层
/// **恒定只有一行**。一行的完整快照大约 300 字节，与 `BulkEditLimits.undoCap`
/// 那 400KB 的估算差三个数量级 ⇒ 蓝图那句「⛔ 它不该是 `.noUndo`——凭据拿得到」
/// 在这一档上是字面成立的。
///
/// ## 删除撤销的身份
/// 新快照保留原 id、createdAt 与 AA 关联，整组一次恢复。任一 id 已被占用时
/// 整组拒绝，避免只恢复支出或只恢复欠账。旧流水没有这些格时使用载荷中的
/// entryID（拿不到才生成新 id），createdAt 回退到原交易日期。
///
/// ## ⚠️ 全部字段都是 Optional 或带默认值
/// 逐字照 `BulkRestoreEntry` 那三格的碑：`Codable` 的合成解码遇到**缺 key 会整份失败**，
/// 而那等于把用户的**全部**撤销历史一起弄丢。旧版本写下的流水解出来就是
/// 「那时候没有这一格」，正是它的真值。
struct EntryRowSnapshot: Codable, Equatable, Sendable {
    var id: UUID? = nil
    var createdAt: Date? = nil
    var splitSourceID: UUID? = nil
    var amount: Double = 0
    var currency: String = ""
    var merchant: String = ""
    var date: Date = .distantPast
    var category: String = ""
    var note: String? = nil
    var entryKind: String? = nil
    var settledAt: Date? = nil
    var accountName: String? = nil
    var cardName: String? = nil
    var project: String? = nil
    var quantity: Double? = nil
    var unit: String? = nil
    var splitTag: String? = nil
    var taxTag: String? = nil
    var warrantyUntil: Date? = nil
    var latitude: Double? = nil
    var longitude: Double? = nil
    var locationName: String? = nil
    /// v7 S3 两格（别人付的 AA 的一共 / 几个人）：逐格抄，删了再放回来时不丢。
    var splitTotal: Double? = nil
    var splitPeople: Int? = nil

    init(_ txn: Transaction) {
        id = txn.id
        createdAt = txn.createdAt
        splitSourceID = txn.splitSourceID
        amount = txn.amount
        currency = txn.currencyCode
        merchant = txn.merchant
        date = txn.date
        category = txn.category
        note = txn.note
        entryKind = txn.entryKind
        settledAt = txn.settledAt
        accountName = txn.accountName
        cardName = txn.cardName
        project = txn.project
        quantity = txn.quantity
        unit = txn.unit
        splitTag = txn.splitTag
        taxTag = txn.taxTag
        warrantyUntil = txn.warrantyUntil
        latitude = txn.latitude
        longitude = txn.longitude
        locationName = txn.locationName
        splitTotal = txn.splitTotal
        splitPeople = txn.splitPeople
    }

    /// 合成 `Codable` 要一个无参 init 才能给出默认值（上面那些 `= ` 就是为它写的）。
    init() {}

    var backupEntry: LedgerSnapshot.Entry {
        .init(id: id ?? UUID(), amount: amount, currencyCode: currency, merchant: merchant,
              date: date, category: category, createdAt: createdAt ?? date,
              latitude: latitude, longitude: longitude, locationName: locationName,
              cardName: cardName, note: note, entryKind: entryKind, settledAt: settledAt,
              accountName: accountName, project: project, quantity: quantity, unit: unit,
              splitTag: splitTag, taxTag: taxTag, warrantyUntil: warrantyUntil, splitSourceID: splitSourceID,
              splitTotal: splitTotal, splitPeople: splitPeople)
    }

    /// 卡上印的那一行（⭐ 复用确认卡样本行那一份，⛔ 不为「印那一笔」另造一个）。
    /// 卡上样本行使用展示 id；写回身份只取快照的原 id。
    var preview: BulkSampleRow {
        BulkSampleRow(id: UUID(), date: date, merchant: merchant, category: category,
                      currency: currency, amount: amount)
    }
}

// MARK: - 2. 流水里的载荷

/// 一次**单笔**操作在操作流水里的载荷（2026-09-02 波 4）。
///
/// ⚠️⚠️ **它刻意不是 `BulkActionPayload` 的一个 `matchedCount == 1` 的特例**：
/// 那一份的撤销通道是 `bulkRestorePlan`（四格反查 → 逐笔写回一个字段），
/// 而这一层的撤销是**五种完全不同的事**（重写一整行 / 写回一个数 / 写回一个日期 /
/// 反做一次报销结清 / 反做一次门 A）。硬塞进去只会让 `canUndo` 长出五个分支，
/// 而那五个分支里有四个与「批量」这个词毫无关系。
///
/// ⚠️ 门 A 那一档**同时**用 `bulk`（归档那一半的逐笔凭据）与这一格（还款那一行）——
/// 形状先例是 `ruleUpsertWithHistory`（`undo` + `bulk` 同时挂在一条记录上）。
struct SingleEntryPayload: Codable, Equatable, Sendable {
    /// `EntryEditAction.rawValue`。⚠️ 存串不存枚举（同 `BulkActionPayload.action` 那块碑：
    /// 旧版本写下的日志里可能有这一版已经改名的 case，那时该做的是**这一条不给撤销按钮**，
    /// ⛔ 不是让整份 JSON 解码失败、把用户全部历史一起弄丢）。
    let action: String

    /// 印在流水行上的那三格（⭐ 落库**之后**从那一笔上读回来的真值）。
    var merchant: String = ""
    var amount: Double = 0
    var currency: String = ""

    /// 指到的那一笔的 id。⚠️ 删除档里它**已经不存在了** —— 只当证据留着，
    /// ⛔ 别拿它反查（碑在 `EntryRowSnapshot` 上）。
    var entryID: String? = nil
    /// `.deleteOne` / `.setAmount` 的还原凭据。
    var snapshot: EntryRowSnapshot? = nil
    var splitDebts: [EntryRowSnapshot]? = nil
    /// ⭐ B077 N-AA8（aa-closing-r3 2026-10-15 起草、round2 · aa-remnants 2026-10-21 落地）：`.deleteOne` 删的那一行是
    /// **未结清的借出档 AA 欠账**、且删那一刻它分摊的那笔支出**还在** ⇒ 记下那笔支出的 id
    /// （取值走 `TransactionManager.liveSplitSource(ofDeleted:)`）。
    /// 撤销时那笔支出已经不在 ⇒ 整条拒绝（`BulkLedgerRefusal.splitDebtSourceDeleted`、零写入）——
    /// 用户 2026-10-01 那句「支出没了欠账不能留」不许从「撤销删除」这扇门绕回来（N-AA2 那条裁定的兄弟门）。
    /// ⚠️ Optional + 默认 nil（同本类型其余几格）：旧流水缺这一格照样解得回来、照旧写回（如实记的代价）。
    var liveSplitSourceID: UUID? = nil
    /// `.setAmount` 真正写下去的那个数（撤销前的**凭据校验**要拿它对拍）。
    var newAmount: Double? = nil
    /// `.setWarranty` 的前后两格。
    var warrantyBefore: Date? = nil
    var warrantyAfter: Date? = nil
    /// `.claimShortfall`：结清时刻 + **回款那一行**（2026-09-12 C 案；B 案时期它是差额行）。
    ///
    /// ⚠️⚠️ **这两格的名字⛔ 不许改**（同 `action` 那条）：它们是 `Codable` 的 JSON 键，
    /// 已经写进用户机器上的流水（`AssistantActionLog`）。改名会让**升级前写下的那条撤销**
    /// 解出两个 nil ⇒ 撤销时那一行回款留在账本里、账却回了待办段（= 双抵）。
    /// 名字是历史，含义以这段碑为准：`shortfallID` 装的是**回款行的 id**，
    /// `shortfallAmount` 装的是**回款额（正数）**。
    ///
    /// ⚠️⚠️ **升级前写下的那条 `.claimShortfall` 流水，从 2026-09-12 起撤不动了**
    /// （终验点名，裁定：**不迁移**）。两格名字都在、也都解得出来，但它们指的**行的形状**
    /// 变了：B 案时期 `shortfallID` 指的是一行**普通消费差额行**（`entryKind == nil`、
    /// 正数、`settledAt == nil`），而今天的凭据第一句就要求它是 `reimbursable`、
    /// 是负数、`settledAt` 等于那一刻 ⇒ `unsettleClaim` 整条拒绝、
    /// **账本一个字节不动**（安全方向：宁可撤不了，也⛔ 不删一行认不出的账）。
    /// ⛔ 别去写一条「旧形状也认」的兼容分支：那等于让撤销这条路上多一个
    /// 只有它才有的写入形状（同 `AssistantActionRecord.UndoSpec` 那块碑），
    /// 而存量账本里那些旧差额行本来就**原样留着、照旧计入**（碑在 `ExpenseClaimLedger` 文件头）。
    var settledAt: Date? = nil
    var shortfallID: String? = nil
    var shortfallAmount: Double? = nil
    /// **伴随那一行落库后的三格**（撤销凭据）。
    ///
    /// ⚠️ **两档共用**（`.settleWithRepayment` 的还款行 / `.claimShortfall` 的回款行）——
    /// 一份 payload 只属于一个动作，两档不会同时用它们。
    /// ⚠️ `stampedAt` 只有门 A 用（报销那一档的时刻在 `settledAt` 里）。
    /// ⚠️⚠️ 升级前的 `.claimShortfall` 流水里 `repaymentMerchant` / `repaymentCurrency`
    /// 解出来是 nil ⇒ 那条撤销整体拒绝（见上一段，那正是想要的结果）。
    var repaymentID: String? = nil
    var repaymentAmount: Double? = nil
    var repaymentMerchant: String? = nil
    var repaymentCurrency: String? = nil
    var stampedAt: Date? = nil
    /// 门 A 归档了几笔（流水行上那句话要用）。
    var archivedCount: Int? = nil

    init(action: EntryEditAction) { self.action = action.rawValue }

    var entryAction: EntryEditAction? { EntryEditAction(rawValue: action) }
    var entryUUID: UUID? { entryID.flatMap(UUID.init(uuidString:)) }

    /// 这一条给不给撤销按钮。
    ///
    /// ⚠️ 五档各答一次，⛔ 别写成「有 snapshot 就能撤」：保修那一档根本没有 snapshot
    /// （它只动一格），而门 A 那一档的凭据一半在 `bulk` 里。
    /// ⚠️⚠️ **门 A 的判据只答这一半**：归档那一半撤不撤得回由 `BulkActionPayload.canUndo`
    /// 说了算，两半**必须都成立**才给按钮（碑在 `IOUView.confirmDoor`：
    /// 「门 A 写了行、批量却撤不回来时**整条撤销都不给** —— 只删行不撤标记是『撤一半』，
    /// 比不撤更难解释」）。合取在调用点（`AssistantActionRecord.isUndoable`）。
    var canUndo: Bool {
        switch entryAction {
        case .deleteOne:            return snapshot != nil
        case .setAmount:            return snapshot != nil && entryUUID != nil && newAmount != nil
        case .setWarranty:          return entryUUID != nil
        case .claimShortfall:       return entryUUID != nil && settledAt != nil
        case .settleWithRepayment:  return stampedAt != nil
        case nil:                   return false
        }
    }
}

// MARK: - 3. 预览（⛔ 纯查询，绝不写库）

/// 一次单笔操作的**确认卡内容**。⭐ 卡上印的每一个数都来自这里，⛔ 别在视图层重算。
struct SingleEntryPlan: Equatable, Sendable {
    let action: EntryEditAction
    /// 指到的那一笔（门 A 恒 nil）。
    let target: BulkSampleRow?
    /// 那一笔的 id（门 A 恒 nil）。
    let entryID: UUID?
    /// `.setAmount`：before → after。
    let oldAmount: Double?
    let newAmount: Double?
    /// 币种（卡上每一个金额都要带它 —— 永不跨币种，宪章⑨）。
    let currency: String
    /// `.setWarranty`：before → after。
    let warrantyBefore: Date?
    let warrantyAfter: Date?
    /// `.claimShortfall`：实收 / **回款那一行的金额**（正数；`nil` = 那一趟一行都不记）。
    /// ⚠️ 2026-09-12 C 案之前这一格叫 `shortfall`、装的是「垫付 − 实收」——
    /// 今天装的是**实收本身**（会被写成一行 `−实收` 的回款）。⛔ 别照旧名字读它。
    let received: Double?
    let claimRepayment: Double?
    /// 门 A：那一格 + 要记的那笔还款 + 会归档几笔 + 归档会不会伸出这一格。
    let bucket: RepaymentBucket?
    let repaymentAmount: Double?
    let archiveCount: Int
    let reachesBeyondBucket: Bool
    /// ⭐ 门 A：归档那一半**撤不回来**（超过 `BulkEditLimits.undoCap`）。
    /// 读者是助手页门 A 那句后面接的 `archiveUndoCapNote`（撤不回来的实话，`SmartSettingsView`）。
    ///
    /// ⚠️ 2026-09-28 订正：下面这段原来的论证对象是卡上那句「这一步可以撤销」——那句话 09-23 起
    ///    已不在卡上；判据（撤一半比不撤更难解释）照旧成立，今天落在 `archiveUndoCapNote` 那句实话上。
    /// ⚠️⚠️ **卡上那句「这一步可以撤销」在这一档上是假话** —— 逐字照
    /// `IOUView.confirmDoor` 那块碑（「门 A 写了行、批量却撤不回来时**整条撤销都不给**：
    /// 只删行不撤标记是『撤一半』，比不撤更难解释」）。判据取**Plan 那一份**
    /// （`BulkEditPlan.undoTruncated`），⛔ 别在视图里拿 `matchedCount` 与那个常数
    /// 自己比一次 —— 那是「一个判据两个副本」。
    let archiveUndoTruncated: Bool
    var splitDebtIDs: [UUID] = []
    var splitDebtPreviews: [BulkSampleRow] = []

    init(action: EntryEditAction,
         target: BulkSampleRow? = nil,
         entryID: UUID? = nil,
         oldAmount: Double? = nil,
         newAmount: Double? = nil,
         currency: String,
         warrantyBefore: Date? = nil,
         warrantyAfter: Date? = nil,
         received: Double? = nil,
         claimRepayment: Double? = nil,
         bucket: RepaymentBucket? = nil,
         repaymentAmount: Double? = nil,
         archiveCount: Int = 0,
         reachesBeyondBucket: Bool = false,
         archiveUndoTruncated: Bool = false) {
        self.action = action
        self.target = target
        self.entryID = entryID
        self.oldAmount = oldAmount
        self.newAmount = newAmount
        self.currency = currency
        self.warrantyBefore = warrantyBefore
        self.warrantyAfter = warrantyAfter
        self.received = received
        self.claimRepayment = claimRepayment
        self.bucket = bucket
        self.repaymentAmount = repaymentAmount
        self.archiveCount = archiveCount
        self.reachesBeyondBucket = reachesBeyondBucket
        self.archiveUndoTruncated = archiveUndoTruncated
    }

    /// 门 A 那颗确认钮上的字 —— ⭐ **整条转调** `IOUSettleLedger.doorTitle`
    /// （形状逐字照 `IOUDoorConfirm.doorTitle`；同一个动作在三块屏幕上一个名字，宪章⑨）。
    ///
    /// ⚠️⚠️ ⛔ **别在视图里自己判一次余额符号**：余额是负数（我欠他）那一档屏上叫
    /// 「钱还清了」，印「钱到手了」是**说反了**（碑逐字在 `IOUSettleLedger.doorTitle` 上），
    /// 而那一档恰恰是钱**从用户这边出去**的那一档 —— 一张要写真钱的卡上读到相反的方向。
    /// ⚠️ 这一格必须长在 Plan 上而不是视图里：视图那个 helper 是 `private`，
    /// 会红的读者够不着它 —— 这个坑当初就是这么漏过去的。
    func doorTitle(_ lang: String) -> String {
        IOUSettleLedger.doorTitle(.moneyBack, balance: bucket?.balance ?? 0,
                                  currency: currency, lang: lang)
    }
}

/// 一次单笔请求算下来的结局。
///
/// ⚠️⚠️ **两档拒绝刻意分开，⛔ 别合成一个** —— 它们踩的是**两条不同的闸**，
/// 而用户必须能从话里读出自己踩了哪一条（三张拒绝表 rawValue 不相交那条纪律）：
///  · `.refusedRef` = **指不出唯一一笔**（B4-01 那道闸，八档 + 证据行）；
///  · `.refused`    = **指到了，但这件事做不了**（本层那道闸，十档）。
enum SingleEntryOutcome: Equatable, Sendable {
    case ready(SingleEntryPlan)
    case refusedRef(EntryRefRejection)
    /// ⚠️ 第二个载荷只有 `.ambiguousCurrency` / `.nothingToRepay` 用得上（那几格候选）。
    case refused(EntryEditRefusal, [RepaymentBucket])
}

// MARK: - 4. 查 / 算 / 写

extension TransactionManager {

    /// 账本快照（`EntryRefRules.resolve` 的入参）。
    ///
    /// ⚠️⚠️ **必须传全量**（B4-01 给下一阶段的第 ① 条约束逐字）：`.justLogged` 那一档
    /// 要数遍整本账才答得出「回执那一笔还是不是最后写进去的那一笔」。
    /// ⛔ 别在这里按时段预收窄 —— 时段在这一层是**选中判据**（裁定③）。
    func entryCandidates() -> [EntryCandidate] {
        rangeTransactions(from: .distantPast, to: .distantFuture).map(EntryCandidate.init)
    }

    /// 全部借贷桶的值快照（门 A 的入参）。
    ///
    /// ⚠️ 谓词只写字面比较（`#Predicate` 纪律 R-M-3）：先捞出**有档位**的行，
    /// 借贷那一维的判据交给 `IOULedger.buckets`（它自己会再筛一次 —— 那条冗余是
    /// `IOULedger.buckets` 上写着的既有约定）。⛔ 别在这里捞全表。
    func repaymentBuckets() -> [RepaymentBucket] {
        let descriptor = FetchDescriptor<Transaction>(predicate: #Predicate { $0.entryKind != nil })
        let rows = (try? context.fetch(descriptor)) ?? []
        return IOULedger.buckets(rows).map(RepaymentRefRules.snapshot)
    }

    /// ⭐ **一次单笔请求 → 一张确认卡**（⛔ 纯查询：这个数在卡上每重绘一次都会重算，
    /// 它一旦有副作用，光是看就会改账 —— 逐字照 `Capability.preview` 那块碑）。
    func singleEntryPlan(_ request: EntryEditRequest,
                         utterance: String = "",
                         now: Date = Date(),
                         calendar: Calendar = .current,
                         startDay: Int = MonthPeriod.current) -> SingleEntryOutcome {
        // 门 A 走单桶那一支（它不指一笔账）。
        if request.action == .settleWithRepayment {
            return repaymentPlan(request, utterance: utterance, now: now)
        }
        guard let ref = request.ref else { return .refused(.noCounterparty, []) }
        // ⭐ 定位整条走 B4-01（⛔ 这里一行过滤都不重写）。
        let candidates = entryCandidates()
        let outcome = EntryRefRules.resolve(ref, in: candidates,
                                            now: now, calendar: calendar, startDay: startDay)
        guard case .resolved(let match) = outcome else {
            guard case .refused(let rejection) = outcome else {
                return .refused(.noCounterparty, [])
            }
            return .refusedRef(rejection)
        }
        guard let row = transaction(id: match.id) else {
            // 定位算得出、库里却取不回来（并发删除）。⛔ 别静默什么都不做。
            return .refusedRef(EntryRefRejection(refusal: .receiptGone, matchedCount: 0,
                                                 samples: [], ledgerCount: 0))
        }
        if case .justLogged = ref {
            for merchant in EntryEditRules.namedMerchantsForReceiptValidation(utterance) {
                let validation = LedgerRowMatcher(category: nil, currency: nil, merchant: merchant)
                guard validation.matches(merchant: row.merchant, category: row.category,
                                         currency: row.currencyCode, amount: row.amount,
                                         entryKind: row.entryKind, settledAt: row.settledAt,
                                         accountName: row.accountName) else {
                    return .refusedRef(EntryRefRejection(refusal: .receiptMerchantMismatch,
                                                         matchedCount: 0, samples: [match.preview], ledgerCount: candidates.count))
                }
            }
            // ⭐ B095 ③（2026-10-13）：原话点的时段与回执那一行的日期对不上（或读不出来）⇒ 拒，⛔ 不改选别的行。
            //   判据在 `EntryEditRules.receiptPeriodVetoes`（保修那一档不过这道闸、物品那半不做 —— 碑在那里）。
            if EntryEditRules.receiptPeriodVetoes(utterance, action: request.action, receiptDate: row.date,
                                                  now: now, calendar: calendar, startDay: startDay) {
                return .refusedRef(EntryRefRejection(refusal: .receiptPeriodMismatch,
                                                     matchedCount: 0, samples: [match.preview], ledgerCount: candidates.count))
            }
        }

        switch request.action {
        case .deleteOne:
            do {
                let debts = try splitDebts(of: row.id).filter { $0.settledAt == nil }
                var plan = SingleEntryPlan(action: .deleteOne, target: match.preview,
                                           entryID: match.id, currency: row.currencyCode)
                plan.splitDebtIDs = debts.map(\.id)
                plan.splitDebtPreviews = debts.map {
                    BulkSampleRow(id: $0.id, date: $0.date, merchant: $0.merchant, category: $0.category,
                                  currency: $0.currencyCode, amount: $0.amount)
                }
                return .ready(plan)
            } catch { return .refused(.entryGone, []) }

        case .setAmount:
            guard let raw = request.newAmount else { return .refused(.amountUnreadable, []) }
            guard !AssistantAmountCorrectionRules.mentionsDifferentCurrency(utterance, current: row.currencyCode) else {
                return .refused(.currencyChangeNotSupported, [])
            }
            // 结构化请求可以没有原话；有原话时，字段与旧值锚也必须在定位到的这一行上成立。
            if !utterance.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                guard AssistantAmountCorrectionRules.correctedValue(utterance, current: abs(row.amount)) == raw else {
                    return .refused(.amountUnreadable, [])
                }
            }
            // ⚠️⚠️ **方向恒随原行，⛔ 不许照写一个正数**（2026-09-02 收账批补）。
            //    `EntryEditRules.correctedAmount` 走 `LedgerQueryRules.amountValue`，
            //    而那道 guard 是 `value > 0` ⇒ 这一层读出来的数**结构上永远是正的**。
            //    原行是负数时（**负数 = 退款**，碑在 `Transaction.amount` 上）照写 =
            //    把一笔 £45 的退款变成一笔 £4.5 的支出：本月合计凭空多出 £49.50，
            //    而账单里那一行长得完全正常。⛔ 两条都不选：
            //     ① 静默照写 —— 蓝图 P-02 在案原话「方向猜反比记不了更糟」；
            //     ② 让这一句话表达方向 —— `.fieldEdit` 那条在案拒绝逐字写着
            //        「要记成退款请去那一笔的详情页」，方向在这一层**表达不清**。
            //    ⇒ 选第三条：**金额只改大小、方向一格不动**，而卡上那两个数带着符号
            //      印出来（`-£45.00 → -£4.50`）—— 方向没变这件事用户一眼看得见。
            let value = row.amount < 0 ? -abs(raw) : abs(raw)
            // ⚠️ 值域**逐字照 `save` / `updateTransaction` 那道 guard**（同一条线，
            //    ⛔ 别在这里另设一个上界）：负数是退款（合法）、0 非法、上界 1e12。
            guard value.isFinite, value != 0, abs(value) < CapabilityGuard.amountCeiling else {
                return .refused(.amountOutOfRange, [])
            }
            // 幂等：已经是这个数了 ⇒ 一个字节都不写（同 `ConfigChangePlan.changesNothing`）。
            // ⚠️ 比在**最小单位整数**上做，⛔ 不比 Double（浮点尾巴会让「已经是 4.5」
            //    被判成「差 0.0000001」，于是卡上说改、库里什么都没变）。
            let code = row.currencyCode
            guard MoneyRounding.toMinorUnits(value, code: code)
                    != MoneyRounding.toMinorUnits(row.amount, code: code) else {
                return .refused(.amountOutOfRange, [])
            }
            return .ready(SingleEntryPlan(action: .setAmount, target: match.preview,
                                          entryID: match.id, oldAmount: row.amount,
                                          newAmount: value, currency: code))

        case .setWarranty:
            guard let term = request.warranty else { return .refused(.warrantyDateUnclear, []) }
            guard let until = term.resolve(anchor: row.date, calendar: calendar) else {
                return .refused(.warrantyDateUnclear, [])
            }
            // ⛔ 已经过去的到期日不静默照写：一条永远不会响的提醒 + 一行
            //    「保修至 2019」是一次**看不出病因**的成功回执。
            guard until > now else { return .refused(.warrantyInThePast, []) }
            return .ready(SingleEntryPlan(action: .setWarranty, target: match.preview,
                                          entryID: match.id, currency: row.currencyCode,
                                          warrantyBefore: row.warrantyUntil, warrantyAfter: until))

        case .claimShortfall:
            guard let received = request.received else {
                return .refused(.receivedUnreadable, [])
            }
            // ⭐ 判据**整条转调** `ExpenseClaimLedger.settlement`（C 案唯一那份算术；
            //   ⚠️ 2026-09-12 之前这里写的是「B 案」，那条路已作废 —— 今天的三个答案是
            //   `.repay` / `.markOnly` / `.refused`，⛔ 不是 B 案那三个）。
            //   ⚠️ 定位那一层已经把 scope 收到「垫付 × 未结清」，这里**再验一次库里那一行** ——
            //   两处各筛一次是刻意的冗余（同 `IOULedger.buckets` 那条约定），
            //   而且这一次读的是**库里的真值**，不是这一层的筛选条件。
            guard ExpenseClaimLedger.isClaim(row.entryKind), row.settledAt == nil else {
                return .refused(.notAnOpenClaim, [])
            }
            switch ExpenseClaimLedger.settlement(claimed: row.amount, received: received,
                                                 currency: row.currencyCode) {
            case .refused:
                return .refused(.receivedNotApplicable, [])
            case .markOnly:
                // ⭐ `.markOnly` 有**两种成因**，这一层把它们分开（2026-09-12 C 案之前
                //   第二种是 `settlement` 自己的一条 Refusal `notApplicableToRefund`，
                //   并进 `.markOnly` 之后由这里接住 —— ⛔ 别让它们走同一条出路）：
                //   · 实收 = 0：一次**合法**的「报了但一分没给」⇒ 只归档，一行不记
                //     （⛔ 别静默写一行 0 元的账：`save` 的 `amount != 0` 会当场抛）；
                //   · 垫付行本身 ≤ 0（一笔退款被标成了垫付）：「只报回来 30」在那一行上
                //     没有意义 ⇒ **照旧点名拒**，与逐笔那条路上「实收框根本不渲染」同口径。
                // ⚠️ 会红的读者：`WaveFourCoverageTests` B4-05 那组里
                //    `claimShortfallRefusesOnANegativeClaimRow`（⛔ 别摘 —— 2026-09-12 终验
                //    抓到过一次「这条行为从 `settlement` 搬到这里、覆盖归零」）。
                guard row.amount > 0 else { return .refused(.receivedNotApplicable, []) }
                return .ready(SingleEntryPlan(action: .claimShortfall, target: match.preview,
                                              entryID: match.id, currency: row.currencyCode,
                                              received: received, claimRepayment: nil))
            case .repay(let amount):
                return .ready(SingleEntryPlan(action: .claimShortfall, target: match.preview,
                                              entryID: match.id, currency: row.currencyCode,
                                              received: received, claimRepayment: amount))
            }

        case .settleWithRepayment:
            // 上面已经分岔走掉了（编译期穷举要求写这一支）。
            return repaymentPlan(request, utterance: utterance, now: now)
        }
    }

    /// 门 A 的预览（单桶那一支）。
    ///
    /// ⚠️⚠️ 卡上那个「归档 N 笔」**取自 Plan**，⛔ 不取 `bucket.count` ——
    /// 逐字照 `IOUView.requestDoor` 那块碑（「批量那条路与这一页的分桶是两次独立求值，
    /// 印 Plan 的数字，『说改 N 笔 = 真改 N 笔』才成立」）。
    /// ⭐ AW4 ㉓（AW5-F01 · D-6 方案 B）：Plan 数的是**已经在账本里**的那 N 笔（还款那一行此刻还不存在），
    ///   而落库时那一行生来就带结清标记、不进这一批（碑在 `IOUSettleLedger` 文件头「写入顺序」）⇒
    ///   卡上的 N、`archiveUndoTruncated`、回执上的「归档 N 笔」三处数的是同一批行。
    private func repaymentPlan(_ request: EntryEditRequest,
                               utterance: String,
                               now: Date) -> SingleEntryOutcome {
        let buckets = repaymentBuckets()
        switch RepaymentRefRules.resolve(person: request.person,
                                         utterance: utterance, in: buckets) {
        case .refused(let why, let candidates):
            return .refused(why, candidates)
        case .resolved(let bucket):
            guard let amount = IOUSettleLedger.repayment(balance: bucket.balance,
                                                         currency: bucket.currency) else {
                return .refused(.nothingToRepay, [bucket])
            }
            // ⭐ 归档那一半的请求**整条走 `IOUView.settleRequest`**（⛔ 别在这里另造一个：
            //   Plan 与落库必须共用同一条筛选，碑在那块上）。
            let editRequest = IOUView.settleRequest(bucketKey: bucket.bucketKey)
            // ⚠️⚠️ **这一支⛔ 不许说「已经两清了」**：走到这里余额**不为 0**
            //    （上面那道 `repayment != nil` 刚验过），只是那几笔账**已经全部归档**
            //    （用户先按过门 B）。说「两清了」是一句假话 —— 逐字照
            //    `IOUView.confirmDoor` 那块碑上同一条订正（「那句话在它唯一会出现的
            //    场合里是假的」）。
            guard let plan = bulkEditPlan(editRequest), !plan.changesNothing else {
                return .refused(.alreadyFiled, [bucket])
            }
            // ⚠️ 归档会不会伸出这一格 —— 判据逐字照 `IOUView.reachesBeyondBucket`
            //    （圈到的笔数 > 这一桶里还没归档的笔数）。⭐ 这处不对称**必须上卡**：
            //    钱那一半只抵平这一格，归档那一半没有币种维。
            return .ready(SingleEntryPlan(action: .settleWithRepayment,
                                          currency: bucket.currency,
                                          bucket: bucket,
                                          repaymentAmount: amount,
                                          archiveCount: plan.matchedCount,
                                          reachesBeyondBucket:
                                            plan.matchedCount > bucket.unsettledCount,
                                          archiveUndoTruncated: plan.undoTruncated))
        }
    }

    /// 按 id 取一行（⚠️ `fetchLimit = 1`，⛔ 别捞全表再 filter）。
    func transaction(id: UUID) -> Transaction? {
        var descriptor = FetchDescriptor<Transaction>(
            predicate: #Predicate<Transaction> { $0.id == id })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    // MARK: 4.2 落库

    /// ⭐ 把一张 Plan 写下去。
    ///
    /// - Parameter lang: 报销回款那一行 `note` 的语言（写下即冻结 ——
    ///   逐字照 `ExpenseClaimLedger.repaymentNote` 那条「备注是用户数据，
    ///   改语言不该去改写已经存进去的字」）。
    /// - Returns: 流水载荷 + 门 A 那一半的批量凭据（其余四档恒 nil）。
    /// - Throws: `LedgerIntentError` / `ExpenseClaimLedger.Refusal` / `IOUSettleLedger.Refusal`。
    @discardableResult
    func applySingleEntry(_ plan: SingleEntryPlan,
                          lang: String,
                          now: Date = Date()) throws -> (payload: SingleEntryPayload,
                                                         bulk: BulkActionPayload?) {
        guard !SharedModelContainer.shared.isDegraded else {
            throw LedgerIntentError.databaseUnavailable
        }

        switch plan.action {
        case .deleteOne:
            // ⛔ **不许借 `LedgerIntentError.emptyInput`**（那一档的上屏文案是 OCR 那句
            //    「没有检测到文本」）—— 整段理由在 `EntryEditRefusal` 那四档的碑上。
            guard let id = plan.entryID, let row = transaction(id: id) else {
                throw EntryEditRefusal.entryGone
            }
            // ⭐ 凭据必须在删除**之前**取（同 `AssistantActionLog.undoSpec` 那条
            //   「必须在 apply 之前调」）—— 删完再读就只剩一个失效的引用。
            // ⛔ 这一档**刻意不加**「还是卡上那个样子吗」的凭据闸（下面三档都加了）：
            //    它按 id 认账、整行快照进流水、撤销把整行写回来 ——「这中间被手改过」
            //    并不会让删除变成一件别的事，而多一道闸只会把一次合法的删除换成一次误拒。
            //    ⚠️ 写在这里是因为本仓「⛔ 不许留白」那条纪律，⛔ 不是漏了。
            let snapshot = EntryRowSnapshot(row)
            var payload = SingleEntryPayload(action: .deleteOne)
            payload.merchant = row.merchant
            payload.amount = row.amount
            payload.currency = row.currencyCode
            payload.entryID = id.uuidString
            payload.snapshot = snapshot
            // ⭐ B077 N-AA8：删的是一行未结清的借出档 AA 欠账、支出此刻还在 ⇒ 记下（碑在 `liveSplitSourceID`）。
            //   ⚠️ 同上面那份快照：必须在删除**之前**取。
            payload.liveSplitSourceID = try liveSplitSource(ofDeleted: row)
            let approved = Set(plan.splitDebtIDs)
            let debts = try splitDebts(of: id).filter { approved.contains($0.id) && $0.settledAt == nil }
            payload.splitDebts = debts.map(EntryRowSnapshot.init)
            try delete(row, withSplitDebts: debts.map(\.id))
            return (payload, nil)

        case .setAmount:
            guard let id = plan.entryID, let row = transaction(id: id),
                  let value = plan.newAmount else { throw EntryEditRefusal.entryGone }
            // ⚠️⚠️ **凭据：这一笔还是我印在卡上的那个样子吗**（2026-09-02 收账批补）——
            //    判据与撤销那一侧、与门 A 那一支**同一条**（最小单位整数对拍）。
            //    没有它时：用户先说「那笔应该是 4.5」（卡 A），改口再说「应该是 68」（卡 B），
            //    按了卡 B 之后往上滚**再按一次还挂在那儿的卡 A**，库里被静默写回 4.5，
            //    而卡 A 上那个 before（£45.00）此刻已经是假的；同族第二条路径是
            //    「卡停在屏幕上时用户切到账单页把那一笔手改成 £80」。
            //    ⚠️ 币种那一格必须一起验：跨币种比最小单位整数没有意义（GBP 2 位 vs JPY 0 位）。
            //    ⛔ 这道闸与 `LedgerEditSchema.needsNarrowerScope` **不同源、方向也不同**
            //      （那一条挡「改太多」，这一条问「还是那个样子吗」）—— 不许共用判据。
            guard let old = plan.oldAmount, row.currencyCode == plan.currency,
                  MoneyRounding.toMinorUnits(row.amount, code: row.currencyCode)
                    == MoneyRounding.toMinorUnits(old, code: plan.currency) else {
                throw EntryEditRefusal.balanceChanged
            }
            let snapshot = EntryRowSnapshot(row)
            try writeAmount(value, for: row)
            var payload = SingleEntryPayload(action: .setAmount)
            payload.merchant = row.merchant
            payload.amount = row.amount
            payload.currency = row.currencyCode
            payload.entryID = id.uuidString
            payload.snapshot = snapshot
            payload.newAmount = value
            return (payload, nil)

        case .setWarranty:
            guard let id = plan.entryID, let row = transaction(id: id),
                  let until = plan.warrantyAfter else { throw EntryEditRefusal.entryGone }
            // ⚠️ 凭据：**那一格**还是卡上印的那个样子吗（形状同撤销那一侧 `:setWarranty`）。
            //    ⛔ 判据不是 `row.date`：相对档的到期日在**预览那一刻**就算成了一个绝对日期
            //    并印在卡上，锚点后来变了不影响卡上那句承诺；变了就该拦的是**那一格**本身。
            guard row.warrantyUntil == plan.warrantyBefore else {
                throw EntryEditRefusal.balanceChanged
            }
            let before = row.warrantyUntil
            _ = try setWarranty(until: until, for: row)
            var payload = SingleEntryPayload(action: .setWarranty)
            payload.merchant = row.merchant
            payload.amount = row.amount
            payload.currency = row.currencyCode
            payload.entryID = id.uuidString
            payload.warrantyBefore = before
            payload.warrantyAfter = until
            return (payload, nil)

        case .claimShortfall:
            guard let id = plan.entryID, let row = transaction(id: id),
                  let received = plan.received else { throw EntryEditRefusal.entryGone }
            // ⚠️⚠️ 凭据：垫付那一笔还是卡上印的那个金额吗（2026-09-02 收账批补）。
            //    `settleClaim` 拿**活行的** `amount` 重算 ⇒ 卡上说「会记一行回款 £30、
            //    少回来的 £70 留在支出里」，账本里落下的可以是另一个数
            //    —— 而这一档会**往账本加一行钱**。
            //    ⚠️ 凭据取卡上印的那一行（`plan.target?.amount`），⛔ 不取 `plan.received`。
            guard let printed = plan.target?.amount, row.currencyCode == plan.currency,
                  MoneyRounding.toMinorUnits(row.amount, code: row.currencyCode)
                    == MoneyRounding.toMinorUnits(printed, code: plan.currency) else {
                throw EntryEditRefusal.balanceChanged
            }
            // ⭐ 整条转调 C 案唯一那份实现（回款额算术 / 回款那天的日期 / 固定备注 /
            //   `allowDuplicate: true` / `consultsMerchantRules: false` 全在它里面，
            //   ⛔ 这里一行都不重写）。
            let receipt = try settleClaim(row, received: received, now: now, lang: lang)
            var payload = SingleEntryPayload(action: .claimShortfall)
            payload.merchant = row.merchant
            payload.amount = row.amount
            payload.currency = row.currencyCode
            payload.entryID = id.uuidString
            payload.settledAt = receipt.settledAt
            // ⚠️ 两格的名字是**持久化契约**（碑在 `SingleEntryPayload` 上）：
            //    装的是回款那一行与它的金额，⛔ 别照名字读成「差额」。
            payload.shortfallID = receipt.repayment?.id.uuidString
            payload.shortfallAmount = receipt.repaymentAmount
            // ⚠️ 商户 / 币种取**回执**（落库后的快照）—— 撤销时的期望值就是这两格，
            //    ⛔ 别在撤销那一侧从垫付行现取（碑在 `ExpenseClaimLedger.repaymentIsPristine`）。
            payload.repaymentMerchant = receipt.repaymentMerchant
            payload.repaymentCurrency = receipt.repaymentCurrency
            return (payload, nil)

        case .settleWithRepayment:
            guard let snapshot = plan.bucket else { throw EntryEditRefusal.bucketGone }
            // ⚠️⚠️ **余额在这一刻从活桶里重新取**，⛔ 不吃卡上那个快照值 ——
            //    逐字照 `IOUView.confirmDoor`（确认卡停在屏幕上时用户完全可以切出去
            //    用控制中心那颗快捷指令给同一个人记一笔）。
            let descriptor = FetchDescriptor<Transaction>(
                predicate: #Predicate<Transaction> { $0.entryKind != nil })
            let rows = (try? context.fetch(descriptor)) ?? []
            guard let live = IOULedger.buckets(rows).first(where: {
                $0.bucketKey == snapshot.bucketKey && $0.currency == snapshot.currency
            }) else { throw EntryEditRefusal.bucketGone }
            // ⚠️ 两个数在**最小单位整数**上对拍，不等就一个字都不写（同上那块碑）。
            guard MoneyRounding.toMinorUnits(live.balance, code: live.currency)
                    == MoneyRounding.toMinorUnits(snapshot.balance, code: snapshot.currency) else {
                throw EntryEditRefusal.balanceChanged
            }
            let receipt = try settleIOU(door: .moneyBack,
                                        request: IOUView.settleRequest(for: live),
                                        balance: live.balance,
                                        currency: live.currency,
                                        merchant: live.display,
                                        category: IOUSettleLedger.repaymentCategory(live.items),
                                        now: now)
            var payload = SingleEntryPayload(action: .settleWithRepayment)
            payload.merchant = live.display
            payload.amount = receipt.repaymentAmount ?? 0
            payload.currency = live.currency
            payload.repaymentID = receipt.repayment?.id.uuidString
            payload.repaymentAmount = receipt.repaymentAmount
            payload.repaymentMerchant = receipt.repaymentMerchant
            payload.repaymentCurrency = receipt.repaymentCurrency
            payload.stampedAt = receipt.stampedAt
            // ⭐ AW4 ㉓：这一批不含门 A 写下的那一行（生来就结清）⇒ 与卡上那个 N 同一批行（修前回执多印一笔）。
            payload.archivedCount = receipt.plan.matchedCount
            return (payload, receipt.payload)
        }
    }

    /// **只碰金额那一格**的写入。
    ///
    /// ⚠️⚠️ ⛔ **别改成走 `updateTransaction`**：那个方法是「按表单里现在的样子**全量改写**
    /// 这一笔」——它会重算分类（`suggestCategory` 查商户规则表）、按 `FieldEdit` 处理
    /// 档位/账户/次数/单位、并且**无条件重写备注**。一次「那笔应该是 4.5」于是可能
    /// 顺手改掉分类、抹掉备注。⇒ 形状逐字照 `setTaxTag` / `setWarranty`（各只碰一格）。
    /// ⚠️ `createdAt` / `date` **一个都不碰**：`createdAt` 是记账时刻、60 秒幂等守卫
    /// 锚在它上面（同 `applyBulkEdit` 那块碑）；`date` 是账单上印的那个日子。
    private func writeAmount(_ value: Double, for txn: Transaction) throws {
        guard value.isFinite, value != 0, abs(value) < 1e12 else {
            throw LedgerIntentError.invalidAmount
        }
        txn.amount = value
        try saveSingleEntryEdit()
    }

    /// 存 + 自动备份，失败就回滚（形状逐字照 `saveClaimEdit` / `saveIOUSettleEdit`）。
    private func saveSingleEntryEdit() throws {
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
        LedgerAutoBackup.write(context: context)
    }

    // MARK: 4.3 撤销

    /// ⭐ 撤销一次单笔操作。
    ///
    /// ⚠️⚠️ **五档各有一道「这一行还是我写下的那个样子吗」的凭据校验**，
    /// 逐字照 `BulkLedgerEdit.restoreMatches` / `ExpenseClaimLedger.repaymentIsPristine` /
    /// `IOUSettleLedger.repaymentIsPristine` 那条纪律：用户在这中间手动改过它
    /// = 那是他后来的明确表态，⛔ 撤销不许把它覆盖掉。凭据不成立时**整条拒绝、
    /// 一格都不动**（⛔ 不许「撤一半」）。
    ///
    /// - Parameter bulk: 门 A 归档那一半的凭据（其余四档传 nil）。
    /// ⚠️ ⛔ **它刻意没有 `lang` 形参**（`applySingleEntry` 有）：撤销这一侧
    /// 一个字都不写 —— 报销回款那一行的备注是**写下那一刻**冻结的
    /// （`ExpenseClaimLedger.repaymentNote` 那块碑），撤销只是把它删掉。
    func undoSingleEntry(_ payload: SingleEntryPayload,
                         bulk: BulkActionPayload?) throws {
        guard !SharedModelContainer.shared.isDegraded else {
            throw LedgerIntentError.databaseUnavailable
        }
        guard let action = payload.entryAction else { throw EntryEditRefusal.entryGone }

        switch action {
        case .deleteOne:
            guard let snapshot = payload.snapshot else { throw EntryEditRefusal.entryGone }
            // ⭐ B077 N-AA8：先判、再写 ⇒ 拒绝 = 一格都不动（判据单点 `singleRestoreRevivesDeletedSplitSource`，
            //   助手页出撤销卡之前问的是同一支）。
            if try singleRestoreRevivesDeletedSplitSource(payload) {
                throw BulkLedgerRefusal.splitDebtSourceDeleted
            }
            // 导入快照原样恢复，不咨询商户规则、不走 60 秒守卫。
            // restoreDeletedRows 先核对整组 id，再在一次提交中恢复。
            var restored = snapshot
            if restored.id == nil { restored.id = payload.entryUUID ?? UUID() }
            try restoreDeletedRows([restored] + (payload.splitDebts ?? []))

        case .setAmount:
            guard let id = payload.entryUUID, let row = transaction(id: id),
                  let snapshot = payload.snapshot,
                  let landed = payload.newAmount else { throw EntryEditRefusal.entryGone }
            // 凭据：**现在还是我写下的那个数吗**（⛔ 不是「与旧值不同」——
            // 那会把用户在这中间手改成第三个值的那一笔一起冲掉）。
            guard MoneyRounding.toMinorUnits(row.amount, code: row.currencyCode)
                    == MoneyRounding.toMinorUnits(landed, code: row.currencyCode) else {
                throw EntryEditRefusal.balanceChanged
            }
            try writeAmount(snapshot.amount, for: row)

        case .setWarranty:
            guard let id = payload.entryUUID, let row = transaction(id: id) else {
                throw EntryEditRefusal.entryGone
            }
            // 凭据：那一格现在还是我盖下去的那个日子吗。
            guard row.warrantyUntil == payload.warrantyAfter else {
                throw EntryEditRefusal.balanceChanged
            }
            _ = try setWarranty(until: payload.warrantyBefore, for: row)

        case .claimShortfall:
            guard let id = payload.entryUUID, let row = transaction(id: id),
                  let wroteAt = payload.settledAt else { throw EntryEditRefusal.entryGone }
            let repayment = payload.shortfallID.flatMap(UUID.init(uuidString:))
                .flatMap { transaction(id: $0) }
            // ⭐ 整条转调 C 案那一份（凭据校验、⛔ 不许删一半、回款行必须一起删）。
            // ⚠️ 升级前的流水里后两格是 nil ⇒ 那一条整体拒绝、账本一格不动
            //    （碑在 `SingleEntryPayload` 上，裁定：⛔ 不迁移）。
            // ⭐ round2 · aa-remnants 对抗审查修补（NF-6）：那一行此刻已经变回借出、链着的 AA 支出此刻不在 ⇒
            //    `unsettleClaim` 抛 `BulkLedgerRefusal.splitClaimSourceDeleted`、一格不动（助手页出卡前同判：
            //    `singleRestoreRevivesDeletedSplitSource` 的 `.claimShortfall` 支）。
            try unsettleClaim(row, wroteAt: wroteAt,
                              repayment: repayment,
                              repaymentAmount: payload.shortfallAmount,
                              repaymentMerchant: payload.repaymentMerchant,
                              repaymentCurrency: payload.repaymentCurrency)

        case .settleWithRepayment:
            guard let bulk, let stampedAt = payload.stampedAt else {
                throw EntryEditRefusal.bucketGone
            }
            let repayment = payload.repaymentID.flatMap(UUID.init(uuidString:))
                .flatMap { transaction(id: $0) }
            // ⭐ 整条转调门 A 那一份（顺序：先验凭据 → 写回标记 → 删行；
            //   整段失败态裁定在 `IOUSettleLedger` 文件头，⛔ 别在这里重排）。
            try undoIOUSettle(repayment: repayment,
                              repaymentAmount: payload.repaymentAmount,
                              repaymentMerchant: payload.repaymentMerchant,
                              repaymentCurrency: payload.repaymentCurrency,
                              stampedAt: stampedAt,
                              payload: bulk)
        }
    }
}
