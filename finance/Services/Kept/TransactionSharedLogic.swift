//
//  TransactionSharedLogic.swift
//  finance
//
//  ⚠️ 纯搬运（P0-A，2026-11-09）：整份搬自已删除的 `finance/TransactionConfirmationFlow.swift`
//  （名字像视图，内容是极速记账三条 intent 共用的保存助手 + 规则语义 `RuleIntent`，零 UI）。
//  代码一个字节没改。调用方：`DraftEditIntents`、`LogSentenceIntent`、`LogWalletTransactionIntent`、
//  `SmartLedgerImageIntent`、`DraftEditSession`。
//

import SwiftData
import Foundation

/// 这一笔要不要、以及怎么写进规则表。
///
/// ⚠️ 三态刻意分开，别合并回一个 `Bool`。
/// `TransactionManager.upsertRule` / `learnRuleIfAbsent` 两个入口分开写，记着合并版的下场：AI 的猜测和用户的确定意图
/// 走同一个「永不覆盖」的写入口，于是用户改了分类、规则表里那条错的还在，
/// 同商户下次继续错 —— 账本「越用越错」就是这么来的。
enum RuleIntent {
    /// 不碰规则表。
    case none
    /// AI 猜的：只在还没有规则时写入，绝不覆盖用户已确认的。
    case learnIfAbsent
    /// 用户明确挑的：覆盖既有规则。
    case upsert
}

// ✅ 重构：不再是交互流，而是统一的保存助手
struct TransactionSharedLogic {

    /// 落库 + 按 `rule` 的语义决定要不要学规则。
    ///
    /// - Parameters:
    ///   - draft: 用户在确认卡片上**改过之后**的草稿（没改就是 AI 的原值）。
    ///   - rule: 规则语义。由 `DraftEditStore.ruleIntent(for:)` 算出来，别在调用点自己猜。
    ///   - context: 传入调用方自己的 `ModelContext`（App 内表单用）。传 nil 时自开一个
    ///     （快捷指令进程用）。App 内传自己的 context，新记录会立刻出现在列表里。
    ///   - isAutoRecord: 用户手动碰过的记录传 false，免得被打上 `cardName = "AI自动记账"`。
    ///   - categoryIsExplicit: 这个分类是**用户亲手挑的**（而不是 AI 猜的）。
    ///     只影响下面 2.5 那个幂等补丁：AI 的猜测不许改写一笔已经存在的记录。
    ///   - allowDuplicate: 用户已经明确说过「就是要再记一笔」，跳过 60 秒幂等守卫。
    ///   - note: 备注（V4）。**刻意是一个独立实参** —— 原话是「而不是 `TransactionDraft`
    ///     的一格，那个结构是 AI 那条路的载体，给它加 note 就等于给模型开了一格
    ///     `anyOf:` 约束不到的自由文本」。
    ///     ⭐⭐ **2026-09-02 波 3 · B3-01 订正了后半句，⛔ 没有翻案前半句的理由**：
    ///     `TransactionDraft` 现在**有**这一格了，但它**不是给模型开的** ——
    ///     值是 `LedgerSentenceRules.notePrior` 从用户自己那句话里**原样切**下来的
    ///     （schema 仍然只有两格，模型结构上碰不到它）。⇒「模型会编造」那条理由
    ///     在这一格上不成立；而它对 OCR / 截图那几条路照旧成立（那几条不走 `notePrior`）。
    ///     ⚠️ 这个实参照旧是**唯一**的入口：调用方要么传表单里那一行，要么传
    ///     `draft.note` —— ⛔ `save()` 那一层不会自己去草稿里摸这一格。
    @MainActor
    @discardableResult
    static func saveAndFinish(draft: TransactionDraft,
                              rule: RuleIntent,
                              context: ModelContext? = nil,
                              isAutoRecord: Bool = true,
                              categoryIsExplicit: Bool = false,
                              allowDuplicate: Bool = false,
                              note: String? = nil,
                              /// 资金流动档（V5，`LedgerEntryKind` 的 rawValue）。
                              /// ⚠️ **与 `note` 同一条纪律，但默认值的方向相反**：
                              /// 这里给 `= nil` 是**对的** —— 这是**新建**一笔账，
                              /// 「没传」与「普通消费」是同一件事（库里那一格本来就该是空）。
                              /// ⛔ 别照 `updateTransaction` 那边抄 `FieldEdit`：那边是
                              /// 「按表单现在的样子全量改写」，`nil` 与「不动」必须分得开。
                              /// ⚠️ 传它的只有两处：App 内的手动表单（R-M0）与一句话记账
                              /// 快捷指令（R-M4，值来自代码侧词表、在确认框上印过）；
                              /// 其余调用点一个字节没动。
                              entryKind: String? = nil,
                              /// 储值账户名（V5）。同上。
                              accountName: String? = nil,
                              /// 次数 / 计量读数（V5 那一格，R-T 唤醒）。**有默认值**，理由同
                              /// `entryKind:` 那段碑：这是**新建**一笔账，「没传」与「这一笔
                              /// 没有次数」是同一件事（库里那一格本来就该是空）。
                              /// ⚠️ 符号已经由调用方跟着金额定好（`sign(金额) × 输入值`），
                              /// 这里原样递下去，⛔ 不再翻一次。
                              /// ⚠️ 传它的今天有**两处**：App 内的手动表单（储值卡模块开着时）
                              /// 与一句话记账快捷指令（`LogSentenceIntent`，W4 接的）。
                              /// ⭐⭐ **「⛔ AI 永不填」那块碑一个字没松**（`Transaction.unit`）：
                              /// 第二处那个值来自 `LedgerSentenceRules.sessionCountPrior` 的
                              /// **代码侧正则**（「上了一节课」里的「一节」），schema 里根本没有这一格；
                              /// 它同样在确认框上逐字印过（`LogSentenceIntent.summaryText`）。
                              /// ⛔ 别把这条边界读成「模型可以填数量了」。
                              quantity: Double? = nil,
                              /// `quantity` 的单位（V5 那一格，R-T 唤醒）。同上。
                              /// ⚠️ 值由**代码**给（`Transaction.sessionUnit`），⛔ 不是自由文本。
                              unit: String? = nil,
                              /// 共享标（V7，R-AB）。**有默认值**，理由同 `entryKind:` 那段碑：
                              /// 新建一笔账「没传」与「不共享」是同一件事。
                              /// ⚠️ 传它的有**两处**：App 内手动表单的「共享」开关，
                              /// 与一句话记账那条路（波 3 · B3-02，值来自
                              /// `LedgerSentenceRules.mentionsSplit` 这张**代码侧词表**，
                              /// 且在确认框/草稿卡上逐字印过）。
                              /// ⛔ **模型仍然填不出它**：`LedgerSentenceSchema.fieldPlans`
                              /// 至今只有两格，这一格结构上到不了模型手里。
                              splitTag: String? = nil,
                              /// 税务标（V7，波 3 · B3-03 接上）。**有默认值**，理由同
                              /// `entryKind:` 那段碑：新建一笔账「没传」与「与税务无关」
                              /// 是同一件事。
                              /// ⚠️ 传它的有两处：记账表单那一行（**起步值为真时才在场**）
                              /// 与一句话记账那条路；值同样来自代码侧词表
                              /// （`LedgerSentenceRules.taxPolarity`）。
                              taxTag: String? = nil,
                              presetEntryID: UUID? = nil,
                              /// 这一笔从哪条路进来的（`ReceiptSource`：一句话记账 = `shortcut`，截图 = `ocr`，刷卡 = `shortcut`）。
                              /// **有默认值**：没传 = 不写，别的调用点一个字节没动。原样递给 `TransactionManager.save(source:)`。
                              source: String? = nil) throws -> TransactionManager.SaveOutcome {
        // 数据库降级时**不能**假装保存成功。内存容器里记的账一退出就没了，
        // 让用户以为记上了比直接报错更糟 —— 和 ContentView 拦住记账入口是同一条原则。
        guard !SharedModelContainer.shared.isDegraded else {
            throw LedgerIntentError.databaseUnavailable
        }

        // ⚠️ 兜底用 `mainContext`，**不要**再 `ModelContext(container)` 新开一个。
        //
        // 新开的那个是个用完即弃的上下文：快捷指令存进去的记录不在 App 的 `@Query`
        // 观察的那个上下文里，于是「记完账切回 App，列表里没有这一笔」，
        // 要等下一次刷新才冒出来。`ContentView.handleDeepLink` 里那套 20/40/80ms
        // 退避重试就是在绕这件事 —— 治标。
        // `saveAndFinish` 本身是 @MainActor，用 mainContext 是合法的。
        let ctx = context ?? SharedModelContainer.shared.container.mainContext
        let manager = TransactionManager(context: ctx)

        // 1. 转换位置数据
        var locTuple: (Double, Double, String?)? = nil
        if let loc = draft.location {
            locTuple = (loc.lat, loc.lon, loc.name)
        }

        // 2. 直接保存 (TransactionManager 内部会自动处理分类创建等逻辑)
        //
        // ⚠️ 空分类必须还原成 nil，不能原样传空串。`TransactionManager.save` 里「没分类」那道判据只认
        // `nil` 和 `"Uncategorized"` 两种「没分类」，传 `""` 会绕过规则查表、
        // 直接写出一条**分类是空字符串**的记录（列表和分析页都会多出一个无名分组）。
        // 手动表单允许分类留空，所以这条路是真会走到的。
        let cleanCategory = draft.categoryName.trimmingCharacters(in: .whitespacesAndNewlines)
        let outcome = try manager.save(
            amount: draft.amount,
            currency: draft.currency,
            merchant: draft.merchant,
            date: draft.date,
            category: cleanCategory.isEmpty ? nil : cleanCategory,
            location: locTuple,
            cardName: draft.cardName,
            isAutoRecord: isAutoRecord,
            allowDuplicate: allowDuplicate,
            note: note,
            // V5 四格原样递下去（`save()` 自己带归一化：档位/账户/单位走 trim + 空串折 nil，
            // 非有限的读数折成 nil）。
            entryKind: entryKind,
            accountName: accountName,
            quantity: quantity,
            unit: unit,
            splitTag: splitTag,
            taxTag: taxTag,
            presetID: presetEntryID,
            source: source
        )
        let savedTransaction = outcome.transaction

        // 2.5 幂等守卫的补丁。
        //
        // `TransactionManager.save` 里的幂等守卫在「同商户 + 同金额 + 同币种 + 60 秒内」时
        // 直接把**已存在**那一笔还回来。守卫本身是对的（防连点两次快捷指令），
        // 但它的去重键里没有分类 —— 于是「只改分类、不改金额」这个**最常见的纠错动作**
        // 会被它整个吞掉：用户在卡片上把分类改对了，存回来的却是改之前那一笔。
        // 这里显式纠正。走 `updateCategory` 是因为它是全 App 唯一的分类修改实现
        // （带 trim + 判空 + ensureCategoryExists，见 `TransactionManager.updateCategory`）。
        //
        // ⚠️ **必须 `categoryIsExplicit` 才能改**。否则这个补丁自己会变成一个毒化路径：
        // 用户 30 秒前刚把这笔 Tesco 手工改成「日用」，此刻重跑一次快捷指令、
        // 什么都没动就点了确认 —— 幂等守卫返回那笔已存在的记录，补丁一看分类不一样，
        // 就把用户的纠正改回 AI 猜的「餐饮」。**AI 的猜测永远不许改写既有记录。**
        let wanted = cleanCategory
        if categoryIsExplicit, !wanted.isEmpty, wanted != "Uncategorized",
           savedTransaction.category != wanted {
            // ⚠️ 这一步的 `try` **要抛出去**：分类是这张确认卡上用户看着改的那一格，
            // 改不成而回执说「已保存 · 餐饮」就是当着他的面撒谎。而这一步失败时
            // `updateCategory` 已经 rollback，账本停在上一步刚存下的样子（分类是 AI 猜的），
            // 由 intent 侧那条错误通道说明 —— 用户会看到失败，而不是一条错分类的账。
            _ = try manager.updateCategory(for: savedTransaction,
                                           to: wanted,
                                           rememberRule: rule == .upsert)
        }

        // 3. 规则表。语义见 RuleIntent 的注释。
        //
        // ⚠️⚠️ **这一段的写入失败刻意不往上抛**（2026-08-17 R-B 裁定，理由必须留着）：
        // 账在第 2 步就**已经落库了**，此刻抛错会让 intent 报「记账失败」——
        // 而用户看到失败的第一反应是再跑一次快捷指令，60 秒幂等窗一过就是一笔重复账。
        // 「多学一条规则」失败的代价（下次这家店还得手动归一次类）远小于此。
        // ⛔ 但也**不许静默**：写进面包屑，设置页「上次记账」那一段看得到
        //（`LedgerDiagnostics` 只记结构性信息，商户名/金额一个字都不进去）。
        do {
            switch rule {
            case .none:
                break
            case .learnIfAbsent:
                try manager.learnRuleIfAbsent(merchant: savedTransaction.merchant,
                                              category: savedTransaction.category)
            case .upsert:
                // 用户明确表达过意图 —— 必须能覆盖旧规则。
                try manager.upsertRule(merchant: savedTransaction.merchant,
                                       category: savedTransaction.category)
            }
        } catch {
            LedgerDiagnostics.step("③b 规则未写入：\(type(of: error))")
        }

        return outcome
    }
}
