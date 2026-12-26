//
//  BulkLedgerEdit.swift
//  finance
//
//  「改」动词的落库层：**批量改分类 / 批量删除**，Plan 预览 → 确认 → 一次事务落库。
//
//  ⭐⭐ **这一整个文件只为一句话存在：说要改 N 笔 = 真的改 N 笔。**
//  判据（哪些账被选中）**只有一份实现**（`bulkWork`）—— 确认卡上那个 N 与真正落库的
//  那 N 笔来自同一次筛选。⛔ 别在任何一侧另写一遍过滤：判据一分家就是
//  「说要改 12 笔、实际改了 9 笔」，而剩下那 3 笔的去向用户永远看不到。
//  这条碑在本仓已经立过三次（`MerchantHistoryPreview` / `CategoryRenamePlan` /
//  `historyRecategorizeCandidates`），这里是第四次，形状逐字相同。
//
//  ⭐ 三维过滤（分类 / 币种 / 商户）转调 `LedgerRowMatcher` —— **查动词用的是同一份**。
//  理由写在那个类型上：「上个月在 Tesco 花了多少」与「上个月所有 Tesco 改成日用」
//  必须是同一批账，两条路各写一份过滤，用户会看到两个对不上的数。
//
//  ⚠️ 写入纪律（与 `renameCategory` / `recategorizeMerchantHistory` 逐条相同）：
//   · 降级容器里 throw `databaseUnavailable` —— 内存容器里改掉的东西一退出就没了，
//     而这一步是当着「不可撤销」说给用户听的；
//   · **一次 `context.save()`** 覆盖整批（⛔ 不逐笔 `delete(_:)`：那是 N 次 save +
//     N 次自动备份，而且中途失败会留下改了一半的账本）；
//   · `save()` 失败 → `rollback()` → 抛错。SwiftData 不自己回滚脏对象，留着它 =
//     @Query 驱动的列表已经显示新状态、下一次任何成功的 save 都会把它冲进库。
//
//  ⚠️ 全表/区间取出后在 Swift 侧过滤（同 `rangeTransactions` 的注释）：商户子串与
//  折叠比较 `#Predicate` 表达不了。这条路径只在用户按下「应用」前后各走一次，
//  ⛔ 不在任何每帧/每击键的路上。
//

import Foundation
import SwiftData
// ⚠️ 只为最后那一节（`LedgerEditExtractor` 的那一次 session）。⛔ 别把 schema / prompt /
//    闸门挪进来 —— 那些在 `LedgerEditSchema.swift`（零 App 依赖，评测台要单独编译它）。
import FoundationModels

/// Refusals for ledger changes use their own copy, rather than the OCR pipeline's empty-input message.
enum BulkLedgerRefusal: Error, Equatable {
    case invalidRequest
    case cannotRestore
    /// 撤销一次结清会把一行 AA 欠账变回未结清，而它分摊的那笔支出（结清那一刻还在）已经删掉了
    /// （B077 N-AA2，2026-10-15；判据在 `bulkRestoreRevivesDeletedSplitSource`）。
    case splitSourceDeleted
    /// 撤销一次**单笔删除**会写回一行未结清的 AA 欠账，而它分摊的那笔支出（删除那一刻还在）已经删掉了
    /// （B077 N-AA8，N-AA2 同一条裁定的兄弟门；aa-closing-r3 2026-10-15 起草、round2 · aa-remnants 2026-10-21 落地；
    /// 判据在 `singleRestoreRevivesDeletedSplitSource`）。
    /// ⚠️ 与上一档分开是因为**话不同**：那一档的行还在账本里（留在已结清），这一档的行已经删掉了（找不回来）。
    case splitDebtSourceDeleted
    /// 撤销一次**批量改档**（`.setKind`）会把一行 AA 欠账改回未结清的借出档，而它分摊的那笔支出（改档那一刻还在）
    /// 已经删掉了（round2 · aa-remnants 2026-10-21 新登记的兄弟门 NF-1；判据与撤销结清那一档同一支
    /// `bulkRestoreRevivesDeletedSplitSource`）。场景：「把博文那笔改成普通消费」→ 删掉那笔支出（删支出只连带删
    /// **借出档**的欠账，改了档的那一行留着）→ 撤销那次改档。
    /// ⚠️ 话又不同：这几行还在账本里、但已经不是欠账了（⛔ 不在已结清里，也⛔ 不是删掉了）。
    case splitKindSourceDeleted
    /// 撤销一次**「已回款」**（`unsettleClaim`：报销账页那条撤销条、助手「只报回来 N」的撤销）会把一行写回**未结清的借出档**，
    /// 而它分摊的那笔 AA 支出已经删掉了（round2 · aa-remnants 审查修补 2026-10-21，NF-6；判据 `claimUndoRevivesDeletedSplitSource`）。
    /// 场景：把 AA 欠账改成垫付 → 删支出（它躲过连带删除）→ 确认回款 → 撤销那次改档（此刻已结清 ⇒ 放行、回到借出档）→ 撤销那次回款。
    /// ⚠️ 话与 `.splitSourceDeleted` 同义、只是单数：撤销「已回款」恒只动一行（那一行还在、留在已结清里）。
    case splitClaimSourceDeleted

    /// 撤销一次批量动作被「源支出已删」挡下时说哪一句（判据单点 `bulkRestoreRevivesDeletedSplitSource`）。
    /// ⚠️ 只有 `.settle` / `.setKind` 两档会走到这里；别的档不会被那道判据挡（它们写不回借出档的未结清）。
    static func splitSourceDeleted(for action: LedgerEditAction?) -> Self {
        action == .setKind ? .splitKindSourceDeleted : .splitSourceDeleted
    }

    /// 撤销一次**单笔**动作被「源支出已删」挡下时说哪一句（判据单点 `singleRestoreRevivesDeletedSplitSource`）。
    /// 单笔删除那一行已经删了（「找不回来了」）；撤销「已回款」那一行还在、留在已结清里（单数那一句，NF-6）。
    static func splitSourceDeleted(forSingle action: EntryEditAction?) -> Self {
        action == .claimShortfall ? .splitClaimSourceDeleted : .splitDebtSourceDeleted
    }

    static func text(_ refusal: Self, lang: String) -> String {
        switch refusal {
        case .invalidRequest:
            return L("无法执行这次批量改动。请检查筛选条件和要修改的内容。",
                     "Couldn’t apply this bulk change. Check the filters and the change you requested.", lang)
        case .cannotRestore:
            return L("这次改动无法撤销，还原凭据已不可用。",
                     "This change can’t be undone because its restore record is no longer usable.", lang)
        case .splitSourceDeleted:
            // ⚠️ 措辞只在这一档上为真：判据只认「结清那一刻支出还在、此刻已经不在」的行（N-AA2），与「结清那一刻还不是欠账、
            //    此刻是、链着的支出此刻不在」的行（组合门 NF-5，审查修补；碑在 `revivesDeletedSplitSource`）
            //    （⛔ 不含结清那一刻就是未结清借出、链接已悬空的行 —— 撤销只是回到那个样子、不拒，碑在 `liveSplitSourceID`）。
            //    ⚠️ 说得不严的角落有两处：① 链接从一开始就悬空（裁定 313）、又被改档 → 结清 → 撤改档的那一行，撤结清落在第二种 ——
            //    那笔支出从来没进过账本，「已经删掉了」不严格；拒绝本身是如实记下的代价（裁定 347）。
            //    ② round2 · aa-remnants 审查修补第二轮（2026-10-21）查出：第一支不看档位，结清时链着那笔支出、却**不是欠账**的那一行
            //    （结清之后才改成垫付 / 普通消费，或结清那一刻就是垫付 / 普通消费、被批量结清一起归档）照样拒 —— 「这几笔欠账」对它说得不严；
            //    拒绝本身是如实记下的代价（裁定 348 补段；单测 `AASplitLinkTests.firstBranchRefuses…` 两条）。
            return L("分出这几笔欠账的那笔支出已经删掉了，它们只能留在已结清里。",
                     "The expense these IOUs were split from has been deleted, so they stay under Settled.", lang)
        case .splitDebtSourceDeleted:
            // ⚠️ 措辞同样只在这一档上为真：判据只认「删除那一刻支出还在、此刻已经不在」的那一行未结清欠账
            //    （删的是已结清的欠账、或删那一刻支出就不在 ⇒ 不拒，碑在 `SingleEntryPayload.liveSplitSourceID`）。
            return L("分出这笔欠账的那笔支出已经删掉了，这笔欠账找不回来了。",
                     "The expense this IOU was split from has been deleted, so the IOU can’t be brought back.", lang)
        case .splitKindSourceDeleted:
            // ⚠️ 措辞只在这一档上为真：判据只认「改档那一刻是未结清的借出、支出还在，此刻支出已经不在」的行（NF-1），
            //    与「改档那一刻是**已结清**的借出、此刻未结清、链着的支出此刻不在」的行（组合门 NF-5 的对称面，审查修补）
            //    （碑在 `BulkRestoreEntry.liveSplitSourceID` 与 `revivesDeletedSplitSource`）。
            return L("分出这几笔欠账的那笔支出已经删掉了，它们不能再改回欠账。",
                     "The expense these IOUs were split from has been deleted, so they can’t be changed back into IOUs.", lang)
        case .splitClaimSourceDeleted:
            // ⚠️ 措辞只在这一档上为真：判据只认「此刻是借出档、链着的 AA 支出此刻不在」的那一行（结清那一刻它是垫付、不是欠账；
            //    碑在 `claimUndoRevivesDeletedSplitSource`）。那一行还在、留在已结清里。
            return L("分出这笔欠账的那笔支出已经删掉了，它只能留在已结清里。",
                     "The expense this IOU was split from has been deleted, so it stays under Settled.", lang)
        }
    }
}

// MARK: - 1. 卡上的东西

/// 确认卡上的一行样本账。
///
/// ⭐⭐ **它不是装饰，是这张卡的安全底座。** 一句「会改 37 笔」用户没有任何办法核对；
/// 而「Tesco Express · £12.40 · 8月3日」他一眼就能认出这是不是他想的那批账。
/// 商户那一格是**自由串 + 子串匹配**（`Tesco` 会连 `Tesco Express`、`Tescos Ltd` 一起收），
/// 模型也完全可能挑错一段真的在原话里的字 —— 那种错**只有用户看得见**，
/// 而删除档不可撤销。⛔ 别为了「卡片短一点」把样本行删掉。
///
/// ⚠️ 值类型而不是 `Transaction`：卡片挂在对话流里时原对象可能已经被删掉
/// （同 `LedgerQueryEntry` / `ReviewRow` 的理由）。
struct BulkSampleRow: Equatable, Sendable, Identifiable {
    let id: UUID
    let date: Date
    let merchant: String
    let category: String
    let currency: String
    let amount: Double

    init(id: UUID = UUID(), date: Date, merchant: String, category: String,
         currency: String, amount: Double) {
        self.id = id
        self.date = date
        self.merchant = merchant
        self.category = category
        self.currency = currency
        self.amount = amount
    }
}

/// 规模与截断的几条上限。**每一条都写着理由**，改它之前先读理由。
enum BulkEditLimits {

    /// 超过这个数就在卡上加一句醒目提示。
    ///
    /// ⭐ **裁定（2026-08-18 R-E）：500，且只提示、⛔ 不封顶。**
    /// · 为什么要提示：一次命中三位数的批量，多半是筛选条件比用户以为的宽
    ///   （`Tesco` 子串把 `Tesco`/`Tesco Express`/`Tescos` 一起收了，或者时段落成了
    ///   「全部时间」）。这一句提示是让人**停下来看一眼样本行**的唯一触发器。
    /// · 为什么不封顶：「删掉所有账」「把去年的餐饮全归到日用」都是**合法**请求，
    ///   一个做不到大批量的批量功能等于没有。封顶还会造出「说改 800 笔、实际改 500 笔」
    ///   —— 那正是本文件第一段碑禁止的东西。
    /// · 500 的来源：本仓 20k 笔账本上全表 fetch ≈305ms（`rangeTransactions` 实测），
    ///   500 笔是「一屏样本 + 一次事务」都还从容、而用户又肯定不是随手一说的量级。
    static let safetyCap = 500

    /// 逐笔旧分类进操作流水的条数上限（超出 = 这一条不给撤销按钮，卡上提前说明）。
    ///
    /// ⭐ **裁定：200。** 流水存在 `UserDefaults`（`AssistantActionLog`，上限 20 条记录）。
    /// 一条还原记录 ≈ 商户 + 金额 + 币种 + 日期 + 旧分类 ≈ 100 字节 JSON；
    /// 200 × 100B × 20 条 ≈ 400KB —— 已经是偏好域该有的上限的边缘。
    /// ⛔ 别为了「撤销更全」把它抬到 1000：那是 2MB 进 `UserDefaults`，
    /// 而 `AssistantActionLog` 那块碑写着「它是回执墙不是审计日志」。
    /// ⚠️ **超出时不给半份撤销** —— 撤一半比不撤更难解释（见 `BulkActionPayload.truncated`）。
    static let undoCap = 200

    /// 卡上印几行样本。3 = 「看得出是哪批账」与「别把对话流撑成一页表格」之间的取值。
    static let sampleCount = 3

    /// 卡上点名几家商户（商户维会把好几家店收进来 —— 拉丁店名按整词：「Tesco」照旧收进「Tesco Express」；中日韩店名按子串 ——
    /// 这是唯一能看见误伤的地方。⭐ AW3 ⑱ 之前批量写入也是子串：「Waterstones」把「NotWaterstones」也收进来过，碑在 `LedgerRowMatcher`）。
    static let merchantCap = 5
}

// MARK: - 2. 两份 Plan（预览与落库共用）

/// 一次批量操作的**全部后果**。⛔ 确认卡上的数与真正落库的数共用这一份。
struct BulkEditPlan: Equatable, Sendable {
    /// 这次筛选本身（⭐ 落库时**原样再跑一遍**，判据只有一份）。
    let request: LedgerEditRequest
    var approvedEntryIDs: [UUID]? = nil
    var splitDebtCount: Int = 0
    /// 落地分类**库里的拼写**（大小写折叠命中的那一个）。`delete` 档为 nil。
    let targetCategory: String?
    /// 命中条数 —— 卡上那个 N，也是落库真的会动的行数。
    let matchedCount: Int
    /// 前几笔（`BulkEditLimits.sampleCount`）。
    let samples: [BulkSampleRow]
    /// 命中里出现过的商户名（去重、保序、截断到 `merchantCap`）。
    let merchants: [String]
    /// 商户名是不是被截断了（卡上要说「还有 N 家」）。
    let merchantOverflow: Int
    /// 超过规模上限 —— 卡上加醒目提示。
    let exceedsSafetyCap: Bool
    /// 这次能记进流水、因而能撤销的条数。`delete` 档恒为 0。
    let undoableCount: Int
    /// 命中条数超过 `undoCap`，撤销整个给不了（卡上**提前**说明）。
    let undoTruncated: Bool
    /// 命中里**最早**那一笔的日期（`matchedCount == 0` 时为 nil）。
    /// ⭐ 它只服务全表档那句跨度话（见 `isWholeLedger`）——⛔ 别拿它当筛选证据：
    ///    普通档的证据是样本行（那三行印的是商户/金额/日期）。
    let earliest: Date?
    /// 命中里**最晚**那一笔的日期。
    let latest: Date?

    /// 一个字节都不会写。调用点据此说「没有匹配的账」，⛔ 不做一次静默空操作。
    var changesNothing: Bool { matchedCount == 0 }

    /// ⭐⭐ **全表档**（2026-09-01 波 1 · B1-01，蓝图 §3 表里那条「最高优先」）。
    ///
    /// ## 它挡的是什么
    ///
    /// 今天一句「清空账本」走得通：`everythingMarkers` 里就有这四个字，
    /// 于是 `isExplicitlyEverything` 为真、`unsupported` 的零筛选咽喉放行、
    /// `.delete` 恒 `canUndo == false`、而**全 App 没有一个「删除全部」按钮**
    /// （蓝图 §1 那条「AI 已超出用户界面的动作」，实数 1 条，就是它）。
    /// ⇒ 缺陷不在「它做得到」，在于**「删 3 笔 Tesco」与「删全部」是同一句话、
    /// 同一张卡、同一颗按钮**：卡上印三行样本 + 一句「删掉 N 笔账」，
    /// 而那三行对 5000 笔来说是**伪证据** —— 用户核对的是三行，按下去的是全本账。
    ///
    /// ## 判据（逐字照蓝图）
    ///
    /// `!isReversible(action) && !hasScope` —— **两个布尔都在手边**，⛔ 不新增任何状态。
    /// ⚠️ 它与 `isExplicitlyEverything` 是**两件事**：后者是「用户说了『所有账』吗」
    /// （`unsupported` 的放行条件），这里问的是「这一次到底圈了多宽」。
    /// 走到这里时两者必然同真（零筛选维而没说「所有账」= 早就被咽喉拒了），
    /// ⛔ 但别因此把判据写成 `isExplicitlyEverything`：那会让将来任何一条新的
    /// 「零筛选维放行档」默默绕过这道护栏。
    ///
    /// ## ⚠️ 保留还是禁掉（本轮裁定，写下来免得再推一次）
    ///
    /// **保留 + 硬护栏**（蓝图 §5.B 选项甲）。三条理由：
    /// ① 撤掉一条**今天走得通**的路是一次功能删除，而用户 2026-09-01 的方针逐字是
    ///    「AI 拥有这个 App 里的每一个功能的接口和操作权利」—— 实装批不该对它做减法；
    /// ② 蓝图已经把甲/乙两条摆给用户看过并标了甲为推荐，照推荐落地是执行，不是越权；
    /// ③ 真正的缺陷是**可见性**（两句话同一颗按钮），而护栏修的正是它；
    ///    禁掉只是把可见性问题换成一次误拒，J4 的反向不对称仍然在
    ///    （那条账该由**给用户补一个手动入口**来收，⛔ 不是用一次拒绝假装收敛）。
    var isWholeLedger: Bool {
        !TransactionManager.isReversible(request.action) && !request.hasScope
    }

    /// ⭐⭐ **全表档里「真的是整本账」的那一半**（2026-09-01 波 1 · B1-01 收尾修）。
    ///
    /// ⚠️⚠️ `isWholeLedger` **只保证「零筛选维」，⛔ 不保证「全部时间」** —— 本机实跑
    /// （`LedgerEditRules.resolve`，零模型）：
    ///   ·「上个月所有的账都删掉」→ `action=delete period=lastPeriod hasScope=false everything=true`
    ///   ·「delete all my entries from last month」→ 同上
    ///   ·「把去年所有账都删了」→ `period=lastYear`；「把今年所有的账都删掉」→ `period=thisYear`
    /// 机制在 `LedgerEditRules.resolve`：`LedgerQueryRules.periodPrior` 排在
    /// 「说了『所有账』就当 `.allTime`」那个兜底**之前**，而 `periodMarkers` 里
    /// `.lastPeriod` / `.lastYear` / `.thisYear` 又都排在 `.allTime` 前面
    /// ⇒ 「零筛选维 + 点了名的时段」这一档**确定可达**。
    /// 而 `bulkCandidates` 是用 `LedgerPeriodResolver.range(request.period)` 夹住行的 ——
    /// 真删的只有那一段。
    ///
    /// ⇒ 卡标题 / 打字确认 alert 标题 / 跨度行**三个读者必须问同一个问题**，
    ///   ⛔ 别各写一份 `period == .allTime`：这一条护栏此前就是因为
    ///   「跟上纪律的只有跨度行那一处」而在卡的第一行印假话
    ///   （标题「删掉账本里全部 30 笔账」＋ 跨度行「这是上个月的全部 30 笔账」，同一张卡打架）。
    /// ⛔ **别把 `isWholeLedger` 收紧成含这一条**：那会让「上个月所有的账都删掉」掉回
    ///   三行样本卡，而三行样本对一整段时间的几百笔账正是伪证据 —— 判据不变，改的是话。
    var coversEntireLedger: Bool { isWholeLedger && request.period == .allTime }

    /// 要不要问第二次。⭐ 判据是**不可撤销**（同 `CapabilityReversibility.confirmTwice`）：
    /// 删除恒二次确认；改分类只在撤销给不了（超过 `undoCap`）时才升级。
    /// ⚠️ 全表档**再升一档**（打字确认），那一档由 `isWholeLedger` 单独判 ——
    /// ⛔ 别把两者合并成一个三值枚举：这一格今天还有第二个读者（`bulkConfirmTitle`）。
    var needsSecondConfirmation: Bool {
        !TransactionManager.isReversible(request.action) || undoTruncated
    }
}

/// 撤销一次批量改分类的**预览**。⭐ 撤销走同一张确认卡（`AssistantActionLog` 那块碑）。
struct BulkRestorePlan: Equatable, Sendable {
    /// 流水里记着多少笔。
    let recordedCount: Int
    /// 此刻**真的还找得回来**的有多少笔（账被删掉/又被改过 → 找不回）。
    let matchedCount: Int
    let samples: [BulkSampleRow]

    var changesNothing: Bool { matchedCount == 0 }
    /// 记的和找到的对不上 —— 卡上必须如实说，⛔ 别假装全都撤回来了。
    var isPartial: Bool { matchedCount < recordedCount }
}

// MARK: - 3. 流水里的还原凭据

/// 一次批量操作在操作流水里的载荷。
///
/// ⚠️ **为什么不存 `PersistentIdentifier`**（裁定，2026-08-18 R-E）：它进 JSON 是一段
/// 带 store UUID 的长串（单条 200+ 字节，200 条就把 `UserDefaults` 撑到不像话），
/// 而且**导入一份备份 / 重建容器之后它整批失效**（`importSnapshot` 是可达路径）——
/// 那时撤销会静默找回 0 笔。改用「商户 + 金额 + 币种 + 日期」这四格反查：
/// 短、稳定、跨容器有效，代价是四格完全相同的两笔账（同店同额同日同币）会被
/// 一起还原成同一个旧分类。那种账**本来就在同一批里**，且撤销卡会印出
/// 「记了 N 笔 / 找回 M 笔」让人看见差额，⛔ 不静默。
struct BulkRestoreEntry: Codable, Equatable, Sendable {
    let merchant: String
    let amount: Double
    let currency: String
    let date: Date
    /// **旧**分类（要还原回去的那个）。
    let category: String
    // MARK: R-M0 三格旧值（2026-08-18）
    //
    // ⚠️⚠️ **全部 Optional 且带默认值**：旧版本写下的流水 JSON 里没有这三格，
    //    `Codable` 的合成解码遇到缺 key 会**整份失败** —— 而那等于把用户的
    //    全部撤销历史一起弄丢（同 `BulkActionPayload.action` 存串不存枚举那块碑）。
    //    给默认值之后，旧记录解出来就是「这一次没动过这三格」，正是它的真值。
    // ⚠️ 三格都是**旧值**（要还原回去的那个），⛔ 不是新值。

    /// 旧的资金流动档（`Transaction.entryKind` 原样那一格）。nil = 那时候是普通消费。
    var entryKind: String? = nil
    /// 旧的结清时刻。nil = 那时候还没结清。
    var settledAt: Date? = nil
    /// 旧的储值账户名。nil = 那时候不属于任何卡。
    var accountName: String? = nil
    // MARK: 波 3 两格旧值（2026-09-02 · B3-02 / B3-03）
    //
    // ⚠️ 同上：**Optional + 默认 nil** —— 旧版本写下的流水 JSON 里没有这两格，
    //    缺 key 会让整份解码失败，把用户全部撤销历史一起弄丢。
    // ⭐⭐ **存的是那个「串」而不是一个布尔**：库里两格的语义位置分别留给了
    //    「分组名」与「税年」，还原写回一个布尔就会把 `trip-lisbon` 抹成 `shared`。
    //    ⇒ 撤销写回的是**原样那个串**（碑在 `LedgerEditAction.setSplit`）。

    /// 旧的共享标（`Transaction.splitTag` 原样那一格）。nil = 那时候不共享。
    var splitTag: String? = nil
    /// 旧的税务标（`Transaction.taxTag` 原样那一格）。nil = 那时候与税务无关。
    var taxTag: String? = nil
    /// ⭐ 这一次到底动了哪一格 —— **撤销时只写回它说的那一格**。
    ///
    /// ⛔ 不能靠「三格里哪个非 nil」推：一次 `.setAccount(nil)`（把账从卡上摘掉）的
    /// 旧值恰恰是「有卡名」，而一次 `.setKind` 的旧账户名也可能非 nil ——
    /// 不记下动过哪一格，撤销就会把一笔账的三格一起改回去，其中两格用户从没动过。
    ///
    /// ⚠️⚠️ **它必须是 Optional，而不是「非 Optional + 默认值」**（2026-08-18 实跑抓到的）：
    /// Swift 合成的 `init(from:)` **不会**拿属性的默认值去兜一个缺席的 key ——
    /// 只有 Optional 那一档才走 `decodeIfPresent`。写成 `var touched: String = "…"`
    /// 时，旧版本写下的流水（没有这一格）会让**整份 JSON 解码失败**，
    /// 于是用户的全部撤销历史一起消失。⛔ 别把它改回非 Optional。
    /// ⚠️ 读它一律走 `touchedAction`（nil = 那是 R-M0 之前的记录 = 一次改分类）。
    var touched: String?
    /// ⭐ B077 N-AA2（2026-10-15）：这一行链着的 AA 支出 id —— **只在 `.settle` 档（2026-10-21 起加 `.setKind`，
    /// 见本段末那条）、且动手那一刻那笔支出还在账本里时**才记（同上面几格的 Optional 纪律：旧流水缺这一格照样解得回来）。
    /// 撤销结清时，这一行要变回未结清、而这笔支出此刻已经不在 ⇒ 整条拒绝（`splitSourceDeleted`）——
    /// 用户 2026-10-01 那句「支出没了欠账不能留」不许从撤销这扇门绕回来。
    /// ⚠️ 为什么只记「那一刻还在」的：链接从一开始就悬空的欠账（守卫上按「就用刚才那笔，留着欠账」认下的那几行，
    ///    裁定 313 的代价句）撤销结清只是回到用户自己选过的原状，⛔ 不拒；旧流水（没有这一格）同样不拒（照旧写回）。
    /// ⭐ round2 · aa-remnants（2026-10-21，NF-1）：**`.setKind` 档同样记**（同一个判据：这一行链着的支出改档那一刻还在）——
    ///    撤销改档会把一行改回未结清的借出档，而删支出时只连带删借出档的欠账（`splitDebts(of:)`），改了档的那一行
    ///    留在账本里、躲过了那一刀 ⇒ 撤销时支出已经不在就整条拒绝（`splitKindSourceDeleted`）。
    ///    ⚠️ 两档都记**所有**链着活支出的行；撤销时只有「会写回未结清借出档」的那几行才算（判据 `revivesDeletedSplitSource`）。
    var liveSplitSourceID: UUID? = nil
    /// ⭐ B077 N-AA12-c：这一条凭据**是哪一行**（`Transaction.id`）—— `.settle` / `.setKind` 两档**每一行**都记
    /// （不只 AA 欠账；同上面几格的 Optional 纪律：旧流水缺这一格照样解得回来）。aa-closing-r3（2026-10-15）起草、
    /// round2 · aa-remnants（2026-10-21）落地并扩到 `.setKind`（NF-1 那一档同样要判「这一行是不是链着已删支出的欠账」）。
    /// 撤销时有这一格的凭据**只认那一行**（`restoreMatches`；四格内容照旧也要对得上）。
    /// ⚠️ 为什么要它：四格（商户 / 金额 / 币种 / 秒）配对认不出「同人同额同币同秒」的两行 —— 一行 AA 欠账 D 与一行
    ///   手记欠账 P 并存时，P 那条凭据（它没有 `liveSplitSourceID`）可以认走 D，于是那道判据看的是 P 的凭据、
    ///   写的却是 D：D 变回未结清、链着一笔已删的支出（审查最小反例；读者 `AAUndoOrphanReaderTests` 的随机面在基线
    ///   de24bd9e 上 20000 次里有命中，数在 `docs/validation/release-followup-2026-10-11/round2-2026-10-18/aa-remnants/readers/`）。
    ///   ⛔ 只给带 `liveSplitSourceID` 的凭据加身份不够：P 那条没有身份的凭据照样能认走 D（跨两次结清那一例）。
    /// ⚠️ 为什么用 `Transaction.id` 而不是 `PersistentIdentifier`：后者导入备份 / 重建容器后整批失效（本类型头上那块碑）；
    ///   `id` 是行自己存着的那一格，导入保留原 id（`importSnapshot`）、「撤销删除」按原 id 写回（`restoreDeletedRows`）。
    /// ⚠️ 只在这两档记：别的四档没有「撤销会把一行写回未结清借出档」这件事，配对照旧按内容（本类型头上那块碑的代价不变）。
    /// ⚠️ 体积：流水那一层 JSON（ISO8601）每条凭据多 **47 字节**（一条带 `liveSplitSourceID` 的 `.settle` 凭据 207 → 254 字节；
    ///   200 条的一份凭据实编 51068 字节 —— round2 · aa-remnants 临时探针实量，`docs/validation/release-followup-2026-10-11/
    ///   round2-2026-10-18/aa-remnants/readers/unit-after-402/run.log` 那行 `ZZPROBE rowID-json`）。
    ///   流水 20 条全是 200 笔的结清 / 改档这一最坏情形，偏好域多约 188KB（200 × 47 × 20，按实量那一条推）——
    ///   叠在 `BulkEditLimits.undoCap` 那段 400KB 估算之上。
    var rowID: UUID? = nil

    /// 这一条撤销要写回哪一格。**nil 折成 `.recategorize`** —— R-M0 之前的流水里
    /// 只可能有改分类那一种可撤销动作，那正是它的真值。
    var touchedAction: LedgerEditAction {
        touched.flatMap(LedgerEditAction.init(rawValue:)) ?? .recategorize
    }
}

struct BulkActionPayload: Codable, Equatable, Sendable {
    /// `LedgerEditAction.rawValue`。⚠️ 存串不存枚举（同 `UndoSpec.key` 那块碑：
    /// 旧版本写下的日志里可能有这一版已经改名的 case，那时该做的是这一条不给撤销按钮，
    /// ⛔ 不是让整份 JSON 解码失败、把用户全部历史一起弄丢）。
    let action: String
    let matchedCount: Int
    /// 落地分类（`recategorize` 档）。撤销时用它反查「现在还归在这一类」的行。
    let target: String?
    /// 逐笔旧分类。**空 = 这一条不给撤销**（删除档 / 超过 `undoCap`）。
    let restore: [BulkRestoreEntry]
    /// 条数超了、整批不给撤销。
    let truncated: Bool

    // MARK: R-M0 两格落地值（2026-08-18）
    //
    // ⚠️ **带默认值**（同 `BulkRestoreEntry` 那三格）：旧版本写下的流水里没有它们，
    //    缺 key 会让整份 JSON 解码失败、把用户全部撤销历史一起弄丢。
    // ⭐ 它们与 `target`（落地分类）是同一个角色：**撤销时反查「现在还是我写下的那个值吗」**。
    //    ⛔ 没有它们的话，撤销只能判「现在与旧值不同」—— 那会把用户在这中间
    //    **手动改成第三个值**的那几笔一起冲掉，而那几笔是他后来的明确表态。

    /// `.setKind` 的落地档（`LedgerEntryKind` 的 rawValue）。
    /// ⚠️ nil 且 `action == setKind` ⇒ 落地是**普通消费**（库里那一格被清空了），
    /// ⛔ 不是「这一格没写」——两者由 `action` 分辨。
    var targetKind: String? = nil
    /// `.setAccount` 的落地账户名。⚠️ nil 且 `action == setAccount` ⇒ **清空**。
    var targetAccount: String? = nil
    /// `.setSplit` 的落地方向（波 3 · B3-02）。⚠️ 与上面两格同一条 Optional 纪律。
    var targetSplit: Bool? = nil
    /// `.setTaxTag` 的落地方向（波 3 · B3-03）。同上。
    var targetTaxTag: Bool? = nil

    var editAction: LedgerEditAction? { LedgerEditAction(rawValue: action) }

    /// 这一条给不给撤销按钮。
    ///
    /// ⚠️ `target != nil` 那道条件**只对 `recategorize` 成立**：三个新档的落地值
    /// 完全可以是 nil（改成普通消费 / 把账从卡上摘掉），拿分类那一格的判据去卡它们，
    /// 结果是「撤销按钮永远不出现」而卡上什么都不说。
    var canUndo: Bool {
        guard !restore.isEmpty, !truncated, let editAction else { return false }
        switch editAction {
        case .recategorize:                     return target != nil
        case .setKind, .settle, .setAccount:    return true
        // ⭐ 波 3 两档：逐笔旧串进 `BulkRestoreEntry` ⇒ 撤得回来（与上面三档同一档）。
        case .setSplit, .setTaxTag:             return true
        case .delete:                           return false
        }
    }
}

// MARK: - 4. 选取 / 预览 / 落库

extension TransactionManager {

    /// 一次批量要动的那批账 —— **判据的唯一实现**。预览与落库各取所需。
    ///
    /// 三条判据，缺一不可：
    /// ① **时段** → `LedgerPeriodResolver.range`（9 档词表的唯一解析器，与查动词同一份）；
    /// ② **三维过滤** → `LedgerRowMatcher`（与查动词同一份）；
    /// ③ **`recategorize` 档跳过「已经就是目标分类」的行** —— 这一条就是幂等的全部实现：
    ///    同一个 Plan 应用两次，第二次筛出来是空数组，于是连 `context.save()` 都不会发
    ///    （同 `CategoryRenamePlan.changesNothing` 那条不变量）。
    ///
    /// ⚠️ 排序按 `date` 倒序：样本行要印**最近的几笔**（用户对上周的账有印象，对去年的没有）。
    private func bulkCandidates(_ request: LedgerEditRequest,
                                landing: String?,
                                now: Date,
                                calendar: Calendar,
                                startDay: Int) -> [Transaction] {
        let range = LedgerPeriodResolver.range(request.period, now: now,
                                               calendar: calendar, startDay: startDay)
        let rows = rangeTransactions(from: range?.start ?? .distantPast,
                                     to: range?.end ?? .distantFuture)
        let matcher = LedgerRowMatcher(category: request.category,
                                       currency: nil,
                                       merchant: request.merchant,
                                       // ⭐ R-M0 两个新筛选维度（⛔ 目标值不在这里，
                                       //    见 `LedgerEditRequest.hasScope` 那段碑）。
                                       kind: request.kind,
                                       settleState: nil,
                                       account: request.account,
                                       // ⭐ B3-04 筛选维「一张卡都没归」。
                                       accountIsEmpty: request.accountIsEmpty,
                                       // ⭐ W3 金额两维（判据 `abs(金额)` 在 matcher 里）。
                                       amountAbove: request.amountAbove,
                                       amountBelow: request.amountBelow,
                                       // ⭐ AW3 ⑱（AW4-F01）：批量写入的商户维按整词（拉丁字母名；中日韩照旧子串）——
                                       //   「Waterstones」⛔ 再圈到「NotWaterstones」。查动词那一侧照旧子串（碑在 `LedgerRowMatcher` 类型头）。
                                       merchantWholeWord: true)
        var out = rows.filter { txn in
            guard matcher.matches(merchant: txn.merchant, category: txn.category,
                                  currency: txn.currencyCode,
                                  amount: txn.amount,
                                  entryKind: txn.entryKind,
                                  settledAt: txn.settledAt,
                                  accountName: txn.accountName) else { return false }
            // ③ 幂等：**已经是目标状态的行不算「会被改的账」**。
            //    ⭐ 这一条就是幂等的全部实现：同一个 Plan 应用两次，第二次筛出来是空数组，
            //    于是连 `context.save()` 都不会发（同 `CategoryRenamePlan.changesNothing`）。
            //    ⚠️ 五档各答一次，⛔ 别只答 `recategorize` 那一档。
            switch request.action {
            case .recategorize:
                if let landing, txn.category == landing { return false }
            case .setKind:
                // 已经是那一档了。⚠️ 判据走 `LedgerKindBridge`（一档对两档）——
                //    ⛔ 别写 `txn.entryKind == target.rawValue`。
                if let target = request.targetKind, target.matches(stored: txn.entryKind) {
                    return false
                }
            case .settle:
                // 已经结清的不再动。⭐ 这同时保住了**结清时刻**：重跑一次不会把
                //    一批账的 `settledAt` 全冲成「刚才」。
                if txn.settledAt != nil { return false }
            case .setAccount:
                let current = txn.accountName.map { LedgerKindFootprint.foldKey($0) }
                if request.clearsAccount {
                    if current == nil { return false }
                } else if let target = request.targetAccount,
                          current == LedgerKindFootprint.foldKey(target) {
                    return false
                }
            // ⭐⭐ **波 3 两档的「值比较闸」**（B3-02 / B3-03）——⚠️ 它同时是那条
            //   「带着未来分组名的行 ⛔ 不许被布尔抹掉」的**唯一**实现（逐字照表单
            //   `commitEdit` 里那道值比较）。判据在**筛选**这一层而不是 apply 这一层，
            //   理由是「说要改 N 笔 = 真的改 N 笔」：放在 apply 那边会让卡上的 N
            //   把不会变的行也算进去。
            //   · **标上**：库里那一格**非空就跳过** —— 一行已经带着 `trip-lisbon`
            //     的账本来就在共享里，把它冲成 `shared` 是**改掉了用户的分组名**；
            //   · **取消**：只摘得掉**契约值那一种写法**（`sharedSplitTag` /
            //     `taxRelevantTag`），别的串一律跳过、原样保住。
            //     ⛔ 别写成「非空就清掉」：那正是这条纪律要挡的那一刀。
            case .setSplit:
                guard let target = request.targetSplit else { return false }
                if target {
                    if txn.splitTag != nil { return false }
                } else {
                    if txn.splitTag != Transaction.sharedSplitTag { return false }
                }
            case .setTaxTag:
                guard let target = request.targetTaxTag else { return false }
                if target {
                    if txn.taxTag != nil { return false }
                } else {
                    if txn.taxTag != Transaction.taxRelevantTag { return false }
                }
            case .delete:
                break
            }
            return true
        }
        out.sort {
            EntryRefRules.previewPrecedes(date: $0.date, createdAt: $0.createdAt, id: $0.id,
                                         otherDate: $1.date, otherCreatedAt: $1.createdAt,
                                         otherID: $1.id)
        }
        return out
    }

    /// 批量操作的**预览** —— ⛔ 纯查询，绝不写库（同 `categoryRenamePlan`）。
    ///
    /// - Returns: nil = 这次请求本身就立不住（`recategorize` 但目标分类不存在 /
    ///   是哨兵）。调用点据此给一句明确的话，⛔ 别当成「0 笔」。
    func bulkEditPlan(_ request: LedgerEditRequest,
                      now: Date = Date(),
                      calendar: Calendar = .current,
                      startDay: Int = MonthPeriod.current) -> BulkEditPlan? {
        // ⭐ ROOT-A2-01 的落库侧闸：动作只来自模型（原话没有动作证据）的请求，预览与落库都立不住。
        //   解析侧已在 `LedgerEditRules.unsupported` 拒（`.actionNotStated`）；这一行让管理层不依赖调用方记得先查。
        //   ⚠️ 排在全表档那道闸之前：`applyBulkEdit` 先算 plan，这里返回 nil ⇒ 一律 `.invalidRequest`、零写入。
        if request.hasUnstatedAction { return nil }
        // ⭐ R-M0 三档的「这次请求本身立不立得住」（与下面 `recategorize` 那道同构）。
        //    ⛔ 返回 nil 不是「0 笔」：调用点据此给一句明确的话。
        switch request.action {
        case .setKind:    if request.targetKind == nil { return nil }
        case .setAccount: if request.targetAccount == nil && !request.clearsAccount { return nil }
        // ⭐ 波 3 两档：说不出方向就立不住（与 `.setKind` 逐字同构）。
        case .setSplit:   if request.targetSplit == nil { return nil }
        case .setTaxTag:  if request.targetTaxTag == nil { return nil }
        case .settle, .recategorize, .delete: break
        }

        var landing: String?
        if request.action == .recategorize {
            guard let target = request.targetCategory else { return nil }
            // 折叠大小写：沿用库里已有的拼写，⛔ 别让批量制造出 "Food"/"food" 并存行。
            let canonical = canonicalCategoryName(target)
            // ⚠️ 这道 guard 挡的是空/纯空格与哨兵：把一批账「改成未分类」是
            //    `categoryDelete` 那条路的事，这里的目标必须是一个真分类
            //    （否则 `ensureCategoryExists` 的静默 guard 会让分类词表和账对不上）。
            guard Self.isMeaningfulCategory(canonical) else { return nil }
            landing = canonical
        }

        var victims = bulkCandidates(request, landing: landing, now: now,
                                     calendar: calendar, startDay: startDay)
        var debtCount = 0
        if request.action == .delete {
            do {
                let sources = Set(victims.map(\.id))
                victims = try bulkDeletionRows(victims)
                debtCount = victims.filter { row in
                    row.splitSourceID.map { sources.contains($0) } ?? false
                }.count
            } catch { return nil }
        }

        return makeBulkPlan(request, landing: landing, victims: victims, debtCount: debtCount)
    }

    private func makeBulkPlan(_ request: LedgerEditRequest, landing: String?,
                              victims: [Transaction], debtCount: Int) -> BulkEditPlan {
        var seen = Set<String>()
        var merchants: [String] = []
        for txn in victims where seen.insert(txn.merchant).inserted {
            merchants.append(txn.merchant)
        }
        let shown = Array(merchants.prefix(BulkEditLimits.merchantCap))

        // ⭐ 「这一次撤销得回来吗」的判据：**动作可撤销 且 条数在流水上限内**。
        //    ⛔ 别写成 `action != .delete`：那会让将来任何一个不可撤销的新动作
        //    默认拿到一个它给不出的承诺。
        let undoable = (Self.isReversible(request.action) && victims.count <= BulkEditLimits.undoCap)
            ? victims.count : 0

        return BulkEditPlan(
            request: request,
            approvedEntryIDs: victims.map(\.id),
            splitDebtCount: debtCount,
            targetCategory: landing,
            matchedCount: victims.count,
            samples: victims.prefix(BulkEditLimits.sampleCount).map {
                BulkSampleRow(date: $0.date, merchant: $0.merchant, category: $0.category,
                              currency: $0.currencyCode, amount: $0.amount)
            },
            merchants: shown,
            merchantOverflow: max(0, merchants.count - shown.count),
            exceedsSafetyCap: victims.count > BulkEditLimits.safetyCap,
            undoableCount: undoable,
            undoTruncated: Self.isReversible(request.action)
                && victims.count > BulkEditLimits.undoCap,
            // ⭐ 跨度（2026-09-01 B1-01）。⚠️ `victims` 已经按日期**倒序**排过
            //    （上面那句 `out.sort`），所以 last = 最早、first = 最晚 ——
            //    ⛔ 别为这两格再遍历一次，也⛔ 别改成 `.min()/.max()`：
            //    那会让「排序是判据」这件事多出一个可以各自漂移的副本。
            earliest: victims.last?.date,
            latest: victims.first?.date)
    }

    /// 同一份判据服务预览与落库：随支出删除的欠账只取未结清行。
    /// 当基础筛选也命中关联欠账时，仍遵守已结清行保留的决定。
    private func bulkDeletionRows(_ base: [Transaction]) throws -> [Transaction] {
        let sources = Set(base.map(\.id))
        var rows = base.filter { row in
            !(row.entryKind == LedgerEntryKind.loanOut.rawValue && row.settledAt != nil
                && (row.splitSourceID.map { sources.contains($0) } ?? false))
        }
        rows.append(contentsOf: try splitDebtCompanions(of: rows))
        rows.sort {
            EntryRefRules.previewPrecedes(date: $0.date, createdAt: $0.createdAt, id: $0.id,
                                         otherDate: $1.date, otherCreatedAt: $1.createdAt,
                                         otherID: $1.id)
        }
        return rows
    }

    /// 这一档动作**撤销得回来吗**（R-M0）。⭐ 判据只有这一处。
    ///
    /// ⚠️ 穷举 `switch`（⛔ 别写 `default`）：加一个动作而不回答「它撤不撤得回来」，
    /// 编译期就红 —— 而那正是 `BulkEditPlan.needsSecondConfirmation`
    /// （不可撤销恒二次确认）唯一的输入。
    static func isReversible(_ action: LedgerEditAction) -> Bool {
        switch action {
        case .recategorize, .setKind, .settle, .setAccount,
             .setSplit, .setTaxTag:                         return true
        case .delete:                                       return false
        }
    }

    /// 真正落库。返回**如实的**结果：plan（这一次筛出来的，与预览同一份判据）
    /// 加上要进流水的还原凭据。
    ///
    /// ⚠️ 返回的 plan 是**落库那一刻**重新筛的，可能与用户看到的那张卡差几笔
    /// （中间他在别处删了一笔账）。这是对的：回执必须说真正发生的事
    /// （同 `renameCategory` 返回 `work.plan` 的语义）。
    ///
    /// - Parameter wholeLedgerConfirmed: **全表档的落库侧闸**（2026-09-01 波 1 · B1-01 收尾修）。
    ///   ⚠️⚠️ 在此之前 `isWholeLedger` 的**唯一读者**是 `SmartSettingsView.bulkCard` 那颗按钮 ——
    ///   也就是说这道护栏的强度完全等于「以后没人再加第二个 `.delete` 调用点」这条口头约定，
    ///   而 App Intent / 快捷指令那条链路正是本仓已经有的第二类入口。
    ///   ⇒ 判据与护栏现在住**同一层**：默认 `false`，全表档当场抛
    ///   `LedgerIntentError.wholeLedgerNotConfirmed`。
    ///   ⭐ 它**不是**摆设：全 App 只有那张**打字确认** alert 的破坏钮传 `true`
    ///   （`SmartSettingsView` 的 `wholeLedgerConfirm` 那一支），普通删除与结清那两条路
    ///   一律走默认值 —— 传 `true` 的地方少一个字都会红。
    /// - Parameter confirmedPlan: 用户在卡上看过的那份预览（`bulkEditPlan` 的产物，原样递回来）。
    ///   ⭐⭐ **删除档必传**（2026-10-15 B077 N-AA1）：`.delete` 不带它、带了却是别的请求的预览、
    ///   或预览里没有 id 名单 ⇒ 当场抛 `BulkLedgerRefusal.invalidRequest`，**一行都不删**。
    ///   删除集合 = 落库这一刻重筛的结果 ∩ 预览里的 id ⇒「说删 N 笔、真删 ≤ N 笔」在落库层成立，
    ///   ⛔ 不再靠「每个调用点都记得传」这条口头约定（同上面 `wholeLedgerConfirmed` 那块碑的形状）。
    ///   其余动作照旧可不传（传了也不读）。
    @discardableResult
    func applyBulkEdit(_ request: LedgerEditRequest,
                       now: Date = Date(),
                       calendar: Calendar = .current,
                       startDay: Int = MonthPeriod.current,
                       wholeLedgerConfirmed: Bool = false,
                       confirmedPlan: BulkEditPlan? = nil)
    throws -> (plan: BulkEditPlan, payload: BulkActionPayload) {
        // 降级容器：改掉的东西一退出就没了，而这一步是当着「不可撤销」说给用户听的。
        guard !SharedModelContainer.shared.isDegraded else {
            throw LedgerIntentError.databaseUnavailable
        }
        guard let plan = bulkEditPlan(request, now: now, calendar: calendar, startDay: startDay) else {
            throw BulkLedgerRefusal.invalidRequest
        }
        // ⭐ 全表档的落库侧闸（见上面那段 `wholeLedgerConfirmed` 的碑）。
        //   ⚠️ 判在 **plan** 上而不是 request 上：`isWholeLedger` 是 plan 的判据，
        //   两处各算一遍就是「一个判据两个副本」。
        guard !plan.isWholeLedger || wholeLedgerConfirmed else {
            throw LedgerIntentError.wholeLedgerNotConfirmed
        }
        // ⭐ 删除档的预览闸（见上面 `confirmedPlan` 那块碑）。判在任何重筛 / 写入之前 ⇒ 拒绝 = 零写入。
        //   ⚠️ 排在全表档那道闸**后面**：全表档没带打字确认时仍报它自己那句（`wholeLedgerNotConfirmed`）。
        var approvedDeletion: Set<UUID>?
        if request.action == .delete {
            guard let confirmed = confirmedPlan, confirmed.request == request,
                  let approved = confirmed.approvedEntryIDs else {
                throw BulkLedgerRefusal.invalidRequest
            }
            approvedDeletion = Set(approved)
        }
        var victims = bulkCandidates(request, landing: plan.targetCategory, now: now,
                                     calendar: calendar, startDay: startDay)
        if let approvedDeletion {
            victims = try bulkDeletionRows(victims).filter { approvedDeletion.contains($0.id) }
        }

        let actualPlan: BulkEditPlan
        if request.action == .delete {
            let sources = Set(victims.map(\.id))
            let debtCount = victims.filter { row in
                row.splitSourceID.map { sources.contains($0) } ?? false
            }.count
            actualPlan = makeBulkPlan(request, landing: plan.targetCategory, victims: victims, debtCount: debtCount)
        } else {
            actualPlan = plan
        }

        // 一笔都没命中 = **什么都不做**，连 save 和自动备份都不发（不变量④ 幂等）。
        guard !victims.isEmpty else {
            return (actualPlan, BulkActionPayload(action: request.action.rawValue,
                                            matchedCount: 0, target: plan.targetCategory,
                                            restore: [], truncated: false))
        }

        // ⭐ 还原凭据必须在**改之前**抓（改完就只剩新分类了）——
        //    与 `AssistantActionLog.undoSpec` 那条「必须在 apply 之前调」同一条纪律。
        var restore: [BulkRestoreEntry] = []
        let wantsUndo = (Self.isReversible(request.action) && victims.count <= BulkEditLimits.undoCap)
        if wantsUndo {
            // ⭐ B077 N-AA2：`.settle` 档顺手记下「结清这一刻还在账本里」的 AA 支出（碑在 `liveSplitSourceID`）；
            //   round2 · aa-remnants NF-1：`.setKind` 档同样记（撤销改档也会写回未结清的借出档）。
            //   身份（`rowID`）同这两档（碑在那一格）。
            let guardsRevival = request.action == .settle || request.action == .setKind
            let liveSources = try guardsRevival ? liveSplitSources(of: victims) : []
            restore = victims.map {
                // ⚠️ **四格旧值一次全抓**（分类 + R-M0 三格）：抓哪一格不看动作，
                //    但**写回**只写 `touched` 说的那一格（碑在 `BulkRestoreEntry.touched`）。
                //    多抓两格的成本是几十字节，少抓一格的成本是撤不回来。
                BulkRestoreEntry(merchant: $0.merchant, amount: $0.amount,
                                 currency: $0.currencyCode, date: $0.date, category: $0.category,
                                 entryKind: $0.entryKind, settledAt: $0.settledAt,
                                 accountName: $0.accountName,
                                 // ⭐ 波 3 两格（原样那两个串，⛔ 不是布尔 —— 碑在那两格上）。
                                 splitTag: $0.splitTag, taxTag: $0.taxTag,
                                 touched: request.action.rawValue,
                                 liveSplitSourceID: $0.splitSourceID.flatMap { liveSources.contains($0) ? $0 : nil },
                                 // ⭐ B077 N-AA12-c：`.settle` / `.setKind` 两档每一行记身份（碑在 `rowID`）。
                                 rowID: guardsRevival ? $0.id : nil)
            }
        }

        switch request.action {
        case .recategorize:
            guard let landing = plan.targetCategory else { throw BulkLedgerRefusal.invalidRequest }
            // 分类行必须在（否则这批账会归进一个词表里没有的名字）。
            // ⚠️ 走**对外唯一入口** `createCategory`：已存在时返回 nil 且**一个字节不写**
            //    （天然幂等），所以这一句在正常路径上不发 save。
            //    ⛔ 别去找 `ensureCategoryExists` —— 它是 private，是别的写入路径的内部件。
            //    ⚠️ 顺序在改写**之前**：它自己带一次 save，夹在改写中间会把半批脏数据冲进库。
            _ = try createCategory(named: landing)
            // ⛔ **只碰 `category` 这一格**：`createdAt` 是记账时刻、60 秒幂等守卫锚在它上面
            //    （同 `recategorizeMerchantHistory` 那块碑）。
            for txn in victims { txn.category = landing }

        // ⭐ R-M0 三档。⛔ **每一档只碰它自己那一格** —— `createdAt` 是记账时刻、
        //    60 秒幂等守卫锚在它上面（同上面那条碑）。
        case .setKind:
            guard let target = request.targetKind else { throw BulkLedgerRefusal.invalidRequest }
            // 翻译走 `LedgerKindBridge`（`.plain` → nil，`.loan` → loanOut）。
            let raw = target.storedWriteValue
            for txn in victims { txn.entryKind = raw }

        case .settle:
            // ⚠️ **一次动作一个时刻**：整批写同一个 `now`，⛔ 别逐笔 `Date()` ——
            //    「跟老王的账结清了」是**一件事**，让同一批账的结清时刻差几微秒，
            //    只会让将来任何一次按时刻分组的读法看到一堆假的分组。
            // ⚠️⚠️ **⛔ 这一支永远只写这一格，报销行也不例外**（2026-09-12 复核）：
            //    逐笔那条路（`TransactionManager.settleClaim`，C 案）会顺带记一行回款，
            //    而这一档**刻意不做**那件事 —— 三条理由在 `LedgerEditAction.settle` 上。
            //    ⇒ 批量「结清」对垫付行 = **只归档**，垫出去的钱留在支出里
            //    （同门 B「算了」的含义）。确认卡上那句「一分钱不动」因此是实话。
            for txn in victims { txn.settledAt = now }

        case .setAccount:
            // nil = 清空（「这几笔不属于健身卡」）。归一化照 `LedgerEntryKind.normalized`
            // 那条唯一归一（trim + 空串折 nil），⛔ 别让批量制造出一张名字带尾空格的卡。
            let landing = request.clearsAccount
                ? nil : LedgerEntryKind.normalized(request.targetAccount)
            for txn in victims { txn.accountName = landing }

        // ⭐ 波 3 两档。⛔ 每一档只碰它自己那一格（同上面那条碑）。
        //   ⚠️ 落地写的是**契约值**（`Transaction.sharedSplitTag` / `taxRelevantTag`）——
        //   全 App 只有这两个常量说得出那两个串该长什么样。
        //   ⚠️ 「哪些行会被写到」已经由上面那道值比较闸筛过：走到这里的行**一定会变**。
        case .setSplit:
            guard let target = request.targetSplit else { throw BulkLedgerRefusal.invalidRequest }
            for txn in victims { txn.splitTag = target ? Transaction.sharedSplitTag : nil }

        case .setTaxTag:
            guard let target = request.targetTaxTag else { throw BulkLedgerRefusal.invalidRequest }
            for txn in victims { txn.taxTag = target ? Transaction.taxRelevantTag : nil }

        case .delete:
            for txn in victims { context.delete(txn) }
        }

        do {
            // ⚠️ `try` 而不是 `try?`：存不下去却回一份「改了 37 笔」就是假回执。
            try context.save()
        } catch {
            // 存不下去就把内存里的改动一起退掉 —— SwiftData 的 `save()` 失败不自己回滚，
            // 而 @Query 驱动的列表已经显示新状态，下一次任何成功的 save 都会把它冲进库。
            context.rollback()
            throw error
        }
        LedgerAutoBackup.write(context: context)

        let payload = BulkActionPayload(
            action: request.action.rawValue,
            matchedCount: victims.count,
            target: plan.targetCategory,
            restore: restore,
            truncated: Self.isReversible(request.action)
                && victims.count > BulkEditLimits.undoCap,
            targetKind: request.targetKind?.storedWriteValue,
            targetAccount: request.clearsAccount
                ? nil : LedgerEntryKind.normalized(request.targetAccount),
            targetSplit: request.targetSplit,
            targetTaxTag: request.targetTaxTag)
        return (actualPlan, payload)
    }

    // MARK: 撤销（走同一张确认卡）

    /// 撤销一次批量改分类的**预览**。⛔ 纯查询。
    ///
    /// 反查判据：**当前分类 == 落地分类** 且四格（商户/金额/币种/日期）都对得上。
    /// ⚠️ 「当前分类 == 落地分类」这一条不能省：用户可能在撤销之前又手动把其中几笔
    /// 改成了别的分类 —— 那几笔是他后来的明确表态，⛔ 撤销不许把它们一起冲掉。
    func bulkRestorePlan(_ payload: BulkActionPayload) -> BulkRestorePlan? {
        guard payload.canUndo else { return nil }
        let hits = restoreMatches(payload)
        let ordered = hits.sorted {
            $0.txn.date != $1.txn.date ? $0.txn.date > $1.txn.date : $0.txn.createdAt > $1.txn.createdAt
        }
        return BulkRestorePlan(
            recordedCount: payload.restore.count,
            matchedCount: ordered.count,
            samples: ordered.prefix(BulkEditLimits.sampleCount).map {
                BulkSampleRow(date: $0.txn.date, merchant: $0.txn.merchant,
                              // ⚠️ 样本行印的是**要还原回去的那个分类** —— `.setKind` 那几档
                              //    分类没动过，所以印的就是它现在的分类，两种情形逐字同形。
                              category: $0.entry.category, currency: $0.txn.currencyCode,
                              amount: $0.txn.amount)
            })
    }

    /// 逐笔写回旧值。返回**真的写回去**的条数（与预览同一份判据）。
    @discardableResult
    func applyBulkRestore(_ payload: BulkActionPayload) throws -> BulkRestorePlan {
        guard !SharedModelContainer.shared.isDegraded else {
            throw LedgerIntentError.databaseUnavailable
        }
        guard let plan = bulkRestorePlan(payload), let action = payload.editAction else {
            throw BulkLedgerRefusal.cannotRestore
        }
        guard plan.matchedCount > 0 else { return plan }

        let hits = restoreMatches(payload)
        // ⚠️ 穷举 `switch`（⛔ 别写 `default`）：加一个可撤销动作而不写它的还原路径，
        //    编译期就红 —— 而漏掉的表现是「撤销按钮点了没反应」，最难被发现的一种。
        switch action {
        case .recategorize:
            // 旧分类可能在这中间被删掉了（`categoryDelete` 是可达路径）—— 写回一个
            // 词表里不存在的分类等于让那几笔账挂在一个选择器里找不到的名字上。
            // ⚠️ 先建表再改写（`createCategory` 自带 save，⛔ 别夹在改写中间）；
            //    已存在时它零写入，所以正常路径上这一圈一次 save 都不发。
            // ⚠️ 排序只为**确定性**：`Set` 的遍历顺序不稳，而这里会真的写库。
            //
            // ⭐⭐ **哨兵必须跳过**（2026-08-19 W2 实跑打出来的一条真缺陷，⛔ 别去掉这道 where）：
            //   `Uncategorized` 是交易行上**合法**的分类值，却**刻意不进分类表**
            //   （`createCategory` 对它抛 `emptyInput`，`ensureCategoryExists` 有同款守卫）。
            //   没有这道 where 时，只要这一批里有一笔账的旧分类是「未分类」，
            //   整个 `applyBulkRestore` 当场抛错、**一笔都撤不回来** ——
            //   而「把一批未分类的账归到某个分类」恰恰是这条路最常见的用法，
            //   也就是说撤销按钮在最常见的那一档上是坏的。
            //   ⚠️ 跳过它是**对的**而不是将就：那几笔账的 `category` 照样被写回
            //   `"Uncategorized"`（下面那一行），只是不往分类表里塞一个哨兵。
            for name in Set(hits.map(\.entry.category)).sorted()
            where TransactionManager.isMeaningfulCategory(name) {
                _ = try createCategory(named: name)
            }
            for hit in hits { hit.txn.category = hit.entry.category }
        case .setKind:
            // ⭐ round2 · aa-remnants NF-1：先判、再写 ⇒ 拒绝 = 一格都不动（同下面结清那一档）。
            if try revivesDeletedSplitSource(hits, action: action) {
                throw BulkLedgerRefusal.splitSourceDeleted(for: action)
            }
            for hit in hits { hit.txn.entryKind = hit.entry.entryKind }
        case .settle:
            // ⭐ B077 N-AA2：先判、再写 ⇒ 拒绝 = 一格都不动（与「凭据不成立整条拒绝」同形）。
            if try revivesDeletedSplitSource(hits, action: action) {
                throw BulkLedgerRefusal.splitSourceDeleted(for: action)
            }
            for hit in hits { hit.txn.settledAt = hit.entry.settledAt }
        case .setAccount:
            for hit in hits { hit.txn.accountName = hit.entry.accountName }
        // ⭐ 波 3 两档：写回**原样那个串**（⛔ 不是布尔）—— 一行原来带着 `trip-lisbon`
        //   的账撤销之后必须还是 `trip-lisbon`。
        case .setSplit:
            for hit in hits { hit.txn.splitTag = hit.entry.splitTag }
        case .setTaxTag:
            for hit in hits { hit.txn.taxTag = hit.entry.taxTag }
        case .delete:
            // `canUndo` 已经挡住了（删除不可撤销）。走到这里只可能是流水被人改过。
            throw BulkLedgerRefusal.cannotRestore
        }

        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
        LedgerAutoBackup.write(context: context)
        return plan
    }

    /// ⭐ B077 N-AA2（2026-10-15，推荐默认「拒绝」；用户可一句话翻成「连带删掉」或「照旧写回」）：
    /// 撤销这一次结清，会不会把一行 AA 欠账**变回未结清、而它分摊的那笔支出已经删掉了**。
    ///
    /// 判据：要写回 `settledAt == nil` 的那几行里，有一行记着 `liveSplitSourceID`（结清那一刻支出还在）
    /// 而此刻那笔支出已不在账本里。⚠️ 与 `applyBulkRestore` **同一份判据**（它在写之前就调这一支），
    /// 助手页出撤销卡之前也问它 —— ⛔ 别在调用点另写一遍。
    /// 场景：门 B「算了」把欠账收进已结清 → 删掉那笔支出（结清行按裁定 314 保留）→ 撤销结清。
    /// 改前那一下写出一行未结清欠账、链着一笔已经不存在的支出（`aa-closing/review.md` O2）。
    /// ⭐ round2 · aa-remnants（2026-10-21，NF-1）：`.setKind` 档问同一个问题 —— 撤销改档会不会把一行
    ///   改回**未结清的借出档**、而它链着的支出（改档那一刻还在）已经删掉了。拒绝时说哪一句走
    ///   `BulkLedgerRefusal.splitSourceDeleted(for:)`（两档话不同）。
    /// ⭐ 同日对抗审查修补（NF-5 组合门）：凭据**没记**活支出的那几行也问 —— 动手那一刻它不是一行未结清借出、撤销之后会是、
    ///   链着的支出此刻不在 ⇒ 同样拒（几次动作交错之后的那条路，判据在 `revivesDeletedSplitSource` 的第二支）。
    func bulkRestoreRevivesDeletedSplitSource(_ payload: BulkActionPayload) throws -> Bool {
        guard payload.canUndo, let action = payload.editAction,
              action == .settle || action == .setKind else { return false }
        return try revivesDeletedSplitSource(restoreMatches(payload), action: action)
    }

    /// ⭐ B077 N-AA8（N-AA2 那条裁定的兄弟门，同形修法；aa-closing-r3 2026-10-15 起草、round2 · aa-remnants 2026-10-21 落地）：
    /// 撤销一次**助手单笔删除**，会不会把一行 AA 欠账**写回成未结清、而它分摊的那笔支出已经删掉了**。
    ///
    /// 判据：凭据记着 `liveSplitSourceID`（删的那一行是未结清的 AA 欠账、删那一刻支出还在 —— 记在
    /// `applySingleEntry(.deleteOne)`，取值走下面 `liveSplitSource(ofDeleted:)`）而此刻那笔支出已不在账本里。
    /// ⚠️ 与 `undoSingleEntry` 落库那一步**同一份判据**（它在写之前就调这一支），助手页出撤销卡之前也问它 ——
    /// ⛔ 别在调用点另写一遍。场景：「把博文那笔欠账删了」→ 删掉那笔支出 → 撤销那次单笔删除。
    /// 改前那一下按原身份写回一行未结清欠账、链着一笔已经不存在的支出（读者 `AAUndoOrphanReaderTests`
    /// 在基线 de24bd9e 上红，日志在 `docs/validation/release-followup-2026-10-11/round2-2026-10-18/aa-remnants/readers/`）。
    /// ⭐ 同日对抗审查修补（NF-6）：助手「只报回来 N」（`.claimShortfall`）的撤销问同一个问题，判据单点
    ///   `claimUndoRevivesDeletedSplitSource`（落库那一步 `unsettleClaim` 用的是同一支）。⚠️ 只在凭据成立
    ///   （结清时刻还是那一下写的）时才算 —— 凭据不成立时那一下本来就会被 `unsettleClaim` 以那一档拒，⛔ 别抢着说「支出删了」。
    ///   拒绝时说哪一句走 `BulkLedgerRefusal.splitSourceDeleted(forSingle:)`。
    func singleRestoreRevivesDeletedSplitSource(_ payload: SingleEntryPayload) throws -> Bool {
        switch payload.entryAction {
        case .deleteOne:
            guard let source = payload.liveSplitSourceID else { return false }
            return try !splitSourceExists(source)
        case .claimShortfall:
            guard let id = payload.entryUUID, let wroteAt = payload.settledAt, let row = transaction(id: id),
                  ExpenseClaimLedger.settleCredentialIsValid(currentSettledAt: row.settledAt, wroteAt: wroteAt) else {
                return false
            }
            return try claimUndoRevivesDeletedSplitSource(row)
        case .setAmount, .setWarranty, .settleWithRepayment, nil:
            // 门 A 的归档那一半走批量那一支（`bulkRestoreRevivesDeletedSplitSource`）；另两档不碰档位与结清。
            return false
        }
    }

    /// ⭐ round2 · aa-remnants 对抗审查修补（2026-10-21，NF-6「报销那一扇门」）：撤销一次「已回款」（`unsettleClaim`：
    /// 报销账页那条撤销条、助手「只报回来 N」的撤销）会不会把这一行写成**未结清的借出档、链着一笔此刻不在的 AA 支出**。
    ///
    /// 判据：这一行**此刻**是借出档、链着一笔 AA 支出（⛔ 不是它自己）、而那笔支出此刻不在账本里。
    /// 结清那一刻它一定是垫付（`settleClaim` 只收垫付行）、不是欠账 ⇒ 撤销之后的「未结清欠账、支出已删」是一个从来没有过的状态
    /// ⇒ 不需要凭据里记任何东西（与 N-AA2 / N-AA8 不同，那两档要记「动手那一刻支出还在」才分得出悬空链接）。
    /// 场景：把 AA 欠账改成垫付 → 删支出（只连带删借出档，它躲过了）→ 确认回款 → 撤销那次改档（此刻已结清 ⇒ 放行、回到借出档）
    /// → 撤销那次回款。改前 `unsettleClaim` 只验「结清时刻与回款行没被动过」、不看这一行此刻的档位 ⇒ 写回一行未结清借出、
    /// 链着已删支出（读者 `AAUndoOrphanReaderTests.claimSettleUndoNeverRevivesAnOrphan` 在基线与 3236c0c2 上红）。
    /// ⚠️ 与 `unsettleClaim` 落库那一步**同一份判据**（它在写之前就调这一支），助手页出撤销卡之前也问它 —— ⛔ 别在调用点另写一遍。
    /// ⚠️ 报销账页那条撤销条⛔ 不在 `body` 里问它（那是一次 fetch，同 `IOUView.undoCredentialIsValid` 那条纪律）：
    ///   按下去被拒 ⇒ 收走撤销条 + 说这一句（`ExpenseClaimView.undo`，逐字照 `IOUView.undoDoor`）。
    func claimUndoRevivesDeletedSplitSource(_ claim: Transaction) throws -> Bool {
        guard claim.entryKind == LedgerEntryKind.loanOut.rawValue else { return false }
        return try splitSourceIsGone(of: claim)
    }

    /// 单笔删除那一侧要记的那一格（只读）：这一行是**未结清的借出档** AA 欠账、而它分摊的那笔支出**此刻还在** ⇒
    /// 那笔支出的 id；否则 nil（已结清的欠账写回去还是已结清，与裁定 314「结清行保留」同一个状态；删那一刻支出就不在
    /// = 悬空链接，撤销只是回到用户删之前的原状 —— 两档都⛔ 不拒，同 `BulkRestoreEntry.liveSplitSourceID` 那条边界）。
    /// ⚠️ 借出档那一条是 aa-remnants 补的：一行改过档（不再是欠账）却还链着支出的行，写回去也不是一行欠账，⛔ 不拒。
    func liveSplitSource(ofDeleted row: Transaction) throws -> UUID? {
        guard row.settledAt == nil, row.entryKind == LedgerEntryKind.loanOut.rawValue,
              let source = row.splitSourceID, source != row.id else { return nil }
        return try splitSourceExists(source) ? source : nil
    }

    /// 撤销这一批会不会写回「一行未结清的借出档欠账、链着一笔此刻已删的支出」，而动手那一刻它不是这个样子。
    /// · `.settle`：写回 `settledAt == nil` 的那几行（N-AA2）；
    /// · `.setKind`：写回借出档、而它此刻未结清的那几行（NF-1；改档不碰 `settledAt`，看的是此刻那一格）。
    /// 别的档写不回这一态 ⇒ 恒 false。两支：
    /// ① 凭据记着活支出（动手那一刻支出还在）⇒ 此刻不在就拒（N-AA2 / NF-1 原判据，逐字不动；`.settle` 那一支不看档位 ——
    ///    结清那一刻的、此刻的都不看 —— 比「撤销之后是孤儿」宽，只会多拒：审查修补第二轮在交错模型里数到的 43 次多拒全是
    ///    「写回去不是借出档」的行（结清之后才改成垫付 / 普通消费 30、结清那一刻就是 13），拒得正当 0（审查第二轮交错模型 20000 次里
    ///    「改前写回且无孤儿、改后拒」的结清档全部 43 次，在 iPhone 18 Pro · iOS 27.0 上逐次重放、按凭据的行身份看被拒那一下每一行此刻的档位：
    ///    `docs/validation/release-followup-2026-10-11/round2-2026-10-18/aa-remnants/readers/review2-fix-classify-402/classification.tsv`）；
    ///    如实记的代价在裁定 348 补段，单测 `AASplitLinkTests.firstBranchRefuses…` 两条钉着。⛔ 收窄 = 拒绝→写入方向，先补会红的读者）。
    /// ② ⭐ round2 · aa-remnants 对抗审查修补（2026-10-21，NF-5 组合门）：凭据**没记**活支出（动手那一刻链接已经悬空，或旧流水）
    ///    —— 动手那一刻它**不是**一行未结清借出（凭据里的旧档位 / 旧结清说的）、撤销之后**会是**（只写回凭据说的那一格，
    ///    另一格取此刻的值）、而它链着的支出此刻不在 ⇒ 同样拒：撤销会造出一个那一刻之前从没有过的状态。
    ///    审查最小反例：改档（支出还在）→ 删支出（改了档的那一行躲过连带删除）→ 结清（支出已不在，凭据不记）→ 撤改档
    ///    （此刻已结清 ⇒ ① 放行、回到借出档）→ 撤结清 ⇒ 改前写回一行未结清借出、链着已删支出（基线两种撤销顺序都出，
    ///    3236c0c2 先撤改档那一序出；读者 `AAUndoOrphanReaderTests` ⑥–⑨）。`.setKind` 的对称面：改档那一刻是一行**已结清**的借出、
    ///    之后被撤回款改回未结清 → 撤改档。
    ///    「动手那一刻链接就悬空 ⇒ 不拒」那条边界只对那一刻**本来就是**未结清借出的行成立（撤销只是回到那个样子）。
    ///    ⚠️ 代价（如实钉在 `AASplitLinkTests.compositeDoorBoundaries`）：凭据分不出「链接从一开始就悬空」（裁定 313）与「后来支出被删」——
    ///    一行从一开始就悬空的欠账被改档、结清、撤改档之后，撤结清也拒（哪怕连撤两次本来能回到它最初那个样子）；只往少写那边站。
    private func revivesDeletedSplitSource(_ hits: [(txn: Transaction, entry: BulkRestoreEntry)],
                                           action: LedgerEditAction) throws -> Bool {
        let loanOut = LedgerEntryKind.loanOut.rawValue
        for hit in hits {
            // 撤销之后这一行的档位与结清：只写回凭据说的那一格，另一格是此刻的值。
            let kindAfter: String?
            let settledAfter: Date?
            switch action {
            case .settle:
                kindAfter = hit.txn.entryKind
                settledAfter = hit.entry.settledAt
            case .setKind:
                kindAfter = hit.entry.entryKind
                settledAfter = hit.txn.settledAt
            case .recategorize, .setAccount, .setSplit, .setTaxTag, .delete:
                continue
            }
            if let source = hit.entry.liveSplitSourceID {
                // ①
                let revivesOpenIOU: Bool
                if action == .settle {
                    revivesOpenIOU = hit.entry.settledAt == nil
                } else {
                    revivesOpenIOU = kindAfter == loanOut && settledAfter == nil
                }
                if revivesOpenIOU, try !splitSourceExists(source) { return true }
            } else {
                // ②
                let wasOpenIOU = hit.entry.entryKind == loanOut && hit.entry.settledAt == nil
                if !wasOpenIOU, kindAfter == loanOut, settledAfter == nil, try splitSourceIsGone(of: hit.txn) { return true }
            }
        }
        return false
    }

    /// 这一行链着一笔 AA 支出（⛔ 不是它自己）、而那笔支出此刻不在账本里（只读）。
    /// ⚠️ `splitSourceID` 只在落库那一刻写（`Transaction.init`），之后没有任何写入路改它 ⇒ 撤销时读到的就是动手那一刻那一格。
    private func splitSourceIsGone(of row: Transaction) throws -> Bool {
        guard let source = row.splitSourceID, source != row.id else { return false }
        return try !splitSourceExists(source)
    }

    /// 这一批行链着的 AA 支出里，**此刻还在账本里**的那几个 id（只读）。
    private func liveSplitSources(of rows: [Transaction]) throws -> Set<UUID> {
        var live = Set<UUID>()
        for source in Set(rows.compactMap(\.splitSourceID)) {
            if try splitSourceExists(source) { live.insert(source) }
        }
        return live
    }

    /// ⚠️ 读失败就抛（⛔ 不折成「不在」也不折成「在」：两种折法各自把一次读错变成一次误拒或一次放行）。
    private func splitSourceExists(_ id: UUID) throws -> Bool {
        try context.fetchCount(FetchDescriptor<Transaction>(predicate: #Predicate { $0.id == id })) > 0
    }

    /// 还原凭据 → 库里那几行。**预览与写回共用这一份**（⛔ 别在任何一侧另写一遍）。
    ///
    /// ⚠️ 一条凭据最多认领一行：四格完全相同的两笔账并存时，两条凭据各认一行，
    /// ⛔ 不会有一行被写两次或一行被两条凭据抢。
    /// ⚠️⚠️ 但「各认一行」**不保证认的是自己那一行**（四格相同就分不出谁是谁）—— `.settle` / `.setKind` 两档因此加了身份
    /// （`BulkRestoreEntry.rowID`，B077 N-AA12-c；`.setKind` 是 aa-remnants NF-1 加的）：撤销要判「这一行是不是链着已删支出的
    /// AA 欠账」，认错行 = 判据看的是一条凭据、写的是另一行。别的四档认错行的代价仍是本类型头上那块碑记下的那一条
    /// （四格相同的两笔可能各拿到对方的旧值），没有「复活一行孤儿欠账」这一档 ⇒ 照旧按四格认。
    ///
    /// ⚠️⚠️ **日期比的是「同一秒」，⛔ 不是 `==`**（2026-08-18 R-E 模拟器实跑抓到的）：
    /// 凭据经 `AssistantActionLog` 存进 `UserDefaults`，那一层的
    /// `JSONEncoder.dateEncodingStrategy = .iso8601` **把亚秒精度截掉**，
    /// 而库里的 `Transaction.date` 带亚秒。逐字节相等于是永远不成立 ——
    /// 现象是撤销卡当场说「那批账已经不在原来的分类里了」，而它们明明就在。
    /// ⭐ 单测**没抓到**这一条：它拿的是内存里的 payload，从没过 JSON 那一趟。
    /// 会红的读者补在 `BulkOperationTests.undoSurvivesTheActionLogRoundTrip`。
    /// ⛔ 别把容差调小到亚秒：那正是被截掉的那一段。1 秒不会误认 —— 同商户同额同币
    /// 同一秒的两笔账连 `save` 的 60 秒幂等守卫都过不去。
    private static let restoreDateTolerance: TimeInterval = 1
    private func restoreMatches(_ payload: BulkActionPayload)
    -> [(txn: Transaction, entry: BulkRestoreEntry)] {
        let entries = payload.restore
        guard !entries.isEmpty, let action = payload.editAction else { return [] }
        let dates = entries.map(\.date)
        guard let lower = dates.min(), let upper = dates.max() else { return [] }
        // 区间谓词压在数据库侧。两端各放宽一个容差 —— 否则被截掉亚秒的下界会把
        // 「库里那一笔（下界 + 0.4 秒）」正好排除在外。
        let rows = rangeTransactions(from: lower.addingTimeInterval(-Self.restoreDateTolerance),
                                     to: upper.addingTimeInterval(Self.restoreDateTolerance))

        // ⭐⭐ 「这一行**现在还是我写下的那个值**吗」——五档各一条，判据只有这一处。
        //    ⚠️ 这一条不能省：用户可能在撤销之前又手动把其中几笔改成了别的值 ——
        //    那几笔是他后来的明确表态，⛔ 撤销不许把它们一起冲掉。
        let stillLanded: (Transaction) -> Bool = { txn in
            switch action {
            case .recategorize: return payload.target.map { txn.category == $0 } ?? false
            case .setKind:      return txn.entryKind == payload.targetKind
            case .settle:       return txn.settledAt != nil
            case .setAccount:
                guard let landing = payload.targetAccount else { return txn.accountName == nil }
                return txn.accountName.map {
                    LedgerKindFootprint.foldKey($0) == LedgerKindFootprint.foldKey(landing)
                } ?? false
            // ⭐ 波 3 两档：「这一行现在还是我写下的那个值吗」——
            //   标上过 ⇒ 现在应当正是**契约值**；取消过 ⇒ 现在应当是空。
            //   ⚠️ 标上那一支⛔ 不写成 `!= nil`：用户可能在这中间手改成了别的串
            //   （未来的分组名/税年），那是他后来的明确表态，撤销不许把它冲掉。
            case .setSplit:
                guard let target = payload.targetSplit else { return false }
                return target ? txn.splitTag == Transaction.sharedSplitTag : txn.splitTag == nil
            case .setTaxTag:
                guard let target = payload.targetTaxTag else { return false }
                return target ? txn.taxTag == Transaction.taxRelevantTag : txn.taxTag == nil
            case .delete:       return false   // 删掉的行找不回来（`canUndo` 已经挡住了）
            }
        }

        var pool = rows.filter(stillLanded)
        var out: [(txn: Transaction, entry: BulkRestoreEntry)] = []
        for entry in entries {
            guard let index = pool.firstIndex(where: { (txn: Transaction) -> Bool in
                // ⭐ B077 N-AA12-c：凭据带着身份（`.settle` / `.setKind` 两档，碑在 `BulkRestoreEntry.rowID`）⇒
                //   **只认那一行**，四格内容照旧也要对得上（那一行在这中间被手改过 = 用户后来的表态，照旧不写回）。
                //   ⛔ 认不到自己那一行时**不回落**去按四格认别的行（那正是这道配对要堵的绕行路）；
                //   没有身份的凭据（旧流水 / 别的四档）照旧按四格认 —— 内容回退只留给它们（本类型头上那块碑记下的代价）。
                if let id = entry.rowID, txn.id != id { return false }
                return txn.merchant == entry.merchant
                    && txn.currencyCode == entry.currency
                    && abs(txn.date.timeIntervalSince(entry.date)) < Self.restoreDateTolerance
                    && abs(txn.amount - entry.amount) < 0.0001
            }) else { continue }
            out.append((pool.remove(at: index), entry))
        }
        return out
    }
}

// MARK: - 5. 抽参数那一跳（唯一一次模型调用）

/// 一句话 → `LedgerEditRequest`。
///
/// ⭐ 它做的事只有一件：把 `LedgerEditSchema` 的 schema 挂上运行时词表、跑一次
/// **全新 session**、把原样串交给 `LedgerEditRules.resolve` 裁定。
/// ⛔ 任何一格的 parse / 兜底 / 闸门都不在这里 —— 那些全在 `LedgerEditRules`
/// （零 App 依赖、可被 Mac 评测台直接编译、可穷举测试）。
enum LedgerEditExtractor {

    /// - Parameter today: `yyyy-MM-dd`。⚠️ 由调用方传（评测台要能钉死日期）。
    static func extract(utterance: String,
                        manager: TransactionManager,
                        today: String? = nil) async throws -> LedgerEditRequest {
        // ⭐ N-C1（2026-10-14）：读库那一段跳回主 actor（碑在 `LedgerExtractionVocabulary`）；
        //   下面那一层的签名里没有 manager —— 全局执行器上结构上碰不到 ModelContext。
        let ledger = await LedgerExtractionVocabulary.read(manager, for: .edit)
        return try await extract(utterance: utterance, ledger: ledger, today: today)
    }

    /// 读完库之后的那一段（全局执行器上跑；⛔ 这里拿不到 manager，要读库就加进 `LedgerExtractionVocabulary.read`）。
    private static func extract(utterance: String,
                                ledger: LedgerExtractionVocabulary,
                                today: String?) async throws -> LedgerEditRequest {
        let categories = ledger.categories
        // ⚠️ 账户名单为空（绝大多数账本）时那一格**整个不进 schema** —— 那正是
        //    「记/改一笔时被凭空填一个卡名」在最常见的账本上结构性不存在的原因。
        //    （不看储值模块开关，读在 `LedgerExtractionVocabulary.read`。）
        let accounts = ledger.accounts
        // ⭐ 2026-09-22（AFM 3 适配批）：账本里真实存在的店名，给 `LedgerQueryRules.knownMerchantPrior`
        //   用（碑在 `LedgerEditRules.resolve` 商户那一格上）。⛔ 不进 `vocabulary`：`merchant` 是自由格，
        //   schema 与 prompt 一个字不动。名单与查那边同一份（`LedgerQueryExtractor.merchantCandidates(fromNames:)`；
        //   取数在主 actor 上，去重 / 归一化 / 排序在这里算）。
        let merchants = LedgerQueryExtractor.merchantCandidates(fromNames: ledger.merchantNames)

        var vocabulary: [DeltaRuntimeVocabulary: [String]] = [:]
        if !categories.isEmpty { vocabulary[.category] = categories }
        if !accounts.isEmpty { vocabulary[.account] = accounts }

        var raw: [String: String] = [:]
        // schema 为 nil 结构上不可能（两格封闭词表恒非空），但真到了那一步就
        // **只走代码先验** —— 拒绝一次模型调用好过发一个空 schema。
        if let schema = try LedgerEditSchema.schema(vocabulary: vocabulary) {
            do {
                let session = LanguageModelSession()
                let response = try await session.respond(
                    to: LedgerEditSchema.prompt(utterance: utterance, today: today),
                    schema: schema,
                    options: AssistantModelOptions.standard)
                raw = LedgerEditSchema.decode(response.content)
            } catch {
                // ⚠️ 模型这一跳失败**不等于整句失败**：代码先验完全可能已经认出
                //    「上个月所有 Tesco 改成日用」的全部三格。只有先验也一无所获时才抛。
                let hasPrior = LedgerEditRules.actionPrior(utterance) != nil
                if !hasPrior { throw FMErrorMapping.map(error) }
            }
        }
        return LedgerEditRules.resolve(utterance: utterance, raw: raw,
                                       categories: categories, accounts: accounts,
                                       merchants: merchants)
    }
}
