//
//  DraftHandoffReportTests.swift
//  financeTests
//
//  「去确认」的**回程**（`DraftHandoffReports`）—— 记账助手把草稿交给确认表单之后，
//  表单按同一个交接 token 报回自己的结局，助手页据此出回执 / 收终态 / 作废挂起。
//
//  ## ⭐ 这个文件钉的是什么、⛔ 钉不住什么（如实写，别让计数造出虚假的覆盖感）
//
//  **钉得住**：那一格的**登记闸**（没登记 / token 是 nil / 别人的 token ⇒ 零写入）、
//  **累积**语义（三格只增不减、`savedEntryID` 只认第一次）、承重判据
//  「表单自己的 AA 计算器盖着时那一声 `onDisappear` ⛔ 不算收场」，以及纯函数
//  `verdict` 的三格真值表与 `reportableEntryID` 对 60 秒幂等守卫的答案。
//
//  ⛔ **钉不住**：View 那四处**接线** —— 表单 `save()` 里报的是不是新行、
//  `onLogged` / `onOweOnly` 有没有报、`onExit` 递进去的是不是 `showsAASplitSheet`、
//  助手页那一支 `.onChange` 接没接上。SwiftUI 的视图状态进不了单测；
//  ⚠️ 它们要靠 `DraftHandoffReports.swift` 文件头那份**五步运行时核对**走一遍。
//  ⇒ ⛔ 别把这个文件的条数读成「⑥⑦⑧ 已被测试覆盖」。
//
//  ⚠️ 纯值类型 + 一台自己 `new` 出来的 `DraftHandoffReports`（⛔ 不碰 `.shared`：
//     那是 App 真在用的那一份，也是这套测试之间唯一可能串味的地方）。
//     只有 `reportableEntryID` 那一条落真库 —— 它钉的正是「账本真的多没多一行」。
//

import Testing
import Foundation
import SwiftData
@testable import finance

// MARK: - ① 回程那一格：登记闸 + 累积

@MainActor
@Suite("交接回程 · 登记闸与累积")
struct DraftHandoffReportBoardTests {

    private let row = UUID()
    private let other = UUID()

    @Test("没登记过的 token 报什么都不收（OCR / 快捷指令 / 手记那几条路零写入）")
    func unregisteredTokensAreIgnored() {
        let board = DraftHandoffReports()
        board.recordSaved(token: "ocr", entryID: row)
        board.recordDebtsLogged(token: "ocr")
        board.recordDisappeared(token: "ocr", splitSheetShown: false)
        #expect(board.state == DraftHandoffReports.State())
        #expect(board.report(for: "ocr") == nil)
    }

    @Test("token 是 nil（手动记一笔 / 编辑）⇒ 正在等着也一个字收不进来")
    func nilTokenIsIgnoredEvenWhileAwaiting() {
        let board = DraftHandoffReports()
        board.expect("assistant")
        board.recordSaved(token: nil, entryID: row)
        board.recordDebtsLogged(token: nil)
        board.recordDisappeared(token: nil, splitSheetShown: false)
        #expect(board.report(for: "assistant") == DraftHandoffReport())
    }

    @Test("别的 token 报的东西漏不进正在等的那一格")
    func otherTokensDoNotLeakIn() {
        let board = DraftHandoffReports()
        board.expect("mine")
        board.recordSaved(token: "theirs", entryID: other)
        board.recordDebtsLogged(token: "theirs")
        board.recordDisappeared(token: "theirs", splitSheetShown: false)
        #expect(board.report(for: "mine") == DraftHandoffReport())
        #expect(board.report(for: "theirs") == nil)
    }

    @Test("三件事分几次报到 ⇒ 累积（⛔ 没有任何一条路把它们关回去）")
    func reportsAccumulate() {
        let board = DraftHandoffReports()
        board.expect("t")
        board.recordDebtsLogged(token: "t")
        board.recordSaved(token: "t", entryID: row)
        board.recordDisappeared(token: "t", splitSheetShown: false)
        #expect(board.report(for: "t") == DraftHandoffReport(savedEntryID: row,
                                                             debtsLogged: true,
                                                             closed: true))
    }

    @Test("一张表单一辈子只新建一行 ⇒ `savedEntryID` 只认第一次")
    func savedEntryFirstWins() {
        let board = DraftHandoffReports()
        board.expect("t")
        board.recordSaved(token: "t", entryID: row)
        board.recordSaved(token: "t", entryID: other)
        #expect(board.report(for: "t")?.savedEntryID == row)
    }

    /// ⭐⭐ **承重判据**：这一格一旦失守，用户点开 AA 计算器的**那一刻**挂起就被作废，
    /// 随后桥记的欠账收不成终态 ⇒ 卡上又出现「去确认」和**总额**，
    /// 那正是 2026-09-21 刚修掉的 P1（点两下，把一顿 110 记成 110 支出 + 110 欠账）。
    @Test("⭐⭐ 表单自己的 AA 计算器盖着时，那一声 `onDisappear` 不算收场")
    func coveredBySplitSheetIsNotClosed() {
        let board = DraftHandoffReports()
        board.expect("t")
        board.recordDisappeared(token: "t", splitSheetShown: true)
        #expect(board.report(for: "t") == DraftHandoffReport())
        #expect(board.report(for: "t")?.verdict
                == DraftHandoffReport.Verdict(settlesSplitDebts: false, claims: nil, isFinished: false))
        // 桥随后真记了欠账 ⇒ 收得成终态，而这一轮还没结束（表单还开着）。
        board.recordDebtsLogged(token: "t")
        #expect(board.report(for: "t")?.verdict
                == DraftHandoffReport.Verdict(settlesSplitDebts: true, claims: nil, isFinished: false))
        // AA sheet 收场之后表单自己关掉，这一声才算数。
        board.recordDisappeared(token: "t", splitSheetShown: false)
        #expect(board.report(for: "t")?.verdict
                == DraftHandoffReport.Verdict(settlesSplitDebts: true, claims: nil, isFinished: true))
    }

    /// ⚠️ 这一条钉的是**那一格自己**的语义（碑②，单 token 设计不变）。生产路径已经走不到
    /// 「上一张还在路上又 `expect` 一个」这一步：助手页按下前先问 `blocksNewHandoff`（§7-108，
    /// 读者在下面 `DraftHandoffCrossTurnGateTests`），覆盖只剩「上一次已经有结局」那一种。
    @Test("同时只等一个 token：后写覆盖先写，旧 token 从此报不进来")
    func laterExpectReplacesEarlier() {
        let board = DraftHandoffReports()
        board.expect("first")
        board.expect("second")
        #expect(board.report(for: "first") == nil)
        #expect(board.report(for: "second") == DraftHandoffReport())
        board.recordSaved(token: "first", entryID: row)
        #expect(board.report(for: "second") == DraftHandoffReport())
    }

    /// ⚠️ 收完**不腾格子**：助手页那一支 `.onChange` 要读得到这一份结局，
    /// 清空它就等于把刚报到的回执连同终态一起丢掉。
    @Test("收场之后那一格原样留着，直到下一次交接才被覆盖")
    func finishedReportStaysUntilNextExpect() {
        let board = DraftHandoffReports()
        board.expect("first")
        board.recordDisappeared(token: "first", splitSheetShown: false)
        #expect(board.state == DraftHandoffReports.State(token: "first",
                                                         report: DraftHandoffReport(closed: true)))
        board.expect("second")
        #expect(board.state == DraftHandoffReports.State(token: "second"))
    }
}

// MARK: - ①b 助手页「去确认」那道闸：有一张表单还在路上时，不论哪一轮都不再交（§7-108）

/// ⭐ §7-108 的读者。改前助手页只挡**同一轮**连点：在 sheet 调暗层盖住按钮之前那两三帧里，
/// 点**另一张卡**的「去确认」照样 `expect` 一个新 token、把回程那一格覆盖掉 —— 第一张表单随后报的
/// 「存下了 / 桥记了欠账」全部落空，卡上留着总额与「去确认」（AA「只记欠账」那一支再按一下，
/// 同一笔钱记两遍）。
/// ⚠️ 闸本身是纯函数（`DraftHandoffReports.blocksNewHandoff`），助手页按下那一刻问它；
/// `press` 是那一页 `handOffToForm` 头三行的复刻（问闸 → 不挡才 `expect`、记下手上的 token）。
/// ⛔ 钉不住的：那一页真的接没接这道闸（视图状态进不了单测；跨卡连点今天没有 UI 读者，
///   接线那一寸只有读码可证 —— ⛔ 别把这一组的条数读成「§7-108 端到端已验」）。
@MainActor
@Suite("交接回程 · 去确认那道闸（§7-108 跨轮）")
struct DraftHandoffCrossTurnGateTests {

    private let row = UUID()

    /// 助手页按一下「去确认」：先问闸，不挡才登记、并把手上那一格换成新 token。
    /// - Returns: 这一下交出去了没有。
    private func press(_ board: DraftHandoffReports, holding pending: inout String?,
                       token: String) -> Bool {
        guard !board.blocksNewHandoff(pendingToken: pending) else { return false }
        board.expect(token)
        pending = token
        return true
    }

    @Test("手上没有交接（nil）⇒ 放行")
    func nothingInFlightPasses() {
        let board = DraftHandoffReports()
        #expect(!board.blocksNewHandoff(pendingToken: nil))
    }

    @Test("A 还在路上（没存下、没收场）⇒ 任何新的交接都被挡")
    func inFlightBlocks() {
        let board = DraftHandoffReports()
        board.expect("A")
        #expect(board.blocksNewHandoff(pendingToken: "A"))
        // 桥记了欠账、表单还开着（「我也算一份」那一档按完「就用刚才那笔」）—— 仍在路上。
        board.recordDebtsLogged(token: "A")
        #expect(board.blocksNewHandoff(pendingToken: "A"))
    }

    @Test("存下了 / 真收场了 ⇒ 放行")
    func finishedPasses() {
        let saved = DraftHandoffReports()
        saved.expect("A")
        saved.recordSaved(token: "A", entryID: row)
        #expect(!saved.blocksNewHandoff(pendingToken: "A"))

        let closed = DraftHandoffReports()
        closed.expect("A")
        closed.recordDisappeared(token: "A", splitSheetShown: false)
        #expect(!closed.blocksNewHandoff(pendingToken: "A"))
    }

    /// ⭐ 承重判据（`recordDisappeared` 那块碑）在这道闸上的读法：AA 计算器盖着时那一声
    /// ⛔ 不算收场 ⇒ 表单其实还开着 ⇒ 照样挡。
    @Test("表单自己的 AA 计算器盖着时那一声 onDisappear ⇒ 仍然挡")
    func coveredBySplitSheetStillBlocks() {
        let board = DraftHandoffReports()
        board.expect("A")
        board.recordDisappeared(token: "A", splitSheetShown: true)
        #expect(board.blocksNewHandoff(pendingToken: "A"))
    }

    /// 旧页面留下的 token（那一页被 pop 掉、新页面的 `pendingLog` 是空的；或者回程那一格
    /// 已经换成了别的 token）⇒ 它不是正在等的那个 ⇒ 不挡。⛔ 不能因为一格陈旧状态锁死全部卡。
    @Test("手上的 token 已经不是正在等的那个 ⇒ 放行")
    func staleTokenPasses() {
        let board = DraftHandoffReports()
        board.expect("B")
        #expect(!board.blocksNewHandoff(pendingToken: "A"))
    }

    /// ⭐⭐ §7-108 的原样复现序列：卡 A 交出去（AA「只记欠账」那一档）→ 调暗层盖住之前点到卡 B →
    /// 表单 A 的桥记了欠账、表单收场 ⇒ 卡 A 必须收成终态（`settlesSplitDebts`）。
    /// 改前第二下不挡：回程那一格换成 B，A 报的两声全部落空，`report(for: A)` 是 nil。
    @Test("⭐⭐ 跨卡连点：第二下被挡，第一张表单的「记了欠账 / 收场」照样报得回来")
    func crossCardSecondPressCannotOverwriteTheReport() {
        let board = DraftHandoffReports()
        var pending: String?
        #expect(press(board, holding: &pending, token: "A"))
        #expect(!press(board, holding: &pending, token: "B"), "卡 B 那一下覆盖了还在路上的 A")
        #expect(pending == "A")

        board.recordDebtsLogged(token: "A")
        board.recordDisappeared(token: "A", splitSheetShown: false)
        let verdict = board.report(for: "A")?.verdict
        #expect(verdict?.settlesSplitDebts == true, "卡 A 的欠账终态丢了 —— 卡上会留着总额与「去确认」")
        #expect(verdict?.isFinished == true)

        // A 有了结局之后，卡 B 再按一下照常交得出去。
        #expect(press(board, holding: &pending, token: "B"))
        #expect(board.report(for: "B") == DraftHandoffReport())
    }
}

// MARK: - ② 裁定那三格（纯函数真值表）

@Suite("交接回程 · 裁定三格")
struct DraftHandoffVerdictTests {

    private let row = UUID()

    private func verdict(_ report: DraftHandoffReport) -> DraftHandoffReport.Verdict { report.verdict }

    @Test("什么都还没报 ⇒ 三格全空（卡原样留着，「去确认」还能再按一次）")
    func nothingYet() {
        #expect(verdict(DraftHandoffReport())
                == DraftHandoffReport.Verdict(settlesSplitDebts: false, claims: nil, isFinished: false))
    }

    /// ⑦：✕ / 下划 之后挂起**当场作废**，⛔ 不再挂满 TTL 等着被别处的账冒领。
    @Test("只收场、没存下 ⇒ 作废挂起，不认领、不收终态")
    func closedWithoutSaving() {
        #expect(verdict(DraftHandoffReport(closed: true))
                == DraftHandoffReport.Verdict(settlesSplitDebts: false, claims: nil, isFinished: true))
    }

    @Test("桥记了欠账、表单还开着 ⇒ 先收终态，这一轮不算完")
    func debtsWhileFormOpen() {
        #expect(verdict(DraftHandoffReport(debtsLogged: true))
                == DraftHandoffReport.Verdict(settlesSplitDebts: true, claims: nil, isFinished: false))
    }

    /// 「只记欠账」与「用了 AA 又放弃表单」两条路的终态形状。
    @Test("桥记了欠账、表单也收场了 ⇒ 终态 + 作废，⛔ 不给回执")
    func debtsThenClosed() {
        #expect(verdict(DraftHandoffReport(debtsLogged: true, closed: true))
                == DraftHandoffReport.Verdict(settlesSplitDebts: true, claims: nil, isFinished: true))
    }

    /// ⭐ 终态与认领**两样都给**：按 id 取不到行时卡也得停在终态，
    /// ⛔ 不能落回一张带**总额**、还能再按一次「去确认」的草稿卡。
    @Test("⭐ 记了欠账又存下了那一笔 ⇒ 终态与认领两样都给")
    func debtsThenSaved() {
        #expect(verdict(DraftHandoffReport(savedEntryID: row, debtsLogged: true))
                == DraftHandoffReport.Verdict(settlesSplitDebts: true, claims: row, isFinished: true))
        #expect(verdict(DraftHandoffReport(savedEntryID: row, debtsLogged: true, closed: true))
                == DraftHandoffReport.Verdict(settlesSplitDebts: true, claims: row, isFinished: true))
    }

    @Test("没开 AA 直接存 ⇒ 只认领，不收终态")
    func savedOnly() {
        #expect(verdict(DraftHandoffReport(savedEntryID: row))
                == DraftHandoffReport.Verdict(settlesSplitDebts: false, claims: row, isFinished: true))
        #expect(verdict(DraftHandoffReport(savedEntryID: row, closed: true))
                == DraftHandoffReport.Verdict(settlesSplitDebts: false, claims: row, isFinished: true))
    }
}

// MARK: - ③ 表单那一侧的判据：60 秒幂等守卫那一趟⛔ 不认领

/// ⭐ 这一条走的是**真的** `TransactionManager.save`（内存库）——
/// 判据是「账本里到底多没多出一行」，⛔ 不是「哪一行 id 长得像」。
///
/// ⚠️ 守卫命中时 `save` 还回来的是**库里本来就有的那一行**，而它可能是别处记的：
/// 认领它就是给一笔别的账挂上撤销按钮。那一刻屏上表单自己会弹窗问用户
/// 「要么就这样、要么真的记两笔」，助手页该做的是**什么都不做**。
@MainActor
@Suite("交接回程 · 表单侧判据（真账本）")
struct DraftHandoffClaimScenarioTests {

    private func makeManager(_ label: String = #function) throws -> TransactionManager {
        let suite = "DraftHandoffClaimScenarioTests.\(label).\(UUID().uuidString)"
        UserDefaults.standard.removePersistentDomain(forName: suite)
        let schema = Schema(versionedSchema: StreetSchemaV1.self)
        let container = try ModelContainer(
            for: schema,
            configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        return TransactionManager(context: ModelContext(container),
                                  defaults: UserDefaults(suiteName: suite)!)
    }

    @Test("⭐ 60 秒内同商户同金额存第二次：守卫命中那一趟⛔ 不报（账本里并没有多出一行）")
    func reportableEntryIDSkipsTheDuplicateGuard() throws {
        let m = try makeManager()
        let day = Date(timeIntervalSince1970: 1_786_000_000)
        let first = try m.save(amount: 110, currency: "GBP", merchant: "羽毛球场地费", date: day)
        #expect(first.wasDuplicate == false)
        #expect(DraftHandoffReport.reportableEntryID(first) == first.transaction.id)

        let second = try m.save(amount: 110, currency: "GBP", merchant: "羽毛球场地费", date: day)
        #expect(second.wasDuplicate, "同商户同金额同日、60 秒内 ⇒ 幂等守卫必须命中")
        #expect(DraftHandoffReport.reportableEntryID(second) == nil)
        // 账本里确实只有一行 —— 这正是「不报」的理由。
        #expect(m.rangeTransactions(from: .distantPast, to: .distantFuture).count == 1)
    }

    /// ⚠️ 如实的标题：这一条钉的是**回程那一格不看账本**，
    /// ⛔ 它**不**钉「⑥ / 终态误判面」—— 那两样由身份（token）在结构上排除，
    /// 而接线那四处进不了单测（文件头已登记）。
    @Test("回程那一格不看账本：别处记的行（含借出）一格都改不动它")
    func theBoardNeverReadsTheLedger() throws {
        let m = try makeManager()
        let board = DraftHandoffReports()
        board.expect("assistant")
        _ = try m.save(amount: 40, currency: "GBP", merchant: "小王", date: Date(),
                       entryKind: LedgerEntryKind.loanOut.rawValue)
        _ = try m.save(amount: 4.5, currency: "GBP", merchant: "Pret", date: Date())
        #expect(board.report(for: "assistant") == DraftHandoffReport())
        #expect(board.report(for: "assistant")?.verdict
                == DraftHandoffReport.Verdict(settlesSplitDebts: false, claims: nil, isFinished: false))
    }
}
