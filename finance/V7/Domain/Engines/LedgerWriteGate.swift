//
//  LedgerWriteGate.swift
//  finance · v7 降级闸（账本库打不开时，写入一律被拒）
//
//  背景：App 启动时账本库（`street.store`）打不开，就退成一个空的内存库（`SharedModelContainer.shared.isDegraded`，
//  这一趟进程里不会恢复）。「写小票」的几个入口早就各自看这个判据（`insertBankRow`、`TransactionManager+Receipt` 等），
//  但固定账单 / 进账模板的加改停开删跳过、金库目标、收摊、挂件、改结账日、电力……这一大批写入最后都落到
//  `HistoryEngine.record` / `BankKit.commit` / `BankKit.saveOrRollback` / `ItemsEngine.commit` / `StampEngine.save` 上，
//  这几处不看降级 —— 内存库里照存不误，界面上看着成功，重开就没了。
//
//  这道闸挂在那几处共用的收尾上（逐处写在下面），入口一个不用改：
//  · `HistoryEngine.record`（函数体第一行）与 `HistoryEngine.trim`（确有东西要删时）；
//  · `BankKit.commit`（函数体第一行：事件处理器 —— 例如 StampEngine —— 会自己 save，所以闸要在发事件之前）与 `BankKit.saveOrRollback`；
//  · `ItemsEngine.commit`；
//  · `StampEngine.save`（有改动才过闸）；
//  · `StickerEngine.install` 里「小票写了 / 改了之后顺手把保修件对齐」那一下 save（过不了闸就不存）。
//
//  为什么「先 rollback 再抛」：这等于「这一次 save 失败了」，姿势和 `HistoryEngine.record` 存不下去时完全一样
//  （record 里就是 `context.rollback(); throw error`）—— 所有调用方本来就有的「save 失败」收尾都接得住，
//  不用为降级另写一套；同时把这个 context 里还没存的改动丢掉，界面不会留着一份「看着已经改了」的假象，
//  系统之后自动保存一次也存不进任何东西。
//
//  只管抛 `LedgerIntentError.databaseUnavailable`；怎么对用户说（一句人话）是各屏的事，见 `AssistantPreviewCopy.databaseUnavailable`。
//  各屏弹层 catch 里「泛泛的失败那句」（出票口卡纸了 / 没存进去 / 没改成……）不认得错在哪，降级时一律该说同一句：
//  `LedgerWriteGate.failureLine(otherwise:)` —— 降级换成现成的「账本现在打不开，什么都没写。」，不降级原样返回各屏自己的那句，
//  调用点和视图结构都不用动（只在产生那句文案的函数里包一层）。
//

import Foundation
import SwiftData

/// 账本库是不是降级了。App 里永远读真的（`SharedModelContainer.shared.isDegraded`）；
/// 单测在 `LedgerStoreHealth.$forcedDegraded.withValue(true) { … }` 里跑要测的那一段（task-local：只对那一段生效，别的测试看不见）。
enum LedgerStoreHealth {
    @TaskLocal static var forcedDegraded: Bool? = nil
    static var isDegraded: Bool { forcedDegraded ?? SharedModelContainer.shared.isDegraded }
}

enum LedgerWriteGate {

    /// 降级时：先 `context.rollback()`（丢掉这个 context 里还没存的改动），再抛 `LedgerIntentError.databaseUnavailable`。
    /// 不降级：什么都不做。
    static func ensureWritable(_ context: ModelContext) throws {
        guard LedgerStoreHealth.isDegraded else { return }
        context.rollback()
        throw LedgerIntentError.databaseUnavailable
    }

    /// 各屏「泛泛的失败那句」：降级时换成现成的 `AssistantPreviewCopy.databaseUnavailable(lang)`；不降级原样返回 `otherwise`。
    /// `otherwise` 是 autoclosure：不降级时只取它，降级时不去求值。
    static func failureLine(otherwise: @autoclosure () -> String, lang: String = AppLanguage.current) -> String {
        LedgerStoreHealth.isDegraded ? AssistantPreviewCopy.databaseUnavailable(lang) : otherwise()
    }
}
